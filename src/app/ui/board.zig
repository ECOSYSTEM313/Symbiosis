//! A project has one set of control assignments. This window owns the current
//! selection, the parameter browser and the uncommitted gesture only.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Label = @import("../../rack/label.zig");
const Layout = @import("../../performance/layout.zig");
const Bindings = @import("../../performance/bindings.zig");
const Drum = @import("../../rack/drum.zig");
const Steps = @import("../../performance/steps.zig");
const style = @import("style.zig");
const Area = style.Area;
const Board = @This();
const Widget = @import("widget.zig");
const Page = enum { custom, mixer, steps, widget };
pub const Position = struct {
    bank: u2,
    slot: u3,

    pub fn get(pos: Position, s: *const Session) *const Layout.Slot {
        return &s.surface.banks[pos.bank].slots[pos.slot];
    }
    fn edit(pos: Position, s: *Session) *Layout.Slot {
        return &s.surface.banks[pos.bank].slots[pos.slot];
    }
};
pub const Edit = struct { bank: u2, slot: ?u3 = null, replace: bool = true };
pub const Grip = struct { dx: i32, dy: i32 };
pub const Press = union(enum) {
    background,
    page: Page,
    bank: u2,
    value: Position,
    select: u3,
    kind: Layout.Kind,
    rename,
    rename_bank,
    clear,
    learn,
    cancel,
    shift: i8,
    source: i8,
    param_page: i8,
    assign: Ui.Setting,
    fill,
    macros,
    link,
    pin,
    move,
    hide,
    expand,
    fold,
    bubble_bank: u2,
    mix: i8,
    track: i8,
    clip: i8,
    launch,
    sequence: Steps.Action,
    widget: Widget.Press,
};

page: Page = .custom,
selected: Position = .{ .bank = 0, .slot = 0 },
device: u32 = 0,
param_page: usize = 0,
mix: usize = 0,
folded: bool = false,
learning: ?Position = null,
steps: Steps = .{},
widget: Widget = .{},

pub const learning_hint = "Pick a device knob, choice or fader for this slot. Esc cancels.";
pub fn hint(ui: *const Ui) []const u8 {
    if (ui.view_locked) return "Controls locked for performance. Unlock the view to change assignments.";
    return switch (ui.controls_page.page) {
        .custom => "Select a slot and pick a parameter. PIN TO GRID also shows the bank in Session.",
        .mixer => "Touch a channel name to select its track. Drag a fader or tap MUTE. The master stays in place.",
        .widget => "Pick a pad and tap steps. NOTES plays the synth. ARM PAGE sends the current values. ROUTE opens MIDI and audio settings.",
        .steps => "Tap to add or remove a note. Row arrows change pitch or pad. SEQ toggles the sequencer.",
    };
}

pub fn cancel(ui: *Ui) void {
    ui.controls_page.learning = null;
}
pub fn finish(ui: *Ui, s: *Session, edit: Edit) void {
    if (ui.view_locked) return;
    const bank = &s.surface.banks[edit.bank];
    if (edit.slot) |i| bank.slots[i].name = ui.text else bank.name = ui.text;
}

fn assign(s: *Session, pos: Position, k: Ui.Setting) bool {
    const slot = pos.edit(s);
    var fresh = Layout.Slot{};
    if (!fresh.bind(s, k.id, k.index)) return false;
    const m = s.patch.find(k.id).?;
    const p = m.about.params[k.index];
    if (p.max - p.min == 1) fresh.kind = .button else if (m.kind == .channel or m.kind == .out) fresh.kind = .fader;
    if (slot.id != 0 or slot.kind != .knob) fresh.kind = slot.kind;
    fresh.name = slot.name;
    slot.* = fresh;
    return true;
}

/// Consume the original click, including label hits on plug-in knobs. Assigning
/// a control never changes its value or starts a second learning mode.
pub fn take(ui: *Ui, s: *Session, action: Ui.Action) bool {
    const pos = ui.controls_page.learning orelse return false;
    if (ui.view_locked or action == .map or action == .rein or action == .view_lock) {
        cancel(ui);
        return false;
    }
    const k: Ui.Setting = switch (action) {
        .knob, .learn => |setting| setting,
        .choice => |c| c.setting,
        .fader => |id| .{ .id = id, .index = 0 },
        else => return false,
    };
    if (!assign(s, pos, k)) {
        ui.status = "Choose a movable parameter. For plug-ins, expose its knob first.";
        return true;
    }
    cancel(ui);
    ui.controls_page.selected = pos;
    ui.controls_page.device = k.id;
    ui.controls_page.param_page = 0;
    ui.visit(s, .controls);
    ui.status = "Control assigned. Drag it to play the device.";
    return true;
}

fn next(current: usize, by: i8, total: usize) usize {
    return @intCast(std.math.clamp(@as(i64, @intCast(current)) + by, 0, @as(i64, @intCast(total -| 1))));
}

