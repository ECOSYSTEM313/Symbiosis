//! The export: what is played into files and how, how far that has come, and the
//! files that were made. They can be heard here and dragged back onto a track.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Outlets = @import("../outlets.zig");
const Bounce = @import("../bounce.zig");
const Screen = @import("../screen.zig");
const Track = @import("../../rack/track.zig");
const Label = @import("../../rack/label.zig");
const File = @import("files.zig").File;
const style = @import("style.zig");
const panel = @import("panel.zig");
const grid = @import("grid.zig");
const Options = Bounce.Options;
const Id = Options.Id;
const Area = style.Area;
const Exports = @This();

/// The choices, as they stand below each other.
const columns = [_][3]?Id{
    .{ .what, .from, .to },
    .{ .bars, .tail, .level },
    .{ .files, .stems, .tags },
    .{ .format, .bits, .rate },
    .{ .dither, .fade_in, .fade_out },
};
const top = 33;
const step = 104;
const line = 17;
/// Longer lists forget their oldest files.
const most = 100;
/// The longest path that is taken.
const longest = 1024;
/// What is said until a recording has begun: while the song plays, and while it
/// stands still.
const soon = [_][]const u8{ "The recording begins with the next bar.", "The recording begins with the song: press Space, or launch a clip." };

const Kept = struct { file: File, seconds: f64, loudness: f32, above: f32, cut: bool };
/// What the picture of an export was made with. It goes once that has changed.
const Known = struct { how: Options, parts: [Session.scenes]Bounce.Part = undefined, count: usize = 0 };

/// Under way.
job: ?*Bounce = null,
/// Where the files go, and the name of the project without its ending. Both
/// belong to the window.
folder: []const u8 = "",
song: []const u8 = "",
/// The choice that the arrow keys turn.
chosen: Id = .what,
/// The newest ones first.
made: std.ArrayList(*Kept) = .empty,
/// How far the list is scrolled.
under: i32 = 0,
wave: [Bounce.Outline.room]u8 = undefined,
/// How many columns of it there are, and what they show.
wide: usize = 0,
known: ?Known = null,
/// What was drawn last.
seen: u64 = 0,
/// The files are there, or why they are not.
words: [240]u8 = undefined,

/// Before the session goes. What is under way ends, and a performance is kept.
pub fn deinit(x: *Exports, alloc: std.mem.Allocator) void {
    if (x.job) |j| {
        if (j.live()) j.settle();
        j.destroy();
    }
    for (x.made.items) |k| drop(alloc, k);
    x.made.deinit(alloc);
    x.* = .{};
}
fn drop(alloc: std.mem.Allocator, k: *Kept) void {
    alloc.free(k.file.path);
    alloc.free(k.file.name);
    alloc.destroy(k);
}

