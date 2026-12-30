//! Kelpie: takes the voice out of what somebody says and puts another one in. It keeps
//! only how the mouth moves, how loud it is and which note is sung, and speaks again with
//! other cords: clean ones, a buzz, two that growl, or none, which is a whisper. As a chip
//! it does so as the first talking toys did, with few numbers for each 25 ms of speech.
const std = @import("std");
const d = @import("dsp.zig");
const syrinx = @import("syrinx.zig");
const howler = @import("howler.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Kelpie = @This();
const tau = std.math.tau;

pub const Cords = enum {
    clean,
    buzz,
    growl,
    whisper,
    chip,
    pub const names = [_][]const u8{ "Clean", "Buzz", "Growl", "Whisper", "Chip" };
};
pub const Tune = enum {
    sung,
    scale,
    one,
    pub const names = [_][]const u8{ "As sung", "In scale", "One note" };
};
pub const info = Info{
    .name = "Kelpie",
    .what = "Voice disguise",
    .words = "robot whisper monster alien chipmunk giant deep voice changer growl creature speak spell lpc vocal speech ghost witness anonymous",
    .cv = "Pitch",
    .whole = true,
    .mix = 100,
    .params = &.{
        d.choice("CORDS", &Cords.names, 0),
        d.choice("TUNE", &Tune.names, 2),
        d.range("NOTE", 24, 84, 45),
        d.range("SHIFT", -36, 36, 0),
        d.choice("KEY", &syrinx.key_names, 0),
        d.choice("SCALE", &syrinx.scale_names, 1),
        d.tenths("SIZE", -120, 120, 0),
        d.knob("ROUGH", 0),
        d.knob("HISS", 50),
        d.knob("CRISP", 40),
        d.knob("RING", 0),
        d.curved("RING HZ", 10, 2000, 60),
        d.knob("LAZY", 0),
        d.tenths("OUT DB", -240, 240, 0),
    },
};
/// The middle of what is looked at lies so far back.
const ahead = 0.0125;

rate: f32,
past: d.Line,
late: u32,
ear: syrinx.Ear,
listener: howler.Listener = .{},
setup: d.Svf.Setup = .{},
mouth: howler.Mouth,
every: usize,
top: [2]d.Svf = @splat(.{}),
top_setup: d.Svf.Setup,
hiss: [2]d.Svf = @splat(.{}),
hiss_setup: d.Svf.Setup,
soft: Pair = both(0),
soften: f32,
phase: f32 = 0,
rest: f32 = 0,
odd: bool = false,
luck: f32 = 0,
hz: f32 = 110,
key: ?i32 = null,
sung: f32 = 0,
noise: d.Noise = .{},
/// Powers of what came in, at the time of the mouth, and of what the mouth says.
loud: f32 = 0,
said: f32 = 0,
gain: f32 = 0,
wide: f32,
quick: f32,
ring: f32 = 0,
/// For the chip: frames of 25 ms, and numbers 8000 times a second.
wait: usize = 0,
count: f32 = 0,
held: Pair = both(0),
chirp: f32 = 1,
cords: Cords = .clean,
tune: Tune = .one,
note: f32 = 45,
up: f32 = 0,
notes: syrinx.Notes = .{},
size: f32 = 0,
rough: f32 = 0,
breath: f32 = 0,
consonants: f32 = 0,
depth: f32 = 0,
turn: f32 = 0,
lazy: f32 = 0,
level: f32 = 1,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Kelpie {
    const mouth = howler.Mouth.of(rate);
    return .{
        .rate = rate,
        .past = try .init(alloc, ahead * rate + 4),
        .late = lateBy(rate),
        .ear = .init(rate, 65),
        .mouth = mouth,
        .every = mouth.long / 2,
        .top_setup = .init(.low, 0.42 * mouth.speed(rate), std.math.sqrt1_2, 0, rate),
        .hiss_setup = .init(.high, 4500, std.math.sqrt1_2, 0, rate),
        .soften = d.corner(236, rate),
        .wide = d.reach(9, rate),
        .quick = d.reach(3, rate),
    };
}
pub fn deinit(s: *Kelpie, alloc: std.mem.Allocator) void {
    s.past.deinit(alloc);
}
fn lateBy(rate: f32) u32 {
    return @intFromFloat(@round(ahead * rate));
}
pub fn behind(_: Reader(info.params), rate: f32) u32 {
    return lateBy(rate);
}
pub fn dry(s: *const Kelpie, _: Pair) Pair {
    return s.past.tap(s.late);
}
pub fn begin(s: *Kelpie, p: Reader(info.params), c: *const Clock) void {
    s.cords = @fromBackingInt(@intCast(p.pick("CORDS")));
    s.tune = @fromBackingInt(@intCast(p.pick("TUNE")));
    s.note = p.get("NOTE");
    s.up = p.get("SHIFT");
    s.notes = .of(.scale, p.pick("KEY"), p.pick("SCALE"), c);
    s.size = p.get("SIZE") / 12;
    s.rough = p.part("ROUGH");
    s.breath = p.part("HISS");
    s.consonants = p.part("CRISP");
    s.depth = p.part("RING");
    s.turn = p.get("RING HZ") / c.rate;
    s.lazy = p.part("LAZY");
    s.level = p.gain("OUT DB");
    s.setup = .init(.low, 5000 / @max(1, @exp2(s.size)), std.math.sqrt1_2, 0, s.rate);
}
fn pitchOf(s: *Kelpie, cv: f32) f32 {
    const heard = s.ear.hz > 0;
    const from = if (heard) 69 + 12 * @log2(s.ear.hz / 440) else 0;
    var to = s.note;
    if (s.tune != .one) {
        if (!heard) return s.hz;
        to = from;
        if (s.tune == .scale) {
            s.key = s.notes.nearest(from, s.key);
            to = s.notes.pitch(s.key.?);
        }
    }
    return std.math.clamp(440 * @exp2((to + s.up - 69) / 12 + cv), 16, 2000);
}
fn shape(s: *Kelpie) void {
    const chip = s.cords == .chip;
    if (chip) {
        s.wait = (s.wait + 1) % 5;
        if (s.wait != 0) return;
    }
    var k = s.listener.look(@exp2(s.size)) orelse return;
    if (chip) {
        // Few steps for each pipe, and no way between two shapes.
        const steps: howler.Row = @splat(12);
        k = @round(k * steps) / steps;
    } else k += (s.mouth.goal - k) * @as(howler.Row, @splat(0.97 * @sqrt(s.lazy)));
    s.mouth.set(k, if (chip) s.every * 12 else howler.Listener.hop * s.every);
}
pub fn tick(s: *Kelpie, in: Pair, _: Pair, cv: f32) Pair {
    s.past.push(in);
    const voice = 0.5 * (in[0] + in[1]);
    if (s.ear.push(voice)) s.hz = s.pitchOf(cv);
    if (s.listener.push(&s.setup, voice, s.every)) s.shape();
    const x = s.past.tap(s.late);
    const mid = 0.5 * (x[0] + x[1]);
    s.loud += (mid * mid - s.loud) * s.wide;

    // The cords.
    const step = s.hz * (1 + s.luck) / s.rate;
    s.phase += step;
    var pulse = s.rest - step;
    s.rest = 0;
    if (s.phase >= 1) {
        s.phase -= @floor(s.phase);
        s.odd = !s.odd;
        const growl: f32 = if (s.cords == .growl) 1 else 0;
        const wild = @min(1, s.rough + 0.35 * growl);
        s.luck = s.noise.next() * 0.09 * wild;
        // Every other wave is weaker, so a second voice an octave below is heard.
        const strong = if (s.odd) 1 - @max(0.65 * growl, 0.5 * s.rough) else 1;
        s.rest = strong * @as(f32, 1 - @min(1, s.phase / step));
        pulse += strong - s.rest;
        s.chirp = 0;
    }
    const n = s.noise.next();
    // All of them are about as loud as noise.
    const tall = @sqrt(1 / @max(1e-5, step)) * 0.58;
    var air: f32 = if (s.ear.hz > 0) 0 else 1;
    var tone = pulse * tall;
    switch (s.cords) {
        .clean => {},
        .buzz => tone = (if (s.phase < 0.14) @as(f32, 1.5) else -0.24) + 0.4 * tone,
        .growl => tone += n * 0.5 * (1 - s.phase),
        .whisper => air = 1,
        .chip => {
            // A short chirp takes the place of the pulse, for the small loudspeaker.
            s.chirp += 1 / s.rate;
            const t = s.chirp * 1000;
            tone = if (t < 5) @sin(tau * (0.35 * t + 0.22 * t * t)) * @exp(-t * 0.5) * 1.6 else 0;
        },
    }
    s.sung += (1 - air - s.sung) * s.quick;
    const hissing: f32 = if (s.cords == .whisper) 1 else s.breath * 2;
    var y = both(tone * s.sung + n * (1 - s.sung) * hissing * 0.9 + n * s.rough * 0.3);
    // The cords give less of the highs than the pulses have.
    s.soft += (y - s.soft) * both(s.soften);
    y = if (s.cords == .chip) y * both(0.3) else s.soft * both(4) + y * both(0.04);
    y = s.top[0].tick(&s.top_setup, y);
    y = s.mouth.tick(y);
    y = s.top[1].tick(&s.top_setup, y);
    // As loud as the voice was.
    s.said += (y[0] * y[0] - s.said) * s.wide;
    const wish = @min(30, @sqrt(s.loud / (s.said + 1e-9)));
    s.gain += (wish - s.gain) * s.quick;
    y *= both(s.gain * @min(1, s.loud * 1e8));
    if (s.cords == .chip) {
        s.count += @min(1, 8000 / s.rate);
        if (s.count >= 1) {
            s.count -= 1;
            s.held = @round(y * both(128)) / both(128);
        }
        y = s.held;
    }
    if (s.depth > 0) {
        s.ring += s.turn;
        s.ring -= @floor(s.ring);
        y *= both(1 - s.depth + s.depth * 1.4 * @sin(tau * s.ring));
    }
    var high = x;
    for (&s.hiss) |*f| high = f.tick(&s.hiss_setup, high);
    return (y + high * both(s.consonants * (1 - s.sung) * 2)) * both(s.level);
}