fn deviceAt(b: *Board, s: *const Session, by: i8) ?*Module {
    // Include the selected track's entire rack, then the main output.
    const owner = s.strip().module.id;
    var first: ?*Module = null;
    var last: ?*Module = null;
    var preferred: ?*Module = null;
    var current: ?*Module = null;
    var previous: ?*Module = null;
    var after: ?*Module = null;
    for (s.places.items) |place| {
        if (place.owner != owner and place.id != s.out.id) continue;
        const m = s.patch.find(place.id) orelse continue;
        for (0..m.params.len) |index| {
            if (Layout.Slot.allowed(m, index)) break;
        } else continue;
        if (first == null) first = m;
        if (preferred == null and m.kind != .out and m.kind != .channel) preferred = m;
        if (m.id == b.device) {
            current = m;
            previous = last;
        } else if (current != null and after == null) after = m;
        last = m;
    }
    const m = current orelse preferred orelse first orelse return null;
    if (b.device != m.id or by != 0) b.param_page = 0;
    b.device = if (by < 0) (previous orelse last.?).id else if (by > 0) (after orelse first.?).id else m.id;
    return s.patch.find(b.device);
}

fn indices(m: *const Module, page: *usize, out: *[8]usize) usize {
    var count: usize = 0;
    for (0..m.params.len) |i| {
        if (!Layout.Slot.allowed(m, i)) continue;
        if (count / 8 == page.*) out[count % 8] = i;
        count += 1;
    }
    if (page.* != 0 and page.* > (count -| 1) / 8) {
        page.* = 0;
        return indices(m, page, out);
    }
    return count;
}

fn fill(b: *Board, s: *Session, m: *Module) void {
    var list: [8]usize = undefined;
    const n = indices(m, &b.param_page, &list);
    const bank = &s.surface.banks[b.selected.bank];
    var i: usize = 0;
    for (list[0..@min(8, n - 8 * b.param_page)]) |k| {
        for (&bank.slots) |*slot| {
            if (slot.id == m.id and slot.index == k) break;
        } else {
            while (i < 8 and bank.slots[i].id != 0) i += 1;
            if (i == 8) break;
            _ = assign(s, .{ .bank = b.selected.bank, .slot = @intCast(i) }, .{ .id = m.id, .index = k });
        }
    }
}

pub fn press(ui: *Ui, s: *Session, p: Press, a: Area, x: i32, y: i32, twice: bool) void {
    const b = &ui.controls_page;
    const pos = b.selected;
    const bank = &s.surface.banks[pos.bank];
    const slot = pos.edit(s);
    if (ui.view_locked or ui.map.on) switch (p) {
        .background, .page, .value, .bank, .bubble_bank, .fold, .mix, .sequence, .track, .clip, .launch, .widget => {},
        else => return,
    };
    switch (p) {
        .background => {},
        .page => |page| {
            if (page == .mixer and b.page != .mixer) b.mix = s.open.strip / 8;
            b.page = page;
        },
        .bank => |n| b.selected.bank = n,
        .value => |target| {
            const control = target.get(s);
            const m = control.resolve(s) orelse return;
            const k = control.index;
            if (control.kind == .button) {
                // Every tap counts, also the quick ones that the system takes for two clicks.
                Bindings.set(s, control, if (Bindings.value(m, k) >= 0.5) 0 else 127);
                return;
            }
            const vertical = control.kind == .fader;
            ui.turn(.{ .setting = .{ .id = m.id, .index = k } }, m.shareAt(k, m.baseValue(k)), x, y, if (vertical) @floatFromInt(a.h) else 160);
            ui.drag.knob.vertical = vertical;
            if (twice) ui.dial(s, m.shareAt(k, @floatFromInt(m.begins(k)))) else if (vertical) ui.dial(s, std.math.clamp(@as(f32, @floatFromInt(a.y + a.h - y)) / @as(f32, @floatFromInt(a.h)), 0, 1));
        },
        .select => |i| b.selected.slot = i,
        .kind => |kind| slot.kind = kind,
        .rename, .rename_bank => {
            ui.typing = .{ .board = .{ .bank = pos.bank, .slot = if (p == .rename) pos.slot else null } };
            ui.text = if (p == .rename) slot.name else bank.name;
        },
        .clear => slot.* = .{},
        .shift => |by| {
            const i: u3 = @intCast(next(pos.slot, by, 8));
            std.mem.swap(Layout.Slot, slot, &bank.slots[i]);
            b.selected.slot = i;
        },
        .learn => {
            const source = b.deviceAt(s, 0);
            ui.visit(s, .grid);
            ui.low = true;
            ui.tab = .devices;
            if (source) |m| if (m != s.out) ui.show(s, m.id);
            b.learning = pos;
        },
        .cancel => {
            cancel(ui);
            ui.visit(s, .controls);
        },
        .source => |by| _ = b.deviceAt(s, by),
        .param_page => |by| if (b.deviceAt(s, 0)) |m| {
            var list: [8]usize = undefined;
            const n = indices(m, &b.param_page, &list);
            b.param_page = next(b.param_page, by, (n + 7) / 8);
        },
        .assign => |k| {
            if (!assign(s, pos, k)) ui.status = "This control is unavailable.";
        },
        .fill => if (b.deviceAt(s, 0)) |m| b.fill(s, m),
        .macros => {
            for (&bank.slots) |*v| if (v.id != 0) {
                ui.status = "Choose an empty bank for eight new macros.";
                return;
            };
            const m = s.addModule(.macros, 1) catch |err| return ui.say(err);
            b.device = m.id;
            b.param_page = 0;
            b.fill(s, m);
            if (bank.name.len == 0) bank.name = .from("Macros");
        },
        .link => if (slot.resolve(s)) |m| {
            if (m.kind != .macros or slot.index >= Module.Macros.count) return;
            ui.visit(s, .grid);
            ui.low = true;
            ui.tab = .devices;
            ui.show(s, m.id);
            Ui.Reins.press(ui, s, .{ .link = .{ .id = m.id, .macro = @intCast(slot.index) } }, x, y, false);
        },
        .pin => {
            s.surface.bubble = !s.surface.bubble or s.surface.bubble_bank != pos.bank;
            s.surface.bubble_bank = pos.bank;
            b.folded = false;
        },
        .move => {
            const box = bubbleBox(ui, s);
            ui.drag = .{ .bubble = .{ .dx = x - box.x, .dy = y - box.y } };
        },
        .hide => s.surface.bubble = false,
        .expand => {
            b.selected.bank = s.surface.bubble_bank;
            b.page = .custom;
            ui.visit(s, .controls);
        },
        .fold => b.folded = !b.folded,
        .bubble_bank => |n| s.surface.bubble_bank = n,
        .mix => |by| b.mix = next(b.mix, by, (s.strips.items.len + 7) / 8),
        .track => |by| {
            ui.step(s, by, 0);
            b.device = 0;
        },
        .clip => |by| ui.step(s, 0, by),
        .launch => if (s.at(s.open) != null) s.launch(s.open),
        .sequence => |action| {
            b.steps.press(s, action);
            if (action == .lane) if (b.steps.kit) |id| if (s.patch.find(id)) |m| Ui.Canyon.select(ui, m, b.steps.lane);
        },
        .widget => |action| Widget.press(ui, s, action, a, x, y, twice),
    }
}

