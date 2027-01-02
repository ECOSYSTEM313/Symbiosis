//! Render the actual wide and 3U rack faces without relying on a palette key.
//! Use as zz_pictures.zig per tools/pictures/README.md.
const std = @import("std");
const Ui = @import("../ui.zig");
const Test = @import("tests.zig").Test;
const Module = @import("../../rack/module.zig");
const scale = @import("../screen.zig").scale;

test "80s FX panel pictures" {
    const alloc = std.testing.allocator;
    const Shot = struct { kind: Module.Kind, circuit: ?i32 = null, path: ?[]const u8 = null };
    for ([_]Shot{
        .{ .kind = .ecofx4 },                                              .{ .kind = .harmonize80 },                                     .{ .kind = .copper_air80 },                                      .{ .kind = .dusk_choir80 },
        .{ .kind = .cut_bloom80 },                                         .{ .kind = .reel_mist80 },                                     .{ .kind = .canal_loop80 },                                      .{ .kind = .glass_nave80 },
        .{ .kind = .horizon80 },                                           .{ .kind = .vesper80 },                                        .{ .kind = .chamber },                                           .{ .kind = .d1_pressure },
        .{ .kind = .lathe },                                               .{ .kind = .pulse_follow },                                    .{ .kind = .midi_scope },                                        .{ .kind = .send_return },
        .{ .kind = .mpe_bend },                                            .{ .kind = .delay },                                           .{ .kind = .transient },                                         .{ .kind = .fang_x },
        .{ .kind = .loop_loom },                                           .{ .kind = .spiral_d2 },                                       .{ .kind = .cinder_x },                                          .{ .kind = .velvet_sky80 },
        .{ .kind = .board_split },                                         .{ .kind = .board_return },                                    .{ .kind = .arc_flange80 },                                      .{ .kind = .boost701 },
        .{ .kind = .fuzz702 },                                             .{ .kind = .fuzz703 },                                         .{ .kind = .drive701 },                                          .{ .kind = .vibe701 },
        .{ .kind = .chorus701 },                                           .{ .kind = .tide_relay80 },                                    .{ .kind = .fuzz701 },                                           .{ .kind = .wah701 },
        .{ .kind = .preamp, .circuit = 10, .path = "preamp-three-stage" }, .{ .kind = .preamp, .circuit = 11, .path = "preamp-bipolar" }, .{ .kind = .preamp, .circuit = 12, .path = "preamp-tube-bias" },
    }) |shot| {
        const kind = shot.kind;
        const t = try Test.init();
        defer t.deinit();
        const ui = t.ui;
        ui.low = false;
        ui.side = false;
        ui.view = .rack;
        ui.screen.resize(1700, 1300);
        const m = try t.s.put(kind, 4, t.s.strip().module.id);
        if (shot.circuit) |i| {
            try std.testing.expect(m.setNamed("CIRCUIT", i));
            try std.testing.expect(m.setNamed("DRIVE DB", 90));
        }
        if (kind == .d1_pressure) {
            try std.testing.expect(m.setNamed("RATIO", 5));
            try std.testing.expect(m.setNamed("HARMONICS", 1));
            try std.testing.expect(m.setNamed("KEY HP", 1));
        }
        try t.s.engine.publish(&t.s.patch);
        for ([_]bool{ false, true }) |plate| {
            if (plate and @import("eighties.zig").forKind(kind) == null and @import("pedals.zig").forKind(kind) == null) continue;
            Ui.rack.mode(ui, t.s, .panels, plate);
            Ui.rack.reveal(ui, t.s, m.id);
            ui.draw(t.s);
            const b = Ui.rack.box(ui, m.id) orelse return error.MissingPanel;
            const g = &ui.screen;
            const w: usize = @intCast(b.w * scale);
            const h: usize = @intCast(Ui.rack.height(ui) * scale);
            const x: usize = @intCast(b.x * scale);
            const y: usize = @intCast(b.y * scale);
            try std.testing.expect(y + h <= g.rows and x + w <= g.columns);
            var header: [48]u8 = undefined;
            const pre = try std.fmt.bufPrint(&header, "P6\n{d} {d}\n255\n", .{ w, h });
            const ppm = try alloc.alloc(u8, pre.len + w * h * 3);
            defer alloc.free(ppm);
            @memcpy(ppm[0..pre.len], pre);
            var at = pre.len;
            for (y..y + h) |row| for (g.pixels[row * g.columns + x ..][0..w]) |pixel| {
                ppm[at..][0..3].* = .{ @truncate(pixel >> 16), @truncate(pixel >> 8), @truncate(pixel) };
                at += 3;
            };
            var buf: [256]u8 = undefined;
            const file = try std.fmt.bufPrint(&buf, "/tmp/symbiosis-pictures/{s}{s}.ppm", .{ shot.path orelse @tagName(kind), if (plate) "-3u" else "" });
            try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = file, .data = ppm });
        }
    }
}
