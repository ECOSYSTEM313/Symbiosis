//! Gossamer: strings that are plucked, struck by a hammer or bowed. Two waves run
//! along each of them, one to the bridge and back, one to the other end and back,
//! and meet where it is touched. There the push of the hammer and the grip of the
//! bow are solved for together with the string they move, so that each feels the
//! other. A stiff string lets its high tones run faster, which spreads them, as in
//! a piano. Up to three strings share a key and a bridge. Together they die away
//! soon, and what is left when they fall out of step rings on.
const std = @import("std");
const m = @import("math.zig");
const Pair = m.Pair;
const Strand = @This();

pub const most = 3;
const size = 8192;
/// The lowest string that fits at 192 kHz.
const lowest = 24;
const turns = 4;
/// So many turns of a bowed string are led.
const led = 14;
pub const With = enum { finger, hammer, bow };
pub const with_names = [_][]const u8{ "Finger", "Hammer", "Bow" };
pub const Pickup = enum { bridge, magnet };
pub const Body = enum { none, guitar, violin, cello, soundboard, banjo };
pub const body_names = [_][]const u8{ "None", "Guitar", "Violin", "Cello", "Soundboard", "Banjo" };

pub const Params = struct {
    with: With = .finger,
    /// From a soft fingertip to a pick, from felt to wood, or how hard the bow is
    /// pressed, 0 to 1.
    hard: f32 = 0.5,
    /// How heavy the hammer is, or how fast the bow moves.
    weight: f32 = 0.5,
    /// Where it is touched, from the bridge, at 0, to the middle.
    place: f32 = 0.3,
    strings: u8 = 1,
    /// How far they are apart in pitch, 0 to 1 for up to 12 cents.
    split: f32 = 0.2,
    /// How far the bridge gives way.
    bridge: f32 = 0.3,
    /// Seconds until the lowest tone is a thousandth of what it was, at middle C.
    ring: f32 = 4,
    /// How much sooner the treble is gone.
    damp: f32 = 0.4,
    stiff: f32 = 0.2,
    /// Seconds until a key that is let go is silent. Nothing for never.
    release: f32 = 0.15,
    pickup: Pickup = .bridge,
    /// Where the magnet stands, from the bridge to the middle.
    at: f32 = 0.3,
    body: Body = .none,
    wood: f32 = 0.5,
    spread: f32 = 0.3,
};

/// The tones of a body: how high, how sharp, how loud.
const Tone = struct { hz: f32, q: f32, level: f32 };
fn tones(b: Body) []const Tone {
    return switch (b) {
        .none => &.{},
        .guitar => &.{ .{ .hz = 98, .q = 9, .level = 1 }, .{ .hz = 204, .q = 12, .level = 1.1 }, .{ .hz = 274, .q = 14, .level = 0.6 }, .{ .hz = 395, .q = 14, .level = 0.7 }, .{ .hz = 560, .q = 16, .level = 0.5 }, .{ .hz = 1150, .q = 6, .level = 0.4 } },
        .violin => &.{ .{ .hz = 275, .q = 12, .level = 1 }, .{ .hz = 460, .q = 16, .level = 1 }, .{ .hz = 550, .q = 16, .level = 0.9 }, .{ .hz = 900, .q = 8, .level = 0.6 }, .{ .hz = 1500, .q = 6, .level = 0.5 }, .{ .hz = 2700, .q = 2.5, .level = 0.9 } },
        .cello => &.{ .{ .hz = 96, .q = 12, .level = 1 }, .{ .hz = 176, .q = 14, .level = 1 }, .{ .hz = 222, .q = 14, .level = 0.9 }, .{ .hz = 420, .q = 8, .level = 0.6 }, .{ .hz = 850, .q = 5, .level = 0.6 }, .{ .hz = 1700, .q = 2.5, .level = 0.8 } },
        .soundboard => &.{ .{ .hz = 62, .q = 5, .level = 0.7 }, .{ .hz = 105, .q = 6, .level = 0.8 }, .{ .hz = 180, .q = 6, .level = 0.7 }, .{ .hz = 340, .q = 4, .level = 0.6 }, .{ .hz = 760, .q = 2.5, .level = 0.5 }, .{ .hz = 1800, .q = 1.5, .level = 0.4 } },
        .banjo => &.{ .{ .hz = 285, .q = 8, .level = 0.9 }, .{ .hz = 455, .q = 8, .level = 1.2 }, .{ .hz = 610, .q = 9, .level = 1 }, .{ .hz = 980, .q = 7, .level = 0.9 }, .{ .hz = 1650, .q = 5, .level = 0.7 }, .{ .hz = 3100, .q = 3, .level = 0.6 } },
    };
}
const parts = 6;

