//! Velvet Sky 80. Eight clocked charge paths, eight interpolated
//! ensemble taps and four dual-head shifters retain separate L/R inputs.
const std = @import("std");
const d = @import("../../dsp.zig");
const bbd = @import("../../bucket.zig");
const time = @import("../time.zig");
const Self = @This();
const Pair = d.Pair;
const both = d.both;
const clamp = std.math.clamp;
const Glide = time.Glide;
pub const modes = [_][]const u8{ "Silk", "Wide", "Rush", "Bloom", "Twin", "Trio", "Strings", "Drift", "Halo", "Air", "Chamber", "Still", "Orbit", "Focus", "Swell", "Hybrid" };
pub const info = d.Info{
    .name = "Velvet Sky 80",
    .what = "Stereo ensemble",
    .words = "80s stereo chorus micro pitch shift analog bucket brigade ensemble width spatial diffusion detune",
    .cv = "Depth",
    .mix = 72,
    .params = &.{
        d.choice("MODE", &modes, 15),
        .{ .name = "RATE HZ", .min = 3, .max = 300, .initial = 25, .digits = 2, .log = true },
        d.knob("DEPTH", 65),
        d.curved("DELAY MS", 6, 22, 12),
        d.knob("WANDER", 22),
        d.knob("ANALOG", 60),
        d.knob("DIGITAL", 25),
        d.knob("PITCH", 15),
        d.range("CENTS", 0, 24, 6),
        d.knob("DIFFUSE", 25),
        d.knob("CROSS", 24),
        d.range("DRIVE DB", -12, 18, 3),
        d.curved("BASS HZ", 40, 400, 120),
        d.knob("AIR", 50),
        d.range("WIDTH", 0, 200, 130),
        d.knob("PROTECT", 60),
        d.choice("CENTER", &.{ "Lock", "Blend", "Wet" }, 0),
    },
};

// A mode changes trajectories and projection. None take ownership of the
// three source faders. Changing modes keeps all clocks and delay histories.
const Shape = struct {
    speed: f32 = 1,
    depth: f32 = 1,
    width: f32 = 1,
    triangle: f32 = 0,
    shimmer: f32 = 0,
    drift: f32 = 1,
    pitch: f32 = 1,
    diffuse: f32 = 1,
    bias: f32 = 0,
    orbit: f32 = 0,
    dynamic: f32 = 0,
    treble: f32 = 1,
    trio: f32 = 0,
};
const shapes = [modes.len]Shape{
    .{ .speed = 0.75, .depth = 0.73, .triangle = 0.58, .width = 0.82 }, // Silk
    .{ .speed = 0.88, .width = 1.26, .bias = 0.48 }, // Wide
    .{ .speed = 2.2, .depth = 0.8, .triangle = 0.75 }, // Rush
    .{ .speed = 1.2, .depth = 1.46, .diffuse = 1.2 }, // Bloom
    .{ .triangle = 1, .bias = 1.36, .orbit = 0.39 }, // Twin
    .{ .speed = 1.19, .depth = 1.22, .trio = 1 }, // Trio
    .{ .trio = 0.78, .shimmer = 1, .depth = 1.15 }, // Strings
    .{ .speed = 0.71, .drift = 2.8, .treble = 0.65 }, // Drift
    .{ .speed = 0.68, .depth = 0.55, .pitch = 1.47, .diffuse = 1.65 }, // Halo
    .{ .speed = 1.4, .shimmer = 0.62, .treble = 1.65 }, // Air
    .{ .speed = 0.55, .depth = 0.45, .bias = 1.8, .diffuse = 2.25 }, // Chamber
    .{ .speed = 0, .depth = 0, .bias = 1.34, .pitch = 0 }, // Still
    .{ .speed = 1.13, .orbit = 1, .width = 1.2 }, // Orbit
    .{ .speed = 0.92, .depth = 0.58, .width = 0.78, .treble = 1.16, .dynamic = 0.35 }, // Focus
    .{ .speed = 1.06, .depth = 1.28, .dynamic = 1 }, // Swell
    .{ .triangle = 0.18, .shimmer = 0.22, .trio = 0.2 }, // Hybrid
};