const colors = [_]u32{ style.teal, style.audio, 0xb294ff, 0xffb056 };
pub fn column(a: Area, index: usize, count: i32) Area {
    const i: i32 = @intCast(index);
    const left = @divTrunc(i * a.w, count);
    return .{ .x = a.x + left + 3, .w = @divTrunc((i + 1) * a.w, count) - left - 6, .y = a.y, .h = a.h };
}
fn button(ui: *Ui, x: i32, y: i32, w: i32, h: i32, label: []const u8, color: u32, lit: bool, p: Press) void {
    ui.plate(x, y, w, h, .body, label, color, lit, .{ .board = p });
}
fn midpoint(a: Area) i32 {
    return a.x + @divTrunc(a.w, 2);
}
fn center(ui: *Ui, a: Area, y: i32, color: u32, label: []const u8) void {
    ui.screen.center(.body, midpoint(a), y, color, style.fit(label, style.body(a.w - 8)), 0);
}
fn scale(i: i32) f32 {
    return @floatFromInt(2 * i);
}
pub fn dial(ui: *Ui, a: Area, f: f32, color: u32) void {
    const g = &ui.screen;
    const x = scale(midpoint(a));
    const y = scale(a.y + @divTrunc(a.h, 2));
    const r = scale(@min(58, @divTrunc(@min(a.w, a.h) - 12, 2)));
    const arc: f32 = 2.36;
    g.disc(x, y, r * 0.83, style.back, 1);
    g.disc(x, y, r * 0.78, style.raised, 1);
    for (0..41) |tick| {
        const v = @as(f32, @floatFromInt(tick)) / 40;
        const angle = arc * (2 * v - 1);
        const dx = @sin(angle);
        const dy = -@cos(angle);
        const len: f32 = if (tick % 5 == 0) 0.86 else 0.92;
        g.line(x + r * dx * len, y + r * dy * len, x + r * dx, y + r * dy, if (tick % 5 == 0) 3 else 2, if (v <= f) color else style.off);
    }
    const angle = arc * (2 * f - 1);
    const dx = @sin(angle) * r;
    const dy = -@cos(angle) * r;
    g.line(x + dx * 0.35, y + dy * 0.35, x + dx * 0.71, y + dy * 0.71, 4, color);
}
pub fn fader(ui: *Ui, a: Area, f: f32, color: u32) void {
    const g = &ui.screen;
    const x = midpoint(a);
    const y = a.y + @as(i32, @intFromFloat(@round((1 - f) * @as(f32, @floatFromInt(a.h)))));
    for (0..11) |i| {
        const tick = a.y + @divTrunc(a.h * @as(i32, @intCast(i)), 10);
        const n: i32 = if (i % 5 == 0) 21 else 14;
        g.rect(x - n, tick, 2 * n, 1, style.off);
    }
    g.rect(x - 5, a.y, 10, a.h, style.back);
    g.rect(x - 2, y, 4, a.y + a.h - y, color);
    g.rect(x - 19, y - 6, 38, 13, style.bright);
    g.rect(x - 17, y, 34, 1, style.deep);
}

