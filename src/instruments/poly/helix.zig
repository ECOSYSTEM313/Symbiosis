//! Helix F8. Descending evaluation keeps ordinary modulation at the current
//! instant. A return wire reads the source from one synthesis tick earlier.
const std = @import("std");
const c = @import("circuits.zig");
const clamp = std.math.clamp;

const Graph = struct {
    out: u8,
    from: [8]u8,
    fn patch(g: *Graph, source: usize, target: usize) void {
        if (source == 0) return;
        const bit = @as(u8, 1) << @intCast(source - 1);
        if (target == 8) g.out |= bit else g.from[target] |= bit;
    }
};
fn mask(comptime letters: []const u8) u8 {
    var m: u8 = 0;
    for (letters) |letter| m |= @as(u8, 1) << @intCast(letter - 'A');
    return m;
}
fn graph(comptime carriers: []const u8, comptime inputs: [8][]const u8) Graph {
    var g = Graph{ .out = mask(carriers), .from = undefined };
    for (inputs, 0..) |s, i| g.from[i] = mask(s);
    return g;
}
pub const names = [_][]const u8{
    "Pairs", "Chain", "Twin",  "Fan",     "Split", "Triad", "Stack",  "Cloud",
    "Bell",  "Brass", "Keys",  "Reed",    "Tower", "Stars", "Comb",   "Chord",
    "Orbit", "Loop",  "Cross", "Knot",    "Quad",  "Helix", "Wheel",  "Mirror",
    "Climb", "Spoke", "Chime", "Cascade", "Wire",  "Halo",  "Ladder", "Sum",
};
// Each column lists the inputs of A through H. A remains audible on every
// graph, even when Chip 6 disconnects G and H.
const graphs = [names.len]Graph{
    graph("ACEG", .{ "B", "", "D", "", "F", "", "H", "" }),
    graph("A", .{ "B", "C", "D", "E", "F", "G", "H", "" }),
    graph("AE", .{ "B", "C", "D", "", "F", "G", "H", "" }),
    graph("A", .{ "BCDEFGH", "", "", "", "", "", "", "" }),
    graph("AC", .{ "B", "", "DE", "F", "GH", "", "", "" }),
    graph("ADG", .{ "BC", "", "", "EF", "", "", "H", "" }),
    graph("A", .{ "BC", "DE", "FG", "", "", "", "H", "" }),
    graph("ACDEG", .{ "B", "", "B", "F", "F", "", "H", "" }),
    graph("AE", .{ "BCD", "", "", "", "FGH", "", "", "" }),
    graph("AD", .{ "B", "C", "", "E", "FGH", "", "", "" }),
    graph("ACE", .{ "B", "", "D", "", "FG", "H", "", "" }),
    graph("A", .{ "BD", "C", "", "EF", "G", "H", "", "" }),
    graph("AG", .{ "BC", "D", "E", "F", "", "", "H", "" }),
    graph("ACEG", .{ "H", "H", "B", "", "D", "", "F", "" }),
    graph("ABCD", .{ "E", "F", "G", "H", "", "", "", "" }),
    graph("ABCDEF", .{ "G", "H", "G", "H", "G", "H", "", "" }),
    graph("A", .{ "B", "C", "D", "E", "F", "G", "H", "A" }),
    graph("AE", .{ "B", "C", "D", "A", "F", "G", "H", "E" }),
    graph("AC", .{ "BE", "C", "DF", "A", "G", "H", "", "" }),
    graph("AD", .{ "B", "CD", "A", "EF", "G", "H", "B", "C" }),
    graph("ACEG", .{ "B", "A", "D", "C", "F", "E", "H", "G" }),
    graph("AE", .{ "B", "CF", "D", "E", "F", "GB", "H", "A" }),
    graph("ACDEFGH", .{ "B", "", "B", "B", "B", "B", "B", "B" }),
    graph("AH", .{ "B", "C", "D", "", "", "E", "F", "G" }),
    graph("ABCD", .{ "B", "C", "D", "E", "F", "G", "H", "" }),
    graph("A", .{ "BCDE", "H", "H", "H", "FG", "", "", "" }),
    graph("ACE", .{ "BF", "G", "D", "H", "F", "G", "", "" }),
    graph("AC", .{ "B", "", "D", "E", "F", "G", "H", "" }),
    graph("AF", .{ "BD", "C", "", "E", "", "GH", "", "" }),
    graph("ABCDE", .{ "F", "F", "G", "G", "H", "", "", "" }),
    graph("A", .{ "BC", "CD", "DE", "EF", "FG", "GH", "H", "" }),
    graph("ABCDEFGH", .{ "", "", "", "", "", "", "", "" }),
};
// Use the same bit masks for panel legends as for the rendering plan.
// Within one destination, consecutive letters are parallel sources.
pub fn routing(buf: *[80]u8, algorithm: usize, source: usize, target: usize, six: bool) []const u8 {
    var g = graphs[algorithm];
    g.patch(source, target);
    const active: u8 = if (six) 63 else 255;
    var n: usize = 0;
    for (g.from[0..if (six) @as(usize, 6) else 8], 0..) |inputs, i| {
        var bits = inputs & active;
        if (bits == 0) continue;
        while (bits != 0) : (bits &= bits - 1) {
            buf[n] = 'A' + @as(u8, @ctz(bits));
            n += 1;
        }
        buf[n] = '>';
        buf[n + 1] = 'A' + @as(u8, @intCast(i));
        buf[n + 2] = ' ';
        n += 3;
    }
    @memcpy(buf[n..][0..4], "OUT ");
    n += 4;
    var bits = g.out & active;
    while (bits != 0) : (bits &= bits - 1) {
        buf[n] = 'A' + @as(u8, @ctz(bits));
        n += 1;
    }
    return buf[0..n];
}

