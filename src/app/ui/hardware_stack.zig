//! The Session mixer and the floating desk share the same three return strips.
//! Hold IDs across frames, never a track index or a pointer into a live graph.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Stack = @import("../hardware_stack.zig");
const Module = @import("../../rack/module.zig");
const Label = @import("../../rack/label.zig");
const sig = @import("../../rack/signal.zig");
const style = @import("style.zig");
const print = style.print;
const Column = Ui.Mix.Column;

const gold = 0xeeb875;
const face = 0x272d30;
const muted = 0xaab6b4;
const inset = 0x111618;
const tint = [_]u32{ 0x82dfc3, 0xeeb875, 0x9ebaf4 };
const Kind = enum { output, channel, input };

pub const Press = struct {
    id: u32,
    what: enum { grid, desk, add, remove, output, channel, input, mode, page, choose, cancel },
    arg: i16 = 0,

    pub fn edits(p: Press) bool {
        return switch (p.what) {
            .add, .remove, .choose => true,
            else => false,
        };
    }
};
pub const Picker = struct {
    id: u32,
    kind: Kind,
    page: usize = 0,
    stereo: bool = true,
    // A new device can be plugged into the same port before mouse down.
    names: [4]Label = @splat(.{}),

    fn pages(p: Picker, s: *const Session) usize {
        if (p.kind == .input) return sig.inputs / (if (p.stereo) @as(usize, 32) else 16);
        var count: usize = 0;
        for (&s.goals) |*name| count += @intFromBool(name.len != 0);
        return @max(1, (count + 3) / 4);
    }
};

fn action(p: Press) Ui.Action {
    return .{ .mix = .{ .stack = p } };
}

fn indexOf(s: *const Session, i: usize, id: u32) ?usize {
    for (Stack.layers(s, i), 0..) |m, j| if (m != null and m.?.id == id) return j;
    return null;
}
pub fn owns(s: *const Session, m: *const Module) bool {
    if (m.kind != .pigeon) return false;
    const i = s.stripOf(m.id) orelse return false;
    return indexOf(s, i, m.id) != null;
}

pub fn press(ui: *Ui, s: *Session, p: Press) void {
    const d = &ui.mix;
    const i = s.stripOf(p.id) orelse return;
    const track = &s.strips.items[i];
    if (track.sort() != .midi or track.under != 0) return;
    if (p.what == .grid or p.what == .desk) {
        if (track.module.id != p.id or ui.navigationBlocked()) return;
        const grid = p.what == .grid;
        const current = if (grid) ui.low and ui.tab == .mix and s.open.strip == i else d.selected == track.channel.id;
        d.route = null;
        d.page = if (current and d.page == .stack) .channel else .stack;
        if (grid) {
            ui.select(s, i);
            ui.tab = .mix;
            ui.low = true;
            ui.focus = .track;
            if (ui.workspace.pane == .maximum) ui.sizePane(s, .restore);
        } else d.selected = track.channel.id;
        return;
    }
    if (d.page != .stack) return;
    if (p.edits() and s.mix.preview) {
        ui.status = "Keep or cancel the mix preview before changing hardware routes.";
        return;
    }
    if (p.what == .add) {
        if (track.module.id != p.id or p.arg < 0 or p.arg >= Stack.count) return;
        _ = Stack.add(s, i, @intCast(p.arg)) catch |e| return ui.say(e);
        d.route = null;
        ui.status = "Choose a MIDI output and set its channel. Select an input to bring the sound back.";
        return;
    }
    const k = indexOf(s, i, p.id) orelse return;
    const m = s.patch.find(p.id) orelse return;
    if (m.kind != .pigeon) return;
    switch (p.what) {
        .remove => {
            Stack.remove(s, i, k) catch |e| return ui.say(e);
            d.route = null;
        },
        .input, .output, .channel => {
            const kind: Kind = switch (p.what) {
                .input => .input,
                .output => .output,
                else => .channel,
            };
            var chooser = Picker{ .id = p.id, .kind = kind };
            if (kind == .input) {
                if (Module.Pigeon.way(m)) |way| {
                    const pair = Module.wayOf(way);
                    chooser.stereo = pair[0] != pair[1];
                    chooser.page = pair[0] / (if (chooser.stereo) @as(usize, 32) else 16);
                }
                ui.status = "Choose a mono input or stereo pair. Dim inputs are offline. Shift skips four pages.";
            } else if (kind == .output) {
                var n: usize = 0;
                for (&s.goals) |*name| {
                    if (name.len == 0) continue;
                    if (std.mem.eql(u8, name.text(), m.state.pigeon.name.text())) chooser.page = n / 4;
                    n += 1;
                }
            }
            d.route = chooser;
        },
        .cancel => d.route = null,
        .page, .mode, .choose => {
            const picker = if (d.route) |*v| v else return;
            if (picker.id != p.id) return;
            if (p.what == .page) {
                const pages: i32 = @intCast(picker.pages(s));
                const step: i32 = if (ui.fine and pages > 4) 4 else 1;
                picker.page = @intCast(@mod(@as(i32, @intCast(picker.page)) + step * p.arg, pages));
                return;
            }
            if (p.what == .mode) {
                const stereo = p.arg == 1;
                if (picker.kind == .input and picker.stereo != stereo) {
                    picker.page = if (stereo) picker.page / 2 else picker.page * 2;
                    picker.stereo = stereo;
                }
                return;
            }
            switch (picker.kind) {
                .output => {
                    const name: Label = if (p.arg < 0) .{} else blk: {
                        if (p.arg >= picker.names.len) return;
                        const label = picker.names[@intCast(p.arg)];
                        if (Session.Pigeons.portOf(s, &label) == null) {
                            ui.status = "MIDI output disconnected. Choose a connected device.";
                            return;
                        }
                        break :blk label;
                    };
                    m.state.pigeon.name = name;
                },
                .input, .channel => {
                    const parameter: u8 = if (picker.kind == .input) 1 else 0;
                    if (p.arg < 0 or p.arg > m.about.params[parameter].max) return;
                    Session.Hands.pick(s, .{ .id = m.id, .index = parameter }, p.arg);
                },
            }
            d.route = null;
            _ = Session.Pigeons.tend(s);
        },
        .grid, .desk, .add => unreachable,
    }
}

