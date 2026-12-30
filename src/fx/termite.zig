//! Bit Logic: turns each frame into eight bits and works on those. Each bit can be left
//! out or turned over, all of them can be shifted round, put in the opposite order or
//! counted another way, and a gate for each bit joins them with the bits of a second
//! sound. Then they are a sound again.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Termite = @This();

pub const bits = 8;
pub const first = 9;
const logic_names = [_][]const u8{ "Off", "Xor", "And", "Or", "Not and", "Same" };
const with_names = [_][]const u8{ "Side", "Itself", "Counter", "Noise" };
const code_names = [_][]const u8{ "Straight", "By size", "Gray", "Back" };
const bit_names = [_][]const u8{ "Off", "On", "Over" };
pub const info = d.Info{
    .name = "Bit Logic",
    .what = "Bit logic",
    .words = "binary leibniz digital xor ring modulation bitcrusher gray code rotate reverse bits logic aliasing",
    .side = "Side",
    .cv = "Amount",
    .mix = 60,
    .params = &.{
        d.choice("CODE", &code_names, 1),       d.range("TURN", 0, bits - 1, 0),  d.choice("ORDER", &.{ "Normal", "Reversed" }, 0),
        d.choice("LOGIC", &logic_names, 1),     d.choice("WITH", &with_names, 1), d.knob("AMOUNT", 100),
        d.curved("RATE HZ", 200, 48000, 48000), d.knob("FOLLOW", 100),            d.curved("TONE HZ", 200, 20000, 12000),
        // The highest first.
        d.choice("BIT 1", &bit_names, 1),       d.choice("BIT 2", &bit_names, 1), d.choice("BIT 3", &bit_names, 1),
        d.choice("BIT 4", &bit_names, 1),       d.choice("BIT 5", &bit_names, 1), d.choice("BIT 6", &bit_names, 1),
        d.choice("BIT 7", &bit_names, 1),       d.choice("BIT 8", &bit_names, 1), d.tenths("OUT DB", -240, 240, 0),
    },
};

pub const Code = enum { straight, size, gray, back };
pub fn encode(x: f32) u8 {
    return @intFromFloat(@round((std.math.clamp(x, -1, 1) + 1) * 127.5));
}
pub fn decode(x: u8) f32 {
    return @as(f32, @floatFromInt(x)) / 127.5 - 1;
}
pub fn gray(x: u8) u8 {
    return x ^ (x >> 1);
}
pub fn ungray(x: u8) u8 {
    var y = x;
    y ^= y >> 1;
    y ^= y >> 2;
    y ^= y >> 4;
    return y;
}
/// The highest bit for the sign and the others for the size.
pub fn sized(x: u8) u8 {
    return if (x >= 128) x else 128 - x - 1;
}
pub fn unsized(x: u8) u8 {
    return if (x >= 128) x else 127 - x;
}
const Work = struct {
    code: Code = .size,
    turn: u3 = 0,
    reversed: bool = false,
    keep: u8 = 0xff,
    flip: u8 = 0,
    logic: usize = 0,

    fn into(w: *const Work, x: f32) u8 {
        const c = encode(x);
        return switch (w.code) {
            .straight => c,
            .size => sized(c),
            .gray => gray(c),
            .back => ungray(c),
        };
    }
    fn from(w: *const Work, x: u8) f32 {
        return decode(switch (w.code) {
            .straight => x,
            .size => unsized(x),
            .gray => ungray(x),
            .back => gray(x),
        });
    }
    /// What happens to the bits of one sound before the gates.
    fn bend(w: *const Work, x: u8) u8 {
        var y = std.math.rotl(u8, x, w.turn);
        if (w.reversed) y = @bitReverse(y);
        // Of a size, a bit that is off is 0, and the sign goes with it.
        return (y & w.keep) ^ w.flip;
    }
    fn join(w: *const Work, a: u8, b: u8) u8 {
        return switch (w.logic) {
            0 => a,
            1 => a ^ b,
            2 => a & b,
            3 => a | b,
            4 => ~(a & b),
            else => ~(a ^ b),
        };
    }
};

