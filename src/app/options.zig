//! What is exported, and how. These choices belong to the project. A file keeps
//! them under their names, so that it survives new ones.
const std = @import("std");
const Label = @import("../rack/label.zig");
const Session = @import("session.zig");
const Writer = @import("writer.zig");
const Options = @This();

pub const Id = enum { what, from, to, bars, tail, files, stems, format, bits, rate, level, dither, fade_in, fade_out, tags };
/// The clips that play, some scenes one after the other, the open clip all by
/// itself, whatever is played from now on, all of the timeline, or its loop.
pub const What = enum(i32) { playing, scenes, clip, live, timeline, loop };
pub const Files = enum(i32) { master, stems, both };
/// What has a file of its own: whatever goes into the master, so that a group is one
/// file, every single track, or the voice, the drums, the bass and the rest.
pub const Stems = enum(i32) { groups, tracks, roles };
/// The longest clip decides.
pub const auto = 0;
/// What follows the last bar: so many seconds, or as long as something sounds. A
/// loop has its own echoes at its beginning instead.
pub const quiet = -1;
pub const loop = -2;
/// The sound keeps the level that it has.
pub const same_level = 1;
/// From here on down it is not the highest peak that counts, but how loud it is.
pub const loudest = -9;
/// No peak goes over this then, not even between two frames.
pub const ceiling = -1;

const Choice = struct { name: []const u8, values: []const i32, words: []const []const u8, initial: usize = 0 };
fn numbers(comptime values: []const i32, comptime shape: []const u8, comptime first: ?[]const u8) []const []const u8 {
    return comptime blk: {
        var words: [values.len][]const u8 = undefined;
        for (&words, values, 0..) |*w, v, i| w.* = if (i == 0 and first != null) first.? else std.fmt.comptimePrint(shape, .{v});
        const done = words;
        break :blk &done;
    };
}
const rows = blk: {
    var a: [Session.scenes]i32 = undefined;
    for (&a, 1..) |*x, i| x.* = i;
    const done = a;
    break :blk &done;
};
const lengths = &[_]i32{ auto, 1, 2, 3, 4, 5, 6, 7, 8, 12, 16, 24, 32, 48, 64, 96, 128, 192, 256 };
/// Thousandths of a second.
const fades = &[_]i32{ 0, 5, 20, 100, 250, 500, 1000, 2000, 4000, 8000, 16000 };
const fade_words = &[_][]const u8{ "Off", "5 ms", "20 ms", "0.1 s", "0.25 s", "0.5 s", "1 s", "2 s", "4 s", "8 s", "16 s" };
const off_on = &[_][]const u8{ "Off", "On" };

pub fn about(id: Id) Choice {
    return switch (id) {
        .what => .{ .name = "WHAT", .values = &.{ 0, 4, 5, 1, 2, 3 }, .words = &.{ "What plays", "Timeline", "The loop", "Scenes", "Open clip", "Live" } },
        .from => .{ .name = "FROM", .values = rows, .words = numbers(rows, "Scene {d}", null) },
        .to => .{ .name = "TO", .values = rows, .words = numbers(rows, "Scene {d}", null), .initial = rows.len - 1 },
        .bars => .{ .name = "BARS", .values = lengths, .words = numbers(lengths, "{d}", "Auto") },
        .tail => .{ .name = "TAIL", .values = &.{ quiet, 0, 1, 2, 4, 8, loop }, .words = &.{ "Till quiet", "None", "1 s", "2 s", "4 s", "8 s", "Loop" } },
        .files => .{ .name = "FILES", .values = &.{ 0, 1, 2 }, .words = &.{ "Master", "Stems", "Both" } },
        .stems => .{ .name = "STEMS", .values = &.{ 0, 1, 2 }, .words = &.{ "Groups", "Tracks", "Roles" } },
        .format => .{ .name = "FORMAT", .values = &.{ 0, 1, 2, 3, 4 }, .words = &.{ "WAV", "AIFF", "FLAC", "M4A ALAC", "M4A AAC" } },
        .bits => .{ .name = "BITS", .values = &.{ 16, 24, 32 }, .words = &.{ "16", "24", "32 float" }, .initial = 1 },
        .rate => .{ .name = "RATE", .values = &.{ 44100, 48000, 88200, 96000 }, .words = &.{ "44.1 kHz", "48 kHz", "88.2 kHz", "96 kHz" }, .initial = 1 },
        .level => .{ .name = "LEVEL", .values = &.{ same_level, 0, -1, -3, -6, loudest, -14, -16, -23 }, .words = &.{ "As it is", "Peak 0 dB", "Peak -1 dB", "Peak -3 dB", "Peak -6 dB", "-9 LUFS", "-14 LUFS", "-16 LUFS", "-23 LUFS" } },
        .dither => .{ .name = "DITHER", .values = &.{ 0, 1 }, .words = off_on, .initial = 1 },
        .fade_in => .{ .name = "FADE IN", .values = fades, .words = fade_words },
        .fade_out => .{ .name = "FADE OUT", .values = fades, .words = fade_words },
        .tags => .{ .name = "TAGS", .values = &.{ 0, 1 }, .words = off_on, .initial = 1 },
    };
}

