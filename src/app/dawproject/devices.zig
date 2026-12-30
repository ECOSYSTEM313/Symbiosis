//! Plug-ins in an exchange file: the current state of those in a song goes out, and
//! on the way in, a device finds the installed plug-in that it means. Only what this
//! computer has listed itself can match, never a path in the file. Nothing is loaded
//! here. Main thread only.
const std = @import("std");
const Module = @import("../../rack/module.zig");
const Plugin = Module.Plugin;
const Archive = @import("archive.zig");
const Xml = @import("xml.zig");
const Allocator = std.mem.Allocator;
const Entries = std.ArrayList(Archive.Entry);

/// The host keeps a length followed by the two native VST3 state streams.
/// The preset container stores them separately, with its directory at the end.
fn preset(a: Allocator, id: Plugin.Vst3.Id, state: []const u8) !?[]const u8 {
    if (state.len < 4) return null;
    const component: usize = std.mem.readInt(u32, state[0..4], .little);
    const payload = state[4..];
    if (component == 0 or component > payload.len) return null;
    const have_controller = component != payload.len;
    const directory = 48 + payload.len;
    const count: u32 = if (have_controller) 2 else 1;
    const file = try a.alloc(u8, directory + 8 + 20 * count);
    var w = std.Io.Writer.fixed(file);
    try w.writeAll("VST3");
    try w.writeInt(u32, 1, .little);
    try w.writeAll(&std.fmt.bytesToHex(id, .upper));
    try w.writeInt(u64, directory, .little);
    try w.writeAll(payload);
    try w.writeAll("List");
    try w.writeInt(u32, count, .little);
    try w.writeAll("Comp");
    try w.writeInt(u64, 48, .little);
    try w.writeInt(u64, component, .little);
    if (have_controller) {
        try w.writeAll("Cont");
        try w.writeInt(u64, 48 + component, .little);
        try w.writeInt(u64, payload.len - component, .little);
    }
    return file;
}

fn identifier(a: Allocator, id: *const Plugin.Id) ![]const u8 {
    // The DAWproject reference specifies the dashed UUID for VST3. For
    // Audio Units use the 24 hex digits of type, subtype and manufacturer.
    if (id.* != .vst3) return id.text(a);
    const h = std.fmt.bytesToHex(id.vst3, .lower);
    return std.fmt.allocPrint(a, "{s}-{s}-{s}-{s}-{s}", .{ h[0..8], h[8..12], h[12..16], h[16..20], h[20..32] });
}

/// An installed plug-in that a device in the file stands for.
pub const Wanted = struct {
    entry: *const Plugin.Entry,
    /// As the plug-in takes it. Null if the file has none that it can take.
    state: ?[]const u8,
    off: bool,
};
/// Prefer the device the musician placed on the track. A VST3 preset
/// can identify it when the XML omits a usable ID, but a stale preset
/// from another device must not change which plug-in gets launched.
fn idOf(a: Allocator, dev: *const Xml.Node, data: ?[]const u8) !?Plugin.Id {
    const said = dev.get("deviceID");
    if (dev.is("ClapPlugin")) return Plugin.Id.parse(.clap, said);
    if (dev.is("AuPlugin")) return Plugin.Id.parse(.unit, said);
    if (!dev.is("Vst3Plugin")) return null;
    if (Plugin.Id.parse(.vst3, try std.mem.replaceOwned(u8, a, said, "-", ""))) |id| return id;
    if (data) |x| if (x.len >= 48 and std.mem.eql(u8, x[0..4], "VST3")) return Plugin.Id.parse(.vst3, x[8..40]);
    return null;
}
/// Null if the plug-in is not among these. The state belongs to the arena.
/// Count each use of a preset because a host makes a private copy for each
/// instance, even if the archive stores it only once.
pub fn find(a: Allocator, dev: *const Xml.Node, files: *const std.StringHashMapUnmanaged([]const u8), installed: []const *const Plugin.Entry, room: *usize) !?Wanted {
    const data = if (dev.child("State")) |x| (if (x.flag("external", false)) null else files.get(x.get("path"))) else null;
    const id = try idOf(a, dev, data) orelse return null;
    const entry = for (installed) |e| {
        if (e.id.same(&id)) break e;
    } else return null;
    if (data) |x| if (x.len > room.*) return error.ProjectTooLarge;
    const state: ?[]const u8 = if (data) |x| switch (id) {
        .clap, .unit => if (x.len > 0) x else null,
        .vst3 => |v| Plugin.Vst3.unpack(a, &v, x) catch |e| if (e == error.OutOfMemory) return e else null,
        .pd => unreachable,
    } else null;
    if (state) |x| {
        const used = @max(data.?.len, x.len);
        if (used > room.*) return error.ProjectTooLarge;
        room.* -= used;
    }
    return .{ .entry = entry, .state = state, .off = if (dev.child("Enabled")) |x| !x.flag("value", true) else false };
}

