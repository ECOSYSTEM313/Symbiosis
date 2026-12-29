//! Sound from outside. A device writes it at its own pace, and playback reads
//! it at another one. Both know what the computer's clock showed, so playback
//! follows at a fixed distance, which is as short as the two allow.
const std = @import("std");
const sig = @import("signal.zig");
const Ring = @import("ring.zig").Ring;
const Atomic = @import("wide").Value;
const Inlet = @This();

pub const channels = sig.inputs;
pub const Alignment = @import("input_alignment.zig");
/// Channels are worked on eight at a time, and only as many as the device has.
const lanes = 8;
const Lane = @Vector(lanes, f32);
pub const Frame = [channels / lanes]Lane;
const nothing: Frame = @splat(@splat(0));
/// When a buffer was asked for, when it will be heard, and how long a frame of
/// it lasts. All times are ticks of the computer's clock.
pub const Clock = struct { now: u64, heard: u64, frame: f64 };
/// What a device is like. A new `run` begins whenever one is opened.
pub const Device = struct {
    run: u32,
    /// How long one of its frames lasts.
    frame: f64,
    count: u32,
    /// It has the same clock as what plays, frame by frame.
    same: bool = false,
};
/// One buffer of the device: its first frame, when that was heard outside, and
/// when all of it was here.
const Mark = struct { device: Device, first: u64, heard: u64, here: u64, frames: u32 };

const room = 1 << 15;
/// Frames on each side of a place that its value is made of.
const reach = 16;
const fine = 256;
var kernel: [reach * fine + 2]f32 = undefined;
/// Frames that a beginning fades in for.
const rise = 256;

// Written by the thread of the device.
alignment: Alignment = .{},
ring: [room]Frame = @splat(nothing),
written: Atomic(u64) = .init(0),
marks: Ring(Mark, 64) = .{},
// Read by the main thread.
/// Frames of the rack from what happens outside until it is heard, or 0 while
/// nothing comes in.
delay: Atomic(u32) = .init(0),
/// Set by the main thread: the frames that the converters take on both ways.
converters: Atomic(u32) = .init(0),
/// And those of the one that listens alone.
inward: Atomic(u32) = .init(0),
/// How often something was missing.
gaps: Atomic(u32) = .init(0),
/// Only a user-enabled run may provide control voltages or a tuning return.
cv_run: Atomic(u32) = .init(0),

/// The loudest of each channel since the main thread has asked last, as float bits.
levels: [channels]Atomic(u32) = @splat(.init(0)),

// Audio thread.
last: ?Mark = null,
/// Where the device began, or went on after it had lost something.
from: u64 = 0,
/// How much later than its last frame a buffer has arrived.
late: f64 = 0,
/// Where playback reads, how far it goes with each frame, and how much of that
/// makes up for the difference between the two clocks.
following: bool = false,
where: f64 = 0,
step: f64 = 1,
trim: f64 = 0,
/// Ticks from outside to the ear, a whole number of frames.
distance: f64 = 0,
/// The end of what is here during this buffer.
end: u64 = 0,
missed: bool = false,
risen: usize = 0,
/// How many channels there are, or were at the end.
heard: usize = 0,
/// What was heard last fades out if the sound stops in the middle.
ghost: Frame = nothing,
value: Frame = nothing,
/// What `at` has found.
tween: Frame = nothing,

/// Main thread, before anything is read.
pub fn prepare() void {
    const beta = 8.5;
    for (&kernel, 0..) |*k, i| {
        const x = @as(f64, @floatFromInt(i)) / fine;
        const inside = 1 - (x / reach) * (x / reach);
        const window = if (inside <= 0) 0 else bessel(beta * @sqrt(inside)) / bessel(beta);
        const wave = if (i == 0) 1 else if (i % fine == 0) 0 else @sin(std.math.pi * x) / (std.math.pi * x);
        k.* = @floatCast(wave * window);
    }
}
fn bessel(x: f64) f64 {
    var sum: f64 = 1;
    var part: f64 = 1;
    for (1..40) |k| {
        const f = x / 2 / @as(f64, @floatFromInt(k));
        part *= f * f;
        sum += part;
    }
    return sum;
}

