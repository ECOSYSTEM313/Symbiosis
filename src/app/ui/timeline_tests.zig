//! Tests of the timeline on the screen: with the mouse, the keys, the menus and a
//! MIDI device.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Remote = @import("../remote.zig");
const Midi = @import("../midi.zig");
const Recorder = @import("../recorder.zig");
const Screen = @import("../screen.zig");
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const Pair = @import("../../rack/signal.zig").Pair;
const Test = @import("tests.zig").Test;
const Desk = @import("map_tests.zig").Desk;
const model = @import("../timeline_tests.zig");
const groups = @import("../groups_tests.zig");
const style = @import("style.zig");
const Timeline = Session.Timeline;
const Range = Timeline.Range;
const View = Ui.Timeline;
const Action = Ui.Action;
const Spot = Session.Spot;
const lies = model.lies;
const whole = model.whole;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;
const alloc = std.testing.allocator;
const bar = Timeline.bar;
/// Frames for each tick, at 120 beats a minute.
const per = 25;

fn tone(seconds: f32) !*Module.Tape.Sound {
    const x = try alloc.alloc(Pair, @intFromFloat(48000 * seconds));
    for (x, 0..) |*y, i| y.* = @splat(0.4 * @sin(@as(f32, @floatFromInt(i % 48000)) * 0.03));
    return .init(alloc, "/nowhere/Tone.wav", 48000, x);
}
/// The timeline is in front. On the first track lie two clips of two bars with a bar
/// between them, on the second one is nothing, and on the third one, which takes
/// sounds, one lies in bars 3 and 4.
fn init() !Test {
    const t = try Test.init();
    errdefer t.deinit();
    const s = t.s;
    s.engine.tempo.store(120, .monotonic);
    _ = try s.addTrack(.midi);
    const a = try s.addTrack(.audio);
    try s.addSound(.{ .strip = a, .scene = 0 }, try tone(4));
    s.show(.{ .strip = 0, .scene = 0 });
    s.setLength(32);
    const c = s.at(.{ .strip = 0, .scene = 0 }).?;
    _ = try Timeline.add(s, 0, 0, c, null);
    _ = try Timeline.add(s, 0, 3 * bar, c, null);
    _ = try Timeline.add(s, a, 2 * bar, s.at(.{ .strip = a, .scene = 0 }).?, 2 * bar);
    s.stopAll();
    s.backAll();
    try t.click(.{ .view = .timeline });
    t.ui.draw(s);
    try s.history.mark(s);
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
    try lies(s, 2, &.{.{ 2 * bar, 2 * bar, 0 }});
    return t;
}
fn block(t: Test, strip: usize, i: usize) *Timeline.Block {
    return &t.s.strips.items[strip].line.items[i];
}
const Where = enum { title, body };
/// A point of the picture as it is now.
fn point(t: Test, strip: usize, tick: i64, where: Where) [2]i32 {
    t.ui.draw(t.s);
    const r = View.rowOf(t.ui, t.s, strip);
    return .{ @divFloor(View.scale(t.ui).x(@floatFromInt(tick)), 2) + 1, r.y + @as(i32, if (where == .title) View.title / 2 else View.title + 12) };
}
fn clicks(t: Test, p: [2]i32, n: usize) void {
    for (1..n + 1) |k| {
        t.ui.down(t.s, p[0], p[1], k);
        t.ui.up(t.s, p[0], p[1]);
    }
}
fn range(t: Test, from: i64, to: i64, first: usize, last: usize) !void {
    try equal(Range{ .from = from, .to = to, .first = first, .last = last }, t.ui.timeline.range);
}
/// Everything that can be kept, for a comparison.
fn written(s: *Session) ![]u8 {
    return Project.write(alloc, s);
}

