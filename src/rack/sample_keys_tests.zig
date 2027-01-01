//! What the sampling keyboard promises: notes in tune to the cent, loops without a seam,
//! sounds that keep their length or their vowels, and nothing that breaks.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Keys = Module.SampleKeys;
const Map = Keys.Map;
const Pair = sig.Pair;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const alloc = std.testing.allocator;
const tau = std.math.tau;

fn hzOf(key: f64) f64 {
    return 440 * @exp2((key - 69) / 12);
}
/// A reed: harmonics that stay, after a short attack.
fn reed(key: f64, rate: u32, seconds: f64) !*Map.Own {
    const n: usize = @intFromFloat(seconds * @as(f64, @floatFromInt(rate)));
    const x = try alloc.alloc(f32, n);
    defer alloc.free(x);
    for (x, 0..) |*v, i| {
        const t = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(rate));
        const p = tau * hzOf(key) * t;
        v.* = @floatCast(0.5 * @min(1, t / 0.02) * (@sin(p) + 0.5 * @sin(2 * p + 1) + 0.25 * @sin(3 * p + 2)));
    }
    return .init(alloc, "Reed", rate, x);
}
const Rig = struct {
    m: *Module,
    in: *Module.Inputs,
    notes: *sig.Notes,
    at: usize = 0,

    fn init(map: ?*Map) !Rig {
        const in = try alloc.create(Module.Inputs);
        errdefer alloc.destroy(in);
        in.* = .{ .values = undefined, .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
        const notes = try alloc.create(sig.Notes);
        errdefer alloc.destroy(notes);
        notes.* = .{};
        in.notes[0] = notes;
        const m = try Module.create(alloc, .sample_keys, 7, 48000);
        m.offline = true;
        if (map) |x| m.state.sample_keys.give(x);
        return .{ .m = m, .in = in, .notes = notes };
    }
    fn deinit(r: *Rig) void {
        r.m.release();
        alloc.destroy(r.in);
        alloc.destroy(r.notes);
    }
    fn set(r: *Rig, name: []const u8, v: i32) void {
        std.debug.assert(r.m.setNamed(name, v));
    }
    fn key(r: *Rig, on: bool, pitch: u7, velocity: u7) void {
        _ = r.notes.push(.{ .frame = 0, .lane = 0, .drum = false, .on = on, .pitch = pitch, .velocity = velocity });
    }
    fn run(r: *Rig, out: []Pair) void {
        var n: usize = 0;
        while (n < out.len) : (n += sig.block) {
            const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block };
            r.m.process(r.in, &ctx, 0, sig.block);
            r.notes.clear();
            const part = out[n..@min(out.len, n + sig.block)];
            @memcpy(part, r.m.out[0].audio.data[0][0..part.len]);
        }
    }
};
/// The pitch of what is heard, by the same ear that tunes the sounds, on another rate.
fn pitchOf(x: []const Pair) !f32 {
    const y = try alloc.alloc(f32, x.len);
    defer alloc.free(y);
    for (y, x) |*to, v| to.* = v[0];
    return Map.heard(y, 48000) orelse error.NoPitch;
}
/// The strength of one pitch.
fn strength(x: []const Pair, hz: f64) f64 {
    var a: f64 = 0;
    var b: f64 = 0;
    for (x, 0..) |v, i| {
        const t = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(x.len));
        const w = 0.5 - 0.5 * @cos(tau * t);
        const p = tau * hz * @as(f64, @floatFromInt(i)) / 48000;
        a += v[0] * w * @cos(p);
        b += v[0] * w * @sin(p);
    }
    return 4 * @sqrt(a * a + b * b) / @as(f64, @floatFromInt(x.len));
}

