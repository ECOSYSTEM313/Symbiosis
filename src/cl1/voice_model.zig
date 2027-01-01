//! CL1 Voice inference, adapted from CL1's music/voice_model.zig.
//! Twelve features from the Pitch posterior and the audio drive a
//! temporal stack that predicts active, attack and release probabilities.
const std = @import("std");
const model = @import("model.zig");
const pitch_model = @import("pitch_model.zig");
const Layer = pitch_model.Layer;
const pitch = @import("pitch.zig");
const notes = @import("notes.zig");
const stft = @import("stft.zig");

const A = std.mem.Allocator;

pub const features = 12;
const channels = 48;
/// Frames of context the dilated stack needs on each side.
pub const halo = 31;

const Spectra = stft.Stft(512, 160);

/// Positive spectral flux and the share of magnitude above 4 kHz for the
/// frame centred on `centre`. `last` holds the previous unit-sum magnitudes.
fn texture(plan: *const Spectra, x: []const f32, centre: usize, last: *[Spectra.bins]f32) struct { flux: f32, high: f32 } {
    var work: Spectra.Work = undefined;
    for (&work, 0..) |*v, j| {
        const at = centre + j;
        const hann = 0.5 - 0.5 * @cos(2 * std.math.pi * @as(f32, @floatFromInt(j)) / 512);
        v.* = .{ .r = if (at >= 256 and at - 256 < x.len) x[at - 256] * hann else 0 };
    }
    plan.fft(&work, false);
    var now: [Spectra.bins]f32 = undefined;
    var sum: f32 = 0;
    for (&now, work[0..Spectra.bins]) |*m, v| {
        m.* = @sqrt(v.r * v.r + v.i * v.i);
        sum += m.*;
    }
    var flux: f32 = 0;
    var high: f32 = 0;
    for (&now, last, 0..) |*m, *before, k| {
        m.* /= sum + 1e-6;
        flux += @max(0, m.* - before.*);
        if (k > 128) high += m.*;
        before.* = m.*;
    }
    return .{ .flux = flux, .high = high };
}

/// [frames, 12], unstandardized; the caller frees it.
fn describe(gpa: A, x: []const f32, track: []const pitch_model.Estimate, watch: model.Watch) ![]f32 {
    const out = try gpa.alloc(f32, track.len * features);
    errdefer gpa.free(out);
    const plan = try gpa.create(Spectra);
    defer gpa.destroy(plan);
    plan.* = Spectra.init();
    // Pitch with gaps of up to five frames bridged; longer ones stay zero.
    const contour = try gpa.alloc(f32, track.len);
    defer gpa.free(contour);
    for (contour, track) |*c, e| c.* = e.pitch;
    var i: usize = 1;
    while (i < contour.len) : (i += 1) {
        if (contour[i] != 0 or contour[i - 1] == 0) continue;
        var end = i;
        while (end < contour.len and contour[end] == 0) end += 1;
        if (end < contour.len and end - i <= 5) {
            const from = contour[i - 1];
            const step = (contour[end] - from) / @as(f32, @floatFromInt(end - i + 1));
            for (i..end) |k| contour[k] = from + step * @as(f32, @floatFromInt(k - i + 1));
        }
        i = end;
    }
    var last: [Spectra.bins]f32 = @splat(0);
    var level_before: f32 = 0;
    var slope_before: f32 = 0;
    for (track, 0..) |e, m| {
        if (m % 128 == 0) try watch.pass(m, 2 * track.len);
        const row = out[m * features ..][0..features];
        const p = contour[m];
        const prior = if (m > 0) contour[m - 1] else 0;
        const slope: f32 = if (p > 0 and prior > 0) std.math.clamp(p - prior, -4, 4) else 0;
        const level: f32 = @log(@max(1e-6, e.level));
        const t = texture(plan, x, m * pitch.hop, &last);
        row.* = .{
            if (p > 0) p else 0,
            slope,
            if (m > 0) slope - slope_before else 0,
            if (p > 0) p - @round(p) else 0,
            e.voiced,
            e.mass,
            e.entropy,
            e.octave,
            level,
            if (m > 0) level - level_before else 0,
            if (m > 0) t.flux else 0,
            t.high,
        };
        slope_before = slope;
        level_before = level;
    }
    return out;
}

