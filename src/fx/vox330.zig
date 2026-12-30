//! Magpie: a vocoder like those of the seventies. Four banks of filters stand in it, from
//! ten broad bands to twenty narrow ones. The voice at the input opens the bands, and what
//! sings through them comes by cable or from its own strings, saws, pulses or breath,
//! also in the chord of the song. Behind the bank there is an ensemble of three chorus
//! lines, and a circuit.
//!
//! All bands are worked out at once, side by side, and their filters only when a setting
//! changes. How the machines of the time were wired is known. The numbers are chosen.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Pair = d.Pair;
const both = d.both;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const Vox330 = @This();
const tau: f32 = std.math.tau;

pub const Model = enum {
    ten,
    twenty,
    matrix,
    studio,
    pub const names = [_][]const u8{ "Strings 10", "Pocket 20", "Matrix 16", "Studio 20" };
    const Make = struct { bands: usize, low: f32, high: f32, q: f32 };
    fn make(m: Model) Make {
        return switch (m) {
            .ten => .{ .bands = 10, .low = 110, .high = 5400, .q = 0.85 },
            .twenty => .{ .bands = 20, .low = 100, .high = 7500, .q = 1.10 },
            .matrix => .{ .bands = 16, .low = 80, .high = 8200, .q = 1.25 },
            .studio => .{ .bands = 20, .low = 75, .high = 9500, .q = 1.35 },
        };
    }
};
pub const Carrier = enum {
    external,
    strings,
    saws,
    pulse,
    whisper,
    pub const names = [_][]const u8{ "External", "Strings", "Saw chord", "Pulse buzz", "Whisper" };
};
pub const Color = enum {
    clean,
    transistor,
    triode,
    limiter,
    germanium,
    pub const names = [_][]const u8{ "Clean", "Class A", "Triode", "Vari-mu", "Germanium" };
    fn circuit(c: Color) ?studio.Circuit {
        return switch (c) {
            .clean => null,
            .transistor => .class_a_1073,
            .triode => .triode,
            .limiter => .varimu,
            .germanium => .germanium,
        };
    }
};
/// Which band of the voice opens which one of the carrier.
pub const Patch = enum {
    straight,
    up,
    down,
    mirror,
    pairs,
    halves,
    pub const names = [_][]const u8{ "Straight", "Two up", "Two down", "Mirror", "Pairs", "Halves" };
    fn from(p: Patch, i: usize, n: usize) usize {
        return switch (p) {
            .straight => i,
            .up => (i + 2) % n,
            .down => (i + n - 2) % n,
            .mirror => n - 1 - i,
            .pairs => i ^ 1,
            .halves => (i + n / 2) % n,
        };
    }
};
const chords = [_][]const f32{ &.{}, &.{0}, &.{ 0, 12 }, &.{ 0, 7 }, &.{ 0, 4, 7 }, &.{ 0, 3, 7 }, &.{ 0, 5, 7 }, &.{ 0, 4, 7, 11 }, &.{ 0, 3, 7, 10 }, &.{ 0, 3, 7, 14 }, &.{} };
pub const chord_names = [_][]const u8{ "Carrier", "One note", "Octave", "Fifth", "Major", "Minor", "Fourth", "Major 7", "Minor 7", "Minor 9", "Song" };

const most = 20;
const Row = @Vector(most, f32);
const Bits = @Vector(most, bool);
fn row(v: f32) Row {
    return @splat(v);
}
/// Oscillators: five notes with two each.
const waves = 10;
const Osc = @Vector(waves, f32);

