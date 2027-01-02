//! Two stereo memories with independent clocks and feedback processing.
//! Read both before writing either so crossed repeats have no ordering bias.
const std = @import("std");
const d = @import("../../../dsp.zig");
const Self = @This();
const Pair = d.Pair;
const both = d.both;
const Allocator = std.mem.Allocator;
const Core = enum { clean, tape, bucket, prism, reverse, disc, crush, pattern };
const cores = &.{ "Clean", "Tape", "Bucket", "Prism", "Reverse", "Disc", "Crush", "Pattern" };
pub const info = d.Info{
    .name = "Spiral D2",
    .what = "Dual delay",
    .words = "pedal modern dual stereo echo delay sync tape bucket brigade pitch shimmer granular reverse disc oil pattern multi tap crusher diffusion hold freeze duck ping pong sidechain",
    .side = "Key",
    .cv = "Balance",
    .mix = 38,
    .params = &.{
        d.choice("ROUTE", &.{ "Parallel", "Series", "Split", "Ping Pong" }, 0),
        d.choice("A CORE", cores, 1),
        d.choice("A SYNC", d.sync_names[0..12], 8),
        d.curved("A MS", 10, 2000, 375),
        d.knob("A FEED", 46),
        d.knob("A TONE", 66),
        d.knob("A MOTION", 32),
        d.choice("B CORE", cores, 3),
        d.choice("B SYNC", d.sync_names[0..12], 9),
        d.curved("B MS", 10, 2000, 500),
        d.knob("B FEED", 38),
        d.knob("B TONE", 72),
        d.knob("B MOTION", 20),
        d.knob("BALANCE", 46),
        d.range("SHIFT", -12, 12, 12),
        d.knob("SMEAR", 18),
        d.knob("DUCK", 22),
    },
};
const Reader = d.Reader(info.params);

fn safe(x: Pair) Pair {
    return d.limit(@select(f32, x == x, x, both(0)), 8);
}

fn blend(x: Pair, y: Pair, amount: f32) Pair {
    return x + (y - x) * both(amount);
}

fn advance(phase: *f64, step: f64) f32 {
    const p = phase.*;
    phase.* = p + step - @floor(p + step);
    return @floatCast(p);
}

// Read before push. The newest stored frame is one sample old.
fn tap(line: *const d.Line, age: f32, move: Pair) Pair {
    if (@reduce(.Or, move != both(0))) return line.apart(both(age - 1) + move);
    return line.smooth(age - 1);
}

const Plan = struct {
    core: Core = .clean,
    frames: f32 = 0,
    ratio: f32 = 1,

    fn differs(a: Plan, b: Plan) bool {
        return a.core != b.core or @abs(a.frames - b.frames) > 0.001 or a.ratio != b.ratio;
    }
};

const Head = struct {
    plan: Plan = .{},
    phase: f64 = 0,
    hold: Pair = @splat(0),
    clock: f32 = 1,
    color: d.Svf = .{},
    filter: d.Svf.Setup = .{},

    fn tune(s: *Head, plan: Plan, rate: f32) void {
        const previous = s.plan.core;
        if (previous != plan.core) s.* = .{};
        s.plan = plan;
        const hz: f32 = switch (plan.core) {
            .bucket => std.math.clamp(1800 * rate / plan.frames, 1200, 5100),
            .tape => 9600,
            .disc => 4300,
            .crush => 2850,
            .prism => @min(14000, 0.43 * rate / plan.ratio),
            else => return,
        };
        s.filter = .init(.low, @min(0.44 * rate, hz), 0.72, 0, rate);
    }

    // Two half-window-spaced, complementary Hann grains. If the source is
    // read at ratio r, its age grows by 1-r frames per output sample.
    fn grains(s: *Head, line: *const d.Line, rate: f32, move: Pair, reverse: bool) Pair {
        const t = s.plan.frames;
        const span = if (reverse) @min(1.6 * t, 0.76 * rate) else @min(0.7 * t, 0.09 * rate);
        const step: f32 = if (reverse) 2 else 1 - s.plan.ratio;
        if (step == 0) return tap(line, t, move);
        const u = advance(&s.phase, step / span);
        const v = if (u < 0.5) u + 0.5 else u - 0.5;
        const a = tap(line, t + (u - 0.5) * span, move);
        const b = tap(line, t + (v - 0.5) * span, move);
        return blend(b, a, 0.5 - 0.5 * @cos(std.math.tau * u));
    }

    fn read(s: *Head, line: *const d.Line, rate: f32, wobble: Pair, motion: f32) Pair {
        const t = s.plan.frames;
        const move = wobble * both(motion * @min(0.12 * t, 0.0042 * rate));
        switch (s.plan.core) {
            .clean => return tap(line, t, move),
            .tape => {
                const y = s.color.tick(&s.filter, tap(line, t, move));
                const bias = both(0.085);
                return (d.tanh(y * both(1.65) + bias) - d.tanh(bias)) / both(1.65);
            },
            .bucket => {
                const y = s.color.tick(&s.filter, tap(line, t, move * both(0.45)));
                return y / (both(1) + both(0.38) * @abs(y));
            },
            .prism => {
                const shifted = s.grains(line, rate, move, false);
                return s.color.tick(&s.filter, blend(tap(line, t, move), shifted, 0.76));
            },
            .reverse => return s.grains(line, rate, move, true),
            .disc => {
                const y = tap(line, t * 0.31, move) * both(0.17) +
                    tap(line, t * 0.58, move * both(-0.7)) * both(0.22) +
                    tap(line, t * 0.83, move * both(0.5)) * both(0.25) +
                    tap(line, t, -move) * both(0.36);
                return s.color.tick(&s.filter, y);
            },
            .crush => {
                if (s.clock >= 1) {
                    const levels = @exp2(11 - 6 * motion);
                    const y = tap(line, t, move * both(0.25));
                    s.hold = @round(y * both(levels)) / both(levels);
                    s.clock -= 1;
                }
                s.clock += @min(1, (14500 - 11000 * motion) / rate);
                return s.color.tick(&s.filter, s.hold);
            },
            .pattern => return tap(line, t * 0.375, move) * both(0.2) +
                tap(line, t * (2.0 / 3.0), -move) * both(0.17) +
                tap(line, t * 0.75, move * both(0.4)) * both(0.28) +
                tap(line, t, both(0)) * both(0.35),
        }
    }
};

