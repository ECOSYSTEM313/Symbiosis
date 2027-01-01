//! A delayed, non-interactive readout. Keep only stable IDs between frames.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Midi = @import("../midi.zig");
const voice = @import("../voice.zig");
const Module = @import("../../rack/module.zig");
const catalog = @import("../../instruments/poly/catalog.zig");
const style = @import("style.zig");
const Target = union(enum) { kind: Module.Kind, ready: voice.Ready, id: u32 };
fn target(ui: *const Ui, x: i32, y: i32) ?Target {
    if (x < 0 or y < 0 or ui.drag != .none or ui.map.on or ui.poly_editor != null) return null;
    const h = ui.over(x, y) orelse return null;
    switch (h.action) {
        .pick => |pick| if (pick == .item) switch (pick.item) {
            .kind => |k| if (catalog.get(k) != null) return .{ .kind = k },
            .ready => |k| if (Ui.Browser.instrumentGroup(k) == .poly or voice.programRole(k) != null) return .{ .ready = k },
            else => {},
        },
        .poly_edit => |a| if (a.op == .open) return .{ .id = a.id },
        .rack_open => |id| return .{ .id = id },
        else => {},
    }
    return null;
}
pub const Hover = struct {
    item: ?Target = null,
    x: i32 = 0,
    y: i32 = 0,
    since: u64 = 0,
    visible: bool = false,
    dirty: bool = false,
    pub fn move(self: *Hover, ui: *const Ui, x: i32, y: i32) void {
        const next = target(ui, x, y);
        if (std.meta.eql(self.item, next)) return;
        self.* = .{ .item = next, .x = x, .y = y, .since = Midi.now(), .dirty = self.visible or self.dirty };
    }
    pub fn tick(self: *Hover) bool {
        if (self.dirty) {
            self.dirty = false;
            return true;
        }
        if (self.item != null and !self.visible and Midi.now() -| self.since >= @as(u64, @intFromFloat(Midi.second() * 0.38))) {
            self.visible = true;
            return true;
        }
        return false;
    }
    pub fn draw(self: *const Hover, ui: *Ui, s: *const Session) void {
        if (!self.visible or !std.meta.eql(self.item, target(ui, self.x, self.y))) return;
        const item = self.item orelse return;
        var name: []const u8 = undefined;
        var card: catalog.Card = undefined;
        var number: [16]u8 = undefined;
        switch (item) {
            .kind => |k| {
                name = Module.describe(k).name;
                card = catalog.get(k) orelse return;
            },
            .id => |id| {
                const m = s.patch.find(id) orelse return;
                name = m.about.name;
                card = catalog.get(m.kind) orelse return;
            },
            .ready => |k| {
                const about = voice.about(k);
                name = about.name;
                card = .{ .voices = "Up to 8", .osc = "Rack voice", .roles = about.what, .notes = "The voice allocator sends pitch, gate and velocity to rack modules.", .accent = 0xf4b877 };
                if (catalog.design(k)) |d| {
                    card.osc = d[0];
                    card.notes = d[1];
                }
                for (about.patch.parts) |part| {
                    if (catalog.get(part.kind)) |info| {
                        card = info;
                        card.roles = about.what;
                    }
                    if (part.kind == .voices) card.voices = "8";
                    for (part.set) |v| if (std.mem.eql(u8, v[0], "VOICES") and v[1] > 0) {
                        card.voices = style.print(&number, "{d}", .{v[1]});
                    };
                }
            },
        }
        const g = &ui.screen;
        const w = 460;
        const h = 167;
        const right = if (item == .id) self.x + 16 else @max(self.x + 16, ui.areas().side.w + 5);
        const x = if (right + w + 4 <= g.w) right else @max(0, self.x - w - 16);
        const y = std.math.clamp(self.y - 16, 0, @max(0, g.h - h - 5));
        g.tint(x + 4, y + 5, w, h, 0, 105);
        g.rect(x, y, w, h, 0x191e26);
        g.frame(x, y, w, h, 0x525662);
        g.rect(x, y, 4, h, card.accent);
        g.text(.value, x + 17, y + 10, card.accent, style.fit(name, 36));
        g.text(.small, x + 332, y + 15, 0xe0d8c8, card.category);
        for ([_][]const u8{ "VOICES", "OSC ARCHITECTURE", "SUBTYPE" }, [_][]const u8{ card.voices, card.osc, card.roles }, 0..) |label, value, i| {
            const row = y + 42 + @as(i32, @intCast(i)) * 22;
            g.text(.small, x + 17, row, 0xa8b3c4, label);
            g.text(.body, x + 152, row - 2, 0xf4f1e4, style.fit(value, 39));
        }
        g.rect(x + 16, y + 109, w - 32, 1, 0x4e525e);
        g.text(.small, x + 17, y + 117, card.accent, "DESIGN NOTES");
        g.text(.small, x + 17, y + 137, 0xe1e4e8, card.notes);
    }
};
