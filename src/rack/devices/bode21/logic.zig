//! Clocked 16-cell CV generator and DC-coupled four-by-four switch.
//! Cell 1 is the least significant bit. Every cell reads the same previous word.
const std = @import("std");
const Params = [8]f32;
const Frame = [5]f32;

fn integer(comptime T: type, value: f32, min: f32, max: f32) T {
    return @intFromFloat(@round(std.math.clamp(value, min, max)));
}

fn next(word: u16, rule: u2, wrap: bool) u16 {
    var neighbors = (word << 1) ^ (word >> 1);
    if (wrap) neighbors ^= (word << 15) ^ (word >> 15);
    // 90 uses the neighbors only, 150 also includes the cell itself.
    return neighbors ^ switch (rule) {
        0 => @as(u16, 0),
        1 => word,
        else => word & 0x5555, // alternate 150 and 90, starting with tap 1
    };
}

fn tap(word: u16, position: f32) f32 {
    const shift: u4 = @intCast(integer(u8, position, 1, 16) - 1);
    return @floatFromInt((word >> shift) & 1);
}

pub const State = struct {
    word: u16 = 0,
    last_emitted: u16 = 0,
    // Count emitted steps including the seed. Saturate past the longest loop.
    count: u8 = 0,
    clock: bool = false,
    reset: bool = false,
    passing: bool = false,
    cv: f32 = 0,

    /// p = Rule, Seed, Edge, Tap A, Tap B, Span (semitones), Slew (ms), Loop.
    /// x = Clock, Reset, Inject, Hold. Output A, B, pitch, density and a
    /// single-sample Change pulse. The two gates follow the input pulse width.
    pub fn cells(self: *State, p: Params, x: Frame, rate: f32) Frame {
        const high = x[0] > 0.45;
        const rising = high and !self.clock;
        self.clock = high;
        const reset = x[1] > 0.45;
        const restart = reset and !self.reset;
        self.reset = reset;

        const before = self.last_emitted;
        if (restart) {
            self.count = 0;
            self.passing = false;
        }
        if (self.count == 0) self.word = integer(u16, p[1], 1, 65535);
        if (!high) self.passing = false;
        if (rising and x[3] <= 0.45) {
            self.passing = true;
            const length = integer(u8, p[7], 0, 64);
            // A closed 16-cell Rule 90 ring can die out even with a nonzero seed.
            // Keep the empty step, then restart on the following clock.
            if (self.word == 0 or (length != 0 and self.count >= length)) {
                self.word = integer(u16, p[1], 1, 65535);
                self.count = 0;
            }
            if (self.count != 0) {
                self.word = next(self.word, integer(u2, p[0], 0, 2), p[2] >= 0.5);
                if (x[2] > 0.45) self.word ^= 1;
            }
            self.count +|= 1;
            self.last_emitted = self.word;
        }

        const code: f32 = @floatFromInt(self.word & 255);
        const target = (code / 127.5 - 1) * p[5] / 12;
        const alpha = if (p[6] > 0) 1 - @exp(-1000 / (rate * p[6])) else 1;
        self.cv += alpha * (target - self.cv);
        return .{
            if (self.passing) tap(self.word, p[3]) else 0,
            if (self.passing) tap(self.word, p[4]) else 0,
            self.cv,
            @as(f32, @floatFromInt(@popCount(self.word))) / 16,
            if (before != self.last_emitted) 1 else 0,
        };
    }
};