test "a clip on the timeline is moved by its title, and copied with Option" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const id = block(t, 0, 0).id;
    // A click opens it below, and the song would begin with it. The mouse has to move a
    // little before the clip does.
    const p = point(t, 0, bar, .title);
    t.drag(p, .{ p[0] + 3, p[1] });
    try equal(id, s.time.open.?);
    try expect(s.time.front and t.ui.tab == .clip and t.ui.focus == .timeline);
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
    // A bar on, and to the track below.
    t.drag(p, point(t, 1, 2 * bar, .title));
    try lies(s, 0, &.{.{ 3 * bar, 2 * bar, 0 }});
    try lies(s, 1, &.{.{ bar, 2 * bar, 0 }});
    try equal(id, block(t, 1, 0).id);
    try equal(id, s.time.open.?);
    try equal(1, s.open.strip);
    try equal(bar, s.time.start);
    // Straight up, it keeps its place in time.
    t.drag(point(t, 1, 2 * bar, .title), .{ point(t, 1, 2 * bar, .title)[0] + 2, point(t, 0, 0, .title)[1] });
    try lies(s, 0, &.{ .{ bar, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
    try lies(s, 1, &.{});
    // A copy of it, over the beginning of the other one.
    t.ui.twin = true;
    t.drag(point(t, 0, 2 * bar, .title), point(t, 0, 3 * bar, .title));
    t.ui.twin = false;
    try lies(s, 0, &.{ .{ bar, bar, 0 }, .{ 2 * bar, 2 * bar, 0 }, .{ 4 * bar, bar, bar } });
    try equal(block(t, 0, 1).id, s.time.open.?);
    try expect(block(t, 0, 0).leaf == block(t, 0, 1).leaf);
    // Sounds are not for this track. It says so, and nothing changes.
    t.drag(point(t, 0, bar + 960, .title), point(t, 2, bar + 960, .title));
    try expect(t.ui.status.len > 0);
    try lies(s, 0, &.{ .{ bar, bar, 0 }, .{ 2 * bar, 2 * bar, 0 }, .{ 4 * bar, bar, bar } });
    try lies(s, 2, &.{.{ 2 * bar, 2 * bar, 0 }});
    // Not farther than the beginning and the first track.
    t.drag(point(t, 0, 4 * bar + 1920, .title), .{ 0, 0 });
    try lies(s, 0, &.{ .{ 0, bar, bar }, .{ bar, bar, 0 }, .{ 2 * bar, 2 * bar, 0 } });
    try whole(s);
    // Each of these can be taken back by itself.
    for (0..4) |_| try expect(try s.history.undo(s));
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
    try whole(s);
}
test "the ends of a clip on the timeline are pulled, and stick to what is near" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const id = block(t, 0, 0).id;
    // Its end goes to the beginning of the next one, and over it.
    var p = try t.spot(.{ .timeline = .{ .last = id } });
    const by = @divExact(point(t, 0, bar, .title)[0] - point(t, 0, 0, .title)[0], 1);
    t.drag(p, .{ p[0] + by, p[1] });
    try lies(s, 0, &.{ .{ 0, 3 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
    p = try t.spot(.{ .timeline = .{ .last = id } });
    // While the mouse holds it, nothing has changed yet, but the picture shows it.
    t.ui.down(s, p[0], p[1], 1);
    t.ui.move(s, p[0] + by, p[1]);
    try equal(4 * bar, View.pulled(t.ui, s, &t.ui.drag.timeline, block(t, 0, 0)).end());
    try equal(3 * bar, block(t, 0, 0).end());
    t.ui.draw(s);
    t.ui.up(s, p[0] + by, p[1]);
    try lies(s, 0, &.{ .{ 0, 4 * bar, 0 }, .{ 4 * bar, bar, bar } });
    // The first bar of it goes.
    p = try t.spot(.{ .timeline = .{ .first = id } });
    t.drag(p, .{ p[0] + by, p[1] });
    try lies(s, 0, &.{ .{ bar, 3 * bar, bar }, .{ 4 * bar, bar, bar } });
    try equal(bar, s.time.start);
    // With Shift it goes anywhere, and Escape leaves it where it was.
    p = try t.spot(.{ .timeline = .{ .last = id } });
    t.ui.down(s, p[0], p[1], 1);
    t.ui.fine = true;
    t.ui.move(s, p[0] - 7, p[1]);
    try expect(t.ui.key(s, 0x1b, .{}));
    t.ui.up(s, p[0] - 7, p[1]);
    try equal(3 * bar, block(t, 0, 0).long);
    t.ui.fine = false;
    t.ui.down(s, p[0], p[1], 1);
    t.ui.fine = true;
    t.ui.move(s, p[0] - 7, p[1]);
    t.ui.up(s, p[0] - 7, p[1]);
    t.ui.fine = false;
    try expect(block(t, 0, 0).long < 3 * bar and @mod(block(t, 0, 0).long, 240) != 0);
    // A sound that plays once goes no farther than its end.
    const sound = block(t, 2, 0);
    try Timeline.show(s, sound.id);
    s.sound().?.loop = false;
    s.changed(sound.id);
    p = try t.spot(.{ .timeline = .{ .last = block(t, 2, 0).id } });
    t.drag(p, .{ p[0] + 5 * by, p[1] });
    try lies(s, 2, &.{.{ 2 * bar, 2 * bar, 0 }});
    try whole(s);
}
test "a part of the timeline is marked, and the keys and the menu are about it" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    // Below the titles the mouse is drawn across time, over as many tracks as it takes.
    t.drag(point(t, 0, bar, .body), point(t, 2, 4 * bar, .body));
    try range(t, bar, 4 * bar, 0, 2);
    try equal(bar, s.time.start);
    // With Shift, a click takes along what is in between.
    t.ui.fine = true;
    clicks(t, point(t, 1, 5 * bar, .body), 1);
    try range(t, bar, 5 * bar, 0, 2);
    t.ui.fine = false;
    // The keys move it by what things stick to, and with Shift by bars.
    try expect(t.ui.key(s, 0xf703, .{}));
    try range(t, 2 * bar, 6 * bar, 0, 2);
    try lies(s, 0, &.{ .{ 0, bar, 0 }, .{ 2 * bar, bar, bar }, .{ 4 * bar, 2 * bar, 0 } });
    try lies(s, 2, &.{.{ 3 * bar, 2 * bar, 0 }});
    try expect(t.ui.key(s, 0xf702, .{ .shift = true }));
    try lies(s, 0, &.{ .{ 0, bar, 0 }, .{ bar, bar, bar }, .{ 3 * bar, 2 * bar, 0 } });
    // There is no track below the last one.
    try expect(t.ui.key(s, 0xf701, .{}));
    try range(t, bar, 5 * bar, 0, 2);
    // What it is about can be moved with the mouse as well, by any title in it.
    t.drag(point(t, 0, 4 * bar, .title), point(t, 0, 6 * bar, .title));
    try range(t, 3 * bar, 7 * bar, 0, 2);
    try lies(s, 2, &.{.{ 4 * bar, 2 * bar, 0 }});
    // And a click on one of them means that one alone.
    clicks(t, point(t, 2, 5 * bar, .title), 1);
    try range(t, 4 * bar, 4 * bar, 2, 2);
    try equal(block(t, 2, 0).id, s.time.open.?);
    for (0..3) |_| t.ui.command(s, .undo);
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });

    // Twice, cut, and put elsewhere.
    t.drag(point(t, 0, 3 * bar, .body), point(t, 2, 5 * bar, .body));
    t.ui.command(s, .duplicate);
    try range(t, 5 * bar, 7 * bar, 0, 2);
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 }, .{ 5 * bar, 2 * bar, 0 } });
    try lies(s, 2, &.{ .{ 2 * bar, 2 * bar, 0 }, .{ 5 * bar, bar, bar } });
    t.ui.command(s, .cut);
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
    clicks(t, point(t, 0, 8 * bar, .body), 1);
    t.ui.command(s, .paste);
    try range(t, 8 * bar, 10 * bar, 0, 2);
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 }, .{ 8 * bar, 2 * bar, 0 } });
    try lies(s, 2, &.{ .{ 2 * bar, 2 * bar, 0 }, .{ 8 * bar, bar, bar } });
    // The track below cannot take it.
    clicks(t, point(t, 1, 8 * bar, .body), 1);
    t.ui.command(s, .paste);
    try expect(t.ui.status.len > 0);
    // All of it goes.
    t.ui.command(s, .all);
    try range(t, 0, 10 * bar, 0, 2);
    try expect(t.ui.key(s, 0x7f, .{}));
    try expect(Timeline.empty(s));
    t.ui.command(s, .undo);
    try expect(!Timeline.empty(s));
    try whole(s);

    // What is marked is played round and round, until somebody asks again.
    t.drag(point(t, 1, bar, .body), point(t, 1, 3 * bar, .body));
    try expect(t.ui.key(s, 'l', .{}));
    try equal(Timeline.Loop{ .on = true, .from = bar, .to = 3 * bar }, s.time.loop);
    t.ui.command(s, .loop_it);
    try equal(Timeline.Loop{ .on = false, .from = bar, .to = 3 * bar }, s.time.loop);
    // Escape marks nothing. The mark stays where it is.
    try expect(t.ui.key(s, 0x1b, .{}));
    try range(t, bar, bar, 1, 1);
    try expect(s.time.open == null);
}
test "clips are cut where the mark is, where the song is, and at both ends of a part" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const id = block(t, 0, 0).id;
    // Below the title a click goes to a place in the clip.
    clicks(t, point(t, 0, bar, .body), 1);
    try equal(id, s.time.open.?);
    try range(t, bar, bar, 0, 0);
    t.ui.command(s, .split);
    try lies(s, 0, &.{ .{ 0, bar, 0 }, .{ bar, bar, bar }, .{ 3 * bar, 2 * bar, 0 } });
    try equal(block(t, 0, 1).id, s.time.open.?);
    // At both ends of what is marked, and only on its tracks.
    t.drag(point(t, 0, bar, .body), point(t, 0, 4 * bar, .body));
    t.ui.command(s, .split);
    try lies(s, 0, &.{ .{ 0, bar, 0 }, .{ bar, bar, bar }, .{ 3 * bar, bar, 0 }, .{ 4 * bar, bar, bar } });
    try lies(s, 2, &.{.{ 2 * bar, 2 * bar, 0 }});
    // Nothing is there to cut.
    clicks(t, point(t, 1, bar, .body), 1);
    t.ui.command(s, .split);
    try expect(t.ui.status.len > 0);
    // While the song plays, the open clip is cut at the next line of it.
    clicks(t, point(t, 2, 3 * bar, .title), 1);
    try t.click(.play);
    t.render(bar * per / 512 + 1);
    t.ui.command(s, .split);
    try lies(s, 2, &.{ .{ 2 * bar, bar, 0 }, .{ 3 * bar, bar, bar } });
    try whole(s);
}
test "cuts are joined again, but only where nothing has changed" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const id = block(t, 0, 0).id;
    clicks(t, point(t, 0, bar, .body), 1);
    t.ui.command(s, .split);
    try equal(3, s.strips.items[0].line.items.len);
    // The mark lies on the seam, and the block that was open grows into the whole one.
    t.ui.command(s, .join);
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
    try equal(id, block(t, 0, 0).id);
    try equal(id, s.time.open.?);
    try whole(s);
    t.ui.command(s, .undo);
    try equal(3, s.strips.items[0].line.items.len);
    try whole(s);
    // Several cuts at once, over all that is marked. A gap stays a gap.
    t.drag(point(t, 0, 0, .body), point(t, 0, 4 * bar, .body));
    t.ui.command(s, .split);
    try equal(4, s.strips.items[0].line.items.len);
    try expect(t.ui.key(s, 'j', .{}));
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
    // The outer fades of a sound stay, and what was made at the seam goes.
    const c = block(t, 2, 0);
    try Timeline.setEdges(s, c.id, .{ .up = 120, .down = 240 });
    clicks(t, point(t, 2, 3 * bar, .body), 1);
    t.ui.command(s, .split);
    try equal(240, block(t, 2, 1).edges.down);
    try Timeline.setEdges(s, block(t, 2, 0).id, .{ .up = 120, .down = 480 });
    t.ui.command(s, .join);
    try lies(s, 2, &.{.{ 2 * bar, 2 * bar, 0 }});
    try equal(Timeline.Edges{ .up = 120, .down = 240 }, block(t, 2, 0).edges);
    // One half was changed since, so the other is no longer the same clip.
    t.ui.command(s, .split);
    try equal(2, s.strips.items[2].line.items.len);
    clicks(t, point(t, 2, 3 * bar + bar / 2, .title), 1);
    Ui.clip.set(s, .gain, -6);
    t.ui.command(s, .join);
    try equal(2, s.strips.items[2].line.items.len);
    try expect(t.ui.status.len > 0);
    // Neither do two copies that only lie beside each other.
    _ = try Timeline.add(s, 1, 0, s.at(.{ .strip = 0, .scene = 0 }).?, bar);
    _ = try Timeline.add(s, 1, bar, s.at(.{ .strip = 0, .scene = 0 }).?, bar);
    try expect(!try Timeline.join(s, .{ .from = 0, .to = 2 * bar, .first = 1, .last = 1 }));
    try whole(s);
}
test "clips go from the grid to the timeline and back, and stay where they were" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    try t.click(.{ .view = .grid });
    try expect(!s.time.front and s.time.open == null);
    const from = Spot{ .strip = 0, .scene = 0 };
    // Held over the name of the other page, that comes to the front.
    const cell = try t.spot(.{ .cell = from });
    const name = try t.spot(.{ .view = .timeline });
    t.ui.down(s, cell[0], cell[1], 1);
    t.ui.move(s, name[0], name[1]);
    try expect(t.ui.view == .timeline and s.time.front);
    t.ui.draw(s);
    const to = point(t, 1, 6 * bar, .body);
    t.ui.move(s, to[0], to[1]);
    t.ui.draw(s);
    t.ui.up(s, to[0], to[1]);
    try lies(s, 1, &.{.{ 6 * bar, 2 * bar, 0 }});
    try expect(s.at(from) != null);
    try equal(block(t, 1, 0).id, s.time.open.?);
    // A clip with sound does not go to a track for notes.
    try t.click(.{ .view = .grid });
    const other = try t.spot(.{ .cell = .{ .strip = 2, .scene = 0 } });
    t.ui.down(s, other[0], other[1], 1);
    t.ui.move(s, name[0], name[1]);
    t.ui.draw(s);
    t.ui.move(s, to[0], to[1]);
    t.ui.draw(s);
    t.ui.up(s, to[0], to[1]);
    try expect(t.ui.status.len > 0);
    try equal(1, s.strips.items[1].line.items.len);
    // From the timeline into the grid goes a copy.
    const title = point(t, 1, 7 * bar, .title);
    const page = try t.spot(.{ .view = .grid });
    t.ui.down(s, title[0], title[1], 1);
    t.ui.move(s, page[0], page[1]);
    try expect(t.ui.view == .grid and !s.time.front);
    t.ui.draw(s);
    const empty = Spot{ .strip = 1, .scene = 3 };
    const there = try t.spot(.{ .cell = empty });
    t.ui.move(s, there[0], there[1]);
    t.ui.draw(s);
    t.ui.up(s, there[0], there[1]);
    try expect(s.at(empty) != null and s.at(empty).?.id() != block(t, 1, 0).id);
    try lies(s, 1, &.{.{ 6 * bar, 2 * bar, 0 }});
    // Neither has a place in the rack.
    const rack = try t.spot(.{ .view = .rack });
    t.ui.down(s, there[0], there[1], 1);
    t.ui.move(s, rack[0], rack[1]);
    try expect(t.ui.view == .grid);
    t.ui.up(s, rack[0], rack[1]);
    try expect(s.at(empty) != null);
    // The clipboard is the same for both.
    s.show(from);
    t.ui.mark(s);
    t.ui.focus = .clip;
    t.ui.command(s, .copy);
    try t.click(.{ .view = .timeline });
    clicks(t, point(t, 1, 10 * bar, .body), 1);
    t.ui.command(s, .paste);
    try lies(s, 1, &.{ .{ 6 * bar, 2 * bar, 0 }, .{ 10 * bar, 2 * bar, 0 } });
    t.ui.command(s, .copy);
    try t.click(.{ .view = .grid });
    s.show(.{ .strip = 1, .scene = 5 });
    t.ui.mark(s);
    t.ui.command(s, .paste);
    try expect(s.at(.{ .strip = 1, .scene = 5 }) != null);
    try whole(s);
}
test "a double click makes a clip or asks for a sound, and sounds lie one behind the other" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    // In an empty place, up to the next clip.
    clicks(t, point(t, 0, 2 * bar + 480, .body), 2);
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 2 * bar, bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
    try equal(block(t, 0, 1).id, s.time.open.?);
    try expect(s.slot() != null and s.opened().?.body == .notes);
    // As long as what is marked.
    t.drag(point(t, 1, 4 * bar, .body), point(t, 1, 7 * bar, .body));
    t.ui.command(s, .new_clip);
    try lies(s, 1, &.{.{ 4 * bar, 3 * bar, 0 }});
    // A track for sounds asks for one.
    clicks(t, point(t, 2, 6 * bar + 100, .body), 2);
    try equal(View.Place{ .strip = 2, .tick = 6 * bar }, t.ui.wants.?.lay);
    // On a clip, a double click looks closer at it.
    t.ui.tab = .devices;
    clicks(t, point(t, 0, bar, .title), 2);
    try expect(t.ui.tab == .clip and t.ui.low);

    // Files from the Finder.
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const paths = try t.files(&tmp);
    defer for (paths) |p| alloc.free(p);
    var p = point(t, 2, 6 * bar, .body);
    t.ui.drop(s, p[0], p[1], paths[0..2]);
    const line = s.strips.items[2].line.items;
    try equal(3, line.len);
    try equal(6 * bar, line[1].at);
    try equal(line[1].end(), line[2].at);
    try same("One", line[1].leaf.slot.body.sound.comp.first().?.name.text());
    try same("Two", line[2].leaf.slot.body.sound.comp.first().?.name.text());
    // Below all tracks they get one of their own.
    const free = View.free(t.ui, s);
    p = .{ point(t, 0, 2 * bar, .body)[0], free.y + 20 };
    t.ui.drop(s, p[0], p[1], paths[0..1]);
    try equal(4, s.strips.items.len);
    try equal(2 * bar, block(t, 3, 0).at);
    // What is no sound changes nothing, and leaves no track behind.
    t.ui.drop(s, p[0], View.free(t.ui, s).y + 20, paths[2..]);
    try expect(t.ui.status.len > 0);
    try equal(4, s.strips.items.len);
    try whole(s);
}
test "the ruler goes to a place, moves the picture and has the loop and the marks" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const x = struct {
        fn at(w: Test, tick: i64) i32 {
            return point(w, 0, tick, .title)[0];
        }
    }.at;
    const top = View.shape(t.ui).ruler.y;
    const numbers = top + View.flags + View.brace + 6;
    const band = top + View.flags + 4;
    const flags = top + 5;
    clicks(t, .{ x(t, 4 * bar), numbers }, 1);
    try equal(4 * bar, s.time.start);
    try equal(4 * bar, Timeline.place(s));
    // Drawn downwards it looks closer, and what the mouse holds stays under it.
    const before = t.ui.timeline.per;
    t.drag(.{ x(t, 4 * bar), numbers }, .{ x(t, 4 * bar), numbers + 60 });
    try expect(t.ui.timeline.per > 2 * before);
    try equal(4 * bar, s.time.start);
    clicks(t, .{ x(t, 5 * bar), numbers }, 2);
    try equal(0, t.ui.timeline.from);
    try expect(x(t, 16 * bar) < t.ui.screen.w);

    // The loop is drawn, moved, pulled at both ends, and switched with a click.
    t.drag(.{ x(t, 6 * bar), band }, .{ x(t, 9 * bar), band });
    try equal(Timeline.Loop{ .on = true, .from = 6 * bar, .to = 9 * bar }, s.time.loop);
    var p = try t.spot(.{ .timeline = .loop });
    const step = x(t, bar) - x(t, 0);
    t.drag(p, .{ p[0] - 2 * step, p[1] });
    try equal(Timeline.Loop{ .on = true, .from = 4 * bar, .to = 7 * bar }, s.time.loop);
    p = try t.spot(.{ .timeline = .loop_first });
    t.drag(p, .{ p[0] - step, p[1] });
    p = try t.spot(.{ .timeline = .loop_last });
    t.drag(p, .{ p[0] + 3 * step, p[1] });
    try equal(Timeline.Loop{ .on = true, .from = 3 * bar, .to = 10 * bar }, s.time.loop);
    try t.click(.{ .timeline = .loop });
    try expect(!s.time.loop.on);
    try t.click(.{ .timeline = .looping });
    try expect(s.time.loop.on);
    // It is a part of the song, so that it can be taken back.
    t.ui.command(s, .undo);
    try expect(!s.time.loop.on);

    // A double click gives a place a name.
    clicks(t, .{ x(t, 4 * bar), flags }, 2);
    try equal(0, t.ui.typing.mark);
    t.type_("Verse");
    try expect(t.ui.key(s, '\r', .{}));
    clicks(t, .{ x(t, 8 * bar), flags }, 2);
    t.type_("no");
    try expect(t.ui.key(s, 0x1b, .{}));
    try equal(2, s.time.marks.items.len);
    var little: [8]u8 = undefined;
    try same("Verse", Timeline.markName(s, 0, &little));
    try same("2", Timeline.markName(s, 1, &little));
    // It is dragged past another one, and a click goes there.
    p = try t.spot(.{ .timeline = .{ .mark = 0 } });
    t.drag(p, .{ p[0] + 6 * step, p[1] });
    try equal(10 * bar, s.time.marks.items[1].at);
    try same("Verse", Timeline.markName(s, 1, &little));
    try t.click(.{ .timeline = .{ .mark = 1 } });
    try equal(10 * bar, s.time.start);
    try expect(t.ui.key(s, ',', .{}));
    try equal(8 * bar, s.time.start);
    try t.click(.{ .timeline = .{ .walk = -1 } });
    try equal(0, s.time.start);
    try expect(t.ui.key(s, '.', .{}));
    try equal(8 * bar, s.time.start);
    // Delete is about the mark that was touched, and not about the clips.
    try expect(t.ui.key(s, 0x7f, .{}));
    try equal(1, s.time.marks.items.len);
    try expect(t.ui.key(s, 0xf72b, .{}));
    try equal(5 * bar, s.time.start);
    try expect(t.ui.key(s, 0xf729, .{}));
    try equal(0, s.time.start);
    try whole(s);
}
test "the tempo is drawn, typed, moved and taken away in the ruler" {
    const t = try init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    const ui = t.ui;
    const lane = View.shape(ui).ruler.y + View.flags + View.brace + View.digits + View.paces / 2;
    const x = struct {
        fn at(w: Test, tick: i64) i32 {
            return point(w, 0, tick, .title)[0];
        }
    }.at;
    const step = x(t, bar) - x(t, 0);
    // Where nothing changes yet, the tempo of the whole song is turned.
    t.drag(.{ x(t, 6 * bar), lane }, .{ x(t, 6 * bar), lane - 20 });
    try equal(130, s.engine.tempo.load(.monotonic));
    // A double click is another one from there on, with a number.
    clicks(t, .{ x(t, 4 * bar), lane }, 2);
    try equal(1, ui.typing.tempo);
    for (0..8) |_| _ = ui.key(s, 0x7f, .{});
    t.type_("87,25");
    ui.draw(s);
    try expect(ui.key(s, '\r', .{}));
    try equal(1, s.time.tempos.items.len);
    try equal(4 * bar, s.time.tempos.items[0].at);
    try equal(87.25, Timeline.tempoOf(s, 1));
    // Up and down, by whole beats or by tenths of them.
    ui.draw(s);
    const p = try t.spot(.{ .timeline = .{ .pace = 1 } });
    t.drag(p, .{ p[0] + 1, p[1] - 40 });
    try equal(107, Timeline.tempoOf(s, 1));
    ui.fine = true;
    t.drag(p, .{ p[0] + 1, p[1] + 40 });
    ui.fine = false;
    try equal(105, Timeline.tempoOf(s, 1));
    try equal(4 * bar, s.time.tempos.items[0].at);
    // Along the bars.
    t.drag(p, .{ p[0] + 2 * step, p[1] - 9 });
    try equal(6 * bar, s.time.tempos.items[0].at);
    try equal(105, Timeline.tempoOf(s, 1));
    // One undo for each.
    ui.command(s, .undo);
    try equal(4 * bar, s.time.tempos.items[0].at);
    ui.command(s, .undo);
    try equal(107, Timeline.tempoOf(s, 1));
    // What is no tempo leaves it as it is.
    for ([_][]const u8{ "", "fast", "1000", "-120", "nan", "inf" }) |word| {
        ui.draw(s);
        clicks(t, try t.spot(.{ .timeline = .{ .pace = 1 } }), 2);
        for (0..8) |_| _ = ui.key(s, 0x7f, .{});
        t.type_(word);
        ui.status = "";
        try expect(ui.key(s, '\r', .{}));
        try expect(ui.status.len > 0);
        try equal(107, Timeline.tempoOf(s, 1));
    }
    // P is for the place where the song would begin, and so is a device. The knob above
    // turns the tempo of that place.
    clicks(t, .{ x(t, 8 * bar), lane - 14 }, 1);
    try equal(8 * bar, s.time.start);
    try expect(ui.key(s, 'p', .{}));
    try equal(2, s.time.tempos.items.len);
    try equal(8 * bar, s.time.tempos.items[1].at);
    ui.draw(s);
    const knob = try t.spot(.tempo);
    t.drag(knob, .{ knob[0], knob[1] - 20 });
    try expect(Timeline.tempoOf(s, 2) > 107 and Timeline.tempoOf(s, 1) == 107 and s.engine.tempo.load(.monotonic) == 130);
    clicks(t, knob, 2);
    try equal(2, ui.typing.tempo);
    for (0..8) |_| _ = ui.key(s, 0x7f, .{});
    t.type_("150.5");
    try expect(ui.key(s, '\r', .{}));
    try equal(150.5, Timeline.tempoOf(s, 2));
    clicks(t, .{ x(t, 10 * bar), lane - 14 }, 1);
    try equal(10 * bar, s.time.start);
    _ = try d.link(.{ .time = .tempo }, .{ 0xb0, 50 }, null);
    for ([_]u8{ 127, 0 }) |v| d.say(Desk.knobs, &.{ 0xb0, 50, v });
    try equal(3, s.time.tempos.items.len);
    try equal(150.5, Timeline.tempoOf(s, 3));
    clicks(t, .{ x(t, 12 * bar), lane - 14 }, 1);
    try equal(12 * bar, s.time.start);
    ui.command(s, .add_tempo);
    try equal(4, s.time.tempos.items.len);
    // Delete is about the tempo that was touched, and not about the clips.
    try expect(ui.key(s, 0x1b, .{}));
    ui.draw(s);
    clicks(t, try t.spot(.{ .timeline = .{ .pace = 3 } }), 1);
    try expect(ui.key(s, 0x7f, .{}));
    try equal(3, s.time.tempos.items.len);
    try equal(12 * bar, s.time.tempos.items[2].at);
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
    // The first one stays.
    clicks(t, .{ x(t, bar), lane }, 1);
    _ = ui.key(s, 0x7f, .{});
    try equal(3, s.time.tempos.items.len);
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
    try whole(s);
}
test "normalize follows elapsed time through tempo changes, trims and repeated passes" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    s.engine.tempo.store(120, .monotonic);
    const spot = Spot{ .strip = try s.addTrack(.audio), .scene = 0 };
    const frames = try alloc.alloc(Pair, 4 * 48000);
    @memset(frames, @splat(0));
    frames[72000] = @splat(0.125);
    frames[120000] = @splat(0.25);
    frames[156000] = @splat(0.5);
    // Even this small excess over full scale needs attenuation.
    frames[180000] = @splat(1.00001);
    try s.addSound(spot, try .init(alloc, "Peaks.wav", 48000, frames));
    s.sound().?.warp = .off;
    s.sound().?.loop = true;
    s.setLength(16);
    const id = try Timeline.add(s, spot.strip, bar, s.at(spot).?, bar);
    try t.click(.{ .view = .timeline });
    try Timeline.show(s, id);
    _ = try Timeline.addTempo(s, bar, 120);
    const point_index = try Timeline.addTempo(s, bar + bar / 2, 60);
    // Two beats at 120, then two at 60, play three seconds of the file.
    t.ui.command(s, .normalize);
    try equal(12, s.sound().?.gain);
    // Slowing down gradually over the first two beats adds about 0.386 s.
    Timeline.setRamp(s, point_index, true);
    t.ui.command(s, .normalize);
    try equal(6, s.sound().?.gain);
    // The third beat alone plays from about 1.386 s to 2.386 s.
    try Timeline.trim(s, id, bar + bar / 2, bar + 3 * bar / 4);
    t.ui.command(s, .normalize);
    try equal(18, s.sound().?.gain);
    // The entire next pass runs at 60 and reaches the last peak.
    try Timeline.trim(s, id, bar + bar / 2, 3 * bar);
    t.ui.command(s, .normalize);
    try equal(-1, s.sound().?.gain);
    try equal(0, s.at(spot).?.body.sound.gain);
}
test "normalize maps reversed comp sections and warp pins to source frames" {
    const Tape = Module.Tape;
    const frames = try alloc.alloc(Pair, 3 * 48000);
    @memset(frames, @splat(0));
    frames[24000] = @splat(0.25);
    frames[60000] = @splat(0.5);
    frames[72000] = @splat(0.75);
    frames[120000] = @splat(1.5);
    var c = Tape.Clip{ .comp = .one(.{ .sound = try .init(alloc, "Takes.wav", 48000, frames) }) };
    defer c.comp.release();
    try c.comp.put(bar / 2, null, Tape.Comp.silence);
    const course = @import("../../rack/tempo.zig").Course{ .base = 120, .steps = &.{.{ .at = bar / 2, .bpm = 60 }} };
    // Forward the first half lasts one second. In reverse it plays last and lasts two.
    try equal(0.25, c.loudestBetween(course, 0, 0, bar));
    c.reverse = true;
    try equal(0.75, c.loudestBetween(course, 0, 0, bar));
    // With warping both directions stop just short of frame 72000.
    c.warp = .repitch;
    c.comp.takes[0].pins = try Tape.Pins.create(alloc, &.{ .{ .frame = 0, .at = 0 }, .{ .frame = 72000, .at = 48000 } });
    try equal(0.5, c.loudestBetween(course, 0, 0, bar));
    c.reverse = false;
    try equal(0.5, c.loudestBetween(course, 0, 0, bar));
}
test "tempo ramp buttons change only their incoming segment and undo as one gesture" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    _ = try Timeline.addTempo(s, 4 * bar, 180);
    _ = try Timeline.addTempo(s, 8 * bar, 80);
    try s.history.mark(s);
    try t.gone(.{ .timeline = .{ .ramp = 0 } });
    try t.click(.{ .timeline = .{ .ramp = 1 } });
    try equal(1, ui.timeline.paced.?);
    try equal(150, Timeline.bpmAt(s, 2 * bar));
    try equal(180, Timeline.bpmAt(s, 6 * bar));
    ui.command(s, .undo);
    try equal(120, Timeline.bpmAt(s, 2 * bar));
    ui.command(s, .redo);
    try equal(150, Timeline.bpmAt(s, 2 * bar));
    try t.click(.{ .timeline = .{ .ramp = 2 } });
    try equal(130, Timeline.bpmAt(s, 6 * bar));
    try t.click(.{ .timeline = .{ .ramp = 1 } });
    try equal(120, Timeline.bpmAt(s, 2 * bar));
    try equal(130, Timeline.bpmAt(s, 6 * bar));
    // Even when the transition label cannot fit, the point still accepts Shift+P.
    ui.timeline.per = 20.0 / @as(comptime_float, bar);
    try t.gone(.{ .timeline = .{ .ramp = 2 } });
    try t.click(.{ .timeline = .{ .pace = 2 } });
    try expect(ui.key(s, 'P', .{ .shift = true }));
    try equal(180, Timeline.bpmAt(s, 6 * bar));
    try equal(2, s.time.tempos.items.len);
    try whole(s);
}
test "adding a tempo point in the ruler splits a ramp at its interpolated BPM" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    _ = try Timeline.addTempo(s, 4 * bar, 180);
    try t.click(.{ .timeline = .{ .ramp = 1 } });
    const lane = View.shape(ui).ruler.y + View.flags + View.brace + View.digits + View.paces / 2;
    clicks(t, .{ point(t, 0, 2 * bar, .title)[0], lane }, 2);
    try equal(1, ui.typing.tempo);
    try same("150", ui.text.text());
    try expect(ui.key(s, '\r', .{}));
    try equal(2, s.time.tempos.items.len);
    for (s.time.tempos.items) |p| try expect(p.ramp);
    try equal(135, Timeline.bpmAt(s, bar));
    try equal(165, Timeline.bpmAt(s, 3 * bar));
    try whole(s);
}
test "the picture is closer, farther, taller, and follows the song" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const v = &t.ui.timeline;
    // All of the song, what is marked, and what was there before.
    clicks(t, point(t, 0, 4 * bar, .title), 1);
    const first = [2]f64{ v.from, v.per };
    try expect(t.ui.key(s, 'z', .{}));
    t.ui.draw(s);
    try expect(v.per > 3 * first[1]);
    try expect(v.from > 2 * bar and v.from < 3 * bar);
    try expect(t.ui.key(s, 'x', .{}));
    try equal(first, [2]f64{ v.from, v.per });
    for (0..40) |_| try expect(t.ui.key(s, '+', .{}));
    t.ui.draw(s);
    for (0..80) |_| try expect(t.ui.key(s, '-', .{}));
    t.ui.draw(s);
    try expect(t.ui.key(s, 'w', .{}));
    try equal(0, v.from);
    // Fingers that move apart look closer there, and over the heads they make the
    // tracks taller.
    const f = View.shape(t.ui).field;
    const wide = v.per;
    t.ui.zoom(s, f.x + 100, f.y + 10, 2);
    try expect(@abs(v.per - 2 * wide) < 1e-9);
    const tall = v.tall;
    t.ui.zoom(s, f.x - 20, f.y + 10, 1.5);
    try expect(v.tall > tall);
    for (0..40) |_| t.ui.zoom(s, f.x - 20, f.y + 10, 1.5);
    t.ui.draw(s);
    // Now there is more than fits, and the wheel goes down.
    t.ui.wheel(s, f.x + 50, f.y + 50, 0, 200);
    try equal(200, v.under);
    // A click on what is only half in sight does not pull the picture away from under
    // the mouse.
    v.under = 5;
    clicks(t, .{ point(t, 0, 4 * bar, .title)[0], f.y + 2 }, 1);
    try equal(block(t, 0, 1).id, s.time.open.?);
    try equal(5, v.under);
    t.ui.wheel(s, f.x + 50, f.y + 50, 0, 9000);
    t.ui.draw(s);
    try expect(v.under < 9000);
    for (0..40) |_| t.ui.zoom(s, f.x - 20, f.y + 10, 0.5);
    t.ui.draw(s);
    try equal(0, v.under);
    // Then a plain wheel goes through the song.
    t.ui.wheel(s, f.x + 50, f.y + 20, 0, 300);
    try expect(v.from > 0);

    // The song leaves the picture, and that goes on.
    try expect(t.ui.key(s, 'w', .{}));
    for (0..6) |_| try expect(t.ui.key(s, '+', .{}));
    try expect(t.ui.key(s, 0xf729, .{}));
    t.ui.draw(s);
    try equal(0, v.from);
    try t.click(.play);
    for (0..20) |_| {
        t.render(bar * per / 512 / 4);
        t.ui.draw(s);
    }
    const now: f64 = @floatFromInt(Timeline.place(s));
    try expect(v.from > 0 and now >= v.from and now < v.from + @as(f64, @floatFromInt(f.w * 2)) / v.per);
    // Whoever has scrolled away stays there.
    t.ui.wheel(s, f.x + 50, f.y + 20, -100_000, 0);
    t.ui.draw(s);
    for (0..4) |_| {
        t.render(bar * per / 512 / 4);
        t.ui.draw(s);
    }
    try equal(0, v.from);
    try t.click(.{ .timeline = .follow });
    try expect(!v.follow);
}
test "PLAY on the timeline means the timeline, and the grid takes tracks from it" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    // The grid has the first track, and the song stands still.
    s.launch(.{ .strip = 0, .scene = 0 });
    s.engine.playing.store(false, .release);
    t.ui.visit(s, .grid);
    try t.click(.play);
    t.render(4);
    try expect(s.astray(0) and !s.astray(2));
    try t.click(.play);
    t.render(40);
    // The rest of the timeline goes on, so the grid keeps what it has.
    t.ui.visit(s, .timeline);
    try expect(View.away(s, 0));
    try t.click(.play);
    try expect(s.astray(0));
    _ = try t.spot(.{ .timeline = .back_all });
    try t.click(.{ .timeline = .{ .back = 0 } });
    try expect(!s.astray(0));
    try t.gone(.{ .timeline = .{ .back = 0 } });
    try t.gone(.{ .timeline = .back_all });
    try t.click(.play);
    t.render(40);
    // Once the grid has all of them, nothing is grey, and PLAY gives them back.
    for ([_]usize{ 0, 2 }) |i| s.launch(.{ .strip = i, .scene = 0 });
    s.engine.playing.store(false, .release);
    t.render(40);
    try expect(s.astray(0) and s.astray(2));
    try expect(!View.away(s, 0) and Timeline.returns(s));
    try t.gone(.{ .timeline = .back_all });
    try expect(t.ui.key(s, ' ', .{}));
    try expect(s.engine.playing.load(.monotonic));
    try expect(s.follows(0) and s.follows(2));
    try t.click(.play);
    t.render(40);
    // Return plays what is open, from where it begins.
    clicks(t, point(t, 0, 4 * bar, .title), 1);
    clicks(t, .{ point(t, 0, 0, .title)[0], View.shape(t.ui).ruler.y + 30 }, 1);
    try equal(0, s.time.start);
    try expect(t.ui.key(s, '\r', .{}));
    try expect(s.engine.playing.load(.monotonic));
    t.render(1);
    try equal(3 * bar, @divFloor(Timeline.place(s), bar) * bar);
    // B, the menu and the button in the bar above do the same.
    s.launch(.{ .strip = 0, .scene = 0 });
    try expect(t.ui.key(s, 'b', .{}));
    try expect(!s.astray(0));
    s.launch(.{ .strip = 0, .scene = 0 });
    t.ui.command(s, .to_timeline);
    try expect(!s.astray(0));
    s.launch(.{ .strip = 0, .scene = 0 });
    try t.click(.{ .timeline = .back_all });
    try expect(!s.astray(0));
}
test "WRITE brings what is launched onto the timeline, and one undo takes it back" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    t.ui.command(s, .all);
    t.ui.command(s, .delete);
    try expect(Timeline.empty(s));
    try t.click(.{ .timeline = .write });
    try expect(s.chronicle.on() and std.mem.startsWith(u8, t.ui.status, "WRITE waits"));
    t.ui.visit(s, .grid);
    try t.click(.{ .scene = 0 });
    for (0..4 * bar * per / 512) |k| {
        t.render(1);
        _ = t.ui.tick(s);
        // The timeline shows it while it grows.
        if (k % 100 == 50) {
            try expect(s.chronicle.state == .writes and !std.mem.startsWith(u8, t.ui.status, "WRITE waits"));
            t.ui.visit(s, .timeline);
            t.ui.draw(s);
            t.ui.visit(s, .grid);
        }
    }
    try t.click(.{ .timeline = .write });
    for (0..200) |_| {
        t.render(1);
        _ = t.ui.tick(s);
    }
    try expect(!s.chronicle.on() and t.ui.status.len > 0);
    try expect(s.strips.items[0].line.items.len == 1 and s.strips.items[2].line.items.len == 1);
    try equal(0, block(t, 0, 0).at);
    try expect(block(t, 0, 0).long >= 4 * bar - 200);
    // The next one is the performance as a whole.
    t.ui.command(s, .undo);
    try expect(Timeline.empty(s));
    t.ui.command(s, .redo);
    try expect(!Timeline.empty(s));
    try whole(s);
}
/// Time goes by as it does in front of the window.
fn pass(t: Test, ticks: i64) void {
    var left = ticks * per;
    while (left > 0) : (left -= 512) {
        t.render(1);
        _ = t.ui.tick(t.s);
    }
}
/// REC once more, and all of it is on the timeline.
fn enough(t: Test) !void {
    try expect(t.s.trail.state == .on);
    try expect(t.ui.key(t.s, 'r', .{}));
    pass(t, bar);
    try expect(!t.s.trail.on() and !t.s.recording() and t.s.engine.playing.load(.monotonic));
    try whole(t.s);
}
test "REC on the timeline makes a clip where nothing lies, and one undo takes it back" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    s.snap = false;
    clicks(t, point(t, 1, 0, .body), 1);
    try expect(s.open.strip == 1 and s.time.open == null);
    try t.click(.keyboard);
    try t.click(.record);
    // The line at the foot says who records, and what ends that.
    var room: [160]u8 = undefined;
    try expect(s.trail.state == .on and s.recording() and s.engine.playing.load(.monotonic));
    try equal(0, t.ui.status.len);
    try expect(std.mem.startsWith(u8, View.records(s, &room), "Records ") and std.mem.indexOf(u8, View.records(s, &room), "loop") == null);
    pass(t, 1000);
    try lies(s, 1, &.{});
    // It is there as soon as a key is down, and the editor shows it.
    try expect(t.ui.key(s, 'a', .{}));
    pass(t, 480);
    try lies(s, 1, &.{.{ 0, 2 * bar, 0 }});
    try equal(block(t, 1, 0).id, s.time.open.?);
    try equal(0, block(t, 1, 0).leaf.slot.body.notes.clip.count);
    t.ui.draw(s);
    t.ui.release(s, 'a');
    pass(t, 100);
    try equal(1, block(t, 1, 0).leaf.slot.body.notes.clip.count);
    pass(t, bar);
    try expect(t.ui.key(s, 'd', .{}));
    pass(t, 240);
    t.ui.release(s, 'd');
    // The key means a note while the keyboard plays, and REC without it.
    try t.click(.keyboard);
    try enough(t);
    try lies(s, 1, &.{.{ 0, 2 * bar, 0 }});
    const c = &block(t, 1, 0).leaf.slot.body.notes.clip;
    try equal(2, c.count);
    try expect(c.played[0].start > 950 and c.played[0].start < 1100 and c.played[0].length > 400 and c.played[0].length < 560);
    try equal(4, @as(i32, c.played[1].pitch) - c.played[0].pitch);
    // All of that is one step.
    t.ui.command(s, .undo);
    try lies(s, 1, &.{});
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
    try whole(s);
    t.ui.command(s, .redo);
    try lies(s, 1, &.{.{ 0, 2 * bar, 0 }});
    try equal(2, block(t, 1, 0).leaf.slot.body.notes.clip.count);
}
/// One more audio track, which records what the other one plays.
fn mike(t: Test) !usize {
    const i = try t.s.addTrack(.audio);
    try Recorder.setSource(t.s, i, .{ .track = 2 });
    // The sound that is there goes round without an end.
    try Timeline.trim(t.s, block(t, 2, 0).id, 0, 8 * bar);
    try t.s.history.mark(t.s);
    return i;
}
test "each time around the loop is a take, and the window says so" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const i = try mike(t);
    Timeline.repeat(s, 0, bar);
    Timeline.toggleLoop(s);
    try t.click(.{ .arm = i });
    try expect(s.strips.items[i].armed);
    try t.click(.record);
    var room: [160]u8 = undefined;
    try expect(std.mem.indexOf(u8, View.records(s, &room), "each time around a take") != null);
    // It is seen while it comes in, and is no clip yet.
    for (0..7) |_| {
        pass(t, @divExact(bar, 2));
        t.ui.draw(s);
        try expect(Session.Trail.coming(s, i, 0) != null);
        try lies(s, i, &.{});
    }
    try enough(t);
    try lies(s, i, &.{.{ 0, bar, 0 }});
    const comp = &block(t, i, 0).leaf.slot.body.sound.comp;
    try equal(4, comp.count);
    // The last one was broken off, so the one before is heard.
    try equal(2, comp.chosen);
    try expect(std.mem.startsWith(u8, t.ui.status, "Each time around is a take"));
    try expect(!s.trail.news);
    // CLIP shows them.
    clicks(t, point(t, i, @divExact(bar, 2), .body), 1);
    try expect(s.sound() != null and t.ui.tab == .clip);
    t.ui.draw(s);
    _ = try t.spot(.{ .takes = .record });
    try t.click(.{ .takes = .record });
    try expect(std.mem.startsWith(u8, t.ui.status, "On the timeline, REC records takes"));
    // It is one step, and arming belongs to none.
    t.ui.command(s, .undo);
    try lies(s, i, &.{});
    try expect(s.strips.items[i].armed);
}
test "the CLIP tab records onto an audio track of the timeline as well" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const i = try mike(t);
    t.ui.select(s, i);
    t.ui.tab = .clip;
    t.ui.low = true;
    try expect(s.slot() == null);
    // The upper one is in the bar above.
    const mine = struct {
        fn f(q: Test) ![2]i32 {
            q.ui.draw(q.s);
            for (q.ui.hits[0..q.ui.count]) |*h| if (h.action == .record and h.at.y > 100) return .{ h.at.x + 2, h.at.y + 2 };
            return error.NotOnScreen;
        }
    }.f;
    clicks(t, try mine(t), 1);
    try expect(s.trail.state == .on);
    pass(t, bar);
    clicks(t, try mine(t), 1);
    pass(t, bar);
    try expect(!s.trail.on());
    try equal(1, s.strips.items[i].line.items.len);
    try equal(0, block(t, i, 0).at);
    try expect(block(t, i, 0).long >= bar and block(t, i, 0).long < bar + 40);
    // STOP ends all of it.
    clicks(t, try mine(t), 1);
    pass(t, 1000);
    try t.click(.play);
    pass(t, bar);
    try expect(!s.trail.on() and !s.engine.playing.load(.monotonic));
    try whole(s);
}
test "REC on the timeline ends what the grid records, whatever is open by then" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const i = try mike(t);
    // Notes in the grid, and then somebody looks at an audio track of the timeline.
    t.ui.visit(s, .grid);
    s.show(.{ .strip = 1, .scene = 0 });
    try t.click(.record);
    try expect(s.capture and !s.trail.on());
    pass(t, 1000);
    t.ui.visit(s, .timeline);
    t.ui.select(s, i);
    try expect(s.recording());
    try t.click(.record);
    try expect(!s.recording() and s.time.front and t.ui.view == .timeline);
    for (s.strips.items[i].clips) |c| try expect(c == null);
    // The same with a sound, which ends with its bar.
    t.ui.visit(s, .grid);
    s.show(.{ .strip = i, .scene = 0 });
    try t.click(.record);
    pass(t, bar);
    try expect(s.recording());
    t.ui.visit(s, .timeline);
    try t.click(.record);
    try expect(s.time.front and !s.trail.on());
    pass(t, 2 * bar);
    try expect(!s.recording() and s.recorder.reels.items.len == 0);
    try expect(!s.at(.{ .strip = i, .scene = 0 }).?.recording());
    // Now it is the timeline's turn.
    try t.click(.record);
    try expect(s.trail.state == .on);
    pass(t, bar);
    try enough(t);
}
test "REC says why it does not begin" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const says = struct {
        fn f(q: Test, text: []const u8) !void {
            q.ui.status = "";
            try q.click(.record);
            try expect(!q.s.trail.on() and !q.s.recording() and !q.s.engine.playing.load(.monotonic));
            errdefer std.debug.print("{s}\n", .{q.ui.status});
            try expect(std.mem.startsWith(u8, q.ui.status, text));
        }
    }.f;
    // Nobody has said what it records.
    t.ui.select(s, 2);
    try says(t, "Choose what this track records");
    try t.click(.{ .add_track = .back });
    t.ui.select(s, 3);
    try expect(s.strip().sort() == .back);
    try says(t, "Nothing here records");
    t.ui.select(s, 1);
    Timeline.repeat(s, 0, bar);
    try expect(!s.time.loop.on);
    Timeline.togglePunch(s);
    s.time.start = 2 * bar;
    try says(t, "The song is behind the end of PUNCH");
    s.time.start = 0;
    try t.click(.record);
    try expect(s.trail.state == .on);
    // It ends by itself behind that, and the song goes on.
    pass(t, 3 * bar);
    try expect(!s.trail.on() and s.engine.playing.load(.monotonic));
}
test "devices record on the timeline, and PUNCH tells playback only while that goes on" {
    const t = try init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    const i = try mike(t);
    const targets = [_]Remote.Target{ .record, .{ .arm = s.strips.items[i].module.id }, .{ .time = .punch } };
    for (targets, 0..) |to, k| _ = try d.link(to, .{ 0xb0, @intCast(20 + k) }, null);
    const tap = struct {
        fn f(desk: Desk, k: u8) void {
            desk.say(Desk.knobs, &.{ 0xb0, 20 + k, 127 });
            desk.say(Desk.knobs, &.{ 0xb0, 20 + k, 0 });
        }
    }.f;
    const punches = struct {
        fn f(q: *const Session) bool {
            const part: @import("../../rack/engine.zig").Loop = @bitCast(q.engine.punch.load(.acquire));
            return part.to > 0;
        }
    }.f;
    Timeline.repeat(s, bar, 2 * bar);
    tap(d, 1);
    try expect(s.strips.items[i].armed);
    tap(d, 2);
    try expect(s.time.punch and !punches(s));
    tap(d, 0);
    try expect(s.trail.state == .on and punches(s));
    // The lamp of the button is on.
    try equal(1, Remote.current(s, .record));
    pass(t, @divExact(3 * bar, 2));
    // It counts at once, also while something is recorded.
    tap(d, 2);
    try expect(!s.time.punch and !punches(s));
    tap(d, 2);
    try expect(punches(s));
    tap(d, 0);
    pass(t, bar);
    try expect(!s.trail.on() and s.time.punch and !punches(s));
    try equal(0, Remote.current(s, .record));
    // Only what was between the ends.
    try expect(s.strips.items[i].line.items.len > 0);
    for (s.strips.items[i].line.items) |*b| try expect(b.at >= bar and b.end() <= 2 * bar);
    try whole(s);
}
test "an empty timeline takes all scenes of the grid at once" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    _ = try s.addTrack(.midi);
    s.show(.{ .strip = 0, .scene = 0 });
    s.setLength(32);
    try s.newClip(.{ .strip = 1, .scene = 2 });
    try t.click(.{ .view = .timeline });
    try t.click(.{ .timeline = .lay_out });
    try lies(s, 0, &.{.{ 0, 2 * bar, 0 }});
    try equal(1, s.strips.items[1].line.items.len);
    try equal(2 * bar, block(t, 1, 0).at);
    var little: [8]u8 = undefined;
    try equal(2, s.time.marks.items.len);
    for ([_][]const u8{ "Scene 1", "Scene 3" }, 0..) |name, i| try same(name, Timeline.markName(s, i, &little));
    try t.gone(.{ .timeline = .lay_out });
    try expect(s.follows(0) and s.follows(1));
    // One scene goes behind what is there, also from the grid.
    try t.click(.{ .view = .grid });
    s.show(.{ .strip = 0, .scene = 0 });
    const end = Timeline.end(s);
    t.ui.command(s, .add_scene);
    try expect(t.ui.status.len > 0);
    try equal(end, s.strips.items[0].line.items[1].at);
    s.show(.{ .strip = 0, .scene = 9 });
    t.ui.command(s, .add_scene);
    try expect(t.ui.status.len > 0);
    try equal(end + 2 * bar, Timeline.end(s));
}
test "clips and tracks of the timeline get names, and what is open is what is changed" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    clicks(t, point(t, 0, bar, .title), 1);
    t.ui.command(s, .rename);
    t.type_("Riff");
    try expect(t.ui.key(s, '\r', .{}));
    try same("Riff", block(t, 0, 0).leaf.slot.name.text());
    try expect(block(t, 0, 1).leaf.slot.name.len == 0 and s.at(.{ .strip = 0, .scene = 0 }).?.name.len == 0);
    var buf: [96]u8 = undefined;
    try expect(std.mem.endsWith(u8, View.titleOf(s, "Drift", &buf), "bar 1 · Riff"));
    // Its length is that of the clip. The block stays as it is, and goes round.
    t.ui.draw(s);
    s.setLength(16);
    t.ui.mark(s);
    try equal(bar, block(t, 0, 0).leaf.slot.length());
    try equal(2 * bar, block(t, 0, 0).long);
    try equal(2 * bar, block(t, 0, 1).leaf.slot.length());
    // Without an open clip the name is that of the track.
    clicks(t, point(t, 1, bar, .body), 1);
    t.ui.command(s, .rename);
    t.type_("Lead");
    try expect(t.ui.key(s, '\r', .{}));
    try same("Lead", s.strips.items[1].name.text());
    // The heads of the tracks are those of the grid.
    try t.click(.{ .header = 0 });
    try equal(0, s.open.strip);
    try t.pull(.{ .header = 0 }, .{ .header = 1 });
    try same("Lead", s.strips.items[0].name.text());
    try equal(2, s.strips.items[1].line.items.len);
    const channel = s.strips.items[1].channel;
    try t.click(.{ .choice = .{ .setting = .{ .id = channel.id, .index = 2 }, .by = 1 } });
    try equal(1, channel.get(2));
    const at = try t.spot(.{ .knob = .{ .id = channel.id, .index = 0 } });
    t.drag(at, .{ at[0] - 400, at[1] });
    try equal(0, channel.get(0));
    try t.click(.{ .add_track = .audio });
    try equal(4, s.strips.items.len);
    try expect(t.ui.view == .timeline and s.time.front);
    try whole(s);
}
test "the arrows walk over the clips and the tracks of the timeline" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    clicks(t, point(t, 0, 0, .title), 1);
    const option = Ui.Mods{ .option = true };
    try expect(t.ui.key(s, 0xf703, option));
    try equal(block(t, 0, 1).id, s.time.open.?);
    try expect(t.ui.key(s, 0xf703, option));
    try equal(block(t, 0, 1).id, s.time.open.?);
    try expect(t.ui.key(s, 0xf701, option));
    try expect(t.ui.key(s, 0xf701, option));
    try equal(2, s.open.strip);
    try range(t, 3 * bar, 3 * bar, 2, 2);
    try expect(t.ui.key(s, 0xf702, option));
    try equal(block(t, 2, 0).id, s.time.open.?);
    // Without anything marked they move the mark.
    clicks(t, point(t, 1, 4 * bar, .body), 1);
    try expect(t.ui.key(s, 0xf702, .{}));
    try equal(3 * bar, s.time.start);
    try expect(t.ui.key(s, 0xf700, .{}));
    try range(t, 3 * bar, 3 * bar, 0, 0);
    // What can be seen changes with what it sticks to.
    const View_ = View;
    for (0..5) |_| try t.click(.{ .timeline = .step });
    try same("SNAP OFF", View_.stepName(t.ui));
    try expect(t.ui.key(s, 0xf703, .{}));
    try equal(3 * bar + 1, s.time.start);
    try t.click(.{ .timeline = .step });
    try same("SNAP AUTO", View_.stepName(t.ui));
}
test "the metronome is switched, made softer and counts, with the mouse, the keys and a device" {
    const t = try init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    const ui = t.ui;
    const step = s.history.count;
    // A hand that trembles does not change its level.
    const p = try t.spot(.click);
    t.drag(p, .{ p[0] + 1, p[1] - 1 });
    try expect(s.time.click.on and s.time.click.level == 0 and ui.status.len > 0);
    try expect(s.engine.click.on.load(.monotonic));
    t.drag(p, .{ p[0], p[1] + 40 });
    try expect(s.time.click.on and s.time.click.level == -10);
    try same("The metronome is at -10 dB.", ui.status);
    t.drag(p, .{ p[0], p[1] + 400 });
    try equal(-24, s.time.click.level);
    _ = ui.key(s, 'c', .{});
    try expect(!s.time.click.on);
    t.drag(p, .{ p[0], p[1] - 400 });
    try expect(!s.time.click.on and s.time.click.level == 6);
    ui.command(s, .click);
    try expect(s.time.click.on);
    // None of that is a step to take back.
    try equal(step, s.history.count);
    for ([_]u8{ 1, 2, 0 }) |n| {
        try t.click(.count);
        try equal(n, s.time.click.bars);
        try expect(ui.status.len > 0);
    }
    _ = ui.key(s, 'C', .{ .shift = true });
    try equal(1, s.time.click.bars);
    // With the computer's keys as a piano, C has another meaning.
    ui.keys.on = true;
    _ = ui.key(s, 'c', .{});
    try expect(s.time.click.on);
    ui.keys.on = false;
    // In map mode they are chosen, and then a device does the same.
    ui.command(s, .map);
    try t.click(.click);
    try equal(Remote.Target{ .time = .click }, ui.map.chosen.?);
    try t.click(.count);
    try equal(Remote.Target{ .time = .count }, ui.map.chosen.?);
    ui.command(s, .map);
    _ = try d.link(.{ .time = .click }, .{ 0xb0, 40 }, null);
    _ = try d.link(.{ .time = .count }, .{ 0xb0, 41 }, null);
    for ([_]u8{ 40, 41 }) |n| for ([_]u8{ 127, 0 }) |v| d.say(Desk.knobs, &.{ 0xb0, n, v });
    try expect(!s.time.click.on and s.time.click.bars == 2);
    // The bars are counted on the screen, and the line comes from there.
    s.time.start = 4 * bar;
    Timeline.tell(s);
    t.ui.draw(s);
    try t.click(.record);
    pass(t, bar / 2);
    try expect(s.engine.where() == null and Timeline.counted(s) != null);
    ui.draw(s);
    pass(t, 2 * bar);
    try expect(s.engine.where() != null and Timeline.counted(s) == null);
    try t.click(.play);
    pass(t, 100);
}
test "devices play, loop, write and walk on the timeline, and their lamps say so" {
    const t = try init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    const track = s.strips.items[0].module.id;
    const targets = [_]Remote.Target{ .{ .time = .loop }, .{ .time = .punch }, .{ .time = .write }, .{ .time = .back }, .{ .time = .before }, .{ .time = .after }, .{ .time = .mark }, .{ .home = track } };
    for (targets, 0..) |to, i| _ = try d.link(to, .{ 0xb0, @intCast(20 + i) }, null);
    const tap = struct {
        fn f(desk: Desk, i: u8) void {
            desk.say(Desk.knobs, &.{ 0xb0, 20 + i, 127 });
            desk.say(Desk.knobs, &.{ 0xb0, 20 + i, 0 });
        }
    }.f;
    tap(d, 0);
    try expect(s.time.loop.on);
    tap(d, 0);
    try expect(!s.time.loop.on);
    tap(d, 1);
    try expect(s.time.punch);
    tap(d, 1);
    s.time.start = 4 * bar;
    tap(d, 6);
    try equal(1, s.time.marks.items.len);
    try equal(4 * bar, s.time.marks.items[0].at);
    tap(d, 4);
    try equal(0, s.time.start);
    tap(d, 5);
    try equal(4 * bar, s.time.start);
    s.launch(.{ .strip = 0, .scene = 0 });
    s.launch(.{ .strip = 2, .scene = 0 });
    try expect(s.astray(0) and s.astray(2));
    tap(d, 7);
    try expect(!s.astray(0) and s.astray(2));
    tap(d, 3);
    try expect(!s.astray(2));
    tap(d, 2);
    try expect(s.chronicle.on());
    // All of them come back with the song, under their names.
    const text = try written(s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    for (targets) |to| {
        const l = again.remote.find(if (to == .home) .{ .home = again.strips.items[0].module.id } else to) orelse return error.TestExpectedEqual;
        try expect(l.from.number >= 20);
        var room: [64]u8 = undefined;
        var more: [96]u8 = undefined;
        try expect(Ui.Map.nameOf(s, to, &room).len > 0);
        try expect(Ui.Map.placeOf(s, to, &more).len > 0);
    }
}
test "the export of the timeline is as long as that, and shows its marks" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const Bounce = @import("../bounce.zig");
    _ = try Timeline.mark(s, 2 * bar, .from("Verse"));
    var room: [Session.scenes]Bounce.Part = undefined;
    // What plays is what PLAY would begin with.
    try equal(Bounce.Part{ .from = 0, .ticks = 5 * bar }, (try Bounce.plan(s, &room, null))[0]);
    for ([_]usize{ 0, 2 }) |i| s.launch(.{ .strip = i, .scene = 0 });
    s.engine.playing.store(false, .release);
    t.render(4);
    try equal(Bounce.Part{ .from = 0, .ticks = 5 * bar }, (try Bounce.plan(s, &room, null))[0]);
    t.ui.visit(s, .grid);
    try equal(Bounce.Part{ .ticks = 2 * bar }, (try Bounce.plan(s, &room, null))[0]);
    _ = s.bounce.set(.what, 4);
    try equal(Bounce.Part{ .from = 0, .ticks = 5 * bar }, (try Bounce.plan(s, &room, null))[0]);
    _ = s.bounce.set(.what, 5);
    Timeline.repeat(s, bar, 4 * bar);
    try equal(Bounce.Part{ .from = bar, .ticks = 3 * bar }, (try Bounce.plan(s, &room, null))[0]);
    Timeline.repeat(s, 9 * bar, 12 * bar);
    try std.testing.expectError(error.NothingToExport, Bounce.plan(s, &room, null));
    // The open clip is that of the page.
    _ = s.bounce.set(.what, 2);
    try equal(Bounce.Part{ .scene = 0, .ticks = 2 * bar }, (try Bounce.plan(s, &room, null))[0]);
    t.ui.visit(s, .timeline);
    clicks(t, point(t, 0, 4 * bar, .title), 1);
    try equal(Bounce.Part{ .from = 3 * bar, .ticks = 2 * bar }, (try Bounce.plan(s, &room, null))[0]);
    // All of them are drawn, also what lies between two marks that are almost one.
    _ = try Timeline.mark(s, 2 * bar + 1, .{});
    Timeline.repeat(s, bar, 4 * bar);
    t.ui.tab = .bounce;
    for ([_]i32{ 0, 4, 5, 1, 2, 3 }) |what| {
        _ = s.bounce.set(.what, what);
        t.ui.draw(s);
    }
}
test "everything about the timeline stays inside of a window of any size" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    for (0..3) |_| _ = try s.addTrack(.back);
    for (0..6) |i| {
        const k = try s.addTrack(.midi);
        _ = try Timeline.add(s, k, @intCast(i * 700), s.at(.{ .strip = 0, .scene = 0 }).?, bar * @as(i64, @intCast(i + 1)));
    }
    for (0..12) |i| _ = try Timeline.mark(s, @intCast(i * i * bar), if (i % 2 == 0) .from("A place with quite a long name") else .{});
    for (0..12) |i| _ = try Timeline.addTempo(s, @intCast(i * i * 900), 100.25 + @as(f64, @floatFromInt(i * 17)));
    Timeline.repeat(s, 3 * bar, 9 * bar);
    Timeline.toggleLoop(s);
    // Notes and a sound come in, for the third time around by now.
    const i = try mike(t);
    s.strips.items[i].armed = true;
    s.arm();
    Timeline.repeat(s, 0, 1920);
    clicks(t, point(t, 1, 0, .body), 1);
    t.ui.keys.on = true;
    try s.record();
    try expect(t.ui.key(s, 'a', .{}));
    pass(t, 4300);
    try expect(s.trail.state == .on and Session.Trail.coming(s, i, 2) != null and s.trail.grown.items.len > 0);
    Timeline.repeat(s, 3 * bar, 9 * bar);
    s.launch(.{ .strip = 0, .scene = 0 });
    t.render(30);
    for ([_][2]i32{ .{ Screen.least.w, Screen.least.h }, .{ 1360, 820 }, .{ Screen.most.w, Screen.most.h }, .{ 1000, 2000 }, .{ 3000, 640 } }) |size| {
        t.ui.screen.resize(size[0], size[1]);
        for (0..24) |k| {
            t.ui.side = k & 1 == 0;
            t.ui.low = k & 2 == 0;
            t.ui.visit(s, .grid);
            t.ui.draw(s);
            t.ui.visit(s, .timeline);
            const v = &t.ui.timeline;
            v.tall = ([_]i32{ 24, 58, 220 })[k / 8];
            v.per = ([_]f64{ 0.00004, 0.02, 0.6 })[k % 3];
            v.under = if (k % 5 == 0) 9000 else 0;
            v.from = if (k % 7 == 0) 40 * bar else 0;
            if (k % 4 == 0) t.ui.command(s, .all) else v.range = .{ .from = bar, .to = bar, .first = 0, .last = 1 };
            t.ui.map.on = k % 6 == 5;
            t.ui.draw(s);
            try expect(t.ui.count < t.ui.hits.len);
            for (t.ui.hits[0..t.ui.count]) |*h| try expect(h.at.x >= 0 and h.at.y >= 0 and h.at.w > 0 and h.at.h > 0 and h.at.x + h.at.w <= size[0] and h.at.y + h.at.h <= size[1]);
        }
    }
}
test "whatever somebody does with the timeline on the screen, the song stays whole" {
    try gestures(1);
}
test "the same from a second start" {
    try gestures(2);
}
test "the same from a third start" {
    try gestures(3);
}
test "the same from a fourth start" {
    try gestures(4);
}
test "a frozen track, a group and timeline gestures still reopen after transcription" {
    try gestures(39);
}
fn borrowed(ui: *const Ui) bool {
    if (ui.recall) |r| if (r.listening) return true;
    return if (ui.warp_edit) |w| w.listening else false;
}
fn gestures(seed: u64) !void {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const desk = try Desk.init(t);
    defer desk.deinit();
    t.ui.browser.open = .empty;
    t.ui.browser.hear = false;
    // One more track, which records what the other one plays.
    s.strips.items[try mike(t)].armed = seed % 2 == 0;
    s.arm();
    // Later ones begin with a group of two tracks.
    if (seed > 2) _ = try Session.Groups.gather(s, Session.bit(1) | Session.bit(2));
    // And every third one with a frozen track.
    if (seed % 3 == 0) try @import("freeze_tests.zig").cool(t, 0);
    var prng = std.Random.DefaultPrng.init(seed);
    const r = prng.random();
    for (0..300) |n| {
        t.ui.wants = null;
        t.ui.asked = null;
        errdefer std.debug.print("after {d} of them\n", .{n});
        if (r.uintLessThan(usize, 12) == 0) t.ui.visit(s, r.enumValue(Ui.View)) else if (t.ui.view != .timeline and r.boolean()) t.ui.visit(s, .timeline);
        t.ui.draw(s);
        // Mostly something of the timeline itself.
        const only = t.ui.view == .timeline and r.uintLessThan(usize, 5) > 0;
        const hits = t.ui.hits[0..t.ui.count];
        const kind = r.uintLessThan(usize, std.enums.values(std.meta.Tag(View.Press)).len);
        const from = r.uintLessThan(usize, hits.len);
        const at = for (0..hits.len) |k| {
            const h = &hits[(from + k) % hits.len];
            if (!only or h.action == .timeline and @backingInt(h.action.timeline) == kind) break h.at;
        } else hits[from].at;
        const p = [2]i32{ at.x + r.uintLessThan(u31, @intCast(at.w)), at.y + r.uintLessThan(u31, @intCast(at.h)) };
        const over = t.ui.over(p[0], p[1]).?.action;
        if (over == .fold and std.meta.eql(over.fold, .{ .shelf = .plugins })) continue;
        t.ui.fine = r.uintLessThan(usize, 5) == 0;
        t.ui.twin = r.uintLessThan(usize, 5) == 0;
        switch (r.uintLessThan(usize, 12)) {
            0...3 => clicks(t, p, r.intRangeAtMost(usize, 1, 2)),
            4...7 => {
                // Over some places, with a look in between, and maybe to another page.
                t.ui.down(s, p[0], p[1], 1);
                for (0..r.intRangeAtMost(usize, 1, 3)) |_| {
                    // A click may have cleared the places until the next picture.
                    if (t.ui.count == 0) t.ui.draw(s);
                    const h = t.ui.hits[r.uintLessThan(usize, t.ui.count)].at;
                    const to = [2]i32{ h.x + @divTrunc(h.w, 2), h.y + @divTrunc(h.h, 2) };
                    t.ui.move(s, to[0], to[1]);
                    _ = t.ui.tick(s);
                    t.ui.draw(s);
                    if (r.uintLessThan(usize, 9) == 0) _ = t.ui.key(s, 0x1b, .{});
                }
                const to = [2]i32{ r.uintLessThan(u31, @intCast(t.ui.screen.w)), r.uintLessThan(u31, @intCast(t.ui.screen.h)) };
                t.ui.move(s, to[0], to[1]);
                t.ui.up(s, to[0], to[1]);
            },
            8, 9 => {
                const all = "\r ,.lfkbzxw+-\x7f\x1brn\tggpp";
                const ch = all[r.uintLessThan(usize, all.len)];
                _ = t.ui.key(s, if (r.boolean()) ch else 0xf700 + r.uintLessThan(u16, 4), .{ .text = &.{ch}, .shift = r.boolean(), .option = r.boolean() });
            },
            10 => {
                t.ui.wheel(s, p[0], p[1], r.intRangeAtMost(i32, -300, 300), r.intRangeAtMost(i32, -300, 300));
                t.ui.zoom(s, p[0], p[1], 3 * r.float(f64));
            },
            else => {
                const what = r.enumValue(Ui.Command);
                if (what != .search) t.ui.command(s, what);
            },
        }
        if (t.ui.typing == .search) t.ui.typing = .none;
        _ = t.ui.tick(s);
        if (s.chronicle.on() and r.boolean()) s.launchScene(r.uintLessThan(usize, 3));
        // Somebody plays along, and records that now and then.
        if (r.uintLessThan(usize, 20) == 0) t.ui.say(s.record());
        if (r.boolean()) _ = s.engine.inbox.push(.{ .time = 0, .port = Desk.keys, .on = r.uintLessThan(usize, 3) > 0, .pitch = 60 + r.uintLessThan(u7, 6), .velocity = 100 });
        if (r.uintLessThan(usize, 6) == 0) _ = s.engine.inbox.push(.{ .time = 0, .port = Desk.keys, .move = .{ .number = 1, .value = r.float(f32) } });
        t.render(if (s.trail.on()) r.uintLessThan(usize, 40) else r.uintLessThan(usize, 5));
        _ = t.ui.tick(s);
        // RECALL and the warp editor borrow a track while somebody listens to them.
        if (!borrowed(t.ui)) try whole(s);
        try groups.whole(s);
        try expect(s.time.front == (t.ui.view == .timeline) or t.ui.view == .rack or t.ui.view == .lab);
    }
    Session.Trail.settle(s);
    // A performance that is under way is in the file up to now.
    const text = try written(s);
    defer alloc.free(text);
    Session.Chronicle.settle(s);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    for (s.strips.items, again.strips.items) |*a, *b| {
        try equal(a.line.items.len, b.line.items.len);
        for (a.line.items, b.line.items) |*x, *y| try equal([3]i64{ x.at, x.long, x.from }, [3]i64{ y.at, y.long, y.from });
    }
    try whole(again);
}

