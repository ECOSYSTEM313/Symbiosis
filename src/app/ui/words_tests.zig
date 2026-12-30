//! Tests of what somebody types, and of what the Edit menu means just then.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const Test = @import("tests.zig").Test;
const style = @import("style.zig");
const grid = Ui.grid;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;

/// What the clipboard of the computer has.
var board: []const u8 = "";
var kept: [64]u8 = undefined;
fn put(text: []const u8) void {
    @memcpy(kept[0..text.len], text);
    board = kept[0..text.len];
}
fn get(alloc: std.mem.Allocator) ?[]u8 {
    return alloc.dupe(u8, board) catch null;
}

test "a name that is being written takes what is pasted, and the song keeps its notes" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.board = .{ .put = &put, .get = &get };
    try expect(t.s.slot().?.clip.add(.{ .start = 480, .length = 240, .pitch = 62, .lane = 0, .velocity = 100 }));
    const notes = t.s.slot().?.clip.count;
    const tracks = t.s.strips.items.len;
    try expect(notes > 0);
    t.ui.typing = .{ .track = 0 };
    t.ui.text = .from("Bass");
    board = "  Käfer\nand a second line";
    t.ui.command(t.s, .paste);
    try same("BassKäfer", t.ui.text.text());
    t.ui.command(t.s, .undo);
    t.ui.command(t.s, .duplicate);
    try same("BassKäfer", t.ui.text.text());
    t.ui.command(t.s, .cut);
    try same("", t.ui.text.text());
    try same("BassKäfer", board);
    t.ui.command(t.s, .delete);
    t.ui.command(t.s, .paste);
    try same("BassKäfer", t.ui.text.text());
    // More than fits is cut off between two letters.
    var long: [1 + 2 * 64]u8 = undefined;
    long[0] = 'x';
    for (0..64) |i| long[1 + 2 * i ..][0..2].* = "ä".*;
    board = &long;
    for (0..3) |_| t.ui.command(t.s, .paste);
    try expect(t.ui.text.len > 90 and std.unicode.utf8ValidateSlice(t.ui.text.text()));
    try equal(notes, t.s.slot().?.clip.count);
    try equal(tracks, t.s.strips.items.len);
}
test "the browser is searched with any letters, and one goes as a whole" {
    const t = try Test.init();
    defer t.deinit();
    const b = &t.ui.browser;
    t.ui.typing = .search;
    b.search_len = 0;
    for ([_][]const u8{ "k", "ä", "s", "é" }) |x| _ = t.ui.key(t.s, 'x', .{ .text = x });
    try same("käsé", b.search[0..b.search_len]);
    _ = t.ui.key(t.s, 0x7f, .{ .text = "\x7f" });
    try same("käs", b.search[0..b.search_len]);
    for (0..40) |_| _ = t.ui.key(t.s, 'x', .{ .text = "ö" });
    try expect(std.unicode.utf8ValidateSlice(b.search[0..b.search_len]));
    // The search has the keys, so Delete is not about the song.
    try expect(t.s.slot().?.clip.add(.{ .start = 480, .length = 240, .pitch = 62, .lane = 0, .velocity = 100 }));
    const notes = t.s.slot().?.clip.count;
    t.ui.command(t.s, .all);
    t.ui.command(t.s, .delete);
    try equal(notes, t.s.slot().?.clip.count);
}
test "what comes after a clip can be taken back" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    s.opened().?.then = .{ .after = 2, .first = .last };
    t.ui.mark(s);
    try expect(try s.history.undo(s));
    try expect(!s.opened().?.then.on());
    try expect(try s.history.redo(s));
    try equal(2, s.opened().?.then.after);
}
test "a track that goes while the mouse holds it is not dropped anywhere" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    t.ui.draw(s);
    const last = s.strips.items.len - 1;
    t.ui.drag = .{ .carry = .{ .what = .{ .track = last }, .x = 300, .y = 100 } };
    t.ui.command(s, .delete);
    try expect(t.ui.drag == .none);
    t.ui.move(s, 340, 120);
    t.ui.up(s, 340, 120);
    t.ui.draw(s);
}
test "the end of a name is what somebody types at" {
    try same("fer_", style.tail("Käfer_", 4));
    try same("äfer_", style.tail("Käfer_", 5));
    try same("Käfer_", style.tail("Käfer_", 60));
    try same("", style.tail("x", 0));
}
test "in a low window no two things of a channel are in one place" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    for (0..4) |_| _ = try s.addTrack(.back);
    t.ui.view = .grid;
    var seen: usize = 0;
    for (0..60) |k| {
        t.ui.screen.resize(1200, Screen.least.h + 6 * @as(i32, @intCast(k)));
        for ([_]bool{ true, false }) |low| {
            t.ui.low = low;
            t.ui.draw(s);
            const p = grid.shape(t.ui);
            const x0 = p.area.x;
            const all = t.ui.hits[0..t.ui.count];
            for (all, 0..) |*a, i| {
                const mine = a.at.y >= p.levels and a.at.x >= x0 and switch (a.action) {
                    .knob, .next_mode, .choice, .arm, .header, .wire => true,
                    else => false,
                };
                if (!mine) continue;
                seen += 1;
                for (all[0..i]) |*b| {
                    const other = b.at.y >= p.levels and b.at.x >= x0 and switch (b.action) {
                        .knob, .next_mode, .choice, .arm, .header, .wire => true,
                        else => false,
                    };
                    if (!other) continue;
                    const apart = a.at.x >= b.at.x + b.at.w or b.at.x >= a.at.x + a.at.w or a.at.y >= b.at.y + b.at.h or b.at.y >= a.at.y + a.at.h;
                    errdefer std.debug.print("{t} and {t} at a height of {d}, {d} for the levels\n", .{ a.action, b.action, t.ui.screen.h, p.tall });
                    try expect(apart);
                }
            }
        }
    }
    try expect(seen > 1000);
}
