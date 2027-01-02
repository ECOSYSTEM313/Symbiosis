//! Two optical discs turn on a common motor. Ring k has k slots on both wheels.
//! A strike lights the selected lamps for a finite number of revolutions.
const std = @import("std");
const math = @import("math.zig");
const x = @import("strike.zig");
const Control = @import("control.zig");
const Prism = @This();
const V = @Vector(4, f64);
const rings = [4]V{ .{ 1, 2, 3, 4 }, .{ 5, 6, 7, 8 }, .{ 9, 10, 11, 12 }, .{ 13, 14, 15, 16 } };

pub const Pattern = enum(i32) { primes, all, odd, even, octaves, custom };
pub const Shift = enum(i32) { straight, half };
pub const Parameters = struct {
    rings: Pattern = .primes,
    pitch: f64 = 65,
    cycle: f64 = 1,
    turns: i32 = 1,
    sync: Shift = .straight,
    open: f64 = 0.34,
    blur: f64 = 0.45,
    tilt: f64 = 0.6,
    wow: f64 = 0.12,
    drive: f64 = 0.35,
    a: i32 = 4,
    b: i32 = 5,
    c: i32 = 0,
    d: i32 = 0,
    level: f64 = 0.8,

    fn mask(p: *const Parameters) u16 {
        return switch (p.rings) {
            .primes => 0x54,
            .all => 0xffff,
            .odd => 0x5555,
            .even => 0xaaaa,
            .octaves => 0x808b,
            .custom => @intCast(p.a | (p.b << 4) | (p.c << 8) | (p.d << 12)),
        };
    }
};

/// Each custom selector names the lit rings, so there is no binary mask to learn.
fn quartet(comptime field: []const u8, comptime first: usize, comptime initial: i32) Control {
    const labels = comptime blk: {
        var opts: [16][]const u8 = undefined;
        opts[0] = "Off";
        for (1..16) |i| {
            var text: []const u8 = "";
            for (0..4) |k| if ((i >> k) & 1 == 1) {
                text = text ++ (if (text.len == 0) "" else "+") ++ std.fmt.comptimePrint("{d}", .{first + k});
            };
            opts[i] = text;
        }
        break :blk opts;
    };
    return .{ .field = field, .name = std.fmt.comptimePrint("RING {d}-{d}", .{ first, first + 3 }), .initial = initial, .labels = &labels, .max = 15 };
}
pub const controls = blk: {
    @setEvalBranchQuota(50000);
    break :blk [_]Control{
        x.choice("rings", "RINGS", &.{ "3+5+7", "All", "Odds", "Evens", "Octaves", "Custom" }),
        x.pitch(24, 440, 65),
        .{ .field = "cycle", .name = "CYCLE HZ", .min = 25, .max = 3000, .initial = 100, .digits = 2, .log = true },
        .{ .field = "turns", .name = "TURNS", .min = 1, .max = 4, .initial = 1, .per = 1 },
        x.choice("sync", "SYNC", &.{ "Straight", "Half step" }),
        .{ .field = "open", .name = "OPEN", .min = 10, .max = 95, .initial = 34 },
        x.percent("blur", "BLUR", 45),
        x.percent("tilt", "TILT", 60),
        x.percent("wow", "WOW", 12),
        x.percent("drive", "DRIVE", 35),
        quartet("a", 1, 4),
        quartet("b", 5, 5),
        quartet("c", 9, 0),
        quartet("d", 13, 0),
        x.level,
    };
};

parameters: Parameters = .{},
rate: f64 = 48000,
tuned: f64 = 1,
velocity: f64 = 0,
tone: f64 = 0,
rhythm: f64 = 0,
wow: f64 = 0,
running: bool = false,
turns: f64 = 1,
cooldown: usize = 0,
heat: f64 = 0,
cool: f64 = 0,
target: [4]V = @splat(@splat(0)),
light: [4]V = @splat(@splat(0)),
photocell: x.Pole = .{},
bias: x.Pole = .{},
iron: x.Pole = .{},
cell_a: f64 = 0,
bias_a: f64 = 0,
iron_a: f64 = 0,
tail: x.Tail = .{},

pub fn prepare(s: *Prism, rate: f64) void {
    s.rate = x.safeRate(rate);
    s.reset();
}
pub fn reset(s: *Prism) void {
    s.* = .{ .rate = s.rate, .parameters = s.parameters, .tuned = s.tuned };
    s.tail.prepare(s.rate);
    s.heat = 1 - math.exp(-1 / (0.014 * s.rate));
    s.cool = 1 - math.exp(-1 / (0.035 * s.rate));
    s.cell_a = x.Pole.amount(10800, s.rate);
    s.bias_a = x.Pole.amount(75, s.rate);
    s.iron_a = x.Pole.amount(6200, s.rate);
    s.lamps();
}
pub fn setParameters(s: *Prism, p: Parameters) void {
    if (std.meta.eql(p, s.parameters)) return;
    s.parameters = p;
    s.lamps();
}
fn lamps(s: *Prism) void {
    const mask = s.parameters.mask();
    var power: f64 = 0;
    inline for (0..16) |i| {
        const gain = if (mask & (@as(u16, 1) << @intCast(i)) == 0) 0 else math.pow(math.fl(i + 1), -s.parameters.tilt);
        s.target[i / 4][i % 4] = gain;
        power += gain * gain;
    }
    const gain = splat(1 / @sqrt(@max(power, 1e-6)));
    for (&s.target) |*t| t.* *= gain;
}
pub fn tune(s: *Prism, octaves: f64) void {
    s.tuned = @exp2(std.math.clamp(octaves, -6, 6));
}
pub fn trigger(s: *Prism, velocity: f64) void {
    if (!(velocity > 0)) return;
    s.tail.hit();
    s.velocity = @min(velocity, 1);
    s.rhythm = 0;
    s.tone = 0;
    s.light = @splat(@splat(0));
    s.photocell = .{};
    s.bias = .{};
    s.iron = .{};
    s.running = true;
    s.turns = math.fl(s.parameters.turns);
    s.cooldown = @intFromFloat(0.44 * s.rate);
}
pub fn isActive(s: *const Prism) bool {
    return s.running or s.cooldown > 0;
}

