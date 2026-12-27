//! Tracks and devices go from song to song: with Copy and Paste, out of an earlier
//! version, and out of the songs in the browser.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Module = @import("../../rack/module.zig");
const Test = @import("tests.zig").Test;
const alloc = std.testing.allocator;
const io = std.testing.io;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;

const Rig = struct {
    t: Test,
    tmp: std.testing.TmpDir,
    folder: []u8,
    file: []u8,
    /// Where BITS stands on that effect.
    const set = 40;
    /// A song with a track that is called Kit, and an effect on it, in a file.
    fn init() !Rig {
        const t = try Test.init();
        errdefer t.deinit();
        const s = t.s;
        const i = try s.addTrack(.midi);
        _ = try s.load(i, .{ .kind = .ton618 }, null);
        (try s.load(i, .{ .kind = .crusher }, null)).set(1, set);
        try s.blankClip(.{ .strip = i, .scene = 1 });
        s.strips.items[i].name = .from("Kit");
        try s.history.mark(s);
        var tmp = std.testing.tmpDir(.{});
        errdefer tmp.cleanup();
        var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const folder = try alloc.dupe(u8, buf[0..try tmp.dir.realPath(io, &buf)]);
        errdefer alloc.free(folder);
        const file = try std.fmt.allocPrint(alloc, "{s}/Night.symbiosis", .{folder});
        const text = try Project.write(alloc, s);
        defer alloc.free(text);
        try Project.save(io, alloc, file, text);
        return .{ .t = t, .tmp = tmp, .folder = folder, .file = file };
    }
    fn deinit(r: *Rig) void {
        r.t.deinit();
        alloc.free(r.folder);
        alloc.free(r.file);
        r.tmp.cleanup();
    }
    /// Another song is opened, as the window does it.
    fn other(r: *Rig) !void {
        const s = r.t.s;
        try s.become(try Session.create(alloc, 48000));
        r.t.ui.reset(s);
        try s.history.mark(s);
    }
    fn says(r: *const Rig, text: []const u8) !void {
        if (std.mem.find(u8, r.t.ui.status, text) != null) return;
        std.debug.print("says: {s}\n", .{r.t.ui.status});
        return error.TestUnexpectedResult;
    }
    fn arrived(r: *const Rig) !void {
        const s = r.t.s;
        const x = s.strip();
        try same("Kit", x.name.text());
        try expect(x.clips[1] != null);
        var room: [Session.longest]u32 = undefined;
        const all = s.chain(s.open.strip, &room);
        try equal(1, all.len);
        const m = s.patch.find(all[0]).?;
        try expect(m.kind == .crusher and m.get(1) == set);
        try equal(.ton618, s.patch.find(s.instrument(s.open.strip, &room)[0]).?.kind);
    }
};

test "what was copied can be pasted into another song, tracks as well as devices" {
    var r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const s = t.s;
    const i = s.strips.items.len - 1;
    t.ui.select(s, i);
    t.ui.focus = .track;
    t.ui.command(s, .copy);
    try r.says("Kit is copied");
    // Here it is one more, and there it is new.
    t.ui.command(s, .paste);
    try equal(i + 1, s.open.strip);
    try r.arrived();
    try r.says("Kit is here, with its devices and clips.");
    try r.other();
    const many = s.strips.items.len;
    t.ui.command(s, .paste);
    try equal(many + 1, s.strips.items.len);
    try r.arrived();
    t.ui.command(s, .undo);
    try equal(many, s.strips.items.len);
    t.ui.command(s, .paste);
    // Its effect goes to the first track, and is gone here.
    var room: [Session.longest]u32 = undefined;
    const id = s.chain(s.open.strip, &room)[0];
    t.ui.focus = .{ .device = id };
    t.ui.command(s, .cut);
    try equal(0, s.chain(s.open.strip, &room).len);
    try r.other();
    t.ui.select(s, 0);
    const before = s.chain(0, &room).len;
    for (1..3) |n| {
        t.ui.command(s, .paste);
        const all = s.chain(0, &room);
        try equal(before + n, all.len);
        const m = s.patch.find(all[all.len - 1]).?;
        try expect(m.kind == .crusher and m.get(1) == Rig.set);
        try equal(Ui.Focus{ .device = m.id }, t.ui.focus);
    }
    // Two tracks at once, and with Cut they go.
    _ = try s.addTrack(.midi);
    _ = try s.addTrack(.midi);
    const n = s.strips.items.len;
    t.ui.select(s, n - 1);
    t.ui.reach = .{ .from = s.strip().module.id, .to = s.strips.items[n - 2].module.id };
    t.ui.focus = .track;
    t.ui.command(s, .cut);
    try r.says("2 tracks are copied");
    try equal(n - 2, s.strips.items.len);
    t.ui.view = .timeline;
    t.ui.draw(s);
    t.ui.command(s, .paste);
    try equal(n, s.strips.items.len);
    try r.says("and 1 more are here");
    // The master is no track.
    t.ui.master = true;
    t.ui.focus = .track;
    t.ui.command(s, .copy);
    try r.says("cannot be duplicated");
}

