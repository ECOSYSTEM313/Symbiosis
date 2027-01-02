//! Standalone instruments and sampler voices for Drum Station.
const std = @import("std");
pub const Control = @import("control.zig");
pub const Vampyre = @import("vampyre.zig");
pub const MutantSnare = @import("mutant_snare.zig");
pub const DarkWizard = @import("dark_wizard.zig");
pub const MonsterClap = @import("monster_clap.zig");
pub const MonsterHat = @import("monster_hat.zig");
pub const ButterflySnare = @import("butterfly_snare.zig");
pub const ButterflyFm = @import("butterfly_fm.zig");
pub const ButterflyFx = @import("butterfly_fx.zig");
pub const Ton618 = @import("ton618.zig");
pub const TreeOfLife = @import("tree_of_life.zig");
pub const WaterTemple = @import("water_temple.zig");
pub const StoneTemple = @import("stone_temple.zig");
pub const NeutronDeath = @import("neutron_death.zig");
pub const ButterflyNest = @import("butterfly_nest.zig");
pub const Wolf16 = @import("wolf16.zig");
pub const Bullfrog = @import("bullfrog.zig");
pub const Comet = @import("comet.zig");
pub const PineCone = @import("pine_cone.zig");
pub const Scorpion = @import("scorpion.zig");
const canyon = @import("canyon.zig");
pub const DustKick = canyon.DustKick;
pub const DustSnare = canyon.DustSnare;
pub const DustHat = canyon.DustHat;
pub const PulsarKick = canyon.PulsarKick;
pub const PulsarSnare = canyon.PulsarSnare;
pub const Drumskin = canyon.Drumskin;
pub const Hammerhead = @import("hammerhead.zig");
pub const Cowbird = @import("hammerhead.zig").Cowbird;
pub const Razorbill = @import("razorbill.zig");
pub const Hailstone = @import("pads.zig").Hailstone;
pub const Starfall = @import("pads.zig").Starfall;
pub const Taiga = @import("pads.zig").Taiga;
pub const Gale = @import("pads.zig").Gale;
pub const Cinder = @import("pads.zig").Cinder;
pub const Mantis = @import("mantis.zig");
pub const Locust = @import("mantis.zig").Locust;
pub const Coyote = @import("coyote.zig");
pub const Boar = @import("boar.zig");
pub const Prism16 = @import("prism_16.zig");
const relay = @import("relay.zig");
pub const RelayKick = relay.Kick;
pub const RelaySnare = relay.Snare;
pub const RelayClap = relay.Clap;
pub const RelayMetal = relay.Metal;
pub const RelaySkin = relay.Skin;
const pulse = @import("pulse.zig");
const array = @import("array.zig");
const foundry = @import("foundry.zig");
const macro = @import("macro.zig");
pub const Cue = Wolf16.Cue;

pub const Kind = enum { vampyre, mutant_snare, dark_wizard, monster_clap, monster_hat, butterfly_snare, butterfly_fm, butterfly_fx, ton618, tree_of_life, water_temple, stone_temple, neutron_death, butterfly_nest, wolf16, bullfrog, comet, pine_cone, scorpion, dust_kick, dust_snare, dust_hat, pulsar_kick, pulsar_snare, drumskin, hammerhead, cowbird, razorbill, hailstone, starfall, taiga, gale, cinder, mantis, locust, coyote, boar, prism_16, relay_kick, relay_snare, relay_clap, relay_metal, relay_skin, macro_kick, macro_snare, macro_hat, macro_bell, pulse_kick, pulse_snare, pulse_toms, pulse_clap, pulse_hat, pulse_cymbal, compact_kick, compact_snare, compact_low_tom, compact_high_tom, compact_closed, compact_open, compact_cymbal, box_kick, box_snare, box_rim, box_low_conga, box_high_conga, box_closed, box_open, box_cymbal, box_tamb, box_maraca, box_metal, valve_kick, valve_tom, valve_temple, valve_wood, valve_clave, valve_triangle, valve_maraca, valve_brush, valve_cymbal, pulse_lab, array_partials, array_stack, array_binary, array_morph, array_shell, array_wires, array_impact, array_hybrid, foundry_kick, foundry_snare, foundry_clap, foundry_hat, foundry_cymbal, foundry_tom };
pub const count = std.enums.values(Kind).len;

