//! Tests of the finder, with the mouse and the keys.
const std = @import("std");
const Ui = @import("../ui.zig");
const Menus = @import("../menus.zig");
const Session = @import("../session.zig");
const Test = @import("tests.zig").Test;
const Browser = Ui.Browser;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;

const up = 0xf700;
const down = 0xf701;
fn write(t: Test, words: []const u8) void {
    var letters = std.unicode.Utf8View.initUnchecked(words).iterator();
    while (letters.nextCodepointSlice()) |c| _ = t.ui.key(t.s, @intCast(std.unicode.utf8Decode(c) catch unreachable), .{ .text = c });
}
/// Opens it and types.
fn look(t: Test, words: []const u8) void {
    t.ui.finder.on = false;
    t.ui.command(t.s, .finder);
    write(t, words);
}
fn enter(t: Test) void {
    _ = t.ui.key(t.s, '\r', .{});
}
fn first(t: Test) Ui.Finder.What {
    return t.ui.finder.found[0].what;
}

test "quick reference cards are reachable by controller name and by a direct button" {
    const t = try Test.init();
    defer t.deinit();
    for (Menus.cards, [_][]const u8{ "lcxl", "sh4d", "push1", "apc64" }) |entry, query| {
        const card = entry.card.?;
        look(t, query);
        try expect(t.ui.finder.count > 0);
        try equal(card, first(t).menu.card.?);
        enter(t);
        try equal(card, t.ui.wants.?.menu.card.?);
        t.ui.wants = null;
        t.ui.count = 0;
        t.ui.hit(10, 10, 70, 20, .{ .help_card = card });
        t.ui.down(t.s, 20, 20, 1);
        try equal(card, t.ui.wants.?.menu.card.?);
        t.ui.wants = null;
    }
}

