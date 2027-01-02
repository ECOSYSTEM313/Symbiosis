//! Glass Nave 80. A moving, energy-preserving scattering network. Only the
//! listener's pickup moves through delay memory. The feedback reads stay
//! integral at steady size so modulation cannot slowly erase a held tail.
const std = @import("std");
const d = @import("../../dsp.zig");
const Converter = @import("converter.zig");
const Pair = d.Pair;
const both = d.both;
const clamp = std.math.clamp;
const Self = @This();

pub const modes = [_][]const u8{ "Random Hall", "Concert", "Ambience", "Plate", "Chords" };
pub const chords = [_][]const u8{ "Minor 9", "Major 7", "Suspended", "Fifths", "Open 6" };
pub const info = d.Info{
    .name = "Glass Nave 80",
    .what = "Moving reverb",
    .words = "80s spatial modulated concert random hall ambience plate freeze resonant chords infinite stereo diffusion",
    .cv = "Decay",
    .mix = 35,
    .params = &.{
        d.choice("MODE", &modes, 0),
        d.range("PRE MS", 0, 200, 18),
        d.curved("DECAY MS", 150, 18000, 3200),
        d.knob("SIZE", 60),
        d.knob("DIFFUSE", 72),
        d.knob("BUILD", 32),
        d.knob("EARLY", 34),
        d.knob("LATE", 78),
        d.range("BASS MULT", 50, 200, 125),
        d.knob("DAMP", 42),
        d.knob("MOTION", 56),
        d.knob("WANDER", 45),
        d.range("WIDTH", 0, 180, 115),
        d.knob("COLOR", 20),
        d.range("ROOT", 24, 84, 48),
        d.choice("CHORD", &chords, 0),
        d.knob("RESONATE", 65),
        d.toggle("HOLD", false),
        d.choice("CONVERTER", &Converter.names, 0),
    },
};

const Mode = enum { random, concert, ambience, plate, chords };
const Controls = struct {
    pre: f32,
    decay: f32,
    diffuse: f32,
    build: f32,
    early: f32,
    late: f32,
    bass: f32,
    damp: f32,
    motion: f32,
    wander: f32,
    width: f32,
    color: f32,
    resonate: f32,

    fn glide(s: *Controls, target: *const Controls, k: f32) void {
        inline for (@typeInfo(Controls).@"struct".field_names) |f| {
            const v = &@field(s, f);
            const delta = @field(target, f) - v.*;
            v.* += k * delta;
        }
    }
};

const Layout = struct {
    // Read before writing. The actual feedback delay is tap + 1 frames.
    taps: [8]usize,
    scale: f32,
    fn make(rate: f32, size: f32, mode: Mode) Layout {
        const factor: f32 = switch (mode) {
            .random => 1,
            .concert => 1.13,
            .ambience => 0.43,
            .plate => 0.73,
            .chords => 0.92,
        };
        const scale = (0.44 + 1.1 * size) * factor;
        var l = Layout{ .scale = scale, .taps = undefined };
        const ms = [_]f32{ 21.17, 26.53, 30.73, 36.37, 43.79, 51.11, 58.63, 67.93 };
        for (ms, &l.taps) |t, *n| n.* = (@as(usize, @intFromFloat(@round(rate * 0.001 * scale * t))) | 1) - 1;
        return l;
    }
};

// Smooth seeded random targets and an alternative periodic trajectory.
// No coefficient noise is sampled at audio rate.
const Motion = struct {
    phase: f32,
    from: f32,
    to: f32,
    seed: u32,

    fn value(s: *Motion, step: f32, periodic: bool) f32 {
        s.phase += step;
        if (s.phase >= 1) {
            s.phase -= 1;
            s.from = s.to;
            s.seed = s.seed *% 1664525 +% 1013904223;
            s.to = @as(f32, @floatFromInt(s.seed >> 8)) / 8388608 - 1;
        }
        const u = if (periodic) 1 - @abs(2 * s.phase - 1) else s.phase;
        const eased = u * u * (3 - 2 * u);
        return if (periodic) 2 * eased - 1 else s.from + (s.to - s.from) * eased;
    }
};