// A large disclosure arrow is distinct from the small group-folder triangle.
pub fn arrow(ui: *Ui, s: *const Session, i: usize, x: i32, y: i32, color: u32, desk: bool) void {
    const g = &ui.screen;
    const track = &s.strips.items[i];
    const open = ui.mix.page == .stack and if (desk) ui.mix.selected == track.channel.id else ui.low and ui.tab == .mix and i == s.open.strip;
    const origin = if (open) @as(i32, 9) else 7;
    for (0..19) |j| {
        const k: i32 = @intCast(j);
        if (open) g.fine(2 * x + 13 + k, 2 * y + origin + 6 + @min(k, 18 - k), 1, 7, color) else g.fine(2 * x + origin + 8 + @min(k, 18 - k), 2 * y + 15 + k, 7, 1, color);
    }
    ui.hit(x, y, 22, 24, action(.{ .id = track.module.id, .what = if (desk) .desk else .grid }));
}

fn menu(c: Column, h: i32, p: *Picker, m: *Module) void {
    const g = &c.ui.screen;
    const w = c.w;
    const step = @divTrunc(h + 2, 6);
    const box = step - 3;
    const cell = @divTrunc(w + 3, 4);
    const id = p.id;
    var buf: [48]u8 = undefined;
    const is_output = p.kind == .output;
    if (p.kind == .input) {
        for ([_][]const u8{ "MONO", "STEREO" }, 0..) |name, k| {
            c.ui.small(c.x + cell * @as(i32, @intCast(k)), c.y, cell - 3, box, name, style.audio, (k == 1) == p.stereo, action(.{ .id = id, .what = .mode, .arg = @intCast(k) }));
        }
    } else g.text(.small, c.x + 3, c.y + @divTrunc(box - 12, 2), gold, if (is_output) "MIDI OUT" else "MIDI CHANNEL");
    const special: i16 = if (is_output) -1 else if (p.kind == .input) 0 else 16;
    c.ui.small(c.x + 2 * cell, c.y, cell - 3, box, if (p.kind == .channel) "MPE" else "NONE", muted, p.kind == .channel and m.get(0) == 16, action(.{ .id = id, .what = .choose, .arg = special }));
    c.ui.small(c.x + 3 * cell, c.y, cell - 3, box, "BACK", gold, false, action(.{ .id = id, .what = .cancel }));
    p.page = @min(p.page, p.pages(c.s) - 1);
    if (is_output) {
        p.names = @splat(.{});
        var n: usize = 0;
        for (&c.s.goals) |*name| {
            if (name.len == 0) continue;
            defer n += 1;
            if (n < p.page * 4) continue;
            const row = n - p.page * 4;
            if (row >= p.names.len) break;
            p.names[row] = name.*;
            const selected = std.mem.eql(u8, m.state.pigeon.name.text(), name.text());
            c.ui.small(c.x, c.y + @as(i32, @intCast(row + 1)) * step, w, box, name.text(), style.teal, selected, action(.{ .id = id, .what = .choose, .arg = @intCast(row) }));
        }
        if (n == 0) {
            g.text(.small, c.x + 6, c.y + 2 * step, muted, "No MIDI outputs connected.");
            g.text(.small, c.x + 6, c.y + 3 * step, muted, "Check MIDI settings.");
        }
    } else for (0..16) |j| {
        const x = c.x + @as(i32, @intCast(j % 4)) * cell;
        const y = c.y + @as(i32, @intCast(1 + j / 4)) * step;
        if (p.kind == .channel) {
            c.ui.small(x, y, cell - 3, box, print(&buf, "{d}", .{j + 1}), style.teal, m.get(0) == j, action(.{ .id = id, .what = .choose, .arg = @intCast(j) }));
        } else {
            const number = p.page * 16 + j;
            const a: u8 = @intCast(if (p.stereo) 2 * number else number);
            const b: u8 = if (p.stereo) a + 1 else a;
            const way = Module.wayFor(a, b);
            const option: i16 = @intCast(@as(usize, way) + 1);
            c.ui.small(x, y, cell - 3, box, Module.wayName(way), if (b < c.s.inputs) style.audio else style.dim, m.get(1) == option, action(.{ .id = id, .what = .choose, .arg = option }));
        }
    }
    const foot = c.y + 5 * step;
    const pages = p.pages(c.s);
    if (pages > 1 and p.kind != .channel) {
        c.ui.small(c.x, foot, cell - 3, box, "PREV", muted, false, action(.{ .id = id, .what = .page, .arg = -1 }));
        g.center(.small, c.x + @divTrunc(w, 2), foot + @divTrunc(box, 2), muted, print(&buf, "{d} / {d}", .{ p.page + 1, pages }), 0);
        c.ui.small(c.x + 3 * cell, foot, cell - 3, box, "NEXT", muted, false, action(.{ .id = id, .what = .page, .arg = 1 }));
    } else if (p.kind == .channel) g.center(.small, c.x + @divTrunc(w, 2), foot + @divTrunc(box, 2), muted, "Match the synth's receive channel", 0);
}

