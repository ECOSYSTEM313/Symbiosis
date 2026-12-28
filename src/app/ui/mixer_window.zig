//! The detached mixer has its own hit list, scroll position and inspector.
//! The editor owns the session, transport, analysis mailbox and all jobs.
const std = @import("std");
const Ui = @import("../ui.zig");
const Mix = Ui.Mix;
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const Module = @import("../../rack/module.zig");
const Strip = Module.Strip;
const Label = @import("../../rack/label.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const print = style.print;

const top = 40;
const bottom = 28;
const rail = 264;
const master = 124;

const Bank = struct {
    w: i32,
    step: i32,
    end: i32,
    count: i32,
    fn layout(ui: *const Ui, s: *const Session) Bank {
        // A freeze renders a replacement audio strip. Group folds in the
        // editor don't take the mixer controls of the group's tracks away.
        var n: i32 = 0;
        for (s.strips.items) |*track| n += @intFromBool(track.under == 0);
        const available = ui.screen.w - rail - master - 16;
        const slots = @max(1, @min(n, @divTrunc(available, Ui.grid.step)));
        const step = @min(164, @divTrunc(available, slots));
        // Keep whole channels on each page despite rounding to points.
        const w = if (n > slots) slots * step else available;
        return .{ .w = w, .step = step, .end = @max(0, n * step - w), .count = n };
    }
};

fn header(ui: *Ui, s: *const Session, bank: Bank) void {
    const g = &ui.screen;
    const scroll = ui.mix.scroll;
    var buf: [64]u8 = undefined;
    g.rect(0, 0, g.w, top - 6, style.panel);
    g.spaced(.body, 12, 9, style.bright, "MIXER", 2);
    if (bank.end > 0) {
        const first = @divTrunc(scroll, bank.step) + 1;
        const last = @divTrunc(scroll + bank.w - 1, bank.step) + 1;
        ui.small(94, 6, 42, 22, "PREV", if (scroll == 0) style.off else style.dim, false, .{ .mix = .{ .scroll = @max(0, scroll - bank.w) } });
        g.center(.small, 198, 17, style.bright, print(&buf, "{d} - {d}  /  {d}", .{ first, last, bank.count }), 0);
        ui.small(260, 6, 42, 22, "NEXT", if (scroll == bank.end) style.off else style.dim, false, .{ .mix = .{ .scroll = @min(bank.end, scroll + bank.w) } });
        const total = bank.w + bank.end;
        g.rect(8, g.h - bottom + 3, bank.w, 2, style.edge);
        g.rect(8 + @divTrunc(scroll * bank.w, total), g.h - bottom + 3, @divTrunc(bank.w * bank.w, total), 2, style.dim);
    } else g.text(.small, 94, 10, style.dim, if (bank.count == 1) "1 CHANNEL" else print(&buf, "{d} CHANNELS", .{bank.count}));
    if (s.mix.preview) {
        g.text(.small, 328, 10, style.cv, "MIX PREVIEW");
        ui.small(422, 6, 60, 22, "KEEP", style.teal, false, .{ .mix = .keep });
        ui.small(488, 6, 60, 22, "CANCEL", style.cv, false, .{ .mix = .cancel });
    } else ui.small(328, 6, 102, 22, "PREVIEW MIX", style.cv, false, .{ .mix = .preview });
    if (ui.view_locked) g.text(.small, g.w - rail - 120, 10, style.cv, "VIEW LOCKED");
    g.text(.small, g.w - rail + 10, 10, style.dim, "CHANNEL  /  MASTER  /  MONITOR");
    const help = "Click a channel name to inspect it. Drag levels up or down. Double-click to reset.";
    g.text(.small, 10, g.h - 18, style.dim, style.fit(if (ui.status.len != 0) ui.status else help, style.small(g.w - 20)));
}

fn fader(c: Mix.Column, m: *Module, ink: u32) void {
    const ui = c.ui;
    const g = &ui.screen;
    const x = c.x + @divTrunc(c.w, 2);
    const y = c.y + 229;
    const floor = g.h - bottom - 68;
    const travel = floor - y;
    const distance: f32 = @floatFromInt(travel);
    const spec = &m.about.params[0];
    const thumb = floor - @as(i32, @intFromFloat(@round(m.shareAt(0, m.heard(0)) * distance)));
    var buf: [20]u8 = undefined;
    g.rect(x - 8, y - 4, 6, travel + 8, style.back);
    g.rect(x - 6, thumb, 2, floor - thumb, ink);
    inline for (.{ 0, -3, -6, -12, -18, -24, -36, -48 }) |db| {
        const amplitude = comptime 100 * std.math.pow(f32, 10, @as(f32, db) / 20.0);
        const at = floor - @as(i32, @intFromFloat(@round(Module.fadeOf(spec, amplitude) * distance)));
        const color = if (db == 0) style.bright else style.dim;
        g.rect(x - 23, at, 5, 1, color);
        g.rect(x + 9, at, 5, 1, color);
        g.center(.small, x - 36, at, color, print(&buf, "{d}", .{db}), 0);
    }
    g.rect(x - 17, thumb - 7, 24, 15, style.bright);
    g.rect(x - 17, thumb - 1, 24, 3, style.deep);
    panel.dot(ui, c.s, m, 0, x + 12, y - 10);
    ui.hit(c.x, y - 10, c.w, travel + 20, .{ .fader = m.id });

    // Peak meter and fader share the same dB scale.
    const peak: f32 = @bitCast(m.level.load(.monotonic));
    const lit: i32 = @intFromFloat(@round(@min(1, Module.fadeOf(spec, @max(0, peak) * 100)) * distance));
    g.rect(x + 22, y, 10, travel, style.back);
    g.rect(x + 22, floor - lit, 10, lit, if (peak >= 1) style.red else style.teal);
    g.rect(x + 22, y - 6, 10, 3, if (peak >= 1) style.red else style.edge);
    const value = m.heard(0);
    g.center(.body, x, floor + 23, style.bright, if (value <= 0) "-inf dB" else print(&buf, "{d:.1} dB", .{@import("fx").dsp.decibels(value * 0.01)}), 0);
}

fn strip(ui: *Ui, s: *const Session, x: i32, w: i32, index: ?usize) void {
    const g = &ui.screen;
    const m = if (index) |i| s.strips.items[i].channel else s.out;
    const ink = if (index) |i| Ui.grid.colorAt(s, i) else style.teal;
    const chosen = index != null and ui.mix.selected == m.id;
    const c = Mix.Column{ .ui = ui, .s = s, .x = x + 6, .y = top, .w = w - 12 };
    var buf: [Label.room + 8]u8 = undefined;
    g.rect(x, top, w, g.h - top - bottom, style.panel);
    g.rect(x, top, w, 26, if (chosen) ink else Screen.mix(style.panel, ink, 1, 6));
    g.rect(x, top, w, 2, ink);
    const title = if (index) |i| s.title(i, &buf) else "MASTER";
    g.center(.small, x + @divTrunc(w, 2), top + 14, if (chosen) style.back else ink, style.fit(title, style.small(c.w)), 0);
    const foot = g.h - bottom - 27 - top;
    if (index != null) {
        ui.hit(x, top, w, 26, .{ .mix = .{ .inspect = m.id } });
        c.param(m, 1, 0, 32, c.w, "PAN", ink);
        for (Mix.routed(s, m), 0..) |connected, k| {
            const dy = 60 + @as(i32, @intCast(k)) * 25;
            if (connected) c.send(m, k, dy, c.w) else {
                g.text(.small, c.x + 5, top + dy + 5, style.off, print(&buf, "{c}   —", .{"ABCD"[k]}));
                g.rect(c.x, top + dy + 21, c.w, 1, style.edge);
            }
        }
        c.param(m, Strip.cue, 0, 164, c.w, "CUE 1", style.audio);
        c.param(m, Strip.cue + 1, 0, 189, c.w, "CUE 2", style.audio);
        const half = @divTrunc(c.w - 4, 2);
        c.toggle(m, 2, 0, foot, half, "MUTE", style.red);
        c.toggle(m, 3, half + 4, foot, half, "SOLO", style.cv);
    } else {
        g.text(.small, c.x + 5, top + 37, style.dim, "VCA MASTERS");
        for (0..4) |i| c.param(m, i + 1, 0, 60 + @as(i32, @intCast(i)) * 25, c.w, print(&buf, "VCA {d} dB", .{i + 1}), style.teal);
        const reading = ui.mix.reading;
        g.text(.small, c.x + 5, top + 169, style.dim, "TRUE PEAK");
        g.text(.small, c.x + 5, top + 192, if (reading.peak > -1) style.red else style.teal, print(&buf, "{d:.1} dBTP", .{reading.peak}));
        g.center(.small, x + @divTrunc(w, 2), top + foot + 10, ink, "MAIN OUT", 0);
    }
    fader(c, m, ink);
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    ui.count = 0;
    ui.window = null;
    if (!g.ensure()) return;
    g.rect(0, 0, g.w, g.h, style.back);
    const bank = Bank.layout(ui, s);
    ui.mix.scroll = std.math.clamp(ui.mix.scroll, 0, bank.end);
    header(ui, s, bank);
    // Keep the inspector on the same channel when the editor changes focus.
    const selected = for (s.strips.items, 0..) |*track, i| {
        if (track.under == 0 and track.channel.id == ui.mix.selected) break i;
    } else Session.Groups.awake(s, s.open.strip);
    ui.mix.selected = s.strips.items[selected].channel.id;
    ui.within(.{ .x = 8, .y = top, .w = bank.w, .h = g.h - top - bottom });
    var x = 8 - ui.mix.scroll;
    for (s.strips.items, 0..) |*track, i| {
        if (track.under != 0) continue;
        if (x >= 8 + bank.w) break;
        if (x + bank.step > 8) strip(ui, s, x, bank.step - 4, i);
        x += bank.step;
    }
    ui.whole();
    strip(ui, s, g.w - rail - master - 8, master - 4, null);

    const step = @min(214, @divTrunc(g.h - top - bottom, 3));
    var c = Mix.Column{ .ui = ui, .s = s, .x = g.w - rail + 10, .y = top + 4, .w = rail - 20 };
    g.rect(g.w - rail, top, rail - 4, 3 * step, style.panel);
    Mix.channel(c, s, selected);
    c.y += step;
    g.rect(c.x, c.y - 7, c.w, 1, style.edge);
    g.text(.small, c.x, c.y + 3, style.teal, "MASTER");
    Mix.meters(c);
    c.y += step;
    g.rect(c.x, c.y - 7, c.w, 1, style.edge);
    g.text(.small, c.x, c.y + 3, style.audio, "CONTROL ROOM");
    Mix.control(c, s);
}

fn valid(s: *const Session, k: Ui.Setting) bool {
    const m = s.patch.find(k.id) orelse return false;
    return (m.kind == .channel or m == s.out) and k.index < m.about.params.len;
}

pub fn down(ui: *Ui, s: *Session, x: i32, y: i32, clicks: usize) void {
    resign(ui, s);
    const h = ui.over(x, y) orelse return;
    // A project edit in another window can retire a strip between frames.
    // Only the desk's controls can be dispatched through the editor handlers.
    switch (h.action) {
        .knob => |k| if (!valid(s, k)) return,
        .choice => |v| if (!valid(s, v.setting)) return,
        .fader => |id| if (!valid(s, .{ .id = id, .index = 0 })) return,
        .next_mode => |i| if (i >= s.strips.items.len or s.strips.items[i].channel.id != ui.mix.selected) return,
        .mix => |p| {
            ui.status = "";
            const talk = &s.engine.room.talk;
            const start = p == .talk and !talk.load(.acquire);
            Mix.press(ui, s, p, x, y, clicks > 1);
            ui.mix.talking = start and talk.load(.acquire);
            ui.mix.editing = p == .keep;
            return;
        },
        else => return,
    }
    ui.down(s, x, y, clicks);
    if (h.action == .fader and ui.drag == .knob) ui.drag.knob.way = @floatFromInt(h.at.h - 20);
    ui.mix.editing = true;
}

pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    if (ui.drag == .knob) ui.move(s, x, y);
}

