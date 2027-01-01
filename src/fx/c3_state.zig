//! C3 dynamic junction model. All time constants are in seconds.
//! Channel charge is local. The power rail and temperature are shared.
const std = @import("std");
pub const Pair = @Vector(2, f32);
pub const Amounts = struct {
    memory: f32 = 0,
    sag: f32 = 0,
    heat: f32 = 0,

    pub fn init(memory: f32, sag: f32, heat: f32) Amounts {
        return .{ .memory = unit(memory), .sag = unit(sag), .heat = unit(heat) };
    }
    fn unit(x: f32) f32 {
        return if (std.math.isFinite(x)) std.math.clamp(x, 0, 1) else 0;
    }
};

pub const Times = struct {
    pub const capacitor = 0.012;
    pub const attack = 0.008;
    pub const release = 0.165;
    pub const thermal = 2.4;
};
pub const Rates = struct {
    charge: f64,
    attack: f64,
    release: f64,
    thermal: f64,

    pub fn init(rate: f64) Rates {
        const hz = if (rate >= 8000 and rate <= 1536000) rate else 96000;
        return .{ .charge = coefficient(hz, Times.capacitor), .attack = coefficient(hz, Times.attack), .release = coefficient(hz, Times.release), .thermal = coefficient(hz, Times.thermal) };
    }
    fn coefficient(rate: f64, tau: f64) f64 {
        return 1 - @exp(-1 / (rate * tau));
    }
};

pub const State = struct {
    charge: [2]f64 = @splat(0),
    rail: f64 = 0,
    heat: f64 = 0,

    pub fn reset(s: *State) void {
        s.* = .{};
    }
    fn track(old: f64, target: f64, k: f64) f64 {
        const value = old + (target - old) * k;
        return if (@abs(value) < 1e-18) 0 else value;
    }
    // Use the same bounded drive estimate in simulation and in the rack.
    pub fn advance(s: *State, r: Rates, x: Pair) void {
        var power: f64 = 0;
        inline for (0..2) |i| {
            const u = if (std.math.isFinite(x[i])) std.math.clamp(x[i], -1, 1) else 0;
            s.charge[i] = track(s.charge[i], u, r.charge);
            power += 0.5 * @as(f64, u) * u;
        }
        s.rail = track(s.rail, power, if (power > s.rail) r.attack else r.release);
        s.heat = track(s.heat, power, r.thermal);
    }
    /// Read the previous state first. This separates instantaneous transfer
    /// from the energy deposited by the current sample.
    pub fn response(s: State, curve: anytype, a: Amounts, x: Pair) Pair {
        const therm = a.heat * @as(f32, @floatCast(s.heat));
        const headroom = 1 - 0.46 * a.sag * @as(f32, @floatCast(s.rail)) - 0.18 * therm;
        const gain = 1 + 0.20 * therm;
        var out: Pair = undefined;
        inline for (0..2) |i| {
            const coupled = x[i] - 0.90 * a.memory * @as(f32, @floatCast(s.charge[i]));
            out[i] = headroom * curve.sample(coupled * gain / headroom);
        }
        return out;
    }
    pub fn tick(s: *State, r: Rates, curve: anytype, a: Amounts, x: Pair) Pair {
        const y = s.response(curve, a, x);
        s.advance(r, x);
        return y;
    }
};

test "C3 analytical charge and recovery across sample rates" {
    for ([_]usize{ 44100, 48000, 96000, 192000 }) |hz| {
        const r = Rates.init(@floatFromInt(hz));
        var s = State{};
        for (0..hz) |_| s.advance(r, .{ 1, 0 });
        try std.testing.expectApproxEqAbs(@as(f64, 1), s.charge[0], 1e-9);
        try std.testing.expectEqual(@as(f64, 0), s.charge[1]);
        try std.testing.expectApproxEqAbs(@as(f64, 0.5), s.rail, 1e-9);
        try std.testing.expectApproxEqAbs(0.5 * (1 - @exp(-1.0 / Times.thermal)), s.heat, 1e-9);
        const hot = s;
        for (0..hz / 10) |_| s.advance(r, .{ 0, 0 });
        try std.testing.expectApproxEqAbs(hot.charge[0] * @exp(-0.1 / Times.capacitor), s.charge[0], 1e-9);
        try std.testing.expectApproxEqAbs(hot.rail * @exp(-0.1 / Times.release), s.rail, 1e-9);
        try std.testing.expectApproxEqAbs(hot.heat * @exp(-0.1 / Times.thermal), s.heat, 1e-9);
        s.reset();
        try std.testing.expectEqual(State{}, s);
    }
}

test "C3 same input reveals charge polarity and different recovery times" {
    const probe = struct {
        fn sample(_: @This(), x: f32) f32 {
            return std.math.tanh(2 * x);
        }
    }{};
    const r = Rates.init(48000);
    var history = State{};
    for (0..96000) |_| history.advance(r, .{ 0.8, -0.8 });
    const x = Pair{ 0.45, 0.45 };
    const stock = history.response(probe, .{}, x);
    const cap = history.response(probe, .{ .memory = 1 }, x);
    try std.testing.expect(cap[0] < stock[0] and cap[1] > stock[1]);
    const loaded = history.response(probe, .{ .sag = 1 }, x);
    try std.testing.expect(loaded[0] == loaded[1] and loaded[0] < stock[0]);
    for (0..48000) |_| history.advance(r, @splat(0));
    try std.testing.expectApproxEqAbs(stock[0], history.response(probe, .{ .memory = 1 }, x)[0], 1e-6);
    try std.testing.expectApproxEqAbs(stock[0], history.response(probe, .{ .sag = 1 }, x)[0], 0.001);
    try std.testing.expect(@abs(stock[0] - history.response(probe, .{ .heat = 1 }, x)[0]) > 0.001);
}