test "mixed meter edits via mouse and keyboard, restores history, snaps and persists" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    Timeline.begin(s, 0);
    try t.click(.{ .timeline = .meter });
    try equal(2880, s.time.meters.at(0).end);
    Timeline.begin(s, 3000);
    for (0..4) |_| try expect(t.ui.key(s, 'y', .{}));
    try equal(5, s.time.meters.at(2880).meter);
    try equal(6240, s.time.meters.at(2880).end);
    try expect(t.ui.key(s, 'Y', .{ .shift = true }));
    try equal(1, s.time.meters.at(2880).meter);
    t.ui.command(s, .undo);
    try equal(5, s.time.meters.at(2880).meter);
    t.ui.command(s, .redo);
    try equal(1, s.time.meters.at(2880).meter);
    t.ui.command(s, .undo);
    try equal(5, s.time.meters.at(2880).meter);
    t.ui.timeline.step = 1;
    clicks(t, point(t, 1, 6190, .body), 1);
    try equal(6240, t.ui.timeline.range.from);
    clicks(t, point(t, 1, 6300, .body), 2);
    try equal(5, s.slot().?.clip.meter);
    try equal(14, s.slot().?.clip.steps);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const copy = try Project.read(alloc, 48000, text);
    defer copy.destroy();
    try expect(s.time.meters.same(&copy.time.meters));
    try equal(6240, copy.time.meters.at(6240).start);
    const off = try Project.fork(alloc, s, 48000);
    defer off.destroy();
    try expect(s.time.meters.same(&off.time.meters));
    try equal(3 * bar, block(t, 0, 1).at);
}

