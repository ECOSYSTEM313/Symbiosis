//! The clips of one row together on one time axis, as they sound: stacked as a piano
//! roll or as staves. A clip that is shorter than the longest one goes round, and what
//! is heard again is dim. Notes are written and moved right here, and a click on the
//! name of a track opens its clip alone.
const std = @import("std");
const theory = @import("theory");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const Papers = @import("../papers.zig");
const Track = @import("../../rack/track.zig");
const Score = @import("score.zig");
const notes = @import("notes.zig");
const grid = @import("grid.zig");
const style = @import("style.zig");
const Area = style.Area;
const View = @This();
const beat = 960;

pub const Lens = enum { steps, roll, notes };
pub const Size = enum { shorter, longer, lower, taller, fit };
/// Where the mouse took hold: the part, and the keys that its lane showed.
pub const Grip = struct { how: notes.How, part: usize, clip: u32, created: bool = false, grabbed: usize = 0, x: i32, y: i32, to_x: i32, to_y: i32, tick: f64, low: i32 = 0, span: i32 = 12, deep: i32 = 0 };
/// The roll as it was drawn last.
const Look = struct { field: Area = .{ .x = 0, .y = 0, .w = 0, .h = 0 }, per: f64 = 1, tall: i32 = 1 };

const margin = 88;
const ruler = 15;
const least_zoom = 1;
const most_zoom = 64;

/// What the step strips give way to.
lens: Lens = .steps,
/// How far the picture is scrolled: logical pixels in the roll, device pixels in notes.
from: i32 = 0,
under: i32 = 0,
/// How long time is drawn, where 1 shows the whole row, and how tall the tracks are.
wide: f64 = 1,
high: f64 = 1,
/// The picture goes with what plays.
follow: bool = true,
made: ?*Made = null,
look: Look = .{},
words: [96]u8 = undefined,

/// What was worked out for the picture, until something of it changes.
const Made = struct {
    arena: std.heap.ArenaAllocator,
    seed: u64,
    song: ?theory.Song = null,
    origins: []const Papers.Origin = &.{},
    names: []const []const u8 = &.{},
    long: u32 = 0,
    staves: Score.Stacked = .{},
};

pub fn deinit(v: *View) void {
    const m = v.made orelse return;
    const alloc = m.arena.child_allocator;
    if (m.song) |*song| song.deinit();
    m.arena.deinit();
    alloc.destroy(m);
    v.made = null;
}
pub fn choose(v: *View, lens: Lens) void {
    v.deinit();
    v.* = .{ .lens = lens };
}
/// The clips of the row are in sight as notes, and the keys and menus are about them.
pub fn open(v: *const View, ui: *const Ui, s: *const Session) bool {
    return v.lens != .steps and ui.low and ui.tab == .chrono and !s.time.front;
}
pub fn wheel(v: *View, s: *const Session, dx: i32, dy: i32) void {
    const by: i32 = if (v.lens == .notes) 2 else 1;
    // Whoever looks elsewhere while it plays wants to stay there.
    if (@abs(dx) > @abs(dy) and s.where() != null) v.follow = false;
    v.from +|= dx * by;
    v.under +|= dy * by;
}

