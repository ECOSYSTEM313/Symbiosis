//! The text of a patch for Pure Data, as the boxes and cords that it stands for.
//!
//! It is taken apart, changed and written again. What nobody has touched is written as it
//! was, down to the last space, and that includes everything that is not understood here.
//! So a patch that was opened and saved is still the same file.
const std = @import("std");
const Alloc = std.mem.Allocator;
const Drawing = @This();

pub const Kind = enum {
    /// What it does is said by its first word.
    object,
    message,
    /// Boxes that show a number, a word or several of both.
    number,
    symbol,
    list,
    comment,
    /// A patch inside of this one, and one that is drawn as a graph.
    inner,
    graph,
    /// The numbers of a graph, and shapes of a data structure. They have no place.
    array,
    scalar,
};
/// One end of a cord.
pub const Port = struct { box: u32, index: u16 };
pub const Cord = struct {
    from: Port,
    to: Port,
    pub fn same(a: Cord, b: Cord) bool {
        return std.meta.eql(a, b);
    }
};
pub const Box = struct {
    kind: Kind,
    /// Its own line without the semicolon. For a patch inside it is the last one of it.
    line: []const u8,
    /// Whole lines that belong to it, such as the numbers of an array.
    after: []const u8 = "",
    inside: ?*Canvas = null,
    x: i32 = 0,
    y: i32 = 0,
    /// It stays the same while others come and go.
    tag: u32 = 0,
};
pub const Canvas = struct {
    /// Its first line without the semicolon.
    head: []const u8,
    /// Whole lines before the first box, and behind the last cord.
    lead: []const u8 = "",
    tail: []const u8 = "",
    boxes: std.ArrayList(Box) = .empty,
    cords: std.ArrayList(Cord) = .empty,
    /// Where it is a box.
    owner: ?*Canvas = null,

    pub fn find(c: *const Canvas, tag: u32) ?usize {
        for (c.boxes.items, 0..) |*b, i| if (b.tag == tag) return i;
        return null;
    }
    /// The size of its letters.
    pub fn font(c: *const Canvas) i32 {
        var it = Words{ .text = c.head };
        for (0..6) |_| _ = it.next();
        return @trunc(std.math.clamp(numberOf(it.next() orelse "12"), 4, 100));
    }
    /// If it shows its controls on its box: how large that is, and which part of it.
    pub const Face = struct { w: i32, h: i32, x: i32, y: i32, named: bool };
    pub fn face(c: *const Canvas) ?Face {
        var rest = c.tail;
        while (std.mem.find(u8, rest, "#X coords ")) |at| {
            const line = rest[at..][0 .. std.mem.findScalar(u8, rest[at..], ';') orelse return null];
            rest = rest[at + line.len ..];
            var v: [9]f32 = @splat(0);
            var it = Words{ .text = line };
            _ = it.next();
            _ = it.next();
            for (&v) |*x| x.* = numberOf(it.next() orelse break);
            const how: i32 = @trunc(std.math.clamp(v[6], 0, 3));
            if (how & 1 == 0) return null;
            const part = struct {
                fn f(x: f32) i32 {
                    return @trunc(std.math.clamp(x, -4000, 4000));
                }
            }.f;
            return .{ .w = @max(8, part(v[4])), .h = @max(8, part(v[5])), .x = part(v[7]), .y = part(v[8]), .named = how & 2 == 0 };
        }
        return null;
    }
};

pub const Error = error{ OutOfMemory, NotAPatch, TooOld, TooLarge };
/// More than this in one patch is no drawing any more.
pub const most_boxes = 4096;
const deepest = 64;

arena: std.heap.ArenaAllocator,
/// Whatever stands before the patch.
front: []const u8 = "",
root: *Canvas,
tags: u32 = 0,

pub fn deinit(d: *Drawing) void {
    d.arena.deinit();
}

/// The words of a line. A space with a backslash belongs to the word.
pub const Words = struct {
    text: []const u8,
    at: usize = 0,
    pub fn next(w: *Words) ?[]const u8 {
        while (w.at < w.text.len and blank(w.text[w.at])) w.at += 1;
        if (w.at == w.text.len) return null;
        const from = w.at;
        while (w.at < w.text.len and !blank(w.text[w.at])) w.at += if (w.text[w.at] == '\\') 2 else 1;
        w.at = @min(w.at, w.text.len);
        return w.text[from..w.at];
    }
    pub fn rest(w: *const Words) []const u8 {
        return tidy(w.text[w.at..]);
    }
};
/// Without the space around it. One with a backslash stays.
fn tidy(text: []const u8) []const u8 {
    var out = std.mem.trimStart(u8, text, " \r\n\t");
    while (gap(out)) out = out[0 .. out.len - 1];
    return out;
}
fn blank(c: u8) bool {
    return c == ' ' or c == '\n' or c == '\r' or c == '\t';
}
/// The way C reads one: nothing else than a number is 0.
pub fn numberOf(word: []const u8) f32 {
    const v = std.fmt.parseFloat(f32, word) catch return 0;
    return if (std.math.isFinite(v)) v else 0;
}
fn placeOf(word: ?[]const u8) i32 {
    return @trunc(std.math.clamp(numberOf(word orelse "0"), -30000, 30000));
}