fn selector(c: Column, x: i32, y: i32, w: i32, label: []const u8, ink: u32, p: Press) void {
    const g = &c.ui.screen;
    g.rect(c.x + x, c.y + y, w, 23, inset);
    g.text(.small, c.x + x + 5, c.y + y + 6, ink, style.fit(label, style.small(w - 20)));
    style.arrow(g, c.x + x + w - 9, c.y + y + 12, true, ink);
    c.ui.hit(c.x + x, c.y + y, w, 24, action(p));
}

fn status(s: *const Session, m: *Module, buf: []u8) []const u8 {
    const name = &m.state.pigeon.name;
    if (m.nearest(7) == 1) return "Muted MIDI and return";
    if (name.len > 0 and Session.Pigeons.portOf(s, name) == null) return "MIDI output offline";
    if (Module.Pigeon.way(m)) |way| {
        const pair = Module.wayOf(way);
        if (pair[1] >= s.inputs) return "Return offline · Check AUDIO";
        if (Session.Pigeons.trip(m)) |trip| return print(buf, "Round trip  {d:.1} ms", .{trip});
        return "Waiting for audio input";
    }
    return if (name.len > 0) "MIDI only" else "Choose a MIDI output or an input";
}

fn card(outer: Column, height: i32, track: u32, k: usize, layer: ?*Module) void {
    const ui = outer.ui;
    const g = &ui.screen;
    const ink = tint[k];
    g.rect(outer.x, outer.y, outer.w, height, face);
    g.rect(outer.x, outer.y, 3, height, if (layer == null) style.off else ink);
    var c = outer;
    c.x += 9;
    c.y += 6;
    c.w -= 16;
    const h = height - 12;
    const title = ([_][]const u8{ "01   HARDWARE", "02   HARDWARE", "03   HARDWARE" })[k];
    if (layer) |m| if (ui.mix.route) |*p| {
        if (p.id == m.id) return menu(c, h, p, m);
    };
    g.text(.small, c.x + 1, c.y + 4, ink, title);
    const m = layer orelse {
        const mid = c.x + @divTrunc(c.w, 2);
        const at = c.y + @divTrunc(h, 2);
        ui.button(c.x + 12, at - 17, c.w - 24, "+ ADD LAYER", ink, false, action(.{ .id = track, .what = .add, .arg = @intCast(k) }));
        g.center(.small, mid, at + 28, muted, "MIDI out + optional audio in", 0);
        return;
    };
    c.toggle(m, 7, c.w - 74, 0, 47, "MUTE", style.red);
    ui.small(c.x + c.w - 22, c.y, 22, 21, "×", muted, false, action(.{ .id = m.id, .what = .remove }));
    const level: f32 = @bitCast(m.level.load(.monotonic));
    const bar = c.w - 168;
    g.rect(c.x + 85, c.y + 9, bar, 4, inset);
    if (std.math.isFinite(level) and level > 0) g.rect(c.x + 85, c.y + 9, @intFromFloat(@sqrt(@min(1, level)) * @as(f32, @floatFromInt(bar))), 4, if (level >= 1) style.red else ink);
    const gap = std.math.clamp(@divTrunc(h - 18, 4), 25, 30);
    var buf: [Label.room + 32]u8 = undefined;
    const name = &m.state.pigeon.name;
    const connected = Session.Pigeons.portOf(c.s, name) != null;
    const half = @divTrunc(c.w - 4, 2);
    const label = if (name.len == 0) "MIDI OUT" else name.text();
    selector(c, 0, gap, c.w - 66, label, if (name.len > 0 and !connected) style.red else ink, .{ .id = m.id, .what = .output });
    const ch = m.get(0);
    selector(c, c.w - 62, gap, 62, if (ch == 16) "MPE" else print(&buf, "CH {d}", .{ch + 1}), ink, .{ .id = m.id, .what = .channel });
    const way = Module.Pigeon.way(m);
    const return_name = if (way) |which| print(&buf, "IN {s}", .{Module.wayName(which)}) else "NO RETURN";
    selector(c, 0, gap * 2, half, return_name, if (way == null) muted else style.audio, .{ .id = m.id, .what = .input });
    if (c.s.mix.preview) {
        g.text(.small, c.x + half + 9, c.y + gap * 2 + 6, muted, print(&buf, "DELAY {d:.1} ms", .{@as(f32, @floatFromInt(m.get(3))) / 10}));
    } else c.param(m, 3, half + 4, gap * 2, half, "DELAY ms", muted);
    c.param(m, 2, 0, gap * 3, half, "GAIN dB", ink);
    c.param(m, 6, half + 4, gap * 3, half, "PAN", ink);
    if (h >= 5 * gap + 14 and !c.s.mix.preview) {
        c.param(m, 4, 0, gap * 4, half, "BANK", muted);
        c.param(m, 5, half + 4, gap * 4, half, "PROGRAM", muted);
    }
    g.text(.small, c.x + 1, c.y + h - 13, muted, style.fit(status(c.s, m, &buf), style.small(c.w)));
}

