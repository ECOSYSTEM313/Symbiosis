//! The lab: where somebody builds a Protein. The patch of boxes and cables and the text
//! are two ways to look at the same thing, and whatever is done to one of them is there
//! in the other. What plays is always the last version that has passed its trial.
const std = @import("std");
const protein = @import("protein");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Midi = @import("../midi.zig");
const Label = @import("../../rack/label.zig");
const Module = @import("../../rack/module.zig");
const Screen = @import("../screen.zig");
const Script = @import("script.zig");
const Shapes = @import("shapes.zig");
const Entry = Module.Plugin.Entry;
const style = @import("style.zig");
const panel = @import("panel.zig");
pub const Bench = @import("circuit_bench.zig");
pub const Pond = @import("pond.zig");
pub const Starters = @import("lab_starters.zig");
const Area = style.Area;
const Protein = Module.Protein;
const Program = protein.Program;
const Sheet = protein.Sheet;
const Trial = protein.Trial;
const blocks = protein.blocks;
const Name = Program.Name;
const Shape = Shapes.Shape;
const Alloc = std.mem.Allocator;
const Lab = @This();

pub const Mode = enum { patch, both, code };
/// Places are given by the numbers of the boxes on the sheet.
const Input = struct { node: u8, row: u8 };
pub const Press = union(enum) {
    /// A Protein, by the number of its module.
    open: u32,
    derive: u32,
    mode: Mode,
    /// The page to begin on, and what is on it.
    start,
    fresh: protein.Sort,
    /// A new patch for Pure Data.
    pure: Entry.Sort,
    copy: u16,
    /// What can be done with the open one.
    trial,
    double,
    save,
    skin,
    wake,
    title,
    /// The blocks at the left. Without a block it is a formula.
    shelf: blocks.Shelf,
    block: ?blocks.Op,
    knob,
    /// The sheet, a box on it, what comes out of it, where something goes in, and what
    /// is written there.
    canvas,
    node: u8,
    out: u8,
    into: Input,
    value: Input,
    code,
    accept: u8,
    /// A patch for Pure Data, which has a page of its own.
    bench: Bench.Press,
    pond: Pond.Press,
};
pub const Grip = union(enum) {
    pan: struct { x: i32, y: i32 },
    /// A box, and where in it the mouse is.
    node: struct { name: Name, dx: i32, dy: i32, x: i32, y: i32, moved: bool = false },
    /// One end of a cable. The other one may have been pulled out of an input.
    wire: struct { from: ?Name = null, to: ?End = null, was: ?End = null, x: i32, y: i32, moved: bool = false },
    /// From the left.
    block: struct { what: What, x: i32, y: i32, moved: bool = false },
    code,
    bench: Bench.Grip,
    pond: Pond.Grip,
};
const What = union(enum) { op: ?blocks.Op, knob };
const End = struct { box: Name, row: u8 };
/// Something that is typed on the sheet or in the head.
pub const Field = struct { what: enum { value, says, name, new, title }, name: Name = .{}, row: u8 = 0, x: i32 = 0, y: i32 = 0 };

/// A box on the sheet: something that comes in, a knob, or a line of the text.
const Node = struct {
    what: union(enum) { jack: u8, knob: u8, box: u8 },
    name: Name,
    x: i32,
    y: i32,
    w: i32,
    h: i32,
};
const most_nodes = Program.most_boxes + Program.most_knobs + 4;

/// A Protein or a patch for Pure Data.
id: u32 = 0,
pond: Pond = .{},
bench: Bench = .{},
mode: Mode = .both,
/// Shows the page to begin on, although something is open.
starts: bool = false,
start_y: i32 = 0,
/// The text that everything here belongs to, and what it was translated to.
held: ?*Protein.Text = null,
shown: u32 = 0,
program: ?Program = null,
script: Script = .{},
/// The text has changed since it was tried, and when to try it. In nanoseconds.
dirty: bool = false,
due: ?u64 = null,
/// What was wrong with it then, and where.
wrong: Label2 = .{},
row: ?usize = null,
column: ?usize = null,
/// Texts with mistakes, of Proteins that are not open now.
drafts: std.AutoHashMapUnmanaged(u32, []u8) = .empty,
nodes: [most_nodes]Node = undefined,
count: usize = 0,
chosen: Name = .{},
pan_x: i32 = 0,
pan_y: i32 = 0,
field: Field = .{ .what = .title },
/// The shelves at the left that are closed.
closed: std.enums.EnumSet(blocks.Shelf) = .empty,
top: i32 = 0,
tall: i32 = 0,
/// The picture of the last trial is shown instead of what plays.
still: bool = false,
/// A click on SAVE has found another file of that name.
twice: bool = false,
shapes: Shapes = .{},
/// What was cut or copied out of the text, if there is no pasteboard.
clip: std.ArrayList(u8) = .empty,
words: [240]u8 = undefined,
const Label2 = struct {
    bytes: [200]u8 = undefined,
    len: usize = 0,
    fn set(l: *Label2, str: []const u8) void {
        l.len = @min(str.len, l.bytes.len);
        @memcpy(l.bytes[0..l.len], str[0..l.len]);
    }
    fn text(l: *const Label2) []const u8 {
        return l.bytes[0..l.len];
    }
};
/// How long the keys have to rest before a text is tried.
const pause = 350 * std.time.ns_per_ms;
const head_h = 28;
const bench_h = 62;
const box_w = 136;
const small_w = 88;
const title_h = 20;
const row_h = 15;
/// Between the columns of boxes that stand where they like.
const gap = 38;

pub fn deinit(l: *Lab, alloc: Alloc) void {
    l.pond.deinit(alloc);
    l.leaveText(alloc);
    l.script.deinit(alloc);
    var it = l.drafts.valueIterator();
    while (it.next()) |x| alloc.free(x.*);
    l.drafts.deinit(alloc);
    l.shapes.deinit();
    l.clip.deinit(alloc);
}
/// Another project is open.
pub fn reset(l: *Lab, alloc: Alloc) void {
    var it = l.drafts.valueIterator();
    while (it.next()) |x| alloc.free(x.*);
    l.drafts.clearRetainingCapacity();
    l.leaveText(alloc);
    l.pond.reset(alloc);
    l.bench.visible = false;
    l.id = 0;
    l.starts = false;
}
fn leaveText(l: *Lab, _: Alloc) void {
    if (l.held) |t| t.release();
    if (l.program) |*p| p.deinit();
    l.held = null;
    l.program = null;
    l.count = 0;
    l.shown = 0;
    l.chosen = .{};
    l.settle();
}
fn settle(l: *Lab) void {
    l.dirty = false;
    l.due = null;
    l.wrong.len = 0;
    l.row = null;
    l.column = null;
}
/// The module that is open here, if it is still there.
fn module(ui: *const Ui, s: *const Session) ?*Module {
    const m = s.patch.find(ui.lab.id) orelse return null;
    return if (m.state == .protein) m else null;
}
pub fn inSight(ui: *const Ui, s: *const Session) bool {
    return ui.view == .lab and (ui.lab.bench.visible or !ui.lab.starts and (module(ui, s) != null or Pond.module(ui, s) != null));
}
/// Whether a patch for Pure Data is open, and not a Protein.
fn wet(ui: *const Ui, s: *const Session) bool {
    return Pond.module(ui, s) != null;
}
fn nano() u64 {
    return @intFromFloat(@as(f64, @floatFromInt(Midi.now())) / Midi.second() * 1e9);
}

