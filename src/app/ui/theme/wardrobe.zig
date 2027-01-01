//! All skins that can be chosen: the built-in ones, and behind them those that somebody
//! has made, each in a file of its own. Which one is worn is kept on this computer.
const std = @import("std");
const Label = @import("../../../rack/label.zig");
const Project = @import("../../project.zig");
const Skin = @import("skin.zig");
const Wardrobe = @This();

pub const ending = ".skin.json";
const most = 200;
const longest = 1 << 16;
/// As long as a name may get, so that there is room for it everywhere.
pub const letters = 24;
const Own = struct { skin: Skin, file: Label = .{} };
pub const Kept = struct { symbiosis_look: u32 = 1, skin: []const u8 = "", kit: []const u8 = "", knob: []const u8 = "", fader: []const u8 = "", meter: []const u8 = "", face: []const u8 = "", edge: []const u8 = "", faceplates: bool = false, rack_mode: u8 = 0 };

built: [Skin.built]Skin,
own: std.ArrayList(Own) = .empty,
alloc: std.mem.Allocator,
io: ?std.Io = null,
/// Where the own ones are. Without it they are gone when the program ends.
folder: []const u8 = "",
/// Where it is written which one is worn.
file: []const u8 = "",
/// The other thing about looks that is written there: how the rack stands.
faceplates: bool = false,
rack_mode: u8 = 0,

