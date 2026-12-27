
We want to create a new shell and library features for djs within the daw. This can in effect work as a new view with its own modular path where we can add effects from our library and build our own modular dj mixer and set up. We can start with support up to 6 total decks. Also this will allow djs to manage their songs create remixes and new arrangements all from one place instead of having to work in a bunch of differnt softwares. We will need to add supoprt for common dj controller for the decks and mappings. 

## Build and run
From the extracted directory with Zig 0.14.1 on PATH, run the following on Linux or macOS. On Windows use relay.exe for the executable.

    zig test tests.zig
    zig build-exe main.zig -O ReleaseFast -femit-bin=relay
    ./relay analyze input.wav > analysis.json
    ./relay grid input.wav 128 0.137 > corrected.json
    ./relay stretch input.wav slower.wav 1.25

Use standard mono/stereo RIFF PCM16 WAV, 8–96 kHz on little-endian machines, up to 1 GiB input. Files are held in memory. Supply a new output path. The WAV writer refuses to replace an existing file. JSON goes to standard output. Null estimates indicate insufficient evidence. The manual grid starts at the supplied beat in seconds. It only changes the JSON. No audio is moved.

## Algorithm notes
- beats.zig measures positive changes in short-window RMS across both channels. It folds detected attacks over candidate periods from 60 to 180 BPM, refines a short-window estimate on the full track and fits aligned attacks to reduce drift. The grid extrapolates through intros. It assumes steady tempo and does not determine bar downbeats. Syncopation and half/double tempo can fool it. Grid.nearest supports future cue snapping.
- key.zig summarizes up to 64 half-second windows with a Hann window and Goertzel bank across MIDI frequencies 36–95, folds magnitudes into pitch classes, then ranks 24 weighted major/minor triads. It emits a name and Camelot code when the match is clear. This simple heuristic favors the dominant chord. Tuning drift, anti-phase stereo, relative keys and modulations can mislead it.
- stretch.zig uses waveform similarity overlap-add (WSOLA), 20 ms hops, a shared stereo lag and raised-cosine crossfades. Duration ratio = original BPM / target BPM. To go from 120 to 128 use 0.9375. Range 0.5–2, minimum about 80 ms for non-unity ratios. It aims to preserve pitch. Expect possible transient doubling, smearing or tail artifacts. For cue migration multiply time by the ratio then check transients manually.
- controls.zig preserves the previous Zig cue, MIDI message and PCM primitives as a separately tested module. No MIDI port or playback backend is attached. The CLI calls the analyzer and stretcher directly.
- wav.zig reads and writes PCM samples. Extra metadata chunks are not carried into the exported WAV.

## Validation and next steps
Zig tests cover synthetic clicks at 83, 120, 127.5 and 155 BPM, two isolated triads, silence, malformed input, duration and zero-crossing pitch on opposite-polarity stereo tones, and the controls module. The 440 Hz test allows 3 Hz of counting error. No full-track accuracy or subjective quality benchmark yet. A native DAW should run analysis on background workers, persist manual grid edits alongside hot cues, and use preallocated streaming buffers for live stretch.

Mixxx reference interfaces consulted for module separation
- https://github.com/mixxxdj/mixxx/blob/main/src/analyzer/analyzerbeats.h
- https://github.com/mixxxdj/mixxx/blob/main/src/analyzer/analyzerkey.h

## main.zig

