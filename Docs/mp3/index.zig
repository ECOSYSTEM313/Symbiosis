//! Reference code for Docs/MP3.md, as it was handed in, with the changes that
//! Zig 0.17.1 needs. It is not part of the build. Read the review there first.

const std = @import("std");

pub const FrameEntry = struct {
    byte_offset: u64,
    sample_offset: u64, // Raw decoded sample offset (excluding Xing metadata frame)
    frame_size: u16,
    samples: u16,
};

pub const GaplessInfo = struct {
    has_xing: bool = false,
    is_vbr: bool = false,
    /// Leading samples inserted by the MP3 encoder (typically 576 for LAME)
    encoder_delay: u16 = 0,
    /// Trailing silence samples appended to fill the final frame
    encoder_padding: u16 = 0,
    /// Inherent MPEG-1 Layer III IMDCT + polyphase synthesis delay (529 for standard decoders)
    decoder_delay: u16 = 529,

    /// Total leading samples to discard before playable sample 0 (beatgrid 0.0 ms).
    pub inline fn leadingTrim(self: GaplessInfo) u64 {
        return @as(u64, self.encoder_delay) + @as(u64, self.decoder_delay);
    }
};

pub const Mp3Index = struct {
    sample_rate: u32,
    channels: u8,
    raw_samples: u64,
    /// True playable sample count after trimming leading delay and trailing padding
    playable_samples: u64,
    gapless: GaplessInfo,
    frames: []FrameEntry,

    pub fn deinit(self: *Mp3Index, allocator: std.mem.Allocator) void {
        allocator.free(self.frames);
    }

    /// Seeks to a gapless `playable_sample` (where 0 = true start of audio).
    /// Automatically applies `leadingTrim()` and a 3-frame bit-reservoir pre-roll.
    pub fn seekWithPreRoll(self: *const Mp3Index, playable_sample: u64) struct {
        start_frame: usize,
        samples_to_discard: u64,
    } {
        if (self.frames.len == 0) return .{ .start_frame = 0, .samples_to_discard = 0 };

        const clamped = @min(playable_sample, self.playable_samples);
        const raw_target = clamped + self.gapless.leadingTrim();

        // Binary search for the frame containing raw_target
        var lo: usize = 0;
        var hi: usize = self.frames.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (self.frames[mid].sample_offset <= raw_target) {
                lo = mid + 1;
            } else {
                hi = mid;
            }
        }

        const target_frame = if (lo > 0) lo - 1 else 0;
        const pre_roll: usize = 3; // Covers MP3 bit reservoir + IMDCT filterbank warm-up
        const start_frame = target_frame -| pre_roll;
        const start_sample = self.frames[start_frame].sample_offset;

        return .{
            .start_frame = start_frame,
            .samples_to_discard = raw_target -| start_sample,
        };
    }
};

const BITRATES_V1_L3 = [16]u32{
    0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0,
};
const SAMPLE_RATES_V1 = [4]u32{ 44100, 48000, 32000, 0 };

