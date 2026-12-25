//! Reads a sound at another rate than its own, for the network only knows 48 kHz.
//! Nothing moves by that: what is at a second here is there at the same second.
const std = @import("std");
const Rate = @This();

/// Zeros of the wave on either side of the middle, and places between two frames
/// for which the weights are ready.
const zeros = 48;
const places = 512;

/// Frames of the sound for each one that is read.
pace: f64,
/// Frames of the sound on either side of a place that count for it.
reach: usize,
/// For each place the weights of all these, or none if every frame stays as it is.
weights: []f32,

pub fn init(alloc: std.mem.Allocator, from: f64, to: f64) !Rate {
    const pace = from / to;
    if (pace == 1) return .{ .pace = 1, .reach = 0, .weights = &.{} };
    // Going down, everything goes that the new rate has no room for.
    const pass = @min(1, 1 / pace);
    const reach: usize = @intFromFloat(@ceil(zeros / pass));
    const wide = 2 * reach;
    const weights = try alloc.alloc(f32, (places + 1) * wide);
    for (0..places + 1) |p| {
        const row = weights[p * wide ..][0..wide];
        var all: f64 = 0;
        for (row, 0..) |*w, i| {
            const x = @as(f64, @floatFromInt(i)) - fl(reach - 1) - fl(p) / places;
            const edge = x / fl(reach);
            const y = std.math.pi * x * pass;
            const v = if (@abs(edge) >= 1) 0 else (if (y == 0) 1 else @sin(y) / y) * bessel(10 * @sqrt(1 - edge * edge));
            w.* = @floatCast(v);
            all += v;
        }
        for (row) |*w| w.* = @floatCast(w.* / all);
    }
    return .{ .pace = pace, .reach = reach, .weights = weights };
}
pub fn deinit(r: Rate, alloc: std.mem.Allocator) void {
    alloc.free(r.weights);
}
/// One value between the frames of a line. There is silence before and after it.
pub fn at(r: *const Rate, line: []const f32, place: f64) f32 {
    const whole = @floor(place);
    const first = @as(isize, @intFromFloat(whole)) - (@as(isize, @intCast(r.reach)) - 1);
    const wide = 2 * r.reach;
    if (r.reach == 0) return if (whole < 0 or whole >= fl(line.len)) 0 else line[@intFromFloat(whole)];
    const f = (place - whole) * places;
    const p: usize = @intFromFloat(f);
    const share: f32 = @floatCast(f - @floor(f));
    const a = r.weights[p * wide ..][0..wide];
    const b = r.weights[@min(p + 1, places) * wide ..][0..wide];
    if (first >= 0 and first + @as(isize, @intCast(wide)) <= line.len) return sum(line[@intCast(first)..][0..wide], a, b, share);
    var out: f32 = 0;
    for (a, b, 0..) |x, y, i| {
        const k = first + @as(isize, @intCast(i));
        if (k >= 0 and k < line.len) out += line[@intCast(k)] * (x + (y - x) * share);
    }
    return out;
}
fn sum(line: []const f32, a: []const f32, b: []const f32, share: f32) f32 {
    const n = 16;
    const V = @Vector(n, f32);
    var all: V = @splat(0);
    var i: usize = 0;
    while (i + n <= line.len) : (i += n) {
        const x: V = a[i..][0..n].*;
        const y: V = b[i..][0..n].*;
        all += @as(V, line[i..][0..n].*) * (x + (y - x) * @as(V, @splat(share)));
    }
    var out = @reduce(.Add, all);
    for (line[i..], a[i..], b[i..]) |v, x, y| out += v * (x + (y - x) * share);
    return out;
}
/// The modified Bessel function of order zero, for the window.
fn bessel(x: f64) f64 {
    var all: f64 = 1;
    var term: f64 = 1;
    for (1..40) |k| {
        term *= (x / 2 / fl(k)) * (x / 2 / fl(k));
        all += term;
    }
    return all;
}
fn fl(v: usize) f64 {
    return @floatFromInt(v);
}

test "a wave keeps its place and its height at every rate, there and back" {
    const alloc = std.testing.allocator;
    for ([_]f64{ 48000, 44100, 96000, 88200, 32000, 22050, 44056, 8000, 192000 }) |rate| {
        // Three waves, all of them well inside of what both rates have room for.
        const wave = struct {
            fn f(second: f64) f64 {
                var out: f64 = 0;
                for ([_]f64{ 60, 997, 3000 }) |hz| out += @sin(2 * std.math.pi * hz * second + hz);
                return out / 3;
            }
        }.f;
        const line = try alloc.alloc(f32, @intFromFloat(rate / 5));
        defer alloc.free(line);
        for (line, 0..) |*x, i| x.* = @floatCast(wave(fl(i) / rate));
        const there = try Rate.init(alloc, rate, 48000);
        defer there.deinit(alloc);
        const other = try alloc.alloc(f32, 9600);
        defer alloc.free(other);
        for (other, 0..) |*x, i| x.* = there.at(line, fl(i) * there.pace);
        for (other[1000..8600], 1000..) |x, i| try std.testing.expectApproxEqAbs(wave(fl(i) / 48000), x, 0.0001);
        const back = try Rate.init(alloc, 48000, rate);
        defer back.deinit(alloc);
        const n = line.len;
        for (line[n / 5 .. n - n / 5], n / 5..) |x, i| try std.testing.expectApproxEqAbs(x, back.at(other, fl(i) * back.pace), 0.0001);
        // Far outside there is nothing.
        try std.testing.expectEqual(0, there.at(line, -1000));
        try std.testing.expectEqual(0, there.at(line, fl(n) + 1000));
    }
}
test "what the new rate has no room for is gone" {
    const alloc = std.testing.allocator;
    var line: [20000]f32 = undefined;
    for (&line, 0..) |*x, i| x.* = @floatCast(@sin(2 * std.math.pi * 30_000 * fl(i) / 96000));
    const r = try Rate.init(alloc, 96000, 48000);
    defer r.deinit(alloc);
    for (500..9500) |i| try std.testing.expect(@abs(r.at(&line, fl(i) * 2)) < 0.0001);
}