/// Starts, or ends what is under way. A performance ends with the bar, and with
/// the next press at once.
pub fn press(ui: *Ui, s: *Session) void {
    const j = ui.exports.job orelse return ui.say(begin(ui, s));
    j.stop();
    if (j.live()) ui.status = if (j.wish.load(.monotonic) == .bar) "The recording ends with the bar. Once more ends it now." else "";
}
fn begin(ui: *Ui, s: *Session) !void {
    const x = &ui.exports;
    const io = ui.io orelse return error.NoFolder;
    if (x.folder.len == 0) return error.NoFolder;
    var buf: [longest]u8 = undefined;
    const j = try Bounce.create(io, s.engine.alloc, s, .{ .folder = x.folder, .name = nameOf(ui, s, &buf) });
    errdefer j.destroy();
    try j.start();
    x.job = j;
    x.known = null;
    s.bouncing = true;
    ui.status = if (j.live()) soon[@intFromBool(!s.engine.playing.load(.monotonic))] else if (hears(s)) "Nothing comes in from outside during an export. WHAT: Live records that as well." else if (strays(s)) "Tracks with outputs of their own are not in the master. FILES can give them files of their own." else "";
}
/// Some track goes to outputs of the audio interface, and the master lacks it.
fn strays(s: *const Session) bool {
    return for (0..s.strips.items.len) |i| {
        if (Outlets.goal(s, i) == .pair) break true;
    } else false;
}
/// Something in the rack listens to the audio input, or plays an instrument outside.
fn hears(s: *const Session) bool {
    for (s.patch.cables.items) |c| switch (s.patch.find(c.from).?.kind) {
        .send_return => if (s.patch.find(c.from).?.get(0) != 0) return true,
        .input, .cv_in => return true,
        else => {},
    };
    return for (s.patch.modules.items) |m| {
        if (m.kind == .pigeon and m.state.pigeon.name.len > 0) break true;
        if (m.kind == .courier and m.state.courier.armed()) break true;
    } else false;
}
/// Another project comes, and the tracks go. What was played until now is kept.
pub fn part(ui: *Ui) void {
    const j = ui.exports.job orelse return;
    if (j.live()) j.halt();
}
/// Called again and again. True if there is something new to see.
pub fn tick(ui: *Ui, s: *Session) bool {
    const x = &ui.exports;
    const j = x.job orelse return false;
    j.tend();
    if (j.live() and j.state.load(.monotonic) != .waits) for (soon) |text| if (ui.status.ptr == text.ptr) {
        ui.status = "";
    };
    if (!j.over()) {
        const now = @as(u64, j.share.load(.monotonic)) << 32 | @as(u64, j.outline.count.load(.monotonic)) << 8 | @backingInt(j.state.load(.monotonic));
        defer x.seen = now;
        return x.seen != now;
    }
    x.job = null;
    s.bouncing = false;
    defer j.destroy();
    // It has listened for longer than the files are.
    const fold: f64 = @floatFromInt(j.outline.fold.load(.monotonic));
    const end: usize = if (j.made.items.len > 0) @intFromFloat(@ceil(j.made.items[0].seconds * j.engine.rate / fold)) else 0;
    x.wide = @min(j.outline.count.load(.monotonic), end);
    for (x.wave[0..x.wide], j.outline.columns[0..x.wide]) |*to, *from| to.* = from.load(.monotonic);
    x.file(ui, s, j) catch |e| ui.say(e);
    if (j.state.load(.monotonic) == .cancelled) ui.status = if (j.live()) "Nothing was recorded." else "The export has ended early. Nothing was written.";
    if (j.trouble) |e| ui.say(e);
    return true;
}
/// Puts what was made into the list.
fn file(x: *Exports, ui: *Ui, s: *const Session, j: *const Bounce) !void {
    const n = j.made.items.len;
    if (n == 0) return;
    const alloc = s.engine.alloc;
    // Nothing that the mouse holds may go.
    if (ui.drag == .carry and ui.drag.carry.what == .pick) ui.drag = .none;
    if (ui.browser.picked) |p| if (p == .file) {
        ui.browser.picked = null;
    };
    try x.made.ensureUnusedCapacity(alloc, n);
    var i = n;
    while (i > 0) {
        i -= 1;
        const m = &j.made.items[i];
        const k = try alloc.create(Kept);
        errdefer alloc.destroy(k);
        const path = try alloc.dupe(u8, m.path);
        errdefer alloc.free(path);
        k.* = .{ .file = .{ .path = path, .name = try alloc.dupe(u8, std.fs.path.basename(path)) }, .seconds = m.seconds, .loudness = m.loudness, .above = m.above, .cut = m.peak > 1.00001 and (j.how.bits() != 32 or j.how.format() == .aac) };
        x.made.insertAssumeCapacity(0, k);
    }
    while (x.made.items.len > @max(most, n)) drop(alloc, x.made.pop().?);
    x.under = 0;
    var known = Known{ .how = j.how, .count = j.parts.len };
    @memcpy(known.parts[0..j.parts.len], j.parts);
    x.known = known;
    const first = &x.made.items[0];
    const where = std.fs.path.basename(std.fs.path.dirname(first.*.file.path) orelse "");
    ui.status = if (first.*.cut) "It is louder than the format allows, so its peaks are cut. LEVEL or a limiter helps." else if (j.made.items[0].held) "It is quieter than asked, so that no peak goes over -1 dB. A limiter makes room." else if (n == 1) style.print(&x.words, "{s} is in the folder {s}.", .{ style.fit(first.*.file.name, 60), style.fit(where, 40) }) else style.print(&x.words, "{d} files are in the folder {s}.", .{ n, style.fit(where, 60) });
}

