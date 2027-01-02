//! Tests of the tab with the versions: with the mouse, the keys and a MIDI
//! device, and with real files in a folder of their own.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Archive = @import("../archive.zig");
const Versions = @import("../versions.zig");
const Compare = @import("../compare.zig");
const Test = @import("tests.zig").Test;
const Desk = @import("map_tests.zig").Desk;
const Pair = @import("../../rack/signal.zig").Pair;
const Past = Ui.Past;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;
const alloc = std.testing.allocator;
const io = std.testing.io;

const up = 0xf700;
const down = 0xf701;
const left = 0xf702;
const right = 0xf703;
const enter = '\r';
const escape = 0x1b;
/// The window with a song that is called Night, and a clock that only goes on
/// when somebody says so. It is far ahead, so the file is always the oldest one.
const Rig = struct {
    t: Test,
    v: *Versions,
    x: *Past,
    tmp: std.testing.TmpDir,
    arena: std.heap.ArenaAllocator,
    file: []const u8,
    fn init(r: *Rig) !void {
        const t = try Test.init();
        errdefer t.deinit();
        r.* = .{ .t = t, .v = &t.ui.versions, .x = &t.ui.past, .tmp = std.testing.tmpDir(.{}), .arena = .init(alloc), .file = "" };
        const a = r.arena.allocator();
        var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const folder = buf[0..try r.tmp.dir.realPath(io, &buf)];
        r.file = try std.fmt.allocPrint(a, "{s}/Night.symbiosis", .{folder});
        r.v.setup(io, alloc, try std.fmt.allocPrint(a, "{s}/Music", .{folder}), try std.fmt.allocPrint(a, "{s}/Settings/versions.json", .{folder}));
        r.v.clock = 4_000_000_000;
        try r.v.begin(t.s, "");
        try r.v.save(t.s, r.file);
        t.ui.command(t.s, .versions);
        r.wait();
    }
    fn deinit(r: *Rig) void {
        r.t.deinit();
        r.tmp.cleanup();
        r.arena.deinit();
    }
    fn wait(r: *const Rig) void {
        Past.wait(r.t.ui, r.t.s);
    }
    fn hit(r: *const Rig, ch: u16) void {
        _ = r.t.ui.key(r.t.s, ch, .{});
    }
    fn far(r: *const Rig, ch: u16) void {
        _ = r.t.ui.key(r.t.s, ch, .{ .shift = true });
    }
    fn write(r: *const Rig, text: []const u8) void {
        for (0..text.len) |i| _ = r.t.ui.key(r.t.s, text[i], .{ .text = text[i..][0..1] });
    }
    fn click(r: *const Rig, p: Past.Press) !void {
        try r.t.click(.{ .version = p });
    }
    /// The song is another one afterwards, and so much later.
    fn change(r: *const Rig, tempo: u32) void {
        r.v.clock.? += 60;
        r.t.s.engine.tempo.store(@floatFromInt(tempo), .monotonic);
        r.t.ui.mark(r.t.s);
        _ = r.t.ui.tick(r.t.s);
    }
    /// Keeps the song with this tempo, which is its name as well.
    fn keep(r: *const Rig, tempo: u32) !void {
        r.change(tempo);
        var buf: [8]u8 = undefined;
        try r.v.keep(r.t.s, .from(std.fmt.bufPrint(&buf, "{d}", .{tempo}) catch unreachable));
        r.wait();
    }
    fn essence(r: *const Rig) !u64 {
        return Project.essence(alloc, r.t.s);
    }
    fn tempo_(r: *const Rig) u32 {
        return @intFromFloat(r.t.s.engine.tempo.load(.monotonic));
    }
    fn place(r: *const Rig, label: []const u8) !usize {
        for (r.v.entries(), 0..) |*e, i| if (std.mem.eql(u8, e.label, label)) return i;
        return error.NoSuchVersion;
    }
    fn says(r: *const Rig, words: []const u8) !void {
        if (std.mem.find(u8, r.t.ui.status, words) != null) return;
        std.debug.print("\"{s}\" is not in: {s}\n", .{ words, r.t.ui.status });
        return error.NotSaid;
    }
    /// The one that is chosen, by its name.
    fn chose(r: *const Rig, label: []const u8) !void {
        try same(label, r.v.chosen().?.label);
    }
};

