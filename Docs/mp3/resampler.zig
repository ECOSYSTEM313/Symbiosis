//! Reference code for Docs/MP3.md, as it was handed in, with the changes that
//! Zig 0.17.1 needs. It is not part of the build. Read the review there first.

const std = @import("std");

pub const Vec2 = @Vector(2, f32);

/// 4-point, 3rd-order Hermite (Catmull-Rom) interpolation for stereo L/R in lockstep.
/// `t` is the fractional offset in [0.0, 1.0) between `y0` and `y1`.
pub inline fn hermite4Stereo(ym1: Vec2, y0: Vec2, y1: Vec2, y2: Vec2, t: f32) Vec2 {
    const half: Vec2 = @splat(0.5);
    const tv: Vec2 = @splat(t);

    const c0 = y0;
    const c1 = (y1 - ym1) * half;
    const c2 = ym1 - (@as(Vec2, @splat(2.5)) * y0) + (@as(Vec2, @splat(2.0)) * y1) - (half * y2);
    const c3 = (half * (y2 - ym1)) + (@as(Vec2, @splat(1.5)) * (y0 - y1));

    // Horner's method: ((c3 * t + c2) * t + c1) * t + c0
    var acc = @mulAdd(Vec2, c3, tv, c2);
    acc = @mulAdd(Vec2, acc, tv, c1);
    return @mulAdd(Vec2, acc, tv, c0);
}

/// Zero-allocation bidirectional DJ deck resampler (pitch fader + jogwheel scratching).
pub const DeckResampler = struct {
    /// Fractional read cursor in source samples (f64 prevents drift over long tracks).
    pos: f64 = 0.0,
    /// Smoothed playback rate: 1.0 = normal, 0.0 = paused, -1.0 = reverse, +/-4.0 = fast scratch.
    current_rate: f64 = 1.0,
    target_rate: f64 = 1.0,
    /// One-pole smoothing coefficient for jogwheel / pitch fader inertia.
    rate_smooth_coeff: f64 = 0.004, // ~5 ms @ 48 kHz

    /// Configure smoothing time in milliseconds (e.g., 2–5 ms for snappy scratch, 15 ms for vinyl inertia).
    pub fn setSmoothingMs(self: *DeckResampler, ms: f64, sample_rate: f64) void {
        const clamped_ms = @max(ms, 0.1);
        const samples = (clamped_ms * 0.001) * sample_rate;
        self.rate_smooth_coeff = 1.0 - @exp(-1.0 / samples);
    }

    /// Set playback rate from a standard DJ pitch fader percentage (e.g., +6.0 -> 1.06, -8.0 -> 0.92).
    /// Also accounts for source vs. output sample rate mismatch (e.g., 44.1 kHz track on 48 kHz DAC).
    pub fn setPitchPercent(self: *DeckResampler, pitch_pct: f64, src_sr: f64, dst_sr: f64) void {
        const sr_ratio = src_sr / dst_sr;
        self.target_rate = (1.0 + pitch_pct * 0.01) * sr_ratio;
    }

    /// Directly set target rate (e.g., from jogwheel angular velocity or slip-mode spinback).
    pub fn setRate(self: *DeckResampler, rate: f64) void {
        self.target_rate = rate;
    }

    /// Instantaneously jump playhead (e.g., hot cue or beat jump).
    pub fn jumpTo(self: *DeckResampler, sample_pos: f64) void {
        self.pos = sample_pos;
    }

    /// Resample from a full-track (or pre-decoded) stereo planar buffer into `out_l` / `out_r`.
    /// Safely handles forward, reverse, paused, and out-of-bounds playhead positions.
    pub fn processBuffer(
        self: *DeckResampler,
        src_l: []const f32,
        src_r: []const f32,
        out_l: []f32,
        out_r: []f32,
    ) void {
        std.debug.assert(src_l.len == src_r.len);
        std.debug.assert(out_l.len == out_r.len);

        const len = src_l.len;
        if (len == 0) {
            @memset(out_l, 0.0);
            @memset(out_r, 0.0);
            return;
        }

        const len_f64: f64 = @floatFromInt(len);
        const smooth = self.rate_smooth_coeff;

        for (0..out_l.len) |i| {
            // Smooth rate per-sample to eliminate zipper noise on fast jogwheel moves
            self.current_rate += (self.target_rate - self.current_rate) * smooth;

            if (self.pos < 0.0 or self.pos >= len_f64) {
                out_l[i] = 0.0;
                out_r[i] = 0.0;
                self.pos += self.current_rate;
                continue;
            }

            const base_f = @floor(self.pos);
            const idx: usize = @intFromFloat(base_f);
            const frac: f32 = @floatCast(self.pos - base_f);

            var ym1: Vec2 = undefined;
            var y0: Vec2 = undefined;
            var y1: Vec2 = undefined;
            var y2: Vec2 = undefined;

            // Fast path: interior of track (no bounds checks)
            if (idx >= 1 and idx + 2 < len) {
                ym1 = .{ src_l[idx - 1], src_r[idx - 1] };
                y0 = .{ src_l[idx], src_r[idx] };
                y1 = .{ src_l[idx + 1], src_r[idx + 1] };
                y2 = .{ src_l[idx + 2], src_r[idx + 2] };
            } else {
                // Edge path: safely zero-pad beyond track start/end
                const s_idx: isize = @intCast(idx);
                ym1 = safeSample(src_l, src_r, s_idx - 1);
                y0 = safeSample(src_l, src_r, s_idx);
                y1 = safeSample(src_l, src_r, s_idx + 1);
                y2 = safeSample(src_l, src_r, s_idx + 2);
            }

            const res = hermite4Stereo(ym1, y0, y1, y2, frac);
            out_l[i] = res[0];
            out_r[i] = res[1];

            self.pos += self.current_rate;
        }
    }
};

inline fn safeSample(src_l: []const f32, src_r: []const f32, idx: isize) Vec2 {
    if (idx < 0 or idx >= @as(isize, @intCast(src_l.len))) {
        return .{ 0.0, 0.0 };
    }
    const u: usize = @intCast(idx);
    return .{ src_l[u], src_r[u] };
}
