//! Lab page. Electrical nets use pin labels, independent of screen layout.
//! Static plots and Protein export run in the editor. Transients run in a child process.
const std = @import("std");
const analog = @import("analog");
const net = analog.network;
const Board = analog.Board;
const catalog = analog.parts.catalog;
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Shapes = @import("shapes.zig");
const style = @import("style.zig");
const Area = style.Area;
const Self = @This();
const Meter = @import("circuit_meter.zig");
const nets = [_][]const u8{ "GND", "IN", "OUT", "N3", "N4", "N5", "N6", "N7", "N8", "N9" };
const colors = [_]u32{ style.dim, style.cv, style.teal, style.audio, 0xff96c8, 0xc4afff, 0xaadc6a, 0xff855b, 0x77deff, 0xef9aab };
pub const Press = union(enum) {
    open,
    back,
    example,
    clear,
    save,
    load,
    slot,
    library,
    page,
    testing,
    measure: Meter.Action,
    build,
    remove,
    part: u8,
    item: u8,
    terminal: u8,
    change: i8,
    net_id: u8,
    scope,
};
pub const Grip = struct { model: ?u8, x: i32, y: i32, dx: i32 = 0, dy: i32 = 0 };
visible: bool = false,
board: Board = Board.example(),
selected: u8 = 0,
history: [12]Board = undefined,
cursor: usize = 0,
end: usize = 0,
right: bool = false,
slot: u8 = 1,
meter: Meter = .{},
page: usize = 0,
custom: [catalog.len * 16]analog.parts.Stock = undefined,
stock: usize = 0,
confirm: ?std.meta.Tag(Press) = null,
dirty: bool = true,
fault: ?anyerror = null,
trace: [97]net.Response = undefined,
probe: usize = 12,
limits: [2]f64 = .{ 0, 0 },