/// One string. What runs to the bridge and to the other end, both as speeds.
const Line = struct {
    near: [size]f32 = @splat(0),
    far: [size]f32 = @splat(0),
    low: f32 = 0,
    ins: [turns]f32 = @splat(0),
    outs: [turns]f32 = @splat(0),
    /// How many frames both ways take.
    short: usize = 10,
    long: f32 = 100,
    /// Its length for a string that is not split off.
    by: f32 = 1,
    lets: f32 = 0,
};
strings: [most]Line = @splat(.{}),
at: usize = 0,
count: u8 = 1,
keep: f32 = 0,
/// How far the four allpasses turn, and how late they are for the lowest tone.
turn: f32 = 0,
late: f32 = 0,
share: f32 = 0,
period: f32 = 0,
known: f32 = 0,
struck: f32 = 0,
rate: f32 = 0,
made: ?Params = null,
down: bool = false,
awake: bool = false,
strength: f32 = 0,
/// Frames since the key went down.
age: u32 = 0,
/// The hammer: how deep its felt is pressed, how fast it is, and what it is made of.
deep: f32 = 0,
speed: f32 = 0,
heavy: f32 = 1,
stiff: f32 = 0,
flying: bool = false,
rise: f32 = 1,
/// The bow: how far it is down, and whether it holds the string.
press: f32 = 0,
sticks: bool = false,
grain: f32 = 0,
seed: u32 = 0x51f15e,
body: [parts][2]f32 = @splat(@splat(0)),
turning: [parts][3]f32 = @splat(@splat(0)),
/// What was heard last, and what is left of a note that was cut off.
last: Pair = @splat(0),
tail: Pair = @splat(0),
quiet: u32 = 0,

