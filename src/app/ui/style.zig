//! Colors and small helpers that all parts of the window share.
const std = @import("std");
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");

pub const back = 0x0f1117;
pub const panel = 0x191c26;
pub const raised = 0x222634;
pub const deep = 0x12141c;
pub const edge = 0x2d3242;
pub const dim = 0x8a91a6;
/// What cannot be changed now.
pub const off = 0x4f566a;
pub const bright = 0xe9ecf5;
pub const red = 0xff5d73;
pub const teal = 0x45dcc0;
pub const audio = 0x4ea6ff;
pub const cv = 0xffd23f;
/// The lanes of a clip.
pub const lanes = [4]u32{ teal, 0xff9a3c, 0xa77cff, red };
pub const drums = lanes[Track.drum_lane];
const hues = [16]u32{ teal, 0xff9a3c, 0xa77cff, audio, 0xff8fd8, 0x8fdc5a, cv, red, 0x5ad1ff, 0xc5e85a, 0xff8364, 0xc9a6ff, 0x7fe8b0, 0xe0b252, 0x8fb8ff, 0xff7fa6 };
/// A track keeps its color wherever it goes. After sixteen of them they begin again,
/// first lighter and then darker.
pub const tracks = blk: {
    @setEvalBranchQuota(20_000);
    var all: [Session.max_strips]u32 = undefined;
    for (&all, 0..) |*x, i| x.* = switch (i / hues.len % 3) {
        0 => hues[i % hues.len],
        1 => Screen.mix(hues[i % hues.len], 0xffffff, 3, 8),
        else => Screen.mix(hues[i % hues.len], back, 3, 8),
    };
    break :blk all;
};

pub const Area = struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    pub fn has(a: Area, x: i32, y: i32) bool {
        return x >= a.x and y >= a.y and x < a.x + a.w and y < a.y + a.h;
    }
    pub fn cut(a: Area, b: Area) ?Area {
        const x = @max(a.x, b.x);
        const y = @max(a.y, b.y);
        const w = @min(a.x + a.w, b.x + b.w) - x;
        const h = @min(a.y + a.h, b.y + b.h) - y;
        return if (w > 0 and h > 0) .{ .x = x, .y = y, .w = w, .h = h } else null;
    }
};

/// The first letters of a text, as many as there is room for.
pub fn fit(str: []const u8, room: usize) []const u8 {
    var end: usize = 0;
    for (0..room) |_| {
        if (end >= str.len) return str;
        end += std.unicode.utf8ByteSequenceLength(str[end]) catch 1;
    }
    return str[0..@min(end, str.len)];
}
/// The end of a text, for whoever is typing it.
pub fn tail(str: []const u8, room: usize) []const u8 {
    var start = str.len;
    for (0..room) |_| {
        if (start == 0) break;
        start -= 1;
        while (start > 0 and str[start] & 0xc0 == 0x80) start -= 1;
    }
    return str[start..];
}
/// How many small letters go into so many points.
pub fn small(points: i32) usize {
    return @intCast(@max(0, @divTrunc(points, 6)));
}
pub fn body(points: i32) usize {
    return @intCast(@max(0, @divTrunc(points * 2, 13)));
}
pub fn print(buf: []u8, comptime format: []const u8, args: anytype) []const u8 {
    return std.fmt.bufPrint(buf, format, args) catch "";
}
/// The same as `fit`, but a short last word stays, such as the number of a band. It is
/// often all that tells one name from the next.
pub fn brief(buf: *[64]u8, str: []const u8, room: usize) []const u8 {
    const cut = fit(str, room);
    if (cut.len == str.len) return str;
    const last = std.mem.trimStart(u8, str[(std.mem.findScalarLast(u8, str, ' ') orelse return cut)..], " ");
    const long = std.unicode.utf8CountCodepoints(last) catch return cut;
    if (long == 0 or long > 3 or long + 3 > room) return cut;
    const first = std.mem.trimEnd(u8, fit(str, room - long - 1), " ");
    return if (first.len + 1 + last.len > buf.len) cut else print(buf, "{s} {s}", .{ first, last });
}
test "a name that is cut keeps its number" {
    var buf: [64]u8 = undefined;
    const same = std.testing.expectEqualStrings;
    try same("Crosso 2", brief(&buf, "Crossover 2", 8));
    try same("Attack 1", brief(&buf, "Attack 1", 8));
    try same("Release", brief(&buf, "Release Time", 7));
    try same("Low Hz", brief(&buf, "Low Frequency Hz", 7));
    try same("Threshol", brief(&buf, "Thresholds", 8));
    try same("Käse 12", brief(&buf, "Käsereien 12", 7));
}
/// A small triangle around a point: down for what is open, right for the rest.
pub fn arrow(g: *Screen, x: i32, y: i32, open: bool, color: u32) void {
    var i: i32 = 0;
    while (i < 8) : (i += 1) if (open) g.fine(x * 2 - 8 + i, y * 2 - 4 + i, 16 - 2 * i, 1, color) else g.fine(x * 2 - 4 + i, y * 2 - 8 + i, 1, 16 - 2 * i, color);
}
/// The color of what a module does.
pub fn colorOf(kind: Module.Kind) u32 {
    if (Module.device(kind)) return lanes[2];
    if (kind == .drums or Module.synthOf(kind) != null) return drums;
    if (kind == .grain or kind == .sh101) return lanes[1];
    return audio;
}
/// The same for a module that exists, because a plug-in may be anything.
pub fn colorFor(m: *const Module) u32 {
    return if (m.kind == .plugin) colorOfSort(m.state.plugin.sort() orelse .effect) else colorOf(m.kind);
}
pub fn colorOfSort(sort: Module.Plugin.Entry.Sort) u32 {
    return switch (sort) {
        .instrument => lanes[1],
        .effect => audio,
        .player => lanes[2],
    };
}

/// Knobs that sweep evenly in their own scale.
pub fn share(p: *const Module.Param, v: i32) f32 {
    return Module.sweepOf(p, @floatFromInt(v));
}
pub fn valueAt(p: *const Module.Param, f: f32) i32 {
    return @intFromFloat(@round(Module.sweepAt(p, f)));
}
/// A gain in percent as decibels.
pub fn decibels(percent: i32, buf: []u8) []const u8 {
    if (percent <= 0) return "-inf";
    const v = 20 * @log10(@as(f32, @floatFromInt(percent)) / 100);
    return print(buf, "{d:.1}", .{if (@abs(v) < 0.05) 0 else v});
}
test "texts are cut between letters, and areas where they overlap" {
    try std.testing.expectEqualStrings("Kä", fit("Käse", 2));
    try std.testing.expectEqualStrings("Käse", fit("Käse", 9));
    const a = Area{ .x = 0, .y = 0, .w = 10, .h = 10 };
    try std.testing.expectEqual(Area{ .x = 5, .y = 0, .w = 5, .h = 3 }, a.cut(.{ .x = 5, .y = -4, .w = 50, .h = 7 }).?);
    try std.testing.expect(a.cut(.{ .x = 10, .y = 0, .w = 5, .h = 5 }) == null);
    var buf: [16]u8 = undefined;
    try std.testing.expectEqualStrings("0.0", decibels(100, &buf));
    try std.testing.expectEqualStrings("-6.0", decibels(50, &buf));
}
