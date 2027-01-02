//! What an MPC reads beside a plug-in: who it is, what is on the touch screen, and what
//! the sixteen knobs turn. An MPC Sample has six knobs and no page of its own. The format
//! is the one of the MPC Plugin Builder SDK, in its documents plugin-folder-format,
//! ui-reference and knob-fx.
const std = @import("std");
const fx = @import("fx");
const List = @import("list.zig");
const Effect = @import("effect.zig");
const shell = @import("shell.zig");
const Shelf = @import("../plug/shelf.zig");
const Core = @import("../plug/core.zig");
const Module = @import("../rack/module.zig");
const Writer = std.Io.Writer;
const Alloc = std.mem.Allocator;

/// A setting as the MPC knows it. The number counts the level as 0.
pub const Knob = struct {
    index: usize,
    name: []const u8,
    labels: ?[]const []const u8 = null,
    /// It goes as far down as up.
    even: bool = false,
    /// The part of an instrument that it belongs to, by its place.
    part: usize = 0,
};
pub const Device = struct {
    entry: *const List.Entry,
    what: []const u8,
    knobs: []const Knob,
    /// What the parts are called. An effect has only one.
    parts: []const []const u8,
};
const level = Knob{ .index = 0, .name = "LEVEL" };

fn knobOf(index: usize, p: *const fx.Param) Knob {
    return .{ .index = index, .name = p.name, .labels = p.labels, .even = p.min == -p.max };
}
pub fn deviceOf(a: Alloc, e: *const List.Entry) !Device {
    var knobs: std.ArrayList(Knob) = .empty;
    if (!e.instrument) {
        const kind = std.meta.stringToEnum(fx.Kind, e.word) orelse return error.NoSuchDevice;
        switch (kind) {
            inline else => |k| for (Effect.settings(k), 1..) |i, n| try knobs.append(a, knobOf(n, &fx.params(k)[i])),
        }
        return .{ .entry = e, .what = fx.info(kind).what, .knobs = knobs.items, .parts = &.{""} };
    }
    const d = Shelf.byWord(e.word) orelse return error.NoSuchDevice;
    const core = try Core.create(a, d, 44100);
    defer core.destroy();
    const order = @import("synth.zig").Order.init(core);
    for (1..core.params.len + 1) |n| {
        const p = &core.params[order.index(n - 1)];
        var k = knobOf(n, p.about);
        k.part = p.part;
        try knobs.append(a, k);
    }
    var parts: std.ArrayList([]const u8) = .empty;
    while (d.part(parts.items.len)) |kind| try parts.append(a, Module.describe(kind).name);
    return .{ .entry = e, .what = d.what, .knobs = knobs.items, .parts = parts.items };
}