const Diffuser = struct {
    line: d.Line,
    age: [2]usize,

    fn init(alloc: Allocator, rate: f32, ms: f32, second: bool) !Diffuser {
        const size: usize = @intFromFloat(@round(rate * ms * (if (second) @as(f32, 0.00107) else 0.001)));
        const shorter = size - size / 13;
        return .{
            .line = try .init(alloc, @floatFromInt(size)),
            .age = if (second) .{ size - 1, shorter - 1 } else .{ shorter - 1, size - 1 },
        };
    }

    fn tick(s: *Diffuser, x: Pair) Pair {
        const delayed: Pair = .{ s.line.tap(s.age[0])[0], s.line.tap(s.age[1])[1] };
        const y = delayed - both(0.61) * x;
        s.line.push(x + both(0.61) * y);
        return y;
    }
};

const PairOut = struct { audio: Pair, send: Pair };

const Engine = struct {
    line: d.Line,
    diffusers: [4]Diffuser,
    active: Head = .{},
    next: Head = .{},
    goal: Plan = .{},
    fade: f32 = 1,
    phase: f64 = 0,
    flutter: f64 = 0,
    speed: f32,
    tone: d.Svf = .{},
    low: Pair = @splat(0),
    smooth: [3]f32 = @splat(0),
    target: [3]f32 = @splat(0),
    hold: bool = false,
    held_age: usize = 1,
    lock: f32 = 0,

    fn init(alloc: Allocator, rate: f32, second: bool) !Engine {
        // The oldest reverse tap is 2.38 seconds old plus modulation.
        var s = Engine{
            .line = try .init(alloc, rate * 2.4),
            .diffusers = undefined,
            .speed = if (second) 0.71 else 0.43,
        };
        errdefer s.line.deinit(alloc);
        var made: usize = 0;
        errdefer for (s.diffusers[0..made]) |*item| item.line.deinit(alloc);
        for (&s.diffusers, [_]f32{ 4.7, 7.1, 11.3, 17.9 }) |*item, ms| {
            item.* = try .init(alloc, rate, ms, second);
            made += 1;
        }
        return s;
    }

    fn deinit(s: *Engine, alloc: Allocator) void {
        s.line.deinit(alloc);
        for (&s.diffusers) |*item| item.line.deinit(alloc);
    }

    fn set(s: *Engine, p: Reader, comptime id: []const u8, rate: f32, tempo: f32) void {
        const sync = p.pick(id ++ " SYNC");
        const frames = if (sync == 0) p.get(id ++ " MS") * rate / 1000 else d.lengths[sync - 1] * rate * 60 / tempo;
        const core: Core = @fromBackingInt(@intCast(p.pick(id ++ " CORE")));
        const t = std.math.clamp(frames, 0.01 * rate, 2 * rate);
        const feed = p.part(id ++ " FEED");
        const was_held = s.hold;
        s.hold = feed >= 1;
        if (s.hold and !was_held) {
            // Loop the actual memory, rounding once. Repeated fractional
            // interpolation would lose high frequencies on every lap.
            const age = if (s.active.plan.frames > 0) s.active.plan.frames else t;
            s.held_age = @as(usize, @intFromFloat(@round(age))) - 1;
        }
        s.goal = .{
            .core = core,
            .frames = if (s.hold) @floatFromInt(s.held_age + 1) else t,
            .ratio = if (core == .prism) @exp2(p.get("SHIFT") / 12) else 1,
        };
        // Smooth the prewarped integrator coefficient. The two-pole loop
        // filter remains stable during a cutoff sweep.
        const hz = @min(0.43 * rate, 450 * @exp2(p.part(id ++ " TONE") * 5.4));
        s.target = .{ @min(0.99, feed), @tan(std.math.pi * hz / rate), p.part(id ++ " MOTION") };
        if (s.active.plan.frames == 0) {
            s.active.tune(s.goal, rate);
            s.smooth = s.target;
            if (s.hold) s.lock = 1;
        }
    }

    fn read(s: *Engine, rate: f32, slew: f32, fade_step: f32, smear: f32, dc: f32) PairOut {
        for (&s.smooth, s.target) |*x, y| x.* += slew * (y - x.*);
        const feedback, const g, const motion = s.smooth;
        // Keep at most two heads. A newer destination waits for the running
        // transition to finish, rather than restarting a fade at every block.
        if (s.fade >= 1 and s.active.plan.differs(s.goal)) {
            s.next = s.active;
            s.next.tune(s.goal, rate);
            s.fade = 0;
        }
        const slow = advance(&s.phase, s.speed / rate) * std.math.tau;
        const fast = advance(&s.flutter, (5.2 + s.speed) / rate) * std.math.tau;
        const wobble = (Pair{ @sin(slow), @cos(slow) } * both(0.91) + both(0.09 * @sin(fast)));
        var y = s.active.read(&s.line, rate, wobble, motion);
        if (s.fade < 1) {
            const other = s.next.read(&s.line, rate, wobble, motion);
            s.fade = @min(1, s.fade + fade_step);
            y = blend(y, other, s.fade * s.fade * (3 - 2 * s.fade));
            if (s.fade >= 1) s.active = s.next;
        }

        var cloud = y;
        for (&s.diffusers) |*stage| cloud = stage.tick(cloud);
        const wet = blend(y, cloud, smear);
        const a = 1 / (1 + g * (g + 1.35));
        const setup = d.Svf.Setup{ .a1 = a, .a2 = g * a, .a3 = g * g * a, .m0 = 0, .m2 = 1 };
        const band = s.tone.tick(&setup, wet);
        s.low += (band - s.low) * both(dc);
        const send = d.tanh(band - s.low) * both(feedback);
        return .{ .audio = d.limit(wet, 4), .send = send };
    }

    fn write(s: *Engine, next: Pair, step: f32) void {
        s.lock = if (s.hold) @min(1, s.lock + step) else @max(0, s.lock - step);
        const live = d.limit(next, 4);
        const stored = if (s.lock > 0) s.line.tap(s.held_age) else live;
        s.line.push(if (s.lock >= 1) stored else blend(live, stored, s.lock));
    }
};

