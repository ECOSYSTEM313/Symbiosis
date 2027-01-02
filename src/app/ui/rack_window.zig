//! One view onto the live patch. It owns its viewport and gestures only.
//! Project replacement invalidates every deferred module address.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const menus = @import("../menus.zig");
const style = @import("style.zig");

pub const native = @import("builtin").os.tag == .macos;
pub const Press = enum { open, home, previous, next };
detached: bool = false,
pending: ?u32 = null,
editing: bool = false,
shown: Shown = .{},

// Some hits only identify a step or an operation. Bind them to the clip
// or pad the musician saw, even when the next frame has identical buttons.
const Shown = struct {
    spot: Session.Spot = .{ .strip = 0, .scene = 0 },
    clip: ?u32 = null,
    kit: u32 = 0,
    pad: u8 = 0,

    fn matches(old: Shown, now: Shown, action: Ui.Action) bool {
        if (old.kit != now.kit) return false;
        if (action == .new_clip or (action == .canyon and (action.canyon == .cell or action.canyon == .commit_drums))) {
            return old.clip == now.clip and std.meta.eql(old.spot, now.spot);
        }
        if ((action == .drum_rack and (action.drum_rack == .chain or action.drum_rack == .bank)) or
            (action == .canyon and action.canyon == .fx_move)) return old.pad == now.pad;
        return true;
    }
};

/// Route KIT RACK to the receiving Ui, including when it already has focus.
pub fn show(ui: *Ui, s: *Session, id: u32) void {
    if (ui.navigationBlocked() or s.patch.find(id) == null) return;
    if (ui.rack_window.detached or !native) {
        if (ui.view != .rack) ui.visit(s, .rack);
        return focus(ui, s, id);
    }
    if (ui.wants != null) return;
    ui.rack_window.pending = id;
    ui.wants = .{ .menu = &menus.rack_window };
}

pub fn focus(ui: *Ui, s: *Session, id: u32) void {
    const m = s.patch.find(id) orelse return;
    ui.knob_keys = .{};
    if (m.kind == .drums) return @import("drum_rack.zig").focus(ui, s, id);
    ui.focus = .{ .device = id };
    const wardrobe = ui.look.wardrobe;
    if (ui.rack_window.detached) ui.look.wardrobe = null;
    defer ui.look.wardrobe = wardrobe;
    if (ui.rack_mode != .panels) Ui.rack.mode(ui, s, .panels, true);
    Ui.rack.reveal(ui, s, id);
}

pub fn press(ui: *Ui, s: *Session, action: Press) void {
    if (ui.navigationBlocked()) return;
    switch (action) {
        .open => if (native and !ui.rack_window.detached and ui.wants == null) {
            ui.rack_window.pending = null;
            ui.wants = .{ .menu = &menus.rack_window };
        },
        .home => {
            ui.drum_rack = .{};
            ui.focus = .clip;
            Ui.rack.home(ui, s);
        },
        .previous, .next => {
            const places = s.places.items;
            if (places.len == 0) return;
            const back = action == .previous;
            const i = for (places, 0..) |p, j| {
                if (ui.focus == .device and ui.focus.device == p.id) break j;
            } else if (back) @as(usize, 0) else places.len - 1;
            const next = if (back) (i + places.len - 1) % places.len else (i + 1) % places.len;
            ui.focus = .{ .device = places[next].id };
            ui.drum_rack = .{};
            Ui.rack.reveal(ui, s, places[next].id);
        },
    }
}

