//! What the macros lead, in the place of the browser: each of the eight, and below it
//! the settings that it holds. While one of them waits for a link, a click on any knob
//! gives it to this macro or takes it away, and so does a control in the window of a
//! plug-in.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Patch = @import("../../rack/patch.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const Bay = @import("bay.zig");
const Map = @import("map.zig");
const Macros = Module.Macros;
const Plugin = Module.Plugin;
const Setting = Ui.Setting;
const Area = style.Area;
const Reins = @This();

pub const Which = struct { id: u32, macro: u8 };
/// The macro that waits for something to lead.
waits: ?Which = null,

pub const Part = enum { low, high, bend };
pub const Press = union(enum) {
    /// The macro waits, or does not any more.
    wait: Which,
    /// It opens the list as well.
    link: Which,
    cut: Setting,
    /// One of the values of a rein.
    part: struct { of: Setting, what: Part },
    /// The knob of the macro itself.
    macro: Which,
};
const head = 38;
const tall = 30;
const line = 40;
const slide = 60;

pub const hint = "+ LINK, and then click the knobs that the macro should lead, or move a control in a plug-in's window. Drag FROM and TO to set the ends of the way. Esc closes this.";

pub fn press(ui: *Ui, s: *Session, what: Press, x: i32, y: i32, twice: bool) void {
    switch (what) {
        .wait => |w| wait(ui, s, if (std.meta.eql(ui.reins.waits, w)) null else w),
        .link => |w| {
            const on = !std.meta.eql(ui.reins.waits, w);
            if (ui.bay.of != w.id or ui.bay.page != .jacks) {
                Bay.close(ui);
                ui.bay = .{ .of = w.id };
            }
            wait(ui, s, if (on) w else null);
        },
        .cut => |k| {
            s.patch.unlead(k.id, k.index);
            ui.say(s.engine.publish(&s.patch));
        },
        .part => |p| {
            const r = s.patch.leader(p.of.id, p.of.index) orelse return;
            if (twice) {
                set(ui, s, p.of, p.what, switch (p.what) {
                    .low => 0,
                    .high => 1,
                    .bend => 0.5,
                });
            } else ui.turn(.{ .rein = .{ .of = p.of, .part = p.what } }, shareOf(r, p.what), x, y, if (p.what == .bend) 120 else 180);
        },
        .macro => |w| if (s.patch.find(w.id)) |m| ui.turn(.{ .setting = .{ .id = w.id, .index = w.macro } }, m.shareAt(w.macro, m.heard(w.macro)), x, y, 180),
    }
}
fn shareOf(r: *const Patch.Rein, what: Part) f32 {
    return switch (what) {
        .low => r.low,
        .high => r.high,
        .bend => (r.bend + 1) / 2,
    };
}
/// Brings one value of a rein to a share of its way.
pub fn set(ui: *Ui, s: *Session, k: Setting, what: Part, share: f32) void {
    const r = s.patch.leader(k.id, k.index) orelse return;
    switch (what) {
        .low => r.low = share,
        .high => r.high = share,
        .bend => r.bend = if (@abs(share - 0.5) < 0.01) 0 else share * 2 - 1,
    }
    ui.say(s.engine.publish(&s.patch));
}
pub fn wait(ui: *Ui, s: *Session, w: ?Which) void {
    ui.reins.waits = w;
    for (s.patch.modules.items) |m| if (m.state == .plugin) m.state.plugin.heed(w != null);
    if (w != null) ui.status = "Now click the knobs that this macro should lead. A second click on one lets go of it.";
}
/// Gives a setting to the macro that waits, or takes it away if that has it. The macro
/// begins where the setting is, as far as that is possible.
pub fn toggle(ui: *Ui, s: *Session, k: Setting) void {
    const w = ui.reins.waits.?;
    const m = s.patch.find(k.id) orelse return;
    if (s.patch.leader(k.id, k.index)) |r| if (r.from == w.id and r.macro == w.macro) {
        s.patch.unlead(k.id, k.index);
        return ui.say(s.engine.publish(&s.patch));
    };
    if (!m.moves(k.index)) {
        ui.status = "Nothing can move this one by itself, so no macro can.";
        return;
    }
    s.patch.lead(.{ .from = w.id, .macro = w.macro, .to = k.id, .index = @intCast(k.index) }) catch |e| {
        ui.status = switch (e) {
            error.CannotLead => "A macro cannot lead a knob of its own module.",
            error.TooManyReins => "512 links are all there is room for.",
            else => "This did not work.",
        };
        return;
    };
    m.yield(k.index);
    ui.say(s.engine.publish(&s.patch));
}
/// A click while a macro waits. False if it was about something else.
pub fn take(ui: *Ui, s: *Session, action: Ui.Action) bool {
    if (ui.reins.waits == null) return false;
    const to = Map.targetOf(s, action) orelse return false;
    if (to != .setting) return false;
    // The macros themselves still turn.
    if (to.setting.id == ui.reins.waits.?.id) return false;
    toggle(ui, s, .{ .id = to.setting.id, .index = to.setting.index });
    return true;
}
/// Again and again: something may have moved in the window of a plug-in, or the module
/// may be gone.
pub fn tick(ui: *Ui, s: *Session) bool {
    const w = ui.reins.waits orelse return false;
    if (s.patch.find(w.id) == null or ui.bay.of != w.id or ui.bay.page != .jacks) {
        wait(ui, s, null);
        return true;
    }
    var any = false;
    for (s.patch.modules.items) |m| if (m.state == .plugin) {
        const p = m.state.plugin;
        const i = p.noticed orelse continue;
        p.noticed = null;
        const k = p.knobFor(i) orelse p.expose(m, i) orelse {
            ui.status = "All 32 knobs of this plug-in are taken. A click on KNOB frees one.";
            continue;
        };
        const setting = Setting{ .id = m.id, .index = Plugin.first_knob + k };
        // Whoever goes on moving it does not mean to let go of it.
        if (s.patch.leader(setting.id, setting.index)) |r| if (r.from == w.id and r.macro == w.macro) continue;
        toggle(ui, s, setting);
        any = true;
    };
    return any;
}

