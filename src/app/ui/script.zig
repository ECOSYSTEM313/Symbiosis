//! The text of a Protein while somebody writes it: the cursor, what is marked, what can
//! be taken back, and which words could be meant. What it says is only tried once it
//! rests, and that is the business of `lab.zig`.
const std = @import("std");
const protein = @import("protein");
const Ui = @import("../ui.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const Area = style.Area;
const Program = protein.Program;
const blocks = protein.blocks;
const Alloc = std.mem.Allocator;
const Script = @This();

/// A letter and a line, in points.
const letter = 6;
const line = 15;
/// The numbers of the lines, and the line below that explains.
const gutter = 30;
pub const foot = 18;
/// How somebody else shows a text of this kind.
pub const Form = struct {
    /// The width of a letter, in device pixels.
    letter: i32 = 2 * letter,
    line: i32 = line,
    gutter: i32 = gutter,
    foot: i32 = foot,
};
pub const most_offers = 6;
const most_steps = 100;

text: std.ArrayList(u8) = .empty,
/// So many bytes have room.
most: usize = Program.most_text - 4096,
form: Form = .{},
/// The cursor, and the other end of what is marked.
at: usize = 0,
other: usize = 0,
/// Up and down keep to this column.
wish: ?usize = null,
/// How far the text has moved, in points.
top: i32 = 0,
left: i32 = 0,
/// Something was just typed, so words are offered for it.
offers: bool = false,
/// What was there before, and what was taken back.
past: std.ArrayList(Step) = .empty,
undone: std.ArrayList(Step) = .empty,
last: Sort = .other,
const Step = struct { text: []u8, at: usize };
/// Letters that follow each other are taken back together.
const Sort = enum { typed, erased, other };
pub const Mods = Ui.Mods;

pub fn deinit(s: *Script, alloc: Alloc) void {
    s.forget(alloc);
    s.past.deinit(alloc);
    s.undone.deinit(alloc);
    s.text.deinit(alloc);
    s.* = .{ .most = s.most, .form = s.form };
}
fn drop(alloc: Alloc, steps: *std.ArrayList(Step)) void {
    for (steps.items) |x| alloc.free(x.text);
    steps.clearRetainingCapacity();
}
fn forget(s: *Script, alloc: Alloc) void {
    drop(alloc, &s.past);
    drop(alloc, &s.undone);
    s.last = .other;
}
/// Another text altogether.
pub fn open(s: *Script, alloc: Alloc, text: []const u8) !void {
    s.forget(alloc);
    s.text.clearRetainingCapacity();
    try s.text.appendSlice(alloc, text);
    inline for (.{ "at", "other", "top", "left" }) |f| @field(s, f) = 0;
    s.offers = false;
}
/// The same text after somebody has changed it elsewhere. The cursor stays about where
/// it was, and this can be taken back here as well.
pub fn follow(s: *Script, alloc: Alloc, text: []const u8) !void {
    if (std.mem.eql(u8, s.text.items, text)) return;
    try s.keep(alloc, .other);
    const row = s.rowOf(s.at);
    const column = s.columnOf(s.at);
    s.text.clearRetainingCapacity();
    try s.text.appendSlice(alloc, text);
    s.at = s.placeOf(row, column);
    s.other = s.at;
    s.offers = false;
}
fn keep(s: *Script, alloc: Alloc, sort: Sort) !void {
    drop(alloc, &s.undone);
    if (sort != .other and sort == s.last and s.past.items.len > 0) return;
    s.last = sort;
    if (s.past.items.len == most_steps) alloc.free(s.past.orderedRemove(0).text);
    const copy = try alloc.dupe(u8, s.text.items);
    errdefer alloc.free(copy);
    try s.past.append(alloc, .{ .text = copy, .at = s.at });
}
/// Takes the last change back, or brings it again. False if there is none.
pub fn undo(s: *Script, alloc: Alloc, again: bool) !bool {
    const from = if (again) &s.undone else &s.past;
    const to = if (again) &s.past else &s.undone;
    if (from.items.len == 0) return false;
    const copy = try alloc.dupe(u8, s.text.items);
    errdefer alloc.free(copy);
    try to.append(alloc, .{ .text = copy, .at = s.at });
    const x = from.pop().?;
    defer alloc.free(x.text);
    s.text.clearRetainingCapacity();
    // It had this much room before.
    try s.text.appendSlice(alloc, x.text);
    s.at = @min(x.at, s.text.items.len);
    s.other = s.at;
    s.last = .other;
    s.offers = false;
    return true;
}

pub fn marked(s: *const Script) []const u8 {
    return s.text.items[@min(s.at, s.other)..@max(s.at, s.other)];
}
pub fn all(s: *Script) void {
    s.other = 0;
    s.at = s.text.items.len;
    s.offers = false;
}
fn before(s: *const Script, i: usize) usize {
    var k = i -| 1;
    while (k > 0 and s.text.items[k] & 0xc0 == 0x80) k -= 1;
    return k;
}
fn after(s: *const Script, i: usize) usize {
    var k = @min(i + 1, s.text.items.len);
    while (k < s.text.items.len and s.text.items[k] & 0xc0 == 0x80) k += 1;
    return k;
}
fn wordy(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_' or c >= 0x80;
}
fn wordBefore(s: *const Script, i: usize) usize {
    var k = i;
    while (k > 0 and !wordy(s.text.items[k - 1])) k -= 1;
    while (k > 0 and wordy(s.text.items[k - 1])) k -= 1;
    return k;
}
fn wordAfter(s: *const Script, i: usize) usize {
    var k = i;
    while (k < s.text.items.len and !wordy(s.text.items[k])) k += 1;
    while (k < s.text.items.len and wordy(s.text.items[k])) k += 1;
    return k;
}
fn rowStart(s: *const Script, i: usize) usize {
    return if (std.mem.findScalarLast(u8, s.text.items[0..i], '\n')) |k| k + 1 else 0;
}
fn rowEnd(s: *const Script, i: usize) usize {
    return std.mem.findScalarPos(u8, s.text.items, i, '\n') orelse s.text.items.len;
}
pub fn rowOf(s: *const Script, i: usize) usize {
    return std.mem.countScalar(u8, s.text.items[0..i], '\n');
}
pub fn columnOf(s: *const Script, i: usize) usize {
    var n: usize = 0;
    for (s.text.items[s.rowStart(i)..i]) |c| n += @intFromBool(c & 0xc0 != 0x80);
    return n;
}
pub fn rows(s: *const Script) usize {
    return s.rowOf(s.text.items.len) + 1;
}
/// The last one there is, if it goes beyond.
pub fn placeOf(s: *const Script, row: usize, column: usize) usize {
    var i: usize = 0;
    for (0..row) |_| i = (std.mem.findScalarPos(u8, s.text.items, i, '\n') orelse break) + 1;
    const end = s.rowEnd(i);
    for (0..column) |_| {
        if (i >= end) break;
        i = s.after(i);
    }
    return i;
}
fn go(s: *Script, to: usize, mark: bool) void {
    s.at = to;
    if (!mark) s.other = to;
    s.wish = null;
    s.last = .other;
    s.offers = false;
}
/// Puts something in the place of what is marked. Only text goes in, and no more than
/// there is room for.
pub fn insert(s: *Script, alloc: Alloc, new: []const u8, sort: Sort) !bool {
    if (!std.unicode.utf8ValidateSlice(new)) return false;
    const from = @min(s.at, s.other);
    const to = @max(s.at, s.other);
    if (new.len == 0 and from == to) return false;
    var clean: std.ArrayList(u8) = .empty;
    defer clean.deinit(alloc);
    for (new, 0..) |c, i| switch (c) {
        '\n' => try clean.append(alloc, c),
        // As other systems end their lines.
        '\r' => if (i + 1 == new.len or new[i + 1] != '\n') try clean.append(alloc, '\n'),
        '\t' => try clean.appendSlice(alloc, "  "),
        else => if (c >= ' ' and c != 0x7f) try clean.append(alloc, c),
    };
    if (s.text.items.len - (to - from) + clean.items.len > s.most) return error.TextTooLong;
    try s.keep(alloc, if (from == to) sort else .other);
    try s.text.replaceRange(alloc, from, to - from, clean.items);
    s.at = from + clean.items.len;
    s.other = s.at;
    s.wish = null;
    return true;
}
pub const Outcome = enum { nothing, moved, changed };
/// A key that belongs to the text.
pub fn key(s: *Script, alloc: Alloc, ch: u16, mods: Mods, height: usize) !Outcome {
    const n = s.text.items.len;
    const mark = mods.shift;
    const some = s.at != s.other;
    switch (ch) {
        0xf702 => s.go(if (mods.option) s.wordBefore(s.at) else if (some and !mark) @min(s.at, s.other) else s.before(s.at), mark),
        0xf703 => s.go(if (mods.option) s.wordAfter(s.at) else if (some and !mark) @max(s.at, s.other) else s.after(s.at), mark),
        0xf700, 0xf701, 0xf72c, 0xf72d => {
            const column = s.wish orelse s.columnOf(s.at);
            const row = s.rowOf(s.at);
            const by: usize = if (ch >= 0xf72c) @max(1, height) else 1;
            const up = ch == 0xf700 or ch == 0xf72c;
            s.go(if (up and row == 0) 0 else if (!up and row + 1 == s.rows()) n else s.placeOf(if (up) row -| by else row + by, column), mark);
            s.wish = column;
        },
        0xf729 => s.go(s.rowStart(s.at), mark),
        0xf72b => s.go(s.rowEnd(s.at), mark),
        0x7f, 0xf728 => {
            if (!some) {
                s.other = if (ch == 0x7f) (if (mods.option) s.wordBefore(s.at) else s.before(s.at)) else if (mods.option) s.wordAfter(s.at) else s.after(s.at);
                if (s.at == s.other) return .nothing;
                try s.keep(alloc, .erased);
            } else try s.keep(alloc, .other);
            const from = @min(s.at, s.other);
            s.text.replaceRangeAssumeCapacity(from, @max(s.at, s.other) - from, "");
            s.at = from;
            s.other = from;
            s.wish = null;
            s.offers = !some and s.prefix().len > 0;
            return .changed;
        },
        '\r', '\n', 3 => {
            if (!try s.insert(alloc, "\n", .other)) return .nothing;
            s.last = .other;
            s.offers = false;
            return .changed;
        },
        '\t' => {
            if (!try s.insert(alloc, "  ", .other)) return .nothing;
            return .changed;
        },
        else => {
            if (ch >= 0xf700 and ch < 0xf900 or ch < ' ') return .nothing;
            if (!try s.insert(alloc, mods.text, .typed)) return .nothing;
            s.offers = s.prefix().len > 0;
            return .changed;
        },
    }
    return .moved;
}

/// The part of a word that stands before the cursor. Nothing within a comment.
pub fn prefix(s: *const Script) []const u8 {
    const start = s.rowStart(s.at);
    const so_far = s.text.items[start..s.at];
    if (start == 0 or std.mem.findScalar(u8, so_far, '#') != null) return "";
    var from = so_far.len;
    while (from > 0 and (std.ascii.isAlphanumeric(so_far[from - 1]) or so_far[from - 1] == '_')) from -= 1;
    const word = so_far[from..];
    return if (word.len == 0 or std.ascii.isDigit(word[0])) "" else word;
}
/// Words that begin like that: blocks for this sort, what comes in, and the names that
/// the text has.
pub fn offered(s: *const Script, sort: blocks.Sort, out: *[most_offers][]const u8) []const []const u8 {
    const word = s.prefix();
    if (!s.offers or word.len == 0) return out[0..0];
    var n: usize = 0;
    const add = struct {
        fn f(list: *[most_offers][]const u8, count: *usize, start: []const u8, x: []const u8) void {
            if (count.* == list.len or x.len <= start.len or !std.mem.startsWith(u8, x, start)) return;
            for (list[0..count.*]) |y| if (std.mem.eql(u8, x, y)) return;
            list[count.*] = x;
            count.* += 1;
        }
    }.f;
    for (sort.inputs()) |x| add(out, &n, word, x);
    var lines = std.mem.splitScalar(u8, s.text.items, '\n');
    _ = lines.next();
    while (lines.next()) |raw| {
        var words = std.mem.tokenizeAny(u8, raw, " \t=#");
        const one = words.next() orelse continue;
        const name = if (std.mem.eql(u8, one, "knob")) words.next() orelse continue else one;
        if (std.mem.trimStart(u8, raw, " \t")[0] != '#' and Program.isName(name)) add(out, &n, word, name);
    }
    for (std.enums.values(blocks.Op)) |op| if (blocks.suits(op, sort)) add(out, &n, word, @tagName(op));
    for ([_][]const u8{ "prev", "knob" }) |x| add(out, &n, word, x);
    return out[0..n];
}
/// Writes the rest of a word that was offered. What has inputs opens its bracket.
pub fn accept(s: *Script, alloc: Alloc, word: []const u8) !void {
    var room: [Program.longest_name + 32]u8 = undefined;
    const now = s.prefix();
    const inputs = if (blocks.find(word)) |op| blocks.of(op).?.args.len > 0 else std.mem.eql(u8, word, "prev");
    const rest = style.print(&room, "{s}{s}", .{ word[@min(now.len, word.len)..], if (inputs) "(" else if (blocks.find(word) != null) "()" else if (std.mem.eql(u8, word, "knob")) " " else "" });
    _ = try s.insert(alloc, rest, .other);
    s.offers = false;
}
/// The block whose brackets the cursor is in, and which of its inputs comes next. Or
/// the word below the cursor.
fn around(s: *const Script) struct { ?blocks.Op, usize } {
    const text = s.text.items;
    var i = s.at;
    const start = s.rowStart(i);
    var depth: usize = 0;
    var commas: usize = 0;
    while (i > start) {
        i -= 1;
        switch (text[i]) {
            ')' => depth += 1,
            ',' => if (depth == 0) {
                commas += 1;
            },
            '(' => if (depth > 0) {
                depth -= 1;
            } else {
                const word = text[s.wordBefore(i)..i];
                if (blocks.find(word)) |op| return .{ op, commas };
                commas = 0;
            },
            else => {},
        }
    }
    var from = s.at;
    while (from > start and wordy(text[from - 1])) from -= 1;
    var to = s.at;
    while (to < text.len and wordy(text[to])) to += 1;
    return .{ blocks.find(text[from..to]), 0 };
}

/// Where things are.
fn field(a: Area) Area {
    return inside(.{}, a);
}
pub fn inside(o: Form, a: Area) Area {
    return .{ .x = a.x + o.gutter, .y = a.y + 4, .w = a.w - o.gutter, .h = a.h - o.foot - 4 };
}
pub fn page(s: *const Script, a: Area) usize {
    return @intCast(@max(1, @divTrunc(inside(s.form, a).h, s.form.line) - 1));
}
/// From the left edge of the text to a letter, in points.
pub fn wide(s: *const Script, letters: usize) i32 {
    return @divTrunc(@as(i32, @intCast(letters)) * s.form.letter, 2);
}
/// Between which letters the mouse is.
pub fn find(s: *const Script, a: Area, x: i32, y: i32) usize {
    const f = inside(s.form, a);
    const row = @divFloor(y - f.y + s.top, s.form.line);
    if (row < 0) return 0;
    return s.placeOf(@intCast(row), @intCast(@max(0, @divFloor((x - f.x + s.left) * 2 + @divTrunc(s.form.letter, 2), s.form.letter))));
}
pub fn press(s: *Script, a: Area, x: i32, y: i32, mark: bool, twice: bool) void {
    s.go(s.find(a, x, y), mark);
    if (!twice) return;
    var from = s.at;
    while (from > 0 and wordy(s.text.items[from - 1])) from -= 1;
    while (s.at < s.text.items.len and wordy(s.text.items[s.at])) s.at += 1;
    s.other = from;
}
pub fn drag(s: *Script, a: Area, x: i32, y: i32) void {
    s.go(s.find(a, x, y), true);
    s.reveal(a);
}
pub fn scroll(s: *Script, a: Area, dx: i32, dy: i32) void {
    const f = inside(s.form, a);
    var most_letters: usize = 0;
    var lines = std.mem.splitScalar(u8, s.text.items, '\n');
    while (lines.next()) |x| most_letters = @max(most_letters, x.len);
    s.top = std.math.clamp(s.top + dy, 0, @max(0, @as(i32, @intCast(s.rows() + 1)) * s.form.line - f.h));
    s.left = std.math.clamp(s.left + dx, 0, @max(0, s.wide(most_letters + 2) - f.w));
}
/// Brings the cursor into sight.
pub fn reveal(s: *Script, a: Area) void {
    const f = inside(s.form, a);
    const y = @as(i32, @intCast(s.rowOf(s.at))) * s.form.line;
    const x = s.wide(s.columnOf(s.at));
    const one = s.form.letter;
    s.top = @max(@min(s.top, y), y + s.form.line - f.h);
    s.left = @max(@min(s.left, @max(0, x - one)), x + one - f.w);
    s.scroll(a, 0, 0);
}

const keywords = [_][]const u8{ "protein", "knob", "to", "at", "log", "whole", "prev" };
fn inkOf(sort: blocks.Sort, word: []const u8, knobs: []const Program.Knob) u32 {
    if (std.ascii.isDigit(word[0]) or word[0] == '.') return style.cv;
    if (blocks.find(word) != null) return style.teal;
    for (keywords) |x| if (std.mem.eql(u8, x, word)) return style.lanes[2];
    for (sort.inputs()) |x| if (std.mem.eql(u8, x, word)) return style.audio;
    for (knobs) |*k| if (std.mem.eql(u8, k.name.text(), word)) return style.lanes[1];
    return style.bright;
}
pub const Look = struct {
    sort: blocks.Sort,
    knobs: []const Program.Knob,
    typing: bool,
    /// What is wrong, and in which line. `waits` is for a change that nobody hears yet.
    wrong: []const u8 = "",
    row: ?usize = null,
    column: ?usize = null,
    waits: bool = false,
    /// Lines whose boxes are chosen in the patch.
    chosen: ?usize = null,
};
pub fn draw(s: *const Script, ui: *Ui, a: Area, look: *const Look) void {
    const g = &ui.screen;
    const f = field(a);
    g.rect(a.x, a.y, a.w, a.h, style.back);
    const old = ui.window;
    const code = Area{ .x = a.x, .y = a.y, .w = a.w, .h = a.h - foot };
    ui.within(if (old) |w| code.cut(w) orelse return else code);
    ui.hit(code.x, code.y, code.w, code.h, .{ .lab = .code });
    var buf: [16]u8 = undefined;
    const from = @min(s.at, s.other);
    const to = @max(s.at, s.other);
    var lines = std.mem.splitScalar(u8, s.text.items, '\n');
    var row: usize = 0;
    var start: usize = 0;
    while (lines.next()) |str| : (row += 1) {
        defer start += str.len + 1;
        const y = f.y - s.top + @as(i32, @intCast(row)) * line;
        if (y + line <= a.y) continue;
        if (y >= f.y + f.h) break;
        const wrong = look.row == row;
        if (wrong) g.tint(a.x, y, a.w, line, style.red, 40) else if (look.chosen == row) g.tint(a.x, y, a.w, line, style.audio, 32);
        ui.within(if (old) |w| f.cut(w) orelse return else f);
        if (from < to and to > start and from <= start + str.len) {
            const x0 = s.columnOf(@max(from, start));
            const x1 = if (to > start + str.len) s.columnOf(start + str.len) + 1 else s.columnOf(to);
            g.rect(f.x - s.left + @as(i32, @intCast(x0)) * letter, y, @as(i32, @intCast(x1 -| x0)) * letter, line, 0x2f4160);
        }
        drawLine(s, g, f.x - s.left, y, str, row, look);
        if (wrong) if (look.column) |k| g.rect(f.x - s.left + @as(i32, @intCast(k)) * letter, y + line - 2, 2 * letter, 2, style.red);
        ui.within(if (old) |w| code.cut(w) orelse return else code);
        const number = style.print(&buf, "{d}", .{row + 1});
        g.text(.small, a.x + gutter - 8 - Screen.measure(.small, number, 0), y + 1, if (wrong) style.red else style.off, number);
    }
    const cursor_x = f.x - s.left + @as(i32, @intCast(s.columnOf(s.at))) * letter;
    const cursor_y = f.y - s.top + @as(i32, @intCast(s.rowOf(s.at))) * line;
    if (look.typing and cursor_x >= f.x - 1) g.rect(cursor_x, cursor_y, 1, line, style.bright);
    const tall: i32 = @as(i32, @intCast(s.rows())) * line;
    if (tall > f.h) g.rect(a.x + a.w - 4, f.y + @divTrunc(s.top * f.h, tall), 3, @max(12, @divTrunc(f.h * f.h, tall)), style.edge);
    if (look.typing) s.drawOffers(ui, code, look.sort, cursor_x, cursor_y);
    if (old) |w| ui.within(w) else ui.whole();
    s.drawFoot(ui, .{ .x = a.x, .y = a.y + a.h - foot, .w = a.w, .h = foot }, look);
}
fn drawLine(_: *const Script, g: *Screen, x: i32, y: i32, str: []const u8, row: usize, look: *const Look) void {
    var column: i32 = 0;
    var i: usize = 0;
    // The first line is the name, and it is no code.
    const head = row == 0 and std.mem.startsWith(u8, str, "protein");
    while (i < str.len) {
        var end = i + 1;
        const c = str[i];
        const ink: u32 = if (c == '#') blk: {
            end = str.len;
            break :blk style.dim;
        } else if (wordy(c) or c == '.') blk: {
            while (end < str.len and (wordy(str[end]) or str[end] == '.')) end += 1;
            break :blk if (head and i > 0) style.bright else inkOf(look.sort, str[i..end], look.knobs);
        } else style.dim;
        const part = str[i..end];
        g.text(.small, x + column * letter, y + 1, ink, part);
        for (part) |b| column += @intFromBool(b & 0xc0 != 0x80);
        i = end;
    }
}
fn drawOffers(s: *const Script, ui: *Ui, a: Area, sort: blocks.Sort, x: i32, y: i32) void {
    const g = &ui.screen;
    var room: [most_offers][]const u8 = undefined;
    const list = s.offered(sort, &room);
    if (list.len == 0) return;
    const w = 122;
    const h = @as(i32, @intCast(list.len)) * line + 4;
    const left = std.math.clamp(x - @as(i32, @intCast(s.prefix().len)) * letter - 5, a.x, @max(a.x, a.x + a.w - w));
    const top = if (y + line + 2 + h <= a.y + a.h) y + line + 2 else y - h - 2;
    g.rect(left, top, w, h, style.raised);
    g.frame(left, top, w, h, style.edge);
    for (list, 0..) |word, i| {
        const at = top + 2 + @as(i32, @intCast(i)) * line;
        if (i == 0) g.rect(left + 1, at, w - 2, line, style.edge);
        g.text(.small, left + 5, at + 1, inkOf(sort, word, &.{}), word);
        if (i == 0) g.text(.small, left + w - 23, at + 1, style.dim, "Tab");
        ui.hit(left, at, w, line, .{ .lab = .{ .accept = @intCast(i) } });
    }
}
/// What is wrong, or what the block below the cursor does.
fn drawFoot(s: *const Script, ui: *Ui, a: Area, look: *const Look) void {
    const g = &ui.screen;
    g.rect(a.x, a.y, a.w, a.h, style.panel);
    var buf: [240]u8 = undefined;
    const room = style.small(a.w - 12);
    if (look.wrong.len > 0) {
        const said = if (look.row) |r| style.print(&buf, "Line {d}: {s}", .{ r + 1, look.wrong }) else look.wrong;
        return g.text(.small, a.x + 6, a.y + 3, style.red, style.fit(said, room));
    }
    const op, const input = if (look.typing) s.around() else .{ null, 0 };
    if (op) |o| {
        const b = blocks.of(o).?;
        var x = a.x + 6;
        const put = struct {
            fn f(screen: *Screen, at: *i32, y: i32, end: i32, ink: u32, str: []const u8) void {
                const said = style.fit(str, style.small(end - at.*));
                screen.text(.small, at.*, y, ink, said);
                at.* += Screen.measure(.small, said, 0);
            }
        }.f;
        const end = a.x + a.w - 6;
        put(g, &x, a.y + 3, end, style.teal, style.print(&buf, "{t}(", .{o}));
        for (b.args, 0..) |arg, i| {
            if (i > 0) put(g, &x, a.y + 3, end, style.dim, ", ");
            put(g, &x, a.y + 3, end, if (i == input) style.bright else style.dim, arg.name);
        }
        put(g, &x, a.y + 3, end, style.teal, ")  ");
        return put(g, &x, a.y + 3, end, style.dim, b.what);
    }
    g.text(.small, a.x + 6, a.y + 3, style.dim, style.fit(if (look.waits) "It is tried as soon as you pause." else if (look.typing) "It plays. Tab takes the word that is offered, Esc ends typing." else "It plays. Click into the text to change it.", room));
}

const testing = std.testing;
fn typed(s: *Script, str: []const u8) !void {
    for (0..str.len) |i| _ = try s.key(testing.allocator, if (str[i] == '\n') '\r' else str[i], .{ .text = str[i..][0..1] }, 10);
}
test "what is typed goes where the cursor is, and is taken back in words" {
    const a = testing.allocator;
    var s = Script{};
    defer s.deinit(a);
    try s.open(a, "protein osc X\nout = 1\n");
    s.at = s.placeOf(1, 6);
    s.other = s.at;
    _ = try s.key(a, 0xf728, .{}, 10);
    try s.typed("saw(pitch)");
    try testing.expectEqualStrings("protein osc X\nout = saw(pitch)\n", s.text.items);
    try testing.expect(try s.undo(a, false));
    try testing.expectEqualStrings("protein osc X\nout = \n", s.text.items);
    try testing.expect(try s.undo(a, false));
    try testing.expect(!try s.undo(a, false));
    try testing.expectEqualStrings("protein osc X\nout = 1\n", s.text.items);
    for (0..2) |_| try testing.expect(try s.undo(a, true));
    try testing.expect(!try s.undo(a, true));
    try testing.expectEqualStrings("protein osc X\nout = saw(pitch)\n", s.text.items);
    // The last word, with Option.
    s.at = s.placeOf(1, 15);
    s.other = s.at;
    _ = try s.key(a, 0x7f, .{ .option = true }, 10);
    try testing.expectEqualStrings("protein osc X\nout = saw()\n", s.text.items);
    // Letters of two bytes go as a whole.
    s.at = s.text.items.len;
    s.other = s.at;
    _ = try s.key(a, 'x', .{ .text = "# ä" }, 10);
    _ = try s.key(a, 0x7f, .{}, 10);
    try testing.expect(std.mem.endsWith(u8, s.text.items, "\n# "));
    // From elsewhere, with everything that has no place here.
    s.all();
    try testing.expect(try s.insert(a, "a\r\nb\rc\td\x00", .other));
    try testing.expectEqualStrings("a\nb\nc  d", s.text.items);
    try testing.expect(!try s.insert(a, "\xff\xfe", .other));
    const long: [Program.most_text]u8 = @splat('x');
    try testing.expectError(error.TextTooLong, s.insert(a, &long, .other));
}
test "the cursor keeps to its column, and marks with Shift" {
    const a = testing.allocator;
    var s = Script{};
    defer s.deinit(a);
    try s.open(a, "long line\nab\nanother one");
    s.at = 7;
    s.other = 7;
    _ = try s.key(a, 0xf701, .{}, 10);
    try testing.expectEqual(12, s.at);
    _ = try s.key(a, 0xf701, .{ .shift = true }, 10);
    try testing.expectEqual(20, s.at);
    try testing.expectEqualStrings("\nanother", s.marked());
    _ = try s.key(a, 0xf702, .{}, 10);
    try testing.expectEqual(12, s.at);
    _ = try s.key(a, 0xf700, .{}, 10);
    _ = try s.key(a, 0xf700, .{}, 10);
    try testing.expectEqual(0, s.at);
    _ = try s.key(a, 0xf72b, .{}, 10);
    try testing.expectEqual(9, s.at);
    _ = try s.key(a, 0xf702, .{ .option = true }, 10);
    try testing.expectEqual(5, s.at);
    _ = try s.key(a, 0xf72d, .{}, 10);
    try testing.expectEqual(s.text.items.len, @max(s.at, 18) + s.text.items.len - s.at);
}
test "words are offered for what has begun, but not in a comment" {
    const a = testing.allocator;
    var s = Script{};
    defer s.deinit(a);
    var room: [most_offers][]const u8 = undefined;
    try s.open(a, "protein filter X\nknob cut 1 to 2 at 1\nladle = in\nout = ");
    s.at = s.text.items.len;
    s.other = s.at;
    try s.typed("la");
    const two = s.offered(.filter, &room);
    try testing.expectEqual(2, two.len);
    try testing.expectEqualStrings("ladle", two[0]);
    try testing.expectEqualStrings("ladder", two[1]);
    // No filter gets an oscillator.
    try s.accept(a, two[1]);
    try testing.expect(std.mem.endsWith(u8, s.text.items, "out = ladder("));
    try testing.expectEqual(0, s.offered(.filter, &room).len);
    try s.typed("sa");
    try testing.expectEqual(0, s.offered(.filter, &room).len);
    try testing.expectEqualStrings("saw", s.offered(.osc, &room)[0]);
    try testing.expectEqual(blocks.Op.ladder, s.around()[0].?);
    try s.typed(", 2");
    try testing.expectEqual(1, s.around()[1]);
    try s.typed(" # la");
    try testing.expectEqual(0, s.offered(.filter, &room).len);
}
