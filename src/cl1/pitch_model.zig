//! CL1 Pitch inference, adapted from CL1's music/pitch_model.zig.
//! The 290 posterior classes cover MIDI 24..96 in quarter semitones
//! plus an unvoiced class. Model and code licenses are in LICENSE.txt.
const std = @import("std");
const pitch = @import("pitch.zig");
const model = @import("model.zig");

pub const lags = 256;
pub const features = lags + 4;
pub const classes = 290;
pub const unvoiced = classes - 1;

/// Features of the frame centred on sample `centre` of 16 kHz audio.
/// `previous` is the log level of the frame before, updated here.
fn describe(x: []const f32, centre: usize, previous: *?f32, r: *pitch.Lags, out: *[features]f32) void {
    var buf: [pitch.window]f32 = undefined;
    const valid = pitch.correlate(x, centre, r, &buf);
    // Logarithmically spaced periods from the highest note to the lowest.
    for (out[0..lags], 0..) |*v, k| {
        const note = @as(f64, pitch.highest) - @as(f64, @floatFromInt(k)) * (pitch.highest - pitch.lowest) / (lags - 1);
        const lag = pitch.period(note);
        const d: usize = @intFromFloat(lag);
        const part: f32 = @floatCast(lag - @floor(lag));
        v.* = r[d] + part * (r[d + 1] - r[d]);
    }
    var power: f64 = 0;
    var crossings: usize = 0;
    for (buf, 0..) |v, i| {
        power += @as(f64, v) * v;
        if (i > 0) crossings += @intFromBool((v < 0) != (buf[i - 1] < 0));
    }
    const level: f32 = @floatCast(std.math.log10(@max(1e-6, @sqrt(power / pitch.window))));
    out[lags] = level;
    out[lags + 1] = level - (previous.* orelse level);
    out[lags + 2] = @as(f32, @floatFromInt(crossings)) / pitch.window;
    out[lags + 3] = valid;
    previous.* = level;
}

/// What one frame's posterior says.
pub const Estimate = struct {
    /// Fractional MIDI note; zero when unvoiced.
    pitch: f32,
    voiced: f32,
    /// Probability within two bins of the chosen one.
    mass: f32,
    /// Normalized entropy of the posterior.
    entropy: f32,
    /// Probability an octave away, the runner-up to watch.
    octave: f32,
    level: f32,

    pub fn frame(e: Estimate) pitch.Frame {
        return .{ .pitch = e.pitch, .confidence = if (e.pitch > 0) e.voiced else 0, .level = e.level };
    }
};

fn around(p: []const f32, bin: usize) struct { mass: f32, centre: f32 } {
    const lo = bin -| 2;
    const hi = @min(unvoiced, bin + 3);
    var mass: f32 = 0;
    var weighted: f32 = 0;
    for (lo..hi) |i| {
        mass += p[i];
        weighted += p[i] * @as(f32, @floatFromInt(i));
    }
    return .{ .mass = mass, .centre = if (mass > 0) weighted / mass else @floatFromInt(bin) };
}

/// Decodes one row of logits. Only the bins beside the peak are averaged: a
/// mean over the whole posterior can land between two octaves.
pub fn decode(logits: []const f32, level: f32) Estimate {
    var p: [classes]f32 = undefined;
    var peak: f32 = logits[0];
    for (logits) |v| peak = @max(peak, v);
    var sum: f32 = 0;
    for (&p, logits) |*v, l| {
        v.* = @exp(l - peak);
        sum += v.*;
    }
    var entropy: f32 = 0;
    var best: usize = 0;
    for (&p, 0..) |*v, i| {
        v.* /= sum;
        if (v.* > 0) entropy -= v.* * @log(v.*);
        if (i < unvoiced and v.* > p[best]) best = i;
    }
    const local = around(&p, best);
    var octave: f32 = 0;
    if (best >= 48) octave = around(&p, best - 48).mass;
    if (best + 48 < unvoiced) octave = @max(octave, around(&p, best + 48).mass);
    const voiced = 1 - p[unvoiced];
    const pitched = voiced >= 0.5 and local.mass >= 0.15;
    return .{
        .pitch = if (pitched) pitch.lowest + local.centre / 4 else 0,
        .voiced = voiced,
        .mass = local.mass,
        .entropy = entropy / @log(@as(f32, classes)),
        .octave = octave,
        .level = level,
    };
}

