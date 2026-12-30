//! The pond: the page of the lab on which a patch for Pure Data is drawn. It shows the
//! boxes and cords of the patch that the song has, and whatever is done to them is in
//! the song at once. The patch goes on playing meanwhile. A cord comes and goes without a
//! break, and for anything else it begins anew within a few milliseconds.
//!
//! What a patch says is read and written by `drawing.zig`. How many inlets a box has, and
//! which of them take a sound, only the patch that runs can tell.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Midi = @import("../midi.zig");
const Label = @import("../../rack/label.zig");
const Module = @import("../../rack/module.zig");
const Screen = @import("../screen.zig");
const Script = @import("script.zig");
const style = @import("style.zig");
pub const objects = @import("pond_objects.zig");
const Hands = Session.Hands;
const Plugin = Module.Plugin;
pub const Pd = Plugin.Pd;
const Machine = Pd.Machine;
const Drawing = Pd.Drawing;
const Canvas = Drawing.Canvas;
const Box = Drawing.Box;
const Port = Drawing.Port;
const Cord = Drawing.Cord;
const Set = Drawing.Set;
const Area = style.Area;
const Alloc = std.mem.Allocator;
const Pond = @This();

pub const Press = union(enum) {
    /// Whether the mouse builds or plays.
    play: bool,
    /// Back to one of the patches that this one is in.
    up: u8,
    wrap,
    /// Cords from one chosen box to the next.
    join,
    /// The chosen boxes in one line.
    tidy,
    /// The patch: `find` says what lies there.
    sheet,
    shelf: objects.Shelf,
    /// One of `objects`, or a patch that is a file of its own.
    object: u16,
    part: u16,
    look_for,
    forget,
    field: Drawing.Field,
    /// One of the words that are offered while somebody writes.
    offer: u8,
};
pub const What = union(enum) { object: u16, part: u16 };
pub const Grip = union(enum) {
    /// Everything that is chosen.
    boxes: struct { x: i32, y: i32, dx: i32 = 0, dy: i32 = 0, moved: bool = false },
    /// A frame around what is to be chosen, on the sheet.
    band: struct { x: i32, y: i32, to_x: i32, to_y: i32 },
    wire: struct { from: ?Port = null, to: ?Port = null, was: ?Cord = null, x: i32, y: i32, moved: bool = false },
    new: struct { what: What, x: i32, y: i32, moved: bool = false },
    /// A stroke through cords, which cuts them.
    knife: struct { x: i32, y: i32, to_x: i32, to_y: i32 },
    /// A number box that is dragged, and where it began.
    number: struct { box: u32, value: f32, y: i32, moved: bool = false },
};
/// What lies below the mouse.
pub const Found = union(enum) { none, box: u32, out: Port, in: Port, cord: usize };
/// Where one writes: into a box, or a new one. A new one can have a cord waiting for it,
/// or a cord that it is to stand in.
const Writing = struct { box: ?u32 = null, kind: Drawing.Kind = .object, x: i32 = 0, y: i32 = 0, from: ?Port = null, to: ?Port = null, splice: ?Cord = null };
/// How a box looks.
pub const Node = struct {
    w: i32,
    h: i32,
    lines: []const []const u8 = &.{},
    control: ?Drawing.Control = null,
    /// The patch behind it, if it shows some of it.
    face: ?*const Canvas = null,
    /// A double click goes in there.
    opens: bool = false,
};
const Value = struct { known: bool = false, value: f32 = 0, len: u8 = 0, bytes: [40]u8 = undefined, lit: u64 = 0 };

const deepest = 12;
const head_h = 28;
const bench_h = 62;
const letter = 6;
const line_h = 13;
const port_w = 8;
const box_h = line_h + 6;
/// A light goes out after so long.
const glow = 120 * std.time.ns_per_ms;

/// What is open: the version of the patch, and the way to the one inside of it.
version: u32 = 0,
machine: ?*const Machine = null,
module_id: u32 = 0,
way: [deepest]u16 = undefined,
deep: usize = 0,
names: [deepest + 1]Label = undefined,
/// The file that it is in, and whether others use it as well.
file: [500]u8 = undefined,
file_len: usize = 0,
shared: bool = false,
drawing: ?Drawing = null,
/// Patches that are only looked at for their size.
faces: std.ArrayList(Drawing) = .empty,
canvas: ?*Canvas = null,
trouble: []const u8 = "",
/// Belongs to what is shown now.
arena: ?std.heap.ArenaAllocator = null,
nodes: []Node = &.{},
seen: []Machine.Seen = &.{},
serial: u32 = 0,
values: [Machine.most_eyes]Value = @splat(.{}),
chosen: Set = .{},
cord: ?Cord = null,
play: bool = false,
pan_x: i32 = 0,
pan_y: i32 = 0,
script: Script = .{},
writing: ?Writing = null,
pick: usize = 0,
field: Drawing.Field = .name,
/// What to look for on the shelf, and whether somebody writes that.
words: Label = .{},
wants_words: bool = false,
closed: std.enums.EnumSet(objects.Shelf) = .empty,
clip: std.ArrayList(u8) = .empty,
said: [240]u8 = undefined,
/// The words that are offered with a name from the patch in them.
named: [most_offers][64]u8 = undefined,

pub fn deinit(l: *Pond, alloc: Alloc) void {
    l.close(alloc);
    l.faces.deinit(alloc);
    l.script.deinit(alloc);
    l.clip.deinit(alloc);
}
pub fn reset(l: *Pond, alloc: Alloc) void {
    l.close(alloc);
    l.module_id = 0;
    l.deep = 0;
}
fn close(l: *Pond, alloc: Alloc) void {
    if (l.drawing) |*d| d.deinit();
    l.drawing = null;
    for (l.faces.items) |*d| d.deinit();
    l.faces.clearRetainingCapacity();
    if (l.arena) |*a| a.deinit();
    l.arena = null;
    l.canvas = null;
    l.nodes = &.{};
    alloc.free(l.seen);
    l.seen = &.{};
    l.machine = null;
}
/// The module, if it is a patch.
pub fn module(ui: *const Ui, s: *const Session) ?*Module {
    if (!Pd.possible) return null;
    const m = s.patch.find(ui.lab.id) orelse return null;
    return if (isPatch(m)) m else null;
}
pub fn isPatch(m: *const Module) bool {
    return Pd.possible and m.state == .plugin and m.state.plugin.core != null and m.state.plugin.core.? == .pd;
}
fn pdOf(m: *const Module) *Pd {
    return m.state.plugin.core.?.pd;
}
fn nano() u64 {
    return @intFromFloat(@as(f64, @floatFromInt(Midi.now())) / Midi.second() * 1e9);
}

// What is shown.

/// Nobody looks at it now.
pub fn leave(ui: *Ui, s: *Session) void {
    const m = module(ui, s) orelse return;
    const pd = pdOf(m);
    pd.latest().looked.store(false, .monotonic);
    pd.latest().away();
    // The next look begins anew.
    ui.lab.pond.machine = null;
}
/// Follows the patch, whoever has changed it.
pub fn sync(ui: *Ui, s: *const Session) void {
    follow(ui, s) catch |e| ui.say(e);
}
fn follow(ui: *Ui, s: *const Session) !void {
    const l = &ui.lab.pond;
    const alloc = s.engine.alloc;
    const m = module(ui, s) orelse return l.close(alloc);
    const pd = pdOf(m);
    if (l.module_id == m.id and l.version == pd.version and l.machine == @as(?*const Machine, pd.latest())) return;
    if (l.module_id != m.id) {
        l.deep = 0;
        l.chosen = .{};
        l.cord = null;
        l.pan_x = 0;
        l.pan_y = 0;
        l.writing = null;
        l.play = false;
        l.values = @splat(.{});
    }
    l.module_id = m.id;
    try l.open(alloc, pd);
}
/// Reads the patch that the way leads to, and asks the one that runs what it is made of.
fn open(l: *Pond, alloc: Alloc, pd: *Pd) !void {
    // As long as the same one runs, its boxes are the same ones.
    const known = l.machine == @as(?*const Machine, pd.latest());
    const before = l.seen;
    if (known) l.seen = &.{};
    l.close(alloc);
    if (known) l.seen = before;
    l.version = pd.version;
    l.machine = pd.latest();
    l.trouble = "";
    l.shared = false;
    l.arena = .init(alloc);
    const a = l.arena.?.allocator();
    const first = pd.package.files.items[0];
    l.names[0] = .from(std.fs.path.stem(first.name));
    l.setFile(first.name);
    l.drawing = Drawing.read(alloc, first.data) catch |e| return l.refuse(e);
    var c = l.drawing.?.root;
    for (0..l.deep) |k| {
        const i = l.way[k];
        const b = if (i < c.boxes.items.len) &c.boxes.items[i] else null;
        if (b) |x| if (x.inside) |inner| {
            l.names[k + 1] = .from(try nameIn(a, x));
            c = inner;
            continue;
        };
        const f = if (b) |x| fileOf(pd, x) else null;
        if (f) |x| if (Drawing.read(alloc, x.data)) |d| {
            l.names[k + 1] = .from(std.fs.path.stem(x.name));
            l.setFile(x.name);
            l.shared = true;
            // The names above are copies.
            l.drawing.?.deinit();
            l.drawing = d;
            c = l.drawing.?.root;
            continue;
        } else |e| if (e == error.OutOfMemory) return error.OutOfMemory;
        // It is not there any more.
        l.deep = k;
        l.chosen = .{};
        break;
    }
    l.canvas = c;
    if (!known or l.seen.len != c.boxes.items.len) {
        const machine = pd.latest();
        const all = machine.look(alloc, l.way[0..l.deep]) catch |e| if (e == error.OutOfMemory) return error.OutOfMemory else try alloc.alloc(Machine.Seen, 0);
        alloc.free(l.seen);
        l.seen = &.{};
        // A patch can build itself while it runs. Then nobody knows which box is which.
        if (all.len == c.boxes.items.len) l.seen = all else alloc.free(all);
        l.serial = machine.serial();
        machine.looked.store(true, .monotonic);
    }
    l.nodes = try a.alloc(Node, c.boxes.items.len);
    for (l.nodes, c.boxes.items, 0..) |*n, *b, i| {
        n.* = try l.shape(alloc, pd, b);
        // So that no two dots lie on each other.
        const s = l.portsOf(@intCast(i));
        n.w = @max(n.w, port_w + 4 * @as(i32, @intCast(@min(64, @max(s[0], s[1])))));
        if (n.control == null and n.face == null and b.kind != .comment) n.w = @max(n.w, 24);
    }
    for (c.boxes.items.len..Drawing.most_boxes) |i| l.chosen.put(i, false);
    if (l.cord) |x| for (c.cords.items) |y| {
        if (x.same(y)) break;
    } else {
        l.cord = null;
    };
}
fn refuse(l: *Pond, e: Drawing.Error) !void {
    l.deep = 0;
    l.trouble = switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.TooOld => "This patch was written by a very old version. Open it in Pure Data and save it once.",
        error.TooLarge => "This patch has too many boxes for the page. IN PD opens it in Pure Data.",
        error.NotAPatch => "This patch cannot be drawn. IN PD opens it in Pure Data.",
    };
}
fn setFile(l: *Pond, name: []const u8) void {
    l.file_len = @min(name.len, l.file.len);
    @memcpy(l.file[0..l.file_len], name[0..l.file_len]);
}
fn nameIn(a: Alloc, b: *const Box) ![]const u8 {
    const all = try Drawing.shown(a, b);
    return if (std.mem.startsWith(u8, all, "pd ")) all[3..] else all;
}
/// The patch in the song that a box is one of.
fn fileOf(pd: *const Pd, b: *const Box) ?*const Pd.Package.File {
    if (b.kind != .object) return null;
    var it = Drawing.Words{ .text = Drawing.said(b).raw };
    var name = it.next() orelse return null;
    if (std.mem.eql(u8, name, "clone")) {
        // Its flags have a number behind them, or none.
        name = while (it.next()) |x| {
            if (x[0] != '-' and !std.ascii.isDigit(x[0])) break x;
        } else return null;
    }
    var buf: [500]u8 = undefined;
    return pd.package.find(std.fmt.bufPrint(&buf, "{s}.pd", .{name}) catch return null);
}
fn number(b: *const Box, f: Drawing.Field) f32 {
    return Drawing.numberOf(Drawing.get(b, f) orelse return 0);
}
fn sizeOf(b: *const Box, f: Drawing.Field, low: f32, high: f32) i32 {
    return @trunc(std.math.clamp(number(b, f), low, high));
}
/// The size of what is no text.
fn measured(b: *const Box) ?Node {
    switch (b.kind) {
        .array, .scalar => return .{ .w = 0, .h = 0 },
        .number, .symbol, .list => {
            const wide = sizeOf(b, .wide, 0, 200);
            return .{ .w = (if (wide == 0) 6 else @max(2, wide)) * letter + 10, .h = box_h };
        },
        else => {},
    }
    if (Drawing.control(b)) |k| {
        const w = sizeOf(b, .wide, 0, 4000);
        const h = sizeOf(b, .tall, 0, 4000);
        const cell = @max(8, if (w == 0) 15 else w);
        const n = std.math.clamp(sizeOf(b, .steps, 0, 256), 1, 256);
        return .{ .control = k, .w = switch (k) {
            .hsl => @max(16, if (w == 0) 128 else w) + 6,
            .vsl => @max(8, if (w == 0) 15 else w),
            .nbx => @max(2, @min(60, if (w == 0) 5 else w)) * 7 + 14,
            .bng, .tgl => cell,
            .hradio => cell * n,
            .vradio => cell,
            .cnv => @max(4, w),
            .vu => @max(8, if (w == 0) 15 else w),
        }, .h = switch (k) {
            .hsl => @max(8, if (h == 0) 15 else h),
            .vsl => @max(16, if (h == 0) 128 else h) + 5,
            .nbx => @max(12, if (h == 0) 14 else h),
            .bng, .tgl, .hradio => cell,
            .vradio => cell * n,
            .cnv => @max(4, h),
            .vu => @max(16, if (h == 0) 120 else h),
        } };
    }
    return null;
}
/// Works out how large a box is, and what is written in it.
fn shape(l: *Pond, alloc: Alloc, pd: *const Pd, b: *const Box) !Node {
    if (measured(b)) |n| return n;
    const a = l.arena.?.allocator();
    var opens = b.inside != null;
    var shows: ?*const Canvas = b.inside;
    if (fileOf(pd, b)) |f| {
        opens = true;
        // Only one that shows something of itself is worth to be read.
        if (std.mem.find(u8, f.data, "#X coords ") != null and !std.mem.eql(u8, Drawing.nameOf(b), "clone")) if (Drawing.read(alloc, f.data)) |d| {
            var own = d;
            errdefer own.deinit();
            try l.faces.append(alloc, own);
            shows = l.faces.items[l.faces.items.len - 1].root;
        } else |e| if (e == error.OutOfMemory) return error.OutOfMemory;
    }
    if (shows) |c| if (c.face()) |f| return .{ .w = @min(f.w, 4000), .h = @min(f.h, 4000), .face = c, .opens = opens, .lines = if (f.named and b.kind != .graph) try a.dupe([]const u8, &.{try Drawing.shown(a, b)}) else &.{} };
    const text = if (b.kind == .graph) "graph" else try Drawing.shown(a, b);
    const wide = Drawing.said(b).wide orelse 60;
    const lines = try wrap(a, text, wide);
    var most: usize = if (Drawing.said(b).wide != null and lines.len < 2) wide else 1;
    for (lines) |x| most = @max(most, std.unicode.utf8CountCodepoints(x) catch x.len);
    return .{ .w = @as(i32, @intCast(most)) * letter + (if (b.kind == .message) @as(i32, 14) else 8), .h = @as(i32, @intCast(@max(1, lines.len))) * line_h + 6, .lines = lines, .opens = opens };
}
/// A long text on several lines, cut between its words.
fn wrap(a: Alloc, text: []const u8, wide: usize) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |whole| {
        var rest = whole;
        while (out.items.len < 200) {
            const now = style.fit(rest, @max(1, wide));
            if (now.len == rest.len) break;
            // The space itself belongs to neither.
            const cut = if (rest[now.len] == ' ') now.len else std.mem.findScalarLast(u8, now, ' ') orelse now.len;
            const end = if (cut == 0) now.len else cut;
            try out.append(a, rest[0..end]);
            rest = std.mem.trimStart(u8, rest[end..], " ");
        }
        try out.append(a, rest);
    }
    return out.toOwnedSlice(a);
}
/// How many inlets and outlets a box has. If nobody knows, as many as there are cords.
fn portsOf(l: *const Pond, i: u32) [2]usize {
    var n = [2]usize{ 0, 0 };
    if (i < l.seen.len) {
        n = .{ l.seen[i].ins, l.seen[i].outs };
        if (!l.seen[i].missing) return n;
    }
    for (l.canvas.?.cords.items) |x| {
        if (x.to.box == i) n[0] = @max(n[0], @as(usize, x.to.index) + 1);
        if (x.from.box == i) n[1] = @max(n[1], @as(usize, x.from.index) + 1);
    }
    return n;
}
fn loud(l: *const Pond, p: Port, out: bool) bool {
    if (p.box >= l.seen.len or p.index >= 32) return false;
    const s = &l.seen[p.box];
    return (if (out) s.loud_outs else s.loud_ins) >> @intCast(p.index) & 1 != 0;
}
/// The middle of a dot, on the sheet.
fn portAt(l: *const Pond, p: Port, out: bool) [2]i32 {
    if (p.box >= l.nodes.len) return .{ 0, 0 };
    const b = &l.canvas.?.boxes.items[p.box];
    const n = &l.nodes[p.box];
    const many: i32 = @intCast(l.portsOf(p.box)[@intFromBool(out)]);
    const room = n.w - port_w;
    return .{ b.x + port_w / 2 + if (many > 1) @divTrunc(room * p.index, many - 1) else 0, b.y + if (out) n.h else 0 };
}