/// What a macro is called: the first thing that it leads, and how many more there are.
pub fn nameOf(s: *const Session, id: u32, k: usize, buf: *[48]u8) ?[]const u8 {
    var first: ?[]const u8 = null;
    var more: usize = 0;
    for (s.patch.reins.items) |*r| if (r.from == id and r.macro == k) {
        const m = s.patch.find(r.to) orelse continue;
        if (first == null) first = panel.nameOf(m, r.index) else more += 1;
    };
    const name = first orelse return null;
    var short: [64]u8 = undefined;
    return if (more == 0) style.print(buf, "{s}", .{style.brief(&short, name, 8)}) else style.print(buf, "{s}+{d}", .{ style.brief(&short, name, 6), more });
}
/// How a knob looks while a macro waits: whether that has it, or null if nothing waits
/// or nobody can lead it.
pub fn mark(ui: *const Ui, s: *const Session, m: *const Module, index: usize) ?bool {
    const w = ui.reins.waits orelse return null;
    if (w.id == m.id or !m.moves(index)) return null;
    const r = s.patch.leader(m.id, index) orelse return false;
    return r.from == w.id and r.macro == w.macro;
}
/// The buttons below the eight knobs in the device view.
pub fn buttons(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
    for (0..Macros.count) |k| {
        const w = Which{ .id = m.id, .macro = @intCast(k) };
        var many: usize = 0;
        for (s.patch.reins.items) |*r| many += @intFromBool(r.from == m.id and r.macro == k);
        var buf: [16]u8 = undefined;
        const at = x + @as(i32, @intCast(k)) * panel.unit;
        ui.small(at + 3, y, panel.unit - 6, 20, "+ LINK", style.teal, std.meta.eql(ui.reins.waits, w), .{ .rein = .{ .link = w } });
        if (many > 0) ui.screen.center(.small, at + panel.unit / 2, y + 30, style.dim, style.print(&buf, "{d}", .{many}), 0);
    }
}

