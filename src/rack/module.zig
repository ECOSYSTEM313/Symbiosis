//! The modules of the rack. The main thread creates and destroys them. While a
//! plan is in use, only the audio thread touches anything but `params`, `rides`
//! and `level`.
const std = @import("std");
const Wide = @import("wide").Value;
const grain = @import("grain");
const synth = @import("synth");
const sig = @import("signal.zig");
const Track = @import("track.zig");
pub const Tape = @import("tape.zig");
const Voices = @import("voices.zig");
const Voltage = @import("voltage.zig");
const Live = @import("live_tools.zig");
const CvInput = @import("cv_input.zig");
const drums = @import("drums");
const fx = @import("fx");
const midi = @import("midi");
const Drum = @import("drum.zig");
pub const Pocket = @import("pocket.zig");
pub const Parsec = @import("parsec.zig");
pub const Cl1Morph = @import("cl1_morph.zig");
pub const PolyKeys = @import("../instruments/poly/engine.zig");
pub const IonP8 = @import("ion_p8.zig");
pub const Wave16 = @import("wave16.zig");
pub const Nimbus = @import("nimbus.zig");
pub const SampleKeys = @import("sample_keys.zig");
const Vela08 = @import("vela08.zig");
const Reef = @import("reef.zig");
const Vintage = @import("vintage.zig");
const West = @import("west.zig");
const Quarry = @import("quarry.zig");
const Bench = @import("bench.zig");
pub const Works = @import("works.zig");
pub const Wilds = @import("wilds.zig");
pub const Cabinet = @import("devices/vesta1/utilities.zig");
pub const Marsh = @import("marsh.zig");
pub const Tuner = @import("tuner.zig");
pub const Macros = @import("macros.zig");
pub const Zones = @import("zones.zig");
pub const Courier = @import("courier.zig");
pub const Pigeon = @import("pigeon.zig");
pub const Starling = @import("starling.zig");
pub const SliceX4 = @import("slicex4.zig");
pub const Dice = @import("dice.zig");
pub const Plugin = @import("plugin.zig");
pub const Protein = @import("protein.zig");
const Signal = sig.Signal;
const Pair = sig.Pair;
const both = sig.both;
const Module = @This();

pub const Kind = enum { track, tape, arpeggiator, chord, scale, pitch, velocity, random, chance, note_length, note_echo, ratchet, euclid, flyway, voices, analog, fm, space, wavetable, terrain, granular, string, chip, arcade, katydid, aspen_grove, opal, ruby, tumbleweed, lark, ammonite, lyrebird, taproot, driftwood, gossamer, bulrush, chameleon, model_d, vesta1_vco, cem3340, ssm2030, discrete_vco, juno_dco, acid_vco, ms_vco, cem3394, sh101, reef, filter, z1_filter, ladder, vesta1_vcf, ssm2040, cem3320, sem_vcf, pole_vcf, ir3109, diode_ladder, korg35, adsr, rc_envelope, cem3310, vesta1_env, swoop, amp, ba662, cem3360, poly_mod, vector_mixer, vector_path, noise, ring_mod, fiddlehead, moonflower, foothills, dandelion, icicle, resin, mangrove, toad, walrus, shale, lamprey, rainfall, butte, dual_scope, coin_gate, volt_recorder, clock_multiplier, orb_weaver, cicada, stepping_stones, beaver, estuary, whirlpool, braided_river, dragonfly, beehive, centipede, switchback, crossroads, burst_gate, melody_walker, quad_phase_lfo, twin_tied_filter, mix, delay, input, outward, grain, channel, out, drums, vampyre, mutant_snare, dark_wizard, monster_clap, monster_hat, butterfly_snare, butterfly_fm, butterfly_fx, ton618, tree_of_life, water_temple, stone_temple, neutron_death, butterfly_nest, wolf16, bullfrog, comet, pine_cone, scorpion, lfo, color, transient, eq8, eq3, passive_eq, auto_filter, filter_bank, filter_cube, tuned_bands, utility, compressor, vintage_comp, dual_compressor, five_band_comp, spectral_comp, river_stone, drawn_ducker, procyon, sirius, polaris, regulus, scorpius, altair, spica, algol, capella, canopus, deneb, arcturus, perseids, almanac, gate, limiter, microdynamics, clipper, bass_manager, multiband, drum_bus, console, loudness, preamp, tape_machine, saturator, kiln, pedal, fuzz_pedals, tube_amp, mic_cabinet, twin_buttes, two_whales, wildfire, crusher, bit_logic, garnet, erosion, chorus, bbd_chorus, tall_grass, flanger, jet_stream, tape_wobble, phaser, auto_pan, maple_seed, drawn_steps, shifter, echo, twin_delay, pollen, echo_canyon, oil_can, horizon80, cricket, mockingbird, reverb, crystal_caves, great_basin, cistern, frozen_lake, hot_spring, chamber, vesper80, fossil, sapphire, spectral_freeze, beat_repeat, dice, memory_scramble, time_bender, resonators, cobweb, body, vocoder, vox330, howler, nightingale, dawn, kelpie, still_water, denoiser, foghorn, utterance, narrator, pitch_map, amethyst, wolf_space, elder_bus, z1_chain, starling, protein_osc, protein_filter, protein_effect, protein_control, plugin, tuner, macros, zones, blend, universal_lfo, curve_lab, wave_morph, phase_bank, random_walk, function_generator, rhythm_shaper, harmonic_lfo, motion_field, gravity, orbit, pendulum, swarm, springs, wind, ripple, attractor, logistic, fractal, cellular, reaction, henon, topology, chaos_network, evolution, forest, colony, mycelium, predator, migration, growth, emergence, gravity_seq, markov_seq, memory_seq, euclid_seq, orbit_seq, phase_seq, cell_seq, phrase_seq, motion_mixer, quantizer, slew, comparator, math_lab, audio_analysis, state_grid, mod_matrix, pigeon, courier, cv_out, cv_in, trident, geyser, spillway, headwaters, dust_kick, dust_snare, dust_hat, pulsar_kick, pulsar_snare, drumskin, fm1_pocket, fm1_analog, fm1_lofi, fm1_noise, fm1_phase, fm1_trio, fm1_wheel, mega_parsec, nimbus, bare_vcf, logic_vcf, bridge_vcf, gas_tubes, tributary, river_delta, confluence, hammerhead, cowbird, razorbill, hailstone, starfall, taiga, gale, cinder, mantis, locust, coyote, boar, millipede, ricochet, flecks, shift_r8, fan_q7, gate_echo_d4, shuffle_s6, stutter_p4, polar_j2, compand_c8, cl1_morph, cl1_repeat, cl1_memory, rev, c2_saturation, c3_dynamics, wave16, slice_x4, ion_p8, c4_forge, d1_pressure, twin_lag, prism_cv, vesta1_steps, vesta1_relay, pluto1_vco, pluto1_vcf, pales3_tide, pales3_rise, pales3_glow, pales3_kite, pales3_dune, pales3_orbit, pales3_trace, pales3_mirage, pales3_prism, sample_keys, cardea6, fons4, consus7_random, consus7_vco, consus7_vca, consus7_ring, consus7_lpf, consus7_formant, consus7_stage, consus7_contour, consus7_hold, consus7_mixer, vu_core, vu_phase, vu_wave, vu_motion, vu_vector, vu_fold, vu_twin, vu_gate, vu_cloud, mn_core, mn_relay, mn_memory, mn_filter, rm_strike, rm_string, rm_bridge, rm_body, rm_saw, rm_contour, rm_bus, rm_sum, rm_poles, rm_modes, rm_gain, pr_core, pr_mix, pr_filter, pr_env, pr_amp, ap_core, ap_env, ap_window, ap_return, ap_motion, ap_space, leto, ceres, traveler, octavia, kf_hornet, kf_house, kf_bee, kf_ant, artemis, keys, mallet, fx_core, fx_air, fx_ring, fx_poles, fx_modes, fx_env, fx_gain, ve_core, ve_slope, ve_step, ve_math, ve_fold, ve_q, ve_phase, ve_gain, dx_osc, dx_lfo, dx_env, dx_sum, dx_vcf, dx_vca, st_osc, st_lfo, st_env, st_mix, st_vcf, st_vca, sc_osc, sc_lfo, sc_hold, sc_env, sc_ring, sc_vcf, sc_multi, sc_vca, de_motor, de_film, de_relay, de_pad, de_bank, de_life, de_bus, de_key, de_spring, de_tape, b21_bank, b21_voc, b21_caps, b21_asr, b21_phase, b21_shift, b21_osc, b21_shape, b21_clip, b21_ladder, b21_gain, b21_env, b21_svf, b21_noise, b21_hold, b21_pll, b21_walk, b21_rect, b21_clock, b21_seq, b21_quant, b21_cells, b21_matrix, dl_source, dl_env, dl_filter, ecofx4, harmonize80, copper_air80, cut_bloom80, dusk_choir80, reel_mist80, glass_nave80, canal_loop80, tide_relay80, fuzz701, wah701, arc_flange80, boost701, fuzz702, fuzz703, drive701, vibe701, chorus701, board_split, board_return, cinder_x, spiral_d2, velvet_sky80, loop_loom, fang_x, lathe, helix_f8, send_return, midi_scope, mpe_bend, pulse_follow, prism_16, relay_kick, relay_snare, relay_clap, relay_metal, relay_skin, macro_kick, macro_snare, macro_hat, macro_bell, pulse_kick, pulse_snare, pulse_toms, pulse_clap, pulse_hat, pulse_cymbal, compact_kick, compact_snare, compact_low_tom, compact_high_tom, compact_closed, compact_open, compact_cymbal, box_kick, box_snare, box_rim, box_low_conga, box_high_conga, box_closed, box_open, box_cymbal, box_tamb, box_maraca, box_metal, valve_kick, valve_tom, valve_temple, valve_wood, valve_clave, valve_triangle, valve_maraca, valve_brush, valve_cymbal, pulse_lab, array_partials, array_stack, array_binary, array_morph, array_shell, array_wires, array_impact, array_hybrid, surround51, cc_line, foundry_kick, foundry_snare, foundry_clap, foundry_hat, foundry_cymbal, foundry_tom };

/// Names that songs saved before the rename still carry, and the kind they now are.
pub const retired_kinds = [_]struct { old: [:0]const u8, now: Kind }{
    .{ .old = "sapsucker", .now = .burst_gate },
    .{ .old = "bowerbird", .now = .melody_walker },
    .{ .old = "water_strider", .now = .quad_phase_lfo },
    .{ .old = "damselfly", .now = .twin_tied_filter },
    .{ .old = "osprey", .now = .dual_scope },
    .{ .old = "jay", .now = .coin_gate },
    .{ .old = "parrot", .now = .volt_recorder },
    .{ .old = "nuthatch", .now = .clock_multiplier },
    .{ .old = "badlands", .now = .five_band_comp },
    .{ .old = "bull_elk", .now = .tube_amp },
    .{ .old = "caterpillar", .now = .drawn_steps },
    .{ .old = "geode", .now = .filter_cube },
    .{ .old = "hoarfrost", .now = .spectral_freeze },
    .{ .old = "hollow_log", .now = .mic_cabinet },
    .{ .old = "old_badger", .now = .vintage_comp },
    .{ .old = "oxbow", .now = .time_bender },
    .{ .old = "packrat", .now = .memory_scramble },
    .{ .old = "porcupine", .now = .fuzz_pedals },
    .{ .old = "rainbow", .now = .tuned_bands },
    .{ .old = "sandstone", .now = .passive_eq },
    .{ .old = "termite", .now = .bit_logic },
    .{ .old = "tundra", .now = .spectral_comp },
    .{ .old = "undertow", .now = .drawn_ducker },
    .{ .old = "wolverine", .now = .dual_compressor },
};

/// The kind named in a saved song, also under its name from before a rename.
pub fn kindNamed(name: []const u8) ?Kind {
    if (std.meta.stringToEnum(Kind, name)) |k| return k;
    for (retired_kinds) |r| if (std.mem.eql(u8, name, r.old)) return r.now;
    return null;
}
/// What a kind was first called. Plug-in identities and the numbers of their settings
/// follow from this word, so it stays when a kind gets another name.
pub fn word(kind: Kind) [:0]const u8 {
    for (retired_kinds) |r| if (r.now == kind) return r.old;
    return @tagName(kind);
}
pub const Port = struct { name: []const u8, type: sig.Type };
pub const Param = fx.Param;
/// `what` says in a few words what it is, and `words` are others to find it by.
pub const Descriptor = struct { name: []const u8, what: []const u8 = "", words: []const u8 = "", in: []const Port, out: []const Port, params: []const Param };
/// Jacks of a channel that lead to the returns, and the first of their knobs.
pub const Strip = @import("strip.zig");
pub const Analysis = @import("analysis.zig");
pub const Tap = @import("tap.zig");
pub const sends = 16;
/// A–D retain their original contiguous addresses. Use Strip.sendIndex
/// for an arbitrary slot since the desk controls precede E–P.
pub const first_send = 5;
const channel_out = blk: {
    @setEvalBranchQuota(10000);
    var ports: [1 + sends]Port = undefined;
    ports[0] = audio("Out");
    for (ports[1..], 0..) |*port, slot| port.* = audio(std.fmt.comptimePrint("Send {c}", .{'A' + slot}));
    break :blk ports;
};
pub const max_in = Plugin.ins.len;
/// Native ports have small indices. The upper half of a cable's input byte
/// names a knob without changing any existing jack address.
pub const cv_base: usize = 128;
comptime {
    std.debug.assert(max_in <= cv_base);
}

