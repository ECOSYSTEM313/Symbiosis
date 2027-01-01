//! A sound contains only the controls on the two standard Symbiosis panels.
//! Never deserialize routes, MIDI commands, arm states or automation from disk.
const std = @import("std");
const Pro = @import("pro800.zig");
const Widget = @import("widget.zig");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Shelf = @import("synth_library.zig");

pub const pages = [_][]const u8{ "TONE", "VCO", "ENV", "MOD", "PLAY", "WAVE", "SWITCH" };
// First seven bits are the firmware's link mask. The remaining groups are
// independent. Shared controls have one setting, separate from both layers.
pub const groups = [_][]const u8{ "AMP", "F ENV", "ENV 3", "ENV 4", "LFO 1", "LFO 2", "FILTER", "PITCH", "OTHER" };
fn group(index: usize) ?u4 {
    return switch (index) {
        0...3 => 0,
        4...7 => 1,
        26...29 => 2,
        30...33 => 3,
        17, 18 => 4,
        34, 35 => 5,
        9, 24 => 6,
        10...12 => 7,
        16, 19, 23 => 8,
        else => null,
    };
}
pub const Mask = struct {
    factory: u7 = 127,
    layers: [2]u9 = .{ 511, 511 },
    shared: bool = true,

    pub fn enabled(mask: Mask, layer: u1, index: u4, links: u7) bool {
        const bit = @as(u9, 1) << index;
        if (links & bit != 0) return mask.layers[0] & mask.layers[1] & bit != 0;
        return mask.layers[layer] & bit != 0;
    }
    pub fn full(mask: Mask, fw: Pro.Firmware) bool {
        return if (fw == .factory) mask.factory == 127 else mask.layers[0] == 511 and mask.layers[1] == 511 and mask.shared;
    }
};
fn interpolate(x: u14, y: u14, amount: u8) u14 {
    return @intCast((@as(u32, x) * (100 - amount) + @as(u32, y) * amount + 50) / 100);
}

pub const Sound = union(Pro.Firmware) {
    factory: [7][8]u14,
    klaine: Pro.Snapshot,

    pub fn fromTrack(s: *Session, p: *Module, fw: Pro.Firmware) !Sound {
        const d = try Pro.layout(s.engine.alloc, @intCast(p.get(0)), fw, p.state.pigeon.name);
        var room: [Session.longest]u32 = undefined;
        const ids = try Pro.check(s, p, &d, &room);
        // A DAW track cannot tell us the installed firmware or active links.
        var sound: Sound = switch (fw) {
            .factory => .{ .factory = @splat(@splat(0)) },
            .klaine => .{ .klaine = .{ .version = @splat(0), .links = 0, .knobs = @splat(@splat(0)) } },
        };
        for (ids, d.pages[0..d.count], 0..) |id, *page, i| {
            const m = s.patch.find(id) orelse return error.Gone;
            for (page.config.slots, 0..) |slot, j| {
                if (slot.mode == .off) continue;
                const v: u14 = @intCast(m.get(j));
                switch (sound) {
                    .factory => |*x| x[i][j] = v,
                    .klaine => |*x| {
                        const layer = slot.number >> 7;
                        const k = slot.number & 127;
                        if (layer != 2) x.knobs[0][k] = v;
                        if (layer != 1) x.knobs[1][k] = v;
                    },
                }
            }
        }
        return sound;
    }
    pub fn populate(sound: *const Sound, d: *Widget.Device) !void {
        if (!std.mem.eql(u8, d.name.text(), std.meta.activeTag(sound.*).title())) return error.InvalidWidget;
        switch (sound.*) {
            .factory => |*rows| {
                if (d.count != rows.len) return error.InvalidWidget;
                for (d.pages[0..d.count], rows) |*page, row| page.values = row;
            },
            .klaine => |*x| try x.populate(d),
        }
    }
    pub fn mix(bank: *const [2]?Sound, amount: u8, mask: Mask) ?Sound {
        if (amount == 0) return bank[0];
        const b = bank[1] orelse return null;
        if (amount == 100 and mask.full(std.meta.activeTag(b))) return b;
        var a = bank[0] orelse return null;
        if (amount > 100 or std.meta.activeTag(a) != std.meta.activeTag(b)) return null;
        switch (a) {
            .factory => |*rows| for (rows, b.factory, 0..) |*row, target, i| {
                if (mask.factory & (@as(u7, 1) << @intCast(i)) == 0) continue;
                for (row, target, 0..) |*x, y, j| {
                    // Switches, key tracking and LFO wave are stepped.
                    const stepped = switch (i) {
                        0 => j >= 6,
                        1 => j == 7,
                        2 => false,
                        3 => j == 4,
                        4 => j >= 6,
                        else => true,
                    };
                    x.* = if (!stepped) interpolate(x.*, y, amount) else if (amount < 50) x.* else y;
                }
            },
            .klaine => |*x| {
                if (x.links != b.klaine.links or !std.meta.eql(x.version, b.klaine.version)) return null;
                for (&x.knobs, b.klaine.knobs, 0..) |*layer, target, l| {
                    for (layer, target, 0..) |*v, y, k| {
                        if (k == 20) continue;
                        const enabled = if (group(k)) |g| mask.enabled(@intCast(l), g, x.links) else mask.shared;
                        if (enabled) v.* = interpolate(v.*, y, amount);
                    }
                }
            },
        }
        return a;
    }
};

// Keep both on-disk PRO formats and the original tagged union intact.
const File = struct {
    symbiosis_pro800: u8,
    sound: Sound,

    pub fn from(sound: Sound) File {
        return .{ .symbiosis_pro800 = 1, .sound = sound };
    }
    pub fn company(_: Pro.Firmware) []const u8 {
        return "Behringer";
    }
    pub fn model(file: *const File) Pro.Firmware {
        return std.meta.activeTag(file.sound);
    }
    pub fn valid(file: *const File) bool {
        return file.symbiosis_pro800 == 1 and (file.sound != .klaine or file.sound.klaine.valid());
    }
};

const Files = Shelf.WithFile(Pro.Firmware, Sound, ".pro800.json", File);
pub const Library = Files.Library;
pub const save = Files.save;
pub const load = Files.load;
