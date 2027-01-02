//! Fixed series/parallel wave digital trees. All voltages use the passive
//! sign convention, with current entering each element's positive terminal.
//! a = v + R i goes into a port, b = v - R i comes back. For each sample
//! collect reflected waves from the leaves first, then scatter the incident
//! wave down from a single root. No arbitrary netlist reduction is implied.
const std = @import("std");
const diode = @import("diode_bench.zig");
pub const DiodePair = diode.DiodePair;

fn positive(x: f64) !f64 {
    if (!std.math.isFinite(x) or x <= 0) return error.InvalidValue;
    return x;
}

/// The completed wave pair is retained for probes. In particular, the
/// capacitor's next reflected wave alone is not its terminal voltage.
const Waves = struct {
    r: f64,
    a: f64 = 0,
    b: f64 = 0,

    fn voltage(w: Waves) f64 {
        return 0.5 * (w.a + w.b);
    }
    fn current(w: Waves) f64 {
        return 0.5 * (w.a - w.b) / w.r;
    }
};

const Kind = enum { resistor, source, capacitor, inductor };
pub const Resistor = Leaf(.resistor);
pub const ResistiveVoltageSource = Leaf(.source);
pub const Capacitor = Leaf(.capacitor);
pub const Inductor = Leaf(.inductor);

fn Leaf(comptime kind: Kind) type {
    return struct {
        const Self = @This();
        port: Waves,
        source: if (kind == .source) f64 else void = if (kind == .source) 0 else {},

        /// Resistive ports take ohms. Reactive ports take farads or henries
        /// and the actual processing rate in Hz.
        pub const init = if (kind == .capacitor or kind == .inductor) reactive else resistive;

        fn resistive(r: f64) !Self {
            return .{ .port = .{ .r = try positive(r) } };
        }
        fn reactive(value: f64, rate: f64) !Self {
            _ = try positive(value);
            _ = try positive(rate);
            const z = 2 * value * rate;
            return resistive(if (kind == .capacitor) 1 / z else z);
        }
        pub fn portR(s: *const Self) f64 {
            return s.port.r;
        }
        pub fn setVoltage(s: *Self, volts: f64) void {
            if (kind != .source) @compileError("setVoltage requires a resistive voltage source");
            s.source = volts;
        }
        pub fn reflected(s: *const Self) f64 {
            // The bilinear impedances of C and L give +z^-1 and -z^-1.
            return switch (kind) {
                .resistor => 0,
                .source => s.source,
                .capacitor => s.port.a,
                .inductor => -s.port.a,
            };
        }
        pub fn incident(s: *Self, a: f64) void {
            s.port.b = s.reflected();
            s.port.a = a;
        }
        pub fn voltage(s: *const Self) f64 {
            return s.port.voltage();
        }
        pub fn current(s: *const Self) f64 {
            return s.port.current();
        }
    };
}

pub fn SeriesAdaptor(comptime Left: type, comptime Right: type) type {
    return Adaptor(.series, Left, Right);
}
pub fn ParallelAdaptor(comptime Left: type, comptime Right: type) type {
    return Adaptor(.parallel, Left, Right);
}

const Connection = enum { series, parallel };
fn Adaptor(comptime connection: Connection, comptime Left: type, comptime Right: type) type {
    return struct {
        const Self = @This();
        left: Left,
        right: Right,
        port: Waves,
        weight_l: f64,
        weight_r: f64,
        b_l: f64 = 0,
        b_r: f64 = 0,

        pub fn init(left: Left, right: Right) !Self {
            const l = try positive(left.portR());
            const r = try positive(right.portR());
            const sum = try positive(l + r);
            // Parallel conductance fractions are the opposite resistance
            // fractions. Multiply after dividing to avoid the product Rl Rr.
            return .{
                .left = left,
                .right = right,
                .port = .{ .r = if (connection == .series) sum else try positive(l * (r / sum)) },
                .weight_l = if (connection == .series) l / sum else r / sum,
                .weight_r = if (connection == .series) r / sum else l / sum,
            };
        }
        pub fn portR(s: *const Self) f64 {
            return s.port.r;
        }
        pub fn reflected(s: *Self) f64 {
            s.b_l = s.left.reflected();
            s.b_r = s.right.reflected();
            return switch (connection) {
                .series => s.b_l + s.b_r,
                .parallel => s.weight_l * s.b_l + s.weight_r * s.b_r,
            };
        }
        pub fn incident(s: *Self, a: f64) void {
            s.port.a = a;
            switch (connection) {
                .series => {
                    // Same current in both children. Positive child voltage
                    // drops add in the direction of the parent's voltage.
                    s.port.b = s.b_l + s.b_r;
                    const diff = a - s.port.b;
                    s.left.incident(s.b_l + s.weight_l * diff);
                    s.right.incident(s.b_r + s.weight_r * diff);
                },
                .parallel => {
                    // Twice the common voltage is a+b at all three ports.
                    s.port.b = s.weight_l * s.b_l + s.weight_r * s.b_r;
                    const twice = a + s.port.b;
                    s.left.incident(twice - s.b_l);
                    s.right.incident(twice - s.b_r);
                },
            }
        }
        pub fn voltage(s: *const Self) f64 {
            return s.port.voltage();
        }
        pub fn current(s: *const Self) f64 {
            return s.port.current();
        }
    };
}

