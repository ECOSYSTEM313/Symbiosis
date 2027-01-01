//! Fons4. Each voice has an independent matrix and spring tank.
const std = @import("std");
const Module = @import("../../module.zig");
const sig = @import("../../signal.zig");
const v = @import("../../vintage.zig");
const Vco = @import("analog").Vco;
const cv = v.cv;
const audio = v.audio;
const clamp = std.math.clamp;
const Self = @This();

pub const about = Module.Descriptor{
    .name = "Fons4",
    .what = "Pin matrix synth",
    .words = "ems vcs3 vcs 3 vc3 synthi pinboard joystick",
    .in = &.{ cv("Pitch"), cv("Gate"), cv("Velo"), audio("In 1"), audio("In 2"), cv("Strike"), cv("Press") },
    .out = &.{ audio("Out"), audio("Ch 1"), audio("Ch 2"), audio("Filter"), audio("Ring"), cv("Trap") },
    .params = &.{
        v.range("1 TUNE", -108, 60, 0),
        v.knob("1 SHAPE", 48),
        v.knob("1 SINE", 65),
        v.knob("1 SAW", 39),
        v.range("2 TUNE", -108, 60, 0),
        v.knob("2 SHAPE", 50),
        v.knob("2 PULSE", 24),
        v.knob("2 TRI", 48),
        v.range("3 TUNE", -108, 60, -72),
        v.knob("3 SHAPE", 40),
        v.knob("3 PULSE", 40),
        v.knob("3 TRI", 60),
        v.knob("RING", 64),
        v.curved("FREQ", 15, 19000, 740),
        v.knob("RESPONSE", 51),
        v.knob("FILTER", 76),
        v.curved("ATTACK", 3, 15000, 22),
        v.curved("ON", 3, 15000, 290),
        v.curved("DECAY", 3, 15000, 412),
        v.curved("OFF", 3, 15000, 450),
        v.knob("MIX", 87),
        v.knob("REVERB", 22),
        v.knob("TRAPEZOID", 83),
        v.knob("SIGNAL", 85),
        v.range("COLOUR", -100, 100, 0),
        v.knob("NOISE", 23),
        v.knob("INPUT1", 100),
        v.knob("INPUT2", 62),
        v.range("TONE1", -100, 100, 0),
        v.range("TONE2", -100, 100, 0),
        v.knob("LEVEL1", 65),
        v.range("PAN1", -100, 100, -72),
        v.range("PAN2", -100, 100, 72),
        v.knob("LEVEL2", 65),
        v.range("X", -100, 100, 0),
        v.range("Y", -100, 100, 0),
        v.knob("X RANGE", 61),
        v.knob("Y RANGE", 52),
        v.range("FINE1", -100, 100, 0),
        v.range("FINE2", -100, 100, 6),
        v.range("FINE3", -100, 100, 0),
        v.knob("DRIFT", 26),
        v.knob("BLEED", 0),
        v.knob("DRIVE", 18),
        v.choice("CYCLE", &.{ "Gate", "Once", "Loop" }, 0),
        v.choice("PIN", &.{ "White", "Green", "Red", "Erase" }, 0),
        v.choice("METER", &.{ "Signal", "Control" }, 0),
        v.choice("MANUAL", &.{ "Up", "Down" }, 0),
        packedPins("PINS 1A", 0),
        packedPins("PINS 1I", 0),
        packedPins("PINS 2A", 0),
        packedPins("PINS 2I", 0),
        packedPins("PINS 3A", 16384),
        packedPins("PINS 3I", 0),
        packedPins("PINS 4A", 16384),
        packedPins("PINS 4I", 0),
        packedPins("PINS 5A", 0),
        packedPins("PINS 5I", 0),
        packedPins("PINS 6A", 0),
        packedPins("PINS 6I", 0),
        packedPins("PINS 7A", 0),
        packedPins("PINS 7I", 0),
        packedPins("PINS 8A", 0),
        packedPins("PINS 8I", 5),
        packedPins("PINS 9A", 0),
        packedPins("PINS 9I", 0),
        packedPins("PINS 10A", 64),
        packedPins("PINS 10I", 0),
        packedPins("PINS 11A", 0),
        packedPins("PINS 11I", 1024),
        packedPins("PINS 12A", 4117),
        packedPins("PINS 12I", 0),
        packedPins("PINS 13A", 0),
        packedPins("PINS 13I", 0),
        packedPins("PINS 14A", 17),
        packedPins("PINS 14I", 0),
        packedPins("PINS 15A", 0),
        packedPins("PINS 15I", 2048),
        packedPins("PINS 16A", 0),
        packedPins("PINS 16I", 256),
    },
};
// Two exact 16-bit words per row. These are patch data, never interpolated CV.
fn packedPins(name: []const u8, initial: i32) Module.Param {
    var p = v.range(name, 0, 65535, initial);
    p.fixed = true;
    p.hidden = true;
    return p;
}
pub fn slot(row: usize, col: usize) usize {
    return 48 + row * 2 + col / 8;
}
pub fn color(m: *const Module, row: usize, col: usize) u2 {
    return @intCast((m.get(slot(row, col)) >> @intCast(2 * (col % 8))) & 3);
}
pub fn toggle(m: *const Module, row: usize, col: usize) i32 {
    const old = color(m, row, col);
    const new: u2 = @intCast(@mod(m.get(45) + 1, 4));
    const change = if (old == new) old else old ^ new;
    return m.get(slot(row, col)) ^ (@as(i32, change) << @intCast(2 * (col % 8)));
}
const Board = struct {
    const Tap = struct { row: u8, col: u8, gain: f32 };
    taps: [256]Tap = undefined,
    count: usize = 0,
    fn load(b: *Board, m: *const Module) void {
        for (0..32) |j| {
            var word: u16 = @intCast(m.get(48 + j));
            while (word != 0) {
                const k: u4 = @intCast(@ctz(word) & 14);
                const gain = ([_]f32{ 0, 1, 0.32, -1 })[(word >> k) & 3];
                b.taps[b.count] = .{ .row = @intCast(j / 2), .col = @intCast(j % 2 * 8 + k / 2), .gain = gain };
                b.count += 1;
                word &= ~(@as(u16, 3) << k);
            }
        }
    }
    // Read last sample's rows before writing any new source, including feedback.
    fn route(b: *const Board, rows: *const [16]f32, bleed: f32) [16]f32 {
        var bus: [16]f32 = @splat(0);
        for (b.taps[0..b.count]) |t| {
            const a = t.gain * rows[t.row];
            bus[t.col] += a;
            if (bleed > 0) {
                if (t.col > 0) bus[t.col - 1] += a * bleed;
                if (t.col < 15) bus[t.col + 1] += a * bleed;
            }
        }
        for (&bus) |*a| a.* = clamp(a.*, -6, 6);
        return bus;
    }
};
const Contour = struct {
    stage: enum { idle, rise, hold, fall, rest } = .idle,
    high: bool = false,
    strike: bool = false,
    one_shot: bool = false,
    velocity: f32 = 1,
    value: f32 = 0,
    time: f32 = 0,
    fn tick(c: *Contour, on: bool, strike: bool, velocity: f32, mode: i32, steps: [4]f32, cvDecay: f32) f32 {
        // A rising Strike completes a trapezoid even for a one-sample pulse.
        if ((strike and !c.strike) or (on and !c.high) or (mode == 2 and c.stage == .idle)) {
            c.stage = .rise;
            c.one_shot = strike and !on;
            c.velocity = if (strike or mode == 2) 1 else velocity;
        }
        if (mode == 0 and !c.one_shot and !on and c.stage != .idle) c.stage = .fall;
        c.strike = strike;
        c.high = on;
        switch (c.stage) {
            .idle => {},
            .rise => {
                c.value = @min(1, c.value + steps[0]);
                if (c.value == 1) {
                    c.time = 0;
                    c.stage = .hold;
                }
            },
            .hold => {
                if (mode != 0 or c.one_shot) {
                    c.time += steps[1];
                    if (c.time >= 1) c.stage = .fall;
                }
            },
            .fall => {
                c.value = @max(0, c.value - steps[2] * @exp2(-clamp(cvDecay, -4, 4)));
                if (c.value == 0) {
                    c.time = 0;
                    c.stage = if (mode == 2) .rest else .idle;
                }
            },
            .rest => {
                c.time += steps[3];
                if (mode != 2 or c.time >= 1) c.stage = .idle;
            },
        }
        return c.value;
    }
};
const Spring = struct {
    line: [8192]f32 = @splat(0),
    index: usize = 0,
    lp: f32 = 0,
    dispersion: [12]f32 = @splat(0),
    fn tick(a: *Spring, input: f32, len: usize, damp: f32) f32 {
        const tap = a.line[(a.index + 8192 - len) & 8191];
        const early = a.line[(a.index + 8192 - len * 3 / 5) & 8191];
        a.lp += damp * (tap - a.lp);
        var u = std.math.tanh(input + 0.73 * a.lp);
        for (&a.dispersion, 0..) |*z, j| {
            const g: f32 = if (j % 2 == 0) 0.81 else 0.53;
            const out = z.* - g * u;
            z.* = u + g * out;
            u = out;
        }
        a.line[a.index] = u;
        a.index = (a.index + 1) & 8191;
        return tap * 0.74 + early * 0.42;
    }
};
const Lane = struct {
    osc: [3]Vco = undefined,
    random: u32 = 1,
    rows: [16]f32 = @splat(0),
    filter: @import("synth").odd.Trapezoid = .{},
    previous: f32 = 0,
    contour: Contour = .{},
    tank: Spring = .{},
    dc: f32 = 0,
    low: f32 = 0,
    tone: [2]f32 = @splat(0),
    meter: f32 = 0,
    fn noise(l: *Lane) f32 {
        var r = l.random;
        r ^= r << 13;
        r ^= r >> 17;
        r ^= r << 5;
        l.random = r;
        return @as(f32, @floatFromInt(@as(i32, @bitCast(r)))) * (1.0 / 2147483648.0);
    }
};
lanes: [sig.voices]Lane,
needle: std.atomic.Value(u32),
lamp: std.atomic.Value(u32),
pub fn create(alloc: std.mem.Allocator, id: u32) !*Self {
    Vco.prepare();
    const x = try alloc.create(Self);
    x.needle = .init(0);
    x.lamp = .init(0);
    for (&x.lanes, 0..) |*l, n| {
        l.* = .{ .random = (id *% 0x85ebca6b +% @as(u32, @intCast(n)) *% 0x9e3779b9) | 1 };
        for (&l.osc, 0..) |*o, j| o.* = .init(l.random +% @as(u32, @intCast(j)));
    }
    return x;
}
pub fn process(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) _ = m.follow(ctx.frames);
    const s = m.smooth;
    const rate = m.rate;
    var board = Board{};
    board.load(m);
    const mode = m.nearest(44);
    const manual = m.nearest(47) != 0;
    const control = m.nearest(46) != 0;
    const setup = Vco.Setup{ .model = .ramp, .age = s[41] * 0.01, .fall = 2.2e-6, .bend = 0.075 };
    var steps: [4]f32 = undefined;
    for (&steps, 0..) |*step, j| step.* = 1000 / (rate * @exp2(s[16 + j]));
    const length: usize = @intFromFloat(clamp(rate * 0.0413, 1, 8191));
    const damp = 1 - @exp(-22000 / rate);
    const lp = 1 - @exp(-5200 / rate);
    const dc = 1 - @exp(-84 / rate);
    const ballistics = 1 - @exp(-32 / rate);
    for (x.lanes[0..in.voices], 0..) |*l, n| {
        const r = &l.rows;
        for (from..to) |i| {
            const b = board.route(r, s[42] * 0.00008);
            const gate = manual or in.cvAt(1, n, i) >= 0.5;
            const strike = in.cvAt(5, n, i) >= 0.5;
            const velocity = if (manual or in.count[2] == 0) 1 else clamp(in.cvAt(2, n, i), 0, 1);
            const env = l.contour.tick(gate, strike, velocity, mode, steps, b[11]);
            // Rack pitch is octaves. Convert at the keyboard input only.
            const oct: f32 = 0.32;
            r[7] = (in.cvAt(0, n, i) * oct + mono(in.get(3, n, i))) * s[26] * 0.01;
            r[8] = mono(in.get(4, n, i)) * s[27] * 0.01;
            inline for (0..3) |j| {
                const k = j * 4;
                const o = &l.osc[j];
                const tuning = s[k] / 12 + s[38 + j] / 1200 + b[8 + j] / oct;
                const cycles = @min(0.44, v.middle * @exp2(@as(f64, clamp(tuning, -15, 7)) + o.wander(&setup, rate)) / rate);
                const shape = s[k + 1] * 0.01;
                const w = o.tick(&setup, cycles, 0.04 + 0.92 * shape, null, rate);
                const tri = w[2];
                const sine = tri * (1.5 - 0.5 * tri * tri) + (shape - 0.5) * (tri * tri - 0.333);
                const a = (if (j == 0) sine else w[1]) * s[k + 2] * 0.01;
                const t = (if (j == 0) w[0] else tri) * s[k + 3] * 0.01;
                if (j == 2) {
                    r[4] = a;
                    r[5] = t;
                } else r[2 + j] = a + t;
            }
            const noise = l.noise();
            l.low += lp * (noise - l.low);
            r[6] = (noise + s[24] * 0.01 * (noise - l.low * 2)) * s[25] * 0.01;
            // Keyboard pressure adds up to two octaves to the matrix sweep.
            const press = clamp(in.cvAt(6, n, i), 0, 1);
            const hz = @min(rate * 0.4, @exp2(clamp(s[13] + b[13] * 3 + press * 2, 3, 15)));
            // The ladder integrates twice internally. Interpolate between pinboard samples.
            var filtered: f32 = 0;
            for ([2]f32{ (l.previous + b[7]) * 0.5, b[7] }) |u| filtered += l.filter.tick(u, hz, s[14] * 0.01, s[43] * 0.01, 0.08, rate * 2);
            l.previous = b[7];
            r[9] = filtered * 0.005 * s[15];
            r[10] = env * s[22] * 0.01;
            r[11] = b[3] * env * l.contour.velocity * s[23] * 0.01 * (1 + 0.18 * press);
            const product = (b[4] + 0.019 * b[5]) * (b[5] - 0.012 * b[4]) + 0.006 * b[4] - 0.004 * b[5];
            l.dc += dc * (product - l.dc);
            r[12] = std.math.tanh(product - l.dc) * s[12] * 0.01;
            const wet = l.tank.tick(b[6], length, damp);
            r[13] = (b[6] + (wet - b[6]) * clamp(s[20] * 0.01 + b[12], 0, 1)) * s[21] * 0.01;
            r[14] = s[34] * s[36] * 0.0001;
            r[15] = s[35] * s[37] * 0.0001;
            l.meter += ballistics * ((if (control) b[1] else @abs(b[1])) - l.meter);
            var stereo = sig.both(0);
            inline for (0..2) |j| {
                const a = b[2 * j];
                l.tone[j] += lp * (a - l.tone[j]);
                const tone = s[28 + j] * 0.01;
                const gain = clamp(s[30 + 3 * j] * 0.01 + b[14 + j], 0, 1.5);
                r[j] = std.math.tanh((a + tone * (a - l.tone[j])) * gain);
                const pan = s[31 + j] * 0.01;
                stereo += sig.Pair{ 1 - pan, 1 + pan } * sig.both(r[j] * 0.34);
                m.out[1 + j].audio.data[n][i] = sig.both(r[j]);
            }
            m.out[0].audio.data[n][i] = stereo;
            m.out[3].audio.data[n][i] = sig.both(r[9]);
            m.out[4].audio.data[n][i] = sig.both(r[12]);
            m.out[5].cv.data[n][i] = r[10];
        }
        if (n == 0) {
            x.needle.store(@bitCast(l.meter), .monotonic);
            x.lamp.store(@bitCast(l.contour.value), .monotonic);
        }
    }
}
fn mono(a: sig.Pair) f32 {
    const x = Module.finite(a);
    return clamp((x[0] + x[1]) * 0.5, -4, 4);
}
