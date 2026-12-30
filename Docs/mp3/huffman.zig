//! Reference code for Docs/MP3.md, as it was handed in, with the changes that
//! Zig 0.17.1 needs. It is not part of the build. Read the review there first.

const std = @import("std");

// ============================================================================
// 1. Left-Aligned u64 Bit-Reader (Zero-Allocation, Branchless Peek)
// ============================================================================

pub const BitReader = struct {
    buf: []const u8,
    byte_pos: usize = 0,
    /// Left-aligned bit accumulator (next bit to read is always bit 63).
    acc: u64 = 0,
    /// Number of valid bits currently in `acc` (0..64).
    avail: u8 = 0,
    /// Total bits consumed since init (used to enforce `part2_3_length`).
    total_read: usize = 0,

    pub fn init(buf: []const u8) BitReader {
        var br = BitReader{ .buf = buf };
        br.refill();
        return br;
    }

    /// Ensures at least 32 valid bits are in `acc` (unless at EOF).
    /// Call once per Huffman symbol; avoids per-bit refill checks.
    pub inline fn refill(self: *BitReader) void {
        if (self.avail <= 32) {
            if (self.byte_pos + 4 <= self.buf.len) {
                const word = std.mem.readInt(u32, self.buf[self.byte_pos..][0..4], .big);
                const shift: u6 = @intCast(32 - self.avail);
                self.acc |= @as(u64, word) << shift;
                self.avail += 32;
                self.byte_pos += 4;
            } else {
                // Safe EOF tail path
                while (self.avail <= 56 and self.byte_pos < self.buf.len) {
                    const shift: u6 = @intCast(56 - self.avail);
                    self.acc |= @as(u64, self.buf[self.byte_pos]) << shift;
                    self.avail += 8;
                    self.byte_pos += 1;
                }
            }
        }
    }

    /// Peeks `n` bits (1..32) without advancing the cursor.
    pub inline fn peek(self: *const BitReader, comptime n: u6) u32 {
        comptime std.debug.assert(n >= 1 and n <= 32);
        return @intCast(self.acc >> (64 - @as(u7, n)));
    }

    /// Runtime-width peek for variable `linbits` or Level-2 sub-table widths (1..32).
    pub inline fn peekDyn(self: *const BitReader, n: u6) u32 {
        if (n == 0) return 0;
        const shift: u6 = @intCast(64 - @as(u7, n));
        return @intCast(self.acc >> shift);
    }

    /// Advances the bit cursor by `n` bits (0..32).
    pub inline fn consume(self: *BitReader, n: u6) void {
        if (n == 0) return;
        self.acc <<= n;
        self.avail -|= n;
        self.total_read += n;
    }

    /// Reads `n` bits (0..32) and advances.
    pub inline fn readBits(self: *BitReader, n: u6) u32 {
        if (n == 0) return 0;
        if (self.avail < n) self.refill();
        const val = self.peekDyn(n);
        self.consume(n);
        return val;
    }

    /// Fast 1-bit read (e.g., sign bits after Huffman symbols).
    pub inline fn readBit(self: *BitReader) u1 {
        const b: u1 = @intCast(self.acc >> 63);
        self.acc <<= 1;
        self.avail -|= 1;
        self.total_read += 1;
        return b;
    }
};

// ============================================================================
// 2. Comptime 2-Level Huffman LUT Builder (ISO/IEC 11172-3 Annex B)
// ============================================================================

pub const L1_BITS: u6 = 8;
pub const L1_SIZE: usize = 1 << L1_BITS;

pub const RawCode = struct {
    x: u4,
    y: u4,
    len: u5, // 1..19
    code: u32,
};

/// Compact 32-bit LUT entry.
/// - If `sub_bits == 0`: direct hit (`x`, `y`, `len`).
/// - If `sub_bits > 0`: index into `l2[sub_offset + br.peekDyn(sub_bits)]`.
pub const LutEntry = struct {
    x: u4 = 0,
    y: u4 = 0,
    len: u5 = 0,
    sub_bits: u4 = 0,
    sub_offset: u15 = 0,
};

