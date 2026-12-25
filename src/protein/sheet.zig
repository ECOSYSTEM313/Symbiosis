//! What can be done to a text with the mouse. Boxes and cables are only another way to
//! look at it: a cable is a name in a line, and a box is a line. Everything here takes
//! a text that has no mistake and gives another one.
const std = @import("std");
const blocks = @import("blocks.zig");
const Program = @import("code.zig");
const Op = blocks.Op;
const Part = Program.Part;
const Box = Program.Box;

pub const Error = error{ OutOfMemory, Fault, NoRoom, NoSuchBox, BadName };
/// Where a box stands on the sheet, in points.
pub const Spot = struct { x: i32, y: i32 };

/// The names in a part of the text, and whether what they were before is meant.
pub const Names = struct {
    text: []const u8,
    at: usize,
    to: usize,
    pub fn of(text: []const u8, part: Part) Names {
        return .{ .text = text, .at = part.from, .to = part.to };
    }
    /// `at` is the name with everything that belongs to it, as in `prev(name)`.
    pub fn next(n: *Names) ?struct { name: []const u8, at: Part, before: bool } {
        while (n.word()) |a| {
            const name = n.text[a.from..a.to];
            const rest = std.mem.trimStart(u8, n.text[a.to..n.to], " \t");
            if (rest.len == 0 or rest[0] != '(') return .{ .name = name, .at = a, .before = false };
            if (!std.mem.eql(u8, name, "prev")) continue;
            const b = n.word() orelse return null;
            const end = std.mem.findScalarPos(u8, n.text[0..n.to], b.to, ')') orelse return null;
            n.at = end + 1;
            return .{ .name = n.text[b.from..b.to], .at = .{ .from = a.from, .to = @intCast(end + 1) }, .before = true };
        }
        return null;
    }
    fn word(n: *Names) ?Part {
        while (n.at < n.to) : (n.at += 1) {
            const c = n.text[n.at];
            if (std.ascii.isDigit(c) or c == '.') {
                while (n.at + 1 < n.to and (std.ascii.isDigit(n.text[n.at + 1]) or n.text[n.at + 1] == '.')) n.at += 1;
                continue;
            }
            if (!(std.ascii.isAlphabetic(c) or c == '_')) continue;
            const from = n.at;
            while (n.at < n.to and (std.ascii.isAlphanumeric(n.text[n.at]) or n.text[n.at] == '_')) n.at += 1;
            return .{ .from = @intCast(from), .to = @intCast(n.at) };
        }
        return null;
    }
};
/// The text with something else in this place.
pub fn put(alloc: std.mem.Allocator, text: []const u8, at: Part, new: []const u8) ![]u8 {
    return std.mem.concat(alloc, u8, &.{ text[0..at.from], new, text[at.to..] });
}
/// A line and what ends it.
fn whole(text: []const u8, inside: usize) Part {
    const from = if (std.mem.findScalarLast(u8, text[0..inside], '\n')) |i| i + 1 else 0;
    const to = if (std.mem.findScalarPos(u8, text, inside, '\n')) |i| i + 1 else text.len;
    return .{ .from = @intCast(from), .to = @intCast(to) };
}
fn translate(alloc: std.mem.Allocator, text: []const u8) !Program {
    var f = Program.Fault{};
    return Program.compile(alloc, text, &f);
}
fn sortOf(text: []const u8) !blocks.Sort {
    return (Program.head(text) orelse return error.Fault)[0];
}
fn known(p: *const Program, text: []const u8, name: []const u8) bool {
    for (p.sort.inputs()) |x| if (std.mem.eql(u8, x, name)) return true;
    for (p.knobs[0..p.knob_count]) |*k| if (std.mem.eql(u8, k.name.text(), name)) return true;
    return p.boxOf(text, name) != null;
}
/// A name that is not there yet, made from a word.
fn fresh(p: *const Program, text: []const u8, word: []const u8, buf: *[Program.longest_name]u8) ![]const u8 {
    for (1..1000) |n| {
        const name = std.fmt.bufPrint(buf, "{s}{d}", .{ word[0..@min(word.len, 12)], n }) catch return error.NoRoom;
        if (!known(p, text, name) and !Program.taken(name)) return name;
    }
    return error.NoRoom;
}
pub const Made = struct { text: []u8, name: Program.Name };
/// Another block, right before what comes out. What it needs first is there already.
pub fn add(alloc: std.mem.Allocator, text: []const u8, op: ?Op, spot: ?Spot) Error!Made {
    var p = try translate(alloc, text);
    defer p.deinit();
    var room: [Program.longest_name]u8 = undefined;
    const name = try fresh(&p, text, if (op) |o| @tagName(o) else "sum", &room);
    var line: [256]u8 = undefined;
    var w = std.Io.Writer.fixed(&line);
    w.print("{s} = ", .{name}) catch unreachable;
    if (op) |o| {
        w.print("{t}(", .{o}) catch unreachable;
        for (blocks.of(o).?.args, 0..) |arg, i| {
            if (i > 0) w.writeAll(", ") catch unreachable;
            const has = for (p.sort.inputs()) |x| {
                if (std.mem.eql(u8, x, arg.name)) break true;
            } else false;
            if (arg.usual) |v| w.print("{d}", .{v}) catch unreachable else if (has) w.writeAll(arg.name) catch unreachable else w.writeAll(if (std.mem.eql(u8, arg.name, "hz")) "1000" else if (std.mem.eql(u8, arg.name, "ms")) "100" else "0") catch unreachable;
        }
        w.writeByte(')') catch unreachable;
    } else w.writeByte('0') catch unreachable;
    w.writeByte('\n') catch unreachable;
    const out = whole(text, p.boxOf(text, "out").?.name.from).from;
    const new = try put(alloc, text, .{ .from = out, .to = out }, w.buffered());
    errdefer alloc.free(new);
    const made = Program.Name.from(name);
    const at = spot orelse return .{ .text = new, .name = made };
    defer alloc.free(new);
    return .{ .text = try place(alloc, new, made.text(), at), .name = made };
}
/// Another knob, behind the last one.
pub fn addKnob(alloc: std.mem.Allocator, text: []const u8, spot: ?Spot) Error!Made {
    var p = try translate(alloc, text);
    defer p.deinit();
    if (p.many == Program.most_knobs) return error.NoRoom;
    var room: [Program.longest_name]u8 = undefined;
    const name = try fresh(&p, text, "knob", &room);
    const at = if (p.many > 0) whole(text, p.knob_lines[p.order[p.many - 1]].from).to else whole(text, std.mem.find(u8, text, "protein").?).to;
    var line: [80]u8 = undefined;
    const new = try put(alloc, text, .{ .from = at, .to = at }, std.fmt.bufPrint(&line, "knob {s} 0 to 1 at 0.5\n", .{name}) catch unreachable);
    errdefer alloc.free(new);
    const made = Program.Name.from(name);
    const there = spot orelse return .{ .text = new, .name = made };
    defer alloc.free(new);
    return .{ .text = try place(alloc, new, made.text(), there), .name = made };
}
/// Takes a box or a knob away. Where it was needed, there is 0 now.
pub fn remove(alloc: std.mem.Allocator, text: []const u8, name: []const u8) Error![]u8 {
    if (std.mem.eql(u8, name, "out")) return error.NoSuchBox;
    var p = try translate(alloc, text);
    defer p.deinit();
    const at = try lineOf(&p, text, name);
    const without = try exchange(alloc, &p, text, name, "0", true);
    defer alloc.free(without);
    // Everything before the line may have changed its length, so it is looked up again.
    const line = whole(text, at.from);
    var row: usize = 0;
    for (text[0..line.from]) |c| row += @intFromBool(c == '\n');
    var from: usize = 0;
    for (0..row) |_| from = std.mem.findScalarPos(u8, without, from, '\n').? + 1;
    const gone = try put(alloc, without, whole(without, from), "");
    defer alloc.free(gone);
    return place(alloc, gone, name, null);
}
/// Another name, everywhere.
pub fn rename(alloc: std.mem.Allocator, text: []const u8, name: []const u8, new: []const u8) Error![]u8 {
    var p = try translate(alloc, text);
    defer p.deinit();
    if (std.mem.eql(u8, name, "out") or !Program.isName(new) or new.len > Program.longest_name or Program.taken(new) or known(&p, text, new) or std.mem.eql(u8, new, "out")) return error.BadName;
    const at = try lineOf(&p, text, name);
    // The later ones first, so that places before them stay where they are.
    const spot = spotOf(text, name);
    const cleared = try exchange(alloc, &p, text, name, new, false);
    defer alloc.free(cleared);
    var row: usize = 0;
    for (text[0..at.from]) |c| row += @intFromBool(c == '\n');
    var from: usize = 0;
    for (0..row) |_| from = std.mem.findScalarPos(u8, cleared, from, '\n').? + 1;
    const line = whole(cleared, from);
    const start = std.mem.findPos(u8, cleared, line.from, name).?;
    // A knob is called "knob" only by the word before its name.
    const there = if (p.boxOf(text, name) == null) std.mem.findPos(u8, cleared, line.from + "knob".len + (std.mem.find(u8, cleared[line.from..line.to], "knob").?), name).? else start;
    const named = try put(alloc, cleared, .{ .from = @intCast(there), .to = @intCast(there + name.len) }, new);
    const old = spot orelse return named;
    defer alloc.free(named);
    const moved = try place(alloc, named, name, null);
    defer alloc.free(moved);
    return place(alloc, moved, new, old);
}
/// What a line says behind its name: the expression of a box, or the way of a knob.
pub fn saysOf(p: *const Program, text: []const u8, name: []const u8) ?Part {
    if (p.boxOf(text, name)) |b| return b.is;
    for (p.knobs[0..p.knob_count], p.knob_lines[0..p.knob_count]) |*k, at| {
        if (!std.mem.eql(u8, k.name.text(), name)) continue;
        // The name follows the word at the beginning of the line.
        const first = std.mem.findPos(u8, text, at.from, "knob").? + "knob".len;
        var from = std.mem.findPos(u8, text, first, name).? + name.len;
        while (from < at.to and (text[from] == ' ' or text[from] == '\t')) from += 1;
        const line = whole(text, at.from);
        const end = std.mem.findScalarPos(u8, text[0..line.to], from, '#') orelse line.to;
        return .{ .from = @intCast(from), .to = @intCast(from + std.mem.trimEnd(u8, text[from..end], " \t\r\n").len) };
    }
    return null;
}
/// Another expression for a box, or another way for a knob. The name stays.
pub fn write(alloc: std.mem.Allocator, text: []const u8, name: []const u8, new: []const u8) Error![]u8 {
    var p = try translate(alloc, text);
    defer p.deinit();
    return put(alloc, text, saysOf(&p, text, name) orelse return error.NoSuchBox, new);
}
/// Another box or knob that says the same, right behind this one.
pub fn twin(alloc: std.mem.Allocator, text: []const u8, name: []const u8, spot: ?Spot) Error!Made {
    var p = try translate(alloc, text);
    defer p.deinit();
    const box = p.boxOf(text, name);
    if (box == null and p.many == Program.most_knobs) return error.NoRoom;
    const says = saysOf(&p, text, name) orelse return error.NoSuchBox;
    var room: [Program.longest_name]u8 = undefined;
    const bare = std.mem.trimEnd(u8, name, "0123456789");
    const new = try fresh(&p, text, if (bare.len > 0) bare else "box", &room);
    // What comes out stays the last line.
    const old = whole(text, (try lineOf(&p, text, name)).from);
    const at: Part = if (std.mem.eql(u8, name, "out")) .{ .from = old.from, .to = old.from } else .{ .from = old.to, .to = old.to };
    const line = try std.fmt.allocPrint(alloc, "{s}{s}{s} {s}\n", .{ if (box == null) "knob " else "", new, if (box == null) "" else " =", text[says.from..says.to] });
    defer alloc.free(line);
    const all = try put(alloc, text, at, line);
    errdefer alloc.free(all);
    const made = Program.Name.from(new);
    const there = spot orelse return .{ .text = all, .name = made };
    defer alloc.free(all);
    return .{ .text = try place(alloc, all, made.text(), there), .name = made };
}
/// What the Protein is called.
pub fn entitle(alloc: std.mem.Allocator, text: []const u8, title: []const u8) Error![]u8 {
    const bare = std.mem.trim(u8, title, " \t");
    if (bare.len == 0 or std.mem.findAny(u8, bare, "#\n\r") != null) return error.BadName;
    const now = (Program.head(text) orelse return error.Fault);
    const from = std.mem.find(u8, text, "protein").?;
    const line = whole(text, from);
    const end = std.mem.findScalarPos(u8, text[0..line.to], from, '#') orelse line.to;
    const kept = std.mem.trimEnd(u8, text[from..end], " \t\r\n").len + from;
    var room: [80]u8 = undefined;
    const said = std.fmt.bufPrint(&room, "protein {t} {s}", .{ now[0], Program.Name.from(bare).text() }) catch return error.BadName;
    return put(alloc, text, .{ .from = @intCast(from), .to = @intCast(kept) }, said);
}
fn lineOf(p: *const Program, text: []const u8, name: []const u8) !Part {
    if (p.boxOf(text, name)) |b| return b.all;
    for (p.knobs[0..p.knob_count], p.knob_lines[0..p.knob_count]) |*k, line| if (std.mem.eql(u8, k.name.text(), name)) return line;
    return error.NoSuchBox;
}
/// Puts something in the place of a name in all boxes. `all` means `prev(name)` as well,
/// and otherwise only the name in it changes.
fn exchange(alloc: std.mem.Allocator, p: *const Program, text: []const u8, name: []const u8, new: []const u8, all: bool) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    var at: usize = 0;
    for (p.boxes) |*b| {
        var names = Names.of(text, b.is);
        while (names.next()) |x| {
            if (!std.mem.eql(u8, x.name, name)) continue;
            const from = if (x.before and !all) @intFromPtr(x.name.ptr) - @intFromPtr(text.ptr) else x.at.from;
            const to = if (x.before and !all) from + name.len else x.at.to;
            try out.appendSlice(alloc, text[at..from]);
            try out.appendSlice(alloc, new);
            at = to;
        }
    }
    try out.appendSlice(alloc, text[at..]);
    return out.toOwnedSlice(alloc);
}
/// Whether what a box gives depends on another one in the same frame.
fn needs(p: *const Program, text: []const u8, box: usize, on: usize, depth: usize) bool {
    if (box == on) return true;
    if (depth > p.boxes.len) return false;
    var names = Names.of(text, p.boxes[box].is);
    while (names.next()) |x| {
        if (x.before) continue;
        const k = indexOf(p, text, x.name) orelse continue;
        // Nothing needs what comes later, so this ends.
        if (k < on) continue;
        if (needs(p, text, k, on, depth + 1)) return true;
    }
    return false;
}
fn indexOf(p: *const Program, text: []const u8, name: []const u8) ?usize {
    for (p.boxes, 0..) |*b, i| if (std.mem.eql(u8, text[b.name.from..b.name.to], name)) return i;
    return null;
}
/// Leads a cable from something with a name into a box: into one of its inputs, or to
/// what is there already, as one more. A cable that goes backwards brings what was there
/// one frame before.
pub fn connect(alloc: std.mem.Allocator, text: []const u8, from: []const u8, to: []const u8, feed: ?usize) Error![]u8 {
    var p = try translate(alloc, text);
    defer p.deinit();
    if (!known(&p, text, from)) return error.NoSuchBox;
    const b = indexOf(&p, text, to) orelse return error.NoSuchBox;
    const a = indexOf(&p, text, from);
    const circle = if (a) |i| needs(&p, text, i, b, 0) else false;
    var buf: [Program.longest_name + 6]u8 = undefined;
    const word = if (circle) std.fmt.bufPrint(&buf, "prev({s})", .{from}) catch unreachable else from;
    const wired = try fill(alloc, &p, text, b, feed, word);
    if (circle or a == null or a.? < b) return wired;
    defer alloc.free(wired);
    return reorder(alloc, &p, text, wired, b, a.?);
}
/// Gives an input a number or an expression.
pub fn set(alloc: std.mem.Allocator, text: []const u8, box: []const u8, feed: usize, new: []const u8) Error![]u8 {
    var p = try translate(alloc, text);
    defer p.deinit();
    const b = indexOf(&p, text, box) orelse return error.NoSuchBox;
    return fill(alloc, &p, text, b, feed, new);
}
fn fill(alloc: std.mem.Allocator, p: *const Program, text: []const u8, b: usize, feed: ?usize, new: []const u8) Error![]u8 {
    const x = &p.boxes[b];
    const is = text[x.is.from..x.is.to];
    if (x.op) |op| if (feed) |k| {
        const args = blocks.of(op).?.args;
        if (k >= args.len) return error.NoSuchBox;
        if (k < x.count) return put(alloc, text, x.feeds[k].at, new);
        // The ones between that nobody has written get their usual numbers.
        var room: [256]u8 = undefined;
        var w = std.Io.Writer.fixed(&room);
        for (x.count..k + 1) |i| {
            if (i > 0) w.writeAll(", ") catch return error.NoRoom;
            if (i == k) w.writeAll(new) catch return error.NoRoom else w.print("{d}", .{args[i].usual orelse 0}) catch return error.NoRoom;
        }
        return put(alloc, text, .{ .from = x.is.to - 1, .to = x.is.to - 1 }, w.buffered());
    };
    if (feed) |k| {
        if (k >= x.count) return error.NoSuchBox;
        // In a formula, the same name can stand in several places.
        const old = x.feeds[k];
        const name = text[old.name.from..old.name.to];
        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(alloc);
        var at: usize = 0;
        var names = Names.of(text, x.is);
        while (names.next()) |n| if (n.before == (old.what == .before) and std.mem.eql(u8, n.name, name)) {
            try out.appendSlice(alloc, text[at..n.at.from]);
            const bare = Program.isName(new) or std.mem.startsWith(u8, new, "prev(") or std.fmt.parseFloat(f32, new) != error.InvalidCharacter and new[0] != '-';
            if (!bare) try out.append(alloc, '(');
            try out.appendSlice(alloc, new);
            if (!bare) try out.append(alloc, ')');
            at = n.at.to;
        };
        try out.appendSlice(alloc, text[at..]);
        return out.toOwnedSlice(alloc);
    }
    // One more: it is added to what there is.
    if (std.mem.eql(u8, std.mem.trim(u8, is, " "), "0")) return put(alloc, text, x.is, new);
    const compares = std.mem.findAny(u8, is, "<>") != null;
    const more = if (compares) try std.fmt.allocPrint(alloc, "({s}) + {s}", .{ is, new }) else try std.fmt.allocPrint(alloc, "{s} + {s}", .{ is, new });
    defer alloc.free(more);
    return put(alloc, text, x.is, more);
}
/// A box needs one that comes later. It goes behind that one, and with it whatever
/// stands between them and needs it.
fn reorder(alloc: std.mem.Allocator, p: *const Program, text: []const u8, wired: []const u8, b: usize, a: usize) Error![]u8 {
    var moves: [Program.most_boxes]bool = @splat(false);
    for (b..a) |i| moves[i] = needs(p, text, i, b, 0);
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    var held: std.ArrayList(u8) = .empty;
    defer held.deinit(alloc);
    // Lines have stayed lines, so their numbers still count.
    var lines = std.mem.splitScalar(u8, wired, '\n');
    var row: usize = 0;
    while (lines.next()) |line| : (row += 1) {
        const box = for (p.boxes, 0..) |*x, i| {
            if (x.line == row) break i;
        } else null;
        const to = if (box != null and moves[box.?]) &held else &out;
        try to.appendSlice(alloc, line);
        if (lines.index != null or to == &held) try to.append(alloc, '\n');
        if (box == a) {
            if (lines.index == null) try out.append(alloc, '\n');
            try out.appendSlice(alloc, held.items);
            held.clearRetainingCapacity();
        }
    }
    return out.toOwnedSlice(alloc);
}

