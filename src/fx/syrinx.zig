//! Syrinx: takes a voice apart into its single pulses, one for each time the vocal cords
//! close, and sings them again at another pitch. Each pulse carries the shape of the
//! throat and the mouth with it, so a voice that is moved keeps its character, and one
//! that keeps its pitch can get another throat.
//!
//! What has no pitch, breath and consonants, goes through piece by piece as it came in. A
//! voice that is not moved comes out exactly as it went in, only later.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;

pub const most = 4;
/// The lowest note that is found, in hertz. A lower one takes longer to be sure about.
pub const lowest = [_]f32{ 60, 90, 150 };
pub const range_names = [_][]const u8{ "Low", "Middle", "High" };
const highest = 1200;
/// How long the pieces of a sound without a pitch are, in seconds.
const piece = 0.005;

/// Finds the pitch of a single voice some 250 times a second.
pub const Ear = struct {
    factor: usize,
    speed: f32,
    first: usize,
    last: usize,
    hop: usize,
    dull: [2]d.Svf = @splat(.{}),
    dull_setup: d.Svf.Setup,
    rumble: d.Svf = .{},
    rumble_setup: d.Svf.Setup,
    skip: usize = 0,
    at: usize = 0,
    clock: usize = 0,
    past: [2 * room]f32 = @splat(0),
    likes: [room / 2]f32 = undefined,
    sums: [room + 1]f32 = undefined,
    /// In hertz, or 0 if there is no pitch.
    hz: f32 = 0,
    /// How much one wave is like the next, up to 1.
    likeness: f32 = 0,
    /// The mean level of the last 20 ms.
    level: f32 = 0,
    const room = 1024;
    const least = 1e-4;

    pub fn init(rate: f32, low: f32) Ear {
        const factor: usize = @intFromFloat(@max(1, @round(rate / 16000)));
        const speed = rate / @as(f32, @floatFromInt(factor));
        return .{
            .factor = factor,
            .speed = speed,
            .first = @max(3, @as(usize, @intFromFloat(speed / highest))),
            .last = @min(room / 2 - 3, @as(usize, @intFromFloat(@ceil(speed / low)))),
            .hop = @intFromFloat(@round(speed * 0.004)),
            .dull_setup = .init(.low, 3400, std.math.sqrt1_2, 0, rate),
            .rumble_setup = .init(.high, 45, std.math.sqrt1_2, 0, rate),
        };
    }
    /// True when there is a new reading.
    pub fn push(e: *Ear, x: f32) bool {
        var y = e.rumble.tick(&e.rumble_setup, both(x));
        for (&e.dull) |*f| y = f.tick(&e.dull_setup, y);
        e.skip += 1;
        if (e.skip < e.factor) return false;
        e.skip = 0;
        e.past[e.at] = y[0];
        e.past[e.at + room] = y[0];
        e.at = (e.at + 1) % room;
        e.clock += 1;
        if (e.clock < e.hop) return false;
        e.clock = 0;
        e.look();
        return true;
    }
    fn dot(a: []const f32, b: []const f32) f32 {
        const V = @Vector(8, f32);
        var sum: V = @splat(0);
        var i: usize = 0;
        while (i + 8 <= a.len) : (i += 8) sum += @as(V, a[i..][0..8].*) * @as(V, b[i..][0..8].*);
        var rest = @reduce(.Add, sum);
        while (i < a.len) : (i += 1) rest += a[i] * b[i];
        return rest;
    }
    fn top(e: *const Ear, i: usize) [2]f32 {
        const a = e.likes[i - 1];
        const b = e.likes[i];
        const c = e.likes[i + 1];
        const bend = a - 2 * b + c;
        const by = if (bend < -1e-9) std.math.clamp(0.5 * (a - c) / bend, -0.5, 0.5) else 0;
        return .{ @as(f32, @floatFromInt(i)) + by, b - 0.25 * (a - c) * by };
    }
    fn peak(e: *const Ear, i: usize) bool {
        return e.likes[i] >= e.likes[i - 1] and e.likes[i] > e.likes[i + 1];
    }
    fn look(e: *Ear) void {
        const end = e.at + room;
        const short: usize = @intFromFloat(e.speed * 0.008);
        e.sums[0] = 0;
        const wide: usize = @intFromFloat(e.speed * 0.02);
        for (0..@max(wide, @max(short, e.last + 1) + e.last + 1)) |i| e.sums[i + 1] = e.sums[i] + e.past[end - 1 - i] * e.past[end - 1 - i];
        e.level = @sqrt(e.sums[wide] / @as(f32, @floatFromInt(wide)));
        const before = e.hz;
        e.hz = 0;
        e.likeness = 0;
        if (!(e.level > least)) return;
        var best: f32 = 0;
        for (e.first - 1..e.last + 2) |lag| {
            const width = @max(short, lag);
            const power = e.sums[width] + e.sums[width + lag] - e.sums[lag];
            const same = dot(e.past[end - width .. end], e.past[end - width - lag .. end - lag]);
            e.likes[lag] = if (power > 1e-12) 2 * same / power else 0;
        }
        for (e.first..e.last + 1) |i| if (e.peak(i)) {
            best = @max(best, e.top(i)[1]);
        };
        e.likeness = best;
        // Whoever sings already may get hoarse.
        if (best < @as(f32, if (before > 0) 0.6 else 0.78)) return;
        // Twice the time is as much alike, so the first one counts that is nearly as good.
        // It has to come after the wave has been unlike itself.
        var apart = false;
        for (e.first..e.last + 1) |i| {
            if (e.likes[i - 1] < 0.5 * best) apart = true;
            if (!apart and i > e.first or !e.peak(i)) continue;
            const lag, const good = e.top(i);
            const hz = e.speed / lag;
            // A jump of an octave upwards has to be surer than anything else.
            const need: f32 = if (before > 0 and hz > 1.6 * before) 0.95 else 0.9;
            if (good < need * best) continue;
            // A short wave is measured over several of them.
            var exact = lag;
            var n: f32 = 2;
            while (n * lag < @min(e.speed * 0.009, @as(f32, @floatFromInt(e.last - 1)))) : (n += 1) {
                const about: usize = @intFromFloat(@round(n * exact));
                const k = for ([_]usize{ about, about - 1, about + 1 }) |k| {
                    if (e.peak(k)) break k;
                } else break;
                const far, const still = e.top(k);
                if (still < 0.9 * good) break;
                exact = far / n;
            }
            e.hz = e.speed / exact;
            return;
        }
    }
    /// How far from this place the middle of the power lies within one wave, in frames of
    /// the ear, and how sure that is. `back` counts from the newest one.
    fn middle(e: *const Ear, back: f32, long: f32) [2]f32 {
        const n: usize = @intFromFloat(@round(long));
        const start = back + 0.5 * long;
        if (start + 1 >= room or start < long) return .{ 0, 0 };
        const from = e.at + room - 1 - @as(usize, @intFromFloat(@round(start)));
        const by = std.math.tau / @as(f32, @floatFromInt(n));
        const turn = [2]f32{ @cos(by), @sin(by) };
        var c: f32 = -1;
        var s: f32 = 0;
        var re: f32 = 0;
        var im: f32 = 0;
        var sum: f32 = 1e-12;
        for (e.past[from..][0..n]) |x| {
            const p = x * x;
            re += p * c;
            im += p * s;
            sum += p;
            const next = c * turn[0] - s * turn[1];
            s = s * turn[0] + c * turn[1];
            c = next;
        }
        return .{ std.math.atan2(im, re) / std.math.tau * long, @sqrt(re * re + im * im) / sum };
    }
};