pub const slots = 16;
pub const Page = struct {
    tab: []const u8,
    knobs: [slots]?Knob = @splat(null),
    /// What stands above each of the four rows.
    rows: [4][]const u8 = @splat(""),

    fn room(p: *const Page, from: usize, count: usize) bool {
        return from + count <= slots and for (p.knobs[from..]) |k| {
            if (k != null) break false;
        } else true;
    }
};
/// The pages of a device. What it has in common with all others, how much of it is heard
/// and how loud, is at the end of the first page that has room for that.
pub fn pagesOf(a: Alloc, d: *const Device) ![]Page {
    var out: std.ArrayList(Page) = .empty;
    var own = d.knobs;
    var ends: [2]?Knob = .{ null, level };
    if (!d.entry.instrument and own.len > 0 and std.mem.eql(u8, own[0].name, "MIX")) {
        ends[0] = own[0];
        own = own[1..];
    }
    if (d.entry.instrument) {
        var k: usize = 0;
        var at: usize = slots;
        while (k < own.len) {
            const part = own[k].part;
            var n: usize = 0;
            while (k + n < own.len and own[k + n].part == part) n += 1;
            // A part begins a row, and only a large one goes on to the next page.
            const rows = (n + 3) / 4;
            if (at + @min(rows * 4, slots) > slots) {
                try out.append(a, .{ .tab = try tabOf(a, d.parts[part]) });
                at = 0;
            }
            for (0..n) |i| {
                if (at == slots) {
                    try out.append(a, .{ .tab = try tabOf(a, d.parts[part]) });
                    at = 0;
                }
                const p = &out.items[out.items.len - 1];
                if (i % slots == 0) p.rows[at / 4] = try std.ascii.allocUpperString(a, d.parts[part]);
                p.knobs[at] = own[k + i];
                at += 1;
            }
            at = (at + 3) / 4 * 4;
            k += n;
        }
    } else {
        const pages: []const List.Page = if (d.entry.pages.len > 0) d.entry.pages else &.{.{ .tab = "MAIN", .first = own[0].name }};
        for (pages, 0..) |x, i| {
            const from = try placeOf(own, x.first);
            const to = if (i + 1 < pages.len) try placeOf(own, pages[i + 1].first) else own.len;
            if (from >= to or to - from > slots or i == 0 and from != 0) return error.PageDoesNotFit;
            var p = Page{ .tab = x.tab };
            for (own[from..to], 0..) |k, n| p.knobs[n] = k;
            try out.append(a, p);
        }
    }
    const p = for (out.items) |*p| {
        if (p.room(slots - 2, 2)) break p;
    } else blk: {
        try out.append(a, .{ .tab = "LEVEL" });
        break :blk &out.items[out.items.len - 1];
    };
    p.knobs[slots - 2 ..][0..2].* = ends;
    return out.items;
}
fn placeOf(own: []const Knob, name: []const u8) !usize {
    return for (own, 0..) |k, i| {
        if (std.mem.eql(u8, k.name, name)) break i;
    } else error.NoSuchSetting;
}
/// Eight letters fit on a key below the screen.
fn tabOf(a: Alloc, name: []const u8) ![]const u8 {
    const word = if (name.len <= 9) name else std.mem.sliceTo(name, ' ');
    return std.ascii.allocUpperString(a, word[0..@min(9, word.len)]);
}
/// Six keys are below the screen. If there are more pages, a key leads through several.
const keys = 6;
fn keyOf(i: usize, count: usize) [2]usize {
    const each = (count + keys - 1) / keys;
    return .{ i / each, i % each };
}