```zig
const std = @import("std");
const wav = @import("wav.zig");
const beats = @import("beats.zig");
const key = @import("key.zig");
const stretch = @import("stretch.zig");
comptime {
    if (@import("builtin").target.cpu.arch.endian() != .little) @compileError("Requires little-endian target");
}
pub fn main() !void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const args = try std.process.argsAlloc(a);
    const eq = std.mem.eql;
    if (args.len < 3) {
        std.debug.print("relay analyze input.wav | grid input.wav bpm anchor_seconds | stretch input.wav output.wav duration_ratio\n", .{});
        return error.Usage;
    }
    const buf = try std.fs.cwd().readFileAlloc(a, args[2], 1024 * 1024 * 1024);
    const s = try wav.parse(buf);
    const out = std.io.getStdOut().writer();
    if (eq(u8, args[1], "stretch") and args.len == 5) {
        const data = try stretch.render(a, s, try std.fmt.parseFloat(f64, args[4]));
        return wav.write(args[3], .{ .rate = s.rate, .channels = s.channels, .data = data });
    }
    var g: ?beats.Grid = null;
    if (eq(u8, args[1], "grid") and args.len == 5) {
        const bpm = try std.fmt.parseFloat(f64, args[3]);
        const anchor = try std.fmt.parseFloat(f64, args[4]);
        if (!(bpm >= 20 and bpm <= 400 and anchor >= 0 and anchor < @as(f64, @floatFromInt(s.frames())) / @as(f64, @floatFromInt(s.rate)))) return error.BadGrid;
        g = .{ .bpm = bpm, .anchor = anchor, .score = 0 };
    } else if (eq(u8, args[1], "analyze") and args.len == 3) {
        g = try beats.detect(a, s);
    } else return error.Usage;
    const duration = @as(f64, @floatFromInt(s.frames())) / @as(f64, @floatFromInt(s.rate));
    try out.print("{{\"duration_seconds\":{d:.6},\"key\":", .{duration});
    if (key.detect(s)) |k| try out.print("\"{s} {s}\",\"camelot\":\"{d}{s}\"", .{ k.root, k.mode, k.camelot, k.letter }) else try out.writeAll("null,\"camelot\":null");
    if (g) |grid| {
        try out.print(",\"bpm\":{d:.3},\"beats_seconds\":[", .{grid.bpm});
        var i: usize = 0;
        while (grid.time(i) < duration) : (i += 1) {
            if (i != 0) try out.writeByte(',');
            try out.print("{d:.6}", .{grid.time(i)});
        }
        try out.writeAll("]}\n");
    } else try out.writeAll(",\"bpm\":null,\"beats_seconds\":[]}\n");
}
```

## wav.zig

```zig
const std = @import("std");
pub const Audio = struct {
    rate: usize,
    channels: usize,
    data: []const i16,
    pub fn frames(s: Audio) usize {
        return s.data.len / s.channels;
    }
    pub fn mono(s: Audio, i: usize) f64 {
        const j = i * s.channels;
        return (@as(f64, @floatFromInt(s.data[j])) + @as(f64, @floatFromInt(s.data[j + s.channels - 1]))) / 65536;
    }
};
fn get(comptime T: type, b: []const u8, i: usize) T {
    return std.mem.readInt(T, b[i..][0..@sizeOf(T)], .little);
}
pub fn parse(b: []const u8) !Audio {
    if (b.len < 12 or !std.mem.eql(u8, b[0..4], "RIFF") or !std.mem.eql(u8, b[8..12], "WAVE")) return error.BadWave;
    var i: usize = 12;
    var rate: usize = 0;
    var ch: usize = 0;
    while (i + 8 <= b.len) {
        const tag = b[i..][0..4];
        const n: usize = get(u32, b, i + 4);
        i += 8;
        if (n > b.len - i) return error.Truncated;
        if (std.mem.eql(u8, tag, "fmt ")) {
            if (n < 16 or get(u16, b, i) != 1 or get(u16, b, i + 14) != 16) return error.NeedPCM16;
            rate = get(u32, b, i + 4);
            ch = get(u16, b, i + 2);
            if (ch < 1 or ch > 2 or rate < 8000 or rate > 96000) return error.UnsupportedFormat;
        }
        if (std.mem.eql(u8, tag, "data")) {
            if (ch == 0 or n == 0 or n % (2 * ch) != 0) return error.InvalidFrames;
            return .{ .rate = rate, .channels = ch, .data = std.mem.bytesAsSlice(i16, @as([]align(2) const u8, @alignCast(b[i..][0..n]))) };
        }
        i += n + n % 2;
    }
    return error.MissingData;
}
pub fn write(path: []const u8, s: Audio) !void {
    const bytes = std.mem.sliceAsBytes(s.data);
    if (bytes.len > 4294967259) return error.TooLarge;
    const f = try std.fs.cwd().createFile(path, .{ .exclusive = true });
    defer f.close();
    errdefer std.fs.cwd().deleteFile(path) catch {};
    const w = f.writer();
    try w.writeAll("RIFF");
    try w.writeInt(u32, @intCast(bytes.len + 36), .little);
    try w.writeAll("WAVEfmt ");
    try w.writeInt(u32, 16, .little);
    try w.writeInt(u16, 1, .little);
    try w.writeInt(u16, @intCast(s.channels), .little);
    try w.writeInt(u32, @intCast(s.rate), .little);
    try w.writeInt(u32, @intCast(s.rate * s.channels * 2), .little);
    try w.writeInt(u16, @intCast(s.channels * 2), .little);
    try w.writeInt(u16, 16, .little);
    try w.writeAll("data");
    try w.writeInt(u32, @intCast(bytes.len), .little);
    try w.writeAll(bytes);
}
```

