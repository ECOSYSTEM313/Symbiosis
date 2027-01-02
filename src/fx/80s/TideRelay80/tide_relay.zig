//! Tide Relay 80. Two fixed-rate stereo delays and a variable-clock line.
//! The delay stores decoded stereo values so changing converter never
//! reinterprets a previous word and HOLD never has to requantize it.
const std = @import("std");
const d = @import("../../dsp.zig");
const Self = @This();
const Pair = d.Pair;
const both = d.both;
const clamp = std.math.clamp;
const Mode = enum { dynamic, drive_line, clock };
const Route = enum { output, loop, input, orbit };
const Wave = enum { sine, triangle, drift, envelope };
pub const modes = [_][]const u8{ "Dynamic", "Drive Line", "Clock" };
pub const info = d.Info{
    .name = "Tide Relay 80",
    .what = "Dynamic delay",
    .words = "80s stereo echo delay dynamic ducking key envelope compander clock drive differential ping pong dub hold",
    .side = "Key",
    .cv = "Time",
    .mix = 36,
    .params = &.{
        d.choice("MODE", &modes, 0),
        d.choice("SYNC", &d.sync_names, 0),
        d.curved("TIME MS", 5, 4500, 375),
        d.range("FEEDBACK", -97, 97, 48),
        d.knob("CROSS", 70),
        d.curved("HP HZ", 15, 1800, 95),
        d.curved("LP HZ", 450, 20000, 9800),
        d.knob("DRIVE", 24),
        d.choice("ROUTE", &.{ "Output", "Loop", "Input", "Orbit" }, 0),
        d.knob("DUCK", 65),
        d.range("THRESH DB", -60, 0, -24),
        d.curved("RELEASE MS", 15, 2400, 215),
        d.choice("WAVE", &.{ "Sine", "Triangle", "Drift", "Envelope" }, 0),
        .{ .name = "RATE HZ", .min = 5, .max = 800, .initial = 38, .digits = 2, .log = true },
        d.range("CENTS", 0, 60, 4),
        d.toggle("INVERT", false),
        d.toggle("HOLD", false),
    },
};

line: d.Line,
rate: f32,
mode: Mode = .dynamic,
route: Route = .output,
wave: Wave = .sine,
lfo: d.Lfo = .{},
sided: bool = false,
feedback: f32 = 0,
cross: f32 = 0,
drive: f32 = 0,
threshold: f32 = 1,
duck: f32 = 0,
attack: f32,
release: f32 = 0,
env: f32 = 0,
slew: f32,
polarity: f32 = 1,
target_polarity: f32 = 1,
cv: f32 = 1,
tap: f32 = 0,
old_tap: f32 = 0,
target_tap: f32 = 0,
fade: f32 = 1,
fade_step: f32,
max_tap: f32,
hold: bool = false,
period: usize = 1,
excursion: f32 = 0,
offset: Pair = both(0),
clock_depth: f32 = 0,
clock_base: f32 = 1,
clock_step: f32 = 1,
phase: f64 = 0,
last_input: Pair = both(0),
older: Pair = both(0),
newer: Pair = both(0),
aa: [2]d.Svf = @splat(.{}),
reconstruct: d.Svf = .{},
cut: d.Svf.Setup = .{},
hp: d.Svf = .{},
lp: d.Svf = .{},
high: d.Svf.Setup = .{},
low: d.Svf.Setup = .{},
dc: Pair = both(0),
servo: f32 = 0,
amp: Preamp = .{},
delta: Differential = .{},

pub fn init(a: std.mem.Allocator, rate: f32) !Self {
    if (!std.math.isFinite(rate) or rate < 8000 or rate > 384000) return error.BadSampleRate;
    return .{
        .line = try d.Line.init(a, rate * 4.55),
        .rate = rate,
        .max_tap = rate * 4.5,
        .attack = d.reach(1.5, rate),
        .slew = d.reach(4, rate),
        .fade_step = 1 / (0.018 * rate),
    };
}

pub fn deinit(s: *Self, a: std.mem.Allocator) void {
    s.line.deinit(a);
}

