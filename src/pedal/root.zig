//! One Rust Dragon instance per State. The board owns the codec, clock, DMA,
//! cache maintenance and the handoff of stable controls to the audio owner.
const std = @import("std");
const Dragon = @import("tone").Pedal;
const Pair = @Vector(2, f32);

pub const rate = 48_000;
pub const max_frames = 64;
pub const latency = Dragon.behind(.{ .v = &.{} }, rate);

/// Copy one snapshot at a block boundary. EQ and OUT use tenths of a dB.
/// Non-exhaustive so a bad mode byte from the panel can be clamped safely.
pub const Mode = enum(u8) { overdrive, distortion, fuzz, _ };
pub const Controls = extern struct {
    mode: Mode = .overdrive,
    gain: u8 = 40,
    bass: i16 = 0,
    mid: i16 = 0,
    mid_hz: u16 = 800,
    treble: i16 = 0,
    sub: u8 = 0,
    wet: u8 = 100,
    output: i16 = -60,

    fn settings(c: Controls) Settings {
        const raw = [Dragon.info.params.len]i32{ @backingInt(c.mode), c.gain, c.bass, c.mid, c.mid_hz, c.treble, c.sub, c.output };
        var v: Settings = undefined;
        inline for (Dragon.info.params, 0..) |p, i| {
            v[i] = @floatFromInt(std.math.clamp(raw[i], p.min, p.max));
        }
        return v;
    }
};

const Settings = [Dragon.info.params.len]f32;
// Match the rack's power-of-two line. Its tap wraps by bit mask.
const history_size = std.math.ceilPowerOfTwo(usize, latency + 1 + 4) catch unreachable;

fn sample(x: f32) f32 {
    return if (std.math.isFinite(x)) std.math.clamp(x, -1, 1) else 0;
}

pub const State = struct {
    drive: Dragon = .{ .past = .{ .data = &.{} } },
    history: [history_size]Pair = @splat(@splat(0)),
    settings: ?Settings = null,
    wet: f32 = 0,

    pub fn reset(s: *State) void {
        s.* = .{};
    }

    /// In-place stereo. Rejected buffers and empty calls never advance state.
    /// On error the board must silence its known DMA region before submission.
    pub fn process(s: *State, interleaved: []f32, controls: Controls) error{InvalidBuffer}!void {
        if (interleaved.len > max_frames * 2 or interleaved.len % 2 != 0) return error.InvalidBuffer;
        if (interleaved.len == 0) return;
        const target = @as(f32, @floatFromInt(@min(controls.wet, 100))) * 0.01;
        if (s.settings == null) s.wet = target;
        const values = controls.settings();
        if (s.settings == null or !std.mem.eql(f32, &s.settings.?, &values)) {
            s.drive.begin(.{ .v = &values }, &.{ .rate = rate });
            s.settings = values;
        }
        // Bind only for the duration of this call. Copying a stopped State
        // cannot leave a pointer to another pedal's delay buffer.
        s.drive.past.data = &s.history;
        defer s.drive.past.data = &.{};
        var i: usize = 0;
        while (i < interleaved.len) : (i += 2) {
            const x: Pair = .{ sample(interleaved[i]), sample(interleaved[i + 1]) };
            const wet = s.drive.tick(x, @splat(0), 0);
            const dry = s.drive.dry(x);
            // Two milliseconds from dry to wet. Keep processing on dry so
            // switching back preserves both phase alignment and filter state.
            const step = 1000.0 / @as(f32, rate * 2);
            s.wet += std.math.clamp(target - s.wet, -step, step);
            const y = dry * @as(Pair, @splat(1 - s.wet)) + wet * @as(Pair, @splat(s.wet));
            interleaved[i] = sample(y[0]);
            interleaved[i + 1] = sample(y[1]);
        }
    }
};

/// Minimal C board adapter. Single owner, non-reentrant. Reset only between
/// buffers. An empty call accepts null pointers.
var board: State = .{};
export fn symbiosis_pedal_reset() void {
    board.reset();
}
export fn symbiosis_pedal_process(data: ?[*]f32, frames: u32, controls: ?*const Controls) c_int {
    if (frames == 0) return 0;
    if (frames > max_frames or data == null or controls == null) return -1;
    board.process(data.?[0 .. 2 * frames], controls.?.*) catch return -1;
    return 0;
}

const t = std.testing;

test "the pedal ABI and raw panel order match the rack" {
    try t.expectEqual(14, @sizeOf(Controls));
    try t.expectEqual(12, @offsetOf(Controls, "output"));
    const defaults = (Controls{}).settings();
    const names = [_][]const u8{ "TYPE", "GAIN", "BASS", "MID", "MID HZ", "TREBLE", "SUB", "OUT DB" };
    for (Dragon.info.params, names, defaults) |p, name, v| {
        try t.expectEqualStrings(name, p.name);
        try t.expectEqual(@as(f32, @floatFromInt(p.initial)), v);
    }
    const extreme = Controls{ .mode = @fromBackingInt(@intCast(255)), .gain = 180, .bass = -1000, .mid = 999, .mid_hz = 0, .treble = -210, .sub = 42, .output = 5000 };
    try t.expectEqual(Settings{ 2, 100, -150, 150, 200, -150, 1, 120 }, extreme.settings());
}

