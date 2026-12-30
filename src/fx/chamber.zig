//! Echo Chamber: a physical studio acoustic echo chamber, after Capitol, Abbey
//! Road and Gold Star. Sound drives a vintage horn speaker with transformer
//! saturation into a plaster-and-tile room, producing geometric early
//! reflections from physical room dimensions and microphone distance, followed
//! by an 8-mode Hadamard diffuse field with wall and atmospheric air
//! absorption and a tube mic-preamp return.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const Chamber = @This();

const Room = struct {
    name: []const u8,
    /// Physical room dimensions in meters (L, W, H).
    dims: [3]f32,
    /// Base wall reflectivity (higher = harder tile/concrete).
    tile: f32,
    /// Horn speaker midrange presence resonance in Hz.
    horn_hz: f32,
};

pub const rooms = [_]Room{
    .{ .name = "Capitol", .dims = .{ 8.4, 5.8, 3.6 }, .tile = 0.96, .horn_hz = 1650 },
    .{ .name = "Abbey", .dims = .{ 6.7, 4.9, 3.4 }, .tile = 0.93, .horn_hz = 1950 },
    .{ .name = "Gold Star", .dims = .{ 5.5, 4.1, 3.1 }, .tile = 0.91, .horn_hz = 1400 },
    .{ .name = "Stairwell", .dims = .{ 4.2, 3.8, 9.5 }, .tile = 0.98, .horn_hz = 1200 },
};

const room_names = blk: {
    var a: [rooms.len][]const u8 = undefined;
    for (&a, rooms) |*x, r| x.* = r.name;
    break :blk a;
};

const speed_of_sound: f32 = 343.0;
const lines = 8;
const early_taps = 6;
/// Max delay per FDN line (~130 ms at 192 kHz, >500 ms at 48 kHz).
const line_cap = 16384;
const line_mask = line_cap - 1;
/// Smallest line for the PRE DELAY and the early reflections (170 ms at 48 kHz). `init` doubles
/// it for higher rates.
const min_early_cap = 8192;
/// Longest PRE DELAY of the knob plus the longest way of a reflection (47 ms), in seconds.
const max_early_s = 0.17;

/// Mutually prime base lengths (in samples at 48 kHz) scaled by room volume.
const base_primes = [lines]f32{ 1103, 1307, 1523, 1747, 1987, 2239, 2503, 2791 };

pub const info = Info{
    .name = "Echo Chamber",
    .what = "Acoustic tile chamber",
    .words = "reverb chamber room capitol abbey road gold star vintage acoustic speaker mic tile",
    .cv = "Decay",
    .mix = 30,
    .params = &.{
        d.choice("ROOM", &room_names, 0),
        d.curved("DECAY MS", 300, 6000, 1800),
        d.knob("DISTANCE", 55),
        d.knob("DAMP", 40),
        d.knob("SPEAKER", 50),
        d.knob("DRIVE", 25),
        d.range("PRE DELAY", 0, 120, 14),
        d.curved("LOW CUT", 20, 600, 110),
        d.knob("WIDTH", 80),
    },
};

