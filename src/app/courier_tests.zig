//! MIDI Control assignments travel with a song. Permission to send belongs to the player.
const std = @import("std");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Luggage = @import("luggage.zig");
const Compare = @import("compare.zig");
const Freeze = @import("freeze.zig");
const Module = @import("../rack/module.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const fails = std.testing.expectError;

const template = "F0 7D {v} F7";
fn assignments() Module.Courier.Config {
    var cfg = Module.Courier.Config{ .name = .from("Studio Synth"), .channel = 15 };
    cfg.slots[0] = .{ .mode = .cc, .number = 74, .name = .from("Cutoff") };
    cfg.slots[1] = .{ .mode = .pair, .number = 31 };
    cfg.slots[2] = .{ .mode = .nrpn, .number = 15555 };
    cfg.slots[7] = .{ .mode = .sysex, .name = .from("Délai"), .pattern = .from(template) };
    return cfg;
}
fn add(s: *Session, i: usize) !*Module {
    const m = try s.load(i, .{ .kind = .courier }, null);
    try m.state.courier.configure(assignments());
    m.set(0, 8317);
    m.set(7, 16111);
    return m;
}
fn arm(m: *Module) !void {
    m.state.courier.route(2, 123);
    m.state.courier.arm(true);
    try expect(m.state.courier.armed());
}
fn checkCopy(m: *Module) !void {
    try expect(m.state == .courier);
    const c = m.state.courier;
    try std.testing.expectEqualDeep(assignments(), c.config);
    try equal(8317, m.get(0));
    try equal(16111, m.get(7));
    try expect(!c.armed());
    // No port is inherited, even if this machine has something at the same index.
    c.arm(true);
    try expect(!c.armed());
}
fn checkTrack(s: *Session, i: usize) !void {
    var room: [Session.longest]u32 = undefined;
    const devices = s.devices(i, &room);
    try equal(1, devices.len);
    try checkCopy(s.patch.find(devices[0]).?);
}

test "MIDI Control saves assignments and knob positions without a live port" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try add(s, 0);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    try arm(m);
    var draft = try Project.Draft.init(alloc, s);
    defer draft.deinit();
    var cfg = assignments();
    cfg.slots[1].number = 19;
    try m.state.courier.configure(cfg);
    const saved = try draft.text(alloc);
    defer alloc.free(saved);
    try std.testing.expectEqualStrings(text, saved);
    const loaded = try Project.read(alloc, 48000, saved);
    defer loaded.destroy();
    try checkTrack(loaded, 0);
    try fails(error.FreezeOutside, Freeze.check(loaded, 0));

    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const old = try Compare.read(a, saved);
    const new = try Compare.read(a, try Project.write(a, s));
    const report = try Compare.compare(a, &old, &new);
    for (report.lines) |line| {
        if (std.mem.find(u8, line.text, "MIDI assignments") != null) return;
    }
    return error.MissingChange;
}

test "MIDI Control duplicates, presets, chains and tracks in another song start disarmed" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const i = try s.addTrack(.midi);
    const m = try add(s, i);
    try arm(m);
    try Project.copyTrack(alloc, s, i);
    try checkTrack(s, i + 1);

    const other = try Session.create(alloc, 48000);
    defer other.destroy();
    const track = try Luggage.write(alloc, s, Session.bit(i));
    defer alloc.free(track);
    const taken = try Luggage.take(alloc, other, track, &.{}, null);
    try checkTrack(other, taken.first);
    const device = try Luggage.writeDevice(alloc, s, m.id);
    defer alloc.free(device);
    const clone = try Luggage.takeDevice(alloc, other, device, 0, null);
    try checkCopy(clone);
    const chain = try Project.writeChain(alloc, s, m.id);
    defer alloc.free(chain);
    const first = try Project.takeChain(alloc, other, chain, "Hardware");
    try checkCopy(other.patch.find(first).?);
    try expect(m.state.courier.armed());

    const preset = try Project.writePreset(alloc, s, m.id);
    defer alloc.free(preset);
    const replaced = try Project.takePreset(alloc, s, m.id, preset);
    try checkCopy(s.patch.find(replaced).?);
}