pub fn create(alloc: std.mem.Allocator) !*Wardrobe {
    const w = try alloc.create(Wardrobe);
    w.* = .{ .built = undefined, .alloc = alloc };
    Skin.makeAll(&w.built);
    return w;
}
pub fn destroy(w: *Wardrobe) void {
    w.own.deinit(w.alloc);
    w.alloc.destroy(w);
}
pub fn len(w: *const Wardrobe) usize {
    return w.built.len + w.own.items.len;
}
pub fn at(w: *const Wardrobe, i: usize) *const Skin {
    return if (i < w.built.len) &w.built[i] else &w.own.items[i - w.built.len].skin;
}
pub fn find(w: *const Wardrobe, name: []const u8) ?usize {
    return for (0..w.len()) |i| {
        if (std.mem.eql(u8, w.at(i).name.text(), name)) break i;
    } else null;
}
pub fn owns(w: *const Wardrobe, i: usize) bool {
    return i >= w.built.len and i < w.len();
}
/// Reads the folder anew. What is not in there is gone from the list too.
pub fn read(w: *Wardrobe) !void {
    const io = w.io orelse return;
    if (w.folder.len == 0) return;
    w.own.clearRetainingCapacity();
    var dir = std.Io.Dir.cwd().openDir(io, w.folder, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var it = dir.iterate();
    while (it.next(io) catch null) |f| {
        if (f.kind == .directory or f.name.len == 0 or f.name[0] == '.' or f.name.len > Label.room or !std.mem.endsWith(u8, f.name, ending)) continue;
        if (w.own.items.len == most) break;
        const said = dir.readFileAlloc(io, f.name, w.alloc, .limited(longest)) catch |e| if (e == error.OutOfMemory) return error.OutOfMemory else continue;
        defer w.alloc.free(said);
        var skin = parse(w.alloc, said) catch |e| if (e == error.OutOfMemory) return error.OutOfMemory else continue;
        skin.name = w.free(skin.name.text(), null);
        try w.own.append(w.alloc, .{ .skin = skin, .file = .from(f.name) });
    }
    std.mem.sort(Own, w.own.items, {}, struct {
        fn before(_: void, a: Own, b: Own) bool {
            return std.ascii.lessThanIgnoreCase(a.skin.name.text(), b.skin.name.text());
        }
    }.before);
}
pub fn parse(alloc: std.mem.Allocator, said: []const u8) !Skin {
    const p = std.json.parseFromSlice(Skin.Text, alloc, said, .{ .ignore_unknown_fields = true }) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else error.NoSkin;
    defer p.deinit();
    return Skin.heard(&p.value);
}
/// A name that no other one has. It may keep the one that it has itself.
pub fn free(w: *const Wardrobe, wish: []const u8, but: ?usize) Label {
    var base = short(wish, letters);
    if (base.len == 0) base = .from("My skin");
    var name = base;
    var k: usize = 2;
    while (true) : (k += 1) {
        const taken = for (0..w.len()) |i| {
            if (i != but and std.ascii.eqlIgnoreCase(w.at(i).name.text(), name.text())) break true;
        } else false;
        if (!taken) return name;
        var buf: [Label.room]u8 = undefined;
        name = .from(std.fmt.bufPrint(&buf, "{s} {d}", .{ short(base.text(), letters - 4).text(), k }) catch unreachable);
    }
}
fn short(text: []const u8, room: usize) Label {
    var l = Label.from(std.mem.trim(u8, text, " "));
    while (l.len > room) l.shorten();
    return .from(std.mem.trim(u8, l.text(), " "));
}
/// A new own one, and where it is. It has no file yet if there is no folder.
pub fn add(w: *Wardrobe, from: *const Skin, name: []const u8) !usize {
    if (w.own.items.len == most) return error.TooManySkins;
    var skin = from.*;
    skin.group = .own;
    skin.name = w.free(name, null);
    try w.own.append(w.alloc, .{ .skin = skin });
    errdefer _ = w.own.pop();
    try w.write(w.len() - 1);
    return w.len() - 1;
}
/// The same without its file, for as long as somebody still moves something.
pub fn hold(w: *Wardrobe, i: usize, skin: *const Skin) void {
    const own = &w.own.items[i - w.built.len].skin;
    const name = own.name;
    own.* = skin.*;
    own.name = name;
    own.group = .own;
}
/// Changes an own one, with its file.
pub fn put(w: *Wardrobe, i: usize, skin: *const Skin) !void {
    if (!w.owns(i)) return error.NoSkin;
    const own = &w.own.items[i - w.built.len];
    const name = if (std.mem.eql(u8, own.skin.name.text(), skin.name.text())) skin.name else w.free(skin.name.text(), i);
    own.skin = skin.*;
    own.skin.name = name;
    own.skin.group = .own;
    try w.write(i);
}
fn write(w: *Wardrobe, i: usize) !void {
    const io = w.io orelse return;
    if (w.folder.len == 0) return;
    const own = &w.own.items[i - w.built.len];
    var arena = std.heap.ArenaAllocator.init(w.alloc);
    defer arena.deinit();
    const a = arena.allocator();
    try std.Io.Dir.cwd().createDirPath(io, w.folder);
    // Its file keeps its name, so that nothing is left behind.
    if (own.file.len == 0) own.file = try w.nameFor(a, io, own.skin.name.text());
    const said = try std.json.Stringify.valueAlloc(a, try own.skin.told(a), .{ .whitespace = .indent_2, .emit_null_optional_fields = false });
    try Project.save(io, a, try std.fs.path.join(a, &.{ w.folder, own.file.text() }), said);
}
fn nameFor(w: *const Wardrobe, a: std.mem.Allocator, io: std.Io, name: []const u8) !Label {
    const plain = try a.dupe(u8, name);
    for (plain, 0..) |*c, i| if (c.* == '/' or c.* == ':' or c.* == '\\' or c.* == '.' and i == 0) {
        c.* = '-';
    };
    var k: usize = 1;
    while (true) : (k += 1) {
        const file = if (k == 1) try std.mem.concat(a, u8, &.{ plain, ending }) else try std.fmt.allocPrint(a, "{s} {d}{s}", .{ plain, k, ending });
        std.Io.Dir.cwd().access(io, try std.fs.path.join(a, &.{ w.folder, file }), .{}) catch |e| return if (e == error.FileNotFound) .from(file) else e;
    }
}
/// Takes an own one away, with its file.
pub fn remove(w: *Wardrobe, i: usize) !void {
    if (!w.owns(i)) return;
    const own = w.own.items[i - w.built.len];
    if (w.io) |io| if (own.file.len > 0) {
        const path = try std.fs.path.join(w.alloc, &.{ w.folder, own.file.text() });
        defer w.alloc.free(path);
        std.Io.Dir.cwd().deleteFile(io, path) catch |e| if (e != error.FileNotFound) return e;
    };
    _ = w.own.orderedRemove(i - w.built.len);
}
/// Takes a file that somebody has got from someone else, as a new one.
pub fn import(w: *Wardrobe, path: []const u8) !usize {
    const io = w.io orelse return error.NoSkin;
    const said = std.Io.Dir.cwd().readFileAlloc(io, path, w.alloc, .limited(longest)) catch |e| return if (e == error.OutOfMemory) e else error.NoSkin;
    defer w.alloc.free(said);
    const skin = try parse(w.alloc, said);
    for (w.built.len..w.len()) |i| if (skin.same(w.at(i))) return i;
    return w.add(&skin, skin.name.text());
}

/// What was worn the last time, with its own parts. Null if nothing is known.
pub fn last(w: *const Wardrobe) ?Skin {
    const io = w.io orelse return null;
    if (w.file.len == 0) return null;
    const said = std.Io.Dir.cwd().readFileAlloc(io, w.file, w.alloc, .limited(longest)) catch return null;
    defer w.alloc.free(said);
    const p = std.json.parseFromSlice(Kept, w.alloc, said, .{ .ignore_unknown_fields = true }) catch return null;
    defer p.deinit();
    var skin = w.at(w.find(p.value.skin) orelse return null).*;
    skin.kit = std.meta.stringToEnum(@TypeOf(skin.kit), p.value.kit) orelse skin.kit;
    inline for (.{ "knob", "fader", "meter", "face", "edge" }) |f| {
        const to = &@field(skin.parts, f);
        to.* = std.meta.stringToEnum(@TypeOf(to.*), @field(p.value, f)) orelse to.*;
    }
    return skin;
}
/// Read the last rack view, including skins that saved only the panel orientation.
pub fn stoodInPlates(w: *Wardrobe) bool {
    const io = w.io orelse return false;
    if (w.file.len == 0) return false;
    const said = std.Io.Dir.cwd().readFileAlloc(io, w.file, w.alloc, .limited(longest)) catch return false;
    defer w.alloc.free(said);
    const p = std.json.parseFromSlice(Kept, w.alloc, said, .{ .ignore_unknown_fields = true }) catch return false;
    defer p.deinit();
    w.rack_mode = p.value.rack_mode;
    return w.rack_mode == 0 and p.value.faceplates;
}
pub fn remember(w: *const Wardrobe, skin: *const Skin) !void {
    const io = w.io orelse return;
    if (w.file.len == 0) return;
    const said = try std.json.Stringify.valueAlloc(w.alloc, Kept{ .skin = skin.name.text(), .kit = @tagName(skin.kit), .knob = @tagName(skin.parts.knob), .fader = @tagName(skin.parts.fader), .meter = @tagName(skin.parts.meter), .face = @tagName(skin.parts.face), .edge = @tagName(skin.parts.edge), .faceplates = w.faceplates, .rack_mode = w.rack_mode }, .{});
    defer w.alloc.free(said);
    if (std.fs.path.dirname(w.file)) |parent| try std.Io.Dir.cwd().createDirPath(io, parent);
    try Project.save(io, w.alloc, w.file, said);
}

const expect = std.testing.expect;
test "own skins are kept in files, found again and remembered, and names stay apart" {
    const a = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const folder = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/Skins", .{tmp.sub_path});
    defer a.free(folder);
    const file = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/deep/look.json", .{tmp.sub_path});
    defer a.free(file);
    const w = try Wardrobe.create(a);
    defer w.destroy();
    w.io = io;
    w.folder = folder;
    w.file = file;
    try w.read();
    try expect(w.len() == Skin.built and w.last() == null);
    const tropical = w.find("Tropical").?;
    const mine = try w.add(w.at(tropical), "tropical");
    try std.testing.expectEqualStrings("tropical 2", w.at(mine).name.text());
    var skin = w.at(mine).*;
    skin.set(.teal, 0x123456);
    skin.name = .from("../My/Beach: a very long name for a skin");
    skin.parts.knob = .ivory;
    try w.put(mine, &skin);
    try expect(w.at(mine).name.len <= letters and w.at(mine).get(.teal) == 0x123456);
    // A built-in one stays as it is.
    try std.testing.expectError(error.NoSkin, w.put(tropical, &skin));
    try w.remove(tropical);
    try expect(w.find("Tropical").? == tropical);
    // The file is still called what it was called first.
    try tmp.dir.access(io, "Skins/tropical 2.skin.json", .{});
    try w.remember(&skin);
    var worn = w.at(mine).*;
    worn.kit = .toy;
    worn.parts.meter = .eye;
    w.rack_mode = 2;
    try w.remember(&worn);
    w.rack_mode = 0;
    try expect(!w.stoodInPlates() and w.rack_mode == 2);
    // What cannot be read is passed over.
    try tmp.dir.writeFile(io, .{ .sub_path = "Skins/bad.skin.json", .data = "{" });
    try tmp.dir.writeFile(io, .{ .sub_path = "Skins/red.skin.json", .data = "{\"name\":\"Red\",\"colors\":{\"back\":\"red\"}}" });
    try tmp.dir.writeFile(io, .{ .sub_path = "Skins/twin.skin.json", .data = "{\"name\":\"Winter\",\"colors\":{\"back\":\"#ffffff\"}}" });
    try w.read();
    try expect(w.len() == Skin.built + 2 and w.find("Winter 2") != null);
    const back = w.last().?;
    try expect(back.same(&worn) and back.parts.meter == .eye and back.get(.teal) == 0x123456);
    // The same file again is no second one, and another program's file is none at all.
    const path = try std.fs.path.join(a, &.{ folder, "tropical 2.skin.json" });
    defer a.free(path);
    const before = w.len();
    try expect(w.find(back.name.text()).? == try w.import(path) and w.len() == before);
    const bad = try std.fs.path.join(a, &.{ folder, "bad.skin.json" });
    defer a.free(bad);
    try std.testing.expectError(error.NoSkin, w.import(bad));
    try w.remove(w.find(back.name.text()).?);
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(io, "Skins/tropical 2.skin.json", .{}));
    // What was worn is gone, so the usual one is back.
    try expect(w.last() == null);
}
