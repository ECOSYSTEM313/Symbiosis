//! Ion P8 parameter order is part of the saved patch and CV format.
//! Keep the 190 physical controls first. The editor addresses the rest by name.
const std = @import("std");
const Param = @import("module.zig").Param;
const Card = @import("ion_circuit.zig");
const Mod = @import("ion_mod.zig");
const Fx = @import("ion_fx.zig");

pub const Id = enum {
    voices,
    assign,
    spread,
    glide,
    bend,
    velocity,
    volume,
    variation,
    drift,
    drive,
    sync,
    xmod,
    noise,
    color,
    ring,
    noise_balance,
    ring_balance,
    routing,
    balance,
    macro1,
    macro2,
    chorus,
    delay,
    time,
    feedback,
    reverb,
    size,
    bass,
    treble,
};
pub const Assign = enum { poly, mono, legato, unison, rotate };
pub const assign_names = [_][]const u8{ "Poly", "Mono", "Legato", "Unison", "Rotate" };
pub const Source = enum {
    off,
    lfo1,
    lfo2,
    lfo3,
    lfo4,
    lfo5,
    amp,
    env,
    aux1,
    aux2,
    velocity,
    key,
    wheel,
    pressure,
    slide,
    timbre,
    cv1,
    cv2,
    macro1,
    macro2,
    random,
    motion_a,
    motion_b,
    motion_c,
    motion_d,
    vibrato,
    tremolo,
    key_low,
    key_high,
    card1,
    card2,
    card3,
    card4,
};
pub const sources = [_][]const u8{
    "Off",      "LFO 1",      "LFO 2",      "LFO 3",    "LFO 4",     "LFO 5",     "Amp env",   "VCF env",   "Aux 1",     "Aux 2",    "Velocity", "Key track",
    "Wheel",    "Pressure",   "Slide",      "Timbre",   "CV X",      "CV Y",      "Macro 1",   "Macro 2",   "Random",    "Motion A", "Motion B", "Motion C",
    "Motion D", "Wheel x L1", "Aux 1 x L2", "Low keys", "High keys", "Card 1 EG", "Card 2 EG", "Card 3 EG", "Card 4 EG",
};
pub const Dest = enum {
    a_cut,
    b_cut,
    a_res,
    b_res,
    pitch,
    shape,
    pan,
    level,
    xmod,
    ring,
    drive,
    balance,
    a_morph,
    b_morph,
    noise,
    drift,
    pitch1,
    pitch2,
    pitch3,
    pitch4,
    shape1,
    shape2,
    shape3,
    shape4,
    level1,
    level2,
    level3,
    level4,
    send1,
    send2,
    send3,
    send4,
    second_pitch1,
    second_pitch2,
    second_pitch3,
    second_pitch4,
    second_shape1,
    second_shape2,
    second_shape3,
    second_shape4,
    second_level1,
    second_level2,
    second_level3,
    second_level4,
    local_cut1,
    local_cut2,
    local_cut3,
    local_cut4,
    local_res1,
    local_res2,
    local_res3,
    local_res4,
    local_sweep1,
    local_sweep2,
    local_sweep3,
    local_sweep4,
};
pub const targets = [_][]const u8{
    "A cutoff", "B cutoff", "A res",    "B res",    "Pitch",    "Shape",    "Pan",      "VCA",      "X-Mod",    "Ring",     "Drive",    "Balance",  "A morph", "B morph", "Noise",  "Drift",
    "1 pitch",  "2 pitch",  "3 pitch",  "4 pitch",  "1 shape",  "2 shape",  "3 shape",  "4 shape",  "1 level",  "2 level",  "3 level",  "4 level",  "1 to B",  "2 to B",  "3 to B", "4 to B",
    "X1 pitch", "X2 pitch", "X3 pitch", "X4 pitch", "X1 shape", "X2 shape", "X3 shape", "X4 shape", "X1 level", "X2 level", "X3 level", "X4 level", "C1 cut",  "C2 cut",  "C3 cut", "C4 cut",
    "C1 res",   "C2 res",   "C3 res",   "C4 res",   "C1 sweep", "C2 sweep", "C3 sweep", "C4 sweep",
};
pub const slots = 64;
pub const base = std.enums.values(Id).len;
pub const count = route(slots);
pub fn ix(id: Id) usize {
    return @backingInt(id);
}
pub fn osc(i: usize) usize {
    return base + i * 6;
}
pub fn filter(i: usize) usize {
    return osc(4) + i * 7;
}
pub fn env(i: usize) usize {
    return filter(2) + i * 8;
}
pub fn lfo(i: usize) usize {
    return env(4) + i * 3;
}
pub fn motion(i: usize) usize {
    return lfo(5) + i * 3;
}
pub fn pair(i: usize) usize {
    return motion(4) + i * 16;
}
pub fn step(lane: usize, col: usize) usize {
    return pair(4) + (lane * 16 + col) * 2;
}
pub fn route(i: usize) usize {
    return step(4, 0) + i * 3;
}