test "mixed meter sends the ruler to the audio thread for count-in, grid launches and compound clicks" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    try s.time.meters.set(0, 1);
    try s.time.meters.set(2880, 4);
    try s.time.meters.set(5760, 5);
    Timeline.tell(s);
    var sound: [128]Pair = undefined;
    s.engine.click.count.store(1, .release);
    s.engine.playing.store(true, .release);
    s.engine.render(&sound);
    try expect(s.engine.meters.current().same(&s.time.meters));
    try expect(s.engine.click.left.load(.acquire) <= 2880);
    try expect(s.engine.click.left.load(.acquire) > 2800);
    var click = @import("../../rack/click.zig"){};
    click.lookIn(&s.time.meters, 0, 1, 0, 9121, 0);
    try equal(13, click.waiting);
    for ([_]u64{ 0, 960, 1920, 2880, 4320, 5760, 6240, 6720, 7200, 7680, 8160, 8640, 9120 }, 0..) |frame, i| {
        try equal(frame, click.due[i].at);
        try equal(i == 0 or i == 3 or i == 5 or i == 12, click.due[i].first);
    }
    const ctx = @import("../../rack/signal.zig").Context{ .rate = 48000, .tempo = 120, .position = 9118, .increment = 0.04, .frames = 128, .jump = false, .playing = true, .meters = &s.time.meters };
    try equal(9120, Track.downbeat(&ctx).?.tick);
    try equal(50, Track.downbeat(&ctx).?.frame);
}

