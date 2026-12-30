//! Opal: scanned synthesis, after Bill Verplank, Max Mathews and Rob Shaw. A string, a
//! ring or a sheet of 64 weights with springs between them is plucked and swings as slowly
//! as a hand could move it. The note does not make it swing. It runs along the weights,
//! once in each cycle, and what is heard is the shape that they have at that moment.
const std = @import("std");
const m = @import("math.zig");
const Pair = m.Pair;
const Scan = @This();

pub const Body = enum { string, ring, sheet };
pub const Path = enum { along, back, leaps };
pub const Begin = enum { pluck, hammer, wave, rough };
pub const Params = struct {
    body: Body = .ring,
    /// In which order the note comes past the weights.
    path: Path = .along,
    begin: Begin = .pluck,
    /// Where it is touched, and how much of it at once.
    place: f32 = 0.3,
    wide: f32 = 0.3,
    /// How often its slowest swing goes to and fro in a second.
    pace: f32 = 0.6,
    /// Springs that hold each weight where it belongs.
    hold: f32 = 0,
    /// Seconds until it is still, and how much sooner its small waves are.
    ring: f32 = 4,
    dull: f32 = 0.2,
    /// Keeps it moving by itself.
    wind: f32 = 0,
    /// A new key sets it going anew, or touches it once more.
    adds: bool = false,
    spread: f32 = 0,
};
pub const points = 64;
/// Frames in a cycle as it is read, and the most harmonics that 64 weights can have.
const size = 256;
const harmonics = points / 2 - 1;
/// Looks at the shape in a second, and steps of the weights in between.
const looks = 500;
const steps = 4;

const Row = [points]f32;
const V = @Vector(8, f32);

/// The sines and cosines of all harmonics, at the weights and in a cycle.
var ready: std.atomic.Value(bool) = .init(false);
var busy: std.atomic.Value(bool) = .init(false);
var turns: [harmonics + 1][2][size]f32 = undefined;
/// Main thread, or before the first voice.
pub fn prepare() void {
    if (ready.load(.acquire)) return;
    if (busy.swap(true, .acq_rel)) {
        while (!ready.load(.acquire)) std.atomic.spinLoopHint();
        return;
    }
    for (&turns, 0..) |*t, h| for (0..size) |i| {
        const a = std.math.tau * @as(f64, @floatFromInt(h * i % size)) / size;
        t[0][i] = @floatCast(@cos(a));
        t[1][i] = @floatCast(@sin(a));
    };
    ready.store(true, .release);
}

/// Where each weight is, and how fast it goes.
at: Row = @splat(0),
speed: Row = @splat(0),
/// The shape at the last look and at this one.
cycles: [2][size + 3]f32 = @splat(@splat(0)),
now: u1 = 0,
/// From one look to the next, 0 to 1.
between: f32 = 1,
phase: f32 = 0,
seed: u32 = 0x51f15e,
began: bool = false,

/// Touches it. A hammer gives it speed, and everything else a shape.
pub fn strike(v: *Scan, p: *const Params, force: f32, hz: f32, rate: f32) void {
    v.phase = 0;
    if (!p.adds or !v.began) {
        v.at = @splat(0);
        v.speed = @splat(0);
        v.seed = 0x51f15e;
    }
    var shape: Row = undefined;
    v.touch(p, &shape);
    // On the sheet, `reachOf` counts in quarters of a weight.
    const quick = 4 * springs(p) / @max(2, reachOf(p)) * @as(f32, if (p.body == .sheet) 4 else 1);
    var sum: f32 = 0;
    for (shape) |x| sum += x;
    // What moves all of them alike is not heard.
    const middle: f32 = if (p.body == .string) 0 else sum / points;
    for (&v.at, &v.speed, shape) |*x, *s, y| {
        if (p.begin == .hammer) s.* += (y - middle) * quick * force else x.* += (y - middle) * force;
    }
    v.look(p, room(hz, rate), true);
    v.began = true;
}
fn reachOf(p: *const Params) f32 {
    return 1.5 + m.clamp(p.wide, 0, 1) * 30;
}
fn touch(v: *Scan, p: *const Params, shape: *Row) void {
    const middle = m.clamp(p.place, 0, 1) * (points - 1);
    const reach = reachOf(p);
    for (shape, 0..) |*y, i| {
        var far = @abs(m.fl(i) - middle);
        if (p.body == .sheet) {
            // Eight by eight, and `place` goes from one corner to the other.
            const across = @abs(m.fl(i % 8) - middle / 9);
            const down = @abs(m.fl(i / 8) - middle / 9);
            far = 4 * @sqrt(across * across + down * down);
        } else if (p.body == .ring) far = @min(far, points - far);
        const near = @max(0, 1 - far / reach);
        y.* = switch (p.begin) {
            .pluck => near,
            .hammer => 0.5 - 0.5 * @cos(m.pi * near),
            .wave => @sin(m.tau * m.fl(i + 1) / (points + 1) * @round(1 + 7 * m.clamp(p.wide, 0, 1)) + m.tau * p.place),
            .rough => m.bipolar(&v.seed) * @min(1, 0.25 + near),
        };
    }
}
/// How fast a wave runs along, in weights a second, so that the slowest swing has the pace.
fn springs(p: *const Params) f32 {
    const pace = m.clamp(p.pace, 0.01, 10);
    return pace * switch (p.body) {
        .string => @as(f32, m.pi / @sin(m.pi / 130.0)),
        .ring => m.pi / @sin(m.pi / 64.0),
        .sheet => m.pi / @sin(m.pi / 8.0),
    };
}