pub fn instrument(s: *const Session, i: usize) []const u8 {
    var room: [Session.longest]u32 = undefined;
    const main = s.instrument(i, &room);
    for (main) |id| {
        const m = s.patch.find(id) orelse continue;
        if (main.len == 1 or m.kind == .plugin or Module.instrument(m.kind) or Module.oscillates(m.kind)) return m.title();
    }
    return if (main.len == 0) "No internal instrument" else "Rack";
}

pub fn deskCards(c: Column, i: usize, h: i32) void {
    var buf: [Label.room + 32]u8 = undefined;
    c.ui.screen.text(.small, c.x + 2, c.y + 1, muted, style.fit(print(&buf, "MAIN   {s}", .{instrument(c.s, i)}), style.small(c.w - 2)));
    const step = @min(192, @divTrunc(h - 17, Stack.count));
    var row = c;
    row.y += 17;
    for (Stack.layers(c.s, i), 0..) |m, k| {
        card(row, step - 5, c.s.strips.items[i].module.id, k, m);
        row.y += step;
    }
}

pub fn gridCards(c: Column, stride: i32) void {
    var row = c;
    for (Stack.layers(c.s, c.s.open.strip), 0..) |m, k| {
        row.x += stride;
        card(row, 184, c.s.strip().module.id, k, m);
    }
}