const cells = 512;
const Group = struct {
    chips: [2]bbd.Chip(cells) = @splat(.{}),
    slow: d.Lfo = .{},
    clear: d.Lfo = .{},
    flutter: d.Lfo = .{},
    drift: d.Lfo = .{},
};
const centers = [_]f32{ 7.3, 11.7, 16.1, 21.3 };
const swings = [_]f32{ 0.45, 0.75, 1.10, 0.6 };
const rates = [_]f32{ 1, 0.68, 1.24, 0.44 };
const offsets = [_]f32{ 0.31, -0.56, 0.87, -1.13 };
const Diffuser = struct {
    line: d.Line,
    left: usize,
    right: usize,

    fn init(a: std.mem.Allocator, rate: f32, ms: Pair) !Diffuser {
        const frames = @round(ms * both(rate * 0.001));
        return .{
            .line = try .init(a, d.loudest(frames)),
            .left = @intFromFloat(frames[0] - 1),
            .right = @intFromFloat(frames[1] - 1),
        };
    }
    fn tick(s: *Diffuser, input: Pair, gain: f32) Pair {
        const lag = Pair{ s.line.tap(s.left)[0], s.line.tap(s.right)[1] };
        const out = lag - input * both(gain);
        s.line.push(input + out * both(gain));
        return out;
    }
};
const lengths = [_]Pair{ .{ 0.79, 1.09 }, .{ 1.33, 1.47 }, .{ 1.81, 2.23 }, .{ 2.71, 2.49 }, .{ 3.31, 3.71 }, .{ 4.09, 4.51 }, .{ 5.27, 5.89 }, .{ 7.01, 6.67 } };

const Shift = struct {
    phase: f64 = 0,
    advance: Glide = .{},

    // Complementary raised cosines extinguish each moving head when it
    // wraps. The slope of the read pointer, not its position, sets pitch.
    const window = 0.037;
    fn tune(s: *Shift, cents: f32, rate: f32) void {
        const speed = 1.0 - @exp2(@as(f64, cents) / 1200.0);
        s.advance.tune(@floatCast(speed / (window * rate)), rate);
    }
    fn tick(s: *Shift, line: *const d.Line, rate: f32, comptime channel: usize, delay_ms: f32) f32 {
        s.phase += s.advance.next();
        s.phase -= @floor(s.phase);
        const p: f32 = @floatCast(s.phase);
        const h = time.wrap(p + 0.5);
        const t = delay_ms * 0.001;
        const a = line.smooth(rate * (t + p * window))[channel];
        const b = line.smooth(rate * (t + h * window))[channel];
        return b + (a - b) * (0.5 - 0.5 * @cos(std.math.tau * p));
    }
};

rate: f32,
filter: bbd.Filter,
noise: d.Noise = .{},
groups: [4]Group = @splat(.{}),
history: d.Line,
shifts: [4]Shift = @splat(.{}),
diffusers: [lengths.len]Diffuser,
shape: Shape = .{},
target: Shape = .{},
control: f32,
motion: f32,
rate_hz: Glide = .{},
depth: Glide = .{},
delay: Glide = .{},
wander: Glide = .{},
analog: Glide = .{},
digital: Glide = .{},
pitch: Glide = .{},
diffuse: Glide = .{},
cross: Glide = .{},
drive: Glide = .{},
width: Glide = .{},
protect: Glide = .{},
center: Glide = .{},
air: Glide = .{},
depth_cv: f32 = 0,
bass: d.Svf.Setup,
cut: [2]d.Svf = @splat(.{}),
low: f32,
high: f32,
body: f32 = 0,
top: f32 = 0,
detector: f32,
attack: f32,
release: f32,
onset: f32 = 0,
average: f32 = 0,
energy: Pair = both(0),
guard: f32 = 1,
return_path: Pair = both(0),
return_low: time.Low = .{},
return_pole: f32,

