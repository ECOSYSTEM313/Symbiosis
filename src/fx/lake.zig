//! Frozen Lake: a sheet of metal that rings. A thin rectangle held at its edges
//! has a mode for every whole number of half waves along each side, at
//! f = pi/2 sqrt(D / (rho h)) (m²/Lx² + n²/Ly²). All the low modes are built,
//! and a share of the high ones, each as a resonator of its own. A driver pushes
//! at one point of the sheet and two pickups listen at two others, so that moving
//! them changes which modes are heard, as on a real plate.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Lake = @This();

const wide = 8;
const V = @Vector(wide, f32);
fn all(x: f32) V {
    return @splat(x);
}
const most = 2048;
const groups = most / wide;
/// The highest mode that is built.
const highest = 12000.0;

const Metal = struct { name: []const u8, young: f32, density: f32, poisson: f32 };
pub const metals = [_]Metal{
    .{ .name = "Steel", .young = 200e9, .density = 7850, .poisson = 0.30 },
    .{ .name = "Aluminum", .young = 70e9, .density = 2700, .poisson = 0.33 },
    .{ .name = "Brass", .young = 110e9, .density = 8500, .poisson = 0.34 },
    .{ .name = "Gold", .young = 79e9, .density = 19300, .poisson = 0.44 },
};
const metal_names = blk: {
    var a: [metals.len][]const u8 = undefined;
    for (&a, metals) |*x, m| x.* = m.name;
    break :blk a;
};
/// A sheet, in meters.
pub const Sheet = struct {
    metal: usize = 0,
    across: f32 = 1,
    along: f32 = 2,
    thick: f32 = 0.0005,
    /// The number of Hz in the formula above.
    pub fn base(s: Sheet) f32 {
        const m = metals[s.metal];
        const rigidity = m.young * s.thick * s.thick * s.thick / (12 * (1 - m.poisson * m.poisson));
        return std.math.pi / 2.0 * @sqrt(rigidity / (m.density * s.thick));
    }
    /// The frequency of the mode with `m` half waves across and `k` along.
    pub fn frequency(s: Sheet, m: u32, k: u32) f32 {
        const x = @as(f32, @floatFromInt(m)) / s.across;
        const y = @as(f32, @floatFromInt(k)) / s.along;
        return s.base() * (x * x + y * y);
    }
};
pub const Mode = struct {
    m: u16,
    n: u16,
    hz: f32,
    /// How many modes of the real sheet it stands for.
    many: f32,
};
/// The modes that are built, `count` of them or a little fewer: every one below
/// some frequency, and above it ever fewer of those that there are.
pub fn pick(sheet: Sheet, count: usize, top: f32, out: []Mode) usize {
    const base = sheet.base();
    // A sheet has so many modes in each Hz, however high.
    const density = std.math.pi * sheet.across * sheet.along / (4 * base);
    var thin: f32 = 1.0 / @as(f32, @floatFromInt(count));
    // Above `split` the spacing grows with the frequency, so that the count fits.
    for (0..24) |_| thin = std.math.clamp((1 + @log(@max(1, top * density * thin))) / @as(f32, @floatFromInt(count)), 1e-5, 1);
    const split = @min(top, 1 / (density * thin));
    var len: usize = 0;
    var m: u32 = 1;
    each: while (sheet.frequency(m, 1) <= split) : (m += 1) {
        var k: u32 = 1;
        while (sheet.frequency(m, k) <= split) : (k += 1) {
            const hz = sheet.frequency(m, k);
            // What is too low to hear is left out.
            if (hz < 25) continue;
            if (len == count) break :each;
            out[len] = .{ .m = @intCast(m), .n = @intCast(k), .hz = hz, .many = 1 };
            len += 1;
        }
    }
    var hz = split;
    var i: u32 = 0;
    while (len < count and hz < top) : (i += 1) {
        const gap = @max(1 / density, hz * thin);
        hz += gap;
        // A direction for it, never near an edge and never twice alike.
        const turn = @as(f32, @floatFromInt(i)) * 0.6180339887;
        const angle = (0.03 + 0.94 * (turn - @floor(turn))) * std.math.pi / 2.0;
        const around = @sqrt(hz / base);
        const x: u32 = @intFromFloat(@max(1, @round(around * @cos(angle) * sheet.across)));
        const y: u32 = @intFromFloat(@max(1, @round(around * @sin(angle) * sheet.along)));
        const real = sheet.frequency(x, y);
        if (real > top or x > 65535 or y > 65535) continue;
        out[len] = .{ .m = @intCast(x), .n = @intCast(y), .hz = real, .many = @max(1, gap * density) };
        len += 1;
    }
    return len;
}

