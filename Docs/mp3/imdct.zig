//! Reference code for Docs/MP3.md, as it was handed in, with the changes that
//! Zig 0.17.1 needs. It is not part of the build. Read the review there first.

const std = @import("std");

pub const Vec8 = @Vector(8, f32);

pub const BlockType = enum(u2) {
    normal = 0, // 36-pt long block
    start = 1, // 36-pt long -> short transition
    short = 2, // Three overlapped 12-pt short blocks
    stop = 3, // 36-pt short -> long transition
};

// ============================================================================
// Comptime ISO/IEC 11172-3 Basis & Window Tables
// ============================================================================

/// 36-point IMDCT cosine basis: cos(pi / 72 * (2i + 19) * (2k + 1))
const COS36: [36][18]f32 = blk: {
    @setEvalBranchQuota(100_000);
    var t: [36][18]f32 = undefined;
    for (0..36) |i| {
        for (0..18) |k| {
            const angle = (std.math.pi / 72.0) *
                @as(f64, @floatFromInt(2 * i + 19)) *
                @as(f64, @floatFromInt(2 * k + 1));
            t[i][k] = @floatCast(@cos(angle));
        }
    }
    break :blk t;
};

/// 12-point IMDCT cosine basis: cos(pi / 24 * (2i + 7) * (2k + 1))
const COS12: [12][6]f32 = blk: {
    @setEvalBranchQuota(20_000);
    var t: [12][6]f32 = undefined;
    for (0..12) |i| {
        for (0..6) |k| {
            const angle = (std.math.pi / 24.0) *
                @as(f64, @floatFromInt(2 * i + 7)) *
                @as(f64, @floatFromInt(2 * k + 1));
            t[i][k] = @floatCast(@cos(angle));
        }
    }
    break :blk t;
};

/// ISO 11172-3 IMDCT windows for block types 0 (normal), 1 (start), and 3 (stop).
const WIN36: [4][36]f32 = blk: {
    @setEvalBranchQuota(20_000);
    var w: [4][36]f32 = std.mem.zeroes([4][36]f32);

    // Type 0: Normal
    for (0..36) |i| {
        w[0][i] = @floatCast(@sin((std.math.pi / 36.0) * (@as(f64, @floatFromInt(i)) + 0.5)));
    }

    // Type 1: Start (long -> short)
    for (0..18) |i| w[1][i] = w[0][i];
    for (18..24) |i| w[1][i] = 1.0;
    for (24..30) |i| {
        w[1][i] = @floatCast(@sin((std.math.pi / 12.0) * (@as(f64, @floatFromInt(i - 18)) + 0.5)));
    }
    // 30..35 remain 0.0

    // Type 3: Stop (short -> long)
    // 0..5 remain 0.0
    for (6..12) |i| {
        w[3][i] = @floatCast(@sin((std.math.pi / 12.0) * (@as(f64, @floatFromInt(i - 6)) + 0.5)));
    }
    for (12..18) |i| w[3][i] = 1.0;
    for (18..36) |i| w[3][i] = w[0][i];

    break :blk w;
};

/// ISO 11172-3 12-point window for short blocks (block type 2).
const WIN12: [12]f32 = blk: {
    var w: [12]f32 = undefined;
    for (0..12) |i| {
        w[i] = @floatCast(@sin((std.math.pi / 12.0) * (@as(f64, @floatFromInt(i)) + 0.5)));
    }
    break :blk w;
};

/// Negates odd subbands (lanes 1, 3, 5, 7) on odd time samples to undo
/// the polyphase filterbank's frequency inversion.
const FREQ_INV_MASK: Vec8 = .{ 1.0, -1.0, 1.0, -1.0, 1.0, -1.0, 1.0, -1.0 };

/// Mask selecting subbands 0..1 as long blocks when `mixed_block_flag` is set.
const MIXED_LONG_MASK = @Vector(8, bool){ true, true, false, false, false, false, false, false };

// ============================================================================
// Cross-Subband SIMD IMDCT + Windowing + Overlap-Add
// ============================================================================