/// Which of its values each of them has.
picked: std.EnumArray(Id, u8) = blk: {
    var a = std.EnumArray(Id, u8).initFill(0);
    for (std.enums.values(Id)) |id| a.set(id, about(id).initial);
    break :blk a;
},
/// What the files are called. If it is empty, the project gives its name.
name: Label = .{},

pub fn get(o: *const Options, id: Id) i32 {
    return about(id).values[o.picked.get(id)];
}
pub fn word(o: *const Options, id: Id) []const u8 {
    return about(id).words[o.picked.get(id)];
}
/// False if there is no such value.
pub fn set(o: *Options, id: Id, value: i32) bool {
    const i = std.mem.findScalar(i32, about(id).values, value) orelse return false;
    o.picked.set(id, @intCast(i));
    return true;
}
/// The next one or the one before, and around.
pub fn turn(o: *Options, id: Id, by: i32) void {
    const n: i32 = @intCast(about(id).values.len);
    o.picked.set(id, @intCast(@mod(@as(i32, o.picked.get(id)) + by, n)));
}
pub fn same(a: *const Options, b: *const Options) bool {
    return std.meta.eql(a.picked, b.picked) and std.mem.eql(u8, a.name.text(), b.name.text());
}

/// Takes a choice as words, like "tail=2", "tail=till-quiet" or "fade-in=0.5".
/// The value is one of the words, or how that ends, or only the number in it.
/// False if there is no such choice.
pub fn read(o: *Options, text: []const u8) bool {
    const at = std.mem.findScalar(u8, text, '=') orelse return false;
    var bufs: [2][longest]u8 = undefined;
    if (text.len - at - 1 > longest) return false;
    const want = plain(&bufs[0], text[at + 1 ..], .bare);
    if (want.len == 0) return false;
    for (std.enums.values(Id)) |id| if (alike(@tagName(id), text[0..at])) {
        const words = about(id).words;
        for ([_]Shape{ .bare, .number, .bare }, 0..) |shape, rule| for (words, 0..) |w, i| {
            const have = plain(&bufs[1], w, shape);
            if (!(if (rule < 2) std.mem.eql(u8, have, want) else std.mem.endsWith(u8, have, want))) continue;
            o.picked.set(id, @intCast(i));
            return true;
        };
        return false;
    };
    return false;
}
fn alike(name: []const u8, text: []const u8) bool {
    if (name.len != text.len) return false;
    for (name, text) |a, b| if (a != std.ascii.toLower(b) and !(a == '_' and b == '-')) return false;
    return true;
}
const longest = 16;
/// With dashes for its spaces, with neither, or only the number in it.
const Shape = enum { dashes, bare, number };
/// How a word is typed: in small letters and without the space before a unit.
fn plain(buf: *[longest]u8, w: []const u8, shape: Shape) []const u8 {
    var n: usize = 0;
    for (w, 0..) |c, i| {
        const next = if (i + 1 < w.len) w[i + 1] else ' ';
        // Before a number it is a minus.
        const parts = c == ' ' or c == '-' and !std.ascii.isDigit(next);
        const keeps = switch (shape) {
            .dashes => !parts or i > 0 and std.ascii.isAlphabetic(w[i - 1]) and std.ascii.isAlphabetic(next),
            .bare => !parts,
            .number => std.ascii.isDigit(c) or c == '.' or c == '-',
        };
        if (!keeps) continue;
        buf[n] = if (parts) '-' else std.ascii.toLower(c);
        n += 1;
    }
    return buf[0..n];
}
/// All of them, for whoever writes them as words. Without a window nobody plays,
/// so that nothing can be recorded live, which is the last thing to export.
pub fn tell(to: *std.Io.Writer) !void {
    for (std.enums.values(Id)) |id| {
        const c = about(id);
        const words = c.words[0 .. c.words.len - @intFromBool(id == .what)];
        try to.print("  {t}=", .{id});
        // Long lists only count.
        const few = words.len <= 12;
        for (if (few) words else words[0..2], 0..) |w, i| {
            var buf: [longest]u8 = undefined;
            try to.print("{s}{s}", .{ if (i > 0) "|" else "", plain(&buf, w, if (id == .from or id == .to) .number else .dashes) });
        }
        if (!few) try to.print(" to {d}", .{c.values[c.values.len - 1]});
        try to.writeAll("\n");
    }
}