test "KEEP and Return keep a version under the name that somebody typed, or with a number" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    try expect(t.ui.low and t.ui.tab == .versions and t.ui.focus == .versions);
    try equal(1, r.v.entries().len);
    try r.click(.title);
    try expect(t.ui.typing == .draft);
    // Letters that mean something otherwise are only letters.
    r.write("Up k");
    r.hit(enter);
    try r.says("Up k is kept.");
    r.wait();
    try equal(2, r.v.entries().len);
    try same("Up k", r.v.entries()[try r.place("Up k")].label);
    try equal(0, r.x.draft.len);
    // Whoever clicks somewhere else has only typed a name.
    try r.click(.title);
    r.write("Later");
    try t.click(.{ .tab = .versions });
    try expect(t.ui.typing == .none);
    r.wait();
    try equal(2, r.v.entries().len);
    try same("Later", r.x.draft.text());
    r.v.clock.? += 5;
    try r.click(.{ .act = .keep });
    r.wait();
    // The newest one is chosen then.
    try r.chose("Later");
    try equal(0, r.v.index().?);
    // Escape forgets what was typed, and nothing is kept.
    try r.click(.title);
    r.write("Never");
    r.hit(escape);
    r.wait();
    try expect(t.ui.typing == .none and r.x.draft.len == 0);
    try equal(3, r.v.entries().len);
    for ([_][]const u8{ "Version 1", "Version 2" }) |name| {
        r.v.clock.? += 5;
        try r.click(.{ .act = .keep });
        r.wait();
        try r.chose(name);
    }
    // The menu opens the tab and is ready for a name, whatever was there before.
    t.ui.low = false;
    t.ui.tab = .clip;
    t.ui.command(t.s, .keep_version);
    try expect(t.ui.typing == .draft and t.ui.low and t.ui.tab == .versions);
    r.v.clock.? += 5;
    r.hit(enter);
    r.wait();
    try r.chose("Version 3");
    t.ui.command(t.s, .versions);
    try equal(.clip, t.ui.tab);
    // Nothing of that is a change of the song.
    try expect(!try r.v.dirty(t.s) and !try t.s.history.undo(t.s));
    // Once something is kept or saved, nothing more is to come until the next change.
    for (0..2) |k| {
        r.change(90 + @as(u32, @intCast(k)));
        try equal(300, r.v.soon().?);
        t.s.engine.tempo.store(80, .monotonic);
        t.ui.mark(t.s);
        if (k == 0) try r.v.keep(t.s, .{}) else try r.v.save(t.s, r.file);
        r.wait();
        try equal(null, r.v.soon());
    }
}
test "how often and how many is turned with the mouse and with the arrows, and is remembered" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    try expect(r.v.every == 5 and r.v.most == 20);
    try r.click(.{ .every = 1 });
    try equal(10, r.v.every);
    try r.says("After 10 minutes of work");
    try r.click(.{ .every = -1 });
    try r.click(.{ .most = 1 });
    try equal(50, r.v.most);
    try r.says("50 of those");
    r.hit(right);
    r.hit(right);
    r.hit(left);
    r.far(left);
    r.far(left);
    try expect(r.v.every == 10 and r.v.most == 10);
    for (0..20) |_| r.hit(left);
    try equal(0, r.v.every);
    try r.says("None comes by itself.");
    r.t.ui.draw(r.t.s);
    for (0..20) |_| r.far(left);
    try equal(0, r.v.most);
    r.t.ui.draw(r.t.s);
    for (0..20) |_| {
        r.hit(right);
        r.far(right);
    }
    try expect(r.v.every == 60 and r.v.most == 200);
    r.hit(left);
    var other = Versions{};
    other.setup(io, alloc, "", r.v.settings);
    defer other.deinit();
    try expect(other.every == 30 and other.most == 200);
    // What nobody can choose becomes the nearest that one can.
    try Project.save(io, alloc, r.v.settings, "{\"every\":7,\"keep\":40000,\"color\":\"blue\"}");
    other.setup(io, alloc, "", r.v.settings);
    try expect(other.every == 5 and other.most == 200);
}
test "the song comes back by every way, and nothing is left of the visit" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    try r.keep(90);
    r.change(141);
    const now = try r.essence();
    const states = t.s.history.states.items.len;
    const pick = Past.Press{ .pick = try r.place("90") };
    try r.click(pick);
    try r.chose("90");
    try expect(r.v.waiting == null and r.tempo_() == 141);
    for (0..6) |way| {
        switch (way) {
            0, 5 => try r.click(.{ .act = .look }),
            1, 4 => try t.press(.{ .version = pick }, 2),
            else => r.hit(enter),
        }
        try expect(r.v.waiting != null and r.tempo_() == 90 and t.s.looking);
        try r.says("This is 90.");
        t.ui.draw(t.s);
        // The banner takes some room, and all of the rest is still there.
        const a = t.ui.areas();
        try expect(a.main.y > 60 and a.foot.y + a.foot.h == t.ui.screen.h and a.detail.y + a.detail.h == a.foot.y);
        switch (way) {
            0 => try r.click(.{ .act = .look }),
            1 => try r.click(.back),
            2 => r.hit(enter),
            3 => r.hit(escape),
            4 => t.ui.command(t.s, .undo),
            else => {
                // Also with the tab out of sight.
                t.ui.low = false;
                try r.click(.back);
                t.ui.low = true;
            },
        }
        try expect(r.v.waiting == null and !t.s.looking);
        try r.says("The song is back as it was.");
        try equal(now, try r.essence());
        try equal(states, t.s.history.states.items.len);
        try t.gone(.{ .version = .back });
        r.wait();
        try equal(2, r.v.entries().len);
    }
    // Once more without a version, there is nothing to undo.
    for (0..states) |_| t.ui.command(t.s, .undo);
    try r.says("There is nothing to undo.");
}
test "what somebody changes in an earlier version is one more version, and undo goes through it first" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    try r.keep(90);
    r.change(141);
    const now = try r.essence();
    try r.v.choose(&r.v.entries()[try r.place("90")]);
    r.hit(enter);
    r.change(66);
    r.change(77);
    try equal(77, r.tempo_());
    t.ui.command(t.s, .undo);
    t.ui.command(t.s, .undo);
    try expect(r.tempo_() == 90 and r.v.waiting != null);
    t.ui.command(t.s, .redo);
    try equal(66, r.tempo_());
    r.hit(escape);
    try r.says("one more version now");
    try equal(now, try r.essence());
    r.wait();
    try equal(3, r.v.entries().len);
    const e = &r.v.entries()[0];
    try equal(.timed, e.kind);
    const path = try r.v.place.pathOf(alloc, e);
    defer alloc.free(path);
    const kept = try Project.load(io, alloc, 48000, path);
    defer kept.destroy();
    try equal(66, kept.engine.tempo.load(.monotonic));
    // The song goes on being saved as the song.
    try expect(try r.v.dirty(t.s));
}
test "a version becomes the song with the mouse, with U and in the banner, and undo brings the song back" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    try r.keep(90);
    const old = try r.essence();
    r.change(141);
    const now = try r.essence();
    try r.v.choose(&r.v.entries()[try r.place("90")]);
    for (0..4) |way| {
        switch (way) {
            0 => try r.click(.{ .act = .restore }),
            1 => r.hit('u'),
            2 => {
                r.hit(enter);
                r.hit('U');
            },
            else => {
                r.hit(enter);
                try r.click(.settle);
            },
        }
        try expect(r.v.waiting == null);
        try equal(old, try r.essence());
        try r.says("Undo brings back what was there.");
        t.ui.command(t.s, .undo);
        try equal(now, try r.essence());
        t.ui.command(t.s, .redo);
        try equal(old, try r.essence());
        t.ui.command(t.s, .undo);
        t.render(2);
        t.s.engine.collect();
    }
    r.wait();
    // The song was kept once before it went, and not again and again.
    try equal(3, r.v.entries().len);
}
test "a clip can be copied out of an earlier version, and its lanes only move what they moved there" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    const s = t.s;
    const from = Session.Spot{ .strip = 0, .scene = 0 };
    const to = Session.Spot{ .strip = 0, .scene = 5 };
    const echo = (try s.load(0, .{ .kind = .echo }, null)).id;
    const channel = s.strips.items[0].channel.id;
    const c = s.at(from).?;
    c.body.notes.seed = 77;
    for ([_]Session.Hands.Knob{ .{ .id = echo, .index = 2 }, .{ .id = channel, .index = 1 } }) |k| _ = c.curves().set(c.curves().place(k, false).?, 0, 0, 4000).?;
    try r.keep(90);
    // After the project was closed, a number can be given once more.
    try s.removeModule(echo);
    s.patch.last_id = echo - 1;
    const strange = (try s.load(0, .{ .kind = .reverb }, null)).id;
    try equal(echo, strange);
    s.remove(from);
    s.remove(to);
    r.change(141);
    const now = try r.essence();
    try r.v.choose(&r.v.entries()[try r.place("90")]);
    r.hit(enter);
    try t.click(.{ .cell = from });
    t.ui.command(s, .copy);
    try r.click(.back);
    try equal(now, try r.essence());
    try t.click(.{ .cell = to });
    t.ui.command(s, .paste);
    var x = s.at(to).?;
    try equal(77, x.body.notes.seed);
    try expect(x.curves().count == 1 and x.curves().lookup(.{ .id = channel, .index = 1 }) != null);
    // An echo that came since then takes the place of the one before.
    const fresh = (try s.load(0, .{ .kind = .echo }, null)).id;
    t.ui.command(s, .paste);
    x = s.at(to).?;
    try expect(fresh != echo and x.curves().count == 2 and x.curves().lookup(.{ .id = fresh, .index = 2 }) != null);
    t.ui.command(s, .undo);
    t.ui.command(s, .undo);
    try equal(now, try r.essence());
    // It also goes the other way, and into another song.
    try r.v.choose(&r.v.entries()[try r.place("90")]);
    Past.act(t.ui, s, .look);
    try t.click(.{ .cell = to });
    t.ui.command(s, .paste);
    try expect(s.at(to).?.curves().lookup(.{ .id = echo, .index = 2 }) != null);
    try r.click(.back);
    try s.become(try @import("../greeting.zig").empty(alloc, 48000));
    t.ui.reset(s);
    s.show(.{ .strip = 0, .scene = 0 });
    t.ui.focus = .clip;
    t.ui.command(s, .paste);
    x = s.at(.{ .strip = 0, .scene = 0 }).?;
    try expect(x.body.notes.seed == 77 and x.curves().count == 1 and x.curves().lookup(.{ .id = s.strips.items[0].channel.id, .index = 1 }) != null);
}
test "up and down go through the versions, also while one is on the screen" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    for ([_]u32{ 80, 90, 100 }) |tempo| try r.keep(tempo);
    r.change(141);
    const now = try r.essence();
    r.hit(up);
    try r.says("This is the newest one.");
    for ([_][]const u8{ "90", "80", "" }) |label| {
        r.hit(down);
        try r.chose(label);
    }
    r.hit(down);
    try r.says("This is the oldest one.");
    try expect(r.v.index().? == 3 and r.v.chosen().?.kind == .file and r.v.waiting == null);
    // Whoever looks at one goes straight on to the next one.
    r.hit(up);
    r.hit(enter);
    try equal(80, r.tempo_());
    for ([_]u16{ up, up, up, down, down }, [_]u32{ 90, 100, 100, 90, 80 }) |ch, tempo| {
        r.hit(ch);
        try equal(tempo, r.tempo_());
        try expect(r.v.shows(r.v.chosen().?));
    }
    r.hit(escape);
    try equal(now, try r.essence());
    r.wait();
    try equal(4, r.v.entries().len);
}
test "a version gets a name, goes to the Trash or is shown in the Finder, but not the project itself" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    r.change(141);
    r.v.clock.? += 300;
    r.wait();
    const i = for (r.v.entries(), 0..) |*e, k| {
        if (e.kind == .timed) break k;
    } else return error.NotKept;
    try r.click(.{ .pick = i });
    try r.click(.rename);
    try expect(t.ui.typing == .version and t.ui.text.len == 0);
    r.write("Good: one");
    r.hit(enter);
    r.wait();
    try r.chose("Good- one");
    try equal(.kept, r.v.chosen().?.kind);
    // The same with the menu, and Escape leaves it as it is.
    t.ui.command(t.s, .rename);
    try same("Good- one", t.ui.text.text());
    r.write("!");
    r.hit(escape);
    r.wait();
    try r.chose("Good- one");
    t.ui.command(t.s, .rename);
    r.write("!");
    try t.click(.{ .tab = .versions });
    r.wait();
    try r.chose("Good- one!");
    try expect(t.ui.wants == null);
    try r.click(.trash);
    try equal(.trash, t.ui.wants.?);
    t.ui.wants = null;
    t.ui.command(t.s, .delete);
    try equal(.trash, t.ui.wants.?);
    try r.click(.reveal);
    try equal(.versions, t.ui.wants.?);
    t.ui.wants = null;
    // The window has done it, so the one beside it is chosen.
    const path = try r.v.place.pathOf(alloc, r.v.chosen().?);
    defer alloc.free(path);
    try std.Io.Dir.cwd().deleteFile(io, path);
    try r.v.refresh();
    r.wait();
    try equal(.file, r.v.chosen().?.kind);
    for ([_]Ui.Command{ .rename, .delete }) |c| {
        t.ui.status = "";
        t.ui.command(t.s, c);
        try r.says("This is the project itself.");
        try expect(t.ui.typing == .none and t.ui.wants == null);
    }
    try t.gone(.{ .version = .trash });
    try t.gone(.{ .version = .rename });
    // Something from another day says so.
    var buf: [24]u8 = undefined;
    const now = Archive.Stamp.at(r.v.seconds());
    try equal(5, Past.timeOf(t.ui, &now, &buf).len);
    const day = Archive.Stamp{ .year = 2026, .month = 9, .day = 3, .hour = 7, .minute = 5, .second = 9 };
    try same("3 Sep, 07:05", Past.timeOf(t.ui, &day, &buf));
    // It can be looked at like the others: it is what was saved last.
    r.hit(enter);
    try r.says("This is the project as it was saved last.");
    r.hit(escape);
    try equal(141, r.tempo_());
}
test "a long list can be scrolled, and goes to the one that is chosen" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    var buf: [Archive.room]u8 = undefined;
    // One each day, and some more on the last ones.
    for (0..60) |i| {
        const stamp = Archive.Stamp.at(r.v.clock.? - 86400 * @as(i64, @intCast(i / 2)) - 600 * @as(i64, @intCast(i)));
        const name = Archive.nameOf(&buf, "Night", stamp, .kept, "Day");
        const path = try std.fs.path.join(alloc, &.{ r.v.place.folder, name });
        defer alloc.free(path);
        try std.Io.Dir.cwd().createDirPath(io, r.v.place.folder);
        try std.Io.Dir.copyFile(.cwd(), r.file, .cwd(), path, io, .{});
    }
    try r.v.refresh();
    r.wait();
    try equal(61, r.v.entries().len);
    const first = r.x.sight;
    try expect(first[0] == 0 and first[1] < 20);
    // Only what is in sight was compared.
    try expect(r.x.briefs.count() <= first[1] + 1);
    const at = try t.spot(.{ .version = .{ .pick = 2 } });
    t.ui.wheel(t.s, at[0], at[1], 0, 200);
    t.ui.draw(t.s);
    try expect(r.x.sight[0] > 3);
    try t.gone(.{ .version = .{ .pick = 0 } });
    t.ui.wheel(t.s, at[0], at[1], 0, 100000);
    t.ui.draw(t.s);
    try equal(61, r.x.sight[1]);
    // What is half behind the edge does not reach beyond it.
    const list = t.ui.areas().detail;
    for (t.ui.hits[0..t.ui.count]) |*h| if (h.action == .version and h.action.version == .pick) try expect(h.at.y >= list.y + 25 and h.at.y + h.at.h <= list.y + list.h);
    for (0..200) |_| r.hit(up);
    t.ui.draw(t.s);
    try expect(r.v.index().? == 0 and r.x.sight[0] == 0);
    for (0..40) |_| r.hit(down);
    t.ui.draw(t.s);
    try expect(r.v.index().? == 40 and r.x.sight[0] <= 40 and r.x.sight[1] > 40);
    // It stays where it is while more come.
    const chosen = try alloc.dupe(u8, r.v.chosen().?.file);
    defer alloc.free(chosen);
    r.v.clock.? += 60;
    try r.v.keep(t.s, .from("New"));
    r.wait();
    try same(chosen, r.v.chosen().?.file);
}
test "nothing changes places while something is recorded or a performance is taken" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    try r.keep(90);
    r.change(141);
    try r.v.choose(&r.v.entries()[try r.place("90")]);
    t.s.capture = true;
    t.s.engine.playing.store(true, .release);
    r.hit(enter);
    try r.says("This is still being recorded.");
    try expect(r.v.waiting == null and r.tempo_() == 141);
    r.hit('u');
    try expect(r.v.waiting == null and r.tempo_() == 141);
    t.s.capture = false;
    r.hit(enter);
    t.s.capture = true;
    r.hit(escape);
    try expect(r.v.waiting != null and r.tempo_() == 90);
    // Whoever leaves the project gets the song back in any case.
    try r.v.leave(t.s);
    t.ui.renew(t.s);
    try expect(r.v.waiting == null and r.tempo_() == 141 and !t.s.capture);
    t.s.engine.playing.store(false, .release);
    // A performance.
    const folder = try std.fmt.allocPrint(alloc, "{s}/Exports", .{r.v.home});
    defer alloc.free(folder);
    t.ui.exports.folder = folder;
    try expect(t.s.bounce.set(.what, 3));
    t.ui.command(t.s, .bounce);
    try t.click(.bounce);
    t.ui.command(t.s, .versions);
    r.hit(enter);
    try r.says("A performance is being recorded");
    try expect(r.v.waiting == null and r.tempo_() == 141);
    Ui.Exports.part(t.ui);
    while (t.ui.exports.job != null) {
        _ = t.ui.tick(t.s);
        try io.sleep(.fromMilliseconds(1), .awake);
    }
    t.ui.exports.folder = "";
}
test "devices go through the versions, and their controls go along from one to the next" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    const d = try Desk.init(t);
    defer d.deinit();
    for ([_]u32{ 80, 90 }) |tempo| try r.keep(tempo);
    r.change(141);
    const l = try d.link(.{ .version = .look }, .{ 0xb0, 20 }, .toggle);
    _ = try d.link(.{ .version = .older }, .{ 0x95, 21 }, null);
    _ = try d.link(.{ .version = .restore }, .{ 0x95, 22 }, null);
    _ = try d.link(.{ .version = .keep }, .{ 0x95, 23 }, null);
    t.ui.mark(t.s);
    const now = try r.essence();
    const pedal = struct {
        fn f(desk: Desk) void {
            desk.say(Desk.knobs, &.{ 0xb0, 20, 127 });
            desk.say(Desk.knobs, &.{ 0xb0, 20, 0 });
        }
    }.f;
    const key = struct {
        fn f(desk: Desk, number: u8) void {
            desk.say(Desk.knobs, &.{ 0x95, number, 100, 0x85, number, 0 });
        }
    }.f;
    try equal(0, Session.Remote.lamp(t.s, l, 0));
    try r.v.choose(&r.v.entries()[try r.place("90")]);
    pedal(d);
    try expect(r.v.waiting != null and r.tempo_() == 90);
    // The version was kept before there was any link.
    const there = t.s.remote.find(.{ .version = .look }).?;
    try equal(127, Session.Remote.lamp(t.s, there, 0));
    while (r.tempo_() != 80) {
        const was = r.v.index().?;
        key(d, 21);
        try expect(r.v.index().? > was);
    }
    // One that is made here goes back with it.
    _ = try d.link(.{ .version = .newer }, .{ 0x95, 24 }, null);
    pedal(d);
    try expect(r.v.waiting == null and r.tempo_() == 141);
    try expect(t.s.remote.find(.{ .version = .newer }) != null);
    try equal(5, t.s.remote.links.items.len);
    try expect(now != try r.essence());
    // A control that does something else as well does all of it, and in the song.
    const channel = t.s.strips.items[0].channel;
    for ([_]Session.Remote.Target{ .{ .setting = .{ .id = channel.id, .index = 1 } }, .play }) |to| _ = try d.link(to, .{ 0x95, 24 }, null);
    d.say(Desk.knobs, &.{ 0x95, 24, 127, 0x85, 24, 0 });
    try expect(t.s.engine.playing.load(.monotonic) and channel.get(1) == 100);
    key(d, 24);
    try expect(!t.s.engine.playing.load(.monotonic));
    try r.v.choose(&r.v.entries()[try r.place("80")]);
    key(d, 22);
    try expect(r.v.waiting == null and r.tempo_() == 80);
    const n = r.v.entries().len;
    r.v.clock.? += 5;
    key(d, 23);
    r.wait();
    try expect(r.v.entries().len > n);
    // They are in the project like all the others.
    const text = try Project.write(alloc, t.s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    for (std.enums.values(Versions.Deed)) |deed| try expect(again.remote.find(.{ .version = deed }) != null);
}
test "the panel says what has changed since a version, and what each one has brought" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    try r.keep(90);
    try r.keep(100);
    try equal(3, r.x.briefs.count());
    try same("Tempo 100", r.x.briefs.getPtr(r.v.entries()[try r.place("100")].file).?.text);
    try r.v.choose(&r.v.entries()[try r.place("90")]);
    r.wait();
    try same("Tempo 100", r.x.since.?.report.brief);
    // The song goes on, and the comparison goes along.
    r.change(141);
    try t.s.addStrip(.drums);
    t.ui.mark(t.s);
    r.wait();
    const report = &r.x.since.?.report;
    try same("Tempo 141, new track Drum Station", report.brief);
    try equal(t.s.strips.items.len, report.columns.len);
    try equal(.new, report.columns[1].fate);
    // While one is looked at, it is still the song that it is compared with.
    r.hit(enter);
    r.wait();
    try same("Tempo 141, new track Drum Station", r.x.since.?.report.brief);
    r.hit(escape);
    // One that nobody can read says so, and is not asked again and again.
    const path = try r.v.place.pathOf(alloc, r.v.chosen().?);
    defer alloc.free(path);
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = "nothing" });
    try r.v.refresh();
    r.x.asked.stamp = null;
    r.wait();
    try expect(r.x.since.?.trouble != null);
    r.hit(enter);
    try expect(r.v.waiting == null and t.ui.status.len > 0);
    try equal(141, r.tempo_());
}
test "a version that cannot be kept is said, and comes later" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    // A file is where the folder should be.
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = r.v.place.folder, .data = "" });
    r.change(141);
    r.v.clock.? += 300;
    r.wait();
    try r.says("This version was not kept.");
    try equal(1, r.v.entries().len);
    try std.Io.Dir.cwd().deleteFile(io, r.v.place.folder);
    // Nothing else has changed since then.
    t.ui.status = "";
    r.v.clock.? += 300;
    r.wait();
    try equal(2, r.v.entries().len);
    try equal(0, t.ui.status.len);
}
test "another song has versions of its own, and nothing is left of those before" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    try r.keep(90);
    try r.click(.title);
    r.write("Half a na");
    try t.s.become(try @import("../greeting.zig").empty(alloc, 48000));
    t.ui.reset(t.s);
    try t.s.history.mark(t.s);
    try r.v.begin(t.s, "");
    Past.open(t.ui);
    r.wait();
    try expect(r.v.entries().len == 0 and r.x.briefs.count() == 0 and r.x.since == null and r.x.draft.len == 0);
    // With nothing in the list, nothing happens.
    for ([_]u16{ enter, 'u', up, down }) |ch| {
        t.ui.status = "";
        r.hit(ch);
        try expect(r.v.waiting == null);
    }
    try r.says("There is no version yet.");
    r.hit(escape);
    for ([_]Past.Press{ .{ .act = .look }, .{ .act = .restore }, .trash, .rename }) |p| try t.gone(.{ .version = p });
}