fn cv(name: []const u8) Port {
    return .{ .name = name, .type = .cv };
}
fn audio(name: []const u8) Port {
    return .{ .name = name, .type = .audio };
}
fn notes(name: []const u8) Port {
    return .{ .name = name, .type = .notes };
}
fn knob(name: []const u8, initial: i32) Param {
    return .{ .name = name, .initial = initial };
}
fn range(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial };
}
fn curved(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial, .log = true };
}
fn choice(name: []const u8, comptime labels: []const []const u8, initial: i32) Param {
    return .{ .name = name, .max = labels.len - 1, .initial = initial, .labels = labels };
}
/// A clip cannot move it.
fn held(p: Param) Param {
    var x = p;
    x.fixed = true;
    return x;
}
/// The pairs of an interface, and its channels in fours, as people count them.
pub const pair_names = blk: {
    @setEvalBranchQuota(200000);
    var all: [sig.pairs][]const u8 = undefined;
    for (&all, 0..) |*x, i| x.* = std.fmt.comptimePrint("{d}/{d}", .{ 2 * i + 1, 2 * i + 2 });
    break :blk all;
};
pub const bank = 4;
const banks = blk: {
    @setEvalBranchQuota(200000);
    var all: [sig.inputs / bank][]const u8 = undefined;
    for (&all, 0..) |*x, i| x.* = std.fmt.comptimePrint("{d} – {d}", .{ bank * i + 1, bank * i + bank });
    break :blk all;
};
/// What the jacks of the audio input are called, by its channels.
const way_names = blk: {
    @setEvalBranchQuota(300000);
    var all: [banks.len][ways.len][]const u8 = undefined;
    for (&all, 0..) |*names, i| for (names, ways) |*x, way| {
        const a = bank * i + way[0] + 1;
        x.* = if (way[0] == way[1]) std.fmt.comptimePrint("{d}", .{a}) else std.fmt.comptimePrint("{d}/{d}", .{ a, a + 1 });
    };
    break :blk all;
};
/// Every oscillator begins with these.
const pitch_params = [_]Param{ range("OCTAVE", -4, 4, 0), range("TUNE", -12, 12, 0), range("FINE", -100, 100, 0), knob("FM AMT", 0), range("MOD AMT", -100, 100, 50) };
const own = pitch_params.len;
/// The last jack is named after what it moves.
const lark_vowels = [_][]const u8{ "Ooh", "Oh", "Ah", "Eh", "Ee" };
fn named(comptime name: []const u8, comptime what: []const u8, comptime words: []const u8, comptime plain: Descriptor) Descriptor {
    var d = plain;
    d.name = name;
    d.what = what;
    d.words = words;
    return d;
}
fn oscillator(comptime name: []const u8, comptime target: []const u8, comptime params: []const Param) Descriptor {
    return .{ .name = name, .in = &.{ cv("Pitch"), cv("Gate"), cv("FM"), cv(target) }, .out = &.{audio("Out")}, .params = &(pitch_params ++ params[0..params.len].*) };
}
/// An oscillator that also hears how hard a key was hit.
fn struck(comptime target: []const u8, comptime params: []const Param) Descriptor {
    var d = oscillator("", target, params);
    d.in = &.{ cv("Pitch"), cv("Gate"), cv("FM"), cv(target), cv("Velo") };
    return d;
}
const fm_first_ratio = own + 9;
const fm_first_level = fm_first_ratio + synth.Fm.operators;
const fm_params = blk: {
    const ops = synth.Fm.operators;
    var a: [9 + 2 * ops]Param = undefined;
    a[0] = range("ALGO", 1, synth.Fm.algorithms, 4);
    a[1] = choice("WAVE", &.{ "Sine", "Triangle", "Saw", "Square", "Pulse", "Noise", "All wide", "All narrow", "Odd wide", "Odd narrow", "Res wide", "Res narrow" }, 0);
    a[2] = knob("MORPH", 0);
    a[3] = range("INDEX", 0, 200, 60);
    a[4] = knob("FEEDBACK", 0);
    a[5] = curved("DECAY MS", 1, 10000, 600);
    a[6] = knob("SUSTAIN", 40);
    a[7] = knob("SKIRT", 35);
    a[8] = knob("PEAK", 25);
    for (0..ops) |i| {
        // Half steps, so that 2 is the pitch of the note itself.
        a[9 + i] = range(std.fmt.comptimePrint("RATIO {d}", .{i + 1}), 1, 32, if (i % 2 == 0) 2 else 4);
        a[9 + ops + i] = knob(std.fmt.comptimePrint("LEVEL {d}", .{i + 1}), if (i < 4) 80 else 0);
    }
    break :blk a;
};
const arcade_first = 8;
const arcade_params = blk: {
    const ops = synth.Arcade.operators;
    var a: [arcade_first + 4 * ops]Param = undefined;
    a[0..arcade_first].* = .{
        choice("MODEL", &synth.Arcade.names, 0),
        choice("ALGO", &.{ "Chain", "Twin", "Stack", "Slots", "Branch", "Root", "Hybrid", "Wide" }, 1),
        .{ .name = "INDEX", .max = 140, .initial = 40, .digits = 1 },
        knob("FEEDBACK", 0),
        knob("COLOR", 35),
        range("SPREAD", -100, 100, 0),
        curved("ATTACK", 4, 10000, 4),
        curved("RELEASE", 4, 10000, 300),
    };
    for (0..ops) |i| {
        const o = a[arcade_first + 4 * i ..][0..4];
        const n = i + 1;
        // Zero is half the pitch of the note.
        o[0] = range(std.fmt.comptimePrint("RATIO {d}", .{n}), 0, 31, if (i == 2) 3 else 1);
        o[1] = knob(std.fmt.comptimePrint("LEVEL {d}", .{n}), 85);
        o[2] = curved(std.fmt.comptimePrint("DEC MS {d}", .{n}), 4, 10000, if (i % 2 == 0) 400 else 1500);
        o[3] = knob(std.fmt.comptimePrint("SUS {d}", .{n}), if (i % 2 == 0) 30 else 70);
    }
    break :blk a;
};
/// All keeps the original full-keyboard mode on the two instruments that
/// allocate their own notes independently of the modular voice cards.
pub const key_limit = held(choice("VOICES", &.{ "All", "Mono", "2", "3", "4", "5", "6", "7", "8" }, 0));
const grain_params = blk: {
    const shown = [_]grain.controls.Id{ .source, .position, .spray, .size, .density, .scan, .reverse, .width, .transpose, .cutoff, .drive, .reverb, .level, .drums, .sample_root };
    var a: [grain.controls.specs.len + 2]Param = undefined;
    for (a[0..grain.controls.specs.len], grain.controls.specs) |*p, s| p.* = .{ .name = s.name, .min = s.min, .max = s.max, .initial = s.initial, .labels = s.labels, .hidden = true };
    for (shown, [_][]const u8{ "SOURCE", "POSITION", "SPRAY", "SIZE", "DENSITY", "SCAN", "REVERSE", "WIDTH", "TUNE", "LOWPASS", "DRIVE", "REVERB", "CLOUD", "DRUMS", "ROOT" }) |id, name| {
        a[@backingInt(id)].name = name;
        a[@backingInt(id)].hidden = false;
    }
    // Keep the names used by saved patches and the plug-in parameter IDs.
    for ([_]grain.controls.Id{
        .freeze, .stretch, .speed,   .fit,
        .loop,   .grid,    .length,  .seed,
        .swing,  .ratchet, .max,     .vca,
        .gate,   .trigger, .fade_in, .fade_out,
        .fine,   .window,
    }) |id|
        a[@backingInt(id)].hidden = false;
    a[grain.controls.specs.len] = knob("TOUCH", 25);
    a[grain.controls.specs.len + 1] = key_limit;
    break :blk a;
};
/// What they are called, and what their numbers mean, is in the text of the Protein.
const protein_params = blk: {
    var a: [Protein.knobs]Param = undefined;
    for (&a, 1..) |*p, n| p.* = range(std.fmt.comptimePrint("KNOB {d}", .{n}), 0, Protein.full, Protein.full / 2);
    break :blk a;
};
const table = std.enums.EnumArray(Kind, Descriptor).initDefault(blk: {
    @setEvalBranchQuota(10000);
    break :blk .{ .name = "", .in = &.{}, .out = &.{}, .params = &.{} };
}, .{
    .track = .{ .name = "MIDI track", .in = &.{notes("In")}, .out = &.{ notes("All"), notes("Melody"), notes("Bass"), notes("Chords"), notes("Drums"), cv("Phase") }, .params = &.{} },
    .tape = .{ .name = "Audio track", .in = &.{audio("In")}, .out = &.{ audio("Out"), cv("Phase") }, .params = &.{choice("MONITOR", &.{ "Off", "On", "Auto" }, 1)} },
    .voices = .{ .name = "Voices", .in = &.{notes("Notes")}, .out = &.{ cv("Pitch"), cv("Gate"), cv("Velo"), cv("Mod"), cv("Press"), cv("Spread"), cv("Timbre"), cv("Slide"), cv("Release") }, .params = &.{ range("VOICES", 1, sig.voices, sig.voices), range("GLIDE MS", 0, 1000, 0), choice("LEGATO", &.{ "Off", "On" }, 0), range("BEND", 0, 24, 2), range("UNISON", 1, sig.voices, 1), range("DETUNE", 0, 100, 15), choice("GLIDE BY", &.{ "Time", "Rate" }, 0), choice("CARDS", &.{ "Rested", "In turn", "Lowest", "Random", "Same key" }, 0), choice("KEEP", &.{ "Last", "Low", "High", "First" }, 0), range("TOUCH", -100, 100, 0), range("VIBRATO", 0, 100, 0), .{ .name = "VIB HZ", .min = 50, .max = 1200, .initial = 550, .log = true, .digits = 2 } } },
    .analog = oscillator("Analog osc", "Shape", &.{
        choice("MODEL", &.{ "Native", "Hydra 41", "Lyra 46", "Mira 45", "Castor 43" }, 0), range("SHAPE", 0, 500, 100), range("WIDTH", 5, 95, 50), knob("DETUNE", 12), range("UNISON", 1, synth.Analog.copies, 2), knob("SPREAD", 50), knob("RING", 0), knob("FOLD", 0),
    }),
    .fm = oscillator("FM osc", "Index", &fm_params),
    .space = oscillator("3D osc", "Morph", &.{
        choice("FIELD", &.{ "Sines", "Product", "Ripple", "Torus", "Vortex", "Turbulence", "Lorenz", "Dipole", "Folded", "Chebyshev", "Lattice", "Chord", "Shells", "Gravity", "Vowel", "Metallic", "Tension", "Body edge" }, 0),
        choice("PATH", &.{ "Circle", "Spiral", "Lissajous", "Walk", "Orbit" }, 0),
        range("RADIUS", 0, 400, 100),
        range("DEPTH", 0, 400, 100),
        knob("WARP", 25),
        knob("ROTATE", 0),
        knob("CHAOS", 0),
        knob("MORPH", 0),
        range("DENSITY", 25, 1600, 100),
        range("Z RATIO", 25, 400, 100),
        knob("FOLD", 0),
        range("DRIVE", 25, 400, 100),
    }),
    .wavetable = oscillator("Wavetable osc", "Scan", &.{
        choice("TABLE", &synth.Wavetable.labels, 2),
        choice("WARP", &.{ "Off", "Bend +", "Bend -", "Bend +/-", "Mirror", "Sync", "Win sync", "Quantize", "Fold", "Formant", "PD saw", "PD square", "PD pulse", "PD reso", "PD formant" }, 0),
        knob("POSITION", 0),
        knob("AMOUNT", 0),
        range("UNISON", 1, synth.Wavetable.copies, 1),
        knob("DETUNE", 12),
        knob("SPREAD", 50),
        knob("SCATTER", 0),
        knob("PHASE", 0),
        knob("RANDOM", 0),
        knob("BREAK", 75),
    }),
    .terrain = oscillator("Terrain osc", "Morph", &.{
        choice("PATH", &.{ "Circle", "Ellipse", "Lissajous", "Spiral", "Line", "Drift" }, 0),
        choice("QUALITY", &.{ "Raw", "Auto", "Soft" }, 1),
        knob("X", 50),
        knob("Y", 50),
        range("RADIUS X", 0, 50, 35),
        range("RADIUS Y", 0, 50, 35),
        range("ZOOM", 100, 1600, 100),
        knob("ROTATE", 0),
        range("SIZE", 0, 200, 100),
        range("RATIO X", 1, 32, 4),
        range("RATIO Y", 1, 32, 6),
        knob("SPIRAL", 0),
        range("DRIVE", 10, 800, 150),
        range("OFFSET", -100, 100, 0),
        knob("SMOOTH", 0),
        knob("MORPH", 0),
    }),
    .granular = oscillator("Granular osc", "Position", &.{
        choice("TRIGGER", &.{ "Cloud", "Burst", "Audio rate" }, 0),
        choice("WINDOW", &.{ "Hann", "Triangle", "Gauss", "Tukey", "Square", "Swell", "Decay" }, 0),
        choice("BODY", &.{ "Off", "Glass", "Metal", "Wood", "Plate", "String", "Drum", "Pipe", "Alien" }, 0),
        knob("POSITION", 50),
        curved("SIZE MS", 5, 1000, 120),
        curved("DENSITY", 1, 1200, 35),
        range("CLOUD", 0, 24, 0),
        knob("SPRAY", 18),
        knob("JITTER", 4),
        knob("WIDTH", 70),
        knob("REVERSE", 0),
        range("SCAN", -100, 100, 0),
        knob("FREEZE", 0),
        knob("BODY MIX", 50),
        knob("BODY SZ", 50),
        knob("RING", 50),
        knob("DAMP", 35),
        knob("BRIGHT", 60),
        choice("SOURCE", &.{ "Built in", "Own" }, 0),
    }),
    .string = oscillator("String osc", "Bright", &.{ knob("DECAY", 60), knob("BRIGHT", 50), knob("STIFF", 0), knob("BURST", 0), range("PLUCK AT", 5, 95, 30) }),
    .chip = oscillator("Chip osc", "Color", &.{
        choice("MODEL", &synth.Chip.models, 0),
        choice("WAVE", &synth.Chip.waves, 0),
        choice("DUTY", &.{ "12.5 %", "25 %", "50 %", "75 %" }, 2),
        choice("CHORD", &synth.Chip.chord_names, 0),
        choice("VOLUME", &synth.Chip.volume_names, 0),
        choice("DUTY SEQ", &synth.Chip.duty_names, 0),
        choice("BEND", &synth.Chip.bend_names, 0),
        range("SEQ HZ", 1, 60, 15),
        curved("CLOCK", 1000, 96000, 22000),
        knob("COLOR", 35),
        knob("FOLD", 0),
        range("HEAT", -100, 100, 0),
        knob("AGE", 0),
        knob("MORPH", 0),
        range("SCULPT", -100, 100, 0),
        range("BITS", 4, 12, 7),
    }),
    .arcade = oscillator("Arcade FM osc", "Index", &arcade_params),
    .katydid = named("Katydid", "Pulsar osc", "pulsar formant insect chirp fof vocal vowel roads microsound grain train", oscillator("Katydid", "Formant", &.{
        choice("WAVE", &.{ "Sine", "Rich", "Hollow" }, 0),
        choice("WINDOW", &.{ "Hann", "Gauss", "Strike", "Tukey" }, 0),
        curved("FORMANT", 40, 8000, 900),
        knob("TRACK", 0),
        range("CYCLES", 1, 8, 2),
        range("GLIDE", -36, 36, 0),
        curved("SECOND", 40, 8000, 2400),
        knob("LEVEL 2", 0),
        knob("SCATTER", 0),
        knob("SKIP", 0),
        range("BURSTS", 1, 16, 1),
        range("RESTS", 0, 16, 0),
        knob("SPREAD", 0),
    })),
    .aspen_grove = named("Aspen Grove", "Additive osc", "additive harmonic partial spectrum drawbar organ vowel formant stretch comb resynthesis", oscillator("Aspen Grove", "Morph", &.{
        choice("FROM", &synth.Additive.names, 0),
        choice("INTO", &synth.Additive.names, 3),
        knob("MORPH", 0),
        range("PARTIALS", 1, synth.Additive.partials, 48),
        range("TILT", -100, 100, 0),
        knob("EVEN", 100),
        range("STRETCH", -100, 100, 0),
        range("SHIFT HZ", -500, 500, 0),
        knob("COMB", 0),
        range("TEETH", 2, 16, 4),
        curved("FORMANT", 100, 8000, 1200),
        knob("PEAK", 0),
        range("BLOOM", -100, 100, 0),
        knob("SHIMMER", 0),
        knob("SPREAD", 40),
    })),
    .opal = named("Opal", "Scanned osc", "scanned synthesis verplank mathews spring mass string slow haptic moving wave evolving mass spring", oscillator("Opal", "Push", &.{
        choice("BODY", &.{ "String", "Ring", "Sheet" }, 1),
        choice("PATH", &.{ "Along", "And back", "Leaps" }, 0),
        choice("BEGIN", &.{ "Pluck", "Hammer", "Wave", "Rough" }, 0),
        knob("PLACE", 30),
        knob("WIDE", 25),
        .{ .name = "PACE HZ", .min = 5, .max = 1000, .initial = 60, .log = true, .digits = 2 },
        knob("HOLD", 0),
        curved("RING MS", 50, 30000, 6000),
        knob("DULL", 15),
        knob("WIND", 10),
        choice("KEYS", &.{ "Begin anew", "Add" }, 0),
        knob("SPREAD", 15),
    })),
    .ruby = named("Ruby", "Stochastic osc", "gendy gendyn xenakis stochastic random walk breakpoint noise dynamic chaos storm", oscillator("Ruby", "Height", &.{
        range("POINTS", 2, synth.Walk.most, 12),
        choice("LINES", &.{ "Straight", "Round", "Steps" }, 0),
        choice("CHANCE", &.{ "Even", "Cauchy", "Logistic", "Cosine", "Arcsine" }, 1),
        knob("WILD", 60),
        knob("HEIGHT", 8),
        knob("WIDTH", 6),
        knob("ROOM", 50),
        knob("LOOSE", 0),
        range("EVERY", 1, 64, 1),
        choice("WALK", &.{ "Once", "Twice" }, 0),
        range("SEED", 1, 99, 1),
        choice("KEYS", &.{ "Begin anew", "Go on" }, 0),
        knob("SPREAD", 40),
    })),
    .ammonite = named("Ammonite", "Early osc", "rectified sine diode comparator morph triangle square saw overtone spike west coast early", oscillator("Ammonite", "Shape", &.{
        choice("MODEL", &.{ "Diode sine", "Ramp to pulse", "Sweep", "Overtone", "Eight-bit table" }, 0),
        knob("SHAPE", 50),
    })),
    .tumbleweed = named("Tumbleweed", "Chaos osc", "chaos attractor rossler duffing chua lorenz strange period doubling subharmonic noise growl wild", oscillator("Tumbleweed", "Chaos", &.{
        choice("BODY", &.{ "Ribbon", "Spring" }, 0),
        knob("CHAOS", 5),
        knob("LOCK", 15),
        knob("EDGE", 20),
        knob("SPREAD", 50),
    })),
    .lark = named("Lark", "Choir voice", "choir angelic voice vowel formant ooh aah sing soprano tenor vocal pad human mouth", oscillator("Lark", "Vowel", &.{
        knob("VOWEL", 0),
        knob("VOICE", 75),
        range("HEAD", -50, 50, 0),
        knob("SHARP", 50),
        knob("BREATH", 20),
        knob("HALO", 20),
        knob("PRESSED", 35),
        knob("VIBRATO", 30),
        choice("PATH", &.{ "Still", "Round", "To and fro", "Once" }, 0),
        choice("ONE", &lark_vowels, 0),
        choice("TWO", &lark_vowels, 2),
        choice("THREE", &lark_vowels, 4),
        choice("FOUR", &lark_vowels, 1),
        curved("HOLD MS", 20, 8000, 600),
        curved("GLIDE MS", 20, 8000, 400),
        knob("SPREAD", 60),
    })),
    .lyrebird = named("Lyrebird", "Complex osc", "west coast wavefolder through zero fm sync modulator", oscillator("Lyrebird", "Fold", &.{
        choice("MOD", &.{ "Tracks", "Free" }, 0),
        range("RATIO", -36, 48, 12),
        .{ .name = "RATE HZ", .min = 10, .max = 500000, .initial = 400, .log = true, .digits = 2 },
        choice("WAVE", &.{ "Sine", "Triangle", "Saw", "Square" }, 0),
        knob("FM", 0),
        knob("AM", 0),
        knob("STIR", 0),
        knob("SHAPE", 0),
        choice("FOLDER", &synth.fold.names, 0),
        knob("FOLD", 20),
        range("SYMMETRY", -100, 100, 0),
        choice("SYNC", &.{ "Off", "Hard", "Soft" }, 0),
        knob("BLEND", 0),
    })),
    .taproot = named("Taproot", "Subharmonic osc", "subharmonic mixture undertone divider formant", oscillator("Taproot", "Formant", &.{
        choice("WAVE", &synth.Sub.wave_names, 0),
        range("DIV 1", 1, synth.Sub.most, 2),
        range("DIV 2", 1, synth.Sub.most, 3),
        range("DIV 3", 1, synth.Sub.most, 4),
        range("DIV 4", 1, synth.Sub.most, 5),
        knob("NOTE", 80),
        knob("LEVEL 1", 60),
        knob("LEVEL 2", 40),
        knob("LEVEL 3", 0),
        knob("LEVEL 4", 0),
        curved("FORMANT", 100, 8000, 1200),
        knob("PEAK", 30),
        knob("SPREAD", 40),
    })),
    .driftwood = named("Driftwood", "Struck and bowed", "modal physical modeling marimba vibraphone electric piano tine reed kalimba bell bowl gong mallet bow pickup", struck("Hard", &.{
        choice("BODY", &synth.Modal.body_names, 0),
        choice("WITH", &.{ "Mallet", "Bow" }, 0),
        knob("HARD", 50),
        knob("WEIGHT", 50),
        knob("PLACE", 30),
        curved("RING MS", 50, 20000, 1500),
        knob("DAMP", 50),
        knob("SPLIT", 0),
        curved("RELEASE", 4, 10000, 200),
        choice("PICKUP", &.{ "Air", "Magnet", "Plate" }, 0),
        knob("NEAR", 50),
        knob("ASIDE", 30),
        knob("VELO", 70),
        knob("SPREAD", 30),
    })),
    .gossamer = named("Gossamer", "Modelled string", "physical modeling waveguide string piano guitar violin cello bass banjo harp clavichord hammer felt bow pluck hammered fiddle", struck("Hard", &.{
        choice("WITH", &synth.Strand.with_names, 0),
        knob("HARD", 50),
        knob("WEIGHT", 50),
        knob("PLACE", 30),
        range("STRINGS", 1, synth.Strand.most, 1),
        knob("SPLIT", 20),
        knob("BRIDGE", 30),
        curved("RING MS", 50, 30000, 4000),
        knob("DAMP", 40),
        knob("STIFF", 20),
        curved("RELEASE", 4, 10000, 150),
        choice("PICKUP", &.{ "Bridge", "Magnet" }, 0),
        knob("NEAR", 30),
        choice("BODY", &synth.Strand.body_names, 0),
        knob("WOOD", 50),
        knob("VELO", 70),
        knob("SPREAD", 30),
        range("LEVEL", 0, 200, 100),
    })),
    .bulrush = named("Bulrush", "Blown pipe", "physical modeling waveguide wind woodwind brass reed clarinet saxophone oboe trumpet trombone horn tuba flute recorder pan pipe organ breath lips", struck("Breath", &.{
        choice("BLOWN", &synth.Pipe.blown_names, 0),
        choice("BORE", &synth.Pipe.bore_names, 0),
        knob("BREATH", 50),
        knob("MOUTH", 50),
        knob("AIR", 20),
        knob("BELL", 50),
        knob("BLARE", 0),
        curved("ATTACK", 2, 2000, 30),
        curved("RELEASE", 4, 4000, 80),
        knob("SWAY", 15),
        curved("SWAY HZ", 1, 12, 5),
        knob("VELO", 70),
        range("LEVEL", 0, 200, 100),
    })),
    .chameleon = named("Chameleon", "18 sound engines", "macro oscillator multimode modular fm chord formant vowel speech swarm supersaw granular noise dust chaos bytebeat pluck bell kick snare hat", struck("Timbre", &.{
        choice("ENGINE", &synth.Macro.names, 0),
        knob("HARMON", 30),
        knob("TIMBRE", 50),
        knob("MORPH", 50),
        curved("DECAY MS", 10, 10000, 600),
        knob("SPREAD", 40),
        knob("VELO", 70),
        range("LEVEL", 0, 200, 100),
    })),
    .z1_filter = .{ .name = "Z1 filter", .in = &.{ audio("In"), cv("Cutoff"), cv("Pitch") }, .out = &.{audio("Out")}, .params = &.{
        choice("MODEL", &synth.Z1Filter.names, 0), choice("MODE", &synth.Z1Filter.mode_names, 0), curved("CUTOFF", 20, 18000, 1200), knob("RESO", 28), range("CV AMT", -100, 100, 50), knob("KEY", 0), knob("DRIVE", 20), knob("MIX", 100),
    } },
    .filter = .{ .name = "Filter", .in = &.{ audio("In"), cv("Cutoff"), cv("Pitch"), audio("Side") }, .out = &.{audio("Out")}, .params = &.{
        choice("MODEL", &synth.Filter.names, 14), choice("QUALITY", &.{ "1x", "2x", "4x" }, 1), curved("CUTOFF", 20, 20000, 700), knob("RESO", 25), range("CV AMT", -100, 100, 50), knob("KEY", 30), knob("DRIVE", 0), knob("MORPH", 50), knob("SATURATE", 0), knob("BASS", 50), knob("MIX", 100),
    } },
    .adsr = .{ .name = "ADSR", .in = &.{cv("Gate")}, .out = &.{cv("Env")}, .params = &.{ curved("ATTACK", 1, 10000, 5), curved("DECAY", 1, 10000, 300), knob("SUSTAIN", 50), curved("RELEASE", 1, 10000, 250) } },
    .amp = .{ .name = "Amp", .in = &.{ audio("In"), cv("CV"), cv("Velo") }, .out = &.{audio("Out")}, .params = &.{ knob("LEVEL", 100), knob("CV AMT", 100), knob("VELO", 60) } },
    .mix = .{ .name = "Mix", .in = &.{ audio("A"), audio("B"), audio("C"), audio("Return") }, .out = &.{audio("Out")}, .params = &.{ knob("A", 100), knob("B", 100), knob("C", 100), range("RETURN", 0, 95, 35) } },
    .input = .{ .name = "Audio in", .in = &.{}, .out = &.{ audio("1/2"), audio("1"), audio("2"), audio("3/4"), audio("3"), audio("4") }, .params = &.{ range("GAIN DB", -36, 36, 0), held(choice("CHANNELS", &banks, 0)) } },
    // Reserve the old jack numbers to retain cables from earlier projects.
    .outward = .{ .name = "Audio out", .what = "Audio only", .in = &.{ audio("In"), cv("CV1 off"), cv("CV2 off") }, .out = &.{audio("Out")}, .params = &.{ held(choice("OUTPUT", &pair_names, 0)), range("GAIN DB", -60, 12, 0) } },
    .delay = .{ .name = "Delay", .words = "alignment sample samples time distance speaker microphone", .in = &.{audio("In")}, .out = &.{audio("Out")}, .params = &.{ range("TIME MS", 1, 1000, 330), choice("UNIT", &.{ "ms", "Samples", "cm" }, 0), range("SAMPLES", 0, 384000, 0), range("CM", 0, 34300, 0) } },
    .send_return = .{ .name = "Out & Back", .what = "Hardware loop", .words = "external audio effect hardware insert round trip delay compensation pdc outboard send return", .in = &.{audio("In")}, .out = &.{audio("Out")}, .params = &.{
        held(choice("MODE", &.{ "Off", "Auto", "Manual" }, 0)), held(choice("SEND", &pair_names, 1)), held(choice("RETURN", &pair_names, 1)), range("SEND DB", -60, 12, -12), range("BACK DB", -60, 12, 0), held(range("TRIM SMP", -48000, 192000, 0)), range("MIX", 0, 100, 100),
    } },
    .pulse_follow = .{ .name = "Pulse Pilot", .what = "Follow CV", .words = "cv clock in ppqn pulse tempo follow sync modular", .in = &.{cv("Pulse")}, .out = &.{ cv("Edge"), cv("BPM/300") }, .params = &.{
        held(choice("FOLLOW", &.{ "Off", "Tempo" }, 0)), held(choice("PPQN", &.{ "1", "2", "4", "8", "12", "24", "48" }, 2)), range("THRESH", 1, 100, 50), range("SMOOTH", 0, 100, 50),
    } },
    .midi_scope = .{ .name = "Note Glass", .what = "Event monitor", .words = "midi monitor input controller cc pressure pitch notes velocity lane channel expression mpe", .in = &.{notes("Notes")}, .out = &.{ notes("All"), notes("Melody"), notes("Bass"), notes("Chords"), notes("Drums") }, .params = &.{
        choice("DISPLAY", &.{ "Live", "Hold" }, 0), choice("EVENTS", &.{ "All", "Notes", "Control" }, 0),
    } },
    .cc_line = .{ .name = "CC Line", .what = "Inline MIDI controllers", .words = "cc control change send value controller automation midi expression lane", .in = &.{notes("Notes")}, .out = &.{ notes("All"), notes("Melody"), notes("Bass"), notes("Chords"), notes("Drums") }, .params = &.{
        choice("LANE", &.{ "Melody", "Bass", "Chords", "Drums" }, 0),
        range("CC 1", -1, 119, -1),
        range("VALUE 1", 0, 127, 0),
        range("CC 2", -1, 119, -1),
        range("VALUE 2", 0, 127, 0),
        range("CC 3", -1, 119, -1),
        range("VALUE 3", 0, 127, 0),
        range("CC 4", -1, 119, -1),
        range("VALUE 4", 0, 127, 0),
        range("CC 5", -1, 119, -1),
        range("VALUE 5", 0, 127, 0),
        range("CC 6", -1, 119, -1),
        range("VALUE 6", 0, 127, 0),
        range("CC 7", -1, 119, -1),
        range("VALUE 7", 0, 127, 0),
        range("CC 8", -1, 119, -1),
        range("VALUE 8", 0, 127, 0),
    } },
    .mpe_bend = .{ .name = "Touch Map", .what = "MPE curves", .words = "mpe control per note expression pressure slide timbre pitch bend reshape", .in = &.{notes("Notes")}, .out = &.{ notes("All"), notes("Melody"), notes("Bass"), notes("Chords"), notes("Drums") }, .params = &.{
        range("PRESS", 0, 200, 100), range("P CURVE", -100, 100, 0), range("SLIDE", 0, 200, 100), range("S CURVE", -100, 100, 0), range("BEND", -200, 200, 100), range("B CURVE", -100, 100, 0), range("TIMBRE", 0, 200, 100), range("T CURVE", -100, 100, 0),
    } },
    .grain = .{ .name = "Grain", .what = "Granular synth", .words = "sample cloud freeze time stretch speed fit rhythm loop grid ratchet swing glitch", .in = &.{ notes("Notes"), cv("Position") }, .out = &.{audio("Out")}, .params = &grain_params },
    .fm1_pocket = Pocket.about(0),
    .fm1_analog = Pocket.about(1),
    .fm1_lofi = Pocket.about(2),
    .fm1_noise = Pocket.about(3),
    .fm1_phase = Pocket.about(4),
    .fm1_trio = Pocket.about(5),
    .fm1_wheel = Pocket.about(6),
    .reef = .{ .name = "Coral Reef", .what = "Every key its own", .words = "divide down divider organ string machine fully polyphonic resonator", .in = &.{ notes("Notes"), cv("Cutoff") }, .out = &.{audio("Out")}, .params = &Reef.params },
    .mega_parsec = .{ .name = "MegaParsec", .what = "Eight-slot hybrid synth", .words = "mega parsec modal brigade bbd fm granular wavetable terrain string poly", .in = &.{ notes("Notes"), cv("Pitch"), cv("Cutoff"), cv("X"), cv("Y"), audio("Excite") }, .out = &.{ audio("Out"), cv("Env"), cv("LFO 1"), cv("Step 1") }, .params = &Parsec.P.params },
    .cl1_morph = .{ .name = "CL1 Morph", .what = "S5 neural morph instrument", .words = "S5 physical string analog FM wavetable neural poly synth", .in = &.{notes("Notes")}, .out = &.{audio("Out")}, .params = &Cl1Morph.params },
    .keys = .{ .name = "Keys", .what = "Acoustic and electric pianos", .words = "poly keys piano grand upright acoustic physical model tine reed stage grand piezo fm electric ep analog", .in = &.{ notes("Notes"), cv("Pitch"), cv("Cutoff") }, .out = &.{audio("Out")}, .params = &PolyKeys.P.keys },
    .mallet = .{ .name = "Mallet", .what = "Two modal resonators", .words = "poly mallet percussion resonator model beam marimba vibraphone drum skin string plate tube bell tine brush noise", .in = &.{ notes("Notes"), cv("Pitch"), cv("Cutoff") }, .out = &.{audio("Out")}, .params = &PolyKeys.P.mallet },
    .helix_f8 = .{ .name = "Helix F8", .what = "8-operator FM poly", .words = "helix f8 fm operator phase algorithm morph digital poly pad keys lead bass arp", .in = &.{ notes("Notes"), cv("Pitch"), cv("Cutoff") }, .out = &.{audio("Out")}, .params = &PolyKeys.P.helix_f8 },
    .artemis = .{ .name = "Artemis 16", .what = "Phase distortion poly", .words = "artemis phase distortion pd ipd digital hybrid ring poly keys lead pad bass arp", .in = &.{ notes("Notes"), cv("Pitch"), cv("Cutoff") }, .out = &.{audio("Out")}, .params = &PolyKeys.P.artemis },
    .octavia = .{ .name = "Octavia 12", .what = "Dual VCO polysynth", .words = "octavia dual vco four pole sync analog poly lead pad bass arp", .in = &.{ notes("Notes"), cv("Pitch"), cv("Cutoff") }, .out = &.{audio("Out")}, .params = &PolyKeys.P.octavia },
    .traveler = .{ .name = "Traveler 01", .what = "Orchestral polysynth", .words = "traveler dco orchestra strings brass piano divide down virtual analog poly lead bass pad arp", .in = &.{ notes("Notes"), cv("Pitch"), cv("Cutoff") }, .out = &.{audio("Out")}, .params = &PolyKeys.P.traveler },
    .leto = .{ .name = "LETO X Poly", .what = "Touch polysynth", .words = "poly vintage touch pressure virtual analog lead pad bass arp ensemble", .in = &.{ notes("Notes"), cv("Pitch"), cv("Cutoff") }, .out = &.{audio("Out")}, .params = &PolyKeys.P.leto },
    .ceres = .{ .name = "CERES 01", .what = "Hybrid polysynth", .words = "poly vintage layered virtual analog lead pad bass arp dco vco hybrid", .in = &.{ notes("Notes"), cv("Pitch"), cv("Cutoff") }, .out = &.{audio("Out")}, .params = &PolyKeys.P.ceres },
    .ion_p8 = .{ .name = "Ion P8", .what = "Four dual-oscillator cards", .words = "ion p8 eight oscillators dual cards virtual analog analogue component physical model vco synth polyphonic sync cross modulation motion sequencer", .in = &.{ notes("Notes"), cv("Pitch"), cv("Cutoff"), cv("X"), cv("Y") }, .out = &.{ audio("Out"), cv("Env"), cv("LFO"), cv("Motion") }, .params = &IonP8.P.params },
    .wave16 = .{ .name = "Wave 16", .what = "Spectral wavetable synth", .words = "w16 wave 16 poly polyphonic stereo unison morph spectral wavetable warping through zero fm tzfm phase modulation mpe", .in = &.{ notes("Notes"), cv("Pitch"), cv("Cutoff"), cv("X"), cv("Y") }, .out = &.{ audio("Out"), cv("Env"), cv("LFO") }, .params = &Wave16.P.params },
    .sample_keys = .{ .name = "Sample Keys E1", .what = "Plays your own sounds", .words = "sampler sampling keyboard multisample key map zone velocity layer round robin loop pitch tune own sample wav aiff record poly formant stretch", .in = &.{ notes("Notes"), cv("Pitch"), cv("Cutoff"), audio("Sample in") }, .out = &.{ audio("Out"), cv("Env") }, .params = &SampleKeys.params },
    .nimbus = .{ .name = "Nimbus", .what = "Giant vector pad synth", .words = "pad poly polysynth ambient vector phase warp cross fm drift chorus formant ladder lush drone mpe", .in = &.{ notes("Notes"), cv("Pitch"), cv("Cutoff"), cv("X"), cv("Y"), cv("Vowel") }, .out = &.{ audio("Out"), cv("Env") }, .params = &Nimbus.params },
    .sh101 = .{ .name = "SH-101", .what = "One-voice synth", .words = "analog mono bass sub oscillator pulse slide", .in = &.{ notes("Notes"), cv("Pitch"), cv("Cutoff") }, .out = &.{ audio("Out"), cv("Env") }, .params = &Vela08.params },
    // The mixer of the grid turns these knobs. CUT follows from the others' SOLO.
    .channel = .{ .name = "Channel", .in = &.{audio("In")}, .out = &channel_out, .params = &Strip.params },
    .out = .{ .name = "Output", .in = &.{audio("In")}, .out = &.{audio("Out")}, .params = &Strip.master },
    .lfo = .{ .name = "LFO", .in = &.{ cv("Reset"), cv("Rate") }, .out = &.{cv("Out")}, .params = &.{
        choice("SHAPE", &synth.lfo.names, 0),                                                    choice("SYNC", &([_][]const u8{"Off"} ++ synth.lfo.division_names), 0),
        .{ .name = "RATE HZ", .min = 1, .max = 5000, .initial = 100, .log = true, .digits = 2 }, range("CV AMT", -100, 100, 50),
        range("AMOUNT", -100, 100, 100),                                                         knob("PHASE", 0),
        choice("RANGE", &.{ "-1 to 1", "0 to 1" }, 0),
    } },
    .color = .{ .name = "Color", .what = "Tubes and iron", .words = "saturation transformer tape drive", .in = &.{ audio("In"), cv("Drive") }, .out = &.{audio("Out")}, .params = &.{
        choice("MODEL", &synth.Color.names, 0), .{ .name = "DRIVE DB", .max = 300, .initial = 60, .digits = 1 }, range("CV AMT", -100, 100, 50), range("TONE", -100, 100, 0), knob("CHAR", 50), knob("MIX", 100),
    } },
    .transient = .{ .name = "Transient", .words = "attack shaper punch multiband envelope transient", .in = &.{ audio("In"), cv("Amount") }, .out = &.{ audio("Out"), cv("Hit") }, .params = &.{ range("AMOUNT", -100, 100, 50), range("CV AMT", -100, 100, 50), choice("BANDS", &.{ "Wide", "Three" }, 0), curved("LOW HZ", 40, 900, 180), curved("HIGH HZ", 1000, 14000, 3500), range("LOW", -100, 100, 50), range("MID", -100, 100, 50), range("HIGH", -100, 100, 50) } },
    .protein_osc = .{ .name = "Protein osc", .what = "Build it yourself", .words = "protein code patch oscillator custom edit script", .in = &.{ cv("Pitch"), cv("Gate"), cv("FM"), cv("Mod") }, .out = &.{audio("Out")}, .params = &protein_params },
    .protein_filter = .{ .name = "Protein filter", .what = "Build it yourself", .words = "protein code patch custom edit script", .in = &.{ audio("In"), cv("Cutoff"), cv("Pitch"), cv("Mod") }, .out = &.{audio("Out")}, .params = &protein_params },
    .protein_effect = .{ .name = "Protein effect", .what = "Build it yourself", .words = "protein code patch custom edit script", .in = &.{ audio("In"), audio("Side"), cv("Mod") }, .out = &.{audio("Out")}, .params = &protein_params },
    .protein_control = .{ .name = "Protein modulator", .what = "Build it yourself", .words = "protein code patch custom lfo envelope edit script", .in = &.{ cv("Gate"), cv("Pitch"), audio("In"), cv("Mod") }, .out = &.{cv("Out")}, .params = &protein_params },
    .tuner = Tuner.about,
    .macros = Macros.about,
    .zones = Zones.about,
    .pigeon = Pigeon.about,
    .courier = Courier.about,
    .cv_out = Voltage.about,
    .cv_in = CvInput.about,
    .board_split = .{ .name = "Pedalboard", .what = "Dual amp sends", .words = "pedalboard splitter mono stereo bass guitar loop wet dry parallel crossover", .in = &.{audio("In")}, .out = &.{ audio("A"), audio("B") }, .params = &.{
        choice("MODE", &.{ "Stereo", "Mono", "L/R", "Low/High", "Mid/Side" }, 0), held(choice("NEXT", &.{ "Auto", "Front", "A In", "B In", "Loop A", "Loop B", "Out" }, 0)), curved("SPLIT HZ", 40, 4000, 240), knob("SEND A", 100), knob("SEND B", 100), knob("MIX", 100),
    } },
    .board_return = .{ .name = "Board Return", .what = "Amp mixer", .words = "pedalboard dual amp parallel wet dry summing stereo decode", .in = &.{ audio("A"), audio("B") }, .out = &.{audio("Out")}, .params = &.{
        choice("MODE", &.{ "Blend", "L/R", "Low+High", "Mid/Side", "Mono" }, 0), choice("PHASE B", &.{ "Normal", "Invert" }, 0), range("WIDTH", 0, 200, 100), range("LEVEL DB", -30, 6, 0), knob("MIX", 50),
    } },
    .blend = Zones.Blend.about,
    .starling = Starling.about,
    .slice_x4 = SliceX4.about,
    .dice = Dice.about,
    .plugin = .{ .name = "Plugin", .in = &Plugin.ins, .out = &Plugin.outs, .params = &Plugin.params },
    .drums = .{ .name = "Drum Station", .what = "128 drum pads", .words = "drum rack kit machine sampler menagerie drum canyon transient shaper wolf 16 pads station fx chains multi output", .in = &.{notes("Notes")}, .out = &Drum.jacks, .params = &Drum.rack_params },
});
const drum_table = blk: {
    @setEvalBranchQuota(10000);
    var a: [drums.count]Descriptor = undefined;
    for (&a, 0..) |*d, k| {
        const kind: drums.Kind = @fromBackingInt(k);
        d.* = .{ .name = drums.name(kind), .what = drums.what(kind), .words = drums.sourceName(kind) ++ " " ++ drums.words(kind), .in = if (drums.Synth.tunes(kind)) &.{ notes("Notes"), cv("Gate"), cv("Velo"), cv("Pitch") } else &.{ notes("Notes"), cv("Gate"), cv("Velo") }, .out = &.{audio("Out")}, .params = Drum.params(kind) };
    }
    break :blk a;
};
/// The jacks of the effects: the sound, the side and the CV.
const fx_table = blk: {
    @setEvalBranchQuota(10000);
    var a: [fx.count]Descriptor = undefined;
    for (&a, std.enums.values(fx.Kind)) |*d, kind| {
        const x = fx.info(kind);
        const in = [_]Port{audio("In")} ++ (if (x.side) |n| [_]Port{audio(n)} else [_]Port{}) ++ (if (x.cv) |n| [_]Port{cv(n)} else [_]Port{});
        const out = [_]Port{audio("Out")} ++ (if (x.env) |n| [_]Port{cv(n)} else [_]Port{});
        d.* = .{ .name = x.name, .what = x.what, .words = x.words, .in = &in, .out = &out, .params = fx.params(kind) };
    }
    break :blk a;
};
/// The MIDI devices have the jacks of a track, so that they fit behind one.
const midi_table = blk: {
    @setEvalBranchQuota(10000);
    var a: [midi.count]Descriptor = undefined;
    for (&a, std.enums.values(midi.Kind)) |*d, kind| {
        const from = midi.params(kind);
        var to: [from.len]Param = undefined;
        for (&to, from) |*p, q| p.* = .{ .name = q.name, .min = q.min, .max = q.max, .initial = q.initial, .labels = q.labels, .log = q.log };
        const done = to;
        d.* = .{ .name = midi.name(kind), .what = midi.what(kind), .words = midi.words(kind), .in = &.{notes("Notes")}, .out = table.getPtrConst(.track).out[0..Track.phase], .params = &done };
    }
    break :blk a;
};
pub const Pacific = @import("devices/pales3/dsp.zig");
pub fn pacificOf(kind: Kind) ?Pacific.Kind {
    return switch (kind) {
        inline .pales3_tide, .pales3_rise, .pales3_glow, .pales3_kite, .pales3_dune, .pales3_orbit, .pales3_trace, .pales3_mirage, .pales3_prism => |k| @field(Pacific.Kind, @tagName(k)),
        else => null,
    };
}
pub const Minerva1 = @import("devices/minerva1/dsp.zig");
pub fn minerva1Of(kind: Kind) ?Minerva1.Kind {
    return switch (kind) {
        inline .mn_core, .mn_relay, .mn_memory, .mn_filter => |k| @field(Minerva1.Kind, @tagName(k)),
        else => null,
    };
}
pub const Romulus1 = @import("devices/romulus1/dsp.zig");
pub fn romulus1Of(kind: Kind) ?Romulus1.Kind {
    return switch (kind) {
        inline .rm_strike, .rm_string, .rm_bridge, .rm_body, .rm_saw, .rm_contour, .rm_bus, .rm_sum, .rm_poles, .rm_modes, .rm_gain => |k| @field(Romulus1.Kind, @tagName(k)),
        else => null,
    };
}
pub const Workshop = @import("devices/workbench/dsp.zig");
pub fn workshopOf(kind: Kind) ?Workshop.Kind {
    return switch (kind) {
        inline .fx_core, .fx_air, .fx_ring, .fx_poles, .fx_modes, .fx_env, .fx_gain, .ve_core, .ve_slope, .ve_step, .ve_math, .ve_fold, .ve_q, .ve_phase, .ve_gain, .dx_osc, .dx_lfo, .dx_env, .dx_sum, .dx_vcf, .dx_vca, .st_osc, .st_lfo, .st_env, .st_mix, .st_vcf, .st_vca, .sc_osc, .sc_lfo, .sc_hold, .sc_env, .sc_ring, .sc_vcf, .sc_multi, .sc_vca, .de_motor, .de_film, .de_relay, .de_pad, .de_bank, .de_life, .de_bus, .de_key, .de_spring, .de_tape, .b21_bank, .b21_voc, .b21_caps, .b21_asr, .b21_phase, .b21_shift, .b21_osc, .b21_shape, .b21_clip, .b21_ladder, .b21_gain, .b21_env, .b21_svf, .b21_noise, .b21_hold, .b21_pll, .b21_walk, .b21_rect, .b21_clock, .b21_seq, .b21_quant, .b21_cells, .b21_matrix, .dl_source, .dl_env, .dl_filter => |k| @field(Workshop.Kind, @tagName(k)),
        else => null,
    };
}
pub const Fly = @import("devices/king_fly/dsp.zig");
pub fn flyOf(kind: Kind) ?Fly.Kind {
    return switch (kind) {
        inline .kf_hornet, .kf_house, .kf_bee, .kf_ant => |k| @field(Fly.Kind, @tagName(k)),
        else => null,
    };
}
pub const Primo1 = @import("devices/primo1/dsp.zig");
pub fn primo1Of(kind: Kind) ?Primo1.Kind {
    return switch (kind) {
        inline .pr_core, .pr_mix, .pr_filter, .pr_env, .pr_amp => |k| @field(Primo1.Kind, @tagName(k)),
        else => null,
    };
}
pub const Apollo1 = @import("devices/apollo1/dsp.zig");
pub fn apollo1Of(kind: Kind) ?Apollo1.Kind {
    return switch (kind) {
        inline .ap_core, .ap_env, .ap_window, .ap_return, .ap_motion, .ap_space => |k| @field(Apollo1.Kind, @tagName(k)),
        else => null,
    };
}
pub const Vulcan = @import("devices/vulcan1/dsp.zig");
pub fn vulcanOf(kind: Kind) ?Vulcan.Kind {
    return switch (kind) {
        inline .vu_core, .vu_phase, .vu_wave, .vu_motion, .vu_vector, .vu_fold, .vu_twin, .vu_gate, .vu_cloud => |k| @field(Vulcan.Kind, @tagName(k)),
        else => null,
    };
}
pub const Fusion = @import("devices/consus7/dsp.zig");
pub fn fusionOf(kind: Kind) ?Fusion.Kind {
    return switch (kind) {
        inline .consus7_random, .consus7_vco, .consus7_vca, .consus7_ring, .consus7_lpf, .consus7_formant, .consus7_stage, .consus7_contour, .consus7_hold, .consus7_mixer => |k| @field(Fusion.Kind, @tagName(k)),
        else => null,
    };
}
const Putney = @import("devices/fons4/dsp.zig");
const Meridian = @import("devices/cardea6/dsp.zig");
const Series = @import("devices/pluto1/dsp.zig");
fn originalDescription(kind: Kind) *const Descriptor {
    if (pacificOf(kind)) |k| return Pacific.describe(k);
    if (minerva1Of(kind)) |k| return Minerva1.describe(k);
    if (romulus1Of(kind)) |k| return Romulus1.describe(k);
    if (workshopOf(kind)) |k| return Workshop.describe(k);
    if (flyOf(kind)) |k| return Fly.describe(k);
    if (primo1Of(kind)) |k| return Primo1.describe(k);
    if (apollo1Of(kind)) |k| return Apollo1.describe(k);
    if (vulcanOf(kind)) |k| return Vulcan.describe(k);
    if (fusionOf(kind)) |k| return Fusion.describe(k);
    if (kind == .fons4) return &Putney.about;
    if (kind == .cardea6) return &Meridian.about;
    if (kind == .pluto1_vco) return &Series.oscillator;
    if (kind == .pluto1_vcf) return &Series.filter;
    if (fxOf(kind)) |k| return &fx_table[@intCast(@backingInt(k))];
    if (midiOf(kind)) |k| return &midi_table[@intCast(@backingInt(k))];
    if (vintageOf(kind)) |k| return Vintage.describe(k);
    if (westOf(kind)) |k| return West.describe(k);
    if (quarryOf(kind)) |k| return Quarry.describe(k);
    if (benchOf(kind)) |k| return Bench.describe(k);
    if (motionOf(kind)) |k| return Motion.describe(k);
    if (worksOf(kind)) |k| return Works.describe(k);
    if (wildsOf(kind)) |k| return Wilds.describe(k);
    if (cabinetOf(kind)) |k| return Cabinet.describe(k);
    if (marshOf(kind)) |k| return Marsh.describe(k);
    return if (synthOf(kind)) |k| &drum_table[@intCast(@backingInt(k))] else table.getPtrConst(kind);
}
/// Keep the original titles for preset and plug-in lookup. Saved projects
/// identify modules by kind, never by either display title.
pub fn legacyName(kind: Kind) []const u8 {
    if (synthOf(kind)) |drum_kind| return drums.sourceName(drum_kind);
    return originalDescription(kind).name;
}

