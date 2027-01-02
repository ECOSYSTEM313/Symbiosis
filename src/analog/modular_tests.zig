const std = @import("std");
const testing = std.testing;
const m = @import("math.zig");
const w = @import("wide.zig");
const c = @import("circuits.zig");
const vcf = @import("vcf.zig");
const small = @import("small.zig");
const Vco = @import("vco.zig");
const bench = @import("bench.zig");
const V = w.V;
const all = w.all;
const tau = std.math.tau;
const near = bench.near;
const db = bench.db;
const strength = bench.strength;
const size = bench.size;
const Spectrum = bench.Spectrum;
const Complex = bench.Complex;
const gain = bench.gain;
const roots = bench.roots;
const poly = bench.poly;
const inner = bench.inner;
const response = bench.response;
const bent = bench.bent;
const tones = bench.tones;

test "the numbers for eight voices are close to the exact ones" {
    var x: f32 = -20;
    while (x < 20) : (x += 0.0137) {
        const v = [w.lanes]f32{ x, -x, x * 0.5, 0.1, 0, x + 1, x * 2, 1 };
        const e: [w.lanes]f32 = w.exp2(v);
        const t: [w.lanes]f32 = w.tanh(v);
        for (0..w.lanes) |i| {
            try near(1, e[i] / @exp2(@as(f64, v[i])), 4e-7);
            try near(std.math.tanh(@as(f64, v[i])), t[i], 1.2e-4);
        }
    }
    for (0..800) |i| {
        const a = @as(f64, @floatFromInt(i)) / 1000;
        try near(@tan(a), w.tan(all(@floatCast(a)))[3], 3e-7);
    }
    var r = w.Random.init(5);
    var sum = all(0);
    var square = all(0);
    var both: f64 = 0;
    for (0..100000) |_| {
        const v = r.bipolar();
        sum += v;
        square += v * v;
        both += v[0] * v[1];
    }
    for (@as([w.lanes]f32, sum), @as([w.lanes]f32, square)) |a, b| {
        try near(0, a / 100000, 0.01);
        try near(1.0 / 3.0, b / 100000, 0.01);
    }
    // No two of them make the same noise.
    try near(0, both / 100000, 0.01);
}
test "the waves have their partials and nothing else" {
    Vco.prepare();
    const rate = 48000.0;
    const x = try testing.allocator.create([4][size]f32);
    defer testing.allocator.destroy(x);
    // Whole numbers of cycles, about 440, 1320 and 3960 Hz.
    for ([_]usize{ 302, 902, 2702 }) |cycles| {
        const pitch = @as(f64, @floatFromInt(cycles)) / size;
        var o = Vco.init(1);
        for (0..200) |_| _ = o.tick(&.{}, pitch, 0.3, null, rate);
        for (0..size) |i| for (o.tick(&.{}, pitch, 0.3, null, rate), x) |v, *to| {
            to[i] = v;
        };
        for (x, std.enums.values(Vco.Wave)) |*wave, which| {
            const s = Spectrum.init(wave);
            var i: usize = 1;
            while (i * cycles < size * 18 / 48) : (i += 1) {
                const k: f64 = @floatFromInt(i);
                switch (which) {
                    .saw => try near(0, db(s.level[i * cycles] * k * std.math.pi / 2), 0.1),
                    .pulse => {
                        const want = @abs(@sin(std.math.pi * k * 0.3)) * 4 / (std.math.pi * k);
                        if (want > 1e-3) try near(0, db(s.level[i * cycles] / want), 0.1);
                    },
                    .triangle => try near(if (i % 2 == 1) 8 / (std.math.pi * std.math.pi * k * k) else 0, s.level[i * cycles], 3e-4),
                    // It is an octave below, and has the odd multiples of that.
                    .sub => try near(0, db(s.level[(2 * i - 1) * cycles / 2] * (2 * k - 1) * std.math.pi / 4), 0.1),
                }
            }
            // Whatever else there is folds back.
            try testing.expect(db(s.between(if (which == .sub) cycles / 2 else cycles)) < -80);
        }
    }
}
test "the acid voice's square is sharp on one side and slow on the other" {
    Vco.prepare();
    const rate = 48000.0;
    var o = Vco.init(3);
    var x: [2][4800]f32 = undefined;
    const s = Vco.Setup{ .model = .acid };
    for (0..400) |_| _ = o.tick(&s, 100.0 / rate, 0.5, null, rate);
    for (0..x[0].len) |i| {
        const y = o.tick(&s, 100.0 / rate, 0.5, null, rate);
        x[0][i] = y[0];
        x[1][i] = y[1];
    }
    // Over ten cycles: how fast it goes up, down, and how much of it is high.
    var up: f32 = 0;
    var down: f32 = 0;
    var high: f32 = 0;
    var mean: [2]f32 = .{ 0, 0 };
    for (x[1][0..4799], x[1][1..]) |a, b| {
        up = @max(up, b - a);
        down = @max(down, a - b);
        high += if (a > 0) 1.0 / 4799.0 else 0;
    }
    for (&mean, x) |*a, y| for (y) |v| {
        a.* += v / 4800;
    };
    try testing.expect(up > 0.8 and down < 0.25);
    try near(0.46, high, 0.01);
    try near(0, mean[0], 1e-3);
    try near(0, mean[1], 1e-3);
    // Its ramp falls, and the top of it is round.
    var falls: usize = 0;
    for (x[0][0..4799], x[0][1..]) |a, b| falls += @intFromBool(b < a);
    try testing.expect(falls > 4100);
    try testing.expect(std.mem.max(f32, &x[0]) < 0.93);
}
test "a Juno only knows whole counts" {
    Vco.prepare();
    const rate = 48000.0;
    var o = Vco.init(1);
    const s = Vco.Setup{ .model = .juno, .clock = 2e6, .age = 1 };
    var wraps: usize = 0;
    var last: f64 = 0;
    const hz = 3520.0;
    var x: [32768]f32 = undefined;
    for (0..x.len * 8) |i| {
        x[i % x.len] = o.tick(&s, hz / rate, 0.5, null, rate)[0];
        wraps += @intFromBool(o.phase < last);
        last = o.phase;
    }
    // 2 MHz over 3520 Hz is 568.18, so it counts to 568.
    try near(2e6 / 568.0, @as(f64, @floatFromInt(wraps)) * rate / @as(f64, x.len * 8), 0.2);
    try testing.expect(strength(&x, 2e6 / 568.0 / rate) > 0.6);
    try testing.expect(o.wander(&s, rate) == 0);
    // Several of them with the same key stay together for good, once they are.
    var p = Vco.init(77);
    p.phase = o.phase;
    p.running = o.running;
    p.fresh = false;
    for (0..100000) |_| {
        _ = o.tick(&s, hz / rate, 0.5, null, rate);
        _ = p.tick(&s, hz / rate, 0.5, null, rate);
    }
    try testing.expectEqual(o.phase, p.phase);
}
test "one oscillator starts another one again" {
    Vco.prepare();
    const rate = 48000.0;
    // The slave runs 2.7 times as fast, but the sound repeats with the master.
    const cycles = 226;
    const master: f64 = @as(f64, cycles) / size;
    var phase: f64 = 0;
    const x = try testing.allocator.create([4][size]f32);
    defer testing.allocator.destroy(x);
    var o = Vco.init(9);
    for (0..size + 1000) |i| {
        phase += master;
        var since: ?f64 = null;
        if (phase >= 1) {
            phase -= 1;
            since = phase / master;
        }
        const y = o.tick(&.{ .bend = 0.4 }, master * 2.7, 0.5, since, rate);
        if (i >= 1000) for (y, x) |v, *to| {
            to[i - 1000] = v;
        };
    }
    // The slave would be at 2.7 times that, and gets pulled to the third.
    try testing.expect(strength(&x[0], master * 3) > 0.2);
    for (x) |*wave| {
        const s = Spectrum.init(wave);
        try testing.expect(db(s.between(cycles / 2)) < -100);
    }
}
test "backwards the waves have the same partials" {
    Vco.prepare();
    const rate = 48000.0;
    const x = try testing.allocator.create([2][4][size]f32);
    defer testing.allocator.destroy(x);
    const cycles = 902;
    for (x, [_]f64{ 1, -1 }) |*waves, way| {
        var o = Vco.init(1);
        for (0..200) |_| _ = o.tick(&.{ .bend = 0.4 }, way * cycles / size, 0.3, null, rate);
        for (0..size) |i| for (o.tick(&.{ .bend = 0.4 }, way * cycles / size, 0.3, null, rate), waves) |v, *to| {
            to[i] = v;
        };
    }
    for (&x[0], &x[1], std.enums.values(Vco.Wave)) |*a, *b, which| {
        const step: usize = if (which == .sub) cycles / 2 else cycles;
        const levels = try testing.allocator.dupe(f64, &Spectrum.init(a).level);
        defer testing.allocator.free(levels);
        const s = Spectrum.init(b);
        var i = step;
        while (i < size * 18 / 48) : (i += step) try near(levels[i], s.level[i], 2e-4);
        try testing.expect(db(s.between(step)) < -80);
    }
}
test "linear FM goes through zero, as the Bessel functions say" {
    Vco.prepare();
    // The pitch swings by four times itself to both sides.
    const pitch = 1000;
    const by = 373;
    const deep = 4.0;
    const x = try testing.allocator.create([2][size]f32);
    defer testing.allocator.destroy(x);
    var o = Vco.init(5);
    for (0..size + 1000) |i| {
        const swing = 1 + deep * @cos(tau * @as(f64, @floatFromInt((i * by) % size)) / size);
        const y = o.tick(&.{}, pitch * swing / size, 0.5, null, 48000);
        if (i >= 1000) {
            x[0][i - 1000] = y[0];
            x[1][i - 1000] = y[2];
        }
    }
    const bessel = struct {
        fn f(n: i32, z: f64) f64 {
            var sum: f64 = 0;
            for (0..2000) |i| {
                const t = std.math.pi * (@as(f64, @floatFromInt(i)) + 0.5) / 2000;
                sum += @cos(@as(f64, @floatFromInt(n)) * t - z * @sin(t));
            }
            return sum / 2000;
        }
    }.f;
    for ([_]usize{ 0, 1 }) |wave| {
        const s = Spectrum.init(&x[wave]);
        const known = try testing.allocator.alloc(bool, size / 2);
        defer testing.allocator.free(known);
        @memset(known, false);
        for (1..40) |k| {
            const part = switch (wave) {
                0 => 2 / (std.math.pi * @as(f64, @floatFromInt(k))),
                else => if (k % 2 == 1) 8 / (std.math.pi * std.math.pi * @as(f64, @floatFromInt(k * k))) else 0,
            };
            const index = deep * pitch * @as(f64, @floatFromInt(k)) / by;
            var n: i32 = -200;
            while (n <= 200) : (n += 1) {
                const at = @abs(@as(i32, @intCast(k)) * pitch + n * by);
                if (at >= size * 17 / 48 or at == 0) continue;
                // Lines that meet are left out.
                if (known[at]) continue;
                known[at] = true;
                if (k > 3 or @abs(n) > 30) continue;
                errdefer std.debug.print("wave {d}: partial {d}, side {d}\n", .{ wave, k, n });
                try near(part * @abs(bessel(n, index)), s.level[at], 0.004);
            }
        }
    }
}
test "soft sync only catches what is nearly there, and a triangle can turn around" {
    Vco.prepare();
    const rate = 48000.0;
    const cycles = 226;
    const master: f64 = @as(f64, cycles) / size;
    const x = try testing.allocator.create([size]f32);
    defer testing.allocator.destroy(x);
    const Run = struct {
        /// How strong the sound is at a multiple of its own pitch.
        fn f(s: *const Vco.Setup, wave: Vco.Wave, times: f64, to: *[size]f32) void {
            var o = Vco.init(9);
            var phase: f64 = 0;
            for (0..size + 20000) |i| {
                phase += master;
                var since: ?f64 = null;
                if (phase >= 1) {
                    phase -= 1;
                    since = phase / master;
                }
                const y = o.tick(s, master * times, 0.5, since, rate);
                if (i >= 20000) to[i - 20000] = y[@backingInt(wave)];
            }
        }
    }.f;
    // A little flat, it is pulled up to the octave, and sounds as if it were
    // free. Much too flat, it is left alone.
    Run(&.{ .model = .ramp, .sync = .soft }, .saw, 1.96, x);
    try near(2.0 / std.math.pi, strength(x, master * 2), 0.03);
    try testing.expect(db(Spectrum.init(x).between(cycles)) < -80);
    Run(&.{ .model = .ramp, .sync = .soft }, .saw, 2.05, x);
    try testing.expect(strength(x, master * 2) < 0.3 and strength(x, master * 2.05) > 0.4);
    Run(&.{ .model = .ramp }, .saw, 2.05, x);
    try testing.expect(strength(x, master * 2) > 0.6);
    // Turned around, the triangle repeats every other time, which is a note an
    // octave below, and it never jumps.
    for ([_]f64{ 1.3, 2.7, 4.4 }) |times| {
        Run(&.{ .sync = .turn }, .triangle, times, x);
        const s = Spectrum.init(x);
        try testing.expect(db(s.between(cycles / 2)) < -100 and db(s.between(cycles)) > -10);
        var most: f32 = 0;
        for (x[0 .. size - 1], x[1..]) |a, b| most = @max(most, @abs(b - a));
        // Corners without high tones swing a little past.
        try testing.expect(most < 5.2 * master * times);
    }
}
test "a ramp that takes its time to fall back makes high notes flat" {
    Vco.prepare();
    const rate = 48000.0;
    for ([_]f64{ 100, 8000 }) |hz| {
        var o = Vco.init(2);
        var turns: f64 = 0;
        var last: f64 = o.phase;
        const start = last;
        for (0..96000) |_| {
            _ = o.tick(&.{ .model = .ramp, .fall = 1e-6 }, hz / rate, 0.5, null, rate);
            if (o.phase < last) turns += 1;
            last = o.phase;
        }
        const got = (turns + last - start) / 2;
        try near(1200 * std.math.log2(1 / (1 + hz * 1e-6)), 1200 * std.math.log2(got / hz), 0.05);
    }
}
test "a pulse can have any width, and change it" {
    Vco.prepare();
    const rate = 48000.0;
    for ([_]Vco.Setup{ .{}, .{ .bend = 0.6 }, .{ .model = .juno } }) |s| {
        var o = Vco.init(4);
        for ([_]f32{ 0.5, 0.05, 0.93, 0.25 }) |width| {
            for (0..2000) |_| _ = o.tick(&s, 150.0 / rate, width, null, rate);
            // Without its mean, the pulse is high by what the mean takes away.
            var top: f32 = -9;
            var bottom: f32 = 9;
            for (0..3200) |_| {
                const y = o.tick(&s, 150.0 / rate, width, null, rate)[1];
                top = @max(top, y);
                bottom = @min(bottom, y);
            }
            const share = o.edge;
            try near(0, @as(f64, top) * share + @as(f64, bottom) * (1 - share), 0.3);
        }
        // A width that moves all the time leaves nothing behind.
        var sum: f64 = 0;
        for (0..96000) |i| {
            const t = @as(f32, @floatFromInt(i)) / 48000;
            const y = o.tick(&s, 440.0 / rate, 0.5 + 0.45 * @sin(@as(f32, tau) * 3 * t), null, rate)[1];
            try testing.expect(@abs(y) < 2.6);
            sum += y;
        }
        try near(0, sum / 96000, 0.01);
    }
}