pub fn wheel(ui: *Ui, s: *Session, x: i32, y: i32, dx: i32, dy: i32) void {
    const bank = Bank.layout(ui, s);
    if (x < 0 or x >= bank.w + 8 or y < 0 or y >= ui.screen.h or ui.drag != .none) return;
    const by = if (@abs(dx) > @abs(dy)) dx else dy;
    ui.mix.scroll = std.math.clamp(ui.mix.scroll +| by, 0, bank.end);
}

pub fn up(ui: *Ui, s: *Session, _: i32, _: i32) void {
    resign(ui, s);
}

/// Finish a gesture on mouse-up, focus loss or close. Ui.mark also changes
/// editor focus and timeline selection, neither of which belongs to this desk.
pub fn resign(ui: *Ui, s: *Session) void {
    if (ui.mix.talking) s.engine.room.talk.store(false, .release);
    ui.mix.talking = false;
    if (ui.drag == .knob and ui.drag.knob.held) switch (ui.drag.knob.what) {
        .fader => |id| Session.Hands.leave(s, .{ .id = id, .index = 0 }),
        .setting => |k| Session.Hands.leave(s, Ui.knobOf(k)),
        else => {},
    };
    ui.drag = .none;
    if (ui.mix.editing and !s.hands.writing() and !s.trail.on()) s.history.mark(s) catch |e| ui.say(e);
    ui.mix.editing = false;
}