/// Scans an in-memory MP3 buffer, skips ID3v2 tags, parses Xing/Info + LAME
/// gapless metadata, and builds a sample-accurate seek table.
pub fn buildIndex(allocator: std.mem.Allocator, data: []const u8) !Mp3Index {
    var pos: usize = skipId3v2(data);
    var list: std.ArrayList(FrameEntry) = .empty;
    errdefer list.deinit(allocator);

    var sr: u32 = 0;
    var ch: u8 = 2;
    var sample_cursor: u64 = 0;
    var gapless = GaplessInfo{};
    var checked_first_frame = false;

    while (pos + 4 <= data.len) {
        // Look for 11-bit MPEG frame sync (0xFFE0)
        if (data[pos] != 0xFF or (data[pos + 1] & 0xE0) != 0xE0) {
            pos += 1;
            continue;
        }

        const b1 = data[pos + 1];
        const b2 = data[pos + 2];
        const b3 = data[pos + 3];

        const version = (b1 >> 3) & 0x03; // 3 = MPEG-1
        const layer = (b1 >> 1) & 0x03; // 1 = Layer III
        const has_crc = (b1 & 0x01) == 0;
        const bitrate_idx = (b2 >> 4) & 0x0F;
        const sr_idx = (b2 >> 2) & 0x03;
        const padding: u32 = (b2 >> 1) & 0x01;
        const channel_mode = (b3 >> 6) & 0x03; // 3 = Mono

        if (version != 3 or layer != 1 or bitrate_idx == 0 or bitrate_idx == 15 or sr_idx == 3) {
            pos += 1;
            continue;
        }

        const bitrate = BITRATES_V1_L3[bitrate_idx] * 1000;
        const frame_sr = SAMPLE_RATES_V1[sr_idx];
        const frame_size: u32 = (144 * bitrate) / frame_sr + padding;

        if (frame_size < 4 or pos + frame_size > data.len) break;

        if (sr == 0) {
            sr = frame_sr;
            ch = if (channel_mode == 3) 1 else 2;
        }

        // Check the very first valid frame for a Xing/Info + LAME metadata header
        if (!checked_first_frame) {
            checked_first_frame = true;
            const frame_slice = data[pos .. pos + frame_size];
            if (parseXingLame(frame_slice, channel_mode == 3, has_crc)) |info| {
                gapless = info;
                // Skip this metadata frame; it is not playable audio
                pos += frame_size;
                continue;
            }
        }

        try list.append(allocator, .{
            .byte_offset = @intCast(pos),
            .sample_offset = sample_cursor,
            .frame_size = @intCast(frame_size),
            .samples = 1152,
        });

        sample_cursor += 1152;
        pos += frame_size;
    }

    const total_trim = gapless.leadingTrim() + @as(u64, gapless.encoder_padding);
    const playable = sample_cursor -| total_trim;

    return .{
        .sample_rate = sr,
        .channels = ch,
        .raw_samples = sample_cursor,
        .playable_samples = playable,
        .gapless = gapless,
        .frames = try list.toOwnedSlice(allocator),
    };
}

/// Parses an MPEG-1 Layer III Xing/Info header and optional LAME encoder delay/padding.
/// Returns `null` if this frame is normal audio rather than a Xing/Info metadata frame.
fn parseXingLame(frame: []const u8, is_mono: bool, has_crc: bool) ?GaplessInfo {
    const header_len: usize = 4 + (if (has_crc) @as(usize, 2) else 0);
    const side_info_len: usize = if (is_mono) 17 else 32;
    var cursor: usize = header_len + side_info_len;

    if (cursor + 8 > frame.len) return null;

    const tag = frame[cursor..][0..4];
    const is_xing = std.mem.eql(u8, tag, "Xing");
    const is_info = std.mem.eql(u8, tag, "Info");
    if (!is_xing and !is_info) return null;

    var info = GaplessInfo{
        .has_xing = true,
        .is_vbr = is_xing,
    };

    const flags = std.mem.readInt(u32, frame[cursor + 4 ..][0..4], .big);
    cursor += 8;

    // Advance past optional Xing fields based on flag bits
    if ((flags & 0x0001) != 0) cursor += 4; // Frames count
    if ((flags & 0x0002) != 0) cursor += 4; // Bytes count
    if ((flags & 0x0004) != 0) cursor += 100; // 100-byte seek TOC
    if ((flags & 0x0008) != 0) cursor += 4; // Quality / VBR scale

    // LAME / Lavf / Lavc info tag starts here (needs at least 24 bytes for delay/padding)
    if (cursor + 24 <= frame.len) {
        const enc = frame[cursor..][0..4];
        const is_known_lame_tag =
            std.mem.eql(u8, enc, "LAME") or
            std.mem.eql(u8, enc, "Lavf") or
            std.mem.eql(u8, enc, "Lavc") or
            std.mem.eql(u8, enc, "GOGO");

        if (is_known_lame_tag) {
            // Bytes 21..23 hold two packed 12-bit big-endian unsigned integers:
            // [dddddddd] [ddddpppp] [pppppppp]
            const b0 = frame[cursor + 21];
            const b1 = frame[cursor + 22];
            const b2 = frame[cursor + 23];

            info.encoder_delay = (@as(u16, b0) << 4) | (@as(u16, b1) >> 4);
            info.encoder_padding = (@as(u16, b1 & 0x0F) << 8) | @as(u16, b2);
        }
    }

    return info;
}

fn skipId3v2(data: []const u8) usize {
    if (data.len < 10 or !std.mem.eql(u8, data[0..3], "ID3")) return 0;
    const size = (@as(usize, data[6] & 0x7F) << 21) |
        (@as(usize, data[7] & 0x7F) << 14) |
        (@as(usize, data[8] & 0x7F) << 7) |
        (@as(usize, data[9] & 0x7F));
    return @min(10 + size, data.len);
}
