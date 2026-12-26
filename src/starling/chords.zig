//! Several notes at once. Each key has a picture of what it looks like in a spectrum:
//! a tone and those above it. The sound is explained as a sum of such pictures, each
//! as strong as it has to be, and never less than nothing. While that is worked out,
//! the pictures learn what the instrument is like.
//!
//! This is the factorization of Daniel Lee and Sebastian Seung (2001) with pictures
//! that stay harmonic, as Stanislaw Raczynski and others do it (2007).
const std = @import("std");
const root = @import("root.zig");
const tone = @import("tone.zig");
const Note = root.Note;

/// Seconds between two spectra. Low tones need a longer look than high ones.
const hop = 0.010;
const Long = tone.Spectra(4096);
const Short = tone.Spectra(2048);
const parting = 420.0;
/// The keys that are heard, and the pitches of the spectrum, in thirds of semitones.
const first_key = 28;
const keys = 73;
const fine = 3;
const lowest = 27.0;
const bins = 291;
const partials = 14;
/// Pictures without a pitch, for what a hammer or a pick does.
const noises = 4;
const all = keys + noises;
const Row = [bins]f32;
/// Before anything is learnt, each tone above the lowest one is so much weaker than
/// the one before, and how hard it is to talk the pictures out of that.
const fall = 0.75;
/// So many looks after a note began it can be struck again. A string that is hit makes
/// a noise first, and only then its tone.
const settled = 12;
const belief = 4.0;
/// How far that reaches, in semitones.
const near = 5.0;
/// Loud things count less than they are.
const squeeze = 0.75;
/// Rounds with pictures as they are, and those in which they learn.
const plain = 14;
const learns = 12;

const Pictures = struct {
    /// Each adds up to one.
    whole: [all]Row = @splat(@splat(0)),
    parts: [keys][partials]f32 = undefined,
    shapes: [keys][partials]Row = @splat(@splat(@splat(0))),
    /// Where they begin.
    from: [all]usize = @splat(0),

    fn draw(p: *Pictures, rate: f64, tuning: f64) void {
        for (0..keys) |n| {
            const low = tone.hertzOf(first_key + @as(f64, @floatFromInt(n)) + tuning);
            for (0..partials) |k| {
                const hz = low * @as(f64, @floatFromInt(k + 1));
                p.parts[n][k] = prior(k);
                var sum: f32 = 0;
                for (&p.shapes[n][k], 0..) |*y, b| {
                    const f = hertz(b);
                    if (hz > rate * 0.48) break;
                    const own = rate / @as(f64, if (f < parting) 4096 else 2048);
                    y.* = lobe(@max(0, @abs(f - hz) - wide(b)) / own);
                    sum += y.*;
                }
                if (sum == 0) p.parts[n][k] = 0;
                if (sum > 0) for (&p.shapes[n][k]) |*y| {
                    y.* /= sum;
                };
            }
            p.add(n);
            p.from[n] = for (p.whole[n], 0..) |y, b| {
                if (y > 1e-7) break b;
            } else 0;
        }
        for (0..noises) |i| {
            const at = (@as(f32, @floatFromInt(i)) + 0.5) / noises * bins;
            var sum: f32 = 0;
            for (&p.whole[keys + i], 0..) |*y, b| {
                const d = (@as(f32, @floatFromInt(b)) - at) / (@as(f32, bins) / noises);
                y.* = @exp(-1.4 * d * d);
                sum += y.*;
            }
            for (&p.whole[keys + i]) |*y| y.* /= sum;
        }
    }
    fn prior(k: usize) f32 {
        return std.math.pow(f32, fall, @floatFromInt(k)) * (1 - fall);
    }
    /// What the sound wants the pictures to be. Keys that lie close together look alike
    /// on any instrument, so each of them learns from its neighbours as well, and from
    /// those most that sound the most.
    fn learn(p: *Pictures, wants: *const [keys]Row, had: *const [keys]f32) void {
        var own: [keys][partials]f32 = undefined;
        for (0..keys) |n| for (&own[n], p.parts[n], &p.shapes[n]) |*y, a, *shape| {
            y.* = if (had[n] > 0) a * tone.dot(shape, &wants[n]) else 0;
        };
        for (0..keys) |n| {
            var sum: [partials]f32 = @splat(0);
            var weight: f32 = 0;
            for (0..keys) |m| {
                const d = @as(f32, @floatFromInt(@as(i32, @intCast(n)) - @as(i32, @intCast(m)))) / near;
                const w = @exp(-0.5 * d * d);
                if (w < 0.001 or had[m] == 0) continue;
                weight += w * had[m];
                for (&sum, own[m]) |*s, y| s.* += w * y;
            }
            if (weight == 0) continue;
            const hold = belief * had[n] + 1e-6;
            const first = 0.15 * weight;
            for (&p.parts[n], own[n], sum, 0..) |*a, y, s, k| if (a.* > 0) {
                const others = (s + first * prior(k)) / (weight + first);
                a.* = (y + hold * others) / (had[n] + hold);
            };
            p.add(n);
        }
    }
    /// The parts as one, which adds up to one.
    fn add(p: *Pictures, n: usize) void {
        var sum: f32 = 0;
        for (p.parts[n]) |x| sum += x;
        p.whole[n] = @splat(0);
        for (&p.parts[n], &p.shapes[n]) |*x, *shape| {
            x.* /= sum;
            for (&p.whole[n], shape) |*y, s| y.* += x.* * s;
        }
    }
};
/// The magnitude of a sine so many bins away, through the window.
fn lobe(d: f64) f32 {
    if (d >= 2) return 0;
    if (d < 1e-6) return 1;
    if (@abs(d - 1) < 1e-6) return 0.5;
    const x = std.math.pi * d;
    return @floatCast(@abs(@sin(x) / x / (1 - d * d)));
}
fn hertz(b: usize) f64 {
    return tone.hertzOf(lowest + @as(f64, @floatFromInt(b)) / fine);
}
/// Half of what a bin takes in, in hertz.
fn wide(b: usize) f64 {
    return hertz(b) * (@exp2(@as(f64, 0.5) / (12 * fine)) - 1);
}