test "the finder knows commands by their names and by what others call them" {
    const t = try Test.init();
    defer t.deinit();
    for ([_][2][]const u8{
        .{ "metronome", "Metronome" },
        .{ "METRO", "Metronome" },
        .{ "bounce", "Export Audio…" },
        .{ "history undo", "Undo Steps" },
        .{ "undo", "Undo" },
        .{ "midi tr", "MIDI Track" },
        .{ "stems vocals", "Take Apart into Voice, Drums, Bass and Rest" },
        .{ "recovery", "Open without Plug-ins…" },
        .{ "save", "Save" },
    }) |x| {
        look(t, x[0]);
        try expect(t.ui.finder.count > 0);
        try same(x[1], first(t).menu.title.?);
    }
    look(t, "");
    try same("New", first(t).menu.title.?);
    look(t, "qqzz");
    try equal(0, t.ui.finder.count);
    t.ui.draw(t.s);
    enter(t);
    try expect(t.ui.finder.on);
    // A letter that was wrong goes away.
    for (0..4) |_| _ = t.ui.key(t.s, 0x7f, .{});
    try expect(t.ui.finder.count > 80);
    _ = t.ui.key(t.s, 0x1b, .{});
    try expect(!t.ui.finder.on);
}
test "what the finder has found is carried out, and the last ones come first" {
    const t = try Test.init();
    defer t.deinit();
    const n = t.s.strips.items.len;
    look(t, "audio track");
    enter(t);
    try expect(!t.ui.finder.on);
    try equal(n + 1, t.s.strips.items.len);
    // What belongs to the system goes to the window.
    look(t, "save as");
    enter(t);
    try same("saveProjectAs:", t.ui.wants.?.menu.action.?);
    t.ui.wants = null;
    look(t, "mixer window");
    enter(t);
    try equal(Menus.Window.mixer, t.ui.wants.?.menu.window.?);
    look(t, "");
    try same("Mixer Window", first(t).menu.title.?);
    try same("Audio Track", t.ui.finder.found[2].what.menu.title.?);
    // Each of them is there once.
    const count = t.ui.finder.count;
    _ = t.ui.key(t.s, down, .{});
    _ = t.ui.key(t.s, down, .{});
    enter(t);
    try equal(n + 2, t.s.strips.items.len);
    look(t, "");
    try same("Audio Track", first(t).menu.title.?);
    try equal(count, t.ui.finder.count);
}
test "the finder goes to tracks, devices, clips and marks, and adds devices" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    _ = try s.addTrack(.audio);
    s.strips.items[s.strips.items.len - 1].name = .from("Zebra");
    t.ui.select(s, 0);
    look(t, "zebra");
    enter(t);
    try equal(s.strips.items.len - 1, s.open.strip);
    t.ui.select(s, 0);
    look(t, "great basin");
    try expect(first(t) == .add);
    enter(t);
    var room: [Session.longest]u32 = undefined;
    const last = blk: {
        const all = s.chain(0, &room);
        for (all) |id| if (s.patch.find(id).?.kind == .great_basin) break :blk id;
        return error.NotThere;
    };
    t.ui.focus = .clip;
    t.ui.select(s, s.strips.items.len - 1);
    // The one in the song comes before a new one.
    look(t, "great basin");
    try equal(last, first(t).device);
    enter(t);
    try equal(last, t.ui.focus.device);
    try equal(0, s.open.strip);
    const spot = Session.Spot{ .strip = 0, .scene = 0 };
    s.show(spot);
    s.at(spot).?.name = .from("Quagga");
    s.show(.{ .strip = 0, .scene = 5 });
    t.ui.visit(s, .rack);
    look(t, "quagga");
    enter(t);
    try equal(spot, s.open);
    try equal(.grid, t.ui.view);
    try s.time.marks.append(s.engine.alloc, .{ .at = 4 * 3840, .name = .from("Yonder") });
    look(t, "yonder");
    enter(t);
    try equal(.timeline, t.ui.view);
    try equal(4 * 3840, s.time.start);
    // A song that plays is not torn out of its place.
    s.time.marks.items[0].at = 8 * 3840;
    s.engine.playing.store(true, .release);
    look(t, "yonder");
    enter(t);
    try equal(4 * 3840, s.time.start);
    s.engine.playing.store(false, .release);
}
test "nothing behind the finder answers while it is open" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const play = try t.spot(.play);
    _ = try s.addTrack(.audio);
    try s.history.mark(s);
    const n = s.strips.items.len;
    look(t, "track");
    t.ui.command(s, .undo);
    t.ui.command(s, .delete);
    try equal(n, s.strips.items.len);
    try expect(t.ui.finder.on);
    // Space is a letter here, and a click beside it only closes it.
    _ = t.ui.key(s, ' ', .{ .text = " " });
    try expect(!s.engine.playing.load(.acquire));
    t.ui.draw(s);
    t.ui.down(s, play[0], play[1], 1);
    t.ui.up(s, play[0], play[1]);
    try expect(!t.ui.finder.on and !s.engine.playing.load(.acquire));
    // Any other shortcut is one.
    look(t, "x");
    t.ui.command(s, .versions);
    try expect(!t.ui.finder.on and t.ui.tab == .versions);
    // A click takes what is under it.
    look(t, "metronome");
    const was = s.engine.click.on.load(.monotonic);
    try t.click(.{ .finder = .{ .row = 0 } });
    try expect(was != s.engine.click.on.load(.monotonic));
    // The list goes on below, and the chosen one stays in sight.
    look(t, "");
    for (0..40) |_| _ = t.ui.key(s, down, .{});
    t.ui.draw(s);
    _ = try t.spot(.{ .finder = .{ .row = 40 } });
    t.ui.wheel(s, 300, 200, 0, -4000);
    t.ui.draw(s);
    _ = try t.spot(.{ .finder = .{ .row = 0 } });
    _ = try t.spot(.{ .finder = .{ .row = t.ui.finder.at } });
    for (0..3) |_| _ = t.ui.key(s, up, .{});
    t.ui.wheel(s, 300, 200, 0, 40000);
    t.ui.draw(s);
    _ = try t.spot(.{ .finder = .{ .row = t.ui.finder.count - 1 } });
    // Another song closes it.
    t.ui.reset(s);
    try expect(!t.ui.finder.on);
}
test "a locked view stays as it is when the finder is used" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.command(t.s, .view_lock);
    try expect(t.ui.view_locked);
    const view = t.ui.view;
    const tab = t.ui.tab;
    for ([_][]const u8{ "rack", "versions", "audio settings", "dj view", "analog", "track" }) |x| {
        look(t, x);
        try expect(t.ui.finder.on and t.ui.finder.count > 0);
        enter(t);
        try expect(!t.ui.finder.on);
        try expect(t.ui.view == view and t.ui.tab == tab and t.ui.preferences.current == null);
    }
}
test "every command and every built-in device can be reached through the finder" {
    var n: usize = 0;
    for (&Menus.all) |*m| for (m.items) |*i| if (i.what != null and i.what != .finder and i.what != .network) {
        const t = try Test.init();
        defer t.deinit();
        look(t, i.title.?);
        try same(i.title.?, first(t).menu.title.?);
        enter(t);
        t.ui.draw(t.s);
        n += 1;
    };
    try expect(n > 60);
    const t = try Test.init();
    defer t.deinit();
    for (std.enums.values(@import("../../rack/module.zig").Kind)) |k| if (Browser.shelfOf(k) != null) {
        look(t, @import("../../rack/module.zig").describe(k).name);
        for (t.ui.finder.found[0..t.ui.finder.count]) |f| {
            if (f.what == .add and f.what.add == .item and f.what.add.item == .kind and f.what.add.item.kind == k) break;
        } else return error.NotFound;
    };
}
