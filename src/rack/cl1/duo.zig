//! S4.3 spectral extensions. No allocation or file access.
const std = @import("std");
const m = @import("morph.zig");
const H = m.H;
const tau = 2 * std.math.pi;
const S = m.Spectrum;
const zeros: S = @splat(0);

fn limit(x: f32, lo: f32, hi: f32) f32 {
    return if (std.math.isFinite(x)) std.math.clamp(x, lo, hi) else lo;
}
fn guard(hz: f32, rate: f32) f32 {
    return std.math.clamp((0.5 * rate - @abs(hz)) / (0.05 * rate), 0, 1);
}

pub const Patch = struct {
    b: m.Patch = .{ .analog = 0, .table = 1 },
    balance: f32 = 0,
    tune: f32 = 0,
    sync: bool = false,
    orbit: f32 = 0,
    speed: f32 = 0.25,
    pulse: f32 = 0,
    width: f32 = 0.5,
    pwm: f32 = 0,
    fold: f32 = 0,
    ratio: f32 = 1.41421356,
    index: f32 = 2,
    metal: f32 = 0,
    attack: f32 = 0.004,
    decay: f32 = 0.22,
    sustain: f32 = 1,
    release: f32 = 0.18,

    pub fn clean(p: Patch) Patch {
        return .{ .b = p.b.clean(), .balance = limit(p.balance, 0, 1), .tune = limit(p.tune, -24, 24), .sync = p.sync, .orbit = limit(p.orbit, 0, 1), .speed = limit(p.speed, 0, 12), .pulse = limit(p.pulse, 0, 1), .width = limit(p.width, 0.05, 0.95), .pwm = limit(p.pwm, 0, 1), .fold = limit(p.fold, 0, 1), .ratio = limit(p.ratio, 0.125, 8), .index = limit(p.index, 0, 5), .metal = limit(p.metal, 0, 1), .attack = limit(p.attack, 0.001, 2), .decay = limit(p.decay, 0.001, 3), .sustain = limit(p.sustain, 0, 1), .release = limit(p.release, 0.005, 4) };
    }
    pub fn running(p: Patch) bool {
        return p.speed > 0 and ((p.balance > 0 and p.orbit > 0) or (p.pwm > 0 and p.pulse > 0));
    }
};

/// Project the slave's cycle reset at the master wrap onto the master's
/// integer harmonics. DC is intentionally discarded. The removable
/// singularity at f=n is exactly a unit sine.
pub fn synced(src: S, ratio: f32, sine: *S, cosine: *S) void {
    sine.* = zeros;
    cosine.* = zeros;
    for (src, 1..) |amp, k| {
        if (amp == 0) continue;
        const f = @as(f64, ratio) * @as(f64, @floatFromInt(k));
        const a = (1 - @cos(tau * f)) * f / std.math.pi;
        const b = @sin(tau * f) / std.math.pi;
        for (sine, cosine, 1..) |*s, *c, i| {
            const n: f64 = @floatFromInt(i);
            if (@abs(f - n) < 1e-8) {
                s.* += amp;
                continue;
            }
            const scale = amp / ((f - n) * (f + n));
            s.* += @floatCast(scale * b * n);
            c.* += @floatCast(scale * a);
        }
    }
}

const Frame = struct {
    bs: S = zeros,
    bc: S = zeros,
    pulse: S = zeros,
    upper: [21]f32 = @splat(0),
    lower: [21]f32 = @splat(0),
    a_gain: f32 = 1,
    fold: f32 = 0,
    fn advance(x: *Frame, y: *const Frame, n: usize) void {
        if (n == 1) {
            x.* = y.*;
            return;
        }
        const step = 1 / @as(f32, @floatFromInt(n));
        inline for (.{ "bs", "bc", "pulse", "upper", "lower" }) |field| {
            for (&@field(x, field), @field(y, field)) |*v, b| v.* += (b - v.*) * step;
        }
        x.a_gain += (y.a_gain - x.a_gain) * step;
        x.fold += (y.fold - x.fold) * step;
    }
};