/// Runs hybrid IMDCT, windowing, overlap-add, and polyphase frequency inversion
/// for one channel of one granule (32 subbands x 18 samples).
///
/// - `xr`: Requantized (and reordered, if short) frequency lines `[32 * 18]f32`.
/// - `overlap`: Persistent per-channel OLA tail `[4][18]Vec8` (4 groups of 8 subbands).
/// - `sb_out`: Time-domain subband samples `[18][32]f32`, ready for the polyphase filterbank.
pub fn hybridImdctChannel(
    xr: *const [576]f32,
    overlap: *[4][18]Vec8,
    sb_out: *[18][32]f32,
    block_type: BlockType,
    mixed_block: bool,
) void {
    for (0..4) |group| {
        const sb_base = group * 8;

        // 1. Gather 8 subbands x 18 frequency lines into SIMD lanes: in_vec[k][lane] = xr[(sb_base + lane)*18 + k]
        var in_vec: [18]Vec8 = undefined;
        for (0..18) |k| {
            var lane_arr: [8]f32 = undefined;
            inline for (0..8) |lane| {
                lane_arr[lane] = xr[(sb_base + lane) * 18 + k];
            }
            in_vec[k] = lane_arr;
        }

        // 2. Compute 36 windowed time-domain samples across all 8 subbands
        var raw_out: [36]Vec8 = undefined;
        if (mixed_block and group == 0) {
            // Subbands 0..1 use normal 36-pt IMDCT; subbands 2..7 use short 12-pt IMDCT
            var long_out: [36]Vec8 = undefined;
            var short_out: [36]Vec8 = undefined;
            imdct36Simd(&in_vec, .normal, &long_out);
            imdct12x3Simd(&in_vec, &short_out);
            for (0..36) |i| {
                raw_out[i] = @select(f32, MIXED_LONG_MASK, long_out[i], short_out[i]);
            }
        } else if (block_type == .short) {
            imdct12x3Simd(&in_vec, &raw_out);
        } else {
            imdct36Simd(&in_vec, block_type, &raw_out);
        }

        // 3. Overlap-Add + Polyphase frequency inversion + store directly into sb_out[t][sb_base..+8]
        for (0..18) |t| {
            var sample = raw_out[t] + overlap[group][t];
            overlap[group][t] = raw_out[t + 18];

            // Odd time samples on odd subbands must be negated
            if ((t & 1) == 1) {
                sample *= FREQ_INV_MASK;
            }

            sb_out[t][sb_base..][0..8].* = sample;
        }
    }
}

/// 36-point IMDCT + windowing for 8 subbands simultaneously.
fn imdct36Simd(in_vec: *const [18]Vec8, block_type: BlockType, out: *[36]Vec8) void {
    const win = &WIN36[@backingInt(block_type)];

    for (0..36) |i| {
        var acc: Vec8 = @splat(0.0);
        inline for (0..18) |k| {
            acc = @mulAdd(Vec8, in_vec[k], @splat(COS36[i][k]), acc);
        }
        out[i] = acc * @as(Vec8, @splat(win[i]));
    }
}

/// Three overlapped 12-point IMDCTs + windowing for 8 subbands simultaneously.
/// Expects `in_vec[0..6]`, `in_vec[6..12]`, `in_vec[12..18]` to be the 3 short-block windows.
fn imdct12x3Simd(in_vec: *const [18]Vec8, out: *[36]Vec8) void {
    // Samples 0..5 and 30..35 are always zero in ISO 11172-3 short blocks
    for (0..36) |i| {
        out[i] = @splat(0.0);
    }

    // Three 12-sample windows placed at offsets 6, 12, and 18
    inline for (0..3) |w| {
        const in_off = w * 6;
        const out_off = 6 + w * 6;

        for (0..12) |i| {
            var acc: Vec8 = @splat(0.0);
            inline for (0..6) |k| {
                acc = @mulAdd(Vec8, in_vec[in_off + k], @splat(COS12[i][k]), acc);
            }
            out[out_off + i] += acc * @as(Vec8, @splat(WIN12[i]));
        }
    }
}
