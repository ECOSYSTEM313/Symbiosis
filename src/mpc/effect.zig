//! An effect of Symbiosis on its own, without the rack around it. That keeps a plug-in as
//! small as the effect is. It gets its settings and the time the way the rack gives them,
//! so it sounds the same.
const std = @import("std");
const fx = @import("fx");
const List = @import("list.zig");
const Song = @import("shell.zig").Song;
const Pair = @Vector(2, f32);
const Atomic = std.atomic.Value;
/// The rack hands out its sound in blocks of this many frames.
const block = 64;

/// The settings in the order that an MPC keeps for good: how much of the effect is heard,
/// if that can be chosen, and then its own. New ones may only come after all others. How
/// far a CV cable reaches is left out, because there are no cables.
pub fn settings(comptime kind: fx.Kind) []const usize {
    return comptime blk: {
        const T = fx.Effect(kind);
        var order: [T.list.len]usize = undefined;
        var n: usize = 0;
        if (T.mix_slot) |i| {
            order[0] = i;
            n = 1;
        }
        for (0..T.info.params.len) |i| {
            if (T.mix_slot == i) continue;
            order[n] = i;
            n += 1;
        }
        const out = order[0..n].*;
        break :blk &out;
    };
}
pub fn textOf(p: *const fx.Param, value: f32, buf: *[24]u8) []const u8 {
    const v = @round(value);
    if (p.labels) |all| return all[@min(all.len - 1, @as(usize, @intFromFloat(@max(0, v))))];
    if (p.digits == 0) return std.fmt.bufPrint(buf, "{d}", .{@as(i32, @intFromFloat(v))}) catch "";
    return std.fmt.bufPrint(buf, "{d:.[1]}", .{ v / std.math.pow(f32, 10, @floatFromInt(p.digits)), @as(usize, p.digits) }) catch "";
}
/// Where a value is on the way of its knob, and back. The value of a knob that goes by
/// ratios is its logarithm here, because that is what glides.
fn scaleOf(p: *const fx.Param) [2]f32 {
    const low: f32 = @floatFromInt(p.min);
    const high: f32 = @floatFromInt(p.max);
    return if (p.log) .{ @log2(low), @log2(high) } else .{ low, high };
}
pub fn placeAt(p: *const fx.Param, share: f32) f32 {
    const low, const high = scaleOf(p);
    const x = low + std.math.clamp(share, 0, 1) * (high - low);
    return if (p.labels != null) @round(x) else x;
}
pub fn valueAt(p: *const fx.Param, share: f32) f32 {
    const x = placeAt(p, share);
    return if (p.log) @exp2(x) else x;
}
pub fn shareOf(p: *const fx.Param, value: f32) f32 {
    const low, const high = scaleOf(p);
    return std.math.clamp(((if (p.log) @log2(value) else value) - low) / (high - low), 0, 1);
}