const Test = @import("tests.zig").Test;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const alloc = std.testing.allocator;

fn target(ui: *Ui, s: *const Session, action: Ui.Action) ![2]i32 {
    draw(ui, s);
    for (ui.hits[0..ui.count]) |h| if (std.meta.eql(h.action, action)) {
        const x = h.at.x + @divTrunc(h.at.w, 2);
        const y = h.at.y + @divTrunc(h.at.h, 2);
        if (std.meta.eql(ui.over(x, y).?.action, action)) return .{ x, y };
    };
    return error.MissingControl;
}

fn click(ui: *Ui, s: *Session, action: Ui.Action) !void {
    const x, const y = try target(ui, s, action);
    down(ui, s, x, y, 1);
    up(ui, s, x, y);
}

test "detached mixer keeps independent selection, a full fader gesture and editor undo" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = try alloc.create(Ui);
    ui.* = .{ .view_locked = true };
    defer {
        ui.screen.deinit();
        alloc.destroy(ui);
    }
    ui.screen.resize(1000, 640);
    const second = try s.addTrack(.audio);
    Session.Timeline.choose(s, second);
    t.ui.view = .timeline;
    const m = s.strips.items[0].channel;
    const before = m.get(0);
    try s.history.mark(s);
    try click(ui, s, .{ .mix = .{ .inspect = m.id } });
    try equal(m.id, ui.mix.selected);
    _ = try target(ui, s, .{ .knob = .{ .id = m.id, .index = Strip.trim } });
    const x, const y = try target(ui, s, .{ .fader = m.id });
    down(ui, s, x, y, 1);
    const travel = ui.drag.knob.way;
    try expect(travel > 250);
    move(ui, s, x + 40, y);
    try equal(before, m.get(0));
    move(ui, s, x, y + @as(i32, @intFromFloat(travel)));
    try equal(0, m.get(0));
    try equal(1, s.hands.held.items.len);
    resign(ui, s);
    try equal(0, s.hands.held.items.len);
    try expect(ui.drag == .none and t.ui.drag == .none);
    try expect(s.time.front and t.ui.view == .timeline);
    try equal(second, s.open.strip);
    try expect(try s.history.undo(s));
    try equal(before, s.strips.items[0].channel.get(0));
}

