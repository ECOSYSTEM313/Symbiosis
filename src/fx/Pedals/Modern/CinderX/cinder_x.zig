//! Cinder X. Input loading and preamp -> nonlinear core -> tone network ->
//! wet output. The rack combines the wet return with the delay-matched dry tap.
const std = @import("std");
const d = @import("../../../dsp.zig");
const Four = @import("../../70s/four.zig");
const junction = @import("../../70s/drive701.zig").junction;
const Pair = d.Pair;
const both = d.both;
const Self = @This();

pub const info = d.Info{
    .name = "Cinder X",
    .what = "Drive workstation",
    .words = "modern guitar bass distortion pedal tube dual triode silicon germanium feedback shunt LED fuzz hybrid drive boost sag",
    .cv = "Drive",
    .mix = 100,
    .params = &.{
        d.choice("CORE", &.{ "Germanium", "Feedback", "Shunt", "LED", "Dual Tube", "Hybrid" }, 4),
        d.choice("PRE", &.{ "Direct", "Treble", "Mid FET" }, 0),
        d.choice("EQ", &.{ "Reverse", "Scoop", "Tilt" }, 2),
        d.range("GUITAR", 5, 100, 100),
        d.knob("PUSH", 50),
        d.knob("DRIVE", 60),
        d.knob("BIAS", 35),
        d.range("RAIL", 45, 115, 100),
        d.knob("SAG", 30),
        d.range("TEMP C", 10, 48, 25),
        d.knob("TONE", 55),
        d.knob("BODY", 50),
        d.tenths("LEVEL DB", -300, 120, -45),
    },
};
const Core = enum(u8) { germanium, feedback, shunt, led, dual, hybrid };

const Rates = struct {
    treble: f32,
    mid: f32,
    emitter: f32,
    miller: f32,
    battery: f32,
    grid: f32,
    leak: f32,
    coupling: f32,
    plate: f32,
    recovery: f32,
    slew: f32,
    gc: f64,
    bass: f32,
    low: f32,
    high: f32,
    tilt: f32,
    dc: f32,
    fade: f32,
};

const Controls = struct {
    level: f32 = 1,
    push: f32 = 1,
    drive: f32 = 0,
    bias: f32 = 0,
    rail: f32 = 1,
    sag: f32 = 0,
    leak: f32 = 0,
    thermal: f32 = 0,
    heater: f32 = 1,
    tone: f32 = 0.5,
    body: f32 = 0,
    treble: f32 = 0,
    mid: f32 = 0,
    reverse: f32 = 0,
    scoop: f32 = 0,
    cut: f32 = 0,
};

