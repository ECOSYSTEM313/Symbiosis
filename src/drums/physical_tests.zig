const std = @import("std");
const drums = @import("root.zig");
const rate = 48000;
var held: [2 * rate][2]f64 = undefined;
fn at(x: []const [2]f64, hz: f64) f64 {
    var re: f64 = 0;
    var im: f64 = 0;
    var all: f64 = 0;
    for (x, 0..) |v, i| {
        const window = 0.5 - 0.5 * @cos(std.math.tau * @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(x.len)));
        const turn = std.math.tau * hz * @as(f64, @floatFromInt(i)) / rate;
        re += window * v[0] * @cos(turn);
        im += window * v[0] * @sin(turn);
        all += window;
    }
    return 2 * std.math.hypot(re, im) / all;
}
fn peak(x: []const [2]f64) f64 {
    var t: f64 = 0;
    for (x) |v| t = @max(t, @max(@abs(v[0]), @abs(v[1])));
    return t;
}
fn rms(x: []const [2]f64) f64 {
    var t: f64 = 0;
    for (x) |v| t += v[0] * v[0];
    return @sqrt(t / @as(f64, @floatFromInt(x.len)));
}
/// How bright it is: the middle of its tones, from how steep it is.
fn middle(x: []const [2]f64) f64 {
    var steep: f64 = 0;
    var all: f64 = 0;
    for (x[0 .. x.len - 1], x[1..]) |a, b| {
        steep += (b[0] - a[0]) * (b[0] - a[0]);
        all += b[0] * b[0];
    }
    return std.math.asin(@min(1, @sqrt(steep / @max(all, 1e-30)) / 2)) * rate / std.math.pi;
}
fn play(comptime T: type, p: T.Parameters, velocity: f64) void {
    var s = T{};
    s.prepare(rate);
    s.setParameters(p);
    s.trigger(velocity);
    for (&held) |*x| x.* = s.next();
}
const Bullfrog = drums.Bullfrog;
const Comet = drums.Comet;
const PineCone = drums.PineCone;
const expect = std.testing.expect;