const Parts = struct { head: Area, sheet: Area, bench: Area };
fn parts(ui: *const Ui) Parts {
    const a = ui.areas().main;
    return .{
        .head = .{ .x = a.x, .y = a.y, .w = a.w, .h = head_h },
        .sheet = .{ .x = a.x, .y = a.y + head_h, .w = a.w, .h = a.h - head_h - bench_h },
        .bench = .{ .x = a.x, .y = a.y + a.h - bench_h, .w = a.w, .h = bench_h },
    };
}
fn onSheet(ui: *const Ui, x: i32, y: i32) [2]i32 {
    const a = parts(ui).sheet;
    return .{ x - a.x + ui.lab.pond.pan_x, y - a.y + ui.lab.pond.pan_y };
}
/// Where a place on the sheet is in the window.
pub fn inWindow(ui: *const Ui, x: i32, y: i32) [2]i32 {
    const a = parts(ui).sheet;
    return .{ x + a.x - ui.lab.pond.pan_x, y + a.y - ui.lab.pond.pan_y };
}
/// The place of a dot in the window.
pub fn dot(ui: *const Ui, p: Port, out: bool) [2]i32 {
    const at = ui.lab.pond.portAt(p, out);
    return inWindow(ui, at[0], at[1]);
}
/// What lies at a place of the sheet. Dots lie on top, and cords below everything.
fn find(l: *const Pond, x: i32, y: i32) Found {
    const c = l.canvas orelse return .none;
    var near: i32 = 8;
    var best: Found = .none;
    for (l.nodes, 0..) |*n, i| {
        const b = &c.boxes.items[i];
        if (x < b.x - 6 or x > b.x + n.w + 6 or y < b.y - 6 or y > b.y + n.h + 6) continue;
        const many = l.portsOf(@intCast(i));
        for ([_]bool{ false, true }) |out| for (0..many[@intFromBool(out)]) |k| {
            const p = Port{ .box = @intCast(i), .index = @intCast(k) };
            const at = l.portAt(p, out);
            // Half of a small box stays for the box itself.
            const down = if (out) at[1] - y else y - at[1];
            if (down < -5 or down > 4) continue;
            const far: i32 = @intCast(@abs(x - at[0]));
            if (far >= near) continue;
            near = far;
            best = if (out) .{ .out = p } else .{ .in = p };
        };
    }
    if (best != .none) return best;
    var i = l.nodes.len;
    while (i > 0) {
        i -= 1;
        const b = &c.boxes.items[i];
        if (Drawing.places(b.kind) and (Area{ .x = b.x, .y = b.y, .w = l.nodes[i].w, .h = l.nodes[i].h }).has(x, y)) {
            // A plate is only held at its corner, for it is there to lie below others.
            if (l.nodes[i].control == .cnv and (x > b.x + 15 or y > b.y + 15)) continue;
            return .{ .box = @intCast(i) };
        }
    }
    var close_: f32 = 5;
    for (c.cords.items, 0..) |w, k| {
        if (w.from.box >= l.nodes.len or w.to.box >= l.nodes.len) continue;
        const d = distance(l.portAt(w.from, true), l.portAt(w.to, false), x, y);
        if (d >= close_) continue;
        close_ = d;
        best = .{ .cord = k };
    }
    return best;
}
fn distance(a: [2]i32, b: [2]i32, x: i32, y: i32) f32 {
    const f = struct {
        fn f(v: i32) f32 {
            return @floatFromInt(v);
        }
    }.f;
    const d = [2]f32{ f(b[0] - a[0]), f(b[1] - a[1]) };
    const p = [2]f32{ f(x - a[0]), f(y - a[1]) };
    const t = std.math.clamp((p[0] * d[0] + p[1] * d[1]) / @max(1, d[0] * d[0] + d[1] * d[1]), 0, 1);
    return @sqrt((p[0] - t * d[0]) * (p[0] - t * d[0]) + (p[1] - t * d[1]) * (p[1] - t * d[1]));
}
fn limit(ui: *Ui) void {
    const l = &ui.lab.pond;
    const a = parts(ui).sheet;
    var low = [2]i32{ 0, 0 };
    var high = [2]i32{ 0, 0 };
    if (l.canvas) |c| for (l.nodes, c.boxes.items) |*n, *b| {
        if (!Drawing.places(b.kind)) continue;
        low = .{ @min(low[0], b.x - 20), @min(low[1], b.y - 20) };
        high = .{ @max(high[0], b.x + n.w + 120), @max(high[1], b.y + n.h + 120) };
    };
    // The place where it begins is always one to look at.
    l.pan_x = std.math.clamp(l.pan_x, low[0], @max(0, high[0] - a.w));
    l.pan_y = std.math.clamp(l.pan_y, low[1], @max(0, high[1] - a.h));
}

// Changes.