/// A false result leaves both the XML and archive untouched. The caller's
/// export arena owns the state until the ZIP has been written.
pub fn append(a: Allocator, w: *Xml.Writer, entries: *Entries, m: *Module) !bool {
    if (m.kind != .plugin) return false;
    const p = m.state.plugin;
    const e = &(p.entry orelse return false);
    // The format has no name for patches.
    if (e.id == .pd) return false;
    const state = p.save(a) catch |err| switch (err) {
        error.OutOfMemory => return err,
        else => return false,
    };
    if (state.len == 0 or state.len > Archive.max_member) return false;
    const data = switch (e.id) {
        .clap => state,
        .vst3 => |id| try preset(a, id, state) orelse return false,
        .unit => if (std.mem.startsWith(u8, state, "bplist00") or std.mem.startsWith(u8, state, "<?xml") or std.mem.startsWith(u8, state, "<plist")) state else return false,
        .pd => unreachable,
    };
    if (data.len > Archive.max_member) return false;
    const tag, const ext = switch (e.id) {
        .clap => .{ "ClapPlugin", "clap-preset" },
        .vst3 => .{ "Vst3Plugin", "vstpreset" },
        .unit => .{ "AuPlugin", "aupreset" },
        .pd => unreachable,
    };
    const role: []const u8 = switch (e.sort) {
        .instrument => "instrument",
        .player => "noteFX",
        .effect => "audioFX",
    };
    const id = try identifier(a, &e.id);
    if (id.len == 0) return false;
    const name = if (e.name.len == 0) id else e.name.text();
    const path = try std.fmt.allocPrint(a, "plugins/{d}-{d}.{s}", .{ m.id, entries.items.len, ext });
    try w.print("<{s} id=\"device{d}_{d}\" deviceID=\"", .{ tag, m.id, entries.items.len });
    try w.escape(id);
    try w.raw("\" deviceName=\"");
    try w.escape(name);
    if (e.maker.len > 0) {
        try w.raw("\" deviceVendor=\"");
        try w.escape(e.maker.text());
    }
    try w.print("\" deviceRole=\"{s}\" loaded=\"{}\"><Parameters/><Enabled value=\"{}\"/><State path=\"{s}\" external=\"false\"/></{s}>\n", .{ role, p.core != null, !m.off.load(.monotonic), path, tag });
    try entries.append(a, .{ .name = path, .data = data });
    return true;
}

const testing = std.testing;
const Patch = @import("../../rack/patch.zig");

