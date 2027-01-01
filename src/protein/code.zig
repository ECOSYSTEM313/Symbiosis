//! From text to a program. Each line of the text is a knob, or a name for what an
//! expression gives. There are no loops and no jumps, so a program always ends, and how
//! long it takes is known before it runs. What something was one frame ago is written
//! as `prev(name)`, and that is the only way to go in circles.
const std = @import("std");
const blocks = @import("blocks.zig");
const Op = blocks.Op;
const Sort = blocks.Sort;
const Program = @This();

pub const most_knobs = 8;
pub const most_text = 16 * 1024;
pub const most_steps = 400;
pub const most_boxes = 120;
/// Seconds of sound that all delays of all voices hold together.
pub const most_held = 120;
pub const longest_name = 16;
/// How long a delay can be if its time is neither a number nor a knob.
pub const usual_ms = 1000;
pub const longest_ms = 10000;
/// Behind this line stands where the boxes are, and which number a knob has if that is
/// not its place in the text.
pub const mark = "---";

pub const Name = struct {
    bytes: [32]u8 = @splat(0),
    len: u8 = 0,
    pub fn from(x: []const u8) Name {
        var n = Name{};
        var end = @min(x.len, n.bytes.len);
        // Not in the middle of a letter.
        while (end < x.len and end > 0 and x[end] & 0xc0 == 0x80) end -= 1;
        n.len = @intCast(end);
        @memcpy(n.bytes[0..end], x[0..end]);
        return n;
    }
    pub fn text(n: *const Name) []const u8 {
        return n.bytes[0..n.len];
    }
};
pub const Way = enum { even, log, whole };
pub const Knob = struct {
    name: Name = .{},
    low: f32 = 0,
    high: f32 = 1,
    start: f32 = 0,
    way: Way = .even,
    /// At a share of its way.
    pub fn at(k: *const Knob, share: f32) f32 {
        const x = std.math.clamp(share, 0, 1);
        return switch (k.way) {
            .even => k.low + (k.high - k.low) * x,
            .whole => @round(k.low + (k.high - k.low) * x),
            .log => k.low * std.math.pow(f32, k.high / k.low, x),
        };
    }
    pub fn shareOf(k: *const Knob, value: f32) f32 {
        if (k.high == k.low) return 0;
        const x = if (k.way == .log) @log2(value / k.low) / @log2(k.high / k.low) else (value - k.low) / (k.high - k.low);
        return std.math.clamp(x, 0, 1);
    }
};
pub const nothing = std.math.maxInt(u16);
/// One step of a program. All numbers are those of registers.
pub const Step = struct { op: Op, to: u16, in: [blocks.most_args]u16 = @splat(nothing), cell: u16 = nothing, line: u16 = nothing };
/// Steps that run for a whole block at once, or frame by frame because they go in a
/// circle.
pub const Span = struct { from: u16, to: u16, circle: bool };
/// A part of the text.
pub const Part = struct { from: u32 = 0, to: u32 = 0 };
/// What goes into a box at one place: another box by its name, as it is or as it was,
/// a number, or a longer expression.
pub const Feed = struct { what: enum { name, before, number, more } = .more, at: Part, name: Part = .{} };
pub const most_feeds = 12;
/// A line that gives something a name.
pub const Box = struct {
    name: Part,
    /// From the beginning of the line to its end, and what stands behind the sign.
    all: Part,
    is: Part,
    line: u16,
    /// What its value is kept in.
    reg: u16 = nothing,
    /// If all it does is one block. Otherwise it is a formula, and has one input for each
    /// name in it.
    op: ?Op = null,
    feeds: [most_feeds]Feed = undefined,
    count: u8 = 0,
    pub fn list(b: *const Box) []const Feed {
        return b.feeds[0..b.count];
    }
};
/// What is wrong, and where.
pub const Fault = struct {
    line: u16 = 0,
    column: u16 = 0,
    bytes: [160]u8 = undefined,
    len: u8 = 0,
    pub fn text(f: *const Fault) []const u8 {
        return f.bytes[0..f.len];
    }
};
/// The same block of the same box keeps what it remembers when the text changes.
pub const Key = struct { hash: u64, index: u16 };

arena: std.heap.ArenaAllocator,
sort: Sort,
title: Name,
/// By their numbers. One without a name is not there.
knobs: [most_knobs]Knob = @splat(.{}),
/// One more than the highest number.
knob_count: u8 = 0,
/// The numbers of the knobs as they stand in the text, and how many there are.
order: [most_knobs]u8 = @splat(0),
many: u8 = 0,
steps: []const Step = &.{},
spans: []const Span = &.{},
numbers: []const Number = &.{},
registers: u16 = 0,
cells: u16 = 0,
/// How long each delay can be, in milliseconds.
lines: []const f32 = &.{},
cell_keys: []const Key = &.{},
line_keys: []const Key = &.{},
boxes: []const Box = &.{},
knob_lines: [most_knobs]Part = @splat(.{}),
out: u16 = nothing,
pub const Number = struct { reg: u16, value: f32 };