work: Work = .{},
with: usize = 1,
amount: f32 = 1,
follow: f32 = 1,
/// How loud the sound and the second one are.
loud: [2]f32 = @splat(0),
fall: f32 = 0,
/// Where the slower clock is, and what it holds.
phase: f64 = 1,
step: f64 = 1,
held: Pair = both(0),
/// The codes of the frames before, of which the logic takes one.
before: [2][64]u8 = @splat(@splat(128)),
at: usize = 0,
count: u8 = 0,
noise: u16 = 0xace1,
tone: d.Svf = .{},
tone_setup: d.Svf.Setup = .{},
steady: Pair = both(0),
creep: f32 = 0,
out: f32 = 1,

pub fn begin(s: *Termite, p: Reader(info.params), c: *const Clock) void {
    s.work = .{ .code = @fromBackingInt(@intCast(p.pick("CODE"))), .turn = @intCast(p.pick("TURN")), .reversed = p.on("ORDER"), .logic = p.pick("LOGIC"), .keep = 0, .flip = 0 };
    inline for (0..bits) |i| {
        const bit = @as(u8, 0x80) >> i;
        const does = p.pick(std.fmt.comptimePrint("BIT {d}", .{i + 1}));
        if (does != 0) s.work.keep |= bit;
        if (does == 2) s.work.flip |= bit;
    }
    s.with = p.pick("WITH");
    s.amount = p.part("AMOUNT");
    s.follow = p.part("FOLLOW");
    s.fall = d.reach(60, c.rate);
    s.step = @min(1, p.get("RATE HZ") / c.rate);
    if (p.get("RATE HZ") >= 47900) s.step = 1;
    s.tone_setup = .init(.low, p.get("TONE HZ"), 0.7071, 0, c.rate);
    s.creep = d.corner(10, c.rate);
    s.out = p.gain("OUT DB");
}
fn size(s: *Termite, which: usize, x: Pair) f32 {
    const now = d.loudest(x);
    const l = &s.loud[which];
    l.* = if (now > l.*) now else l.* + (now - l.*) * s.fall;
    // Between the whole range and only as much as the sound needs.
    return @max(1e-5, 1 + (l.* * 1.05 - 1) * s.follow);
}
pub fn tick(s: *Termite, in: Pair, side: Pair, cv: f32) Pair {
    const own = s.size(0, in);
    const other = s.size(1, side);
    s.phase += s.step;
    if (s.phase >= 1) {
        s.phase -= 1;
        s.count +%= 1;
        // Sixteen bits that go round, with a new one from four of them.
        s.noise = s.noise >> 1 | ((s.noise ^ s.noise >> 2 ^ s.noise >> 3 ^ s.noise >> 5) & 1) << 15;
        const amount = std.math.clamp(s.amount + cv, 0, 1);
        const x: [2]f32 = in / both(own);
        const y: [2]f32 = side / both(other);
        var out: [2]f32 = undefined;
        for (&out, x, y, &s.before) |*o, a, b, *past| {
            const code = s.work.into(a);
            const second: u8 = switch (s.with) {
                0 => s.work.into(b),
                1 => past[(s.at + 64 - 31) % 64],
                2 => s.count,
                else => @truncate(s.noise),
            };
            past[s.at] = code;
            const bent = s.work.bend(code);
            const plain = s.work.from(bent);
            o.* = if (s.work.logic == 0) plain else plain + (s.work.from(s.work.join(bent, second)) - plain) * amount;
        }
        s.at = (s.at + 1) % 64;
        s.held = @as(Pair, out) * both(own);
    }
    s.steady += (s.held - s.steady) * both(s.creep);
    return s.tone.tick(&s.tone_setup, s.held - s.steady) * both(s.out);
}