/// The word below a knob of an MPC Sample, without the unit.
pub fn labelOf(knob: []const u8, buf: *[16]u8) []const u8 {
    if (std.mem.findScalar(u8, knob, '=')) |i| return knob[i + 1 ..];
    var name = knob;
    for ([_][]const u8{ " HZ", " MS", " DB" }) |unit| name = std.mem.cutSuffix(u8, name, unit) orelse name;
    const n = @min(buf.len, name.len);
    for (buf[0..n], name[0..n], 0..) |*to, c, i| to.* = if (i > 0 and name[i - 1] != ' ') std.ascii.toLower(c) else c;
    return buf[0..n];
}
fn manifest(w: *Writer, d: *const Device) !void {
    const e = d.entry;
    try w.print(
        \\{{
        \\  "name": "{s}",
        \\  "manufacturer": "{s}",
        \\  "version": "0.1.0",
        \\  "format": "vst2",
        \\  "kind": "{s}",
        \\  "uid": "{s}",
        \\  "category": "{s}",
        \\  "numInputs": {d},
        \\  "numOutputs": 2,
        \\  "file32": "VST/{s}-arm32.so",
        \\  "file64": "VST/{s}-arm64.so",
        \\
    , .{ e.name, shell.maker, if (e.instrument) "instrument" else "effect", List.codeOf(e.word), if (e.instrument) "Synth" else "Effect", @as(u32, if (e.instrument) 0 else 2), e.word, e.word });
    if (!e.instrument) {
        try w.print("  \"shortName\": \"{s}\",\n", .{e.short});
        for ([_][]const u8{ "knobs", "shiftKnobs" }, 0..) |key, half| {
            try w.print("  \"{s}\": [", .{key});
            for (e.knobs[half * 3 ..][0..3], 0..) |knob, i| {
                if (i > 0) try w.writeAll(", ");
                if (knob.len == 0) {
                    try w.writeAll("{}");
                    continue;
                }
                var buf: [16]u8 = undefined;
                const k = d.knobs[try placeOf(d.knobs, std.mem.sliceTo(knob, '='))];
                try w.print("{{ \"parameter\": {d}, \"label\": \"{s}\" }}", .{ k.index, labelOf(knob, &buf) });
            }
            try w.writeAll("],\n");
        }
    }
    try w.print("  \"description\": \"{s}, from the Symbiosis DAW.\",\n  \"url\": \"{s}\",\n  \"license\": \"MIT\"\n}}\n", .{ if (d.what.len > 0) d.what else e.name, Shelf.page });
}

const back = "ff14181b";
const ink = "ffe9e4d8";
const dim = "ff9aa3a5";
const drives = "ffe0a458";
const plays = "ff7fc8a9";
/// Where the sixteen places are, which is also where the knobs beside the screen are.
const left = [_]u32{ 23, 343, 663, 983 };
const top = [_]u32{ 45, 196, 346, 497 };

fn style(w: *Writer, height: u32, weight: []const u8, colour: []const u8, side: []const u8) !void {
    try w.print(
        \\{{"version": 1, "font": {{"version": 1, "name": "Titillium Web", "style": "{s}", "height": {d}.0}}, "colour": "{s}", "justification": "{s} verticallyCentred", "case": "Original"}}
    , .{ weight, height, colour, side });
}
const Child = struct { name: []const u8, type: []const u8, focus: bool = false, when: []const u8 = "Always", at: []const u8 };
fn open(w: *Writer, c: Child) !void {
    try w.print("{{\"version\": 2, \"componentData\": {{\"version\": 1, \"name\": \"{s}\", \"type\": \"{s}\", \"data\": ", .{ c.name, c.type });
}
fn close(w: *Writer, c: Child, handle: ?usize) !void {
    try w.writeAll("}, \"handle remapping\": {\"version\": 1, \"map\": [");
    if (handle) |h| try w.print("{{\"key\": \"Data\", \"value\": \"Parameter {d}\"}}", .{h});
    try w.print(
        \\]}}, "bounds": {{"version": 1, "acceptsHWFocus": "{s}", "showWhenDataModelInvalid": "{s}", "whenVisible": "{s}", "boundsType": "Absolute", "bounds": "{s}"}}}}
    , .{ if (c.focus) "Yes" else "No", if (handle != null) "Hide" else "Show", c.when, c.at });
}
const nowhere =
    \\"backgroundData": {"version": 1, "focussed": {"version": 1, "colour": "0", "image": ""}, "unfocussed": {"version": 1, "colour": "0", "image": ""}}
