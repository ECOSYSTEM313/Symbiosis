//! Tests of pins with the mouse and the keys.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Test = @import("tests.zig").Test;
const hits = @import("../pins_tests.zig").hits;
const Timeline = Session.Timeline;
const Tape = @import("../../rack/module.zig").Tape;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;

/// A sound of two bars with hits a little beside the beats is open.
fn init() !Test {
    const t = try Test.init();
    errdefer t.deinit();
    const s = t.s;
    s.engine.tempo.store(120, .monotonic);
    const i = try s.addTrack(.audio);
    var at: [16]usize = undefined;
    for (&at, 0..) |*x, k| x.* = k * 12_000 + (k * 7 % 5) * 200;
    try s.addSound(.{ .strip = i, .scene = 0 }, try hits(&at, 200_000));
    s.stopAll();
    s.show(.{ .strip = i, .scene = 0 });
    const c = s.sound().?;
    c.comp.takes[0].tempo = 12000;
    c.warp = .beats;
    c.steps = 32;
    t.ui.tab = .clip;
    t.ui.focus = .clip;
    t.ui.draw(s);
    try s.history.mark(s);
    return t;
}
fn list(t: Test) []const Tape.Pins.Pin {
    return t.s.sound().?.comp.open().list();
}
fn px(t: Test, at: f64) i32 {
    return @divFloor(Ui.clip.scale(t.ui, t.s).x(at), 2);
}
fn tick(t: Test, n: usize) f64 {
    const take = t.s.sound().?.comp.open();
    return Session.Pins.tickOf(take, take.list()[n]);
}
fn twice(t: Test, p: [2]i32) void {
    for (1..3) |k| {
        t.ui.down(t.s, p[0], p[1], k);
        t.ui.up(t.s, p[0], p[1]);
    }
    t.ui.draw(t.s);
}

