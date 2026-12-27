//! Continuous systems use a small fixed integration step. Discrete systems
//! advance once per clock and retain their population between beats.
const std = @import("std");
const c = @import("common.zig");
const Systems = @This();
const V = @Vector(3, f32);
fn all(s: f32) V {
    return @splat(s);
}
q: V = .{ 0.13, 0.28, 0.31 },
state: [4]f32 = .{ 0.22, 0.51, 0.77, 0.93 },
bits: u32 = 1,
generation: u32 = 0,
a: [16]f32 = @splat(1),
b: [16]f32 = @splat(0),
genes: [8]u16 = undefined,
branches: [64]u8 = @splat(0),
/// For how many turns of the clock nothing has moved in a reaction.
calm: f32 = 0,
cursor: usize = 0,
fn derivative(system: usize, q: V, drive: f32) V {
    const x = q[0];
    const y = q[1];
    const z = q[2];
    return switch (system) {
        0 => .{ 10 * (y - x), x * (22 + 12 * drive - z) - y, x * y - 8 * z / 3 },
        1 => .{ -y - z, x + 0.2 * y, 0.2 + z * (x - 4.7 - 2 * drive) },
        2 => .{ (z - 0.7) * x - 3.5 * y, 3.5 * x + (z - 0.7) * y, 0.5 + drive * 0.2 + 0.95 * z - z * z * z / 3 - (x * x + y * y) * (1 + 0.25 * z) + 0.1 * z * x * x * x },
        else => @sin(V{ y, z, x }) - all(0.16 + 0.1 * drive) * q,
    };
}
pub fn continuous(k: c.Kind) bool {
    return k == .attractor or k == .reaction or k == .predator or k == .emergence;
}
pub fn integrate(s: *Systems, k: c.Kind, p: *const c.Params, hz: f32, mod: f32) [4]f32 {
    const dt = @min(hz, 4) / 240;
    const amount = c.unit(p.unit(3) + mod);
    var out = s.state;
    switch (k) {
        .attractor => {
            const model = p.n(3);
            const drive = c.unit(p.unit(4) + mod);
            const h = all(dt * (if (model == 0) @as(f32, 1) else 2));
            const a = derivative(model, s.q, drive);
            const b = derivative(model, s.q + h * a * all(0.5), drive);
            const d = derivative(model, s.q + h * b * all(0.5), drive);
            const e = derivative(model, s.q + h * d, drive);
            s.q += h * (a + all(2) * (b + d) + e) / all(6);
            if (!(@reduce(.Max, @abs(s.q)) < 100)) s.q = .{ 0.13, 0.28, 0.31 };
            const norm = switch (model) {
                0 => (s.q - V{ 0, 0, 24 }) / V{ 20, 25, 25 },
                1 => s.q / all(12),
                2 => s.q / all(1.5),
                else => s.q / all(4),
            };
            out = .{ norm[0], norm[1], norm[2], @sqrt(@reduce(.Add, norm * norm)) / 2 };
        },
        .reaction => {
            if (s.generation == 0) {
                s.b[0] = 0.8;
                s.b[1] = 0.7;
                s.a[0] = 0.2;
            }
            const a = s.a;
            const b = s.b;
            var most: f32 = 0;
            for (0..16) |i| {
                const l = (i + 15) % 16;
                const r = (i + 1) % 16;
                const feed = 0.018 + amount * 0.045;
                const react = a[i] * b[i] * b[i];
                s.a[i] = c.unit(a[i] + dt * 50 * (0.16 * (a[l] + a[r] - 2 * a[i]) - react + feed * (1 - a[i])));
                s.b[i] = c.unit(b[i] + dt * 50 * (0.08 * (b[l] + b[r] - 2 * b[i]) + react - (feed + 0.056) * b[i]));
                most = @max(most, @abs(s.b[i] - b[i]));
            }
            // Once everything has evened out, nothing would ever happen again. Then
            // one place gets what it lacks.
            s.calm = if (most < dt * 0.05) s.calm + dt else 0;
            if (s.calm > 0.25) {
                const i = s.generation % 16;
                const full = s.b[i] > 0.3;
                s.a[i] = if (full) 1 else 0.2;
                s.b[i] = if (full) 0 else 0.8;
                s.calm = 0;
            }
            out = .{ s.b[0] * 2, s.b[2] * 2, s.b[4] * 2, s.b[6] * 2 };
        },
        .predator => {
            const prey = s.state[0];
            const hunter = s.state[1];
            out[0] = std.math.clamp(prey + dt * prey * (1 + amount * 2 - 3 * hunter), 0.01, 3);
            out[1] = std.math.clamp(hunter + dt * hunter * (3 * prey - 1.4), 0.01, 3);
            out[2] = prey - hunter;
            out[3] = hunter * prey;
            s.state = out;
        },
        .emergence => {
            for (&s.state, 0..) |*phase, i| {
                var pull: f32 = 0;
                for (out) |other| pull += c.sin(other - phase.*);
                phase.* = c.wrap(phase.* + dt * (0.5 + c.num(i) * 0.08 + amount * pull * 0.25));
            }
            for (&out, s.state) |*x, t| x.* = c.sin(t);
        },
        else => unreachable,
    }
    s.generation +%= 1;
    for (&out) |*x| x.* = c.clip(x.*);
    return out;
}
fn fitness(bits: u16, target: f32) f32 {
    return @abs(c.num(@popCount(bits)) - 16 * target) + 0.1 * @abs(c.num(@popCount(bits ^ std.math.rotl(u16, bits, 1))) - 8);
}
fn evolve(s: *Systems, r: *c.Random, mutation: f32, target: f32) void {
    for (0..2) |i| for (s.genes[i + 1 ..]) |*g| {
        if (fitness(g.*, target) < fitness(s.genes[i], target)) std.mem.swap(u16, &s.genes[i], g);
    };
    for (s.genes[2..]) |*g| {
        const split: u16 = @intFromFloat(r.next() * 65536);
        g.* = (s.genes[0] & split) | (s.genes[1] & ~split);
        for (0..16) |i| if (r.next() < mutation) {
            g.* ^= @as(u16, 1) << @intCast(i);
        };
    }
}
pub fn advance(s: *Systems, k: c.Kind, p: *const c.Params, r: *c.Random, mod: f32) [4]f32 {
    const t = s.generation;
    s.generation +%= 1;
    const a = c.unit(p.unit(3) + mod);
    const old = s.state;
    var out = old;
    switch (k) {
        .logistic, .chaos_network => for (&out, 0..) |*z, i| {
            const x = if (k == .logistic) old[i] else c.mix(old[i], old[(i + 1) % 4], 0.32 * a);
            z.* = (if (k == .logistic) 3.5 + 0.499 * a else 3.97) * x * (1 - x);
        },
        .henon => {
            out = .{ 1 - (1.1 + 0.3 * a) * old[0] * old[0] + old[1], 0.3 * old[0], old[0], old[2] };
            if (@abs(out[0]) > 2) out[0] = r.next() * 0.3;
        },
        .cellular => {
            if (t == 0) s.bits = r.state | 1;
            s.bits = c.cells(s.bits, p.n(3));
            for (&out, 0..) |*x, j| x.* = c.num((s.bits >> @intCast(j * 8)) & 255) / 255;
        },
        .fractal => for (&out, 0..) |*z, i| {
            const u = c.num(t % 128) / 128 + c.num(i) * 0.25;
            const julia = p.n(3) == 0;
            const zoom = 1 - 0.94 * p.unit(4);
            const x0 = zoom * c.sin(u) + mod * 0.1;
            const y0 = zoom * c.sin(u + 0.25);
            var x: f32 = if (julia) x0 else 0;
            var y: f32 = if (julia) y0 else 0;
            var j: usize = 0;
            while (j < 32 and x * x + y * y < 4) : (j += 1) {
                const temp = x * x - y * y + (if (julia) @as(f32, -0.745) else x0 - 0.4);
                y = 2 * x * y + (if (julia) @as(f32, 0.113) else y0);
                x = temp;
            }
            z.* = c.num(j) / 32;
        },
        .topology => {
            const u = c.num(t % 4096) / 16;
            const v = u * (1 + 2 * a);
            const d = 0.65 + 0.35 * c.sin(v);
            out = .{ d * c.sin(u), d * c.sin(u + 0.25), c.sin(v + 0.25), d };
        },
        .evolution => {
            if (t % 16 == 0) {
                if (t == 0) for (&s.genes) |*g| {
                    g.* = @intFromFloat(r.next() * 65536);
                };
                s.evolve(r, a, p.unit(4));
            }
            for (&out, 0..) |*z, i| z.* = c.num((s.genes[i] >> @intCast(t % 16)) & 1);
        },
        .forest => for (&out, 0..) |*z, i| {
            var angle: f32 = 0;
            var spread: f32 = 0.25;
            for (0..7) |level| {
                angle += spread * (if (((t +% @as(u32, @intCast(i))) >> @intCast(level)) & 1 == 1) @as(f32, 1) else -1);
                spread *= 0.35 + a * 0.55;
            }
            z.* = c.sin(angle);
        },
        .colony => {
            var total: f32 = 0;
            for (&out, 0..) |*z, i| {
                z.* = @max(0.01, old[i] * (0.7 + r.next() * a + 0.3 * (1 - old[(i + 1) % 4])));
                total += z.*;
            }
            for (&out) |*z| z.* = z.* / total;
        },
        .mycelium => {
            const source = if (r.next() < a) @as(usize, @intFromFloat(r.next() * c.num(@min(t +| 1, 64)))) else s.cursor;
            s.cursor = (s.cursor + 1) % 64;
            s.branches[s.cursor] = s.branches[source] +% 1;
            out = .{ c.num(s.cursor) / 64, c.num(source) / 64, c.num(s.branches[s.cursor] % 16) / 16, r.next() };
        },
        .migration => for (&out, 0..) |*z, i| {
            const season = c.num(t % 128) / 32;
            z.* = 0.7 * c.sin(season) + 0.3 * c.sin(3 * season + a * c.num(i) * 0.25);
        },
        .growth => {
            // Parallel rewriting A -> AB, B -> A. Iterate the word, then grow it.
            if (t == 0) {
                s.branches[0] = 1;
                s.cursor = 1;
            }
            const at = t % s.cursor;
            const bit = c.num(s.branches[at]);
            out = .{ bit, c.num(at) / c.num(s.cursor), c.num(s.cursor) / 64, c.mix(old[3], bit, 0.1 + 0.9 * a) };
            if (at + 1 == s.cursor) {
                const prev = s.branches;
                const len = s.cursor;
                s.cursor = 0;
                for (prev[0..len]) |b| {
                    if (s.cursor > 62) break;
                    s.branches[s.cursor] = 1;
                    s.cursor += 1;
                    if (b == 1) {
                        s.branches[s.cursor] = 0;
                        s.cursor += 1;
                    }
                }
                if (len >= 63) s.cursor = 1;
            }
        },
        else => unreachable,
    }
    s.state = out;
    for (&out) |*z| z.* = c.clip(switch (k) {
        .henon, .forest, .topology, .migration => z.*,
        else => 2 * z.* - 1,
    });
    return out;
}