pub const info = Info{ .name = "Frozen Lake", .what = "Metal plate", .words = "reverb plate steel physical modal", .cv = "Damper", .mix = 30, .params = &.{
    d.choice("METAL", &metal_names, 0),
    d.tenths("WIDE M", 4, 30, 10),
    d.tenths("LONG M", 5, 40, 20),
    d.Param{ .name = "THICK MM", .min = 20, .max = 200, .initial = 50, .log = true, .digits = 2 },
    d.fine("DECAY S", 3, 150, 26),
    d.curved("DAMP HZ", 500, 16000, 5000),
    d.knob("DRIVE X", 37),
    d.knob("DRIVE Y", 43),
    d.knob("PICK X", 73),
    d.knob("PICK Y", 68),
    d.choice("MODES", &.{ "512", "1024", "2048" }, 1),
    d.range("PRE MS", 0, 200, 0),
    d.curved("LOW CUT", 20, 1000, 80),
    d.range("WIDTH", 0, 200, 100),
} };

/// What all the resonators are.
const Bank = struct {
    re: [groups]V,
    im: [groups]V,
    /// The turn of each per frame, and how much of it that leaves.
    cos: [groups]V,
    sin: [groups]V,
    in: [groups]V,
    left: [groups]V,
    right: [groups]V,
};

/// The same numbers, one after the other.
fn flat(x: *[groups]V) *[most]f32 {
    return @ptrCast(x);
}

rate: f32,
bank: *Bank,
modes: []Mode,
before: d.Line,
many: usize = 0,
sheet: Sheet = .{ .thick = 0 },
count: usize = 0,
/// Where the driver and the pickups are, and how long it rings.
places: [4]f32 = @splat(-1),
ringing: [2]f32 = @splat(-1),
seconds: f32 = 2,
soft: f32 = 5000,
bend: f32 = 0,
/// Frames until the damper may move again. All the resonators follow it, which
/// is too much work for every frame.
wait: u8 = 0,
level: f32 = 1,
late: f32 = 0,
width: f32 = 1,
low: d.Svf = .{},
low_setup: d.Svf.Setup = .{},