pub fn what(o: *const Options) What {
    return @fromBackingInt(o.get(.what));
}
pub fn files(o: *const Options) Files {
    return @fromBackingInt(o.get(.files));
}
pub fn stems(o: *const Options) Stems {
    return @fromBackingInt(o.get(.stems));
}
pub fn format(o: *const Options) Writer.Format {
    return @fromBackingInt(@intCast(o.get(.format)));
}
/// What the format makes of the choice.
pub fn bits(o: *const Options) u8 {
    return o.format().bitsFor(@intCast(o.get(.bits)));
}
pub fn rate(o: *const Options) u32 {
    return o.format().rateFor(@intCast(o.get(.rate)));
}
/// It goes round without a gap. What is played live does not.
pub fn loops(o: *const Options) bool {
    return o.get(.tail) == loop and o.what() != .live;
}
/// Whether a choice changes anything as the others are now.
pub fn matters(o: *const Options, id: Id) bool {
    return switch (id) {
        .from, .to => o.what() == .scenes,
        .stems => o.files() != .master,
        .bits => o.format() != .aac,
        // The audio device decides.
        .rate => o.what() != .live,
        .dither => o.bits() == 16,
        .fade_in, .fade_out => !o.loops(),
        else => true,
    };
}
/// What it comes to: a format may not have what was chosen.
pub fn says(o: *const Options, id: Id) []const u8 {
    const v: i32 = switch (id) {
        .bits => o.bits(),
        .rate => @intCast(o.rate()),
        else => return o.word(id),
    };
    const c = about(id);
    return c.words[std.mem.findScalar(i32, c.values, v) orelse return o.word(id)];
}