pub fn deinit(p: *Program) void {
    p.arena.deinit();
}
pub fn firstKnob(sort: Sort) u16 {
    return @intCast(sort.inputs().len);
}
/// The numbers of the knobs in the order of the text. They stay what they are when other
/// knobs come and go, so that whatever moves a knob finds it again.
fn numbersOf(text: []const u8) [most_knobs]u8 {
    var out: [most_knobs]u8 = @splat(most_knobs);
    var used: [most_knobs]bool = @splat(false);
    var lines = std.mem.splitScalar(u8, body(text), '\n');
    var n: usize = 0;
    while (lines.next()) |line| {
        const name = knobOn(line) orelse continue;
        if (n == most_knobs) break;
        if (numberIn(text, name)) |x| if (!used[x]) {
            used[x] = true;
            out[n] = x;
        };
        n += 1;
    }
    for (&out) |*x| if (x.* == most_knobs) {
        x.* = for (&used, 0..) |*u, i| {
            if (u.*) continue;
            u.* = true;
            break @intCast(i);
        } else unreachable;
    };
    return out;
}
fn knobOn(line: []const u8) ?[]const u8 {
    var words = std.mem.tokenizeAny(u8, line, " \t\r#");
    if (!std.mem.eql(u8, words.next() orelse return null, "knob")) return null;
    return words.next();
}
fn numberIn(text: []const u8, name: []const u8) ?u8 {
    var lines = std.mem.splitScalar(u8, text[body(text).len..], '\n');
    while (lines.next()) |line| {
        if (!std.mem.eql(u8, knobOn(line) orelse continue, name)) continue;
        var words = std.mem.tokenizeAny(u8, line, " \t\r");
        for (0..2) |_| _ = words.next();
        const x = std.fmt.parseInt(u8, words.next() orelse return null, 10) catch return null;
        return if (x < most_knobs) x else null;
    }
    return null;
}
/// Without where the boxes are.
pub fn body(text: []const u8) []const u8 {
    var at: usize = 0;
    while (at < text.len) {
        const end = std.mem.findScalarPos(u8, text, at, '\n') orelse text.len;
        if (std.mem.eql(u8, std.mem.trim(u8, text[at..end], " \t\r"), mark)) return text[0..at];
        at = end + 1;
    }
    return text;
}
/// What the first line says, also of a text with mistakes further down.
pub fn head(text: []const u8) ?struct { Sort, []const u8 } {
    var lines = std.mem.splitScalar(u8, body(text), '\n');
    while (lines.next()) |raw| {
        const line = trim(raw);
        if (line.len == 0) continue;
        var words = std.mem.tokenizeAny(u8, line, " \t");
        if (!std.mem.eql(u8, words.next().?, "protein")) return null;
        const sort = std.meta.stringToEnum(Sort, words.next() orelse return null) orelse return null;
        return .{ sort, std.mem.trim(u8, words.rest(), " \t") };
    }
    return null;
}
fn trim(line: []const u8) []const u8 {
    const end = std.mem.findScalar(u8, line, '#') orelse line.len;
    return std.mem.trim(u8, line[0..end], " \t\r");
}