fn slotControl(ui: *Ui, s: *const Session, pos: Position, a: Area, bubble: bool) void {
    const g = &ui.screen;
    const slot = pos.get(s);
    const color = colors[pos.bank];
    const chosen = !bubble and !ui.view_locked and ui.controls_page.selected.slot == pos.slot;
    const x = midpoint(a);
    g.rect(a.x, a.y, a.w, a.h, style.panel);
    if (chosen) g.frame(a.x, a.y, a.w, a.h, color);
    const editing = chosen and ui.typing == .board and ui.typing.board.slot == pos.slot;
    var typed: [Label.room + 2]u8 = undefined;
    const m = slot.resolve(s) orelse {
        if (!bubble and !ui.view_locked) {
            ui.hit(a.x, a.y, a.w, a.h, .{ .board = .{ .select = pos.slot } });
            g.center(.body, x, a.y + 20, if (chosen) color else style.off, &.{ '0', '1' + @as(u8, pos.slot) }, 1);
        }
        if (!bubble and (editing or slot.name.len > 0)) center(ui, a, a.y + 48, if (editing) style.cv else style.bright, if (editing) style.print(&typed, "{s}_", .{ui.text.text()}) else slot.name.text());
        if (!bubble and !ui.view_locked) g.center(.stage, x, a.y + @divTrunc(a.h, 2) - 9, if (chosen) color else style.off, "+", 0);
        center(ui, a, a.y + @divTrunc(a.h, 2) + @as(i32, if (bubble) 0 else 20), style.dim, if (slot.id == 0) (if (bubble) "—" else "Empty") else "Offline");
        return;
    };
    var label: [48]u8 = undefined;
    var buf: [16]u8 = undefined;
    const title = Bindings.name(s, slot, m, &label);
    const value = Bindings.value(m, slot.index);
    const mark: i32 = if (bubble) 0 else 32;
    if (!bubble) {
        var text: [96]u8 = undefined;
        const str = style.print(&text, "{d:0>2}  {s}", .{ @as(usize, pos.slot) + 1, style.fit(m.title(), style.small(a.w - 40)) });
        g.rect(a.x + 1, a.y + 1, a.w - 2, mark, if (chosen) color else style.raised);
        g.center(.small, x, a.y + 16, if (chosen) style.back else style.dim, str, 0);
        if (!ui.view_locked) ui.hit(a.x, a.y, a.w, mark, .{ .board = .{ .select = pos.slot } });
    }
    center(ui, a, a.y + mark + 16, if (editing) style.cv else style.bright, if (editing) style.print(&typed, "{s}_", .{ui.text.text()}) else title);
    const body = Area{ .x = a.x, .y = a.y + mark + 32, .w = a.w, .h = a.h - mark - 62 };
    const rail = Area{ .x = body.x, .y = body.y + 8, .w = body.w, .h = body.h - 16 };
    const region = if (slot.kind == .fader) rail else Area{ .x = a.x, .y = a.y + mark, .w = a.w, .h = a.h - mark };
    switch (slot.kind) {
        .knob => if (bubble) g.knob(x, body.y + @divTrunc(body.h, 2), false, 0, value, style.off, color) else dial(ui, body, value, color),
        .fader => fader(ui, rail, value, color),
        .button => {
            const on = value >= 0.5;
            const h = @min(64, body.h - 6);
            const y = body.y + @divTrunc(body.h - h, 2);
            g.rect(a.x + 8, y, a.w - 16, h, if (on) color else style.raised);
            g.frame(a.x + 8, y, a.w - 16, h, color);
            center(ui, a, y + @divTrunc(h, 2), if (on) style.back else color, if (on) "ON" else "OFF");
        },
    }
    g.center(.value, x, a.y + a.h - 15, color, style.fit(Bindings.shown(m, slot.index, &buf), @intCast(@divTrunc(a.w - 4, 8))), 0);
    ui.hit(region.x, region.y, region.w, region.h, .{ .board = .{ .value = pos } });
}

