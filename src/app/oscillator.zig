//! Four bounded listening windows for a single oscillator. The caller owns
//! the verified physical route, its voltage limits and the wall-clock cutoff.
const std = @import("std");
const Tuner = @import("starling").Tuner;
const Oscillator = @This();

pub const State = enum(u8) {
    idle,
    zero,
    middle,
    octave,
    verify,
    success,
    silent,
    unstable,
    clipped,
    range,
    nonlinear,

    pub fn done(s: State) bool {
        return switch (s) {
            .idle, .zero, .middle, .octave, .verify => false,
            else => true,
        };
    }
};
pub const done = State.done;
pub const Fit = struct {
    /// Applied volts = scale * requested octaves above the root + offset.
    scale: f32 = 1,
    offset: f32 = 0,
    /// Absolute error measured at a separate corrected pitch.
    cents: f32 = 0,

    pub fn valid(f: Fit) bool {
        return f.scale >= 0.9 and f.scale <= 1.1 and @abs(f.offset) <= 0.05 and
            f.cents >= 0 and f.cents <= tolerance;
    }
};

const tolerance = 4;
const gate = 0.003;
const check = 0.25; // Three semitones above the root.

state: State = .idle,
result: Fit = .{},
detector: Tuner = undefined,
root_hz: f32 = 0,
settle: u32 = 0,
duration: u32 = 0,
elapsed: u32 = 0,
count: u32 = 0,
sum: f32 = 0,
low: f32 = std.math.inf(f32),
high: f32 = -std.math.inf(f32),
missed: bool = false,
audible: bool = false,
zero: f32 = 0,
middle: f32 = 0,
trial: Fit = .{},

pub fn start(o: *Oscillator, rate: f32, root: u7) void {
    if (!(rate >= 8000 and rate <= 384000) or root < 13 or root > 93) {
        o.* = .{ .state = .range };
        return;
    }
    o.* = .{
        .state = .zero,
        .detector = .init(rate),
        .root_hz = 440 * @exp2((@as(f32, @floatFromInt(root)) - 69) / 12),
        .settle = @intFromFloat(@ceil(rate * 0.40)),
        .duration = @intFromFloat(@ceil(rate * 0.65)),
    };
}

/// Supply one raw mono sample and return the voltage for this frame.
/// Keep the detector running through transitions. The first 400 ms allow
/// the return path, oscillator and the tuner's longest snapshot to settle.
pub fn step(o: *Oscillator, sample: f32) f32 {
    if (o.state == .idle or o.state.done()) return 0;
    if (!std.math.isFinite(sample) or @abs(sample) >= 0.999) {
        o.state = .clipped;
        return 0;
    }
    o.elapsed += 1;
    if (o.detector.push(sample, gate) and o.elapsed > o.settle) {
        if (o.detector.level >= gate) o.audible = true;
        if (o.detector.hz > 0 and o.detector.candidate > 0) {
            // Reject pitch movement even when smoothing could conceal it.
            const pitch = @log2(o.detector.candidate / o.root_hz);
            o.low = @min(o.low, pitch);
            o.high = @max(o.high, pitch);
            o.sum += pitch;
            o.count += 1;
        } else o.missed = true;
    }
    if (o.elapsed == o.duration) {
        o.state = o.finish();
        o.elapsed = 0;
        o.count = 0;
        o.sum = 0;
        o.low = std.math.inf(f32);
        o.high = -std.math.inf(f32);
        o.missed = false;
        o.audible = false;
    }
    return switch (o.state) {
        .middle => 0.5,
        .octave => 1,
        .verify => o.trial.scale * check + o.trial.offset,
        else => 0,
    };
}

fn finish(o: *Oscillator) State {
    if (!o.audible) return .silent;
    if (o.missed or o.count < 8 or (o.high - o.low) * 1200 > tolerance) return .unstable;
    const pitch = o.sum / @as(f32, @floatFromInt(o.count));
    switch (o.state) {
        .zero => {
            if (@abs(pitch) * 1200 > 45) return .range;
            o.zero = pitch;
            return .middle;
        },
        .middle => {
            // If the return is fixed, falling or far off scale, stop here
            // before asking the hardware for the full octave.
            const rise = pitch - o.zero;
            if (rise < 0.4 or rise > 0.6) return .range;
            o.middle = pitch;
            return .octave;
        },
        .octave => {
            const span = pitch - o.zero;
            if (span <= 0) return .range;
            o.trial = .{ .scale = 1 / span, .offset = -o.zero / span };
            if (!o.trial.valid()) return .range;
            if (@abs(o.middle - (pitch + o.zero) * 0.5) * 1200 > tolerance) return .nonlinear;
            return .verify;
        },
        .verify => {
            o.trial.cents = @abs(pitch - check) * 1200;
            if (!o.trial.valid()) return .nonlinear;
            o.result = o.trial;
            return .success;
        },
        else => unreachable,
    }
}