const Token = union(enum) { end, name, number: f32, sign: u8 };
const Known = struct { name: []const u8, reg: u16 };
const Waiting = struct { name: []const u8, reg: u16, cell: u16, step: u16, line: u16, column: u16 };
const Work = struct {
    a: std.mem.Allocator,
    text: []const u8,
    fault: *Fault,
    p: *Program,
    /// The line in work, and where it ends.
    row: u16 = 0,
    start: usize = 0,
    end: usize = 0,
    at: usize = 0,
    token: Token = .end,
    from: usize = 0,
    to: usize = 0,
    /// Where the token before ended.
    before: usize = 0,
    depth: u8 = 0,
    known: std.ArrayList(Known) = .empty,
    /// All names that the text gives, so that one can tell whether something comes later.
    later: std.ArrayList([]const u8) = .empty,
    waiting: std.ArrayList(Waiting) = .empty,
    circles: std.ArrayList([2]u16) = .empty,
    steps: std.ArrayList(Step) = .empty,
    numbers: std.ArrayList(Number) = .empty,
    lines: std.ArrayList(f32) = .empty,
    cell_keys: std.ArrayList(Key) = .empty,
    line_keys: std.ArrayList(Key) = .empty,
    boxes: std.ArrayList(Box) = .empty,
    /// The box in work.
    name: []const u8 = "",
    /// Milliseconds of all delays together.
    held: f32 = 0,
    many: [@typeInfo(Op).@"enum".field_names.len]u16 = undefined,

    fn wrong(w: *Work, at: usize, comptime format: []const u8, args: anytype) error{Fault} {
        w.fault.line = w.row;
        w.fault.column = @intCast(@min(at -| w.start, 9999));
        const said = std.fmt.bufPrint(&w.fault.bytes, format, args) catch w.fault.bytes[0..];
        w.fault.len = @intCast(said.len);
        return error.Fault;
    }
    fn next(w: *Work) !void {
        w.before = w.to;
        while (w.at < w.end and (w.text[w.at] == ' ' or w.text[w.at] == '\t')) w.at += 1;
        w.from = w.at;
        defer w.to = w.at;
        if (w.at == w.end) {
            w.token = .end;
            return;
        }
        const c = w.text[w.at];
        if (std.ascii.isAlphabetic(c) or c == '_') {
            while (w.at < w.end and (std.ascii.isAlphanumeric(w.text[w.at]) or w.text[w.at] == '_')) w.at += 1;
            w.token = .name;
        } else if (std.ascii.isDigit(c) or c == '.') {
            while (w.at < w.end and (std.ascii.isDigit(w.text[w.at]) or w.text[w.at] == '.')) w.at += 1;
            const v = std.fmt.parseFloat(f32, w.text[w.from..w.at]) catch return w.wrong(w.from, "This is no number: {s}", .{cut(w.text[w.from..w.at])});
            if (!std.math.isFinite(v)) return w.wrong(w.from, "This number is too large.", .{});
            w.token = .{ .number = v };
        } else {
            if (std.mem.findScalar(u8, "+-*/(),=<>", c) == null) return w.wrong(w.from, "This sign means nothing here.", .{});
            w.at += 1;
            w.token = .{ .sign = c };
        }
    }
    fn word(w: *const Work) []const u8 {
        return w.text[w.from..w.to];
    }
    fn is(w: *const Work, c: u8) bool {
        return w.token == .sign and w.token.sign == c;
    }
    fn expect(w: *Work, c: u8) !void {
        if (!w.is(c)) return w.wrong(w.from, "Here should be a {c}", .{c});
        try w.next();
    }
    fn register(w: *Work) u16 {
        defer w.p.registers += 1;
        return w.p.registers;
    }
    fn number(w: *Work, v: f32) !u16 {
        for (w.numbers.items) |x| if (@as(u32, @bitCast(x.value)) == @as(u32, @bitCast(v))) return x.reg;
        const reg = w.register();
        try w.numbers.append(w.a, .{ .reg = reg, .value = v });
        return reg;
    }
    fn valueOf(w: *const Work, reg: u16) ?f32 {
        return for (w.numbers.items) |x| {
            if (x.reg == reg) break x.value;
        } else null;
    }
    fn key(w: *Work, op: Op) u64 {
        const n = &w.many[@backingInt(op)];
        defer n.* += 1;
        var h = std.hash.Wyhash.init(@as(u64, @backingInt(op)) << 16 | n.*);
        h.update(w.name);
        return h.final();
    }
    fn newCell(w: *Work, op: Op) !u16 {
        defer w.p.cells += 1;
        try w.cell_keys.append(w.a, .{ .hash = w.key(op), .index = w.p.cells });
        return w.p.cells;
    }
    fn step(w: *Work, x: Step) !u16 {
        if (w.steps.items.len >= most_steps) return w.wrong(w.from, "This is more than a Protein can do. Make two of it.", .{});
        try w.steps.append(w.a, x);
        return x.to;
    }
    fn sign(w: *Work, op: Op, a: u16, b: u16) !u16 {
        // What is known already needs no time later.
        const u = w.valueOf(a);
        const v = if (b == nothing) @as(?f32, 0) else w.valueOf(b);
        if (u != null and v != null) {
            const x = switch (op) {
                .add => u.? + v.?,
                .sub => u.? - v.?,
                .mul => u.? * v.?,
                .div => if (v.? == 0) 0 else u.? / v.?,
                .neg => -u.?,
                .more => @as(f32, if (u.? > v.?) 1 else 0),
                .less => @as(f32, if (u.? < v.?) 1 else 0),
                else => unreachable,
            };
            if (std.math.isFinite(x)) return w.number(x);
        }
        return w.step(.{ .op = op, .to = w.register(), .in = .{ a, b, nothing, nothing, nothing } });
    }
    fn deeper(w: *Work) !void {
        if (w.depth == 40) return w.wrong(w.from, "There are too many brackets inside of brackets.", .{});
        w.depth += 1;
    }
    fn expression(w: *Work) error{ Fault, OutOfMemory }!u16 {
        try w.deeper();
        defer w.depth -= 1;
        var a = try w.sum();
        while (w.is('<') or w.is('>')) {
            const op: Op = if (w.is('<')) .less else .more;
            try w.next();
            a = try w.sign(op, a, try w.sum());
        }
        return a;
    }
    fn sum(w: *Work) !u16 {
        var a = try w.product();
        while (w.is('+') or w.is('-')) {
            const op: Op = if (w.is('+')) .add else .sub;
            try w.next();
            a = try w.sign(op, a, try w.product());
        }
        return a;
    }
    fn product(w: *Work) !u16 {
        var a = try w.single();
        while (w.is('*') or w.is('/')) {
            const op: Op = if (w.is('*')) .mul else .div;
            try w.next();
            a = try w.sign(op, a, try w.single());
        }
        return a;
    }
    fn single(w: *Work) error{ Fault, OutOfMemory }!u16 {
        switch (w.token) {
            .number => |v| {
                try w.next();
                return w.number(v);
            },
            .sign => |c| switch (c) {
                '-' => {
                    try w.deeper();
                    defer w.depth -= 1;
                    try w.next();
                    return w.sign(.neg, try w.single(), nothing);
                },
                '(' => {
                    try w.next();
                    const a = try w.expression();
                    try w.expect(')');
                    return a;
                },
                else => return w.wrong(w.from, "Something is missing before this.", .{}),
            },
            .end => return w.wrong(w.from, "Something is missing here.", .{}),
            .name => {
                const at = w.from;
                const name = w.word();
                try w.next();
                if (!w.is('(')) return w.value(name, at);
                if (std.mem.eql(u8, name, "prev")) return w.previous();
                return w.call(name, at);
            },
        }
    }
    fn lookup(w: *const Work, name: []const u8) ?u16 {
        for (w.known.items) |x| if (std.mem.eql(u8, x.name, name)) return x.reg;
        return null;
    }
    fn comes(w: *const Work, name: []const u8) bool {
        return for (w.later.items) |x| {
            if (std.mem.eql(u8, x, name)) break true;
        } else false;
    }
    fn value(w: *Work, name: []const u8, at: usize) !u16 {
        if (w.lookup(name)) |reg| {
            try w.note(.{ .what = .name, .at = .{ .from = @intCast(at), .to = @intCast(at + name.len) }, .name = .{ .from = @intCast(at), .to = @intCast(at + name.len) } });
            return reg;
        }
        if (w.comes(name)) return w.wrong(at, "{s} comes later. prev({s}) is what it was one frame ago.", .{ cut(name), cut(name) });
        if (blocks.find(name) != null) return w.wrong(at, "{s} is a block, so its inputs follow in brackets.", .{name});
        return w.wrong(at, "Nothing is called {s}.", .{cut(name)});
    }
    /// A name that goes into the box in work.
    fn note(w: *Work, f: Feed) !void {
        const b = &w.boxes.items[w.boxes.items.len - 1];
        const name = w.text[f.name.from..f.name.to];
        for (b.list()) |x| if (x.what == f.what and std.mem.eql(u8, w.text[x.name.from..x.name.to], name)) return;
        if (b.count == most_feeds) return w.wrong(f.at.from, "This line needs too many others. Make two of it.", .{});
        b.feeds[b.count] = f;
        b.count += 1;
    }
    fn previous(w: *Work) !u16 {
        const first = w.before - "prev(".len + 1;
        try w.next();
        if (w.token != .name) return w.wrong(w.from, "prev needs the name of a line.", .{});
        const at = w.from;
        const name = w.word();
        try w.next();
        const column: u16 = @intCast(@min(at - w.start, 9999));
        if (!w.is(')')) return w.wrong(w.from, "Here should be a )", .{});
        try w.note(.{ .what = .before, .at = .{ .from = @intCast(first), .to = @intCast(w.to) }, .name = .{ .from = @intCast(at), .to = @intCast(at + name.len) } });
        try w.next();
        if (w.lookup(name)) |reg| {
            const cell = try w.newCell(.last);
            return w.step(.{ .op = .last, .to = w.register(), .in = .{ reg, nothing, nothing, nothing, nothing }, .cell = cell });
        }
        for (w.waiting.items) |x| if (std.mem.eql(u8, x.name, name)) return x.reg;
        if (!w.comes(name)) return w.wrong(at, "Nothing is called {s}.", .{cut(name)});
        // The one who gives the value keeps it.
        const cell = w.p.cells;
        w.p.cells += 1;
        var h = std.hash.Wyhash.init(@backingInt(Op.keep));
        h.update(name);
        try w.cell_keys.append(w.a, .{ .hash = h.final(), .index = cell });
        const reg = w.register();
        try w.waiting.append(w.a, .{ .name = name, .reg = reg, .cell = cell, .step = @intCast(w.steps.items.len), .line = w.row, .column = column });
        return w.step(.{ .op = .load, .to = reg, .cell = cell });
    }
    fn call(w: *Work, name: []const u8, at: usize) !u16 {
        const op = blocks.find(name) orelse return w.wrong(at, "There is no block called {s}.", .{cut(name)});
        const b = blocks.of(op).?;
        if (!b.sorts.contains(w.p.sort)) return w.wrong(at, "{s} is not for a Protein of the type {t}.", .{ name, w.p.sort });
        try w.next();
        var x = Step{ .op = op, .to = undefined };
        var n: usize = 0;
        if (!w.is(')')) while (true) {
            if (n == b.args.len) return w.wrong(w.from, "{s} has no more inputs than {d}.", .{ name, b.args.len });
            x.in[n] = try w.expression();
            n += 1;
            if (!w.is(',')) break;
            try w.next();
        };
        for (b.args[n..], n..) |arg, i| x.in[i] = try w.number(arg.usual orelse return w.wrong(w.from, "{s} still needs its {s}.", .{ name, arg.name }));
        try w.expect(')');
        if (b.cell) x.cell = try w.newCell(op);
        if (b.line) |i| {
            const first = firstKnob(w.p.sort);
            const reg = x.in[i];
            const limit = if (w.valueOf(reg)) |v| v else if (reg >= first and reg < first + w.p.knob_count) @max(w.p.knobs[reg - first].low, w.p.knobs[reg - first].high) else usual_ms;
            if (limit > longest_ms) return w.wrong(at, "Ten seconds are the longest delay there is.", .{});
            // Even a negative knob range reserves one millisecond. A reversed
            // grain reads back one frame while the writer advances one.
            const ms = @max(1, limit) * @as(f32, if (op == .grain) 2 else 1);
            w.held += ms;
            if (w.held / 1000 * @as(f32, @floatFromInt(w.p.sort.voices())) > most_held) return w.wrong(at, "All delays together need too much memory. Make some of them shorter.", .{});
            x.line = @intCast(w.lines.items.len);
            try w.line_keys.append(w.a, .{ .hash = w.key(op), .index = x.line });
            try w.lines.append(w.a, ms);
        }
        x.to = w.register();
        return w.step(x);
    }
    fn signed(w: *Work) !f32 {
        const minus = w.is('-');
        if (minus) try w.next();
        if (w.token != .number) return w.wrong(w.from, "Here should be a number, as in: knob size 0 to 1 at 0.5", .{});
        const v = w.token.number;
        try w.next();
        return if (minus) -v else v;
    }
    fn exactly(w: *Work, what: []const u8) !void {
        if (w.token != .name or !std.mem.eql(u8, w.word(), what)) return w.wrong(w.from, "Here should be: {s}. As in: knob size 0 to 1 at 0.5", .{what});
        try w.next();
    }
    fn fresh(w: *Work) ![]const u8 {
        if (w.token != .name) return w.wrong(w.from, "A name begins with a letter.", .{});
        const name = w.word();
        if (name.len > longest_name) return w.wrong(w.from, "A name has at most {d} letters.", .{longest_name});
        if (reserved(name)) return w.wrong(w.from, "{s} means something already. Take another name.", .{name});
        if (w.lookup(name) != null) return w.wrong(w.from, "There is a {s} already.", .{name});
        return name;
    }
    fn knob(w: *Work) !void {
        try w.next();
        const name = try w.fresh();
        if (w.p.many == most_knobs) return w.wrong(w.from, "Eight knobs are all there is room for.", .{});
        if (w.boxes.items.len > 0) return w.wrong(w.from, "Knobs come before everything else.", .{});
        try w.next();
        var k = Knob{ .name = .from(name), .low = try w.signed() };
        try w.exactly("to");
        k.high = try w.signed();
        try w.exactly("at");
        const at = w.from;
        k.start = try w.signed();
        if (w.token == .name) {
            k.way = if (std.mem.eql(u8, w.word(), "log")) .log else if (std.mem.eql(u8, w.word(), "whole")) .whole else return w.wrong(w.from, "At the end of a knob there is log, whole, or nothing.", .{});
            try w.next();
        }
        if (w.token != .end) return w.wrong(w.from, "The line should end here.", .{});
        if (k.low == k.high) return w.wrong(at, "This knob goes nowhere.", .{});
        if (k.start < @min(k.low, k.high) or k.start > @max(k.low, k.high)) return w.wrong(at, "It has to start between its two ends.", .{});
        if (k.way == .log and (k.low <= 0 or k.high <= 0)) return w.wrong(at, "With log, both ends have to be above 0.", .{});
        const n = w.p.order[w.p.many];
        w.p.knobs[n] = k;
        w.p.knob_lines[n] = .{ .from = @intCast(w.start), .to = @intCast(w.end) };
        w.p.many += 1;
        w.p.knob_count = @max(w.p.knob_count, n + 1);
        try w.known.append(w.a, .{ .name = name, .reg = firstKnob(w.p.sort) + n });
    }
    fn box(w: *Work) !void {
        const name = try w.fresh();
        const at = w.from;
        if (w.boxes.items.len == most_boxes) return w.wrong(w.from, "There are too many lines. Make two Proteins of it.", .{});
        try w.next();
        if (!w.is('=')) return w.wrong(w.from, "Here should be a = and then what {s} is.", .{name});
        w.name = name;
        w.many = @splat(0);
        try w.next();
        const first = w.from;
        try w.boxes.append(w.a, .{ .name = .{ .from = @intCast(at), .to = @intCast(at + name.len) }, .all = .{ .from = @intCast(w.start), .to = @intCast(w.end) }, .is = .{ .from = @intCast(first), .to = @intCast(first) }, .line = w.row });
        const before = w.steps.items.len;
        var reg = try w.expression();
        if (w.token != .end) return w.wrong(w.from, "The line should end here.", .{});
        const b = &w.boxes.items[w.boxes.items.len - 1];
        b.is.to = @intCast(w.before);
        // A name of its own, so that what it is can be watched and kept.
        if (w.steps.items.len == before or w.steps.items[w.steps.items.len - 1].to != reg) reg = try w.step(.{ .op = .add, .to = w.register(), .in = .{ reg, try w.number(0), nothing, nothing, nothing } });
        b.reg = reg;
        w.shapes(b);
        try w.known.append(w.a, .{ .name = name, .reg = reg });
        var i: usize = 0;
        while (i < w.waiting.items.len) {
            const x = w.waiting.items[i];
            if (!std.mem.eql(u8, x.name, name)) {
                i += 1;
                continue;
            }
            try w.circles.append(w.a, .{ x.step, @intCast(w.steps.items.len) });
            _ = try w.step(.{ .op = .keep, .to = nothing, .in = .{ reg, nothing, nothing, nothing, nothing }, .cell = x.cell });
            _ = w.waiting.swapRemove(i);
        }
        if (std.mem.eql(u8, name, "out")) w.p.out = reg;
    }
    /// If a line is a single block, its inputs are those of the block.
    fn shapes(w: *Work, b: *Box) void {
        const text = w.text[b.is.from..b.is.to];
        const open = std.mem.findScalar(u8, text, '(') orelse return;
        const op = blocks.find(std.mem.trimEnd(u8, text[0..open], " \t")) orelse return;
        var depth: usize = 0;
        for (text[open..], open..) |c, i| {
            if (c == '(') depth += 1;
            if (c == ')') depth -= 1;
            if (depth == 0) {
                if (i + 1 != text.len) return;
                break;
            }
        }
        b.op = op;
        b.count = 0;
        var from = open + 1;
        for (text[open + 1 ..], open + 1..) |c, i| {
            if (c == '(') depth += 1;
            if (depth == 0 and c == ',' or i + 1 == text.len) {
                const raw = text[from..i];
                const part = std.mem.trim(u8, raw, " \t");
                if (part.len > 0) {
                    const at = b.is.from + @as(u32, @intCast(from + (std.mem.find(u8, raw, part) orelse 0)));
                    b.feeds[b.count] = feedOf(part, at);
                    b.count += 1;
                }
                from = i + 1;
            }
            if (c == ')') depth -|= 1;
        }
    }
};
fn feedOf(part: []const u8, at: u32) Feed {
    const all = Part{ .from = at, .to = at + @as(u32, @intCast(part.len)) };
    if (std.fmt.parseFloat(f32, part)) |_| {
        // Words such as "inf" are names here.
        if (!std.ascii.isAlphabetic(part[0])) return .{ .what = .number, .at = all };
    } else |_| {}
    if (isName(part)) return .{ .what = .name, .at = all, .name = all };
    if (std.mem.startsWith(u8, part, "prev(") and part[part.len - 1] == ')') {
        const inside = part["prev(".len .. part.len - 1];
        const name = std.mem.trim(u8, inside, " \t");
        if (isName(name)) {
            const first = at + @as(u32, @intCast("prev(".len + (std.mem.find(u8, inside, name) orelse 0)));
            return .{ .what = .before, .at = all, .name = .{ .from = first, .to = first + @as(u32, @intCast(name.len)) } };
        }
    }
    return .{ .what = .more, .at = all };
}
pub fn isName(x: []const u8) bool {
    if (x.len == 0 or !(std.ascii.isAlphabetic(x[0]) or x[0] == '_')) return false;
    for (x) |c| if (!(std.ascii.isAlphanumeric(c) or c == '_')) return false;
    return true;
}
/// Words that cannot be the name of a line. The inputs are found where they are known.
fn reserved(name: []const u8) bool {
    return for ([_][]const u8{ "prev", "knob", "protein", "to", "at" }) |x| {
        if (std.mem.eql(u8, x, name)) break true;
    } else false;
}
/// Those and the names of blocks, which nobody should give to a new line. A text may do
/// so, since a block is always followed by a bracket. Otherwise each new block could be
/// one that somebody has a line of the same name for.
pub fn taken(name: []const u8) bool {
    return reserved(name) or blocks.find(name) != null;
}
/// Long words would push out what is said about them.
fn cut(x: []const u8) []const u8 {
    return x[0..@min(x.len, 24)];
}

