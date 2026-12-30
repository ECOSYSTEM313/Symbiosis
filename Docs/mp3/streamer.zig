//! Reference code for Docs/MP3.md, as it was handed in, with the changes that
//! Zig 0.17.1 needs. It is not part of the build. Read the review there first.

const std = @import("std");
const mp3_index = @import("index.zig");

/// Power-of-two SPSC ring buffer (~1.36s stereo @ 48 kHz, ~512 KB total).
pub const RING_FRAMES: usize = 1 << 16;
const RING_MASK: usize = RING_FRAMES - 1;

/// Pre-decoded head per hot cue (~170 ms @ 48 kHz) for 0-latency pad triggers.
pub const CUE_CACHE_FRAMES: usize = 8192;
pub const MAX_HOT_CUES: usize = 8;

/// Stereo planar SPSC ring buffer with 64-byte cache-line isolation.
pub const StereoSpscRing = struct {
    // Producer-owned cache line
    write_pos: std.atomic.Value(usize) align(64) = std.atomic.Value(usize).init(0),
    // Consumer-owned cache line
    read_pos: std.atomic.Value(usize) align(64) = std.atomic.Value(usize).init(0),

    left: [RING_FRAMES]f32 align(64) = @splat(0),
    right: [RING_FRAMES]f32 align(64) = @splat(0),

    pub fn clear(self: *StereoSpscRing) void {
        self.read_pos.store(0, .release);
        self.write_pos.store(0, .release);
    }

    pub fn availableRead(self: *const StereoSpscRing) usize {
        const w = self.write_pos.load(.acquire);
        const r = self.read_pos.load(.monotonic);
        return w -% r;
    }

    pub fn availableWrite(self: *const StereoSpscRing) usize {
        const w = self.write_pos.load(.monotonic);
        const r = self.read_pos.load(.acquire);
        return RING_FRAMES - (w -% r);
    }

    /// Producer (background decoder thread): push up to `src_l.len` stereo frames.
    pub fn push(self: *StereoSpscRing, src_l: []const f32, src_r: []const f32) usize {
        const w = self.write_pos.load(.monotonic);
        const r = self.read_pos.load(.acquire);
        const free = RING_FRAMES - (w -% r);
        const to_write = @min(src_l.len, free);
        if (to_write == 0) return 0;

        const start = w & RING_MASK;
        const first = @min(to_write, RING_FRAMES - start);
        const second = to_write - first;

        @memcpy(self.left[start .. start + first], src_l[0..first]);
        @memcpy(self.right[start .. start + first], src_r[0..first]);

        if (second > 0) {
            @memcpy(self.left[0..second], src_l[first .. first + second]);
            @memcpy(self.right[0..second], src_r[first .. first + second]);
        }

        self.write_pos.store(w +% to_write, .release);
        return to_write;
    }

    /// Consumer (real-time audio thread): pop up to `dst_l.len` stereo frames.
    pub fn pop(self: *StereoSpscRing, dst_l: []f32, dst_r: []f32) usize {
        const r = self.read_pos.load(.monotonic);
        const w = self.write_pos.load(.acquire);
        const avail = w -% r;
        const to_read = @min(dst_l.len, avail);
        if (to_read == 0) return 0;

        const start = r & RING_MASK;
        const first = @min(to_read, RING_FRAMES - start);
        const second = to_read - first;

        @memcpy(dst_l[0..first], self.left[start .. start + first]);
        @memcpy(dst_r[0..first], self.right[start .. start + first]);

        if (second > 0) {
            @memcpy(dst_l[first .. first + second], self.left[0..second]);
            @memcpy(dst_r[first .. first + second], self.right[0..second]);
        }

        self.read_pos.store(r +% to_read, .release);
        return to_read;
    }
};

pub const HotCueCache = struct {
    valid: bool = false,
    playable_sample: u64 = 0,
    filled_frames: usize = 0,
    left: [CUE_CACHE_FRAMES]f32 align(64) = @splat(0),
    right: [CUE_CACHE_FRAMES]f32 align(64) = @splat(0),
};