/// The device's thread: a buffer whose first frame was heard at that time.
pub fn write(x: *Inlet, d: *const Device, heard: u64, here: u64, data: []const f32, stride: usize) void {
    const first = x.written.load(.monotonic);
    const frames = data.len / stride;
    const align_input = x.alignment.begin(d.run, d.count, heard, d.frame, data, stride);
    for (x.levels[0..@min(channels, d.count, stride)], 0..) |*level, c| {
        var peak: f32 = @bitCast(level.load(.monotonic));
        for (0..frames) |i| peak = @max(peak, @abs(data[i * stride + c]));
        level.store(@bitCast(peak), .monotonic);
    }
    for (0..frames) |i| {
        const f = &x.ring[@intCast((first + i) % room)];
        for (f[0..groups(d.count)], 0..) |*g, k| {
            var part: [lanes]f32 = @splat(0);
            for (&part, k * lanes..) |*y, c| if (c < d.count and c < stride) {
                const v = data[i * stride + c];
                y.* = if (std.math.isFinite(v)) v else 0;
            };
            g.* = part;
        }
        // One corrected stream feeds the resampler, monitor paths and recorder.
        if (align_input) x.alignment.adjust(@ptrCast(f));
    }
    x.written.store(first + frames, .release);
    _ = x.marks.push(.{ .device = d.*, .first = first, .heard = heard, .here = here, .frames = @intCast(frames) });
}

/// How many lanes so many channels need.
fn groups(count: usize) usize {
    return (@min(count, channels) + lanes - 1) / lanes;
}
fn between(from: u64, to: u64) f64 {
    return @floatFromInt(@as(i64, @bitCast(to -% from)));
}
/// Audio thread, once for each of its buffers. True if something comes in.
pub fn begin(x: *Inlet, clock: ?Clock, frames: usize) bool {
    while (x.marks.pop()) |m| {
        const old = x.last;
        if (old == null or old.?.device.run != m.device.run) {
            x.late = 0;
            x.distance = 0;
            x.from = m.first;
            x.following = false;
        } else if (@abs(between(old.?.heard, m.heard) - fl(m.first - old.?.first) * m.device.frame) > 96 * m.device.frame) {
            x.from = m.first;
            x.following = false;
        }
        x.last = m;
        x.heard = @min(channels, m.device.count);
        const over = between(m.heard, m.here) - fl(m.frames) * m.device.frame;
        x.late = @max(x.late * 0.9995, over);
    }
    x.end = x.written.load(.acquire);
    const c = clock orelse return x.stop();
    const m = x.last orelse return x.stop();
    const d = &m.device;
    const period = fl(m.frames) * d.frame;
    // It was closed, or somebody pulled the plug.
    if (between(m.here, c.now) > 8 * period + 2000 * c.frame) return x.stop();
    if (x.missed) x.following = false;
    x.missed = false;
    const ratio = c.frame / d.frame;
    // The last frame of this buffer is read now, and the newest one that is
    // here may be as old as a whole buffer of the device. If one comes very
    // late, that is an accident, and not worth waiting for every time.
    const need = between(c.now, c.heard) + fl(frames) * c.frame + period + @min(960 * c.frame, x.late) + (reach * @max(1, ratio) + 1) * d.frame + 32 * c.frame;
    if (!x.following) x.distance = @max(x.distance, @ceil(need / c.frame) * c.frame);
    // The device is a little faster or slower than it says.
    const goal = fl(m.first) + (between(m.heard, c.heard) - x.distance) / d.frame * (1 + x.trim / ratio);
    const off = goal - x.where;
    if (!x.following or @abs(off) * d.frame > 240 * c.frame) {
        x.following = true;
        x.where = if (d.same) @round(goal) else goal;
        x.step = if (d.same) 1 else ratio;
        x.trim = 0;
        x.ghost = x.value;
        x.risen = 0;
        x.delay.store(@intFromFloat(@round(x.distance / c.frame)), .release);
    } else if (!d.same) {
        // Slow enough that nobody hears it, and exact in the long run.
        const w = 2 * std.math.pi * 0.1 / 48000.0;
        x.trim += w * w * off * fl(frames);
        x.step = ratio + x.trim + 2 * w * off;
    }
    return true;
}
fn stop(x: *Inlet) bool {
    x.last = null;
    x.following = false;
    x.delay.store(0, .release);
    return false;
}
/// Audio thread: the next frames, which are written to `out`. Null if nothing is
/// there and the last of it has faded out.
pub fn read(x: *Inlet, out: *[channels][sig.block]f32, frames: usize) ?sig.Input {
    const cut: f32 = @floatCast(@min(1, 1 / x.step));
    const wide = reach * @max(1, x.step) + 1;
    const some = groups(x.heard);
    const run = x.cv_run.load(.acquire);
    const settled = run != 0 and x.risen == rise and for (x.ghost[0..some]) |g| {
        if (@reduce(.Max, @abs(g)) > 1e-6) break false;
    } else true;
    if (!x.following and x.risen == 0 and for (x.ghost[0..some]) |g| {
        if (@reduce(.Max, @abs(g)) >= 1e-9) break false;
    } else true) {
        x.ghost = nothing;
        x.value = nothing;
        return null;
    }
    for (0..frames) |i| {
        // A buffer that is written right now takes the place of the oldest.
        const over = x.where + wide >= fl(x.end) or x.where < fl(x.end) - (room - 4096);
        const here = x.following and !over and x.where >= fl(x.from) + wide;
        if (over and x.following) x.missed = true;
        if (!here and x.risen > 0) {
            x.ghost = x.value;
            x.risen = 0;
            if (over) _ = x.gaps.fetchAdd(1, .monotonic);
        }
        if (here) x.at(cut, some);
        const f = @as(f32, @floatFromInt(@min(rise, x.risen))) / rise;
        for (0..some) |g| {
            const y = x.ghost[g] + if (here) x.tween[g] * @as(Lane, @splat(f)) else @as(Lane, @splat(0));
            x.ghost[g] *= @splat(0.98);
            x.value[g] = y;
            for (out[g * lanes ..][0..lanes], @as([lanes]f32, y)) |*to, v| to[i] = v;
        }
        if (here) x.risen = @min(rise, x.risen + 1);
        x.where += x.step;
    }
    // Ordinary audio fades across gaps. A fading gate or a stale pitch
    // is a spurious control event, so withhold it until a full fresh block.
    return .{ .count = x.heard, .data = out, .cv_enabled = settled and
        x.risen == rise and x.following and !x.missed and x.last != null and x.last.?.device.run == run };
}
/// What is between the frames, for so many lanes.
fn at(x: *Inlet, cut: f32, some: usize) void {
    const whole = @floor(x.where);
    const n: u64 = @intFromFloat(whole);
    const f: f32 = @floatCast(x.where - whole);
    const sum = x.tween[0..some];
    if (f == 0 and cut == 1) return @memcpy(sum, x.ring[@intCast(n % room)][0..some]);
    @memset(sum, @splat(0));
    const side: usize = @intFromFloat(@ceil(reach / cut));
    for (0..side) |k| {
        const d: f32 = @floatFromInt(k);
        const before = weight((d + f) * cut);
        const after = weight((d + 1 - f) * cut);
        for (sum, x.ring[@intCast((n - k) % room)][0..some], x.ring[@intCast((n + 1 + k) % room)][0..some]) |*y, a, b| y.* += a * before + b * after;
    }
    for (sum) |*y| y.* *= @splat(cut);
}
fn weight(d: f32) Lane {
    if (d >= reach) return @splat(0);
    const p = d * fine;
    const i: usize = @intFromFloat(p);
    const a = kernel[i];
    return @splat(a + (kernel[i + 1] - a) * (p - @floor(p)));
}
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}