pub const titles = @import("names.zig");
pub const name = titles.name;
pub const short = titles.short;

// Keep the original source labels as searchable aliases only.
pub fn sourceName(kind: Kind) []const u8 {
    return switch (kind) {
        .vampyre => "Vampyre",
        .mutant_snare => "Mutant Snare",
        .dark_wizard => "Dark Wizard",
        .monster_clap => "Monster Clap",
        .monster_hat => "Monster Hat",
        .butterfly_snare => "Butterfly Snare",
        .butterfly_fm => "Butterfly FM",
        .butterfly_fx => "Butterfly FX",
        .ton618 => "TON 618",
        .tree_of_life => "Tree of Life",
        .water_temple => "Water Temple",
        .stone_temple => "Stone Temple",
        .neutron_death => "Neutron Death",
        .butterfly_nest => "Butterfly Nest",
        .wolf16 => "Wolf 16",
        .bullfrog => "Bullfrog",
        .comet => "Comet",
        .pine_cone => "Pine Cone",
        .scorpion => "Scorpion",
        .dust_kick => "Dust Kick",
        .dust_snare => "Dust Snare",
        .dust_hat => "Dust Hat",
        .pulsar_kick => "Pulsar Kick",
        .pulsar_snare => "Pulsar Snare",
        .drumskin => "Drumskin",
        .hammerhead => "Hammerhead",
        .cowbird => "Cowbird",
        .razorbill => "Razorbill",
        .hailstone => "Hailstone",
        .starfall => "Starfall",
        .taiga => "Taiga",
        .gale => "Gale",
        .cinder => "Cinder",
        .mantis => "Mantis",
        .locust => "Locust",
        .coyote => "Coyote",
        .boar => "Boar",
        .prism_16, .relay_kick, .relay_snare, .relay_clap, .relay_metal, .relay_skin, .macro_kick, .macro_snare, .macro_hat, .macro_bell, .pulse_kick, .pulse_snare, .pulse_toms, .pulse_clap, .pulse_hat, .pulse_cymbal, .compact_kick, .compact_snare, .compact_low_tom, .compact_high_tom, .compact_closed, .compact_open, .compact_cymbal, .box_kick, .box_snare, .box_rim, .box_low_conga, .box_high_conga, .box_closed, .box_open, .box_cymbal, .box_tamb, .box_maraca, .box_metal, .valve_kick, .valve_tom, .valve_temple, .valve_wood, .valve_clave, .valve_triangle, .valve_maraca, .valve_brush, .valve_cymbal, .pulse_lab, .array_partials, .array_stack, .array_binary, .array_morph, .array_shell, .array_wires, .array_impact, .array_hybrid, .foundry_kick, .foundry_snare, .foundry_clap, .foundry_hat, .foundry_cymbal, .foundry_tom => name(kind),
    };
}
/// What it sounds like, where the name does not say.
pub fn what(kind: Kind) []const u8 {
    return switch (kind) {
        .macro_kick => "Pitched body",
        .macro_snare => "Skin + wire",
        .macro_hat => "Metal + noise",
        .macro_bell => "Struck modes",
        .pulse_kick => "Pitch sweep",
        .pulse_snare => "Twin skin",
        .pulse_toms => "Tuned shell",
        .pulse_clap => "Burst train",
        .pulse_hat => "Metal clock",
        .pulse_cymbal => "Metal wash",
        .compact_kick => "RC pulse",
        .compact_snare => "RC pulse",
        .compact_low_tom => "RC pulse",
        .compact_high_tom => "RC pulse",
        .compact_closed => "RC pulse",
        .compact_open => "RC pulse",
        .compact_cymbal => "RC pulse",
        .box_kick => "Tone pairs",
        .box_snare => "Tone pairs",
        .box_rim => "Tone pairs",
        .box_low_conga => "Tone pairs",
        .box_high_conga => "Tone pairs",
        .box_closed => "Tone pairs",
        .box_open => "Tone pairs",
        .box_cymbal => "Tone pairs",
        .box_tamb => "Tone pairs",
        .box_maraca => "Tone pairs",
        .box_metal => "Tone pairs",
        .valve_kick => "Rotary contact",
        .valve_tom => "Rotary contact",
        .valve_temple => "Rotary contact",
        .valve_wood => "Rotary contact",
        .valve_clave => "Rotary contact",
        .valve_triangle => "Rotary contact",
        .valve_maraca => "Rotary contact",
        .valve_brush => "Rotary contact",
        .valve_cymbal => "Rotary contact",
        .pulse_lab => "Filter drum",
        .array_partials => "Eight modes",
        .array_stack => "Coupled FM",
        .array_binary => "Logic noise",
        .array_morph => "Wave morph",
        .array_shell => "Modal body",
        .array_wires => "Wire contact",
        .array_impact => "Driven body",
        .array_hybrid => "13 engines",
        .foundry_kick => "Ladder kick",
        .foundry_snare => "Coil and wires",
        .foundry_clap => "Diode bursts",
        .foundry_hat => "LPG metal",
        .foundry_cymbal => "Plate wash",
        .foundry_tom => "Folded FM",
        .vampyre => "Kick",
        .dark_wizard => "Snare",
        .butterfly_snare => "Chip drums",
        .butterfly_fm => "FM drums",
        .butterfly_fx => "Arcade effects",
        .ton618, .neutron_death => "Impacts",
        .tree_of_life => "Animal voices",
        .water_temple => "Water",
        .stone_temple => "Struck stone",
        .butterfly_nest => "28 drums",
        .wolf16 => "Sampler",
        .bullfrog => "Drum skin",
        .comet => "Cymbals, gongs",
        .pine_cone => "Shakers, bells",
        .scorpion => "Added tones",
        .dust_kick => "Analog kick",
        .dust_snare => "Analog snare",
        .dust_hat => "Metallic hat",
        .pulsar_kick => "Tuned FM kick",
        .pulsar_snare => "Tuned FM snare",
        .drumskin => "Acoustic drum",
        .hammerhead => "Three kicks",
        .cowbird => "Bell, rim, snare",
        .razorbill => "Folded FM drum",
        .hailstone => "Swept tom",
        .starfall => "Disco tom",
        .taiga => "Howling drum",
        .gale => "Windy tone",
        .cinder => "Starved tube drum",
        .mantis => "Chip FM drums",
        .locust => "Chip cymbals",
        .coyote => "Stiff looped skin",
        .boar => "Six-tone drum",
        .prism_16 => "Optical polyrhythms",
        .relay_kick => "Switched bridge kick",
        .relay_snare => "Two bridges and wire",
        .relay_clap => "Handclap, maraca",
        .relay_metal => "Hats, cymbal, bell",
        .relay_skin => "Tom, conga, rim, clave",
        .mutant_snare, .monster_clap, .monster_hat => "",
    };
}
/// Other words that somebody may look for.
pub fn words(kind: Kind) []const u8 {
    return switch (kind) {
        .macro_kick => "chameleon kick synth bass drum bd",
        .macro_snare => "chameleon snare sd",
        .macro_hat => "chameleon hi hat hi-hat hihat cymbal",
        .macro_bell => "chameleon bell bar plate resonator percussion",
        .pulse_kick => "bass drum punch click body",
        .pulse_snare => "wire noise snappy backbeat",
        .pulse_toms => "toms low mid high floor",
        .pulse_clap => "hand clap rim shot",
        .pulse_hat => "hihat hi hat closed open pedal",
        .pulse_cymbal => "ride crash bell cymbal",
        .compact_kick => "analog pocket kick",
        .compact_snare => "analog pocket snare",
        .compact_low_tom => "analog pocket low tom",
        .compact_high_tom => "analog pocket high tom",
        .compact_closed => "analog pocket closed hi hat hihat",
        .compact_open => "analog pocket open hi hat hihat",
        .compact_cymbal => "analog pocket cymbal",
        .box_kick => "rhythm transistor kick",
        .box_snare => "rhythm transistor snare",
        .box_rim => "rhythm transistor rim",
        .box_low_conga => "rhythm transistor low conga",
        .box_high_conga => "rhythm transistor high conga",
        .box_closed => "rhythm transistor closed hi hat hihat",
        .box_open => "rhythm transistor open hi hat hihat",
        .box_cymbal => "rhythm transistor cymbal",
        .box_tamb => "rhythm transistor tamb",
        .box_maraca => "rhythm transistor maraca",
        .box_metal => "rhythm transistor metal",
        .valve_kick => "tube wiper kick",
        .valve_tom => "tube wiper tom",
        .valve_temple => "tube wiper temple",
        .valve_wood => "tube wiper wood",
        .valve_clave => "tube wiper clave",
        .valve_triangle => "tube wiper triangle",
        .valve_maraca => "tube wiper maraca",
        .valve_brush => "tube wiper brush",
        .valve_cymbal => "tube wiper cymbal",
        .pulse_lab => "modular ladder ring percussion",
        .array_partials => "additive skin fold metal pitch drop",
        .array_stack => "ratio feedback operators drum",
        .array_binary => "digital hat bit noise clock cymbal",
        .array_morph => "shape drum fold drift",
        .array_shell => "membrane resonator plate tom",
        .array_wires => "snare threshold tension membrane",
        .array_impact => "bass drum analog kick beater drive",
        .array_hybrid => "rotate random string plate kick noise percussion",
        .foundry_kick => "fons filter analog bass drum",
        .foundry_snare => "resin mangrove tuned noise",
        .foundry_clap => "shale optical staggered clap",
        .foundry_hat => "pales lyrebird hihat hi hat",
        .foundry_cymbal => "driftwood icicle metal",
        .foundry_tom => "lyrebird pales fm shell",
        .vampyre => "bass drum bd",
        .monster_hat => "hi-hat hihat cymbal",
        .butterfly_nest => "analog compact drum kit percussion",
        .wolf16 => "sample one-shot",
        .bullfrog => "physical modeling membrane tom timpani kettledrum snare conga tabla kick bass drum",
        .comet => "physical modeling cymbal crash ride gong tam-tam china plate metal hat",
        .pine_cone => "physical modeling maraca shaker cabasa tambourine sleigh bells guiro rain stick wind chimes percussion phisem",
        .scorpion => "additive percussion partials fold kick tom metal cowbell zap electro laser",
        .dust_kick => "vintage simple bass drum bd analog drum machine",
        .dust_snare => "vintage simple analog drum machine noise sd",
        .dust_hat => "vintage simple analog drum machine hi-hat hihat cymbal closed open",
        .pulsar_kick => "bass drum bd fm frequency modulation chromatic tuned sub",
        .pulsar_snare => "fm frequency modulation chromatic tuned noise sd",
        .drumskin => "physical modeling drum skin tom snare wires shell acoustic kick bass drum simple",
        .hammerhead => "bass drum bd bridged t triangle pitch hold analog drum machine modular",
        .cowbird => "cowbell rimshot rim shot snare shell bridged t analog drum machine",
        .razorbill => "tzfm through zero linear fm wavefolder west coast percussion metal laser bongo clang industrial",
        .hailstone => "swept tom electronic pad hexagon noise click tone 24 db synth drum",
        .starfall => "disco tom laser space ring modulation lfo synth drum zap pew",
        .taiga => "programmable op amp howl resonance slew drum",
        .gale => "noise fm resonant audio rate wind crackle drum",
        .cinder => "tube valve sag starved plate broken chaos distorted drum",
        .mantis => "four operator 4 op fm log sine arcade console ladder dac 9 bit 12 bit drums",
        .locust => "chip rhythm mode hihat hi-hat cymbal snare phase bits metal",
        .coyote => "karplus strong dispersion allpass membrane physical modeling tom conga timbale plate bar",
        .boar => "additive six oscillators wavefolder foldback industrial percussion metal",
        .prism_16 => "optical percussion rhythm disc lamp harmonic organ polyrhythm syncopation",
        .relay_kick => "analog drum machine bass drum sub bd bridged t resonator pitch envelope",
        .relay_snare => "analog drum machine sd snare shell wire noise",
        .relay_clap => "analog drum machine clap hands burst maracas shaker",
        .relay_metal => "analog drum machine hi-hat hihat hi hat open closed cymbal crash cowbell",
        .relay_skin => "analog drum machine toms congas rimshot rim shot claves",
        else => "",
    };
}
/// Brings the synths to about the same peak with the settings they start with.
/// The originals range from 0.14 to 1, and the models of Butterfly Nest from
/// 0.02 to 1.8.
pub fn trim(synth: Synth) f32 {
    return switch (synth) {
        .vampyre => 5,
        .mutant_snare => 3.6,
        .dark_wizard => 2.2,
        .monster_clap, .butterfly_snare => 1,
        .monster_hat => 1.5,
        .butterfly_fm, .tree_of_life => 1.2,
        .butterfly_fx => 2.2,
        .ton618 => 0.85,
        .water_temple => 0.9,
        .stone_temple => 0.7,
        .neutron_death => 2,
        .wolf16 => 1,
        .bullfrog => 0.25,
        // The wash can build up on a second hit before the plate settles.
        .comet => 0.35,
        .scorpion => 0.8,
        .dust_kick, .dust_snare, .dust_hat, .pulsar_kick, .pulsar_snare, .drumskin, .hammerhead, .cowbird, .razorbill, .hailstone, .starfall, .taiga, .gale, .cinder, .mantis, .locust => 1,
        .coyote => 1.6,
        .prism_16 => 0.8,
        .boar, .relay_kick, .relay_snare, .relay_clap, .relay_metal, .relay_skin, .macro_kick, .macro_snare, .macro_hat, .macro_bell => 1,
        .pulse_kick, .pulse_snare, .pulse_toms, .pulse_clap, .pulse_hat, .pulse_cymbal, .compact_kick, .compact_snare, .compact_low_tom, .compact_high_tom, .compact_closed, .compact_open, .compact_cymbal, .box_kick, .box_snare, .box_rim, .box_low_conga, .box_high_conga, .box_closed, .box_open, .box_cymbal, .box_tamb, .box_maraca, .box_metal, .valve_kick, .valve_tom, .valve_temple, .valve_wood, .valve_clave, .valve_triangle, .valve_maraca, .valve_brush, .valve_cymbal, .pulse_lab, .array_partials, .array_stack, .array_binary, .array_morph, .array_shell, .array_wires, .array_impact, .array_hybrid, .foundry_kick, .foundry_snare, .foundry_clap, .foundry_hat, .foundry_cymbal, .foundry_tom => 0.85,
        .pine_cone => |s| switch (s.parameters.thing) {
            .maraca => 2.4,
            .shaker => 1.3,
            .cabasa, .rain => 0.8,
            .tambourine => 0.45,
            .sleigh, .chimes => 0.35,
            .guiro => 1.5,
        },
        .butterfly_nest => |s| switch (s.parameters.model) {
            .physical => 0.4,
            .analog_kick, .analog_snare, .analog_clap => 1.3,
            .karplus_strong, .analog_hi_hat, .analog_cymbal => 1.5,
            .electro_bass => 1.8,
            .electro_snare => 2.4,
            .electro_hi_hat, .electro_cymbal, .vactrol_bongo => 2.8,
            .la_bass => 3.5,
            .la_snare => 6,
            .la_hi_hat, .la_cymbal => 11,
            .detroit_kick, .detroit_snare, .detroit_hat, .detroit_clap, .detroit_tom, .detroit_ride => 2,
            else => 2.6,
        },
    };
}
pub fn controls(kind: Kind) []const Control {
    return switch (kind) {
        inline else => |k| &Type(k).controls,
    };
}
fn Type(comptime kind: Kind) type {
    return @typeInfo(@FieldType(Synth, @tagName(kind))).pointer.child;
}