const chip_rate = 49096.0;
const Engine = enum { phase, chip, linear, ring, fold, vowel, warp, am };
const Profile = enum { pure, chime, reed, wire, hollow, cloud, glass, brass };

fn pick(v: f32, comptime max: usize) usize {
    return @intFromFloat(clamp(@round(v), 0, @as(f32, @floatFromInt(max))));
}
fn ratioIndex(i: usize) usize {
    return if (i < 3) 18 + 2 * i else 48 + 2 * (i - 3);
}
fn sum(mask_bits: u8, signal: *const [8]f32) f32 {
    var bits = mask_bits;
    var x: f32 = 0;
    while (bits != 0) : (bits &= bits - 1) x += signal[@ctz(bits)];
    return x;
}
fn lerp(a: f32, b: f32, t: f32) f32 {
    return a + t * (b - a);
}
fn wrap(x: f32) f32 {
    return @min(0.99999994, x - @floor(x));
}

// A half-step offset avoids log(0). A folded ten-bit address and eight
// fractional bits of log amplitude give deterministic oscillator steps.
const log_sine = blk: {
    @setEvalBranchQuota(10000);
    var rom: [256]u16 = undefined;
    for (&rom, 0..) |*entry, i| {
        const angle = (@as(f64, @floatFromInt(i)) + 0.5) * std.math.pi / 512.0;
        entry.* = @intFromFloat(@round(-256 * @log2(@sin(angle))));
    }
    break :blk rom;
};
const fraction = blk: {
    @setEvalBranchQuota(10000);
    var rom: [256]f32 = undefined;
    for (&rom, 0..) |*entry, i| entry.* = @round(4095 * @exp2(-@as(f32, i) / 256)) / 4095;
    break :blk rom;
};
fn chipSine(x: f32, amp: f32) f32 {
    if (amp < 0.000015) return 0;
    const index: usize = @intFromFloat(wrap(x) * 1024);
    const slot = if (index & 256 == 0) index & 255 else 255 - (index & 255);
    const loss = log_sine[slot] + @as(u16, @intFromFloat(@round(-256 * @log2(@min(1, amp)))));
    const scale: f32 = @bitCast(@as(u32, 127 - (loss >> 8)) << 23);
    const out = fraction[loss & 255] * scale;
    return if (index & 512 == 0) out else -out;
}
fn convert(input: f32) f32 {
    const x = clamp(input, -1, 1);
    const a = @abs(x);
    const range: f32 = if (a < 0.0625) 16 else if (a < 0.125) 8 else if (a < 0.25) 4 else if (a < 0.5) 2 else 1;
    return @round(x * range * 2047) / (range * 2047);
}
const sine_table = blk: {
    @setEvalBranchQuota(10000);
    var table: [2049]f32 = undefined;
    for (&table, 0..) |*entry, i| entry.* = @sin(@as(f32, i) * std.math.tau / 2048);
    break :blk table;
};
fn sine(x: f32) f32 {
    const addr = wrap(x) * 2048;
    const j: usize = @intFromFloat(addr);
    return lerp(sine_table[j], sine_table[j + 1], addr - @floor(addr));
}

