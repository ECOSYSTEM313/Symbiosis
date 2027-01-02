//! Envelope wah. A linked full-wave detector steers two independent filters.
//! The core selects detector physics, resonator loading and output taps together.
const std = @import("std");
const d = @import("../../dsp.zig");
const Four = @import("four.zig");
const Self = @This();
const Pair = d.Pair;

pub const info = d.Info{
    .name = "Wah701",
    .what = "Envelope wah",
    .words = "70s pedal envelope filter wah auto sweep optical opto photocell coil inductor OTA resonance funk guitar bass",
    .cv = "Sweep",
    .mix = 100,
    .params = &.{
        d.choice("CORE", &.{ "Opto BP", "Opto LP", "Opto HP", "Coil", "OTA BP", "OTA LP", "OTA HP" }, 0),
        d.curved("BASE HZ", 70, 2400, 240),
        d.knob("SENS", 45),
        d.tenths("SWEEP", -50, 50, 38),
        d.knob("PEAK", 82),
        .{ .name = "LFO", .min = 0, .max = 1000, .initial = 0, .digits = 2 },
    },
};

os: Four = .{},
panel: Four.Slide(9) = .{},
rate: f32,
side: Pair = @splat(0),
diode: f32 = 0,
photo: f32 = 0,
highpass: f32,
attack: f32,
release: f32,
light: f32,
dark: f32,
blocker: f32,
current: Pair = @splat(0),
capacitor: Pair = @splat(0),
dc: Pair = @splat(0),
phase: f64 = 0,
center: f32 = 0,
sensitivity: f32 = 0,
sweep: f32 = 0,
peak: f32 = 0,
coil: f32 = 0,
ota: f32 = 0,
lp: f32 = 0,
hp: f32 = 0,

pub fn init(_: std.mem.Allocator, rate: f32) !Self {
    const hz = 4 * rate;
    return .{
        .rate = rate,
        .highpass = d.corner(140, hz),
        .attack = d.reach(1.3, hz),
        .release = d.reach(75, hz),
        .light = d.reach(4, hz),
        .dark = d.reach(164, hz),
        .blocker = d.corner(18, hz),
    };
}

pub fn begin(s: *Self, p: d.Reader(info.params), c: *const d.Clock) void {
    const core = p.pick("CORE");
    const sensitivity = p.part("SENS");
    s.panel.set(.{
        p.get("BASE HZ"),                     sensitivity * (2.5 + 19 * sensitivity),
        p.get("SWEEP"),                       p.part("PEAK"),
        p.get("LFO"),                         if (core == 3) 1 else 0,
        if (core >= 4) 1 else 0,              if (core == 1 or core == 5) 1 else 0,
        if (core == 2 or core == 6) 1 else 0,
    }, c.rate);
}

fn detect(s: *Self, pre: Pair) f32 {
    // Remove rumble from the control path only. Use the stronger side so a
    // source in opposite polarity still opens the filter and keeps its image.
    s.side += (pre - s.side) * d.both(s.highpass);
    const target = @min(1.5, d.loudest(pre - s.side) * s.sensitivity);
    s.diode += (target - s.diode) * (if (target > s.diode) s.attack else s.release);
    const bright = @min(1, s.diode);
    // A photocell's conductance decays progressively slower toward darkness.
    const k = if (bright > s.photo) s.light else s.dark / (1 + 1.8 * (1 - s.photo));
    s.photo += (bright - s.photo) * k;
    return s.photo + (bright - s.photo) * (s.ota + 0.65 * s.coil);
}

fn cutoff(s: *const Self, env: f32) f32 {
    // Negative sweep opens at rest and closes on the attack.
    const shift = if (s.sweep >= 0) s.sweep * env else -s.sweep * (1 - env);
    return std.math.clamp(s.center * @exp2(shift), 65, @min(14000, 0.43 * s.rate));
}

