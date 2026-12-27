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
    var bins: [64]f64 = @splat(0);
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
    return detectStream(a, s);
}
/// Read normalized window energy in place. No second PCM copy for a DAW recording.
pub fn detectStream(a: std.mem.Allocator, s: anytype) !?Grid {
    if (s.rate < 200) return null;
    var hits: std.ArrayList(Hit) = .empty;
    defer hits.deinit(a);
    var prev: f64 = 0;
    var avg: f64 = 0;
    var i: usize = 0;
    // Alternate hop lengths when needed, e.g. 220/221 at 44.1 kHz.
    var window: usize = 1;
    while (window * s.rate / 200 <= s.frames()) : (window += 1) {
        const end = window * s.rate / 200;
        const rms = s.rms(i, end - i);
        const flux = @max(0, rms - prev);
        if (flux > 0.006 and flux > avg * 3 and (hits.items.len == 0 or f(i) / f(s.rate) - hits.items[hits.items.len - 1].time > 0.06))
            try hits.append(a, .{ .time = f(i) / f(s.rate), .weight = @sqrt(flux) });
        i = end;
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
