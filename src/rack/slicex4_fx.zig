//! Slice X4 insert chain and stereo sends. All storage lives with the device.
//! A lock opens the input to an echo or room. Closing it leaves the tail alone.
const std = @import("std");
const sig = @import("signal.zig");
const fx = @import("fx");
const d = fx.dsp;
const Pair = sig.Pair;
const both = sig.both;
const Self = @This();

/// Modulation depths are in octaves. Delay time counts quarter notes.
/// Resonance, drive, mixes, feedback, room size and compression are percentages.
pub const Settings = struct {
    filter: u8 = 0, // off, LP, HP, BP
    cutoff: f32 = 194,
    resonance: f32 = 21,
    drive: f32 = 0,
    env: f32 = 0,
    decay: f32 = 383,
    lfo: f32 = 0,
    lfo_hz: f32 = 0.64,
    wave: u8 = 0, // sine, triangle, saw, square
    spectrum: u8 = 0, // freeze, smear, octave up
    spectral: f32 = 0,
    glitch: u8 = 0, // 12-bit drum, crush, gate
    crunch: f32 = 0,
    delay: f32 = 0,
    beats: f32 = 0.25,
    feedback: f32 = 69,
    echo: u8 = 0, // digital, tape, ping pong
    reverb: f32 = 0,
    size: f32 = 49,
    compress: f32 = 0,
};

tone: Tone = .{},
glitch: Glitch = .{},
spectrum: Spectrum = .{},
echo: Echo = .{},
room: Room = .{},
detector: f32 = 0,

/// Invalidate the histories in constant time. A seek never clears the large
/// delay lines on the audio thread or reads a sample from before the seek.
pub fn reset(s: *Self) void {
    s.tone = .{};
    s.glitch = .{};
    s.spectrum.active = false;
    s.echo.count = 0;
    s.room.count = 0;
    s.detector = 0;
}

pub fn process(s: *Self, x: Pair, p: *const Settings, rate: f32, bpm: f32, hit: bool) Pair {
    var y = s.glitch.tick(x, p, rate, bpm, hit);
    y = s.tone.tick(y, p, rate, hit);
    y = s.spectrum.tick(y, p);
    y += s.echo.tick(y, p, rate, bpm);
    y += s.room.tick(y, p, rate);
    if (p.compress <= 0) {
        s.detector = 0;
        return y;
    }
    // Stereo-linked linear soft knee. Instant attack catches the first edge
    // of a roll. Release runs independently of the slice gate.
    const amt = part(p.compress);
    s.detector = @max(d.loudest(y), s.detector * (1 - 14 / rate));
    const over = s.detector - (0.8 - 0.5 * amt);
    if (over <= -0.1) return y;
    const knee = if (over > 0.1) over else 2.5 * (over + 0.1) * (over + 0.1);
    return y * both(1 - (1 - 1 / (1 + 8 * amt)) * knee / s.detector);
}

fn part(percent: f32) f32 {
    return std.math.clamp(percent * 0.01, 0, 1);
}

fn blend(x: Pair, y: Pair, wet: f32) Pair {
    return x + both(wet) * (y - x);
}

const Glitch = struct {
    mode: u8 = 255,
    phase: f32 = 0,
    held: Pair = both(0),
    gain: f32 = 1,

    fn tick(g: *Glitch, x: Pair, p: *const Settings, rate: f32, bpm: f32, hit: bool) Pair {
        if (p.crunch <= 0) {
            g.mode = 255;
            return x;
        }
        const restart = g.mode != p.glitch or hit;
        g.mode = p.glitch;
        if (g.mode == 2) {
            // A short ramp at both edges of a tempo-locked 1/32 gate.
            if (restart) g.phase = 0;
            const slew = 2000 / rate;
            g.gain = std.math.clamp(g.gain + (if (g.phase < 0.5) slew else -slew), 0, 1);
            g.phase += bpm * (8.0 / 60.0) / rate;
            g.phase -= @floor(g.phase);
            g.held = x * both(g.gain);
        } else {
            const drum = g.mode == 0;
            const hz: f32 = if (drum) 26040 else 6100;
            g.phase = if (restart) 1 else g.phase + @min(1, hz / rate);
            if (g.phase >= 1) {
                g.phase -= 1;
                const steps = both(if (drum) 2048 else 32);
                g.held = @round(d.limit(x, 1) * steps) / steps;
            }
        }
        return blend(x, g.held, part(p.crunch));
    }
};

