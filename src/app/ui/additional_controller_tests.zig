//! End-to-end controller checks with simulated MIDI input and LED output.
const std = @import("std");
const Bench = @import("surfaces_tests.zig").Bench;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;
const near = std.testing.expectApproxEqAbs;

test "controller profiles keep nanoPAD performance notes until a launcher is selected" {
    const b = try Bench.init(&.{ "nanoPAD PAD", "nanoPAD2 PAD" });
    defer b.deinit();
    const s = b.t.s;
    try expect(b.t.ui.surfaces.live[1] == null and b.t.ui.surfaces.live[2] == null);
    b.hit(2, 0x90, 37);
    try equal(37, s.engine.inbox.pop().?.pitch);
    try expect(!s.engine.inbox.pop().?.on);
    const inputs = b.m.slots.getPtr(.in);
    inputs.items[1].surface = .from("nanoPAD");
    inputs.items[2].surface = .from("nanoPAD2");
    b.m.tell();
    b.settle();
    const custom = &b.live(1).entry.model;
    const factory = &b.live(2).entry.model;
    try equal([2]u8{ 6, 8 }, custom.grid());
    try equal([2]u8{ 8, 8 }, factory.grid());
    for (0..4) |scene| {
        for (0..12) |n| {
            const i = custom.seek(.{ .number = @intCast(36 + scene * 12 + n) }).?;
            try equal([2]u8{ @intCast(n % 6), @intCast(2 * scene + n / 6) }, custom.controls[i].job.pad);
        }
        for (0..16) |n| {
            const i = factory.seek(.{ .number = @intCast(36 + scene * 16 + n) }).?;
            try equal([2]u8{ @intCast(n / 2), @intCast(2 * scene + 1 - n % 2) }, factory.controls[i].job.pad);
        }
    }
    try s.newClip(.{ .strip = 0, .scene = 7 });
    s.stopAll();
    b.hit(1, 0x90, 36);
    try equal(0, s.strips.items[0].launched.?);
    b.hit(2, 0x90, 84);
    try equal(7, s.strips.items[0].launched.?);
    try expect(s.engine.inbox.pop() == null);
    // Custom gestures and playing on another channel still reach the track.
    b.hit(2, 0x91, 84);
    try equal(1, s.engine.inbox.pop().?.channel);
    try expect(!s.engine.inbox.pop().?.on);
    try equal(0, b.long.items.len);
}

test "controller profiles separate the nine-strip nanoKONTROL from native nanoKONTROL2" {
    const b = try Bench.init(&.{ "nanoKONTROL SLIDER/KNOB", "nanoKONTROL2 SLIDER/KNOB", "nanoKONTROL Studio" });
    defer b.deinit();
    const s = b.t.s;
    try same("nanoKONTROL", b.live(1).entry.model.name.text());
    try same("nanoKONTROL2", b.live(2).entry.model.name.text());
    try expect(b.t.ui.surfaces.live[3] == null);
    while (s.strips.items.len < 16) _ = try s.addTrack(.midi);
    b.settle();
    for ([_]u8{ 2, 3, 4, 5, 6, 8, 9, 12 }, 0..) |cc, col| {
        const channel = s.strips.items[col].channel;
        const v: u8 = @intCast(30 + col * 10);
        b.say(1, &.{ 0xb0, cc, v });
        try near(@as(f32, @floatFromInt(v)) / 127, channel.shareAt(0, channel.heard(0)), 0.01);
    }
    b.say(1, &.{ 0xb0, 13, 85 });
    try near(@as(f32, 85) / 127, s.out.shareAt(0, s.out.heard(0)), 0.01);
    b.hit(1, 0xb0, 41);
    try equal(8, b.live(1).x);
    b.hit(1, 0xb0, 23);
    try equal(1, s.strips.items[8].channel.nearest(2));
    b.hit(1, 0xb0, 31);
    try equal(0, b.live(1).x);
    b.hit(1, 0xb0, 33);
    try equal(1, s.strips.items[0].channel.nearest(3));
}

test "controller profiles let a DIY grid page and launch with simple channel one LEDs" {
    const b = try Bench.init(&.{ "Arduino", "Teensy MIDI", "Symbiosis DIY 8x8" });
    defer b.deinit();
    const s = b.t.s;
    try expect(b.t.ui.surfaces.live[1] == null and b.t.ui.surfaces.live[2] == null);
    try same("DIY 8x8", b.live(3).entry.model.name.text());
    try s.newClip(.{ .strip = 0, .scene = 15 });
    s.stopAll();
    b.settle();
    try equal(5, b.lamps[3][0x90][92].?);
    try equal(0, b.lamps[3][0x90][36].?);
    b.hit(3, 0xb0, 51);
    try equal(8, b.live(3).y);
    try equal(5, b.lamps[3][0x90][36].?);
    b.say(3, &.{ 0xb0, 48, 127, 0x90, 36, 99, 0x80, 36, 0, 0xb0, 48, 0 });
    try equal(15, s.open.scene);
    try equal(null, s.strip().launched);
    b.hit(3, 0x90, 36);
    try equal(15, s.strip().launched.?);
    b.hit(3, 0xb0, 50);
    try equal(0, b.live(3).y);
    b.hit(3, 0xb0, 41);
    try equal(.keys, b.live(3).page);
    try equal(127, b.lamps[3][0xb0][41].?);
    b.hit(3, 0x90, 36);
    const key = s.engine.inbox.pop().?;
    try expect(key.on and key.velocity == 100);
    try expect(!s.engine.inbox.pop().?.on);
    b.hit(3, 0xb0, 40);
    b.hit(3, 0xb0, 55);
    try equal(null, s.strip().launched);
    try equal(0, b.long.items.len);
}