// Angle changes move the modes without zeroing the state. In hold each
// complex mode becomes a pure rotation, independent of the input.
const Bank = struct {
    const intervals = [_][8]u8{
        .{ 0, 3, 7, 10, 14, 19, 22, 27 },
        .{ 0, 4, 7, 11, 12, 16, 19, 23 },
        .{ 0, 5, 7, 12, 14, 17, 19, 24 },
        .{ 0, 7, 12, 19, 24, 31, 36, 43 },
        .{ 0, 7, 9, 16, 19, 21, 24, 28 },
    };
    const Resonator = struct {
        x: f64 = 0,
        y: f64 = 0,
        cosine: f64 = 1,
        sine: f64 = 0,
    };
    modes_: [8]Resonator = @splat(.{}),
    key: usize = 0,

    fn tune(s: *Bank, rate: f32, plate: bool, root: usize, chord: usize) void {
        const key = if (plate) @as(usize, 1) else 8 * root + chord;
        if (key == s.key) return;
        s.key = key;
        // Inharmonic bending modes for the plate. Chord partials above
        // the available band fold down by octaves, keeping their pitch class.
        const pairs = [_][2]f64{ .{ 1, 1 }, .{ 2, 1 }, .{ 1, 2 }, .{ 3, 1 }, .{ 2, 2 }, .{ 1, 3 }, .{ 3, 3 }, .{ 5, 3 } };
        for (&s.modes_, intervals[chord], pairs) |*z, interval, mn| {
            const note: f64 = @floatFromInt(root + interval);
            var hz = if (plate) 64 * (mn[0] * mn[0] + 1.71 * mn[1] * mn[1]) else 440 * @exp2((note - 69) / 12);
            while (hz > 0.43 * rate) hz *= 0.5;
            const angle = std.math.tau * hz / rate;
            z.cosine = @cos(angle);
            z.sine = @sin(angle);
        }
    }
    fn ring(s: *Bank, x: Pair, r: f64) Pair {
        const excite = 0.22 * @sqrt(@max(0, 1 - r * r));
        var a: f64 = 0;
        var b: f64 = 0;
        for (&s.modes_, 0..) |*z, i| {
            const left: f64 = if (i & 1 == 0) 0.77 else 0.23;
            const right = 1 - left;
            const u = r * (z.x * z.cosine - z.y * z.sine) + excite * (left * x[0] + right * x[1]);
            z.y = r * (z.x * z.sine + z.y * z.cosine);
            z.x = u;
            a += left * u;
            b += right * u;
        }
        return .{ @floatCast(a / @sqrt(1 + a * a)), @floatCast(b / @sqrt(1 + b * b)) };
    }
};

// 8-point orthonormal Walsh transform. Each butterfly stage doubles
// squared norm, compensated once by 1/sqrt(8) after the third stage.
fn scatter(v: *[8]f32) void {
    inline for (.{ 1, 2, 4 }) |stride| {
        inline for (0..8) |i| {
            if (i & stride == 0) {
                const b = v[i + stride];
                v[i + stride] = v[i] - b;
                v[i] += b;
            }
        }
    }
    for (v) |*x| x.* *= 0.35355339059;
}

rate: f32,
lines: [10]d.Line,
ap_taps: [4][2]usize,
bass_pole: f32,
converter: Converter,
smooth: f32,
morph_step: f32,
target: Controls = undefined,
current: Controls = undefined,
mode: Mode = .random,
layout: Layout = undefined,
next: Layout = undefined,
goal: Layout = undefined,
morph: f32 = 1,
started: bool = false,
held: bool = false,
feed: f32 = 1,
early_return: f32 = 1,
cv: f32 = 0,
control: u4 = 0,
bass_gain: [8]f32 = undefined,
gain: [8]f32 = undefined,
damping: f32 = 1,
radius: f64 = 0,
bass: [8]f32 = @splat(0),
high: [8]f32 = @splat(0),
bank: Bank = .{},
wander: [4]Motion = .{
    .{ .phase = 0, .from = -0.61, .to = 0.37, .seed = 90397 },
    .{ .phase = 0.25, .from = 0.82, .to = -0.7, .seed = 326339 },
    .{ .phase = 0.5, .from = -0.72, .to = 0.93, .seed = 79169 },
    .{ .phase = 0.75, .from = 0.51, .to = -0.25, .seed = 47809 },
},