/// Turns to the lab. It opens what was touched last, or what the open track has.
pub fn enter(ui: *Ui, s: *Session) void {
    const l = &ui.lab;
    if (ui.focus == .device) if (s.patch.find(ui.focus.device)) |m| if (m.state == .protein or Pond.isPatch(m)) {
        l.id = m.id;
        l.starts = false;
    };
    if (module(ui, s) == null and !wet(ui, s)) {
        l.id = 0;
        for (s.patch.modules.items) |m| if ((m.state == .protein or Pond.isPatch(m)) and (l.id == 0 or s.chainOf(m.id) == s.open.strip and !ui.master)) {
            l.id = m.id;
        };
        l.starts = l.id == 0;
    }
    l.shapes.read(s.engine.alloc, ui.io) catch |e| ui.say(e);
    sync(ui, s);
}
pub fn leave(ui: *Ui, s: *Session) void {
    if (wet(ui, s)) return Pond.leave(ui, s);
    if (module(ui, s)) |m| m.state.protein.seen.store(false, .monotonic);
}
pub fn open(ui: *Ui, s: *Session, id: u32) void {
    if (ui.view != .lab and ui.navigationBlocked()) return;
    _ = flush(ui, s);
    leave(ui, s);
    ui.lab.bench.visible = false;
    ui.lab.id = id;
    ui.lab.starts = false;
    ui.focus = .{ .device = id };
    ui.visit(s, .lab);
    sync(ui, s);
    ui.focus = .lab;
}
/// Follows the text of the module, whoever has changed it.
pub fn sync(ui: *Ui, s: *const Session) void {
    if (wet(ui, s)) return Pond.sync(ui, s);
    follow(ui, s) catch |e| ui.say(e);
}
fn follow(ui: *Ui, s: *const Session) !void {
    const l = &ui.lab;
    const alloc = s.engine.alloc;
    const m = module(ui, s) orelse {
        if (l.held != null) l.leaveText(alloc);
        return;
    };
    const p = m.state.protein;
    if (l.shown == l.id and l.held == p.text) return;
    const other = l.shown != l.id;
    // A text with a mistake waits until its Protein is open again.
    if (other and l.dirty and l.shown != 0) {
        const draft = try alloc.dupe(u8, l.script.text.items);
        errdefer alloc.free(draft);
        const slot = try l.drafts.getOrPut(alloc, l.shown);
        if (slot.found_existing) alloc.free(slot.value_ptr.*);
        slot.value_ptr.* = draft;
    }
    const kept = l.chosen;
    l.leaveText(alloc);
    l.shown = l.id;
    l.held = p.text.hold();
    var fault = Program.Fault{};
    l.program = Program.compile(alloc, p.text.bytes, &fault) catch |e| if (e == error.OutOfMemory) return error.OutOfMemory else null;
    const body = Program.body(p.text.bytes);
    if (other) {
        l.pan_x = 0;
        l.pan_y = 0;
        l.twice = false;
        try l.script.open(alloc, body);
        if (l.drafts.fetchRemove(l.id)) |x| {
            defer alloc.free(x.value);
            try l.script.follow(alloc, x.value);
            l.dirty = true;
            l.due = 0;
        }
    } else {
        try l.script.follow(alloc, body);
        l.chosen = kept;
    }
    l.layout();
    if (l.chosen.len > 0 and l.find(l.chosen.text()) == null) l.chosen = .{};
    if (other) p.trial = Trial.hold(alloc, p.text.bytes, p.rate, nano) catch null;
}
/// Tries the text now. False if it does not play, and then what is wrong stands below it.
pub fn flush(ui: *Ui, s: *Session) bool {
    if (wet(ui, s)) return Pond.flush(ui, s);
    const l = &ui.lab;
    if (!l.dirty) return true;
    const m = module(ui, s) orelse return true;
    const p = m.state.protein;
    const alloc = s.engine.alloc;
    l.settle();
    const body = l.script.text.items;
    l.dirty = true;
    const short = Program.body(body);
    if (short.len != body.len) {
        l.row = std.mem.countScalar(u8, short, '\n');
        l.wrong.set("--- is for the places of the boxes, which the patch keeps by itself.");
        return false;
    }
    const bytes = Sheet.retext(alloc, p.text.bytes, body) catch |e| {
        ui.say(e);
        return false;
    };
    defer alloc.free(bytes);
    var fault = Program.Fault{};
    l.change(p, m, bytes, false, &fault) catch |e| {
        switch (e) {
            error.Fault => {
                l.wrong.set(fault.text());
                l.row = fault.line;
                l.column = fault.column;
            },
            error.Broken => l.wrong.set(ui.status),
            error.OtherSort => {
                l.wrong.set("Another type needs a new Protein: NEW.");
                l.row = 0;
            },
            else => l.wrong.set("There is not enough memory."),
        }
        return false;
    };
    // The patch follows the text, and not the other way around.
    if (l.held) |t| t.release();
    if (l.program) |*q| q.deinit();
    l.program = null;
    l.held = p.text.hold();
    l.program = Program.compile(alloc, p.text.bytes, &fault) catch null;
    l.settle();
    l.layout();
    if (l.chosen.len > 0 and l.find(l.chosen.text()) == null) l.chosen = .{};
    return true;
}
/// The same as the module does it. If the new one would break, `status` says where.
fn change(_: *Lab, p: *Protein, m: *Module, bytes: []const u8, anew: bool, fault: *Program.Fault) !void {
    const before = p.trial;
    p.change(m, bytes, anew, fault, nano) catch |e| {
        if (e == error.Broken) {
            const t = p.trial.?;
            p.trial = before;
            var q = Program.compile(p.alloc, bytes, fault) catch return e;
            defer q.deinit();
            const b = &q.boxes[@min(t.box orelse 0, q.boxes.len - 1)];
            return says(bytes[b.name.from..b.name.to], t.knobs);
        }
        return e;
    };
}
threadlocal var said: [200]u8 = undefined;
threadlocal var said_len: usize = 0;
fn says(name: []const u8, how: Trial.Turned) error{Broken} {
    said_len = style.print(&said, "{s} would get out of hand {s}, so the last version plays on.", .{ name, how.text() }).len;
    return error.Broken;
}
/// Gives the Protein another text. If it cannot have it, everything stays, and the line
/// at the bottom says why.
fn apply(ui: *Ui, s: *Session, bytes: []const u8) bool {
    const m = module(ui, s) orelse return false;
    var fault = Program.Fault{};
    ui.lab.change(m.state.protein, m, bytes, false, &fault) catch |e| {
        switch (e) {
            error.Fault => ui.status = style.print(&ui.lab.words, "{s}", .{fault.text()}),
            error.Broken => ui.status = said[0..said_len],
            else => ui.say(e),
        }
        return false;
    };
    ui.lab.twice = false;
    sync(ui, s);
    return true;
}
/// Whether the patch may change the text now. It cannot, while the text has a mistake.
fn ready(ui: *Ui, s: *Session) bool {
    if (flush(ui, s)) return true;
    ui.status = "The text has a mistake. Mend it first, or take it back with Undo.";
    return false;
}
/// One change of the text by the sheet.
fn swap(ui: *Ui, s: *Session, made: Sheet.Error![]u8) bool {
    const bytes = made catch |e| {
        ui.say(e);
        return false;
    };
    defer s.engine.alloc.free(bytes);
    return apply(ui, s, bytes);
}
fn textOf(ui: *const Ui) []const u8 {
    return ui.lab.held.?.bytes;
}

// The sheet.

fn find(l: *const Lab, name: []const u8) ?usize {
    for (l.nodes[0..l.count], 0..) |*n, i| if (std.mem.eql(u8, n.name.text(), name)) return i;
    return null;
}
fn rowsOf(b: *const Program.Box) usize {
    return if (b.op) |op| blocks.of(op).?.args.len else 1 + @as(usize, b.count);
}
/// Works out where the boxes are. What nobody has moved stands behind everything that it
/// needs, about as high as that.
fn layout(l: *Lab) void {
    l.count = 0;
    const p = if (l.program) |*x| x else return;
    const text = l.held.?.bytes;
    for (p.sort.inputs(), 0..) |name, i| l.put(.{ .jack = @intCast(i) }, name, 0, small_w, title_h);
    for (p.order[0..p.many]) |i| l.put(.{ .knob = i }, p.knobs[i].name.text(), 0, small_w, title_h + row_h + 3);
    const first = l.count;
    var depth: [Program.most_boxes]usize = undefined;
    var middle: [Program.most_boxes]i32 = undefined;
    var deepest: usize = 1;
    for (p.boxes, 0..) |*b, i| {
        depth[i] = 1;
        var names = Sheet.Names.of(text, b.is);
        while (names.next()) |x| {
            if (x.before) continue;
            const k = l.find(x.name) orelse continue;
            if (k >= first and k - first < i) depth[i] = @max(depth[i], depth[k - first] + 1);
        }
        l.put(.{ .box = @intCast(i) }, text[b.name.from..b.name.to], 0, box_w, title_h + @as(i32, @intCast(rowsOf(b))) * row_h + 3);
        deepest = @max(deepest, depth[i]);
    }
    // What comes out is at the right of everything.
    for (p.boxes, 0..) |*b, i| if (std.mem.eql(u8, text[b.name.from..b.name.to], "out")) {
        var most: usize = 0;
        for (depth[0..p.boxes.len], 0..) |d, k| if (k != i) {
            most = @max(most, d);
        };
        depth[i] = most + 1;
        deepest = @max(deepest, depth[i]);
    };
    var y: i32 = 12;
    for (l.nodes[0..first]) |*n| {
        n.y = y;
        y += n.h + 8;
    }
    for (1..deepest + 1) |column| {
        var order: [Program.most_boxes]u8 = undefined;
        var many: usize = 0;
        for (p.boxes, 0..) |*b, i| if (depth[i] == column) {
            var sum: i32 = 0;
            var n: i32 = 0;
            var names = Sheet.Names.of(text, b.is);
            while (names.next()) |x| {
                if (x.before) continue;
                const from = &l.nodes[l.find(x.name) orelse continue];
                sum += from.y + 10;
                n += 1;
            }
            middle[i] = if (n > 0) @divTrunc(sum, n) else 60;
            order[many] = @intCast(i);
            many += 1;
        };
        std.mem.sort(u8, order[0..many], &middle, struct {
            fn before(at: *const [Program.most_boxes]i32, a: u8, b: u8) bool {
                return at[a] < at[b];
            }
        }.before);
        var from: i32 = 12;
        for (order[0..many]) |i| {
            const n = &l.nodes[first + i];
            n.x = 16 + small_w + gap + @as(i32, @intCast(column - 1)) * (box_w + gap);
            n.y = @max(from, middle[i] - @divTrunc(n.h, 2));
            from = n.y + n.h + 14;
        }
    }
    for (l.nodes[0..l.count]) |*n| if (Sheet.spotOf(text, n.name.text())) |at| {
        n.x = at.x;
        n.y = at.y;
    };
}
fn put(l: *Lab, what: @FieldType(Node, "what"), name: []const u8, y: i32, w: i32, h: i32) void {
    if (l.count == l.nodes.len) return;
    l.nodes[l.count] = .{ .what = what, .name = .from(name), .x = 16, .y = y, .w = w, .h = h };
    l.count += 1;
}
fn boxOf(l: *const Lab, node: usize) ?*const Program.Box {
    if (node >= l.count or l.nodes[node].what != .box) return null;
    return &l.program.?.boxes[l.nodes[node].what.box];
}
/// Which of the inputs of a box a row stands for. The first row of a formula is all of it.
fn feedOf(b: *const Program.Box, row: usize) ?usize {
    if (b.op != null) return row;
    return if (row == 0) null else row - 1;
}
/// What is written there.
fn written(l: *const Lab, b: *const Program.Box, row: usize) []const u8 {
    const text = l.held.?.bytes;
    const at = if (feedOf(b, row)) |k| (if (k < b.count) b.feeds[k].at else return "") else b.is;
    return text[at.from..at.to];
}

