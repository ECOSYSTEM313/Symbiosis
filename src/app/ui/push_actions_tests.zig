//! Original Push buttons through the same parser and surface binding as USB.
const std = @import("std");
const Ui = @import("../ui.zig");
const Track = @import("../../rack/track.zig");
const Pair = @import("../../rack/signal.zig").Pair;
const Sound = @import("../../rack/module.zig").Tape.Sound;
const Bench = @import("surfaces_tests.zig").Bench;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const user = "Ableton Push (User Port)";

fn shift(b: Bench, cc: u8) void {
    b.say(1, &.{ 0xb0, 49, 127, 0xb0, cc, 127, 0xb0, cc, 0, 0xb0, 49, 0 });
}

test "Push 1 Clip and Master respect view lock and leave the playing row alone" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    const ui = b.t.ui;
    try s.newClip(.{ .strip = 0, .scene = 2 });
    ui.tab = .devices;
    ui.low = false;
    ui.view_locked = true;
    b.hit(1, 0xb0, 28);
    b.hit(1, 0xb0, 113);
    try expect(!ui.master and !ui.low and ui.tab == .devices);
    ui.view_locked = false;
    b.hit(1, 0xb0, 28);
    try expect(ui.master);
    b.hit(1, 0xb0, 28);
    try expect(!ui.master);
    b.hit(1, 0xb0, 113);
    try expect(ui.low and ui.tab == .clip);
    try equal(2, s.open.scene);
    try equal(0, s.strip().launched.?);
    shift(b, 113);
    try expect(ui.birds.job == null);
}

test "Push 1 Double repeats an entire MIDI loop in place and Duplicate still targets another scene" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    const c = &s.slot().?.clip;
    const steps = c.steps;
    const ticks: u32 = @intCast(c.length());
    const id = c.id;
    c.pattern.cells[0][0] = .{ .manual = true };
    c.pattern.cells[0][0].add(68, 88);
    var g = Track.Mpe.Gesture{ .member = .{ .id = 1, .channel = 2 } };
    g.put(.{ .axis = .pressure, .at = 100, .value = 7000 });
    try expect(c.addGesture(.{ .start = 30, .length = 240, .lane = 2, .pitch = 69, .velocity = 81, .repeats = 3 }, &g));
    const cc = Track.Curves.Wheel.of(0, 1, null);
    const knob = c.curves.place(.{ .id = s.strip().channel.id, .index = 0 }, false).?;
    for ([_]Track.Curves.Wheel{ cc, knob }) |w| try expect(c.curves.put(w, &.{
        .{ .wheel = w, .at = 100, .value = 512, .bend = 15 },
        .{ .wheel = w, .at = 600, .value = 5300 },
    }));
    s.commit();
    try s.history.mark(s);
    const before = s.history.now;
    b.hit(1, 0xb0, 117);
    try equal(before + 1, s.history.now);
    try equal(steps * 2, c.steps);
    try equal(id, c.id);
    try equal(0, s.strip().launched.?);
    try equal(2, c.count);
    try equal(ticks + 30, c.played[1].start);
    try equal(3, c.played[1].repeats);
    try equal(7000, c.played[1].expression.points(&c.gestures)[0].value);
    try expect(c.sequencer and c.pattern.cells[0][0].manual);
    try equal(68, c.pattern.cells[0][0].pitch(0));
    for ([_]Track.Curves.Wheel{ cc, knob }) |w| {
        const lane = c.curves.of(w);
        try equal(5300, Track.Curves.at(lane, @floatFromInt(ticks - 1)));
        try equal(512, Track.Curves.at(lane, @floatFromInt(ticks)));
        try equal(Track.Curves.at(lane, 310), Track.Curves.at(lane, @floatFromInt(ticks + 310)));
    }
    try expect(s.strip().clips[1] == null);
    b.hit(1, 0xb0, 119);
    try equal(steps, s.slot().?.clip.steps);
    try equal(1, s.slot().?.clip.count);
    try equal(4, s.slot().?.clip.curves.count);
    b.say(1, &.{ 0xb0, 88, 127, 0x90, 92, 90, 0x80, 92, 0, 0xb0, 88, 0 });
    try equal(steps, s.strip().clips[1].?.steps());
    try equal(steps, s.slot().?.clip.steps);
}

