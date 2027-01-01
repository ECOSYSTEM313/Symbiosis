//! Normalized mono voice. Storage belongs only to the two time-based modules.
const lib = @import("../workbench/primitives.zig");
const Self = @This();
const sat = lib.sat;
const clamp = lib.clamp;
const Frame = lib.Frame;
const Params = lib.Params;
const tau = 6.283185307;
random: lib.Random = .{},
phase: f32 = 0,
speed: f32 = 0,
clock: f32 = 0,
age: f32 = 0,
gate: bool = false,
trigger: bool = false,
state: bool = false,
env: f32 = 0,
last: f32 = 0,
held: f32 = 0,
low: f32 = 0,
cells: [10]f32 = @splat(0),
osc: [4]f32 = @splat(0),
heat: [4]f32 = @splat(0),
prev: [4]f32 = @splat(0),
buffer: []f32 = &.{},
write: usize = 0,
valid: usize = 0,
pub fn storage(k: lib.Kind, fs: f32) usize {
    return switch (k) {
        .de_tape => @as(usize, @intFromFloat(@ceil(fs * 1.25))) + 8,
        .de_spring => @as(usize, @intFromFloat(@ceil(fs * 0.06))) + 4,
        else => 0,
    };
}
fn edge(flag: *bool, x: f32) bool {
    const next = x > 0.45;
    const hit = next and !flag.*;
    flag.* = next;
    return hit;
}
fn advance(t: *f32, step: f32) void {
    t.* += step;
    t.* -= @floor(t.*);
}
fn pitch(p: Params, x: Frame) f32 {
    return 261.62557 * @exp2(clamp(x[0] + p[0] / 12, -9, 6));
}
fn read(s: *Self, age: usize) f32 {
    if (age == 0 or age > s.valid) return 0;
    return s.buffer[if (age > s.write) s.write + s.buffer.len - age else s.write - age];
}
fn head(s: *Self, age: f32) f32 {
    const n: usize = @intFromFloat(age);
    const a = s.read(n);
    return a + (s.read(n + 1) - a) * (age - @floor(age));
}
fn put(s: *Self, v: f32) void {
    s.buffer[s.write] = v;
    s.valid = @min(s.valid + 1, s.buffer.len);
    s.write += 1;
    if (s.write == s.buffer.len) s.write = 0;
}
// Two Hann-weighted grains move backward at the tape's linear speed.
// Relative to a moving write head their distance grows at double speed.
fn backwards(s: *Self, delay: f32, span: f32) f32 {
    const a = s.clock;
    const b = @mod(a + 0.5, 1);
    const fade = 0.5 - 0.5 * @cos(tau * a);
    return s.head(delay + 2 * a * span) * fade + s.head(delay + 2 * b * span) * (1 - fade);
}
fn tape(s: *Self, p: Params, x: Frame, fs: f32) Frame {
    var y: Frame = @splat(0);
    if (s.buffer.len == 0) return y;
    const target = if (p[2] == 1 or x[1] > 0.45) @as(f32, 0) else clamp(p[1] * 0.01 + x[2], 0.05, 1.95);
    if (s.valid == 0 and s.phase == 0) s.speed = target;
    s.speed += (target - s.speed) * lib.coeff(p[3], fs);
    if (s.speed < 0.0001) s.speed = 0;
    const span = 0.085 * fs;
    const distance = p[0] * fs * 0.001;
    const gap = @min(s.write, s.buffer.len - s.write);
    const seam = clamp(1 - @as(f32, @floatFromInt(gap)) / (fs * 0.003), 0, 1);
    const loss = 1 - seam * p[5] * 0.01;
    const flux = clamp(s.speed * 2, 0, 1);
    var wet: f32 = 0;
    for ([_]f32{ 0.5, 1, 1.25, 1.65 }, 0..) |ratio, i| {
        const age = distance * ratio - s.phase;
        const reverse = p[4] == 2 or (p[4] == 1 and i % 2 == 1);
        const signal = if (reverse) s.backwards(age, span) else s.head(age);
        s.prev[i] += (signal - s.prev[i]) * (1 - @exp(-48000 * flux / fs));
        y[1 + i] = s.prev[i] * flux;
        wet += y[1 + i] * 0.25;
    }
    const input = sat(x[0] + wet * clamp(p[6] * 0.009 + x[3], -0.94, 0.94));
    // Record only where the moving oxide crosses a sample boundary.
    if (s.speed > 0) {
        s.phase += s.speed;
        while (s.phase >= 1) {
            s.phase -= 1;
            s.put((input + (s.last - input) * s.phase / s.speed) * loss);
        }
        advance(&s.clock, s.speed / span);
    }
    s.last = input;
    y[0] = x[0] + (wet - x[0]) * p[7] * 0.01;
    return y;
}
fn spring(s: *Self, p: Params, x: Frame, fs: f32) Frame {
    if (s.buffer.len == 0) return @splat(0);
    if (edge(&s.gate, x[1])) s.env = 1;
    s.env *= @exp(-145 / fs);
    var sum: f32 = 0;
    for ([_]f32{ 0.0217, 0.0331, 0.0473 }, 0..) |time, i| {
        var v = s.head(fs * time);
        // Each return takes a different dispersive path.
        for (0..3) |j| {
            const z = &s.cells[i * 3 + j];
            const g = 0.12 + 0.005 * p[1] + 0.04 * @as(f32, @floatFromInt(i));
            const out = z.* - g * v;
            z.* = v + g * out;
            v = out;
        }
        sum += v / 3;
    }
    s.low += (sum - s.low) * (1 - @exp(-(65000 - 610 * p[2]) / fs));
    s.put(sat(x[0] + s.random.next() * s.env + s.low * clamp(p[0] * 0.009 + x[2], -0.95, 0.95)));
    return .{ x[0] + (s.low - x[0]) * p[3] * 0.01, s.low, 0, 0, 0 };
}
pub fn tick(s: *Self, k: lib.Kind, p: Params, x: Frame, fs: f32, connected: [2]bool) Frame {
    var y: Frame = @splat(0);
    switch (k) {
        .de_motor => {
            const start = edge(&s.gate, x[0]);
            if (start) s.phase = p[4] / 360;
            advance(&s.clock, 0.73 / fs);
            const speed = p[0] * 0.01 * @exp2(clamp(x[1], -4, 4)) * (1 + 0.00035 * p[2] * @sin(tau * s.clock));
            s.speed += (speed - s.speed) * lib.coeff(p[1], fs);
            const before = s.phase;
            if (x[2] < 0.45) advance(&s.phase, if (p[5] == 1) -s.speed / fs else s.speed / fs);
            y[0] = if (p[5] == 2) 1 - @abs(2 * s.phase - 1) else s.phase;
            y[1] = if (start or @floor(s.phase * p[3]) != @floor(before * p[3])) 1 else 0;
            y[2] = @sin(tau * s.phase);
            y[3] = if (@abs(before - s.phase) > 0.5) 1 else 0;
        },
        .de_film => {
            // Eight ink densities form one cyclic score. Ten staggered photocells
            // share the score and integrate light with asymmetric recovery times.
            const base = if (connected[0]) x[0] else s.phase;
            advance(&s.phase, 0.25 / fs);
            const lag = @exp2(clamp(x[2], -3, 3));
            const rise = lib.coeff(9 * lag, fs);
            const fall = lib.coeff(62 * lag, fs);
            for (&s.cells, 0..) |*cell, i| {
                const pos = @mod(base + @as(f32, @floatFromInt(i)) * 0.1, 1) * 8;
                const index: usize = @intFromFloat(pos);
                const a = p[index % 8];
                const light = clamp((a + (p[(index + 1) % 8] - a) * (pos - @floor(pos))) * 0.01 + 0.36 * x[1], 0, 1);
                const g = light * light;
                const target = g / (0.22 + g);
                cell.* += (target - cell.*) * if (target > cell.*) rise else fall;
            }
            const c = s.cells;
            y[0] = c[0];
            y[1] = (c[1] + c[2] + c[3] - c[6] - c[7] - c[8]) / 6;
            y[2] = c[4] - c[9];
            y[3] = if (c[5] > 0.5) 1 else 0;
            y[4] = if (edge(&s.gate, y[3])) 1 else 0;
        },
        .de_relay => {
            if (edge(&s.gate, x[1])) {
                s.state = false;
                s.held = 0;
                s.age = 0;
                s.env = 0;
            }
            if (edge(&s.trigger, x[0]) and s.age == 0) {
                s.age = @max(1, @round(p[2] * fs * 0.001));
                s.last = if (s.random.next() < clamp(p[0] * 0.02 - 1 + x[2], -1, 1)) 1 else 0;
            }
            if (s.age > 0) {
                s.age -= 1;
                if (s.age == 0) {
                    s.state = s.last > 0;
                    s.env = 1;
                    if (s.state) {
                        s.held = @round(s.random.next() * p[1]) / 12;
                        y[2] = 1;
                    }
                }
            }
            s.env *= @exp(-1300 / fs);
            const bounce = s.env > 0.001 and s.random.next() + 1 < p[3] * 0.01 * s.env;
            y[0] = s.held;
            y[1] = if (s.state != bounce) 1 else 0;
        },
        .de_pad => {
            const key = edge(&s.gate, x[0]);
            const hit = edge(&s.trigger, x[1]);
            if (key or hit) {
                s.env = clamp(0.35 + 0.65 * x[2], 0, 1);
                s.phase = 0;
                y[2] = 1;
            }
            advance(&s.phase, lib.hz(p[0] * (1 + p[2] * 0.06 * s.env * s.env), fs) / fs);
            y[0] = s.env * (@sin(tau * s.phase) + s.random.next() * p[3] * 0.01 * s.env * s.env);
            y[1] = s.env;
            s.env *= @exp(-6000 / (fs * p[1]));
        },
        .de_bank => {
            if (edge(&s.gate, x[1])) s.env = 1;
            s.env *= @exp(-920 / fs);
            const key = if (!connected[1] or s.gate) @as(f32, 1) else 0;
            const contact = if (s.env > 0.001 and s.random.next() + 1 < s.env * p[3] * 0.01) @as(f32, 0) else key;
            s.low += (contact - s.low) * lib.coeff(3, fs);
            const warp = clamp(p[2] * 0.01 + x[2] + 0.48 * x[4], 0, 1);
            const freq = pitch(p, x);
            for ([_]f32{ 1, 2, 1.5, 3 }, [_]f32{ 0, -1, 1, -0.55 }, 0..) |ratio, detune, i| {
                const hz = freq * ratio * @exp2(detune * p[1] / 2400 + if (i == 0) 0 else clamp(x[3], -3, 3));
                advance(&s.osc[i], lib.hz(hz, fs) / fs);
                const v = @sin(tau * s.osc[i]);
                y[1 + i] = s.low * (v + (sat(4 * v) - v) * warp);
                y[0] += y[i + 1] * p[i + 4] * 0.01;
            }
            y[0] = sat(y[0]);
        },
        .de_life => {
            const prior = s.prev;
            for ([_]f32{ 1, 1.42, 2.19, 2.97 }, 0..) |ratio, i| {
                const cross = prior[(i + 3) % 4] - 0.42 * prior[(i + 1) % 4];
                const drift = 1 + 0.001 * p[5] * @sin(tau * s.clock + ratio) - 0.17 * s.heat[i];
                advance(&s.osc[i], lib.hz(pitch(p, x) * ratio * drift, fs) / fs);
                const v = @sin(tau * s.osc[i] + cross * p[1] * 0.034);
                const drive = if (!connected[1] or x[1] > 0.4) @as(f32, 1) else 0;
                const z = sat((v + 0.32 * x[3] + cross * 0.007 * p[1]) * (1 + 0.045 * p[2])) * drive;
                const power = z * z * clamp(p[3] * 0.024 + 0.6 * x[2], 0, 3);
                s.heat[i] += (power - s.heat[i]) * lib.coeff(if (power > s.heat[i]) 1700 else p[4], fs);
                s.prev[i] = z * clamp(1.2 - s.heat[i], 0, 1);
                y[1 + i] = s.prev[i];
                y[0] += 0.25 * s.prev[i];
            }
            advance(&s.clock, 0.17 / fs);
        },
        .de_bus => {
            const a = x[0] * p[0] * 0.01;
            const b = x[1] * p[1] * 0.01;
            const f = clamp(0.5 + 0.5 * x[4], 0, 1);
            s.low += ((if (x[3] > 0.5) @as(f32, 1) else 0) - s.low) * lib.coeff(2, fs);
            const mix = if (p[3] == 0) f else if (p[3] == 1) f + (1 - 2 * f) * s.low else s.low;
            y[1] = a * (1 - mix);
            y[2] = b * mix;
            y[0] = sat(1.5 * (y[1] + y[2]) + x[2] * p[2] * 0.01);
        },
        .de_key => {
            const on = x[1] > 0.4;
            s.env += ((if (on) @as(f32, 1) else 0) - s.env) * lib.coeff(if (on) p[0] else p[1], fs);
            if (s.env < 0.000001) s.env = 0;
            const cv = clamp(s.env + p[2] * 0.01, 0, 1);
            const light = cv * (1 + p[3] * 0.01 * (clamp(x[4], 0, 1) - 1));
            const gain = light * (0.45 + 0.55 * clamp(x[3], 0, 1)) * (1 + 0.45 * clamp(x[2], 0, 1));
            s.low += (x[0] - s.low) * (1 - @exp(-tau * (90 + light * light * (850 + 155 * p[4])) / fs));
            const v = if (p[6] == 0) x[0] else s.low;
            s.held += (@abs(v) * gain - s.held) * lib.coeff(140, fs);
            const tube = sat(v * (1 + p[5] * 0.055) / (1 + s.held * p[7] * 0.016));
            y[0] = gain * 0.41 * if (p[6] == 1) v else tube;
            y[1] = s.env;
        },
        .de_spring => return s.spring(p, x, fs),
        .de_tape => return s.tape(p, x, fs),
        else => unreachable,
    }
    return y;
}