const catalog = blk: {
    @setEvalBranchQuota(8_000_000);
    var result = std.enums.EnumArray(Kind, Descriptor).initUndefined();
    for (std.enums.values(Kind)) |kind| {
        var d = originalDescription(kind).*;
        if (@import("catalog.zig").model(kind, d.name)) |model| {
            // Some original titles are hardware part numbers. Keep them
            // available to preset readers without advertising them as tags.
            switch (kind) {
                .sh101, .model_d, .ms_vco, .korg35, .juno_dco, .acid_vco, .diode_ladder, .sem_vcf, .ir3109, .ba662, .cem3340, .ssm2030, .cem3320, .ssm2040, .cem3310, .cem3360, .cem3394 => {},
                else => d.words = d.name ++ " " ++ d.words,
            }
            d.name = model.name;
            if (model.what) |what| d.what = what;
        }
        // Whoever knew it under another name still finds it.
        for (retired_kinds) |r| if (r.now == kind) {
            var old: [r.old.len]u8 = r.old[0..r.old.len].*;
            for (&old) |*c| if (c.* == '_') {
                c.* = ' ';
            };
            const kept = old;
            d.words = d.words ++ " " ++ &kept;
        };
        result.set(kind, d);
    }
    break :blk result;
};
pub fn describe(kind: Kind) *const Descriptor {
    return catalog.getPtrConst(kind);
}

