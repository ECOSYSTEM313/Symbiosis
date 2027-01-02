//! The session: tracks side by side with their clips, their effects and the
//! mixer, then the returns and the master with the scenes. The tracks of a group
//! have its color around them, or only the group shows, with a mark for each clip.
const std = @import("std");
const chrono = @import("clip");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Outlets = @import("../outlets.zig");
const Recorder = @import("../recorder.zig");
const Label = @import("../../rack/label.zig");
const Module = @import("../../rack/module.zig");
const Mix = Ui.Mix;
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const Theme = @import("theme/root.zig");
const Keycap = @import("keycap.zig");
const panel = @import("panel.zig");
const Map = @import("map.zig");
const Groups = Session.Groups;
const Area = style.Area;
const fit = style.fit;

pub const step = 112;
const wide = step - 4;
const master_w = 96;
pub const row = 24;
const key_h = row - 2;
const launch_w = 22;
const mixer_foot = 25;
const mixer_gap = 4;
const dial_top = 2;
pub const slot = 19;
/// Effects in sight below each track.
pub const seen = 4;
/// The bare part behind the tracks. What is dropped on it gets a new track.
const bare = 148;

/// Where the parts of the grid are.
pub const Shape = struct {
    /// The tracks and returns, without the master.
    area: Area,
    rows: i32,
    cells: i32,
    stops: i32,
    /// None in a low window.
    slots: ?i32,
    levels: i32,
    tall: i32,
};
pub fn shape(ui: *const Ui) Shape {
    const m = ui.areas().main;
    const head = 34;
    // Three rows for pan and a bank of four sends leave eight full scenes
    // above the mixer with the default clip editor open.
    const least = dial_top + 3 * 38 + mixer_foot + mixer_gap;
    const with: i32 = if (m.h >= 430) seen * slot + 6 else 0;
    const rows = std.math.clamp(@divTrunc(m.h - head - 27 - with - least, row), 1, Session.scenes);
    const stops = m.y + head + rows * row;
    const levels = stops + 27 + with;
    return .{ .area = .{ .x = m.x, .y = m.y, .w = m.w - master_w, .h = m.h }, .rows = rows, .cells = m.y + head, .stops = stops, .slots = if (with > 0) stops + 27 else null, .levels = levels, .tall = @min(220, m.y + m.h - levels - mixer_gap) };
}
/// How many tracks show before this one.
fn seenBefore(s: *const Session, i: usize) i32 {
    var n: i32 = 0;
    for (0..i) |k| n += @intFromBool(!Groups.hidden(s, k));
    return n;
}
/// How wide everything is that scrolls sideways.
pub fn total(s: *const Session) i32 {
    return 8 + bare + step * seenBefore(s, s.strips.items.len);
}
/// The left edge of a track, or of the one that it hides in. Returns stand at the right
/// if there is room.
pub fn left(ui: *const Ui, s: *const Session, i: usize) i32 {
    const a = shape(ui).area;
    const k = if (i < s.strips.items.len) Groups.shown(s, i) else i;
    const x = a.x + 8 + seenBefore(s, k) * step - ui.grid_x;
    return if (k < Groups.tracks(s)) x else x + bare + @max(0, a.w - total(s));
}
/// Between the last track and the first return.
pub fn free(ui: *const Ui, s: *const Session) Area {
    const p = shape(ui);
    const from = p.area.x + 8 + seenBefore(s, Groups.tracks(s)) * step - ui.grid_x;
    return .{ .x = from, .y = p.area.y + 4, .w = bare - 4 + @max(0, p.area.w - total(s)), .h = p.levels + p.tall - p.area.y - 4 };
}
pub fn cellAt(ui: *const Ui, s: *const Session, spot: Session.Spot) Area {
    const p = shape(ui);
    return .{ .x = left(ui, s, spot.strip), .y = p.cells + (@as(i32, @intCast(spot.scene)) - ui.scene) * row, .w = wide, .h = key_h };
}
pub fn colorAt(s: *const Session, i: usize) u32 {
    return if (i < s.strips.items.len) style.tracks[s.strips.items[i].number] else style.bright;
}
/// Everything of one track, or of the master.
pub fn column(ui: *const Ui, s: *const Session, i: usize) Area {
    const p = shape(ui);
    const x = if (i == s.strips.items.len) p.area.x + p.area.w + 4 else left(ui, s, i);
    return .{ .x = x, .y = p.area.y + 4, .w = if (i == s.strips.items.len) master_w - 8 else wide, .h = p.levels + p.tall - p.area.y - 4 };
}

/// The edges of a track, where another one can go.
pub fn lineBefore(ui: *const Ui, s: *const Session, i: usize) Area {
    const c = column(ui, s, i);
    return .{ .x = c.x - 4, .y = c.y, .w = 3, .h = c.h };
}
pub fn lineBehind(ui: *const Ui, s: *const Session, i: usize) Area {
    const c = column(ui, s, i);
    return .{ .x = c.x + c.w + 1, .y = c.y, .w = 3, .h = c.h };
}

pub fn scroll(ui: *Ui, s: *const Session, dx: i32, rows_down: i32) void {
    const p = shape(ui);
    ui.grid_x = std.math.clamp(ui.grid_x + dx, 0, @max(0, total(s) - p.area.w));
    ui.scene = std.math.clamp(ui.scene + rows_down, 0, Session.scenes - p.rows);
}
/// Brings the open place into sight.
pub fn reveal(ui: *Ui, s: *const Session) void {
    const p = shape(ui);
    scroll(ui, s, 0, 0);
    const x = left(ui, s, s.open.strip);
    if (x < p.area.x + 8) scroll(ui, s, x - p.area.x - 8, 0) else if (x + step > p.area.x + p.area.w) scroll(ui, s, x + step - p.area.x - p.area.w, 0);
    const scene: i32 = @intCast(s.open.scene);
    if (scene < ui.scene) ui.scene = scene else if (scene >= ui.scene + p.rows) ui.scene = scene - p.rows + 1;
}

