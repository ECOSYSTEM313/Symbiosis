const std = @import("std");
const Session = @import("session.zig");
const Timeline = Session.Timeline;
const Tempo = @import("../rack/tempo.zig");
const Project = @import("project.zig");
const Compare = @import("compare.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const text = std.testing.expectEqualStrings;

test "only songs with tempo ramps require version 19, including offline copies" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    Timeline.setTempo(s, 0, 120);
    _ = try Timeline.addTempo(s, 960, 80);
    _ = try Timeline.addTempo(s, 1920, 99.5);
    _ = try Timeline.addTempo(s, 3840, 180);
    const old = try Project.write(alloc, s);
    defer alloc.free(old);
    try expect(std.mem.startsWith(u8, old, "{\"symbiosis\":9,"));
    try expect(std.mem.find(u8, old, "\"ramp\"") == null);
    const step = try Project.read(alloc, 48000, old);
    defer step.destroy();
    try equal(120, Timeline.bpmAt(step, 480));
    const hash = try Project.essence(alloc, step);

    Timeline.setRamp(step, 1, true);
    Timeline.setRamp(step, 3, true);
    const saved = try Project.write(alloc, step);
    defer alloc.free(saved);
    try expect(std.mem.startsWith(u8, saved, "{\"symbiosis\":19,"));
    try expect(std.mem.find(u8, saved, "\"tempos\":[{\"at\":960,\"bpm\":80,\"ramp\":true},{\"at\":1920,\"bpm\":99.5},{\"at\":3840,\"bpm\":180,\"ramp\":true}]") != null);
    try expect(hash != try Project.essence(alloc, step));
    const reopened = try Project.read(alloc, 48000, saved);
    defer reopened.destroy();
    const offline = try Project.fork(alloc, reopened, 44100);
    defer offline.destroy();
    for ([_]*Session{ reopened, offline }) |copy| {
        try equal(100, Timeline.bpmAt(copy, 480));
        try equal(80, Timeline.bpmAt(copy, 1440));
        try equal(139.75, Timeline.bpmAt(copy, 2880));
        try std.testing.expectEqualSlices(Tempo.Step, step.time.tempos.items, copy.engine.course().steps);
    }
    Timeline.setRamp(reopened, 1, false);
    Timeline.setRamp(reopened, 3, false);
    const again = try Project.write(alloc, reopened);
    defer alloc.free(again);
    try text(old, again);
}

test "tempo ramp shapes survive edits, undo, redo and version comparisons" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    Timeline.setTempo(s, 0, 120);
    _ = try Timeline.addTempo(s, Timeline.bar, 60);
    try s.history.mark(s);
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const before = try Compare.read(a, try Project.sketch(a, s));
    Timeline.setRamp(s, 1, true);
    const after = try Compare.read(a, try Project.sketch(a, s));
    const up = try Compare.compare(a, &before, &after);
    try text("Tempo changes", up.brief);
    try equal(1, up.lines.len);
    try text("Tempo ramps to 60 BPM at bar 2", up.lines[0].text);
    const down = try Compare.compare(a, &after, &before);
    try equal(1, down.lines.len);
    try text("Tempo steps to 60 BPM at bar 2", down.lines[0].text);
    try expect(try s.history.undo(s));
    try equal(120, Timeline.bpmAt(s, Timeline.bar / 2));
    try expect(try s.history.redo(s));
    try equal(90, Timeline.bpmAt(s, Timeline.bar / 2));
}

test "unordered tempo ramps load literally and duplicate ticks keep the last point" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    Timeline.setTempo(s, 0, 120);
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var file = try Project.gather(a, s, 0, null);
    file.symbiosis = 19;
    file.timeline.?.tempos = &.{
        .{ .at = 2880, .bpm = 160, .ramp = true },
        .{ .at = 960, .bpm = 80 },
        .{ .at = 1920, .bpm = 120, .ramp = true },
        .{ .at = 1920, .bpm = 100 },
        .{ .at = 0, .bpm = 170, .ramp = true },
    };
    const copy = try Project.read(alloc, 48000, try std.json.Stringify.valueAlloc(a, file, .{}));
    defer copy.destroy();
    try equal(3, copy.time.tempos.items.len);
    try equal(120, Timeline.bpmAt(copy, 480));
    try equal(80, Timeline.bpmAt(copy, 1440));
    try equal(130, Timeline.bpmAt(copy, 2400));
}
