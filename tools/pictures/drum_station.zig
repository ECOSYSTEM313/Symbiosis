//! The same kit in the pad grid, the performance editor and the device strip.
//! Use as zz_pictures.zig per tools/pictures/README.md.
const std = @import("std");
const Ui = @import("../ui.zig");
const Test = @import("tests.zig").Test;
const Drum = @import("../../rack/drum.zig");
const Area = @import("style.zig").Area;
const scale = @import("../screen.zig").scale;

test "Drum Station picture" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    t.s.slot().?.clip.sequencer = false;
    t.s.setLength(32);
    try t.click(.{ .tab = .canyon });
    ui.screen.resize(1280, 800);
    const kit = Ui.notes.kitOf(t.s) orelse return error.NoDrumStation;
    const rack = t.s.patch.find(kit.id).?;
    try t.s.setPad(rack.id, 7, .wolf16);
    for ([_]@import("drums").Kind{ .relay_kick, .relay_snare, .relay_clap, .relay_metal, .relay_skin, .prism_16, .dust_hat, .pulsar_snare }, 16..) |kind, i| try t.s.setPad(rack.id, @intCast(i), kind);
    rack.chosen = 7;
    for ([_][]const u8{ "Drive", "High pass", "Punch" }, 0..) |effect, slot| {
        const value = for (Drum.fx_names, 0..) |name, i| {
            if (std.mem.eql(u8, name, effect)) break i;
        } else return error.MissingInsert;
        rack.set(Drum.insert(rack.chosen, slot), @intCast(value));
    }
    try t.click(.{ .canyon = .pads });
    for ([_]u8{ 64, 128 }) |pieces| _ = try t.spot(.{ .canyon = .{ .pieces = pieces } });
    _ = try t.spot(.{ .pad = .{ .id = rack.id, .index = 31 } });
    try save(ui, "drum-station", null);
    try t.click(.{ .canyon = .{ .touch = rack.id } });
    for ([_]u4{ 0, 3, 6, 10, 12 }) |step| try t.click(.{ .board = .{ .sequence = .{ .step = step } } });
    ui.draw(t.s);
    try save(ui, "drum-station-touch", null);
    ui.screen.resize(2048, 800);
    try t.click(.{ .canyon = .sound });
    ui.draw(t.s);
    for (ui.hits[0..ui.count]) |h| if (h.action == .title and h.action.title == rack.id) {
        try std.testing.expect(h.at.w >= Ui.panel.pads.w);
        return save(ui, "drum-station-strip", h.at);
    };
    return error.NoDeviceStrip;
}
fn save(ui: *Ui, comptime name: []const u8, clip: ?Area) !void {
    const g = &ui.screen;
    const bounds = clip orelse Area{ .x = 0, .y = 0, .w = g.w, .h = g.h };
    const w: usize = @intCast(bounds.w * scale);
    const h: usize = @intCast(bounds.h * scale);
    const x: usize = @intCast(bounds.x * scale);
    const y: usize = @intCast(bounds.y * scale);
    try std.testing.expect(x + w <= g.columns and y + h <= g.rows);
    var header: [48]u8 = undefined;
    const pre = try std.fmt.bufPrint(&header, "P6\n{d} {d}\n255\n", .{ w, h });
    const ppm = try std.testing.allocator.alloc(u8, pre.len + w * h * 3);
    defer std.testing.allocator.free(ppm);
    @memcpy(ppm[0..pre.len], pre);
    var at = pre.len;
    for (y..y + h) |row| for (g.pixels[row * g.columns + x ..][0..w]) |pixel| {
        ppm[at..][0..3].* = .{ @truncate(pixel >> 16), @truncate(pixel >> 8), @truncate(pixel) };
        at += 3;
    };
    try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = "/tmp/symbiosis-pictures/" ++ name ++ ".ppm", .data = ppm });
}