pub fn init(a: std.mem.Allocator, rate: f32) !Self {
    if (!std.math.isFinite(rate) or rate < 8000 or rate > 384000) return error.BadSampleRate;
    var s = Self{
        .rate = rate,
        .lines = undefined,
        .ap_taps = undefined,
        .bass_pole = 1 - @exp(-std.math.tau * 275 / rate),
        .converter = Converter.init(rate),
        .smooth = 1 - @exp(-1 / (0.012 * rate)),
        .morph_step = 1 / (0.032 * rate),
    };
    // Predelay, reflection field, four all-passes, four stereo tank pairs.
    const capacity = [_]f32{ 0.201, 0.15, 0.003, 0.005, 0.008, 0.012, 0.05, 0.068, 0.092, 0.122 };
    var allocated: usize = 0;
    errdefer for (s.lines[0..allocated]) |*line| line.deinit(a);
    for (&s.lines, capacity) |*line, seconds| {
        line.* = try d.Line.init(a, rate * seconds);
        allocated += 1;
    }
    const ap_ms = [_][2]f32{ .{ 2.13, 2.71 }, .{ 4.33, 3.89 }, .{ 6.47, 7.11 }, .{ 11.33, 9.61 } };
    for (&s.ap_taps, ap_ms) |*tap, ms| {
        for (tap, ms) |*n, t| n.* = @as(usize, @intFromFloat(@round(t * 0.001 * rate))) - 1;
    }
    return s;
}

pub fn deinit(s: *Self, a: std.mem.Allocator) void {
    for (&s.lines) |*line| line.deinit(a);
}

pub fn begin(s: *Self, panel: d.Reader(info.params), _: *const d.Clock) void {
    var values: [info.params.len]f32 = undefined;
    for (&values, panel.v, info.params) |*v, x, spec| {
        v.* = if (std.math.isFinite(x)) clamp(x, @as(f32, @floatFromInt(spec.min)), @as(f32, @floatFromInt(spec.max))) else @floatFromInt(spec.initial);
    }
    const p = d.Reader(info.params){ .v = &values };
    s.target = .{
        .pre = p.get("PRE MS") * (0.001 * s.rate),
        .decay = p.get("DECAY MS") * 0.001,
        .diffuse = p.part("DIFFUSE"),
        .build = p.part("BUILD"),
        .early = p.part("EARLY"),
        .late = p.part("LATE"),
        .bass = p.part("BASS MULT"),
        .damp = p.part("DAMP"),
        .motion = p.part("MOTION"),
        .wander = p.part("WANDER"),
        .width = p.part("WIDTH"),
        .color = p.part("COLOR"),
        .resonate = p.part("RESONATE"),
    };
    s.converter.select(@fromBackingInt(@intCast(p.pick("CONVERTER"))), !s.started);
    const hold = p.on("HOLD");
    if (!hold or !s.started) {
        const requested: Mode = @fromBackingInt(@intCast(p.pick("MODE")));
        // A disabled modal bank must never resurrect an old chord when
        // switched back on. Keep the delay network sounding across modes.
        if (requested != s.mode) s.bank = .{};
        s.mode = requested;
        s.goal = Layout.make(s.rate, p.part("SIZE"), s.mode);
        if (s.mode == .chords or s.mode == .plate)
            s.bank.tune(s.rate, s.mode == .plate, p.pick("ROOT"), p.pick("CHORD"));
    }
    if (!s.started) {
        s.current = s.target;
        s.layout = s.goal;
        s.next = s.goal;
        s.started = true;
    }
    if (hold != s.held) {
        s.control = 0;
        if (hold) {
            // Collapse an in-flight size transition to one integer path.
            if (s.morph >= 0.5) s.layout = s.next;
            s.next = s.layout;
            s.morph = 1;
            s.feed = 0;
        }
        s.held = hold;
    }
}

