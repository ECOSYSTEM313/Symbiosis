//! Two struck or continuously excited bodies. Each pole pair rotates its own
//! displacement and velocity, so tuning a ringing voice preserves its state.
const std = @import("std");
const Module = @import("../../rack/module.zig");
const v = @import("../../rack/vintage.zig");
const clamp = std.math.clamp;
const pi = std.math.pi;
const tau = std.math.tau;

const Body = enum { beam, marimba, string, skin, plate, tube, bell, tine };
pub const models = [_][]const u8{ "Beam", "Marimba", "String", "Skin", "Plate", "Tube", "Bell", "Tine" };
pub const params = [_]Module.Param{
    v.knob("STRIKE", 92),
    v.knob("HARDNESS", 63),
    v.knob("GRAIN", 18),
    v.curved("COLOR", 100, 18000, 4800),
    v.knob("BRUSH", 0),
    v.curved("CENTER", 60, 16000, 1600),
    v.knob("FOCUS", 33),
    v.curved("RISE", 1, 4000, 35),
    v.curved("FALL", 2, 5000, 120),
    v.curved("A LIFE", 40, 15000, 1700),
    v.range("A MAT", -100, 100, -33),
    v.range("A HIT", 2, 98, 38),
};
pub const mod_param = v.knob("HIT LFO", 0);
pub const extra = [_]Module.Param{
    v.range("A WARP", -100, 100, 0),
    v.choice("BODY B", &models, 5),
    v.range("B TUNE", -24, 24, 0),
    v.curved("B LIFE", 40, 15000, 850),
    v.range("B MAT", -100, 100, 15),
    v.range("B HIT", 2, 98, 31),
    v.range("B WARP", -100, 100, 0),
    v.choice("ROUTE", &.{ "Parallel", "Series" }, 0),
    v.knob("MIX", 28),
    v.knob("OPEN", 80),
    v.knob("BRIGHT", 68),
};

// Mode shapes are sampled at compile time. See Woodhouse's Euphonics,
// §§3.2–3.3, 3.6.1 and 4.2 for the ideal beam, plate, drum and pipe models.
// The undercut bar and bell are tunings, not measurements of a single object.
const count = 16;
const bar = [count]f64{ 1, 4, 10, 16.5, 24.2, 33.1, 42.8, 53.5, 65.1, 77.6, 91, 105.3, 120.5, 136.6, 153.6, 171.5 };
// Hum, prime, minor third, fifth, nominal, then a cluster of rim modes.
const bell = [count]f64{ 1, 2, 2.4, 3, 4, 5.22, 5.99, 6.74, 8.02, 8.96, 10.12, 11.42, 12.45, 13.77, 15.23, 16.62 };
// First positive zeros of J_order, one polarization per modal family.
const zeros = [count]f64{ 2.4048256, 3.831706, 5.1356223, 5.5200781, 6.3801619, 7.0155867, 7.5883424, 8.4172441, 8.6537279, 8.7714838, 9.7610231, 9.9361095, 10.1734681, 11.0647095, 11.08637, 11.6198412 };
const order = [count]usize{ 0, 1, 2, 0, 3, 1, 4, 2, 0, 5, 3, 6, 1, 4, 7, 2 };
// Simply supported plate, aspect ratio squared = 1.428.
const nx = [count]f64{ 1, 2, 1, 2, 3, 1, 3, 2, 4, 4, 3, 1, 5, 2, 4, 5 };
const ny = [count]f64{ 1, 1, 2, 2, 1, 3, 2, 3, 1, 2, 3, 4, 1, 4, 3, 2 };
fn square(x: f64) f64 {
    return x * x;
}
fn root(tine: bool, i: usize) f64 {
    // cos(k) cosh(k) = +1 free-free, -1 cantilever.
    const n: f64 = @floatFromInt(i);
    return if (tine) switch (i) {
        0 => 1.87510407,
        1 => 4.69409113,
        2 => 7.85475744,
        3 => 10.9955407,
        else => (n + 0.5) * pi,
    } else switch (i) {
        0 => 4.73004074,
        1 => 7.85320462,
        2 => 10.99560784,
        3 => 14.13716549,
        else => (n + 1.5) * pi,
    };
}
fn ratio(body: Body, i: usize) f64 {
    return switch (body) {
        .beam, .tine => square(root(body == .tine, i) / root(body == .tine, 0)),
        .marimba => bar[i],
        .string, .tube => @floatFromInt(i + 1),
        .plate => (square(nx[i]) + 1.428 * square(ny[i])) / 2.428,
        .skin => zeros[i] / zeros[0],
        .bell => bell[i],
    };
}
fn shape(body: Body, i: usize, x: f64) f64 {
    const n: f64 = @floatFromInt(i + 1);
    switch (body) {
        .string, .tube => return @sin(n * pi * x),
        .bell => return @sin((n + 1) * pi * x),
        .plate => return @sin(nx[i] * pi * x) * @sin(ny[i] * pi * 0.359),
        .skin => {
            const z = zeros[i] * @abs(x - 0.5);
            var a: f64 = 1;
            for (1..order[i] + 1) |k| a *= z / @as(f64, @floatFromInt(k));
            var sum = a;
            for (1..32) |k| {
                a *= -z * z / @as(f64, @floatFromInt(k * (k + order[i])));
                sum += a;
            }
            return sum;
        },
        .beam, .marimba, .tine => {
            // Factor exp(k) out of the hyperbolic terms to avoid cancellation
            // near the free tip, even at the sixteenth bending mode.
            const k = root(body == .tine, i);
            const sign: f64 = if (body == .tine) -1 else 1;
            const e = @exp(-k);
            const r = (sign * (@cos(k) - @sin(k)) - e) / (1 - e * e - sign * 2 * @sin(k) * e);
            const a = k * x;
            return (1 - r * e) * @exp(-a) + r * @exp(a - k) + sign * (@cos(a) - (1 - 2 * r * e) * @sin(a));
        },
    }
}

