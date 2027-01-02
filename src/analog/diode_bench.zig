//! Vin -- R -- out, with C and two identical opposite-facing diodes
//! from out to ground. SI units. Is is specified at the operating
//! temperature, equivalent to setting SPICE TNOM and TEMP alike.
//! The only charge storage here is the explicit external capacitor.
const std = @import("std");
const math = std.math;
const finite = math.isFinite;
const Half = @import("decimate.zig").Half;

pub const Params = struct {
    resistance: f64 = 10000,
    capacitance: f64 = 10e-9,
    saturation: f64 = 2.52e-9,
    ideality: f64 = 1.752,
    temperature_c: f64 = 27,
};

pub const Solution = struct {
    voltage: f64,
    iterations: u8 = 0,
    residual: f64 = 0, // absolute KCL imbalance in amperes

    /// Reflected voltage wave for a wave digital filter port.
    pub fn reflected(s: Solution, incident: f64) f64 {
        return s.voltage + (s.voltage - incident);
    }
};

/// Any resistive one-port can drive this nonlinear termination. The
/// transient circuit below reduces its linear network to such a port.
pub const DiodePair = struct {
    saturation: f64,
    scale: f64, // n k T / q in volts
    pub const max_iterations = 32;

    pub fn init(saturation: f64, ideality: f64, temperature_c: f64) !DiodePair {
        if (!finite(saturation) or saturation < 0 or !finite(ideality) or ideality <= 0 or
            !finite(temperature_c) or temperature_c <= -273.15) return error.InvalidValue;
        const scale = (1.380649e-23 / 1.602176634e-19) * (temperature_c + 273.15) * ideality;
        if (!finite(scale) or scale <= 0) return error.InvalidValue;
        return .{ .saturation = saturation, .scale = scale };
    }

    /// Solve v + 2 R Is sinh(v / scale) = incident. A zero-ohm source
    /// dictates voltage directly. Zero saturation disconnects the pair.
    pub fn solve(d: DiodePair, incident: f64, resistance: f64) !Solution {
        if (!finite(resistance) or resistance < 0) return error.InvalidValue;
        return d.root(incident, resistance, 0);
    }

    fn root(d: DiodePair, incident: f64, resistance: f64, previous: f64) !Solution {
        if (!finite(incident)) return error.InvalidInput;
        if (resistance == 0 or d.saturation == 0 or incident == 0) return .{ .voltage = incident };
        const w = resistance * d.saturation;
        if (!finite(w) or w == 0) return error.OutOfRange;

        // The equation is odd and strictly increasing. On the positive
        // half-line exp(x)-1 <= exp(x)-exp(-x), giving a tight upper
        // bound even for a step far beyond the clipping knee.
        const a = @abs(incident);
        var hi = a;
        if (a > 4 * d.scale) {
            const ratio = a / w;
            const bound = if (finite(ratio)) math.log1p(ratio) else @log(a) - @log(w);
            hi = @min(a, d.scale * bound);
        }
        var lo: f64 = 0;
        var v = if (@abs(previous) > 0 and @abs(previous) < hi) @abs(previous) else hi;
        for (1..max_iterations + 1) |iteration| {
            const x = v / d.scale;
            // Combine the exponent with its scale when exp(x) alone
            // would overflow. Near zero, expm1 preserves small signals.
            const e = if (x < 700) w * @exp(x) else @exp(@log(w) + x);
            const inv = w * (w / e);
            const drop = if (x < 0.01) w * math.expm1(x) * (1 + w / e) else e - inv;
            const f = (v - a) + drop;
            if (!finite(f)) return error.OutOfRange;
            if (@abs(f) <= 2e-13 * a + 1e-15 * @min(1, resistance)) {
                const residual = @abs(f) / resistance;
                if (!finite(residual)) return error.OutOfRange;
                return .{
                    .voltage = if (incident < 0) -v else v,
                    .iterations = @intCast(iteration),
                    .residual = residual,
                };
            }
            if (f > 0) hi = v else lo = v;
            const step = v - f / (1 + (e + inv) / d.scale);
            v = if (step > lo and step < hi) step else lo + 0.5 * (hi - lo);
        }
        return error.NoConvergence;
    }
};

