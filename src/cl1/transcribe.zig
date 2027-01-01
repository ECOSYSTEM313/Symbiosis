//! Offline, inference-only CL1 Pitch and Voice for a selected mono region.
//! All times returned by Performance are sample offsets in the original clip.
const std = @import("std");
const model = @import("model.zig");
const pitch = @import("pitch.zig");
const tracker = @import("pitch_model.zig");
const voice = @import("voice_model.zig");
const resample = @import("resample.zig");
const notes = @import("notes.zig");

fn stage(watch: model.Watch, from: u32, to: u32) model.Watch {
    var sub = watch;
    const span: u64 = watch.end - watch.start;
    sub.start += @intCast(span * from / 100);
    sub.end = watch.start + @as(u32, @intCast(span * to / 100));
    return sub;
}

/// Run on a worker. The caller owns the returned notes and bends.
pub fn transcribe(alloc: std.mem.Allocator, mono: []const f32, rate: u32, sung: bool, watch: *model.Watch) !notes.Performance {
    try watch.pass(0, 1);
    if (mono.len == 0) return error.NoData;
    for (mono, 0..) |s, i| {
        if (i % 65536 == 0) try watch.pass(0, 1);
        if (!std.math.isFinite(s)) return error.NonFinite;
    }
    const x = try resample.resampleWatched(alloc, mono, rate, pitch.rate, stage(watch.*, 0, 25));
    defer alloc.free(x);
    const frames = try alloc.alloc(pitch.Frame, pitch.frameCount(x.len));
    defer alloc.free(frames);
    const boundary: u32 = if (sung) 80 else 95;
    const track = try tracker.track(alloc, x, frames, stage(watch.*, 25, boundary));
    defer alloc.free(track);
    try watch.pass(boundary, 100);
    const spans = if (sung)
        try voice.segment(alloc, x, track, stage(watch.*, boundary, 98))
    else
        try notes.segmentWatched(alloc, frames, .{}, stage(watch.*, boundary, 98));
    defer alloc.free(spans);
    try watch.pass(99, 100);
    var result = try notes.perform(alloc, frames, spans, rate, mono.len, .{});
    errdefer result.deinit(alloc);
    try watch.pass(1, 1);
    return result;
}

const T = std.testing;

test "released Pitch and Voice on the CL1 48 kHz gated tone fixture" {
    const a = T.allocator;
    const tone = try a.alloc(f32, 48000);
    defer a.free(tone);
    @memset(tone, 0);
    for (4800..43200) |i| tone[i] = 0.3 * @sin(@as(f32, @floatFromInt(i)) * (2 * std.math.pi * 220 / 48000.0));
    for ([_]bool{ false, true }) |sung| {
        var share = std.atomic.Value(u32).init(0);
        var watch = model.Watch{ .share = &share, .start = 20, .end = 910 };
        var result = try transcribe(a, tone, 48000, sung, &watch);
        defer result.deinit(a);
        try T.expectEqual(910, share.load(.monotonic));
        try T.expectEqual(1, result.notes.len);
        try T.expectEqual(57, result.notes[0].pitch);
        try T.expectEqual(0, result.clipped);
        try T.expectEqual(result.notes[0].start, result.bends[0].sample);
        // Source-sample positions from CL1's reference with refinement on.
        try T.expectEqual(@as(u64, if (sung) 3840 else 4320), result.notes[0].start);
        try T.expectEqual(@as(u64, if (sung) 43200 else 44160), result.notes[0].end);
        try T.expectEqual(80, result.notes[0].velocity);
        try T.expectEqual(8192, result.bends[0].value);
    }
}

test "invalid selections, cancellation and silence" {
    const a = T.allocator;
    var stop = std.atomic.Value(bool).init(false);
    var watch = model.Watch{ .enough = &stop };
    try T.expectError(error.NoData, transcribe(a, &.{}, 44100, false, &watch));
    try T.expectError(error.SampleRate, transcribe(a, &.{0}, 0, false, &watch));
    try T.expectError(error.NonFinite, transcribe(a, &.{std.math.nan(f32)}, 44100, true, &watch));
    const silent: [4096]f32 = @splat(0);
    for ([_]bool{ false, true }) |sung| {
        var result = try transcribe(a, &silent, 16000, sung, &watch);
        defer result.deinit(a);
        try T.expectEqual(0, result.notes.len);
        try T.expectEqual(0, result.bends.len);
    }
    stop.store(true, .monotonic);
    try T.expectError(error.Enough, transcribe(a, &silent, 16000, true, &watch));
}