fn setDecay(s: *Self) void {
    const factor: f32 = switch (s.mode) {
        .ambience => 0.31,
        .plate => 0.9,
        else => 1,
    };
    const sec = clamp(s.current.decay * factor * @exp2(s.cv), 0.065, 36);
    const k = -6.90775527898 / (s.rate * sec);
    for (s.layout.taps, s.next.taps, 0..) |a, b, i| {
        const start: f32 = @floatFromInt(a + 1);
        const end: f32 = @floatFromInt(b + 1);
        const frames = start + s.morph * (end - start);
        s.gain[i] = @exp(k * frames);
        s.bass_gain[i] = @exp(k * frames / s.current.bass);
    }
    s.radius = @exp(@as(f64, k) * if (s.mode == .plate) @as(f64, 1.7) else 1);
    const cutoff = 16500 * @exp2(-4.4 * s.current.damp);
    s.damping = 1 - @exp(-std.math.tau * cutoff / s.rate);
}

fn movement(s: *Self) [4]f32 {
    const c = &s.current;
    const step = if (s.held) 0 else (0.09 + 0.65 * c.wander) / s.rate;
    const amount: f32 = switch (s.mode) {
        .ambience => 0.38,
        .plate => 0.58,
        .chords => 0.30,
        else => 1,
    };
    var motion: [4]f32 = undefined;
    for (&motion, &s.wander, [_]f32{ 0.83, 1, 1.23, 1.47 }) |*out, *w, ratio| {
        out.* = amount * c.motion * w.value(step * ratio, s.mode == .concert);
    }
    return motion;
}

fn diffuse(s: *Self, input: Pair, motion: [4]f32) Pair {
    var v = input;
    for (s.lines[2..6], s.ap_taps, motion) |*line, taps, m| {
        const tail = Pair{ line.tap(taps[0])[0], line.tap(taps[1])[1] };
        // Two-port scattering at each stage. The coupling and direct
        // coefficients stay on the unit circle even when automated.
        const direct = 1 - s.current.diffuse * (0.52 + 0.17 * m);
        const coupling = @sqrt(@max(0, 1 - direct * direct));
        line.push(v * both(coupling) - tail * both(direct));
        v = v * both(direct) + tail * both(coupling);
    }
    return v;
}

const Field = struct { early: Pair, drive: Pair };

fn field(s: *Self, x: Pair, motion: [4]f32) Field {
    s.lines[0].push(x);
    const input = s.lines[0].read(s.current.pre);
    const line = &s.lines[1];
    line.push(input);
    const samples = s.rate * 0.001 * (s.layout.scale + s.morph * (s.next.scale - s.layout.scale));
    // Asymmetric direct and opposite-wall arrivals. Both input channels
    // have their own energy path even for a fully out-of-phase source.
    const ms = [_]f32{ 3.17, 5.71, 8.83, 12.1, 16.71, 22.31, 28.97, 36.49, 44.03, 55.73 };
    const weights = [_]f32{ 0.4, -0.31, 0.27, 0.25, -0.23, 0.19, -0.18, 0.15, 0.12, -0.09 };
    var early = both(0);
    for (ms, weights, 0..) |t, amp, i| {
        const tap = line.read(samples * t);
        const pair = if (i % 3 == 1) d.swap(tap) else tap;
        early += pair * Pair{ amp, if (i & 1 == 0) -amp else amp };
    }
    // Build changes the injection kernel for every new sound, so a second
    // transient does not retrigger a gain envelope on the existing tail.
    const build = s.current.build;
    const rise = line.read(samples * 11.31) * both(0.2) - d.swap(line.read(samples * 23.53)) * both(0.33) +
        line.read(samples * 41.19) * both(0.46) + d.swap(line.read(samples * 67.71)) * both(0.65);
    const excitation = input + (rise - input) * both(build) + early * both(0.3);
    return .{ .early = early, .drive = s.diffuse(excitation, motion) };
}

