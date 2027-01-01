//! The detached mixer has its own hit list, scroll position and inspector.
//! The editor owns the session, transport, analysis mailbox and all jobs.
const std = @import("std");
const Ui = @import("../ui.zig");
const Mix = Ui.Mix;
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Strip = Module.Strip;
const Desk = @import("desk.zig");
const Bank = Desk.Bank;
pub const draw = Desk.draw;

fn valid(s: *const Session, k: Ui.Setting) bool {
    const m = s.patch.find(k.id) orelse return false;
    return (m.kind == .channel or m == s.out or Mix.Hardware.owns(s, m)) and k.index < m.about.params.len;
}

pub fn down(ui: *Ui, s: *Session, x: i32, y: i32, clicks: usize) void {
    resign(ui, s);
    const h = ui.over(x, y) orelse return;
    // A project edit in another window can retire a strip between frames.
    // Only the desk's controls can be dispatched through the editor handlers.
    switch (h.action) {
        .stick => |dot| {
            const m = s.patch.find(dot.id) orelse return;
            if (m.kind != .channel or std.mem.findScalar(usize, &Strip.eq_hz, dot.first) == null or m.nearest(Strip.eq_on) == 0) return;
            ui.mix.selected = m.id;
            ui.mix.page = .tone;
        },
        .knob => |k| {
            if (!valid(s, k)) return;
            if (s.patch.find(k.id)) |m| if (m.kind == .channel and m.id != ui.mix.selected) {
                ui.mix.selected = m.id;
                ui.mix.page = .tone;
            };
        },
        .choice => |v| {
            if (!valid(s, v.setting)) return;
            if (s.patch.find(v.setting.id)) |m| if (m.kind == .channel and m.id != ui.mix.selected) {
                ui.mix.selected = m.id;
                ui.mix.page = .tone;
            };
        },
        .fader => |id| {
            if (!valid(s, .{ .id = id, .index = 0 })) return;
            if (s.patch.find(id)) |m| if (m.kind == .channel) {
                ui.mix.selected = m.id;
                ui.mix.page = .tone;
            };
        },
        .next_mode => |i| if (i >= s.strips.items.len or s.strips.items[i].channel.id != ui.mix.selected) return,
        // The skin belongs to all windows, so the first one changes it.
        .look => {
            ui.wants = .{ .look = h.action.look };
            return;
        },
        .mix => |p| {
            ui.status = "";
            const talk = &s.engine.room.talk;
            const start = p == .talk and !talk.load(.acquire);
            Mix.press(ui, s, p, x, y, clicks > 1);
            ui.mix.talking = start and talk.load(.acquire);
            ui.mix.editing = p == .keep or p == .model or (p == .stack and p.stack.edits());
            return;
        },
        else => return,
    }
    ui.down(s, x, y, clicks);
    if (h.action == .fader and ui.drag == .knob) ui.drag.knob.way = @floatFromInt(h.at.h - Desk.cap_height);
    ui.mix.editing = true;
}

pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    if (ui.drag == .knob or ui.drag == .stick) ui.move(s, x, y);
}

pub fn wheel(ui: *Ui, s: *Session, x: i32, y: i32, dx: i32, dy: i32) void {
    const bank = Bank.layout(ui, s);
    if (ui.drag != .none or ui.mix.picker != null) return;
    if (@abs(dy) >= @abs(dx) and dy != 0 and Desk.scrollInserts(ui, s, x, y, dy)) return;
    if (x < 0 or x >= bank.w + 8 or y < 0 or y >= ui.screen.h) return;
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
    if (ui.drag == .stick) @import("stick.zig").leave(s, &ui.drag.stick);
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
    const bounds = ui.over(x, y).?.at;
    down(ui, s, x, y, 1);
    const travel = ui.drag.knob.way;
    try expect(travel > 250);
    try equal(bounds.h - Desk.cap_height, @as(i32, @intFromFloat(travel)));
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

test "detached mixer pages sends through P without moving faders or changing earlier taps" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(1000, 640);
    const m = s.strip().channel;
    for (0..Module.sends) |_| _ = try s.addTrack(.back);
    const fader = try target(ui, s, .{ .fader = m.id });
    const send = Ui.Action{ .knob = .{ .id = m.id, .index = Strip.sendIndex(15) } };
    try std.testing.expectError(error.MissingControl, target(ui, s, send));
    for (1..Mix.send_ranges.len) |bank| try click(ui, s, .{ .mix = .{ .send_bank = bank } });
    try equal(fader, try target(ui, s, .{ .fader = m.id }));
    const x, const y = try target(ui, s, send);
    down(ui, s, x, y, 1);
    move(ui, s, x, y - 90);
    up(ui, s, x, y);
    try click(ui, s, .{ .choice = .{ .setting = .{ .id = m.id, .index = Strip.tapIndex(15) }, .by = 1 } });
    try equal(50, m.get(Strip.sendIndex(15)));
    try equal(1, m.get(Strip.tapIndex(15)));
    try equal(0, m.get(Module.first_send));
    try equal(0, m.get(Strip.pre));
    for (s.patch.cables.items) |*c| if (c.from == m.id and c.output == 16) {
        c.muted = true;
    };
    try std.testing.expectError(error.MissingControl, target(ui, s, send));
    try click(ui, s, .{ .mix = .{ .send_bank = 0 } });
    _ = try target(ui, s, .{ .knob = .{ .id = m.id, .index = Module.first_send } });
}