test "Push 1 Double rejects recording, linked or partial loops and overflow before edits" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    const c = &s.slot().?.clip;
    const steps = c.steps;
    try s.record();
    b.hit(1, 0xb0, 117);
    try expect(s.recording());
    try s.record();
    try equal(steps, c.steps);
    s.opened().?.link = 1;
    b.hit(1, 0xb0, 117);
    try equal(steps, c.steps);
    s.opened().?.link = 0;
    c.steps -= 1;
    b.hit(1, 0xb0, 117);
    try equal(steps - 1, c.steps);
    c.steps = steps;
    const w = Track.Curves.Wheel.of(0, 1, null);
    for (c.curves.points[0 .. Track.Curves.most / 2 + 1], 0..) |*p, i| {
        p.* = .{ .at = @intCast(i), .wheel = w, .value = 512 };
    }
    c.curves.count = Track.Curves.most / 2 + 1;
    b.hit(1, 0xb0, 117);
    try equal(steps, c.steps);
    try equal(Track.Curves.most / 2 + 1, c.curves.count);
    try expect(b.t.ui.status.len != 0);
}

test "Push 1 Shift New previews recent MIDI, cannot replace, and keeps a new clip once" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    const ui = b.t.ui;
    const first = s.open;
    const id = s.opened().?.id();
    var samples: [256]Pair = undefined;
    try expect(s.engine.typed.push(.{ .time = 0, .pitch = 60, .velocity = 72, .on = true }));
    for (0..12) |_| s.engine.render(&samples);
    try expect(s.engine.typed.push(.{ .time = 0, .pitch = 60 }));
    s.engine.render(&samples);
    shift(b, 87);
    try expect(ui.recall != null and ui.recall.?.count == 1);
    try equal(first, s.open);
    Ui.Recall.press(ui, s, .replace);
    shift(b, 87);
    try expect(ui.recall != null and s.strip().clips[1] == null);
    Ui.Recall.press(ui, s, .new);
    shift(b, 87);
    try expect(ui.recall == null);
    try equal(1, s.open.scene);
    try equal(id, s.at(first).?.id());
    try equal(60, s.slot().?.clip.notes()[0].pitch);
    b.hit(1, 0xb0, 119);
    try expect(s.strip().clips[1] == null);
}

test "Push 1 Shift Clip starts Starling Melody for audio and Shift New never captures audio" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    const ui = b.t.ui;
    const i = try s.addTrack(.audio);
    const frames = try std.testing.allocator.alloc(Pair, 24000);
    for (frames, 0..) |*frame, t| frame.* = @splat(@sin(@as(f32, @floatFromInt(t)) * (2 * std.math.pi * 220.0 / 48000.0)) * 0.3);
    const sound = try Sound.init(std.testing.allocator, "Push probe", 48000, frames);
    try s.addSound(.{ .strip = i, .scene = 0 }, sound);
    s.show(.{ .strip = i, .scene = 0 });
    const id = s.opened().?.id();
    try s.history.mark(s);
    shift(b, 87);
    try expect(!Ui.Recall.on(ui));
    shift(b, 113);
    for (0..5000) |_| {
        if (ui.birds.job == null) break;
        try std.testing.io.sleep(.fromMilliseconds(1), .awake);
        b.tick();
    } else return error.StarlingTimeout;
    try expect(ui.birds.last != null and ui.birds.last.?.way == .melody and ui.birds.last.?.method == .starling);
    try equal(id, ui.birds.last.?.clip);
    try equal(id, s.opened().?.id());
    try expect(s.clipBy(ui.birds.last.?.made).?.body.notes.clip.count > 0);
    b.hit(1, 0xb0, 119);
    try equal(2, s.strips.items.len);
    try equal(id, s.opened().?.id());
}