/// Two independent channels even when the drive supply is moving. No control
/// history, capacitor or diode iteration is shared between left and right.
const Circuit = struct {
    kind: Core = .dual,
    load: Pair = @splat(0),
    emitter: Pair = @splat(0),
    miller: Pair = @splat(0),
    voltage: [2]f64 = @splat(0),
    current: [2]f64 = @splat(0),
    opamp: Pair = @splat(0),
    grid: [2]Pair = @splat(@splat(0)),
    coupling: Pair = @splat(0),

    fn follow(state: *Pair, target: Pair, rise: f32, fall: f32) void {
        const speed = @select(f32, target > state.*, both(rise), both(fall));
        state.* += speed * (target - state.*);
    }

    fn rails(v: Pair, up: Pair, down: Pair) Pair {
        const limit = @select(f32, v >= both(0), up, down);
        return limit * d.tanh(v / limit);
    }

    fn triode(grid: *Pair, x: Pair, gain: f32, supply: Pair, p: *const Controls, r: *const Rates) Pair {
        // Only the positive grid peaks conduct. Stored charge makes the next
        // swing see a lower operating point until the grid leaks back down.
        const conduction = @max(both(0), x - grid.* - both(0.35)) * both(0.45);
        follow(grid, conduction, r.grid, r.leak);
        const driven = (x - grid.*) * both(gain * p.heater);
        return -rails(driven, supply * both(1.2 - 0.36 * p.bias), supply * both(1.2 + 0.24 * p.bias));
    }

    fn germanium(q: *Circuit, x: Pair, supply: Pair, p: *const Controls, r: *const Rates) Pair {
        // Non-inverting coordinate for the first collector, so returning
        // emitter voltage subtracts from the base signal at every drive level.
        const collector = d.tanh((x - q.emitter * both(0.25)) * both(5));
        q.emitter += both(r.emitter) * (collector - q.emitter);
        const gain = 3.5 + 38 * p.drive * p.drive;
        const ratio = std.math.clamp(0.5 - p.leak - 0.16 * p.bias - 0.25 * (1 - p.rail), 0.18, 0.8);
        const y = rails(collector * both(gain), supply * both(1.2 * (1 - ratio)), supply * both(1.2 * ratio));
        q.miller += both(r.miller) * (y - q.miller);
        return q.miller;
    }

    fn feedback(q: *Circuit, x: Pair, supply: Pair, p: *const Controls, r: *const Rates) Pair {
        const gain = 2.5 + 45 * p.drive * p.drive;
        const amp = rails(x * both(gain), both(4) * supply, both(4) * supply);
        // The 10k feedback path, diode pair and 3.8 nF pole share a single
        // node. Include the capacitor in the KCL solve, then advance it once.
        const g = 1.0 / 10000.0 + r.gc;
        var out: Pair = undefined;
        inline for (&q.voltage, &q.current, 0..) |*v, *i, c| {
            const history = r.gc * v.* + i.*;
            const source = (amp[c] / @as(f64, 10000) + history) / g;
            v.* = junction(source, v.*, 2.52e-9 / g, 1.752 * p.thermal, (1.752 + 1.45 * p.bias) * p.thermal);
            i.* = r.gc * v.* - history;
            out[c] = @floatCast(v.*);
        }
        return out * both(1.35);
    }

    fn shunt(q: *Circuit, x: Pair, supply: Pair, p: *const Controls, r: *const Rates) Pair {
        const head = supply * both(3.8);
        const target = rails(x * both(3 + 110 * p.drive * p.drive), head, head);
        q.opamp += d.limit(target - q.opamp, r.slew);
        const led = q.kind == .led;
        const k: f64 = if (led) 1e-9 else 2.52e-6; // 1k times Is
        const n: f32 = if (led) 3.60 else 1.752;
        var out: Pair = undefined;
        inline for (&q.voltage, 0..) |*v, c| {
            v.* = junction(q.opamp[c], v.*, k, n * p.thermal, (n + 1.6 * p.bias) * p.thermal);
            out[c] = @floatCast(v.*);
        }
        return out * both(if (led) 0.63 else 1.4);
    }

    fn process(q: *Circuit, x: Pair, p: *const Controls, r: *const Rates) Pair {
        const supply = @max(both(0.3), both(p.rail) - q.load * both(p.sag * 0.36));
        const result = switch (q.kind) {
            .germanium => q.germanium(x, supply, p, r),
            .feedback => q.feedback(x, supply, p, r),
            .shunt, .led => q.shunt(x, supply, p, r),
            .dual => blk: {
                const plate = triode(&q.grid[0], x, 1.8 + 8.5 * p.drive, supply, p, r);
                q.coupling += both(r.coupling) * (plate - q.coupling);
                break :blk both(0.85) * triode(&q.grid[1], plate - q.coupling, 1.5 + 6 * p.drive, supply, p, r);
            },
            .hybrid => blk: {
                const bias = both(0.22 * p.bias + p.leak);
                const base = x * both(2 + 6.5 * p.drive);
                const collector = d.tanh(bias) - d.tanh(base + bias);
                break :blk both(0.90) * triode(&q.grid[0], collector, 2.2 + 7 * p.drive, supply, p, r);
            },
        };
        follow(&q.load, @abs(result), if (q.kind == .germanium) r.battery else r.plate, r.recovery);
        return result;
    }
};

os: Four = .{},
rates: Rates,
panel: Four.Slide(16) = .{},
controls: Controls = .{},
active: Circuit = .{},
previous: Circuit = .{},
wanted: Core = .dual,
blend: f32 = 1,
treble: Pair = @splat(0),
mid: Pair = @splat(0),
reverse: Pair = @splat(0),
dark: Pair = @splat(0),
bright: Pair = @splat(0),
pivot: Pair = @splat(0),
bass: Pair = @splat(0),
dc: Pair = @splat(0),

