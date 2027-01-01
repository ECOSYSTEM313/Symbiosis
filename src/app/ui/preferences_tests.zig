//! In-memory ports and a temporary directory. No user settings or devices.
const std = @import("std");
const Ui = @import("../ui.zig");
const Interface = @import("../interface.zig");
const Audio = @import("../audio.zig");
const Midi = @import("../midi.zig");
const Project = @import("../project.zig");
const Test = @import("tests.zig").Test;
const Desk = @import("map_tests.zig").Desk;
const a = std.testing.allocator;
const io = std.testing.io;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;

fn prefs(t: Test, what: Ui.Preferences.Press) !void {
    try t.click(.{ .preferences = what });
}

test "preferences preserve the workspace, respect the performance lock and keep edits out of the song" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    ui.screen.resize(1000, 640);
    ui.command(t.s, .session_view);
    const before = try Project.write(a, t.s);
    defer a.free(before);
    const previous = .{ ui.view, ui.tab, ui.low, ui.side, ui.workspace.mode };
    try prefs(t, .open);
    try equal(Ui.Preferences.Page.audio, ui.preferences.current.?);
    // A second event may arrive before the next window refresh.
    try expect(ui.count > 0);
    try equal(Ui.Preferences.Press.close, ui.over(940, 24).?.action.preferences);
    try t.gone(.record);
    ui.command(t.s, .delete);
    ui.visit(t.s, .timeline);
    Ui.Workspace.open(ui, t.s, .dj);
    try equal(previous, .{ ui.view, ui.tab, ui.low, ui.side, ui.workspace.mode });
    for (std.enums.values(Ui.Preferences.Page)) |page| {
        try prefs(t, .{ .page = page });
        try equal(page, ui.preferences.current.?);
        if (page.kind()) |k| {
            try prefs(t, .add);
            try equal(k, ui.wants.?.folders.add);
            ui.wants = null;
        }
    }
    _ = ui.key(t.s, 27, .{});
    try expect(ui.preferences.current == null);
    try equal(previous, .{ ui.view, ui.tab, ui.low, ui.side, ui.workspace.mode });
    const after = try Project.write(a, t.s);
    defer a.free(after);
    try same(before, after);
    ui.command(t.s, .preferences);
    try equal(Ui.Preferences.Page.look, ui.preferences.current.?);
    try prefs(t, .close);
    ui.command(t.s, .view_lock);
    ui.command(t.s, .preferences);
    try expect(ui.preferences.current == null and ui.view_locked);
    try prefs(t, .open);
    try expect(ui.preferences.current == null and ui.view_locked);
}

test "preferences select audio input and output by device, share routing and keep recording safe" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/audio.json", .{tmp.sub_path});
    defer a.free(file);
    Interface.Fake.reset();
    const t = try Test.init();
    defer t.deinit();
    const audio = try Audio.create(a, 48000);
    defer audio.destroy(a);
    audio.feed(&t.s.engine, null);
    var x = Interface{ .audio = audio, .system = Interface.Fake.system };
    defer x.close();
    x.remember(io, a, file);
    _ = x.look();
    t.ui.interface = &x;
    defer t.ui.interface = null;
    t.ui.screen.resize(1000, 640);
    t.ui.command(t.s, .preferences);
    try prefs(t, .{ .device = .{ .side = .out, .id = 3 } });
    try equal(3, x.now.?.id);
    try prefs(t, .{ .device = .{ .side = .in, .id = 3 } });
    try equal(3, x.listener().?.id);
    try t.click(.{ .wire = .{ .frames = 1 } });
    try t.click(.{ .wire = .{ .main = 1 } });
    try t.click(.{ .wire = .{ .cue = 1 } });
    try equal(32, x.wish.frames);
    try equal(1, x.wish.main);
    try equal(0, x.wish.cue);
    t.s.capture = true;
    try prefs(t, .{ .device = .{ .side = .out, .id = 1 } });
    try equal(3, x.now.?.id);
    t.s.capture = false;
    var recalled = Interface{ .audio = audio, .system = Interface.Fake.system };
    recalled.remember(io, a, file);
    try expect(recalled.wish.uid[1].is(&x.wish.uid[1]) and recalled.wish.uid[0].is(&x.wish.uid[0]));
    try equal(x.wish.frames, recalled.wish.frames);
    try equal(x.wish.main, recalled.wish.main);
    try equal(x.wish.cue, recalled.wish.cue);
    try prefs(t, .{ .device = .{ .side = .in, .id = 0 } });
    try equal(0, x.wish.uid[0].len);
    try equal(2, x.listener().?.id);
    try prefs(t, .close);
    try t.click(.{ .tab = .audio });
    try t.click(.{ .wire = .{ .main = -1 } });
    try equal(0, x.wish.main);
}

