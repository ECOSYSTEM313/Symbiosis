//! Echo Canyon: an echo of tape or of a magnetic drum, with several heads that
//! play. The tape is kept by its length and not by time: it moves past the
//! heads at the speed of the motor, what is recorded takes up as much of it as
//! the motor moved, and each head reads at its own distance behind. So turning
//! the time bends the pitch of everything that is still on the way, at the pace
//! at which the motor can change its speed, a slow tape loses treble, and a
//! motor that is stopped drags the echoes down to nothing. After the Space
//! Echo, the Copicat and the Echorec.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const Canyon = @This();
const tau = std.math.tau;

pub const Model = enum {
    tape,
    drum,
    pub const names = [_][]const u8{ "Tape", "Drum" };
};
pub const head_names = [_][]const u8{ "1", "2", "3", "4", "1+2", "2+3", "3+4", "1+3", "2+4", "1+2+3", "All" };
/// Which heads each of those play, one bit for each.
pub const playing = [_]u4{ 0b0001, 0b0010, 0b0100, 0b1000, 0b0011, 0b0110, 0b1100, 0b0101, 0b1010, 0b0111, 0b1111 };
/// How far along the tape or around the drum each head stands, as a multiple
/// of the first.
pub fn distances(m: Model) [4]f32 {
    return switch (m) {
        .tape => .{ 1, 1.9, 2.75, 3.6 },
        .drum => .{ 1, 2, 3, 4 },
    };
}
/// The time of the first head when the motor runs at its usual speed.
const usual = 0.2;
const shortest = 0.05;
const longest = 0.8;

pub const info = Info{ .name = "Echo Canyon", .what = "Tape head echo", .words = "delay tape echo magnetic drum space echo re-201 echorec copicat heads", .cv = "Speed", .mix = 35, .params = &.{
    d.choice("MODEL", &Model.names, 0),
    d.choice("HEADS", &head_names, 4),
    d.choice("SYNC", &d.sync_names, 0),
    d.curved("TIME MS", 50, 800, 160),
    d.range("FEEDBACK", 0, 120, 45),
    d.knob("INERTIA", 40),
    d.knob("WOW", 20),
    d.knob("AGE", 20),
    d.knob("DRIVE", 30),
    d.curved("LOW CUT", 20, 2000, 90),
    d.curved("HIGH CUT", 500, 20000, 6000),
    d.knob("SPREAD", 50),
    d.toggle("STOP", false),
} };

line: d.Line,
rate: f32,
/// How much tape has gone by, counted in the frames it takes at usual speed.
at: f64 = 0,
speed: f32 = -1,
goal: f32 = 1,
response: f32 = 1,
/// The last that went to the record head, for what lies between two frames.
before: Pair = both(0),
model: Model = .tape,
heads: u4 = 0b0011,
feedback: f32 = 0,
drive: f32 = 1,
wow: f32 = 0,
age: f32 = 0,
spread: f32 = 0,
low: d.Svf = .{},
high: [2]d.Svf = @splat(.{}),
play: d.Svf = .{},
bump: d.Svf = .{},
setups: [4]d.Svf.Setup = @splat(.{}),
high_hz: f32 = 6000,
phases: [2]f32 = @splat(0),
noise: d.Noise = .{ .state = 0x7a9e },
drift: [2]f32 = @splat(0),
slow: f32 = 0,
/// Where the tape has worn thin, and how far into it the heads are.
drop: f32 = 1,
dropping: f32 = 0,
count: u32 = 0,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Canyon {
    // The furthest head, and what is written ahead of it in one frame.
    return .{ .line = try .init(alloc, rate * usual * 4 + 64), .rate = rate };
}
pub fn deinit(s: *Canyon, alloc: std.mem.Allocator) void {
    s.line.deinit(alloc);
}
pub fn begin(s: *Canyon, p: Reader(info.params), c: *const Clock) void {
    s.model = @fromBackingInt(@intCast(p.pick("MODEL")));
    s.heads = playing[p.pick("HEADS")];
    const sync = p.pick("SYNC");
    var seconds = if (sync == 0) p.get("TIME MS") / 1000 else d.lengths[sync - 1] * 60 / c.tempo;
    while (seconds > longest) seconds /= 2;
    seconds = @max(shortest, seconds);
    s.goal = if (p.on("STOP")) 0 else usual / seconds;
    if (s.speed < 0) s.speed = s.goal;
    const inertia = p.part("INERTIA");
    s.response = d.reach(10 + 1500 * inertia * inertia, c.rate);
    s.feedback = p.part("FEEDBACK");
    s.drive = 0.5 + 4 * p.part("DRIVE");
    const wow = p.part("WOW");
    s.wow = wow * wow;
    s.age = p.part("AGE");
    s.spread = p.part("SPREAD");
    s.high_hz = p.get("HIGH CUT") * (1 - 0.6 * s.age);
    s.setups[0] = .init(.high, p.get("LOW CUT"), 0.6, 0, c.rate);
    s.setups[2] = .init(.low, (if (s.model == .tape) @as(f32, 9000) else 12000) * (1 - 0.5 * s.age), 0.6, 0, c.rate);
    s.setups[3] = .init(.bell, 95, 1.2, if (s.model == .tape) 2.5 else 1, c.rate);
    s.record(c.rate);
    s.slow = d.corner(4, c.rate);
}
/// A slow tape holds less treble.
fn record(s: *Canyon, rate: f32) void {
    const holds = 0.45 * rate * @max(0.05, s.speed);
    s.setups[1] = .init(.low, @min(s.high_hz, holds), 0.6, 0, rate);
}