test "detached mixer fader preamp dropdown selects physical models and updates sidebar inspector" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(1200, 720);
    const second = try s.addTrack(.audio);
    const first_ch = s.strips.items[0].channel;
    const second_ch = s.strips.items[second].channel;

    // Switch sidebar away from tone first, then click the preamp box beneath channel 0's fader.
    ui.mix.selected = second_ch.id;
    ui.mix.page = .channel;
    draw(ui, s);
    var fader_bottom: i32 = 0;
    for (ui.hits[0..ui.count]) |h| if (std.meta.eql(h.action, Ui.Action{ .fader = first_ch.id })) {
        fader_bottom = h.at.y + h.at.h;
    };
    try expect(fader_bottom > 0);
    var box: ?[2]i32 = null;
    for (ui.hits[0..ui.count]) |h| if (std.meta.eql(h.action, Ui.Action{ .mix = .{ .models = first_ch.id } }) and h.at.y >= fader_bottom) {
        box = .{ h.at.x + @divTrunc(h.at.w, 2), h.at.y + @divTrunc(h.at.h, 2) };
    };
    const bx, const by = box orelse return error.MissingControl;
    down(ui, s, bx, by, 1);
    up(ui, s, bx, by);
    try expect(ui.mix.picker != null);
    try equal(first_ch.id, ui.mix.selected);
    try equal(Mix.Page.tone, ui.mix.page);

    // Choose each of the four new physically modelled preamps from the dropdown.
    try click(ui, s, .{ .mix = .{ .model = 10 } });
    try equal(@as(i32, 10), first_ch.get(Strip.preamp));
    for ([_]u8{ 11, 12, 13 }) |choice_idx| {
        try click(ui, s, .{ .mix = .{ .models = first_ch.id } });
        try click(ui, s, .{ .mix = .{ .model = choice_idx } });
        try equal(@as(i32, choice_idx), first_ch.get(Strip.preamp));
    }

    // Clicking the second channel's fader switches the sidebar inspector to its Preamp & EQ view.
    ui.mix.page = .channel;
    const fx_x, const fx_y = try target(ui, s, .{ .fader = second_ch.id });
    down(ui, s, fx_x, fx_y, 1);
    up(ui, s, fx_x, fx_y);
    try equal(second_ch.id, ui.mix.selected);
    try equal(Mix.Page.tone, ui.mix.page);
}

test "detached mixer opens from the transport and MIX tab without changing project focus" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(1000, 640);
    try t.click(.{ .mix = .window });
    try equal(.mixer, ui.wants.?.menu.window.?);
    ui.wants = null;
    try t.click(.{ .tab = .mix });
    const before = s.open;
    var actions: usize = 0;
    ui.draw(s);
    for (ui.hits[0..ui.count]) |h| {
        if (h.action != .mix or h.action.mix != .window) continue;
        actions += 1;
        const x = h.at.x + @divTrunc(h.at.w, 2);
        const y = h.at.y + @divTrunc(h.at.h, 2);
        ui.down(s, x, y, 1);
        ui.up(s, x, y);
        try equal(.mixer, ui.wants.?.menu.window.?);
        ui.wants = null;
    }
    try equal(2, actions);
    try equal(before, s.open);
    ui.view_locked = true;
    try t.click(.{ .mix = .window });
    try expect(ui.wants == null);
}