test "preferences edit MIDI ports, offsets and pickup on the same remembered devices" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/midi.json", .{tmp.sub_path});
    defer a.free(file);
    const t = try Test.init();
    defer t.deinit();
    const desk = try Desk.init(t);
    defer desk.deinit();
    const m = desk.m;
    m.remember(io, a, file);
    const port = Ui.Ports.Port{ .side = .in, .index = Desk.keys };
    const slot = &m.slots.getPtr(.in).items[Desk.keys];
    const sync = slot.use.sync;
    t.ui.command(t.s, .preferences);
    try prefs(t, .{ .page = .midi });
    try t.click(.{ .use = .{ .port = port, .what = .sync } });
    try expect(slot.use.sync != sync);
    const at = try t.spot(.{ .offset = port });
    t.drag(at, .{ at[0], at[1] - 15 });
    try equal(15, slot.offset);
    try t.click(.{ .takeover = .pickup });
    const next = try a.create(Midi);
    defer a.destroy(next);
    next.init(&t.s.engine);
    next.remember(io, a, file);
    next.settle(.in, &.{.{ .name = slot.name, .unique = slot.unique, .endpoint = 42 }});
    const saved = for (next.slots.getPtr(.in).slice()) |device| {
        if (device.endpoint == 42) break device;
    } else return error.NotSaved;
    try same(slot.name.text(), saved.name.text());
    try equal(slot.use.sync, saved.use.sync);
    try equal(15, saved.offset);
    try equal(.pickup, next.takeover);
    try prefs(t, .rescan);
    try expect(m.stale.load(.acquire));
    m.stale.store(false, .release);
    try prefs(t, .close);
}

fn finishChecks(t: Test) !void {
    const checks = &t.ui.preferences.checks;
    for (0..5000) |_| {
        if (t.ui.tick(t.s)) t.ui.draw(t.s);
        if (checks.pending == null and checks.jobs[0] == null and checks.jobs[1] == null) return;
        try io.sleep(.fromMilliseconds(1), .awake);
    }
    return error.CheckTimedOut;
}

test "preferences accept multiple Finder folders, paginate, refresh unavailable media and persist removal" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    const alloc = arena.allocator();
    const root = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    const file = try std.fs.path.join(alloc, &.{ root, "folders.json" });
    var folders: [11][]const u8 = undefined;
    for (&folders, 0..) |*path, n| {
        const name = try std.fmt.allocPrint(alloc, "Drums {d}", .{n});
        try tmp.dir.createDir(io, name, .default_dir);
        path.* = try std.fs.path.join(alloc, &.{ root, name });
    }
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    ui.screen.resize(1000, 640);
    Ui.Preferences.setup(ui, t.s, file);
    try prefs(t, .open);
    try prefs(t, .{ .page = .drums });
    ui.drop(t.s, 50, 100, &folders);
    try equal(11, ui.preferences.paths(.drums).len);
    try equal(11, ui.browser.samples.places.items.len);
    try equal(.checking, ui.preferences.checks.rows[0]);
    try t.gone(.{ .preferences = .{ .reveal = 0 } });
    Ui.Preferences.press(ui, t.s, .{ .reveal = 0 }, false);
    try expect(ui.wants == null);
    try finishChecks(t);
    for (ui.preferences.checks.rows[0..11]) |state| try equal(.connected, state);
    try prefs(t, .previous);
    ui.wheel(t.s, 240, 210, 0, 24);
    try equal(0, ui.preferences.top);
    ui.wheel(t.s, 240, 210, 0, 26);
    try equal(1, ui.preferences.top);
    ui.wheel(t.s, 240, 210, 0, -50);
    try prefs(t, .{ .reveal = 0 });
    try equal(0, ui.wants.?.folders.reveal.index);
    try tmp.dir.deleteDir(io, "Drums 0");
    try prefs(t, .rescan);
    try expect(ui.wants == null);
    try equal(.checking, ui.preferences.checks.rows[0]);
    try finishChecks(t);
    try equal(.unavailable, ui.preferences.checks.rows[0]);
    try t.gone(.{ .preferences = .{ .reveal = 0 } });
    try prefs(t, .{ .remove = 0 });
    try equal(.checking, ui.preferences.checks.rows[0]);
    try finishChecks(t);
    try equal(.connected, ui.preferences.checks.rows[0]);
    try prefs(t, .next);
    try prefs(t, .{ .remove = 9 });
    try equal(9, ui.preferences.paths(.drums).len);
    const second = try Test.init();
    defer second.deinit();
    Ui.Preferences.setup(second.ui, second.s, file);
    try equal(9, second.ui.browser.samples.places.items.len);
    try same(folders[1], second.ui.preferences.paths(.drums)[0]);
    try expect(@import("../locations.zig").available(io, folders[10]));
}

