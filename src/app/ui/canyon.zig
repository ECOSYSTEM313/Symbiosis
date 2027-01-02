//! One pad per row, one sixteenth per column. All hits live in the open clip.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Kit = @import("../canyon.zig");
const Drum = @import("../../rack/drum.zig");
const DrumKeys = @import("drum_keys.zig");
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const Tracker = @import("tracker.zig");
const style = @import("style.zig");
const Screen = @import("../screen.zig");
const Box = @import("box.zig");
const Canyon = @This();
const Clip = Track.Clip;
const Field = Tracker.Field;
const ticks = Track.ticks_per_step;
const columns = 16;
const lane = Track.drum_lane;
const bit = @as(u4, 1) << lane;

pub const Cell = struct { pad: u8, step: u16 };
pub const Press = union(enum) {
    keys: DrumKeys.Hit,
    keys_page: DrumKeys.Page,
    layer: DrumKeys.Layer,
    fx_toggle: Ui.Setting,
    keys_follow: u16,
    key_color: DrumKeys.Palette,
    key_style: DrumKeys.Look,
    strip_steps: bool,
    pad_detail: u32,
    kit_rack: u32,
    open: u32,
    bank: Ui.Setting,
    locate: Ui.Setting,
    preview_pad: Ui.Setting,
    touch: u32,
    fx_move: Ui.Setting,
    sound,
    steps,
    modules,
    pads,
    cell: Cell,
    field: Field,
    page: i32,
    follow,
    commit_drums,
    new_kit,
    samples,
    synths,
    destination: i32,
    mode: Kit.Mode,
    pieces: u8,
    copy,
    swap,
    slice,
    confirm,
    cancel,
    /// The view that looks like a groovebox, and whatever is on it.
    box: Box.Press,
};
pub const Grip = struct {
    keys: ?DrumKeys.Hit = null,
    layer: DrumKeys.Layer = .hits,
    id: u32,
    rack: u32,
    first: Cell,
    last: u16,
    field: Field,
    y: i32,
    locating: bool = false,
    moving: u128 = 0,
    erase: bool = false,
    original: i32 = 0,
    note: usize = 0,
    expected: ?Clip.Played = null,
    visited: u16 = 0,
};
const Request = struct {
    rack: u32,
    source: u8,
    destination: u8,
    count: u8,
    mode: Kit.Mode,
    slicing: bool,
    history: u64,
    revision: usize,
    modules: [Drum.pads]usize,
};

preferred: ?u32 = null,
key_color: DrumKeys.Palette = .classic,
key_style: DrumKeys.Look = .retro,
strip_steps: bool = false,
selection_id: u32 = 0,
selection: u128 = 0,
hover: ?u8 = null,
field: Field = .note,
page: u16 = 0,
follow: bool = true,
first_row: i32 = 0,
pads: bool = false,
modules: bool = false,
rack_faces: bool = false,
xox: bool = false,
second_row: ?u16 = null,
layer: DrumKeys.Layer = .hits,

synths_first: bool = false,
destination: u8 = 1,
mode: Kit.Mode = .equal,
pieces: u8 = 4,
pending: ?Request = null,
preview: ?Preview = null,
box: Box = .{},

// In a layered patch, the button on a rack must edit that exact rack.
pub fn kitOf(ui: *const Ui, s: *const Session) ?*const Module {
    if (ui.view == .controls and ui.controls_page.page == .steps) {
        if (s.drumPads()) |m| if (m.kind == .drums) return m;
    }
    if (ui.canyon.preferred) |id| if (s.stripOf(id) == s.open.strip) {
        if (s.patch.find(id)) |m| if (m.kind == .drums) return m;
    };
    return Ui.notes.kitOf(s);
}

pub fn open(ui: *Ui, s: *Session, id: ?u32) void {
    if (ui.navigationBlocked()) return;
    if (id) |rack| {
        const i = s.stripOf(rack) orelse return;
        var room: [Session.longest]u32 = undefined;
        if (std.mem.findScalar(u32, s.instrument(i, &room), rack) == null) {
            ui.status = "Connect this rack to the track output before opening its step editor.";
            return;
        }
        if (i != s.open.strip) ui.select(s, i);
    }
    Ui.Workspace.open(ui, s, .clip);
    ui.tab = .canyon;
    ui.focus = .clip;
    ui.master = false;
    ui.low = true;
    ui.side = false;
    ui.canyon.pending = null;
    ui.canyon.preferred = id;
    if (kitOf(ui, s)) |rack| ui.canyon.first_row = (rack.chosen / Drum.bank) * Drum.bank;
    if (kitOf(ui, s) != null) s.pickLane(lane);
}

pub fn hint(ui: *const Ui) []const u8 {
    if (ui.canyon.selection != 0 and (ui.canyon.modules or ui.canyon.pads)) return "Shift-click sounds to toggle selection. Drag a selected sound to move the group. Occupied pads swap back.";
    if (ui.canyon.pending != null) return "Confirm replaces the indicated pads. Undo restores the previous kit.";
    if (ui.canyon.box.on) return "SHIFT shows what else a button does. MENU writes the project for the box. STEPS goes back.";
    if (browsing(ui)) return if (ui.canyon.synths_first) "Drag a drum synth onto a pad or any step in its row." else "Click to preview. Drag to a pad or double-click to load the selected pad.";
    if (ui.canyon.modules and !ui.canyon.rack_faces and ui.canyon.layer != .hits) return "Drag a lit step vertically to edit. Double-click to reset. HITS returns to writing notes.";
    if (ui.canyon.modules and ui.canyon.xox) return "Paint steps across a row. Select a layer to change individual hits. Arrows move 16 steps.";
    if (ui.canyon.modules) return "Select a pad or play its keys. STEPS and PAD GRID keep the selected pad and the same clip.";
    if (ui.canyon.pads) return "Tap the name to play and select. ▶ hears just that pad. Drag the map to change banks. TOUCH opens large steps.";
    if (ui.canyon.field == .condition) return "Drag to choose a pass. 4/4 plays every fourth pass. Double-click for all.";
    if (ui.canyon.field == .chance_group) return "Drag for groups 1 to 7. Each shares a roll per loop. Double-click to ungroup.";
    return if (ui.canyon.field == .note) "Drag to add or erase hits. Tap a name to play. Outlined hits come from the sequencer." else "Drag to edit. Double-click to reset. A + marks more hits. OFFSET and REVERSE use Wolf.";
}

fn browsing(ui: *const Ui) bool {
    return ui.side and ui.bay.of == null and !ui.map.on and ui.browser.open.contains(if (ui.canyon.synths_first) .drums else .drum_samples);
}
fn visibleRows(height: i32) i32 {
    return std.math.clamp(@divTrunc(height - 164, 22), 1, Drum.bank);
}
// Both step views use the same row geometry, including the detached header offset.
pub fn revealPad(pad: u8, height: i32) i32 {
    const start: i32 = pad / Drum.bank * Drum.bank;
    return @max(start, @as(i32, pad) + 1 - visibleRows(height));
}