bufs: [lines][]f32,
early: []Pair,
heads: [lines]usize = @splat(0),
early_head: usize = 0,
damp_lp: [lines]f32 = @splat(0),
air_lp: [lines]f32 = @splat(0),
lengths: [lines]f32 = base_primes,
/// Loop gain of each line for the decay in `gains_for`. Worked out again when that changes.
gains: [lines]f32 = @splat(0.8),
gains_for: f32 = -1,
/// The last CV and its factor, which is only worked out when the CV moves.
cv_seen: f32 = 0,
cv_gain: f32 = 1,
dc_coeff: f32 = 0,
early_delays: [early_taps]usize = @splat(64),
early_gains: [early_taps]f32 = @splat(0.2),
rate: f32,
room: usize = 0,
decay_s: f32 = 1.8,
distance: f32 = 0.55,
damp_coeff: f32 = 0.3,
air_coeff: f32 = 0.2,
speaker_amt: f32 = 0.5,
drive: f32 = 1.0,
predelay: usize = 0,
width: f32 = 0.8,
lfo_phase: f32 = 0,
/// The second drift has its own phase, 1.31 times as fast, so that it never jumps.
lfo_phase_b: f32 = 0,
lfo_inc: f32 = 0,
lfo_inc_b: f32 = 0,
/// How far the drifts move the lines: 3.5 samples at 48 kHz, the same time at any rate.
mod_depth: f32 = 3.5,
send_hp: d.Svf = .{},
send_hp_s: d.Svf.Setup = .{},
horn_lp: d.Svf = .{},
horn_lp_s: d.Svf.Setup = .{},
horn_pk: d.Svf = .{},
horn_pk_s: d.Svf.Setup = .{},
dc: Pair = both(0),

pub fn init(alloc: std.mem.Allocator, rate: f32) !Chamber {
    var bufs: [lines][]f32 = undefined;
    var made: usize = 0;
    errdefer for (bufs[0..made]) |b| alloc.free(b);
    for (&bufs) |*b| {
        b.* = try alloc.alloc(f32, line_cap);
        @memset(b.*, 0);
        made += 1;
    }
    const early_cap = @max(min_early_cap, try std.math.ceilPowerOfTwo(usize, @as(usize, @intFromFloat(@ceil(max_early_s * rate))) + 16));
    const early = try alloc.alloc(Pair, early_cap);
    @memset(early, both(0));
    return .{ .bufs = bufs, .early = early, .rate = rate };
}

pub fn deinit(s: *Chamber, alloc: std.mem.Allocator) void {
    for (s.bufs) |b| alloc.free(b);
    alloc.free(s.early);
}

pub fn begin(s: *Chamber, p: Reader(info.params), c: *const Clock) void {
    s.rate = c.rate;
    s.room = p.pick("ROOM");
    const r = rooms[s.room];
    s.decay_s = p.get("DECAY MS") / 1000.0;
    s.distance = p.part("DISTANCE");
    const damp = p.part("DAMP");
    s.speaker_amt = p.part("SPEAKER");
    s.drive = 0.7 + 3.0 * p.part("DRIVE");
    s.predelay = @min(s.early.len - 64, @as(usize, @intFromFloat(@round(p.get("PRE DELAY") * 0.001 * c.rate))));
    s.width = p.part("WIDTH");

    // Scale physical room-mode FDN lengths by cube-root of room volume ratio.
    const vol = r.dims[0] * r.dims[1] * r.dims[2];
    const scale = std.math.cbrt(vol / 175.0) * (c.rate / 48000.0);
    for (&s.lengths, base_primes) |*len, prime| {
        len.* = std.math.clamp(prime * scale, 64.0, @as(f32, line_cap - 64));
    }

    // Geometric early reflections from the 6 room surfaces (2 walls, 2 ends, floor, ceiling).
    const paths = [early_taps]f32{
        r.dims[2] * 0.65,
        r.dims[1] * 0.78,
        r.dims[0] * 0.58 + r.dims[1] * 0.35,
        r.dims[0] * 0.92,
        r.dims[1] * 1.15 + r.dims[2] * 0.45,
        r.dims[0] * 1.10 + r.dims[2] * 0.75,
    };
    for (&s.early_delays, &s.early_gains, paths, 0..) |*del, *g, meters, idx| {
        const dist = meters * (0.65 + 0.70 * s.distance);
        const frames: usize = @intFromFloat(@round(dist / speed_of_sound * c.rate));
        del.* = @min(s.early.len - 16, @max(16, s.predelay + frames));
        g.* = r.tile * (0.55 / (1.0 + 0.14 * dist)) * (if (idx % 2 == 0) @as(f32, 1.0) else -1.0);
    }

    // Wall damping (tile/plaster) and atmospheric high-frequency absorption.
    const wall_hz = 1600.0 + (1.0 - damp) * (1.0 - damp) * 11000.0 * r.tile;
    s.damp_coeff = 1.0 - @exp(-std.math.tau * @min(0.45 * c.rate, wall_hz) / c.rate);
    const air_hz = 4500.0 + (1.0 - s.distance) * 9000.0;
    s.air_coeff = 1.0 - @exp(-std.math.tau * @min(0.45 * c.rate, air_hz) / c.rate);

    // Vintage Altec-style horn speaker send shaping.
    s.send_hp_s = .init(.high, p.get("LOW CUT"), 0.7, 0, c.rate);
    s.horn_lp_s = .init(.low, @min(0.44 * c.rate, 5800.0 + (1.0 - s.speaker_amt) * 10000.0), 0.75, 0, c.rate);
    s.horn_pk_s = .init(.bell, r.horn_hz, 1.35, 3.8 * s.speaker_amt, c.rate);
    s.gains_for = -1;
    s.dc_coeff = d.corner(10, c.rate);
    s.lfo_inc = 0.37 / c.rate;
    s.lfo_inc_b = 0.37 * 1.31 / c.rate;
    s.mod_depth = 3.5 * c.rate / 48000.0;
}