pub fn init(_: std.mem.Allocator, rate: f32) !Self {
    const hz = rate * 4;
    return .{ .rates = .{
        .treble = d.corner(1.0 / (std.math.tau * 51e3 * 5e-9), hz),
        .mid = d.corner(720, hz),
        .emitter = d.reach(12, hz),
        .miller = d.corner(6200, hz),
        .battery = d.reach(18, hz),
        .grid = d.reach(4, hz),
        .leak = d.reach(65, hz),
        .coupling = d.corner(120, hz),
        .plate = d.reach(35, hz),
        .recovery = d.reach(140, hz),
        .slew = 0.30e6 / hz,
        .gc = 2 * 3.8e-9 * @as(f64, hz),
        .bass = d.corner(180, hz),
        .low = d.corner(450, hz),
        .high = d.corner(1550, hz),
        .tilt = d.corner(1000, hz),
        .dc = d.corner(18, hz),
        .fade = 1 / (0.003 * rate),
    } };
}

pub fn begin(s: *Self, p: d.Reader(info.params), c: *const d.Clock) void {
    s.wanted = @fromBackingInt(@intCast(p.pick("CORE")));
    if (s.panel.k == 0) s.active.kind = s.wanted;
    const pre = p.pick("PRE");
    const eq = p.pick("EQ");
    const volume = p.part("GUITAR");
    const load: f32 = switch (pre) {
        1 => 51000,
        2 => 250000,
        else => if (s.wanted == .germanium) 12000 else 120000,
    };
    const divider = volume * (load + 8000) / (load + 8000 + 250000 * volume * (1 - volume));
    const tone = p.part("TONE");
    const filter = 1500 + 100e3 * std.math.pow(f32, tone, 1.6);
    const temperature = p.get("TEMP C");
    s.panel.set(.{
        p.gain("LEVEL DB"),                           divider * d.linear(0.24 * (p.get("PUSH") - 50)),
        p.part("DRIVE"),                              p.part("BIAS"),
        p.part("RAIL"),                               p.part("SAG"),
        0.04 * (@exp2((temperature - 24) * 0.1) - 1), 8.617333e-5 * (273.15 + temperature),
        1 + 0.003 * (temperature - 25),               tone,
        d.linear(0.18 * (p.get("BODY") - 50)) - 1,    if (pre == 1) 1 else 0,
        if (pre == 2) 1 else 0,                       if (eq == 0) 1 else 0,
        if (eq == 1) 1 else 0,                        d.corner(@min(0.44 * c.rate, 1 / (std.math.tau * filter * 3.3e-9)), c.rate * 4),
    }, c.rate);
}

fn step(s: *Self, input: Pair) Pair {
    const p = &s.controls;
    const r = &s.rates;
    const x = input * both(p.push);
    s.treble += both(r.treble) * (x - s.treble);
    s.mid += both(r.mid) * (x - s.mid);
    var pre = x;
    if (p.treble > 1e-6) {
        const bias = both(0.06);
        const boost = d.tanh((x - s.treble) * both(2.4) + bias) - d.tanh(bias);
        pre += (boost - x) * both(p.treble);
    }
    if (p.mid > 1e-6) {
        const fet = d.tanh(x * both(0.45) + (x - s.mid) * both(1.65));
        pre += (fet - x) * both(p.mid);
    }
    var y = s.active.process(pre, p, r);
    if (s.blend < 1) {
        const old = s.previous.process(pre, p, r);
        y = old + (y - old) * both(s.blend);
    }

    // Keep all three tone branches warm. The final nonlinear level stage is
    // also oversampled so a hot output does not clip after decimation.
    s.reverse += both(p.cut) * (y - s.reverse);
    s.dark += both(r.low) * (y - s.dark);
    s.bright += both(r.high) * (y - s.bright);
    s.pivot += both(r.tilt) * (y - s.pivot);
    const tilt = s.pivot * both(1.4 - p.tone * 0.8) + (y - s.pivot) * both(0.4 + p.tone * 1.2);
    const scoop = (s.dark * both(1 - p.tone) + (y - s.bright) * both(p.tone)) * both(1.45);
    const voice = tilt + both(p.reverse) * (s.reverse - tilt) + both(p.scoop) * (scoop - tilt);
    s.bass += both(r.bass) * (voice - s.bass);
    const wet = d.tanh((voice + s.bass * both(p.body)) * both(p.level));
    s.dc += both(r.dc) * (wet - s.dc);
    return wet - s.dc;
}

pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    const p = &s.controls;
    p.level, p.push, const drive, p.bias, p.rail, p.sag, p.leak, p.thermal, p.heater, p.tone, p.body, p.treble, p.mid, p.reverse, p.scoop, p.cut = s.panel.next();
    p.drive = std.math.clamp(drive + cv, 0, 1);
    // At most two active circuits. Rapid changes coalesce to the last requested
    // core while the preceding 3 ms transition completes.
    if (s.blend >= 1 and s.wanted != s.active.kind) {
        s.previous = s.active;
        s.active = .{ .kind = s.wanted };
        s.blend = 0;
    }
    const y = s.os.run(x, s, step);
    s.blend = @min(1, s.blend + s.rates.fade);
    return y;
}

pub fn dry(s: *const Self, _: Pair) Pair {
    return s.os.aligned;
}

pub fn behind(_: d.Reader(info.params), _: f32) u32 {
    return Four.delay;
}

test "Cinder X all 54 routes retain stereo isolation and exact dry alignment" {
    for (0..6) |core| for (0..3) |pre| for (0..3) |eq| {
        var s = try init(std.testing.allocator, 48000);
        const params = d.Reader(info.params){ .v = &.{ @floatFromInt(core), @floatFromInt(pre), @floatFromInt(eq), 100, 50, 60, 35, 100, 30, 25, 55, 50, -45 } };
        s.begin(params, &.{ .rate = 48000 });
        try std.testing.expectEqual(@as(u32, 23), behind(params, 48000));
        var energy: f32 = 0;
        for (0..1024) |i| {
            const x: Pair = .{ if (i == 0) 0.5 else 0.2 * @sin(@as(f32, @floatFromInt(i)) * 0.14), 0 };
            const y = s.tick(x, @splat(0), 0);
            if (i == Four.delay) try std.testing.expectEqual(@as(f32, 0.5), s.dry(x)[0]);
            try std.testing.expect(y[1] == 0 and @abs(y[0]) < 2);
            if (i >= 128) energy += y[0] * y[0];
        }
        try std.testing.expect(energy > 0.5);
    };
}

test "Cinder X grid charge and supply recover independently on a silent channel" {
    var s = try init(std.testing.allocator, 48000);
    s.begin(.{ .v = &.{ 4, 0, 2, 100, 50, 80, 45, 90, 100, 25, 50, 50, -45 } }, &.{ .rate = 48000 });
    for (0..8192) |i| _ = s.tick(.{ 0.9 * @sin(0.05 * @as(f32, @floatFromInt(i))), 0 }, @splat(0), 0);
    const grid = s.active.grid[0][0];
    const load = s.active.load[0];
    try std.testing.expect(grid > 0.04 and load > 0.3 and s.active.load[1] == 0);
    for (0..24000) |_| _ = s.tick(@splat(0), @splat(0), 0);
    try std.testing.expect(s.active.grid[0][0] < grid * 0.01 and s.active.load[0] < load * 0.1);
}

test "Cinder X rapid changes keep two circuits at most and finish on the last core" {
    for ([_]f32{ 8000, 48000, 384000 }) |rate| {
        var s = try init(std.testing.allocator, rate);
        for (0..12) |i| {
            s.begin(.{ .v = &.{ @floatFromInt(i % 6), @floatFromInt(i % 3), @floatFromInt(i % 3), 100, 100, 100, 100, 45, 100, 48, 100, 100, 120 } }, &.{ .rate = rate });
            for (0..16) |n| {
                const y = s.tick(.{ 1, -1 }, @splat(0), if (n % 2 == 0) -1 else 1);
                try std.testing.expect(d.loudest(y) < 3);
            }
        }
        for (0..3000) |_| _ = s.tick(@splat(0), @splat(0), 0);
        try std.testing.expect(s.active.kind == .hybrid and s.blend == 1);
    }
}