pub fn reset(ui: *Ui, owner: *const Ui) void {
    ui.rack_window = .{ .detached = true };
    ui.knob_keys = .{};
    ui.drum_rack = .{};
    ui.view = .rack;
    ui.side = false;
    ui.low = false;
    ui.focus = .clip;
    ui.rack_mode = owner.rack_mode;
    ui.faceplates = owner.faceplates;
    ui.rack_zoom = owner.rack_zoom;
    ui.rack_factor = owner.rack_factor;
    ui.rack_flips = .empty;
    ui.rack_remainder = .{ 0, 0 };
    ui.scroll_x = 0;
    ui.scroll_y = 0;
    ui.cables = .{};
    ui.bundles.deinit();
    ui.bundles = .{};
    ui.canyon = .{};
    ui.typing = .none;
    ui.auto = .{};
    ui.drag = .none;
    ui.box_count = 0;
    ui.count = 0;
    ui.status = "";
    ui.session_generation = owner.session_generation;
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    ui.count = 0;
    if (!g.ensure()) return;
    ui.whole();
    ui.look.begin(g);
    ui.beats = (s.engine.where() orelse 0) / 960;
    if (ui.focus == .device and s.patch.find(ui.focus.device) == null) ui.focus = .clip;
    Ui.Bundles.settle(ui, s);
    g.rect(0, 0, g.w, g.h, style.back);
    Ui.rack.draw(ui, s);
    const kit = if (ui.drum_rack.kit != 0) s.patch.find(ui.drum_rack.kit) else null;
    ui.rack_window.shown = .{
        .spot = s.open,
        .clip = if (s.slot()) |slot| slot.clip.id else null,
        .kit = if (kit) |m| m.id else 0,
        .pad = if (kit) |m| m.chosen else 0,
    };
    if (Ui.Cables.active(ui)) Ui.Cables.draw(ui, s);
    const ink: u32 = if (ui.view_locked) style.off else style.teal;
    g.text(.value, 12, 12, style.bright, if (ui.view_locked) "RACK LOCKED" else "RACK");
    ui.button(126, 9, 62, "HOME", ink, false, .{ .rack_window = .home });
    ui.button(196, 9, 36, "←", ink, false, .{ .rack_window = .previous });
    ui.button(236, 9, 36, "→", ink, false, .{ .rack_window = .next });
    const name = if (ui.focus == .device) s.patch.find(ui.focus.device).?.title() else "All devices";
    g.text(.body, 286, 15, style.bright, style.fit(name, style.body(g.w - 570)));
    g.text(.small, g.w - 265, 16, style.dim, "Space plays or stops the project.");
    const foot = ui.areas().foot;
    g.rect(0, foot.y, foot.w, foot.h, style.panel);
    const hint = if (ui.knob_keys.target != null)
        "Up / Down adjusts the knob. Shift changes ten steps. Type a value and press Return. Esc cancels."
    else
        "Drag a panel header to move it. Drag across empty space to pan. Connect jacks or drag CV to a knob.";
    g.text(.small, 12, foot.y + 4, if (ui.status.len > 0) style.bright else style.dim, style.fit(if (ui.status.len > 0) ui.status else hint, style.small(foot.w - 24)));
    Ui.KnobKeys.draw(ui, s);
}

pub fn down(ui: *Ui, s: *Session, x: i32, y: i32, clicks: usize) void {
    if (ui.drag != .none or ui.rack_window.editing) resign(ui, s);
    ui.knob_keys = .{};
    ui.status = "";
    const expected = (ui.over(x, y) orelse return).action;
    const shown = ui.rack_window.shown;
    // The main editor may have removed a device or rebuilt its ports between frames.
    draw(ui, s);
    const action = (ui.over(x, y) orelse return).action;
    if (!std.meta.eql(expected, action) or !shown.matches(ui.rack_window.shown, action)) return;
    switch (action) {
        .rack_window => |a| return press(ui, s, a),
        .rack_open => |id| {
            if (!ui.view_locked) focus(ui, s, id);
            return;
        },
        .title => |id| {
            ui.focus = .{ .device = id };
            if (ui.view_locked) return;
            ui.drag = .{ .carry = .{ .what = .{ .module = id }, .x = x, .y = y } };
            ui.rack_window.editing = true;
            return;
        },
        .bundle => |b| switch (b) {
            .hold => |n| {
                if (ui.view_locked) return;
                ui.drag = .{ .carry = .{ .what = .{ .bundle = n }, .x = x, .y = y } };
                ui.rack_window.editing = true;
                return;
            },
            .name, .keep, .remove => return inProject(ui),
            else => {},
        },
        .rack_mode, .rack_fold, .rack_zoom => if (ui.view_locked) return,
        .cables,
        .rack,
        .jack,
        .power,
        .knob,
        .choice,
        .voice_count,
        .putney_pin,
        .matrix_route,
        .head,
        .stick,
        .bars,
        .treads,
        .gauge,
        .poly_page,
        .pad,
        .hear,
        .synth,
        .drum_rack,
        .new_clip,
        .edit,
        => {},
        .canyon => |p| switch (p) {
            .bank, .locate, .preview_pad, .kit_rack, .keys, .keys_page, .keys_follow, .key_color, .key_style, .strip_steps, .cell, .field, .page, .follow, .commit_drums, .layer, .fx_toggle, .fx_move => {},
            else => return inProject(ui),
        },
        // Dialogs, library commands and destructive actions stay in the project.
        else => return inProject(ui),
    }
    // Reading the skin is shared. Changing this pane's layout must not save
    // it as the main window's default rack mode.
    const wardrobe = ui.look.wardrobe;
    ui.look.wardrobe = null;
    defer ui.look.wardrobe = wardrobe;
    ui.down(s, x, y, clicks);
    ui.rack_window.editing = true;
}

