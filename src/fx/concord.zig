//! Concord: moves the notes inside a whole sound, a chord, a loop or a mix, to those that
//! are allowed: a scale, the key or the chords of the song, or whatever a second sound
//! plays. The sound is taken apart into spectra. Each peak in them is a partial, and
//! partials that stand at whole multiples of one frequency are one note and move together,
//! so that an instrument keeps its colour. A peak is moved with the bins around it, and its
//! phase is turned on by as much as it moved, after Jean Laroche and Mark Dolson (1999).
//! Both sides move alike, so the picture stays. What is no tone, a drum or a breath, stays.
const std = @import("std");
const d = @import("dsp.zig");
const spectrum = @import("spectrum.zig");
const syrinx = @import("syrinx.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Concord = @This();

pub const info = d.Info{ .name = "Pitch Map", .what = "Pitch mapping", .words = "polyphonic tuning autotune chord scale harmony remap key change pitch correction spectral mix loop retune melodyne", .side = "Notes", .cv = "Shift", .whole = true, .mix = 100, .params = &.{
    d.choice("FOLLOW", &(syrinx.Follow.names ++ [_][]const u8{"Notes jack"}), 0),
    d.choice("KEY", &syrinx.key_names, 0),
    d.choice("SCALE", &syrinx.scale_names, 1),
    d.choice("OTHERS", &.{ "Move", "Silence" }, 0),
    d.knob("AMOUNT", 100),
    d.range("GLIDE MS", 0, 1000, 30),
    d.knob("HUMAN", 20),
    d.knob("PARTIALS", 0),
    d.range("SHIFT", -24, 24, 0),
    d.range("NOISE", 0, 200, 100),
    d.curved("FROM HZ", 20, 2000, 60),
    d.curved("TO HZ", 500, 20000, 5000),
    .{ .name = "WINDOW", .max = 1, .initial = 1, .labels = &.{ "Quick", "Fine" }, .fixed = true },
    d.tenths("OUT DB", -240, 240, 0),
} };

const hop = 1024;
const sizes = [_]usize{ 4096, 8192 };
/// The most notes at once.
const most = 16;

const Set = struct {
    notes: syrinx.Notes = .{},
    /// The side says which notes are allowed.
    led: bool = false,
    silence: bool = false,
    amount: f32 = 1,
    glide: f32 = 0,
    human: f32 = 0,
    alone: f32 = 0,
    up: f32 = 0,
    noise: f32 = 1,
    from: f32 = 0,
    to: f32 = 20000,
    rate: f32 = 48000,
};
quick: *Engine(sizes[0]),
fine: *Engine(sizes[1]),
which: usize = 1,
set: Set = .{},
shift: f32 = 0,
out: f32 = 1,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Concord {
    const quick = try alloc.create(Engine(sizes[0]));
    errdefer alloc.destroy(quick);
    const fine = try alloc.create(Engine(sizes[1]));
    quick.init();
    fine.init();
    return .{ .quick = quick, .fine = fine, .set = .{ .rate = rate } };
}
pub fn deinit(s: *Concord, alloc: std.mem.Allocator) void {
    alloc.destroy(s.quick);
    alloc.destroy(s.fine);
}
pub fn behind(p: Reader(info.params), _: f32) u32 {
    return @intCast(sizes[@min(1, p.pick("WINDOW"))]);
}
pub fn dry(s: *const Concord, _: Pair) Pair {
    return if (s.which == 0) s.quick.late else s.fine.late;
}
pub fn begin(s: *Concord, p: Reader(info.params), c: *const Clock) void {
    const which = @min(1, p.pick("WINDOW"));
    if (which != s.which) {
        s.which = which;
        if (which == 0) s.quick.clear() else s.fine.clear();
    }
    const follow = p.pick("FOLLOW");
    const jack = follow >= syrinx.Follow.names.len;
    s.set = .{
        .notes = .of(@fromBackingInt(@intCast(if (jack) 0 else follow)), p.pick("KEY"), p.pick("SCALE"), c),
        .led = jack and c.sided,
        .silence = p.pick("OTHERS") == 1,
        .amount = p.part("AMOUNT"),
        .glide = p.get("GLIDE MS") * 0.001,
        .human = p.part("HUMAN"),
        .alone = p.part("PARTIALS"),
        .noise = p.part("NOISE"),
        .from = p.get("FROM HZ"),
        .to = p.get("TO HZ"),
        .rate = c.rate,
    };
    s.shift = p.get("SHIFT");
    s.out = p.gain("OUT DB");
}
pub fn tick(s: *Concord, x: Pair, side: Pair, cv: f32) Pair {
    s.set.up = std.math.clamp(s.shift + 12 * cv, -36, 36);
    return (if (s.which == 0) s.quick.tick(x, side, &s.set) else s.fine.tick(x, side, &s.set)) * both(s.out);
}

fn ramp(x: f32, from: f32, to: f32) f32 {
    return std.math.clamp((x - from) / (to - from), 0, 1);
}
/// Half steps, with 69 at 440 Hz.
fn place(hz: f32) f32 {
    return 69 + 12 * @log2(@max(hz, 1) / 440);
}

/// One partial, or a hump in a noise. Frequencies are in bins.
const Peak = struct {
    bin: usize,
    f: f32,
    /// Its loudness, both sides together.
    size: f32,
    /// 1 for a tone, 0 for a noise.
    tone: f32,
    /// The note it belongs to.
    note: ?usize = null,
    /// Which multiple of that note it is.
    of: usize = 0,
    /// How far it is moved and its phase turned, and the key it is held at by itself.
    by: f32 = 0,
    turn: f32 = 0,
    key: ?i32 = null,
};
const Note = struct { pitch: f32, size: f32 };
/// A note that goes on from one spectrum to the next.
const Voice = struct {
    live: bool = false,
    pitch: f32 = 0,
    /// The middle that it swings around.
    around: f32 = 0,
    key: ?i32 = null,
    moved: f32 = 0,
    age: f32 = 0,
    rest: u8 = 0,
    pass: f32 = 1,
};

fn Engine(comptime size: usize) type {
    const bins = size / 2 + 1;
    const room = bins / 3 + 1;
    const Fourier = spectrum.Transform(size);
    const Bins = struct { re: [bins]Pair = @splat(both(0)), im: [bins]Pair = @splat(both(0)) };
    // What is heard in a row of spectra.
    const Ear = struct {
        const Ear = @This();
        now: Bins = .{},
        was: Bins = .{},
        power: [bins]f32 = @splat(0),
        before: [bins]f32 = @splat(0),
        peaks: [room]Peak = undefined,
        count: usize = 0,
        /// The peak that each bin goes with.
        owner: [bins]u16 = @splat(0),
        last: [room]Peak = undefined,
        lasted: usize = 0,
        kept: [bins]u16 = @splat(0),
        notes: [most]Note = undefined,
        heard: usize = 0,

        fn find(e: *Ear) void {
            @memcpy(e.last[0..e.count], e.peaks[0..e.count]);
            e.lasted = e.count;
            e.kept = e.owner;
            e.before = e.power;
            e.count = 0;
            var top: f32 = 0;
            for (&e.power, e.now.re, e.now.im) |*p, re, im| {
                p.* = @reduce(.Add, re * re + im * im);
                top = @max(top, p.*);
            }
            const p = &e.power;
            const least = @max(top * 1e-9, 1e-6);
            var edge: usize = 0;
            var k: usize = 2;
            while (k + 2 < bins) : (k += 1) {
                if (p[k] < least or p[k] <= p[k - 1] or p[k] < p[k + 1] or p[k] <= p[k - 2] or p[k] < p[k + 2]) continue;
                if (e.count > 0) {
                    // Between two peaks the border is where it is quietest.
                    var low = e.peaks[e.count - 1].bin;
                    for (low..k) |i| if (p[i] < p[low]) {
                        low = i;
                    };
                    @memset(e.owner[edge..low], @intCast(e.count - 1));
                    edge = low;
                }
                e.peaks[e.count] = e.measure(k);
                e.count += 1;
                k += 1;
            }
            if (e.count > 0) @memset(e.owner[edge..], @intCast(e.count - 1));
        }
        fn measure(e: *const Ear, k: usize) Peak {
            const p = &e.power;
            // A parabola through the logarithms gives the place roughly, and how far the
            // phase went on since the last spectrum gives it exactly.
            const a = @log(p[k - 1] + 1e-20);
            const b = @log(p[k] + 1e-20);
            const c = @log(p[k + 1] + 1e-20);
            const rough = @as(f32, @floatFromInt(k)) + std.math.clamp(0.5 * (a - c) / @min(-1e-6, a - 2 * b + c), -0.5, 0.5);
            var re: f32 = 0;
            var im: f32 = 0;
            var new: f32 = 0;
            var old: f32 = 0;
            for (k - 1..k + 2) |i| {
                re += @reduce(.Add, e.now.re[i] * e.was.re[i] + e.now.im[i] * e.was.im[i]);
                im += @reduce(.Add, e.now.im[i] * e.was.re[i] - e.now.re[i] * e.was.im[i]);
                new += p[i];
                old += e.before[i];
            }
            const alike = @sqrt(re * re + im * im) / @sqrt(@max(1e-20, new * old));
            const wrap = size / hop;
            const turned = std.math.atan2(im, re) / std.math.tau * wrap;
            const exact = turned + wrap * @round((rough - turned) / wrap);
            const sure = alike > 0.8 and @abs(exact - rough) < 0.6 and old > 0.05 * new;
            // A tone stands out from what is around it, a noise hardly does.
            const out = 10 * @log10(p[k] / @max(1e-20, 0.5 * (@min(p[k -| 3], p[k -| 4]) + @min(p[@min(bins - 1, k + 3)], p[@min(bins - 1, k + 4)]))));
            var peak = Peak{ .bin = k, .f = if (sure) exact else rough, .size = @sqrt(new), .tone = ramp(out, 8, 16) };
            if (old > 0.25 * new) peak.tone *= if (@abs(exact - rough) < 0.6) ramp(alike, 0.75, 0.92) else 0;
            if (e.lasted > 0) {
                const l = &e.last[e.kept[k]];
                if (@abs(l.f - peak.f) < 1.5) {
                    peak.tone = 0.5 * (peak.tone + l.tone);
                    peak.key = l.key;
                    peak.by = l.by;
                    // What is struck anew begins with its own phase.
                    if (p[k] < 6 * e.before[k]) peak.turn = l.turn;
                }
            }
            return peak;
        }
        /// The peak at a frequency, if there is one.
        fn at(e: *Ear, f: f32) ?*Peak {
            if (f >= bins - 3 or e.count == 0) return null;
            const p = &e.peaks[e.owner[@intFromFloat(@round(f))]];
            return if (@abs(p.f - f) < @max(0.6, 0.014 * f)) p else null;
        }
        /// Which notes the partials belong to: again and again the one that explains most
        /// of what is left.
        fn group(e: *Ear, rate: f32) void {
            e.heard = 0;
            const wide = rate / size;
            var loud: f32 = 0;
            for (e.peaks[0..e.count]) |p| loud = @max(loud, p.size * p.tone);
            if (loud < 1e-3) return;
            var first: f32 = 0;
            while (e.heard < most) {
                var best: f32 = 0;
                var root: ?f32 = null;
                for (e.peaks[0..e.count]) |*c| {
                    if (c.note != null or c.tone < 0.4 or c.size < 0.02 * loud) continue;
                    if (c.f * wide < 30) continue;
                    if (c.f * wide > 5000) break;
                    var sum: f32 = 0;
                    var weight: f32 = 1;
                    for (1..13) |h| {
                        if (e.at(c.f * @as(f32, @floatFromInt(h)))) |p| if (p.note == null) {
                            sum += weight * @sqrt(p.size * p.tone);
                        };
                        weight *= 0.85;
                    }
                    if (sum > best) {
                        best = sum;
                        root = c.f;
                    }
                }
                const f = root orelse break;
                if (e.heard == 0) first = best else if (best < 0.06 * first) break;
                e.take(f, wide);
            }
        }
        fn take(e: *Ear, f: f32, wide: f32) void {
            const sizeAt = struct {
                fn of(x: *Ear, g: f32) f32 {
                    return if (x.at(g)) |p| p.size else 0;
                }
            }.of;
            const own = sizeAt(e, f);
            var sum: f32 = 0;
            var weights: f32 = 0;
            var below = own;
            for (1..41) |h| {
                const n: f32 = @floatFromInt(h);
                const p = e.at(f * n) orelse continue;
                if (p.note != null or p.tone < 0.2) continue;
                // A partial that stands out from those below and above it is most likely the
                // beginning of another note, such as that of a chord over its bass.
                const next = @min(sizeAt(e, f * (n + 1)), sizeAt(e, f * (n + 2)));
                if (h > 1 and p.size > 1.15 * @max(own * @as(f32, if (h == 2) 1 else 0.6), below, next)) continue;
                below = p.size;
                p.note = e.heard;
                p.of = h;
                if (h <= 5) {
                    const w = p.size * p.tone;
                    sum += w * place(p.f / n * wide);
                    weights += w;
                }
            }
            e.notes[e.heard] = .{ .pitch = sum / @max(1e-9, weights), .size = own };
            e.heard += 1;
        }
    };
    return struct {
        const Self = @This();
        fourier: Fourier,
        past: [2][size]Pair,
        out: [size]Pair,
        late: Pair,
        at: usize,
        re: [size]f32,
        im: [size]f32,
        ear: Ear,
        /// The one for the side.
        other: Ear,
        made: Bins,
        voices: [most]Voice,
        /// The pitch classes that the side plays, and those that it seemed to play last.
        bits: u12,
        maybe: u12,

        fn init(s: *Self) void {
            s.fourier.init();
            s.clear();
        }
        fn clear(s: *Self) void {
            s.past = @splat(@splat(both(0)));
            s.out = @splat(both(0));
            s.late = both(0);
            s.at = 0;
            s.ear = .{};
            s.other = .{};
            s.voices = @splat(.{});
            s.bits = 0;
            s.maybe = 0;
        }
        fn tick(s: *Self, x: Pair, side: Pair, set: *const Set) Pair {
            s.late = s.past[0][s.at];
            const y = s.out[s.at];
            s.out[s.at] = both(0);
            s.past[0][s.at] = x;
            s.past[1][s.at] = side;
            s.at = (s.at + 1) % size;
            if (s.at % hop == 0) {
                var notes = set.notes;
                if (set.led) {
                    s.listen(set.rate);
                    notes.bits = s.bits;
                }
                s.apart(0, &s.ear);
                s.ear.find();
                s.ear.group(set.rate);
                s.move(set, notes);
                s.together();
            }
            return y;
        }
        fn listen(s: *Self, rate: f32) void {
            s.apart(1, &s.other);
            s.other.find();
            s.other.group(rate);
            var loud: f32 = 0;
            for (s.other.notes[0..s.other.heard]) |n| loud = @max(loud, n.size);
            var bits: u12 = 0;
            // Nothing below some -60 dB counts, and nothing far below the loudest.
            if (loud > 0.001 * @as(f32, size / 4)) for (s.other.notes[0..s.other.heard]) |n| {
                if (n.size > 0.12 * loud) bits |= @as(u12, 1) << @intCast(@mod(@as(i32, @intFromFloat(@round(n.pitch))), 12));
            };
            // What is there twice is meant. When it falls silent, the last notes hold.
            const sure = bits & s.maybe;
            if (sure != 0) s.bits = sure;
            s.maybe = bits;
        }
        /// Which voice each note goes on with, and where that one is now.
        fn sing(s: *Self, set: *const Set, notes: syrinx.Notes, which: *[most]usize) void {
            const time = hop / set.rate;
            var used: [most]bool = @splat(false);
            for (s.ear.notes[0..s.ear.heard], which[0..s.ear.heard]) |n, *w| {
                var near: f32 = 0.8;
                var got: ?usize = null;
                for (&s.voices, 0..) |*v, i| if (v.live and !used[i] and @abs(v.pitch - n.pitch) < near) {
                    near = @abs(v.pitch - n.pitch);
                    got = i;
                };
                const new = got == null;
                if (new) for (&s.voices, 0..) |*v, i| if (!used[i] and (got == null or (!v.live and s.voices[got.?].live))) {
                    got = i;
                };
                const v = &s.voices[got.?];
                used[got.?] = true;
                w.* = got.?;
                if (new) v.* = .{ .live = true, .around = n.pitch };
                v.pitch = n.pitch;
                v.rest = 0;
                v.around += (n.pitch - v.around) * (1 - @exp(-time / 0.12));
                v.age += time;
                const middle = v.around + set.up;
                const key = notes.nearest(middle, v.key);
                const goal = notes.pitch(key);
                v.key = key;
                const free = set.human * ramp(v.age, 0.08, 0.2);
                const wish = (goal - set.up - n.pitch + (n.pitch - v.around) * free) * set.amount;
                // Only a note that is held glides. A new one is there at once.
                v.moved = if (new or set.glide < 0.001) wish else v.moved + (wish - v.moved) * (1 - @exp(-time / set.glide));
                v.pass = 1;
                if (set.silence and @abs(goal - middle) > 0.6) {
                    v.pass = 1 - set.amount;
                    v.moved = 0;
                }
            }
            for (&s.voices, used) |*v, u| if (!u) {
                v.rest +|= 1;
                if (v.rest > 3) v.live = false;
            };
        }
        fn move(s: *Self, set: *const Set, notes: syrinx.Notes) void {
            const e = &s.ear;
            s.made = .{};
            // Before the side has played anything there is nothing to go by.
            if (e.count == 0 or notes.bits == 0) {
                s.made = e.now;
                return;
            }
            const wide = set.rate / size;
            var which: [most]usize = undefined;
            s.sing(set, notes, &which);
            var from: usize = 0;
            for (e.peaks[0..e.count], 0..) |*p, i| {
                var to = from;
                while (to < bins and e.owner[to] == i) to += 1;
                defer from = to;
                const hz = p.f * wide;
                var up: f32 = 0;
                var gain: f32 = 1;
                const voice: ?*const Voice = if (p.note) |n| &s.voices[which[n]] else null;
                const low = if (p.note) |n| 440 * @exp2((e.notes[n].pitch - 69) / 12) else hz;
                if (voice == null and p.tone < 0.5) {
                    gain = set.noise + (1 - set.noise) * p.tone;
                    p.key = null;
                } else if (low >= set.from and low <= set.to) {
                    const here = place(hz) + set.up;
                    const key = notes.nearest(here, p.key);
                    p.key = key;
                    var own = (notes.pitch(key) - here) * set.amount;
                    var pass: f32 = 1;
                    if (set.silence and @abs(own) > 0.6 * set.amount) {
                        own = 0;
                        pass = 1 - set.amount;
                    }
                    if (voice) |v| {
                        own = v.moved + (own - v.moved) * set.alone;
                        pass = v.pass + (pass - v.pass) * set.alone;
                    }
                    up = set.up + own;
                    gain = pass;
                }
                const by = if (up == 0) 0 else p.f * (@exp2(up / 12) - 1);
                // The phase goes on by what the moved tone is faster than the one that came in.
                p.turn += 0.5 * (by + p.by) * @as(f32, hop) / size;
                p.turn -= @floor(p.turn);
                p.by = by;
                // Nothing that never moved is turned.
                s.carry(from, to, by, p.turn, gain);
            }
            s.made.im[0] = both(0);
            s.made.im[bins - 1] = both(0);
        }
        const taps = 8;
        /// Moves a piece of the spectrum by so many bins and turns it. Between two bins it
        /// is the sum of its neighbours, as the sound in the window has it.
        fn carry(s: *Self, from: usize, to: usize, by: f32, turn: f32, gain: f32) void {
            const whole = @round(by);
            const rest = by - whole;
            const far: isize = @intFromFloat(whole);
            const sign: f32 = if (@mod(far, 2) == 0) gain else -gain;
            const c = both(@cos(std.math.tau * turn) * sign);
            const n = both(@sin(std.math.tau * turn) * sign);
            var kernel: [2 * taps + 1]f32 = undefined;
            const plain = @abs(rest) < 1e-4;
            if (!plain) for (&kernel, 0..) |*w, i| {
                const m = @as(f32, @floatFromInt(i)) - taps;
                const v = m + rest;
                const fade = @cos(0.5 * std.math.pi * v / (taps + 1));
                w.* = @sin(std.math.pi * v) / (std.math.pi * v) * fade * fade * @as(f32, if (i % 2 == 0) 1 else -1);
            };
            const e = &s.ear.now;
            for (from..to) |k| {
                const goal = @as(isize, @intCast(k)) + far;
                if (goal < 0 or goal >= bins) continue;
                var re = e.re[k];
                var im = e.im[k];
                if (!plain) {
                    re = both(0);
                    im = both(0);
                    for (kernel, 0..) |w, i| {
                        const j = @as(isize, @intCast(k + i)) - taps;
                        if (j < 0 or j >= bins) continue;
                        re += e.re[@intCast(j)] * both(w);
                        im += e.im[@intCast(j)] * both(w);
                    }
                }
                s.made.re[@intCast(goal)] += re * c - im * n;
                s.made.im[@intCast(goal)] += re * n + im * c;
            }
        }
        fn apart(s: *Self, side: usize, e: *Ear) void {
            e.was = e.now;
            for (&s.re, &s.im, 0..) |*re, *im, i| {
                const x = s.past[side][(s.at + i) % size] * both(s.fourier.window[i]);
                re.* = x[0];
                im.* = x[1];
            }
            s.fourier.run(&s.re, &s.im);
            for (0..bins) |k| {
                const m = (size - k) % size;
                e.now.re[k] = .{ (s.re[k] + s.re[m]) * 0.5, (s.im[k] + s.im[m]) * 0.5 };
                e.now.im[k] = .{ (s.im[k] - s.im[m]) * 0.5, (s.re[m] - s.re[k]) * 0.5 };
            }
        }
        fn together(s: *Self) void {
            const b = &s.made;
            // Conjugated, so that the transform that goes forward also goes back.
            for (0..bins) |k| {
                s.re[k] = b.re[k][0] - b.im[k][1];
                s.im[k] = -(b.im[k][0] + b.re[k][1]);
            }
            for (bins..size) |k| {
                const m = size - k;
                s.re[k] = b.re[m][0] + b.im[m][1];
                s.im[k] = -(b.re[m][1] - b.im[m][0]);
            }
            s.fourier.run(&s.re, &s.im);
            // The squares of the windows that lie over each other add up to half their number.
            const scale = 1.0 / @as(f32, size * (size / hop / 2));
            for (s.re, s.im, s.fourier.window, 0..) |re, im, w, i| {
                s.out[(s.at + i) % size] += Pair{ re, -im } * both(w * scale);
            }
        }
    };
}