/// How late the lowpass and one allpass are for a tone of so many turns per frame.
fn lateLow(keep: f32, w: f32) f32 {
    return std.math.atan2(keep * @sin(w), 1 - keep * @cos(w)) / w;
}
fn lateTurn(a: f32, w: f32) f32 {
    return 1 + 2 * std.math.atan2(a * @sin(w), 1 - a * @cos(w)) / w;
}
/// How much higher than n times the lowest tone the n-th one lies, for a stiffness.
pub fn stretch(stiff: f32, hz: f32, n: f32) f32 {
    if (stiff <= 0) return 1;
    const b = 0.00003 * std.math.pow(f32, 300, stiff) * m.clamp(hz / 261.6, 0.2, 6);
    return @sqrt((1 + b * n * n) / (1 + b));
}
/// The allpass that bends the tenth tone, or the highest that there is room for, to
/// where the stiffness puts it.
fn disperse(stiff: f32, hz: f32, rate: f32) f32 {
    if (stiff <= 0) return 0;
    const period = rate / hz;
    const n = @floor(m.clamp(0.3 * rate / hz, 2, 10));
    const by = stretch(stiff, hz, n);
    const w = std.math.tau / period;
    const goal = period * (1 - 1 / by) / turns;
    var low: f32 = 0;
    var high: f32 = 0.97;
    for (0..16) |_| {
        const a = (low + high) / 2;
        const room = turns * lateTurn(a, w) < 0.4 * period;
        if (room and lateTurn(a, w) - lateTurn(a, w * n * by) < goal) low = a else high = a;
    }
    return low;
}
fn tune(v: *Strand, p: *const Params, wanted: f32, rate: f32) void {
    const hz = m.clamp(wanted, lowest, 0.12 * rate);
    const same = if (v.made) |*was| v.rate == rate and std.meta.eql(was.*, p.*) else false;
    if (same and v.known == hz) return;
    // A hand that sways moves the pitch in every frame, but not the rest of it.
    if (same and v.age & 63 != 0 and @abs(hz / v.struck - 1) < 0.03) {
        v.known = hz;
        v.period = rate / hz;
        return v.stretched(p);
    }
    v.made = p.*;
    v.known = hz;
    v.rate = rate;
    v.count = @min(most, @max(1, p.strings));
    const w = std.math.tau * hz / rate;
    const period = rate / hz;
    v.period = period;
    if (!same or @abs(hz / @max(1, v.struck) - 1) > 0.03) {
        v.struck = hz;
        // Under a bow only thin strings are any good.
        v.turn = disperse(if (p.with == .bow) 0.4 * p.stiff else p.stiff, hz, rate);
        // The treble goes sooner, by the same per second on every string.
        const extra = 0.6 * std.math.pow(f32, 150, p.damp) / hz;
        const reference = std.math.tau * 3000 / rate;
        const q = 2 * extra / (reference * reference);
        v.keep = @min(0.92, (1 + 2 * q - @sqrt(1 + 4 * q)) / (2 * q));
        // Bow and finger both lie on the string and round off the corner that runs
        // along it, as wide for its length on every string.
        if (p.with == .bow) v.keep = @max(v.keep, @exp(-std.math.tau * @min(@max(1800, 10 * hz), 0.45 * rate) / rate));
        for (tones(p.body), v.turning[0..tones(p.body).len]) |t, *c| {
            const a = std.math.tau * @min(t.hz, 0.4 * rate) / rate;
            const r = @exp(-0.5 * a / t.q);
            // As loud as it says where it is loudest.
            const re = 1 - r * @cos(2 * a);
            const im = r * @sin(2 * a);
            c.* = .{ 2 * r * @cos(a), -r * r, (1 - r) * @sqrt(re * re + im * im) * t.level };
        }
    }
    const here = (1 - v.keep) / @sqrt(1 - 2 * v.keep * @cos(w) + v.keep * v.keep);
    var time = @max(0.02, p.ring * std.math.pow(f32, 261.6 / hz, 0.5));
    if (p.with == .bow) time = @min(time, 1);
    if (!v.down and p.release > 0) time = 1 / (1 / time + 1 / @max(0.004, p.release));
    const lets = @min(0.99999, @exp(-6.9078 / (hz * time)) / here);
    const many: f32 = m.fl(v.count);
    // Strings in step lose some 20 dB a second more by a bridge that gives way.
    v.share = @min(0.3, 9 * p.bridge * p.bridge / hz) / many;
    const late = lateLow(v.keep, w) + if (v.turn > 0) turns * lateTurn(v.turn, w) else 0;
    const beta = place(p);
    for (v.strings[0..v.count], 0..) |*s, i| {
        const off = if (v.count == 1) 0 else (2 * m.fl(i) / (many - 1) - 1) * p.split * 6 + if (i == 1 and v.count == 3) p.split * 1.7 else 0;
        s.by = @exp2(-off / 1200);
        s.short = @intFromFloat(@max(1, @round(beta * period)));
        s.lets = lets;
    }
    v.late = late;
    v.stretched(p);
}
/// How far the waves run for this pitch.
fn stretched(v: *Strand, p: *const Params) void {
    for (v.strings[0..v.count]) |*s| {
        // A bowed string comes round a little too soon.
        const more = if (p.with == .bow) 0.003 * v.period + 0.1 else 0;
        s.long = @max(2, v.period * s.by + more - v.late - m.fl(s.short));
    }
}
fn place(p: *const Params) f32 {
    return 0.03 + 0.47 * p.place;
}
pub fn strike(v: *Strand, p: *const Params, wanted: f32, strength: f32, rate: f32) void {
    const hz = m.clamp(wanted, lowest, 0.12 * rate);
    // Another note is another string. What is cut off fades within a moment.
    if (v.awake and @abs(hz / v.known - 1) > 0.02) {
        v.tail = v.last;
        v.clear();
    }
    v.down = true;
    v.awake = true;
    v.made = null;
    v.tune(p, hz, rate);
    v.quiet = 0;
    v.age = 0;
    v.strength = m.clamp(strength, 0.03, 1);
    v.flying = p.with != .bow;
    const many = m.fl(v.count);
    switch (p.with) {
        .finger => v.rise = @max(2, 0.003 * std.math.pow(f32, 0.03, p.hard) * rate * @min(1, @sqrt(261.6 / hz))),
        .hammer => {
            // From 5 thousandths of a second for felt to 0.25 for wood, for a full
            // stroke on a middle C.
            const time = @max(4, 0.005 * std.math.pow(f32, 0.05, p.hard) * @sqrt(261.6 / hz) * rate);
            v.heavy = (0.08 + 1.2 * p.weight * p.weight) * v.period * 0.25 * many;
            const give = time / 2.9;
            v.stiff = v.heavy * 1.75 / (give * give * give * @sqrt(give));
            v.deep = 0;
            v.speed = v.strength;
        },
        .bow => {},
    }
}
pub fn release(v: *Strand) void {
    if (!v.down) return;
    v.down = false;
    v.made = null;
}
fn clear(v: *Strand) void {
    const long = @min(size, @as(usize, @intFromFloat(v.period)) + 8);
    for (&v.strings) |*s| {
        // Only what is ever read again.
        for (0..long) |i| {
            s.near[(v.at -% i) & (size - 1)] = 0;
            s.far[(v.at -% i) & (size - 1)] = 0;
        }
        s.low = 0;
        s.ins = @splat(0);
        s.outs = @splat(0);
    }
    v.body = @splat(@splat(0));
    v.press = 0;
    v.sticks = false;
}
fn read(line: *const [size]f32, at: usize, frames: f32) f32 {
    const whole: usize = @intFromFloat(frames);
    const t = frames - m.fl(whole);
    const a = line[(at -% whole +% 1) & (size - 1)];
    const b = line[(at -% whole) & (size - 1)];
    const c = line[(at -% whole -% 1) & (size - 1)];
    const e = line[(at -% whole -% 2) & (size - 1)];
    const u = t * (t - 1);
    const w = (t + 1) * (t - 2);
    return (e * (t + 1) - a * (t - 2)) * u / 6 + (b * (t - 1) - c * t) * w / 2;
}
/// The push of the felt on a string that would move at `free` by itself, and what
/// it does to the hammer. Both are where they will be at the end of the frame, so
/// nothing is won by it.
fn hammer(v: *Strand, free: f32, gives: f32) f32 {
    const goal = v.deep + v.speed - free;
    if (goal <= 0) {
        v.deep = goal;
        if (v.age > 2 and v.speed < free) v.flying = false;
        return 0;
    }
    const k = (1 / v.heavy + gives) * v.stiff;
    var x = @min(goal, std.math.pow(f32, goal / k, 0.4));
    for (0..4) |_| {
        const root = @sqrt(x);
        x -= (x - goal + k * x * x * root) / (1 + 2.5 * k * x * root);
        x = @max(0, x);
    }
    const push = v.stiff * x * x * @sqrt(x);
    v.speed -= push / v.heavy;
    v.deep = x;
    return push;
}
/// The pull of a bow that is `ahead` of the string. It holds the string up to
/// `holds`, and once that slips, it drags less the faster it does, so that the
/// string only is caught again when it comes back. Both ways are solved exactly.
fn drag(v: *Strand, ahead: f32, holds: f32, wide: f32) f32 {
    const by = @abs(ahead);
    const slides = 0.3 * holds;
    if (v.sticks and by <= holds) return ahead;
    const a = by - slides;
    const b = (holds - slides) * wide;
    const under = (wide + a) * (wide + a) - 4 * b;
    if (under >= 0) {
        const slip = 0.5 * (a - wide + @sqrt(under));
        if (slip > 0) {
            v.sticks = false;
            return std.math.copysign(by - slip, ahead);
        }
    }
    v.sticks = true;
    return std.math.copysign(@min(by, holds), ahead);
}

