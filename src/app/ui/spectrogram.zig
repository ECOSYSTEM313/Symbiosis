//! An audio clip as a spectrogram: time goes across as in the waveform, pitch goes up, and
//! the brighter a place is, the more sound there is of it. A click stands as a line from
//! bottom to top, and a wrong note as a stripe at the wrong height.
const std = @import("std");
const fx = @import("fx");
const Screen = @import("../screen.zig");
const Tape = @import("../../rack/tape.zig");
const Area = @import("style.zig").Area;
const Spectra = @This();
const Pair = @Vector(2, f32);

/// Whether the clip editor shows sounds this way. It belongs to the window, not to the song.
on: bool = false,
/// Made when it is first looked at.
held: ?*Data = null,
/// What the picture was made of.
key: ?u64 = null,
/// True only while the visible clip needs another redraw.
pending: bool = false,
/// The GPU needs a fresh row mask for each increment of the picture.
edition: u32 = 0,
/// How many pictures there have been.
turn: u32 = 0,

const size = 2048;
/// Half of a window, so that every frame counts fully in one of them.
const step = size / 2;
/// Limit the work per redraw, without leaving gaps in long recordings.
const budget = 192;
pub const rows = 96;
pub const wide = 4096;
/// The lowest and highest pitch there is room for, in Hz.
const lowest = 40.0;
const highest = 20000.0;
/// A sine at full level is 0 dB. Below the first it is dark, above the second it is as bright as
/// it gets.
const cold = -90.0;
const hot = -9.0;

/// What one point of the width plays.
pub const Span = struct {
    sound: ?*const Tape.Sound = null,
    from: i64 = 0,
    to: i64 = 0,
    level: f32 = 0,
};

pub const Data = struct {
    fourier: fx.spectrum.Transform(size),
    re: [size]f32,
    im: [size]f32,
    spans: [wide]Span,
    cells: [rows][wide]u8,
    /// Power before gain and fades, so a level edit need not repeat the transforms.
    peaks: [wide][rows]f32,
    levels: [wide]f32,
    /// Column numbers only. Each redraw supplies fresh pointers to the sounds.
    queue: [wide]usize,
    head: usize,
    left: usize,
    done: [wide]usize,
    /// How many points across there are now.
    columns: usize,
    /// Of what comes now, only a shade is wanted: it is not heard.
    faint: bool,

    /// One device pixel plays these frames of a sound.
    pub fn add(d: *Data, pixel: i32, sound: *const Tape.Sound, from: i64, to: i64, level: f32) void {
        if (pixel < 0) return;
        const i: usize = @intCast(@divFloor(pixel, 2));
        if (i >= d.columns) return;
        const start = @max(0, from);
        const end = @min(@as(i64, @intCast(sound.frames.len)), @max(to, from + 1));
        if (end <= start) return;
        const quiet = if (d.faint) level / 4 else level;
        const s = &d.spans[i];
        if (s.sound != sound) {
            s.* = .{ .sound = sound, .from = start, .to = end, .level = quiet };
        } else {
            s.from = @min(s.from, start);
            s.to = @max(s.to, end);
        }
    }
};

pub fn deinit(s: *Spectra, alloc: std.mem.Allocator) void {
    if (s.held) |d| alloc.destroy(d);
    s.held = null;
}

/// Empties the columns for a new picture of this width. Without memory there is none.
pub fn begin(s: *Spectra, alloc: std.mem.Allocator, width: i32) ?*Data {
    const d = s.held orelse new: {
        const d = alloc.create(Data) catch return null;
        d.fourier.init();
        s.held = d;
        s.key = null;
        break :new d;
    };
    d.columns = @intCast(std.math.clamp(width, 0, wide));
    d.faint = false;
    @memset(d.spans[0..d.columns], .{});
    return d;
}

/// Draws what was gathered. It is only worked out again when something is different.
pub fn draw(s: *Spectra, g: *Screen, r: Area) void {
    const d = s.held orelse return;
    if (d.columns == 0) return;
    s.advance(d);
    const top = r.y * 2;
    const tall = r.h * 2;
    for (0..rows) |row| {
        const i: i32 = @intCast(row);
        const y = top + @divFloor(i * tall, rows);
        const h = top + @divFloor((i + 1) * tall, rows) - y;
        if (h <= 0) continue;
        // The upper half of the keys, so that they are not those of the analyser.
        const name: u64 = (1 << 28) | ((@as(u64, s.edition) * rows + row) & ((1 << 28) - 1));
        g.heat(r.x * 2, y, @intCast(d.columns * 2), h, d.cells[row][0..d.columns], name);
    }
}

