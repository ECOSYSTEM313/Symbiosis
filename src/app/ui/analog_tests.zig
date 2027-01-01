const std = @import("std");
const Midi = @import("../midi.zig");
const Analog = @import("../analog_synth.zig");
const Editor = @import("analog_synth.zig");
const Test = @import("tests.zig").Test;
const Bench = @import("surfaces_tests.zig").Bench;
const Session = @import("../session.zig");
const Device = @import("../widget.zig");
const Project = @import("../project.zig");
const Module = @import("../../rack/module.zig");
const eq = std.testing.expectEqual;
const ok = std.testing.expect;
const same = std.testing.expectEqualStrings;
const a = std.testing.allocator;
const ports = &[_][]const u8{ "KOBOL EXPANDER", "K-2", "MODEL D", "CAT" };
fn click(t: Test, p: Editor.Press) !void {
    try t.click(.{ .preferences = .{ .synth = .{ .analog = p } } });
}
fn enter(t: Test, model: Analog.Model) !void {
    t.ui.screen.resize(1000, 640);
    t.ui.command(t.s, .mappings);
    try t.click(.{ .fold = .{ .company = .behringer } });
    try t.click(.{ .mapping = .{ .analog = model } });
    try eq(.synth, t.ui.preferences.current.?);
    try ok(t.ui.preferences.synth.show_analog);
    try eq(model, t.ui.preferences.synth.analog.model);
}
test "analog desktops build four independent routes, duplicate-safe and unarmed after project recall" {
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    const s = t.s;
    const before = s.strips.items.len;
    try enter(t, .model_d);
    try click(t, .{ .channel = true });
    try click(t, .all);
    try eq(before + 4, s.strips.items.len);
    const first = s.open.strip;
    var room: [Session.longest]u32 = undefined;
    for (std.enums.values(Analog.Model), ports, 0..) |model, port, k| {
        const ch: u4 = if (model == .model_d) 1 else 0;
        const p = Analog.existing(s, model, ch) orelse return error.MissingSynth;
        try same(port, p.state.pigeon.name.text());
        try eq(1, p.get(7));
        try eq(0, p.get(1));
        const ids = s.devices(first + k, &room);
        try eq(1, ids.len);
        const m = s.patch.find(ids[0]).?;
        try ok(!m.state.courier.armed());
        try eq(8192, m.get(0));
        const cfg = m.state.courier.config;
        try eq(.bend, cfg.slots[0].mode);
        try eq(ch, cfg.channel);
        if (model == .model_d) {
            try eq(.cc, cfg.slots[1].mode);
            try eq(1, cfg.slots[1].number);
        } else try eq(.off, cfg.slots[1].mode);
    }
    t.render(10);
    try ok(s.engine.controls.empty() and b.m.lights.empty());
    try std.testing.expectError(error.AlreadyAdded, Analog.installAll(s, b.m, .{ 0, 0, 1, 0 }));
    const file = try Project.write(a, s);
    defer a.free(file);
    const copy = try Project.read(a, 48000, file);
    defer copy.destroy();
    try ok(Analog.existing(copy, .model_d, 1) != null);
    try ok(Analog.existing(copy, .cat, 0) != null);
    try eq(before + 4, copy.strips.items.len);
    try eq(0, s.remote.links.items.len);
}
test "analog desktops decline a partial batch or ambiguous destination" {
    const b = try Bench.init(&.{ "KOBOL EXPANDER", "K-2", "MODEL D", "CAT 2", "CAT" });
    defer b.deinit();
    const before = b.t.s.strips.items.len;
    try eq(null, Analog.Output.find(b.m, .cat));
    try std.testing.expectError(error.NoSuchPort, Analog.installAll(b.t.s, b.m, @splat(0)));
    try eq(before, b.t.s.strips.items.len);
    try ok(!Analog.Model.cat.matches("CATALYST"));
    try ok(!Analog.Model.k2.matches("K-20"));
    try ok(Analog.Model.k2.matches("K-2 MK II"));
    try ok(!Analog.Model.model_d.matches("Model 24"));
}
test "analog desktops bend full range, endpoint and center button" {
    var buf: [96]u8 = undefined;
    for ([_]u14{ 0, 1, 8191, 8192, 8193, 16383 }) |v| {
        const wire = try Module.Courier.encode(.{ .mode = .bend }, 15, v, &buf);
        try std.testing.expectEqualSlices(u8, &.{ 0xef, @intCast(v & 127), @intCast(v >> 7) }, wire);
    }
    try std.testing.expectError(error.BadControlNumber, Module.Courier.encode(.{ .mode = .bend, .number = 1 }, 0, 0, &buf));
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    try enter(t, .cat);
    try click(t, .track);
    var room: [Session.longest]u32 = undefined;
    const m = t.s.patch.find(t.s.devices(t.s.open.strip, &room)[0]).?;
    const c = m.state.courier;
    try t.click(.{ .board = .{ .widget = .{ .arm = .{ .id = m.id, .changes = true } } } });
    try ok(c.changesOnly());
    t.render(10);
    try ok(t.s.engine.controls.empty());
    m.set(0, 14000);
    t.render(10);
    const sent = t.s.engine.controls.pop() orelse return error.NoBend;
    try eq(53, sent.endpoint);
    try std.testing.expectEqualSlices(u8, &.{ 0xe0, 48, 109 }, sent.bytes[0..sent.len]);
    try t.click(.{ .board = .{ .widget = .{ .center = m.id } } });
    try eq(8192, m.get(0));
    t.render(10);
    const home = t.s.engine.controls.pop() orelse return error.NoCenter;
    try std.testing.expectEqualSlices(u8, &.{ 0xe0, 0, 64 }, home.bytes[0..home.len]);
    const center = try t.spot(.{ .board = .{ .widget = .{ .ribbon = m.id } } });
    for ([_]bool{ false, true }) |lost| {
        t.ui.down(t.s, center[0], center[1], 1);
        try eq(8192, m.get(0));
        t.ui.move(t.s, if (lost) -100 else 2000, center[1] + 50);
        try eq(if (lost) @as(i32, 0) else 16383, m.get(0));
        t.render(10);
        const edge = t.s.engine.controls.pop() orelse return error.NoEdge;
        try eq(53, edge.endpoint);
        try eq(0xe0, edge.bytes[0]);
        if (lost) t.ui.empty(t.s) else t.ui.up(t.s, 2000, center[1]);
        try eq(8192, m.get(0));
        t.render(10);
        const released = t.s.engine.controls.pop() orelse return error.NoRelease;
        try std.testing.expectEqualSlices(u8, &.{ 0xe0, 0, 64 }, released.bytes[0..released.len]);
    }
    const cat = Analog.existing(t.s, .cat, 0).?.state.pigeon;
    b.plug(&.{ "KOBOL EXPANDER", "K-2", "MODEL D", "CAT", "CAT 2" });
    b.tick();
    try ok(!c.armed());
    try eq(Module.Pigeon.nobody, cat.port.load(.acquire));
    try t.click(.{ .board = .{ .widget = .{ .arm = .{ .id = m.id, .changes = true } } } });
    try ok(!c.armed());
    b.plug(ports);
    b.tick();
    try eq(4, cat.port.load(.acquire));
    try ok(!c.armed());
    try t.click(.{ .board = .{ .widget = .{ .analog = true } } });
    try eq(.sheet, t.ui.preferences.synth.analog.tab);
    try eq(.cat, t.ui.preferences.synth.analog.model);
}
test "analog desktops patch sheets support silent numeric edits, switches, cables and guarded local recall" {
    var dir = std.testing.tmpDir(.{});
    defer dir.cleanup();
    var folder: [std.fs.max_path_bytes]u8 = undefined;
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    t.ui.presets.list.folder = folder[0..try dir.dir.realPath(std.testing.io, &folder)];
    const st = &t.ui.preferences.synth.analog;
    try enter(t, .k2);
    for (std.enums.values(Analog.Model)) |model| {
        try click(t, .{ .model = model });
        try click(t, .{ .tab = .sheet });
        try ok(st.sheet().valid());
        var n: usize = 0;
        for (model.rows(), 0..) |r, i| for (r.slots, 0..) |p, j| {
            if (p.name.len == 0) continue;
            try ok(p.initial <= p.max());
            _ = try t.spot(.{ .preferences = .{ .synth = .{ .analog = .{ .control = .{ .r = @intCast(i), .i = @intCast(j) } } } } });
            n += 1;
        };
        try ok(n >= 25);
    }
    try click(t, .{ .model = .k2 });
    try click(t, .{ .tab = .sheet });
    const wave = st.sheet().values[0][0];
    try click(t, .{ .control = .{ .r = 0, .i = 0 } });
    try eq(wave + 1, st.sheet().values[0][0]);
    const start = try t.spot(.{ .preferences = .{ .synth = .{ .analog = .{ .control = .{ .r = 0, .i = 1 } } } } });
    t.drag(start, .{ start[0] + 56, start[1] });
    try eq(28, st.sheet().values[0][1]);
    try click(t, .{ .tab = .library });
    try click(t, .{ .note = 0 });
    _ = t.ui.key(t.s, 'L', .{ .text = "LFO to cutoff" });
    _ = t.ui.key(t.s, '\r', .{});
    try click(t, .name);
    _ = t.ui.key(t.s, 'G', .{ .text = "Glass" });
    _ = t.ui.key(t.s, '\r', .{});
    try click(t, .save);
    try eq(1, st.library.names.items.len);
    try click(t, .{ .tab = .sheet });
    try click(t, .{ .step = true });
    try click(t, .{ .tab = .library });
    try click(t, .{ .load = 0 });
    try ok(st.replace != null);
    try click(t, .{ .load = 0 });
    try same("LFO to cutoff", st.sheet().cables[0].text());
    try eq(28, st.sheet().values[0][1]);
    try ok(b.m.lights.empty() and b.long.items.len == 0);
}
test "analog desktops Model D setting is single, non-broadcast and requires fresh confirmation" {
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    try enter(t, .model_d);
    try click(t, .{ .tab = .settings });
    try click(t, .{ .device_id = true });
    try click(t, .{ .adjust = .{ .index = 0, .up = true } });
    try click(t, .{ .review = 0 });
    try ok(b.m.lights.empty());
    try click(t, .cancel);
    try t.gone(.{ .preferences = .{ .synth = .{ .analog = .send } } });
    try click(t, .{ .review = 0 });
    try click(t, .send);
    const msg = b.m.lights.pop() orelse return error.NoSetting;
    try eq(52, msg.expected);
    try eq(11, msg.long);
    var bytes: [11]u8 = undefined;
    b.m.letters.pop(&bytes);
    try std.testing.expectEqualSlices(u8, &.{ 0xf0, 0, 0x20, 0x32, 0, 1, 0x0a, 1, 0, 1, 0xf7 }, &bytes);
    try eq(null, Analog.Parameter.transpose.message(0, 25));
    try click(t, .{ .review = 0 });
    b.plug(&.{ "CAT", "K-2", "Other", "MODEL D" });
    try click(t, .send);
    try ok(b.m.lights.empty());
}