/// Loop gain of each line, so that the tail falls by 60 dB in `decay` seconds.
fn setGains(s: *Chamber, decay: f32) void {
    s.gains_for = decay;
    for (&s.gains, s.lengths) |*g, len| g.* = @exp(-6.907755 * (len / (decay * s.rate)));
}

inline fn tubeSat(x: f32) f32 {
    const u = std.math.clamp(x, -3.0, 3.0);
    return u * (27.0 + u * u) / (27.0 + 9.0 * u * u);
}

/// The two slow drifts of the line lengths for the next frame, in samples.
fn drifts(s: *Chamber) [2]f32 {
    s.lfo_phase += s.lfo_inc;
    if (s.lfo_phase >= 1.0) s.lfo_phase -= 1.0;
    s.lfo_phase_b += s.lfo_inc_b;
    if (s.lfo_phase_b >= 1.0) s.lfo_phase_b -= 1.0;
    return .{ @sin(std.math.tau * s.lfo_phase) * s.mod_depth, @cos(std.math.tau * s.lfo_phase_b) * s.mod_depth };
}

fn readLine(buf: []const f32, head: usize, delay: f32) f32 {
    const d0: usize = @intFromFloat(@floor(delay));
    const f = delay - @as(f32, @floatFromInt(d0));
    const idx_a = (head + line_cap - d0) & line_mask;
    const idx_b = (head + line_cap - d0 - 1) & line_mask;
    return buf[idx_a] + (buf[idx_b] - buf[idx_a]) * f;
}

