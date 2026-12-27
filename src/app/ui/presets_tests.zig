//! The presets of a device in the window, with files in a folder that is only here for
//! the tests.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const fake = @import("../../rack/plugin/fake.zig");
const Test = @import("tests.zig").Test;
const Plugin = Module.Plugin;
const Press = Ui.Presets.Press;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;
const same = std.testing.expectEqualStrings;
const io = std.testing.io;

const Rig = struct {
    t: Test,
    tmp: std.testing.TmpDir,
    room: std.heap.ArenaAllocator,
    fn init(r: *Rig) !void {
        r.t = try Test.init();
        errdefer r.t.deinit();
        r.tmp = std.testing.tmpDir(.{});
        r.room = .init(std.testing.allocator);
        r.t.ui.presets.list.folder = try std.fmt.allocPrint(r.room.allocator(), ".zig-cache/tmp/{s}/own", .{r.tmp.sub_path});
        r.t.ui.presets.list.shared = .{ "", try std.fmt.allocPrint(r.room.allocator(), ".zig-cache/tmp/{s}/shared", .{r.tmp.sub_path}) };
        r.t.ui.tab = .devices;
        r.t.ui.low = true;
    }
    fn deinit(r: *Rig) void {
        r.t.deinit();
        r.room.deinit();
        r.tmp.cleanup();
    }
    fn show(r: *Rig, m: *const Module) !void {
        Ui.devices.reveal(r.t.ui, r.t.s, m.id);
        try r.click(.{ .open = m.id });
    }
    fn click(r: *Rig, what: Press) !void {
        try r.t.click(.{ .preset = what });
    }
    fn keep(r: *Rig, name: []const u8) !void {
        try r.click(.name);
        while (r.t.ui.text.len > 0) _ = r.t.ui.key(r.t.s, 0x7f, .{});
        r.t.type_(name);
        _ = r.t.ui.key(r.t.s, '\r', .{});
        try r.click(.keep);
    }
    fn at(r: *Rig, name: []const u8) !usize {
        for (r.t.ui.presets.list.all, 0..) |*p, i| if (std.mem.eql(u8, p.name, name)) return i;
        return error.NoPreset;
    }
};
fn rowOf(s: *const Session, id: u32) ?u8 {
    return for (s.places.items) |p| {
        if (p.id == id) break p.row;
    } else null;
}
fn knobOf(m: *const Module) usize {
    for (m.about.params, 0..) |*p, i| if (p.labels == null and m.moves(i)) return i;
    unreachable;
}

