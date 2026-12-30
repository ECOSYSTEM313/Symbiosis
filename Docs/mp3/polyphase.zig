//! Reference code for Docs/MP3.md, as it was handed in, with the changes that
//! Zig 0.17.1 needs. It is not part of the build. Read the review there first.

const std = @import("std");

pub const Vec8 = @Vector(8, f32);

/// Precomputed 1 / (2 * cos((2k + 1) * pi / (2 * N))) tables for Lee's DCT-II.
fn leeInvCosTable(comptime N: usize) [N / 2]f32 {
    var table: [N / 2]f32 = undefined;
    for (0..N / 2) |k| {
        const angle = (@as(f64, @floatFromInt(2 * k + 1)) * std.math.pi) /
            @as(f64, @floatFromInt(2 * N));
        table[k] = @floatCast(0.5 / @cos(angle));
    }
    return table;
}

/// Fast recursive Lee DCT-II, fully unrolled at comptime for N = 32, 16, 8, 4, 2.
/// Computes: out[m] = sum_{k=0..N-1} in[k] * cos(m * (2k + 1) * pi / (2N))
pub fn dct2Lee(comptime N: usize, in: *const [N]f32, out: *[N]f32) void {
    if (N == 2) {
        out[0] = in[0] + in[1];
        out[1] = (in[0] - in[1]) * 0.7071067811865475; // cos(pi / 4)
        return;
    }

    const half = N / 2;
    const inv_cos = comptime leeInvCosTable(N);

    var g: [half]f32 = undefined;
    var h: [half]f32 = undefined;

    inline for (0..half) |k| {
        const a = in[k];
        const b = in[N - 1 - k];
        g[k] = a + b;
        h[k] = (a - b) * inv_cos[k];
    }

    var G: [half]f32 = undefined;
    var H: [half]f32 = undefined;
    dct2Lee(half, &g, &G);
    dct2Lee(half, &h, &H);

    // Interleave even (G) and odd (H) frequency bins
    inline for (0..half - 1) |m| {
        out[2 * m] = G[m];
        out[2 * m + 1] = H[m] + H[m + 1];
    }
    out[N - 2] = G[half - 1];
    out[N - 1] = H[half - 1];
}

/// Persistent per-channel 32-band polyphase synthesis filterbank.
pub const PolyphaseBank = struct {
    /// 1024-sample circular FIFO (64-byte aligned for AVX2/NEON).
    v: [1024]f32 align(64) = @splat(0),
    /// Current head offset in `v` (always a multiple of 64, wraps mod 1024).
    v_pos: usize = 0,

    pub fn reset(self: *PolyphaseBank) void {
        @memset(&self.v, 0.0);
        self.v_pos = 0;
    }

    /// Synthesizes one full granule (18 time steps x 32 subbands -> 576 PCM samples).
    /// `win_d` is the 512-tap ISO/IEC 11172-3 Table B.3 synthesis window D[512].
    pub fn synthGranule(
        self: *PolyphaseBank,
        sb_in: *const [18][32]f32,
        win_d: *const [512]f32,
        pcm_out: *[576]f32,
    ) void {
        for (0..18) |t| {
            self.synthStep(&sb_in[t], win_d, pcm_out[t * 32 ..][0..32]);
        }
    }

    /// Synthesizes 32 subband samples into 32 time-domain PCM samples.
    pub fn synthStep(
        self: *PolyphaseBank,
        sb: *const [32]f32,
        win_d: *const [512]f32,
        pcm32: *[32]f32,
    ) void {
        // 1. Advance circular FIFO backwards by 64 samples (no memmove required)
        self.v_pos = (self.v_pos + 1024 - 64) & 1023;
        const dst = self.v[self.v_pos..][0..64];

        // 2. Fast 32-point Lee DCT-II
        var c: [32]f32 = undefined;
        dct2Lee(32, sb, &c);

        // 3. Expand 32 DCT coefficients into 64 matrixed FIFO samples via cosine symmetry:
        //    V[i] = sum_k S[k] * cos((16 + i)(2k + 1) * pi / 64)
        inline for (0..16) |i| {
            dst[i] = c[16 + i];
        }
        dst[16] = 0.0; // cos((32)(2k+1) * pi / 64) == 0 for all k
        inline for (17..48) |i| {
            dst[i] = -c[48 - i];
        }
        dst[48] = -c[0];
        inline for (49..64) |i| {
            dst[i] = -c[i - 48];
        }

        // 4. SIMD 512-tap synthesis windowing & summation (4 chunks of 8 lanes = 32 samples)
        inline for (0..4) |chunk_idx| {
            const lane_off = chunk_idx * 8;
            var acc: Vec8 = @splat(0.0);

            inline for (0..8) |j| {
                const idx_even = (self.v_pos + j * 128 + lane_off) & 1023;
                const idx_odd = (self.v_pos + j * 128 + 96 + lane_off) & 1023;

                const v_even: Vec8 = self.v[idx_even..][0..8].*;
                const v_odd: Vec8 = self.v[idx_odd..][0..8].*;

                const d_even: Vec8 = win_d[j * 64 + lane_off ..][0..8].*;
                const d_odd: Vec8 = win_d[j * 64 + 32 + lane_off ..][0..8].*;

                acc = @mulAdd(Vec8, v_even, d_even, acc);
                acc = @mulAdd(Vec8, v_odd, d_odd, acc);
            }

            pcm32[lane_off..][0..8].* = acc;
        }
    }
};