const Mode = struct { multiple: f64, coupling: [65]f32 };
const modes = blk: {
    @setEvalBranchQuota(500000);
    var data: [models.len][count]Mode = undefined;
    for (std.enums.values(Body), &data) |body, *row| {
        for (row, 0..) |*mode, i| {
            mode.multiple = ratio(body, i);
            var peak: f32 = if (body == .plate) 1 else 0;
            for (&mode.coupling, 0..) |*value, j| {
                value.* = @floatCast(shape(body, i, @as(f64, @floatFromInt(j)) / 64));
                peak = @max(peak, @abs(value.*));
            }
            for (&mode.coupling) |*value| value.* /= peak;
        }
    }
    break :blk data;
};

const Vec = @Vector(4, f64);
const Group = struct {
    x: Vec = @splat(0),
    y: Vec = @splat(0),
    c: Vec = @splat(0),
    s: Vec = @splat(0),
    drive: Vec = @splat(0),
    pickup: Vec = @splat(0),
};
const Bank = struct {
    groups: [4]Group = @splat(.{}),
    brush_gain: f32 = 0,

    // Life is T60 in ms. Keep the first pole fixed when stretching and
    // change only upper-mode losses with the material knob.
    fn configure(b: *Bank, sr: f64, hz: f64, body: Body, life: f64, material: f64, hit: f64, warp: f64, open: f64, bright: f64) void {
        const position = clamp(hit, 2, 98) * 0.64;
        const at: usize = @intFromFloat(position);
        const frac = position - @floor(position);
        const loss = 6907.755278982137 / (sr * @max(life, 40));
        const damping = 0.014 + 0.53 * square(0.5 - 0.005 * material);
        const tilt = 0.17 + 7.8 * square(1 - 0.01 * bright);
        b.brush_gain = @floatCast(2 * @sqrt(loss));
        var energy: f64 = 0;
        for (&b.groups, 0..) |*group, k| {
            var c: [4]f64 = @splat(0);
            var s: [4]f64 = @splat(0);
            var drive: [4]f64 = @splat(0);
            var pickup: [4]f64 = @splat(0);
            for (0..4) |i| {
                const idx = k * 4 + i;
                const m = &modes[@backingInt(body)][idx];
                const base = m.multiple;
                const multiple = if (warp >= 0)
                    base * @sqrt(1 + warp * 0.00015 * (base * base - 1))
                else
                    base / (1 - warp * 0.0035 * (@sqrt(base) - 1));
                const cycles = multiple * hz / sr;
                if (cycles >= 0.48) continue;
                const radius = @exp(-loss * (1 + damping * (multiple - 1)));
                c[i] = radius * @cos(tau * cycles);
                s[i] = radius * @sin(tau * cycles);
                const l: f64 = m.coupling[at];
                // Interpolate the signed shape before taking magnitude so a
                // nodal zero between lookup entries is preserved.
                const contact = @abs(l + frac * (m.coupling[at + 1] - l));
                const vent = if (body == .tube and idx % 2 == 1) open * 0.01 else 1;
                const weight = contact * vent / @sqrt(1 + tilt * (multiple - 1));
                drive[i] = weight;
                pickup[i] = clamp((0.48 - cycles) / 0.065, 0, 1);
                energy += weight * weight;
            }
            group.c = c;
            group.s = s;
            group.drive = drive;
            group.pickup = pickup;
        }
        // A node remains quiet. Do not divide by a vanishing mode weight.
        const trim: Vec = @splat(1 / @sqrt(@max(0.23, energy)));
        for (&b.groups) |*group| group.drive *= trim;
    }
    // Coincident modes cascade as n*r^n. Scale the force at each B inlet
    // by the pole losses near coincidence, with some make-up for detuned
    // pairs. Comparing actual poles also catches an octave or partial match
    // when the two fundamentals are far apart.
    fn bridge(b: *Bank, a: *const Bank, sr: f64, life_a: f64, life_b: f64) void {
        const loss = 6907.755 / sr * (1 / @max(life_a, 40) + 1 / @max(life_b, 40));
        for (&b.groups) |*to| {
            var nearest: Vec = @splat(square(tau * 300 / sr));
            for (&a.groups) |*from| {
                inline for (0..4) |i| {
                    if (from.drive[i] > 0.0001) {
                        const dc = to.c - @as(Vec, @splat(from.c[i]));
                        const ds = to.s - @as(Vec, @splat(from.s[i]));
                        nearest = @min(nearest, dc * dc + ds * ds);
                    }
                }
            }
            to.drive *= @sqrt(@as(Vec, @splat(square(2.7 * loss))) + @as(Vec, @splat(0.17)) * nearest);
        }
    }

    inline fn step(b: *Bank, force: f32) f32 {
        const input: Vec = @splat(force);
        var sum: Vec = @splat(0);
        for (&b.groups) |*g| {
            const x = g.c * g.x - g.s * g.y + input * g.drive;
            g.y = g.s * g.x + g.c * g.y;
            g.x = x;
            sum += g.y * g.pickup;
        }
        return @floatCast(@reduce(.Add, sum));
    }
};

