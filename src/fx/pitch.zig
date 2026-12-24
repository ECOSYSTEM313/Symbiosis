//! Effects that give a sound a pitch or a voice: resonators, body and vocoder.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;

fn hertz(note: f32) f32 {
    return 440 * @exp2((note - 69) / 12);
}

/// Five tuned strings that the input sets ringing.
pub const Resonators = struct {
    lines: [count]d.Line,
    damped: [count]Pair = @splat(both(0)),
    time: [count]f32 = @splat(-1),
    goal: [count]f32 = @splat(100),
    known: f32 = std.math.nan(f32),
    notes: [count]f32 = @splat(48),
    levels: [count]f32 = @splat(1),
    decay: f32 = 1,
    color: f32 = 1,
    odd: bool = false,
    back: [count]f32 = @splat(0),
    drive: [count]f32 = @splat(0),
    width: f32 = 1,
    rate: f32 = 48000,
    glide: f32 = 1,
    const count = 5;
    pub const info = Info{ .name = "Wind Harp", .what = "Tuned strings", .words = "resonators resonator", .cv = "Pitch", .whole = true, .mix = 60, .params = &.{
        d.range("NOTE", 12, 96, 48),                 d.range("FINE", -100, 100, 0),   d.curved("DECAY MS", 20, 20000, 1500), d.knob("COLOR", 60),
        d.choice("TUBE", &.{ "Open", "Closed" }, 0), d.knob("WIDTH", 70),             d.range("PITCH 2", -24, 24, 7),        d.range("PITCH 3", -24, 24, 12),
        d.range("PITCH 4", -24, 24, 16),             d.range("PITCH 5", -24, 24, 19), d.knob("LEVEL 1", 100),                d.knob("LEVEL 2", 70),
        d.knob("LEVEL 3", 60),                       d.knob("LEVEL 4", 50),           d.knob("LEVEL 5", 40),
    } };
    pub fn init(alloc: std.mem.Allocator, rate: f32) !Resonators {
        var lines: [count]d.Line = undefined;
        var made: usize = 0;
        errdefer for (lines[0..made]) |*l| l.deinit(alloc);
        for (&lines) |*l| {
            l.* = try .init(alloc, rate / 16);
            made += 1;
        }
        return .{ .lines = lines };
    }
    pub fn deinit(s: *Resonators, alloc: std.mem.Allocator) void {
        for (&s.lines) |*l| l.deinit(alloc);
    }
    pub fn begin(s: *Resonators, p: Reader(info.params), c: *const Clock) void {
        s.rate = c.rate;
        const note = p.get("NOTE") + p.get("FINE") / 100;
        s.notes = .{ note, note + p.get("PITCH 2"), note + p.get("PITCH 3"), note + p.get("PITCH 4"), note + p.get("PITCH 5") };
        s.levels = .{ p.part("LEVEL 1"), p.part("LEVEL 2"), p.part("LEVEL 3"), p.part("LEVEL 4"), p.part("LEVEL 5") };
        s.decay = p.get("DECAY MS") / 1000;
        s.color = d.corner(200 * std.math.pow(f32, 90, p.part("COLOR")), c.rate);
        s.odd = p.on("TUBE");
        s.width = p.part("WIDTH");
        s.glide = d.reach(5, c.rate);
        s.known = std.math.nan(f32);
    }
    fn tune(s: *Resonators, octaves: f32) void {
        s.known = octaves;
        for (0..count) |i| {
            // A closed tube turns the wave over, so it takes two trips.
            const hz = std.math.clamp(hertz(s.notes[i]) * @exp2(octaves), 17, s.rate / 6) * @as(f32, if (s.odd) 2 else 1);
            const period = s.rate / hz;
            const w = std.math.tau * hz * @as(f32, if (s.odd) 0.5 else 1) / s.rate;
            // The filter in the loop delays too.
            const a = 1 - s.color;
            const lag = std.math.atan2(a * @sin(w), 1 - a * @cos(w)) / w;
            s.goal[i] = @max(1, period - lag - 1);
            if (s.time[i] < 0) s.time[i] = s.goal[i];
            const g = @exp(-6.9078 * period / (s.decay * s.rate));
            s.back[i] = if (s.odd) -g else g;
            s.drive[i] = std.math.pow(f32, 1 - g * g, 0.4);
        }
    }
    pub fn tick(s: *Resonators, x: Pair, _: Pair, cv: f32) Pair {
        if (cv != s.known) s.tune(cv);
        var out = both(0);
        const pans = [count]f32{ 0, -0.7, 0.7, -1, 1 };
        for (0..count) |i| {
            s.time[i] += (s.goal[i] - s.time[i]) * s.glide;
            const y = s.lines[i].smooth(s.time[i]);
            s.damped[i] += (y - s.damped[i]) * both(s.color);
            s.lines[i].push(x * both(s.drive[i]) + s.damped[i] * both(s.back[i]));
            const pan = pans[i] * s.width;
            out += s.damped[i] * both(s.levels[i]) * Pair{ @min(1, 1 - pan), @min(1, 1 + pan) };
        }
        return out;
    }
};

