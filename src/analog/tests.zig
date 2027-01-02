const std = @import("std");
const testing = std.testing;
const m = @import("math.zig");
const c = @import("circuits.zig");
const Cem3340 = @import("cem3340.zig");
const Ir3109 = @import("ir3109.zig");
const ba662 = @import("ba662.zig");
const Half = @import("decimate.zig").Half;
const Vela08 = @import("vela08.zig");
const tau = std.math.tau;
const even = Ir3109.Parts{ .share = m.all(0.0081017) };

fn near(want: f64, got: f64, off: f64) !void {
    if (!(@abs(want - got) <= off)) {
        std.debug.print("expected {d} within {d}, found {d}\n", .{ want, off, got });
        return error.TooFar;
    }
}
fn db(x: f64) f64 {
    return 20 * std.math.log10(@max(x, 1e-15));
}
/// Collects what a sound has of one frequency, under a window with side lobes below -92 dB.
const Bin = struct {
    a: f64 = 0,
    b: f64 = 0,
    weight: f64 = 0,
    fn add(k: *Bin, x: f64, hz: f64, rate: f64, i: usize, n: usize) void {
        const t: f64 = @floatFromInt(i);
        const w = tau * t / @as(f64, @floatFromInt(n));
        const window = 0.35875 - 0.48829 * @cos(w) + 0.14128 * @cos(2 * w) - 0.01168 * @cos(3 * w);
        k.a += x * window * @cos(tau * hz * t / rate);
        k.b += x * window * @sin(tau * hz * t / rate);
        k.weight += window;
    }
    /// The peak of a sine at that frequency.
    fn level(k: *const Bin) f64 {
        return 2 * @sqrt(k.a * k.a + k.b * k.b) / k.weight;
    }
};
fn strength(x: []const f64, hz: f64, rate: f64) f64 {
    var k = Bin{};
    for (x, 0..) |v, i| k.add(v, hz, rate, i, x.len);
    return k.level();
}