/// Takes a patch apart. The text may go again.
pub fn read(alloc: Alloc, given: []const u8) Error!Drawing {
    var d = Drawing{ .arena = .init(alloc), .root = undefined };
    errdefer d.arena.deinit();
    const a = d.arena.allocator();
    // All lines are pieces of it, and the file may be gone before they are.
    const text = try a.dupe(u8, given);
    var at: usize = 0;
    if (std.mem.startsWith(u8, text, "#!")) {
        at = (std.mem.findScalar(u8, text, '\n') orelse return error.NotAPatch) + 1;
        d.front = text[0..at];
    }
    var stack: [deepest]*Canvas = undefined;
    var deep: usize = 0;
    while (try statement(text, &at)) |line| {
        var it = Words{ .text = line };
        const sort = it.next() orelse continue;
        const word = it.next() orelse "";
        if (std.mem.eql(u8, sort, "#P")) return error.TooOld;
        if (std.mem.eql(u8, sort, "#N") and std.mem.eql(u8, word, "canvas")) {
            if (deep == deepest) return error.NotAPatch;
            const c = try a.create(Canvas);
            c.* = .{ .head = line, .owner = if (deep > 0) stack[deep - 1] else null };
            if (deep == 0) d.root = c;
            stack[deep] = c;
            deep += 1;
            continue;
        }
        if (deep == 0) {
            // The shapes of data structures come first.
            if (!std.mem.eql(u8, sort, "#N")) return error.NotAPatch;
            d.front = try std.mem.concat(a, u8, &.{ d.front, line, ";\n" });
            continue;
        }
        const c = stack[deep - 1];
        const What = enum { obj, msg, floatatom, symbolatom, listbox, text, restore, array, scalar, connect, graph, pop };
        const what: ?What = if (std.mem.eql(u8, sort, "#X")) std.meta.stringToEnum(What, word) else null;
        switch (what orelse {
            const whole = try std.mem.concat(a, u8, &.{ line, ";\n" });
            const where = if (c.cords.items.len > 0 or c.tail.len > 0 or std.mem.eql(u8, sort, "#X") and std.mem.eql(u8, word, "coords")) &c.tail else if (c.boxes.items.len > 0) &c.boxes.items[c.boxes.items.len - 1].after else &c.lead;
            where.* = try std.mem.concat(a, u8, &.{ where.*, whole });
            continue;
        }) {
            .graph, .pop => return error.TooOld,
            .connect => {
                var v: [4]u32 = undefined;
                for (&v) |*x| x.* = std.fmt.parseInt(u32, it.next() orelse return error.NotAPatch, 10) catch return error.NotAPatch;
                if (v[1] > 0xffff or v[3] > 0xffff) return error.NotAPatch;
                try c.cords.append(a, .{ .from = .{ .box = v[0], .index = @intCast(v[1]) }, .to = .{ .box = v[2], .index = @intCast(v[3]) } });
            },
            .restore => {
                if (deep == 1) return error.NotAPatch;
                deep -= 1;
                const x = placeOf(it.next());
                const y = placeOf(it.next());
                const graph = std.mem.eql(u8, it.next() orelse "", "graph");
                try d.put(stack[deep - 1], .{ .kind = if (graph) .graph else .inner, .line = line, .inside = c, .x = x, .y = y });
            },
            .array, .scalar => |k| try d.put(c, .{ .kind = if (k == .array) .array else .scalar, .line = line }),
            else => |k| try d.put(c, .{ .kind = switch (k) {
                .obj => .object,
                .msg => .message,
                .floatatom => .number,
                .symbolatom => .symbol,
                .listbox => .list,
                else => .comment,
            }, .line = line, .x = placeOf(it.next()), .y = placeOf(it.next()) }),
        }
    }
    if (deep != 1) return error.NotAPatch;
    return d;
}
fn put(d: *Drawing, c: *Canvas, b: Box) Error!void {
    if (c.boxes.items.len == most_boxes) return error.TooLarge;
    d.tags += 1;
    var own = b;
    own.tag = d.tags;
    try c.boxes.append(d.arena.allocator(), own);
}
/// The next line, up to a semicolon without a backslash.
fn statement(text: []const u8, at: *usize) Error!?[]const u8 {
    while (at.* < text.len and blank(text[at.*])) at.* += 1;
    if (at.* == text.len) return null;
    const from = at.*;
    var i = from;
    while (i < text.len and text[i] != ';') i += if (text[i] == '\\') 2 else 1;
    if (i >= text.len) return error.NotAPatch;
    at.* = i + 1;
    return text[from..i];
}

/// The whole patch as a file. It belongs to the caller.
pub fn write(d: *const Drawing, alloc: Alloc) Alloc.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    try out.appendSlice(alloc, d.front);
    try writeCanvas(alloc, &out, d.root);
    return out.toOwnedSlice(alloc);
}
fn writeCanvas(alloc: Alloc, out: *std.ArrayList(u8), c: *const Canvas) Alloc.Error!void {
    try out.appendSlice(alloc, c.head);
    try out.appendSlice(alloc, ";\n");
    try out.appendSlice(alloc, c.lead);
    for (c.boxes.items) |*b| try writeBox(alloc, out, b);
    for (c.cords.items) |x| try writeCord(alloc, out, x, 0);
    try out.appendSlice(alloc, c.tail);
}
fn writeBox(alloc: Alloc, out: *std.ArrayList(u8), b: *const Box) Alloc.Error!void {
    if (b.inside) |inner| try writeCanvas(alloc, out, inner);
    for ([_][]const u8{ b.line, ";\n", b.after }) |x| try out.appendSlice(alloc, x);
}
fn writeCord(alloc: Alloc, out: *std.ArrayList(u8), c: Cord, less: u32) Alloc.Error!void {
    var buf: [80]u8 = undefined;
    try out.appendSlice(alloc, std.fmt.bufPrint(&buf, "#X connect {d} {d} {d} {d};\n", .{ c.from.box - less, c.from.index, c.to.box - less, c.to.index }) catch unreachable);
}

// What stands in a box.

