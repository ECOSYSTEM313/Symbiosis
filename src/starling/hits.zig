//! Drums. Wherever the sound jumps up, something was hit. What has come with the jump
//! is explained as a sum of a kick, a snare and a hat, and they learn what this kit
//! sounds like. A hat that goes on is an open one.
const std = @import("std");
const root = @import("root.zig");
const tone = @import("tone.zig");
const Note = root.Note;

const hop = 0.005;
const size = 1024;
const Look = tone.Spectra(size);
/// From 40 Hz on, three in an octave.
const bands = 26;
const Row = [bands]f32;
const drums = 3;
const keys = [drums]u7{ root.kick, root.snare, root.closed_hat };
/// The middle of what each drum is made of, how wide that is, and how much of it, in
/// bands and in shares.
const Lump = struct { at: f32, wide: f32, much: f32 };
const lumps = [drums][3]Lump{
    .{ .{ .at = 2.5, .wide = 2.2, .much = 1 }, .{ .at = 9, .wide = 5, .much = 0.12 }, .{ .at = 0, .wide = 1, .much = 0 } },
    .{ .{ .at = 7.5, .wide = 1.8, .much = 0.45 }, .{ .at = 16, .wide = 5, .much = 0.6 }, .{ .at = 22, .wide = 3, .much = 0.25 } },
    .{ .{ .at = 24, .wide = 2, .much = 1 }, .{ .at = 21, .wide = 2.5, .much = 0.35 }, .{ .at = 0, .wide = 1, .much = 0 } },
};
/// How hard it is to talk the pictures out of that. A kit that never has a kick without a
/// hat would teach them that they are one.
const belief = 0.3;
/// Of the loudest one of its kind, and of all that is hit at once, a hit has at least
/// about so much.
const quiet = 0.2;
const spare = 0.025;
const Jump = struct { at: usize, row: Row, parts: [drums]f32 = @splat(1), sure: f32 };

fn hertz(b: usize) f64 {
    return 40 * @exp2(@as(f64, @floatFromInt(b)) / 3);
}

pub fn hear(alloc: std.mem.Allocator, sound: []const root.Frame, rate: f64, watch: *root.Watch) !root.Found {
    const factor = tone.factorOf(rate, 32000);
    const x = try tone.single(alloc, sound, factor);
    defer alloc.free(x);
    const slow = rate / @as(f64, @floatFromInt(factor));
    const count: usize = @intFromFloat(@as(f64, @floatFromInt(x.len)) / (slow * hop));
    if (count < 8) return .{};
    const rows = try alloc.alloc(Row, count);
    defer alloc.free(rows);
    {
        const l = try alloc.create(Look);
        defer alloc.destroy(l);
        l.init();
        var bins: [Look.bins]f32 = undefined;
        for (rows, 0..) |*r, i| {
            if (i % 64 == 0) try watch.pass(i, count);
            l.at(x, place(i, slow), &bins);
            for (r, 0..) |*y, b| {
                const lo = hertz(b) * size / slow;
                const hi = @min(@as(f64, Look.bins - 1), hertz(b + 1) * size / slow);
                const from: usize = @intFromFloat(@min(hi, @round(lo)));
                const to = @max(from + 1, @as(usize, @intFromFloat(@round(hi))));
                var sum: f32 = 0;
                for (bins[from..@min(Look.bins, to)]) |v| sum += v * v;
                y.* = @sqrt(sum);
            }
        }
    }
    const jumps = try find(alloc, rows);
    defer alloc.free(jumps);
    explain(jumps);
    var notes: std.ArrayList(Note) = .empty;
    errdefer notes.deinit(alloc);
    var most: [drums]f32 = @splat(1e-9);
    for (jumps) |*j| for (&most, j.parts) |*m, p| {
        m.* = @max(m.*, p);
    };
    var loudest: f32 = 1e-9;
    for (most) |m| loudest = @max(loudest, m);
    for (jumps, 0..) |*j, n| {
        const start = begin(x, slow, @as(f64, @floatFromInt(j.at)) * hop);
        const next = if (n + 1 < jumps.len) jumps[n + 1].at else count;
        var sum: f32 = 0;
        for (j.parts) |p| sum += p;
        for (j.parts, most, 0..) |p, m, d| {
            // Loud for this drum, and not only what is left over from another one.
            const own = p / m;
            const share = p / @max(1e-9, sum);
            const heard = m / loudest;
            const sure = j.sure * std.math.clamp(0.5 + @log2(@max(1e-6, own) / quiet) / 4, 0, 1) * std.math.clamp(0.5 + @log2(@max(1e-6, share) / spare) / 3, 0, 1) * std.math.clamp(heard / 0.04, 0, 1);
            if (sure <= 0) continue;
            const key = if (d == 2 and rings(rows, j.at, next)) root.open_hat else keys[d];
            try notes.append(alloc, .{ .start = start, .end = @min(start + 0.06, @as(f64, @floatFromInt(count)) * hop), .pitch = key, .velocity = tone.velocityOf(20 * @log10(@max(1e-6, own))), .sure = sure });
        }
    }
    return .{ .notes = try notes.toOwnedSlice(alloc) };
}
fn place(i: usize, rate: f64) usize {
    return @intFromFloat(@as(f64, @floatFromInt(i)) * hop * rate);
}

