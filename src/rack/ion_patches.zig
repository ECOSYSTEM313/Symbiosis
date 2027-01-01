//! Original Ion P8 programs. Every program is complete, including unused
//! matrix rows and per-step probabilities. A named preset can be recalled
//! after arbitrary edits without inheriting any hidden motion.
const std = @import("std");
const Module = @import("module.zig");
const P = @import("ion_params.zig");
pub const names = [_][]const u8{
    "Blue Current", "Copper Stack",  "Split Brass",   "Relay Four",
    "Underpass",    "Arc Sync",      "Cold Junction", "Pulse Choir",
    "Four Corners", "Lantern Glass", "Skew Lines",    "Wire Harp",
    "Relay Dub",    "Magnet Bloom",  "Carbon Drone",  "Bare Circuit",
};
pub const hints = [names.len][]const u8{
    "Wheel vibrato / M1 opens A", "Unison / M2 cross-mod",    "Strike for extra bite", "Each key changes the VCO",
    "Play legato for glide",      "M1 opens the sync sweep",  "Pressure adds ring",    "M1 widens the pulse",
    "Four independent clocks",    "Hold for a slow swell",    "Odd lengths / S&H",     "M2 bends the upper partial",
    "Short hits / dotted echo",   "M1 adds folded harmonics", "M2 opens both filters", "One dry saw / no routes",
};
const Program = struct {
    data: [P.count]i32 = undefined,
    fn put(p: *Program, i: usize, v: i32) void {
        if (v < P.params[i].min or v > P.params[i].max) @compileError("Ion P8 patch out of range " ++ P.params[i].name);
        p.data[i] = v;
    }
    fn set(p: *Program, values: anytype) void {
        for (@typeInfo(@TypeOf(values)).@"struct".field_names) |name| p.put(P.ix(@field(P.Id, name)), @field(values, name));
    }
    fn group(p: *Program, at: usize, vals: []const i32) void {
        for (vals, 0..) |v, i| p.put(at + i, v);
    }
    fn vco(p: *Program, slot: usize, wave: i32, tune: i32, fine: i32, shape: i32, amount: i32, b: i32) void {
        p.group(P.osc(slot), &.{ wave, tune, fine, shape, amount, b });
    }
    fn filter(p: *Program, slot: usize, vals: [7]i32) void {
        p.group(P.filter(slot), &vals);
    }
    fn adsr(p: *Program, slot: usize, a: i32, d: i32, s: i32, r: i32) void {
        p.group(P.env(slot) + 1, &.{ a, 0, d, s, r });
    }
    fn route(p: *Program, slot: usize, from: P.Source, to: P.Dest, amount: i32) void {
        p.group(P.route(slot), &.{ @backingInt(from), @backingInt(to), amount });
    }
    fn lane(p: *Program, n: usize, speed: i32, values: []const i32) void {
        p.group(P.motion(n), &.{ @intCast(values.len), speed, 100 });
        for (values, 0..) |v, i| p.put(P.step(n, i), v);
    }
};
const bank = blk: {
    @setEvalBranchQuota(250000);
    var all: [names.len]Program = undefined;
    for (&all) |*p| for (P.params, 0..) |param, j| {
        p.data[j] = param.initial;
    };
    // 00 is the front panel at power up.
    var p = &all[1];
    p.set(.{ .assign = 3, .voices = 6, .spread = 78, .variation = 64, .drive = 38, .volume = 61, .chorus = 7, .reverb = 17 });
    p.vco(1, 0, 0, 7, 50, 59, 46);
    p.vco(2, 1, -12, 0, 46, 38, 24);
    p.filter(0, .{ 1, 840, 38, 42, 0, 52, 26 });
    p.adsr(0, 4, 410, 66, 190);
    p = &all[2];
    p.set(.{ .velocity = 80, .drive = 36, .balance = 46, .chorus = 19, .treble = 2 });
    p.vco(1, 4, 0, 9, 62, 68, 73);
    p.vco(2, 0, -12, -1, 50, 35, 31);
    p.filter(0, .{ 0, 690, 29, 33, 22, 54, 33 });
    p.filter(1, .{ 4, 1320, 25, 21, 33, 37, 42 });
    p.adsr(1, 46, 480, 39, 280);
    p.route(10, .velocity, .b_res, 28);
    p = &all[3];
    p.set(.{ .assign = 4, .delay = 25, .reverb = 17, .spread = 62, .time = 5 });
    p.vco(0, 0, 0, -1, 43, 86, 31);
    p.vco(1, 1, 0, 0, 29, 86, 74);
    p.vco(2, 7, 0, 1, 58, 92, 20);
    p.vco(3, 8, 0, 0, 42, 80, 60);
    p.adsr(0, 3, 460, 21, 240);
    p = &all[4];
    p.set(.{ .assign = 2, .glide = 126, .drive = 57, .routing = 1, .balance = 80, .chorus = 0, .reverb = 0, .bass = 3 });
    p.vco(0, 0, -12, 0, 50, 84, 0);
    p.vco(1, 1, -12, 3, 39, 68, 10);
    p.vco(2, 3, -24, 0, 50, 57, 12);
    p.vco(3, 2, 0, 1, 50, 24, 34);
    p.filter(0, .{ 1, 370, 37, 30, 0, 56, 54 });
    p.filter(1, .{ 2, 2450, 28, 44, 0, 13, 31 });
    p.adsr(0, 3, 310, 64, 108);
    p.adsr(1, 1, 302, 11, 162);
    p = &all[5];
    p.set(.{ .assign = 1, .sync = 1, .xmod = 7, .drive = 32, .glide = 53, .delay = 19, .balance = 53 });
    p.vco(0, 0, 0, 0, 50, 39, 25);
    p.vco(1, 0, 12, 5, 50, 73, 34);
    p.vco(2, 1, 19, 0, 32, 51, 63);
    p.vco(3, 2, 24, 4, 43, 31, 50);
    p.adsr(2, 34, 650, 15, 270);
    p.route(10, .aux1, .pitch2, 95);
    p.route(11, .aux1, .pitch3, 58);
    p.route(12, .macro1, .pitch4, 86);
    p = &all[6];
    p.set(.{ .sync = 2, .ring = 38, .xmod = 13, .balance = 62, .reverb = 24, .treble = 2 });
    p.vco(0, 3, 0, 0, 42, 71, 20);
    p.vco(1, 2, 18, 5, 44, 34, 56);
    p.vco(2, 11, 12, 3, 26, 43, 72);
    p.vco(3, 3, 31, -3, 38, 28, 63);
    p.filter(1, .{ 3, 490, 23, 25, 0, 19, 82 });
    p.adsr(0, 3, 1120, 4, 570);
    p.route(4, .pressure, .ring, 52);
    p = &all[7];
    p.set(.{ .spread = 78, .variation = 53, .drift = 41, .chorus = 32, .reverb = 28, .size = 74 });
    for (0..4) |k| {
        p.vco(k, 1, if (k == 2) -12 else 0, ([4]i32{ -7, 8, 0, 2 })[k], ([4]i32{ 23, 39, 52, 74 })[k], 53, 20 + @as(i32, @intCast(k)) * 19);
        p.route(10 + k, @fromBackingInt(@intCast(@backingInt(P.Source.lfo2) + k)), @fromBackingInt(@intCast(@backingInt(P.Dest.shape1) + k)), 15);
    }
    p.put(P.lfo(4), 0);
    p.adsr(0, 270, 1150, 72, 1320);
    p.route(2, .macro1, .shape, 16);
    p = &all[8];
    p.set(.{ .sync = 2, .delay = 21, .time = 3, .feedback = 36, .reverb = 18 });
    p.vco(1, 7, 0, 9, 32, 58, 54);
    p.filter(0, .{ 0, 1020, 56, 21, 0, 15, 34 });
    p.lane(0, 3, &.{ 72, -44, 15, -65, 33, 2, -38, 21 });
    p.lane(1, 5, &.{ -80, -20, 40, 80, 20 });
    p.lane(2, 4, &.{ -50, 0, 42, 14, -31, 52, 27 });
    p.lane(3, 3, &.{ 0, 0, 62, 0, 23, 0, 86, 0, 0, 48, 0 });
    p.put(P.step(3, 6) + 1, 61);
    p = &all[9];
    p.set(.{ .variation = 21, .balance = 67, .reverb = 43, .size = 80, .chorus = 22, .delay = 15, .feedback = 32 });
    p.vco(0, 7, 0, -5, 21, 60, 21);
    p.vco(1, 7, 12, 6, 57, 46, 71);
    p.vco(2, 3, -12, 0, 50, 51, 45);
    p.vco(3, 10, 19, -3, 63, 26, 82);
    p.filter(1, .{ 5, 2350, 29, 24, 15, 20, 50 });
    p.adsr(0, 540, 1710, 67, 2250);
    p.route(10, .aux2, .b_morph, 62);
    p.route(11, .lfo2, .shape1, 28);
    p = &all[10];
    p.set(.{ .noise = 7, .color = 45, .drive = 31, .delay = 16, .reverb = 21, .balance = 56 });
    p.filter(1, .{ 4, 1500, 51, 26, 25, 32, 24 });
    p.lane(0, 3, &.{ -64, 25, 0, 37, -32, 48, -21 });
    p.lane(1, 4, &.{ -76, 0, 91, 34, -24 });
    p.lane(2, 3, &.{ -42, 54, 0 });
    p.put(P.motion(0) + 2, 78);
    p.put(P.lfo(4) + 2, 5);
    p.route(10, .lfo5, .b_cut, 29);
    p.route(11, .motion_c, .level, -50);
    p = &all[11];
    p.set(.{ .ring = 19, .balance = 53, .delay = 13, .reverb = 29, .size = 62 });
    p.vco(0, 2, 0, 3, 33, 77, 23);
    p.vco(1, 3, 19, 0, 50, 51, 30);
    p.vco(2, 7, 12, -6, 36, 48, 45);
    p.vco(3, 11, 24, 1, 41, 29, 74);
    p.adsr(0, 2, 890, 0, 720);
    p.adsr(1, 1, 240, 0, 240);
    p.route(3, .macro2, .pitch4, 100);
    p = &all[12];
    p.set(.{ .assign = 4, .delay = 43, .time = 0, .feedback = 59, .reverb = 16, .bass = 2, .chorus = 9 });
    p.vco(0, 0, 0, 0, 48, 85, 34);
    p.vco(1, 4, 0, 0, 54, 79, 63);
    p.vco(2, 6, -12, 1, 27, 74, 38);
    p.vco(3, 10, 0, -3, 38, 89, 66);
    p.adsr(0, 2, 250, 8, 146);
    p.adsr(1, 1, 133, 14, 172);
    p.filter(0, .{ 1, 560, 54, 48, 21, 60, 45 });
    p = &all[13];
    p.set(.{ .routing = 1, .balance = 79, .variation = 51, .drive = 18, .chorus = 29, .reverb = 32, .size = 78 });
    p.vco(0, 2, 0, 1, 55, 68, 15);
    p.vco(1, 8, 0, 3, 29, 53, 21);
    p.vco(2, 3, -12, 0, 52, 54, 23);
    p.vco(3, 9, 12, -7, 48, 25, 52);
    p.filter(1, .{ 5, 2340, 17, 26, 19, 16, 26 });
    p.adsr(0, 215, 1230, 72, 1640);
    p.group(P.env(2), &.{ 0, 1100, 300, 1300, 0, 920, 10, 1 });
    p.route(10, .aux1, .b_morph, 52);
    p.route(2, .macro1, .shape2, 49);
    p = &all[14];
    p.set(.{ .variation = 88, .drift = 77, .drive = 41, .noise = 5, .color = 16, .ring = 11, .balance = 46, .reverb = 35, .size = 91, .bass = 2 });
    p.vco(0, 6, -12, 0, 17, 72, 10);
    p.vco(1, 11, 0, 4, 54, 54, 50);
    p.vco(2, 1, -24, -6, 28, 62, 19);
    p.vco(3, 8, 7, 9, 27, 42, 70);
    p.filter(0, .{ 1, 438, 37, 24, 18, 15, 42 });
    p.filter(1, .{ 5, 810, 26, 39, 34, 38, 53 });
    p.adsr(0, 610, 1440, 89, 2000);
    p.route(3, .macro2, .a_cut, 51);
    p.route(10, .macro2, .b_cut, 39);
    p.route(11, .lfo2, .b_morph, 38);
    p = &all[15];
    for (1..4) |i| p.put(P.osc(i) + 4, 0);
    for (0..P.slots) |i| p.group(P.route(i), &.{ 0, 0, 0 });
    p.vco(0, 0, 0, 0, 50, 90, 0);
    p.set(.{ .spread = 0, .variation = 0, .drift = 0, .noise = 0, .drive = 0, .balance = 0, .chorus = 0, .delay = 0, .reverb = 0 });
    p.filter(0, .{ 6, 1520, 0, 0, 0, 0, 0 });
    p.adsr(0, 3, 180, 100, 50);
    // Expander settings. Each row addresses one physical pair, in order:
    // wave, interval, cents, width, level, hard sync, state, cutoff, Q, sweep,
    // envelope depth, A, D, S, R, local VCA depth.
    all[1].group(P.pair(0), &.{ 2, 0, 9, 40, 43, 0, 1, 2140, 34, 8, 48, 13, 421, 72, 240, 55 });
    all[1].group(P.pair(3), &.{ 1, -12, -12, 45, 41, 0, 1, 3400, 28, 19, 30, 28, 350, 52, 160, 90 });
    all[2].group(P.pair(1), &.{ 0, 0, -5, 50, 45, 0, 2, 1920, 29, 0, 30, 45, 500, 63, 380, 75 });
    all[2].route(11, .card2, .local_cut3, 32);
    all[3].group(P.pair(1), &.{ 2, 12, 0, 54, 41, 1, 1, 940, 41, 12, 77, 8, 225, 45, 260, 61 });
    all[3].group(P.pair(2), &.{ 1, 7, -5, 32, 37, 0, 2, 1600, 28, 0, 58, 50, 390, 29, 350, 98 });
    all[3].group(P.pair(3), &.{ 3, -12, 7, 50, 53, 0, 1, 750, 50, 45, -31, 25, 670, 59, 250, 32 });
    all[4].group(P.pair(0), &.{ 1, -12, 0, 58, 63, 0, 1, 790, 21, 0, 53, 2, 233, 55, 120, 56 });
    all[4].put(P.pair(2) + 4, 0);
    all[4].route(10, .macro1, .local_cut1, 42);
    for (0..4) |k| {
        all[5].group(P.pair(k), &.{ 2, 12, 2, 37, 41, 1, 1, 2940, 23, 8, 24, 11, 251, 68, 207, 41 });
        all[7].group(P.pair(k), &.{ 1, 0, ([4]i32{ 11, -4, 6, -8 })[k], 34, 37, 0, 1, 3100, 18, 16, 21, ([4]i32{ 70, 211, 118, 470 })[k], 700, 65, 1560, 64 });
        all[7].route(14 + k, @fromBackingInt(@intCast(@backingInt(P.Source.lfo2) + k)), @fromBackingInt(@intCast(@backingInt(P.Dest.second_shape1) + k)), -23);
        all[8].route(10 + k, @fromBackingInt(@intCast(@backingInt(P.Source.motion_a) + k)), @fromBackingInt(@intCast(@backingInt(P.Dest.local_cut1) + k)), 44);
        all[8].put(P.pair(k) + 7, 1110);
        // The last program exposes only the first primary oscillator.
        all[15].put(P.pair(k) + 4, 0);
        all[15].put(P.pair(k) + 6, 0);
        all[15].put(P.pair(k) + 15, 0);
    }
    all[5].route(13, .aux1, .second_pitch1, 91);
    all[6].group(P.pair(0), &.{ 3, 19, -8, 52, 38, 0, 1, 1800, 33, 18, 42, 1, 351, 1, 390, 100 });
    all[6].group(P.pair(2), &.{ 1, 6, 0, 23, 24, 0, 1, 3400, 42, 64, -35, 2, 199, 0, 220, 99 });
    all[9].group(P.pair(1), &.{ 3, 12, -7, 51, 44, 0, 1, 2510, 47, 46, 21, 1290, 610, 78, 2100, 99 });
    all[9].route(12, .aux2, .local_sweep2, 40);
    all[10].group(P.pair(1), &.{ 1, 12, 6, 29, 42, 0, 1, 940, 56, 47, 68, 14, 220, 56, 190, 45 });
    all[10].route(12, .motion_c, .local_sweep2, 46);
    all[11].group(P.pair(1), &.{ 3, 12, -9, 50, 52, 0, 2, 1880, 26, 20, 20, 1, 220, 0, 190, 100 });
    all[12].group(P.pair(3), &.{ 2, 7, 4, 32, 62, 0, 1, 2180, 53, 24, 36, 4, 132, 17, 208, 90 });
    all[13].group(P.pair(1), &.{ 1, -12, -6, 36, 41, 0, 1, 1320, 31, 54, 24, 890, 1020, 63, 1470, 90 });
    all[13].route(11, .aux1, .local_sweep2, 37);
    all[14].group(P.pair(2), &.{ 0, 12, -13, 50, 57, 0, 1, 442, 51, 33, 37, 1500, 900, 69, 1700, 100 });
    all[14].route(12, .lfo2, .local_cut3, 35);
    break :blk all;
};
pub fn apply(m: *Module, which: usize) void {
    if (m.kind != .ion_p8 or which >= bank.len) return;
    for (bank[which].data, 0..) |v, i| m.set(i, v);
}
pub fn match(m: *const Module) ?usize {
    const hint = m.state.ion_p8.program;
    outer: for (0..bank.len) |offset| {
        const i = (hint + offset) % bank.len;
        for (bank[i].data, 0..) |v, j| if (m.get(j) != v) continue :outer;
        return i;
    }
    return null;
}
