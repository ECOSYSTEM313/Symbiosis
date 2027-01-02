//! Capture the full Drum Station pad grid with a Wolf 16 voice and its insert chain.
//! Use as zz_pictures.zig per tools/pictures/README.md.
const std = @import("std");
const Ui = @import("../ui.zig");
const Test = @import("tests.zig").Test;
const Drum = @import("../../rack/drum.zig");

test "Drum Station picture" {
    const t = try Test.init();
    defer t.deinit();
    t.s.slot().?.clip.sequencer = false;
    t.s.setLength(19);
    try t.click(.{ .tab = .canyon });
    t.ui.screen.resize(1280, 800);
    const kit = Ui.notes.kitOf(t.s) orelse return error.NoDrumStation;
    const rack = t.s.patch.find(kit.id).?;
    try t.s.setPad(rack.id, 7, .wolf16);
    rack.chosen = 7;
    for ([_][]const u8{ "Drive", "High pass", "Punch" }, 0..) |effect, slot| {
        const value = for (Drum.fx_names, 0..) |name, i| {
            if (std.mem.eql(u8, name, effect)) break i;
        } else return error.MissingInsert;
        rack.set(Drum.insert(rack.chosen, slot), @intCast(value));
    }
    try t.click(.{ .canyon = .pads });
    for ([_]u8{ 64, 128 }) |pieces| _ = try t.spot(.{ .canyon = .{ .pieces = pieces } });
    t.ui.draw(t.s);

    const screen = &t.ui.screen;
    var header: [48]u8 = undefined;
    const pre = try std.fmt.bufPrint(&header, "P6\n{d} {d}\n255\n", .{ screen.columns, screen.rows });
    const pixels = screen.pixels[0 .. screen.columns * screen.rows];
    const ppm = try std.testing.allocator.alloc(u8, pre.len + pixels.len * 3);
    defer std.testing.allocator.free(ppm);
    @memcpy(ppm[0..pre.len], pre);
    for (pixels, 0..) |pixel, i| ppm[pre.len + i * 3 ..][0..3].* = .{ @truncate(pixel >> 16), @truncate(pixel >> 8), @truncate(pixel) };
    try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = "/tmp/symbiosis-pictures/drum-station.ppm", .data = ppm });
}