// Zooming.
/// Over the names, or with the Option key, the tracks become taller, and else time
/// becomes longer. What is under the mouse stays there.
pub fn zoom(ui: *Ui, x: i32, y: i32, by: f64) void {
    const v = &ui.row.view;
    if (ui.twin or x < v.look.field.x) v.stretch(y, by) else v.lengthen(x, by);
}
fn lengthen(v: *View, x: i32, by: f64) void {
    const old = v.wide;
    v.wide = std.math.clamp(old * by, least_zoom, @as(f64, if (v.lens == .notes) 5 else most_zoom));
    const at = (x - v.look.field.x) * @as(i32, if (v.lens == .notes) 2 else 1);
    v.from = scaled(v.from + at, v.wide / old) - at;
}
fn stretch(v: *View, y: i32, by: f64) void {
    const old = v.high;
    v.high = std.math.clamp(old * by, 0.5, 8);
    const at = (y - v.look.field.y) * @as(i32, if (v.lens == .notes) 2 else 1);
    v.under = scaled(v.under + at, v.high / old) - at;
}
fn scaled(x: i32, by: f64) i32 {
    return @intFromFloat(std.math.clamp(@round(@as(f64, @floatFromInt(x)) * by), -1e9, 1e9));
}
pub fn size(ui: *Ui, what: Size) void {
    const v = &ui.row.view;
    const f = v.look.field;
    const x = f.x + @divTrunc(f.w, 2);
    const y = f.y + @divTrunc(f.h, 2);
    switch (what) {
        .shorter => v.lengthen(x, 1.0 / 1.5),
        .longer => v.lengthen(x, 1.5),
        .lower => v.stretch(y, 1.0 / 1.4),
        .taller => v.stretch(y, 1.4),
        .fit => {
            v.wide = 1;
            v.high = 1;
            v.from = 0;
            v.under = 0;
        },
    }
}
/// On the ruler: up and down is zoom, sideways the picture comes along.
pub fn holdTime(ui: *Ui, x: i32, y: i32) void {
    ui.drag = .{ .row_time = .{ .tick = ui.row.view.tickAt(x), .y = y } };
}
pub fn turnTime(ui: *Ui, x: i32, y: i32) void {
    const v = &ui.row.view;
    const d = &ui.drag.row_time;
    const old = v.wide;
    v.wide = std.math.clamp(old * @exp(@as(f64, @floatFromInt(y - d.y)) / 60), least_zoom, most_zoom);
    v.look.per *= v.wide / old;
    v.follow = false;
    v.from = @intFromFloat(@round(d.tick * v.look.per - @as(f64, @floatFromInt(x - v.look.field.x))));
    d.y = y;
}

fn seedOf(v: *const View, s: *const Session, a: Area) u64 {
    var h = std.hash.Wyhash.init(0);
    const scene = s.open.scene;
    for ([_]u64{ scene, @backingInt(v.lens), @intCast(a.w), @intCast(a.h), Score.keyOf(s).tonic, Score.keyOf(s).scale }) |x| h.update(std.mem.asBytes(&x));
    if (v.lens == .notes) for ([_]f64{ v.wide, v.high }) |x| h.update(std.mem.asBytes(&x));
    for (s.chords.list()) |x| for ([_]u32{ x.at, x.chord.root, @backingInt(x.chord.kind) }) |y| h.update(std.mem.asBytes(&y));
    for (s.strips.items, 0..) |*strip, i| if (strip.sort() == .midi) if (s.at(.{ .strip = i, .scene = scene })) |slot| if (slot.body == .notes) {
        const c = &slot.body.notes.clip;
        for ([_]u64{ i, c.id, c.version, c.steps, @intFromBool(c.sequencer), c.meter, @intFromBool(c.swing), c.count, if (c.count == 0) strip.keys else 0 }) |x| h.update(std.mem.asBytes(&x));
        // Notes change without a new version. What is marked is looked up when it is drawn.
        for (c.notes()) |n| for ([_]u32{ n.start, n.length, n.pitch, n.lane, @backingInt(n.touch), @backingInt(n.sign), n.chance, n.chance_group, n.condition }) |x| h.update(std.mem.asBytes(&x));
        var room: [@import("../../rack/label.zig").room + 8]u8 = undefined;
        h.update(s.called(i, &room));
    };
    return h.final();
}