pub fn init(alloc: std.mem.Allocator, rate: f32) !Lake {
    const bank = try alloc.create(Bank);
    errdefer alloc.destroy(bank);
    @memset(std.mem.asBytes(bank), 0);
    const modes = try alloc.alloc(Mode, most);
    errdefer alloc.free(modes);
    return .{ .rate = rate, .bank = bank, .modes = modes, .before = try .init(alloc, rate * 0.21) };
}
pub fn deinit(s: *Lake, alloc: std.mem.Allocator) void {
    alloc.destroy(s.bank);
    alloc.free(s.modes);
    s.before.deinit(alloc);
}
pub fn begin(s: *Lake, p: Reader(info.params), c: *const Clock) void {
    const sheet = Sheet{ .metal = p.pick("METAL"), .across = p.get("WIDE M"), .along = p.get("LONG M"), .thick = p.get("THICK MM") / 1000 };
    const count = @as(usize, 512) << @intCast(p.pick("MODES"));
    const places = [4]f32{ p.part("DRIVE X"), p.part("DRIVE Y"), p.part("PICK X"), p.part("PICK Y") };
    s.seconds = p.get("DECAY S");
    s.soft = p.get("DAMP HZ");
    var fresh = false;
    if (!std.meta.eql(sheet, s.sheet) or count != s.count) {
        s.sheet = sheet;
        s.count = count;
        const before = s.many;
        s.many = pick(sheet, count, @min(highest, s.rate * 0.45), s.modes);
        // Resonators that are no longer used forget what they had.
        for (s.many..@max(before, s.many)) |i| {
            flat(&s.bank.re)[i] = 0;
            flat(&s.bank.im)[i] = 0;
        }
        for (s.many..(s.many + wide - 1) / wide * wide) |i| for ([_]*[groups]V{ &s.bank.cos, &s.bank.sin, &s.bank.in, &s.bank.left, &s.bank.right }) |part| {
            flat(part)[i] = 0;
        };
        fresh = true;
    }
    if (fresh or !std.mem.eql(f32, &places, &s.places)) {
        s.places = places;
        s.place();
    }
    if (fresh or s.ringing[0] != s.seconds or s.ringing[1] != s.soft) s.tune();
    s.late = p.get("PRE MS") * c.rate / 1000;
    s.width = p.part("WIDTH");
    s.low_setup = .init(.high, p.get("LOW CUT"), std.math.sqrt1_2, 0, c.rate);
}
/// How hard the driver reaches each mode, and how well the pickups hear it.
fn place(s: *Lake) void {
    const pi = std.math.pi;
    // The edges do not move, so nothing sits right on one.
    const at = struct {
        fn of(x: f32) f32 {
            return 0.02 + 0.96 * x;
        }
    };
    var total: f32 = 0;
    for (s.modes[0..s.many]) |m| total += m.many;
    const each = 1.4 / @sqrt(@max(1, total));
    for (s.modes[0..s.many], 0..) |mode, i| {
        const m: f32 = @floatFromInt(mode.m);
        const k: f32 = @floatFromInt(mode.n);
        const push = @sin(m * pi * at.of(s.places[0])) * @sin(k * pi * at.of(s.places[1]));
        const y = @sin(k * pi * at.of(s.places[3]));
        const size = each * @sqrt(mode.many);
        flat(&s.bank.in)[i] = push * size;
        flat(&s.bank.left)[i] = @sin(m * pi * at.of(s.places[2])) * y;
        // The other pickup sits on the other half of the sheet.
        flat(&s.bank.right)[i] = @sin(m * pi * (1 - at.of(s.places[2]) * 0.93)) * y;
    }
}
/// The turn of each resonator, and how long it rings.
fn tune(s: *Lake) void {
    s.ringing = .{ s.seconds, s.soft };
    const seconds = s.seconds * @exp2(s.bend * 2);
    for (s.modes[0..s.many], 0..) |mode, i| {
        const up = mode.hz / s.soft;
        // At DAMP HZ a mode lasts half as long as the low ones.
        const lasting = @max(0.02, seconds / (1 + up * @sqrt(up)));
        const keep = @exp(-3 * std.math.ln10 / (lasting * s.rate));
        const angle = std.math.tau * mode.hz / s.rate;
        flat(&s.bank.cos)[i] = keep * @cos(angle);
        flat(&s.bank.sin)[i] = keep * @sin(angle);
    }
    // A long ring piles up, so it is driven more gently.
    s.level = std.math.pow(f32, 2 / @max(0.3, seconds), 0.4);
}
pub fn tick(s: *Lake, in: Pair, _: Pair, cv: f32) Pair {
    // A positive signal presses the damper against the sheet.
    const bend = -@min(4, @max(0, cv));
    if (s.wait > 0) s.wait -= 1 else if (@abs(bend - s.bend) > 0.01) {
        s.bend = bend;
        s.tune();
        s.wait = 63;
    }
    s.before.push(s.low.tick(&s.low_setup, in));
    const x = s.before.read(s.late);
    const push = all((x[0] + x[1]) * 0.5 * s.level);
    var left = all(0);
    var right = all(0);
    const b = s.bank;
    for (0..(s.many + wide - 1) / wide) |g| {
        const re = b.cos[g] * b.re[g] - b.sin[g] * b.im[g] + b.in[g] * push;
        const im = b.sin[g] * b.re[g] + b.cos[g] * b.im[g];
        b.re[g] = re;
        b.im[g] = im;
        left += b.left[g] * im;
        right += b.right[g] * im;
    }
    return d.widen(.{ @reduce(.Add, left), @reduce(.Add, right) }, s.width);
}
