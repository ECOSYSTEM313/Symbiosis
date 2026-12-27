//! Read only the structure and attributes of UTF-8 DAWproject XML. Never
//! fetch an external resource or expand a DTD. The caller owns the arena.
const std = @import("std");
const A = std.mem.Allocator;
const Text = []const u8;
const Reader = opaque {};
extern fn xmlReaderForMemory([*]const u8, c_int, ?[*:0]const u8, [*:0]const u8, c_int) ?*Reader;
extern fn xmlFreeTextReader(*Reader) void;
extern fn xmlTextReaderRead(*Reader) c_int;
extern fn xmlTextReaderNodeType(*Reader) c_int;
extern fn xmlTextReaderIsEmptyElement(*Reader) c_int;
extern fn xmlTextReaderConstName(*Reader) ?[*:0]const u8;
extern fn xmlTextReaderConstValue(*Reader) ?[*:0]const u8;
extern fn xmlTextReaderMoveToNextAttribute(*Reader) c_int;
extern fn xmlTextReaderMoveToElement(*Reader) c_int;

pub fn eq(a: Text, b: Text) bool {
    return std.mem.eql(u8, a, b);
}
const Attr = struct { name: Text, value: Text };
pub const Node = struct {
    name: Text,
    attributes: std.ArrayList(Attr) = .empty,
    children: std.ArrayList(*Node) = .empty,

    pub fn is(x: *const Node, tag: Text) bool {
        return eq(x.name, tag);
    }
    pub fn child(x: *const Node, tag: Text) ?*const Node {
        for (x.children.items) |c| if (c.is(tag)) return c;
        return null;
    }
    pub fn attr(x: *const Node, key: Text) ?Text {
        for (x.attributes.items) |p| if (eq(key, p.name)) return p.value;
        return null;
    }
    pub fn get(x: *const Node, key: Text) Text {
        return x.attr(key) orelse "";
    }
    pub fn flag(x: *const Node, key: Text, fallback: bool) bool {
        const v = x.attr(key) orelse return fallback;
        return eq(v, "true") or eq(v, "1");
    }
    pub fn num(x: *const Node, key: Text, fallback: f64) !f64 {
        const raw = x.attr(key) orelse return fallback;
        const v = std.fmt.parseFloat(f64, raw) catch return error.InvalidDAWproject;
        if (!std.math.isFinite(v) or @abs(v) > 1e12) return error.InvalidDAWproject;
        return v;
    }
};
pub fn parse(a: A, data: Text) !*const Node {
    if (data.len > 32 * 1024 * 1024 or !std.unicode.utf8ValidateSlice(data) or std.mem.findScalar(u8, data, 0) != null or std.mem.find(u8, data, "<!DOCTYPE") != null or std.mem.find(u8, data, "<!ENTITY") != null) return error.InvalidDAWproject;
    // NONET | NOERROR | NOWARNING. No substitution, schema or DTD loading.
    const reader = xmlReaderForMemory(data.ptr, @intCast(data.len), null, "UTF-8", 2048 | 32 | 64) orelse return error.InvalidDAWproject;
    defer xmlFreeTextReader(reader);
    var document = Node{ .name = "" };
    var stack: [65]*Node = undefined;
    stack[0] = &document;
    var depth: usize = 0;
    var elements: usize = 0;
    while (true) {
        const status = xmlTextReaderRead(reader);
        if (status == 0) break;
        if (status < 0) return error.InvalidDAWproject;
        switch (xmlTextReaderNodeType(reader)) {
            1 => {
                if (depth >= stack.len - 1 or elements >= 300000) return error.ProjectTooLarge;
                const empty = xmlTextReaderIsEmptyElement(reader) == 1;
                const n = try a.create(Node);
                n.* = .{ .name = try a.dupe(u8, std.mem.span(xmlTextReaderConstName(reader) orelse return error.InvalidDAWproject)) };
                elements += 1;
                while (xmlTextReaderMoveToNextAttribute(reader) == 1) {
                    if (n.attributes.items.len >= 64) return error.ProjectTooLarge;
                    const key = std.mem.span(xmlTextReaderConstName(reader) orelse return error.InvalidDAWproject);
                    const value = std.mem.span(xmlTextReaderConstValue(reader) orelse return error.InvalidDAWproject);
                    if (value.len > 65536) return error.ProjectTooLarge;
                    try n.attributes.append(a, .{ .name = try a.dupe(u8, key), .value = try a.dupe(u8, value) });
                }
                _ = xmlTextReaderMoveToElement(reader);
                try stack[depth].children.append(a, n);
                if (!empty) {
                    depth += 1;
                    stack[depth] = n;
                }
            },
            15 => {
                if (depth == 0) return error.InvalidDAWproject;
                depth -= 1;
            },
            5, 6, 10 => return error.InvalidDAWproject,
            else => {},
        }
    }
    if (depth != 0 or document.children.items.len != 1) return error.InvalidDAWproject;
    return document.children.items[0];
}

pub const Writer = struct {
    a: A,
    bytes: std.ArrayList(u8) = .empty,
    pub fn print(w: *Writer, comptime fmt: Text, args: anytype) !void {
        if (w.bytes.items.len > 32 * 1024 * 1024) return error.ProjectTooLarge;
        try w.bytes.print(w.a, fmt, args);
    }
    pub fn raw(w: *Writer, s: Text) !void {
        try w.bytes.appendSlice(w.a, s);
    }
    pub fn escape(w: *Writer, s: Text) !void {
        if (!std.unicode.utf8ValidateSlice(s)) return error.InvalidDAWproject;
        for (s) |c| switch (c) {
            '&' => try w.raw("&amp;"),
            '"' => try w.raw("&quot;"),
            '<' => try w.raw("&lt;"),
            '>' => try w.raw("&gt;"),
            0...31 => try w.raw(" "),
            else => try w.bytes.append(w.a, c),
        };
    }
};
test "DAWproject XML uses UTF-8 escaped attributes and refuses DTDs and invalid numbers" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const x = try parse(a, "<Project><Track name=\"Béat &amp; Bass\" value=\"nan\"/></Project>");
    try std.testing.expectEqualStrings("Béat & Bass", x.child("Track").?.get("name"));
    try std.testing.expectError(error.InvalidDAWproject, x.child("Track").?.num("value", 1));
    try std.testing.expectError(error.InvalidDAWproject, parse(a, "<!DOCTYPE Project><Project/>"));
    try std.testing.expectError(error.InvalidDAWproject, parse(a, "<Project>"));
}
