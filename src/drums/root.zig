//! Thirteen drum synths behind one front.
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

pub const Kind = enum { vampyre, mutant_snare, dark_wizard, monster_clap, monster_hat, butterfly_snare, butterfly_fm, butterfly_fx, ton618, tree_of_life, water_temple, stone_temple, neutron_death };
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
    };
}
/// Brings the synths to about the same peak with the settings they start with.
/// The originals range from 0.14 to 1.
pub fn trim(kind: Kind) f32 {
    return switch (kind) {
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

    pub fn create(alloc: std.mem.Allocator, kind: Kind, rate: f64) !Synth {
        switch (kind) {
            inline else => |k| {
                const s = try alloc.create(Type(k));
                s.* = .{};
                s.prepare(rate);
                return @unionInit(Synth, @tagName(k), s);
            },
        }
    }
    pub fn destroy(synth: Synth, alloc: std.mem.Allocator) void {
        switch (synth) {
            inline else => |s| alloc.destroy(s),
        }
    }
    /// One value per control, as the knobs count.
    pub fn set(synth: Synth, values: []const i32) void {
        switch (synth) {
            inline else => |s| {
                var p = s.parameters;
                inline for (@TypeOf(s.*).controls, 0..) |c, i| {
                    const field = &@field(p, c.field);
                    if (c.index) |k| {
                        field[k] = scaled(values[i], c.per);
                    } else if (@TypeOf(field.*) == i32) {
                        field.* = values[i];
                    } else field.* = scaled(values[i], c.per);
                }
                s.setParameters(p);
            },
        }
    }
    /// `velocity` up to 1. The note picks a sound where a synth has several,
    /// and only the hi-hat has an open and a closed one.
    pub fn trigger(synth: Synth, velocity: f64, note: i32, open: bool) void {
        switch (synth) {
            .monster_hat => |s| s.trigger(open, velocity),
            inline .butterfly_snare, .butterfly_fm => |s| s.trigger(note, velocity),
            inline .water_temple, .stone_temple, .neutron_death => |s| s.trigger(velocity, note),
            inline else => |s| s.trigger(velocity),
        }
    }
    pub fn release(synth: Synth) void {
        switch (synth) {
            .water_temple => |s| s.release(),
            else => {},
        }
    }
    pub fn reset(synth: Synth) void {
        switch (synth) {
            inline else => |s| s.reset(),
        }
    }
    pub fn next(synth: Synth) [2]f64 {
        return switch (synth) {
            .monster_clap => |s| blk: {
                const x = s.next();
                break :blk .{ x.left, x.right };
            },
            inline .butterfly_snare, .butterfly_fm, .water_temple, .stone_temple => |s| s.next(),
            inline else => |s| @splat(s.next()),
        };
    }
    pub fn active(synth: Synth) bool {
        return switch (synth) {
            inline else => |s| s.isActive(),
        };
    }
};
fn scaled(value: i32, per: i32) f64 {
    return @as(f64, @floatFromInt(value)) / @as(f64, @floatFromInt(per));
}
test {
    _ = @import("math.zig");
    _ = @import("tests.zig");
}
