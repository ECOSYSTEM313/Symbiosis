//! The buttons above the open clip. They are as wide as the window lets them be: what
//! is left of a row is shared out among them. If one row is too narrow for all, the
//! tools of the view get a second one of their own.
const std = @import("std");
const Ui = @import("../ui.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const Area = style.Area;
const Tools = @This();

pub const button_h = 30;
/// From one row to the next.
pub const row_h = button_h + 6;
const gap = 6;
/// Between two groups.
const wide_gap = 16;
/// Buttons that are much wider than their words only look lost.
const stretch = 1.7;

/// The buttons of the clip come first, then the tools of the view, and the length of
/// the clip is at the right.
pub const Group = enum { clip, view, tools, length };
pub const Item = struct {
    group: Group,
    /// As narrow as it can be.
    least: i32,
    label: []const u8 = "",
    color: u32 = style.dim,
    lit: bool = false,
    /// Without one it only keeps its place, so that nothing jumps when it comes back.
    action: ?Ui.Action = null,
    /// Words without a frame, or something that draws itself.
    sort: enum { button, words, own } = .button,
    /// A little room before it, inside of its group.
    apart: bool = false,
    at: Area = .{ .x = 0, .y = 0, .w = 0, .h = button_h },
};

items: [32]Item = undefined,
count: usize = 0,
room: [240]u8 = undefined,
used: usize = 0,

pub fn add(t: *Tools, item: Item) void {
    if (t.count == t.items.len) return;
    t.items[t.count] = item;
    t.count += 1;
}
/// Keeps a label for as long as the row is there.
pub fn print(t: *Tools, comptime format: []const u8, args: anytype) []const u8 {
    const text = std.fmt.bufPrint(t.room[t.used..], format, args) catch return "";
    t.used += text.len;
    return text;
}
pub fn upper(t: *Tools, text: []const u8) []const u8 {
    const to = t.room[t.used..][0..@min(text.len, t.room.len - t.used)];
    t.used += to.len;
    return std.ascii.upperString(to, text[0..to.len]);
}
const Order = []const Group;
const one_row: Order = &.{ .clip, .view, .tools, .length };
const first_row: Order = &.{ .clip, .view, .length };
const second_row: Order = &.{.tools};
/// What a row needs at least: its buttons, and the gaps between them.
fn needs(t: *const Tools, order: Order) [2]i32 {
    var buttons: i32 = 0;
    var gaps: i32 = 0;
    for (order) |group| {
        var first = true;
        for (t.items[0..t.count]) |*i| if (i.group == group) {
            if (buttons > 0) gaps += if (first or i.apart) wide_gap else gap;
            first = false;
            buttons += i.least;
        };
    }
    return .{ buttons, gaps };
}
/// The room that everything needs side by side.
pub fn whole(t: *const Tools) i32 {
    const n = t.needs(one_row);
    return n[0] + n[1];
}
/// How many rows there are when so much room is given.
pub fn rows(t: *const Tools, w: i32) i32 {
    return if (t.whole() <= w) 1 else 2;
}
/// Whether nothing has to reach past the end of its row.
pub fn fits(t: *const Tools, w: i32) bool {
    for (if (t.rows(w) == 1) [_]Order{ one_row, one_row } else [_]Order{ first_row, second_row }) |order| {
        const n = t.needs(order);
        if (n[0] + n[1] > w) return false;
    }
    return true;
}
/// Finds a place for everything.
pub fn place(t: *Tools, x: i32, y: i32, w: i32) void {
    if (t.rows(w) == 1) return t.line(one_row, x, y, w);
    t.line(first_row, x, y, w);
    t.line(second_row, x, y + row_h, w);
}
fn line(t: *Tools, order: Order, left: i32, y: i32, w: i32) void {
    const n = t.needs(order);
    if (n[0] == 0) return;
    const share = std.math.clamp(@as(f32, @floatFromInt(w - n[1])) / @as(f32, @floatFromInt(n[0])), 1, stretch);
    // Counted from the left end, so that rounding adds up to nothing.
    var buttons: f32 = 0;
    var gaps: i32 = 0;
    var last: usize = 0;
    for (order) |group| {
        var first = true;
        for (t.items[0..t.count], 0..) |*i, k| if (i.group == group) {
            if (buttons > 0) gaps += if (first or i.apart) wide_gap else gap;
            first = false;
            const from: i32 = @intFromFloat(@round(buttons * share));
            buttons += @floatFromInt(i.least);
            i.at = .{ .x = left + gaps + from, .y = y, .w = @as(i32, @intFromFloat(@round(buttons * share))) - from, .h = button_h };
            last = k;
        };
    }
    // The length stays at the right end.
    const rest = left + w - t.items[last].at.x - t.items[last].at.w;
    if (rest > 0 and t.items[last].group == .length) for (t.items[0..t.count]) |*i| {
        if (i.group == .length) i.at.x += rest;
    };
}
pub fn draw(t: *const Tools, ui: *Ui) void {
    const g = &ui.screen;
    for (t.items[0..t.count]) |*i| switch (i.sort) {
        .button => if (i.action) |action| ui.plate(i.at.x, i.at.y, i.at.w, i.at.h, .body, i.label, i.color, i.lit, action) else {
            g.frame(i.at.x, i.at.y, i.at.w, i.at.h, style.edge);
            g.center(.body, i.at.x + @divTrunc(i.at.w, 2), i.at.y + @divTrunc(i.at.h, 2), style.off, style.fit(i.label, style.body(i.at.w - 6)), 0);
        },
        .words => g.center(.body, i.at.x + @divTrunc(i.at.w, 2), i.at.y + @divTrunc(i.at.h, 2), i.color, style.fit(i.label, style.body(i.at.w)), 0),
        .own => {},
    };
}
/// Where something is that draws itself.
pub fn own(t: *const Tools) ?Area {
    for (t.items[0..t.count]) |*i| if (i.sort == .own) return i.at;
    return null;
}

test "buttons share a row out among them, and the tools move below it if it is narrow" {
    var t = Tools{};
    t.add(.{ .group = .clip, .least = 60 });
    t.add(.{ .group = .view, .least = 80 });
    t.add(.{ .group = .length, .least = 40 });
    for (0..5) |_| t.add(.{ .group = .tools, .least = 100 });
    const least = 60 + 80 + 40 + 500 + 3 * wide_gap + 4 * gap;
    try std.testing.expectEqual(1, t.rows(least));
    try std.testing.expectEqual(2, t.rows(least - 1));
    for ([_]i32{ least, least + 77, least - 1, 5000 }) |w| {
        t.place(10, 20, w);
        const all = t.items[0..t.count];
        for (all, 0..) |*a, i| {
            // Never narrower than it has to be, and never over another one or the edge.
            try std.testing.expect(a.at.w >= a.least and a.at.x >= 10 and a.at.x + a.at.w <= 10 + w);
            for (all[0..i]) |*b| try std.testing.expect(a.at.cut(b.at) == null);
        }
        try std.testing.expectEqual(10, all[0].at.x);
        try std.testing.expectEqual(10 + w, all[2].at.x + all[2].at.w);
        try std.testing.expectEqual(@as(i32, if (w < least) 20 + row_h else 20), all[3].at.y);
    }
}
