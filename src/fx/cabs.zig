//! Speaker cabinets with a microphone in front of each. The speaker itself, its coil
//! and its cone on a spring, is part of the amplifier's circuit in `amps.zig`. Here
//! is what comes after: where the cone breaks up, the other speakers of the box that
//! reach the microphone later, the back of an open box, the microphone and where it
//! stands. Distances are worked out from the size of the box. Where the cones break
//! up is voiced after what is generally known of such speakers, not measured.
const std = @import("std");
const d = @import("dsp.zig");
const amps = @import("amps.zig");
const Pair = d.Pair;
const both = d.both;
const Cabs = @This();

/// Songs store the number, so a new one goes to the end.
pub const Cab = enum {
    one_open,
    four_tens,
    two_open,
    two_blue,
    four_green,
    four_late,
    one_fifteen,
    eight_tens,
    one_eighteen,
    four_horn,
    wire,
    pub const names = [_][]const u8{ "1x12 open", "4x10 open", "2x12 open", "2x12 bell", "4x12 warm", "4x12 bold", "1x15 closed", "8x10 sealed", "1x18 folded", "4x10 horn", "No cabinet" };
};
pub const Mic = enum {
    dynamic,
    ribbon,
    condenser,
    pub const names = [_][]const u8{ "Dynamic", "Ribbon", "Condenser" };
};
/// The one that each amplifier comes with.
pub fn own(a: amps.Amp) Cab {
    return switch (a) {
        .prairie => .one_open,
        .wheatfield => .four_tens,
        .salt_flat, .ice_shelf => .two_open,
        .chalk_cliff => .two_blue,
        .slate, .lighthouse, .peat_bog => .four_green,
        .granite, .lava_field => .four_late,
        .old_harbor, .sequoia => .one_fifteen,
        .deep_trench => .eight_tens,
        .long_canyon => .one_eighteen,
        .steel_pier => .four_horn,
    };
}

const Band = struct { f32, f32, f32 };
/// How a box is built, in metres and hertz.
pub const Box = struct {
    driver: amps.Driver,
    /// How wide a cone is, how far apart they stand, and how many across and down.
    cone: f32 = 0.26,
    apart: f32 = 0.33,
    across: u8 = 1,
    down: u8 = 1,
    /// How far the sound of the back has to go around, if it is open.
    around: f32 = 0,
    /// Where the cone breaks up, with width and dB, and where it ends.
    bands: [4]Band,
    top: f32,
    /// A horn for the treble starts here.
    horn: f32 = 0,
};
pub fn boxOf(c: Cab) Box {
    return switch (c) {
        .one_open => .{ .driver = .{ .hz = 95, .qe = 1.1, .qm = 7 }, .around = 0.55, .bands = .{ .{ 420, 1.0, -2 }, .{ 1500, 1.4, 3 }, .{ 2600, 1.8, 6 }, .{ 3900, 3, -4 } }, .top = 5200 },
        .four_tens => .{ .driver = .{ .hz = 88, .qe = 1.0 }, .cone = 0.21, .apart = 0.27, .across = 2, .down = 2, .around = 0.6, .bands = .{ .{ 500, 0.9, -3 }, .{ 1800, 1.5, 3 }, .{ 3100, 2, 6 }, .{ 4400, 3, -3 } }, .top = 5800 },
        .two_open => .{ .driver = .{ .hz = 82, .qe = 0.8 }, .across = 2, .around = 0.65, .bands = .{ .{ 480, 0.9, -3 }, .{ 1700, 1.5, 2 }, .{ 2900, 1.8, 6 }, .{ 4200, 3, -4 } }, .top = 5600 },
        .two_blue => .{ .driver = .{ .hz = 78, .qe = 1.0, .qm = 8 }, .across = 2, .around = 0.6, .bands = .{ .{ 650, 1.0, -3 }, .{ 1900, 1.6, 3 }, .{ 2700, 2, 5 }, .{ 3700, 2.5, 4 } }, .top = 5400 },
        .four_green => .{ .driver = .{ .hz = 105, .qe = 1.2 }, .across = 2, .down = 2, .bands = .{ .{ 400, 0.9, -2 }, .{ 1500, 1.3, 4 }, .{ 2600, 2, 5 }, .{ 3700, 3, -5 } }, .top = 4700 },
        .four_late => .{ .driver = .{ .hz = 112, .qe = 0.9 }, .across = 2, .down = 2, .bands = .{ .{ 420, 0.8, -4 }, .{ 1350, 1.4, 2 }, .{ 2400, 1.8, 7 }, .{ 3900, 3, -3 } }, .top = 5200 },
        .one_fifteen => .{ .driver = .{ .hz = 58, .qe = 0.9, .coil = 1.1e-3 / 8.0 }, .cone = 0.33, .bands = .{ .{ 260, 0.9, -2 }, .{ 900, 1.3, 3 }, .{ 1900, 1.8, 3 }, .{ 2700, 3, -4 } }, .top = 3400 },
        .eight_tens => .{ .driver = .{ .hz = 72, .qe = 1.1 }, .cone = 0.21, .apart = 0.28, .across = 2, .down = 4, .bands = .{ .{ 480, 0.8, -4 }, .{ 1300, 1.3, 2 }, .{ 2400, 1.6, 5 }, .{ 3500, 3, -3 } }, .top = 4600 },
        .one_eighteen => .{ .driver = .{ .hz = 44, .qe = 0.7, .coil = 1.4e-3 / 8.0 }, .cone = 0.4, .around = 0, .bands = .{ .{ 110, 1.1, 4 }, .{ 330, 1.4, 3 }, .{ 700, 1.2, -4 }, .{ 1500, 2, 3 } }, .top = 3000 },
        .four_horn => .{ .driver = .{ .hz = 60, .qe = 0.6, .coil = 0.5e-3 / 8.0 }, .cone = 0.21, .apart = 0.27, .across = 2, .down = 2, .bands = .{ .{ 300, 0.8, -2 }, .{ 1000, 1.2, 1 }, .{ 2300, 1.5, 3 }, .{ 3300, 3, -2 } }, .top = 4500, .horn = 3500 },
        .wire => boxOf(.four_green),
    };
}

