//! The echo and the reverb of the Wolf 16 sampler, which keep everything in
//! 16 bits, as the sound chip of a console from the nineties does.
//! Ported from github.com/deastrobooking/Wolf-16-Sampler. The filter in the
//! echo is new here: eight taps, as that chip has them.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Wolf = @This();
const Frame = [2]i16;

const seconds = [4]f32{ 0.089, 0.127, 0.163, 0.211 };
/// Kilobytes of echo memory. The original has 16.
const sizes = [_][]const u8{ "16 KB", "32 KB", "64 KB", "128 KB", "256 KB" };
const small = 4096;
/// In parts of 128.
const filters = [_][8]f32{
    .{ 127, 0, 0, 0, 0, 0, 0, 0 },
    .{ 12, 33, 43, 43, 19, -2, -13, -7 },
    .{ 88, -65, -37, -16, -2, 7, 12, 12 },
    .{ 52, 51, 0, -39, -27, 1, -4, -21 },
};
/// The most that each filter raises any tone, by which its feedback is held
/// back.
const peaks = blk: {
    @setEvalBranchQuota(100000);
    var a: [filters.len]f32 = undefined;
    for (&a, filters) |*top, taps| {
        var most: f64 = 1;
        for (0..65) |i| {
            var re: f64 = 0;
            var im: f64 = 0;
            for (taps, 0..) |c, k| {
                const angle = std.math.pi * @as(f64, i * k) / 64.0;
                re += c / 128.0 * @cos(angle);
                im += c / 128.0 * @sin(angle);
            }
            most = @max(most, @sqrt(re * re + im * im));
        }
        top.* = @floatCast(most);
    }
    break :blk a;
};

echo: []Frame,
echo_at: usize = 0,
/// The four delays of the reverb, one after the other.
memory: []Frame,
rooms: [4]struct { at: usize, len: usize, i: usize = 0, last: Pair = both(0) },
past: [8]Pair = @splat(both(0)),
past_at: usize = 0,
p: Params = .{},
pub const Params = struct {
    echo: f32 = 0.16,
    feedback: f32 = 0.28,
    space: f32 = 0.42,
    reverb: f32 = 0.10,
    tone: f32 = 0.86,
    dry: f32 = 1,
    /// Off in the original.
    filter: ?usize = null,
    frames: usize = small,
};
pub const info = Info{ .name = "Wolf 16 echo", .what = "Echo and reverb", .words = "delay 16-bit", .cv = "Space", .params = &.{
    d.knob("ECHO", 35),                                                d.range("FEEDBACK", -94, 94, 45), d.knob("SPACE", 60),
    d.knob("REVERB", 30),                                              d.knob("TONE", 86),               d.choice("MEMORY", &sizes, 3),
    d.choice("FILTER", &.{ "Off", "Flat", "Low", "High", "Band" }, 2), d.knob("DRY", 100),
} };

pub fn init(alloc: std.mem.Allocator, rate: f32) !Wolf {
    const echo = try alloc.alloc(Frame, small << (sizes.len - 1));
    errdefer alloc.free(echo);
    @memset(echo, .{ 0, 0 });
    var s = Wolf{ .echo = echo, .memory = undefined, .rooms = undefined };
    var n: usize = 0;
    for (&s.rooms, seconds) |*r, t| {
        r.* = .{ .at = n, .len = @max(64, @as(usize, @intFromFloat(@ceil(@as(f64, rate) * t)))) };
        n += r.len;
    }
    s.memory = try alloc.alloc(Frame, n);
    @memset(s.memory, .{ 0, 0 });
    return s;
}
pub fn deinit(s: *Wolf, alloc: std.mem.Allocator) void {
    alloc.free(s.echo);
    alloc.free(s.memory);
}
pub fn begin(s: *Wolf, p: Reader(info.params), _: *const Clock) void {
    const filter = p.pick("FILTER");
    s.p = .{ .echo = p.part("ECHO"), .feedback = p.part("FEEDBACK"), .space = p.part("SPACE"), .reverb = p.part("REVERB"), .tone = p.part("TONE"), .dry = p.part("DRY"), .filter = if (filter == 0) null else filter - 1, .frames = @as(usize, small) << @intCast(p.pick("MEMORY")) };
    if (s.echo_at >= s.p.frames) s.echo_at = 0;
}
fn load(x: Frame) Pair {
    return Pair{ @floatFromInt(x[0]), @floatFromInt(x[1]) } / both(32768);
}
fn store(x: Pair) Frame {
    const y = @round(d.limit(x, 1) * both(32767));
    return if (std.math.isNan(y[0] + y[1])) .{ 0, 0 } else .{ @intFromFloat(y[0]), @intFromFloat(y[1]) };
}
pub fn tick(s: *Wolf, x: Pair, _: Pair, cv: f32) Pair {
    const p = &s.p;
    const space = std.math.clamp(p.space + cv, 0, 1);
    const n = p.frames;
    const back = std.math.clamp(@as(usize, @intFromFloat(32 + space * space * @as(f32, @floatFromInt(n - 33)))), 32, n - 1);
    var old = load(s.echo[(s.echo_at + n - back) % n]);
    var feedback = p.feedback;
    if (p.filter) |f| {
        s.past_at = (s.past_at + 7) % 8;
        s.past[s.past_at] = old;
        old = both(0);
        for (filters[f], 0..) |c, i| old += s.past[(s.past_at + i) % 8] * both(c / 128.0);
        feedback /= peaks[f];
    }
    s.echo[s.echo_at] = store(x + old * both(feedback));
    s.echo_at = (s.echo_at + 1) % n;
    const heard = x + old * both(p.echo);

    const room = 0.38 + space * 0.52;
    const damp = both(0.06 + p.tone * 0.32);
    var wet = both(0);
    for (&s.rooms, 0..) |*r, i| {
        const len: f32 = @floatFromInt(r.len);
        const least = std.math.clamp(@as(usize, @intFromFloat(len * 0.24)), 4, r.len - 1);
        const far = std.math.clamp(least + @as(usize, @intFromFloat(space * space * @as(f32, @floatFromInt(r.len - least - 1)))), 4, r.len - 1);
        const cells = s.memory[r.at..][0..r.len];
        r.last += (load(cells[(r.i + r.len - far) % r.len]) - r.last) * damp;
        const turn: Pair = if (i % 2 == 0) .{ 1, -1 } else .{ -1, 1 };
        wet += r.last * both(0.56) + d.swap(r.last) * both(0.10) * turn;
        cells[r.i] = store(heard * both(0.46) + (r.last + d.swap(r.last) * both(0.14) * turn) * both(room));
        r.i = if (r.i + 1 == r.len) 0 else r.i + 1;
    }
    return x * both(p.dry) + old * both(p.echo) + wet * both(0.25 * p.reverb);
}
