//! Paths as they go into a song in one file: without the name of anybody's account.
//! `out` writes them so, and `in` makes them whole again where the file is opened.
//! Only the paths in the text change, so that all else stays byte for byte.
const std = @import("std");
const Project = @import("project.zig");
const Allocator = std.mem.Allocator;

/// Before a path inside the file.
pub const inside = "pack:/";
/// Before a path under the home folder of whoever saved it.
pub const home = "~/";

pub const Places = struct {
    /// The working folder.
    folder: []const u8,
    /// The home folder of the account. Nothing if it is not known.
    home: []const u8 = "",
    /// Where sounds were and where their copies are, as `Collected.json` says.
    copies: []const Project.Moved = &.{},
};
/// What the text of a project or a list of copies says goes into the file.
pub fn out(a: Allocator, text: []const u8, p: Places) ![]u8 {
    return walk(a, text, p, .out);
}
/// The same text as it is meant in the working folder of this computer.
pub fn in(a: Allocator, text: []const u8, p: Places) ![]u8 {
    return walk(a, text, p, .in);
}
const Way = enum { out, in };
/// A sound is played. A plug-in is run, so nothing that came with the song may be one.
const What = enum { sound, plugin };

fn walk(a: Allocator, text: []const u8, p: Places, way: Way) ![]u8 {
    var all: std.ArrayList(u8) = .empty;
    errdefer all.deinit(a);
    // The key that each open object or list stands under.
    var under: [32][]const u8 = undefined;
    var depth: usize = 0;
    var key: []const u8 = "";
    var copied: usize = 0;
    var i: usize = 0;
    while (i < text.len) switch (text[i]) {
        '{', '[' => {
            if (depth < under.len) under[depth] = key;
            depth += 1;
            key = "";
            i += 1;
        },
        '}', ']' => {
            depth -|= 1;
            key = "";
            i += 1;
        },
        '"' => {
            const end = closing(text, i) orelse break;
            var j = end + 1;
            while (j < text.len and std.ascii.isWhitespace(text[j])) j += 1;
            if (j < text.len and text[j] == ':') {
                key = text[i + 1 .. end];
                i = j + 1;
                continue;
            }
            const within = if (depth > 0 and depth <= under.len) under[depth - 1] else "";
            if (whatIs(key, within)) |what| {
                if (try turned(a, text[i .. end + 1], what, p, way)) |new| {
                    defer a.free(new);
                    try all.appendSlice(a, text[copied..i]);
                    try all.appendSlice(a, new);
                    copied = end + 1;
                }
            }
            i = end + 1;
        },
        else => i += 1,
    };
    try all.appendSlice(a, text[copied..]);
    return all.toOwnedSlice(a);
}
/// The quote that ends the string which begins at `from`.
fn closing(text: []const u8, from: usize) ?usize {
    var i = from + 1;
    while (i < text.len) : (i += 1) {
        if (text[i] == '\\') i += 1 else if (text[i] == '"') return i;
    }
    return null;
}
fn whatIs(key: []const u8, within: []const u8) ?What {
    if (std.mem.eql(u8, key, "path")) return if (std.mem.eql(u8, within, "plugin")) .plugin else .sound;
    return if (std.mem.eql(u8, key, "of") or std.mem.eql(u8, key, "from")) .sound else null;
}
/// The string anew, with its quotes, or null if it stays.
fn turned(a: Allocator, quoted: []const u8, what: What, p: Places, way: Way) !?[]u8 {
    const said = std.json.parseFromSlice([]const u8, a, quoted, .{}) catch |e| return if (e == error.OutOfMemory) e else null;
    defer said.deinit();
    const path = said.value;
    const folder = std.mem.trimEnd(u8, p.folder, "/");
    const own = std.mem.trimEnd(u8, p.home, "/");
    const new: []u8 = switch (way) {
        .out => blk: {
            if (what == .sound) {
                if (below(folder, path)) |rest| break :blk try std.mem.concat(a, u8, &.{ inside, rest });
                for (p.copies) |m| if (std.mem.eql(u8, m.from, path)) if (below(folder, m.to)) |rest| break :blk try std.mem.concat(a, u8, &.{ inside, rest });
            }
            break :blk try std.mem.concat(a, u8, &.{ home, below(own, path) orelse return null });
        },
        .in => blk: {
            const mark, const base = if (what == .sound) .{ inside, folder } else .{ home, own };
            if (base.len == 0 or !std.mem.startsWith(u8, path, mark) or !stays(path[mark.len..])) return null;
            break :blk try std.mem.concat(a, u8, &.{ base, "/", path[mark.len..] });
        },
    };
    defer a.free(new);
    return try std.json.Stringify.valueAlloc(a, new, .{});
}
/// What comes after the folder, if the path is in it.
fn below(folder: []const u8, path: []const u8) ?[]const u8 {
    if (folder.len < 2 or path.len <= folder.len + 1 or path[folder.len] != '/' or !std.mem.startsWith(u8, path, folder)) return null;
    return path[folder.len + 1 ..];
}
/// Never up and out of where it is put.
fn stays(rest: []const u8) bool {
    if (rest.len == 0 or rest[0] == '/') return false;
    var parts = std.mem.splitScalar(u8, rest, '/');
    while (parts.next()) |x| if (std.mem.eql(u8, x, "..")) return false;
    return true;
}

