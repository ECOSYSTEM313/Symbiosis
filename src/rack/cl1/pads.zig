//! S5.4 shared vector, seeded step sequencer and extended pad envelope.
const std = @import("std");
pub fn unit(x: f32) f32 {
    return std.math.clamp(x, 0, 1);
}
pub fn weights(x: f32, y: f32, depth: f32) [4]f32 {
    const a = unit(x);
    const b = unit(y);
    const d = unit(depth);
    var w = [_]f32{ (1 - a) * (1 - b), a * (1 - b), (1 - a) * b, a * b };
    for (&w) |*v| v.* = 1 + d * (@sqrt(v.*) - 1);
    return w;
}
pub const Pattern = struct {
    phase: f64 = 0,
    index: u3 = 0,
    seed: u32 = 0,
    target: f32 = 0,
    value: f32 = 0,
    first: bool = true,
    pub fn advance(s: *Pattern, cycles: f64, steps: [8]f32, chance: f32, glide: f32) f32 {
        if (s.first or s.phase >= 1) {
            if (!s.first) {
                s.index +%= 1;
                s.phase -= 1;
            }
            s.first = false;
            s.seed = s.seed *% 1664525 +% 1013904223;
            const draw = @as(f32, @floatFromInt(s.seed >> 8)) / 16777216;
            if (draw < chance) s.target = steps[s.index];
        }
        s.phase += cycles;
        s.value += (s.target - s.value) * unit(glide);
        return s.value;
    }
};
pub const Times = struct { delay: f32 = 0, attack: f32 = 0.4, hold: f32 = 0, decay: f32 = 1, sustain: f32 = 0.7, rise: f32 = 2, late: f32 = 0.8, release: f32 = 2, curve: f32 = 0 };
pub const Envelope = struct {
    stage: enum { idle, delay, attack, hold, decay, rise, sustain, release } = .idle,
    phase: f64 = 0,
    from: f32 = 0,
    value: f32 = 0,
    pub fn start(e: *Envelope) void {
        e.* = .{ .stage = .delay };
    }
    pub fn off(e: *Envelope) void {
        if (e.stage == .idle or e.stage == .release) return;
        e.from = e.value;
        e.phase = 0;
        e.stage = .release;
    }
    pub fn tick(e: *Envelope, t: Times, dt: f32) f32 {
        while (true) {
            const duration = switch (e.stage) {
                .idle => return 0,
                .delay => t.delay,
                .attack => t.attack,
                .hold => t.hold,
                .decay => t.decay,
                .rise => t.rise,
                .sustain => {
                    e.value = t.late;
                    return e.value;
                },
                .release => t.release,
            };
            const end: f32 = switch (e.stage) {
                .attack, .hold => 1,
                .decay => t.sustain,
                .rise => t.late,
                else => 0,
            };
            if (duration > 0) e.phase += dt / duration;
            const f: f32 = @floatCast(@min(1, e.phase));
            e.value = e.from + (end - e.from) * f * (1 + t.curve * (1 - f));
            if (duration > 0 and e.phase < 1) return e.value;
            e.value = end;
            e.phase = 0;
            e.from = end;
            e.stage = switch (e.stage) {
                .delay => .attack,
                .attack => .hold,
                .hold => .decay,
                .decay => .rise,
                .rise => .sustain,
                .release => .idle,
                else => unreachable,
            };
            if (duration > 0) return e.value;
        }
    }
};
test "S5.4 vector corners, seeded probability and hold" {
    try std.testing.expectEqualDeep([4]f32{ 0, 0, 1, 0 }, weights(0, 1, 1));
    var a = Pattern{ .seed = 37 };
    var b = a;
    const seq = [_]f32{ 1, -1, 0.5, -0.5, 0, 1, 0, 1 };
    var skipped = false;
    for (0..128) |i| {
        const x = a.advance(1, seq, 0.51, 1);
        try std.testing.expectEqual(x, b.advance(1, seq, 0.51, 1));
        skipped = skipped or x != seq[i % 8];
    }
    try std.testing.expect(skipped);
    const old = a.value;
    try std.testing.expectEqual(old, a.advance(1, seq, 0, 1));
}
test "S5.4 early key up releases from current attack level" {
    var e = Envelope{};
    e.start();
    const x = e.tick(.{}, 0.1);
    e.off();
    try std.testing.expect(x > 0 and x < 1 and e.tick(.{}, 0.1) < x);
    for (0..25) |_| _ = e.tick(.{}, 0.1);
    try std.testing.expect(e.stage == .idle and e.value == 0);
}

test "S5.4 pad envelope delays, holds, dips, swells and releases" {
    const t = Times{ .delay = 1, .attack = 1, .hold = 1, .decay = 1, .sustain = 0.25, .rise = 1, .late = 0.875, .release = 1 };
    var e = Envelope{};
    e.start();
    for ([_]f32{ 0, 1, 1, 0.25, 0.875, 0.875 }) |level| {
        for (0..8) |_| _ = e.tick(t, 0.125);
        try std.testing.expectEqual(level, e.value);
    }
    e.off();
    for (0..8) |_| _ = e.tick(t, 0.125);
    try std.testing.expectEqual(@as(f32, 0), e.value);
}
