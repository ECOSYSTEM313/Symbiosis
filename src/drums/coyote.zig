//! Coyote: a skin that is a loop. A burst of noise goes round in it, a little is lost on
//! every way round, and four all-pass filters let the high tones arrive before the low
//! ones. So the overtones move apart, as they do on a skin or a stiff bar, and not on a
//! string. While it moves far, it is tighter, so a hard hit begins higher.
const std = @import("std");
const Control = @import("control.zig");
const math = @import("math.zig");
const noise = @import("tones.zig").noise;
const x = @import("strike.zig");
const Coyote = @This();

pub const Parameters = struct {
    pitch: f64 = 120,
    tension: f64 = 0.35,
    decay: f64 = 0.6,
    stretch: f64 = 0.55,
    damp: f64 = 0.4,
    hard: f64 = 0.5,
    place: f64 = 0.3,
    level: f64 = 0.8,
};
pub const controls = [_]Control{
    x.pitch(30, 1200, 120),
    x.percent("tension", "TENSION", 35),
    x.time("decay", "DECAY MS", 30, 6000, 600),
    x.percent("stretch", "STRETCH", 55),
    x.percent("damp", "DAMP", 40),
    x.percent("hard", "HARD", 50),
    .{ .field = "place", .name = "PLACE", .min = 5, .max = 50, .initial = 30 },
    x.level,
};
const room = 16384;
parameters: Parameters = .{},
rate: f64 = 48000,
tuned: f64 = 1,
line: [room]f32 = @splat(0),
at: usize = 0,
through: [4][2]f64 = @splat(@splat(0)),
loss: x.Pole = .{},
loss_at: f64 = 1,
/// Nothing that stands still goes round for long.
still: x.Pole = .{},
still_at: f64 = 0,
stick: x.Pole = .{},
stick_at: f64 = 1,
steady: x.Pole = .{},
gain: f64 = 0,
/// Frames that the filters take from the way round.
taken: f64 = 0,
a: f64 = 0,
left: f64 = 0,
long: f64 = 1,
force: f64 = 0,
reach: f64 = 0,
reach_keep: f64 = 0,
env: f64 = 0,
env_keep: f64 = 0,
seed: u32 = 0x1c0f,