pub fn begin(s: *Self, panel: d.Reader(info.params), c: *const d.Clock) void {
    var values: [info.params.len]f32 = undefined;
    for (&values, panel.v, info.params) |*v, x, spec| {
        v.* = if (std.math.isFinite(x)) clamp(x, @as(f32, @floatFromInt(spec.min)), @as(f32, @floatFromInt(spec.max))) else @floatFromInt(spec.initial);
    }
    const p = d.Reader(info.params){ .v = &values };
    const start = s.tap == 0;
    const hold = p.on("HOLD");
    const mode: Mode = @fromBackingInt(@intCast(p.pick("MODE")));
    const sync = p.pick("SYNC");
    const bpm = if (std.math.isFinite(c.tempo) and c.tempo > 0) c.tempo else 120;
    const seconds = if (sync == 0) p.get("TIME MS") / 1000 else clamp(d.lengths[sync - 1] * 60 / bpm, 0.005, 4.5);
    const hz = p.get("RATE HZ");
    s.lfo.step = hz / s.rate;
    s.wave = @fromBackingInt(@intCast(p.pick("WAVE")));
    s.route = @fromBackingInt(@intCast(p.pick("ROUTE")));
    s.sided = c.sided;
    const drive = p.part("DRIVE");
    if (drive != s.drive) s.amp.rebias(0.08 + 3 * drive * drive);
    s.drive = drive;
    s.feedback = p.part("FEEDBACK");
    s.cross = p.part("CROSS");
    s.threshold = p.gain("THRESH DB");
    s.duck = p.part("DUCK");
    s.release = d.reach(p.get("RELEASE MS"), s.rate);
    s.target_polarity = if (p.on("INVERT")) -1 else 1;
    if (start) s.polarity = s.target_polarity;

    // Cap the read-head excursion at 40 ms. For a sinusoidal delay the
    // maximum pitch ratio is 1 + 2*pi*rate_hz*excursion_seconds.
    s.clock_depth = @exp2(p.get("CENTS") / 1200) - 1;
    const slope = if (s.wave == .triangle) @as(f32, 4) else std.math.tau;
    s.excursion = @min(0.040, s.clock_depth / (slope * hz)) * s.rate;
    if (start or !hold) {
        const changed = mode != s.mode;
        if (changed or s.hold) {
            s.amp = .{};
            s.delta = .{};
            s.dc = both(0);
        }
        s.mode = mode;
        // The clocked machine has at most 1.5 seconds of full-rate cells.
        // Longer times spend longer in each cell. Reserve clock headroom
        // for cents modulation so at most one event is due per host frame.
        const stretch = @max(1, seconds / 1.5);
        s.clock_base = if (mode == .clock) @min(0.92, 64000 / s.rate) / stretch else 1;
        const cell_rate = s.clock_base * s.rate;
        const bandwidth = @min(0.405 * cell_rate, 17000 / @sqrt(stretch));
        s.cut = .init(.low, bandwidth, 0.7071, 0, s.rate);
        s.high = .init(.high, @min(0.4 * cell_rate, p.get("HP HZ")), 0.7071, 0, cell_rate);
        s.low = .init(.low, @min(0.44 * cell_rate, p.get("LP HZ")), 0.7071, 0, cell_rate);
        s.servo = d.corner(9, cell_rate);
        s.target_tap = seconds * cell_rate;
        if (start or changed) {
            s.clock_step = s.clock_base;
            s.phase = 0;
            if (changed) {
                s.aa = @splat(.{});
                s.reconstruct = .{};
                s.last_input = both(0);
                s.older = both(0);
                s.newer = both(0);
            }
        }
        if (start) s.tap = s.target_tap;
    }
    if (hold and !s.hold) {
        s.period = @intFromFloat(@round(clamp(s.tap * s.cv, 4, s.max_tap)));
    }
    s.hold = hold;
}

fn clean(x: f32) f32 {
    return if (std.math.isFinite(x)) clamp(x, -8, 8) else 0;
}

// Adaptive differential quantization. Change the step immediately on
// overload, recover gradually, and preserve exact digital zero at rest.
const Differential = struct {
    prediction: Pair = both(0),
    span: Pair = both(0),
    fn convert(s: *Differential, x: Pair) Pair {
        const residual = x - s.prediction;
        s.span = @max(@max(both(1.0 / 1024.0), @abs(residual)), s.span * both(0.997));
        const step = s.span * both(1.0 / 2047.0);
        const decoded = s.prediction + @round(residual / step) * step;
        s.prediction = @select(f32, x == both(0), both(0), decoded);
        return s.prediction;
    }
};