/// What the patch that plays has to do about a change.
const Turn = union(enum) {
    /// Nothing. It only looks different.
    looks,
    cord: struct { cord: Cord, on: bool },
    anew,
};
/// Writes what was drawn into the song. If the patch cannot run like that, everything
/// stays as it was.
fn commit(ui: *Ui, s: *Session, how: Turn) bool {
    const l = &ui.lab.pond;
    const m = module(ui, s) orelse return false;
    const pd = pdOf(m);
    const alloc = s.engine.alloc;
    const text = l.drawing.?.write(alloc) catch |e| {
        ui.say(e);
        return false;
    };
    defer alloc.free(text);
    var name: [500]u8 = undefined;
    const file = style.print(&name, "{s}", .{l.file[0..l.file_len]});
    const follows = pd.linked;
    var anew = how == .anew;
    if (how == .cord) {
        const x = &how.cord;
        // Only what is in sight, and only if it is there once.
        const machine = pd.latest();
        const ready = !l.shared and l.seen.len > 0 and l.seen.len <= Machine.most_eyes and machine.serial() == l.serial and @max(x.cord.from.box, x.cord.to.box) < l.seen.len;
        anew = !ready or !machine.deeds.push(.{ .serial = l.serial, .what = .{ .cord = .{ .on = x.on, .from = @intCast(x.cord.from.box), .out = x.cord.from.index, .to = @intCast(x.cord.to.box), .in = x.cord.to.index } } });
    }
    if (pd.rewrite(file, text, anew)) |_| {
        if (follows) ui.status = "The song has a patch of its own now, and the file stays as it is.";
    } else |e| {
        l.version = pd.version -% 1;
        sync(ui, s);
        if (e == error.OutOfMemory) ui.say(e) else ui.status = "Pure Data cannot run this, so the patch from before goes on.";
        return false;
    }
    // A cord is drawn already.
    if (how == .cord and !anew) l.version = pd.version else sync(ui, s);
    return true;
}
/// After a change that failed halfway.
fn undone(ui: *Ui, s: *Session, e: anyerror) void {
    ui.lab.pond.machine = null;
    sync(ui, s);
    if (e == error.NotAPatch) {
        ui.status = "This is nothing that a patch can take.";
    } else ui.say(e);
}
/// Whether the order of the inlets or of the knobs may have changed.
fn matters(l: *const Pond, chosen: *const Set) bool {
    for (l.canvas.?.boxes.items, 0..) |*b, i| if (chosen.has(i)) {
        const name = std.mem.trimEnd(u8, Drawing.nameOf(b), "~");
        if (b.kind == .object and (std.mem.eql(u8, name, "inlet") or std.mem.eql(u8, name, "outlet"))) return true;
        // Those without a name are counted from the top.
        if (i < l.seen.len and l.seen[i].knob != null) {
            for ([_]Drawing.Field{ .name, .send, .receive }) |f| {
                if (Drawing.get(b, f)) |x| if (x.len > 0) break;
            } else return true;
        }
    };
    return false;
}
fn shift(ui: *Ui, s: *Session, dx: i32, dy: i32) void {
    const l = &ui.lab.pond;
    if (dx == 0 and dy == 0 or l.chosen.count() == 0) return;
    const some = l.chosen;
    const all = l.matters(&some);
    l.drawing.?.move(l.canvas.?, &some, dx, dy) catch |e| return undone(ui, s, e);
    _ = commit(ui, s, if (all) .anew else .looks);
}
fn choose(l: *Pond, i: usize) void {
    l.chosen = .{};
    l.chosen.put(i, true);
    l.cord = null;
}
fn only(l: *const Pond) ?u32 {
    return if (l.chosen.count() == 1) @intCast(l.chosen.first().?) else null;
}
/// A new box at a place of the sheet, and a cord to it from the one that is chosen, if
/// that is wanted.
fn put(ui: *Ui, s: *Session, kind: Drawing.Kind, words: []const u8, x: i32, y: i32, from: ?u32) ?u32 {
    const l = &ui.lab.pond;
    const c = l.canvas orelse return null;
    const i = l.drawing.?.add(c, kind, words, x, y) catch |e| {
        undone(ui, s, e);
        return null;
    };
    if (!commit(ui, s, .anew)) return null;
    l.choose(i);
    const above = from orelse return i;
    if (l.portsOf(above)[1] == 0 or l.portsOf(i)[0] == 0) return i;
    const cord = Cord{ .from = .{ .box = above, .index = 0 }, .to = .{ .box = i, .index = 0 } };
    if (l.loud(cord.from, true) and !l.loud(cord.to, false)) return i;
    _ = plug(ui, s, cord);
    return i;
}
fn plug(ui: *Ui, s: *Session, cord: Cord) bool {
    const l = &ui.lab.pond;
    if (cord.from.box == cord.to.box) return false;
    if (l.loud(cord.from, true) and !l.loud(cord.to, false) and !(cord.to.box < l.seen.len and l.seen[cord.to.box].missing)) {
        ui.status = "This inlet takes messages, and a sound comes out there. snapshot~ makes a number out of a sound.";
        return false;
    }
    const new = l.drawing.?.connect(l.canvas.?, cord) catch |e| {
        undone(ui, s, e);
        return false;
    };
    if (!new) return false;
    if (!commit(ui, s, .{ .cord = .{ .cord = cord, .on = true } })) return false;
    l.chosen = .{};
    l.cord = cord;
    return true;
}
fn unplug(ui: *Ui, s: *Session, cord: Cord) bool {
    const l = &ui.lab.pond;
    if (!Drawing.disconnect(l.canvas.?, cord)) return false;
    l.cord = null;
    return commit(ui, s, .{ .cord = .{ .cord = cord, .on = false } });
}
/// The cord that runs close by a place of the sheet, leaving out those of one box.
fn cordAt(l: *const Pond, x: i32, y: i32, but: ?u32) ?Cord {
    const c = l.canvas orelse return null;
    var close_: f32 = 7;
    var best: ?Cord = null;
    for (c.cords.items) |w| {
        if (w.from.box >= l.nodes.len or w.to.box >= l.nodes.len) continue;
        if (but != null and (w.from.box == but.? or w.to.box == but.?)) continue;
        const d = distance(l.portAt(w.from, true), l.portAt(w.to, false), x, y);
        if (d >= close_) continue;
        close_ = d;
        best = w;
    }
    return best;
}
fn lonely(l: *const Pond, i: u32) bool {
    for (l.canvas.?.cords.items) |w| if (w.from.box == i or w.to.box == i) return false;
    return true;
}
/// Whether what comes out of the one can go into the other.
fn fits(l: *const Pond, from: Port, to: Port) bool {
    if (to.box < l.seen.len and l.seen[to.box].missing) return true;
    return !l.loud(from, true) or l.loud(to, false);
}
/// Puts a box into a cord: the sound or the messages go through it now.
fn splice(ui: *Ui, s: *Session, i: u32, cord: Cord) bool {
    const l = &ui.lab.pond;
    const many = l.portsOf(i);
    if (many[0] == 0 or many[1] == 0 or cord.from.box == i or cord.to.box == i) {
        ui.status = "A box needs an inlet and an outlet to stand in a cord.";
        return false;
    }
    const into = Port{ .box = i, .index = 0 };
    const out = Port{ .box = i, .index = 0 };
    if (!l.fits(cord.from, into) or !l.fits(out, cord.to)) {
        ui.status = "It does not fit into this cord: a sound would end at an inlet for messages.";
        return false;
    }
    const c = l.canvas.?;
    if (!Drawing.disconnect(c, cord)) return false;
    for ([_]Cord{ .{ .from = cord.from, .to = into }, .{ .from = out, .to = cord.to } }) |x| _ = l.drawing.?.connect(c, x) catch |e| {
        undone(ui, s, e);
        return false;
    };
    if (!commit(ui, s, .anew)) return false;
    l.choose(i);
    return true;
}
/// The chosen boxes from the top to the bottom, and among equals from the left.
fn inOrder(l: *const Pond, out: []u32) []u32 {
    var n: usize = 0;
    for (l.canvas.?.boxes.items, 0..) |*b, i| if (n < out.len and l.chosen.has(i) and Drawing.places(b.kind)) {
        out[n] = @intCast(i);
        n += 1;
    };
    std.mem.sort(u32, out[0..n], l.canvas.?, struct {
        fn f(c: *const Canvas, a: u32, b: u32) bool {
            const x = &c.boxes.items[a];
            const y = &c.boxes.items[b];
            return if (x.y != y.y) x.y < y.y else x.x < y.x;
        }
    }.f);
    return out[0..n];
}
const most_lined = 128;
/// A cord from each chosen box to the next one. A sound that reaches dac~ goes to both
/// sides.
fn join(ui: *Ui, s: *Session) void {
    const l = &ui.lab.pond;
    if (l.canvas == null or l.chosen.count() < 2) {
        ui.status = "Choose two boxes or more, and they get cords from the top one down.";
        return;
    }
    var room: [most_lined]u32 = undefined;
    const list = l.inOrder(&room);
    var new: usize = 0;
    for (list[0..list.len -| 1], list[1..]) |a, b| {
        const from = Port{ .box = a, .index = 0 };
        const to = Port{ .box = b, .index = 0 };
        if (l.portsOf(a)[1] == 0 or l.portsOf(b)[0] == 0 or !l.fits(from, to)) continue;
        const sides: u16 = if (l.portsOf(a)[1] == 1 and l.portsOf(b)[0] > 1 and std.mem.eql(u8, Drawing.nameOf(&l.canvas.?.boxes.items[b]), "dac~")) 2 else 1;
        for (0..sides) |k| {
            const is_new = l.drawing.?.connect(l.canvas.?, .{ .from = from, .to = .{ .box = b, .index = @intCast(k) } }) catch |e| return undone(ui, s, e);
            new += @intFromBool(is_new);
        }
    }
    if (new == 0) {
        ui.status = "There is no cord to add between these.";
        return;
    }
    const some = l.chosen;
    if (commit(ui, s, .anew)) l.chosen = some;
}
/// The chosen boxes in one column, or in one row if they lie side by side.
fn tidy(ui: *Ui, s: *Session) void {
    const l = &ui.lab.pond;
    if (l.canvas == null or l.chosen.count() < 2) {
        ui.status = "Choose two boxes or more, and they go into one line.";
        return;
    }
    const c = l.canvas.?;
    var room: [most_lined]u32 = undefined;
    const list = l.inOrder(&room);
    var low = [2]i32{ 30000, 30000 };
    var high = [2]i32{ -30000, -30000 };
    for (list) |i| {
        const b = &c.boxes.items[i];
        low = .{ @min(low[0], b.x), @min(low[1], b.y) };
        high = .{ @max(high[0], b.x), @max(high[1], b.y) };
    }
    const column = high[1] - low[1] >= high[0] - low[0];
    if (!column) std.mem.sort(u32, list, c, struct {
        fn f(x: *const Canvas, a: u32, b: u32) bool {
            return x.boxes.items[a].x < x.boxes.items[b].x;
        }
    }.f);
    const some = l.chosen;
    const all = l.matters(&some);
    var at = low;
    for (list) |i| {
        var one = Set{};
        one.put(i, true);
        const b = &c.boxes.items[i];
        // In a row they stand apart by their widths, in a column by their heights.
        const x = at[0];
        const y = at[1];
        l.drawing.?.move(c, &one, x - b.x, y - b.y) catch |e| return undone(ui, s, e);
        if (column) at[1] += l.nodes[i].h + 14 else at[0] += l.nodes[i].w + 16;
    }
    _ = commit(ui, s, if (all) .anew else .looks);
}
/// Every cord that a stroke crosses goes.
fn slice(ui: *Ui, s: *Session, a: [2]i32, b: [2]i32) void {
    const l = &ui.lab.pond;
    const c = l.canvas orelse return;
    var hit: [64]Cord = undefined;
    var n: usize = 0;
    for (c.cords.items) |w| {
        if (n == hit.len or w.from.box >= l.nodes.len or w.to.box >= l.nodes.len) continue;
        if (!crosses(a, b, l.portAt(w.from, true), l.portAt(w.to, false))) continue;
        hit[n] = w;
        n += 1;
    }
    for (hit[0..n]) |w| if (!unplug(ui, s, w)) return;
    if (n > 0) ui.status = style.print(&l.said, "{d} cord{s} cut.", .{ n, if (n == 1) "" else "s" });
}
fn crosses(a: [2]i32, b: [2]i32, c: [2]i32, d: [2]i32) bool {
    const side = struct {
        fn f(p: [2]i32, q: [2]i32, r: [2]i32) i64 {
            return @as(i64, q[0] - p[0]) * (r[1] - p[1]) - @as(i64, q[1] - p[1]) * (r[0] - p[0]);
        }
    }.f;
    const s1 = side(a, b, c);
    const s2 = side(a, b, d);
    const s3 = side(c, d, a);
    const s4 = side(c, d, b);
    return (s1 > 0) != (s2 > 0) and (s3 > 0) != (s4 > 0);
}
fn enter(ui: *Ui, s: *Session, i: u32) void {
    const l = &ui.lab.pond;
    if (l.deep == deepest or i > 0xffff) return;
    l.way[l.deep] = @intCast(i);
    l.deep += 1;
    settle(ui, s);
}
fn settle(ui: *Ui, s: *Session) void {
    const l = &ui.lab.pond;
    l.machine = null;
    l.chosen = .{};
    l.cord = null;
    l.pan_x = 0;
    l.pan_y = 0;
    l.values = @splat(.{});
    sync(ui, s);
    if (l.shared) ui.status = "This is a file of its own. A change is one for everything that uses it.";
}
fn explain(ui: *Ui, i: u32) void {
    const l = &ui.lab.pond;
    const b = &l.canvas.?.boxes.items[i];
    if (i < l.seen.len and l.seen[i].missing) {
        ui.status = style.print(&l.said, "Pure Data does not know \"{s}\". Externals cannot be loaded.", .{style.fit(Drawing.nameOf(b), 60)});
        return;
    }
    if (l.nodes[i].opens) {
        ui.status = "A patch inside of this one. A double click opens it, and Return writes its name.";
        return;
    }
    if (b.kind == .object) if (objects.find(Drawing.nameOf(b))) |o| {
        ui.status = style.print(&l.said, "{s}: {s}", .{ o.name, o.what });
    };
}

// Writing into a box.

