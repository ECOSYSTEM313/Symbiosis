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
};

const labels = blk: {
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