/// The words of a box without its place, as the file has them, and the letters that go
/// into a line of it. No number means that it is as wide as it needs to be.
pub const Said = struct { raw: []const u8, wide: ?usize };
pub fn said(b: *const Box) Said {
    var it = Words{ .text = b.line };
    for (0..4) |_| _ = it.next();
    const raw = it.rest();
    // `, f 20` at the end is how wide it is.
    var i: usize = 0;
    while (i < raw.len and raw[i] != ',') i += if (raw[i] == '\\') 2 else 1;
    if (i >= raw.len) return .{ .raw = raw, .wide = null };
    var more = Words{ .text = raw[i + 1 ..] };
    const f = more.next() orelse "";
    const n = numberOf(more.next() orelse "0");
    return .{ .raw = tidy(raw[0..i]), .wide = if (std.mem.eql(u8, f, "f") and n >= 1) @trunc(@min(n, 1000)) else null };
}
/// The first word of an object, or what a patch inside is called.
pub fn nameOf(b: *const Box) []const u8 {
    var it = Words{ .text = said(b).raw };
    const word = it.next() orelse return "";
    return if (b.kind == .inner) it.next() orelse "" else word;
}
/// What a box says to somebody who reads or writes it: without the backslashes that only
/// the file needs, and with a new line behind each semicolon.
pub fn shown(alloc: Alloc, b: *const Box) Alloc.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    const raw = said(b).raw;
    var i: usize = 0;
    while (i < raw.len) {
        const c = raw[i];
        i += 1;
        if (blank(c)) {
            // A comma or a semicolon stands right behind what comes before it.
            while (i < raw.len and blank(raw[i])) i += 1;
            if (i + 1 < raw.len and raw[i] == '\\' and (raw[i + 1] == ',' or raw[i + 1] == ';')) continue;
            if (out.items.len > 0 and out.items[out.items.len - 1] != '\n') try out.append(alloc, ' ');
            continue;
        }
        if (c != '\\' or i == raw.len) {
            try out.append(alloc, c);
            continue;
        }
        var n: usize = 1;
        while (i - 1 + n < raw.len and raw[i - 1 + n] == '\\') n += 1;
        if (n % 2 == 1 and i - 1 + n < raw.len and raw[i - 1 + n] == ' ') {
            // Both `\ ` and `\\\ ` are a space within a word.
            for (0..n / 4) |_| try out.appendSlice(alloc, "\\\\");
            try out.appendSlice(alloc, "\\ ");
            i += n;
            continue;
        }
        const e = raw[i];
        i += 1;
        const alone = i < 3 or blank(raw[i - 3]);
        switch (e) {
            ';' => {
                try out.append(alloc, ';');
                if (alone and i < raw.len) try out.append(alloc, '\n');
            },
            else => try out.append(alloc, e),
        }
    }
    return out.toOwnedSlice(alloc);
}
/// The same the other way around: what somebody has typed, for the file.
pub fn typed(alloc: Alloc, text: []const u8) Alloc.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        const c = text[i];
        if (blank(c)) {
            if (out.items.len > 0 and !gap(out.items)) try out.append(alloc, ' ');
        } else if (c == ',' or c == ';') {
            // They stand alone.
            if (out.items.len > 0 and !gap(out.items)) try out.append(alloc, ' ');
            try out.appendSlice(alloc, &.{ '\\', c, ' ' });
        } else if (c == '\\') {
            if (i + 1 == text.len) break;
            i += 1;
            switch (text[i]) {
                ' ' => try out.appendSlice(alloc, "\\ "),
                ',', ';', '$', '\\' => |e| try out.appendSlice(alloc, &.{ '\\', '\\', '\\', e }),
                '\n', '\r', '\t' => {},
                else => |e| try out.append(alloc, e),
            }
        } else if (c == '$') {
            try out.appendSlice(alloc, "\\$");
        } else if (c > ' ' and c != 0x7f) try out.append(alloc, c);
    }
    while (out.items.len > 0 and gap(out.items)) _ = out.pop();
    return out.toOwnedSlice(alloc);
}
/// Whether it ends with a space that is none of a word.
fn gap(text: []const u8) bool {
    if (text.len == 0 or !blank(text[text.len - 1])) return false;
    var n: usize = 0;
    while (n + 1 < text.len and text[text.len - 2 - n] == '\\') n += 1;
    return n % 2 == 0;
}

// Changes. Whatever is new belongs to the drawing.

/// A box for something that was typed. It stands behind all others.
pub fn add(d: *Drawing, c: *Canvas, kind: Kind, words: []const u8, x: i32, y: i32) Error!u32 {
    const order = try d.portsOf(c);
    const raw = try typed(d.arena.allocator(), words);
    try d.put(c, try d.make(c, kind, raw, x, y));
    try d.reorder(c, order);
    return @intCast(c.boxes.items.len - 1);
}
fn make(d: *Drawing, c: *Canvas, kind: Kind, raw: []const u8, x: i32, y: i32) Error!Box {
    const a = d.arena.allocator();
    if (kind == .object) {
        var it = Words{ .text = raw };
        if (std.mem.eql(u8, it.next() orelse "", "pd")) {
            const name = it.next() orelse "";
            const inner = try a.create(Canvas);
            inner.* = .{ .head = try std.fmt.allocPrint(a, "#N canvas 0 0 450 300 {s} 0", .{if (name.len > 0) name else "(subpatch)"}), .owner = c };
            return .{ .kind = .inner, .line = try std.fmt.allocPrint(a, "#X restore {d} {d} {s}", .{ x, y, raw }), .inside = inner, .x = x, .y = y };
        }
    }
    const word = switch (kind) {
        .object => "obj",
        .message => "msg",
        .number => "floatatom",
        .symbol => "symbolatom",
        .list => "listbox",
        .comment => "text",
        else => return error.NotAPatch,
    };
    return .{ .kind = kind, .line = try std.fmt.allocPrint(a, "#X {s} {d} {d}{s}{s}", .{ word, x, y, if (raw.len > 0) " " else "", raw }), .x = x, .y = y };
}
/// Another text for a box. A patch inside stays what it is, under another name.
pub fn retype(d: *Drawing, c: *Canvas, i: usize, words: []const u8) Error!void {
    const a = d.arena.allocator();
    const order = try d.portsOf(c);
    const b = &c.boxes.items[i];
    const raw = try typed(a, words);
    const wide = said(b).wide;
    const was = b.*;
    if (b.kind == .inner) {
        var it = Words{ .text = raw };
        if (std.mem.eql(u8, it.next() orelse "", "pd")) {
            const name = it.next() orelse "(subpatch)";
            b.line = try std.fmt.allocPrint(a, "#X restore {d} {d} {s}", .{ b.x, b.y, raw });
            // Its first line has the name as well.
            var head = Words{ .text = b.inside.?.head };
            for (0..6) |_| _ = head.next();
            const front = b.inside.?.head[0..head.at];
            _ = head.next();
            b.inside.?.head = try std.fmt.allocPrint(a, "{s} {s} {s}", .{ front, name, head.rest() });
            return;
        }
    }
    b.* = try d.make(c, if (b.kind == .inner) .object else b.kind, raw, b.x, b.y);
    b.tag = was.tag;
    if (b.kind != .inner) if (wide) |n| {
        b.line = try std.fmt.allocPrint(a, "{s}, f {d}", .{ b.line, n });
    };
    try d.reorder(c, order);
}
/// Everything that is chosen goes somewhere else.
pub fn move(d: *Drawing, c: *Canvas, chosen: *const Set, dx: i32, dy: i32) Error!void {
    const order = try d.portsOf(c);
    for (c.boxes.items, 0..) |*b, i| if (chosen.has(i) and places(b.kind)) {
        try d.place(b, b.x + dx, b.y + dy);
    };
    try d.reorder(c, order);
}
pub fn places(kind: Kind) bool {
    return kind != .array and kind != .scalar;
}
fn place(d: *Drawing, b: *Box, x: i32, y: i32) Error!void {
    b.x = std.math.clamp(x, -30000, 30000);
    b.y = std.math.clamp(y, -30000, 30000);
    // Only these two words are other ones.
    var it = Words{ .text = b.line };
    _ = it.next();
    _ = it.next();
    const front = b.line[0..it.at];
    _ = it.next();
    _ = it.next();
    b.line = try std.fmt.allocPrint(d.arena.allocator(), "{s} {d} {d}{s}", .{ front, b.x, b.y, b.line[it.at..] });
}
/// What was chosen goes, with all cords that lead there.
pub fn remove(d: *Drawing, c: *Canvas, chosen: *const Set) Error!void {
    const order = try d.portsOf(c);
    const to = try d.arena.allocator().alloc(?u32, c.boxes.items.len);
    var kept: u32 = 0;
    for (c.boxes.items, to, 0..) |b, *x, i| {
        x.* = if (chosen.has(i)) null else kept;
        if (x.* == null) continue;
        c.boxes.items[kept] = b;
        kept += 1;
    }
    c.boxes.items.len = kept;
    var n: usize = 0;
    for (c.cords.items) |x| {
        if (x.from.box >= to.len or x.to.box >= to.len) continue;
        c.cords.items[n] = .{ .from = .{ .box = to[x.from.box] orelse continue, .index = x.from.index }, .to = .{ .box = to[x.to.box] orelse continue, .index = x.to.index } };
        n += 1;
    }
    c.cords.items.len = n;
    try d.reorder(c, order);
}
/// False if it is there already.
pub fn connect(d: *Drawing, c: *Canvas, cord: Cord) Error!bool {
    for (c.cords.items) |x| if (x.same(cord)) return false;
    try c.cords.append(d.arena.allocator(), cord);
    return true;
}
pub fn disconnect(c: *Canvas, cord: Cord) bool {
    for (c.cords.items, 0..) |x, i| if (x.same(cord)) {
        _ = c.cords.orderedRemove(i);
        return true;
    };
    return false;
}