fn bubbleArea(ui: *const Ui) Area {
    const main = ui.areas().main;
    return .{ .x = main.x + 8, .y = main.y + 8, .w = main.w - 16, .h = main.h - 16 };
}
fn bubbleBox(ui: *const Ui, s: *const Session) Area {
    const a = bubbleArea(ui);
    const w = @min(670, a.w);
    const h: i32 = if (ui.controls_page.folded) 38 else 162;
    return .{ .x = a.x + @divTrunc((a.w - w) * @as(i32, s.surface.x), 1000), .y = a.y + @divTrunc((a.h - h) * @as(i32, s.surface.y), 1000), .w = w, .h = h };
}
pub fn move(ui: *Ui, s: *Session, grip: Grip, x: i32, y: i32) void {
    if (ui.view_locked or !visible(ui, s)) return;
    const a = bubbleArea(ui);
    const box = bubbleBox(ui, s);
    if (a.w > box.w) s.surface.x = @intCast(@divTrunc(1000 * std.math.clamp(x - a.x - grip.dx, 0, a.w - box.w), a.w - box.w));
    if (a.h > box.h) s.surface.y = @intCast(@divTrunc(1000 * std.math.clamp(y - a.y - grip.dy, 0, a.h - box.h), a.h - box.h));
}
fn visible(ui: *const Ui, s: *const Session) bool {
    return s.surface.bubble and ui.view == .grid and !ui.expandedClip() and ui.controls_page.learning == null and ui.areas().main.h >= 178;
}
pub fn covers(ui: *const Ui, s: *const Session, x: i32, y: i32) bool {
    return visible(ui, s) and bubbleBox(ui, s).has(x, y);
}
pub fn overlay(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    if (ui.controls_page.learning) |pos| {
        var buf: [92]u8 = undefined;
        const a = ui.areas().main;
        const x = a.x + @divTrunc(a.w - 382, 2);
        const y = a.y + a.h - 44;
        g.rect(x, y, 382, 38, style.raised);
        g.frame(x, y, 382, 38, style.cv);
        g.text(.body, x + 12, y + 12, style.cv, style.print(&buf, "LEARN  {c}{d}    Choose a knob or fader", .{ 'A' + @as(u8, pos.bank), @as(u8, pos.slot) + 1 }));
        button(ui, x + 294, y + 4, 84, 30, "CANCEL", style.bright, false, .cancel);
        ui.hit(x, y, 294, 38, .{ .board = .background });
        return;
    }
    if (!visible(ui, s)) return;
    const a = bubbleBox(ui, s);
    const idx = s.surface.bubble_bank;
    const bank = &s.surface.banks[idx];
    const color = colors[idx];
    g.tint(a.x + 4, a.y + 5, a.w, a.h, 0, 155);
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    g.frame(a.x, a.y, a.w, a.h, color);
    ui.hit(a.x, a.y, a.w, a.h, .{ .board = .background });
    const y = a.y + 4;
    const x = a.x + a.w;
    if (!ui.view_locked) {
        ui.hit(a.x, a.y, a.w - 310, 38, .{ .board = .move });
        for (0..3) |j| g.rect(a.x + 10, y + 10 + @as(i32, @intCast(j)) * 4, 14, 1, style.dim);
    }
    g.text(.body, a.x + 34, y + 8, color, if (bank.name.len != 0) style.fit(bank.name.text(), 34) else "PERFORMANCE CONTROLS");
    for (0..4) |j| button(ui, x - 308 + @as(i32, @intCast(j)) * 39, y, 36, 30, &.{'A' + @as(u8, @intCast(j))}, colors[j], idx == j, .{ .bubble_bank = @intCast(j) });
    if (!ui.view_locked) {
        button(ui, x - 148, y, 68, 30, "EDIT", style.bright, false, .expand);
        button(ui, x - 39, y, 34, 30, "×", style.dim, false, .hide);
    }
    button(ui, x - 76, y, 34, 30, if (ui.controls_page.folded) "+" else "–", style.dim, false, .fold);
    if (!ui.controls_page.folded) for (0..8) |j| {
        const area = column(.{ .x = a.x + 3, .w = a.w - 6, .y = a.y + 39, .h = a.h - 45 }, j, 8);
        slotControl(ui, s, .{ .bank = idx, .slot = @intCast(j) }, area, true);
    };
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const b = &ui.controls_page;
    const g = &ui.screen;
    const a = ui.areas().main;
    ui.within(a);
    defer ui.whole();
    const x = a.x + 14;
    const y = a.y + 12;
    const right = a.x + a.w - 14;
    const w = right - x;
    g.text(.value, x, y + 12, style.bright, "CONTROLS");
    for ([_]Page{ .custom, .mixer, .steps, .widget }, [_][]const u8{ "MY BANKS", "MIXER", "STEPS", "WIDGET" }, 0..) |page, text, i| {
        button(ui, x + 90 + @as(i32, @intCast(i)) * 93, y, 88, 40, text, style.teal, b.page == page, .{ .page = page });
    }
    const tx = x + 481;
    button(ui, tx, y, 42, 40, "←", style.dim, false, .{ .track = -1 });
    button(ui, right - 42, y, 42, 40, "→", style.dim, false, .{ .track = 1 });
    const title = Area{ .x = tx + 46, .y = y, .w = right - tx - 92, .h = 40 };
    var text: [Label.room + 8]u8 = undefined;
    var buf: [Label.room + 34]u8 = undefined;
    g.rect(title.x, y, title.w, 40, style.panel);
    const track = s.called(s.open.strip, &text);
    center(ui, title, y + 20, Ui.grid.colorAt(s, s.open.strip), style.print(&buf, "TRACK {d:0>2}   {s}", .{ s.open.strip + 1, track }));
    g.rect(x, y + 53, w, 1, style.edge);
    const body = Area{ .x = x, .y = y + 66, .w = w, .h = a.h - 92 };
    switch (b.page) {
        .custom => custom(ui, s, body),
        .mixer => mixer(ui, s, body),
        .steps => sequence(ui, s, body),
        .widget => Widget.draw(ui, s, body),
    }
}