/// Walk visible strips once. Calling left() for each channel would count
/// the same preceding tracks repeatedly in a large session.
const Columns = struct {
    next_x: i32,
    gap: i32,

    fn init(ui: *const Ui, area: Area, space: Area) Columns {
        return .{ .next_x = area.x + 8 - ui.grid_x, .gap = space.w + 4 };
    }

    fn take(c: *Columns, strip: *const Session.Strip) i32 {
        if (strip.sort() == .back) {
            c.next_x += c.gap;
            c.gap = 0;
        }
        const x = c.next_x;
        c.next_x += step;
        return x;
    }
};

pub fn wheel(ui: *Ui, s: *const Session, x: i32, y: i32, dx: i32, dy: i32) void {
    const p = shape(ui);
    if (@abs(dx) > @abs(dy)) return scroll(ui, s, dx, 0);
    const on_slots = if (p.slots) |top| y >= top and y < top + seen * slot else false;
    ui.turned += dy;
    const lines = @divTrunc(ui.turned, if (on_slots) @as(i32, slot) else row);
    if (lines == 0) return;
    ui.turned = 0;
    if (on_slots) {
        var columns = Columns.init(ui, p.area, free(ui, s));
        const over: ?usize = if (x >= p.area.x + p.area.w + 4) s.strips.items.len else for (s.strips.items, 0..) |*strip, i| {
            if (Groups.hidden(s, i)) continue;
            const at = columns.take(strip);
            if (x >= at and x < at + step) break i;
        } else null;
        // Drawing brings it back if it went too far.
        if (over) |i| ui.slot_tops[i] = @intCast(@max(0, @as(i32, @intCast(ui.slot_tops[i])) + lines));
    } else if (y < p.stops) scroll(ui, s, 0, lines);
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const p = shape(ui);
    const m = ui.areas().main;
    g.rect(m.x, m.y, m.w, m.h, style.deep);
    scroll(ui, s, 0, 0);
    ui.within(p.area);
    const f = free(ui, s);
    drawFree(ui, f);
    const returns = Mix.returnSlots(s);
    const first = ui.mix.firstSend();
    var slots: [Mix.send_rows]usize = undefined;
    var count: usize = 0;
    for (returns[first..][0..Mix.send_rows], first..) |active, k| if (active) {
        slots[count] = k;
        count += 1;
    };
    var columns = Columns.init(ui, p.area, f);
    for (s.strips.items, 0..) |*strip, i| {
        if (Groups.hidden(s, i)) continue;
        const x = columns.take(strip);
        if (x > p.area.x + p.area.w) break;
        if (Groups.holds(s, i)) drawBand(ui, s, i, x, &p);
        if (x + wide < p.area.x) continue;
        drawTrack(ui, s, strip, i, x, &p, slots[0..count]);
    }
    ui.whole();
    Ui.Surfaces.draw(ui, s);
    drawMaster(ui, s, &p, &returns);
    if (total(s) > p.area.w) {
        const long = @divTrunc(p.area.w * p.area.w, total(s));
        g.rect(p.area.x + @divTrunc((p.area.w - long) * ui.grid_x, total(s) - p.area.w), m.y + m.h - 3, long, 3, style.edge);
    }
}
fn drawFree(ui: *Ui, f: Area) void {
    const g = &ui.screen;
    ui.hit(f.x, f.y, f.w, f.h, .fresh);
    const mid = f.x + @divTrunc(f.w, 2);
    for ([_][]const u8{ "+ MIDI", "+ AUDIO", "+ GROUP", "+ RETURN" }, [_]u32{ style.teal, style.audio, style.bright, style.dim }, [_]Session.Kind{ .midi, .audio, .group, .back }, 0..) |label, color, kind, k| {
        ui.button(mid - 52, f.y + @as(i32, @intCast(k)) * 31, 104, label, color, false, .{ .add_track = kind });
    }
    if (f.h >= 236) {
        g.center(.small, mid, f.y + 143, style.dim, "Drop devices and", 0);
        g.center(.small, mid, f.y + 157, style.dim, "sounds here for", 0);
        g.center(.small, mid, f.y + 171, style.dim, "a new track", 0);
    }
    if (f.h < 166) return;
    const y = f.y + @as(i32, if (f.h >= 236) 212 else 142);
    g.center(.small, mid, y - 13, style.dim, "CLIP STYLE", 1);
    for ([_]Theme.faces.Face{ .outline, .solid }) |face| {
        const outline = face == .outline;
        const a = Area{ .x = if (outline) mid - 58 else mid + 6, .y = y, .w = if (outline) 60 else 52, .h = 22 };
        const active = ui.look.skin().parts.face == face;
        const edge: u32 = if (active) style.teal else style.edge;
        const fill: u32 = if (outline) style.deep else if (active) style.teal else style.raised;
        const text: u32 = if (!active) style.dim else if (outline) style.teal else style.back;
        Keycap.box(g, a, 4, fill, edge);
        g.center(.small, a.x + @divTrunc(a.w, 2), y + 11, text, Theme.faces.Face.names[@backingInt(face)], 0);
        ui.hit(a.x, a.y, a.w, a.h, .{ .look = .{ .clip_face = face } });
    }
}
/// A line above the tracks of a group, and its color between them.
fn drawBand(ui: *Ui, s: *const Session, i: usize, x: i32, p: *const Shape) void {
    const g = &ui.screen;
    var w: i32 = wide;
    for (i + 1..Groups.end(s, i)) |k| if (!Groups.hidden(s, k)) {
        w += step;
    };
    if (x + w < p.area.x) return;
    const color = colorAt(s, i);
    g.rect(x - 2, p.area.y, w + 4, p.levels + p.tall + 2 - p.area.y, Screen.mix(style.deep, color, 1, 7));
    g.rect(x, p.area.y, w, 3, color);
}
fn drawTrack(ui: *Ui, s: *const Session, strip: *const Session.Strip, i: usize, x: i32, p: *const Shape, sends: []const usize) void {
    const g = &ui.screen;
    const color = colorAt(s, i);
    const chosen = ui.picked(s) & Session.bit(i) != 0;
    const y = p.area.y + 4;
    const back = strip.sort() == .back;
    const holds = Groups.holds(s, i);
    g.rim(x + 2, y, wide - 4, 26, color);
    Keycap.round(g, .{ .x = x, .y = y, .w = wide, .h = 26 }, 4, if (chosen) color else Screen.mix(style.panel, color, 1, 6));
    g.rect(x + 3, y, wide - 6, 2, color);
    var buf: [Label.room + 8]u8 = undefined;
    const naming = ui.typing == .track and ui.typing.track == i;
    const name = if (naming) style.print(&buf, "{s}_", .{ui.text.text()}) else s.title(i, &buf);
    const cross = chosen and i == s.open.strip and !naming and (back or Groups.tracks(s) > 1);
    const midi = strip.sort() == .midi and !naming and !holds;
    const more: i32 = if (holds) 12 else if (midi) 17 else 0;
    g.text(.body, x + 7 + more, y + 7, if (chosen) style.back else color, fit(name, style.body(wide - more - (if (cross) @as(i32, 26) else 12) - (if (Groups.below(s, i) != null) @as(i32, 14) else 0))));
    ui.profile.bar(ui, i, x + 4, y + 22, wide - 8);
    ui.hit(x, y, wide, 26, .{ .header = i });
    if (midi) Ui.Mix.Hardware.arrow(ui, s, i, x, y + 1, if (chosen) style.back else color, false);
    if (holds) {
        style.arrow(g, x + 10, y + 14, !Groups.folded(s, i), if (chosen) style.back else color);
        ui.hit(x, y, 19, 26, .{ .fold_track = i });
    }
    if (Groups.below(s, i) != null) Ui.Ice.flake(g, x + wide - if (cross) @as(i32, 28) else 11, y + 14, if (chosen) style.back else style.cv);
    if (cross) {
        g.center(.body, x + wide - 11, y + 14, style.back, "×", 0);
        ui.hit(x + wide - 20, y, 20, 26, .{ .remove_track = i });
    }
    if (back) {
        for (0..@intCast(p.rows)) |k| Keycap.round(g, .{ .x = x, .y = p.cells + @as(i32, @intCast(k)) * row, .w = wide, .h = key_h }, 4, 0x141720);
        ui.hit(x, p.cells, wide, p.rows * row, .{ .header = i });
    } else {
        for (0..@intCast(p.rows)) |k| drawCell(ui, s, .{ .strip = i, .scene = k + @as(usize, @intCast(ui.scene)) }, x, p.cells + @as(i32, @intCast(k)) * row, color);
        // Whoever leads others stops them all.
        var plays = false;
        var lined = false;
        var runs = false;
        for (s.strips.items[i..Groups.end(s, i)], i..) |*one, k| {
            plays = plays or one.launched != null;
            lined = lined or s.follows(k);
            runs = runs or s.follows(k) and one.current()[0] != 0;
        }
        Keycap.box(g, .{ .x = x, .y = p.stops, .w = wide, .h = row }, 4, style.deep, style.edge);
        // Without a clip of the grid, the timeline may have something for it.
        if (lined and !plays) g.center(.small, x + wide / 2, p.stops + 11, if (runs and s.engine.playing.load(.monotonic)) color else style.dim, "TIMELINE", 0) else g.center(.small, x + wide / 2, p.stops + 11, if (plays) style.bright else style.edge, "■", 0);
        ui.hit(x, p.stops, wide, row, .{ .stop = i });
        if (Groups.astray(s, i)) ui.small(x + wide - 25, p.stops + 3, 22, 17, "←", style.cv, true, .{ .timeline = .{ .back = i } });
        if (strip.launched != null) if (s.progress(.{ .strip = i, .scene = strip.launched.? })) |t| {
            const long: f64 = @floatFromInt(strip.clips[strip.launched.?].?.length());
            g.rect(x + 4, p.stops + row - 4, @intFromFloat(@mod(t, long) / long * (wide - 8)), 2, color);
        };
    }
    if (p.slots) |top| drawSlots(ui, s, i, x, top, wide);
    drawLevels(ui, s, strip, i, x, p, if (back) &.{} else sends);
}
pub const clipName = Session.clipName;
pub const styleName = Session.styleName;
pub const Look = enum { empty, idle, plays, waits };
/// A group shows what the clips of its tracks do, and so does whoever else is folded.
pub fn look(s: *const Session, spot: Session.Spot) Look {
    var most = Look.empty;
    const last = if (several(s, spot.strip)) Groups.end(s, spot.strip) else spot.strip + 1;
    for (spot.strip..last) |i| most = @fromBackingInt(@max(@backingInt(most), @backingInt(alone(s, .{ .strip = i, .scene = spot.scene }))));
    return most;
}
fn alone(s: *const Session, spot: Session.Spot) Look {
    if (s.at(spot) == null) return .empty;
    if (s.strips.items[spot.strip].launched != spot.scene) return .idle;
    if (s.waits(spot.strip)) return .waits;
    return if (s.engine.playing.load(.monotonic)) .plays else .idle;
}
/// The places of this track stand for those of others.
fn several(s: *const Session, i: usize) bool {
    return s.strips.items[i].group or Groups.folded(s, i);
}
/// The clips that hide behind a place, a mark for each.
fn drawMarks(ui: *Ui, s: *const Session, spot: Session.Spot, a: Area) void {
    const last = Groups.end(s, spot.strip);
    const own: usize = @intFromBool(s.strips.items[spot.strip].group or s.at(spot) != null);
    const first = spot.strip + own;
    if (first == last) return;
    // Many tracks can hide behind one pad. Divide the available pixels,
    // letting marks coincide before they spill into the next column.
    const count: i32 = @intCast(last - first);
    const pixels = @min(a.w, count * 14) * Screen.scale;
    for (first..last, 0..) |i, n| {
        const c = s.at(.{ .strip = i, .scene = spot.scene }) orelse continue;
        const state = alone(s, .{ .strip = i, .scene = spot.scene });
        const color = if (c.recording()) style.red else colorAt(s, i);
        const lit = state == .plays or state == .waits and @mod(ui.beats, 1) < 0.5;
        const k: i32 = @intCast(n);
        const from = @divTrunc(k * pixels, count);
        const by = @divTrunc((k + 1) * pixels, count) - from;
        ui.screen.fine(a.x * Screen.scale + from, a.y * Screen.scale, @max(1, by - @min(4, @divTrunc(by, 2))), a.h * Screen.scale, if (lit) color else Screen.mix(style.panel, color, 4, 8));
    }
}