pub const HuffmanLut = struct {
    l1: []const LutEntry, // Always length 256
    l2: []const LutEntry, // Flat pool of Level-2 sub-tables
    linbits: u5,
};

/// Builds a 2-level flat LUT at comptime from raw ISO Huffman codeword definitions.
pub fn buildLut(comptime codes: []const RawCode, comptime linbits: u5) HuffmanLut {
    comptime {
        @setEvalBranchQuota(500_000);

        var l1: [L1_SIZE]LutEntry = @splat(.{});
        var prefix_max_len: [L1_SIZE]u5 = @splat(0);

        // Pass 1: Fill direct L1 hits (len <= 8) and measure max depth per L2 prefix
        for (codes) |c| {
            if (c.len <= L1_BITS) {
                const pad: u6 = @intCast(L1_BITS - c.len);
                const base = c.code << pad;
                const count = @as(usize, 1) << pad;
                for (0..count) |i| {
                    l1[base + i] = .{ .x = c.x, .y = c.y, .len = c.len };
                }
            } else {
                const shift: u5 = @intCast(c.len - L1_BITS);
                const prefix = c.code >> shift;
                if (c.len > prefix_max_len[prefix]) {
                    prefix_max_len[prefix] = c.len;
                }
            }
        }

        // Pass 2: Calculate total L2 pool size and assign offsets
        var l2_total: usize = 0;
        for (0..L1_SIZE) |p| {
            if (prefix_max_len[p] > L1_BITS) {
                const sub_bits: u4 = @intCast(prefix_max_len[p] - L1_BITS);
                l1[p] = .{
                    .sub_bits = sub_bits,
                    .sub_offset = @intCast(l2_total),
                };
                l2_total += @as(usize, 1) << sub_bits;
            }
        }

        // Pass 3: Populate flat L2 pool
        var l2: [l2_total]LutEntry = @splat(.{});
        for (codes) |c| {
            if (c.len > L1_BITS) {
                const rem_len: u5 = c.len - L1_BITS;
                const prefix = c.code >> rem_len;
                const entry = l1[prefix];
                const sub_bits = entry.sub_bits;

                const mask = (@as(u32, 1) << rem_len) - 1;
                const suffix = c.code & mask;
                const pad: u5 = @intCast(sub_bits - rem_len);
                const base = entry.sub_offset + (suffix << pad);
                const count = @as(usize, 1) << pad;

                for (0..count) |i| {
                    l2[base + i] = .{ .x = c.x, .y = c.y, .len = rem_len };
                }
            }
        }

        const final_l1 = l1;
        const final_l2 = l2;
        return .{
            .l1 = &final_l1,
            .l2 = &final_l2,
            .linbits = linbits,
        };
    }
}

// ============================================================================
// 3. Hot Decode Loops: big_values & count1
// ============================================================================

/// Decodes one (x, y) pair from a `big_values` region, including `linbits` and sign bits.
pub inline fn decodeBigPair(br: *BitReader, lut: HuffmanLut) struct { x: i16, y: i16 } {
    br.refill();

    var e = lut.l1[br.peek(L1_BITS)];
    if (lut.l2.len == 0 or e.sub_bits == 0) {
        br.consume(e.len);
    } else {
        br.consume(L1_BITS);
        e = lut.l2[e.sub_offset + br.peekDyn(e.sub_bits)];
        br.consume(e.len);
    }

    var x: i16 = e.x;
    var y: i16 = e.y;

    // Refill once before reading optional linbits (up to 13) + 2 sign bits
    br.refill();

    if (x == 15 and lut.linbits > 0) {
        x += @intCast(br.readBits(lut.linbits));
    }
    if (x != 0 and br.readBit() == 1) {
        x = -x;
    }

    if (y == 15 and lut.linbits > 0) {
        y += @intCast(br.readBits(lut.linbits));
    }
    if (y != 0 and br.readBit() == 1) {
        y = -y;
    }

    return .{ .x = x, .y = y };
}

