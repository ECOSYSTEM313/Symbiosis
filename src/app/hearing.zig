//! Puts the ear of Starling to the test. Our own instruments play notes that nobody has
//! to write down, for they are made here, and Starling says what it hears.
const std = @import("std");
const starling = @import("starling");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Pair = @import("../rack/signal.zig").Pair;
const Score = starling.Score;
const Way = starling.Way;

const rate = 48000;
/// At 120 beats a minute.
const pace = 1920.0;
const Player = struct { way: Way, item: Session.Item, name: []const u8, kit: ?Kit = null, opens: bool = false };
/// Drums for the kick, the snare, the closed and the open hat.
const Kit = [4]Drum;
const Drum = @import("drums").Kind;
pub const players = [_]Player{
    .{ .way = .melody, .item = .{ .kind = .sh101 }, .name = "acid synth" },
    .{ .way = .melody, .item = .{ .voice = .string }, .name = "plucked string" },
    .{ .way = .melody, .item = .{ .voice = .fm }, .name = "FM" },
    .{ .way = .melody, .item = .{ .voice = .analog }, .name = "analog" },
    .{ .way = .bass, .item = .{ .kind = .sh101 }, .name = "acid synth" },
    .{ .way = .bass, .item = .{ .voice = .model_d }, .name = "analog mono" },
    .{ .way = .bass, .item = .{ .voice = .string }, .name = "plucked string" },
    .{ .way = .chords, .item = .{ .kind = .reef }, .name = "poly synth" },
    .{ .way = .chords, .item = .{ .voice = .string }, .name = "plucked string" },
    .{ .way = .chords, .item = .{ .voice = .fm }, .name = "FM" },
    .{ .way = .chords, .item = .{ .voice = .analog }, .name = "analog" },
    .{ .way = .hits, .item = .{ .kind = .drums }, .name = "first kit", .opens = true },
    .{ .way = .hits, .item = .{ .kind = .drums }, .name = "analog kit", .kit = .{ .hammerhead, .mutant_snare, .monster_hat, .monster_hat }, .opens = true },
    .{ .way = .hits, .item = .{ .kind = .drums }, .name = "digital kit", .kit = .{ .dust_kick, .dust_snare, .dust_hat, .dust_hat } },
    .{ .way = .hits, .item = .{ .kind = .drums }, .name = "chip kit", .kit = .{ .pulsar_kick, .pulsar_snare, .locust, .locust } },
    // Nothing was ever set by ear with these two.
    .{ .way = .hits, .item = .{ .kind = .drums }, .name = "held back 1", .kit = .{ .hammerhead, .butterfly_snare, .dust_hat, .dust_hat } },
    .{ .way = .hits, .item = .{ .kind = .drums }, .name = "held back 2", .kit = .{ .vampyre, .butterfly_snare, .monster_hat, .monster_hat }, .opens = true },
};
/// Alone, and in a room.
pub const Place = enum { dry, room };

/// Fills the clip, and tells what is in it.
fn write(alloc: std.mem.Allocator, c: *Track.Clip, lane: u2, way: Way, opens: bool, seed: u64, steps: u32) ![]Score.Want {
    var prng = std.Random.DefaultPrng.init(seed);
    const r = prng.random();
    var out: std.ArrayList(Score.Want) = .empty;
    errdefer out.deinit(alloc);
    const end = steps * 240 - 480;
    const major = [_]u7{ 0, 2, 4, 5, 7, 9, 11 };
    var at: u32 = 240;
    var place: i32 = 7;
    while (at < end) {
        const long = switch (way) {
            .hits => 240,
            .chords => ([_]u32{ 480, 960, 960, 1920 })[r.uintLessThan(usize, 4)],
            else => ([_]u32{ 240, 240, 480, 480, 720, 960 })[r.uintLessThan(usize, 6)],
        };
        var keys: [4]u7 = undefined;
        var n: usize = 1;
        switch (way) {
            .melody, .bass => {
                // Steps mostly, and a leap now and then. Every seventh one is the same key.
                const leap: i32 = if (r.uintLessThan(u32, 4) == 0) 5 else 2;
                if (r.uintLessThan(u32, 7) != 0) place += r.intRangeAtMost(i32, -leap, leap);
                place = std.math.clamp(place, 0, 14);
                const low: i32 = if (way == .bass) 28 else 55;
                keys[0] = @intCast(low + @divFloor(place, 7) * 12 + major[@intCast(@mod(place, 7))]);
            },
            .chords => {
                const root: usize = r.uintLessThan(usize, 7);
                n = 3 + r.uintLessThan(usize, 2);
                for (keys[0..n], 0..) |*k, i| {
                    const p = root + i * 2 + @as(usize, if (i > 0 and r.boolean()) 7 else 0);
                    k.* = @intCast(48 + p / 7 * 12 + major[p % 7]);
                }
                std.mem.sort(u7, keys[0..n], {}, std.sort.asc(u7));
                var kept: usize = 1;
                for (keys[1..n]) |k| if (k != keys[kept - 1]) {
                    keys[kept] = k;
                    kept += 1;
                };
                n = kept;
            },
            .hits => {
                n = 0;
                const step = at / 240 % 16;
                if (step % 8 == 0 or r.uintLessThan(u32, 8) == 0) {
                    keys[n] = starling.kick;
                    n += 1;
                }
                if (step % 8 == 4) {
                    keys[n] = starling.snare;
                    n += 1;
                }
                if (step % 2 == 0 or r.uintLessThan(u32, 4) == 0) {
                    keys[n] = if (step == 14 and opens and seed % 2 == 1) starling.open_hat else starling.closed_hat;
                    n += 1;
                }
            },
        }
        const rests = way != .hits and r.uintLessThan(u32, 8) == 0;
        if (!rests) for (keys[0..n]) |k| {
            const held: u32 = if (way == .hits) 120 else long * r.intRangeAtMost(u32, 55, 98) / 100;
            if (!c.add(.{ .lane = lane, .pitch = k, .velocity = r.intRangeAtMost(u7, 60, 120), .start = at, .length = held })) return error.TooManyNotes;
            try out.append(alloc, .{ .start = @as(f64, @floatFromInt(at)) / pace, .end = @as(f64, @floatFromInt(at + held)) / pace, .pitch = k });
        };
        at += long;
    }
    return out.toOwnedSlice(alloc);
}