/// Per frame: the probability of being in a note, of an attack, of a release.
pub const Events = struct {
    active: []f32,
    attack: []f32,
    release: []f32,

    pub fn deinit(e: *Events, gpa: A) void {
        gpa.free(e.active);
        gpa.free(e.attack);
        gpa.free(e.release);
    }
};

const tile = 512;

/// Each residual block discards the frames outside its valid range.
/// With 1 + 2 + 4 + 8 + 16 context frames on either side, all centre
/// predictions match a single pass across the entire take. Padding is
/// zero after standardization, including at either end of the selection.
fn infer(gpa: A, params: []const f32, x: []const f32, watch: model.Watch) !Events {
    var cursor: []const f32 = params[2 * features ..];
    const stem = Layer(features, channels).take(&cursor);
    const dilations = [_]usize{ 1, 2, 4, 8, 16 };
    var blocks: [dilations.len]Layer(3 * channels, channels) = undefined;
    for (&blocks) |*block| block.* = Layer(3 * channels, channels).take(&cursor);
    var heads: [3]Layer(channels, 2) = undefined;
    for (&heads) |*head| head.* = Layer(channels, 2).take(&cursor);
    std.debug.assert(cursor.len == 0);

    const frames = x.len / features;
    var out: [3][]f32 = undefined;
    for (&out, 0..) |*o, h| {
        o.* = gpa.alloc(f32, frames) catch |err| {
            for (out[0..h]) |old| gpa.free(old);
            return err;
        };
    }
    errdefer for (out) |o| gpa.free(o);
    const Row = [channels]f32;
    const size = @min(frames, tile) + 2 * halo;
    var cur = try gpa.alloc(Row, size);
    defer gpa.free(cur);
    var next = try gpa.alloc(Row, size);
    defer gpa.free(next);
    var first: usize = 0;
    while (first < frames) : (first += tile) {
        try watch.pass(frames + first, 2 * frames);
        const count = @min(tile, frames - first);
        const width = count + 2 * halo;
        for (cur[0..width], first..) |*row, i| {
            var input: [features]f32 = @splat(0);
            if (i >= halo and i - halo < frames) {
                const raw = x[(i - halo) * features ..][0..features];
                for (&input, raw, 0..) |*v, r, k| v.* = (r - params[k]) * params[features + k];
            }
            row.* = stem.run(&input);
        }
        var edge: usize = 0;
        for (blocks, dilations) |block, d| {
            edge += d;
            for (edge..width - edge) |i| {
                const taps = cur[i - d] ++ cur[i] ++ cur[i + d];
                const branch = block.run(&taps);
                for (&next[i], cur[i], branch) |*v, h, b| v.* = h + @max(0, b);
            }
            std.mem.swap([]Row, &cur, &next);
        }
        for (heads, out) |head, result| {
            for (cur[halo..][0..count], first..) |*row, i| {
                const pair = head.run(row);
                result[i] = 1 / (1 + @exp(pair[0] - pair[1]));
            }
        }
    }
    return .{ .active = out[0], .attack = out[1], .release = out[2] };
}

/// Voice sees the unrefined posterior, as it did in training.
pub fn segment(gpa: A, x: []const f32, track: []const pitch_model.Estimate, watch: model.Watch) ![]notes.Span {
    const params = try model.load(gpa, .voice);
    defer gpa.free(params);
    const rows = try describe(gpa, x, track, watch);
    defer gpa.free(rows);
    var events = try infer(gpa, params, rows, watch);
    defer events.deinit(gpa);
    try watch.pass(1, 1);
    return decode(gpa, events, track);
}

