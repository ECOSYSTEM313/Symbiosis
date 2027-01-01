//! Wave 16 programs. Compile the complete parameter list up front, so a
//! preset change writes each knob once and never inherits an old route.
const std = @import("std");
const Module = @import("module.zig");
const P = @import("wave16_params.zig");

pub const names = [_][]const u8{
    "Solar Flare",  "Vector Bass", "Low Current",   "Alloy Keys",
    "Ice Chime",    "Silk Choir",  "Glass Tide",    "Brass Arc",
    "Needle Lead",  "Orbit Pluck", "Static Bloom",  "Init Sine",
    // Strike
    "Pocket Sub",   "Acid Ribbon", "Twin Motor",    "Mouth Pop",
    "Razor Wire",   "Redline",     "Rosewood",      "Pinwheel",
    "Copper Tine",  "Nylon Flick", "Octave Relay",  "Voltage Tom",
    // Swell
    "Halo Strings", "Reed Air",    "Lantern Choir", "Aurora Fifth",
    "Dusk Keys",    "Tape Organ",  "Wire Bow",      "Prism Fog",
    "Lunar Flute",  "Slow Orbit",  "Pipe Current",  "Deep Field",
};

pub const hints = [names.len][]const u8{
    "Wheel opens the filter",
    "M1 shape / M2 resonance",
    "M1 FM depth / M2 cutoff",
    "Strike hard for tine",
    "M2 adds a high bell",
    "Hold chords / slide pans",
    "M1 comb / M2 fifth",
    "Wheel for brass swells",
    "Press to cut through",
    "Velocity shapes pluck",
    "M2 fades the ring out",
    "Single sine / no routes",
    // Strike
    "M1 click / M2 drive",
    "Wheel for acid sweeps",
    "M1 opens / M2 growls",
    "Slide through vowels",
    "Pressure adds harmonics",
    "M1 edge / M2 octave",
    "Soft bass or hard mallet",
    "Play across the beat",
    "M1 metal / M2 warmth",
    "M1 pick / M2 body",
    "Hold for octave pulses",
    "M1 lower / M2 snap",
    // Swell
    "Wheel lifts the octave",
    "Press for reed growl",
    "M1 vowel / M2 shimmer",
    "M1 fifth / M2 motion",
    "M1 tines / M2 warmth",
    "M1 drawbar / M2 bite",
    "Press for bow friction",
    "M1 haze / M2 sparkle",
    "Slide into overtones",
    "Hold for stereo drift",
    "M1 pipes / M2 reed",
    "M1 weight / M2 light",
};

pub fn load(m: *Module, index: usize) void {
    if (m.kind != .wave16 or index >= programs.len) return;
    for (programs[index].values, 0..) |v, i| m.set(i, v);
}

const Patch = struct {
    values: [P.count]i32 = undefined,
    routes: usize = 0,

    fn defaults() Patch {
        var patch: Patch = .{};
        for (&P.params, 0..) |*param, i| patch.values[i] = param.initial;
        return patch;
    }

    fn put(p: *Patch, comptime i: usize, comptime value: anytype) void {
        const spec = P.params[i];
        const v: i32 = if (@typeInfo(@TypeOf(value)) == .pointer) for (spec.labels.?, 0..) |label, index| {
            if (std.mem.eql(u8, label, value)) break @intCast(index);
        } else @compileError("Unknown Wave 16 setting " ++ value) else value;
        if (v < spec.min or v > spec.max) @compileError("Wave 16 value out of range for " ++ spec.name);
        p.values[i] = v;
    }

    fn set(p: *Patch, comptime values: anytype) void {
        for (@typeInfo(@TypeOf(values)).@"struct".field_names) |key| {
            p.put(P.ix(@field(P.Id, key)), @field(values, key));
        }
    }

    fn route(p: *Patch, comptime src: P.Source, comptime dest: P.Dest, comptime depth: i32) void {
        const i = P.route(p.routes);
        p.put(i, @backingInt(src));
        p.put(i + 1, @backingInt(dest));
        p.put(i + 2, depth);
        p.routes += 1;
    }

    fn blank() Patch {
        var p = defaults();
        p.set(.{ .warp_a = "Off", .amount_a = 0, .cross = "Off", .depth = 0, .fine_b = 0, .sub = 0 });
        @memset(p.values[P.base..], 0);
        return p;
    }
};

