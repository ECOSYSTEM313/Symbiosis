//! CoreMIDI is replaced by an isolated bench. The reply comes from the
//! symbiosis/pro-8000 firmware simulator's linked-filter test patch.
const std = @import("std");
const Test = @import("tests.zig").Test;
const Bench = @import("surfaces_tests.zig").Bench;
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Pro = @import("../pro800.zig");
const Panel = @import("pro800.zig");
const Midi = @import("../midi.zig");
const Module = @import("../../rack/module.zig");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;
const alloc = std.testing.allocator;
const ports = &.{ "SH-4d", "DeepMind12D(4)", "PRO 800" };
const fixture = @embedFile("pro800_snapshot.bin");

fn click(t: Test, p: Panel.Press) !void {
    try t.click(.{ .preferences = .{ .pro800 = p } });
}

fn setup(t: Test, fw: Pro.Firmware) !void {
    t.ui.screen.resize(1000, 640);
    t.ui.command(t.s, .mappings);
    try t.click(.{ .fold = .{ .company = .behringer } });
    try t.click(.{ .mapping = .{ .pro800 = fw } });
    try equal(.pro800, t.ui.preferences.current.?);
    try equal(fw, t.ui.preferences.pro.fw);
}

test "PRO-800 factory widget opens once, isolates devices and recalls with all output off" {
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    const s = t.s;
    try setup(t, .factory);
    try t.gone(.{ .preferences = .{ .pro800 = .{ .read = 0 } } });
    try click(t, .track);
    const first = s.open.strip;
    const routes = s.strips.items.len;
    try equal(55, s.remote.links.items.len);
    try equal(1, Pro.existing(s, 0).?.get(7));
    try same("PRO 800", s.strip().source.device.text());
    var room: [Session.longest]u32 = undefined;
    const ids = s.devices(first, &room);
    try equal(7, ids.len);
    var seen = std.StaticBitSet(128).empty;
    for (ids) |id| {
        const c = s.patch.find(id).?.state.courier;
        try expect(!c.armed());
        for (c.config.slots) |slot| {
            if (slot.mode == .off) continue;
            try expect(!seen.isSet(slot.number));
            seen.set(slot.number);
        }
    }
    try equal(55, seen.count());
    try expect(!seen.isSet(49) and !seen.isSet(7));
    for (s.remote.links.items) |link| {
        try equal(12, link.from.input.?);
        try equal(0, link.from.channel);
        try equal(127, link.from.top);
    }
    b.m.takeover = .jump;
    const src = Pro.Ports.find(b.m).?.input;
    b.m.flip(.in, src - 1, .remote);
    const tone = s.patch.find(ids[0]).?;
    const original = tone.get(0);
    b.say(src - 1, &.{ 0xb0, 15, 51 });
    b.say(src, &.{ 0xb1, 15, 51 });
    try equal(original, tone.get(0));
    b.say(src, &.{ 0xb0, 15, 51 });
    try equal(51, tone.get(0) >> 7);
    b.say(src, &.{ 0xb0, 65, 64 });
    try expect(tone.get(7) >= 8192);
    b.say(src, &.{ 0xb0, 65, 0 });
    try equal(0, tone.get(7));
    try t.click(.{ .board = .{ .widget = .pro800 } });
    try click(t, .track);
    try equal(first, s.open.strip);
    try equal(routes, s.strips.items.len);
    try expect(b.m.lights.empty() and b.long.items.len == 0);
    t.render(5);
    try expect(s.engine.controls.empty());
    const file = try Project.write(alloc, s);
    defer alloc.free(file);
    const copy = try Project.read(alloc, 48000, file);
    defer copy.destroy();
    try equal(55, copy.remote.links.items.len);
    for (copy.devices(first, &room)) |id| try expect(!copy.patch.find(id).?.state.courier.armed());
}