/// Each stage has independent interpolation and decimation allpass chains.
/// Match the existing analog library's steep first and relaxed second stage.
fn Stage(comptime taps: usize, comptime width: f64) type {
    return struct {
        interpolation: Half(taps, width) = .{},
        decimation: Half(taps, width) = .{},

        fn settle(s: *@This(), input: f64, output: f64) void {
            s.interpolation = .{ .x = @splat(input), .y = @splat(input) };
            s.decimation = .{ .x = @splat(output), .y = @splat(output) };
        }
    };
}

pub const Circuit = struct {
    params: Params,
    sample_rate: f64,
    factor: u8,
    pair: DiodePair,
    port: f64,
    source_gain: f64,
    cap_gain: f64,
    history: f64 = 0,
    voltage: f64 = 0, // most recent internal sample, before decimation
    // Worst solve within the most recent successful host sample.
    last_iterations: u8 = 0,
    last_residual: f64 = 0,
    outer: Stage(8, 0.0833) = .{},
    inner: Stage(4, 0.29) = .{},

    pub fn init(params: Params, sample_rate: f64, factor: u8) !Circuit {
        if (factor != 1 and factor != 2 and factor != 4) return error.InvalidFactor;
        if (!finite(sample_rate) or sample_rate <= 0) return error.InvalidRate;
        if (!finite(params.resistance) or params.resistance < 0 or
            !finite(params.capacitance) or params.capacitance < 0) return error.InvalidValue;
        const pair = try DiodePair.init(params.saturation, params.ideality, params.temperature_c);
        const inner_rate = sample_rate * @as(f64, @floatFromInt(factor));
        if (!finite(inner_rate)) return error.InvalidRate;
        // Trapezoidal C companion conductance Gc = 2 C / dt.
        // port = 1 / (1/R + Gc). Normalize the history current to volts.
        const rg = 2 * params.capacitance * inner_rate * params.resistance;
        if (!finite(rg)) return error.OutOfRange;
        const gain = 1 / (1 + rg);
        return .{
            .params = params,
            .sample_rate = sample_rate,
            .factor = factor,
            .pair = pair,
            .port = params.resistance * gain,
            .source_gain = gain,
            .cap_gain = rg * gain,
        };
    }

    /// DC sweeps leave the capacitor and both converter stages untouched.
    pub fn operatingPoint(c: *const Circuit, input: f64) !Solution {
        return c.pair.solve(input, c.params.resistance);
    }

    pub fn dc(c: *const Circuit, input: f64) !f64 {
        return (try c.operatingPoint(input)).voltage;
    }

    pub fn reset(c: *Circuit) void {
        c.history = 0;
        c.voltage = 0;
        c.last_iterations = 0;
        c.last_residual = 0;
        c.outer = .{};
        c.inner = .{};
    }

    /// Use the DC operating point as sample zero for a biased transient.
    /// Call tick with the sample at t = 1 / sample_rate next.
    pub fn prime(c: *Circuit, input: f64) !f64 {
        const point = try c.operatingPoint(input);
        c.voltage = point.voltage;
        c.history = c.cap_gain * point.voltage;
        c.last_iterations = point.iterations;
        c.last_residual = point.residual;
        c.outer.settle(input, point.voltage);
        c.inner.settle(input, point.voltage);
        return point.voltage;
    }

    fn advance(c: *Circuit, input: f64, comptime first: bool) !f64 {
        const incident = c.source_gain * input + c.history;
        const s = try c.pair.root(incident, c.port, c.voltage);
        // h[n+1] = 2 Gc Rport v[n] - h[n]. No state changes until the
        // nonlinear solve and capacitor update have both succeeded.
        const next = 2 * c.cap_gain * s.voltage - c.history;
        if (!finite(next)) return error.OutOfRange;
        c.history = next;
        c.voltage = s.voltage;
        c.last_iterations = if (first) s.iterations else @max(c.last_iterations, s.iterations);
        c.last_residual = if (first) s.residual else @max(c.last_residual, s.residual);
        return s.voltage;
    }

    fn twice(c: *Circuit, input: f64, comptime first: bool) !f64 {
        if (c.factor == 2) return c.advance(input, first);
        const x = c.inner.interpolation.up(input);
        const a = try c.advance(x[0], first);
        const b = try c.advance(x[1], false);
        return c.inner.decimation.tick(a, b);
    }

    /// One host sample. At 2x/4x, process the input and output through
    /// half-band filters. Their frequency-dependent delay is part of the
    /// result. Use 1x for sample-aligned comparison against a transient.
    pub fn tick(c: *Circuit, input: f64) !f64 {
        if (!finite(input)) return error.InvalidInput;
        if (c.factor == 1) return c.advance(input, true);
        // Work on a fixed-size snapshot so even a later substep failure
        // cannot leave the filters out of sync with the capacitor.
        var step = c.*;
        const x = step.outer.interpolation.up(input);
        const a = try step.twice(x[0], true);
        const b = try step.twice(x[1], false);
        const y = step.outer.decimation.tick(a, b);
        if (!finite(y)) return error.OutOfRange;
        c.* = step;
        return y;
    }
};