test "a device keeps how it is under a name, and becomes that again with its cables and its lanes" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    const s = t.s;
    const m = try s.load(0, .{ .kind = .utility }, null);
    const lead = try s.load(0, .{ .kind = .macros }, null);
    const k = knobOf(m);
    const ends = m.about.params[k];
    try s.patch.lead(.{ .from = lead.id, .macro = 2, .to = m.id, .index = @intCast(k) });
    const cables = s.patch.cables.items.len;
    try r.show(m);
    try equal(0, t.ui.presets.list.all.len);
    // Without a name it asks for one.
    try r.click(.keep);
    try expect(t.ui.typing == .preset);
    _ = t.ui.key(s, 0x1b, .{});
    m.set(k, ends.max);
    try r.keep("Up / high");
    m.set(k, ends.min);
    try r.keep("Down");
    try equal(2, t.ui.presets.list.all.len);
    // What a file cannot be called is written in another way.
    try same("Up - high", t.ui.presets.list.all[1].name);
    try equal(0, t.ui.presets.chosen.?);
    try s.history.mark(s);
    try r.click(.{ .load = 1 });
    const id = t.ui.bay.of.?;
    const now = s.patch.find(id).?;
    try expect(id != m.id or now == m);
    try equal(ends.max, now.get(k));
    try equal(cables, s.patch.cables.items.len);
    try equal(2, s.patch.leader(id, @intCast(k)).?.macro);
    t.render(2);
    // The keys go through the list, and stay at its end.
    _ = t.ui.key(s, 0xf700, .{});
    try equal(ends.min, s.patch.find(t.ui.bay.of.?).?.get(k));
    _ = t.ui.key(s, 0xf700, .{});
    try equal(0, t.ui.presets.chosen.?);
    _ = t.ui.key(s, 0xf701, .{});
    try equal(ends.max, s.patch.find(t.ui.bay.of.?).?.get(k));
    try expect(t.ui.key(s, 0x1b, .{}));
    try equal(null, t.ui.bay.of);
}
test "loading a preset can be undone" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    const s = t.s;
    const m = try s.load(0, .{ .kind = .utility }, null);
    const k = knobOf(m);
    const ends = m.about.params[k];
    m.set(k, ends.max);
    try r.show(m);
    try r.keep("One");
    m.set(k, ends.min);
    try s.history.mark(s);
    const row = rowOf(s, m.id);
    try r.click(.{ .load = 0 });
    try equal(row, rowOf(s, t.ui.bay.of.?));
    t.ui.command(s, .undo);
    t.ui.draw(s);
    const back = for (s.patch.modules.items) |x| {
        if (x.kind == .utility) break x;
    } else unreachable;
    try equal(ends.min, back.get(k));
}
test "a second KEEP replaces a preset, a first one only asks" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    const m = try t.s.load(0, .{ .kind = .utility }, null);
    const k = knobOf(m);
    const ends = m.about.params[k];
    m.set(k, ends.max);
    try r.show(m);
    try r.keep("One");
    m.set(k, ends.min);
    try r.click(.keep);
    try expect(t.ui.presets.sure);
    try r.click(.{ .load = 0 });
    const now = t.s.patch.find(t.ui.bay.of.?).?;
    try equal(ends.max, now.get(k));
    now.set(k, ends.min);
    try r.click(.keep);
    try r.click(.keep);
    try equal(1, t.ui.presets.list.all.len);
    now.set(k, ends.max);
    try r.click(.{ .load = 0 });
    try equal(ends.min, t.s.patch.find(t.ui.bay.of.?).?.get(k));
}
test "a drum rack keeps what is on its pads, and what moves those goes on" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    const s = t.s;
    const m = try s.putKit(0, 0);
    try s.engine.publish(&s.patch);
    const voice = s.patch.onPad(m.id, 0).?;
    const k = knobOf(voice);
    const ends = voice.about.params[k];
    const lead = try s.addModule(.macros, 1);
    try s.patch.lead(.{ .from = lead.id, .macro = 0, .to = voice.id, .index = @intCast(k) });
    voice.set(k, ends.max);
    t.ui.view = .rack;
    t.ui.low = false;
    Ui.rack.reveal(t.ui, s, m.id);
    try r.click(.{ .open = m.id });
    try r.keep("Kit");
    voice.set(k, ends.min);
    const kinds = s.patch.modules.items.len;
    try r.click(.{ .load = 0 });
    try equal(kinds, s.patch.modules.items.len);
    const again = s.patch.onPad(t.ui.bay.of.?, 0).?;
    try equal(ends.max, again.get(k));
    try expect(s.patch.leader(again.id, @intCast(k)) != null);
    t.render(2);
}
test "a plug-in in every format has the presets of its maker and those that somebody keeps" {
    for (std.enums.values(Plugin.Format)) |f| {
        try fake.reset();
        var r: Rig = undefined;
        try r.init();
        defer r.deinit();
        const t = r.t;
        const s = t.s;
        const m = try s.addPlugin(&fake.entry(f, .wide), 2);
        const p = m.state.plugin;
        try s.connect(.{ .from = m.id, .output = 0, .to = s.out.id, .input = 0 });
        t.ui.view = .rack;
        t.ui.low = false;
        Ui.rack.reveal(t.ui, s, m.id);
        try r.click(.{ .open = m.id });
        t.render(2);
        const names: []const []const u8 = switch (f) {
            .unit => &.{ "Soft", "Loud" },
            .vst3 => &fake.words,
            .clap => &.{},
        };
        try equal(names.len, t.ui.presets.list.all.len);
        for (names, t.ui.presets.list.all) |n, *x| try expect(x.sort == .brought and std.mem.eql(u8, n, x.name));
        if (names.len > 0) {
            try r.click(.{ .load = 1 });
            t.render(2);
            _ = p.watch(m);
            if (f == .unit) try equal(@as(f32, 2), fake.body(0).gain) else try equal(@as(f32, 1), fake.body(0).mode);
        }
        // A unit from here has no state, so that there is nothing to keep but the panel.
        if (f == .unit) continue;
        const gain = for (p.parameters, 0..) |*x, i| {
            if (std.mem.eql(u8, x.name.text(), "Gain")) break i;
        } else unreachable;
        p.ask(gain, 0.75);
        t.render(2);
        _ = p.watch(m);
        p.shown_jacks.in.set(Plugin.first_more);
        try r.keep("Mine");
        p.ask(gain, 0.1);
        t.render(2);
        _ = p.watch(m);
        p.shown_jacks.in.unset(Plugin.first_more);
        p.shown_jacks.in.set(Plugin.first_more + 1);
        try r.click(.{ .load = 0 });
        t.render(2);
        _ = p.watch(m);
        try equal(m.id, t.ui.bay.of.?);
        try near(@as(f32, 1.5), fake.body(0).gain, 0.0001);
        try expect(p.shown_jacks.in.isSet(Plugin.first_more) and p.shown_jacks.in.isSet(Plugin.first_more + 1));
        for (fake.all()) |*b| try equal(null, b.fault);
    }
}
test "files of other programs are found under their maker, and those that are broken change nothing" {
    try fake.reset();
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    const s = t.s;
    const e = fake.entry(.vst3, .wide);
    const m = try s.addPlugin(&e, 2);
    const p = m.state.plugin;
    try s.connect(.{ .from = m.id, .output = 0, .to = s.out.id, .input = 0 });
    t.render(2);
    const gain = for (p.parameters, 0..) |*x, i| {
        if (std.mem.eql(u8, x.name.text(), "Gain")) break i;
    } else unreachable;
    p.ask(gain, 1);
    t.render(2);
    // What it saves, in the shape of such a file.
    const a = r.room.allocator();
    const state = try p.core.?.vst3.save(a);
    const long = std.mem.readInt(u32, state[0..4], .little);
    var file: std.ArrayList(u8) = .empty;
    try file.appendSlice(a, "VST3\x01\x00\x00\x00");
    try file.appendSlice(a, &std.fmt.bytesToHex(e.id.vst3, .upper));
    try file.appendSlice(a, &std.mem.toBytes(@as(i64, @intCast(48 + state.len - 4))));
    try file.appendSlice(a, state[4..]);
    try file.appendSlice(a, "List\x02\x00\x00\x00Comp");
    try file.appendSlice(a, &std.mem.toBytes([2]i64{ 48, long }));
    try file.appendSlice(a, "Cont");
    try file.appendSlice(a, &std.mem.toBytes([2]i64{ 48 + long, @intCast(state.len - 4 - long) }));
    const strange = try a.dupe(u8, file.items);
    strange[8] = if (strange[8] == '0') '1' else '0';
    const folder = try std.fmt.allocPrint(a, "shared/Some one/{s}/Bass", .{e.name.text()});
    try r.tmp.dir.createDirPath(io, folder);
    const write = struct {
        fn f(d: std.Io.Dir, room: std.mem.Allocator, in: []const u8, name: []const u8, data: []const u8) !void {
            try d.writeFile(io, .{ .sub_path = try std.fs.path.join(room, &.{ in, name }), .data = data });
        }
    }.f;
    try write(r.tmp.dir, a, folder, "Deep.vstpreset", file.items);
    try write(r.tmp.dir, a, folder, "Other.vstpreset", strange);
    try write(r.tmp.dir, a, folder, "Short.vstpreset", file.items[0..30]);
    try write(r.tmp.dir, a, folder, "Notes.txt", "no");
    t.ui.view = .rack;
    t.ui.low = false;
    Ui.rack.reveal(t.ui, s, m.id);
    try r.click(.{ .open = m.id });
    try equal(fake.words.len + 3, t.ui.presets.list.all.len);
    p.ask(gain, 0.25);
    t.render(2);
    for ([_][]const u8{ "Bass / Other", "Bass / Short" }) |name| {
        t.ui.status = "";
        try r.click(.{ .load = try r.at(name) });
        t.render(2);
        try expect(t.ui.status.len > 0 and fake.body(0).gain == 0.5 and t.ui.presets.chosen == null);
    }
    try r.click(.{ .load = try r.at("Bass / Deep") });
    t.render(2);
    try equal(@as(f32, 2), fake.body(0).gain);
    // No part of a file may lead outside of it.
    for (0..file.items.len) |i| {
        const bad = try a.dupe(u8, file.items);
        bad[i] ^= 0xff;
        if (Plugin.Vst3.unpack(std.testing.allocator, &e.id.vst3, bad)) |x| std.testing.allocator.free(x) else |_| {}
        if (Plugin.Vst3.unpack(std.testing.allocator, &e.id.vst3, file.items[0..i])) |x| std.testing.allocator.free(x) else |_| {}
    }
    for (fake.all()) |*b| try equal(null, b.fault);
}
test "a preset is only for the device that it was made with" {
    const Project = @import("../project.zig");
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const s = r.t.s;
    const m = try s.load(0, .{ .kind = .utility }, null);
    const o = try s.load(0, .{ .kind = .eq3 }, null);
    const a = r.room.allocator();
    const text = try Project.writePreset(a, s, m.id);
    const count = s.patch.modules.items.len;
    const gpa = std.testing.allocator;
    try std.testing.expectError(error.OtherDevice, Project.takePreset(gpa, s, o.id, text));
    try std.testing.expectError(error.NoPreset, Project.takePreset(gpa, s, m.id, "{}"));
    try std.testing.expectError(error.NoPreset, Project.takePreset(gpa, s, m.id, text[0 .. text.len / 2]));
    try std.testing.expectError(error.Gone, Project.takePreset(gpa, s, s.out.id, text));
    const newer = try std.mem.replaceOwned(u8, a, text, "\"symbiosis_preset\":1", "\"symbiosis_preset\":99");
    try std.testing.expectError(error.NewerVersion, Project.takePreset(gpa, s, m.id, newer));
    try equal(count, s.patch.modules.items.len);
}