/// One step of all weights. `push` is a force at the place where it is touched.
fn swing(v: *Scan, p: *const Params, push: f32, dt: f32) void {
    const c = springs(p);
    const own = m.tau * m.clamp(p.pace, 0.01, 10);
    const tie = own * own * 64 * p.hold * p.hold;
    // Both the place and the speed fade, so that it is still in time however slow it is.
    const loss = 6.9 / @max(0.02, p.ring);
    const rub = p.dull * p.dull * 100;
    var bend: Row = undefined;
    var fast: Row = undefined;
    apart(p.body, &v.at, &bend);
    apart(p.body, &v.speed, &fast);
    var force: Row = @splat(0);
    if (p.wind > 0) {
        // As much as the friction takes away again, whatever the pace.
        const gust = p.wind * @sqrt(0.8 * loss * points / dt * (own * own + loss * loss));
        for (&force) |*f| f.* += gust * m.bipolar(&v.seed);
    }
    if (push != 0) {
        const middle: usize = @intFromFloat(m.clamp(p.place, 0, 1) * (points - 1));
        for (0..5) |k| force[(middle + points + k - 2) % points] += push * own * own * 12;
    }
    const each: V = @splat(dt);
    const stay: V = @splat(1 / (1 + loss * dt));
    var i: usize = 0;
    while (i < points) : (i += 8) {
        const x: V = v.at[i..][0..8].*;
        const s: V = v.speed[i..][0..8].*;
        const b: V = bend[i..][0..8].*;
        const f: V = fast[i..][0..8].*;
        const pull = @as(V, @splat(c * c)) * b - @as(V, @splat(tie)) * x + @as(V, force[i..][0..8].*) + @as(V, @splat(rub)) * f;
        const next = (s + pull * each) * stay;
        v.speed[i..][0..8].* = next;
        v.at[i..][0..8].* = (x + (next + @as(V, @splat(rub)) * b) * each) * stay;
    }
    if (p.body != .string) {
        // The wind would carry all of it away.
        var drift: f32 = 0;
        for (v.speed) |s| drift += s;
        for (&v.speed) |*s| s.* -= drift / points;
    }
}
/// How far its neighbours stand from each weight, all added up.
fn apart(body: Body, x: *const Row, out: *Row) void {
    var left: Row = undefined;
    var right: Row = undefined;
    beside(body, x, &left, &right);
    for (out, x, left, right) |*y, own, l, r| y.* = l + r - 2 * own;
    if (body == .sheet) for (out, 0..) |*y, i| {
        y.* += x[(i + 8) % points] + x[(i + points - 8) % points] - 2 * x[i];
    };
}
fn beside(body: Body, x: *const Row, left: *Row, right: *Row) void {
    @memcpy(left[1..], x[0 .. points - 1]);
    @memcpy(right[0 .. points - 1], x[1..]);
    switch (body) {
        .string => {
            left[0] = 0;
            right[points - 1] = 0;
        },
        .ring => {
            left[0] = x[points - 1];
            right[points - 1] = x[0];
        },
        // Each row is closed in itself.
        .sheet => for (0..8) |row| {
            left[row * 8] = x[row * 8 + 7];
            right[row * 8 + 7] = x[row * 8];
        },
    }
}

