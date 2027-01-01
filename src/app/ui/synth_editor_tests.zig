//! Full sessions with mock MIDI endpoints, no CoreMIDI output.
const std = @import("std");
const Bench = @import("surfaces_tests.zig").Bench;
const Test = @import("tests.zig").Test;
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Project = @import("../project.zig");
const Synth = @import("../synth_editor.zig");
const Panel = @import("synth_editor.zig");
const Korg = @import("../opsix_read.zig");
const DM = @import("../deepmind_read.zig");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;
const alloc = std.testing.allocator;
const ports = &.{ "Keys", "DeepMind12D(4)", "opsix module" };

fn click(t: Test, p: Panel.Press) !void {
    try t.click(.{ .preferences = .{ .synth = p } });
}
fn setup(t: Test, model: Synth.Model) !void {
    t.ui.screen.resize(1000, 640);
    t.ui.command(t.s, .mappings);
    try t.click(.{ .fold = .{ .company = if (model == .opsix) .korg else .behringer } });
    try t.click(.{ .mapping = .{ .synth = if (model == .opsix) .opsix else .deepmind_nrpn } });
    try equal(.synth, t.ui.preferences.current.?);
    if (model == .deepmind) try click(t, .{ .model = .deepmind });
    try equal(model, t.ui.preferences.synth.model);
}
fn back(t: Test, tab: Panel.Tab) !void {
    try t.click(.{ .board = .{ .widget = .synth } });
    try click(t, .{ .tab = tab });
}
test "synth editor installs each widget, binds only matching controls and persists disarmed" {
    for (std.enums.values(Synth.Model)) |model| {
        const b = try Bench.init(ports);
        defer b.deinit();
        const t = b.t;
        const s = t.s;
        const op = model == .opsix;
        try setup(t, model);
        try click(t, .track);
        const host = Synth.existing(s, 0, model) orelse return error.NotInstalled;
        try equal(1, host.get(7));
        const first = s.open.strip;
        const count = s.strips.items.len;
        var room: [Session.longest]u32 = undefined;
        const ids = s.devices(first, &room);
        try equal(@as(usize, if (op) 4 else 8), ids.len);
        try equal(@as(usize, if (op) 23 else 64), s.remote.links.items.len);
        const pair = Synth.Ports.find(model, b.m).?;
        for (s.remote.links.items) |link| {
            try equal(pair.uid, link.from.input.?);
            try equal(0, link.from.channel);
            try equal(@as(u14, if (model == .deepmind_nrpn) 255 else 127), link.from.top);
        }
        try t.click(.{ .board = .{ .widget = .synth_editor } });
        try equal(.editor, t.ui.preferences.synth.tab);
        var seen = std.StaticBitSet(128).empty;
        for (ids) |id| {
            const c = s.patch.find(id).?.state.courier;
            try expect(!c.armed());
            for (c.config.slots, 0..) |slot, i| {
                if (slot.mode == .off) continue;
                try expect(!seen.isSet(slot.number));
                seen.set(slot.number);
                const k = @import("../ui.zig").Setting{ .id = id, .index = i };
                if (slot.style == .button) {
                    const m = s.patch.find(id).?;
                    const on = m.get(i) >= 8192;
                    try click(t, .{ .toggle = k });
                    try expect(on != (m.get(i) >= 8192));
                } else _ = try t.spot(.{ .knob = k });
            }
        }
        try equal(@as(usize, if (op) 26 else 64), seen.count());
        const m = s.patch.find(ids[0]).?;
        const old = m.get(0);
        const at = try t.spot(.{ .knob = .{ .id = m.id, .index = 0 } });
        t.drag(at, .{ at[0], at[1] + 47 });
        try expect(m.get(0) != old);
        try click(t, .{ .arm = m.id });
        try expect(m.state.courier.changesOnly());
        t.render(8);
        try expect(s.engine.controls.empty());
        const file = try Project.write(alloc, s);
        defer alloc.free(file);
        const copy = try Project.read(alloc, 48000, file);
        defer copy.destroy();
        try equal(s.remote.links.items.len, copy.remote.links.items.len);
        try expect(Synth.existing(copy, 0, model) != null);
        try expect(!copy.patch.find(m.id).?.state.courier.armed());
        try click(t, .disarm);
        try expect(!m.state.courier.armed());
        if (op) {
            const ratio = s.patch.find(ids[1]).?;
            const prev = ratio.get(5) >> 7;
            try click(t, .{ .operator = 5 });
            try click(t, .{ .fine = .{ .up = true, .ratio = true } });
            try equal(prev + 1, ratio.get(5) >> 7);
            try click(t, .{ .fine = .{ .up = false, .ratio = true } });
            try equal(prev, ratio.get(5) >> 7);
        }
        try click(t, .{ .tab = .setup });
        try click(t, .track);
        try equal(first, s.open.strip);
        try equal(count, s.strips.items.len);
        try expect(b.m.lights.empty() and b.long.items.len == 0);
    }
}
test "synth editor USB names separate generations, split directions and ambiguous pairs" {
    const dm = Synth.Model.deepmind_nrpn;
    try expect(Synth.paired(dm, "DeepMind12D(4)", "DeepMind12D(4)"));
    try expect(!Synth.paired(dm, "DeepMind12D(4)", "DeepMind12D(3)"));
    try expect(!Synth.paired(dm, "DeepMind12", "DeepMind12D"));
    try expect(Synth.paired(.opsix, "opsix KBD/KNOB", "opsix SOUND"));
    try expect(!Synth.paired(.opsix, "opsix SOUND", "opsix KBD/KNOB"));
    for ([_][]const u8{ "DeepMind 6", "DeepMind12X", "DeepMind12 MIDI", "DeepMind12D()", "DeepMind12D(abc)" }) |name| try expect(!dm.matches(name, .in));
    for ([_][]const u8{ "opsix MIDI IN", "opsix MIDI", "opsix DIN", "opsixX", "opsix 2" }) |name| try expect(!Synth.Model.opsix.matches(name, .in));
    const b = try Bench.init(&.{ "opsix module", "opsix module 2", "DeepMind12D(3)", "DeepMind12D(4)" });
    defer b.deinit();
    try expect(Synth.Ports.find(.opsix, b.m) == null);
    try expect(Synth.Ports.find(dm, b.m) == null);
    try setup(b.t, .opsix);
    try click(b.t, .track);
    try click(b.t, .{ .tab = .sounds });
    try click(b.t, .read);
    try expect(Synth.existing(b.t.s, 0, .opsix) == null);
    try expect(b.m.lights.empty() and b.long.items.len == 0);
}
test "synth editor DeepMind reads require the selected ID and input, stage local sound and apply atomically" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    t.ui.presets.list.folder = buf[0..try tmp.dir.realPath(std.testing.io, &buf)];
    const st = &t.ui.preferences.synth;
    try setup(t, .deepmind_nrpn);
    try click(t, .{ .device_id = true });
    try click(t, .track);
    const p = Synth.existing(t.s, 0, .deepmind_nrpn).?;
    var room: [Session.longest]u32 = undefined;
    const ids = t.s.devices(t.s.open.strip, &room);
    const tone = t.s.patch.find(ids[0]).?;
    const initial = tone.get(0);
    try back(t, .sounds);
    try click(t, .from_track);
    try click(t, .name);
    _ = t.ui.key(t.s, 'D', .{ .text = "Dusk" });
    _ = t.ui.key(t.s, '\r', .{});
    try click(t, .save);
    try equal(1, st.library.names.items.len);
    try same("Dusk", st.library.names.items[0].text());
    try click(t, .{ .select = 1 });
    try click(t, .read);
    const pair = Synth.Ports.find(.deepmind_nrpn, b.m).?;
    const req = b.m.lights.pop() orelse return error.MissingRequest;
    try equal(pair.destination, req.expected);
    try equal(8, req.long);
    var msg: [8]u8 = undefined;
    b.m.letters.pop(&msg);
    try std.testing.expectEqualSlices(u8, &DM.request(1), &msg);
    var frame = [_]u8{ 0xf0, 0, 0x20, 0x32, 0x20, 0, 4, 7 } ++ @as([280]u8, @splat(0)) ++ [_]u8{0xf7};
    frame[8 + 5 * 8] = 0x10;
    frame[8 + 5 * 8 + 5] = 77;
    b.say(pair.input, &frame);
    frame[5] = 1;
    b.say(pair.input - 1, &frame);
    try expect(st.waiting != null and st.bank[1] == null);
    b.say(pair.input, &frame);
    try expect(st.waiting == null);
    try equal(Module.Courier.dmValue(205), st.bank[1].?.values[39].?);
    try equal(initial, tone.get(0));
    try click(t, .{ .amount = 50 });
    const last = t.s.patch.find(ids[7]).?.state.courier;
    last.armChanges(t.s.patch.find(ids[7]).?);
    try std.testing.expectError(error.Busy, st.bank[1].?.apply(t.s, p));
    try equal(initial, tone.get(0));
    last.arm(false);
    try click(t, .apply);
    try equal(@divTrunc(initial + Module.Courier.dmValue(205) + 1, 2), tone.get(0));
    try click(t, .{ .load = 0 });
    try click(t, .apply);
    try equal(initial, tone.get(0));
    t.render(8);
    try expect(t.s.engine.controls.empty() and b.m.lights.empty() and b.long.items.len == 0);
}
test "synth editor opsix uses MIDI-CI only after READ EDIT and preserves the four missing CCs" {
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    const st = &t.ui.preferences.synth;
    try setup(t, .opsix);
    try click(t, .track);
    var room: [Session.longest]u32 = undefined;
    const ids = t.s.devices(t.s.open.strip, &room);
    const level = t.s.patch.find(ids[0]).?;
    const play = t.s.patch.find(ids[3]).?;
    play.set(0, 4400);
    play.set(3, 123);
    play.set(4, 321);
    play.set(5, 4321);
    const initial = level.get(0);
    try back(t, .sounds);
    try expect(b.m.lights.empty() and b.long.items.len == 0);
    try click(t, .read);
    const pair = Synth.Ports.find(.opsix, b.m).?;
    var sim = Korg.Simulation{};
    b.say(pair.input - 1, sim.discovery(&st.reader));
    try expect(st.waiting != null and st.bank[0] == null);
    b.say(pair.input, sim.discovery(&st.reader));
    b.say(pair.input, sim.capabilities(&st.reader));
    b.say(pair.input, sim.data(&st.reader));
    try expect(st.waiting == null);
    try equal(102 << 7, st.bank[0].?.values[102].?);
    try equal(initial, level.get(0));
    try click(t, .apply);
    try equal(102 << 7, level.get(0));
    try equal(4400, play.get(0));
    try equal(123, play.get(3));
    try equal(321, play.get(4));
    try equal(4321, play.get(5));
    t.render(8);
    try expect(t.s.engine.controls.empty() and b.m.lights.empty());
    try click(t, .read);
    try click(t, .{ .tab = .editor });
    try expect(st.waiting == null and !st.reader.active());
    try click(t, .{ .tab = .sounds });
    try click(t, .read);
    b.plug(&.{ "Keys", "DeepMind12D(4)" });
    b.tick();
    try expect(st.waiting == null and !st.reader.active());
}