test "the quick tanh stays close to the exact one" {
    var x: f64 = -9;
    while (x < 9) : (x += 0.0013) {
        try near(std.math.tanh(x), m.tanh(x), if (@abs(x) < 2) 2e-8 else 1.1e-4);
        const four = m.tanh(m.V4{ x, 0, -x, 1 });
        try testing.expectEqual(m.tanh(x), four[0]);
    }
}
test "the solver for the filter does what elimination does" {
    var r = m.Random.init(3);
    for (0..2000) |_| {
        const g = m.V4{ @abs(r.bipolar()), @abs(r.bipolar()), @abs(r.bipolar()), @abs(r.bipolar()) } * m.all(2);
        const want = m.V4{ r.bipolar(), r.bipolar(), r.bipolar(), r.bipolar() };
        const k = @abs(r.bipolar()) * 6;
        // The matrix times the known answer.
        const right = m.V4{
            (1 + g[0]) * want[0] + k * g[0] * want[3],
            -g[1] * want[0] + (1 + g[1]) * want[1],
            -g[2] * want[1] + (1 + g[2]) * want[2],
            -g[3] * want[2] + (1 + g[3]) * want[3],
        };
        const got = Ir3109.solve(g, right, k);
        try near(0, @reduce(.Max, @abs(want - got)), 1e-12);
    }
}
test "the filter has the response of four poles" {
    const rate = 192000.0;
    for ([_]f64{ 200, 1000, 6000 }) |cutoff| for ([_]f64{ 0, 2, 3.6 }) |k| for ([_]f64{ 0.25, 0.9, 1, 2, 5 }) |times| {
        const hz = cutoff * times;
        var f = Ir3109{};
        const g = Ir3109.tune(cutoff, rate);
        const skip: usize = @intFromFloat(rate * 40 / cutoff);
        const n: usize = @intFromFloat(rate * 40 / hz);
        var bin = Bin{};
        for (0..skip + n) |i| {
            const x = 0.001 * @sin(tau * hz * @as(f64, @floatFromInt(i)) / rate);
            const y = f.tick(&even, x, g, Ir3109.Wire{ .gain = k });
            if (i >= skip) bin.add(y, hz, rate, i - skip, n);
        }
        // (1 + jw)^4 + k, with the bend that the rule puts on frequencies.
        const w = @tan(std.math.pi * hz / rate) / g;
        const re = 1 - 6 * w * w + w * w * w * w + k;
        const im = 4 * w - 4 * w * w * w;
        try near(db(1 / @sqrt(re * re + im * im)), db(bin.level() / 0.001), 0.02);
    };
}
test "the filter follows its equations when it is overdriven" {
    // Against a reference that takes 200 small explicit steps per sample.
    const rate = 192000.0;
    const fine = 200;
    const hz = 3000.0;
    const loop = Vela08.Loop.init(0.9);
    const a = even.share / m.all(2 * m.thermal);
    var f = Ir3109{};
    const g = Ir3109.tune(hz, rate);
    var y = m.all(0);
    var worst: f64 = 0;
    const w = g * 2 * rate;
    const law = struct {
        fn slopes(v: m.V4, x: f64, l: Vela08.Loop, s: m.V4, speed: f64) m.V4 {
            const from = m.V4{ x - l.at(v[3]).volts, v[0], v[1], v[2] };
            return m.all(speed) * m.tanh(s * (from - v)) / s;
        }
    }.slopes;
    var last: f64 = 0;
    for (0..4000) |i| {
        const t: f64 = @floatFromInt(i);
        const x = 9 * @sin(tau * 440 * t / rate) + 4 * @sin(tau * 2710 * t / rate);
        const dt = m.all(1.0 / (rate * fine));
        for (0..fine) |j| {
            // The middle of each small step on the straight line between samples.
            const u = last + (x - last) * (@as(f64, @floatFromInt(j)) + 0.5) / fine;
            const k1 = law(y, u, loop, a, w);
            const k2 = law(y + k1 * dt * m.all(0.5), u, loop, a, w);
            y += k2 * dt;
        }
        last = x;
        const got = f.tick(&even, x, g, loop);
        if (i > 0) worst = @max(worst, @abs(got - y[3]));
        try testing.expect(f.rounds < 8);
    }
    try testing.expect(worst < 0.012);
}
test "nothing makes the filter blow up" {
    var r = m.Random.init(11);
    var f = Ir3109{};
    var most: usize = 0;
    for (0..200000) |i| {
        const x = if (i / 5000 % 2 == 0) r.bipolar() * 60 else if (i / 40 % 2 == 0) @as(f64, 30) else -30;
        const g = Ir3109.tune(@exp2(9.6 + 5.3 * r.bipolar()), 192000);
        const y = f.tick(&even, x, g, Vela08.Loop.init(@abs(r.bipolar()) * 1.2));
        try testing.expect(@abs(y) < 70);
        most = @max(most, f.rounds);
    }
    try testing.expect(most < Ir3109.most);
    _ = f.tick(&even, std.math.nan(f64), 0.1, Vela08.Loop.init(1));
    for (0..100000) |_| _ = f.tick(&even, 0, 0.1, Vela08.Loop.init(0));
    try testing.expect(@abs(f.y[3]) < 1e-3);
}
test "the diodes meet Kirchhoff's law" {
    var y: f64 = -5;
    while (y < 5) : (y += 0.0137) {
        const p = Vela08.Loop.init(0.8).at(y);
        const v = p.volts * 15.0 / 68;
        const through = 2 * 2.52e-9 * std.math.sinh(v / (1.752 * m.thermal));
        // In microamperes.
        try near(0, 1e6 * ((y * 1.28 - v) / 5.6e3 - v / 15e3 - through), 0.01);
        const e = 1e-6;
        const slope = (Vela08.Loop.init(0.8).at(y + e).volts - Vela08.Loop.init(0.8).at(y - e).volts) / (2 * e);
        try near(slope, p.slope, 1e-3);
    }
    // Small sounds go around with 5.28 times the slider.
    try near(5.28 * 0.8, Vela08.Loop.init(0.8).at(0.001).volts / 0.001, 0.01);
}
test "the oscillator is in tune, and its partials are those of a sawtooth" {
    const rate = 192000.0;
    const n = 96000;
    const x = try testing.allocator.alloc(f64, n);
    defer testing.allocator.free(x);
    for ([_]f64{ 55, 1244.51, 5012.3 }) |hz| {
        var o = Cem3340{};
        var resets: f64 = 0;
        var first: f64 = 0;
        var end: f64 = 0;
        for (x, 0..) |*v, i| {
            const y = o.tick(hz / rate, 0.5);
            v.* = y.saw;
            if (y.reset) |since| {
                end = @as(f64, @floatFromInt(i)) - since;
                if (resets == 0) first = end;
                resets += 1;
            }
        }
        // A thousandth of a cent.
        try near(0, 1200 * @log2((resets - 1) * rate / (end - first) / hz), 0.001);
        var k: f64 = 1;
        while (k * hz < 20000) : (k = @ceil(k * 1.7)) {
            // The spline takes off a little at the top.
            const s = std.math.pi * k * hz / rate;
            const dull = std.math.pow(f64, @sin(s) / s, 4);
            try near(db(Cem3340.ramp / (std.math.pi * k) * dull), db(strength(x, k * hz, rate)), 0.02);
        }
        // Between the partials there is nothing.
        for ([_]f64{ 1.5, 2.5, 3.37 }) |away| if (away * hz < 20000) try testing.expect(strength(x, away * hz, rate) < 10 * 2e-5);
    }
}
test "the pulse is as wide as its reference says" {
    const rate = 192000.0;
    for ([_]f64{ 0.5, 0.25, 0.1, 0.02, 0, -0.1 }) |width| {
        var o = Cem3340{};
        var sum: f64 = 0;
        for (0..192000) |_| sum += o.tick(1000.0 / rate, width).pulse;
        try near(@max(0, width), sum / 192000, 2e-4);
    }
}
test "the divider halves and quarters" {
    var d = c.Divider{};
    var first: [16]bool = undefined;
    var second: [16]bool = undefined;
    for (&first, &second) |*a, *b| {
        d.clock();
        a.* = d.first;
        b.* = d.second;
    }
    for (0..12) |i| {
        try testing.expect(first[i] != first[i + 1]);
        try testing.expect(second[i] != second[i + 2]);
    }
}
test "the way down to the outer rate keeps what can be heard, and nothing else" {
    // Level of a tone behind both halvings, from 192 kHz to 48 kHz.
    const T = struct {
        fn run(hz: f64) !f64 {
            var a = Half(4, 0.29){};
            var b = Half(8, 0.0833){};
            var sum: f64 = 0;
            for (0..6800) |i| {
                var y: [4]f64 = undefined;
                for (&y, 0..) |*v, j| v.* = @sin(tau * hz * @as(f64, @floatFromInt(4 * i + j)) / 192000);
                const z = b.tick(a.tick(y[0], y[1]), a.tick(y[2], y[3]));
                if (i >= 2000) sum += z * z;
            }
            return @sqrt(sum / 2400);
        }
    };
    for ([_]f64{ 50, 1000, 9000, 15000, 19000 }) |hz| try near(0, db(try T.run(hz)), 0.05);
    for ([_]f64{ 28500, 40000, 60000, 76500, 90000, 95500 }) |hz| try testing.expect(db(try T.run(hz)) < -90);
}
test "the envelope takes the times of the service notes" {
    const rate = 48000.0;
    const sound = struct {
        /// Frames until the amplifier's control passes this value.
        fn until(s: *Vela08, over: bool) f64 {
            for (0..48000 * 14) |i| {
                _ = s.tick(0, 0);
                const e = s.envelope.voltage;
                if (over and e >= 1 or !over and e <= 0.12) return @as(f64, @floatFromInt(i + 1)) / rate;
            }
            return 99;
        }
    }.until;
    for ([_][3]f64{ .{ 0.0015, 0.002, 0.002 }, .{ 0.2, 0.5, 0.3 }, .{ 4, 10, 10 } }) |t| {
        var s = Vela08.init(rate, 1);
        s.set(&.{ .attack = t[0], .decay = t[1], .sustain = 0, .release = t[2] });
        s.on(60, 1);
        try near(1, sound(&s, true) / t[0], 0.02);
        try near(1, sound(&s, false) / t[1], 0.02);
        s.off(60);
        s.set(&.{ .attack = 0.0015, .decay = t[1], .sustain = 1, .release = t[2] });
        s.on(60, 1);
        _ = sound(&s, true);
        s.off(60);
        try near(1, sound(&s, false) / t[2], 0.02);
    }
}
/// How much faster than `hz` a sound is, from how far its phase gets between two halves.
fn ahead(x: []const f32, hz: f64, rate: f64) f64 {
    const n = x.len / 2;
    var phase: [2]f64 = undefined;
    for (&phase, 0..) |*p, half| {
        var k = Bin{};
        for (x[half * n ..][0..n], 0..) |v, i| {
            const t = tau * hz * @as(f64, @floatFromInt(half * n + i)) / rate;
            const w = 0.5 - 0.5 * @cos(tau * @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(n)));
            k.a += v * w * @cos(t);
            k.b += v * w * @sin(t);
        }
        p.* = std.math.atan2(k.a, k.b);
    }
    const way = @mod(phase[1] - phase[0] + std.math.pi, tau) - std.math.pi;
    return way * rate / (tau * @as(f64, @floatFromInt(n)));
}
test "the instrument plays in tune at every rate" {
    const x = try testing.allocator.alloc(f32, 48000);
    defer testing.allocator.free(x);
    for ([_]f64{ 44100, 48000, 96000 }) |rate| for ([_]u7{ 33, 69, 93 }) |key| {
        var s = Vela08.init(rate, 5);
        s.set(&.{ .cutoff = 900, .sustain = 1, .keys = 0 });
        s.on(key, 1);
        for (0..9000) |_| _ = s.tick(0, 0);
        for (x) |*v| v.* = s.tick(0, 0);
        const want = 440 * @exp2((@as(f64, @floatFromInt(key)) - 69) / 12);
        try near(0, 1200 * @log2(1 + ahead(x, want, rate) / want), 0.02);
    };
}
test "the resonance whistles from three quarters of the slider on" {
    const T = struct {
        /// Level and pitch of the filter alone.
        fn run(resonance: f64, cutoff: f64) !struct { peak: f64, hz: f64 } {
            var s = Vela08.init(48000, 1);
            s.set(&.{ .saw = 0, .cutoff = cutoff, .resonance = resonance, .sustain = 1 });
            s.on(60, 1);
            // Something has to start it, as noise does in the real one.
            s.filter.y[0] = 0.01;
            for (0..96000) |_| _ = s.tick(0, 0);
            const x = try testing.allocator.alloc(f32, 24000);
            defer testing.allocator.free(x);
            var peak: f64 = 0;
            for (x) |*v| {
                v.* = s.tick(0, 0);
                peak = @max(peak, @abs(v.*));
            }
            var ups: f64 = 0;
            for (x[0 .. x.len - 1], x[1..]) |a, b| ups += if (a < 0 and b >= 0) 1 else 0;
            return .{ .peak = peak, .hz = ups * 2 };
        }
    };
    try testing.expect((try T.run(0.70, 1000)).peak < 1e-5);
    const some = try T.run(0.80, 1000);
    const full = try T.run(1, 1000);
    try testing.expect(some.peak > 0.01 and full.peak > some.peak and full.peak < 1);
    // The first stage lags, which pulls the pitch down by less than 2 %.
    for ([_]f64{ 200, 1000, 5000 }) |hz| try near(1, (try T.run(1, hz)).hz / hz, 0.03);
}
test "the switch decides which key sounds and what starts the envelope" {
    var s = Vela08.init(48000, 1);
    var p = Vela08.Params{ .decay = 0.05, .sustain = 0.2, .release = 0.05 };
    s.set(&p);
    s.on(60, 1);
    s.on(64, 1);
    s.on(55, 1);
    try testing.expectEqual((55.0 - 36.0) / 12.0, s.target);
    s.off(55);
    try testing.expectEqual((64.0 - 36.0) / 12.0, s.target);
    for (0..24000) |_| _ = s.tick(0, 0);
    try near(0.2, s.envelope.voltage, 0.01);
    // Each key starts it over, from where it is.
    s.on(67, 1);
    try testing.expect(s.envelope.attacking);
    s.clear();
    for (0..48000) |_| _ = s.tick(0, 0);
    p.trigger = .gate;
    s.set(&p);
    s.on(60, 1);
    for (0..24000) |_| _ = s.tick(0, 0);
    s.on(64, 1);
    try testing.expectEqual((60.0 - 36.0) / 12.0, s.target);
    try testing.expect(!s.envelope.attacking);
    s.on(52, 1);
    try testing.expectEqual((52.0 - 36.0) / 12.0, s.target);
    s.clear();
    for (0..48000) |_| _ = s.tick(0, 0);
    // The LFO opens and shuts it as long as a key is down.
    p.trigger = .lfo;
    p.rate = 4;
    p.sustain = 1;
    s.set(&p);
    s.on(60, 1);
    var starts: usize = 0;
    var before = false;
    for (0..48000) |_| {
        _ = s.tick(0, 0);
        if (s.envelope.open and !before) starts += 1;
        before = s.envelope.open;
    }
    try testing.expectEqual(4, starts);
}
test "the portamento glides always, only from held keys, or never" {
    for ([_]Vela08.Slide{ .off, .auto, .on }) |slide| for ([_]bool{ false, true }) |legato| {
        var s = Vela08.init(48000, 1);
        s.set(&.{ .slide = slide, .glide = 0.3 });
        s.on(48, 1);
        for (0..48000) |_| _ = s.tick(0, 0);
        if (!legato) s.off(48);
        for (0..100) |_| _ = s.tick(0, 0);
        s.on(60, 1);
        _ = s.tick(0, 0);
        const slid = s.volts < 1.5;
        try testing.expectEqual(slide == .on or slide == .auto and legato, slid);
        for (0..48000) |_| _ = s.tick(0, 0);
        try near(2, s.volts, 0.001);
    };
}
test "every setting keeps the level in bounds, and a released key falls silent" {
    var r = m.Random.init(77);
    for (0..60) |round| {
        const f = struct {
            fn any(q: *m.Random) f64 {
                // The ends of a slider come up often.
                return std.math.clamp(q.bipolar() * 0.8 + 0.5, 0, 1);
            }
        }.any;
        var s = Vela08.init(48000, @intCast(round));
        s.set(&.{
            .rate = 0.1 * @exp2(f(&r) * 8.2),
            .shape = @fromBackingInt(@intCast(r.next() % 4)),
            .vibrato = f(&r),
            .range = @intCast(r.next() % 4),
            .width = f(&r),
            .width_from = @fromBackingInt(@intCast(r.next() % 3)),
            .pulse = f(&r),
            .saw = f(&r),
            .sub = f(&r),
            .sub_shape = @fromBackingInt(@intCast(r.next() % 3)),
            .noise = f(&r),
            .cutoff = 10 * @exp2(f(&r) * 11),
            .resonance = f(&r),
            .envelope = f(&r),
            .wobble = f(&r),
            .keys = f(&r),
            .gated = r.next() % 2 == 0,
            .trigger = @fromBackingInt(@intCast(r.next() % 3)),
            .sustain = f(&r),
            .release = 0.1,
            .age = f(&r),
        });
        var peak: f64 = 0;
        for ([_]u7{ 24, 60, 100 }) |key| {
            s.on(key, 1);
            for (0..6000) |_| {
                const x = s.tick(0, 0);
                try testing.expect(std.math.isFinite(x));
                peak = @max(peak, @abs(x));
            }
        }
        try testing.expect(peak < 2.5);
        s.clear();
        for (0..48000) |_| _ = s.tick(0, 0);
        for (0..1000) |_| try testing.expect(@abs(s.tick(0, 0)) < 2e-4);
    }
}
test "the amplifier bends the sound as a differential pair does" {
    // 26 mV on a pair is one thermal voltage: tanh(1/2) of the full current.
    const share = 0.01;
    const a = share / (2 * m.thermal);
    try near(std.math.tanh(@as(f64, 0.5)) / a, ba662.tick(m.thermal / share, share, 1), 1e-9);
    try testing.expectEqual(0, ba662.tick(3, share, 0));
}