fn browse(ui: *Ui, s: *const Session, synths: bool) void {
    if (ui.navigationBlocked()) return;
    if (browsing(ui) and ui.canyon.synths_first == synths) {
        ui.side = false;
        return;
    }
    Ui.Bay.close(ui);
    if (ui.map.on) Ui.Map.flip(ui);
    ui.side = true;
    ui.canyon.synths_first = synths;
    ui.browser.open.insert(if (synths) .drums else .drum_samples);
    if (synths) ui.browser.open.insert(.drum_synths);
    ui.browser.search_len = 0;
    ui.browser.top = 0;
    // The browser takes space from the expanded editor. Keep the selected
    // pad visible so it is clear where a double-click will put the sample.
    if (kitOf(ui, s)) |rack| {
        const rows = visibleRows(ui.areas().detail.h);
        ui.canyon.first_row = std.math.clamp(ui.canyon.first_row, @max(0, @as(i32, rack.chosen) + 1 - rows), rack.chosen);
    }
}
/// A double-click in the drum sample collection replaces the chosen pad
/// on the exact rack being edited, including in a layered instrument.
pub fn sample(ui: *Ui, s: *Session, path: []const u8) !void {
    const rack = kitOf(ui, s) orelse {
        ui.status = "Choose a drum rack before loading this sample.";
        return;
    };
    try ui.receive(s, &.{path}, .{ .pad = .{ .id = rack.id, .index = rack.chosen } });
}

/// Keep a selected pad in view in the three editors. The miniature map selects
/// without audition and uses the same coordinate system as the rack.
fn bitAt(i: usize) u128 {
    return @as(u128, 1) << @intCast(i);
}
pub fn marked(ui: *const Ui, id: u32, index: usize) bool {
    const v = &ui.canyon;
    return v.selection_id == id and index < Drum.pads and (v.selection & bitAt(index) != 0 or (v.hover != null and v.hover.? == index));
}
pub fn pressPad(ui: *Ui, s: *Session, m: *Module, index: usize) void {
    if (m.kind != .drums or index >= Drum.pads) return;
    const v = &ui.canyon;
    const i: u8 = @intCast(index);
    const loaded = s.patch.onPad(m.id, i) != null;
    if (v.selection_id != m.id) {
        v.selection_id = m.id;
        v.selection = 0;
    }
    if (ui.fine) {
        if (loaded) v.selection ^= bitAt(i);
        return;
    }
    if (!loaded or v.selection & bitAt(i) == 0) v.selection = 0;
    select(ui, m, index);
    if (v.selection == 0) {
        Drum.audition(m, index);
        return;
    }
    ui.drag = .{ .canyon = .{ .id = 0, .rack = m.id, .first = .{ .pad = i, .step = 0 }, .last = i, .field = .note, .y = 0, .moving = v.selection } };
}
fn landing(ui: *Ui, s: *Session, id: u32, x: i32, y: i32) ?u8 {
    const h = ui.over(x, y) orelse return null;
    const target = targetOf(s, h.action) orelse ui.drum_rack.editor.under(ui, s, x, y) orelse return null;
    return if (target.id == id and target.index < Drum.pads) @intCast(target.index) else null;
}
pub fn dropPads(ui: *Ui, s: *Session, g: Grip, x: i32, y: i32) void {
    ui.canyon.hover = null;
    if (g.moving == 0 or g.rack != ui.canyon.selection_id or g.moving != ui.canyon.selection) return;
    const target = landing(ui, s, g.rack, x, y) orelse return;
    if (target == g.first.pad) return;
    const m = s.patch.find(g.rack) orelse return;
    ui.canyon.selection = Kit.moveGroup(s, g.rack, g.moving, g.first.pad, target) catch |err| {
        if (err == error.NotEnoughPads) {
            ui.status = "The selection would extend beyond the kit.";
            return;
        }
        return ui.say(err);
    };
    select(ui, m, target);
}
pub fn select(ui: *Ui, rack: *Module, pad: usize) void {
    if (rack.kind != .drums or pad >= Drum.pads) return;
    rack.chosen = @intCast(pad);
    if (ui.view == .controls and ui.controls_page.steps.kit == rack.id) ui.controls_page.steps.lane = pad;
}

// A scene change can select the first note of another clip. Carry its lane
// back to the rack before opening the editor for steps or sounds.
fn followTouch(ui: *Ui, s: *Session, id: u32) void {
    const seq = &ui.controls_page.steps;
    if (ui.view == .controls and ui.controls_page.page == .steps and seq.kit == id) {
        if (s.patch.find(id)) |rack| select(ui, rack, seq.lane);
    }
}

fn locate(ui: *Ui, s: *Session, target: Ui.Setting) void {
    const rack = s.patch.find(target.id) orelse return;
    if (rack.kind != .drums or target.index >= Drum.pads) return;
    select(ui, rack, target.index);
    press(ui, s, .{ .bank = .{ .id = target.id, .index = target.index / Drum.bank } }, 0, false);
}

/// The overview and pad faces accept drops even over their transport buttons.
pub fn targetOf(s: *const Session, a: Ui.Action) ?Ui.Setting {
    return switch (a) {
        .pad => |pad| pad,
        .canyon => |v| switch (v) {
            .locate, .preview_pad => |pad| pad,
            else => null,
        },
        .choice => |choice| blk: {
            const k = choice.setting;
            const m = s.patch.find(k.id) orelse break :blk null;
            if (m.kind != .drums or k.index >= Drum.legacy) break :blk null;
            const base = Drum.controlAt(k.index);
            if (base != Drum.mute and base != Drum.solo) break :blk null;
            break :blk .{ .id = k.id, .index = Drum.padAt(k.index) };
        },
        else => null,
    };
}

pub fn wheelAt(ui: *Ui, s: *Session, x: i32, y: i32, dy: i32) bool {
    if (dy == 0 or ui.drag != .none) return false;
    const a = (ui.over(x, y) orelse return false).action;
    const target = targetOf(s, a) orelse return false;
    const rack = s.patch.find(target.id) orelse return false;
    if (rack.kind != .drums) return false;
    if (ui.low and ui.tab == .canyon and ui.areas().detail.has(x, y)) return false;
    const bank = std.math.clamp(@as(i32, rack.chosen / Drum.bank) + std.math.sign(dy), 0, Drum.banks - 1);
    press(ui, s, .{ .bank = .{ .id = rack.id, .index = @intCast(bank) } }, 0, false);
    return true;
}

pub fn wheel(ui: *Ui, s: *Session, dy: i32) void {
    if (ui.canyon.box.on or dy == 0) return;
    if (ui.canyon.pads or ui.canyon.modules) {
        const rack = kitOf(ui, s) orelse return;
        const current: i32 = rack.chosen / Drum.bank;
        const bank = std.math.clamp(current + std.math.sign(dy), 0, Drum.banks - 1);
        return press(ui, s, .{ .bank = .{ .id = rack.id, .index = @intCast(bank) } }, 0, false);
    }
    ui.canyon.first_row = std.math.clamp(ui.canyon.first_row + dy, 0, Drum.pads - 1);
}