fn tank(s: *Self, drive: Pair, motion: [4]f32) Pair {
    var v: [8]f32 = undefined;
    var audible: [8]f32 = undefined;
    inline for (0..4) |j| {
        const line = &s.lines[6 + j];
        inline for (0..2) |side| {
            const i = 2 * j + side;
            const a = s.layout.taps[i];
            const b = s.next.taps[i];
            const from = line.tap(a)[side];
            var y = from;
            if (a != b) y += s.morph * (line.tap(b)[side] - from);
            // Read the listener tap independently of the feedback read.
            // Interpolation loss here cannot accumulate over round trips.
            const offset = motion[j] * s.rate * (if (side == 0) @as(f32, 0.00081) else -0.00073);
            var pick = y;
            if (offset != 0) {
                pick = line.read(@as(f32, @floatFromInt(a)) + offset)[side];
                if (a != b) pick += s.morph * (line.read(@as(f32, @floatFromInt(b)) + offset)[side] - pick);
            }
            audible[i] = pick;
            s.bass[i] += s.bass_pole * (y - s.bass[i]);
            const shelf = s.gain[i] * y + (s.bass_gain[i] - s.gain[i]) * s.bass[i];
            s.high[i] += s.damping * (shelf - s.high[i]);
            v[i] = if (s.held) y else shelf + s.current.damp * (s.high[i] - shelf);
        }
    }
    scatter(&v);
    const u = drive * both(0.5);
    const inject = [_]f32{ u[0], u[1], -u[1], u[0], u[1], -u[0], -u[0], u[1] };
    for (0..4) |j| {
        // Rational Givens rotation. No trigonometry in the audio loop.
        const k = 0.27 + 0.51 * motion[j];
        const norm = 1 / (1 + k * k);
        const c = (1 - k * k) * norm;
        const sn = 2 * k * norm;
        const i = 2 * j;
        const x = v[i] * c - v[i + 1] * sn + inject[i];
        const y = v[i] * sn + v[i + 1] * c + inject[i + 1];
        s.lines[6 + j].push(.{ clamp(x, -64, 64), clamp(y, -64, 64) });
    }
    const t = &audible;
    return Pair{ t[0] + t[2] - t[5] + t[7], t[1] - t[3] + t[4] + t[6] } * both(0.5);
}

pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    if (!s.started) return both(0);
    if (!s.held) {
        s.current.glide(&s.target, s.smooth);
        s.cv += s.smooth * ((if (std.math.isFinite(cv)) clamp(cv, -1, 1) else 0) - s.cv);
        s.feed = @min(1, s.feed + 4 * s.morph_step);
        if (s.morph >= 1 and s.goal.scale != s.layout.scale) {
            s.next = s.goal;
            s.morph = 0;
        }
        if (s.morph < 1) {
            s.morph = @min(1, s.morph + s.morph_step);
            if (s.morph >= 1) s.layout = s.next;
        }
    } else {
        // Monitor controls remain usable while the stored space is locked.
        s.current.width += s.smooth * (s.target.width - s.current.width);
        s.current.late += s.smooth * (s.target.late - s.current.late);
    }
    // Stop exciting the tank immediately, but let existing reflection taps
    // fade out over eight milliseconds rather than cutting off their return.
    s.early_return = clamp(s.early_return + (if (s.held) -s.morph_step else s.morph_step) * 4, 0, 1);
    if (s.control == 0) s.setDecay();
    s.control +%= 1;
    const m = s.movement();
    const c = &s.current;
    const input = @select(f32, @abs(x) <= both(std.math.floatMax(f32)), x, both(0));
    const wet_in = @min(@max(input, both(-8)), both(8)) * both(s.feed);
    const f = s.field(wet_in, m);
    var drive = f.drive * both(s.feed);
    var modal = both(0);
    if (s.mode == .plate or s.mode == .chords) {
        const r = if (s.held) 1 else s.radius;
        modal = s.bank.ring(drive, r) * both(c.resonate);
        const amount: f32 = if (s.mode == .chords) 1 else 0.38;
        drive = drive * both(1 - amount * c.resonate) + modal * both(amount * s.feed);
        modal *= both(amount);
    }
    const tail = s.tank(drive, m);
    const early_scale: f32 = if (s.mode == .ambience) 1.55 else 1;
    const late_scale: f32 = if (s.mode == .ambience) 0.53 else 1;
    const out = f.early * both(c.early * early_scale * s.early_return) + (tail * both(late_scale) + modal) * both(c.late);
    // The host mixes the unfiltered dry signal after this wet-only stage.
    const colored = s.converter.tick(out);
    return d.widen(out + (colored - out) * both(c.color), c.width);
}