/// One key, with the launch lamp on the left and the skin's clip face
/// behind the name. The outline remains visible around either part.
const Key = struct {
    state: Look,
    selected: ?u32,
    face: Theme.faces.Face = .tinted,
    quiet: bool = false,
    record: bool = false,
    blink: bool = false,

    fn label(k: Key, g: *Screen, x: i32, y: i32, on: u32, str: []const u8) void {
        if (k.face == .outline) g.litText(.small, x, y, on, str) else g.text(.small, x, y, on, str);
    }

    // Clip colors can be user-chosen. Retain their hue where possible and
    // use the skin's own text color before falling back to black or white.
    fn lettering(hue: u32, bed: u32, text: u32, lit: bool) u32 {
        const lit_hue = Screen.mix(hue, text, if (lit) 3 else 1, 8);
        if (Screen.Ink.contrast(lit_hue, bed) >= 4.5) return lit_hue;
        const stronger = Screen.mix(hue, text, 5, 8);
        return if (Screen.Ink.contrast(stronger, bed) >= 4.5) stronger else Theme.faces.on(bed);
    }

    /// Return the final text color, already matched to the dyed face.
    fn paint(k: Key, g: *Screen, x: i32, y: i32, color: u32) u32 {
        const a = Area{ .x = x, .y = y, .w = wide, .h = key_h };
        const plays = k.state == .plays;
        const waits = k.state == .waits;
        const hue = g.dyed(if (k.quiet) style.dim else color);
        const lamp = if (k.record) g.dyed(style.red) else if (waits) g.dyed(style.cv) else hue;
        const panel_color = g.dyed(if (k.face == .outline) style.deep else style.panel);
        const text = g.dyed(style.bright);
        const edge = if (k.selected) |c| g.dyed(c) else lamp;
        const ink = g.bare();
        defer g.ink = ink;

        // Confine the outline to the two points between rows. The lamp
        // adds a second pool of light inside the launch button.
        const edging = g.edging;
        g.edging.deep = @min(edging.deep, row - key_h);
        g.rim(x + 1, y, wide - 2, key_h, edge);
        g.edging = edging;
        const lit = plays or (waits and k.blink);
        const cx = x + launch_w / 2;
        const cy = y + key_h / 2;
        if (k.face == .outline) {
            const on = lettering(hue, panel_color, text, lit);
            const mark = if (lamp == hue) on else lettering(lamp, panel_color, text, lit);
            const stroke = if (Screen.Ink.contrast(edge, panel_color) >= 3) edge else mark;
            const border = if (lit or k.selected != null) stroke else Screen.mix(panel_color, stroke, 7, 8);
            Keycap.box(g, a, 4, panel_color, border);
            // Light just the inner edge. The center stays the color of the
            // session well even for playing and selected clips.
            if (edging.light > 0) {
                const inner = Screen.mix(panel_color, stroke, if (lit) 2 else 1, 8);
                g.rect(x + 4, y + 1, wide - 8, 1, inner);
                g.rect(x + 4, y + key_h - 2, wide - 8, 1, inner);
            }
            g.rect(x + launch_w - 1, y + 4, 1, key_h - 8, Screen.mix(panel_color, lamp, if (lit) 6 else 3, 8));
            if (lit) Keycap.box(g, .{ .x = cx - 8, .y = cy - 8, .w = 16, .h = 16 }, 3, panel_color, mark);
            if (edging.light != 0) {
                const power = @min(0.46, @as(f32, @floatFromInt(edging.light)) / (if (lit) @as(f32, 160) else 330));
                g.glow(@floatFromInt(cx * Screen.scale), @floatFromInt(cy * Screen.scale), 10 * Screen.scale, lamp, power);
            }
            g.litCenter(.body, cx + @as(i32, @intFromBool(!k.record)), cy, mark, if (k.record) "●" else "▶");
            return on;
        }
        const border = if (k.selected != null or lit) edge else Screen.mix(panel_color, edge, 5, 8);
        const bed = Screen.mix(panel_color, hue, if (k.quiet) 1 else if (plays) 5 else 2, 16);
        Keycap.box(g, a, 4, bed, border);
        const cap = Area{ .x = x + launch_w, .y = y + 2, .w = wide - launch_w - 2, .h = key_h - 4 };
        const lift: u32 = if (k.quiet) 3 else if (plays) 5 else 2;
        const on = switch (k.face) {
            .solid, .block => blk: {
                const fill = Screen.mix(hue, 0xffffff, if (k.face == .solid) lift else lift / 2, 8);
                Keycap.round(g, cap, 2, fill);
                g.fine((cap.x + 2) * Screen.scale, cap.y * Screen.scale, (cap.w - 4) * Screen.scale, 1, Screen.mix(fill, 0xffffff, 3, 8));
                break :blk Theme.faces.on(fill);
            },
            .tinted => blk: {
                g.rect(cap.x - 1, cap.y + 2, 1, cap.h - 4, Screen.mix(bed, hue, 3, 8));
                break :blk if (Screen.Ink.contrast(text, bed) >= 4.5) text else Theme.faces.on(bed);
            },
            else => Theme.faces.paint(g, k.face, cap.x, cap.y, cap.w, cap.h, hue, lift, panel_color, text),
        };

        if (lit) Keycap.round(g, .{ .x = cx - 8, .y = cy - 8, .w = 16, .h = 16 }, 3, lamp) else if (edging.light != 0) {
            const power = @min(0.55, @as(f32, @floatFromInt(edging.light)) / 256);
            g.glow(@floatFromInt(cx * Screen.scale), @floatFromInt(cy * Screen.scale), 10 * Screen.scale, lamp, power);
        }
        const mark = if (lit) Theme.faces.on(lamp) else if (Screen.Ink.contrast(lamp, bed) >= 3) lamp else text;
        g.center(.body, cx + @as(i32, @intFromBool(!k.record)), cy, mark, if (k.record) "●" else "▶", 0);
        return on;
    }
};