test "a double click pins a beat, and the mouse takes it where it belongs" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const y = (try t.spot(.wave))[1];
    // Near enough to a hit, it is that. The third one is 400 frames late, at tick 496.
    twice(t, .{ px(t, 976) + 5, y });
    try equal(2, list(t).len);
    try expect(@abs(list(t)[1].frame - 24_800) < 40);
    const p = try t.spot(.{ .pin = 1 });
    t.drag(p, .{ p[0] + px(t, 1200) - px(t, 992), p[1] });
    try equal(1200, tick(t, 1));
    // With Shift it goes anywhere.
    ui.draw(s);
    ui.fine = true;
    const q = try t.spot(.{ .pin = 1 });
    t.drag(q, .{ q[0] + 11, q[1] });
    try expect(@mod(tick(t, 1), 240) != 0 and tick(t, 1) > 1200);
    // And so does a new one.
    twice(t, .{ px(t, 3000) + 2, y });
    ui.fine = false;
    try equal(3, list(t).len);
    for (s.sound().?.comp.open().sound.?.onsets) |o| try expect(o != list(t)[2].frame);
    // One step back for each.
    ui.command(s, .undo);
    try equal(2, list(t).len);
    ui.command(s, .undo);
    try equal(1200, tick(t, 1));
    ui.command(s, .undo);
    ui.command(s, .undo);
    try equal(0, list(t).len);
    try expect(s.sound() != null);
}
test "the keys are about the pin that was touched, and about the clip again after that" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const y = (try t.spot(.wave))[1];
    twice(t, .{ px(t, 1960), y });
    try equal(2, list(t).len);
    const was = tick(t, 1);
    try expect(ui.key(s, 0xf703, .{}));
    try equal((@floor(was / 240) + 1) * 240, tick(t, 1));
    try expect(ui.key(s, 0xf702, .{}));
    try expect(ui.key(s, 0xf702, .{}));
    try near((@floor(was / 240) - 1) * 240, tick(t, 1), 0.01);
    try expect(ui.key(s, 0xf703, .{ .shift = true }));
    try near((@floor(was / 240) - 1) * 240 + 10, tick(t, 1), 0.01);
    try expect(ui.key(s, 0x7f, .{}));
    try expect(list(t).len == 0 and s.sound() != null);
    // All at once, with a button, a menu and its undo.
    ui.draw(s);
    try t.click(.{ .pins = .fit });
    try expect(list(t).len > 14 and ui.status.len > 0);
    for (1..15) |n| try near(@as(f64, @floatFromInt(n)) * 480, tick(t, n), 0.02);
    ui.command(s, .unpin);
    try equal(0, list(t).len);
    ui.command(s, .pin);
    try expect(list(t).len > 14);
    ui.draw(s);
    try t.click(.{ .pins = .clear });
    try equal(0, list(t).len);
    // Elsewhere, Delete means the clip.
    twice(t, .{ px(t, 1960), y });
    try expect(ui.key(s, 0x1b, .{}));
    try expect(ui.key(s, 0x7f, .{}));
    try expect(s.sound() == null);
    // Nothing is open, and nothing falls over that.
    ui.command(s, .pin);
    ui.command(s, .unpin);
    try expect(ui.status.len > 0);
}
test "backwards, among several takes and on the timeline a pin stays under the mouse" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const c = s.sound().?;
    c.reverse = true;
    ui.draw(s);
    var p = [2]i32{ px(t, 2500), (try t.spot(.wave))[1] };
    twice(t, p);
    // Its end is held as well, because that is where it begins.
    try equal(3, list(t).len);
    for (1..2) |n| {
        ui.draw(s);
        const q = try t.spot(.{ .pin = n });
        if (n == 1) try expect(@abs(q[0] - p[0]) < 12);
        t.drag(q, .{ px(t, 2880), q[1] });
        ui.draw(s);
        errdefer std.debug.print("{d}: {d} {d}\n", .{ n, (t.spot(.{ .pin = n }) catch unreachable)[0], px(t, 2880) });
        try expect(@abs((try t.spot(.{ .pin = n }))[0] - px(t, 2880)) < 4);
    }
    c.reverse = false;
    // Its takes, one below the other.
    ui.focus = .takes;
    ui.draw(s);
    p = try t.spot(.{ .take_of = .{ .index = 0, .what = .lane } });
    const before = list(t).len;
    twice(t, .{ px(t, 960), p[1] });
    try equal(before + 1, list(t).len);
    try expect(ui.key(s, 0x7f, .{}));
    try equal(before, list(t).len);
    try equal(1, c.comp.count);
    // On the timeline, Delete is about the pin and not about the block.
    try Session.Pins.clear(s, c, 0);
    _ = try Timeline.add(s, s.open.strip, 0, s.opened().?, null);
    _ = try Timeline.addTempo(s, 700, 61);
    ui.visit(s, .timeline);
    try Timeline.show(s, s.strips.items[s.open.strip].line.items[0].id);
    ui.tab = .clip;
    ui.focus = .clip;
    ui.draw(s);
    twice(t, .{ px(t, 1960), (try t.spot(.wave))[1] });
    try equal(2, list(t).len);
    try expect(ui.key(s, 0x7f, .{}));
    try expect(list(t).len == 0 and s.time.open != null);
    // Without warping it is drawn in pieces, one for each tempo.
    s.sound().?.warp = .off;
    s.sound().?.reverse = true;
    ui.draw(s);
}

test "warp edit auditions a private copy, keeps a hit and commits once" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    s.engine.playing.store(false, .release);
    try t.click(.{ .warp_edit = .open });
    const w = t.ui.warp_edit.?;
    try expect(w.count >= 14 and w.changed > 0);
    try t.click(.{ .warp_edit = .next });
    const i = w.selected;
    try t.click(.{ .warp_edit = .lock });
    try expect(w.hits[i].locked);
    try near(w.hits[i].before, w.hits[i].after, 0.01);
    try t.click(.{ .warp_edit = .hear });
    var audio: [256]@Vector(2, f32) = undefined;
    s.engine.render(&audio);
    try expect(w.listening and s.engine.playing.load(.acquire));
    try equal(0, list(t).len);
    try t.click(.{ .warp_edit = .cancel });
    try expect(!s.engine.playing.load(.acquire));
    try equal(0, list(t).len);
    try t.click(.{ .warp_edit = .open });
    try t.click(.{ .warp_edit = .mode });
    try t.click(.{ .warp_edit = .apply });
    try expect(list(t).len > 10 and Tape.Pins.fits(list(t)));
    try equal(.tones, s.sound().?.warp);
    t.ui.command(s, .undo);
    try equal(.beats, s.sound().?.warp);
    try equal(0, list(t).len);
    t.ui.command(s, .redo);
    try expect(list(t).len > 10);
}

