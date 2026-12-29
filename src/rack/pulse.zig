//! Finds the beat of a recording by its drums. Three bands are listened to apart, so
//! that a kick, a snare and a hat are told from each other and from what only gets
//! louder. The tempo may drift. Then every beat has a place of its own, and otherwise
//! all of them lie on one straight line. The first beat of a bar is where kicks are,
//! where no snares are, and where the music changes. Main thread, or a thread of its own.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Pair = @Vector(2, f32);
const Pulse = @This();

pub const Kind = enum { kick, snare, hat, other };
/// Something begins to sound at this frame, with a force from 0 to 1.
pub const Hit = struct { frame: u32, kind: Kind, force: f32 };
pub const Options = struct {
    /// What somebody says the tempo is. It is only made more exact.
    tempo: ?f64 = null,
    /// Nothing before this frame is looked at.
    from: usize = 0,
};
/// Beats in a bar.
pub const bar = 4;
pub const slowest = 60;
pub const fastest = 200;
/// From here on somebody can rely on it.
pub const enough = 0.4;

alloc: Allocator,
hits: []Hit,
/// The frame of every beat, from the first to the last one within the sound. The first
/// ones can lie before anything is heard.
beats: []f64,
/// Which of them is the first downbeat, less than a bar from the beginning.
one: usize,
/// Beats per minute, on average.
tempo: f64,
steady: bool,
/// How clear all of that is, from 0 to 1.
sure: f32,

pub fn deinit(p: *Pulse) void {
    p.alloc.free(p.hits);
    p.alloc.free(p.beats);
}
/// The first downbeat that is heard, or the one right before what is heard first.
pub fn begin(p: *const Pulse) usize {
    const period = if (p.beats.len > 1) p.beats[1] - p.beats[0] else 0;
    const first: f64 = for (p.hits) |h| {
        if (h.force > 0.15) break fl(h.frame);
    } else 0;
    var i = p.one;
    while (i + bar < p.beats.len and p.beats[i + bar] < first + 0.12 * period) i += bar;
    // A few notes before the bar are a pickup. More than that is a bar of its own.
    if (p.beats[i] < first - 2.5 * period and i + bar < p.beats.len) i += bar;
    return i;
}

/// Null if there is no beat, or too little to tell.
pub fn find(alloc: Allocator, rate: f32, frames: []const Pair, opt: Options) !?Pulse {
    if (rate < 8000 or frames.len < opt.from) return null;
    var arena_ = std.heap.ArenaAllocator.init(alloc);
    defer arena_.deinit();
    const a = arena_.allocator();
    const w = Work{ .a = a, .rate = rate, .frames = frames[opt.from..], .hop = @intFromFloat(@round(rate * 0.004)) };
    if (w.frames.len < w.hop * 750) return null;
    const bands = try w.listen();
    const hits = try w.strike(&bands);
    if (hits.len < 6) return null;
    const speed = try w.course(bands.all, opt.tempo) orelse return null;
    const raw = try w.follow(bands.all, speed);
    if (raw.len < 2 * bar) return null;
    var line = try w.straight(hits, raw, opt.tempo);
    var beats = if (line) |x| try w.ruled(x) else try w.smooth(hits, raw);
    if (beats.len < bar) return null;
    if (w.slow(&bands, beats, opt.tempo != null)) {
        if (line) |*x| {
            x.long /= 2;
            beats = try w.ruled(x.*);
        } else {
            const more = try a.alloc(f64, 2 * beats.len - 1);
            for (more, 0..) |*x, i| x.* = (beats[i / 2] + beats[(i + 1) / 2]) / 2;
            beats = more;
        }
    }
    const late = w.fold(&bands, beats).late();
    if (late > 0) {
        if (line) |*x| {
            x.at += x.long * fl(late) / 4;
            beats = try w.ruled(x.*);
        } else {
            for (beats[0 .. beats.len - 1], beats[1..]) |*x, y| x.* += (y - x.*) * fl(late) / 4;
            beats = beats[0 .. beats.len - 1];
        }
    }
    if (beats.len < bar) return null;
    const sure = w.clear(bands.all, beats) * even(raw);
    const own = try alloc.dupe(Hit, hits);
    errdefer alloc.free(own);
    const places = try alloc.dupe(f64, beats);
    for (own) |*h| h.frame += @intCast(opt.from);
    for (places) |*b| b.* += fl(opt.from);
    const span = beats[beats.len - 1] - beats[0];
    return .{ .alloc = alloc, .hits = own, .beats = places, .one = try w.downbeat(&bands, beats), .tempo = if (line) |x| x.tempo(rate) else 60 * rate * fl(beats.len - 1) / span, .steady = line != null, .sure = sure };
}
/// Only what begins to sound, and what it is.
pub fn strikes(alloc: Allocator, rate: f32, frames: []const Pair) ![]Hit {
    var arena_ = std.heap.ArenaAllocator.init(alloc);
    defer arena_.deinit();
    const w = Work{ .a = arena_.allocator(), .rate = rate, .frames = frames, .hop = @intFromFloat(@max(1, @round(rate * 0.004))) };
    if (frames.len < 8 * w.hop) return alloc.alloc(Hit, 0);
    const bands = try w.listen();
    return alloc.dupe(Hit, try w.strike(&bands));
}