pub const State = struct {
    patch: Patch = .{},
    phase: f64 = 0,
    mod: f64 = 0,
    lfo: f64 = 0,
    now: Frame = .{},
    target: Frame = .{},
    b_hz: f32 = 0,
    b_position: [3]f32 = .{ 0, 1, 0 },
    active: bool = false,
    pulse_on: bool = false,
    b_on: bool = false,
    metal_on: bool = false,
    fade: usize = 0,
    pub fn update(d: *State, v: *m.Voice) void {
        const p = d.patch;
        const on = p.balance > 0 or p.pulse > 0 or p.fold > 0 or p.metal > 0;
        if (!on and !d.active) return;
        d.active = true;
        d.pulse_on = d.pulse_on or p.pulse > 0;
        d.metal_on = d.metal_on or p.metal > 0;
        d.b_on = d.b_on or p.balance > 0;
        d.fade = m.period;
        const main = (1 - p.balance) * (1 - p.metal);
        d.target = .{ .a_gain = main * (1 - p.pulse), .fold = p.fold };
        const l = tau * d.lfo;
        if (p.pulse > 0) {
            const w = std.math.clamp(p.width + 0.43 * p.pwm * @as(f32, @floatCast(@sin(l))), 0.05, 0.95);
            for (&d.target.pulse, 1..) |*x, h| {
                const k: f32 = @floatFromInt(h);
                x.* = main * p.pulse * 0.35 * @sin(std.math.pi * k * w) / k * guard(v.hz * k, v.rate);
            }
        }
        if (p.balance > 0) {
            var b = p.b;
            const t = p.orbit;
            inline for (.{ "analog", "table", "fm" }, 0..) |name, i| {
                const w: f32 = @floatCast((1 + @cos(l + tau * @as(f64, i) / 3)) / 3);
                @field(b, name) += t * (w - @field(b, name));
            }
            d.b_position = .{ b.analog, b.table, b.fm };
            const bank = if (v.cache) |c| c.eval(b.color) else v.model.eval(b.color);
            const ratio = std.math.pow(f32, 2, p.tune / 12) * (v.fine_b / v.fine_a);
            const hz = v.hz * ratio;
            d.b_hz = if (p.sync) v.hz else hz;
            const src = m.prepare(&bank, b, hz, v.rate);
            if (p.sync) synced(src, ratio, &d.target.bs, &d.target.bc) else d.target.bs = src;
            var bound: f32 = 0;
            for (&d.target.bs, &d.target.bc, 1..) |*s, *c, h| {
                const f = d.b_hz * @as(f32, @floatFromInt(h));
                const g = if (p.sync) guard(f, v.rate) else 1;
                s.* *= g;
                c.* *= g;
                bound += @abs(s.*) + @abs(c.*);
            }
            const gain = p.balance * (1 - p.metal) / @max(1, bound);
            for (&d.target.bs, &d.target.bc) |*s, *c| {
                s.* *= gain;
                c.* *= gain;
            }
        }
        if (p.metal > 0) {
            const coeff = m.bessel(p.index);
            for (coeff, 0..) |j, n| {
                const offset = p.ratio * @as(f32, @floatFromInt(n));
                const g = 0.38 * j * p.metal;
                d.target.upper[n] = g * guard(v.hz * (1 + offset), v.rate);
                if (n > 0 and offset != 1) d.target.lower[n] = (if (n % 2 == 0) g else -g) * guard(v.hz * (1 - offset), v.rate);
            }
        }
        for (0..H) |i| {
            const k: f32 = @floatFromInt(i + 1);
            if (v.hz * k >= 0.5 * v.rate) d.now.pulse[i] = 0;
            if (d.b_hz * k >= 0.5 * v.rate) {
                d.now.bs[i] = 0;
                d.now.bc[i] = 0;
            }
        }
        for (0..21) |n| {
            const k = p.ratio * @as(f32, @floatFromInt(n));
            if (v.hz * (1 + k) >= v.rate * 0.5) d.now.upper[n] = 0;
            if (v.hz * @abs(1 - k) >= v.rate * 0.5) d.now.lower[n] = 0;
        }
    }

    pub fn sample(d: *State, v: *const m.Voice, original: f32) f32 {
        const p = d.patch;
        if (d.fade > 0) {
            d.now.advance(&d.target, d.fade);
            d.fade -= 1;
            if (d.fade == 0) {
                d.pulse_on = p.pulse > 0;
                d.metal_on = p.metal > 0;
                d.b_on = p.balance > 0;
            }
            if (d.fade == 0 and p.balance == 0 and p.metal == 0 and p.pulse == 0 and p.fold == 0) d.active = false;
        }
        d.lfo += @as(f64, p.speed) / v.rate;
        d.lfo -= @floor(d.lfo);
        d.phase += @as(f64, d.b_hz) / v.rate;
        d.phase -= @floor(d.phase);
        d.mod += @as(f64, v.hz) * p.ratio / v.rate;
        d.mod -= @floor(d.mod);
        var y = original * d.now.a_gain;
        const a = tau * v.phase;
        if (d.pulse_on) y += v.velocity * series(&zeros, &d.now.pulse, a);
        if (d.b_on) y += v.velocity * series(&d.now.bs, &d.now.bc, if (p.sync) a else tau * d.phase);
        if (d.metal_on) {
            const sa = @sin(a);
            const ca = @cos(a);
            const sm = @sin(tau * d.mod);
            const cm = @cos(tau * d.mod);
            var c: f64 = 1;
            var s: f64 = 0;
            var z: f64 = 0;
            for (d.now.upper, d.now.lower) |hi, lo| {
                z += sa * c * (hi + lo) + ca * s * (hi - lo);
                const next = c * cm - s * sm;
                s = s * cm + c * sm;
                c = next;
            }
            y += v.velocity * @as(f32, @floatCast(z));
        }
        // Fold only a low-passed copy of A. Its cubic terms can reach at
        // most three times the highest retained harmonic.
        if (d.now.fold > 0) {
            const count: usize = @intFromFloat(@min(@as(f32, H), 0.15 * v.rate / v.hz));
            const low = series(v.current[0..count], zeros[0..count], a);
            const folded = low * (2.4 - 3.2 * low * low);
            y += d.now.fold * d.now.a_gain * (folded - original);
        }
        return y;
    }
};
fn series(sines: []const f32, cosines: []const f32, angle: f64) f32 {
    const sn = @sin(angle);
    const cs = @cos(angle);
    var s = sn;
    var c = cs;
    var y: f64 = 0;
    for (sines, cosines) |x, z| {
        y += x * s + z * c;
        const next = s * cs + c * sn;
        c = c * cs - s * sn;
        s = next;
    }
    return @floatCast(y);
}