const Contact = struct {
    left: u32 = 0,
    step: f32 = 0,
    phase: f32 = 0,
    low: f32 = 0,
    color: f32 = 0,
    level: f32 = 0,

    fn hit(p: []const f32, sr: f32, hz: f32, velocity: f32) Contact {
        const hard = clamp(0.01 * p[13] + (velocity - 0.6) * 0.23, 0, 1);
        // Shorten felt contact in the treble. Even a soft strike must
        // release before a full cycle or the fundamental nearly cancels.
        const soft = 1 - hard;
        const seconds = @min(0.014 * @exp2(-5 * hard), (0.13 + 0.72 * soft * soft) / @max(hz, 1));
        const samples = @max(3, @round(seconds * sr));
        return .{
            .left = @intFromFloat(samples),
            .step = 1 / samples,
            .phase = 0.5 / samples,
            .level = p[12] * 0.01 * (0.64 + 0.36 * velocity),
            .color = 1 - @exp(-tau * @min(p[15] / sr, 0.45)),
        };
    }
    fn next(c: *Contact, noise: f32, grain: f32) f32 {
        // Unit-area Hann force. Varying hardness changes the spectrum
        // without delivering 30 times as much impulse for a soft stroke.
        const force = (1 - @cos(tau * c.phase)) * c.step;
        c.phase += c.step;
        c.left -= 1;
        c.low += c.color * (noise - c.low);
        return c.level * force * (1 + grain * 0.018 * c.low);
    }
};

const Brush = struct {
    a: f32 = 0,
    b: f32 = 0,
    c: f32 = 0,
    level: f32 = 0,
    rise: f32 = 0,
    fall: f32 = 0,
    envelope: f32 = 0,
    band: f32 = 0,
    low: f32 = 0,

    fn setup(b: *Brush, p: []const f32, sr: f32) void {
        // Trapezoidal two-integrator bandpass. Keep the feedback positive
        // and compensate for the extra power at high resonance.
        const g = @tan(pi * clamp(p[17] / sr, 0.0001, 0.44));
        const k = 1.96 - 0.0182 * p[18];
        b.a = 1 / (1 + g * (g + k));
        b.b = b.a * g;
        b.c = b.b * g;
        b.level = @sqrt(k) * 0.01 * p[16];
        b.rise = 1 - @exp(-3000 / (sr * @max(1, p[19])));
        b.fall = 1 - @exp(-3000 / (sr * @max(2, p[20])));
    }
    fn next(b: *Brush, noise: f32, gate: bool, pressure: f32) f32 {
        b.envelope += if (gate) (1 - b.envelope) * b.rise else -b.envelope * b.fall;
        const delta = noise - b.low;
        const band = b.a * b.band + b.b * delta;
        const low = b.low + b.b * b.band + b.c * delta;
        b.band = 2 * band - b.band;
        b.low = 2 * low - b.low;
        return b.level * b.envelope * band * (0.85 + 0.65 * pressure);
    }
};

