//! Push button chords enter through CoreMIDI's packet parser in performance order.
const std = @import("std");
const Ui = @import("../ui.zig");
const Bench = @import("surfaces_tests.zig").Bench;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const user = "Ableton Push User Port";

fn shift(b: Bench, cc: u8) void {
    b.say(1, &.{ 0xb0, 49, 127, 0xb0, cc, 127, 0xb0, cc, 0, 0xb0, 49, 0 });
}

fn display(b: Bench, row: u8, label: []const u8) !void {
    b.live(1).lcd.next = 0;
    b.tick();
    try expect(std.mem.find(u8, &b.live(1).lcd.sent[row], label) != null);
}

test "Push 1 profile covers 63 buttons, 64 pads and keeps User free" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const model = &b.live(1).entry.model;
    const buttons = [_]u7{
        3,   9,   20,  21,  22,  23,  24,  25,  26,  27,  28,  29,
        36,  37,  38,  39,  40,  41,  42,  43,  44,  45,  46,  47,
        48,  49,  50,  51,  52,  53,  54,  55,  56,  57,  58,  60,
        61,  62,  63,  85,  86,  87,  88,  89,  90,  102, 103, 104,
        105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116,
        117, 118, 119,
    };
    try equal(63, buttons.len);
    for (buttons) |cc| {
        const control = model.controls[model.seek(.{ .kind = .control, .number = cc }).?];
        try expect(control.job != .none and control.paint != .none);
    }
    try equal(null, model.seek(.{ .kind = .control, .number = 59 }));
    for (36..100) |n| {
        const i = model.seek(.{ .kind = .note, .number = @intCast(n) }).?;
        try expect(model.controls[i].job == .pad);
    }
}

test "Push 1 Session and Note change before the next event in the very same packet" {
    const b = try Bench.init(&.{ "Ableton Push Live Port", user });
    defer b.deinit();
    const s = b.t.s;
    s.stopAll();
    try expect(b.t.ui.surfaces.live[1] == null and b.live(2).push1());
    b.hit(2, 0xb0, 50);
    while (s.engine.inbox.pop() != null) {}
    b.say(2, &.{ 0xb0, 51, 127, 0x90, 92, 100, 0x80, 92, 0, 0xb0, 51, 0 });
    try equal(0, s.strip().launched.?);
    try expect(s.engine.inbox.pop() == null);
    b.say(2, &.{ 0xb0, 50, 127, 0x90, 36, 100, 0x80, 36, 0, 0xb0, 50, 0 });
    const key = s.engine.inbox.pop().?;
    const off = s.engine.inbox.pop().?;
    try expect(key.on and !off.on and key.pitch == off.pitch and key.velocity == 100);
    try expect(s.engine.inbox.pop() == null);
    // A repeated down, before release, must not advance the layout twice.
    b.say(2, &.{ 0xb0, 50, 127, 0xb0, 50, 127, 0xb0, 50, 0, 0x90, 36, 94, 0x80, 36, 0 });
    try expect(b.live(2).melodic);
    try expect(s.engine.inbox.pop() == null);
    try equal(key.pitch, s.slot().?.clip.notes()[0].pitch);
}

test "Push 1 Octave pages both ways, and Session overview never fires scenes" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const live = b.live(1);
    const s = b.t.s;
    for (1..16) |_| _ = try s.addTrack(.midi);
    s.stopAll();
    b.hit(1, 0xb0, 54);
    try equal(8, live.y);
    b.hit(1, 0xb0, 54);
    try equal(8, live.y);
    b.hit(1, 0xb0, 55);
    try equal(0, live.y);
    shift(b, 51);
    try display(b, 3, "OVERVIEW");
    b.hit(1, 0xb0, 43);
    b.hit(1, 0x90, 36);
    try expect(live.overview);
    b.hit(1, 0x90, 85);
    try expect(!live.overview);
    try equal(8, live.x);
    try equal(8, live.y);
    for (s.strips.items) |x| try equal(null, x.launched);
    b.hit(1, 0xb0, 112);
    b.hit(1, 0xb0, 55);
    try equal(0, live.y);
    b.hit(1, 0xb0, 54);
    try equal(8, live.y);
    b.hit(1, 0xb0, 51);
    try equal(8, live.y);
}