const programs = blk: {
    @setEvalBranchQuota(1_200_000);
    var patches: [names.len]Patch = @splat(Patch.blank());
    patches[0] = Patch.defaults();

    // Vector Bass. A short filter snap over a stable sub, with a folded upper voice.
    {
        const p = &patches[1];
        p.set(.{ .table_a = "Analog Arc", .pos_a = 537, .level_a = 76, .table_b = "Fold Engine", .pos_b = 252, .tune_b = 0, .fine_b = 4, .level_b = 28 });
        p.set(.{ .voices = 1, .unison = 1, .sub = 44, .cutoff = 465, .resonance = 32, .env_depth = 58, .drive = 33, .volume = 60 });
        p.set(.{ .attack = 3, .decay = 268, .sustain = 74, .release = 95, .mod_attack = 2, .mod_decay = 224, .mod_sustain = 4, .mod_release = 98, .velocity = 44 });
        p.route(.env, .pos_b, 45);
        p.route(.wheel, .cutoff, 33);
        p.route(.pressure, .drive, 22);
        p.route(.macro1, .pos_a, 42);
        p.route(.macro2, .resonance, 27);
    }

    // Low Current. TZFM driven by a pure second harmonic, fading into the body.
    {
        const p = &patches[2];
        p.set(.{ .table_a = "Fold Engine", .pos_a = 98, .level_a = 81, .table_b = "Analog Arc", .pos_b = 0, .level_b = 0, .cross = "TZFM", .depth = 13 });
        p.set(.{ .voices = 1, .unison = 1, .sub = 32, .cutoff = 1170, .resonance = 14, .drive = 29, .env_depth = 28, .volume = 58 });
        p.set(.{ .attack = 3, .decay = 430, .sustain = 83, .release = 150, .mod_attack = 4, .mod_decay = 365, .mod_sustain = 4, .mod_release = 111, .velocity = 48 });
        p.route(.env, .depth, 38);
        p.route(.wheel, .pos_a, 37);
        p.route(.macro1, .depth, 60);
        p.route(.macro2, .cutoff, 42);
        p.route(.slide, .drive, 35);
    }

    // Alloy Keys. Velocity and the short modulation contour set the tine attack.
    {
        const p = &patches[3];
        p.set(.{ .table_a = "Analog Arc", .pos_a = 102, .level_a = 79, .table_b = "Analog Arc", .pos_b = 0, .tune_b = 19, .fine_b = 2, .level_b = 6 });
        p.set(.{ .unison = 1, .cross = "Phase", .depth = 2, .cutoff = 4700, .resonance = 9, .env_depth = 26, .drive = 8, .volume = 67 });
        p.set(.{ .attack = 2, .decay = 1750, .sustain = 17, .release = 617, .mod_attack = 2, .mod_decay = 430, .mod_sustain = 0, .mod_release = 89, .velocity = 84, .rate1 = 425 });
        p.route(.env, .depth, 18);
        p.route(.velocity, .depth, 7);
        p.route(.wheel, .pos_a, 26);
        p.route(.lfo1, .volume, 6);
        p.route(.macro1, .pos_b, 18);
        p.route(.macro2, .depth, 24);
    }

    // Ice Chime. A high bell strikes, then decays into a quieter octave.
    {
        const p = &patches[4];
        p.set(.{ .table_a = "Glass Bell", .pos_a = 134, .level_a = 73, .warp_a = "Disperse", .amount_a = 27 });
        p.set(.{ .table_b = "Solar Wind", .pos_b = 325, .tune_b = 24, .fine_b = 4, .level_b = 4, .unison = 2, .detune = 4 });
        p.set(.{ .cutoff = 7300, .resonance = 9, .drive = 5, .env_depth = 33, .volume = 69 });
        p.set(.{ .attack = 1, .decay = 2270, .sustain = 0, .release = 1650, .mod_attack = 1, .mod_decay = 504, .mod_sustain = 0, .mod_release = 450, .velocity = 83 });
        p.route(.env, .level_b, 28);
        p.route(.env, .pos_a, 32);
        p.route(.random, .pan, 35);
        p.route(.wheel, .amount_a, 26);
        p.route(.macro1, .pos_a, 51);
        p.route(.macro2, .level_b, 32);
    }

    // Silk Choir. Two banks scan in opposite directions at different speeds.
    {
        const p = &patches[5];
        p.set(.{ .table_a = "Vox Drift", .pos_a = 460, .level_a = 72, .table_b = "Analog Arc", .pos_b = 405, .level_b = 32, .tune_b = 0, .fine_b = -8 });
        p.set(.{ .unison = 4, .detune = 16, .spread = 97, .noise = 3, .cutoff = 2600, .resonance = 12, .env_depth = 35, .drive = 8, .volume = 65 });
        p.set(.{ .attack = 700, .decay = 2430, .sustain = 79, .release = 3790, .mod_attack = 1290, .mod_decay = 1920, .mod_sustain = 51, .mod_release = 2840, .rate1 = 9, .rate2 = 17 });
        p.route(.lfo1, .pos_a, 30);
        p.route(.lfo2, .pos_b, -21);
        p.route(.pressure, .level_b, 18);
        p.route(.wheel, .cutoff, 37);
        p.route(.macro1, .pos_a, 30);
        p.route(.macro2, .drive, 24);
        p.route(.slide, .pan, 45);
    }

    // Glass Tide. The second voice swells after the first, a fifth above.
    {
        const p = &patches[6];
        p.set(.{ .table_a = "Glass Bell", .pos_a = 510, .level_a = 79, .warp_a = "Comb", .amount_a = 27 });
        p.set(.{ .table_b = "Pulse Loom", .pos_b = 345, .tune_b = 7, .level_b = 6, .fine_b = -4, .detune = 15, .spread = 95 });
        p.set(.{ .filter = "Notch", .cutoff = 1690, .resonance = 29, .env_depth = -26, .drive = 7, .volume = 64 });
        p.set(.{ .attack = 425, .decay = 3370, .sustain = 64, .release = 4950, .mod_attack = 1910, .mod_decay = 2250, .mod_sustain = 25, .mod_release = 2440, .rate1 = 13, .rate2 = 5 });
        p.route(.env, .level_b, 35);
        p.route(.lfo1, .pos_a, 31);
        p.route(.lfo2, .cutoff, 32);
        p.route(.wheel, .pos_b, 49);
        p.route(.macro1, .amount_a, 39);
        p.route(.macro2, .level_b, 30);
        p.route(.random, .pan, 24);
    }

    // Brass Arc. A slow filter attack opens the detuned pulse and saw pair.
    {
        const p = &patches[7];
        p.set(.{ .table_a = "Analog Arc", .pos_a = 493, .level_a = 68, .table_b = "Analog Arc", .pos_b = 759, .level_b = 48, .tune_b = 0, .fine_b = 8 });
        p.set(.{ .unison = 3, .detune = 8, .spread = 70, .cutoff = 880, .resonance = 27, .env_depth = 55, .drive = 17, .volume = 59 });
        p.set(.{ .attack = 36, .decay = 710, .sustain = 75, .release = 364, .mod_attack = 123, .mod_decay = 614, .mod_sustain = 39, .mod_release = 332, .rate1 = 45 });
        p.route(.lfo1, .pos_b, 14);
        p.route(.velocity, .cutoff, 13);
        p.route(.wheel, .cutoff, 41);
        p.route(.macro1, .pos_a, 39);
        p.route(.macro2, .resonance, 33);
    }

    // Needle Lead. A shifted upper harmonic cuts through a narrower saw.
    {
        const p = &patches[8];
        p.set(.{ .table_a = "Analog Arc", .pos_a = 636, .level_a = 76, .table_b = "Solar Wind", .pos_b = 85, .level_b = 23, .warp_b = "Shift", .amount_b = 6 });
        p.set(.{ .voices = 1, .unison = 2, .detune = 10, .spread = 53, .bend = 7, .cutoff = 2500, .resonance = 36, .env_depth = 36, .drive = 29, .volume = 59 });
        p.set(.{ .attack = 6, .decay = 510, .sustain = 84, .release = 205, .mod_attack = 6, .mod_decay = 510, .mod_sustain = 16, .rate1 = 580, .rate2 = 82 });
        p.route(.lfo2, .pos_b, 11);
        p.route(.pressure, .cutoff, 31);
        p.route(.wheel, .level_b, 24);
        p.route(.macro1, .amount_b, 22);
        p.route(.macro2, .drive, 50);
    }

    // Orbit Pluck. A per-note pan offset and a quick pulse-width sweep.
    {
        const p = &patches[9];
        p.set(.{ .table_a = "Pulse Loom", .pos_a = 153, .level_a = 80, .table_b = "Analog Arc", .pos_b = 231, .level_b = 17, .fine_b = -5 });
        p.set(.{ .unison = 2, .detune = 6, .cutoff = 1690, .resonance = 26, .env_depth = 46, .drive = 16, .volume = 64 });
        p.set(.{ .attack = 1, .decay = 594, .sustain = 7, .release = 319, .mod_attack = 1, .mod_decay = 278, .mod_sustain = 0, .mod_release = 215, .velocity = 80 });
        p.route(.env, .pos_a, 68);
        p.route(.random, .pan, 44);
        p.route(.velocity, .pos_b, 18);
        p.route(.wheel, .resonance, 25);
        p.route(.macro1, .cutoff, 31);
        p.route(.macro2, .level_b, 27);
    }

    // Static Bloom. Ring sidebands with a bright noise layer and moving pan.
    {
        const p = &patches[10];
        p.set(.{ .table_a = "Solar Wind", .pos_a = 430, .level_a = 69, .table_b = "Fold Engine", .pos_b = 127, .tune_b = 7, .fine_b = -11, .level_b = 29 });
        p.set(.{ .cross = "Ring", .depth = 45, .noise = 12, .unison = 3, .detune = 20, .spread = 95 });
        p.set(.{ .filter = "Band pass", .cutoff = 1280, .resonance = 39, .drive = 26, .env_depth = 22, .volume = 72 });
        p.set(.{ .attack = 337, .decay = 1740, .sustain = 62, .release = 2290, .mod_attack = 1440, .mod_decay = 940, .mod_sustain = 51, .mod_release = 1250, .rate1 = 26, .rate2 = 48 });
        p.route(.lfo1, .pos_a, 34);
        p.route(.lfo2, .pan, 44);
        p.route(.env, .depth, 31);
        p.route(.wheel, .pos_b, 24);
        p.route(.macro1, .cutoff, 34);
        p.route(.macro2, .depth, -45);
    }
    patches[11].set(.{ .table_a = "Analog Arc", .pos_a = 0, .level_a = 78, .table_b = "Analog Arc", .pos_b = 0, .tune_b = 0, .level_b = 0, .unison = 1, .detune = 0, .filter = "Bypass", .drive = 0, .env_depth = 0, .attack = 4, .sustain = 100, .release = 80, .volume = 61 });

    // Strike. Four bass voices followed by leads, tuned percussion and pulses.
    // Pocket Sub. A short burst a fifth above the octave simulates a pick.
    {
        const p = &patches[12];
        p.set(.{ .table_a = "Analog Arc", .pos_a = 175, .level_a = 53, .table_b = "Pulse Loom", .pos_b = 291, .tune_b = 19, .level_b = 3 });
        p.set(.{ .voices = 1, .unison = 1, .sub = 61, .cutoff = 352, .resonance = 8, .env_depth = 36, .drive = 9, .volume = 58, .velocity = 46 });
        p.set(.{ .attack = 2, .decay = 324, .sustain = 71, .release = 72, .mod_attack = 1, .mod_decay = 79, .mod_sustain = 0, .mod_release = 52 });
        p.route(.env, .level_b, 36);
        p.route(.env, .pitch, 5);
        p.route(.key, .cutoff, 42);
        p.route(.pressure, .pos_a, 26);
        p.route(.slide, .cutoff, 19);
        p.route(.macro1, .level_b, 22);
        p.route(.macro1, .cutoff, 20);
        p.route(.macro2, .drive, 31);
        p.route(.macro2, .volume, -11);
    }
    // Acid Ribbon. The pulse opens against the decaying resonance accent.
    {
        const p = &patches[13];
        p.set(.{ .table_a = "Analog Arc", .pos_a = 855, .level_a = 73, .table_b = "Solar Wind", .pos_b = 160, .tune_b = 0, .level_b = 23 });
        p.set(.{ .voices = 1, .unison = 1, .bend = 12, .cutoff = 389, .resonance = 61, .env_depth = 57, .drive = 41, .volume = 54, .velocity = 28 });
        p.set(.{ .attack = 2, .decay = 298, .sustain = 55, .release = 64, .mod_attack = 2, .mod_decay = 269, .mod_sustain = 2, .mod_release = 72 });
        p.route(.env, .pos_a, -32);
        p.route(.velocity, .resonance, 12);
        p.route(.wheel, .cutoff, 49);
        p.route(.pressure, .drive, 32);
        p.route(.timbre, .pos_b, 52);
        p.route(.macro1, .cutoff, 26);
        p.route(.macro2, .resonance, -42);
        p.route(.macro2, .level_b, 27);
    }
    // Twin Motor. Contrary beating in the upper voices, with a centered sub.
    {
        const p = &patches[14];
        p.set(.{ .table_a = "Analog Arc", .pos_a = 493, .level_a = 64, .fine_a = -16, .table_b = "Fold Engine", .pos_b = 323, .tune_b = 0, .fine_b = 17, .level_b = 47 });
        p.set(.{ .voices = 2, .unison = 2, .detune = 8, .spread = 57, .sub = 36, .cutoff = 848, .resonance = 18, .env_depth = -12, .drive = 36, .volume = 53, .velocity = 42 });
        p.set(.{ .attack = 19, .decay = 505, .sustain = 91, .release = 143, .mod_attack = 184, .mod_decay = 712, .mod_sustain = 15, .rate1 = 57 });
        p.route(.lfo1, .pos_b, 19);
        p.route(.lfo1, .pos_a, -11);
        p.route(.pressure, .level_b, 24);
        p.route(.slide, .resonance, 28);
        p.route(.wheel, .cutoff, 24);
        p.route(.macro1, .cutoff, 42);
        p.route(.macro2, .pos_b, 39);
        p.route(.macro2, .drive, 23);
    }
    // Mouth Pop. Descending vowel, with a flat fundamental underneath.
    {
        const p = &patches[15];
        p.set(.{ .table_a = "Vox Drift", .pos_a = 161, .level_a = 86, .table_b = "Analog Arc", .pos_b = 43, .tune_b = -12, .level_b = 31 });
        p.set(.{ .unison = 1, .voices = 3, .cutoff = 1650, .resonance = 34, .env_depth = 36, .drive = 11, .volume = 67 });
        p.set(.{ .attack = 4, .decay = 481, .sustain = 36, .release = 92, .mod_attack = 13, .mod_decay = 333, .mod_sustain = 4, .mod_release = 140 });
        p.route(.env, .pos_a, 71);
        p.route(.velocity, .cutoff, 14);
        p.route(.slide, .pos_a, 41);
        p.route(.pressure, .resonance, 16);
        p.route(.macro1, .pos_a, 37);
        p.route(.macro2, .level_b, 26);
        p.route(.macro2, .pos_b, 20);
    }
    // Razor Wire. Leave the low voice unshifted for pitch stability.
    {
        const p = &patches[16];
        p.set(.{ .table_a = "Pulse Loom", .pos_a = 740, .level_a = 73, .table_b = "Analog Arc", .pos_b = 464, .level_b = 21, .tune_b = 0, .warp_b = "Shift", .amount_b = 3 });
        p.set(.{ .voices = 1, .unison = 2, .detune = 6, .spread = 56, .bend = 5, .cutoff = 3300, .resonance = 26, .env_depth = -17, .drive = 31, .volume = 60, .velocity = 48 });
        p.set(.{ .attack = 8, .decay = 752, .sustain = 82, .release = 223, .mod_attack = 44, .mod_decay = 441, .mod_sustain = 8, .rate1 = 512 });
        p.route(.lfo1, .pitch, 1);
        p.route(.pressure, .level_b, 33);
        p.route(.pressure, .cutoff, 17);
        p.route(.timbre, .amount_b, 16);
        p.route(.wheel, .pos_a, -50);
        p.route(.macro1, .amount_b, 18);
        p.route(.macro2, .pos_a, -53);
        p.route(.macro2, .drive, 28);
    }
    // Redline. Pressure and wheel drive the two oscillators in opposite directions.
    {
        const p = &patches[17];
        p.set(.{ .table_a = "Fold Engine", .pos_a = 213, .level_a = 78, .table_b = "Analog Arc", .pos_b = 199, .level_b = 12, .tune_b = 12, .fine_b = 3, .cross = "Phase", .depth = 5 });
        p.set(.{ .voices = 1, .unison = 3, .detune = 13, .spread = 87, .bend = 12, .cutoff = 4210, .resonance = 17, .env_depth = 18, .drive = 21, .volume = 56 });
        p.set(.{ .attack = 11, .decay = 626, .sustain = 80, .release = 175, .mod_attack = 2, .mod_decay = 122, .mod_sustain = 0, .rate1 = 91 });
        p.route(.env, .depth, 10);
        p.route(.lfo1, .pos_a, 6);
        p.route(.pressure, .pos_a, 38);
        p.route(.wheel, .pos_b, -19);
        p.route(.slide, .pan, 37);
        p.route(.macro1, .depth, 19);
        p.route(.macro1, .pos_a, 19);
        p.route(.macro2, .level_b, 46);
    }
    // Rosewood. A woody strike at four times the key frequency.
    {
        const p = &patches[18];
        p.set(.{ .table_a = "Analog Arc", .pos_a = 88, .level_a = 74, .table_b = "Analog Arc", .pos_b = 26, .level_b = 1, .tune_b = 24, .fine_b = 18, .cross = "TZFM", .depth = 1 });
        p.set(.{ .unison = 1, .cutoff = 2360, .resonance = 11, .env_depth = 30, .drive = 6, .volume = 68, .velocity = 88 });
        p.set(.{ .attack = 1, .decay = 751, .sustain = 0, .release = 334, .mod_attack = 1, .mod_decay = 96, .mod_sustain = 0, .mod_release = 67 });
        p.route(.env, .depth, 46);
        p.route(.env, .level_b, 27);
        p.route(.velocity, .depth, 8);
        p.route(.key, .cutoff, 35);
        p.route(.timbre, .pos_a, 31);
        p.route(.random, .pan, 14);
        p.route(.macro1, .depth, 26);
        p.route(.macro2, .pos_a, 23);
    }
    // Pinwheel. Three pan cycles against four filter sweeps.
    {
        const p = &patches[19];
        p.set(.{ .table_a = "Solar Wind", .pos_a = 308, .level_a = 76, .table_b = "Pulse Loom", .pos_b = 467, .level_b = 28, .tune_b = 7, .fine_b = -4 });
        p.set(.{ .unison = 2, .detune = 9, .spread = 54, .cutoff = 1440, .resonance = 39, .env_depth = 16, .drive = 13, .volume = 64 });
        p.set(.{ .attack = 8, .decay = 635, .sustain = 67, .release = 355, .mod_attack = 95, .mod_decay = 360, .mod_sustain = 26, .shape1 = "Triangle", .rate1 = 300, .shape2 = "Sine", .rate2 = 400 });
        p.route(.lfo1, .pan, 64);
        p.route(.lfo2, .cutoff, 26);
        p.route(.lfo2, .level_b, 19);
        p.route(.pressure, .drive, 24);
        p.route(.slide, .pos_b, 38);
        p.route(.macro1, .pos_a, 43);
        p.route(.macro2, .resonance, -29);
        p.route(.macro2, .cutoff, 25);
    }
    // Copper Tine. An inharmonic strike resolves to a softer bell.
    {
        const p = &patches[20];
        p.set(.{ .table_a = "Glass Bell", .pos_a = 252, .level_a = 80, .table_b = "Analog Arc", .pos_b = 87, .tune_b = 16, .fine_b = 29, .level_b = 0, .cross = "Ring", .depth = 7 });
        p.set(.{ .unison = 1, .cutoff = 4890, .resonance = 14, .env_depth = 22, .drive = 10, .volume = 69, .velocity = 81 });
        p.set(.{ .attack = 2, .decay = 1560, .sustain = 11, .release = 827, .mod_attack = 1, .mod_decay = 442, .mod_sustain = 0, .mod_release = 290 });
        p.route(.env, .depth, 56);
        p.route(.velocity, .pos_a, 19);
        p.route(.key, .pan, 61);
        p.route(.wheel, .pos_b, 30);
        p.route(.pressure, .cutoff, 21);
        p.route(.timbre, .depth, 17);
        p.route(.macro1, .depth, 34);
        p.route(.macro2, .cutoff, -43);
        p.route(.macro2, .drive, 12);
    }
    // Nylon Flick. Thumb attack crosses into a hollow, gently detuned body.
    {
        const p = &patches[21];
        p.set(.{ .table_a = "Pulse Loom", .pos_a = 311, .level_a = 67, .warp_a = "Comb", .amount_a = 16, .table_b = "Analog Arc", .pos_b = 273, .level_b = 37, .tune_b = 0, .fine_b = 3 });
        p.set(.{ .unison = 1, .noise = 2, .cutoff = 1510, .resonance = 17, .env_depth = 51, .drive = 8, .volume = 63, .velocity = 82 });
        p.set(.{ .attack = 2, .decay = 1070, .sustain = 6, .release = 253, .mod_attack = 1, .mod_decay = 161, .mod_sustain = 0, .mod_release = 113 });
        p.route(.env, .pos_a, 51);
        p.route(.velocity, .cutoff, 20);
        p.route(.random, .pan, 19);
        p.route(.pressure, .level_b, 19);
        p.route(.slide, .amount_a, 27);
        p.route(.macro1, .amount_a, 44);
        p.route(.macro2, .level_b, 29);
        p.route(.macro2, .cutoff, -18);
    }
    // Octave Relay. A two-Hz crossfade moves between octaves.
    {
        const p = &patches[22];
        p.set(.{ .table_a = "Analog Arc", .pos_a = 685, .level_a = 45, .table_b = "Vox Drift", .pos_b = 350, .level_b = 46, .tune_b = 12 });
        p.set(.{ .unison = 2, .detune = 5, .spread = 83, .cutoff = 2090, .resonance = 21, .env_depth = 15, .drive = 16, .volume = 62 });
        p.set(.{ .attack = 7, .decay = 440, .sustain = 89, .release = 174, .shape1 = "Sine", .rate1 = 200, .shape2 = "Triangle", .rate2 = 50 });
        p.route(.lfo1, .level_a, 40);
        p.route(.lfo1, .level_b, -40);
        p.route(.lfo2, .pos_b, 24);
        p.route(.lfo2, .pan, 27);
        p.route(.pressure, .cutoff, 27);
        p.route(.slide, .pos_b, 21);
        p.route(.macro1, .pos_a, 30);
        p.route(.macro2, .cutoff, 41);
    }
    // Voltage Tom. A fast pitch fall settles onto the played key.
    {
        const p = &patches[23];
        p.set(.{ .table_a = "Analog Arc", .pos_a = 101, .level_a = 77, .table_b = "Fold Engine", .pos_b = 367, .tune_b = 10, .level_b = 3, .sub = 21, .noise = 3 });
        p.set(.{ .voices = 4, .unison = 1, .cutoff = 1010, .resonance = 23, .env_depth = 46, .drive = 25, .volume = 59 });
        p.set(.{ .attack = 1, .decay = 577, .sustain = 0, .release = 307, .mod_attack = 1, .mod_decay = 85, .mod_sustain = 0, .mod_release = 58 });
        p.route(.env, .pitch, 66);
        p.route(.env, .level_b, 41);
        p.route(.velocity, .drive, 22);
        p.route(.random, .pan, 9);
        p.route(.timbre, .pos_b, 47);
        p.route(.macro1, .pitch, -33);
        p.route(.macro2, .cutoff, 31);
        p.route(.macro2, .level_b, 13);
    }

    // Swell. Bowed textures, wind and keys with longer, evolving releases.
    // Halo Strings. A slow pulse-width variation underneath the octave string.
    {
        const p = &patches[24];
        p.set(.{ .table_a = "Analog Arc", .pos_a = 509, .level_a = 65, .table_b = "Analog Arc", .pos_b = 709, .level_b = 18, .tune_b = 12, .fine_b = -9 });
        p.set(.{ .unison = 4, .detune = 15, .spread = 96, .noise = 2, .cutoff = 2050, .resonance = 13, .env_depth = 34, .drive = 6, .volume = 57, .velocity = 52 });
        p.set(.{ .attack = 346, .decay = 1960, .sustain = 86, .release = 2410, .mod_attack = 740, .mod_decay = 1850, .mod_sustain = 46, .mod_release = 1840, .rate1 = 19, .rate2 = 27 });
        p.route(.lfo1, .pos_a, 12);
        p.route(.lfo2, .pos_b, 19);
        p.route(.random, .pan, 13);
        p.route(.wheel, .level_b, 31);
        p.route(.pressure, .cutoff, 26);
        p.route(.slide, .pan, 34);
        p.route(.macro1, .pos_a, 25);
        p.route(.macro2, .cutoff, -33);
    }
    // Reed Air. Low vibrato and a small breath layer support pressure-controlled FM.
    {
        const p = &patches[25];
        p.set(.{ .table_a = "Vox Drift", .pos_a = 279, .level_a = 74, .table_b = "Analog Arc", .pos_b = 61, .tune_b = 12, .level_b = 4, .cross = "TZFM", .depth = 5 });
        p.set(.{ .voices = 4, .unison = 1, .noise = 8, .cutoff = 2390, .resonance = 27, .env_depth = 16, .drive = 12, .volume = 66, .velocity = 58 });
        p.set(.{ .attack = 81, .decay = 816, .sustain = 76, .release = 284, .mod_attack = 29, .mod_decay = 561, .mod_sustain = 12, .rate1 = 510, .rate2 = 31 });
        p.route(.lfo1, .pitch, 1);
        p.route(.lfo2, .pos_a, 7);
        p.route(.env, .volume, 12);
        p.route(.pressure, .depth, 24);
        p.route(.timbre, .cutoff, 27);
        p.route(.wheel, .pos_a, 38);
        p.route(.macro1, .pos_a, 41);
        p.route(.macro2, .depth, 21);
    }
    // Lantern Choir. A high, dispersed bell fades in under sustained vowels.
    {
        const p = &patches[26];
        p.set(.{ .table_a = "Vox Drift", .pos_a = 329, .level_a = 78, .table_b = "Glass Bell", .pos_b = 467, .tune_b = 12, .fine_b = 7, .level_b = 8, .warp_b = "Disperse", .amount_b = 31 });
        p.set(.{ .unison = 3, .detune = 9, .spread = 87, .cutoff = 3160, .resonance = 13, .env_depth = 16, .drive = 6, .volume = 62 });
        p.set(.{ .attack = 615, .decay = 2720, .sustain = 74, .release = 4200, .mod_attack = 2170, .mod_decay = 2950, .mod_sustain = 48, .mod_release = 3560, .rate1 = 8, .rate2 = 21 });
        p.route(.env, .level_b, 21);
        p.route(.lfo1, .pos_a, 19);
        p.route(.lfo2, .pan, 19);
        p.route(.pressure, .level_a, 18);
        p.route(.slide, .pos_b, -34);
        p.route(.macro1, .pos_a, 44);
        p.route(.macro2, .level_b, 31);
        p.route(.macro2, .amount_b, 46);
    }
    // Aurora Fifth. The triangle LFO moves the lower spectrum through the fifth.
    {
        const p = &patches[27];
        p.set(.{ .table_a = "Solar Wind", .pos_a = 406, .level_a = 68, .warp_a = "Stretch", .amount_a = 9, .table_b = "Analog Arc", .pos_b = 358, .tune_b = 7, .fine_b = 3, .level_b = 26 });
        p.set(.{ .unison = 3, .detune = 18, .spread = 98, .cutoff = 1830, .resonance = 24, .env_depth = 41, .drive = 9, .volume = 64, .velocity = 53 });
        p.set(.{ .attack = 287, .decay = 3080, .sustain = 73, .release = 3060, .mod_attack = 966, .mod_decay = 2090, .mod_sustain = 37, .mod_release = 2510, .shape1 = "Triangle", .rate1 = 13, .rate2 = 24 });
        p.route(.lfo1, .pos_a, 28);
        p.route(.lfo2, .pos_b, -16);
        p.route(.wheel, .cutoff, 27);
        p.route(.pressure, .drive, 16);
        p.route(.timbre, .amount_a, 21);
        p.route(.macro1, .level_b, 37);
        p.route(.macro1, .level_a, -17);
        p.route(.macro2, .amount_a, 32);
        p.route(.macro2, .pos_b, 37);
    }
    // Dusk Keys. Short modulation decay leaves a softly beating triangle.
    {
        const p = &patches[28];
        p.set(.{ .table_a = "Analog Arc", .pos_a = 224, .level_a = 68, .table_b = "Glass Bell", .pos_b = 101, .tune_b = 12, .fine_b = 6, .level_b = 6 });
        p.set(.{ .unison = 2, .detune = 5, .spread = 71, .cutoff = 1790, .resonance = 11, .env_depth = 21, .drive = 8, .volume = 63, .velocity = 79 });
        p.set(.{ .attack = 17, .decay = 2530, .sustain = 29, .release = 1180, .mod_attack = 4, .mod_decay = 731, .mod_sustain = 0, .mod_release = 451, .rate1 = 384, .rate2 = 192 });
        p.route(.env, .level_b, 21);
        p.route(.velocity, .pos_b, 39);
        p.route(.lfo1, .volume, 9);
        p.route(.lfo2, .pan, 22);
        p.route(.pressure, .cutoff, 21);
        p.route(.timbre, .pos_a, 17);
        p.route(.macro1, .level_b, 26);
        p.route(.macro2, .pos_a, 24);
        p.route(.macro2, .drive, 18);
    }
    // Tape Organ. Raise the upper drawbar to bring in a twelfth.
    {
        const p = &patches[29];
        p.set(.{ .table_a = "Analog Arc", .pos_a = 123, .level_a = 70, .table_b = "Analog Arc", .pos_b = 88, .tune_b = 19, .fine_b = 2, .level_b = 18, .sub = 21 });
        p.set(.{ .unison = 1, .cutoff = 2940, .resonance = 6, .env_depth = 19, .drive = 12, .volume = 58, .velocity = 20 });
        p.set(.{ .attack = 9, .decay = 521, .sustain = 98, .release = 164, .mod_attack = 1, .mod_decay = 149, .mod_sustain = 0, .rate1 = 71, .shape2 = "Sine", .rate2 = 561 });
        p.route(.env, .pos_b, 33);
        p.route(.lfo1, .pitch, 1);
        p.route(.lfo2, .pan, 27);
        p.route(.lfo2, .volume, 5);
        p.route(.wheel, .cutoff, 32);
        p.route(.pressure, .pos_a, 14);
        p.route(.slide, .pan, 40);
        p.route(.macro1, .level_b, 33);
        p.route(.macro2, .drive, 24);
        p.route(.macro2, .pos_a, 23);
    }
    // Wire Bow. A soft saw into a narrow, pressure-sensitive comb.
    {
        const p = &patches[30];
        p.set(.{ .table_a = "Analog Arc", .pos_a = 473, .level_a = 68, .warp_a = "Comb", .amount_a = 13, .table_b = "Fold Engine", .pos_b = 137, .tune_b = 0, .fine_b = -4, .level_b = 19, .noise = 4 });
        p.set(.{ .unison = 2, .detune = 4, .spread = 43, .cutoff = 1890, .resonance = 33, .env_depth = 28, .drive = 15, .volume = 63 });
        p.set(.{ .attack = 139, .decay = 1230, .sustain = 86, .release = 608, .mod_attack = 49, .mod_decay = 660, .mod_sustain = 9, .mod_release = 327, .rate1 = 489 });
        p.route(.lfo1, .pitch, 1);
        p.route(.env, .level_b, 18);
        p.route(.pressure, .pos_b, 47);
        p.route(.pressure, .drive, 22);
        p.route(.slide, .amount_a, 27);
        p.route(.wheel, .cutoff, 27);
        p.route(.macro1, .amount_a, 42);
        p.route(.macro2, .level_b, 33);
    }
    // Prism Fog. A high-pass wash leaves space for a second instrument below.
    {
        const p = &patches[31];
        p.set(.{ .table_a = "Glass Bell", .pos_a = 652, .level_a = 78, .warp_a = "Disperse", .amount_a = -41, .table_b = "Solar Wind", .pos_b = 437, .tune_b = 12, .fine_b = -14, .level_b = 30 });
        p.set(.{ .unison = 4, .detune = 23, .spread = 94, .filter = "High pass", .cutoff = 590, .resonance = 20, .env_depth = 29, .drive = 6, .volume = 65, .noise = 4 });
        p.set(.{ .attack = 810, .decay = 2380, .sustain = 62, .release = 5360, .mod_attack = 2960, .mod_decay = 1800, .mod_sustain = 18, .mod_release = 3740, .rate1 = 6, .rate2 = 27 });
        p.route(.lfo1, .pos_b, 36);
        p.route(.lfo2, .pan, 35);
        p.route(.random, .pos_a, 14);
        p.route(.slide, .amount_a, 62);
        p.route(.pressure, .level_b, 21);
        p.route(.wheel, .cutoff, 19);
        p.route(.macro1, .cutoff, -24);
        p.route(.macro1, .amount_a, 53);
        p.route(.macro2, .level_b, 34);
        p.route(.macro2, .pos_b, 24);
    }
    // Lunar Flute. Breath precedes the octave partial.
    {
        const p = &patches[32];
        p.set(.{ .table_a = "Analog Arc", .pos_a = 77, .level_a = 72, .table_b = "Vox Drift", .pos_b = 105, .tune_b = 12, .level_b = 7, .noise = 8 });
        p.set(.{ .voices = 2, .unison = 1, .bend = 4, .cutoff = 2330, .resonance = 21, .env_depth = 34, .drive = 3, .volume = 65, .velocity = 56 });
        p.set(.{ .attack = 59, .decay = 709, .sustain = 85, .release = 306, .mod_attack = 239, .mod_decay = 449, .mod_sustain = 39, .rate1 = 573 });
        p.route(.env, .level_b, 19);
        p.route(.lfo1, .pitch, 1);
        p.route(.key, .cutoff, 34);
        p.route(.pressure, .volume, 19);
        p.route(.slide, .pos_b, 48);
        p.route(.slide, .level_b, 16);
        p.route(.macro1, .pos_a, 19);
        p.route(.macro2, .level_b, 27);
        p.route(.macro2, .cutoff, 23);
    }
    // Slow Orbit. Asymmetric pulse widths over a moving notch.
    {
        const p = &patches[33];
        p.set(.{ .table_a = "Pulse Loom", .pos_a = 431, .level_a = 71, .table_b = "Vox Drift", .pos_b = 601, .tune_b = 0, .fine_b = 11, .level_b = 37, .cross = "Ring", .depth = 19 });
        p.set(.{ .unison = 3, .detune = 12, .spread = 62, .filter = "Notch", .cutoff = 2090, .resonance = 41, .env_depth = -41, .drive = 9, .volume = 60 });
        p.set(.{ .attack = 486, .decay = 3030, .sustain = 76, .release = 2860, .mod_attack = 1590, .mod_decay = 2810, .mod_sustain = 12, .mod_release = 1940, .rate1 = 16, .rate2 = 11 });
        p.route(.lfo1, .pan, 55);
        p.route(.lfo1, .pos_a, -36);
        p.route(.lfo2, .pos_b, 31);
        p.route(.lfo2, .cutoff, -29);
        p.route(.timbre, .resonance, 17);
        p.route(.pressure, .depth, 22);
        p.route(.macro1, .depth, 48);
        p.route(.macro2, .cutoff, 29);
        p.route(.macro2, .pos_b, -21);
    }
    // Pipe Current. A hollow fundamental with a playable octave reed.
    {
        const p = &patches[34];
        p.set(.{ .table_a = "Analog Arc", .pos_a = 738, .level_a = 58, .table_b = "Vox Drift", .pos_b = 446, .tune_b = 12, .fine_b = 2, .level_b = 19, .sub = 19 });
        p.set(.{ .unison = 2, .detune = 6, .spread = 51, .cutoff = 1220, .resonance = 14, .env_depth = 12, .drive = 8, .volume = 59, .velocity = 32 });
        p.set(.{ .attack = 108, .decay = 1180, .sustain = 97, .release = 1320, .mod_attack = 31, .mod_decay = 610, .mod_sustain = 5, .rate1 = 335 });
        p.route(.env, .pos_b, 34);
        p.route(.key, .cutoff, 47);
        p.route(.lfo1, .volume, 5);
        p.route(.pressure, .level_b, 21);
        p.route(.slide, .pos_a, 19);
        p.route(.wheel, .cutoff, 31);
        p.route(.macro1, .pos_a, -37);
        p.route(.macro2, .level_b, 31);
        p.route(.macro2, .pos_b, -27);
    }
    // Deep Field. Dark octave bed and a slowly emerging spectral halo.
    {
        const p = &patches[35];
        p.set(.{ .table_a = "Fold Engine", .pos_a = 221, .level_a = 63, .tune_a = -12, .table_b = "Solar Wind", .pos_b = 286, .tune_b = 0, .fine_b = -5, .warp_b = "Stretch", .amount_b = -17, .level_b = 18 });
        p.set(.{ .unison = 3, .detune = 14, .spread = 91, .cutoff = 1230, .resonance = 27, .env_depth = 26, .drive = 11, .volume = 56, .velocity = 44 });
        p.set(.{ .attack = 908, .decay = 4560, .sustain = 79, .release = 6130, .mod_attack = 3720, .mod_decay = 4160, .mod_sustain = 34, .mod_release = 5330, .rate1 = 5, .rate2 = 9 });
        p.route(.lfo1, .pos_a, 14);
        p.route(.lfo2, .pos_b, 26);
        p.route(.env, .level_b, 27);
        p.route(.wheel, .amount_b, 35);
        p.route(.slide, .pan, 34);
        p.route(.pressure, .drive, 16);
        p.route(.macro1, .level_a, 28);
        p.route(.macro1, .cutoff, -19);
        p.route(.macro2, .cutoff, 43);
        p.route(.macro2, .level_b, 24);
    }
    break :blk patches;
};

pub fn preview(n: usize) struct { bank: usize, pos: f32 } {
    const values = programs[n].values;
    return .{ .bank = @intCast(values[P.ix(.table_a)]), .pos = @as(f32, @floatFromInt(values[P.ix(.pos_a)])) / 1000 };
}

pub fn match(m: *const Module, hint: usize) ?usize {
    outer: for (0..programs.len) |offset| {
        const j = (hint + offset) % programs.len;
        for (programs[j].values, 0..) |v, i| if (m.get(i) != v) continue :outer;
        return j;
    }
    return null;
}