// Confirm only the same operation, including the exact sounds shown when it
// was requested. A file drop can change a sound without a mouse-down.
fn request(ui: *const Ui, s: *const Session, rack: *const Module, slicing: bool) Request {
    const v = &ui.canyon;
    var req = Request{ .rack = rack.id, .source = rack.chosen, .destination = v.destination, .count = v.pieces, .mode = v.mode, .slicing = slicing, .history = s.history.count, .revision = s.history.now, .modules = @splat(0) };
    for (&req.modules, 0..) |*slot, i| if (s.patch.onPad(rack.id, @intCast(i))) |m| {
        slot.* = @intFromPtr(m);
    };
    return req;
}
/// What a click on REPLACE would do, as long as nothing has changed since it was asked.
pub fn waiting(ui: *const Ui, s: *const Session, rack: *const Module) ?Request {
    const r = ui.canyon.pending orelse return null;
    return if (std.meta.eql(request(ui, s, rack, r.slicing), r)) r else null;
}
pub fn perform(ui: *Ui, s: *Session, rack: *const Module, slicing: bool, replace: bool) void {
    const req = request(ui, s, rack, slicing);
    if (replace) {
        const last = ui.canyon.pending orelse return;
        ui.canyon.pending = null;
        if (!std.meta.eql(last, req)) {
            ui.status = "This kit changed. Check the pads before trying again.";
            return;
        }
    }
    const result = if (slicing) Kit.slice(s, req.rack, req.source, req.count, req.mode, replace) else Kit.copy(s, req.rack, req.source, req.destination, replace);
    result catch |e| {
        if (e == error.OccupiedPads) ui.canyon.pending = req;
        return ui.say(e);
    };
    ui.status = if (slicing) "Slices are on consecutive pads. Undo restores the original sound." else "Copied the pad and its mixer settings.";
}

pub fn press(ui: *Ui, s: *Session, p: Press, y: i32, twice: bool) void {
    const v = &ui.canyon;
    switch (p) {
        .keys => |hit| return DrumKeys.begin(ui, s, hit, y, twice),
        .keys_page => |to| return DrumKeys.page(ui, s, to),
        .keys_follow => |number| {
            v.page = number;
            v.follow = !v.follow;
            return;
        },
        .key_color => |palette| {
            v.key_color = palette;
            return;
        },
        .key_style => |look| {
            v.key_style = look;
            return;
        },
        .strip_steps => |pair| {
            if (!pair) if (v.second_row) |n| {
                if (n == v.page + 1) v.page = n;
            };
            v.second_row = null;
            v.strip_steps = pair;
            return;
        },
        .kit_rack => |id| {
            if (!ui.navigationBlocked()) @import("drum_rack.zig").open(ui, s, id);
            return;
        },
        .open => |id| {
            if (ui.navigationBlocked()) return;
            followTouch(ui, s, id);
            open(ui, s, id);
            if (ui.tab != .canyon or v.preferred != id) return;
            v.pads = false;
            v.modules = false;
            v.box.on = false;
            const rack = s.patch.find(id) orelse return;
            v.first_row = @max(v.first_row, @as(i32, rack.chosen) + 1 - visibleRows(ui.areas().detail.h));
            return;
        },
        .touch => |id| {
            if (ui.navigationBlocked()) return;
            open(ui, s, id);
            if (ui.tab != .canyon or v.preferred != id) return;
            const rack = s.patch.find(id) orelse return;
            if (s.drumPads() != rack) {
                ui.status = "Touch follows the first drum rack on this track. Use this grid to edit the selected rack.";
                return;
            }
            ui.visit(s, .controls);
            ui.controls_page.page = .steps;
            const seq = &ui.controls_page.steps;
            const view = seq.view(s);
            if (seq.kit == id and rack.chosen < view.lanes) seq.lane = rack.chosen;
            return;
        },
        .preview_pad => |target| {
            if (s.patch.find(target.id)) |m| if (m.kind == .drums) Drum.audition(m, target.index);
            return;
        },
        .locate => |target| {
            if (target.index >= Drum.pads) return;
            locate(ui, s, target);
            ui.drag = .{ .canyon = .{ .locating = true, .id = 0, .rack = target.id, .first = .{ .pad = @intCast(target.index), .step = 0 }, .last = 0, .y = y, .field = .note } };
            return;
        },
        .layer => |l| {
            v.layer = l;
            return;
        },
        .fx_toggle => |target| {
            const m = s.patch.find(target.id) orelse return;
            if (m.kind != .drums or target.index >= Drum.slots or twice) return;
            const i = Drum.insert(m.chosen, target.index);
            const kind = m.nearest(i);
            const last = &m.state.drums.fx_memory[m.chosen][target.index];
            if (kind != 0) last.* = @intCast(kind);
            m.set(i, if (kind == 0) @intCast(last.*) else 0);
            s.balance();
            return;
        },
        .fx_move => |target| {
            const m = s.patch.find(target.id) orelse return;
            if (m.kind != .drums or target.index >= Drum.slots or twice) return;
            const a = Drum.insert(m.chosen, target.index);
            const other = if (target.index == 0) 1 else target.index - 1;
            const memory = &m.state.drums.fx_memory[m.chosen];
            std.mem.swap(u8, &memory[target.index], &memory[other]);
            const b = Drum.insert(m.chosen, other);
            for (0..2) |j| {
                const old = m.get(a + j);
                m.set(a + j, m.get(b + j));
                m.set(b + j, old);
            }
            s.balance();
            return;
        },
        .bank => |target| {
            const m = s.patch.find(target.id) orelse return;
            if (m.kind != .drums or target.index >= Drum.pads / Drum.bank) return;
            const start = target.index * Drum.bank;
            select(ui, m, start + m.chosen % Drum.bank);
            v.first_row = @intCast(start);
            if (!v.pads and !v.modules and ui.low and ui.tab == .canyon)
                v.first_row = @max(v.first_row, @as(i32, m.chosen) + 1 - visibleRows(ui.areas().detail.h));
            v.destination = @intCast(start + (m.chosen + 1) % Drum.bank);
            v.pending = null;
            return;
        },
        .sound, .pad_detail => {
            if (ui.navigationBlocked()) return;
            const m = (if (p == .pad_detail) s.patch.find(p.pad_detail) else kitOf(ui, s)) orelse return;
            if (m.kind != .drums) return;
            followTouch(ui, s, m.id);
            if (p == .pad_detail) {
                const strip = s.stripOf(m.id) orelse return;
                if (strip != s.open.strip) ui.select(s, strip);
                v.preferred = m.id;
            }
            ui.visit(s, .grid);
            ui.low = true;
            ui.tab = .devices;
            ui.show(s, m.id);
            return;
        },
        .box => |what| {
            if (what == .view) v.modules = false;
            return Box.press(ui, s, what, twice);
        },
        .samples, .synths => return if (!twice) browse(ui, s, p == .synths),
        .new_kit => {
            if (s.time.front or ui.navigationBlocked()) return;
            const index = s.addTrack(.midi) catch |e| return ui.say(e);
            _ = s.load(index, .{ .kind = .drums }, null) catch |e| {
                s.removeStrip(index) catch {};
                return ui.say(e);
            };
            ui.select(s, index);
            s.pickLane(lane);
            return ui.say(s.newClip(s.open));
        },
        else => {},
    }
    const rack = kitOf(ui, s) orelse return;
    switch (p) {
        .keys, .keys_page, .keys_follow, .key_color, .key_style, .strip_steps, .pad_detail, .kit_rack, .open, .touch, .preview_pad, .locate, .new_kit, .samples, .synths, .bank, .layer, .fx_toggle, .fx_move, .sound, .box => unreachable,
        .steps, .pads, .modules => {
            v.pads = p == .pads and !v.pads;
            v.modules = p == .modules and !v.modules;
            if (v.modules and ui.areas().detail.h < 500) ui.workspace.pane = .maximum;
            v.first_row = @as(i32, rack.chosen / Drum.bank) * Drum.bank;
            if (!v.pads and !v.modules) {
                const rows = visibleRows(ui.areas().detail.h);
                if (rack.chosen / Drum.bank == @divTrunc(v.first_row, Drum.bank))
                    v.first_row = @max(v.first_row, @as(i32, rack.chosen) + 1 - rows);
            }
        },
        .field => |f| v.field = f,
        .follow => v.follow = !v.follow,
        .page => |by| if (s.slot()) |slot| {
            v.follow = false;
            v.page = @intCast(std.math.clamp(@as(i32, v.page) + by, 0, (slot.clip.steps - 1) / columns));
        },
        .commit_drums => if (s.slot()) |slot| commitDrums(ui, s, &slot.clip),
        .cell => |cell| if (s.slot()) |slot| touch(ui, s, rack.id, &slot.clip, cell, y, twice),
        .destination => |by| v.destination = @intCast(@mod(@as(i32, v.destination) + by, Drum.pads)),
        .mode => |mode| v.mode = mode,
        .pieces => |n| v.pieces = n,
        .swap => ui.say(Kit.swap(s, rack.id, rack.chosen, v.destination)),
        .copy, .slice => perform(ui, s, rack, p == .slice, false),
        .confirm => if (v.pending) |r| {
            if (!twice) perform(ui, s, rack, r.slicing, true);
        },
        .cancel => v.pending = null,
    }
}