fn step(s: *Self, x: Pair) Pair {
    const pre = d.tanh(x * d.both(1.4));
    const fc = s.cutoff(s.detect(pre));
    const g = @tan(std.math.pi * fc / (4 * s.rate));
    const optical = 1 - s.coil - s.ota;

    // Two trapezoidal integrators. The coil is a normalized 0.5 H tank with
    // equivalent series loss R / (2 pi f L), loaded by transistor feedback.
    const loss = 48 / (std.math.tau * fc * 0.5);
    const damping = optical * (2 - 1.94 * s.peak) +
        s.coil * (0.70 - 0.60 * s.peak + loss) + s.ota * (2 - 1.88 * s.peak);
    const offset = d.both(0.08 * s.coil);
    const drive = 1.15 + 0.2 * s.coil - 0.25 * s.ota;
    const input = d.tanh(pre * d.both(drive) + offset) - d.tanh(offset);
    const band = (s.current + d.both(g) * (input - s.capacitor)) / d.both(1 + g * (g + damping));
    const low = s.capacitor + d.both(g) * band;
    const high = input - d.both(damping) * band - low;
    s.capacitor = d.both(2) * low - s.capacitor;

    // Saturate the current state inside the loop. Weight the correction by
    // the integration step to avoid damping the filters harder at high rates.
    const current = d.both(2) * band - s.current;
    const limit = d.both(0.85 + 0.30 * s.coil);
    const flux = d.tanh(current * limit) / limit;
    s.current = current + (flux - current) * d.both(2 * g * (1 - s.ota));

    const bp = band * d.both(1.35 + 0.30 * s.coil + 0.15 * s.ota) + pre * d.both(0.18 * s.coil);
    const out = bp + (low - bp) * d.both(s.lp) + (high - bp) * d.both(s.hp);
    s.dc += d.both(s.blocker) * (out - s.dc);
    return d.tanh((out - s.dc) * d.both(0.9));
}

pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    const base, s.sensitivity, s.sweep, s.peak, const speed, s.coil, s.ota, s.lp, s.hp = s.panel.next();
    const wobble: f32 = if (speed > 0.0001) blk: {
        const y: f32 = @floatCast(@sin(std.math.tau * s.phase));
        s.phase += @as(f64, speed) / s.rate;
        if (s.phase >= 1) s.phase -= 1;
        break :blk y * @min(1, 20 * speed);
    } else 0;
    s.center = base * @exp2(wobble + 3 * std.math.clamp(cv, -1, 1));
    return s.os.run(x, s, step);
}

pub fn dry(s: *const Self, _: Pair) Pair {
    return s.os.aligned;
}

pub fn behind(_: d.Reader(info.params), _: f32) u32 {
    return Four.delay;
}

test "Wah701 linked detector opens on opposite polarity, optical recovery outlasts the diode" {
    var s = try init(std.testing.allocator, 48000);
    s.sensitivity = 5;
    for (0..4000) |i| {
        const x: f32 = if (i % 96 < 48) 0.4 else -0.4;
        _ = s.detect(.{ x, -x });
        if (i == 250) try std.testing.expect(s.diode > s.photo);
    }
    try std.testing.expect(s.photo > 0.9);
    for (0..48000) |_| _ = s.detect(@splat(0));
    try std.testing.expect(s.photo > 0.3 and s.diode < 0.08);
}

test "Wah701 up and down sweeps cover the same endpoints, LFO and CV also work without a detector" {
    var s = try init(std.testing.allocator, 48000);
    s.center = 240;
    s.sweep = 3;
    try std.testing.expect(s.cutoff(0) == 240 and s.cutoff(1) == 1920);
    s.sweep = -3;
    try std.testing.expect(s.cutoff(1) == 240 and s.cutoff(0) == 1920);
    const p = d.Reader(info.params){ .v = &.{ 3, 200, 0, 0, 82, 500 } };
    s.begin(p, &.{ .rate = 48000 });
    _ = s.tick(@splat(0), @splat(0), 1.0 / 3.0);
    try std.testing.expectApproxEqAbs(@as(f32, 400), s.center, 0.001);
    for (0..2400) |_| _ = s.tick(@splat(0), @splat(0), 0);
    try std.testing.expectApproxEqAbs(@as(f32, 400), s.center, 0.001);
    try std.testing.expectEqual(@as(u32, 23), behind(p, 48000));
}

test "Wah701 all seven responses remain bounded at full resonance and keep a silent channel silent" {
    for ([_]f32{ 8000, 48000, 384000 }) |rate| {
        for (0..7) |core| {
            var s = try init(std.testing.allocator, rate);
            s.begin(.{ .v = &.{ @floatFromInt(core), 2100, 95, -50, 100, 1000 } }, &.{ .rate = rate });
            var power: f32 = 0;
            for (0..2048) |i| {
                const x: Pair = .{ 0.35 * @sin(@as(f32, @floatFromInt(i)) * 0.03), 0 };
                const y = s.tick(x, @splat(0), if (i % 200 < 100) -1 else 1);
                if (i == Four.delay + 1) try std.testing.expectApproxEqAbs(@as(f32, 0.35 * @sin(0.03)), s.dry(x)[0], 0.00001);
                try std.testing.expect(@abs(y[0]) < 1.5 and y[1] == 0);
                power += y[0] * y[0];
            }
            try std.testing.expect(power > 0.01);
        }
    }
}