test "MIDI Control widget graphics survive projects, presets and undo without selecting an audio input" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try add(s, 0);
    const synth = try s.load(0, .{ .kind = .pigeon }, null);
    const p = synth.state.pigeon;
    p.name = .from("Studio Synth");
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const original = try Project.writePreset(a, s, m.id);
    for ([_][]const u8{ "\"title\"", "\"accent\"", "\"style\"", "\"column\"", "\"widget\"" }) |field| {
        try expect(std.mem.find(u8, original, field) == null);
    }
    try expect(std.mem.find(u8, try Project.writePreset(a, s, synth.id), "\"widget\"") == null);
    try s.history.mark(s);
    p.widget_name = .from("Percusión");
    p.widget_color = 0x017ffc;
    p.widget_kit = true;
    p.widget_part = 5;
    p.widget_pair = 128;
    p.widget_pads[0] = .from("Kick");
    p.widget_pads[15] = .from("Ride");
    const expected = p.widget();
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    try expect(p.widget().empty());
    try expect(try s.history.redo(s));
    try std.testing.expectEqualDeep(expected, p.widget());

    var cfg = assignments();
    cfg.title = .from("Percusión controls");
    cfg.accent = 0xfafe40;
    cfg.slots[7].style = .button;
    cfg.slots[7].column = 0;
    cfg.slots[1].style = .fader;
    try m.state.courier.configure(cfg);
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    try std.testing.expectEqualDeep(assignments(), m.state.courier.config);
    try expect(try s.history.redo(s));
    try std.testing.expectEqualDeep(cfg, m.state.courier.config);

    const song = try Project.write(a, s);
    const loaded = try Project.read(alloc, 48000, song);
    defer loaded.destroy();
    const copy = loaded.patch.find(synth.id).?;
    try std.testing.expectEqualDeep(expected, copy.state.pigeon.widget());
    try std.testing.expectEqualStrings("Studio Synth", copy.state.pigeon.name.text());
    try equal(0, copy.get(1));
    try std.testing.expectEqualDeep(cfg, loaded.patch.find(m.id).?.state.courier.config);
    const panel = try Project.writePreset(a, s, m.id);
    const device = try Project.writePreset(a, s, synth.id);
    const new_m = s.patch.find(try Project.takePreset(alloc, s, m.id, panel)).?;
    const new_synth = s.patch.find(try Project.takePreset(alloc, s, synth.id, device)).?;
    try std.testing.expectEqualDeep(cfg, new_m.state.courier.config);
    try std.testing.expectEqualDeep(expected, new_synth.state.pigeon.widget());
    try equal(0, new_synth.get(1));
}

test "MIDI Control widget rejects malformed layouts before replacing a live instrument" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try add(s, 0);
    const synth = try s.load(0, .{ .kind = .pigeon }, null);
    synth.state.pigeon.widget_part = 4;
    synth.state.pigeon.widget_pads[0] = .from("Kick");
    var cfg = assignments();
    cfg.accent = 12;
    cfg.slots[0].column = 1;
    try m.state.courier.configure(cfg);
    try arm(m);
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const panel = try Project.writePreset(a, s, m.id);
    const device = try Project.writePreset(a, s, synth.id);
    const last = s.patch.last_id;
    for ([_]struct { *const Module, []const u8, []const u8, []const u8 }{
        .{ m, panel, "\"accent\":12", "\"accent\":16777216" },
        .{ m, panel, "\"column\":1", "\"column\":8" },
        .{ synth, device, "\"part\":4", "\"part\":6" },
        .{ synth, device, "\"pair\":0", "\"pair\":129" },
        .{ synth, device, "\"color\":0", "\"color\":16777216" },
        .{ synth, device, "Kick", "Ki\\nck" },
        .{ synth, device, "\"Kick\"", "\"\",\"\",\"\",\"\",\"\",\"\",\"\",\"\",\"\",\"\",\"\",\"\",\"\",\"\",\"\",\"\",\"Kick\"" },
    }) |change| {
        const bad = try std.mem.replaceOwned(u8, a, change[1], change[2], change[3]);
        try fails(error.NoPreset, Project.takePreset(alloc, s, change[0].id, bad));
        try fails(error.NoPreset, Luggage.takeDevice(alloc, s, bad, 0, null));
        try equal(last, s.patch.last_id);
        try expect(s.patch.find(synth.id) == synth and s.patch.find(m.id) == m and m.state.courier.armed());
    }
}