fn sequenced(c: *const Clip) bool {
    return c.sequencer and c.silent & bit == 0 and c.pattern.count > lane;
}
fn inside(hit: Track.Lister.Drawn, from: i64, long: i64) bool {
    return hit.lane == lane and hit.tick >= from and hit.tick < from + long;
}
// Freeze only this lane and preflight the entire pass. Never leave the
// sequencer silent with a partial copy if the clip is near capacity.
fn commitDrums(ui: *Ui, s: *Session, c: *Clip) void {
    if (!sequenced(c) or !editable(ui, s)) return;
    const pass = Ui.clip.passOf(s, c);
    const from = pass * c.length();
    const all = ui.work.sequence(c, pass);
    var need: usize = 0;
    for (all) |hit| if (inside(hit, from, c.length())) {
        need += 1;
    };
    if (need == 0) {
        ui.status = "No sequenced drum hits in this pass.";
        return;
    }
    if (need > Clip.max_played - c.count or all.len == ui.work.notes.len) return ui.say(error.PassageFull);
    for (all) |hit| if (inside(hit, from, c.length())) {
        const added = c.add(.{ .start = @intCast(hit.tick - from), .length = @intCast(std.math.clamp(hit.end - hit.tick, 1, c.length())), .pitch = hit.pitch, .velocity = hit.velocity, .lane = lane });
        std.debug.assert(added);
    };
    c.silent |= bit;
    c.version +%= 1;
    s.commit();
    ui.status = "Converted this pass of the drum lane to notes. Other lanes continue as before.";
}

test {
    _ = Box;
}

pub fn first(rack: *const Module, c: *const Clip, key: Cell) ?usize {
    for (c.notes(), 0..) |n, i| {
        if (n.start / ticks > key.step) break;
        if (n.lane == lane and n.start / ticks == key.step and Drum.padFor(rack, n.pitch) == key.pad) return i;
    }
    return null;
}

pub fn paint(ui: *Ui, s: *const Session, c: *Clip, key: Cell, erase: bool) bool {
    return paintKit(ui, s, kitOf(ui, s) orelse return false, c, key, erase);
}

pub fn editable(ui: *Ui, s: *const Session) bool {
    if (!s.recording() and s.strip().under == 0) return true;
    ui.status = "Stop recording or unfreeze this track before editing drum steps.";
    return false;
}

/// The module keys may be on another kit of a layered track. Use the kit
/// behind the actual pad for both pitch aliases and generated-hit checks.
pub fn paintKit(ui: *Ui, s: *const Session, rack: *const Module, c: *Clip, key: Cell, erase: bool) bool {
    if (key.step >= c.steps or key.pad >= Drum.pads or !editable(ui, s)) return false;
    if (first(rack, c, key)) |i| {
        if (!erase) return false;
        std.mem.copyForwards(Clip.Played, c.played[i .. c.count - 1], c.played[i + 1 .. c.count]);
        c.count -= 1;
    } else {
        if (erase) return false;
        if (Drum.padFor(rack, Drum.keyOf(@intCast(key.pad))) != key.pad) {
            ui.status = Tracker.alias_warning;
            return false;
        }
        if (sequenced(c)) {
            const pass = Ui.clip.passOf(s, c);
            const from = pass * c.length() + @as(i64, key.step) * ticks;
            for (ui.work.sequence(c, pass)) |hit| if (inside(hit, from, ticks) and Drum.padFor(rack, hit.pitch) == key.pad) {
                ui.status = "This hit belongs to the sequencer. Use DRUMS TO NOTES to edit it.";
                return false;
            };
        }
        if (!c.add(.{ .start = @as(u32, key.step) * ticks, .length = ticks, .lane = lane, .pitch = Drum.keyOf(@intCast(key.pad)), .velocity = ui.canyon.box.velocity })) {
            ui.status = "This clip is full.";
            return false;
        }
    }
    return true;
}

fn touch(ui: *Ui, s: *Session, id: u32, c: *Clip, key: Cell, y: i32, twice: bool) void {
    if (key.step >= c.steps or key.pad >= Drum.pads or !editable(ui, s)) return;
    const rack = s.patch.find(id) orelse return;
    rack.chosen = key.pad;
    const at = first(rack, c, key);
    const f = ui.canyon.field;
    var grip = Grip{ .id = c.id, .rack = id, .first = key, .last = key.step, .field = f, .y = y };
    if (f == .note) {
        grip.erase = at != null;
        grip.visited = @as(u16, 1) << @intCast(key.step % columns);
        if (!paint(ui, s, c, key, grip.erase)) return;
        s.commit();
    } else {
        const i = at orelse {
            ui.status = "Use HITS to add a note first. DRUMS TO NOTES makes sequenced hits editable.";
            return;
        };
        const n = &c.played[i];
        grip.note = i;
        grip.original = @intCast(Tracker.valueOf(ticks, n.*, f));
        grip.expected = n.*;
        if (f == .backwards or twice) {
            const value = if (f == .backwards) @as(u32, @intFromBool(!n.backwards)) else Tracker.resting(f);
            return adjust(s, c, &grip, value);
        }
    }
    ui.drag = .{ .canyon = grip };
}

fn adjust(s: *Session, c: *Clip, g: *Grip, value: u32) void {
    if (g.note >= c.count or !std.meta.eql(c.played[g.note], g.expected.?)) return;
    var next = g.expected.?;
    Tracker.set(ticks, &next, g.field, value);
    if (std.meta.eql(next, g.expected.?)) return;
    // A delayed hit can cross a second hit on the same pad. Continue
    // dragging the original one, even after it changes position in the list.
    if (next.start != g.expected.?.start) {
        while (g.note > 0 and c.played[g.note - 1].start > next.start) : (g.note -= 1) c.played[g.note] = c.played[g.note - 1];
        while (g.note + 1 < c.count and c.played[g.note + 1].start < next.start) : (g.note += 1) c.played[g.note] = c.played[g.note + 1];
    }
    c.played[g.note] = next;
    g.expected = next;
    s.commit();
}

