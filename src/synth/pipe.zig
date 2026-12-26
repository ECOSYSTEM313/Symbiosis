//! Bulrush: a pipe that is blown, with a reed, with lips, or with a jet of air
//! across a hole. The breath opens and shuts the reed, the wave that comes back
//! from the far end does the same, and between the two the pipe begins to sound by
//! itself. A reed on a straight pipe gives the odd tones of a clarinet, on a cone
//! all of them, as in a saxophone. Lips swing by themselves too. Played loud, the
//! wave gets steeper on its way, which makes brass blare. Whoever plays it listens
//! and stays in tune.
const std = @import("std");
const m = @import("math.zig");
const Pair = m.Pair;
const Pipe = @This();

const size = 8192;
const lowest = 26;
pub const Blown = enum { reed, lips, jet };
pub const blown_names = [_][]const u8{ "Reed", "Lips", "Air jet" };
pub const Bore = enum { straight, cone };
pub const bore_names = [_][]const u8{ "Straight", "Cone" };

pub const Params = struct {
    blown: Blown = .reed,
    bore: Bore = .straight,
    /// How hard it is blown, and how tightly the mouth holds it, 0 to 1.
    breath: f32 = 0.5,
    mouth: f32 = 0.5,
    /// The hiss of the breath.
    air: f32 = 0.2,
    /// From a dull end to a bright one.
    bell: f32 = 0.5,
    blare: f32 = 0,
    /// Seconds until the breath is there, and until it is gone.
    attack: f32 = 0.03,
    release: f32 = 0.08,
    /// How far the breath sways, and how often in a second.
    sway: f32 = 0.15,
    sway_hz: f32 = 5,
    spread: f32 = 0,
};

/// What runs down the pipe, and for a cone also what runs into its tip.
line: [size]f32 = @splat(0),
tip: [size]f32 = @splat(0),
at: usize = 0,
low: f32 = 0,
tip_low: f32 = 0,
/// How far the reed lets the breath press it, as the root of that.
root: f32 = 0,
lip: f32 = 0,
lip_speed: f32 = 0,
jet: [size / 2]f32 = @splat(0),
steady: f32 = 0,
jet_low: f32 = 0,
hiss: f32 = 0,
seed: u32 = 0x3d19a7,
breath: f32 = 0,
strength: f32 = 0,
down: bool = false,
awake: bool = false,
quiet: u32 = 0,
phase: f32 = 0,
age: u32 = 0,
/// The ear of the player: the tone alone, when it last went up through nothing, and
/// how much longer the pipe is made to be in tune.
ear: [4]f32 = @splat(0),
since: f32 = 0,
cycles: u32 = 0,
span: f32 = 0,
bends: f32 = 1,
known: f32 = 0,
/// What the last settings came to: how fast the breath goes and comes, how slowly
/// the jet follows and how late, and how fast standing air is forgotten.
made: [4]f32 = @splat(-1),
reach: [2]f32 = @splat(0),
soft: f32 = 0,
slow: f32 = 0,
creep: f32 = 0,
keep: f32 = 0,
late: f32 = 0,

pub fn start(v: *Pipe, strength: f32) void {
    if (!v.awake) {
        v.bends = 1;
        v.root = 0;
        v.lip = 0;
        v.lip_speed = 0;
    }
    v.down = true;
    v.awake = true;
    v.quiet = 0;
    v.age = 0;
    v.strength = m.clamp(strength, 0.05, 1);
    v.cycles = 0;
}
pub fn release(v: *Pipe) void {
    v.down = false;
}
/// A curve that bends as tanh does, and is reached sooner.
fn bow(x: f32) f32 {
    const y = m.clamp(x, -3, 3);
    return y * (27 + y * y) / (27 + 9 * y * y);
}
fn read(line: []const f32, at: usize, frames: f32) f32 {
    const mask = line.len - 1;
    const whole: usize = @intFromFloat(frames);
    const t = frames - m.fl(whole);
    const a = line[(at -% whole +% 1) & mask];
    const b = line[(at -% whole) & mask];
    const c = line[(at -% whole -% 1) & mask];
    const e = line[(at -% whole -% 2) & mask];
    const u = t * (t - 1);
    const w = (t + 1) * (t - 2);
    return (e * (t + 1) - a * (t - 2)) * u / 6 + (b * (t - 1) - c * t) * w / 2;
}
/// What flows past a reed, if `free` presses on it while nothing flows. It shuts
/// where the pressure is 1, and lets the more through the wider it stands and the
/// harder it is blown. The flow lowers the pressure that drives it, so both are
/// solved for at once.
fn flow(v: *Pipe, free: f32, lets: f32) f32 {
    if (free >= 1) {
        v.root = 1;
        return 0;
    }
    const inward = free >= 0;
    const h = @abs(free);
    var x = m.clamp(v.root, 0, 1.5);
    for (0..5) |_| {
        const wide = if (inward) 1 - x * x else 1 + x * x;
        const slope = 2 * x + lets * if (inward) 1 - 3 * x * x else 1 + 3 * x * x;
        x -= (x * x + lets * wide * x - h) / @max(0.05, slope);
        x = m.clamp(x, 0, 1.5);
    }
    v.root = x;
    const wide = if (inward) 1 - x * x else 1 + x * x;
    return std.math.copysign(lets * wide * x, free);
}