test "controller profiles reserve APC mini and Key 25 mk2 control ports and leave playing ports free" {
    const b = try Bench.init(&.{ "APC mini mk2 Control", "APC mini mk2 Notes", "APC Key 25 mk2 Keys", "APC Key 25 mk2 Control" });
    defer b.deinit();
    const s = b.t.s;
    try same("APC mini mk2", b.live(1).entry.model.name.text());
    try same("APC Key 25 mk2", b.live(4).entry.model.name.text());
    try expect(b.t.ui.surfaces.live[2] == null and b.t.ui.surfaces.live[3] == null);
    s.stopAll();
    b.settle();
    try expect(b.lamps[1][0x96][56].? != 0);
    try expect(b.lamps[4][0x96][32].? != 0);
    b.hit(3, 0x90, 32);
    try equal(null, s.strip().launched);
    try equal(32, s.engine.inbox.pop().?.pitch);
    try expect(!s.engine.inbox.pop().?.on);
    b.hit(4, 0x90, 32);
    try equal(0, s.strip().launched.?);
    s.stopAll();
    b.hit(1, 0x90, 56);
    try equal(0, s.strip().launched.?);
    try expect(s.engine.inbox.pop() == null);
}

test "controller profiles match numbered APC control ports without matching digits inside mk2" {
    const b = try Bench.init(&.{ "APC Key 25 mk2 MIDI 1", "APC Key 25 mk2 MIDI 2", "APC mini mk2 MIDI 1", "APC mini mk2 MIDI 2" });
    defer b.deinit();
    try expect(b.t.ui.surfaces.live[1] == null and b.t.ui.surfaces.live[4] == null);
    try same("APC Key 25 mk2", b.live(2).entry.model.name.text());
    try same("APC mini mk2", b.live(3).entry.model.name.text());
}

test "controller profiles launch and light both monome grid sizes alongside a banking mixer" {
    const b = try Bench.init(&.{ "nanoKONTROL", "Symbiosis monome grid", "Symbiosis monome grid 128" });
    defer b.deinit();
    const s = b.t.s;
    try same("monome grid", b.live(2).entry.model.name.text());
    try same("monome grid 128", b.live(3).entry.model.name.text());
    try equal([2]u8{ 8, 8 }, b.live(2).entry.model.grid());
    try equal([2]u8{ 16, 8 }, b.live(3).entry.model.grid());
    while (s.strips.items.len < 16) _ = try s.addTrack(.midi);
    try s.newClip(.{ .strip = 7, .scene = 7 });
    try s.newClip(.{ .strip = 15, .scene = 7 });
    s.stopAll();
    b.hit(1, 0xb0, 41);
    try equal(8, b.live(1).x);
    try equal(0, b.live(2).x);
    try equal(0, b.live(3).x);
    // Both grids see the same first slot. Row eight starts at 56 or 112.
    try equal(40, b.lamps[2][0x90][0].?);
    try equal(40, b.lamps[3][0x90][0].?);
    try equal(40, b.lamps[2][0x90][63].?);
    try equal(40, b.lamps[3][0x90][119].?);
    try equal(40, b.lamps[3][0x90][127].?);
    try equal(0, b.lamps[3][0x90][63].?);
    b.say(2, &.{ 0x90, 63, 127, 0x80, 63, 0 });
    b.say(3, &.{ 0x90, 127, 127, 0x80, 127, 0 });
    try equal(7, s.strips.items[7].launched.?);
    try equal(7, s.strips.items[15].launched.?);
    // Fix the blink phase to check the mirrored playback LEDs.
    s.engine.playing.store(true, .release);
    defer s.engine.playing.store(false, .release);
    b.settle();
    try equal(127, b.lamps[2][0x90][63].?);
    try equal(127, b.lamps[3][0x90][119].?);
    try equal(127, b.lamps[3][0x90][127].?);
    try expect(s.engine.inbox.pop() == null);
    try equal(0, b.long.items.len);
}

test "controller profiles translate monome arc relative turns to absolute ring feedback and presses to mute" {
    const b = try Bench.init(&.{ "nanoKONTROL", "Symbiosis monome arc" });
    defer b.deinit();
    const s = b.t.s;
    try same("monome arc", b.live(2).entry.model.name.text());
    while (s.strips.items.len < 4) _ = try s.addTrack(.midi);
    for (s.strips.items[0..4]) |track| track.channel.set(0, 0);
    b.settle();
    for (s.strips.items[0..4], 0..) |track, i| {
        const cc: u8 = @intCast(16 + i);
        const note: u8 = @intCast(20 + i);
        try equal(0, b.lamps[2][0xb0][cc].?);
        b.say(2, &.{ 0xb0, cc, 24 });
        const up = track.channel.nearest(0);
        const ring = b.lamps[2][0xb0][cc].?;
        try expect(up > 0 and ring > 0);
        b.say(2, &.{ 0xb0, cc, 120 }); // -8 in seven-bit two's complement.
        try expect(track.channel.nearest(0) < up);
        try expect(b.lamps[2][0xb0][cc].? < ring);
        track.channel.set(0, 100);
        b.settle();
        try near(track.channel.shareAt(0, 100), @as(f32, @floatFromInt(b.lamps[2][0xb0][cc].?)) / 127, 0.01);
        b.hit(2, 0x90, note);
        try equal(1, track.channel.nearest(2));
        b.hit(2, 0x90, note);
        try equal(0, track.channel.nearest(2));
    }
    try expect(s.engine.inbox.pop() == null);
    try equal(0, b.long.items.len);
}
