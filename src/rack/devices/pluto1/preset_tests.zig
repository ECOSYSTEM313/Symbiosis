const std = @import("std");
const Project = @import("../../../app/project.zig");
const Session = @import("../../../app/session.zig");
const Module = @import("../../module.zig");
const T = std.testing;
const a = T.allocator;

fn find(s: *Session, kind: Module.Kind) !*Module {
    for (s.patch.modules.items) |m| if (m.kind == kind) return m;
    return error.MissingModule;
}

test "Pluto1 loads all sixteen native module presets into the rack" {
    const s = try Project.load(T.io, a, 48000, "Rack/Pluto1/Pluto1.symbiosis");
    defer s.destroy();
    const names = [_][]const u8{ "Glass", "Wire", "Reed", "Weight", "Ember", "Flick" };
    var count: usize = 0;
    for ([_]Module.Kind{ .pluto1_vco, .pluto1_vcf }) |kind| {
        var id = (try find(s, kind)).id;
        for (names, 0..) |name, index| {
            const dual = kind == .pluto1_vco and index != 2 and index != 5;
            for (0..if (dual) @as(usize, 2) else 1) |part| {
                var buf: [128]u8 = undefined;
                const path = try std.fmt.bufPrint(&buf, "Rack/Pluto1/Presets/Pluto1 {s} {s}{s}.symbiosis-preset", .{ if (kind == .pluto1_vco) "VCO" else "VCF", name, if (part == 0) "" else " B" });
                const text = try Project.readText(T.io, a, path);
                defer a.free(text);
                id = try Project.takePreset(a, s, id, text);
                const loaded = s.patch.find(id).?;
                try T.expectEqual(kind, loaded.kind);
                try T.expectEqual(@as(i32, @intCast(index)), loaded.get(0));
                count += 1;
            }
        }
    }
    try T.expectEqual(16, count);
}