const Operator = struct {
    ratio: f32,
    volume: f32,
    carrier: f32,
    attack: f32,
    decay: f32,
    sustain: f32,
    release: f32,
    bright: f32,
    feedback: f32,
};
// Prepared once per block, shared read-only across voice cards.
pub const Plan = struct {
    a: Graph,
    b: Graph,
    engine: Engine,
    profile: Profile,
    mix: f32,
    count: usize,
    rate: f32,
    norm: f32,
    op: [8]Operator,

    pub fn set(s: *Plan, p: []const f32, sr: f32) void {
        s.engine = @fromBackingInt(@intCast(pick(p[2], 7)));
        s.profile = @fromBackingInt(@intCast(pick(p[17], 7)));
        s.a = graphs[pick(p[12], graphs.len - 1)];
        s.b = graphs[pick(p[13], graphs.len - 1)];
        const src = pick(p[58], 8);
        const dest = pick(p[59], 8);
        s.a.patch(src, dest);
        s.b.patch(src, dest);
        s.mix = p[14] * 0.01;
        s.count = if (s.engine == .chip) 6 else 8;
        s.rate = if (s.engine == .chip) chip_rate else sr * 2;
        const enabled: u8 = if (s.count == 6) 63 else 255;
        var power: f32 = 0;
        for (&s.op, 0..) |*op, i| {
            s.a.from[i] &= enabled;
            s.b.from[i] &= enabled;
            const bit = @as(u8, 1) << @intCast(i);
            const carrier = lerp(@floatFromInt(@intFromBool(s.a.out & bit != 0)), @floatFromInt(@intFromBool(s.b.out & bit != 0)), s.mix);
            const pos = ratioIndex(i);
            const ratio = p[pos];
            const level = p[pos + 1] * 0.01;
            const bright = @as(f32, @floatFromInt(i)) / 7;
            const pace: f32 = switch (s.profile) {
                .pure => 1,
                .chime => 1 + bright * 5,
                .reed => 1 + bright,
                .wire => 1.5 + bright * 6,
                .hollow => 0.73 + bright,
                .cloud => 0.55 + bright,
                .glass => 0.52 + bright * 2,
                .brass => 1.1 + bright,
            };
            const top = lerp(@floatFromInt(@intFromBool(s.a.from[i] == 0)), @floatFromInt(@intFromBool(s.b.from[i] == 0)), s.mix);
            op.* = .{
                .ratio = if (ratio < 0) ratio else ratio * 0.01,
                .volume = level,
                .carrier = carrier,
                .attack = 1 - @exp(-2400 * pace / (p[29] * sr)),
                .decay = 1 - @exp(-4605 * pace / (p[30] * sr)),
                .sustain = p[31] * 0.01,
                .release = 1 - @exp(-6908 * pace / (p[32] * sr)),
                .bright = bright,
                .feedback = (0.23 + 0.77 * top) * p[16] * 0.0035,
            };
            if (i < s.count) power += level * level * carrier * carrier;
        }
        s.norm = 0.59 / @sqrt(@max(0.68, power));
    }
};

const Unit = struct {
    phase: u32 = 0,
    prior: f32 = 0,
    env: f32 = 0,
    rise: bool = true,
    fn follow(u: *Unit, op: Operator, gate: bool) void {
        if (!gate) u.rise = false;
        const target: f32 = if (u.rise) 1.1 else if (gate) op.sustain else 0;
        const step = if (u.rise) op.attack else if (gate) op.decay else op.release;
        u.env += step * (target - u.env);
        if (u.env >= 1) {
            u.rise = false;
            u.env = 1;
        }
    }
    fn advance(u: *Unit, step: f32) f32 {
        const inc: i64 = @intFromFloat(@round(clamp(step, -0.485, 0.485) * 4294967296.0));
        u.phase +%= @truncate(@as(u64, @bitCast(inc)));
        return @as(f32, @floatFromInt(u.phase >> 8)) / 16777216.0;
    }
};

fn shape(profile: Profile, x: f32, brightness: f32) f32 {
    const a = sine(x);
    const amount = 0.18 + 0.24 * brightness;
    return switch (profile) {
        .pure => a,
        .chime => a + brightness * 0.13 * sine(3 * x),
        .reed => lerp(a, c.sat(a * 2.2), amount),
        .wire => a * (0.72 + 0.28 * sine(4 * x)),
        .hollow => a + 0.24 * sine(3 * x),
        .cloud => sine(x + 0.05 * brightness * sine(2 * x)),
        .glass => a + 0.22 * brightness * sine(5 * x),
        .brass => a + amount * sine(2 * x),
    };
}

