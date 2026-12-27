//! The MIDI panel uses the engine's simulated Link session in tests.
const std = @import("std");
const Test = @import("tests.zig").Test;
const Desk = @import("map_tests.zig").Desk;
const Ports = @import("ports.zig");
const Link = @import("../../rack/link.zig");
const Midi = @import("../midi.zig");
const Screen = @import("../screen.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

test "Ableton Link can be prepared and enabled without a MIDI device" {
    const t = try Test.init();
    defer t.deinit();
    const e = &t.s.engine;
    const l = &e.link;
    try expect(t.ui.midi == null and !l.on() and !l.share.load(.acquire));
    t.ui.screen.resize(Screen.least.w, Screen.least.h);
    try t.click(.midi);
    if (!Link.available) {
        try t.gone(.{ .link_sync = .enable });
        return;
    }
    const area = t.ui.areas().detail;
    for (std.enums.values(Ports.LinkPress)) |what| {
        const p = try t.spot(.{ .link_sync = what });
        const h = t.ui.over(p[0], p[1]).?.at;
        try equal(h, area.cut(h).?);
    }
    try equal(4, l.quantum.load(.acquire));
    for ([_]Ports.LinkPress{ .one, .two, .four, .eight }, [_]u8{ 1, 2, 4, 8 }) |what, beats| {
        try t.click(.{ .link_sync = what });
        try equal(beats, l.quantum.load(.acquire));
    }
    try t.click(.{ .link_sync = .share });
    try expect(l.share.load(.acquire) and !l.on());
    try t.click(.follow);
    try expect(e.follow.load(.acquire));
    try t.click(.{ .link_sync = .enable });
    try expect(l.on() and !e.follow.load(.acquire));
    try expect(!e.playing.load(.acquire));
    try t.click(.{ .link_sync = .share });
    try expect(!l.share.load(.acquire) and l.on());
    try t.click(.{ .link_sync = .enable });
    try expect(!l.on() and !e.follow.load(.acquire));
    try t.click(.{ .link_sync = .enable });
    t.ui.follow(t.s);
    try expect(!l.on() and e.follow.load(.acquire));
}

test "Ableton Link redraws peer count, tempo and phase while stopped" {
    if (!Link.available) return error.SkipZigTest;
    const t = try Test.init();
    defer t.deinit();
    const e = &t.s.engine;
    const l = &e.link;
    t.ui.tab = .midi;
    try t.click(.{ .link_sync = .enable });
    _ = Ports.linkTick(t.ui, t.s);
    try expect(!Ports.linkTick(t.ui, t.s));
    l.mock.peers = 2;
    e.time = .{ .now = 12000, .heard = 12300, .frame = 1 };
    t.render(1);
    try expect(Ports.linkTick(t.ui, t.s));
    try equal(2, t.ui.ports.link.peers);
    l.mock.bpm = 125.5;
    t.render(1);
    try expect(Ports.linkTick(t.ui, t.s));
    try equal(12550, t.ui.ports.link.bpm);
    e.time.?.heard += 12000;
    t.render(1);
    try expect(!e.playing.load(.acquire) and Ports.linkTick(t.ui, t.s));
    l.waiting.store(true, .release);
    try expect(Ports.linkTick(t.ui, t.s));
    t.ui.draw(t.s);
    t.ui.tab = .devices;
    l.phase.store(998, .release);
    try expect(Ports.linkTick(t.ui, t.s));
    l.phase.store(999, .release);
    try expect(!Ports.linkTick(t.ui, t.s));
    l.phase.store(0, .release);
    try expect(Ports.linkTick(t.ui, t.s));
    l.waiting.store(false, .release);
    try expect(Ports.linkTick(t.ui, t.s));
}

test "Ableton Link stays above a scrolling MIDI device list" {
    if (!Link.available) return error.SkipZigTest;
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
    const before = try t.spot(.{ .link_sync = .share });
    t.ui.wheel(t.s, before[0], before[1], 0, 500);
    try equal(before, try t.spot(.{ .link_sync = .share }));
    try expect(t.ui.ports.under > 0);
    try t.click(.{ .link_sync = .share });
    try expect(t.s.engine.link.share.load(.acquire));
    try t.gone(.{ .offset = .{ .side = .in, .index = Desk.keys } });
    _ = try t.spot(.{ .offset = .{ .side = .in, .index = ports.len } });
}

test "Ableton Link header tempo controls the session and timeline typing edits only the point" {
    if (!Link.available) return error.SkipZigTest;
    const t = try Test.init();
    defer t.deinit();
    const e = &t.s.engine;
    t.ui.tab = .midi;
    try t.click(.{ .link_sync = .enable });
    e.time = .{ .now = 48000, .heard = 48100, .frame = 1 };
    e.link.mock.peers = 1;
    e.link.mock.bpm = 135;
    t.render(1);
    try t.press(.tempo, 2);
    try expect(t.ui.typing == .link_tempo);
    t.ui.text = .from("111.5");
    t.type_("\r");
    t.render(1);
    try equal(111.5, e.link.mock.bpm);
    t.ui.typeTempo(t.s, 0);
    t.ui.text = .from("99");
    t.type_("\r");
    t.render(1);
    try equal(99, e.tempo.load(.monotonic));
    try equal(111.5, e.speed());
}