/// One spectrum with the same steps between all keys.
const Ear = struct {
    long: Long,
    short: Short,
    a: [Long.bins]f32,
    b: [Short.bins]f32,
    fn hear(e: *Ear, x: []const f32, rate: f64, middle: usize, out: *Row) void {
        e.long.at(x, middle, &e.a);
        e.short.at(x, middle, &e.b);
        for (out, 0..) |*y, b| {
            const f = hertz(b);
            y.* = if (f < parting) peak(&e.a, f * 4096 / rate, wide(b) * 4096 / rate) else peak(&e.b, f * 2048 / rate, wide(b) * 2048 / rate);
        }
    }
    fn peak(s: []const f32, at: f64, half: f64) f32 {
        const end: f64 = @floatFromInt(s.len - 1);
        if (at - half >= end) return 0;
        var best = @max(between(s, at - half), between(s, @min(end, at + half)));
        var k: usize = @intFromFloat(@ceil(at - half));
        while (@as(f64, @floatFromInt(k)) <= @min(end, at + half)) : (k += 1) best = @max(best, s[k]);
        return best;
    }
    fn between(s: []const f32, at: f64) f32 {
        const i: usize = @intFromFloat(@floor(@max(0, at)));
        const t: f32 = @floatCast(@max(0, at) - @floor(@max(0, at)));
        return if (i + 1 < s.len) s[i] + (s[i + 1] - s[i]) * t else s[s.len - 1];
    }
};