test "PRO-800 refuses an ambiguous USB pair, alternate tracks use all 63 distinct NRPN assignments" {
    const b = try Bench.init(&.{ "PRO-800", "PRO-800 2" });
    defer b.deinit();
    try expect(Pro.Ports.find(b.m) == null);
    try setup(b.t, .klaine);
    try click(b.t, .{ .read = 0 });
    try click(b.t, .track);
    try expect(b.m.lights.empty());
    try expect(Pro.existing(b.t.s, 0) == null);
    b.plug(&.{ "PRO 800", "PRO 800" });
    try expect(Pro.Ports.find(b.m) == null);
    b.plug(&.{ "PRO-8000", "Pro 800 MIDI OUT", "DeepMind12" });
    try expect(Pro.Ports.find(b.m) == null);
    b.plug(&.{"Behringer PRO-800"});
    const d = try Pro.panel(alloc, b.m, 7, .klaine);
    try same("Behringer PRO-800", d.out.text());
    try equal(8, d.count);
    try equal(0, d.links());
    var set = std.StaticBitSet(512).empty;
    for (d.pages) |page| {
        try equal(7, page.config.channel);
        for (page.config.slots) |slot| {
            if (slot.mode == .off) continue;
            try equal(.nrpn, slot.mode);
            try expect(!set.isSet(slot.number));
            set.set(slot.number);
        }
    }
    try equal(63, set.count());
    for (0..36) |i| {
        const shared = switch (i) {
            8, 13, 14, 15, 21, 22, 25 => true,
            else => false,
        };
        try equal(i != 20 and !shared, set.isSet(128 + i));
        try equal(i != 20 and !shared, set.isSet(256 + i));
        try equal(shared, set.isSet(384 + i));
    }
    var bytes: [@import("midi").Phrase.most]u8 = undefined;
    try std.testing.expectEqualSlices(u8, &.{ 0xb7, 99, 2, 0xb7, 98, 24, 0xb7, 6, 96, 0xb7, 38, 57 }, try Module.Courier.encode(d.pages[3].config.slots[0], 7, 12345, &bytes));
}

test "PRO-8000 captures a simulator reply only from the expected port, then blends into disarmed local pages" {
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    const s = t.s;
    try setup(t, .klaine);
    const state = &t.ui.preferences.pro;
    state.token = 41;
    try expect(b.m.lights.empty());
    try click(t, .{ .read = 0 });
    const req = b.m.lights.pop() orelse return error.MissingQuery;
    try equal(52, req.expected);
    try equal(15, req.long);
    var message: [15]u8 = undefined;
    b.m.letters.pop(&message);
    try std.testing.expectEqualSlices(u8, &Pro.request(42), &message);
    const input = Pro.Ports.find(b.m).?.input;
    b.say(input - 1, fixture);
    try expect(state.bank[0] == null);
    var wrong = fixture[0..Pro.Snapshot.size].*;
    wrong[13] = 41;
    b.say(input, &wrong);
    try expect(state.bank[0] == null);
    b.say(input, fixture[0..87]);
    try expect(state.bank[0] == null);
    b.say(input, fixture[87..]);
    const snap = (state.bank[0] orelse return error.MissingSnapshot).klaine;
    try equal(64, snap.links);
    try equal(12345, snap.knobs[0][24]);
    try equal(12345, snap.knobs[1][24]);
    try equal(513, snap.knobs[0][3]);
    try equal(1026, snap.knobs[1][3]);
    try equal(4321, snap.knobs[1][8]);
    try click(t, .{ .read = 1 });
    b.collect();
    var answer = fixture[0..Pro.Snapshot.size].*;
    answer[13] = 43;
    answer[25] = 8;
    answer[26] = 1;
    b.say(input, &answer);
    try equal(100, state.blend);
    try click(t, .{ .mix = -5 });
    try equal(95, state.blend);
    state.bank[1].?.klaine.links = 0;
    try t.gone(.{ .preferences = .{ .pro800 = .apply } });
    state.bank[1].?.klaine.links = 64;
    try click(t, .apply);
    try equal(.controls, t.ui.view);
    const p = Pro.existing(s, 0).?;
    var room: [Session.longest]u32 = undefined;
    const ids = s.devices(s.open.strip, &room);
    try equal(8, ids.len);
    try equal(0, s.remote.links.items.len);
    const amp = s.patch.find(ids[1]).?;
    try equal(999, amp.get(4));
    try equal(12345, s.patch.find(ids[3]).?.get(0));
    try equal(4321, s.patch.find(ids[7]).?.get(0));
    const d = try Pro.panel(alloc, b.m, 0, .klaine);
    const last = s.patch.find(ids[7]).?.state.courier;
    last.route(3, 52);
    last.arm(true);
    try std.testing.expectError(error.Busy, Pro.apply(s, p, &d));
    try equal(999, amp.get(4));
    last.arm(false);
    const factory = last.config;
    var custom = factory;
    custom.slots[0].number = 100;
    try last.configure(custom);
    try std.testing.expectError(error.InvalidWidget, Pro.apply(s, p, &d));
    try equal(999, amp.get(4));
    try last.configure(factory);
    try t.click(.{ .board = .{ .widget = .pro800 } });
    try click(t, .{ .mix = -100 });
    try click(t, .apply);
    try equal(513, amp.get(4));
    try equal(1, p.get(7));
    t.render(8);
    try expect(s.engine.controls.empty());
    try equal(15, b.long.items.len);
    try expect(b.m.lights.empty());
    b.plug(&.{"SH-4d"});
    b.tick();
    try expect(state.bank[0] == null and state.bank[1] == null);
}

