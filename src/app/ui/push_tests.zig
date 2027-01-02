//! Actual Push 1 messages through the MIDI parser, mapper, session and pad router.
const std = @import("std");
const Ui = @import("../ui.zig");
const Midi = @import("../midi.zig");
const Drum = @import("../../rack/drum.zig");
const Bench = @import("surfaces_tests.zig").Bench;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const user = "Ableton Push (User Port)";

test "Push 1 launches the 8 by 8 Session from the User port and leaves the Live port alone" {
    const b = try Bench.init(&.{ user, "Ableton Push Live Port" });
    defer b.deinit();
    const s = b.t.s;
    try expect(b.live(1).push1() and b.t.ui.surfaces.live[2] == null);
    try expect(std.mem.find(u8, b.long.items, &.{ 0xf0, 0x47, 0x7f, 0x15, 0x62, 0, 1, 1, 0xf7 }) != null);
    const model = &b.live(1).entry.model;
    for (36..100) |n| {
        const i = model.seek(.{ .kind = .note, .number = @intCast(n) }).?;
        try equal([2]u8{ @intCast((n - 36) % 8), @intCast(7 - (n - 36) / 8) }, model.controls[i].job.pad);
    }
    const other = try s.addTrack(.midi);
    for ([_]usize{ 0, other }) |track| try s.newClip(.{ .strip = track, .scene = 7 });
    b.hit(1, 0x90, 92);
    try equal(0, s.strips.items[0].launched.?);
    // A press on Select itself must not launch anything.
    b.say(1, &.{ 0xb0, 48, 127, 0x90, 37, 90, 0x80, 37, 0, 0xb0, 48, 0 });
    try equal(7, s.open.scene);
    try equal(other, s.open.strip);
    try equal(null, s.strips.items[other].launched);
    b.hit(1, 0xb0, 36);
    try equal(7, s.strips.items[other].launched.?);
    try equal(7, s.strips.items[0].launched.?);
    b.say(1, &.{ 0xb0, 29, 127, 0xb0, 20, 127, 0xb0, 20, 0, 0xb0, 29, 0 });
    try equal(null, s.strips.items[0].launched);
    try equal(7, s.strips.items[other].launched.?);
    b.say(1, &.{ 0xb0, 49, 127, 0xb0, 29, 127, 0xb0, 29, 0, 0xb0, 49, 0 });
    try equal(null, s.strips.items[other].launched);
    const timing = s.quantize;
    b.hit(1, 0xb0, 116);
    try expect(s.quantize != timing);
    b.say(1, &.{ 0xb0, 49, 127, 0xb0, 47, 127, 0xb0, 47, 0, 0xb0, 49, 0 });
    try equal(8, b.live(1).y);
    b.hit(1, 0xb0, 46);
    try equal(7, b.live(1).y);
    b.hit(1, 0x90, 93);
    try equal(7, s.strips.items[other].launched.?);
}

test "Push 1 touch contacts stay silent, notes and pressure play, relative knobs turn both ways" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    const channel = s.strips.items[0].channel;
    channel.set(0, 50);
    b.say(1, &.{ 0xb0, 71, 5 });
    try expect(channel.get(0) > 50);
    b.say(1, &.{ 0xb0, 71, 118 });
    try expect(channel.get(0) < 50);
    while (s.engine.inbox.pop() != null) {}
    for (0..11) |k| b.hit(1, 0x90, @intCast(k));
    b.say(1, &.{ 0xd0, 75, 0xa0, 38, 105 });
    try expect(s.engine.inbox.pop() == null);
    b.hit(1, 0xb0, 50);
    b.say(1, &.{ 0x90, 36, 94, 0xa0, 36, 50, 0xd0, 77, 0xe0, 0, 80 });
    const key = s.engine.inbox.pop().?;
    try expect(key.on and key.velocity == 94);
    try equal(key.pitch, s.engine.inbox.pop().?.move.?.pitch.?);
    try equal(null, s.engine.inbox.pop().?.move.?.pitch);
    try expect(s.engine.inbox.pop().?.move.?.value > 0);
    b.hit(1, 0xb0, 51);
    b.say(1, &.{ 0x80, 36, 0 });
    const off = s.engine.inbox.pop().?;
    try expect(!off.on and off.pitch == key.pitch);
    b.say(1, &.{ 0xd0, 0, 0xe0, 0, 64, 0xd0, 0, 0xe0, 0, 64 });
    try equal(0, s.engine.inbox.pop().?.move.?.value);
    try equal(0, s.engine.inbox.pop().?.move.?.value);
    try expect(s.engine.inbox.pop() == null);
}

