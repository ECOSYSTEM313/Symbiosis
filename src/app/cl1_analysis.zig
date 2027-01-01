//! Two offline jobs over the audio selected in the clip editor. A result
//! contains ordinary notes or PCM, with no model reference in the song.
const std = @import("std");
const Starling = @import("starling");
const Watershed = @import("watershed");
const model = @import("../cl1/model.zig");
const speech = @import("../cl1/transcribe.zig");
const drums = @import("../cl1/drums.zig");
const A = std.mem.Allocator;
const Pair = Starling.Frame;

pub fn drumsDigest() [32]u8 {
    return model.digest(.drums);
}

fn audioRate(rate: f32) !u32 {
    if (!(rate >= 8000 and rate <= 384000) or @round(rate) != rate) return error.CL1Rate;
    return @intFromFloat(rate);
}

/// Downmix at the original rate. A polarity-inverted stereo take would
/// disappear in the sum, so use the louder side in that case.
fn monoOf(a: A, input: []const Pair, watch: *model.Watch) ![]f32 {
    var left: f64 = 0;
    var right: f64 = 0;
    var sum: f64 = 0;
    const mono = try a.alloc(f32, input.len);
    errdefer a.free(mono);
    for (input, mono, 0..) |v, *x, i| {
        if (i % 16384 == 0) try watch.pass(i, input.len);
        if (!std.math.isFinite(v[0]) or !std.math.isFinite(v[1])) return error.CL1Audio;
        x.* = v[0] * 0.5 + v[1] * 0.5;
        sum += @as(f64, x.*) * x.*;
        left += @as(f64, v[0]) * v[0];
        right += @as(f64, v[1]) * v[1];
    }
    if (left + right == 0) return error.NoNotes;
    if (sum < 0.005 * (left + right)) {
        const side: usize = @intFromBool(right > left);
        for (input, mono) |v, *x| x.* = if (side == 1) v[1] else v[0];
    }
    return mono;
}

pub fn listen(a: A, input: []const Pair, rate: f32, sung: bool, progress: *Starling.Watch) !Starling.Found {
    const hz = try audioRate(rate);
    var watch = model.Watch{ .enough = &progress.enough, .share = &progress.share, .end = 25 };
    const mono = try monoOf(a, input, &watch);
    defer a.free(mono);
    watch.start = 25;
    watch.end = 990;
    var performance = try speech.transcribe(a, mono, hz, sung, &watch);
    defer performance.deinit(a);

    const notes = try a.alloc(Starling.Note, performance.notes.len);
    errdefer a.free(notes);
    var points: std.ArrayList(Starling.Point) = .empty;
    defer points.deinit(a);
    // The CL1 wheel is a series of changes, whereas Starling expects absolute
    // pitch. Hold the last bend across sustained notes, including their ends.
    var next: usize = 0;
    const second: f64 = rate;
    const hop: u64 = hz / 100;
    for (performance.notes, notes) |n, *note| {
        note.* = .{
            .start = @as(f64, @floatFromInt(n.start)) / second,
            .end = @as(f64, @floatFromInt(n.end)) / second,
            .pitch = n.pitch,
            .velocity = n.velocity,
            .sure = 1,
        };
        var prev = n.start;
        var pitch: f32 = @floatFromInt(n.pitch);
        while (next < performance.bends.len and performance.bends[next].sample < n.end) : (next += 1) {
            const b = performance.bends[next];
            if (b.sample < n.start) continue;
            if (b.sample > prev + hop + 1) try points.append(a, .{ .at = @as(f64, @floatFromInt(b.sample - hop)) / second, .pitch = pitch });
            pitch = @as(f32, @floatFromInt(n.pitch)) + (@as(f32, @floatFromInt(b.value)) - 8192) / 4096;
            try points.append(a, .{ .at = @as(f64, @floatFromInt(b.sample)) / second, .pitch = pitch });
            prev = b.sample;
        }
        if (n.end > prev + hop) try points.append(a, .{ .at = @as(f64, @floatFromInt(n.end - hop)) / second, .pitch = pitch });
    }
    try progress.pass(1, 1);
    return .{ .notes = notes, .line = try points.toOwnedSlice(a) };
}

// Use the host's zero-delay rate converter. Convert each channel separately,
// on a common frame grid, and render exactly the number of frames requested.
fn convert(a: A, input: []const Pair, output: []Pair, from: u32, to: u32, watch: model.Watch) !void {
    const filter = try Watershed.Rate.init(a, @floatFromInt(from), @floatFromInt(to));
    defer filter.deinit(a);
    const temp = try a.alloc(f32, input.len);
    defer a.free(temp);
    inline for (0..2) |ch| {
        for (input, temp) |p, *f| f.* = p[ch];
        for (output, 0..) |*p, i| {
            if (i % 4096 == 0) try watch.pass(ch * output.len + i, 2 * output.len);
            p.*[ch] = filter.at(temp, @as(f64, @floatFromInt(i)) * filter.pace);
        }
    }
}