const Tone = struct {
    state: d.Svf = .{},
    setup: d.Svf.Setup = .{},
    mode: u8 = 0,
    phase: f32 = 0,
    envelope: f32 = 0,
    fall: f32 = 1,
    hz: f32 = 0,
    left: u8 = 0,

    fn tick(t: *Tone, x: Pair, p: *const Settings, rate: f32, hit: bool) Pair {
        // The LFO keeps phase through a gap in a filter pattern.
        t.phase += p.lfo_hz / rate;
        t.phase -= @floor(t.phase);
        if (hit) t.envelope = 1;
        if (p.filter == 0) {
            if (t.mode != 0) {
                t.mode = 0;
                t.state = .{};
            }
            t.envelope = 0;
            return x;
        }
        if (hit or t.mode != p.filter or t.left == 0) {
            const lfo = switch (p.wave) {
                1 => 1 - 4 * @abs(t.phase - 0.5),
                2 => 2 * t.phase - 1,
                3 => if (t.phase < 0.5) @as(f32, 1) else -1,
                else => @sin(std.math.tau * t.phase),
            };
            const mod = std.math.clamp(p.env * t.envelope + p.lfo * lfo, -12, 12);
            const goal = std.math.clamp(p.cutoff * @exp2(mod), 20, rate * 0.45);
            t.hz = if (t.mode == 0) goal else t.hz + (goal - t.hz) * @min(1, 16000 / rate);
            const kind: d.Svf.Kind = switch (p.filter) {
                2 => .high,
                3 => .band,
                else => .low,
            };
            const res = part(p.resonance);
            t.setup = .init(kind, t.hz, 0.65 + 7 * res * res, 0, rate);
            t.fall = @exp(-6908 / (@max(1, p.decay) * rate));
            t.left = 8;
            t.mode = p.filter;
        }
        t.left -= 1;
        t.envelope *= t.fall;
        const amt = part(p.drive);
        const driven = if (amt == 0) x else blend(x, d.tanh(x * both(1 + 4 * amt)), amt);
        return t.state.tick(&t.setup, driven);
    }
};