/// Where somebody has put a box.
pub fn spotOf(text: []const u8, name: []const u8) ?Spot {
    var lines = std.mem.splitScalar(u8, text[Program.body(text).len..], '\n');
    _ = lines.next();
    while (lines.next()) |line| {
        var words = std.mem.tokenizeAny(u8, line, " \t\r");
        if (!std.mem.eql(u8, words.next() orelse continue, name)) continue;
        const x = std.fmt.parseInt(i32, words.next() orelse return null, 10) catch return null;
        const y = std.fmt.parseInt(i32, words.next() orelse return null, 10) catch return null;
        return .{ .x = std.math.clamp(x, -limit, limit), .y = std.math.clamp(y, -limit, limit) };
    }
    return null;
}
pub const limit = 4000;
/// Puts a box somewhere, or lets it go back to where it would be by itself.
pub fn place(alloc: std.mem.Allocator, text: []const u8, name: []const u8, spot: ?Spot) Error![]u8 {
    const body = Program.body(text);
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    try out.appendSlice(alloc, body);
    if (body.len > 0 and body[body.len - 1] != '\n') try out.append(alloc, '\n');
    const start = out.items.len;
    try out.appendSlice(alloc, Program.mark ++ "\n");
    const empty = out.items.len;
    var lines = std.mem.splitScalar(u8, text[body.len..], '\n');
    _ = lines.next();
    while (lines.next()) |line| {
        var words = std.mem.tokenizeAny(u8, line, " \t\r");
        const word = words.next() orelse continue;
        if (std.mem.eql(u8, word, name)) continue;
        try out.appendSlice(alloc, std.mem.trim(u8, line, " \t\r"));
        try out.append(alloc, '\n');
    }
    if (spot) |s| {
        var buf: [64]u8 = undefined;
        try out.appendSlice(alloc, std.fmt.bufPrint(&buf, "{s} {d} {d}\n", .{ name, std.math.clamp(s.x, -limit, limit), std.math.clamp(s.y, -limit, limit) }) catch return error.NoRoom);
    }
    if (out.items.len == empty) out.shrinkRetainingCapacity(start);
    return out.toOwnedSlice(alloc);
}
/// Another program for the same places.
pub fn retext(alloc: std.mem.Allocator, old: []const u8, body: []const u8) ![]u8 {
    const spots = old[Program.body(old).len..];
    const line = if (body.len > 0 and body[body.len - 1] != '\n' and spots.len > 0) "\n" else "";
    return std.mem.concat(alloc, u8, &.{ body, line, spots });
}