a: Engine,
b: Engine,
rate: f32,
slew: f32,
fade_step: f32,
dc: f32,
attack: f32,
release: f32,
envelope: f32 = 0,
external: bool = false,
fresh: bool = true,
controls: [6]f32 = @splat(0),
target: [6]f32 = @splat(0),

pub fn init(alloc: Allocator, rate: f32) !Self {
    var a = try Engine.init(alloc, rate, false);
    errdefer a.deinit(alloc);
    return .{
        .a = a,
        .b = try Engine.init(alloc, rate, true),
        .rate = rate,
        .slew = d.reach(3, rate),
        .fade_step = 1 / (0.012 * rate),
        .dc = d.corner(32, rate),
        .attack = d.reach(4, rate),
        .release = d.reach(220, rate),
    };
}

pub fn deinit(s: *Self, alloc: Allocator) void {
    s.a.deinit(alloc);
    s.b.deinit(alloc);
}

pub fn begin(s: *Self, p: Reader, c: *const d.Clock) void {
    const tempo = if (std.math.isFinite(c.tempo) and c.tempo > 0) c.tempo else 120;
    s.a.set(p, "A", s.rate, tempo);
    s.b.set(p, "B", s.rate, tempo);
    s.external = c.sided;
    const route = p.pick("ROUTE");
    s.target = .{
        if (route == 1) 1 else 0, if (route == 2) 1 else 0, if (route == 3) 1 else 0,
        p.part("BALANCE"),        p.part("SMEAR"),          p.part("DUCK"),
    };
    if (s.fresh) s.controls = s.target;
    s.fresh = false;
}

