//! The patch bay of a plug-in, in the place of the browser. It lists everything that the
//! plug-in has: each of its settings and meters, and each sound that goes in or comes
//! out. Whatever is switched on here gets a knob or a jack on the module, and every
//! setting can be moved here without one. Above that are four snapshots of everything,
//! and the place between them. For the macros it is the list of what they
//! lead.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Label = @import("../../rack/label.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const Rack = @import("rack.zig");
const devices = @import("devices.zig");
const Reins = @import("reins.zig");
const Presets = @import("presets.zig");
const Hands = Session.Hands;
const Plugin = Module.Plugin;
const Area = style.Area;
const Bay = @This();

const head = 76;
const line = 40;
const low = 22;

/// The module that it is about, if it is open.
of: ?u32 = null,
/// What stands there: this, or the presets of a device.
page: enum { jacks, presets } = .jacks,
/// What to look for, and only what is on the module already.
words: Label = .{},
used: bool = false,
top: i32 = 0,
tall: i32 = 0,

pub const Press = union(enum) {
    open: u32,
    close,
    search,
    forget,
    used,
    jack: struct { output: bool, index: u8 },
    /// Settings, by their places in the plug-in.
    knob: u32,
    in: u32,
    out: u32,
    value: u32,
    /// The snapshot in a corner: everything goes there, it is taken, or it goes.
    recall: u2,
    snap: u2,
    drop: u2,
    /// A patch for Pd: that it runs anew, and what it may do.
    reload,
    allow,
};

/// What the foot of the window says meanwhile.
const says = "KNOB puts a setting on the module, IN gives it a jack that moves it, and OUT one that tells where it is. Drag a bar to move it. Esc closes this.";
pub fn hint(ui: *const Ui, s: *const Session) []const u8 {
    return if (ui.bay.page == .presets) Presets.hint else if (module(ui, s) == null) Reins.hint else says;
}
pub fn close(ui: *Ui) void {
    ui.bay.of = null;
    if (ui.typing == .bay or ui.typing == .preset) ui.typing = .none;
}
/// The module, as long as it is there and its plug-in runs.
fn module(ui: *const Ui, s: *const Session) ?*Module {
    const m = s.patch.find(ui.bay.of orelse return null) orelse return null;
    return if (m.state == .plugin and m.state.plugin.core != null) m else null;
}
fn macros(ui: *const Ui, s: *const Session) ?*Module {
    const m = s.patch.find(ui.bay.of orelse return null) orelse return null;
    return if (m.kind == .macros) m else null;
}
/// Before anything is drawn: it goes when its module does.
pub fn check(ui: *Ui, s: *const Session) void {
    const id = ui.bay.of orelse return;
    const m = s.patch.find(id) orelse return close(ui);
    if (if (ui.bay.page == .presets) !Presets.suits(m) else module(ui, s) == null and macros(ui, s) == null) close(ui);
}