/// The neural decoder owns voicing and register. Trust the interpolated
/// period only when both estimates agree to within half a semitone.
pub fn refine(estimate: f32, peak: pitch.Frame) f32 {
    if (estimate > 0 and peak.pitch > 0 and peak.confidence >= 0.9 and @abs(estimate - peak.pitch) <= 0.5)
        return peak.pitch;
    return estimate;
}

test "correlation refines pitch without changing voicing or following octave jumps" {
    var peak = pitch.Frame{ .pitch = 60.07, .confidence = 0.96, .level = 0.1 };
    try std.testing.expectEqual(peak.pitch, refine(60, peak));
    try std.testing.expectEqual(@as(f32, 0), refine(0, peak));
    try std.testing.expectEqual(@as(f32, 72), refine(72, peak));
    peak.confidence = 0.3;
    try std.testing.expectEqual(@as(f32, 60), refine(60, peak));
}

/// A CL1 matrix and its trailing bias. The 1-D voice filters share
/// this layout when their taps are flattened oldest first. Accumulate
/// each output in input order, then add bias, matching CL1's FMA kernels.
pub fn Layer(comptime inputs: usize, comptime outputs: usize) type {
    return struct {
        const length = (inputs + 1) * outputs;
        params: *const [length]f32,

        pub fn take(cursor: *[]const f32) @This() {
            const params = cursor.*[0..length];
            cursor.* = cursor.*[length..];
            return .{ .params = params };
        }

        pub fn run(self: @This(), x: *const [inputs]f32) [outputs]f32 {
            var out: [outputs]f32 = @splat(0);
            const V = @Vector(8, f32);
            for (x, 0..) |value, i| {
                const row = self.params[i * outputs ..][0..outputs];
                var j: usize = 0;
                while (j + 8 <= outputs) : (j += 8) {
                    const acc: V = out[j..][0..8].*;
                    out[j..][0..8].* = @mulAdd(V, @splat(value), row[j..][0..8].*, acc);
                }
                while (j < outputs) : (j += 1) out[j] = @mulAdd(f32, value, row[j], out[j]);
            }
            for (&out, self.params[inputs * outputs ..]) |*v, bias| v.* += bias;
            return out;
        }
    };
}

/// Retain the raw posterior for Voice. Only the performance pitch
/// benefits from the interpolated period if it agrees with the model.
pub fn track(alloc: std.mem.Allocator, x: []const f32, frames: []pitch.Frame, watch: model.Watch) ![]Estimate {
    std.debug.assert(frames.len == pitch.frameCount(x.len));
    const params = try model.load(alloc, .pitch);
    defer alloc.free(params);
    var cursor: []const f32 = params[2 * features ..];
    const first = Layer(features, 128).take(&cursor);
    const second = Layer(128, 96).take(&cursor);
    const last = Layer(96, classes).take(&cursor);
    std.debug.assert(cursor.len == 0);
    const out = try alloc.alloc(Estimate, frames.len);
    errdefer alloc.free(out);
    var previous: ?f32 = null;
    for (out, frames, 0..) |*estimate, *frame, i| {
        if (i % 32 == 0) try watch.pass(i, frames.len);
        const centre = i * pitch.hop;
        var row: [features]f32 = undefined;
        var r: pitch.Lags = undefined;
        describe(x, centre, &previous, &r, &row);
        for (&row, params[0..features], params[features..][0..features]) |*v, mean, scale| v.* = (v.* - mean) * scale;
        var h = first.run(&row);
        for (&h) |*v| v.* = @max(0, v.*);
        var z = second.run(&h);
        for (&z) |*v| v.* = @max(0, v.*);
        const logits = last.run(&z);
        estimate.* = decode(&logits, pitch.levelAt(x, centre));
        frame.* = estimate.frame();
        if (frame.pitch > 0) frame.pitch = refine(frame.pitch, pitch.peak(&r, frame.level, .{}));
    }
    return out;
}
