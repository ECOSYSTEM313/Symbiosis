//! Connects the main thread and the MIDI threads to the audio thread.
//! `render` never waits, allocates or frees.
const std = @import("std");
const sig = @import("signal.zig");
const Patch = @import("patch.zig");
const Track = @import("track.zig");
const Module = @import("module.zig");
const Ring = @import("ring.zig").Ring;
const Inlet = @import("inlet.zig");
const Plan = Patch.Plan;
const Engine = @This();
const Atomic = std.atomic.Value;

/// A message from a MIDI device. Times are the computer's own clock.
pub const Played = struct { time: u64, on: bool, pitch: u7, velocity: u7, trial: bool = false };
pub const Sent = struct { time: u64, message: [3]u8 };
pub const Clock = Inlet.Clock;

alloc: std.mem.Allocator,
rate: f64,
// Main thread.
plans: std.ArrayList(*Plan) = .empty,
serial: u64 = 0,
/// How late the modules were when the last plan was made.
lateness: u64 = 0,
// Shared.
next: Atomic(?*Plan) = .init(null),
/// The plan in use. Older ones are no longer touched.
seen: Atomic(u64) = .init(0),
playing: Atomic(bool) = .init(false),
tempo: Atomic(u32) = .init(138),
/// Song position in ticks, as float bits, and -1 while stopped.
clock: Atomic(u64) = .init(@bitCast(@as(f64, -1))),
frames: Atomic(u64) = .init(0),
/// From the thread that reads the MIDI devices, and to the one that writes to them.
inbox: Ring(Played, 1024) = .{},
outbox: Ring(Sent, 1024) = .{},
sending: Atomic(bool) = .init(false),
/// Keys of the computer and of the piano roll, from the main thread.
typed: Ring(Played, 256) = .{},
/// What the browser plays, past the rack.
preview: @import("preview.zig") = .{},
/// Where a device writes what comes in from outside, if there is one. It is set
/// before playback begins.
inlet: ?*Inlet = null,
/// The outbox was full, so what sounds outside is no longer known.
lost: Atomic(bool) = .init(false),
// Audio thread.
plan: ?*Plan = null,
running: bool = false,
position: f64 = 0,
time: ?Clock = null,
live: [128]sig.Live = undefined,
input: [sig.inputs][sig.block]f32 = undefined,
/// How many tracks hold each note on each MIDI channel.
outside: [16][128]u8 = @splat(@splat(0)),
/// When the last message to a device is due. None overtakes another.
due: u64 = 0,
/// Seconds of silence while stopped, and the settings at that time.
quiet: f64 = 0,
settings: u64 = 0,
/// Oscillators run even when nobody hears them. After this many seconds of
/// silence the whole rack rests until a key, a knob, a cable or Play wakes it.
const patience = 10;

pub fn deinit(e: *Engine) void {
    for (e.plans.items) |p| p.destroy();
    e.plans.deinit(e.alloc);
    e.preview.deinit();
}
/// Main thread: the audio thread changes over at its next block.
pub fn publish(e: *Engine, patch: *const Patch) !void {
    try e.plans.ensureUnusedCapacity(e.alloc, 1);
    const plan = try patch.compile();
    errdefer plan.destroy();
    const fresh = try plan.arena.allocator().alloc(*Module, patch.modules.items.len);
    e.serial += 1;
    plan.serial = e.serial;
    e.lateness = patch.lateness();
    var n: usize = 0;
    for (patch.modules.items) |m| {
        if (m.serial == 0 or m.serial + 1 != e.serial) {
            fresh[n] = m;
            n += 1;
        }
        if (m.kind == .plugin) {
            const side = for (patch.cables.items) |c| {
                if (c.to == m.id and c.input == Module.Plugin.side_jack) break true;
            } else false;
            m.state.plugin.listen(side, m.serial == 0);
        }
        m.serial = e.serial;
    }
    plan.fresh = fresh[0..n];
    e.plans.appendAssumeCapacity(plan);
    e.next.store(plan, .release);
    e.collect();
}
/// Main thread: free the plans that playback has left behind.
pub fn collect(e: *Engine) void {
    const seen = e.seen.load(.acquire);
    while (e.plans.items.len > 0 and e.plans.items[0].serial < seen) e.plans.orderedRemove(0).destroy();
}
/// Main thread: the position in ticks, or null while stopped.
pub fn where(e: *const Engine) ?f64 {
    const at: f64 = @bitCast(e.clock.load(.monotonic));
    return if (at < 0) null else at;
}

