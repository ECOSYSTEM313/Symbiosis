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
pub const Rig = struct {
    kind: fx.Kind,
    fx: fx.Fx,
    values: [64]f32 = undefined,
    clock: fx.Clock = .{ .rate = rate },
    pub fn init(kind: fx.Kind) !Rig {
        var r = Rig{ .kind = kind, .fx = try fx.create(alloc, kind, rate) };
        for (fx.params(kind), 0..) |p, i| r.values[i] = natural(p, p.initial);
        return r;
    }
    pub fn deinit(r: *Rig) void {
        fx.destroy(r.fx, alloc);
    }
    fn natural(_: fx.Param, v: i32) f32 {
        return @floatFromInt(v);
    }
    pub fn set(r: *Rig, name: []const u8, v: i32) void {
        for (fx.params(r.kind), 0..) |p, i| if (std.mem.eql(u8, p.name, name)) {
            std.debug.assert(v >= p.min and v <= p.max);
            r.values[i] = @floatFromInt(v);
            return;
        };
        unreachable;
    }
    pub const More = struct { side: ?[]const Pair = null, cv: ?f32 = null, env: ?[]f32 = null, block: usize = 64 };
    pub fn run(r: *Rig, x: []const Pair, y: []Pair, more: More) void {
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
pub fn sine(x: []Pair, hz: f32, level: f32) void {
    for (x, 0..) |*y, i| y.* = both(@floatCast(level * @sin(std.math.tau * @as(f64, hz) * @as(f64, @floatFromInt(i)) / rate)));
}
pub fn hiss(x: []Pair, seed: u32, level: f32) void {
    var n = d.Noise{ .state = seed };
    for (x) |*y| y.* = n.pair() * both(level);
}
/// How loud one frequency is on one side, as the peak of a sine.
pub fn tone(x: []const Pair, hz: f64, side: usize) f32 {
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
pub fn power(x: []const Pair) f32 {
    var sum: f64 = 0;
    for (x) |v| sum += @reduce(.Add, v * v);
    return @floatCast(@sqrt(sum / @as(f64, @floatFromInt(2 * x.len))));
}
pub const Sound = struct {
    x: []Pair,
    y: []Pair,
    pub fn init(frames: usize) !Sound {
        const x = try alloc.alloc(Pair, frames);
        @memset(x, both(0));
        return .{ .x = x, .y = try alloc.alloc(Pair, frames) };
    }
    pub fn deinit(s: Sound) void {
        alloc.free(s.x);
        alloc.free(s.y);
    }
};

/// The settings of a reference case, from 0 to 1.
fn chance(k: usize, i: usize) f32 {
    const x = @as(f64, @floatFromInt(k * 17 + i * 7 + 1)) * 0.6180339887498949;
    return @floatCast(x - @floor(x));
}
test "the chain of Z1 matches the original" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("chain"), '\n');
    var seen: usize = 0;
    var bad: usize = 0;
    while (lines.next()) |line| : (seen += 1) {
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        const k = try std.fmt.parseInt(usize, words.next().?, 10);
        var chain = try fx.Z1Chain.init(alloc, if (k % 3 == 2) 44100 else 48000);
        defer chain.deinit(alloc);
        var mix: [4]f32 = undefined;
        for (&mix, 0..) |*m, i| m.* = if (k % 5 == i or k % 5 == 4) 0.3 + 0.7 * chance(k, 3 + i) else 0;
        var p = fx.Z1Chain.Params{ .chorus = mix[0], .rate = 0.05 + 3.9 * chance(k, 7), .depth = chance(k, 8), .echo = mix[1], .feedback = 0.88 * chance(k, 9), .spread = chance(k, 10), .time = chance(k, 11), .sync = k / 5 % 2 == 0, .reverb = mix[2], .room = chance(k, 1), .damping = chance(k, 2), .distortion = mix[3], .drive = 1 + 11 * chance(k, 12), .tone = chance(k, 13), .second = k / 2 % 2 == 1 };
        const tempo = 90 + 60 * chance(k, 15);
        chain.set(p, tempo);
        var worst: f32 = 0;
        var i: usize = 0;
        for (0..16) |n| {
            var y = both(0);
            while (i <= 37 + n * 1639) : (i += 1) {
                if (i == 14000) {
                    p.time = chance(k, 14);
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
test "Crystal Caves matches the original in every model" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("caves"), '\n');
    var seen: usize = 0;
    var bad: usize = 0;
    while (lines.next()) |line| : (seen += 1) {
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        const k = try std.fmt.parseInt(usize, words.next().?, 10);
        var cave = try fx.Cave.init(alloc, if (k % 3 == 2) 44100 else 48000);
        defer cave.deinit(alloc);
        var p = fx.Cave.Params{
            .model = k % 14,
            .mix = 0.3 + 0.7 * chance(k, 1),
            .pre_ms = 40 + 100 * chance(k, 2),
            .size = chance(k, 3),
            .decay = chance(k, 4),
            .distance = chance(k, 5),
            .diffusion = chance(k, 6),
            .tail = chance(k, 7),
            .damping = chance(k, 8),
            .low_cut = 20 + 300 * chance(k, 9),
            .high_cut = 3000 + 15000 * chance(k, 10),
            .eq_hz = 200 + 5000 * chance(k, 11),
            .eq_db = if (k % 2 == 1) 30 * chance(k, 12) - 15 else 0,
            .eq_q = 0.3 + 4 * chance(k, 13),
            .eq_all = true,
            .width = 1.5 * chance(k, 14),
            .mod_hz = 0.05 + 1.9 * chance(k, 15),
            .mod = chance(k, 16),
            .duck = chance(k, 17),
            .db = 6 * chance(k, 18) - 6,
            .gate = if (k / 14 % 2 == 1) k % 3 else 0,
            .gate_ms = 30 + 200 * chance(k, 19),
            .shimmer = if (k / 14 == 2) chance(k, 20) else 0,
            .color = if (k / 14 >= 1) k % 5 else 0,
            .drive = chance(k, 21),
            .converter = if (k / 14 == 3) 1 + k % 3 else 0,
            .noise = if (k / 14 == 3) chance(k, 22) else 0,
        };
        var worst: f32 = 0;
        var most: f32 = 0;
        var i: usize = 0;
        var n: usize = 0;
        for (0..480) |b| {
            if (b == 300) if (k % 4 == 1) {
                p.freeze = true;
            } else if (k % 4 == 3) {
                p.model = (k + 5) % 14;
            };
            cave.set(p, 64);
            for (0..64) |_| {
                var x: [2]f32 = undefined;
                const t: f64 = @floatFromInt(i);
                for (&x, [_]f64{ 0.031, 0.043 }) |*v, step| v.* = @floatCast((@sin(t * step) * 0.5 + @sin(t * 0.47) * 0.2) * @exp(-@as(f64, @floatFromInt(i % 6000)) / 700));
                const y: [2]f32 = cave.tick(x, both(0), 0);
                if (i == 5000 + n * 1639) {
                    n += 1;
                    for (y) |v| {
                        const right = try std.fmt.parseFloat(f32, words.next().?);
                        worst = @max(worst, @abs(v - right));
                        most = @max(most, @abs(right));
                    }
                }
                i += 1;
            }
        }
        try equal(null, words.next());
        if (worst <= 0.001) continue;
        bad += 1;
        std.debug.print("cave {d}, {s}: off by {d} of {d}\n", .{ k, fx.Cave.model_names[k % 14], worst, most });
    }
    try equal(56, seen);
    try equal(0, bad);
}
/// The sound that the references of Wolf 16 and Box Elder are made with.
fn plucks(i: usize) Pair {
    const t: f64 = @floatFromInt(i);
    const fade = @exp(-@as(f64, @floatFromInt(i % 6000)) / 700);
    return .{ @floatCast((@sin(t * 0.031) * 0.5 + @sin(t * 0.47) * 0.2) * fade), @floatCast((@sin(t * 0.043) * 0.5 + @sin(t * 0.47) * 0.2) * fade) };
}
/// Runs an effect along a reference that has 16 frames from each case.
fn follow(comptime text: []const u8, count: usize, first: usize, comptime T: type, comptime setup: fn (*T, usize) void) !void {
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    var seen: usize = 0;
    var bad: usize = 0;
    while (lines.next()) |line| : (seen += 1) {
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        const k = try std.fmt.parseInt(usize, words.next().?, 10);
        var s = try T.init(alloc, if (k % 3 == 2) 44100 else 48000);
        defer s.deinit(alloc);
        setup(&s, k);
        var worst: f32 = 0;
        for (0..first + 15 * 1639 + 1) |i| {
            const y: [2]f32 = s.tick(plucks(i), both(0), 0);
            if (i < first or (i - first) % 1639 != 0) continue;
            for (y) |v| worst = @max(worst, @abs(v - try std.fmt.parseFloat(f32, words.next().?)));
        }
        try equal(null, words.next());
        if (worst <= 0.001) continue;
        bad += 1;
        std.debug.print("{s} {d}: off by {d}\n", .{ T.info.name, k, worst });
    }
    try equal(count, seen);
    try equal(0, bad);
}
test "the echo and the reverb of Wolf 16 match the original" {
    try follow(@embedFile("wolf-space"), 16, 3000, fx.Wolf, struct {
        fn f(s: *fx.Wolf, k: usize) void {
            s.p = .{ .echo = chance(k, 1), .feedback = 1.5 * chance(k, 2) - 0.75, .space = chance(k, 3), .reverb = chance(k, 4), .tone = chance(k, 5) };
        }
    }.f);
}
test "the drum bus of Box Elder matches the original" {
    try follow(@embedFile("elder"), 24, 1000, fx.Elder, struct {
        fn f(s: *fx.Elder, k: usize) void {
            s.set(.{
                .age = if (k % 2 == 1) chance(k, 1) else 0,
                .feedback = if (k % 4 > 0) 0.95 * chance(k, 2) else 0,
                .crossmod = if (k % 3 > 0) chance(k, 3) else 0,
                .shift = if (k % 5 > 0) chance(k, 4) else 0,
                .cutoff = 300 + 12000 * chance(k, 5),
                .reso = chance(k, 6),
                .seconds = 0.01 + 0.3 * chance(k, 7),
                .again = 0.95 * chance(k, 8),
                .delay = chance(k, 9),
                .size = chance(k, 10),
                .damping = chance(k, 11),
                .reverb = chance(k, 12),
            });
        }
    }.f);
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
test "heirloom modes of both equalizers lift, kill and change without a click" {
    const s = try Sound.init(24000);
    defer s.deinit();
    for (1..fx.heirloom.Model.free.len + 1) |model| {
        errdefer std.debug.print("{s}\n", .{fx.heirloom.Model.names[model - 1]});
        var a = try Rig.init(.eq8);
        defer a.deinit();
        a.set("MODEL", @intCast(model));
        a.set("GAIN 2", 90);
        a.set("FREQ 2", 1000);
        a.set("Q 2", 200);
        a.set("TYPE 5", 2);
        a.set("FREQ 5", 200);
        for ([_]f32{ 1000, 100 }, [_]f32{ 9, -48 }, [_]f32{ 1.3, 1.5 }) |hz, db, off| {
            sine(s.x, hz, 0.05);
            a.run(s.x, s.y, .{});
            // Idle neighbors on the same node take a little.
            try near(db, d.decibels(tone(s.y[12000..], hz, 0) / 0.05), off);
        }
        var b = try Rig.init(.eq3);
        defer b.deinit();
        b.set("MODEL", @intCast(model));
        const Case = struct { hz: f32, name: []const u8, cut: []const u8 };
        for ([_]Case{ .{ .hz = 40, .name = "LOW", .cut = "CUT LOW" }, .{ .hz = 790, .name = "MID", .cut = "CUT MID" }, .{ .hz = 14000, .name = "HIGH", .cut = "CUT HIGH" } }) |x| {
            sine(s.x, x.hz, 0.05);
            for ([_]i32{ 100, 200, 50 }, [_]f32{ 0, 6, -6 }) |v, db| {
                b.set(x.name, v);
                b.run(s.x, s.y, .{});
                try near(db, d.decibels(tone(s.y[12000..], x.hz, 0) / 0.05), 1.5);
            }
            // The knob at its end and the switch are the same.
            b.set(x.name, 0);
            b.run(s.x, s.y, .{});
            try expect(d.decibels(tone(s.y[12000..], x.hz, 0) / 0.05) < -35);
            b.set(x.name, 100);
            b.set(x.cut, 1);
            b.run(s.x, s.y, .{});
            try expect(d.decibels(tone(s.y[12000..], x.hz, 0) / 0.05) < -35);
            b.set(x.cut, 0);
        }
    }
    // From one to the next and back to the clean one, while a low tone sounds.
    for ([_]fx.Kind{ .eq8, .eq3 }) |kind| {
        var a = try Rig.init(kind);
        defer a.deinit();
        if (kind == .eq8) {
            a.set("GAIN 1", 60);
            a.set("GAIN 2", -50);
        } else a.set("LOW", 140);
        sine(s.x, 100, 0.25);
        for ([_]i32{ 0, 3, 0, 6, 7, 0, 1 }, 0..) |model, i| {
            a.set("MODEL", model);
            const from = i * 3200;
            a.run(s.x[from..][0..3200], s.y[from..][0..3200], .{});
        }
        for (2000..7 * 3200) |i| {
            const bend = s.y[i] - s.y[i - 1] * both(2) + s.y[i - 2];
            errdefer std.debug.print("{t} bends by {d} at {d}\n", .{ kind, d.loudest(bend), i });
            try expect(d.loudest(bend) < 0.004);
        }
    }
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
test "every effect says how late its sound comes out" {
    const s = try Sound.init(12000);
    defer s.deinit();
    hiss(s.x, 5, 0.02);
    const check = struct {
        fn f(a: *Rig, y: []Pair, x: []const Pair, within: f32) !void {
            const late = fx.behind(a.kind, a.values[0..fx.params(a.kind).len], a.clock.rate);
            errdefer std.debug.print("{t} does not take {d} frames\n", .{ a.kind, late });
            a.run(x, y, .{});
            // Whatever was in there at first is gone after a while.
            for (y[1000 + late ..], x[1000 .. x.len - late]) |v, w| try expect(d.loudest(v - w) < within);
        }
    }.f;
    for (std.enums.values(fx.Kind)) |kind| if (fx.info(kind).mix != null) {
        var a = try Rig.init(kind);
        defer a.deinit();
        a.set("MIX", 0);
        try check(&a, s.y, s.x, 0.000001);
    };
    for ([_]f32{ 44100, 48000, 96000 }) |hz| for (0..3) |look| {
        var a = Rig{ .kind = .limiter, .fx = try fx.create(alloc, .limiter, hz), .clock = .{ .rate = hz } };
        defer a.deinit();
        for (fx.params(.limiter), 0..) |p, i| a.values[i] = @floatFromInt(p.initial);
        a.set("LOOK", @intCast(look));
        for (0..2) |exact| {
            a.set("PEAKS", @intCast(exact));
            try check(&a, s.y, s.x, 0.000001);
        }
    };
    // Its filters let a little go near the end of what can be heard. One frame
    // too many would make ten times the difference.
    var a = try Rig.init(.drum_bus);
    defer a.deinit();
    for ([_][]const u8{ "DRIVE", "CRUNCH", "TRANSIENT", "BOOM" }) |name| a.set(name, 0);
    for (s.x[1..], s.x[0 .. s.x.len - 1]) |*x, last| x.* = last + (x.* - last) * both(0.3);
    try check(&a, s.y, s.x, 0.002);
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
test "a twin delay keeps a time for each side, plays backwards, and holds what it has" {
    const s = try Sound.init(48000 * 2);
    defer s.deinit();
    const Peak = struct {
        fn f(y: []const Pair, at: usize, side: usize) f32 {
            var most: f32 = 0;
            for (y[at - 12 .. at + 12]) |v| most = @max(most, @abs(on(v, side)));
            return most;
        }
    };
    const plain = [_]struct { []const u8, i32 }{ .{ "MACHINE", 0 }, .{ "CROSS", 0 }, .{ "MOD", 0 }, .{ "DRIVE", 0 }, .{ "LOW CUT", 20 }, .{ "HIGH CUT", 20000 }, .{ "MIX", 100 }, .{ "FEEDBACK", 50 } };
    for (s.x[0..20]) |*x| x.* = both(0.2);
    {
        var a = try Rig.init(.twin_delay);
        defer a.deinit();
        for (plain) |p| a.set(p[0], p[1]);
        a.run(s.x, s.y, .{});
        // A dotted eighth on the left, an eighth on the right.
        for ([_][3]f32{ .{ 18000, 0, 0.2 }, .{ 36000, 0, 0.1 }, .{ 12000, 1, 0.2 }, .{ 24000, 1, 0.1 }, .{ 12000, 0, 0 }, .{ 18000, 1, 0 } }) |w| try near(w[2], Peak.f(s.y, @as(usize, @intFromFloat(w[0])) + 8, @intFromFloat(w[1])), 0.02);
    }
    // Backwards, the last of two clicks comes first.
    @memset(s.x, both(0));
    for (s.x[8000..8020]) |*x| x.* = both(0.8);
    for (s.x[10000..10020]) |*x| x.* = both(0.4);
    {
        var a = try Rig.init(.twin_delay);
        defer a.deinit();
        for (plain) |p| a.set(p[0], p[1]);
        a.set("SYNC L", 6);
        a.set("FEEDBACK", 0);
        a.set("REVERSE", 1);
        a.run(s.x, s.y, .{});
        errdefer std.debug.print("{d} {d}\n", .{ Peak.f(s.y, 13990, 0), Peak.f(s.y, 15990, 0) });
        try near(0.4 * 0.25, Peak.f(s.y, 13990, 0), 0.02);
        try near(0.8 * 0.75, Peak.f(s.y, 15990, 0), 0.04);
    }
    for (0..4) |machine| {
        var a = try Rig.init(.twin_delay);
        defer a.deinit();
        a.set("MACHINE", @intCast(machine));
        a.set("MIX", 100);
        @memset(s.x, both(0));
        hiss(s.x[0..24000], 5, 0.3);
        a.run(s.x[0..24000], s.y[0..24000], .{});
        a.set("HOLD", 1);
        a.run(s.x[24000..], s.y[24000..], .{});
        const first = power(s.y[24000 + 6000 .. 24000 + 6000 + 18000]);
        for (0..10) |_| a.run(s.x[24000..], s.y[24000..], .{});
        try expect(first > 0.05);
        try near(0, d.decibels(power(s.y[24000 + 6000 .. 24000 + 6000 + 18000]) / first), 0.5);
    }
}
test "a flanger digs its notches where its delay says, and through zero nothing is left" {
    const s = try Sound.init(48000);
    defer s.deinit();
    var a = try Rig.init(.flanger);
    defer a.deinit();
    a.set("DEPTH", 0);
    a.set("FEEDBACK", 0);
    a.set("MANUAL MS", 100);
    for ([_]f32{ 500, 1000, 1500 }, [_]f32{ 0, 0.5, 0 }) |hz, want| {
        sine(s.x, hz, 0.5);
        a.run(s.x, s.y, .{});
        try near(want, tone(s.y[24000..], hz, 0), 0.01);
    }
    // At zero, the copy lies on the sound, and upside down it takes it away.
    a.set("MODE", 1);
    a.set("INVERT", 1);
    hiss(s.x, 5, 0.5);
    a.run(s.x, s.y, .{});
    try expect(power(s.y[24000..]) < 0.001);
    // A sweep passes there, and is loud before and after.
    a.set("DEPTH", 100);
    a.set("PHASE", 0);
    a.set("SHAPE", 1);
    a.set("RATE HZ", 200);
    sine(s.x, 400, 0.5);
    a.run(s.x, s.y, .{});
    var least: f32 = 1;
    var most: f32 = 0;
    for (10..190) |i| {
        const loud = power(s.y[i * 240 ..][0..240]);
        least = @min(least, loud);
        most = @max(most, loud);
    }
    errdefer std.debug.print("{d} to {d}\n", .{ least, most });
    try expect(least < 0.1 * most);
    // An endless sweep is as loud all the time.
    hiss(s.x, 5, 0.5);
    for ([_]i32{ 2, 3 }) |mode| {
        a.set("MODE", mode);
        a.run(s.x, s.y, .{});
        for (2..20) |i| try near(0, d.decibels(power(s.y[i * 2400 ..][0..2400]) / power(s.y[4800..])), 2);
    }
}
test "every chorus keeps the level, and all but the vibrato spread the sound" {
    const s = try Sound.init(96000);
    defer s.deinit();
    hiss(s.x, 5, 0.3);
    for (s.x) |*x| x.* = both(x.*[0]);
    for (0..5) |mode| {
        var a = try Rig.init(.chorus);
        defer a.deinit();
        a.set("MODE", @intCast(mode));
        a.set("MIX", 100);
        for ([_]i32{ 1, 5, 8 }) |voices| {
            a.set("VOICES", voices);
            a.run(s.x, s.y, .{});
            const change = d.decibels(power(s.y[4800..]) / power(s.x[4800..]));
            errdefer std.debug.print("mode {d}, {d} voices: {d} dB\n", .{ mode, voices, change });
            try near(0, change, 3);
            var apart: f32 = 0;
            for (s.y[4800..]) |y| apart = @max(apart, @abs(y[0] - y[1]));
            if (mode != 2 and (mode != 4 or voices > 1)) try expect(apart > 0.05) else try expect(apart < 0.0001);
        }
    }
}
/// How often a sound goes up through nothing, as a frequency.
fn crossings(x: []const Pair, side: usize) f64 {
    var first: f64 = 0;
    var last: f64 = 0;
    var n: f64 = -1;
    for (x[1..], x[0 .. x.len - 1], 1..) |b, a, i| if (on(a, side) <= 0 and on(b, side) > 0) {
        last = @as(f64, @floatFromInt(i)) - on(b, side) / (on(b, side) - on(a, side));
        if (n < 0) first = last;
        n += 1;
    };
    return n * rate / (last - first);
}
test "a bucket brigade passes what its filters let through, as late as its clock says" {
    const s = try Sound.init(28800);
    defer s.deinit();
    for ([_]i32{ 10, 35, 100 }) |tenths| {
        // Two tones close to each other say how late the sound is.
        const chip = @as(f64, @floatFromInt(tenths)) / 10;
        var turn: [2]f64 = undefined;
        for (&turn, [_]f32{ 1000, 1050 }) |*t, hz| {
            var a = try Rig.init(.bbd_chorus);
            defer a.deinit();
            for ([_]struct { []const u8, i32 }{ .{ "MODE", 4 }, .{ "DEPTH", 0 }, .{ "MIX", 100 }, .{ "DELAY MS", tenths } }) |v| a.set(v[0], v[1]);
            sine(s.x, hz, 0.1);
            a.run(s.x, s.y, .{});
            var re: f64 = 0;
            var im: f64 = 0;
            for (s.y[4800..], 4800..) |y, i| {
                const w = std.math.tau * @as(f64, hz) * @as(f64, @floatFromInt(i)) / rate;
                re += y[0] * @sin(w);
                im += y[0] * @cos(w);
            }
            t.* = std.math.atan2(-im, re) / std.math.tau;
            // Each sample is held until the next one, which takes a little.
            const held = std.math.pi * @as(f64, hz) * chip / 128000.0;
            const level: f32 = @floatCast(@sqrt(re * re + im * im) / 1200.0 * held / @sin(held));
            try near(-1.62, d.decibels(level), 0.02);
        }
        const turns = turn[1] - turn[0];
        const ms = (turns - @floor(turns)) / 50 * 1000;
        // Both filters together take 0.083 ms, and the hold is half a tick.
        errdefer std.debug.print("{d} instead of {d} ms\n", .{ ms, chip });
        try std.testing.expectApproxEqAbs(chip * (1 + 0.5 / 128.0) + 0.083, ms, 0.004);
    }
    // 15 kHz are close to nothing at a quick clock. A slow one turns them into 9.
    for ([_]i32{ 10, 53 }, [_][2]f32{ .{ -200, -55 }, .{ -24, -17 } }) |tenths, range| {
        var a = try Rig.init(.bbd_chorus);
        defer a.deinit();
        for ([_]struct { []const u8, i32 }{ .{ "MODE", 4 }, .{ "DEPTH", 0 }, .{ "MIX", 100 }, .{ "DELAY MS", tenths } }) |v| a.set(v[0], v[1]);
        sine(s.x, 15000, 0.1);
        a.run(s.x, s.y, .{});
        const clock = 128.0 / (@as(f64, @floatFromInt(tenths)) / 10000.0);
        const level = d.decibels(tone(s.y[4800..], @abs(clock - 15000), 0) / 0.1);
        errdefer std.debug.print("{d} dB at a clock of {d} Hz\n", .{ level, clock });
        try expect(level > range[0] and level < range[1]);
    }
}
test "the BBD chorus bends the pitch as a Juno-60 does" {
    const s = try Sound.init(96000);
    defer s.deinit();
    sine(s.x, 1000, 0.1);
    // In the first quarter of a cycle the delay of one side falls, and that of
    // the other rises. The pitch is off by four swings times the speed.
    for ([_]i32{ 0, 1 }, [_]f64{ 0.513, 0.863 }) |mode, hz| {
        var a = try Rig.init(.bbd_chorus);
        defer a.deinit();
        a.set("MODE", mode);
        a.set("MIX", 100);
        a.run(s.x, s.y, .{});
        const part = s.y[4800..24000];
        const bend = 4 * 0.001845 * hz;
        for ([_]f64{ 1 + bend, 1 - bend }, 0..) |want, side| try std.testing.expectApproxEqAbs(1000 * want, crossings(part, side), 0.3);
    }
    // With both buttons pressed it is the same on both sides.
    var a = try Rig.init(.bbd_chorus);
    defer a.deinit();
    a.set("MODE", 2);
    a.run(s.x, s.y, .{});
    for (s.y) |y| try equal(y[0], y[1]);
    // Every mode keeps the level, and noise is there without a sound.
    for (0..5) |mode| {
        var b = try Rig.init(.bbd_chorus);
        defer b.deinit();
        b.set("MODE", @intCast(mode));
        b.set("MIX", 100);
        b.run(s.x, s.y, .{});
        try near(-1.62, d.decibels(power(s.y[9600..]) / power(s.x[9600..])), 1.5);
        @memset(s.x, both(0));
        b.set("NOISE", 100);
        b.run(s.x, s.y, .{});
        const hum = d.decibels(power(s.y[9600..]));
        errdefer std.debug.print("mode {d}: noise at {d} dB\n", .{ mode, hum });
        try expect(hum > -52 and hum < -38);
        sine(s.x, 1000, 0.1);
    }
    // Driven hard, a loud sound is held, and stays about as loud.
    sine(s.x, 200, 0.35);
    a.set("MODE", 4);
    a.set("DEPTH", 0);
    a.set("MIX", 100);
    a.set("DRIVE DB", 24);
    a.run(s.x, s.y, .{});
    try near(-1.62, d.decibels(power(s.y[9600..]) / power(s.x[9600..])), 2);
    try expect(tone(s.y[9600..], 600, 0) > 0.01);
}

const Bank = @import("bank.zig");
const Complex = std.math.Complex(f64);
/// Admittances in a row: what a voltage becomes behind each pair of a resistor in
/// the way and something to the ground.
fn along(ways: []const Complex, grounds: []const Complex) Complex {
    // From the end, where one volt is, back to where it comes from.
    var volt = Complex.init(1, 0);
    var amp = Complex.init(0, 0);
    var i = ways.len;
    while (i > 0) {
        i -= 1;
        amp = amp.add(volt.mul(grounds[i]));
        volt = volt.add(amp.mul(ways[i]));
    }
    return volt.reciprocal();
}
fn number(x: f64) Complex {
    return .init(x, 0);
}
test "each band of Causeway is the two coils of the 914 with their capacitors" {
    var s = try Sound.init(24000);
    defer s.deinit();
    const names = [_][]const u8{ "LOW", "125", "175", "250", "350", "500", "700", "1K", "1.4K", "2K", "2.8K", "4K", "5.6K", "HIGH" };
    for ([_]struct { usize, f64, [2]f64 }{ .{ 1, 125, .{ 3, 2.5 } }, .{ 6, 700, .{ 0.6, 0.4 } }, .{ 9, 2000, .{ 0.2, 0.15 } } }) |band| for ([_]i32{ 8, 40 }) |ring| {
        const gain = struct {
            fn f(hz: f64, middle: f64, coils: [2]f64, q: f64) f64 {
                const w = Complex.init(0, std.math.tau * hz);
                const at = std.math.tau * middle;
                var tanks: [2]Complex = undefined;
                for (&tanks, coils) |*y, henries| y.* = w.mul(number(henries)).reciprocal().add(w.mul(number(1 / (at * at * henries)))).add(number(1 / (q * at * henries)));
                tanks[1] = tanks[1].add(number(1.0 / 33e3));
                return along(&.{ number(47e3), number(22e3) }, &tanks).magnitude();
            }
        }.f;
        for ([_]f64{ 0.5, 0.8, 0.95, 1, 1.1, 1.6 }) |times| {
            var r = try Rig.init(.filter_bank);
            defer r.deinit();
            for (names, 0..) |name, i| r.set(name, if (i == band[0]) 100 else 0);
            r.set("COILS", ring);
            r.set("OUT DB", 0);
            // The trapezoidal rule bends the frequencies above a little.
            const hz = band[1] * times;
            const bent = band[1] * @tan(std.math.pi * hz / rate) / @tan(std.math.pi * band[1] / rate);
            sine(s.x, @floatCast(hz), 0.5);
            r.run(s.x, s.y, .{});
            const want = gain(bent, band[1], band[2], @floatFromInt(ring)) / gain(band[1], band[1], band[2], @floatFromInt(ring));
            errdefer std.debug.print("{s}, coils {d}, {d} Hz\n", .{ names[band[0]], ring, hz });
            try near(@as(f32, @floatCast(want)), tone(s.y[8000..], hz, 1) / 0.5, 0.004);
        }
    };
}
test "below and above its bands stand the two ends of the 907A, moved along" {
    var s = try Sound.init(24000);
    defer s.deinit();
    for ([_]bool{ false, true }) |high| for ([_]f64{ 40, 90, 115, 250, 1000, 5000, 7000, 9000, 15000 }) |hz| {
        var r = try Rig.init(.filter_bank);
        defer r.deinit();
        for (fx.params(.filter_bank)[0..14]) |p| r.set(p.name, 0);
        r.set(if (high) "HIGH" else "LOW", 100);
        r.set("OUT DB", 0);
        sine(s.x, @floatCast(hz), 0.5);
        r.run(s.x, s.y, .{});
        // An octave below for the one, and above for the other.
        const w = Complex.init(0, std.math.tau * hz * @as(f64, if (high) 0.5 else 2));
        const coil = struct {
            fn f(at: Complex, henries: f64, farads: f64) Complex {
                return at.mul(number(henries)).add(number(@sqrt(henries / farads) / 20));
            }
        }.f;
        const want = if (high) blk: {
            const c = w.mul(number(0.003e-6)).reciprocal();
            const l = coil(w, 0.3, 0.003e-6).reciprocal();
            break :blk along(&.{ c.add(number(15e3)), c }, &.{ l, l.add(number(1.0 / 22e3)) }).magnitude() / 0.5946;
        } else blk: {
            const c = w.mul(number(0.27e-6));
            const l = coil(w, 5, 0.27e-6);
            break :blk along(&.{ l.add(number(6.8e3)), l }, &.{ c, c.add(number(1.0 / 6.8e3 + 1.0 / 22e3)) }).magnitude() / 0.4181;
        };
        errdefer std.debug.print("{}, {d} Hz\n", .{ high, hz });
        // Near half the rate, a filter cannot follow the circuit all the way.
        try near(@as(f32, @floatCast(want)), tone(s.y[8000..], hz, 0) / 0.5, @as(f32, if (high and hz >= 5000) 0.09 else 0.01));
    };
}
test "Causeway plays its bands in patterns, and the same step always sounds the same" {
    // Every band gets its turn, and none of them all the time.
    for (1..11) |pattern| for (0..Bank.bands) |band| {
        var turns: usize = 0;
        for (0..840) |step| turns += @intFromBool(Bank.plays(pattern, @intCast(step), @intCast(band)));
        errdefer std.debug.print("pattern {d}, band {d}: {d}\n", .{ pattern, band, turns });
        try expect(turns >= 38 and turns <= 420);
    };
    var s = try Sound.init(48000);
    defer s.deinit();
    const again = try alloc.alloc(Pair, 48000);
    defer alloc.free(again);
    hiss(s.x, 5, 0.3);
    const Run = struct {
        fn f(x: []const Pair, y: []Pair, from: f64, before: usize) !void {
            var r = try Rig.init(.filter_bank);
            defer r.deinit();
            r.set("PATTERN", 1);
            r.set("DECAY", 30);
            r.set("LOW", 0);
            r.set("HIGH", 0);
            r.clock = .{ .rate = rate, .tempo = 120, .playing = true, .position = from, .step = 2.0 / 48000.0 };
            // Whatever it did before the song came here.
            r.clock.position -= 2.0 / 48000.0 * @as(f64, @floatFromInt(before));
            r.run(x[x.len - before ..], y[0..before], .{});
            r.run(x, y, .{});
        }
    }.f;
    try Run(s.x, s.y, 8, 6400);
    try Run(s.x, again, 8, 12800);
    // What rang before has died away after a tenth of a second.
    for (s.y[4800..], again[4800..]) |a, b| try expect(d.loudest(a - b) < 1e-4);
    // Sixteenths at 120 beats per minute take 6000 frames, and each step is
    // a band above the one before. Eight beats are 32 steps, so it begins with
    // the ninth.
    for (0..8) |n| {
        const part = s.y[n * 6000 + 200 ..][0..3000];
        const band = (32 + n) % 12;
        const hz = ([_]f64{ 125, 175, 250, 350, 500, 700, 1000, 1400, 2000, 2800, 4000, 5600 })[band];
        // How often it goes up through nothing tells where most of it is.
        var climbs: f64 = 0;
        for (part[0 .. part.len - 1], part[1..]) |a, b| climbs += @floatFromInt(@intFromBool(a[0] <= 0 and b[0] > 0));
        errdefer std.debug.print("step {d}: {d} Hz instead of {d}\n", .{ n, climbs * 16, hz });
        try expect(climbs * 16 > hz * 0.8 and climbs * 16 < hz * 1.25);
    }
}
test "SHIFT and its jack move all of Causeway, and COILS makes its bands ring longer" {
    var s = try Sound.init(24000);
    defer s.deinit();
    for ([_]bool{ false, true }) |jack| {
        var r = try Rig.init(.filter_bank);
        defer r.deinit();
        for (fx.params(.filter_bank)[0..14]) |p| r.set(p.name, 0);
        r.set("1K", 100);
        r.set("OUT DB", 0);
        if (!jack) r.set("SHIFT", 12);
        // Half of two octaves, by the knob that every CV has.
        sine(s.x, 2000, 0.5);
        r.run(s.x, s.y, .{ .cv = if (jack) 1 else null });
        try near(0.5, tone(s.y[8000..], 2000, 0), 0.01);
    }
    var left: [2]f32 = undefined;
    for ([_]i32{ 5, 80 }, &left) |ring, *x| {
        var r = try Rig.init(.filter_bank);
        defer r.deinit();
        for (fx.params(.filter_bank)[0..14]) |p| r.set(p.name, 0);
        r.set("250", 100);
        r.set("COILS", ring);
        @memset(s.x, both(0));
        s.x[0] = both(1);
        r.run(s.x, s.y, .{});
        x.* = power(s.y[2400..4800]) / power(s.y[0..1200]);
    }
    try expect(left[1] > 10 * left[0]);
}

/// How loud the overtones are beside a tone, in decibels.
fn overtone(y: []const Pair, hz: f64, k: f64) f32 {
    return d.decibels(tone(y, hz * k, 0) / tone(y, hz, 0));
}
test "each circuit of the preamp bends in its own way, and none changes how loud it is" {
    const s = try Sound.init(48000);
    defer s.deinit();
    sine(s.x, 200, 0.25);
    var second: [9]f32 = undefined;
    var third: [9]f32 = undefined;
    for (&second, &third, 0..) |*b, *c, i| {
        var a = try Rig.init(.preamp);
        defer a.deinit();
        a.set("CIRCUIT", @intCast(i));
        a.set("IRON IN", 0);
        a.set("IRON OUT", 0);
        for ([_]i32{ 0, 200, 400 }) |drive| {
            a.set("DRIVE DB", drive);
            a.run(s.x, s.y, .{});
            errdefer std.debug.print("circuit {d}, {d} dB: {d}\n", .{ i, drive, power(s.y[24000..]) });
            try near(0, d.decibels(power(s.y[24000..]) / power(s.x[24000..])), 1.5);
        }
        a.set("DRIVE DB", 60);
        a.run(s.x, s.y, .{});
        b.* = overtone(s.y[24000..], 200, 2);
        c.* = overtone(s.y[24000..], 200, 3);
    }
    errdefer std.debug.print("{any} {any}\n", .{ second, third });
    // The tubes make an octave, and an amplifier with feedback hardly anything.
    try expect(second[0] > -40 and second[0] > third[0] + 15 and second[2] < second[0] - 10 and second[5] < -70);
    for (0..second.len) |i| for (0..i) |k| try expect(@abs(second[i] - second[k]) + @abs(third[i] - third[k]) > 2);
    // Two tubes that pull in turns have no octave, and neither has an even output.
    try expect(second[6] < -70 and third[6] > -75 and second[7] < -70);
}
test "the preamp led back is straighter, more stages bend more, and its other knobs do what they say" {
    const s = try Sound.init(48000);
    defer s.deinit();
    const Case = struct { []const u8, i32 };
    const heard = struct {
        fn f(sound: Sound, settings: []const Case) !void {
            var a = try Rig.init(.preamp);
            defer a.deinit();
            for ([_]Case{ .{ "CIRCUIT", 0 }, .{ "IRON IN", 0 }, .{ "IRON OUT", 0 }, .{ "DRIVE DB", 60 } }) |v| a.set(v[0], v[1]);
            for (settings) |v| a.set(v[0], v[1]);
            a.run(sound.x, sound.y, .{});
        }
    }.f;
    sine(s.x, 200, 0.25);
    var bent: [3]f32 = undefined;
    for (&bent, [_]Case{ .{ "FEEDBACK", 0 }, .{ "FEEDBACK", 50 }, .{ "FEEDBACK", 100 } }) |*b, c| {
        try heard(s, &.{c});
        try near(0, d.decibels(power(s.y[24000..]) / power(s.x[24000..])), 1);
        b.* = overtone(s.y[24000..], 200, 2);
    }
    errdefer std.debug.print("{any}\n", .{bent});
    // It takes back about as much as it gives.
    try expect(bent[1] < bent[0] - 8 and bent[2] < bent[1] - 6);
    var odd: [3]f32 = undefined;
    for (&odd, 1..) |*o, n| {
        try heard(s, &.{ .{ "STAGES", @intCast(n) }, .{ "DRIVE DB", 120 } });
        try near(0, d.decibels(power(s.y[24000..]) / power(s.x[24000..])), 1.5);
        o.* = overtone(s.y[24000..], 200, 3);
    }
    errdefer std.debug.print("{any}\n", .{odd});
    try expect(odd[1] > odd[0] + 4 and odd[2] > odd[1]);
    // However many there are, the sound is not turned over.
    for (1..4) |n| {
        try heard(s, &.{ .{ "STAGES", @intCast(n) }, .{ "DRIVE DB", 0 } });
        var way: f64 = 0;
        for (s.y[24000..], 24000 - d.Twice.delay..) |y, i| way += y[0] * s.x[i][0];
        try expect(way > 0);
    }
    // Louder by what it is driven, and the other way up.
    try heard(s, &.{ .{ "CIRCUIT", 5 }, .{ "LEVEL", 1 } });
    try near(6, d.decibels(tone(s.y[24000..], 200, 0) / 0.25), 0.3);
    var up: f64 = 0;
    for (s.y[24000..], 24000 - d.Twice.delay..) |y, i| up += y[0] * s.x[i][0];
    try expect(up > 0);
    try heard(s, &.{ .{ "CIRCUIT", 5 }, .{ "PHASE", 1 } });
    up = 0;
    for (s.y[24000..], 24000 - d.Twice.delay..) |y, i| up += y[0] * s.x[i][0];
    try expect(up < 0);
    sine(s.x, 40, 0.1);
    try heard(s, &.{.{ "LOW CUT", 2 }});
    try near(-12.3, d.decibels(tone(s.y[24000..], 40, 0) / 0.1), 1);
    // A transformer with nothing behind it rings at the top, and too much makes it dull.
    sine(s.x, 15000, 0.05);
    var top: [3]f32 = undefined;
    for (&top, [_]i32{ 0, 50, 100 }) |*x, load| {
        try heard(s, &.{ .{ "IRON IN", 2 }, .{ "LOAD", load } });
        x.* = d.decibels(tone(s.y[24000..], 15000, 0) / 0.05);
    }
    errdefer std.debug.print("{any}\n", .{top});
    try expect(top[0] < top[1] - 3 and top[2] > top[1] + 2 and top[2] < 14);
}
test "the preamp minds a weak source, the temperature and the mains" {
    const s = try Sound.init(48000);
    defer s.deinit();
    const Case = struct { []const u8, i32 };
    const heard = struct {
        fn f(sound: Sound, settings: []const Case) !void {
            var a = try Rig.init(.preamp);
            defer a.deinit();
            for ([_]Case{ .{ "IRON IN", 0 }, .{ "IRON OUT", 0 } }) |v| a.set(v[0], v[1]);
            for (settings) |v| a.set(v[0], v[1]);
            a.run(sound.x, sound.y, .{});
        }
    }.f;
    // A weak source loses its top at a tube, and hardly any at an amplifier with
    // much feedback.
    sine(s.x, 12000, 0.05);
    var top: [4]f32 = undefined;
    for (&top, [_][2]i32{ .{ 0, 0 }, .{ 0, 50 }, .{ 0, 100 }, .{ 5, 100 } }) |*x, c| {
        try heard(s, &.{ .{ "CIRCUIT", c[0] }, .{ "SOURCE", c[1] } });
        x.* = d.decibels(tone(s.y[24000..], 12000, 0) / 0.05);
    }
    errdefer std.debug.print("top {any}\n", .{top});
    try expect(top[1] < top[0] - 1 and top[2] < top[1] - 4 and top[3] > -1.5);
    // Through a transformer it also loses the lowest, and a loud one bends more.
    var low: [2]f32 = undefined;
    var bent: [2]f32 = undefined;
    for (&low, &bent, [_]i32{ 0, 100 }) |*x, *b, source| {
        sine(s.x, 30, 0.1);
        try heard(s, &.{ .{ "CIRCUIT", 5 }, .{ "IRON IN", 2 }, .{ "SOURCE", source } });
        x.* = d.decibels(tone(s.y[24000..], 30, 0) / 0.1);
        sine(s.x, 80, 0.9);
        try heard(s, &.{ .{ "CIRCUIT", 5 }, .{ "IRON IN", 2 }, .{ "DRIVE DB", 0 }, .{ "SOURCE", source } });
        b.* = overtone(s.y[24000..], 80, 3);
    }
    errdefer std.debug.print("low {any}, bent {any}\n", .{ low, bent });
    try expect(low[1] < low[0] - 3 and bent[1] > bent[0] + 3);
    // Germanium is another amplifier when it is hot, silicon a little, and a tube is not.
    sine(s.x, 200, 0.25);
    var moved: [3]f32 = undefined;
    for (&moved, [_]i32{ 3, 2, 0 }) |*m, kind| {
        var second: [3]f32 = undefined;
        for (&second, [_]i32{ 0, 25, 60 }) |*b, heat| {
            try heard(s, &.{ .{ "CIRCUIT", kind }, .{ "HEAT C", heat }, .{ "DRIVE DB", 120 } });
            try near(0, d.decibels(power(s.y[24000..]) / power(s.x[24000..])), 1.5);
            b.* = overtone(s.y[24000..], 200, 2);
        }
        m.* = @abs(second[0] - second[1]) + @abs(second[1] - second[2]);
        errdefer std.debug.print("circuit {d}: {any}\n", .{ kind, second });
        try expect(kind == 0 or m.* > 0.2);
    }
    errdefer std.debug.print("moved {any}\n", .{moved});
    try expect(moved[0] > 2 and moved[0] > moved[1] and moved[2] == 0);
    // Where the two halves of an output hand over, warmth closes the gap.
    sine(s.x, 200, 0.02);
    var gap: [3]f32 = undefined;
    for (&gap, [_]i32{ 0, 25, 60 }) |*g, heat| {
        try heard(s, &.{ .{ "CIRCUIT", 7 }, .{ "HEAT C", heat } });
        g.* = overtone(s.y[24000..], 200, 3);
    }
    errdefer std.debug.print("gap {any}\n", .{gap});
    try expect(gap[0] > gap[1] and gap[1] > gap[2]);
    // The mains are as loud as they are set, at their own pitch.
    @memset(s.x, both(0));
    for ([_]i32{ 0, 1 }, [_]f64{ 50, 60 }) |mains, hz| {
        try heard(s, &.{ .{ "CIRCUIT", 0 }, .{ "HUM DB", -500 }, .{ "MAINS", mains }, .{ "DRIVE DB", 0 } });
        errdefer std.debug.print("{d} Hz: {d}\n", .{ hz, d.decibels(tone(s.y[24000..], hz, 0)) });
        try near(-52, d.decibels(tone(s.y[24000..], hz, 0)), 1);
        try expect(tone(s.y[24000..], 110 - hz, 0) < 0.05 * tone(s.y[24000..], hz, 0));
    }
}
test "tape loses its highs the slower it runs, hums nothing, and comes out even in time" {
    const s = try Sound.init(48000);
    defer s.deinit();
    var last: f32 = -200;
    for (0..5) |speed| {
        var a = try Rig.init(.tape_machine);
        defer a.deinit();
        a.set("SPEED", @intCast(speed));
        a.set("WOW", 0);
        a.set("FLUTTER", 0);
        a.set("BUMP", 0);
        a.set("DRIVE DB", 0);
        sine(s.x, 1000, 0.1);
        a.run(s.x, s.y, .{});
        const mid = tone(s.y[24000..], 1000, 0);
        sine(s.x, 14000, 0.1);
        a.run(s.x, s.y, .{});
        const top = d.decibels(tone(s.y[24000..], 14000, 0) / mid);
        errdefer std.debug.print("speed {d}: {d} dB at 14 kHz after {d}, {d} in the middle\n", .{ speed, top, last, mid });
        try expect(top > last + 1 and top < 0.5);
        if (speed == 0) try expect(top < -9);
        if (speed == 4) try expect(top > -3);
        last = top;
    }
    // Without wow and flutter, a sound comes when it is said to.
    var a = try Rig.init(.tape_machine);
    defer a.deinit();
    for ([_][]const u8{ "WOW", "FLUTTER", "BUMP" }) |name| a.set(name, 0);
    a.set("SPEED", 4);
    sine(s.x, 500, 0.1);
    a.run(s.x, s.y, .{});
    const late = fx.behind(.tape_machine, a.values[0..fx.params(.tape_machine).len], rate);
    var with: f64 = 0;
    var beside: f64 = 0;
    for (s.y[24000..36000], 24000 - late..) |y, i| {
        with += y[0] * s.x[i][0];
        beside += y[0] * s.x[i - 24][0];
    }
    // Magnetism is late by itself, and a filter turns the phase a little.
    errdefer std.debug.print("with {d}, beside {d}\n", .{ with, beside });
    try expect(with > 0 and @abs(beside) < 0.35 * with);
}
test "wow bends the pitch, and hiss is only there if it is asked for" {
    const s = try Sound.init(96000);
    defer s.deinit();
    var a = try Rig.init(.tape_machine);
    defer a.deinit();
    a.run(s.x, s.y, .{});
    for (s.y) |y| try expect(d.loudest(y) == 0);
    a.set("HISS DB", -500);
    a.run(s.x, s.y, .{});
    try near(-50, d.decibels(power(s.y[9600..])), 12);
    a.set("HISS DB", -1000);
    var spread: [2]f32 = undefined;
    for ([_]i32{ 0, 100 }, &spread) |wow, *to| {
        a.set("WOW", wow);
        a.set("FLUTTER", 0);
        sine(s.x, 1000, 0.1);
        a.run(s.x, s.y, .{});
        // The longest and the shortest wave, over ten turns each.
        var from: f32 = 1e9;
        var till: f32 = 0;
        var turns: usize = 0;
        var began: f32 = 0;
        for (s.y[9600 .. s.y.len - 1], s.y[9601..], 0..) |x, y, i| if (x[0] < 0 and y[0] >= 0) {
            const at = @as(f32, @floatFromInt(i)) + x[0] / (x[0] - y[0]);
            if (turns % 10 == 0) {
                if (turns > 0) {
                    from = @min(from, at - began);
                    till = @max(till, at - began);
                }
                began = at;
            }
            turns += 1;
        };
        to.* = till / from - 1;
    }
    errdefer std.debug.print("{any}\n", .{spread});
    try expect(spread[0] < 0.0005 and spread[1] > 0.005 and spread[1] < 0.06);
}
test "a console bends each track by itself, and precisely if it is told to" {
    const s = try Sound.init(48000);
    defer s.deinit();
    const other = try alloc.alloc(Pair, s.x.len);
    defer alloc.free(other);
    const all = try alloc.alloc(Pair, s.x.len);
    defer alloc.free(all);
    sine(s.x, 1000, 0.5);
    sine(other, 1300, 0.5);
    for (all, s.x, other) |*y, a, b| y.* = a + b;
    const run = struct {
        fn f(a: *Rig, sum: []const Pair, parts: []const []const Pair, y: []Pair) void {
            const values = a.values[0..fx.params(.console).len];
            var i: usize = 0;
            while (i < sum.len) : (i += 64) {
                fx.begin(a.fx, values, &a.clock);
                var list: [2]fx.Console.Part = undefined;
                for (parts, list[0..parts.len], 5..) |p, *to, id| to.* = .{ .id = id, .sound = p[i..][0..64] };
                fx.run(a.fx, values, &.{ .audio = sum[i..][0..64], .parts = list[0..parts.len], .clock = &a.clock }, y[i..][0..64], null);
            }
        }
    }.f;
    var apart: [2]f32 = undefined;
    for (&apart, 0..) |*to, k| {
        var a = try Rig.init(.console);
        defer a.deinit();
        a.clock.frames = 64;
        for ([_][]const u8{ "SAG", "BLEED", "IRON" }) |name| a.set(name, 0);
        a.set("CONSOLE", 3);
        a.set("DRIVE DB", 90);
        const both_of = [_][]const Pair{ s.x, other };
        run(&a, all, if (k == 0) &both_of else &.{}, s.y);
        // What two tones make of each other, which only one amplifier for both can.
        to.* = d.decibels(tone(s.y[24000..], 300, 0) / 0.5);
        a.set("CONSOLE", 0);
        a.set("OUT DB", 0);
        run(&a, all, if (k == 0) &both_of else &.{}, s.y);
        for (s.y[24000 + d.Twice.delay .. 47000], all[24000 .. 47000 - d.Twice.delay]) |x, y| try near(x[0], y[0], 0.004);
    }
    errdefer std.debug.print("{any}\n", .{apart});
    try expect(apart[1] > apart[0] + 4);
    // Tracks come and go, and there may be more than it has channels for.
    var a = try Rig.init(.console);
    defer a.deinit();
    var random = std.Random.DefaultPrng.init(3);
    const r = random.random();
    const values = a.values[0..fx.params(.console).len];
    for (0..400) |_| {
        var list: [64]fx.Console.Part = undefined;
        const n = r.uintAtMost(usize, 64);
        const shift = r.uintLessThan(u64, 9);
        for (list[0..n], 0..) |*p, i| p.* = .{ .id = 1 + (i * 7 + shift) % 71, .sound = s.x[i * 64 ..][0..64] };
        a.clock.frames = 64;
        fx.begin(a.fx, values, &a.clock);
        fx.run(a.fx, values, &.{ .audio = s.x[0..64], .parts = list[0..n], .clock = &a.clock }, s.y[0..64], null);
        const c = &a.fx.console.state;
        try equal(@min(fx.Console.most, @max(1, n)), c.count);
        for (list[0..@min(n, fx.Console.most)], c.channels[0..@min(n, fx.Console.most)]) |p, *x| try equal(p.id, x.id);
        for (s.y[0..64]) |y| try expect(d.loudest(y) < 64);
    }
}
test "the limiter also finds the peaks between the frames" {
    const s = try Sound.init(24000);
    defer s.deinit();
    // Every frame has 0.707 of what the wave reaches.
    for (s.x, 0..) |*x, i| x.* = both(@floatCast(1.6 * @sin(std.math.tau * (@as(f64, @floatFromInt(i % 4)) / 4 + 0.125))));
    for ([_]i32{ 0, 1 }, [_]f32{ 1.35, 1.0 }) |exact, most| {
        var a = try Rig.init(.limiter);
        defer a.deinit();
        a.set("CEILING", 0);
        a.set("PEAKS", exact);
        a.run(s.x, s.y, .{});
        var p = d.Peaks{};
        var top: f32 = 0;
        for (s.y, 0..) |y, i| {
            const v = d.loudest(p.next(y));
            if (i > 12000) top = @max(top, v);
        }
        errdefer std.debug.print("{d}: {d}\n", .{ exact, top });
        try near(most, top, 0.08);
        if (exact == 1) try expect(top < 1.01);
    }
}

/// How high the wave is between two frames.
fn highest(x: []const Pair) f32 {
    var most: f32 = 0;
    for (x) |v| most = @max(most, d.loudest(v));
    return most;
}
test "bands add up to the sound they came from" {
    const Three = @import("bands.zig").Bank(&.{ 120, 2500 });
    var b = Three{};
    b.set(rate);
    var n = d.Noise{ .state = 9 };
    for (0..4000) |_| {
        const x = n.pair();
        var sum = both(0);
        for (b.split(x)) |y| sum += y;
        try expect(d.loudest(sum - x) < 1e-5);
    }
}
test "Kingfisher moves the starts and the tails, and leaves a steady tone alone" {
    const s = try Sound.init(48000);
    defer s.deinit();
    var a = try Rig.init(.microdynamics);
    defer a.deinit();
    a.set("ATTACK", 120);
    a.set("SUSTAIN", 120);
    for ([_]f32{ 60, 1000, 6000 }) |hz| {
        sine(s.x, hz, 0.25);
        a.run(s.x, s.y, .{});
        errdefer std.debug.print("{d} Hz: {d}\n", .{ hz, power(s.y[24000..]) / power(s.x[24000..]) });
        try near(0, d.decibels(power(s.y[24000..]) / power(s.x[24000..])), 0.5);
    }
    // A tone that begins and dies away again.
    for (s.x, 0..) |*x, i| {
        const t = @as(f32, @floatFromInt(i % 12000)) / rate;
        x.* = both(0.25 * @exp(-t * 30) * @as(f32, @floatCast(@sin(std.math.tau * 1000.0 * @as(f64, @floatFromInt(i)) / rate))));
    }
    var start: [3]f32 = undefined;
    var tail: [3]f32 = undefined;
    for ([_][2]i32{ .{ 0, 0 }, .{ 120, 0 }, .{ 0, -120 } }, &start, &tail) |set, *first, *last| {
        a.set("ATTACK", set[0]);
        a.set("SUSTAIN", set[1]);
        a.run(s.x, s.y, .{});
        first.* = highest(s.y[24000..24400]);
        last.* = power(s.y[24000 + 3000 .. 24000 + 6000]);
    }
    errdefer std.debug.print("{any} {any}\n", .{ start, tail });
    try expect(start[1] > start[0] * 1.5);
    try expect(tail[2] < tail[0] * 0.6);
}
test "Timberline never goes over its ceiling, and keeps the detail on the bass" {
    const s = try Sound.init(48000);
    defer s.deinit();
    var a = try Rig.init(.clipper);
    defer a.deinit();
    a.set("DRIVE DB", 120);
    a.set("CEILING", -60);
    hiss(s.x, 3, 0.8);
    a.run(s.x, s.y, .{});
    try expect(highest(s.y) <= d.linear(-6) + 1e-5);
    // A loud low tone with a quiet high one on it, driven far over.
    for (s.x, 0..) |*x, i| {
        const t = std.math.tau * @as(f64, @floatFromInt(i)) / rate;
        x.* = both(@floatCast(0.6 * @sin(60 * t) + 0.04 * @sin(3000 * t)));
    }
    var high: [2]f32 = undefined;
    for ([_]i32{ 0, 100 }, &high) |keep, *to| {
        a.set("KEEP", keep);
        a.run(s.x, s.y, .{});
        to.* = tone(s.y[24000..], 3000, 0);
    }
    errdefer std.debug.print("{any}\n", .{high});
    try expect(high[1] > high[0] * 1.3);
}
test "Bedrock narrows the bass, adds overtones and an octave below, and turns phases" {
    const s = try Sound.init(48000);
    defer s.deinit();
    var a = try Rig.init(.bass_manager);
    defer a.deinit();
    // Only on one side: the bass goes to the middle, and the rest stays.
    for ([_]f32{ 40, 4000 }, [_]f32{ 0.5, 1 }) |hz, apart| {
        for (s.x, 0..) |*x, i| x.* = .{ @floatCast(0.5 * @sin(std.math.tau * @as(f64, hz) * @as(f64, @floatFromInt(i)) / rate)), 0 };
        a.set("MONO HZ", 200);
        a.run(s.x, s.y, .{});
        const left = tone(s.y[24000..], hz, 0);
        const right = tone(s.y[24000..], hz, 1);
        errdefer std.debug.print("{d} Hz: {d} {d}\n", .{ hz, left, right });
        const low = apart < 1;
        try near(if (low) @as(f32, 0.25) else 0.5, left, 0.03);
        try near(if (low) @as(f32, 0.25) else 0, right, 0.03);
    }
    a.set("MONO HZ", 0);
    sine(s.x, 80, 0.4);
    a.run(s.x, s.y, .{});
    try near(0.4, tone(s.y[24000..], 80, 0), 0.002);
    try expect(tone(s.y[24000..], 160, 0) < 0.001);
    a.set("HARMONIC", 100);
    a.run(s.x, s.y, .{});
    try expect(tone(s.y[24000..], 160, 0) > 0.1);
    a.set("HARMONIC", 0);
    a.set("SUB", 100);
    a.run(s.x, s.y, .{});
    errdefer std.debug.print("{d}\n", .{tone(s.y[24000..], 40, 0)});
    try expect(tone(s.y[24000..], 40, 0) > 0.1);
    a.set("SUB", 0);
    a.set("ROTATE", 2);
    a.run(s.x, s.y, .{});
    try near(0.4, tone(s.y[24000..], 80, 0), 0.002);
    a.set("ROTATE", 0);
    a.set("CUT HZ", 40);
    sine(s.x, 15, 0.4);
    a.run(s.x, s.y, .{});
    try expect(tone(s.y[24000..], 15, 0) < 0.03);
}
test "the limiter lets the loudest band give way first, and can let go by itself" {
    const s = try Sound.init(48000);
    defer s.deinit();
    // A loud kick tone with a quiet high one.
    for (s.x, 0..) |*x, i| {
        const t = std.math.tau * @as(f64, @floatFromInt(i)) / rate;
        x.* = both(@floatCast(1.2 * @sin(50 * t) + 0.1 * @sin(8000 * t)));
    }
    var high: [2]f32 = undefined;
    for ([_]i32{ 0, 100 }, &high) |split, *to| {
        var a = try Rig.init(.limiter);
        defer a.deinit();
        a.set("SPLIT", split);
        a.set("RELEASE", 20);
        a.run(s.x, s.y, .{});
        to.* = tone(s.y[24000..], 8000, 0);
        try expect(highest(s.y) <= d.linear(-0.3) + 1e-5);
    }
    errdefer std.debug.print("{any}\n", .{high});
    try expect(high[1] > high[0] * 1.1);
    // After a single click it is back at once, and after a loud stretch it takes a while.
    var after: [2]f32 = undefined;
    for ([_]usize{ 24, 24000 }, &after) |long, *to| {
        var a = try Rig.init(.limiter);
        defer a.deinit();
        a.set("AUTO", 1);
        sine(s.x, 1000, 0.3);
        for (s.x[0..long]) |*x| x.* *= both(8);
        a.run(s.x, s.y, .{});
        to.* = power(s.y[long + 4800 ..][0..2400]);
    }
    errdefer std.debug.print("{any}\n", .{after});
    try expect(after[0] > after[1] * 1.2);
}

test "C2 Saturation delayed dry path, isolated stereo, stable block splits and different circuits" {
    const sound = try Sound.init(4096);
    defer sound.deinit();
    for (sound.x, 0..) |*x, i| x.* = .{ @sin(@as(f32, @floatFromInt(i)) * 0.15) * 0.8, 0 };
    const expected = try std.testing.allocator.alloc(Pair, sound.x.len);
    defer std.testing.allocator.free(expected);
    for (0..5) |pass| {
        var rig = try Rig.init(.c2_saturation);
        defer rig.deinit();
        rig.set("CIRCUIT", if (pass == 2) 1 else 0);
        rig.set("POS START", 650);
        rig.set("NEG START", -350);
        rig.set("CHARACTER", if (pass == 3) 0 else 100);
        rig.set("MIX", if (pass == 4) 0 else 100);
        rig.run(sound.x, sound.y, .{ .block = if (pass == 1) 1 else 64 });
        var diff: f64 = 0;
        for (sound.y, 0..) |y, i| {
            try std.testing.expect(y[1] == 0 and std.math.isFinite(y[0]));
            if (pass == 0) expected[i] = y;
            if (pass == 4) try std.testing.expectEqual(if (i < fx.dsp.Twice.delay) fx.dsp.both(0) else sound.x[i - fx.dsp.Twice.delay], y);
            diff += @abs(y[0] - expected[i][0]);
        }
        if (pass == 1) try std.testing.expectEqual(@as(f64, 0), diff);
        if (pass == 2 or pass == 3) try std.testing.expect(diff > 1);
    }
}

test "C3 Dynamics matches C2 at zero and each history control changes the next hit" {
    const n = rate;
    const audio = try Sound.init(n);
    defer audio.deinit();
    const reference = try alloc.alloc(Pair, n);
    defer alloc.free(reference);
    const hit = n - 4096;
    for ([_]i32{ 0, 1 }) |kind| {
        for (0..6) |pass| {
            var r = try Rig.init(if (pass == 0) .c2_saturation else .c3_dynamics);
            defer r.deinit();
            r.set("CIRCUIT", kind);
            r.set("DRIVE DB", 6);
            r.set("POS START", 646);
            r.set("NEG START", 319);
            if (pass != 0) {
                r.set("MEMORY", if (pass == 2 or pass >= 5) 100 else 0);
                r.set("SAG", if (pass == 3 or pass >= 5) 100 else 0);
                r.set("HEAT", if (pass >= 4) 100 else 0);
            }
            for (audio.x, 0..) |*pair, i| {
                const t: f32 = @floatFromInt(i);
                pair.* = .{ if (i < hit - 96) 0.25 + 0.45 * @sin(t * 0.04) else if (i < hit) 0 else 0.46 * @sin(t * 0.07), 0 };
            }
            r.run(audio.x, audio.y, .{ .block = if (pass == 1) 1 else 64 });
            if (pass == 0) @memcpy(reference, audio.y);
            if (pass == 1) try expect(std.mem.eql(u8, std.mem.sliceAsBytes(reference), std.mem.sliceAsBytes(audio.y)));
            var diff: f64 = 0;
            for (audio.y[hit..], reference[hit..]) |v, w| {
                try expect(v[1] == 0 and std.math.isFinite(v[0]));
                diff += @abs(v[0] - w[0]);
            }
            if (pass >= 2) try expect(diff > 0.01);
        }
    }
}

test "C4 Forge delayed bypass and D1 Pressure key input survive frame splits" {
    const n = 4096;
    var x: [n]Pair = @splat(.{ 0.08, 0 });
    var y: [n]Pair = undefined;
    var ref: [n]Pair = undefined;
    var env: [n]f32 = undefined;
    const key: [n]Pair = @splat(.{ 0, 0.9 });
    x[0] = .{ 0.8, -0.7 };
    for ([_]fx.Kind{ .c4_forge, .d1_pressure }) |kind| {
        var rig = try Rig.init(kind);
        defer rig.deinit();
        for (0..2) |pass| {
            var r = try Rig.init(kind);
            defer r.deinit();
            r.run(&x, if (pass == 0) &ref else &y, .{ .block = if (pass == 0) 64 else 1 });
        }
        try std.testing.expectEqualSlices(Pair, &ref, &y);
        rig.set("MIX", 0);
        rig.run(&x, &y, .{});
        const delay = if (kind == .c4_forge) @as(usize, d.Twice.delay) else 0;
        try equal(delay, fx.behind(kind, rig.values[0..fx.params(kind).len], rate));
        for (y, 0..) |p, i| try equal(if (i < delay) both(0) else x[i - delay], p);
    }
    for (0..2) |link| {
        var r = try Rig.init(.d1_pressure);
        defer r.deinit();
        r.set("LINK", @intCast(link));
        r.set("ATTACK MS", 5);
        r.run(&x, &y, .{ .side = &key, .env = &env });
        try expect(env[n - 1] > 0.35 and env[n - 1] <= 1);
        try expect(y[n - 1][1] == 0);
        if (link == 1) try expect(y[n - 1][0] < 0.04) else try near(@as(f32, 0.08), y[n - 1][0], 0.00001);
    }
}

test "80s FX returns stay finite, sound and agree across split blocks" {
    const x = try alloc.alloc(Pair, rate);
    defer alloc.free(x);
    const y = try alloc.alloc(Pair, x.len);
    defer alloc.free(y);
    const z = try alloc.alloc(Pair, x.len);
    defer alloc.free(z);
    hiss(x, 42, 0.2);
    for ([_]fx.Kind{ .ecofx4, .harmonize80, .copper_air80, .dusk_choir80, .cut_bloom80, .reel_mist80, .horizon80, .vesper80, .glass_nave80, .canal_loop80, .tide_relay80, .fuzz701, .wah701, .arc_flange80, .boost701, .fuzz702, .fuzz703, .drive701, .vibe701, .chorus701, .cinder_x, .fang_x, .spiral_d2, .velvet_sky80 }) |kind| {
        errdefer std.debug.print("80s FX {t}\n", .{kind});
        var full = try Rig.init(kind);
        defer full.deinit();
        var split = try Rig.init(kind);
        defer split.deinit();
        full.set("MIX", 100);
        split.set("MIX", 100);
        full.run(x, y, .{});
        split.run(x, z, .{ .block = 7 });
        var energy: f64 = 0;
        for (y, z) |a, b| {
            try expect(d.loudest(a - b) < 1e-5);
            try expect(std.math.isFinite(a[0]) and std.math.isFinite(a[1]) and d.loudest(a) < 8);
            energy += @reduce(.Add, a * a);
        }
        try expect(energy > 0.1);
    }
}

test "80s FX gated room ends and reverse shape builds late" {
    const x = try alloc.alloc(Pair, rate / 2);
    defer alloc.free(x);
    @memset(x, both(0));
    x[0] = both(0.5);
    const y = try alloc.alloc(Pair, x.len);
    defer alloc.free(y);
    for (0..4) |i| {
        var r = try Rig.init(.cut_bloom80);
        defer r.deinit();
        r.set("MIX", 100);
        r.set("SHAPE", @intCast(i));
        r.set("LENGTH MS", 300);
        r.set("PRE MS", 20);
        r.set("CONTOUR", 100);
        r.run(x, y, .{});
        var early: f32 = 0;
        var late: f32 = 0;
        for (y, 0..) |v, j| {
            if (j < 960 or j > rate * 35 / 100) try expect(d.loudest(v) < 1e-7);
            if (j < rate * 17 / 100) early += @reduce(.Add, v * v) else late += @reduce(.Add, v * v);
        }
        try expect(early > 0 and late > 0);
        if (i == 1) try expect(late > 4 * early);
        if (i == 3) try expect(early > 4 * late);
    }
}

test "80s FX held sampler excludes live input and the ensemble opens a mono source" {
    const x = try alloc.alloc(Pair, rate);
    defer alloc.free(x);
    const y = try alloc.alloc(Pair, x.len);
    defer alloc.free(y);
    const z = try alloc.alloc(Pair, x.len);
    defer alloc.free(z);
    sine(x, 511, 0.26);
    for ([_]fx.Kind{ .dusk_choir80, .copper_air80 }) |kind| {
        var r = try Rig.init(kind);
        defer r.deinit();
        r.set("MIX", 100);
        r.run(x, y, .{});
        var side: f64 = 0;
        for (y) |v| side += (v[0] - v[1]) * (v[0] - v[1]);
        try expect(side > 0.5);
    }
    var a = try Rig.init(.reel_mist80);
    defer a.deinit();
    var b = try Rig.init(.reel_mist80);
    defer b.deinit();
    for ([_]*Rig{ &a, &b }) |r| {
        r.set("MIX", 100);
        r.run(x, y, .{});
        r.set("STATE", 1);
    }
    a.run(x, y, .{});
    @memset(x, both(0));
    b.run(x, z, .{});
    try std.testing.expectEqualSlices(Pair, y, z);
    var rms: f64 = 0;
    for (z) |v| rms += @reduce(.Add, v * v);
    try expect(rms > 0.1);
}

test "70s Pedals dry level is sample exact at reported latency through both inserts" {
    var input: [512]Pair = undefined;
    hiss(&input, 421, 0.7);
    var first: [input.len]Pair = undefined;
    var second: [input.len]Pair = undefined;
    var delay: usize = 0;
    for ([_]fx.Kind{ .wah701, .fuzz701 }, 0..) |kind, i| {
        var unit = try Rig.init(kind);
        defer unit.deinit();
        unit.set("MIX", 0);
        const latency = fx.behind(kind, unit.values[0..fx.params(kind).len], rate);
        try equal(23, latency);
        delay += latency;
        const out = if (i == 0) &first else &second;
        unit.run(if (i == 0) &input else &first, out, .{ .block = 7, .cv = 0.4 });
        for (out, 0..) |sample, index| try equal(if (index < delay) both(0) else input[index - delay], sample);
    }
}