test "analog desktops custom bend widget defaults to center and validates output-only slots" {
    const head =
        \\{"version":1,"name":"Keys","output":"Keys","input":"Keys","pages":[{"title":"PLAY","controls":[{"name":"Bend","mode":"bend"
    ;
    const tail = "}]}]}";
    const default = try Device.parse(a, head ++ tail, null);
    try eq(8192, default.pages[0].values[0]);
    const low = try Device.parse(a, head ++ ",\"value\":0" ++ tail, null);
    try eq(0, low.pages[0].values[0]);
    try std.testing.expectError(error.InvalidWidget, Device.parse(a, head ++ ",\"listen\":true" ++ tail, null));
}
test "analog desktops mono returns only change the chosen track after SET RETURN" {
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    t.s.inputs = 4;
    _ = try Analog.installAll(t.s, b.m, .{ 7, 0, 0, 0 });
    try enter(t, .kobol);
    try eq(7, t.ui.preferences.synth.analog.channels[0]);
    const p = Analog.existing(t.s, .kobol, 7).?;
    try click(t, .{ .input = true });
    try click(t, .{ .input = true });
    try eq(null, Module.Pigeon.way(p));
    try click(t, .apply_input);
    try eq(Module.wayFor(1, 1), Module.Pigeon.way(p).?);
    try eq(null, Module.Pigeon.way(Analog.existing(t.s, .cat, 0).?));
    try click(t, .{ .input = false });
    try click(t, .{ .input = false });
    try click(t, .apply_input);
    try eq(null, Module.Pigeon.way(p));
}

test "analog desktops starter mirrors the USB mappings and has no notes or active outputs" {
    const b = try Bench.init(ports);
    defer b.deinit();
    const s = try Project.load(std.testing.io, a, 48000, "Docs/Analog Desktops.symbiosis");
    defer s.destroy();
    try eq(4, s.strips.items.len);
    var room: [Session.longest]u32 = undefined;
    for (std.enums.values(Analog.Model), 0..) |model, i| {
        const expected = try Analog.panel(b.m, model, 0);
        var path: [128]u8 = undefined;
        const file = try std.fmt.bufPrint(&path, "Docs/Widgets/{s}.symbiosis-widget", .{model.title()});
        const json = try std.Io.Dir.cwd().readFileAlloc(std.testing.io, file, a, .limited(128 * 1024));
        defer a.free(json);
        const widget = try Device.parse(a, json, null);
        try same(expected.name.text(), widget.name.text());
        try same(expected.out.text(), widget.out.text());
        try ok(std.meta.eql(expected.pages[0], widget.pages[0]));
        const p = @import("widget.zig").host(s, i) orelse return error.MissingHost;
        try eq(p.id, Analog.existing(s, model, 0).?.id);
        try eq(1, p.get(7));
        try eq(0, p.get(1));
        try eq(0, s.at(.{ .strip = i, .scene = 0 }).?.body.notes.clip.count);
        const ids = s.devices(i, &room);
        try eq(1, ids.len);
        const page = s.patch.find(ids[0]).?;
        try ok(!page.state.courier.armed());
        try eq(8192, page.get(0));
        try ok(std.meta.eql(expected.pages[0].config, page.state.courier.config));
    }
}