test "detached mixer tone on the selected channel uses preview, reset, undo and live control addresses" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    const first = s.strip().channel;
    const second = try s.addTrack(.audio);
    const m = s.strips.items[second].channel;
    ui.screen.resize(1000, 640);
    try click(ui, s, .{ .mix = .{ .inspect = m.id } });
    try click(ui, s, .{ .mix = .preview });
    try click(ui, s, .{ .choice = .{ .setting = .{ .id = m.id, .index = Strip.preamp }, .by = 1 } });
    try equal(1, m.nearest(Strip.preamp));
    try equal(0, m.get(Strip.preamp));
    try click(ui, s, .{ .mix = .keep });
    try equal(1, m.get(Strip.preamp));
    try equal(0, first.get(Strip.preamp));
    const gain = Ui.Action{ .knob = .{ .id = m.id, .index = Strip.eq_gain[1] } };
    const x, const y = try target(ui, s, gain);
    down(ui, s, x, y, 1);
    move(ui, s, x, y - 36);
    up(ui, s, x, y);
    try equal(60, m.get(Strip.eq_gain[1]));
    try equal(0, first.get(Strip.eq_gain[1]));
    down(ui, s, x, y, 2);
    up(ui, s, x, y);
    try equal(0, m.get(Strip.eq_gain[1]));
    try expect(try s.history.undo(s));
    try equal(60, s.strips.items[second].channel.get(Strip.eq_gain[1]));
    const id = s.strips.items[second].channel.id;
    for ([_][2]i32{ .{ 1000, 640 }, .{ 1350, 720 }, .{ 1568, 900 }, .{ 2560, 1440 } }) |size| {
        ui.screen.resize(size[0], size[1]);
        try click(ui, s, .{ .mix = .{ .page = .tone } });
        for (Strip.desk_start..Strip.vintage_start) |i| {
            const k = Ui.Setting{ .id = id, .index = i };
            _ = try target(ui, s, if (Strip.params[i].labels == null) .{ .knob = k } else .{ .choice = .{ .setting = k, .by = 1 } });
        }
        _ = try target(ui, s, .{ .mix = .{ .equalizers = id } });
        // An old model has a place for its own settings, and a row for all it has.
        const channel = s.strips.items[second].channel;
        for (1..Strip.params[Strip.eq_model].labels.?.len) |model| {
            channel.set(Strip.eq_model, @intCast(model));
            draw(ui, s);
            const v = Strip.Vintage.of(channel).?;
            _ = try target(ui, s, .{ .choice = .{ .setting = .{ .id = id, .index = Strip.eq_amp }, .by = 1 } });
            _ = try target(ui, s, .{ .knob = .{ .id = id, .index = Strip.eq_drive } });
            for (v.panel.bands, Strip.eq_gain) |b, gain_index| if (b.kind != .off) {
                _ = try target(ui, s, .{ .knob = .{ .id = id, .index = gain_index } });
            };
            if (v.model == .clay_m5) _ = try target(ui, s, .{ .knob = .{ .id = id, .index = Strip.dip_hz } });
        }
        channel.set(Strip.eq_model, 0);
        try click(ui, s, .{ .mix = .{ .page = .channel } });
        _ = try target(ui, s, .{ .knob = .{ .id = id, .index = Strip.cue } });
        try click(ui, s, .{ .mix = .{ .page = .meters } });
        _ = try target(ui, s, .{ .mix = .reset });
    }
}

test "detached mixer scrolls serial effects within a channel and master and reveals an insert" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(1000, 640);
    for (0..8) |_| _ = try s.addTrack(.audio);
    for ([_]usize{ 0, s.strips.items.len }) |i| {
        const id = s.goal(i).id;
        for (0..4) |_| _ = try s.load(i, .{ .kind = .eq3 }, null);
        var buf: [Session.longest]u32 = undefined;
        const list = s.chain(i, &buf);
        try expect(list.len >= 4);
        const item = Ui.Action{ .mix = .{ .insert = list[0] } };
        const last = Ui.Action{ .mix = .{ .insert = list[list.len - 1] } };
        const x, const y = try target(ui, s, item);
        try std.testing.expectError(error.MissingControl, target(ui, s, last));
        wheel(ui, s, x, y, 0, 12);
        try equal(0, ui.mix.scroll);
        try equal(1, ui.mix.racks[i].first);
        for (1..list.len - 2) |_| try click(ui, s, .{ .mix = .{ .step = .{ .id = id, .by = 1 } } });
        try click(ui, s, last);
        try equal(list[list.len - 1], ui.asked.?);
        ui.asked = null;
        try std.testing.expectError(error.MissingControl, target(ui, s, item));
    }
    ui.screen.resize(1920, 1080);
    draw(ui, s);
    try equal(0, ui.mix.racks[0].first);
}