test "preferences share custom plug-in folders with the browser and project loader only while approved" {
    const common = @import("../../rack/plugin/common.zig");
    defer common.approveFolders(&.{}) catch unreachable;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    const alloc = arena.allocator();
    try tmp.dir.createDirPath(io, "Local effects/SymbiosisTestFixture.vst3");
    const root = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    const dir = try tmp.dir.realPathFileAlloc(io, "Local effects", alloc);
    const path = try tmp.dir.realPathFileAlloc(io, "Local effects/SymbiosisTestFixture.vst3", alloc);
    const file = try std.fs.path.join(alloc, &.{ root, "folders.json" });
    var buf: [1024]u8 = undefined;
    {
        const t = try Test.init();
        defer t.deinit();
        const ui = t.ui;
        Ui.Preferences.setup(ui, t.s, file);
        ui.command(t.s, .preferences);
        try prefs(t, .{ .page = .plugins });
        ui.drop(t.s, 90, 240, &.{path});
        try equal(0, ui.preferences.paths(.plugins).len);
        try expect(common.installed(path, &buf) == null);
        ui.drop(t.s, 90, 240, &.{dir});
        try same(dir, ui.browser.plugins.custom[0]);
        try same(path, common.installed(path, &buf).?);
    }
    try common.approveFolders(&.{});
    const next = try Test.init();
    defer next.deinit();
    Ui.Preferences.setup(next.ui, next.s, file);
    try same(dir, next.ui.browser.plugins.custom[0]);
    try same(path, common.installed(path, &buf).?);
    next.ui.command(next.s, .preferences);
    try prefs(next, .{ .page = .plugins });
    try prefs(next, .{ .remove = 0 });
    try equal(0, next.ui.browser.plugins.custom.len);
    try expect(common.installed(path, &buf) == null);
    try expect(@import("../locations.zig").available(io, path));
}

test "preferences discard old folder results on tab change, removal, close and project reset" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDir(io, "Removable", .default_dir);
    const root = try tmp.dir.realPathFileAlloc(io, ".", a);
    defer a.free(root);
    const gone = try tmp.dir.realPathFileAlloc(io, "Removable", a);
    defer a.free(gone);
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const p = &ui.preferences;
    try p.add(io, a, .dj, &.{gone});
    try p.add(io, a, .plugins, &.{root});
    try p.add(io, a, .drums, &.{ root, gone });
    try tmp.dir.deleteDir(io, "Removable");

    // Dispatch, then change page before the first result can be consumed.
    Ui.Preferences.show(ui, t.s, .dj);
    try expect(!Ui.Preferences.tick(ui));
    try expect(p.checks.jobs[0] != null);
    try prefs(t, .{ .page = .plugins });
    try equal(.checking, p.checks.rows[0]);
    try expect(!Ui.Preferences.tick(ui));
    try equal(.checking, p.checks.rows[0]);
    try finishChecks(t);
    try equal(.connected, p.checks.rows[0]);
    try prefs(t, .{ .reveal = 0 });
    try equal(.plugins, ui.wants.?.folders.reveal.kind);
    try prefs(t, .{ .page = .drums });
    try expect(ui.wants == null);
    try expect(!Ui.Preferences.tick(ui));
    try prefs(t, .{ .remove = 0 });
    try equal(.checking, p.checks.rows[0]);
    try expect(!Ui.Preferences.tick(ui));
    try equal(.checking, p.checks.rows[0]);
    try finishChecks(t);
    try equal(.unavailable, p.checks.rows[0]);
    try t.gone(.{ .preferences = .{ .reveal = 0 } });

    try prefs(t, .{ .page = .plugins });
    _ = Ui.Preferences.tick(ui);
    try prefs(t, .close);
    try finishChecks(t);
    try equal(.unknown, p.checks.rows[0]);
    try prefs(t, .open);
    _ = Ui.Preferences.tick(ui);
    ui.reset(t.s);
    try finishChecks(t);
    try expect(p.current == null);
    try equal(.unknown, p.checks.rows[0]);
}

test "PDC preferences change the budget and return to Studio" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.screen.resize(1000, 640);
    try prefs(t, .open);
    try prefs(t, .latency);
    if (@import("builtin").os.tag == .macos) {
        try expect(!t.s.engine.parallel_bounce);
        try prefs(t, .parallel_bounce);
        try expect(t.s.engine.parallel_bounce);
    }
    const feed = t.s.strips.items[0].channel.id;
    try prefs(t, .{ .direct = feed });
    try equal(feed, t.s.engine.policy.direct);
    try prefs(t, .{ .budget = 20 });
    try prefs(t, .{ .mode = true });
    try expect(t.s.engine.policy.live);
    try equal(20, t.s.engine.policy.budget_ms);
    try prefs(t, .{ .mode = false });
    try expect(!t.s.engine.policy.live);
    try prefs(t, .latency);
    try expect(!t.ui.preferences.latency);
}