pub fn move(ui: *Ui, s: *Session, g: *Grip, x: i32, y: i32) void {
    if (g.moving != 0) {
        ui.canyon.hover = landing(ui, s, g.rack, x, y);
        return;
    }
    if (g.keys != null) return DrumKeys.drag(ui, s, g, x, y);
    if (g.locating) {
        const a = (ui.over(x, y) orelse return).action;
        if (a == .canyon and a.canyon == .locate and a.canyon.locate.id == g.rack) locate(ui, s, a.canyon.locate);
        return;
    }
    const c = &(s.slot() orelse return).clip;
    if (c.id != g.id or (kitOf(ui, s) orelse return).id != g.rack or !editable(ui, s)) return;
    if (g.field != .note) {
        const per: i32 = if (g.field == .repeats or g.field == .length or g.field == .condition or g.field == .chance_group) 6 else 1;
        return adjust(s, c, g, @intCast(@max(0, g.original + @divTrunc(g.y - y, per))));
    }
    const a = (ui.over(x, y) orelse return).action;
    if (a != .canyon or a.canyon != .cell) return;
    const key = a.canyon.cell;
    if (key.pad != g.first.pad or key.step / columns != g.first.step / columns) return;
    var changed = false;
    while (key.step != g.last) {
        if (key.step > g.last) g.last += 1 else g.last -= 1;
        const mask = @as(u16, 1) << @intCast(g.last % columns);
        if (g.visited & mask != 0) continue;
        g.visited |= mask;
        changed = paint(ui, s, c, .{ .step = g.last, .pad = key.pad }, g.erase) or changed;
    }
    if (changed) s.commit();
}

const PreviewKey = struct { sound: usize, start: i32, end: i32, pieces: u8, mode: Kit.Mode, history: u64 };
const Preview = struct { key: PreviewKey, cuts: ?[Drum.pads + 1]usize };

pub const fields = [_]struct { Field, []const u8 }{ .{ .note, "HITS" }, .{ .vel, "VELOCITY" }, .{ .chance, "CHANCE" }, .{ .repeats, "REPEATS" }, .{ .delay, "LATE" }, .{ .length, "LENGTH" }, .{ .offset, "OFFSET" }, .{ .backwards, "REVERSE" }, .{ .condition, "CYCLE" }, .{ .chance_group, "GROUP" } };
const Tile = struct { note: ?usize = null, extra: bool = false, ghost: u7 = 0 };
pub const Page = [Drum.pads][columns]Tile;
pub fn tiles(ui: *Ui, s: *const Session, rack: *const Module, c: *const Clip, base: u16) Page {
    var page: Page = @splat(@splat(.{}));
    for (c.notes(), 0..) |n, i| {
        const step = n.start / ticks;
        if (step >= base + columns or step >= c.steps) break;
        if (step < base or n.lane != lane) continue;
        const tile = &page[Drum.padFor(rack, n.pitch)][step - base];
        if (tile.note == null) tile.note = i else tile.extra = true;
    }
    if (sequenced(c)) {
        const pass = Ui.clip.passOf(s, c);
        const from = pass * c.length();
        for (ui.work.sequence(c, pass)) |hit| {
            if (!inside(hit, from, c.length())) continue;
            const step: usize = @intCast(@divTrunc(hit.tick - from, ticks));
            if (step < base or step >= base + columns) continue;
            const tile = &page[Drum.padFor(rack, hit.pitch)][step - base];
            if (tile.ghost != 0) tile.extra = true;
            tile.ghost = hit.velocity;
        }
    }
    return page;
}
fn button(ui: *Ui, x: i32, y: i32, w: i32, title: []const u8, lit: bool, action: Press) void {
    ui.small(x, y, w, 22, title, if (lit) style.drums else style.dim, lit, .{ .canyon = action });
}
fn tools(ui: *Ui, s: *const Session, m: *const Module, c: ?*const Clip, d: style.Area) void {
    const v = &ui.canyon;
    const g = &ui.screen;
    const y = d.y + 34;
    g.rect(d.x + 16, y + 2, 4, 18, style.drums);
    const tight = d.w < 1150;
    g.text(.body, d.x + 28, y + 4, style.bright, if (tight) "DRUMS" else "DRUM STATION");
    const right = d.x + d.w - 16;
    const bank_w: i32 = if (tight) 21 else 26;
    const bank_x: i32 = if (tight) 77 else 139;
    for (0..Drum.banks) |b| {
        const active = if (v.modules or v.pads) m.chosen / Drum.bank == b else @divTrunc(v.first_row, Drum.bank) == b;
        button(ui, d.x + bank_x + @as(i32, @intCast(b)) * bank_w, y, bank_w - 3, &.{'A' + @as(u8, @intCast(b))}, active, .{ .bank = .{ .id = m.id, .index = b } });
    }
    var next = d.x + bank_x + bank_w * Drum.banks + 6;
    const sound_w: i32 = if (tight) 42 else 69;
    const pads_w: i32 = if (tight) 50 else 77;
    button(ui, next, y, sound_w, if (tight) "EDIT" else "PAD SOUND", false, .sound);
    next += sound_w + 4;
    button(ui, next, y, 50, "STEPS", !v.modules and !v.pads, .steps);
    next += 54;
    button(ui, next, y, pads_w, if (tight) "PADS" else "PAD GRID", v.pads, .pads);
    next += pads_w + 4;
    button(ui, next, y, 64, "MODULES", v.modules, .modules);
    next += 68;
    button(ui, next, y, 39, "BOX", false, .{ .box = .view });

    const action_w: i32 = if (d.w < 945) 50 else if (tight) 60 else 69;
    if (next + 160 <= right - 5 * action_w) {
        DrumKeys.styleButtons(ui, next + 48, y);
    } else if (next + 106 <= right - 5 * action_w) {
        const retro = v.key_style == .retro;
        ui.small(next + 44, y, 60, 22, if (retro) "CHRONO" else "RETRO", style.teal, false, .{ .canyon = .{ .key_style = if (retro) .chrono else .retro } });
    }
    ui.small(right - 5 * action_w, y, action_w - 4, 22, if (d.w < 945) "POP" else "POP OUT", style.teal, false, .{ .canyon = .{ .kit_rack = m.id } });
    button(ui, right - 4 * action_w, y, action_w - 4, "SYNTHS", browsing(ui) and v.synths_first, .synths);
    button(ui, right - 3 * action_w, y, action_w - 4, "SAMPLES", browsing(ui) and !v.synths_first, .samples);
    ui.small(right - 2 * action_w, y, action_w - 4, 22, "FOLDERS", style.teal, false, .{ .preferences = .{ .page = .drums } });
    ui.small(right - action_w, y, action_w, 22, "TOUCH", style.teal, false, .{ .canyon = .{ .touch = m.id } });
    if (v.modules) return;
    if (v.pads) {
        g.text(.body, d.x + 18, y + 34, style.dim, "Drag the map to select. Drop samples or synths. Tap a name to play, or ▶ to preview.");
    } else stepTools(ui, s, m, c, d, false);
}
fn stepTools(ui: *Ui, s: *const Session, rack: *const Module, c: ?*const Clip, d: style.Area, detached: bool) void {
    const g = &ui.screen;
    const v = &ui.canyon;
    const y = d.y + 34;
    const right = d.x + d.w - 16;
    const tight = d.w < 960;
    if (c) |clip| {
        const short = [_][]const u8{ "HITS", "VEL", "PROB", "RPT", "LATE", "LEN", "OFS", "REV", "CYC", "GRP" };
        var x = d.x + 16;
        for (fields, short) |item, brief| {
            const label = if (tight) brief else item[1];
            const w: i32 = @as(i32, @intCast(label.len * 6)) + (if (tight) @as(i32, 12) else 21);
            button(ui, x, y + 28, w, label, v.field == item[0], .{ .field = item[0] });
            x += w + 4;
        }
        var buf: [48]u8 = undefined;
        // Bring the active lane back after scrolling without auditioning it.
        const room = right - 200 - x;
        if (room >= 90) {
            const bank = rack.chosen / Drum.bank;
            const action: Ui.Action = if (detached) .{ .drum_rack = .{ .bank = @intCast(bank) } } else .{ .canyon = .{ .bank = .{ .id = rack.id, .index = bank } } };
            ui.small(right - 290, y + 28, 90, 22, style.print(&buf, "PAD {d}  GO", .{rack.chosen + 1}), style.teal, false, action);
            if (room >= 244) g.text(.small, right - 437, y + 33, style.dim, style.print(&buf, "SCENE {d}  /  MIDI {d}", .{ s.open.scene + 1, Drum.keyOf(rack.chosen) }));
        }
        button(ui, right - 192, y + 28, 60, "FOLLOW", v.follow, .follow);
        button(ui, right - 122, y + 28, 24, "<", false, .{ .page = -1 });
        g.center(.small, right - 61, y + 39, style.bright, style.print(&buf, "{d} / {d}", .{ v.page + 1, (clip.steps + columns - 1) / columns }), 0);
        button(ui, right - 24, y + 28, 24, ">", false, .{ .page = 1 });
    } else {
        g.text(.body, d.x + 16, y + 32, style.dim, "Choose a MIDI clip to write hits.");
    }
}

