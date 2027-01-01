//! S4 inference. No graph, allocator, I/O or host dependencies.
//! A single phase accumulator reads a signed Fourier wavetable. The neural
//! field predicts seven phase-registered spectra at the requested color.
const std = @import("std");
pub const architecture = 0x53594e04;
pub const H = 32;
pub const N = 7;
pub const I = 17;
pub const W = 48;
pub const O = H * N;
pub const count = (I + 1) * W + (W + 1) * W + (W + 1) * O;
pub const Spectrum = [H]f32;
pub const Bank = [O]f32;
pub const period = 64;

fn clip(x: f32, lo: f32, hi: f32) f32 {
    return if (std.math.isFinite(x)) std.math.clamp(x, lo, hi) else lo;
}
pub fn features(color: f32) [I]f32 {
    const x = clip(color, 0, 1);
    var out: [I]f32 = undefined;
    out[0] = 2 * x - 1;
    for (out[1..], 1..) |*v, i| v.* = @cos(std.math.pi * x * @as(f32, @floatFromInt(i)));
    return out;
}
pub const Patch = struct {
    analog: f32 = 1,
    table: f32 = 0,
    fm: f32 = 0,
    color: f32 = 0.5,
    interaction: f32 = 1,
    brightness: f32 = 1,
    resonance: f32 = 0,
    fm_ratio: u8 = 2,
    fm_index: f32 = 2,
    fm_mix: f32 = 0,
    eq: Spectrum = @splat(1),

    pub fn clean(p: Patch) Patch {
        var a = clip(p.analog, 0, 1);
        const t = clip(p.table, 0, 1);
        const f = clip(p.fm, 0, 1);
        if (a + t + f < 1e-6) a = 1;
        const sum = a + t + f;
        var eq = p.eq;
        for (&eq) |*v| v.* = clip(v.*, 0, 16);
        return .{ .eq = eq, .analog = a / sum, .table = t / sum, .fm = f / sum, .color = clip(p.color, 0, 1), .interaction = clip(p.interaction, 0, 1), .brightness = clip(p.brightness, 0, 1), .resonance = clip(p.resonance, 0, 1), .fm_ratio = std.math.clamp(p.fm_ratio, 1, 8), .fm_index = clip(p.fm_index, 0, 5), .fm_mix = clip(p.fm_mix, 0, 1) };
    }

    // Quadratic triangular Bezier patch with a cubic interior contribution.
    // At interaction=0 the patch reduces to the three linear coordinates.
    pub fn weights(raw: Patch) [N]f32 {
        const p = raw.clean();
        const a = p.analog;
        const t = p.table;
        const f = p.fm;
        const k = p.interaction;
        const mid = 0.75 * 27 * a * t * f;
        const q = k * (1 - mid);
        return .{ (1 - k) * a + q * a * a, (1 - k) * t + q * t * t, (1 - k) * f + q * f * f, 2 * q * a * t, 2 * q * a * f, 2 * q * t * f, k * mid };
    }
};

pub const Model = struct {
    data: [count]f32,
    pub fn decode(values: []const f32) !Model {
        if (values.len != count) return error.Architecture;
        for (values) |v| if (!std.math.isFinite(v) or @abs(v) > 64) return error.WeightRange;
        return .{ .data = values[0..count].* };
    }
    fn layer(comptime rows: usize, comptime cols: usize, x: [rows]f32, params: []const f32) [cols]f32 {
        var y = params[rows * cols ..][0..cols].*;
        for (x, 0..) |v, i| {
            for (&y, params[i * cols ..][0..cols]) |*o, w| o.* += v * w;
        }
        if (cols == W) for (&y) |*v| {
            v.* = std.math.tanh(v.*);
        };
        return y;
    }
    pub fn eval(m: *const Model, color: f32) Bank {
        const a = layer(I, W, features(color), &m.data);
        const b = layer(W, W, a, m.data[(I + 1) * W ..]);
        return layer(W, O, b, m.data[(I + W + 2) * W ..]);
    }
};

