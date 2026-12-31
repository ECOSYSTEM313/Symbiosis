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
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const Theme = @import("theme/root.zig");
const panel = @import("panel.zig");
const Map = @import("map.zig");
const Groups = Session.Groups;
const Area = style.Area;
const fit = style.fit;

pub const step = 112;
const wide = step - 4;
const master_w = 96;
pub const row = 23;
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
    const least = 150;
    const with: i32 = if (m.h >= 430) seen * slot + 6 else 0;
    const rows = std.math.clamp(@divTrunc(m.h - head - 27 - with - least, row), 1, Session.scenes);
    const stops = m.y + head + rows * row;
    const levels = stops + 27 + with;
    return .{ .area = .{ .x = m.x, .y = m.y, .w = m.w - master_w, .h = m.h }, .rows = rows, .cells = m.y + head, .stops = stops, .slots = if (with > 0) stops + 27 else null, .levels = levels, .tall = @min(220, m.y + m.h - levels - 4) };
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
    return .{ .x = left(ui, s, spot.strip), .y = p.cells + (@as(i32, @intCast(spot.scene)) - ui.scene) * row, .w = wide, .h = row - 2 };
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
    var columns = Columns.init(ui, p.area, f);
    for (s.strips.items, 0..) |*strip, i| {
        if (Groups.hidden(s, i)) continue;
        const x = columns.take(strip);
        if (x > p.area.x + p.area.w) break;
        if (Groups.holds(s, i)) drawBand(ui, s, i, x, &p);
        if (x + wide < p.area.x) continue;
        drawTrack(ui, s, strip, i, x, &p);
    }
    ui.whole();
    Ui.Surfaces.draw(ui, s);
    drawMaster(ui, s, &p);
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
    g.center(.small, mid, f.y + 143, style.dim, "Drop devices and", 0);
    g.center(.small, mid, f.y + 157, style.dim, "sounds here for", 0);
    g.center(.small, mid, f.y + 171, style.dim, "a new track", 0);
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
fn drawTrack(ui: *Ui, s: *const Session, strip: *const Session.Strip, i: usize, x: i32, p: *const Shape) void {
    const g = &ui.screen;
    const color = colorAt(s, i);
    const chosen = ui.picked(s) & Session.bit(i) != 0;
    const y = p.area.y + 4;
    const back = strip.sort() == .back;
    const holds = Groups.holds(s, i);
    g.rim(x, y, wide, 26, color);
    g.rect(x, y, wide, 26, if (chosen) color else Screen.mix(style.panel, color, 1, 6));
    g.rect(x, y, wide, 2, color);
    var buf: [Label.room + 8]u8 = undefined;
    const naming = ui.typing == .track and ui.typing.track == i;
    const name = if (naming) style.print(&buf, "{s}_", .{ui.text.text()}) else s.title(i, &buf);
    const cross = chosen and i == s.open.strip and !naming and (back or Groups.tracks(s) > 1);
    const midi = strip.sort() == .midi and !naming and !holds;
    const more: i32 = if (holds) 12 else if (midi) 17 else 0;
    g.text(.body, x + 7 + more, y + 7, if (chosen) style.back else color, fit(name, style.body(wide - more - (if (cross) @as(i32, 26) else 12) - (if (Groups.below(s, i) != null) @as(i32, 14) else 0))));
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
        for (0..@intCast(p.rows)) |k| g.rect(x, p.cells + @as(i32, @intCast(k)) * row, wide, row - 2, 0x141720);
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
        g.frame(x, p.stops, wide, row, style.edge);
        // Without a clip of the grid, the timeline may have something for it.
        if (lined and !plays) g.center(.small, x + wide / 2, p.stops + 11, if (runs and s.engine.playing.load(.monotonic)) color else style.dim, "TIMELINE", 0) else g.center(.small, x + wide / 2, p.stops + 11, if (plays) style.bright else style.edge, "■", 0);
        ui.hit(x, p.stops, wide, row, .{ .stop = i });
        if (Groups.astray(s, i)) ui.small(x + wide - 25, p.stops + 3, 22, 17, "←", style.cv, true, .{ .timeline = .{ .back = i } });
        if (strip.launched != null) if (s.progress(.{ .strip = i, .scene = strip.launched.? })) |t| {
            const long: f64 = @floatFromInt(strip.clips[strip.launched.?].?.length());
            g.rect(x + 1, p.stops + row - 3, @intFromFloat(@mod(t, long) / long * (wide - 2)), 2, color);
        };
    }
    if (p.slots) |top| drawSlots(ui, s, i, x, top, wide);
    drawLevels(ui, s, strip, i, x, p);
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
    const by = std.math.clamp(@divTrunc(a.w, @as(i32, @intCast(last - first))), 2, 14);
    for (first..last, 0..) |i, n| {
        const c = s.at(.{ .strip = i, .scene = spot.scene }) orelse continue;
        const state = alone(s, .{ .strip = i, .scene = spot.scene });
        const color = if (c.recording()) style.red else colorAt(s, i);
        const lit = state == .plays or state == .waits and @mod(ui.beats, 1) < 0.5;
        ui.screen.rect(a.x + @as(i32, @intCast(n)) * by, a.y, @max(2, by - 2), a.h, if (lit) color else Screen.mix(style.panel, color, 4, 8));
    }
}
/// The place of a group, or of a track with others in it that has no clip here.
fn drawSet(ui: *Ui, s: *const Session, spot: Session.Spot, x: i32, y: i32, color: u32) void {
    const g = &ui.screen;
    const h = row - 2;
    const state = look(s, spot);
    g.rect(x, y, wide, h, style.panel);
    if (state == .empty) {
        const armed = s.strips.items[spot.strip].armed;
        return g.center(.small, x + 11, y + 10, if (armed) Screen.mix(style.panel, style.red, 5, 8) else style.edge, if (armed) "●" else "■", 0);
    }
    const plays = state == .plays;
    g.rim(x, y, wide, h, color);
    g.rect(x, y, wide, h, Screen.mix(style.panel, color, if (plays) 2 else 1, 8));
    g.rect(x, y, 22, h, Screen.mix(style.panel, color, if (plays) 3 else 1, 8));
    const blink = state == .waits and @mod(ui.beats, 1) < 0.5;
    g.center(.body, x + 11, y + 10, if (blink or plays) style.bright else if (state == .waits) style.cv else color, "▶", 0);
    drawMarks(ui, s, spot, .{ .x = x + 26, .y = y + 5, .w = wide - 28, .h = h - 10 });
}
fn drawCell(ui: *Ui, s: *const Session, spot: Session.Spot, x: i32, y: i32, color: u32) void {
    const g = &ui.screen;
    const h = row - 2;
    const chosen = std.meta.eql(spot, s.open) and !ui.master and !s.time.front;
    defer if (chosen) g.frame(x, y, wide, h, if (ui.focus == .clip) style.bright else style.dim);
    ui.hit(x, y, wide, h, .{ .cell = spot });
    ui.hit(x, y, 22, h, .{ .launch = spot });
    const more = several(s, spot.strip);
    if (more and s.at(spot) == null) return drawSet(ui, s, spot, x, y, color);
    defer if (more) {
        // Marks in the colors of tracks need something dark below them.
        if (ui.look.face() != .tinted and s.at(spot) != null) g.rect(x + 24, y + h - 5, wide - 26, 5, style.panel);
        drawMarks(ui, s, spot, .{ .x = x + 26, .y = y + h - 4, .w = wide - 28, .h = 3 });
    };
    const entry = s.at(spot) orelse {
        g.rect(x, y, wide, h, style.panel);
        const armed = s.strips.items[spot.strip].armed;
        g.center(.small, x + 11, y + 10, if (armed) Screen.mix(style.panel, style.red, 5, 8) else style.edge, if (armed) "●" else "■", 0);
        return;
    };
    if (entry.recording()) return drawTake(ui, s, spot, &entry.body.sound.comp.first().?.live, x, y, null);
    // The number of the take that is coming in.
    if (Recorder.runOf(s, entry.id())) |k| return drawTake(ui, s, spot, &k.sound.live, x, y, @as(u32, entry.body.sound.comp.last) + 1 + k.sound.live.rounds.load(.acquire));
    const state = look(s, spot);
    const plays = state == .plays;
    // All of its takes are muted.
    const quiet = entry.body == .sound and Session.Takes.quiet(&entry.body.sound);
    g.rim(x, y, wide, h, color);
    if (ui.look.face() != .tinted and Ui.Streams.shareOf(ui, entry.id()) == null)
        return drawSolid(ui, s, entry, x, y, color, state, quiet, chosen);
    g.rect(x, y, wide, h, Screen.mix(style.panel, color, if (quiet) 1 else if (plays) 5 else 2, 8));
    const hot = plays and chosen and s.recording();
    g.rect(x, y, 22, h, Screen.mix(style.panel, color, if (plays) 3 else 1, 8));
    const blink = state == .waits and @mod(ui.beats, 1) < 0.5;
    g.center(.body, x + 11, y + 10, if (hot) style.red else if (blink) style.bright else if (state == .waits) style.cv else if (plays) style.bright else color, if (hot) "●" else "▶", 0);
    var buf: [40]u8 = undefined;
    var little: [32]u8 = undefined;
    const naming = ui.typing == .clip and ui.typing.clip == entry.id();
    const name = if (naming) style.print(&buf, "{s}_", .{ui.text.text()}) else clipName(entry, &little);
    const share = Ui.Streams.shareOf(ui, entry.id());
    if (share) |n| Ui.Streams.drawCell(ui, .{ .x = x + 22, .y = y, .w = wide - 22, .h = h }, n);
    // Something comes after it by itself.
    const then = entry.then.on() and share == null;
    if (then) g.text(.small, x + wide - 11, y + 4, if (plays) 0xffffff else style.dim, "→");
    // Others stay the same as this one.
    const linked = share == null and @import("../linked.zig").count(s, entry.link) > 1;
    if (linked) g.text(.small, x + wide - @as(i32, if (then) 21 else 11), y + 4, if (plays) 0xffffff else style.teal, "=");
    g.text(.small, x + 26, y + 4, if (quiet) style.dim else if (plays) 0xffffff else style.bright, fit(name, style.small(wide - if (share != null) @as(i32, 46) else @as(i32, 30) + @as(i32, if (then) 10 else 0) + @as(i32, if (linked) 10 else 0))));
}
/// A clip with a face of its own. One that plays stands out more, and its arrow stands
/// in a square of the color of what is written there.
fn drawSolid(ui: *Ui, s: *const Session, entry: anytype, x: i32, y: i32, color: u32, state: Look, quiet: bool, chosen: bool) void {
    const g = &ui.screen;
    const h = row - 2;
    const plays = state == .plays;
    const waits = state == .waits;
    const hot = plays and chosen and s.recording();
    const kind = ui.look.face();
    const fill = g.dyed(if (quiet) style.dim else color);
    const under = g.dyed(style.panel);
    const text = g.dyed(style.bright);
    const red = g.dyed(style.red);
    const cv = g.dyed(style.cv);
    var buf: [40]u8 = undefined;
    var little: [32]u8 = undefined;
    const naming = ui.typing == .clip and ui.typing.clip == entry.id();
    const name = if (naming) style.print(&buf, "{s}_", .{ui.text.text()}) else clipName(entry, &little);
    const then = entry.then.on();
    const linked = @import("../linked.zig").count(s, entry.link) > 1;
    const ink = g.bare();
    defer g.ink = ink;
    const on = Theme.faces.paint(g, kind, x, y, wide, h, fill, if (quiet) 3 else if (plays) 5 else 2, under, text);
    const inverted = plays or waits and @mod(ui.beats, 1) < 0.5;
    if (inverted) g.rect(x + 4, y + 2, 16, h - 4, on);
    g.center(.body, x + 12, y + 10, if (hot) red else if (!inverted) on else if (waits) cv else Theme.faces.on(on), if (hot) "●" else "▶", 0);
    if (then) g.text(.small, x + wide - 11, y + 4, on, "→");
    if (linked) g.text(.small, x + wide - @as(i32, if (then) 21 else 11), y + 4, on, "=");
    g.text(.small, x + 26, y + 4, on, fit(name, style.small(wide - 30 - @as(i32, if (then) 10 else 0) - @as(i32, if (linked) 10 else 0))));
}
/// A sound that is coming in: how long it is by now, or which take it is.
fn drawTake(ui: *Ui, s: *const Session, spot: Session.Spot, live: *const Module.Tape.Sound.Live, x: i32, y: i32, number: ?u32) void {
    const g = &ui.screen;
    const begun = live.heard.load(.acquire) > 0;
    const ends = live.enough.load(.monotonic) or s.strips.items[spot.strip].launched != spot.scene;
    g.rect(x, y, wide, row - 2, Screen.mix(style.panel, style.red, if (begun) 4 else 2, 8));
    const blink = (!begun or ends) and @mod(ui.beats, 1) < 0.5;
    g.center(.body, x + 11, y + 10, if (blink) style.dim else if (begun) 0xffffff else style.red, if (ends) "▶" else "●", 0);
    var buf: [24]u8 = undefined;
    if (number) |n| return g.text(.small, x + 26, y + 4, if (begun) 0xffffff else style.bright, style.print(&buf, "{s}Take {d}", .{ if (begun) "" else "Next: ", n }));
    const beats: u32 = @intFromFloat((s.progress(spot) orelse 0) / 960);
    g.text(.small, x + 26, y + 4, if (begun) 0xffffff else style.bright, if (begun) style.print(&buf, "{d}.{d}", .{ beats / 4 + 1, beats % 4 + 1 }) else "Next bar");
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
    if (kind != .tinted) {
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
fn drawLevels(ui: *Ui, s: *const Session, strip: *const Session.Strip, i: usize, x: i32, p: *const Shape) void {
    const g = &ui.screen;
    const m = strip.channel;
    const y = p.levels;
    const params = Module.describe(.channel).params;
    g.rect(x, y, wide, p.tall, style.panel);
    ui.hit(x, y, wide, p.tall, .{ .strip = i });
    const foot = y + p.tall - 25;
    // The pan, and what goes to the returns. Three lines of them are closer
    // together in a low window.
    var backs: i32 = 0;
    for (s.strips.items) |*r| backs += @intFromBool(r.sort() == .back);
    // In one that is lower still there is only room for two lines, or for one. What
    // does not fit is left out here, and is in the mixer: two things in one place
    // could neither be read nor turned.
    const lines: i32 = std.math.clamp(@divTrunc(foot - y - 2, 34), 1, 3);
    const line: i32 = if (lines < 3 or strip.sort() != .back and backs > 3) @min(40, @divTrunc(foot - y - 4, lines)) else 40;
    const last = y + 12 + (lines - 1) * line;
    const buttons = if (lines == 3) @min(y + 93, foot - 20) else @min(last, foot - 20);
    var n: i32 = 0;
    for (0..1 + Module.sends) |k| {
        const index = if (k == 0) 1 else Module.first_send + k - 1;
        if (k > 0) {
            if (strip.sort() == .back) break;
            for (s.strips.items) |*r| {
                if (r.sort() == .back and r.send == k - 1) break;
            } else continue;
        }
        if (n >= 2 * lines) break;
        const spec = &params[index];
        const cx = x + 20 + @mod(n, 2) * 36;
        const cy = y + 2 + @divTrunc(n, 2) * line;
        const what = Ui.Setting{ .id = m.id, .index = index };
        var buf: [16]u8 = undefined;
        const turning = ui.turns(what);
        g.center(.small, cx, cy + 6, if (turning) style.bright else style.dim, if (turning) panel.shown(spec, m.nearest(index), &buf) else if (k == 0) "PAN" else "ABCD"[k - 1 .. k], 0);
        g.knob(cx, cy + 25, true, if (spec.min < 0) style.share(spec, 0) else 0, m.shareAt(index, m.heard(index)), style.edge, if (k == 0) style.bright else style.audio);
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
fn drawMaster(ui: *Ui, s: *const Session, p: *const Shape) void {
    const g = &ui.screen;
    const i = s.strips.items.len;
    const x = p.area.x + p.area.w + 4;
    const w = master_w - 8;
    const y = p.area.y + 4;
    var buf: [32]u8 = undefined;
    g.rect(x - 4, p.area.y, 1, p.area.h, style.edge);
    g.rect(x, y, w, 26, if (ui.master) style.bright else style.raised);
    g.text(.body, x + 7, y + 7, if (ui.master) style.back else style.bright, "Master");
    ui.hit(x, y, w, 26, .{ .header = i });
    for (0..@intCast(p.rows)) |k| {
        const scene = k + @as(usize, @intCast(ui.scene));
        const top = p.cells + @as(i32, @intCast(k)) * row;
        const chosen = scene == s.open.scene;
        g.rect(x, top, w, row - 2, if (chosen) style.raised else style.panel);
        g.center(.body, x + 11, top + 10, if (chosen) style.bright else style.dim, "▶", 0);
        g.text(.small, x + 18, top + 4, if (chosen) style.bright else style.dim, style.print(&buf, "{d}", .{scene + 1}));
        ui.hit(x, top, w - 40, row - 2, .{ .scene = scene });
        const settings = s.scene_settings[scene];
        const label = if (settings.tempo) |b| style.print(&buf, "{d:.0}", .{b}) else "ROW";
        if (settings.key) |key| g.text(.small, x + 34, top + 4, style.lanes[0], chrono.music.roots[key.tonic]);
        ui.small(x + w - 38, top, 38, row - 2, label, style.teal, settings.key != null or settings.tempo != null or settings.follow_chords, .{ .row = .{ .open = scene } });
    }
    g.frame(x, p.stops, w, row, style.edge);
    g.center(.small, x + w / 2, p.stops + 11, style.bright, "■ ALL", 0);
    ui.hit(x, p.stops, w, row, .stop_all);
    if (p.slots) |top| drawSlots(ui, s, i, x, top, w);
    g.rect(x, p.levels, w, p.tall, style.panel);
    ui.hit(x, p.levels, w, p.tall, .{ .strip = i });
    drawFader(ui, s, s.out, x + 50, p.levels, style.bright);
    g.text(.small, x + 6, p.levels + 6, style.dim, "OUT");
}

test "faders keep every level, and zero decibels are near the top" {
    const spec = &Module.describe(.channel).params[0];
    var v = spec.min;
    while (v <= spec.max) : (v += 1) try std.testing.expectEqual(v, @as(i32, @intFromFloat(@round(Module.fadeAt(spec, Module.fadeOf(spec, @floatFromInt(v)))))));
    try std.testing.expect(Module.fadeOf(spec, 100) > 0.85 and Module.fadeOf(spec, 100) < 0.95);
}