pub fn split(a: A, input: []const Pair, rate: f32, target: []Pair, rest: []Pair, progress: *Watershed.Watch) !void {
    const hz = try audioRate(rate);
    if (input.len == 0 or target.len != input.len or rest.len != input.len) return error.CL1Audio;
    var watch = model.Watch{ .enough = &progress.enough, .share = &progress.share, .end = 10 };
    var audible = false;
    for (input, 0..) |v, i| {
        if (i % 16384 == 0) try watch.pass(i, input.len);
        if (!std.math.isFinite(v[0]) or !std.math.isFinite(v[1])) return error.CL1Audio;
        if (v[0] != 0 or v[1] != 0) audible = true;
    }
    if (!audible) return error.NothingHeard;
    watch.start = 10;
    watch.end = 990;
    if (hz == 48000) {
        try drums.separate(a, input, target, &watch);
    } else {
        const n = try @import("../cl1/resample.zig").length(input.len, hz, 48000);
        const mix = try a.alloc(Pair, n);
        defer a.free(mix);
        const out = try a.alloc(Pair, n);
        defer a.free(out);
        watch.end = 90;
        try convert(a, input, mix, hz, 48000, watch);
        watch.start = 90;
        watch.end = 910;
        try drums.separate(a, mix, out, &watch);
        watch.start = 910;
        watch.end = 990;
        try convert(a, out, target, 48000, hz, watch);
    }
    // Subtract at the original rate. Even out-of-band material stays in the
    // remainder, and there is no length, gain or alignment correction to guess.
    watch.start = 990;
    watch.end = 1000;
    for (input, target, rest, 0..) |x, hit, *r, i| {
        if (i % 16384 == 0) try watch.pass(i, input.len);
        r.* = x - hit;
        if (!std.math.isFinite(r.*[0]) or !std.math.isFinite(r.*[1])) return error.CL1Audio;
    }
    try watch.pass(1, 1);
}

test "CL1 resampled stereo drum masks retain sample alignment and reconstruct the input" {
    const a = std.testing.allocator;
    for ([_]usize{ 44100, 48000, 96000 }) |rate| {
        const n = rate / 5 + 7;
        const signal = try a.alloc(Pair, n);
        defer a.free(signal);
        @memset(signal, @splat(0));
        const peaks = [_]usize{ n / 3, 2 * n / 3 };
        signal[peaks[0]][0] = 0.8;
        signal[peaks[1]][1] = -0.7;
        const target = try a.alloc(Pair, n);
        defer a.free(target);
        const rest = try a.alloc(Pair, n);
        defer a.free(rest);
        var w = Watershed.Watch{};
        try split(a, signal, @floatFromInt(rate), target, rest, &w);
        try std.testing.expectEqual(1000, w.share.load(.monotonic));
        for (signal, target, rest) |x, d, r| try std.testing.expect(@reduce(.Max, @abs(x - (d + r))) < 1e-6);
        inline for (0..2) |ch| {
            var at: usize = 0;
            for (target, 0..) |v, i| if (@abs(v[ch]) > @abs(target[at][ch])) {
                at = i;
            };
            try std.testing.expectEqual(peaks[ch], at);
        }
        w.enough.store(true, .monotonic);
        try std.testing.expectError(error.Enough, split(a, signal, @floatFromInt(rate), target, rest, &w));
    }
}

test "CL1 silence and invalid samples produce no spurious notes or tracks" {
    const a = std.testing.allocator;
    var watch = Starling.Watch{};
    var monitor = Watershed.Watch{};
    var x = [_]Pair{@splat(0)};
    var out: [1]Pair = undefined;
    var rest: [1]Pair = undefined;
    try std.testing.expectError(error.NoNotes, listen(a, &x, 48000, true, &watch));
    try std.testing.expectError(error.NothingHeard, split(a, &x, 48000, &out, &rest, &monitor));
    x[0][0] = std.math.nan(f32);
    try std.testing.expectError(error.CL1Audio, listen(a, &x, 44100, false, &watch));
    try std.testing.expectError(error.CL1Audio, split(a, &x, 48000, &out, &rest, &monitor));
    try std.testing.expectError(error.CL1Rate, split(a, &x, 0, &out, &rest, &monitor));
}