fn inProject(ui: *Ui) void {
    ui.status = "Use the main project window for this command.";
}

pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    if (ui.drag == .knob and ui.drag.knob.what == .setting) {
        const k = ui.drag.knob.what.setting;
        const m = s.patch.find(k.id) orelse return resign(ui, s);
        if (k.index >= m.about.params.len) return resign(ui, s);
    }
    ui.move(s, x, y);
}

pub fn up(ui: *Ui, s: *Session, x: i32, y: i32) void {
    if (!ui.rack_window.editing and ui.drag == .none) return;
    ui.rack_window.editing = false;
    if (ui.drag == .none) return ui.mark(s);
    ui.up(s, x, y);
}

/// A cancelled repatch must return its original cable. A completed knob
/// gesture still belongs to the shared undo history when focus moves away.
pub fn resign(ui: *Ui, s: *Session) void {
    ui.knob_keys = .{};
    if (!ui.rack_window.editing and ui.drag == .none) return;
    if (ui.drag == .cable) if (ui.drag.cable.previous) |c| {
        if (s.patch.find(c.from) != null and s.patch.find(c.to) != null)
            s.connect(c) catch |err| ui.say(err);
    };
    if (ui.drag == .cable or ui.drag == .cable_pin or ui.drag == .carry) ui.drag = .none;
    up(ui, s, -1, -1);
}

pub fn key(ui: *Ui, s: *Session, ch: u16, shift: bool) void {
    if (ch == 27 and ui.drag != .none) return resign(ui, s);
    if (Ui.KnobKeys.key(ui, s, ch, .{ .shift = shift })) {
        ui.mark(s);
        return;
    }
}

test "detached rack knobs edit the shared patch, numeric input is local and stale focus is discarded" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    t.ui.visit(t.s, .rack);
    t.ui.side = false;
    t.ui.low = false;
    t.ui.rack_mode = .panels;
    if (native) {
        try t.click(.{ .rack_window = .open });
        try std.testing.expect(t.ui.wants.?.menu.window.? == .rack);
        t.ui.wants = null;
    }

    const u = try std.testing.allocator.create(Ui);
    defer std.testing.allocator.destroy(u);
    u.* = .{};
    defer u.screen.deinit();
    defer u.bundles.deinit();
    reset(u, t.ui);
    u.screen.resize(1440, 900);
    const m = for (t.s.patch.modules.items) |m| {
        if (m.kind == .voices) break m;
    } else return error.NoVoices;
    focus(u, t.s, m.id);
    draw(u, t.s);
    const k = Ui.Setting{ .id = m.id, .index = 11 };
    const button = for (u.hits[0..u.count]) |h| {
        if (h.action == .knob and std.meta.eql(h.action.knob, k)) break h.at;
    } else return error.NoVibratoKnob;
    const x = button.x + @divTrunc(button.w, 2);
    const y = button.y + @divTrunc(button.h, 2);
    down(u, t.s, x, y, 1);
    up(u, t.s, x, y);
    const initial = m.baseNearest(11);
    key(u, t.s, 0xf700, false);
    try std.testing.expectEqual(initial + 1, m.baseNearest(11));
    key(u, t.s, 0xf701, true);
    try std.testing.expectEqual(initial - 9, m.baseNearest(11));
    for ("7.25") |c| key(u, t.s, c, false);
    draw(u, t.s);
    try std.testing.expect(t.ui.knob_keys.target == null);
    try std.testing.expectEqual(initial - 9, m.baseNearest(11));
    key(u, t.s, 13, false);
    try std.testing.expectEqual(725, m.baseNearest(11));
    key(u, t.s, '9', false);
    key(u, t.s, 27, false);
    key(u, t.s, 13, false);
    try std.testing.expectEqual(725, m.baseNearest(11));
    resign(u, t.s);
    try std.testing.expect(u.knob_keys.target == null and u.drag == .none);
    Ui.rack.reveal(t.ui, t.s, m.id);
    try t.click(.{ .knob = k });
    for ("15.5") |c| try std.testing.expect(t.ui.key(t.s, c, .{}));
    try std.testing.expect(t.ui.key(t.s, 13, .{}));
    try std.testing.expectEqual(1200, m.baseNearest(11));
    try std.testing.expect(try t.s.history.undo(t.s));
    t.ui.renew(t.s);
    try std.testing.expect(t.ui.knob_keys.target == null);
    try std.testing.expectEqual(725, t.s.patch.find(k.id).?.baseNearest(11));
}