/// How much begins to sound in each hop of 4 ms: as a kick, as a snare, in the highs,
/// and all of it as it counts for the beat. And how loud each band is.
const Bands = struct { kick: []f32, snare: []f32, high: []f32, all: []f32, power: [3][]f32 };
/// How much there is of what on every sixteenth of a bar, from 0 to 1.
const Folded = struct {
    kick: [16]f32 = @splat(0),
    snare: [16]f32 = @splat(0),
    all: [16]f32 = @splat(0),
    /// How much it looks like a bar that begins there: with a kick on one, and snares on
    /// two and four, or on three if everything goes half as fast.
    fn bar_(f: *const Folded, one_: usize) f32 {
        const k = &f.kick;
        const s = &f.snare;
        const a = &f.all;
        const at = struct {
            fn at(x: *const [16]f32, i: usize) f32 {
                return x[i % 16];
            }
        }.at;
        const two = at(s, one_ + 4) + at(s, one_ + 12);
        const three = at(s, one_ + 8);
        const back = @max(two - at(s, one_) - three, 0.9 * (1.5 * three - at(s, one_) - 0.7 * two));
        const down = 1.2 * at(k, one_) + 0.3 * at(k, one_ + 8) - 0.4 * (at(k, one_ + 4) + at(k, one_ + 12));
        var on: f32 = 0;
        for (0..4) |i| on += at(a, one_ + 4 * i) - at(a, one_ + 4 * i + 2);
        return back + down + 0.15 * on + 0.3 * at(a, one_);
    }
    /// How many sixteenths the beats have to move.
    fn late(f: *const Folded) usize {
        var best: usize = 0;
        var most = -std.math.inf(f32);
        for (0..4) |q| {
            var v = -std.math.inf(f32);
            for (0..4) |i| v = @max(v, f.bar_(4 * i + q));
            v -= ([_]f32{ 0, 0.5, 0.2, 0.5 })[q];
            if (v > most) {
                most = v;
                best = q;
            }
        }
        return best;
    }
};
/// Beat number i lies at `at + i * long`.
const Line = struct {
    at: f64,
    long: f64,
    fn tempo(x: Line, rate: f32) f64 {
        return 60 * rate / x.long;
    }
};
/// Steps from one tempo to the next in the list of those that are tried.
const fine = 0.01;
const tempos: usize = @intFromFloat(@round(@log(fastest / @as(f64, slowest)) / fine));

