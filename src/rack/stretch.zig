//! Stretches a whole mix in time and leaves its pitch alone. The sound is taken apart
//! into frequencies again and again, always from where the song is by then, and every
//! frequency goes on from the phase that it had come to. All that belongs to one peak of
//! the spectrum is turned together, and so are both sides, so a chord stays a chord and a
//! wide sound stays where it is. Around something that begins to sound the source goes at
//! its own speed, and what begins there keeps the phases it was recorded with. So a drum
//! hits like it did. A part of a separated sound is turned as that sound is, so that all
//! of them together are still the same.
//!
//! The audio thread owns all of this, except `prepare`.
const std = @import("std");
const spectrum = @import("fx").spectrum;
const sig = @import("signal.zig");
const Head = @import("tape.zig").Head;
const Pair = sig.Pair;
const both = sig.both;
const Stretch = @This();

/// The window lasts about a twelfth of a second, whatever the rate is. That tells the
/// notes of a chord from each other.
const Short = Window(4096);
const Long = Window(8192);
short: Short,
long: Long,
/// Which of them it is, from its beginning on.
fine: bool,
desk: *Desk,

/// Room to work in. All that one track plays shares it.
const Desk = struct { short: Short.Desk, long: Long.Desk };
/// So many of them, with room to work in. It is only touched once one of them plays.
pub fn Pool(comptime count: usize) type {
    return struct {
        alloc: std.mem.Allocator,
        all: [count]Stretch,
        desk: Desk,
        /// Main thread.
        pub fn create(alloc: std.mem.Allocator) !*@This() {
            prepare();
            const p = try alloc.create(@This());
            p.alloc = alloc;
            for (&p.all) |*s| s.desk = &p.desk;
            return p;
        }
        pub fn destroy(p: *@This()) void {
            p.alloc.destroy(p);
        }
    };
}

/// Main thread, before the first one plays.
pub fn prepare() void {
    if (ready) return;
    Short.transform.init();
    Long.transform.init();
    ready = true;
}
var ready = false;

/// It goes on from exactly what the head would have read at its own speed.
pub fn begin(s: *Stretch, h: *const Head, rate: f32) void {
    s.fine = rate > 64000;
    if (s.fine) s.long.begin(&s.desk.long, h) else s.short.begin(&s.desk.short, h);
}
/// The next frame, `age` frames after the first one. A head that is on its way out only
/// hears what has already been worked out, because it may come back to where it was.
pub fn next(s: *Stretch, h: *const Head, age: usize, leaving: bool) Pair {
    return if (s.fine) s.long.next(&s.desk.long, h, age, leaving) else s.short.next(&s.desk.short, h, age, leaving);
}

fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
/// Something begins where the treble gets this much louder than it has just been.
const jump = 4;
/// Frames that are looked at together for that.
const grain = 32;
/// The second difference, which leaves little of the bass.
fn sharp(x: []const Pair, i: usize) f32 {
    const d = x[i] - both(2) * x[i - 1] + x[i - 2];
    return @reduce(.Add, d * d);
}

