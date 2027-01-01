//! Passive RC networks in SI units. Ground is 0, ideal voltage drive is 1,
//! high-impedance output is 2. Each pin is a net number, not a signal direction.
//! The AC sweep and the transient compiler share a nodal admittance solve.
const std = @import("std");
const math = std.math;
const C = math.Complex(f64);
const zero = C.init(0, 0);
const one = C.init(1, 0);

pub const max_parts = 16;
pub const node_count = 10;
pub const Kind = enum { resistor, capacitor };
pub const Part = struct { kind: Kind, a: u8, b: u8, value: f64 };
pub const Response = struct { gain: f64, phase: f64 };

const Nodes = [node_count]bool;
const Row = [2 * node_count]C;
const Matrix = [node_count]Row;

fn flood(parts: []const Part, ground: bool) Nodes {
    var seen: Nodes = @splat(false);
    seen[0] = ground;
    seen[1] = true;
    var changed = true;
    while (changed) {
        changed = false;
        for (parts) |p| {
            if (!ground and (p.a == 0 or p.b == 0)) continue;
            if (seen[p.a] == seen[p.b]) continue;
            seen[p.a] = true;
            seen[p.b] = true;
            changed = true;
        }
    }
    return seen;
}

fn validate(parts: []const Part) !Nodes {
    if (parts.len > max_parts) return error.TooManyParts;
    var used: Nodes = @splat(false);
    for (parts) |p| {
        if (p.a >= node_count or p.b >= node_count) return error.BadNode;
        if (p.a == p.b) return error.ShortedPart;
        if (!math.isFinite(p.value) or p.value <= 0) return error.InvalidValue;
        used[p.a] = true;
        used[p.b] = true;
    }
    if (!used[0]) return error.MissingGround;
    // A shunt to ground at both ports is not a path between them.
    if (!flood(parts, false)[2]) return error.DisconnectedOutput;
    for (used, flood(parts, true)) |present, referenced| {
        if (present and !referenced) return error.FloatingNode;
    }
    return used;
}

fn stamp(m: *Matrix, a: usize, b: usize, y: C) void {
    if (a < 2) return;
    m[a][a] = m[a][a].add(y);
    if (b == 1) m[a][node_count + 1] = m[a][node_count + 1].add(y);
    if (b >= 2) m[a][b] = m[a][b].sub(y);
}

/// Solve A(s) V = B for one volt at the drive and one ampere at each
/// internal node in turn. The extra columns are only needed by compile().
fn solve(parts: []const Part, s: C, transient: bool) !Matrix {
    const used = try validate(parts);
    const width: usize = if (transient) 2 * node_count else node_count + 2;
    var m: Matrix = @splat(@splat(zero));
    for (parts) |p| {
        const y = switch (p.kind) {
            .resistor => C.init(1 / p.value, 0),
            .capacitor => C.init(s.re * p.value, s.im * p.value),
        };
        if (!math.isFinite(y.re) or !math.isFinite(y.im)) return error.InvalidValue;
        stamp(&m, p.a, p.b, y);
        stamp(&m, p.b, p.a, y);
    }

    // Scale rows before pivoting. A very small capacitor alone is not
    // evidence of a singular circuit. Unused net numbers remain zero.
    for (2..node_count) |i| {
        if (!used[i]) continue;
        const scale = m[i][i].magnitude();
        if (scale == 0 or !math.isFinite(scale)) return error.Singular;
        if (transient) m[i][node_count + i] = one;
        for (m[i][2..width]) |*z| z.* = C.init(z.re / scale, z.im / scale);
    }
    for (2..node_count) |col| {
        if (!used[col]) continue;
        var pivot = col;
        for (col + 1..node_count) |i| {
            if (m[i][col].squaredMagnitude() > m[pivot][col].squaredMagnitude()) pivot = i;
        }
        if (pivot != col) std.mem.swap(Row, &m[pivot], &m[col]);
        const d = m[col][col];
        if (d.magnitude() < 64 * math.floatEps(f64)) return error.Singular;
        for (m[col][col..width]) |*z| z.* = z.div(d);
        for (2..node_count) |i| {
            if (i == col) continue;
            const k = m[i][col];
            if (k.re == 0 and k.im == 0) continue;
            for (col..width) |j| m[i][j] = m[i][j].sub(k.mul(m[col][j]));
        }
    }
    for (m[2..]) |row| {
        for (row[node_count + 1 .. width]) |z| {
            if (!math.isFinite(z.re) or !math.isFinite(z.im)) return error.Singular;
        }
    }
    return m;
}

