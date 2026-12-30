//! Sapphire: puts a sound somewhere around the head, for headphones. No recordings of ears
//! are used. A ball stands for the head: the sound reaches the farther ear later and
//! duller, after Woodworth, Brown and Duda, and the ridges of the ear add five short
//! echoes that depend on the height. The sound can circle, swing or fly past, and the
//! nearest walls of a room answer.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Sapphire = @This();

pub const Move = enum {
    still,
    circle,
    swing,
    past,
    wander,
    pub const names = [_][]const u8{ "Still", "Circle", "Swing", "Fly past", "Wander" };
};
pub const info = d.Info{ .name = "Sapphire", .what = "Around the head", .words = "binaural 3d hrtf headphones spatial pan azimuth elevation distance doppler room orbit surround csound", .cv = "Turn", .mix = 100, .params = &.{
    d.range("ANGLE", -180, 180, 35),                                                     d.range("HEIGHT", -40, 90, 0),      d.fine("AWAY M", 3, 300, 15),
    d.range("WIDTH", 0, 180, 40),                                                        d.choice("MOVE", &Move.names, 0),   d.range("REACH", 0, 180, 60),
    .{ .name = "SPEED", .min = 1, .max = 400, .initial = 15, .log = true, .digits = 2 }, d.choice("SYNC", &d.sync_names, 0), d.knob("DOPPLER", 30),
    d.knob("ROOM", 25),                                                                  d.curved("SIZE M", 2, 30, 6),       d.tenths("HEAD CM", 140, 200, 175),
    d.knob("EARS", 60),                                                                  d.tenths("OUT DB", -120, 120, 0),
} };

const Place = @Vector(3, f32); // To the right, ahead and up, in meters.
const sound = 343;
/// Frames between two looks at where everything is.
const pace = 16;
/// The way from the farthest place, with the farthest wall behind it.
const farthest = 75;
const walls = 6;
/// Frames that an ear keeps for its ridges. The longest ridge is 18 frames at 44.1 kHz,
/// which is 79 at 192 kHz.
const ring = 128;

/// One way from a source to an ear.
const Way = struct {
    frames: f32 = 0,
    gain: f32 = 0,
    /// How bright it is there: twice as loud up high on the near side, a tenth on the far.
    bright: f32 = 1,
    fn step(a: Way, b: Way) Way {
        return .{ .frames = (b.frames - a.frames) / pace, .gain = (b.gain - a.gain) / pace, .bright = (b.bright - a.bright) / pace };
    }
    fn go(a: *Way, by: Way) void {
        a.frames += by.frames;
        a.gain += by.gain;
        a.bright += by.bright;
    }
};
const Ear = struct {
    way: Way = .{},
    by: Way = .{},
    x: f32 = 0,
    y: f32 = 0,
    /// What the ridges of the ear answer to.
    past: [ring]f32 = @splat(0),
    ridges: [5]f32 = @splat(1),
    ridge_by: [5]f32 = @splat(0),
};

line: d.Line,
rate: f32,
ears: [2][2]Ear = @splat(@splat(.{})),
echoes: [walls][2]Ear = undefined,
head: usize = 0,
wait: u32 = 0,
fresh: bool = true,
middle: Place = .{ 0, 1, 0 },
/// Where the picture shows it.
shown: [2]std.atomic.Value(f32) = .{ .init(0), .init(1.5) },
lfo: d.Lfo = .{},
dull: [walls]Pair = @splat(both(0)),
/// How fast the walls follow, for a corner at 5 kHz.
dull_by: f32,
room: f32 = 0,
gain: f32 = 0,

