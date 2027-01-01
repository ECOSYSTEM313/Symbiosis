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

test "C2 Saturation reloads both fitted profiles and renders distinct rows" {
    const project = try Project.load(T.io, a, 48000, "CL1/C2 Saturation.symbiosis");
    defer project.destroy();
    const saved = try Project.write(a, project);
    defer a.free(saved);
    const n = 24000;
    const samples = try a.alloc(Pair, 3 * n);
    defer a.free(samples);
    for (0..3) |row| {
        const s = try Project.read(a, 48000, saved);
        defer s.destroy();
        const effect = try find(s, .c2_saturation);
        try T.expectEqual(646, effect.get(effect.settingIndex("POS START").?));
        try T.expectEqual(199, effect.get(effect.settingIndex("NEG KNEE").?));
        s.launchScene(row);
        const audio = samples[row * n ..][0..n];
        var i: usize = 0;
        while (i < n) : (i += 480) s.engine.render(audio[i..][0..480]);
        var energy: f32 = 0;
        for (audio) |v| energy += @reduce(.Add, v * v);
        try T.expect(energy > 0.01 and std.math.isFinite(energy));
        for (0..row) |prior| {
            var diff: f32 = 0;
            for (audio, samples[prior * n ..][0..n]) |v, w| diff += @reduce(.Add, (v - w) * (v - w));
            try T.expect(diff > 0.0001);
        }
    }
    var id = (try find(project, .c2_saturation)).id;
    for ([_][]const u8{ "C2 Transistor", "C2 Diode" }, 0..) |name, i| {
        const path = try std.fmt.allocPrint(a, "CL1/Presets/{s}.symbiosis-preset", .{name});
        defer a.free(path);
        const bytes = try Project.readText(T.io, a, path);
        defer a.free(bytes);
        id = try Project.takePreset(a, project, id, bytes);
        const m = project.patch.find(id).?;
        try T.expectEqual(@as(i32, @intCast(i)), m.get(m.settingIndex("CIRCUIT").?));
        try T.expectEqual(319, m.get(m.settingIndex("NEG START").?));
    }
}

test "C3 Dynamics retains the calibrated controls and the five rows change the sound" {
    const original = try Project.load(T.io, a, 48000, "CL1/C3 Dynamics.symbiosis");
    defer original.destroy();
    const preset = try Project.readText(T.io, a, "CL1/Presets/C3 Dynamics.symbiosis-preset");
    defer a.free(preset);
    const saved = try Project.write(a, original);
    defer a.free(saved);
    const frames = 24000;
    const baseline = try a.alloc(Pair, frames);
    defer a.free(baseline);
    for (0..5) |row| {
        const s = try Project.read(a, 48000, saved);
        defer s.destroy();
        const m = try find(s, .c3_dynamics);
        try T.expectEqual(59, m.get(m.settingIndex("MEMORY").?));
        s.launchScene(row);
        var energy: f64 = 0;
        var diff: f64 = 0;
        var i: usize = 0;
        while (i < frames) : (i += 480) {
            var block: [480]Pair = undefined;
            s.engine.render(&block);
            for (block, baseline[i..][0..480]) |v, *b| {
                energy += @reduce(.Add, v * v);
                if (row == 0) b.* = v else diff += @reduce(.Add, (v - b.*) * (v - b.*));
            }
        }
        try T.expect(std.math.isFinite(energy) and energy > 0.01);
        if (row != 0) try T.expect(diff > 0.000001);
    }
    const id = try Project.takePreset(a, original, (try find(original, .c3_dynamics)).id, preset);
    const m = original.patch.find(id).?;
    try T.expectEqual(83, m.get(m.settingIndex("SAG").?));
    try T.expectEqual(86, m.get(m.settingIndex("HEAT").?));
    try T.expectEqual(12, m.get(m.settingIndex("DRIVE DB").?));
}

test "A3 Motion Morph keeps legacy indices and each new control changes the held tone" {
    const sig = @import("../rack/signal.zig");
    const source = try Project.load(T.io, a, 48000, "CL1/A2 Motion.symbiosis");
    defer source.destroy();
    const legacy = try find(source, .cl1_morph);
    for ([_][]const u8{ "SCENE A", "SCENE B", "MORPH", "OPEN", "DRIVE", "BODY", "STRING", "LEVEL" }, 0..) |name, i| try T.expectEqual(i, legacy.settingIndex(name).?);
    const names = [_][]const u8{ "WAVE", "FM DEPTH", "WIDTH", "ROOM SEND" };
    for (names, [_]i32{ 0, 0, 50, 0 }) |name, v| try T.expectEqual(v, legacy.get(legacy.settingIndex(name).?));
    const reference = try a.alloc(Pair, 128 * sig.block);
    defer a.free(reference);
    for (0..5) |pass| {
        const m = try Module.create(a, .cl1_morph, 42, 48000);
        defer m.release();
        if (pass > 0) try T.expect(m.setNamed(names[pass - 1], 85));
        const input = try a.create(Module.Inputs);
        defer a.destroy(input);
        input.* = .{ .values = undefined, .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
        var notes = sig.Notes{};
        input.notes[0] = &notes;
        const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block };
        _ = notes.push(.{ .frame = 0, .lane = 0, .drum = false, .on = true, .pitch = 57, .velocity = 112 });
        var diff: f32 = 0;
        for (0..128) |i| {
            m.process(input, &ctx, 0, sig.block);
            notes.clear();
            for (m.out[0].audio.data[0], reference[i * sig.block ..][0..sig.block]) |p, *base| {
                if (pass == 0) base.* = p else diff += @reduce(.Add, @abs(p - base.*));
            }
        }
        if (pass > 0) try T.expect(std.math.isFinite(diff) and diff > 0.001);
    }
}