fn Window(comptime size: usize) type {
    return struct {
        const Self = @This();
        const hop = size / 4;
        const half = size / 2;
        const Bins = struct {
            re: [size]f32,
            im: [size]f32,
            fn take(b: *Bins, x: *const [size]Pair) void {
                for (&b.re, &b.im, x, &transform.window) |*re, *im, y, v| {
                    re.* = y[0] * v * v;
                    im.* = y[1] * v * v;
                }
                transform.run(&b.re, &b.im);
            }
        };
        const Desk = struct {
            /// The sound from a hop before the window on.
            x: [size + hop]Pair,
            now: Bins,
            before: Bins,
            part: Bins,

            fn fill(d: *Self.Desk, h: *const Head, place: f64) void {
                var lead = h.*;
                if (h.part) {
                    lead.frames = h.lead;
                    lead.base += h.ahead;
                }
                for (&d.x, 0..) |*y, i| y.* = lead.read(place + (fl(i) - hop) * h.speed);
            }
            /// The frame where something begins that is heard well in this window.
            fn start(d: *const Self.Desk) ?usize {
                const count = (size + hop) / grain;
                const past = 8;
                var loud: [count]f32 = undefined;
                var top: f32 = 1e-9;
                for (&loud, 0..) |*e, k| {
                    e.* = 0;
                    for (@max(2, k * grain)..(k + 1) * grain) |i| e.* += sharp(&d.x, i);
                    top = @max(top, e.*);
                }
                var best: ?usize = null;
                var most: f32 = 0;
                for (hop / grain..count) |k| {
                    var before: f32 = 0;
                    for (loud[k - past .. k]) |e| before += e / past;
                    const w = transform.window[k * grain - hop];
                    const more = (loud[k] - jump * before) * w * w * w * w;
                    if (more > most and loud[k] > 0.05 * top) {
                        most = more;
                        best = k;
                    }
                }
                const k = best orelse return null;
                // The sharpest frame of them, which the difference shows one later.
                var place: usize = 0;
                most = -1;
                for (k * grain..(k + 1) * grain) |i| {
                    const e = sharp(&d.x, i);
                    if (e > most) {
                        most = e;
                        place = i - 1;
                    }
                }
                return place;
            }
        };
        fn whole(h: *const Head, place: f64) f64 {
            return if (h.speed == 1) @round(place) else place;
        }
        var transform: spectrum.Transform(size) = undefined;

        /// What comes out from the last window on, if nothing more is added.
        out: [size]Pair,
        /// The spectrum that went into it. The left side is the real part of the sound
        /// and the right one the imaginary part.
        was: Bins,
        /// When that was.
        at: usize,
        /// Where something has begun last.
        mark: f64,

        fn begin(b: *Self, d: *Self.Desk, h: *const Head) void {
            b.at = 0;
            b.mark = -std.math.inf(f64);
            const place = whole(h, h.nominal);
            d.fill(h, place);
            d.now.take(d.x[hop..]);
            b.was = d.now;
            // As long as nothing is turned, the windows only fade the sound out: this one,
            // and the three that would have come before it.
            const w = &transform.window;
            for (&b.out, 0..) |*y, i| {
                var share: f32 = 0;
                var k = i;
                while (k < size) : (k += hop) share += w[k] * w[k] * w[k] * w[k];
                y.* = (if (h.part) h.read(place + fl(i) * h.speed) else d.x[hop + i]) * both(share / 1.5);
            }
        }
        fn next(b: *Self, d: *Self.Desk, h: *const Head, age: usize, leaving: bool) Pair {
            if (age - b.at >= hop and !leaving) {
                b.at = age;
                // Its middle belongs where the song is by then. Around something that
                // begins to sound, that belongs where the song has it.
                const place = whole(h, h.soon(half) - half * h.speed);
                d.fill(h, place);
                const start = d.start();
                if (start) |i| {
                    const at = place + (fl(i) - hop) * h.speed;
                    // All windows that hear it have to agree on where it is.
                    if (@abs(at - b.mark) > 2 * grain * h.speed) b.mark = at;
                    const there = whole(h, b.mark + h.since(b.mark) * h.speed);
                    if (there != place) d.fill(h, there);
                    b.add(d, h, there, true);
                } else b.add(d, h, place, false);
            }
            return if (age - b.at < size) b.out[age - b.at] else both(0);
        }
        /// Another window, read from there on.
        fn add(b: *Self, d: *Self.Desk, h: *const Head, place: f64, attack: bool) void {
            const w = &transform.window;
            const now = &d.now;
            now.take(d.x[hop..]);
            // And what the source had a hop before.
            d.before.take(d.x[0..size]);
            const out = if (h.part) &d.part else now;
            if (h.part) {
                for (&out.re, &out.im, w, 0..) |*re, *im, v, i| {
                    const y = h.read(place + fl(i) * h.speed);
                    re.* = y[0] * v * v;
                    im.* = y[1] * v * v;
                }
                transform.run(&out.re, &out.im);
            }
            b.turn(now, &d.before, if (h.part) out else null, attack);
            b.was = now.*;
            // Conjugated, so that the transform that goes forward also goes back.
            for (&out.im) |*v| v.* = -v.*;
            transform.run(&out.re, &out.im);
            std.mem.copyForwards(Pair, b.out[0 .. size - hop], b.out[hop..]);
            @memset(b.out[size - hop ..], both(0));
            // Four windows lie over each other, and their squares add up to one and a half.
            for (&b.out, out.re, out.im, w) |*y, re, im, v| y.* += Pair{ re, -im } * both(v * v / (1.5 * @as(f32, size)));
        }
        /// Turns every peak, and all around it, to where it would have come by now.
        fn turn(b: *const Self, now: *Bins, before: *const Bins, part: ?*Bins, attack: bool) void {
            var power: [half + 1]f32 = undefined;
            for (&power, 0..) |*p, k| p.* = strength(now, k);
            var from: usize = 1;
            var peak: usize = 1;
            var low: usize = 1;
            var k: usize = 2;
            // A region ends at the lowest bin between two peaks.
            while (k <= half) : (k += 1) {
                if (k < half) {
                    if (power[k] < power[low]) low = k;
                    if (!(power[k] > power[k - 1] and power[k] >= power[k + 1])) continue;
                    if (low <= peak) {
                        if (power[k] > power[peak]) peak = k;
                        low = k;
                        continue;
                    }
                }
                const to = if (k == half) k else low;
                if (b.region(now, before, from, to, peak, attack)) |z| {
                    spin(now, from, to, z);
                    if (part) |p| spin(p, from, to, z);
                }
                from = to;
                peak = k;
                low = k;
            }
        }
        fn region(b: *const Self, now: *const Bins, before: *const Bins, from: usize, to: usize, peak: usize, attack: bool) ?[2]f32 {
            if (attack) {
                // What begins here has no past to go on from.
                var new: f32 = 0;
                var old: f32 = 0;
                for (from..to) |k| {
                    new += strength(now, k);
                    old += strength(before, k);
                }
                if (new > 2 * old) return null;
            }
            var c: f32 = 0;
            var s: f32 = 0;
            for (@max(1, peak - 1)..@min(half, peak + 2)) |k| {
                const m = size - k;
                c += b.was.re[k] * before.re[k] + b.was.im[k] * before.im[k] + b.was.re[m] * before.re[m] + b.was.im[m] * before.im[m];
                s += b.was.im[k] * before.re[k] - b.was.re[k] * before.im[k] - b.was.im[m] * before.re[m] + b.was.re[m] * before.im[m];
            }
            const long = @sqrt(c * c + s * s);
            return if (long > 1e-12) .{ c / long, s / long } else null;
        }
        /// Turns some bins by an angle, and their mirror images the other way.
        fn spin(now: *Bins, from: usize, to: usize, z: [2]f32) void {
            const c, const s = z;
            for (from..to) |k| {
                const m = size - k;
                const re = now.re[k];
                const im = now.im[k];
                now.re[k] = re * c - im * s;
                now.im[k] = re * s + im * c;
                const other = now.re[m];
                const way = now.im[m];
                now.re[m] = other * c + way * s;
                now.im[m] = way * c - other * s;
            }
        }
        fn strength(x: *const Bins, k: usize) f32 {
            const m = (size - k) % size;
            return x.re[k] * x.re[k] + x.im[k] * x.im[k] + x.re[m] * x.re[m] + x.im[m] * x.im[m];
        }
    };
}
