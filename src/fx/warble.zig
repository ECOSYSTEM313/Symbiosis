//! Warble: the part of a tape machine that moves the tape. Everything here is an error of
//! speed, and the place where the tape is read is the sum of those errors, as it is on a
//! machine. So a depth in cents is the same depth at any rate.
//!
//! Chance is not rolled but looked up, by the number of the reel and the place in the song.
//! Two tracks with the same reel move as one, a song sounds the same each time it is
//! played, and on a loop of tape the same flaw comes past again and again.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Reader = d.Reader;
const Clock = d.Clock;
const Warble = @This();

const shapes = [_][]const u8{ "Reel", "Sine", "Triangle", "Square", "Warped disc", "Chance" };
const loops = [_]f64{ 0, 4, 8, 16, 32 };
const rooms = [_]f32{ 0.008, 0.025, 0.09 };
pub const info = d.Info{ .name = "Tape Wobble", .what = "Tape transport", .words = "warble wow flutter tape modulation vibrato drift scrape capstan reel cassette vhs vinyl warp lofi lo-fi dropout snag azimuth detune pitch wobble loop adt doubling", .cv = "Speed", .env = "Pitch", .mix = 100, .params = &.{
    d.tenths("WOW", 0, 2000, 120),
    .{ .name = "WOW HZ", .min = 5, .max = 1000, .initial = 55, .log = true, .digits = 2 },
    d.choice("SYNC", &d.sync_names, 0),
    d.choice("SHAPE", &shapes, 0),
    d.knob("CHANCE", 35),
    d.tenths("FLUTTER", 0, 1000, 30),
    d.fine("FLUT HZ", 40, 1000, 96),
    d.knob("SCRAPE", 10),
    d.knob("SPREAD", 0),
    d.knob("TILT", 0),
    d.knob("SNAGS", 0),
    d.knob("DROPS", 0),
    d.range("REEL", 1, 16, 1),
    d.choice("LOOP", &.{ "Off", "1 bar", "2 bars", "4 bars", "8 bars" }, 0),
    d.curved("TOP HZ", 1000, 20000, 20000),
    .{ .name = "ROOM", .max = rooms.len - 1, .initial = 1, .labels = &.{ "Tight", "Usual", "Deep" }, .fixed = true },
} };

/// What goes around or is looked up, each at a pace of its own.
const Lane = enum { wow, stray, swell, capstan, roller, rough, tilt, snag, drop };
const lanes = @typeInfo(Lane).@"enum".field_names.len;
/// The speed error of both sides, how much further behind they are read, and how far the
/// tape has come off the head.
const Moment = struct {
    speed: Pair = both(0),
    late: Pair = both(0),
    off: Pair = both(0),
};
/// Frames from one look at the machine to the next.
const stride = 16;