pub fn init(a: std.mem.Allocator, rate: f32) !Self {
    if (!std.math.isFinite(rate) or rate < 8000 or rate > 384000) return error.BadSampleRate;
    var diffusers: [lengths.len]Diffuser = undefined;
    var count: usize = 0;
    errdefer for (diffusers[0..count]) |*stage| stage.line.deinit(a);
    for (&diffusers, lengths) |*stage, ms| {
        stage.* = try .init(a, rate, ms);
        count += 1;
    }
    var s = Self{
        .rate = rate,
        .history = try .init(a, rate * 0.061),
        .filter = .init(@min(8200, 0.35 * rate), rate),
        .diffusers = diffusers,
        .control = d.reach(17, rate),
        .motion = d.reach(6, rate),
        .bass = .init(.high, 120, 0.7071, 0, rate),
        .low = d.corner(500, rate),
        .high = d.corner(4000, rate),
        .detector = d.reach(34, rate),
        .attack = d.reach(1.5, rate),
        .release = d.reach(105, rate),
        .return_pole = d.corner(5300, rate),
    };
    for (&s.groups, 0..) |*g, k| {
        const i: f64 = @floatFromInt(k);
        g.slow.phase = 0.06 + 0.223 * i;
        g.clear.phase = 0.29 + 0.17 * i;
        g.flutter.phase = 0.19 + 0.25 * i;
        g.drift.cycle = @intCast(137 * k + 51);
        g.drift.phase = 0.12 + 0.16 * i;
    }
    for (&s.shifts, 0..) |*head, i| head.phase = 0.09 + @as(f64, @floatFromInt(i)) * 0.21;
    return s;
}

pub fn deinit(s: *Self, a: std.mem.Allocator) void {
    s.history.deinit(a);
    for (&s.diffusers) |*stage| stage.line.deinit(a);
}

pub fn begin(s: *Self, panel: d.Reader(info.params), _: *const d.Clock) void {
    var bounded: [info.params.len]f32 = undefined;
    for (panel.v, info.params, &bounded) |raw, spec, *v| {
        v.* = if (std.math.isFinite(raw)) clamp(raw, @as(f32, @floatFromInt(spec.min)), @as(f32, @floatFromInt(spec.max))) else @floatFromInt(spec.initial);
    }
    const p = d.Reader(info.params){ .v = &bounded };
    s.target = shapes[p.pick("MODE")];
    if (s.rate_hz.coeff == 1) s.shape = s.target;
    s.rate_hz.tune(p.get("RATE HZ"), s.rate);
    s.depth.tune(p.part("DEPTH"), s.rate);
    s.delay.tune(p.get("DELAY MS"), s.rate);
    s.wander.tune(p.part("WANDER"), s.rate);
    const sum = @max(0.01, p.part("ANALOG") + p.part("DIGITAL") + p.part("PITCH"));
    s.analog.tune(p.part("ANALOG") / sum, s.rate);
    s.digital.tune(p.part("DIGITAL") / sum, s.rate);
    s.pitch.tune(p.part("PITCH") / sum, s.rate);
    for (&s.shifts, [_]f32{ -1, 1, -11.0 / 6.0, 11.0 / 6.0 }) |*head, tune| {
        head.tune(tune * p.get("CENTS") * s.target.pitch, s.rate);
    }
    s.diffuse.tune(p.part("DIFFUSE"), s.rate);
    s.cross.tune(p.part("CROSS"), s.rate);
    s.drive.tune(0.23 * p.gain("DRIVE DB"), s.rate);
    s.bass = .init(.high, p.get("BASS HZ"), 0.7071, 0, s.rate);
    s.air.tune(p.part("AIR") * 2, s.rate);
    s.width.tune(p.part("WIDTH"), s.rate);
    s.protect.tune(p.part("PROTECT"), s.rate);
    s.center.tune(switch (p.pick("CENTER")) {
        0 => 0,
        1 => 0.23,
        else => 1,
    }, s.rate);
}