test "detached mixer picks any preamp and drags frequency and gain as a single undo step" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(1000, 640);
    const m = s.strip().channel;
    const pick = Ui.Action{ .mix = .{ .models = m.id } };
    try click(ui, s, pick);
    try expect(ui.mix.picker != null);
    try click(ui, s, .{ .mix = .{ .model = 9 } });
    try expect(ui.mix.picker == null);
    try equal(9, m.get(Strip.preamp));
    try click(ui, s, pick);
    draw(ui, s);
    down(ui, s, 5, 5, 1);
    up(ui, s, 5, 5);
    try expect(ui.mix.picker == null);
    try equal(9, m.get(Strip.preamp));
    // The equalizers have a list of their own.
    try click(ui, s, .{ .mix = .{ .equalizers = m.id } });
    try click(ui, s, .{ .mix = .{ .model = 9 } });
    try equal(9, m.get(Strip.eq_model));
    try equal(9, m.get(Strip.preamp));
    try click(ui, s, .{ .mix = .{ .equalizers = m.id } });
    try click(ui, s, .{ .mix = .{ .model = 0 } });
    try equal(0, m.get(Strip.eq_model));
    draw(ui, s);
    const hz = Strip.eq_hz[1];
    const gain = Strip.eq_gain[1];
    const dot = for (ui.hits[0..ui.count]) |h| {
        if (h.action == .stick and h.action.stick.id == m.id and h.action.stick.first == hz) break h.action;
    } else return error.MissingControl;
    const x, const y = try target(ui, s, dot);
    const before = m.get(hz);
    const undo = s.history.now;
    down(ui, s, x, y, 1);
    move(ui, s, x + 25, y - 8);
    try expect(m.get(hz) > before and m.get(gain) > 0);
    try equal(2, s.hands.held.items.len);
    resign(ui, s);
    try equal(0, s.hands.held.items.len);
    try equal(undo + 1, s.history.now);
    try expect(try s.history.undo(s));
    try equal(before, s.strip().channel.get(hz));
    try equal(0, s.strip().channel.get(gain));
}

test "detached mixer selects rack branches and hosted plug-ins, leaving muted send cables dark" {
    const fake = @import("../../rack/plugin/fake.zig");
    try fake.reset();
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(1600, 960);
    _ = try s.addTrack(.back);
    const channel = s.strips.items[0].channel;
    const instrument = try s.load(0, .{ .plugin = &fake.entry(.clap, .instrument) }, null);
    const fx = try s.load(0, .{ .plugin = &fake.entry(.vst3, .effect) }, null);
    const branch = try s.loose(0, .{ .kind = .filter_bank }, 2);
    for ([_]*Module{ instrument, branch, fx }) |m| {
        try click(ui, s, .{ .mix = .{ .insert = m.id } });
        try equal(m.id, ui.asked.?);
        ui.asked = null;
    }
    const send = Ui.Action{ .knob = .{ .id = channel.id, .index = Module.first_send } };
    _ = try target(ui, s, send);
    for (s.patch.cables.items) |*c| if (c.from == channel.id and c.output == 1) {
        c.muted = true;
    };
    try std.testing.expectError(error.MissingControl, target(ui, s, send));
}

test "mix report stays opt-in, waits for loudness data and requests the save dialog" {
    _ = @import("../mix_report.zig");
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    ui.screen.resize(1000, 640);
    try click(ui, t.s, .{ .mix = .{ .page = .meters } });
    try click(ui, t.s, .{ .mix = .report });
    try expect(ui.wants == null and ui.status.len > 0);
    ui.mix.reading.integrated = -16;
    try click(ui, t.s, .{ .mix = .report });
    try expect(ui.wants.? == .mix_report);
}

const Stack = @import("../hardware_stack.zig");

fn stackHit(id: u32, what: @FieldType(Mix.Hardware.Press, "what"), arg: i16) Ui.Action {
    return .{ .mix = .{ .stack = .{ .id = id, .what = what, .arg = arg } } };
}