/// Playing voices, not chorus taps or the number of notes in a MIDI chord.
/// Resolve parameter positions once and keep the serialized names stable.
pub fn voiceIndex(kind: Kind) ?u16 {
    return switch (kind) {
        .cl1_morph => Cl1Morph.voice_limit,
        inline .voices, .keys, .mallet, .helix_f8, .artemis, .octavia, .traveler, .leto, .ceres, .ion_p8, .wave16, .mega_parsec, .nimbus, .sample_keys, .sh101, .grain, .reef, .wolf16, .fm1_pocket, .fm1_analog, .fm1_lofi, .fm1_noise, .fm1_phase, .fm1_trio, .fm1_wheel => |k| comptime for (describe(k).params, 0..) |p, i| {
            if (std.mem.eql(u8, p.name, "VOICES")) break @as(u16, @intCast(i));
        } else @compileError("Missing VOICES parameter for " ++ @tagName(k)),
        else => null,
    };
}

/// What it says on the panel.
pub fn title(m: *const Module) []const u8 {
    return switch (m.state) {
        .plugin => |p| if (p.entry) |*e| e.name.text() else describe(m.kind).name,
        .protein => |p| p.name.text(),
        .pigeon => |p| if (p.name.len > 0) p.name.text() else describe(m.kind).name,
        else => describe(m.kind).name,
    };
}
/// The synth of a drum module.
pub fn synthOf(kind: Kind) ?drums.Kind {
    return std.meta.stringToEnum(drums.Kind, @tagName(kind));
}
fn fxOf(kind: Kind) ?fx.Kind {
    return std.meta.stringToEnum(fx.Kind, @tagName(kind));
}
fn midiOf(kind: Kind) ?midi.Kind {
    return std.meta.stringToEnum(midi.Kind, @tagName(kind));
}
pub const Motion = @import("../motion/root.zig");
pub fn motionOf(kind: Kind) ?Motion.Kind {
    const i = @backingInt(kind);
    if (i < @backingInt(Kind.universal_lfo) or i > @backingInt(Kind.mod_matrix)) return null;
    return @fromBackingInt(@intCast(i - @backingInt(Kind.universal_lfo)));
}
pub fn worksOf(kind: Kind) ?Works.Kind {
    return std.meta.stringToEnum(Works.Kind, @tagName(kind));
}
pub fn wildsOf(kind: Kind) ?Wilds.Kind {
    return std.meta.stringToEnum(Wilds.Kind, @tagName(kind));
}
pub fn cabinetOf(kind: Kind) ?Cabinet.Kind {
    return switch (kind) {
        inline .trident, .geyser, .spillway, .headwaters, .twin_lag, .prism_cv, .vesta1_steps, .vesta1_relay => |k| @field(Cabinet.Kind, @tagName(k)),
        else => null,
    };
}
pub fn marshOf(kind: Kind) ?Marsh.Kind {
    return std.meta.stringToEnum(Marsh.Kind, @tagName(kind));
}
pub fn quarryOf(kind: Kind) ?Quarry.Kind {
    return std.meta.stringToEnum(Quarry.Kind, @tagName(kind));
}
pub fn benchOf(kind: Kind) ?Bench.Kind {
    return std.meta.stringToEnum(Bench.Kind, @tagName(kind));
}
pub fn westOf(kind: Kind) ?West.Kind {
    return std.meta.stringToEnum(West.Kind, @tagName(kind));
}
pub fn vintageOf(kind: Kind) ?Vintage.Kind {
    return std.meta.stringToEnum(Vintage.Kind, @tagName(kind));
}
/// Makes a sound of its own from pitch, one per voice.
pub fn oscillates(kind: Kind) bool {
    if (kind == .mn_core) return true;
    if (kind == .rm_string or kind == .rm_saw) return true;
    if (kind == .pr_core) return true;
    if (kind == .ap_core) return true;
    if (kind == .vu_core or kind == .vu_phase or kind == .vu_wave) return true;
    if (kind == .consus7_vco or kind == .consus7_random or kind == .pluto1_vco or kind == .pales3_tide) return true;
    if (vintageOf(kind)) |k| return Vintage.oscillates(k);
    return switch (kind) {
        .analog, .fm, .space, .wavetable, .terrain, .granular, .string, .chip, .arcade, .katydid, .aspen_grove, .opal, .ruby, .tumbleweed, .lark, .ammonite, .lyrebird, .taproot, .driftwood, .gossamer, .bulrush, .chameleon, .protein_osc => true,
        else => false,
    };
}
/// Takes notes in and gives notes out, so it can stand behind a track.
pub fn device(kind: Kind) bool {
    if (motionOf(kind)) |k| return k.family() == .event;
    return kind == .cc_line or kind == .mpe_bend or kind == .midi_scope or kind == .courier or midiOf(kind) != null;
}
/// Sound goes in at the first jack and comes out changed at the first jack, so
/// it can stand in the middle of a cable.
pub fn inserts(kind: Kind) bool {
    return kind == .send_return or kind == .board_split or kind == .board_return or kind == .color or kind == .transient or kind == .starling or kind == .slice_x4 or kind == .dice or kind == .tuner or kind == .macros or kind == .protein_effect or kind == .fiddlehead or kind == .moonflower or kind == .compand_c8 or fxOf(kind) != null;
}
/// Plays notes by itself, so it can stand between the two.
pub fn instrument(kind: Kind) bool {
    return kind == .keys or kind == .mallet or kind == .helix_f8 or kind == .artemis or kind == .octavia or kind == .traveler or kind == .leto or kind == .ceres or kind == .grain or kind == .ion_p8 or kind == .wave16 or kind == .mega_parsec or kind == .cl1_morph or kind == .nimbus or kind == .sample_keys or kind == .sh101 or kind == .reef or std.mem.findScalar(Kind, &Pocket.kinds, kind) != null or kind == .drums or kind == .pigeon or synthOf(kind) != null;
}
/// The same as `inserts` for a module that exists: a plugin says what it is once it is loaded.
pub fn effect(m: *const Module) bool {
    return switch (m.state) {
        .plugin => |p| p.sort() == .effect,
        else => inserts(m.kind),
    };
}
/// The same as `device` for a module that exists.
pub fn player(m: *const Module) bool {
    return switch (m.state) {
        .plugin => |p| p.sort() == .player,
        else => device(m.kind),
    };
}
/// What a module is, for whoever looks for one of the same sort when it may be
/// gone itself.
pub const Nature = struct {
    kind: Kind,
    /// A plug-in that is not loaded is like no other.
    plugin: ?Plugin.Id = null,
    /// Proteins of the same name are the same thing with other settings.
    protein: u64 = 0,
    pub fn of(m: *const Module) Nature {
        return .{ .kind = m.kind, .plugin = if (m.kind == .plugin) if (m.state.plugin.entry) |*e| e.id else null else null, .protein = if (m.state == .protein) std.hash.Wyhash.hash(0, m.title()) else 0 };
    }
};
/// Whether it has the same knobs for the same things.
pub fn is(m: *const Module, x: *const Nature) bool {
    if (m.kind != x.kind) return false;
    if (m.state == .protein) return Nature.of(m).protein == x.protein;
    if (m.kind != .plugin) return true;
    const a = &(m.state.plugin.entry orelse return false);
    return a.id.same(&(x.plugin orelse return false));
}
/// Main thread: how many frames later the sound comes out than it goes in.
pub fn late(m: *const Module) u32 {
    if (m.off.load(.monotonic)) return 0;
    if (m.kind == .send_return) return m.state.send_return.late(m);
    if (m.kind == .plugin) return m.state.plugin.behind();
    if (m.kind == .pigeon) return m.state.pigeon.late(m);
    var values: [64]f32 = undefined;
    const kind = fxOf(m.kind) orelse return 0;
    for (values[0..m.params.len], m.params) |*v, *p| v.* = @floatFromInt(p.load(.monotonic));
    return fx.behind(kind, values[0..m.params.len], m.rate);
}
/// The jack of a track or a MIDI device that gives every note.
pub fn mouth(m: *const Module) u8 {
    return if (m.kind == .plugin) 1 else Track.all;
}
/// Whether notes leave a track or a MIDI device by this jack.
pub fn speaks(m: *const Module, output: u8) bool {
    return if (m.kind == .plugin) output == m.mouth() else output < Track.phase;
}
/// Can be switched off, so that what comes in goes out unchanged.
pub fn switches(m: *const Module) bool {
    return m.player() or m.effect();
}
pub fn drum(kind: drums.Kind) Kind {
    return std.meta.stringToEnum(Kind, @tagName(kind)).?;
}
/// Runs once per voice of what is plugged in. The others add all voices up.
pub fn poly(kind: Kind) bool {
    if (minerva1Of(kind) != null) return true;
    if (romulus1Of(kind) != null) return true;
    if (workshopOf(kind) != null) return true;
    if (flyOf(kind) != null or primo1Of(kind) != null) return true;
    if (apollo1Of(kind) != null) return true;
    if (vulcanOf(kind) != null or fusionOf(kind) != null or pacificOf(kind) != null) return true;
    if (kind == .fons4 or kind == .cardea6) return true;
    if (kind == .pluto1_vcf) return true;
    if (motionOf(kind)) |k| return k.family() != .event;
    if (worksOf(kind)) |k| return !Works.single(k);
    return oscillates(kind) or vintageOf(kind) != null or westOf(kind) != null or quarryOf(kind) != null or benchOf(kind) != null or wildsOf(kind) != null or marshOf(kind) != null or cabinetOf(kind) != null or switch (kind) {
        .filter, .z1_filter, .adsr, .amp, .lfo, .protein_filter, .protein_control => true,
        else => false,
    };
}

/// Worth skipping when nobody listens.
pub fn heavy(kind: Kind) bool {
    if (kind == .fons4 or kind == .cardea6) return true;
    if (kind == .pluto1_vcf) return true;
    if (vintageOf(kind)) |k| return Vintage.heavy(k);
    return oscillates(kind) or kind == .spillway or kind == .filter or kind == .z1_filter or kind == .protein_filter or kind == .fiddlehead or kind == .moonflower or kind == .dragonfly or kind == .twin_tied_filter;
}
/// The jack that shuts out voices whose envelope is at rest. What is shut out is
/// what comes in at the first jack, or what a chip makes itself.
pub fn shutter(kind: Kind) ?u8 {
    return switch (kind) {
        .amp, .ba662, .cem3360 => 1,
        .cem3394 => 4,
        else => null,
    };
}

/// What the clips make of a setting while they play. The knob itself stays where
/// a hand has put it.
pub const Ride = struct {
    pub const none = std.math.minInt(i32);
    preview: std.atomic.Value(i32) = .init(none),
    /// In the units of the setting, as float bits. No number while no clip moves it.
    value: std.atomic.Value(u32) = .init(nobody),
    /// A CV result for playback and the panel. Never saved as a knob edit.
    cv_value: std.atomic.Value(u32) = .init(nobody),
    /// Set by the main thread. When a clip begins, the audio thread sends away who
    /// does not hold on.
    hand: Wide(Hand) = .init(.away),
    /// Audio thread: the last block in which a clip moved it, and whose clip that was.
    block: u64 = 0,
    by: u32 = 0,
    const nobody: u32 = @bitCast(std.math.nan(f32));
};
/// Whoever turns a knob is stronger than the clip that moves it: as long as the
/// hand holds it, and once it was there, until the clip begins anew.
pub const Hand = enum(u8) { away, was, holds };

/// A value that glides, so that turning a knob does not click.
pub const Glide = struct {
    value: f32 = -1,
    pub fn next(g: *Glide, target: f32, rate: f32) f32 {
        if (g.value < 0) g.value = target;
        if (g.value == target) return target;
        g.value += (target - g.value) * (1 - @exp(-1 / (0.01 * rate)));
        if (@abs(target - g.value) <= 0.00001 * @max(1, target)) g.value = target;
        return g.value;
    }
};
const Delay = struct { line: []Pair, head: usize = 0, time: Glide = .{} };
const Grain = struct {
    engine: grain.Engine = .{},
    snapshot: grain.project.Snapshot = .{},
    /// What SOURCE calls Sample, as the song keeps it. The engine has it at its own rate.
    mine: ?*synth.Clip = null,
    /// For the audio thread, which finds it with the next block.
    heard: std.atomic.Value(?*grain.project.Sample) = .init(null),
    const from_mine = 6;

    /// Main thread, once for each module. If it works, the sound belongs to it.
    pub fn give(g: *Grain, m: *Module, clip: *synth.Clip) !void {
        std.debug.assert(g.mine == null);
        // The keys count whole steps, so the sound is moved onto the next one.
        const at = std.math.clamp(clip.key(), 0, 127);
        const root = @round(at);
        const x = try clip.stepped(m.alloc, @as(f64, @floatFromInt(clip.rate)) / 44100 * @exp2((root - at) / 12));
        defer m.alloc.free(x);
        const s = try grain.project.Sample.create(x.len);
        for (s.pcm, x) |*to, v| to.* = @splat(@intFromFloat(std.math.clamp(v, -1, 1) * 32767));
        g.mine = clip;
        g.heard.store(s, .release);
        std.debug.assert(m.setNamed("SOURCE", from_mine) and m.setNamed("ROOT", @intFromFloat(root)));
    }
};
fn Bank(comptime Voice: type, comptime Setup: type) type {
    return struct { voices: [sig.voices]Voice = @splat(.{}), setup: Setup = undefined };
}
/// The sound of its own is loaded once. Another takes a new module, so that
/// the old one can come back.
const Waves = struct {
    voices: [sig.voices]synth.Wavetable = @splat(.{}),
    setup: synth.Wavetable.Setup = undefined,
    mine: std.atomic.Value(?*synth.Table) = .init(null),
};
const Clouds = struct {
    voices: [sig.voices]synth.Granular = @splat(.{}),
    setup: synth.Granular.Params = undefined,
    mine: std.atomic.Value(?*synth.Clip) = .init(null),
    /// SOURCE says to play it.
    use: bool = false,
};
const Fm = struct {
    voices: [sig.voices]synth.Fm = @splat(.{}),
    /// The envelope of the modulators.
    index: [sig.voices]f32 = @splat(1),
    setup: synth.Fm.Setup = .{},
};
/// Two channels per voice. The right one only runs once it differs.
const Filter = struct {
    channels: [sig.voices][2]synth.Filter = @splat(@splat(.{})),
    stereo: [sig.voices]bool = @splat(false),
    params: synth.Filter.Params = .{},
};
const Z1Filter = struct {
    channels: [sig.voices][2]synth.Z1Filter = @splat(@splat(.{})),
    stereo: [sig.voices]bool = @splat(false),
    setup: synth.Z1Filter.Setup = undefined,
};
const Fx = struct {
    fx: fx.Fx,
    /// Which jacks these are, if there are any.
    side: ?u8,
    cv: ?u8,
    env: bool,
    clock: fx.Clock,
    /// The settings in the units of the panel.
    values: [64]f32 = undefined,
};
const Midi = struct { device: midi.Any, values: [32]i32 = undefined };
const State = union(enum) {
    fx: *Fx,
    midi: *Midi,
    track: *Track,
    tape: *Tape,
    voices: Voices,
    analog: *Bank(synth.Analog, synth.Analog.Setup),
    fm: *Fm,
    space: *Bank(synth.Space, synth.Space.Setup),
    wavetable: *Waves,
    terrain: *Bank(synth.Terrain, synth.Terrain.Params),
    granular: *Clouds,
    katydid: *Bank(synth.Pulsar, synth.Pulsar.Params),
    aspen_grove: *Bank(synth.Additive, synth.Additive.Params),
    opal: *Bank(synth.Scan, synth.Scan.Params),
    ammonite: *Bank(synth.Early, synth.Early.Params),
    ruby: *Bank(synth.Walk, synth.Walk.Params),
    tumbleweed: *Bank(synth.Chaos, synth.Chaos.Params),
    lark: *Bank(synth.Choir, synth.Choir.Params),
    lyrebird: *Bank(synth.Complex, synth.Complex.Params),
    taproot: *Bank(synth.Sub, synth.Sub.Params),
    driftwood: *Bank(synth.Modal, synth.Modal.Params),
    gossamer: *Bank(synth.Strand, synth.Strand.Params),
    bulrush: *Bank(synth.Pipe, synth.Pipe.Params),
    chameleon: *Bank(synth.Macro, synth.Macro.Params),
    string: *Bank(synth.String, synth.String.Params),
    chip: *Bank(synth.Chip, synth.Chip.Setup),
    arcade: *Bank(synth.Arcade, synth.Arcade.Setup),
    z1_filter: *Z1Filter,
    filter: *Filter,
    adsr: struct { voices: [sig.voices]synth.Envelope = @splat(.{}), setup: synth.Envelope.Setup = undefined },
    amp: [3]Glide,
    board: @import("../fx/Pedals/board.zig"),
    mix: [4]Glide,
    input: Glide,
    outward: Glide,
    send_return: Live.Insert,
    events: Live.Events,
    pulse_follow: Live.Pulse,
    cv_out: Voltage,
    cv_in: CvInput,
    delay: Delay,
    grain: *Grain,
    mega_parsec: *Parsec,
    poly_keys: *PolyKeys,
    ion_p8: *IonP8,
    wave16: *Wave16,
    nimbus: *Nimbus,
    sample_keys: *SampleKeys,
    cl1_morph: *Cl1Morph,
    sh101: *Vela08,
    reef: *Reef,
    pocket: *Pocket,
    vintage: *Vintage,
    pacific: *Pacific,
    minerva1: *Minerva1,
    romulus1: *Romulus1,
    workshop: *Workshop,
    fly: *Fly,
    primo1: *Primo1,
    apollo1: *Apollo1,
    vulcan: *Vulcan,
    fusion: *Fusion,
    fons4: *Putney,
    cardea6: *Meridian,
    pluto1_vco: *Series.Osc,
    pluto1_vcf: *Series.Filter,
    west: *West,
    quarry: *Quarry,
    bench: *Bench,
    motion: *Motion,
    works: *Works,
    wilds: *Wilds,
    cabinet: Cabinet.State,
    marsh: *Marsh,
    starling: *Starling,
    slice_x4: *SliceX4,
    dice: *Dice,
    tuner: *Tuner,
    macros: Macros,
    zones: *Zones,
    pigeon: *Pigeon,
    courier: *Courier,
    blend: Zones.Blend,
    channel: *Strip,
    out: struct { gain: Glide = .{}, analysis: *Analysis },
    drums: *Drum.Kit,
    drum: *Drum,
    plugin: *Plugin,
    protein: *Protein,
    lfo: [sig.voices]f32,
    color: struct { channels: [2]synth.Color = @splat(.{}), setup: synth.Color.Setup = undefined },
    transient: struct { stage: synth.Transient = .{}, setup: synth.Transient.Setup, bands: [3]synth.Transient = @splat(.{}), low: Pair = both(0), body: Pair = both(0) },
};