/// Two devices and their clocks, without any device.
const Room = struct {
    const second = 24_000_000.0;
    x: *Inlet,
    in: Device,
    /// Frames per second of the real clock.
    in_rate: f64,
    out_rate: f64,
    in_block: usize,
    out_block: usize,
    /// How long after its last frame a buffer of the input arrives, and how long
    /// before its first one a buffer of the output is asked for.
    after: f64 = 0.0008,
    ahead: f64 = 0.0125,
    in_at: u64 = 0,
    out_at: u64 = 0,
    random: std.Random.DefaultPrng = .init(1),
    /// The input lies still until then, and what it hears meanwhile is lost.
    frozen: f64 = 0,
    begins: f64 = 100,

    fn sound(t: f64) [4]f32 {
        return .{ @floatCast(0.5 * @sin(2 * std.math.pi * 997 * t)), @floatCast(0.3 * @sin(2 * std.math.pi * 5003 * t)), 0.25, 0 };
    }
    fn heardIn(r: *const Room, i: u64) f64 {
        return r.begins + fl(i) / r.in_rate;
    }
    /// One buffer of the output, after all of the input that is here by then.
    /// Returns when its first frame is heard.
    fn turn(r: *Room, out: [][channels]f32) !struct { f64, bool } {
        const heard = 100 + fl(r.out_at) / r.out_rate;
        const now = heard - r.ahead - 0.0004 * r.random.random().float(f64);
        while (true) {
            const n = r.in_block;
            const here = r.heardIn(r.in_at + n) + r.after + 0.0003 * r.random.random().float(f64);
            if (here > now) break;
            var data: [2048 * 4]f32 = undefined;
            for (0..n) |i| data[i * 4 ..][0..4].* = sound(r.heardIn(r.in_at + i));
            if (here >= r.frozen) r.x.write(&r.in, @intFromFloat(@round(r.heardIn(r.in_at) * second)), @intFromFloat(here * second), data[0 .. n * 4], 4);
            r.in_at += n;
        }
        const live = r.x.begin(.{ .now = @intFromFloat(now * second), .heard = @intFromFloat(@round(heard * second)), .frame = second / r.out_rate }, r.out_block);
        var done: usize = 0;
        while (done < r.out_block) {
            const n = @min(sig.block, r.out_block - done);
            var part: [channels][sig.block]f32 = undefined;
            const in = r.x.read(&part, n);
            for (0..n) |i| for (0..channels) |c| {
                out[done + i][c] = if (in) |y| y.data[c][i] else 0;
            };
            done += n;
        }
        r.out_at += r.out_block;
        return .{ heard, live };
    }
    fn tick(r: *const Room) f64 {
        return second / r.out_rate;
    }
};
const Case = struct { in: f64, out: f64, in_block: usize = 512, out_block: usize = 512, drift: f64 = 0, same: bool = false };
const cases = [_]Case{
    .{ .in = 48000, .out = 48000, .same = true },
    .{ .in = 48000, .out = 48000, .in_block = 64, .out_block = 128, .same = true },
    .{ .in = 48000, .out = 48000, .drift = 200 },
    .{ .in = 44100, .out = 48000, .in_block = 470, .drift = -80 },
    .{ .in = 48000, .out = 44100, .in_block = 1024, .drift = 50 },
    .{ .in = 96000, .out = 48000, .in_block = 1024, .out_block = 256, .drift = -150 },
    .{ .in = 16000, .out = 48000, .in_block = 160, .drift = 30 },
    .{ .in = 192000, .out = 44100, .in_block = 2048, .drift = 10 },
};
fn roomFor(x: *Inlet, c: Case) Room {
    const real = c.in * (1 + c.drift / 1e6);
    return .{ .x = x, .in = .{ .run = 1, .frame = Room.second / c.in, .count = 3, .same = c.same }, .in_rate = real, .out_rate = c.out, .in_block = c.in_block, .out_block = c.out_block };
}
test "what comes in is heard at a fixed distance, whatever the two clocks do" {
    const expect = std.testing.expect;
    prepare();
    const x = try std.testing.allocator.create(Inlet);
    defer std.testing.allocator.destroy(x);
    var out: [1024][channels]f32 = undefined;
    for (cases) |c| {
        x.* = .{};
        var r = roomFor(x, c);
        const buffers: usize = @intFromFloat(40 * c.out / fl(c.out_block));
        var worst: f64 = 0;
        var level: f64 = 0;
        for (0..buffers) |k| {
            const heard, _ = try r.turn(out[0..c.out_block]);
            // It needs a while to learn how far the clocks are apart.
            if (k * 4 < buffers * 3) continue;
            const distance = fl(x.delay.load(.monotonic)) / c.out;
            for (out[0..c.out_block], 0..) |y, i| {
                const want = Room.sound(heard + fl(i) / c.out - distance);
                for (0..3) |ch| worst = @max(worst, @abs(want[ch] - y[ch]));
                try expect(y[3] == 0);
                level = @max(level, @abs(y[0]));
            }
        }
        const delay = fl(x.delay.load(.monotonic)) / c.out;
        // Both buffers, the way to the ear, and little else.
        const least = r.ahead + (fl(c.in_block) / c.in + fl(c.out_block) / c.out);
        if (worst > 0.002 or delay > least + 0.0045 or delay < least) {
            std.debug.print("{d} to {d}: off by {d:.6}, {d:.2} ms instead of {d:.2} ms, {d} gaps\n", .{ c.in, c.out, worst, delay * 1000, least * 1000, x.gaps.load(.monotonic) });
            return error.TooFarOff;
        }
        try expect(level > 0.49 and x.gaps.load(.monotonic) == 0);
        if (c.same) try expect(worst < 0.00001);
    }
}
test "what the device loses is silent, and nothing clicks" {
    const expect = std.testing.expect;
    prepare();
    const x = try std.testing.allocator.create(Inlet);
    defer std.testing.allocator.destroy(x);
    var out: [1024][channels]f32 = undefined;
    for (cases) |c| {
        x.* = .{};
        var r = roomFor(x, c);
        const buffers: usize = @intFromFloat(4 * c.out / fl(c.out_block));
        var before: f32 = 0;
        var quiet: usize = 0;
        var delays: [2]u32 = undefined;
        for (0..buffers) |k| {
            if (k == buffers / 2) {
                delays[0] = x.delay.load(.monotonic);
                r.frozen = 100 + fl(r.out_at) / c.out + 0.06;
            }
            _ = try r.turn(out[0..c.out_block]);
            for (out[0..c.out_block]) |y| {
                // The third channel stands still, so any step in it is a click.
                try expect(@abs(y[2] - before) < 0.012 and @abs(y[2]) < 0.2501);
                before = y[2];
                quiet += @intFromBool(k > buffers / 2 and @abs(y[2]) < 0.001);
            }
        }
        delays[1] = x.delay.load(.monotonic);
        try expect(@abs(before - 0.25) < 0.0001);
        // As long as it was away, and not much longer. A track that records at
        // that moment stays in time.
        const away = fl(quiet) / c.out;
        if (away < 0.03 or away > 0.12 or delays[1] < delays[0] or fl(delays[1] - delays[0]) > 0.006 * c.out) {
            std.debug.print("{d} to {d}: away for {d:.1} ms, {any} frames\n", .{ c.in, c.out, away * 1000, delays });
            return error.TooFarOff;
        }
    }
}
test "a device closes, and another one takes its place" {
    const expect = std.testing.expect;
    prepare();
    const x = try std.testing.allocator.create(Inlet);
    defer std.testing.allocator.destroy(x);
    x.* = .{};
    var out: [1024][channels]f32 = undefined;
    // Nothing is there yet.
    var part: [channels][sig.block]f32 = undefined;
    try expect(!x.begin(null, 64) and x.read(&part, 64) == null);
    var r = roomFor(x, cases[0]);
    for (0..20) |_| _ = try r.turn(out[0..512]);
    try expect(x.read(&part, 1).?.count == 3 and x.delay.load(.monotonic) > 0);
    r.frozen = 1e9;
    for (0..20) |_| _ = try r.turn(out[0..512]);
    try expect(x.read(&part, 64) == null and x.delay.load(.monotonic) == 0);
    for (out[0..512]) |y| for (y) |v| try expect(v == 0);
    // Slower, with one channel.
    const frames = r.out_at;
    r = roomFor(x, cases[3]);
    r.in.run = 2;
    r.in.count = 1;
    r.out_at = frames;
    r.begins = 100 + fl(frames) / 48000;
    const gaps = x.gaps.load(.monotonic);
    for (0..20) |_| _ = try r.turn(out[0..512]);
    try expect(x.heard == 1 and x.gaps.load(.monotonic) == gaps);
    var top: f32 = 0;
    for (out[0..512]) |y| {
        top = @max(top, @abs(y[0]));
        try expect(y[1] == 0 and y[2] == 0);
    }
    try expect(top > 0.45);
}