pub fn hear(alloc: std.mem.Allocator, sound: []const root.Frame, rate: f64, watch: *root.Watch) !root.Found {
    const factor = tone.factorOf(rate, 20000);
    const x = try tone.single(alloc, sound, factor);
    defer alloc.free(x);
    const slow = rate / @as(f64, @floatFromInt(factor));
    const count: usize = @intFromFloat(@as(f64, @floatFromInt(x.len)) / (slow * hop));
    const rows = try alloc.alloc(Row, count);
    defer alloc.free(rows);
    {
        const ear = try alloc.create(Ear);
        defer alloc.destroy(ear);
        ear.long.init();
        ear.short.init();
        for (rows, 0..) |*r, i| {
            if (i % 32 == 0) try watch.pass(i, count * 4);
            ear.hear(x, slow, @intFromFloat(@as(f64, @floatFromInt(i)) * hop * slow), r);
        }
    }
    const tuning = tuningOf(rows);
    var loudest: f32 = 0;
    for (rows) |*r| for (r) |y| {
        loudest = @max(loudest, y);
    };
    if (loudest < 1e-5) return .{};
    for (rows) |*r| for (r) |*y| {
        y.* = std.math.pow(f32, y.* / loudest, squeeze);
    };
    const pictures = try alloc.create(Pictures);
    defer alloc.destroy(pictures);
    pictures.* = .{};
    pictures.draw(slow, tuning);
    const strong = try alloc.alloc([all]f32, count);
    defer alloc.free(strong);
    try explain(alloc, rows, pictures, strong, watch);
    const notes = try decode(alloc, strong);
    errdefer alloc.free(notes);
    try weigh(alloc, rows, pictures, strong, notes, watch);
    var n: usize = 0;
    for (notes) |y| if (y.sure > 0) {
        notes[n] = y;
        n += 1;
    };
    return .{ .notes = try alloc.realloc(notes, n), .tuning = @floatCast(tuning) };
}

/// How far the peaks are from the keys, on the whole.
fn tuningOf(rows: []const Row) f64 {
    var re: f64 = 0;
    var im: f64 = 0;
    for (rows) |*r| for (fine * 12..bins - fine * 24) |b| {
        if (r[b] <= r[b - 1] or r[b] < r[b + 1]) continue;
        const at, const high = tone.top(r[b - 1], r[b], r[b + 1]);
        const a = 2 * std.math.pi * (@as(f64, @floatFromInt(b)) + at) / fine;
        const w = high * high;
        re += w * @cos(a);
        im += w * @sin(a);
    };
    return if (re == 0 and im == 0) 0 else std.math.atan2(im, re) / (2 * std.math.pi);
}

const lanes = 8;
const V = @Vector(lanes, f32);
/// How strong each picture is in each spectrum.
fn explain(alloc: std.mem.Allocator, rows: []const Row, p: *Pictures, strong: [][all]f32, watch: *root.Watch) !void {
    for (rows, strong) |*r, *s| {
        var sum: f32 = 0;
        for (r) |y| sum += y;
        s.* = @splat(sum / all);
    }
    const wants = try alloc.create([keys]Row);
    defer alloc.destroy(wants);
    var had: [keys]f32 = undefined;
    for (0..plain + learns) |round| {
        const learn = round >= plain and round + 1 < plain + learns;
        if (learn) {
            wants.* = @splat(@splat(0));
            had = @splat(0);
        }
        for (rows, strong, 0..) |*r, *s, i| {
            if (i % 64 == 0) try watch.pass(count4(rows.len, round) + i, rows.len * (plain + learns) * 4 / 3);
            var sum: Row = @splat(1e-6);
            var total: f32 = 0;
            for (s) |h| total += h;
            if (total < 1e-4) continue;
            for (s, 0..) |*h, n| {
                if (h.* < total * 1e-5) {
                    h.* = 0;
                    continue;
                }
                const from = p.from[n] & ~@as(usize, lanes - 1);
                blend(sum[from..], p.whole[n][from..], h.*);
            }
            var off: Row = undefined;
            for (&off, r, sum) |*o, y, z| o.* = y / z;
            for (s, 0..) |*h, n| if (h.* > 0) {
                const from = p.from[n] & ~@as(usize, lanes - 1);
                if (learn and n < keys) {
                    blend(wants[n][from..], off[from..], h.*);
                    had[n] += h.*;
                }
                h.* *= tone.dot(p.whole[n][from..], off[from..]);
            };
        }
        if (learn) p.learn(wants, &had);
    }
}
fn count4(n: usize, round: usize) usize {
    return n * (plain + learns) / 3 + n * round;
}
fn blend(to: []f32, from: []const f32, by: f32) void {
    const w: V = @splat(by);
    var i: usize = 0;
    while (i + lanes <= to.len) : (i += lanes) to[i..][0..lanes].* = @as(V, to[i..][0..lanes].*) + @as(V, from[i..][0..lanes].*) * w;
    while (i < to.len) : (i += 1) to[i] += from[i] * by;
}

