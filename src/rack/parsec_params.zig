//! Stable, named controls. Changing the displayed page never retargets a
//! controller, automation lane, macro or cable. The first 128 include the
//! common voice controls and twelve independent CV destinations per slot.
const std = @import("std");
const midi = @import("midi");
const Param = @import("fx").Param;
const Bus = @import("parsec_bus.zig");
const Strings = @import("parsec_strings.zig");
pub const Engine = enum(u8) { off, space, va, wavetable, string, granular, terrain, modal, fm };
pub const engines = [_][]const u8{ "Off", "3D", "VA", "Wavetable", "String", "Granular", "Terrain", "Modal", "FM" };
pub const original = [_]Engine{ .fm, .space, .va, .wavetable, .string, .modal, .granular, .terrain };
pub const keys = [_][]const u8{ "A1", "A2", "A3", "A4", "B1", "B2", "B3", "B4" };
pub const nodes = [_][]const u8{ "L", "R", "BBD", "FM", "MOD", "FX" };
pub const waves = [_][]const u8{ "Sine", "Triangle", "Ramp", "Down", "Square", "Hold", "Glide" };
pub const Dest = enum { level, pitch, pan, tone, morph, detail, aux, feedback, damping, exciter, drift, wet, filter, resonance, envelope, drive, fm };
pub const destinations = [_][]const u8{ "Level", "Pitch", "Pan", "Tone", "Morph", "Detail", "Aux", "Feedback", "Damping", "Excite", "Drift", "Wet mix", "Cutoff", "Reso", "Env mix", "Drive", "FM" };
pub const sources = blk: {
    var names: [45][]const u8 = undefined;
    names[0..11].* = .{ "None", "Velocity", "Key", "Mod wheel", "Pressure", "Timbre", "Envelope", "Random", "CV X", "CV Y", "Gate" };
    for (0..30) |i| names[11 + i] = std.fmt.comptimePrint("LFO {d}", .{i + 1});
    for (0..4) |i| names[41 + i] = std.fmt.comptimePrint("Step {d}", .{i + 1});
    break :blk names;
};
pub const Main = enum { voices, volume, blend, velocity, spread, bend, press, wheel, live, sustain, pitch, feedback, return_to, arp, env_a, env_d, env_s, env_r, env2_a, env2_d, env2_s, env2_r, env_mix, env_vel, env_key };
pub const Primary = enum { engine, level, pan, tune, fine, tone, morph, detail, aux, feedback, damping, cutoff };
pub const Extra = enum { variant, exciter, invert, wet, drone, drift, drive, noise, clock, spread, live, mode, reso, sweep, a, d, s, r, a2, d2, s2, r2, mix, vel, key };
pub const Master = enum { routing, blend, delay_mode, send, energy, tone, drive, orbit, bloom, glimmer, smear, comb, drift, spray, trail };
pub const Filter = enum { mode, cutoff, reso, drive, mix, morph, env };
pub const Delay = enum { time, sync, feedback, tone, mix, gate, pan };
pub const Lfo = enum { wave, rate, sync, amount };
pub const Route = enum { source, target, dest, depth };
pub const count_lfo = 30;
pub const count_mod = 62;
pub const step_count = 16;
pub const arp_params = midi.Type(.arpeggiator).params;
fn size(comptime T: type) usize {
    return std.enums.values(T).len;
}
pub fn main(k: Main) usize {
    return @backingInt(k);
}
pub fn slot(i: usize, k: Primary) usize {
    return size(Main) + i * size(Primary) + @as(usize, @backingInt(k));
}
pub fn extra(i: usize, k: Extra) usize {
    return slot(8, .engine) + i * size(Extra) + @as(usize, @backingInt(k));
}
pub fn master(k: Master) usize {
    return extra(8, .variant) + @as(usize, @backingInt(k));
}
pub fn filter(i: usize, k: Filter) usize {
    return extra(8, .variant) + size(Master) + i * size(Filter) + @as(usize, @backingInt(k));
}
pub fn delay(i: usize, k: Delay) usize {
    return filter(2, .mode) + i * size(Delay) + @as(usize, @backingInt(k));
}
pub fn matrix(row: usize, col: usize) usize {
    return delay(2, .time) + 6 * row + col;
}
pub fn lfo(i: usize, k: Lfo) usize {
    return matrix(6, 0) + i * size(Lfo) + @as(usize, @backingInt(k));
}
pub fn route(i: usize, k: Route) usize {
    return lfo(count_lfo, .wave) + i * size(Route) + @as(usize, @backingInt(k));
}
pub fn lane(i: usize) usize {
    return route(count_mod, .source) + i * (step_count + 2);
}
pub const arp_start = lane(4);
pub const count = arp_start + arp_params.len;
fn range(name: []const u8, lo: i32, hi: i32, val: i32) Param {
    return .{ .name = name, .min = lo, .max = hi, .initial = val };
}
fn knob(name: []const u8, v: i32) Param {
    return range(name, 0, 100, v);
}
fn bipolar(name: []const u8, v: i32) Param {
    return range(name, -100, 100, v);
}
fn log(name: []const u8, lo: i32, hi: i32, v: i32) Param {
    var p = range(name, lo, hi, v);
    p.log = true;
    return p;
}
fn choice(name: []const u8, labels: []const []const u8, v: i32) Param {
    return .{ .name = name, .max = @intCast(labels.len - 1), .labels = labels, .initial = v };
}
fn switcher(name: []const u8) Param {
    return choice(name, &.{ "Off", "On" }, 0);
}
fn envelope(comptime name: []const u8) [11]Param {
    return .{
        log(name ++ "ATTACK", 1, 20000, 18),    log(name ++ "DECAY", 1, 20000, 800),    knob(name ++ "SUSTAIN", 78),   log(name ++ "RELEASE", 1, 30000, 1700),
        log(name ++ "B ATTACK", 1, 20000, 870), log(name ++ "B DECAY", 1, 20000, 2600), knob(name ++ "B SUST", 55),    log(name ++ "B REL", 1, 30000, 4100),
        knob(name ++ "ENV MIX", 0),             bipolar(name ++ "VEL MIX", 0),          bipolar(name ++ "KEY MIX", 0),
    };
}
pub const params = blk: {
    @setEvalBranchQuota(2000000);
    var a: [count]Param = undefined;
    a[0..size(Main)].* = [_]Param{
        .{ .name = "VOICES", .min = 1, .max = 8, .initial = 6, .fixed = true }, knob("VOLUME", 68),      knob("A/B MIX", 50),            knob("VELOCITY", 55),
        knob("WIDTH", 75),                                                      range("BEND", 0, 24, 2), bipolar("PRESS", 28),           bipolar("WHEEL", 50),
        knob("AUDIO IN", 0),                                                    switcher("DRONE"),       range("TRANSPOSE", -36, 36, 0), knob("FEED", 0),
        choice("RETURN", &.{ "Filter", "Fold", "FM", "Exciter" }, 1),           switcher("ARP"),
    } ++ envelope("");
    for (keys, 0..) |key, i| {
        const n = key ++ " ";
        const levels = [_]i32{ 32, 0, 0, 27, 0, 77, 0, 0 };
        a[slot(i, .engine)..][0..size(Primary)].* = .{
            choice(n ++ "ENGINE", &engines, @backingInt(original[i])), knob(n ++ "LEVEL", levels[i]),                       bipolar(n ++ "PAN", if (i == 0) -20 else if (i == 3) 23 else 0),
            range(n ++ "TUNE", -36, 36, if (i == 3) -12 else 0),       range(n ++ "FINE", -100, 100, if (i == 3) 6 else 0), knob(n ++ "TONE", if (i == 0) 24 else 61),
            knob(n ++ "MORPH", 34),                                    knob(n ++ "DETAIL", 25),                             knob(n ++ "AUX", 35),
            knob(n ++ "FEEDBACK", 91),                                 knob(n ++ "DAMPING", 29),                            log(n ++ "CUTOFF", 20, 20000, 9200),
        };
        a[extra(i, .variant)..][0..size(Extra)].* = [_]Param{
            range(n ++ "VARIANT", 0, 39, 0), choice(n ++ "EXCITER", &Strings.exciters, 7), choice(n ++ "POLARITY", &.{ "Positive", "Negative" }, 0),
            knob(n ++ "WET", 94),            knob(n ++ "SUSTAINER", 58),                   knob(n ++ "DRIFT", 12),
            knob(n ++ "DRIVE", 20),          knob(n ++ "NOISE", 4),                        knob(n ++ "CLOCK", 1),
            knob(n ++ "SPREAD", 43),         knob(n ++ "INPUT", 50),                       choice(n ++ "FILTER", &.{ "Bypass", "LP", "HP", "Band", "Notch" }, if (i == 3) 1 else 0),
            knob(n ++ "RESO", 13),           bipolar(n ++ "SWEEP", 0),
        } ++ envelope(n);
    }
    a[master(.routing)..][0..size(Master)].* = .{
        choice("FILTER PATH", &Bus.routing_names, 0), knob("FILTER MIX", 50), choice("DELAY PATH", &Bus.delay_names, 0), knob("LOOP SEND", 0),
        knob("ENERGY", 0),                            knob("BUS TONE", 61),   knob("BUS DRIVE", 23),                     knob("ORBIT", 0),
        knob("BLOOM", 0),                             knob("GLIMMER", 0),     knob("SMEAR", 0),                          knob("COMB", 0),
        knob("DRIFT", 0),                             knob("SPRAY", 0),       knob("TRAIL", 0),
    };
    for ([_][]const u8{ "A ", "B " }, 0..) |n, i| {
        a[filter(i, .mode)..][0..size(Filter)].* = .{
            choice(n ++ "MODEL", &Bus.mode_names, if (i == 0) 1 else 0), log(n ++ "FREQ", 20, 20000, if (i == 0) 9200 else 2200),
            knob(n ++ "RESO", 16),                                       knob(n ++ "DRIVE", 8),
            knob(n ++ "MIX", 100),                                       knob(n ++ "MORPH", 50),
            bipolar(n ++ "ENV", 0),
        };
        a[delay(i, .time)..][0..size(Delay)].* = .{
            log(n ++ "TIME MS", 1, 4000, if (i == 0) 372 else 570), choice(n ++ "SYNC", &Bus.sync_names, 0), knob(n ++ "REPEAT", 39),
            knob(n ++ "COLOR", 65),                                 knob(n ++ "ECHO", 22),                   knob(n ++ "GATE", 0),
            bipolar(n ++ "PAN", if (i == 0) -52 else 52),
        };
    }
    for (nodes, 0..) |from, i| for (nodes, 0..) |to, j| {
        a[matrix(i, j)] = bipolar("NET " ++ from ++ " > " ++ to, 0);
    };
    for (0..count_lfo) |i| {
        const n = std.fmt.comptimePrint("LFO {d} ", .{i + 1});
        var rate = log(n ++ "HZ", 1, 4000, if (i == 0) 16 else @intCast(30 + i * 17));
        rate.digits = 2;
        a[lfo(i, .wave)..][0..size(Lfo)].* = .{ choice(n ++ "WAVE", &waves, 0), rate, choice(n ++ "SYNC", &Bus.sync_names, 0), knob(n ++ "AMOUNT", 100) };
    }
    for (0..count_mod) |i| {
        const n = std.fmt.comptimePrint("MOD {d} ", .{i + 1});
        a[route(i, .source)..][0..size(Route)].* = .{
            choice(n ++ "SOURCE", &sources, if (i == 0) 11 else 0),   choice(n ++ "SLOT", &([_][]const u8{"All"} ++ keys), if (i == 0) 4 else 0),
            choice(n ++ "DEST", &destinations, if (i == 0) 3 else 0), bipolar(n ++ "AMOUNT", if (i == 0) 19 else 0),
        };
    }
    for (0..4) |i| {
        const n = std.fmt.comptimePrint("STEP {d} ", .{i + 1});
        a[lane(i)] = choice(n ++ "SYNC", &Bus.sync_names, 0);
        a[lane(i) + 1] = range(n ++ "LENGTH", 1, 16, 16);
        for (0..step_count) |j| a[lane(i) + 2 + j] = bipolar(n ++ std.fmt.comptimePrint("VALUE {d}", .{j + 1}), 0);
    }
    for (arp_params, 0..) |p, i| a[arp_start + i] = .{ .name = "ARP " ++ p.name, .min = p.min, .max = p.max, .initial = p.initial, .labels = p.labels, .log = p.log };
    break :blk a;
};