fn ensemble(s: *Self, input: Pair, cv: f32) Pair {
    const m = &s.shape;
    const hz = s.rate_hz.next() * m.speed;
    const step = hz / s.rate;
    const delay = s.delay.next();
    const spread = @min(1, (delay - 3) / 4.7, (24 - delay) / 9.3);
    const wander = s.wander.next() * m.drift;
    const drive = s.drive.next();
    const cross = s.cross.next();
    s.depth_cv += s.motion * (cv - s.depth_cv);
    const depth = clamp(s.depth.next() + s.depth_cv, 0, 1) * m.depth * 1.6;
    // Even at full crossfeed only a quarter of the previous wet pair
    // returns. Damping and limiting act before it reaches any delay line.
    const feed = input + d.swap(s.return_path) * both(cross * 0.25);
    s.history.push(feed);
    var analog = both(0);
    var digital = both(0);
    var pitch = both(0);
    const phase = s.groups[0].slow;
    for (&s.groups, 0..) |*g, k| {
        const speed = rates[k];
        g.slow.step = step * speed;
        g.clear.step = step * (1.83 - speed * 0.73);
        g.flutter.step = @min(8, hz * (12 + speed * 8)) / s.rate;
        g.drift.step = step * (0.08 + 0.37 * speed);
        const sine = g.slow.at(0, 0);
        const shape = sine + m.triangle * (g.slow.at(1, 0) - sine);
        const third = phase.at(0, @as(f32, @floatFromInt(k % 3)) / 3);
        const flutter = m.shimmer * 0.14 * g.flutter.at(0, 0);
        const drift = wander * 0.69 * g.drift.at(6, 0);
        const primary = shape + m.trio * (third - shape);
        const sweep = depth * swings[k] * (primary + flutter + drift);
        const bias = offsets[k] * m.bias;
        const center = delay + (centers[k] - 12) * spread;
        const clocked = both(center) + Pair{ sweep + bias, -sweep - bias };
        inline for (0..2) |ch| {
            const speed_bbd = (cells * 1000) / (clamp(clocked[ch], 3, 24) * s.rate);
            analog[ch] += g.chips[ch].tick(&s.filter, feed[ch], speed_bbd, drive, 1 / drive, 0, &s.noise);
        }

        const arc = depth * swings[3 - k] * 1.31;
        const left = g.clear.at(0, 0) - flutter + drift;
        const right = g.clear.at(0, 0.38) - flutter - drift;
        const delays = both(delay + centers[3 - k] * 0.72) + Pair{ arc * left - bias, arc * right + bias };
        digital += s.history.apart(delays * both(s.rate * 0.001));
        g.slow.next();
        g.clear.next();
        g.flutter.next();
        g.drift.next();
    }
    inline for (&s.shifts, [_]f32{ 8, 12, 17, 23 }, 0..) |*head, lag, k| {
        pitch[k % 2] += head.tick(&s.history, s.rate, k % 2, lag);
    }
    const layered = analog * both(0.25 * s.analog.next()) + digital * both(0.25 * s.digital.next()) + pitch * both(0.5 * s.pitch.next());
    s.return_path = s.return_low.run(d.limit(layered, 1.5), s.return_pole);
    const pan = m.orbit * 0.65 * phase.at(0, 0.25);
    const image = layered * Pair{ 1 + pan, 1 - pan };
    var cloud = image;
    for (&s.diffusers, 0..) |*stage, k| cloud = stage.tick(cloud, if (k % 2 == 0) 0.56 else -0.48);
    const amount = @min(1, s.diffuse.next() * m.diffuse);
    return (image + (cloud - image) * both(amount)) * both(1.65);
}