/// If less than an eighth of that stays without an explanation, the note is none.
const needed = 0.02;
/// Asks of every note whether the others could do without it. Those that nobody needs
/// go first, for then the others are needed more.
fn weigh(alloc: std.mem.Allocator, rows: []const Row, p: *const Pictures, strong: []const [all]f32, notes: []Note, watch: *root.Watch) !void {
    const order = try alloc.alloc(u32, notes.len);
    defer alloc.free(order);
    const power = try alloc.alloc(f32, notes.len);
    defer alloc.free(power);
    for (order, power, notes, 0..) |*o, *w, *n, i| {
        o.* = @intCast(i);
        const a, const b = span(n);
        w.* = 0;
        for (strong[a..@min(b, a + 20)]) |*s| w.* += s[n.pitch - first_key];
    }
    std.mem.sort(u32, order, power, struct {
        fn f(x: []f32, a: u32, b: u32) bool {
            return x[a] < x[b];
        }
    }.f);
    for ([_]bool{ false, true }) |last| for (order) |o| {
        try watch.pass(99, 100);
        const n = &notes[o];
        if (n.sure == 0) continue;
        const a, const b = span(n);
        var with: f32 = 0;
        var without: f32 = 0;
        var sum: f32 = 0;
        var i = a + 2;
        while (i < @min(b, a + 24)) : (i += 4) {
            var keys_on: [64]u8 = undefined;
            var count: usize = 0;
            for (notes, 0..) |*m, k| {
                if (k == o or m.sure == 0 or m.pitch == n.pitch) continue;
                const c, const d = span(m);
                if (i < c or i >= d or count == keys_on.len) continue;
                keys_on[count] = m.pitch - first_key;
                count += 1;
            }
            without += fit(&rows[i], p, &strong[i], keys_on[0..count]);
            if (count == keys_on.len) count -= 1;
            keys_on[count] = n.pitch - first_key;
            with += fit(&rows[i], p, &strong[i], keys_on[0 .. count + 1]);
            for (rows[i]) |y| sum += y;
        }
        const gain = (without - with) / @max(1e-6, sum);
        n.sure = if (gain < needed / 8.0) 0 else if (last) judge(strong, n, gain) else 1;
    };
}
/// How likely it is a note, by what tells the right ones from the wrong ones in music
/// whose notes are known: that it is needed, loud, louder than what sounds with it,
/// long enough, new, and not only the shadow of the octave below.
fn judge(strong: []const [all]f32, n: *const Note, gain: f32) f32 {
    const a, const b = span(n);
    const k = n.pitch - first_key;
    var top: f32 = 0;
    for (strong) |*s| for (s[0..keys]) |h| {
        top = @max(top, h);
    };
    var most: f32 = 1e-9;
    var others: f32 = 1e-9;
    var under: f32 = 0;
    var before: f32 = 0;
    for (strong[a..@min(b, a + 15)]) |*s| {
        most = @max(most, s[k]);
        for (s[0..keys]) |h| others = @max(others, h);
        if (k >= 12) under = @max(under, s[k - 12]);
    }
    for (strong[a -| 8..@max(1, a -| 4)]) |*s| before = @max(before, s[k]);
    const long: f32 = @floatCast((n.end - n.start) / 0.25);
    const sum = 3.97 + 0.71 * @log2(gain) + 0.68 * @log2(most / top) + 0.32 * @log2(most / others) + 1.2 * @min(0, @log2(@max(0.01, long))) - 0.84 * @log2(before / most + 0.05) + 0.23 * @log2(under / most + 0.05);
    return 1 / (1 + @exp(-sum));
}
fn span(n: *const Note) [2]usize {
    return .{ @intFromFloat(@round(n.start / hop)), @intFromFloat(@round(n.end / hop)) };
}
/// How badly these keys and the noises explain a spectrum.
fn fit(row: *const Row, p: *const Pictures, begin: *const [all]f32, on: []const u8) f32 {
    var used: [64 + noises]struct { u8, f32 } = undefined;
    for (on, used[0..on.len]) |k, *u| u.* = .{ k, @max(1e-3, begin[k]) };
    for (0..noises) |k| used[on.len + k] = .{ @intCast(keys + k), @max(1e-3, begin[keys + k]) };
    const now = used[0 .. on.len + noises];
    var sum: Row = undefined;
    for (0..12) |round| {
        sum = @splat(1e-6);
        for (now) |u| blend(&sum, &p.whole[u[0]], u[1]);
        if (round == 11) break;
        var off: Row = undefined;
        for (&off, row, sum) |*o, y, z| o.* = y / z;
        for (now) |*u| u[1] *= tone.dot(&p.whole[u[0]], &off);
    }
    var bad: f32 = 0;
    for (row, sum) |y, z| bad += if (y > 1e-9) y * @log(y / z) - y + z else z;
    return bad;
}

