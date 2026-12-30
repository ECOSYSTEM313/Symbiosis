//! Standalone instruments and sampler voices for DRUM CANYON.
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
pub const Cue = Wolf16.Cue;

pub const Kind = enum { vampyre, mutant_snare, dark_wizard, monster_clap, monster_hat, butterfly_snare, butterfly_fm, butterfly_fx, ton618, tree_of_life, water_temple, stone_temple, neutron_death, butterfly_nest, wolf16, bullfrog, comet, pine_cone, scorpion, dust_kick, dust_snare, dust_hat, pulsar_kick, pulsar_snare, drumskin, hammerhead, cowbird, razorbill, hailstone, starfall, taiga, gale, cinder, mantis, locust, coyote, boar };
pub const count = std.enums.values(Kind).len;

pub fn name(kind: Kind) []const u8 {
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
    };
}
/// What it sounds like, where the name does not say.
pub fn what(kind: Kind) []const u8 {
    return switch (kind) {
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
        .mutant_snare, .monster_clap, .monster_hat => "",
    };
}
/// Other words that somebody may look for.
pub fn words(kind: Kind) []const u8 {
    return switch (kind) {
        .vampyre => "bass drum bd",
        .monster_hat => "hi-hat hihat cymbal",
        .butterfly_nest => "606 kit percussion",
        .wolf16 => "sample simpler one-shot",
        .bullfrog => "physical modeling membrane tom timpani kettledrum snare conga tabla kick bass drum",
        .comet => "physical modeling cymbal crash ride gong tam-tam china plate metal hat",
        .pine_cone => "physical modeling maraca shaker cabasa tambourine sleigh bells guiro rain stick wind chimes percussion phisem",
        .scorpion => "additive percussion basimilus noise engineering partials fold kick tom metal cowbell zap electro laser",
        .dust_kick => "vintage simple bass drum bd analog drum machine",
        .dust_snare => "vintage simple analog drum machine noise sd",
        .dust_hat => "vintage simple analog drum machine hi-hat hihat cymbal closed open",
        .pulsar_kick => "bass drum bd fm frequency modulation chromatic tuned sub",
        .pulsar_snare => "fm frequency modulation chromatic tuned noise sd",
        .drumskin => "physical modeling drum skin tom snare wires shell acoustic kick bass drum simple",
        .hammerhead => "bass drum bd 808 909 bridged t triangle pitch hold analog drum machine modular",
        .cowbird => "cowbell rimshot rim shot snare shell bridged t 808 909 analog drum machine",
        .razorbill => "tzfm through zero linear fm wavefolder west coast percussion metal laser bongo clang industrial",
        .hailstone => "simmons sds tom electronic pad hexagon noise click tone 24 db synth drum",
        .starfall => "syndrum disco tom laser space ring modulation lfo synth drum zap pew",
        .taiga => "polivoks formanta uds soviet russian howl resonance slew drum",
        .gale => "noise fm elsita rmif soviet audio rate wind crackle drum",
        .cinder => "tube valve sag starved plate metasonix broken chaos distorted drum",
        .mantis => "ym2612 opl opz opn opm 4 operator op fm log sine genesis mega drive ladder dac 9 bit 12 bit drums",
        .locust => "opl ym3812 ym2413 rhythm mode hihat hi-hat cymbal snare phase bits metal",
        .coyote => "karplus strong dispersion allpass membrane physical modeling tom conga timbale plate bar",
        .boar => "basimilus additive six oscillators wavefolder infinifolder industrial percussion metal",
        else => "",
    };
}
/// For a pad.
pub fn short(kind: Kind) []const u8 {
    return switch (kind) {
        .vampyre => "VAMPYRE",
        .mutant_snare => "MUTANT",
        .dark_wizard => "WIZARD",
        .monster_clap => "CLAP",
        .monster_hat => "HAT",
        .butterfly_snare => "CHIP",
        .butterfly_fm => "FM",
        .butterfly_fx => "ARCADE",
        .ton618 => "TON 618",
        .tree_of_life => "TREE",
        .water_temple => "WATER",
        .stone_temple => "STONE",
        .neutron_death => "NEUTRON",
        .butterfly_nest => "NEST",
        .wolf16 => "WOLF 16",
        .bullfrog => "BULLFROG",
        .comet => "COMET",
        .pine_cone => "PINE",
        .scorpion => "SCORPION",
        .dust_kick => "D KICK",
        .dust_snare => "D SNARE",
        .dust_hat => "D HAT",
        .pulsar_kick => "P KICK",
        .pulsar_snare => "P SNARE",
        .drumskin => "DRUMSKIN",
        .hammerhead => "HAMMER",
        .cowbird => "COWBIRD",
        .razorbill => "RAZOR",
        .hailstone => "HAIL",
        .starfall => "STARFALL",
        .taiga => "TAIGA",
        .gale => "GALE",
        .cinder => "CINDER",
        .mantis => "MANTIS",
        .locust => "LOCUST",
        .coyote => "COYOTE",
        .boar => "BOAR",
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
        .comet => 0.7,
        .scorpion => 0.8,
        .dust_kick, .dust_snare, .dust_hat, .pulsar_kick, .pulsar_snare, .drumskin, .hammerhead, .cowbird, .razorbill, .hailstone, .starfall, .taiga, .gale, .cinder, .mantis, .locust => 1,
        .coyote => 1.6,
        .boar => 1,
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
            .electro_hi_hat, .electro_cymbal, .buchla_vactrol_bongo => 2.8,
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
}
