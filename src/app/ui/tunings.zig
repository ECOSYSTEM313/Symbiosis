//! How the keys of the song are tuned: a temperament, equal steps, or the files of Scala,
//! the key on which it begins, and the pitch of A. A picture shows what every key sounds
//! like. Synths, pianos, tuned percussion and sequencers go by it. Drums keep their pitch.
const std = @import("std");
const Tuning = @import("theory").Tuning;
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Mts = @import("../../rack/mts.zig");
const Screen = @import("../screen.zig");
const Tools = @import("tools.zig");
const notes = @import("notes.zig");
const style = @import("style.zig");
const Area = style.Area;
const State = @This();

/// The first key in sight.
from: i32 = 36,
turned: i32 = 0,
/// So many pictures, for the plug-ins are not asked in each of them.
passed: u8 = 0,
words: [200]u8 = undefined,

pub const Press = union(enum) {
    /// Every key as usual.
    none,
    known: Tuning.Known,
    equal: u16,
    more: i32,
    root: i32,
    hertz: i32,
    usual,
    scale,
    keys,
    straight,
    key: u7,
    page: i32,
    /// Whoever leads the plug-ins is sent away.
    reset,
};
/// Files that belong here.
pub const File = enum { scl, kbm };
pub fn kindOf(path: []const u8) ?File {
    const end = std.fs.path.extension(path);
    return if (std.ascii.eqlIgnoreCase(end, ".scl")) .scl else if (std.ascii.eqlIgnoreCase(end, ".kbm")) .kbm else null;
}

pub fn inSight(ui: *const Ui) bool {
    return ui.low and ui.tab == .tuning;
}
/// Again and again. The plug-ins do not need it more often than ten times a second.
pub fn tick(ui: *Ui, s: *Session) bool {
    ui.tunings.passed +%= 1;
    if (ui.tunings.passed % 3 != 0) return false;
    return s.attune(inSight(ui));
}
fn told(s: *Session) void {
    Session.Timeline.tell(s);
    _ = s.attune(true);
}
pub fn press(ui: *Ui, s: *Session, what: Press) void {
    const t = &s.tuning;
    switch (what) {
        .none => t.* = .{ .key = t.key, .hz = t.hz },
        .usual => {
            t.key = 69;
            t.hz = 440;
        },
        .known => |k| t.choose(k),
        .equal => |n| equal(t, n),
        .more => |by| equal(t, @intCast(std.math.clamp(@as(i32, if (t.count == 0) 12 else t.count) + by, 1, 99))),
        .root => |by| {
            // Around middle C, unless a file has put it elsewhere.
            const low: i32 = @divFloor(@as(i32, t.middle), 12) * 12;
            t.middle = @intCast(@min(127, low + @mod(@as(i32, t.middle) - low + by, 12)));
        },
        .hertz => |by| {
            const step: f64 = if (ui.fine) 0.1 else 1;
            const next = @round((t.hz + step * @as(f64, @floatFromInt(by))) * 10) / 10;
            t.hz = if (t.key == 69) std.math.clamp(next, Tuning.lowest, Tuning.highest) else std.math.clamp(next, 8, 12000);
        },
        .straight => t.straight(),
        .scale => return want(ui, .scl),
        .keys => return want(ui, .kbm),
        .key => |k| {
            var buf: [96]u8 = undefined;
            ui.trial.play(s, &.{k}, 90);
            ui.status = style.print(&ui.tunings.words, "{s}", .{says(s, k, &buf)});
            return;
        },
        .page => |by| {
            ui.tunings.from = std.math.clamp(ui.tunings.from + by * 12, 0, 116);
            return;
        },
        .reset => {
            Mts.reset();
            ui.status = "Whoever led the plug-ins before does not any more.";
        },
    }
    told(s);
}
fn want(ui: *Ui, file: File) void {
    ui.wants = .{ .tuning = file };
}
fn equal(t: *Tuning, n: u16) void {
    var buf: [32]u8 = undefined;
    t.equal(n, 1200);
    t.call(style.print(&buf, "{d} equal step{s}", .{ n, if (n == 1) "" else "s" }));
}
/// A file from the browser, the Finder or the panel.
pub fn open(ui: *Ui, s: *Session, path: []const u8) !void {
    const io = ui.io orelse return;
    const alloc = s.engine.alloc;
    const text = std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .limited(1 << 20)) catch |e| return if (e == error.StreamTooLong) error.NoTuning else e;
    defer alloc.free(text);
    switch (kindOf(path) orelse return error.NoTuning) {
        .scl => {
            try s.tuning.scale(text);
            ui.status = style.print(&ui.tunings.words, "{s}, {d} notes.", .{ s.tuning.name(), s.tuning.count });
        },
        .kbm => {
            try s.tuning.keyboard(text);
            var buf: [16]u8 = undefined;
            ui.status = style.print(&ui.tunings.words, "The scale begins on {s}, and {d} keys have a map.", .{ nameOf(s.tuning.middle, &buf), s.tuning.mapped });
        },
    }
    ui.low = true;
    ui.tab = .tuning;
    told(s);
}
pub fn wheel(ui: *Ui, dx: i32, dy: i32) void {
    const t = &ui.tunings;
    t.turned += if (@abs(dx) > @abs(dy)) dx else dy;
    const by = @divTrunc(t.turned, 24);
    t.turned -= by * 24;
    t.from = std.math.clamp(t.from + by, 0, 116);
}
pub fn hint(ui: *const Ui) []const u8 {
    _ = ui;
    return "Synths, pianos, tuned percussion and sequencers follow this. Drums and Wolf 16 keep their pitch. Click a key to hear it. Shift turns A by a tenth.";
}