fn write(ui: *Ui, s: *Session, w: Writing) void {
    const l = &ui.lab.pond;
    const alloc = s.engine.alloc;
    const now = if (w.box) |i| Drawing.shown(alloc, &l.canvas.?.boxes.items[i]) catch |e| return ui.say(e) else alloc.alloc(u8, 0) catch unreachable;
    defer alloc.free(now);
    l.script.open(alloc, now) catch |e| return ui.say(e);
    l.script.all();
    l.writing = w;
    l.pick = 0;
    ui.typing = .code;
    ui.focus = .lab;
}
/// What was written becomes the box. True if nothing stands in the way.
pub fn flush(ui: *Ui, s: *Session) bool {
    const l = &ui.lab.pond;
    if (l.wants_words) {
        l.wants_words = false;
        return true;
    }
    const w = l.writing orelse return true;
    l.writing = null;
    if (module(ui, s) == null or l.canvas == null) return true;
    const c = l.canvas.?;
    const text = std.mem.trim(u8, l.script.text.items, " \n");
    const i = w.box orelse {
        if (text.len == 0) return true;
        const x = meant(text, w.kind);
        const new = put(ui, s, x.kind, x.text, w.x, w.y, null) orelse return true;
        // What waited for it.
        if (w.splice) |cord| _ = splice(ui, s, new, cord);
        if (w.from) |from| if (l.portsOf(new)[0] > 0) {
            var to = Port{ .box = new, .index = 0 };
            // A sound looks for the first inlet that takes one.
            while (!l.fits(from, to) and to.index + 1 < l.portsOf(new)[0]) to.index += 1;
            if (plug(ui, s, .{ .from = from, .to = to })) l.choose(new);
        };
        if (w.to) |to| if (l.portsOf(new)[1] > 0) {
            if (plug(ui, s, .{ .from = .{ .box = new, .index = 0 }, .to = to })) l.choose(new);
        };
        return true;
    };
    if (i >= c.boxes.items.len) return true;
    const b = &c.boxes.items[i];
    const now = Drawing.shown(s.engine.alloc, b) catch |e| {
        ui.say(e);
        return true;
    };
    defer s.engine.alloc.free(now);
    if (std.mem.eql(u8, text, now)) return true;
    if (text.len == 0) {
        l.choose(i);
        _ = command(ui, s, .delete);
        return true;
    }
    const looks = b.kind == .comment;
    l.drawing.?.retype(c, i, if (b.kind == .object) meant(text, .object).text else text) catch |e| {
        undone(ui, s, e);
        return true;
    };
    if (!commit(ui, s, if (looks) .looks else .anew)) return true;
    if (l.trim(i)) _ = commit(ui, s, .looks);
    l.choose(i);
    explain(ui, i);
    return true;
}
/// Takes away the cords of a box that lead to inlets and outlets that it has not. True
/// if there were any.
fn trim(l: *Pond, i: u32) bool {
    if (i >= l.seen.len or l.seen[i].missing) return false;
    const many = l.portsOf(i);
    const c = l.canvas.?;
    var n: usize = 0;
    for (c.cords.items) |x| {
        if (x.to.box == i and x.to.index >= many[0] or x.from.box == i and x.from.index >= many[1]) continue;
        c.cords.items[n] = x;
        n += 1;
    }
    defer c.cords.items.len = n;
    return n != c.cords.items.len;
}
/// What somebody means with what was typed into a new box. A control alone gets
/// everything that it needs.
fn meant(text: []const u8, kind: Drawing.Kind) struct { kind: Drawing.Kind, text: []const u8 } {
    if (kind != .object) return .{ .kind = kind, .text = text };
    if (Drawing.usual(text)) |x| return .{ .kind = .object, .text = x };
    const end = std.mem.findScalar(u8, text, ' ') orelse text.len;
    const first = std.meta.stringToEnum(enum { msg, message, number, floatatom, symbolatom, listbox, comment }, text[0..end]) orelse return .{ .kind = .object, .text = text };
    const rest = std.mem.trimStart(u8, text[end..], " ");
    return switch (first) {
        .msg, .message => .{ .kind = .message, .text = rest },
        .comment => .{ .kind = .comment, .text = rest },
        .number, .floatatom => .{ .kind = .number, .text = Drawing.usualAtom(.number) },
        .symbolatom => .{ .kind = .symbol, .text = Drawing.usualAtom(.symbol) },
        .listbox => .{ .kind = .list, .text = Drawing.usualAtom(.list) },
    };
}
pub const most_offers = 8;
/// What is offered for what stands in the box so far: objects that begin with it, then
/// those that have it in their name or in what is said about them. After the name of an
/// object that wants one, the names that the patch has.
fn offered(l: *Pond, pd: *const Pd, out: *[most_offers]Offer) []const Offer {
    const w = l.writing orelse return out[0..0];
    const text = l.script.text.items;
    if (w.kind != .object or text.len == 0 or l.script.at != text.len or std.mem.findScalar(u8, text, '\n') != null) return out[0..0];
    var n: usize = 0;
    if (std.mem.findScalar(u8, text, ' ')) |space| {
        for (&partners) |x| if (std.mem.eql(u8, x.name, text[0..space])) {
            if (l.drawing) |*d| l.namesIn(d.root, x, text[0..space], text[space + 1 ..], out, &n);
            break;
        };
        return out[0..n];
    }
    const add = struct {
        fn f(list: *[most_offers]Offer, count: *usize, name: []const u8, what: []const u8) void {
            if (count.* == list.len) return;
            for (list[0..count.*]) |x| if (std.mem.eql(u8, x.name, name)) return;
            list[count.*] = .{ .name = name, .what = what };
            count.* += 1;
        }
    }.f;
    for (pd.package.files.items[1..]) |f| {
        const name = std.fs.path.stem(f.name);
        if (std.mem.endsWith(u8, f.name, ".pd") and name.len > text.len and std.mem.startsWith(u8, name, text)) add(out, &n, name, "A patch of this song.");
    }
    for (&objects.all) |*o| if (o.kind == .object and o.shelf != .boxes and std.mem.startsWith(u8, o.name, text)) add(out, &n, o.name, o.what);
    // Somebody who does not know the name says what it shall do.
    if (text.len >= 3) for (&objects.all) |*o| if (o.kind == .object and o.shelf != .boxes) {
        if (std.ascii.findIgnoreCase(o.name, text) != null or std.ascii.findIgnoreCase(o.what, text) != null) add(out, &n, o.name, o.what);
    };
    // And after those, what lies on a shelf of that name.
    if (text.len >= 4) for (&objects.all) |*o| if (o.kind == .object and o.shelf != .boxes and std.ascii.findIgnoreCase(o.shelf.title(), text) != null) add(out, &n, o.name, o.what);
    return if (n == 1 and std.mem.eql(u8, out[0].name, text)) out[0..0] else out[0..n];
}
/// An object that wants a name, and the objects that give one.
const Partner = struct { name: []const u8, others: []const []const u8 = &.{}, arrays: bool = false };
const senders = [_][]const u8{ "s", "send" };
const hearers = [_][]const u8{ "r", "receive" };
const sound_senders = [_][]const u8{ "s~", "send~" };
const sound_hearers = [_][]const u8{ "r~", "receive~" };
const delays = [_][]const u8{"delwrite~"};
const partners = [_]Partner{
    .{ .name = "s", .others = &hearers },
    .{ .name = "send", .others = &hearers },
    .{ .name = "r", .others = &senders },
    .{ .name = "receive", .others = &senders },
    .{ .name = "s~", .others = &sound_hearers },
    .{ .name = "send~", .others = &sound_hearers },
    .{ .name = "r~", .others = &sound_senders },
    .{ .name = "receive~", .others = &sound_senders },
    .{ .name = "throw~", .others = &.{"catch~"} },
    .{ .name = "catch~", .others = &.{"throw~"} },
    .{ .name = "delread~", .others = &delays },
    .{ .name = "delread4~", .others = &delays },
    .{ .name = "vd~", .others = &delays },
    .{ .name = "tabread", .arrays = true },
    .{ .name = "tabread4", .arrays = true },
    .{ .name = "tabwrite", .arrays = true },
    .{ .name = "tabread~", .arrays = true },
    .{ .name = "tabread4~", .arrays = true },
    .{ .name = "tabwrite~", .arrays = true },
    .{ .name = "tabplay~", .arrays = true },
    .{ .name = "tabosc4~", .arrays = true },
    .{ .name = "tabsend~", .arrays = true },
    .{ .name = "tabreceive~", .arrays = true },
};
/// The names in a patch and the ones inside of it that could follow `first`.
fn namesIn(l: *Pond, c: *const Canvas, x: Partner, first: []const u8, so_far: []const u8, out: *[most_offers]Offer, n: *usize) void {
    for (c.boxes.items) |*b| {
        if (b.inside) |inner| l.namesIn(inner, x, first, so_far, out, n);
        var name: ?[]const u8 = null;
        if (b.kind == .array) {
            var it = Drawing.Words{ .text = b.line };
            _ = it.next();
            _ = it.next();
            if (x.arrays) name = it.next();
        } else if (b.kind == .object) {
            var it = Drawing.Words{ .text = Drawing.said(b).raw };
            const what = it.next() orelse continue;
            if (x.arrays) {
                if (std.mem.eql(u8, what, "array") and std.mem.eql(u8, it.next() orelse "", "define")) name = while (it.next()) |w| {
                    if (w[0] != '-') break w;
                } else null;
            } else for (x.others) |o| if (std.mem.eql(u8, o, what)) {
                name = it.next();
            };
        }
        const found = name orelse continue;
        // A name with a number of the patch in it cannot be completed by its letters.
        if (n.* == out.len or !std.mem.startsWith(u8, found, so_far) or found.len == so_far.len) continue;
        const whole = std.fmt.bufPrint(&l.named[n.*], "{s} {s}", .{ first, found }) catch continue;
        for (out[0..n.*]) |o| {
            if (std.mem.eql(u8, o.name, whole)) break;
        } else {
            out[n.*] = .{ .name = whole, .what = "A name that this patch has." };
            n.* += 1;
        }
    }
}
const Offer = struct { name: []const u8, what: []const u8 };
fn accept(ui: *Ui, s: *Session, i: usize) void {
    const l = &ui.lab.pond;
    var room: [most_offers]Offer = undefined;
    const list = l.offered(pdOf(module(ui, s).?), &room);
    if (i >= list.len) return;
    l.script.all();
    _ = l.script.insert(s.engine.alloc, list[i].name, .other) catch |e| return ui.say(e);
}
pub fn letterKey(ui: *Ui, s: *Session, ch: u16, mods: Ui.Mods) void {
    const l = &ui.lab.pond;
    const alloc = s.engine.alloc;
    if (l.wants_words) {
        switch (ch) {
            0x1b => {
                l.words = .{};
                l.wants_words = false;
                ui.typing = .none;
            },
            '\r', '\n', 3 => {
                l.wants_words = false;
                ui.typing = .none;
            },
            0x7f, 0xf728 => l.words.shorten(),
            else => if (ch >= ' ' and ch < 0xf700) l.words.append(mods.text),
        }
        ui.lab.top = 0;
        return;
    }
    if (module(ui, s) == null or l.writing == null) {
        ui.typing = .none;
        return;
    }
    var room: [most_offers]Offer = undefined;
    const list = l.offered(pdOf(module(ui, s).?), &room);
    switch (ch) {
        0x1b => {
            l.writing = null;
            ui.typing = .none;
            return;
        },
        '\r', '\n', 3 => if (!mods.shift) {
            ui.typing = .none;
            _ = flush(ui, s);
            return ui.mark(s);
        },
        '\t' => return accept(ui, s, @min(l.pick, list.len -| 1)),
        0xf700, 0xf701 => if (list.len > 1) {
            l.pick = if (ch == 0xf700) l.pick -| 1 else @min(l.pick + 1, list.len - 1);
            return;
        },
        else => {},
    }
    const did = l.script.key(alloc, ch, mods, 1) catch |e| return ui.say(e);
    if (did == .changed) l.pick = 0;
}
/// What the menus mean while something is written.
pub fn edits(ui: *Ui, s: *Session, what: Ui.Command) bool {
    const l = &ui.lab.pond;
    const alloc = s.engine.alloc;
    // The words that are looked for are a line of text, and the boxes are not meant.
    if (l.writing == null and l.wants_words) return ui.lineEdits(s, &l.words, what);
    if (l.writing == null) return false;
    switch (what) {
        .undo, .redo => {
            _ = l.script.undo(alloc, what == .redo) catch |e| ui.say(e);
        },
        .cut, .copy => {
            const some = l.script.marked();
            if (some.len == 0) return true;
            keep(ui, alloc, some);
            if (what == .cut) _ = l.script.insert(alloc, "", .other) catch |e| ui.say(e);
        },
        .paste => {
            const some = kept(ui, alloc) catch |e| {
                ui.say(e);
                return true;
            };
            defer alloc.free(some);
            _ = l.script.insert(alloc, some, .other) catch |e| ui.say(e);
        },
        .all => l.script.all(),
        .delete => _ = l.script.insert(alloc, "", .other) catch false,
        else => return false,
    }
    return true;
}
fn keep(ui: *Ui, alloc: Alloc, text: []const u8) void {
    if (ui.board) |b| return b.put(text);
    const l = &ui.lab.pond;
    l.clip.clearRetainingCapacity();
    l.clip.appendSlice(alloc, text) catch |e| ui.say(e);
}
fn kept(ui: *Ui, alloc: Alloc) ![]u8 {
    if (ui.board) |b| return b.get(alloc) orelse alloc.alloc(u8, 0);
    return alloc.dupe(u8, ui.lab.pond.clip.items);
}

// The mouse.