const Panel = struct {
    v: [info.params.len]f32,
    fn defaults() Panel {
        var p: Panel = undefined;
        for (info.params, &p.v) |control_, *v| v.* = @floatFromInt(control_.initial);
        return p;
    }
    fn set(p: *Panel, comptime name: []const u8, value: f32) void {
        inline for (info.params, 0..) |spec, i| {
            if (comptime std.mem.eql(u8, spec.name, name)) {
                p.v[i] = value;
                return;
            }
        }
        @compileError("unknown Lattice parameter");
    }
    fn apply(p: *const Panel, s: *Self) void {
        s.begin(.{ .v = &p.v }, &.{ .rate = s.rate });
    }
};

fn power(x: Pair) f64 {
    return @reduce(.Add, x * x);
}

test "Glass Nave 80 early stereo spacing scales with rate and predelay" {
    for ([_]f32{ 8000, 44100, 48000, 96000, 192000, 384000 }) |rate| {
        var s = try init(std.testing.allocator, rate);
        defer s.deinit(std.testing.allocator);
        var p = Panel.defaults();
        p.set("PRE MS", 25);
        p.set("EARLY", 100);
        p.set("LATE", 0);
        p.set("COLOR", 0);
        p.set("WIDTH", 100);
        p.apply(&s);
        const expected = (0.025 + 0.00317 * 1.10) * rate;
        var first: ?usize = null;
        var energy = both(0);
        for (0..@as(usize, @intFromFloat(rate * 0.12))) |i| {
            const y = s.tick(.{ if (i == 0) 1 else 0, 0 }, both(0), 0);
            if (power(y) > 1.0e-12 and first == null) first = i;
            energy += y * y;
        }
        try std.testing.expect(first != null);
        try std.testing.expectApproxEqAbs(expected, @as(f32, @floatFromInt(first.?)), 2);
        try std.testing.expect(energy[0] > 0.05 and energy[1] > 0.05);
    }
}

fn decayEstimate(rate: f32, cv: f32) !f64 {
    var s = try init(std.testing.allocator, rate);
    defer s.deinit(std.testing.allocator);
    var p = Panel.defaults();
    p.set("DECAY MS", 1600);
    p.set("BASS MULT", 100);
    p.set("DAMP", 0);
    p.set("MOTION", 0);
    p.set("EARLY", 0);
    p.set("COLOR", 0);
    p.set("WIDTH", 100);
    p.set("BUILD", 0);
    p.apply(&s);
    const sample_rate: usize = @intFromFloat(rate);
    for (0..sample_rate / 4) |_| _ = s.tick(both(0), both(0), cv);
    // Ratio of two reverse-integrated energy samples 0.5 s apart.
    var e1: f64 = 0;
    var e2: f64 = 0;
    for (0..3 * sample_rate) |i| {
        const y = s.tick(.{ if (i == 0) 1 else 0, 0 }, both(0), cv);
        if (i >= sample_rate / 4) e1 += power(y);
        if (i >= 3 * sample_rate / 4) e2 += power(y);
    }
    return 30 / (10 * @log10(e1 / e2));
}