test "Rust Dragon renders the same stereo samples through both hosts in every mode" {
    for ([_]Mode{ .overdrive, .distortion, .fuzz }) |mode| {
        const controls = Controls{ .mode = mode, .gain = 46, .bass = 50, .mid = -20, .mid_hz = 1200, .treble = 10, .output = -100 };
        const rack_settings = controls.settings();
        var rack = try Dragon.init(t.allocator, rate);
        defer rack.deinit(t.allocator);
        rack.begin(.{ .v = &rack_settings }, &.{ .rate = rate });
        var pedal: State = .{};
        var rng = std.Random.DefaultPrng.init(3);
        var audible = false;
        for ([_]usize{ 1, 64, 31, 17, 64, 8 }) |n| {
            var samples: [max_frames * 2]f32 = undefined;
            for (samples[0 .. n * 2]) |*x| x.* = rng.random().float(f32) - 0.5;
            const original = samples;
            try pedal.process(samples[0 .. n * 2], controls);
            for (0..n) |i| {
                const expected = rack.tick(.{ original[2 * i], original[2 * i + 1] }, @splat(0), 0);
                try t.expectEqual(sample(expected[0]), samples[2 * i]);
                try t.expectEqual(sample(expected[1]), samples[2 * i + 1]);
                audible = audible or @abs(samples[2 * i]) > 0.01;
            }
        }
        try t.expect(audible);
    }
}

test "dry matches the 15-frame rack delay and reset clears both channels" {
    try t.expectEqual(15, latency);
    var pedal: State = .{};
    const controls = Controls{ .wet = 0 };
    var samples: [64]f32 = @splat(0);
    samples[0] = 1;
    samples[1] = -0.5;
    try pedal.process(samples[0..10], controls);
    try t.expectError(error.InvalidBuffer, pedal.process(samples[0..1], controls));
    try pedal.process(samples[10..], controls);
    for (samples, 0..) |x, i| try t.expectEqual(@as(f32, switch (i) {
        30 => 1,
        31 => -0.5,
        else => 0,
    }), x);
    pedal.reset();
    @memset(&samples, 0);
    try pedal.process(&samples, .{});
    for (samples) |x| try t.expectEqual(0, x);
}

test "a copied pedal owns its history and the wet ramp spans block boundaries" {
    var pedal: State = .{};
    var pulse = [_]f32{ 0.5, -0.25 };
    try pedal.process(&pulse, .{ .wet = 0 });
    try t.expectEqual(0, pedal.drive.past.data.len);
    var copy = pedal;
    var a: [192]f32 = @splat(0);
    var b = a;
    try pedal.process(a[0..128], .{});
    try t.expectApproxEqAbs(@as(f32, 2.0 / 3.0), pedal.wet, 0.00001);
    try pedal.process(a[128..], .{});
    try t.expectApproxEqAbs(@as(f32, 1), pedal.wet, 0.00001);
    try copy.process(b[0..40], .{});
    try copy.process(b[40..104], .{});
    try copy.process(b[104..], .{});
    try t.expectEqualSlices(f32, &a, &b);
}

test "C boundary rejects invalid spans and sanitizes samples before they reach the filters" {
    symbiosis_pedal_reset();
    defer symbiosis_pedal_reset();
    const controls = Controls{ .mode = .fuzz, .output = 120, .wet = 255 };
    var samples: [max_frames * 2 + 2]f32 = @splat(0.125);
    try t.expectEqual(0, symbiosis_pedal_process(null, 0, null));
    try t.expectEqual(-1, symbiosis_pedal_process(null, 1, &controls));
    try t.expectEqual(-1, symbiosis_pedal_process(&samples, 1, null));
    try t.expectEqual(-1, symbiosis_pedal_process(&samples, std.math.maxInt(u32), &controls));
    try t.expectError(error.InvalidBuffer, board.process(&samples, controls));
    try t.expect(board.settings == null);
    for (samples) |x| try t.expectEqual(0.125, x);
    samples[0] = std.math.nan(f32);
    samples[1] = std.math.inf(f32);
    samples[2] = std.math.floatMax(f32);
    try t.expectEqual(0, symbiosis_pedal_process(&samples, max_frames, &controls));
    for (samples[0 .. max_frames * 2]) |x| try t.expect(std.math.isFinite(x) and @abs(x) <= 1);
    try t.expectEqual(0.125, samples[max_frames * 2]);
    try t.expectEqual(0.125, samples[max_frames * 2 + 1]);
}