const Simulation = struct {
    root: u7 = 60,
    rate: f32 = 48000,
    scale: f32 = 1,
    offset: f32 = 0,
    delay: f32 = 0,
    saw: bool = false,
    flaw: enum { none, noise, vibrato, bowed, drift, fixed } = .none,

    fn run(s: Simulation, expected: State) !Fit {
        var o: Oscillator = undefined;
        o.start(s.rate, s.root);
        var applied: f32 = 0;
        var issued: f32 = 0;
        var pending: usize = 0;
        var phase: f32 = 0;
        var seed: u32 = 17;
        var frames: usize = 0;
        const root = 440 * @exp2((@as(f32, @floatFromInt(s.root)) - 69) / 12);
        while (!done(o.state)) : (frames += 1) {
            try std.testing.expect(frames < @as(usize, @intFromFloat(3 * s.rate)));
            if (pending > 0) pending -= 1 else applied = issued;
            var pitch = (applied - s.offset) / s.scale;
            switch (s.flaw) {
                .fixed => pitch = 0,
                .vibrato => pitch += 0.03 * @sin(std.math.tau * 6 * @as(f32, @floatFromInt(frames)) / s.rate),
                .bowed => pitch += 0.08 * applied * (1 - applied),
                .drift => if (o.state == .verify) {
                    pitch += 0.01;
                },
                else => {},
            }
            phase = @mod(phase + root * @exp2(pitch) / s.rate, 1);
            seed = seed *% 1664525 +% 1013904223;
            const noise = @as(f32, @floatFromInt(seed >> 16)) / 65536 - 0.5;
            const wave = if (s.saw) 2 * phase - 1 else @sin(std.math.tau * phase);
            const v = o.step(if (s.flaw == .noise) noise else 0.06 + 0.4 * wave + noise * 0.0001);
            try std.testing.expect(v >= 0 and v <= 1);
            if (v != issued) {
                issued = v;
                pending = @intFromFloat(@round(s.delay * s.rate));
            }
        }
        errdefer std.debug.print("root {d}, rate {d}, flaw {s}\n", .{ s.root, s.rate, @tagName(s.flaw) });
        try std.testing.expectEqual(expected, o.state);
        try std.testing.expectEqual(0, issued);
        try std.testing.expectEqual(0, o.step(0.5));
        if (expected != .success) try std.testing.expectEqual(Fit{}, o.result);
        return o.result;
    }
};

test "CV oscillator calibration recovers scale and offset through delayed audio and verifies a corrected pitch" {
    for ([_]Simulation{
        .{ .root = 13, .rate = 48000, .scale = 1.03, .offset = 0.012, .delay = 0.18 },
        .{ .root = 60, .rate = 44100, .scale = 0.955, .offset = -0.023, .delay = 0.072 },
        .{ .root = 93, .rate = 96000, .scale = 1.01, .offset = 0.01, .delay = 0.01 },
        .{ .root = 45, .rate = 192000, .scale = 0.98, .offset = 0.02, .delay = 0.09, .saw = true },
    }) |s| {
        const f = try s.run(.success);
        try std.testing.expectApproxEqAbs(s.scale, f.scale, 0.001);
        try std.testing.expectApproxEqAbs(s.offset, f.offset, 0.001);
        try std.testing.expect(f.valid() and f.cents < 1);
    }
}

test "CV oscillator calibration rejects noise, detuning, instability, wrong tracking and failed verification" {
    _ = try (Simulation{ .flaw = .noise }).run(.unstable);
    _ = try (Simulation{ .flaw = .vibrato }).run(.unstable);
    _ = try (Simulation{ .offset = 1.0 / 12.0 }).run(.range);
    _ = try (Simulation{ .flaw = .fixed }).run(.range);
    _ = try (Simulation{ .scale = 1.2 }).run(.range);
    _ = try (Simulation{ .flaw = .bowed }).run(.nonlinear);
    _ = try (Simulation{ .flaw = .drift }).run(.nonlinear);
}

test "CV oscillator calibration cuts off on silence, clipping and invalid settings" {
    var o: Oscillator = .{};
    try std.testing.expectEqual(0, o.step(0));
    o.start(48000, 60);
    for (0..48000) |_| try std.testing.expectEqual(0, o.step(0));
    try std.testing.expectEqual(State.silent, o.state);
    for ([_]f32{ -1, 1, std.math.nan(f32), std.math.inf(f32) }) |sample| {
        o.start(48000, 60);
        try std.testing.expectEqual(0, o.step(sample));
        try std.testing.expectEqual(State.clipped, o.state);
    }
    for ([_]f32{ 0, 1e9, std.math.nan(f32) }) |rate| {
        o.start(rate, 60);
        try std.testing.expectEqual(State.range, o.state);
    }
    for ([_]u7{ 0, 12, 94, 127 }) |root| {
        o.start(48000, root);
        try std.testing.expectEqual(State.range, o.state);
    }
    for ([_]Fit{ .{ .scale = std.math.nan(f32) }, .{ .scale = 0 }, .{ .scale = 1.2 }, .{ .offset = 0.08 }, .{ .offset = -0.08 }, .{ .cents = -1 }, .{ .cents = 4.1 }, .{ .cents = std.math.inf(f32) } }) |f| {
        try std.testing.expect(!f.valid());
    }
}