/// The new text, in which every knob of the old one has the number that it had. `kept`
/// says which numbers still belong to the same knob.
pub const Kept = struct { text: []u8, kept: [Program.most_knobs]bool = @splat(false) };
pub fn keep(alloc: std.mem.Allocator, old: []const u8, new: []const u8) Error!Kept {
    var a = try translate(alloc, old);
    defer a.deinit();
    var b = try translate(alloc, new);
    defer b.deinit();
    const none = Program.most_knobs;
    var to: [Program.most_knobs]u8 = @splat(none);
    var used: [Program.most_knobs]bool = @splat(false);
    var out = Kept{ .text = undefined };
    for (b.order[0..b.many], to[0..b.many], 0..) |i, *x, k| {
        const name = b.knobs[i].name.text();
        x.* = for (a.order[0..a.many]) |j| {
            if (std.mem.eql(u8, a.knobs[j].name.text(), name)) break j;
        } else blk: {
            // One in the same place may only have another name.
            if (a.many != b.many) continue;
            const j = a.order[k];
            for (b.order[0..b.many]) |n| if (std.mem.eql(u8, b.knobs[n].name.text(), a.knobs[j].name.text())) continue;
            break :blk j;
        };
        used[x.*] = true;
        out.kept[x.*] = true;
    }
    // A new one takes a number that nobody had, so that it does not begin to move by
    // itself.
    for ([_]bool{ true, false }) |careful| for (to[0..b.many]) |*x| {
        if (x.* != none) continue;
        for (&used, 0..) |*u, i| {
            if (u.* or careful and a.knobs[i].name.len > 0) continue;
            u.* = true;
            x.* = @intCast(i);
            break;
        }
    };
    var plain = true;
    for (to[0..b.many], 0..) |x, k| plain = plain and x == k;
    const body = Program.body(new);
    var text: std.ArrayList(u8) = .empty;
    errdefer text.deinit(alloc);
    try text.appendSlice(alloc, body);
    var marked = false;
    var lines = std.mem.splitScalar(u8, new[body.len..], '\n');
    _ = lines.next();
    while (lines.next()) |line| {
        var words = std.mem.tokenizeAny(u8, line, " \t\r");
        const word = words.next() orelse continue;
        if (std.mem.eql(u8, word, "knob")) continue;
        if (!marked) try text.appendSlice(alloc, Program.mark ++ "\n");
        marked = true;
        try text.print(alloc, "{s}\n", .{std.mem.trim(u8, line, " \t\r")});
    }
    if (!plain) {
        if (!marked) try text.print(alloc, "{s}{s}\n", .{ if (body.len > 0 and body[body.len - 1] != '\n') "\n" else "", Program.mark });
        for (b.order[0..b.many], to[0..b.many]) |i, x| try text.print(alloc, "knob {s} {d}\n", .{ b.knobs[i].name.text(), x });
    }
    out.text = try text.toOwnedSlice(alloc);
    return out;
}