test "detached rack cancels a loose cable and opens the kit without changing the project viewport" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const ui = try std.testing.allocator.create(Ui);
    defer std.testing.allocator.destroy(ui);
    ui.* = .{};
    defer ui.screen.deinit();
    defer ui.bundles.deinit();
    reset(ui, t.ui);
    ui.screen.resize(1320, 860);
    ui.rack_mode = .panels;
    ui.faceplates = false;
    const m = for (t.s.patch.modules.items) |m| {
        if (m.kind == .voices) break m;
    } else return error.NoVoices;
    focus(ui, t.s, m.id);
    draw(ui, t.s);
    const c = for (t.s.patch.cables.items) |c| {
        if (c.to == m.id) break c;
    } else return error.NoCable;
    const button = for (ui.hits[0..ui.count]) |h| {
        if (h.action == .jack and !h.action.jack.output and h.action.jack.id == c.to and h.action.jack.index == c.input) break h.at;
    } else return error.NoInput;
    const n = t.s.patch.cables.items.len;
    down(ui, t.s, button.x + @divTrunc(button.w, 2), button.y + @divTrunc(button.h, 2), 1);
    try std.testing.expect(ui.drag == .cable and ui.drag.cable.previous.?.same(c));
    try std.testing.expectEqual(n - 1, t.s.patch.cables.items.len);
    resign(ui, t.s);
    try std.testing.expectEqual(n, t.s.patch.cables.items.len);
    for (t.s.patch.cables.items) |actual| {
        if (actual.same(c)) break;
    } else return error.MissingCable;
    const kit = for (t.s.patch.modules.items) |module| {
        if (module.kind == .drums) break module.id;
    } else return error.NoDrums;
    const view = t.ui.view;
    show(ui, t.s, kit);
    draw(ui, t.s);
    try std.testing.expect(ui.drum_rack.kit == kit and ui.focus.device == kit);
    try std.testing.expect(t.ui.drum_rack.kit == 0 and t.ui.view == view);
    const patch = for (ui.hits[0..ui.count]) |h| {
        if (h.action == .drum_rack and h.action.drum_rack == .patch) break h.at;
    } else return error.NoPatch;
    const x = patch.x + @divTrunc(patch.w, 2);
    const y = patch.y + @divTrunc(patch.h, 2);
    down(ui, t.s, x, y, 1);
    up(ui, t.s, x, y);
    try std.testing.expect(ui.drum_rack.kit == 0 and ui.focus.device == kit);
    if (native) {
        show(t.ui, t.s, kit);
        try std.testing.expect(t.ui.wants.?.menu.window.? == .rack and t.ui.rack_window.pending == kit);
    }
}

