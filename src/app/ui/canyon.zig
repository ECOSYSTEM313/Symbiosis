//! One pad per row, one sixteenth per column. All hits live in the open clip.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Kit = @import("../canyon.zig");
const Drum = @import("../../rack/drum.zig");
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
    open: u32,
    bank: Ui.Setting,
    fx_move: Ui.Setting,
    sound,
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
    id: u32,
    rack: u32,
    first: Cell,
    last: u16,
    field: Field,
    y: i32,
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
field: Field = .note,
page: u16 = 0,
follow: bool = true,
first_row: i32 = 0,
pads: bool = false,
synths_first: bool = false,
destination: u8 = 1,
mode: Kit.Mode = .equal,
pieces: u8 = 4,
pending: ?Request = null,
preview: ?Preview = null,
box: Box = .{},

// In a layered patch, the button on a rack must edit that exact rack.
pub fn kitOf(ui: *const Ui, s: *const Session) ?*const Module {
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
    if (ui.canyon.pending != null) return "Confirm replaces the indicated pads. Undo restores the previous kit.";
    if (ui.canyon.box.on) return "SHIFT shows what else a button does. MENU writes the project for the box. STEPS goes back.";
    if (browsing(ui)) return if (ui.canyon.synths_first) "Drag a drum synth onto a pad or any step in its row." else "Click to preview. Drag to a pad or double-click to load the selected pad.";
    if (ui.canyon.pads) return "Tap to play. PAD SOUND opens the controls. STEPS returns to the sequencer.";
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

pub fn wheel(ui: *Ui, s: *Session, dy: i32) void {
    if (ui.canyon.box.on or dy == 0) return;
    if (ui.canyon.pads) {
        const rack = kitOf(ui, s) orelse return;
        const bank = std.math.clamp(@divTrunc(ui.canyon.first_row, Drum.bank) + std.math.sign(dy), 0, Drum.banks - 1);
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
        .open => |id| return open(ui, s, id),
        .fx_move => |target| {
            const m = s.patch.find(target.id) orelse return;
            if (m.kind != .drums or target.index >= Drum.slots or twice) return;
            const a = Drum.insert(m.chosen, target.index);
            const b = Drum.insert(m.chosen, if (target.index == 0) 1 else target.index - 1);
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
            m.chosen = @intCast(start + m.chosen % Drum.bank);
            v.first_row = @intCast(start);
            if (!v.pads and ui.low and ui.tab == .canyon)
                v.first_row = @max(v.first_row, @as(i32, m.chosen) + 1 - visibleRows(ui.areas().detail.h));
            v.destination = @intCast(start + (m.chosen + 1) % Drum.bank);
            v.pending = null;
            return;
        },
        .sound => {
            const m = kitOf(ui, s) orelse return;
            if (ui.navigationBlocked()) return;
            ui.visit(s, .grid);
            ui.low = true;
            ui.tab = .devices;
            ui.show(s, m.id);
            return;
        },
        .box => |what| return Box.press(ui, s, what, twice),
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
        .open, .new_kit, .samples, .synths, .bank, .fx_move, .sound, .box => unreachable,
        .pads => {
            v.pads = !v.pads;
            v.first_row = @divTrunc(v.first_row, Drum.bank) * Drum.bank;
            if (!v.pads) {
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
    if (!sequenced(c)) return;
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

fn first(rack: *const Module, c: *const Clip, key: Cell) ?usize {
    for (c.notes(), 0..) |n, i| {
        if (n.start / ticks > key.step) break;
        if (n.lane == lane and n.start / ticks == key.step and Drum.padFor(rack, n.pitch) == key.pad) return i;
    }
    return null;
}

pub fn paint(ui: *Ui, s: *const Session, c: *Clip, key: Cell, erase: bool) bool {
    const rack = kitOf(ui, s) orelse return false;
    if (key.step >= c.steps) return false;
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
    if (key.step >= c.steps or key.pad >= Drum.pads) return;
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
    const c = &(s.slot() orelse return).clip;
    if (c.id != g.id or (kitOf(ui, s) orelse return).id != g.rack) return;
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
fn tools(ui: *Ui, m: *const Module, c: ?*const Clip, d: style.Area) void {
    const v = &ui.canyon;
    const g = &ui.screen;
    const y = d.y + 34;
    g.rect(d.x + 16, y + 2, 4, 18, style.drums);
    g.text(.body, d.x + 28, y + 4, style.bright, "DRUM STATION");
    const right = d.x + d.w - 16;
    for (0..Drum.banks) |b| {
        const active = @divTrunc(v.first_row, Drum.bank) == b;
        button(ui, d.x + 139 + @as(i32, @intCast(b)) * 26, y, 23, &.{'A' + @as(u8, @intCast(b))}, active, .{ .bank = .{ .id = m.id, .index = b } });
    }
    button(ui, d.x + 356, y, 69, "PAD SOUND", false, .sound);
    button(ui, d.x + 430, y, 77, if (v.pads) "STEPS" else "PAD GRID", v.pads, .pads);
    button(ui, d.x + 512, y, 44, "BOX", false, .{ .box = .view });
    button(ui, right - 406, y, 64, "SYNTHS", browsing(ui) and v.synths_first, .synths);
    button(ui, right - 337, y, 64, "SAMPLES", browsing(ui) and !v.synths_first, .samples);
    ui.small(right - 268, y, 64, 22, "FOLDERS", style.teal, false, .{ .preferences = .{ .page = .drums } });
    if (v.pads) {
        g.text(.body, d.x + 18, y + 34, style.dim, "Drop samples for Wolf 16 or drag in a synth. Scroll banks. Tap a pad to play.");
    } else if (c) |clip| {
        const labels = fields;
        var x = d.x + 16;
        for (labels) |item| {
            const w: i32 = @intCast(item[1].len * 6 + 21);
            button(ui, x, y + 28, w, item[1], v.field == item[0], .{ .field = item[0] });
            x += w + 5;
        }
        var buf: [24]u8 = undefined;
        button(ui, right - 192, y, 60, "FOLLOW", v.follow, .follow);
        button(ui, right - 122, y, 24, "<", false, .{ .page = -1 });
        g.center(.small, right - 61, y + 11, style.bright, style.print(&buf, "{d} / {d}", .{ v.page + 1, (clip.steps + columns - 1) / columns }), 0);
        button(ui, right - 24, y, 24, ">", false, .{ .page = 1 });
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
    const base: u32 = if (playing) 0x354b51 else if (selected) 0x392432 else if (key.step % 8 < 4) style.raised else style.panel;
    const ghost = t.ghost != 0;
    const accent: u32 = if (muted) style.dim else if (f == .note or f == .vel) style.drums else style.cv;
    g.rect(x, y, w, h, base);
    if (t.note != null or ghost) {
        const n = if (t.note) |i| c.played[i] else Clip.Played{ .velocity = t.ghost, .start = 0, .length = ticks, .pitch = 0, .lane = lane };
        const val = Tracker.valueOf(ticks, n, if (f == .note) .vel else f);
        const extent = if (f == .length) 16 else Tracker.maximum(if (f == .note) .vel else f, ticks);
        const pixels = @as(i32, @intCast(@min(val, extent) * @as(u32, @intCast(w - 6)) / extent));
        const solid = t.note != null;
        const ink: u32 = if (solid) style.back else style.bright;
        g.rect(x, y, w, h, Screen.mix(base, accent, if (solid) 65 + @as(u32, n.velocity) else 50, 200));
        if (ghost) g.frame(x, y, w, h, if (solid) style.cv else accent);
        g.rect(x + 3, y + h - 4, @max(1, pixels), 2, if (solid) style.back else accent);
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
    if (playing) g.frame(x, y, w, h, style.teal);
    ui.hit(x, y, w, h, .{ .canyon = .{ .cell = key } });
}

fn padGrid(ui: *Ui, s: *const Session, rack: *const Module, d: style.Area, solo: bool) void {
    const g = &ui.screen;
    const bank: u8 = @intCast(@divTrunc(ui.canyon.first_row, Drum.bank));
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
    const w = @divTrunc(d.w - sidebar - 24, 4);
    const h = @divTrunc(d.h - 132, 4);
    if (h < 10) return;
    // Low keys at the lower left, like a 4 by 4 controller.
    for (0..Drum.bank) |i| {
        const pad: u8 = bank * Drum.bank + @as(u8, @intCast(i));
        const x = d.x + 16 + @as(i32, @intCast(i % 4)) * w;
        const y = d.y + 92 + @as(i32, @intCast(3 - i / 4)) * h;
        var name: [48]u8 = undefined;
        const voice = s.patch.onPad(rack.id, pad);
        const is_solo = rack.nearest(Drum.control(Drum.solo, pad)) != 0;
        const muted = rack.nearest(Drum.control(Drum.mute, pad)) != 0 or (solo and !is_solo);
        const chosen = rack.chosen == pad;
        const accent: u32 = if (is_solo) style.cv else if (chosen) style.drums else if (voice == null or muted) style.edge else style.teal;
        const ink: u32 = if (muted or voice == null) style.dim else style.bright;
        const mid = y + @divTrunc(h - 7, 2);
        var buf: [64]u8 = undefined;
        g.rect(x, y, w - 8, h - 7, if (chosen) 0x392432 else if (voice != null) style.panel else style.deep);
        g.frame(x, y, w - 8, h - 7, if (chosen) style.drums else style.edge);
        g.rect(x, y, 4, h - 7, accent);
        g.text(.body, x + 16, mid - 7, if (chosen) style.drums else ink, style.print(&buf, "{d:0>2}", .{pad + 1}));
        g.text(.body, x + 49, mid - 7, ink, if (voice) |m| style.brief(&buf, Drum.padTitle(m, &name), @intCast(@max(4, @divTrunc(w - 68, 8)))) else if (w >= 160) "+ Drop sound" else "+ Load");
        if (h >= 78) {
            g.text(.small, x + 16, y + 10, style.dim, style.print(&buf, "KEY {d}", .{Drum.keyOf(pad)}));
            g.text(.small, x + w - 56, y + 10, style.dim, if (muted) "MUTE" else if (is_solo) "SOLO" else if (voice) |m| switch (m.kind) {
                .wolf16 => "WOLF",
                .drumskin => "SKIN",
                .mantis, .locust => "CHIP",
                .taiga, .cinder => "WARM",
                .razorbill => "FM",
                .pulsar_kick, .pulsar_snare => "FM",
                .dust_kick, .dust_hat, .dust_snare => "DUST",
                else => "SYNTH",
            } else "");
        }
        if (h >= 65) for (0..Drum.slots) |j| {
            const active = rack.nearest(Drum.insert(pad, j)) != 0;
            g.rect(x + 16 + 13 * @as(i32, @intCast(j)), y + h - 20, 10, 3, if (active) style.teal else style.edge);
        };
        if (voice) |m| {
            const level = std.math.clamp(@as(f32, @bitCast(m.level.load(.monotonic))), 0, 1);
            g.rect(x + 4, y + h - 11, @intFromFloat(level * @as(f32, @floatFromInt(w - 12))), 4, style.teal);
        }
        ui.hit(x, y, w - 8, h - 7, .{ .pad = .{ .id = rack.id, .index = pad } });
    }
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
    var play: ?u16 = null;
    if (clip) |c| {
        if (s.where()) |tick| {
            play = @intCast((@as(u64, @intFromFloat(@max(0, tick))) / ticks) % c.steps);
            if (v.follow and ui.drag != .canyon) v.page = play.? / columns;
        }
        v.page = @min(v.page, (c.steps - 1) / columns);
    }
    var any_solo = false;
    for (0..Drum.pads) |i| if (rack.nearest(Drum.control(Drum.solo, i)) != 0 and s.patch.onPad(rack.id, @intCast(i)) != null) {
        any_solo = true;
        break;
    };
    if (v.box.on) return Box.draw(ui, s, rack, clip, play, any_solo, d);
    tools(ui, rack, clip, d);
    sampleTools(ui, s, rack, d);
    if (v.pads) return padGrid(ui, s, rack, d, any_solo);
    const page = if (clip) |c| tiles(ui, s, rack, c, v.page * columns) else null;
    table(ui, s, rack, clip, if (page) |*p| p else null, play, any_solo, d);
}
/// The pads as rows and the steps of a page as columns.
pub fn table(ui: *Ui, s: *const Session, rack: *const Module, clip: ?*const Clip, page: ?*const Page, play: ?u16, any_solo: bool, d: style.Area) void {
    const g = &ui.screen;
    const v = &ui.canyon;
    const x = d.x + 16;
    const left = x + 225;
    const width = d.w - 257;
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
