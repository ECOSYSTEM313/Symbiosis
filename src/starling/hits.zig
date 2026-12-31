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
    try explain(alloc, jumps);
    var notes: std.ArrayList(Note) = .empty;
    errdefer notes.deinit(alloc);
    var most: [drums]f32 = @splat(1e-9);
    for (jumps) |*j| for (&most, j.parts) |*m, p| {
        m.* = @max(m.*, p);
    };
    var loudest: f32 = 1e-9;
    for (most) |m| loudest = @max(loudest, m);
    // Open ones stand out from others. Under a snare nobody can tell, for it rings too.
    const ring = try alloc.alloc(f32, jumps.len);
    defer alloc.free(ring);
    var told: usize = 0;
    for (jumps, 0..) |*j, n| if (j.parts[2] > most[2] * quiet and !snared(j)) {
        ring[told] = rings(rows, j.at, if (n + 1 < jumps.len) jumps[n + 1].at else count) orelse continue;
        told += 1;
    };
    std.mem.sort(f32, ring[0..told], {}, std.sort.asc(f32));
    const open = if (told < 4) 0.3 else std.math.clamp(ring[told / 2] * 2.2, 0.3, 0.55);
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
            const key = if (d == 2 and !snared(j) and (rings(rows, j.at, next) orelse 0) > open) root.open_hat else keys[d];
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
/// How much of each drum is in each jump. Drums are told apart by what they are usually
/// like, and once more by what is in this sound: hats of metal reach far down, and some
/// snares have hardly any skin. Whichever way needs fewer drums at once is right.
fn explain(alloc: std.mem.Allocator, jumps: []Jump) !void {
    var usual: [drums]Row = undefined;
    for (&usual, &lumps) |*p, *l| {
        for (p, 0..) |*y, b| {
            y.* = 1e-4;
            for (l) |g| {
                const d = (@as(f32, @floatFromInt(b)) - g.at) / g.wide;
                y.* += g.much * @exp(-0.5 * d * d);
            }
        }
        whole(p);
    }
    const first = fit(jumps, &usual, belief);
    const own = (try regroup(alloc, jumps, &usual)) orelse return;
    const before = try alloc.alloc([drums]f32, jumps.len);
    defer alloc.free(before);
    for (before, jumps) |*b, *j| b.* = j.parts;
    if (fit(jumps, &own, 1) < first) return;
    for (before, jumps) |b, *j| j.parts = b;
}
/// Works out the parts of all jumps while the pictures learn. How badly that went: what
/// stays without an explanation, and a little for each drum that it takes.
fn fit(jumps: []Jump, first: *const [drums]Row, keep: f32) f32 {
    var pictures = first.*;
    for (jumps) |*j| j.parts = @splat(1);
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
            for (p, f, w) |*y, q, z| y.* = z + keep * h * q;
            whole(p);
        }
    }
    var bad: f32 = 0;
    var all: f32 = 0;
    var taken: f32 = 0;
    for (jumps) |*j| {
        var parts: f32 = 1e-9;
        for (j.parts) |a| parts += a;
        for (j.parts) |a| taken += @intFromBool(a > parts * 0.1);
        for (j.row, 0..) |y, b| {
            var sum: f32 = 1e-9;
            for (j.parts, pictures) |a, p| sum += a * p[b];
            bad += if (y > 1e-9) y * @log(y / sum) - y + sum else sum;
            all += y;
        }
    }
    return bad / @max(1e-9, all) + costs * taken / @as(f32, @floatFromInt(@max(1, jumps.len)));
}
const costs = 0.15;
/// Hits with less of a kick than this have none.
const light = 0.12;
/// Two sounds that differ by less are the same one.
const alike = 0.03;
/// The share of a sound that lies where the skin of a snare is, from 80 to 320 Hz.
const skin = [2]usize{ 3, 9 };
/// Pictures from this sound itself: the hits without a kick are of one sort or two. The
/// parts have to be there from a first look. Null if there is too little to go by.
fn regroup(alloc: std.mem.Allocator, jumps: []const Jump, usual: *const [drums]Row) !?[drums]Row {
    const shapes = try alloc.alloc(Row, jumps.len);
    defer alloc.free(shapes);
    const side = try alloc.alloc(u8, jumps.len);
    defer alloc.free(side);
    var n: usize = 0;
    for (jumps, shapes, side) |*j, *shape, *s| {
        s.* = 2;
        if (j.parts[0] > light * (j.parts[0] + j.parts[1] + j.parts[2])) continue;
        shape.* = j.row;
        whole(shape);
        s.* = 0;
        n += 1;
    }
    if (n < 4) return null;
    // Two that are as different as can be, and then their neighbours.
    var middle: [2]Row = undefined;
    for (side, shapes) |s, *x| if (s != 2) {
        middle[1] = x.*;
        break;
    };
    for (0..2) |_| for (&middle, 0..) |*m, k| {
        const other = middle[1 - k];
        var far: f32 = -1;
        for (side, shapes) |s, *x| if (s != 2 and apart(x, &other) > far) {
            far = apart(x, &other);
            m.* = x.*;
        };
    };
    var many: [2]f32 = undefined;
    var sums: [2]Row = undefined;
    for (0..12) |_| {
        many = @splat(0);
        sums = @splat(@splat(0));
        var shapes_in: [2]Row = @splat(@splat(0));
        for (side, shapes, jumps) |*s, *x, *j| if (s.* != 2) {
            s.* = @intFromBool(apart(x, &middle[1]) < apart(x, &middle[0]));
            many[s.*] += 1;
            for (&shapes_in[s.*], x) |*y, v| y.* += v;
            for (&sums[s.*], &j.row) |*y, v| y.* += v;
        };
        for (&middle, &shapes_in, many) |*m, *x, k| if (k > 0) {
            m.* = x.*;
            whole(m);
        };
    }
    var out = usual.*;
    if (many[0] < 1 or many[1] < 1 or apart(&middle[0], &middle[1]) < alike) {
        // One sort only: what kind it is, its skin tells.
        var one: Row = undefined;
        for (&one, sums[0], sums[1]) |*y, a, b| y.* = a + b;
        whole(&one);
        out[if (skinOf(&one) > 0.05) 1 else 2] = one;
    } else {
        for (&sums, many) |*s, k| for (s) |*y| {
            y.* /= k;
        };
        const hat: usize = @intFromBool(hatlike(&sums[1], many[1]) > hatlike(&sums[0], many[0]));
        const high = sums[hat];
        // A snare mostly comes with a hat. What is left without it is the snare.
        var low = sums[1 - hat];
        var most: f32 = 0;
        for (high) |y| most = @max(most, y);
        var share: f32 = 1;
        for (low, high) |y, h| if (h > most * 0.2) {
            share = @min(share, y / h);
        };
        for (&low, high) |*y, h| y.* = @max(0, y.* - share * h) + 1e-5;
        whole(&low);
        out[1] = low;
        out[2] = high;
        whole(&out[2]);
    }
    // The kicks with the least above them.
    var kicks: Row = @splat(0);
    var found: f32 = 0;
    var least: f32 = 1;
    for ([_]bool{ false, true }) |second| for (jumps, side) |*j, s| if (s == 2) {
        var x = j.row;
        whole(&x);
        var high: f32 = 0;
        for (x[14..]) |y| high += y;
        if (!second) {
            least = @min(least, high);
        } else if (high < least * 1.5 + 0.02) {
            for (&kicks, x) |*y, v| y.* += v;
            found += 1;
        }
    };
    if (found > 0) {
        whole(&kicks);
        out[0] = kicks;
    }
    return out;
}
/// How far two sounds that each add up to one are from each other, from 0 to 1.
fn apart(a: *const Row, b: *const Row) f32 {
    var sum: f32 = 0;
    for (a, b) |x, y| sum += @sqrt(x * y);
    return 1 - sum;
}
fn skinOf(x: *const Row) f32 {
    var sum: f32 = 0;
    for (x[skin[0]..skin[1]]) |y| sum += y;
    return sum;
}
/// A hat has less skin, is less loud, and comes more often.
fn hatlike(sum: *const Row, many: f32) f32 {
    var x = sum.*;
    var loudness: f32 = 1e-9;
    for (x) |y| loudness += y;
    whole(&x);
    var high: f32 = 0;
    for (x, 0..) |y, b| high += y * @as(f32, @floatFromInt(b));
    return @log2(many) - @log2(0.01 + skinOf(&x)) - @log2(loudness) + high / 3;
}
fn whole(p: *Row) void {
    var sum: f32 = 0;
    for (p) |y| sum += y;
    for (p) |*y| y.* /= sum;
}
fn snared(j: *const Jump) bool {
    return j.parts[1] > 0.15 * (j.parts[0] + j.parts[1] + j.parts[2]);
}
/// How much of what is high is still there a while after a hit. Null if the next one comes too
/// soon to tell.
fn rings(rows: []const Row, at: usize, next: usize) ?f32 {
    const later = at + 24;
    if (later + 4 >= rows.len or next < at + 16) return null;
    var hit: f32 = 0;
    var rest: f32 = 0;
    for (rows[at .. at + 4]) |*r| for (r[bands - 5 ..]) |y| {
        hit += y;
    };
    const from = @min(later, next - 6);
    for (rows[from .. from + 4]) |*r| for (r[bands - 5 ..]) |y| {
        rest += y;
    };
    return rest / @max(1e-9, hit);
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