/// Boxes that are chosen.
pub const Set = struct {
    bits: std.StaticBitSet(most_boxes) = .empty,
    pub fn has(s: *const Set, i: usize) bool {
        return i < most_boxes and s.bits.isSet(i);
    }
    pub fn put(s: *Set, i: usize, on: bool) void {
        if (i < most_boxes) s.bits.setValue(i, on);
    }
    pub fn count(s: *const Set) usize {
        return s.bits.count();
    }
    pub fn first(s: *const Set) ?usize {
        return s.bits.findFirstSet();
    }
    /// Those behind the first `n`.
    pub fn from(n: usize, end: usize) Set {
        var s = Set{};
        for (n..end) |i| s.put(i, true);
        return s;
    }
};

/// The chosen boxes and the cords between them, the way in which Pd itself puts them on
/// the pasteboard.
pub fn copy(alloc: Alloc, c: *const Canvas, chosen: *const Set) Alloc.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    var to: [most_boxes]u32 = undefined;
    var n: u32 = 0;
    for (c.boxes.items, 0..) |*b, i| if (chosen.has(i)) {
        to[i] = n;
        n += 1;
        try writeBox(alloc, &out, b);
    };
    for (c.cords.items) |x| if (chosen.has(x.from.box) and chosen.has(x.to.box)) try writeCord(alloc, &out, .{ .from = .{ .box = to[x.from.box], .index = x.from.index }, .to = .{ .box = to[x.to.box], .index = x.to.index } }, 0);
    return out.toOwnedSlice(alloc);
}
/// Puts such a text into the patch, moved by so much. The new boxes are the last ones.
pub fn paste(d: *Drawing, c: *Canvas, text: []const u8, dx: i32, dy: i32) Error!Set {
    const a = d.arena.allocator();
    const order = try d.portsOf(c);
    const more = try read(a, try std.mem.concat(a, u8, &.{ "#N canvas 0 0 450 300 12;\n", text }));
    // Its memory is a part of ours.
    const from: u32 = @intCast(c.boxes.items.len);
    if (more.root.boxes.items.len == 0) return error.NotAPatch;
    if (from + more.root.boxes.items.len > most_boxes) return error.TooLarge;
    for (more.root.boxes.items) |*b| {
        if (b.inside) |x| x.owner = c;
        if (places(b.kind)) try d.place(b, b.x + dx, b.y + dy);
        try d.put(c, b.*);
    }
    for (more.root.cords.items) |x| {
        if (@max(x.from.box, x.to.box) >= more.root.boxes.items.len) continue;
        try c.cords.append(a, .{ .from = .{ .box = x.from.box + from, .index = x.from.index }, .to = .{ .box = x.to.box + from, .index = x.to.index } });
    }
    try d.reorder(c, order);
    return .from(from, c.boxes.items.len);
}
/// The chosen boxes become a patch inside of this one. Each cord that is cut by that goes
/// through an inlet or an outlet. Gives back the new box.
pub fn wrap(d: *Drawing, c: *Canvas, chosen: *const Set, name: []const u8, sounds: *const fn (context: *const anyopaque, from: Port) bool, context: *const anyopaque) Error!u32 {
    const a = d.arena.allocator();
    const inner = try a.create(Canvas);
    const raw = try typed(a, name);
    inner.* = .{ .head = try std.fmt.allocPrint(a, "#N canvas 0 0 560 400 {s} 0", .{raw}), .owner = c };
    var low = [2]i32{ 30000, 30000 };
    var high = [2]i32{ -30000, -30000 };
    const to = try a.alloc(?u32, c.boxes.items.len);
    @memset(to, null);
    for (c.boxes.items, 0..) |*b, i| if (chosen.has(i)) {
        if (!places(b.kind)) return error.NotAPatch;
        low = .{ @min(low[0], b.x), @min(low[1], b.y) };
        high = .{ @max(high[0], b.x), @max(high[1], b.y) };
        to[i] = @intCast(inner.boxes.items.len);
        if (b.inside) |x| x.owner = inner;
        try inner.boxes.append(a, b.*);
    };
    if (inner.boxes.items.len == 0) return error.NotAPatch;
    for (inner.boxes.items) |*b| try d.place(b, b.x - low[0] + 20, b.y - low[1] + 60);
    // What comes from the same place comes in once, and what goes out of the same place
    // goes out once. They stand in the order of their boxes.
    var ins: std.ArrayList(Port) = .empty;
    var outs: std.ArrayList(Port) = .empty;
    var kept: std.ArrayList(Cord) = .empty;
    const it: u32 = @intCast(c.boxes.items.len);
    for (c.cords.items) |x| {
        if (x.from.box >= to.len or x.to.box >= to.len) continue;
        const from_in = to[x.from.box] != null;
        const to_in = to[x.to.box] != null;
        if (from_in == to_in) {
            if (from_in) try inner.cords.append(a, .{ .from = .{ .box = to[x.from.box].?, .index = x.from.index }, .to = .{ .box = to[x.to.box].?, .index = x.to.index } }) else try kept.append(a, x);
            continue;
        }
        const list = if (to_in) &ins else &outs;
        const at: u16 = for (list.items, 0..) |p, k| {
            if (std.meta.eql(p, x.from)) break @intCast(k);
        } else blk: {
            try list.append(a, x.from);
            break :blk @intCast(list.items.len - 1);
        };
        const cord: Cord = if (to_in) .{ .from = x.from, .to = .{ .box = it, .index = at } } else .{ .from = .{ .box = it, .index = at }, .to = x.to };
        for (kept.items) |y| {
            if (y.same(cord)) break;
        } else try kept.append(a, cord);
    }
    const inside: u32 = @intCast(inner.boxes.items.len);
    for ([_][]const Port{ ins.items, outs.items }, [_][]const u8{ "inlet", "outlet" }, [_]i32{ 20, high[1] - low[1] + 110 }) |list, word, y| for (list, 0..) |p, k| {
        try d.put(inner, try d.make(inner, .object, if (sounds(context, p)) try std.fmt.allocPrint(a, "{s}~", .{word}) else word, 20 + 70 * @as(i32, @intCast(k)), y));
    };
    for (c.cords.items) |x| {
        if (x.from.box >= to.len or x.to.box >= to.len) continue;
        if (to[x.from.box] == null) if (to[x.to.box]) |b| {
            const k = for (ins.items, 0..) |p, k| {
                if (std.meta.eql(p, x.from)) break k;
            } else unreachable;
            try inner.cords.append(a, .{ .from = .{ .box = inside + @as(u32, @intCast(k)), .index = 0 }, .to = .{ .box = b, .index = x.to.index } });
        };
    }
    for (outs.items, 0..) |p, k| try inner.cords.append(a, .{ .from = .{ .box = to[p.box].?, .index = p.index }, .to = .{ .box = inside + @as(u32, @intCast(ins.items.len + k)), .index = 0 } });
    c.cords = kept;
    try d.put(c, .{ .kind = .inner, .line = try std.fmt.allocPrint(a, "#X restore {d} {d} pd {s}", .{ low[0], low[1], raw }), .inside = inner, .x = low[0], .y = low[1] });
    const tag = c.boxes.items[it].tag;
    try d.remove(c, chosen);
    return @intCast(c.find(tag).?);
}