test "synth editor DeepMind round-trips the full cutoff sweep and excludes short ranges" {
    const Courier = Module.Courier;
    var buf: [96]u8 = undefined;
    for (0..256) |n| {
        const raw: u8 = @intCast(n);
        const val = Courier.dmValue(raw);
        try equal(raw, Courier.dmRaw(val));
        try std.testing.expectEqualSlices(u8, &.{ 0xb0, 99, 0, 0xb0, 98, 39, 0xb0, 6, raw >> 7, 0xb0, 38, raw & 127 }, try Courier.encode(.{ .mode = .dm_nrpn, .number = 39 }, 0, val, &buf));
    }
    for ([_]u14{ 37, 38, 50, 92, 16383 }) |n| try std.testing.expectError(error.BadControlNumber, Courier.encode(.{ .mode = .dm_nrpn, .number = n }, 0, 16383, &buf));
}

test "synth editor both instruments on channel one ignore each other's messages and never echo the panel" {
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    const s = t.s;
    b.m.takeover = .jump;
    try setup(t, .deepmind_nrpn);
    try click(t, .track);
    var room: [Session.longest]u32 = undefined;
    const tone = s.patch.find(s.devices(s.open.strip, &room)[0]).?;
    try back(t, .editor);
    try click(t, .{ .arm = tone.id });
    try click(t, .{ .model = .opsix });
    try click(t, .track);
    const ids = s.devices(s.open.strip, &room);
    const level = s.patch.find(ids[0]).?;
    const ratio = s.patch.find(ids[1]).?;
    try back(t, .editor);
    try click(t, .{ .arm = level.id });
    try click(t, .{ .arm = ratio.id });
    const dm = Synth.Ports.find(.deepmind_nrpn, b.m).?.input;
    const op = Synth.Ports.find(.opsix, b.m).?.input;
    const old = tone.get(0);
    const first = level.get(0);
    const cutoff = [_]u8{ 0xb0, 99, 0, 0xb0, 98, 39, 0xb0, 6, 0, 0xb0, 38, 52 };
    b.say(op, &cutoff);
    b.say(dm, &.{ 0xb0, 102, 126 });
    try equal(old, tone.get(0));
    try equal(first, level.get(0));
    b.say(dm, &cutoff);
    b.say(dm, &.{ 0xb0, 99, 0, 0xb0, 98, 41, 0xb0, 6, 1, 0xb0, 38, 32 });
    b.say(op, &.{ 0xb0, 102, 126 });
    b.say(op, &.{ 0xb0, 108, 30 });
    try equal(Module.Courier.dmValue(52), tone.get(0));
    try equal(Module.Courier.dmValue(160), tone.get(1));
    try equal(126, level.get(0) >> 7);
    try equal(30, ratio.get(0) >> 7);
    try equal(87, s.remote.links.items.len);
    t.render(8);
    try expect(s.engine.controls.empty());
    try click(t, .disarm);
    try expect(!level.state.courier.armed() and !ratio.state.courier.armed());
    try expect(tone.state.courier.armed());
    try click(t, .{ .model = .deepmind_nrpn });
    try click(t, .disarm);
    try expect(!tone.state.courier.armed());
}

test "synth editor partial opsix sounds leave absent controls untouched and switch only at midpoint" {
    var a = Synth.Sound{ .model = .opsix };
    a.values[1] = 78;
    a.values[65] = 0;
    a.values[70] = 1024;
    a.values[74] = 0;
    var b = a;
    b.values[1] = null;
    b.values[65] = 16383;
    b.values[70] = 14700;
    b.values[74] = 10000;
    const before = Synth.Sound.blend(&a, &b, 45).?;
    const at = Synth.Sound.blend(&a, &b, 50).?;
    try equal(null, at.values[1]);
    try equal(0, before.values[65].?);
    try equal(1024, before.values[70].?);
    try equal(16383, at.values[65].?);
    try equal(14700, at.values[70].?);
    try equal(5000, at.values[74].?);
    b.model = .deepmind;
    try expect(Synth.Sound.blend(&a, &b, 50) == null);
}
