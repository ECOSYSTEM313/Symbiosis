//! Exercise the actual browser and panel without opening a CoreMIDI port.
const std = @import("std");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Xd = @import("../minilogue.zig");
const Module = @import("../../rack/module.zig");
const Press = @import("minilogue.zig").Press;
const Bench = @import("surfaces_tests.zig").Bench;
const Test = @import("tests.zig").Test;
const Mappings = @import("mappings.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;
const alloc = std.testing.allocator;

fn click(t: Test, p: Press) !void {
    try t.click(.{ .preferences = .{ .xd = p } });
}
const ports = &.{ "minilogue xd MIDI IN", "minilogue xd MIDI OUT", Xd.input, Xd.output, "SH-4d" };

test "minilogue xd browser, independent USB ports and safe widget recall" {
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    const s = t.s;
    const ui = t.ui;
    ui.screen.resize(1000, 640);
    try t.click(.{ .fold = .{ .shelf = .mappings } });
    try t.click(.{ .fold = .{ .company = .korg } });
    try t.click(.{ .mapping = .xd });
    try equal(.xd, ui.preferences.current.?);
    for (std.enums.values(Xd.Action)) |a| {
        try click(t, .{ .file = a });
        try equal(a, ui.wants.?.xd);
        ui.wants = null;
    }
    try click(t, .widget);
    try equal(.widget, ui.controls_page.page);
    try equal(.controls, ui.view);
    try equal(40, s.remote.links.items.len);
    const track = s.open.strip;
    const src = &b.m.slots.getPtr(.in).items[Xd.port(b.m, .in).?];
    const dst = &b.m.slots.getPtr(.out).items[Xd.port(b.m, .out).?];
    try equal(12, src.unique);
    try equal(53, dst.unique);
    try same(Xd.input, s.strip().source.device.text());
    try equal(2, s.strip().source.channel);
    try equal(1, Xd.existing(s, 1).?.get(7));
    var room: [Session.longest]u32 = undefined;
    const all = s.devices(track, &room);
    try equal(6, all.len);
    for (all, Xd.pages, 0..) |id, name, k| {
        const c = s.patch.find(id).?.state.courier;
        try expect(!c.armed());
        try equal(1, c.config.channel);
        try same(name, c.config.title.text());
        try same(Xd.output, c.config.name.text());
        try Module.Courier.validate(c.config);
        if (k == 5) {
            for (Xd.params, 0..) |label, i| {
                try same(label, c.config.slots[i].name.text());
                try equal(.xd_user, c.config.slots[i].mode);
            }
        }
    }
    for (s.remote.links.items) |link| {
        try equal(12, link.from.input.?);
        try equal(1, link.from.channel);
        try expect(link.from.number != 63 and link.from.number != 53 and link.from.number != 103);
    }
    const m = s.patch.find(all[0]).?;
    b.m.takeover = .jump;
    const from = Xd.port(b.m, .in).?;
    b.say(from, &.{ 0xb0, 63, 6, 0xb0, 43, 59 });
    try equal(Module.Courier.xdCCValue(512), m.get(0));
    b.say(from, &.{ 0xb1, 63, 6, 0xb1, 43, 59 });
    try equal(478, @as(u16, @intCast(m.get(0))) >> 4);
    const before = s.strips.items.len;
    try t.click(.{ .preferences = .open });
    try click(t, .widget);
    try equal(before, s.strips.items.len);
    try equal(track, s.open.strip);
    try expect(b.long.items.len == 0 and b.m.lights.empty());
    t.render(8);
    try expect(s.engine.controls.empty());
    const file = try Project.write(alloc, s);
    defer alloc.free(file);
    const copy = try Project.read(alloc, 48000, file);
    defer copy.destroy();
    try equal(40, copy.remote.links.items.len);
    try equal(1023, copy.remote.links.items[0].from.top);
    try expect(Xd.existing(copy, 1) != null);
    for (copy.devices(track, &room)) |id| try expect(!copy.patch.find(id).?.state.courier.armed());
}

test "minilogue xd only sends slot selection on request and rejects ambiguous ports" {
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    try t.click(.{ .preferences = .open });
    try t.click(.{ .preferences = .{ .page = .xd } });
    try click(t, .{ .slot = false });
    try equal(0, t.ui.preferences.xd_slot);
    try click(t, .{ .slot = false });
    try equal(15, t.ui.preferences.xd_slot);
    try expect(b.m.lights.empty());
    try click(t, .select);
    const l = b.m.lights.pop() orelse return error.MissingSelection;
    try equal(53, l.expected);
    try equal(6, l.long);
    var bytes: [6]u8 = undefined;
    b.m.letters.pop(&bytes);
    try std.testing.expectEqualSlices(u8, &.{ 0xb1, 53, 127, 0xb1, 103, 120 }, &bytes);
    try expect(b.m.lights.empty());
    // Empty USER 16 has no package. Return to Z1 Chip to test an upload.
    try std.testing.expectError(error.NotOnScreen, t.spot(.{ .preferences = .{ .xd = .{ .file = .upload } } }));
    try click(t, .{ .slot = false });
    b.plug(&.{ Xd.input, Xd.output, Xd.output });
    try expect(Xd.port(b.m, .out) == null);
    try click(t, .widget);
    try click(t, .select);
    try click(t, .{ .file = .upload });
    try expect(t.ui.wants == null);
    try equal(0, t.s.remote.links.items.len);
    try expect(b.m.lights.empty());
    b.plug(&.{ Xd.input, Xd.output, "prologue SOUND" });
    try click(t, .{ .file = .upload });
    try expect(t.ui.wants == null);
    try click(t, .learn);
    try equal(Xd.profile(), t.ui.discovery.opt.profile.?);
    try equal(1, t.ui.discovery.opt.channel.?);
    try equal(Xd.port(b.m, .in).?, t.ui.discovery.input.?.slot);
    try equal(Xd.port(b.m, .out).?, t.ui.discovery.output.?.slot);
    const preview = @import("discovery.zig").profilePage;
    b.plug(&.{ Xd.output, Xd.input, Xd.output });
    preview(t.ui, t.s, Xd.profile());
    try expect(t.ui.discovery.output == null);
    try equal(Xd.port(b.m, .in).?, t.ui.discovery.input.?.slot);
    b.plug(&.{ Xd.input, Xd.output, "minilogue xd KBD/KNOB 2" });
    preview(t.ui, t.s, Xd.profile());
    try expect(t.ui.discovery.input == null);
    b.plug(&.{ "minilogue xd MIDI IN", "minilogue xd MIDI OUT", "prologue SOUND" });
    preview(t.ui, t.s, Xd.profile());
    try expect(t.ui.discovery.input == null and t.ui.discovery.output == null);
    try expect(b.m.lights.empty());
}

test "minilogue xd View Mappings reveals the company folder from a focused page" {
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    const ui = t.ui;
    ui.screen.resize(1000, 640);
    ui.command(t.s, .controls_view);
    ui.browser.search[0] = 'x';
    ui.browser.search_len = 1;
    ui.command(t.s, .mappings);
    try expect(ui.view == .grid and ui.side and ui.browser.open.contains(.mappings));
    try equal(0, ui.browser.search_len);
    try t.click(.{ .fold = .{ .company = .korg } });
    ui.command(t.s, .mappings);
    try t.click(.{ .mapping = .xd });
    try equal(.xd, ui.preferences.current.?);
    try expect(b.m.lights.empty());
    try equal(0, t.s.remote.links.items.len);
}

test "minilogue xd mappings search shows SH-4d and company surfaces without assigning them" {
    const b = try Bench.init(&.{ "SH-4d", "Keys" });
    defer b.deinit();
    const t = b.t;
    const ui = t.ui;
    t.ui.screen.resize(1000, 640);
    try t.click(.{ .fold = .{ .shelf = .mappings } });
    try t.click(.{ .fold = .{ .company = .roland } });
    try t.click(.{ .mapping = .sh4d });
    try equal(.sh4d, ui.preferences.current.?);
    try t.click(.{ .preferences = .close });
    for ([_][]const u8{ "korg xd", "sh4d", "Novation Launchpad X", "DeepMind" }, 0..) |words, i| {
        @memcpy(ui.browser.search[0..words.len], words);
        ui.browser.search_len = words.len;
        ui.browser.top = 0;
        if (i == 0) {
            _ = try t.spot(.{ .mapping = .xd });
            continue;
        }
        if (i == 1) {
            _ = try t.spot(.{ .mapping = .sh4d });
            continue;
        }
        const target = for (Mappings.items) |item| {
            if (i == 3 and item.target != .profile) continue;
            if (std.mem.startsWith(u8, item.name, if (i == 2) "Launchpad X" else "DeepMind")) break item.target;
        } else return error.MissingMapping;
        try t.click(.{ .mapping = target });
        if (i == 2) {
            try expect(ui.maker.open and ui.maker.port == null);
            try same("Launchpad X", ui.maker.shown.text());
        } else {
            try expect(ui.discovery.open and ui.discovery.output == null and ui.discovery.input == null);
        }
        try t.click(.{ .preferences = .close });
    }
    try expect(b.m.lights.empty());
    try equal(0, t.s.remote.links.items.len);
}

test "minilogue xd library follows selection, leaving edits and automation addresses intact" {
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    const ui = t.ui;
    const s = t.s;
    try expect(Xd.resource(0) == null and Xd.resource(15) == null);
    for (Xd.library.all, 1..) |voice, i| {
        const slot: u4 = @intCast(i);
        try same(if (slot == 1) "Symbiosis" else voice.name, Xd.resource(slot).?);
        var d = try Xd.panel(b.m, 1);
        Xd.setVoice(&d, slot);
        const page = &d.pages[5];
        try Module.Courier.validate(page.config);
        for (voice.params, voice.defaults, 0..) |name, percent, j| {
            try same(name, page.config.slots[j].name.text());
            try equal(j + 1, page.config.slots[j].number);
            try equal(percent, Module.Courier.xdPercent(page.values[j]));
        }
    }
    ui.screen.resize(1000, 640);
    ui.command(s, .mappings);
    const query = "Spider Silk";
    @memcpy(ui.browser.search[0..query.len], query);
    ui.browser.search_len = query.len;
    try t.click(.{ .mapping = .{ .oscillator = 5 } });
    try equal(5, ui.preferences.xd_slot);
    try click(t, .widget);
    var room: [Session.longest]u32 = undefined;
    const m = s.patch.find(s.devices(s.open.strip, &room)[5]).?;
    const c = m.state.courier;
    try same("Spider Silk", c.config.title.text());
    m.set(0, 1234);
    try t.click(.{ .preferences = .{ .page = .xd } });
    try click(t, .{ .slot = true });
    try same("Spider Silk", c.config.title.text());
    try expect(b.m.lights.empty());
    try click(t, .select);
    try same("Basalt", c.config.title.text());
    try same("Rings", c.config.slots[0].name.text());
    try equal(1234, m.get(0));
    try expect(!c.armed());
    var edited = c.config;
    edited.slots[0].name = .from("My edit");
    try c.configure(edited);
    Xd.retarget(s, 1, 11);
    try same("My edit", c.config.slots[0].name.text());
}
