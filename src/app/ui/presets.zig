//! The presets of a device, in the place of the browser: a click loads one, the arrows go
//! through them, and KEEP writes down how the device is now.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Label = @import("../../rack/label.zig");
const List = @import("../presets.zig");
const style = @import("style.zig");
const Bay = @import("bay.zig");
const Area = style.Area;
const Presets = @This();

const head = 122;
const low = 20;

list: List = .{},
/// The one that was loaded or kept last.
chosen: ?usize = null,
/// What the next one will be called.
name: Label = .{},
/// Somebody has asked for this name once, and there is one already.
sure: bool = false,

pub const Press = union(enum) { open: u32, skin, device, chain, name, keep, add, load: usize };
pub const hint = "A click loads a preset, and so do the arrows up and down. KEEP writes down how the device is now, with its knobs and jacks. CHAIN keeps all devices on the track. ADD loads the selected chain on a new track. Esc closes this.";

/// A track header can open the chain library even if it has no devices.
pub fn suits(m: *const Module) bool {
    return switch (m.kind) {
        .channel, .out => false,
        .plugin => m.state.plugin.core != null,
        else => m.parent == 0,
    };
}
pub fn press(ui: *Ui, s: *Session, what: Press) void {
    const x = &ui.presets;
    switch (what) {
        .open => |id| {
            const m = s.patch.find(id) orelse return;
            if (ui.bay.of == id and ui.bay.page == .presets) return Bay.close(ui);
            Bay.close(ui);
            ui.bay = .{ .of = id, .page = .presets };
            ui.focus = .{ .device = id };
            x.list.chain = s.fixed(id);
            x.chosen = null;
            x.name = .{};
            x.sure = false;
            ui.say(x.list.read(s.engine.alloc, ui.io, m));
        },
        .skin => {
            const m = s.patch.find(ui.bay.of orelse return) orelse return;
            const i = s.stripOf(m.id);
            Ui.Dresser.press(ui, s, .{ .open = if (s.fixed(m.id)) (if (i) |k| .{ .track = s.goal(k).id } else return) else .{ .device = m.id } }, 0, 0);
        },
        .device, .chain => {
            if (x.list.chain == (what == .chain)) return;
            const m = s.patch.find(ui.bay.of orelse return) orelse return;
            if (s.fixed(m.id)) return;
            x.list.chain = !x.list.chain;
            x.name = .{};
            x.sure = false;
            x.chosen = null;
            ui.typing = .none;
            ui.bay.top = 0;
            ui.bay.words = .{};
            ui.say(x.list.read(s.engine.alloc, ui.io, m));
        },
        .add => if (x.list.chain) load(ui, s, x.chosen orelse return),
        .name => {
            ui.typing = .preset;
            ui.text = x.name;
            x.sure = false;
        },
        .keep => keep(ui, s),
        .load => |k| choose(ui, s, k),
    }
}
fn choose(ui: *Ui, s: *Session, k: usize) void {
    const x = &ui.presets;
    if (!x.list.chain) return load(ui, s, k);
    if (k >= x.list.all.len) return;
    x.chosen = k;
    x.name = .from(x.list.all[k].name);
    x.sure = false;
}
fn load(ui: *Ui, s: *Session, k: usize) void {
    const x = &ui.presets;
    const id = ui.bay.of orelse return;
    if (k >= x.list.all.len) return;
    const now = x.list.load(s.engine.alloc, ui.io, s, id, k) catch |e| {
        ui.status = switch (e) {
            error.PluginState => "The plug-in rejected this preset.",
            error.RollbackFailed => "The plug-in rejected the preset and could not restore its previous state.",
            error.NoPreset => "This file is no preset that Symbiosis can read.",
            error.OtherPlugin, error.OtherDevice => "This preset is for another device.",
            error.Gone => "This file is not there any more.",
            error.NewerVersion => "This preset comes from a newer version of Symbiosis.",
            error.TooManyTracks, error.AudioBusy => return ui.say(e),
            error.TooManyModules => "The rack is full.",
            else => "This preset did not load.",
        };
        return;
    };
    if (x.list.chain) {
        Bay.close(ui);
        ui.master = false;
        ui.device_x = 0;
        ui.focus = .{ .device = now };
        ui.status = "Chain added on a new track.";
        return;
    }
    ui.bay.of = now;
    if (ui.focus == .device) ui.focus = .{ .device = now };
    x.chosen = k;
    if (x.list.all[k].sort == .own) x.name = .from(x.list.all[k].title());
    x.sure = false;
}
fn keep(ui: *Ui, s: *Session) void {
    const x = &ui.presets;
    const m = s.patch.find(ui.bay.of orelse return) orelse return;
    const io = ui.io orelse return;
    const name = std.mem.trim(u8, x.name.text(), " ");
    if (name.len == 0) {
        press(ui, s, .name);
        ui.status = "What should it be called? Return, and then KEEP.";
        return;
    }
    const kept = x.list.save(s.engine.alloc, io, s, m, name, x.sure) catch |e| {
        ui.status = switch (e) {
            error.NoPreset => "Add a device before keeping this chain.",
            error.NoPlace => "There is no folder for presets here.",
            else => "This preset could not be written.",
        };
        return;
    };
    x.sure = kept == .there;
    ui.status = switch (kept) {
        .there => "There is one of this name. KEEP once more replaces it.",
        .new, .replaced => "Kept. It is in Music / Symbiosis / Presets.",
    };
    if (kept != .there) x.chosen = for (x.list.all, 0..) |*p, i| {
        if (p.sort == .own and std.mem.eql(u8, p.name, name)) break i;
    } else null;
}
/// The next one or the one before, of those that are in the list.
pub fn step(ui: *Ui, s: *Session, by: i32) void {
    const x = &ui.presets;
    var at: ?usize = null;
    var last: ?usize = null;
    var after = x.chosen == null;
    for (0..x.list.all.len) |i| if (wants(ui, i)) {
        if (after and by > 0) {
            at = i;
            break;
        }
        if (i == x.chosen) {
            if (by < 0) {
                at = last;
                break;
            }
            after = true;
        }
        last = i;
    };
    if (x.chosen == null and by < 0) at = last;
    choose(ui, s, at orelse return);
    // It comes into sight.
    if (ui.bay.of == null) return;
    const y = placeOf(ui, x.chosen orelse return);
    const h = ui.areas().side.h - head;
    ui.bay.top = std.math.clamp(ui.bay.top, @max(0, y + low - h), y);
}
fn wants(ui: *const Ui, i: usize) bool {
    var words = std.mem.tokenizeScalar(u8, ui.bay.words.text(), ' ');
    while (words.next()) |w| if (std.ascii.findIgnoreCase(ui.presets.list.all[i].name, w) == null) return false;
    return true;
}
/// How far down the list one is, with the titles above it.
fn placeOf(ui: *const Ui, to: usize) i32 {
    var y: i32 = 0;
    var sort: ?List.Sort = null;
    for (ui.presets.list.all[0 .. to + 1], 0..) |*p, i| if (wants(ui, i)) {
        if (sort != p.sort) y += low + 4;
        sort = p.sort;
        if (i < to) y += low;
    };
    return y;
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const a = ui.areas().side;
    const x = &ui.presets;
    const m = s.patch.find(ui.bay.of orelse return) orelse return;
    const b = &ui.bay;
    const w = a.w - 1;
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    g.rect(a.x + w, a.y, 1, a.h, style.edge);
    g.text(.body, a.x + 10, a.y + 9, style.colorFor(m), style.fit(m.title(), style.body(w - 72)));
    ui.small(a.x + w - 52, a.y + 6, 44, 22, "DONE", style.teal, false, .{ .bay = .close });
    Bay.drawSearch(ui, a.x + 8, a.y + 36, w - 16);
    var buf: [96]u8 = undefined;
    const typing = ui.typing == .preset;
    const name = if (typing) ui.text.text() else x.name.text();
    g.rect(a.x + 8, a.y + 64, w - 64, 22, style.back);
    g.frame(a.x + 8, a.y + 64, w - 64, 22, if (typing) style.teal else style.edge);
    g.text(.body, a.x + 14, a.y + 68, if (name.len > 0 or typing) style.bright else style.dim, style.fit(if (typing) style.print(&buf, "{s}_", .{name}) else if (name.len > 0) name else "Its name", style.body(w - 76)));
    ui.hit(a.x + 8, a.y + 64, w - 64, 22, .{ .preset = .name });
    ui.small(a.x + w - 52, a.y + 64, 44, 22, "KEEP", if (x.sure) style.red else style.teal, false, .{ .preset = .keep });

    const chain = x.list.chain;
    if (s.fixed(m.id)) {
        g.text(.small, a.x + 12, a.y + 98, style.teal, "TRACK CHAINS");
    } else {
        ui.small(a.x + 8, a.y + 92, 62, 22, "DEVICE", style.teal, !chain, .{ .preset = .device });
        ui.small(a.x + 74, a.y + 92, 56, 22, "CHAIN", style.teal, chain, .{ .preset = .chain });
    }
    if (chain and x.chosen != null and wants(ui, x.chosen.?)) ui.small(a.x + w - 52, a.y + 92, 44, 22, "ADD", style.teal, false, .{ .preset = .add }) else if (!chain or s.fixed(m.id)) ui.small(a.x + w - 52, a.y + 92, 44, 22, "SKIN", style.lanes[2], false, .{ .preset = .skin });
    const area = Area{ .x = a.x, .y = a.y + head, .w = w, .h = a.h - head };
    b.top = std.math.clamp(b.top, 0, @max(0, b.tall - area.h));
    ui.within(area);
    defer ui.whole();
    var y = area.y - b.top;
    var sort: ?List.Sort = null;
    for (x.list.all, 0..) |*p, i| if (wants(ui, i)) {
        if (sort != p.sort) {
            if (y + low + 4 > area.y and y < area.y + area.h) g.text(.small, area.x + 10, y + 8, style.dim, switch (p.sort) {
                .own => if (chain) "CHAINS / ADD AS NEW TRACK" else "YOUR OWN",
                .brought => "COME WITH IT",
                .file => "FILES ON THIS MAC",
            });
            y += low + 4;
            sort = p.sort;
        }
        if (y + low > area.y and y < area.y + area.h) {
            const on = x.chosen == i;
            if (on) g.rect(area.x + 6, y, w - 12, low - 1, style.raised);
            g.text(.body, area.x + 14, y + 2, if (on) style.bright else 0xc3c8d8, style.fit(p.name, style.body(w - 26)));
            ui.hit(area.x + 6, y, w - 12, low, .{ .preset = .{ .load = i } });
        }
        y += low;
    };
    b.tall = y + b.top - area.y + 6;
    if (sort == null) g.text(.body, area.x + 14, area.y + 6, style.dim, if (b.words.len > 0) "Nothing is called that" else "None yet. KEEP makes one.");
    if (b.tall > area.h) {
        const long = @max(20, @divTrunc(area.h * area.h, b.tall));
        g.rect(area.x + w - 4, area.y + @divTrunc((area.h - long) * b.top, b.tall - area.h), 3, long, style.edge);
    }
}
