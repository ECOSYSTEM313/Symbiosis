//! An exact-size mask keeps existing attacks as density increases. Each
//! alternate order has at most 64 positions and depends only on lane data.
const std = @import("std");
const music = @import("chrono");
pub const Mode = enum(u2) { classic, scatter, offbeat, burst };

pub fn bit(i: u8) u64 {
    return @as(u64, 1) << @intCast(i);
}

pub fn mask(mode: Mode, seed: u16, lane: usize, len: u8, density: u7) u64 {
    std.debug.assert(mode != .classic and len > 0 and len <= 64);
    const count = (@as(u16, len) * density + 50) / 100;
    if (count == 0) return 0;
    const salt: u32 = @intCast(256 + lane * 64);
    var order: [64]u8 = undefined;
    const groups = if (mode == .burst) (len + 2) / 3 else len;
    // Inside-out shuffle. A burst shuffles groups so that nearby attacks
    // land together. A seed-dependent rotation moves group boundaries.
    for (0..groups) |i| {
        const j = music.random(seed, salt + @as(u32, @intCast(i))) % (i + 1);
        if (i != j) order[i] = order[j];
        order[j] = @intCast(i);
    }
    var result: u64 = 0;
    switch (mode) {
        .classic => unreachable,
        .scatter => for (order[0..count]) |i| {
            result |= bit(i);
        },
        .offbeat => {
            // Eighth-note upbeats, then the other sixteenths, then beats.
            var remaining = count;
            for ([_]u8{ 2, 1, 3, 0 }) |phase| {
                for (order[0..groups]) |i| {
                    if (i % 4 != phase) continue;
                    result |= bit(i);
                    remaining -= 1;
                    if (remaining == 0) return result;
                }
            }
        },
        .burst => {
            const shift: u8 = @intCast(music.random(seed, salt + 512) % len);
            var remaining = count;
            for (order[0..groups]) |group| {
                const start = group * 3;
                for (start..@min(start + 3, len)) |i| {
                    result |= bit(@intCast((i + shift) % len));
                    remaining -= 1;
                    if (remaining == 0) return result;
                }
            }
        },
    }
    return result;
}

test "all density settings preserve existing hits and give the exact rounded count" {
    for ([_]Mode{ .scatter, .offbeat, .burst }) |mode| {
        for (1..65) |n| {
            var last: u64 = 0;
            for (0..101) |d| {
                const value = mask(mode, 8222, 1, @intCast(n), @intCast(d));
                try std.testing.expectEqual((n * d + 50) / 100, @popCount(value));
                try std.testing.expectEqual(last, value & last);
                if (n < 64) try std.testing.expectEqual(0, value >> @intCast(n));
                last = value;
            }
        }
    }
    try std.testing.expectEqual(0x4444, mask(.offbeat, 8222, 0, 16, 25));
}