/// Pick attack peaks and end notes on releases or sustained inactivity.
pub fn decode(gpa: A, e: Events, track: []const pitch_model.Estimate) ![]notes.Span {
    const n = track.len;
    std.debug.assert(e.active.len == n);
    // Attack peaks that a note follows, no two within 40 ms.
    var starts: std.ArrayList(usize) = .empty;
    defer starts.deinit(gpa);
    for (0..n) |i| {
        const p = e.attack[i];
        if (p <= 0.6 or (i > 0 and e.attack[i - 1] >= p) or (i + 1 < n and e.attack[i + 1] > p)) continue;
        var supported = false;
        for (e.active[i..@min(n, i + 4)]) |a| supported = supported or a > 0.5;
        if (!supported) continue;
        if (starts.items.len > 0 and i - starts.items[starts.items.len - 1] < 4) {
            if (p > e.attack[starts.items[starts.items.len - 1]]) starts.items[starts.items.len - 1] = i;
        } else try starts.append(gpa, i);
    }
    // A phrase already sounding at the start of the selection.
    if (n > 0 and e.active[0] > 0.5 and (starts.items.len == 0 or starts.items[0] >= 4)) try starts.insert(gpa, 0, 0);
    var out: std.ArrayList(notes.Span) = .empty;
    errdefer out.deinit(gpa);
    const voiced = try gpa.alloc([2]f32, n);
    defer gpa.free(voiced);
    for (starts.items, 0..) |first, k| {
        const next = if (k + 1 < starts.items.len) starts.items[k + 1] else n;
        var end = first + 1;
        var quiet: usize = 0;
        while (end < next) : (end += 1) {
            quiet = if (e.active[end] <= 0.5) quiet + 1 else 0;
            if (quiet == 4) {
                end -= 3;
                break;
            }
            const r = e.release[end];
            if (end - first >= 5 and r > 0.6 and (end + 1 == n or e.release[end + 1] <= r)) break;
        }
        // The anchor is the confidence-weighted median of the voiced frames.
        var count: usize = 0;
        var total: f32 = 0;
        for (track[first..end]) |t| if (t.pitch > 0) {
            voiced[count] = .{ t.pitch, t.voiced };
            total += t.voiced;
            count += 1;
        };
        if (count == 0) continue;
        std.mem.sort([2]f32, voiced[0..count], {}, struct {
            fn less(_: void, a: [2]f32, b: [2]f32) bool {
                return a[0] < b[0];
            }
        }.less);
        var seen: f32 = 0;
        var at: usize = 0;
        while (at + 1 < count and seen + voiced[at][1] < total / 2) : (at += 1) seen += voiced[at][1];
        try out.append(gpa, .{ .first = first, .end = end, .note = @intFromFloat(std.math.clamp(@round(voiced[at][0]), 0, 127)) });
    }
    return out.toOwnedSlice(gpa);
}

const T = std.testing;

test "released Voice probabilities match across a shifted tile boundary" {
    const a = T.allocator;
    const params = try model.load(a, .voice);
    defer a.free(params);
    const frames = tile + 64;
    const rows = try a.alloc(f32, frames * features);
    defer a.free(rows);
    var random = std.Random.DefaultPrng.init(4);
    for (rows, 0..) |*v, i| {
        const k = i % features;
        v.* = params[k] + (random.random().float(f32) - 0.5) / params[features + k];
    }
    var whole = try infer(a, params, rows, .{});
    defer whole.deinit(a);
    const shift = 100;
    var part = try infer(a, params, rows[shift * features ..], .{});
    defer part.deinit(a);
    inline for (.{ "active", "attack", "release" }) |name| {
        try T.expectEqualSlices(f32, @field(whole, name)[shift + halo ..], @field(part, name)[halo..]);
    }
}

test "the decoder keeps repeated notes apart and ends at silence" {
    var active: [40]f32 = @splat(0);
    var attack: [40]f32 = @splat(0);
    var release: [40]f32 = @splat(0);
    @memset(active[5..30], 0.9);
    attack[5] = 0.9;
    attack[17] = 0.8;
    var track: [40]pitch_model.Estimate = @splat(.{ .pitch = 0, .voiced = 0, .mass = 0, .entropy = 0, .octave = 0, .level = 0 });
    for (track[5..30]) |*e| {
        e.pitch = 62.2;
        e.voiced = 0.9;
    }
    const spans = try decode(T.allocator, .{ .active = &active, .attack = &attack, .release = &release }, &track);
    defer T.allocator.free(spans);
    try T.expectEqualSlices(notes.Span, &.{ .{ .first = 5, .end = 17, .note = 62 }, .{ .first = 17, .end = 30, .note = 62 } }, spans);
}
