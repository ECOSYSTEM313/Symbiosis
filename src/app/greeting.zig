//! The projects that a window opens with: a small song to play with, and for
//! "New" the empty tracks that one begins with. They are made with the same
//! steps as by hand, so everything in them can be changed.
const std = @import("std");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Label = @import("../rack/label.zig");

/// A knob by its name. In a patch of several parts, "adsr.DECAY" says which.
const Setting = struct { []const u8, i32 };
const Effect = struct { kind: Module.Kind, set: []const Setting = &.{} };
const Part = struct {
    name: []const u8,
    /// What plays, and which lane of the sequencer it hears.
    item: Session.Item,
    lane: u2,
    level: i32,
    sends: [2]i32,
    set: []const Setting = &.{},
    after: []const Effect = &.{},
    /// How the sequencer plays this lane.
    take: u2 = 0,
};
const Return = struct { name: []const u8, effect: Effect };
const returns = [_]Return{
    .{ .name = "A Caves", .effect = .{ .kind = .crystal_caves, .set = &.{ .{ "LEVEL", 100 }, .{ "MODEL", 1 }, .{ "DECAY", 52 } } } },
    .{ .name = "B Echo", .effect = .{ .kind = .echo, .set = &.{ .{ "MIX", 100 }, .{ "MODE", 1 }, .{ "FEEDBACK", 40 }, .{ "LOW CUT", 260 } } } },
};
const tempo = 130;
const style: Session.Style = .acid;
const seed = 303;
const band = [_]Part{
    .{ .name = "Drums", .item = .{ .kind = .drums }, .lane = Track.drum_lane, .level = 42, .sends = .{ 6, 0 } },
    .{ .name = Module.describe(.sh101).name, .item = .{ .kind = .sh101 }, .lane = 1, .level = 100, .sends = .{ 0, 14 }, .set = &.{
        .{ "CUTOFF", 300 }, .{ "RESO", 62 }, .{ "VCF ENV", 58 }, .{ "DECAY", 3000 }, .{ "SUSTAIN", 14 }, .{ "SUB", 30 }, .{ "GLIDE", 1 }, .{ "VOLUME", 100 },
    } },
    .{ .name = Module.describe(.grain).name, .item = .{ .kind = .grain }, .lane = 2, .level = 100, .sends = .{ 30, 0 }, .take = 2, .set = &.{.{ "CLOUD", 140 }} },
    .{ .name = "Pluck", .item = .{ .voice = .wavetable }, .lane = 0, .level = 95, .sends = .{ 18, 34 }, .set = &.{
        .{ "UNISON", 2 }, .{ "adsr.DECAY", 220 }, .{ "adsr.SUSTAIN", 12 }, .{ "filter.CUTOFF", 1200 }, .{ "amp.LEVEL", 60 },
    } },
};

/// The song on the timeline: so many bars of a scene, and which tracks play them.
const Section = struct { name: []const u8, scene: usize, bars: i64, tracks: []const usize };
const drums = 0;
const bass = 1;
const chords = 2;
const melody = 3;
const road = [_]Section{
    .{ .name = "Intro", .scene = 0, .bars = 4, .tracks = &.{ drums, chords } },
    .{ .name = "Acid", .scene = 0, .bars = 8, .tracks = &.{ drums, bass, chords, melody } },
    .{ .name = "Lift", .scene = 1, .bars = 4, .tracks = &.{ drums, bass, chords, melody } },
    .{ .name = "Break", .scene = 2, .bars = 4, .tracks = &.{ chords, melody } },
    .{ .name = "Peak", .scene = 3, .bars = 8, .tracks = &.{ drums, bass, chords, melody } },
    .{ .name = "Out", .scene = 0, .bars = 4, .tracks = &.{ bass, chords } },
};