/// What arrives at a module. The plan fills it in before each call.
pub const Inputs = struct {
    values: [max_in][sig.voices][sig.block]Pair,
    /// Voices that arrive at each jack: none, one for all, or `voices`.
    count: [max_in]usize,
    voices: usize,
    notes: [max_notes]*const sig.Notes,
    note_count: usize,
    /// A notes cable came or went, so held notes may never hear their end.
    rewired: bool,
    /// The module stands in a loop, and is asked for one frame at a time.
    loop: bool = false,
    /// Voices that nobody hears in this block, one bit each.
    asleep: u8 = 0,
    /// The cables of the first jack of a console, each by itself.
    parts: [max_parts][sig.block]Pair = undefined,
    part_ids: [max_parts]u64 = undefined,
    part_count: usize = 0,
    /// What stands on the pads of a drum rack.
    pads: *const [Drum.pads]?*Module = &@splat(null),
    pub const max_notes = 16;
    /// What comes after these is added to the last one.
    pub const max_parts = 64;

    /// Room for another cable of a console.
    pub fn part(in: *Inputs, id: u64, from: usize, to: usize) *[sig.block]Pair {
        if (in.part_count == max_parts) return &in.parts[max_parts - 1];
        const x = &in.parts[in.part_count];
        in.part_ids[in.part_count] = id;
        in.part_count += 1;
        @memset(x[from..to], both(0));
        return x;
    }
    pub fn get(in: *const Inputs, jack: usize, voice: usize, i: usize) Pair {
        return switch (in.count[jack]) {
            0 => both(0),
            1 => in.values[jack][0][i],
            else => in.values[jack][voice][i],
        };
    }
    /// What a cable can mean at the most. No pitch, gate or level is ever near it.
    pub const most = 1000;
    /// A voltage, never wild: a module that broke further up must not take the next
    /// one with it. No number at all is nothing, and none is further out than `most`.
    pub fn cvAt(in: *const Inputs, jack: usize, voice: usize, i: usize) f32 {
        const x = in.get(jack, voice, i)[0];
        return if (@abs(x) <= most) x else if (x > most) most else if (x < -most) -most else 0;
    }
    /// All voices together.
    pub fn sum(in: *const Inputs, jack: usize, i: usize) Pair {
        var x = both(0);
        for (0..in.count[jack]) |v| x += in.values[jack][v][i];
        return x;
    }
};

alloc: std.mem.Allocator,
id: u32,
kind: Kind,
/// The skin that it wears on the screen, by its name. What sounds never looks at this.
skin: @import("label.zig") = .{},
about: *const Descriptor,
rate: f32,
/// Main thread: the patch and every plan that contains this module.
refs: usize = 1,
state: State,
params: []std.atomic.Value(i32),
rides: []Ride,
/// Audio thread: some of them have a value.
ridden: bool = false,
/// The parameters on their way to where the knobs point. Curved ones as octaves.
smooth: []f32,
/// The gates of the last frame.
gates: [sig.voices]bool = @splat(false),
/// What the modulators of an FM voice keep of their envelope from frame to frame.
fall: f32 = 0,
/// What the sound of each voice swings around, which some oscillators need to lose.
rest: [sig.voices]f32 = @splat(0),
/// Where a filter's cutoff begins in this block, and its way per frame, in octaves.
start: f32 = 0,
slope: f32 = 0,
/// Which notes cables led here, as a sum of their numbers.
wiring: u64 = 0,
/// Main thread: some plan has had this module.
planned: bool = false,
/// Fixed from the beginning: it plays for a file and not for loudspeakers.
offline: bool = false,
/// The channel of a track that is frozen. Whatever only leads there is left out of the
/// plan, and costs nothing.
cold: bool = false,
/// One for each jack.
out: []Signal,
/// The last frame of the block before, for cables that run backwards.
tail: [][sig.voices]Pair,
/// Main thread: the drum rack that this stands in, or 0, and on which pad.
parent: u32 = 0,
pad: u8 = 0,
/// Main thread: the drum pad, modulation matrix route or amplifier on the panel.
chosen: u8 = 0,
/// Pads that were hit with the mouse, one bit each.
poked: Wide(u64) = .init(0),
/// An effect that is off lets the sound through as it is, and a MIDI device the notes.
off: std.atomic.Value(bool) = .init(false),
through: Glide = .{},
/// Recent peak for the editor, as float bits.
level: std.atomic.Value(u32) = .init(0),