test "detached mixer pages independently and pins the master while strips are added or removed" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(1000, 640);
    for (0..11) |_| _ = try s.addTrack(.audio);
    const first = s.strips.items[0].channel.id;
    const last = s.strip().channel.id;
    const pinned = try target(ui, s, .{ .fader = s.out.id });
    _ = try target(ui, s, .{ .fader = first });
    try std.testing.expectError(error.MissingControl, target(ui, s, .{ .fader = last }));
    const bank = Bank.layout(ui, s);
    try click(ui, s, .{ .mix = .{ .scroll = bank.w } });
    try equal(bank.w, ui.mix.scroll);
    try equal(pinned, try target(ui, s, .{ .fader = s.out.id }));
    wheel(ui, s, 30, 80, 0, std.math.maxInt(i32));
    try equal(Bank.layout(ui, s).end, ui.mix.scroll);
    try equal(pinned, try target(ui, s, .{ .fader = s.out.id }));
    try std.testing.expectError(error.MissingControl, target(ui, s, .{ .fader = first }));
    try click(ui, s, .{ .mix = .{ .inspect = last } });
    const i = s.open.strip;
    const x, const y = try target(ui, s, .{ .next_mode = i });
    try s.removeStrip(i);
    down(ui, s, x, y, 1);
    up(ui, s, x, y);
    ui.screen.resize(2200, 900);
    draw(ui, s);
    try equal(0, ui.mix.scroll);
    try equal(s.strip().channel.id, ui.mix.selected);
    for (ui.hits[0..ui.count]) |h| {
        try expect(h.at.x >= 0 and h.at.x + h.at.w <= ui.screen.w);
        try expect(h.at.y >= 0 and h.at.y + h.at.h <= ui.screen.h);
    }
}