fn nameOf(k: i32, buf: []u8) []const u8 {
    return style.print(buf, "{s}{d}", .{ notes.names[@intCast(@mod(k, 12))], @divFloor(k, 12) - 1 });
}
/// The usual key nearest to what a key sounds like, and how many cents it is away.
fn near(table: *const Tuning.Table, k: u7) struct { i32, f32 } {
    const at = @as(f32, @floatFromInt(k)) + table.off[k];
    const key = @round(at);
    return .{ @intFromFloat(key), (at - key) * 100 };
}
fn says(s: *const Session, k: u7, buf: []u8) []const u8 {
    const table = Mts.pitches(&s.tuning);
    var a: [16]u8 = undefined;
    var b: [16]u8 = undefined;
    if (!table.plays(k)) return style.print(buf, "{s} has no note in this tuning.", .{nameOf(k, &a)});
    const key, const cents = near(&table, k);
    return style.print(buf, "{s} sounds at {d:.2} Hz, which is {s} {s}{d:.1} cents.", .{ nameOf(k, &a), table.hertz(k), nameOf(key, &b), if (cents < -0.05) "-" else "+", @abs(cents) });
}

fn equip(b: *Tools, s: *const Session) void {
    const t = &s.tuning;
    var buf: [16]u8 = undefined;
    const title = if (t.count == 0) "12 equal steps" else t.name();
    b.add(.{ .group = .clip, .least = 190, .label = b.print("{s}", .{title}), .color = style.bright, .sort = .words });
    b.add(.{ .group = .clip, .least = 74, .label = "USUAL", .color = style.teal, .lit = t.count == 0 and t.mapped == 0, .action = .{ .tuning = .none } });
    b.add(.{ .group = .tools, .least = 30, .label = "←", .action = .{ .tuning = .{ .root = -1 } } });
    b.add(.{ .group = .tools, .least = 92, .label = b.print("BEGINS ON {s}", .{notes.names[t.middle % 12]}), .color = style.bright, .sort = .words });
    b.add(.{ .group = .tools, .least = 30, .label = "→", .action = .{ .tuning = .{ .root = 1 } } });
    b.add(.{ .group = .tools, .least = 30, .label = "←", .action = .{ .tuning = .{ .hertz = -1 } }, .apart = true });
    b.add(.{ .group = .tools, .least = 104, .label = if (t.key == 69) b.print("A {d:.1} Hz", .{t.hz}) else b.print("{s} {d:.1} Hz", .{ nameOf(t.key, &buf), t.hz }), .color = if (t.key == 69 and t.hz == 440) style.bright else style.cv, .action = .{ .tuning = .usual } });
    b.add(.{ .group = .tools, .least = 30, .label = "→", .action = .{ .tuning = .{ .hertz = 1 } } });
    b.add(.{ .group = .length, .least = 96, .label = "LOAD SCALE", .color = style.teal, .action = .{ .tuning = .scale } });
    b.add(.{ .group = .length, .least = 96, .label = "LOAD KEYS", .color = style.teal, .action = .{ .tuning = .keys } });
    b.add(.{ .group = .length, .least = 96, .label = "KEYS IN ROW", .lit = t.mapped == 0, .action = if (t.mapped > 0) .{ .tuning = .straight } else null });
}
const line = 24;
pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const d = ui.areas().detail;
    g.rect(d.x, d.y, d.w, d.h, style.back);
    var b = Tools{};
    equip(&b, s);
    b.place(d.x + 16, d.y + 32, d.w - 32);
    b.draw(ui);
    const top = d.y + 32 + b.rows(d.w - 32) * Tools.row_h;
    const left = d.x + 16;
    const w = d.w - 32;
    const bottom = d.y + d.h - 6;
    // The whole list below it in one column, if there is room.
    const tall = std.math.clamp(bottom - top - 26 - @as(i32, std.enums.values(Tuning.Known).len) * line, 92, 220);
    drawKeys(ui, s, .{ .x = left, .y = top, .w = w, .h = @min(tall, bottom - top) });
    const y = top + tall + 10;
    if (bottom - y < 38) return;
    ui.within(.{ .x = left, .y = y, .w = w, .h = bottom - y });
    defer ui.whole();
    const right = std.math.clamp(@divTrunc(w, 4), 190, 330);
    const middle = std.math.clamp(@divTrunc(w, 4), 184, 260);
    drawKnown(ui, s, .{ .x = left, .y = y, .w = w - right - middle - 32, .h = bottom - y });
    drawEqual(ui, s, .{ .x = left + w - right - middle - 16, .y = y, .w = middle, .h = bottom - y });
    drawPlugs(ui, s, .{ .x = left + w - right, .y = y, .w = right, .h = bottom - y });
}
/// Every key with the pitch that it has, and how far that is from the nearest usual one.
fn drawKeys(ui: *Ui, s: *const Session, f: Area) void {
    const g = &ui.screen;
    const t = &s.tuning;
    const table = Mts.pitches(t);
    const n = std.math.clamp(@divTrunc(f.w - 52, 27), 12, 128);
    const each = @divTrunc(f.w - 52, n);
    ui.tunings.from = std.math.clamp(ui.tunings.from, 0, 128 - n);
    ui.small(f.x, f.y, 22, f.h, "←", style.dim, false, .{ .tuning = .{ .page = -1 } });
    ui.small(f.x + f.w - 22, f.y, 22, f.h, "→", style.dim, false, .{ .tuning = .{ .page = 1 } });
    const x0 = f.x + 26;
    g.rect(x0, f.y, n * each, f.h, style.deep);
    // Between the names of the keys above and what they sound like below.
    const bars = Area{ .x = x0, .y = f.y + 17, .w = n * each, .h = f.h - 47 };
    const mid = bars.y + @divTrunc(bars.h, 2);
    var i: i32 = 0;
    while (i < n) : (i += 1) {
        const k: u7 = @intCast(ui.tunings.from + i);
        const x = x0 + i * each;
        const black = switch (k % 12) {
            1, 3, 6, 8, 10 => true,
            else => false,
        };
        const root = k % 12 == t.middle % 12;
        const plays = table.plays(k);
        if (!black) g.rect(x, f.y, each - 1, f.h, style.panel);
        if (root) g.rect(x, f.y, each - 1, 2, style.cv);
        var buf: [16]u8 = undefined;
        g.center(.small, x + @divTrunc(each, 2), f.y + 9, if (k == t.key) style.cv else if (root) style.bright else style.dim, style.fit(nameOf(k, &buf), style.small(each)), 0);
        ui.hit(x, f.y, each, f.h, .{ .tuning = .{ .key = k } });
        if (!plays) {
            g.center(.small, x + @divTrunc(each, 2), mid, style.off, "x", 0);
            continue;
        }
        const key, const cents = near(&table, k);
        const at: i32 = @intFromFloat(@round(cents / 50 * @as(f32, @floatFromInt(@divTrunc(bars.h, 2)))));
        const color = if (@abs(cents) < 0.05) style.dim else if (cents > 0) style.audio else style.lanes[1];
        const wide = @max(3, each - 9);
        const bx = x + @divTrunc(each - 1 - wide, 2);
        if (at == 0) g.rect(bx, mid, wide, 1, color) else g.rect(bx, mid - @max(0, at), wide, @max(1, @as(i32, @intCast(@abs(at)))), Screen.mix(style.panel, color, 5, 8));
        g.rect(bx, mid - at, wide, 1, if (at == 0) color else style.bright);
        g.center(.small, x + @divTrunc(each, 2), f.y + f.h - 22, if (key == k) style.dim else style.bright, style.fit(nameOf(key, &buf), style.small(each)), 0);
        const rounded: i32 = @intFromFloat(@round(cents));
        g.center(.small, x + @divTrunc(each, 2), f.y + f.h - 9, color, if (rounded == 0) "0" else style.print(&buf, "{s}{d}", .{ if (rounded > 0) "+" else "-", @abs(rounded) }), 0);
    }
}
fn drawKnown(ui: *Ui, s: *const Session, a: Area) void {
    const g = &ui.screen;
    g.text(.small, a.x, a.y, style.dim, "TEMPERAMENTS AND SCALES");
    const list = std.enums.values(Tuning.Known);
    const n: i32 = @intCast(list.len);
    const fits = @max(1, @divTrunc(a.h - 15, line));
    const columns = @max(1, @divTrunc(n + fits - 1, fits));
    const w = @divTrunc(a.w, columns);
    const title_w = @min(w - 6, 184);
    for (list, 0..) |k, i| {
        const x = a.x + @divTrunc(@as(i32, @intCast(i)), fits) * w;
        const y = a.y + 15 + @mod(@as(i32, @intCast(i)), fits) * line;
        var like = s.tuning;
        like.choose(k);
        ui.small(x, y, title_w, line - 3, k.title(), style.teal, like.same(&s.tuning), .{ .tuning = .{ .known = k } });
        if (w - title_w > 80) g.text(.small, x + title_w + 8, y + 5, style.dim, style.fit(k.about(), style.small(w - title_w - 16)));
    }
}
const divisions = [_]u16{ 5, 7, 10, 14, 15, 16, 17, 19, 22, 24, 31, 36, 41, 43, 53, 72 };
fn drawEqual(ui: *Ui, s: *const Session, a: Area) void {
    const g = &ui.screen;
    const t = &s.tuning;
    const now: u16 = blk: {
        if (t.count == 0) break :blk 12;
        var x = t.*;
        equal(&x, t.count);
        break :blk if (std.meta.eql(x.steps, t.steps)) t.count else 0;
    };
    g.text(.small, a.x, a.y, style.dim, "EQUAL STEPS IN AN OCTAVE");
    var buf: [24]u8 = undefined;
    const h = line - 3;
    ui.small(a.x, a.y + 15, 28, h, "-", style.dim, false, .{ .tuning = .{ .more = -1 } });
    g.center(.body, a.x + @divTrunc(a.w, 2), a.y + 25, if (now > 0) style.bright else style.off, if (now > 0) style.print(&buf, "{d}   {d:.1} cents", .{ now, 1200 / @as(f64, @floatFromInt(now)) }) else "Not equal", 0);
    ui.small(a.x + a.w - 28, a.y + 15, 28, h, "+", style.dim, false, .{ .tuning = .{ .more = 1 } });
    const w = @divTrunc(a.w + 4, 4);
    for (divisions, 0..) |n, i| {
        const x = a.x + @as(i32, @intCast(i % 4)) * w;
        const y = a.y + 15 + line + @as(i32, @intCast(i / 4)) * line;
        ui.small(x, y, w - 4, h, style.print(&buf, "{d}", .{n}), style.teal, n == now, .{ .tuning = .{ .equal = n } });
    }
}
/// What the plug-ins do, and who tells them.
fn drawPlugs(ui: *Ui, s: *const Session, a: Area) void {
    const g = &ui.screen;
    g.text(.small, a.x, a.y, style.dim, "PLUG-INS THROUGH MTS-ESP");
    var buf: [120]u8 = undefined;
    var short: [64]u8 = undefined;
    const lines: [3][]const u8 = if (!Mts.available) .{ "Not on this system yet.", "", "" } else switch (Mts.state) {
        .asleep, .alone => .{ "Nobody leads.", "Choose a tuning, and plug-ins", "with MTS-ESP follow it." },
        .missing => .{ "The library for this", "is not in the app.", "" },
        .leading => .{ "This song leads.", style.print(&buf, "{d} plug-in{s} or program{s}", .{ Mts.listeners, if (Mts.listeners == 1) "" else "s", if (Mts.listeners == 1) "" else "s" }), if (Mts.listeners == 1) "follows it." else "follow it." },
        .following => .{ style.print(&buf, "{s} leads.", .{style.brief(&short, if (Mts.name().len > 0) Mts.name() else "Another program", 22)}), "The song follows it, until", "it has its own tuning." },
        .apart => .{ "Another program leads", "the plug-ins. This song keeps", "its own tuning." },
    };
    const lit = Mts.state == .leading or Mts.state == .following;
    for (lines, 0..) |text, i| g.text(.body, a.x, a.y + 17 + @as(i32, @intCast(i)) * 18, if (i == 0) (if (lit) style.teal else style.bright) else style.dim, style.fit(text, style.body(a.w)));
    if (Mts.resettable()) ui.small(a.x, a.y + 76, 108, line - 3, if (Mts.state == .apart) "TAKE OVER" else "STOP THAT", style.cv, false, .{ .tuning = .reset });
    _ = s;
}