/// A place where a pulse has its middle.
pub const Mark = struct {
    at: f64 = 0,
    /// Up to the next one, in frames.
    gap: f32,
    /// 0 without a pitch.
    hz: f32 = 0,
    /// How far each singer moves it, in half steps.
    bend: [most]f32 = @splat(0),
    pub fn pitch(m: *const Mark) f32 {
        return 69 + 12 * @log2(m.hz / 440);
    }
};
pub const Throat = struct {
    rate: f32,
    line: d.Line,
    ear: Ear,
    /// Frames of the longest wave.
    longest: f32,
    late: u32,
    /// The number of the newest frame.
    now: f64 = -1,
    marks: [count]Mark = undefined,
    /// So many there were in all.
    placed: usize = 0,
    const count = 128;

    pub fn lateBy(range: usize, rate: f32) u32 {
        return @intFromFloat(@ceil(2 * rate / lowest[@min(range, lowest.len - 1)]) + 8);
    }
    pub fn init(alloc: std.mem.Allocator, rate: f32) !Throat {
        var t = Throat{ .rate = rate, .line = try .init(alloc, 5.5 * rate / lowest[0] + 64), .ear = undefined, .longest = 0, .late = 0 };
        _ = t.listen(1);
        return t;
    }
    pub fn deinit(t: *Throat, alloc: std.mem.Allocator) void {
        t.line.deinit(alloc);
    }
    /// Looks for another range from now on. True if that is a change, and then every singer
    /// has to begin again.
    pub fn listen(t: *Throat, range: usize) bool {
        const late = lateBy(range, t.rate);
        if (late == t.late) return false;
        t.late = late;
        t.longest = t.rate / lowest[@min(range, lowest.len - 1)];
        t.ear = .init(t.rate, lowest[@min(range, lowest.len - 1)]);
        t.now = -1;
        const gap = t.rate * piece;
        for (t.marks[0..2], [_]f64{ -2, -1 }) |*m, k| m.* = .{ .at = @floor(k * gap), .gap = gap };
        t.marks[0].gap = @floatCast(t.marks[1].at - t.marks[0].at);
        t.marks[1].gap = @floatCast(-t.marks[1].at);
        t.placed = 2;
        return true;
    }
    pub fn push(t: *Throat, x: Pair) void {
        t.line.push(x);
        t.now += 1;
        _ = t.ear.push(0.5 * (x[0] + x[1]));
    }
    /// The voice as it came in, at the time when it comes out.
    pub fn plain(t: *const Throat) Pair {
        return t.line.tap(t.late);
    }
    /// The next mark, once everything about it is known. Whoever gets it says how far it
    /// is bent. Until there is none left.
    pub fn next(t: *Throat) ?*Mark {
        const last = t.marks[(t.placed - 1) % count];
        const at = last.at + last.gap;
        if (t.now < at + 0.5 * t.longest) return null;
        const m = &t.marks[t.placed % count];
        m.* = .{ .at = at, .gap = @round(t.rate * piece), .hz = t.ear.hz };
        t.placed += 1;
        if (m.hz > 0) {
            const long = t.rate / m.hz;
            const f: f32 = @floatFromInt(t.ear.factor);
            const by, const sure = t.ear.middle(@as(f32, @floatCast(t.now - at)) / f, long / f);
            // The first one goes where the pulse is. After that a mark only creeps there,
            // so slowly that nobody hears it.
            const edge: f32 = if (last.hz == 0) 0.5 * long else 0.003 * long;
            m.gap = long + std.math.clamp(by * f * @min(1, 3 * sure), -edge, edge);
        } else if (at != @floor(at)) m.gap += @floatCast(@ceil(at) - at);
        return m;
    }
};