/// A program may have only some of them, and says so in its root file. A plug-in for an MPC
/// does, so that it does not carry the others along.
fn here(comptime kind: Kind) bool {
    const root = @import("root");
    return !@hasDecl(root, "has") or root.has(@tagName(kind));
}
pub const Synth = union(Kind) {
    vampyre: *Vampyre,
    mutant_snare: *MutantSnare,
    dark_wizard: *DarkWizard,
    monster_clap: *MonsterClap,
    monster_hat: *MonsterHat,
    butterfly_snare: *ButterflySnare,
    butterfly_fm: *ButterflyFm,
    butterfly_fx: *ButterflyFx,
    ton618: *Ton618,
    tree_of_life: *TreeOfLife,
    water_temple: *WaterTemple,
    stone_temple: *StoneTemple,
    neutron_death: *NeutronDeath,
    butterfly_nest: *ButterflyNest,
    wolf16: *Wolf16,
    bullfrog: *Bullfrog,
    comet: *Comet,
    pine_cone: *PineCone,
    scorpion: *Scorpion,
    dust_kick: *DustKick,
    dust_snare: *DustSnare,
    dust_hat: *DustHat,
    pulsar_kick: *PulsarKick,
    pulsar_snare: *PulsarSnare,
    drumskin: *Drumskin,
    hammerhead: *Hammerhead,
    cowbird: *Cowbird,
    razorbill: *Razorbill,
    hailstone: *Hailstone,
    starfall: *Starfall,
    taiga: *Taiga,
    gale: *Gale,
    cinder: *Cinder,
    mantis: *Mantis,
    locust: *Locust,
    coyote: *Coyote,
    boar: *Boar,
    prism_16: *Prism16,
    relay_kick: *RelayKick,
    relay_snare: *RelaySnare,
    relay_clap: *RelayClap,
    relay_metal: *RelayMetal,
    relay_skin: *RelaySkin,
    macro_kick: *macro.Kick,
    macro_snare: *macro.Snare,
    macro_hat: *macro.Hat,
    macro_bell: *macro.Bell,
    pulse_kick: *pulse.Kick,
    pulse_snare: *pulse.Snare,
    pulse_toms: *pulse.Toms,
    pulse_clap: *pulse.Clap,
    pulse_hat: *pulse.Hat,
    pulse_cymbal: *pulse.Cymbal,
    compact_kick: *pulse.Vintage(.compact, .kick),
    compact_snare: *pulse.Vintage(.compact, .snare),
    compact_low_tom: *pulse.Vintage(.compact, .low_tom),
    compact_high_tom: *pulse.Vintage(.compact, .high_tom),
    compact_closed: *pulse.Vintage(.compact, .closed),
    compact_open: *pulse.Vintage(.compact, .open),
    compact_cymbal: *pulse.Vintage(.compact, .cymbal),
    box_kick: *pulse.Vintage(.box, .kick),
    box_snare: *pulse.Vintage(.box, .snare),
    box_rim: *pulse.Vintage(.box, .rim),
    box_low_conga: *pulse.Vintage(.box, .low_conga),
    box_high_conga: *pulse.Vintage(.box, .high_conga),
    box_closed: *pulse.Vintage(.box, .closed),
    box_open: *pulse.Vintage(.box, .open),
    box_cymbal: *pulse.Vintage(.box, .cymbal),
    box_tamb: *pulse.Vintage(.box, .tamb),
    box_maraca: *pulse.Vintage(.box, .maraca),
    box_metal: *pulse.Vintage(.box, .metal),
    valve_kick: *pulse.Vintage(.valve, .kick),
    valve_tom: *pulse.Vintage(.valve, .tom),
    valve_temple: *pulse.Vintage(.valve, .temple),
    valve_wood: *pulse.Vintage(.valve, .wood),
    valve_clave: *pulse.Vintage(.valve, .clave),
    valve_triangle: *pulse.Vintage(.valve, .triangle),
    valve_maraca: *pulse.Vintage(.valve, .maraca),
    valve_brush: *pulse.Vintage(.valve, .brush),
    valve_cymbal: *pulse.Vintage(.valve, .cymbal),
    pulse_lab: *pulse.Lab,
    array_partials: *array.Partials,
    array_stack: *array.Stack,
    array_binary: *array.Binary,
    array_morph: *array.Morph,
    array_shell: *array.Shell,
    array_wires: *array.Wires,
    array_impact: *array.Impact,
    array_hybrid: *array.Hybrid,
    foundry_kick: *foundry.Kick,
    foundry_snare: *foundry.Snare,
    foundry_clap: *foundry.Clap,
    foundry_hat: *foundry.Hat,
    foundry_cymbal: *foundry.Cymbal,
    foundry_tom: *foundry.Tom,

    pub fn create(alloc: std.mem.Allocator, kind: Kind, rate: f64) !Synth {
        switch (kind) {
            inline else => |k| {
                if (comptime !here(k)) return error.LeftOut;
                const s = try alloc.create(Type(k));
                s.* = .{};
                s.prepare(rate);
                return @unionInit(Synth, @tagName(k), s);
            },
        }
    }
    pub fn destroy(synth: Synth, alloc: std.mem.Allocator) void {
        switch (synth) {
            inline else => |s, tag| {
                if (comptime !here(tag)) unreachable;
                if (@hasDecl(@TypeOf(s.*), "deinit")) s.deinit();
                alloc.destroy(s);
            },
        }
    }
    /// One value per control, as the knobs count.
    pub fn set(synth: Synth, values: []const i32) void {
        @setEvalBranchQuota(5000);
        switch (synth) {
            inline else => |s, tag| {
                if (comptime !here(tag)) unreachable;
                var p = s.parameters;
                inline for (@TypeOf(s.*).controls, 0..) |c, i| {
                    const field = &@field(p, c.field);
                    if (@typeInfo(@TypeOf(field.*)) == .@"enum") {
                        field.* = @fromBackingInt(values[i]);
                    } else if (c.index) |k| {
                        field[k] = scaled(values[i], c.per);
                    } else if (@TypeOf(field.*) == i32) {
                        field.* = values[i];
                    } else field.* = @floatCast(scaled(values[i], c.per));
                }
                s.setParameters(p);
            },
        }
    }
    /// `velocity` up to 1. The note picks a sound where a synth has several,
    /// and only the hi-hat has an open and a closed one.
    pub fn trigger(synth: Synth, velocity: f64, note: i32, open: bool) void {
        switch (synth) {
            inline else => |s, tag| {
                if (comptime !here(tag)) unreachable;
                switch (tag) {
                    .monster_hat => s.trigger(open, velocity),
                    .butterfly_snare, .butterfly_fm => s.trigger(note, velocity),
                    .water_temple, .stone_temple, .neutron_death => s.trigger(velocity, note),
                    .butterfly_nest => s.trigger(@floatCast(velocity)),
                    else => s.trigger(velocity),
                }
            },
        }
    }
    /// Whether a voltage for the pitch reaches it, as an oscillator's does. Those that have
    /// come since the rack became a modular system all listen to one.
    pub fn tunes(comptime kind: Kind) bool {
        return @hasDecl(Type(kind), "tune");
    }
    /// Whether it can follow the keys of a melody as well. The older ones have no setting
    /// for that, and get none, because it would move the others.
    pub fn follows(kind: Kind) bool {
        return @backingInt(kind) >= @backingInt(Kind.hammerhead);
    }
    /// Octaves away from where its knobs have put it.
    pub fn tune(synth: Synth, octaves: f64) void {
        switch (synth) {
            inline else => |s, tag| if (comptime here(tag) and tunes(tag)) s.tune(octaves),
        }
    }
    pub fn release(synth: Synth) void {
        switch (synth) {
            inline .water_temple, .wolf16 => |s, tag| if (comptime here(tag)) s.release(),
            else => {},
        }
    }
    pub fn reset(synth: Synth) void {
        switch (synth) {
            inline else => |s, tag| if (comptime here(tag)) s.reset(),
        }
    }
    pub fn next(synth: Synth) [2]f64 {
        return switch (synth) {
            inline else => |s, tag| blk: {
                if (comptime !here(tag)) unreachable;
                const x = s.next();
                break :blk switch (tag) {
                    .monster_clap, .butterfly_nest => .{ x.left, x.right },
                    .butterfly_snare, .butterfly_fm, .water_temple, .stone_temple, .wolf16, .bullfrog, .comet, .pine_cone, .scorpion, .drumskin => x,
                    else => @splat(x),
                };
            },
        };
    }
    pub fn active(synth: Synth) bool {
        return switch (synth) {
            inline else => |s, tag| if (comptime here(tag)) s.isActive() else false,
        };
    }
};
fn scaled(value: i32, per: i32) f64 {
    return @as(f64, @floatFromInt(value)) / @as(f64, @floatFromInt(per));
}
test {
    _ = @import("math.zig");
    _ = @import("tests.zig");
    _ = @import("physical_tests.zig");
    _ = @import("canyon_tests.zig");
    _ = @import("strike.zig");
    _ = @import("circuit_tests.zig");
    _ = Prism16;
    _ = relay;
}

test {
    _ = pulse;
    _ = array;
    _ = foundry;
}