pub fn waveform(ui: *Ui, m: *const Module, history: u64, x: i32, y: i32, w: i32) void {
    if (w < 2) return;
    const sound = (Session.sampler(m) orelse return).latest orelse return;
    if (m.get(0) != @backingInt(@import("drums").Wolf16.Source.own)) return;
    const v = &ui.canyon;
    const key = PreviewKey{ .sound = @intFromPtr(sound), .start = m.get(2), .end = m.get(3), .pieces = v.pieces, .mode = v.mode, .history = history };
    if (v.preview == null or !std.meta.eql(v.preview.?.key, key)) v.preview = .{ .key = key, .cuts = Kit.boundaries(m, v.pieces, v.mode) catch null };
    const cuts = v.preview.?.cuts orelse return;
    const g = &ui.screen;
    const n = sound.sample.clean.len;
    const outline = &sound.sample.outline;
    g.rect(x, y, w, 28, style.deep);
    for (0..@intCast(w)) |i| {
        const k = i * outline.len / @as(usize, @intCast(w));
        const h = @max(1, @divTrunc(@as(i32, outline[k]) * 26, 255));
        const at = i * n / @as(usize, @intCast(w));
        g.rect(x + @as(i32, @intCast(i)), y + @divTrunc(28 - h, 2), 1, h, if (at >= cuts[0] and at < cuts[v.pieces]) style.drums else style.edge);
    }
    for (cuts[0 .. v.pieces + 1]) |at| {
        g.rect(x + @as(i32, @intCast(at * @as(usize, @intCast(w - 1)) / n)), y, 1, 28, style.cv);
    }
    ui.hit(x, y, w, 28, .{ .hear = m.id });
}

fn sampleTools(ui: *Ui, s: *const Session, m: *const Module, d: style.Area) void {
    const v = &ui.canyon;
    const g = &ui.screen;
    const x = d.x + 16;
    const y = d.y + d.h - 32;
    g.rect(d.x, y - 9, d.w, 41, style.panel);
    var buf: [64]u8 = undefined;
    const src = s.patch.onPad(m.id, m.chosen);
    var name: [48]u8 = undefined;
    const label = if (src) |pad| Drum.padTitle(pad, &name) else "Empty";
    g.text(.body, x, y + 4, style.drums, style.print(&buf, "{d:0>2}", .{m.chosen + 1}));
    g.text(.body, x + 26, y + 4, style.bright, style.fit(label, 16));
    ui.hit(x, y, 136, 22, .{ .pad = .{ .id = m.id, .index = m.chosen } });
    if (v.pending) |r| {
        if (std.meta.eql(request(ui, s, m, r.slicing), r)) {
            const msg = if (r.slicing) style.print(&buf, "Replace pads {d} through {d} with {d} slices?", .{ r.source + 1, r.source + r.count, r.count }) else style.print(&buf, "Replace the sound and mixer on pad {d}?", .{r.destination + 1});
            g.text(.body, x + 157, y + 4, style.cv, msg);
            button(ui, x + 516, y, 76, "CANCEL", false, .cancel);
            button(ui, x + 602, y, 120, "REPLACE", true, .confirm);
            return;
        }
        v.pending = null;
    }
    g.text(.small, x + 147, y + 6, style.dim, "TO");
    button(ui, x + 169, y, 22, "<", false, .{ .destination = -1 });
    g.center(.small, x + 209, y + 11, style.bright, style.print(&buf, "{d:0>2}", .{v.destination + 1}), 0);
    button(ui, x + 226, y, 22, ">", false, .{ .destination = 1 });
    button(ui, x + 256, y, 48, "COPY", false, .copy);
    button(ui, x + 310, y, 48, "SWAP", false, .swap);
    g.rect(x + 372, y, 1, 22, style.edge);
    button(ui, x + 388, y, 54, "EQUAL", v.mode == .equal, .{ .mode = .equal });
    button(ui, x + 448, y, 66, "ATTACKS", v.mode == .attacks, .{ .mode = .attacks });
    // Give the new three-digit count room without moving Slice or the waveform.
    var left = x + 520;
    for (Kit.slice_counts) |n| {
        const width: i32 = if (n < 10) 12 else if (n < 100) 18 else 22;
        button(ui, left, y, width, style.print(&buf, "{d}", .{n}), n == v.pieces, .{ .pieces = n });
        left += width + 2;
    }
    ui.small(x + 668, y, 66, 22, "SLICE", style.drums, false, .{ .canyon = .slice });
    if (src) |pad| if (Session.sampler(pad)) |wolf| {
        if (wolf.latest != null and pad.get(0) == @backingInt(@import("drums").Wolf16.Source.own)) return waveform(ui, pad, s.history.count, x + 750, y - 3, d.w - 782);
    };
    g.text(.small, x + 750, y + 6, style.dim, style.fit("Drop a recording on a pad to slice", style.small(d.w - 782)));
}

