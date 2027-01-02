const std = @import("std");
const Ui = @import("../ui.zig");
const Test = @import("tests.zig").Test;
const Track = @import("../../rack/track.zig");
const Drum = @import("../../rack/drum.zig");
const Box = @import("box.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

fn key(k: Box.Key) Ui.Action {
    return .{ .canyon = .{ .box = .{ .key = k } } };
}
fn cell(pad: u8, step: u16) Ui.Action {
    return .{ .canyon = .{ .cell = .{ .pad = pad, .step = step } } };
}
fn blank(w: i32, h: i32) !Test {
    const t = try Test.init();
    errdefer t.deinit();
    t.ui.screen.resize(w, h);
    t.s.slot().?.clip.sequencer = false;
    t.s.setLength(32);
    t.ui.command(t.s, .groovebox);
    t.ui.draw(t.s);
    try expect(t.ui.canyon.box.on and t.ui.tab == .canyon);
    return t;
}

test "the groovebox writes into the open clip with its pads as steps, as a fill and as an eraser" {
    for ([_][2]i32{ .{ 1000, 640 }, .{ 1440, 900 } }) |size| {
        const t = try blank(size[0], size[1]);
        defer t.deinit();
        const s = t.s;
        const c = &s.slot().?.clip;
        const rack = Ui.notes.kitOf(s).?;
        const id = rack.id;
        try t.click(.{ .pad = .{ .id = id, .index = 6 } });
        try equal(6, s.patch.find(id).?.chosen);
        try t.click(key(.steps));
        try equal(Box.Mode.steps, t.ui.canyon.box.mode);
        try t.click(cell(6, 3));
        try equal(1, c.count);
        try equal(3 * Track.ticks_per_step, c.played[0].start);
        try equal(100, c.played[0].velocity);
        // As loud as it gets, on every step that has no hit yet, in one undo.
        try t.click(key(.full));
        try t.click(key(.repeat));
        const before = s.history.count;
        try t.click(.{ .canyon = .{ .box = .{ .pad = 6 } } });
        try equal(16, c.count);
        try equal(before + 1, s.history.count);
        try equal(127, c.played[0].velocity);
        try equal(100, c.played[3].velocity);
        try t.click(key(.erase));
        try t.click(.{ .canyon = .{ .box = .{ .pad = 6 } } });
        try equal(0, s.slot().?.clip.count);
        try t.click(key(.undo));
        try equal(16, s.slot().?.clip.count);
    }
}

test "the groovebox mutes pads, chooses levels, tightens hits and asks for the export" {
    const t = try blank(1440, 900);
    defer t.deinit();
    const s = t.s;
    const id = Ui.notes.kitOf(s).?.id;
    try t.click(key(.shift));
    try t.click(key(.track_mute));
    try equal(Box.Mode.mute, t.ui.canyon.box.mode);
    try expect(!t.ui.canyon.box.shift);
    const mute = Drum.control(Drum.mute, 2);
    try t.click(.{ .choice = .{ .setting = .{ .id = id, .index = mute }, .by = 1 } });
    try equal(1, s.patch.find(id).?.nearest(mute));
    try t.click(key(.levels));
    try t.click(.{ .canyon = .{ .box = .{ .pad = 7 } } });
    try equal(63, t.ui.canyon.box.velocity);

    const c = &s.slot().?.clip;
    for ([_]u32{ Track.ticks_per_step * 4 + 5, 32 * Track.ticks_per_step - 3 }) |at| try expect(c.add(.{ .start = at, .length = 10, .lane = Track.drum_lane, .pitch = Drum.first_key, .velocity = 90 }));
    s.commit();
    try t.click(key(.timing));
    // What was just before the end belongs to the first step of the next time around.
    try equal(0, s.slot().?.clip.played[0].start);
    try equal(4 * Track.ticks_per_step, s.slot().?.clip.played[1].start);

    try t.click(key(.bank_b));
    try equal(1, s.patch.find(id).?.chosen / Drum.bank);
    try t.click(key(.bank_d));
    try equal(3, s.patch.find(id).?.chosen / Drum.bank);
    try t.click(key(.shift));
    try t.click(key(.bank_d));
    try equal(7, s.patch.find(id).?.chosen / Drum.bank);
    try t.click(key(.menu));
    try expect(t.ui.wants != null and t.ui.wants.? == .menu);
    t.ui.wants = null;
    try t.click(.{ .canyon = .{ .box = .view } });
    try expect(!t.ui.canyon.box.on);
}

test "every key of the groovebox answers without a clip and in a small window" {
    const t = try blank(1000, 640);
    defer t.deinit();
    t.s.removeClip();
    for (std.enums.values(Box.Key)) |k| {
        if (k == .record or k == .play or k == .restart) continue;
        if (!t.ui.canyon.box.on or t.ui.tab != .canyon) {
            t.ui.canyon.box = .{};
            t.ui.command(t.s, .groovebox);
        }
        t.ui.side = false;
        t.ui.draw(t.s);
        errdefer std.debug.print("{t}\n", .{k});
        try t.click(key(k));
        t.ui.wants = null;
        t.ui.draw(t.s);
    }
}