test "another version does not take the place of a show that is running or locked" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const t = r.t;
    try r.keep(90);
    r.change(141);
    const now = try r.essence();
    try r.v.choose(&r.v.entries()[try r.place("90")]);
    t.ui.set_list.on = true;
    for (0..2) |round| {
        t.ui.view_locked = round == 0;
        t.s.engine.on_stage.store(@intCast(round), .release);
        // A pedal has launched it from another view.
        if (round == 1) t.ui.set_list.on = false;
        Ui.Past.press(t.ui, t.s, .{ .act = .restore }, false);
        try equal(now, try r.essence());
        try r.says(if (round == 0) "Unlock the view" else "Stop the show");
    }
    t.s.engine.on_stage.store(0, .release);
    // While an earlier one is on the screen, going on says why it does not.
    Ui.Past.press(t.ui, t.s, .{ .act = .look }, false);
    try expect(r.v.waiting != null);
    t.s.engine.on_stage.store(1, .release);
    for ([_]@TypeOf(@as(Ui.Past.Press, undefined).act){ .older, .newer }) |deed| {
        Ui.Past.press(t.ui, t.s, .{ .act = deed }, false);
        try r.says("Stop the show");
    }
    t.s.engine.on_stage.store(0, .release);
    Ui.Past.press(t.ui, t.s, .{ .act = .restore }, false);
    try expect(!std.meta.eql(now, try r.essence()));
}