/// The parts of the page.
const Parts = struct { head: Area, sheet: ?Area, code: ?Area, bench: Area };
fn parts(ui: *const Ui) Parts {
    const a = ui.areas().main;
    const h = a.h - head_h - bench_h;
    const y = a.y + head_h;
    const code = std.math.clamp(@divTrunc(a.w * 2, 5), 280, 520);
    const both = ui.lab.mode == .both and a.w >= 620;
    const patch = both or ui.lab.mode != .code;
    return .{
        .head = .{ .x = a.x, .y = a.y, .w = a.w, .h = head_h },
        .sheet = if (patch) .{ .x = a.x, .y = y, .w = if (both) a.w - code else a.w, .h = h } else null,
        .code = if (both) .{ .x = a.x + a.w - code + 1, .y = y, .w = code - 1, .h = h } else if (!patch) .{ .x = a.x, .y = y, .w = a.w, .h = h } else null,
        .bench = .{ .x = a.x, .y = a.y + a.h - bench_h, .w = a.w, .h = bench_h },
    };
}
/// The place on the sheet below a place of the window.
fn onSheet(ui: *const Ui, x: i32, y: i32) [2]i32 {
    const a = parts(ui).sheet orelse return .{ 0, 0 };
    return .{ x - a.x + ui.lab.pan_x, y - a.y + ui.lab.pan_y };
}
/// A bare place in the middle of what is in sight.
fn free(ui: *const Ui) Sheet.Spot {
    const l = &ui.lab;
    const a = parts(ui).sheet orelse Area{ .x = 0, .y = 0, .w = 400, .h = 300 };
    var at = Sheet.Spot{ .x = l.pan_x + @divTrunc(a.w - box_w, 2), .y = l.pan_y + 24 };
    var n: usize = 0;
    while (n < 60) : (n += 1) {
        const mine = Area{ .x = at.x - 6, .y = at.y - 6, .w = box_w + 12, .h = 90 };
        for (l.nodes[0..l.count]) |*x| {
            if (mine.cut(.{ .x = x.x, .y = x.y, .w = x.w, .h = x.h }) != null) break;
        } else break;
        at.y += 24;
        if (at.y > l.pan_y + a.h - 80) {
            at.y = l.pan_y + 24;
            at.x += 40;
        }
    }
    return at;
}
fn place(ui: *Ui, s: *Session, what: What, at: Sheet.Spot) void {
    if (module(ui, s) == null or !ready(ui, s)) return;
    const alloc = s.engine.alloc;
    const made = (switch (what) {
        .op => |op| Sheet.add(alloc, textOf(ui), op, at),
        .knob => Sheet.addKnob(alloc, textOf(ui), at),
    }) catch |e| return ui.say(e);
    defer alloc.free(made.text);
    if (!apply(ui, s, made.text)) return;
    ui.lab.chosen = made.name;
    ui.focus = .lab;
    explain(ui, what);
}
fn explain(ui: *Ui, what: What) void {
    const buf = &ui.lab.words;
    switch (what) {
        .knob => ui.status = "A knob. Its line in the text says how far it goes: knob NAME LOW to HIGH at START, and log or whole behind that.",
        .op => |op| if (op) |o| {
            const b = blocks.of(o).?;
            var w = std.Io.Writer.fixed(buf);
            w.print("{t}(", .{o}) catch {};
            for (b.args, 0..) |arg, i| w.print("{s}{s}", .{ if (i > 0) ", " else "", arg.name }) catch {};
            w.print("): {s}.", .{b.what}) catch {};
            ui.status = w.buffered();
        } else {
            ui.status = "A formula. Whatever is plugged into it is added. A double click lets you write it, such as a * 0.5 + b.";
        },
    }
}

pub fn press(ui: *Ui, s: *Session, what: Press, x: i32, y: i32, twice: bool) void {
    const l = &ui.lab;
    if (what != .save) l.twice = false;
    switch (what) {
        .bench => |op| return ui.say(Bench.press(ui, s, op, x, y)),
        .open => |id| return open(ui, s, id),
        .derive => |id| if (!twice) return ui.say(derive(ui, s, id)),
        .mode => |mode| {
            l.mode = mode;
            return;
        },
        .start => {
            l.starts = !l.starts or module(ui, s) == null and !wet(ui, s);
            l.shapes.read(s.engine.alloc, ui.io) catch |e| ui.say(e);
            return;
        },
        .fresh => |sort| return ui.say(make(ui, s, &.{ .sort = sort, .name = "", .what = "", .text = protein.library.empty(sort) })),
        .pure => |sort| return ui.say(pure(ui, s, sort)),
        .copy => |i| if (i < l.shapes.all.len) return ui.say(make(ui, s, &l.shapes.all[i])),
        .pond => |x_| return Pond.press(ui, s, x_, x, y, twice),
        .shelf => |x_| return l.closed.toggle(x_),
        .block, .knob => {
            const it: What = if (what == .block) .{ .op = what.block } else .knob;
            if (twice) return place(ui, s, it, free(ui));
            explain(ui, it);
            ui.drag = .{ .lab = .{ .block = .{ .what = it, .x = x, .y = y } } };
            return;
        },
        else => {},
    }
    const m = module(ui, s) orelse return;
    const p = m.state.protein;
    const alloc = s.engine.alloc;
    ui.focus = .lab;
    switch (what) {
        .trial => if (ready(ui, s)) {
            p.trial = Trial.hold(alloc, p.text.bytes, p.rate, nano) catch |e| return ui.say(e);
            l.still = !l.still;
            if (l.still) ui.status = "This is what the trial has heard: a note of a quarter of its time, and then its end. TEST shows what plays again.";
        },
        .skin => Ui.Dresser.press(ui, s, .{ .open = .{ .device = l.id } }, 0, 0),
        .double => if (ready(ui, s)) ui.say(copy(ui, s)),
        .save => if (ready(ui, s)) save(ui, s),
        .wake => {
            p.wake.store(true, .release);
            ui.status = "It begins anew.";
        },
        .title => if (twice) type_(ui, .{ .what = .title }, protein.library.nameOf(p.text.bytes)),
        .canvas => {
            l.chosen = .{};
            const at = onSheet(ui, x, y);
            if (twice) {
                type_(ui, .{ .what = .new, .x = at[0] - 8, .y = at[1] - 10 }, "");
                ui.status = "The name of a block, such as low, or a formula, such as in * 0.5. Return puts it here.";
            } else ui.drag = .{ .lab = .{ .pan = .{ .x = x, .y = y } } };
        },
        .node => |i| if (i < l.count) {
            const n = &l.nodes[i];
            l.chosen = n.name;
            const at = onSheet(ui, x, y);
            if (twice and at[1] < n.y + title_h) {
                if (n.what != .jack and !std.mem.eql(u8, n.name.text(), "out")) type_(ui, .{ .what = .name, .name = n.name }, n.name.text());
                return;
            }
            if (n.what == .jack) ui.status = p.sort.about(n.what.jack);
            ui.drag = .{ .lab = .{ .node = .{ .name = n.name, .dx = at[0] - n.x, .dy = at[1] - n.y, .x = x, .y = y } } };
        },
        .out => |i| if (i < l.count) {
            l.chosen = l.nodes[i].name;
            ui.drag = .{ .lab = .{ .wire = .{ .from = l.nodes[i].name, .x = x, .y = y } } };
        },
        .into => |w| if (l.boxOf(w.node)) |b| {
            const end = End{ .box = l.nodes[w.node].name, .row = w.row };
            l.chosen = end.box;
            // A cable that is there comes out.
            const k = feedOf(b, w.row);
            const text = textOf(ui);
            if (k != null and k.? < b.count and (b.feeds[k.?].what == .name or b.feeds[k.?].what == .before)) {
                const name = b.feeds[k.?].name;
                ui.drag = .{ .lab = .{ .wire = .{ .from = .from(text[name.from..name.to]), .was = end, .x = x, .y = y } } };
            } else ui.drag = .{ .lab = .{ .wire = .{ .to = end, .x = x, .y = y } } };
        },
        .value => |w| if (l.boxOf(w.node)) |b| {
            l.chosen = l.nodes[w.node].name;
            if (b.op) |op| {
                const arg = blocks.of(op).?.args[@min(w.row, blocks.of(op).?.args.len - 1)];
                ui.status = style.print(&l.words, "{s} of {t}. {s}. A double click lets you write a number or a formula.", .{ arg.name, op, blocks.of(op).?.what });
            }
            if (twice) {
                const now = l.written(b, w.row);
                if (now.len > Label.room - 2) {
                    ui.status = "This is too long for a box. Change it in the text.";
                } else type_(ui, .{ .what = if (feedOf(b, w.row) == null) .says else .value, .name = l.chosen, .row = w.row }, now);
                return;
            }
            const n = &l.nodes[w.node];
            const at = onSheet(ui, x, y);
            ui.drag = .{ .lab = .{ .node = .{ .name = n.name, .dx = at[0] - n.x, .dy = at[1] - n.y, .x = x, .y = y } } };
        },
        .code => {
            ui.typing = .code;
            if (parts(ui).code) |a| l.script.press(a, x, y, ui.fine, twice);
            if (!twice) ui.drag = .{ .lab = .code };
        },
        .accept => |i| {
            var room: [Script.most_offers][]const u8 = undefined;
            const list = l.script.offered(p.sort, &room);
            if (i < list.len) l.script.accept(alloc, list[i]) catch |e| ui.say(e);
            ui.typing = .code;
            touched(l);
        },
        else => {},
    }
}
fn type_(ui: *Ui, field: Field, now: []const u8) void {
    ui.lab.field = field;
    ui.typing = .field;
    ui.text = .from(now);
}
fn touched(l: *Lab) void {
    l.dirty = true;
    l.due = nano() + pause;
}
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const l = &ui.lab;
    switch (ui.drag.lab) {
        .pan => |*g| {
            l.pan_x += g.x - x;
            l.pan_y += g.y - y;
            g.x = x;
            g.y = y;
            limit(ui);
        },
        .node => |*g| {
            g.moved = g.moved or @abs(x - g.x) + @abs(y - g.y) > 4;
            if (!g.moved) return;
            const i = l.find(g.name.text()) orelse return;
            const at = onSheet(ui, x, y);
            l.nodes[i].x = @divFloor(at[0] - g.dx + 2, 4) * 4;
            l.nodes[i].y = @divFloor(at[1] - g.dy + 2, 4) * 4;
        },
        inline .wire, .block => |*g| {
            g.moved = g.moved or @abs(x - g.x) + @abs(y - g.y) > 4;
            if (!g.moved) return;
            g.x = x;
            g.y = y;
        },
        .code => if (parts(ui).code) |a| l.script.drag(a, x, y),
        .bench => |*b| {
            b.x = x;
            b.y = y;
        },
        .pond => Pond.move(ui, s, x, y),
    }
}
pub fn drop(ui: *Ui, s: *Session, grip: *const Grip, x: i32, y: i32) void {
    const l = &ui.lab;
    const alloc = s.engine.alloc;
    switch (grip.*) {
        .pan, .code => {},
        .bench => |g| Bench.drop(ui, g, x, y),
        .pond => |*g| Pond.drop(ui, s, g, x, y),
        .node => |g| if (g.moved) {
            const i = l.find(g.name.text()) orelse return;
            const at = Sheet.Spot{ .x = l.nodes[i].x, .y = l.nodes[i].y };
            // Without a program that can be read, places are of no use.
            if (!ready(ui, s) or !swap(ui, s, Sheet.place(alloc, textOf(ui), g.name.text(), at))) l.layout();
        },
        .block => |g| {
            const a = parts(ui).sheet orelse return;
            if (!g.moved or !a.has(x, y) or l.starts) return;
            const at = onSheet(ui, x, y);
            place(ui, s, g.what, .{ .x = at[0] - 20, .y = at[1] - 10 });
        },
        .wire => |g| if (g.moved) wire(ui, s, g.from, g.to, g.was, x, y),
    }
}
/// One end of a cable is let go of.
fn wire(ui: *Ui, s: *Session, from: ?Name, to: ?End, was: ?End, x: i32, y: i32) void {
    const l = &ui.lab;
    const alloc = s.engine.alloc;
    const what: Press = if (ui.over(x, y)) |h| (if (h.action == .lab) h.action.lab else .canvas) else .canvas;
    if (!ready(ui, s)) return;
    if (to) |end| {
        // It began at an input, so it looks for something that comes out.
        const i = switch (what) {
            .out, .node => |i| i,
            .value, .into => |w| w.node,
            else => return,
        };
        if (i >= l.count) return;
        return plug(ui, s, l.nodes[i].name.text(), end.box.text(), end.row);
    }
    const name = from.?;
    const goal: ?End = switch (what) {
        .into, .value => |w| if (l.boxOf(w.node) != null) .{ .box = l.nodes[w.node].name, .row = w.row } else null,
        .node, .out => |i| if (l.boxOf(i) != null) .{ .box = l.nodes[i].name, .row = 0 } else null,
        else => null,
    };
    if (was) |old| {
        if (goal) |g| if (std.mem.eql(u8, g.box.text(), old.box.text()) and g.row == old.row) return;
        const b = l.boxOf(l.find(old.box.text()) orelse return) orelse return;
        const k = feedOf(b, old.row) orelse return;
        var room: [24]u8 = undefined;
        const usual: f32 = if (b.op) |op| blocks.of(op).?.args[k].usual orelse 0 else 0;
        if (!swap(ui, s, Sheet.set(alloc, textOf(ui), old.box.text(), k, style.print(&room, "{d}", .{usual})))) return;
    }
    if (goal) |g| plug(ui, s, name.text(), g.box.text(), g.row);
}
fn plug(ui: *Ui, s: *Session, from: []const u8, to: []const u8, row: u8) void {
    const l = &ui.lab;
    const b = l.boxOf(l.find(to) orelse return) orelse return;
    // The names must outlive the text that they come from.
    const a = Name.from(from);
    const z = Name.from(to);
    const circle = l.back(from, to);
    if (!swap(ui, s, Sheet.connect(s.engine.alloc, textOf(ui), a.text(), z.text(), feedOf(b, row)))) return;
    l.chosen = z;
    if (circle) ui.status = "This goes in a circle, so what comes back is one frame old: prev(name) in the text.";
}
/// Whether something needs the box that it would go to.
fn back(l: *const Lab, from: []const u8, to: []const u8) bool {
    if (std.mem.eql(u8, from, to)) return true;
    const p = &l.program.?;
    const text = l.held.?.bytes;
    var needs: [Program.most_boxes]bool = @splat(false);
    for (p.boxes, 0..) |*b, i| {
        if (std.mem.eql(u8, text[b.name.from..b.name.to], to)) needs[i] = true;
        var names = Sheet.Names.of(text, b.is);
        while (names.next()) |x| if (!x.before) for (p.boxes[0..i], 0..) |*c, k| {
            if (needs[k] and std.mem.eql(u8, text[c.name.from..c.name.to], x.name)) needs[i] = true;
        };
        if (needs[i] and std.mem.eql(u8, text[b.name.from..b.name.to], from)) return true;
    }
    return false;
}
/// Typing has ended.
pub fn finish(ui: *Ui, s: *Session) void {
    if (wet(ui, s)) return Pond.finish(ui, s);
    const f = ui.lab.field;
    const alloc = s.engine.alloc;
    const new = std.mem.trim(u8, ui.text.text(), " ");
    if (module(ui, s) == null or !ready(ui, s)) return;
    const text = textOf(ui);
    switch (f.what) {
        .title => _ = swap(ui, s, Sheet.entitle(alloc, text, new)),
        .name => if (!std.mem.eql(u8, new, f.name.text())) {
            if (swap(ui, s, Sheet.rename(alloc, text, f.name.text(), new))) ui.lab.chosen = .from(new);
        },
        .says => if (new.len > 0) {
            _ = swap(ui, s, Sheet.write(alloc, text, f.name.text(), new));
        },
        .value => {
            const b = ui.lab.boxOf(ui.lab.find(f.name.text()) orelse return) orelse return;
            const k = feedOf(b, f.row) orelse return;
            if (new.len == 0 or std.mem.eql(u8, new, ui.lab.written(b, f.row))) return;
            _ = swap(ui, s, Sheet.set(alloc, text, f.name.text(), k, new));
        },
        .new => {
            if (new.len == 0) return;
            const at = Sheet.Spot{ .x = f.x, .y = f.y };
            if (std.mem.eql(u8, new, "knob")) return place(ui, s, .knob, at);
            if (blocks.find(new)) |op| if (blocks.suits(op, ui.lab.program.?.sort)) return place(ui, s, .{ .op = op }, at);
            // One line of text, in one go.
            const made = Sheet.add(alloc, text, null, at) catch |e| return ui.say(e);
            defer alloc.free(made.text);
            if (swap(ui, s, Sheet.write(alloc, made.text, made.name.text(), new))) ui.lab.chosen = made.name;
        },
    }
}

