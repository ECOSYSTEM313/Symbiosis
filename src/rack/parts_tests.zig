//! Parts of a sound on tracks of their own: together they have to sound like the
//! whole, whatever the clips do with it.
const std = @import("std");
const sig = @import("signal.zig");
const Patch = @import("patch.zig");
const Engine = @import("engine.zig");
const Tape = @import("tape.zig");
const Sound = Tape.Sound;
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const bar = 96000;

/// So many audio tracks that lead to one output.
const Rig = struct {
    engine: Engine,
    patch: Patch,
    tapes: [4]*Tape = undefined,
    fn init(r: *Rig, count: usize, tempo: u32) !void {
        r.* = .{ .engine = .{ .alloc = alloc, .rate = 48000 }, .patch = .{ .alloc = alloc, .rate = 48000 } };
        const out = try r.patch.add(.out);
        out.set(0, 100);
        for (r.tapes[0..count]) |*t| {
            const m = try r.patch.add(.tape);
            try r.patch.connect(m, 0, out, 0);
            t.* = m.state.tape;
        }
        r.engine.tempo.store(@floatFromInt(tempo), .monotonic);
        try r.engine.publish(&r.patch);
    }
    fn deinit(r: *Rig) void {
        r.engine.deinit();
        r.patch.deinit();
    }
    fn render(r: *Rig, out: []Pair) void {
        r.engine.playing.store(true, .release);
        var i: usize = 0;
        while (i < out.len) : (i += 480) r.engine.render(out[i..@min(out.len, i + 480)]);
    }
};
/// Hits at 124 beats per minute, a tone below them and another above, and what
/// each of the three is in a part of that.
const Song = struct {
    whole: *Sound,
    parts: [3]*Sound,
    /// Far enough before what the clips play for the longest window.
    const from = 26_000;
    fn init(rate: f32) !Song {
        const frames = try alloc.alloc(Pair, 400_000);
        var parts: [3][]Pair = undefined;
        for (&parts) |*p| p.* = try alloc.alloc(Pair, 300_000);
        const beat = rate * 60 / 124;
        for (frames, 0..) |*x, i| {
            const n: f32 = @floatFromInt(i);
            const since = @mod(n, beat);
            const three = [3]Pair{
                sig.both(0.5 * @sin(since * 0.05) * @exp(-since / 3000)),
                .{ 0.2 * @sin(n * 0.011), 0.2 * @cos(n * 0.011) },
                .{ 0.1 * @sin(n * 0.093) * @abs(@sin(n * 0.00007)), 0 },
            };
            x.* = three[0] + three[1] + three[2];
            if (i >= from and i < from + 300_000) for (parts, three) |p, y| {
                p[i - from] = y;
            };
        }
        const whole = try Sound.init(alloc, "Song 124", rate, frames);
        var s = Song{ .whole = whole, .parts = undefined };
        for (&s.parts, parts, [_]Sound.Stream{ .drums, .bass, .rest }) |*to, p, stream| to.* = try .part(alloc, "Part", rate, p, .{ .sound = whole, .from = from, .stream = stream });
        return s;
    }
    fn deinit(s: *const Song) void {
        for (s.parts) |p| p.release();
        s.whole.release();
    }
};
/// How far two sounds are apart, in decibels below the first.
fn apart(a: []const Pair, b: []const Pair) f64 {
    var all: f64 = 0;
    var off: f64 = 0;
    for (a, b) |x, y| {
        all += @reduce(.Add, x * x);
        off += @reduce(.Add, (x - y) * (x - y));
    }
    return 10 * @log10(@max(off, 1e-30) / all);
}
const Pin = Tape.Pins.Pin;
const bends = [_]Pin{ .{ .frame = 100, .at = 50 }, .{ .frame = 60_000, .at = 52_000.25 }, .{ .frame = 81_000, .at = 90_000 }, .{ .frame = 150_000, .at = 141_000 }, .{ .frame = 390_000, .at = 400_000 } };
test "the parts of a sound add up to it in every mode, at every tempo, in both directions" {
    const Case = struct { tempo: u32, up: i32 = 0, back: bool = false, rate: f32 = 48000, at: u32 = 33_000, pins: []const Pin = &.{} };
    for ([_]Case{ .{ .tempo = 124 }, .{ .tempo = 140 }, .{ .tempo = 97 }, .{ .tempo = 130, .up = 3 }, .{ .tempo = 118, .back = true }, .{ .tempo = 133, .rate = 44100 }, .{ .tempo = 104, .at = 90_000 }, .{ .tempo = 124, .pins = &bends }, .{ .tempo = 131, .pins = &bends }, .{ .tempo = 109, .pins = &bends, .back = true } }) |c| {
        const song = try Song.init(c.rate);
        defer song.deinit();
        const list = try Tape.Pins.create(alloc, c.pins);
        defer if (list) |p| p.release();
        // A part has them where the whole does.
        var own: [bends.len]Pin = undefined;
        for (c.pins, own[0..c.pins.len]) |p, *q| q.* = .{ .frame = p.frame - Song.from, .at = p.at - Song.from };
        const lists = try Tape.Pins.create(alloc, own[0..c.pins.len]);
        defer if (lists) |p| p.release();
        for (std.enums.values(Tape.Warp)) |warp| {
            var clip = Tape.Clip{ .id = 1, .steps = 32, .warp = warp, .transpose = c.up, .reverse = c.back };
            var sounds: [2][]Pair = undefined;
            for (&sounds, 0..) |*out, together| {
                var r: Rig = undefined;
                try r.init(if (together == 1) 3 else 1, c.tempo);
                defer r.deinit();
                // By chance, the grains of the whole fall elsewhere than those of the
                // parts. As a part of itself, it goes along with them.
                const alike = try Sound.part(alloc, "All of it", c.rate, try alloc.dupe(Pair, song.whole.frames), .{ .sound = song.whole, .stream = .rest });
                defer alike.release();
                for (r.tapes[0..if (together == 1) 3 else 1], 0..) |t, k| {
                    clip.comp = .one(.{ .sound = if (together == 1) song.parts[k] else if (warp == .texture) alike else song.whole, .from = if (together == 1) c.at - Song.from else c.at, .tempo = 12400, .pins = if (together == 1) lists else list });
                    // It has played something else before.
                    t.random +%= @intCast(k * 77);
                    t.give(&clip);
                }
                out.* = try alloc.alloc(Pair, 5 * bar);
                r.render(out.*);
            }
            defer for (sounds) |x| alloc.free(x);
            try expect(apart(sounds[0], sounds[1]) < -120);
        }
    }
}
test "a track goes on with what another one has played so far, in the middle of a bar" {
    const song = try Song.init(48000);
    defer song.deinit();
    var r: Rig = undefined;
    try r.init(2, 120);
    defer r.deinit();
    const clip = Tape.Clip{ .id = 1, .comp = .one(.{ .sound = song.whole, .tempo = 12400 }), .steps = 24, .warp = .beats };
    // The first one plays the whole time, and for the second a clip of its own.
    r.tapes[0].give(&clip);
    const other = Tape.Clip{ .id = 2, .comp = .one(.{ .sound = song.parts[1], .tempo = 12400 }), .steps = 16 };
    r.tapes[1].give(&other);
    const out = try alloc.alloc(Pair, 3 * bar);
    defer alloc.free(out);
    r.render(out[0 .. bar + 10_080]);
    var silent = clip;
    silent.comp.takes[0].muted = true;
    r.tapes[0].give(&silent);
    var next = clip;
    next.id = 3;
    r.tapes[1].former.store(r.tapes[0].began.load(.monotonic), .release);
    r.tapes[1].give(&next);
    r.render(out[bar + 10_080 ..]);
    try std.testing.expectEqual(3, r.tapes[1].current.load(.monotonic));
    try std.testing.expectEqual(r.tapes[0].began.load(.monotonic), r.tapes[1].began.load(.monotonic));

    var alone: Rig = undefined;
    try alone.init(1, 120);
    defer alone.deinit();
    alone.tapes[0].give(&clip);
    const want = try alloc.alloc(Pair, 3 * bar);
    defer alloc.free(want);
    alone.render(want);
    // From the next hit on, there is no difference.
    try expect(apart(want[bar + 34_080 ..], out[bar + 34_080 ..]) < -120);
    // Another clip waits for the bar as always.
    r.tapes[1].give(&other);
    var more: [4800]Pair = undefined;
    r.render(&more);
    try std.testing.expectEqual(3 * 3840, r.tapes[1].began.load(.monotonic));
}
