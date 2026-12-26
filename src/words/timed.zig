//! Words with times, for players, subtitles and stages: LRC, SRT and WebVTT.
const std = @import("std");

/// A syllable, from second to second.
pub const Item = struct {
    from: f64,
    to: f64,
    text: []const u8,
    /// The word goes on.
    more: bool = false,
    /// A line ends behind it.
    last: bool = false,
};
pub const Form = enum {
    lrc,
    srt,
    vtt,
    txt,
    pub fn extension(f: Form) []const u8 {
        return @tagName(f);
    }
};
/// One line, and never longer than somebody can read at a glance.
pub fn lineEnd(items: []const Item, from: usize) usize {
    var letters: usize = 0;
    for (items[from..], from..) |x, i| {
        letters += x.text.len + 1;
        if (x.last or i + 1 == items.len) return i + 1;
        // Without any lines, a long pause ends one, and so does the edge of the screen.
        if (!x.more and (items[i + 1].from - x.to > 1.5 or letters > 60)) return i + 1;
    }
    return items.len;
}
fn lrc(w: *std.Io.Writer, t: f64, open: u8, close: u8) !void {
    const c: u64 = @intFromFloat(@round(@max(0, t) * 100));
    try w.print("{c}{d:0>2}:{d:0>2}.{d:0>2}{c}", .{ open, c / 6000, c / 100 % 60, c % 100, close });
}
fn clock(w: *std.Io.Writer, t: f64, point: u8) !void {
    const c: u64 = @intFromFloat(@round(@max(0, t) * 1000));
    try w.print("{d:0>2}:{d:0>2}:{d:0>2}{c}{d:0>3}", .{ c / 3600000, c / 60000 % 60, c / 1000 % 60, point, c % 1000 });
}
fn plain(w: *std.Io.Writer, items: []const Item) !void {
    for (items, 0..) |x, i| {
        try w.writeAll(x.text);
        if (!x.more and i + 1 < items.len) try w.writeByte(' ');
    }
}
/// The syllables have to be in the order of their times.
pub fn write(alloc: std.mem.Allocator, items: []const Item, title: []const u8, form: Form) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(alloc);
    errdefer out.deinit();
    const w = &out.writer;
    switch (form) {
        .lrc => try w.print("[ti:{s}]\n[re:Symbiosis]\n", .{title}),
        .vtt => try w.writeAll("WEBVTT\n\n"),
        else => {},
    }
    var i: usize = 0;
    var n: usize = 0;
    while (i < items.len) {
        const end = lineEnd(items, i);
        const line = items[i..end];
        n += 1;
        // It stays until the next one comes, but not through a long pause.
        const until = @max(line[line.len - 1].to, @min(line[line.len - 1].to + 1, if (end < items.len) items[end].from else line[line.len - 1].to + 1));
        switch (form) {
            .lrc => {
                try lrc(w, line[0].from, '[', ']');
                // Players that know nothing of words leave these out.
                var fresh = true;
                for (line, 0..) |x, k| {
                    if (fresh) try lrc(w, x.from, '<', '>');
                    try w.writeAll(x.text);
                    fresh = !x.more;
                    if (fresh and k + 1 < line.len) try w.writeByte(' ');
                }
                try lrc(w, line[line.len - 1].to, '<', '>');
            },
            .srt, .vtt => {
                if (form == .srt) try w.print("{d}\n", .{n});
                const point: u8 = if (form == .srt) ',' else '.';
                try clock(w, line[0].from, point);
                try w.writeAll(" --> ");
                try clock(w, until, point);
                try w.writeByte('\n');
                try plain(w, line);
                try w.writeByte('\n');
            },
            .txt => try plain(w, line),
        }
        try w.writeByte('\n');
        i = end;
    }
    return out.toOwnedSlice();
}

/// The lines of an LRC file without their times. What it says about itself is left out.
pub fn bare(alloc: std.mem.Allocator, text: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    var lines = std.mem.splitScalar(u8, if (std.mem.startsWith(u8, text, "\xef\xbb\xbf")) text[3..] else text, '\n');
    while (lines.next()) |raw| {
        var rest = std.mem.trim(u8, raw, " \t\r");
        var tagged = false;
        while (rest.len > 1 and rest[0] == '[') {
            const end = std.mem.findScalar(u8, rest, ']') orelse break;
            // [ar:Somebody] is a tag, and [Chorus] is a heading.
            if (std.mem.findScalar(u8, rest[0..end], ':') == null) break;
            tagged = tagged or !std.ascii.isDigit(rest[1]);
            rest = std.mem.trimStart(u8, rest[end + 1 ..], " ");
        }
        if (tagged and rest.len == 0) continue;
        while (rest.len > 0) {
            const start = std.mem.findScalar(u8, rest, '<') orelse rest.len;
            try out.appendSlice(alloc, rest[0..start]);
            rest = rest[start..];
            if (rest.len == 0) break;
            const end = std.mem.findScalar(u8, rest, '>') orelse 0;
            const time = end > 1 and std.ascii.isDigit(rest[1]);
            if (!time) try out.append(alloc, '<');
            rest = rest[if (time) end + 1 else 1..];
        }
        while (out.items.len > 0 and out.items[out.items.len - 1] == ' ') out.items.len -= 1;
        try out.append(alloc, '\n');
    }
    out.items.len = std.mem.trimEnd(u8, out.items, "\n").len;
    return out.toOwnedSlice(alloc);
}

const alloc_t = std.testing.allocator;
test "lines are written with their times" {
    const items = [_]Item{
        .{ .from = 1, .to = 1.5, .text = "Neon" },
        .{ .from = 1.5, .to = 2, .text = "cit", .more = true },
        .{ .from = 2, .to = 2.5, .text = "y,", .last = true },
        .{ .from = 63.999, .to = 64.2, .text = "wake!" },
    };
    const cases = [_]struct { Form, []const u8 }{
        .{ .lrc, "[ti:Song]\n[re:Symbiosis]\n[00:01.00]<00:01.00>Neon <00:01.50>city,<00:02.50>\n[01:04.00]<01:04.00>wake!<01:04.20>\n" },
        .{ .srt, "1\n00:00:01,000 --> 00:00:03,500\nNeon city,\n\n2\n00:01:03,999 --> 00:01:05,200\nwake!\n\n" },
        .{ .vtt, "WEBVTT\n\n00:00:01.000 --> 00:00:03.500\nNeon city,\n\n00:01:03.999 --> 00:01:05.200\nwake!\n\n" },
        .{ .txt, "Neon city,\nwake!\n" },
    };
    for (cases) |x| {
        const got = try write(alloc_t, &items, "Song", x[0]);
        defer alloc_t.free(got);
        try std.testing.expectEqualStrings(x[1], got);
    }
    const none = try write(alloc_t, &.{}, "", .txt);
    defer alloc_t.free(none);
    try std.testing.expect(none.len == 0);
}
test "the times of a file are left out, and its headings stay" {
    const got = try bare(alloc_t, "[ar:Me]\r\n[00:01.00][00:09.00]<00:01.00>Neon <00:01.50>city,<00:02.50>\r\n\n[Chorus]\n[00:12.00]I <3 you\n\n");
    defer alloc_t.free(got);
    try std.testing.expectEqualStrings("Neon city,\n\n[Chorus]\nI <3 you", got);
}