/// A key while the text has them.
pub fn letter(ui: *Ui, s: *Session, ch: u16, mods: Ui.Mods) void {
    if (wet(ui, s)) return Pond.letterKey(ui, s, ch, mods);
    const l = &ui.lab;
    const m = module(ui, s) orelse {
        ui.typing = .none;
        return;
    };
    if (ch == 0x1b) {
        if (l.script.offers) {
            l.script.offers = false;
            return;
        }
        ui.typing = .none;
        _ = flush(ui, s);
        return;
    }
    if (ch == '\t') {
        var room: [Script.most_offers][]const u8 = undefined;
        const list = l.script.offered(m.state.protein.sort, &room);
        if (list.len > 0) {
            l.script.accept(s.engine.alloc, list[0]) catch |e| ui.say(e);
            return touched(l);
        }
    }
    const a = parts(ui).code;
    const done = l.script.key(s.engine.alloc, ch, mods, if (a) |x| l.script.page(x) else 10) catch |e| return ui.say(e);
    if (done == .changed) touched(l);
    if (a) |x| l.script.reveal(x);
}
/// What the menus mean while the text has the keys. False if it is none of its business.
pub fn edits(ui: *Ui, s: *Session, what: Ui.Command) bool {
    if (wet(ui, s)) return Pond.edits(ui, s, what);
    const l = &ui.lab;
    const alloc = s.engine.alloc;
    if (module(ui, s) == null) return false;
    switch (what) {
        .undo, .redo => {
            if (!(l.script.undo(alloc, what == .redo) catch |e| {
                ui.say(e);
                return true;
            })) {
                ui.status = if (what == .undo) "The text is as it was when it was opened. Esc ends typing, and then Undo is about the song." else "There is nothing to redo.";
                return true;
            }
            touched(l);
        },
        .cut, .copy => {
            const some = l.script.marked();
            if (some.len == 0) return true;
            if (ui.board) |b| b.put(some) else {
                l.clip.clearRetainingCapacity();
                l.clip.appendSlice(alloc, some) catch |e| ui.say(e);
            }
            if (what == .cut) {
                _ = l.script.insert(alloc, "", .other) catch |e| ui.say(e);
                touched(l);
            }
        },
        .paste => {
            const from = if (ui.board) |b| b.get(alloc) else null;
            defer if (from) |x| alloc.free(x);
            const some = from orelse l.clip.items;
            if (some.len == 0) return true;
            if (l.script.insert(alloc, some, .other)) |done| {
                if (done) touched(l);
            } else |e| ui.say(e);
        },
        .all => l.script.all(),
        .delete => {
            if (l.script.insert(alloc, "", .other) catch false) touched(l);
        },
        else => return false,
    }
    if (parts(ui).code) |a| l.script.reveal(a);
    return true;
}
/// What the menus mean while the sheet has them.
pub fn command(ui: *Ui, s: *Session, what: Ui.Command) bool {
    const l = &ui.lab;
    if (!inSight(ui, s)) return false;
    if (l.bench.visible) return Bench.command(ui, s, what);
    if (wet(ui, s)) return Pond.command(ui, s, what);
    const i = l.find(l.chosen.text());
    switch (what) {
        .undo => {
            // A text with a mistake goes first.
            if (!l.dirty or flush(ui, s)) return false;
            l.script.follow(s.engine.alloc, Program.body(textOf(ui))) catch |e| ui.say(e);
            l.settle();
            ui.status = "The text is what plays again. Undo in the text brings the other one back.";
        },
        .delete => {
            if (i == null) {
                ui.status = "Choose a box first.";
                return true;
            }
            if (l.nodes[i.?].what == .jack or std.mem.eql(u8, l.chosen.text(), "out")) {
                ui.status = "What comes in and what goes out always stay.";
                return true;
            }
            const name = l.chosen;
            if (ready(ui, s)) _ = swap(ui, s, Sheet.remove(s.engine.alloc, textOf(ui), name.text()));
        },
        .duplicate => if (i != null and l.nodes[i.?].what != .jack and ready(ui, s)) {
            const n = l.nodes[i.?];
            const made = Sheet.twin(s.engine.alloc, textOf(ui), l.chosen.text(), .{ .x = n.x + 20, .y = n.y + n.h + 12 }) catch |e| {
                ui.say(e);
                return true;
            };
            defer s.engine.alloc.free(made.text);
            if (apply(ui, s, made.text)) l.chosen = made.name;
        },
        .rename => if (i != null and l.nodes[i.?].what != .jack and !std.mem.eql(u8, l.chosen.text(), "out")) type_(ui, .{ .what = .name, .name = l.chosen }, l.chosen.text()) else type_(ui, .{ .what = .title }, protein.library.nameOf(textOf(ui))),
        .cut, .copy, .paste, .all => ui.status = "Click into the text to cut, copy and paste there. Duplicate makes another box.",
        else => return false,
    }
    return true;
}
pub fn key(ui: *Ui, s: *Session, ch: u16, mods: Ui.Mods) bool {
    const l = &ui.lab;
    if (l.bench.visible or !inSight(ui, s)) return false;
    if (wet(ui, s)) return Pond.key(ui, s, ch, mods);
    switch (ch) {
        0xf700...0xf703 => {
            const n = &l.nodes[l.find(l.chosen.text()) orelse return false];
            const by: i32 = if (mods.shift) 32 else 4;
            const at = Sheet.Spot{ .x = n.x + (if (ch == 0xf702) -by else if (ch == 0xf703) by else 0), .y = n.y + (if (ch == 0xf700) -by else if (ch == 0xf701) by else 0) };
            if (ready(ui, s)) _ = swap(ui, s, Sheet.place(s.engine.alloc, textOf(ui), l.chosen.text(), at));
        },
        0x1b => {
            if (l.chosen.len == 0) return false;
            l.chosen = .{};
        },
        else => return false,
    }
    return true;
}
/// Called again and again. True if there is something new to see.
pub fn tick(ui: *Ui, s: *Session) bool {
    const l = &ui.lab;
    if (l.bench.visible or !inSight(ui, s)) return false;
    if (wet(ui, s)) return Pond.tick(ui, s);
    var news = l.held != module(ui, s).?.state.protein.text;
    sync(ui, s);
    const p = module(ui, s).?.state.protein;
    p.seen.store(true, .monotonic);
    const i = if (l.find(l.chosen.text())) |k| (if (l.nodes[k].what == .box) @as(u32, l.nodes[k].what.box) else Protein.whole) else Protein.whole;
    p.watched.store(i, .monotonic);
    if (l.due) |at| if (nano() >= at) {
        _ = flush(ui, s);
        ui.mark(s);
        news = true;
    };
    return news or p.failed() != null or s.engine.playing.load(.monotonic);
}