test "hardware stack opens from the MIDI grid, picks independent MIDI and the highest pair and mono input" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.screen.resize(1000, 640);
    const owner = s.strip().module.id;
    const arrow = stackHit(owner, .grid, 0);
    ui.view_locked = true;
    try t.click(arrow);
    try expect(ui.mix.page != .stack);
    ui.view_locked = false;
    try t.click(arrow);
    try expect(ui.low and ui.tab == .mix and ui.mix.page == .stack);
    const before = s.history.now;
    s.headroom.full = true;
    try t.click(stackHit(owner, .add, 0));
    try expect(Stack.layers(s, 0)[0] == null and ui.status.len > 0);
    s.headroom.full = false;
    for (0..3) |k| try t.click(stackHit(owner, .add, @intCast(k)));
    try equal(before + 3, s.history.now);
    try equal(1, s.strips.items.len);
    const layers = Stack.layers(s, 0);
    const m = layers[1].?;
    const id = m.id;
    try t.click(stackHit(id, .output, 0));
    try t.gone(stackHit(id, .choose, 0));
    s.goals[3] = .from("Studio MIDI");
    try t.click(stackHit(id, .choose, 0));
    try std.testing.expectEqualStrings("Studio MIDI", m.state.pigeon.name.text());
    try t.click(stackHit(id, .channel, 0));
    try t.click(stackHit(id, .choose, 15));
    try equal(15, m.get(0));
    try equal(0, layers[0].?.get(0));
    try equal(0, layers[2].?.state.pigeon.name.len);
    const pair = Module.wayFor(254, 255);
    try t.click(stackHit(id, .input, 0));
    try t.click(stackHit(id, .page, -1));
    try t.click(stackHit(id, .choose, @intCast(pair + 1)));
    try equal(pair, Module.Pigeon.way(m).?);
    const mono = Module.wayFor(255, 255);
    try t.click(stackHit(id, .input, 0));
    try t.click(stackHit(id, .mode, 0));
    try t.click(stackHit(id, .page, 1));
    try t.click(stackHit(id, .choose, @intCast(mono + 1)));
    try equal(mono, Module.Pigeon.way(m).?);
    try t.click(stackHit(id, .remove, 0));
    try expect(Stack.layers(s, 0)[1] == null and Stack.layers(s, 0)[2] != null);
    try expect(try s.history.undo(s));
    try equal(mono, Module.Pigeon.way(Stack.layers(s, 0)[1].?).?);
    try t.click(arrow);
    try expect(ui.mix.page == .channel);
}

test "hardware stack mixes in the detached desk without moving the selected track or hitting retired devices" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.screen.resize(1000, 640);
    const owner = s.strip().module.id;
    const second = try s.addTrack(.audio);
    const audio = s.strip().module.id;
    try s.history.mark(s);
    try std.testing.expectError(error.MissingControl, target(ui, s, stackHit(audio, .desk, 0)));
    try click(ui, s, stackHit(owner, .desk, 0));
    try equal(second, s.open.strip);
    try equal(.stack, ui.mix.page);
    try click(ui, s, stackHit(owner, .add, 2));
    const id = Stack.layers(s, 0)[2].?.id;
    const mute = Ui.Action{ .choice = .{ .setting = .{ .id = id, .index = 7 }, .by = 1 } };
    try click(ui, s, mute);
    try equal(1, s.patch.find(id).?.get(7));
    const undo = s.history.now;
    const x, const y = try target(ui, s, .{ .knob = .{ .id = id, .index = 6 } });
    down(ui, s, x, y, 1);
    move(ui, s, x, y - 45);
    up(ui, s, x, y - 45);
    try equal(50, s.patch.find(id).?.get(6));
    try equal(undo + 1, s.history.now);
    try expect(try s.history.undo(s));
    try equal(0, Stack.layers(s, 0)[2].?.get(6));
    try equal(1, Stack.layers(s, 0)[2].?.get(7));
    try click(ui, s, stackHit(id, .input, 0));
    const a, const b = try target(ui, s, stackHit(id, .choose, 1));
    try Stack.remove(s, 0, 2);
    down(ui, s, a, b, 1);
    up(ui, s, a, b);
    try equal(second, s.open.strip);
    try expect(Stack.layers(s, 0)[2] == null);
    try click(ui, s, .{ .mix = .{ .inspect = s.strip().channel.id } });
    draw(ui, s);
    try equal(.tone, ui.mix.page);
}