## beats.zig

```zig
const std = @import("std");
const Audio = @import("wav.zig").Audio;
fn f(x: usize) f64 {
    return @floatFromInt(x);
}
pub const Grid = struct {
    bpm: f64,
    anchor: f64,
    score: f64,
    pub fn time(g: Grid, i: usize) f64 {
        return g.anchor + 60 * f(i) / g.bpm;
    }
    pub fn nearest(g: Grid, t: f64) f64 {
        return g.anchor + @max(0, @round((t - g.anchor) * g.bpm / 60)) * 60 / g.bpm;
    }
};
const Hit = struct { time: f64, weight: f64 };
// Fold attacks onto a circular beat. Weight the strongest neighborhood
// against both total attacks and expected beat count to reject double time.
fn evaluate(hits: []const Hit, bpm: f64) Grid {
    var bins = [_]f64{0} ** 64;
    const period = 60 / bpm;
    var total: f64 = 0;
    for (hits) |h| {
        const i: usize = @intFromFloat(@round(h.time / period * 64));
        bins[i % 64] += h.weight;
        total += h.weight;
    }
    var best: f64 = 0;
    var index: usize = 0;
    for (0..64) |i| {
        const v = bins[i] + 0.85 * (bins[(i + 63) % 64] + bins[(i + 1) % 64]) + 0.45 * (bins[(i + 62) % 64] + bins[(i + 2) % 64]);
        if (v > best) {
            best = v;
            index = i;
        }
    }
    var phase = f(index) / 64;
    var delta: f64 = 0;
    var mass: f64 = 0;
    for (hits) |h| {
        const d = h.time / period - phase;
        const r = d - @round(d);
        if (@abs(r) < 0.04) {
            delta += r * h.weight;
            mass += h.weight;
        }
    }
    if (mass > 0) phase += delta / mass;
    phase = @mod(phase, 1);
    if (phase > 0.99) phase = 0;
    const span = hits[hits.len - 1].time - hits[0].time;
    return .{ .bpm = bpm, .anchor = phase * period, .score = best / total * @sqrt(f(hits.len) / (1 + span / period)) };
}
pub fn detect(a: std.mem.Allocator, s: Audio) !?Grid {
    var hits = std.ArrayList(Hit).init(a);
    defer hits.deinit();
    const hop = s.rate / 200;
    var prev: f64 = 0;
    var avg: f64 = 0;
    var i: usize = 0;
    while (i + hop <= s.frames()) : (i += hop) {
        var energy: f64 = 0;
        for (s.data[i * s.channels .. (i + hop) * s.channels]) |v| {
            const x: f64 = @floatFromInt(v);
            energy += x * x;
        }
        const rms = @sqrt(energy / f(hop * s.channels)) / 32768;
        const flux = @max(0, rms - prev);
        if (flux > 0.006 and flux > avg * 3 and (hits.items.len == 0 or f(i) / f(s.rate) - hits.items[hits.items.len - 1].time > 0.06))
            try hits.append(.{ .time = f(i) / f(s.rate), .weight = @sqrt(flux) });
        prev = rms;
        avg = avg * 0.96 + flux * 0.04;
    }
    if (hits.items.len < 5) return null;
    const h = hits.items;
    var k: usize = 0;
    while (k < h.len and h[k].time - h[0].time < 30) : (k += 1) {}
    if (k < 5) return null;
    var best = Grid{ .bpm = 0, .score = 0, .anchor = 0 };
    for (0..2401) |j| {
        const g = evaluate(h[0..k], 60 + f(j) * 0.05);
        if (g.score > best.score) best = g;
    }
    const center = best.bpm;
    best.score = 0;
    for (0..201) |j| {
        const g = evaluate(h, std.math.clamp(center - 0.1 + f(j) * 0.001, 60, 180));
        if (g.score > best.score) best = g;
    }
    if (best.score < 0.25) return null;
    // Fit a line to aligned attacks to reduce accumulated grid drift.
    var count: f64 = 0;
    var sx: f64 = 0;
    var sy: f64 = 0;
    var xx: f64 = 0;
    var xy: f64 = 0;
    for (h) |hit| {
        const x = (hit.time - best.anchor) * best.bpm / 60;
        const j = @round(x);
        if (@abs(x - j) > 0.065) continue;
        count += 1;
        sx += j;
        sy += hit.time;
        xx += j * j;
        xy += j * hit.time;
    }
    if (count >= 5 and count * xx > sx * sx) {
        const period = (count * xy - sx * sy) / (count * xx - sx * sx);
        if (period > 0 and @abs(60 / period - best.bpm) < 0.2) {
            best.bpm = std.math.clamp(60 / period, 60, 180);
            best.anchor = @mod((sy - period * sx) / count, period);
            if (period - best.anchor < 0.005) best.anchor = 0;
        }
    }
    return best;
}
```