pub fn tick(v: *Pipe, p: *const Params, wanted: f32, mod: f32, rate: f32) Pair {
    if (!v.awake) return @splat(0);
    const hz = m.clamp(wanted, lowest, 0.09 * rate);
    if (hz != v.known or p.bell != v.made[0] or p.attack != v.made[1] or p.release != v.made[2] or rate != v.made[3]) {
        v.made = .{ p.bell, p.attack, p.release, rate };
        for (&v.reach, [_]f32{ p.release, p.attack }) |*r, time| r.* = 1 - @exp(-2.5 / (@max(0.002, time) * rate));
        // The far end sends back less of the treble, and that a little late.
        const cut = @max(3 * hz, 500 * std.math.pow(f32, 24, p.bell));
        v.keep = @exp(-std.math.tau * @min(cut, 0.4 * rate) / rate);
        const w = std.math.tau * hz / rate;
        v.late = std.math.atan2(v.keep * @sin(w), 1 - v.keep * @cos(w)) / w;
        v.soft = @exp(-std.math.tau * @min(1.5 * hz, 0.4 * rate) / rate);
        v.slow = std.math.atan2(v.soft * @sin(w), 1 - v.soft * @cos(w)) / w;
        v.creep = 1 - @exp(-std.math.tau * 0.1 * hz / rate);
        if (@abs(hz / @max(1, v.known) - 1) > 0.03) v.cycles = 0;
        v.known = hz;
    }
    const goal: f32 = if (v.down) 1 else 0;
    v.breath += (goal - v.breath) * v.reach[@intFromBool(v.down)];
    v.age +|= 1;
    v.phase += p.sway_hz / rate;
    if (v.phase >= 1) v.phase -= 1;
    // The breath only begins to sway after a while.
    const settled = m.clamp(m.fl(v.age) / rate * 2.5 - 0.4, 0, 1);
    const sway = 1 + 0.18 * p.sway * settled * @sin(std.math.tau * v.phase);
    v.hiss += (m.bipolar(&v.seed) - v.hiss) * 0.45;
    const blown = m.clamp(p.breath + 0.5 * mod, 0, 1) * (0.35 + 0.65 * v.strength);
    const period = rate / hz * v.bends;
    var heard: f32 = 0;
    v.at = (v.at + 1) & (size - 1);
    switch (p.blown) {
        .reed, .lips => {
            const press = v.breath * sway * (1 + 0.12 * p.air * v.hiss) * if (p.blown == .lips) 0.25 + 0.65 * blown else if (p.bore == .cone) 0.4 + 0.28 * blown else 0.4 + 0.5 * blown;
            const cone = p.bore == .cone or p.blown == .lips;
            const share: f32 = if (!cone) 0 else if (p.blown == .lips) 0.08 else 0.26;
            const long = (if (cone) period * (1 - share) else period * 0.5) - v.late;
            const last = v.line[(v.at -% @as(usize, @intFromFloat(@max(1, long)))) & (size - 1)];
            // Loud waves run faster than soft ones.
            const drift = p.blare * 0.02 * long * m.clamp(last, -1.5, 1.5) * blown;
            const y = read(&v.line, v.at, m.clamp(long - drift, 1.5, size - 4));
            v.low += (y - v.low) * (1 - v.keep);
            const back = -0.985 * v.low;
            var into: f32 = 0;
            if (cone) {
                v.tip_low += (read(&v.tip, v.at, @max(1.5, period * share - 0.35)) - v.tip_low) * 0.8;
                into = -0.985 * v.tip_low;
            }
            const free = press - if (cone) back + into else 2 * back;
            const half: f32 = if (cone) 0.5 else 1;
            const u = if (p.blown == .reed) v.flow(free, (0.75 - 0.42 * p.mouth) * half) else blk: {
                // The lips are a weight on a spring, pushed open by the breath.
                const w = std.math.tau * hz * (0.98 + 0.12 * p.mouth) / rate;
                // Whoever plays it makes them swing for the first few turns.
                const turned = m.fl(v.age) * hz / rate;
                const buzz = if (v.down and turned < 12) 0.6 * (1 - turned / 12) * @sin(std.math.tau * turned) else 0;
                const push = m.clamp(free, -2, 2) + buzz;
                v.lip_speed += w * w * (0.05 + 0.9 * push - v.lip) - 0.24 * w * v.lip_speed;
                v.lip += v.lip_speed;
                v.lip = m.clamp(v.lip, -2, 3);
                const wide = 1.3 * half * @max(0, v.lip);
                const x = 0.5 * (@sqrt(wide * wide + 4 * @abs(free)) - wide);
                break :blk std.math.copysign(wide * x, free);
            };
            const pressure = (if (cone) back + into else 2 * back) + u;
            const out = if (cone) pressure - back else back + u;
            v.line[v.at] = m.clamp(out, -4, 4);
            if (cone) v.tip[v.at] = m.clamp(pressure - into, -4, 4);
            // What does not come back has left the pipe.
            heard = 1.5 * (y - v.low) + 0.35 * v.low;
        },
        .jet => {
            // After Perry Cook. The jet takes a while to cross the hole, and what
            // the pipe sends back bends it to one side of the edge or the other.
            const press = v.breath * sway * (1 + 0.35 * p.air * v.hiss);
            const y = read(&v.line, v.at, m.clamp(period * (if (p.bore == .straight) @as(f32, 1) else 0.5) - v.late, 1.5, size - 4));
            v.low += (y - v.low) * (1 - v.keep);
            const back = if (p.bore == .straight) v.low else -v.low;
            v.steady += (back - v.steady) * v.creep;
            const swing = back - v.steady;
            const mask = v.jet.len - 1;
            // A wide jet follows the slow tones only.
            v.jet_low += (-swing - v.jet_low) * (1 - v.soft);
            v.jet[v.at & mask] = v.jet_low;
            const cross = m.clamp(period * (0.56 - 0.12 * p.mouth) - v.slow, 1.5, size / 2 - 4);
            const aside = read(&v.jet, v.at & mask, cross);
            // A note begins with a puff.
            const turns = 0.25 * m.fl(v.age) * hz / rate;
            const puff = if (turns < 9) 1 + 1.5 * @exp(-turns) else 1;
            const drive = (0.35 + 0.5 * blown) * press * puff;
            // How far beside the edge it is blown makes the second tone.
            const beside = 0.3 + 0.6 * p.mouth;
            const x = bow(4 * aside + beside + 0.5 * p.air * v.hiss) - bow(beside);
            v.line[v.at] = m.clamp(0.74 * swing + drive * 0.6 * x + 0.02 * p.air * v.hiss * press, -4, 4);
            heard = 0.55 * swing + 0.6 * (y - v.low);
        },
    }
    v.listen(hz, if (p.blown == .jet) v.line[v.at] else v.low, rate);
    if (@abs(heard) < 0.00002 and !v.down) v.quiet += 1 else v.quiet = 0;
    if (m.fl(v.quiet) > 3 * period) v.sleep();
    return @splat(m.clamp(@as(f32, if (p.blown == .reed) 2.2 else 1.4) * heard, -4, 4));
}
fn sleep(v: *Pipe) void {
    v.awake = false;
    v.breath = 0;
    v.line = @splat(0);
    v.tip = @splat(0);
    v.jet = @splat(0);
    v.low = 0;
    v.tip_low = 0;
    v.steady = 0;
    v.jet_low = 0;
    v.ear = @splat(0);
}
/// Counts how long eight turns of the lowest tone take, and bends the pipe until
/// that is what was asked for. Only what is nearly right is corrected, for a pipe
/// that jumps to another tone does so on purpose.
fn listen(v: *Pipe, hz: f32, x: f32, rate: f32) void {
    const g = @tan(std.math.pi * @min(1.3 * hz, 0.4 * rate) / rate);
    const k = 1.2;
    const a = 1 / (1 + g * (g + k));
    const before = v.ear[2];
    const v3 = x - v.ear[1];
    const v1 = a * v.ear[0] + g * a * v3;
    const v2 = v.ear[1] + g * a * v.ear[0] + g * g * a * v3;
    v.ear[0] = 2 * v1 - v.ear[0];
    v.ear[1] = 2 * v2 - v.ear[1];
    // The band around the tone has no standing part.
    v.ear[2] = v1;
    v.since += 1;
    if (!(before < 0 and v1 >= 0)) return;
    const into = v1 / (v1 - before);
    v.span += v.since - into;
    v.since = into;
    v.cycles += 1;
    if (v.cycles == 1) v.span = 0;
    if (v.cycles < 5) return;
    const off = rate / hz * 4 / @max(1, v.span);
    v.cycles = 1;
    v.span = 0;
    if (off > 0.9 and off < 1.12) v.bends = m.clamp(v.bends * (1 + 0.35 * (off - 1)), 0.85, 1.18);
}