/// Where the sound jumps up, and what comes with it.
fn find(alloc: std.mem.Allocator, rows: []const Row) ![]Jump {
    const rises = try alloc.alloc(f32, rows.len);
    defer alloc.free(rises);
    var top: f32 = 1e-9;
    for (rows) |*r| for (r) |y| {
        top = @max(top, y);
    };
    // As loud as an ear hears it, so that a hat counts beside a kick.
    for (rises, 0..) |*y, i| {
        y.* = 0;
        if (i < 2) continue;
        for (rows[i], rows[i - 2]) |a, b| y.* += @max(0, loud(a / top) - loud(b / top));
    }
    var high: f32 = 1e-9;
    for (rises) |y| high = @max(high, y);
    var out: std.ArrayList(Jump) = .empty;
    errdefer out.deinit(alloc);
    var i: usize = 0;
    while (i < rises.len) : (i += 1) {
        const y = rises[i];
        if (y < high * 0.08) continue;
        const from = i -| 5;
        const to = @min(rises.len, i + 6);
        for (rises[from..to], from..) |z, k| {
            if (z > y or z == y and k < i) break;
        } else {
            var mean: f32 = 0;
            const a = i -| 20;
            const b = @min(rises.len, i + 20);
            for (rises[a..b]) |z| mean += z;
            mean /= @floatFromInt(b - a);
            var j = Jump{ .at = i, .row = undefined, .sure = std.math.clamp((y / high - 0.06) / 0.12, 0, 1) * std.math.clamp((y / mean - 1) / 1.5, 0, 1) };
            for (&j.row, 0..) |*v, band| {
                var after: f32 = 0;
                for (rows[i..@min(rows.len, i + 5)]) |*r| after = @max(after, r[band]);
                var before: f32 = std.math.inf(f32);
                for (rows[i -| 4..i -| 1]) |*r| before = @min(before, r[band]);
                if (before == std.math.inf(f32)) before = 0;
                v.* = @max(0, after - before) / top;
            }
            if (j.sure > 0) try out.append(alloc, j);
        }
    }
    return out.toOwnedSlice(alloc);
}
fn loud(x: f32) f32 {
    return @log2(1 + 100 * x);
}
/// How much of each drum is in each jump.
fn explain(jumps: []Jump) void {
    var pictures: [drums]Row = undefined;
    for (&pictures, &lumps) |*p, *l| {
        for (p, 0..) |*y, b| {
            y.* = 1e-4;
            for (l) |g| {
                const d = (@as(f32, @floatFromInt(b)) - g.at) / g.wide;
                y.* += g.much * @exp(-0.5 * d * d);
            }
        }
        whole(p);
    }
    const first = pictures;
    for (0..60) |round| {
        var wants: [drums]Row = @splat(@splat(0));
        var had: [drums]f32 = @splat(0);
        for (jumps) |*j| {
            var off: Row = undefined;
            for (&off, 0..) |*o, b| {
                var sum: f32 = 1e-9;
                for (j.parts, pictures) |a, p| sum += a * p[b];
                o.* = j.row[b] / sum;
            }
            for (&j.parts, pictures, &wants, &had) |*a, p, *w, *h| {
                for (w, off, p) |*y, o, q| y.* += a.* * o * q;
                h.* += a.*;
                a.* *= tone.dot(&p, &off);
            }
        }
        if (round < 20) continue;
        for (&pictures, first, wants, had) |*p, f, w, h| {
            if (h <= 0) continue;
            for (p, f, w) |*y, q, z| y.* = z + belief * h * q;
            whole(p);
        }
    }
}
fn whole(p: *Row) void {
    var sum: f32 = 0;
    for (p) |y| sum += y;
    for (p) |*y| y.* /= sum;
}
/// Whether what is high goes on for a while after a hit.
fn rings(rows: []const Row, at: usize, next: usize) bool {
    const later = at + 24;
    if (later + 4 >= rows.len or next < at + 16) return false;
    var hit: f32 = 0;
    var rest: f32 = 0;
    for (rows[at .. at + 4]) |*r| for (r[bands - 5 ..]) |y| {
        hit += y;
    };
    const from = @min(later, next - 6);
    for (rows[from .. from + 4]) |*r| for (r[bands - 5 ..]) |y| {
        rest += y;
    };
    return rest > hit * 0.3;
}
/// The frame at which the hit begins, closer than the spectra tell.
fn begin(x: []const f32, rate: f64, at: f64) f64 {
    const part: usize = @intFromFloat(rate * 0.001);
    const from: usize = @intFromFloat(@max(0, (at - 0.02) * rate));
    const to = @min(x.len, @as(usize, @intFromFloat((at + 0.015) * rate)));
    var best: f32 = 0;
    var spot = at;
    var i = from + 1;
    var old: f32 = 1e-6;
    // Differences, for the attack is in what is high.
    while (i + part < to) : (i += part) {
        var sum: f32 = 0;
        for (x[i..][0..part], x[i - 1 ..][0..part]) |a, b| sum += (a - b) * (a - b);
        const now = @sqrt(sum);
        if (now - old > best) {
            best = now - old;
            spot = @as(f64, @floatFromInt(i)) / rate;
        }
        old = now;
    }
    return spot;
}
