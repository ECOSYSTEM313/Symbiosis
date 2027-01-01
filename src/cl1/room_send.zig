//! Small stereo send for Morph. Four damped delay lines with orthogonal feedback.
const std = @import("std");
const Pair = @Vector(2, f32);
pub const Room = struct {
    data: [4][8192]f32 = undefined,
    length: [4]usize,
    head: [4]usize = @splat(0),
    damping: f32,
    low: [4]f32 = @splat(0),
    age: usize = 0,
    pub fn init(rate: f32) Room {
        var r = Room{ .length = undefined, .damping = 1 - @exp(-26000 / rate) };
        for (&r.length, [_]f32{ 0.0171, 0.0233, 0.0317, 0.0397 }) |*n, t| n.* = @intFromFloat(std.math.clamp(@round(rate * t), 1, 8192));
        return r;
    }
    pub fn reset(r: *Room) void {
        r.age = 0;
        r.head = @splat(0);
        r.low = @splat(0);
    }
    pub fn tick(r: *Room, dry: Pair, send: f32) Pair {
        if (send == 0 and r.age == 0) return dry;
        var sum: f32 = 0;
        for (&r.low, 0..) |*x, i| {
            const tap = if (r.age < r.length[i]) 0 else r.data[i][r.head[i]];
            x.* += r.damping * (tap - x.*);
            sum += x.*;
        }
        const x = r.low;
        inline for (&r.head, 0..) |*j, i| {
            const v = dry[i % 2] * send * 0.28 + 0.78 * (x[i] - sum * 0.5);
            r.data[i][j.*] = if (@abs(v) < 1e-18) 0 else v;
            j.* = (j.* + 1) % r.length[i];
        }
        r.age +|= 1;
        return dry + Pair{ x[0] + x[2], x[1] + x[3] };
    }
};

test "A3 send leaves dry intact, rings after release and resets without clearing buffers" {
    var room = Room.init(48000);
    const impulse = Pair{ 1, 1 };
    const zero = Pair{ 0, 0 };
    try std.testing.expectEqual(impulse, room.tick(impulse, 0));
    try std.testing.expectEqual(impulse, room.tick(impulse, 1));
    var energy: f32 = 0;
    for (0..96000) |i| {
        const x = room.tick(zero, 0);
        energy += @reduce(.Add, x * x);
        if (i > 94000) try std.testing.expect(@abs(x[0]) + @abs(x[1]) < 0.0001);
        if (i == 3000) {
            try std.testing.expect(energy > 0.001);
            room.reset();
            for (0..3000) |_| try std.testing.expectEqual(zero, room.tick(zero, 1));
            _ = room.tick(impulse, 1);
        }
    }
}
