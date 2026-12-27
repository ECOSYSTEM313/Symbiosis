const std = @import("std");
const Audio = @import("wav.zig").Audio;
fn f(x: usize) f64 {
    return @floatFromInt(x);
}
const names = [_][]const u8{ "C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B" };
const wheel = [_]usize{ 8, 3, 10, 5, 12, 7, 2, 9, 4, 11, 6, 1 };
pub const Key = struct { root: []const u8, mode: []const u8, camelot: u8, letter: []const u8, margin: f64 };
pub fn detect(s: Audio) ?Key {
    const size = s.rate / 2;
    if (s.frames() < size) return null;
    const windows = @min(64, s.frames() / size);
    var chroma = [_]f64{0} ** 12;
    // Goertzel bank over Hann-windowed half-second segments.
    for (0..windows) |w| {
        const start = (s.frames() - size) * w / @max(1, windows - 1);
        var buf: [48000]f64 = undefined;
        for (0..size) |j| buf[j] = s.mono(start + j) * (0.5 - 0.5 * @cos(2 * std.math.pi * f(j) / f(size)));
        for (36..96) |note| {
            const hz = 440 * std.math.pow(f64, 2, (f(note) - 69) / 12);
            const c = 2 * @cos(2 * std.math.pi * hz / f(s.rate));
            var x: f64 = 0;
            var y: f64 = 0;
            for (buf[0..size]) |sample| {
                const z = sample + c * x - y;
                y = x;
                x = z;
            }
            chroma[note % 12] += @sqrt(@max(0, x * x + y * y - c * x * y));
        }
    }
    var sum: f64 = 0;
    for (chroma) |v| sum += v;
    if (sum < 0.001) return null;
    var best: f64 = -1;
    var second: f64 = -1;
    var winner: usize = 0;
    for (0..24) |k| {
        const third: usize = if (k < 12) 4 else 3;
        const score = (chroma[k % 12] + 0.92 * chroma[(k + third) % 12] + 0.88 * chroma[(k + 7) % 12]) / sum;
        if (score > best) {
            second = best;
            best = score;
            winner = k;
        } else second = @max(second, score);
    }
    const minor = winner >= 12;
    if (best < 0.34 or best - second < 0.012) return null;
    return .{ .root = names[winner % 12], .mode = if (minor) "minor" else "major", .camelot = @intCast(wheel[(winner + @as(usize, if (minor) 3 else 0)) % 12]), .letter = if (minor) "A" else "B", .margin = best - second };
}