/// The input strikes an object: a set of tones that ring at their own pitch.
pub const Body = struct {
    one: [2]Modes = @splat(@splat(0)),
    two: [2]Modes = @splat(@splat(0)),
    turn: [2][total]f32 = @splat(@splat(0)),
    fall: [2][total]f32 = @splat(@splat(0)),
    push: [2][total]f32 = @splat(@splat(0)),
    known: f32 = std.math.nan(f32),
    kind: usize = 0,
    hz: f32 = 220,
    seconds: f32 = 1,
    dull: f32 = 0,
    bright: f32 = 0,
    stretch: f32 = 0,
    hit: f32 = 0.3,
    spread: f32 = 0,
    rate: f32 = 48000,
    count: u32 = 0,
    const total = 32;
    const Modes = @Vector(total, f32);
    pub const info = Info{ .name = "Sarcophagus", .what = "Resonant body", .words = "corpus resonator plate pipe marimba", .cv = "Pitch", .whole = true, .mix = 60, .params = &.{
        d.choice("TYPE", &.{ "String", "Beam", "Marimba", "Membrane", "Plate", "Pipe" }, 1), d.range("NOTE", 12, 96, 48), d.range("FINE", -100, 100, 0),
        d.curved("DECAY MS", 20, 20000, 900),                                                d.knob("DAMP", 40),          d.range("BRIGHT", -100, 100, 0),
        d.range("INHARM", -100, 100, 0),                                                     d.range("HIT", 2, 98, 30),   d.knob("SPREAD", 25),
    } };
    pub fn begin(s: *Body, p: Reader(info.params), c: *const Clock) void {
        s.kind = p.pick("TYPE");
        s.hz = hertz(p.get("NOTE") + p.get("FINE") / 100);
        s.seconds = p.get("DECAY MS") / 1000;
        s.dull = p.part("DAMP");
        s.bright = p.part("BRIGHT");
        s.stretch = p.part("INHARM");
        s.hit = p.part("HIT");
        s.spread = p.part("SPREAD");
        s.rate = c.rate;
        s.known = std.math.nan(f32);
        s.count = 0;
    }
    /// The zeros of the Bessel functions, over the first of them.
    const skin = [_]f32{ 1, 1.593, 2.136, 2.295, 2.653, 2.917, 3.155, 3.5, 3.598, 3.647, 4.059, 4.131, 4.23, 4.601, 4.61, 4.832, 4.903, 5.084, 5.131, 5.412, 5.54, 5.553, 5.651, 5.977, 6.019, 6.153, 6.163, 6.209, 6.528, 6.746, 6.848, 7.07 };
    const plate = blk: {
        @setEvalBranchQuota(10000);
        var a: [49]f32 = undefined;
        for (0..7) |i| for (0..7) |k| {
            const x: f32 = @floatFromInt(i + 1);
            const y: f32 = @floatFromInt(k + 1);
            // A little longer than wide, or the tones would come in pairs.
            a[i * 7 + k] = (x * x + 1.27 * y * y) / 2.27;
        };
        for (0..a.len) |i| for (i + 1..a.len) |k| if (a[k] < a[i]) {
            const t = a[i];
            a[i] = a[k];
            a[k] = t;
        };
        break :blk a[0..total].*;
    };
    fn ratio(kind: usize, i: usize) f32 {
        const n: f32 = @floatFromInt(i + 1);
        return switch (kind) {
            0 => n,
            1 => (n + 0.5) * (n + 0.5) / 2.25,
            // Tuned so that the second tone is two octaves up.
            2 => switch (i) {
                0 => 1,
                1 => 4,
                2 => 9.8,
                else => (n + 0.5) * (n + 0.5) / 2.25 * 1.75,
            },
            3 => skin[i],
            4 => plate[i],
            else => 2 * n - 1,
        };
    }
    fn tune(s: *Body, octaves: f32) void {
        s.known = octaves;
        for (0..total) |i| {
            const n: f32 = @floatFromInt(i + 1);
            const r = std.math.pow(f32, ratio(s.kind, i), 1 + s.stretch * 0.4);
            for (0..2) |ch| {
                const side: f32 = if (ch == 0) -1 else 1;
                // Each tone drifts apart by an amount of its own.
                const hz = s.hz * @exp2(octaves) * r * @exp2(side * s.spread * 0.012 * @sin(n * 2.4));
                if (hz > s.rate * 0.45 or hz < 10) {
                    s.push[ch][i] = 0;
                    s.fall[ch][i] = 0;
                    s.turn[ch][i] = 0;
                    continue;
                }
                const time = s.seconds / std.math.pow(f32, r, s.dull * 1.6);
                const fall = @exp(-6.9078 / (@max(0.004, time) * s.rate));
                const w = std.math.tau * hz / s.rate;
                s.turn[ch][i] = 2 * fall * @cos(w);
                s.fall[ch][i] = -fall * fall;
                const place = @sin(std.math.pi * n * s.hit);
                const tilt = std.math.pow(f32, r, s.bright * 0.8 - 0.4);
                s.push[ch][i] = place * tilt * @sin(w) * @sqrt(1 - fall) * 2.5;
            }
        }
    }
    pub fn tick(s: *Body, x: Pair, _: Pair, cv: f32) Pair {
        if (s.count % 16 == 0 and cv != s.known) s.tune(cv);
        s.count +%= 1;
        var out: Pair = undefined;
        inline for (0..2) |ch| {
            const push: Modes = s.push[ch];
            const turn: Modes = s.turn[ch];
            const fall: Modes = s.fall[ch];
            const y = push * @as(Modes, @splat(x[ch])) + turn * s.one[ch] + fall * s.two[ch];
            s.two[ch] = s.one[ch];
            s.one[ch] = y;
            out[ch] = @reduce(.Add, y);
        }
        // Sums of many tones can get far too loud.
        return d.tanh(out * both(0.5)) * both(2);
    }
};