test "Glass Nave 80 measured decay follows seconds and bounded octave CV" {
    const a = try decayEstimate(44100, 0);
    const b = try decayEstimate(96000, 0);
    const short = try decayEstimate(48000, -8);
    const long = try decayEstimate(48000, 8);
    try std.testing.expectApproxEqRel(@as(f64, 1.6), a, 0.08);
    try std.testing.expectApproxEqRel(@as(f64, 1.6), b, 0.08);
    try std.testing.expectApproxEqRel(@as(f64, 0.8), short, 0.08);
    try std.testing.expectApproxEqRel(@as(f64, 3.2), long, 0.08);
}

fn energyInFlight(s: *const Self) f64 {
    var energy: f64 = 0;
    inline for (0..8) |i| {
        const line = &s.lines[6 + i / 2];
        for (0..s.layout.taps[i] + 1) |t| {
            const v: f64 = line.tap(t)[i % 2];
            energy += v * v;
        }
    }
    return energy;
}

test "Glass Nave 80 hold retains in-flight energy, rejects input and releases into decay" {
    const a = std.testing.allocator;
    var s = try init(a, 48000);
    defer s.deinit(a);
    var t = try init(a, 48000);
    defer t.deinit(a);
    var p = Panel.defaults();
    p.set("DECAY MS", 850);
    p.apply(&s);
    p.apply(&t);
    for (0..9600) |i| {
        const x = if (i % 97 == 0) both(0.5) else both(0);
        _ = s.tick(x, both(0), 0);
        _ = t.tick(x, both(0), 0);
    }
    p.set("HOLD", 1);
    p.apply(&s);
    p.apply(&t);
    const e = energyInFlight(&s);
    try std.testing.expect(e > 0.01);
    p.set("SIZE", 100);
    p.set("MODE", 4);
    p.set("MOTION", 0);
    p.apply(&s);
    for (0..96000) |_| {
        const x = s.tick(both(1), both(0), 1);
        const y = t.tick(both(0), both(0), -1);
        try std.testing.expectEqual(y, x);
    }
    const ratio = energyInFlight(&s) / e;
    try std.testing.expectApproxEqAbs(@as(f64, 1), ratio, 0.0001);
    p.set("HOLD", 0);
    p.set("MODE", 0);
    p.apply(&s);
    for (0..96000) |_| _ = s.tick(both(0), both(0), 0);
    try std.testing.expect(energyInFlight(&s) < e * 0.00001);
}

test "Glass Nave 80 seeded movement repeats and changes the late stereo field" {
    const a = std.testing.allocator;
    var s = try init(a, 48000);
    defer s.deinit(a);
    var t = try init(a, 48000);
    defer t.deinit(a);
    var u = try init(a, 48000);
    defer u.deinit(a);
    var p = Panel.defaults();
    p.set("EARLY", 0);
    p.apply(&s);
    p.apply(&t);
    p.set("MOTION", 0);
    p.apply(&u);
    var delta: f64 = 0;
    var energy: f64 = 0;
    var cross: f64 = 0;
    for (0..48000) |i| {
        const x = if (i == 0) both(1) else both(0);
        const wet = s.tick(x, both(0), 0);
        try std.testing.expectEqual(wet, t.tick(x, both(0), 0));
        const still = u.tick(x, both(0), 0);
        if (i > 4800) {
            delta += power(wet - still);
            energy += power(wet);
            cross += wet[0] * wet[1];
        }
    }
    try std.testing.expect(energy > 0.01 and delta > 0.1 * energy);
    try std.testing.expect(2 * @abs(cross) < 0.7 * energy);
}

