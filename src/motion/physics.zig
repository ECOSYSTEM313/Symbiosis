//! The simulation runs at 240 Hz. Read neighbors from the old positions,
//! integrate velocity first, then advance all positions together.
const std = @import("std");
const c = @import("common.zig");
const Field = @This();
const V = @Vector(3, f32);
const cap = 256;
const Point = [11]f32;
fn all(x: f32) V {
    return @splat(x);
}
fn length(x: V) f32 {
    return @sqrt(@reduce(.Add, x * x));
}
pos: [cap]V = undefined,
vel: [cap]V = undefined,
force: [cap]V = undefined,
age: [cap]f32 = undefined,
count: usize = 0,
cursor: usize = 0,
time: f32 = 0,
theta: V = .{ 1.3, 0.7, 0 },
omega: V = @splat(0),
/// A fixed grid in the XY projection. Cap work even for a collapsed flock.
const Grid = struct {
    first: [64]u16 = @splat(cap),
    next: [cap]u16 = undefined,
    fn cell(x: f32) usize {
        return @min(7, @as(usize, @intFromFloat((1 + c.clip(x)) * 4)));
    }
    fn index(q: V) usize {
        return cell(q[0]) + 8 * cell(q[1]);
    }
    fn build(g: *Grid, pts: []const V) void {
        for (pts, 0..) |q, i| {
            const j = index(q);
            g.next[i] = g.first[j];
            g.first[j] = @intCast(i);
        }
    }
    fn flock(g: *const Grid, f: *const Field, i: usize, p: *const c.Params) V {
        const q = f.pos[i];
        const x = cell(q[0]);
        const y = cell(q[1]);
        var neighbors: f32 = 0;
        var separate: V = @splat(0);
        var heading: V = @splat(0);
        var gather: V = @splat(0);
        var left: usize = 32;
        for (y -| 1..@min(8, y + 2)) |row| for (x -| 1..@min(8, x + 2)) |col| {
            var j = g.first[8 * row + col];
            while (j != cap and left > 0) : (j = g.next[j]) {
                left -= 1;
                if (i == j) continue;
                const d = f.pos[j] - q;
                const d2 = @reduce(.Add, d * d);
                if (d2 > 0.0625) continue;
                neighbors += 1;
                gather += d;
                heading += f.vel[j] - f.vel[i];
                separate -= d / all(0.004 + d2);
            }
        };
        return (separate * all(p.unit(14) * 0.25) + heading * all(p.unit(15) * 3) + gather * all(p.unit(16) * 12)) / all(@max(1, neighbors));
    }
};
fn spawn(f: *Field, i: usize, r: *c.Random, p: *const c.Params) void {
    const z = p.n(10) != 0;
    f.pos[i] = V{ r.signed(), r.signed(), if (z) r.signed() else 0 } * all(p.unit(6));
    f.vel[i] = .{ r.signed(), r.signed(), if (z) r.signed() else 0 };
    f.age[i] = 0;
}
fn pendulum(f: *Field, p: *const c.Params, dt: f32) void {
    const a = f.theta[0];
    const b = f.theta[1];
    const u = f.omega[0];
    const v = f.omega[1];
    const g = 3 + p.unit(4) * 17;
    const s = @sin(a - b);
    const h = @cos(a - b);
    const pair = p.n(14) != 0;
    const first = if (pair) (-2 * g * @sin(a) + h * g * @sin(b) - s * (v * v + h * u * u)) / (2 - h * h) else -g * @sin(a);
    const second = if (pair) -g * @sin(b) + s * u * u - h * first else first;
    f.omega = (f.omega + V{ first, second, 0 } * all(dt)) * all(1 - p.unit(7) * dt);
    f.omega[0] = std.math.clamp(f.omega[0], -12, 12);
    f.omega[1] = std.math.clamp(f.omega[1], -12, 12);
    f.theta += f.omega * all(dt);
}
pub fn step(f: *Field, k: c.Kind, p: *const c.Params, r: *c.Random, hz: f32, x: f32, y: f32, impulse: f32) Point {
    const dt = @min(6, hz) / 240;
    f.time = @mod(f.time + dt, 1024);
    const t = f.time;
    const n = p.n(3);
    while (f.count < n) : (f.count += 1) f.spawn(f.count, r, p);
    f.count = n;
    if (impulse > 0) {
        const j = f.cursor % n;
        f.cursor +%= 1;
        f.spawn(j, r, p);
        f.vel[j] *= all(1 + impulse * 2);
        f.omega[0] += impulse * 2;
    }
    const selected = @min(n, p.n(11)) - 1;
    var grid = Grid{};
    if (k == .swarm) grid.build(f.pos[0..n]);
    const focus = V{ c.clip(p.unit(12) + x), c.clip(p.unit(13) + y), 0 };
    const strength = p.unit(4) * 4;
    if (k == .pendulum) f.pendulum(p, dt);
    var density: f32 = 0;
    for (0..n) |i| {
        const q = f.pos[i];
        const d = focus - q;
        if (length(f.pos[selected] - q) < 0.35) density += 1;
        const spin = V{ -q[1], q[0], -q[2] };
        const radius = length(d);
        const a: V = switch (k) {
            .motion_field => switch (p.n(14)) {
                0 => d + spin * all(0.6),
                1 => V{ 0.55, c.sin(q[0] + t * 0.1), 0 } + d * all(0.25),
                2 => d + V{ c.sin(t * 0.23), c.sin(t * 0.46), 0 } * all(0.65),
                else => blk: {
                    const j = @import("catalog.zig").flow_start + @min(15, @as(usize, @intFromFloat((1 + c.clip(q[0])) * 8)));
                    break :blk V{ 0.25, p.unit(j), 0 } + d * all(0.3);
                },
            },
            .gravity => d * all((if (p.n(14) == 0) @as(f32, 0.3) else -0.3) / ((radius * radius + 0.03) * @sqrt(radius * radius + 0.03))),
            .orbit => d + spin * all((0.6 - length(f.vel[i])) * 2),
            .pendulum => blk: {
                const a1 = f.theta[0];
                const a2 = if (p.n(14) != 0) f.theta[1] else a1;
                const bob = V{ @sin(a1) + @sin(a2), -@cos(a1) - @cos(a2), 0 } * all(0.48);
                break :blk (bob + d) * all(9) - f.vel[i] * all(3);
            },
            .swarm => grid.flock(f, i, p) + d * all(0.38),
            .springs => (f.pos[(i + n - 1) % n] + f.pos[(i + 1) % n] - q * all(2)) * all(4) + d,
            .wind => V{ c.sin(q[1] * 0.7 + t * 0.11), c.sin(q[0] * 0.8 - t * 0.08), c.sin(t * 0.16) },
            .ripple => d * all(c.sin(radius * 2 - t * 0.7)) + spin * all(c.sin(length(q - V{ 0.6, 0, 0 }) * 1.5 - t * 0.4)),
            else => unreachable,
        };
        f.force[i] = a * all(strength) + V{ r.signed(), r.signed(), r.signed() } * all(p.unit(5) * 5);
    }
    var hit: f32 = 0;
    for (0..n) |i| {
        f.age[i] += dt;
        var v = (f.vel[i] + f.force[i] * all(dt)) * all(1 - dt * p.unit(7) * 4);
        v *= all(4 / @max(4, length(v)));
        var q = f.pos[i] + v * all(dt);
        if (p.n(10) == 0) {
            q[2] = 0;
            v[2] = 0;
            f.force[i][2] = 0;
        }
        inline for (0..3) |j| if (@abs(q[j]) > 1) {
            if (i == selected) hit = 1;
            switch (p.n(9)) {
                0 => {
                    q[j] = c.clip(q[j]);
                    v[j] *= -p.unit(8);
                },
                1 => q[j] -= 2 * c.clip(q[j]),
                else => {
                    v = @splat(0);
                    q = @splat(0);
                    f.age[i] = 0;
                },
            }
        };
        f.pos[i] = q;
        f.vel[i] = v;
    }
    const q = f.pos[selected];
    const v = f.vel[selected];
    return .{ q[0], q[1], q[2], c.unit(length(v) * 0.5), c.unit(length(f.force[selected]) * 0.1), std.math.atan2(v[1], v[0]) / std.math.pi, c.unit(length(q)), c.wrap(t), c.unit(f.age[selected] / 10), hit, density / c.num(n) };
}