test "Push 1 SH-4d rhythm uses literal MIDI notes and a partial second bank" {
    const Track = @import("../../rack/track.zig");
    const PushDrums = @import("push_drums.zig");
    const b = try Bench.init(&.{ user, "SH-4d" });
    defer b.deinit();
    const s = b.t.s;
    const track = try s.prepareTrack(.midi);
    const p = try s.put(.pigeon, 1, track.strip.module.id);
    p.set(7, 1);
    p.set(0, 4);
    p.state.pigeon.name = .from("SH-4d");
    p.state.pigeon.widget_kit = true;
    p.state.pigeon.widget_pads[0] = .from("Low kick");
    try s.patch.connect(track.strip.module, Track.first_lane + Track.drum_lane, p, 0);
    try s.patch.connect(p, 0, track.strip.channel, 0);
    const i = try s.finishTrack(track);
    b.t.ui.select(s, i);
    b.tick();
    try equal(Track.drum_lane, s.lane());
    try equal(null, Ui.Tracker.drumKit(s));
    try equal(p.id, s.drumPads().?.id);
    var buf: [48]u8 = undefined;
    try std.testing.expectEqualStrings("Low kick", PushDrums.name(s, p, 0, &buf));
    b.hit(1, 0xb0, 50);
    const live = b.live(1);
    try equal(.keys, live.page);
    try expect(!live.split);
    try equal(.level, live.dials);
    b.hit(1, 0x90, 63);
    try equal(15, live.pad);
    b.hit(1, 0xb0, 55);
    try equal(25, live.pad);
    try equal(25, p.chosen);
    try std.testing.expectEqualStrings("R26 C#4", PushDrums.name(s, p, 25, &buf));
    const last: Midi.Pad = @bitCast(b.m.pads[1][0][53].load(.monotonic));
    const extra: Midi.Pad = @bitCast(b.m.pads[1][0][54].load(.monotonic));
    try expect(last.on and last.pitch == 61 and !extra.on);
    b.hit(1, 0xb0, 55);
    try equal(25, live.pad);
    while (s.engine.inbox.pop() != null) {}
    b.hit(1, 0x90, 54);
    b.say(1, &.{ 0xb0, 60, 127, 0x90, 36, 127, 0x80, 36, 0, 0xb0, 60, 0 });
    try equal(null, s.engine.inbox.pop());
    try equal(1, p.get(7));
    try equal(25, live.pad);
    b.hit(1, 0x90, 92);
    const c = &s.slot().?.clip;
    try equal(1, c.count);
    try equal(61, c.played[0].pitch);
    try equal(Track.drum_lane, c.played[0].lane);
    try equal(0, c.silent >> Track.drum_lane);
    b.t.render(2);
    try equal(null, s.engine.outbox.pop());
    b.hit(1, 0x90, 92);
    try equal(0, c.count);
    b.t.render(2);
    try equal(null, s.engine.outbox.pop());
    // Only a deliberate unmute lets a press reach the simulated synth.
    p.set(7, 0);
    b.t.render(1);
    b.say(1, &.{ 0x90, 53, 111 });
    b.t.render(1);
    const on = s.engine.outbox.pop() orelse return error.MissingNote;
    try equal(2, on.to);
    try equal([3]u8{ 0x94, 61, 111 }, on.message);
    p.set(7, 1);
    b.t.render(1);
    const off = s.engine.outbox.pop() orelse return error.MissingNote;
    try equal(0x84, off.message[0]);
    try equal(61, off.message[1]);
    b.say(1, &.{ 0x80, 53, 0 });
    b.t.render(1);
    try equal(null, s.engine.outbox.pop());
}

test "Push 1 drum modifiers are silent even in the same packet and follow all eight banks" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    try s.addStrip(.drums);
    b.t.ui.select(s, s.strips.items.len - 1);
    const kit = s.patch.find(Ui.Tracker.drumKit(s).?.id).?;
    kit.set(Drum.legacy, 0);
    try s.setPad(kit.id, 113, .wolf16);
    b.hit(1, 0xb0, 50);
    const live = b.live(1);
    try equal(.device, live.dials);
    while (s.engine.inbox.pop() != null) {}
    b.say(1, &.{ 0xb0, 48, 127, 0x90, 37, 110, 0xa0, 37, 50, 0x80, 37, 0, 0xb0, 48, 0 });
    try equal(1, kit.chosen);
    b.say(1, &.{ 0xb0, 60, 127, 0x90, 38, 127, 0x80, 38, 0, 0xb0, 60, 0 });
    b.say(1, &.{ 0xb0, 61, 127, 0x90, 39, 127, 0x80, 39, 0, 0xb0, 61, 0 });
    try equal(1, kit.get(Drum.control(Drum.mute, 2)));
    try equal(1, kit.get(Drum.control(Drum.solo, 3)));
    try equal(1, live.pad);
    try expect(s.engine.inbox.pop() == null);
    b.hit(1, 0xb0, 55);
    try equal(17, kit.chosen);
    b.say(1, &.{ 0x90, 12, 127, 0xe0, 127, 127, 0x80, 12, 0, 0xe0, 0, 64 });
    try equal(113, live.pad);
    try equal(113, kit.chosen);
    const key: Midi.Pad = @bitCast(b.m.pads[1][0][37].load(.monotonic));
    try equal(Drum.keyOf(113), key.pitch);
    const pan = Drum.control(Drum.side, 113);
    const old = kit.get(pan);
    b.say(1, &.{ 0xb0, 72, 7 });
    try expect(kit.get(pan) > old);
    b.hit(1, 0xb0, 63);
    try equal(1, live.bank);
    b.hit(1, 0x90, 37);
    try equal(1, live.bank);
    kit.chosen = 2;
    b.tick();
    try equal(2, live.pad);
    try equal(0, live.bank);
}