test "S5 Studio member gestures survive routing and the full rack recalls all controls" {
    const sig = @import("../rack/signal.zig");
    const source = try Project.load(T.io, a, 48000, "CL1/CL1 Morph.symbiosis");
    defer source.destroy();
    const m = try find(source, .cl1_morph);
    try T.expectEqual(268, m.params.len);
    try T.expect(m.setNamed("FINE PIPE", -11) and m.setNamed("FAN CENTS", 4));
    try T.expect(m.setNamed("WAVE 2", 31) and m.setNamed("DUAL CUTOFF", 44));
    try T.expect(m.setNamed("STEP 8", -60) and m.setNamed("VOWEL", 90));
    try T.expect(m.setNamed("BLOOM", 42) and m.setNamed("BIAS", -20));
    try T.expectEqual(63, m.settingIndex("TILT").?);
    try T.expect(m.setNamed("A H02", -60) and m.setNamed("B H04", 6) and m.setNamed("M1 TARGET", 3) and m.setNamed("M1 DEPTH", -50));
    try T.expect(m.setNamed("H7-10", -12) and m.setNamed("SUB", 33) and m.setNamed("B CENTS", -7));
    const bytes = try Project.write(a, source);
    defer a.free(bytes);
    const saved = try Project.read(a, 44100, bytes);
    defer saved.destroy();
    const reloaded = try find(saved, .cl1_morph);
    for (0..m.params.len) |i| try T.expectEqual(m.get(i), reloaded.get(i));
    const input = try a.create(Module.Inputs);
    defer a.destroy(input);
    input.* = .{ .values = undefined, .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
    var notes = sig.Notes{};
    input.notes[0] = &notes;
    const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block };
    for (1..3) |id| try T.expect(notes.push(.{ .frame = 3, .member = .{ .id = @intCast(id) }, .lane = 0, .drum = false, .on = true, .pitch = 57, .velocity = 105 }));
    try T.expect(notes.turn(.{ .frame = 7, .member = .{ .id = 1 }, .lane = 0, .number = 128, .value = 0.8 }));
    try T.expect(notes.turn(.{ .frame = 9, .member = .{ .id = 2, .range = 12 }, .lane = 0, .number = 129, .value = 0.5 }));
    try T.expect(notes.turn(.{ .frame = 11, .member = .{ .id = 2 }, .lane = 0, .number = 74, .value = 0.9 }));
    m.process(input, &ctx, 0, sig.block);
    const slots = &m.state.cl1_morph.engine.rack.slots;
    try T.expectEqual(@as(f32, 0), m.state.cl1_morph.engine.rack.master.eq[1]);
    try T.expectEqual(@as(f32, -0.5), m.state.cl1_morph.engine.bank.patch.extra[0].depth);
    try T.expectEqual(@as(f32, 0.8), slots[0].voice.pressure);
    try T.expectEqual(@as(f32, 0), slots[0].voice.bend);
    try T.expectEqual(@as(f32, 6), slots[1].voice.bend);
    try T.expect(slots[1].expr.slide > 0.7 and slots[0].expr.slide == 0);
    for (m.out[0].audio.data[0][0..3]) |v| try T.expectEqual(sig.both(0), v);
}

test "CL1 Signal Chain saves S5 C4 and D1 and loads the factory patches" {
    const s = try Project.load(T.io, a, 48000, "CL1/CL1 Signal Chain.symbiosis");
    defer s.destroy();
    _ = try find(s, .cl1_morph);
    const bytes = try Project.write(a, s);
    defer a.free(bytes);
    const other = try Project.read(a, 44100, bytes);
    defer other.destroy();
    for ([_]Module.Kind{ .c4_forge, .d1_pressure }) |kind| {
        const m = try find(s, kind);
        const restored = try find(other, kind);
        for (0..m.params.len) |i| try T.expectEqual(m.get(i), restored.get(i));
        var id = restored.id;
        const c4 = [_][]const u8{ "Soft Iron", "Valve Bloom", "Side Light", "Diode Punch", "Broken Glass" };
        const d1 = [_][]const u8{ "Soft Clamp", "Drum Snap", "Opto Hold", "Parallel Nuke", "Color Only", "Key Focus" };
        const names: []const []const u8 = if (kind == .c4_forge) &c4 else &d1;
        for (names) |name| {
            var buf: [128]u8 = undefined;
            const path = try std.fmt.bufPrint(&buf, "CL1/Presets/{s} {s}.symbiosis-preset", .{ if (kind == .c4_forge) "C4" else "D1", name });
            const text = try Project.readText(T.io, a, path);
            defer a.free(text);
            id = try Project.takePreset(a, other, id, text);
            try T.expectEqual(kind, other.patch.find(id).?.kind);
        }
    }
}

test "R Series loads all sixteen native module presets into the rack" {
    const s = try Project.load(T.io, a, 48000, "CL1/R Series.symbiosis");
    defer s.destroy();
    const names = [_][]const u8{ "SYSTEM-1", "System 100", "SH-1", "SH-2", "SH-5", "SH-101" };
    var count: usize = 0;
    for ([_]Module.Kind{ .r_vco, .r_vcf }) |kind| {
        var id = (try find(s, kind)).id;
        for (names, 0..) |name, index| {
            const dual = kind == .r_vco and index != 2 and index != 5;
            for (0..if (dual) @as(usize, 2) else 1) |part| {
                var buf: [128]u8 = undefined;
                const path = try std.fmt.bufPrint(&buf, "CL1/Presets/R {s} {s}{s}.symbiosis-preset", .{ if (kind == .r_vco) "VCO" else "VCF", name, if (part == 0) "" else " B" });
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