test "Glass Nave 80 chords ring at root, transpose and survive hold" {
    var s = try init(std.testing.allocator, 48000);
    defer s.deinit(std.testing.allocator);
    var p = Panel.defaults();
    p.set("MODE", 4);
    p.set("ROOT", 57);
    p.set("RESONATE", 100);
    p.set("EARLY", 0);
    p.set("MOTION", 0);
    p.set("COLOR", 0);
    p.set("BUILD", 0);
    p.set("DIFFUSE", 0);
    p.apply(&s);
    for (0..9600) |i| _ = s.tick(if (i == 0) both(1) else both(0), both(0), 0);
    p.set("HOLD", 1);
    p.apply(&s);
    var real: [2]f64 = @splat(0);
    var imag: [2]f64 = @splat(0);
    for (0..48000) |i| {
        const y = s.tick(both(0), both(0), 0);
        const t = @as(f64, @floatFromInt(i)) / 48000;
        for ([_]f64{ 220, 230 }, 0..) |hz, j| {
            real[j] += y[0] * @cos(std.math.tau * t * hz);
            imag[j] += y[0] * @sin(std.math.tau * t * hz);
        }
    }
    const root = real[0] * real[0] + imag[0] * imag[0];
    const off = real[1] * real[1] + imag[1] * imag[1];
    try std.testing.expect(root > 0.01 and root > 10 * off);
    p.set("HOLD", 0);
    p.set("ROOT", 69);
    p.apply(&s);
    try std.testing.expectApproxEqAbs(@cos(std.math.tau * 440 / 48000.0), s.bank.modes_[0].cosine, 1e-8);
}

test "Glass Nave 80 extreme settings, live size changes and malformed inputs" {
    const a = std.testing.allocator;
    try std.testing.expectError(error.BadSampleRate, init(a, 0));
    try std.testing.expectError(error.BadSampleRate, init(a, std.math.inf(f32)));
    for ([_]f32{ 8000, 48000, 192000, 384000 }) |rate| {
        var s = try init(a, rate);
        defer s.deinit(a);
        var p = Panel.defaults();
        for (0..16) |n| {
            for (&p.v, info.params) |*v, spec| v.* = @floatFromInt(if (n % 3 != 0) spec.max else spec.min);
            p.set("MODE", @floatFromInt(n % modes.len));
            p.set("HOLD", @floatFromInt(@intFromBool(n % 7 == 0)));
            if (n == 15) p.set("SIZE", std.math.nan(f32));
            p.apply(&s);
            for (s.goal.taps, 0..) |len, i| try std.testing.expect(@as(f32, @floatFromInt(len)) + 0.001 * rate < s.lines[6 + i / 2].most());
            for (0..@as(usize, @intFromFloat(rate * 0.04))) |i| {
                const cv = if (i == 0) std.math.nan(f32) else @as(f32, if (i % 2 == 0) -99 else 99);
                const x = if (i % 77 == 0) std.math.inf(f32) else @as(f32, if (i % 3 == 0) 8 else -4);
                const y = s.tick(.{ x, -x }, both(0), cv);
                try std.testing.expect(std.math.isFinite(y[0]) and std.math.isFinite(y[1]));
            }
        }
    }
}

test "Glass Nave 80 plate dispersion differs from chords and mode changes retire stale resonances" {
    const a = std.testing.allocator;
    var s = try init(a, 48000);
    defer s.deinit(a);
    var p = Panel.defaults();
    p.set("MODE", 3);
    p.set("PRE MS", 0);
    p.set("BUILD", 0);
    p.set("DIFFUSE", 0);
    p.apply(&s);
    _ = s.tick(both(1), both(0), 0);
    try std.testing.expect(s.bank.modes_[0].x > 0);
    const plate = s.bank.modes_[0].cosine;
    p.set("MODE", 2);
    p.apply(&s);
    p.set("MODE", 4);
    p.apply(&s);
    try std.testing.expect(s.bank.modes_[0].cosine != plate);
    for (s.bank.modes_) |z| try std.testing.expect(z.x == 0 and z.y == 0);
}