pub fn mix(bank: *const Bank, p: Patch) Spectrum {
    var out: Spectrum = @splat(0);
    for (p.weights(), 0..) |weight, i| {
        for (&out, bank[i * H ..][0..H]) |*v, k| v.* += weight * k;
    }
    return out;
}

/// Signed sidebands of sin(theta + index*sin(ratio*theta)). Sum the
/// integer-order Bessel series in f64. Negative frequencies fold with a
/// sign change, and only harmonics within the oscillator bank survive.
pub fn operator(ratio: u8, index: f32) Spectrum {
    var out: Spectrum = @splat(0);
    const r: usize = std.math.clamp(ratio, 1, 8);
    for (bessel(index), 0..) |j, n| {
        const offset = n * r;
        if (offset < H) out[offset] += j;
        if (offset > 1 and offset <= H + 1) out[offset - 2] += if (n % 2 == 1) j else -j;
    }
    return out;
}

pub fn bessel(index: f32) [21]f32 {
    var coeff: [21]f32 = undefined;
    const z: f64 = clip(index, 0, 5) * 0.5;
    var leading: f64 = 1;
    for (0..21) |n| {
        var term = leading;
        var j = term;
        for (1..22) |k| {
            term *= -z * z / @as(f64, @floatFromInt(k * (k + n)));
            j += term;
            if (@abs(term) < 1e-14) break;
        }
        coeff[n] = @floatCast(j);
        leading *= z / @as(f64, @floatFromInt(n + 1));
    }
    return coeff;
}

/// Guard the top 10% of Nyquist. The L1 ceiling also bounds every convex
/// interpolation of successive spectra. Do not boost missing high partials.
pub fn prepare(bank: *const Bank, p: Patch, hz: f32, rate: f32) Spectrum {
    var out = mix(bank, p);
    if (p.fm_mix > 0) {
        const op = operator(p.fm_ratio, p.fm_index);
        for (&out, op) |*x, y| x.* += p.fm_mix * (y - x.*);
    }
    var power: f32 = 0;
    var bound: f32 = 0;
    const cutoff = 1.5 + 32 * p.brightness * p.brightness;
    for (&out, 1..) |*v, h| {
        const k: f32 = @floatFromInt(h);
        const guard = std.math.clamp((0.5 * rate - hz * k) / (0.05 * rate), 0, 1);
        const r = k / cutoff;
        const offset = (r - 1) * 6;
        const peak = 1 + 5 * p.resonance / (1 + offset * offset);
        v.* *= p.eq[h - 1] * guard * peak / (1 + r * r * r * r);
        power += v.* * v.*;
        bound += @abs(v.*);
    }
    const gain = @min(0.38 / @sqrt(@max(0.12, power)), 0.94 / @max(0.01, bound));
    for (&out) |*v| v.* *= gain;
    return out;
}

pub const Event = struct {
    at: u64,
    kind: union(enum) {
        on: struct { pitch: f32, velocity: f32 },
        off,
        patch: Patch,
        bend: f32,
        pressure: f32,
    },
};

/// Optional worker-prepared table. Share read-only across voices. These
/// samples come from the loaded network, never from the formula teacher.
pub const Cache = struct {
    const steps = 256;
    rows: [steps + 1]Bank,
    pub fn build(cache: *Cache, model: *const Model) void {
        for (&cache.rows, 0..) |*row, i| row.* = model.eval(@as(f32, @floatFromInt(i)) / steps);
    }
    pub fn eval(cache: *const Cache, color: f32) Bank {
        const t = clip(color, 0, 1) * steps;
        const i: usize = @min(steps - 1, @as(usize, @intFromFloat(t)));
        const u = t - @as(f32, @floatFromInt(i));
        var out: Bank = undefined;
        for (&out, cache.rows[i], cache.rows[i + 1]) |*v, x, y| v.* = x + u * (y - x);
        return out;
    }
};

