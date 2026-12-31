//! The MIDI panel uses the engine's simulated jam in tests.
const std = @import("std");
const Test = @import("tests.zig").Test;
const Desk = @import("map_tests.zig").Desk;
const Ports = @import("ports.zig");
const Jam = @import("../../rack/jam.zig");
const Midi = @import("../midi.zig");
const Screen = @import("../screen.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

test "Jam can be prepared and enabled without a MIDI device" {
    const t = try Test.init();
    defer t.deinit();
    const e = &t.s.engine;
    const l = &e.jam;
    try expect(t.ui.midi == null and !l.on() and !l.share.load(.acquire));
    t.ui.screen.resize(Screen.least.w, Screen.least.h);
    try t.click(.midi);
    if (!Jam.available) {
        try t.gone(.{ .jam_sync = .enable });
        return;
    }
    const area = t.ui.areas().detail;
    for (std.enums.values(Ports.JamPress)) |what| {
        const p = try t.spot(.{ .jam_sync = what });
        const h = t.ui.over(p[0], p[1]).?.at;
        try equal(h, area.cut(h).?);
    }
    try equal(4, l.quantum.load(.acquire));
    for ([_]Ports.JamPress{ .one, .two, .four, .eight }, [_]u8{ 1, 2, 4, 8 }) |what, beats| {
        try t.click(.{ .jam_sync = what });
        try equal(beats, l.quantum.load(.acquire));
    }
    try t.click(.{ .jam_sync = .share });
    try expect(l.share.load(.acquire) and !l.on());
    try t.click(.follow);
    try expect(e.follow.load(.acquire));
    try t.click(.{ .jam_sync = .enable });
    try expect(l.on() and !e.follow.load(.acquire));
    try expect(!e.playing.load(.acquire));
    try t.click(.{ .jam_sync = .share });
    try expect(!l.share.load(.acquire) and l.on());
    try t.click(.{ .jam_sync = .enable });
    try expect(!l.on() and !e.follow.load(.acquire));
    try t.click(.{ .jam_sync = .enable });
    t.ui.follow(t.s);
    try expect(!l.on() and e.follow.load(.acquire));
}

test "Jam redraws peer count, tempo and phase while stopped" {
    if (!Jam.available) return error.SkipZigTest;
    const t = try Test.init();
    defer t.deinit();
    const e = &t.s.engine;
    const l = &e.jam;
    t.ui.tab = .midi;
    try t.click(.{ .jam_sync = .enable });
    _ = Ports.jamTick(t.ui, t.s);
    try expect(!Ports.jamTick(t.ui, t.s));
    l.mock.peers = 2;
    e.time = .{ .now = 12000, .heard = 12300, .frame = 1 };
    t.render(1);
    try expect(Ports.jamTick(t.ui, t.s));
    try equal(2, t.ui.ports.jam.peers);
    l.mock.bpm = 125.5;
    t.render(1);
    try expect(Ports.jamTick(t.ui, t.s));
    try equal(12550, t.ui.ports.jam.bpm);
    e.time.?.heard += 12000;
    t.render(1);
    try expect(!e.playing.load(.acquire) and Ports.jamTick(t.ui, t.s));
    l.waiting.store(true, .release);
    try expect(Ports.jamTick(t.ui, t.s));
    t.ui.draw(t.s);
    t.ui.tab = .devices;
    l.phase.store(998, .release);
    try expect(Ports.jamTick(t.ui, t.s));
    l.phase.store(999, .release);
    try expect(!Ports.jamTick(t.ui, t.s));
    l.phase.store(0, .release);
    try expect(Ports.jamTick(t.ui, t.s));
    l.waiting.store(false, .release);
    try expect(Ports.jamTick(t.ui, t.s));
}

test "Jam stays above a scrolling MIDI device list" {
    if (!Jam.available) return error.SkipZigTest;
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    t.ui.tab = .midi;
    var ports: [20]Midi.Found = undefined;
    for (&ports, 1..) |*p, i| p.* = .{ .endpoint = @intCast(i + 10), .unique = @intCast(i), .name = .from("Keys") };
    d.m.settle(.in, &ports);
    d.m.tell();
    d.tick();
    const before = try t.spot(.{ .jam_sync = .share });
    t.ui.wheel(t.s, before[0], before[1], 0, 500);
    try equal(before, try t.spot(.{ .jam_sync = .share }));
    try expect(t.ui.ports.under > 0);
    try t.click(.{ .jam_sync = .share });
    try expect(t.s.engine.jam.share.load(.acquire));
    try t.gone(.{ .offset = .{ .side = .in, .index = Desk.keys } });
    _ = try t.spot(.{ .offset = .{ .side = .in, .index = ports.len } });
}

test "Jam header tempo controls the session and timeline typing edits only the point" {
    if (!Jam.available) return error.SkipZigTest;
    const t = try Test.init();
    defer t.deinit();
    const e = &t.s.engine;
    t.ui.tab = .midi;
    try t.click(.{ .jam_sync = .enable });
    e.time = .{ .now = 48000, .heard = 48100, .frame = 1 };
    e.jam.mock.peers = 1;
    e.jam.mock.bpm = 135;
    t.render(1);
    try t.press(.tempo, 2);
    try expect(t.ui.typing == .jam_tempo);
    t.ui.text = .from("111.5");
    t.type_("\r");
    t.render(1);
    try equal(111.5, e.jam.mock.bpm);
    t.ui.typeTempo(t.s, 0);
    t.ui.text = .from("99");
    t.type_("\r");
    t.render(1);
    try equal(99, e.tempo.load(.monotonic));
    try equal(111.5, e.speed());
}
