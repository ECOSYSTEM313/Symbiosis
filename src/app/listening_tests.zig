//! Reproducible listening checks. Set SYMBIOSIS_LISTEN to a new directory
//! to keep the exact signals checked here as aligned 24-bit WAVs.
const std = @import("std");
const fx = @import("fx");
const starling = @import("starling");
const Session = @import("session.zig");
const Ready = @import("voice.zig").Ready;
const Writer = @import("writer.zig");
const Pair = @import("../rack/signal.zig").Pair;
const alloc = std.testing.allocator;
const io = std.testing.io;
const expect = std.testing.expect;
const rate = 48000;

fn check(folder: ?[]const u8, name: []const u8, frames: []const Pair) !void {
    var peak: f32 = 0;
    for (frames) |x| {
        try expect(std.math.isFinite(x[0]) and std.math.isFinite(x[1]));
        peak = @max(peak, @reduce(.Max, @abs(x)));
    }
    errdefer std.debug.print("{s} peak {d}\n", .{ name, peak });
    try expect(peak > 0.001 and peak < 1);
    const path = try std.fs.path.join(alloc, &.{ folder orelse return, name });
    defer alloc.free(path);
    const w = try Writer.create(io, alloc, path, .{ .rate = rate, .frames = frames.len });
    w.put(frames) catch |e| {
        w.abandon();
        return e;
    };
    try w.finish();
}

test "listening checks for the eight polysynths, Hush and spectral voice" {
    const folder = std.testing.environ.getAlloc(alloc, "SYMBIOSIS_LISTEN") catch |e| switch (e) {
        error.EnvironmentVariableMissing => null,
        else => return e,
    };
    defer if (folder) |path| alloc.free(path);
    if (folder) |path| try std.Io.Dir.cwd().createDir(io, path, .default_dir);

    const out = try alloc.alloc(Pair, 3 * rate + fx.spectrum.delay);
    defer alloc.free(out);
    for ([_]Ready{ .hornbill, .stork, .fjord, .monsoon, .tidepool, .baobab, .firefly, .lantern }) |key| {
        const s = try Session.create(alloc, rate);
        defer s.destroy();
        _ = try s.load(0, .{ .ready = key }, null);
        try expect(s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 57, .velocity = 100 }));
        s.engine.render(out[0..rate]);
        try expect(s.engine.inbox.push(.{ .time = 0, .on = false, .pitch = 57, .velocity = 0 }));
        s.engine.render(out[rate .. 3 * rate]);
        var buf: [64]u8 = undefined;
        try check(folder, try std.fmt.bufPrint(&buf, "{t}.wav", .{key}), out[0 .. 3 * rate]);
    }

    // A synthetic vowel with a quiet lead-in for the noise estimator.
    const clean = try alloc.alloc(Pair, 3 * rate);
    defer alloc.free(clean);
    const input = try alloc.alloc(Pair, out.len);
    defer alloc.free(input);
    var random = std.Random.DefaultPrng.init(72);
    for (clean, 0..) |*x, i| {
        const t = @as(f64, @floatFromInt(i)) / rate;
        const env = std.math.clamp(@min(t - 0.8, 2.8 - t) * 12, 0, 1);
        const phase = std.math.tau * 180 * t + 0.25 * @sin(std.math.tau * 5 * t);
        x.* = @splat(@floatCast(env * (0.15 * @sin(phase) + 0.08 * @sin(3 * phase) + 0.045 * @sin(7 * phase))));
        input[i] = x.* + Pair{ random.random().floatNorm(f32), random.random().floatNorm(f32) } * @as(Pair, @splat(0.015));
    }
    @memset(input[clean.len..], @splat(0));
    const Hush = fx.Effect(.denoiser);
    const hush = try Hush.create(alloc, rate);
    defer hush.destroy(alloc);
    var values: [Hush.list.len]f32 = undefined;
    for (&values, Hush.list) |*v, p| v.* = @floatFromInt(p.initial);
    const clock = fx.Clock{ .rate = rate, .frames = 64 };
    var i: usize = 0;
    while (i < input.len) : (i += clock.frames) {
        hush.begin(&values, &clock);
        hush.run(&values, &.{ .audio = input[i..][0..64], .clock = &clock }, out[i..][0..64], null);
    }
    const treated = out[Hush.behind(&values, rate)..];
    var before: f64 = 0;
    var after: f64 = 0;
    for (clean, input[0..clean.len], treated) |x, noisy, y| {
        before += @reduce(.Add, (noisy - x) * (noisy - x));
        after += @reduce(.Add, (y - x) * (y - x));
    }
    try expect(after < before / 2);
    try check(folder, "01-reference.wav", clean);
    try check(folder, "02-noisy.wav", input[0..clean.len]);
    try check(folder, "03-hush.wav", treated);
    var watch = starling.Watch{};
    var parts = try starling.Partials.of(alloc, clean, rate, &watch);
    defer parts.deinit();
    try expect(parts.voiced() > 0.5);
    const up = try parts.rebuild(clean, .{ .semitones = 4 });
    defer alloc.free(up);
    try check(folder, "04-voice-up-four.wav", up);
}