/// The same kind of filter on both sides, but another one on each.
const Twin = struct {
    a1: Pair = both(1),
    a2: Pair = both(0),
    a3: Pair = both(0),
    m0: Pair = both(1),
    m1: Pair = both(0),
    m2: Pair = both(0),
    one: Pair = both(0),
    two: Pair = both(0),
    fn set(t: *Twin, side: usize, s: d.Svf.Setup) void {
        inline for (.{ "a1", "a2", "a3", "m0", "m1", "m2" }) |name| {
            var v: [2]f32 = @field(t, name);
            v[side] = @field(s, name);
            @field(t, name) = v;
        }
    }
    fn tick(f: *Twin, x: Pair) Pair {
        const v3 = x - f.two;
        const v1 = f.a1 * f.one + f.a2 * v3;
        const v2 = f.two + f.a2 * f.one + f.a3 * v3;
        f.one = v1 + v1 - f.one;
        f.two = v2 + v2 - f.two;
        return f.m0 * x + f.m1 * v1 + f.m2 * v2;
    }
};
/// Where a microphone stands.
pub const Place = struct { cab: Cab = .four_green, mic: Mic = .dynamic, edge: f32 = 0.3, cm: f32 = 5 };
const sound = 343.0;
const steps = 9;
const others = 4;
/// The first walls that a microphone hears after the speaker itself.
const walls = [5][2]f32{ .{ 3.7, 0.5 }, .{ 8.3, -0.38 }, .{ 13.1, 0.3 }, .{ 18.7, -0.22 }, .{ 26.3, 0.17 } };