pub fn render(e: *Engine, out: []sig.Pair) void {
    e.play(out);
    e.preview.mix(@floatCast(e.rate), out);
}
fn play(e: *Engine, out: []sig.Pair) void {
    if (e.next.swap(null, .acq_rel)) |plan| {
        if (e.plan) |old| for (old.tracks) |t| {
            if (std.mem.findScalar(*Module, plan.tracks, t) == null) e.forget(t.state.track);
        };
        plan.enter(e.plan);
        e.plan = plan;
        e.seen.store(plan.serial, .release);
        e.quiet = 0;
    }
    @memset(out, sig.both(0));
    const playing = e.playing.load(.acquire);
    const tempo: f64 = @floatFromInt(e.tempo.load(.monotonic));
    var jump = playing and !e.running;
    if (jump) e.position = 0;
    e.running = playing;
    const live = e.listen(out.len);
    const open = if (e.inlet) |x| x.begin(e.time, out.len) else false;
    if (playing or live.len > 0 or open or e.turned()) e.quiet = 0;
    defer _ = e.frames.fetchAdd(out.len, .monotonic);
    if (e.quiet > patience) {
        if (e.plan) |p| p.rest();
        return;
    }
    var heard: usize = 0;
    var ctx = sig.Context{ .rate = e.rate, .tempo = tempo, .playing = playing, .jump = jump, .position = 0, .increment = tempo * 960 / (60 * e.rate), .frames = 0 };
    var done: usize = 0;
    while (done < out.len) : (done += ctx.frames) {
        ctx.frames = @min(sig.block, out.len - done);
        ctx.position = e.position;
        ctx.jump = jump;
        jump = false;
        const first = heard;
        while (heard < live.len and live[heard].frame < done + ctx.frames) : (heard += 1) live[heard].frame -= @intCast(done);
        ctx.live = live[first..heard];
        ctx.input = if (e.inlet) |x| x.read(&e.input, ctx.frames) else null;
        if (e.plan) |p| {
            p.run(&ctx, out[done..]);
            for (p.tracks) |t| for (t.out[Track.all].notes.slice()) |n| e.send(t.state.track, n, done);
        }
        if (playing) e.position += @as(f64, @floatFromInt(ctx.frames)) * ctx.increment;
    }
    e.clock.store(@bitCast(if (playing) e.position else -1), .monotonic);
    for (out) |x| if (@reduce(.Max, @abs(x)) > 0.00001) {
        e.quiet = 0;
        return;
    };
    e.quiet += @as(f64, @floatFromInt(out.len)) / e.rate;
}
/// Whether a pad was hit or any setting changed since the last buffer.
fn turned(e: *Engine) bool {
    const p = e.plan orelse return false;
    var sum: u64 = 0;
    var poked = false;
    for (p.groups) |g| for (g.nodes) |n| {
        poked = poked or n.module.poked.load(.monotonic) != 0;
        for (n.module.params) |*v| sum = (sum ^ @as(u32, @bitCast(v.load(.monotonic)))) *% 0x100000001b3;
    };
    defer e.settings = sum;
    return poked or sum != e.settings;
}
/// Everything played since the last buffer keeps its rhythm, one buffer late.
fn listen(e: *Engine, frames: usize) []sig.Live {
    var n: usize = 0;
    var last: u32 = 0;
    while (n < e.live.len) : (n += 1) {
        const p = e.inbox.pop() orelse e.typed.pop() orelse break;
        var l = sig.Live{ .frame = last, .on = p.on, .pitch = p.pitch, .velocity = p.velocity, .trial = p.trial };
        if (e.time) |t| {
            const ago = @as(f64, @floatFromInt(t.now -| p.time)) / t.frame;
            const at = @as(f64, @floatFromInt(frames)) - ago;
            l.frame = @max(last, @as(u32, @intFromFloat(std.math.clamp(at, 0, @as(f64, @floatFromInt(frames - 1))))));
            l.late = @floatCast(@as(f64, @floatFromInt(t.heard -| p.time)) / t.frame + @as(f64, @floatFromInt(l.frame + e.behind())));
        }
        last = l.frame;
        e.live[n] = l;
    }
    return e.live[0..n];
}
/// A track was removed. What it still plays elsewhere has to end.
fn forget(e: *Engine, t: *const Track) void {
    for (t.sounding, 0..) |lane, i| for (lane, 0..) |n, pitch| if (n > 0) {
        e.send(t, .{ .frame = 0, .on = false, .lane = @intCast(i), .pitch = @intCast(pitch), .velocity = 0, .drum = i == Track.drum_lane }, 0);
    };
}
/// Each track has three channels of its own, and all drums share channel 10.
/// After five tracks the channels start over.
fn channelOf(t: *const Track, n: sig.Note) u8 {
    if (n.drum) return 9;
    const c: u8 = @intCast((t.number.load(.monotonic) * 3 + n.lane) % 15);
    return if (c >= 9) c + 1 else c;
}
fn send(e: *Engine, t: *const Track, n: sig.Note, done: usize) void {
    const channel = channelOf(t, n);
    const held = &e.outside[channel][n.pitch];
    if (n.on) {
        // Another track holds this note, so it has to begin anew.
        if (held.* > 0) e.deliver(channel, n, false, done);
        held.* += 1;
    } else {
        held.* -|= 1;
        if (held.* > 0) return;
    }
    e.deliver(channel, n, n.on, done);
}
/// How many frames after the song the rack is heard.
fn behind(e: *const Engine) u32 {
    return if (e.plan) |p| p.late else 0;
}
fn deliver(e: *Engine, channel: u8, n: sig.Note, on: bool, done: usize) void {
    if (!e.sending.load(.acquire)) return;
    const time = if (e.time) |t| @max(e.due, t.heard + @as(u64, @intFromFloat(@as(f64, @floatFromInt(done + n.frame + e.behind())) * t.frame))) else 0;
    e.due = time;
    const message = [3]u8{ (if (on) @as(u8, 0x90) else 0x80) | channel, n.pitch, if (on) n.velocity else 64 };
    if (!e.outbox.push(.{ .time = time, .message = message })) e.lost.store(true, .release);
}