/// A plug-in for an MPC has a rack with one device in it, and carries no others along. Its
/// root file says which kinds that needs.
fn here(comptime kind: Kind) bool {
    const root = @import("root");
    return !@hasDecl(root, "has") or root.has(@tagName(kind));
}
fn make(alloc: std.mem.Allocator, comptime T: type) !*T {
    const x = try alloc.create(T);
    x.* = .{};
    return x;
}
pub fn create(alloc: std.mem.Allocator, kind: Kind, id: u32, rate: f32) !*Module {
    const d = describe(kind);
    const m = try alloc.create(Module);
    errdefer alloc.destroy(m);
    const params = try alloc.alloc(std.atomic.Value(i32), d.params.len);
    errdefer alloc.free(params);
    for (params, d.params) |*p, spec| p.* = .init(spec.initial);
    const rides = try alloc.alloc(Ride, d.params.len);
    errdefer alloc.free(rides);
    @memset(rides, .{});
    const smooth = try alloc.alloc(f32, d.params.len);
    errdefer alloc.free(smooth);
    @memset(smooth, std.math.nan(f32));
    const out = try alloc.alloc(Signal, d.out.len);
    errdefer alloc.free(out);
    for (out, d.out) |*o, port| o.* = .silent(port.type);
    const tail = try alloc.alloc([sig.voices]Pair, d.out.len);
    errdefer alloc.free(tail);
    @memset(tail, @splat(both(0)));
    m.* = .{ .alloc = alloc, .id = id, .kind = kind, .about = d, .rate = rate, .params = params, .rides = rides, .smooth = smooth, .out = out, .tail = tail, .state = undefined };
    m.state = switch (kind) {
        .pales3_tide, .pales3_rise, .pales3_glow, .pales3_kite, .pales3_dune, .pales3_orbit, .pales3_trace, .pales3_mirage, .pales3_prism => .{ .pacific = try Pacific.create(alloc, pacificOf(kind).?, id) },
        .mn_core, .mn_relay, .mn_memory, .mn_filter => .{ .minerva1 = try Minerva1.create(alloc, minerva1Of(kind).?, id) },
        .rm_strike, .rm_string, .rm_bridge, .rm_body, .rm_saw, .rm_contour, .rm_bus, .rm_sum, .rm_poles, .rm_modes, .rm_gain => .{ .romulus1 = try Romulus1.create(alloc, romulus1Of(kind).?, id) },
        .fx_core, .fx_air, .fx_ring, .fx_poles, .fx_modes, .fx_env, .fx_gain, .ve_core, .ve_slope, .ve_step, .ve_math, .ve_fold, .ve_q, .ve_phase, .ve_gain, .dx_osc, .dx_lfo, .dx_env, .dx_sum, .dx_vcf, .dx_vca, .st_osc, .st_lfo, .st_env, .st_mix, .st_vcf, .st_vca, .sc_osc, .sc_lfo, .sc_hold, .sc_env, .sc_ring, .sc_vcf, .sc_multi, .sc_vca, .de_motor, .de_film, .de_relay, .de_pad, .de_bank, .de_life, .de_bus, .de_key, .de_spring, .de_tape, .b21_bank, .b21_voc, .b21_caps, .b21_asr, .b21_phase, .b21_shift, .b21_osc, .b21_shape, .b21_clip, .b21_ladder, .b21_gain, .b21_env, .b21_svf, .b21_noise, .b21_hold, .b21_pll, .b21_walk, .b21_rect, .b21_clock, .b21_seq, .b21_quant, .b21_cells, .b21_matrix, .dl_source, .dl_env, .dl_filter => .{ .workshop = try Workshop.create(alloc, workshopOf(kind).?, rate) },
        .kf_hornet, .kf_house, .kf_bee, .kf_ant => .{ .fly = try Fly.create(alloc, flyOf(kind).?) },
        .pr_core, .pr_mix, .pr_filter, .pr_env, .pr_amp => .{ .primo1 = try Primo1.create(alloc, primo1Of(kind).?, id) },
        .ap_core, .ap_env, .ap_window, .ap_return, .ap_motion, .ap_space => .{ .apollo1 = try Apollo1.create(alloc, apollo1Of(kind).?, id) },
        .vu_core, .vu_phase, .vu_wave, .vu_motion, .vu_vector, .vu_fold, .vu_twin, .vu_gate, .vu_cloud => .{ .vulcan = try Vulcan.create(alloc, vulcanOf(kind).?, id) },
        .consus7_random, .consus7_vco, .consus7_vca, .consus7_ring, .consus7_lpf, .consus7_formant, .consus7_stage, .consus7_contour, .consus7_hold, .consus7_mixer => .{ .fusion = try Fusion.create(alloc, fusionOf(kind).?, id) },
        .fons4 => .{ .fons4 = try Putney.create(alloc, id) },
        .cardea6 => .{ .cardea6 = try Meridian.create(alloc, id) },
        .pluto1_vco => .{ .pluto1_vco = try Series.Osc.create(alloc, id) },
        .pluto1_vcf => .{ .pluto1_vcf = try make(alloc, Series.Filter) },
        .track => .{ .track = try make(alloc, Track) },
        .tape => blk: {
            Tape.prepare();
            const t = try make(alloc, Tape);
            errdefer alloc.destroy(t);
            try t.furnish(alloc);
            break :blk .{ .tape = t };
        },
        .voices => .{ .voices = .{} },
        .analog => if (comptime !here(.analog)) return error.LeftOut else .{ .analog = try make(alloc, @TypeOf(m.state.analog.*)) },
        .fm => if (comptime !here(.fm)) return error.LeftOut else .{ .fm = try make(alloc, Fm) },
        .space => if (comptime !here(.space)) return error.LeftOut else .{ .space = try make(alloc, @TypeOf(m.state.space.*)) },
        .wavetable => if (comptime !here(.wavetable)) return error.LeftOut else blk: {
            synth.Wavetable.prepare();
            break :blk .{ .wavetable = try make(alloc, Waves) };
        },
        .terrain => if (comptime !here(.terrain)) return error.LeftOut else blk: {
            synth.Terrain.prepare();
            break :blk .{ .terrain = try make(alloc, @TypeOf(m.state.terrain.*)) };
        },
        .granular => if (comptime !here(.granular)) return error.LeftOut else blk: {
            synth.Granular.prepare();
            break :blk .{ .granular = try make(alloc, Clouds) };
        },
        .string => if (comptime !here(.string)) return error.LeftOut else .{ .string = try make(alloc, @TypeOf(m.state.string.*)) },
        .chip => if (comptime !here(.chip)) return error.LeftOut else .{ .chip = try make(alloc, @TypeOf(m.state.chip.*)) },
        .arcade => if (comptime !here(.arcade)) return error.LeftOut else .{ .arcade = try make(alloc, @TypeOf(m.state.arcade.*)) },
        .katydid => if (comptime !here(.katydid)) return error.LeftOut else .{ .katydid = try make(alloc, @TypeOf(m.state.katydid.*)) },
        .aspen_grove => if (comptime !here(.aspen_grove)) return error.LeftOut else .{ .aspen_grove = try make(alloc, @TypeOf(m.state.aspen_grove.*)) },
        .opal => if (comptime !here(.opal)) return error.LeftOut else blk: {
            synth.Scan.prepare();
            break :blk .{ .opal = try make(alloc, @TypeOf(m.state.opal.*)) };
        },
        .ruby => if (comptime !here(.ruby)) return error.LeftOut else .{ .ruby = try make(alloc, @TypeOf(m.state.ruby.*)) },
        .tumbleweed => if (comptime !here(.tumbleweed)) return error.LeftOut else .{ .tumbleweed = try make(alloc, @TypeOf(m.state.tumbleweed.*)) },
        .ammonite => if (comptime !here(.ammonite)) return error.LeftOut else .{ .ammonite = try make(alloc, @TypeOf(m.state.ammonite.*)) },
        .lark => if (comptime !here(.lark)) return error.LeftOut else .{ .lark = try make(alloc, @TypeOf(m.state.lark.*)) },
        .lyrebird => if (comptime !here(.lyrebird)) return error.LeftOut else blk: {
            synth.fold.prepare();
            break :blk .{ .lyrebird = try make(alloc, @TypeOf(m.state.lyrebird.*)) };
        },
        .taproot => if (comptime !here(.taproot)) return error.LeftOut else .{ .taproot = try make(alloc, @TypeOf(m.state.taproot.*)) },
        .driftwood => if (comptime !here(.driftwood)) return error.LeftOut else .{ .driftwood = try make(alloc, @TypeOf(m.state.driftwood.*)) },
        .gossamer => if (comptime !here(.gossamer)) return error.LeftOut else .{ .gossamer = try make(alloc, @TypeOf(m.state.gossamer.*)) },
        .bulrush => if (comptime !here(.bulrush)) return error.LeftOut else .{ .bulrush = try make(alloc, @TypeOf(m.state.bulrush.*)) },
        .chameleon => if (comptime !here(.chameleon)) return error.LeftOut else .{ .chameleon = try make(alloc, @TypeOf(m.state.chameleon.*)) },
        .fiddlehead, .moonflower, .foothills, .dandelion => .{ .west = try West.create(alloc, westOf(kind).?) },
        .icicle, .resin, .mangrove, .toad, .walrus, .shale, .lamprey, .rainfall, .butte => .{ .quarry = try Quarry.create(alloc, quarryOf(kind).?, rate) },
        .dual_scope, .coin_gate, .volt_recorder, .clock_multiplier => .{ .bench = try Bench.create(alloc, benchOf(kind).?, id) },
        .orb_weaver, .cicada, .stepping_stones, .beaver, .estuary, .whirlpool, .braided_river, .tributary, .river_delta, .confluence, .millipede, .shift_r8, .fan_q7, .gate_echo_d4, .shuffle_s6, .stutter_p4, .polar_j2, .compand_c8, .surround51 => .{ .works = try Works.create(alloc, worksOf(kind).?, rate) },
        .dragonfly, .beehive, .centipede, .switchback, .crossroads => .{ .wilds = try Wilds.create(alloc, wildsOf(kind).?) },
        .trident, .geyser, .spillway, .headwaters, .twin_lag, .prism_cv, .vesta1_steps, .vesta1_relay => .{ .cabinet = .init(cabinetOf(kind).?) },
        .burst_gate, .melody_walker, .quad_phase_lfo, .twin_tied_filter => .{ .marsh = try Marsh.create(alloc, marshOf(kind).?) },
        .z1_filter => if (comptime !here(.z1_filter)) return error.LeftOut else .{ .z1_filter = try make(alloc, Z1Filter) },
        .filter => blk: {
            synth.Filter.prepare();
            break :blk .{ .filter = try make(alloc, Filter) };
        },
        .adsr => .{ .adsr = .{} },
        .amp => .{ .amp = @splat(.{}) },
        .board_split, .board_return => .{ .board = .{} },
        .mix => .{ .mix = @splat(.{}) },
        .input => .{ .input = .{} },
        .outward => .{ .outward = .{} },
        .send_return => .{ .send_return = try Live.Insert.init(alloc, rate) },
        .midi_scope, .mpe_bend, .cc_line => .{ .events = .{} },
        .pulse_follow => .{ .pulse_follow = .{} },
        .cv_out => .{ .cv_out = .{} },
        .cv_in => .{ .cv_in = .{} },
        .delay => blk: {
            const line = try alloc.alloc(Pair, @as(usize, @intFromFloat(rate)) + 2);
            @memset(line, both(0));
            break :blk .{ .delay = .{ .line = line } };
        },
        .grain => if (comptime !here(.grain)) return error.LeftOut else blk: {
            const g = try make(alloc, Grain);
            errdefer alloc.destroy(g);
            try g.engine.init(rate);
            break :blk .{ .grain = g };
        },
        .mega_parsec => if (comptime !here(.mega_parsec)) return error.LeftOut else .{ .mega_parsec = try Parsec.create(alloc, id) },
        .cl1_morph => if (comptime !here(.cl1_morph)) return error.LeftOut else .{ .cl1_morph = try Cl1Morph.create(alloc, rate) },
        .keys, .mallet, .helix_f8, .artemis, .octavia, .traveler, .leto, .ceres => .{ .poly_keys = try PolyKeys.create(alloc) },
        .ion_p8 => if (comptime !here(.ion_p8)) return error.LeftOut else .{ .ion_p8 = try IonP8.create(alloc, rate) },
        .wave16 => if (comptime !here(.wave16)) return error.LeftOut else .{ .wave16 = try Wave16.create(alloc, id) },
        .nimbus => if (comptime !here(.nimbus)) return error.LeftOut else .{ .nimbus = try Nimbus.create(alloc, id) },
        .sample_keys => if (comptime !here(.sample_keys)) return error.LeftOut else .{ .sample_keys = try SampleKeys.create(alloc) },
        .sh101 => if (comptime !here(.sh101)) return error.LeftOut else blk: {
            const x = try alloc.create(Vela08);
            x.* = .init(rate, id);
            break :blk .{ .sh101 = x };
        },
        .fm1_pocket, .fm1_analog, .fm1_lofi, .fm1_noise, .fm1_phase, .fm1_trio, .fm1_wheel => blk: {
            const x = try alloc.create(Pocket);
            x.init(kind, rate);
            break :blk .{ .pocket = x };
        },
        .reef => if (comptime !here(.reef)) return error.LeftOut else blk: {
            const x = try alloc.create(Reef);
            x.* = .init(rate, id);
            break :blk .{ .reef = x };
        },
        .channel => .{ .channel = try Strip.create(alloc) },
        .out => blk: {
            const meter = try alloc.create(Analysis);
            meter.* = .init(rate);
            break :blk .{ .out = .{ .analysis = meter } };
        },
        .drums => if (comptime !here(.drums)) return error.LeftOut else .{ .drums = try make(alloc, Drum.Kit) },
        .tuner => if (comptime !here(.tuner)) return error.LeftOut else .{ .tuner = try Tuner.create(alloc, rate) },
        .macros => .{ .macros = .{} },
        .zones => if (comptime !here(.zones)) return error.LeftOut else .{ .zones = try make(alloc, Zones) },
        .pigeon => if (comptime !here(.pigeon)) return error.LeftOut else .{ .pigeon = try make(alloc, Pigeon) },
        .courier => if (comptime !here(.courier)) return error.LeftOut else .{ .courier = try make(alloc, Courier) },
        .blend => .{ .blend = .{} },
        .slice_x4 => if (comptime !here(.slice_x4)) return error.LeftOut else .{ .slice_x4 = try SliceX4.create(alloc, rate) },
        .dice => .{ .dice = try Dice.create(alloc, rate) },
        .starling => if (comptime !here(.starling)) return error.LeftOut else .{ .starling = try Starling.create(alloc, rate) },
        .lfo => .{ .lfo = @splat(0) },
        .color => .{ .color = .{} },
        .transient => .{ .transient = .{ .setup = .init(rate) } },
        .protein_osc, .protein_filter, .protein_effect, .protein_control => .{ .protein = try .create(alloc, Protein.sortOf(kind).?, rate, id) },
        // Empty until somebody loads a unit.
        .plugin => if (comptime !here(.plugin)) return error.LeftOut else blk: {
            const p = try alloc.create(Plugin);
            p.* = .{ .alloc = alloc };
            break :blk .{ .plugin = p };
        },
        else => if (fxOf(kind)) |k| blk: {
            const info = fx.info(k);
            std.debug.assert(d.params.len <= 64);
            const x = try alloc.create(Fx);
            errdefer alloc.destroy(x);
            x.* = .{ .fx = try fx.create(alloc, k, rate), .side = if (info.side != null) 1 else null, .cv = if (info.cv != null) @intCast(d.in.len - 1) else null, .env = info.env != null, .clock = .{ .rate = rate } };
            break :blk .{ .fx = x };
        } else if (motionOf(kind)) |k| .{ .motion = try Motion.create(alloc, k) } else if (midiOf(kind)) |k| blk: {
            const x = try alloc.create(Midi);
            errdefer alloc.destroy(x);
            x.* = .{ .device = try midi.create(alloc, k) };
            break :blk .{ .midi = x };
        } else if (vintageOf(kind)) |k| .{ .vintage = try Vintage.create(alloc, k, id) } else blk: {
            const x = try alloc.create(Drum);
            errdefer alloc.destroy(x);
            x.* = .{ .synth = try .create(alloc, synthOf(kind).?, rate) };
            @memset(&x.values, std.math.minInt(i32));
            break :blk .{ .drum = x };
        },
    };
    if (m.state == .protein) m.state.protein.reset(m);
    return m;
}
pub fn release(m: *Module) void {
    m.refs -= 1;
    if (m.refs > 0) return;
    switch (m.state) {
        .grain => |g| {
            g.engine.fx.deinit();
            if (g.heard.raw) |x| x.release();
            if (g.mine) |x| x.destroy();
            m.alloc.destroy(g);
        },
        .send_return => |d| m.alloc.free(d.dry),
        .pulse_follow, .events => {},
        .delay => |d| m.alloc.free(d.line),
        .track => |t| {
            t.score.relay.deinit();
            m.alloc.destroy(t);
        },
        .tape => |t| {
            t.deinit();
            m.alloc.destroy(t);
        },
        .drum => |d| {
            d.synth.destroy(m.alloc);
            m.alloc.destroy(d);
        },
        .fx => |x| {
            fx.destroy(x.fx, m.alloc);
            m.alloc.destroy(x);
        },
        .midi => |x| {
            midi.destroy(x.device, m.alloc);
            m.alloc.destroy(x);
        },
        .plugin => |p| {
            p.deinit();
            m.alloc.destroy(p);
        },
        .minerva1 => |x| x.destroy(m.alloc),
        .romulus1 => |x| x.destroy(m.alloc),
        .workshop => |x| x.destroy(m.alloc),
        .fly => |x| x.destroy(m.alloc),
        .primo1 => |x| x.destroy(m.alloc),
        .apollo1 => |x| x.destroy(m.alloc),
        .vulcan => |x| x.destroy(m.alloc),
        .poly_keys => |x| x.destroy(m.alloc),
        .ion_p8 => |x| x.destroy(m.alloc),
        .wave16 => |x| x.destroy(m.alloc),
        .sample_keys => |x| x.destroy(m.alloc),
        .protein => |p| p.destroy(),
        .slice_x4 => |p| p.destroy(m.alloc),
        .dice => |p| p.destroy(m.alloc),
        .quarry => |p| p.destroy(m.alloc),
        .bench => |p| p.destroy(m.alloc),
        .works => |p| p.destroy(m.alloc),
        .wavetable => |b| {
            if (b.mine.raw) |x| x.destroy();
            m.alloc.destroy(b);
        },
        .granular => |b| {
            if (b.mine.raw) |x| x.destroy();
            m.alloc.destroy(b);
        },
        .out => |o| m.alloc.destroy(o.analysis),
        .pigeon => |p| {
            if (p.channel) |channel| channel.release();
            m.alloc.destroy(p);
        },
        .cabinet, .voices, .adsr, .amp, .mix, .board, .input, .outward, .cv_out, .cv_in, .lfo, .color, .transient, .macros, .blend => {},
        inline else => |p| m.alloc.destroy(p),
    }
    m.alloc.free(m.params);
    m.alloc.free(m.rides);
    m.alloc.free(m.smooth);
    m.alloc.free(m.out);
    m.alloc.free(m.tail);
    m.alloc.destroy(m);
}
/// Main thread.
pub fn set(m: *Module, i: usize, v: i32) void {
    const spec = &describe(m.kind).params[i];
    m.params[i].store(std.math.clamp(v, spec.min, spec.max), .monotonic);
}
/// Where a knob goes with a double click.
pub fn begins(m: *const Module, i: usize) i32 {
    if (m.state == .protein) if (i < m.state.protein.count) return Protein.positionOf(&m.state.protein.turns[i], m.state.protein.turns[i].start);
    return m.about.params[i].initial;
}
/// Files name knobs in settings, automation, mappings and mix memories.
/// Hush called its cut REDUCE DB in the first files that had it.
pub fn settingIndex(m: *const Module, name: []const u8) ?usize {
    const current = if (m.kind == .denoiser and std.mem.eql(u8, name, "REDUCE DB")) "CUT DB" else name;
    for (m.about.params, 0..) |spec, i| if (std.mem.eql(u8, spec.name, current)) return i;
    return null;
}
/// By name, for settings that are written down somewhere.
pub fn setNamed(m: *Module, name: []const u8, v: i32) bool {
    const i = m.settingIndex(name) orelse return false;
    m.set(i, v);
    return true;
}
/// Where the knob points. While a clip moves the setting, that is not what counts.
pub fn get(m: *const Module, i: usize) i32 {
    return m.params[i].load(.monotonic);
}
/// Where a clip has moved a setting, if one does and no hand is stronger.
pub fn led(m: *const Module, i: usize) ?f32 {
    const x = &m.rides[i];
    const v: f32 = @bitCast(x.value.load(.monotonic));
    return if (std.math.isNan(v) or x.hand.load(.monotonic) != .away) null else v;
}
/// Whether a clip would move a setting, if no hand were stronger.
pub fn wanted(m: *const Module, i: usize) bool {
    return !std.math.isNan(@as(f32, @bitCast(m.rides[i].value.load(.monotonic))));
}
/// The hand that has turned a setting does not mind the clip any more.
pub fn yield(m: *Module, i: usize) void {
    _ = m.rides[i].hand.cmpxchgStrong(.was, .away, .monotonic, .monotonic);
}
/// The position before CV, including a macro, preview or automation.
pub fn baseValue(m: *const Module, i: usize) f32 {
    const v = m.rides[i].preview.load(.acquire);
    if (v != Ride.none) return @floatFromInt(v);
    return m.led(i) orelse @floatFromInt(m.get(i));
}
/// Audio thread. Sum all cable depths before clamping in the knob's scale.
pub fn modulate(m: *Module, i: usize, amount: f32) void {
    var bits = Ride.nobody;
    if (amount != 0 and std.math.isFinite(amount)) {
        const share = m.shareAt(i, m.baseValue(i));
        const p = &m.about.params[i];
        const value = m.valueAt(i, std.math.clamp(share + amount, 0, 1));
        bits = @bitCast(std.math.clamp(value, @as(f32, @floatFromInt(p.min)), @as(f32, @floatFromInt(p.max))));
    }
    m.rides[i].cv_value.store(bits, .monotonic);
}
pub fn heard(m: *const Module, i: usize) f32 {
    const v = m.rides[i].cv_value.load(.monotonic);
    return if (v != Ride.nobody) @bitCast(v) else m.baseValue(i);
}
/// The same as a whole number.
pub fn nearest(m: *const Module, i: usize) i32 {
    const v = m.rides[i].cv_value.load(.monotonic);
    if (v != Ride.nobody) return @intFromFloat(@round(@as(f32, @bitCast(v))));
    return m.baseNearest(i);
}
/// Start edits from the knob position, never from a momentary CV peak.
pub fn baseNearest(m: *const Module, i: usize) i32 {
    const trial = m.rides[i].preview.load(.acquire);
    if (trial != Ride.none) return trial;
    return if (m.led(i)) |led_value| @intFromFloat(@round(led_value)) else m.get(i);
}
/// Main thread: whether a setting has no place on the panel, at least not now.
pub fn hides(m: *const Module, i: usize) bool {
    if (m.kind == .mod_matrix) return i / 11 != m.chosen;
    return m.about.params[i].hidden or m.state == .plugin and !m.state.plugin.shows(i);
}
/// The same for a jack, and what it is called.
pub fn shows(m: *const Module, output: bool, jack: usize) bool {
    if (m.kind == .drums and output and jack >= Drum.outputs.len) return false;
    return m.state != .plugin or m.state.plugin.shown_jacks.has(output, jack);
}
pub fn jackName(m: *const Module, output: bool, jack: usize) []const u8 {
    if (!output) if (m.cvParam(jack)) |i| return m.about.params[i].name;
    if (m.state == .plugin) return m.state.plugin.jackName(output, jack);
    if (m.kind == .input and output) return way_names[@intCast(m.get(1))][jack];
    return (if (output) m.about.out else m.about.in)[jack].name;
}
/// Only automatable settings that the audio processor actually reads.
/// Hardware routing, track monitoring and master controls stay manual.
/// Plug-ins and macros have their own CV jacks and depth controls.
pub fn cvInput(m: *const Module, i: usize) ?u8 {
    if (m.parent != 0 or i >= 256 - cv_base or !m.movable(i)) return null;
    const p = m.about.params[i];
    if (p.min >= p.max) return null;
    switch (m.kind) {
        .track, .tape, .input, .out, .send_return, .midi_scope, .pulse_follow, .outward, .cv_in, .cv_out, .pigeon, .courier, .plugin, .macros => return null,
        .protein_control, .protein_osc, .protein_effect, .protein_filter => return null,
        .channel => if (p.labels != null) return null,
        else => {},
    }
    return @intCast(cv_base + i);
}
pub fn cvParam(m: *const Module, input: usize) ?usize {
    if (input < cv_base) return null;
    const i = input - cv_base;
    _ = m.cvInput(i) orelse return null;
    return i;
}
pub fn inputType(m: *const Module, input: usize) ?sig.Type {
    if (input < m.about.in.len) return m.about.in[input].type;
    return if (m.cvParam(input) != null) .cv else null;
}
/// Whether a clip may move a setting. It cannot if the rack has to make room for
/// it first, or if others follow from it.
pub fn moves(m: *const Module, i: usize) bool {
    return m.movable(i) and (m.kind == .mod_matrix or !m.hides(i));
}
/// The same for any thread, whether it is on the panel right now or not.
pub fn movable(m: *const Module, i: usize) bool {
    if (i >= m.params.len) return false;
    const p = &m.about.params[i];
    // SOLO belongs to all tracks together.
    return !p.hidden and !p.fixed and !(m.kind == .channel and i == 3);
}
/// Audio thread: a clip of the track `by` moves a setting to a share of its way.
pub fn ride(m: *Module, i: usize, share: f32, block: u64, by: u32) void {
    m.ridden = true;
    m.rides[i].value.store(@bitCast(m.valueAt(i, share)), .monotonic);
    m.rides[i].block = block;
    m.rides[i].by = by;
}
/// Audio thread: gives a setting back to its knob.
pub fn free(m: *Module, i: usize) void {
    m.rides[i].value.store(Ride.nobody, .monotonic);
}
/// Levels go by the way of their faders.
pub fn fades(m: *const Module, i: usize) bool {
    return i == 0 and (m.kind == .channel or m.kind == .out);
}
/// The value of a setting at a share of its way, and how far on its way a value is.
pub fn valueAt(m: *const Module, i: usize, share: f32) f32 {
    const p = &m.about.params[i];
    const v = if (m.fades(i)) fadeAt(p, share) else sweepAt(p, share);
    return if (p.labels != null) @round(v) else v;
}
pub fn shareAt(m: *const Module, i: usize, value: f32) f32 {
    const p = &m.about.params[i];
    return if (m.fades(i)) fadeOf(p, value) else sweepOf(p, value);
}
/// A knob that sweeps evenly in its own scale.
pub fn sweepAt(p: *const Param, share: f32) f32 {
    const low, const high = scaleOf(p);
    const x = low + std.math.clamp(share, 0, 1) * (high - low);
    return if (p.log) @exp2(x) else x;
}
pub fn sweepOf(p: *const Param, value: f32) f32 {
    const low, const high = scaleOf(p);
    return ((if (p.log) @log2(value) else value) - low) / (high - low);
}
fn scaleOf(p: *const Param) [2]f32 {
    const low: f32 = @floatFromInt(p.min);
    const high: f32 = @floatFromInt(p.max);
    return if (p.log) .{ @log2(low), @log2(high) } else .{ low, high };
}
/// A fader. Zero decibels are near the top.
pub fn fadeAt(p: *const Param, share: f32) f32 {
    const x = std.math.clamp(share, 0, 1);
    return x * x * @as(f32, @floatFromInt(p.max));
}
pub fn fadeOf(p: *const Param, value: f32) f32 {
    return @sqrt(value / @as(f32, @floatFromInt(p.max)));
}
fn percent(m: *const Module, i: usize) f32 {
    return m.heard(i) * 0.01;
}
/// The setting of an oscillator, counted after the ones they all have.
fn setting(m: *const Module, i: usize) f32 {
    return m.smooth[own + i];
}
fn part(m: *const Module, i: usize) f32 {
    return m.setting(i) * 0.01;
}
fn pick(m: *const Module, comptime E: type, i: usize) E {
    return @fromBackingInt(@intCast(m.nearest(i)));
}
/// Moves the smoothed settings along by one block. True if any has moved.
pub fn follow(m: *Module, frames: usize) bool {
    const reach = 1 - @exp(-@as(f32, @floatFromInt(frames)) / (0.008 * m.rate));
    var moved = false;
    for (m.smooth, m.about.params, 0..) |*s, *spec, i| {
        const raw = m.heard(i);
        const target = if (spec.log) @log2(raw) else raw;
        if (s.* == target) continue;
        moved = true;
        const near: f32 = if (spec.log) 0.001 else 0.01;
        if (spec.labels != null or !(@abs(target - s.*) > near)) s.* = target else s.* += (target - s.*) * reach;
    }
    return moved;
}

/// A downstream gate can close one card while its neighbors keep playing.
/// Clear every tap for the requested slice, including CV sent by a voice.
pub fn restLane(m: *Module, in: *const Inputs, lane: usize, from: usize, to: usize) bool {
    if (in.asleep >> @intCast(lane) & 1 == 0) return false;
    for (m.out) |*jack| switch (jack.*) {
        .audio => |*a| @memset(a.data[lane][from..to], both(0)),
        .cv => |*c| @memset(c.data[lane][from..to], 0),
        .notes => unreachable,
    };
    return true;
}

