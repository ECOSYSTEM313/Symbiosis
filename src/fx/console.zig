//! Confluence: a mixing console. Where it is the first device of a group or of the
//! master, it hears every track by itself, and each has an amplifier of its own that is
//! a little different from its neighbours. All of them draw from one supply. What they
//! make is added up, and goes through the amplifier and the transformer of the bus.
//! Anywhere else, it is a console with a single channel.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Pair = d.Pair;
const both = d.both;
const Reader = d.Reader;
const Clock = d.Clock;
const Console = @This();
const Atomic = std.atomic.Value;

/// One of the cables that lead here. `id` is the same as long as it is there.
pub const Part = struct { id: u64, sound: []const Pair };
/// Those that come after these share the last channel.
pub const most = 48;

const Channel = struct {
    id: u64 = 0,
    rise: d.Twice = .{},
    /// Where it stands on its curve, and how loud it is, on both sides.
    bias: Pair = both(0),
    gain: Pair = both(1),
    rest: Pair = both(0),
    even: Pair = both(1),
    /// How far it is driven, for the window.
    top: f32 = 0,
};
pub const Model = enum { precise, class_a, opamp, tube, passive };

past: d.Line,
channels: [most]Channel = @splat(.{}),
count: usize = 0,
model: Model = .class_a,
curve: *const studio.Curve,
known: [2]f32 = @splat(std.math.nan(f32)),
bus: studio.Stage,
iron: studio.Iron = .{},
iron_setup: ?studio.Iron.Setup = null,
iron_kind: usize = 0,
fall: d.Twice = .{},
near: f32 = 1,
drive: f32 = 1,
drive_to: f32 = 1,
out: f32 = 1,
out_to: f32 = 1,
first: bool = true,
sag: f32 = 0,
drawn: f32 = 0,
slow: f32 = 0,
cross: f32 = 0,
under: Pair = both(0),
bend: f32 = 0,
steady: Pair = both(0),
creep: f32 = 0,
/// For the window: how many channels there are, and how far each is driven.
shown: Atomic(u32) = .init(0),
tops: [most]Atomic(u32) = @splat(.init(0)),

