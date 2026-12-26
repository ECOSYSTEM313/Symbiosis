//! Starling on a track: the sound goes through as it is, and what it plays comes out as
//! notes. A cable from them to a MIDI track lets any instrument play along.
const std = @import("std");
const starling = @import("starling");
const midi = @import("midi");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Live = starling.Live;
const Starling = @This();

/// The jack with the notes.
pub const notes = 1;
/// So many semitones the wheel of an instrument reaches, if nobody has changed that.
const reach = 2;
const ears = [_][]const u8{ "Anything", "Voice", "Guitar", "Bass", "Whistle", "Beats" };
comptime {
    std.debug.assert(ears.len == std.enums.values(Live.Ear).len);
}
pub const about = Module.Descriptor{
    .name = "Starling",
    .what = "Sound to notes",
    .words = "pitch to midi audio detect follower tracker voice sing hum guitar bass whistle beatbox trigger convert transcribe tuner",
    .in = &.{.{ .name = "In", .type = .audio }},
    .out = &.{ .{ .name = "Out", .type = .audio }, .{ .name = "Notes", .type = .notes }, .{ .name = "Pitch", .type = .cv }, .{ .name = "Gate", .type = .cv }, .{ .name = "Level", .type = .cv }, .{ .name = "Bright", .type = .cv } },
    .params = &.{
        .{ .name = "HEARS", .max = ears.len - 1, .initial = 0, .labels = &ears },
        .{ .name = "FLOOR DB", .min = -80, .max = -6, .initial = -45 },
        .{ .name = "STEADY", .min = 0, .max = 120, .initial = 18 },
        .{ .name = "BENDS", .max = 1, .initial = 0, .labels = &.{ "Off", "On" } },
        .{ .name = "VELO", .initial = 100 },
        .{ .name = "OCTAVE", .min = -4, .max = 4, .initial = 0 },
        .{ .name = "SOUND", .max = 1, .initial = 0, .labels = &.{ "Through", "Silent" } },
    },
};

live: Live,
/// Where each key that went down has gone to, so that it ends there too.
sent: ?struct { pitch: u7, drum: bool } = null,
bend: f32 = 0,
gain: Module.Glide = .{},
/// For the panel, as float bits: the pitch, or no number while there is none.
shown: std.atomic.Value(u32) = .init(@bitCast(std.math.nan(f32))),

pub fn create(alloc: std.mem.Allocator, rate: f32) !*Starling {
    const s = try alloc.create(Starling);
    s.* = .{ .live = .init(rate) };
    return s;
}
/// Main thread: what it hears now, in semitones like the keys.
pub fn hears(s: *const Starling) ?f32 {
    const v: f32 = @bitCast(s.shown.load(.monotonic));
    return if (std.math.isNan(v)) null else v;
}
pub fn process(s: *Starling, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    _ = ctx;
    const out = &m.out[notes].notes;
    if (from == 0) {
        out.clear();
        const ear: Live.Ear = @fromBackingInt(@intCast(m.nearest(0)));
        if (ear != s.live.set.ear or m.off.load(.monotonic)) for (s.live.quiet()) |e| s.tell(m, &e, 0);
        s.live.set = .{ .ear = ear, .floor = m.heard(1), .steady = m.heard(2) / 1000 };
    }
    const off = m.off.load(.monotonic);
    const goal: f32 = if (m.nearest(6) == 1 and !off) 0 else 1;
    for (from..to) |i| {
        const x = Module.finite(in.sum(0, i));
        m.out[0].audio.data[0][i] = x * sig.both(s.gain.next(goal, m.rate));
        if (!off) for (s.live.push((x[0] + x[1]) / 2)) |*e| s.tell(m, e, i);
        const l = &s.live;
        m.out[2].cv.data[0][i] = (l.pitch - 60) / 12;
        m.out[3].cv.data[0][i] = @floatFromInt(@intFromBool(l.key != null or l.drum != null));
        m.out[4].cv.data[0][i] = if (off) 0 else @min(1, l.level * std.math.sqrt2);
        m.out[5].cv.data[0][i] = l.bright;
    }
    const l = &s.live;
    s.shown.store(@bitCast(if (l.key != null and l.heard) l.pitch else std.math.nan(f32)), .monotonic);
    const wants = if (m.nearest(3) == 1 and l.key != null and l.heard) std.math.clamp((l.pitch - @as(f32, @floatFromInt(l.key.?))) / reach, -1, 1) else if (l.key != null and m.nearest(3) == 1) s.bend else 0;
    // Steps of two cents, or it would never stand still.
    if (@abs(wants - s.bend) > 0.01 or wants == 0 and s.bend != 0) s.turn(m, wants, to - 1);
}
fn turn(s: *Starling, m: *Module, to: f32, i: usize) void {
    if (m.out[notes].notes.turn(.{ .frame = @intCast(i), .lane = 0, .number = midi.bend, .value = to })) s.bend = to;
}
fn tell(s: *Starling, m: *Module, e: *const Live.Event, i: usize) void {
    const out = &m.out[notes].notes;
    const frame: u16 = @intCast(i);
    if (!e.on) {
        const k = s.sent orelse return;
        _ = out.push(.{ .frame = frame, .on = false, .lane = 0, .pitch = k.pitch, .velocity = 0, .drum = k.drum, .late = e.late });
        s.sent = null;
        return;
    }
    const pitch = if (e.drum) e.pitch else std.math.clamp(@as(i32, e.pitch) + 12 * m.nearest(5), 0, 127);
    const share = m.heard(4) / 100;
    const velocity = 100 + (@as(f32, @floatFromInt(e.velocity)) - 100) * share;
    s.sent = .{ .pitch = @intCast(pitch), .drum = e.drum };
    _ = out.push(.{ .frame = frame, .on = true, .lane = 0, .pitch = @intCast(pitch), .velocity = @intFromFloat(std.math.clamp(@round(velocity), 1, 127)), .drum = e.drum, .late = e.late });
}
test {
    _ = @import("starling_tests.zig");
}