test "PRO-8000 invalid frame length, layout, token, data and conflicting shared knobs fail closed" {
    try expect(Pro.Snapshot.read(fixture[0..120], 42) == null);
    try expect(Pro.Snapshot.read(fixture, 43) == null);
    for ([_]usize{ 0, 4, 8, 10, 12, 13, 18, 35, 163 }) |i| {
        var bad = fixture[0..Pro.Snapshot.size].*;
        bad[i] ^= 1;
        try expect(Pro.Snapshot.read(&bad, 42) == null);
    }
    var bad = fixture[0..Pro.Snapshot.size].*;
    bad[22] = 0x80;
    try expect(Pro.Snapshot.read(&bad, 42) == null);
}

test "PRO-8000 timed out and cancelled requests ignore late replies" {
    const b = try Bench.init(ports);
    defer b.deinit();
    try setup(b.t, .klaine);
    const st = &b.t.ui.preferences.pro;
    st.token = 41;
    try click(b.t, .{ .read = 0 });
    st.waiting.?.since = 0;
    b.tick();
    try expect(st.waiting == null);
    const src = Pro.Ports.find(b.m).?.input;
    b.say(src, fixture);
    try expect(st.bank[0] == null);
    try click(b.t, .{ .read = 1 });
    try click(b.t, .{ .firmware = .factory });
    var answer = fixture[0..Pro.Snapshot.size].*;
    answer[13] = 43;
    b.say(src, &answer);
    try expect(st.waiting == null and st.bank[1] == null);
}

const Sounds = @import("../pro800_sounds.zig");

test "PRO-800 library saves local values, recalls them offline and leaves other pages at A" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const root = buf[0..try tmp.dir.realPath(std.testing.io, &buf)];
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    t.ui.presets.list.folder = root;
    const st = &t.ui.preferences.pro;
    try setup(t, .factory);
    try click(t, .track);
    var room: [Session.longest]u32 = undefined;
    const ids = t.s.devices(t.s.open.strip, &room);
    const tone = t.s.patch.find(ids[0]).?;
    const vco = t.s.patch.find(ids[1]).?;
    tone.set(0, 1000);
    tone.set(7, 0);
    vco.set(0, 2000);
    try t.click(.{ .board = .{ .widget = .pro800 } });
    try click(t, .{ .tab = .library });
    try click(t, .{ .shelf = .{ .track = 0 } });
    try click(t, .{ .shelf = .name });
    _ = t.ui.key(t.s, 'M', .{ .text = "Moon bass" });
    _ = t.ui.key(t.s, '\r', .{});
    try click(t, .{ .shelf = .{ .save = .a } });
    try equal(1, st.library.names.items.len);
    try same("Moon bass", st.library.names.items[0].text());
    tone.set(0, 11000);
    tone.set(7, 16383);
    vco.set(0, 8000);
    try click(t, .{ .shelf = .{ .track = 1 } });
    const stored = st.bank[0].?;
    try std.testing.expectError(error.InvalidName, Sounds.save(alloc, std.testing.io, root, "../Escape", stored));
    try std.testing.expectError(error.PathAlreadyExists, Sounds.save(alloc, std.testing.io, root, "Moon bass", st.bank[1].?));
    st.bank[0] = null;
    b.plug(&.{"SH-4d"});
    b.tick();
    try click(t, .{ .shelf = .{ .load = .{ .row = 0, .index = 0 } } });
    try expect(std.meta.eql(stored, st.bank[0].?));
    try click(t, .{ .tab = .morph });
    try click(t, .{ .shelf = .none });
    try click(t, .{ .shelf = .{ .factory = 0 } });
    for (0..9) |_| try click(t, .{ .mix = 5 });
    try equal(0, st.mixed().?.factory[0][7]);
    try click(t, .{ .mix = 5 });
    try equal(16383, st.mixed().?.factory[0][7]);
    try equal(11000, tone.get(0));
    try click(t, .apply);
    try equal(6000, tone.get(0));
    try equal(2000, vco.get(0));
    try expect(!tone.state.courier.armed() and b.m.lights.empty());
    t.render(4);
    try expect(t.s.engine.controls.empty());
    const tone_id = tone.id;
    try expect(try t.s.history.undo(t.s));
    try equal(11000, t.s.patch.find(tone_id).?.get(0));
    try expect(try t.s.history.redo(t.s));
    try equal(6000, t.s.patch.find(tone_id).?.get(0));
}