fn make(v: *View, ui: *Ui, s: *const Session, a: Area) !*Made {
    const seed = v.seedOf(s, a);
    if (v.made) |m| if (m.seed == seed) return m;
    v.deinit();
    const alloc = s.engine.alloc;
    const m = try alloc.create(Made);
    m.* = .{ .arena = .init(alloc), .seed = seed };
    v.made = m;
    errdefer v.deinit();
    const tmp = m.arena.allocator();
    m.song = Papers.collectRow(alloc, s, &ui.work, s.open.scene, &m.origins) catch |e| switch (e) {
        error.NothingToWrite => return m,
        else => return e,
    };
    const song = &m.song.?;
    const names = try tmp.alloc([]const u8, song.parts.items.len);
    for (names, song.parts.items) |*n, part| n.* = part.name;
    m.names = names;
    for (m.origins) |o| m.long = @max(m.long, o.once);
    for (song.parts.items) |*part| for (part.notes.items) |*n| {
        m.long = @max(m.long, n.start + n.length);
    };
    for (song.parts.items, m.origins) |*part, o| for (part.notes.items) |*n| {
        if (n.start >= o.once) n.index += Score.repeated;
    };
    if (v.lens != .notes) return m;
    const lists = try tmp.alloc([]const theory.write.Note, names.len);
    const hows = try tmp.alloc(theory.write.Options, names.len);
    for (lists, hows, song.parts.items) |*list, *how, *part| {
        list.* = part.notes.items;
        how.* = .{ .key = song.key orelse .{}, .meter = song.meter orelse .{}, .drums = part.drums, .long = m.long };
    }
    m.staves = try Score.stack(tmp, lists, hows, a.w * 2, if (v.high < 1.2) 0 else if (v.high < 1.7) 1 else 2, @floatCast(v.wide));
    return m;
}
/// The number in its clip of a note in the picture. Null if the sequencer plays it.
fn numberOf(index: u32) ?u32 {
    const i = index % Score.repeated;
    return if (i == Papers.sequenced) null else i;
}
pub fn clipOf(s: *const Session, strip: usize) ?*Track.Clip {
    if (strip >= s.strips.items.len) return null;
    const x = s.at(.{ .strip = strip, .scene = s.open.scene }) orelse return null;
    return if (x.body == .notes) &x.body.notes.clip else null;
}

/// Where the row is, if it is the one that plays.
fn nowOf(s: *const Session, m: *const Made) ?f64 {
    const at = s.where() orelse return null;
    for (m.origins) |o| if (s.strips.items[o.strip].launched == s.open.scene)
        return @mod(@max(0, at), fl(m.long));
    return null;
}
fn fl(x: anytype) f64 {
    return @floatFromInt(x);
}

// The mouse.
fn tickAt(v: *const View, x: i32) f64 {
    return fl(x - v.look.field.x + v.from) / v.look.per;
}
fn xOf(v: *const View, tick: f64) i32 {
    return v.look.field.x - v.from + @as(i32, @intFromFloat(@round(tick * v.look.per)));
}
const Keys = struct { low: i32, span: i32 };
/// The keys that a lane shows: at least an octave, with some room to move a note into.
pub fn keysOf(ui: *const Ui, k: usize, part: *const theory.Song.Part) Keys {
    // While a note is moved, the lane stays as it was.
    if (ui.drag == .row_notes and ui.drag.row_notes.part == k and ui.row.view.lens == .roll) return .{ .low = ui.drag.row_notes.low, .span = ui.drag.row_notes.span };
    var low: i32 = 127;
    var high: i32 = 0;
    for (part.notes.items) |n| {
        low = @min(low, n.pitch);
        high = @max(high, n.pitch);
    }
    if (low > high) {
        low = if (part.drums) 36 else 60;
        high = low;
    }
    const span = @max(12, high - low + 3);
    return .{ .low = std.math.clamp(low - @divTrunc(span - (high - low + 1), 2), 0, 128 - span), .span = span };
}
const pad = 3;
/// The upper edge of a key in a lane that begins at `top`.
fn yOf(v: *const View, top: i32, k: Keys, pitch: i32) i32 {
    const room = v.look.tall - 2 * pad;
    return top + v.look.tall - pad - @divTrunc((std.math.clamp(pitch, k.low, k.low + k.span - 1) - k.low + 1) * room, k.span);
}
fn thickOf(v: *const View, k: Keys) i32 {
    return @max(2, @divTrunc(v.look.tall - 2 * pad, k.span));
}
/// A note as it is drawn, of at least a few points so that the mouse finds it.
pub fn boxOf(v: *const View, top: i32, k: Keys, n: *const theory.write.Note) Area {
    const x = v.xOf(fl(n.start));
    return .{ .x = x, .y = v.yOf(top, k, n.pitch), .w = @max(2, v.xOf(fl(n.start + n.length)) - x - 1), .h = v.thickOf(k) };
}
pub fn topOf(v: *const View, k: usize) i32 {
    return v.look.field.y + @as(i32, @intCast(k)) * v.look.tall - v.under;
}