pub fn tick(v: *Strand, p: *const Params, wanted: f32, bright: f32, rate: f32) Pair {
    if (!v.awake) return @splat(0);
    v.tune(p, wanted, rate);
    const n = v.count;
    var ups: [most]f32 = undefined;
    var downs: [most]f32 = undefined;
    var sum: f32 = 0;
    for (v.strings[0..n], ups[0..n], downs[0..n]) |*s, *up, *back| {
        // What was written last is a frame old already.
        up.* = -read(&s.far, v.at, s.long - 1);
        s.low += (s.near[(v.at +% 1 -% s.short) & (size - 1)] - s.low) * (1 - v.keep);
        var x = s.low;
        if (v.turn > 0) for (&s.ins, &s.outs) |*in, *out| {
            const y = in.* + v.turn * (out.* - x);
            in.* = x;
            out.* = y;
            x = y;
        };
        back.* = x * s.lets;
        sum += back.*;
    }
    // The bridge gives way to all of them at once.
    const moves = v.share * sum;
    var free: f32 = 0;
    for (ups[0..n], downs[0..n]) |up, *back| {
        back.* = moves - back.*;
        free += up + back.*;
    }
    free /= m.fl(n);
    var push: f32 = 0;
    var alone = false;
    switch (p.with) {
        .finger => if (v.flying) {
            // Letting go of a string that was held aside is the same as pushing it,
            // and then less and less.
            const age = m.fl(v.age);
            const hold = 2.5 * v.period;
            const shape = if (age < v.rise) 0.5 - 0.5 * @cos(std.math.pi * age / v.rise) else @exp(-(age - v.rise) / hold);
            push = 0.6 * v.strength * shape * m.fl(n);
            if (age > v.rise + 9 * hold) v.flying = false;
        },
        .hammer => if (v.flying) {
            push = v.hammer(free, 1 / m.fl(n));
        },
        .bow => {
            const goal: f32 = if (v.down) 1 else 0;
            v.press += (goal - v.press) * (1 - @exp(-1 / (0.025 * rate)));
            if (v.press > 0.002) {
                alone = true;
                v.grain += (m.bipolar(&v.seed) - v.grain) * 0.3;
                const beta = place(p);
                const full = (0.04 + 0.12 * p.weight) * (0.35 + 0.65 * v.strength);
                const pace = full * v.press;
                // What it takes to hold the string goes with how fast the string
                // comes back, which is more the nearer the bridge it is.
                const hard = m.clamp(p.hard + 0.5 * bright, 0, 1);
                const holds = (0.35 + 1.5 * hard * hard) * full / beta * v.press * (1 + 0.03 * v.grain);
                push = v.drag(pace * (1 + 0.02 * v.grain) - ups[0] - downs[0], holds, m.clamp(v.known / 75, 1.5, 4) * holds);
                // A good player begins every stroke so that the string slips once in
                // a turn. For the first few turns it is led that way, and less and
                // less, until it does so by itself.
                const turned = m.fl(v.age) / v.period;
                if (turned < led and v.down) {
                    const slips = turned - @floor(turned) < beta;
                    const wants = if (slips) -pace * (1 - beta) / beta else pace;
                    push += (wants - ups[0] - downs[0] - push) * (1 - turned / led);
                    v.sticks = !slips;
                }
            }
        },
    }
    v.age +|= 1;
    v.at = (v.at + 1) & (size - 1);
    var out: Pair = @splat(0);
    var energy: f32 = 0;
    for (v.strings[0..n], ups[0..n], downs[0..n], 0..) |*s, up, back, i| {
        const kick = if (alone) (if (i == 0) push else 0) else push / m.fl(n);
        s.near[v.at] = m.clamp(up + kick, -20, 20);
        s.far[v.at] = m.clamp(back + kick, -20, 20);
        const x = switch (p.pickup) {
            .bridge => s.low,
            .magnet => blk: {
                const where = 0.03 + 0.47 * p.at;
                const from = place(p);
                const line = if (where < from) &s.near else &s.far;
                const all = if (where < from) m.fl(s.short) else s.long;
                const away = m.clamp(@abs(where - from) * 0.5 * v.period, 0, 0.49 * all);
                const one: usize = @intFromFloat(away);
                const two: usize = @intFromFloat(all - away);
                break :blk 0.7 * (line[(v.at -% one) & (size - 1)] - line[(v.at -% two) & (size - 1)]);
            },
        };
        const aside = if (n == 1) 0 else p.spread * (2 * m.fl(i) / m.fl(n - 1) - 1);
        out += @as(Pair, .{ @min(1, 1 - aside), @min(1, 1 + aside) }) * @as(Pair, @splat(x));
        energy += @abs(up) + @abs(back);
    }
    // The nearer the bridge a string is bowed, the wider it swings.
    out *= @splat(switch (p.with) {
        .bow => 5.5 * place(p) / (0.3 + 0.7 * p.weight),
        .finger => 1.6 / @sqrt(m.fl(n)),
        .hammer => 1.2 / @sqrt(m.fl(n)),
    });
    if (p.body != .none) {
        const mono = 0.5 * (out[0] + out[1]);
        var sung: f32 = 0;
        for (v.body[0..parts], v.turning[0..parts]) |*b, c| {
            const y = c[2] * mono + c[0] * b[0] + c[1] * b[1];
            b[1] = b[0];
            b[0] = y;
            sung += y;
        }
        out = out * @as(Pair, @splat(1 - 0.55 * p.wood)) + @as(Pair, @splat(1.5 * p.wood * sung));
    }
    v.quiet = if (energy < 0.00002) v.quiet + 1 else 0;
    if (m.fl(v.quiet) > 2 * v.period and !v.flying and !(p.with == .bow and v.down)) {
        v.awake = false;
        v.clear();
    }
    v.tail *= @splat(@exp(-1 / (0.0015 * rate)));
    out += v.tail;
    v.last = out;
    return @max(@as(Pair, @splat(-6)), @min(@as(Pair, @splat(6)), out));
}
