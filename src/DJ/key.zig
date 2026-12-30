const std = @import("std");
const Audio = @import("wav.zig").Audio;

fn f(x: usize) f64 {
    return @floatFromInt(x);
}

const names = [_][]const u8{ "C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B" };
const wheel = [_]usize{ 8, 3, 10, 5, 12, 7, 2, 9, 4, 11, 6, 1 };

/// Static text, shared by the analyzer and the library on disk.
pub const Label = struct { name: []const u8, code: []const u8 };
const labels = blk: {
    var table: [24]Label = undefined;
    for (&table, 0..) |*e, k| {
        const minor = k >= 12;
        const index = (k + if (minor) 3 else 0) % 12;
        e.* = .{
            .name = names[k % 12] ++ if (minor) "m" else "",
            .code = std.fmt.comptimePrint("{d}{s}", .{ wheel[index], if (minor) "A" else "B" }),
        };
    }
    break :blk table;
};
/// All of them, for those who read keys from elsewhere.
pub fn all() []const Label {
    return &labels;
}
pub fn lookup(name: []const u8) ?Label {
    for (labels) |e| if (std.mem.eql(u8, name, e.name)) return e;
    return null;
}

pub const Key = struct {
    root: []const u8,
    mode: []const u8,
    camelot: u8,
    letter: []const u8,
    margin: f64,
    label: Label,
};

pub fn detect(s: Audio) ?Key {
    return detectStream(s);
}

/// Analyze an interleaved PCM file or a native DAW recording without
/// duplicating the sound. Reduce the rate for the 65–1976 Hz bank, with a
/// box average before decimation. Group four independent filters at a time.
pub fn detectStream(s: anytype) ?Key {
    if (s.rate < 4000) return null;
    const skip = @max(1, s.rate / 8000);
    const size = s.rate / (2 * skip);
    const span = size * skip;
    if (s.frames() < span) return null;
    const windows = @min(64, s.frames() / span);
    var chroma: [12]f64 = @splat(0);
    var hann: [8000]f64 = undefined;
    for (hann[0..size], 0..) |*v, j| v.* = (0.5 - 0.5 * @cos(2 * std.math.pi * f(j) / f(size))) / f(skip);

    const V = @Vector(4, f64);
    var bank: [15]V = undefined;
    for (&bank, 0..) |*c, group| {
        inline for (0..4) |lane| {
            const note = 36 + 4 * group + lane;
            const hz = 440 * std.math.pow(f64, 2, (f(note) - 69) / 12);
            c[lane] = 2 * @cos(2 * std.math.pi * hz * f(skip) / f(s.rate));
        }
    }
    for (0..windows) |w| {
        const start = (s.frames() - span) * w / @max(1, windows - 1);
        var buf: [8000]f64 = undefined;
        for (buf[0..size], 0..) |*sample, j| {
            var sum: f64 = 0;
            for (0..skip) |i| sum += s.mono(start + j * skip + i);
            sample.* = sum * hann[j];
        }
        for (bank, 0..) |c, group| {
            var x: V = @splat(0);
            var y: V = @splat(0);
            for (buf[0..size]) |sample| {
                const z = @mulAdd(V, c, x, @splat(sample)) - y;
                y = x;
                x = z;
            }
            const magnitudes = @sqrt(@max(@as(V, @splat(0)), x * x + y * y - c * x * y));
            inline for (0..4) |lane| chroma[(4 * group + lane) % 12] += magnitudes[lane];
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
    return .{ .root = names[winner % 12], .mode = if (minor) "minor" else "major", .camelot = @intCast(wheel[(winner + @as(usize, if (minor) 3 else 0)) % 12]), .letter = if (minor) "A" else "B", .margin = best - second, .label = labels[winner] };
}