test "a sound is tuned by listening, to a cent, at any rate" {
    for ([_]f64{ 33.17, 45, 57.38, 69, 76.61, 88.25 }) |key| for ([_]u32{ 22050, 44100, 96000 }) |rate| {
        const own = try reed(key, rate, 1);
        const map = try Map.single(alloc, own, null);
        own.destroy();
        defer map.destroy();
        errdefer std.debug.print("{d} at {d}: {d}\n", .{ key, rate, map.zones[0].root });
        try expect(@abs(map.zones[0].root - key) < 0.02);
        // What the file said about itself keeps its octave, and its cents if it has any.
        const sure = try Map.single(alloc, map.zones[0].own, 52.5);
        defer sure.destroy();
        try equal(52.5, sure.zones[0].root);
    };
}
test "every key plays in tune, as tape, with its length and with its voice" {
    const own = try reed(57.38, 44100, 1.5);
    const map = try Map.single(alloc, own, null);
    own.destroy();
    var rig = try Rig.init(map);
    defer rig.deinit();
    const out = try alloc.alloc(Pair, 48000);
    defer alloc.free(out);
    for (0..3) |way| {
        rig.set("STRETCH", @intCast(way));
        for ([_]u7{ 45, 57, 60, 69, 76 }) |key| {
            rig.key(true, key, 127);
            rig.run(out);
            const got = try pitchOf(out[12000..]);
            errdefer std.debug.print("way {d}, key {d}: {d}\n", .{ way, key, got });
            try expect(@abs(got - @as(f32, @floatFromInt(key))) < 0.05);
            rig.key(false, key, 0);
            rig.run(out);
        }
    }
}
test "a loop is found that nobody hears, and sounds that die away get none" {
    const own = try reed(57.38, 44100, 2);
    const map = try Map.single(alloc, own, null);
    own.destroy();
    try expect(map.zones[0].loop != null);
    var rig = try Rig.init(map);
    defer rig.deinit();
    const out = try alloc.alloc(Pair, 48000 * 6);
    defer alloc.free(out);
    rig.key(true, 57, 127);
    rig.run(out);
    // Nowhere between the harmonics is anything, although it goes round again and again.
    const hz = hzOf(57);
    const late = out[48000..];
    const whole = strength(late, hz);
    try expect(whole > 0.1);
    for ([_]f64{ 0.5, 1.5, 2.5, 7.3 }) |n| try expect(strength(late, hz * n) < whole * 0.003);
    var least: f32 = 1;
    var i: usize = 0;
    while (i + 480 <= late.len) : (i += 480) {
        var top: f32 = 0;
        for (late[i..][0..480]) |v| top = @max(top, @abs(v[0]));
        least = @min(least, top);
    }
    try expect(least > 0.7 * whole);

    var x: [48000]f32 = undefined;
    for (&x, 0..) |*v, k| {
        const t = @as(f32, @floatFromInt(k)) / 48000;
        v.* = @exp(-t * 6) * @sin(tau * 220 * t);
    }
    const pluck = try Map.Own.init(alloc, "Pluck", 48000, &x);
    defer pluck.destroy();
    const b = try Map.single(alloc, pluck, null);
    defer b.destroy();
    try equal(null, b.zones[0].loop);
}
test "a loop of one cycle from a file is played to the frame" {
    // Forty-eight frames make one cycle, and nothing stands in front of the loop.
    var x: [48]f32 = undefined;
    for (&x, 0..) |*v, i| v.* = 0.7 * @sin(tau * @as(f32, @floatFromInt(i)) / 48);
    const own = try Map.Own.init(alloc, "Cycle", 48000, &x);
    own.loop = .{ 0, 48 };
    const map = try Map.create(alloc, &.{.{ .own = own, .root = 83.213, .loop = .{ 0, 48 } }});
    own.destroy();
    var rig = try Rig.init(map);
    defer rig.deinit();
    rig.key(true, 76, 127);
    var out: [48000]Pair = undefined;
    rig.run(&out);
    const hz = 1000 * @exp2((76.0 - 83.213) / 12.0);
    const whole = strength(out[4800..], hz);
    try expect(whole > 0.1);
    for ([_]f64{ 2, 3, 5, 0.5 }) |n| try expect(strength(out[4800..], hz * n) < 0.001 * whole);
}
test "SAME LENGTH keeps the time, and SAME VOICE also keeps the vowels" {
    // Pulses at a pitch through a resonance at 900 Hz that is not to move.
    const rate = 48000;
    const n = rate * 2;
    const x = try alloc.alloc(f32, n);
    defer alloc.free(x);
    const hz = hzOf(48);
    var phase: f64 = 0;
    var s1: f64 = 0;
    var s2: f64 = 0;
    const r = 0.985;
    for (x) |*v| {
        phase += hz / rate;
        var pulse: f64 = 0;
        if (phase >= 1) {
            phase -= 1;
            pulse = 1;
        }
        const y = pulse + 2 * r * @cos(tau * 900.0 / 48000.0) * s1 - r * r * s2;
        s2 = s1;
        s1 = y;
        v.* = @floatCast(y * 0.05);
    }
    const own = try Map.Own.init(alloc, "Vowel", rate, x);
    const map = try Map.single(alloc, own, null);
    own.destroy();
    var rig = try Rig.init(map);
    defer rig.deinit();
    rig.set("LOOP", 0);
    const out = try alloc.alloc(Pair, 48000 * 3);
    defer alloc.free(out);
    var ends: [3]usize = undefined;
    var peaks: [3]f64 = undefined;
    for (&ends, &peaks, 0..) |*end, *peak, way| {
        rig.set("STRETCH", @intCast(way));
        rig.key(true, 60, 127);
        rig.run(out);
        end.* = out.len;
        while (end.* > 0 and @abs(out[end.* - 1][0]) < 1e-3) end.* -= 1;
        var best: f64 = 0;
        for (1..12) |k| {
            const f = hzOf(60) * @as(f64, @floatFromInt(k));
            const v = strength(out[9600..38400], f);
            if (v > best) {
                best = v;
                peak.* = f;
            }
        }
        rig.key(false, 60, 0);
        rig.run(out[0..9600]);
    }
    errdefer std.debug.print("ends {any} peaks {any}\n", .{ ends, peaks });
    try expect(ends[0] < 49000);
    for (ends[1..]) |end| try expect(end > 93000 and end < 99000);
    // An octave higher, tape moves the resonance along.
    try expect(peaks[0] > 1500 and peaks[1] > 1500);
    try expect(peaks[2] > 700 and peaks[2] < 1150);
}
test "high keys have no tones in them that the sound does not have" {
    // Bright: what passes half of the rate comes back at other places with a plain reader.
    const rate = 48000;
    var x: [rate]f32 = undefined;
    for (&x, 0..) |*v, i| v.* = 0.5 * @sin(tau * 9000 * @as(f32, @floatFromInt(i)) / rate);
    const own = try Map.Own.init(alloc, "Bright", rate, &x);
    const map = try Map.create(alloc, &.{.{ .own = own, .root = 60 }});
    own.destroy();
    var rig = try Rig.init(map);
    defer rig.deinit();
    // Two octaves up it would be at 36 kHz, which folds back to 12 kHz.
    rig.key(true, 84, 127);
    var out: [9600]Pair = undefined;
    rig.run(&out);
    try expect(strength(out[500..], 12000) < 0.0005);
    rig.key(false, 84, 0);
    rig.run(&out);
    rig.key(true, 72, 127);
    rig.run(&out);
    try expect(strength(out[500..], 18000) > 0.05);
}
test "every key and strength finds its zone, those on top of each other take turns" {
    const own = try reed(60, 48000, 0.3);
    defer own.destroy();
    const map = try Map.create(alloc, &.{
        .{ .own = own, .low = 0, .high = 59, .root = 48 },
        .{ .own = own, .low = 60, .high = 127, .soft = 1, .loud = 64, .root = 72 },
        .{ .own = own, .low = 60, .high = 127, .soft = 65, .loud = 127, .root = 72 },
        .{ .own = own, .low = 60, .high = 127, .soft = 65, .loud = 127, .root = 73 },
    });
    defer map.destroy();
    for (0..128) |key| for (1..128) |force| {
        const z = map.find(@intCast(key), @intCast(force), 0, 0).?;
        try expect(z.has(@intCast(key), @intCast(force)));
        const second = map.find(@intCast(key), @intCast(force), 1, 0).?;
        try equal(key >= 60 and force >= 65, z != second);
    };
    // A new one shares the keys with its neighbors, and is put on the key of its own pitch.
    const high = try reed(84.3, 48000, 0.5);
    defer high.destroy();
    const more = try map.with(alloc, high, null, null);
    defer more.destroy();
    const z = more.zones[4];
    try expect(@abs(z.root - 84.3) < 0.03 and z.low == 79 and z.high == 127);
    try equal(78, more.zones[3].high);
    // On the key of somebody else, it is still in tune.
    const low = try map.with(alloc, high, null, 36);
    defer low.destroy();
    try expect(@abs(low.zones[4].root - 36.3) < 0.03);
}
test "LAYER FADE plays both strengths near their border, as loud as one" {
    const a = try reed(60, 48000, 1);
    defer a.destroy();
    const b = try reed(67, 48000, 1);
    defer b.destroy();
    const map = try Map.create(alloc, &.{ .{ .own = a, .soft = 1, .loud = 64, .root = 60 }, .{ .own = b, .soft = 65, .loud = 127, .root = 60 } });
    var rig = try Rig.init(map);
    defer rig.deinit();
    rig.set("TOUCH", 0);
    rig.set("LAYER FADE", 20);
    var out: [24000]Pair = undefined;
    for ([_]u7{ 20, 64, 65, 110 }, [_][2]bool{ .{ true, false }, .{ true, true }, .{ true, true }, .{ false, true } }) |force, both| {
        rig.key(true, 60, force);
        rig.run(&out);
        for (both, [_]f64{ 60, 67 }) |there, key| try expect((strength(out[4800..], hzOf(key)) > 0.05) == there);
        rig.key(false, 60, 0);
        rig.run(&out);
    }
}
test "what comes in through the jack becomes a sound, with the moment before it" {
    var rig = try Rig.init(null);
    defer rig.deinit();
    const k = rig.m.state.sample_keys;
    try k.arm(alloc, 48000);
    var out: [sig.block]Pair = undefined;
    rig.in.count[3] = 1;
    var t: usize = 0;
    for (0..800) |block| {
        for (0..sig.block) |i| {
            const on = block >= 50 and block < 700;
            rig.in.values[3][0][i] = if (on) .{ 0.4 * @sin(tau * 220 * @as(f32, @floatFromInt(t)) / 48000), 0 } else @splat(0);
            t += 1;
        }
        rig.run(&out);
        if (block == 20) try equal(Keys.Deck.State.armed, k.deck.state.load(.acquire));
        if (block == 60) try equal(Keys.Deck.State.rolling, k.deck.state.load(.acquire));
        if (block == 750) k.stop();
    }
    try equal(Keys.Deck.State.done, k.deck.state.load(.acquire));
    const own = (try k.recorded(alloc, "Take", 48000)).?;
    defer own.destroy();
    try expect(own.right != null);
    const map = try Map.single(alloc, own, null);
    defer map.destroy();
    try expect(@abs(map.zones[0].root - 57) < 0.02);
    // The silence in front is not played.
    try expect(map.zones[0].from > 500 and map.zones[0].from < 1100);
    // Nothing came: no sound, and it can wait again.
    try k.arm(alloc, 48000);
    rig.in.count[3] = 0;
    rig.run(&out);
    k.stop();
    rig.run(&out);
    try equal(null, try k.recorded(alloc, "Take", 48000));
}
test "no setting breaks it, and a stolen voice does not click" {
    const own = try reed(57, 44100, 0.6);
    const map = try Map.single(alloc, own, null);
    own.destroy();
    var rig = try Rig.init(map);
    defer rig.deinit();
    var random = std.Random.DefaultPrng.init(5);
    const r = random.random();
    var out: [1024]Pair = undefined;
    for (0..1500) |_| {
        for (0..4) |_| {
            const i = r.uintLessThan(usize, Keys.count);
            const p = &Keys.params[i];
            rig.m.set(i, r.intRangeAtMost(i32, p.min, p.max));
        }
        rig.key(r.boolean(), r.int(u7), r.intRangeAtMost(u7, 1, 127));
        rig.run(&out);
        for (out) |v| try expect(std.math.isFinite(v[0]) and std.math.isFinite(v[1]) and @abs(v[0]) < 50);
    }
    for (Keys.params, 0..) |p, i| rig.m.set(i, p.initial);
    rig.in.rewired = true;
    rig.run(&out);
    rig.in.rewired = false;
    rig.set("VOICES", 1);
    var long: [24000]Pair = undefined;
    rig.key(true, 45, 127);
    rig.run(&long);
    const before = long[long.len - 1][0];
    rig.key(true, 50, 127);
    rig.run(&long);
    try expect(@abs(long[0][0] - before) < 0.06);
}

test "a wave of one cycle is looped and tuned by its length, and a short hit is not taken for one" {
    var x: [600]f32 = undefined;
    for (&x, 0..) |*v, i| v.* = 0.5 * @sin(@as(f32, tau) * @as(f32, @floatFromInt(i)) / 600) + 0.2 * @sin(@as(f32, tau) * 5 * @as(f32, @floatFromInt(i)) / 600);
    const wave = try Map.Own.light(alloc, "Cycle", 44100, &x, &x);
    defer wave.destroy();
    // Such files often claim that they are a middle C.
    const map = try Map.single(alloc, wave, 60);
    defer map.destroy();
    try std.testing.expectApproxEqAbs(69 + 12 * @log2(73.5 / 440.0), map.zones[0].root, 0.001);
    try equal([2]u32{ 0, 600 }, map.zones[0].loop.?);
    for (&x, 0..) |*v, i| v.* *= @exp(-@as(f32, @floatFromInt(i)) / 90);
    const hit = try Map.Own.light(alloc, "Hit", 44100, &x, &x);
    defer hit.destroy();
    const other = try Map.single(alloc, hit, 60);
    defer other.destroy();
    try expect(other.zones[0].loop == null);
}