## key.zig

```zig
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
```

## stretch.zig

```zig
const std = @import("std");
const Audio = @import("wav.zig").Audio;
fn f(x: usize) f64 {
    return @floatFromInt(x);
}
// Normalized overlap correlation summed across channels, sharing one lag.
fn match(s: Audio, out: []i16, at: usize, start: usize, n: usize) f64 {
    var xy: f64 = 0;
    var xx: f64 = 0;
    var yy: f64 = 0;
    var j: usize = 0;
    while (j < n) : (j += 4) {
        for (0..s.channels) |c| {
            const x: f64 = @floatFromInt(out[(at + j) * s.channels + c]);
            const y: f64 = @floatFromInt(s.data[(start + j) * s.channels + c]);
            xy += x * y;
            xx += x * x;
            yy += y * y;
        }
    }
    return xy / @sqrt(1 + xx * yy);
}
pub fn render(a: std.mem.Allocator, s: Audio, ratio: f64) ![]i16 {
    if (!std.math.isFinite(ratio) or ratio < 0.5 or ratio > 2) return error.InvalidDurationRatio;
    if (ratio == 1) return a.dupe(i16, s.data);
    const hop = s.rate / 50;
    const radius = s.rate / 100;
    if (s.frames() < 4 * hop) return error.TooShort;
    const frames: usize = @intFromFloat(@round(f(s.frames()) * ratio));
    const out = try a.alloc(i16, frames * s.channels);
    @memcpy(out[0 .. 2 * hop * s.channels], s.data[0 .. 2 * hop * s.channels]);
    var at = hop;
    while (at + hop < frames) : (at += hop) {
        const n = @min(2 * hop, frames - at);
        const nominal: usize = @intFromFloat(@round(f(at) / ratio));
        const center = @min(nominal, s.frames() - n);
        const lo = center -| radius;
        const hi = @min(s.frames() - n, center + radius);
        var best = center;
        var score: f64 = -2;
        for ([_]usize{ 8, 1 }) |step| {
            var k = if (step == 8) lo else @max(lo, best -| 8);
            const end = if (step == 8) hi else @min(hi, best + 8);
            while (k <= end) : (k += step) {
                const v = match(s, out, at, k, hop) - 0.025 * @abs(f(k) - f(center)) / f(radius);
                if (v > score) {
                    score = v;
                    best = k;
                }
            }
        }
        for (0..n) |j| {
            const weight = if (j < hop) 0.5 - 0.5 * @cos(std.math.pi * f(j) / f(hop)) else 1;
            for (0..s.channels) |c| {
                const p = (at + j) * s.channels + c;
                const y: f64 = @floatFromInt(s.data[(best + j) * s.channels + c]);
                if (j >= hop) {
                    out[p] = s.data[(best + j) * s.channels + c];
                    continue;
                }
                const x: f64 = @floatFromInt(out[p]);
                out[p] = @intFromFloat(@round(x + (y - x) * weight));
            }
        }
    }
    return out;
}
```