// Asymmetric soft knee f(x) = x / sqrt(1 + k*x*x), with a stronger
// positive knee. Average the transfer over each input segment using its
// primitive x*x / (1 + sqrt(1 + k*x*x)) to suppress high-drive aliasing.
const Preamp = struct {
    prev: Pair = both(0),
    integral: Pair = both(0),
    fn rebias(s: *Preamp, strength: f32) void {
        // An automated change of knee must use the same primitive at
        // both endpoints or a nearly steady input can produce a spike.
        const x = s.prev;
        const k = @select(f32, x > both(0), both(strength * 1.45), both(strength * 0.8));
        s.integral = x * x / (both(1) + @sqrt(both(1) + k * x * x));
    }

    fn process(s: *Preamp, x: Pair, strength: f32) Pair {
        const k = @select(f32, x > both(0), both(strength * 1.45), both(strength * 0.8));
        const root = @sqrt(both(1) + k * x * x);
        const area = x * x / (both(1) + root);
        const delta = x - s.prev;
        const close = @abs(delta) < both(0.0005);
        const avg = (area - s.integral) / @select(f32, close, both(1), delta);
        s.prev = x;
        s.integral = area;
        return @select(f32, close, x / root, avg);
    }
};

fn compand(x: Pair) Pair {
    const scale = @as(f32, 2047) / @log(@as(f32, 16));
    const encoded = @round(@log(both(1) + @abs(x) * both(15)) * both(scale));
    const magnitude = (@exp(encoded * both(1 / scale)) - both(1)) * both(1.0 / 15.0);
    return @select(f32, x < both(0), -magnitude, magnitude);
}

fn store(s: *Self, source: Pair, regen: Pair) Pair {
    const drive = s.drive;
    switch (s.mode) {
        .dynamic => {
            const x = source * both(1 + 0.25 * drive) + regen;
            return s.delta.convert(d.limit(x / @sqrt(both(1) + both(drive * drive) * x * x), 2));
        },
        .drive_line => {
            const x = source * both(1 + 2 * drive) + regen;
            const y = s.amp.process(x, 0.08 + 3 * drive * drive);
            s.dc += both(s.servo) * (y - s.dc);
            return @round(d.limit(y - s.dc, 1) * both(4095)) * both(1.0 / 4095.0);
        },
        .clock => return compand(d.limit(source * both(1 + drive) + regen, 1)),
    }
}

fn read(s: *const Self, time: f32) Pair {
    const n = clamp(time * s.cv, 4, s.max_tap);
    if (s.mode == .clock or d.loudest(s.offset) == 0) return s.line.smooth(n - 1);
    const offset = d.limit(s.offset, n * 0.6);
    return s.line.apart(both(n - 1) + offset);
}

fn event(s: *Self, input: Pair, amount: f32) Pair {
    if (s.hold) {
        // Reinsert exactly the stored bits. Filters and drive are outside
        // this path, so a sustained capture cannot degrade on each pass.
        const held = s.line.tap(s.period - 1);
        s.line.push(held);
        return held;
    }
    if (s.fade >= 1 and s.target_tap != s.tap) {
        s.old_tap = s.tap;
        s.tap = s.target_tap;
        s.fade = 0;
    }
    var wet = s.read(s.tap);
    if (s.fade < 1) {
        const old = s.read(s.old_tap);
        wet = old + (wet - old) * both(s.fade);
        s.fade = @min(1, s.fade + s.fade_step / s.clock_base);
    }
    var loop = wet + both(s.cross) * (d.swap(wet) - wet);
    loop = s.lp.tick(&s.low, s.hp.tick(&s.high, loop));
    const fb = s.feedback * (if (s.route == .loop) 1 - amount else 1);
    const send = if (s.route == .input) 1 - amount else 1;
    s.line.push(s.store(input * both(send), loop * both(fb)));
    return wet;
}

fn clocked(s: *Self, input: Pair, motion: f32, amount: f32) Pair {
    // Vary the cell clock, not the read address, for pitch motion. Sample
    // the anti-aliased input at the crossing between adjacent host frames.
    s.clock_step += s.slew * (s.clock_base * (1 + s.clock_depth * motion) - s.clock_step);
    const x = s.aa[1].tick(&s.cut, s.aa[0].tick(&s.cut, input));
    s.phase += s.clock_step;
    if (s.phase >= 1) {
        s.phase -= 1;
        const t: f32 = @floatCast(s.phase / s.clock_step);
        const sampled = x + (s.last_input - x) * both(t);
        s.older = s.newer;
        s.newer = s.event(sampled, amount);
    }
    s.last_input = x;
    const y = s.older + (s.newer - s.older) * both(@floatCast(s.phase));
    return s.reconstruct.tick(&s.cut, y);
}

