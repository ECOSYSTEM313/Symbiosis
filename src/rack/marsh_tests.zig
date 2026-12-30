const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Marsh = @import("marsh.zig");
const tests = @import("tests.zig");
const Rig = tests.Rig;
const Hand = tests.Hand;
const Pair = sig.Pair;
const both = sig.both;
const Burst = Marsh.Burst;
const Bird = Marsh.Bird;
const Leg = Marsh.Leg;
const Two = Marsh.Two;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const rate = 48000;

const Song = struct {
    m: *Module,
    hand: *Hand,
    fn init(kind: Module.Kind, settings: []const struct { []const u8, i32 }) !Song {
        const s = Song{ .m = try .create(alloc, kind, 1, rate), .hand = try alloc.create(Hand) };
        s.hand.* = .{};
        s.hand.in.count = @splat(0);
        for (settings) |v| try expect(s.m.setNamed(v[0], v[1]));
        return s;
    }
    fn deinit(s: *const Song) void {
        s.m.release();
        alloc.destroy(s.hand);
    }
    /// Plays from one place of a song to another, both in ticks.
    fn play(s: *const Song, from: f64, to: f64) void {
        s.run(from, to, true);
    }
    /// Goes on with it.
    fn on(s: *const Song, from: f64, to: f64) void {
        s.run(from, to, false);
    }
    fn run(s: *const Song, from: f64, to: f64, jump: bool) void {
        const step = 960.0 * 2 / @as(f64, rate);
        var position = from;
        while (position < to) : (position += step * sig.block) {
            s.hand.in.voices = 1;
            s.m.process(&s.hand.in, &.{ .rate = rate, .tempo = 120, .playing = true, .jump = jump and position == from, .position = position, .increment = step, .frames = sig.block }, 0, sig.block);
        }
    }
    fn at(s: *const Song, jack: usize, i: usize) f32 {
        return s.m.out[jack].at(0, i)[0];
    }
};