// Symmetric half-band FIR. Only even frames need an output. Seven
// intervening zero taps disappear from the decimation loop.
const HalfBand = struct {
    taps: [15]f32 = @splat(0),
    head: usize = 0,
    fn push(s: *HalfBand, x: f32) void {
        s.taps[s.head] = x;
        s.head = if (s.head == 14) 0 else s.head + 1;
    }
    fn read(s: *const HalfBand) f32 {
        var y = 0.5 * s.taps[(s.head + 7) % 15];
        for ([_]f32{ -0.0017, 0.0123, -0.052, 0.2914 }, 0..) |gain, j| {
            y += gain * (s.taps[(s.head + 2 * j) % 15] + s.taps[(s.head + 14 - 2 * j) % 15]);
        }
        return y;
    }
};

pub const Voice = struct {
    units: [8]Unit = @splat(.{}),
    last: [8]f32 = @splat(0),
    clock: f64 = 0,
    held: f32 = 0,
    half: HalfBand = .{},
    dac: f32 = 0,
    filter: c.Filter = .{},

    fn render(v: *Voice, s: *const Plan, hz: f32, index: f32) f32 {
        var y: f32 = 0;
        var i = s.count;
        while (i > 0) {
            i -= 1;
            const op = s.op[i];
            const u = &v.units[i];
            const input = lerp(sum(s.a.from[i], &v.last), sum(s.b.from[i], &v.last), s.mix);
            // Two consecutive samples tame hard feedback discontinuities.
            const loop = 0.5 * (v.last[i] + u.prior) * op.feedback;
            const fm = clamp(input * index, -3, 3);
            const base = if (op.ratio < 0) -op.ratio else hz * op.ratio;
            const step = if (s.engine == .linear) (base + fm * 4 * hz) / s.rate else base / s.rate;
            const phase = u.advance(step) + loop;
            const x = phase + fm;
            const modulated = s.a.from[i] != 0 or s.b.from[i] != 0;
            const amp = op.volume * lerp(0.25 + 0.75 * u.env, 1, op.carrier);
            const z = if (s.engine == .chip) chipSine(x, amp) else amp * switch (s.engine) {
                .phase => shape(s.profile, x, op.bright),
                .linear => shape(s.profile, phase, op.bright),
                .ring => shape(s.profile, phase, op.bright) * lerp(1, clamp(input, -1, 1), if (modulated) @min(0.86, index) else 0),
                .am => shape(s.profile, phase, op.bright) * (1 + clamp(fm, -1, 1)) * 0.8,
                .fold => sine(0.23 * shape(s.profile, x, op.bright) + 0.65 * fm),
                .vowel => blk: {
                    const cycles = wrap(x);
                    const harmonic = clamp((560 + 1600 * op.bright) / @max(1, base), 1, 16);
                    const window = 0.5 - 0.5 * sine(cycles + 0.25);
                    break :blk 0.72 * shape(s.profile, x, op.bright) + 0.53 * window * sine(cycles * harmonic);
                },
                .warp => shape(s.profile, x + 0.1 * sine(x * 2), op.bright),
                .chip => unreachable,
            };
            u.prior = v.last[i];
            v.last[i] = clamp(z, -1.5, 1.5);
            y += op.carrier * v.last[i];
        }
        return y * s.norm;
    }

    pub fn tick(v: *Voice, s: *const Plan, p: []const f32, sr: f32, hz: f32, fc: f32, lf: f32, contour: f32, start: bool, gate: bool, velocity: f32, pressure: f32) f32 {
        if (start) v.* = .{ .clock = 1 };
        for (v.units[0..s.count], s.op[0..s.count]) |*u, op| u.follow(op, gate);
        const scale = 1 / @sqrt(@max(1, hz / 440));
        const dynamics = 1 + (velocity - 1) * p[34] * 0.008 + pressure * p[33] * 0.008;
        const index = clamp(p[15] * 0.01 + p[35] * contour * 0.01 + p[42] * lf * 0.005, 0, 1.5) * dynamics * scale;
        var raw: f32 = undefined;
        if (s.engine == .chip) {
            if (!start) v.clock += chip_rate / @as(f64, sr);
            while (v.clock >= 1) {
                v.clock -= 1;
                v.held = convert(v.render(s, hz, index));
            }
            v.dac += (v.held - v.dac) * (1 - @exp(-std.math.tau * @min(14000, 0.4 * sr) / sr));
            raw = v.dac;
        } else {
            v.half.push(v.render(s, hz, index));
            v.half.push(v.render(s, hz, index));
            raw = v.half.read();
        }
        return 0.78 * c.sat(v.filter.tick(.ota, sr, raw, fc, p[25] * 0.01, 1 + 0.022 * p[26]));
    }
};