test "mixed meter MIDI file preserves multiple signatures interleaved with tempo changes" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    try s.time.meters.set(0, 1);
    try s.time.meters.set(2880, 5);
    try s.time.meters.set(6240, 7);
    _ = try Timeline.addTempo(s, 2880, 111);
    _ = try Timeline.addTempo(s, 4800, 98);
    var song = try @import("../papers.zig").collect(alloc, s, &t.ui.work, true, .midi);
    defer song.deinit();
    const midi = @import("theory").midi;
    const file = try midi.write(alloc, &song);
    defer alloc.free(file);
    var read = try midi.read(alloc, file);
    defer read.deinit();
    try equal(3, read.meter.?.beats);
    try equal(2, read.signatures.items.len);
    try equal(2880, read.signatures.items[0].at);
    try equal(5, read.signatures.items[0].meter);
    try equal(6240, read.signatures.items[1].at);
    try equal(7, read.signatures.items[1].meter);
    try equal(3, read.speeds.items.len);
}

test "mixed meter render ranges follow the timeline or loop origin" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    try s.time.meters.set(0, 1);
    try s.time.meters.set(2880, 5);
    try s.time.meters.set(6240, 7);
    Timeline.tell(s);
    const Bounce = @import("../bounce.zig");
    var room: [Session.scenes]Bounce.Part = undefined;
    try expect(s.bounce.set(.what, 4));
    try equal(6240, (try Bounce.plan(s, &room, 2))[0].ticks);
    try equal(12000, (try Bounce.plan(s, &room, 3))[0].ticks);
    Timeline.repeat(s, 2880, 12000);
    try expect(s.bounce.set(.what, 5));
    try equal(9120, (try Bounce.plan(s, &room, 2))[0].ticks);
}