test "diode DC solves physical KCL over polarity, temperature and drive" {
    const expect = std.testing.expect;
    for ([_]f64{ -45, 27, 95 }) |temp| {
        const c = try Circuit.init(.{ .temperature_c = temp }, 48000, 1);
        const nvt = 1.752 * 8.617333262145179e-5 * (273.15 + temp);
        var last: f64 = 0;
        for ([_]f64{ 0, 1e-9, 0.01, 0.2, 0.5, 1, 12, 50, 1e6 }) |input| {
            const point = try c.operatingPoint(input);
            const v = point.voltage;
            try expect(v >= last and v <= input);
            last = v;
            try std.testing.expectEqual(-v, try c.dc(-input));
            const current = (input - v) / 10000;
            const pair = 2.52e-9 * (@exp(v / nvt) - @exp(-v / nvt));
            try std.testing.expectApproxEqAbs(current, pair, 1e-16 + 3e-13 * input / 10000);
            try expect(point.iterations <= DiodePair.max_iterations);
            try expect(point.residual <= 1e-16 + 3e-13 * input / 10000);
        }
    }
}

test "diode zero resistance, absent capacitance and open diode limits" {
    var wire = try Circuit.init(.{ .resistance = 0 }, 48000, 1);
    var memoryless = try Circuit.init(.{ .capacitance = 0 }, 48000, 1);
    var rc = try Circuit.init(.{ .saturation = 0 }, 48000, 1);
    const alpha = 1.0 / (1.0 + 2 * 1e4 * 10e-9 * 48000);
    var prev_x: f64 = 0;
    var prev_y: f64 = 0;
    for ([_]f64{ 1, 1, 1, 0, -1, 0, 0 }) |x| {
        try std.testing.expectEqual(x, try wire.tick(x));
        try std.testing.expectApproxEqAbs(try memoryless.dc(x), try memoryless.tick(x), 1e-12);
        prev_y = alpha * (x + prev_x) + (1 - 2 * alpha) * prev_y;
        try std.testing.expectApproxEqAbs(prev_y, try rc.tick(x), 1e-14);
        prev_x = x;
    }
}

test "diode oversampling factors preserve DC and reinitialize deterministically" {
    for ([_]u8{ 1, 2, 4 }) |factor| {
        var c = try Circuit.init(.{}, 48000, factor);
        const value = try c.prime(-1.3);
        for (0..256) |_| try std.testing.expectApproxEqAbs(value, try c.tick(-1.3), 1e-12);
        c.reset();
        for (0..2048) |_| _ = try c.tick(-1.3);
        try std.testing.expectApproxEqAbs(value, try c.tick(-1.3), 1e-9);
        c.reset();
        try std.testing.expectEqual(0, try c.tick(0));
    }
}