pub fn tick(s: *Self, in: Pair, side: Pair, cv: f32) Pair {
    const x = Pair{ clean(in[0]), clean(in[1]) };
    const level = if (s.sided) @max(@abs(clean(side[0])), @abs(clean(side[1]))) else d.loudest(x);
    s.env += (level - s.env) * (if (level > s.env) s.attack else s.release);
    const activity = 1 - s.threshold / @max(s.threshold, s.env);
    const amount = s.duck * activity;
    const wave: usize = switch (s.wave) {
        .sine => 0,
        .triangle => 1,
        .drift => 6,
        .envelope => 0,
    };
    const motion = if (s.wave == .envelope) activity else s.lfo.at(wave, 0);
    s.cv += s.slew * (@exp2(clamp(clean(cv), -1, 1)) - s.cv);
    s.polarity += s.slew * (s.target_polarity - s.polarity);
    var y: Pair = undefined;
    if (s.mode == .clock) {
        y = s.clocked(x, motion, amount);
    } else {
        if (s.excursion > 0 or d.loudest(s.offset) > 0) {
            const other = if (s.wave == .envelope) -motion else s.lfo.at(wave, 0.25);
            const move = both(s.slew) * (Pair{ motion, other } * both(s.excursion) - s.offset);
            // A sharp detector transient must not reverse the read head.
            s.offset += d.limit(move, @max(0.004, s.clock_depth));
            if (s.excursion == 0 and d.loudest(s.offset) < 0.001) s.offset = both(0);
        }
        y = s.event(x, amount);
    }
    if (!s.hold) switch (s.route) {
        .output => y *= both(1 - amount),
        .orbit => {
            const pan = amount * (if (s.wave == .envelope) s.lfo.at(0, 0) else motion);
            y *= @sqrt(Pair{ 1 - pan, 1 + pan });
        },
        else => {},
    };
    s.lfo.next();
    return y * both(s.polarity);
}

const TestPanel = struct {
    values: [info.params.len]f32 = blk: {
        var vals: [info.params.len]f32 = undefined;
        for (info.params, 0..) |p, i| vals[i] = @floatFromInt(p.initial);
        break :blk vals;
    },

    fn set(p: *TestPanel, comptime name: []const u8, x: f32) void {
        inline for (info.params, 0..) |spec, i| {
            if (comptime std.mem.eql(u8, name, spec.name)) {
                p.values[i] = x;
                return;
            }
        }
        @compileError("unknown control " ++ name);
    }

    fn apply(p: *const TestPanel, s: *Self, sided: bool) void {
        s.begin(.{ .v = &p.values }, &.{ .rate = s.rate, .tempo = 120, .sided = sided });
    }

    fn impulse() TestPanel {
        var p: TestPanel = .{};
        p.set("TIME MS", 10);
        p.set("FEEDBACK", 0);
        p.set("DRIVE", 0);
        p.set("CENTS", 0);
        p.set("DUCK", 0);
        return p;
    }
};

test "Tide Relay 80 precise first echo, signed cross-return, independent wet inversion and tempo" {
    const a = std.testing.allocator;
    var p = TestPanel.impulse();
    var s = try init(a, 48000);
    defer s.deinit(a);
    p.set("CROSS", 100);
    p.set("FEEDBACK", -66);
    p.set("INVERT", 1);
    p.apply(&s, false);
    for (0..961) |n| {
        const y = s.tick(if (n == 0) .{ 0.6, 0 } else both(0), both(0), 0);
        if (n < 480) try std.testing.expectEqual(both(0), y);
        if (n == 480) try std.testing.expectApproxEqAbs(@as(f32, -0.6), y[0], 1e-4);
        if (n == 960) try std.testing.expect(y[1] > 0.05 and @abs(y[0]) < 0.001);
    }
    p.set("SYNC", 8);
    p.apply(&s, false);
    try std.testing.expectEqual(@as(f32, 18000), s.target_tap);
    s.begin(.{ .v = &p.values }, &.{ .rate = 48000, .tempo = 0 });
    try std.testing.expectEqual(@as(f32, 18000), s.target_tap);
}

test "Tide Relay 80 key can suppress the send, first return or regeneration independently" {
    const a = std.testing.allocator;
    var p = TestPanel.impulse();
    p.set("DUCK", 100);
    p.set("THRESH DB", -36);
    p.set("FEEDBACK", 70);
    p.set("CROSS", 0);
    for (0..3) |route| {
        var s = try init(a, 48000);
        defer s.deinit(a);
        p.set("ROUTE", @floatFromInt(route));
        p.apply(&s, true);
        var first: f32 = 0;
        var next: f32 = 0;
        for (0..1510) |n| {
            const y = s.tick(both(if (n == 480) 0.7 else 0), both(1), 0);
            if (n == 960) first = d.loudest(y);
            if (n >= 1440) next = @max(next, d.loudest(y));
        }
        try std.testing.expect(if (route == 1) first > 0.69 else first < 0.02);
        try std.testing.expect(next < 0.02);
        // The output route continues to feed the loop at full level.
        if (route == 0) try std.testing.expect(d.loudest(s.line.tap(69)) > 0.01);
    }
}