## controls.zig

```zig
const std = @import("std");
const N = 16384;
var pcm: [N]f32 = undefined;
var packed_pcm: [N]i16 = undefined;
var cues = [_][8]f64{[_]f64{-1} ** 8} ** 2;

export fn input() [*]f32 {
    return &pcm;
}
export fn encode(n: usize) [*]i16 {
    for (0..@min(N, n)) |i| {
        const f = std.math.clamp(pcm[i], -1, 1);
        packed_pcm[i] = if (std.math.isFinite(f)) @intFromFloat(@round(f * (if (f < 0) @as(f32, 32768) else @as(f32, 32767)))) else 0;
    }
    return &packed_pcm;
}
export fn peak(n: usize) f32 {
    var p: f32 = 0;
    for (pcm[0..@min(n, N)]) |s| p = @max(p, @abs(s));
    return p;
}
// Seconds survive changes in playback sample rate. Negative means empty.
export fn cue(deck: u32, slot: u32, seconds: f64, mode: u32) f64 {
    if (deck >= 2 or slot >= 8) return -1;
    const value = &cues[deck][slot];
    if (mode == 1) value.* = seconds;
    if (mode == 2) value.* = -1;
    return value.*;
}
export fn fade(x: f64) f64 {
    return @sin(std.math.clamp(x, 0, 1) * std.math.pi / 2.0);
}
// MIDI channels 1/2 target decks A/B. 1=play, 2=home, 3..10=cues,
// 11=volume, 12=crossfader. Ignore releases and unrelated messages.
export fn midi(status: u32, key: u32, value: u32) u32 {
    if ((status & 15) > 1 or value > 127) return 0;
    if (status & 240 == 144 and value > 0) {
        if (key == 44) return 1;
        if (key == 45) return 2;
        if (key >= 36 and key <= 43) return key - 33;
    }
    if (status & 240 == 176) {
        if (key == 7) return 11;
        if (key == 8) return 12;
    }
    return 0;
}
test "hot cues are isolated" {
    _ = cue(1, 0, 2.5, 1);
    try std.testing.expect(cue(0, 0, 0, 0) == -1 and cue(1, 0, 0, 0) == 2.5);
    try std.testing.expect(cue(1, 0, 0, 2) == -1);
}
test "midi release and channel filter" {
    try std.testing.expect(midi(145, 36, 90) == 3 and midi(144, 36, 0) == 0 and midi(146, 44, 1) == 0 and midi(176, 7, 0) == 11);
}
test "peak and clipping" {
    pcm[0] = -1.2;
    pcm[1] = 1;
    const s = encode(2);
    try std.testing.expect(s[0] == -32768 and s[1] == 32767 and peak(2) > 1);
}
test "equal power" {
    try std.testing.expectApproxEqAbs(@as(f64, 1), fade(0.5) * fade(0.5) * 2, 1e-10);
}
```

