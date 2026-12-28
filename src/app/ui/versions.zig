//! The versions of the song: how often one is kept, a timeline of those that
//! there are, and what has changed since the chosen one. While an earlier one is
//! on the screen, a banner below the top says so and leads back.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Versions = @import("../versions.zig");
const Archive = @import("../archive.zig");
const Compare = @import("../compare.zig");
const Midi = @import("../midi.zig");
const Screen = @import("../screen.zig");
const Label = @import("../../rack/label.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const Entry = Archive.Entry;
const Stamp = Archive.Stamp;
const Area = style.Area;
const Past = @This();

/// What a click does here.
pub const Press = union(enum) {
    act: Versions.Deed,
    /// These are about the version on the screen, whichever one is chosen.
    back,
    settle,
    /// One of the list, by its place there.
    pick: usize,
    /// Types the name of the next one that is kept, or another one for the chosen
    /// one.
    title,
    rename,
    trash,
    reveal,
    every: i32,
    most: i32,
    /// Shows the undo history in place of the versions, and goes to one of its steps.
    steps: bool,
    leap: usize,
};
/// What a version has that the one before it did not.
const Brief = struct { stamp: Stamp, older: []u8, text: []u8 };

const top = 33;
const line = 17;
/// The two buttons above the list.
const head = 26;
/// The settings at the left.
const left = 240;
/// Songs that change are compared again after so many seconds, at the earliest.
const patience = 0.7;

/// The name for the next one that is kept.
draft: Label = .{},
/// How far the list is scrolled, and whether it should go to the chosen one.
under: i32 = 0,
seek: bool = false,
/// The undo history is in the place of the list, and how far that is scrolled.
steps: bool = false,
behind: i32 = 0,
at: usize = std.math.maxInt(usize),
/// The same for what has changed, and how long that is.
down: i32 = 0,
tall: i32 = 0,
/// The versions in sight, from the first one to before the second one.
sight: [2]usize = .{ 0, 0 },
/// What a thread compares now, and what for.
task: ?*Compare.Task = null,
goal: union(enum) { chosen, brief: Stamp } = .chosen,
/// What has changed since the chosen one, and for what that was asked last.
since: ?*Compare.Task = null,
asked: struct { file: []u8 = &.{}, stamp: ?Stamp = null, count: u64 = 0, at: u64 = 0 } = .{},
/// By the names of the files.
briefs: std.StringHashMapUnmanaged(Brief) = .empty,
/// The minutes until the next version, as they were drawn.
left_over: ?i64 = null,
words: [240]u8 = undefined,

/// Another song is open, or none any more.
pub fn deinit(x: *Past, alloc: std.mem.Allocator) void {
    if (x.task) |t| t.destroy();
    if (x.since) |t| t.destroy();
    alloc.free(x.asked.file);
    x.clear(alloc);
    x.briefs.deinit(alloc);
    x.* = .{};
}
fn clear(x: *Past, alloc: std.mem.Allocator) void {
    var it = x.briefs.iterator();
    while (it.next()) |b| {
        alloc.free(b.key_ptr.*);
        alloc.free(b.value_ptr.older);
        alloc.free(b.value_ptr.text);
    }
    x.briefs.clearRetainingCapacity();
}
pub fn inSight(ui: *const Ui) bool {
    return ui.low and ui.tab == .versions;
}
/// Shows what somebody has done, step by step.
pub fn unroll(ui: *Ui) void {
    open(ui);
    ui.past.steps = true;
    ui.past.at = std.math.maxInt(usize);
}
/// Shows them, as they are in the folder now.
pub fn open(ui: *Ui) void {
    ui.past.steps = false;
    ui.low = true;
    ui.tab = .versions;
    ui.focus = .versions;
    ui.past.seek = true;
    ui.versions.refresh() catch |e| ui.say(e);
}

pub fn press(ui: *Ui, s: *Session, p: Press, twice: bool) void {
    const x = &ui.past;
    const v = &ui.versions;
    if (p != .back and p != .settle) ui.focus = .versions;
    // Nobody sees which version that would be about.
    if (x.steps and (p == .trash or p == .rename)) return;
    switch (p) {
        .act => |deed| act(ui, s, deed),
        .back => back(ui, s),
        .settle => _ = swap(ui, s, .settle),
        .pick => |i| {
            if (i >= v.entries().len) return;
            v.choose(&v.entries()[i]) catch |e| return ui.say(e);
            x.down = 0;
            if (twice) act(ui, s, .look);
        },
        .title => {
            ui.typing = .draft;
            ui.text = x.draft;
        },
        .rename => {
            const e = own(v) catch |e| return ui.say(e);
            ui.typing = .version;
            ui.text = .from(e.label);
        },
        .trash => {
            _ = own(v) catch |e| return ui.say(e);
            ui.wants = .trash;
        },
        .reveal => ui.wants = .versions,
        .steps => |on| {
            x.steps = on;
            x.seek = true;
            x.at = std.math.maxInt(usize);
        },
        .leap => |to| ui.leap(s, to),
        .every => |by| {
            v.turn(.every, by);
            ui.status = if (v.every == 0) "None comes by itself. What Save writes over is still kept." else style.print(&x.words, "After {d} minute{s} of work one is kept, if anything has changed.", .{ v.every, if (v.every == 1) "" else "s" });
        },
        .most => |by| {
            v.turn(.most, by);
            ui.status = if (v.most == 0) "None comes by itself any more, not even when Save writes over the last one. Those that are there stay." else style.print(&x.words, "{d} of those that come by themselves stay, most of them from the last hours. Those with a name stay in any case.", .{v.most});
        },
    }
}
/// The chosen one, if it is not the file of the project.
fn own(v: *Versions) !*const Entry {
    const e = v.chosen() orelse return error.NoVersion;
    if (e.kind == .file) return error.OwnFile;
    // One that comes in the meantime does not take its place.
    try v.choose(e);
    return e;
}
/// Does something with the versions, for the mouse, the keys and the devices.
pub fn act(ui: *Ui, s: *Session, deed: Versions.Deed) void {
    const x = &ui.past;
    const v = &ui.versions;
    switch (deed) {
        .keep => {
            v.keep(s, x.draft) catch |e| return ui.say(e);
            const name = Archive.tidy(x.draft);
            ui.status = if (name.len > 0) style.print(&x.words, "{s} is kept. It stays until somebody throws it out.", .{style.fit(name.text(), 60)}) else "This version is kept. It stays until somebody throws it out.";
            x.draft = .{};
            // The new one is the newest.
            v.choose(null) catch {};
            x.seek = true;
        },
        .look, .restore => _ = swap(ui, s, .{ .act = deed }),
        .older, .newer => {
            const was = v.index();
            if (v.waiting != null) {
                if (!swap(ui, s, .{ .act = deed })) return;
            } else v.act(s, deed) catch |e| return ui.say(e);
            x.seek = true;
            x.down = 0;
            if (v.index() == was) ui.status = if (deed == .older) "This is the oldest one." else "This is the newest one.";
        },
    }
}
pub fn back(ui: *Ui, s: *Session) void {
    _ = swap(ui, s, .back);
}
/// Another version takes the place of the one on the screen.
fn swap(ui: *Ui, s: *Session, p: union(enum) { act: Versions.Deed, back, settle }) bool {
    const x = &ui.past;
    const v = &ui.versions;
    if (ui.exports.job) |j| if (j.live()) {
        ui.say(error.Performing);
        return false;
    };
    // A button that is mapped to it must not take the running order away. Pedals launch
    // sections in every view, also while the set list is closed.
    const show = s.engine.on_stage.load(.acquire) != 0 or s.engine.queued_section.load(.acquire) != 0;
    if (show or ui.view_locked and (ui.set_list.on or ui.stage.on)) {
        ui.status = if (show) "Stop the show before changing the version." else "Unlock the view before changing the version.";
        return false;
    }
    // Whatever somebody holds or types belongs to what is there now.
    ui.finish(s, true);
    ui.empty(s);
    const was = v.waiting != null;
    (switch (p) {
        .act => |deed| v.act(s, deed),
        .back => v.back(s),
        .settle => v.restore(s),
    }) catch |e| {
        // Somebody may have moved the file.
        v.refresh() catch {};
        ui.say(e);
        return false;
    };
    ui.renew(s);
    x.seek = true;
    var buf: [40]u8 = undefined;
    if (shownName(ui, &buf)) |name| {
        ui.status = style.print(&x.words, "This is {s}. The song waits, and nothing that you do here touches it.", .{name});
    } else if (p == .settle or p == .act and p.act == .restore) {
        ui.status = "This version is the song now. Undo brings back what was there.";
    } else if (was) {
        ui.status = if (v.rescued) "The song is back. What you changed in the version is one more version now." else "The song is back as it was.";
    }
    return true;
}
/// "the version of 18:02", or what somebody has called it.
fn nameOf(ui: *const Ui, e: *const Entry, buf: *[40]u8) []const u8 {
    if (e.kind == .file) return "the project as it was saved last";
    if (e.label.len > 0) return style.fit(e.label, 30);
    var more: [24]u8 = undefined;
    return style.print(buf, "the version of {s}", .{timeOf(ui, &e.stamp, &more)});
}
/// "18:02", with the day unless that is today.
pub fn timeOf(ui: *const Ui, t: *const Stamp, buf: *[24]u8) []const u8 {
    if (t.date() == Stamp.at(ui.versions.seconds()).date()) return style.print(buf, "{d:0>2}:{d:0>2}", .{ t.hour, t.minute });
    return style.print(buf, "{d} {s}, {d:0>2}:{d:0>2}", .{ t.day, months[t.month - 1][0..3], t.hour, t.minute });
}
/// What the version on the screen is called, if it is not the song.
pub fn shownName(ui: *const Ui, buf: *[40]u8) ?[]const u8 {
    const v = &ui.versions;
    if (v.waiting == null) return null;
    return for (v.entries()) |*e| {
        if (v.shows(e)) break nameOf(ui, e, buf);
    } else "an earlier version";
}
/// Says that somebody has worked on after the last Save.
pub fn newer(ui: *Ui, e: *const Entry) []const u8 {
    var buf: [40]u8 = undefined;
    return style.print(&ui.past.words, "VERSIONS has something that was never saved: {s}.", .{nameOf(ui, e, &buf)});
}
/// True if the key is about the versions.
pub fn key(ui: *Ui, s: *Session, ch: u16, far: bool) bool {
    if (ui.past.steps) {
        const now = s.history.now;
        switch (ch) {
            0xf700 => ui.leap(s, now + 1),
            0xf701 => if (now > 0) ui.leap(s, now - 1),
            0x1b => press(ui, s, .{ .steps = false }, false),
            else => return false,
        }
        return true;
    }
    switch (ch) {
        '\r', 3 => act(ui, s, .look),
        'u', 'U' => act(ui, s, .restore),
        0xf700 => act(ui, s, .newer),
        0xf701 => act(ui, s, .older),
        0xf702, 0xf703 => {
            const by: i32 = if (ch == 0xf702) -1 else 1;
            press(ui, s, if (far) .{ .most = by } else .{ .every = by }, false);
        },
        0x1b => if (ui.versions.waiting != null and !ui.map.on) back(ui, s) else return false,
        else => return false,
    }
    return true;
}
pub fn scroll(ui: *Ui, x: i32, by: i32) void {
    const left_one = if (ui.past.steps) &ui.past.behind else &ui.past.under;
    (if (x < listOf(ui).x + listOf(ui).w) left_one else &ui.past.down).* += by;
}

/// Called again and again. True if there is something new to see.
pub fn tick(ui: *Ui, s: *Session) bool {
    const x = &ui.past;
    const v = &ui.versions;
    var news = v.tick(s, ui.drag != .none or ui.typing != .none);
    if (v.trouble) |e| {
        v.trouble = null;
        ui.status = style.print(&x.words, "This version was not kept. {s}", .{Project.explain(e)});
        news = true;
    }
    if (v.lifeline.trouble) |e| {
        v.lifeline.trouble = null;
        ui.status = style.print(&x.words, "What you do now is not safe from a sudden end. {s}", .{Project.explain(e)});
        news = true;
    }
    if (x.task) |t| if (t.over.load(.acquire)) {
        x.take(v.alloc) catch {};
        news = true;
    };
    if (!inSight(ui)) return news;
    if (x.task == null) x.study(ui, s) catch |e| ui.say(e);
    return news or !std.meta.eql(x.left_over, minutes(v));
}
/// Finds out what is not known yet of what is in sight.
fn study(x: *Past, ui: *Ui, s: *const Session) !void {
    const v = &ui.versions;
    const io = v.io orelse return;
    const all = v.entries();
    if (v.chosen()) |e| {
        const song = v.waiting orelse s;
        const old = std.mem.eql(u8, x.asked.file, e.file) and std.meta.eql(x.asked.stamp, e.stamp);
        const now = Midi.now();
        if (!old or x.asked.count != song.history.count and seconds(x.asked.at, now) > patience) {
            const file = try v.alloc.dupe(u8, e.file);
            v.alloc.free(x.asked.file);
            // One that cannot be read is not tried again and again.
            x.asked = .{ .file = file, .stamp = e.stamp, .count = song.history.count, .at = now };
            const path = try v.place.pathOf(v.alloc, e);
            defer v.alloc.free(path);
            x.task = try Compare.Task.create(io, path, "", try Project.sketch(Compare.Task.heap, song));
            x.goal = .chosen;
            return x.task.?.start();
        }
    }
    for (@min(x.sight[0], all.len)..@min(x.sight[1], all.len)) |i| {
        const e = &all[i];
        const older: ?*const Entry = if (i + 1 < all.len) &all[i + 1] else null;
        if (x.briefs.getPtr(e.file)) |b| if (std.meta.eql(b.stamp, e.stamp) and std.mem.eql(u8, b.older, if (older) |o| o.file else "")) continue;
        const new = try v.place.pathOf(v.alloc, e);
        defer v.alloc.free(new);
        const old = if (older) |o| try v.place.pathOf(v.alloc, o) else try v.alloc.dupe(u8, "");
        defer v.alloc.free(old);
        x.task = try Compare.Task.create(io, old, new, &.{});
        x.goal = .{ .brief = e.stamp };
        return x.task.?.start();
    }
}
fn seconds(from: u64, to: u64) f64 {
    return @as(f64, @floatFromInt(to -| from)) / Midi.second();
}
/// Takes over what the thread has found out.
fn take(x: *Past, alloc: std.mem.Allocator) !void {
    const t = x.task.?;
    x.task = null;
    if (x.goal == .chosen) {
        if (x.since) |old| old.destroy();
        x.since = t;
        return;
    }
    defer t.destroy();
    // Those of versions that are gone do not pile up.
    if (x.briefs.count() > 1000) x.clear(alloc);
    try x.briefs.ensureUnusedCapacity(alloc, 1);
    const file = std.fs.path.basename(t.new);
    const text = try alloc.dupe(u8, if (t.trouble) |e| Project.explain(e) else t.report.brief);
    errdefer alloc.free(text);
    const older = try alloc.dupe(u8, std.fs.path.basename(t.old));
    errdefer alloc.free(older);
    const b = Brief{ .stamp = x.goal.brief, .older = older, .text = text };
    if (x.briefs.getPtr(file)) |known| {
        alloc.free(known.older);
        alloc.free(known.text);
        known.* = b;
    } else x.briefs.putAssumeCapacity(try alloc.dupe(u8, file), b);
}
/// Waits until all that is in sight is known, for a picture or a test.
pub fn wait(ui: *Ui, s: *Session) void {
    const x = &ui.past;
    while (true) {
        ui.versions.finish();
        ui.draw(s);
        x.asked.at = 0;
        _ = tick(ui, s);
        const t = x.task orelse if (ui.versions.job == null) return ui.draw(s) else continue;
        if (t.thread) |thread| thread.join();
        t.thread = null;
    }
}

const months = [_][]const u8{ "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" };
const days = [_][]const u8{ "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" };
fn dayOf(t: *const Stamp, now: *const Stamp, buf: *[40]u8) []const u8 {
    const ago = now.date() - t.date();
    if (ago == 0) return "Today";
    if (ago == 1) return "Yesterday";
    const month = months[t.month - 1];
    // The first day of 1970 was a Thursday.
    if (ago > 0 and ago < 300) return style.print(buf, "{s}, {d} {s}", .{ days[@intCast(@mod(t.date() + 3, 7))], t.day, month });
    return style.print(buf, "{d} {s} {d}", .{ t.day, month, t.year });
}
fn bytes(n: u64, buf: *[16]u8) []const u8 {
    const v: f64 = @floatFromInt(n);
    return if (n < 1_000_000) style.print(buf, "{d} KB", .{@max(1, (n + 500) / 1000)}) else if (n < 1_000_000_000) style.print(buf, "{d:.1} MB", .{v / 1e6}) else style.print(buf, "{d:.2} GB", .{v / 1e9});
}
/// Until the next version comes, rounded up.
fn minutes(v: *const Versions) ?i64 {
    return @divFloor((v.soon() orelse return null) + 59, 60);
}

fn listOf(ui: *const Ui) Area {
    const d = ui.areas().detail;
    const room = d.w - left - 40;
    return .{ .x = d.x + left + 12, .y = d.y + top + head, .w = std.math.clamp(@divTrunc(room * 45, 100), 300, 480), .h = d.h - top - head - 8 };
}
pub fn draw(ui: *Ui, s: *const Session) void {
    const d = ui.areas().detail;
    ui.screen.rect(d.x, d.y + 25, d.w, d.h - 25, style.deep);
    drawSettings(ui, d.x + 12, d.y + top);
    const list = listOf(ui);
    const on = ui.past.steps;
    ui.small(list.x, list.y - head, 84, 20, "VERSIONS", style.cv, !on, .{ .version = .{ .steps = false } });
    ui.small(list.x + 90, list.y - head, 84, 20, "UNDO STEPS", style.cv, on, .{ .version = .{ .steps = true } });
    const x = list.x + list.w + 14;
    const side = Area{ .x = x, .y = list.y - head, .w = d.x + d.w - 12 - x, .h = list.h + head };
    if (on) return drawSteps(ui, s, list, side);
    drawList(ui, list);
    drawChosen(ui, s, side);
}
/// All steps that can be taken back or done again, the newest one first.
fn drawSteps(ui: *Ui, s: *const Session, a: Area, side: Area) void {
    const g = &ui.screen;
    const x = &ui.past;
    const h = &s.history;
    const all = h.states.items;
    const tall = @as(i32, @intCast(all.len)) * line;
    if (x.at != h.now) {
        // The one that the song is at stays in sight.
        x.at = h.now;
        const y = @as(i32, @intCast(all.len - 1 -| h.now)) * line;
        x.behind = std.math.clamp(x.behind, y + line - a.h, y);
    }
    x.behind = std.math.clamp(x.behind, 0, @max(0, tall - a.h));
    ui.within(a);
    var y = a.y - x.behind;
    var i = all.len;
    while (i > 0) {
        i -= 1;
        defer y += line;
        if (y + line <= a.y or y >= a.y + a.h) continue;
        const now = i == h.now;
        const w = a.w - 6;
        g.rect(a.x, y, w, line - 1, if (now) style.raised else style.panel);
        if (now) g.text(.small, a.x + 5, y + 2, style.cv, "▶");
        const t = Stamp.at(all[i].at);
        var buf: [16]u8 = undefined;
        // What was taken back is only a possibility.
        const ink: u32 = if (i > h.now) style.off else if (now) style.bright else style.dim;
        g.text(.small, a.x + 16, y + 2, ink, style.print(&buf, "{d:0>2}:{d:0>2}", .{ t.hour, t.minute }));
        const text = if (i > 0) all[i].word else if (all.len == @import("../history.zig").most) "Further back it is forgotten" else "As it was at the beginning";
        g.text(.small, a.x + 56, y + 2, if (i > h.now) style.off else style.bright, style.fit(if (text.len > 0) text else "A change", style.small(w - 62)));
        ui.hit(a.x, y, w, line, .{ .version = .{ .leap = i } });
    }
    bar(g, a, x.behind, tall);
    ui.whole();
    var buf: [120]u8 = undefined;
    g.text(.body, side.x, side.y, style.bright, style.fit(style.print(&buf, "Step {d} of {d}", .{ h.now, all.len -| 1 }), style.body(side.w)));
    for ([_][]const u8{
        "Click a step, and the song is as it was right after it.",
        "The later ones stay until you change something.",
        "Up and Down go one step forward or back.",
        "The steps end with the program. The versions stay.",
    }, 0..) |text, k| g.text(.small, side.x, side.y + 24 + @as(i32, @intCast(k)) * line, style.dim, style.fit(text, style.small(side.w)));
}
fn drawSettings(ui: *Ui, x: i32, y: i32) void {
    const g = &ui.screen;
    const v = &ui.versions;
    var buf: [120]u8 = undefined;
    const typing = ui.typing == .draft;
    const name = if (typing) &ui.text else &ui.past.draft;
    field(ui, .{ .x = x, .y = y, .w = 156, .h = 24 }, name, typing, "A name for this one", .title);
    ui.small(x + 162, y, 62, 24, "KEEP", style.cv, false, .{ .version = .{ .act = .keep } });
    const unit = 112;
    for ([_][]const u8{ "ONE EVERY", "THAT MANY STAY" }, [_]i32{ x - 4, x - 4 + unit }, [_]bool{ true, false }) |title, at, every| {
        const n = if (every) v.every else v.most;
        const word = if (n == 0) (if (every) "Never" else "None") else if (every) style.print(&buf, "{d} min", .{n}) else style.print(&buf, "{d}", .{n});
        panel.pick(ui, at, y + 30, unit, title, word, style.bright);
        for ([_]i32{ -1, 1 }, [_]i32{ at, at + unit / 2 }) |by, half| ui.hit(half, y + 30, unit / 2, 46, .{ .version = if (every) .{ .every = by } else .{ .most = by } });
    }
    const all = v.entries();
    ui.past.left_over = minutes(v);
    g.text(.small, x, y + 82, style.dim, if (v.every == 0 or v.most == 0) "None comes by itself." else if (ui.past.left_over) |n| style.print(&buf, "The next one comes in {d} min.", .{n}) else "One comes when something changes.");
    var size: u64 = 0;
    for (all) |*e| size += if (e.kind == .file) 0 else e.size;
    const n = all.len - @intFromBool(for (all) |*e| {
        if (e.kind == .file) break true;
    } else false);
    var room: [16]u8 = undefined;
    if (n > 0) g.text(.small, x, y + 98, style.dim, style.print(&buf, "{d} version{s}, {s}", .{ n, if (n == 1) "" else "s", bytes(size, &room) }));
    ui.small(x, y + 120, 112, 22, "SHOW IN FINDER", style.dim, false, .{ .version = .reveal });
}
/// Where a name is typed.
fn field(ui: *Ui, a: Area, name: *const Label, typing: bool, empty: []const u8, p: Press) void {
    const g = &ui.screen;
    var buf: [Label.room + 1]u8 = undefined;
    g.rect(a.x, a.y, a.w, a.h, style.back);
    g.frame(a.x, a.y, a.w, a.h, if (typing) style.audio else style.edge);
    const room = style.body(a.w - 14);
    const text = if (typing) style.print(&buf, "{s}_", .{name.text()}) else name.text();
    // While somebody types, the end is what counts.
    const long = std.unicode.utf8CountCodepoints(text) catch text.len;
    const from = if (typing and long > room) text[style.fit(text, long - room).len..] else text;
    g.text(.body, a.x + 7, a.y + 5, if (text.len > 0) style.bright else style.off, style.fit(if (text.len > 0) from else empty, room));
    ui.hit(a.x, a.y, a.w, a.h, .{ .version = p });
}

/// Whether a day begins with this one.
fn begins(all: []const Entry, i: usize) bool {
    return i == 0 or all[i].stamp.date() != all[i - 1].stamp.date();
}
fn drawList(ui: *Ui, a: Area) void {
    const g = &ui.screen;
    const x = &ui.past;
    const v = &ui.versions;
    const all = v.entries();
    x.sight = .{ all.len, 0 };
    if (all.len == 0) {
        for ([_][]const u8{ "There is no version yet. One comes by itself while you work,", "and whenever Save writes over what was there before.", "KEEP makes one at once, and it stays for good." }, 0..) |text, i| g.text(.small, a.x, a.y + 2 + @as(i32, @intCast(i)) * line, style.dim, style.fit(text, style.small(a.w)));
        return;
    }
    const now = Stamp.at(v.seconds());
    const chosen = v.index().?;
    var tall: i32 = 0;
    for (all, 0..) |_, i| {
        const from = tall;
        tall += if (begins(all, i)) 2 * line else line;
        if (i == chosen and x.seek) x.under = std.math.clamp(x.under, tall - a.h, from);
    }
    x.seek = false;
    x.under = std.math.clamp(x.under, 0, @max(0, tall - a.h));
    ui.within(a);
    defer ui.whole();
    var y = a.y - x.under;
    var buf: [40]u8 = undefined;
    for (all, 0..) |*e, i| {
        if (begins(all, i)) {
            g.text(.small, a.x + 6, y + 2, style.dim, dayOf(&e.stamp, &now, &buf));
            y += line;
        }
        defer y += line;
        if (y + line <= a.y or y >= a.y + a.h) continue;
        x.sight = .{ @min(x.sight[0], i), i + 1 };
        drawRow(ui, .{ .x = a.x, .y = y, .w = a.w - 6, .h = line }, e, i, i == chosen);
    }
    bar(g, a, x.under, tall);
}
fn bar(g: *Screen, a: Area, under: i32, tall: i32) void {
    if (tall <= a.h) return;
    const long = @max(12, @divTrunc(a.h * a.h, tall));
    g.rect(a.x + a.w - 3, a.y + @divTrunc((a.h - long) * under, tall - a.h), 3, long, style.edge);
}
fn drawRow(ui: *Ui, a: Area, e: *const Entry, i: usize, chosen: bool) void {
    const g = &ui.screen;
    const shown = ui.versions.shows(e);
    var buf: [16]u8 = undefined;
    g.rect(a.x, a.y, a.w, a.h - 1, if (chosen) style.raised else style.panel);
    if (chosen and ui.focus == .versions) g.frame(a.x, a.y, a.w, a.h - 1, style.audio);
    if (shown) g.text(.small, a.x + 5, a.y + 2, style.cv, "▶");
    g.text(.small, a.x + 16, a.y + 2, if (shown) style.cv else style.bright, style.print(&buf, "{d:0>2}:{d:0>2}", .{ e.stamp.hour, e.stamp.minute }));
    const title = switch (e.kind) {
        .timed => "",
        .saved => "Saved",
        .file => "Last save",
        .kept => style.fit(e.label, 26),
    };
    var x = a.x + 56;
    if (title.len > 0) {
        g.text(.small, x, a.y + 2, if (e.kind == .kept) style.cv else style.teal, title);
        x += Screen.measure(.small, title, 0) + 9;
    }
    if (ui.past.briefs.getPtr(e.file)) |b| if (title.len == 0 or !std.mem.eql(u8, b.text, Compare.nothing)) g.text(.small, x, a.y + 2, if (title.len > 0) style.dim else style.bright, style.fit(b.text, style.small(a.x + a.w - 6 - x)));
    ui.hit(a.x, a.y, a.w, a.h, .{ .version = .{ .pick = i } });
}

fn drawChosen(ui: *Ui, s: *const Session, a: Area) void {
    const g = &ui.screen;
    const x = &ui.past;
    const v = &ui.versions;
    const e = v.chosen() orelse return;
    var buf: [120]u8 = undefined;
    var more: [40]u8 = undefined;
    const t = &e.stamp;
    const when = style.print(&buf, "{s}, {d:0>2}:{d:0>2}:{d:0>2}", .{ dayOf(t, &Stamp.at(v.seconds()), &more), t.hour, t.minute, t.second });
    if (ui.typing == .version) field(ui, .{ .x = a.x, .y = a.y - 4, .w = @min(a.w, 320), .h = 22 }, &ui.text, true, "", .rename) else {
        g.text(.body, a.x, a.y, style.bright, style.fit(when, style.body(a.w)));
        const wide = Screen.measure(.body, when, 0) + 12;
        const title = if (e.kind == .file) "Last save" else if (e.kind == .saved) "Saved" else e.label;
        g.text(.body, a.x + wide, a.y, if (e.kind == .kept) style.cv else style.teal, style.fit(title, style.body(a.w - wide)));
    }
    const shown = v.shows(e);
    const y = a.y + 22;
    ui.small(a.x, y, 62, 22, if (shown) "BACK" else "LOOK", style.cv, shown, .{ .version = .{ .act = .look } });
    ui.small(a.x + 68, y, 74, 22, "RESTORE", style.bright, false, .{ .version = .{ .act = .restore } });
    if (e.kind != .file) {
        ui.small(a.x + 148, y, 54, 22, "NAME", style.dim, false, .{ .version = .rename });
        ui.small(a.x + 208, y, 58, 22, "TRASH", style.dim, false, .{ .version = .trash });
    }
    const area = Area{ .x = a.x, .y = y + 30, .w = a.w, .h = a.y + a.h - y - 30 };
    g.text(.small, area.x, area.y, style.dim, "SINCE THEN");
    const task = x.since orelse return;
    // It can still be that of the one before.
    if (!std.mem.eql(u8, std.fs.path.basename(task.old), e.file)) return;
    const begin = area.x + 72;
    if (task.trouble) |trouble| return g.text(.small, begin, area.y, style.red, style.fit(Project.explain(trouble), style.small(area.w - 72)));
    const r = &task.report;
    g.text(.small, begin, area.y, style.bright, style.fit(if (r.lines.len == 0) "nothing has changed" else r.brief, style.small(area.w - 72)));
    const room = drawClips(g, .{ .x = area.x, .y = area.y + 20, .w = area.w, .h = area.h - 20 }, r);
    drawLines(ui, .{ .x = area.x, .y = area.y + 20, .w = area.w - room, .h = area.h - 20 }, r);
    _ = s;
}
/// A small picture of the grid as it was then. What is the same now is dim, what
/// is not is bright, and what came later is only a frame. Returns how wide it is.
fn drawClips(g: *Screen, a: Area, r: *const Compare.Report) i32 {
    const n: i32 = @intCast(r.columns.len);
    if (n == 0) return 0;
    const w = std.math.clamp(@divTrunc(@min(180, @divTrunc(a.w * 2, 5)), n), 6, 16);
    const h = std.math.clamp(@divTrunc(a.h - 6, Session.scenes), 6, 9);
    var x = a.x + a.w - n * w;
    for (r.columns) |*c| {
        const color = style.tracks[c.number % style.tracks.len];
        const dark = Screen.mix(style.deep, color, 3, 8);
        if (c.fate == .new) g.frame(x, a.y, w - 1, 4, dark) else g.rect(x, a.y, w - 1, 4, if (c.fate == .same) dark else color);
        for (c.clips, 0..) |fate, scene| {
            const y = a.y + 6 + @as(i32, @intCast(scene)) * h;
            switch (fate) {
                .none => g.rect(x, y, w - 1, h - 1, style.panel),
                .same => g.rect(x, y, w - 1, h - 1, dark),
                .changed, .gone => g.rect(x, y, w - 1, h - 1, color),
                .new => g.frame(x, y, w - 1, h - 1, color),
            }
        }
        x += w;
    }
    return n * w + 12;
}
/// As many whole words as there is room for.
fn some(text: []const u8, room: usize) []const u8 {
    const part = style.fit(text, room);
    if (part.len == text.len) return part;
    const end = std.mem.findScalarLast(u8, part, ' ') orelse return part;
    return if (end > 0) part[0..end] else part;
}
fn drawLines(ui: *Ui, a: Area, r: *const Compare.Report) void {
    const g = &ui.screen;
    const x = &ui.past;
    const step = 15;
    const inset = 12;
    x.down = std.math.clamp(x.down, 0, @max(0, x.tall - a.h));
    ui.within(a);
    defer ui.whole();
    var y = a.y - x.down;
    var before: []const u8 = "";
    for (r.lines) |*l| {
        var from: i32 = inset;
        // The name of a track stands only in front of its first line.
        if (l.name.len > 0 and !std.mem.eql(u8, before, l.name)) {
            const name = style.fit(l.name, 14);
            g.text(.small, a.x, y, if (l.number) |n| style.tracks[n % style.tracks.len] else style.bright, name);
            from = Screen.measure(.small, name, 0) + 9;
        } else if (l.name.len == 0) from = 0;
        before = l.name;
        var rest = l.text;
        while (rest.len > 0) {
            const part = some(rest, @max(1, style.small(a.w - 8 - from)));
            g.text(.small, a.x + from, y, style.dim, part);
            rest = std.mem.trimStart(u8, rest[part.len..], " ");
            from = 2 * inset;
            y += step;
        }
    }
    x.tall = y + x.down - a.y;
    bar(g, a, x.down, x.tall);
}

/// Says that this is not the song, and leads back to it.
pub fn banner(ui: *Ui, a: Area) void {
    const g = &ui.screen;
    g.rect(a.x, a.y, a.w, a.h, Screen.mix(style.panel, style.cv, 1, 5));
    g.rect(a.x, a.y + a.h - 1, a.w, 1, style.cv);
    var buf: [40]u8 = undefined;
    var more: [160]u8 = undefined;
    const name = style.print(&more, "This is {s}", .{shownName(ui, &buf) orelse return});
    g.text(.body, a.x + 12, a.y + 8, style.cv, name);
    const x = a.x + 12 + Screen.measure(.body, name, 0) + 16;
    const right = a.x + a.w - 8;
    g.text(.small, x, a.y + 9, style.bright, style.fit("The song waits. Look around, change and play what you like: the song stays as it is.", style.small(right - 212 - x)));
    ui.small(right - 204, a.y + 4, 74, 21, "RESTORE", style.bright, false, .{ .version = .settle });
    ui.small(right - 124, a.y + 4, 124, 21, "BACK TO THE SONG", style.cv, true, .{ .version = .back });
}
/// What the keys do here.
pub fn hint(ui: *const Ui) []const u8 {
    return switch (ui.typing) {
        .draft => "Return keeps what is here now under this name. Without a name it gets a number.",
        .version => "Return gives it this name. A version with a name stays until somebody throws it out.",
        else => if (ui.past.steps) "Up and down go one step forward or back. Esc shows the versions." else if (ui.versions.waiting != null) "Up and down go straight on to the next version. Return brings the song back, and U makes this version the song." else "Up and down choose a version. Return looks at it and comes back, U restores it, Delete throws it out. Bright clips are different now.",
    };
}