test "detached rack edits the open clip through both sequencer looks while the main window stays in CLIP" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const s = t.s;
    s.slot().?.clip.sequencer = false;
    const clip_id = s.slot().?.clip.id;
    try t.click(.{ .tab = .canyon });
    const kit = Ui.Canyon.kitOf(t.ui, s).?;
    const child = s.patch.onPad(kit.id, 1).?;
    if (native) {
        try t.click(.{ .canyon = .{ .kit_rack = kit.id } });
        try std.testing.expect(t.ui.wants.?.menu.window.? == .rack and t.ui.rack_window.pending == kit.id);
        t.ui.wants = null;
        t.ui.rack_window.pending = null;
    }
    try t.click(.{ .tab = .clip });
    const u = try std.testing.allocator.create(Ui);
    defer std.testing.allocator.destroy(u);
    u.* = .{};
    defer u.screen.deinit();
    defer u.bundles.deinit();
    reset(u, t.ui);
    u.screen.resize(1450, 900);
    focus(u, s, kit.id);
    const tap = struct {
        fn click(ui: *Ui, song: *Session, target: Ui.Action) !void {
            draw(ui, song);
            const box = for (ui.hits[0..ui.count]) |h| {
                if (std.meta.eql(h.action, target)) break h.at;
            } else return error.MissingRackControl;
            const x = box.x + @divTrunc(box.w, 2);
            const y = box.y + @divTrunc(box.h, 2);
            down(ui, song, x, y, 1);
            up(ui, song, x, y);
        }
    }.click;
    const key_hit = Ui.Action{ .canyon = .{ .keys = .{ .id = child.id, .clip = clip_id, .pitch = 37, .lane = @import("../../rack/track.zig").drum_lane, .step = 2 } } };
    try tap(u, s, .{ .drum_rack = .xox });
    try tap(u, s, .{ .canyon = .{ .layer = .pitch } });
    try std.testing.expectEqual(.pitch, u.canyon.layer);
    try tap(u, s, .{ .canyon = .{ .layer = .hits } });
    try tap(u, s, .{ .drum_rack = .{ .faces = false } });
    try tap(u, s, key_hit);
    try std.testing.expectEqual(1, s.slot().?.clip.count);
    try std.testing.expectEqual(1, kit.chosen);
    try tap(u, s, .{ .drum_rack = .{ .mode = .steps } });
    try tap(u, s, .{ .canyon = .{ .key_style = .chrono } });
    try std.testing.expectEqual(.retro, t.ui.canyon.key_style);
    try std.testing.expectEqual(.chrono, u.canyon.key_style);
    try tap(u, s, .{ .canyon = .{ .cell = .{ .pad = 1, .step = 2 } } });
    try std.testing.expectEqual(0, s.slot().?.clip.count);
    try std.testing.expectEqual(.clip, t.ui.tab);
    try std.testing.expectEqual(clip_id, s.slot().?.clip.id);
    try std.testing.expect(try s.history.undo(s));
    try std.testing.expectEqual(1, s.slot().?.clip.count);
    try std.testing.expectEqual(37, s.slot().?.clip.notes()[0].pitch);
}

fn reviewProbePoint(ui: *Ui, target: Ui.Action) ![2]i32 {
    for (ui.hits[0..ui.count]) |h| {
        if (!std.meta.eql(h.action, target)) continue;
        const x = h.at.x + @divTrunc(h.at.w, 2);
        const y = h.at.y + @divTrunc(h.at.h, 2);
        if (ui.over(x, y)) |front| if (std.meta.eql(front.action, target)) return .{ x, y };
    }
    return error.NoReviewProbeTarget;
}