pub const Vocoder = struct {
    listen: [most][2]d.Svf = @splat(@splat(.{})),
    speak: [most][2]d.Svf = @splat(@splat(.{})),
    listen_setups: [most]d.Svf.Setup = @splat(.{}),
    speak_setups: [most]d.Svf.Setup = @splat(.{}),
    levels: [most]f32 = @splat(0),
    bands: usize = 0,
    carrier: usize = 0,
    sided: bool = false,
    attack: f32 = 1,
    release: f32 = 1,
    depth: f32 = 1,
    hiss: f32 = 0,
    lift: f32 = 1,
    noise: d.Noise = .{},
    top: d.Svf = .{},
    top_setup: d.Svf.Setup = .{},
    hz: f32 = 110,
    rate: f32 = 48000,
    phase: [3]f32 = .{ 0, 0.3, 0.7 },
    const most = 40;
    pub const info = Info{ .name = "Ventriloquist", .what = "Vocoder", .words = "robot voice talk", .side = "Voice", .cv = "Pitch", .whole = true, .mix = 100, .params = &.{
        d.choice("CARRIER", &.{ "Input", "Noise", "Saws" }, 0), d.range("BANDS", 4, most, 20),    d.curved("LOW HZ", 40, 1000, 90),
        d.curved("HIGH HZ", 1000, 16000, 9000),                 d.range("FORMANT", -24, 24, 0),   d.range("BANDWIDTH", 20, 300, 100),
        d.fine("ATTACK", 1, 1000, 40),                          d.curved("RELEASE", 1, 2000, 60), d.knob("DEPTH", 100),
        d.knob("HISS", 25),                                     d.range("NOTE", 12, 84, 45),      d.tenths("OUT DB", -240, 240, 0),
    } };
    pub fn begin(s: *Vocoder, p: Reader(info.params), c: *const Clock) void {
        s.rate = c.rate;
        s.sided = c.sided;
        s.carrier = p.pick("CARRIER");
        const bands = std.math.clamp(p.pick("BANDS"), 4, most);
        for (s.bands..@max(s.bands, bands)) |i| {
            s.listen[i] = @splat(.{});
            s.speak[i] = @splat(.{});
            s.levels[i] = 0;
        }
        s.bands = bands;
        const low = p.get("LOW HZ");
        const step = std.math.pow(f32, p.get("HIGH HZ") / low, 1 / @as(f32, @floatFromInt(bands - 1)));
        const q = 1 / ((@sqrt(step) - 1 / @sqrt(step)) * p.part("BANDWIDTH") * 1.55);
        const shift = @exp2(p.get("FORMANT") / 12);
        for (0..bands) |i| {
            const hz = low * std.math.pow(f32, step, @floatFromInt(i));
            s.listen_setups[i] = .init(.band, hz, q, 0, c.rate);
            s.speak_setups[i] = .init(.band, hz * shift, q, 0, c.rate);
        }
        s.attack = d.reach(p.get("ATTACK"), c.rate);
        s.release = d.reach(p.get("RELEASE"), c.rate);
        s.depth = p.part("DEPTH");
        s.hiss = p.part("HISS");
        // A narrow band holds less of the carrier.
        s.lift = p.gain("OUT DB") * 2.2 * @sqrt(@as(f32, @floatFromInt(bands)));
        s.top_setup = .init(.high, 5000, 0.7, 0, c.rate);
        s.hz = hertz(p.get("NOTE"));
    }
    pub fn tick(s: *Vocoder, x: Pair, side: Pair, cv: f32) Pair {
        const voice = if (s.sided) side else x;
        var carrier: Pair = switch (s.carrier) {
            0 => if (s.sided) x else s.noise.pair() * both(0.4),
            1 => s.noise.pair() * both(0.4),
            else => blk: {
                var v: [3]f32 = undefined;
                const hz = @min(s.rate * 0.2, s.hz * @exp2(cv));
                for (&v, &s.phase, [_]f32{ 1, 1.006, 0.994 }) |*y, *phase, r| {
                    const step = hz * r / s.rate;
                    phase.* += step;
                    phase.* -= @floor(phase.*);
                    // The jump of the saw is rounded over two frames.
                    var out = 2 * phase.* - 1;
                    if (phase.* < step) {
                        const t = phase.* / step - 1;
                        out += t * t;
                    } else if (phase.* > 1 - step) {
                        const t = (phase.* - 1) / step + 1;
                        out -= t * t;
                    }
                    y.* = out * 0.35;
                }
                break :blk .{ v[0] + v[1], v[0] + v[2] };
            },
        };
        const mono = both((voice[0] + voice[1]) * 0.5);
        // Consonants have no pitch, so they come through as noise.
        if (s.hiss > 0) carrier += s.noise.pair() * @abs(s.top.tick(&s.top_setup, mono)) * both(s.hiss * 4);
        var out = both(0);
        for (0..s.bands) |i| {
            const m = s.listen[i][1].tick(&s.listen_setups[i], s.listen[i][0].tick(&s.listen_setups[i], mono))[0];
            const level = @abs(m);
            s.levels[i] += (level - s.levels[i]) * if (level > s.levels[i]) s.attack else s.release;
            const y = s.speak[i][1].tick(&s.speak_setups[i], s.speak[i][0].tick(&s.speak_setups[i], carrier));
            out += y * both(s.levels[i] * s.depth + (1 - s.depth) * 0.12);
        }
        return out * both(s.lift);
    }
};
