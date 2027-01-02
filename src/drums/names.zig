//! One name per drum voice, in the order shown in the browser.
const std = @import("std");
const drums = @import("root.zig");
const Kind = drums.Kind;
const Entry = struct { kind: Kind, name: []const u8, short: []const u8 };

pub const voices = [_]Entry{
    .{ .kind = .dust_kick, .name = "Analog Kick X1", .short = "KICK X1" },
    .{ .kind = .relay_kick, .name = "Analog Kick X2", .short = "KICK X2" },
    .{ .kind = .vampyre, .name = "LPG Kick X1", .short = "LPG KICK" },
    .{ .kind = .hammerhead, .name = "Kick Trio X1", .short = "KICK 3" },
    .{ .kind = .pulsar_kick, .name = "FM Kick E1", .short = "KICK E1" },
    .{ .kind = .dust_snare, .name = "Analog Snare X1", .short = "SNARE X1" },
    .{ .kind = .relay_snare, .name = "Analog Snare X2", .short = "SNARE X2" },
    .{ .kind = .dark_wizard, .name = "Analog Snare X3", .short = "SNARE X3" },
    .{ .kind = .mutant_snare, .name = "Skin Snare P1", .short = "SNARE P1" },
    .{ .kind = .pulsar_snare, .name = "FM Snare E1", .short = "SNARE E1" },
    .{ .kind = .monster_clap, .name = "Analog Clap X1", .short = "CLAP X1" },
    .{ .kind = .relay_clap, .name = "Analog Clap X2", .short = "CLAP X2" },
    .{ .kind = .dust_hat, .name = "Analog Hat X1", .short = "HAT X1" },
    .{ .kind = .monster_hat, .name = "Analog Hat X2", .short = "HAT X2" },
    .{ .kind = .relay_metal, .name = "Analog Metal X1", .short = "METAL X1" },
    .{ .kind = .cowbird, .name = "Bell Rim X1", .short = "BELL RIM" },
    .{ .kind = .relay_skin, .name = "Analog Toms X1", .short = "TOMS X1" },
    .{ .kind = .hailstone, .name = "Sweep Tom X1", .short = "TOM X1" },
    .{ .kind = .starfall, .name = "Disco Tom X2", .short = "TOM X2" },
    .{ .kind = .drumskin, .name = "Skin Drum P1", .short = "SKIN P1" },
    .{ .kind = .bullfrog, .name = "Membrane P2", .short = "SKIN P2" },
    .{ .kind = .coyote, .name = "String Drum P3", .short = "SKIN P3" },
    .{ .kind = .comet, .name = "Cymbal Gong P1", .short = "GONG P1" },
    .{ .kind = .pine_cone, .name = "Shaker P1", .short = "SHAKE P1" },
    .{ .kind = .stone_temple, .name = "Stone P1", .short = "STONE P1" },
    .{ .kind = .water_temple, .name = "Water P1", .short = "WATER P1" },
    .{ .kind = .tree_of_life, .name = "Animal FX E1", .short = "ANIMAL" },
    .{ .kind = .prism_16, .name = "Optical Perc E1", .short = "OPTICAL" },
    .{ .kind = .scorpion, .name = "Additive E1", .short = "ADDITIVE" },
    .{ .kind = .razorbill, .name = "Fold FM E1", .short = "FOLD FM" },
    .{ .kind = .butterfly_snare, .name = "Chip Drum E1", .short = "CHIP E1" },
    .{ .kind = .butterfly_fm, .name = "FM Drum E2", .short = "FM E2" },
    .{ .kind = .mantis, .name = "Chip FM E3", .short = "CHIP FM" },
    .{ .kind = .locust, .name = "Chip Metal E1", .short = "CHIP HAT" },
    .{ .kind = .butterfly_fx, .name = "Arcade FX E1", .short = "ARCADE" },
    .{ .kind = .butterfly_nest, .name = "Drum Bank E1", .short = "BANK E1" },
    .{ .kind = .taiga, .name = "Resonant X1", .short = "RESO X1" },
    .{ .kind = .gale, .name = "Noise Drum X1", .short = "NOISE X1" },
    .{ .kind = .cinder, .name = "Tube Drum X1", .short = "TUBE X1" },
    .{ .kind = .boar, .name = "Metal Fold X2", .short = "FOLD X2" },
    .{ .kind = .ton618, .name = "Impact E1", .short = "IMPACT 1" },
    .{ .kind = .neutron_death, .name = "Impact E2", .short = "IMPACT 2" },
    .{ .kind = .macro_kick, .name = "Macro Kick E1", .short = "M KICK" },
    .{ .kind = .macro_snare, .name = "Macro Snare E1", .short = "M SNARE" },
    .{ .kind = .macro_hat, .name = "Macro Hat E1", .short = "M HAT" },
    .{ .kind = .macro_bell, .name = "Modal Bell P1", .short = "M BELL" },
    .{ .kind = .pulse_kick, .name = "Hybrid Kick X1", .short = "H KICK" },
    .{ .kind = .pulse_snare, .name = "Hybrid Snare X1", .short = "H SNARE" },
    .{ .kind = .pulse_toms, .name = "Hybrid Tom X1", .short = "H TOM" },
    .{ .kind = .pulse_clap, .name = "Hybrid Clap X1", .short = "H CLAP" },
    .{ .kind = .pulse_hat, .name = "Hybrid Hat X1", .short = "H HAT" },
    .{ .kind = .pulse_cymbal, .name = "Hybrid Ride X1", .short = "H RIDE" },
    .{ .kind = .compact_kick, .name = "Pocket Kick X1", .short = "C KICK" },
    .{ .kind = .compact_snare, .name = "Pocket Snare X1", .short = "C SNARE" },
    .{ .kind = .compact_low_tom, .name = "Pocket Lo Tom X1", .short = "C LO TOM" },
    .{ .kind = .compact_high_tom, .name = "Pocket Hi Tom X1", .short = "C HI TOM" },
    .{ .kind = .compact_closed, .name = "Pocket Hat X1", .short = "C HAT" },
    .{ .kind = .compact_open, .name = "Pocket Open Hat", .short = "C OPEN" },
    .{ .kind = .compact_cymbal, .name = "Pocket Cymbal X1", .short = "C CYMBAL" },
    .{ .kind = .box_kick, .name = "Box Kick X1", .short = "B KICK" },
    .{ .kind = .box_snare, .name = "Box Snare X1", .short = "B SNARE" },
    .{ .kind = .box_rim, .name = "Box Rim X1", .short = "B RIM" },
    .{ .kind = .box_low_conga, .name = "Box Lo Conga X1", .short = "B LO CON" },
    .{ .kind = .box_high_conga, .name = "Box Hi Conga X1", .short = "B HI CON" },
    .{ .kind = .box_closed, .name = "Box Hat X1", .short = "B HAT" },
    .{ .kind = .box_open, .name = "Box Open Hat", .short = "B OPEN" },
    .{ .kind = .box_cymbal, .name = "Box Cymbal X1", .short = "B CYMBAL" },
    .{ .kind = .box_tamb, .name = "Box Tamb X1", .short = "B TAMB" },
    .{ .kind = .box_maraca, .name = "Box Maraca X1", .short = "B MARACA" },
    .{ .kind = .box_metal, .name = "Box Metal X1", .short = "B METAL" },
    .{ .kind = .valve_kick, .name = "Valve Kick X1", .short = "V KICK" },
    .{ .kind = .valve_tom, .name = "Valve Tom X1", .short = "V TOM" },
    .{ .kind = .valve_temple, .name = "Valve Temple X1", .short = "V TEMPLE" },
    .{ .kind = .valve_wood, .name = "Valve Wood X1", .short = "V WOOD" },
    .{ .kind = .valve_clave, .name = "Valve Clave X1", .short = "V CLAVE" },
    .{ .kind = .valve_triangle, .name = "Valve Tri X1", .short = "V TRI" },
    .{ .kind = .valve_maraca, .name = "Valve Maraca X1", .short = "V MARACA" },
    .{ .kind = .valve_brush, .name = "Valve Brush X1", .short = "V BRUSH" },
    .{ .kind = .valve_cymbal, .name = "Valve Cymbal X1", .short = "V CYMBAL" },
    .{ .kind = .pulse_lab, .name = "Mod Perc X1", .short = "MOD PERC" },
    .{ .kind = .array_partials, .name = "Partial Drum E2", .short = "PARTIALS" },
    .{ .kind = .array_stack, .name = "Stack FM E1", .short = "STACK FM" },
    .{ .kind = .array_binary, .name = "Binary Hat E1", .short = "BIT HAT" },
    .{ .kind = .array_morph, .name = "Morph Drum E1", .short = "MORPH E1" },
    .{ .kind = .array_shell, .name = "Shell Lab P1", .short = "SHELL P1" },
    .{ .kind = .array_wires, .name = "Wire Snare P2", .short = "WIRE P2" },
    .{ .kind = .array_impact, .name = "Strike Kick X1", .short = "STRIKE" },
    .{ .kind = .array_hybrid, .name = "Hybrid Drum E1", .short = "HYBRID" },
    .{ .kind = .foundry_kick, .name = "Fons Kick", .short = "Fons BD" },
    .{ .kind = .foundry_snare, .name = "Resin Snare", .short = "Resin SD" },
    .{ .kind = .foundry_clap, .name = "Shale Clap", .short = "Shale CP" },
    .{ .kind = .foundry_hat, .name = "Pales Hat", .short = "Pales HH" },
    .{ .kind = .foundry_cymbal, .name = "Driftwood Cymbal", .short = "Drift CY" },
    .{ .kind = .foundry_tom, .name = "Lyrebird Tom", .short = "Lyre Tom" },
};

const labels = blk: {
    @setEvalBranchQuota(5000);
    var map = std.enums.EnumArray(Kind, Entry).initUndefined();
    var seen: std.EnumSet(Kind) = .empty;
    for (voices) |voice| {
        if (voice.kind == .wolf16 or seen.contains(voice.kind)) @compileError("Duplicate drum");
        seen.insert(voice.kind);
        map.set(voice.kind, voice);
    }
    if (voices.len + 1 != drums.count) @compileError("Give each drum a browser name");
    map.set(.wolf16, .{ .kind = .wolf16, .name = "Wolf 16", .short = "WOLF 16" });
    break :blk map;
};

pub fn name(kind: Kind) []const u8 {
    return labels.get(kind).name;
}

pub fn short(kind: Kind) []const u8 {
    return labels.get(kind).short;
}

test "drum synth names fit the browser and distinct eight-character pad labels" {
    for (voices, 0..) |voice, i| {
        try std.testing.expect(voice.name.len <= 16 and voice.short.len <= 8);
        for (voices[0..i]) |other| {
            try std.testing.expect(!std.ascii.eqlIgnoreCase(voice.name, other.name));
            try std.testing.expect(!std.ascii.eqlIgnoreCase(voice.short, other.short));
        }
    }
}
