//! C4 Forge. Call prepare at the internal rate. Host supplies oversampling
//! and delay alignment. The dynamics detector is shared across stereo.
const std = @import("std");
const Pair = @Vector(2, f32);
pub const Mode = enum { tape, valve, diode, fold };
pub const Params = struct {
    mode: Mode = .tape,
    drive_db: f32 = 8,
    low_db: f32 = 0,
    mid_db: f32 = 0,
    high_db: f32 = 0,
    low_hz: f32 = 180,
    high_hz: f32 = 3800,
    bias: f32 = 0,
    memory: f32 = 0.3,
    protect: f32 = 0.5,
    bass_clean: f32 = 0.25,
    side_db: f32 = 0,
    ms: bool = false,
};
fn both(x: f32) Pair {
    return @splat(x);
}
fn pole(hz: f32, rate: f32) f32 {
    return 1 - @exp(-std.math.tau * hz / rate);
}
fn db(x: f32) f32 {
    return @exp2(x / 6.0206);
}
fn soft(x: f32) f32 {
    return x / @sqrt(1 + x * x);
}
fn shape(mode: Mode, x: f32) f32 {
    return switch (mode) {
        .tape => soft(x),
        .valve => soft(x * (if (x < 0) @as(f32, 0.72) else 1.28)),
        .diode => std.math.clamp(x, -0.78, 0.78),
        .fold => @sin(std.math.clamp(x, -6.28, 6.28)),
    };
}
fn matrix(x: Pair) Pair {
    return Pair{ x[0] + x[1], x[0] - x[1] } * both(0.70710678);
}
pub const State = struct {
    p: Params = .{},
    drive: [3]f32 = @splat(1),
    side: f32 = 1,
    lo: Pair = @splat(0),
    hi: Pair = @splat(0),
    dc: Pair = @splat(0),
    history: [3]Pair = @splat(@splat(0)),
    fast: f32 = 0,
    slow: f32 = 0,
    low_k: f32 = 0,
    high_k: f32 = 0,
    fast_k: f32 = 0,
    slow_k: f32 = 0,
    mem_k: f32 = 0,
    dc_k: f32 = 0,
    pub fn prepare(s: *State, p: Params, rate: f32) void {
        s.p = p;
        for (&s.drive, [_]f32{ p.low_db, p.mid_db, p.high_db }) |*g, x| g.* = db(p.drive_db + x);
        s.side = db(p.side_db);
        s.low_k = pole(p.low_hz, rate);
        s.high_k = pole(@min(rate * 0.4, p.high_hz), rate);
        s.fast_k = pole(320, rate);
        s.slow_k = pole(6, rate);
        s.mem_k = pole(80, rate);
        s.dc_k = pole(7, rate);
    }
    pub fn tick(s: *State, in: Pair) Pair {
        const p = s.p;
        const peak = @max(@abs(in[0]), @abs(in[1]));
        s.fast += s.fast_k * (peak - s.fast);
        s.slow += s.slow_k * (peak - s.slow);
        const transient = std.math.clamp((s.fast - s.slow) / (0.02 + s.fast), 0, 1) * p.protect;
        s.lo += (in - s.lo) * both(s.low_k);
        s.hi += (in - s.hi) * both(s.high_k);
        var sum: Pair = @splat(0);
        for ([_]Pair{ s.lo, s.hi - s.lo, in - s.hi }, 0..) |band, i| {
            const x = if (p.ms) matrix(band) else band;
            const prev = if (p.ms) matrix(s.history[i]) else s.history[i];
            s.history[i] += (band - s.history[i]) * both(s.mem_k);
            var wet: Pair = undefined;
            inline for (0..2) |j| {
                const g = s.drive[i] * (if (p.ms and j == 1) s.side else 1);
                const z = g * x[j];
                const b = 0.55 * p.bias + 0.6 * p.memory * soft(prev[j] * g);
                wet[j] = (shape(p.mode, z + b) - shape(p.mode, b)) / @sqrt(@max(1, g));
            }
            const amt = (1 - transient) * (if (i == 0) 1 - p.bass_clean else 1);
            sum += band + ((if (p.ms) matrix(wet) else wet) - band) * both(amt);
        }
        s.dc += (sum - s.dc) * both(s.dc_k);
        return sum - s.dc;
    }
};
test "C4 Forge curves are distinct, finite and stereo independent" {
    var energies: [4]f32 = @splat(0);
    for (std.enums.values(Mode), 0..) |mode, j| {
        var s = State{};
        s.prepare(.{ .mode = mode, .drive_db = 22, .bias = 0.6, .memory = 1 }, 96000);
        for (0..8192) |i| {
            const v = s.tick(.{ @sin(@as(f32, @floatFromInt(i)) * 0.07) * 0.8, 0 });
            try std.testing.expect(v[1] == 0 and std.math.isFinite(v[0]));
            energies[j] += @abs(v[0]);
        }
        for (energies[0..j]) |other| try std.testing.expect(@abs(energies[j] - other) > 1);
    }
}

test "C4 Forge M/S preserves mono and Protect restores the leading edge" {
    for (std.enums.values(Mode)) |mode| {
        var raw = State{};
        var protected = State{};
        var p = Params{ .mode = mode, .ms = true, .side_db = 12, .drive_db = 30, .bias = -1, .memory = 1, .protect = 0 };
        raw.prepare(p, 88200);
        p.protect = 1;
        protected.prepare(p, 88200);
        const hit = both(0.95);
        const a = raw.tick(hit);
        const b = protected.tick(hit);
        try std.testing.expect(@abs(b[0] - hit[0]) < @abs(a[0] - hit[0]));
        for (0..4096) |i| {
            const x = both(@sin(@as(f32, @floatFromInt(i)) * 0.055));
            const y = protected.tick(x);
            try std.testing.expect(y[0] == y[1] and std.math.isFinite(y[0]));
        }
    }
}