/// Audio thread: compute the frames from `from` up to `to`. A module inside a
/// loop is asked for one frame at a time, any other for the whole block.
pub fn process(m: *Module, in: *const Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    // Every jack, not only the first one, has all the voices.
    if (poly(m.kind)) for (m.out) |*jack| switch (jack.*) {
        .notes => {},
        inline else => |*o| o.voices = in.voices,
    };
    switch (m.state) {
        .track => |t| if (from == 0) {
            if (in.rewired) t.unplug();
            t.process(m.out, ctx);
        },
        .tape => |t| {
            t.process(in, m.pick(Tape.Monitor, 0), m.out, ctx, from, to);
            t.deck.mix(ctx, from, m.out[0].audio.data[0][from..to]);
        },
        .voices => |*v| if (from == 0) {
            if (in.rewired) v.clear();
            const glide = m.heard(1) / 1000;
            // By rate, the time is for one octave.
            const even = m.nearest(6) == 1 and glide > 0;
            v.cards = m.pick(Voices.Cards, 7);
            v.keep = m.pick(Voices.Keep, 8);
            _ = v.retune(ctx.tuning);
            v.process(&.{
                .used = @intCast(m.nearest(0)),
                .glide = if (glide == 0) 1 else if (even) 1 / (glide * m.rate) else 1 - @exp(-3 / (glide * m.rate)),
                .legato = m.nearest(2) == 1,
                .bend = m.heard(3) / 12,
                .reach = 1 - @exp(-1 / (0.004 * m.rate)),
                .each = @intCast(m.nearest(4)),
                .detune = m.heard(5) / 1200,
                .even = even,
                .curve = if (m.nearest(9) == 0) 1 else @exp2(-m.heard(9) / 66),
                .sway = m.heard(10) / 1200,
                .pace = m.heard(11) / 100 / m.rate,
            }, in.notes[0..in.note_count], m.out, ctx.frames);
        },
        .analog, .fm, .space, .wavetable, .terrain, .granular, .string, .chip, .arcade, .katydid, .aspen_grove, .opal, .ruby, .tumbleweed, .lark, .ammonite, .lyrebird, .taproot, .driftwood, .gossamer, .bulrush, .chameleon => m.oscillate(in, ctx, from, to),
        .z1_filter => m.z1Filter(in, ctx, from, to),
        .filter => m.filter(in, ctx, from, to),
        .adsr => |*e| {
            if (from == 0 and m.follow(ctx.frames)) e.setup = .init(@exp2(m.smooth[0]) / 1000, @exp2(m.smooth[1]) / 1000, m.smooth[2] / 100, @exp2(m.smooth[3]) / 1000, m.rate);
            for (0..in.voices) |v| for (from..to) |i| {
                const edge = m.gate(in, 0, v, i);
                if (edge == .rise) e.voices[v].on();
                if (edge == .fall) e.voices[v].off();
                m.out[0].cv.data[v][i] = e.voices[v].tick(&e.setup);
            };
        },
        .amp => |*g| for (from..to) |i| {
            const level = g[0].next(m.percent(0), m.rate);
            // Without a cable there is nothing to close it.
            const depth = if (in.count[1] == 0) 0 else g[1].next(m.percent(1), m.rate);
            const touch = if (in.count[2] == 0) 0 else g[2].next(m.percent(2), m.rate);
            for (0..in.voices) |v| {
                const gain = level * (1 - depth + depth * unit(in.cvAt(1, v, i))) * (1 - touch + touch * unit(in.cvAt(2, v, i)));
                m.out[0].audio.data[v][i] = in.get(0, v, i) * both(gain);
            }
        },
        .board => |*b| b.process(m, in, from, to),
        .mix => |*g| for (from..to) |i| {
            var x = both(0);
            for (g, 0..) |*level, k| x += in.sum(k, i) * both(level.next(m.percent(k), m.rate));
            m.out[0].audio.data[0][i] = x;
        },
        .input => |*g| {
            const goal = @exp2(m.heard(0) / 6.0206);
            const first: u8 = @intCast(bank * m.get(1));
            if (ctx.input) |*x| if (x.bare) for (ways, m.out[0..ways.len]) |way, *o| {
                o.audio.voices = @intFromBool(way[0] < @max(1, x.count));
            };
            for (from..to) |i| {
                const gain = both(g.next(goal, m.rate));
                for (ways, m.out[0..ways.len]) |way, *o| o.audio.data[0][i] = if (ctx.input) |*x| channelsOf(x, .{ first + way[0], first + way[1] }, i) * gain else both(0);
            }
        },
        .events => |*ev| ev.process(m, in, ctx.frames),
        .pulse_follow => |*pulse| pulse.process(m, in, ctx, from, to),
        .send_return => |*insert| insert.process(m, in, ctx, from, to),
        .outward => |*g| {
            const goal = @exp2(m.heard(1) / 6.0206);
            for (from..to) |i| {
                m.out[0].audio.data[0][i] = @max(both(-1), @min(both(1), finite(in.sum(0, i) * both(g.next(goal, m.rate)))));
            }
        },
        .delay => |*d| for (from..to) |i| {
            d.line[d.head] = finite(in.sum(0, i));
            // Fixed offsets are intentional delay, outside host PDC.
            const time = switch (m.nearest(1)) {
                1 => @min(m.rate, m.heard(2)),
                2 => @min(m.rate, m.heard(3) * m.rate / 34300),
                else => @max(1, d.time.next(m.heard(0) * m.rate / 1000, m.rate)),
            };
            const whole: usize = @intFromFloat(time);
            const n = d.line.len;
            const a = d.line[(d.head + n - @min(whole, n - 1)) % n];
            const b = d.line[(d.head + n - @min(whole + 1, n - 1)) % n];
            m.out[0].audio.data[0][i] = a + (b - a) * both(time - @floor(time));
            d.head = (d.head + 1) % n;
        },
        .grain => |g| {
            const e = &g.engine;
            if (from == 0) {
                if (in.rewired) {
                    e.release(-1, -1, -1, false);
                    e.bend = 0;
                    e.weights = @splat(0);
                }
                g.snapshot.samples[16] = g.heard.load(.acquire);
                e.touch = @as(f32, @floatFromInt(m.nearest(grain.controls.specs.len))) * 0.01;
                e.tuning = &ctx.tuning.off;
                var values: grain.controls.Values = undefined;
                for (&values, 0..) |*v, i| v.* = m.nearest(i);
                e.begin(&g.snapshot, values);
                e.setKeyLimit(@intCast(m.nearest(grain.controls.specs.len + 1)));
                e.transport(ctx.playing, @floatCast(ctx.tempo), if (ctx.playing) ctx.position / 960 else null);
            }
            for (from..to) |i| {
                // A note-on chooses its first grain immediately. Read a
                // simultaneous Position change before it picks the slice.
                e.jack_position = in.cvAt(1, 0, i);
                notesAt(e, in, i, ctx.tuning);
                m.out[0].audio.data[0][i] = e.tick();
            }
        },
        .channel => |g| {
            g.process(m, in, ctx, from, to);
            g.seen.put(m.out[0].audio.data[0][from..to]);
        },
        .out => |*g| {
            const measure = g.analysis.begin(m.rate);
            const goal = m.percent(0) * fx.dsp.linear(m.heard(Strip.output_trim) * 0.1);
            for (from..to) |i| {
                const x = finite(in.sum(0, i) * both(g.gain.next(goal, m.rate)));
                if (measure) g.analysis.next(x);
                g.analysis.tap.put(&.{x});
                // Loudspeakers have an end. A file may be made quieter afterwards.
                m.out[0].audio.data[0][i] = if (m.offline) x else @max(both(-1), @min(both(1), x));
            }
        },
        .mega_parsec => |x| x.process(m, in, ctx, from, to),
        .cl1_morph => |x| x.process(m, in, ctx, from, to),
        .poly_keys => |x| x.process(m, in, ctx, from, to),
        .ion_p8 => |x| x.process(m, in, ctx, from, to),
        .wave16 => |x| x.process(m, in, ctx, from, to),
        .nimbus => |x| x.process(m, in, ctx, from, to),
        .sample_keys => |x| x.process(m, in, ctx, from, to),
        .sh101 => |x| x.process(m, in, ctx, from, to),
        .pocket => |x| x.process(m, in, from, to),
        .reef => |x| x.process(m, in, ctx, from, to),
        inline .workshop, .fly, .romulus1, .minerva1, .primo1, .apollo1, .vulcan, .fusion, .fons4, .cardea6, .pacific, .pluto1_vco, .pluto1_vcf => |x| x.process(m, in, ctx, from, to),
        .vintage => |x| x.process(m, in, ctx, from, to),
        .west => |x| x.process(m, in, ctx, from, to),
        .quarry => |x| x.process(m, in, ctx, from, to),
        .bench => |x| x.process(m, in, ctx, from, to),
        .motion => |x| x.process(m, in, ctx, from, to),
        .works => |x| x.process(m, in, ctx, from, to),
        .wilds => |x| x.process(m, in, ctx, from, to),
        .cabinet => |*x| x.process(m, in, ctx, from, to),
        .marsh => |x| x.process(m, in, ctx, from, to),
        .tuner => |x| x.process(m, in, from, to),
        .macros => |*x| x.process(m, in, ctx.frames, from, to),
        .zones => |x| x.process(m, in, ctx.frames),
        .pigeon => |x| x.process(m, in, ctx, from, to),
        .courier => |x| x.forward(m, in.notes[0..in.note_count], in.rewired),
        .cv_out => |*x| x.process(m, in, ctx, from, to),
        .cv_in => |*x| x.process(m, ctx, from, to),
        .blend => |*x| x.process(m, in, from, to),
        .starling => |x| x.process(m, in, ctx, from, to),
        .slice_x4 => |x| x.process(m, in, ctx, from, to),
        .dice => |x| x.process(m, in, ctx, from, to),
        .drums => |k| k.process(m, in, from, to),
        .drum => |d| d.process(m, in, from, to),
        .plugin => |p| p.process(m, in, ctx, from, to),
        .protein => |p| p.process(m, in, ctx, from, to),
        .fx => |x| m.effects(x, in, ctx, from, to),
        // Notes never run in a loop, so this is a whole block.
        .midi => |x| {
            const values = x.values[0..m.params.len];
            for (values, 0..) |*v, i| v.* = m.nearest(i);
            var to_jacks: midi.Out = undefined;
            for (&to_jacks, m.out[0..to_jacks.len]) |*a, *o| a.* = &o.notes;
            const clock = midi.Clock{ .rate = ctx.rate, .playing = ctx.playing, .jump = ctx.jump, .position = ctx.position, .step = ctx.increment, .frames = ctx.frames, .place = ctx.place(), .chords = ctx.harmony };
            midi.run(x.device, values, in.notes[0..in.note_count], &clock, in.rewired, m.off.load(.monotonic), &to_jacks);
        },
        .lfo => |*phases| m.wave(phases, in, ctx, from, to),
        .color => |*c| {
            const s = m.smooth;
            if (from == 0 and m.follow(ctx.frames)) c.setup = .init(m.pick(synth.Color.Model, 0), s[1] / 10, s[3] / 100, s[4] / 100, s[5] / 100, m.rate);
            for (from..to) |i| {
                // Decibels are slow to work out, and rarely move.
                if (in.count[1] > 0 and i % 8 == 0) c.setup.push(s[1] / 10 + finite(in.sum(1, i))[0] * s[2] * 0.3);
                if (in.count[1] == 0 and i == 0) c.setup.push(s[1] / 10);
                const x = in.sum(0, i);
                m.out[0].audio.data[0][i] = .{ c.channels[0].tick(&c.setup, x[0]), c.channels[1].tick(&c.setup, x[1]) };
            }
        },
        .transient => |*t| {
            if (from == 0) _ = m.follow(ctx.frames);
            for (from..to) |i| {
                const amount = std.math.clamp(m.smooth[0] * 0.01 + finite(in.sum(1, i))[0] * m.smooth[1] * 0.01, -1, 1);
                const dry = finite(in.sum(0, i));
                if (m.nearest(2) == 0) {
                    m.out[0].audio.data[0][i] = t.stage.tick(&t.setup, dry, amount);
                    m.out[1].cv.data[0][i] = @max(0, t.stage.contrast);
                } else {
                    t.low += (dry - t.low) * both(1 - @exp(-std.math.tau * m.smooth[3] / m.rate));
                    t.body += (dry - t.body) * both(1 - @exp(-std.math.tau * m.smooth[4] / m.rate));
                    var y = both(0);
                    var hit: f32 = 0;
                    for ([_]Pair{ t.low, t.body - t.low, dry - t.body }, &t.bands, 0..) |band, *gate_stage, k| {
                        y += gate_stage.tick(&t.setup, band, std.math.clamp(2 * amount * m.smooth[5 + k] * 0.01, -1, 1));
                        hit = @max(hit, gate_stage.contrast);
                    }
                    m.out[0].audio.data[0][i] = finite(y);
                    m.out[1].cv.data[0][i] = hit;
                }
            }
        },
    }
    switch (m.state) {
        .fx, .color, .transient, .plugin, .protein, .works => {
            if (m.state == .works and m.kind != .compand_c8) return;
            if ((m.state == .plugin or m.state == .protein) and !m.effect()) return;
            const goal: f32 = if (m.off.load(.monotonic)) 0 else 1;
            // A glide starts at its first goal, which has to be this one.
            if (goal == 1 and m.through.value < 0) m.through.value = 1;
            if (goal == 1 and m.through.value == 1) return;
            for (m.out[0].audio.data[0][from..to], from..) |*y, i| {
                const share = m.through.next(goal, m.rate);
                y.* = finite(in.sum(0, i)) * both(1 - share) + y.* * both(share);
            }
        },
        else => {},
    }
}
/// The channels behind each jack of the audio input.
pub const ways = [_][2]u8{ .{ 0, 1 }, .{ 0, 0 }, .{ 1, 1 }, .{ 2, 3 }, .{ 2, 2 }, .{ 3, 3 } };
/// The same for all channels of the device: which of them a way takes, by its place among
/// those of all fours, and the other way around for one channel or two neighbors.
pub fn wayOf(n: u16) [2]u8 {
    const first: u8 = @intCast(n / ways.len * bank);
    const w = ways[n % ways.len];
    return .{ first + w[0], first + w[1] };
}
pub fn wayFor(a: u8, b: u8) u16 {
    const k = for (ways, 0..) |w, k| {
        if (w[0] == a % bank and w[1] == b % bank) break k;
    } else 0;
    return @intCast(@as(usize, a) / bank * ways.len + k);
}
pub fn wayName(n: u16) []const u8 {
    return way_names[n / ways.len][n % ways.len];
}
/// A pair that lacks its second channel has the first one on both sides.
pub fn channelsOf(x: *const sig.Input, way: [2]u8, i: usize) Pair {
    if (way[0] >= x.count) return both(0);
    return .{ x.data[way[0]][i], x.data[if (way[1] < x.count) way[1] else way[0]][i] };
}
fn effects(m: *Module, x: *Fx, in: *const Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const values = x.values[0..m.params.len];
    if (from == 0) {
        _ = m.follow(ctx.frames);
        for (values, m.smooth, describe(m.kind).params) |*v, s, *p| v.* = if (p.log) @exp2(s) else s;
        x.clock = .{
            .rate = m.rate,
            .tempo = @floatCast(ctx.tempo),
            .playing = ctx.playing,
            .position = ctx.position / 960,
            .step = ctx.increment / 960,
            .sided = if (x.side) |j| in.count[j] > 0 else false,
            .driven = if (x.cv) |j| in.count[j] > 0 else false,
            .frames = ctx.frames,
            .song = if (ctx.harmony) |h| .{ .key = h.home.mask(), .chord = if (h.chordAt(ctx.place())) |chord| chord.mask() else 0 } else null,
            .recital = ctx.recital,
            .spoken = ctx.spoken,
            .tuning = &ctx.tuning.off,
        };
        fx.begin(x.fx, values, &x.clock);
    }
    var sound: [sig.block]Pair = undefined;
    var side: [sig.block]Pair = undefined;
    var bend: [sig.block]f32 = undefined;
    const n = to - from;
    for (0..n) |i| {
        sound[i] = finite(in.sum(0, from + i));
        if (x.clock.sided) side[i] = finite(in.sum(x.side.?, from + i));
        if (x.clock.driven) bend[i] = finite(in.sum(x.cv.?, from + i))[0];
    }
    var parts: [Inputs.max_parts]fx.Console.Part = undefined;
    const many = if (m.kind == .console) in.part_count else 0;
    for (parts[0..many], in.part_ids[0..many], in.parts[0..many]) |*p, id, *y| p.* = .{ .id = id, .sound = y[from..to] };
    fx.run(x.fx, values, &.{ .audio = sound[0..n], .parts = parts[0..many], .side = if (x.clock.sided) side[0..n] else null, .cv = if (x.clock.driven) bend[0..n] else null, .clock = &x.clock }, m.out[0].audio.data[0][from..to], if (x.env) m.out[1].cv.data[0][from..to] else null);
}
/// A phase for each voice, that a gate sets back to its start. In time with
/// the song, all of them follow the song itself instead.
fn wave(m: *Module, phases: *[sig.voices]f32, in: *const Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) _ = m.follow(ctx.frames);
    const s = m.smooth;
    const shape: usize = @intCast(m.nearest(0));
    const sync: usize = @intCast(m.nearest(1));
    const hz = if (sync == 0) @exp2(s[2]) * 0.01 else @as(f32, @floatCast(ctx.tempo)) / 60 / synth.lfo.divisions[sync - 1];
    const locked = sync > 0 and ctx.playing;
    const cycle = if (sync > 0) 960 * @as(f64, synth.lfo.divisions[sync - 1]) else 1;
    const amount = s[4] * 0.01;
    for (0..in.voices) |v| for (from..to) |i| {
        const edge = m.gate(in, 0, v, i);
        const p = &phases[v];
        if (locked) p.* = @floatCast(@mod((ctx.position + ctx.increment * @as(f64, @floatFromInt(i))) / cycle, 1)) else if (edge == .rise) p.* = 0;
        const x = synth.lfo.value(shape, @min(0.9999999, @mod(p.* + s[5] * 0.01, 1)));
        m.out[0].cv.data[v][i] = amount * if (m.nearest(6) == 0) x else (x + 1) * 0.5;
        if (locked) continue;
        // One unit is an octave, as for pitch, and the knob goes up to four.
        const bend = if (in.count[1] == 0 or sync > 0) 1 else @exp2(std.math.clamp(in.cvAt(1, v, i) * s[3] * 0.04, -8, 8));
        p.* = @mod(p.* + @min(0.5, hz * bend / m.rate), 1);
    };
}
fn unit(x: f32) f32 {
    return std.math.clamp(x, 0, 1);
}
/// One bad sample would otherwise circle in a feedback loop for good.
pub fn finite(x: Pair) Pair {
    return if (std.math.isFinite(x[0]) and std.math.isFinite(x[1])) x else both(0);
}
const Edge = enum { none, rise, fall };
pub fn gate(m: *Module, in: *const Inputs, jack: usize, voice: usize, i: usize) Edge {
    const now = in.cvAt(jack, voice, i) >= 0.5;
    if (now == m.gates[voice]) return .none;
    m.gates[voice] = now;
    return if (now) .rise else .fall;
}