/// Main thread. If something is wrong, `fault` says what.
pub fn compile(alloc: std.mem.Allocator, whole: []const u8, fault: *Fault) error{ Fault, OutOfMemory }!Program {
    fault.* = .{};
    var p = Program{ .arena = .init(alloc), .sort = undefined, .title = undefined };
    errdefer p.arena.deinit();
    const text = body(whole);
    var w = Work{ .a = undefined, .text = text, .fault = fault, .p = &p };
    // The arena must not move while somebody uses it.
    var arena = std.heap.ArenaAllocator.init(alloc);
    errdefer arena.deinit();
    w.a = arena.allocator();
    if (whole.len > most_text) return w.wrong(0, "This text is too long.", .{});
    const sort, const title = head(text) orelse return w.wrong(0, "The first line says what it is, as in: protein osc My sound", .{});
    p.sort = sort;
    p.title = .from(if (title.len > 0) title else "Protein");
    for (sort.inputs(), 0..) |name, i| try w.known.append(w.a, .{ .name = name, .reg = @intCast(i) });
    p.registers = firstKnob(sort) + most_knobs;
    p.order = numbersOf(whole);
    // First only the names, then everything else.
    for (0..2) |pass| {
        var first = true;
        w.at = 0;
        w.row = 0;
        w.start = 0;
        while (w.start <= text.len) {
            const stop = std.mem.findScalarPos(u8, text, w.start, '\n') orelse text.len;
            const comment = std.mem.findScalarPos(u8, text[0..stop], w.start, '#') orelse stop;
            w.end = comment;
            while (w.end > w.start and (text[w.end - 1] == '\r' or text[w.end - 1] == ' ' or text[w.end - 1] == '\t')) w.end -= 1;
            w.at = w.start;
            const line = trim(text[w.start..stop]);
            if (line.len > 0) {
                if (first) first = false else if (pass == 0) {
                    const sign = std.mem.findScalar(u8, line, '=') orelse 0;
                    const name = std.mem.trimEnd(u8, line[0..sign], " \t");
                    if (isName(name)) try w.later.append(w.a, name);
                } else {
                    w.to = w.start;
                    try w.next();
                    if (w.token == .name and std.mem.eql(u8, w.word(), "knob")) try w.knob() else try w.box();
                }
            }
            w.start = stop + 1;
            w.row += 1;
        }
    }
    w.start = 0;
    if (w.waiting.items.len > 0) {
        const x = w.waiting.items[0];
        w.row = x.line;
        return w.wrong(x.column, "Nothing is called {s}.", .{x.name});
    }
    if (p.out == nothing) {
        w.row -|= 1;
        return w.wrong(0, "One line has to say what comes out, as in: out = in", .{});
    }
    p.steps = w.steps.items;
    p.numbers = w.numbers.items;
    p.lines = w.lines.items;
    p.boxes = w.boxes.items;
    for ([_][]Key{ w.cell_keys.items, w.line_keys.items }) |keys| std.mem.sort(Key, keys, {}, struct {
        fn before(_: void, a: Key, b: Key) bool {
            return a.hash < b.hash;
        }
    }.before);
    p.cell_keys = w.cell_keys.items;
    p.line_keys = w.line_keys.items;
    p.spans = try spansOf(w.a, w.circles.items, p.steps.len);
    p.arena = arena;
    return p;
}
/// Circles that overlap become one, and what is between them runs in blocks.
fn spansOf(a: std.mem.Allocator, circles: [][2]u16, count: usize) ![]const Span {
    std.mem.sort([2]u16, circles, {}, struct {
        fn before(_: void, x: [2]u16, y: [2]u16) bool {
            return x[0] < y[0];
        }
    }.before);
    var out: std.ArrayList(Span) = .empty;
    var at: u16 = 0;
    var i: usize = 0;
    while (i < circles.len) {
        const from = circles[i][0];
        var to = circles[i][1];
        i += 1;
        while (i < circles.len and circles[i][0] <= to) : (i += 1) to = @max(to, circles[i][1]);
        if (from > at) try out.append(a, .{ .from = at, .to = from, .circle = false });
        try out.append(a, .{ .from = from, .to = to + 1, .circle = true });
        at = to + 1;
    }
    if (at < count) try out.append(a, .{ .from = at, .to = @intCast(count), .circle = false });
    return out.items;
}
pub fn boxOf(p: *const Program, text: []const u8, name: []const u8) ?*const Box {
    return for (p.boxes) |*b| {
        if (std.mem.eql(u8, text[b.name.from..b.name.to], name)) break b;
    } else null;
}

