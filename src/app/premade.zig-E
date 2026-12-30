//! Modules that are made of others. Each is an ordinary patch, as in `voice.zig`, and a
//! face: the settings and jacks that are on its panel. It comes folded, and whoever
//! opens it finds the modules and cables that it is made of, and can change all of it.
const std = @import("std");
const Module = @import("../rack/module.zig");
const Voice = @import("voice.zig");
const Session = @import("session.zig");
const Part = Voice.Part;

/// A setting or a jack of one of the parts, by its name.
pub const Spot = struct { u8, []const u8 };
pub const Face = struct { knobs: []const Spot, ins: []const Spot, outs: []const Spot };
pub const About = struct { name: []const u8, what: []const u8, words: []const u8, patch: Voice.Patch, face: Face };

pub const Id = enum {
    // Sources.
    swift,
    murmuration,
    cuttlefish,
    woodpecker,
    foxfire,
    will_o_wisp,
    // What sounds go through.
    twin_falls,
    tide_pool,
    grotto,
    dragonet,
    skein,
    crosswind,
    ferry,
    // What moves others.
    sandpiper,
    weathervane,
    heron,
    // A whole machine.
    barnyard,
};
/// Those that make a sound or a voltage, with nothing plugged in.
pub fn alone(k: Id) bool {
    return switch (k) {
        .murmuration, .foxfire, .will_o_wisp, .sandpiper, .weathervane => true,
        else => false,
    };
}
pub fn about(k: Id) *const About {
    return all.getPtrConst(k);
}
/// What the part `i` has on the panel.
pub fn faceOf(k: Id, i: usize) Session.Bundle {
    const x = about(k);
    const d = Module.describe(x.patch.parts[i].kind);
    var b = Session.Bundle{ .name = .from(x.name), .folded = true };
    for (x.face.knobs) |s| if (s[0] == i) for (d.params, 0..) |*p, n| {
        if (std.mem.eql(u8, p.name, s[1])) b.flip(n);
    };
    for ([_]bool{ false, true }) |output| for (if (output) x.face.outs else x.face.ins) |s| if (s[0] == i) {
        for (if (output) d.out else d.in, 0..) |*p, n| if (std.mem.eql(u8, p.name, s[1])) b.flipJack(output, n);
    };
    return b;
}

fn made(comptime name: []const u8, comptime what: []const u8, comptime words: []const u8, comptime parts: anytype, comptime cables: anytype, comptime knobs: anytype, comptime ins: anytype, comptime outs: anytype) About {
    comptime {
        @setEvalBranchQuota(500_000);
        const patch = Voice.build(parts, cables);
        const names = std.meta.fieldNames(@TypeOf(parts));
        const spots = struct {
            fn of(comptime list: anytype, comptime sort: enum { knob, in, out }) []const Spot {
                var out: [list.len]Spot = undefined;
                for (&out, 0..) |*to, n| {
                    const part: u8 = for (names, 0..) |x, i| {
                        if (std.mem.eql(u8, x, @tagName(list[n][0]))) break i;
                    } else @compileError("no part is called " ++ @tagName(list[n][0]));
                    const d = Module.describe(patch.parts[part].kind);
                    const there = switch (sort) {
                        .knob => for (d.params[0..@min(d.params.len, Session.Bundle.most_knobs)]) |p| {
                            if (std.mem.eql(u8, p.name, list[n][1])) break true;
                        } else false,
                        .in, .out => for (if (sort == .in) d.in else d.out) |p| {
                            if (std.mem.eql(u8, p.name, list[n][1])) break true;
                        } else false,
                    };
                    if (!there) @compileError(name ++ " has no " ++ list[n][1] ++ " on " ++ names[part]);
                    to.* = .{ part, list[n][1] };
                }
                const fixed = out;
                return &fixed;
            }
        };
        return .{ .name = name, .what = what, .words = words, .patch = patch, .face = .{ .knobs = spots.of(knobs, .knob), .ins = spots.of(ins, .in), .outs = spots.of(outs, .out) } };
    }
}