pub const duo = @import("duo.zig");
pub const Voice = struct {
    layer: duo.State = .{},
    attacking: bool = true,
    release_from: f32 = 1,
    decay_progress: f64 = 0,
    model: *const Model,
    cache: ?*const Cache = null,
    rate: f32,
    clock: u64,
    patch: Patch = .{},
    phase: f64 = 0,
    pitch: f32 = 60,
    bend: f32 = 0,
    pressure: f32 = 0,
    velocity: f32 = 0,
    gate: bool = false,
    env: f32 = 0,
    hz: f32 = 0,
    base_hz: f32 = 0,
    fine_a: f32 = 1,
    fine_b: f32 = 1,
    drift: f32 = 1,
    bank: Bank = undefined,
    last_color: f32 = -1,
    current: Spectrum = @splat(0),
    goal: Spectrum = @splat(0),
    delta: Spectrum = @splat(0),
    remaining: usize = 0,
    dirty: bool = true,

    pub fn init(m: *const Model, rate: u32, start: u64) !Voice {
        if (rate < 32000 or rate > 192000) return error.SampleRate;
        return .{ .model = m, .rate = @floatFromInt(rate), .clock = start };
    }

    pub fn reset(v: *Voice, start: u64) void {
        v.* = .{ .model = v.model, .cache = v.cache, .rate = v.rate, .clock = start };
    }

    pub fn apply(v: *Voice, e: Event) void {
        switch (e.kind) {
            .on => |n| {
                v.pitch = clip(n.pitch, 0, 127);
                v.velocity = clip(n.velocity, 0, 1);
                v.gate = v.velocity > 0;
                v.attacking = true;
                v.decay_progress = 0;
                if (!v.gate) v.release_from = v.env;
            },
            .off => {
                v.release_from = v.env;
                v.gate = false;
                return;
            },
            .patch => |p| v.patch = p.clean(),
            .pressure => |x| v.pressure = clip(x, 0, 1),
            .bend => |x| v.bend = clip(x, -24, 24),
        }
        v.dirty = true;
    }
    fn update(v: *Voice) void {
        var p = v.patch;
        p.color = @min(1, p.color + 0.35 * v.pressure);
        if (p.color != v.last_color) {
            v.bank = if (v.cache) |cache| cache.eval(p.color) else v.model.eval(p.color);
            v.last_color = p.color;
        }
        v.base_hz = 440 * std.math.pow(f32, 2, (@min(127, v.pitch + v.bend) - 69) / 12);
        v.hz = v.base_hz * v.fine_a;
        v.goal = prepare(&v.bank, p, v.hz, v.rate);
        for (&v.current, &v.delta, &v.goal, 1..) |*x, *d, *g, i| {
            // A note jump must never carry an old ultrasonic partial forward.
            if (@as(f32, @floatFromInt(i)) * v.hz >= 0.5 * v.rate) x.* = 0;
            g.* *= v.velocity;
            d.* = (g.* - x.*) / period;
        }
        v.layer.update(v);
        v.remaining = period;
        v.dirty = false;
    }

    pub fn sample(v: *Voice) f32 {
        if (!v.gate and v.env == 0) return 0;
        if (v.dirty) v.update();
        if (v.remaining != 0) {
            v.remaining -= 1;
            if (v.remaining == 0) v.current = v.goal else {
                for (&v.current, v.delta) |*x, d| x.* += d;
            }
        }
        const p = v.layer.patch;
        if (!v.gate) v.env = @max(0, v.env - v.release_from / (p.release * v.rate)) else if (v.attacking) {
            v.env = @min(1, v.env + 1 / (p.attack * v.rate));
            if (v.env >= 1) v.attacking = false;
        } else {
            v.decay_progress = @min(1, v.decay_progress + 1 / @as(f64, p.decay * v.rate));
            const amp = 1 + (p.sustain - 1) * @as(f32, @floatCast(v.decay_progress));
            v.env += std.math.clamp(amp - v.env, -0.025, 0.025);
        }
        if (!v.gate and v.env == 0) {
            v.layer = .{ .patch = p };
            v.current = @splat(0);
            v.phase = 0;
            v.remaining = 0;
            return 0;
        }
        v.phase += @as(f64, v.hz) * v.drift / v.rate;
        v.phase -= @floor(v.phase);
        const angle: f64 = 2 * std.math.pi * v.phase;
        const twice = 2 * @cos(angle);
        var prev: f64 = 0;
        var cur = @sin(angle);
        var sum: f64 = 0;
        for (v.current) |x| {
            sum += x * cur;
            const next = twice * cur - prev;
            prev = cur;
            cur = next;
        }
        const raw: f32 = @floatCast(sum);
        const y = if (v.layer.active) v.layer.sample(v, raw) else raw;
        if (v.remaining == 0 and p.running()) v.dirty = true;
        return y * v.env;
    }

    /// Sorted absolute timestamps. Leave future events queued across calls.
    pub fn render(v: *Voice, mono: []f32, events: *[]const Event) void {
        for (mono) |*out| {
            while (events.len > 0 and events.*[0].at <= v.clock) {
                v.apply(events.*[0]);
                events.* = events.*[1..];
            }
            out.* = v.sample();
            v.clock += 1;
        }
    }
};