test "PRO-8000 library survives restart, malformed values and a wrong firmware never become a sound" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path: [std.fs.max_path_bytes]u8 = undefined;
    const io = std.testing.io;
    const root = path[0..try tmp.dir.realPath(io, &path)];
    const a = Sounds.Sound{ .klaine = Pro.Snapshot.read(fixture, 42).? };
    try Sounds.save(alloc, io, root, "Morning", a);
    var lib = Sounds.Library{};
    defer lib.names.deinit(alloc);
    try lib.refresh(alloc, io, root, .factory);
    try equal(0, lib.names.items.len);
    try lib.refresh(alloc, io, root, .klaine);
    try equal(1, lib.names.items.len);
    try expect(std.meta.eql(a, try Sounds.load(alloc, io, root, .klaine, lib.names.items[0].text())));
    var bad = a;
    bad.klaine.knobs[1][8] += 1;
    try Sounds.save(alloc, io, root, "Bad", bad);
    try std.testing.expectError(error.InvalidSound, Sounds.load(alloc, io, root, .klaine, "Bad"));
    try tmp.dir.writeFile(io, .{ .sub_path = "Behringer/PRO-8000/Broken.pro800.json", .data = "{\"symbiosis_pro800\":1}" });
    try std.testing.expectError(error.MissingField, Sounds.load(alloc, io, root, .klaine, "Broken"));
    try Sounds.save(alloc, io, root, "Stock", .{ .factory = @splat(@splat(0)) });
    try tmp.dir.rename("Behringer/PRO-800/Stock.pro800.json", tmp.dir, "Behringer/PRO-8000/Stock.pro800.json", io);
    try std.testing.expectError(error.InvalidSound, Sounds.load(alloc, io, root, .klaine, "Stock"));
}

test "PRO-8000 selective morph holds linked filter and shared knobs when only layer two moves" {
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    try setup(t, .klaine);
    const st = &t.ui.preferences.pro;
    const a = Pro.Snapshot.read(fixture, 42).?;
    var z = a;
    for (&z.knobs) |*layer| {
        layer[24] = 1;
        layer[8] = 111;
        layer[3] = 6789;
        layer[10] = 1234;
    }
    st.store(0, .{ .klaine = a }, "A");
    st.store(1, .{ .klaine = z }, "B");
    try click(t, .{ .tab = .morph });
    try click(t, .{ .shelf = .{ .layer = 0 } });
    try click(t, .{ .shelf = .shared });
    var result = st.mixed().?.klaine;
    try equal(12345, result.knobs[1][24]);
    try equal(4321, result.knobs[0][8]);
    try equal(513, result.knobs[0][3]);
    try equal(6789, result.knobs[1][3]);
    try equal(1234, result.knobs[1][10]);
    try click(t, .{ .shelf = .{ .group = .{ .layer = 0, .index = 6 } } });
    try click(t, .{ .mix = -5 });
    result = st.mixed().?.klaine;
    try equal(618, result.knobs[1][24]);
    try equal(result.knobs[0][24], result.knobs[1][24]);
    try click(t, .apply);
    const p = Pro.existing(t.s, 0).?;
    const track = try Sounds.Sound.fromTrack(t.s, p, .klaine);
    try equal(618, track.klaine.knobs[1][24]);
    try equal(4321, track.klaine.knobs[1][8]);
    try expect(std.meta.eql(track.klaine.version, [3]u8{ 0, 0, 0 }));
    try expect(b.m.lights.empty());
}

