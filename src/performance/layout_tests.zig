const std = @import("std");
const Session = @import("../app/session.zig");
const Project = @import("../app/project.zig");
const Compare = @import("../app/compare.zig");
const Module = @import("../rack/module.zig");
const Layout = @import("layout.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const text = std.testing.expectEqualStrings;

fn song() !*Session {
    const s = try Session.blank(alloc, 48000);
    errdefer s.destroy();
    s.out = try s.put(.out, 0, 0);
    _ = try s.addTrack(.midi);
    return s;
}

test "performance surface survives project, immutable draft, version comparison and trading" {
    var scratch = std.heap.ArenaAllocator.init(alloc);
    defer scratch.deinit();
    const a = scratch.allocator();
    const s = try song();
    defer s.destroy();
    const macro = try s.put(.macros, 0, s.strip().module.id);
    const before = try Project.write(a, s);
    try expect(std.mem.find(u8, before, "\"surface\"") == null);
    const prior = try Compare.read(a, try Project.sketch(a, s));
    s.surface = .{ .bubble = true, .x = 210, .y = 639, .bubble_bank = 2 };
    const b = &s.surface.banks[2];
    b.name = .from("Breakdown");
    b.slots[6] = .{ .name = .from("Air ↑"), .kind = .fader };
    try expect(b.slots[6].bind(s, macro.id, 7));
    try expect(b.slots[7].bind(s, s.strip().channel.id, 2));
    b.slots[7].kind = .button;
    s.surface.banks[3].slots[4].kind = .fader;
    const report = try Compare.compare(a, &prior, &try Compare.read(a, try Project.sketch(a, s)));
    try equal(1, report.lines.len);
    try text("Performance controls changed", report.lines[0].text);
    const edited = try Project.write(a, s);
    const exported = try @import("../app/luggage.zig").write(a, s, 1);
    try expect(std.mem.find(u8, exported, "\"surface\"") == null);
    var d = try Project.Draft.init(alloc, s);
    defer d.deinit();
    s.surface = .{};
    try text(before, try Project.write(a, s));
    try text(edited, try d.text(a));
    const loaded = try Project.read(alloc, 44100, edited);
    defer loaded.destroy();
    try text(edited, try Project.write(a, loaded));
    try s.trade(loaded);
    try expect(s.surface.bubble and s.surface.bubble_bank == 2 and s.surface.x == 210 and s.surface.y == 639);
    try text("Breakdown", b.name.text());
    try text("Air ↑", b.slots[6].name.text());
    try expect(b.slots[6].resolve(s).?.kind == .macros and b.slots[6].index == 7);
    try expect(b.slots[7].resolve(s) == s.strip().channel and b.slots[7].kind == .button);
    try expect(s.surface.banks[3].slots[4].kind == .fader);
    try expect(loaded.surface.same(&.{}));
}

test "performance surface keeps renewed knobs and follows a drum voice across pad swaps and reload" {
    const s = try song();
    defer s.destroy();
    const owner = s.strip().module.id;
    const rack = try s.putKit(0, owner);
    const pad = s.patch.onPad(rack.id, 1).?;
    const at = &s.surface.banks[0].slots[3];
    const m = try s.put(.macros, 0, owner);
    const macro = &s.surface.banks[0].slots[2];
    try expect(macro.bind(s, m.id, 0));
    try expect(at.bind(s, pad.id, 0));
    const renewed = try s.renew(m.id);
    try expect(macro.resolve(s) == renewed);
    try @import("../app/canyon.zig").swap(s, rack.id, 1, 4);
    try expect(at.resolve(s) == pad and pad.pad == 4);
    const saved = try Project.write(alloc, s);
    defer alloc.free(saved);
    const opened = try Project.read(alloc, 48000, saved);
    defer opened.destroy();
    const next = &opened.surface.banks[0].slots[3];
    const child = next.resolve(opened).?;
    try expect(child.kind == pad.kind and child.pad == 4 and child.parent != 0);
    try opened.setPad(child.parent, 4, null);
    try expect(next.id == 0 and next.resolve(opened) == null);
    s.drop(renewed.id);
    try expect(macro.id == 0 and macro.resolve(s) == null);
}

test "performance surface rejects invalid or unsafe controls without displacing a valid assignment, undo and redo" {
    const s = try song();
    defer s.destroy();
    const v = try s.put(.cv_out, 0, s.strip().module.id);
    const channel = s.strip().channel;
    try s.history.mark(s);
    const slot = &s.surface.banks[3].slots[7];
    try expect(slot.bind(s, channel.id, 0));
    try expect(!slot.bind(s, channel.id, 3)); // SOLO is a coordinated action
    try expect(!slot.bind(s, channel.id, 4)); // internal CUT
    try expect(!slot.bind(s, channel.id, 65536));
    try expect(!slot.bind(s, 0, 0));
    try expect(!slot.bind(s, v.id, 0));
    try expect(slot.resolve(s) == channel and slot.index == 0);
    try s.history.mark(s);
    try text("Performance controls", s.history.states.items[s.history.now].word);
    try expect(try s.history.undo(s));
    try expect(slot.id == 0);
    try expect(try s.history.redo(s));
    try expect(slot.resolve(s) == channel);
}

test "performance surface reads unavailable plug-in identities and refuses a reassigned knob" {
    const s = try song();
    defer s.destroy();
    const m = try s.put(.plugin, 0, s.strip().module.id);
    const p = m.state.plugin;
    const k = Module.Plugin.first_knob;
    try p.rest(&.{ .id = .{ .clap = .from("test-id") }, .name = .from("Test") }, &.aimed(&.{91}), "");
    const slot = &s.surface.banks[1].slots[1];
    try expect(!Layout.Slot.allowed(m, k + 1));
    try expect(!slot.bind(s, m.id, k + 1));
    try expect(slot.bind(s, m.id, k));
    try expect(s.moved(m, k));
    const saved = try Project.write(alloc, s);
    defer alloc.free(saved);
    const asleep = try Project.readAsleep(alloc, 48000, saved);
    defer asleep.destroy();
    const restored = &asleep.surface.banks[1].slots[1];
    const plugin = restored.resolve(asleep).?.state.plugin;
    try equal(91, restored.parameter.?);
    plugin.missed.knobs[0] = 111;
    try expect(restored.resolve(asleep) == null);
    // Saved while the knob points elsewhere, the control waits for it instead of forgetting it.
    const offline = try Project.write(alloc, asleep);
    defer alloc.free(offline);
    const again = try Project.readAsleep(alloc, 48000, offline);
    defer again.destroy();
    const waiting = &again.surface.banks[1].slots[1];
    try expect(waiting.id != 0 and waiting.index == k and waiting.resolve(again) == null);
    try equal(91, waiting.parameter.?);
    again.patch.find(waiting.id).?.state.plugin.missed.knobs[0] = 91;
    try expect(waiting.resolve(again) != null);
}

test "performance surface validates slot addressing and leaves dangling settings unmapped" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try song();
    defer s.destroy();
    var f = try Project.gather(a, s, 0, null);
    const missing = Project.File.Binding{ .slot = 0, .kind = .fader, .module = s.out.id, .setting = "LEVEL", .device = "filter" };
    f.surface = .{ .banks = &.{.{ .slots = &.{missing} }} };
    const read = try Project.read(alloc, 48000, try Project.textOf(a, a, &f, .whole));
    defer read.destroy();
    try expect(read.surface.banks[0].slots[0].id == 0);
    for ([_]Project.File.Surface{
        .{ .banks = &.{.{ .slots = &.{ missing, missing } }} },
        .{ .banks = &.{.{ .slots = &.{.{ .slot = 8 }} }} },
        .{ .banks = &.{ .{}, .{}, .{}, .{}, .{} } },
        .{ .x = 1001 },
        .{ .y = 1001 },
    }) |bad| {
        f.surface = bad;
        try std.testing.expectError(error.NotAProject, Project.read(alloc, 48000, try Project.textOf(a, a, &f, .whole)));
    }
}