/// Goes to a track without leaving the row, and to the lane that is meant.
fn enter(s: *Session, strip: usize, lane: usize) void {
    if (s.open.strip != strip) s.show(.{ .strip = strip, .scene = s.open.scene });
    if (s.lane() != lane) {
        // What is marked on a lane that nobody means would come along later.
        notes.none(s);
        s.pickLane(lane);
    }
}
fn litIn(s: *const Session, strip: usize, m: Track.Clip.Played) bool {
    return m.marked and m.lane == s.strips.items[strip].keys;
}
pub fn press(ui: *Ui, s: *Session, k: usize, x: i32, y: i32, twice: bool) void {
    const v = &ui.row.view;
    const m = v.made orelse return;
    if (k >= m.origins.len) return;
    if (v.lens == .notes) return pressStaff(ui, s, m, k, x, y, twice);
    const o = m.origins[k];
    const part = &m.song.?.parts.items[k];
    const c = clipOf(s, o.strip) orelse return;
    const keys = keysOf(ui, k, part);
    const top = v.topOf(k);
    ui.focus = .notes;
    var hit: ?*const theory.write.Note = null;
    var near: i32 = 5;
    for (part.notes.items) |*n| {
        const b = v.boxOf(top, keys, n);
        // Thin notes are caught a little above and below as well.
        const off = @max(0, @max(b.y - y, y - b.y - b.h + 1));
        if (x < b.x - 1 or x > b.x + @max(b.w, 5) or off > 2 or off > near) continue;
        near = off;
        hit = n;
    }
    var grip = Grip{ .how = .band, .part = k, .clip = c.id, .x = x, .y = y, .to_x = x, .to_y = y, .tick = v.tickAt(x), .low = keys.low, .span = keys.span, .deep = y - v.look.field.y + v.under };
    if (hit) |n| {
        const i = numberOf(n.index) orelse {
            ui.status = "The sequencer plays this note. Open the clip and use FREEZE to edit it.";
            return;
        };
        if (i >= c.count) return;
        const played = c.played[i];
        const kept = litIn(s, o.strip, played);
        const b = v.boxOf(top, keys, n);
        const end = b.w >= 12 and x >= b.x + b.w - 5;
        if (twice or !kept and !ui.fine) notes.clear(ui, s);
        enter(s, o.strip, played.lane);
        if (twice) {
            c.played[i].marked = true;
            return notes.erase(s);
        }
        if (kept and ui.fine and !end) {
            c.played[i].marked = false;
            return;
        }
        c.played[i].marked = true;
        notes.put(ui, played.start);
        notes.hold(ui, s, played.pitch, played.velocity);
        notes.keep(ui, c);
        grip.how = if (end) .stretch else .move;
        grip.grabbed = i;
        ui.drag = .{ .row_notes = grip };
        return says(ui, s);
    }
    if (!ui.fine) notes.clear(ui, s);
    enter(s, o.strip, if (c.count == 0) s.strips.items[o.strip].keys else part.lane);
    const by = notes.stepOf(ui);
    const at: u32 = @intFromFloat(@min(@max(0, grip.tick), fl(m.long - 1)));
    // A clip that goes round is written in wherever it is heard.
    const tick = (at % @as(u32, @intCast(c.length()))) / by * by;
    notes.put(ui, tick);
    if (!twice) {
        ui.drag = .{ .row_notes = grip };
        return;
    }
    const pitch = keys.low + @divFloor((top + v.look.tall - pad - 1 - y) * keys.span, @max(1, v.look.tall - 2 * pad));
    const new = Track.Clip.Played{ .start = tick, .length = by, .lane = @intCast(s.lane()), .pitch = @intCast(notes.fitted(ui, s, std.math.clamp(pitch, 0, 127), 0)), .velocity = 100, .marked = true };
    if (!c.add(new)) {
        ui.status = notes.full;
        return;
    }
    s.commit();
    notes.hold(ui, s, new.pitch, new.velocity);
    // The mouse goes on with its end.
    for (c.notes(), 0..) |n, i| if (std.meta.eql(n, new)) {
        notes.keep(ui, c);
        grip.how = .stretch;
        grip.created = true;
        grip.grabbed = i;
        ui.drag = .{ .row_notes = grip };
        return says(ui, s);
    };
}
/// The same on a staff. There notes go by steps of the scale.
fn pressStaff(ui: *Ui, s: *Session, m: *Made, k: usize, x: i32, y: i32, twice: bool) void {
    const v = &ui.row.view;
    const o = m.origins[k];
    const c = clipOf(s, o.strip) orelse return;
    const part = &m.song.?.parts.items[k];
    ui.focus = .score;
    const f = v.look.field;
    const at = Score.stackedAt(&m.staves, k, (x - f.x) * 2 + v.from, (y - f.y) * 2 + v.under);
    var grip = Grip{ .how = .band, .part = k, .clip = c.id, .x = x, .y = y, .to_x = x, .to_y = y, .tick = at.tick };
    if (at.note) |index| {
        const i = numberOf(index) orelse {
            ui.status = "The sequencer plays this note. Open the clip and use FREEZE to edit it.";
            return;
        };
        if (i >= c.count) return;
        const played = c.played[i];
        const kept = litIn(s, o.strip, played);
        if (twice or !kept and !ui.fine) notes.clear(ui, s);
        enter(s, o.strip, played.lane);
        ui.score.fresh = false;
        if (twice) {
            c.played[i].marked = true;
            return notes.erase(s);
        }
        if (kept and ui.fine) {
            c.played[i].marked = false;
            return;
        }
        c.played[i].marked = true;
        notes.put(ui, played.start);
        ui.score.place = at.place;
        ui.trial.play(s, &.{played.pitch}, played.velocity);
        notes.keep(ui, c);
        if (!Score.keepColumns(ui, s, &m.staves)) return;
        grip.how = .move;
        grip.grabbed = i;
        ui.drag = .{ .row_notes = grip };
        return;
    }
    if (!ui.fine) notes.clear(ui, s);
    enter(s, o.strip, if (c.count == 0) s.strips.items[o.strip].keys else part.lane);
    ui.score.fresh = false;
    ui.score.place = at.place;
    const once: f64 = fl(c.length());
    notes.put(ui, @min(Score.lineFor(ui, c, @mod(@max(0, at.tick), once)), @as(u32, @intCast(c.length())) - 1));
    if (twice) _ = Score.put(ui, s, at.place, false);
}
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const v = &ui.row.view;
    const g = &ui.drag.row_notes;
    const c = clipOf(s, s.open.strip) orelse return;
    if (!v.open(ui, s) or c.id != g.clip) return;
    g.to_x = x;
    g.to_y = y;
    if (v.lens == .notes) {
        const m = v.made orelse return;
        if (g.how == .move) Score.moveStacked(ui, s, &m.staves, g.grabbed, @abs(x - g.x) >= 6, (x - v.look.field.x) * 2 + v.from, g.tick, (g.y - y) * 2);
        return;
    }
    if (g.how == .band) return band(ui, s, g);
    const dt = if (@abs(x - g.x) < 3) 0 else v.tickAt(x) - g.tick;
    const key = fl(v.look.tall - 2 * pad) / fl(g.span);
    // A lane can be so low that its keys are thinner than a point.
    const up: i32 = if (g.how != .move or @abs(g.y - y) < 3) 0 else @intFromFloat(@round(fl(g.y - y) / key));
    notes.shift(ui, s, g.how, g.grabbed, dt, up, 0);
    says(ui, s);
}
/// Marks what the mouse goes around, on every track that it touches. Of a track with
/// several lanes that is the first of them.
fn band(ui: *Ui, s: *Session, g: *const Grip) void {
    const v = &ui.row.view;
    const m = v.made orelse return;
    const start = v.look.field.y + g.deep - v.under;
    const first = v.xOf(g.tick);
    const a = Area{ .x = @min(first, g.to_x), .y = @min(start, g.to_y), .w = @intCast(@abs(g.to_x - first) + 1), .h = @intCast(@abs(g.to_y - start) + 1) };
    if (!ui.fine) notes.clear(ui, s);
    var last: ?usize = null;
    for (m.song.?.parts.items, m.origins, 0..) |*part, o, k| {
        if (last == o.strip) continue;
        const c = clipOf(s, o.strip) orelse continue;
        const keys = keysOf(ui, k, part);
        const top = v.topOf(k);
        if (top > a.y + a.h or top + v.look.tall < a.y) continue;
        for (part.notes.items) |*n| {
            const i = numberOf(n.index) orelse continue;
            if (i >= c.count or a.cut(v.boxOf(top, keys, n)) == null) continue;
            if (last != o.strip) {
                last = o.strip;
                const lane = c.played[i].lane;
                if (o.strip != s.open.strip) s.strips.items[o.strip].keys = lane else if (s.lane() != lane) s.pickLane(lane);
            }
            c.played[i].marked = true;
        }
    }
}
pub fn drop(ui: *Ui, s: *Session, g: Grip) void {
    if (ui.row.view.lens == .notes) {
        if (g.how == .move) notes.settle(s);
        return;
    }
    notes.drop(ui, s, .{ .clip = g.clip, .created = g.created, .how = g.how, .grabbed = g.grabbed, .x = g.x, .y = g.y, .to_x = g.to_x, .to_y = g.to_y, .tick = g.tick, .low = g.low });
}
pub fn hint(ui: *const Ui, s: *const Session) []const u8 {
    if (ui.row.view.lens == .notes) return Score.hint(ui, s);
    return "Double-click writes a note or takes it away. Drag moves, its right end resizes, and a drag around notes marks them on all tracks. Pinch zooms time, over the names the rows.";
}
/// Lanes are low, so the note in hand is told in words too.
fn says(ui: *Ui, s: *const Session) void {
    const n = notes.marked(s) orelse return;
    ui.status = style.print(&ui.row.view.words, "{s}{d}   beat {d:.2}   {d:.2} beats long", .{ notes.names[n.pitch % 12], @divFloor(@as(i32, n.pitch), 12) - 1, fl(n.start) / beat + 1, fl(n.length) / beat });
}