test "MIDI Control rejects invalid templates and assignments before replacing a live device" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try add(s, 0);
    try arm(m);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const broken = try std.mem.replaceOwned(u8, alloc, text, template, "F0 7D {v} FF");
    defer alloc.free(broken);
    try fails(error.NotAProject, Project.read(alloc, 48000, broken));

    const preset = try Project.writePreset(alloc, s, m.id);
    defer alloc.free(preset);
    const count = s.patch.modules.items.len;
    const last = s.patch.last_id;
    for ([_][2][]const u8{
        .{ template, "F0 7D F7" },
        .{ template, template ++ @as([90]u8, @splat(' ')) },
        .{ "Studio Synth", "Studio\\n Synth" },
        .{ "\"number\":74", "\"number\":120" },
        .{ "\"slots\":[", "\"slots\":[{\"mode\":\"off\",\"number\":0,\"name\":\"\",\"pattern\":\"\"}," },
    }) |change| {
        const bad = try std.mem.replaceOwned(u8, alloc, preset, change[0], change[1]);
        defer alloc.free(bad);
        try fails(error.NoPreset, Project.takePreset(alloc, s, m.id, bad));
        try fails(error.NoPreset, Luggage.takeDevice(alloc, s, bad, 0, null));
        try equal(count, s.patch.modules.items.len);
        try equal(last, s.patch.last_id);
        try expect(s.patch.find(m.id) == m and m.state.courier.armed());
    }
}

test "MIDI Control undo preserves a live knob gesture but never arms a changed or restored device" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try add(s, 0);
    const c = m.state.courier;
    try s.history.mark(s);
    const count = s.history.count;
    try arm(m);
    try s.history.mark(s);
    try equal(count, s.history.count);
    m.set(0, 12);
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    try equal(8317, m.get(0));
    try expect(c.armed());
    var cfg = assignments();
    cfg.channel = 3;
    cfg.slots[0].number = 71;
    try c.configure(cfg);
    try s.history.mark(s);
    try arm(m);
    try expect(try s.history.undo(s));
    try std.testing.expectEqualDeep(assignments(), c.config);
    try expect(!c.armed());
    try expect(try s.history.redo(s));
    try std.testing.expectEqualDeep(cfg, c.config);

    try arm(m);
    try s.removeModule(m.id);
    try s.history.mark(s);
    try expect(!c.armed());
    try expect(try s.history.undo(s));
    try expect(s.patch.find(m.id) == m and !c.armed());
    try arm(m);
    try expect(try s.history.redo(s));
    try expect(s.patch.find(m.id) == null and !c.armed());
}

test "MIDI Control wakes an idle engine and shares one output fairly without slowing another" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const e = &s.engine;
    var buf: [64]@import("../rack/signal.zig").Pair = undefined;
    for (0..3) |i| {
        const m = try s.load(0, .{ .kind = .courier }, null);
        const c = m.state.courier;
        var cfg = Module.Courier.Config{};
        for (&cfg.slots) |*slot| slot.* = .{ .mode = .cc, .number = @intCast(10 + i) };
        try c.configure(cfg);
        c.route(if (i == 2) 1 else 0, if (i == 2) 110 else 100);
    }
    for (0..12) |_| e.render(&buf);
    try expect(e.controls.empty());
    e.quiet = 20;
    for (s.patch.modules.items) |m| if (m.kind == .courier) {
        m.state.courier.arm(true);
    };
    var last: ?u8 = null;
    for (0..6) |_| {
        e.render(&buf);
        const a = e.controls.pop() orelse return error.Silent;
        const b = e.controls.pop() orelse return error.Silent;
        try expect(a.port != b.port and e.controls.empty());
        const shared = if (a.port == 0) a else b;
        const separate = if (a.port == 1) a else b;
        try equal(12, separate.bytes[1]);
        try expect(shared.bytes[1] != last);
        last = shared.bytes[1];
        // Two more 64-frame blocks fit before the 4 ms deadline.
        e.render(&buf);
        e.render(&buf);
        try expect(e.controls.empty());
    }
}