// The inlets of a patch inside stand in the order from left to right, and not in the one
// of its boxes. So the cords around it have to follow when one of them moves.
const Ports = struct { ins: []const u32 = &.{}, outs: []const u32 = &.{} };
fn portsOf(d: *Drawing, c: *const Canvas) Error!Ports {
    if (c.owner == null) return .{};
    return .{ .ins = try d.row(c, "inlet"), .outs = try d.row(c, "outlet") };
}
fn row(d: *Drawing, c: *const Canvas, word: []const u8) Error![]const u32 {
    const a = d.arena.allocator();
    var all: std.ArrayList(usize) = .empty;
    for (c.boxes.items, 0..) |*b, i| if (b.kind == .object and std.mem.eql(u8, std.mem.trimEnd(u8, nameOf(b), "~"), word)) try all.append(a, i);
    std.mem.sort(usize, all.items, c.boxes.items, struct {
        fn before(boxes: []const Box, x: usize, y: usize) bool {
            // Of two at the same place, Pd takes the later one first.
            return if (boxes[x].x == boxes[y].x) x > y else boxes[x].x < boxes[y].x;
        }
    }.before);
    const tags = try a.alloc(u32, all.items.len);
    for (tags, all.items) |*t, i| t.* = c.boxes.items[i].tag;
    return tags;
}
fn reorder(d: *Drawing, c: *Canvas, was: Ports) Error!void {
    const owner = c.owner orelse return;
    const now = try d.portsOf(c);
    if (std.mem.eql(u32, was.ins, now.ins) and std.mem.eql(u32, was.outs, now.outs)) return;
    const me: u32 = for (owner.boxes.items, 0..) |*b, i| {
        if (b.inside == c) break @intCast(i);
    } else return;
    var n: usize = 0;
    for (owner.cords.items) |x| {
        var y = x;
        if (x.to.box == me) y.to.index = follow(was.ins, now.ins, x.to.index) orelse continue;
        if (x.from.box == me) y.from.index = follow(was.outs, now.outs, x.from.index) orelse continue;
        owner.cords.items[n] = y;
        n += 1;
    }
    owner.cords.items.len = n;
}
fn follow(was: []const u32, now: []const u32, i: u16) ?u16 {
    if (i >= was.len) return i;
    return @intCast(std.mem.findScalar(u32, now, was[i]) orelse return null);
}