fn custom(ui: *Ui, s: *const Session, a: Area) void {
    const b = &ui.controls_page;
    const g = &ui.screen;
    const pos = b.selected;
    const color = colors[pos.bank];
    const x = a.x;
    const y = a.y;
    const right = x + a.w;
    const edit = !ui.view_locked and !ui.map.on;
    var buf: [144]u8 = undefined;
    const bank_w = @divTrunc(a.w - @as(i32, if (edit) 253 else 0), 4);
    for (&s.surface.banks, 0..) |*v, i| {
        const active = i == pos.bank;
        const name = if (active and ui.typing == .board and ui.typing.board.slot == null) style.print(&buf, "{s}_", .{ui.text.text()}) else if (v.name.len > 0) v.name.text() else "Bank";
        var label: [144]u8 = undefined;
        button(ui, x + bank_w * @as(i32, @intCast(i)), y, bank_w - 5, 38, style.print(&label, "{c}   {s}", .{ 'A' + @as(u8, @intCast(i)), name }), colors[i], active, .{ .bank = @intCast(i) });
    }
    if (edit) {
        button(ui, right - 247, y, 109, 38, "NAME BANK", style.dim, false, .rename_bank);
        const pinned = s.surface.bubble and s.surface.bubble_bank == pos.bank;
        button(ui, right - 132, y, 132, 38, if (pinned) "UNPIN GRID" else "PIN TO GRID", color, pinned, .pin);
    }
    const below: i32 = if (edit) 199 else 0;
    const row = Area{ .x = x - 3, .w = a.w + 6, .y = y + 51, .h = a.h - 51 - below };
    for (0..8) |i| slotControl(ui, s, .{ .bank = pos.bank, .slot = @intCast(i) }, column(row, i, 8), false);
    if (!edit) return;
    const tools = y + a.h - below + 12;
    const selected = pos.get(s);
    g.text(.value, x, tools + 10, color, style.print(&buf, "{c}{d}", .{ 'A' + @as(u8, pos.bank), @as(u8, pos.slot) + 1 }));
    for ([_]Layout.Kind{ .knob, .fader, .button }, [_][]const u8{ "KNOB", "FADER", "BUTTON" }, 0..) |kind, name, i| button(ui, x + 36 + @as(i32, @intCast(i)) * 68, tools, 64, 36, name, color, selected.kind == kind, .{ .kind = kind });
    button(ui, x + 248, tools, 66, 36, "NAME", style.dim, false, .rename);
    button(ui, x + 319, tools, 46, 36, "←", style.dim, false, .{ .shift = -1 });
    button(ui, x + 370, tools, 46, 36, "→", style.dim, false, .{ .shift = 1 });
    button(ui, x + 421, tools, 70, 36, "CLEAR", style.dim, false, .clear);
    button(ui, right - 244, tools, 103, 36, "LEARN", style.cv, false, .learn);
    const linked = if (selected.resolve(s)) |m| m.kind == .macros and selected.index < Module.Macros.count else false;
    button(ui, right - 135, tools, 135, 36, if (linked) "+ LINK MACRO" else "+ MACRO BANK", style.teal, false, if (linked) .link else .macros);
    const top = tools + 53;
    g.rect(x, top - 10, a.w, 1, style.edge);
    const m = b.deviceAt(s, 0) orelse return;
    var list: [8]usize = undefined;
    const n = indices(m, &b.param_page, &list);
    const offset = b.param_page * 8;
    const pages = (n + 7) / 8;
    button(ui, x, top, 42, 36, "←", style.dim, false, .{ .source = -1 });
    button(ui, right - 343, top, 42, 36, "→", style.dim, false, .{ .source = 1 });
    g.text(.body, x + 56, top + 11, style.dim, "DEVICE");
    g.text(.value, x + 116, top + 10, style.bright, style.fit(m.title(), style.small(a.w - 494)));
    button(ui, right - 288, top, 42, 36, "–", if (offset == 0) style.off else style.dim, false, .{ .param_page = -1 });
    g.center(.value, right - 211, top + 18, style.bright, style.print(&buf, "{d} / {d}", .{ b.param_page + 1, pages }), 0);
    button(ui, right - 177, top, 42, 36, "+", if (b.param_page + 1 >= pages) style.off else style.dim, false, .{ .param_page = 1 });
    button(ui, right - 122, top, 122, 36, "FILL EMPTY", color, false, .fill);
    g.text(.small, x, top + 47, style.dim, style.print(&buf, "ASSIGN TO {c}{d}   /   Tap a parameter below or choose LEARN to pick one in the rack.", .{ 'A' + @as(u8, pos.bank), @as(u8, pos.slot) + 1 }));
    for (0..8) |i| {
        const area = column(.{ .x = x - 3, .w = a.w + 6, .y = top + 72, .h = 60 }, i, 8);
        if (i + offset >= n) {
            g.rect(area.x, area.y, area.w, area.h, style.deep);
            continue;
        }
        const k = list[i];
        const active = m.id == selected.id and k == selected.index;
        var readout: [16]u8 = undefined;
        g.rect(area.x, area.y, area.w, area.h, style.raised);
        if (active) g.frame(area.x, area.y, area.w, area.h, color);
        center(ui, area, area.y + 19, style.bright, if (m.kind == .drums) m.about.params[k].name else Ui.panel.nameOf(m, k) orelse m.about.params[k].name);
        center(ui, area, area.y + 41, if (active) color else style.dim, Bindings.shown(m, k, &readout));
        ui.hit(area.x, area.y, area.w, area.h, .{ .board = .{ .assign = .{ .id = m.id, .index = k } } });
    }
}