pub const info = Info{
    .name = "Magpie",
    .what = "Vintage vocoder",
    .words = "vox 330 vocoder vintage analog vp-330 vc-10 choir strings robot voice formant ensemble talk filter bank chord",
    .side = "Carrier",
    .cv = "Pitch",
    .whole = true,
    .mix = 100,
    .params = &.{
        d.choice("MODEL", &Model.names, 0),
        d.choice("CARRIER", &Carrier.names, 1),
        d.range("FORMANT", -24, 24, 0),
        d.range("NOTE", 24, 84, 48),
        d.fine("ATTACK", 1, 500, 18),
        d.curved("RELEASE", 5, 1500, 55),
        d.knob("SIBILANCE", 40),
        d.knob("SPREAD", 65),
        d.knob("ENSEMBLE", 45),
        d.toggle("HOLD", false),
        d.choice("COLOR", &Color.names, 1),
        d.tenths("OUT DB", -240, 240, 30),
        d.choice("CHORD", &chord_names, 0),
        d.choice("PATCH", &Patch.names, 0),
        d.knob("BRIGHT", 50),
        d.curved("GLIDE MS", 1, 2000, 10),
    },
};

/// The same filter for every band, each with its own numbers.
const Bank = struct {
    a1: [most]f32 = @splat(0),
    a2: [most]f32 = @splat(0),
    a3: [most]f32 = @splat(0),
    k: [most]f32 = @splat(0),
    fn set(b: *Bank, i: usize, hz: f32, q: f32, rate: f32) void {
        const s = d.Svf.Setup.init(.band, hz, q, 0, rate);
        b.a1[i] = s.a1;
        b.a2[i] = s.a2;
        b.a3[i] = s.a3;
        b.k[i] = s.m1;
    }
    const Past = struct { one: Row = @splat(0), two: Row = @splat(0) };
    inline fn tick(b: *const Bank, p: *Past, x: Row) Row {
        const a1: Row, const a2: Row, const a3: Row, const k: Row = .{ b.a1, b.a2, b.a3, b.k };
        const v3 = x - p.two;
        const v1 = a1 * p.one + a2 * v3;
        const v2 = p.two + a2 * p.one + a3 * v3;
        p.one = v1 + v1 - p.one;
        p.two = v2 + v2 - p.two;
        return k * v1;
    }
};
listen: Bank = .{},
speak: Bank = .{},
heard: [2]Bank.Past = @splat(.{}),
/// For each side and each stage.
said: [2][2]Bank.Past = @splat(@splat(.{})),
levels: Row = @splat(0),
sides: [2][most]f32 = @splat(@splat(0)),
/// What the filters were made for.
made: ?[7]f32 = null,
model: Model = .ten,

// Consonants.
sharp: d.Svf = .{},
blunt: d.Svf = .{},
sharp_setup: d.Svf.Setup,
blunt_setup: d.Svf.Setup,
high: f32 = 0,
low: f32 = 0,
fast: f32,
let: f32,
unvoiced: f32 = 0,
noise: d.Noise = .{},

phases: Osc = blk: {
    var a: [waves]f32 = undefined;
    for (&a, 0..) |*x, i| x.* = @mod(@as(f32, @floatFromInt(i)) * 0.6180339, 1);
    break :blk a;
},
/// How far each goes in a frame, in octaves of hertz, now and soon.
pitches: Osc = @splat(5),
goals: [waves]f32 = @splat(5),
steps: Osc = @splat(0),
gains: [2][waves]f32 = @splat(@splat(0)),
sounding: usize = 0,
sway: f32 = 0,
count: usize = 0,
begun: bool = false,

past: d.Line,
taps: [3]Pair = @splat(both(0)),
moves: [3]Pair = @splat(both(0)),
turn: [2]f32 = .{ 0, 0 },
ensemble: f32 = 0,

curves: *const [studio.Circuit.count]studio.Curve,
stage: ?studio.Stage = null,
color: Color = .clean,
dc: Pair = both(0),
dc_rate: f32,

rate: f32,
sided: bool = false,
carrier: Carrier = .strings,
attack: f32 = 0.05,
release: f32 = 0.01,
sibilance: f32 = 0.4,
wanted: f32 = 0,
hold: bool = false,
glide: f32 = 1,
gain: f32 = 1,
/// Frames between two looks at everything slow.
const pace = 16;