pub fn press(ui: *Ui, s: *Session, what: Press, x: i32, y: i32, twice: bool) void {
    const l = &ui.lab.pond;
    const m = module(ui, s) orelse return;
    ui.focus = .lab;
    switch (what) {
        .play => |on| {
            l.play = on;
            l.chosen = .{};
            l.cord = null;
            ui.status = if (on) "The mouse plays now: click messages, turn sliders, drag numbers." else "The mouse builds now.";
        },
        .up => |k| if (k < l.deep) {
            l.deep = k;
            settle(ui, s);
        },
        .wrap => wrapUp(ui, s),
        .join => join(ui, s),
        .tidy => tidy(ui, s),
        .shelf => |x_| l.closed.toggle(x_),
        .look_for => {
            l.wants_words = true;
            ui.typing = .code;
        },
        .forget => l.words = .{},
        .offer => |i| if (l.writing != null) accept(ui, s, i),
        .object, .part => {
            const new: What = if (what == .object) .{ .object = what.object } else .{ .part = what.part };
            if (twice) return place(ui, s, new, null);
            if (new == .object) {
                const o = &objects.all[new.object];
                ui.status = style.print(&l.said, "{s}: {s}", .{ o.name, o.what });
            }
            ui.drag = .{ .lab = .{ .pond = .{ .new = .{ .what = new, .x = x, .y = y } } } };
        },
        .field => |f| type_: {
            const b = &l.canvas.?.boxes.items[l.only() orelse break :type_];
            if (f == .log) {
                l.drawing.?.set(b, .log, if (number(b, .log) == 0) "1" else "0") catch |e| return undone(ui, s, e);
                _ = commit(ui, s, .anew);
                break :type_;
            }
            l.field = f;
            ui.typing = .field;
            ui.text = plainOf(b, f);
        },
        .sheet => if (l.canvas != null) {
            const at = onSheet(ui, x, y);
            if (l.play) plays(ui, s, m, at, x, y, twice) else builds(ui, s, at, x, y, twice);
        },
    }
}
fn builds(ui: *Ui, s: *Session, at: [2]i32, x: i32, y: i32, twice: bool) void {
    const l = &ui.lab.pond;
    const c = l.canvas.?;
    const found = l.find(at[0], at[1]);
    // With Option, a stroke cuts what it crosses.
    if (ui.twin and (found == .none or found == .cord)) {
        ui.drag = .{ .lab = .{ .pond = .{ .knife = .{ .x = at[0], .y = at[1], .to_x = at[0], .to_y = at[1] } } } };
        return;
    }
    switch (found) {
        .out => |p| ui.drag = .{ .lab = .{ .pond = .{ .wire = .{ .from = p, .x = x, .y = y } } } },
        .in => |p| {
            // The cord that is there comes out, if there is only one.
            var one: ?Cord = null;
            var many: usize = 0;
            for (c.cords.items) |w| if (std.meta.eql(w.to, p)) {
                one = w;
                many += 1;
            };
            ui.drag = .{ .lab = .{ .pond = .{ .wire = if (many == 1) .{ .from = one.?.from, .was = one, .x = x, .y = y } else .{ .to = p, .x = x, .y = y } } } };
        },
        .box => |i| {
            const b = &c.boxes.items[i];
            if (twice) {
                if (l.nodes[i].opens and !ui.fine) return enter(ui, s, i);
                if (l.nodes[i].control == null and (b.kind == .object or b.kind == .message or b.kind == .comment)) return write(ui, s, .{ .box = i, .kind = b.kind });
            }
            if (ui.fine) {
                l.chosen.put(i, !l.chosen.has(i));
                l.cord = null;
            } else if (!l.chosen.has(i)) l.choose(i);
            explain(ui, i);
            ui.drag = .{ .lab = .{ .pond = .{ .boxes = .{ .x = x, .y = y } } } };
        },
        .cord => |k| {
            l.chosen = .{};
            l.cord = c.cords.items[k];
            if (twice) {
                write(ui, s, .{ .x = at[0] - 12, .y = at[1] - 9, .splice = c.cords.items[k] });
                ui.status = "What you write now stands in this cord.";
            }
        },
        .none => {
            if (!ui.fine) l.chosen = .{};
            l.cord = null;
            if (twice) {
                write(ui, s, .{ .x = at[0] - 6, .y = at[1] - 9 });
                ui.status = "Write an object, such as osc~ 440. msg and comment make other boxes. Tab takes the word that is offered.";
            } else ui.drag = .{ .lab = .{ .pond = .{ .band = .{ .x = at[0], .y = at[1], .to_x = at[0], .to_y = at[1] } } } };
        },
    }
}
/// The mouse is a finger on the patch.
fn plays(ui: *Ui, s: *Session, m: *Module, at: [2]i32, x: i32, y: i32, twice: bool) void {
    const l = &ui.lab.pond;
    const c = l.canvas.?;
    const i = switch (l.find(at[0], at[1])) {
        .box => |i| i,
        .in, .out => |p| p.box,
        else => return,
    };
    const b = &c.boxes.items[i];
    const n = &l.nodes[i];
    if (n.opens and n.control == null) {
        if (twice) enter(ui, s, i);
        return;
    }
    if (b.kind == .message) return l.do(pdOf(m), i, .bang);
    if (b.kind == .number) {
        ui.drag = .{ .lab = .{ .pond = .{ .number = .{ .box = i, .value = l.valueOf(m, i), .y = y } } } };
        return;
    }
    if (b.kind == .symbol) {
        ui.status = "A word comes in through a message, such as symbol hello.";
        return;
    }
    const share = [2]f32{ part(at[0] - b.x - 3, n.w - 7), 1 - part(at[1] - b.y - 2, n.h - 5) };
    switch (n.control orelse return) {
        .bng, .tgl => l.do(pdOf(m), i, .bang),
        .hradio, .vradio => {
            const many = std.math.clamp(sizeOf(b, .steps, 0, 256), 1, 256);
            const k = if (n.control.? == .hradio) @divTrunc((at[0] - b.x) * many, n.w) else @divTrunc((at[1] - b.y) * many, n.h);
            l.turn(ui, s, m, i, @floatFromInt(std.math.clamp(k, 0, many - 1)));
        },
        .hsl, .vsl => {
            const way = n.control.? == .hsl;
            // It goes to where the mouse is, and from there along with it.
            const to = if (way) share[0] else share[1];
            if (l.knobOf(m, i)) |k| {
                const p = m.state.plugin;
                l.turn(ui, s, m, i, p.parameters[k].at(to));
                ui.turn(settingOf(m, k), to, x, y, @floatFromInt((if (way) n.w else n.h) - 6));
            } else l.turn(ui, s, m, i, along(b, to));
        },
        .nbx => {
            ui.drag = .{ .lab = .{ .pond = .{ .number = .{ .box = i, .value = l.valueOf(m, i), .y = y } } } };
        },
        .cnv, .vu => {},
    }
}
fn part(at: i32, of: i32) f32 {
    return std.math.clamp(@as(f32, @floatFromInt(at)) / @as(f32, @floatFromInt(@max(1, of))), 0, 1);
}
/// What a slider says at a share of its way.
fn along(b: *const Box, share: f32) f32 {
    const low = number(b, .low);
    const high = number(b, .high);
    if (number(b, .log) != 0 and low > 0 and high > 0) return low * std.math.pow(f32, high / low, share);
    return low + (high - low) * share;
}
fn shareOf(b: *const Box, v: f32) f32 {
    const low = number(b, .low);
    const high = number(b, .high);
    if (low == high) return 0;
    const x = if (number(b, .log) != 0 and low > 0 and high > 0) @log(@max(v, 1e-9) / low) / @log(high / low) else (v - low) / (high - low);
    return if (std.math.isFinite(x)) std.math.clamp(x, 0, 1) else 0;
}
fn valueOf(l: *const Pond, m: *const Module, i: u32) f32 {
    return l.reading(m, i).value;
}
/// What a box shows. Until the patch has run, a control stands where its knob does.
fn reading(l: *const Pond, m: *const Module, i: u32) Value {
    var v: Value = if (i < l.values.len) l.values[i] else .{};
    if (v.known) return v;
    const k = l.knobOf(m, i) orelse return v;
    const pd = pdOf(m);
    v.value = (if (pd.next) |*r| r else &pd.room).want[k].load(.monotonic);
    v.known = true;
    return v;
}
/// The setting of the device that a box is.
fn knobOf(l: *const Pond, m: *const Module, i: u32) ?usize {
    if (i >= l.seen.len) return null;
    const k = l.seen[i].knob orelse return null;
    const p = m.state.plugin;
    const all = pdOf(m).latest().knobs;
    return if (k < p.parameters.len and k < all.len and p.parameters[k].id == all[k].parameter.id) k else null;
}
fn settingOf(m: *const Module, k: usize) @FieldType(@FieldType(@FieldType(Ui, "drag"), "knob"), "what") {
    const p = m.state.plugin;
    // Its knob keeps what a hand does, for clips and for Undo.
    return if (p.knobFor(k)) |n| .{ .setting = .{ .id = m.id, .index = Plugin.first_knob + n } } else .{ .inside = .{ .id = m.id, .index = @intCast(k) } };
}
fn do(l: *Pond, pd: *Pd, i: u32, what: @FieldType(Machine.Deed, "what")) void {
    _ = pd.latest().deeds.push(.{ .serial = l.serial, .box = @intCast(@min(i, 0xffff)), .what = what });
    if (i < l.values.len and what == .bang) l.values[i].lit = nano() + glow;
}
/// Brings a control to a number, by way of the device if it is one of its settings.
fn turn(l: *Pond, ui: *Ui, s: *Session, m: *Module, i: u32, v: f32) void {
    const k = l.knobOf(m, i) orelse return l.do(pdOf(m), i, .{ .value = v });
    const p = m.state.plugin;
    const at = p.parameters[k].share(v);
    if (p.knobFor(k)) |n| {
        const x = Hands.Knob{ .id = m.id, .index = @intCast(Plugin.first_knob + n) };
        Hands.hold(s, x, null);
        Hands.turn(s, x, at);
        Hands.leave(s, x);
        ui.owns(s, x);
    } else p.ask(k, at);
}
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const l = &ui.lab.pond;
    switch (ui.drag.lab.pond) {
        .boxes => |*g| {
            g.moved = g.moved or @abs(x - g.x) + @abs(y - g.y) > 3;
            if (!g.moved) return;
            g.dx = x - g.x;
            g.dy = y - g.y;
        },
        .band => |*g| {
            const at = onSheet(ui, x, y);
            g.to_x = at[0];
            g.to_y = at[1];
        },
        inline .wire, .new => |*g| {
            g.moved = g.moved or @abs(x - g.x) + @abs(y - g.y) > 4;
            if (!g.moved) return;
            g.x = x;
            g.y = y;
        },
        .knife => |*g| {
            const at = onSheet(ui, x, y);
            g.to_x = at[0];
            g.to_y = at[1];
        },
        .number => |*g| {
            g.moved = g.moved or @abs(y - g.y) > 2;
            const m = module(ui, s) orelse return;
            if (!g.moved or l.canvas == null or g.box >= l.nodes.len) return;
            const b = &l.canvas.?.boxes.items[g.box];
            var v = g.value + @as(f32, @floatFromInt(g.y - y)) * @as(f32, if (ui.fine) 0.01 else 1);
            const low = number(b, .low);
            const high = number(b, .high);
            if (low != high) v = std.math.clamp(v, @min(low, high), @max(low, high));
            l.turn(ui, s, m, g.box, v);
        },
    }
}
pub fn drop(ui: *Ui, s: *Session, grip: *const Grip, x: i32, y: i32) void {
    const l = &ui.lab.pond;
    if (l.canvas == null) return;
    const at = onSheet(ui, x, y);
    switch (grip.*) {
        .number => {},
        .knife => |g| slice(ui, s, .{ g.x, g.y }, at),
        .boxes => |g| if (g.moved) {
            shift(ui, s, g.dx, g.dy);
            // A box that has no cords yet goes into the one that it was dropped on.
            const i = l.only() orelse return;
            if (i >= l.nodes.len or !l.lonely(i)) return;
            const b = &l.canvas.?.boxes.items[i];
            const cord = l.cordAt(b.x + @divTrunc(l.nodes[i].w, 2), b.y + @divTrunc(l.nodes[i].h, 2), i) orelse return;
            if (l.portsOf(i)[0] > 0 and l.portsOf(i)[1] > 0) _ = splice(ui, s, i, cord);
        },
        .band => |g| {
            const a = Area{ .x = @min(g.x, g.to_x), .y = @min(g.y, g.to_y), .w = @intCast(@abs(g.x - g.to_x)), .h = @intCast(@abs(g.y - g.to_y)) };
            if (a.w < 3 and a.h < 3) return;
            for (l.nodes, l.canvas.?.boxes.items, 0..) |*n, *b, i| if (Drawing.places(b.kind) and a.cut(.{ .x = b.x, .y = b.y, .w = n.w, .h = n.h }) != null) l.chosen.put(i, true);
        },
        .new => |g| if (g.moved and parts(ui).sheet.has(x, y)) {
            const cord = l.cordAt(at[0], at[1], null);
            const before = l.canvas.?.boxes.items.len;
            place(ui, s, g.what, .{ at[0] - 12, at[1] - 9 });
            const c = cord orelse return;
            if (l.writing) |*w| {
                if (w.box == null) w.splice = c;
            } else if (l.canvas != null and l.canvas.?.boxes.items.len > before) {
                _ = splice(ui, s, @intCast(before), c);
            }
        },
        .wire => |g| if (g.moved) {
            const goal = l.find(at[0], at[1]);
            if (g.to) |to| {
                // It began at an inlet, so it looks for something that comes out.
                const from: Port = switch (goal) {
                    .out => |p| p,
                    .box => |i| .{ .box = i, .index = 0 },
                    .in => |p| .{ .box = p.box, .index = 0 },
                    // Into the open it makes a new box to come from.
                    .none => return write(ui, s, .{ .x = at[0] - 12, .y = at[1] - 9, .to = to }),
                    else => return,
                };
                if (l.portsOf(from.box)[1] > from.index) _ = plug(ui, s, .{ .from = from, .to = to });
                return;
            }
            const to: ?Port = switch (goal) {
                .in => |p| p,
                .box => |i| if (l.portsOf(i)[0] > 0) .{ .box = i, .index = 0 } else null,
                .out => |p| if (l.portsOf(p.box)[0] > 0) .{ .box = p.box, .index = 0 } else null,
                else => null,
            };
            // Pulled into the open, a new cord asks what it shall lead to.
            if (to == null and g.was == null and goal == .none and parts(ui).sheet.has(x, y)) return write(ui, s, .{ .x = at[0] - 12, .y = at[1] - 2, .from = g.from.? });
            if (g.was) |was| {
                if (to != null and std.meta.eql(to.?, was.to)) return;
                if (!unplug(ui, s, was)) return;
            }
            if (to) |p| _ = plug(ui, s, .{ .from = g.from.?, .to = p });
        },
    }
}
/// Something from the shelf. Without a place it goes below what is chosen, with a cord.
fn place(ui: *Ui, s: *Session, what: What, where: ?[2]i32) void {
    const l = &ui.lab.pond;
    const m = module(ui, s) orelse return;
    const c = l.canvas orelse return;
    const above = if (where == null) l.only() else null;
    const at = where orelse if (above) |i| [2]i32{ c.boxes.items[i].x, c.boxes.items[i].y + l.nodes[i].h + 14 } else free(ui);
    switch (what) {
        .object => |k| {
            const o = &objects.all[k];
            // Without a word in it, it would be nothing.
            if (o.shelf == .boxes and o.kind == .object) return write(ui, s, .{ .x = at[0], .y = at[1] });
            const i = put(ui, s, o.kind, if (o.kind == .object) meant(o.says(), .object).text else o.text, at[0], at[1], above) orelse return;
            if (o.kind == .message or o.kind == .comment) return write(ui, s, .{ .box = i, .kind = o.kind });
            if (i < l.nodes.len) explain(ui, i);
        },
        .part => |k| {
            const files = pdOf(m).package.files.items;
            if (k >= files.len) return;
            var buf: [500]u8 = undefined;
            _ = put(ui, s, .object, style.print(&buf, "{s}", .{std.fs.path.stem(files[k].name)}), at[0], at[1], above);
        },
    }
}
/// A bare place among what is in sight.
fn free(ui: *const Ui) [2]i32 {
    const l = &ui.lab.pond;
    const a = parts(ui).sheet;
    var at = [2]i32{ l.pan_x + 40, l.pan_y + 30 };
    for (0..400) |_| {
        const mine = Area{ .x = at[0] - 6, .y = at[1] - 6, .w = 130, .h = 32 };
        for (l.nodes, l.canvas.?.boxes.items) |*n, *b| {
            if (mine.cut(.{ .x = b.x, .y = b.y, .w = n.w, .h = n.h }) != null) break;
        } else break;
        at[1] += 20;
        if (at[1] > l.pan_y + a.h - 50) at = .{ at[0] + 60, l.pan_y + 30 };
    }
    return at;
}
fn wrapUp(ui: *Ui, s: *Session) void {
    const l = &ui.lab.pond;
    if (l.canvas == null or l.chosen.count() == 0) {
        ui.status = "Choose the boxes first that shall go into a patch of their own.";
        return;
    }
    const some = l.chosen;
    const i = l.drawing.?.wrap(l.canvas.?, &some, "inside", struct {
        fn f(context: *const anyopaque, p: Port) bool {
            return @as(*const Pond, @ptrCast(@alignCast(context))).loud(p, true);
        }
    }.f, l) catch |e| return undone(ui, s, e);
    if (!commit(ui, s, .anew)) return;
    l.choose(i);
    ui.status = "They are in a patch of their own now. A double click opens it, and Return writes its name.";
}
/// What a control says about itself, without the backslashes of the file. In a name, Pd
/// writes a space as a line.
fn plainOf(b: *const Box, f: Drawing.Field) Label {
    var out = Label{};
    const raw = Label.from(Drawing.get(b, f) orelse "");
    for (raw.text()) |c| {
        if (c == '\\') continue;
        out.bytes[out.len] = if (f == .name and c == '_') ' ' else c;
        out.len += 1;
    }
    return out;
}
/// Something was written into a field below the patch.
pub fn finish(ui: *Ui, s: *Session) void {
    const l = &ui.lab.pond;
    if (module(ui, s) == null or l.canvas == null) return;
    const i = l.only() orelse return;
    const b = &l.canvas.?.boxes.items[i];
    const now = plainOf(b, l.field);
    const new = std.mem.trim(u8, ui.text.text(), " ");
    if (std.mem.eql(u8, new, now.text())) return;
    switch (l.field) {
        .name, .send, .receive => {},
        else => if (std.fmt.parseFloat(f32, new)) |_| {} else |_| {
            ui.status = "This is a number, such as 12 or 0.5.";
            return;
        },
    }
    l.drawing.?.set(b, l.field, new) catch |e| return undone(ui, s, e);
    if (commit(ui, s, .anew) and l.field == .name) ui.status = "A clip or a macro knows a knob by its name. Those that moved the old one do not move this one.";
}