/// Decodes the `count1` region (quadruples of -1, 0, 1) until `part2_3_end` or 576 lines.
/// Returns the index where `rzero` (trailing zeros) begins.
pub fn decodeCount1(
    br: *BitReader,
    is_out: *[576]i16,
    start_idx: usize,
    part2_3_end: usize,
    use_table_b: bool,
) usize {
    var i = start_idx;
    while (i + 4 <= 576 and br.total_read < part2_3_end) : (i += 4) {
        br.refill();

        var v: i16 = 0;
        var w: i16 = 0;
        var x: i16 = 0;
        var y: i16 = 0;

        if (use_table_b) {
            // ISO Table B: 4 raw inverted bits (0 -> 1, 1 -> 0)
            const bits = ~br.peek(4) & 0xF;
            br.consume(4);
            v = @intCast((bits >> 3) & 1);
            w = @intCast((bits >> 2) & 1);
            x = @intCast((bits >> 1) & 1);
            y = @intCast(bits & 1);
        } else {
            // ISO Table A: 6-bit flat LUT
            const e = COUNT1_TABLE_A[br.peek(6)];
            br.consume(e.len);
            v = (e.quad >> 3) & 1;
            w = (e.quad >> 2) & 1;
            x = (e.quad >> 1) & 1;
            y = e.quad & 1;
        }

        if (v != 0 and br.readBit() == 1) v = -v;
        if (w != 0 and br.readBit() == 1) w = -w;
        if (x != 0 and br.readBit() == 1) x = -x;
        if (y != 0 and br.readBit() == 1) y = -y;

        is_out[i + 0] = v;
        is_out[i + 1] = w;
        is_out[i + 2] = x;
        is_out[i + 3] = y;
    }

    // Zero-fill the remaining `rzero` region
    if (i < 576) {
        @memset(is_out[i..576], 0);
    }
    return i;
}

// ============================================================================
// 4. Example ISO/IEC 11172-3 Tables (Ready to Drop In)
// ============================================================================

/// ISO Table 1 (2x2, linbits = 0)
pub const TABLE_1 = buildLut(&[_]RawCode{
    .{ .x = 0, .y = 0, .len = 1, .code = 0b1 },
    .{ .x = 0, .y = 1, .len = 3, .code = 0b001 },
    .{ .x = 1, .y = 0, .len = 2, .code = 0b01 },
    .{ .x = 1, .y = 1, .len = 3, .code = 0b000 },
}, 0);

const Count1Entry = struct { quad: u4, len: u6 };

/// ISO Count1 Table A (max 6 bits -> single 64-entry flat LUT)
const COUNT1_TABLE_A: [64]Count1Entry = blk: {
    const raw = [_]struct { quad: u4, len: u6, code: u6 }{
        .{ .quad = 0b0000, .len = 1, .code = 0b1 },
        .{ .quad = 0b0001, .len = 4, .code = 0b0101 },
        .{ .quad = 0b0010, .len = 4, .code = 0b0100 },
        .{ .quad = 0b0011, .len = 5, .code = 0b00101 },
        .{ .quad = 0b0100, .len = 4, .code = 0b0110 },
        .{ .quad = 0b0101, .len = 6, .code = 0b000101 },
        .{ .quad = 0b0110, .len = 5, .code = 0b00100 },
        .{ .quad = 0b0111, .len = 6, .code = 0b000100 },
        .{ .quad = 0b1000, .len = 4, .code = 0b0111 },
        .{ .quad = 0b1001, .len = 5, .code = 0b00011 },
        .{ .quad = 0b1010, .len = 5, .code = 0b00110 },
        .{ .quad = 0b1011, .len = 6, .code = 0b000000 },
        .{ .quad = 0b1100, .len = 5, .code = 0b00111 },
        .{ .quad = 0b1101, .len = 6, .code = 0b000010 },
        .{ .quad = 0b1110, .len = 6, .code = 0b000011 },
        .{ .quad = 0b1111, .len = 6, .code = 0b000001 },
    };
    var lut: [64]Count1Entry = undefined;
    for (raw) |r| {
        const pad: u6 = 6 - r.len;
        const base = @as(usize, r.code) << pad;
        const count = @as(usize, 1) << pad;
        for (0..count) |i| {
            lut[base + i] = .{ .quad = r.quad, .len = r.len };
        }
    }
    break :blk lut;
};