pub fn draw(ui: *Ui, s: *const Session, a: Area) void {
    const g = &ui.screen;
    const v = &ui.row.view;
    g.rect(a.x, a.y, a.w, a.h, style.panel);
    if (a.h < 60 or a.w < 200) return;
    const m = v.make(ui, s, a) catch {
        g.text(.body, a.x + 16, a.y + 12, style.cv, "There is not enough memory to draw this row.");
        return;
    };
    const song = if (m.song) |*x| x else {
        g.text(.body, a.x + 16, a.y + 12, style.dim, "This row has no MIDI clips yet.");
        return;
    };
    const now = nowOf(s, m);
    if (v.lens == .notes) return drawStaves(ui, s, m, a, now);
    const count: i32 = @intCast(song.parts.items.len);
    const f = Area{ .x = a.x + margin, .y = a.y + ruler, .w = a.w - margin - 8, .h = a.h - ruler };
    // As low as it takes for all tracks to be in sight, as far as that can be read.
    const tall: i32 = @max(16, scaled(std.math.clamp(@divTrunc(f.h, count), 26, 56), v.high));
    v.look = .{ .field = f, .per = fl(f.w) / fl(m.long) * v.wide, .tall = tall };
    const all: i32 = @intFromFloat(@min(1e9, fl(m.long) * v.look.per));
    if (now) |at| if (v.follow and ui.drag != .row_notes) {
        const x: i32 = @intFromFloat(at * v.look.per);
        if (x < v.from or x > v.from + f.w - 24) v.from = x - 12;
    };
    v.from = std.math.clamp(v.from, 0, @max(0, all - f.w));
    v.under = std.math.clamp(v.under, 0, @max(0, tall * count - f.h));
    const meter = song.meter orelse theory.write.Meter{};
    drawRuler(ui, m, a, meter);
    const field = Area{ .x = a.x, .y = f.y, .w = a.w, .h = f.h };
    ui.within(field);
    defer ui.whole();
    const right = f.x + f.w;
    const bottom = @min(f.h, tall * count);
    // Bars, then beats, then steps of the grid, as far as there is room for them.
    const steps = [_]u32{ meter.bar(), beat, notes.stepOf(ui) };
    for (song.parts.items, m.origins, 0..) |*part, o, k| {
        const top = v.topOf(k);
        if (top > a.y + a.h or top + tall < f.y) continue;
        const keys = keysOf(ui, k, part);
        const is_open = o.strip == s.open.strip;
        ui.hit(a.x, top, margin - 2, tall, .{ .row = .{ .show = o.strip } });
        ui.hit(f.x, top, f.w, tall, .{ .row = .{ .lane = k } });
        if (is_open) g.rect(a.x, top, margin - 2, tall, style.raised);
        const thick = v.thickOf(keys);
        if (thick >= 4 and !part.drums) for (0..@intCast(keys.span)) |i| {
            const pitch = keys.low + @as(i32, @intCast(i));
            if (notes.dark(pitch)) g.rect(f.x, v.yOf(top, keys, pitch), f.w, thick, style.deep);
        };
    }
    // The finest first, so that a bar is never hidden by its beat.
    for (0..steps.len) |back| {
        const i = steps.len - 1 - back;
        const every = steps[i];
        const apart = fl(every) * v.look.per;
        if (i > 0 and (apart < 9 or every >= steps[i - 1])) continue;
        // Of very many bars only every fourth or sixteenth is drawn.
        const by = if (apart >= 5) every else if (apart >= 1.25) every * 4 else every * 16;
        var tick = @as(u32, @intFromFloat(@max(0, v.tickAt(f.x)))) / by * by;
        while (tick <= m.long) : (tick += by) {
            const x = v.xOf(fl(tick));
            if (x > right) break;
            if (x >= f.x) g.rect(x, f.y, 1, bottom, if (i == 0) style.off else if (i == 1) style.edge else Screen.mix(style.panel, style.edge, 1, 2));
        }
    }
    for (song.parts.items, m.origins, 0..) |*part, o, k| {
        const top = v.topOf(k);
        if (top > a.y + a.h or top + tall < f.y) continue;
        const keys = keysOf(ui, k, part);
        const ink = grid.colorAt(s, o.strip);
        const c = clipOf(s, o.strip);
        for (part.notes.items) |n| {
            var shown = n;
            var lit = false;
            if (c) |x| if (numberOf(n.index)) |i| if (i < x.count) {
                lit = litIn(s, o.strip, x.played[i]);
                // Those of other clips move when the mouse lets go. Until then this shows it.
                if (lit and o.strip != s.open.strip and ui.drag == .row_notes and ui.drag.row_notes.how == .move) {
                    shown.start = @intCast(std.math.clamp(ui.roll.by_ticks + n.start, 0, m.long));
                    shown.pitch = @intCast(std.math.clamp(ui.roll.by_keys + n.pitch, 0, 127));
                }
            };
            var b = v.boxOf(top, keys, &shown);
            // Nothing under the names.
            if (b.x < f.x) {
                b.w -= f.x - b.x;
                b.x = f.x;
            }
            if (b.w <= 0 or b.x > right) continue;
            g.rect(b.x, b.y, @min(b.w, right - b.x), b.h, if (lit) style.bright else if (n.index >= Score.repeated) Screen.mix(style.panel, ink, 1, 2) else ink);
        }
        g.text(.small, a.x + 8, top + @max(1, @min(6, @divTrunc(tall - 12, 2))), ink, style.fit(part.name, style.small(margin - 14)));
        g.rect(a.x, top + tall - 1, a.w, 1, style.edge);
    }
    g.rect(f.x - 2, f.y, 1, bottom, style.edge);
    if (now) |tick| {
        const x = v.xOf(tick);
        if (x >= f.x and x <= right) g.rect(x, f.y, 2, f.h, style.cv);
    }
    if (ui.drag == .row_notes and ui.drag.row_notes.how == .band) {
        const d = &ui.drag.row_notes;
        const y = f.y + d.deep - v.under;
        const x = @max(f.x, v.xOf(d.tick));
        const to = std.math.clamp(d.to_x, f.x, right);
        if (@abs(to - x) > 2 or @abs(d.to_y - y) > 2) g.frame(@min(x, to), @min(y, d.to_y), @intCast(@abs(to - x) + 1), @intCast(@abs(d.to_y - y) + 1), style.cv);
    }
}
fn drawRuler(ui: *Ui, m: *const Made, a: Area, meter: theory.write.Meter) void {
    const g = &ui.screen;
    const v = &ui.row.view;
    const f = v.look.field;
    g.rect(a.x, a.y, a.w, ruler, style.deep);
    ui.hit(f.x, a.y, f.w, ruler, .{ .row = .ruler });
    const bar = meter.bar();
    var by = bar;
    while (fl(by) * v.look.per < 30) by *= 2;
    var tick = @as(u32, @intFromFloat(@max(0, v.tickAt(f.x)))) / by * by;
    var buf: [12]u8 = undefined;
    while (tick < m.long) : (tick += by) {
        const x = v.xOf(fl(tick));
        if (x > f.x + f.w - 20) break;
        if (x >= f.x) g.text(.small, x + 3, a.y + 1, style.dim, style.print(&buf, "{d}", .{tick / bar + 1}));
    }
}
fn drawStaves(ui: *Ui, s: *const Session, m: *Made, a: Area, now: ?f64) void {
    const v = &ui.row.view;
    const left = @divFloor(m.staves.left, 2);
    v.look = .{ .field = .{ .x = a.x + left, .y = a.y, .w = a.w - left, .h = a.h } };
    const view = a.w * 2 - m.staves.left;
    if (now) |at| if (v.follow and ui.drag != .row_notes) {
        const x = Score.stackedX(&m.staves, at);
        if (x < v.from or x > v.from + view - 48) v.from = x - 24;
    };
    v.from = std.math.clamp(v.from, 0, @max(0, m.staves.width + 24 - view));
    v.under = std.math.clamp(v.under, 0, @max(0, m.staves.height - a.h * 2));
    ui.within(a);
    defer ui.whole();
    const clips = m.arena.allocator().alloc(?*const Track.Clip, m.origins.len) catch return;
    var cursor: ?usize = null;
    for (m.staves.parts, m.origins, clips, 0..) |part, o, *c, k| {
        const top = a.y + @divFloor(part.top - v.under, 2);
        const tall = @divFloor(part.tall, 2);
        ui.hit(a.x, top, left, tall, .{ .row = .{ .show = o.strip } });
        ui.hit(a.x + left, top, a.w - left, tall, .{ .row = .{ .lane = k } });
        // The name stands above the staff and belongs to the track.
        ui.hit(a.x, top, @min(a.w, 220), 17, .{ .row = .{ .show = o.strip } });
        c.* = clipOf(s, o.strip);
        if (ui.focus == .score and o.strip == s.open.strip and (m.song.?.parts.items[k].lane == s.lane() or cursor == null)) cursor = k;
    }
    Score.drawStacked(ui, s, &m.staves, a, v.from, v.under, now, m.names, clips, cursor);
}
/// The keys of the score move the cursor, and the picture goes there.
pub fn reveal(ui: *Ui, s: *const Session) void {
    const v = &ui.row.view;
    const m = v.make(ui, s, v.areaOf(ui)) catch return;
    if (v.lens != .notes or m.staves.parts.len == 0) return;
    const x = Score.stackedX(&m.staves, fl(ui.roll.at));
    const w = v.look.field.w * 2;
    if (x < v.from) v.from = x - 24 else if (x > v.from + w - 80) v.from = x - @divTrunc(w * 2, 3);
}
/// The part that is open, for the keys.
pub fn openPage(ui: *Ui, s: *const Session) ?*const Score.Page {
    const v = &ui.row.view;
    const m = v.make(ui, s, v.areaOf(ui)) catch return null;
    if (v.lens != .notes) return null;
    var found: ?*const Score.Page = null;
    for (m.origins, m.song.?.parts.items, m.staves.parts) |o, *part, *x| if (o.strip == s.open.strip) {
        if (found == null or part.lane == s.lane()) found = &x.page;
    };
    return found;
}
fn areaOf(_: *const View, ui: *const Ui) Area {
    return Ui.Row.fieldOf(ui.areas().detail);
}
