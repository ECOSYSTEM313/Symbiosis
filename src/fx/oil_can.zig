//! Oil Can: an electrostatic dielectric-oil drum delay, after the Tel-Ray and
//! Morley units. Sound charges a film of conductive oil on a rotating aluminum
//! disc through a write brush. As the disc turns past two offset read pickups,
//! the stored charge leaks exponentially and diffuses slightly across adjacent
//! oil cells, producing dark, watery repeats and eccentric belt-driven vibrato.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const OilCan = @This();
const tau = std.math.tau;

pub const Mode = enum {
    echo,
    swell,
    vibrato,
    both_heads,
    pub const names = [_][]const u8{ "Echo", "Swell", "Vibrato", "Dual" };
};

/// Angular cells around the 360-degree rotating aluminum drum.
const cells = 4096;
const cell_mask = cells - 1;

pub const info = Info{
    .name = "Oil Can",
    .what = "Oil-can drum delay",
    .words = "delay echo oil can tel-ray morley fender electrostatic vibrato vintage drum analog",
    .cv = "Speed",
    .mix = 40,
    .params = &.{
        d.choice("MODE", &Mode.names, 1),
        d.choice("SYNC", &d.sync_names, 0),
        d.curved("TIME MS", 40, 600, 185),
        d.range("FEEDBACK", 0, 115, 52),
        d.knob("VISCOSITY", 45),
        d.knob("WOBBLE", 35),
        d.knob("DRIVE", 30),
        d.knob("TONE", 55),
        d.knob("SPREAD", 60),
    },
};

drum: []Pair,
rate: f32,
angle: f64 = 0,
last_cell: usize = 0,
speed: f32 = -1,
goal: f32 = 1,
inertia: f32 = 0.01,
feedback: f32 = 0.5,
viscosity: f32 = 0.45,
wobble: f32 = 0.35,
drive: f32 = 1.5,
spread: f32 = 0.6,
mode: Mode = .swell,
belt_phase: f64 = 0,
flutter_phase: f64 = 0,
pre_lp: d.Svf = .{},
pre_setup: d.Svf.Setup = .{},
post_lp: d.Svf = .{},
post_setup: d.Svf.Setup = .{},
hp: d.Svf = .{},
hp_setup: d.Svf.Setup = .{},
fb_state: Pair = both(0),
/// What the brush wrote in the frame before, for the cells between two frames.
last_driven: Pair = both(0),
/// The last CV and its factor, which is only worked out when the CV moves.
cv_seen: f32 = 0,
cv_gain: f32 = 1,

pub fn init(alloc: std.mem.Allocator, rate: f32) !OilCan {
    const drum = try alloc.alloc(Pair, cells);
    @memset(drum, both(0));
    return .{ .drum = drum, .rate = rate };
}

pub fn deinit(s: *OilCan, alloc: std.mem.Allocator) void {
    alloc.free(s.drum);
}

pub fn begin(s: *OilCan, p: Reader(info.params), c: *const Clock) void {
    s.rate = c.rate;
    s.mode = @fromBackingInt(@intCast(p.pick("MODE")));
    const sync = p.pick("SYNC");
    var seconds = if (sync == 0) p.get("TIME MS") / 1000.0 else d.lengths[sync - 1] * 60.0 / c.tempo;
    // A tempo of 0 gives an endless time, which no halving would ever bring down.
    if (!std.math.isFinite(seconds)) seconds = 0.6;
    while (seconds > 0.6) seconds /= 2.0;
    seconds = std.math.clamp(seconds, 0.04, 0.6);
    // In Echo/Dual modes the primary pickup sits half a revolution behind the
    // write brush, so one full drum revolution takes 2 * seconds.
    const rev_seconds = if (s.mode == .vibrato) seconds * 0.5 else seconds * 2.0;
    s.goal = @floatCast(@as(f64, cells) / (rev_seconds * c.rate));
    if (s.speed < 0) s.speed = s.goal;
    s.inertia = d.reach(120, c.rate);
    s.feedback = p.part("FEEDBACK");
    s.viscosity = p.part("VISCOSITY");
    const wob = p.part("WOBBLE");
    s.wobble = wob * wob;
    s.drive = 0.6 + 3.8 * p.part("DRIVE");
    s.spread = p.part("SPREAD");
    const tone = p.part("TONE");
    const cut = 700.0 + 4800.0 * tone * tone;
    s.pre_setup = .init(.low, @min(0.42 * c.rate, cut * 1.4), 0.72, 0, c.rate);
    s.post_setup = .init(.low, @min(0.42 * c.rate, cut), 0.85, 0, c.rate);
    s.hp_setup = .init(.high, 65.0, 0.7, 0, c.rate);
}