// The keys.

pub fn command(ui: *Ui, s: *Session, what: Ui.Command) bool {
    const l = &ui.lab.pond;
    const alloc = s.engine.alloc;
    const c = l.canvas orelse return false;
    switch (what) {
        .delete => if (l.cord) |x| {
            _ = unplug(ui, s, x);
        } else if (l.chosen.count() > 0) {
            const some = l.chosen;
            l.chosen = .{};
            l.drawing.?.remove(c, &some) catch |e| undone(ui, s, e);
            _ = commit(ui, s, .anew);
        } else {
            ui.status = "Choose a box or a cord first.";
        },
        .cut, .copy => {
            if (l.chosen.count() == 0) {
                ui.status = "Choose a box first.";
                return true;
            }
            const some = Drawing.copy(alloc, c, &l.chosen) catch |e| {
                ui.say(e);
                return true;
            };
            defer alloc.free(some);
            keep(ui, alloc, some);
            if (what == .cut) return command(ui, s, .delete);
        },
        .paste, .duplicate => {
            const some = (if (what == .paste) kept(ui, alloc) else Drawing.copy(alloc, c, &l.chosen)) catch |e| {
                ui.say(e);
                return true;
            };
            defer alloc.free(some);
            if (some.len == 0) return true;
            const new = l.drawing.?.paste(c, some, 20, 20) catch |e| {
                undone(ui, s, e);
                return true;
            };
            if (commit(ui, s, .anew)) {
                l.chosen = new;
                l.cord = null;
            }
        },
        .all => {
            for (c.boxes.items, 0..) |*b, i| l.chosen.put(i, Drawing.places(b.kind));
            l.cord = null;
        },
        .rename => rewrite(ui, s),
        .group => wrapUp(ui, s),
        else => return false,
    }
    return true;
}
fn rewrite(ui: *Ui, s: *Session) void {
    const l = &ui.lab.pond;
    const i = l.only() orelse return;
    const b = &l.canvas.?.boxes.items[i];
    if (l.nodes[i].control != null or b.kind == .number or b.kind == .symbol or b.kind == .list) {
        press(ui, s, .{ .field = .name }, 0, 0, false);
    } else if (b.kind != .graph) write(ui, s, .{ .box = i, .kind = b.kind });
}
pub fn key(ui: *Ui, s: *Session, ch: u16, mods: Ui.Mods) bool {
    const l = &ui.lab.pond;
    if (l.canvas == null) return false;
    const by: i32 = if (mods.shift) 10 else 1;
    switch (ch) {
        0xf700 => if (l.chosen.count() > 0) shift(ui, s, 0, -by) else return false,
        0xf701 => if (l.chosen.count() > 0) shift(ui, s, 0, by) else return false,
        0xf702 => if (l.chosen.count() > 0) shift(ui, s, -by, 0) else return false,
        0xf703 => if (l.chosen.count() > 0) shift(ui, s, by, 0) else return false,
        '\r', '\n', 3 => if (l.only() != null) rewrite(ui, s) else return false,
        'j', 'J' => join(ui, s),
        't', 'T' => tidy(ui, s),
        0x1b => if (l.chosen.count() > 0 or l.cord != null) {
            l.chosen = .{};
            l.cord = null;
        } else if (l.play) {
            l.play = false;
        } else if (l.deep > 0) press(ui, s, .{ .up = @intCast(l.deep - 1) }, 0, 0, false) else return false,
        else => return false,
    }
    return true;
}
pub fn wheel(ui: *Ui, dx: i32, dy: i32) void {
    ui.lab.pond.pan_x += dx;
    ui.lab.pond.pan_y += dy;
    limit(ui);
}
/// Called again and again. True if there is something new to see.
pub fn tick(ui: *Ui, s: *Session) bool {
    const l = &ui.lab.pond;
    const m = module(ui, s) orelse return false;
    const pd = pdOf(m);
    if (ui.typing != .code) {
        l.writing = null;
        l.wants_words = false;
    }
    var news = l.version != pd.version or l.machine != @as(?*const Machine, pd.latest());
    // What is written now belongs to what was there when it began.
    if (l.writing == null) sync(ui, s);
    const now = nano();
    for (&l.values) |*v| if (v.lit != 0 and v.lit < now) {
        v.lit = 0;
        news = true;
    };
    while (pd.latest().showing.pop()) |x| {
        if (x.serial != l.serial or x.box >= l.values.len) continue;
        const v = &l.values[x.box];
        // A light tells that it was pressed, and not what it shows.
        const button = x.box < l.nodes.len and l.nodes[x.box].control == .bng;
        if (button and x.value != 0) v.lit = now + glow;
        v.known = true;
        v.value = x.value;
        v.len = x.len;
        v.bytes = x.bytes;
        news = true;
    }
    return news;
}

// What it looks like.

