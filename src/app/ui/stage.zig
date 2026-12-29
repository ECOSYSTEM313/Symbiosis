//! The words in large letters over the whole window, for whoever stands at a microphone
//! or on a stage. Those that are on notes follow the song, syllable by syllable. Without
//! any, the text is there to be read, and the arrows turn it.
const std = @import("std");
const words = @import("words");
const theory = @import("theory");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Sung = @import("../sung.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const Area = style.Area;
const Stage = @This();

/// A letter and a row, in points.
const letter = 16;
const row_h = 42;
const head_h = 30;

on: bool = false,
all: ?Sung = null,
/// Whether it is about the timeline, and what the song was like when it was asked.
whole: bool = false,
/// The detached display keeps its grid source even when the editor moves.
pinned: ?u32 = null,
seen: [3]u64 = @splat(0),
/// The line that is meant while nothing plays.
at: usize = 0,
turned: i32 = 0,
says: [160]u8 = undefined,

pub const Press = enum { close };

pub fn deinit(t: *Stage) void {
    if (t.all) |*x| x.deinit();
    t.all = null;
}
pub fn open(t: *Stage, ui: *Ui, s: *Session) void {
    if (ui.navigationBlocked()) return;
    if (!s.lyrics.on() and !fresh(ui, s)) {
        ui.status = "There are no words yet. LYRICS is where they are written.";
        return;
    }
    t.on = true;
    t.at = 0;
    ui.finish(s, true);
    ui.empty(s);
    _ = fresh(ui, s);
}
pub fn close(ui: *Ui) void {
    ui.stage.on = false;
    ui.stage.deinit();
    ui.stage.seen = @splat(0);
}
/// Project resets can always close Stage. Leaving it during a performance
/// requires unlocking in the header or using the view-lock shortcut.
pub fn dismiss(ui: *Ui) void {
    if (!ui.navigationBlocked()) close(ui);
}
pub fn command(ui: *Ui, s: *Session, what: Ui.Command) bool {
    if (what == .view_lock) {
        Ui.Workspace.toggle(ui, s);
        return true;
    }
    if (what == .undo or what == .redo) return false;
    if (ui.navigationBlocked()) return true;
    close(ui);
    return false;
}
/// Asks the song again if it has changed. False if nobody sings.
fn fresh(ui: *Ui, s: *const Session) bool {
    const t = &ui.stage;
    const whole = s.time.front or ui.set_list.on;
    const now = [3]u64{ s.history.count + 1, s.history.now, if (whole) 0 else if (s.opened()) |c| c.id() else 0 };
    if (!std.mem.eql(u64, &now, &t.seen) or t.whole != whole) {
        t.deinit();
        t.seen = now;
        t.whole = whole;
        t.all = Sung.gather(s.engine.alloc, s, &ui.work, t.whole) catch null;
    }
    return if (t.all) |*x| x.items.len > 0 else false;
}
/// Where the song is, in the ticks of the words.
fn place(t: *const Stage, s: *const Session) ?f64 {
    if (t.whole) return s.engine.place();
    const at = s.where() orelse return null;
    const c = &(s.slot() orelse return null).clip;
    return @mod(@max(0, at), @as(f64, @floatFromInt(c.length())));
}
/// The first item of a line, or the end of all.
fn startOf(all: *const Sung, line: usize) usize {
    var i: usize = 0;
    for (0..line) |_| {
        if (i >= all.items.len) break;
        i = words.timed.lineEnd(all.items, i);
    }
    return i;
}

/// The stage has all keys. Only what plays goes on to the song.
pub fn key(ui: *Ui, s: *Session, ch: u16) void {
    const t = &ui.stage;
    switch (ch) {
        0x1b => dismiss(ui),
        ' ' => ui.playOrStop(s),
        0xf700, 0xf702, 0xf72c => turn(ui, s, -1),
        0xf701, 0xf703, 0xf72d, '\r' => turn(ui, s, 1),
        0xf729 => {
            t.at = 0;
            turn(ui, s, 0);
        },
        else => {},
    }
}
pub fn wheel(ui: *Ui, s: *Session, dy: i32) void {
    const t = &ui.stage;
    t.turned += dy;
    const by = @divTrunc(t.turned, row_h);
    t.turned -= by * row_h;
    if (by != 0) turn(ui, s, by);
}
/// Goes on to another line. On the timeline, the song goes there as well.
fn turn(ui: *Ui, s: *Session, by: i32) void {
    const t = &ui.stage;
    if (fresh(ui, s)) {
        const all = &t.all.?;
        var lines: usize = 0;
        while (startOf(all, lines) < all.items.len) lines += 1;
        if (t.place(s)) |now| t.at = lineAt(all, now);
        t.at = @intCast(std.math.clamp(@as(i64, @intCast(t.at)) + by, 0, @as(i64, @intCast(lines -| 1))));
        if (t.whole) Session.Timeline.go(s, all.ticks[startOf(all, t.at)][0]);
    } else t.at = @intCast(std.math.clamp(@as(i64, @intCast(t.at)) + by, 0, 100_000));
}
/// The line that is sung at a tick, or the next one if none is.
fn lineAt(all: *const Sung, now: f64) usize {
    var i: usize = 0;
    var line: usize = 0;
    while (i < all.items.len) : (line += 1) {
        const end = words.timed.lineEnd(all.items, i);
        if (end == all.items.len or now < @as(f64, @floatFromInt(all.ticks[end - 1][1]))) return line;
        i = end;
    }
    return line -| 1;
}

pub fn panel(ui: *Ui, s: *const Session, tick: i64, a: Area) void {
    const g = &ui.screen;
    g.within(a.x, a.y, a.w, a.h);
    defer g.whole();
    if (fresh(ui, s)) drawSong(ui, @floatFromInt(tick), a) else if (s.lyrics.on()) drawText(ui, s, a) else g.center(.body, a.x + @divTrunc(a.w, 2), a.y + @divTrunc(a.h, 2), style.dim, "Add lyrics or words on notes to follow along here.", 0);
}
pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const t = &ui.stage;
    g.rect(0, 0, g.w, g.h, 0x07080c);
    const sings = fresh(ui, s);
    const a = Area{ .x = 24, .y = head_h, .w = g.w - 48, .h = g.h - head_h - 8 };
    if (sings) drawSong(ui, t.place(s), a) else drawText(ui, s, a);
    g.rect(0, 0, g.w, head_h, 0x07080c);
    const name = if (ui.exports.song.len > 0) ui.exports.song else "Untitled";
    g.text(.body, 24, 8, style.dim, style.fit(style.print(&t.says, "{s}{s}{s}", .{ name, if (sings) " · " else "", if (sings) t.all.?.name else "" }), style.body(g.w - 454)));
    if (!ui.cvOff(g.w - 240, 6)) g.text(.small, g.w - 406, 9, style.off, if (ui.view_locked) "Space plays · arrows turn" else "Space plays · arrows turn · Esc leaves");
    ui.small(g.w - 144, 6, 62, 18, if (ui.view_locked) "LOCKED" else "LOCK", style.cv, ui.view_locked, .view_lock);
    ui.small(g.w - 74, 6, 50, 18, "CLOSE", if (ui.view_locked) style.off else style.dim, false, .{ .stage = .close });
}
fn width(str: []const u8) i32 {
    return Screen.measure(.stage, str, 0);
}
/// Draws one line of the song over as many rows as it needs. What is sung already has
/// its color. Says how many rows there are.
fn drawLine(g: *Screen, all: *const Sung, from: usize, to: usize, a: Area, y: i32, ink: u32, lit: u32, now: ?f64) i32 {
    var i = from;
    var rows: i32 = 0;
    while (i < to) {
        // As many words as fit, and at least one.
        var end = i;
        var wide: i32 = 0;
        while (end < to) {
            var stop = end;
            var w: i32 = 0;
            while (stop < to) {
                w += width(all.items[stop].text);
                stop += 1;
                if (!all.items[stop - 1].more) break;
            }
            if (end > i and wide + letter + w > a.w) break;
            wide += w + @as(i32, if (end > i) letter else 0);
            end = stop;
        }
        var x = a.x + @max(0, @divTrunc(a.w - wide, 2));
        const at = y + rows * row_h;
        if (at + row_h > a.y + a.h) break;
        for (all.items[i..end], all.ticks[i..end]) |*q, tick| {
            const w = width(q.text);
            g.text(.stage, x, at, ink, q.text);
            if (now) |z| {
                const start: f64 = @floatFromInt(tick[0]);
                const long: f64 = @floatFromInt(@max(1, tick[1] - tick[0]));
                const part = std.math.clamp((z - start) / long, 0, 1);
                if (part > 0) {
                    // A short word is lit at once, and a long one is filled.
                    const shown: i32 = if (long < 480) w else @intFromFloat(@round(@as(f64, @floatFromInt(w)) * @max(part, 0.2)));
                    const outer = g.window;
                    g.within(x, at, shown, row_h);
                    g.text(.stage, x, at, lit, q.text);
                    g.window = outer;
                }
            }
            x += w + @as(i32, if (q.more) 0 else letter);
        }
        i = end;
        rows += 1;
    }
    return @max(1, rows);
}
pub fn drawSong(ui: *Ui, now: ?f64, a: Area) void {
    const g = &ui.screen;
    const t = &ui.stage;
    const all = &t.all.?;
    if (now) |x| t.at = lineAt(all, x);
    var i = startOf(all, t.at);
    if (i >= all.items.len) {
        t.at = 0;
        i = 0;
    }
    var y = a.y + @divTrunc(a.h, 3);
    if (t.at > 0) {
        const last = startOf(all, t.at - 1);
        var previous = a;
        previous.h = y - a.y - 14;
        _ = drawLine(g, all, last, i, previous, y - row_h - 14, 0x2a2f3d, 0, null);
    }
    // Before somebody has to begin, the beats are counted.
    if (now) |x| {
        const wait = (@as(f64, @floatFromInt(all.ticks[i][0])) - x) / theory.write.beat;
        const pause = if (i == 0) wait else @as(f64, @floatFromInt(all.ticks[i][0] - all.ticks[i - 1][1])) / theory.write.beat;
        if (wait > 0 and wait <= 4 and pause >= 3) {
            const n: i32 = @intFromFloat(@ceil(wait));
            for (0..@intCast(n)) |k| g.disc(@floatFromInt(g.w + (@as(i32, @intCast(2 * k)) - n + 1) * 26), @floatFromInt((y - 24) * 2), 10, style.cv, 1);
        }
    }
    var first = true;
    while (i < all.items.len and y < a.y + a.h) {
        const end = words.timed.lineEnd(all.items, i);
        const rows = drawLine(g, all, i, end, a, y, if (first) style.bright else 0x596074, style.teal, if (first) now else null);
        y += rows * row_h + 14;
        first = false;
        i = end;
    }
}
/// Only the text, a line at a time. A part that comes again is there again.
pub fn drawText(ui: *Ui, s: *const Session, a: Area) void {
    const g = &ui.screen;
    const t = &ui.stage;
    const sh = Ui.Verse.known(ui, s) orelse return;
    var many: usize = 0;
    for (sh.sections) |*x| {
        const own = sh.meant(x);
        for (sh.lines[own.lines[0]..own.lines[1]]) |*l| many += @intFromBool(l.what == .sung);
    }
    t.at = @min(t.at, many -| 1);
    var n: usize = 0;
    var y = a.y + 30;
    for (sh.sections) |*x| {
        const own = sh.meant(x);
        var first = true;
        for (sh.lines[own.lines[0]..own.lines[1]]) |*l| {
            if (l.what != .sung) continue;
            defer n += 1;
            if (n < t.at) continue;
            if (y > a.y + a.h) return;
            if (first and x.name.from < x.name.to) {
                y += 12;
                g.center(.value, a.x + @divTrunc(a.w, 2), y + 12, style.lanes[1], x.name.of(sh.text), 2);
                y += 30;
            }
            first = false;
            // Words that do not fit go to the next row.
            var rest = std.mem.trim(u8, l.text.of(sh.text), " \t\r");
            while (rest.len > 0) {
                var part = style.fit(rest, @intCast(@max(8, @divTrunc(a.w, letter))));
                if (part.len < rest.len) if (std.mem.findScalarLast(u8, part, ' ')) |k| if (k > 0) {
                    part = part[0..k];
                };
                g.text(.stage, a.x + @divTrunc(a.w - width(part), 2), y, if (n == t.at) style.bright else 0x9aa1b5, part);
                y += row_h;
                rest = std.mem.trimStart(u8, rest[part.len..], " ");
            }
            y += 8;
        }
    }
}
