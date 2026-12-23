//! The open project: one MIDI track with its clips, and the rack behind it.
//! Main thread only, apart from what `engine` and the track share.
const std = @import("std");
const chrono = @import("clip");
const library = @import("grain");
const Engine = @import("../rack/engine.zig");
const Patch = @import("../rack/patch.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Clip = Track.Clip;
const Session = @This();
const Style = chrono.Flavor.Id;
pub const max_clips = 8;
pub const rows = 4;

/// A clip and the choices it was written from.
pub const Slot = struct { clip: Clip, style: Style, seed: u16 };
/// Modules stand on rows, side by side in this order.
pub const Place = struct { id: u32, row: u8 };

engine: Engine,
patch: Patch,
places: std.ArrayList(Place) = .empty,
clips: std.ArrayList(*Slot) = .empty,
/// The clip that is open in the editor, which is also the one that plays next.
open: usize = 0,
last_clip: u32 = 0,
/// Recorded notes move to the nearest sixteenth.
snap: bool = true,
track: *Module,
out: *Module,

pub fn create(alloc: std.mem.Allocator, rate: f64) !*Session {
    const s = try alloc.create(Session);
    errdefer alloc.destroy(s);
    s.* = .{
        .engine = .{ .alloc = alloc, .rate = rate },
        .patch = .{ .alloc = alloc, .rate = @floatCast(rate) },
        .track = undefined,
        .out = undefined,
    };
    errdefer s.clear();
    s.track = try s.put(.track, 0);
    const voices = try s.put(.voices, 0);
    const osc = try s.put(.analog, 0);
    const adsr = try s.put(.adsr, 0);
    const filter = try s.put(.filter, 1);
    const amp = try s.put(.amp, 1);
    const grain = try s.put(.grain, 1);
    const mix = try s.put(.mix, 1);
    const delay = try s.put(.delay, 1);
    s.out = try s.put(.out, 1);
    const p = &s.patch;
    // The melody, and what is played by hand, go through a patch of single
    // parts. Grain plays the other lanes.
    try p.connect(s.track, Track.first_lane, voices, 0);
    try p.connect(voices, 0, osc, 0);
    try p.connect(voices, 1, osc, 1);
    try p.connect(voices, 1, adsr, 0);
    try p.connect(osc, 0, filter, 0);
    try p.connect(adsr, 0, filter, 1);
    try p.connect(voices, 0, filter, 2);
    try p.connect(filter, 0, amp, 0);
    try p.connect(adsr, 0, amp, 1);
    try p.connect(voices, 2, amp, 2);
    for (Track.first_lane + 1..Track.first_lane + Track.lanes) |i| try p.connect(s.track, @intCast(i), grain, 0);
    try p.connect(amp, 0, mix, 0);
    try p.connect(grain, 0, mix, 1);
    // A tape echo made of cables: the mix feeds the delay, which feeds the mix.
    try p.connect(mix, 0, delay, 0);
    try p.connect(delay, 0, mix, 3);
    try p.connect(mix, 0, s.out, 0);
    // Leaves room for both voices at full swing.
    mix.set(0, 70);
    mix.set(1, 80);
    try s.newClip();
    s.slot().* = .{ .clip = .styled(.techno, 8222), .style = .techno, .seed = 8222 };
    s.slot().clip.id = s.last_clip;
    s.commit();
    try s.engine.publish(p);
    return s;
}
fn clear(s: *Session) void {
    const alloc = s.engine.alloc;
    s.engine.deinit();
    s.patch.deinit();
    for (s.clips.items) |c| alloc.destroy(c);
    s.clips.deinit(alloc);
    s.places.deinit(alloc);
}
/// Playback must have stopped calling the engine.
pub fn destroy(s: *Session) void {
    const alloc = s.engine.alloc;
    s.clear();
    alloc.destroy(s);
}

/// Adds a module at the end of a row. The caller publishes.
fn put(s: *Session, kind: Module.Kind, row: u8) !*Module {
    try s.places.ensureUnusedCapacity(s.engine.alloc, 1);
    const m = try s.patch.add(kind);
    s.places.appendAssumeCapacity(.{ .id = m.id, .row = row });
    if (kind == .grain) {
        // The clip decides the notes, so Grain must not add its own. Scatter
        // would snap to Grain's scale and its echo would double the patch's.
        const Id = library.controls.Id;
        for ([_]Id{ .scatter, .delay, .reverb, .size, .drums }, [_]i32{ 0, 0, 20, 45, 150 }) |id, v| m.set(@backingInt(id), v);
    }
    return m;
}
pub fn addModule(s: *Session, kind: Module.Kind, row: u8) !*Module {
    const m = try s.put(kind, row);
    errdefer s.drop(m.id);
    try s.engine.publish(&s.patch);
    return m;
}
fn drop(s: *Session, id: u32) void {
    s.patch.remove(id);
    for (s.places.items, 0..) |p, i| if (p.id == id) {
        _ = s.places.orderedRemove(i);
        return;
    };
}
/// The track and the last output stay.
pub fn fixed(s: *const Session, id: u32) bool {
    return id == s.track.id or id == s.out.id;
}
pub fn removeModule(s: *Session, id: u32) !void {
    if (s.fixed(id)) return;
    s.drop(id);
    try s.engine.publish(&s.patch);
}
/// Puts a module before another one, or at the end of a row.
pub fn moveModule(s: *Session, id: u32, row: u8, before: ?u32) void {
    if (before == id) return;
    const items = &s.places;
    for (items.items, 0..) |p, i| if (p.id == id) {
        _ = items.orderedRemove(i);
        break;
    };
    var at = items.items.len;
    if (before) |b| for (items.items, 0..) |p, i| if (p.id == b) {
        at = i;
    };
    items.insertAssumeCapacity(at, .{ .id = id, .row = row });
}
pub fn connect(s: *Session, cable: Patch.Cable) !void {
    const from = s.patch.find(cable.from) orelse return;
    const to = s.patch.find(cable.to) orelse return;
    try s.patch.connect(from, cable.output, to, cable.input);
    errdefer s.patch.disconnect(cable);
    try s.engine.publish(&s.patch);
}
pub fn disconnect(s: *Session, cable: Patch.Cable) !void {
    s.patch.disconnect(cable);
    try s.engine.publish(&s.patch);
}

pub fn slot(s: *const Session) *Slot {
    return s.clips.items[s.open];
}
fn midi(s: *const Session) *Track {
    return s.track.state.track;
}
/// Hands the open clip to playback. A different clip waits for the next bar.
pub fn commit(s: *Session) void {
    const t = s.midi();
    t.queued.store(s.slot().clip.id, .release);
    t.exchange.publish(&s.slot().clip);
}
/// An empty bar, for the keys or the sequencer to fill.
pub fn newClip(s: *Session) !void {
    if (s.clips.items.len == max_clips) return error.TooManyClips;
    const alloc = s.engine.alloc;
    try s.clips.ensureUnusedCapacity(alloc, 1);
    const c = try alloc.create(Slot);
    const seed: u16 = if (s.clips.items.len == 0) 1 else @truncate(chrono.music.random(s.slot().seed, 91));
    const style: Style = if (s.clips.items.len == 0) .techno else s.slot().style;
    s.last_clip += 1;
    c.* = .{ .clip = .styled(style, seed), .style = style, .seed = seed };
    c.clip.steps = 16;
    c.clip.sequencer = false;
    c.clip.id = s.last_clip;
    s.clips.appendAssumeCapacity(c);
    s.launch(s.clips.items.len - 1);
}
pub fn launch(s: *Session, i: usize) void {
    s.open = i;
    s.commit();
}
/// Whether this clip still waits for its bar.
pub fn waits(s: *const Session, i: usize) bool {
    return i == s.open and s.midi().current.load(.acquire) != s.clips.items[i].clip.id;
}
pub fn dress(s: *Session) void {
    const c = s.slot();
    c.clip.dress(c.style, c.seed);
    s.commit();
}
pub fn newSeed(s: *Session) void {
    s.slot().seed = @truncate(chrono.music.random(s.slot().seed, 77));
    s.dress();
}
pub fn nextStyle(s: *Session, by: i32) void {
    const n: i32 = @intCast(std.enums.values(Style).len);
    // The first entry means no style at all.
    const now: i32 = @backingInt(s.slot().style);
    s.slot().style = std.enums.values(Style)[@intCast(1 + @mod(now - 1 + by, n - 1))];
    s.dress();
}
/// In sixteenths. Notes past the end are kept for when the clip grows again.
pub fn setLength(s: *Session, steps: i32) void {
    const c = &s.slot().clip;
    const want: u16 = @intCast(std.math.clamp(steps, 1, Clip.max_steps));
    if (want == c.steps) return;
    c.steps = want;
    c.version +%= 1;
    s.commit();
}
pub fn toggleSequencer(s: *Session) void {
    const c = &s.slot().clip;
    c.sequencer = !c.sequencer;
    c.version +%= 1;
    s.commit();
}
pub fn clearPlayed(s: *Session) void {
    s.slot().clip.count = 0;
    s.commit();
}
pub fn lane(s: *const Session) usize {
    return s.midi().armed.load(.monotonic);
}
pub fn nextLane(s: *Session) void {
    s.midi().armed.store(@intCast((s.lane() + 1) % Track.lanes), .monotonic);
}
pub fn recording(s: *const Session) bool {
    return s.midi().recording.load(.monotonic);
}
pub fn record(s: *Session) void {
    const on = !s.recording();
    s.midi().recording.store(on, .release);
    if (on) s.engine.playing.store(true, .release);
}
/// Files what was recorded since the last call. True if there was anything.
pub fn collect(s: *Session) bool {
    var changed = false;
    while (s.midi().takes.pop()) |take| for (s.clips.items) |c| {
        if (c.clip.id != take.clip) continue;
        const step: f64 = Track.ticks_per_step;
        const length: f64 = @floatFromInt(c.clip.length());
        const start = if (s.snap) @round(take.start / step) * step else @round(take.start);
        changed = c.clip.add(.{
            .start = @intFromFloat(@mod(start, length)),
            .length = @intFromFloat(std.math.clamp(@round(take.end - take.start), 30, length)),
            .lane = take.lane,
            .pitch = take.pitch,
            .velocity = take.velocity,
        }) or changed;
        if (c == s.slot()) s.commit();
    };
    return changed;
}
/// Ticks since the open clip began, or null while it does not play.
pub fn where(s: *const Session) ?f64 {
    const at = s.engine.where() orelse return null;
    const t = s.midi();
    if (t.current.load(.acquire) != s.slot().clip.id) return null;
    return @max(0, at - @as(f64, @floatFromInt(t.began.load(.acquire))));
}
pub fn toggle(s: *Session) void {
    const on = !s.engine.playing.load(.monotonic);
    if (!on) s.midi().recording.store(false, .release);
    s.engine.playing.store(on, .release);
}
/// Whether the picture changes by itself: the song plays or a tail still sounds.
/// Free oscillators always run, so only the ends of the chain count.
pub fn busy(s: *const Session) bool {
    if (s.engine.playing.load(.monotonic) or s.engine.where() != null) return true;
    for ([_]*Module{ s.track, s.out }) |m| if (@as(f32, @bitCast(m.level.load(.monotonic))) > 0.002) return true;
    return false;
}