const testing = std.testing;
test "paths leave the account behind, and come back where the song is opened" {
    const a = testing.allocator;
    const text =
        \\{"path":"/Users/ann/Packs/A 1/A Sounds/kick \"1\".wav","of":"/Users/ann/Music/loop.wav","plugin":{"path":"/Users/ann/Library/Audio/Plug-Ins/X.clap","name":"/Users/ann/no path"},"from":12,"deck":{"path":"/Volumes/Stick/a.wav"}}
    ;
    const there = Places{ .folder = "/Users/ann/Packs/A 1", .home = "/Users/ann", .copies = &.{.{ .from = "/Users/ann/Music/loop.wav", .to = "/Users/ann/Packs/A 1/A Sounds/loop.wav" }} };
    const gone = try out(a, text, there);
    defer a.free(gone);
    try testing.expectEqualStrings(
        \\{"path":"pack:/A Sounds/kick \"1\".wav","of":"pack:/A Sounds/loop.wav","plugin":{"path":"~/Library/Audio/Plug-Ins/X.clap","name":"/Users/ann/no path"},"from":12,"deck":{"path":"/Volumes/Stick/a.wav"}}
    , gone);
    const back = try in(a, gone, .{ .folder = "/Users/bo/Packs/A 2", .home = "/Users/bo" });
    defer a.free(back);
    try testing.expectEqualStrings(
        \\{"path":"/Users/bo/Packs/A 2/A Sounds/kick \"1\".wav","of":"/Users/bo/Packs/A 2/A Sounds/loop.wav","plugin":{"path":"/Users/bo/Library/Audio/Plug-Ins/X.clap","name":"/Users/ann/no path"},"from":12,"deck":{"path":"/Volumes/Stick/a.wav"}}
    , back);
}
test "a file from somebody else names no plug-in of its own and no private file of yours" {
    const a = testing.allocator;
    const text =
        \\{"plugin":{"path":"pack:/evil.clap"},"path":"~/.ssh/id","of":"pack:/../../x","from":"pack://etc/passwd"}
    ;
    const back = try in(a, text, .{ .folder = "/Users/bo/Packs/A 2", .home = "/Users/bo" });
    defer a.free(back);
    try testing.expectEqualStrings(text, back);
}
test "text that is no project stays as it is" {
    const a = testing.allocator;
    for ([_][]const u8{ "", "not json", "{\"path\":\"unfinished", "]]]{{{" }) |x| {
        const back = try out(a, x, .{ .folder = "/a/b", .home = "/c/d" });
        defer a.free(back);
        try testing.expectEqualStrings(x, back);
    }
}