fn operation(t: Test, action: Timeline.Deed) !void {
    try t.click(.{ .timeline = .{ .edit = action } });
}

test "timeline edit previews ripple across MIDI and audio then keeps or cancels as one" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.timeline.range = .{ .from = bar, .to = 3 * bar, .first = 0, .last = 2 };
    const original = try Project.write(alloc, s);
    defer alloc.free(original);
    try operation(t, .ripple);
    const p = ui.timeline.pending.?;
    try equal(2, p.blocks(0).len);
    try equal(bar, p.blocks(0)[1].at);
    try equal(bar, p.blocks(2)[0].from);
    try equal(bar, p.blocks(2)[0].at);
    try operation(t, .listen);
    try expect(p.listening);
    const during = try Project.write(alloc, s);
    defer alloc.free(during);
    try same(original, during);
    var buf: [200]Pair = undefined;
    s.engine.render(&buf);
    try expect(ui.key(s, 27, .{}));
    try expect(ui.timeline.pending == null and !s.engine.playing.load(.acquire));
    const after = try Project.write(alloc, s);
    defer alloc.free(after);
    try same(original, after);
    ui.focus = .timeline;
    try expect(ui.key(s, '4', .{}));
    try expect(ui.key(s, 13, .{}));
    try lies(s, 0, &.{ .{ 0, bar, 0 }, .{ bar, 2 * bar, 0 } });
    try lies(s, 2, &.{.{ bar, bar, bar }});
    ui.command(s, .undo);
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
    try lies(s, 2, &.{.{ 2 * bar, 2 * bar, 0 }});
    ui.command(s, .redo);
    try lies(s, 2, &.{.{ bar, bar, bar }});
    try whole(s);
}
test "timeline edit trims crossing edges, crops tracks and inserts silence across a take" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    View.lookAt(ui, s, block(t, 0, 0).id);
    try operation(t, .select_track);
    try equal(5 * bar, ui.timeline.range.long());
    const r = Range{ .first = 0, .last = 0, .from = 240, .to = bar };
    ui.timeline.range = r;
    try operation(t, .trim);
    try equal(2, ui.timeline.pending.?.blocks(0).len);
    try operation(t, .accept);
    try lies(s, 0, &.{ .{ 240, bar - 240, 240 }, .{ 3 * bar, 2 * bar, 0 } });
    ui.command(s, .undo);
    ui.timeline.range = r;
    try operation(t, .crop);
    try equal(1, ui.timeline.pending.?.blocks(0).len);
    try operation(t, .accept);
    try lies(s, 0, &.{.{ 240, bar - 240, 240 }});
    try lies(s, 2, &.{.{ 2 * bar, 2 * bar, 0 }});
    ui.timeline.range = .{ .first = 2, .last = 2, .from = 3 * bar, .to = 4 * bar };
    try operation(t, .insert);
    try operation(t, .accept);
    try lies(s, 2, &.{ .{ 2 * bar, bar, 0 }, .{ 4 * bar, bar, bar } });
    try expect(block(t, 2, 0).id != block(t, 2, 1).id);
    try whole(s);
}
test "timeline edit rejects slivers, overflow and stale previews" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    try std.testing.expectError(error.EditTooShort, Timeline.Edit.create(s, .{ .first = 0, .last = 2, .from = 10, .to = bar }, .insert));
    try std.testing.expectError(error.TimelineFull, Timeline.Edit.create(s, .{ .first = 0, .last = 2, .from = 0, .to = Timeline.longest }, .insert));
    const p = try Timeline.Edit.create(s, .{ .first = 0, .last = 2, .from = 0, .to = bar }, .ripple);
    defer p.close(s);
    Timeline.remove(s, block(t, 0, 0).id);
    try std.testing.expectError(error.ChangedTrack, p.apply(s));
    try lies(s, 0, &.{.{ 3 * bar, 2 * bar, 0 }});
}
test "timeline edit drags block fades independently of the source, duplicates and reloads them" {
    const t = try init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    const id = block(t, 2, 0).id;
    View.lookAt(ui, s, id);
    const h = try t.spot(.{ .timeline = .{ .fade_in = id } });
    t.drag(h, .{ h[0] + 10, h[1] });
    const n = block(t, 2, 0).edges.up;
    try expect(n > 0);
    try equal(0, s.sound().?.fade_in);
    try operation(t, .fade_out);
    try equal(120, block(t, 2, 0).edges.down);
    ui.command(s, .undo);
    try equal(0, block(t, 2, 0).edges.down);
    _ = try Timeline.duplicate(s, .{ .first = 2, .last = 2, .from = 2 * bar, .to = 4 * bar });
    try equal(n, block(t, 2, 1).edges.up);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const loaded = try Project.read(alloc, 48000, text);
    defer loaded.destroy();
    try equal(n, loaded.strips.items[2].line.items[1].edges.up);
    const copy = try Project.fork(alloc, s, 44100);
    defer copy.destroy();
    try equal(n, copy.strips.items[2].line.items[1].edges.up);
}