/// Show exactly what the clip picker changes in the Look preview.
pub fn preview(ui: *Ui, x: i32, y: i32, color: u32, playing: bool) void {
    const g = &ui.screen;
    const key = Key{ .state = if (playing) .plays else .idle, .selected = null, .face = ui.look.face() };
    const on = key.paint(g, x, y, color);
    const ink = g.bare();
    defer g.ink = ink;
    key.label(g, x + 26, y + 5, on, if (playing) "Playing" else "Clip");
}

fn drawCell(ui: *Ui, s: *const Session, spot: Session.Spot, x: i32, y: i32, color: u32) void {
    const g = &ui.screen;
    const chosen = std.meta.eql(spot, s.open) and !ui.master and !s.time.front;
    const selected: ?u32 = if (chosen) (if (ui.focus == .clip) style.bright else Screen.mix(style.bright, style.dim, 1, 3)) else null;
    ui.hit(x, y, wide, key_h, .{ .cell = spot });
    ui.hit(x, y, launch_w, key_h, .{ .launch = spot });
    const state = look(s, spot);
    if (state == .empty) {
        const armed = s.strips.items[spot.strip].armed;
        const edge = selected orelse if (armed) Screen.mix(style.panel, style.red, 2, 8) else Screen.mix(style.panel, style.edge, 5, 8);
        Keycap.box(g, .{ .x = x, .y = y, .w = wide, .h = key_h }, 4, if (chosen) style.raised else style.panel, edge);
        g.center(.small, x + launch_w / 2, y + key_h / 2, if (armed) style.red else if (chosen) style.dim else style.off, if (armed) "●" else "■", 0);
        return;
    }
    const face = ui.look.face();
    var key = Key{ .state = state, .selected = selected, .blink = state == .waits and @mod(ui.beats, 1) < 0.5, .face = if (face == .outline) face else .tinted };
    const entry = s.at(spot) orelse {
        // A group can launch its tracks even without a clip of its own.
        _ = key.paint(g, x, y, color);
        return drawMarks(ui, s, spot, .{ .x = x + 26, .y = y + 5, .w = wide - 30, .h = key_h - 10 });
    };
    defer if (several(s, spot.strip)) {
        // Marks in the colors of tracks need something dark below them.
        if (key.face != .tinted and key.face != .outline) g.rect(x + 24, y + key_h - 5, wide - 28, 4, style.panel);
        drawMarks(ui, s, spot, .{ .x = x + 26, .y = y + key_h - 4, .w = wide - 30, .h = 3 });
    };
    if (entry.recording()) return drawTake(ui, s, spot, &entry.body.sound.comp.first().?.live, x, y, null, selected);
    if (Recorder.runOf(s, entry.id())) |k| return drawTake(ui, s, spot, &k.sound.live, x, y, @as(u32, entry.body.sound.comp.last) + 1 + k.sound.live.rounds.load(.acquire), selected);

    const share = Ui.Streams.shareOf(ui, entry.id());
    if (share == null) key.face = face;
    key.quiet = entry.body == .sound and Session.Takes.quiet(&entry.body.sound);
    key.record = state == .plays and chosen and s.recording();
    const on = key.paint(g, x, y, color);
    if (share) |n| Ui.Streams.drawCell(ui, .{ .x = x + launch_w, .y = y + 2, .w = wide - launch_w - 2, .h = key_h - 4 }, n);
    var buf: [40]u8 = undefined;
    var little: [32]u8 = undefined;
    const naming = ui.typing == .clip and ui.typing.clip == entry.id();
    const name = if (naming) style.print(&buf, "{s}_", .{ui.text.text()}) else clipName(entry, &little);
    const then = entry.then.on() and share == null;
    const linked = share == null and @import("../linked.zig").count(s, entry.link) > 1;
    const ink = g.bare();
    defer g.ink = ink;
    if (then) key.label(g, x + wide - 11, y + 5, on, "→");
    if (linked) key.label(g, x + wide - @as(i32, if (then) 21 else 11), y + 5, on, "=");
    const reserve: i32 = if (share != null) 20 else @as(i32, if (then) 10 else 0) + @as(i32, if (linked) 10 else 0);
    key.label(g, x + 26, y + 5, on, fit(name, style.small(wide - 30 - reserve)));
}
/// A sound that is coming in: how long it is by now, or which take it is.
fn drawTake(ui: *Ui, s: *const Session, spot: Session.Spot, live: *const Module.Tape.Sound.Live, x: i32, y: i32, number: ?u32, selected: ?u32) void {
    const g = &ui.screen;
    const begun = live.heard.load(.acquire) > 0;
    const ends = live.enough.load(.monotonic) or s.strips.items[spot.strip].launched != spot.scene;
    const key = Key{ .state = if (begun and !ends) .plays else .waits, .selected = selected, .record = !ends, .blink = @mod(ui.beats, 1) < 0.5, .face = if (ui.look.face() == .outline) .outline else .tinted };
    const on = key.paint(g, x, y, style.red);
    const ink = g.bare();
    defer g.ink = ink;
    var buf: [24]u8 = undefined;
    if (number) |n| return key.label(g, x + 26, y + 5, on, fit(style.print(&buf, "{s}Take {d}", .{ if (begun) "" else "Next: ", n }), style.small(wide - 30)));
    const beats: u32 = @intFromFloat((s.progress(spot) orelse 0) / 960);
    key.label(g, x + 26, y + 5, on, if (begun) style.print(&buf, "{d}.{d}", .{ beats / 4 + 1, beats % 4 + 1 }) else "Next bar");
}
/// The effects of a track, first to last.
fn drawSlots(ui: *Ui, s: *const Session, i: usize, x: i32, top: i32, w: i32) void {
    const g = &ui.screen;
    var room: [Session.longest]u32 = undefined;
    const all = s.chain(i, &room);
    const first = &ui.slot_tops[i];
    first.* = @min(first.*, all.len -| seen);
    g.rect(x, top, w, seen * slot, style.panel);
    ui.hit(x, top, w, seen * slot, .{ .strip = i });
    for (all[first.*..@min(all.len, first.* + seen)], 0..) |id, k| {
        const m = s.patch.find(id).?;
        const y = top + @as(i32, @intCast(k)) * slot;
        const off = m.off.load(.monotonic);
        g.rect(x + 1, y + 1, w - 2, slot - 2, style.raised);
        g.text(.small, x + 18, y + 3, if (off) style.dim else style.bright, fit(m.title(), style.small(w - 28)));
        ui.hit(x, y, w, slot, .{ .slot = .{ .strip = i, .id = id } });
        panel.power(ui, x + 10, y + 9, off);
        ui.hit(x, y, 18, slot, .{ .power = id });
        g.center(.small, x + w - 7, y + 9, style.dim, "×", 0);
        ui.hit(x + w - 17, y, 17, slot, .{ .remove = id });
    }
    if (all.len > seen) g.rect(x + w - 2, top + @as(i32, @intCast(@divTrunc(first.* * seen * slot, all.len))), 2, @intCast(@divTrunc(seen * seen * slot, all.len)), style.dim);
}
/// The way of a fader in points.
pub fn way(ui: *const Ui) i32 {
    return shape(ui).tall - 28 - 22;
}
fn drawFader(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, color: u32) void {
    const g = &ui.screen;
    const spec = &m.about.params[0];
    const long = way(ui);
    g.rect(x + 9, y + 6, 4, long + 8, style.back);
    // Where nothing gets louder or softer.
    const none = y + 10 + long - @as(i32, @intFromFloat(Module.fadeOf(spec, 100) * @as(f32, @floatFromInt(long))));
    g.rect(x + 2, none, 18, 1, style.dim);
    const at = y + 10 + long - @as(i32, @intFromFloat(Module.fadeOf(spec, m.heard(0)) * @as(f32, @floatFromInt(long))));
    const kind = ui.look.face();
    if (ui.look.fader() == .ribbed) {
        // A lit way up to a tall matte cap with ribs.
        g.tint(x + 7, at, 8, y + 14 + long - at, color, 45);
        g.rect(x + 9, at, 4, y + 14 + long - at, color);
        g.tint(x + 2, at - 6, 20, 16, style.back, 90);
        g.rect(x + 2, at - 8, 18, 16, Screen.mix(style.raised, style.bright, 1, 7));
        g.frame(x + 2, at - 8, 18, 16, Screen.mix(style.raised, style.bright, 2, 7));
        for ([_]i32{ -5, 4 }) |dy| g.rect(x + 4, at + dy, 14, 1, style.back);
        g.tint(x + 1, at - 3, 20, 6, color, 70);
        g.rect(x + 3, at - 1, 16, 2, color);
    } else if (kind != .tinted) {
        // The way is filled up to a flat cap in the color of the track.
        g.rect(x + 9, at, 4, y + 14 + long - at, color);
        const fill = g.dyed(color);
        const under = g.dyed(style.panel);
        const text = g.dyed(style.bright);
        g.rim(x + 1, at - 5, 20, 10, color);
        const ink = g.bare();
        defer g.ink = ink;
        const on = Theme.faces.paint(g, kind, x + 1, at - 5, 20, 10, fill, 3, under, text);
        g.rect(x + 5, at - 1, 14, 2, on);
    } else {
        g.rect(x + 3, at - 4, 16, 8, 0xb8bfd2);
        g.rect(x + 3, at - 1, 16, 2, style.back);
    }
    panel.dot(ui, s, m, 0, x + 11, y + 3);
    ui.hit(x, y, 22, long + 20, .{ .fader = m.id });
    // Twenty decibels take a third of the way, as on the fader.
    const loud: f32 = @as(f32, @bitCast(m.level.load(.monotonic)));
    const lit: i32 = @intFromFloat(@min(1, @sqrt(@max(0, loud) / 1.25)) * @as(f32, @floatFromInt(long + 8)));
    g.rect(x + 23, y + 6, 6, long + 8, style.back);
    g.rect(x + 23, y + 6 + long + 8 - lit, 6, lit, if (loud > 0.98) style.red else style.teal);
    var buf: [16]u8 = undefined;
    g.center(.small, x + 15, y + long + 30, style.dim, style.decibels(m.nearest(0), &buf), 0);
}
fn drawLevels(ui: *Ui, s: *const Session, strip: *const Session.Strip, i: usize, x: i32, p: *const Shape, sends: []const usize) void {
    const g = &ui.screen;
    const m = strip.channel;
    const y = p.levels;
    const params = Module.describe(.channel).params;
    g.rect(x, y, wide, p.tall, style.panel);
    ui.hit(x, y, wide, p.tall, .{ .strip = i });
    const foot = y + p.tall - mixer_foot;
    // The pan, and what goes to the returns. Three lines of them are closer
    // together in a low window.
    // In one that is lower still there is only room for two lines, or for one. What
    // does not fit is left out here, and is in the mixer: two things in one place
    // could neither be read nor turned.
    const room = foot - y - dial_top;
    const lines: i32 = std.math.clamp(@divTrunc(room, 34), 1, 3);
    const line: i32 = if (lines < 3 or sends.len > 3) @min(40, @divTrunc(room, lines)) else 40;
    const last = y + 12 + (lines - 1) * line;
    const buttons = if (lines == 3) @min(y + 93, foot - 20) else @min(last, foot - 20);
    var n: i32 = 0;
    for (0..1 + sends.len) |k| {
        if (n >= 2 * lines) break;
        const index = if (k == 0) 1 else Module.Strip.sendIndex(sends[k - 1]);
        const name: []const u8 = if (k == 0) "PAN" else Mix.send_letters[sends[k - 1]..][0..1];
        const spec = &params[index];
        const cx = x + 20 + @mod(n, 2) * 36;
        const cy = y + dial_top + @divTrunc(n, 2) * line;
        const what = Ui.Setting{ .id = m.id, .index = index };
        var buf: [16]u8 = undefined;
        const turning = ui.turns(what);
        g.center(.small, cx, cy + 6, if (turning) style.bright else style.dim, if (turning) panel.shown(spec, m.nearest(index), &buf) else name, 0);
        ui.look.drawKnob(g, cx, cy + 25, true, if (spec.min < 0) style.share(spec, 0) else 0, m.shareAt(index, m.heard(index)), if (k == 0) style.bright else style.audio);
        panel.dot(ui, s, m, index, cx, cy + 34);
        ui.hit(cx - 18, cy, 36, line, .{ .knob = what });
        n += 1;
    }
    // What the clips do with the knobs. The last of six places is always free.
    if (strip.sort().plays() and n < 2 * lines) ui.small(x + 39, buttons, 34, 18, Map.modes[@backingInt(strip.mode)], if (strip.mode.writes()) style.red else if (strip.mode == .off) style.off else style.dim, strip.mode.writes(), .{ .next_mode = i });
    // Beside it stands where the track goes, if that is not the usual way.
    if (n < 2 * lines - 1) {
        const goal = Outlets.goal(s, i);
        const y0 = buttons;
        switch (goal) {
            .inside => {},
            .pair => |k| ui.small(x + 3, y0, 34, 18, Module.pair_names[k], style.audio, false, .{ .wire = .show }),
            .none => ui.small(x + 3, y0, 34, 18, "NONE", style.dim, false, .{ .wire = .show }),
            .several => ui.small(x + 3, y0, 34, 18, "SOME", style.audio, false, .{ .wire = .show }),
        }
    }
    drawFader(ui, s, m, x + 76, y, colorAt(s, i));
    var buf: [8]u8 = undefined;
    const on = m.nearest(2) == 0;
    const label = if (strip.sort() == .back) style.print(&buf, "{c}", .{'A' + strip.send}) else style.print(&buf, "{d}", .{s.nth(i)});
    ui.small(x + 4, foot, 24, 21, label, colorAt(s, i), on, .{ .choice = .{ .setting = .{ .id = m.id, .index = 2 }, .by = 1 } });
    panel.dot(ui, s, m, 2, x + 25, foot + 3);
    ui.small(x + 30, foot, 21, 21, "S", style.audio, m.get(3) == 1, .{ .choice = .{ .setting = .{ .id = m.id, .index = 3 }, .by = 1 } });
    if (strip.sort() == .audio) ui.small(x + 53, foot, 21, 21, "●", style.red, strip.armed, .{ .arm = i });
    // The keys play the open track, and those that have a device of their own.
    if (strip.sort() == .midi) ui.small(x + 53, foot, 21, 21, "●", style.red, i == s.open.strip or strip.source.from != .open, .{ .header = i });
}
fn drawMaster(ui: *Ui, s: *const Session, p: *const Shape, returns: *const [Module.sends]bool) void {
    const g = &ui.screen;
    const i = s.strips.items.len;
    const x = p.area.x + p.area.w + 4;
    const w = master_w - 8;
    const y = p.area.y + 4;
    var buf: [32]u8 = undefined;
    g.rect(x - 4, p.area.y, 1, p.area.h, style.edge);
    Keycap.round(g, .{ .x = x, .y = y, .w = w, .h = 26 }, 4, if (ui.master) style.bright else style.raised);
    g.text(.body, x + 7, y + 7, if (ui.master) style.back else style.bright, "Master");
    ui.profile.bar(ui, i, x + 4, y + 22, w - 8);
    ui.hit(x, y, w, 26, .{ .header = i });
    for (0..@intCast(p.rows)) |k| {
        const scene = k + @as(usize, @intCast(ui.scene));
        const top = p.cells + @as(i32, @intCast(k)) * row;
        const chosen = scene == s.open.scene;
        Keycap.box(g, .{ .x = x, .y = top, .w = w - 40, .h = key_h }, 4, if (chosen) style.raised else style.panel, if (chosen) style.dim else style.edge);
        g.center(.body, x + 10, top + key_h / 2, if (chosen) style.bright else style.dim, "▶", 0);
        g.text(.small, x + 16, top + 5, if (chosen) style.bright else style.dim, style.print(&buf, "{d}", .{scene + 1}));
        ui.hit(x, top, w - 40, key_h, .{ .scene = scene });
        const settings = s.scene_settings[scene];
        const label = if (settings.tempo) |b| style.print(&buf, "{d:.0}", .{b}) else "ROW";
        if (settings.key) |key| g.text(.small, x + 33, top + 5, style.lanes[0], chrono.music.roots[key.tonic]);
        const set = settings.key != null or settings.tempo != null or settings.follow_chords;
        Keycap.box(g, .{ .x = x + w - 38, .y = top, .w = 38, .h = key_h }, 4, if (set) style.teal else style.panel, if (set) style.teal else Screen.mix(style.panel, style.teal, 4, 8));
        g.center(.small, x + w - 19, top + key_h / 2, if (set) style.back else style.teal, label, 0);
        ui.hit(x + w - 38, top, 38, key_h, .{ .row = .{ .open = scene } });
    }
    Keycap.box(g, .{ .x = x, .y = p.stops, .w = w, .h = row }, 4, style.deep, style.edge);
    g.center(.small, x + w / 2, p.stops + 11, style.bright, "■ ALL", 0);
    ui.hit(x, p.stops, w, row, .stop_all);
    if (p.slots) |top| drawSlots(ui, s, i, x, top, w);
    g.rect(x, p.levels, w, p.tall, style.panel);
    ui.hit(x, p.levels, w, p.tall, .{ .strip = i });
    drawFader(ui, s, s.out, x + 50, p.levels, style.bright);
    g.text(.small, x + 6, p.levels + 6, style.dim, "OUT");
    if (ui.mix.send_bank == 0 and std.mem.findScalar(bool, returns[Mix.send_rows..], true) == null) return;
    g.text(.small, x + 6, p.levels + 23, style.dim, "SENDS");
    const pitch = @min(24, @divTrunc(p.tall - 40, @as(i32, Mix.send_ranges.len)));
    if (pitch < 18) {
        const bank = ui.mix.send_bank;
        ui.small(x + 4, p.levels + 40, 42, 21, style.print(&buf, "{s} →", .{Mix.send_ranges[bank]}), style.audio, false, .{ .mix = .{ .send_bank = (bank + 1) % Mix.send_ranges.len } });
        return;
    }
    for (Mix.send_ranges, 0..) |name, bank| {
        const slots = returns[bank * Mix.send_rows ..][0..Mix.send_rows];
        const live = std.mem.findScalar(bool, slots, true) != null;
        ui.small(x + 4, p.levels + 40 + pitch * @as(i32, @intCast(bank)), 42, pitch - 2, name, if (live or bank == ui.mix.send_bank) style.audio else style.off, bank == ui.mix.send_bank, .{ .mix = .{ .send_bank = bank } });
    }
}

