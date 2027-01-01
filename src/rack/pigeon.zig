//! An instrument that stands outside of the computer. Its notes fly to one MIDI device,
//! on one channel, and its sound comes home by an input of the audio interface. That
//! takes a while, so the module says how long, and the rest of the song waits for it.
//!
//! The audio thread only writes down what has to be said. The engine hands that on, with
//! the time at which the device should get it.
const std = @import("std");
const Module = @import("module.zig");
const Label = @import("label.zig");
const sig = @import("signal.zig");
const midi = @import("midi");
const Atomic = std.atomic.Value;
const Member = midi.Mpe.Member;
const Pigeon = @This();

/// No device.
pub const nobody = 255;
/// Of the choices for the channel, the one where every key has a channel of its own.
const apart = 16;
pub const Said = struct { frame: u16, port: u8, message: [3]u8 };

const at = struct {
    const channel = 0;
    const home = 1;
    const gain = 2;
    const wait = 3;
    const bank = 4;
    const program = 5;
    const pan = 6;
    const mute = 7;
};
const channels = blk: {
    var all: [apart + 1][]const u8 = undefined;
    for (all[0..apart], 1..) |*x, i| x.* = std.fmt.comptimePrint("{d}", .{i});
    all[apart] = "MPE";
    break :blk all;
};
const homes = blk: {
    @setEvalBranchQuota(80000);
    const n = sig.inputs / Module.bank * Module.ways.len;
    var all: [1 + n][]const u8 = undefined;
    all[0] = "None";
    for (all[1..], 0..) |*x, i| x.* = Module.wayName(i);
    break :blk all;
};
pub const about: Module.Descriptor = .{
    .name = "Homing Pigeon",
    .what = "Synth outside",
    .words = "external instrument hardware midi out output send device channel program outboard analog",
    .in = &.{.{ .name = "Notes", .type = .notes }},
    .out = &.{.{ .name = "Out", .type = .audio }},
    .params = &.{
        .{ .name = "CHANNEL", .max = channels.len - 1, .initial = 0, .labels = &channels, .fixed = true },
        .{ .name = "RETURN", .max = homes.len - 1, .initial = 0, .labels = &homes, .fixed = true },
        .{ .name = "GAIN DB", .min = -36, .max = 36, .initial = 0 },
        .{ .name = "DELAY MS", .max = 1000, .initial = 0, .digits = 1, .fixed = true },
        .{ .name = "BANK", .max = 128, .initial = 0 },
        .{ .name = "PROGRAM", .max = 128, .initial = 0 },
        .{ .name = "PAN", .min = -100, .max = 100, .initial = 0 },
        .{ .name = "MUTE", .max = 1, .initial = 0, .labels = &.{ "Off", "On" } },
    },
};

/// Main thread: the device, which may not be there.
name: Label = .{},
/// Main-thread appearance. A suggested USB pair never selects an input.
widget_name: Label = .{},
widget_color: u32 = 0,
widget_kit: bool = false,
widget_part: u8 = 0,
widget_pair: u8 = 0,
widget_pads: [16]Label = @splat(.{}),
/// Zero for a rack instrument, otherwise its fixed slot in a MIDI channel.
/// Assigned before publishing. A channel never holds a pointer back.
layer: u2 = 0,
channel: ?*Module = null,
/// Set by the main thread: where that device is now.
port: Atomic(u8) = .init(nobody),
/// Set by the main thread: how many frames lie between a note and its sound in the rack,
/// without what the instrument itself takes, and how many of them are saved because the
/// notes leave before they would be heard. Zero while nothing comes home.
trip: Atomic(u32) = .init(0),
lead: Atomic(u32) = .init(0),
// Audio thread.
said: [1024]Said = undefined,
count: usize = 0,
/// There was no room for something, so nobody knows what still sounds.
spilt: bool = false,
/// The device and the channel that the notes go to, and what is held there.
to: u8 = nobody,
line: u8 = 0,
held: [16][128]u8 = @splat(@splat(0)),
/// The channels whose wheels have moved, and where each of them was put last.
moved: u16 = 0,
last: [16][midi.numbers]?[2]u8 = @splat(@splat(null)),
/// The bank and the program that it was told.
told: [2]i32 = @splat(0),
/// Which key each voice of an expressive keyboard holds.
fingers: [64]struct { member: Member, pitch: u7 } = undefined,
touches: usize = 0,
/// The last message is due then, and none overtakes another.
due: u64 = 0,
gain: Module.Glide = .{},
right: Module.Glide = .{},