test "four stages and a ladder have four equal poles" {
    for ([_]f64{ 400, 5000 }) |cutoff| for ([_]f32{ 0, 3.4 }) |k| {
        for (std.enums.values(vcf.Stages.Mode)) |mode| {
            const got = try response(vcf.Stages, .{ .k = all(k), .mode = @intCast(@backingInt(mode)), .rate = inner }, cutoff, tones);
            for (tones, got) |hz, y| {
                const s = Complex.init(0, bent(hz, cutoff));
                const under = poly(s, &.{ 1, 4, 6, 4, 1 + k });
                const one = s.add(.init(1, 0));
                const over = switch (mode) {
                    .low24 => Complex.init(1, 0),
                    .low12 => one.mul(one),
                    .band => s.mul(one).mul(one).mul(.init(2, 0)),
                    .high24 => s.mul(s).mul(s).mul(s),
                };
                const want = gain(over.div(under));
                // Far down, single precision has its floor.
                if (want > 1e-3) try near(db(want), db(y), 0.05) else try testing.expect(y < 2e-3);
            }
        }
        const got = try response(vcf.Ladder, .{ .k = all(k), .rate = inner }, cutoff, tones);
        for (tones, got) |hz, y| {
            const want = 1 / gain(poly(.init(0, bent(hz, cutoff)), &.{ 1, 4, 6, 4, 1 + k }));
            if (want > 1e-3) try near(db(want), db(y), 0.05);
        }
    };
}
test "the acid voice's filter has the response that was published" {
    // timstinchcombe.co.uk, "Diode2", with all of its coupling capacitors.
    for ([_]f64{ 300, 2400 }) |cutoff| for ([_]f64{ 0, 0.8 }) |k| {
        const got = try response(vcf.Diodes, .{ .k = all(@floatCast(vcf.Diodes.top * k)), .rate = inner }, cutoff, tones);
        for (tones, got) |hz, y| {
            const s = Complex.init(0, tau * hz);
            // Its cutoff is where all four poles would be if they were equal,
            // and the knob says where it whistles, two fourths of an octave above.
            const p = Complex.init(0, bent(hz, cutoff) * @exp2(0.25));
            const core = poly(p, &.{ 1, @exp2(11.0 / 4.0), 10 * std.math.sqrt2, @exp2(13.0 / 4.0), 1 });
            const under = core.mul(roots(s, &.{ 97.5, 38.5, 4.45, 578.1, 20.0, 7.41 })).add(roots(s, &.{ 0, 0, 0, 0, 46.5, 4.40 }).mul(.init(18.7 * k, 0)));
            const over = roots(s, &.{ 0, 0, 0, 109.9, 34.0, 7.41 }).mul(.init(1.06, 0));
            const want = gain(over.div(under));
            if (want > 3e-3) try near(db(want), db(y), if (hz < 100) 0.7 else 0.25);
        }
    };
}
test "Rhea filters have the responses of their circuits" {
    vcf.Sallen.prepare();
    // Stinchcombe's study: equations 5 and 8, and section 7 for the highpass.
    for ([_]f64{ 400, 5000 }) |cutoff| for ([_]f32{ 0, 1.8 }) |k| for (std.enums.values(vcf.Sallen.Mode)) |mode| {
        const got = try response(vcf.Sallen, .{ .k = all(k), .mode = @intCast(@backingInt(mode)), .rate = inner }, cutoff, tones);
        const early = mode == .low or mode == .high;
        for (tones, got) |hz, y| {
            const s = Complex.init(0, bent(hz, cutoff));
            const under = poly(s, &.{ 1, (if (early) @as(f64, 7.0 / 3.0) else 2) - k, 1 });
            const over = if (mode == .low or mode == .late_low) Complex.init(1, 0) else s.mul(s.add(.init(if (early) 4.0 / 3.0 else 1, 0)));
            const want = gain(over.div(under));
            if (want > 1e-3) try near(db(want), db(y), 0.06);
        }
    };
}
test "without resonance nothing is lost, whatever the loudness" {
    vcf.Sallen.prepare();
    // Far below the cutoff, all of them hand on what comes in, up to where
    // Korg's diodes hold it.
    const g = w.tune(all(3000), inner);
    var x: [w.lanes]f32 = undefined;
    for (&x, 0..) |*v, i| v.* = 0.05 * @exp2(@as(f32, @floatFromInt(i)));
    inline for (.{ vcf.Stages, vcf.Ladder, vcf.Sallen, vcf.Sallen }, .{ 0, 0, 0, 2 }) |Core, mode| {
        var f = Core{};
        var y: [w.lanes]f32 = undefined;
        for (0..20000) |_| y = f.tick(x, g * all(Core.bend), &.{ .mode = mode, .rate = inner });
        // The ladder's own voltage follows the logarithm of a current that
        // comes to an end, which leaves less and less to tell loud sounds apart.
        if (Core != vcf.Sallen or mode == 2) {
            for (x, y) |a, b| if (Core != vcf.Ladder or a < 2) try near(1, b / a, 5e-3);
        } else {
            try near(1, y[0] / x[0], 0.02);
            try testing.expect(y[4] / x[4] < 0.6 and y[7] > y[6] and y[7] < 0.7);
        }
    }
}
test "resonance begins to whistle where the circuits say, at the cutoff" {
    vcf.Sallen.prepare();
    for ([_]bool{ false, true }) |whistles| {
        const by: f32 = if (whistles) 1.04 else 0.96;
        try bench.whistle(vcf.Stages, .{ .k = all(4), .rate = inner }, by, whistles, 0);
        try bench.whistle(vcf.Ladder, .{ .k = all(4), .rate = inner }, by, whistles, 0);
        // Its capacitors turn the phase, so it takes 19.7 instead of 17 here,
        // and whistles higher.
        try bench.whistle(vcf.Diodes, .{ .k = all(19.7), .rate = inner }, by, whistles, 128);
        try bench.whistle(vcf.Sallen, .{ .k = all(7.0 / 3.0), .mode = 0, .rate = inner }, by, whistles, 0);
        try bench.whistle(vcf.Sallen, .{ .k = all(2), .mode = 2, .rate = inner }, by, whistles, 0);
    }
}