fn choice(name: []const u8, labels: []const []const u8, initial: i32) Param {
    return .{ .name = name, .labels = labels, .max = @intCast(labels.len - 1), .initial = initial };
}
fn range(name: []const u8, lo: i32, hi: i32, init: i32) Param {
    return .{ .name = name, .min = lo, .max = hi, .initial = init };
}
fn pct(name: []const u8, init: i32) Param {
    return range(name, 0, 100, init);
}
fn bipolar(name: []const u8, init: i32) Param {
    return range(name, -100, 100, init);
}
fn log(name: []const u8, lo: i32, hi: i32, init: i32) Param {
    var spec = range(name, lo, hi, init);
    spec.log = true;
    return spec;
}
pub const params = blk: {
    @setEvalBranchQuota(300000);
    if (targets.len != std.enums.values(Dest).len or sources.len != std.enums.values(Source).len) @compileError("Ion P8 matrix labels");
    var a: [count]Param = undefined;
    const head = std.enums.EnumArray(Id, Param).init(.{
        .voices = .{ .name = "VOICES", .min = 1, .max = 8, .initial = 8, .fixed = true },
        .assign = choice("ASSIGN", &assign_names, 0),
        .spread = pct("SPREAD", 51),
        .glide = range("GLIDE", 0, 2000, 0),
        .bend = range("BEND", 0, 24, 2),
        .velocity = pct("VELOCITY", 58),
        .volume = pct("VOLUME", 76),
        .variation = pct("VARIATION", 39),
        .drift = pct("DRIFT", 26),
        .drive = pct("DRIVE", 22),
        .sync = choice("SYNC", &Card.syncs, 0),
        .xmod = pct("X-MOD", 0),
        .noise = pct("NOISE", 1),
        .color = pct("COLOR", 44),
        .ring = pct("RING", 0),
        .noise_balance = pct("NOISE TO B", 54),
        .ring_balance = pct("RING TO B", 42),
        .routing = choice("ROUTING", &.{ "Parallel", "Series" }, 0),
        .balance = pct("BALANCE", 32),
        .macro1 = pct("MACRO 1", 0),
        .macro2 = pct("MACRO 2", 0),
        .chorus = pct("CHORUS", 12),
        .delay = pct("DELAY", 0),
        .time = choice("TIME", &Fx.time_labels, 0),
        .feedback = pct("FEEDBACK", 36),
        .reverb = pct("REVERB", 12),
        .size = pct("SIZE", 51),
        .bass = range("BASS", -12, 12, 0),
        .treble = range("TREBLE", -12, 12, 0),
    });
    a[0..base].* = head.values;
    const oscillators = [4][6]i32{
        .{ 0, 0, -4, 48, 73, 24 },  .{ 1, 0, 5, 37, 58, 42 },
        .{ 2, -12, 0, 48, 54, 33 }, .{ 4, 12, 2, 60, 28, 76 },
    };
    for (oscillators, 0..) |o, i| {
        const n = std.fmt.comptimePrint("VCO {d} ", .{i + 1});
        a[osc(i)..][0..6].* = .{
            choice(n ++ "WAVE", &Card.waves, o[0]), range(n ++ "TUNE", -36, 36, o[1]),
            bipolar(n ++ "FINE", o[2]),             pct(n ++ "SHAPE", o[3]),
            pct(n ++ "LEVEL", o[4]),                pct(n ++ "TO B", o[5]),
        };
    }
    for ("AB", 0..) |letter, i| {
        const n = std.fmt.comptimePrint("{c} ", .{letter});
        a[filter(i)..][0..7].* = .{
            choice(n ++ "MODEL", &Card.filters, if (i == 0) 0 else 2),
            log(n ++ "CUTOFF", 20, 20000, if (i == 0) 1280 else 3120),
            pct(n ++ "RES", if (i == 0) 23 else 14),
            pct(n ++ "DRIVE", 24),
            pct(n ++ "MORPH", 40),
            bipolar(n ++ "ENV", if (i == 0) 38 else 20),
            bipolar(n ++ "KEY", 38),
        };
    }
    for ([_][]const u8{ "AMP ", "VCF ", "AUX 1 ", "AUX 2 " }, 0..) |n, i| {
        a[env(i)..][0..8].* = .{
            range(n ++ "DELAY", 0, 5000, 0),             log(n ++ "ATTACK", 1, 10000, ([_]i32{ 7, 14, 220, 820 })[i]),
            range(n ++ "HOLD", 0, 5000, 0),              log(n ++ "DECAY", 1, 10000, if (i == 0) 630 else 470),
            pct(n ++ "SUSTAIN", if (i == 0) 72 else 26), log(n ++ "RELEASE", 1, 15000, if (i == 0) 370 else 540),
            bipolar(n ++ "CURVE", 45),                   choice(n ++ "LOOP", &.{ "Off", "On" }, 0),
        };
    }
    for (0..5) |i| {
        const n = std.fmt.comptimePrint("LFO {d} ", .{i + 1});
        a[lfo(i)..][0..3].* = .{
            choice(n ++ "WAVE", &Mod.shapes, @intCast(i)), log(n ++ "HZ", 1, 4000, ([_]i32{ 522, 38, 170, 85, 337 })[i]),
            choice(n ++ "SYNC", &Mod.sync_labels, 0),
        };
        a[lfo(i) + 1].digits = 2;
    }
    for ("ABCD", 0..) |letter, i| {
        const n = std.fmt.comptimePrint("LANE {c} ", .{letter});
        a[motion(i)..][0..3].* = .{
            range(n ++ "LENGTH", 1, 16, 16), choice(n ++ "RATE", &Mod.motion_labels, 3), pct(n ++ "CHANCE", 100),
        };
        for (0..16) |j| {
            const name = std.fmt.comptimePrint("{s}{d:0>2}", .{ n, j + 1 });
            a[step(i, j)] = bipolar(name, 0);
            a[step(i, j) + 1] = pct(name ++ " PROB", 100);
        }
    }
    for (0..4) |i| {
        const n = std.fmt.comptimePrint("CARD {d} ", .{i + 1});
        a[pair(i)..][0..16].* = .{
            choice(n ++ "WAVE", &Card.pair_waves, ([_]i32{ 1, 0, 2, 3 })[i]),
            range(n ++ "TUNE", -36, 36, 0),
            bipolar(n ++ "FINE", ([_]i32{ 10, -11, 6, -8 })[i]),
            pct(n ++ "SHAPE", ([_]i32{ 57, 39, 66, 28 })[i]),
            pct(n ++ "LEVEL", ([_]i32{ 42, 34, 31, 25 })[i]),
            choice(n ++ "SYNC", &.{ "Off", "Sync" }, 0),
            choice(n ++ "MODE", &Card.pair_modes, 1),
            log(n ++ "CUTOFF", 20, 20000, ([_]i32{ 4400, 2750, 3200, 6800 })[i]),
            pct(n ++ "RES", 18),
            pct(n ++ "SWEEP", ([_]i32{ 0, 17, 0, 41 })[i]),
            bipolar(n ++ "ENV", 24),
            log(n ++ "ATTACK", 1, 10000, ([_]i32{ 3, 19, 6, 54 })[i]),
            log(n ++ "DECAY", 1, 10000, ([_]i32{ 340, 580, 450, 220 })[i]),
            pct(n ++ "SUSTAIN", 72),
            log(n ++ "RELEASE", 1, 15000, 540),
            pct(n ++ "VCA", 37),
        };
    }
    for (0..slots) |i| {
        const n = std.fmt.comptimePrint("MOD {d} ", .{i + 1});
        const from: Source, const to: Dest, const depth: i32 = switch (i) {
            0 => .{ .lfo2, .shape2, 16 },
            1 => .{ .velocity, .a_cut, 12 },
            2 => .{ .macro1, .a_cut, 45 },
            3 => .{ .macro2, .xmod, 23 },
            4 => .{ .pressure, .b_cut, 40 },
            5 => .{ .vibrato, .pitch, 2 },
            6 => .{ .motion_a, .a_cut, 40 },
            7 => .{ .motion_b, .pan, 52 },
            8 => .{ .motion_c, .shape, 32 },
            9 => .{ .motion_d, .ring, 50 },
            else => .{ .off, .a_cut, 0 },
        };
        a[route(i)..][0..3].* = .{
            choice(n ++ "FROM", &sources, @backingInt(from)), choice(n ++ "TO", &targets, @backingInt(to)), bipolar(n ++ "DEPTH", depth),
        };
    }
    for (a[pair(4)..]) |*p| p.hidden = true;
    break :blk a;
};