pub fn init(alloc: std.mem.Allocator, rate: f32) !Vox330 {
    return .{
        .rate = rate,
        .curves = studio.curves(),
        .past = try .init(alloc, 0.016 * rate),
        .sharp_setup = .init(.high, 4000, std.math.sqrt1_2, 0, rate),
        .blunt_setup = .init(.low, 1200, std.math.sqrt1_2, 0, rate),
        .fast = d.reach(2, rate),
        .let = d.reach(12, rate),
        .dc_rate = d.corner(10, rate),
    };
}
pub fn deinit(s: *Vox330, alloc: std.mem.Allocator) void {
    s.past.deinit(alloc);
}

pub fn begin(s: *Vox330, p: Reader(info.params), c: *const Clock) void {
    s.sided = c.sided;
    s.carrier = @fromBackingInt(@intCast(p.pick("CARRIER")));
    const model: Model = @fromBackingInt(@intCast(p.pick("MODEL")));
    if (model != s.model) {
        // Another bank begins with empty filters.
        s.heard = @splat(.{});
        s.said = @splat(@splat(.{}));
        s.levels = @splat(0);
        s.model = model;
    }
    const patch: Patch = @fromBackingInt(@intCast(p.pick("PATCH")));
    const want = [7]f32{ p.get("MODEL"), p.get("FORMANT"), p.get("SPREAD"), p.get("PATCH"), p.get("BRIGHT"), 0, 0 };
    if (s.made == null or !std.mem.eql(f32, &s.made.?, &want)) {
        s.made = want;
        s.build(patch, @exp2(p.get("FORMANT") / 12), p.part("SPREAD"), p.part("BRIGHT"));
    }
    s.attack = d.reach(p.get("ATTACK"), s.rate);
    s.release = d.reach(p.get("RELEASE"), s.rate);
    s.sibilance = p.part("SIBILANCE");
    s.wanted = p.part("ENSEMBLE");
    s.hold = p.on("HOLD");
    s.gain = p.gain("OUT DB");
    s.glide = 1 - @exp(-pace * 1000 / (p.get("GLIDE MS") * s.rate));
    const color: Color = @fromBackingInt(@intCast(p.pick("COLOR")));
    if (color != s.color) {
        s.color = color;
        s.stage = null;
        if (color.circuit()) |k| {
            s.stage = .{ .curve = &s.curves[@backingInt(k)] };
            s.stage.?.set(k, 0, s.rate);
        }
    }
    s.tune(p.get("NOTE"), p.pick("CHORD"), c);
}
fn build(s: *Vox330, patch: Patch, shift: f32, spread: f32, bright: f32) void {
    const m = s.model.make();
    const step = std.math.pow(f32, m.high / m.low, 1 / @as(f32, @floatFromInt(m.bands - 1)));
    const q = std.math.clamp(m.q / ((@sqrt(step) - 1 / @sqrt(step)) * 1.45), 1.6, 12);
    // Narrow bands hold less of both sounds, and where two of them meet they take
    // something from each other, unless they are on different sides.
    const lift = @sqrt(@as(f32, @floatFromInt(m.bands))) * 3.6 * (1 - 0.26 * spread);
    s.sides = @splat(@splat(0));
    for (0..most) |i| {
        if (i >= m.bands) {
            s.listen.set(i, 1000, 1, s.rate);
            s.speak.set(i, 1000, 1, s.rate);
            continue;
        }
        const hz = m.low * std.math.pow(f32, step, @floatFromInt(i));
        s.listen.set(i, @min(0.45 * s.rate, hz), q, s.rate);
        const out = m.low * std.math.pow(f32, step, @floatFromInt(patch.from(i, m.bands))) * shift;
        s.speak.set(i, @min(0.45 * s.rate, out), q, s.rate);
        // A band that is moved to where nobody hears it says nothing.
        if (out > @min(18000, 0.44 * s.rate) or out < 30) continue;
        const tilt = std.math.pow(f32, @min(out, 4500) / 900, bright - 0.1);
        // Every other one goes to the other side, as loud as before in sum.
        const angle = (1 + spread * 0.8 * @as(f32, if (i % 2 == 0) -1 else 1)) * std.math.pi / 4.0;
        s.sides[0][i] = lift * tilt * std.math.sqrt2 * @cos(angle);
        s.sides[1][i] = lift * tilt * std.math.sqrt2 * @sin(angle);
    }
}
/// The notes of the carrier.
fn tune(s: *Vox330, note: f32, chord: usize, c: *const Clock) void {
    var notes: [5]f32 = undefined;
    var n: usize = 0;
    const list = chords[@min(chord, chords.len - 1)];
    if (chord == chords.len - 1) if (c.song) |song| {
        // The notes of the chord, from the one on the knob upwards.
        const low: i32 = @intFromFloat(@round(note));
        for (0..12) |up| {
            const key = low + @as(i32, @intCast(up));
            if (n < 4 and song.chord >> @intCast(@mod(key, 12)) & 1 != 0) {
                notes[n] = @floatFromInt(key);
                n += 1;
            }
        }
    };
    for (list) |up| {
        notes[n] = note + up;
        n += 1;
    }
    // Without a chord, each carrier is what it was in its machine.
    const own = n == 0;
    if (own) {
        const usual: []const f32 = switch (s.carrier) {
            .saws => &.{ 0, 7, 12, 19 },
            .pulse => &.{ 0, 12, -12 },
            else => &.{ 0, 12 },
        };
        for (usual) |up| {
            notes[n] = note + up;
            n += 1;
        }
    } else if (s.carrier == .strings and n < 5) {
        notes[n] = notes[0] + 12;
        n += 1;
    }
    const wide: f32 = switch (s.carrier) {
        .strings, .external => 0.06,
        .saws => 0.045,
        else => 0.03,
    };
    s.sounding = n;
    const level = 0.62 / @sqrt(@as(f32, @floatFromInt(n)));
    s.gains = @splat(@splat(0));
    for (0..waves) |i| {
        const k = i / 2;
        const which = if (k < n) notes[k] else notes[0];
        const by: f32 = if (i % 2 == 0) wide else -wide;
        s.goals[i] = (which + by - 69) / 12 + @log2(440.0);
        if (k >= n) continue;
        const near = i % 2 == k % 2;
        s.gains[0][i] = level * @as(f32, if (near) 1 else 0.45);
        s.gains[1][i] = level * @as(f32, if (near) 0.45 else 1);
    }
    if (!s.begun) s.pitches = s.goals;
    s.begun = true;
}
/// Everything slow, for the next frames.
fn slowly(s: *Vox330, cv: f32) void {
    s.sway += 5.4 * pace / s.rate;
    s.sway -= @floor(s.sway);
    s.pitches += (@as(Osc, s.goals) - s.pitches) * @as(Osc, @splat(s.glide));
    const bent = s.pitches + @as(Osc, @splat(cv + 0.006 * @sin(tau * s.sway)));
    const hz = @min(@as(Osc, @splat(0.24 * s.rate)), @max(@as(Osc, @splat(16)), @exp2(bent)));
    s.steps = hz / @as(Osc, @splat(s.rate));
    // Three lines at a third of a turn from each other, on a slow wave and a quick one.
    for (&s.turn, [_]f32{ 0.58, 5.9 }) |*x, speed| {
        x.* += speed * pace / s.rate;
        x.* -= @floor(x.*);
    }
    for (&s.taps, &s.moves, 0..) |*tap, *move, i| {
        const third = @as(f32, @floatFromInt(i)) / 3;
        const a = tau * (s.turn[0] + third);
        const b = tau * (s.turn[1] + third);
        const goal = (both(9) + Pair{ @sin(a), @cos(a) } * both(3) + Pair{ @sin(b), @cos(b) } * both(0.22)) * both(0.001 * s.rate);
        if (tap[0] == 0) tap.* = goal;
        move.* = (goal - tap.*) * both(1.0 / @as(f32, pace));
    }
}
inline fn sung(s: *Vox330) Pair {
    const one: Osc = @splat(1);
    const zero: Osc = @splat(0);
    const step = s.steps;
    var p = s.phases + step;
    p = @select(f32, p >= one, p - one, p);
    s.phases = p;
    // The jump is rounded over two frames, so that no mirror tones are heard.
    const jump = struct {
        inline fn f(at: Osc, by: Osc) Osc {
            const a = at / by - @as(Osc, @splat(1));
            const b = (at - @as(Osc, @splat(1))) / by + @as(Osc, @splat(1));
            const nil: Osc = @splat(0);
            return @select(f32, at < by, a * a, nil) - @select(f32, at > @as(Osc, @splat(1)) - by, b * b, nil);
        }
    }.f;
    var y = p + p - one + jump(p, step);
    if (s.carrier == .pulse) {
        // A pulse is one saw minus another one.
        const width: Osc = @splat(0.38);
        var q = p + one - width;
        q = @select(f32, q >= one, q - one, q);
        y = (y - (q + q - one + jump(q, step)) + zero) * @as(Osc, @splat(0.85));
    }
    return .{ @reduce(.Add, y * @as(Osc, s.gains[0])), @reduce(.Add, y * @as(Osc, s.gains[1])) };
}
pub fn tick(s: *Vox330, in: Pair, side: Pair, cv: f32) Pair {
    if (s.count == 0) s.slowly(cv);
    s.count = (s.count + 1) % pace;
    const voice = 0.5 * (in[0] + in[1]);

    // A consonant has more above 4 kHz than below 1.2, however loud the voice is.
    const h = @abs(s.sharp.tick(&s.sharp_setup, both(voice))[0]);
    const l = @abs(s.blunt.tick(&s.blunt_setup, both(voice))[0]);
    s.high += (h - s.high) * if (h > s.high) s.fast else s.let;
    s.low += (l - s.low) * if (l > s.low) s.fast else s.let;
    const share = s.high / (s.high + s.low + 1e-5);
    const goal = if (s.hold) 0 else std.math.clamp((share - 0.4) * 4, 0, 1) * s.sibilance;
    s.unvoiced += (goal - s.unvoiced) * s.fast;

    const hiss = s.noise.pair();
    var x: Pair = if (s.carrier == .external and s.sided) side else if (s.carrier == .whisper) hiss * both(0.7) else s.sung();
    x += (hiss * both(0.6) - x) * both(s.unvoiced);

    var y = s.listen.tick(&s.heard[0], @splat(voice));
    y = s.listen.tick(&s.heard[1], y);
    if (!s.hold) {
        const level = @abs(y);
        s.levels += (level - s.levels) * @select(f32, level > s.levels, row(s.attack), row(s.release));
    }
    var sum: Pair = undefined;
    inline for (0..2) |ear| {
        var z = s.speak.tick(&s.said[ear][0], @splat(x[ear]));
        z = s.speak.tick(&s.said[ear][1], z);
        sum[ear] = @reduce(.Add, z * s.levels * @as(Row, s.sides[ear]));
    }
    sum *= both(s.gain);

    // The lines always run, so that nothing old is in them when they are turned up.
    s.past.push(sum);
    s.ensemble += (s.wanted - s.ensemble) * s.fast * 0.1;
    for (&s.taps, s.moves) |*tap, move| tap.* += move;
    if (s.ensemble > 0.0005) {
        var wet = both(0);
        for (s.taps) |tap| wet += s.past.apart(tap);
        sum = sum * both(1 - 0.45 * s.ensemble) + wet * both(0.56 * s.ensemble);
    }
    if (s.stage) |*stage| sum = stage.tick(sum * both(1.45)) * both(1.0 / 1.45);
    s.dc += (sum - s.dc) * both(s.dc_rate);
    return sum - s.dc;
}