// The things on a patch that a hand can move, and what can be said about them.

pub const Control = enum { bng, tgl, nbx, hsl, vsl, hradio, vradio, cnv, vu };
/// What such an object is. A number box and a word box are none of these.
pub fn control(b: *const Box) ?Control {
    if (b.kind != .object) return null;
    const name = nameOf(b);
    return if (std.mem.eql(u8, name, "hdl")) .hradio else if (std.mem.eql(u8, name, "vdl")) .vradio else std.meta.stringToEnum(Control, name);
}
/// Everything about one that Pd would write, for one that is new.
pub fn usual(name: []const u8) ?[]const u8 {
    const colors = " #fcfcfc #000000 #000000";
    return switch (std.meta.stringToEnum(Control, name) orelse return null) {
        .bng => "bng 19 250 50 0 empty empty empty 0 -10 0 12" ++ colors,
        .tgl => "tgl 19 0 empty empty empty 0 -10 0 12" ++ colors ++ " 0 1",
        .nbx => "nbx 5 19 -1e+37 1e+37 0 0 empty empty empty 0 -10 0 12" ++ colors ++ " 0 256",
        .hsl => "hsl 128 19 0 127 0 0 empty empty empty -2 -10 0 12" ++ colors ++ " 0 1",
        .vsl => "vsl 19 128 0 127 0 0 empty empty empty 0 -12 0 12" ++ colors ++ " 0 1",
        .hradio => "hradio 19 1 0 8 empty empty empty 0 -10 0 12" ++ colors ++ " 0",
        .vradio => "vradio 19 1 0 8 empty empty empty 0 -10 0 12" ++ colors ++ " 0",
        .cnv => "cnv 15 160 80 empty empty empty 8 12 0 14 #203038 #c0d0d8 0",
        .vu => "vu 19 120 empty empty -1 -10 0 12 #404040 #000000 1 0",
    };
}
pub const Field = enum { name, low, high, log, steps, wide, tall, start, send, receive };
/// Which word of it says that, from the one behind its place.
fn wordOf(b: *const Box, f: Field) ?usize {
    if (b.kind == .number or b.kind == .symbol or b.kind == .list) return switch (f) {
        .wide => 0,
        .low => if (b.kind == .number) 1 else null,
        .high => if (b.kind == .number) 2 else null,
        .name => 4,
        .receive => 5,
        .send => 6,
        else => null,
    };
    return switch (control(b) orelse return null) {
        .hsl, .vsl, .nbx => switch (f) {
            .wide => 1,
            .tall => 2,
            .low => 3,
            .high => 4,
            .log => 5,
            .start => 6,
            .send => 7,
            .receive => 8,
            .name => 9,
            .steps => null,
        },
        .tgl => switch (f) {
            .wide => 1,
            .start => 2,
            .send => 3,
            .receive => 4,
            .name => 5,
            else => null,
        },
        .bng => switch (f) {
            .wide => 1,
            .start => 4,
            .send => 5,
            .receive => 6,
            .name => 7,
            else => null,
        },
        .hradio, .vradio => switch (f) {
            .wide => 1,
            .start => 3,
            .steps => 4,
            .send => 5,
            .receive => 6,
            .name => 7,
            else => null,
        },
        .cnv => switch (f) {
            .wide => 2,
            .tall => 3,
            .name => 6,
            else => null,
        },
        .vu => switch (f) {
            .wide => 1,
            .tall => 2,
            .receive => 3,
            .name => 4,
            else => null,
        },
    };
}
/// The word as the file has it, or nothing if it has no such thing. A word that says
/// that there is no name is an empty one.
pub fn get(b: *const Box, f: Field) ?[]const u8 {
    const i = wordOf(b, f) orelse return null;
    const word = nth(said(b).raw, i) orelse return null;
    return switch (f) {
        .name, .send, .receive => if (std.mem.eql(u8, word, "empty") or std.mem.eql(u8, word, "-")) "" else word,
        else => word,
    };
}
fn nth(raw: []const u8, i: usize) ?[]const u8 {
    var it = Words{ .text = raw };
    for (0..i) |_| _ = it.next() orelse return null;
    return it.next();
}
/// Any of the other words, such as a color. From the one behind the place.
pub fn wordAt(b: *const Box, i: usize) ?[]const u8 {
    return nth(said(b).raw, i);
}
/// Another word there. A control that says nothing about itself says all of it first.
pub fn set(d: *Drawing, b: *Box, f: Field, now: []const u8) Error!void {
    const a = d.arena.allocator();
    const i = wordOf(b, f) orelse return;
    if (control(b) != null and wordAt(b, i) == null) b.line = try std.fmt.allocPrint(a, "#X obj {d} {d} {s}", .{ b.x, b.y, usual(@tagName(control(b).?)).? });
    if (control(b) == null and wordAt(b, i) == null) b.line = try std.fmt.allocPrint(a, "#X {s} {d} {d} {s}", .{ switch (b.kind) {
        .number => "floatatom",
        .symbol => "symbolatom",
        else => "listbox",
    }, b.x, b.y, usualAtom(b.kind) });
    const word = switch (f) {
        .name, .send, .receive => blk: {
            const none: []const u8 = if (control(b) != null) "empty" else "-";
            // A name is one word.
            const one = try a.dupe(u8, std.mem.trim(u8, now, " "));
            std.mem.replaceScalar(u8, one, ' ', '_');
            const raw = try typed(a, one);
            break :blk if (raw.len == 0) none else raw;
        },
        else => try std.fmt.allocPrint(a, "{d}", .{numberOf(now)}),
    };
    var it = Words{ .text = b.line };
    for (0..4 + i) |_| _ = it.next();
    const front = b.line[0..it.at];
    _ = it.next();
    b.line = try std.fmt.allocPrint(a, "{s} {s}{s}", .{ front, word, b.line[it.at..] });
}
pub fn usualAtom(kind: Kind) []const u8 {
    return switch (kind) {
        .number => "5 0 0 0 - - - 0",
        .symbol => "10 0 0 0 - - - 0",
        else => "20 0 0 0 - - - 0",
    };
}