## tests.zig

```zig
const std = @import("std");
const wav = @import("wav.zig");
const beats = @import("beats.zig");
const key = @import("key.zig");
const stretch = @import("stretch.zig");
const a = std.testing.allocator;
const expect = std.testing.expect;
fn f(i: usize) f64 {
    return @floatFromInt(i);
}
test {
    _ = @import("controls.zig");
}
test "click grids with phase offset" {
    const rate = 44100;
    const data = try a.alloc(i16, rate * 18);
    defer a.free(data);
    for ([_]f64{ 83, 120, 127.5, 155 }) |tempo| {
        @memset(data, 0);
        var k: usize = 0;
        while (true) : (k += 1) {
            const j: usize = @intFromFloat((0.137 + 60 * f(k) / tempo) * rate);
            if (j + 200 >= data.len) break;
            @memset(data[j .. j + 200], 18000);
        }
        const grid = (try beats.detect(a, .{ .rate = rate, .channels = 1, .data = data })).?;
        std.debug.print(" {d} -> {d:.3}, offset {d:.4}s\n", .{ tempo, grid.bpm, grid.anchor });
        try expect(@abs(grid.bpm - tempo) < 0.12);
        try expect(@abs(grid.time(k - 1) - (0.137 + 60 * f(k - 1) / tempo)) < 0.012);
    }
}
test "isolated major and minor chord spectra" {
    const data = try a.alloc(i16, 48000);
    defer a.free(data);
    for ([_][3]f64{ .{ 261.626, 329.628, 391.995 }, .{ 220, 261.626, 329.628 } }, 0..) |freqs, k| {
        for (data, 0..) |*x, i| {
            var sum: f64 = 0;
            for (freqs) |hz| sum += @sin(2 * std.math.pi * hz * f(i) / 48000);
            x.* = @intFromFloat(sum * 5000);
        }
        const result = key.detect(.{ .data = data, .rate = 48000, .channels = 1 }).?;
        try expect(result.camelot == 8 and result.letter[0] == if (k == 0) @as(u8, 'B') else 'A');
    }
}
test "silence and truncated data" {
    const samples = [_]i16{0} ** 8000;
    const s = wav.Audio{ .rate = 8000, .channels = 1, .data = &samples };
    try expect(key.detect(s) == null and try beats.detect(a, s) == null);
    try std.testing.expectError(error.BadWave, wav.parse("junk"));
}
test "stereo WSOLA length pitch and phase" {
    const rate = 48000;
    const data = try a.alloc(i16, rate * 2);
    defer a.free(data);
    for (0..rate) |i| {
        data[i * 2] = @intFromFloat(15000 * @sin(2 * std.math.pi * 440 * f(i) / rate));
        data[i * 2 + 1] = -data[i * 2];
    }
    const s = wav.Audio{ .data = data, .channels = 2, .rate = rate };
    for ([_]f64{ 0.8, 1, 1.25 }) |ratio| {
        const y = try stretch.render(a, s, ratio);
        defer a.free(y);
        try expect(f(y.len) == f(data.len) * ratio);
        var n: usize = 0;
        for (1..y.len / 2) |j| {
            if (y[j * 2] >= 0 and y[j * 2 - 2] < 0) n += 1;
            try expect(y[j * 2] == -y[j * 2 + 1]);
        }
        std.debug.print(" duration {d}x -> {d:.2} Hz\n", .{ ratio, f(n) / ratio });
        try expect(@abs(f(n) / ratio - 440) < 3);
    }
}
```