pub fn draw(ui: *Ui, s: *const Session) void {
    const m = module(ui, s).?;
    const at = parts(ui);
    const window = ui.look.dress(&ui.screen, s, Ui.Theme.nameOf(m));
    defer ui.look.back(&ui.screen, window);
    drawSheet(ui, m, at.sheet);
    drawHead(ui, m, at.head);
    drawBench(ui, m, at.bench);
    if (ui.drag == .lab and ui.drag.lab == .pond and ui.drag.lab.pond == .new) {
        const g = &ui.screen;
        const n = &ui.drag.lab.pond.new;
        if (!n.moved) return;
        const name = switch (n.what) {
            .object => |k| objects.all[k].name,
            .part => |k| if (k < pdOf(m).package.files.items.len) std.fs.path.stem(pdOf(m).package.files.items[k].name) else "",
        };
        const w = Screen.measure(.small, name, 0) + 10;
        g.rect(n.x - 12, n.y - 9, w, box_h, style.raised);
        g.frame(n.x - 12, n.y - 9, w, box_h, if (at.sheet.has(n.x, n.y)) style.bright else style.off);
        g.text(.small, n.x - 7, n.y - 6, style.bright, name);
    }
}
fn drawHead(ui: *Ui, m: *const Module, a: Area) void {
    const g = &ui.screen;
    const l = &ui.lab.pond;
    const pd = pdOf(m);
    g.rect(a.x, a.y, a.w, a.h, style.panel);
    g.rect(a.x, a.y + a.h - 1, a.w, 1, style.edge);
    g.rect(a.x, a.y, 4, a.h - 1, style.colorFor(m));
    var x = a.x + a.w - 6;
    const Button = struct { label: []const u8, w: i32, color: u32 = style.dim, lit: bool = false, what: Ui.Action, gap: i32 = 3 };
    const list = [_]Button{
        .{ .label = "NEW", .w = 34, .what = .{ .lab = .start } },
        .{ .label = "SKIN", .w = 38, .color = style.lanes[2], .what = .{ .lab = .skin } },
        .{ .label = "IN PD", .w = 42, .lit = pd.linked, .what = .{ .edit = m.id } },
        .{ .label = "JACKS", .w = 42, .color = if (pd.asks()) style.red else style.dim, .lit = ui.bay.of == m.id, .what = .{ .bay = .{ .open = m.id } } },
        .{ .label = "WRAP", .w = 38, .color = if (l.chosen.count() > 0) style.teal else style.off, .what = .{ .lab = .{ .pond = .wrap } } },
        .{ .label = "TIDY", .w = 38, .color = if (l.chosen.count() > 1) style.teal else style.off, .what = .{ .lab = .{ .pond = .tidy } } },
        .{ .label = "JOIN", .w = 38, .color = if (l.chosen.count() > 1) style.teal else style.off, .what = .{ .lab = .{ .pond = .join } }, .gap = 14 },
        .{ .label = "PLAY", .w = 38, .color = style.bright, .lit = l.play, .what = .{ .lab = .{ .pond = .{ .play = true } } } },
        .{ .label = "BUILD", .w = 42, .color = style.bright, .lit = !l.play, .what = .{ .lab = .{ .pond = .{ .play = false } } } },
    };
    for (&list) |*b| {
        x -= b.w;
        ui.small(x, a.y + 5, b.w, 18, b.label, b.color, b.lit, b.what);
        x -= b.gap;
    }
    // The way into it. Each step leads back.
    var left = a.x + 14;
    for (0..l.deep + 1) |k| {
        const last = k == l.deep;
        const face: Screen.Face = if (last) .body else .small;
        const room = x - left - 8;
        const name = style.fit(l.names[k].text(), if (last) style.body(room) else @min(14, style.small(room)));
        if (name.len == 0) break;
        const w = Screen.measure(face, name, 0);
        g.text(face, left, a.y + @as(i32, if (last) 7 else 8), if (last) style.bright else style.teal, name);
        if (!last) ui.hit(left - 4, a.y, w + 8, a.h, .{ .lab = .{ .pond = .{ .up = @intCast(k) } } });
        left += w + 6;
        if (!last) {
            g.text(.small, left, a.y + 8, style.off, "/");
            left += 12;
        }
    }
    const kind = if (l.deep > 0 and l.shared) "a file of its own" else if (pd.linked) "follows its file" else "Pure Data, in the song";
    if (left + 4 + Screen.measure(.small, kind, 0) < x) g.text(.small, left + 4, a.y + 8, style.dim, kind);
}
fn drawSheet(ui: *Ui, m: *const Module, a: Area) void {
    const g = &ui.screen;
    const l = &ui.lab.pond;
    if (ui.drag == .none) limit(ui);
    ui.within(a);
    defer ui.whole();
    g.rect(a.x, a.y, a.w, a.h, if (l.play) style.back else style.deep);
    if (!l.play) {
        var y = a.y - @mod(l.pan_y, 24);
        while (y < a.y + a.h) : (y += 24) {
            var x = a.x - @mod(l.pan_x, 24);
            while (x < a.x + a.w) : (x += 24) g.fine(x * 2, y * 2, 2, 2, style.edge);
        }
    }
    ui.hit(a.x, a.y, a.w, a.h, .{ .lab = .{ .pond = .sheet } });
    const c = l.canvas orelse return g.text(.small, a.x + 16, a.y + 16, style.dim, style.fit(l.trouble, style.small(a.w - 32)));
    const grip: ?*const Grip = if (ui.drag == .lab and ui.drag.lab == .pond) &ui.drag.lab.pond else null;
    const by: [2]i32 = if (grip != null and grip.?.* == .boxes) .{ grip.?.boxes.dx, grip.?.boxes.dy } else .{ 0, 0 };
    const dx = a.x - l.pan_x;
    const dy = a.y - l.pan_y;
    if (c.boxes.items.len == 0) g.text(.small, a.x + 16, a.y + 16, style.dim, style.fit("Nothing is in here yet. Drag something from the left, or double-click and write its name.", style.small(a.w - 32)));
    // Plates lie below the cords, and what is written above them.
    for ([_]bool{ true, false }) |plates| {
        for (l.nodes, c.boxes.items, 0..) |*n, *b, i| {
            if ((n.control == .cnv) != plates or !Drawing.places(b.kind)) continue;
            const some = l.chosen.has(i);
            const at = Area{ .x = dx + b.x + if (some) by[0] else 0, .y = dy + b.y + if (some) by[1] else 0, .w = n.w, .h = n.h };
            if ((Area{ .x = at.x - 100, .y = at.y - 30, .w = at.w + 200, .h = at.h + 60 }).cut(a) == null) continue;
            if (ui.typing == .code) if (l.writing) |w| if (w.box != null and w.box.? == i) continue;
            drawBox(ui, m, b, n, @intCast(i), at);
        }
        if (!plates) continue;
        for (c.cords.items) |w| {
            if (w.from.box >= l.nodes.len or w.to.box >= l.nodes.len) continue;
            if (grip != null and grip.?.* == .wire and grip.?.wire.moved) if (grip.?.wire.was) |x| if (x.same(w)) continue;
            var ends = [2][2]i32{ l.portAt(w.from, true), l.portAt(w.to, false) };
            for (&ends, [_]u32{ w.from.box, w.to.box }) |*p, i| if (l.chosen.has(i)) {
                p[0] += by[0];
                p[1] += by[1];
            };
            const lit = l.cord != null and l.cord.?.same(w);
            const sound = l.loud(w.from, true);
            cable(g, .{ dx + ends[0][0], dy + ends[0][1] }, .{ dx + ends[1][0], dy + ends[1][1] }, if (lit) style.bright else if (sound) style.audio else style.dim, sound or lit);
        }
    }
    if (grip) |x| switch (x.*) {
        .wire => |w| if (w.moved) {
            const p = if (w.from) |p| l.portAt(p, true) else l.portAt(w.to.?, false);
            cable(g, .{ dx + p[0], dy + p[1] }, .{ w.x, w.y }, style.bright, true);
        },
        .knife => |k| cable(g, .{ dx + k.x, dy + k.y }, .{ dx + k.to_x, dy + k.to_y }, style.red, false),
        .band => |b| {
            const x0 = dx + @min(b.x, b.to_x);
            const y0 = dy + @min(b.y, b.to_y);
            g.tint(x0, y0, @intCast(@abs(b.x - b.to_x)), @intCast(@abs(b.y - b.to_y)), style.teal, 24);
            g.frame(x0, y0, @intCast(@abs(b.x - b.to_x)), @intCast(@abs(b.y - b.to_y)), style.teal);
        },
        else => {},
    };
    if (ui.typing == .code) if (l.writing) |w| drawWriting(ui, m, w, dx, dy, a);
}
fn cable(g: *Screen, from: [2]i32, to: [2]i32, color: u32, thick: bool) void {
    const f = struct {
        fn f(v: i32) f32 {
            return @floatFromInt(v * 2);
        }
    }.f;
    g.stroke(f(from[0]), f(from[1]), f(to[0]), f(to[1]), if (thick) 4 else 2.5, color, if (thick) 0.85 else 0.75, true);
}
fn drawBox(ui: *Ui, m: *const Module, b: *const Box, n: *const Node, i: u32, a: Area) void {
    const g = &ui.screen;
    const l = &ui.lab.pond;
    const chosen = l.chosen.has(i);
    const missing = i < l.seen.len and l.seen[i].missing;
    const v = l.reading(m, i);
    const lit = v.lit != 0;
    const rim: u32 = if (chosen) style.bright else if (missing) style.red else style.edge;
    if (n.control) |k| {
        drawControl(g, b, k, a, v, style.colorFor(m));
        if (chosen) g.frame(a.x - 1, a.y - 1, a.w + 2, a.h + 2, style.bright);
        label(g, b, a);
        if (k == .cnv) return;
    } else if (n.face) |c| {
        drawFace(ui, c, a);
        if (n.lines.len > 0) g.text(.small, a.x + 3, a.y + 2, style.dim, style.fit(n.lines[0], style.small(a.w - 4)));
        g.frame(a.x, a.y, a.w, a.h, if (chosen) style.bright else style.dim);
    } else switch (b.kind) {
        .comment => {
            if (chosen) g.frame(a.x - 1, a.y - 1, a.w + 2, a.h + 2, style.edge);
            lines_(g, n, a.x + 3, a.y + 3, if (chosen) style.bright else 0xb6bccb);
            return;
        },
        .number, .symbol, .list => {
            g.rect(a.x, a.y, a.w, a.h, style.back);
            g.frame(a.x, a.y, a.w, a.h, if (chosen) style.bright else style.dim);
            g.rect(a.x + a.w - 4, a.y, 4, 1, style.deep);
            g.rect(a.x + a.w - 1, a.y, 1, 4, style.deep);
            var buf: [40]u8 = undefined;
            const says = if (!v.known) (if (b.kind == .number) "0" else "") else if (v.len > 0) v.bytes[0..v.len] else if (b.kind == .number or v.value != 0) short(&buf, v.value) else "";
            g.text(.small, a.x + 5, a.y + 3, style.cv, style.fit(says, style.small(a.w - 8)));
            label(g, b, a);
        },
        .message => {
            g.rect(a.x, a.y, a.w, a.h, if (lit) style.teal else style.raised);
            g.frame(a.x, a.y, a.w, a.h, if (chosen) style.bright else style.off);
            // The notch says that it is a message.
            for (0..5) |k| {
                const d: i32 = @intCast(k);
                g.rect(a.x + a.w - 5 + d, a.y + d, 5 - d, 1, style.deep);
                g.rect(a.x + a.w - 5 + d, a.y + a.h - 1 - d, 5 - d, 1, style.deep);
            }
            lines_(g, n, a.x + 5, a.y + 3, if (lit) style.back else style.cv);
        },
        else => {
            g.rect(a.x, a.y, a.w, a.h, if (n.opens) 0x1d2b30 else style.panel);
            g.frame(a.x, a.y, a.w, a.h, rim);
            lines_(g, n, a.x + 4, a.y + 3, if (missing) style.red else style.bright);
        },
    }
    if (sought(ui, b, n)) {
        g.frame(a.x - 2, a.y - 2, a.w + 4, a.h + 4, style.teal);
        g.frame(a.x - 3, a.y - 3, a.w + 6, a.h + 6, style.teal);
    }
    // While a cord is pulled, the dots that would take it stand out.
    const pulled: ?*const @FieldType(Grip, "wire") = if (ui.drag == .lab and ui.drag.lab == .pond and ui.drag.lab.pond == .wire and ui.drag.lab.pond.wire.moved) &ui.drag.lab.pond.wire else null;
    const many = l.portsOf(i);
    for ([_]bool{ false, true }) |out| for (0..many[@intFromBool(out)]) |k| {
        const p = Port{ .box = i, .index = @intCast(k) };
        const at = l.portAt(p, out);
        const x = at[0] - b.x + a.x;
        const y = at[1] - b.y + a.y;
        const takes = if (pulled) |w| (if (w.from) |from| !out and from.box != i and l.fits(from, p) else out and w.to.?.box != i and l.fits(p, w.to.?)) else false;
        if (takes) g.rect(x - port_w / 2 - 1, if (out) y - 5 else y - 2, port_w + 2, 7, style.bright);
        g.rect(x - port_w / 2, if (out) y - 3 else y, port_w, 3, if (l.loud(p, out)) style.audio else style.dim);
    };
}
/// Whether this box is one that somebody searches for.
fn sought(ui: *const Ui, b: *const Box, n: *const Node) bool {
    const words = ui.lab.pond.words.text();
    if (words.len == 0) return false;
    for (n.lines) |line| if (std.ascii.findIgnoreCase(line, words) != null) return true;
    const name = plainOf(b, .name);
    return std.ascii.findIgnoreCase(name.text(), words) != null;
}
fn lines_(g: *Screen, n: *const Node, x: i32, y: i32, color: u32) void {
    for (n.lines, 0..) |t, k| g.text(.small, x, y + @as(i32, @intCast(k)) * line_h, color, t);
}
fn short(buf: *[40]u8, v: f32) []const u8 {
    if (!std.math.isFinite(v)) return "inf";
    if (@abs(v) >= 1e7 or v != 0 and @abs(v) < 1e-4) return style.print(buf, "{e:.2}", .{v});
    const text = style.print(buf, "{d:.4}", .{v});
    return std.mem.trimEnd(u8, std.mem.trimEnd(u8, text, "0"), ".");
}
/// The name of a control, where Pd would write it.
fn label(g: *Screen, b: *const Box, a: Area) void {
    const raw = Drawing.get(b, .name) orelse return;
    if (raw.len == 0) return;
    const plain = plainOf(b, .name);
    if (Drawing.control(b)) |k| {
        const first: usize = switch (k) {
            .hsl, .vsl, .nbx => 10,
            .tgl => 6,
            .bng, .hradio, .vradio => 8,
            .cnv => 7,
            .vu => 5,
        };
        const x = placed(b, first);
        const y = placed(b, first + 1);
        return g.text(.small, a.x + x, a.y + y - 6, 0xc3c8d8, plain.text());
    }
    const side: i32 = @trunc(std.math.clamp(Drawing.numberOf(Drawing.wordAt(b, 3) orelse "0"), 0, 3));
    const w = Screen.measure(.small, plain.text(), 0);
    const at: [2]i32 = switch (side) {
        0 => .{ a.x - w - 4, a.y + 3 },
        1 => .{ a.x + a.w + 4, a.y + 3 },
        2 => .{ a.x, a.y - 14 },
        else => .{ a.x, a.y + a.h + 3 },
    };
    g.text(.small, at[0], at[1], 0xc3c8d8, plain.text());
}
fn placed(b: *const Box, i: usize) i32 {
    return @trunc(std.math.clamp(Drawing.numberOf(Drawing.wordAt(b, i) orelse "0"), -2000, 2000));
}
/// What a patch inside shows of itself.
fn drawFace(ui: *Ui, c: *const Canvas, a: Area) void {
    const g = &ui.screen;
    const f = c.face() orelse return;
    const sheet = parts(ui).sheet;
    const inside = a.cut(sheet) orelse return;
    g.rect(a.x, a.y, a.w, a.h, style.back);
    ui.within(inside);
    defer ui.within(sheet);
    for (c.boxes.items) |*b| {
        if (b.kind == .array) {
            curve(g, b, a);
            continue;
        }
        const k = Drawing.control(b);
        if (k == null and b.kind != .number and b.kind != .symbol and b.kind != .list) continue;
        const n = measured(b) orelse continue;
        const at = Area{ .x = a.x + b.x - f.x, .y = a.y + b.y - f.y, .w = n.w, .h = n.h };
        if (at.cut(a) == null) continue;
        if (k) |x| drawControl(g, b, x, at, .{}, style.dim) else {
            g.rect(at.x, at.y, at.w, at.h, style.back);
            g.frame(at.x, at.y, at.w, at.h, style.edge);
        }
        label(g, b, at);
    }
}
/// The numbers of an array, as the file has them.
fn curve(g: *Screen, b: *const Box, a: Area) void {
    var it = Drawing.Words{ .text = b.after };
    var last: ?[2]f32 = null;
    var n: usize = 0;
    var all = Drawing.Words{ .text = b.line };
    for (0..3) |_| _ = all.next();
    const size = @max(2, Drawing.numberOf(all.next() orelse "2"));
    var skip: usize = 0;
    while (it.next()) |word| {
        if (skip > 0) {
            skip -= 1;
            continue;
        }
        if (std.mem.eql(u8, word, "#A")) {
            skip = 1;
            continue;
        }
        const v = Drawing.numberOf(std.mem.trimEnd(u8, word, ";"));
        const at = [2]f32{ @as(f32, @floatFromInt(a.x * 2)) + @as(f32, @floatFromInt(n)) / (size - 1) * @as(f32, @floatFromInt(a.w * 2)), @as(f32, @floatFromInt(a.y * 2 + a.h)) - std.math.clamp(v, -1, 1) * @as(f32, @floatFromInt(a.h - 2)) };
        n += 1;
        // Many of them on one point would only take time.
        if (last) |p| {
            if (at[0] - p[0] < 1) continue;
            g.stroke(p[0], p[1], at[0], at[1], 2, style.teal, 1, true);
        }
        last = at;
        if (n > 65536) break;
    }
}
fn tinted(b: *const Box, i: usize) u32 {
    const word = Drawing.wordAt(b, i) orelse return style.panel;
    const rgb = if (word.len == 7 and word[0] == '#') std.fmt.parseInt(u32, word[1..], 16) catch return style.panel else return style.panel;
    // Colors that are made for white paper would shine here.
    return Screen.mix(style.deep, rgb, 2, 8);
}
fn drawControl(g: *Screen, b: *const Box, k: Drawing.Control, a: Area, v: Value, color: u32) void {
    const now = if (v.known) v.value else 0;
    switch (k) {
        .cnv => return g.rect(a.x, a.y, a.w, a.h, tinted(b, 9)),
        else => {
            g.rect(a.x, a.y, a.w, a.h, style.back);
            g.frame(a.x, a.y, a.w, a.h, style.dim);
        },
    }
    const share = shareOf(b, now);
    switch (k) {
        .hsl => {
            const x: i32 = @intFromFloat(@round(share * @as(f32, @floatFromInt(a.w - 7))));
            g.rect(a.x + 2, a.y + 2, x, a.h - 4, Screen.mix(style.back, color, 3, 8));
            g.rect(a.x + 2 + x, a.y + 1, 3, a.h - 2, color);
        },
        .vsl => {
            const y: i32 = @intFromFloat(@round((1 - share) * @as(f32, @floatFromInt(a.h - 7))));
            g.rect(a.x + 2, a.y + 2 + y, a.w - 4, a.h - 4 - y, Screen.mix(style.back, color, 3, 8));
            g.rect(a.x + 1, a.y + 2 + y, a.w - 2, 3, color);
        },
        .tgl => if (now != 0) {
            const f = struct {
                fn f(p: i32) f32 {
                    return @floatFromInt(2 * p);
                }
            }.f;
            g.line(f(a.x + 3), f(a.y + 3), f(a.x + a.w - 3), f(a.y + a.h - 3), 4, color);
            g.line(f(a.x + 3), f(a.y + a.h - 3), f(a.x + a.w - 3), f(a.y + 3), 4, color);
        },
        .bng => g.disc(@floatFromInt(2 * a.x + a.w), @floatFromInt(2 * a.y + a.h), @floatFromInt(@max(4, a.w - 5)), if (v.lit != 0) color else style.raised, 1),
        .hradio, .vradio => {
            const many = std.math.clamp(sizeOf(b, .steps, 0, 256), 1, 256);
            const flat = k == .hradio;
            for (0..@intCast(many)) |i| {
                const n: i32 = @intCast(i);
                const at = if (flat) Area{ .x = a.x + @divTrunc(a.w * n, many), .y = a.y, .w = @divTrunc(a.w, many), .h = a.h } else Area{ .x = a.x, .y = a.y + @divTrunc(a.h * n, many), .w = a.w, .h = @divTrunc(a.h, many) };
                if (i > 0) if (flat) g.rect(at.x, at.y, 1, at.h, style.edge) else g.rect(at.x, at.y, at.w, 1, style.edge);
                if (@round(now) == @as(f32, @floatFromInt(n))) g.rect(at.x + 4, at.y + 4, at.w - 7, at.h - 7, color);
            }
        },
        .nbx => {
            var buf: [40]u8 = undefined;
            g.rect(a.x + 1, a.y + 1, 4, a.h - 2, Screen.mix(style.back, color, 4, 8));
            g.text(.small, a.x + 9, a.y + @divTrunc(a.h - 12, 2), style.cv, style.fit(short(&buf, now), style.small(a.w - 11)));
        },
        .vu => {
            var y = a.y + 2;
            while (y < a.y + a.h - 2) : (y += 4) g.rect(a.x + 2, y, a.w - 4, 3, style.raised);
        },
        .cnv => unreachable,
    }
}
/// The box that is written in, its cursor, and the words that are offered.
fn drawWriting(ui: *Ui, m: *const Module, w: Writing, dx: i32, dy: i32, a: Area) void {
    const g = &ui.screen;
    const l = &ui.lab.pond;
    const e = &l.script;
    const b: ?*const Box = if (w.box) |i| (if (i < l.canvas.?.boxes.items.len) &l.canvas.?.boxes.items[i] else null) else null;
    const x = dx + if (b) |k| k.x else w.x;
    const y = dy + if (b) |k| k.y else w.y;
    var wide: usize = 8;
    var it = std.mem.splitScalar(u8, e.text.items, '\n');
    var rows: i32 = 0;
    while (it.next()) |line| : (rows += 1) wide = @max(wide, std.unicode.utf8CountCodepoints(line) catch line.len);
    const width = @as(i32, @intCast(wide)) * letter + 14;
    g.rect(x, y, width, rows * line_h + 6, style.back);
    g.frame(x, y, width, rows * line_h + 6, style.teal);
    const from = @min(e.at, e.other);
    const to = @max(e.at, e.other);
    it.reset();
    var start: usize = 0;
    var row: i32 = 0;
    while (it.next()) |line| : (row += 1) {
        const top = y + 3 + row * line_h;
        const lo = std.math.clamp(from, start, start + line.len);
        const hi = std.math.clamp(to, start, start + line.len);
        if (hi > lo) g.rect(x + 4 + @as(i32, @intCast(e.columnOf(lo))) * letter, top, @as(i32, @intCast(std.unicode.utf8CountCodepoints(e.text.items[lo..hi]) catch hi - lo)) * letter, line_h, 0x2c4a55);
        g.text(.small, x + 4, top, style.bright, line);
        if (e.at >= start and e.at <= start + line.len) g.fine((x + 4 + @as(i32, @intCast(e.columnOf(e.at))) * letter) * 2 - 1, top * 2, 2, line_h * 2, style.teal);
        start += line.len + 1;
    }
    var room: [most_offers]Offer = undefined;
    const list = l.offered(pdOf(m), &room);
    if (list.len == 0) return;
    const high = @as(i32, @intCast(list.len)) * 16 + 4;
    var top = y + rows * line_h + 8;
    if (top + high > a.y + a.h) top = y - high - 2;
    // Near the edge it begins further to the left, so that there is room to read it.
    const long = @min(420, a.w - 8);
    const left = @max(a.x + 4, @min(x, a.x + a.w - 4 - long));
    g.rect(left, top, long, high, style.raised);
    g.frame(left, top, long, high, style.edge);
    for (list, 0..) |*o, i| {
        const at = top + 2 + @as(i32, @intCast(i)) * 16;
        if (i == l.pick) g.rect(left + 1, at, long - 2, 16, 0x2c4a55);
        g.text(.small, left + 6, at + 2, style.bright, style.fit(o.name, 14));
        g.text(.small, left + 96, at + 2, style.dim, style.fit(o.what, style.small(long - 100)));
        ui.hit(left, at, long, 16, .{ .lab = .{ .pond = .{ .offer = @intCast(i) } } });
    }
}
/// What can be said about the box that is chosen, or else what the patch has said.
fn drawBench(ui: *Ui, m: *const Module, a: Area) void {
    const g = &ui.screen;
    const l = &ui.lab.pond;
    g.rect(a.x, a.y, a.w, a.h, style.panel);
    g.rect(a.x, a.y, a.w, 1, style.edge);
    if (l.only()) |i| if (l.canvas) |c| if (i < c.boxes.items.len) {
        const b = &c.boxes.items[i];
        var x = a.x + 12;
        const Item = struct { f: Drawing.Field, title: []const u8, w: i32 };
        for ([_]Item{ .{ .f = .name, .title = "NAME", .w = 150 }, .{ .f = .low, .title = "LOW", .w = 64 }, .{ .f = .high, .title = "HIGH", .w = 64 }, .{ .f = .log, .title = "CURVE", .w = 58 }, .{ .f = .steps, .title = "CHOICES", .w = 58 }, .{ .f = .send, .title = "SENDS TO", .w = 110 }, .{ .f = .receive, .title = "HEARS", .w = 110 }, .{ .f = .wide, .title = "WIDTH", .w = 50 }, .{ .f = .tall, .title = "HEIGHT", .w = 50 } }) |f| {
            const now = Drawing.get(b, f.f) orelse if (Drawing.control(b) != null and wantsAll(b, f.f)) "" else continue;
            if (x + f.w > a.x + a.w - 4) break;
            g.text(.small, x, a.y + 8, style.dim, f.title);
            const typing = ui.typing == .field and l.field == f.f;
            g.rect(x, a.y + 24, f.w, 22, style.back);
            g.frame(x, a.y + 24, f.w, 22, if (typing) style.teal else style.edge);
            var buf: [Label.room + 2]u8 = undefined;
            const plain = plainOf(b, f.f);
            const text = if (typing) style.print(&buf, "{s}_", .{ui.text.text()}) else if (f.f == .log) (if (Drawing.numberOf(now) != 0) "log" else "even") else plain.text();
            const letters = style.small(f.w - 10);
            g.text(.small, x + 6, a.y + 29, style.bright, if (typing) style.tail(text, letters) else style.fit(text, letters));
            ui.hit(x, a.y + 20, f.w, 30, .{ .lab = .{ .pond = .{ .field = f.f } } });
            x += f.w + 8;
        }
        if (x > a.x + 12) return;
        if (b.kind == .object or b.kind == .message or b.kind == .inner) {
            const many = l.portsOf(i);
            var buf: [200]u8 = undefined;
            const known = if (b.kind == .object) objects.find(Drawing.nameOf(b)) else null;
            const missing = i < l.seen.len and l.seen[i].missing;
            g.text(.small, x, a.y + 10, if (missing) style.red else style.bright, style.fit(if (missing) "Pure Data does not know this object." else if (known) |o| o.what else if (l.nodes[i].opens) "A patch inside. A double click opens it." else if (b.kind == .message) "Sends this when something comes in. In PLAY, a click does it." else "An object of Pure Data.", style.small(a.w - 24)));
            g.text(.small, x, a.y + 28, style.dim, style.print(&buf, "{d} inlet{s}, {d} outlet{s}", .{ many[0], if (many[0] == 1) "" else "s", many[1], if (many[1] == 1) "" else "s" }));
            return;
        }
    };
    const all = pdOf(m).lines.items;
    if (all.len == 0) return g.text(.small, a.x + 12, a.y + 10, style.dim, style.fit("What print writes and what goes wrong stands here.", style.small(a.w - 24)));
    const n = @min(all.len, 3);
    for (all[all.len - n ..], 0..) |*x, i| g.text(.small, a.x + 12, a.y + 8 + @as(i32, @intCast(i)) * 16, switch (x.kind) {
        .says => 0xc3c8d8,
        .wrong => style.red,
        .wants => style.cv,
    }, style.fit(x.text(), style.small(a.w - 24)));
}
/// A control that was only typed has nothing that could be read, but it can be told.
fn wantsAll(b: *const Box, f: Drawing.Field) bool {
    if (Drawing.wordAt(b, 1) != null) return false;
    return switch (f) {
        .name, .send, .receive => true,
        .low, .high, .log => switch (Drawing.control(b).?) {
            .hsl, .vsl, .nbx => true,
            else => false,
        },
        .steps => switch (Drawing.control(b).?) {
            .hradio, .vradio => true,
            else => false,
        },
        else => false,
    };
}
/// The objects, in the place of the browser.
pub fn drawShelf(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const l = &ui.lab.pond;
    const a = ui.areas().side;
    const pd = pdOf(module(ui, s).?);
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    g.rect(a.x + a.w - 1, a.y, 1, a.h, style.edge);
    var buf: [Label.room + 2]u8 = undefined;
    const field = Area{ .x = a.x + 8, .y = a.y + 5, .w = a.w - 17, .h = 22 };
    g.rect(field.x, field.y, field.w, field.h, style.back);
    g.frame(field.x, field.y, field.w, field.h, if (l.wants_words) style.teal else style.edge);
    const words = l.words.text();
    g.text(.body, field.x + 6, field.y + 4, if (words.len > 0 or l.wants_words) style.bright else style.dim, if (l.wants_words) style.tail(style.print(&buf, "{s}_", .{words}), style.body(field.w - 28)) else if (words.len > 0) style.fit(words, style.body(field.w - 28)) else "Search objects");
    ui.hit(field.x, field.y, field.w, field.h, .{ .lab = .{ .pond = .look_for } });
    if (words.len > 0) {
        g.center(.body, field.x + field.w - 10, field.y + 11, style.dim, "×", 0);
        ui.hit(field.x + field.w - 20, field.y, 20, 22, .{ .lab = .{ .pond = .forget } });
    }
    const list = Area{ .x = a.x, .y = a.y + 32, .w = a.w - 1, .h = a.h - 32 };
    const top = &ui.lab.top;
    top.* = std.math.clamp(top.*, 0, @max(0, ui.lab.tall - list.h));
    ui.within(list);
    defer ui.whole();
    var y = list.y - top.*;
    const line = 18;
    var some = false;
    for (pd.package.files.items, 0..) |f, i| {
        if (i == 0 or !std.mem.endsWith(u8, f.name, ".pd") or !wanted(words, f.name, "")) continue;
        if (!some) {
            title(ui, list, y, "Patches of this song", null);
            y += line;
            some = true;
        }
        item(ui, list, y, std.fs.path.stem(f.name), "A file of its own", style.teal, .{ .part = @intCast(i) });
        y += line;
    }
    for (std.enums.values(objects.Shelf)) |shelf| {
        var any = false;
        for (&objects.all) |*o| any = any or o.shelf == shelf and wanted(words, o.name, o.what);
        if (!any) continue;
        const shut = l.closed.contains(shelf) and words.len == 0;
        title(ui, list, y, shelf.title(), .{ .shelf = shelf });
        style.arrow(g, list.x + 12, y + 8, !shut, style.dim);
        y += line;
        if (shut) continue;
        for (&objects.all, 0..) |*o, i| {
            if (o.shelf != shelf or !wanted(words, o.name, o.what)) continue;
            item(ui, list, y, o.name, o.what, colorOf(shelf), .{ .object = @intCast(i) });
            y += line;
        }
    }
    if (y == list.y - top.*) g.text(.small, list.x + 14, list.y + 8, style.dim, "Any object can be typed: double-click");
    ui.lab.tall = y + top.* - list.y;
    if (ui.lab.tall > list.h) {
        const long = @max(20, @divTrunc(list.h * list.h, ui.lab.tall));
        g.rect(list.x + list.w - 4, list.y + @divTrunc((list.h - long) * top.*, @max(1, ui.lab.tall - list.h)), 3, long, style.edge);
    }
}
fn wanted(words: []const u8, name: []const u8, what: []const u8) bool {
    var it = std.mem.tokenizeScalar(u8, words, ' ');
    while (it.next()) |x| if (std.ascii.findIgnoreCase(name, x) == null and std.ascii.findIgnoreCase(what, x) == null) return false;
    return true;
}
fn colorOf(shelf: objects.Shelf) u32 {
    return switch (shelf) {
        .boxes => style.bright,
        .controls => style.cv,
        .sound, .filters, .shaping => style.audio,
        .notes => style.lanes[1],
        .timing => style.lanes[2],
        .messages, .maths => style.dim,
        .inside => style.teal,
    };
}
fn title(ui: *Ui, a: Area, y: i32, text: []const u8, what: ?Press) void {
    ui.screen.rect(a.x, y, a.w, 17, style.panel);
    ui.screen.text(.small, a.x + 22, y + 2, style.bright, text);
    if (what) |x| ui.hit(a.x, y, a.w, 18, .{ .lab = .{ .pond = x } });
}
fn item(ui: *Ui, a: Area, y: i32, name: []const u8, what: []const u8, color: u32, press_: Press) void {
    if (y + 18 <= a.y or y >= a.y + a.h) return;
    const g = &ui.screen;
    g.rect(a.x + 10, y + 3, 3, 11, color);
    g.text(.small, a.x + 20, y + 2, style.bright, style.fit(name, 13));
    g.text(.small, a.x + 105, y + 2, style.dim, style.fit(what, style.small(a.w - 111)));
    ui.hit(a.x, y, a.w, 18, .{ .lab = .{ .pond = press_ } });
}
pub fn hint(ui: *const Ui) []const u8 {
    const l = &ui.lab.pond;
    if (l.writing != null) return "Return keeps it, Esc does not. Tab takes the word that is offered, and the arrows choose another one.";
    if (l.play) return "The mouse plays: click messages and buttons, turn sliders, drag numbers. Esc goes back to building.";
    return "Double-click to write, also on a cord. A cord pulled into the open asks for a box. Option-drag cuts cords. J joins, T tidies.";
}