;
/// One place on a page: what turns, and what it says. The name lies below it and belongs
/// to the page, since the names that the plug-in gives say more than there is room for.
fn slot(w: *Writer, key: []const u8, color: []const u8, sort: enum { up, even, choice }) !void {
    try w.print("{{\"key\": \"{s}\", \"value\": {{\"version\": 2, \"actions\": [", .{key});
    try w.writeAll("{\"version\": 1, \"onAction\": \"Mouse Down\", \"handler\": \"Q-Link\", \"handleName\": \"Data\", \"additionalData\": \"\"}");
    for ([_][]const u8{ "Double Click", "Enter Pressed" }) |on| try w.print(", {{\"version\": 1, \"onAction\": \"{s}\", \"handler\": \"Show Overlay\", \"handleName\": \"Data\", \"additionalData\": \"{s}\"}}", .{ on, switch (sort) {
        .up => "large knob",
        .even => "large even knob",
        .choice => "list",
    } });
    try w.writeAll("], " ++ nowhere ++ ", \"ignoreMousePresses\": false, \"disableCoarseDataWheel\": false, \"componentsData\": [\n");
    const ring = Child{ .name = "focus", .type = "Focus", .when = "WhenFocussed", .at = "0 0 278 107" };
    try open(w, ring);
    try w.print("{{\"version\": 1, \"backgroundColour\": \"19ffffff\", \"outlineColour\": \"{s}\", \"backgroundInset\": 4.0, \"outlineThickness\": 1.0}}", .{color});
    try close(w, ring, null);
    try w.writeAll(",\n");
    if (sort == .choice) {
        const word = Child{ .name = "choice", .type = "Knob", .at = "15 46 248 52" };
        try open(w, word);
        try w.writeAll("{\"version\": 4, \"knobType\": \"ValueSlider\", \"textStyle\": ");
        try style(w, 32, "SemiBold", color, "left");
        try w.writeAll(", \"dragOrientation\": \"Vertical\", \"handleName\": \"Data\"}");
        try close(w, word, null);
    } else {
        const knob = Child{ .name = "knob", .type = "Knob", .at = "10 8 90 90" };
        try open(w, knob);
        try w.print("{{\"version\": 5, \"knobType\": \"GenericNoLabel\", \"polarity\": \"{s}\", \"dragOrientation\": \"Vertical\", \"handleName\": \"Data\"}}", .{if (sort == .even) "BiPolar" else "UniPolar"});
        try close(w, knob, null);
        try w.writeAll(",\n");
        const value = Child{ .name = "value", .type = "Label", .at = "112 50 160 44" };
        try open(w, value);
        try w.writeAll("{\"version\": 1, \"textStyle\": ");
        try style(w, 30, "Regular", ink, "left");
        try w.writeAll(", \"type\": \"Value\", \"handleName\": \"Data\"}");
        try close(w, value, null);
    }
    try w.writeAll("]}}");
}
/// What opens over the whole screen. The format wants the version twice, one after the
/// other: that of the editor, and that of what all editors have in common.
fn overlay(w: *Writer, key: []const u8, kind: []const u8, first: u32, rest: []const u8) !void {
    try w.print("{{\"key\": \"{s}\", \"value\": {{\"version\": 2, \"actions\": [], " ++ comptime escaped(nowhere) ++ ", \"ignoreMousePresses\": true, \"disableCoarseDataWheel\": false, \"componentsData\": [\n", .{key});
    const all_over = Child{ .name = "overlay", .type = kind, .focus = true, .at = "0 0 1280 800" };
    try open(w, all_over);
    try w.print("{{\"version\": {d}, \"version\": 1, \"actions\": [{{\"version\": 1, \"onAction\": \"Focus Lost\", \"handler\": \"Focus Lost\", \"handleName\": \"Focus Lost\", \"additionalData\": \"\"}}], {s}, \"handleName\": \"Data\"}}", .{ first, rest });
    try close(w, all_over, null);
    try w.writeAll("]}}");
}
fn escaped(comptime text: []const u8) []const u8 {
    comptime {
        var out: []const u8 = "";
        for (text) |c| out = out ++ switch (c) {
            '{' => "{{",
            '}' => "}}",
            else => &[_]u8{c},
        };
        return out;
    }
}
fn words(w: *Writer, name: []const u8, text: []const u8, handle: usize, at: []const u8, height: u32, weight: []const u8, colour: []const u8, side: []const u8) !void {
    const c = Child{ .name = name, .type = "Label", .at = at };
    try open(w, c);
    try w.writeAll("{\"version\": 1, \"textStyle\": ");
    try style(w, height, weight, colour, side);
    try w.writeAll(", \"type\": \"Text\", \"handleName\": \"Data\", \"text\": ");
    try std.json.Stringify.value(text, .{}, w);
    try w.writeAll("}");
    try close(w, c, handle);
}
fn screen(w: *Writer, d: *const Device, pages: []const Page) !void {
    const color = if (d.entry.instrument) plays else drives;
    try w.writeAll("{\"pageData\": {\"version\": 1, \"componentDefinitions\": {\"version\": 2, \"importFiles\": [], \"localComponentDefinitions\": [\n");
    try slot(w, "turns", color, .up);
    try w.writeAll(",\n");
    try slot(w, "turns both ways", color, .even);
    try w.writeAll(",\n");
    try slot(w, "chooses", color, .choice);
    try w.writeAll(",\n");
    try overlay(w, "large knob", "KnobOverlay", 2, "\"overlayType\": \"Knob With Header\", \"scaleType\": \"Linear\", \"polarityType\": \"Unipolar\", \"showMinusSign\": true");
    try w.writeAll(",\n");
    try overlay(w, "large even knob", "KnobOverlay", 2, "\"overlayType\": \"Knob With Header\", \"scaleType\": \"Linear\", \"polarityType\": \"Bipolar\", \"showMinusSign\": true");
    try w.writeAll(",\n");
    try overlay(w, "list", "MenuOverlay", 1, "\"withNumbers\": false");
    try w.writeAll("\n]},\n\"replacementStrings\": [");
    var comma = false;
    for (d.knobs) |*k| if (k.labels) |labels| {
        try w.print("{s}\n{{\"key\": \"Parameter {d}\", \"value\": ", .{ if (comma) "," else "", k.index });
        try std.json.Stringify.value(labels, .{}, w);
        try w.writeAll("}");
        comma = true;
    };
    try w.writeAll("],\n\"info\": {\"version\": 1, \"type\": \"CompleteDescription\"},\n\"tabs\": [");
    for (pages, 0..) |*p, i| {
        const key, const sub = keyOf(i, pages.len);
        try w.print("{s}\n{{\"version\": 1, \"tabName\": \"{s}\", \"fnKeyIndex\": {d}, \"fnKeySubIndex\": {d}, \"componentDefinition\": {{\"version\": 2, \"actions\": [], \"backgroundData\": {{\"version\": 1, \"focussed\": {{\"version\": 1, \"colour\": \"{s}\", \"image\": \"\"}}, \"unfocussed\": {{\"version\": 1, \"colour\": \"{s}\", \"image\": \"\"}}}}, \"ignoreMousePresses\": false, \"disableCoarseDataWheel\": false, \"componentsData\": [\n", .{ if (i > 0) "," else "", p.tab, key, sub, back, back });
        try words(w, "title", d.entry.name, 0, "643 2 618 32", 24, "SemiBold", color, "right");
        for (p.rows, 0..) |row, r| if (row.len > 0) {
            var at: [32]u8 = undefined;
            try w.writeAll(",\n");
            try words(w, "part", row, 0, std.fmt.bufPrint(&at, "33 {d} 560 32", .{top[r] - 39}) catch unreachable, 22, "SemiBold", dim, "left");
        };
        for (&p.knobs, 0..) |*knob, n| if (knob.*) |*k| {
            var at: [32]u8 = undefined;
            const x = left[n % 4];
            const y = top[n / 4];
            // The place lies on top, so that a finger on the name takes hold of it as well.
            const beside = k.labels == null;
            try w.writeAll(",\n");
            try words(w, "name", k.name, k.index, std.fmt.bufPrint(&at, "{d} {d} {d} 36", .{ x + @as(u32, if (beside) 112 else 15), y + 10, @as(u32, if (beside) 164 else 248) }) catch unreachable, 24, "Regular", dim, "left");
            try w.writeAll(",\n");
            const place = Child{ .name = k.name, .type = if (k.labels != null) "chooses" else if (k.even) "turns both ways" else "turns", .focus = true, .at = std.fmt.bufPrint(&at, "{d} {d} 278 107", .{ x, y }) catch unreachable };
            try open(w, place);
            try w.writeAll("{\"version\": 1, \"handleName\": \"Data\"}");
            try close(w, place, k.index);
        };
        // The frame around the row that the knobs turn. It fits between the headings.
        try w.writeAll("\n]}, \"qlinkBoundsData\": [");
        for (0..4) |r| {
            var first: usize = 0;
            var last: usize = 3;
            const row = p.knobs[r * 4 ..][0..4];
            while (first < 3 and row[first] == null) first += 1;
            if (row[first] == null) first = 0 else while (row[last] == null) last -= 1;
            try w.print("{s}\"{d} {d} {d} 115\"", .{ if (r > 0) ", " else "", left[first] - 4, top[r] - 4, left[last] + 286 - left[first] });
        }
        try w.writeAll("]}");
    }
    try w.writeAll("\n]}}\n");
}
/// The knobs beside the screen are counted from the lowest row.
pub fn linkOf(place: usize) usize {
    return 13 + place % 4 - 4 * (place / 4);
}
fn links(w: *Writer, p: *const Page) !void {
    try w.writeAll("{");
    for (1..slots + 1) |n| {
        const knob = for (0..slots) |i| {
            if (linkOf(i) == n) break p.knobs[i];
        } else unreachable;
        try w.print("{s}\"Q-Link {d}\": {d}", .{ if (n > 1) ", " else "", n, if (knob) |k| @as(i64, @intCast(k.index)) else -1 });
    }
    try w.writeAll("}");
}
fn turns(w: *Writer, pages: []const Page) !void {
    try w.writeAll("{\"version\": 4, \"info\": {\"version\": 1, \"type\": \"CompleteDescription\"},\n\"Screen Mode Q-Links\": {\"version\": 4, \"map\": [");
    for (pages, 0..) |*p, i| {
        const key, const sub = keyOf(i, pages.len);
        try w.print("{s}\n{{\"Tab\": {d}, \"SubTab\": {d}, \"Bank Direction\": \"RowTopDown\", \"Q-Links\": ", .{ if (i > 0) "," else "", key + 1, sub + 1 });
        try links(w, p);
        try w.writeAll("}");
    }
    try w.writeAll("\n]},\n\"Program Mode Q-Links\": ");
    try links(w, &pages[0]);
    try w.writeAll("}\n");
}
const edition =
    \\<?xml version="1.0" encoding="utf-8"?>
    \\<plugincontent version="1.0">
    \\    <version>0.1.0.0</version>
    \\    <uiversion>0.1.0.0</uiversion>
    \\</plugincontent>
    \\