test "every choice has a word for each of its values, and goes around" {
    var o = Options{};
    for (std.enums.values(Id)) |id| {
        const c = about(id);
        try std.testing.expectEqual(c.values.len, c.words.len);
        try std.testing.expect(c.initial < c.values.len and c.name.len <= 8);
        const first = o.get(id);
        for (0..c.values.len) |_| {
            o.turn(id, 1);
            try std.testing.expect(o.word(id).len <= 11);
        }
        try std.testing.expectEqual(first, o.get(id));
        o.turn(id, -1);
        try std.testing.expect(o.get(id) != first);
        try std.testing.expect(!o.same(&.{}));
        try std.testing.expect(o.set(id, first) and !o.set(id, 12345));
        try std.testing.expect(o.same(&.{}));
    }
    try std.testing.expectEqualStrings("Scene 16", o.word(.to));
    o.name = .from("Song");
    try std.testing.expect(!o.same(&.{}));
}
test "choices are read as words" {
    var o = Options{};
    const Case = struct { []const u8, Id, i32 };
    for ([_]Case{
        .{ "what=clip", .what, 2 },     .{ "WHAT=Scenes", .what, 1 },      .{ "what=plays", .what, 0 },       .{ "from=1", .from, 1 },              .{ "to=11", .to, 11 },
        .{ "what=timeline", .what, 4 }, .{ "what=loop", .what, 5 },        .{ "what=live", .what, 3 },        .{ "what=the-loop", .what, 5 },       .{ "what=theloop", .what, 5 },
        .{ "bars=auto", .bars, auto },  .{ "bars=1", .bars, 1 },           .{ "tail=quiet", .tail, quiet },   .{ "tail=Till-Quiet", .tail, quiet }, .{ "tail=2", .tail, 2 },
        .{ "tail=2s", .tail, 2 },       .{ "tail=loop", .tail, loop },     .{ "format=aac", .format, 4 },     .{ "format=alac", .format, 3 },       .{ "bits=32", .bits, 32 },
        .{ "rate=44.1", .rate, 44100 }, .{ "rate=48kHz", .rate, 48000 },   .{ "level=-1", .level, -1 },       .{ "level=0", .level, 0 },            .{ "level=asitis", .level, same_level },
        .{ "level=-14", .level, -14 },  .{ "level=-23lufs", .level, -23 }, .{ "fade-in=0.5", .fade_in, 500 }, .{ "fade_out=20", .fade_out, 20 },    .{ "dither=off", .dither, 0 },
        .{ "tags=on", .tags, 1 },       .{ "files=both", .files, 2 },      .{ "stems=tracks", .stems, 1 },
    }) |c| {
        errdefer std.debug.print("{s}\n", .{c[0]});
        try std.testing.expect(o.read(c[0]));
        try std.testing.expectEqual(c[2], o.get(c[1]));
    }
    // Every word can be typed as the list writes it.
    for (std.enums.values(Id)) |id| for (about(id).words, 0..) |w, i| for ([_]Shape{ .dashes, .bare }) |shape| {
        var word_buf: [longest]u8 = undefined;
        var line: [48]u8 = undefined;
        try std.testing.expect(o.read(try std.fmt.bufPrint(&line, "{t}={s}", .{ id, plain(&word_buf, w, shape) })));
        try std.testing.expectEqual(i, o.picked.get(id));
    };
    const before = o;
    for ([_][]const u8{ "tail", "tail=", "tail=-", "=2", "tail=3", "level=1", "rate=22", "color=2", "bars=0", "what=a-word-that-is-far-too-long" }) |bad| try std.testing.expect(!o.read(bad));
    try std.testing.expect(o.same(&before));
    var buf: [2048]u8 = undefined;
    var to = std.Io.Writer.fixed(&buf);
    try tell(&to);
    try std.testing.expect(std.mem.find(u8, to.buffered(), "  tail=till-quiet|none|1s|2s|4s|8s|loop\n") != null);
    try std.testing.expect(std.mem.find(u8, to.buffered(), "  bars=auto|1 to 256\n") != null);
    try std.testing.expect(std.mem.startsWith(u8, to.buffered(), "  what=what-plays|timeline|the-loop|scenes|open-clip\n"));
}
test "a format takes the nearest that it can do" {
    var o = Options{};
    try std.testing.expect(o.set(.bits, 32) and o.set(.rate, 96000));
    const Case = struct { Writer.Format, u8, u32, []const u8, []const u8 };
    for ([_]Case{
        .{ .wav, 32, 96000, "32 float", "96 kHz" },
        .{ .aiff, 32, 96000, "32 float", "96 kHz" },
        .{ .flac, 24, 96000, "24", "96 kHz" },
        .{ .alac, 24, 96000, "24", "96 kHz" },
        .{ .aac, 32, 48000, "32 float", "48 kHz" },
    }) |c| {
        try std.testing.expect(o.set(.format, @backingInt(c[0])));
        try std.testing.expectEqual(c[1], o.bits());
        try std.testing.expectEqual(c[2], o.rate());
        try std.testing.expectEqualStrings(c[3], o.says(.bits));
        try std.testing.expectEqualStrings(c[4], o.says(.rate));
    }
    try std.testing.expect(o.set(.rate, 88200) and o.rate() == 44100);
    try std.testing.expect(!o.matters(.stems) and o.set(.files, 1) and o.matters(.stems));
    try std.testing.expect(!o.matters(.bits) and !o.matters(.dither) and !o.matters(.from) and o.matters(.fade_in));
    try std.testing.expect(o.set(.format, 0) and o.set(.bits, 16) and o.set(.what, 1) and o.set(.tail, loop));
    try std.testing.expect(o.matters(.bits) and o.matters(.dither) and o.matters(.from) and !o.matters(.fade_in));
    try std.testing.expect(o.set(.what, 3) and !o.matters(.rate) and o.matters(.fade_in));
}