/// The circuits once more, as plain equations for one voice.
const Plain = struct {
    fn stages(y: []const f64, x: f64, k: f64, out: []f64) void {
        const from = [4]f64{ x - k * 0.16 * std.math.tanh(y[3] / 0.16), y[0], y[1], y[2] };
        for (out, from, y) |*o, a, b| o.* = std.math.tanh(a - b);
    }
    fn ladder(y: []const f64, x: f64, k: f64, out: []f64) void {
        var below = std.math.tanh(x - k * y[3]);
        for (out, y) |*o, v| {
            const t = std.math.tanh(v);
            o.* = below - t;
            below = t;
        }
    }
    fn diodes(y: []const f64, x: f64, k: f64, out: []f64) void {
        const t = [5]f64{ std.math.tanh(x - k * y[3]), std.math.tanh(y[0] - y[1]), std.math.tanh(y[1] - y[2]), std.math.tanh(y[2] - y[3]), std.math.tanh(y[3]) };
        for (out, t[0..4], t[1..]) |*o, a, b| o.* = a - b;
        out[0] *= 2;
    }
    /// The voltage across the diodes and the resistor beside them.
    fn limited(x: f64, unit: f64, ground: f64, across: f64, row: f64) f64 {
        const drop = 1.752 * 0.02585 * row;
        const amps = @abs(x) * unit / ground;
        var low: f64 = 0;
        var high = amps * across;
        for (0..45) |_| {
            const v = (low + high) / 2;
            if (v / across + 2 * 2.52e-9 * std.math.sinh(@min(v / drop, 300)) > amps) high = v else low = v;
        }
        const first = 1 + 1 / ground / (1 / across + 2 * 2.52e-9 / drop);
        return std.math.sign(x) * (@abs(x) + low / unit) / first;
    }
    fn early(q: []const f64, x: f64, k: f64, out: []f64) void {
        const law = struct {
            fn f(v: f64) f64 {
                const e = @exp(v);
                const lean = 4.21 / 206.7;
                return (e - 1) / (e + lean) * (1 + lean);
            }
        }.f;
        const v = q[0] + k * limited(q[1], 0.02585, 4.7e3, 270e3, 1);
        const on = law(v - q[1]);
        out[0] = law(x - v) - on / 3;
        out[1] = on;
    }
    fn late(q: []const f64, x: f64, k: f64, out: []f64) void {
        const v = q[0] + k * limited(q[1], 2.4, 3.3e3, 10e3, 3);
        out[0] = std.math.tanh(x - v);
        out[1] = std.math.tanh(v - q[1]);
    }
};
test "loud sounds go through the filters as the equations say" {
    vcf.Sallen.prepare();
    const hz = 2000.0;
    const Way = *const fn ([]const f64, f64, f64, []f64) void;
    inline for (
        .{ vcf.Stages, vcf.Ladder, vcf.Diodes, vcf.Sallen, vcf.Sallen },
        .{ Plain.stages, Plain.ladder, Plain.diodes, Plain.early, Plain.late },
        .{ 3.8, 3.8, 14, 2.1, 1.9 },
        .{ 0, 0, 0, 0, 2 },
        // How loud, the size of the answer, and how close.
        .{ 1.5, 2.5, 2.5, 1.2, 1.5 },
    ) |Core, equations, k, mode, loud| {
        const way: Way = equations;
        const count = if (Core == vcf.Sallen) 2 else 4;
        var filter = Core{};
        const g = w.tune(all(hz), inner) * all(Core.bend);
        const speed = @tan(std.math.pi * hz / @as(f64, inner)) * Core.bend * 2 * inner;
        var y: [4]f64 = @splat(0);
        var last: f64 = 0;
        var worst: f64 = 0;
        var most: f64 = 0;
        // The capacitors around the acid voice's ladder are tested by their response.
        // Here they get out of the way.
        const direct = Core == vcf.Diodes;
        const fine = 24;
        for (0..1500) |i| {
            const t: f64 = @floatFromInt(i);
            const sound = loud * (0.7 * @sin(tau * 310 * t / inner) + 0.4 * @sin(tau * 1430 * t / inner));
            const x = if (direct) sound * 1.06 else sound;
            const dt = speed / inner / fine;
            for (0..fine) |j| {
                // Runge and Kutta's four slopes for each small step.
                const at = struct {
                    fn f(a: f64, b: f64, step: usize, part: f64) f64 {
                        return a + (b - a) * (@as(f64, @floatFromInt(step)) + part) / fine;
                    }
                }.f;
                var s: [4][4]f64 = undefined;
                var z = y;
                for (0..4) |n| {
                    way(z[0..count], at(last, x, j, ([_]f64{ 0, 0.5, 0.5, 1 })[n]), k, s[n][0..count]);
                    if (n < 3) for (z[0..count], y[0..count], s[n][0..count]) |*a, b, v| {
                        a.* = b + v * dt * ([_]f64{ 0.5, 0.5, 1 })[n];
                    };
                }
                for (y[0..count], 0..) |*a, n| a.* += dt * (s[0][n] + 2 * s[1][n] + 2 * s[2][n] + s[3][n]) / 6;
            }
            last = x;
            const want = switch (mode) {
                0 => if (count == 2) Plain.limited(y[1], 0.02585, 4.7e3, 270e3, 1) else y[3],
                else => y[1],
            };
            if (direct) {
                filter.node = .{};
                filter.couple = .{};
                filter.way = @splat(.{});
            }
            const got = filter.tick(all(@floatCast(sound)), g, &.{ .k = all(k), .mode = mode, .rate = if (direct) 1e9 else inner });
            most = @max(most, @abs(want));
            worst = @max(worst, @abs(want - got[1]));
        }
        if (worst > 0.03 * most) std.debug.print("{s} mode {d}: off by {d:.4} of {d:.3}\n", .{ @typeName(Core), mode, worst, most });
        try testing.expect(worst <= 0.03 * most);
    }
}
test "nothing makes the filters blow up" {
    vcf.Sallen.prepare();
    inline for (.{ vcf.Stages, vcf.Ladder, vcf.Diodes, vcf.Sallen, vcf.Sallen, vcf.Sallen, vcf.Sallen }, .{ 0, 0, 0, 0, 1, 2, 3 }) |Core, mode| {
        var r = w.Random.init(11);
        var bank = vcf.Bank(Core){};
        const top = if (Core == vcf.Sallen and mode >= 2) Core.late_top else Core.top;
        var hard: usize = 0;
        for (0..12000) |i| {
            const wild = i / 1000 % 3 == 0;
            const x = if (i / 1000 % 2 == 0) r.bipolar() * all(8) else @select(f32, r.bipolar() > all(0), all(6), all(-6));
            const hz = w.exp2(all(9.6) + r.bipolar() * all(if (wild) 5.3 else 0.01));
            const y = bank.tick(x, hz, &.{ .k = all(top) * (all(0.5) + all(0.5) * @abs(r.bipolar())), .mode = mode, .rate = inner }, 2);
            try testing.expect(w.largest(y) < 200);
            const rounds = if (Core == vcf.Sallen) bank.core.rounds else bank.core.s.rounds;
            hard += @intFromBool(rounds == vcf.most);
        }
        if (hard > 60) std.debug.print("{s} mode {d}: {d} of 12000 did not settle\n", .{ @typeName(Core), mode, hard });
        try testing.expect(hard <= 60);
        // A bad sample does not stay.
        _ = bank.tick(all(std.math.nan(f32)), all(1000), &.{ .k = all(1), .mode = mode, .rate = inner }, 1);
        bank = .{ .core = bank.core };
        for (0..3000) |_| _ = bank.tick(all(0), all(1000), &.{ .k = all(1), .mode = mode, .rate = inner }, 1);
        if (Core != vcf.Diodes) try testing.expect(w.largest(bank.tick(all(0), all(1000), &.{ .k = all(1), .mode = mode, .rate = inner }, 1)) < 1e-3);
    }
}
test "the envelope for eight voices does what the one for a single voice does" {
    const s = small.Envelope.setup(0.01, 0.1, 0.4, 0.2, 48000);
    var many = small.Envelope{};
    var one: [w.lanes]c.Envelope = @splat(.{});
    var r = m.Random.init(8);
    var gates: [w.lanes]bool = @splat(false);
    var top: f32 = 0;
    for (0..60000) |_| {
        for (&gates) |*g| if (r.next() % 3000 == 0) {
            g.* = !g.*;
        };
        const y: [w.lanes]f32 = many.tick(&s, gates);
        for (&one, gates, y) |*e, g, v| {
            e.gate(g);
            // Single precision may get to the top a sample sooner or later.
            try near(e.tick(&s), v, 6e-4);
            top = @max(top, v);
        }
    }
    try testing.expectEqual(1, top);
}
test "noise is held when a clock says so" {
    var n = small.Noise{ .random = .init(2) };
    var before: [w.lanes]f32 = n.tick(null, null, 0, 1).held;
    var changes: usize = 0;
    var power: [2]f64 = .{ 0, 0 };
    for (0..48000) |i| {
        const y = n.tick(null, null, 10.0 / 48000.0, 1);
        const held: [w.lanes]f32 = y.held;
        changes += @intFromBool(held[0] != before[0]);
        before = held;
        power[0] += @reduce(.Add, y.white * y.white) / 8;
        power[1] += @reduce(.Add, y.pink * y.pink) / 8;
        _ = i;
    }
    // Ten times in a second.
    try testing.expect(changes >= 9 and changes <= 11);
    try testing.expect(power[1] > power[0] * 0.1 and power[1] < power[0] * 2);
    // From outside: it takes what is there as each voice's own clock goes up.
    var clocks: [w.lanes]f32 = @splat(0);
    _ = n.tick(all(0.25), clocks, 0, 1);
    clocks[3] = 1;
    const y: [w.lanes]f32 = n.tick(all(0.75), clocks, 0, 1).held;
    try testing.expect(y[3] == 0.75 and y[2] == before[2]);
    // With a slew it takes its time.
    clocks[3] = 0;
    _ = n.tick(all(0), clocks, 0, 0.01);
    clocks[3] = 1;
    const slow: [w.lanes]f32 = n.tick(all(-1), clocks, 0, 0.01).held;
    try testing.expect(slow[3] < 0.75 and slow[3] > 0.7);
}
test "an amplifier and a ring modulator" {
    // Quiet sounds come out as they went in, loud ones are held back.
    try near(0.01, small.amplify(all(0.01), all(1), 0.5)[0], 1e-5);
    try near(0.5, small.amplify(all(1), all(0.5), 0.01)[0], 1e-3);
    try testing.expect(small.amplify(all(1), all(1), 4)[0] < 0.26);
    // Two tones come out as their sum and their difference.
    var x: [size]f32 = undefined;
    for (&x, 0..) |*v, i| {
        const t: f64 = @floatFromInt(i);
        v.* = small.ring(all(@floatCast(@sin(tau * 300 * t / size))), all(@floatCast(@sin(tau * 1100 * t / size))), 0.1, 0)[0];
    }
    const s = Spectrum.init(&x);
    try near(0.5, s.level[800], 0.01);
    try near(0.5, s.level[1400], 0.01);
    try testing.expect(s.level[300] < 1e-4 and s.level[1100] < 1e-4);
}
test "twice the rate keeps a driven filter clean" {
    vcf.Sallen.prepare();
    const x = try testing.allocator.create([size]f32);
    defer testing.allocator.destroy(x);
    const Report = struct {
        fn f(comptime Core: type, k: f32, mode: u8, loud: f32, to: *[size]f32) !f64 {
            var bank = vcf.Bank(Core){};
            for (0..size + 4000) |i| {
                const t: f64 = @floatFromInt(i);
                const in = loud * @sin(tau * @mod(1502 * t / size, 1));
                const y = bank.tick(all(@floatCast(in)), all(6000), &.{ .k = all(k), .mode = mode, .rate = inner }, 2);
                if (i >= 4000) to[i - 4000] = y[0];
            }
            const s = Spectrum.init(to);
            return db(s.between(1502) / s.level[1502]);
        }
    }.f;
    // A sine of 2.2 kHz, as loud as a full one at the jack or twice that.
    try testing.expect(try Report(vcf.Stages, 2, 0, 0.4, x) < -80);
    try testing.expect(try Report(vcf.Ladder, 2, 0, 0.6, x) < -80);
    try testing.expect(try Report(vcf.Diodes, 8, 0, 0.6, x) < -80);
    try testing.expect(try Report(vcf.Sallen, 1, 0, 0.7, x) < -60);
    try testing.expect(try Report(vcf.Sallen, 1, 2, 0.4, x) < -80);
}
