//! Exercise the shipped CL1 projects and presets through the native rack.
const std = @import("std");
const Project = @import("project.zig");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Pair = @import("../rack/signal.zig").Pair;
const T = std.testing;
const a = T.allocator;

fn find(s: *Session, kind: Module.Kind) !*Module {
    for (s.patch.modules.items) |m| if (m.kind == kind) return m;
    return error.MissingModule;
}

fn checkStarter(comptime folder: []const u8, comptime name: []const u8, kind: Module.Kind, names: []const []const u8) !void {
    const root = "CL1/" ++ folder ++ "/";
    const original = try Project.load(T.io, a, 48000, root ++ "CL1 " ++ name ++ ".symbiosis");
    defer original.destroy();
    const saved = try Project.write(a, original);
    defer a.free(saved);
    const s = try Project.read(a, 44100, saved);
    defer s.destroy();
    _ = try find(s, .cl1_morph);
    var id = (try find(s, kind)).id;
    s.arm();
    try T.expect(s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 57, .velocity = 96 }));
    var block: [4096]Pair = undefined;
    s.engine.render(&block);
    var energy: f32 = 0;
    for (block) |sample| energy += @reduce(.Add, sample * sample);
    try T.expect(energy > 0.01 and std.math.isFinite(energy));

    for (names) |preset| {
        const path = try std.mem.concat(a, u8, &.{ root, "Presets/", preset, ".symbiosis-preset" });
        defer a.free(path);
        const contents = try Project.readText(T.io, a, path);
        defer a.free(contents);
        id = try Project.takePreset(a, s, id, contents);
        const m = s.patch.find(id).?;
        try T.expectEqual(kind, m.kind);
        const parsed = try std.json.parseFromSlice(struct { device: Project.File.Entry }, a, contents, .{ .ignore_unknown_fields = true });
        defer parsed.deinit();
        try T.expectEqual(m.params.len, parsed.value.device.settings.len);
        for (parsed.value.device.settings) |setting| {
            const k = m.settingIndex(setting.name) orelse return error.MissingControl;
            try T.expectEqual(setting.value, m.nearest(k));
        }
    }
}

test "CL1 Repeat and Memory reopen with Morph and accept every factory preset" {
    try checkStarter("Repeater", "Repeat", .cl1_repeat, &.{ "Accent Catch", "High Shards", "Bass Mirror", "Band Carousel", "Slow Glass", "Manual Grab" });
    try checkStarter("Memory", "Memory", .cl1_memory, &.{ "Three Clocks", "Accent Scatter", "Top Stitch", "Triplet Mirror", "Slow Motion", "Glass Orbit", "Manual Layers", "Low Anchor" });
}

test "CL1 three-row comparison plays dry, R1 and R2 from the same diagnostic input" {
    const frames = 48000;
    const audio = try a.alloc(Pair, 3 * frames);
    defer a.free(audio);
    for (0..3) |scene| {
        const s = try Project.load(T.io, a, 48000, "CL1/R1 and R2.symbiosis");
        defer s.destroy();
        const source = s.at(.{ .strip = 0, .scene = 0 }).?.body.sound.comp.first().?;
        try T.expect(source.frames.len >= 4 * 48000);
        for (0..3) |i| {
            const clip = &s.at(.{ .strip = i, .scene = i }).?.body.sound;
            try T.expectEqual(32, clip.steps);
            try T.expectEqual(source, clip.comp.first().?);
            try T.expectEqual(0, clip.comp.takes[0].from);
        }
        s.launchScene(scene);
        const result = audio[scene * frames ..][0..frames];
        var k: usize = 0;
        while (k < frames) : (k += 480) s.engine.render(result[k..][0..480]);
        var energy: f32 = 0;
        for (result) |v| energy += @reduce(.Add, v * v);
        try T.expect(std.math.isFinite(energy) and energy > 1);
        for (0..scene) |other| {
            var diff: f32 = 0;
            for (result, audio[other * frames ..][0..frames]) |x, y| diff += @reduce(.Add, (x - y) * (x - y));
            try T.expect(diff > 0.01);
        }
    }
}

test "C1 Circuit starter routes Morph through the IR3109 and recalls the exported profile" {
    const original = try Project.load(T.io, a, 48000, "CL1/Motion and Circuit.symbiosis");
    defer original.destroy();
    const saved = try Project.write(a, original);
    defer a.free(saved);
    const frames = 24000;
    const reference = try a.alloc(Pair, frames);
    defer a.free(reference);
    for ([_]usize{ 0, 3 }) |row| {
        const s = try Project.read(a, 44100, saved);
        defer s.destroy();
        const filter = try find(s, .ir3109);
        _ = try find(s, .cl1_morph);
        const k = filter.settingIndex("CHARACTER").?;
        try T.expectEqual(0, filter.get(k));
        try T.expectEqual(1250, filter.get(filter.settingIndex("CAP BP").?));
        try T.expectEqual(-937, filter.get(filter.settingIndex("DIV BP").?));
        s.launchScene(row);
        var energy: f32 = 0;
        var difference: f32 = 0;
        var i: usize = 0;
        while (i < frames) : (i += 480) {
            var block: [480]Pair = undefined;
            s.engine.render(&block);
            for (block, reference[i..][0..480]) |sample, *baseline| {
                energy += @reduce(.Add, sample * sample);
                if (row == 0) baseline.* = sample else difference += @reduce(.Add, (sample - baseline.*) * (sample - baseline.*));
            }
        }
        try T.expect(energy > 0 and std.math.isFinite(energy));
        if (row == 3) try T.expect(difference > 0.001);
    }
    const preset = try Project.readText(T.io, a, "CL1/Presets/C1.symbiosis-preset");
    defer a.free(preset);
    const id = try Project.takePreset(a, original, (try find(original, .ir3109)).id, preset);
    const m = original.patch.find(id).?;
    try T.expectEqual(100, m.get(m.settingIndex("CHARACTER").?));
    try T.expect(m.setNamed("SPREAD", 70) and m.setNamed("SEED", 65535));
    const changed = try Project.write(a, original);
    defer a.free(changed);
    const restored = try Project.read(a, 48000, changed);
    defer restored.destroy();
    const filter = try find(restored, .ir3109);
    try T.expectEqual(70, filter.get(filter.settingIndex("SPREAD").?));
    try T.expectEqual(65535, filter.get(filter.settingIndex("SEED").?));
}