test "PRO-8000 voice preview stays silent and sends one bound NRPN pair only after a live read" {
    const b = try Bench.init(ports);
    defer b.deinit();
    const t = b.t;
    try setup(t, .klaine);
    const st = &t.ui.preferences.pro;
    try click(t, .{ .channel = true });
    st.store(0, .{ .klaine = Pro.Snapshot.read(fixture, 42).? }, "Saved");
    try click(t, .{ .tab = .voices });
    try click(t, .{ .voice = .{ .preset = 2 } });
    try t.gone(.{ .preferences = .{ .pro800 = .{ .voice = .send } } });
    try expect(b.m.lights.empty());
    try click(t, .{ .tab = .setup });
    st.token = 41;
    try click(t, .{ .read = 0 });
    b.collect();
    const input = Pro.Ports.find(b.m).?.input;
    b.say(input, fixture);
    try click(t, .{ .tab = .voices });
    try click(t, .{ .voice = .{ .preset = 0 } });
    try click(t, .{ .voice = .{ .change = .{ .index = 0, .step = 5 } } });
    try expect(b.m.lights.empty());
    try click(t, .{ .voice = .send });
    const event = b.m.lights.pop() orelse return error.ExpectedTrims;
    try equal(52, event.expected);
    try equal(24, event.long);
    var packet: [24]u8 = undefined;
    b.m.letters.pop(&packet);
    try std.testing.expectEqualSlices(u8, &.{ 0xb1, 99, 83, 0xb1, 98, 0, 0xb1, 6, 6, 0xb1, 38, 51, 0xb1, 99, 83, 0xb1, 98, 1, 0xb1, 6, 0, 0xb1, 38, 0 }, &packet);
    b.plug(&.{ "SH-4d", "PRO 800" });
    Panel.press(t.ui, t.s, .{ .voice = .send });
    try expect(b.m.lights.empty());
    b.tick();
    try expect(!st.voices.verified);
    try t.gone(.{ .preferences = .{ .pro800 = .{ .voice = .send } } });
}

test "PRO-800 factory morph follows panel modes across all 55 controls" {
    const d = try Pro.layout(alloc, 0, .factory, .from("PRO 800"));
    const bank = [2]?Sounds.Sound{
        .{ .factory = @splat(@splat(0)) }, .{ .factory = @splat(@splat(16383)) },
    };
    const midpoint = Sounds.Sound.mix(&bank, 50, .{}).?.factory;
    for (d.pages[0..d.count], 0..) |*page, i| {
        for (page.config.slots, 0..) |slot, j| {
            if (slot.mode == .off) continue;
            try equal(@as(u14, if (slot.mode == .pro800_cc) 8192 else 16383), midpoint[i][j]);
        }
    }
}

test "PRO-8000 group protection leaves every paired destination at A across all seven links" {
    const a = Pro.Snapshot{ .version = .{ 0, 10, 5 }, .links = 127, .knobs = @splat(@splat(0)) };
    var z = a;
    z.knobs = @splat(@splat(16383));
    const bank = [2]?Sounds.Sound{ .{ .klaine = a }, .{ .klaine = z } };
    const values = Sounds.Sound.mix(&bank, 100, .{ .layers = .{ 0, 511 }, .shared = false }).?.klaine.knobs;
    for (values[0], values[1], 0..) |first, second, i| {
        try equal(0, first);
        const independent = switch (i) {
            10...12, 16, 19, 23 => true,
            else => false,
        };
        try equal(@as(u14, if (independent) 16383 else 0), second);
    }
}