test "Tide Relay 80 HOLD recirculates the captured words unchanged" {
    const a = std.testing.allocator;
    var p = TestPanel.impulse();
    for (0..3) |mode| {
        var s = try init(a, 48000);
        defer s.deinit(a);
        p.set("MODE", @floatFromInt(mode));
        p.set("HOLD", 0);
        p.apply(&s, false);
        for (0..960) |i| {
            const x = 0.42 * @sin(@as(f32, @floatFromInt(i)) * 0.18);
            _ = s.tick(.{ x, -x }, both(0), 0);
        }
        p.set("HOLD", 1);
        p.apply(&s, false);
        try std.testing.expect(s.period <= 480);
        var saved: [480]Pair = undefined;
        for (0..s.period) |i| saved[i] = s.line.tap(s.period - 1 - i);
        const start = s.line.head;
        for (0..3600) |_| _ = s.tick(both(0.7), both(0), 0);
        try std.testing.expect(s.line.head > start + s.period * 5);
        for (start..s.line.head) |i| try std.testing.expectEqual(saved[(i - start) % s.period], s.line.data[i]);
    }
}

test "Tide Relay 80 Clock counts real sample events, trades bandwidth for time and retains quiet input" {
    const a = std.testing.allocator;
    var p = TestPanel.impulse();
    p.set("MODE", 2);
    var s = try init(a, 48000);
    defer s.deinit(a);
    p.set("TIME MS", 1500);
    p.apply(&s, false);
    const short = s.clock_base;
    const cutoff = s.cut.a2;
    p.set("TIME MS", 4500);
    p.apply(&s, false);
    try std.testing.expectApproxEqAbs(short / 3, s.clock_base, 1e-5);
    try std.testing.expect(s.cut.a2 < cutoff);
    try std.testing.expect(@abs(compand(both(0.00013))[0] - 0.00013) < 0.00005);
    var check = try init(a, 48000);
    defer check.deinit(a);
    p.apply(&check, false);
    var peak: f32 = 0;
    for (0..216100) |i| {
        const y = check.tick(both(if (i < 64) 0.25 else 0), both(0), 0);
        if (i < 215980) try std.testing.expectEqual(both(0), y);
        peak = @max(peak, d.loudest(y));
    }
    try std.testing.expect(peak > 0.1);
    try std.testing.expect(@abs(@as(f32, @floatFromInt(check.line.head)) - 216100 * check.clock_base) < 1);
}

test "Tide Relay 80 key pan, real-time CV, waveform and clock updates stay deterministic across block sizes" {
    const a = std.testing.allocator;
    var left = try init(a, 44100);
    defer left.deinit(a);
    var right = try init(a, 44100);
    defer right.deinit(a);
    var p = TestPanel.impulse();
    p.set("ROUTE", 3);
    p.set("RATE HZ", 800);
    p.set("DUCK", 100);
    p.set("THRESH DB", -40);
    p.set("CENTS", 60);
    p.set("FEEDBACK", 97);
    for (0..3) |machine| {
        p.set("MODE", @floatFromInt(machine));
        var energy: f32 = 0;
        for (0..4) |waveform| {
            p.set("WAVE", @floatFromInt(waveform));
            p.set("DRIVE", if (waveform % 2 == 0) 10 else 100);
            p.apply(&left, true);
            for (0..3700) |n| {
                if (n % 31 == 0) p.apply(&right, true);
                const x = both(0.5 * @sin(@as(f32, @floatFromInt(n)) * 0.11));
                const y = left.tick(x, both(0.6), -0.5);
                const z = right.tick(x, both(0.6), -0.5);
                try std.testing.expectEqual(y, z);
                try std.testing.expect(d.loudest(y) < 5);
                energy += @abs(y[0] - y[1]);
            }
        }
        try std.testing.expect(energy > 1);
        try std.testing.expectApproxEqAbs(@as(f32, std.math.sqrt1_2), left.cv, 0.001);
    }
}

test "Tide Relay 80 asymmetric amplifier keeps its integral continuous across drive changes" {
    var amp: Preamp = .{};
    _ = amp.process(both(0.7), 0.1);
    amp.rebias(3);
    const y = amp.process(both(0.701), 3);
    try std.testing.expect(y[0] > 0.38 and y[0] < 0.41);
    _ = amp.process(both(-0.7), 3);
    const z = amp.process(both(-0.701), 3);
    try std.testing.expect(-z[0] > y[0]);
}