inline fn brushDrive(x: Pair, drive: f32) Pair {
    // Asymmetric high-voltage electrostatic write-brush saturation.
    const u = x * both(drive) + both(0.08);
    const num = u * (both(27.0) + u * u);
    const den = both(27.0) + both(9.0) * u * u;
    return num / den - both(0.08);
}

fn readAngle(s: *const OilCan, pos: f64) Pair {
    const wrapped = @mod(pos, @as(f64, cells));
    const idx_a: usize = @intFromFloat(@floor(wrapped));
    const idx_b = (idx_a + 1) & cell_mask;
    const f: f32 = @floatCast(wrapped - @floor(wrapped));
    return s.drum[idx_a] + (s.drum[idx_b] - s.drum[idx_a]) * both(f);
}

pub fn tick(s: *OilCan, in: Pair, _: Pair, cv: f32) Pair {
    if (cv != s.cv_seen) {
        s.cv_seen = cv;
        s.cv_gain = @exp2(cv);
    }
    const goal = std.math.clamp(s.goal * s.cv_gain, 0.05, 8.0);
    s.speed += (goal - s.speed) * s.inertia;

    // Eccentric aluminum disc wobble (1x & 2x shaft rate) plus rubber belt flutter.
    const rev_inc = @as(f64, s.speed) / @as(f64, cells);
    s.belt_phase += rev_inc;
    if (s.belt_phase >= 1.0) s.belt_phase -= 1.0;
    s.flutter_phase += rev_inc * 3.17;
    if (s.flutter_phase >= 1.0) s.flutter_phase -= 1.0;
    // With WOBBLE at 0 the disc runs true, and the three sines are not needed.
    var sway: f64 = 0;
    if (s.wobble != 0) {
        const ecc = 0.018 * @sin(tau * s.belt_phase) + 0.007 * @sin(2.0 * tau * s.belt_phase + 0.6);
        const belt = 0.005 * @sin(tau * s.flutter_phase);
        sway = @as(f64, s.wobble) * (ecc + belt);
    }
    const step = @max(0.01, @as(f64, s.speed) * (1.0 + sway));

    // Write brush charges the oil film with input + fed-back pickup signal.
    // What was read goes round at its own level, however hard the brush is driven.
    const driven = brushDrive(s.pre_lp.tick(&s.pre_setup, in + s.fb_state * both(s.feedback / s.drive)), s.drive);
    const next_angle = @mod(s.angle + step, @as(f64, cells));
    const cell: usize = @intFromFloat(@floor(next_angle));

    // Diffuse & leak dielectric charge as the brush sweeps into a new angular cell.
    // A fast drum passes several cells in one frame. The brush writes each of them, with the
    // input on its way from the last frame to this one. A cell that it skipped would keep the
    // sound of an earlier turn.
    const crossed = (cell + cells - s.last_cell) & cell_mask;
    if (crossed > 0) {
        const leak = 1.0 - (0.04 + 0.14 * s.viscosity);
        const smear = 0.08 + 0.24 * s.viscosity;
        for (1..crossed + 1) |n| {
            const at = (s.last_cell + n) & cell_mask;
            const along = @as(f32, @floatFromInt(n)) / @as(f32, @floatFromInt(crossed));
            const charge = if (n == crossed) driven else s.last_driven + (driven - s.last_driven) * both(along);
            const prev_idx = (at + cells - 1) & cell_mask;
            const next_idx = (at + 1) & cell_mask;
            const diffused = s.drum[at] * both(1.0 - smear) + (s.drum[prev_idx] + s.drum[next_idx]) * both(0.5 * smear);
            // The brush takes away most of what is left there from the last time around. If it
            // stayed, it would add up with the feedback and never end.
            s.drum[at] = diffused * both(leak * 0.35) + charge * both(1.0 - 0.35 * s.viscosity);
        }
        s.last_cell = cell;
    } else {
        s.drum[cell] = s.drum[cell] * both(0.65) + driven * both(0.35);
    }
    s.last_driven = driven;
    s.angle = next_angle;

    // Offset capacitive read pickups around the drum.
    const main_offset: f64 = if (s.mode == .vibrato) @as(f64, cells) * 0.12 else @as(f64, cells) * 0.50;
    const swell_offset: f64 = @as(f64, cells) * 0.75;
    const p1 = s.readAngle(s.angle - main_offset);
    const p2 = s.readAngle(s.angle - swell_offset);

    const raw = switch (s.mode) {
        .echo, .vibrato => p1,
        .swell => p2 * both(0.75) + p1 * both(0.35),
        .both_heads => .{
            p1[0] * (1.0 - 0.35 * s.spread) + p2[0] * (0.45 + 0.35 * s.spread),
            p2[1] * (1.0 - 0.35 * s.spread) + p1[1] * (0.45 + 0.35 * s.spread),
        },
    };
    const shaped = s.hp.tick(&s.hp_setup, s.post_lp.tick(&s.post_setup, raw));
    s.fb_state = shaped * both(0.85);
    return shaped;
}