/// Drive an adapted tree from an ideal voltage source, a + b = 2 Vin.
pub fn drive(tree: anytype, volts: f64) void {
    const b = tree.reflected();
    tree.incident(2 * volts - b);
}

/// Connect the shared antiparallel Shockley termination. If the solve
/// fails, no incident wave reaches any energy storage element.
pub fn terminate(tree: anytype, pair: DiodePair) !diode.Solution {
    const a = tree.reflected();
    const result = try pair.solve(a, tree.portR());
    tree.incident(result.reflected(a));
    return result;
}

/// Vin -- C -- out -- R -- ground. Read the voltage across the shunt R.
/// This independent reference path uses no nodal solver or coefficient table.
pub const HighPass = struct {
    const Branch = SeriesAdaptor(Capacitor, Resistor);
    branch: Branch,

    pub fn init(r: f64, c: f64, rate: f64) !HighPass {
        return .{ .branch = try Branch.init(try Capacitor.init(c, rate), try Resistor.init(r)) };
    }
    pub fn tick(self: *HighPass, vin: f64) f64 {
        drive(&self.branch, vin);
        return self.branch.right.voltage();
    }
};

const testing = std.testing;
test "WDF high pass agrees sample by sample with an independent nodal RC solve" {
    const network = @import("network.zig");
    const parts = [_]network.Part{
        .{ .kind = .capacitor, .a = 1, .b = 2, .value = 100e-9 },
        .{ .kind = .resistor, .a = 2, .b = 0, .value = 68000 },
    };
    for ([_]f64{ 22050, 44100, 48000, 96000, 192000 }) |rate| {
        var ref = try network.compile(&parts, rate);
        var hp = try HighPass.init(68000, 100e-9, rate);
        for (0..8192) |i| {
            const vin = if (i < 512) 1 else if (i < 1024) 0 else @sin(std.math.tau * 1000 * @as(f64, @floatFromInt(i)) / rate);
            const out = hp.tick(vin);
            try testing.expectApproxEqAbs(ref.tick(vin), out, 2e-12);
            try testing.expectApproxEqAbs(vin, hp.branch.left.voltage() + out, 1e-13);
            try testing.expectApproxEqAbs(hp.branch.left.current(), hp.branch.right.current(), 1e-15);
        }
    }
}

test "WDF inductor series current follows trapezoidal RL response" {
    const r = 75.0;
    const l = 0.02;
    const rate = 48000.0;
    var rl = try SeriesAdaptor(Inductor, Resistor).init(try Inductor.init(l, rate), try Resistor.init(r));
    const z = 2 * rate * l;
    var prev: f64 = 0;
    var current: f64 = 0;
    for (0..2048) |i| {
        const x: f64 = if (i < 1500) 1 else -1;
        current = (x + prev + (z - r) * current) / (z + r);
        drive(&rl, x);
        try testing.expectApproxEqAbs(current, rl.current(), 1e-14);
        try testing.expectApproxEqAbs(r * current, rl.right.voltage(), 1e-12);
        try testing.expectApproxEqAbs(x - r * current, rl.left.voltage(), 1e-12);
        prev = x;
    }
}

test "WDF nested adaptors satisfy branch voltage and current laws" {
    const Shunt = ParallelAdaptor(Resistor, Capacitor);
    const shunt = try Shunt.init(try Resistor.init(1000), try Capacitor.init(1e-6, 48000));
    var tree = try SeriesAdaptor(Resistor, Shunt).init(try Resistor.init(470), shunt);
    for (0..256) |i| {
        const input = @sin(@as(f64, @floatFromInt(i)) * 0.31);
        drive(&tree, input);
        try testing.expectApproxEqAbs(input, tree.left.voltage() + tree.right.voltage(), 1e-14);
        try testing.expectApproxEqAbs(tree.right.left.voltage(), tree.right.right.voltage(), 1e-14);
        try testing.expectApproxEqAbs(tree.left.current(), tree.right.left.current() + tree.right.right.current(), 1e-14);
    }
}

test "WDF resistive source and shunt C terminated by a diode pair agree with the clipper" {
    const p = diode.Params{};
    const rate = 48000.0;
    var direct = try diode.Circuit.init(p, rate, 1);
    const pair = try DiodePair.init(p.saturation, p.ideality, p.temperature_c);
    var tree = try ParallelAdaptor(ResistiveVoltageSource, Capacitor).init(
        try ResistiveVoltageSource.init(p.resistance),
        try Capacitor.init(p.capacitance, rate),
    );
    for (0..4096) |i| {
        const x = 2 * @sin(@as(f64, @floatFromInt(i)) * 0.43);
        tree.left.setVoltage(x);
        const solution = try terminate(&tree, pair);
        try testing.expectApproxEqAbs(try direct.tick(x), solution.voltage, 2e-12);
        try testing.expectApproxEqAbs(tree.voltage(), solution.voltage, 1e-14);
    }
}

test "WDF rejects invalid port impedances and sample rates" {
    for ([_]f64{ 0, -1, std.math.nan(f64), std.math.inf(f64) }) |bad| {
        try testing.expectError(error.InvalidValue, HighPass.init(bad, 1e-6, 48000));
        try testing.expectError(error.InvalidValue, HighPass.init(1000, bad, 48000));
        try testing.expectError(error.InvalidValue, Inductor.init(0.01, bad));
        try testing.expectError(error.InvalidValue, ResistiveVoltageSource.init(bad));
    }
}