pub fn tick(s: *Self, x: Pair, key: Pair, cv: f32) Pair {
    for (&s.controls, s.target) |*v, t| v.* += s.slew * (t - v.*);
    const series, const split, const ping, const center, const smear, const duck = s.controls;
    const balance = std.math.clamp(center + (if (std.math.isFinite(cv)) cv else 0), 0, 1);
    const a = s.a.read(s.rate, s.slew, s.fade_step, smear, s.dc);
    const b = s.b.read(s.rate, s.slew, s.fade_step, smear, s.dc);
    const input = safe(x);
    const encoded: Pair = .{ (input[0] + input[1]) * 0.5, (input[0] - input[1]) * 0.5 };
    const drive_a = blend(input, encoded, ping) - Pair{ 0, input[1] * split };
    const drive_b = input * both(1 - series - ping) - Pair{ input[0] * split, 0 } + a.audio * both(series);
    s.a.write(drive_a + blend(a.send, d.swap(b.send), ping), s.fade_step);
    s.b.write(drive_b + blend(b.send, d.swap(a.send), ping), s.fade_step);

    // Balance changes what we hear, never what reaches the next repeat.
    const left = a.audio * both(1 - balance);
    const right = b.audio * both(balance);
    const stereo = left + right;
    const separate: Pair = .{ left[0] * 2, right[1] * 2 };
    const wet = stereo * both(1 + ping - split) + separate * both(split);
    const level = @min(1, 3 * d.loudest(if (s.external) safe(key) else input));
    s.envelope += (level - s.envelope) * (if (level > s.envelope) s.attack else s.release);
    return d.limit(wet * both(1 - 0.94 * duck * s.envelope), 4);
}

const test_panel = [_]f32{ 0, 0, 0, 20, 0, 60, 0, 0, 0, 30, 0, 60, 0, 50, 12, 0, 0 };
const clock8 = d.Clock{ .rate = 8000 };

test "Spiral D2 parallel split and series paths keep independent times and stereo channels" {
    for (0..3) |route| {
        var s = try init(std.testing.allocator, 8000);
        defer s.deinit(std.testing.allocator);
        var v = test_panel;
        v[0] = @floatFromInt(route);
        if (route == 1) v[13] = 100;
        s.begin(.{ .v = &v }, &clock8);
        const input: Pair = .{ 0.8, -0.4 };
        for (0..560) |i| {
            const y = s.tick(if (i == 0) input else both(0), both(0), 0);
            const want: Pair = switch (route) {
                0 => if (i == 160 or i == 240) input * both(0.5) else both(0),
                1 => if (i == 400) input else both(0),
                else => .{ if (i == 160) input[0] else 0, if (i == 240) input[1] else 0 },
            };
            try std.testing.expect(d.loudest(y - want) < 1e-6);
        }
    }
}

test "Spiral D2 ping pong alternates engines without a frame of skew" {
    var s = try init(std.testing.allocator, 8000);
    defer s.deinit(std.testing.allocator);
    var v = test_panel;
    v[0] = 3;
    v[4] = 63;
    v[10] = 54;
    s.begin(.{ .v = &v }, &clock8);
    for (0..570) |i| {
        const y = s.tick(both(if (i == 0) 0.7 else 0), both(0), 0);
        if (i < 160 or (i > 160 and i < 400)) try std.testing.expect(d.loudest(y) == 0);
        if (i == 160) try std.testing.expectEqual(Pair{ 0.7, 0 }, y);
        if (i == 400) try std.testing.expect(y[1] > 0.1 and y[0] == 0);
        if (i == 560) try std.testing.expect(y[0] > 0.02);
    }
}