/// Continuous-time gain in V/V and phase in degrees. Capacitors open at
/// DC, where a capacitor-only island has no unique operating voltage.
pub fn response(parts: []const Part, hz: f64) !Response {
    if (!math.isFinite(hz) or hz < 0) return error.InvalidFrequency;
    const m = try solve(parts, C.init(0, math.tau * hz), false);
    const z = m[2][node_count + 1];
    return .{
        .gain = z.magnitude(),
        .phase = if (z.re == 0 and z.im == 0) 0 else math.atan2(z.im, z.re) * (180.0 / math.pi),
    };
}

pub const Network = struct {
    const Cap = struct { a: u8, b: u8, twice_g: f64 };
    table: [node_count][node_count]f64 = @splat(@splat(0)),
    history: [node_count]f64 = @splat(0),
    caps: [max_parts]Cap = undefined,
    cap_count: usize = 0,
    end: usize = 3,

    /// One trapezoidal step. The Norton history currents for all the
    /// capacitors incident on each node can be summed at that node.
    pub fn tick(s: *Network, input: f64) f64 {
        var v: [node_count]f64 = @splat(0);
        v[1] = input;
        for (2..s.end) |i| {
            v[i] = s.table[i][1] * input;
            for (2..s.end) |j| v[i] += s.table[i][j] * s.history[j];
        }
        for (s.history[2..s.end]) |*h| h.* = -h.*;
        for (s.caps[0..s.cap_count]) |cap| {
            const injection = cap.twice_g * (v[cap.a] - v[cap.b]);
            if (cap.a >= 2) s.history[cap.a] += injection;
            if (cap.b >= 2) s.history[cap.b] -= injection;
        }
        return v[2];
    }
};

/// Replace each capacitor by g = 2 C / dt in parallel with a history
/// source. The initial state is zero volts and zero current everywhere.
pub fn compile(parts: []const Part, rate: f64) !Network {
    if (!math.isFinite(rate) or rate <= 0) return error.InvalidRate;
    const m = try solve(parts, C.init(2 * rate, 0), true);
    var net: Network = .{};
    for (parts) |p| {
        net.end = @max(net.end, @as(usize, p.a) + 1, @as(usize, p.b) + 1);
        if (p.kind == .capacitor) {
            const twice_g = 4 * rate * p.value;
            if (!math.isFinite(twice_g)) return error.InvalidValue;
            net.caps[net.cap_count] = .{ .a = p.a, .b = p.b, .twice_g = twice_g };
            net.cap_count += 1;
        }
    }
    for (2..net.end) |i| {
        for (1..net.end) |j| net.table[i][j] = m[i][node_count + j].re;
    }
    return net;
}

const testing = std.testing;
const lp = [_]Part{
    .{ .kind = .resistor, .a = 1, .b = 2, .value = 1000 },
    .{ .kind = .capacitor, .a = 2, .b = 0, .value = 1e-6 },
};
const hp = [_]Part{
    .{ .kind = .capacitor, .a = 2, .b = 1, .value = 1e-6 },
    .{ .kind = .resistor, .a = 0, .b = 2, .value = 1000 },
};

test "RC corner, DC and complementary step from rest" {
    const corner = 1000.0 / math.tau;
    const low = try response(&lp, corner);
    const high = try response(&hp, corner);
    try testing.expectApproxEqAbs(@sqrt(0.5), low.gain, 1e-12);
    try testing.expectApproxEqAbs(@sqrt(0.5), high.gain, 1e-12);
    try testing.expectApproxEqAbs(-45, low.phase, 1e-12);
    try testing.expectApproxEqAbs(45, high.phase, 1e-12);
    try testing.expectEqual(1.0, (try response(&lp, 0)).gain);
    try testing.expectEqual(0.0, (try response(&hp, 0)).gain);
    for ([_]f64{ 32000, 48000, 96000 }) |fs| {
        var l = try compile(&lp, fs);
        var h = try compile(&hp, fs);
        const g = 2 * fs * 1e-3;
        var left = g / (1 + g);
        for (0..1200) |_| {
            const step = l.tick(1);
            try testing.expectApproxEqAbs(1 - left, step, 1e-12);
            try testing.expectApproxEqAbs(1 - step, h.tick(1), 1e-12);
            left *= (g - 1) / (g + 1);
        }
    }
}

