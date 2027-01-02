//! Rack parameter modulation through the normal graph and live input path.
const std = @import("std");
const Module = @import("module.zig");
const Patch = @import("patch.zig");
const sig = @import("signal.zig");
const Rig = @import("tests.zig").Rig;
const Session = @import("../app/session.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;

fn cable(m: *const Module, output: u8, to: *const Module, i: usize, depth: i16) Patch.Cable {
    return .{ .from = m.id, .output = output, .to = to.id, .input = to.cvInput(i).?, .depth = depth };
}

test "parameter CV combines opposite depths before clamping and follows macro changes without writing a knob" {
    var r = Rig.init(48000);
    defer r.deinit();
    const p = &r.patch;
    const gain = try p.add(.amp);
    const a = try p.add(.lfo);
    const b = try p.add(.lfo);
    const macros = try p.add(.macros);
    const out = try p.add(.out);
    const src = try p.add(.delay);
    src.set(0, 1000);
    for (src.state.delay.line) |*x| x.* = sig.both(1);
    gain.set(0, 35);
    out.set(0, 100);
    for ([_]*Module{ a, b }) |m| m.set(0, 4); // Square, begins high.
    macros.set(0, 750);
    try p.lead(.{ .from = macros.id, .macro = 0, .to = gain.id, .index = 0 });
    const up = cable(a, 0, gain, 0, 75);
    const down = cable(b, 0, gain, 0, -100);
    try p.connectCable(up);
    try p.connect(src, 0, gain, 0);
    try p.connectCable(cable(b, 0, gain, 2, -60));
    try p.connectCable(down);
    try p.connect(gain, 0, out, 0);
    try r.engine.publish(p);
    var buf: [64]sig.Pair = undefined;
    r.engine.render(&buf);
    try equal(35, gain.get(0));
    try near(75, gain.led(0).?, 0.001);
    try near(50, gain.heard(0), 0.001);
    try near(0.5, buf[63][0], 0.001);
    try equal(0, gain.nearest(2));
    macros.set(0, 100);
    r.engine.render(&buf);
    try equal(0, gain.nearest(0));
    // The old immutable plan keeps its controls until the next render boundary.
    p.cables.items[0].muted = true;
    p.cables.items[3].muted = true;
    try r.engine.publish(p);
    try equal(0, gain.nearest(0));
    r.engine.render(&buf);
    try equal(10, gain.nearest(0));
    try equal(35, gain.get(0));
    p.disconnect(down);
    try equal(4, p.cables.items.len);
}

test "parameter CV maps live CV In on a logarithmic and a stepped control and releases on loss of permission" {
    var r = Rig.init(48000);
    defer r.deinit();
    const p = &r.patch;
    const input = try p.add(.cv_in);
    const env = try p.add(.adsr);
    const rate = try p.add(.arpeggiator);
    const k = for (rate.about.params, 0..) |param, i| {
        if (std.mem.eql(u8, param.name, "RATE")) break i;
    } else return error.MissingRate;
    env.set(0, 1);
    rate.set(k, 0);
    try p.connectCable(cable(input, 2, env, 0, 100));
    try p.connectCable(cable(input, 1, rate, k, 100));
    const plan = try p.compile();
    defer plan.destroy();
    var data: [sig.inputs][sig.block]f32 = @splat(@splat(0));
    data[0] = @splat(0.25); // 2.5 V on the default +/-10 V range. Mod spans +/-5 V.
    var ctx = sig.Context{ .playing = true, .jump = false, .rate = 48000, .tempo = 120, .position = 0, .increment = 0.04, .frames = sig.block, .input = .{ .count = 1, .data = &data, .cv_enabled = true } };
    var out: [sig.block]sig.Pair = @splat(sig.both(0));
    plan.run(&ctx, &out);
    try near(100, env.heard(0), 0.001);
    try equal(1, env.get(0));
    try equal(rate.about.params[k].max, rate.nearest(k));
    ctx.input.?.cv_enabled = false;
    plan.run(&ctx, &out);
    try equal(1, env.nearest(0));
    try equal(0, rate.nearest(k));
}

test "parameter CV rejects unsafe addresses, duplicate endpoints and non-CV outputs" {
    var r = Rig.init(48000);
    defer r.deinit();
    const p = &r.patch;
    const lfo = try p.add(.lfo);
    const grain = try p.add(.grain);
    const track = try p.add(.track);
    const channel = try p.add(.channel);
    const c = cable(lfo, 0, channel, 1, -62);
    try p.connectCable(c);
    var duplicate = c;
    duplicate.muted = true;
    duplicate.depth = 24;
    try std.testing.expectError(error.AlreadyConnected, p.connectCable(duplicate));
    try std.testing.expectError(error.TypeMismatch, p.connect(track, 0, channel, c.input));
    try std.testing.expectError(error.TypeMismatch, p.connect(grain, 0, channel, c.input));
    try std.testing.expectError(error.NoSuchPort, p.connect(lfo, 0, channel, 255));
    try std.testing.expectError(error.NoSuchPort, p.connectCable(cable(lfo, 0, channel, 0, -101)));
    for ([_]Module.Kind{ .cv_out, .cv_in, .input, .outward, .out, .plugin, .tape, .macros }) |kind| {
        const m = try p.add(kind);
        for (0..m.params.len) |i| try expect(m.cvInput(i) == null);
    }
    try expect(channel.cvInput(3) == null);
    try expect(channel.cvInput(4) == null);
    try expect(channel.cvInput(Module.Strip.safe) == null);
    try equal(1, p.cables.items.len);
}

test "parameter CV and cable switching leave an invalid MIDI feedback path muted" {
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    const m = try s.put(.arpeggiator, 0, s.strip().module.id);
    const self = Patch.Cable{ .from = m.id, .to = m.id, .output = 0, .input = 0, .muted = true };
    try s.connect(self);
    try std.testing.expectError(error.NoteLoop, s.setCable(self, false, 100));
    try expect(s.patch.cables.items[s.patch.cables.items.len - 1].muted);
    try s.disconnect(self);
}

test "parameter CV depth moves live without rebuilding or copying modulation into the base setting" {
    const Hands = @import("../app/hands.zig");
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    const track = s.strip().module.id;
    const lfo = try s.put(.lfo, 1, track);
    const amp = try s.put(.amp, 1, track);
    lfo.set(0, 4);
    amp.set(0, 50);
    const c = cable(lfo, 0, amp, 0, 25);
    try s.connect(c);
    var buf: [64]sig.Pair = undefined;
    s.engine.render(&buf);
    try equal(75, amp.nearest(0));
    const knob = Hands.Knob{ .id = amp.id, .index = 0 };
    Hands.hold(s, knob, null);
    try equal(50, amp.get(0));
    Hands.turn(s, knob, 0.4);
    Hands.leave(s, knob);
    try equal(40, amp.get(0));
    try s.engine.publish(&s.patch);
    const serial = s.engine.serial;
    for ([_]i16{ 60, 0, -10, -100, 100 }, [_]i32{ 100, 40, 30, 0, 100 }) |depth, want| {
        try s.setCable(c, false, depth);
        s.engine.render(&buf);
        try equal(want, amp.nearest(0));
        try equal(40, amp.get(0));
        try equal(serial, s.engine.serial);
    }
    try s.setCable(c, true, -33);
    s.engine.render(&buf);
    try equal(40, amp.nearest(0));
    try s.setCable(c, false, -33);
    s.engine.render(&buf);
    try equal(7, amp.nearest(0));
    try s.disconnect(c);
    s.engine.render(&buf);
    try equal(40, amp.nearest(0));
}

/// A cable into a setting is saved with the place of the setting in its device, and
/// everything else with its name. So the settings that a cable can name keep their places:
/// how many each kind of device had when it was last looked at, and a sum over their names
/// in order. New settings go to the end, and a new kind of device gets a line of its own.
const places = [_]struct { Module.Kind, usize, u32 }{
    .{ .utterance, 12, 0xd9e420f2 },
    .{ .narrator, 4, 0x6d07454c },
    .{ .tape, 1, 0xecb48549 },
    .{ .arpeggiator, 8, 0x1717cf92 },
    .{ .chord, 9, 0x8ae70081 },
    .{ .scale, 4, 0x311fc306 },
    .{ .pitch, 4, 0x0618cafc },
    .{ .velocity, 5, 0x21122121 },
    .{ .random, 4, 0x755971c9 },
    .{ .chance, 4, 0x185c2f54 },
    .{ .note_length, 3, 0x49069e49 },
    .{ .note_echo, 6, 0xdcb38973 },
    .{ .ratchet, 5, 0xc737c086 },
    .{ .euclid, 8, 0xd32df1d5 },
    .{ .flyway, 7, 0x9337fa16 },
    .{ .voices, 12, 0xaf4a8ae8 },
    .{ .analog, 13, 0x93d99651 },
    .{ .fm, 34, 0xa1c743e6 },
    .{ .space, 17, 0x49a89683 },
    .{ .wavetable, 16, 0x3f7444be },
    .{ .terrain, 21, 0xae1a0bc4 },
    .{ .granular, 24, 0xd28fc032 },
    .{ .string, 10, 0xeeb58460 },
    .{ .chip, 21, 0x08d4a851 },
    .{ .arcade, 37, 0xbab05162 },
    .{ .katydid, 18, 0xe443d1db },
    .{ .aspen_grove, 20, 0xbb1333b6 },
    .{ .lyrebird, 18, 0x92f88269 },
    .{ .taproot, 18, 0x4e15c256 },
    .{ .driftwood, 19, 0xff78e302 },
    .{ .gossamer, 23, 0xfcbc6736 },
    .{ .bulrush, 18, 0x64ba363d },
    .{ .chameleon, 13, 0x1f1ec0a9 },
    .{ .model_d, 11, 0x2b68a732 },
    .{ .vesta1_vco, 14, 0xd786b71b },
    .{ .cem3340, 14, 0x73536677 },
    .{ .ssm2030, 12, 0xd9d0acff },
    .{ .discrete_vco, 13, 0x1088d5a7 },
    .{ .juno_dco, 10, 0x01774853 },
    .{ .acid_vco, 6, 0x995d9cca },
    .{ .ms_vco, 11, 0xdbac0f06 },
    .{ .cem3394, 16, 0x169e4c2b },
    .{ .sh101, 34, 0x38255da8 },
    .{ .reef, 23, 0xe5c9ff7d },
    .{ .filter, 11, 0x4c808bed },
    .{ .z1_filter, 8, 0xfb584fe7 },
    .{ .ladder, 8, 0xa86d97d0 },
    .{ .vesta1_vcf, 9, 0x8f98612c },
    .{ .ssm2040, 8, 0x43f3bbd0 },
    .{ .cem3320, 8, 0x43f3bbd0 },
    .{ .sem_vcf, 8, 0x1b0f5bb7 },
    .{ .pole_vcf, 8, 0x43f3bbd0 },
    .{ .ir3109, 6, 0x88c2dfc0 },
    .{ .diode_ladder, 5, 0xe03ba2dd },
    .{ .korg35, 7, 0x0b7da3d3 },
    .{ .adsr, 4, 0x60bdc2d5 },
    .{ .rc_envelope, 5, 0x1b2d9b3d },
    .{ .cem3310, 8, 0x3f511b76 },
    .{ .vesta1_env, 11, 0x52a4d1f4 },
    .{ .swoop, 6, 0x709f3a26 },
    .{ .amp, 3, 0x02b950be },
    .{ .ba662, 4, 0x621ed222 },
    .{ .cem3360, 7, 0x5b6a184e },
    .{ .poly_mod, 6, 0x641f33ed },
    .{ .vector_mixer, 10, 0x349ef6d6 },
    .{ .vector_path, 18, 0x1bfd9a44 },
    .{ .noise, 2, 0x2af52f06 },
    .{ .ring_mod, 2, 0x7c676d96 },
    .{ .fiddlehead, 6, 0x0555fd42 },
    .{ .moonflower, 8, 0x63e32d44 },
    .{ .foothills, 7, 0x5db4219e },
    .{ .dandelion, 11, 0x01b9da74 },
    .{ .orb_weaver, 41, 0x7bae1eb1 },
    .{ .cicada, 20, 0x12ba5040 },
    .{ .stepping_stones, 6, 0xfaa61a28 },
    .{ .beaver, 4, 0x9b2a62ac },
    .{ .estuary, 10, 0xde7550af },
    .{ .whirlpool, 6, 0x05063606 },
    .{ .braided_river, 16, 0x3ed34525 },
    .{ .dragonfly, 7, 0x137ae899 },
    .{ .beehive, 77, 0x2b19bf3e },
    .{ .centipede, 11, 0xd7bb3463 },
    .{ .switchback, 23, 0xd96799d7 },
    .{ .crossroads, 7, 0x454db05f },
    .{ .burst_gate, 10, 0x3d77095f },
    .{ .melody_walker, 31, 0x1dfbdfa9 },
    .{ .quad_phase_lfo, 9, 0x031d331e },
    .{ .twin_tied_filter, 12, 0xd3f55aa8 },
    .{ .mix, 4, 0xb4e5a46d },
    .{ .delay, 4, 0x97f3f4ed },
    .{ .input, 2, 0x48351054 },
    .{ .outward, 2, 0xdc548fa1 },
    .{ .grain, 75, 0x313b7920 },
    .{ .channel, 45, 0x7a86e465 },
    .{ .out, 6, 0x7c36c523 },
    .{ .drums, 128, 0xa837adfc },
    .{ .vampyre, 26, 0xaccfb962 },
    .{ .mutant_snare, 27, 0x803dd906 },
    .{ .dark_wizard, 26, 0x32473dae },
    .{ .monster_clap, 24, 0x0ac01ca0 },
    .{ .monster_hat, 12, 0xc1cdd655 },
    .{ .butterfly_snare, 23, 0x98e0ddb7 },
    .{ .butterfly_fm, 18, 0x68696b37 },
    .{ .butterfly_fx, 25, 0xb4ac0863 },
    .{ .ton618, 27, 0x90a0304e },
    .{ .tree_of_life, 13, 0x9a6c2c97 },
    .{ .water_temple, 21, 0x7fa27e5a },
    .{ .stone_temple, 16, 0x8304c99d },
    .{ .neutron_death, 25, 0xfa94e8f2 },
    .{ .butterfly_nest, 17, 0x77cdf019 },
    .{ .wolf16, 30, 0xce4529d2 },
    .{ .bullfrog, 14, 0x0d98f6b7 },
    .{ .comet, 12, 0x2e071339 },
    .{ .pine_cone, 11, 0x87c6ae69 },
    .{ .scorpion, 15, 0x8a03dafe },
    .{ .lfo, 7, 0xa502bfa0 },
    .{ .color, 6, 0x14d5a2ff },
    .{ .transient, 8, 0xfd596fb6 },
    .{ .eq8, 33, 0xc53d3063 },
    .{ .eq3, 8, 0xa645e32d },
    .{ .passive_eq, 11, 0xd175d2d8 },
    .{ .auto_filter, 15, 0x096c59f0 },
    .{ .filter_bank, 25, 0xa20a3614 },
    .{ .filter_cube, 13, 0x8c76dadd },
    .{ .tuned_bands, 30, 0x05169572 },
    .{ .utility, 9, 0x651532d2 },
    .{ .compressor, 18, 0x0d1574d1 },
    .{ .vintage_comp, 16, 0xa7541cd1 },
    .{ .dual_compressor, 23, 0xd4bf8cf3 },
    .{ .five_band_comp, 32, 0x7a6265e1 },
    .{ .spectral_comp, 16, 0xcea308b7 },
    .{ .river_stone, 11, 0x63e75751 },
    .{ .drawn_ducker, 28, 0x13475164 },
    .{ .gate, 9, 0x745ffedc },
    .{ .limiter, 7, 0x32c6501e },
    .{ .microdynamics, 9, 0x77a8ddb4 },
    .{ .clipper, 7, 0xdfc73a3b },
    .{ .bass_manager, 7, 0xc873792e },
    .{ .multiband, 18, 0xa3b4ef73 },
    .{ .drum_bus, 11, 0xb71cd9c2 },
    .{ .console, 8, 0xc32e8bd4 },
    .{ .loudness, 2, 0xd34683b0 },
    .{ .preamp, 19, 0x4424480d },
    .{ .tape_machine, 11, 0xd40ee9d4 },
    .{ .saturator, 9, 0xd99c08ce },
    .{ .kiln, 15, 0x8058d043 },
    .{ .pedal, 10, 0xfacf92aa },
    .{ .fuzz_pedals, 6, 0x0330fd26 },
    .{ .tube_amp, 11, 0x0e54c434 },
    .{ .mic_cabinet, 9, 0x444d6133 },
    .{ .wildfire, 13, 0xdc2909a3 },
    .{ .crusher, 8, 0x9393b7e3 },
    .{ .bit_logic, 20, 0x25e34289 },
    .{ .erosion, 6, 0x3933d1e8 },
    .{ .chorus, 10, 0xb9376a9b },
    .{ .bbd_chorus, 9, 0x2ad77db9 },
    .{ .flanger, 13, 0x4c15fc30 },
    .{ .phaser, 14, 0x2fe29116 },
    .{ .auto_pan, 7, 0xe0b14732 },
    .{ .maple_seed, 11, 0xc663ef8b },
    .{ .drawn_steps, 25, 0xe6f2c7c6 },
    .{ .shifter, 8, 0x5ff2c49c },
    .{ .echo, 15, 0xacf325bf },
    .{ .twin_delay, 21, 0x075a5be9 },
    .{ .pollen, 19, 0x2d4a42d8 },
    .{ .echo_canyon, 15, 0x4ef7b74e },
    .{ .cricket, 13, 0x0b7c2464 },
    .{ .mockingbird, 12, 0xd63fec67 },
    .{ .reverb, 12, 0x8e843ff5 },
    .{ .crystal_caves, 31, 0x35164351 },
    .{ .cl1_morph, 12, 0x1df58fe1 },
    .{ .cl1_repeat, 9, 0x69496f74 },
    .{ .cl1_memory, 15, 0xb310bcff },
    .{ .c4_forge, 16, 0x1eca8143 },
    .{ .d1_pressure, 14, 0x75f3b550 },
    .{ .c3_dynamics, 12, 0x4ab2cabb },
    .{ .c2_saturation, 9, 0x5370f82d },
    .{ .rev, 13, 0x508ba1db },
    .{ .great_basin, 21, 0x845df49a },
    .{ .cistern, 15, 0x1f1709fc },
    .{ .frozen_lake, 16, 0x6e9b5433 },
    .{ .hot_spring, 11, 0x653bb89a },
    .{ .fossil, 10, 0x1d175d27 },
    .{ .spectral_freeze, 12, 0x9ebd37ea },
    .{ .beat_repeat, 12, 0x032b9407 },
    .{ .dice, 39, 0x4047af9a },
    .{ .memory_scramble, 12, 0xcf68f800 },
    .{ .time_bender, 9, 0x0995c301 },
    .{ .resonators, 16, 0x04c14687 },
    .{ .cobweb, 15, 0x0ba66968 },
    .{ .body, 10, 0xb670b2d2 },
    .{ .pitch_map, 15, 0xf9053269 },
    .{ .tape_wobble, 18, 0x10477029 },
    .{ .vocoder, 13, 0xedb99db2 },
    .{ .wolf_space, 9, 0x1345dde4 },
    .{ .elder_bus, 14, 0x57aee8e9 },
    .{ .z1_chain, 17, 0x1ea1ace2 },
    .{ .starling, 7, 0xcdc8114f },
    .{ .protein_osc, 8, 0x8aa96595 },
    .{ .protein_filter, 8, 0x8aa96595 },
    .{ .protein_effect, 8, 0x8aa96595 },
    .{ .protein_control, 8, 0x8aa96595 },
    .{ .plugin, 68, 0x4d310766 },
    .{ .tuner, 6, 0xc93b6a80 },
    .{ .macros, 16, 0x4b2de14d },
    .{ .zones, 25, 0x378d877a },
    .{ .blend, 8, 0xe7d86c19 },
    .{ .universal_lfo, 12, 0xd3a98aaa },
    .{ .curve_lab, 27, 0xc59cbf2a },
    .{ .wave_morph, 12, 0xdb8321cf },
    .{ .phase_bank, 11, 0x0877d057 },
    .{ .random_walk, 12, 0x77781e2d },
    .{ .function_generator, 12, 0x0287271d },
    .{ .rhythm_shaper, 11, 0x7ebd18fb },
    .{ .harmonic_lfo, 12, 0xe606e537 },
    .{ .motion_field, 31, 0xbdc5229a },
    .{ .gravity, 15, 0xe534ce87 },
    .{ .orbit, 14, 0x517915cb },
    .{ .pendulum, 15, 0xd8e7d4d4 },
    .{ .swarm, 17, 0x48f26d65 },
    .{ .springs, 14, 0x517915cb },
    .{ .wind, 14, 0x517915cb },
    .{ .ripple, 14, 0x517915cb },
    .{ .attractor, 5, 0xa0004292 },
    .{ .logistic, 4, 0x193bd4cb },
    .{ .fractal, 5, 0xc3892b38 },
    .{ .cellular, 4, 0xbb75b409 },
    .{ .reaction, 4, 0x193bd4cb },
    .{ .henon, 4, 0x193bd4cb },
    .{ .topology, 4, 0x193bd4cb },
    .{ .chaos_network, 4, 0x193bd4cb },
    .{ .evolution, 5, 0x65186b56 },
    .{ .forest, 4, 0x193bd4cb },
    .{ .colony, 4, 0x193bd4cb },
    .{ .mycelium, 4, 0x193bd4cb },
    .{ .predator, 4, 0x193bd4cb },
    .{ .migration, 4, 0x193bd4cb },
    .{ .growth, 4, 0x193bd4cb },
    .{ .emergence, 4, 0x193bd4cb },
    .{ .gravity_seq, 16, 0x6d134efd },
    .{ .markov_seq, 14, 0x6f6430af },
    .{ .memory_seq, 14, 0xf2a86e40 },
    .{ .euclid_seq, 15, 0xc6805565 },
    .{ .orbit_seq, 14, 0x0b676b37 },
    .{ .phase_seq, 14, 0x0b676b37 },
    .{ .cell_seq, 13, 0xa2bd2179 },
    .{ .phrase_seq, 14, 0xd603f759 },
    .{ .motion_mixer, 2, 0x5d5f5680 },
    .{ .quantizer, 4, 0xa49045a6 },
    .{ .slew, 2, 0xfbdb4341 },
    .{ .comparator, 2, 0x728bf9a5 },
    .{ .math_lab, 2, 0x6f1bcb5d },
    .{ .audio_analysis, 3, 0x89dd8454 },
    .{ .state_grid, 10, 0x88177388 },
    .{ .mod_matrix, 44, 0x033fbf89 },
    .{ .pigeon, 6, 0x69cd2564 },
    .{ .courier, 8, 0x8aa96595 },
    .{ .cv_out, 6, 0x6965fd2f },
    .{ .cv_in, 8, 0xb215568a },
    .{ .twin_lag, 4, 0x36e70f81 },
    .{ .prism_cv, 5, 0xb53a1566 },
    .{ .vesta1_steps, 35, 0x42e9ba6f },
    .{ .vesta1_relay, 5, 0x875f1721 },
    .{ .pluto1_vco, 17, 0xe032fa1c },
    .{ .pluto1_vcf, 14, 0x0e263b61 },
    .{ .sample_keys, 41, 0x487d749f },
    .{ .consus7_random, 3, 0xdcd6d35a },
    .{ .consus7_vco, 6, 0x6659aaef },
    .{ .consus7_vca, 2, 0xc5818826 },
    .{ .consus7_ring, 3, 0x7938f9a1 },
    .{ .consus7_lpf, 2, 0x70fa04e6 },
    .{ .consus7_formant, 9, 0x1bbb590b },
    .{ .consus7_stage, 34, 0x8c0cd57e },
    .{ .consus7_contour, 12, 0xcbfc267 },
    .{ .consus7_hold, 2, 0x4d644946 },
    .{ .mn_core, 8, 0x94fc6277 },
    .{ .mn_relay, 8, 0x116cb4ed },
    .{ .mn_memory, 8, 0xa951f7c2 },
    .{ .mn_filter, 8, 0x55b67a82 },
    .{ .rm_strike, 8, 0xbe445837 },
    .{ .rm_string, 8, 0x8e9101e },
    .{ .rm_bridge, 8, 0x7a50e276 },
    .{ .rm_saw, 8, 0xc7fa9d7d },
    .{ .rm_contour, 8, 0x102f3137 },
    .{ .rm_bus, 8, 0x52a9f9e9 },
    .{ .rm_sum, 8, 0xe6dbb6ea },
    .{ .rm_poles, 8, 0x37bac77a },
    .{ .rm_modes, 8, 0x6c1da794 },
    .{ .rm_gain, 8, 0xdbea9b05 },
    .{ .rm_body, 8, 0x1dfbb686 },
    .{ .fx_core, 8, 0x162cd86c },
    .{ .fx_air, 4, 0xaa560b03 },
    .{ .fx_ring, 4, 0x9ee348f9 },
    .{ .fx_poles, 6, 0x898048ae },
    .{ .fx_modes, 8, 0xbca9bd7b },
    .{ .fx_env, 4, 0x99e00d35 },
    .{ .fx_gain, 4, 0x4a18edd7 },
    .{ .ve_core, 4, 0x769b3f00 },
    .{ .ve_slope, 8, 0x72854f95 },
    .{ .ve_step, 4, 0x42b7760b },
    .{ .ve_math, 6, 0x5e02308c },
    .{ .ve_fold, 4, 0xbc0efae0 },
    .{ .ve_q, 4, 0xd5f8922 },
    .{ .ve_phase, 4, 0xb68dca3 },
    .{ .ve_gain, 4, 0xf62b9966 },
    .{ .dx_osc, 6, 0xda58fb53 },
    .{ .dx_lfo, 4, 0x127c3167 },
    .{ .dx_env, 4, 0x99e00d35 },
    .{ .dx_sum, 4, 0x9ee348f9 },
    .{ .dx_vcf, 6, 0x28c076fc },
    .{ .dx_vca, 4, 0x8eefd869 },
    .{ .st_osc, 6, 0xeda5b0c7 },
    .{ .st_lfo, 4, 0x74c6d227 },
    .{ .st_env, 4, 0x99e00d35 },
    .{ .st_mix, 4, 0x52879bd5 },
    .{ .st_vcf, 8, 0x9320b3a8 },
    .{ .st_vca, 4, 0xcde50a30 },
    .{ .sc_osc, 8, 0x15bd7c4f },
    .{ .sc_lfo, 4, 0x4539ce35 },
    .{ .sc_hold, 4, 0x218fde64 },
    .{ .sc_env, 4, 0x99e00d35 },
    .{ .sc_ring, 4, 0x467e7bd3 },
    .{ .sc_vcf, 6, 0x96b63ef7 },
    .{ .sc_multi, 6, 0x41ee2b0 },
    .{ .sc_vca, 4, 0xdbcf115f },
    .{ .de_motor, 6, 0x7dbe5f97 },
    .{ .de_film, 8, 0x6de533d5 },
    .{ .de_relay, 4, 0xf97c1e1d },
    .{ .de_pad, 4, 0x20e01cbf },
    .{ .de_bank, 8, 0xbb2b854b },
    .{ .de_life, 6, 0x38c8101e },
    .{ .de_bus, 4, 0xe0c59692 },
    .{ .de_key, 8, 0x4e92dfa6 },
    .{ .de_spring, 4, 0xee053a8e },
    .{ .de_tape, 8, 0x2bd70df },
    .{ .b21_bank, 24, 0x7d318391 },
    .{ .b21_voc, 24, 0x48e3c048 },
    .{ .b21_caps, 8, 0xd6ef4fab },
    .{ .b21_asr, 4, 0xe0ce401 },
    .{ .b21_phase, 4, 0x159f1798 },
    .{ .b21_shift, 4, 0x58fa5c6a },
    .{ .b21_osc, 8, 0xa9cc8c1b },
    .{ .b21_shape, 4, 0x2d8a0c3 },
    .{ .b21_clip, 4, 0xbce8a340 },
    .{ .b21_ladder, 8, 0x17f72dc4 },
    .{ .b21_gain, 4, 0xa3d396f0 },
    .{ .b21_env, 8, 0xde490d2a },
    .{ .b21_svf, 6, 0x5a11ac64 },
    .{ .b21_noise, 4, 0xcfedc400 },
    .{ .b21_hold, 4, 0x893ac671 },
    .{ .b21_pll, 4, 0xe9ac6793 },
    .{ .b21_walk, 4, 0xd3807af3 },
    .{ .b21_rect, 4, 0xa2635829 },
    .{ .b21_clock, 4, 0xf944ec50 },
    .{ .b21_seq, 8, 0x6de533d5 },
    .{ .b21_quant, 4, 0xf231ed08 },
    .{ .b21_cells, 8, 0xb1d54275 },
    .{ .b21_matrix, 8, 0x7fa46cb1 },
    .{ .dl_source, 8, 0x1377a1e5 },
    .{ .dl_env, 8, 0xa67b74de },
    .{ .dl_filter, 8, 0x396d180d },
    .{ .kf_hornet, 12, 0xb3cd82c7 },
    .{ .kf_house, 12, 0xb3cd82c7 },
    .{ .kf_bee, 12, 0xb3cd82c7 },
    .{ .kf_ant, 12, 0xb3cd82c7 },
    .{ .pr_core, 8, 0x22e74788 },
    .{ .pr_mix, 8, 0xe541234e },
    .{ .pr_filter, 8, 0xa375b519 },
    .{ .pr_env, 8, 0x78be048d },
    .{ .pr_amp, 8, 0xdd7b5113 },
    .{ .ap_core, 8, 0xe3fed031 },
    .{ .ap_env, 8, 0x31924433 },
    .{ .ap_window, 8, 0x774a0227 },
    .{ .ap_return, 8, 0x7f3ce63f },
    .{ .ap_motion, 8, 0x93cf906c },
    .{ .ap_space, 8, 0x945b0350 },
    .{ .vu_core, 8, 0xe8d5c196 },
    .{ .vu_phase, 8, 0x8f4737cd },
    .{ .vu_wave, 8, 0xaae4a88e },
    .{ .vu_motion, 8, 0xfae1b666 },
    .{ .vu_vector, 8, 0xcde20625 },
    .{ .vu_fold, 8, 0xac942149 },
    .{ .vu_twin, 8, 0x9320ba3f },
    .{ .vu_gate, 8, 0x77e1f5b9 },
    .{ .vu_cloud, 8, 0x81a8e919 },
    .{ .consus7_mixer, 4, 0xa2635829 },
    .{ .fons4, 80, 0x190ed78 },
    .{ .cardea6, 56, 0xcde5623a },
    .{ .pales3_tide, 10, 0x89dc55a6 },
    .{ .pales3_rise, 14, 0xfe690047 },
    .{ .pales3_glow, 15, 0xc838335a },
    .{ .pales3_kite, 6, 0x9028aedc },
    .{ .pales3_dune, 19, 0x1b75a7f6 },
    .{ .pales3_orbit, 18, 0x98b2d42b },
    .{ .pales3_trace, 12, 0x1eaaa411 },
    .{ .pales3_mirage, 5, 0xfa15f1d1 },
    .{ .pales3_prism, 22, 0xe496063a },
    .{ .trident, 6, 0x73ef9910 },
    .{ .geyser, 5, 0xb60e2256 },
    .{ .spillway, 7, 0xdeed61c8 },
    .{ .headwaters, 5, 0x72833b36 },
    .{ .dust_kick, 6, 0x7613052e },
    .{ .dust_snare, 6, 0xf382261c },
    .{ .dust_hat, 5, 0xad35503f },
    .{ .pulsar_kick, 11, 0x42b9fadc },
    .{ .pulsar_snare, 11, 0x5e64e06f },
    .{ .drumskin, 7, 0x77d6d627 },
    .{ .fm1_pocket, 8, 0x35e9a508 },
    .{ .fm1_analog, 8, 0xb436670a },
    .{ .fm1_lofi, 8, 0x414c6dbf },
    .{ .fm1_noise, 8, 0x1d31e801 },
    .{ .fm1_phase, 8, 0xaab4915d },
    .{ .fm1_trio, 8, 0xf686b81a },
    .{ .fm1_wheel, 8, 0x5abf8862 },
    .{ .twin_buttes, 51, 0x941abb1c },
    .{ .two_whales, 51, 0x941abb1c },
    .{ .oil_can, 11, 0x4f091911 },
    .{ .chamber, 11, 0xadd92ec3 },
    .{ .mega_parsec, 128, 0xcae1f964 },
    .{ .vesper80, 14, 0x5e0bc93a },
    .{ .ecofx4, 18, 0x507794f2 },
    .{ .harmonize80, 18, 0xa444a474 },
    .{ .copper_air80, 11, 0x51b0106c },
    .{ .dusk_choir80, 10, 0x73a3a2b7 },
    .{ .cut_bloom80, 18, 0x1a5aa44c },
    .{ .canal_loop80, 21, 0xcc29ed34 },
    .{ .reel_mist80, 11, 0x7fe43269 },
    .{ .glass_nave80, 21, 0xb8681f2d },
    .{ .tide_relay80, 19, 0x6979add6 },
    .{ .fuzz701, 8, 0xd9557250 },
    .{ .boost701, 8, 0x80721f8d },
    .{ .fuzz702, 8, 0x3dad842e },
    .{ .fuzz703, 8, 0xf94c3630 },
    .{ .drive701, 8, 0x86495ecd },
    .{ .vibe701, 8, 0x290c452f },
    .{ .chorus701, 8, 0x65952f8b },
    .{ .arc_flange80, 19, 0x35fb346b },
    .{ .cinder_x, 15, 0xb1d9c173 },
    .{ .spiral_d2, 19, 0x85625808 },
    .{ .velvet_sky80, 19, 0xaec7b716 },
    .{ .board_split, 6, 0x579e7302 },
    .{ .board_return, 5, 0x9858818b },
    .{ .wah701, 8, 0xa0e40d65 },
    .{ .horizon80, 16, 0xf057f794 },
    .{ .jet_stream, 23, 0x8607d307 },
    .{ .tall_grass, 29, 0xc2d32e70 },
    .{ .nimbus, 37, 0x722ebb16 },
    .{ .helix_f8, 60, 0x6c758357 },
    .{ .lathe, 9, 0x8a4fae0f },
    .{ .loop_loom, 7, 0x1223b9ae },
    .{ .fang_x, 15, 0xae91ebef },
    .{ .pulse_follow, 4, 0xdeef4d91 },
    .{ .send_return, 7, 0x5275648d },
    .{ .midi_scope, 2, 0xf5c108e2 },
    .{ .mpe_bend, 8, 0x9cad87e8 },
    .{ .artemis, 60, 0x49bb7e4a },
    .{ .keys, 60, 0x4beb3f49 },
    .{ .mallet, 60, 0xb3614568 },
    .{ .octavia, 60, 0x4e7569b0 },
    .{ .traveler, 60, 0x6d845d0c },
    .{ .leto, 48, 0x7bd40aff },
    .{ .ceres, 48, 0xec373fa8 },
    .{ .ion_p8, 128, 0x64abba9c },
    .{ .slice_x4, 128, 0xd80589c0 },
    .{ .wave16, 128, 0x3b4d89c9 },
    .{ .opal, 17, 0x43fbc65c },
    .{ .ruby, 18, 0x98081f92 },
    .{ .garnet, 8, 0x9618ff00 },
    .{ .sapphire, 16, 0xafc7408b },
    .{ .amethyst, 10, 0x8fcaf5bd },
    .{ .vox330, 17, 0x6a5a9147 },
    .{ .howler, 23, 0xc430e8a7 },
    .{ .nightingale, 15, 0x1e8455e9 },
    .{ .kelpie, 15, 0xdba3cc51 },
    .{ .still_water, 13, 0x37825e33 },
    .{ .denoiser, 9, 0x79963f0b },
    .{ .dawn, 26, 0x3c58dd21 },
    .{ .foghorn, 12, 0x41bc29bf },
    .{ .procyon, 15, 0x7e8434b3 },
    .{ .sirius, 13, 0x5137bc95 },
    .{ .polaris, 13, 0xd2a718ab },
    .{ .regulus, 16, 0xc3f7b6ea },
    .{ .scorpius, 14, 0x359f7bef },
    .{ .altair, 14, 0xfc3a3d02 },
    .{ .spica, 15, 0x39f80cb3 },
    .{ .algol, 16, 0x020296c8 },
    .{ .capella, 14, 0x02a0e10a },
    .{ .canopus, 15, 0x0fb0e3f9 },
    .{ .deneb, 13, 0xd2a718ab },
    .{ .arcturus, 13, 0xd5318479 },
    .{ .perseids, 24, 0xc090bbb5 },
    .{ .almanac, 24, 0xc090bbb5 },
    .{ .bare_vcf, 7, 0xc14837e3 },
    .{ .logic_vcf, 7, 0xc14837e3 },
    .{ .bridge_vcf, 7, 0xc14837e3 },
    .{ .gas_tubes, 12, 0xd9a44658 },
    .{ .tributary, 9, 0x7c30ee47 },
    .{ .hammerhead, 11, 0xdcff1449 },
    .{ .cowbird, 10, 0x3b986963 },
    .{ .razorbill, 14, 0xd06af58d },
    .{ .hailstone, 12, 0x7ad5804f },
    .{ .starfall, 14, 0x4d15652e },
    .{ .taiga, 11, 0xdc437438 },
    .{ .gale, 10, 0xca40b0d3 },
    .{ .cinder, 12, 0x1869af60 },
    .{ .mantis, 11, 0x86568b7a },
    .{ .locust, 11, 0x4007c792 },
    .{ .coyote, 10, 0x8e22d201 },
    .{ .millipede, 76, 0x0c49005f },
    .{ .dual_scope, 4, 0x70e35b31 },
    .{ .coin_gate, 3, 0xb06f8eae },
    .{ .volt_recorder, 3, 0xb824096f },
    .{ .clock_multiplier, 3, 0x29780fd3 },
    .{ .tumbleweed, 10, 0x7bcf7c49 },
    .{ .lark, 21, 0xa083a248 },
    .{ .ammonite, 7, 0x98b3ff16 },
    .{ .icicle, 6, 0x0f5eb150 },
    .{ .resin, 8, 0xcf993fad },
    .{ .mangrove, 5, 0x70f80aee },
    .{ .toad, 5, 0x2e724bda },
    .{ .walrus, 8, 0x7c7c0efe },
    .{ .shale, 9, 0x2c5580fa },
    .{ .lamprey, 6, 0x51993a90 },
    .{ .rainfall, 8, 0xe8491994 },
    .{ .butte, 7, 0x428f252f },
    .{ .boar, 11, 0x4b525f8a },
    .{ .ricochet, 8, 0x275da0b1 },
    .{ .flecks, 14, 0x1c4ef405 },
    .{ .shift_r8, 7, 0xca6fe8d2 },
    .{ .fan_q7, 8, 0x8806db72 },
    .{ .gate_echo_d4, 4, 0xd14adbf3 },
    .{ .shuffle_s6, 6, 0xc3902f4c },
    .{ .stutter_p4, 7, 0x297fec14 },
    .{ .polar_j2, 4, 0x4693d592 },
    .{ .compand_c8, 5, 0x15eddfb6 },
    .{ .prism_16, 17, 0x59766ef0 },
    .{ .relay_kick, 12, 0xbafb7c43 },
    .{ .relay_snare, 12, 0x5e4a84b0 },
    .{ .relay_clap, 12, 0x2adaa630 },
    .{ .relay_metal, 12, 0x0aad798b },
    .{ .relay_skin, 12, 0x3e0c5dcc },
    .{ .macro_kick, 9, 0xd634e079 },
    .{ .macro_snare, 9, 0xcbefa48d },
    .{ .macro_hat, 9, 0x79fb967a },
    .{ .macro_bell, 9, 0x2ae5fe12 },
    .{ .pulse_kick, 11, 0x6d05c8a7 },
    .{ .pulse_snare, 11, 0x554c1516 },
    .{ .pulse_toms, 12, 0x9d666e8a },
    .{ .pulse_clap, 10, 0x48cd7c16 },
    .{ .pulse_hat, 11, 0x1d40d2ee },
    .{ .pulse_cymbal, 11, 0x1d40d2ee },
    .{ .compact_kick, 9, 0x27864404 },
    .{ .compact_snare, 9, 0x27864404 },
    .{ .compact_low_tom, 9, 0x27864404 },
    .{ .compact_high_tom, 9, 0x27864404 },
    .{ .compact_closed, 9, 0x27864404 },
    .{ .compact_open, 9, 0x27864404 },
    .{ .compact_cymbal, 9, 0x27864404 },
    .{ .box_kick, 9, 0xa7d2dbd1 },
    .{ .box_snare, 9, 0xa7d2dbd1 },
    .{ .box_rim, 9, 0xa7d2dbd1 },
    .{ .box_low_conga, 9, 0xa7d2dbd1 },
    .{ .box_high_conga, 9, 0xa7d2dbd1 },
    .{ .box_closed, 9, 0xa7d2dbd1 },
    .{ .box_open, 9, 0xa7d2dbd1 },
    .{ .box_cymbal, 9, 0xa7d2dbd1 },
    .{ .box_tamb, 9, 0xa7d2dbd1 },
    .{ .box_maraca, 9, 0xa7d2dbd1 },
    .{ .box_metal, 9, 0xa7d2dbd1 },
    .{ .valve_kick, 10, 0x6e6f38af },
    .{ .valve_tom, 10, 0x6e6f38af },
    .{ .valve_temple, 10, 0x6e6f38af },
    .{ .valve_wood, 10, 0x6e6f38af },
    .{ .valve_clave, 10, 0x6e6f38af },
    .{ .valve_triangle, 10, 0x6e6f38af },
    .{ .valve_maraca, 10, 0x6e6f38af },
    .{ .valve_brush, 10, 0x6e6f38af },
    .{ .valve_cymbal, 10, 0x6e6f38af },
    .{ .pulse_lab, 14, 0xf5492ac9 },
    .{ .array_partials, 15, 0x8762706b },
    .{ .array_stack, 14, 0x8044ca9b },
    .{ .array_binary, 14, 0xdd0695cd },
    .{ .array_morph, 14, 0xd2f97071 },
    .{ .array_shell, 14, 0x53321292 },
    .{ .array_wires, 14, 0xf68fdcda },
    .{ .array_impact, 14, 0x8cec67e7 },
    .{ .array_hybrid, 16, 0x695761e9 },
    .{ .surround51, 9, 0xa20d268c },
    .{ .cc_line, 17, 0x03fe4137 },
    .{ .foundry_kick, 12, 0x8122dfca },
    .{ .foundry_snare, 12, 0x058c2cf0 },
    .{ .foundry_clap, 12, 0xd1def29c },
    .{ .foundry_hat, 12, 0x4a8b5aae },
    .{ .foundry_cymbal, 12, 0x84730ed3 },
    .{ .foundry_tom, 12, 0x0eec400a },
};
fn sumOf(names: []const Module.Param) u32 {
    var h = std.hash.Fnv1a_32.init();
    for (names) |p| {
        h.update(p.name);
        h.update("\n");
    }
    return h.final();
}
test "the settings that a cable can name keep their places, so that old cables reach the same ones" {
    try equal(0xa4c300ab, sumOf(Module.Strip.params[0..Module.Strip.desk_start]));
    var seen: std.EnumSet(Module.Kind) = .empty;
    for (places) |pin| {
        const kind, const count, const sum = pin;
        errdefer std.debug.print("A setting of {t} moved, went away or has a new name. Songs with a cable into it would turn another knob.\n", .{kind});
        try expect(!seen.contains(kind));
        seen.insert(kind);
        const params = Module.describe(kind).params;
        try expect(params.len >= count);
        try equal(sum, sumOf(params[0..count]));
    }
    // A kind that is new has to be written down, before a song is saved with it.
    var missing = false;
    for (std.enums.values(Module.Kind)) |kind| {
        const params = Module.describe(kind).params;
        const n = @min(params.len, 256 - Module.cv_base);
        if (n == 0 or seen.contains(kind)) continue;
        std.debug.print("Add to `places`: .{{ .{t}, {d}, 0x{x:0>8} }},\n", .{ kind, n, sumOf(params[0..n]) });
        missing = true;
    }
    if (missing) return error.KindWithoutPlaces;
}