pub fn tick(s: *Chamber, in: Pair, _: Pair, cv: f32) Pair {
    // 1. Send stage: low-cut, Altec horn speaker presence, and transformer/speaker drive.
    const clean_in = s.send_hp.tick(&s.send_hp_s, in);
    const horned = s.horn_lp.tick(&s.horn_lp_s, s.horn_pk.tick(&s.horn_pk_s, clean_in));
    const speaker = clean_in + (horned - clean_in) * both(s.speaker_amt);
    const driven: Pair = .{ tubeSat(speaker[0] * s.drive) / @max(0.7, s.drive * 0.72), tubeSat(speaker[1] * s.drive) / @max(0.7, s.drive * 0.72) };

    // 2. Geometric early reflections from physical room surfaces.
    const early_cap = s.early.len;
    const early_mask = early_cap - 1;
    s.early[s.early_head] = driven;
    var er = both(0);
    for (s.early_delays, s.early_gains, 0..) |del, g, k| {
        const tap = s.early[(s.early_head + early_cap - del) & early_mask];
        const side: Pair = if (k % 2 == 0) .{ 1.0, 1.0 - 0.55 * s.width } else .{ 1.0 - 0.55 * s.width, 1.0 };
        er += tap * both(g) * side;
    }
    // The PRE DELAY holds back the tail as well: the chamber is driven with what the line gives after it.
    const sent = s.early[(s.early_head + early_cap - s.predelay) & early_mask];
    s.early_head = (s.early_head + 1) & early_mask;

    // 3. 8-mode Hadamard diffuse chamber tail with wall + atmospheric air absorption.
    if (cv != s.cv_seen) {
        s.cv_seen = cv;
        s.cv_gain = @exp2(cv);
    }
    const decay = std.math.clamp(s.decay_s * s.cv_gain, 0.15, 10.0);
    if (decay != s.gains_for) s.setGains(decay);
    const mod_a, const mod_b = s.drifts();

    var tapped: [lines]f32 = undefined;
    for (0..lines) |k| {
        const drift = if (k % 2 == 0) mod_a else mod_b;
        const len = s.lengths[k] + drift;
        const raw = readLine(s.bufs[k], s.heads[k], len) * s.gains[k];
        s.damp_lp[k] += (raw - s.damp_lp[k]) * s.damp_coeff;
        s.air_lp[k] += (s.damp_lp[k] - s.air_lp[k]) * s.air_coeff;
        tapped[k] = s.air_lp[k];
    }

    // Normalized 8x8 Walsh-Hadamard mixing matrix (lossless energy-preserving diffusion).
    var h = tapped;
    inline for (.{ 1, 2, 4 }) |stride| {
        var i: usize = 0;
        while (i < lines) : (i += stride * 2) {
            for (0..stride) |j| {
                const a = h[i + j];
                const b = h[i + j + stride];
                h[i + j] = a + b;
                h[i + j + stride] = a - b;
            }
        }
    }
    const norm: f32 = 1.0 / @sqrt(@as(f32, lines));
    const feed = (sent[0] + sent[1]) * 0.5;
    for (0..lines) |k| {
        const sign: f32 = if (k % 2 == 0) 1.0 else -1.0;
        const side_in = if (k % 2 == 0) sent[0] else sent[1];
        const excite = if (k < 4) side_in * 0.35 else feed * 0.30 * sign;
        s.bufs[k][s.heads[k]] = tubeSat(h[k] * norm + excite);
        s.heads[k] = (s.heads[k] + 1) & line_mask;
    }

    // Dual spaced U47/ribbon return mics: distance blends early reflections vs. diffuse tail.
    var late_l: f32 = 0;
    var late_r: f32 = 0;
    for (0..lines) |k| {
        const v = tapped[k];
        if (k % 2 == 0) late_l += v else late_r += v;
    }
    const late: Pair = .{ late_l * 0.42, late_r * 0.42 };
    const mid = both(0.5 * (late[0] + late[1]));
    const wide_late = mid + (late - mid) * both(s.width);
    const out = er * both(1.0 - 0.55 * s.distance) + wide_late * both(0.45 + 0.55 * s.distance);
    s.dc += (out - s.dc) * both(s.dc_coeff);
    return out - s.dc;
}