test "timeline edit crossfades an adjacent pair and keeps a single fade after moving it away" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const prior = block(t, 2, 0).id;
    try Timeline.trim(s, prior, 2 * bar, 3 * bar);
    const id = try Timeline.add(s, 2, 3 * bar, s.at(.{ .strip = 2, .scene = 0 }).?, bar);
    View.lookAt(ui, s, id);
    try s.history.mark(s);
    try operation(t, .xfade);
    try equal(120, block(t, 2, 1).edges.blend);
    try expect(ui.key(s, '8', .{}));
    try equal(240, block(t, 2, 1).edges.blend);
    const copy = try Project.fork(alloc, s, 48000);
    defer copy.destroy();
    try equal(240, copy.strips.items[2].line.items[1].edges.blend);
    _ = try Timeline.move(s, .{ .first = 2, .last = 2, .from = 3 * bar, .to = 4 * bar }, bar, 0, false);
    try equal(0, block(t, 2, 1).edges.blend);
    try equal(240, block(t, 2, 1).edges.up);
    try std.testing.expectError(error.NoHandle, Timeline.setEdges(s, id, .{ .blend = 120 }));
    try whole(s);
}

/// Three blocks beside each other on the audio track, the last one blended with the
/// one in the middle. Gives their numbers.
fn blended(t: Test) ![3]u32 {
    const s = t.s;
    const slot = s.at(.{ .strip = 2, .scene = 0 }).?;
    const a = block(t, 2, 0).id;
    try Timeline.trim(s, a, 2 * bar, 3 * bar);
    const b = try Timeline.add(s, 2, 3 * bar, slot, bar);
    const c = try Timeline.add(s, 2, 4 * bar, slot, bar);
    try Timeline.setEdges(s, c, .{ .blend = 240 });
    return .{ a, b, c };
}
test "the crossfade button comes back to nothing when there is little sound left" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const cut = 4 * bar - 300;
    try Timeline.trim(s, block(t, 2, 0).id, 2 * bar, cut);
    const id = try Timeline.add(s, 2, cut, s.at(.{ .strip = 2, .scene = 0 }).?, bar);
    View.lookAt(t.ui, s, id);
    for ([_]i64{ 120, 240, 300, 0, 120 }) |n| {
        try operation(t, .xfade);
        try equal(n, block(t, 2, 1).edges.blend);
    }
    // The mouse stops at the same place.
    t.ui.draw(s);
    const h = try t.spot(.{ .timeline = .{ .fade_in = id } });
    t.drag(h, .{ h[0] + 200, h[1] });
    try equal(300, block(t, 2, 1).edges.blend);
}
test "a crossfaded block that is trimmed keeps its fade" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const ids = try blended(t);
    try Timeline.trim(s, ids[2], 4 * bar + 240, 5 * bar);
    try equal(240, block(t, 2, 2).edges.up);
    try equal(0, block(t, 2, 2).edges.blend);
}
test "a crossfade does not catch on to another neighbour" {
    // The one before goes, and the gap closes.
    {
        const t = try init();
        defer t.deinit();
        _ = try blended(t);
        t.ui.timeline.range = .{ .from = 3 * bar, .to = 4 * bar, .first = 2, .last = 2 };
        try operation(t, .ripple);
        try operation(t, .accept);
        try equal(0, block(t, 2, 1).edges.blend);
        try equal(240, block(t, 2, 1).edges.up);
    }
    // It goes to another one by itself.
    {
        const t = try init();
        defer t.deinit();
        const s = t.s;
        _ = try blended(t);
        _ = try Timeline.add(s, 2, 7 * bar, s.at(.{ .strip = 2, .scene = 0 }).?, bar);
        _ = try Timeline.move(s, .{ .first = 2, .last = 2, .from = 4 * bar, .to = 5 * bar }, 4 * bar, 0, false);
        try equal(0, block(t, 2, 3).edges.blend);
        try equal(240, block(t, 2, 3).edges.up);
    }
    // Something else takes the place of the one before.
    {
        const t = try init();
        defer t.deinit();
        const s = t.s;
        _ = try blended(t);
        _ = try Timeline.add(s, 2, 3 * bar, s.at(.{ .strip = 2, .scene = 0 }).?, bar);
        try equal(0, block(t, 2, 2).edges.blend);
        try equal(240, block(t, 2, 2).edges.up);
    }
}
test "a crossfade stays when both blocks move, or the one before begins elsewhere" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const ids = try blended(t);
    try Timeline.trim(s, ids[1], 3 * bar + 960, 4 * bar);
    try equal(240, block(t, 2, 2).edges.blend);
    _ = try Timeline.move(s, .{ .first = 2, .last = 2, .from = 3 * bar, .to = 5 * bar }, 4 * bar, 0, false);
    try equal(240, block(t, 2, 2).edges.blend);
    _ = try Timeline.split(s, .{ .first = 2, .last = 2, .from = 7 * bar + 1920, .to = 7 * bar + 1920 });
    try equal(240, block(t, 2, 3).edges.blend);
}
test "the big clip editor takes no timeline edits that nobody sees" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    try Timeline.show(s, block(t, 0, 0).id);
    ui.timeline.range = .{ .from = 0, .to = bar, .first = 0, .last = 0 };
    try t.click(.{ .workspace = .clip });
    ui.draw(s);
    for ([_]u16{ '1', '4', 'p', 'k', 'y', 'l', 0xf703, 0xf701 }) |ch| {
        _ = ui.key(s, ch, .{});
        ui.draw(s);
    }
    try expect(ui.timeline.pending == null and !s.time.loop.on);
    try equal(0, s.time.marks.items.len);
    try equal(0, s.time.tempos.items.len);
    try equal(0, s.time.meters.items().len);
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
}
test "a capital A begins a chord in the chords" {
    const t = try init();
    defer t.deinit();
    try t.click(.{ .tab = .chords });
    _ = t.ui.key(t.s, 'A', .{ .shift = true, .text = "A" });
    try expect(!t.s.time.write_song and t.ui.typing != .none);
}
test "another project closes the warp editor" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    try Timeline.show(s, block(t, 2, 0).id);
    ui.tab = .clip;
    ui.low = true;
    ui.draw(s);
    Ui.WarpEdit.press(ui, s, .open, 0);
    try expect(ui.warp_edit != null);
    try s.become(try Session.create(alloc, 48000));
    ui.reset(s);
    try expect(ui.warp_edit == null);
}
test "bars of another length raise the number of the project" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    try s.time.meters.set(0, 5);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    try expect(std.mem.find(u8, text, "\"symbiosis\": 12") != null or std.mem.find(u8, text, "\"symbiosis\":12") != null);
}