;
pub const File = struct { path: []const u8, text: []const u8 };
pub fn files(a: Alloc, e: *const List.Entry) ![4]File {
    const d = try deviceOf(a, e);
    const pages = try pagesOf(a, &d);
    var out: [3]Writer.Allocating = @splat(.init(a));
    try manifest(&out[0].writer, &d);
    try screen(&out[1].writer, &d, pages);
    try turns(&out[2].writer, pages);
    return .{
        .{ .path = "plugin.json", .text = out[0].written() },
        .{ .path = "Plugin Skins/TUI.json", .text = out[1].written() },
        .{ .path = "Plugin Skins/Q-Links.json", .text = out[2].written() },
        .{ .path = "version.xml", .text = edition },
    };
}
/// Every device into a directory of its own, below the one that is given.
pub fn all(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2) return error.ExpectedDestination;
    const root = try std.Io.Dir.cwd().createDirPathOpen(init.io, args[1], .{});
    defer root.close(init.io);
    for (&List.all) |*e| {
        var arena = std.heap.ArenaAllocator.init(init.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        for (try files(a, e)) |file| {
            const path = try std.fs.path.join(a, &.{ e.word, file.path });
            try root.createDirPath(init.io, std.fs.path.dirname(path).?);
            try root.writeFile(init.io, .{ .sub_path = path, .data = file.text });
        }
    }
}
