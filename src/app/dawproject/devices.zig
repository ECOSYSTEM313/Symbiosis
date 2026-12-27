//! Main-thread export of a plug-in's current state. No plug-in is looked up,
//! loaded or restored from an exchange file.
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

/// A false result leaves both the XML and archive untouched. The caller's
/// export arena owns the state until the ZIP has been written.
pub fn append(a: Allocator, w: *Xml.Writer, entries: *Entries, m: *Module) !bool {
    if (m.kind != .plugin) return false;
    const p = m.state.plugin;
    const e = &(p.entry orelse return false);
    const state = p.save(a) catch |err| switch (err) {
        error.OutOfMemory => return err,
        else => return false,
    };
    if (state.len == 0 or state.len > Archive.max_member) return false;
    const data = switch (e.id) {
        .clap => state,
        .vst3 => |id| try preset(a, id, state) orelse return false,
        .unit => if (std.mem.startsWith(u8, state, "bplist00") or std.mem.startsWith(u8, state, "<?xml") or std.mem.startsWith(u8, state, "<plist")) state else return false,
    };
    if (data.len > Archive.max_member) return false;
    const tag, const ext = switch (e.id) {
        .clap => .{ "ClapPlugin", "clap-preset" },
        .vst3 => .{ "Vst3Plugin", "vstpreset" },
        .unit => .{ "AuPlugin", "aupreset" },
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
            .unit => unreachable,
        }
    }
    try testing.expectEqual(2, entries.items.len);
}

test "DAWproject devices save Apple's low pass Audio Unit as an embedded property list" {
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
    try testing.expect(std.mem.startsWith(u8, entries.items[0].data, "bplist00"));
}