test "performance surface demo opens all four banks, edits Steps and moves both Weight destinations" {
    const s = try Project.load(std.testing.io, alloc, 48000, "Docs/Controls.symbiosis");
    defer s.destroy();
    try expect(s.surface.bubble and s.surface.bubble_bank == 0);
    var steps = @import("steps.zig"){};
    try equal(0xffff, steps.view(s).valid);
    try equal(0, s.slot().?.clip.notes().len);
    try expect(!s.slot().?.clip.sequencer);
    steps.press(s, .{ .step = 0 });
    try equal(1, steps.view(s).bits);
    steps.press(s, .{ .step = 0 });
    try equal(0, s.slot().?.clip.notes().len);

    for (&s.surface.banks, 0..) |*bank, b| {
        try expect(bank.name.len != 0);
        for (&bank.slots, 0..) |*slot, i| {
            const m = slot.resolve(s) orelse return error.MissingControl;
            try expect(slot.name.len != 0 and s.patch.leader(m.id, slot.index) == null);
            if (b == 2) try equal(Layout.Kind.fader, slot.kind);
            if (b == 3) {
                try expect(m.kind == .macros and slot.index == i);
                var targets: usize = 0;
                for (s.patch.reins.items) |r| {
                    if (r.from == m.id and r.macro == i and r.low != r.high) targets += 1;
                }
                try expect(targets >= 2);
            }
        }
    }
    const weight = &s.surface.banks[0].slots[0];
    try text("Weight", weight.name.text());
    try equal(s.surface.banks[3].slots[0].id, weight.id);
    var out: [128]@import("../rack/signal.zig").Pair = undefined;
    @import("bindings.zig").set(s, weight, 127);
    s.engine.render(&out);
    var moved: usize = 0;
    for (s.patch.reins.items) |r| {
        if (r.from != weight.id or r.macro != weight.index) continue;
        const m = s.patch.find(r.to).?;
        try equal(s.open.strip, s.stripOf(m.id).?);
        try std.testing.expectApproxEqAbs(@as(f32, 80), m.heard(r.index), 0.001);
        moved += 1;
    }
    try equal(2, moved);
}