test "input alignment passes corrected channels to the shared monitor and recorder stream" {
    const x = try std.testing.allocator.create(Inlet);
    defer std.testing.allocator.destroy(x);
    x.* = .{};
    const d = Device{ .run = 1, .count = 4, .frame = 1, .same = true };
    const widths = [_]u16{ 2, 1, 1 };
    try x.alignment.configure(&widths, &.{ 0, 0, 0 });
    try x.alignment.arm(&.{ 2, 1, 1 });
    var random: std.Random.DefaultPrng = .init(42);
    var ref: [16384 + 80]f32 = undefined;
    for (&ref) |*v| v.* = random.random().float(f32) - 0.5;
    var out: [channels][sig.block]f32 = undefined;
    var data: [sig.block * 4]f32 = undefined;
    var level: f32 = 0;
    for (0..16384 / sig.block) |block| {
        const first = block * sig.block;
        for (0..sig.block) |i| {
            const n = first + i;
            const pair = ref[n + 49];
            data[4 * i ..][0..4].* = .{ -pair, pair, ref[n], ref[n + 80] };
        }
        const tick = 1000 + first;
        const now = tick + sig.block;
        x.write(&d, tick, now, &data, 4);
        try std.testing.expect(x.begin(.{ .now = now, .heard = now, .frame = 1 }, sig.block));
        const input = x.read(&out, sig.block).?;
        if (first + sig.block == 8192) {
            const delays = (try x.alignment.poll()).?;
            try std.testing.expectEqualSlices(u16, &.{ 49, 0, 80 }, delays[0..3]);
            try x.alignment.configure(&widths, delays[0..3]);
        }
        if (first < 9200) continue;
        for (0..sig.block) |i| {
            const v = input.data[2][i];
            level = @max(level, @abs(v));
            try std.testing.expectEqual(v, -input.data[0][i]);
            try std.testing.expectEqual(v, input.data[1][i]);
            try std.testing.expectEqual(v, input.data[3][i]);
        }
    }
    try std.testing.expect(level > 0.45);
}