pub fn press(ui: *Ui, s: *Session, what: Press, x: i32, y: i32) void {
    switch (what) {
        .open => |id| {
            if (ui.bay.of == id and ui.bay.page == .jacks) return close(ui);
            ui.bay = .{ .of = id };
            ui.focus = .{ .device = id };
            return;
        },
        .close => return close(ui),
        .search => {
            ui.typing = .bay;
            return;
        },
        .forget => {
            ui.bay.words = .{};
            ui.bay.top = 0;
            return;
        },
        .used => {
            ui.bay.used = !ui.bay.used;
            ui.bay.top = 0;
            return;
        },
        else => {},
    }
    const m = module(ui, s) orelse return;
    const p = m.state.plugin;
    switch (what) {
        .knob, .in, .out, .value => |i| if (i >= p.parameters.len) return,
        else => {},
    }
    if (what == .reload or what == .allow) {
        const pd = if (p.core.? == .pd) p.core.?.pd else return;
        if (what == .allow) {
            pd.allow(!pd.free);
            ui.status = if (pd.free) "This patch may read and write all files and use the network, until Symbiosis is closed." else "This patch stays inside of its own folder from now on.";
        } else if (pd.reload()) |_| {
            ui.status = if (pd.linked) "The patch follows its file again." else "The patch has begun anew.";
        } else |_| ui.status = "The patch could not be read. The one from before goes on.";
        return;
    }
    // The module may have grown out of sight.
    defer if (what != .value and what != .recall) {
        if (ui.view == .rack) Rack.reveal(ui, s, m.id);
        if (ui.low and ui.tab == .devices) devices.reveal(ui, s, m.id);
    };
    switch (what) {
        .jack => |j| if (m.shows(j.output, j.index)) ui.say(shut(s, m, j.output, j.index)) else p.shown_jacks.put(j.output, j.index, true),
        .knob => |i| if (p.knobFor(i)) |k| {
            if (s.moved(m, Plugin.first_knob + k)) {
                ui.status = "A clip, macro, MIDI mapping or performance control uses this knob. Remove that assignment first.";
                return;
            }
            if (k >= Plugin.steady) shut(s, m, false, Plugin.cvJack(k)) catch |e| return ui.say(e);
            p.point(m, k, null);
        } else {
            _ = give(ui, m, i);
        },
        .in => |i| {
            const k = p.knobFor(i) orelse give(ui, m, i) orelse return;
            const jack = Plugin.cvJack(k);
            if (k < Plugin.steady) {
                ui.status = "CV 1 and CV 2 are on every plug-in.";
            } else if (m.shows(false, jack)) {
                if (s.moved(m, Plugin.amountAt(k))) {
                    ui.status = "A clip, macro, MIDI mapping or performance control uses this jack amount. Remove that assignment first.";
                } else ui.say(shut(s, m, false, jack));
            } else p.shown_jacks.in.set(jack);
        },
        .out => |i| if (p.tapFor(i)) |k| ui.say(shut(s, m, true, Plugin.first_tap + k)) else if (p.tell(i) == null) {
            ui.status = "Eight settings at a time can go out as CV.";
        },
        .value => |i| if (p.knobFor(i)) |k| {
            // Its knob keeps what a hand does, for clips and for Undo.
            const setting = Ui.Setting{ .id = m.id, .index = Plugin.first_knob + k };
            ui.turn(.{ .setting = setting }, m.shareAt(setting.index, m.heard(setting.index)), x, y, bar);
        } else ui.turn(.{ .inside = .{ .id = m.id, .index = i } }, p.shareOf(i), x, y, bar),
        .recall => |k| if (p.has(k)) {
            p.recallState(m, k) catch {
                ui.status = "The plug-in could not restore this snapshot.";
                return;
            };
            go(ui, s, m, k);
            // Also if it was there, for somebody may have turned something since.
            p.recall.store(true, .release);
        },
        .snap => |k| {
            p.snap(k) catch {
                ui.status = "The plug-in could not save this snapshot.";
                return;
            };
            go(ui, s, m, k);
            ui.status = if (p.morphs()) "Drag the point to go from one snapshot to another. MORPH X and MORPH Y do the same, for clips, macros and cables." else "Kept. Take another one, and you can go from one to the other.";
        },
        .drop => |k| p.forget(k),
        else => unreachable,
    }
}
/// MORPH goes to a corner.
fn go(ui: *Ui, s: *Session, m: *const Module, corner: u2) void {
    for (Plugin.cornerAt(corner), Plugin.first_morph..) |share, i| {
        const k = Hands.Knob{ .id = m.id, .index = @intCast(i) };
        Hands.hold(s, k, null);
        Hands.turn(s, k, share);
        Hands.leave(s, k);
        ui.owns(s, k);
    }
}
fn give(ui: *Ui, m: *Module, i: usize) ?usize {
    return m.state.plugin.expose(m, i) orelse {
        ui.status = "All 32 knobs of this plug-in are taken. A click on KNOB frees one.";
        return null;
    };
}
/// Pulls out all cables of a jack and takes it from the module.
fn shut(s: *Session, m: *Module, output: bool, index: usize) !void {
    var i = s.patch.cables.items.len;
    while (i > 0) {
        i -= 1;
        const c = s.patch.cables.items[i];
        if (if (output) c.from == m.id and c.output == index else c.to == m.id and c.input == index) try s.disconnect(c);
    }
    m.state.plugin.hide(output, index);
}
const bar = 100;
/// Goes down the list, and draws what is in sight.
const Walk = struct {
    ui: *Ui,
    area: Area,
    y: i32,
    words: []const u8,
    fn next(w: *Walk, long: i32) ?i32 {
        defer w.y += long;
        return if (w.y + long > w.area.y and w.y < w.area.y + w.area.h) w.y else null;
    }
    fn wants(w: *const Walk, name: []const u8, there: bool) bool {
        if (w.ui.bay.used and !there) return false;
        var all = std.mem.tokenizeScalar(u8, w.words, ' ');
        while (all.next()) |x| if (std.ascii.findIgnoreCase(name, x) == null) return false;
        return true;
    }
    fn title(w: *Walk, text: []const u8) void {
        const y = w.next(low) orelse return;
        w.ui.screen.text(.small, w.area.x + 10, y + 7, style.dim, text);
    }
    fn button(w: *Walk, x: i32, y: i32, wide: i32, text: []const u8, color: u32, on: bool, what: Press) void {
        w.ui.small(x, y, wide, 16, text, color, on, .{ .bay = what });
    }
};
fn onPanel(p: *const Plugin, i: usize) bool {
    return p.tapFor(i) != null or p.knobFor(i) != null;
}
/// Where one types what to look for.
pub fn drawSearch(ui: *Ui, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const typing = ui.typing == .bay;
    const words = ui.bay.words.text();
    var buf: [96]u8 = undefined;
    g.rect(x, y, w, 22, style.back);
    g.frame(x, y, w, 22, if (typing) style.teal else style.edge);
    g.text(.body, x + 6, y + 4, if (words.len > 0 or typing) style.bright else style.dim, if (typing) style.print(&buf, "{s}_", .{words}) else if (words.len > 0) words else "Search");
    ui.hit(x, y, w, 22, .{ .bay = .search });
    if (words.len == 0) return;
    g.center(.body, x + w - 10, y + 11, style.dim, "×", 0);
    ui.hit(x + w - 20, y, 20, 22, .{ .bay = .forget });
}
pub fn draw(ui: *Ui, s: *const Session) void {
    if (ui.bay.page == .presets) return Presets.draw(ui, s);
    if (macros(ui, s)) |m| return Reins.draw(ui, s, m);
    const g = &ui.screen;
    const a = ui.areas().side;
    const m = module(ui, s) orelse return;
    const p = m.state.plugin;
    const b = &ui.bay;
    const buses = p.buses();
    const w = a.w - 1;
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    g.rect(a.x + w, a.y, 1, a.h, style.edge);
    g.text(.body, a.x + 10, a.y + 9, style.colorFor(m), style.fit(m.title(), style.body(w - 72)));
    ui.small(a.x + w - 52, a.y + 6, 44, 22, "DONE", style.teal, false, .{ .bay = .close });
    var buf: [96]u8 = undefined;
    g.text(.small, a.x + 10, a.y + 29, style.dim, style.print(&buf, "{s} · {d} {s} · {d} frames late", .{ std.meta.activeTag(p.entry.?.id).name(), p.parameters.len, if (p.parameters.len == 1) "setting" else "settings", p.behind() }));
    drawSearch(ui, a.x + 8, a.y + 46, w - 64);
    const words = b.words.text();
    ui.small(a.x + w - 52, a.y + 46, 44, 22, "USED", style.teal, b.used, .{ .bay = .used });

    const area = Area{ .x = a.x, .y = a.y + head, .w = w, .h = a.h - head };
    b.top = std.math.clamp(b.top, 0, @max(0, b.tall - area.h));
    ui.within(area);
    defer ui.whole();
    var walk = Walk{ .ui = ui, .area = area, .y = area.y - b.top, .words = std.mem.trim(u8, words, " ") };
    if (walk.words.len == 0 and !b.used) {
        if (p.core.? == .pd) patch(&walk, m, p.core.?.pd);
        shots(&walk, m);
    }
    for ([_]bool{ false, true }, [_][]const u8{ "MORE SOUNDS THAT GO IN", "MORE SOUNDS THAT COME OUT" }) |output, title| {
        const list = if (output) buses.outs[0..buses.out_count] else buses.ins[0..buses.in_count];
        const first: usize = if (output) Plugin.first_out else Plugin.first_more;
        var any = false;
        for (list, first..) |*x, jack| {
            const there = m.shows(output, jack);
            const name = m.jackName(output, jack);
            if (!walk.wants(name, there)) continue;
            if (!any) walk.title(title);
            any = true;
            const y = walk.next(low) orelse continue;
            g.rect(area.x + 8, y, w - 16, low - 2, style.panel);
            const what: []const u8 = if (x.channels == 1) "mono" else "stereo";
            const right = area.x + w - 60 - Screen.measure(.small, what, 0);
            g.text(.body, area.x + 14, y + 3, if (there) style.bright else 0xc3c8d8, style.fit(name, style.body(right - area.x - 22)));
            g.text(.small, right, y + 4, style.dim, what);
            walk.button(area.x + w - 52, y + 2, 40, "JACK", style.audio, there, .{ .jack = .{ .output = output, .index = @intCast(jack) } });
        }
    }
    var any = false;
    for (p.parameters, 0..) |*x, i| {
        if (!walk.wants(x.name.text(), onPanel(p, i))) continue;
        if (!any) walk.title("SETTINGS AND METERS");
        any = true;
        const y = walk.next(line) orelse continue;
        row(&walk, m, x, i, y);
    }
    b.tall = walk.y + b.top - area.y + 6;
    if (b.tall <= 6) g.text(.body, area.x + 14, area.y + 6, style.dim, if (walk.words.len > 0) "Nothing is called that" else "Nothing is on the module yet");
    if (b.tall > area.h) {
        const long = @max(20, @divTrunc(area.h * area.h, b.tall));
        g.rect(area.x + w - 4, area.y + @divTrunc((area.h - long) * b.top, b.tall - area.h), 3, long, style.edge);
    }
}
/// What a patch for Pd says, and what it wants.
fn patch(walk: *Walk, m: *const Module, pd: *const Plugin.Pd) void {
    const ui = walk.ui;
    const g = &ui.screen;
    walk.title("PATCH");
    const x = walk.area.x + 8;
    const w = walk.area.w - 16;
    if (walk.next(low)) |y| {
        const asks = pd.asks();
        ui.small(x, y + 1, 40, 16, "EDIT", style.teal, false, .{ .lab = .{ .open = m.id } });
        ui.small(x + 44, y + 1, 44, 16, "IN PD", style.teal, pd.linked, .{ .edit = m.id });
        walk.button(x + 92, y + 1, 52, "RELOAD", style.teal, false, .reload);
        walk.button(x + 148, y + 1, 50, "ALLOW", if (asks) style.red else style.dim, asks or pd.free, .allow);
    }
    const all = pd.lines.items;
    if (all.len == 0) {
        const y = walk.next(low) orelse return;
        g.text(.small, x, y + 3, style.dim, if (pd.linked) "Follows its file, and has said nothing" else "Is in the song, and has said nothing");
        return;
    }
    const room = style.small(w - 6);
    for (all[all.len - @min(all.len, 8) ..]) |*l| {
        var rest = l.text();
        while (rest.len > 0) {
            const now = style.fit(rest, room);
            rest = rest[now.len..];
            const y = walk.next(16) orelse continue;
            g.rect(x, y, w, 16, style.back);
            g.text(.small, x + 4, y + 2, switch (l.kind) {
                .says => 0xc3c8d8,
                .wrong => style.red,
                .wants => style.cv,
            }, now);
        }
    }
    _ = walk.next(6);
}
const pad = 64;
/// The four snapshots around the place between them.
fn shots(walk: *Walk, m: *const Module) void {
    const ui = walk.ui;
    const g = &ui.screen;
    const p = m.state.plugin;
    walk.title("SNAPSHOTS");
    const y = walk.next(pad + 12) orelse return;
    const mid = walk.area.x + @divTrunc(walk.area.w - pad, 2);
    g.rect(mid, y, pad, pad, style.back);
    g.frame(mid, y, pad, pad, style.edge);
    const at = [2]f32{ m.shareAt(Plugin.first_morph, m.heard(Plugin.first_morph)), m.shareAt(Plugin.first_morph + 1, m.heard(Plugin.first_morph + 1)) };
    if (p.morphs()) {
        ui.hit(mid, y, pad, pad, .{ .stick = .{ .id = m.id, .first = Plugin.first_morph, .size = pad } });
        const x = @as(f32, @floatFromInt(2 * mid + 18)) + at[0] * (2 * pad - 36);
        const z = @as(f32, @floatFromInt(2 * (y + pad) - 18)) - at[1] * (2 * pad - 36);
        for (0..Plugin.corners) |k| if (p.has(k)) {
            const c = Plugin.cornerAt(k);
            g.line(@as(f32, @floatFromInt(2 * mid + 18)) + c[0] * (2 * pad - 36), @as(f32, @floatFromInt(2 * (y + pad) - 18)) - c[1] * (2 * pad - 36), x, z, 2, style.edge);
        };
        g.disc(x, z, 11, style.colorFor(m), 1);
    }
    for (0..Plugin.corners) |k| {
        const corner: u2 = @intCast(k);
        const c = Plugin.cornerAt(k);
        const left = if (c[0] == 0) walk.area.x + 8 else mid + pad + 6;
        const top = if (c[1] == 0) y + pad - 18 else y;
        const there = p.has(k);
        const here = there and @abs(at[0] - c[0]) + @abs(at[1] - c[1]) < 0.001;
        const name = [_][]const u8{"ABCD"[k..][0..1]};
        if (there) walk.button(left, top, 20, name[0], style.colorFor(m), here, .{ .recall = corner }) else {
            g.frame(left, top, 20, 16, style.edge);
            g.center(.small, left + 10, top + 8, style.dim, name[0], 0);
        }
        walk.button(left + 23, top, 32, "KEEP", style.teal, false, .{ .snap = corner });
        if (there) {
            g.center(.body, left + 63, top + 8, style.dim, "×", 0);
            ui.hit(left + 57, top - 2, 13, 20, .{ .bay = .{ .drop = corner } });
        }
    }
}
fn row(walk: *Walk, m: *const Module, x: *const Plugin.Parameter, i: usize, y: i32) void {
    const ui = walk.ui;
    const g = &ui.screen;
    const p = m.state.plugin;
    const left = walk.area.x + 8;
    const w = walk.area.w - 16;
    const k = p.knobFor(i);
    const tap = p.tapFor(i);
    const share = p.shareOf(i);
    const held = ui.drag == .knob and ui.drag.knob.what == .inside and ui.drag.knob.what.inside.index == i;
    g.rect(left, y, w, line - 2, style.panel);
    var said = p.sayOf(i, share);
    if (said.len == 0) {
        var buf: [16]u8 = undefined;
        said = .from(style.print(&buf, "{d:.2}", .{x.at(share)}));
    }
    const value = style.fit(said.text(), 14);
    const right = left + w - 6 - Screen.measure(.small, value, 0);
    g.text(.small, right, y + 5, if (held) style.bright else style.dim, value);
    g.text(.body, left + 6, y + 3, if (k != null or tap != null) style.bright else 0xc3c8d8, style.fit(x.name.text(), style.body(right - left - 12)));
    const from = left + 6;
    g.rect(from, y + 25, bar - 8, 6, style.back);
    g.rect(from, y + 25, @intFromFloat(@round(share * (bar - 8))), 6, if (x.reads) style.cv else style.colorFor(m));
    const n: u32 = @intCast(i);
    if (!x.reads) {
        ui.hit(from, y + 18, bar - 8, 20, .{ .bay = .{ .value = n } });
        walk.button(left + w - 110, y + 19, 40, "KNOB", style.teal, k != null, .{ .knob = n });
        walk.button(left + w - 68, y + 19, 28, "IN", style.cv, k != null and m.shows(false, Plugin.cvJack(k.?)), .{ .in = n });
    }
    walk.button(left + w - 38, y + 19, 34, "OUT", style.cv, tap != null, .{ .out = n });
}