/// p[0..4] are output masks (A=1, B=2, C=4, D=8), p[4..8] are row gains
/// in percent. Passive averaging keeps all four inputs within the original
/// headroom. Selecting a single source at 100% is a transparent connection.
pub fn matrix(p: Params, x: Frame) Frame {
    var y: Frame = @splat(0);
    for (0..4) |row| {
        const mask = integer(u4, p[row], 0, 15);
        if (mask == 0) continue;
        inline for (0..4) |i| {
            if ((mask & (1 << i)) != 0) y[row] += x[i];
        }
        y[row] *= p[row + 4] / (100 * @as(f32, @floatFromInt(@popCount(mask))));
    }
    return y;
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const defaults = Params{ 0, 1, 0, 1, 16, 12, 0, 0 };
const clock_high = Frame{ 1, 0, 0, 0, 0 };
const low: Frame = @splat(0);

test "BODE cells read both neighbors simultaneously and wrap only when selected" {
    try equal(2, next(1, 0, false));
    try equal(0x8002, next(1, 0, true));
    try equal(0x8003, next(1, 1, true));
    try equal(0x4001, next(0x8000, 0, true));
    try equal(0x4000, next(0x8000, 2, false));
    try equal(0x5555, next(0xffff, 2, true));
    try equal(0, next(0, 2, true));
}

test "BODE cells emit the seed first, gate taps, ignore held clocks and repeat exactly" {
    var s = State{};
    var p = defaults;
    p[2] = 1;
    p[7] = 3;
    for ([_]u16{ 1, 0x8002, 0x4004, 1, 0x8002, 0x4004 }) |word| {
        const idle = s.cells(p, low, 48000);
        try equal(0, idle[0] + idle[1] + idle[4]);
        const gate = s.cells(p, clock_high, 48000);
        try equal(word, s.word);
        try equal(@as(f32, if (word == 1) 1 else 0), gate[0]);
        try equal(@as(f32, if (word == 0x8002) 1 else 0), gate[1]);
        try equal(@as(f32, if (word == 1) 0.0625 else 0.125), gate[3]);
        try equal(1, gate[4]);
        const sustained = s.cells(p, clock_high, 48000);
        try equal(word, s.word);
        try equal(gate[0], sustained[0]);
        try equal(gate[1], sustained[1]);
        try equal(0, sustained[4]);
    }
}

test "BODE cells reset wins over injection, hold consumes the edge, extinction recovers" {
    var s = State{};
    _ = s.cells(defaults, clock_high, 48000);
    _ = s.cells(defaults, low, 48000);
    _ = s.cells(defaults, .{ 1, 0, 1, 0, 0 }, 48000);
    try equal(3, s.word);
    _ = s.cells(defaults, low, 48000);
    _ = s.cells(defaults, .{ 1, 1, 1, 0, 0 }, 48000);
    try equal(1, s.word);
    _ = s.cells(defaults, low, 48000);
    const held = s.cells(defaults, .{ 1, 0, 0, 1, 0 }, 48000);
    try equal(0, held[0]);
    _ = s.cells(defaults, clock_high, 48000);
    try equal(1, s.word);
    _ = s.cells(defaults, low, 48000);
    var p = defaults;
    p[1] = 65535;
    p[2] = 1;
    _ = s.cells(p, .{ 1, 1, 0, 0, 0 }, 48000);
    _ = s.cells(p, low, 48000);
    _ = s.cells(p, clock_high, 48000);
    try equal(0, s.word);
    _ = s.cells(p, low, 48000);
    _ = s.cells(p, clock_high, 48000);
    try equal(65535, s.word);
}

test "BODE cells slew follows a time constant independent of sample rate" {
    for ([_]usize{ 32000, 48000, 96000 }) |fs| {
        var s = State{};
        var p = defaults;
        p[1] = 255;
        p[6] = 10;
        for (0..fs / 100) |_| _ = s.cells(p, low, @floatFromInt(fs));
        try std.testing.expectApproxEqAbs(@as(f32, 1 - @exp(-1.0)), s.cv, 0.0001);
    }
}

test "BODE matrix covers all masks, independent row gains, fanout and mute" {
    const x = Frame{ 1, 2, 4, 8, -1 };
    try equal(Frame{ 1, 2, 4, 8, 0 }, matrix(.{ 1, 2, 4, 8, 100, 100, 100, 100 }, x));
    for (0..16) |i| {
        const mask: f32 = @floatFromInt(i);
        const y = matrix(.{ mask, mask, mask, mask, 100, 50, 25, 0 }, x);
        const avg = mask / @as(f32, @floatFromInt(@max(1, @popCount(i))));
        try std.testing.expectApproxEqAbs(avg, y[0], 0.00001);
        try equal(y[0] / 2, y[1]);
        try equal(y[0] / 4, y[2]);
        try expect(y[3] == 0 and y[4] == 0);
    }
}