pub const info = d.Info{ .name = "Confluence", .what = "Console", .words = "summing mixer desk channel bus analog glue class a op amp tube passive crosstalk", .mix = 100, .params = &.{
    d.choice("CONSOLE", &.{ "Precise", "Class A", "Op-amp", "Tube", "Passive" }, 1),
    d.tenths("DRIVE DB", -120, 240, 60),
    d.knob("SPREAD", 40),
    d.knob("BLEED", 20),
    d.knob("SAG", 25),
    d.choice("IRON", &studio.Iron.names, 1),
    d.tenths("OUT DB", -240, 120, 0),
} };
pub fn init(alloc: std.mem.Allocator, _: f32) !Console {
    const all = studio.curves();
    return .{ .past = try .init(alloc, d.Twice.delay + 1), .curve = &all[2], .bus = .{ .curve = &all[2] } };
}
pub fn deinit(s: *Console, alloc: std.mem.Allocator) void {
    s.past.deinit(alloc);
}
pub fn begin(s: *Console, p: Reader(info.params), c: *const Clock) void {
    const rate = 2 * c.rate;
    const model: Model = @fromBackingInt(@intCast(p.pick("CONSOLE")));
    const now = [2]f32{ @floatFromInt(@backingInt(model)), p.part("SPREAD") };
    if (!std.mem.eql(f32, &now, &s.known)) {
        s.model = model;
        const kind: studio.Circuit = switch (model) {
            .precise, .class_a, .passive => .class_a,
            .opamp => .opamp,
            .tube => .triode,
        };
        s.curve = &studio.curves()[@backingInt(kind)];
        s.bus.curve = s.curve;
        s.bus.set(kind, 0, rate);
        s.known = now;
        for (&s.channels) |*x| s.build(x);
    }
    s.drive_to = p.gain("DRIVE DB");
    s.out_to = p.gain("OUT DB");
    if (s.first) {
        s.drive = s.drive_to;
        s.out = s.out_to;
        s.first = false;
    }
    s.near = d.reach(8, c.rate);
    s.sag = p.part("SAG");
    s.slow = d.reach(60, rate);
    const cross = p.part("BLEED");
    // Up to -26 dB at the top of what can be heard.
    s.cross = cross * cross * 0.05;
    s.bend = d.corner(3000, rate);
    s.creep = d.corner(3, c.rate);
    const iron = p.pick("IRON");
    if (iron != s.iron_kind) s.iron_setup = if (iron == 0) null else .init(iron, rate);
    s.iron_kind = iron;
    for (s.channels[0..s.count], s.tops[0..s.count]) |*x, *to| {
        to.store(@bitCast(x.top), .monotonic);
        x.top *= 0.98;
    }
    s.shown.store(@intCast(s.count), .release);
}
/// No two channels were built from the same parts, but a channel is the same each time.
fn build(s: *const Console, x: *Channel) void {
    var random = std.Random.DefaultPrng.init(x.id *% 0x9e3779b97f4a7c15 +% 77);
    const r = random.random();
    const spread = s.known[1];
    for (0..2) |side| {
        const bias = (r.float(f32) * 2 - 1) * 0.3 * spread;
        const gain = if (s.model == .precise) 1 else d.linear((r.float(f32) * 2 - 1) * 0.5 * spread);
        const near = s.curve.at(.{ bias - 0.01, bias + 0.01 });
        const rest = s.curve.at(both(bias))[0];
        const even = 0.02 / @max(0.001, near[1] - near[0]);
        if (side == 0) {
            x.bias[0], x.gain[0], x.rest[0], x.even[0] = .{ bias, gain, rest, even };
        } else x.bias[1], x.gain[1], x.rest[1], x.even[1] = .{ bias, gain, rest, even };
    }
}
/// Before the first frame of a piece: each cable finds its channel again.
pub fn gather(s: *Console, parts: []const Part) void {
    const n = @min(most, @max(1, parts.len));
    for (0..n) |k| {
        const id = if (k < parts.len) parts[k].id else 0;
        if (k < s.count and s.channels[k].id == id) continue;
        const old = for (s.channels[k..@max(k, s.count)], k..) |*x, i| {
            if (x.id == id) break i;
        } else null;
        if (old) |i| {
            std.mem.swap(Channel, &s.channels[k], &s.channels[i]);
            continue;
        }
        // One that others still need goes to the end.
        if (k < s.count and s.count < most) {
            s.channels[s.count] = s.channels[k];
            s.count += 1;
        }
        s.channels[k] = .{ .id = id };
        s.build(&s.channels[k]);
        s.count = @max(s.count, k + 1);
    }
    s.count = n;
}
/// One frame. `parts` are what `x` is the sum of, and may be empty.
pub fn mix(s: *Console, x: Pair, parts: []const Part, i: usize) Pair {
    s.past.push(x);
    s.drive += (s.drive_to - s.drive) * s.near;
    s.out += (s.out_to - s.out) * s.near;
    if (s.model == .precise) {
        const up = s.channels[0].rise.rise(x);
        var y: [2]Pair = undefined;
        for (&y, up) |*to, u| to.* = s.after(s.leak(u));
        s.steady = both(0);
        return s.fall.fall(y) * both(s.out);
    }
    var sums = [2]Pair{ both(0), both(0) };
    // With much to do, the supply gives way, and everybody has less room.
    const room = 1 / (1 + s.sag * 1.2 * s.drawn);
    const in = both(s.drive / room);
    const back = both(room / s.drive);
    for (s.channels[0..s.count], 0..) |*c, k| {
        var own = if (parts.len == 0) x else parts[k].sound[i];
        if (k == most - 1) for (parts[@min(parts.len, most)..]) |rest| {
            own += rest.sound[i];
        };
        if (!(d.loudest(own) < 1000)) own = both(0);
        for (&sums, c.rise.rise(own)) |*sum, u| {
            const v = u * in;
            c.top = @max(c.top, d.loudest(v));
            // Resistors do not bend anything.
            sum.* += if (s.model == .passive) u * c.gain else (s.curve.at(v + c.bias) - c.rest) * c.even * back * c.gain;
        }
    }
    const amount = both(s.drive * @as(f32, if (s.model == .passive) 1.4 else 0.7));
    for (&sums) |*y| {
        s.drawn += (@min(4, (@abs(y.*[0]) + @abs(y.*[1])) * 0.5 * s.drive) - s.drawn) * s.slow;
        y.* = s.after(s.bus.tick(s.leak(y.*) * amount) / amount);
    }
    const y = s.fall.fall(sums);
    s.steady += (y - s.steady) * both(s.creep);
    return (y - s.steady) * both(s.out);
}
/// The two sides hear a little of each other, the more the higher it is.
fn leak(s: *Console, x: Pair) Pair {
    s.under += (x - s.under) * both(s.bend);
    const high = x - s.under;
    return x + Pair{ high[1], high[0] } * both(s.cross);
}
fn after(s: *Console, x: Pair) Pair {
    return if (s.iron_setup) |*setup| s.iron.tick(setup, x) else x;
}
pub fn dry(s: *const Console, _: Pair) Pair {
    return s.past.tap(d.Twice.delay);
}
pub fn behind(_: Reader(info.params), _: f32) u32 {
    return d.Twice.delay;
}