/// A value copy for project snapshots and undo, independent of the MIDI destination.
pub const Widget = struct {
    name: Label = .{},
    color: u32 = 0,
    kit: bool = false,
    part: u8 = 0,
    pair: u8 = 0,
    /// MIDI pitches 36 through 51.
    pads: [16]Label = @splat(.{}),

    pub fn valid(w: *const Widget) bool {
        return w.color <= 0xffffff and w.part <= 5 and w.pair <= 128;
    }

    pub fn empty(w: *const Widget) bool {
        if (w.name.len != 0 or w.color != 0 or w.kit or w.part != 0 or w.pair != 0) return false;
        for (&w.pads) |*pad| if (pad.len != 0) return false;
        return true;
    }
};

pub fn widget(p: *const Pigeon) Widget {
    return .{ .name = p.widget_name, .color = p.widget_color, .kit = p.widget_kit, .part = p.widget_part, .pair = p.widget_pair, .pads = p.widget_pads };
}

pub fn setWidget(p: *Pigeon, w: *const Widget) void {
    p.widget_name = w.name;
    p.widget_color = w.color;
    p.widget_kit = w.kit;
    p.widget_part = w.part;
    p.widget_pair = w.pair;
    p.widget_pads = w.pads;
}

/// Keep the mixer controls alive across plan changes, deletion and undo.
pub fn attach(p: *Pigeon, channel: *Module) void {
    std.debug.assert(p.layer != 0 and p.channel == null and channel.kind == .channel);
    channel.refs += 1;
    p.channel = channel;
}

/// Main thread: the input that its sound comes home by, if there is one.
pub fn way(m: *const Module) ?u16 {
    const k = m.get(at.home);
    return if (k == 0) null else @intCast(k - 1);
}
/// Any thread: how long the instrument takes, in frames.
pub fn slowness(m: *const Module) u32 {
    return @intFromFloat(@round(@as(f32, @floatFromInt(m.get(at.wait))) / 10_000 * m.rate));
}
/// Main thread: how late its sound is.
pub fn late(p: *const Pigeon, m: *const Module) u32 {
    const trip = p.trip.load(.monotonic);
    return if (trip == 0 or m.get(at.home) == 0) 0 else trip + slowness(m);
}
/// Audio thread: how many frames after a note is heard in the rack its message is due.
/// `behind` is what the whole rack is late.
pub fn after(p: *const Pigeon, m: *const Module, behind: u32) i64 {
    if (p.late(m) > 0) return -@as(i64, p.lead.load(.monotonic));
    // The sound goes past the rack, so it has to be in time by itself.
    return @as(i64, behind) - slowness(m);
}

fn say(p: *Pigeon, frame: u16, message: [3]u8) void {
    if (p.count == p.said.len) {
        p.spilt = true;
        return;
    }
    p.said[p.count] = .{ .frame = frame, .port = p.to, .message = message };
    p.count += 1;
}
/// Whatever it holds ends, and the wheels go to rest.
fn let(p: *Pigeon) void {
    for (&p.held, 0..) |*keys, channel| for (keys, 0..) |*n, pitch| {
        if (n.* > 0) p.say(0, .{ 0x80 | @as(u8, @intCast(channel)), @intCast(pitch), 64 });
        n.* = 0;
    };
    while (p.moved != 0) : (p.moved &= p.moved - 1) p.say(0, .{ 0xb0 | @as(u8, @ctz(p.moved)), 121, 0 });
    p.last = @splat(@splat(null));
    p.touches = 0;
}
/// It is not in the rack any more.
pub fn leave(p: *Pigeon) void {
    p.count = 0;
    p.let();
    p.to = nobody;
}