test "morph is convex, keeps vertices exact and guard removes high harmonics" {
    const t = std.testing;
    var r = std.Random.DefaultPrng.init(88);
    const rng = r.random();
    for (0..512) |_| {
        const p = Patch{ .analog = rng.float(f32), .table = rng.float(f32), .fm = rng.float(f32), .interaction = rng.float(f32) };
        var sum: f32 = 0;
        for (p.weights()) |w| {
            try t.expect(w >= 0);
            sum += w;
        }
        try t.expectApproxEqAbs(@as(f32, 1), sum, 1e-6);
    }
    for ([_]Patch{ .{}, .{ .analog = 0, .table = 1 }, .{ .analog = 0, .fm = 1 } }, 0..) |p, i| try t.expectEqual(@as(f32, 1), p.weights()[i]);
    const bank: Bank = @splat(1);
    const y = prepare(&bank, .{}, 3000, 48000);
    try t.expect(y[6] > 0);
    for (y[7..]) |v| try t.expectEqual(@as(f32, 0), v);
}

test "rapid morph events preserve phase and finish the final ramp without overshoot" {
    const t = std.testing;
    var model = Model{ .data = @splat(0) };
    for (0..N) |i| model.data[count - O + i * H + i] = 1;
    var v = try Voice.init(&model, 48000, 0);
    var control = v;
    const on = Event{ .at = 0, .kind = .{ .on = .{ .pitch = 57, .velocity = 1 } } };
    v.apply(on);
    control.apply(on);
    var none: []const Event = &.{};
    var x: [period]f32 = undefined;
    var y: [period]f32 = undefined;
    for (0..100) |i| {
        const p = Patch{ .analog = 0, .table = if (i % 2 == 0) 1 else 0, .fm = if (i % 2 == 1) 1 else 0 };
        v.apply(.{ .at = v.clock, .kind = .{ .patch = p } });
        const length = 1 + i % 47;
        v.render(x[0..length], &none);
        control.render(y[0..length], &none);
        try t.expectEqual(control.phase, v.phase);
        for (x[0..length]) |sample_value| try t.expect(@abs(sample_value) < 0.95);
    }
    v.render(&x, &none);
    try t.expectEqualSlices(f32, &v.goal, &v.current);
    try t.expect(v.current[2] > 0);
}

test "signed FM sidebands agree with direct phase modulation below the harmonic limit" {
    for ([_]u8{ 1, 2, 3, 5, 8 }) |r| for ([_]f32{ 0, 0.7, 2.5, 5 }) |index| {
        const op = operator(r, index);
        for (1..H + 1) |h| {
            var coefficient: f64 = 0;
            for (0..512) |j| {
                const theta = 2 * std.math.pi * @as(f64, @floatFromInt(j)) / 512;
                const y = @sin(theta + index * @sin(@as(f64, @floatFromInt(r)) * theta));
                coefficient += y * @sin(@as(f64, @floatFromInt(h)) * theta) / 256;
            }
            try std.testing.expectApproxEqAbs(coefficient, @as(f64, op[h - 1]), 1e-6);
        }
    };
}