const testing = std.testing;
test "Echo Chamber models all four rooms with bounded smooth decay" {
    const alloc = testing.allocator;
    const rate: f32 = 48000;
    for (0..rooms.len) |room_idx| {
        var s = try Chamber.init(alloc, rate);
        defer s.deinit(alloc);
        var vals: [info.params.len]f32 = undefined;
        for (info.params, &vals) |param, *v| v.* = @floatFromInt(param.initial);
        vals[0] = @floatFromInt(room_idx);
        vals[1] = 800; // 800 ms decay
        const clock = Clock{ .rate = rate, .tempo = 120, .playing = true, .frames = 64 };
        s.begin(.{ .v = &vals }, &clock);

        var early_energy: f32 = 0;
        var late_energy: f32 = 0;
        for (0..24000) |i| {
            const x: Pair = if (i < 32) both(0.8) else both(0);
            const y = s.tick(x, both(0), 0);
            try testing.expect(std.math.isFinite(y[0]) and std.math.isFinite(y[1]));
            try testing.expect(@abs(y[0]) < 4.0 and @abs(y[1]) < 4.0);
            if (i >= 500 and i < 4000) early_energy += y[0] * y[0] + y[1] * y[1];
            if (i >= 18000) late_energy += y[0] * y[0] + y[1] * y[1];
        }
        try testing.expect(early_energy > 0.1);
        try testing.expect(late_energy > 1e-4 and late_energy < early_energy);
    }
}

test "Echo Chamber drifts without a jump" {
    const alloc = testing.allocator;
    for ([_]f32{ 48000, 96000 }) |rate| {
        var s = try Chamber.init(alloc, rate);
        defer s.deinit(alloc);
        var vals: [info.params.len]f32 = undefined;
        for (info.params, &vals) |param, *v| v.* = @floatFromInt(param.initial);
        const clock = Clock{ .rate = rate, .tempo = 120, .playing = true, .frames = 64 };
        s.begin(.{ .v = &vals }, &clock);
        // Seven seconds hold two turns of the first drift (2.7 s each) and three of the second.
        // The steepest that a sine of 3.5 samples at 48 kHz and 0.48 Hz gets is 0.0002 samples per frame.
        var last = s.drifts();
        var most: [2]f32 = .{ 0, 0 };
        var steepest: f32 = 0;
        for (0..@intFromFloat(7 * rate)) |_| {
            const now = s.drifts();
            for (now, last, &most) |a, b, *m| {
                steepest = @max(steepest, @abs(a - b));
                m.* = @max(m.*, @abs(a));
            }
            last = now;
        }
        errdefer std.debug.print("rate {d}: steepest {d}, farthest {any}\n", .{ rate, steepest, most });
        try testing.expect(steepest < 0.0005);
        // Both swing as far in time at every rate: 3.5 samples at 48 kHz.
        for (most) |m| try testing.expectApproxEqAbs(3.5 * rate / 48000.0, m, 0.01);
    }
}

test "Echo Chamber holds back all of its sound by the PRE DELAY, at any rate" {
    const alloc = testing.allocator;
    for ([_]f32{ 48000, 192000 }) |rate| {
        var s = try Chamber.init(alloc, rate);
        defer s.deinit(alloc);
        var vals: [info.params.len]f32 = undefined;
        for (info.params, &vals) |param, *v| v.* = @floatFromInt(param.initial);
        vals[6] = 120; // Longest pre-delay: 120 ms
        const clock = Clock{ .rate = rate, .tempo = 120, .playing = true, .frames = 64 };
        s.begin(.{ .v = &vals }, &clock);
        const wait: usize = @intFromFloat(0.12 * rate);
        try testing.expectEqual(wait, s.predelay);
        // No reflection is cut short by the end of its line.
        for (s.early_delays) |del| try testing.expect(del > wait and del < s.early.len - 16);

        // A click: nothing comes back before 120 ms, neither a reflection nor the tail.
        // The first reflection follows 7 ms later.
        var before: f32 = 0;
        var after: f32 = 0;
        for (0..wait + @as(usize, @intFromFloat(0.02 * rate))) |i| {
            const y = s.tick(if (i == 0) both(0.8) else both(0), both(0), 0);
            const loud = @max(@abs(y[0]), @abs(y[1]));
            if (i < wait) before = @max(before, loud) else after = @max(after, loud);
        }
        errdefer std.debug.print("rate {d}: {e} before, {e} after\n", .{ rate, before, after });
        try testing.expect(before < 1e-9);
        try testing.expect(after > 1e-3);
    }
}