/// Four tracks that play together, four scenes that are parts of one song, a timeline
/// on which they already are one, and two returns.
pub fn demo(alloc: std.mem.Allocator, rate: f64) !*Session {
    const s = try begin(alloc, rate, band.len);
    errdefer s.destroy();
    s.engine.tempo.store(tempo, .monotonic);
    for (&band) |*x| {
        const i = try s.addTrack(.midi);
        _ = try s.load(i, x.item, null);
        s.strips.items[i].name = .from(x.name);
        var room: [Session.longest]u32 = undefined;
        turn(s, s.instrument(i, &room), x.set);
        for (x.after) |e| try effect(s, i, e);
        const channel = s.strips.items[i].channel;
        channel.set(0, x.level);
        for (x.sends, Module.first_send..) |v, k| channel.set(k, v);
        for (std.enums.values(Session.Part), 0..) |part, scene| {
            try s.newClip(.{ .strip = i, .scene = scene });
            const n = s.slot().?;
            n.style = style;
            n.seed = seed;
            n.part = part;
            n.takes[x.lane] = x.take;
            n.clip.sequencer = true;
            n.clip.silent = ~(@as(u4, 1) << x.lane);
            s.dress();
            s.setLength(n.clip.settings.steps());
        }
    }
    try finish(s);
    var at: i64 = 0;
    for (&road) |*x| {
        const long = x.bars * Track.bar;
        for (x.tracks) |i| _ = try Session.Timeline.add(s, i, at, s.at(.{ .strip = i, .scene = x.scene }).?, long);
        _ = try Session.Timeline.mark(s, at, .from(x.name));
        at += long;
    }
    // The loudest part, for whoever tries the loop.
    Session.Timeline.repeat(s, 20 * Track.bar, 28 * Track.bar);
    s.launchScene(0);
    s.engine.playing.store(false, .release);
    s.show(.{ .strip = 1, .scene = 0 });
    return s;
}
/// Two tracks for notes, two for sounds, and the returns.
pub fn empty(alloc: std.mem.Allocator, rate: f64) !*Session {
    const s = try begin(alloc, rate, 4);
    errdefer s.destroy();
    for ([_]Session.Kind{ .midi, .midi, .audio, .audio }) |kind| _ = try s.addTrack(kind);
    try finish(s);
    s.show(.{ .strip = 0, .scene = 0 });
    return s;
}
/// Only the output. It stands below everything else, on two rows for each track.
fn begin(alloc: std.mem.Allocator, rate: f64, tracks: usize) !*Session {
    const s = try Session.blank(alloc, rate);
    errdefer s.destroy();
    s.out = try s.put(.out, @intCast(2 * (tracks + returns.len)), 0);
    return s;
}
/// The returns, and a limiter for the master.
fn finish(s: *Session) !void {
    for (returns) |r| {
        const i = try s.addTrack(.back);
        s.strips.items[i].name = .from(r.name);
        try effect(s, i, r.effect);
    }
    try effect(s, s.strips.items.len, .{ .kind = .limiter });
}
fn effect(s: *Session, i: usize, e: Effect) !void {
    const m = try s.load(i, .{ .kind = e.kind }, null);
    for (e.set) |x| std.debug.assert(m.setNamed(x[0], x[1]));
}
fn turn(s: *Session, all: []const u32, set: []const Setting) void {
    for (set) |x| for (all) |id| {
        const m = s.patch.find(id).?;
        const dot = std.mem.findScalar(u8, x[0], '.');
        if (dot) |k| if (!std.mem.eql(u8, x[0][0..k], @tagName(m.kind))) continue;
        if (m.setNamed(if (dot) |k| x[0][k + 1 ..] else x[0], x[1])) break;
    } else unreachable;
}

const testing = std.testing;
test "both projects play, are saved and come back" {
    const Project = @import("project.zig");
    const Pair = @import("../rack/signal.zig").Pair;
    for ([_]*const @TypeOf(demo){ &demo, &empty }, 0..) |make, k| {
        const s = try make(testing.allocator, 48000);
        defer s.destroy();
        try testing.expect(!s.engine.playing.load(.monotonic));
        const text = try Project.write(testing.allocator, s);
        defer testing.allocator.free(text);
        const again = try Project.read(testing.allocator, 48000, text);
        defer again.destroy();
        const twice = try Project.write(testing.allocator, again);
        defer testing.allocator.free(twice);
        try testing.expectEqual(s.strips.items.len, again.strips.items.len);
        // Two bars of it, without clipping.
        s.engine.playing.store(true, .release);
        var peak: f32 = 0;
        var buf: [512]Pair = undefined;
        for (0..350) |_| {
            s.engine.render(&buf);
            for (buf) |x| peak = @max(peak, @abs(x[0]), @abs(x[1]));
        }
        if (k == 0) try testing.expect(peak > 0.2 and peak < 1) else try testing.expectEqual(0, peak);
    }
}
test "every scene of the song has notes for every track" {
    const s = try demo(testing.allocator, 48000);
    defer s.destroy();
    const work = try testing.allocator.create(Track.Lister);
    defer testing.allocator.destroy(work);
    work.* = .{};
    for (s.strips.items) |*x| for (x.clips[0..if (x.sort() == .midi) 4 else 0]) |c| {
        const clip = &c.?.body.notes.clip;
        try testing.expect(work.sequence(clip, 0).len > 3);
        for (work.sequence(clip, 0)) |n| try testing.expect(clip.silent >> @intCast(n.lane) & 1 == 0);
    };
}