test "warp edit preserves anchors in reverse and refuses a stale take" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    twice(t, .{ px(t, 976) + 5, (try t.spot(.wave))[1] });
    const anchor = list(t)[1];
    const c = s.sound().?;
    c.reverse = true;
    c.transpose = 5;
    const w = try @import("../warp.zig").create(s, 120);
    defer w.destroy(s);
    w.natural = true;
    w.timing.strength = 100;
    try w.refresh(s);
    try equal(0, w.trial.transpose);
    try equal(5, c.transpose);
    try expect(w.hits[0].after > w.hits[1].after);
    const pins = w.trial.comp.open().list();
    try expect(Tape.Pins.fits(pins));
    for (pins) |p| {
        if (p.frame == anchor.frame) {
            try equal(anchor.at, p.at);
            break;
        }
    } else return error.LostAnchor;
    c.version +%= 1;
    try std.testing.expectError(error.ChangedTrack, w.apply(s));
    try equal(2, list(t).len);
}

test "warp edit follows a duplicated block into the offline render session" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const i = s.open.strip;
    const c = s.opened().?;
    const long = c.length();
    const id = try Timeline.add(s, i, 0, c, null);
    t.ui.visit(s, .timeline);
    try Timeline.show(s, id);
    try t.click(.{ .warp_edit = .open });
    try t.click(.{ .warp_edit = .apply });
    const n = list(t).len;
    try expect(n > 10);
    try equal(0, c.body.sound.comp.open().list().len);
    _ = try Timeline.duplicate(s, .{ .from = 0, .to = long, .first = i, .last = i });
    const copy = try @import("../project.zig").fork(std.testing.allocator, s, 48000);
    defer copy.destroy();
    const line = copy.strips.items[i].line.items;
    try equal(2, line.len);
    for (line) |block| {
        const pins = block.leaf.slot.body.sound.comp.open().list();
        try equal(n, pins.len);
        try expect(Tape.Pins.fits(pins));
    }
}
test "a song is warped as it comes in, warped anew, bent by hand and sliced with the mouse" {
    const alloc = std.testing.allocator;
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    s.engine.tempo.store(120, .monotonic);
    // Its drummer gets faster.
    const made = try @import("../../rack/pulse_tests.zig").make(.{ .style = .rock, .bpm = 118, .seconds = 40, .drift = 0.03 });
    defer alloc.free(made.beats);
    const i = try s.addTrack(.audio);
    s.lay(.{ .strip = i, .scene = 0 }, try s.bring(try Tape.Sound.init(alloc, "/nowhere/Band.wav", 44100, made.frames)));
    s.stopAll();
    s.show(.{ .strip = i, .scene = 0 });
    ui.tab = .clip;
    ui.focus = .clip;
    ui.draw(s);
    try s.history.mark(s);
    const n = list(t).len;
    try expect(n > 4 and s.sound().?.warp == .mix);
    // Without its pins, and then found anew.
    try t.click(.{ .pins = .clear });
    try equal(0, list(t).len);
    try t.click(.{ .pins = .auto });
    try equal(n, list(t).len);
    // What concerns one pin is only there while one is chosen.
    try t.gone(.{ .pins = .one });
    const c = s.sound().?;
    const take = c.comp.open();
    ui.pinned = .{ .clip = c.id, .take = take.number, .frame = list(t)[3].frame };
    const from = take.from;
    try t.click(.{ .pins = .straight });
    try equal(5, list(t).len);
    try t.click(.{ .pins = .onward });
    try expect(list(t).len > 5);
    try t.click(.{ .pins = .one });
    try expect(s.sound().?.comp.open().from != from);
    // Pieces: first the question, which can be taken back, and then a track of them.
    s.sound().?.steps = 32;
    s.sound().?.version +%= 1;
    s.commit();
    ui.pinned = null;
    const tracks = s.strips.items.len;
    try t.gone(.{ .slice = .beats });
    try t.click(.{ .slice = null });
    _ = try t.spot(.{ .slice = .beats });
    try t.click(.{ .slice = null });
    try t.gone(.{ .slice = .beats });
    try t.click(.{ .slice = null });
    try t.click(.{ .slice = .beats });
    try equal(tracks + 1, s.strips.items.len);
    try equal(8, s.strips.items[i + 1].clips[0].?.body.notes.clip.count);
    try t.gone(.{ .slice = .beats });
    try expect(try s.history.undo(s));
    try equal(tracks, s.strips.items.len);
}