const Work = struct {
    a: Allocator,
    rate: f32,
    frames: []const Pair,
    hop: usize,

    fn hops(w: *const Work, seconds: f64) usize {
        return @intFromFloat(@round(seconds * w.rate / fl(w.hop)));
    }
    fn listen(w: *const Work) !Bands {
        const n = w.frames.len / w.hop;
        var b: Bands = undefined;
        for (&b.power) |*p| p.* = try w.a.alloc(f32, n);
        // Both sides of each band at once, two filters one behind the other.
        const V = @Vector(8, f32);
        const one = [_]Filter{ .low(130, w.rate), .high(170, w.rate), .high(5000, w.rate) };
        const two = [_]Filter{ .low(130, w.rate), .low(2500, w.rate), .high(5000, w.rate) };
        var k: [2][5]V = undefined;
        for (&k, [_][3]Filter{ one, two }) |*to, from| inline for (0..5) |c| {
            var x: [8]f32 = @splat(0);
            for (from, 0..) |f, i| {
                x[2 * i] = f.c[c];
                x[2 * i + 1] = f.c[c];
            }
            to[c] = x;
        };
        var s: [4]V = @splat(@splat(0));
        for (0..n) |h| {
            var sum: V = @splat(0);
            for (w.frames[h * w.hop ..][0..w.hop]) |v| {
                const x: V = .{ v[0], v[1], v[0], v[1], v[0], v[1], 0, 0 };
                const y = k[0][0] * x + s[0];
                s[0] = k[0][1] * x - k[0][3] * y + s[1];
                s[1] = k[0][2] * x - k[0][4] * y;
                const z = k[1][0] * y + s[2];
                s[2] = k[1][1] * y - k[1][3] * z + s[3];
                s[3] = k[1][2] * y - k[1][4] * z;
                sum += z * z;
            }
            const p: [8]f32 = sum;
            for (&b.power, 0..) |to, i| to[h] = (p[2 * i] + p[2 * i + 1]) / fl32(w.hop);
            // Numbers too small to matter would only take time.
            for (&s) |*x| x.* = @select(f32, @abs(x.*) < @as(V, @splat(1e-18)), @as(V, @splat(0)), x.*);
        }
        const rises = .{ try w.rise(b.power[0], 0.06), try w.rise(b.power[1], 0.04), try w.rise(b.power[2], 0.025) };
        b.high = rises[2];
        b.kick = try w.a.alloc(f32, n);
        b.snare = try w.a.alloc(f32, n);
        b.all = try w.a.alloc(f32, n);
        for (b.kick, b.snare, 0..) |*k_, *s_, i| {
            const low = gain(b.power[0], i);
            const middle = gain(b.power[1], i);
            const high = gain(b.power[2], i);
            // A kick has hardly anything high but its click, and a hat has no body.
            const balance = @log2((middle + 1e-9) / (high + 1e-9));
            const share = std.math.clamp((3.9 - balance) / 1.3, 0, 1) * std.math.clamp((balance + 4) / 1.3, 0, 1);
            k_.* = @max(0, low - 0.25 * middle);
            s_.* = share * @sqrt(middle * high);
        }
        // Beside the usual one of its kind, and never beside less than what is loud there.
        const tops = [3]f32{ try w.loudest(b.power[0], 200), try w.loudest(b.power[1], 200), try w.loudest(b.power[2], 200) };
        for ([_][]f32{ b.kick, b.snare }, [_]f32{ tops[0], @sqrt(tops[1] * tops[2]) }) |x, top| {
            const usual = @max(try w.loudest(x, 100), 0.4 * top) + 1e-9;
            for (x) |*y| y.* = @min(1, y.* / usual);
        }
        for (b.all, 0..) |*y, i| {
            const new = @max(rises[0][i], rises[1][i], rises[2][i]);
            y.* = rises[0][i] + @sqrt(near(rises[1], i, 1) * near(rises[2], i, 1)) + 0.2 * rises[2][i] + new * (0.8 * b.kick[i] + 0.8 * b.snare[i]);
        }
        return b;
    }
    /// But for the few that stand out.
    fn loudest(w: *const Work, power: []const f32, part: usize) !f32 {
        const sorted = try w.a.dupe(f32, power);
        std.mem.sort(f32, sorted, {}, std.sort.asc(f32));
        return sorted[sorted.len - @max(1, sorted.len / part)];
    }
    /// How much power comes with what begins here.
    fn gain(power: []const f32, i: usize) f32 {
        return @max(0, near(power, i + 2, 3) - power[i -| 4]);
    }
    /// How far it gets louder than it has just been, and how much that counts beside the
    /// loudest there is. From 0 to 1.
    fn rise(w: *const Work, power: []const f32, fall: f64) ![]f32 {
        const out = try w.a.alloc(f32, power.len);
        const top = try w.loudest(power, 200);
        @memset(out, 0);
        if (top < 1e-9) return out;
        const floor = top * 1e-4;
        const keep: f32 = @floatCast(@exp(-fl(w.hop) / (fall * w.rate)));
        var level: f32 = 0;
        for (power, out, 0..) |p, *y, i| {
            // An attack may take three hops.
            if (i >= 3) level = @max(power[i - 3], level * keep);
            const more = 10 * @log10((p + floor) / (level + floor));
            const loud = 1 + @log10((p + floor) / (top + floor)) / 4;
            y.* = std.math.clamp((more - 2) / 14, 0, 1) * std.math.clamp(loud, 0, 1);
        }
        return out;
    }
    fn strike(w: *const Work, b: *const Bands) ![]Hit {
        var out: std.ArrayList(Hit) = .empty;
        const reach = w.hops(0.035);
        for (b.all, 0..) |v, i| {
            if (v < 0.12) continue;
            const lo = i -| reach;
            const hi = @min(b.all.len, i + reach + 1);
            for (b.all[lo..hi], lo..) |x, j| {
                if (x > v or x == v and j < i) break;
            } else {
                const kick = near(b.kick, i, 3);
                const snare = near(b.snare, i, 3);
                const kind: Kind = if (kick > 0.3 and kick > 0.8 * snare) .kick else if (snare > 0.3) .snare else if (near(b.high, i, 2) > 0.2) .hat else .other;
                const frame = w.exact(i);
                if (out.items.len > 0 and frame <= out.items[out.items.len - 1].frame) continue;
                try out.append(w.a, .{ .frame = frame, .kind = kind, .force = @min(1, v / 1.8) });
            }
        }
        return out.items;
    }
    /// The frame where most is new. High sounds count for more, as they are the first to
    /// come of any drum.
    fn exact(w: *const Work, hop: usize) u32 {
        const step = @max(1, @as(usize, @intFromFloat(w.rate / 4000)));
        const from = (hop -| 4) * w.hop;
        const to = @min(w.frames.len, (hop + 4) * w.hop);
        const n = (to - from) / step;
        var power: [128]f32 = undefined;
        if (n > power.len or n < 40) return @intCast(hop * w.hop);
        var last = if (from > 0) w.frames[from - 1] else w.frames[from];
        var most: f32 = 0;
        for (power[0..n], 0..) |*p, i| {
            var sum: Pair = @splat(0);
            for (w.frames[from + i * step ..][0..step]) |x| {
                sum += x * x + (x - last) * (x - last) * @as(Pair, @splat(8));
                last = x;
            }
            p.* = @reduce(.Add, sum);
            most = @max(most, p.*);
        }
        const some = most * 1e-3 + 1e-12;
        const before = 16;
        const after = 8;
        var best: f32 = 0;
        var at: usize = @min(n - after, hop * w.hop -| from);
        // Before the first frame there is silence.
        var i: usize = if (from == 0) 0 else 1;
        while (i + after <= n) : (i += 1) {
            var past: f32 = 0;
            const lo = i -| before;
            for (power[lo..i]) |p| past += p;
            past /= fl32(@max(1, i - lo));
            var next: f32 = 0;
            for (power[i..][0..after]) |p| next += p;
            next /= after;
            const v = next / (past + some) * @sqrt(next);
            if (v > best) {
                best = v;
                at = i;
            }
        }
        return @intCast(from + at * step);
    }

    fn lag(w: *const Work, i: usize) f64 {
        return 60 * w.rate / fl(w.hop) / (slowest * @exp(fl(i) * fine));
    }
    /// Hops from beat to beat, for every two seconds. It moves only as far as it has to.
    fn course(w: *const Work, all: []const f32, hint: ?f64) !?[]f64 {
        const step = w.hops(2);
        const half = w.hops(5);
        const count = @max(1, all.len / step);
        const scores = try w.a.alloc([tempos]f32, count);
        const flat = try w.a.alloc(f32, 2 * half);
        const most: usize = @intFromFloat(@ceil(w.lag(0) * 4) + 1);
        const like = try w.a.alloc(f32, most + 1);
        var prior: [tempos]f32 = undefined;
        for (&prior, 0..) |*p, i| {
            const bpm = slowest * @exp(fl(i) * fine);
            const far = if (hint) |x| @log(bpm / x) / 0.03 else @log2(bpm / 122) / 0.75;
            p.* = @floatCast(@exp(-0.5 * far * far));
        }
        for (scores, 0..) |*row, k| {
            const middle = k * step + step / 2;
            const lo = middle -| half;
            const hi = @min(all.len, middle + half);
            const x = flat[0 .. hi - lo];
            var mean: f32 = 0;
            for (all[lo..hi]) |v| mean += v;
            mean /= fl32(x.len);
            for (x, all[lo..hi]) |*y, v| y.* = v - mean;
            const whole = dot(x, x) + 1e-6;
            for (like, 0..) |*y, l| y.* = if (l + 8 < x.len) dot(x[0 .. x.len - l], x[l..]) / whole * fl32(x.len) / fl32(@max(x.len / 3, x.len - l)) else 0;
            for (row, 0..) |*y, i| {
                const l = w.lag(i);
                var sum: f32 = 0;
                for ([_]f64{ 1, 2, 4 }, [_]f32{ 0.7, 0.8, 1.3 }) |m, share| sum += share * peak(like, l * m, 1 + m * l * 0.004);
                y.* = @max(0, sum) * prior[i];
            }
            // Without any drums it says nothing.
            const much = @min(1, whole / 4);
            for (row) |*y| y.* *= much;
        }
        var total: [tempos]f32 = @splat(0);
        for (scores) |row| for (&total, row) |*t, v| {
            t.* += v;
        };
        const main = std.mem.findMax(f32, &total);
        if (total[main] <= 0) return null;
        // The path with the most of it. Each step of a hundredth has its price, and
        // everything stays within reach of the main tempo.
        const near_ = 18;
        const lo = main -| near_;
        const hi = @min(tempos, main + near_ + 1);
        const n = hi - lo;
        const from = try w.a.alloc([2 * near_ + 1]u8, count);
        var best: [2 * near_ + 1]f32 = @splat(0);
        const price = 0.12 * total[main] / fl32(count);
        for (scores, from) |row, *way| {
            var fresh: [2 * near_ + 1]f32 = @splat(0);
            for (0..n) |i| {
                var top: f32 = -std.math.inf(f32);
                for (0..n) |j| {
                    const far = fl32(if (i > j) i - j else j - i);
                    const v = best[j] - far * price;
                    if (v > top) {
                        top = v;
                        way[i] = @intCast(j);
                    }
                }
                fresh[i] = top + row[lo + i];
            }
            best = fresh;
        }
        const out = try w.a.alloc(f64, count);
        var i = std.mem.findMax(f32, best[0..n]);
        var k = count;
        while (k > 0) {
            k -= 1;
            out[k] = w.lag(lo + i);
            i = from[k][i];
        }
        return out;
    }
    /// The hops of the beats: as many attacks as possible, at the distance that the tempo
    /// has there. After Ellis, "Beat tracking by dynamic programming" (2007).
    fn follow(w: *const Work, all: []const f32, speed: []const f64) ![]f64 {
        const n = all.len;
        const step = w.hops(2);
        var power: f64 = 0;
        for (all) |v| power += v * v;
        const unit: f32 = @floatCast(@sqrt(power / fl(n)) + 1e-9);
        const sum = try w.a.alloc(f32, n);
        const from = try w.a.alloc(u32, n);
        for (0..n) |i| {
            const here = (all[i] + 0.5 * (if (i > 0) all[i - 1] else 0) + 0.5 * (if (i + 1 < n) all[i + 1] else 0)) / unit;
            const long = speed[@min(speed.len - 1, i / step)];
            const lo: usize = @intFromFloat(@round(long * 0.75));
            const hi: usize = @intFromFloat(@round(long * 1.33));
            var top: f32 = 0;
            var way: u32 = std.math.maxInt(u32);
            var d = lo;
            while (d <= @min(hi, i)) : (d += 1) {
                const far: f32 = @floatCast(@log(fl(d) / long));
                const v = sum[i - d] - 180 * far * far;
                if (v > top) {
                    top = v;
                    way = @intCast(i - d);
                }
            }
            sum[i] = here + top;
            from[i] = way;
        }
        // The last beat is the best one of the last two.
        const tail: usize = @intFromFloat(speed[speed.len - 1] * 1.5);
        var at: u32 = @intCast(n - @min(n, tail) + std.mem.findMax(f32, sum[n - @min(n, tail) ..]));
        var out: std.ArrayList(f64) = .empty;
        while (true) {
            try out.append(w.a, (fl(at) + 0.5) * fl(w.hop));
            at = from[at];
            if (at == std.math.maxInt(u32)) break;
        }
        std.mem.reverse(f64, out.items);
        return out.items;
    }
    /// One line for the whole sound, if there is one: from the stretch that is most even
    /// on outwards, a few beats at a time, so that a break without drums cannot lose a beat.
    fn straight(w: *const Work, hits: []const Hit, beats: []const f64, hint: ?f64) !?Line {
        const some = @min(beats.len, 24);
        var best = Line{ .at = 0, .long = 0 };
        var least = std.math.inf(f64);
        var k: usize = 0;
        while (k + some <= beats.len) : (k += some / 3) {
            const part = beats[k..][0..some];
            var x = Fit{};
            for (part, 0..) |b, i| x.add(fl(i), b, 1);
            var guess = x.line() orelse continue;
            // By the hits themselves, twice.
            var off: f64 = 0;
            for (0..3) |_| {
                var y = Fit{};
                off = 0;
                var mass: f64 = 0;
                for (hits) |h| {
                    const t = fl(h.frame);
                    if (t < part[0] - guess.long / 2 or t > part[some - 1] + guess.long / 2) continue;
                    const i = @round((t - guess.at) / guess.long);
                    const far = t - guess.at - i * guess.long;
                    if (@abs(far) > 0.12 * guess.long) continue;
                    const m = weigh(h, far, w.rate);
                    y.add(i, t, m);
                    off += m * @abs(far);
                    mass += m;
                }
                if (y.count < some / 3) break;
                guess = y.line() orelse break;
                off = off / mass + 0.02 * w.rate / mass;
            } else if (off < least) {
                least = off;
                best = .{ .at = guess.at - guess.long * @round((guess.at - part[0]) / guess.long), .long = guess.long };
                best = .{ .at = best.at, .long = best.long };
            }
        }
        if (best.long == 0) return null;
        // Now further and further out, with all hits that were passed by so far.
        const middle = best.at + fl(some) / 2 * best.long;
        var reach = fl(some) / 2 * best.long;
        const whole = fl(w.frames.len);
        while (true) {
            reach += 12 * best.long;
            for (0..2) |_| {
                var y = Fit{};
                for (hits) |h| {
                    const t = fl(h.frame);
                    if (@abs(t - middle) > reach) continue;
                    const i = @round((t - best.at) / best.long);
                    const far = t - best.at - i * best.long;
                    if (@abs(far) > 0.1 * best.long) continue;
                    y.add(i, t, weigh(h, far, w.rate));
                }
                best = y.line() orelse return null;
            }
            if (middle - reach < 0 and middle + reach > whole) break;
        }
        // Everywhere the drums have to lie on it, and not only on average.
        const piece = 16 * best.long;
        var far: std.ArrayList(f64) = .empty;
        var on: f64 = 0;
        var all: f64 = 0;
        var i: usize = 0;
        var start: f64 = 0;
        var bad: usize = 0;
        var pieces: usize = 0;
        while (start < whole) : (start += piece) {
            far.clearRetainingCapacity();
            while (i < hits.len and fl(hits[i].frame) < start + piece) : (i += 1) {
                const t = fl(hits[i].frame);
                const off = t - best.at - @round((t - best.at) / best.long) * best.long;
                if (hits[i].kind == .kick or hits[i].kind == .snare) {
                    // Sixteenths count as well.
                    const turns = 4 * (t - best.at) / best.long;
                    all += hits[i].force;
                    if (@abs(turns - @round(turns)) * best.long / 4 < 0.016 * w.rate) on += hits[i].force;
                }
                if (@abs(off) < 0.12 * best.long and hits[i].force > 0.2) try far.append(w.a, off);
            }
            if (far.items.len < 5) continue;
            std.mem.sort(f64, far.items, {}, std.sort.asc(f64));
            pieces += 1;
            if (@abs(far.items[far.items.len / 2]) > 0.011 * w.rate) bad += 1;
        }
        if (bad * 12 > pieces or on < 0.5 * all) return null;
        // A tempo without many digits, if that stays on the drums from end to end.
        const bpm = best.tempo(w.rate);
        const seconds = whole / w.rate;
        for ([_]f64{ 1, 2, 10 }, [_]f64{ 0.007, 0.004, 0.002 }) |parts, most| {
            const round = if (hint) |x| x else @round(bpm * parts) / parts;
            if (@abs(round / bpm - 1) * seconds / 2 > most) continue;
            const long = 60 * w.rate / round;
            const turns = @round((whole / 2 - best.at) / best.long);
            return .{ .at = best.at + turns * (best.long - long), .long = long };
        }
        return best;
    }
    fn ruled(w: *const Work, x: Line) ![]f64 {
        var i = @ceil(-(x.at + 0.002 * w.rate) / x.long);
        var out: std.ArrayList(f64) = .empty;
        while (x.at + i * x.long < fl(w.frames.len)) : (i += 1) try out.append(w.a, @max(0, x.at + i * x.long));
        return out.items;
    }
    /// Each beat goes to the drum beside it, and then a little towards where those
    /// around it would have it, because nobody plays that evenly.
    fn smooth(w: *const Work, hits: []const Hit, raw: []const f64) ![]f64 {
        const Beat = struct { at: f64, mass: f64 };
        const beats = try w.a.alloc(Beat, raw.len);
        var i: usize = 0;
        const reach = 0.05 * w.rate;
        for (beats, raw) |*b, t| {
            b.* = .{ .at = t, .mass = 0.03 };
            while (i > 0 and fl(hits[i - 1].frame) > t - reach) i -= 1;
            while (i < hits.len and fl(hits[i].frame) < t - reach) i += 1;
            var most: f64 = 0;
            var j = i;
            while (j < hits.len and fl(hits[j].frame) <= t + reach) : (j += 1) {
                const far = (fl(hits[j].frame) - t) / reach;
                const v = weigh(hits[j], 0, w.rate) * (1 - 0.6 * far * far);
                if (v <= most) continue;
                most = v;
                b.* = .{ .at = fl(hits[j].frame), .mass = v };
            }
        }
        const out = try w.a.alloc(f64, raw.len);
        for (out, 0..) |*y, k| {
            const lo = k -| 3;
            const hi = @min(beats.len, k + 4);
            var fit = Fit{};
            for (beats[lo..hi], lo..) |b, j| {
                const far = fl(j) - fl(k);
                fit.add(far, b.at, b.mass * (1 - far * far / 16));
            }
            const line = fit.line() orelse {
                y.* = beats[k].at;
                continue;
            };
            // A drum that is far off counts less than one that is nearly there.
            const share = std.math.clamp(beats[k].mass * 2, 0, 0.7);
            y.* = line.at + (beats[k].at - line.at) * share;
        }
        // As far as there is sound, before the first one and after the last.
        var all: std.ArrayList(f64) = .empty;
        const first = (out[@min(8, out.len - 1)] - out[0]) / fl(@min(8, out.len - 1));
        var t = out[0] - first;
        while (t > -0.002 * w.rate) : (t -= first) try all.append(w.a, @max(0, t));
        std.mem.reverse(f64, all.items);
        try all.appendSlice(w.a, out);
        const last = (out[out.len - 1] - out[out.len - 1 - @min(8, out.len - 1)]) / fl(@min(8, out.len - 1));
        t = out[out.len - 1] + last;
        while (t < fl(w.frames.len)) : (t += last) try all.append(w.a, t);
        // In order, whatever happens.
        var n: usize = 0;
        for (all.items) |x| if (x > -0.01 * w.rate and x < fl(w.frames.len) and (n == 0 or x > all.items[n - 1] + 0.1 * w.rate)) {
            all.items[n] = @max(0, x);
            n += 1;
        };
        return all.items[0..n];
    }
    fn heard(w: *const Work, x: []const f32, frame: f64, reach: usize) f32 {
        if (frame < 0) return 0;
        return near(x, @min(x.len - 1, @as(usize, @intFromFloat(frame / fl(w.hop)))), reach);
    }
    /// If all snares lie halfway between two beats, while the kicks are where they should
    /// be, there are twice as many beats.
    fn slow(w: *const Work, b: *const Bands, beats: []const f64, told: bool) bool {
        const reach = w.hops(0.02);
        const long = (beats[beats.len - 1] - beats[0]) / fl(beats.len - 1);
        if (told or 120 * w.rate / long > fastest) return false;
        var on = [2]f32{ 0, 0 };
        var off = [2]f32{ 0, 0 };
        var turns = [2]f32{ 0, 0 };
        for (beats[0 .. beats.len - 1], 0..) |x, i| turns[i % 2] += w.heard(b.snare, x, reach);
        for (beats[0 .. beats.len - 1], beats[1..]) |x, y| for ([_][]const f32{ b.kick, b.snare }, 0..) |band, i| {
            on[i] += w.heard(band, x, reach);
            off[i] += w.heard(band, (x + y) / 2, reach);
        };
        const some = 0.1 * fl32(beats.len);
        if (off[1] > 3 * on[1] + some and on[0] > 0.6 * off[0]) return true;
        // Or there is a snare on every beat, and the kicks are between them.
        const every = @min(turns[0], turns[1]) > 0.6 * @max(turns[0], turns[1]) and on[1] > 3 * off[1] + some;
        return every and off[0] > on[0] + some;
    }
    /// All bars on top of each other.
    fn fold(w: *const Work, b: *const Bands, beats: []const f64) Folded {
        const reach = w.hops(0.018);
        var f = Folded{};
        for (beats[0 .. beats.len - 1], beats[1..], 0..) |x, y, i| for (0..4) |q| {
            const t = x + (y - x) * fl(q) / 4;
            const k = 4 * (i % bar) + q;
            f.kick[k] += w.heard(b.kick, t, reach);
            f.snare[k] += w.heard(b.snare, t, reach);
            f.all[k] += w.heard(b.all, t, reach);
        };
        const n = fl32(beats.len - 1) / bar;
        for ([_]*[16]f32{ &f.kick, &f.snare, &f.all }, [_]f32{ n, n, 2.5 * n }) |x, m| for (x) |*v| {
            v.* /= m;
        };
        return f;
    }
    /// How much more there is on the beats than beside them.
    fn clear(w: *const Work, all: []const f32, beats: []const f64) f32 {
        const reach = w.hops(0.016);
        var on: f32 = 0;
        var off: f32 = 0;
        for (beats[0 .. beats.len - 1], beats[1..]) |x, y| {
            on += w.heard(all, x, reach);
            off += 0.5 * (w.heard(all, x + 0.38 * (y - x), reach) + w.heard(all, x + 0.62 * (y - x), reach));
        }
        return std.math.clamp((on - off) / (on + off + 0.3 * fl32(beats.len)), 0, 1);
    }
    /// What sounds in each beat, note by note over three octaves.
    fn harmony(w: *const Work, beats: []const f64) ![][notes]f32 {
        const out = try w.a.alloc([notes]f32, beats.len);
        const skip: usize = @intFromFloat(@max(1, @round(w.rate / 6000)));
        const V = @Vector(notes, f32);
        var turns: [notes]f32 = undefined;
        for (&turns, 0..) |*x, k| x.* = @floatCast(2 * @cos(2 * std.math.pi * 65.406 * @exp2(fl(k) / 12) * fl(skip) / w.rate));
        const turn: V = turns;
        for (out, beats, 0..) |*y, t, i| {
            const from: usize = @intFromFloat(t);
            const to = if (i + 1 < beats.len) @min(w.frames.len, @as(usize, @intFromFloat(beats[i + 1]))) else w.frames.len;
            const n = (to -| from) / skip;
            var x1: V = @splat(0);
            var x2: V = @splat(0);
            for (0..n) |k| {
                var sum: Pair = @splat(0);
                for (w.frames[from + k * skip ..][0..skip]) |v| sum += v;
                const win = 0.5 - 0.5 * @cos(2 * std.math.pi * (fl32(k) + 0.5) / fl32(n));
                const z = @mulAdd(V, turn, x1, @splat((sum[0] + sum[1]) * win)) - x2;
                x2 = x1;
                x1 = z;
            }
            const power: V = @max(@as(V, @splat(0)), x1 * x1 + x2 * x2 - turn * x1 * x2);
            y.* = @as(V, @sqrt(@sqrt(power)));
        }
        return out;
    }
    /// Which of the first beats begins a bar.
    fn downbeat(w: *const Work, b: *const Bands, beats: []const f64) !usize {
        const n = beats.len;
        // How loud each band is from beat to beat, in decibels.
        const loud = try w.a.alloc([3]f32, n);
        for (loud, 0..) |*y, i| {
            const from = @min(b.kick.len - 1, @as(usize, @intFromFloat(@max(0, beats[i]) / fl(w.hop))));
            const to = if (i + 1 < n) @min(b.kick.len, @max(from + 1, @as(usize, @intFromFloat(beats[i + 1] / fl(w.hop))))) else b.kick.len;
            for (y, b.power) |*v, p| {
                var sum: f32 = 0;
                for (p[from..to]) |x| sum += x;
                v.* = 10 * @log10(sum / fl32(to - from) + 1e-7);
            }
        }
        const folded = w.fold(b, beats);
        var change: [bar]f32 = @splat(0);
        var changes: f32 = 0;
        const tones = try w.harmony(beats);
        var chord: [bar]f32 = @splat(0);
        var chords: f32 = 0;
        for (0..n) |i| {
            if (i == 0 or i + 1 >= n) continue;
            const some = @min(bar, i, n - i);
            var far: f32 = 0;
            for (0..3) |c| {
                var past: f32 = 0;
                var next: f32 = 0;
                for (0..some) |j| {
                    past += loud[i - 1 - j][c];
                    next += loud[i + j][c];
                }
                far += @abs(next - past) / fl32(some);
            }
            // Only what is a real change, as where a part begins.
            const v = @min(20, @max(0, far - 4)) / 10;
            change[i % bar] += v;
            changes += v;
            // Another chord.
            const h = 1 - alike(&tones[i], &tones[i - 1]);
            chord[i % bar] += h;
            chords += h;
        }
        var best: usize = 0;
        var most = -std.math.inf(f32);
        for (0..bar) |i| {
            const new = change[i] / (changes + 1) + 1.5 * (chord[i] / (chords + 0.02 * fl32(n)) - 1.0 / @as(f32, bar));
            const v = folded.bar_(4 * i) + 1.2 * new - 0.02 * fl32(i);
            if (v > most) {
                most = v;
                best = i;
            }
        }
        return best;
    }
};
/// Semitones from C2 on.
const notes = 36;
/// From 0 to 1, apart from how loud they are.
fn alike(a: *const [notes]f32, b: *const [notes]f32) f32 {
    const x: @Vector(notes, f32) = a.*;
    const y: @Vector(notes, f32) = b.*;
    const both = @reduce(.Add, x * y);
    return if (both <= 1e-9) 1 else both / @sqrt(@reduce(.Add, x * x) * @reduce(.Add, y * y));
}
/// Less than one if the beats had to be picked here and there.
fn even(beats: []const f64) f32 {
    var off: f64 = 0;
    for (beats[0 .. beats.len - 2], beats[1 .. beats.len - 1], beats[2..]) |x, y, z| off += @abs((z - y) - (y - x));
    const share = off / (beats[beats.len - 1] - beats[0]);
    return @floatCast(std.math.clamp(1.6 - 15 * share, 0.2, 1));
}
/// Drums say more about the beat than anything else, and what lies far off says less.
fn weigh(h: Hit, far: f64, rate: f32) f64 {
    const x = far / (0.008 * rate);
    const kind: f64 = switch (h.kind) {
        .kick => 1,
        .snare => 0.8,
        .hat => 0.35,
        .other => 0.3,
    };
    return kind * h.force / (1 + x * x);
}
/// The straight line through points that count more or less.
const Fit = struct {
    count: usize = 0,
    m: f64 = 0,
    x: f64 = 0,
    y: f64 = 0,
    xx: f64 = 0,
    xy: f64 = 0,
    fn add(f: *Fit, x: f64, y: f64, m: f64) void {
        f.count += 1;
        f.m += m;
        f.x += m * x;
        f.y += m * y;
        f.xx += m * x * x;
        f.xy += m * x * y;
    }
    fn line(f: *const Fit) ?Line {
        const d = f.m * f.xx - f.x * f.x;
        if (f.count < 3 or d <= 1e-9 * f.m * f.xx) return null;
        const long = (f.m * f.xy - f.x * f.y) / d;
        if (!(long > 1)) return null;
        return .{ .at = (f.y - long * f.x) / f.m, .long = long };
    }
};
/// Two poles, as Butterworth has them.
const Filter = struct {
    c: [5]f32,
    fn make(hz: f64, rate: f64, high_: bool) Filter {
        const x = 2 * std.math.pi * @min(hz, 0.45 * rate) / rate;
        const q = @sin(x) / @sqrt(2.0);
        const a = 1 + q;
        const top = if (high_) (1 + @cos(x)) / 2 else (1 - @cos(x)) / 2;
        return .{ .c = .{ @floatCast(top / a), @floatCast((if (high_) -2 * top else 2 * top) / a), @floatCast(top / a), @floatCast(-2 * @cos(x) / a), @floatCast((1 - q) / a) } };
    }
    fn low(hz: f64, rate: f64) Filter {
        return make(hz, rate, false);
    }
    fn high(hz: f64, rate: f64) Filter {
        return make(hz, rate, true);
    }
};
fn near(x: []const f32, i: usize, reach: usize) f32 {
    var y: f32 = 0;
    for (x[i -| reach..@min(x.len, i + reach + 1)]) |v| y = @max(y, v);
    return y;
}
/// The highest value around a place between two entries.
fn peak(x: []const f32, at: f64, reach: f64) f32 {
    const lo: usize = @intFromFloat(@max(0, @floor(at - reach)));
    const hi: usize = @min(x.len, @as(usize, @intFromFloat(@ceil(at + reach))) + 1);
    var y: f32 = 0;
    for (lo..@max(lo, hi)) |i| {
        const far: f32 = @floatCast(@abs(fl(i) - at) / (reach + 1));
        y = @max(y, x[i] * (1 - 0.3 * far * far));
    }
    return y;
}
fn dot(x: []const f32, y: []const f32) f32 {
    const V = @Vector(16, f32);
    const n = @min(x.len, y.len);
    var sum: V = @splat(0);
    var i: usize = 0;
    while (i + 16 <= n) : (i += 16) sum += @as(V, x[i..][0..16].*) * @as(V, y[i..][0..16].*);
    var out = @reduce(.Add, sum);
    while (i < n) : (i += 1) out += x[i] * y[i];
    return out;
}
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
fn fl32(v: anytype) f32 {
    return @floatFromInt(v);
}

test {
    _ = @import("pulse_tests.zig");
}
