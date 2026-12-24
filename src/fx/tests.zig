const std = @import("std");
const fx = @import("root.zig");
const d = fx.dsp;
const Pair = d.Pair;
const both = d.both;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const rate = 48000;

/// One effect with a sound to run through it.
const Rig = struct {
    kind: fx.Kind,
    fx: fx.Fx,
    values: [64]f32 = undefined,
    clock: fx.Clock = .{ .rate = rate },
    fn init(kind: fx.Kind) !Rig {
        var r = Rig{ .kind = kind, .fx = try fx.create(alloc, kind, rate) };
        for (fx.params(kind), 0..) |p, i| r.values[i] = natural(p, p.initial);
        return r;
    }
    fn deinit(r: *Rig) void {
        fx.destroy(r.fx, alloc);
    }
    fn natural(_: fx.Param, v: i32) f32 {
        return @floatFromInt(v);
    }
    fn set(r: *Rig, name: []const u8, v: i32) void {
        for (fx.params(r.kind), 0..) |p, i| if (std.mem.eql(u8, p.name, name)) {
            std.debug.assert(v >= p.min and v <= p.max);
            r.values[i] = @floatFromInt(v);
            return;
        };
        unreachable;
    }
    const More = struct { side: ?[]const Pair = null, cv: ?f32 = null, env: ?[]f32 = null, block: usize = 64 };
    fn run(r: *Rig, x: []const Pair, y: []Pair, more: More) void {
        var cv: [64]f32 = @splat(more.cv orelse 0);
        const values = r.values[0..fx.params(r.kind).len];
        var i: usize = 0;
        while (i < x.len) {
            const n = @min(64, x.len - i);
            r.clock.sided = more.side != null;
            r.clock.driven = more.cv != null;
            r.clock.frames = n;
            fx.begin(r.fx, values, &r.clock);
            var k: usize = 0;
            while (k < n) {
                const m = @min(more.block, n - k);
                const at = i + k;
                fx.run(r.fx, values, &.{ .audio = x[at..][0..m], .side = if (more.side) |s| s[at..][0..m] else null, .cv = if (more.cv != null) cv[k..][0..m] else null, .clock = &r.clock }, y[at..][0..m], if (more.env) |e| e[at..][0..m] else null);
                k += m;
            }
            if (r.clock.playing) r.clock.position += r.clock.step * @as(f64, @floatFromInt(n));
            i += n;
        }
    }
};
fn sine(x: []Pair, hz: f32, level: f32) void {
    for (x, 0..) |*y, i| y.* = both(@floatCast(level * @sin(std.math.tau * @as(f64, hz) * @as(f64, @floatFromInt(i)) / rate)));
}
fn hiss(x: []Pair, seed: u32, level: f32) void {
    var n = d.Noise{ .state = seed };
    for (x) |*y| y.* = n.pair() * both(level);
}
/// How loud one frequency is on one side, as the peak of a sine.
fn tone(x: []const Pair, hz: f64, side: usize) f32 {
    var re: f64 = 0;
    var im: f64 = 0;
    var sum: f64 = 0;
    for (x, 0..) |v, i| {
        const t = @as(f64, @floatFromInt(i));
        const w = 0.5 - 0.5 * @cos(std.math.tau * t / @as(f64, @floatFromInt(x.len)));
        const a = std.math.tau * hz * t / rate;
        const sides: [2]f32 = v;
        re += sides[side] * @cos(a) * w;
        im += sides[side] * @sin(a) * w;
        sum += w;
    }
    return @floatCast(2 * @sqrt(re * re + im * im) / sum);
}
fn on(x: Pair, side: usize) f32 {
    const sides: [2]f32 = x;
    return sides[side];
}
fn power(x: []const Pair) f32 {
    var sum: f64 = 0;
    for (x) |v| sum += @reduce(.Add, v * v);
    return @floatCast(@sqrt(sum / @as(f64, @floatFromInt(2 * x.len))));
}
const Sound = struct {
    x: []Pair,
    y: []Pair,
    fn init(frames: usize) !Sound {
        const x = try alloc.alloc(Pair, frames);
        @memset(x, both(0));
        return .{ .x = x, .y = try alloc.alloc(Pair, frames) };
    }
    fn deinit(s: Sound) void {
        alloc.free(s.x);
        alloc.free(s.y);
    }
};