/// Short, fourfold overlapped windows keep a sixteenth-note lock responsive.
/// The clean path never waits for a transform. The effect fades in as the
/// first window fills. A disabled lane does no transforms.
const Spectrum = struct {
    const n = 512;
    const hop = n / 4;
    const half = n / 2;
    const fft = blk: {
        @setEvalBranchQuota(50000);
        var f: fx.spectrum.Transform(n) = undefined;
        f.init();
        break :blk f;
    };
    const Bin = struct {
        re: Pair,
        im: Pair,

        fn times(a: Bin, b: Bin) Bin {
            return .{ .re = a.re * b.re - a.im * b.im, .im = a.im * b.re + a.re * b.im };
        }
        fn magnitude(z: Bin) Pair {
            return @sqrt(z.re * z.re + z.im * z.im);
        }
        fn scale(z: Bin, g: Pair) Bin {
            return .{ .re = z.re * g, .im = z.im * g };
        }
        fn unit(z: Bin) Bin {
            const m = z.magnitude();
            const loud = m > both(1e-10);
            const u = z.scale(both(1) / @max(m, both(1e-10)));
            return .{ .re = @select(f32, loud, u.re, both(1)), .im = @select(f32, loud, u.im, both(0)) };
        }
    };
    const zero = Bin{ .re = both(0), .im = both(0) };

    active: bool = false,
    mode: u8 = 0,
    cursor: usize = 0,
    filled: usize = 0,
    held: bool = false,
    noise: d.Noise = .{},
    input: [n]Pair = undefined,
    output: [n]Pair = undefined,
    re: [n]f32 = undefined,
    im: [n]f32 = undefined,
    bins: [half]Bin = undefined,
    turn: [half]Bin = undefined,
    energy: [half]Pair = undefined,

    fn tick(s: *Spectrum, x: Pair, p: *const Settings) Pair {
        if (p.spectral <= 0) {
            s.active = false;
            return x;
        }
        if (!s.active or p.spectrum != s.mode) {
            s.active = true;
            s.mode = p.spectrum;
            s.cursor = 0;
            s.filled = 0;
            s.held = false;
            s.noise = .{};
            @memset(&s.input, both(0));
            @memset(&s.output, both(0));
            @memset(&s.energy, both(0));
        }
        const y = s.output[s.cursor];
        s.output[s.cursor] = both(0);
        s.input[s.cursor] = x;
        s.cursor = (s.cursor + 1) % n;
        s.filled = @min(n, s.filled + 1);
        if (s.cursor % hop == 0) s.frame();
        const ready = @as(f32, @floatFromInt(s.filled -| half)) / half;
        return blend(x, y, part(p.spectral) * ready);
    }

    fn frame(s: *Spectrum) void {
        if (s.held) {
            // Unit normalization prevents a held note creeping in volume.
            for (1..half) |k| s.bins[k] = s.bins[k].times(s.turn[k]).unit().scale(s.energy[k]);
        } else {
            // One complex transform carries left in its real part and right
            // in its imaginary part, as in the rack's spectral processors.
            for (0..n) |i| {
                const v = s.input[(s.cursor + i) % n] * both(fft.window[i]);
                s.re[i] = v[0];
                s.im[i] = v[1];
            }
            fft.run(&s.re, &s.im);
            var peak = both(0);
            s.bins[0] = zero;
            for (1..half) |k| {
                const z = Bin{
                    .re = .{ (s.re[k] + s.re[n - k]) * 0.5, (s.im[k] + s.im[n - k]) * 0.5 },
                    .im = .{ (s.im[k] - s.im[n - k]) * 0.5, (s.re[n - k] - s.re[k]) * 0.5 },
                };
                if (s.mode == 0) {
                    // The measured phase increment, rather than the bin
                    // centre, preserves pitches between transform bins.
                    if (s.filled > hop) {
                        const before = s.bins[k];
                        s.turn[k] = z.times(.{ .re = before.re, .im = -before.im }).unit();
                    }
                    s.energy[k] = z.magnitude();
                    peak = @max(peak, s.energy[k]);
                }
                s.bins[k] = z;
            }
            if (s.mode == 0) {
                s.held = s.filled == n and @reduce(.Max, peak) > 0.0001;
            } else if (s.mode == 1) {
                s.smear();
            } else {
                // Moving a bin to twice its frequency also doubles its
                // phase. Descending order protects every unread source.
                var k: usize = half;
                while (k > 1) {
                    k -= 1;
                    const z = s.bins[k / 2];
                    s.bins[k] = if (k % 2 == 0) z.times(z.unit()) else zero;
                }
            }
        }
        // Conjugation lets the same transform run in reverse.
        s.re[0] = 0;
        s.im[0] = 0;
        s.re[half] = 0;
        s.im[half] = 0;
        for (1..half) |k| {
            const b = s.bins[k];
            s.re[k] = b.re[0] - b.im[1];
            s.im[k] = -b.im[0] - b.re[1];
            s.re[n - k] = b.re[0] + b.im[1];
            s.im[n - k] = b.im[0] - b.re[1];
        }
        fft.run(&s.re, &s.im);
        for (0..n) |i| s.output[(s.cursor + i) % n] += Pair{ s.re[i], -s.im[i] } * both(fft.window[i] / (2 * n));
    }

    fn smear(s: *Spectrum) void {
        // Diffuse neighbouring bins and let their energy die more slowly.
        // Both sides turn by the same angle to preserve the stereo image.
        var last = both(0);
        for (1..half) |k| {
            const here = s.bins[k].magnitude();
            const next = if (k + 1 < half) s.bins[k + 1].magnitude() else both(0);
            s.energy[k] = @max(s.energy[k] * both(0.92), (last + here + here + next) * both(0.25));
            last = here;
            const z = s.bins[k].unit().scale(s.energy[k]);
            // The last FFT stage already stores a half-turn of unit roots.
            const angle = s.noise.next();
            const i = half + @as(usize, @intFromFloat(@abs(angle) * (half - 1)));
            s.bins[k] = z.times(.{ .re = both(fft.cos[i]), .im = both(if (angle < 0) fft.sin[i] else -fft.sin[i]) });
        }
    }
};