fn spatial(s: *Self, input: Pair, wet: Pair) Pair {
    const m = &s.shape;
    const level = d.loudest(input);
    s.onset += s.attack * (level - s.onset);
    s.average += s.release * (level - s.average);
    const transient = @max(0, s.onset - s.average) / (0.01 + s.onset);
    const gain = 1 - 0.90 * m.dynamic * transient;
    const central = 0.5 * (wet[0] + wet[1]);
    const anchor = input + (both(central) - input) * both(s.center.next());
    // Keep the original side in Lock. Only process the new side, removing
    // sub-bass then using complementary residuals at 500 Hz and 4 kHz.
    const hi = s.cut[1].tick(&s.bass, s.cut[0].tick(&s.bass, wet));
    const side = 0.5 * (hi[0] - hi[1]);
    s.body += s.low * (side - s.body);
    s.top += s.high * (side - s.top);
    const color = s.body * 0.55 + (s.top - s.body) + (side - s.top) * m.treble * s.air.next();
    const added = color * gain * m.width * s.width.next();

    // Estimate a side allowance from the center, retaining some energy
    // reference for genuinely anti-phase stereo input. This limits *new*
    // decorrelation and cannot force pre-existing stereo into correlation.
    const mid = 0.5 * (anchor[0] + anchor[1]);
    const existing = 0.5 * (anchor[0] - anchor[1]);
    const energy = Pair{ mid * mid + 0.25 * existing * existing, added * added };
    s.energy += both(s.detector) * (energy - s.energy);
    const strength = s.protect.next();
    const rho = 0.95 * strength;
    const allowed = s.energy[0] * (1 - rho) / (1 + rho);
    const limit = @min(1, @sqrt((allowed + 1e-12) / (s.energy[1] + 1e-12)));
    const target = 1 + strength * (limit - 1);
    s.guard += (if (target < s.guard) s.attack else s.release) * (target - s.guard);
    const expansion = added * s.guard;
    return anchor + Pair{ expansion, -expansion };
}

fn clean(value: f32) f32 {
    return if (std.math.isFinite(value)) clamp(value, -8, 8) else 0;
}
pub fn tick(s: *Self, in: Pair, _: Pair, cv: f32) Pair {
    inline for (@typeInfo(Shape).@"struct".field_names) |f| {
        const value = &@field(s.shape, f);
        value.* += s.control * (@field(s.target, f) - value.*);
    }
    const input = Pair{ clean(in[0]), clean(in[1]) };
    const wet = s.ensemble(input, clamp(clean(cv), -1, 1));
    return s.spatial(input, wet);
}

const Probe = struct {
    values: [info.params.len]f32 = blk: {
        var vals: [info.params.len]f32 = undefined;
        for (info.params, 0..) |p, i| vals[i] = @floatFromInt(p.initial);
        break :blk vals;
    },
    fn set(p: *Probe, comptime name: []const u8, x: f32) void {
        inline for (info.params, 0..) |spec, i| {
            if (comptime std.mem.eql(u8, name, spec.name)) {
                p.values[i] = x;
                return;
            }
        }
        @compileError("unknown parameter " ++ name);
    }
    fn apply(p: *const Probe, s: *Self) void {
        s.begin(.{ .v = &p.values }, &.{ .rate = s.rate });
    }
};

test "Velvet Sky 80 all modes add stereo to mono and keep the input sum in Lock" {
    const a = std.testing.allocator;
    var p: Probe = .{};
    for (0..modes.len) |mode| {
        var s = try init(a, 44100);
        defer s.deinit(a);
        p.set("MODE", @floatFromInt(mode));
        p.apply(&s);
        var noise: d.Noise = .{};
        var moved: f32 = 0;
        for (0..3000) |i| {
            const x = noise.next() * 0.32;
            const in: Pair = switch (i / 2000) {
                0 => both(x),
                else => .{ x, if (i % 2 == 0) -x else 0 },
            };
            const y = s.tick(in, both(0), 0);
            try std.testing.expectApproxEqAbs(in[0] + in[1], y[0] + y[1], 2e-6);
            if (i < 2000) moved += @abs(y[0] - y[1]);
        }
        try std.testing.expect(moved > 1);
    }
}

test "Velvet Sky 80 each engine preserves independent inputs before projection" {
    const a = std.testing.allocator;
    var p: Probe = .{};
    p.set("CROSS", 0);
    inline for (.{ "ANALOG", "DIGITAL", "PITCH" }) |name| {
        p.set("ANALOG", 0);
        p.set("DIGITAL", 0);
        p.set("PITCH", 0);
        p.set(name, 100);
        var s = try init(a, 48000);
        defer s.deinit(a);
        p.apply(&s);
        var heard: f32 = 0;
        for (0..4200) |i| {
            const x = 0.25 * @sin(@as(f32, @floatFromInt(i)) * 0.13);
            const out = s.ensemble(.{ 0, x }, 0);
            try std.testing.expectEqual(@as(f32, 0), out[0]);
            heard += out[1] * out[1];
        }
        try std.testing.expect(heard > 1);
    }
}