test "Push 1 melodic steps span eight pitches and time with ties, erasure and paging" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    const live = b.live(1);
    const c = &s.slot().?.clip;
    c.settings.root = 0;
    c.settings.scale = 0;
    b.hit(1, 0xb0, 50);
    b.hit(1, 0xb0, 50);
    try expect(live.melodic and live.page == .steps);
    try display(b, 3, "MELODY");
    b.hit(1, 0xb0, 40);
    try equal(240, Ui.notes.stepOf(b.t.ui));
    b.say(1, &.{ 0x90, 36, 75, 0x90, 39, 90, 0x80, 39, 0, 0x80, 36, 0 });
    try equal(1, c.count);
    try equal(48, c.notes()[0].pitch);
    try equal(960, c.notes()[0].length);
    b.hit(1, 0x90, 92);
    try equal(2, c.count);
    try equal(60, c.notes()[1].pitch);
    b.hit(1, 0x90, 92);
    try equal(1, c.count);
    shift(b, 42);
    try equal(8 * 240, live.at);
    b.hit(1, 0x90, 44);
    try equal(50, c.notes()[1].pitch);
    try equal(live.at, c.notes()[1].start);
    b.hit(1, 0xb0, 44);
    try equal(0, live.at);
    b.hit(1, 0xb0, 55);
    try equal(4, live.octave);
    b.hit(1, 0xb0, 50);
    try expect(!live.melodic and !live.split and live.page == .keys);
    b.hit(1, 0xb0, 90);
    try expect(!live.melodic and live.page == .steps);
    b.hit(1, 0xb0, 42);
    try equal(8 * 240, live.at);
}

test "Push 1 split plays below, edits above and Select picks a pitch silently" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    const live = b.live(1);
    const c = &s.slot().?.clip;
    c.settings.root = 0;
    c.settings.scale = 0;
    while (s.engine.inbox.pop() != null) {}
    shift(b, 50);
    try display(b, 3, "SPLIT");
    b.say(1, &.{ 0xb0, 48, 127, 0x90, 38, 120, 0x80, 38, 0, 0xb0, 48, 0 });
    try equal(2, live.degree);
    try display(b, 2, "Key E3");
    b.hit(1, 0xb0, 40);
    b.hit(1, 0x90, 92);
    try equal(1, c.count);
    try equal(52, c.notes()[0].pitch);
    try expect(s.engine.inbox.pop() == null);
    b.hit(1, 0x90, 37);
    try equal(50, s.engine.inbox.pop().?.pitch);
    try expect(!s.engine.inbox.pop().?.on);
    b.hit(1, 0x90, 93);
    try equal(50, c.notes()[1].pitch);
    try equal(240, c.notes()[1].start);
    b.say(1, &.{ 0xb0, 56, 127 });
    try display(b, 2, "REPEAT");
    try equal(240, s.engine.pad_repeat.periods[1].load(.acquire));
    b.hit(1, 0xb0, 38);
    try equal(480, s.engine.pad_repeat.periods[1].load(.acquire));
    b.hit(1, 0xb0, 51);
    try equal(0, s.engine.pad_repeat.periods[1].load(.acquire));
    b.say(1, &.{ 0xb0, 56, 0 });
}

test "Push 1 Scales uses clip key, skips blank pads and keeps scale choices out of the instrument" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    const c = &s.slot().?.clip;
    b.hit(1, 0xb0, 50);
    while (s.engine.inbox.pop() != null) {}
    b.say(1, &.{ 0xb0, 58, 127, 0x90, 94, 80, 0x80, 94, 0, 0x90, 46, 80, 0x80, 46, 0 });
    try equal(2, c.settings.scale);
    try equal(10, c.settings.root);
    try display(b, 2, "Dorian");
    b.hit(1, 0x90, 52);
    try equal(0, c.count);
    try expect(s.engine.inbox.pop() == null);
    b.say(1, &.{ 0xb0, 58, 0 });
    b.hit(1, 0x90, 36);
    try equal(58, s.engine.inbox.pop().?.pitch);
    try expect(!s.engine.inbox.pop().?.on);
    b.hit(1, 0xb0, 50);
    b.say(1, &.{ 0xb0, 58, 127, 0x90, 92, 90, 0x80, 92, 0, 0xb0, 58, 0 });
    try equal(0, c.settings.scale);
    try equal(0, c.count);
}

test "Push 1 a manually mapped Note button never opens the audio gate" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    _ = try s.remote.join(std.testing.allocator, .{ .device = .from(user), .kind = .control, .number = 50 }, .play, .onoff);
    b.settle();
    b.hit(1, 0xb0, 50);
    try equal(.session, b.live(1).page);
    b.hit(1, 0x90, 92);
    try expect(s.engine.inbox.pop() == null);
}

test "Push 1 melodic sequencer follows a change to drums and back without leaking steps" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    try s.addStrip(.drums);
    b.t.ui.select(s, 0);
    b.hit(1, 0xb0, 50);
    b.hit(1, 0xb0, 50);
    try display(b, 3, "MELODY");
    b.hit(1, 0xb0, 21);
    try display(b, 3, "DRUMS");
    while (s.engine.inbox.pop() != null) {}
    b.hit(1, 0x90, 36);
    try equal(36, s.engine.inbox.pop().?.pitch);
    try expect(!s.engine.inbox.pop().?.on);
    b.hit(1, 0x90, 92);
    try equal(36, s.slot().?.clip.notes()[0].pitch);
    b.hit(1, 0xb0, 20);
    try display(b, 3, "MELODY");
    b.hit(1, 0x90, 36);
    try equal(1, s.slot().?.clip.count);
    try expect(s.engine.inbox.pop() == null);
}