test "faders keep every level, and zero decibels are near the top" {
    const spec = &Module.describe(.channel).params[0];
    var v = spec.min;
    while (v <= spec.max) : (v += 1) try std.testing.expectEqual(v, @as(i32, @intFromFloat(@round(Module.fadeAt(spec, Module.fadeOf(spec, @floatFromInt(v)))))));
    try std.testing.expect(Module.fadeOf(spec, 100) > 0.85 and Module.fadeOf(spec, 100) < 0.95);
}

test "desktop grid keeps launch, selection and scene hits aligned after scrolling" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const ui = t.ui;
    ui.view = .grid;
    ui.low = false;
    ui.screen.resize(1024, 640);
    ui.draw(t.s);
    try std.testing.expect(shape(ui).rows < Session.scenes);
    const a = cellAt(ui, t.s, .{ .strip = 0, .scene = 0 });
    const next = Session.Spot{ .strip = 0, .scene = 1 };
    const b = cellAt(ui, t.s, next);
    try std.testing.expectEqual(24, b.y - a.y);
    try std.testing.expectEqual(22, b.h);
    wheel(ui, t.s, a.x, a.y, 0, row);
    ui.draw(t.s);
    try std.testing.expectEqual(a, cellAt(ui, t.s, next));
    try std.testing.expectEqual(next, ui.over(a.x + launch_w - 1, a.y + a.h - 1).?.action.launch);
    try std.testing.expectEqual(next, ui.over(a.x + launch_w, a.y).?.action.cell);
    const p = shape(ui);
    try std.testing.expectEqual(next.scene, ui.over(p.area.x + p.area.w + 12, a.y + 10).?.action.scene);
}

