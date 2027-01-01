//! Export one loaded RC network as a fixed-rate stereo Protein.
//! Diagonalizing the passive system gives at most eight independent real
//! poles. Rounding those poles individually avoids unstable high-order
//! polynomial coefficients. All the matrix work happens at export time.
const std = @import("std");
const net = @import("network.zig");
const Vec = [net.node_count]f64;
const max_modes = net.node_count - 2;
const Mode = struct { pole: f32, gain: f32 };
const Model = struct {
    direct: f32,
    modes: [max_modes]Mode = undefined,
    count: usize = 0,
};

const Metric = struct {
    parts: []const net.Part,
    rate: f64,

    // Bilinear forms for K = G + 2fs C and B = 2fs C. Each summand uses
    // the voltage *difference* across a part, including bridged branches.
    fn inner(m: Metric, a: Vec, b: Vec, only: ?net.Kind) f64 {
        var sum: f64 = 0;
        for (m.parts) |p| {
            if (only != null and p.kind != only.?) continue;
            const w = switch (p.kind) {
                .resistor => 1 / p.value,
                .capacitor => 2 * m.rate * p.value,
            };
            sum += w * (a[p.a] - a[p.b]) * (b[p.a] - b[p.b]);
        }
        return sum;
    }

    fn basis(m: Metric, space: *[max_modes]Vec) ![]Vec {
        var n: usize = 0;
        for (2..net.node_count) |i| {
            var v: Vec = @splat(0);
            v[i] = 1;
            if (m.inner(v, v, null) == 0) continue;
            // Two passes of modified Gram-Schmidt in the K metric.
            for (0..2) |_| {
                for (space[0..n]) |u| {
                    const weight = m.inner(u, v, null);
                    for (&v, u) |*a, b| a.* -= weight * b;
                }
            }
            const norm = @sqrt(m.inner(v, v, null));
            if (!(norm > 0) or !std.math.isFinite(norm)) return error.PrecisionLoss;
            for (&v) |*x| x.* /= norm;
            space[n] = v;
            n += 1;
        }
        // Symmetric Jacobi rotations diagonalize B while preserving K.
        // For a passive circuit the eigenvalues of B here lie in [0,1].
        const vectors = space[0..n];
        for (0..24) |_| {
            var rotated = false;
            for (vectors, 0..) |*u, i| {
                for (vectors[i + 1 ..]) |*v| {
                    const cross = m.inner(u.*, v.*, .capacitor);
                    if (@abs(cross) < 1e-14) continue;
                    const angle = 0.5 * std.math.atan2(2 * cross, m.inner(v.*, v.*, .capacitor) - m.inner(u.*, u.*, .capacitor));
                    const c = @cos(angle);
                    const s = @sin(angle);
                    for (u, v) |*x, *y| {
                        const first = x.*;
                        x.* = c * first - s * y.*;
                        y.* = s * first + c * y.*;
                    }
                    rotated = true;
                }
            }
            if (!rotated) return vectors;
        }
        return error.PrecisionLoss;
    }
};

fn reduce(parts: []const net.Part, rate: f64) !Model {
    var circuit = try net.compile(parts, rate);
    const metric = Metric{ .parts = parts, .rate = rate };
    var space: [max_modes]Vec = undefined;
    const vectors = try metric.basis(&space);

    // A unit impulse gives the direct term and all initial Norton currents.
    // On subsequent silent samples the voltage propagates by 2 K^-1 B - I.
    // Project those currents into each mode and read voltage at node 2.
    const direct = circuit.tick(1);
    var model = Model{ .direct = @floatCast(direct) };
    var bound = @abs(direct - @as(f64, model.direct));
    for (vectors) |u| {
        const charge = metric.inner(u, u, .capacitor);
        const loss = metric.inner(u, u, .resistor);
        const pole = charge - loss;
        var projection: f64 = 0;
        for (u, circuit.history) |v, h| projection += v * h;
        const gain = u[2] * projection;
        // Purely resistive or purely capacitive modes are algebraic. They
        // have no observable tail and must not form +/-1 feedback loops.
        // Test the modal energies, not just the residue. A very slow RC
        // can have tiny impulse samples yet contribute unity gain at DC.
        if (@min(charge, loss) < 1e-24) {
            if (@abs(gain) > 1e-10) return error.PrecisionLoss;
            continue;
        }
        const mode = Mode{ .pole = @floatCast(pole), .gain = @floatCast(gain) };
        const gap = 1 - @abs(pole);
        const rounded_gap = 1 - @abs(@as(f64, mode.pole));
        if (gap <= 0 or rounded_gap <= 0) return error.PrecisionLoss;
        // Worst-case absolute transfer error on the unit circle from
        // quantizing this residue and pole to the Lab's f32 coefficients.
        bound += (@abs(gain - @as(f64, mode.gain)) + @abs(gain) * @abs(pole - @as(f64, mode.pole)) / gap) / rounded_gap;
        model.modes[model.count] = mode;
        model.count += 1;
    }
    if (!std.math.isFinite(bound) or bound > 0.001) return error.PrecisionLoss;
    return model;
}

/// The Lab reads decimal f32 literals. Use the same rate for playback or
/// export again to retune the time constants for a different sample rate.
pub fn protein(buf: []u8, parts: []const net.Part, rate: f64) ![]const u8 {
    const m = try reduce(parts, rate);
    var w = std.Io.Writer.fixed(buf);
    try w.print("protein effect Circuit RC\n# Fixed at {d} Hz. Export again after a sample rate change.\n", .{rate});
    try w.writeAll("# Nets 0 GND, 1 IN, 2 OUT. Values in ohms and farads.\n");
    for (parts, 1..) |p, i| {
        try w.print("# {c}{d} {d} {d} {d}\n", .{ @as(u8, if (p.kind == .resistor) 'R' else 'C'), i, p.a, p.b, p.value });
    }
    for (m.modes[0..m.count], 1..) |mode, i| {
        try w.print("rc{d} = in * {d} + prev(rc{d}) * {d}\n", .{ i, mode.gain, i, mode.pole });
    }
    try w.print("out = in * {d}", .{m.direct});
    for (1..m.count + 1) |i| try w.print(" + prev(rc{d})", .{i});
    try w.writeByte('\n');
    return w.buffered();
}

test "RC export handles a divider, limits memory and rejects an unrepresentable slow pole" {
    var board = [_]net.Part{
        .{ .kind = .resistor, .a = 1, .b = 2, .value = 10000 },
        .{ .kind = .resistor, .a = 0, .b = 2, .value = 10000 },
    };
    var buf: [4096]u8 = undefined;
    const text = try protein(&buf, &board, 48000);
    try std.testing.expect(std.mem.endsWith(u8, text, "out = in * 0.5\n"));
    try std.testing.expectError(error.WriteFailed, protein(buf[0..12], &board, 48000));
    board[0].value = 1e7;
    board[1].kind = .capacitor;
    board[1].value = 0.01;
    try std.testing.expectError(error.PrecisionLoss, protein(&buf, &board, 48000));
}

test "charge divider has no spurious unity feedback loop" {
    const caps = [_]net.Part{
        .{ .kind = .capacitor, .a = 1, .b = 2, .value = 100e-9 },
        .{ .kind = .capacitor, .a = 2, .b = 0, .value = 33e-9 },
    };
    const model = try reduce(&caps, 48000);
    try std.testing.expectEqual(@as(usize, 0), model.count);
    try std.testing.expectApproxEqAbs(100.0 / 133.0, model.direct, 1e-6);
}