fn mark(d: *const Data) u64 {
    var h = std.hash.Wyhash.init(d.columns);
    for (d.spans[0..d.columns]) |x| {
        const y = x.sound orelse {
            h.update(&.{0});
            continue;
        };
        // Another sound can come to lie where one was, so its frames and name count too.
        for ([_]u64{ @intFromPtr(y), @intFromPtr(y.frames.ptr), y.frames.len, @bitCast(x.from), @bitCast(x.to), @as(u32, @bitCast(y.rate)) }) |v| h.update(std.mem.asBytes(&v));
        h.update(y.path);
    }
    return h.final();
}

/// The bins that a row stands for, from the top row down.
fn band(row: usize, rate: f32) [2]f32 {
    const top = @min(highest, rate / 2);
    const each = std.math.log2(top / lowest) / rows;
    const under: f32 = @floatFromInt(rows - 1 - row);
    const one = rate / size;
    return .{ lowest * @exp2(under * each) / one, lowest * @exp2((under + 1) * each) / one };
}

/// Make a sparse preview across the whole width first. Then revisit each
/// column in turn until its entire span has been covered at half-window steps.
fn advance(s: *Spectra, d: *Data) void {
    const key = mark(d);
    const fresh = key != s.key;
    var changed = fresh;
    if (fresh) {
        s.key = key;
        d.head = 0;
        d.left = 0;
        for (&d.cells) |*row| @memset(row[0..d.columns], 0);
        for (0..16) |offset| {
            var i = offset;
            while (i < d.columns) : (i += 16) {
                if (d.spans[i].sound == null) continue;
                d.queue[d.left] = i;
                d.left += 1;
                d.done[i] = 0;
                d.levels[i] = d.spans[i].level;
                @memset(&d.peaks[i], 0);
            }
        }
    } else {
        for (d.spans[0..d.columns], 0..) |x, i| {
            if (x.sound == null or x.level == d.levels[i]) continue;
            changed = true;
            d.levels[i] = x.level;
            if (d.done[i] != 0) shade(d, i);
        }
    }
    if (changed) s.turn +%= 1;
    if (changed or d.left != 0) s.edition +%= 1;
    for (0..budget) |_| {
        if (d.left == 0) break;
        const i = d.queue[d.head];
        d.head = (d.head + 1) % wide;
        d.left -= 1;
        const x = d.spans[i];
        const span: usize = @intCast(x.to - x.from);
        const count = (span + step - 1) / step;
        // Begin at the middle, then wrap once. Every window contributes exactly once.
        const j = (d.done[i] + count / 2) % count;
        const middle = x.from + @as(i64, @intCast((2 * j + 1) * @as(u64, span) / (2 * count)));
        analyse(d, i, middle);
        d.done[i] += 1;
        if (d.done[i] < count) {
            d.queue[(d.head + d.left) % wide] = i;
            d.left += 1;
        }
    }
    s.pending = d.left != 0;
}

fn shade(d: *Data, i: usize) void {
    const level = d.levels[i];
    const unit = 4.0 / @as(f32, size * size) * level * level;
    for (&d.cells, d.peaks[i]) |*row, peak| {
        const db = 10 * std.math.log10(@max(1e-12, peak * unit));
        row[i] = @intFromFloat(std.math.clamp((db - cold) / (hot - cold), 0, 1) * 255);
    }
}

fn analyse(d: *Data, i: usize, middle: i64) void {
    const y = d.spans[i].sound.?;
    take(d, y, middle - size / 2);
    // Both sides went through as one complex sound.
    var power: [size / 2 + 1]f32 = undefined;
    for (&power, 0..) |*p, k| {
        const m = (size - k) % size;
        p.* = d.re[k] * d.re[k] + d.im[k] * d.im[k] + d.re[m] * d.re[m] + d.im[m] * d.im[m];
    }
    for (&d.peaks[i], 0..) |*peak, n| {
        const lo, const hi = band(n, y.rate);
        var most_here: f32 = 0;
        const first: usize = @intFromFloat(@ceil(lo));
        const past: usize = @intFromFloat(@min(@ceil(hi), size / 2 + 1));
        if (past > first) {
            for (power[first..past]) |p| most_here = @max(most_here, p);
        } else {
            // Narrower than the distance between two bins: in between them.
            const at = @min((lo + hi) / 2, size / 2 - 1);
            const k: usize = @intFromFloat(at);
            most_here = std.math.lerp(power[k], power[k + 1], at - @floor(at));
        }
        peak.* = @max(peak.*, most_here);
    }
    shade(d, i);
}