test "a burst has as many hits as it is told, faster and softer from one to the next" {
    var plan = Burst.Plan{ .hits = 5, .gap = 0.05, .hurry = 1, .fade = 0.5 };
    var b = Burst{};
    var starts: [40]f32 = undefined;
    var levels: [40]f32 = undefined;
    var many: usize = 0;
    var ends: usize = 0;
    var was: ?u32 = null;
    for (0..rate) |i| {
        ends += @intFromBool(b.next(&plan, i > 100 and i < 200, 1, 1, rate, 0));
        if (b.hit != was) if (b.hit != null) {
            starts[many] = @as(f32, @floatFromInt(i)) / rate;
            levels[many] = b.level;
            many += 1;
        };
        was = b.hit;
    }
    try equal(5, many);
    try equal(1, ends);
    // From the first gap to the last it is three octaves, in even steps.
    for (0..4) |k| try near(0.05 * @exp2(-0.75 * @as(f32, @floatFromInt(k))), starts[k + 1] - starts[k], 0.0001);
    for (0..5) |k| try near(1 - 0.1 * @as(f32, @floatFromInt(k)), levels[k], 0.0001);
    // Twice as slow with the cable, and the other way round it gets louder.
    plan.fade = -1;
    try near(0.2, Burst.loud(&plan, 0), 0.001);
    try near(1, Burst.loud(&plan, 4), 0.001);
    plan.hurry = 0;
    var ways: [2]usize = undefined;
    for (&ways, [_]f32{ 1, 2 }) |*n, slower| {
        b = .{};
        n.* = 0;
        _ = b.next(&plan, true, 1, slower, rate, 0);
        while (b.hit != null) : (n.* += 1) _ = b.next(&plan, false, 1, slower, rate, 0);
    }
    try near(0.25 * rate, @as(f32, @floatFromInt(ways[0])), 6);
    try near(0.5 * rate, @as(f32, @floatFromInt(ways[1])), 6);
}
test "a second trigger begins a burst anew, waits for it, or keeps it going" {
    for ([_]Burst.Mode{ .anew, .finish, .held }, [_]usize{ 7, 4, 8 }) |mode, want| {
        const plan = Burst.Plan{ .hits = 4, .gap = 0.01, .hurry = 0, .fade = 0, .mode = mode };
        var b = Burst{};
        var many: usize = 0;
        var before = b;
        for (0..rate / 4) |i| {
            const ms = i / 48;
            // Again after 35 milliseconds, or held for 75.
            const gate = if (mode == .held) ms < 75 else ms < 5 or ms >= 25 and ms < 30;
            _ = b.next(&plan, gate, 1, 1, rate, 0);
            if (b.hit != null and (before.hit != b.hit or before.since > b.since)) many += 1;
            before = b;
        }
        errdefer std.debug.print("{t}: {d}\n", .{ mode, many });
        try equal(want, many);
        try equal(null, b.hit);
    }
    // By chance some are left out, but never the first, and the same seed is the same row.
    const plan = Burst.Plan{ .hits = 32, .gap = 0.001, .hurry = 0, .fade = 0, .chance = 0.5, .scatter = 1 };
    var rows: [3]u32 = @splat(0);
    for (&rows, [_]u64{ 7, 7, 8 }) |*row, seed| {
        var b = Burst{};
        for (0..rate / 4) |i| {
            _ = b.next(&plan, i < 9, seed, 1, rate, 0);
            if (b.hit) |k| if (b.sounds) {
                row.* |= @as(u32, 1) << @intCast(k);
            };
        }
        try expect(row.* & 1 != 0 and @popCount(row.*) > 8 and @popCount(row.*) < 25);
    }
    try equal(rows[0], rows[1]);
    try expect(rows[0] != rows[2]);
}
test "Melody Walker stays, leaps and comes home as often as it is told" {
    const plain = Bird.Plan{ .many = 8, .stay = 0, .home = 0, .reach = Bird.Plan.far(0), .growth = 3.9, .phrase = 0, .repeat = 0, .seed = 3 };
    const Count = struct { stays: f32 = 0, homes: f32 = 0, far: f32 = 0 };
    const walk = struct {
        fn f(p: *const Bird.Plan) !Count {
            var b = Bird{};
            var c = Count{};
            var was: u32 = 0;
            for (0..1000) |n| {
                b.go(p, n, n > 0, 0);
                try expect(b.note < p.many and b.crowd > 0 and b.crowd < 1);
                if (n > 0) {
                    c.stays += @floatFromInt(@intFromBool(b.note == was));
                    c.homes += @floatFromInt(@intFromBool(b.note == 0));
                    c.far = @max(c.far, @abs(@as(f32, @floatFromInt(b.note)) - @as(f32, @floatFromInt(was))));
                }
                was = b.note;
            }
            return c;
        }
    }.f;
    // Without any leap it goes to a neighbour nearly always, and never stays.
    const calm = try walk(&plain);
    try equal(0, calm.stays);
    try expect(calm.far <= 3);
    var p = plain;
    p.stay = 0.5;
    try near(500, (try walk(&p)).stays, 60);
    p = plain;
    p.reach = Bird.Plan.far(1);
    const wild = try walk(&p);
    try expect(wild.far == 7 and wild.homes < 250);
    p.home = 0.6;
    try expect((try walk(&p)).homes > 550);
    // Two notes and nothing but leaps is to and fro.
    p = plain;
    p.many = 2;
    var b = Bird{};
    for (0..20) |n| {
        b.go(&p, n, n > 0, 0);
        try equal(@as(u32, @intCast(n % 2)), b.note);
    }
}
test "Melody Walker sings its first phrase again, and the same place of a song always sounds the same" {
    var plan = Bird.Plan{ .many = 12, .stay = 0.1, .home = 0.1, .reach = Bird.Plan.far(0.5), .growth = 3.99, .phrase = 8, .repeat = 1, .seed = 5 };
    var b = Bird{};
    var first: [8]Bird = undefined;
    for (0..80) |n| {
        b.go(&plan, n, n > 0, 0);
        if (n < 8) first[n] = b else try equal(first[n % 8], b);
    }
    plan.repeat = 0.4;
    for ([_]u32{ 8, 0 }) |phrase| {
        plan.phrase = phrase;
        b = .{};
        for (0..3000) |n| {
            b.go(&plan, n, n > 0, 0);
            if (n % 97 != 0) continue;
            var jumped = Bird{ .note = 9, .crowd = 0.3 };
            jumped.go(&plan, n, false, 0);
            try equal(b, jumped);
        }
    }
    // The same with the whole module, which looks up its notes and rests.
    var heard: [2][3]f32 = undefined;
    for (&heard, [_]f64{ 0, 960 * 5.5 }) |*h, start| {
        const s = try Song.init(.melody_walker, &.{ .{ "REST", 0 }, .{ "RULE", 1 }, .{ "SCALE", 2 } });
        defer s.deinit();
        s.play(start, 960 * 9.1);
        for (h, 0..) |*v, k| v.* = s.at(k, 0);
        const half = h[0] * 12;
        try near(@round(half), half, 0.001);
    }
    try equal(heard[0], heard[1]);
}
test "the legs of Quad Phase LFO stand a quarter apart, go slower or go faster, in time with a song" {
    const s = try Song.init(.quad_phase_lfo, &.{.{ "SYNC", 5 }});
    defer s.deinit();
    // One bar for a round, so after a beat it is a quarter of the way.
    s.play(960 * 8, 960 * 9);
    const place = @as(f32, sig.block) * 0.04 / 3840;
    for (0..4) |k| try near(@sin(std.math.tau * (0.25 + 0.25 * @as(f32, @floatFromInt(k)))), s.at(k, sig.block - 1), 8 * place);
    try equal(1, s.at(4, 0));
    try expect(s.m.setNamed("LEGS", 1) and s.m.setNamed("APART", 0) and s.m.setNamed("WAVE", 2));
    s.play(960 * 8, 960 * 9);
    for (0..4) |k| {
        const at = 2.25 / @as(f32, @floatFromInt(k + 1));
        try near(2 * (at - @floor(at)) - 1, s.at(k, sig.block - 1), 4 * place);
    }
    try expect(s.m.setNamed("LEGS", 2) and s.m.setNamed("RANGE", 1));
    s.play(960 * 8, 960 * 8.5);
    for (0..4) |k| {
        const at = 0.125 * @as(f32, @floatFromInt(k + 1));
        try near(at, s.at(k, sig.block - 1), 8 * place);
    }
    // Each wave goes from end to end, and LEAN moves its top.
    for (0..Leg.waves.len) |wave| for ([_]f32{ -1, 0, 0.7 }) |lean| {
        var low: f32 = 9;
        var high: f32 = -9;
        for (0..1000) |i| {
            const y = Leg.at(@intCast(wave), lean, @as(f32, @floatFromInt(i)) / 1000);
            low = @min(low, y);
            high = @max(high, y);
        }
        try near(-1, low, 0.06);
        try near(1, high, 0.06);
    };
}
test "Twin Tied Filter filters as its panel draws it, however the two are tied" {
    const n = 9600;
    const middle = 1000;
    for (std.enums.values(Two.Tie)) |tie| for ([_]f32{ 0, 0.4, -0.4 }) |cross| for ([_]f32{ 0, -0.5, 1 }) |balance| {
        const s = Two.Setup{ .shapes = .{ 2.0 / 3.0, 0.1 }, .resos = .{ 0.3, 0.1 }, .tie = tie, .cross = cross, .balance = balance };
        for ([_]f32{ 125, 500, 1000, 2500 }) |hz| {
            var t = Two{};
            var sum = [2]f64{ 0, 0 };
            for (0..3 * n) |i| {
                const a = std.math.tau * hz * @as(f64, @floatFromInt(i % rate)) / rate;
                const y = t.tick(&s, both(@floatCast(0.005 * @sin(a))), .{ both(@log2(@as(f32, middle / 2))), both(@log2(@as(f32, middle * 2))) }, rate)[0][0];
                if (i >= 2 * n) {
                    sum[0] += y * @cos(a);
                    sum[1] += y * @sin(a);
                }
            }
            const got: f32 = @floatCast(2 * @sqrt(sum[0] * sum[0] + sum[1] * sum[1]) / n / 0.005);
            const bent = @tan(std.math.pi * hz / rate);
            const want = Two.response(&s, .{ bent / @tan(std.math.pi * @as(f32, middle / 2) / rate), bent / @tan(std.math.pi * @as(f32, middle * 2) / rate) }, hz / rate);
            errdefer std.debug.print("{t}, cross {d}, balance {d}, {d} Hz: {d}, not {d}\n", .{ tie, cross, balance, hz, got, want });
            try near(want, got, 0.02 + 0.03 * want);
        }
    };
}
test "Twin Tied Filter stays in its bounds however hard its two filters push each other" {
    var random = std.Random.DefaultPrng.init(6);
    const dice = random.random();
    for (0..60) |_| {
        var t = Two{};
        const s = Two.Setup{ .shapes = .{ dice.float(f32), dice.float(f32) }, .resos = .{ dice.float(f32), dice.float(f32) }, .tie = dice.enumValue(Two.Tie), .cross = dice.float(f32) * 2 - 1, .balance = dice.float(f32) * 2 - 1 };
        for (0..4800) |i| {
            const loud: f32 = if (i % 900 < 300) 30 else 0.5;
            const o = t.tick(&s, both((dice.float(f32) - 0.5) * loud), .{ both(20 * dice.float(f32)), both(20 * dice.float(f32)) }, rate);
            for (o) |y| for (@as([2]f32, y)) |v| try expect(@abs(v) < 120);
        }
    }
}
test "the marsh stays finite in a rack at any setting" {
    var r = Rig.init(rate);
    defer r.deinit();
    var random = std.Random.DefaultPrng.init(21);
    const dice = random.random();
    const out = try r.patch.add(.out);
    const lfo = try r.patch.add(.lfo);
    lfo.set(2, 700);
    const noise = try r.patch.add(.noise);
    var buf: [4800]Pair = undefined;
    r.engine.playing.store(true, .release);
    for (std.enums.values(Marsh.Kind)) |k| for (0..16) |_| {
        const m = try r.patch.add(std.meta.stringToEnum(Module.Kind, @tagName(k)).?);
        for (m.about.params, 0..) |p, i| m.set(i, dice.intRangeAtMost(i32, p.min, p.max));
        for (m.about.in, 0..) |j, i| if (dice.boolean()) try r.patch.connect(if (j.type == .audio) noise else lfo, 0, m, @intCast(i));
        try r.patch.connect(m, dice.uintLessThan(u8, @intCast(m.about.out.len)), out, 0);
        try r.engine.publish(&r.patch);
        r.engine.render(&buf);
        for (buf) |x| for (@as([2]f32, x)) |v| try expect(std.math.isFinite(v));
        for (m.out[0..m.about.out.len]) |*o| for (0..o.count()) |v| for (0..sig.block) |i| try expect(@abs(o.at(v, i)[0]) < 200);
        r.patch.remove(m.id);
    };
}
test "a key between two steps opens a gate at once, and a second one opens it again" {
    // So late is the key, in shares of a step.
    for ([_]Module.Kind{ .beehive, .melody_walker }, [_]u8{ 3, 1 }) |kind, reset| for ([_]f64{ 0, 0.3, 0.6, 0.9 }) |late| {
        const s = try Song.init(kind, &.{.{ "SYNC", 2 }});
        defer s.deinit();
        if (kind == .melody_walker) try expect(s.m.setNamed("REST", 0) and s.m.setNamed("PHRASE", 0));
        s.hand.in.count[reset] = 1;
        for (0..2) |again| {
            const from = 960 * 4 + 240 * (late + 4 * @as(f64, @floatFromInt(again)));
            s.hand.hold(reset, 0, 0);
            s.play(from - 5, from);
            s.hand.hold(reset, 0, 1);
            s.on(from, from + 2);
            errdefer std.debug.print("{t}, {d} late, {d}\n", .{ kind, late, again });
            try equal(0, s.at(1, 0));
            try equal(1, s.at(1, 1));
            // It is shut again after its length, or with the next cell.
            if (late < 0.5) {
                s.on(from + 2, from + 118);
                try equal(1, s.at(1, 0));
                s.on(from + 122, from + 124);
                try equal(0, s.at(1, sig.block - 1));
            }
        }
    };
}

test "long sync holds a Burst Gate burst for eight whole notes at forty BPM" {
    var b: Burst = .{};
    const plan = Burst.Plan{ .hits = 2, .gap = 48, .hurry = 0, .fade = 0 };
    _ = b.next(&plan, true, 0, 1, rate, 0);
    for (1..48 * rate) |_| _ = b.next(&plan, false, 0, 1, rate, 0);
    try equal(0, b.hit.?);
    // Rounding the last fraction of a frame can delay the hit by one sample.
    for (0..2) |_| _ = b.next(&plan, false, 0, 1, rate, 0);
    try equal(1, b.hit.?);
}