/// Minimal decoder interface: wrap your pure-Zig MP3 decoder (or minimp3) here.
pub const FrameDecoder = struct {
    ctx: *anyopaque,
    resetFn: *const fn (ctx: *anyopaque) void,
    /// Decodes one MPEG-1 Layer III frame (up to 1152 stereo samples) into planar buffers.
    decodeFrameFn: *const fn (
        ctx: *anyopaque,
        frame_bytes: []const u8,
        out_l: *[1152]f32,
        out_r: *[1152]f32,
    ) usize,
};

/// Zero-allocation MP3 DJ Deck Streamer.
pub const Mp3DeckStreamer = struct {
    ring: StereoSpscRing = .{},
    cues: [MAX_HOT_CUES]HotCueCache = @splat(.{}),

    // Lock-free seek handshake between Audio Thread and Worker Thread
    seek_epoch: std.atomic.Value(u32) align(64) = std.atomic.Value(u32).init(0),
    seek_target: std.atomic.Value(u64) = std.atomic.Value(u64).init(0),
    worker_epoch: std.atomic.Value(u32) align(64) = std.atomic.Value(u32).init(0),
    running: std.atomic.Value(bool) = std.atomic.Value(bool).init(true),

    // Audio-thread-only playback state
    active_cue: ?u3 = null,
    cue_read_pos: usize = 0,
    playhead_sample: u64 = 0,
    /// Short 32-sample de-click ramp on sudden cue jumps
    fade_in_remaining: u8 = 0,

    // Worker-thread-only decode state
    mp3_bytes: []const u8,
    index: *const mp3_index.Mp3Index,
    decoder: FrameDecoder,
    cur_frame: usize = 0,
    discard_remaining: u64 = 0,
    scratch_l: [1152]f32 align(64) = @splat(0),
    scratch_r: [1152]f32 align(64) = @splat(0),

    pub fn init(mp3_bytes: []const u8, index: *const mp3_index.Mp3Index, decoder: FrameDecoder) Mp3DeckStreamer {
        return .{
            .mp3_bytes = mp3_bytes,
            .index = index,
            .decoder = decoder,
        };
    }

    /// Call on load/worker thread to pre-warm a hot cue for 0-latency triggering.
    pub fn prepareHotCue(self: *Mp3DeckStreamer, slot: u3, playable_sample: u64) void {
        var cache = &self.cues[slot];
        cache.valid = false;
        cache.playable_sample = playable_sample;
        cache.filled_frames = 0;

        const seek = self.index.seekWithPreRoll(playable_sample);
        var frame_idx = seek.start_frame;
        var to_discard = seek.samples_to_discard;

        self.decoder.resetFn(self.decoder.ctx);

        while (cache.filled_frames < CUE_CACHE_FRAMES and frame_idx < self.index.frames.len) {
            const entry = self.index.frames[frame_idx];
            const raw = self.mp3_bytes[entry.byte_offset .. entry.byte_offset + entry.frame_size];
            const n = self.decoder.decodeFrameFn(self.decoder.ctx, raw, &self.scratch_l, &self.scratch_r);
            frame_idx += 1;

            if (n == 0) continue;
            if (to_discard >= n) {
                to_discard -= n;
                continue;
            }

            const start: usize = @intCast(to_discard);
            to_discard = 0;
            const avail = n - start;
            const take = @min(avail, CUE_CACHE_FRAMES - cache.filled_frames);

            @memcpy(cache.left[cache.filled_frames .. cache.filled_frames + take], self.scratch_l[start .. start + take]);
            @memcpy(cache.right[cache.filled_frames .. cache.filled_frames + take], self.scratch_r[start .. start + take]);
            cache.filled_frames += take;
        }

        cache.valid = cache.filled_frames > 0;
    }

    /// Audio-thread safe: triggers a hot cue instantaneously (0-sample latency).
    pub fn triggerHotCue(self: *Mp3DeckStreamer, slot: u3) void {
        const cache = &self.cues[slot];
        if (!cache.valid) return;

        self.active_cue = slot;
        self.cue_read_pos = 0;
        self.playhead_sample = cache.playable_sample;
        self.fade_in_remaining = 32;

        // Tell background worker to seek directly to the handoff point after the cache
        self.requestSeek(cache.playable_sample + cache.filled_frames);
    }

    /// Audio-thread safe: arbitrary seek (e.g., waveform scrub or beat-jump).
    pub fn requestSeek(self: *Mp3DeckStreamer, playable_sample: u64) void {
        self.seek_target.store(playable_sample, .release);
        _ = self.seek_epoch.fetchAdd(1, .acq_rel);
    }

    /// Audio-thread callback: fills `out_l` and `out_r` with zero allocations or locks.
    pub fn processAudio(self: *Mp3DeckStreamer, out_l: []f32, out_r: []f32) void {
        std.debug.assert(out_l.len == out_r.len);
        var offset: usize = 0;

        // 1. If playing from an instant hot-cue cache, drain it first
        if (self.active_cue) |slot| {
            const cache = &self.cues[slot];
            const rem = cache.filled_frames - self.cue_read_pos;
            const take = @min(out_l.len, rem);

            @memcpy(out_l[0..take], cache.left[self.cue_read_pos .. self.cue_read_pos + take]);
            @memcpy(out_r[0..take], cache.right[self.cue_read_pos .. self.cue_read_pos + take]);

            self.cue_read_pos += take;
            self.playhead_sample += take;
            offset += take;

            if (self.cue_read_pos >= cache.filled_frames) {
                self.active_cue = null; // Seamless handoff to SPSC ring buffer
            }
        }

        // 2. Fill remaining block from the SPSC ring buffer (only if worker caught up to epoch)
        if (offset < out_l.len) {
            const want_epoch = self.seek_epoch.load(.acquire);
            const got_epoch = self.worker_epoch.load(.acquire);

            if (want_epoch == got_epoch) {
                const popped = self.ring.pop(out_l[offset..], out_r[offset..]);
                self.playhead_sample += popped;
                offset += popped;
            }

            // Underrun or mid-scrub silence fill
            if (offset < out_l.len) {
                @memset(out_l[offset..], 0.0);
                @memset(out_r[offset..], 0.0);
            }
        }

        // 3. Apply 32-sample linear de-click fade-in after a hot-cue jump
        if (self.fade_in_remaining > 0) {
            const fade_n = @min(out_l.len, self.fade_in_remaining);
            for (0..fade_n) |i| {
                const gain: f32 = @as(f32, @floatFromInt(32 - self.fade_in_remaining)) * (1.0 / 32.0);
                out_l[i] *= gain;
                out_r[i] *= gain;
                self.fade_in_remaining -= 1;
            }
        }
    }

    /// Background worker loop: call from a dedicated decoder thread.
    pub fn workerLoop(self: *Mp3DeckStreamer) void {
        var last_epoch: u32 = 0;

        while (self.running.load(.acquire)) {
            // Check for pending seek / hot-cue handoff
            const req_epoch = self.seek_epoch.load(.acquire);
            if (req_epoch != last_epoch) {
                const target = self.seek_target.load(.acquire);
                const seek = self.index.seekWithPreRoll(target);

                self.ring.clear();
                self.decoder.resetFn(self.decoder.ctx);
                self.cur_frame = seek.start_frame;
                self.discard_remaining = seek.samples_to_discard;

                last_epoch = req_epoch;
                self.worker_epoch.store(req_epoch, .release);
            }

            // Sleep briefly if ring buffer doesn't have room for a full 1152-sample frame
            if (self.ring.availableWrite() < 1152 or self.cur_frame >= self.index.frames.len) {
                std.atomic.spinLoopHint(); // was std.Thread.sleep, which 0.17 does not have
                continue;
            }

            const entry = self.index.frames[self.cur_frame];
            const raw = self.mp3_bytes[entry.byte_offset .. entry.byte_offset + entry.frame_size];
            const n = self.decoder.decodeFrameFn(self.decoder.ctx, raw, &self.scratch_l, &self.scratch_r);
            self.cur_frame += 1;

            if (n == 0) continue;
            if (self.discard_remaining >= n) {
                self.discard_remaining -= n;
                continue;
            }

            const start: usize = @intCast(self.discard_remaining);
            self.discard_remaining = 0;
            _ = self.ring.push(self.scratch_l[start..n], self.scratch_r[start..n]);
        }
    }
};
