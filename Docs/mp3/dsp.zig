//! Reference code for Docs/MP3.md, as it was handed in, with the changes that
//! Zig 0.17.1 needs. It is not part of the build. Read the review there first.

const std = @import("std");

pub const Vec8 = @Vector(8, f32);

/// Precomputed |x|^(4/3) lookup table for requantization (max |is| = 8206).
pub const POW43_LUT: [8207]f32 = blk: {
    @setEvalBranchQuota(2_000_000);
    var lut: [8207]f32 = undefined;
    for (0..8207) |i| {
        const f: f64 = @floatFromInt(i);
        lut[i] = @floatCast(std.math.pow(f64, f, 4.0 / 3.0));
    }
    break :blk lut;
};

/// ISO 11172-3 Antialiasing butterfly coefficients (cs, ca)
const AA_CS: Vec8 = .{
    0.85749293, 0.88174200, 0.94962865, 0.98331459,
    0.99551782, 0.99916056, 0.99989920, 0.99999316,
};
const AA_CA: Vec8 = .{
    -0.51449576, -0.47173197, -0.31337745, -0.18191320,
    -0.09457419, -0.04096558, -0.01419857, -0.00369997,
};

/// Persistent zero-allocation decoder state (64-byte aligned for AVX/NEON).
pub const Mp3Decoder = struct {
    // Bit reservoir (raw compressed main_data across frames)
    reservoir: [4096]u8 align(64) = @splat(0),
    reservoir_len: usize = 0,

    // Scratch buffers for current granule
    is_buf: [576]i16 align(64) = @splat(0),
    xr: [2][576]f32 align(64) = @splat(@splat(0.0)),

    // IMDCT overlap-add tails: [channel][32 subbands][18 samples]
    overlap: [2][32][18]f32 align(64) = std.mem.zeroes([2][32][18]f32),

    // Polyphase synthesis FIFO: [channel][1024 samples]
    synth_v: [2][1024]f32 align(64) = std.mem.zeroes([2][1024]f32),
    synth_pos: [2]usize = .{ 0, 0 },
};

/// SIMD Mid/Side stereo decode over 576 frequency lines (72 vector iterations).
pub fn decodeMidSideStereo(left: *[576]f32, right: *[576]f32) void {
    const inv_sqrt2: Vec8 = @splat(0.7071067811865475);
    var i: usize = 0;
    while (i < 576) : (i += 8) {
        const m: Vec8 = left[i..][0..8].*;
        const s: Vec8 = right[i..][0..8].*;
        left[i..][0..8].* = (m + s) * inv_sqrt2;
        right[i..][0..8].* = (m - s) * inv_sqrt2;
    }
}

/// SIMD Antialiasing butterflies across all 31 subband boundaries (long blocks).
pub fn antialiasLongBlock(xr: *[576]f32) void {
    const rev_mask = [8]i32{ 7, 6, 5, 4, 3, 2, 1, 0 };

    for (1..32) |sb| {
        const base = sb * 18;
        // Load 8 samples below boundary in reverse order: [base-1, base-2, ..., base-8]
        const raw_lo: Vec8 = xr[base - 8 ..][0..8].*;
        const lo = @shuffle(f32, raw_lo, undefined, rev_mask);
        // Load 8 samples above boundary: [base+0, base+1, ..., base+7]
        const hi: Vec8 = xr[base..][0..8].*;

        const new_lo = @mulAdd(Vec8, lo, AA_CS, -(hi * AA_CA));
        const new_hi = @mulAdd(Vec8, hi, AA_CS, lo * AA_CA);

        xr[base - 8 ..][0..8].* = @shuffle(f32, new_lo, undefined, rev_mask);
        xr[base..][0..8].* = new_hi;
    }
}

/// SIMD Polyphase Synthesis Windowing: produces 32 PCM samples from the 1024-sample
/// FIFO `v` using the 512-tap synthesis window `win_d` (reordered for contiguous access).
pub fn polyphaseWindow32(
    v: *const [1024]f32,
    v_offset: usize,
    win_d: *const [512]f32,
    pcm_out: *[32]f32,
) void {
    // Process 32 output samples in 4 chunks of 8 lanes
    var chunk: usize = 0;
    while (chunk < 32) : (chunk += 8) {
        var acc: Vec8 = @splat(0.0);

        // 16 taps per output sample (8 even + 8 odd segments in the 1024-sample FIFO)
        for (0..8) |j| {
            const idx_even = (v_offset + j * 128 + chunk) & 1023;
            const idx_odd = (v_offset + j * 128 + 96 + chunk) & 1023;

            const v_even: Vec8 = v[idx_even..][0..8].*;
            const v_odd: Vec8 = v[idx_odd..][0..8].*;

            const d_even: Vec8 = win_d[j * 64 + chunk ..][0..8].*;
            const d_odd: Vec8 = win_d[j * 64 + 32 + chunk ..][0..8].*;

            acc = @mulAdd(Vec8, v_even, d_even, acc);
            acc = @mulAdd(Vec8, v_odd, d_odd, acc);
        }

        pcm_out[chunk..][0..8].* = acc;
    }
}