test "Spiral D2 individual sync, key ducking and CV select repeats without erasing them" {
    var s = try init(std.testing.allocator, 8000);
    defer s.deinit(std.testing.allocator);
    var v = test_panel;
    v[2] = 8;
    v[8] = 9;
    v[16] = 100;
    s.begin(.{ .v = &v }, &.{ .rate = 8000, .tempo = 125, .sided = true });
    // At 125 BPM the dotted eighth and quarter echoes fall at 360 and 480 ms.
    for (0..4000) |i| {
        const x = if (i == 0) Pair{ 1, -1 } else both(0);
        const y = s.tick(x, if (i < 3000) Pair{ 0, 1 } else both(0), if (i < 3000) -0.5 else 0.5);
        if (i == 2880) {
            try std.testing.expectApproxEqAbs(@as(f32, 0.06), y[0], 0.0001);
        } else if (i == 3840) {
            try std.testing.expect(y[0] > 0.35 and y[1] == -y[0]);
        } else try std.testing.expect(d.loudest(y) == 0);
    }
    s.begin(.{ .v = &v }, &.{ .rate = 8000, .tempo = 60 });
    for (0..110) |_| _ = s.tick(both(0), both(0), 0);
    try std.testing.expect(s.a.active.plan.frames == 6000 and s.b.active.plan.frames == 8000);
}

test "Spiral D2 freeze holds the captured period exactly while B keeps recording" {
    var s = try init(std.testing.allocator, 8000);
    defer s.deinit(std.testing.allocator);
    var v = test_panel;
    v[0] = 2;
    s.begin(.{ .v = &v }, &clock8);
    for (0..320) |i| _ = s.tick(.{ if (i == 300) 0.75 else 0, 0 }, both(0), 0);
    v[4] = 100;
    s.begin(.{ .v = &v }, &clock8);
    for (0..1600) |i| {
        if (i == 320) {
            v[3] = 115;
            s.begin(.{ .v = &v }, &clock8);
        }
        const y = s.tick(.{ if (i > 200) -0.22 else 0, 0.5 }, both(0), 0);
        if (i % 160 == 140) try std.testing.expectEqual(@as(f32, 0.75), y[0]);
        if (i >= 240) try std.testing.expectEqual(@as(f32, 0.5), y[1]);
    }
    v[4] = 0;
    s.begin(.{ .v = &v }, &clock8);
    for (0..1200) |_| _ = s.tick(both(0), both(0), 0);
    try std.testing.expect(s.a.lock == 0 and s.a.active.plan.frames == 920);
}

test "Spiral D2 staggered grains play backwards and shift a steady carrier by an octave" {
    var line = try d.Line.init(std.testing.allocator, 2400);
    defer line.deinit(std.testing.allocator);
    var head = Head{ .plan = .{ .frames = 800, .ratio = 2 } };
    for (0..2000) |i| line.push(both(@floatFromInt(i)));
    const first = head.grains(&line, 8000, both(0), true);
    line.push(both(2000));
    const next = head.grains(&line, 8000, both(0), true);
    try std.testing.expectApproxEqAbs(@as(f32, -1), next[0] - first[0], 0.05);
    head.phase = 0;
    var target: f64 = 0;
    var original: f64 = 0;
    for (0..5600) |i| {
        const phi: f64 = std.math.tau * @as(f64, @floatFromInt(i)) / 20;
        const y = head.grains(&line, 8000, both(0), false);
        line.push(both(@floatCast(@sin(phi))));
        if (i >= 1600) {
            target += y[0] * @sin(2 * phi);
            original += y[0] * @sin(phi);
        }
    }
    try std.testing.expect(target > 1950 and @abs(original) < 1);
}

test "Spiral D2 all machines pass a signal and tolerate repeated retiming and feedback changes" {
    for ([_]f32{ 8000, 48000, 384000 }) |rate| {
        var s = try init(std.testing.allocator, rate);
        defer s.deinit(std.testing.allocator);
        var v = test_panel;
        v[3] = 10;
        v[9] = 14;
        v[4] = 99;
        v[10] = 99;
        v[6] = 100;
        v[12] = 100;
        v[15] = 75;
        const n: usize = @intFromFloat(rate * 0.04);
        for (0..8) |k| {
            v[1] = @floatFromInt(k);
            v[7] = @floatFromInt(7 - k);
            v[0] = @floatFromInt(k % 4);
            v[3] = @floatFromInt(10 + k);
            v[13] = 0;
            s.begin(.{ .v = &v }, &.{ .rate = rate });
            var power: f32 = 0;
            for (0..n) |i| {
                const x = 0.75 * @sin(@as(f32, @floatFromInt(i)) * 1900 / rate);
                const y = s.tick(.{ x, -0.1 * x }, both(0), if (i == 1) std.math.nan(f32) else 0);
                try std.testing.expect(@abs(y[0]) <= 4 and @abs(y[1]) <= 4);
                if (i > n / 2) power += d.loudest(y);
            }
            try std.testing.expect(power > 0.1);
        }
    }
}

test "Spiral D2 rolls back partial allocations at every failure point" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, struct {
        fn run(alloc: Allocator) !void {
            var s = try init(alloc, 8000);
            defer s.deinit(alloc);
        }
    }.run, .{});
}