filters: [steps]Twin = @splat(.{}),
/// The other speakers of each box: how many frames later, and how loud.
late: [others]Pair = @splat(both(0)),
loud: [others]Pair = @splat(both(0)),
/// They are heard from the side, which takes their treble.
side: Pair = both(1),
sided: Pair = both(0),
/// The back of an open box.
behind: Pair = both(0),
turned: Pair = both(0),
back: Pair = both(1),
backed: Pair = both(0),
/// 1 where there is no cabinet.
bare: Pair = both(0),
line: d.Line,
rate: f32,
air: d.Svf = .{},
air_setup: d.Svf.Setup,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Cabs {
    return .{ .line = try .init(alloc, rate * 0.05), .rate = rate, .air_setup = .init(.low, 3200, 0.6, 0, rate) };
}
pub fn deinit(s: *Cabs, alloc: std.mem.Allocator) void {
    s.line.deinit(alloc);
}
fn put(to: *Pair, side: usize, v: f32) void {
    var x: [2]f32 = to.*;
    x[side] = v;
    to.* = x;
}
pub fn place(s: *Cabs, side: usize, p: Place) void {
    const b = boxOf(p.cab);
    const rate = s.rate;
    put(&s.bare, side, if (p.cab == .wire) 1 else 0);
    const edge = p.edge;
    var n: usize = 0;
    const add = struct {
        fn f(c: *Cabs, at: *usize, which: usize, setup: d.Svf.Setup) void {
            c.filters[at.*].set(which, setup);
            at.* += 1;
        }
    }.f;
    // Towards the edge of the cone the treble and its peaks give way.
    for (b.bands) |band| add(s, &n, side, .init(.bell, band[0], band[1], if (band[0] > 1800) band[2] * (1 - 0.6 * edge) else band[2], rate));
    const top = b.top * (1 - 0.45 * edge);
    add(s, &n, side, .init(.low, top, 0.9, 0, rate));
    add(s, &n, side, if (b.horn > 0) .init(.high_shelf, b.horn, 0.7, 14 * (1 - 0.6 * edge), rate) else .init(.low, top * 1.15, 0.6, 0, rate));
    // Close up, a microphone that has a side to it lifts the bass.
    const near = std.math.clamp(1 - p.cm / 30, 0, 1);
    add(s, &n, side, .init(.low_shelf, 160, 0.7, switch (p.mic) {
        .dynamic => 6 * near - 2,
        .ribbon => 8 * near - 1,
        .condenser => 3 * near - 2,
    }, rate));
    add(s, &n, side, switch (p.mic) {
        .dynamic => .init(.bell, 5500, 1, 5 - 0.02 * p.cm, rate),
        .ribbon => .init(.high_shelf, 3500, 0.6, -5 - 0.02 * p.cm, rate),
        .condenser => .init(.high_shelf, 8000, 0.7, 2.5 - 0.03 * p.cm, rate),
    });
    add(s, &n, side, .init(.high, 32, 0.7, 0, rate));
    // The microphone stands in front of the speaker in the corner. The others are
    // further away: beside it, below it and across.
    const metres = 0.03 + p.cm * 0.01;
    var k: usize = 0;
    for (0..b.down) |j| for (0..b.across) |i| {
        if (i + j == 0 or k == others) continue;
        const off = b.apart * @sqrt(@as(f32, @floatFromInt(i * i + j * j)));
        const far = @sqrt(metres * metres + off * off);
        put(&s.late[k], side, @min(s.line.most() - 1, (far - metres) / sound * rate));
        // What comes from the side also meets the microphone from the side.
        put(&s.loud[k], side, metres / far * (0.35 + 0.65 * metres / far));
        k += 1;
    };
    for (k..others) |i| {
        put(&s.late[i], side, 0);
        put(&s.loud[i], side, 0);
    }
    const slant = b.apart / @sqrt(metres * metres + b.apart * b.apart);
    put(&s.side, side, d.corner(sound / (std.math.pi * b.cone * @max(0.05, slant)) * 2.2, rate));
    if (b.around > 0) {
        // The back moves the other way, and takes the longer way around the box.
        const far = b.around + metres;
        put(&s.behind, side, (far - metres) / sound * rate);
        put(&s.turned, side, -0.9 * @sqrt(metres / far));
    } else {
        put(&s.behind, side, 0);
        put(&s.turned, side, 0);
    }
    put(&s.back, side, d.corner(900, rate));
}
/// `air` is what each cone does, and `wire` what is on its wires.
pub fn tick(s: *Cabs, air: Pair, wire: Pair, room: f32) Pair {
    s.line.push(air);
    var far = both(0);
    for (s.late, s.loud) |at, loud| if (@reduce(.Or, loud > both(0))) {
        far += Pair{ s.line.read(at[0])[0], s.line.read(at[1])[1] } * loud;
    };
    s.sided += (far - s.sided) * s.side;
    var y = air + s.sided;
    if (@reduce(.Or, s.turned != both(0))) {
        const round = Pair{ s.line.read(s.behind[0])[0], s.line.read(s.behind[1])[1] };
        s.backed += (round - s.backed) * s.back;
        y += s.backed * s.turned;
    }
    for (&s.filters) |*f| y = f.tick(y);
    if (room > 0) {
        var back = both(0);
        for (walls, 0..) |w, i| {
            const heard = s.line.read(w[0] * s.rate / 1000);
            back += (if (i % 2 == 0) heard else d.swap(heard)) * both(w[1]);
        }
        y += s.air.tick(&s.air_setup, back) * both(room * 0.6);
    }
    return y + (wire - y) * s.bare;
}