/// What the files are called: as somebody has typed, or after the project and
/// what is in them.
pub fn nameOf(ui: *const Ui, s: *const Session, buf: *[longest]u8) []const u8 {
    const o = &s.bounce;
    if (o.name.len > 0) return o.name.text();
    const song = if (ui.exports.song.len > 0) ui.exports.song else "Untitled";
    var room: [Label.room + 8]u8 = undefined;
    var more: [32]u8 = undefined;
    return switch (o.what()) {
        .playing => song,
        .scenes => if (o.get(.from) == o.get(.to)) style.print(buf, "{s} scene {d}", .{ song, o.get(.from) }) else song,
        .clip => if (s.opened()) |c| style.print(buf, "{s} {s} - {s}", .{ song, s.called(s.open.strip, &room), grid.clipName(c, &more) }) else song,
        .live => style.print(buf, "{s} live", .{song}),
        .timeline => song,
        .loop => style.print(buf, "{s} bar {d} to {d}", .{ song, @divFloor(s.time.loop.from, Track.bar) + 1, @divFloor(s.time.loop.to - 1, Track.bar) + 1 }),
    };
}
/// The next choice that matters, or another value for the chosen one.
pub fn walk(ui: *Ui, s: *Session, right: i32, below: i32) void {
    const x = &ui.exports;
    if (right != 0) turn(ui, s, x.chosen, right);
    if (below == 0) return;
    var all: [std.enums.values(Id).len]Id = undefined;
    var n: usize = 0;
    var now: usize = 0;
    for (columns) |c| for (c) |choice| if (choice) |id| {
        if (id == x.chosen) now = n else if (!s.bounce.matters(id)) continue;
        all[n] = id;
        n += 1;
    };
    x.chosen = all[@intCast(@mod(@as(i32, @intCast(now)) + below, @as(i32, @intCast(n))))];
}
pub fn turn(ui: *Ui, s: *Session, id: Id, by: i32) void {
    ui.exports.chosen = id;
    ui.focus = .bounce;
    if (s.bounce.matters(id)) s.bounce.turn(id, by);
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const d = ui.areas().detail;
    g.rect(d.x, d.y + 25, d.w, d.h - 25, style.deep);
    for (columns, 0..) |c, i| for (c, 0..) |choice, k| if (choice) |id| {
        const x = d.x + 12 + step * @as(i32, @intCast(i));
        const y = d.y + top - 4 + panel.line * @as(i32, @intCast(k));
        drawChoice(ui, s, id, x, y);
    };
    const x = d.x + 24 + step * @as(i32, columns.len);
    const w = d.x + d.w - 14 - x;
    const y = d.y + top;
    var buf: [longest]u8 = undefined;
    const field = w - 52 - 122;
    // What it is called, and where it goes.
    const typing = ui.typing == .bounce;
    const name = if (typing) style.print(&buf, "{s}_", .{ui.text.text()}) else nameOf(ui, s, &buf);
    box(ui, x, y, field, "NAME", name, typing, if (typing or s.bounce.name.len > 0) style.bright else style.dim, .name_files);
    var home: [longest]u8 = undefined;
    box(ui, x, y + 28, field - 52, "FOLDER", if (ui.exports.folder.len > 0) shorten(ui.exports.folder, style.body(field - 52 - 14), &home) else "Choose one", false, if (ui.exports.folder.len > 0) style.bright else style.dim, .export_folder);
    ui.small(x + 52 + field - 46, y + 28, 46, 22, "SHOW", style.dim, false, .reveal);
    drawButton(ui, s, .{ .x = x + w - 112, .y = y, .w = 112, .h = 50 });
    const strip = Area{ .x = x, .y = y + 60, .w = w, .h = 50 };
    drawStrip(ui, s, strip);
    drawFiles(ui, .{ .x = x, .y = strip.y + strip.h + 22, .w = w, .h = d.y + d.h - 4 - strip.y - strip.h - 22 });
}
fn drawChoice(ui: *Ui, s: *const Session, id: Id, x: i32, y: i32) void {
    const o = &s.bounce;
    var buf: [16]u8 = undefined;
    const on = o.matters(id);
    // Live, the audio device has its own rate.
    const word = if (id == .rate and o.what() == .live) style.print(&buf, "{d} kHz", .{s.engine.rate / 1000}) else o.says(id);
    panel.pick(ui, x, y, 2 * panel.unit, Options.about(id).name, word, if (on) style.bright else style.off);
    if (ui.focus == .bounce and ui.exports.chosen == id) ui.screen.frame(x + 4, y + 17, 2 * panel.unit - 8, 22, style.audio);
    if (on) for ([_]i32{ -1, 1 }, [_]i32{ x, x + panel.unit }) |by, left| ui.hit(left, y, panel.unit, 48, .{ .option = .{ .id = id, .by = by } });
}
/// A name with a line of text that can be clicked.
fn box(ui: *Ui, x: i32, y: i32, w: i32, name: []const u8, text: []const u8, lit: bool, ink: u32, action: Ui.Action) void {
    const g = &ui.screen;
    g.text(.small, x, y + 5, style.dim, name);
    g.rect(x + 52, y, w, 22, style.back);
    g.frame(x + 52, y, w, 22, if (lit) style.audio else style.edge);
    const room = style.body(w - 14);
    // While somebody types, the end is what counts.
    const long = std.unicode.utf8CountCodepoints(text) catch text.len;
    const from = if (lit and long > room) text[style.fit(text, long - room).len..] else text;
    g.text(.body, x + 59, y + 4, ink, style.fit(from, room));
    ui.hit(x + 52, y, w, 22, action);
}
/// The end of a path, if there is not enough room for all of it.
fn shorten(path: []const u8, room: usize, buf: *[longest]u8) []const u8 {
    if (path.len <= room) return path;
    var from = path.len - @min(path.len, room -| 2);
    while (from < path.len and path[from] != '/') from += 1;
    // The last name alone is too long.
    if (from == path.len) return std.fs.path.basename(path);
    return style.print(buf, "..{s}", .{path[from..]});
}
fn drawButton(ui: *Ui, s: *const Session, a: Area) void {
    const g = &ui.screen;
    const records = s.bounce.what() == .live;
    const j = ui.exports.job orelse {
        ui.plate(a.x, a.y, a.w, a.h, .value, if (records) "● RECORD" else "EXPORT", if (records) style.red else style.audio, false, .bounce);
        return;
    };
    const state = j.state.load(.monotonic);
    if (!j.live()) {
        ui.plate(a.x, a.y, a.w, a.h, .value, "CANCEL", style.audio, false, .bounce);
        const share: i32 = @intCast(j.share.load(.monotonic));
        g.tint(a.x + 1, a.y + 1, @divTrunc((a.w - 2) * share, 1000), a.h - 2, style.audio, 90);
        return;
    }
    const ends = j.wish.load(.monotonic) != .none;
    ui.plate(a.x, a.y, a.w, a.h, .value, if (state == .writes) "WRITES" else if (state == .waits) "WAITS" else if (ends) "ENDS" else "■ STOP", style.red, state == .plays and (!ends or @mod(ui.beats, 1) < 0.5), .bounce);
}

