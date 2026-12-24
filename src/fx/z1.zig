//! The effects chain of Z1: chorus, echo, reverb and distortion side by side.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Chain = @This();

/// Eight combs and four all-passes on each side, after Jezar's Freeverb, which
/// is what the JUCE reverb of the original is.
pub const Room = struct {
    memory: []f32,
    combs: [2][8]Delay = undefined,
    passes: [2][4]Delay = undefined,
    const Delay = struct { at: usize, len: usize, i: usize = 0, last: f32 = 0 };
    const comb_sizes = [8]usize{ 1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617 };
    const pass_sizes = [4]usize{ 556, 441, 341, 225 };
    fn size(frames: usize, side: usize, rate: f32) usize {
        return @max(1, @as(usize, @intFromFloat(rate)) * (frames + 23 * side) / 44100);
    }
    pub fn init(alloc: std.mem.Allocator, rate: f32) !Room {
        var r = Room{ .memory = undefined };
        var n: usize = 0;
        for (0..2) |side| {
            for (&r.combs[side], comb_sizes) |*c, frames| {
                c.* = .{ .at = n, .len = size(frames, side, rate) };
                n += c.len;
            }
            for (&r.passes[side], pass_sizes) |*c, frames| {
                c.* = .{ .at = n, .len = size(frames, side, rate) };
                n += c.len;
            }
        }
        r.memory = try alloc.alloc(f32, n);
        @memset(r.memory, 0);
        return r;
    }
    pub fn deinit(r: *Room, alloc: std.mem.Allocator) void {
        alloc.free(r.memory);
    }
    pub fn reset(r: *Room) void {
        @memset(r.memory, 0);
        for (&r.combs) |*side| for (side) |*c| {
            c.last = 0;
        };
    }
    /// A frozen room takes nothing in and loses nothing.
    pub fn tick(r: *Room, x: Pair, room: f32, damping: f32, width: f32, frozen: bool) Pair {
        const in = if (frozen) 0 else (x[0] + x[1]) * 0.015;
        const damp = if (frozen) 0 else damping * 0.4;
        const feedback = if (frozen) 1 else room * 0.28 + 0.7;
        var out: Pair = undefined;
        inline for (0..2) |side| {
            var y: f32 = 0;
            for (&r.combs[side]) |*c| {
                const cell = &r.memory[c.at + c.i];
                const old = cell.*;
                c.last = old * (1 - damp) + c.last * damp;
                cell.* = in + c.last * feedback;
                c.i = if (c.i + 1 == c.len) 0 else c.i + 1;
                y += old;
            }
            for (&r.passes[side]) |*c| {
                const cell = &r.memory[c.at + c.i];
                const old = cell.*;
                cell.* = y + old * 0.5;
                c.i = if (c.i + 1 == c.len) 0 else c.i + 1;
                y = old - y;
            }
            out[side] = y;
        }
        return out * both(1.5 * (1.0 + width)) + d.swap(out) * both(1.5 * (1.0 - width));
    }
};

pub const Params = struct {
    chorus: f32 = 0,
    rate: f32 = 0.5,
    depth: f32 = 0,
    echo: f32 = 0,
    feedback: f32 = 0,
    spread: f32 = 0,
    time: f32 = 0.5,
    sync: bool = true,
    reverb: f32 = 0,
    room: f32 = 0.42,
    damping: f32 = 0.58,
    distortion: f32 = 0,
    drive: f32 = 1,
    tone: f32 = 0,
    /// The second chain has a longer chorus and a shorter echo.
    second: bool = false,
};