test "the songs in the browser have their tracks in them, and give them away" {
    var r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const s = t.s;
    try r.other();
    const b = &t.ui.browser;
    t.ui.side = true;
    t.ui.view = .grid;
    b.open = .empty;
    try b.songs.add(alloc, r.folder);
    try t.click(.{ .fold = .{ .shelf = .songs } });
    const place = b.songs.places.items[0];
    try t.click(.{ .fold = .{ .folder = place } });
    try equal(1, place.folders.len);
    const song = place.folders[0];
    try same("Night", song.name);
    try t.click(.{ .fold = .{ .folder = song } });
    try equal(2, song.files.len);
    try same("Kit", song.files[1].name);
    try same("1 clip", song.files[1].what);
    const pick = Ui.Action{ .pick = .{ .file = song.files[1] } };
    const many = s.strips.items.len;
    // It is no sound, so a click plays nothing.
    try t.click(pick);
    try equal(many, s.strips.items.len);
    for ([_]Ui.View{ .grid, .timeline }, 1..) |view, n| {
        t.ui.visit(s, view);
        const from = try t.spot(pick);
        const f = if (view == .grid) Ui.grid.free(t.ui, s) else Ui.Timeline.free(t.ui, s);
        t.drag(from, .{ f.x + 20, f.y + 10 });
        try equal(many + n, s.strips.items.len);
        try r.arrived();
    }
    try t.press(pick, 2);
    try equal(many + 3, s.strips.items.len);
    try r.arrived();
    // Whoever looks for the song finds it, and can look into it.
    try t.click(.{ .fold = .{ .folder = song } });
    const words = "night";
    @memcpy(b.search[0..words.len], words);
    b.search_len = words.len;
    try Ui.Browser.look(t.ui, s);
    try t.click(.{ .fold = .{ .folder = song } });
    _ = try t.spot(.{ .pick = .{ .file = song.files[1] } });
    // Somebody has thrown it away meanwhile.
    try r.tmp.dir.deleteFile(io, "Night.symbiosis");
    try t.press(.{ .pick = .{ .file = song.files[1] } }, 2);
    try equal(many + 3, s.strips.items.len);
    try r.says("does not exist");
}

test "a track comes out of an earlier version, and the song keeps everything else" {
    var r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const s = t.s;
    const v = &t.ui.versions;
    var room: [1200]u8 = undefined;
    v.setup(io, alloc, r.folder, try std.fmt.bufPrint(&room, "{s}/versions.json", .{r.folder}));
    v.clock = 4_000_000_000;
    try v.begin(s, "");
    try v.save(s, r.file);
    t.ui.command(s, .versions);
    Ui.Past.wait(t.ui, s);
    const i = s.strips.items.len - 1;
    try s.removeStrip(i);
    try s.history.mark(s);
    const many = s.strips.items.len;
    try v.choose(&v.entries()[0]);
    Ui.Past.press(t.ui, s, .{ .act = .look }, false);
    try expect(v.waiting != null);
    t.ui.select(s, i);
    t.ui.focus = .track;
    t.ui.command(s, .copy);
    Ui.Past.press(t.ui, s, .back, false);
    try expect(v.waiting == null);
    try equal(many, s.strips.items.len);
    t.ui.command(s, .paste);
    try equal(many + 1, s.strips.items.len);
    try r.arrived();
}