test "a skin has the tones of a round skin, and in a kettle those of a clear pitch" {
    const plain = Bullfrog.Parameters{ .pitch = 200, .place = 0.6, .bend = 0, .ring = 2, .damp = 0.1, .shell = 0, .hard = 0.7 };
    play(Bullfrog, plain, 0.7);
    for ([_]f64{ 1, 1.593, 2.136, 2.653 }) |x| {
        errdefer std.debug.print("skin {d}: {d} beside {d}\n", .{ x, at(held[4800..52800], 200 * x), at(held[4800..52800], 200 * x * 1.04) });
        try expect(at(held[4800..52800], 200 * x) > 8 * at(held[4800..52800], 200 * x * 1.04));
    }
    var kettle = plain;
    kettle.kettle = 1;
    play(Bullfrog, kettle, 0.7);
    for ([_]f64{ 1, 1.485, 1.97, 2.455 }) |x| {
        errdefer std.debug.print("kettle {d}\n", .{x});
        try expect(at(held[4800..52800], 200 * x) > 8 * at(held[4800..52800], 200 * x * 1.04));
    }
}
test "in the middle of a skin only the tones sound that move it" {
    var p = Bullfrog.Parameters{ .pitch = 200, .place = 0, .bend = 0, .ring = 2, .damp = 0.1, .shell = 0, .hard = 0.7 };
    play(Bullfrog, p, 0.7);
    const middle_hit = at(held[4800..52800], 200 * 1.5934);
    p.place = 0.6;
    play(Bullfrog, p, 0.7);
    try expect(at(held[4800..52800], 200 * 1.5934) > 100 * middle_hit);
    // The function of Bessel, where tables have it.
    try std.testing.expectApproxEqAbs(0.7651977, Bullfrog.bessel(0, 1), 1e-5);
    try std.testing.expectApproxEqAbs(0.3528340, Bullfrog.bessel(2, 2), 1e-5);
    try std.testing.expectApproxEqAbs(0, Bullfrog.bessel(8, 12.2251), 1e-4);
}
test "a hard hit begins higher than a soft one, and falls to the same pitch" {
    const p = Bullfrog.Parameters{ .pitch = 150, .place = 0, .bend = 1, .ring = 1.5, .damp = 1, .shell = 0, .hard = 0.2 };
    const higher = struct {
        fn f(x: []const [2]f64) f64 {
            var best: f64 = 0;
            var where: f64 = 0;
            for (0..60) |i| {
                const hz = 140 * @exp2(@as(f64, @floatFromInt(i)) / 60);
                const l = at(x, hz);
                if (l > best) {
                    best = l;
                    where = hz;
                }
            }
            return where;
        }
    }.f;
    play(Bullfrog, p, 1);
    const early = higher(held[480..4800]);
    const late = higher(held[62400..81600]);
    play(Bullfrog, p, 0.1);
    const soft = higher(held[480..4800]);
    errdefer std.debug.print("{d} then {d}, soft {d}\n", .{ early, late, soft });
    try expect(early > 1.1 * soft and soft < 156);
    try std.testing.expectApproxEqRel(150, late, 0.015);
}
test "wires rattle as long as the skin throws them, and tight ones less long" {
    var p = Bullfrog.Parameters{ .pitch = 180, .ring = 0.3, .wires = 1, .shell = 0, .tight = 0.1 };
    play(Bullfrog, p, 1);
    const loose = rms(held[7200..12000]);
    try expect(middle(held[7200..9600]) > 2500);
    p.tight = 0.9;
    play(Bullfrog, p, 1);
    const tight = rms(held[7200..12000]);
    p.wires = 0;
    play(Bullfrog, p, 1);
    errdefer std.debug.print("{d} {d} {d}\n", .{ loose, tight, rms(held[7200..12000]) });
    try expect(loose > 3 * tight and middle(held[7200..9600]) < 1000);
}
test "metal passes its tones on to higher ones, more the harder it is hit, and never gets more than it was given" {
    for (std.enums.values(Comet.Metal)) |metal| for ([_]f64{ 0, 0.5, 1 }) |wash| {
        errdefer std.debug.print("{t} {d}\n", .{ metal, wash });
        var s = Comet{};
        s.prepare(rate);
        s.setParameters(.{ .metal = metal, .wash = wash, .glide = 1, .damp = 0, .ring = 40 });
        s.trigger(1);
        while (!s.push.over()) _ = s.next();
        var before = s.tones.energy();
        try expect(before > 0.01);
        for (0..20000) |_| {
            _ = s.next();
            const now = s.tones.energy();
            try expect(now <= before * 1.000001);
            before = now;
        }
        try expect(before > 0);
    };
    // A soft mallet on a gong: the high tones only come after the hit.
    const p = Comet.Parameters{ .metal = .tamtam, .pitch = 80, .hard = 0.1, .wash = 0.7, .damp = 0.1, .place = 1 };
    play(Comet, p, 1);
    const first = middle(held[480..2400]);
    const then = middle(held[9600..19200]);
    play(Comet, p, 0.1);
    const soft = middle(held[9600..19200]);
    errdefer std.debug.print("{d} then {d}, soft {d}\n", .{ first, then, soft });
    try expect(then > 1.25 * first and then > 1.5 * soft);
}
test "rivets go on sizzling while a cymbal swings" {
    var p = Comet.Parameters{ .wash = 0, .damp = 0.8 };
    play(Comet, p, 0.8);
    const bare = middle(held[24000..33600]);
    p.sizzle = 1;
    play(Comet, p, 0.8);
    errdefer std.debug.print("{d} {d}\n", .{ bare, middle(held[24000..33600]) });
    try expect(middle(held[24000..33600]) > 1.5 * bare);
}
/// How many hits can be told apart.
fn hits(x: []const [2]f64, above: f64) usize {
    var n: usize = 0;
    var wait: usize = 0;
    for (x) |v| {
        if (wait > 0) wait -= 1 else if (@abs(v[0]) > above) {
            n += 1;
            wait = 300;
        }
    }
    return n;
}
test "a guiro clicks once for every ridge, and few beads fall one by one" {
    play(PineCone, .{ .thing = .guiro, .beads = 20, .move = 0.8, .back = 0, .settle = 0.02, .ring = 0, .hard = 1 }, 1);
    // The first and the last ridge are passed too slowly to be heard.
    const n = hits(&held, 0.01);
    errdefer std.debug.print("{d} ridges\n", .{n});
    try expect(n >= 15 and n <= 21);
    const p = PineCone.Parameters{ .thing = .shaker, .beads = 3, .ring = 0, .settle = 1.5, .hard = 1 };
    play(PineCone, p, 1);
    const few = hits(&held, 0.004);
    errdefer std.debug.print("{d} beads\n", .{few});
    try expect(few > 5 and few < 60);
}
test "a shaken thing settles as fast as it is told, the smaller the higher" {
    const p = PineCone.Parameters{ .thing = .maraca, .beads = 400, .settle = 0.05, .back = 0 };
    play(PineCone, p, 1);
    const short = rms(held[9600..14400]);
    const high = middle(held[960..3840]);
    var other = p;
    other.settle = 1;
    play(PineCone, other, 1);
    try expect(rms(held[9600..14400]) > 20 * short);
    other.size = 2.5;
    play(PineCone, other, 1);
    try expect(middle(held[960..3840]) < 0.6 * high);
    // The way back is a second shake.
    other = p;
    other.back = 1;
    play(PineCone, other, 1);
    try expect(rms(held[4800..7200]) > 5 * rms(held[14400..16800]));
}
test "the physical drums stay finite and end at any setting, and sound alike at any rate" {
    var random = std.Random.DefaultPrng.init(9);
    const dice = random.random();
    for ([_]drums.Kind{ .bullfrog, .comet, .pine_cone, .scorpion }) |kind| {
        for (0..40) |turn| {
            const r: f64 = ([_]f64{ 44100, 48000, 96000, 192000 })[turn % 4];
            const s = try drums.Synth.create(std.testing.allocator, kind, r);
            defer s.destroy(std.testing.allocator);
            var values: [16]i32 = undefined;
            const about = drums.controls(kind);
            for (about, values[0..about.len]) |c, *v| {
                const top: i32 = if (c.labels) |l| @intCast(l.len - 1) else c.max;
                v.* = dice.intRangeAtMost(i32, c.min * @intFromBool(c.labels == null), top);
                // Nobody wants to wait here until a gong is silent.
                if (std.mem.eql(u8, c.name, "RING MS")) v.* = @min(v.*, 300);
                if (kind == .scorpion and std.mem.eql(u8, c.name, "DECAY MS")) v.* = @min(v.*, 150);
                if (std.mem.eql(u8, c.name, "SETTLE") or std.mem.eql(u8, c.name, "MOVE MS")) v.* = @min(v.*, 200);
            }
            s.set(values[0..about.len]);
            var top: f64 = 0;
            for (0..@intFromFloat(2.5 * r)) |i| {
                if (i == 0 or i == 3000 or i == 3100) s.trigger(dice.float(f64), 36, false);
                for (s.next()) |x| {
                    try expect(std.math.isFinite(x));
                    top = @max(top, @abs(x));
                }
            }
            errdefer std.debug.print("{t} {any} at {d}: top {d}, still on {}\n", .{ kind, values[0..about.len], r, top, s.active() });
            try expect(top < 60);
            if (kind != .pine_cone or values[0] < 6) try expect(!s.active());
        }
        var peaks: [2]f64 = @splat(0);
        for (&peaks, [_]f64{ 44100, 96000 }) |*top, r| {
            const s = try drums.Synth.create(std.testing.allocator, kind, r);
            defer s.destroy(std.testing.allocator);
            for (0..20) |_| {
                s.trigger(1, 36, false);
                var one: f64 = 0;
                for (0..@intFromFloat(0.2 * r)) |_| one = @max(one, @abs(s.next()[0]));
                // The dice go on, so that this is not one throw twenty times.
                top.* += one / 20;
            }
        }
        errdefer std.debug.print("{t}: {any}\n", .{ kind, peaks });
        try expect(@abs(@log(peaks[0] / peaks[1])) < 0.3);
    }
}
test "LEVEL is for all of Scorpion, its click as well" {
    var loud: [3]f64 = undefined;
    for (&loud, [_]f64{ 0, 0.4, 0.8 }) |*l, level| {
        play(drums.Scorpion, .{ .level = level, .click = 1 }, 1);
        l.* = peak(&held);
    }
    try expect(loud[0] == 0);
    try std.testing.expectApproxEqRel(loud[2], 2 * loud[1], 0.001);
}