test "diode transient residual matches independent trapezoidal current balance" {
    const p = Params{};
    const rate = 44100;
    var c = try Circuit.init(p, rate, 1);
    var prev = try c.prime(0.25);
    var current: f64 = 0;
    for (0..4096) |i| {
        const x = @sin(@as(f64, @floatFromInt(i)) * 0.279) * 8;
        const v = try c.tick(x);
        const pair = 2 * p.saturation * math.sinh(v / c.pair.scale);
        const next = (x - v) / p.resistance - pair;
        try std.testing.expectApproxEqAbs(current + next, 2 * p.capacitance * rate * (v - prev), 1e-14);
        try std.testing.expect(c.last_residual < 1e-14);
        try std.testing.expect(c.last_iterations <= DiodePair.max_iterations);
        current = next;
        prev = v;
    }
}

test "diode rejects invalid components and input without disturbing transient history" {
    const bad = math.nan(f64);
    const inf = math.inf(f64);
    for ([_]Params{
        .{ .resistance = -1 },
        .{ .resistance = inf },
        .{ .capacitance = -1e-12 },
        .{ .capacitance = bad },
        .{ .saturation = -1e-12 },
        .{ .ideality = 0 },
        .{ .temperature_c = -273.15 },
        .{ .temperature_c = bad },
    }) |p| try std.testing.expectError(error.InvalidValue, Circuit.init(p, 48000, 1));
    try std.testing.expectError(error.InvalidFactor, Circuit.init(.{}, 48000, 3));
    try std.testing.expectError(error.InvalidRate, Circuit.init(.{}, 0, 4));
    try std.testing.expectError(error.InvalidRate, Circuit.init(.{}, inf, 2));
    var c = try Circuit.init(.{}, 48000, 4);
    _ = try c.tick(2);
    var expected = c;
    try std.testing.expectError(error.InvalidInput, c.tick(bad));
    try std.testing.expectError(error.InvalidInput, c.prime(inf));
    _ = try c.dc(3);
    for (0..32) |_| try std.testing.expectEqual(try expected.tick(-0.2), try c.tick(-0.2));
}

test "diode oversampling suppresses folded third harmonic while preserving fundamental" {
    // Coherent 10 kHz into the memoryless clipper at 48 kHz. Its 30 kHz
    // third harmonic folds to 18 kHz without interpolation and decimation.
    var fundamental: [3]f64 = undefined;
    var alias: [3]f64 = undefined;
    for ([_]u8{ 1, 2, 4 }, 0..) |factor, j| {
        var c = try Circuit.init(.{ .capacitance = 0 }, 48000, factor);
        var x: f64 = 0;
        var y: f64 = 0;
        var u: f64 = 0;
        var v: f64 = 0;
        for (0..4800) |i| {
            const phase = math.tau * @as(f64, @floatFromInt(i % 24)) / 24;
            const out = try c.tick(2 * @sin(5 * phase));
            if (i < 2400) continue;
            x += out * @cos(5 * phase);
            y += out * @sin(5 * phase);
            u += out * @cos(9 * phase);
            v += out * @sin(9 * phase);
        }
        fundamental[j] = @sqrt(x * x + y * y) / 1200;
        alias[j] = @sqrt(u * u + v * v) / 1200;
    }
    errdefer std.debug.print("fundamental {any} alias {any}\n", .{ fundamental, alias });
    try std.testing.expect(alias[0] > 0.1);
    for (1..3) |j| {
        try std.testing.expectApproxEqAbs(fundamental[0], fundamental[j], 0.001);
        try std.testing.expect(alias[j] < alias[0] * 0.02);
    }
}

test "diode pair is a passive termination across a range of port impedances" {
    for ([_]f64{ 1e-15, 2.52e-9, 1e-5 }) |is| {
        const d = try DiodePair.init(is, 1.1, 20);
        for ([_]f64{ 1e-2, 2700, 1e7 }) |r| {
            for ([_]f64{ -24, -0.9, 1e-6, 0.056, 0.32, 12 }) |a| {
                const solution = try d.solve(a, r);
                const b = solution.reflected(a);
                try std.testing.expect(@abs(b) <= @abs(a));
                try std.testing.expectApproxEqAbs(solution.voltage, 0.5 * (a + b), 2e-15);
                const current = 2 * is * math.sinh(solution.voltage / d.scale);
                try std.testing.expectApproxEqAbs(current, (a - b) / (2 * r), 1e-15 + @abs(a / r) * 3e-13);
            }
        }
    }
}