test "desktop clip faces keep their text legible and their glow between rows" {
    var g = Screen{ .w = wide + 8, .h = row + 8 };
    defer g.deinit();
    try std.testing.expect(g.ensure());
    g.edging = Theme.kits.Edge.bloom.rim();
    const x = 4;
    const y = 5;
    for (std.enums.values(Theme.faces.Face)) |face| {
        @memset(g.pixels, style.deep);
        const key = Key{ .state = .idle, .selected = null, .face = face };
        const text = key.paint(&g, x, y, style.teal);
        const center = g.pixels[(y + key_h / 2) * Screen.scale * g.columns + (x + wide / 2) * Screen.scale];
        try std.testing.expect(Screen.Ink.contrast(text, center) >= 4);
        if (face == .outline) try std.testing.expectEqual(style.deep, center);
        if (face == .solid) try std.testing.expectEqual(Screen.mix(style.teal, 0xffffff, 2, 8), center);
        key.label(&g, x + 26, y + 5, text, "Legato");
        try std.testing.expectEqual(Theme.kits.Edge.bloom.rim(), g.edging);
        const from = (y - (row - key_h)) * Screen.scale * g.columns;
        const to = (y + row) * Screen.scale * g.columns;
        for (g.pixels[0..from]) |pixel| try std.testing.expectEqual(style.deep, pixel);
        for (g.pixels[to..]) |pixel| try std.testing.expectEqual(style.deep, pixel);
    }
}

test "desktop outline keeps the center clear while the launch lamp changes" {
    var g = Screen{ .w = wide, .h = row };
    defer g.deinit();
    try std.testing.expect(g.ensure());
    g.edging = Theme.kits.Edge.faint.rim();
    var last: u32 = 0;
    for ([_]Look{ .idle, .plays, .waits }, 0..) |state, i| {
        @memset(g.pixels, style.deep);
        const key = Key{ .state = state, .selected = null, .face = .outline, .blink = true };
        const text = key.paint(&g, 0, 0, style.audio);
        const middle = key_h / 2 * Screen.scale * g.columns;
        const lamp = g.pixels[middle + (launch_w / 2 - 8) * Screen.scale];
        const center = g.pixels[middle + wide / 2 * Screen.scale];
        try std.testing.expectEqual(style.deep, center);
        try std.testing.expect(Screen.Ink.contrast(text, center) >= 4.5);
        if (i > 0) try std.testing.expect(last != lamp);
        last = lamp;
    }
}