// Swap the board with history[cursor] when traveling in either direction.
// This history is local to the bench. It never edits a song or Protein draft.
fn remember(b: *Self, old: Board) void {
    if (std.meta.eql(old, b.board)) return;
    b.meter.invalidate();
    if (b.cursor == b.history.len) {
        std.mem.copyForwards(Board, b.history[0 .. b.history.len - 1], b.history[1..]);
        b.cursor -= 1;
    }
    b.history[b.cursor] = old;
    b.cursor += 1;
    b.end = b.cursor;
    b.dirty = true;
}
pub fn command(ui: *Ui, s: *Session, what: Ui.Command) bool {
    const b = &ui.lab.bench;
    if (b.meter.visible) return switch (what) {
        .undo, .redo, .delete, .cut, .copy, .paste, .duplicate, .all, .rename => true,
        else => false,
    };
    switch (what) {
        .undo, .redo => {
            if (what == .undo and b.cursor == 0 or what == .redo and b.cursor == b.end) return true;
            if (what == .undo) b.cursor -= 1;
            std.mem.swap(Board, &b.board, &b.history[b.cursor]);
            if (what == .redo) b.cursor += 1;
            b.confirm = null;
            b.meter.invalidate();
            b.selected = @min(b.selected, b.board.count -| 1);
            b.dirty = true;
        },
        .delete => ui.say(press(ui, s, .remove, 0, 0)),
        .cut, .copy, .paste, .duplicate, .all, .rename => ui.status = "Use the bench controls to edit this circuit.",
        else => return false,
    }
    return true;
}
fn area(ui: *const Ui) Area {
    const a = ui.areas().main;
    return .{ .x = a.x + 150, .y = a.y + 40, .w = @max(140, a.w - 162), .h = @max(68, a.h - 206) };
}
fn point(a: Area, it: Board.Item) [2]i32 {
    return .{ a.x + 58 + @divTrunc(@as(i32, it.x) * (a.w - 116), 1000), a.y + 29 + @divTrunc(@as(i32, it.y) * (a.h - 58), 1000) };
}
fn coord(x: i32, w: i32) u16 {
    return @intCast(std.math.clamp(@divTrunc(x * 1000, w), 0, 1000));
}
fn current(b: *Self) ?*Board.Item {
    if (b.selected >= b.board.count) return null;
    return &b.board.items[b.selected];
}
fn library(b: *Self, ui: *Ui, s: *Session) !void {
    b.page = 0;
    if (b.stock != 0) {
        b.stock = 0;
        return;
    }
    const alloc = s.engine.alloc;
    const io = ui.io orelse return error.NoPlace;
    const folder = ui.lab.shapes.folder;
    if (folder.len == 0) return error.NoPlace;
    const name = "Parts.json";
    const path = try std.fs.path.join(alloc, &.{ folder, name });
    defer alloc.free(path);
    const data = std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .limited(65536)) catch |err| switch (err) {
        error.FileNotFound => blk: {
            const template = try std.json.Stringify.valueAlloc(alloc, catalog, .{ .whitespace = .indent_2 });
            errdefer alloc.free(template);
            if (try Shapes.store(alloc, io, folder, name, template, 65536, false) == .there) return error.FileAlreadyExists;
            ui.status = "Edit Parts.json in the Proteins folder, then switch back to MY PARTS to reload.";
            break :blk template;
        },
        else => return err,
    };
    defer alloc.free(data);
    const parsed = try std.json.parseFromSlice([]analog.parts.Stock, alloc, data, .{});
    defer parsed.deinit();
    if (parsed.value.len == 0 or parsed.value.len > b.custom.len) return error.InvalidPartsLibrary;
    b.stock = parsed.value.len;
    @memcpy(b.custom[0..b.stock], parsed.value);
}
fn pick(b: *const Self, i: u8, x: u16, y: u16) Board.Item {
    if (b.stock == 0) return .make(i, x, y, 1, 2);
    const v = b.custom[i];
    return .{ .own = v, .amount = v.amount, .x = x, .y = y };
}
fn file(b: *Self, ui: *Ui, s: *Session, save: bool, replace: bool) !void {
    const alloc = s.engine.alloc;
    const io = ui.io orelse return error.NoPlace;
    const folder = ui.lab.shapes.folder;
    if (folder.len == 0) return error.NoPlace;
    var buf: [48]u8 = undefined;
    const name = try std.fmt.bufPrint(&buf, "Bench-{d}.circuit.json", .{b.slot});
    if (save) {
        const data = try std.json.Stringify.valueAlloc(alloc, b.board, .{ .whitespace = .indent_2 });
        defer alloc.free(data);
        if (try Shapes.store(alloc, io, folder, name, data, 65536, replace) == .there) {
            b.confirm = .save;
            ui.status = "This slot is in use. Click SAVE again to replace its circuit.";
            return;
        }
        ui.status = "Circuit saved with the local Protein library.";
    } else {
        const path = try std.fs.path.join(alloc, &.{ folder, name });
        defer alloc.free(path);
        const data = try std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .limited(65536));
        defer alloc.free(data);
        b.board = try Board.load(alloc, data);
        b.selected = 0;
        b.dirty = true;
        ui.status = "Circuit recalled.";
    }
}
pub fn press(ui: *Ui, s: *Session, what: Press, x: i32, y: i32) !void {
    const b = &ui.lab.bench;
    ui.focus = .lab;
    if (what == .testing) {
        b.meter.visible = !b.meter.visible;
        b.meter.confirm_save = false;
        b.confirm = null;
        return;
    }
    if (what == .measure) {
        if (b.meter.visible) try b.meter.press(ui, s, what.measure);
        return;
    }
    if (b.meter.visible and what != .open and what != .back) return;
    b.dirty = true;
    const old = b.board;
    defer b.remember(old);
    const prior = b.confirm;
    b.confirm = null;
    const a = area(ui);
    switch (what) {
        .measure, .testing => unreachable,
        .page => if (b.stock != 0) {
            b.page = (b.page + 1) % ((b.stock + catalog.len - 1) / catalog.len);
        },
        .open => {
            if (!Ui.Lab.flush(ui, s)) return;
            b.meter.visible = false;
            b.visible = true;
        },
        .back => b.visible = false,
        .library => return b.library(ui, s),
        .slot => b.slot = b.slot % 8 + 1,
        .clear, .example, .load => {
            if (b.board.count != 0 and prior != std.meta.activeTag(what)) {
                b.confirm = std.meta.activeTag(what);
                ui.status = "Click again to replace the drawing. SAVE keeps a copy.";
                return;
            }
            if (what == .load) return b.file(ui, s, false, false);
            b.board = if (what == .example) Board.example() else .{ .version = 1 };
            b.selected = 0;
            b.dirty = true;
        },
        .save => return b.file(ui, s, true, prior == .save),
        .build => {
            var buf: [8192]u8 = undefined;
            var list: [net.max_parts]net.Part = undefined;
            const source = try analog.transfer.protein(&buf, b.board.netlist(&list), s.engine.rate);
            try Ui.Lab.make(ui, s, &.{ .sort = .effect, .text = source, .what = "", .name = "" });
            b.visible = false;
        },
        .part => |i| ui.drag = .{ .lab = .{ .bench = .{ .model = i, .x = x, .y = y } } },
        .item => |i| {
            b.selected = i;
            const at = point(a, (b.current() orelse return).*);
            ui.drag = .{ .lab = .{ .bench = .{ .model = null, .x = x, .y = y, .dx = x - at[0], .dy = y - at[1] } } };
        },
        .terminal => |i| {
            b.selected = i / 2;
            b.right = i % 2 != 0;
        },
        .remove => {
            b.board.remove(b.selected);
            b.selected = @min(b.selected, b.board.count -| 1);
            b.dirty = true;
        },
        .net_id => |id| {
            const it = b.current() orelse return;
            if (b.right) it.b = id else it.a = id;
            b.dirty = true;
        },
        .change => |step| {
            const it = b.current() orelse return;
            it.amount = std.math.clamp(switch (step) {
                -10 => it.amount / 10,
                10 => it.amount * 10,
                -1 => it.amount - 1,
                1 => it.amount + 1,
                else => it.entry().amount,
            }, 0.001, 10000000);
            b.dirty = true;
        },
        .scope => b.probe = @intCast(std.math.clamp(@divTrunc((x - a.x) * 96, a.w - 1), 0, 96)),
    }
}
pub fn drop(ui: *Ui, g: Grip, x: i32, y: i32) void {
    const b = &ui.lab.bench;
    const a = area(ui);
    if (!a.has(x, y) or !b.visible or b.meter.visible) return;
    const old = b.board;
    defer b.remember(old);
    const left = coord(x - g.dx - a.x - 58, a.w - 116);
    const top = coord(y - g.dy - a.y - 29, a.h - 58);
    if (g.model) |i| {
        b.board.add(b.pick(i, left, top)) catch |e| return ui.say(e);
        b.selected = b.board.count - 1;
        b.right = false;
        b.dirty = true;
    } else if (b.current()) |it| {
        it.x = left;
        it.y = top;
    }
}
fn f(n: anytype) f32 {
    return @floatFromInt(n);
}
// Screen.line takes backing pixels. Hit testing and layout use points.
fn traceLine(ui: *Ui, x0: f32, y0: f32, x1: f32, y1: f32, width: f32, color: u32) void {
    const scale = @import("../screen.zig").scale;
    ui.screen.line(x0 * scale, y0 * scale, x1 * scale, y1 * scale, width * scale, color);
}
fn button(ui: *Ui, x: i32, y: i32, w: i32, label: []const u8, color: u32, lit: bool, action: Press) void {
    ui.small(x, y, w, 19, label, color, lit, .{ .lab = .{ .bench = action } });
}
fn freq(i: usize) f64 {
    return 20 * @exp2(@as(f64, @floatFromInt(i)) * @log2(@as(f64, 1000)) / 96);
}
fn db(v: f64) f64 {
    return 20 * std.math.log10(@max(1e-9, v));
}
fn sweep(b: *Self) !void {
    var list: [net.max_parts]net.Part = undefined;
    const p = b.board.netlist(&list);
    for (&b.trace, 0..) |*v, i| v.* = try net.response(p, freq(i));
    if (b.current()) |it| {
        const delta = @as(f64, @floatFromInt(it.entry().tolerance)) * 0.01;
        const nominal = p[b.selected].value;
        for ([_]f64{ 1 - delta, 1 + delta }, &b.limits) |factor, *limit| {
            p[b.selected].value = nominal * factor;
            limit.* = db((try net.response(p, freq(b.probe))).gain);
        }
    }
}
fn drawScope(b: *Self, ui: *Ui, a: Area) void {
    const g = &ui.screen;
    var buf: [192]u8 = undefined;
    const y = a.y + a.h + 70;
    if (b.dirty) {
        b.fault = null;
        b.sweep() catch |e| {
            b.fault = e;
        };
        b.dirty = false;
    }
    g.rect(a.x, y, a.w, 66, style.back);
    if (b.fault) |e| {
        g.text(.body, a.x + 8, y + 20, style.red, style.print(&buf, "Check nets    /    {t}", .{e}));
        return;
    }
    for (0..4) |i| g.rect(a.x + @divTrunc(@as(i32, @intCast(i)) * (a.w - 1), 3), y, 1, 66, style.edge);
    for (0..5) |i| g.rect(a.x, y + @as(i32, @intCast(i)) * 16, a.w, 1, style.edge);
    var last: f32 = 0;
    const width = f(a.w - 1) / 96;
    for (b.trace, 0..) |v, i| {
        const xx = f(a.x) + width * f(i);
        const yy = f(y) + @as(f32, @floatCast(std.math.clamp(-db(v.gain), 0, 64)));
        if (i != 0) traceLine(ui, xx - width, last, xx, yy, 1.6, style.teal);
        if (i == b.probe) g.rect(@intFromFloat(xx), y, 1, 66, style.cv);
        last = yy;
    }
    const at = b.trace[b.probe];
    if (b.current() != null) {
        g.text(.small, a.x - 138, y + 4, style.dim, "PINNED PART  /  dB");
        g.text(.small, a.x - 138, y + 21, style.bright, style.print(&buf, "- tol    {d:.3}", .{b.limits[0]}));
        g.text(.small, a.x - 138, y + 38, style.bright, style.print(&buf, "+ tol    {d:.3}", .{b.limits[1]}));
    }
    g.text(.small, a.x, y + 71, style.bright, style.fit(style.print(&buf, "20 Hz - 20 kHz     /     {d:.1} Hz     {d:.2} dB     {d:.1} deg     /     16 dB per div", .{ freq(b.probe), db(at.gain), at.phase }), style.small(a.w)));
    ui.hit(a.x, y, a.w, 66, .{ .lab = .{ .bench = .scope } });
}
fn legend(buf: []u8, e: analog.parts.Entry, value: f64, cells: usize) []const u8 {
    var tmp: [48]u8 = undefined;
    const unit: []const u8 = if (e.kind == .resistor) "R" else "nF";
    const v = style.print(&tmp, "{d}", .{value});
    const digits = if (v.len <= 9) v else style.print(&tmp, "{e:.3}", .{value});
    return style.print(buf, "{s}  {s}{s}", .{ style.fit(e.ref, cells -| (digits.len + unit.len + 2)), digits, unit });
}
fn symbol(ui: *Ui, x: i32, y: i32, it: Board.Item, lit: bool) void {
    const g = &ui.screen;
    const e = it.entry();
    const col = if (lit) @as(u32, style.cv) else style.bright;
    var buf: [56]u8 = undefined;
    g.rect(x - 54, y - 23, 108, 47, style.panel);
    g.frame(x - 54, y - 23, 108, 47, if (lit) style.cv else style.edge);
    g.center(.small, x, y - 13, col, legend(&buf, e, it.effective(), 17), 0);
    g.rect(x - 39, y + 3, 27, 2, col);
    g.rect(x + 12, y + 3, 27, 2, col);
    if (e.kind == .capacitor) {
        g.rect(x - 12, y + 3, 9, 2, col);
        g.rect(x + 3, y + 3, 9, 2, col);
        for ([_]i32{ -4, 3 }) |d| g.rect(x + d, y - 4, 2, 16, col);
    } else g.frame(x - 12, y - 1, 24, 10, col);
}
pub fn draw(ui: *Ui) void {
    const g = &ui.screen;
    const b = &ui.lab.bench;
    const m = ui.areas().main;
    const a = area(ui);
    var buf: [192]u8 = undefined;
    ui.within(m);
    defer ui.whole();
    g.rect(m.x, m.y, m.w, m.h, style.deep);
    if (b.meter.visible and m.w >= 637 and m.h >= 385) return b.meter.draw(ui, m);
    button(ui, m.x + 8, m.y + 8, 52, "BACK", style.dim, false, .back);
    if (m.w < 637 or m.h < 385) {
        g.text(.small, m.x + 70, m.y + 11, style.cv, "Expand Lab to use the circuit bench.");
        return;
    }
    button(ui, m.x + 68, m.y + 8, 101, "TEST BENCH", style.teal, false, .testing);
    if (m.w > 786) g.text(.body, m.x + 184, m.y + 11, style.bright, "CIRCUIT BENCH");
    const right = m.x + m.w;
    const y = m.y + 8;
    button(ui, right - 456, y, 54, "CLEAR", style.red, b.confirm == .clear, .clear);
    button(ui, right - 396, y, 62, "PULSE RC", style.dim, b.confirm == .example, .example);
    button(ui, right - 324, y, 64, style.print(&buf, "SLOT {d}", .{b.slot}), style.cv, false, .slot);
    button(ui, right - 254, y, 54, "LOAD", style.dim, b.confirm == .load, .load);
    button(ui, right - 194, y, 54, "SAVE", style.dim, b.confirm == .save, .save);
    button(ui, right - 126, y, 114, "MAKE PROTEIN", style.teal, false, .build);
    g.text(.small, m.x + 12, a.y, style.dim, if (b.stock > catalog.len) "DRAG PARTS" else "PARTS   /   DRAG");
    const first = b.page * catalog.len;
    const pitch: i32 = if (m.h < 404) 28 else 31;
    for (first..if (b.stock == 0) catalog.len else @min(b.stock, first + catalog.len)) |i| {
        const e = if (b.stock == 0) catalog[i] else b.custom[i].entry();
        const top = a.y + 18 + @as(i32, @intCast(i - first)) * pitch;
        const col = if (e.kind == .resistor) @as(u32, style.cv) else style.audio;
        g.rect(m.x + 10, top, 128, pitch - 3, style.raised);
        g.rect(m.x + 10, top, 3, pitch - 3, col);
        g.text(.small, m.x + 18, top + 8, col, legend(&buf, e, e.measured orelse e.amount, 19));
        ui.hit(m.x + 10, top, 128, pitch - 3, .{ .lab = .{ .bench = .{ .part = @intCast(i) } } });
    }
    if (b.stock > catalog.len) button(ui, m.x + 97, a.y - 3, 41, style.print(&buf, "{d} >", .{b.page + 1}), style.cv, false, .page);
    button(ui, m.x + 10, a.y + 19 + 7 * pitch, 128, if (b.stock == 0) "MY PARTS" else "FACTORY PARTS", style.audio, false, .library);
    g.rect(a.x, a.y, a.w, a.h, style.back);
    var row: i32 = 12;
    while (row < a.h) : (row += 16) {
        var col: i32 = 12;
        while (col < a.w) : (col += 16) g.rect(a.x + col, a.y + row, 2, 2, style.edge);
    }
    g.text(.small, a.x + 10, a.y + 8, style.dim, style.print(&buf, "RC    /    {d} OF 16     /     MATCH LABELS TO JOIN PINS", .{b.board.count}));
    var prior: [10]?[2]i32 = @splat(null);
    for (b.board.items[0..b.board.count]) |it| {
        const pt = point(a, it);
        for ([_]u8{ it.a, it.b }, [_]i32{ -54, 54 }) |id, off| {
            const x = pt[0] + off;
            const yy = pt[1] + 4;
            if (prior[id]) |p| {
                const middle = @divTrunc(x + p[0], 2);
                traceLine(ui, f(x), f(yy), f(middle), f(yy), 1, colors[id]);
                traceLine(ui, f(middle), f(yy), f(middle), f(p[1]), 1, colors[id]);
                traceLine(ui, f(middle), f(p[1]), f(p[0]), f(p[1]), 1, colors[id]);
            }
            prior[id] = .{ x, yy };
        }
    }
    // Draw the three port flags above their respective nets.
    for (prior[0..3], 0..) |port, i| {
        const node = port orelse continue;
        const dx: i32 = if (i == 1) -38 else 38;
        const end = std.math.clamp(node[0] + dx, a.x + 18, a.x + a.w - 18);
        const end_y = std.math.clamp(node[1] + @as(i32, if (i == 0) 46 else -46), a.y + 19, a.y + a.h - 15);
        traceLine(ui, f(node[0]), f(node[1]), f(end), f(node[1]), 1, colors[i]);
        traceLine(ui, f(end), f(node[1]), f(end), f(end_y), 1, colors[i]);
        g.rect(end - 15, end_y - 8, 30, 16, colors[i]);
        g.center(.small, end, end_y, style.back, nets[i], 0);
    }
    for (b.board.items[0..b.board.count], 0..) |it, i| {
        const x, const yy = point(a, it);
        symbol(ui, x, yy, it, b.selected == i);
        ui.hit(x - 26, yy - 22, 52, 45, .{ .lab = .{ .bench = .{ .item = @intCast(i) } } });
        for ([_]u8{ it.a, it.b }, [_]i32{ -53, 27 }, 0..) |id, d, j| {
            button(ui, x + d, yy + 1, 26, nets[id], colors[id], i == b.selected and b.right == (j == 1), .{ .terminal = @intCast(2 * i + j) });
        }
    }
    const base = a.y + a.h + 5;
    if (b.current()) |it| {
        const entry = it.entry();
        g.text(.small, a.x, base + 5, style.bright, style.fit(style.print(&buf, "{s} +/-{d}%  {s}", .{ @tagName(entry.origin), entry.tolerance, entry.source }), style.small(a.w - 260)));
        for ([_]i8{ -10, -1, 0, 1, 10 }, [_][]const u8{ "/10", "-1", "RESET", "+1", "x10" }, 0..) |n, title, i| button(ui, right - 266 + @as(i32, @intCast(i)) * 41, base, 39, title, style.dim, false, .{ .change = n });
        button(ui, right - 60, base, 48, "DEL", style.red, false, .remove);
        const id = if (b.right) it.b else it.a;
        g.text(.small, a.x, base + 32, style.bright, if (b.right) "RIGHT PIN" else "LEFT PIN");
        const stride = @divTrunc(a.w - 74, 10);
        for (nets, 0..) |label, i| button(ui, a.x + 74 + @as(i32, @intCast(i)) * stride, base + 26, stride - 3, label, colors[i], i == id, .{ .net_id = @intCast(i) });
    }
    b.drawScope(ui, a);
    if (ui.drag == .lab and ui.drag.lab == .bench) {
        const d = ui.drag.lab.bench;
        if (d.model) |id| symbol(ui, d.x, d.y, b.pick(id, 0, 0), true) else if (b.current()) |it| symbol(ui, d.x - d.dx, d.y - d.dy, it.*, true);
    }
}