/// "0:07.3" or "12:40.0".
fn clock(buf: []u8, seconds: f64) []const u8 {
    const tenths: u64 = @intFromFloat(@round(@max(0, seconds) * 10));
    return style.print(buf, "{d}:{d:0>2}.{d}", .{ tenths / 600, tenths / 10 % 60, tenths % 10 });
}
fn peakOf(buf: []u8, v: f32) []const u8 {
    return style.print(buf, "{s}{d:.1} dB", .{ if (v >= 0.05) "+" else "", if (@abs(v) < 0.05) 0 else v });
}
fn drawStrip(ui: *Ui, s: *const Session, a: Area) void {
    const g = &ui.screen;
    const x = &ui.exports;
    g.rect(a.x, a.y, a.w, a.h, style.back);
    defer g.frame(a.x, a.y, a.w, a.h, style.edge);
    const says = a.y + a.h + 4;
    var buf: [160]u8 = undefined;
    var time: [2][24]u8 = undefined;
    if (x.job) |j| {
        const state = j.state.load(.monotonic);
        const count = j.outline.count.load(.acquire);
        // Nobody knows how long a performance will be. It always fits.
        const all = @max(count, if (j.expected) |n| @as(u32, @intCast(n / j.outline.fold.load(.monotonic) + 1)) else Bounce.Outline.room);
        for (0..count) |i| column(g, a, i, all, j.outline.columns[i].load(.monotonic), if (j.live()) style.red else style.audio);
        const share = @as(f64, @floatFromInt(j.share.load(.monotonic))) / 10;
        const words = switch (state) {
            .waits => if (!j.live()) "Begins" else if (s.engine.playing.load(.monotonic)) "Waits for the next bar" else "Waits for the song: press Space, or launch a clip",
            .plays => if (j.live()) style.print(&buf, "Records · {s}{s}", .{ clock(&time[0], j.time()), if (j.outlet.stopped.load(.monotonic) != std.math.maxInt(u64)) " · the end fades" else "" }) else style.print(&buf, "Plays · {d:.0} %", .{share}),
            else => style.print(&buf, "Writes the files · {d:.0} %", .{share}),
        };
        g.text(.small, a.x, says, style.bright, words);
        return;
    }
    var room: [Session.scenes]Bounce.Part = undefined;
    if (s.bounce.what() == .live and !remembers(x, s, &.{})) {
        const bars = s.bounce.get(.bars);
        g.center(.body, a.x + @divTrunc(a.w, 2), a.y + 18, style.bright, "Takes along whatever is played, turned and launched.", 0);
        g.center(.small, a.x + @divTrunc(a.w, 2), a.y + 34, style.dim, if (bars == 0) "It begins with a bar and ends when you say so, or when the song stops." else style.print(&buf, "It begins with a bar and ends after {d} of them.", .{bars}), 0);
        return;
    }
    const parts = Bounce.plan(s, &room, null) catch {
        g.center(.body, a.x + @divTrunc(a.w, 2), a.y + 18, style.bright, "There is nothing to export.", 0);
        g.center(.small, a.x + @divTrunc(a.w, 2), a.y + 34, style.dim, switch (s.bounce.what()) {
            .scenes => "The chosen scenes are empty.",
            .clip => "Open a clip first.",
            .timeline => "The timeline is empty, or all of its tracks are muted.",
            .loop => "Nothing is heard inside of the loop of the timeline.",
            else => "Launch some clips, or choose scenes: WHAT.",
        }, 0);
        return;
    };
    const seconds = Bounce.long(s, parts);
    if (remembers(x, s, parts)) {
        for (0..x.wide) |i| column(g, a, i, x.wide, x.wave[i], style.teal);
    } else drawParts(ui, s, a, parts);
    const how = &s.bounce;
    if (parts.len == 0) return;
    var ticks: i64 = 0;
    for (parts) |p| ticks += p.ticks;
    const bars = @as(f64, @floatFromInt(ticks)) / Track.bar;
    const tail = how.get(.tail);
    const after = if (tail == Options.quiet) " and till it is quiet" else if (tail == Options.loop) " as a loop" else if (tail > 0) style.print(&time[1], " and {d} s", .{tail}) else "";
    g.text(.small, a.x, says, style.dim, style.fit(style.print(&buf, "{d} bar{s} · {s}{s}", .{ bars, if (bars == 1) "" else "s", clock(&time[0], seconds), after }), style.small(a.w)));
}
/// Whether the picture still shows what an export would give now.
fn remembers(x: *const Exports, s: *const Session, parts: []const Bounce.Part) bool {
    const k = if (x.known) |*y| y else return false;
    if (!k.how.same(&s.bounce) or k.count != parts.len) return false;
    for (k.parts[0..k.count], parts) |a, b| if (!std.meta.eql(a, b)) return false;
    return true;
}
fn column(g: *Screen, a: Area, i: usize, all: usize, v: u8, color: u32) void {
    // Two points of the display for each one of the layout.
    const w: i64 = 2 * (a.w - 4);
    const from: i32 = @intCast(@divTrunc(w * @as(i64, @intCast(i)), @as(i64, @intCast(all))));
    const to: i32 = @intCast(@divTrunc(w * @as(i64, @intCast(i + 1)), @as(i64, @intCast(all))));
    const tall = @max(1, @divTrunc(@as(i32, v) * (2 * a.h - 12), 255));
    g.fine(2 * a.x + 4 + from, 2 * a.y + a.h - @divTrunc(tall, 2), @max(1, to - from), tall, color);
}
/// The timeline from mark to mark.
fn sections(s: *const Session, p: Bounce.Part, room: *[most_sections]Section) []const Section {
    room[0] = .{ .ticks = p.ticks };
    var n: usize = 1;
    const from = p.from.?;
    for (s.time.marks.items, 0..) |*m, i| {
        if (m.at < from or m.at >= from + p.ticks) continue;
        if (m.at > from) {
            if (n == room.len) break;
            room[n - 1].ticks -= from + p.ticks - m.at;
            room[n] = .{ .ticks = from + p.ticks - m.at };
            n += 1;
        }
        room[n - 1].mark = i;
    }
    return room[0..n];
}
const most_sections = 1 + Session.Timeline.most_marks;
const Section = struct { ticks: i64, mark: ?usize = null };
/// The parts one after the other, as wide as they are long, and what follows.
fn drawParts(ui: *Ui, s: *const Session, a: Area, parts: []const Bounce.Part) void {
    const g = &ui.screen;
    var pieces: [most_sections]Section = undefined;
    const lined = parts.len == 1 and parts[0].from != null and s.bounce.what() != .clip;
    const count = if (lined) sections(s, parts[0], &pieces).len else blk: {
        for (parts, pieces[0..parts.len]) |p, *x| x.* = .{ .ticks = p.ticks };
        break :blk parts.len;
    };
    var ticks: i64 = 0;
    for (parts) |p| ticks += p.ticks;
    const tail = s.bounce.get(.tail);
    // A little for the tail, so that it can be seen.
    const rest: i32 = if (tail == Options.loop or tail == 0) 0 else 44;
    const w: i64 = a.w - 4 - rest;
    var at: i64 = 0;
    var buf: [48]u8 = undefined;
    for (pieces[0..count], 0..) |p, i| {
        const x0: i32 = a.x + 2 + @as(i32, @intCast(@divTrunc(w * at, ticks)));
        at += p.ticks;
        const x1: i32 = a.x + 2 + @as(i32, @intCast(@divTrunc(w * at, ticks)));
        // Two marks can stand side by side.
        const wide: i32 = @max(1, x1 - x0 - 1);
        const color = style.tracks[i % style.tracks.len];
        g.rect(x0, a.y + 2, wide, a.h - 4, Screen.mix(style.panel, color, 3, 8));
        g.rect(x0, a.y + 2, wide, 3, color);
        const room = style.small(wide - 6);
        const name = if (lined) (if (p.mark) |m| Session.Timeline.markName(s, m, buf[0..8]) else if (count > 1) "" else "Timeline") else switch (s.bounce.what()) {
            .scenes => style.print(&buf, "{s}{d}", .{ if (room >= 8) "Scene " else "", parts[i].scene.? + 1 }),
            .clip => if (s.opened()) |c| grid.clipName(c, buf[0..32]) else "",
            else => "What plays",
        };
        if (room > 0) g.text(.small, x0 + 4, a.y + 9, style.bright, style.fit(name, room));
        var more: [24]u8 = undefined;
        const bars = @as(f64, @floatFromInt(p.ticks)) / Track.bar;
        const says = style.print(&more, "{d}{s}", .{ bars, if (room < 7) "" else if (bars == 1) " bar" else " bars" });
        if (room >= says.len) g.text(.small, x0 + 4, a.y + a.h - 17, style.dim, says);
    }
    if (rest == 0) return;
    // It fades.
    const x0 = 2 * (a.x + a.w - 2 - rest);
    var i: i32 = 0;
    while (i < 2 * rest) : (i += 1) {
        const tall = @divTrunc((2 * a.h - 8) * (2 * rest - i), 2 * rest);
        g.fine(x0 + i, 2 * a.y + a.h - @divTrunc(tall, 2), 1, tall, style.raised);
    }
}
fn drawFiles(ui: *Ui, a: Area) void {
    const g = &ui.screen;
    const x = &ui.exports;
    if (x.made.items.len == 0) {
        g.text(.small, a.x, a.y + 2, style.dim, style.fit("What was exported is listed here. A click plays it, and it can be", style.small(a.w)));
        g.text(.small, a.x, a.y + 2 + line, style.dim, style.fit("dragged onto a track again.", style.small(a.w)));
        return;
    }
    const tall: i32 = @as(i32, @intCast(x.made.items.len)) * line;
    x.under = std.math.clamp(x.under, 0, @max(0, tall - a.h));
    ui.within(a);
    defer ui.whole();
    var y = a.y - x.under;
    for (x.made.items) |k| {
        defer y += line;
        if (y + line <= a.y or y >= a.y + a.h) continue;
        const pick = Ui.Browser.Pick{ .file = &k.file };
        const picked = ui.browser.picked != null and std.meta.eql(ui.browser.picked.?, pick);
        g.rect(a.x, y, a.w - 6, line - 1, if (picked) style.raised else style.panel);
        var buf: [24]u8 = undefined;
        const right = a.x + a.w - 12;
        const loud = peakOf(&buf, k.above);
        g.text(.small, right - Screen.measure(.small, loud, 0), y + 2, if (k.cut) style.red else style.dim, loud);
        const long = clock(&buf, k.seconds);
        g.text(.small, right - 136 - Screen.measure(.small, long, 0), y + 2, style.dim, long);
        // Too short or too quiet for a loudness.
        const mean = if (k.loudness <= -70) "-" else style.print(&buf, "{d:.1} LUFS", .{k.loudness});
        g.text(.small, right - 60 - Screen.measure(.small, mean, 0), y + 2, style.dim, mean);
        g.text(.small, a.x + 6, y + 2, style.bright, style.fit(k.file.name, style.small(a.w - 210)));
        ui.hit(a.x, y, a.w - 6, line, .{ .pick = pick });
    }
    if (tall > a.h) {
        const long = @max(12, @divTrunc(a.h * a.h, tall));
        g.rect(a.x + a.w - 3, a.y + @divTrunc((a.h - long) * x.under, tall - a.h), 3, long, style.edge);
    }
}
/// How far it is, beside the load. Null if there is nothing to say.
pub fn brief(ui: *const Ui, buf: []u8) ?[]const u8 {
    const j = ui.exports.job orelse return null;
    var time: [24]u8 = undefined;
    if (!j.live() or j.state.load(.monotonic) == .writes) return style.print(buf, "export {d} %", .{j.share.load(.monotonic) / 10});
    return if (j.state.load(.monotonic) == .waits) "● waits" else style.print(buf, "● {s}", .{clock(&time, j.time())});
}