test "Push 1 silent raw pad releases cannot cut off the same pitch on another pad" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    s.slot().?.clip.settings.root = 0;
    b.hit(1, 0xb0, 50);
    b.say(1, &.{ 0x90, 36, 75 });
    try equal(48, s.engine.inbox.pop().?.pitch);
    b.say(1, &.{ 0xb0, 48, 127, 0x90, 48, 90, 0x80, 48, 0, 0xb0, 48, 0 });
    try expect(s.engine.inbox.pop() == null);
    b.hit(1, 0xb0, 51);
    b.hit(1, 0x90, 48);
    try expect(s.engine.inbox.pop() == null);
    b.say(1, &.{ 0x80, 36, 0 });
    const off = s.engine.inbox.pop().?;
    try expect(!off.on and off.pitch == 48);
    try expect(s.engine.inbox.pop() == null);
}

test "Push 1 one packet selecting a track then Split uses the new track after UI dispatch" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    try s.addStrip(.drums);
    b.t.ui.select(s, 1);
    b.settle();
    b.say(1, &.{ 0xb0, 20, 127, 0xb0, 20, 0, 0xb0, 49, 127, 0xb0, 50, 127, 0xb0, 50, 0, 0xb0, 49, 0 });
    try equal(0, s.open.strip);
    try expect(b.live(1).split);
    b.hit(1, 0x90, 92);
    try equal(1, s.slot().?.clip.count);
    try expect(s.engine.inbox.pop() == null);
    b.hit(1, 0x90, 36);
    try expect(s.engine.inbox.pop().?.on);
    try expect(!s.engine.inbox.pop().?.on);
}

test "Push 1 channel pressure and bend switch in the same packet as a page key" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    b.hit(1, 0xb0, 50);
    b.say(1, &.{ 0xb0, 51, 127, 0x90, 92, 100, 0xd0, 75, 0xe0, 0, 80, 0x80, 92, 0, 0xb0, 51, 0 });
    try expect(s.engine.inbox.pop() == null);
    b.say(1, &.{ 0xb0, 50, 127, 0x90, 36, 100, 0xd0, 75, 0xe0, 0, 80, 0x80, 36, 0, 0xb0, 50, 0 });
    try expect(s.engine.inbox.pop().?.on);
    try expect(s.engine.inbox.pop().?.move.?.value > 0);
    try expect(s.engine.inbox.pop().?.move.?.value > 0);
    try expect(!s.engine.inbox.pop().?.on);
    b.say(1, &.{ 0xb0, 51, 127, 0xd0, 0, 0xe0, 0, 64, 0xd0, 0, 0xe0, 0, 64, 0xb0, 51, 0 });
    try equal(0, s.engine.inbox.pop().?.move.?.value);
    try equal(0, s.engine.inbox.pop().?.move.?.value);
    try expect(s.engine.inbox.pop() == null);
}

test "Push 1 NOTES off leaves clip launching enabled and sends no instrument events" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    s.stopAll();
    b.m.flip(.in, 1, .notes);
    b.hit(1, 0xb0, 50);
    b.say(1, &.{ 0x90, 36, 77, 0xa0, 36, 100, 0xd0, 110, 0xe0, 0, 80, 0x80, 36, 0 });
    try expect(s.engine.inbox.pop() == null);
    b.hit(1, 0xb0, 51);
    b.hit(1, 0x90, 92);
    try equal(0, s.strip().launched.?);
    try expect(s.engine.inbox.pop() == null);
}

test "Push 1 losing a Repeat release in a full UI queue still stops the roll" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const midi = b.m;
    const s = b.t.s;
    b.hit(1, 0xb0, 50);
    b.say(1, &.{ 0xb0, 56, 127 });
    try expect(s.engine.pad_repeat.periods[1].load(.acquire) > 0);
    for (0..midi.calls.free()) |_| midi.parse(1, 1, &.{ 0xb0, 4, 20 });
    try equal(0, midi.calls.free());
    b.say(1, &.{ 0xb0, 56, 0 });
    b.settle();
    try expect(!b.live(1).holds(.repeat_held));
    try equal(0, s.engine.pad_repeat.periods[1].load(.acquire));
    b.say(1, &.{ 0xb0, 56, 127 });
    try expect(s.engine.pad_repeat.periods[1].load(.acquire) > 0);
    b.say(1, &.{ 0xb0, 56, 0 });
    try equal(0, s.engine.pad_repeat.periods[1].load(.acquire));
}