const testing = std.testing;
const sample =
    \\protein osc X
    \\knob cut 100 to 9000 at 800 log
    \\tone = saw(pitch) # the source
    \\soft = low(tone, cut)
    \\out = soft * 0.5
    \\
;
fn check(text: []u8, wanted: []const u8) !void {
    defer testing.allocator.free(text);
    try testing.expectEqualStrings(wanted, text);
    var p = try translate(testing.allocator, text);
    p.deinit();
}
test "a block comes with what it needs, and leaves nothing behind" {
    const a = testing.allocator;
    const made = try add(a, sample, .ladder, .{ .x = 40, .y = 80 });
    defer a.free(made.text);
    try testing.expectEqualStrings("ladder1", made.name.text());
    try testing.expect(std.mem.find(u8, made.text, "ladder1 = ladder(0, 1000, 0.3)\nout = ") != null);
    try testing.expectEqual(Spot{ .x = 40, .y = 80 }, spotOf(made.text, "ladder1").?);
    try check(try remove(a, made.text, "ladder1"), sample);
    const second = try add(a, sample, .sine, null);
    defer a.free(second.text);
    try testing.expect(std.mem.find(u8, second.text, "sine1 = sine(pitch, 0)") != null);
    const k = try addKnob(a, sample, null);
    defer a.free(k.text);
    try testing.expect(std.mem.find(u8, k.text, "log\nknob knob1 0 to 1 at 0.5\ntone") != null);
    try check(try remove(a, sample, "tone"),
        \\protein osc X
        \\knob cut 100 to 9000 at 800 log
        \\soft = low(0, cut)
        \\out = soft * 0.5
        \\
    );
    try testing.expectError(error.NoSuchBox, remove(a, sample, "out"));
}
test "a cable is a name in a line, and one that goes backwards is one frame late" {
    const a = testing.allocator;
    // Into an input that nobody has written.
    try check(try connect(a, sample, "mod", "soft", 2),
        \\protein osc X
        \\knob cut 100 to 9000 at 800 log
        \\tone = saw(pitch) # the source
        \\soft = low(tone, cut, mod)
        \\out = soft * 0.5
        \\
    );
    // In a circle.
    try check(try connect(a, sample, "soft", "tone", 0),
        \\protein osc X
        \\knob cut 100 to 9000 at 800 log
        \\tone = saw(prev(soft)) # the source
        \\soft = low(tone, cut)
        \\out = soft * 0.5
        \\
    );
    // One more.
    try check(try connect(a, sample, "tone", "out", null),
        \\protein osc X
        \\knob cut 100 to 9000 at 800 log
        \\tone = saw(pitch) # the source
        \\soft = low(tone, cut)
        \\out = soft * 0.5 + tone
        \\
    );
    // What it needs comes later, but does not need it.
    try check(try connect(a, "protein osc X\na = 1\nb = a\nc = 2\nd = c\nout = b + d", "d", "a", null), "protein osc X\nc = 2\nd = c\na = 1 + d\nb = a\nout = b + d");
}
test "a new name is there everywhere" {
    const a = testing.allocator;
    const text = "protein osc X\nknob k 0 to 1 at 0\nsoft = k + prev(soft) * k\nsofter = soft\nout = softer + soft\n---\nsoft 10 20\nsofter 5 5\n";
    try check(try rename(a, text, "soft", "warm"), "protein osc X\nknob k 0 to 1 at 0\nwarm = k + prev(warm) * k\nsofter = warm\nout = softer + warm\n---\nsofter 5 5\nwarm 10 20\n");
    try check(try rename(a, text, "k", "amount"), "protein osc X\nknob amount 0 to 1 at 0\nsoft = amount + prev(soft) * amount\nsofter = soft\nout = softer + soft\n---\nsoft 10 20\nsofter 5 5\n");
    for ([_][]const u8{ "", "2x", "low", "prev", "softer", "pitch", "out", "a b" }) |bad| try testing.expectError(error.BadName, rename(a, text, "soft", bad));
}
test "a line says something else, or stands there twice" {
    const a = testing.allocator;
    try check(try write(a, sample, "soft", "high(tone, cut)"), "protein osc X\nknob cut 100 to 9000 at 800 log\ntone = saw(pitch) # the source\nsoft = high(tone, cut)\nout = soft * 0.5\n");
    try check(try write(a, "protein osc X\nknob knob1 0 to 1 at 0 # so\nout = knob1", "knob1", "1 to 2 at 1"), "protein osc X\nknob knob1 1 to 2 at 1 # so\nout = knob1");
    try testing.expectError(error.NoSuchBox, write(a, sample, "nobody", "1"));
    const box = try twin(a, sample, "tone", .{ .x = 1, .y = 2 });
    try testing.expectEqualStrings("tone1", box.name.text());
    try check(box.text, "protein osc X\nknob cut 100 to 9000 at 800 log\ntone = saw(pitch) # the source\ntone1 = saw(pitch)\nsoft = low(tone, cut)\nout = soft * 0.5\n---\ntone1 1 2\n");
    const k = try twin(a, sample, "cut", null);
    try testing.expectEqualStrings("cut1", k.name.text());
    try check(k.text, "protein osc X\nknob cut 100 to 9000 at 800 log\nknob cut1 100 to 9000 at 800 log\ntone = saw(pitch) # the source\nsoft = low(tone, cut)\nout = soft * 0.5\n");
    const last = try twin(a, "protein osc X\nout = 1", "out", null);
    try check(last.text, "protein osc X\nout1 = 1\nout = 1");
}
test "a Protein gets another name" {
    const a = testing.allocator;
    try check(try entitle(a, "# mine\nprotein osc Old one # yes\nout = 1", " New one "), "# mine\nprotein osc New one # yes\nout = 1");
    try check(try entitle(a, "protein osc\nout = 1", "New"), "protein osc New\nout = 1");
    for ([_][]const u8{ "", "  ", "a # b", "a\nb" }) |bad| try testing.expectError(error.BadName, entitle(a, sample, bad));
}
test "numbers and formulas go into any input" {
    const a = testing.allocator;
    try check(try set(a, sample, "soft", 1, "440"), "protein osc X\nknob cut 100 to 9000 at 800 log\ntone = saw(pitch) # the source\nsoft = low(tone, 440)\nout = soft * 0.5\n");
    try check(try set(a, sample, "out", 0, "tone - soft"), "protein osc X\nknob cut 100 to 9000 at 800 log\ntone = saw(pitch) # the source\nsoft = low(tone, cut)\nout = (tone - soft) * 0.5\n");
    try testing.expectError(error.NoSuchBox, set(a, sample, "nobody", 0, "1"));
}
test "a knob keeps its number, whatever comes and goes around it" {
    const a = testing.allocator;
    const Case = struct { new: []const u8, names: []const []const u8, kept: usize };
    const old = "protein effect X\nknob a 0 to 1 at 0\nknob b 0 to 1 at 0\nknob c 0 to 1 at 0\nout = in * a * b * c\n";
    const rest = "out = in\n";
    for ([_]Case{
        .{ .new = "protein effect X\n" ++ "knob a 0 to 1 at 0\n" ++ "knob b 0 to 1 at 0\n" ++ "knob c 0 to 1 at 0\n" ++ rest, .names = &.{ "a", "b", "c" }, .kept = 3 },
        .{ .new = "protein effect X\n" ++ "knob new 0 to 1 at 0\n" ++ "knob a 0 to 1 at 0\n" ++ "knob b 0 to 1 at 0\n" ++ "knob c 0 to 1 at 0\n" ++ rest, .names = &.{ "a", "b", "c", "new" }, .kept = 3 },
        .{ .new = "protein effect X\n" ++ "knob b 0 to 1 at 0\n" ++ "knob c 0 to 1 at 0\n" ++ rest, .names = &.{ "", "b", "c" }, .kept = 2 },
        .{ .new = "protein effect X\n" ++ "knob c 0 to 1 at 0\n" ++ "knob a 0 to 1 at 0\n" ++ "knob b 0 to 1 at 0\n" ++ rest, .names = &.{ "a", "b", "c" }, .kept = 3 },
        .{ .new = "protein effect X\n" ++ "knob a 0 to 1 at 0\n" ++ "knob other 0 to 1 at 0\n" ++ "knob c 0 to 1 at 0\n" ++ rest, .names = &.{ "a", "other", "c" }, .kept = 3 },
        // Nobody has moved the new one before, not even as another one.
        .{ .new = "protein effect X\n" ++ "knob c 0 to 1 at 0\n" ++ "knob new 0 to 1 at 0\n" ++ rest, .names = &.{ "", "", "c", "new" }, .kept = 1 },
    }) |c| {
        const x = try keep(a, old, c.new);
        defer a.free(x.text);
        var p = try translate(a, x.text);
        defer p.deinit();
        errdefer std.debug.print("{s}\n", .{x.text});
        try testing.expectEqual(c.names.len, p.knob_count);
        for (c.names, 0..) |name, i| try testing.expectEqualStrings(name, p.knobs[i].name.text());
        try testing.expectEqual(c.kept, std.mem.countScalar(bool, &x.kept, true));
        // The same again changes nothing, and where the boxes are stays there.
        const placed = try place(a, x.text, "out", .{ .x = 5, .y = 6 });
        defer a.free(placed);
        const again = try keep(a, x.text, placed);
        defer a.free(again.text);
        var q = try translate(a, again.text);
        defer q.deinit();
        try testing.expectEqualSlices(u8, p.order[0..p.many], q.order[0..q.many]);
        try testing.expectEqual(Spot{ .x = 5, .y = 6 }, spotOf(again.text, "out").?);
    }
    // One goes, and another one comes: eight are still possible.
    var all: std.ArrayList(u8) = .empty;
    defer all.deinit(a);
    try all.appendSlice(a, "protein effect X\n");
    for (0..8) |i| try all.print(a, "knob k{d} 0 to 1 at 0\n", .{i});
    try all.appendSlice(a, rest);
    const less = try remove(a, all.items, "k3");
    defer a.free(less);
    const first = try keep(a, all.items, less);
    defer a.free(first.text);
    const more = try addKnob(a, first.text, null);
    defer a.free(more.text);
    const second = try keep(a, first.text, more.text);
    defer a.free(second.text);
    var p = try translate(a, second.text);
    defer p.deinit();
    try testing.expectEqualStrings("knob1", p.knobs[3].name.text());
    try testing.expectEqualStrings("k7", p.knobs[7].name.text());
    try testing.expectError(error.NoRoom, addKnob(a, second.text, null));
}