pub fn draw(ui: *Ui, s: *const Session, m: *const Module) void {
    const g = &ui.screen;
    const a = ui.areas().side;
    const b = &ui.bay;
    const w = a.w - 1;
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    g.rect(a.x + w, a.y, 1, a.h, style.edge);
    g.text(.body, a.x + 10, a.y + 11, style.colorFor(m), "Macros");
    ui.small(a.x + w - 52, a.y + 8, 44, 22, "DONE", style.teal, false, .{ .bay = .close });
    const area = Area{ .x = a.x, .y = a.y + head, .w = w, .h = a.h - head };
    b.top = std.math.clamp(b.top, 0, @max(0, b.tall - area.h));
    ui.within(area);
    defer ui.whole();
    var y = area.y - b.top;
    for (0..Macros.count) |k| {
        const me = Which{ .id = m.id, .macro = @intCast(k) };
        const waits = std.meta.eql(ui.reins.waits, me);
        var buf: [16]u8 = undefined;
        g.rect(area.x + 8, y, w - 16, tall - 2, if (waits) style.raised else style.panel);
        g.text(.body, area.x + 14, y + 7, style.bright, style.print(&buf, "{d}", .{k + 1}));
        const long = w - 16 - 84;
        g.rect(area.x + 30, y + 11, long, 6, style.back);
        g.rect(area.x + 30, y + 11, @intFromFloat(@round(m.shareAt(k, m.heard(k)) * @as(f32, @floatFromInt(long)))), 6, style.colorFor(m));
        ui.hit(area.x + 30, y + 2, long, tall - 6, .{ .rein = .{ .macro = me } });
        ui.small(area.x + w - 62, y + 4, 50, 20, "+ LINK", style.teal, waits, .{ .rein = .{ .wait = me } });
        y += tall;
        for (s.patch.reins.items) |*r| if (r.from == m.id and r.macro == k) {
            row(ui, s, r, .{ .x = area.x + 16, .y = y, .w = w - 24, .h = line });
            y += line;
        };
        y += 4;
    }
    b.tall = y + b.top - area.y + 4;
    if (b.tall > area.h) {
        const long = @max(20, @divTrunc(area.h * area.h, b.tall));
        g.rect(area.x + w - 4, area.y + @divTrunc((area.h - long) * b.top, b.tall - area.h), 3, long, style.edge);
    }
}
fn row(ui: *Ui, s: *const Session, r: *const Patch.Rein, a: Area) void {
    const g = &ui.screen;
    const m = s.patch.find(r.to) orelse return;
    const k = Setting{ .id = r.to, .index = r.index };
    g.rect(a.x, a.y, a.w, a.h - 2, style.panel);
    var buf: [96]u8 = undefined;
    const name = panel.nameOf(m, r.index) orelse m.about.params[r.index].name;
    g.text(.body, a.x + 6, a.y + 3, 0xc3c8d8, style.fit(style.print(&buf, "{s} · {s}", .{ m.title(), name }), style.body(a.w - 28)));
    g.center(.body, a.x + a.w - 11, a.y + 11, style.dim, "×", 0);
    ui.hit(a.x + a.w - 20, a.y, 20, 20, .{ .rein = .{ .cut = k } });
    // The way from the one end to the other, as the macro goes.
    const px = a.x + slide + 10;
    const pw = a.w - 2 * slide - 20;
    const top = a.y + 20;
    const ph = 14;
    g.rect(px, top, pw, ph, style.back);
    var last: ?[2]f32 = null;
    for (0..17) |i| {
        const share = @as(f32, @floatFromInt(i)) / 16;
        const at = [2]f32{ @as(f32, @floatFromInt(2 * px)) + share * @as(f32, @floatFromInt(2 * pw)), @as(f32, @floatFromInt(2 * (top + ph) - 2)) - r.at(share) * (2 * ph - 4) };
        if (last) |p| g.line(p[0], p[1], at[0], at[1], 2, style.teal);
        last = at;
    }
    ui.hit(px, top - 1, pw, ph + 2, .{ .rein = .{ .part = .{ .of = k, .what = .bend } } });
    for ([_]Part{ .low, .high }, [_]i32{ a.x + 5, a.x + a.w - slide - 5 }, [_]f32{ r.low, r.high }) |what, x, share| {
        const held = ui.drag == .knob and ui.drag.knob.what == .rein and std.meta.eql(ui.drag.knob.what.rein.of, k) and ui.drag.knob.what.rein.part == what;
        var word: [16]u8 = undefined;
        const says = panel.worded(m, r.index, share, &word);
        g.rect(x, top, slide, ph, style.back);
        g.rect(x, top + ph - 2, @intFromFloat(@round(share * slide)), 2, style.teal);
        g.center(.small, x + slide / 2, top + 6, if (held) style.bright else style.dim, style.fit(if (says.len > 0) says else style.print(&word, "{d:.0} %", .{share * 100}), 9), 0);
        ui.hit(x, top - 1, slide, ph + 2, .{ .rein = .{ .part = .{ .of = k, .what = what } } });
    }
}
