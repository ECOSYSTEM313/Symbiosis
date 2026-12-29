const std = @import("std");
const theory = @import("theory");
const Ui = @import("../ui.zig");
const Test = @import("tests.zig").Test;
const Project = @import("../project.zig");
const Harmony = theory.Harmony;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const alloc = std.testing.allocator;

fn setup() !Test {
    const t = try Test.init();
    errdefer t.deinit();
    t.ui.screen.resize(1280, 800);
    t.s.show(.{ .strip = 0, .scene = 3 });
    t.s.pickLane(0);
    try t.click(.{ .tab = .chords });
    return t;
}

test "chord strip has fine entry, true right edge resize and exact copy including inversions" {
    const t = try setup();
    defer t.deinit();
    const s = t.s;
    const h = &s.chords;
    try t.click(.{ .chords = .{ .grid = -1 } });
    try equal(120, t.ui.chords.gridTicks());
    Ui.Chords.typed(t.ui, s, "C3");
    Ui.Chords.typed(t.ui, s, "Dm7");
    try equal(240, h.long);
    try equal(120, h.steps[1].at);
    const tip = try t.spot(.{ .chords = .{ .tail = 1 } });
    const prev = try t.spot(.{ .chords = .{ .tail = 0 } });
    try expect(t.ui.hover(tip[0], tip[1]));
    t.drag(tip, .{ 2 * tip[0] - prev[0], tip[1] });
    try equal(360, h.long);
    try equal(120, h.steps[1].at);
    try t.click(.{ .chords = .{ .duration = -1 } });
    try equal(240, h.long);
    try t.click(.{ .chords = .{ .invert = 1 } });
    try equal(5, h.steps[1].chord.bass.?);
    try t.click(.{ .chords = .duplicate });
    try equal(360, h.long);
    try equal(h.steps[1].chord, h.steps[2].chord);
    try equal(240, t.ui.chords.at);
    t.ui.command(s, .undo);
    try equal(240, h.long);
    t.ui.command(s, .duplicate);
    try equal(360, h.long);
    try t.click(.{ .chords = .notes });
    try expect(t.ui.score.harmony);
    const c = &s.slot().?.clip;
    try equal(2, c.steps);
    try equal(12, c.count);
    try equal(240, c.notes()[7].start);
    try equal(120, c.notes()[7].length);
    try t.click(.{ .chords = .notes });
    try equal(12, c.count);
}

test "chord strip preserves voicing and exact fractional loop boundary through project reload" {
    const t = try setup();
    defer t.deinit();
    const s = t.s;
    const h = &s.chords;
    for (0..2) |_| try t.click(.{ .chords = .{ .grid = -1 } });
    try equal(160, t.ui.chords.gridTicks());
    Ui.Chords.typed(t.ui, s, "Dm7");
    try t.click(.{ .chords = .{ .extend = 1 } });
    try equal(.min9, h.steps[0].chord.kind);
    try t.click(.{ .chords = .{ .extend = 1 } });
    try t.click(.{ .chords = .{ .extend = 1 } });
    try equal(.min13, h.steps[0].chord.kind);
    try equal(7, h.voicing.count);
    try t.click(.{ .chords = .{ .invert = 1 } });
    try t.click(.{ .chords = .lay });
    try t.click(.{ .chords = .bass });
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const copy = try Project.read(alloc, 48000, text);
    defer copy.destroy();
    try expect(copy.chords.same(h));
    try equal(160, copy.chords.long);
    try t.click(.{ .chords = .count });
    try equal(2, h.voicing.count);
    try expect(!h.voicing.bass);
    Ui.Chords.typed(t.ui, s, "F");
    try t.click(.{ .chords = .notes });
    try equal(2, s.slot().?.clip.count);
}

test "chord strip makes a 32 bar arrangement, preserves off-grid attacks on fill and rejects partial writes" {
    const t = try setup();
    defer t.deinit();
    const s = t.s;
    const h = &s.chords;
    try t.click(.{ .chords = .form });
    try equal(.return_theme, t.ui.chords.form);
    for (0..6) |_| try t.click(.{ .chords = .bars });
    try equal(32 * Harmony.bar, h.long);
    try t.click(.{ .chords = .{ .grid = 1 } });
    try t.click(.{ .chords = .{ .write = .all } });
    try equal(64, h.count);
    try expect(h.put(110, theory.Chord.read("D5").?));
    h.remove(6);
    try t.click(.{ .chords = .{ .write = .gaps } });
    try equal(65, h.count);
    try equal(110, h.steps[1].at);
    try equal(.fifth, h.steps[1].chord.kind);
    try t.click(.{ .chords = .notes });
    try equal(512, s.slot().?.clip.steps);
    try expect(s.slot().?.clip.notes()[s.slot().?.clip.count - 1].start >= 31 * Harmony.bar);
    try t.click(.{ .chords = .score });
    const saved = s.slot().?.clip.count;
    for (0..2) |_| try t.click(.{ .chords = .{ .grid = 1 } });
    try t.click(.{ .chords = .{ .write = .all } });
    try equal(256, h.count);
    h.voicing = .{ .count = 7 };
    try t.click(.{ .chords = .notes });
    try equal(saved, s.slot().?.clip.count);
    try expect(std.mem.find(u8, t.ui.status, "1,024") != null);
    const before = h.*;
    try t.click(.{ .chords = .{ .grid = 1 } });
    try t.click(.{ .chords = .{ .write = .all } });
    try expect(h.same(&before));
}

test "chord strip duplicate in the middle shifts the rest and preserves all attacks" {
    var h = Harmony{};
    try expect(h.put(0, .{}));
    try expect(h.put(360, .{ .root = 2 }));
    try expect(h.put(600, .{ .root = 5 }));
    h.resize(900);
    try expect(h.duplicate(1));
    var buffer: [4]theory.write.At = undefined;
    const events = h.over(0, h.long, &buffer);
    try equal(4, events.len);
    try equal(600, events[2].at);
    try equal(840, events[3].at);
    try equal(1140, h.long);
    h.resize(Harmony.longest);
    const before = h;
    try expect(!h.duplicate(1));
    try expect(h.same(&before));
}

test "chord strip in expanded Clip shows live notation next to the generator without writing MIDI" {
    const t = try setup();
    defer t.deinit();
    const s = t.s;
    t.ui.sizePane(s, .maximum);
    try t.click(.{ .chords = .{ .write = .all } });
    t.ui.draw(s);
    try expect(!t.ui.score.harmony and t.ui.score.progression.page != null);
    try expect(s.slot() == null);
    try t.click(.{ .score = .{ .pick_chord = 1 } });
    try equal(Harmony.bar, t.ui.chords.at);
    const first = t.ui.score.progression.page.?.seed;
    try t.click(.{ .chords = .{ .invert = 1 } });
    t.ui.draw(s);
    try expect(t.ui.score.progression.page.?.seed != first);
    try t.click(.{ .chords = .duplicate });
    t.ui.draw(s);
    try equal(5, t.ui.score.progression.page.?.score.bars);
    try expect(s.slot() == null);
}