const Echo = struct {
    const length = 131072;
    line: [length]Pair = undefined,
    count: usize = 0,
    cursor: usize = 0,
    quiet: usize = 0,
    frames: usize = 1,
    old: usize = 1,
    fade: f32 = 1,
    feedback: f32 = 0,
    mode: u8 = 0,
    dull: Pair = both(0),

    fn tick(e: *Echo, x: Pair, p: *const Settings, rate: f32, bpm: f32) Pair {
        if (e.count == 0 and p.delay <= 0) return both(0);
        if (p.delay > 0) {
            var wanted = std.math.clamp(p.beats, 0.001, 16) * rate * 60 / @max(1, bpm);
            while (wanted >= length - 1) wanted *= 0.5;
            const tap: usize = @intFromFloat(@max(1, @round(wanted)));
            if (e.count == 0) {
                e.frames = tap;
                e.old = tap;
                e.fade = 1;
                e.quiet = 0;
                e.dull = both(0);
            } else if (tap != e.frames and e.fade >= 1) {
                e.old = e.frames;
                e.frames = tap;
                e.fade = 0;
            }
            e.mode = p.echo;
            e.feedback = @min(0.94, part(p.feedback));
        }
        var repeat = e.read(e.frames);
        if (e.fade < 1) {
            repeat = blend(e.read(e.old), repeat, e.fade);
            e.fade = @min(1, e.fade + 200 / rate);
        }
        var send = x * both(part(p.delay));
        if (e.mode == 1) {
            e.dull += (repeat - e.dull) * both(@min(1, 17200 / rate));
            repeat = d.tanh(e.dull);
        } else if (e.mode == 2) {
            send = .{ 0.5 * (send[0] + send[1]), 0.5 * (send[0] - send[1]) };
        }
        const next = d.limit(send + both(e.feedback) * (if (e.mode == 2) d.swap(repeat) else repeat), 4);
        e.line[e.cursor] = next;
        e.cursor = (e.cursor + 1) % length;
        e.count = @min(length, e.count + 1);
        e.quiet = if (d.loudest(next) > 0.0000001) 0 else @min(length, e.quiet + 1);
        if (p.delay <= 0 and e.quiet >= @max(e.frames, e.old)) e.count = 0;
        return repeat * both(0.65);
    }

    fn read(e: *const Echo, tap: usize) Pair {
        if (tap > e.count) return both(0);
        return e.line[(e.cursor + length - tap) % length];
    }
};

/// Damped, four-line feedback network with an orthogonal reflection. Decay
/// stays bounded even when a lock changes the room size on every step.
const Room = struct {
    const Four = @Vector(4, f32);
    const length = 8192;
    lines: [4][length]f32 = undefined,
    taps: [4]usize = undefined,
    cursor: usize = 0,
    count: usize = 0,
    quiet: usize = 0,
    gain: f32 = 0,
    smooth: Four = @splat(0),

    fn tick(r: *Room, x: Pair, p: *const Settings, rate: f32) Pair {
        if (r.count == 0) {
            if (p.reverb <= 0) return both(0);
            r.smooth = @splat(0);
            r.quiet = 0;
            for (&r.taps, [_]f32{ 0.0297, 0.0332, 0.0367, 0.0412 }) |*tap, seconds| tap.* = @intFromFloat(std.math.clamp(@round(seconds * rate), 1, length - 1));
        }
        if (p.reverb > 0) r.gain = 0.46 + 0.49 * part(p.size);
        var y: Four = undefined;
        inline for (0..4) |i| {
            const tap = r.taps[i];
            y[i] = if (tap > r.count) 0 else r.lines[i][(r.cursor + length - tap) % length];
        }
        r.smooth += (y - r.smooth) * @as(Four, @splat(@min(1, 25000 / rate)));
        const sum: Four = @splat(0.5 * @reduce(.Add, r.smooth));
        const a = x * both(part(p.reverb) * 0.5);
        const next = Four{ a[0], a[1], -a[0], -a[1] } + (r.smooth - sum) * @as(Four, @splat(r.gain));
        inline for (0..4) |i| r.lines[i][r.cursor] = next[i];
        r.cursor = (r.cursor + 1) % length;
        r.count = @min(length, r.count + 1);
        r.quiet = if (@reduce(.Max, @abs(next)) > 0.0000001) 0 else @min(length, r.quiet + 1);
        if (p.reverb <= 0 and r.quiet >= r.taps[3]) r.count = 0;
        return Pair{ y[0] + y[1] - y[2] + y[3], y[0] - y[1] + y[2] + y[3] } * both(0.35);
    }
};