fn mixer(ui: *Ui, s: *const Session, a: Area) void {
    const g = &ui.screen;
    const b = &ui.controls_page;
    const count = (s.strips.items.len + 7) / 8;
    b.mix = @min(b.mix, count -| 1);
    const end = a.x + a.w;
    var buf: [96]u8 = undefined;
    button(ui, a.x, a.y, 70, 40, "←", if (b.mix == 0) style.off else style.dim, false, .{ .mix = -1 });
    button(ui, a.x + 235, a.y, 70, 40, "→", if (b.mix + 1 == count) style.off else style.dim, false, .{ .mix = 1 });
    g.center(.value, a.x + 152, a.y + 20, style.bright, style.print(&buf, "FADERS  {d} / {d}", .{ b.mix + 1, count }), 0);
    g.text(.body, end - 270, a.y + 14, style.dim, "Select a track by tapping its name");
    for (0..9) |i| {
        const box = column(.{ .x = a.x - 3, .y = a.y + 54, .w = a.w + 6, .h = a.h - 54 }, i, 9);
        const index = b.mix * 8 + i;
        const master = i == 8;
        if (!master and index >= s.strips.items.len) {
            g.rect(box.x, box.y, box.w, box.h, style.deep);
            continue;
        }
        const m = if (master) s.out else s.strips.items[index].channel;
        const color = if (master) style.cv else Ui.grid.colorAt(s, index);
        var name: [Label.room + 8]u8 = undefined;
        const label = if (master) "MASTER" else s.called(index, &name);
        g.rect(box.x, box.y, box.w, box.h, style.panel);
        if (master) center(ui, box, box.y + 23, color, label) else ui.plate(box.x, box.y, box.w, 46, .body, label, color, index == s.open.strip, .{ .strip = index });
        const rail = Area{ .x = box.x, .y = box.y + 94, .w = box.w, .h = box.h - 167 };
        const val = m.nearest(0);
        g.center(.value, midpoint(box), box.y + 66, style.bright, style.print(&buf, "{d}", .{val}), 0);
        fader(ui, rail, Bindings.value(m, 0), color);
        ui.hit(rail.x, rail.y, rail.w, rail.h, .{ .fader = m.id });
        if (!master) ui.plate(box.x + 6, box.y + box.h - 51, box.w - 12, 44, .body, "MUTE", style.cv, m.nearest(2) != 0, .{ .choice = .{ .setting = .{ .id = m.id, .index = 2 }, .by = 1 } });
    }
}

// On a drum lane, keep instrument selection and all 16 steps in reach together.
// The underlying Step commands are also used by external performance controls.
fn drumSequence(ui: *Ui, s: *const Session, rack: *const Module, v: Steps.View, a: Area) void {
    const g = &ui.screen;
    const panel = Ui.panel;
    const first = v.lane / Drum.bank * Drum.bank;
    const space = @divTrunc(a.w * 55, 100);
    const x = a.x;
    const right = a.x + a.w;
    const top = a.y + 56;
    const left = x + space + 12;
    const y = top + 51;
    const height = a.h - 168;
    const bottom = a.y + a.h - 50;
    var buf: [48]u8 = undefined;
    const bank_w = @divTrunc(space, Drum.banks);
    for (0..Drum.banks) |i| {
        const bx = x + @as(i32, @intCast(i)) * bank_w;
        ui.plate(bx, top, bank_w - 4, 43, .body, &.{'A' + @as(u8, @intCast(i))}, style.drums, first / Drum.bank == i, .{ .canyon = .{ .bank = .{ .id = rack.id, .index = i } } });
    }
    const step_w = right - left;
    const pad_w = space - 60;
    const solo = panel.anySolo(s, rack);
    panel.overview(ui, s, rack, .{ .x = x, .y = y + 1, .w = 48, .h = height - 7 }, first, Drum.bank, v.lane);
    var note: [8]u8 = undefined;
    g.text(.body, left, top + 4, style.teal, style.print(&buf, "STEPS   {d} – {d}", .{ v.page * 16 + 1, (v.page + 1) * 16 }));
    g.text(.small, left, top + 25, style.dim, style.print(&buf, "{s}   /   MIDI {d}", .{ panel.pitchName(&note, v.lane), Drum.keyOf(v.lane) }));
    ui.plate(right - 124, top, 124, 43, .body, "DRUM GRID", style.teal, false, .{ .canyon = .{ .open = rack.id } });
    for (0..Drum.bank) |i| {
        const row: i32 = @intCast(i / 4);
        const pad_row = 3 - row;
        const pad = first + i;
        const tile = column(.{ .x = x + 54, .y = y + @divTrunc(pad_row * height, 4), .w = pad_w + 5, .h = @divTrunc((pad_row + 1) * height, 4) - @divTrunc(pad_row * height, 4) - 5 }, i % 4, 4);
        panel.padTile(ui, s, rack, pad, tile, v.lane, solo);
        const area = column(.{ .x = left - 3, .y = y + @divTrunc(row * height, 4), .w = step_w + 6, .h = @divTrunc((row + 1) * height, 4) - @divTrunc(row * height, 4) - 5 }, i % 4, 4);
        const bit = @as(u16, 1) << @intCast(i);
        const on = v.bits & bit != 0;
        const enabled = v.valid & bit != 0;
        const tint: u32 = if (i % 4 == 0) style.raised else style.panel;
        g.rect(area.x, area.y, area.w, area.h, if (!enabled) style.deep else if (on) style.teal else tint);
        g.center(if (area.h >= 70) .stage else .value, midpoint(area), area.y + @divTrunc(area.h, 2), if (!enabled) style.edge else if (on) style.back else style.dim, style.print(&buf, "{d:0>2}", .{v.page * 16 + i + 1}), 0);
        if (v.cursor != null and v.cursor.? == i) g.rect(area.x, area.y + area.h - 6, area.w, 6, style.cv);
        if (enabled) ui.hit(area.x, area.y, area.w, area.h, .{ .board = .{ .sequence = .{ .step = @intCast(i) } } });
    }
    ui.plate(x, bottom, 128, 47, .body, "PAD SOUND", style.drums, false, .{ .canyon = .sound });
    button(ui, x + 138, bottom, 165, 47, if (v.enabled) "CLIP SEQ   ON" else "CLIP SEQ   OFF", style.cv, v.enabled, .{ .sequence = .sequence });
    button(ui, left, bottom, 72, 47, "←", style.dim, false, .{ .sequence = .{ .page = -1 } });
    g.center(.value, left + @divTrunc(step_w, 2), bottom + 23, style.bright, style.print(&buf, "PAGE {d} / {d}", .{ v.page + 1, v.pages }), 0);
    button(ui, right - 72, bottom, 72, 47, "→", style.dim, false, .{ .sequence = .{ .page = 1 } });
}