/// One voice made of the pulses.
pub const Singer = struct {
    /// Where its next pulse has its middle.
    to: f64 = 0,
    mark: usize = 1,
    grains: [slots]Grain = @splat(.{}),
    /// The size of the throat goes the other way: 2 is one of half the length.
    size: f32 = 1,
    /// How loud what has no pitch is.
    breath: f32 = 1,
    const slots = 10;
    const Grain = struct {
        on: bool = false,
        /// The middle of it as it went in, and where that comes out.
        from: f64 = 0,
        to: f64 = 0,
        left: f32 = 1,
        right: f32 = 1,
        speed: f32 = 1,
        gain: f32 = 1,
    };
    /// Both halves of two neighbors add up to 1.
    fn swell(x: f32) f32 {
        const y = std.math.clamp(x, 0, 1);
        return y * y * (3 - 2 * y);
    }
    /// For a time in which nobody hears it.
    pub fn rest(s: *Singer) void {
        s.grains = @splat(.{});
    }
    pub fn tick(s: *Singer, t: *const Throat, which: usize) Pair {
        const now = t.now - @as(f64, @floatFromInt(t.late));
        for (0..4) |_| if (!s.begin(t, which, now)) break;
        var out = both(0);
        for (&s.grains) |*g| if (g.on) {
            const u: f32 = @floatCast(now - g.to);
            if (u >= g.right) {
                g.on = false;
                continue;
            }
            const w = swell(if (u < 0) 1 + u / g.left else 1 - u / g.right);
            out += between(&t.line, t.now - g.from - (now - g.to) * g.speed) * both(w * g.gain);
        };
        return out;
    }
    /// As `Line.smooth`, but the place is known so well that a voice that is not moved
    /// loses nothing.
    fn between(l: *const d.Line, back: f64) Pair {
        const place = std.math.clamp(back, 1, l.most());
        const whole: usize = @intFromFloat(place);
        const x: f32 = @floatCast(place - @floor(place));
        const t = both(x);
        const a = l.tap(whole - 1);
        const b = l.tap(whole);
        const c = l.tap(whole + 1);
        const e = l.tap(whole + 2);
        const c1 = (c - a) * both(0.5);
        const c2 = a - b * both(2.5) + c * both(2) - e * both(0.5);
        const c3 = (e - a) * both(0.5) + (b - c) * both(1.5);
        return ((c3 * t + c2) * t + c1) * t + b;
    }
    fn begin(s: *Singer, t: *const Throat, which: usize, now: f64) bool {
        // Marks that are too old are gone.
        s.mark = @max(s.mark, t.placed -| (Throat.count - 2), 1);
        if (s.to < now) s.to = now;
        while (s.mark + 1 < t.placed and @abs(t.marks[(s.mark + 1) % Throat.count].at - s.to) < @abs(t.marks[s.mark % Throat.count].at - s.to)) s.mark += 1;
        const m = &t.marks[s.mark % Throat.count];
        const before = &t.marks[(s.mark - 1) % Throat.count];
        const sung = m.hz > 0;
        const ratio = if (sung) @exp2(std.math.clamp(m.bend[which], -30, 30) / 12) else 1;
        const size = std.math.clamp(s.size, @max(0.5, ratio * 0.25), 2);
        // A piece without a pitch goes where it was.
        if (!sung and m.at >= now) s.to = m.at;
        var left = @min(before.gap / (if (sung) size else 1), t.longest);
        if (now < s.to - left) return false;
        // One that begins too late swells faster.
        if (now > s.to - left + 1) left = @floatCast(@max(1, s.to - now));
        for (&s.grains) |*g| if (!g.on) {
            g.* = .{
                .on = true,
                .from = m.at,
                .to = s.to,
                .left = left,
                .right = @max(1, @min(m.gap / (if (sung) size else 1), t.longest)),
                .speed = size,
                // More of them in the same time would be louder, and shorter ones softer.
                .gain = if (sung) @sqrt(size / ratio) else s.breath,
            };
            break;
        };
        s.to += @max(8, m.gap / ratio);
        return true;
    }
};