const testing = std.testing;
const sample =
    \\#N canvas 80 60 640 520 12;
    \\#X declare -path x;
    \\#X text 20 15 One voice: two saws \, and an envelope that
    \\opens the filter too., f 30;
    \\#X obj 20 45 osc~ 440;
    \\#X msg 20 90 set \$1 \; pd dsp 1;
    \\#N canvas 0 0 450 300 mix 0;
    \\#X obj 20 20 inlet~;
    \\#X obj 90 20 inlet~;
    \\#X obj 20 120 outlet~;
    \\#X connect 0 0 2 0;
    \\#X connect 1 0 2 0;
    \\#X restore 20 150 pd mix;
    \\#N canvas 0 0 450 300 (subpatch) 0;
    \\#X array wave 4 float 3;
    \\#A 0 0 1 0 -1;
    \\#X coords 0 1 4 -1 200 140 1;
    \\#X restore 300 20 graph;
    \\#X obj 200 200 hsl 128 15 0 0.95 0 1 feedback empty FEED_BACK 4 -9 0 11 #dfe7ea #1f6f78 #1c2b30 6016 1;
    \\#X floatatom 300 200 5 0 0 0 - - - 0;
    \\#X connect 1 0 3 0;
    \\#X connect 2 0 3 1;
    \\#X connect 3 0 6 0;
    \\