const testing = std.testing;
test "Oil Can produces bounded watery repeats and vibrato across all modes" {
    const alloc = testing.allocator;
    const rate: f32 = 48000;
    for (0..Mode.names.len) |mode_idx| {
        var s = try OilCan.init(alloc, rate);
        defer s.deinit(alloc);
        var vals: [info.params.len]f32 = undefined;
        for (info.params, &vals) |param, *v| v.* = @floatFromInt(param.initial);
        vals[0] = @floatFromInt(mode_idx);
        vals[2] = 60; // 60 ms
        vals[3] = 75; // 75% feedback
        const clock = Clock{ .rate = rate, .tempo = 120, .playing = true, .frames = 64 };
        s.begin(.{ .v = &vals }, &clock);

        var peak: f32 = 0;
        var tail_peak: f32 = 0;
        for (0..12000) |i| {
            const x: Pair = if (i < 64) both(@sin(@as(f32, @floatFromInt(i)) * 0.15) * 0.7) else both(0);
            const y = s.tick(x, both(0), 0);
            try testing.expect(std.math.isFinite(y[0]) and std.math.isFinite(y[1]));
            try testing.expect(@abs(y[0]) < 4.0 and @abs(y[1]) < 4.0);
            peak = @max(peak, @abs(y[0]), @abs(y[1]));
            if (i > 1200) tail_peak = @max(tail_peak, @abs(y[0]), @abs(y[1]));
        }
        try testing.expect(peak > 0.02);
        try testing.expect(tail_peak > 0.005);
    }
}

test "Oil Can writes every cell of a fast drum, and falls silent a few turns after the sound" {
    const alloc = testing.allocator;
    const rate: f32 = 48000;
    // Vibrato at its shortest time turns 4.3 cells per frame, and the Speed CV takes it to 8.
    // Echo with the same CV turns 2 cells per frame.
    for ([_]struct { Mode, f32 }{ .{ .vibrato, 0 }, .{ .vibrato, 0.9 }, .{ .echo, 0.9 } }) |v| {
        var s = try OilCan.init(alloc, rate);
        defer s.deinit(alloc);
        var vals: [info.params.len]f32 = undefined;
        for (info.params, &vals) |param, *x| x.* = @floatFromInt(param.initial);
        vals[0] = @floatFromInt(@backingInt(v[0]));
        vals[2] = 40; // 40 ms
        vals[3] = 0; // No feedback: only the drum itself remembers
        const clock = Clock{ .rate = rate, .tempo = 120, .playing = true, .frames = 64 };
        s.begin(.{ .v = &vals }, &clock);
        try testing.expect(s.goal * @exp2(v[1]) > 1.9);

        // One second of a sine, then silence. Each pass of the brush leaves a third of what was there,
        // so six turns later less than a thousandth is left. A cell that was skipped would still sound.
        const turn: usize = @intFromFloat(@as(f32, cells) / (s.goal * @exp2(v[1])));
        var loud: f64 = 0;
        var left: f64 = 0;
        for (0..48000 + 8 * turn) |i| {
            const x: f32 = if (i < 48000) 0.3 * @sin(tau * 440.0 * @as(f32, @floatFromInt(i)) / rate) else 0;
            const y = s.tick(both(x), both(0), v[1]);
            try testing.expect(std.math.isFinite(y[0]) and std.math.isFinite(y[1]));
            if (i >= 24000 and i < 48000) loud += y[0] * y[0] / 24000.0;
            if (i >= 48000 + 6 * turn) left += y[0] * y[0] / @as(f64, @floatFromInt(2 * turn));
        }
        const db = 10 * @log10(left / loud);
        errdefer std.debug.print("{t} with CV {d}: {d} dB after six turns, sine at {d}\n", .{ v[0], v[1], db, @sqrt(loud) });
        try testing.expect(@sqrt(loud) > 0.1);
        try testing.expect(db < -60.0);
    }
}

test "Oil Can synced to a tempo of 0 does not hang" {
    const alloc = testing.allocator;
    const rate: f32 = 48000;
    var s = try OilCan.init(alloc, rate);
    defer s.deinit(alloc);
    var vals: [info.params.len]f32 = undefined;
    for (info.params, &vals) |param, *v| v.* = @floatFromInt(param.initial);
    vals[1] = 9; // 1/4
    const clock = Clock{ .rate = rate, .tempo = 0, .playing = true, .frames = 64 };
    s.begin(.{ .v = &vals }, &clock);
    // The endless time becomes the longest one: 0.6 s to the pickup, 1.2 s for a turn in Swell.
    try testing.expectApproxEqRel(@as(f32, cells) / (1.2 * rate), s.goal, 1e-5);
}