test "DAWproject devices embed the CLAP stream and reversible VST3 state without a local bundle path" {
    const fake = @import("../../rack/plugin/fake.zig");
    try fake.reset();
    var patch = Patch{ .alloc = testing.allocator, .rate = 48000 };
    defer patch.deinit();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var entries: Entries = .empty;
    for ([_]Plugin.Format{ .clap, .vst3 }) |format| {
        const m = try patch.add(.plugin);
        const p = m.state.plugin;
        var w = Xml.Writer{ .a = a };
        try testing.expect(!try append(a, &w, &entries, m));
        try testing.expectEqual(0, w.bytes.items.len);
        try p.load(m, &fake.entry(format, .instrument));
        p.entry.?.maker = .from("One & Two");
        m.off.store(true, .monotonic);
        const state = try p.save(a);
        try testing.expect(try append(a, &w, &entries, m));
        const element = try Xml.parse(a, w.bytes.items);
        const item = entries.items[entries.items.len - 1];
        try testing.expectEqualStrings("instrument", element.get("deviceRole"));
        try testing.expectEqualStrings("One & Two", element.get("deviceVendor"));
        try testing.expect(!element.child("Enabled").?.flag("value", true));
        try testing.expect(!element.child("State").?.flag("external", true));
        try testing.expectEqualStrings(item.name, element.child("State").?.get("path"));
        try testing.expect(std.mem.find(u8, w.bytes.items, "/Library/") == null);
        switch (format) {
            .clap => {
                try testing.expect(element.is("ClapPlugin"));
                try testing.expectEqualStrings(p.entry.?.id.clap.text(), element.get("deviceID"));
                try testing.expectEqualSlices(u8, state, item.data);
                fake.reject_save = true;
                defer fake.reject_save = false;
                const n = w.bytes.items.len;
                try testing.expect(!try append(a, &w, &entries, m));
                try testing.expectEqual(n, w.bytes.items.len);
            },
            .vst3 => {
                try testing.expect(element.is("Vst3Plugin"));
                try testing.expectEqual(36, element.get("deviceID").len);
                try testing.expectEqualSlices(u8, state, try Plugin.Vst3.unpack(a, &p.entry.?.id.vst3, item.data));
            },
            .unit, .pd => unreachable,
        }
    }
    try testing.expectEqual(2, entries.items.len);
}

test "DAWproject devices save and restore Apple's low pass Audio Unit as an embedded property list" {
    var patch = Patch{ .alloc = testing.allocator, .rate = 48000 };
    defer patch.deinit();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const m = try patch.add(.plugin);
    const code = Plugin.Unit.code;
    const e = Plugin.Entry{ .id = .{ .unit = .{ .type = code("aufx"), .subtype = code("lpas"), .maker = code("appl") } } };
    try m.state.plugin.load(m, &e);
    var w = Xml.Writer{ .a = a };
    var entries: Entries = .empty;
    try testing.expect(try append(a, &w, &entries, m));
    const element = try Xml.parse(a, w.bytes.items);
    try testing.expect(element.is("AuPlugin"));
    try testing.expectEqualStrings("audioFX", element.get("deviceRole"));
    try testing.expectEqualStrings("617566786c7061736170706c", element.get("deviceID"));
    try testing.expect(std.mem.endsWith(u8, entries.items[0].name, ".aupreset"));
    const blob = entries.items[0];
    try testing.expect(std.mem.startsWith(u8, blob.data, "bplist00"));
    var files: std.StringHashMapUnmanaged([]const u8) = .empty;
    try files.put(a, blob.name, blob.data);
    var room = blob.data.len;
    const wanted = (try find(a, element, &files, &.{&e}, &room)).?;
    const copy = try patch.add(.plugin);
    const p = copy.state.plugin;
    try p.load(copy, wanted.entry);
    try p.take(copy, &p.face(), wanted.state.?);
    try testing.expectEqualSlices(u8, blob.data, try p.save(a));
    try testing.expectError(error.ProjectTooLarge, find(a, element, &files, &.{&e}, &room));
}

test "DAWproject VST3 preset for another plug-in cannot redirect a named device" {
    const fake = @import("../../rack/plugin/fake.zig");
    const declared = fake.entry(.vst3, .effect);
    const other = fake.entry(.vst3, .instrument);
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const raw = [_]u8{ 1, 0, 0, 0, 123 };
    const data = (try preset(a, other.id.vst3, &raw)).?;
    var files: std.StringHashMapUnmanaged([]const u8) = .empty;
    try files.put(a, "saved", data);
    const dev = try Xml.parse(a, try std.fmt.allocPrint(a,
        \\<Vst3Plugin deviceID="{s}"><State path="saved"/></Vst3Plugin>
    , .{try identifier(a, &declared.id)}));
    var room = data.len;
    const wanted = (try find(a, dev, &files, &.{ &other, &declared }, &room)).?;
    try testing.expect(wanted.entry == &declared);
    try testing.expect(wanted.state == null);
    try testing.expect(try find(a, dev, &files, &.{&other}, &room) == null);
    const missing_id = try Xml.parse(a, "<Vst3Plugin><State path=\"saved\"/></Vst3Plugin>");
    const recovered = (try find(a, missing_id, &files, &.{&other}, &room)).?;
    try testing.expectEqualSlices(u8, &raw, recovered.state.?);
}