// New ones.

/// Where a Protein goes, and what it is there.
pub fn itemOf(sort: protein.Sort, loose: bool) Session.Item {
    return if (sort == .osc and !loose) .{ .voice = .protein_osc } else .{ .kind = Protein.kindOf(sort) };
}
/// Make a separate, unpatched device beside the source. An audition or
/// edit of the Protein must leave the native device and every wire alone.
fn derive(ui: *Ui, s: *Session, id: u32) !void {
    if (ui.navigationBlocked()) return;
    const source = s.patch.find(id) orelse return;
    if (!Starters.available(source.kind)) return;
    const panel_id = if (source.parent == 0) id else source.parent;
    const location = for (s.places.items) |p| {
        if (p.id == panel_id) break p;
    } else return error.Gone;
    const text = try Starters.snapshot(s, source);
    defer s.engine.alloc.free(text);
    const sort = Program.head(text).?[0];
    const m = try s.put(Protein.kindOf(sort), location.row, location.owner);
    errdefer s.drop(m.id);
    var fault = Program.Fault{};
    try ui.lab.change(m.state.protein, m, text, true, &fault);
    m.state.protein.reset(m);
    try s.engine.publish(&s.patch);
    ui.select(s, s.homeOf(source) orelse s.strips.items.len);
    open(ui, s, m.id);
    ui.status = "Editable Protein added on the same row. Original wiring preserved. Patch the new output in RACK.";
}
/// The one that came last.
pub fn newest(s: *const Session) u32 {
    var id: u32 = 0;
    for (s.patch.modules.items) |m| if (m.state == .protein) {
        id = @max(id, m.id);
    };
    return id;
}
/// Gives a module that has just come its text.
pub fn dress(ui: *Ui, s: *Session, shape: *const Shape, before: u32) !u32 {
    const id = newest(s);
    if (id <= before) return error.Gone;
    const m = s.patch.find(id).?;
    const p = m.state.protein;
    var fault = Program.Fault{};
    ui.lab.change(p, m, shape.text, true, &fault) catch |e| {
        if (e == error.Fault) ui.lab.wrong.set(fault.text());
        return e;
    };
    p.reset(m);
    return id;
}
/// A new Protein that begins as this one, and opens here. An oscillator gets a track of
/// its own if the open one has an instrument, an effect stands on the open track, and
/// the others are parts for the rack.
pub fn make(ui: *Ui, s: *Session, shape: *const Shape) !void {
    _ = flush(ui, s);
    // The text may belong to something that is gone in a moment.
    const alloc = s.engine.alloc;
    const text = try alloc.dupe(u8, shape.text);
    defer alloc.free(text);
    const mine = Shape{ .sort = shape.sort, .name = "", .what = "", .text = text };
    const before = newest(s);
    try ui.settleShape(s, itemOf(shape.sort, false), shape.sort);
    const id = try dress(ui, s, &mine, before);
    open(ui, s, id);
    ui.status = switch (shape.sort) {
        .osc => "It plays the notes of this track. Drag blocks from the left onto the sheet, or write.",
        .effect => "It stands on this track. Drag blocks from the left onto the sheet, or write.",
        .filter, .control => "It is in the rack, and waits for its cables: RACK. Drag blocks from the left onto the sheet, or write.",
    };
}
/// A patch with almost nothing in it. It belongs to the song from the first moment.
fn pure(ui: *Ui, s: *Session, sort: Entry.Sort) !void {
    _ = flush(ui, s);
    var before: u32 = 0;
    for (s.patch.modules.items) |m| before = @max(before, m.id);
    const e = Pond.Pd.blank(sort);
    try ui.settleShape(s, .{ .plugin = &e }, if (sort == .effect) .effect else .osc);
    const id = for (s.patch.modules.items) |m| {
        if (m.id > before and Pond.isPatch(m)) break m.id;
    } else return error.Gone;
    open(ui, s, id);
    ui.status = "A small patch to begin with. A double click on a bare place writes a new box, and a drag from an outlet is a cord.";
}
/// Another one like the open one, under a name of its own.
fn copy(ui: *Ui, s: *Session) !void {
    const alloc = s.engine.alloc;
    const text = textOf(ui);
    var room: [80]u8 = undefined;
    const now = protein.library.nameOf(text);
    const bare = std.mem.trimEnd(u8, now, " 0123456789");
    const name = for (2..99) |n| {
        const name = style.print(&room, "{s} {d}", .{ if (bare.len > 0) bare else now, n });
        for (s.patch.modules.items) |m| {
            if (m.state == .protein and std.mem.eql(u8, m.state.protein.name.text(), name)) break;
        } else break name;
    } else now;
    const new = try Sheet.entitle(alloc, text, name);
    defer alloc.free(new);
    try make(ui, s, &.{ .sort = ui.lab.program.?.sort, .name = "", .what = "", .text = new });
}
fn save(ui: *Ui, s: *Session) void {
    const l = &ui.lab;
    const io = ui.io orelse return;
    // The file says what it wears, so that it looks the same in every song.
    const text = if (module(ui, s)) |m| (if (m.skin.len > 0) Ui.Theme.withSkin(s.engine.alloc, textOf(ui), m.skin.text()) catch return ui.say(error.OutOfMemory) else s.engine.alloc.dupe(u8, textOf(ui)) catch return ui.say(error.OutOfMemory)) else return;
    defer s.engine.alloc.free(text);
    // Its list is made anew, and nobody may hold on to the old one.
    const kept = l.shapes.save(s.engine.alloc, io, text, l.twice) catch |e| return ui.say(e);
    l.twice = kept == .there;
    ui.status = switch (kept) {
        .new => "It is in the folder Proteins now, and in the browser. The song keeps a copy of its own.",
        .same => "The folder Proteins has it already.",
        .replaced => "The one in the folder Proteins is this one now. Songs keep the copies that they have.",
        .there => "There is another one of this name in the folder. SAVE once more replaces it, or give this one another name.",
    };
    if (kept == .new or kept == .replaced) {
        if (ui.browser.picked) |x| if (x == .protein) {
            ui.browser.picked = null;
        };
        l.shapes.read(s.engine.alloc, io) catch |e| ui.say(e);
    }
}

// What it looks like.

pub fn colorOf(shelf: blocks.Shelf) u32 {
    return switch (shelf) {
        .sources => style.lanes[1],
        .filters => style.audio,
        .time => style.lanes[2],
        .shape => style.red,
        .control => style.cv,
        .maths => style.dim,
        .stereo => style.teal,
    };
}
pub fn colorOfSort(sort: protein.Sort) u32 {
    return switch (sort) {
        .osc => style.lanes[1],
        .filter => style.audio,
        .effect => style.teal,
        .control => style.cv,
    };
}
fn inkOf(l: *const Lab, n: *const Node) u32 {
    return switch (n.what) {
        .jack => style.bright,
        .knob => style.lanes[1],
        .box => |i| if (l.program.?.boxes[i].op) |op| colorOf(blocks.of(op).?.shelf) else style.dim,
    };
}
fn limit(ui: *Ui) void {
    const l = &ui.lab;
    const a = parts(ui).sheet orelse return;
    var low = [2]i32{ 0, 0 };
    var high = [2]i32{ 0, 0 };
    for (l.nodes[0..l.count]) |*n| {
        low = .{ @min(low[0], n.x - 16), @min(low[1], n.y - 12) };
        high = .{ @max(high[0], n.x + n.w + 60), @max(high[1], n.y + n.h + 60) };
    }
    l.pan_x = std.math.clamp(l.pan_x, low[0], @max(0, high[0] - a.w));
    l.pan_y = std.math.clamp(l.pan_y, low[1], @max(0, high[1] - a.h));
}
pub fn wheel(ui: *Ui, s: *Session, x: i32, y: i32, dx: i32, dy: i32) void {
    const l = &ui.lab;
    if (l.bench.visible) return;
    if (!inSight(ui, s)) {
        l.start_y += dy;
        return;
    }
    if (wet(ui, s)) return Pond.wheel(ui, dx, dy);
    const at = parts(ui);
    if (at.code) |a| if (a.has(x, y)) return l.script.scroll(a, dx, dy);
    l.pan_x += dx;
    l.pan_y += dy;
    limit(ui);
}