/// How many harmonics of a note there is room for.
fn room(hz: f32, rate: f32) usize {
    return @intFromFloat(m.clamp(@floor(rate * 0.45 / @max(1, hz)), 1, harmonics));
}
/// Makes a cycle of the shape, with no more harmonics than fit.
fn look(v: *Scan, p: *const Params, fit: usize, fresh: bool) void {
    var row: Row = undefined;
    for (&row, 0..) |*y, i| y.* = v.at[
        switch (p.path) {
            // Every second weight on the way, and the others on the way back.
            .back => if (i < points / 2) 2 * i else 2 * points - 1 - 2 * i,
            .leaps => i * 5 % points,
            .along => if (p.body == .sheet and i / 8 % 2 == 1) i / 8 * 8 + 7 - i % 8 else i,
        }
    ];
    const cycle = &v.cycles[v.now ^ 1];
    var sum: [size]f32 align(32) = @splat(0);
    const most: usize = @min(harmonics, fit);
    for (1..most + 1) |h| {
        const t = &turns[h];
        var re: f32 = 0;
        var im: f32 = 0;
        for (row, 0..) |y, i| {
            re += y * t[0][i * (size / points)];
            im += y * t[1][i * (size / points)];
        }
        const a: V = @splat(re * 2 / points);
        const b: V = @splat(im * 2 / points);
        var i: usize = 0;
        while (i < size) : (i += 8) {
            const s: V = sum[i..][0..8].*;
            sum[i..][0..8].* = s + a * @as(V, t[0][i..][0..8].*) + b * @as(V, t[1][i..][0..8].*);
        }
    }
    var top: f32 = 1;
    for (sum) |y| top = @max(top, @abs(y));
    if (!(top < 1e6)) {
        // Something that is not a number came in at a jack.
        v.at = @splat(0);
        v.speed = @splat(0);
        sum = @splat(0);
        top = 1;
    }
    for (sum, cycle[1 .. size + 1]) |y, *to| to.* = y / top;
    cycle[0] = cycle[size];
    cycle[size + 1] = cycle[1];
    cycle[size + 2] = cycle[2];
    v.now ^= 1;
    v.between = 0;
    if (fresh) v.cycles[v.now ^ 1] = cycle.*;
}
fn read(v: *const Scan, phase: f32) f32 {
    const x = m.wrap(phase) * size;
    const i: usize = @min(size - 1, @as(usize, @intFromFloat(x)));
    const t = x - m.fl(i);
    const four = @Vector(4, f32);
    const new: four = v.cycles[v.now][i..][0..4].*;
    const old: four = v.cycles[v.now ^ 1][i..][0..4].*;
    const y = old + (new - old) * @as(four, @splat(@min(1, v.between)));
    const a = -0.5 * y[0] + 1.5 * y[1] - 1.5 * y[2] + 0.5 * y[3];
    const b = y[0] - 2.5 * y[1] + 2 * y[2] - 0.5 * y[3];
    return ((a * t + b) * t + 0.5 * (y[2] - y[0])) * t + y[1];
}
/// Lets it swing for a while without a sound, for a picture.
pub fn wait(v: *Scan, p: *const Params, seconds: f32) void {
    // Slow ones can take larger steps. What counts is how far a wave gets in one.
    const stiff = springs(p) + 51 * p.hold * p.pace + 250 * p.dull * p.dull;
    const dt = m.clamp(0.4 / stiff, 1.0 / @as(f32, looks * steps), 0.02);
    var left = @min(seconds, 20);
    while (left > 0) : (left -= dt) v.swing(p, 0, dt);
    v.look(p, harmonics, true);
}
pub fn picture(v: *const Scan, out: []f32) void {
    for (out, 0..) |*y, i| y.* = v.read(m.fl(i) / m.fl(out.len));
}
/// `push` is a force on it, so that another sound or a slow wave can move it.
pub fn tick(v: *Scan, p: *const Params, hz: f32, push: f32, rate: f32) Pair {
    if (!v.began) v.strike(p, 1, hz, rate);
    const f0 = m.clamp(hz, 0.5, rate * 0.25);
    v.between += looks / rate;
    if (v.between >= 1) {
        const force = if (std.math.isFinite(push)) m.clamp(push, -8, 8) else 0;
        for (0..steps) |_| v.swing(p, force, 1.0 / @as(f32, looks * steps));
        v.look(p, room(f0, rate), false);
    }
    const left = v.read(v.phase);
    const right = if (p.spread > 0) v.read(v.phase + 0.5 * p.spread) else left;
    v.phase = m.wrap(v.phase + f0 / rate);
    return .{ left * 0.8, right * 0.8 };
}