angle: f32 = 0,
height: f32 = 0,
away: f32 = 1.5,
width: f32 = 0,
move: Move = .still,
reach: f32 = 0,
doppler: f32 = 0,
want_room: f32 = 0,
size: f32 = 6,
ball: f32 = 0.0875,
ridges: f32 = 0,
want: f32 = 1,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Sapphire {
    return .{ .line = try .init(alloc, rate * farthest / sound + 64), .rate = rate, .echoes = @splat(@splat(.{})), .dull_by = d.corner(5000, rate) };
}
pub fn deinit(s: *Sapphire, alloc: std.mem.Allocator) void {
    s.line.deinit(alloc);
}
pub fn begin(s: *Sapphire, p: Reader(info.params), c: *const Clock) void {
    const degree = std.math.rad_per_deg;
    s.angle = p.get("ANGLE") * degree;
    s.height = p.get("HEIGHT") * degree;
    s.away = p.get("AWAY M");
    s.width = p.get("WIDTH") * degree;
    s.move = @fromBackingInt(@intCast(p.pick("MOVE")));
    s.reach = p.get("REACH") * degree;
    s.doppler = p.part("DOPPLER");
    s.want_room = p.part("ROOM");
    s.size = p.get("SIZE M");
    s.ball = p.get("HEAD CM") / 200;
    s.ridges = p.part("EARS");
    s.want = p.gain("OUT DB");
    s.lfo.begin(c, p.get("SPEED"), p.pick("SYNC"));
}
fn toward(angle: f32, height: f32) Place {
    return .{ @sin(angle) * @cos(height), @cos(angle) * @cos(height), @sin(height) };
}
fn long(x: Place) f32 {
    return @sqrt(@reduce(.Add, x * x));
}
/// Where the middle of the sound is, and how loud a flight still is there.
fn where(s: *const Sapphire, turn: f32) struct { Place, f32 } {
    const angle = s.angle + turn * std.math.pi;
    const away: Place = @splat(s.away);
    return switch (s.move) {
        .still => .{ toward(angle, s.height) * away, 1 },
        .circle => .{ toward(angle + std.math.tau * @as(f32, @floatCast(s.lfo.phase)), s.height) * away, 1 },
        .swing => .{ toward(angle + s.reach * s.lfo.at(0, 0), s.height) * away, 1 },
        .wander => .{ toward(angle + s.reach * s.lfo.at(6, 0), s.height + 0.3 * s.reach * s.lfo.at(6, 0.37)) * away, 1 },
        .past => blk: {
            // Along a straight line that is closest halfway.
            const x = 2 * @as(f32, @floatCast(s.lfo.phase)) - 1;
            const along = Place{ @cos(angle), -@sin(angle), 0 } * @as(Place, @splat(x * (2 + 14 * s.reach / std.math.pi)));
            const edge = @min(1, (1 - @abs(x)) * 8);
            break :blk .{ toward(angle, s.height) * away + along, edge * edge * (3 - 2 * edge) };
        },
    };
}
/// The way from a place to one ear, the left one first.
fn way(s: *const Sapphire, at: Place, ear: usize, doppler: f32) Way {
    const far = @max(s.ball * 1.1, long(at));
    const side: f32 = if (ear == 0) -at[0] else at[0];
    const c = std.math.clamp(side / far, -1, 1);
    const angle = std.math.acos(c);
    // Straight to the near ear, and around the ball to the other one.
    const round = if (angle < std.math.pi / 2.0) -c else angle - std.math.pi / 2.0;
    const there = @sqrt(@max(0.0004, far * far + s.ball * s.ball - 2 * far * s.ball * c));
    // What is behind the head is a little duller for both.
    const behind = @max(0, -at[1] / far);
    return .{
        .frames = (s.ball * (1 + round) + far * doppler) / sound * s.rate,
        .gain = 2 / (1 + there),
        .bright = (1.05 + 0.95 * @cos(angle * 1.2)) * (1 - 0.3 * behind),
    };
}
fn look(s: *Sapphire, turn: f32) void {
    const goal, const heard = s.where(turn);
    // Glides there, as nothing can jump.
    const glide: Place = @splat(if (s.fresh) 1 else 1 - @exp(-pace / (0.02 * s.rate)));
    s.middle += (goal - s.middle) * glide;
    s.shown[0].store(s.middle[0], .monotonic);
    s.shown[1].store(s.middle[1], .monotonic);
    // The two sides of the sound stand beside each other, turned around the head.
    for (&s.ears, [_]f32{ -0.5, 0.5 }) |*pair, half| {
        const a = half * s.width;
        const at = Place{ s.middle[0] * @cos(a) + s.middle[1] * @sin(a), s.middle[1] * @cos(a) - s.middle[0] * @sin(a), s.middle[2] };
        const far = @max(0.01, long(at));
        const up = std.math.asin(std.math.clamp(at[2] / far, -1, 1));
        const around = std.math.atan2(at[0], at[1]);
        for (pair, 0..) |*ear, i| {
            var new = s.way(at, i, s.doppler);
            new.gain *= heard;
            var ridges: [5]f32 = undefined;
            // The ear on that side sees it from ahead, the other one from the back.
            const seen = if (i == 0) -around else around;
            for (&ridges, [_]f32{ 1, 5, 5, 5, 5 }, [_]f32{ 2, 4, 7, 11, 13 }, [_]f32{ 1, 0.5, 0.5, 0.5, 0.5 }) |*r, a1, b, k| {
                r.* = std.math.clamp((a1 * @cos((seen - std.math.pi / 2.0) / 2) * @sin(k * (std.math.pi / 2.0 - up)) + b) * s.rate / 44100, 1, ring - 4);
            }
            s.lead(ear, new, &ridges);
        }
    }
    for (&s.echoes, 0..) |*pair, w| {
        // The sound as if it came from behind the wall.
        var at = s.middle;
        const axis = w / 2;
        const half: f32 = s.size * ([_]f32{ 0.5, 0.62, 0.3 })[axis];
        const wall: f32 = if (w % 2 == 0) half else -half * 0.9;
        var a: [3]f32 = at;
        a[axis] = 2 * wall - std.math.clamp(a[axis], -half, half);
        at = a;
        for (pair, 0..) |*ear, i| {
            var new = s.way(at, i, s.doppler);
            // It comes after the sound itself by as much as its way is longer.
            new.frames += @max(0, long(at) - long(s.middle)) * (1 - s.doppler) / sound * s.rate;
            new.gain *= heard;
            s.lead(ear, new, null);
        }
    }
    s.fresh = false;
}
fn lead(s: *const Sapphire, ear: *Ear, new: Way, ridges: ?*const [5]f32) void {
    if (s.fresh) {
        ear.way = new;
        ear.by = .{ .bright = 0 };
        if (ridges) |r| ear.ridges = r.*;
        return;
    }
    ear.by = ear.way.step(new);
    if (ridges) |r| for (&ear.ridge_by, ear.ridges, r) |*by, a, b| {
        by.* = (b - a) / pace;
    };
}
/// The shadow of the ball: one shelf whose height depends on the angle.
fn shade(ear: *Ear, x: f32, k: f32) f32 {
    const over = 1 / (1 + k);
    const y = ((ear.way.bright + k) * x + (k - ear.way.bright) * ear.x - (k - 1) * ear.y) * over;
    ear.x = x;
    ear.y = y;
    return y;
}
pub fn tick(s: *Sapphire, x: Pair, _: Pair, cv: f32) Pair {
    s.line.push(x);
    if (s.wait == 0) {
        s.look(cv);
        s.wait = pace;
    }
    s.wait -= 1;
    s.lfo.next();
    s.head = (s.head + 1) % ring;
    const smooth = 60 / s.rate;
    s.room += (s.want_room - s.room) * smooth;
    s.gain = if (s.gain == 0) s.want else s.gain + (s.want - s.gain) * smooth;
    // Twice the speed of sound over the radius, against the frames.
    const k = sound / (s.ball * s.rate);
    var out: [2]f32 = .{ 0, 0 };
    for (&s.ears, 0..) |*pair, side| for (pair, 0..) |*ear, i| {
        const heard: [2]f32 = s.line.smooth(1 + ear.way.frames);
        const y = shade(ear, heard[side] * ear.way.gain, k);
        ear.past[s.head] = y;
        ear.way.go(ear.by);
        var sum = y;
        for (&ear.ridges, ear.ridge_by, [_]f32{ 0.5, -1, 0.5, -0.25, 0.25 }) |*r, by, g| {
            const whole: usize = @intFromFloat(r.*);
            const a = ear.past[(s.head + ring - whole) % ring];
            const b = ear.past[(s.head + ring - 1 - whole) % ring];
            sum += (a + (b - a) * (r.* - @floor(r.*))) * g * s.ridges * 0.6;
            r.* += by;
        }
        out[i] += sum;
    };
    if (s.room > 0.0001 or s.want_room > 0) for (&s.echoes, &s.dull) |*pair, *dull| {
        var both_ears: [2]f32 = undefined;
        for (pair, &both_ears) |*ear, *y| {
            const heard = s.line.read(1 + ear.way.frames);
            y.* = shade(ear, (heard[0] + heard[1]) * 0.5 * ear.way.gain, k);
            ear.way.go(ear.by);
        }
        // Walls swallow the treble first.
        dull.* += (@as(Pair, both_ears) - dull.*) * both(s.dull_by);
        const add: [2]f32 = dull.* * both(s.room);
        out[0] += add[0];
        out[1] += add[1];
    };
    return @as(Pair, out) * both(s.gain * 0.8);
}