const testing = std.testing;
fn says(text: []const u8, line: u16, words: []const u8) !void {
    var f = Fault{};
    if (compile(testing.allocator, text, &f)) |p| {
        var q = p;
        q.deinit();
        std.debug.print("this has no mistake: {s}\n", .{text});
        return error.TestUnexpectedResult;
    } else |e| try testing.expectEqual(error.Fault, e);
    errdefer std.debug.print("{d}:{d}: {s}\n", .{ f.line, f.column, f.text() });
    try testing.expect(std.mem.find(u8, f.text(), words) != null);
    try testing.expectEqual(line, f.line);
}
test "a text becomes steps, and only what goes in circles runs frame by frame" {
    const text =
        \\protein effect Two ways   # and a comment
        \\knob back 0 to 0.9 at 0.5
        \\knob time 1 to 500 at 120 log
        \\
        \\dry = in * 0.5
        \\sum = in + prev(wet) * back
        \\wet = low1(delay(sum, time), 3000)
        \\out = dry + wet
        \\---
        \\dry 10 20
    ;
    var f = Fault{};
    var p = try compile(testing.allocator, text, &f);
    defer p.deinit();
    try testing.expectEqual(Sort.effect, p.sort);
    try testing.expectEqualStrings("Two ways", p.title.text());
    try testing.expectEqual(2, p.knob_count);
    try testing.expectEqual(3, p.spans.len);
    try testing.expect(!p.spans[0].circle and p.spans[1].circle and !p.spans[2].circle);
    try testing.expectEqual(Op.load, p.steps[p.spans[1].from].op);
    try testing.expectEqual(Op.keep, p.steps[p.spans[1].to - 1].op);
    try testing.expectEqual(500, p.lines[0]);
    // What the boxes are made of.
    try testing.expectEqual(4, p.boxes.len);
    const wet = p.boxOf(text, "wet").?;
    try testing.expectEqual(Op.low1, wet.op.?);
    try testing.expectEqual(2, wet.count);
    try testing.expect(wet.feeds[0].what == .more and wet.feeds[1].what == .number);
    const sum = p.boxOf(text, "sum").?;
    try testing.expect(sum.op == null and sum.count == 3);
    try testing.expect(sum.feeds[1].what == .before);
    try testing.expectEqualStrings("prev(wet)", text[sum.feeds[1].at.from..sum.feeds[1].at.to]);
    try testing.expectEqualStrings("wet", text[sum.feeds[1].name.from..sum.feeds[1].name.to]);
}
test "knobs reach both of their ends, evenly or by octaves" {
    const k = Knob{ .low = 20, .high = 20480, .way = .log };
    try testing.expectApproxEqAbs(20, k.at(0), 0.001);
    try testing.expectApproxEqAbs(640, k.at(0.5), 0.1);
    try testing.expectApproxEqAbs(0.5, k.shareOf(640), 0.0001);
    const n = Knob{ .low = 1, .high = 4, .way = .whole };
    try testing.expectEqual(3, n.at(0.6));
    const down = Knob{ .low = 1, .high = -1 };
    try testing.expectEqual(-1, down.at(1));
    try testing.expectEqual(0.75, down.shareOf(-0.5));
}
fn often(comptime word: []const u8, comptime n: usize) []const u8 {
    comptime {
        @setEvalBranchQuota(10 * n);
        var all: [word.len * n]u8 = undefined;
        for (0..n) |i| for (word, 0..) |c, k| {
            all[i * word.len + k] = c;
        };
        const done = all;
        return &done;
    }
}
test "what is wrong is said in words, with its line" {
    const head_line = "protein osc X\n";
    try says("", 0, "first line");
    try says("protein thing X\nout = 1", 0, "first line");
    try says(head_line, 1, "what comes out");
    try says(head_line ++ "out = sine(pich)", 1, "Nothing is called pich");
    try says(head_line ++ "a = b\nb = 1\nout = a", 1, "prev(b)");
    try says(head_line ++ "out = prev(c)", 1, "Nothing is called c");
    try says(head_line ++ "out = sine", 1, "inputs follow");
    try says(head_line ++ "out = sin(1)", 1, "no block called sin");
    try says(head_line ++ "out = low(1)", 1, "still needs its hz");
    try says(head_line ++ "out = saw(1, 2)", 1, "no more inputs");
    try says(head_line ++ "out = (1 + 2", 1, "should be a )");
    try says(head_line ++ "out = 1 +", 1, "missing here");
    try says(head_line ++ "out = 1 2", 1, "should end here");
    try says(head_line ++ "out = 1.2.3", 1, "no number");
    try says(head_line ++ "out = 1 $ 2", 1, "means nothing");
    try says(head_line ++ "prev = 1\nout = 1", 1, "another name");
    try says(head_line ++ "a = 1\na = 2\nout = a", 2, "already");
    try says(head_line ++ "gate = 1\nout = 1", 1, "already");
    try says(head_line ++ "knob a 0 to 1\nout = a", 1, "at");
    try says(head_line ++ "knob a 0 to 1 at 2\nout = a", 1, "between");
    try says(head_line ++ "knob a 0 to 1 at 1 log\nout = a", 1, "above 0");
    try says(head_line ++ "out = delay(gate, 20000)", 1, "Ten seconds");
    try says("protein filter X\nout = saw(pitch)", 1, "not for");
    try says(head_line ++ "a = delay(gate, 9000)\nb = delay(a, 9000)\nout = b", 2, "memory");
    try says(head_line ++ "out = " ++ comptime often("(", 60) ++ "1", 1, "brackets");
    try says(head_line ++ "out = " ++ comptime often("-", 60) ++ "1", 1, "brackets");
    try says(head_line ++ "out = 1" ++ comptime often(" + gate", 450), 1, "Make two");
}
test "numbers are worked out beforehand" {
    var f = Fault{};
    var p = try compile(testing.allocator, "protein control X\nout = gate * (2 + 3 * -4)", &f);
    defer p.deinit();
    try testing.expectEqual(1, p.steps.len);
    try testing.expectEqual(-10, p.numbers[p.numbers.len - 1].value);
}