pub const Trial = struct {
    frames: []Pair,
    want: []Score.Want,
    pub fn deinit(t: *const Trial, alloc: std.mem.Allocator) void {
        alloc.free(t.frames);
        alloc.free(t.want);
    }
};
/// Has one of them play so many bars.
pub fn play(alloc: std.mem.Allocator, p: Player, place: Place, seed: u64, bars: u32) !Trial {
    const s = try Session.blank(alloc, rate);
    defer s.destroy();
    s.out = try s.put(.out, 0, 0);
    s.engine.tempo.store(120, .monotonic);
    const k = try s.addTrack(.midi);
    const instrument = try s.load(k, p.item, null);
    @import("starling.zig").pitched(instrument);
    if (p.kit) |all| for (all, [_]u7{ starling.kick, starling.snare, starling.closed_hat, starling.open_hat }) |kind, key| try s.setPad(instrument.id, @intCast(key - 36), kind);
    if (place == .room) _ = try s.load(k, .{ .kind = .reverb }, null);
    try s.newClip(.{ .strip = k, .scene = 0 });
    const c = &s.strips.items[k].clips[0].?.body.notes.clip;
    c.sequencer = false;
    c.steps = @intCast(bars * 16);
    const lane: u2 = if (p.way == .hits) Track.drum_lane else s.outputLane(k, 0);
    const want = try write(alloc, c, lane, p.way, p.opens, seed, c.steps);
    errdefer alloc.free(want);
    const frames = try alloc.alloc(Pair, bars * 2 * rate);
    errdefer alloc.free(frames);
    s.launchScene(0);
    s.engine.playing.store(true, .release);
    var at: usize = 0;
    while (at < frames.len) : (at += 480) s.engine.render(frames[at..][0..480]);
    return .{ .frames = frames, .want = want };
}
pub fn judge(alloc: std.mem.Allocator, t: *const Trial, way: Way, sense: f32) !Score {
    var watch = starling.Watch{};
    var found = try starling.listen(alloc, t.frames, rate, way, &watch);
    defer found.deinit(alloc);
    return .of(alloc, t.want, found.notes, sense);
}
const usual = @import("starling.zig").usual;
test "our ears find most of what our instruments play, each at its own pitch" {
    const alloc = std.testing.allocator;
    // What the whole run gives is in Docs/RESEARCH_FEATURES.md. Here is only as much of it as shows
    // when something breaks.
    for ([_]struct { usize, f64 }{ .{ 0, 0.9 }, .{ 4, 0.8 }, .{ 7, 0.85 }, .{ 11, 0.8 }, .{ 13, 0.9 } }) |x| {
        const p = players[x[0]];
        const t = try play(alloc, p, .dry, 7, 4);
        defer t.deinit(alloc);
        const s = try judge(alloc, &t, p.way, usual);
        errdefer std.debug.print("{s}: {d} played, {d} heard, {d} right\n", .{ p.name, s.played, s.heard, s.notes });
        try std.testing.expect(s.both(s.notes) >= x[1]);
    }
}
pub fn tell(alloc: std.mem.Allocator, w: *std.Io.Writer, only: ?Way) !void {
    try w.writeAll("                       played  heard  begin F1  note F1  precision  recall  with end  octaves  late ms\n");
    for (std.enums.values(Way)) |way| {
        if (only != null and only != way) continue;
        var sum = Score{};
        for (players) |p| if (p.way == way) for (std.enums.values(Place)) |place| {
            var here = Score{};
            for (0..3) |seed| {
                const t = try play(alloc, p, place, 100 + seed, 12);
                defer t.deinit(alloc);
                here.add(try judge(alloc, &t, way, usual));
            }
            sum.add(here);
            var name: [40]u8 = undefined;
            try line(w, try std.fmt.bufPrint(&name, "{s}, {t}", .{ p.name, place }), &here);
        };
        try line(w, @tagName(way), &sum);
        try w.writeAll("\n");
        try w.flush();
    }
}
fn line(w: *std.Io.Writer, name: []const u8, s: *const Score) !void {
    const mean, const wide = s.delay();
    try w.print("{s:<22} {d:>6} {d:>6} {d:>9.3} {d:>8.3} {d:>10.3} {d:>7.3} {d:>9.3} {d:>8} {d:>5.1} ± {d:.1}\n", .{ name, s.played, s.heard, s.both(s.begins), s.both(s.notes), s.precision(s.notes), s.recall(s.notes), s.both(s.whole), s.octaves, mean * 1000, wide * 1000 });
}