/// As strong as the strongest one of all, a note begins at this share, and it ends when
/// this much is left of its own top.
const faint = 0.06;
const gone = 0.16;
/// So much more of the top within a moment is another strike.
const again = 0.28;
fn decode(alloc: std.mem.Allocator, strong: []const [all]f32) ![]Note {
    var notes: std.ArrayList(Note) = .empty;
    errdefer notes.deinit(alloc);
    var top: f32 = 0;
    for (strong) |*s| for (s[0..keys]) |h| {
        top = @max(top, h);
    };
    if (top == 0) return &.{};
    const line = try alloc.alloc(f32, strong.len);
    defer alloc.free(line);
    for (0..keys) |n| {
        for (line, 0..) |*y, i| {
            // The middle one of three, for a single moment is no note.
            const a = strong[i -| 1][n];
            const b = strong[i][n];
            const c = strong[@min(strong.len - 1, i + 1)][n];
            y.* = @max(@min(a, b), @min(@max(a, b), c)) / top;
        }
        var i: usize = 0;
        while (i < line.len) {
            if (line[i] < faint * 0.35) {
                i += 1;
                continue;
            }
            const from = i;
            var high = line[i];
            var end = i + 1;
            while (end < line.len) : (end += 1) {
                high = @max(high, line[end]);
                if (line[end] < @max(faint * 0.2, high * gone)) break;
                // It was falling and jumps up again.
                if (end > from + settled and end + 3 < line.len) {
                    const before = @min(line[end], @min(line[end - 1], line[end - 2]));
                    if (before < high * 0.8 and line[end + 3] - before > again * high and line[end + 3] > before * 1.35 and line[end + 1] > line[end]) {
                        end += 1;
                        break;
                    }
                }
            }
            i = end;
            // It is loud at the beginning.
            var most: f32 = 0;
            for (line[from..@min(end, from + 15)]) |y| most = @max(most, y);
            var begins = from;
            while (begins + 1 < end and line[begins + 1] < most * 0.5) begins += 1;
            const long = @as(f64, @floatFromInt(end - begins)) * hop;
            if (most < faint * 0.35 or long < 0.04) continue;
            const db = 20 * @log10(most) / squeeze;
            try notes.append(alloc, .{ .start = @as(f64, @floatFromInt(begins)) * hop, .end = @as(f64, @floatFromInt(end)) * hop, .pitch = @intCast(first_key + n), .velocity = tone.velocityOf(db), .sure = 1 });
        }
    }
    std.mem.sort(Note, notes.items, {}, struct {
        fn f(_: void, a: Note, b: Note) bool {
            return if (a.start == b.start) a.pitch < b.pitch else a.start < b.start;
        }
    }.f);
    return notes.toOwnedSlice(alloc);
}