const T = std.testing;
test "sync projection agrees with numerical integration of reset cycles" {
    var src: S = zeros;
    src[0] = 0.7;
    src[2] = 0.2;
    for ([_]f32{ 0.5, 1, 1.713, 2, 3.2 }) |ratio| {
        var sine: S = undefined;
        var cosine: S = undefined;
        synced(src, ratio, &sine, &cosine);
        var ref_s: [H]f64 = @splat(0);
        var ref_c: [H]f64 = @splat(0);
        const n = 8192;
        for (0..n) |j| {
            const theta = tau * (@as(f64, @floatFromInt(j)) + 0.5) / n;
            const y = 2 * (0.7 * @sin(theta * ratio) + 0.2 * @sin(3 * theta * ratio)) / n;
            for (&ref_s, &ref_c, 1..) |*s, *c, h| {
                const angle = theta * @as(f64, @floatFromInt(h));
                s.* += y * @sin(angle);
                c.* += y * @cos(angle);
            }
        }
        for (ref_s, ref_c, sine, cosine) |a, b, x, y| {
            try T.expectApproxEqAbs(a, @as(f64, x), 2e-6);
            try T.expectApproxEqAbs(b, @as(f64, y), 2e-6);
        }
    }
}
test "fractional sidebands match direct FM at low pitch and suppress high images" {
    const model = m.Model{ .data = @splat(0) };
    var v = try m.Voice.init(&model, 48000, 0);
    v.layer.patch = .{ .metal = 1, .ratio = 1.414, .index = 4.5 };
    v.apply(.{ .at = 0, .kind = .{ .on = .{ .pitch = 45, .velocity = 1 } } });
    var block: [2400]f32 = undefined;
    var none: []const m.Event = &.{};
    v.render(&block, &none);
    for (block[256..], 257..) |sample, i| {
        const a = tau * 110 * @as(f64, @floatFromInt(i)) / 48000;
        const y = 0.38 * @sin(a + 4.5 * @sin(a * v.layer.patch.ratio));
        try T.expectApproxEqAbs(y, @as(f64, sample), 1e-5);
    }
    v.apply(.{ .at = 2400, .kind = .{ .on = .{ .pitch = 117, .velocity = 1 } } });
    v.render(&block, &none);
    for (v.layer.now.upper, v.layer.now.lower, 0..) |a, b, i| {
        const k = v.layer.patch.ratio * @as(f32, @floatFromInt(i));
        if (v.hz * (1 + k) >= 24000) try T.expectEqual(@as(f32, 0), a);
        if (v.hz * @abs(1 - k) >= 24000) try T.expectEqual(@as(f32, 0), b);
    }
}
test "PWM, folding and moving B remain audible through sustain and release to silence" {
    var model = m.Model{ .data = @splat(0) };
    for (0..m.N) |i| model.data[m.count - m.O + i * H + i] = 1;
    var v = try m.Voice.init(&model, 48000, 0);
    v.layer.patch = .{ .balance = 0.35, .sync = true, .tune = 7.2, .orbit = 0.9, .speed = 1, .pulse = 0.3, .pwm = 1, .fold = 1, .attack = 0.01, .decay = 0.02, .sustain = 0.4, .release = 0.05 };
    v.apply(.{ .at = 0, .kind = .{ .on = .{ .pitch = 69, .velocity = 1 } } });
    var x: [4096]f32 = undefined;
    var none: []const m.Event = &.{};
    v.render(&x, &none);
    try T.expectApproxEqAbs(@as(f32, 0.4), v.env, 1e-4);
    const start = v.layer.b_position;
    v.render(&x, &none);
    try T.expect(start[0] != v.layer.b_position[0]);
    var peak: f32 = 0;
    for (x) |y| {
        try T.expect(std.math.isFinite(y));
        peak = @max(peak, @abs(y));
    }
    try T.expect(peak > 0.01);
    v.apply(.{ .at = 8192, .kind = .off });
    v.render(&x, &none);
    for (x[2410..]) |y| try T.expectEqual(@as(f32, 0), y);
}