const all = blk: {
    @setEvalBranchQuota(1_000_000);
    break :blk std.enums.EnumArray(Id, About).init(.{
        // The second one begins anew with every cycle of the first, and the envelope
        // drags its pitch along.
        .swift = made("Swift", "Sync sweep oscillator", "hard sync lead scream slave master envelope", .{
            .lead = Part{ .kind = .cem3340, .set = &.{ .{ "SAW", 100 }, .{ "PULSE", 0 } } },
            .sweep = Part{ .kind = .geyser, .set = &.{ .{ "ATTACK", 2 }, .{ "RELEASE", 900 }, .{ "MODE", 1 } } },
            .torn = Part{ .kind = .discrete_vco, .under = true, .set = &.{ .{ "TUNE", 7 }, .{ "FM AMT", 45 }, .{ "SYNC", 1 } } },
        }, .{
            .{ .lead, "Saw", .torn, "Sync" },
            .{ .sweep, "Env", .torn, "FM" },
        }, .{ .{ .sweep, "ATTACK" }, .{ .sweep, "RELEASE" }, .{ .torn, "TUNE" }, .{ .torn, "FM AMT" }, .{ .torn, "SHAPE" }, .{ .torn, "AGE" } }, .{ .{ .lead, "Pitch" }, .{ .sweep, "Gate" } }, .{ .{ .torn, "Out" }, .{ .lead, "Saw" } }),
        // One pitch goes to three oscillators, which stand apart in tune and in place.
        .murmuration = made("Murmuration", "Three oscillators", "supersaw unison detune stereo wide chord triple trio", .{
            .pitches = Part{ .kind = .trident, .set = &.{.{ "DETUNE", 11 }} },
            .left = Part{ .kind = .cem3340, .set = &.{.{ "SAW", 100 }} },
            .centre = Part{ .kind = .cem3340, .set = &.{.{ "SAW", 100 }} },
            .right = Part{ .kind = .cem3340, .set = &.{.{ "SAW", 100 }} },
            .mix = Part{ .kind = .tributary, .under = true, .set = &.{ .{ "LEVEL 1", 55 }, .{ "LEVEL 2", 55 }, .{ "LEVEL 3", 55 }, .{ "PAN 1", -80 }, .{ "PAN 3", 80 } } },
        }, .{
            .{ .pitches, "A", .left, "Pitch" },   .{ .pitches, "B", .centre, "Pitch" },   .{ .pitches, "C", .right, "Pitch" },
            .{ .pitches, "Width", .left, "PWM" }, .{ .pitches, "Width", .centre, "PWM" }, .{ .pitches, "Width", .right, "PWM" },
            .{ .left, "Out", .mix, "1" },         .{ .centre, "Out", .mix, "2" },         .{ .right, "Out", .mix, "3" },
        }, .{ .{ .pitches, "B TUNE" }, .{ .pitches, "C TUNE" }, .{ .pitches, "DETUNE" }, .{ .mix, "LEVEL 1" }, .{ .mix, "LEVEL 2" }, .{ .mix, "LEVEL 3" }, .{ .mix, "MASTER" } }, .{ .{ .pitches, "Pitch" }, .{ .pitches, "PWM" }, .{ .mix, "Master" } }, .{.{ .mix, "Out" }}),
        // A slope folds the wave and opens the gate behind it.
        .cuttlefish = made("Cuttlefish", "Folding pluck", "west coast buchla complex oscillator low pass gate lpg vactrol bongo pluck voice", .{
            .osc = Part{ .kind = .lyrebird, .set = &.{ .{ "RATIO", 7 }, .{ "FM", 18 }, .{ "FOLD", 12 }, .{ "SYMMETRY", 10 } } },
            .slope = Part{ .kind = .foothills, .set = &.{ .{ "RISE MS", 3 }, .{ "FALL MS", 650 }, .{ "CURVE", 60 } } },
            .gate = Part{ .kind = .moonflower, .under = true, .set = &.{ .{ "OPEN", 0 }, .{ "STRIKE", 85 }, .{ "CV AMT", 60 }, .{ "DECAY MS", 500 } } },
        }, .{
            .{ .slope, "Out", .osc, "Fold" },
            .{ .slope, "Out", .gate, "CV" },
            .{ .slope, "Out", .gate, "Strike" },
            .{ .osc, "Out", .gate, "In" },
        }, .{ .{ .osc, "RATIO" }, .{ .osc, "FM" }, .{ .osc, "FOLD" }, .{ .slope, "FALL MS" }, .{ .gate, "STRIKE" }, .{ .gate, "DECAY MS" }, .{ .gate, "RESO" } }, .{ .{ .osc, "Pitch" }, .{ .slope, "Trig" }, .{ .gate, "Velo" } }, .{ .{ .gate, "Out" }, .{ .slope, "Out" } }),
        // A filter close to its whistle rings when something knocks at it.
        .woodpecker = made("Woodpecker", "Struck filter drum", "ping resonant filter drum bongo tom click percussion", .{
            .knock = Part{ .kind = .geyser, .set = &.{ .{ "ATTACK", 1 }, .{ "RELEASE", 4 }, .{ "MODE", 1 } } },
            .bend = Part{ .kind = .geyser, .set = &.{ .{ "ATTACK", 1 }, .{ "RELEASE", 60 }, .{ "MODE", 1 } } },
            .body = Part{ .kind = .sem_vcf, .under = true, .set = &.{ .{ "CUTOFF", 220 }, .{ "RESO", 97 }, .{ "CV AMT", 22 }, .{ "KEY", 100 } } },
            .out = Part{ .kind = .saturator, .under = true, .set = &.{ .{ "DRIVE DB", 12 }, .{ "OUT DB", 0 } } },
        }, .{
            .{ .knock, "Env", .body, "In" },
            .{ .knock, "Env", .bend, "Trig" },
            .{ .bend, "Env", .body, "Cutoff" },
            .{ .body, "Band", .out, "In" },
        }, .{ .{ .body, "CUTOFF" }, .{ .body, "RESO" }, .{ .body, "CV AMT" }, .{ .bend, "RELEASE" }, .{ .out, "DRIVE DB" } }, .{ .{ .knock, "Trig" }, .{ .body, "Pitch" } }, .{.{ .out, "Out" }}),
        // Tubes that lose and find their division again, seen through moving fog.
        .foxfire = made("Foxfire", "Drone of loose tubes", "thyratron neon subharmonic drone dark ambient formant trautonium", .{
            .drift = Part{ .kind = .random_walk, .set = &.{ .{ "RATE HZ", 30 }, .{ "SLEW MS", 900 } } },
            .tubes = Part{ .kind = .gas_tubes, .set = &.{ .{ "OCTAVE", -1 }, .{ "DIVIDE 1", 3 }, .{ "DIVIDE 2", 5 }, .{ "LOCK", 42 }, .{ "HAZE", 24 } } },
            .fog = Part{ .kind = .bridge_vcf, .under = true, .set = &.{ .{ "MODE", 1 }, .{ "CUTOFF", 800 }, .{ "RESO", 55 }, .{ "CV AMT", 30 } } },
            .out = Part{ .kind = .tributary, .under = true, .set = &.{ .{ "LEVEL 1", 50 }, .{ "LEVEL 2", 20 } } },
        }, .{
            .{ .drift, "X", .fog, "Cutoff" },
            .{ .drift, "Y", .tubes, "Lock" },
            .{ .tubes, "Out", .fog, "In" },
            .{ .fog, "Out", .out, "1" },
            .{ .tubes, "Tube 2", .out, "2" },
        }, .{ .{ .drift, "RATE HZ" }, .{ .tubes, "DIVIDE 1" }, .{ .tubes, "DIVIDE 2" }, .{ .tubes, "LOCK" }, .{ .fog, "CUTOFF" }, .{ .fog, "RESO" }, .{ .out, "MASTER" } }, .{ .{ .tubes, "Pitch" }, .{ .fog, "Cutoff" }, .{ .out, "Master" } }, .{.{ .out, "Out" }}),
        // The end of each note begins the next one, with another pitch and another length.
        .will_o_wisp = made("Will-o'-Wisp", "Plays by itself", "krell generative self playing patch random ambient autonomous", .{
            .chance = Part{ .kind = .dandelion, .set = &.{ .{ "SYNC", 0 }, .{ "SCALE", 4 }, .{ "OCTAVES", 3 } } },
            .slope = Part{ .kind = .foothills, .set = &.{ .{ "MODE", 1 }, .{ "RISE MS", 180 }, .{ "FALL MS", 700 }, .{ "TIME CV", 60 } } },
            .osc = Part{ .kind = .lyrebird, .set = &.{ .{ "RATIO", 12 }, .{ "FM", 10 }, .{ "FOLD", 15 } } },
            .amp = Part{ .kind = .headwaters, .under = true, .set = &.{.{ "A", 80 }} },
            .room = Part{ .kind = .hot_spring, .under = true, .set = &.{ .{ "MIX", 35 }, .{ "DECAY S", 40 } } },
        }, .{
            .{ .slope, "Rise end", .chance, "Clock" },
            .{ .chance, "Stepped", .osc, "Pitch" },
            .{ .chance, "Smooth", .slope, "Time" },
            .{ .slope, "Out", .osc, "Fold" },
            .{ .osc, "Out", .amp, "A" },
            .{ .slope, "Out", .amp, "Lin" },
            .{ .amp, "Out", .room, "In" },
        }, .{ .{ .chance, "SCALE" }, .{ .chance, "OCTAVES" }, .{ .chance, "SEED" }, .{ .slope, "RISE MS" }, .{ .slope, "FALL MS" }, .{ .slope, "TIME CV" }, .{ .osc, "RATIO" }, .{ .osc, "FM" }, .{ .osc, "FOLD" }, .{ .room, "MIX" } }, .{.{ .chance, "Spread" }}, .{ .{ .room, "Out" }, .{ .slope, "Out" }, .{ .chance, "Stepped" } }),
        // One voltage moves one filter up and the other one down.
        .twin_falls = made("Twin Falls", "Two spread filters", "dual filter formant spread stereo parallel vowel phaser", .{
            .apart = Part{ .kind = .estuary, .set = &.{ .{ "AMT 1", 50 }, .{ "PLUS 1", 15 } } },
            .door = Part{ .kind = .amp },
            .above = Part{ .kind = .sem_vcf, .set = &.{ .{ "CUTOFF", 900 }, .{ "RESO", 60 }, .{ "BAND", 100 }, .{ "CV AMT", 100 } } },
            .below = Part{ .kind = .ladder, .under = true, .set = &.{ .{ "CUTOFF", 900 }, .{ "RESO", 40 }, .{ "CV AMT", 100 } } },
            .mix = Part{ .kind = .tributary, .under = true, .set = &.{ .{ "PAN 1", -45 }, .{ "PAN 2", 45 } } },
        }, .{
            .{ .apart, "Sum", .above, "Cutoff" },
            .{ .apart, "Minus", .below, "Cutoff" },
            .{ .door, "Out", .above, "In" },
            .{ .door, "Out", .below, "In" },
            .{ .above, "Out", .mix, "1" },
            .{ .below, "Out", .mix, "2" },
        }, .{ .{ .apart, "PLUS 1" }, .{ .above, "CUTOFF" }, .{ .above, "RESO" }, .{ .below, "CUTOFF" }, .{ .below, "RESO" }, .{ .mix, "LEVEL 1" }, .{ .mix, "LEVEL 2" }, .{ .mix, "MASTER" } }, .{ .{ .door, "In" }, .{ .apart, "1" } }, .{.{ .mix, "Out" }}),
        // The louder it is, the further the filter opens.
        .tide_pool = made("Tide Pool", "Filter that listens", "auto wah envelope follower touch filter mutron funk", .{
            .door = Part{ .kind = .amp },
            .ear = Part{ .kind = .audio_analysis, .set = &.{ .{ "ATTACK MS", 8 }, .{ "FALL MS", 180 } } },
            .filter = Part{ .kind = .bare_vcf, .set = &.{ .{ "MODE", 1 }, .{ "CUTOFF", 350 }, .{ "RESO", 55 }, .{ "CV AMT", 75 }, .{ "KEY", 0 }, .{ "DRIVE DB", -12 } } },
        }, .{ .{ .door, "Out", .ear, "Audio" }, .{ .door, "Out", .filter, "In" }, .{ .ear, "Level", .filter, "Cutoff" } }, .{ .{ .ear, "ATTACK MS" }, .{ .ear, "FALL MS" }, .{ .filter, "MODE" }, .{ .filter, "CUTOFF" }, .{ .filter, "RESO" }, .{ .filter, "CV AMT" } }, .{.{ .door, "In" }}, .{ .{ .filter, "Out" }, .{ .ear, "Level" } }),
        // The way back leads through a filter, so every echo is darker than the last one.
        .grotto = made("Grotto", "Filtered echo loop", "dub delay feedback loop tape patch", .{
            .door = Part{ .kind = .amp },
            .meet = Part{ .kind = .mix, .set = &.{ .{ "A", 80 }, .{ "RETURN", 62 } } },
            .way = Part{ .kind = .delay, .set = &.{.{ "TIME MS", 340 }} },
            .walls = Part{ .kind = .sem_vcf, .set = &.{ .{ "CUTOFF", 1400 }, .{ "RESO", 25 }, .{ "BAND", 30 }, .{ "KEY", 0 } } },
            .out = Part{ .kind = .tributary, .under = true, .set = &.{ .{ "LEVEL 1", 80 }, .{ "LEVEL 2", 60 } } },
        }, .{
            .{ .door, "Out", .meet, "A" },
            .{ .door, "Out", .out, "1" },
            .{ .meet, "Out", .way, "In" },
            .{ .way, "Out", .walls, "In" },
            .{ .walls, "Out", .meet, "Return" },
            .{ .walls, "Out", .out, "2" },
        }, .{ .{ .way, "TIME MS" }, .{ .meet, "RETURN" }, .{ .walls, "CUTOFF" }, .{ .walls, "RESO" }, .{ .out, "LEVEL 1" }, .{ .out, "LEVEL 2" } }, .{ .{ .door, "In" }, .{ .walls, "Cutoff" } }, .{ .{ .out, "Out" }, .{ .walls, "Out" } }),
        // What it plays bends the oscillator that it is multiplied by.
        .dragonet = made("Dragonet", "Ring mod and tone", "ring modulator metallic robot bell clang follower", .{
            .door = Part{ .kind = .amp },
            .ear = Part{ .kind = .audio_analysis, .set = &.{.{ "FALL MS", 220 }} },
            .tone = Part{ .kind = .ms_vco, .set = &.{ .{ "SAW", 0 }, .{ "TRIANGLE", 100 }, .{ "FM AMT", 20 } } },
            .ring = Part{ .kind = .ring_mod, .under = true },
        }, .{
            .{ .door, "Out", .ear, "Audio" },
            .{ .door, "Out", .ring, "X" },
            .{ .ear, "Level", .tone, "FM" },
            .{ .tone, "Out", .ring, "Y" },
        }, .{ .{ .tone, "OCTAVE" }, .{ .tone, "TUNE" }, .{ .tone, "FINE" }, .{ .tone, "FM AMT" }, .{ .ear, "FALL MS" }, .{ .ring, "DRIVE DB" }, .{ .ring, "LEAK" } }, .{ .{ .door, "In" }, .{ .tone, "Pitch" } }, .{.{ .ring, "Out" }}),
        // Eight voices in a row from the left to the right.
        .skein = made("Skein", "Voices across the room", "poly spread stereo pan voices split merge width", .{
            .apart = Part{ .kind = .river_delta },
            .front = Part{ .kind = .tributary, .set = &.{ .{ "PAN 1", -100 }, .{ "PAN 2", 100 }, .{ "PAN 3", -60 }, .{ "PAN 4", 60 } } },
            .back = Part{ .kind = .tributary, .under = true, .set = &.{ .{ "PAN 1", -30 }, .{ "PAN 2", 30 }, .{ "PAN 3", -80 }, .{ "PAN 4", 80 } } },
            .both = Part{ .kind = .blend, .under = true },
            .out = Part{ .kind = .utility, .under = true },
        }, .{
            .{ .apart, "1", .front, "1" },  .{ .apart, "2", .front, "2" }, .{ .apart, "3", .front, "3" }, .{ .apart, "4", .front, "4" },
            .{ .apart, "5", .back, "1" },   .{ .apart, "6", .back, "2" },  .{ .apart, "7", .back, "3" },  .{ .apart, "8", .back, "4" },
            .{ .front, "Out", .both, "A" }, .{ .back, "Out", .both, "B" }, .{ .both, "Out", .out, "In" },
        }, .{ .{ .out, "WIDTH" }, .{ .out, "PAN" }, .{ .out, "GAIN DB" }, .{ .out, "BASS MONO" } }, .{.{ .apart, "In" }}, .{.{ .out, "Out" }}),
        // Four waves a quarter apart let one sound after the other come up.
        .crosswind = made("Crosswind", "Four sounds in turn", "quadrature crossfade scan rotate vca mixer lfo", .{
            .turns = Part{ .kind = .quad_phase_lfo, .set = &.{ .{ "RATE HZ", 20 }, .{ "RANGE", 1 } } },
            .mix = Part{ .kind = .tributary },
        }, .{
            .{ .turns, "A", .mix, "CV 1" },
            .{ .turns, "B", .mix, "CV 2" },
            .{ .turns, "C", .mix, "CV 3" },
            .{ .turns, "D", .mix, "CV 4" },
        }, .{ .{ .turns, "SYNC" }, .{ .turns, "RATE HZ" }, .{ .turns, "WAVE" }, .{ .turns, "APART" }, .{ .mix, "LEVEL 1" }, .{ .mix, "LEVEL 2" }, .{ .mix, "LEVEL 3" }, .{ .mix, "LEVEL 4" } }, .{ .{ .mix, "1" }, .{ .mix, "2" }, .{ .mix, "3" }, .{ .mix, "4" }, .{ .turns, "Rate" } }, .{.{ .mix, "Out" }}),
        // What nearly every voice ends with.
        .ferry = made("Ferry", "Envelope and amplifier", "vca eg adsr amp gate basic voice end", .{
            .envelope = Part{ .kind = .rc_envelope, .set = &.{ .{ "DECAY", 600 }, .{ "SUSTAIN", 60 } } },
            .amp = Part{ .kind = .cem3360, .set = &.{.{ "VELO", 50 }} },
        }, .{.{ .envelope, "Env", .amp, "CV" }}, .{ .{ .envelope, "ATTACK" }, .{ .envelope, "DECAY" }, .{ .envelope, "SUSTAIN" }, .{ .envelope, "RELEASE" }, .{ .amp, "LEVEL" }, .{ .amp, "VELO" }, .{ .amp, "PAN" } }, .{ .{ .amp, "In" }, .{ .envelope, "Gate" }, .{ .amp, "Velo" } }, .{ .{ .amp, "Out" }, .{ .envelope, "Env" } }),
        // A rhythm, a chance for every step, and a scale that catches it.
        .sandpiper = made("Sandpiper", "Random melodies", "generative random sequencer turing machine melody quantizer clock", .{
            .clock = Part{ .kind = .cicada, .set = &.{ .{ "HITS B", 9 }, .{ "OF B", 16 } } },
            .chance = Part{ .kind = .dandelion, .set = &.{ .{ "SPREAD", 45 }, .{ "LOOP", 8 }, .{ "CHANGE", 12 } } },
            .scale = Part{ .kind = .stepping_stones, .set = &.{.{ "SCALE", 9 }} },
        }, .{
            .{ .clock, "B", .chance, "Clock" },
            .{ .chance, "Stepped", .scale, "In" },
        }, .{ .{ .clock, "SYNC" }, .{ .clock, "HITS B" }, .{ .clock, "OF B" }, .{ .chance, "SPREAD" }, .{ .chance, "LOOP" }, .{ .chance, "CHANGE" }, .{ .chance, "SEED" }, .{ .scale, "SCALE" }, .{ .scale, "ROOT" }, .{ .scale, "MOVE" } }, .{ .{ .clock, "Clock" }, .{ .clock, "Reset" } }, .{ .{ .scale, "Out" }, .{ .clock, "B" }, .{ .chance, "Smooth" } }),
        // Four voltages that wander, each in its own way.
        .weathervane = made("Weathervane", "Drifting voltages", "random modulation chaos lorenz drift slow wander lfo", .{
            .swirl = Part{ .kind = .whirlpool, .set = &.{.{ "RATE HZ", 20 }} },
            .drift = Part{ .kind = .random_walk, .set = &.{ .{ "RATE HZ", 60 }, .{ "SLEW MS", 700 } } },
            .out = Part{ .kind = .estuary, .set = &.{.{ "LIMIT", 1 }} },
        }, .{
            .{ .swirl, "X", .out, "1" },
            .{ .swirl, "Y", .out, "2" },
            .{ .drift, "X", .out, "3" },
            .{ .drift, "Y", .out, "4" },
        }, .{ .{ .swirl, "RATE HZ" }, .{ .drift, "RATE HZ" }, .{ .swirl, "CHAOS" }, .{ .out, "SLEW MS" }, .{ .out, "AMT 1" }, .{ .out, "AMT 2" }, .{ .out, "AMT 3" }, .{ .out, "AMT 4" } }, .{.{ .swirl, "Rate" }}, .{ .{ .out, "1" }, .{ .out, "2" }, .{ .out, "3" }, .{ .out, "4" }, .{ .out, "Sum" } }),
        // One knock becomes many, and each is an envelope that is as strong as its turn.
        .heron = made("Heron", "Burst of envelopes", "burst ratchet roll flam repeat envelope trigger", .{
            .burst = Part{ .kind = .burst_gate, .set = &.{ .{ "HITS", 6 }, .{ "GAP MS", 80 }, .{ "HURRY", 25 } } },
            .shape = Part{ .kind = .geyser, .set = &.{ .{ "ATTACK", 2 }, .{ "RELEASE", 90 }, .{ "MODE", 1 }, .{ "VELO", 100 } } },
        }, .{
            .{ .burst, "Pulse", .shape, "Trig" },
            .{ .burst, "Level", .shape, "Velo" },
        }, .{ .{ .burst, "HITS" }, .{ .burst, "GAP MS" }, .{ .burst, "HURRY" }, .{ .burst, "FADE" }, .{ .burst, "CHANCE" }, .{ .shape, "ATTACK" }, .{ .shape, "RELEASE" } }, .{ .{ .burst, "Trig" }, .{ .burst, "Hits" }, .{ .burst, "Time" } }, .{ .{ .shape, "Env" }, .{ .burst, "Pulse" }, .{ .burst, "End" } }),
        // Eight rows of steps, a drum of its own for seven of them, and two mixers. Each
        // step says by the height of its gate how hard the hit is.
        .barnyard = made("Barnyard", "Drum machine", "808 909 xox step sequencer kit rhythm composer kick snare hat clap beat", .{
            // Nothing hangs on the last row, which marks the bar.
            .steps = Part{ .kind = .millipede, .set = &.{.{ "A8 STEPS", 1 }} },
            .kick = Part{ .kind = .hammerhead },
            .snare = Part{ .kind = .cowbird, .set = &.{.{ "SOUND", 2 }} },
            .closed = Part{ .kind = .locust, .set = &.{.{ "DECAY", 70 }} },
            .open = Part{ .kind = .locust, .under = true, .set = &.{.{ "SOUND", 1 }} },
            .clap = Part{ .kind = .monster_clap, .under = true },
            .tom = Part{ .kind = .hailstone, .under = true },
            .rim = Part{ .kind = .cowbird, .under = true, .set = &.{.{ "SOUND", 1 }} },
            .more = Part{ .kind = .tributary, .under = true, .set = &.{ .{ "LEVEL 1", 45 }, .{ "LEVEL 2", 70 }, .{ "PAN 1", 15 }, .{ "PAN 3", -25 }, .{ "PAN 4", 30 } } },
            .out = Part{ .kind = .tributary, .under = true, .set = &.{ .{ "LEVEL 1", 100 }, .{ "LEVEL 3", 50 }, .{ "PAN 3", 15 }, .{ "LEVEL 4", 100 } } },
        }, .{
            .{ .steps, "1", .kick, "Gate" },
            .{ .steps, "2", .snare, "Gate" },
            .{ .steps, "3", .closed, "Gate" },
            .{ .steps, "4", .open, "Gate" },
            .{ .steps, "5", .clap, "Gate" },
            .{ .steps, "6", .tom, "Gate" },
            .{ .steps, "7", .rim, "Gate" },
            .{ .kick, "Out", .out, "1" },
            .{ .snare, "Out", .out, "2" },
            .{ .closed, "Out", .out, "3" },
            .{ .open, "Out", .more, "1" },
            .{ .clap, "Out", .more, "2" },
            .{ .tom, "Out", .more, "3" },
            .{ .rim, "Out", .more, "4" },
            .{ .more, "Out", .out, "4" },
        }, .{ .{ .steps, "PATTERN" }, .{ .steps, "SWING" }, .{ .steps, "ACCENT" }, .{ .kick, "PITCH HZ" }, .{ .kick, "DECAY MS" }, .{ .kick, "DRIVE" }, .{ .snare, "SNAP" }, .{ .open, "DECAY" }, .{ .out, "MASTER" } }, .{ .{ .steps, "Clock" }, .{ .steps, "Reset" }, .{ .tom, "Pitch" } }, .{ .{ .out, "Out" }, .{ .steps, "8" }, .{ .steps, "Accent" } }),
    });
};