fn drawTile(ui: *Ui, c: *const Clip, t: Tile, key: Cell, box: style.Area, playing: bool, selected: bool, muted: bool) void {
    const x = box.x;
    const y = box.y;
    const w = box.w;
    const h = box.h;
    const g = &ui.screen;
    const f = ui.canyon.field;
    const flat = ui.canyon.key_style == .chrono;
    const beat = if (flat) key.step % 4 == 0 else key.step % 8 < 4;
    const base: u32 = if (playing) 0x354b51 else if (selected) 0x392432 else if (beat) style.raised else style.panel;
    const ghost = t.ghost != 0;
    const accent: u32 = if (muted) style.dim else if (f == .note or f == .vel) ui.canyon.key_color.color(key.step % columns) else style.cv;
    g.rect(x, y, w, h, base);
    if (!flat) {
        g.rect(x, y, w, 1, style.edge);
        g.rect(x, y + h - 2, w, 2, style.deep);
        if (!muted and w > 9) g.rect(x + 3, y + 2, 5, 2, Screen.mix(base, accent, 1, 2));
    }
    if (t.note != null or ghost) {
        const n = if (t.note) |i| c.played[i] else Clip.Played{ .velocity = t.ghost, .start = 0, .length = ticks, .pitch = 0, .lane = lane };
        const val = Tracker.valueOf(ticks, n, if (f == .note) .vel else f);
        const extent = if (f == .length) 16 else Tracker.maximum(if (f == .note) .vel else f, ticks);
        const pixels = @as(i32, @intCast(@min(val, extent) * @as(u32, @intCast(w - 6)) / extent));
        const solid = t.note != null;
        const ink: u32 = if (solid and !flat) style.back else style.bright;
        if (flat) {
            g.rect(x, y, w, h, Screen.mix(base, accent, if (solid) 2 else 1, 5));
            if (solid) {
                g.frame(x, y, w, h, accent);
                g.rect(x + 2, y + 2, 4, 3, accent);
            }
            if (ghost) g.rect(x + w - 5, y + 2, 3, 3, accent);
        } else {
            const fill = Screen.mix(base, accent, if (solid) 106 + @as(u32, n.velocity) else 50, 240);
            g.rect(x, y, w, h - 2, fill);
            g.rect(x + 1, y, w - 2, 1, Screen.mix(fill, 0xffffff, 1, 4));
            if (ghost) g.frame(x, y, w, h, if (solid) style.cv else accent);
        }
        g.rect(x + 3, y + h - 4, @max(1, pixels), 2, if (solid and !flat) style.back else accent);
        var buf: [16]u8 = undefined;
        const word: []const u8 = switch (f) {
            .backwards => if (n.backwards) "REV" else "FWD",
            .condition => Clip.Played.conditions[n.condition],
            .chance_group => if (n.chance_group == 0) "–" else style.print(&buf, "G{d}", .{n.chance_group}),
            .note => if (n.condition != 0) Clip.Played.conditions[n.condition] else if (n.repeats > 1) style.print(&buf, "x{d}", .{n.repeats}) else if (n.backwards) "REV" else if (n.chance < 100) style.print(&buf, "{d}%", .{n.chance}) else "",
            else => style.print(&buf, "{d}", .{val}),
        };
        g.center(.small, x + @divTrunc(w, 2), y + @divTrunc(h, 2) - 1, ink, word, 0);
        if (t.extra or (solid and ghost)) g.text(.small, x + w - 9, y + 1, ink, "+");
    }
    if (playing) g.rect(x, y, w, 2, style.teal);
    ui.hit(x, y, w, h, .{ .canyon = .{ .cell = key } });
}

fn padGrid(ui: *Ui, s: *const Session, rack: *const Module, d: style.Area, solo: bool) void {
    const g = &ui.screen;
    const bank: usize = @intCast(@divTrunc(ui.canyon.first_row, Drum.bank));
    const Panel = @import("panel.zig");
    const sidebar: i32 = if (d.w >= 800 and d.h >= 302) 226 else 0;
    if (sidebar != 0) {
        const sx = d.x + d.w - sidebar;
        const sy = d.y + 92;
        const height = d.h - 140;
        g.rect(sx, sy, sidebar - 16, height, style.panel);
        g.rect(sx, sy, sidebar - 16, 3, style.drums);
        var text: [40]u8 = undefined;
        g.text(.body, sx + 12, sy + 10, style.bright, style.print(&text, "PAD {d}   /   MIDI {d}", .{ rack.chosen + 1, Drum.keyOf(rack.chosen) }));
        Panel.padEffects(ui, rack, sx + 12, sy + 33);
        if (height >= 196) {
            Panel.padSwitch(ui, rack, Drum.control(Drum.mute, rack.chosen), sx + 12, sy + 164, 86, 24, "MUTE");
            Panel.padSwitch(ui, rack, Drum.control(Drum.solo, rack.chosen), sx + 104, sy + 164, 92, 24, "SOLO");
        }
        if (height >= 264) {
            const src = s.patch.onPad(rack.id, rack.chosen);
            if (src != null and src.?.kind == .wolf16) {
                const wolf = src.?;
                g.text(.small, sx + 12, sy + 197, style.teal, "WOLF 16  /  ENVELOPE");
                for (0..4) |j| Panel.setting(ui, s, wolf, 6 + j, sx + 5 + @as(i32, @intCast(j)) * 50, sy + 213);
                if (height >= 329) {
                    Panel.setting(ui, s, wolf, 25, sx + 5, sy + 272);
                    Panel.setting(ui, s, wolf, 11, sx + 105, sy + 272);
                    Panel.setting(ui, s, wolf, 12, sx + 155, sy + 272);
                }
                if (height >= 388) {
                    Panel.setting(ui, s, wolf, 26, sx + 5, sy + 331);
                    Panel.setting(ui, s, wolf, 5, sx + 55, sy + 331);
                    Panel.setting(ui, s, wolf, 1, sx + 155, sy + 331);
                }
            } else {
                button(ui, sx + 12, sy + 209, 86, "< SYNTH", false, .synths);
                button(ui, sx + 104, sy + 209, 92, "SAMPLES", false, .samples);
                button(ui, sx + 12, sy + 237, 184, if (src == null) "OPEN EMPTY PAD" else "EDIT SOUND", false, .sound);
            }
        }
    }
    const height = d.h - 140;
    const rows: i32 = if (height >= 400) 8 else 4;
    const count: usize = @intCast(rows * 4);
    const start = @min(bank * Drum.bank, Drum.pads - count);
    const w = @divTrunc(d.w - sidebar - 90, 4);
    if (height < 96 or w < 45) return;
    Panel.overview(ui, s, rack, .{ .x = d.x + 16, .y = d.y + 93, .w = 57, .h = height - 4 }, start, count, rack.chosen);
    for (0..count) |i| {
        const row = rows - 1 - @as(i32, @intCast(i / 4));
        const x = d.x + 82 + @as(i32, @intCast(i % 4)) * w;
        const y = d.y + 92 + @divTrunc(row * height, rows);
        const h = @divTrunc((row + 1) * height, rows) - @divTrunc(row * height, rows);
        Panel.padTile(ui, s, rack, start + i, .{ .x = x, .y = y, .w = w - 6, .h = h - 4 }, rack.chosen, solo);
    }
}

fn clipCursor(ui: *Ui, s: *const Session, clip: ?*const Clip) ?u16 {
    const v = &ui.canyon;
    var play: ?u16 = null;
    if (clip) |c| {
        if (c.steps == 0) return null;
        if (s.where()) |tick| {
            play = @intCast((@as(u64, @intFromFloat(@max(0, tick))) / ticks) % c.steps);
            if (v.follow and ui.drag != .canyon) v.page = play.? / columns;
        }
        v.page = @min(v.page, (c.steps - 1) / columns);
    }
    return play;
}