pub const key_names = [_][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
pub const scale_names = [_][]const u8{ "Chromatic", "Major", "Minor", "Harm. minor", "Mel. minor", "Dorian", "Phrygian", "Lydian", "Mixolydian", "Major pent.", "Minor pent.", "Blues", "Whole tone" };
const scale_bits = blk: {
    const steps = [_][]const u4{
        &.{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 }, &.{ 0, 2, 4, 5, 7, 9, 11 }, &.{ 0, 2, 3, 5, 7, 8, 10 }, &.{ 0, 2, 3, 5, 7, 8, 11 },
        &.{ 0, 2, 3, 5, 7, 9, 11 },                 &.{ 0, 2, 3, 5, 7, 9, 10 }, &.{ 0, 1, 3, 5, 7, 8, 10 }, &.{ 0, 2, 4, 6, 7, 9, 11 },
        &.{ 0, 2, 4, 5, 7, 9, 10 },                 &.{ 0, 2, 4, 7, 9 },        &.{ 0, 3, 5, 7, 10 },       &.{ 0, 3, 5, 6, 7, 10 },
        &.{ 0, 2, 4, 6, 8, 10 },
    };
    var a: [steps.len]u12 = @splat(0);
    for (&a, steps) |*bits, list| for (list) |n| {
        bits.* |= 1 << n;
    };
    break :blk a;
};
/// Where the notes come from that a voice may sing.
pub const Follow = enum {
    scale,
    key,
    chords,
    pub const names = [_][]const u8{ "Own scale", "Song key", "Song chords" };
};
/// The notes that are allowed, and how they are tuned.
pub const Notes = struct {
    bits: u12 = 0xfff,
    off: ?*const [128]f32 = null,

    pub fn of(follow: Follow, key: usize, scale: usize, c: *const d.Clock) Notes {
        const own = std.math.rotl(u12, scale_bits[@min(scale, scale_bits.len - 1)], key % 12);
        const bits = switch (follow) {
            .scale => own,
            .key => if (c.song) |s| s.key else own,
            .chords => if (c.song) |s| (if (s.chord != 0) s.chord else s.key) else own,
        };
        return .{ .bits = if (bits == 0) 0xfff else bits, .off = c.tuning };
    }
    pub fn has(n: Notes, key: i32) bool {
        return n.bits >> @intCast(@mod(key, 12)) & 1 != 0;
    }
    /// As a number of half steps, with 69 at 440 Hz.
    pub fn pitch(n: Notes, key: i32) f32 {
        return @as(f32, @floatFromInt(key)) + if (n.off) |off| off[@intCast(std.math.clamp(key, 0, 127))] else 0;
    }
    /// The one that is closest. The one that is held has to be left by some more than half
    /// the way, so that a voice between two of them does not flutter.
    pub fn nearest(n: Notes, place: f32, held: ?i32) i32 {
        const middle: i32 = @intFromFloat(@round(std.math.clamp(place, 0, 127)));
        var best = middle;
        var least: f32 = 1000;
        var k = middle - 12;
        while (k <= middle + 12) : (k += 1) if (n.has(k)) {
            const far = @abs(n.pitch(k) - place) - @as(f32, if (held == k) 0.3 else 0);
            if (far < least) {
                least = far;
                best = k;
            }
        };
        return best;
    }
    /// So many notes further up or down.
    pub fn step(n: Notes, key: i32, by: i32) i32 {
        var k = key;
        var left = @abs(by);
        const way: i32 = if (by < 0) -1 else 1;
        while (left > 0) {
            k += way;
            if (n.has(k)) left -= 1;
        }
        return k;
    }
};