const Settings = struct {
    sr: f32,
    hz: f32,
    a: Body,
    motion: f32,
    brush: [5]f32,
    body: [3]f32,
    other: [8]f32,
    open: f32,
    bright: f32,
};

pub const Voice = struct {
    seed: u32 = 1,
    contact: Contact = .{},
    brush: Brush = .{},
    a: Bank = .{},
    b: Bank = .{},
    series: bool = false,
    frame: u5 = 0,
    previous: ?Settings = null,

    fn noise(self: *Voice) f32 {
        self.seed = self.seed *% 1664525 +% 1013904223;
        return @as(f32, @floatFromInt(self.seed >> 8)) * (1.0 / 8388608.0) - 1;
    }

    fn configure(self: *Voice, p: []const f32, sr: f32, hz: f32, lf: f32, model: i32) void {
        const s = Settings{
            .sr = sr,
            .hz = hz,
            .a = @fromBackingInt(@intCast(clamp(model, 0, @as(i32, models.len - 1)))),
            .motion = lf * p[35] * 0.38,
            .brush = p[16..21].*,
            .body = p[21..24].*,
            .other = p[49..57].*,
            .open = p[58],
            .bright = p[59],
        };
        if (self.previous) |prev| if (std.meta.eql(prev, s)) return;
        self.previous = s;
        self.brush.setup(p, sr);
        const second: Body = @fromBackingInt(@intFromFloat(clamp(@round(p[50]), 0, @as(f32, models.len - 1))));
        const tune = hz * @exp2(p[51] / 12);
        self.a.configure(sr, hz, s.a, p[21], p[22], p[23] + s.motion, p[49], p[58], p[59]);
        self.b.configure(sr, tune, second, p[52], p[53], p[54] - s.motion, p[55], p[58], p[59]);
        self.series = p[56] >= 0.5;
        if (self.series) self.b.bridge(&self.a, sr, p[21], p[52]);
    }

    pub fn tick(self: *Voice, p: []const f32, sr: f32, hz: f32, lf: f32, start: bool, gate: bool, velocity: f32, pressure: f32, model: i32) f32 {
        if (start) {
            // A stolen card may contain a frozen tail from a different key.
            self.* = .{ .seed = self.seed, .contact = Contact.hit(p, sr, hz, velocity) };
        }
        // A voice-local control clock keeps pitch bends independent of
        // block boundaries. Static patches pay no trigonometry after impact.
        if (self.frame == 0) self.configure(p, sr, hz, lf, model);
        self.frame +%= 1;
        const impact = if (self.contact.left != 0) self.contact.next(self.noise(), p[14]) else 0;
        const bow = if (self.brush.level > 0) self.brush.next(self.noise(), gate, pressure) else 0;
        const a = self.a.step(impact + bow * self.a.brush_gain);
        const b = self.b.step(if (self.series) a else impact + bow * self.b.brush_gain);
        const y = a + p[57] * 0.01 * (b - a);
        return 1.3 * y / @sqrt(1 + 1.1 * y * y);
    }
};

fn controls() [60]f32 {
    var p: [60]f32 = @splat(0);
    for (params, p[12..24]) |spec, *dest| dest.* = @floatFromInt(spec.initial);
    for (extra, p[49..60]) |spec, *dest| dest.* = @floatFromInt(spec.initial);
    return p;
}