/// A voice that nobody hears can stand still, unless a gate arrives. That may
/// start something which is only heard later.
pub fn skips(m: *const Module, in: *const Inputs, voice: usize, from: usize, to: usize) bool {
    if (in.asleep >> @intCast(voice) & 1 == 0 or m.gates[voice]) return false;
    for (from..to) |i| if (in.cvAt(1, voice, i) >= 0.5) return false;
    return true;
}
/// The voices that an amplifier lets through in this block, given its CV.
pub fn opens(m: *const Module, sources: []const *const Signal) u8 {
    const closes = switch (m.state) {
        .amp => |*g| g[1].value == 1 and m.nearest(1) == 100,
        .vintage => |x| x.closes(m),
        .cabinet => m.kind == .headwaters,
        .fusion => m.kind == .consus7_vca,
        .apollo1 => m.kind == .ap_return,
        .romulus1 => m.kind == .rm_gain,
        .primo1 => m.kind == .pr_amp,
        .vulcan => m.kind == .vu_gate,
        else => unreachable,
    };
    if (sources.len == 0 or !closes) return 0xff;
    var mask: u8 = 0;
    for (sources) |s| switch (s.*) {
        .cv => |*c| for (0..c.voices) |v| {
            const loud = for (c.data[v]) |x| {
                if (x > 0) break true;
            } else false;
            if (loud) mask |= if (c.voices == 1) 0xff else @as(u8, 1) << @intCast(v);
        },
        else => return 0xff,
    };
    return mask;
}
fn oscillate(m: *Module, in: *const Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const turned = from == 0 and m.follow(ctx.frames);
    if (turned) m.adjust();
    const s = m.smooth;
    const tune = s[0] + s[1] / 12 + s[2] / 1200;
    const bend = s[3] * 0.02;
    const amount = s[4] * 0.01;
    // These are lopsided, and would thump with every envelope.
    const creep: f32 = switch (m.kind) {
        .space, .terrain, .chip, .string, .katydid => std.math.tau * 5 / m.rate,
        else => 0,
    };
    // Without FM most frames repeat the last pitch, and powers are slow.
    var known: f32 = std.math.nan(f32);
    var hz: f32 = 0;
    const out = &m.out[0].audio.data;
    switch (m.state) {
        .wavetable => |b| b.setup.p.mine = b.mine.load(.acquire),
        else => {},
    }
    const clip: ?*const synth.Clip = switch (m.state) {
        .granular => |b| if (b.use) b.mine.load(.acquire) else null,
        else => null,
    };
    for (0..in.voices) |v| if (m.skips(in, v, from, to)) @memset(out[v][from..to], both(0)) else for (from..to) |i| {
        const octaves = std.math.clamp(tune + in.cvAt(0, v, i) + in.cvAt(2, v, i) * bend, -12, 7);
        if (octaves != known) {
            known = octaves;
            hz = 261.625565 * @exp2(octaves);
        }
        const edge = m.gate(in, 1, v, i);
        const mod = in.cvAt(3, v, i) * amount;
        out[v][i] = switch (m.state) {
            .analog => |b| b.voices[v].tick(&b.setup, hz, mod * 5, m.rate),
            .fm => |b| blk: {
                if (edge == .rise) {
                    b.voices[v].restart();
                    b.index[v] = 1;
                }
                // Without a gate the modulators stay open.
                if (in.count[1] == 0) b.index[v] = 1 else {
                    const floor = m.part(6);
                    b.index[v] = floor + (b.index[v] - floor) * m.fall;
                }
                break :blk both(b.voices[v].tick(&b.setup, hz, b.index[v] * @max(0, 1 + mod * 2), m.rate));
            },
            .space => |b| both(b.voices[v].tick(&b.setup, hz, unit(b.setup.p.morph + mod), m.rate)),
            .wavetable => |b| blk: {
                if (edge == .rise) b.voices[v].restart(&b.setup);
                break :blk b.voices[v].tick(&b.setup, hz, mod * 4, m.rate);
            },
            .terrain => |b| both(b.voices[v].tick(&b.setup, hz, unit(b.setup.morph + mod), m.rate)),
            .granular => |b| blk: {
                const g = &b.voices[v];
                // Resonators and the playhead follow once per block.
                if (i == 0 or edge == .rise) {
                    var p = b.setup;
                    p.mine = clip;
                    p.position = unit(p.position + mod);
                    g.tune(&p, hz, m.rate);
                    if (edge == .rise) g.restart(&p, @intFromFloat(@round(60 + 12 * octaves)), 1, hz, m.rate);
                }
                if (edge == .fall) g.release();
                var p = b.setup;
                p.mine = clip;
                p.position = g.known;
                break :blk g.tick(&p, hz, m.rate);
            },
            .katydid => |b| blk: {
                if (edge == .rise) b.voices[v].restart();
                break :blk b.voices[v].tick(&b.setup, hz, mod * 3, m.rate);
            },
            .aspen_grove => |b| blk: {
                if (edge == .rise) b.voices[v].restart();
                break :blk b.voices[v].tick(&b.setup, hz, mod, m.rate);
            },
            .opal => |b| blk: {
                if (edge == .rise) b.voices[v].strike(&b.setup, 1, hz, m.rate);
                break :blk b.voices[v].tick(&b.setup, hz, mod, m.rate);
            },
            .ruby => |b| blk: {
                if (edge == .rise) b.voices[v].start(&b.setup);
                break :blk b.voices[v].tick(&b.setup, hz, mod, m.rate);
            },
            .tumbleweed => |b| blk: {
                if (edge == .rise) b.voices[v].start(&b.setup);
                break :blk b.voices[v].tick(&b.setup, hz, mod, m.rate);
            },
            .ammonite => |b| blk: {
                if (edge == .rise) b.voices[v].start();
                break :blk both(b.voices[v].tick(&b.setup, hz, mod, m.rate));
            },
            .lark => |b| blk: {
                if (edge == .rise) b.voices[v].start(&b.setup, v);
                break :blk b.voices[v].tick(&b.setup, hz, mod, m.rate);
            },
            .lyrebird => |b| blk: {
                if (edge == .rise) b.voices[v].restart();
                break :blk b.voices[v].tick(&b.setup, hz, mod, m.rate);
            },
            .taproot => |b| blk: {
                if (edge == .rise) b.voices[v].restart();
                break :blk b.voices[v].tick(&b.setup, hz, mod * 3, m.rate);
            },
            .driftwood => |b| blk: {
                const touch = if (in.count[4] == 0) 0 else m.part(12);
                var p = b.setup;
                if (p.with == .mallet) p.hard = unit(p.hard + mod);
                if (edge == .rise) b.voices[v].strike(&p, hz, 1 - touch + touch * unit(in.cvAt(4, v, i)), m.rate);
                if (edge == .fall) b.voices[v].release();
                // Without a gate there is nobody to strike it.
                break :blk b.voices[v].tick(&b.setup, hz, mod, m.rate);
            },
            .gossamer => |b| blk: {
                const touch = if (in.count[4] == 0) 0 else m.part(15);
                if (edge == .rise) {
                    var p = b.setup;
                    if (p.with != .bow) p.hard = unit(p.hard + mod);
                    b.voices[v].strike(&p, hz, 1 - touch + touch * unit(in.cvAt(4, v, i)), m.rate);
                }
                if (edge == .fall) b.voices[v].release();
                break :blk b.voices[v].tick(&b.setup, hz, mod, m.rate) * both(m.setting(17) / 100);
            },
            .bulrush => |b| blk: {
                const touch = if (in.count[4] == 0) 0 else m.part(11);
                if (edge == .rise) b.voices[v].start(1 - touch + touch * unit(in.cvAt(4, v, i)));
                if (edge == .fall) b.voices[v].release();
                break :blk b.voices[v].tick(&b.setup, hz, mod, m.rate) * both(m.setting(12) / 100);
            },
            .chameleon => |b| blk: {
                const touch = if (in.count[4] == 0) 0 else m.part(6);
                if (edge == .rise) {
                    var p = b.setup;
                    p.timbre = unit(p.timbre + mod);
                    b.voices[v].strike(&p, hz, 1 - touch + touch * unit(in.cvAt(4, v, i)), m.rate);
                }
                if (edge == .fall) b.voices[v].release();
                break :blk b.voices[v].tick(&b.setup, hz, mod, m.rate) * both(m.setting(7) / 100);
            },
            .string => |b| blk: {
                if (edge == .rise) b.voices[v].pluck(&b.setup, hz, 1, m.rate);
                var p = b.setup;
                p.brightness = unit(p.brightness + mod);
                break :blk both(b.voices[v].tick(&p, hz, m.rate));
            },
            .chip => |b| blk: {
                if (edge == .rise) b.voices[v].restart();
                break :blk both(b.voices[v].tick(&b.setup, hz, b.setup.color + mod, m.rate));
            },
            .arcade => |b| blk: {
                const a = &b.voices[v];
                // Without a gate a note sounds all the time.
                if (edge == .rise or in.count[1] == 0 and !a.open) a.on();
                if (edge == .fall) a.off();
                break :blk both(a.tick(&b.setup, hz, 60 + 12 * octaves, b.setup.p.index * @max(0, 1 + mod * 2), m.rate));
            },
            else => unreachable,
        };
        if (creep == 0) continue;
        m.rest[v] += (out[v][i][0] - m.rest[v]) * creep;
        out[v][i] -= both(m.rest[v]);
    };
}
/// Settings that all voices share, after a knob has moved.
fn adjust(m: *Module) void {
    switch (m.state) {
        .analog => |b| b.setup = .init(.{ .model = m.pick(synth.Analog.Model, own), .shape = m.part(1), .width = m.part(2), .detune = m.part(3), .copies = @intCast(m.nearest(own + 4)), .spread = m.part(5), .ring = m.part(6), .fold = m.part(7) }),
        .fm => |b| {
            var p = synth.Fm.Params{ .algorithm = @intCast(m.nearest(own) - 1), .wave = m.pick(synth.Fm.Wave, own + 1), .morph = m.part(2), .index = m.part(3), .skirt = m.part(7), .peak = m.part(8) };
            for (&p.ratio, &p.level, 0..) |*r, *l, i| {
                // A ratio snaps. Gliding through the ones between is a siren.
                r.* = @as(f32, @floatFromInt(m.nearest(fm_first_ratio + i))) * 0.5;
                l.* = m.smooth[fm_first_level + i] * 0.01;
            }
            b.setup.set(p);
            for (&b.setup.p.feedback, 0..) |*f, i| f.* = if (b.setup.tops >> @intCast(i) & 1 != 0) m.part(4) else 0;
            m.fall = @exp(-3 / (@exp2(m.setting(5)) * 0.001 * m.rate));
        },
        .space => |b| b.setup = .init(.{ .field = m.pick(synth.Space.Field, own), .path = m.pick(synth.Space.Path, own + 1), .radius = m.part(2), .depth = m.part(3), .warp = m.part(4), .rotation = m.part(5), .chaos = m.part(6), .morph = m.part(7), .density = m.part(8), .z_ratio = m.part(9), .fold = m.part(10), .drive = m.part(11) }),
        .wavetable => |b| b.setup = .init(.{ .table = @intCast(m.nearest(own)), .warp = m.pick(synth.Wavetable.Warp, own + 1), .position = m.part(2), .amount = m.part(3), .copies = @intCast(m.nearest(own + 4)), .detune = m.part(5), .spread = m.part(6), .scatter = m.part(7), .phase = m.part(8), .random = m.part(9), .breakpoint = m.part(10) }),
        .terrain => |b| b.setup = .{ .path = m.pick(synth.Terrain.Path, own), .quality = m.pick(synth.Terrain.Quality, own + 1), .x = m.part(2), .y = m.part(3), .radius_x = m.part(4), .radius_y = m.part(5), .zoom = m.part(6), .rotation = m.part(7), .size = m.part(8), .ratio_x = m.setting(9) / 4, .ratio_y = m.setting(10) / 4, .spiral = m.part(11), .drive = m.part(12), .offset = m.part(13), .smooth = m.part(14), .morph = m.part(15) },
        .granular => |b| {
            b.use = m.nearest(own + 18) == 1;
            b.setup = .{ .trigger = m.pick(synth.Granular.Trigger, own), .window = m.pick(synth.Granular.Window, own + 1), .body = m.pick(synth.Granular.Body, own + 2), .position = m.part(3), .size_ms = @exp2(m.setting(4)), .density = @exp2(m.setting(5)), .cloud = m.setting(6), .spray = m.part(7), .jitter = m.part(8), .width = m.part(9), .reverse = m.part(10), .scan = m.part(11), .freeze = m.part(12), .body_mix = m.part(13), .body_size = m.part(14), .body_decay = m.part(15), .body_damping = m.part(16), .body_bright = m.part(17) };
        },
        .chip => |b| b.setup = .{ .model = m.pick(synth.Chip.Model, own), .wave = m.pick(synth.Chip.Wave, own + 1), .duty = @intCast(m.nearest(own + 2)), .chords = @intCast(m.nearest(own + 3)), .volumes = @intCast(m.nearest(own + 4)), .duties = @intCast(m.nearest(own + 5)), .bends = @intCast(m.nearest(own + 6)), .speed = m.setting(7), .clock = @exp2(m.setting(8)), .color = m.part(9), .fold = m.part(10), .heat = m.part(11), .age = m.part(12), .morph = m.part(13), .sculpt = m.part(14), .bits = @intCast(m.nearest(own + 15)) },
        .katydid => |b| b.setup = .{ .wave = m.pick(synth.Pulsar.Wave, own), .window = m.pick(synth.Pulsar.Window, own + 1), .formant = @exp2(m.setting(2)), .track = m.part(3), .cycles = m.setting(4), .glide = m.setting(5), .second = @exp2(m.setting(6)), .level = m.part(7), .scatter = m.part(8), .skip = m.part(9), .on = @intCast(m.nearest(own + 10)), .off = @intCast(m.nearest(own + 11)), .spread = m.part(12) },
        .aspen_grove => |b| b.setup = .{ .from = m.pick(synth.Additive.Spectrum, own), .into = m.pick(synth.Additive.Spectrum, own + 1), .morph = m.part(2), .count = @intCast(m.nearest(own + 3)), .tilt = m.part(4), .even = m.part(5), .stretch = m.part(6), .shift = m.setting(7), .comb = m.part(8), .teeth = m.setting(9), .formant = @exp2(m.setting(10)), .peak = m.part(11), .bloom = m.part(12), .shimmer = m.part(13), .spread = m.part(14) },
        .opal => |b| b.setup = .{ .body = m.pick(synth.Scan.Body, own), .path = m.pick(synth.Scan.Path, own + 1), .begin = m.pick(synth.Scan.Begin, own + 2), .place = m.part(3), .wide = m.part(4), .pace = @exp2(m.setting(5)) * 0.01, .hold = m.part(6), .ring = @exp2(m.setting(7)) / 1000, .dull = m.part(8), .wind = m.part(9), .adds = m.nearest(own + 10) == 1, .spread = m.part(11) },
        .ruby => |b| b.setup = .{ .points = @intCast(m.nearest(own)), .line = m.pick(synth.Walk.Line, own + 1), .chance = m.pick(synth.Walk.Chance, own + 2), .wild = m.part(3), .height = m.part(4), .width = m.part(5), .room = m.part(6), .loose = m.part(7), .every = @intCast(m.nearest(own + 8)), .twice = m.nearest(own + 9) == 1, .seed = @intCast(m.nearest(own + 10)), .goes_on = m.nearest(own + 11) == 1, .spread = m.part(12) },
        .tumbleweed => |b| b.setup = .{ .body = m.pick(synth.Chaos.Body, own), .chaos = m.part(1), .lock = m.part(2), .edge = m.part(3), .spread = m.part(4) },
        .ammonite => |b| b.setup = .{ .model = m.pick(synth.Early.Model, own), .shape = m.part(1) },
        .lark => |b| {
            var p = synth.Choir.Params{ .vowel = m.part(0), .voice = m.part(1), .size = m.part(2), .sharp = m.part(3), .breath = m.part(4), .halo = m.part(5), .pressed = m.part(6), .vibrato = m.part(7), .path = m.pick(synth.Choir.Path, own + 8), .hold = m.setting(13) * 0.001, .glide = m.setting(14) * 0.001, .spread = m.part(15) };
            for (&p.stages, 0..) |*stage, i| stage.* = m.pick(synth.Choir.Vowel, own + 9 + i);
            b.setup = p;
        },
        .lyrebird => |b| b.setup = .{ .mode = m.pick(synth.Complex.Mode, own), .ratio = m.setting(1), .rate = @exp2(m.setting(2)) * 0.01, .wave = m.pick(synth.Complex.Wave, own + 3), .fm = m.part(4), .am = m.part(5), .stir = m.part(6), .shape = m.part(7), .model = m.pick(synth.fold.Model, own + 8), .fold = m.part(9), .symmetry = m.part(10), .sync = m.pick(synth.Complex.Sync, own + 11), .blend = m.part(12) },
        .taproot => |b| {
            var p = synth.Sub.Params{ .wave = m.pick(synth.Sub.Wave, own), .formant = @exp2(m.setting(10)), .peak = m.part(11), .spread = m.part(12) };
            for (&p.divide, 0..) |*d, i| d.* = @intCast(m.nearest(own + 1 + i));
            for (&p.level, 0..) |*l, i| l.* = m.part(5 + i);
            b.setup = p;
        },
        .driftwood => |b| b.setup = .{ .body = m.pick(synth.Modal.Body, own), .with = m.pick(synth.Modal.With, own + 1), .hard = m.part(2), .weight = m.part(3), .place = m.part(4), .ring = @exp2(m.setting(5)) / 1000, .damp = m.part(6), .split = m.part(7), .release = @exp2(m.setting(8)) / 1000, .pickup = m.pick(synth.Modal.Pickup, own + 9), .near = m.part(10), .aside = m.part(11), .spread = m.part(13) },
        .gossamer => |b| b.setup = .{ .with = m.pick(synth.Strand.With, own), .hard = m.part(1), .weight = m.part(2), .place = m.part(3), .strings = @intCast(m.nearest(own + 4)), .split = m.part(5), .bridge = m.part(6), .ring = @exp2(m.setting(7)) / 1000, .damp = m.part(8), .stiff = m.part(9), .release = @exp2(m.setting(10)) / 1000, .pickup = m.pick(synth.Strand.Pickup, own + 11), .at = m.part(12), .body = m.pick(synth.Strand.Body, own + 13), .wood = m.part(14), .spread = m.part(16) },
        .bulrush => |b| b.setup = .{ .blown = m.pick(synth.Pipe.Blown, own), .bore = m.pick(synth.Pipe.Bore, own + 1), .breath = m.part(2), .mouth = m.part(3), .air = m.part(4), .bell = m.part(5), .blare = m.part(6), .attack = @exp2(m.setting(7)) / 1000, .release = @exp2(m.setting(8)) / 1000, .sway = m.part(9), .sway_hz = @exp2(m.setting(10)) },
        .chameleon => |b| b.setup = .{ .engine = m.pick(synth.Macro.Engine, own), .harmonics = m.part(1), .timbre = m.part(2), .morph = m.part(3), .decay = @exp2(m.setting(4)) / 1000, .spread = m.part(5) },
        .arcade => |b| {
            var p = synth.Arcade.Params{ .model = @intCast(m.nearest(own)), .algorithm = @intCast(m.nearest(own + 1)), .index = m.setting(2) / 10, .feedback = m.part(3), .color = m.part(4), .spread = m.part(5) };
            const attack = pace(m.setting(6));
            const fade = pace(m.setting(7));
            for (&p.ops, 0..) |*o, i| {
                const at = arcade_first + 4 * i;
                const sustain = m.part(at + 3);
                // A ratio snaps, as it does in the FM osc.
                o.* = .{ .ratio = @max(0.5, @as(f32, @floatFromInt(m.nearest(own + at)))), .level = m.part(at + 1), .rates = .{ attack, pace(m.setting(at + 2)), 99, fade }, .levels = .{ 1, sustain, sustain, 0 } };
            }
            b.setup = .init(p, m.rate);
        },
        .string => |b| b.setup = .{ .decay = 0.99 + 0.0099 * m.part(0), .brightness = m.part(1), .stiffness = m.part(2) * 0.95, .morph = m.part(3), .position = m.part(4), .in_tune = true },
        else => unreachable,
    }
}
/// The rate of a chip's envelope that takes this long, given in octaves above
/// a millisecond.
fn pace(octaves: f32) f32 {
    return std.math.clamp(99 * (10 - @exp2(octaves) / 1000) / (10 - 0.004), 0, 99);
}
fn z1Filter(m: *Module, in: *const Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const f = m.state.z1_filter;
    const s = m.smooth;
    if (from == 0) {
        const before = s[2];
        if (m.follow(ctx.frames)) f.setup = .init(.{ .model = m.pick(synth.Z1Filter.Model, 0), .mode = m.pick(synth.Z1Filter.Mode, 1), .resonance = s[3] / 100, .drive = s[6] / 100, .mix = s[7] / 100 }, m.rate);
        m.start = if (std.math.isNan(before)) s[2] else before;
        m.slope = (s[2] - m.start) / @as(f32, @floatFromInt(ctx.frames));
    }
    var known: f32 = std.math.nan(f32);
    var hz: f32 = 0;
    for (0..in.voices) |v| if (in.asleep >> @intCast(v) & 1 != 0) @memset(m.out[0].audio.data[v][from..to], both(0)) else for (from..to) |i| {
        const octaves = m.start + m.slope * @as(f32, @floatFromInt(i + 1)) + in.cvAt(1, v, i) * s[4] * 0.04 + in.cvAt(2, v, i) * s[5] * 0.01;
        if (octaves != known) {
            known = octaves;
            hz = @exp2(std.math.clamp(octaves, 4, 15));
        }
        const x = finite(in.get(0, v, i));
        const c = &f.channels[v];
        if (!f.stereo[v] and x[0] != x[1]) {
            f.stereo[v] = true;
            c[1] = c[0];
        }
        const left = c[0].tick(&f.setup, x[0], hz);
        m.out[0].audio.data[v][i] = .{ left, if (f.stereo[v]) c[1].tick(&f.setup, x[1], hz) else left };
    };
}
fn filter(m: *Module, in: *const Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const f = m.state.filter;
    const s = m.smooth;
    if (from == 0) {
        const before = s[2];
        if (m.follow(ctx.frames)) f.params = .{ .mode = m.pick(synth.Filter.Mode, 0), .over = @as(u32, 1) << @intCast(m.nearest(1)), .resonance = s[3] / 100, .drive = s[6] / 100, .morph = s[7] / 100, .saturation = s[8] / 100, .bass = s[9] / 100, .mix = s[10] / 100 };
        // The cutoff also moves within the block, where steps are easy to hear.
        m.start = if (std.math.isNan(before)) s[2] else before;
        m.slope = (s[2] - m.start) / @as(f32, @floatFromInt(ctx.frames));
    }
    var known: f32 = std.math.nan(f32);
    var hz: f32 = 0;
    var p = f.params;
    // Without saturation nothing would hold a ladder that whistles.
    const most: f32 = if (p.saturation <= 0.0001) 0.97 else 1.0 / 0.9;
    for (0..in.voices) |v| if (in.asleep >> @intCast(v) & 1 != 0) @memset(m.out[0].audio.data[v][from..to], both(0)) else for (from..to) |i| {
        const octaves = m.start + m.slope * @as(f32, @floatFromInt(i + 1)) + in.cvAt(1, v, i) * s[4] * 0.04 + in.cvAt(2, v, i) * s[5] * 0.01;
        if (octaves != known) {
            known = octaves;
            hz = @exp2(std.math.clamp(octaves, 4, 15));
            // Ladders whistle in the last tenth of the knob, wherever the cutoff is.
            if (synth.Filter.whistles(&p, hz, m.rate)) |reso| {
                p.resonance = f.params.resonance * reso * most;
                p.bass = f.params.bass / (reso * most);
            }
        }
        const x = finite(in.get(0, v, i));
        const side = finite(in.get(3, v, i));
        const c = &f.channels[v];
        if (!f.stereo[v] and (x[0] != x[1] or side[0] != side[1])) {
            f.stereo[v] = true;
            c[1] = c[0];
        }
        const left = c[0].tick(&p, x[0], hz, side[0], m.rate);
        m.out[0].audio.data[v][i] = .{ left, if (f.stereo[v]) c[1].tick(&p, x[1], hz, side[1], m.rate) else left };
    };
}

/// Audio thread, after the whole block.
pub fn finish(m: *Module, frames: usize) void {
    if (m.out.len == 0) return;
    var peak: f32 = 0;
    const count = if (m.state == .drums) Drum.outputs.len else m.out.len;
    if (m.state == .drums) {
        var live = m.state.drums.taps;
        while (live != 0) : (live &= live - 1) {
            const port = Drum.tap(@ctz(live));
            m.tail[port][0] = m.out[port].audio.data[0][frames - 1];
        }
    }
    for (m.tail[0..count], m.out[0..count]) |*t, *o| for (0..o.count()) |v| {
        t[v] = o.at(v, frames - 1);
    };
    switch (m.out[0]) {
        .notes => |*n| for (n.slice()) |x| if (x.on) {
            peak = @max(peak, @as(f32, @floatFromInt(x.velocity)) / 127);
        },
        else => for (0..m.out[0].count()) |v| for (0..frames) |i| {
            peak = @max(peak, @reduce(.Max, @abs(m.out[0].at(v, i))));
        },
    }
    const old: f32 = @bitCast(m.level.load(.monotonic));
    const fade = @exp(-@as(f32, @floatFromInt(frames)) / (0.15 * m.rate));
    m.level.store(@bitCast(@max(peak, old * fade)), .monotonic);
}
/// Releases come before attacks when several cables deliver on one frame.
fn notesAt(e: *grain.Engine, in: *const Inputs, frame: usize, tuning: *const sig.Table) void {
    for (in.notes[0..in.note_count]) |list| for (list.moves()) |*t| if (t.frame == frame and t.lane != Track.drum_lane) switch (t.number) {
        midi.bend => if (t.member.id == 0) {
            e.bend = t.value * 2;
        } else e.lean(t.lane, t.member.nativeId(), t.value * @as(f32, @floatFromInt(t.member.range))),
        midi.pressure => e.press(t.lane, if (t.pitch) |k| k else -1, t.member.nativeId(), t.value),
        else => {},
    };
    for ([_]bool{ false, true }) |on| for (in.notes[0..in.note_count]) |list| for (list.slice()) |n| {
        if (n.frame != frame or n.on != on) continue;
        if (n.drum) {
            if (on) e.note(9, 36 + grainPad(n.pitch), velocity(n), -1);
        } else if (on) {
            if (tuning.plays(n.pitch)) e.note(n.lane, n.pitch, velocity(n), n.member.nativeId());
        } else e.release(n.lane, n.pitch, n.member.nativeId(), false);
    };
}
fn velocity(n: sig.Note) f32 {
    return @as(f32, @floatFromInt(n.velocity)) / 127;
}
/// The sequencer writes General MIDI drums. Grain's pads have their own order.
pub fn grainPad(key: u7) usize {
    return switch (key) {
        35, 36 => 0, // kick
        38, 40 => 1, // snare
        39 => 2, // clap
        37 => 3, // rim
        42, 44 => 4, // closed hat
        46 => 5, // open hat
        69, 70, 82 => 6, // shakers
        49, 51, 52, 53, 55, 57, 59 => 7, // cymbals
        41, 43, 45 => 8, // low toms
        47, 48 => 9, // mid tom
        50 => 10, // high tom
        54, 56 => 11, // tambourine, cowbell
        61, 64, 66 => 12, // low drums
        60, 62, 63, 65 => 13, // high drums
        else => 14, // claves
    };
}