fn probe() [60]f32 {
    var p: [60]f32 = @splat(0);
    p[13] = 3;
    p[15] = 40;
    p[16] = 17;
    p[29] = 2;
    p[30] = 750;
    p[31] = 21;
    p[32] = 450;
    for (0..8) |i| {
        p[ratioIndex(i)] = @floatFromInt(100 * (i + 1));
        p[ratioIndex(i) + 1] = if (i == 0) 90 else 24;
    }
    return p;
}

test "Helix F8 displayed graphs follow chip masks and the extra patch cable" {
    var buf: [80]u8 = undefined;
    try std.testing.expectEqualStrings("B>A D>C F>E H>G OUT ACEG", routing(&buf, 0, 0, 0, false));
    try std.testing.expectEqualStrings("B>A D>C F>E OUT ACE", routing(&buf, 0, 0, 0, true));
    try std.testing.expectEqualStrings("BH>A D>C F>E H>G OUT ACEG", routing(&buf, 0, 8, 0, false));
    for (0..graphs.len) |i| for (0..9) |dest| try std.testing.expect(routing(&buf, i, 1, dest, false).len < buf.len);
}

test "Helix F8 signed counters, quarter ROM and converter gain ranges" {
    var u: Unit = .{};
    for (0..5000) |_| _ = u.advance(0.001);
    for (0..5000) |_| _ = u.advance(-0.001);
    try std.testing.expectEqual(@as(u32, 0), u.phase);
    for (0..1024) |i| {
        const p = (@as(f32, @floatFromInt(i)) + 0.5) / 1024;
        const y = chipSine(p, 0.73);
        try std.testing.expectApproxEqAbs(0.73 * @sin(std.math.tau * p), y, 0.003);
        try std.testing.expectApproxEqAbs(y, convert(y), 0.00025);
    }
    try std.testing.expectEqual(@as(f32, 0), chipSine(0.125, 0));
}

test "Helix F8 each graph carries A and every engine renders at rate and control limits" {
    var p = probe();
    p[16] = 100;
    p[15] = 100;
    p[14] = 37;
    p[35] = 100;
    p[58] = 1;
    p[59] = 7;
    for (graphs, 0..) |g, i| {
        try std.testing.expect(g.out & 1 == 1);
        for (graphs[0..i]) |prev| try std.testing.expect(!std.meta.eql(prev, g));
        p[12] = @floatFromInt(i);
        p[13] = @floatFromInt((i + 3) % graphs.len);
        p[17] = @floatFromInt(i % 8);
        for (0..8) |engine| {
            p[2] = @floatFromInt(engine);
            const sr = ([_]f32{ 16000, 44100, 48000, 192000 })[i % 4];
            var v: Voice = .{};
            var plan: Plan = undefined;
            plan.set(&p, sr);
            var pow: f32 = 0;
            for (0..384) |n| {
                const a = v.tick(&plan, &p, sr, 220, 6600, 0.5, 0.5, n == 0, n < 320, 1, 1);
                try std.testing.expect(@abs(a) <= 0.79);
                pow += a * a;
            }
            errdefer std.debug.print("graph={d}, engine={d}, power={d}\n", .{ i, engine, pow });
            try std.testing.expect(pow > 0.0001);
        }
    }
}

test "Helix F8 fixed frequency tuning, morph endpoints, feedback and patch routing" {
    var p = probe();
    p[18] = -440;
    p[16] = 0;
    p[15] = 0;
    p[13] = 31;
    p[14] = 100;
    var plan: Plan = undefined;
    plan.set(&p, 48000);
    var v: Voice = .{};
    for (0..1200) |_| _ = v.render(&plan, 110, 0);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), @as(f32, @floatFromInt(v.units[0].phase)) / 4294967296, 0.00001);
    try std.testing.expectEqual(@as(f32, 1), plan.op[1].carrier);
    p[14] = 0;
    p[58] = 1;
    p[59] = 7;
    plan.set(&p, 48000);
    try std.testing.expectEqual(@as(f32, 0), plan.op[1].carrier);
    try std.testing.expect(plan.a.from[7] & 1 != 0 and plan.b.from[7] & 1 != 0);
    p[58] = 2;
    p[59] = 8;
    plan.set(&p, 48000);
    try std.testing.expectEqual(@as(f32, 1), plan.op[1].carrier);
    p[2] = 1;
    plan.set(&p, 48000);
    try std.testing.expectEqual(@as(usize, 6), plan.count);
    for (plan.a.from) |bits| try std.testing.expect(bits & 0xc0 == 0);
}