test "detached mixer exposes only routed sends, preview controls and momentary talkback" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    const m = s.strip().channel;
    const send = Ui.Action{ .knob = .{ .id = m.id, .index = Module.first_send } };
    try std.testing.expectError(error.MissingControl, target(ui, s, send));
    _ = try s.addTrack(.back);
    const x, const y = try target(ui, s, send);
    down(ui, s, x, y, 1);
    move(ui, s, x, y - 90);
    up(ui, s, x, y);
    try equal(50, m.get(Module.first_send));
    try click(ui, s, .{ .choice = .{ .setting = .{ .id = m.id, .index = Strip.pre }, .by = 1 } });
    try equal(1, m.get(Strip.pre));
    try click(ui, s, .{ .mix = .preview });
    try expect(s.mix.preview);
    try click(ui, s, .{ .choice = .{ .setting = .{ .id = m.id, .index = 2 }, .by = 1 } });
    try equal(1, m.nearest(2));
    try click(ui, s, .{ .mix = .cancel });
    try equal(0, m.nearest(2));

    const Interface = @import("../interface.zig");
    const Audio = @import("../audio.zig");
    var device = Interface{ .audio = try Audio.create(alloc, 48000), .now = .{ .id = 1, .outs = 4 } };
    defer device.audio.destroy(alloc);
    ui.interface = &device;
    defer ui.interface = null;
    try click(ui, s, .{ .mix = .{ .pair = 0 } });
    const tx, const ty = try target(ui, s, .{ .mix = .talk });
    down(ui, s, tx, ty, 1);
    try expect(s.engine.room.talk.load(.acquire));
    resign(ui, s);
    try expect(!s.engine.room.talk.load(.acquire));
    // Losing focus must not release a microphone opened elsewhere.
    s.engine.room.talk.store(true, .release);
    try click(ui, s, .{ .mix = .talk });
    try expect(s.engine.room.talk.load(.acquire));
    s.engine.room.talk.store(false, .release);
}