test "Review probe detached steps reject a click after switching scenes on the same kit" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const s = t.s;
    s.slot().?.clip.sequencer = false;
    const old = s.open;
    const old_id = s.slot().?.clip.id;
    const kit = s.patch.find(Ui.notes.kitOf(s).?.id).?;
    Ui.Canyon.select(t.ui, kit, 1);
    const u = try std.testing.allocator.create(Ui);
    defer std.testing.allocator.destroy(u);
    u.* = .{};
    defer u.screen.deinit();
    defer u.bundles.deinit();
    reset(u, t.ui);
    u.screen.resize(1450, 900);
    focus(u, s, kit.id);
    u.drum_rack.mode = .steps;
    draw(u, s);
    const target = Ui.Action{ .canyon = .{ .cell = .{ .pad = 1, .step = 2 } } };
    const pt = try reviewProbePoint(u, target);
    // The main window opens a second empty clip before the rack repaints.
    try s.newClip(.{ .strip = old.strip, .scene = 3 });
    s.slot().?.clip.sequencer = false;
    try std.testing.expect(s.slot().?.clip.id != old_id);
    try std.testing.expectEqual(0, s.slot().?.clip.count);
    down(u, s, pt[0], pt[1], 1);
    up(u, s, pt[0], pt[1]);
    try std.testing.expectEqual(0, s.slot().?.clip.count);
    draw(u, s);
    const now = try reviewProbePoint(u, target);
    down(u, s, now[0], now[1], 1);
    up(u, s, now[0], now[1]);
    try std.testing.expectEqual(1, s.slot().?.clip.count);
    s.show(old);
    try std.testing.expectEqual(0, s.slot().?.clip.count);
}

test "Review probe detached inspector rejects a route click after the selected pad changes" {
    const Drum = @import("../../rack/drum.zig");
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const s = t.s;
    const kit = s.patch.find(Ui.notes.kitOf(s).?.id).?;
    // Identical instruments guarantee that their inspector controls line up.
    try s.setPad(kit.id, 70, .wolf16);
    try s.setPad(kit.id, 71, .wolf16);
    Ui.Canyon.select(t.ui, kit, 70);
    const u = try std.testing.allocator.create(Ui);
    defer std.testing.allocator.destroy(u);
    u.* = .{};
    defer u.screen.deinit();
    defer u.bundles.deinit();
    reset(u, t.ui);
    u.screen.resize(1760, 1100);
    focus(u, s, kit.id);
    u.drum_rack.mode = .modules;
    draw(u, s);
    const target = Ui.Action{ .drum_rack = .{ .chain = .{ .route = 1 } } };
    const pt = try reviewProbePoint(u, target);
    try std.testing.expectEqual(0, kit.get(Drum.bus(70)));
    try std.testing.expectEqual(0, kit.get(Drum.bus(71)));
    Ui.Canyon.select(t.ui, kit, 71);
    down(u, s, pt[0], pt[1], 1);
    up(u, s, pt[0], pt[1]);
    try std.testing.expectEqual(0, kit.get(Drum.bus(71)));
    try std.testing.expectEqual(0, kit.get(Drum.bus(70)));
    draw(u, s);
    const now = try reviewProbePoint(u, target);
    down(u, s, now[0], now[1], 1);
    up(u, s, now[0], now[1]);
    try std.testing.expectEqual(1, kit.get(Drum.bus(71)));
    try std.testing.expectEqual(0, kit.get(Drum.bus(70)));
}

test "Review probe detached modules can route the pinned kit when the main selection changes" {
    const Drum = @import("../../rack/drum.zig");
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const s = t.s;
    const kit = s.patch.find(Ui.notes.kitOf(s).?.id).?;
    Ui.Canyon.select(t.ui, kit, 1);
    const u = try std.testing.allocator.create(Ui);
    defer std.testing.allocator.destroy(u);
    u.* = .{};
    defer u.screen.deinit();
    defer u.bundles.deinit();
    reset(u, t.ui);
    u.screen.resize(1760, 1100);
    focus(u, s, kit.id);
    const other = try s.addTrack(.midi);
    t.ui.select(s, other);
    try std.testing.expect(s.stripOf(kit.id) != s.open.strip);
    draw(u, s);
    const pt = try reviewProbePoint(u, .{ .drum_rack = .{ .chain = .{ .route = 1 } } });
    try std.testing.expectEqual(0, kit.get(Drum.bus(1)));
    down(u, s, pt[0], pt[1], 1);
    up(u, s, pt[0], pt[1]);
    try std.testing.expectEqual(1, kit.get(Drum.bus(1)));
    try std.testing.expectEqual(other, s.open.strip);
}