test "Mallet modes honor T60, node positions, tube vent and the sample rate" {
    var b: Bank = .{};
    for ([_]u32{ 24000, 44100, 96000 }) |sr| {
        const rate: f64 = @floatFromInt(sr);
        b = .{};
        b.configure(rate, 220, .tube, 100, -70, 37, 0, 0, 60);
        const g = &b.groups[0];
        try std.testing.expect(g.drive[0] > 0 and g.drive[1] == 0 and g.drive[2] > 0);
        _ = b.step(1);
        for (0..sr / 10) |_| _ = b.step(0);
        const amplitude = @sqrt(g.x * g.x + g.y * g.y);
        try std.testing.expectApproxEqAbs(@as(f64, 0.001), amplitude[0] / g.drive[0], 1e-10);
        try std.testing.expect(amplitude[2] < g.drive[2] * 0.0001);
        b.configure(rate, 220, .tube, 100, 80, 37, 40, 100, 80);
        try std.testing.expect(g.drive[1] > 0);
        const angle = std.math.atan2(g.s[0], g.c[0]);
        try std.testing.expectApproxEqAbs(@as(f64, 220), angle * rate / tau, 1e-7);
        b.configure(rate, rate * 0.25, .string, 100, 80, 37, 0, 100, 80);
        try std.testing.expect(g.drive[0] > 0 and g.drive[1] == 0 and g.pickup[1] == 0);
    }
    b.configure(48000, 220, .skin, 1000, 0, 50, 0, 100, 50);
    try std.testing.expect(b.groups[0].drive[1] == 0 and b.groups[0].drive[3] > 0);
    b.configure(48000, 220, .beam, 1000, 0, 22.4, 0, 100, 50);
    try std.testing.expect(b.groups[0].drive[0] < 0.05);
}

test "Mallet hardness shortens contact without changing impulse" {
    var p = controls();
    p[13] = 0;
    var soft = Contact.hit(&p, 48000, 55, 0.9);
    p[13] = 100;
    var hard = Contact.hit(&p, 48000, 55, 0.9);
    try std.testing.expect(soft.left > 10 * hard.left);
    var a: f32 = 0;
    var b: f32 = 0;
    while (soft.left > 0) a += soft.next(0, 0);
    while (hard.left > 0) b += hard.next(0, 0);
    try std.testing.expectApproxEqAbs(@as(f32, 0.92 * (0.64 + 0.36 * 0.9)), a, 0.0001);
    try std.testing.expectApproxEqAbs(a, b, 0.0001);
}

test "Mallet series drives B only through A and remains bounded on harmonically related bodies" {
    var p = controls();
    p[57] = 100;
    p[50] = 2;
    p[51] = 12;
    p[21] = 15000;
    p[52] = 15000;
    p[13] = 100;
    var parallel: Voice = .{};
    var series: Voice = .{};
    var a: f32 = 0;
    var b: f32 = 0;
    for (0..12000) |i| {
        p[56] = 0;
        const direct = parallel.tick(&p, 24000, 220, 0, i == 0, true, 1, 0, 2);
        p[56] = 1;
        const coupled = series.tick(&p, 24000, 220, 0, i == 0, true, 1, 0, 2);
        if (i == 1) try std.testing.expect(direct != 0 and coupled == 0);
        a += direct * direct;
        b += coupled * coupled;
    }
    try std.testing.expect(a > 50 and b > 1 and b < a);
    // If A is above Nyquist, only parallel excitation can sound B.
    p[51] = -24;
    var alone: f32 = 0;
    for (0..512) |i| {
        p[56] = 1;
        try std.testing.expectEqual(@as(f32, 0), series.tick(&p, 24000, 12000, 0, i == 0, true, 1, 0, 2));
        p[56] = 0;
        alone += @abs(parallel.tick(&p, 24000, 12000, 0, i == 0, true, 1, 0, 2));
    }
    try std.testing.expect(alone > 1);
}

test "Mallet all eight struck bodies and pressure brush release at low and high rates" {
    for (0..models.len) |index| {
        var voice: Voice = .{};
        var p = controls();
        p[57] = 0;
        const model: i32 = @intCast(index);
        var strike: f32 = 0;
        for (0..2048) |i| {
            const y = voice.tick(&p, 96000, 330, 0, i == 0, true, 0.8, 0, model);
            strike += y * y;
        }
        try std.testing.expect(strike > 1 and strike < 1500);
        p[12] = 0;
        p[16] = 90;
        p[17] = 16000;
        p[18] = 100;
        p[19] = 2;
        p[20] = 5;
        p[21] = 80;
        p[35] = 25;
        var brush: f32 = 0;
        var tail: f32 = 0;
        for (0..6144) |i| {
            const y = voice.tick(&p, 24000, if (i < 640) 440 else 660, 0.15, i == 0, i < 1536, 1, 0.7, model);
            if (i < 1536) brush += y * y;
            if (i >= 5632) tail += y * y;
        }
        try std.testing.expect(brush > 0.001 and brush < 2048 and tail < 1e-7);
    }
}