test "Push 1 drum steps use the printed note divisions, accent and swing and can be erased" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    try s.addStrip(.drums);
    b.t.ui.select(s, s.strips.items.len - 1);
    b.hit(1, 0xb0, 50);
    b.hit(1, 0x90, 37);
    for ([_]u32{ 960, 640, 480, 320, 240, 160, 120, 80 }, 36..) |ticks, cc| {
        b.hit(1, 0xb0, @intCast(cc));
        try equal(ticks, Ui.notes.stepOf(b.t.ui));
        try expect(s.slot() == null);
    }
    b.hit(1, 0xb0, 40);
    b.hit(1, 0xb0, 57);
    b.say(1, &.{ 0xb0, 15, 30, 0xb0, 15, 123 });
    try equal(25, b.live(1).swing);
    b.hit(1, 0x90, 93);
    const clip = &s.slot().?.clip;
    try equal(1, clip.notes().len);
    const first = clip.notes()[0];
    try equal(37, first.pitch);
    try equal(300, first.start);
    try equal(180, first.length);
    try equal(127, first.velocity);
    b.hit(1, 0x90, 93);
    try equal(0, clip.notes().len);
    const loud: Midi.Pad = @bitCast(b.m.pads[1][0][67].load(.monotonic));
    try equal(127, loud.velocity);
    const quiet: Midi.Pad = @bitCast(b.m.pads[1][0][40].load(.monotonic));
    try equal(37, quiet.pitch);
    try expect(quiet.velocity < 10);
}

test "Push 1 Shift Device builds the selected pad as a separate Protein with its settings" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    try s.addStrip(.drums);
    const track = s.strips.items.len - 1;
    b.t.ui.select(s, track);
    const kit = Ui.Tracker.drumKit(s).?;
    try s.setPad(kit.id, 1, .hammerhead);
    const original = s.patch.onPad(kit.id, 1).?;
    try expect(original.setNamed("PITCH HZ", 43));
    try expect(original.setNamed("SWEEP", 230));
    try expect(original.setNamed("HOLD MS", 35));
    const cables = s.patch.cables.items.len;
    b.hit(1, 0xb0, 50);
    b.say(1, &.{ 0xb0, 48, 127, 0x90, 37, 88, 0x80, 37, 0, 0xb0, 48, 0 });
    try equal(original.id, Ui.Lab.Starters.onPanel(s, kit).?);
    b.say(1, &.{ 0xb0, 49, 127, 0xb0, 110, 127, 0xb0, 110, 0, 0xb0, 49, 0 });
    try equal(.lab, b.t.ui.view);
    const protein = s.patch.find(b.t.ui.lab.id).?;
    try equal(.protein_osc, protein.kind);
    try equal(track, s.stripOf(protein.id).?);
    try equal(cables, s.patch.cables.items.len);
    try equal(original.id, s.patch.onPad(kit.id, 1).?.id);
    const src = protein.state.protein.text.bytes;
    for ([_][]const u8{ "protein osc Clay Pot", "knob root 25 to 360 at 43 log", "knob bend 0 to 5 at 2.3", "knob hold 0 to 25 at 3.5" }) |part| {
        try expect(std.mem.find(u8, src, part) != null);
    }
}

test "Push 1 re-entering User mode restores all four display rows and releases held controls" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const live = b.live(1);
    b.say(1, &.{ 0xb0, 49, 127 });
    try expect(live.holds(.shift));
    b.say(1, &.{ 0xf0, 0x47, 0x7f, 0x15, 0x62, 0, 1, 0, 0xf7 });
    try expect(!live.holds(.shift));
    b.long.clearRetainingCapacity();
    b.say(1, &.{ 0xf0, 0x47, 0x7f, 0x15, 0x62, 0, 1, 1, 0xf7 });
    b.settle();
    try equal(4 * 77, b.long.items.len);
}
