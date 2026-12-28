const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Timeline = Session.Timeline;
const Sound = @import("../../rack/recording.zig");
const Test = @import("tests.zig").Test;
const Pair = @import("../../rack/signal.zig").Pair;
const hits = @import("../pins_tests.zig").hits;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

/// Live mix on the left, backup on the right. Let the channel gates settle.
fn hear(t: Test, comptime side: usize) !void {
    t.render(8);
    var out: [512]Pair = undefined;
    t.s.engine.render(&out);
    var peak: Pair = @splat(0);
    for (out) |frame| peak = @max(peak, @abs(frame));
    try expect(peak[side] > 0.01);
    try expect(peak[1 - side] < 0.001);
}

test "set list backup replaces the live mix without changing mute and refuses missing audio" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const i = try s.addTrack(.audio);
    const live = try s.addTrack(.audio);
    for ([_]usize{ i, live }) |k| {
        const channel = s.strips.items[k].channel;
        channel.set(1, if (k == i) 100 else -100);
        channel.set(2, @intFromBool(k == i));
        const spot = Session.Spot{ .strip = k, .scene = 0 };
        try s.addSound(spot, try hits(&.{ 4096, 8704, 13312, 17920 }, 48000));
        _ = try Timeline.add(s, k, 0, s.at(spot).?, null);
    }
    s.stopAll();
    const row = try s.time.set.add(0, .from("Opening"));
    Ui.Show.press(t.ui, s, .backup_track);
    const cue = &s.time.set.all()[row];
    try equal(i, Ui.Show.backupIndex(s, cue).?);
    Ui.Show.launch(t.ui, s, cue.id);
    try hear(t, 0);
    try expect(Ui.Show.ready(s, i, Timeline.place(s)));
    Ui.Show.control(t.ui, s, .backup);
    try hear(t, 1);
    try equal(1, s.strips.items[i].channel.get(2));
    Ui.Show.control(t.ui, s, .backup);
    try hear(t, 0);
    try equal(1, s.strips.items[i].channel.get(2));

    const missing = try s.soundSlot(.one(.{ .sound = try Sound.missing(std.testing.allocator, "/missing.wav") }));
    defer s.discard(missing);
    _ = try Timeline.add(s, i, 0, missing, null);
    try expect(!Ui.Show.ready(s, i, Timeline.place(s)));
    Ui.Show.control(t.ui, s, .backup);
    try equal(0, s.engine.backup.load(.acquire));
    try expect(std.mem.find(u8, t.ui.status, "unavailable") != null);
    try hear(t, 0);
}

test "set list backup checks the playing take and its duration through trims, loops and reverse" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    s.engine.tempo.store(120, .monotonic);
    const i = try s.addTrack(.audio);
    s.strips.items[i].channel.set(2, 1);
    // One second of audio in a two-second clip. The second beat is missing.
    const slot = try s.soundSlot(.one(.{ .sound = try hits(&.{0}, 48000) }));
    defer s.discard(slot);
    const clip = &slot.body.sound;
    const missing = try clip.comp.add(.{ .sound = try Sound.missing(std.testing.allocator, "/missing.wav") });
    try clip.comp.put(960, 1920, missing);
    clip.comp.chosen = missing;
    const id = try Timeline.add(s, i, 0, slot, 2 * Timeline.bar);
    try Timeline.trim(s, id, 480, 2 * Timeline.bar);
    try expect(Ui.Show.ready(s, i, 600));
    try expect(!Ui.Show.ready(s, i, 1200));
    try expect(!Ui.Show.ready(s, i, 2100));
    try expect(Ui.Show.ready(s, i, Timeline.bar + 600));

    clip.comp.chosen = 0;
    clip.reverse = true;
    _ = try Timeline.add(s, i, 0, slot, null);
    try expect(!Ui.Show.ready(s, i, 100));
    try expect(!Ui.Show.ready(s, i, 2100));
    try expect(Ui.Show.ready(s, i, 3300));
    clip.comp.everywhere(0);
    _ = try Timeline.add(s, i, 0, slot, null);
    try expect(Ui.Show.ready(s, i, 100));
    try expect(!Ui.Show.ready(s, i, 2100));

    // A warp pin can place the beginning of the file after the block start.
    clip.reverse = false;
    clip.warp = .repitch;
    clip.comp.takes[0].pins = try @import("../../rack/pins.zig").create(std.testing.allocator, &.{
        .{ .frame = 0, .at = 12000 }, .{ .frame = 48000, .at = 60000 },
    });
    _ = try Timeline.add(s, i, 0, slot, null);
    try expect(!Ui.Show.ready(s, i, 100));
    try expect(Ui.Show.ready(s, i, 600));
}

test "set list backup counts as ready after Stop All, because a launch gives its track back to the timeline" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const i = try s.addTrack(.audio);
    s.strips.items[i].channel.set(2, 1);
    const spot = Session.Spot{ .strip = i, .scene = 0 };
    try s.addSound(spot, try hits(&.{4096}, 48000));
    _ = try Timeline.add(s, i, 0, s.at(spot).?, null);
    s.stopAll();
    s.launch(spot);
    t.render(4);
    try expect(!s.follows(i));
    try expect(!Ui.Show.ready(s, i, 100));
    try expect(Ui.Show.prepared(s, i, 100));
    s.strips.items[i].channel.set(2, 0);
    try expect(!Ui.Show.prepared(s, i, 100));
}