test "a mark that is dragged past a set list entry leaves that entry where it is" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try t.click(.{ .view = .timeline });
    const i = try Timeline.mark(s, 0, .from("Intro"));
    _ = try s.time.set.add(0, .from("Intro"));
    _ = try s.time.set.add(4 * bar, .from("On its own"));
    // As the mouse goes: it stands on the other one for a moment.
    const cues = s.time.set.startingAt(0);
    var k = i;
    for ([_]i64{ 2, 4, 6 }) |n| k = Timeline.moveMarkWith(s, k, n * bar, cues);
    try equal(6 * bar, s.time.marks.items[k].at);
    try equal(6 * bar, s.time.set.all()[0].at);
    try equal(4 * bar, s.time.set.all()[1].at);
    // The same with the mouse.
    const p = try t.spot(.{ .timeline = .{ .mark = @intCast(k) } });
    const step = point(t, 0, bar, .title)[0] - point(t, 0, 0, .title)[0];
    t.ui.down(s, p[0], p[1], 1);
    for (1..6) |n| t.ui.move(s, p[0] - @as(i32, @intCast(n)) * step, p[1]);
    t.ui.up(s, p[0] - 5 * step, p[1]);
    try equal(bar, s.time.set.all()[0].at);
    try equal(4 * bar, s.time.set.all()[1].at);
}

test "every line lies where it did, whether all are measured at once or one by one" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    for (0..9) |i| _ = try s.addTrack(if (i % 2 == 0) .midi else .audio);
    _ = try s.addTrack(.back);
    const g = try Session.Groups.gather(s, Session.bit(2) | Session.bit(3) | Session.bit(6));
    try t.click(.{ .view = .timeline });
    for ([_]bool{ false, true, false }) |folded| {
        Session.Groups.fold(s, g, folded);
        var tops: View.Tops = undefined;
        View.measure(t.ui, s, &tops);
        for (0..s.strips.items.len + 1) |i| {
            const one = View.rowOf(t.ui, s, i);
            t.ui.timeline.tops = &tops;
            defer t.ui.timeline.tops = null;
            try equal(one, View.rowOf(t.ui, s, i));
        }
        t.ui.draw(s);
        // Whoever asks between two pictures gets what is true then.
        try equal(null, t.ui.timeline.tops);
    }
}

test "undo finds the clips of tracks that have changed places" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    for (0..4) |_| _ = try s.addTrack(.midi);
    for (1..5) |i| for (0..3) |scene| try s.newClip(.{ .strip = i, .scene = scene });
    try s.history.mark(s);
    const kept = s.history.states.items[s.history.now].clips;
    const first = s.strips.items[1].clips[0].?;
    // A track less, so all that follow stand one further up, and a clip elsewhere.
    try s.moveClip(.{ .strip = 4, .scene = 2 }, .{ .strip = 4, .scene = 7 });
    try s.removeStrip(2);
    try s.history.mark(s);
    const now = s.history.states.items[s.history.now].clips;
    // Nothing was copied for that.
    try equal(kept[3][1].?, now[2][1].?);
    try equal(kept[4][2].?, now[3][7].?);
    try expect(try s.history.undo(s));
    try equal(5, s.strips.items.len);
    try equal(first, s.strips.items[1].clips[0].?);
    for (kept, s.strips.items) |row, *x| for (row, x.clips) |k, c| {
        try equal(k == null, c == null);
        if (k) |y| try equal(y.slot.id(), c.?.id());
    };
    try expect(try s.history.redo(s));
    try equal(4, s.strips.items.len);
    try expect(s.strips.items[3].clips[7] != null);
}