pub fn process(p: *Pigeon, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const muted = m.nearest(at.mute) != 0;
    if (from == 0) {
        p.count = 0;
        // The channel handles its own return mute. MIDI also leaves the
        // computer, so close held notes on mute, solo or a backup launch.
        const cut = if (p.channel) |c| (if (ctx.backup != 0) ctx.backup != c.id else c.nearest(2) + c.nearest(4) > 0) else false;
        const port = if (muted or cut) nobody else p.port.load(.acquire);
        const line: u8 = @intCast(m.nearest(at.channel));
        const elsewhere = port != p.to or line != p.line;
        if (elsewhere or in.rewired) p.let();
        p.to = port;
        p.line = line;
        if (port != nobody) {
            p.dress(m, elsewhere);
            p.notes(in.notes[0..in.note_count]);
        }
    }
    const x = m.out[0].audio.data[0][from..to];
    const home: u16 = @intCast(m.nearest(at.home));
    const input = if (home > 0) ctx.input else null;
    const goal = if (muted) 0 else @exp2(m.heard(at.gain) / 6.0206);
    const pan = m.heard(at.pan) * 0.01;
    const left = goal * @min(1, 1 - pan);
    const right = goal * @min(1, 1 + pan);
    for (x, from..) |*y, i| {
        const gain = sig.Pair{ p.gain.next(left, m.rate), p.right.next(right, m.rate) };
        y.* = if (input) |*z| Module.channelsOf(z, Module.wayOf(home - 1), i) * gain else sig.both(0);
    }
}
/// The sound that it should have.
fn dress(p: *Pigeon, m: *const Module, anew: bool) void {
    const want = [2]i32{ m.nearest(at.bank), m.nearest(at.program) };
    if (!anew and std.meta.eql(want, p.told)) return;
    p.told = want;
    if (want[1] == 0) return;
    const channel: u8 = if (p.line == apart) 0 else p.line;
    if (want[0] > 0) {
        p.say(0, .{ 0xb0 | channel, 0, @intCast(want[0] - 1) });
        p.say(0, .{ 0xb0 | channel, 32, 0 });
    }
    p.say(0, .{ 0xc0 | channel, @intCast(want[1] - 1), 0 });
}
/// In the order of time. On one frame, keys end before wheels move and others begin, and
/// what belongs to a key comes after it.
fn notes(p: *Pigeon, lists: []const *const sig.Notes) void {
    var frame: u32 = 0;
    while (true) {
        var next: u32 = std.math.maxInt(u32);
        for (lists) |l| {
            for (l.slice()) |*n| if (n.frame >= frame) {
                next = @min(next, n.frame);
            };
            for (l.moves()) |*t| if (t.frame >= frame) {
                next = @min(next, t.frame);
            };
        }
        if (next == std.math.maxInt(u32)) return;
        for (lists) |l| for (l.slice()) |n| if (n.frame == next and !n.on) p.off(n);
        for (lists) |l| for (l.moves()) |*t| if (t.frame == next and !p.single(t)) p.turn(t);
        for (lists) |l| for (l.slice()) |n| if (n.frame == next and n.on) p.on(n);
        for (lists) |l| for (l.moves()) |*t| if (t.frame == next and p.single(t)) p.turn(t);
        frame = next + 1;
    }
}
/// Whether it is about one key that shares its channel with others.
fn single(p: *const Pigeon, t: *const sig.Turn) bool {
    return t.pitch != null and t.member.id == 0 or t.member.id != 0 and p.line < apart;
}
fn channelOf(p: *const Pigeon, member: Member) u4 {
    if (p.line < apart) return @intCast(p.line);
    return if (member.id != 0) member.channel else 0;
}
fn on(p: *Pigeon, n: sig.Note) void {
    const c = p.channelOf(n.member);
    const held = &p.held[c][n.pitch];
    // Somebody else holds this key, so it has to begin anew.
    if (held.* > 0) p.say(n.frame, .{ 0x80 | @as(u8, c), n.pitch, 64 });
    held.* +|= 1;
    p.say(n.frame, .{ 0x90 | @as(u8, c), n.pitch, @max(1, n.velocity) });
    if (n.member.id == 0 or p.touches == p.fingers.len) return;
    p.fingers[p.touches] = .{ .member = n.member, .pitch = n.pitch };
    p.touches += 1;
}
fn off(p: *Pigeon, n: sig.Note) void {
    const c = p.channelOf(n.member);
    const held = &p.held[c][n.pitch];
    if (held.* == 0) return;
    held.* -= 1;
    if (held.* == 0) p.say(n.frame, .{ 0x80 | @as(u8, c), n.pitch, if (n.member.id != 0) n.velocity else 64 });
    for (p.fingers[0..p.touches]) |*f| if (f.member == n.member) {
        p.touches -= 1;
        f.* = p.fingers[p.touches];
        break;
    };
}
fn turn(p: *Pigeon, t: *const sig.Turn) void {
    const c = p.channelOf(t.member);
    if (t.member.id != 0 and p.line < apart) {
        // On one channel, only the pressure can belong to a single key.
        if (t.number != midi.pressure) return;
        for (p.fingers[0..p.touches]) |*f| if (f.member == t.member) {
            var x = t.*;
            x.member = .{};
            x.pitch = f.pitch;
            return p.say(t.frame, x.message(c));
        };
        return;
    }
    const message = t.message(c);
    if (t.member.id == 0 and t.pitch == null) {
        // Several lanes may move the same wheel to the same place.
        const old = &p.last[c][t.number];
        if (old.*) |x| if (std.mem.eql(u8, &x, message[1..3])) return;
        old.* = message[1..3].*;
    }
    p.moved |= @as(u16, 1) << c;
    p.say(t.frame, message);
}
test {
    _ = @import("pigeon_tests.zig");
}