pub const info = Info{ .name = "Z1 chain", .what = "Chorus to reverb", .words = "echo delay distortion", .cv = "Send", .params = &.{
    d.knob("CHORUS", 40),           d.Param{ .name = "CH RATE", .min = 5, .max = 400, .initial = 60, .log = true, .digits = 2 }, d.knob("CH DEPTH", 50),
    d.knob("ECHO", 30),             d.range("FEEDBACK", 0, 88, 40),                                                              d.knob("SPREAD", 0),
    d.knob("TIME", 45),             d.toggle("SYNC", true),                                                                      d.knob("REVERB", 35),
    d.knob("ROOM", 42),             d.knob("DAMP", 58),                                                                          d.knob("DISTORT", 0),
    d.tenths("DRIVE", 10, 120, 40), d.knob("TONE", 50),                                                                          d.choice("CHAIN", &.{ "A", "B" }, 0),
    d.knob("DRY", 100),
} };
p: Params = .{},
direct: f32 = 1,
rate: f32,
tempo: f32 = 120,
/// Left and right of the echo, and the chorus.
echo: []Pair,
chorus: []f32,
echo_at: usize = 0,
chorus_at: usize = 0,
phase: f32 = 0,
times: Pair = both(-1),
slew: f32,
alpha: f32 = 1,
tone: f32 = 0,
room: Room,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Chain {
    const echo = try alloc.alloc(Pair, @max(8, @as(usize, @intFromFloat(rate * 2.5))));
    errdefer alloc.free(echo);
    const chorus = try alloc.alloc(f32, @max(8, @as(usize, @intFromFloat(@as(f64, rate) * 0.060))));
    errdefer alloc.free(chorus);
    @memset(echo, both(0));
    @memset(chorus, 0);
    return .{ .rate = rate, .echo = echo, .chorus = chorus, .slew = 1 - @exp(-std.math.tau * 8.0 / rate), .room = try .init(alloc, rate) };
}
pub fn deinit(s: *Chain, alloc: std.mem.Allocator) void {
    alloc.free(s.echo);
    alloc.free(s.chorus);
    s.room.deinit(alloc);
}
pub fn begin(s: *Chain, p: Reader(info.params), c: *const Clock) void {
    s.direct = p.part("DRY");
    s.set(.{
        .chorus = p.part("CHORUS"),
        .rate = p.get("CH RATE"),
        .depth = p.part("CH DEPTH"),
        .echo = p.part("ECHO"),
        .feedback = p.part("FEEDBACK"),
        .spread = p.part("SPREAD"),
        .time = p.part("TIME"),
        .sync = p.on("SYNC"),
        .reverb = p.part("REVERB"),
        .room = p.part("ROOM"),
        .damping = p.part("DAMP"),
        .distortion = p.part("DISTORT"),
        .drive = p.get("DRIVE"),
        .tone = p.part("TONE"),
        .second = p.on("CHAIN"),
    }, c.tempo);
}
pub fn set(s: *Chain, p: Params, tempo: f32) void {
    s.p = p;
    s.tempo = tempo;
    s.alpha = std.math.clamp(1 - @exp(-std.math.tau * (450 + p.tone * (12000.0 - 450.0)) / s.rate), 0.001, 0.98);
}
/// Between two frames, `back` from the place that is written next.
fn between(comptime T: type, line: []const T, at: usize, back: f32) T {
    const n: f32 = @floatFromInt(line.len);
    var x = @as(f32, @floatFromInt(at)) - back;
    while (x < 0) x += n;
    const i = @as(usize, @intFromFloat(x)) % line.len;
    const f = x - @floor(x);
    const a = line[i];
    const b = line[(i + 1) % line.len];
    return if (T == f32) a + (b - a) * f else a + (b - a) * both(f);
}
pub fn tick(s: *Chain, x: Pair, _: Pair, cv: f32) Pair {
    return x * both(s.direct) + s.wet((x[0] + x[1]) * 0.5 * std.math.clamp(1 + cv, 0, 2));
}
pub fn wet(s: *Chain, in: f32) Pair {
    const p = &s.p;
    const x = std.math.clamp(in, -1.5, 1.5);
    s.phase += p.rate / s.rate;
    s.phase -= @floor(s.phase);
    const base: f32 = if (p.second) 0.0110 else 0.0085;
    const swing = @min(0.0015 + p.depth * 0.0075, base - 0.0012);
    const chorus = between(f32, s.chorus, s.chorus_at, @max(2, (base + @sin(s.phase * std.math.tau) * swing) * s.rate));
    s.chorus[s.chorus_at] = x + chorus * 0.18;
    s.chorus_at = (s.chorus_at + 1) % s.chorus.len;
    var out = Pair{ chorus, chorus * 0.72 - x * 0.18 } * both(p.chorus * (0.42 + p.depth * 0.28));

    const seconds = if (p.sync) 60 / std.math.clamp(s.tempo, 20, 300) * (0.125 + p.time * (1.5 - 0.125)) else 0.02 + p.time * (1.2 - 0.02);
    const frames = s.rate * seconds * @as(f32, if (p.second) 0.75 else 1);
    const top = @as(f32, @floatFromInt(s.echo.len)) - 2;
    const goal = Pair{ std.math.clamp(frames, 4, top), std.math.clamp(frames * (1 + p.spread * 0.5), 4, top) };
    if (s.times[0] < 0) s.times = goal;
    s.times += (goal - s.times) * both(s.slew);
    const echo = Pair{ between(Pair, s.echo, s.echo_at, s.times[0])[0], between(Pair, s.echo, s.echo_at, s.times[1])[1] };
    s.echo[s.echo_at] = d.limit(both(x) + d.swap(echo) * both(p.feedback), 1.2);
    s.echo_at = (s.echo_at + 1) % s.echo.len;
    out += echo * both(p.echo * 0.70);

    out += s.room.tick(both(x) + echo * both(0.12 * p.echo), p.room, p.damping, 0.86, false) * both(p.reverb * 0.56);

    s.tone += s.alpha * (std.math.tanh(x * p.drive) - s.tone);
    out += both(s.tone * p.distortion * 0.72);
    return d.limit(out, 1.2);
}
