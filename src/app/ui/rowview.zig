//! The clips of one row together on one time axis, as they sound: stacked as a piano
//! roll or as staves. A clip that is shorter than the longest one goes round, and what
//! is heard again is dim. A click on a track opens its clip.
const std = @import("std");
const theory = @import("theory");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const Papers = @import("../papers.zig");
const Score = @import("score.zig");
const grid = @import("grid.zig");
const style = @import("style.zig");
const Area = style.Area;
const View = @This();

pub const Lens = enum { steps, roll, notes };

/// What the step strips give way to.
lens: Lens = .steps,
/// How far the picture is scrolled: logical pixels in the roll, device pixels in notes.
from: i32 = 0,
under: i32 = 0,
made: ?*Made = null,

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
pub fn wheel(v: *View, dx: i32, dy: i32) void {
    const by: i32 = if (v.lens == .notes) 2 else 1;
    v.from +|= dx * by;
    v.under +|= dy * by;
}

fn seedOf(v: *const View, s: *const Session, a: Area) u64 {
    var h = std.hash.Wyhash.init(0);
    const scene = s.open.scene;
    for ([_]u64{ scene, @backingInt(v.lens), @intCast(a.w), @intCast(a.h), Score.keyOf(s).tonic, Score.keyOf(s).scale }) |x| h.update(std.mem.asBytes(&x));
    for (s.chords.list()) |x| for ([_]u32{ x.at, x.chord.root, @backingInt(x.chord.kind) }) |y| h.update(std.mem.asBytes(&y));
    for (s.strips.items, 0..) |*strip, i| if (strip.sort() == .midi) if (s.at(.{ .strip = i, .scene = scene })) |slot| if (slot.body == .notes) {
        const c = &slot.body.notes.clip;
        for ([_]u64{ i, c.id, c.version, c.steps, @intFromBool(c.sequencer), c.meter, @intFromBool(c.swing) }) |x| h.update(std.mem.asBytes(&x));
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
        n.index = if (n.start >= o.once) Score.repeated else 0;
    };
    if (v.lens != .notes) return m;
    const lists = try tmp.alloc([]const theory.write.Note, names.len);
    const hows = try tmp.alloc(theory.write.Options, names.len);
    for (lists, hows, song.parts.items) |*list, *how, *part| {
        list.* = part.notes.items;
        how.* = .{ .key = song.key orelse .{}, .meter = song.meter orelse .{}, .drums = part.drums, .long = m.long };
    }
    m.staves = try Score.stack(tmp, lists, hows, a.w * 2);
    return m;
}

/// Where the row is, if it is the one that plays.
fn nowOf(s: *const Session, m: *const Made) ?f64 {
    const at = s.where() orelse return null;
    for (m.origins) |o| if (s.strips.items[o.strip].launched == s.open.scene)
        return @mod(@max(0, at), @as(f64, @floatFromInt(m.long)));
    return null;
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
        g.text(.body, a.x + 16, a.y + 12, style.dim, "No MIDI clip of this row has notes yet.");
        return;
    };
    const now = nowOf(s, m);
    if (v.lens == .notes) {
        const view = a.w * 2 - m.staves.left;
        if (now) |at| {
            const x = Score.stackedX(&m.staves, at);
            if (x < v.from or x > v.from + view - 48) v.from = x - 24;
        }
        v.from = std.math.clamp(v.from, 0, @max(0, m.staves.width + 24 - view));
        v.under = std.math.clamp(v.under, 0, @max(0, m.staves.height - a.h * 2));
        ui.within(a);
        defer ui.whole();
        for (m.staves.parts, m.origins) |part, o| {
            const top = a.y + @divFloor(part.top - v.under, 2);
            ui.hit(a.x, top, a.w, @divFloor(part.tall, 2), .{ .row = .{ .show = o.strip } });
        }
        Score.drawStacked(ui, &m.staves, a, v.from, v.under, now, m.names);
        return;
    }
    const margin = 112;
    const wide = a.w - margin - 8;
    const long: f64 = @floatFromInt(m.long);
    const count: i32 = @intCast(song.parts.items.len);
    const tall = @max(56, @divTrunc(a.h, count));
    // A beat is never narrower than this.
    const per = @max(@as(f64, @floatFromInt(wide)) / long, 24.0 / 960.0);
    const all: i32 = @intFromFloat(long * per);
    if (now) |at| {
        const x: i32 = @intFromFloat(at * per);
        if (x < v.from or x > v.from + wide - 24) v.from = x - 12;
    }
    v.from = std.math.clamp(v.from, 0, @max(0, all - wide));
    v.under = std.math.clamp(v.under, 0, @max(0, tall * count - a.h));
    const left = a.x + margin;
    const at = struct {
        fn x(l: i32, from: i32, p: f64, tick: f64) i32 {
            return l - from + @as(i32, @intFromFloat(@round(tick * p)));
        }
    }.x;
    ui.within(a);
    defer ui.whole();
    for (song.parts.items, m.origins, 0..) |*part, o, i| {
        const top = a.y + @as(i32, @intCast(i)) * tall - v.under;
        if (top > a.y + a.h or top + tall < a.y) continue;
        ui.hit(a.x, top, a.w, tall, .{ .row = .{ .show = o.strip } });
        const bar = (song.meter orelse theory.write.Meter{}).bar();
        var tick: u32 = 0;
        while (tick <= m.long) : (tick += bar) {
            const x = at(left, v.from, per, @floatFromInt(tick));
            if (x >= left and x <= a.x + a.w) g.rect(x, top, 1, tall, style.edge);
        }
        var low: i32 = 127;
        var high: i32 = 0;
        for (part.notes.items) |n| {
            low = @min(low, n.pitch);
            high = @max(high, n.pitch);
        }
        // At least an octave, so that one note does not fill the lane.
        const span = @max(12, high - low + 1);
        low -= @divTrunc(span - (high - low + 1), 2);
        const room = tall - 10;
        const thick = @max(2, @divTrunc(room, span));
        const ink = grid.colorAt(s, o.strip);
        for (part.notes.items) |n| {
            var x = at(left, v.from, per, @floatFromInt(n.start));
            var w: i32 = @max(2, at(left, v.from, per, @floatFromInt(n.start + n.length)) - x - 1);
            // Nothing under the names.
            if (x < left) {
                w -= left - x;
                x = left;
            }
            if (w <= 0 or x > a.x + a.w) continue;
            const y = top + tall - 5 - @divTrunc((n.pitch - low + 1) * room, span);
            g.rect(x, y, w, thick, if (n.index == Score.repeated) Screen.mix(style.panel, ink, 1, 2) else ink);
        }
        g.text(.small, a.x + 8, top + 8, ink, style.fit(part.name, style.small(margin - 16)));
        g.rect(a.x, top + tall - 1, a.w, 1, style.edge);
    }
    g.rect(left - 2, a.y, 1, @min(a.h, tall * count), style.edge);
    if (now) |tick| {
        const x = at(left, v.from, per, tick);
        if (x >= left and x <= a.x + a.w) g.rect(x, a.y, 2, a.h, style.cv);
    }
}