test "two unbuffered RC stages include loading, with sparse node numbers" {
    // Vout/Vin = 1 / (1 + 3sRC + (sRC)^2), not two buffered poles.
    const stages = [_]Part{
        .{ .kind = .resistor, .a = 1, .b = 9, .value = 1000 },
        .{ .kind = .capacitor, .a = 9, .b = 0, .value = 1e-6 },
        .{ .kind = .resistor, .a = 2, .b = 9, .value = 1000 },
        lp[1],
    };
    const cutoff = try response(&stages, 1000.0 / math.tau);
    try testing.expectApproxEqAbs(1.0 / 3.0, cutoff.gain, 1e-12);
    try testing.expectApproxEqAbs(-90, cutoff.phase, 1e-12);
    // Compare settled time-domain transfer to the bilinear image of AC.
    const fs = 48000.0;
    const angle = math.tau / 240.0;
    const expected = try response(&stages, fs * @tan(angle / 2.0) / math.pi);
    var n = try compile(&stages, fs);
    var re: f64 = 0;
    var im: f64 = 0;
    for (0..4800) |i| {
        const t = @as(f64, @floatFromInt(i)) * angle;
        const v = n.tick(@cos(t));
        if (i < 4560) continue;
        re += v * @cos(t) / 120;
        im -= v * @sin(t) / 120;
    }
    try testing.expectApproxEqAbs(expected.gain, C.init(re, im).magnitude(), 1e-10);
    try testing.expectApproxEqAbs(expected.phase, math.atan2(im, re) * 180 / math.pi, 1e-9);
}

test "Wien bridge injects equal and opposite currents through a floating capacitor" {
    // R and C in series into R parallel C. Choose the centre so that one
    // cycle takes exactly 48 samples after the bilinear frequency mapping.
    const fs = 48000.0;
    const angle = math.tau / 48.0;
    const omega = 2.0 * fs * @tan(angle / 2.0);
    const c = 1.0 / (1000.0 * omega);
    const bridge = [_]Part{
        .{ .kind = .resistor, .a = 1, .b = 3, .value = 1000 },
        .{ .kind = .capacitor, .a = 2, .b = 3, .value = c },
        .{ .kind = .capacitor, .a = 0, .b = 2, .value = c },
        hp[1],
    };
    const centre = try response(&bridge, omega / math.tau);
    try testing.expectApproxEqAbs(1.0 / 3.0, centre.gain, 1e-12);
    try testing.expectApproxEqAbs(0, centre.phase, 1e-12);
    var n = try compile(&bridge, fs);
    for (0..960) |i| {
        const x = @sin(angle * @as(f64, @floatFromInt(i)));
        const y = n.tick(x);
        if (i >= 900) try testing.expectApproxEqAbs(x / 3, y, 1e-12);
    }
}

test "parallel branches and purely resistive divider" {
    const divider = [_]Part{ lp[0], hp[1], hp[1] };
    const result = try response(&divider, 10000);
    try testing.expectApproxEqAbs(1.0 / 3.0, result.gain, 1e-12);
    try testing.expectEqual(0.0, result.phase);
    var n = try compile(&divider, 44100);
    try testing.expectApproxEqAbs(1.0, n.tick(3), 1e-12);
    try testing.expectEqual(0.0, n.tick(0));
}

test "invalid values, disconnected ports, self-loops and floating islands" {
    const too_many: [max_parts + 1]Part = @splat(lp[0]);
    try testing.expectError(error.TooManyParts, compile(&too_many, 48000));
    try testing.expectError(error.MissingGround, response(lp[0..1], 10));
    try testing.expectError(error.BadNode, response(&.{ lp[0], .{ .kind = .capacitor, .a = 10, .b = 0, .value = 1e-9 } }, 1));
    try testing.expectError(error.ShortedPart, compile(&.{ lp[0], .{ .kind = .resistor, .a = 2, .b = 2, .value = 1 } }, 48000));
    try testing.expectError(error.DisconnectedOutput, compile(&.{ hp[1], .{ .kind = .resistor, .a = 1, .b = 0, .value = 10 } }, 48000));
    try testing.expectError(error.FloatingNode, response(&.{ lp[0], lp[1], .{ .kind = .resistor, .a = 3, .b = 4, .value = 1 } }, 10));
    try testing.expectError(error.Singular, response(&.{ hp[0], lp[1] }, 0));
    try testing.expectError(error.InvalidFrequency, response(&lp, -1));
    try testing.expectError(error.InvalidRate, compile(&lp, 0));
    for ([_]f64{ 0, -1, math.nan(f64), math.inf(f64) }) |bad| {
        var parts = lp;
        parts[0].value = bad;
        try testing.expectError(error.InvalidValue, compile(&parts, 48000));
    }
}