test "the chain of Z1 matches the original" {
    const part = struct {
        fn f(k: usize, i: usize) f32 {
            const x = @as(f64, @floatFromInt(k * 17 + i * 7 + 1)) * 0.6180339887498949;
            return @floatCast(x - @floor(x));
        }
    }.f;
    var lines = std.mem.tokenizeScalar(u8, @embedFile("chain"), '\n');
    var seen: usize = 0;
    var bad: usize = 0;
    while (lines.next()) |line| : (seen += 1) {
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        const k = try std.fmt.parseInt(usize, words.next().?, 10);
        var chain = try fx.Z1Chain.init(alloc, if (k % 3 == 2) 44100 else 48000);
        defer chain.deinit(alloc);
        var mix: [4]f32 = undefined;
        for (&mix, 0..) |*m, i| m.* = if (k % 5 == i or k % 5 == 4) 0.3 + 0.7 * part(k, 3 + i) else 0;
        var p = fx.Z1Chain.Params{ .chorus = mix[0], .rate = 0.05 + 3.9 * part(k, 7), .depth = part(k, 8), .echo = mix[1], .feedback = 0.88 * part(k, 9), .spread = part(k, 10), .time = part(k, 11), .sync = k / 5 % 2 == 0, .reverb = mix[2], .room = part(k, 1), .damping = part(k, 2), .distortion = mix[3], .drive = 1 + 11 * part(k, 12), .tone = part(k, 13), .second = k / 2 % 2 == 1 };
        const tempo = 90 + 60 * part(k, 15);
        chain.set(p, tempo);
        var worst: f32 = 0;
        var i: usize = 0;
        for (0..16) |n| {
            var y = both(0);
            while (i <= 37 + n * 1639) : (i += 1) {
                if (i == 14000) {
                    p.time = part(k, 14);
                    chain.set(p, tempo);
                }
                const t: f64 = @floatFromInt(i);
                y = chain.wet(@floatCast((@sin(t * 0.031) * 0.7 + @sin(t * 0.47) * 0.2) * @exp(-@as(f64, @floatFromInt(i % 1500)) / 400)));
            }
            const sides: [2]f32 = y;
            for (sides) |v| worst = @max(worst, @abs(v - try std.fmt.parseFloat(f32, words.next().?)));
        }
        if (worst <= 0.001) continue;
        bad += 1;
        std.debug.print("chain {d}: off by {d}\n", .{ k, worst });
    }
    try equal(48, seen);
    try equal(0, bad);
}
test "no setting makes an effect loud without end, and pieces of any size sound the same" {
    const s = try Sound.init(64 * 24);
    defer s.deinit();
    const again = try alloc.alloc(Pair, s.x.len);
    defer alloc.free(again);
    var random = std.Random.DefaultPrng.init(7);
    const r = random.random();
    for (std.enums.values(fx.Kind)) |kind| for (0..40) |round| {
        var a = try Rig.init(kind);
        defer a.deinit();
        for (fx.params(kind), 0..) |p, i| if (round > 0) {
            a.values[i] = @floatFromInt(switch (r.int(u2)) {
                0 => p.min,
                1 => p.max,
                else => r.intRangeAtMost(i32, p.min, p.max),
            });
        };
        a.clock.step = 120.0 / 60.0 / 48000.0;
        a.clock.playing = round % 2 == 0;
        var b = try Rig.init(kind);
        defer b.deinit();
        b.values = a.values;
        b.clock = a.clock;
        hiss(s.x, @intCast(round * 977 + 5), 0.7);
        const cv: ?f32 = if (round % 3 == 0) r.float(f32) * 2 - 1 else null;
        const side: ?[]const Pair = if (round % 4 == 1) s.x else null;
        a.run(s.x, s.y, .{ .cv = cv, .side = side });
        b.run(s.x, again, .{ .cv = cv, .side = side, .block = 1 });
        for (s.y, again, 0..) |x, y, i| {
            errdefer std.debug.print("{t}, round {d}, frame {d}: {any} {any}\n", .{ kind, round, i, x, y });
            try expect(std.math.isFinite(x[0]) and std.math.isFinite(x[1]) and d.loudest(x) <= 64);
            try expect(d.loudest(x - y) < 0.0001);
        }
    };
}
test "every effect falls silent after its input, with the settings it starts with" {
    const s = try Sound.init(48000 * 14);
    defer s.deinit();
    hiss(s.x[0..24000], 5, 0.5);
    for (std.enums.values(fx.Kind)) |kind| {
        var a = try Rig.init(kind);
        defer a.deinit();
        // It stays far from the edge while the sound plays, and lets it through.
        a.run(s.x, s.y, .{});
        errdefer std.debug.print("{t}: {d} at first, {d} at last\n", .{ kind, power(s.y[4800..24000]), power(s.y[s.y.len - 4800 ..]) });
        const loud = power(s.y[4800..24000]);
        try expect(loud > 0.03 and loud < 1.2);
        try expect(power(s.y[s.y.len - 4800 ..]) < 0.0001);
    }
}
test "the EQ changes nothing at 0 dB, and lifts what it should" {
    const s = try Sound.init(24000);
    defer s.deinit();
    hiss(s.x, 5, 0.5);
    var a = try Rig.init(.eq8);
    defer a.deinit();
    a.run(s.x, s.y, .{});
    for (s.x, s.y) |x, y| try expect(d.loudest(x - y) < 0.00001);
    a.set("GAIN 2", 120);
    a.set("FREQ 2", 1000);
    a.set("Q 2", 400);
    a.set("TYPE 5", 2);
    a.set("FREQ 5", 200);
    for ([_]f32{ 1000, 8000, 100 }, [_]f32{ 12, 0, -48 }) |hz, db| {
        sine(s.x, hz, 0.1);
        a.run(s.x, s.y, .{});
        try near(db, d.decibels(tone(s.y[12000..], hz, 0) / 0.1), 0.4);
    }
}
test "three bands add up to the level that went in, and each can be cut" {
    const s = try Sound.init(24000);
    defer s.deinit();
    var a = try Rig.init(.eq3);
    defer a.deinit();
    for ([_]f32{ 60, 250, 800, 2500, 9000 }) |hz| {
        sine(s.x, hz, 0.5);
        a.run(s.x, s.y, .{});
        try near(0.5, tone(s.y[12000..], hz, 0), 0.003);
    }
    a.set("CUT LOW", 1);
    sine(s.x, 60, 0.5);
    a.run(s.x, s.y, .{});
    try expect(tone(s.y[12000..], 60, 0) < 0.003);
}
test "distortion at twice the rate keeps the level and the time, and folds little back" {
    const s = try Sound.init(24000);
    defer s.deinit();
    const plain = struct {
        fn f(_: void, x: Pair) Pair {
            return x;
        }
    }.f;
    for ([_]f32{ 100, 5000, 15000 }) |hz| {
        var t = d.Twice{};
        sine(s.x, hz, 0.5);
        for (s.x, s.y) |x, *y| y.* = t.run(x, {}, plain);
        for (s.x[1000..2000], s.y[1000 + d.Twice.delay ..][0..1000]) |x, y| try near(x[0], y[0], 0.003);
    }
    // Clipping 9 kHz makes 27 kHz, which would come back at 21 kHz.
    var a = try Rig.init(.saturator);
    defer a.deinit();
    a.set("CURVE", 7);
    a.set("DRIVE DB", 120);
    a.set("SOFT CLIP", 0);
    sine(s.x, 9000, 0.5);
    a.run(s.x, s.y, .{});
    try expect(tone(s.y[12000..], 9000, 0) > 0.5);
    const folded = tone(s.y[12000..], 21000, 0);
    errdefer std.debug.print("folded {d}\n", .{folded});
    // A third of the fundamental, without the filter.
    try expect(folded < 0.07);
    // Half dry, both halves arrive together.
    a.set("CURVE", 0);
    a.set("DRIVE DB", 0);
    a.set("OUT DB", 0);
    a.set("MIX", 50);
    sine(s.x, 1600, 0.05);
    a.run(s.x, s.y, .{});
    try near(0.05, tone(s.y[12000..], 1600, 0), 0.0005);
}
test "the compressor takes off what its ratio says, also by the side" {
    const s = try Sound.init(48000);
    defer s.deinit();
    var a = try Rig.init(.compressor);
    defer a.deinit();
    a.set("MAKEUP", 0);
    a.set("KNEE", 0);
    a.set("THRESH", -200);
    a.set("RATIO", 40);
    a.set("RELEASE", 3000);
    sine(s.x, 1000, 1);
    a.run(s.x, s.y, .{});
    // 20 dB over, of which a quarter stays.
    try near(-15, d.decibels(tone(s.y[24000..], 1000, 0)), 0.3);
    // A quiet sound is left alone, until the side is loud.
    const side = try alloc.dupe(Pair, s.x);
    defer alloc.free(side);
    const env = try alloc.alloc(f32, s.x.len);
    defer alloc.free(env);
    var b = try Rig.init(.compressor);
    defer b.deinit();
    b.values = a.values;
    sine(s.x, 500, 0.05);
    b.run(s.x, s.y, .{});
    try near(0.05, tone(s.y[24000..], 500, 0), 0.0005);
    b.run(s.x, s.y, .{ .side = side, .env = env });
    try near(-15, d.decibels(tone(s.y[24000..], 500, 0) / 0.05), 0.4);
    try near(15.0 / 24.0, env[40000], 0.02);
}
test "the gate opens for loud sounds, and flips" {
    const s = try Sound.init(48000);
    defer s.deinit();
    for (s.x, 0..) |*x, i| x.* = both(@as(f32, if (i >= 12000 and i < 24000) 0.5 else 0.01) * @as(f32, if (i / 24 % 2 == 0) 1 else -1));
    var a = try Rig.init(.gate);
    defer a.deinit();
    a.run(s.x, s.y, .{});
    try expect(s.y[11000][0] == 0);
    try near(0.5, @abs(s.y[20000][0]), 0.03);
    try expect(@abs(s.y[47000][0]) < 0.0001);
    a.set("FLIP", 1);
    a.set("RELEASE", 10);
    a.run(s.x, s.y, .{});
    try near(0.01, @abs(s.y[11000][0]), 0.0001);
    try expect(@abs(s.y[20000][0]) < 0.01);
}
test "nothing passes the ceiling of the limiter, and what is quiet passes as it was" {
    const s = try Sound.init(48000);
    defer s.deinit();
    for (0..3) |look| {
        var a = try Rig.init(.limiter);
        defer a.deinit();
        a.set("LOOK", @intCast(look));
        a.set("CEILING", -60);
        const frames: usize = ([_]usize{ 72, 144, 288 })[look] - 1;
        hiss(s.x, 9, 0.4);
        a.run(s.x, s.y, .{});
        for (s.x[0 .. s.x.len - frames], s.y[frames..]) |x, y| try expect(d.loudest(x - y) < 0.00001);
        for (s.x, 0..) |*x, i| if (i % 977 < 40) {
            x.* *= both(@floatFromInt(2 + i % 7));
        };
        a.set("GAIN DB", 120);
        a.run(s.x, s.y, .{});
        var most: f32 = 0;
        for (s.y) |y| most = @max(most, d.loudest(y));
        try expect(most <= 0.50119 and most > 0.49);
    }
}
test "the frequency shifter moves a tone and leaves no mirror image" {
    const s = try Sound.init(48000);
    defer s.deinit();
    var a = try Rig.init(.shifter);
    defer a.deinit();
    a.set("FREQ", 200);
    a.set("FINE HZ", 0);
    sine(s.x, 1000, 0.5);
    a.run(s.x, s.y, .{});
    try near(0.5, tone(s.y[24000..], 1200, 0), 0.005);
    try expect(tone(s.y[24000..], 800, 0) < 0.003);
    a.set("WIDE", 1);
    a.run(s.x, s.y, .{});
    try near(0.5, tone(s.y[24000..], 1200, 0), 0.005);
    try near(0.5, tone(s.y[24000..], 800, 1), 0.005);
    a.set("MODE", 1);
    a.run(s.x, s.y, .{});
    for ([_]f64{ 800, 1200 }) |hz| try near(0.25, tone(s.y[24000..], hz, 0), 0.005);
}
test "echoes come in time, and jump from side to side" {
    const s = try Sound.init(48000 * 2);
    defer s.deinit();
    s.x[0] = both(0.5);
    var a = try Rig.init(.echo);
    defer a.deinit();
    for ([_][]const u8{ "MOD", "DRIVE" }) |name| a.set(name, 0);
    a.set("MODE", 1);
    a.set("LOW CUT", 20);
    a.set("HIGH CUT", 20000);
    a.set("MIX", 100);
    a.run(s.x, s.y, .{});
    // An eighth at 120 is a quarter of a second.
    const at = struct {
        fn f(y: []const Pair, from: usize, to: usize, side: usize) usize {
            var best = from;
            for (from..to) |i| if (@abs(on(y[i], side)) > @abs(on(y[best], side))) {
                best = i;
            };
            return best;
        }
    }.f;
    const step = @as(usize, @intFromFloat(d.lengths[7] * 24000));
    for (1..4) |n| {
        const side = (n + 1) % 2;
        const peak = at(s.y, step * n - 200, step * n + 200, side);
        try near(@as(f32, @floatFromInt(step * n)), @as(f32, @floatFromInt(peak)), 5);
        try expect(@abs(on(s.y[peak], side)) > 0.05 and @abs(on(s.y[peak], 1 - side)) < 0.001);
    }
}
test "the reverb fades in the time it says, and a frozen one stays" {
    const s = try Sound.init(48000 * 5);
    defer s.deinit();
    hiss(s.x[0..4800], 3, 0.5);
    for ([_]i32{ 1000, 4000 }) |ms| {
        var a = try Rig.init(.reverb);
        defer a.deinit();
        a.set("DECAY MS", ms);
        a.set("DAMP HZ", 20000);
        a.set("MIX", 100);
        a.run(s.x, s.y, .{});
        const fall = d.decibels(power(s.y[24000..36000]) / power(s.y[48000..60000]));
        // 60 dB in that time, half a second apart.
        const want = 60 * 500 / @as(f32, @floatFromInt(ms));
        errdefer std.debug.print("{d} ms: fell {d} dB\n", .{ ms, fall });
        try near(want, fall, want * 0.15);
    }
    var a = try Rig.init(.reverb);
    defer a.deinit();
    a.set("MIX", 100);
    a.run(s.x[0..9600], s.y[0..9600], .{});
    a.set("FREEZE", 1);
    a.run(s.x[4800..], s.y[4800..], .{});
    try near(0, d.decibels(power(s.y[48000..96000]) / power(s.y[s.y.len - 48000 ..])), 1);
}
test "resonators and bodies ring at the note they are given, also from a cable" {
    const s = try Sound.init(48000);
    defer s.deinit();
    s.x[0] = both(1);
    for ([_]fx.Kind{ .resonators, .body }) |kind| for ([_]f32{ 0, 1 }) |cv| for (0..2) |odd| {
        var a = try Rig.init(kind);
        defer a.deinit();
        a.set("MIX", 100);
        if (kind == .resonators) {
            a.set("TUBE", @intCast(odd));
            for ([_][]const u8{ "LEVEL 2", "LEVEL 3", "LEVEL 4", "LEVEL 5" }) |name| a.set(name, 0);
        } else a.set("SPREAD", 0);
        a.run(s.x, s.y, .{ .cv = cv });
        const hz = 130.8128 * @exp2(cv);
        const part = s.y[4800..28800];
        errdefer std.debug.print("{t} {d} {d}: {d} against {d}\n", .{ kind, cv, odd, tone(part, hz, 0), tone(part, hz * 1.03, 0) });
        try expect(tone(part, hz, 0) > 5 * tone(part, hz * 1.03, 0));
        try expect(tone(part, hz, 0) > 5 * tone(part, hz / 1.03, 0));
    };
}
test "beat repeat plays a slice again in time with the song, and holds one for a gate" {
    const s = try Sound.init(96000);
    defer s.deinit();
    hiss(s.x, 21, 0.5);
    var a = try Rig.init(.beat_repeat);
    defer a.deinit();
    a.clock.playing = true;
    a.clock.step = 120.0 / 60.0 / 48000.0;
    a.run(s.x, s.y, .{});
    // From beat 3 on, sixteenths of 6000 frames for one beat.
    for (0..71900) |i| try expect(d.loudest(s.x[i] - s.y[i]) < 0.00001);
    for ([_]usize{ 1000, 3000, 5000 }) |k| for (1..4) |n| try expect(d.loudest(s.y[72000 + n * 6000 + k] - s.x[72000 + k]) < 0.0001 or d.loudest(s.y[72000 + n * 6000 + k] - s.x[72000 + k - 1]) < 0.0001 or d.loudest(s.y[72000 + n * 6000 + k] - s.x[72000 + k + 1]) < 0.0001);
    // Held without the song, it goes on until it is let go.
    a.clock.playing = false;
    a.run(s.x, s.y, .{ .cv = 1 });
    for (1..15) |n| try expect(d.loudest(s.y[n * 6000 + 3000] - s.x[3000]) < 0.0001);
    a.run(s.x[0..9600], s.y[0..9600], .{ .cv = 0 });
    try expect(d.loudest(s.y[9000] - s.x[9000]) < 0.00001);
}
test "the vocoder speaks only while there is a voice, in its own bands" {
    const s = try Sound.init(48000);
    defer s.deinit();
    const voice = try alloc.alloc(Pair, s.x.len);
    defer alloc.free(voice);
    hiss(s.x, 21, 0.3);
    @memset(voice, both(0));
    var a = try Rig.init(.vocoder);
    defer a.deinit();
    a.set("HISS", 0);
    a.run(s.x, s.y, .{ .side = voice });
    try expect(power(s.y) < 0.00001);
    sine(voice, 1000, 0.5);
    a.run(s.x, s.y, .{ .side = voice });
    const part = s.y[24000..];
    const Bands = struct {
        fn f(y: []const Pair, hz: f64) f32 {
            var sum: f32 = 0;
            for (0..20) |i| sum += tone(y, hz * (0.95 + 0.005 * @as(f64, @floatFromInt(i))), 0);
            return sum;
        }
    };
    try expect(power(part) > 0.01);
    try expect(Bands.f(part, 1000) > 20 * Bands.f(part, 4000));
}
test "a slow wave follows the song, and a pan moves the sound from side to side" {
    const s = try Sound.init(96000);
    defer s.deinit();
    @memset(s.x, both(0.5));
    var a = try Rig.init(.auto_pan);
    defer a.deinit();
    a.clock.playing = true;
    a.clock.step = 120.0 / 60.0 / 48000.0;
    a.set("AMOUNT", 100);
    a.set("SYNC", 13); // one bar
    a.run(s.x, s.y, .{});
    try near(0.5, s.y[24000][0], 0.002);
    try near(0, s.y[24000][1], 0.002);
    try near(0, s.y[72000][0], 0.002);
    try near(0.5, s.y[72000][1], 0.002);
}
test "a crusher holds its samples and rounds them" {
    const s = try Sound.init(4800);
    defer s.deinit();
    sine(s.x, 100, 0.9);
    var a = try Rig.init(.crusher);
    defer a.deinit();
    a.set("RATE HZ", 4800);
    a.set("BITS", 30);
    a.run(s.x, s.y, .{});
    var changes: usize = 0;
    for (s.y[1..], s.y[0 .. s.y.len - 1]) |y, x| {
        try equal(@round(y[0] * 4), y[0] * 4);
        changes += @intFromBool(y[0] != x[0]);
    }
    try expect(changes > 60 and changes < 170);
}