fn sequence(ui: *Ui, s: *const Session, a: Area) void {
    const g = &ui.screen;
    const v = ui.controls_page.steps.view(s);
    var buf: [128]u8 = undefined;
    const x = a.x;
    const right = x + a.w;
    const y = a.y;
    const can = s.strip().sort() == .midi;
    button(ui, x, y, 48, 44, "←", style.dim, false, .{ .clip = -1 });
    g.center(.value, x + 112, y + 22, style.bright, style.print(&buf, "SCENE {d:0>2}", .{s.open.scene + 1}), 0);
    button(ui, x + 176, y, 48, 44, "→", style.dim, false, .{ .clip = 1 });
    if (s.at(s.open) != null) button(ui, x + 236, y, 105, 44, "▶ LAUNCH", style.teal, s.strip().launched == s.open.scene, .launch) else if (can) ui.plate(x + 236, y, 105, 44, .body, "+ CLIP", style.teal, false, .new_clip);
    if (v.lanes != 0) {
        button(ui, right - 354, y, 56, 44, "–", style.dim, false, .{ .sequence = .{ .lane = -1 } });
        g.center(.value, right - 177, y + 22, style.cv, style.fit(v.name.text(), 30), 0);
        button(ui, right - 56, y, 56, 44, "+", style.dim, false, .{ .sequence = .{ .lane = 1 } });
    } else {
        g.center(.value, midpoint(a), y + @divTrunc(a.h, 2), style.dim, v.name.text(), 0);
        return;
    }
    if (a.w >= 760 and a.h >= 312) if (s.drumPads()) |rack| {
        if (rack.kind == .drums) return drumSequence(ui, s, rack, v, a);
    };
    for (0..16) |i| {
        const h = @divTrunc(a.h - 140, 2);
        const area = column(.{ .x = x - 3, .w = a.w + 6, .y = y + 62 + @as(i32, @intCast(i / 8)) * h, .h = h - 8 }, i % 8, 8);
        const bit = @as(u16, 1) << @intCast(i);
        const on = v.bits & bit != 0;
        const active = v.valid & bit != 0;
        const tint: u32 = if (i % 4 == 0) style.raised else style.panel;
        g.rect(area.x, area.y, area.w, area.h, if (!active) style.deep else if (on) style.teal else tint);
        g.center(.stage, midpoint(area), area.y + @divTrunc(area.h, 2), if (!active) style.edge else if (on) style.back else style.dim, style.print(&buf, "{d:0>2}", .{v.page * 16 + i + 1}), 0);
        if (v.cursor != null and v.cursor.? == i) g.rect(area.x, area.y + area.h - 9, area.w, 9, style.cv);
        if (active) ui.hit(area.x, area.y, area.w, area.h, .{ .board = .{ .sequence = .{ .step = @intCast(i) } } });
    }
    const bottom = y + a.h - 52;
    button(ui, x, bottom, 72, 48, "←", style.dim, false, .{ .sequence = .{ .page = -1 } });
    g.center(.value, x + 152, bottom + 24, style.bright, style.print(&buf, "PAGE  {d} / {d}", .{ v.page + 1, v.pages }), 0);
    button(ui, x + 232, bottom, 72, 48, "→", style.dim, false, .{ .sequence = .{ .page = 1 } });
    button(ui, right - 195, bottom, 195, 48, if (v.enabled) "CLIP SEQ   ON" else "CLIP SEQ   OFF", style.cv, v.enabled, .{ .sequence = .sequence });
}