/// The detached rack provides the bank selector. Keep the same field row,
/// paging, masks, gestures and cursor as the inline clip editor.
pub fn rackSteps(ui: *Ui, s: *const Session, rack: *const Module, a: style.Area) void {
    if (a.h < 116 or a.w < 580) return;
    const clip = if (s.slot()) |slot| &slot.clip else null;
    const play = clipCursor(ui, s, clip);
    const page = if (clip) |c| tiles(ui, s, rack, c, ui.canyon.page * columns) else null;
    DrumKeys.styleButtons(ui, a.x + 16, a.y + 4);
    DrumKeys.swatchRow(ui, a.x + 135, a.y + 6);
    // The regular editor has 31 more points above the field row and
    // 42 below the grid for sampler tools. Give this room to the table.
    const d = style.Area{ .x = a.x, .y = a.y - 31, .w = a.w, .h = a.h + 73 };
    stepTools(ui, s, rack, clip, d, true);
    table(ui, s, rack, clip, if (page) |*p| p else null, play, Ui.panel.anySolo(s, rack), d);
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const d = ui.areas().detail;
    const v = &ui.canyon;
    ui.within(.{ .x = d.x, .y = d.y + 25, .w = d.w, .h = d.h - 25 });
    defer ui.whole();
    g.rect(d.x, d.y + 25, d.w, d.h - 25, style.back);
    const rack = kitOf(ui, s) orelse {
        const x = d.x + @divTrunc(d.w, 2);
        const y = d.y + @divTrunc(d.h, 2);
        g.center(.body, x, y - 24, style.drums, "DRUM STATION", 1);
        g.center(.body, x, y, style.bright, "Choose a track with a drum rack.", 0);
        if (!s.time.front) ui.button(x - 84, y + 18, 168, "NEW DRUM TRACK", style.drums, false, .{ .canyon = .new_kit });
        return;
    };
    const clip = if (s.slot()) |slot| &slot.clip else null;
    const play = clipCursor(ui, s, clip);
    const any_solo = Ui.panel.anySolo(s, rack);
    if (v.box.on) return Box.draw(ui, s, rack, clip, play, any_solo, d);
    // A pad selected in the other window can be outside the displayed grid.
    // Preserve the two-bank layout when the new selection is already visible.
    if (v.pads) {
        const count: i32 = if (d.h >= 540) 32 else 16;
        const start = @min(@divTrunc(v.first_row, Drum.bank) * Drum.bank, Drum.pads - count);
        if (rack.chosen < start or rack.chosen >= start + count) v.first_row = rack.chosen / Drum.bank * Drum.bank;
    } else if (!v.modules) v.first_row = std.math.clamp(v.first_row, 0, Drum.pads - visibleRows(d.h));
    tools(ui, s, rack, clip, d);
    if (v.modules) return @import("drum_rack.zig").inlineRack(ui, s, rack, .{ .x = d.x, .y = d.y + 61, .w = d.w, .h = d.h - 61 });
    sampleTools(ui, s, rack, d);
    if (v.pads) return padGrid(ui, s, rack, d, any_solo);
    const page = if (clip) |c| tiles(ui, s, rack, c, v.page * columns) else null;
    table(ui, s, rack, clip, if (page) |*p| p else null, play, any_solo, d);
}
/// The pads as rows and the steps of a page as columns.
pub fn table(ui: *Ui, s: *const Session, rack: *const Module, clip: ?*const Clip, page: ?*const Page, play: ?u16, any_solo: bool, d: style.Area) void {
    const g = &ui.screen;
    const v = &ui.canyon;
    const x = d.x + 74;
    const left = x + 225;
    const width = d.w - 315;
    const y = d.y + 92;
    const base = v.page * columns;
    if (clip) |c| {
        if (sequenced(c)) {
            ui.small(x, y, 136, 22, "DRUMS TO NOTES", style.cv, false, .{ .canyon = .commit_drums });
        } else {
            g.text(.small, x + 4, y + 6, style.dim, "PAD    /    SOUND");
        }
        var buf: [12]u8 = undefined;
        for (0..columns) |i| {
            const step = base + @as(u16, @intCast(i));
            if (step >= c.steps) break;
            const mid = left + @divTrunc((2 * @as(i32, @intCast(i)) + 1) * width, columns * 2);
            g.center(.small, mid, y + 11, if (play == step) style.teal else if (i % 4 == 0) style.bright else style.dim, style.print(&buf, "{d}", .{step + 1}), 0);
        }
    } else if (!s.time.front) ui.small(x, y, 118, 22, "NEW CLIP", style.drums, false, .new_clip);
    g.center(.small, x + 180, y + 11, style.dim, "M", 0);
    g.center(.small, x + 208, y + 11, style.dim, "S", 0);

    const height = d.h - 164;
    const count = visibleRows(d.h);
    v.first_row = std.math.clamp(v.first_row, 0, Drum.pads - count);
    Ui.panel.overview(ui, s, rack, .{ .x = d.x + 14, .y = y + 26, .w = 52, .h = height - 4 }, @intCast(v.first_row), @intCast(count), rack.chosen);
    for (0..@intCast(count)) |row| {
        const i: i32 = @intCast(row);
        const pad: u8 = @intCast(v.first_row + i);
        const top = y + 26 + @divTrunc(i * height, count);
        const h = @divTrunc((i + 1) * height, count) - @divTrunc(i * height, count) - 3;
        const selected = rack.chosen == pad;
        const muted = rack.nearest(Drum.control(Drum.mute, pad)) != 0 or (any_solo and rack.nearest(Drum.control(Drum.solo, pad)) == 0);
        var name: [48]u8 = undefined;
        const sound = s.patch.onPad(rack.id, pad);
        var buf: [64]u8 = undefined;
        const mid = top + @divTrunc(h, 2);
        const ink: u32 = if (muted or sound == null) style.dim else if (selected) style.drums else style.bright;
        g.rect(x, top, 162, h, if (selected) 0x392432 else style.deep);
        g.rect(x, top, 3, h, if (selected) style.drums else style.edge);
        g.center(.small, x + 19, mid, ink, style.print(&buf, "{d:0>2}", .{pad + 1}), 0);
        g.text(.body, x + 36, mid - 7, ink, if (sound) |m| style.brief(&buf, Drum.padTitle(m, &name), 17) else "Empty");
        if (sound) |m| {
            const level = std.math.clamp(@as(f32, @bitCast(m.level.load(.monotonic))), 0, 1);
            g.rect(x + 3, top + h - 2, @intFromFloat(level * 159), 2, style.teal);
        }
        ui.hit(x, top, 162, h, .{ .pad = .{ .id = rack.id, .index = pad } });
        Ui.panel.padSwitch(ui, rack, Drum.control(Drum.mute, pad), x + 168, top, 24, h, "M");
        Ui.panel.padSwitch(ui, rack, Drum.control(Drum.solo, pad), x + 196, top, 24, h, "S");
        if (clip) |c| for (0..columns) |j| {
            const step = base + @as(u16, @intCast(j));
            if (step >= c.steps) break;
            const col: i32 = @intCast(j);
            const start = left + @divTrunc(col * width, columns);
            const end = left + @divTrunc((col + 1) * width, columns);
            const box = style.Area{ .x = start + @as(i32, if (j % 4 == 0) 5 else 1), .w = end - start - @as(i32, if (j % 4 == 0) 7 else 3), .y = top, .h = h };
            drawTile(ui, c, page.?[pad][j], .{ .pad = pad, .step = step }, box, play == step, selected, muted);
        };
    }
}