fn flutter(s: *Canyon, drum: f32) f32 {
    s.drift[0] += (s.noise.next() - s.drift[0]) * s.slow;
    s.drift[1] += (s.drift[0] - s.drift[1]) * s.slow;
    const chance = std.math.clamp(s.drift[1] / @sqrt(s.slow) * 1.5, -1, 1);
    if (s.model == .drum) {
        // A drum is out of round by the same amount at every turn.
        const turn: f32 = @floatCast(@mod(s.at / (4.4 * @as(f64, drum)), 1));
        return 0.006 * @sin(tau * turn) + 0.0015 * @sin(tau * 3 * turn) + 0.0015 * chance;
    }
    s.phases[0] += 0.7 / s.rate;
    s.phases[1] += 7.3 / s.rate;
    for (&s.phases) |*x| x.* -= @floor(x.*);
    return 0.007 * @sin(tau * s.phases[0]) + 0.0018 * @sin(tau * s.phases[1]) + 0.004 * chance;
}

/// The tape some way behind the newest of it, along a curve.
fn head(s: *const Canyon, back: f64) Pair {
    // The newest frame on the line is the last whole one of tape that went by.
    return s.line.smooth(@floatCast(@max(1, back - (s.at - @floor(s.at)))));
}

pub fn tick(s: *Canyon, in: Pair, _: Pair, cv: f32) Pair {
    const goal = std.math.clamp(s.goal * @exp2(cv), 0, 4.5);
    s.speed += (goal - s.speed) * s.response;
    s.count +%= 1;
    if (s.count % 32 == 0) s.record(s.rate);
    const unit: f32 = usual * s.rate;
    const speed = std.math.clamp(s.speed * (1 + s.wow * s.flutter(unit)), 0, 5);
    // What the heads play now.
    var out = both(0);
    var heard = both(0);
    var many: f32 = 0;
    for (distances(s.model), 0..) |far, k| {
        if (s.heads >> @intCast(k) & 1 == 0) continue;
        const y = s.head(far * unit);
        const side = [4]f32{ -1, 1, -0.5, 0.5 };
        const lean = side[k] * s.spread;
        out += y * Pair{ @min(1, 1 - lean), @min(1, 1 + lean) };
        heard += y;
        many += 1;
    }
    const share = 1 / @sqrt(@max(1, many));
    out *= both(share);
    heard *= both(share);
    // A head that the tape barely passes gives next to nothing.
    const passing = @min(1, speed * 4);
    if (s.age > 0 and s.dropping <= 0 and s.noise.next() > 1 - 3 * s.age / s.rate) s.dropping = 0.03 * s.rate * (1 + s.noise.next());
    if (s.dropping > 0) s.dropping -= speed;
    s.drop += ((if (s.dropping > 0) 1 - 0.7 * s.age else 1) - s.drop) * 0.004;
    out = s.bump.tick(&s.setups[3], s.play.tick(&s.setups[2], out)) * both(passing * s.drop);
    // To the record head: what comes in and what goes round, through the iron.
    var send = in + heard * both(s.feedback * passing);
    send = s.low.tick(&s.setups[0], send);
    send = s.high[1].tick(&s.setups[1], s.high[0].tick(&s.setups[1], send));
    if (s.age > 0) send += s.noise.pair() * both(s.age * s.age * 0.004);
    const drive = both(s.drive);
    send = d.tanh(send * drive) / drive;
    // The motor moves the tape on, and every frame of tape that passes is
    // written with what was at the head at that moment.
    const next = s.at + speed;
    var cell = @floor(s.at) + 1;
    while (cell <= next) : (cell += 1) {
        const t: f32 = @floatCast((cell - s.at) / speed);
        s.line.push(s.before + (send - s.before) * both(t));
    }
    s.at = next;
    s.before = send;
    return out;
}