pub fn draw(ui: *Ui, s: *const Session) void {
    if (ui.lab.bench.visible) return Bench.draw(ui);
    const g = &ui.screen;
    const l = &ui.lab;
    const m = module(ui, s);
    if (!l.starts and wet(ui, s)) return Pond.draw(ui, s);
    if (l.starts or m == null or l.held == null) return drawStart(ui, s);
    const at = parts(ui);
    // Whoever builds it sees it in its skin.
    const window = ui.look.dress(g, s, Ui.Theme.nameOf(m.?));
    defer ui.look.back(g, window);
    g.rect(at.head.x, at.head.y, at.head.w, at.head.h, style.panel);
    if (at.sheet) |a| drawSheet(ui, m.?, a);
    if (at.code) |a| {
        const chosen = if (l.find(l.chosen.text())) |i| switch (l.nodes[i].what) {
            .box => |k| @as(?usize, l.program.?.boxes[k].line),
            .knob => |k| std.mem.countScalar(u8, l.held.?.bytes[0..l.program.?.knob_lines[k].from], '\n'),
            .jack => null,
        } else null;
        g.rect(a.x - 1, a.y, 1, a.h, style.edge);
        l.script.draw(ui, a, &.{
            .sort = m.?.state.protein.sort,
            .knobs = if (l.program) |*p| p.knobs[0..p.knob_count] else &.{},
            .typing = ui.typing == .code,
            .wrong = l.wrong.text(),
            .row = l.row,
            .column = l.column,
            .waits = l.dirty,
            // While somebody writes, lines may have moved.
            .chosen = if (l.dirty) null else chosen,
        });
    }
    drawHead(ui, m.?, at.head);
    drawBench(ui, s, m.?, at.bench);
    drawHeld(ui, at);
}
fn drawHead(ui: *Ui, m: *const Module, a: Area) void {
    const g = &ui.screen;
    const l = &ui.lab;
    const p = m.state.protein;
    g.rect(a.x, a.y + a.h - 1, a.w, 1, style.edge);
    g.rect(a.x, a.y, 4, a.h - 1, colorOfSort(p.sort));
    var x = a.x + a.w - 6;
    const Button = struct { label: []const u8, w: i32, color: u32 = style.dim, lit: bool = false, what: Press };
    const list = [_]Button{
        .{ .label = "BENCH", .w = 46, .color = style.cv, .what = .{ .bench = .open } },
        .{ .label = "NEW", .w = 34, .what = .start },
        .{ .label = if (l.twice) "REPLACE" else "SAVE", .w = if (l.twice) 54 else 38, .color = if (l.twice) style.red else style.dim, .what = .save },
        .{ .label = "COPY", .w = 38, .what = .double },
        .{ .label = "SKIN", .w = 38, .color = style.lanes[2], .what = .skin },
        .{ .label = "TEST", .w = 38, .color = style.teal, .lit = l.still, .what = .trial },
        .{ .label = "CODE", .w = 38, .color = style.bright, .lit = l.mode == .code, .what = .{ .mode = .code } },
        .{ .label = "BOTH", .w = 38, .color = style.bright, .lit = l.mode == .both, .what = .{ .mode = .both } },
        .{ .label = "PATCH", .w = 44, .color = style.bright, .lit = l.mode == .patch, .what = .{ .mode = .patch } },
    };
    for (&list, 0..) |*b, i| {
        x -= b.w;
        ui.small(x, a.y + 5, b.w, 18, b.label, b.color, b.lit, .{ .lab = b.what });
        x -= if (i == 4) 14 else 3;
    }
    if (p.failed() != null) {
        x -= 44;
        ui.small(x, a.y + 5, 42, 18, "WAKE", style.red, true, .{ .lab = .wake });
        x -= 6;
    }
    var buf: [Label.room + 2]u8 = undefined;
    const typing = ui.typing == .field and l.field.what == .title;
    const name = if (typing) style.print(&buf, "{s}_", .{ui.text.text()}) else p.name.text();
    const left = a.x + 14;
    const shown = style.fit(if (name.len > 0) name else "Protein", style.body(x - left - 8));
    g.text(.body, left, a.y + 7, style.bright, shown);
    ui.hit(left - 6, a.y, @max(60, Screen.measure(.body, shown, 0) + 12), a.h, .{ .lab = .title });
    const after = left + Screen.measure(.body, shown, 0) + 8;
    const kind = p.sort.name();
    if (after + Screen.measure(.small, kind, 0) < x) g.text(.small, after, a.y + 8, style.dim, kind);
}
fn drawSheet(ui: *Ui, m: *const Module, a: Area) void {
    const g = &ui.screen;
    const l = &ui.lab;
    limit(ui);
    ui.within(a);
    defer ui.whole();
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    // A grid of dots that moves along.
    var y = a.y - @mod(l.pan_y, 24);
    while (y < a.y + a.h) : (y += 24) {
        var x = a.x - @mod(l.pan_x, 24);
        while (x < a.x + a.w) : (x += 24) g.fine(x * 2, y * 2, 2, 2, style.edge);
    }
    ui.hit(a.x, a.y, a.w, a.h, .{ .lab = .canvas });
    if (l.program == null) return g.text(.small, a.x + 16, a.y + 16, style.dim, "This text cannot be drawn.");
    const text = l.held.?.bytes;
    const dx = a.x - l.pan_x;
    const dy = a.y - l.pan_y;
    for (l.nodes[0..l.count], 0..) |*n, i| {
        const b = l.boxOf(i) orelse continue;
        for (0..rowsOf(b)) |row| {
            const k = feedOf(b, row) orelse {
                // The first row of a formula shows all of it, and its cables come below.
                continue;
            };
            if (k >= b.count) continue;
            if (pulled(ui, n.name.text(), row)) continue;
            var names = Sheet.Names.of(text, b.feeds[k].at);
            while (names.next()) |x| {
                const from = &l.nodes[l.find(x.name) orelse continue];
                const lit = l.chosen.len > 0 and (std.mem.eql(u8, l.chosen.text(), x.name) or std.mem.eql(u8, l.chosen.text(), n.name.text()));
                cable(g, .{ dx + from.x + from.w, dy + from.y + 10 }, .{ dx + n.x, dy + n.y + title_h + @as(i32, @intCast(row)) * row_h + 7 }, l.inkOf(from), lit, x.before);
            }
        }
    }
    for (l.nodes[0..l.count], 0..) |*n, i| {
        const at = Area{ .x = dx + n.x, .y = dy + n.y, .w = n.w, .h = n.h };
        if (at.cut(a) != null) drawNode(ui, m, n, @intCast(i), at);
    }
    if (ui.typing == .field and l.field.what == .new) {
        const at = Area{ .x = dx + l.field.x, .y = dy + l.field.y, .w = box_w, .h = 22 };
        var buf: [Label.room + 2]u8 = undefined;
        g.rect(at.x, at.y, at.w, at.h, style.back);
        g.frame(at.x, at.y, at.w, at.h, style.teal);
        g.text(.small, at.x + 6, at.y + 5, style.bright, tail(style.print(&buf, "{s}_", .{ui.text.text()}), style.small(at.w - 10)));
    }
}
/// The end of a text, for what is being typed.
fn tail(str: []const u8, room: usize) []const u8 {
    var from: usize = 0;
    while (std.unicode.utf8CountCodepoints(str[from..]) catch 0 > room) from += std.unicode.utf8ByteSequenceLength(str[from]) catch 1;
    return str[from..];
}
/// Whether the mouse holds the cable of this input.
fn pulled(ui: *const Ui, box: []const u8, row: usize) bool {
    if (ui.drag != .lab or ui.drag.lab != .wire or !ui.drag.lab.wire.moved) return false;
    const was = ui.drag.lab.wire.was orelse return false;
    return was.row == row and std.mem.eql(u8, was.box.text(), box);
}
/// One that goes backwards is thinner, for it is a frame late.
fn cable(g: *Screen, from: [2]i32, to: [2]i32, color: u32, lit: bool, late: bool) void {
    const a = [2]f32{ @floatFromInt(from[0] * 2), @floatFromInt(from[1] * 2) };
    const b = [2]f32{ @floatFromInt(to[0] * 2), @floatFromInt(to[1] * 2) };
    const reach = @max(40, @min(160, @abs(b[0] - a[0]) * 0.5)) + if (b[0] < a[0]) @as(f32, 60) else 0;
    const dip: f32 = if (late) 90 else 0;
    var was = a;
    const parts_ = 24;
    for (1..parts_ + 1) |i| {
        const t = @as(f32, @floatFromInt(i)) / parts_;
        const u = 1 - t;
        const w = [4]f32{ u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t };
        const p = [2]f32{ w[0] * a[0] + w[1] * (a[0] + reach) + w[2] * (b[0] - reach) + w[3] * b[0], w[0] * a[1] + w[1] * (a[1] + dip) + w[2] * (b[1] + dip) + w[3] * b[1] };
        if (!late or i % 2 == 0) g.stroke(was[0], was[1], p[0], p[1], if (lit) 4 else 3, if (lit) style.bright else color, if (lit) 0.95 else 0.6, false);
        was = p;
    }
}
fn drawNode(ui: *Ui, m: *const Module, n: *const Node, i: u8, a: Area) void {
    const g = &ui.screen;
    const l = &ui.lab;
    const p = m.state.protein;
    const color = l.inkOf(n);
    const chosen = std.mem.eql(u8, l.chosen.text(), n.name.text());
    const guilty = n.what == .box and p.failed() == n.what.box;
    var buf: [Label.room + 40]u8 = undefined;
    g.rect(a.x, a.y, a.w, a.h, style.panel);
    g.rect(a.x, a.y, a.w, title_h - 2, if (guilty) style.red else style.raised);
    g.rect(a.x, a.y, 3, title_h - 2, color);
    g.frame(a.x, a.y, a.w, a.h, if (guilty) style.red else if (chosen) style.bright else style.edge);
    ui.hit(a.x, a.y, a.w, a.h, .{ .lab = .{ .node = i } });
    const naming = ui.typing == .field and l.field.what == .name and std.mem.eql(u8, l.field.name.text(), n.name.text());
    const name = if (naming) tail(style.print(&buf, "{s}_", .{ui.text.text()}), style.small(a.w - 14)) else style.fit(n.name.text(), style.small(a.w - 14));
    g.text(.small, a.x + 8, a.y + 3, style.bright, name);
    switch (n.what) {
        .jack => {},
        .knob => |k| {
            const at = Area{ .x = a.x + 4, .y = a.y + title_h, .w = a.w - 8, .h = row_h };
            const share = @as(f32, @floatFromInt(m.nearest(k))) / Protein.full;
            var room: [16]u8 = undefined;
            g.rect(at.x, at.y, at.w, at.h, style.back);
            g.rect(at.x, at.y, @intFromFloat(@round(std.math.clamp(share, 0, 1) * @as(f32, @floatFromInt(at.w)))), at.h, 0x4a3520);
            g.center(.small, at.x + @divTrunc(at.w, 2), at.y + 8, style.bright, p.shown(k, m.nearest(k), &room), 0);
            ui.hit(at.x, at.y, at.w, at.h, .{ .knob = .{ .id = m.id, .index = k } });
        },
        .box => |k| {
            const b = &l.program.?.boxes[k];
            if (b.op) |op| {
                const word = @tagName(op);
                const w = Screen.measure(.small, word, 0);
                if (Screen.measure(.small, name, 0) + w + 20 < a.w and !std.mem.startsWith(u8, n.name.text(), word)) g.text(.small, a.x + a.w - 10 - w, a.y + 3, if (guilty) style.back else color, word);
            }
            const loud: f32 = @bitCast(p.levels[k].load(.monotonic));
            const lit = std.math.clamp(@sqrt(@max(0, if (std.math.isFinite(loud)) loud else 1)), 0, 1);
            g.rect(a.x, a.y + title_h - 2, a.w, 2, style.back);
            g.rect(a.x, a.y + title_h - 2, @intFromFloat(lit * @as(f32, @floatFromInt(a.w))), 2, if (loud > 1.001) style.red else color);
            for (0..rowsOf(b)) |row| l.drawRow(ui, n, b, i, @intCast(row), a);
        },
    }
    // Where something comes out.
    if (n.name.len > 0 and !std.mem.eql(u8, n.name.text(), "out")) {
        const x: f32 = @floatFromInt((a.x + a.w) * 2);
        const y: f32 = @floatFromInt((a.y + 10) * 2);
        g.disc(x, y, 9, style.back, 1);
        g.disc(x, y, 7, color, 1);
        ui.hit(a.x + a.w - 9, a.y, 18, title_h, .{ .lab = .{ .out = i } });
    }
}
fn drawRow(l: *const Lab, ui: *Ui, n: *const Node, b: *const Program.Box, i: u8, row: u8, a: Area) void {
    const g = &ui.screen;
    const y = a.y + title_h + @as(i32, row) * row_h;
    const feed = feedOf(b, row);
    const now = l.written(b, row);
    const what: @FieldType(Program.Feed, "what") = if (feed != null and feed.? < b.count) b.feeds[feed.?].what else .more;
    var buf: [Label.room + 2]u8 = undefined;
    var x = a.x + 10;
    const end = a.x + a.w - 6;
    ui.hit(a.x + 4, y, a.w - 4, row_h, .{ .lab = .{ .value = .{ .node = i, .row = row } } });
    const typing = ui.typing == .field and (l.field.what == .value or l.field.what == .says) and l.field.row == row and std.mem.eql(u8, l.field.name.text(), n.name.text());
    if (b.op) |op| {
        const arg = blocks.of(op).?.args[row];
        g.text(.small, x, y + 1, style.dim, style.fit(arg.name, 7));
        x += 46;
        if (now.len == 0 and !typing) g.text(.small, x, y + 1, style.off, style.print(&buf, "{d}", .{arg.usual orelse 0}));
    }
    const room = style.small(end - x);
    if (typing) {
        g.rect(x - 2, y, end - x + 4, row_h, style.back);
        g.text(.small, x, y + 1, style.bright, tail(style.print(&buf, "{s}_", .{ui.text.text()}), room));
    } else {
        const ink: u32 = if (feed == null) style.bright else switch (what) {
            .number => style.cv,
            .name, .before => style.dim,
            .more => style.teal,
        };
        const all = std.unicode.utf8CountCodepoints(now) catch now.len;
        g.text(.small, x, y + 1, ink, if (all > room and room > 2) style.print(&buf, "{s}..", .{style.fit(now, room - 2)}) else style.fit(now, room));
    }
    // The first row of a formula takes one more cable.
    const jx: f32 = @floatFromInt(a.x * 2);
    const jy: f32 = @floatFromInt((y + 7) * 2);
    const plugged = what == .name or what == .before;
    g.disc(jx, jy, 7, style.back, 1);
    g.disc(jx, jy, 5, if (feed == null) style.off else if (plugged) style.bright else style.dim, 1);
    ui.hit(a.x - 8, y, 14, row_h, .{ .lab = .{ .into = .{ .node = i, .row = row } } });
}
/// What the mouse holds: a cable or a new block.
fn drawHeld(ui: *Ui, at: Parts) void {
    if (ui.drag != .lab) return;
    const g = &ui.screen;
    const l = &ui.lab;
    switch (ui.drag.lab) {
        .wire => |w| if (w.moved) if (at.sheet) |a| {
            ui.within(a);
            defer ui.whole();
            const dx = a.x - l.pan_x;
            const dy = a.y - l.pan_y;
            if (w.from) |name| if (l.find(name.text())) |i| {
                const n = &l.nodes[i];
                cable(g, .{ dx + n.x + n.w, dy + n.y + 10 }, .{ w.x, w.y }, style.bright, true, false);
            };
            if (w.to) |end| if (l.find(end.box.text())) |i| {
                const n = &l.nodes[i];
                cable(g, .{ w.x, w.y }, .{ dx + n.x, dy + n.y + title_h + @as(i32, end.row) * row_h + 7 }, style.bright, true, false);
            };
        },
        .block => |b| if (b.moved) {
            const name = switch (b.what) {
                .knob => "knob",
                .op => |op| if (op) |o| @tagName(o) else "formula",
            };
            const fits = at.sheet != null and at.sheet.?.has(b.x, b.y);
            g.rect(b.x - 20, b.y - 10, box_w, 20, style.raised);
            g.frame(b.x - 20, b.y - 10, box_w, 20, if (fits) style.bright else style.off);
            g.text(.small, b.x - 12, b.y - 6, style.bright, name);
        },
        else => {},
    }
}
/// Knobs, what it sounds like, and what the trial has found.
fn drawBench(ui: *Ui, s: *const Session, m: *const Module, a: Area) void {
    const g = &ui.screen;
    const l = &ui.lab;
    const p = m.state.protein;
    g.rect(a.x, a.y, a.w, a.h, style.panel);
    g.rect(a.x, a.y, a.w, 1, style.edge);
    panel.draw(ui, s, m, a.x + 4, a.y + 5, 1);
    const left = a.x + 12 + @max(2, @as(i32, p.many)) * panel.unit;
    const w = std.math.clamp(a.x + a.w - left - 200, 100, 260);
    const scope = Area{ .x = left, .y = a.y + 7, .w = w, .h = a.h - 13 };
    drawScope(ui, p, scope);
    const x = scope.x + scope.w + 10;
    const room = style.small(a.x + a.w - x - 4);
    if (room < 8) return;
    var buf: [160]u8 = undefined;
    if (p.failed()) |k| {
        const name = if (l.program) |*q| (if (k < q.boxes.len) l.held.?.bytes[q.boxes[k].name.from..q.boxes[k].name.to] else "It") else "It";
        g.text(.small, x, a.y + 7, style.red, style.fit(style.print(&buf, "{s} got out of hand.", .{name}), room));
        g.text(.small, x, a.y + 23, style.dim, style.fit("Only this one is silent.", room));
        g.text(.small, x, a.y + 39, style.dim, style.fit("WAKE starts it again.", room));
        return;
    }
    const t = &(p.trial orelse return);
    const word: []const u8, const ink: u32 = switch (t.finding) {
        .fine => .{ "Tried in 8 ways: fine", style.teal },
        .silent => .{ "It makes no sound", style.cv },
        .loud => .{ "It is very loud", style.cv },
        .lopsided => .{ "Not around zero: high1", style.cv },
        .broken => .{ "It breaks", style.red },
    };
    g.text(.small, x, a.y + 7, ink, style.fit(word, room));
    g.text(.small, x, a.y + 23, style.dim, style.fit(style.print(&buf, "peak {d:.2} · mean {d:.2}", .{ t.peak, t.rms }), room));
    g.text(.small, x, a.y + 39, style.dim, style.fit(style.print(&buf, "{d} voice{s}: {d:.2} % CPU", .{ p.sort.voices(), if (p.sort.voices() == 1) "" else "s", 100 * t.share(p.sort.voices(), p.rate) }), room));
}
fn drawScope(ui: *Ui, p: *const Protein, a: Area) void {
    const g = &ui.screen;
    const l = &ui.lab;
    g.rect(a.x, a.y, a.w, a.h, style.back);
    g.fine(a.x * 2, a.y * 2 + a.h, a.w * 2, 1, style.edge);
    const color = colorOfSort(p.sort);
    const half: f32 = @floatFromInt(a.h);
    const columns: usize = @intCast(a.w * 2);
    const zero = a.y * 2 + a.h;
    const put_ = struct {
        fn f(screen: *Screen, x: i32, mid: i32, tall: f32, low: f32, high: f32, ink: u32) void {
            const top: i32 = @intFromFloat(@round(std.math.clamp(high, -1, 1) * (tall - 3)));
            const bottom: i32 = @intFromFloat(@round(std.math.clamp(low, -1, 1) * (tall - 3)));
            screen.fine(x, mid - top, 1, @max(2, top - bottom), ink);
        }
    }.f;
    if (l.still) {
        const t = &(p.trial orelse return);
        for (0..columns) |c| {
            const v = t.picture[c * Trial.columns / columns];
            put_(g, a.x * 2 + @as(i32, @intCast(c)), zero, half, v[0], v[1], color);
        }
        return g.text(.small, a.x + 4, a.y + 2, style.dim, "the trial");
    }
    // It begins where the wave rises, so that it stands still.
    const end = p.written.load(.acquire);
    const n = Protein.span;
    const at = struct {
        fn f(q: *const Protein, i: u32) f32 {
            const v: f32 = @bitCast(q.scope[i % Protein.span].load(.monotonic));
            return if (std.math.isFinite(v)) v else 0;
        }
    }.f;
    if (end >= n) {
        const long: u32 = 1200;
        var from = end - n + 64;
        for (0..n - 64 - long) |i| {
            const k = end - n + 64 + @as(u32, @intCast(i));
            if (at(p, k) <= 0 and at(p, k + 1) > 0) {
                from = k;
                break;
            }
        }
        for (0..columns) |c| {
            const x0 = from + @as(u32, @intCast(c * long / columns));
            const x1 = from + @as(u32, @intCast((c + 1) * long / columns)) + 1;
            var low = at(p, x0);
            var high = low;
            var k = x0;
            while (k < x1) : (k += 1) {
                low = @min(low, at(p, k));
                high = @max(high, at(p, k));
            }
            put_(g, a.x * 2 + @as(i32, @intCast(c)), zero, half, low, high, color);
        }
    }
    const i = l.find(l.chosen.text());
    g.text(.small, a.x + 4, a.y + 2, style.dim, if (i != null and l.nodes[i.?].what == .box) l.chosen.text() else "out");
}
/// The blocks that suit what is open, at the left.
pub fn drawShelf(ui: *Ui, s: *const Session) void {
    if (wet(ui, s)) return Pond.drawShelf(ui, s);
    const g = &ui.screen;
    const l = &ui.lab;
    const a = ui.areas().side;
    const sort = module(ui, s).?.state.protein.sort;
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    g.rect(a.x + a.w - 1, a.y, 1, a.h, style.edge);
    var buf: [48]u8 = undefined;
    var low: [24]u8 = undefined;
    g.rect(a.x, a.y, a.w - 1, head_h - 1, style.panel);
    g.text(.body, a.x + 10, a.y + 7, style.bright, style.print(&buf, "Blocks for {s} {s}", .{ if (sort == .osc or sort == .effect) "an" else "a", std.ascii.lowerString(&low, sort.name()) }));
    const list = Area{ .x = a.x, .y = a.y + head_h, .w = a.w - 1, .h = a.h - head_h };
    l.top = std.math.clamp(l.top, 0, @max(0, l.tall - list.h));
    ui.within(list);
    defer ui.whole();
    const line = 18;
    var y = list.y - l.top;
    item(ui, list, y, "knob", "A knob on its panel", style.lanes[1], .knob);
    y += line;
    item(ui, list, y, "formula", "a * 0.5 + b", style.bright, .{ .block = null });
    y += line;
    for (std.enums.values(blocks.Shelf)) |shelf| {
        var any = false;
        for (std.enums.values(blocks.Op)) |op| any = any or blocks.suits(op, sort) and blocks.of(op).?.shelf == shelf;
        if (!any) continue;
        const shut = l.closed.contains(shelf);
        g.rect(list.x, y, list.w, line - 1, style.panel);
        style.arrow(g, list.x + 12, y + 8, !shut, style.dim);
        g.text(.small, list.x + 22, y + 2, style.bright, shelf.name());
        ui.hit(list.x, y, list.w, line, .{ .lab = .{ .shelf = shelf } });
        y += line;
        if (shut) continue;
        for (std.enums.values(blocks.Op)) |op| {
            if (!blocks.suits(op, sort) or blocks.of(op).?.shelf != shelf) continue;
            item(ui, list, y, @tagName(op), blocks.of(op).?.what, colorOf(shelf), .{ .block = op });
            y += line;
        }
    }
    l.tall = y + l.top - list.y;
    if (l.tall > list.h) {
        const long = @max(20, @divTrunc(list.h * list.h, l.tall));
        g.rect(list.x + list.w - 4, list.y + @divTrunc((list.h - long) * l.top, @max(1, l.tall - list.h)), 3, long, style.edge);
    }
}
fn item(ui: *Ui, a: Area, y: i32, name: []const u8, what: []const u8, color: u32, press_: Press) void {
    if (y + 18 <= a.y or y >= a.y + a.h) return;
    const g = &ui.screen;
    g.rect(a.x + 10, y + 3, 3, 11, color);
    g.text(.small, a.x + 20, y + 2, style.bright, name);
    const description = @max(72, 28 + Screen.measure(.small, name, 0));
    g.text(.small, a.x + description, y + 2, style.dim, style.fit(what, style.small(a.w - description - 8)));
    ui.hit(a.x, y, a.w, 18, .{ .lab = press_ });
}
/// Whether the blocks take the place of the browser.
pub fn shelves(ui: *const Ui, s: *const Session) bool {
    return !ui.lab.bench.visible and inSight(ui, s) and (wet(ui, s) or ui.lab.held != null);
}
/// A new one, a copy of another one, or one that is there already.
fn drawStart(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const l = &ui.lab;
    const a = ui.areas().main;
    ui.within(a);
    defer ui.whole();
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    const columns = @max(1, @divTrunc(a.w - 24, 244));
    const wide = @divTrunc(a.w - 24, columns);
    var y = a.y + 14 - l.start_y;
    g.text(.value, a.x + 16, y, style.bright, "Build a device of your own");
    ui.small(a.x + a.w - 194, y, 116, 18, "CIRCUIT BENCH", style.cv, false, .{ .lab = .{ .bench = .open } });
    if (module(ui, s) != null or wet(ui, s)) ui.small(a.x + a.w - 70, y, 56, 18, "← BACK", style.dim, false, .{ .lab = .start });
    y += 24;
    g.text(.small, a.x + 16, y, style.dim, style.fit("It is made of blocks and cables, or of text: both show the same. If it breaks, only it falls silent.", style.small(a.w - 32)));
    y += 24;
    const about = [_][]const u8{ "plays the notes of a track", "one for each voice, in the rack", "changes the sound of a track", "moves knobs, in the rack" };
    for (std.enums.values(protein.Sort), about, 0..) |sort, what, i| {
        const x = a.x + 12 + @as(i32, @intCast(i)) * @divTrunc(a.w - 24, 4);
        const w = @divTrunc(a.w - 24, 4) - 8;
        const color = colorOfSort(sort);
        g.rect(x, y, w, 44, style.panel);
        g.rect(x, y, w, 2, color);
        g.frame(x, y, w, 44, style.edge);
        var buf: [32]u8 = undefined;
        g.text(.body, x + 8, y + 9, style.bright, style.fit(style.print(&buf, "+ {s}", .{sort.name()}), style.body(w - 12)));
        g.text(.small, x + 8, y + 26, style.dim, style.fit(what, style.small(w - 12)));
        ui.hit(x, y, w, 44, .{ .lab = .{ .fresh = sort } });
    }
    y += 58;
    if (Pond.Pd.possible) {
        g.text(.small, a.x + 16, y, style.dim, style.fit("OR A PATCH FOR PURE DATA, WITH BOXES AND CORDS AS PD HAS THEM", style.small(a.w - 32)));
        y += 18;
        const kinds = [_]Entry.Sort{ .instrument, .effect };
        for (kinds, [_][]const u8{ "+ Instrument", "+ Effect" }, [_][]const u8{ "notes come in, sound goes out", "stands between adc~ and dac~" }, 0..) |sort, name, what, i| {
            const w = @divTrunc(a.w - 24, 4) - 8;
            const x = a.x + 12 + @as(i32, @intCast(i)) * @divTrunc(a.w - 24, 4);
            g.rect(x, y, w, 44, style.panel);
            g.rect(x, y, w, 2, style.colorOfSort(sort));
            g.frame(x, y, w, 44, style.edge);
            g.text(.body, x + 8, y + 9, style.bright, style.fit(name, style.body(w - 12)));
            g.text(.small, x + 8, y + 26, style.dim, style.fit(what, style.small(w - 12)));
            ui.hit(x, y, w, 44, .{ .lab = .{ .pure = sort } });
        }
        y += 58;
    }
    var some: i32 = 0;
    for (s.patch.modules.items) |m| if (m.state == .protein or Pond.isPatch(m)) {
        if (some == 0) {
            g.text(.small, a.x + 16, y, style.dim, "OPEN ONE OF THIS SONG");
            y += 18;
        }
        const x = a.x + 12 + @mod(some, columns) * wide;
        const at = y + @divTrunc(some, columns) * 20;
        const color = if (m.state == .protein) colorOfSort(m.state.protein.sort) else style.colorOfSort(m.state.plugin.sort() orelse .effect);
        entry(ui, x, at, wide - 8, m.title(), if (s.stripOf(m.id)) |i| s.title(i, &room_) else "In the rack", color, .{ .open = m.id });
        some += 1;
    };
    if (some > 0) y += (@divTrunc(some - 1, columns) + 1) * 20 + 14;
    g.text(.small, a.x + 16, y, style.dim, "COPY ONE OF THESE INTO A NEW ONE");
    y += 18;
    // Each of them below its sort.
    var rows: std.enums.EnumArray(protein.Sort, i32) = .initFill(0);
    var most: i32 = 0;
    for (l.shapes.all, 0..) |*shape, i| {
        const row = rows.getPtr(shape.sort);
        const x = a.x + 12 + @as(i32, @backingInt(shape.sort)) * @divTrunc(a.w - 24, 4);
        entry(ui, x, y + row.* * 20, @divTrunc(a.w - 24, 4) - 8, shape.name, shape.what, colorOfSort(shape.sort), .{ .copy = @intCast(i) });
        row.* += 1;
        most = @max(most, row.*);
    }
    y += most * 20 + 10;
    l.start_y = std.math.clamp(l.start_y, 0, @max(0, y + l.start_y - a.y - a.h));
}
threadlocal var room_: [Label.room + 8]u8 = undefined;
fn entry(ui: *Ui, x: i32, y: i32, w: i32, name: []const u8, what: []const u8, color: u32, press_: Press) void {
    const g = &ui.screen;
    g.rect(x, y, w, 18, style.panel);
    g.rect(x, y, 3, 18, color);
    const shown = style.fit(name, style.body(w - 16));
    g.text(.body, x + 9, y + 2, style.bright, shown);
    const from = x + 9 + Screen.measure(.body, shown, 0) + 8;
    const rest = style.fit(what, style.small(x + w - 6 - from));
    if (rest.len > 3) g.text(.small, x + w - 6 - Screen.measure(.small, rest, 0), y + 3, style.dim, rest);
    ui.hit(x, y, w, 18, .{ .lab = press_ });
}
pub fn hint(ui: *const Ui, s: *const Session) []const u8 {
    if (ui.lab.bench.visible and ui.lab.bench.meter.visible) return "Select a fixture. Click settings to cycle values. Design returns to the drawing.";
    if (ui.lab.bench.visible) return "Drag a part to the board. Select a pin, then assign a net below. Click the response plot to measure gain and phase.";
    if (!inSight(ui, s)) return "Choose what it should be, or copy one that comes close.";
    if (wet(ui, s)) return Pond.hint(ui);
    if (ui.typing == .code) return "Lines give names to what blocks do. Tab takes the word that is offered, Esc ends typing.";
    return "Drag blocks onto the sheet and cables from dot to dot. Double clicks write: into a box, or on a bare place. Delete takes a box away.";
}
