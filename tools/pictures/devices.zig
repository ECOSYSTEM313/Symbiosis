//! Device pictures of the README, drawn by the real window code. This is not part of the
//! build: README.md in this folder says how to run it.
const std = @import("std");
const Ui = @import("../ui.zig");
const Test = @import("tests.zig").Test;
const sig = @import("../../rack/signal.zig");
const Kinds = @import("../../rack/module.zig").Kind;

/// Four bytes for each pixel: blue, green, red and one that means nothing.
fn save(u: *Ui, name: [*:0]const u8) void {
    const fd = std.c.open(name, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, @as(c_uint, 0o644));
    const bytes = std.mem.sliceAsBytes(u.screen.pixels);
    var at: usize = 0;
    while (at < bytes.len) at += @intCast(std.c.write(fd, bytes.ptr + at, bytes.len - at));
    _ = std.c.close(fd);
}
const Tweak = struct { Kinds, []const u8, i32 };
/// What the captions promise.
const tweaks = [_]Tweak{
    .{ .cl1_morph, "MORPH", 42 }, .{ .cl1_morph, "DRIVE", 26 }, .{ .cl1_morph, "BODY", 56 }, .{ .cl1_morph, "STRING", 32 },
    .{ .vintage_comp, "CELL", 1 }, .{ .passive_eq, "LOW LIFT", 60 }, .{ .passive_eq, "LOW CUT", 40 }, .{ .passive_eq, "MID DB", -4 }, .{ .passive_eq, "HI LIFT", 60 },
    .{ .preamp, "CIRCUIT", 6 }, .{ .preamp, "DRIVE DB", 24 }, .{ .chameleon, "ENGINE", 1 }, .{ .twin_tied_filter, "TIED", 1 }, .{ .twin_tied_filter, "RESO A", 70 }, .{ .twin_tied_filter, "RESO B", 70 }, .{ .burst_gate, "HITS", 9 }, .{ .burst_gate, "HURRY", 40 },
    .{ .gossamer, "WITH", 2 }, .{ .gossamer, "BODY", 2 }, .{ .bulrush, "BORE", 1 }, .{ .driftwood, "BODY", 1 }, .{ .fiddlehead, "FOLD", 60 },
    .{ .tall_grass, "MODEL A", 4 }, .{ .tall_grass, "MODEL B", 6 }, .{ .jet_stream, "ROUTING", 1 }, .{ .jet_stream, "MODEL B", 2 }, .{ .jet_stream, "SYNC A", 14 },
    .{ .tuner, "TUNING", 1 },
};
const Recipe = struct { name: []const u8, rows: []const []const Kinds };
const gallery = [_]Recipe{
    .{ .name = "CL1-Morph", .rows = &.{&.{.cl1_morph}} },
    .{ .name = "presses", .rows = &.{ &.{.five_band_comp}, &.{.drawn_ducker}, &.{ .dual_compressor, .spectral_comp } } },
    .{ .name = "oxbow", .rows = &.{ &.{.drawn_steps}, &.{ .spectral_freeze, .time_bender } } },
    .{ .name = "cube", .rows = &.{ &.{ .filter_cube, .tuned_bands }, &.{ .bit_logic, .memory_scramble } } },
    .{ .name = "drive", .rows = &.{&.{ .fuzz_pedals, .tube_amp, .mic_cabinet }} },
    .{ .name = "wilds", .rows = &.{ &.{ .beehive, .scorpion }, &.{ .dragonfly, .centipede }, &.{ .switchback, .crossroads } } },
    .{ .name = "glow", .rows = &.{&.{ .preamp, .chameleon }} },
    .{ .name = "works", .rows = &.{ &.{ .orb_weaver, .whirlpool }, &.{ .cicada, .beaver }, &.{ .estuary, .stepping_stones }, &.{.braided_river} } },
    .{ .name = "played", .rows = &.{ &.{.gossamer}, &.{.bulrush}, &.{ .bullfrog, .comet, .pine_cone } } },
    .{ .name = "badger", .rows = &.{ &.{ .vintage_comp, .passive_eq }, &.{ .river_stone, .wildfire } } },
    .{ .name = "marsh", .rows = &.{ &.{ .burst_gate, .quad_phase_lfo }, &.{.melody_walker}, &.{.twin_tied_filter} } },
    .{ .name = "reverbs", .rows = &.{ &.{.great_basin}, &.{ .fossil, .frozen_lake }, &.{ .cistern, .hot_spring } } },
    .{ .name = "echoes", .rows = &.{ &.{ .echo_canyon, .cricket }, &.{.mockingbird} } },
    .{ .name = "waves", .rows = &.{ &.{ .wavetable, .granular }, &.{ .katydid, .aspen_grove } } },
    .{ .name = "west", .rows = &.{ &.{ .lyrebird, .moonflower }, &.{ .taproot, .fiddlehead }, &.{ .dandelion, .foothills } } },
    .{ .name = "driftwood", .rows = &.{&.{.driftwood}} },
    .{ .name = "reef", .rows = &.{&.{.reef}} },
    .{ .name = "gems", .rows = &.{ &.{ .opal, .ruby }, &.{ .garnet, .sapphire }, &.{.amethyst} } },
    .{ .name = "voices", .rows = &.{ &.{ .howler, .nightingale }, &.{ .dawn, .kelpie }, &.{ .vox330, .still_water, .denoiser }, &.{ .foghorn, .utterance, .narrator } } },
    .{ .name = "kiln", .rows = &.{&.{.kiln}} },
    .{ .name = "warble", .rows = &.{&.{.tape_wobble}} },
    .{ .name = "concord", .rows = &.{&.{.pitch_map}} },
    .{ .name = "sway", .rows = &.{ &.{.tall_grass}, &.{.jet_stream} } },
    .{ .name = "filters", .rows = &.{ &.{ .icicle, .resin, .mangrove }, &.{ .toad, .walrus, .shale }, &.{ .lamprey, .rainfall } } },
    .{ .name = "new-voices", .rows = &.{ &.{ .tumbleweed, .lark, .ammonite } } },
    .{ .name = "tuner", .rows = &.{&.{.tuner}} },
    .{ .name = "dice", .rows = &.{&.{.dice}} },
    .{ .name = "studio", .rows = &.{&.{ .console, .limiter, .tape_machine, .loudness }} },
};
test "device pictures" {
    inline for (gallery) |r| {
        const t = try Test.init();
        defer t.deinit();
        const ui = t.ui;
        ui.low = false;
        ui.side = false;
        ui.view = .rack;
        ui.faceplates = false;
        ui.screen.resize(1700, 1300);
        for (r.rows, 0..) |row, i| for (row) |k| {
            const m = try t.s.put(k, @intCast(4 + i), t.s.strip().module.id);
            for (tweaks) |w| if (w[0] == k) std.debug.assert(m.setNamed(w[1], w[2]));
        };
        try t.s.engine.publish(&t.s.patch);
        ui.scroll_y = 4 * Ui.rack.pitch(ui);
        var buf: [512]sig.Pair = undefined;
        for (0..40) |_| t.s.engine.render(&buf);
        // A string that is a little flat for the tuner, and a pulsing chord for the studio.
        const hand = try std.testing.allocator.create(@import("../../rack/tests.zig").Hand);
        defer std.testing.allocator.destroy(hand);
        hand.in.count = @splat(1);
        for (t.s.patch.modules.items) |m| if (m.kind == .tuner or m.kind == .console or m.kind == .limiter or m.kind == .tape_machine or m.kind == .loudness) {
            for (&hand.in.values) |*jack| for (jack) |*voice| {
                voice.* = @splat(sig.both(0));
            };
            for (0..48000 * 8 / 64) |b| {
                for (0..64) |f| {
                    const at = @as(f32, @floatFromInt(b * 64 + f)) / 48000;
                    const x = if (m.kind == .tuner) 0.2 * @sin(2 * std.math.pi * 109.21 * at) else (0.3 * @sin(2 * std.math.pi * 110 * at) + 0.25 * @sin(2 * std.math.pi * 277 * at) + 0.2 * @sin(2 * std.math.pi * 659 * at)) * (0.4 + 0.6 * @exp(-6 * @mod(at, 0.5))) * (0.7 + 0.3 * @sin(at));
                    hand.in.values[0][0][f] = sig.both(x);
                }
                hand.in.voices = 1;
                hand.in.note_count = 0;
                hand.in.rewired = false;
                hand.in.asleep = 0;
                hand.in.pads = &@splat(null);
                hand.in.part_count = if (m.kind == .console) 6 else 0;
                for (0..hand.in.part_count) |k| {
                    hand.in.part_ids[k] = k + 1;
                    for (0..64) |f| hand.in.parts[k][f] = hand.in.values[0][0][f] * @as(sig.Pair, @splat(([6]f32{ 0.9, 0.8, 0.5, 0.35, 0.15, 0.25 })[k]));
                }
                m.process(&hand.in, &.{ .rate = 48000, .tempo = 120, .playing = true, .jump = b == 0, .position = @floatFromInt(b), .increment = 0, .frames = 64 }, 0, 64);
            }
        };
        ui.status = "";
        ui.draw(t.s);
        save(ui, "/tmp/symbiosis-pictures/" ++ r.name ++ ".raw");
    }
}
