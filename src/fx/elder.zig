//! What the drums of Box Elder go through together: age, feedback, one side
//! turned by the other, a filter, a delay and a reverb.
//! Ported from github.com/deastrobooking/Box_Elder.
const std = @import("std");
const d = @import("dsp.zig");
const Room = @import("z1.zig").Room;
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Elder = @This();

pub const Params = struct {
    age: f32 = 0,
    feedback: f32 = 0,
    crossmod: f32 = 0,
    shift: f32 = 0,
    cutoff: f32 = 20000,
    reso: f32 = 0,
    seconds: f32 = 0.25,
    again: f32 = 0.25,
    delay: f32 = 0,
    size: f32 = 0.5,
    damping: f32 = 0.35,
    reverb: f32 = 0,
};
pub const info = Info{ .name = "Box Elder bus", .what = "Delay, reverb", .words = "echo filter age", .cv = "Cutoff", .params = &.{
    d.knob("AGE", 12),                  d.range("FEEDBACK", 0, 95, 10),      d.knob("CROSSMOD", 0),
    d.knob("SHIFT", 0),                 d.curved("CUTOFF", 20, 20000, 9000), d.knob("RESO", 3),
    d.choice("SYNC", &d.sync_names, 6), d.curved("DLY MS", 10, 1500, 250),   d.range("DLY FB", 0, 95, 30),
    d.knob("DELAY", 20),                d.knob("SIZE", 50),                  d.knob("DAMP", 35),
    d.knob("REVERB", 8),
} };
rate: f32,
p: Params = .{},
line: d.Line,
room: Room,
held: Pair = both(0),
count: i32 = 0,
back: Pair = both(0),
phase: f32 = 0,
stages: [2]d.Svf = @splat(.{}),
setup: d.Svf.Setup = .{},
filtered: bool = false,
frames: usize = 1,
/// The CV of the last frame.
bend: f32 = 0,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Elder {
    var line = try d.Line.init(alloc, rate * 1.6);
    errdefer line.deinit(alloc);
    return .{ .rate = rate, .line = line, .room = try .init(alloc, rate) };
}
pub fn deinit(s: *Elder, alloc: std.mem.Allocator) void {
    s.line.deinit(alloc);
    s.room.deinit(alloc);
}
pub fn begin(s: *Elder, p: Reader(info.params), c: *const Clock) void {
    const sync = p.pick("SYNC");
    s.set(.{
        .age = p.part("AGE"),
        .feedback = p.part("FEEDBACK"),
        .crossmod = p.part("CROSSMOD"),
        .shift = p.part("SHIFT"),
        .cutoff = std.math.clamp(p.get("CUTOFF") * @exp2(s.bend * 4), 20, 20000),
        .reso = p.part("RESO"),
        .seconds = if (sync == 0) p.get("DLY MS") / 1000 else std.math.clamp(d.lengths[sync - 1] * 60 / c.tempo, 0.01, 1.5),
        .again = p.part("DLY FB"),
        .delay = p.part("DELAY"),
        .size = p.part("SIZE"),
        .damping = p.part("DAMP"),
        .reverb = p.part("REVERB"),
    });
}
pub fn set(s: *Elder, p: Params) void {
    s.p = p;
    s.filtered = p.cutoff < s.rate * 0.475 and !d.open(p.cutoff) or p.reso > 0.0001;
    s.setup = .init(.low, p.cutoff, std.math.clamp(0.5 + p.reso * 19.5, 0.5, 20), 0, s.rate);
    s.frames = @max(1, @as(usize, @intFromFloat(@round(p.seconds * s.rate))));
}
pub fn tick(s: *Elder, in: Pair, _: Pair, cv: f32) Pair {
    const p = &s.p;
    s.bend = cv;
    var x = in;
    if (p.age > 0) {
        // Fewer samples of fewer bits.
        if (s.count <= 0) {
            const steps = both(@floatFromInt(@as(u32, 1) << @intCast(std.math.clamp(@as(i32, @intFromFloat(16 - p.age * 12)), 4, 16))));
            s.held = @round(x * steps) / steps;
            s.count = 1 + @as(i32, @intFromFloat(p.age * 15));
        }
        s.count -= 1;
        x = s.held;
    }
    if (p.feedback > 0) {
        x += both(p.feedback) * s.back;
        s.back = d.limit(x, 1);
    }
    if (p.crossmod > 0.0001) x += (x * d.tanh(d.swap(x) * both(3)) - x) * both(p.crossmod);
    if (p.shift > 0.0001) {
        const step = std.math.tau * (18 + p.shift * p.shift * 1600) / s.rate;
        s.phase += step;
        if (s.phase >= std.math.tau) s.phase -= std.math.tau;
        x += (x * both(@cos(s.phase)) + d.swap(x) * Pair{ -1, 1 } * both(@sin(s.phase)) - x) * both(p.shift);
    }
    if (s.filtered) x = d.limit(s.stages[1].tick(&s.setup, d.tanh(s.stages[0].tick(&s.setup, x))), 1.5);
    const old = s.line.tap(s.frames - 1);
    s.line.push(d.limit(x + old * both(p.again), 1));
    x += old * both(p.delay);
    return x + s.room.tick(x, p.size, p.damping, 1, false) * both(p.reverb);
}