test "Slice X4 inserts bypass, quantize, gate and compress in stereo" {
    const s = try std.testing.allocator.create(Self);
    defer std.testing.allocator.destroy(s);
    s.* = .{};
    const expect = std.testing.expect;
    const a = Pair{ 0.8543, -0.42715 };
    try std.testing.expectEqual(a, s.process(a, &.{}, 48000, 120, true));
    const drum = Settings{ .crunch = 100 };
    const quantized = s.process(a, &drum, 48000, 120, true);
    try std.testing.expectEqual(@round(a * both(2048)) / both(2048), quantized);
    try std.testing.expectEqual(quantized, s.process(both(0), &drum, 48000, 120, false));
    const reduced = s.process(a, &.{ .compress = 92 }, 48000, 120, false);
    try expect(reduced[0] < 0.5 and reduced[0] > 0.3 and reduced[1] == -0.5 * reduced[0]);
    const gate = Settings{ .glitch = 2, .crunch = 100 };
    for (0..1600) |i| _ = s.process(a, &gate, 48000, 120, i == 0);
    try std.testing.expectEqual(both(0), s.process(a, &gate, 48000, 120, false));
}

test "Slice X4 locked filter modes separate DC and tolerate high resonance modulation" {
    var tone = Tone{};
    var settings = Settings{ .filter = 1, .cutoff = 800, .resonance = 100 };
    var out: Pair = undefined;
    for (1..4) |mode| {
        settings.filter = @intCast(mode);
        for (0..3200) |i| out = tone.tick(both(0.3), &settings, 44100, i == 0);
        try std.testing.expectApproxEqAbs(@as(f32, if (mode == 1) 0.3 else 0), out[1], 0.001);
    }
    settings.cutoff = 20000;
    settings.env = 6;
    settings.lfo = -6;
    settings.wave = 3;
    settings.lfo_hz = 30;
    settings.drive = 100;
    for (0..4096) |i| {
        const v = if (i % 2 == 0) both(0.8) else both(-0.73);
        try std.testing.expect(d.loudest(tone.tick(v, &settings, 32000, i % 113 == 0)) < 20);
    }
}

test "Slice X4 one step sends a synced stereo return and reverb tail, reset discards them" {
    const s = try std.testing.allocator.create(Self);
    defer std.testing.allocator.destroy(s);
    s.* = .{};
    const expect = std.testing.expect;
    const send = Settings{ .delay = 100, .echo = 2, .feedback = 50 };
    _ = s.process(both(1), &send, 48000, 120, true);
    for (1..12001) |i| {
        const y = s.process(both(0), &.{}, 48000, 120, false);
        if (i == 6000) {
            try expect(y[0] > 0.6 and y[1] == 0);
        } else if (i == 12000) {
            try expect(y[1] > 0.3 and y[0] == 0);
        } else try expect(d.loudest(y) == 0);
    }
    s.reset();
    _ = s.process(Pair{ 0.5, 0 }, &.{ .reverb = 80 }, 48000, 120, true);
    var total = both(0);
    for (1..8192) |_| total += @abs(s.process(both(0), &.{}, 48000, 120, false));
    try expect(total[0] > 0.1 and total[1] > 0.1);
    s.reset();
    for (0..9000) |_| {
        const silence = s.process(both(0), &.{ .reverb = 100, .delay = 100 }, 48000, 120, false);
        try expect(d.loudest(silence) == 0);
    }
}

test "Slice X4 FFT freezes a sustained pitch, smears a tail and shifts an octave" {
    var s = Spectrum{};
    const expect = std.testing.expect;
    for (0..3) |mode| {
        const settings = Settings{ .spectrum = @intCast(mode), .spectral = 100 };
        var first = both(0);
        var second = both(0);
        var tail: f32 = 0;
        for (0..6144) |i| {
            const phase = @as(f32, @floatFromInt(i % 64)) * (std.math.tau / 64.0);
            const y = s.tick(if (i < 3072) Pair{ @sin(phase) * 0.4, 0 } else both(0), &settings);
            try expect(@abs(y[0]) < 2 and @abs(y[1]) < 0.0001);
            if (i >= 1024 and i < 3072) {
                first += Pair{ @cos(phase), @sin(phase) } * both(y[0]);
                second += Pair{ @cos(2 * phase), @sin(2 * phase) } * both(y[0]);
            }
            if (i >= 4096) tail += @abs(y[0]);
        }
        if (mode == 0) try expect(tail > 100 and d.loudest(first) > 100);
        if (mode == 1) try expect(tail > 3);
        if (mode == 2) try expect(tail < 0.001 and d.loudest(second) > 100 and d.loudest(first) < 1);
    }
}
