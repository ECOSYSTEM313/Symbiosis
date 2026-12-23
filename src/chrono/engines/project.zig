const std = @import("std");
const p = @import("presets.zig");
const h = @import("harmony/catalog.zig");
const m = @import("melody/catalog.zig");
const me = @import("melody/engine.zig");
const b = @import("bass/bass_patterns.zig");
const r = @import("rhythm/catalog.zig");
/// Versioned serializable settings with stable catalog identifiers.
pub const Project = struct {
    version: u16 = 1,
    preset: p.Preset = .dark_techno,
    axis: u4 = 2,
    fifth_index: i16 = 0,
    mirrored: bool = false,
    seed: u64 = 313,
    bpm: ?u16 = null,
    progression: ?h.ProgressionId = null,
    scale: ?h.ScaleId = null,
    strict_scale: ?bool = null,
    melody_id: ?[]const u8 = null,
    transform: ?me.Transform = null,
    bass: ?b.PatternId = null,
    rhythm: ?r.PatternId = null,
    kit_id: ?[]const u8 = null,
    answer_enabled: ?bool = null,
    drums_enabled: ?bool = null,
    pub fn settings(self: Project) !p.Settings {
        if (self.version != 1 or self.axis >= 12) return error.UnsupportedProject;
        var s = p.get(self.preset);
        s.navigation = .{ .axis = self.axis, .fifth_index = self.fifth_index, .mirrored = self.mirrored };
        s.seed = self.seed;
        if (self.bpm) |v| s.bpm = v;
        if (self.progression) |v| s.progression = v;
        if (self.scale) |v| s.scale_override = v;
        if (self.strict_scale) |v| s.strict_scale = v;
        if (self.transform) |v| s.melody_transform = v;
        if (self.bass) |v| s.bass = v;
        if (self.rhythm) |v| s.melody_rhythm = v;
        if (self.answer_enabled) |v| s.answer_enabled = v;
        if (self.drums_enabled) |v| s.drums_enabled = v;
        if (self.melody_id) |id| {
            var found = false;
            for (m.all) |item| {
                if (std.mem.eql(u8, id, item.id)) {
                    s.melody = item;
                    found = true;
                    break;
                }
            }
            if (!found) return error.UnknownMelody;
        }
        if (self.kit_id) |id| {
            var found = false;
            for (r.kits, 0..) |item, i| {
                if (std.mem.eql(u8, id, item.id)) {
                    s.drum_kit = i;
                    found = true;
                    break;
                }
            }
            if (!found) return error.UnknownKit;
        }
        return s;
    }
};
/// Worker only. Settings slices point at static catalogs rather than JSON.
pub fn parse(allocator: std.mem.Allocator, bytes: []const u8) !std.json.Parsed(Project) {
    return std.json.parseFromSlice(Project, allocator, bytes, .{});
}
