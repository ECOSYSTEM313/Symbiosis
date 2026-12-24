//! Plays a sound from the browser once, past the rack and its effects.
const std = @import("std");
const sig = @import("signal.zig");
const Sound = @import("recording.zig");
const Pair = sig.Pair;
const both = sig.both;
const Preview = @This();
const Take = struct { serial: u32 = 0, sound: ?*Sound = null };

exchange: @import("exchange.zig").Exchange(Take) = .{ .slots = @splat(.{}) },
/// Main thread.
serial: u32 = 0,
/// Audio thread: the frame that comes next.
at: f64 = 0,
/// Beside a mix, a sound at full level is too loud.
const gain = 0.6;

/// Main thread. Takes the sound over. Null stops what plays.
pub fn give(p: *Preview, sound: ?*Sound) void {
    const old = p.exchange.slots[p.exchange.back].sound;
    p.serial +%= 1;
    p.exchange.publish(&.{ .serial = p.serial, .sound = sound });
    if (old) |s| s.release();
}
/// Main thread, when nobody plays it any more.
pub fn deinit(p: *Preview) void {
    for (&p.exchange.slots) |*x| if (x.sound) |s| s.release();
}
/// Audio thread.
pub fn mix(p: *Preview, rate: f32, out: []Pair) void {
    // What played until now fades out first, for its sound goes away.
    const leaves = p.exchange.waiting();
    if (p.exchange.current().sound) |s| {
        const long: f64 = @floatFromInt(s.frames.len);
        const step: f64 = s.rate / rate;
        for (out, 0..) |*y, i| {
            if (p.at >= long) break;
            const share = if (leaves) 1 - @as(f32, @floatFromInt(i + 1)) / @as(f32, @floatFromInt(out.len)) else 1;
            y.* += read(s.frames, p.at) * both(gain * share);
            p.at += step;
        }
    }
    if (leaves) {
        _ = p.exchange.take();
        p.at = 0;
    }
}
/// A curve through the four frames around a place.
fn read(frames: []const Pair, at: f64) Pair {
    const k: i64 = @intFromFloat(@floor(at));
    const t: f32 = @floatCast(at - @floor(at));
    var x: [4]Pair = undefined;
    inline for (&x, 0..) |*y, i| {
        const n = k - 1 + @as(i64, i);
        y.* = if (n >= 0 and n < frames.len) frames[@intCast(n)] else both(0);
    }
    const c = (x[2] - x[0]) * both(0.5);
    const v = x[1] - x[2];
    const w = c + v;
    const a = w + v + (x[3] - x[1]) * both(0.5);
    return ((a * both(t) - (w + a)) * both(t) + c) * both(t) + x[1];
}

test "a sound plays once at its own speed, and another one takes over without a click" {
    const alloc = std.testing.allocator;
    const tone = struct {
        fn f(a: std.mem.Allocator, rate: f32, hz: f32, frames: usize) !*Sound {
            const x = try a.alloc(Pair, frames);
            for (x, 0..) |*y, i| y.* = both(@sin(@as(f32, @floatFromInt(i)) * hz * 2 * std.math.pi / rate));
            return .init(a, "Tone.wav", rate, x);
        }
    }.f;
    var p = Preview{};
    defer p.deinit();
    var out: [512]Pair = @splat(both(0));
    p.mix(48000, &out);
    try std.testing.expectEqual(both(0), out[100]);
    p.give(try tone(alloc, 24000, 500, 2400));
    p.mix(48000, &out);
    // Half the rate, so that it takes twice as many frames.
    var heard: usize = 0;
    var last: f32 = 0;
    for (0..12) |_| {
        @memset(&out, both(0));
        p.mix(48000, &out);
        for (out) |x| {
            try std.testing.expect(@abs(x[0] - last) < 0.06);
            last = x[0];
            heard += @intFromBool(@abs(x[0]) > 0);
        }
    }
    try std.testing.expect(heard > 4700 and heard <= 4801);
    // One after the other, faster than the audio thread looks.
    for (0..5) |_| p.give(try tone(alloc, 48000, 300, 48000));
    for (0..3) |_| p.mix(48000, &out);
    try std.testing.expect(p.at > 512);
    p.give(null);
    for (0..2) |_| {
        @memset(&out, both(0));
        p.mix(48000, &out);
    }
    try std.testing.expectEqual(both(0), out[0]);
}