tape: [2][]f32,
head: usize = 0,
mask: usize,
rate: f32,
base: f32 = 0,
/// How many frames the tape is ahead, and where it was before the song began.
ahead: Pair = both(0),
was: Pair = both(0),
fade: f32 = 0,
now: Moment = .{},
step: Moment = .{},
left: usize = 0,
turns: [lanes]f64 = @splat(0),
beat: f64 = 0,
beats: f64 = 0,
expected: f64 = 0,
playing: bool = false,
fresh: bool = true,
// Settings.
seed: u64 = 0,
loop: f64 = 0,
sync: f64 = 0,
shape: usize = 0,
wow: f32 = 0,
wow_hz: f32 = 1,
chance: f32 = 0,
flutter: f32 = 0,
flutter_hz: f32 = 10,
scrape: f32 = 0,
spread: f32 = 0,
tilt: f32 = 0,
snags: f32 = 0,
drops: f32 = 0,
noise: d.Noise = .{},
rub: d.Svf = .{},
rub_setup: d.Svf.Setup = .{},
dull: Pair = both(0),
dull_step: f32 = 0,
top: d.Svf = .{},
top_setup: d.Svf.Setup = .{},
cut: bool = false,
env: f32 = 0,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Warble {
    const n = try std.math.ceilPowerOfTwo(usize, @intFromFloat(@ceil(rate * rooms[rooms.len - 1] * 2.5)));
    const left = try alloc.alloc(f32, n + taps);
    errdefer alloc.free(left);
    const right = try alloc.alloc(f32, n + taps);
    @memset(left, 0);
    @memset(right, 0);
    return .{ .tape = .{ left, right }, .mask = n - 1, .rate = rate };
}
pub fn deinit(s: *Warble, alloc: std.mem.Allocator) void {
    for (s.tape) |t| alloc.free(t);
}
fn middle(p: Reader(info.params), rate: f32) f32 {
    return @round(rate * rooms[@min(rooms.len - 1, p.pick("ROOM"))]);
}
pub fn behind(p: Reader(info.params), rate: f32) u32 {
    return @intFromFloat(middle(p, rate));
}
pub fn dry(s: *const Warble, _: Pair) Pair {
    const at = (s.head -% 1 -% @as(usize, @intFromFloat(s.base))) & s.mask;
    return .{ s.tape[0][at], s.tape[1][at] };
}
fn cents(x: f32) f32 {
    return @exp2(x / 1200) - 1;
}
pub fn begin(s: *Warble, p: Reader(info.params), c: *const Clock) void {
    s.base = middle(p, s.rate);
    s.seed = @intFromFloat(p.get("REEL"));
    s.loop = loops[@min(loops.len - 1, p.pick("LOOP"))];
    s.shape = @min(shapes.len - 1, p.pick("SHAPE"));
    s.wow = cents(p.get("WOW"));
    s.beats = c.tempo / 60.0 / s.rate;
    const sync = p.pick("SYNC");
    s.sync = if (sync == 0) 0 else d.lengths[@min(d.lengths.len, sync) - 1];
    s.wow_hz = if (sync == 0) p.get("WOW HZ") else @floatCast(c.tempo / 60.0 / s.sync);
    s.chance = if (s.shape == shapes.len - 1) 1 else p.part("CHANCE");
    s.flutter = cents(p.get("FLUTTER"));
    s.flutter_hz = p.get("FLUT HZ");
    const scrape = p.part("SCRAPE");
    s.scrape = scrape * scrape * 0.06;
    s.rub_setup = .init(.band, 1400, 0.8, 0, s.rate);
    s.spread = p.part("SPREAD");
    // The far edge of the head comes up to 120 microseconds late.
    s.tilt = p.part("TILT") * 0.00012 * s.rate;
    s.snags = p.part("SNAGS");
    s.drops = p.part("DROPS");
    s.dull_step = d.corner(900, s.rate);
    const top = p.get("TOP HZ");
    s.cut = !d.open(top);
    if (s.cut) s.top_setup = .init(.low, top, std.math.sqrt1_2, 0, s.rate);

    const starts = c.playing and !s.playing;
    const jumps = c.playing and @abs(c.position - s.expected) > 8 * @max(c.step, s.beats);
    if (starts or jumps or s.fresh) {
        s.beat = if (c.playing) c.position else 0;
        const seconds = s.beat * 60 / c.tempo;
        for (&s.turns, 0..) |*t, i| t.* = seconds * s.pace(@fromBackingInt(@intCast(i)));
    }
    if (starts or s.fresh) {
        // What came before decides where the tape is now, so that is gone through first.
        // Without it, the same bar would bend in another way each time it is started.
        s.was = s.ahead;
        s.fade = if (s.fresh) 0 else 1;
        s.ahead = both(0);
        s.noise = .{ .state = @truncate(hash(s.seed, 99, 7) | 1) };
        s.rub = .{};
        const dt = 0.02;
        const steps = 400;
        s.beat -= dt * steps * c.tempo / 60;
        for (&s.turns, 0..) |*t, i| t.* -= dt * steps * s.pace(@fromBackingInt(@intCast(i)));
        for (0..steps) |_| {
            s.pass(dt);
            s.pull(s.look().speed, dt * s.rate);
        }
        s.now = s.look();
        s.step = .{};
        s.left = 0;
    }
    if (c.playing) {
        s.beat = c.position + s.beats * @as(f64, @floatFromInt(s.left));
        if (s.sync != 0) s.turns[@backingInt(Lane.wow)] = s.beat / s.sync;
    }
    s.expected = c.position + c.step * @as(f64, @floatFromInt(c.frames));
    s.playing = c.playing;
    s.fresh = false;
}
/// How many times a second a lane goes around, or comes to its next number.
fn pace(s: *const Warble, lane: Lane) f64 {
    return switch (lane) {
        .wow => s.wow_hz,
        .stray => s.wow_hz * 1.31,
        .swell => 0.13,
        .capstan => s.flutter_hz,
        // A rubber roller is wider than the shaft that it is pressed against.
        .roller => s.flutter_hz * 0.383,
        .rough => s.flutter_hz * 1.7,
        .tilt => 0.23,
        .snag => 0.7,
        .drop => 5,
    };
}
fn pass(s: *Warble, seconds: f64) void {
    for (&s.turns, 0..) |*t, i| t.* += seconds * s.pace(@fromBackingInt(@intCast(i)));
    s.beat += seconds * s.beats * s.rate;
}
const Place = struct { at: f64, around: i64 };
/// On a loop, everything fits into it a whole number of times.
fn place(s: *const Warble, lane: Lane) Place {
    if (s.loop == 0) return .{ .at = s.turns[@backingInt(lane)], .around = 0 };
    const seconds = s.loop / (s.beats * s.rate);
    const n = @max(1, @round(seconds * s.pace(lane)));
    return .{ .at = part(s.beat / s.loop) * n, .around = @intFromFloat(n) };
}
fn part(x: f64) f64 {
    return x - @floor(x);
}
fn hash(seed: u64, lane: u64, i: i64) u64 {
    var x = @as(u64, @bitCast(i)) *% 0x9e3779b97f4a7c15 +% seed *% 0xd1342543de82ef95 +% lane *% 0xaf251af3b0f025b5;
    x = (x ^ (x >> 30)) *% 0xbf58476d1ce4e5b9;
    x = (x ^ (x >> 27)) *% 0x94d049bb133111eb;
    return x ^ (x >> 31);
}
/// From 0 to 1, the same for the same question.
fn draw(s: *const Warble, lane: Lane, which: u64, i: i64, around: i64) f32 {
    const k = if (around > 0) @mod(i, around) else i;
    return @as(f32, @floatFromInt(hash(s.seed, @as(u64, @backingInt(lane)) * 16 + which, k) >> 40)) / (1 << 24);
}
/// Chance that wanders from -1 to 1 without a corner.
fn wander(s: *const Warble, lane: Lane, which: u64) f32 {
    const p = s.place(lane);
    const i: i64 = @intFromFloat(@floor(p.at));
    const t: f32 = @floatCast(part(p.at));
    const a = s.draw(lane, which, i, p.around);
    const b = s.draw(lane, which, i + 1, p.around);
    return 2 * (a + (b - a) * t * t * (3 - 2 * t)) - 1;
}
fn bare(shape: usize, x: f32) f32 {
    return switch (shape) {
        // A hub that is off its centre, and not quite round.
        0 => @sin(x) + 0.35 * @sin(2 * x + 1) + 0.15 * @sin(3 * x + 0.4),
        1 => @sin(x),
        2 => 2.0 / std.math.pi * std.math.asin(@sin(x)),
        // A motor takes a moment to get to another speed.
        3 => std.math.tanh(5 * @sin(x)),
        // A record with its hole off the centre, and one bulge that the needle climbs.
        4 => 0.4 * @sin(x) + 2 * @sin(x - 2) * @exp(7 * (@cos(x - 2) - 1)),
        else => 0,
    };
}
const tops = blk: {
    @setEvalBranchQuota(100000);
    var a: [shapes.len]f32 = @splat(1);
    for (a[0..5], 0..) |*top, shape| {
        top.* = 0;
        for (0..256) |i| top.* = @max(top.*, @abs(bare(shape, std.math.tau * @as(f32, @floatFromInt(i)) / 256)));
    }
    break :blk a;
};
fn round(shape: usize, turn: f64) f32 {
    return bare(shape, @floatCast(std.math.tau * part(turn))) / tops[shape];
}
/// How the machine runs at this moment.
fn look(s: *const Warble) Moment {
    var m = Moment{};
    if (s.wow > 0) {
        const at = s.place(.wow).at;
        const swell = 1 + 0.5 * s.chance * s.wander(.swell, 0);
        const common = s.wander(.stray, 0);
        const other = common + (s.wander(.stray, 1) - common) * s.spread;
        const bend = 0.12 * s.chance;
        const even = 1 - s.chance;
        m.speed = Pair{
            even * round(s.shape, at + bend * common) + s.chance * common,
            even * round(s.shape, at + bend * common + 0.5 * s.spread) + s.chance * other,
        } * both(s.wow * swell);
    }
    if (s.flutter > 0) {
        const capstan = s.place(.capstan).at;
        const roller = s.place(.roller).at;
        const common = s.wander(.rough, 0);
        const other = common + (s.wander(.rough, 1) - common) * s.spread;
        const shift = 0.25 * s.spread;
        m.speed += Pair{
            0.55 * round(1, capstan) + 0.2 * round(1, roller) + 0.25 * common,
            0.55 * round(1, capstan + shift) + 0.2 * round(1, roller + shift) + 0.25 * other,
        } * both(s.flutter);
    }
    if (s.tilt > 0) m.late[1] += s.tilt * (0.6 + 0.4 * s.wander(.tilt, 0));
    if (s.snags > 0) {
        // The tape sticks, falls behind and is pulled straight again.
        const p = s.place(.snag);
        const i: i64 = @intFromFloat(@floor(p.at));
        if (s.draw(.snag, 0, i, p.around) < s.snags * 0.8) {
            const long = 0.08 + 0.17 * s.draw(.snag, 1, i, p.around);
            const x = (@as(f32, @floatCast(part(p.at))) - 0.5 * s.draw(.snag, 2, i, p.around)) / long;
            if (x > 0 and x < 1) {
                const most = long * s.rate / 0.7 * (0.02 + 0.06 * s.draw(.snag, 3, i, p.around)) * (0.3 + 0.7 * s.snags);
                const y = @sin(std.math.pi * std.math.pow(f32, x, 0.6));
                m.late += both(@min(most, 0.4 * s.base) * y * y);
            }
        }
    }
    if (s.drops > 0) {
        const p = s.place(.drop);
        const i: i64 = @intFromFloat(@floor(p.at));
        if (s.draw(.drop, 0, i, p.around) < s.drops * s.drops * 0.7) {
            const long = 0.1 + 0.4 * s.draw(.drop, 1, i, p.around);
            const x = (@as(f32, @floatCast(part(p.at))) - 0.5 * s.draw(.drop, 2, i, p.around)) / long;
            if (x > 0 and x < 1) {
                const deep = (0.35 + 0.6 * s.draw(.drop, 3, i, p.around)) * @min(1, 4 * @sin(std.math.pi * x));
                // A hole may be at one edge of the tape only.
                const where = s.draw(.drop, 4, i, p.around) * 3;
                m.off = .{ if (where < 1) deep * 0.15 else deep, if (where > 2) deep * 0.15 else deep };
            }
        }
    }
    return m;
}
/// The tape runs on by this much. What holds it in the middle is slack at first, and gets
/// tight where the room ends.
fn pull(s: *Warble, speed: Pair, frames: f32) void {
    const far = s.ahead / both(s.base);
    const square = far * far;
    const hold = (both(0.05) + both(2) * square * square) * both(std.math.tau / s.rate * frames);
    s.ahead += speed * both(frames) - s.ahead * @min(both(1), hold);
}
pub fn tick(s: *Warble, x: Pair, _: Pair, cv: f32) Pair {
    for (s.tape, [2]f32{ x[0], x[1] }) |t, v| {
        t[s.head] = v;
        // The first few stand behind the end again, so that a read is always in one piece.
        if (s.head < taps) t[s.mask + 1 + s.head] = v;
    }
    s.head = (s.head + 1) & s.mask;
    if (s.left == 0) {
        s.left = stride;
        s.pass(stride / @as(f64, s.rate));
        const next = s.look();
        inline for (.{ "speed", "late", "off" }) |name| @field(s.step, name) = (@field(next, name) - @field(s.now, name)) * both(1.0 / @as(f32, stride));
    }
    s.left -= 1;
    inline for (.{ "speed", "late", "off" }) |name| @field(s.now, name) += @field(s.step, name);
    var speed = s.now.speed;
    if (s.scrape > 0) speed += s.rub.tick(&s.rub_setup, both(s.noise.next())) * both(s.scrape);
    if (cv != 0) speed += both(std.math.clamp(cv, -4, 4) * 0.1225);
    const before = s.ahead[0];
    s.pull(speed, 1);
    const e = s.ahead[0] - before;
    s.env = (e - e * e * 0.5 + e * e * e * (1.0 / 3.0)) * std.math.log2e;

    var y = s.read(s.ahead - s.now.late);
    if (s.fade > 0) {
        y += (s.read(s.was) - y) * both(s.fade);
        s.fade = @max(0, s.fade - 200 / s.rate);
    }
    s.dull += (y - s.dull) * both(s.dull_step);
    const off = @max(both(0), s.now.off);
    if (d.loudest(off) > 1e-5) y = (y + (s.dull - y) * off) * (both(1) - both(0.7) * off);
    if (s.cut) y = s.top.tick(&s.top_setup, y);
    return y;
}
fn read(s: *const Warble, ahead: Pair) Pair {
    const back = @min(both(@as(f32, @floatFromInt(s.mask)) - 2 * taps), @max(both(taps), both(s.base) - ahead));
    return .{ s.between(0, back[0]), s.between(1, back[1]) };
}
/// Twenty-four frames around a place between two of them. Fewer would let the treble
/// flicker as the place moves.
const taps = 24;
const parts = 128;
const Row = @Vector(taps, f32);
const rows = blk: {
    @setEvalBranchQuota(1000000);
    var a: [parts + 1][taps]f32 = undefined;
    for (&a, 0..) |*row, i| {
        var exact: [taps]f64 = undefined;
        var sum: f64 = 0;
        for (&exact, 0..) |*v, j| {
            const x = @as(f64, taps / 2) - @as(f64, @floatFromInt(j)) - @as(f64, @floatFromInt(i)) / parts;
            const w = 0.42 + 0.5 * @cos(std.math.pi * x / (taps / 2)) + 0.08 * @cos(2.0 * std.math.pi * x / (taps / 2));
            v.* = if (x == 0) 1 else if (i == 0 or i == parts) 0 else @sin(std.math.pi * x) / (std.math.pi * x) * w;
            sum += v.*;
        }
        for (row, exact) |*v, e| v.* = @floatCast(e / sum);
    }
    break :blk a;
};
fn between(s: *const Warble, side: usize, back: f32) f32 {
    const whole = @floor(back);
    const fine = (back - whole) * parts;
    const i: usize = @intFromFloat(fine);
    const a: Row = rows[i];
    const b: Row = rows[i + 1];
    const w = a + (b - a) * @as(Row, @splat(fine - @floor(fine)));
    const from = (s.head -% 1 -% @as(usize, @intFromFloat(whole)) -% taps / 2) & s.mask;
    const x: Row = s.tape[side][from..][0..taps].*;
    return @reduce(.Add, x * w);
}