inline fn splat(a: f64) V {
    return @splat(a);
}
fn fractional(t: V) V {
    return t - @floor(t);
}
fn smooth(v: V) V {
    const u = @max(splat(0), @min(v, splat(1)));
    return u * u * (splat(3) - splat(2) * u);
}
/// The opening starts at a beat. A finite beam rounds both edges of each slot.
fn window(phase: V, width: f64, blur: f64) V {
    const edge = width * (0.08 + 0.42 * blur);
    return smooth(@min(phase, splat(width) - phase) / splat(edge));
}
/// A rounded aperture on the fast disc, approximated by the first three
/// odd Fourier terms. Fade each out separately as it approaches Nyquist.
fn wheel(phase: V, step: V, blur: f64) V {
    const c = math.halfCos(@abs(phase - @round(phase)) * splat(std.math.tau));
    const z = c * c;
    const edge = splat(1 - blur);
    const f = step * splat(12.5);
    return c * (smooth(splat(6) - f) -
        edge * (splat(4.0 / 3.0) * z - splat(1)) * smooth(splat(6) - splat(3) * f) +
        edge * edge * (splat(3.2) * z * z - splat(4) * z + splat(1)) * smooth(splat(6) - splat(5) * f));
}
pub fn next(s: *Prism) f64 {
    if (!s.isActive()) return 0;
    const p = &s.parameters;
    const motor = (1 + 0.012 * p.wow * x.sine(x.turn(&s.wow, 0.85 / s.rate))) / s.rate;
    const speed = p.pitch * s.tuned * motor;
    const sync: f64 = if (p.sync == .half) 0.5 else 0;
    var flux: V = @splat(0);
    for (rings, &s.light, s.target) |k, *lux, on| {
        const target = if (s.running) on else splat(0);
        if (!@reduce(.Or, @max(lux.*, target) > splat(1e-8))) continue;
        lux.* += @select(f64, target > lux.*, splat(s.heat), splat(s.cool)) * (target - lux.*);
        // Include the end of an already open syncopated slot, but never
        // begin a new one as the filaments cool after the final turn.
        const at = k * splat(s.rhythm) - splat(sync);
        const aperture = window(fractional(at), p.open, p.blur);
        const gate = @select(f64, at >= splat(0), @select(f64, at < k * splat(s.turns), aperture, splat(0)), splat(0));
        flux += lux.* * gate * wheel(k * splat(s.tone), k * splat(speed), p.blur);
    }
    _ = x.turn(&s.tone, speed);
    s.rhythm += p.cycle * motor;
    if (s.running) {
        if (s.rhythm >= s.turns) s.running = false;
    } else s.cooldown -= 1;

    const photo = s.photocell.low(@reduce(.Add, flux), s.cell_a);
    const valve = x.saturate(photo * (1.2 + 4 * p.drive) + 0.19) - x.saturate(0.19);
    const wet = s.iron.low(s.bias.high(valve, s.bias_a), s.iron_a);
    return s.tail.next(s.velocity * p.level * wet);
}

test "optical rings open k times a turn and shift by half their own period" {
    for (rings) |k| {
        var counts = splat(0);
        var last = splat(0);
        for (0..1024) |i| {
            const t = k * splat(math.fl(i) / 1024);
            const now = window(fractional(t), 0.25, 0.4);
            counts += @select(f64, now > last, @select(f64, last == splat(0), splat(1), splat(0)), splat(0));
            last = now;
            try std.testing.expectEqual(splat(0), now * window(fractional(t + splat(0.5)), 0.25, 0.4));
        }
        try std.testing.expectEqual(k, counts);
    }
}

test "optical custom lamps reach ring sixteen, track pitch and stop after the chosen turns" {
    var s: Prism = .{};
    s.prepare(16000);
    s.setParameters(.{ .rings = .custom, .a = 0, .b = 0, .c = 0, .d = 8, .pitch = 50, .wow = 0, .cycle = 2, .turns = 2, .blur = 1, .open = 0.85 });
    try std.testing.expectEqual(@as(u16, 0x8000), s.parameters.mask());
    for ([_]f64{ 0, 1 }) |octaves| {
        s.reset();
        s.tune(octaves);
        s.trigger(1);
        var crossings: usize = 0;
        var previous: f64 = 0;
        for (0..16000) |i| {
            const y = s.next();
            // Inside the third window, 12.5 ms of a 16 x 50 Hz sine.
            if (i >= 1100 and i < 1300 and y > 0 and previous <= 0) crossings += 1;
            previous = y;
        }
        try std.testing.expectApproxEqAbs(10 * @exp2(octaves), math.fl(crossings), 1);
        for (0..7200) |i| {
            const y = s.next();
            if (i > 300) try std.testing.expect(@abs(y) < 0.0001);
        }
        try std.testing.expect(!s.isActive());
    }
}