test "the steps of the undo history are a list, and a click goes to any of them" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const s = r.t.s;
    const first = s.history.now;
    const n = s.strips.items.len;
    for (0..3) |_| r.t.ui.command(s, .audio_track);
    try equal(first + 3, s.history.now);
    r.t.ui.command(s, .steps);
    try r.t.click(.{ .version = .{ .leap = first + 1 } });
    try equal(n + 1, s.strips.items.len);
    try r.says("2 steps back");
    // The others are still there, and the arrows walk through them.
    try r.t.click(.{ .version = .{ .leap = first + 3 } });
    try equal(n + 3, s.strips.items.len);
    r.hit(down);
    try equal(n + 2, s.strips.items.len);
    r.hit(up);
    try equal(n + 3, s.strips.items.len);
    // Neither key throws a version away that cannot be seen.
    const kept = r.v.entries().len;
    r.hit(0x7f);
    try equal(kept, r.v.entries().len);
    r.hit(escape);
    try r.t.gone(.{ .version = .{ .leap = first } });
    // What is changed further back takes the place of what came after it.
    r.t.ui.command(s, .steps);
    try r.t.click(.{ .version = .{ .leap = first } });
    r.t.ui.command(s, .midi_track);
    try equal(first + 1, s.history.now);
    try r.t.gone(.{ .version = .{ .leap = first + 2 } });
}