;
fn stays(text: []const u8) !void {
    var d = try read(testing.allocator, text);
    defer d.deinit();
    const again = try d.write(testing.allocator);
    defer testing.allocator.free(again);
    try testing.expectEqualStrings(text, again);
}
test "a patch that nobody touches is written as it was" {
    try stays(sample);
    try stays("#!/usr/bin/env pd\n#N canvas 0 0 450 300 12;\n#X obj 1 2;\n");
    for ([_][]const u8{ "Sea Anemone", "anemone-voice", "Blowhole", "Fiddler Crab", "Empty Shell", "Rock Pool" }) |name| {
        inline for (.{ "Sea Anemone", "anemone-voice", "Blowhole", "Fiddler Crab", "Empty Shell", "Rock Pool" }) |x| if (std.mem.eql(u8, x, name)) try stays(@embedFile("patches/" ++ x ++ ".pd"));
    }
}
test "what is no patch is refused, whatever it is" {
    for ([_][]const u8{ "", "hello", "#N canvas 0 0 1 1 12", "#X obj 1 1 osc~;\n", "#N canvas 0 0 1 1 12;\n#X restore 1 1 pd;\n", "#N canvas;\n#N canvas;\n", "#N canvas;\n#X connect 1 2 3;\n", "#N canvas;\n#X connect 1 2 3 -4;\n" }) |bad| try testing.expectError(error.NotAPatch, read(testing.allocator, bad));
    try testing.expectError(error.TooOld, read(testing.allocator, "#N canvas;\n#X graph graph1 0 -1 100 1;\n"));
    var rng = std.Random.DefaultPrng.init(5);
    const r = rng.random();
    for (0..4000) |_| {
        const bad = try testing.allocator.dupe(u8, sample);
        defer testing.allocator.free(bad);
        for (0..r.intRangeAtMost(usize, 1, 6)) |_| bad[r.uintLessThan(usize, bad.len)] = if (r.boolean()) ";,\\ \n#X$1"[r.uintLessThan(usize, 9)] else r.int(u8);
        var d = read(testing.allocator, bad[0..r.uintAtMost(usize, bad.len)]) catch continue;
        defer d.deinit();
        // Whatever it was understood as, it is understood as the same again.
        const one = try d.write(testing.allocator);
        defer testing.allocator.free(one);
        var e = try read(testing.allocator, one);
        defer e.deinit();
        const two = try e.write(testing.allocator);
        defer testing.allocator.free(two);
        try testing.expectEqualStrings(one, two);
        for (d.root.boxes.items) |*b| {
            const text = try shown(testing.allocator, b);
            testing.allocator.free(text);
            _ = d.root.face();
            _ = control(b);
            for (std.enums.values(Field)) |f| _ = get(b, f);
        }
    }
}
test "what is typed comes back as it was typed" {
    for ([_][2][]const u8{
        .{ "osc~ 440", "osc~ 440" },
        .{ "expr pow(2, $f1/1200)", "expr pow(2 \\, \\$f1/1200)" },
        .{ "1, 2 100", "1 \\, 2 100" },
        .{ "set $1;\npd dsp 1", "set \\$1 \\; pd dsp 1" },
        .{ "$0-wave", "\\$0-wave" },
        .{ "a\\ b", "a\\ b" },
        .{ "one\\, two", "one\\\\\\, two" },
        .{ "", "" },
    }) |x| {
        const raw = try typed(testing.allocator, x[0]);
        defer testing.allocator.free(raw);
        try testing.expectEqualStrings(x[1], raw);
        const line = try std.fmt.allocPrint(testing.allocator, "#X msg 1 2 {s}, f 9", .{raw});
        defer testing.allocator.free(line);
        const back = try shown(testing.allocator, &.{ .kind = .message, .line = line });
        defer testing.allocator.free(back);
        try testing.expectEqualStrings(x[0], back);
        try testing.expectEqual(9, said(&.{ .kind = .message, .line = line }).wide.?);
    }
    // Any text at all makes one line, and stays the same from then on.
    var rng = std.Random.DefaultPrng.init(8);
    for (0..5000) |_| {
        var buf: [12]u8 = undefined;
        for (&buf) |*c| c.* = "ab ,;$1\\\n~"[rng.random().uintLessThan(usize, 10)];
        const raw = try typed(testing.allocator, &buf);
        defer testing.allocator.free(raw);
        const file = try std.fmt.allocPrint(testing.allocator, "#N canvas;\n#X msg 1 2 {s};\n", .{raw});
        defer testing.allocator.free(file);
        var d = try read(testing.allocator, file);
        defer d.deinit();
        try testing.expectEqual(1, d.root.boxes.items.len);
        const back = try shown(testing.allocator, &d.root.boxes.items[0]);
        defer testing.allocator.free(back);
        const again = try typed(testing.allocator, back);
        defer testing.allocator.free(again);
        try testing.expectEqualStrings(raw, again);
    }
}
fn expectText(d: *const Drawing, lines: []const u8) !void {
    const now = try d.write(testing.allocator);
    defer testing.allocator.free(now);
    if (std.mem.find(u8, now, lines) == null) {
        std.debug.print("\n{s}\n", .{now});
        return error.TestExpectedText;
    }
}
fn silent(_: *const anyopaque, _: Port) bool {
    return true;
}
test "boxes come, move and go, and the cords go with them" {
    var d = try read(testing.allocator, sample);
    defer d.deinit();
    const c = d.root;
    try testing.expectEqual(7, c.boxes.items.len);
    try testing.expectEqual(Canvas.Face{ .w = 200, .h = 140, .x = 0, .y = 0, .named = true }, c.boxes.items[4].inside.?.face().?);
    const i = try d.add(c, .object, "*~ $1", 40, 300);
    try testing.expect(try d.connect(c, .{ .from = .{ .box = 3, .index = 0 }, .to = .{ .box = i, .index = 0 } }));
    try testing.expect(!try d.connect(c, .{ .from = .{ .box = 3, .index = 0 }, .to = .{ .box = i, .index = 0 } }));
    try expectText(&d, "#X obj 40 300 *~ \\$1;\n#X connect 1 0 3 0;\n#X connect 2 0 3 1;\n#X connect 3 0 6 0;\n#X connect 3 0 7 0;\n");
    var some = Set{};
    some.put(0, true);
    some.put(2, true);
    try d.move(c, &some, 5, -5);
    // Only its place is another one. Even the line that was broken still is.
    try expectText(&d, "#X text 25 10 One voice: two saws \\, and an envelope that\nopens the filter too., f 30;\n");
    try d.remove(c, &some);
    try expectText(&d, "#X connect 0 0 1 0;\n#X connect 1 0 4 0;\n#X connect 1 0 5 0;\n");
    try d.retype(c, 0, "phasor~ 5");
    try expectText(&d, "#X obj 20 45 phasor~ 5;\n");
    // A patch inside keeps what is in it when it gets another name.
    try d.retype(c, 1, "pd mixer");
    try expectText(&d, "#N canvas 0 0 450 300 mixer 0;\n#X obj 20 20 inlet~;\n");
    try expectText(&d, "#X restore 20 150 pd mixer;\n");
    _ = try d.add(c, .object, "pd new", 1, 2);
    try expectText(&d, "#N canvas 0 0 450 300 new 0;\n#X restore 1 2 pd new;\n");
}
test "an inlet that moves past another one takes its cord along" {
    var d = try read(testing.allocator, sample);
    defer d.deinit();
    const inner = d.root.boxes.items[3].inside.?;
    var one = Set{};
    one.put(0, true);
    try d.move(inner, &one, 200, 0);
    try expectText(&d, "#X connect 1 0 3 1;\n#X connect 2 0 3 0;\n#X connect 3 0 6 0;\n");
    try d.remove(inner, &one);
    try expectText(&d, "#X floatatom 300 200 5 0 0 0 - - - 0;\n#X connect 2 0 3 0;\n#X connect 3 0 6 0;\n");
    _ = try d.add(inner, .object, "inlet", 0, 0);
    try expectText(&d, "#X connect 2 0 3 1;\n");
}
test "boxes are copied, pasted and put into a patch of their own" {
    var d = try read(testing.allocator, sample);
    defer d.deinit();
    const c = d.root;
    var some = Set{};
    some.put(1, true);
    some.put(3, true);
    const text = try copy(testing.allocator, c, &some);
    defer testing.allocator.free(text);
    try testing.expect(std.mem.endsWith(u8, text, "#X restore 20 150 pd mix;\n#X connect 0 0 1 0;\n"));
    const new = try d.paste(c, text, 10, 10);
    try testing.expectEqual(2, new.count());
    try expectText(&d, "#X connect 7 0 8 0;\n");
    try testing.expectError(error.NotAPatch, d.paste(c, "Dear reader", 0, 0));
    try testing.expectError(error.NotAPatch, d.paste(c, "", 0, 0));
    // The message and the mix: the sound comes in, the number box is outside.
    var two = Set{};
    two.put(2, true);
    two.put(3, true);
    const at = try d.wrap(c, &two, "voice", &silent, "");
    try testing.expectEqual(c.boxes.items.len - 1, at);
    const inner = c.boxes.items[at].inside.?;
    try testing.expectEqual(4, inner.boxes.items.len);
    try expectText(&d, "#X obj 20 20 inlet~;\n#X obj 20 170 outlet~;\n#X connect 0 0 1 1;\n#X connect 2 0 1 0;\n#X connect 1 0 3 0;\n#X restore 20 90 pd voice;\n");
    try expectText(&d, "#X connect 1 0 7 0;\n#X connect 7 0 4 0;\n");
    const all = try d.write(testing.allocator);
    defer testing.allocator.free(all);
    try stays(all);
}
test "a control tells its name and its ends, and takes others" {
    var d = try read(testing.allocator, sample);
    defer d.deinit();
    const b = &d.root.boxes.items[5];
    try testing.expectEqual(.hsl, control(b).?);
    try testing.expectEqualStrings("FEED_BACK", get(b, .name).?);
    try testing.expectEqualStrings("0.95", get(b, .high).?);
    try testing.expectEqualStrings("", get(b, .receive).?);
    try testing.expectEqual(null, get(b, .steps));
    try d.set(b, .high, "2.5");
    try d.set(b, .name, "How much");
    try d.set(b, .send, "");
    try expectText(&d, "hsl 128 15 0 2.5 0 1 empty empty How_much 4 -9 0 11 #dfe7ea #1f6f78 #1c2b30 6016 1;\n");
    const n = &d.root.boxes.items[6];
    try d.set(n, .high, "10");
    try d.set(n, .name, "Pitch");
    try expectText(&d, "#X floatatom 300 200 5 0 10 0 Pitch - - 0;\n");
    // One that was only typed.
    const i = try d.add(d.root, .object, "vsl", 5, 6);
    try d.set(&d.root.boxes.items[i], .low, "-1");
    try expectText(&d, "#X obj 5 6 vsl 19 128 -1 127 0 0 empty");
}