test "Velvet Sky 80 depth CV moves the field while Still holds its clocks" {
    const a = std.testing.allocator;
    var p: Probe = .{};
    p.set("DEPTH", 0);
    p.set("PITCH", 0);
    for ([_]f32{ 11, 15 }) |mode| {
        p.set("MODE", mode);
        var ref = try init(a, 48000);
        defer ref.deinit(a);
        var s = try init(a, 48000);
        defer s.deinit(a);
        p.apply(&s);
        p.apply(&ref);
        var delta: f32 = 0;
        for (0..4000) |i| {
            const x = both(0.33 * @sin(@as(f32, @floatFromInt(i)) * 0.167));
            const out = s.tick(x, both(0), 1);
            const dry = ref.tick(x, both(0), 0);
            delta += @abs(out[0] - dry[0]);
        }
        if (mode == 11) try std.testing.expectEqual(@as(f32, 0), delta) else try std.testing.expect(delta > 10);
    }
}

test "Velvet Sky 80 the bass cut and protective gain act only on the new side" {
    const a = std.testing.allocator;
    var power: [3]f32 = @splat(0);
    for ([_]f32{ 40, 1550, 1550 }, 0..) |hz, k| {
        var s = try init(a, 48000);
        defer s.deinit(a);
        var p: Probe = .{};
        p.set("PROTECT", if (k == 2) 100 else 0);
        p.apply(&s);
        for (0..6000) |i| {
            const x = @sin(@as(f32, @floatFromInt(i)) * hz * (std.math.tau / 48000.0));
            const in = both(0.15 * x);
            const out = s.spatial(in, .{ x, -x });
            const added = out[0] - in[0];
            try std.testing.expectApproxEqAbs(in[0] + in[1], out[0] + out[1], 2e-6);
            if (i >= 3000) power[k] += added * added;
        }
    }
    try std.testing.expect(power[1] > 100 and power[0] < 0.002 * power[1]);
    try std.testing.expect(power[2] < 0.01 * power[1]);
}

test "Velvet Sky 80 full controls stay finite through mode changes and sample rates" {
    const a = std.testing.allocator;
    try std.testing.expectError(error.BadSampleRate, init(a, 0));
    for ([_]f32{ 8000, 96000, 192000, 384000 }) |rate| {
        var s = try init(a, rate);
        defer s.deinit(a);
        var p: Probe = .{};
        for (&p.values, info.params) |*v, spec| v.* = @floatFromInt(spec.max);
        var noise: d.Noise = .{};
        for (0..modes.len) |mode| {
            p.set("MODE", @floatFromInt(mode));
            p.set("DELAY MS", if (mode % 2 == 0) 6 else 22);
            p.apply(&s);
            const count: usize = @intFromFloat(rate * 0.003);
            for (0..count) |_| {
                const out = s.tick(.{ noise.next(), noise.next() }, both(0), noise.next());
                try std.testing.expect(d.loudest(out) < 12);
            }
        }
    }
}

test "Velvet Sky 80 four pitch heads track their assigned cents across a window wrap" {
    const a = std.testing.allocator;
    const rate = 48000.0;
    // The two heads are 18.5 ms apart. At 2 kHz that is exactly 37
    // cycles, so the reference sine is independent of their crossfade.
    const omega = std.math.tau * 2000.0 / rate;
    var line = try d.Line.init(a, rate * 0.061);
    defer line.deinit(a);
    for ([_]f32{ -6, 6, -11, 11 }) |cents| {
        var head = Shift{ .phase = if (cents > 0) 0.013 else 0.987 };
        head.tune(cents, rate);
        const ratio = @exp2(@as(f64, cents) / 1200.0);
        const start = head.phase;
        for (0..15000) |n| {
            const i: f64 = @floatFromInt(n);
            line.push(both(@floatCast(@sin(omega * i))));
            const out = head.tick(&line, rate, 0, 8);
            if (n < 3000) continue;
            const expected: f32 = @floatCast(@sin(omega * (i * ratio + ratio - 1 - rate * (0.008 + start * Shift.window))));
            try std.testing.expectApproxEqAbs(expected, out, 0.001);
        }
    }
}