/// One window of a sound, which is silent before it begins and after it ends.
fn take(d: *Data, y: *const Tape.Sound, from: i64) void {
    const n: i64 = @intCast(y.frames.len);
    for (&d.re, &d.im, &d.fourier.window, 0..) |*a, *b, w, k| {
        const at = from + @as(i64, @intCast(k));
        const x: Pair = if (at < 0 or at >= n) @splat(0) else y.frames[@intCast(at)];
        // Twice the root of a raised cosine is the raised cosine.
        a.* = x[0] * w * w;
        b.* = x[1] * w * w;
    }
    d.fourier.run(&d.re, &d.im);
}

/// The row where a pitch lies.
fn rowOf(hz: f32, rate: f32) usize {
    for (0..rows) |n| if (hz >= band(n, rate)[0] * rate / size) return n;
    return rows - 1;
}

test "a spectrogram has a tone at its height and a click from bottom to top" {
    const alloc = std.testing.allocator;
    const rate = 48000;
    const frames = try alloc.alloc(Pair, rate);
    for (frames, 0..) |*f, i| {
        const t = @as(f32, @floatFromInt(i)) / rate;
        f.* = @splat(if (i < rate / 2) 0.5 * @sin(2 * std.math.pi * 1000 * t) else if (i == 3 * rate / 4) 1 else 0);
    }
    const y = try Tape.Sound.init(alloc, "test", rate, frames);
    defer y.release();
    var s = Spectra{};
    defer s.deinit(alloc);
    const d = s.begin(alloc, 100).?;
    for (0..200) |pixel| d.add(@intCast(pixel), y, @intCast(pixel * rate / 200), @intCast((pixel + 1) * rate / 200), 1);
    s.advance(d);
    // In the middle of the tone.
    var loudest: usize = 0;
    for (0..rows) |n| {
        if (d.cells[n][25] > d.cells[loudest][25]) loudest = n;
    }
    try std.testing.expect(@abs(@as(i32, @intCast(loudest)) - @as(i32, @intCast(rowOf(1000, rate)))) <= 1);
    // The click is in every row of its column, and there is nothing a while after it.
    for ([_]usize{ 2, rows / 2, rows - 2 }) |n| {
        try std.testing.expect(d.cells[n][75] > 60);
        try std.testing.expectEqual(0, d.cells[n][90]);
    }
}

test "a long spectrogram fills gaps over successive redraws and reuses the analysis for gain" {
    const alloc = std.testing.allocator;
    // At 3001 columns the former picture budget allowed just one window.
    const frames = try alloc.alloc(Pair, (budget + 1) * step);
    @memset(frames, @splat(0));
    frames[(budget / 2 - 1) * step + step / 2] = .{ 1, 0 };
    const y = try Tape.Sound.init(alloc, "click", 48000, frames);
    defer y.release();
    var s = Spectra{};
    defer s.deinit(alloc);
    const d = s.begin(alloc, 3001).?;
    d.add(0, y, 0, @intCast(frames.len), 1);
    s.advance(d);
    try std.testing.expect(s.pending);
    try std.testing.expectEqual(budget, d.done[0]);
    try std.testing.expectEqual(0, d.cells[2][0]);
    const first = s.edition;
    s.advance(d);
    try std.testing.expect(!s.pending and s.edition != first);
    try std.testing.expectEqual(budget + 1, d.done[0]);
    for (&d.cells) |*row| {
        try std.testing.expect(row[0] > 20);
        try std.testing.expectEqual(0, row[1]);
    }
    d.spans[0].level = 0;
    s.advance(d);
    try std.testing.expect(!s.pending);
    try std.testing.expectEqual(budget + 1, d.done[0]);
    try std.testing.expectEqual(0, d.cells[2][0]);
    // A different view while still filling must discard the old queue.
    d.add(2, y, 0, @intCast(frames.len), 1);
    s.advance(d);
    try std.testing.expect(s.pending);
    _ = s.begin(alloc, 1).?;
    d.add(0, y, 0, step, 1);
    s.advance(d);
    try std.testing.expect(!s.pending);
    try std.testing.expectEqual(0, d.cells[2][0]);
}