pub fn Effect(comptime kind: fx.Kind) type {
    return struct {
        const Self = @This();
        pub const about = List.aboutOf(@tagName(kind));
        const Own = fx.Effect(kind);
        const params = Own.list;
        const order = settings(kind);
        alloc: std.mem.Allocator,
        rate: f32,
        own: *Own,
        shares: [order.len]Atomic(f32),
        // Audio thread. The values glide as they do in the rack.
        places: [params.len]f32,
        values: [params.len]f32 = undefined,

        pub fn create(alloc: std.mem.Allocator, rate: f64) !*Self {
            const s = try alloc.create(Self);
            errdefer alloc.destroy(s);
            s.* = .{ .alloc = alloc, .rate = @floatCast(rate), .own = try .create(alloc, @floatCast(rate)), .shares = undefined, .places = undefined };
            for (&s.shares, order) |*x, i| x.* = .init(shareOf(&params[i], @floatFromInt(params[i].initial)));
            s.land();
            return s;
        }
        pub fn destroy(s: *Self) void {
            s.own.destroy(s.alloc);
            s.alloc.destroy(s);
        }
        /// While nobody plays: the rate of the MPC, and nothing left of what was before.
        pub fn prepare(s: *Self, rate: f64) !void {
            if (s.rate == @as(f32, @floatCast(rate))) return;
            const other = try Own.create(s.alloc, @floatCast(rate));
            s.own.destroy(s.alloc);
            s.own = other;
            s.rate = @floatCast(rate);
            s.land();
        }
        fn land(s: *Self) void {
            for (&s.places, &params) |*x, *p| x.* = placeAt(p, shareOf(p, @floatFromInt(p.initial)));
            for (order, &s.shares) |i, *x| s.places[i] = placeAt(&params[i], x.load(.monotonic));
        }
        pub fn count(_: *const Self) usize {
            return order.len;
        }
        pub fn name(_: *const Self, k: usize) []const u8 {
            return params[order[k]].name;
        }
        pub fn share(s: *const Self, k: usize) f32 {
            return s.shares[k].load(.monotonic);
        }
        pub fn set(s: *Self, k: usize, x: f32) void {
            s.shares[k].store(x, .monotonic);
        }
        pub fn say(_: *const Self, k: usize, x: f32, buf: *[24]u8) []const u8 {
            const p = &params[order[k]];
            return textOf(p, valueAt(p, x), buf);
        }
        /// Not if the sound comes out later or earlier with it.
        pub fn moves(_: *const Self, k: usize) bool {
            return !params[order[k]].fixed;
        }
        pub fn late(s: *const Self) u32 {
            var values: [params.len]f32 = undefined;
            for (&values, &params) |*v, *p| v.* = @floatFromInt(p.initial);
            for (order, &s.shares) |i, *x| values[i] = valueAt(&params[i], x.load(.monotonic));
            return Own.behind(&values, s.rate);
        }
        pub fn message(_: *Self, _: usize, _: [3]u8) void {}
        pub fn tend(_: *Self) void {}

        pub fn save(s: *Self, out: *std.Io.Writer) !void {
            for (order, &s.shares) |i, *x| try out.print("{d} {s}\n", .{ x.load(.monotonic), params[i].name });
        }
        /// Settings that it does not know are left out, and those that are missing begin
        /// where a new one does.
        pub fn load(s: *Self, text: []const u8) !void {
            var found: [order.len]f32 = undefined;
            for (&found, order) |*x, i| x.* = shareOf(&params[i], @floatFromInt(params[i].initial));
            var lines = std.mem.tokenizeScalar(u8, text, '\n');
            while (lines.next()) |line| {
                const at = std.mem.findScalar(u8, line, ' ') orelse return error.NotOurs;
                const x = std.fmt.parseFloat(f32, line[0..at]) catch return error.NotOurs;
                if (!(x >= 0 and x <= 1)) return error.NotOurs;
                for (&found, order) |*to, i| if (std.mem.eql(u8, params[i].name, line[at + 1 ..])) {
                    to.* = x;
                };
            }
            for (&s.shares, found) |*x, v| x.store(v, .monotonic);
        }

        pub fn run(s: *Self, song: Song, frames: usize, in: [2]?[*]const f32, out: [2][*]f32) void {
            const step = song.tempo / 60 / @as(f64, s.rate);
            var at: usize = 0;
            while (at < frames) {
                const n = @min(block, frames - at);
                const reach = 1 - @exp(-@as(f32, @floatFromInt(n)) / (0.008 * s.rate));
                for (order, &s.shares) |i, *x| {
                    const p = &params[i];
                    const target = placeAt(p, x.load(.monotonic));
                    const here = &s.places[i];
                    const near: f32 = if (p.log) 0.001 else 0.01;
                    if (p.labels != null or !(@abs(target - here.*) > near)) here.* = target else here.* += (target - here.*) * reach;
                }
                for (&s.values, s.places, &params) |*v, x, *p| v.* = if (p.log) @exp2(x) else x;
                const clock = fx.Clock{
                    .rate = s.rate,
                    .tempo = @floatCast(song.tempo),
                    .playing = song.playing,
                    .position = song.beat + @as(f64, @floatFromInt(at)) * step,
                    .step = step,
                    .frames = n,
                };
                s.own.begin(&s.values, &clock);
                var x: [block]Pair = @splat(@splat(0));
                var y: [block]Pair = undefined;
                if (in[0]) |left| if (in[1]) |right| for (x[0..n], left[at..][0..n], right[at..][0..n]) |*to, l, r| {
                    to.* = .{ if (std.math.isFinite(l)) l else 0, if (std.math.isFinite(r)) r else 0 };
                };
                s.own.run(&s.values, &.{ .audio = x[0..n], .clock = &clock }, y[0..n], null);
                for (out[0][at..][0..n], out[1][at..][0..n], y[0..n]) |*l, *r, v| {
                    l.* = v[0];
                    r.* = v[1];
                }
                at += n;
            }
        }
    };
}