pub fn prepare(s: *Coyote, rate: f64) void {
    s.rate = x.safeRate(rate);
    s.reset();
}
pub fn reset(s: *Coyote) void {
    s.* = .{ .rate = s.rate, .parameters = s.parameters, .tuned = s.tuned };
    s.shape();
}
pub fn setParameters(s: *Coyote, p: Parameters) void {
    if (std.meta.eql(p, s.parameters)) return;
    s.parameters = p;
    s.shape();
}
/// How much the two filters of the loop leave of a tone, and by how much of a turn, in
/// radians, they let it come sooner.
fn loop(s: *const Coyote, w: f64) [2]f64 {
    var size: f64 = 1;
    var early: f64 = 0;
    for ([_]f64{ s.loss_at, s.still_at }, 0..) |a, i| {
        const b = 1 - a;
        const re = 1 - b * @cos(w);
        const im = b * @sin(w);
        const under = @sqrt(re * re + im * im);
        early -= std.math.atan2(im, re);
        if (i == 0) {
            size *= a / under;
        } else {
            // What the slow one does not keep.
            size *= b * 2 * @sin(w / 2) / under;
            early += (std.math.pi - w) / 2;
        }
    }
    return .{ size, early };
}
/// Octaves away from the knob.
pub fn tune(s: *Coyote, by: f64) void {
    const to = @exp2(std.math.clamp(by, -6, 6));
    if (to == s.tuned) return;
    s.tuned = to;
    s.shape();
}
fn root(s: *const Coyote) f64 {
    return std.math.clamp(s.parameters.pitch * s.tuned, 1.2 * s.rate / room, 0.04 * s.rate);
}
fn shape(s: *Coyote) void {
    const p = &s.parameters;
    const hz = s.root();
    const w = std.math.tau * hz / s.rate;
    // How late the lowest tone comes out of each all-pass filter and of the loss, so
    // that the line can be shorter by as much and the pitch stays.
    // Their corner comes down towards the pitch. Set in hertz, they would only reach the
    // tones near the end of hearing.
    const corner = @tan(std.math.pi * @min(0.45, 1.8 * @exp2(5.3 * (1 - p.stretch)) * hz / s.rate));
    s.a = (corner - 1) / (corner + 1);
    const lag = 2 * std.math.atan((1 - s.a) / (1 + s.a) * @tan(w / 2)) / w;
    s.loss_at = x.Pole.amount(@min(0.42 * s.rate, hz * 2.5 + 14000 * (1 - p.damp) * (1 - p.damp)), s.rate);
    s.still_at = x.Pole.amount(0.05 * hz, s.rate);
    const lost = s.loop(w);
    s.taken = 4 * lag - lost[1] / w;
    // The lowest tone loses a thousandth over the decay, whatever the filters take. The
    // ones above it must not grow by that.
    s.gain = @min(x.keep(p.decay, hz) / lost[0], 0.9999 / s.loop(1.5 * w)[0]);
    s.stick_at = x.Pole.amount(@min(0.42 * s.rate, 350 * @exp2(5 * p.hard)), s.rate);
    s.env_keep = x.keep(p.decay * 1.5, s.rate);
    s.reach_keep = x.keep(0.14 + 0.25 * p.decay, s.rate);
}
pub fn trigger(s: *Coyote, velocity: f64) void {
    const v = math.clamp01(velocity);
    if (v == 0) return;
    // What still goes round goes on, as on a skin that is hit again.
    s.force = v;
    s.env = 1;
    s.reach = v;
    s.long = @max(8, 0.5 * s.rate / s.root());
    s.left = s.long;
}
pub fn isActive(s: *const Coyote) bool {
    return s.env >= x.silence;
}
fn read(s: *const Coyote, back: f64) f64 {
    const whole = @floor(back);
    const i = (s.at + room - @as(usize, @intFromFloat(whole))) % room;
    // Four frames, so that the loss does not depend on where the place falls.
    const f = back - whole;
    const y = [4]f64{ s.line[(i + 1) % room], s.line[i], s.line[(i + room - 1) % room], s.line[(i + room - 2) % room] };
    return y[1] + 0.5 * f * (y[2] - y[0] + f * (2 * y[0] - 5 * y[1] + 4 * y[2] - y[3] + f * (3 * (y[1] - y[2]) + y[3] - y[0])));
}
pub fn next(s: *Coyote) f64 {
    if (!s.isActive()) return 0;
    const p = &s.parameters;
    var push: f64 = 0;
    if (s.left > 0) {
        // Noise under one half wave, as long as half a turn.
        const t = 1 - s.left / s.long;
        const swell = math.sin(std.math.pi * t);
        push = s.force * s.stick.low(noise(&s.seed), s.stick_at) * swell / @sqrt(s.stick_at) * 0.5 + 0.35 * s.force * swell * (1 - 0.6 * p.hard);
        s.left -= 1;
    }
    const tight = @exp2(-1.4 * p.tension * s.reach * s.reach);
    const round = std.math.clamp(s.rate / s.root() * tight - s.taken, 3, room - 4);
    var y = s.read(round);
    for (&s.through) |*z| {
        const v = s.a * (y - z[1]) + z[0];
        z.* = .{ y, v };
        y = v;
    }
    y = s.gain * s.still.high(s.loss.low(y, s.loss_at), s.still_at);
    // It is hit at a place, so some tones are missing.
    const beside = s.read(@max(2, round * p.place));
    const total = push + y;
    s.line[s.at] = @floatCast(if (@abs(total) < 1e-18) 0 else std.math.clamp(total, -8, 8));
    s.at = (s.at + 1) % room;
    s.env *= s.env_keep;
    s.reach = x.fall(s.reach, s.reach_keep);
    const heard = s.steady.high(total - 0.8 * beside, x.Pole.amount(20, s.rate));
    // The last of it goes quietly.
    const end = @min(1, s.env * 40);
    return p.level * end * x.saturate(1.1 * heard);
}
