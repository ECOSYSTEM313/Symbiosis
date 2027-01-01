//! The timeline: the tracks one below the other with the clips that lie on them, and
//! above them the bars, what is repeated and the places that have a name. A clip is
//! moved by its title, and its ends can be pulled. Below the titles the mouse is
//! drawn across time. What that has marked is what the keys and the menu are about,
//! or else the clip that is open. How it all looks is in `blocks.zig`.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Track = @import("../../rack/track.zig");
const Label = @import("../../rack/label.zig");
const style = @import("style.zig");
const clip = @import("clip.zig");
const grid = @import("grid.zig");
const blocks = @import("blocks.zig");
const Timeline = Session.Timeline;
const Groups = Session.Groups;
const Chronicle = Session.Chronicle;
const Range = Timeline.Range;
const Block = Timeline.Block;
const Scrap = Timeline.Scrap;
const Area = style.Area;
const View = @This();
const bar = Timeline.bar;
const longest = Timeline.longest;
const beat = 4 * Track.ticks_per_step;

/// The heads of the tracks stand at the left, and the bars above them.
pub const heads = 172;
pub const toolbar = 24;
pub const rule = flags + brace + digits + paces;
/// In the ruler: the marks, below them the loop, the numbers, and the tempo.
pub const flags = 14;
pub const brace = 10;
pub const digits = 18;
pub const paces = 18;
/// The title of a clip.
pub const title = 14;
/// Returns and the master have no clips.
const low = 24;
pub const gap = 2;
/// The bare part below the tracks. What is dropped on it gets a new one.
const bare = 58;
const least_tall = 24;
const most_tall = 220;
/// Device pixels for a tick: a sixteenth is wide enough to work on, or the longest
/// song fits in.
const closest = 0.6;
const farthest = 0.00004;
/// The mouse has to move as far as this before anything goes with it.
const sure = 4;
/// What blocks and the mouse stick to, in ticks. The first one goes by what is in
/// sight, and the last one lets everything go anywhere.
const steps = [_]struct { []const u8, i64 }{ .{ "SNAP AUTO", 0 }, .{ "SNAP BAR", bar }, .{ "SNAP 1/4", beat }, .{ "SNAP 1/8", beat / 2 }, .{ "SNAP 1/16", beat / 4 }, .{ "SNAP OFF", 1 } };

/// What a click does here. Blocks go by their numbers, and tracks by theirs.
pub const Press = union(enum) {
    /// Where nothing lies on a track, the title of a block, what is below it, and
    /// both of its ends.
    line: usize,
    block: u32,
    body: u32,
    first: u32,
    last: u32,
    fade_in: u32,
    fade_out: u32,
    edit: Timeline.Deed,
    /// What the tracks of a group have there, one behind the other.
    piece: struct { strip: usize, from: i64, to: i64 },
    /// The lower edge of a head. All tracks are as tall.
    tall,

    /// The numbers of the bars, what is above them, and what is repeated with its
    /// ends.
    ruler,
    band,
    loop,
    loop_first,
    loop_last,
    marks,
    mark: usize,
    /// How fast the song goes there, and the places where that changes. They are counted
    /// like the tempos of the timeline.
    paces,
    pace: usize,
    /// The segment leading into this tempo point.
    ramp: usize,

    /// The buttons.
    looping,
    punch,
    follow,
    step,
    add_mark,
    add_tempo,
    meter,
    clear_meter,
    walk: i32,
    write,
    lay_out,
    back: usize,
    back_all,
    /// Plays what is open from its beginning.
    hear,
};
/// What the mouse holds, where it took hold of it, and where it is.
pub const Grip = struct {
    how: enum { draw, move, first, last, fade_in, fade_out, scroll, band, loop, loop_first, loop_last, mark, pace, tall },
    x: i32,
    y: i32,
    to_x: i32,
    to_y: i32,
    moved: bool = false,
    /// It began with Shift, to take more along. So that does not mean that nothing
    /// sticks.
    grows: bool = false,
    /// The tick and the track below it at the beginning.
    tick: f64,
    row: usize = 0,
    /// The block, or the number of the mark.
    id: u32 = 0,
    /// What it holds, as it was then.
    base: Range,
    /// The entries of the set list that go along with a mark.
    cues: Timeline.SetList.Rows = .empty,
    was: i32 = 0,
    /// A tempo is moved sideways or turned up and down, whichever comes first.
    way: enum { any, along, up } = .any,
};

/// The first tick in sight, and device pixels for a tick.
from: f64 = 0,
per: f64 = 80.0 / @as(comptime_float, bar),
/// What was in sight before somebody looked closer.
before: ?[2]f64 = null,
/// How far the tracks are scrolled, and how tall they are.
under: i32 = 0,
tall: i32 = 58,
/// Where every line begins, while a picture is drawn.
tops: ?*const Tops = null,
/// What somebody has marked. Without a length it is a place on some tracks.
pending: ?*Timeline.Edit = null,
range: Range = .{ .from = 0, .to = 0, .first = 0, .last = 0 },
/// The mark that was touched last.
flagged: ?usize = null,
/// The same for a tempo.
paced: ?usize = null,
step: usize = 0,
/// The picture follows the song, and where that was the last time.
follow: bool = true,
seen: ?f64 = null,
/// The block that was open before somebody went to the grid.
left: ?u32 = null,
sketches: blocks.Sketches = .{},
/// Room for what is said.
words: [160]u8 = undefined,

pub fn deinit(t: *View, alloc: std.mem.Allocator) void {
    if (t.pending) |p| p.deinit(alloc);
    t.sketches.deinit(alloc);
}
/// Another song is open. Its blocks have numbers that mean something else.
pub fn reset(t: *View, alloc: std.mem.Allocator) void {
    if (t.pending) |p| p.deinit(alloc);
    t.sketches.deinit(alloc);
    t.* = .{ .tall = t.tall, .step = t.step, .follow = t.follow };
}

pub const draw = blocks.draw;

pub const Shape = struct { corner: Area, ruler: Area, heads: Area, field: Area };
pub fn shape(ui: *const Ui) Shape {
    const m = ui.areas().main;
    // The last points show which part of the song this is.
    const h = @max(1, m.h - rule - toolbar - 5);
    return .{
        .corner = .{ .x = m.x, .y = m.y + toolbar, .w = heads, .h = rule },
        .ruler = .{ .x = m.x + heads, .y = m.y + toolbar, .w = m.w - heads, .h = rule },
        .heads = .{ .x = m.x, .y = m.y + rule + toolbar, .w = heads, .h = h },
        .field = .{ .x = m.x + heads, .y = m.y + rule + toolbar, .w = m.w - heads, .h = h },
    };
}
/// The tracks and groups. The returns come after them.
pub const tracks = Groups.tracks;
/// A group whose tracks show needs little room, for they have the clips.
pub fn grows(s: *const Session, i: usize) bool {
    return i < tracks(s) and (!s.strips.items[i].group or Groups.folded(s, i));
}
fn tallOf(ui: *const Ui, s: *const Session, i: usize) i32 {
    return if (grows(s, i)) ui.timeline.tall else low;
}
/// How far down the line of a track begins, if nothing is scrolled.
fn above(ui: *const Ui, s: *const Session, i: usize) i32 {
    if (ui.timeline.tops) |tops| return tops[i];
    var y: i32 = 0;
    for (0..i) |k| if (k == s.strips.items.len or !Groups.hidden(s, k)) {
        y += tallOf(ui, s, k) + gap;
    };
    return y;
}
pub const Tops = [Session.max_strips + 2]i32;
/// The same for all of them at once, for as long as a picture is drawn. Without it every
/// line adds up all those over it, and a large song takes the time of all lines squared.
pub fn measure(ui: *const Ui, s: *const Session, to: *Tops) void {
    to[0] = 0;
    for (0..s.strips.items.len + 1) |k| to[k + 1] = to[k] + if (k == s.strips.items.len or !Groups.hidden(s, k)) tallOf(ui, s, k) + gap else 0;
}
/// How tall everything is, with the returns and the master.
fn total(ui: *const Ui, s: *const Session) i32 {
    return above(ui, s, s.strips.items.len + 1) + bare;
}
/// The line of a track, or of the master. What hides is where its group is. The returns
/// stand at the bottom if there is room.
pub fn rowOf(ui: *const Ui, s: *const Session, i: usize) Area {
    const f = shape(ui).field;
    const k = if (i < s.strips.items.len) Groups.shown(s, i) else i;
    var y = f.y - ui.timeline.under + above(ui, s, k);
    if (k >= tracks(s)) y += bare + @max(0, f.h - total(ui, s));
    return .{ .x = f.x, .y = y, .w = f.w, .h = tallOf(ui, s, k) };
}
/// Below the last track.
pub fn free(ui: *const Ui, s: *const Session) Area {
    const f = shape(ui).field;
    const n = tracks(s);
    const top = f.y - ui.timeline.under + above(ui, s, n);
    return .{ .x = f.x, .y = top, .w = f.w, .h = rowOf(ui, s, n).y - gap - top };
}
/// Whether this line stands for those of several tracks.
pub fn several(s: *const Session, i: usize) bool {
    return i < tracks(s) and (s.strips.items[i].group or Groups.folded(s, i));
}
/// The last track that a mark on this line is about.
fn lastOf(s: *const Session, i: usize) usize {
    return if (several(s, i)) Groups.end(s, i) - 1 else i;
}
/// Something has come out of a group or gone into it. Nothing is marked that nobody
/// sees.
pub fn refold(ui: *Ui, s: *const Session) void {
    const r = &ui.timeline.range;
    const n = tracks(s);
    r.last = @min(r.last, n - 1);
    r.first = Groups.shown(s, @min(r.first, r.last));
    r.last = @max(r.last, lastOf(s, Groups.shown(s, r.last)));
}
/// The track there, or the master.
pub fn rowAt(ui: *const Ui, s: *const Session, y: i32) ?usize {
    for (0..s.strips.items.len + 1) |i| {
        const r = rowOf(ui, s, i);
        if (y >= r.y and y < r.y + r.h + gap) return i;
    }
    return null;
}
/// The nearest track or group.
fn lineAt(ui: *const Ui, s: *const Session, y: i32) usize {
    const last = tracks(s) - 1;
    return Groups.shown(s, @min(rowAt(ui, s, y) orelse if (y < rowOf(ui, s, 0).y) 0 else last, last));
}
pub fn scale(ui: *const Ui) clip.Scale {
    const t = &ui.timeline;
    return .{ .left = @as(f64, @floatFromInt(shape(ui).field.x * 2)) - t.from * t.per, .per = t.per };
}
/// So many ticks are in sight.
fn width(ui: *const Ui) f64 {
    return @as(f64, @floatFromInt(shape(ui).field.w * 2)) / ui.timeline.per;
}
/// Sideways in ticks, and downwards in points.
pub fn scroll(ui: *Ui, s: *const Session, right: f64, down: i32) void {
    const t = &ui.timeline;
    const last = @max(Timeline.end(s), s.time.start, s.time.loop.to, t.range.to);
    // Behind the end of the song there is room for more.
    const most = @min(@as(f64, @floatFromInt(last)) + width(ui) / 2, longest) - @min(width(ui) / 2, bar);
    t.from = std.math.clamp(t.from + right, 0, @max(0, most));
    t.under = std.math.clamp(t.under + down, 0, @max(0, total(ui, s) - shape(ui).field.h));
}
/// The time under the mouse stays where it is.
pub fn zoom(ui: *Ui, s: *const Session, x: i32, by: f64) void {
    const t = &ui.timeline;
    const f = shape(ui).field;
    const at = std.math.clamp(x, f.x, f.x + f.w);
    const tick = scale(ui).tickAt(at);
    t.per = std.math.clamp(t.per * by, farthest, closest);
    t.from += tick - scale(ui).tickAt(at);
    scroll(ui, s, 0, 0);
}
/// Shows a part of the song from edge to edge.
fn frame(ui: *Ui, s: *const Session, from: i64, to: i64) void {
    const t = &ui.timeline;
    const long: f64 = @floatFromInt(@max(bar / 4, to - from));
    t.per = std.math.clamp(@as(f64, @floatFromInt(shape(ui).field.w * 2)) / (long * 1.06), farthest, closest);
    t.from = @as(f64, @floatFromInt(from)) - long * 0.03;
    scroll(ui, s, 0, 0);
}
pub fn wheel(ui: *Ui, s: *const Session, x: i32, dx: i32, dy: i32) void {
    const p = shape(ui);
    // With Option it makes the tracks taller, wherever it is.
    if (ui.twin) return stretch(ui, s, -dy);
    if (@abs(dx) > @abs(dy)) return scroll(ui, s, @as(f64, @floatFromInt(dx * 2)) / ui.timeline.per, 0);
    // Where there is nothing below, a plain wheel can still go through the song.
    if (total(ui, s) <= p.field.h and x >= p.field.x) return scroll(ui, s, @as(f64, @floatFromInt(dy * 2)) / ui.timeline.per, 0);
    scroll(ui, s, 0, dy);
}
/// Over the heads it makes the tracks taller, and everywhere else it zooms.
pub fn pinch(ui: *Ui, s: *const Session, x: i32, by: f64) void {
    if (x >= shape(ui).field.x) return zoom(ui, s, x, by);
    const tall: f64 = @floatFromInt(ui.timeline.tall);
    const more: i32 = @intFromFloat(@round(std.math.clamp(tall * by, least_tall, most_tall) - tall));
    // Slow fingers do something, too.
    stretch(ui, s, if (more != 0) more else if (by > 1.01) 1 else if (by < 0.99) -1 else 0);
}
fn stretch(ui: *Ui, s: *const Session, by: i32) void {
    ui.timeline.tall = std.math.clamp(ui.timeline.tall + by, least_tall, most_tall);
    scroll(ui, s, 0, 0);
}
/// Brings a part of a track into sight.
pub fn reveal(ui: *Ui, s: *const Session, i: usize, from: i64, to: i64) void {
    const t = &ui.timeline;
    const r = rowOf(ui, s, @min(i, s.strips.items.len));
    const f = shape(ui).field;
    if (r.y < f.y) scroll(ui, s, 0, r.y - f.y) else if (r.y + r.h > f.y + f.h) scroll(ui, s, 0, r.y + r.h - f.y - f.h);
    const a: f64 = @floatFromInt(from);
    const b: f64 = @floatFromInt(to);
    if (b < t.from or a > t.from + width(ui) * 0.95) {
        t.from = a - width(ui) / 8;
        scroll(ui, s, 0, 0);
    }
}
/// The picture goes on when the song leaves it. Whoever has scrolled away can stay
/// there.
pub fn pursue(ui: *Ui, s: *const Session) void {
    const t = &ui.timeline;
    const now = s.engine.place();
    defer t.seen = now;
    const x = now orelse return;
    const was = t.seen orelse x;
    if (!t.follow or ui.drag != .none) return;
    const last = t.from + width(ui);
    const saw = was >= t.from and was <= last;
    if (t.seen != null and !saw or x >= t.from and x <= last) return;
    t.from = x - width(ui) / 16;
    scroll(ui, s, 0, 0);
}

/// What things stick to, in ticks.
pub fn stepOf(ui: *const Ui) i64 {
    const own = steps[ui.timeline.step][1];
    return if (own > 0) own else lineStep(ui);
}
/// From one line of the picture to the next.
pub fn lineStep(ui: *const Ui) i64 {
    var by: i64 = beat / 8;
    while (@as(f64, @floatFromInt(by)) * ui.timeline.per < 24) by *= if (by == beat) 4 else 2;
    return by;
}
pub fn stepName(ui: *const Ui) []const u8 {
    return steps[ui.timeline.step][0];
}
fn rounded(tick: f64, step: i64) i64 {
    const by: f64 = @floatFromInt(step);
    return @intFromFloat(std.math.clamp(@round(tick / by) * by, 0, longest));
}
/// The nearest line. With Shift everything goes anywhere.
fn snapped(ui: *const Ui, s: *const Session, tick: f64) i64 {
    if (ui.fine) return rounded(tick, 1);
    return nearest(ui, s, tick);
}
fn nearest(ui: *const Ui, s: *const Session, tick: f64) i64 {
    const pair = s.time.meters.grid(@intFromFloat(@floor(std.math.clamp(tick, 0, longest))), stepOf(ui));
    return @min(longest, if (tick * 2 < @as(f64, @floatFromInt(pair[0] + pair[1]))) pair[0] else pair[1]);
}
/// The same, but the ends of clips, the marks and the loop come first.
fn stuck(ui: *const Ui, s: *const Session, tick: f64) i64 {
    return if (ui.fine) rounded(tick, 1) else near(ui, s, tick);
}
fn near(ui: *const Ui, s: *const Session, tick: f64) i64 {
    const line = nearest(ui, s, tick);
    if (stepOf(ui) == 1) return line;
    const Near = struct {
        tick: f64,
        /// So far around it.
        far: f64,
        best: ?i64 = null,
        fn look(n: *@This(), at: i64) void {
            const far = @abs(@as(f64, @floatFromInt(at)) - n.tick);
            if (far >= n.far) return;
            n.far = far;
            n.best = at;
        }
    };
    var n = Near{ .tick = tick, .far = 10 / ui.timeline.per };
    for (s.strips.items) |*x| for (x.line.items) |*b| {
        n.look(b.at);
        n.look(b.end());
    };
    for (s.time.marks.items) |*m| n.look(m.at);
    for (s.time.tempos.items) |*m| n.look(m.at);
    for ([_]i64{ s.time.loop.from, s.time.loop.to, s.time.start }) |at| n.look(at);
    // A line that is nearer still counts.
    n.look(line);
    return n.best orelse line;
}

fn extent(s: *const Session, id: u32) ?Range {
    const r = Timeline.find(s, id) orelse return null;
    const b = Timeline.at(s, r);
    return .{ .from = b.at, .to = b.end(), .first = r.strip, .last = r.strip };
}
/// What the keys and the menu are about: what is marked, or else the open block.
pub fn subject(ui: *const Ui, s: *const Session) ?Range {
    var r = ui.timeline.range;
    r.last = @min(r.last, s.strips.items.len - 1);
    r.first = @min(r.first, r.last);
    if (r.long() > 0) return r;
    return extent(s, s.time.open orelse return null);
}
/// The keys are about the timeline from now on.
fn attend(ui: *Ui) void {
    ui.focus = .timeline;
    ui.master = false;
    ui.timeline.flagged = null;
    ui.timeline.paced = null;
}
/// A place on a track, or on all of a group. The song begins there the next time.
fn put(ui: *Ui, s: *Session, i: usize, tick: i64) void {
    ui.timeline.range = .{ .from = tick, .to = tick, .first = i, .last = lastOf(s, i) };
    Timeline.begin(s, tick);
}
/// Opens a block below, and nothing else is marked.
fn open(ui: *Ui, s: *Session, id: u32) void {
    attend(ui);
    const r = Timeline.find(s, id) orelse return;
    put(ui, s, r.strip, Timeline.at(s, r).at);
    Timeline.show(s, id) catch |e| ui.say(e);
}
/// The same for somebody who may be looking at something else.
pub fn lookAt(ui: *Ui, s: *Session, id: u32) void {
    open(ui, s, id);
    const r = extent(s, id) orelse return;
    reveal(ui, s, r.first, r.from, r.to);
}
/// Marks a part of the timeline. If a single block is all of it, that is open.
fn mark(ui: *Ui, s: *Session, r: Range) void {
    if (r.first == r.last) if (Timeline.under(s, r.first, r.from)) |b| if (b.at == r.from and b.end() == r.to) return open(ui, s, b.id);
    ui.timeline.range = r;
    Timeline.begin(s, r.from);
}
/// Nothing is marked, and nothing is open.
pub fn none(ui: *Ui, s: *Session) void {
    ui.timeline.range.to = ui.timeline.range.from;
    ui.timeline.flagged = null;
    ui.timeline.paced = null;
    Timeline.choose(s, s.open.strip);
}
/// Nobody hears what this track has on the timeline.
pub fn away(s: *const Session, i: usize) bool {
    return s.astray(i) and !Timeline.returns(s);
}
/// Somebody has put something there. If nothing plays, the timeline has these tracks
/// from now on, for that is what somebody wants to hear.
fn heed(s: *Session, r: Range) void {
    if (s.engine.where() != null) return;
    if (Timeline.returns(s)) return s.backAll();
    for (r.first..@min(r.last + 1, s.strips.items.len)) |i| if (s.astray(i)) s.back(i);
}

fn hold(ui: *Ui, s: *const Session, how: @FieldType(Grip, "how"), id: u32, base: Range, x: i32, y: i32) void {
    ui.drag = .{ .timeline = .{ .how = how, .id = id, .base = base, .x = x, .y = y, .to_x = x, .to_y = y, .tick = scale(ui).tickAt(x), .row = lineAt(ui, s, y), .was = ui.timeline.tall } };
    if (how == .mark) ui.drag.timeline.cues = s.time.set.startingAt(base.from);
}
pub fn cancel(ui: *Ui, s: *Session) void {
    if (ui.timeline.pending) |p| p.close(s);
    ui.timeline.pending = null;
}
pub const tools = [_]Timeline.Deed{ .select_track, .trim, .crop, .ripple, .insert, .fade_in, .fade_out, .xfade, .listen, .accept, .discard, .auto_fade };
pub const labels = [_][]const u8{ "TRACK", "TRIM", "CROP", "RIPPLE", "INSERT", "FADE IN", "FADE OUT", "XFADE", "HEAR", "KEEP", "CANCEL", "AUTO FADE" };

pub fn edit(ui: *Ui, s: *Session, action: Timeline.Deed) void {
    const t = &ui.timeline;
    attend(ui);
    if (action == .discard) {
        cancel(ui, s);
        ui.status = "Edit cancelled.";
        return;
    }
    if (action == .accept or action == .listen) {
        const p = t.pending orelse return;
        if (action == .listen) {
            p.listen(s) catch |e| return ui.say(e);
            return;
        }
        p.apply(s) catch |e| {
            cancel(ui, s);
            return ui.say(e);
        };
        t.range = p.range;
        if (p.kind == .ripple) t.range.to = t.range.from;
        cancel(ui, s);
        ui.status = "Timeline edit kept. Undo restores the previous arrangement.";
        return;
    }
    cancel(ui, s);
    if (action == .auto_fade) {
        s.time.auto_fade = !s.time.auto_fade;
        Timeline.settleAll(s);
        ui.status = if (s.time.auto_fade) "Audio blocks fade at their edges and run into their neighbours. Fades set by hand stay." else "Only fades set by hand are heard.";
        ui.mark(s);
        return;
    }
    if (action == .select_track) {
        const i = s.open.strip;
        const last = lastOf(s, i);
        var first: i64 = longest;
        var end: i64 = 0;
        for (s.strips.items[i .. last + 1]) |*row| if (row.line.items.len > 0) {
            first = @min(first, row.line.items[0].at);
            end = @max(end, row.line.items[row.line.items.len - 1].end());
        };
        if (end <= first) {
            ui.status = "No blocks on this track.";
            return;
        }
        t.range = .{ .from = first, .to = end, .first = i, .last = last };
        Timeline.begin(s, first);
        return;
    }
    if (action == .fade_in or action == .fade_out or action == .xfade) {
        const id = s.time.open orelse {
            ui.status = "Open an audio block. For a crossfade choose the incoming block.";
            return;
        };
        const ref = Timeline.find(s, id) orelse return;
        const b = Timeline.at(s, ref);
        var e = b.edges;
        const value = if (action == .fade_out) e.down else if (action == .xfade) e.blend else e.up;
        const most = if (action == .fade_out) b.long - @max(e.up, e.blend) else b.long - e.down;
        const limit = if (action == .xfade) handle(s, ref, most) else most;
        const n = if (value >= @min(limit, 960)) 0 else @min(limit, if (value == 0) @as(i64, 120) else value * 2);
        if (action == .fade_out) e.down = n else {
            e.blend = if (action == .xfade) n else 0;
            e.up = if (action == .fade_in) n else 0;
        }
        Timeline.setEdges(s, id, e) catch |err| return ui.say(err);
        ui.status = style.print(&t.words, "{d} ticks. Drag the waveform handles to adjust.", .{n});
        return;
    }
    const kind: Timeline.Edit.Kind = switch (action) {
        .trim => .trim,
        .crop => .crop,
        .ripple => .ripple,
        .insert => .insert,
        else => return,
    };
    const r = subject(ui, s) orelse {
        ui.status = "Drag across the tracks to select a time range first.";
        return;
    };
    t.pending = Timeline.Edit.create(s, r, kind) catch |e| return ui.say(e);
    t.range = r;
    ui.status = switch (kind) {
        .trim => "Trim crossing blocks to the selection. Other blocks stay in place.",
        .crop => "Crop removes everything outside the range on these tracks. Source files stay intact.",
        .ripple => "Remove the highlighted time and close the gap on selected tracks.",
        .insert => "Open a gap of the selected duration starting at its left edge.",
    };
}
pub fn previewKey(ui: *Ui, s: *Session, ch: u16) void {
    edit(ui, s, switch (ch) {
        ' ' => .listen,
        13, 3 => .accept,
        27 => .discard,
        else => return,
    });
}
pub fn press(ui: *Ui, s: *Session, what: Press, x: i32, y: i32, twice: bool) void {
    const t = &ui.timeline;
    const tick = @max(0, scale(ui).tickAt(x));
    const loop = Range{ .from = s.time.loop.from, .to = s.time.loop.to, .first = 0, .last = 0 };
    switch (what) {
        .edit => |action| edit(ui, s, action),
        .fade_in, .fade_out => |id| {
            open(ui, s, id);
            hold(ui, s, if (what == .fade_in) .fade_in else .fade_out, id, extent(s, id) orelse return, x, y);
        },
        .line, .body => {
            const i = switch (what) {
                .line => |i| i,
                .body => |id| (Timeline.find(s, id) orelse return).strip,
                else => unreachable,
            };
            attend(ui);
            if (twice and several(s, i)) return ui.foldTrack(s, i);
            if (twice) return if (what == .line) fill(ui, s, i, tick) else look(ui);
            const at = near(ui, s, tick);
            const old = t.range;
            if (what == .body) {
                Timeline.show(s, what.body) catch |e| ui.say(e);
                if (!ui.view_locked) ui.tab = .clip;
            } else if (!ui.fine) Timeline.choose(s, i);
            put(ui, s, i, at);
            // With Shift, as far as here.
            if (ui.fine) t.range = .{ .from = @min(old.from, at), .to = @max(old.to, at), .first = @min(old.first, i), .last = @max(@min(old.last, tracks(s) - 1), lastOf(s, i)) };
            hold(ui, s, .draw, 0, if (ui.fine) old else t.range, x, y);
            ui.drag.timeline.grows = ui.fine;
        },
        .block => |id| {
            const all = extent(s, id) orelse return;
            const old = subject(ui, s);
            attend(ui);
            if (twice) return look(ui);
            if (!ui.view_locked) ui.tab = .clip;
            if (ui.fine) {
                const o = old orelse all;
                return mark(ui, s, .{ .from = @min(o.from, all.from), .to = @max(o.to, all.to), .first = @min(o.first, all.first), .last = @max(o.last, all.last) });
            }
            // It is one of several that are marked, and all of them go along.
            if (old) |o| if (o.has(all.first) and o.from <= all.from and o.to >= all.to and t.range.long() > 0) return hold(ui, s, .move, id, o, x, y);
            open(ui, s, id);
            hold(ui, s, .move, id, all, x, y);
        },
        .first, .last => |id| {
            open(ui, s, id);
            if (!ui.view_locked) ui.tab = .clip;
            hold(ui, s, if (what == .first) .first else .last, id, extent(s, id) orelse return, x, y);
        },
        .piece => |p| {
            attend(ui);
            if (twice) return ui.foldTrack(s, p.strip);
            const all = Range{ .from = p.from, .to = p.to, .first = p.strip, .last = lastOf(s, p.strip) };
            const o = t.range;
            if (ui.fine) {
                t.range = .{ .from = @min(o.from, all.from), .to = @max(o.to, all.to), .first = @min(o.first, all.first), .last = @max(@min(o.last, tracks(s) - 1), all.last) };
                return Timeline.begin(s, t.range.from);
            }
            // What is marked goes along as a whole, also if it is only a part of this.
            const inside = o.long() > 0 and o.first <= all.first and o.last >= all.last and tick >= @as(f64, @floatFromInt(o.from)) and tick <= @as(f64, @floatFromInt(o.to));
            if (!inside) {
                Timeline.choose(s, p.strip);
                t.range = all;
                Timeline.begin(s, all.from);
            }
            hold(ui, s, .move, 0, if (inside) o else all, x, y);
        },
        .tall => hold(ui, s, .tall, 0, t.range, x, y),

        .ruler => if (twice) frame(ui, s, 0, @max(Timeline.end(s), s.time.meters.span(0, 16))) else hold(ui, s, .scroll, 0, t.range, x, y),
        .band => {
            const at = snapped(ui, s, tick);
            hold(ui, s, .band, 0, .{ .from = at, .to = at, .first = 0, .last = 0 }, x, y);
        },
        .loop => hold(ui, s, .loop, 0, loop, x, y),
        .loop_first => hold(ui, s, .loop_first, 0, loop, x, y),
        .loop_last => hold(ui, s, .loop_last, 0, loop, x, y),
        .marks => if (twice) addMark(ui, s, stuck(ui, s, tick)),
        .mark => |i| {
            if (i >= s.time.marks.items.len) return;
            attend(ui);
            t.flagged = i;
            if (twice) return rename(ui, s);
            const at = s.time.marks.items[i].at;
            hold(ui, s, .mark, @intCast(i), .{ .from = at, .to = at, .first = 0, .last = 0 }, x, y);
        },

        .paces => {
            // Where nothing changes yet, it can be turned as well.
            if (twice) return addPace(ui, s, stuck(ui, s, tick));
            grasp(ui, s, Timeline.tempoAt(s, @intFromFloat(tick)), x, y);
            ui.drag.timeline.way = .up;
        },
        .pace => |n| if (n <= s.time.tempos.items.len) {
            grasp(ui, s, n, x, y);
            if (!twice) return;
            ui.drag = .none;
            ui.typeTempo(s, n);
        },
        .ramp => |n| {
            if (n == 0 or n > s.time.tempos.items.len) {
                ui.status = "Select a tempo point after the start of the song. Shift+P changes how the song reaches that tempo.";
                return;
            }
            attend(ui);
            t.paced = n;
            const ramp = !s.time.tempos.items[n - 1].ramp;
            Timeline.setRamp(s, n, ramp);
            ui.status = if (s.engine.synq.on() or s.engine.follow.load(.monotonic))
                "Tempo map updated. Leave SynQ or turn off EXT to hear the song’s tempo changes."
            else if (ramp)
                "The tempo changes gradually from the previous point. Shift+P switches back to a step."
            else
                "The tempo changes at this point. Shift+P ramps from the previous tempo.";
        },
        .meter, .clear_meter => {
            const map = &s.time.meters;
            const b = map.at(Timeline.place(s));
            if (what == .clear_meter) {
                if (!map.has(b.start)) {
                    ui.status = "No meter change starts in this bar.";
                    return;
                }
                map.remove(b.start);
            } else map.set(b.start, b.meter +% 1) catch {
                ui.status = "The meter map is full. Remove another change first.";
                return;
            };
            Timeline.tell(s);
            const m = Timeline.Meter.choices[map.at(b.start).meter];
            ui.status = style.print(&t.words, "{d}/{d} at bar {d}. Y cycles meters. Shift Y removes a change.", .{ m.beats, m.unit, b.number + 1 });
        },
        .add_tempo => addPace(ui, s, if (s.engine.where() != null) here(ui, s) else t.range.from),

        .looping => Timeline.toggleLoop(s),
        .punch => {
            Timeline.togglePunch(s);
            if (s.time.punch) ui.status = "REC and WRITE only take what is played between the ends of the loop now.";
        },
        .follow => {
            t.follow = !t.follow;
            t.seen = null;
        },
        .step => t.step = (t.step + 1) % steps.len,
        .add_mark => addMark(ui, s, if (s.engine.where() != null) here(ui, s) else t.range.from),
        .walk => |by| walk(ui, s, by),
        .write => write(ui, s),
        .lay_out => layOut(ui, s),
        .back => |i| Groups.back(s, i),
        .back_all => s.backAll(),
        .hear => play(ui, s),
    }
}
/// The lower part shows the clip that is open.
fn look(ui: *Ui) void {
    if (ui.navigationBlocked()) return;
    ui.low = true;
    ui.tab = .clip;
}
/// WRITE: from now on, what plays in the grid comes onto the timeline, too.
pub fn write(ui: *Ui, s: *Session) void {
    Chronicle.toggle(s);
    ui.status = switch (s.chronicle.state) {
        .waits => if (s.engine.playing.load(.monotonic)) "" else waiting,
        .ends => "The performance is on its way to the timeline.",
        .off, .writes => "",
    };
}
/// The line where the song is.
fn here(ui: *const Ui, s: *const Session) i64 {
    return snapped(ui, s, @floatFromInt(Timeline.place(s)));
}
fn addMark(ui: *Ui, s: *Session, tick: i64) void {
    attend(ui);
    if (flag(ui, s, tick)) rename(ui, s);
}
/// The mouse has a tempo.
fn grasp(ui: *Ui, s: *Session, n: usize, x: i32, y: i32) void {
    attend(ui);
    ui.timeline.paced = n;
    const at = if (n == 0) 0 else s.time.tempos.items[n - 1].at;
    hold(ui, s, .pace, @intCast(n), .{ .from = at, .to = at, .first = 0, .last = 0 }, x, y);
    ui.drag.timeline.was = @intFromFloat(@round(Timeline.tempoOf(s, n) * 100));
    if (n == 0) ui.drag.timeline.way = .up;
}
/// Another tempo from there on, which is typed at once.
fn addPace(ui: *Ui, s: *Session, tick: i64) void {
    attend(ui);
    const n = pace(ui, s, tick) orelse return;
    ui.typeTempo(s, n);
    reveal(ui, s, ui.timeline.range.first, tick, tick);
}
/// It is the same as before until somebody turns it.
fn pace(ui: *Ui, s: *Session, tick: i64) ?usize {
    ui.timeline.paced = Timeline.addTempo(s, tick, Timeline.bpmAt(s, tick)) catch |e| {
        ui.say(e);
        return null;
    };
    return ui.timeline.paced;
}
/// Where the song is, or where it would begin.
pub fn paceHere(ui: *Ui, s: *Session) void {
    _ = pace(ui, s, if (s.engine.where() != null) here(ui, s) else s.time.start);
}
/// Without a name. False if there is no room for one.
fn flag(ui: *Ui, s: *Session, tick: i64) bool {
    const old = for (s.time.marks.items) |*m| {
        if (m.at == tick) break m.name;
    } else Label{};
    ui.timeline.flagged = Timeline.mark(s, tick, old) catch |e| {
        ui.say(e);
        return false;
    };
    return true;
}
/// A mark where the song is, or where it would begin.
pub fn flagHere(ui: *Ui, s: *Session) bool {
    return flag(ui, s, if (s.engine.where() != null) here(ui, s) else s.time.start);
}
/// All scenes one after the other, each with a mark: a song to go on with.
fn layOut(ui: *Ui, s: *Session) void {
    var any = false;
    for (0..Session.scenes) |scene| {
        const there = Timeline.addScene(s, scene, Timeline.end(s)) catch |e| if (e == error.EmptyScene) continue else return ui.say(e);
        any = true;
        var buf: [16]u8 = undefined;
        _ = Timeline.mark(s, there.from, .from(style.print(&buf, "Scene {d}", .{scene + 1}))) catch {};
    }
    if (!any) {
        ui.status = "The grid has no clips yet.";
        return;
    }
    heed(s, .{ .from = 0, .to = 0, .first = 0, .last = s.strips.items.len - 1 });
    frame(ui, s, 0, @max(Timeline.end(s), s.time.meters.span(0, 16)));
}
/// To the next mark or the one before. Without any, to the end of the song or to its
/// beginning.
pub fn walk(ui: *Ui, s: *Session, by: i32) void {
    const now = Timeline.place(s);
    // While the song plays, the one that has just gone by is not the one before.
    const from = if (by < 0 and s.engine.where() != null) now - @divFloor(s.time.meters.at(now).end - s.time.meters.at(now).start, 2) else now;
    const k = Timeline.nextMark(s, from, by);
    const at = if (k) |i| s.time.marks.items[i].at else if (by < 0) 0 else Timeline.end(s);
    ui.timeline.flagged = k;
    go(ui, s, at);
}
/// A song that plays goes on there with the next bar.
pub fn go(ui: *Ui, s: *Session, tick: i64) void {
    Timeline.go(s, tick);
    if (s.engine.where() == null) put(ui, s, ui.timeline.range.first, tick) else ui.status = "The song goes on there with the next bar.";
    reveal(ui, s, ui.timeline.range.first, tick, tick);
}
/// Plays what is open, or from what is marked on.
pub fn play(ui: *Ui, s: *Session) void {
    if (ui.timeline.range.long() == 0) if (s.time.open) |id| return Timeline.play(s, id);
    const r = ui.timeline.range;
    heed(s, r);
    Timeline.go(s, r.from);
    s.engine.perform(true);
}

pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const g = &ui.drag.timeline;
    const t = &ui.timeline;
    g.to_x = x;
    g.to_y = y;
    g.moved = g.moved or @abs(x - g.x) + @abs(y - g.y) > sure;
    if (!g.moved) return;
    const tick = scale(ui).tickAt(x);
    const by = tick - g.tick;
    switch (g.how) {
        .draw => {
            const at = if (g.grows) near(ui, s, @max(0, tick)) else stuck(ui, s, @max(0, tick));
            const i = lineAt(ui, s, y);
            t.range = .{ .from = @min(g.base.from, at), .to = @max(g.base.to, at), .first = @min(g.base.first, i), .last = @max(@min(g.base.last, tracks(s) - 1), lastOf(s, i)) };
            Timeline.begin(s, t.range.from);
        },
        // They are where they were until the mouse lets go.
        .move, .first, .last, .fade_in, .fade_out => {},
        .scroll => {
            zoom(ui, s, x, @exp(@as(f64, @floatFromInt(y - g.y)) / 60));
            // What was taken hold of stays under the mouse.
            t.from += g.tick - scale(ui).tickAt(x);
            scroll(ui, s, 0, 0);
            g.y = y;
        },
        .band => {
            const at = snapped(ui, s, @max(0, tick));
            if (at == g.base.from) return;
            Timeline.repeat(s, g.base.from, at);
            if (!s.time.loop.on) Timeline.toggleLoop(s);
        },
        .loop => {
            const from = snapped(ui, s, @as(f64, @floatFromInt(g.base.from)) + by);
            Timeline.repeat(s, from, from + g.base.long());
        },
        .loop_first => Timeline.repeat(s, @min(snapped(ui, s, @as(f64, @floatFromInt(g.base.from)) + by), g.base.to - Timeline.shortest), g.base.to),
        .loop_last => Timeline.repeat(s, g.base.from, @max(snapped(ui, s, @as(f64, @floatFromInt(g.base.to)) + by), g.base.from + Timeline.shortest)),
        .mark => if (g.id < s.time.marks.items.len) {
            // Those that it goes past stay.
            const at = snapped(ui, s, @as(f64, @floatFromInt(g.base.from)) + by);
            for (s.time.marks.items, 0..) |*m, i| if (m.at == at and i != g.id) return;
            g.id = @intCast(Timeline.moveMarkWith(s, g.id, at, g.cues));
            t.flagged = g.id;
        },
        .pace => {
            if (g.way == .any) g.way = if (@abs(x - g.x) > @abs(y - g.y)) .along else .up;
            if (g.way == .along) return Timeline.moveTempo(s, g.id, snapped(ui, s, @as(f64, @floatFromInt(g.base.from)) + by));
            // Two points for each beat per minute, and with Shift for a tenth of it.
            const up = @as(f64, @floatFromInt(g.y - y)) / 2;
            const was = @as(f64, @floatFromInt(g.was)) / 100;
            Timeline.setTempo(s, g.id, if (ui.fine) @round((was + up / 10) * 10) / 10 else @round(was + up));
        },
        .tall => {
            // The edge stays below the mouse, whatever is above it.
            var rows: i32 = 0;
            for (0..g.row + 1) |i| rows += @intFromBool(grows(s, i) and !Groups.hidden(s, i));
            if (rows > 0) t.tall = std.math.clamp(g.was + @divTrunc(y - g.y, rows), least_tall, most_tall);
        },
    }
}
/// Where what the mouse holds would go: its first tick and its first track.
pub const Goal = struct { at: i64, first: usize, fits: bool };
pub fn goalOf(ui: *const Ui, s: *const Session, g: *const Grip) Goal {
    const base = &g.base;
    const last = tracks(s) - 1;
    const by = if (holdsGroup(s, base)) 0 else @as(i64, @intCast(lineAt(ui, s, g.to_y))) - @as(i64, @intCast(g.row));
    const most = @max(0, @as(i64, @intCast(last)) - @as(i64, @intCast(@min(base.last, last) - base.first)));
    const first: usize = @intCast(std.math.clamp(@as(i64, @intCast(base.first)) + by, 0, most));
    // Straight up or down, it keeps its place in time.
    const at = if (@abs(g.to_x - g.x) <= sure) base.from else stuck(ui, s, @as(f64, @floatFromInt(base.from)) + scale(ui).tickAt(g.to_x) - g.tick);
    var fits = true;
    for (base.first..@min(base.last, last) + 1, first..) |a, b| if (a != b and (Groups.hidden(s, b) or s.strips.items[a].sort() != s.strips.items[b].sort())) for (s.strips.items[a].line.items) |*x| {
        if (x.end() > base.from and x.at < base.to) fits = false;
    };
    return .{ .at = @min(at, longest - bar), .first = first, .fits = fits };
}
/// What a group has stays on its tracks.
fn holdsGroup(s: *const Session, r: *const Range) bool {
    return for (r.first..@min(r.last + 1, tracks(s))) |i| {
        if (s.strips.items[i].group or Groups.hidden(s, i)) break true;
    } else false;
}
/// How a block is while the mouse pulls at one of its ends.
pub fn pulled(ui: *const Ui, s: *const Session, g: *const Grip, b: *const Block) Block {
    if (!g.moved) return b.*;
    const tick = scale(ui).tickAt(g.to_x) - g.tick;
    return switch (g.how) {
        .fade_in, .fade_out => blk: {
            var z = b.*;
            const up = g.how == .fade_in;
            const value = if (up) @max(b.edges.up, b.edges.blend) else b.edges.down;
            const limit = if (up) b.long - b.edges.down else b.long - @max(b.edges.up, b.edges.blend);
            const distance = @as(f64, @floatFromInt(value)) + if (up) tick else -tick;
            const n = std.math.clamp(rounded(distance, if (ui.fine) 1 else @min(stepOf(ui), 120)), 0, limit);
            if (!up) z.edges.down = n else if (b.edges.blend != 0 or ui.twin) {
                z.edges.up = 0;
                z.edges.blend = if (Timeline.find(s, b.id)) |r| @min(n, handle(s, r, limit)) else n;
            } else z.edges.up = n;
            break :blk z;
        },
        .first => Timeline.trimmed(b, stuck(ui, s, @as(f64, @floatFromInt(b.at)) + tick), b.end()),
        .last => Timeline.trimmed(b, b.at, stuck(ui, s, @as(f64, @floatFromInt(b.end())) + tick)),
        else => b.*,
    };
}
/// How long a crossfade can be: as far as the sound before goes on past the cut.
/// Where there is nothing at all it stays as it was asked, so that somebody is told.
fn handle(s: *const Session, r: Timeline.Ref, most: i64) i64 {
    if (r.index == 0) return most;
    const n = Timeline.overlap(&s.strips.items[r.strip].line.items[r.index - 1], most);
    return if (n > 0) n else most;
}
/// The mouse lets go.
pub fn drop(ui: *Ui, s: *Session, g: *const Grip) void {
    switch (g.how) {
        .draw => if (ui.timeline.range.long() > 0 and s.time.open == null) Timeline.choose(s, ui.timeline.range.first),
        .move => {
            // Only one of several was meant.
            if (!g.moved) return if (ui.timeline.range.long() > 0 and g.id != 0) open(ui, s, g.id);
            const to = goalOf(ui, s, g);
            if (!to.fits) return ui.say(if (several(s, to.first)) error.NoGroupClips else if (s.strips.items[to.first].sort() == .midi) error.NeedsMidi else error.NeedsAudio);
            shift(ui, s, g.base, to.at - g.base.from, @as(i64, @intCast(to.first)) - @as(i64, @intCast(g.base.first)), ui.twin);
        },
        .fade_in, .fade_out => if (Timeline.find(s, g.id)) |r| {
            const b = pulled(ui, s, g, Timeline.at(s, r));
            Timeline.setEdges(s, b.id, b.edges) catch |e| return ui.say(e);
        },
        .first, .last => if (Timeline.find(s, g.id)) |r| {
            const b = pulled(ui, s, g, Timeline.at(s, r));
            Timeline.trim(s, g.id, b.at, b.end()) catch |e| return ui.say(e);
            put(ui, s, r.strip, b.at);
        },
        .scroll => if (!g.moved) go(ui, s, snapped(ui, s, @max(0, g.tick))),
        .loop => if (!g.moved) Timeline.toggleLoop(s),
        .mark => if (!g.moved and g.id < s.time.marks.items.len) go(ui, s, s.time.marks.items[g.id].at),
        .band, .loop_first, .loop_last, .pace, .tall => {},
    }
}
/// Brings what lies in a range somewhere else, or a copy of it, and marks it there.
fn shift(ui: *Ui, s: *Session, r: Range, by: i64, down: i64, copies: bool) void {
    const single = ui.timeline.range.long() == 0;
    const there = Timeline.move(s, r, by, down, copies) catch |e| return ui.say(e);
    heed(s, there);
    if (single) {
        if (Timeline.under(s, there.first, there.from)) |b| open(ui, s, b.id);
    } else mark(ui, s, there);
    reveal(ui, s, there.first, there.from, there.to);
}
const waiting = "WRITE waits for the song. Launch clips in the grid, and they come onto the timeline as you play them.";
/// Called again and again. True if there is something new to see.
pub fn pulse(ui: *Ui, s: *Session) bool {
    if (s.chronicle.state == .writes and ui.status.ptr == waiting.ptr) ui.status = "Whatever plays in the grid comes onto the timeline now, until you press WRITE again.";
    if (s.chronicle.news) {
        s.chronicle.news = false;
        ui.status = if (ui.view == .timeline) "What was played is on the timeline now. Undo takes it back." else "What was played is on the timeline now. TIMELINE shows it, and undo takes it back.";
        return true;
    }
    if (s.trail.news) {
        s.trail.news = false;
        ui.status = "Each time around is a take of one clip now, and the last whole one is heard. CLIP shows them all.";
        return true;
    }
    return ui.drag == .timeline and pull(ui, s);
}
/// While the mouse holds something beyond the edge, the picture comes along.
fn pull(ui: *Ui, s: *Session) bool {
    const g = ui.drag.timeline;
    if (!g.moved or g.how == .scroll or g.how == .tall) return false;
    const f = shape(ui).field;
    const right: i32 = if (g.to_x > f.x + f.w - 16) g.to_x - f.x - f.w + 16 else if (g.to_x < f.x + 4) g.to_x - f.x - 4 else 0;
    const many = g.how == .draw or g.how == .move;
    const down: i32 = if (!many) 0 else if (g.to_y > f.y + f.h - 8) g.to_y - f.y - f.h + 8 else if (g.to_y < f.y) g.to_y - f.y else 0;
    if (right == 0 and down == 0) return false;
    const old = .{ ui.timeline.from, ui.timeline.under };
    scroll(ui, s, @as(f64, @floatFromInt(std.math.clamp(right, -40, 40))) / ui.timeline.per, std.math.clamp(@divTrunc(down, 2), -16, 16));
    if (old[0] == ui.timeline.from and old[1] == ui.timeline.under) return false;
    move(ui, s, g.to_x, g.to_y);
    return true;
}

/// Something new on a track: silence for the keys to fill, or a sound that somebody
/// chooses. It is as long as what is marked there.
fn fill(ui: *Ui, s: *Session, i: usize, tick: f64) void {
    const r = ui.timeline.range;
    const marked = r.long() > 0 and r.has(i) and tick >= @as(f64, @floatFromInt(r.from)) and tick <= @as(f64, @floatFromInt(r.to));
    // A whole bar, unless somebody works on something smaller.
    const by = @min(bar, @max(stepOf(ui), beat));
    const at = if (marked) r.from else s.time.meters.grid(@intFromFloat(tick), by)[0];
    switch (s.strips.items[i].sort()) {
        .midi => {
            // Up to the next clip.
            var long = if (marked) r.long() else @as(i64, Timeline.Meter.choices[s.time.meters.at(at).meter].bar());
            for (s.strips.items[i].line.items) |*b| if (b.at > at) {
                if (!marked) long = @min(long, b.at - at);
                break;
            };
            const id = Timeline.blank(s, i, at, @max(Timeline.shortest, long)) catch |e| return ui.say(e);
            heed(s, .{ .from = at, .to = at, .first = i, .last = i });
            open(ui, s, id);
            look(ui);
        },
        .audio => ui.wants = .{ .lay = .{ .strip = i, .tick = at } },
        .group => ui.say(error.NoGroupClips),
        .back => {},
    }
}
/// The same where the mark is.
pub fn new(ui: *Ui, s: *Session) void {
    const r = ui.timeline.range;
    fill(ui, s, @min(r.first, tracks(s) - 1), @floatFromInt(r.from));
}
/// Sounds go there, one behind the other. Without a track they get a new one.
pub fn receive(ui: *Ui, s: *Session, sounds: []const *Session.Slot, to: Place) !void {
    const i = to.strip orelse try s.addTrack(.audio);
    errdefer if (to.strip == null) s.removeStrip(i) catch {};
    var at = to.tick;
    var first: ?u32 = null;
    for (sounds) |c| {
        const id = try Timeline.add(s, i, at, c, null);
        if (first == null) first = id;
        at = Timeline.at(s, Timeline.find(s, id).?).end();
    }
    heed(s, .{ .from = to.tick, .to = at, .first = i, .last = i });
    open(ui, s, first orelse return);
    look(ui);
}
/// A place on a track, or on a new one.
pub const Place = struct { strip: ?usize, tick: i64 };
/// Puts a clip there that comes from elsewhere.
pub fn add(ui: *Ui, s: *Session, c: *const Session.Slot, to: Place) !void {
    const i = to.strip orelse return;
    const id = try Timeline.add(s, i, to.tick, c, null);
    heed(s, .{ .from = to.tick, .to = to.tick, .first = i, .last = i });
    open(ui, s, id);
    if (!ui.view_locked) ui.tab = .clip;
}
/// The mouse has carried a block away, and brings it back or a copy of it.
pub fn carry(ui: *Ui, s: *Session, id: u32, to: Place) !void {
    const all = extent(s, id) orelse return;
    const there = try Timeline.move(s, all, to.tick - all.from, @as(i64, @intCast(to.strip orelse return)) - @as(i64, @intCast(all.first)), ui.twin);
    heed(s, there);
    if (Timeline.under(s, there.first, there.from)) |b| open(ui, s, b.id);
}
/// The clips of a scene, behind what was put there before.
pub fn addScene(ui: *Ui, s: *Session, scene: usize) !void {
    const t = &ui.timeline;
    // What is marked, or behind everything else.
    const at = if (ui.view == .timeline) t.range.to else Timeline.end(s);
    const there = try Timeline.addScene(s, scene, at);
    if (ui.view == .timeline) {
        t.range = .{ .from = there.to, .to = there.to, .first = 0, .last = tracks(s) - 1 };
        Timeline.choose(s, s.open.strip);
        Timeline.begin(s, there.to);
        reveal(ui, s, 0, there.from, there.to);
    }
    heed(s, there);
    ui.status = style.print(&t.words, "Scene {d} is on the timeline from bar {d} to bar {d}.", .{ scene + 1, s.time.meters.at(there.from).number + 1, s.time.meters.at(there.to - 1).number + 1 });
}
/// What the menu and the keys with a command key ask for. False if this is about
/// something else.
pub fn command(ui: *Ui, s: *Session, what: Ui.Command) bool {
    const t = &ui.timeline;
    const about = subject(ui, s);
    switch (what) {
        .cut, .copy => {
            const r = about orelse return true;
            const x = Timeline.take(s, r) catch |e| {
                ui.say(e);
                return true;
            };
            if (x.items.len == 0) {
                Timeline.forget(s, x);
                ui.status = "Nothing is there to copy.";
                return true;
            }
            ui.shelve(s, .{ .part = x });
            if (what == .cut) erase(ui, s, r);
        },
        .paste => switch (ui.shelf) {
            .none, .tracks, .device => return false,
            .part => |x| {
                const there = Timeline.put(s, x, @min(t.range.first, tracks(s) - 1), t.range.from) catch |e| {
                    ui.say(e);
                    return true;
                };
                heed(s, there);
                attend(ui);
                mark(ui, s, there);
                reveal(ui, s, there.first, there.from, there.to);
            },
            .clip => |x| {
                const i = @min(t.range.first, tracks(s) - 1);
                const c = s.aimed(x.clip, &x.from, i) catch |e| {
                    ui.say(e);
                    return true;
                };
                defer s.discard(c);
                add(ui, s, c, .{ .strip = i, .tick = t.range.from }) catch |e| ui.say(e);
            },
        },
        .duplicate => {
            const r = about orelse return true;
            const there = Timeline.duplicate(s, r) catch |e| {
                ui.say(e);
                return true;
            };
            heed(s, there);
            if (t.range.long() > 0) mark(ui, s, there) else if (Timeline.under(s, there.first, there.from)) |b| open(ui, s, b.id);
            reveal(ui, s, there.first, there.from, there.to);
        },
        .delete => if (t.paced) |n| {
            t.paced = null;
            if (n == 0) ui.status = "The song always begins at some tempo. Drag it up or down, or double-click it for a number." else Timeline.dropTempo(s, n);
        } else if (t.flagged) |i| {
            t.flagged = null;
            if (i < s.time.marks.items.len) Timeline.unmark(s, i);
        } else erase(ui, s, about orelse return true),
        .rename => rename(ui, s),
        .all => if (!Timeline.empty(s)) {
            attend(ui);
            t.range = .{ .from = 0, .to = Timeline.end(s), .first = 0, .last = tracks(s) - 1 };
        },
        .new_clip => new(ui, s),
        .split => cut(ui, s),
        .join => join(ui, s),
        .loop_it => loopIt(ui, s),
        else => return false,
    }
    return true;
}
fn erase(ui: *Ui, s: *Session, r: Range) void {
    Timeline.clear(s, r) catch |e| return ui.say(e);
    if (s.time.open == null) Timeline.choose(s, @min(r.first, s.strips.items.len - 1));
}
/// Gives the mark that was touched last another name, or the open clip.
fn rename(ui: *Ui, s: *Session) void {
    if (ui.timeline.paced) |n| if (n <= s.time.tempos.items.len) return ui.typeTempo(s, n);
    if (ui.timeline.flagged) |i| if (i < s.time.marks.items.len) {
        ui.typing = .{ .mark = i };
        ui.text = s.time.marks.items[i].name;
        return;
    };
    if (s.time.open) |id| {
        ui.typing = .{ .clip = id };
        ui.text = s.opened().?.name;
    } else {
        ui.typing = .{ .track = s.open.strip };
        ui.text = s.strip().name;
    }
}
/// Cuts at both ends of what is marked, at the mark, or in the open clip where the
/// song is.
fn cut(ui: *Ui, s: *Session) void {
    const r = ui.timeline.range;
    const last = tracks(s) - 1;
    const done = Timeline.split(s, .{ .from = r.from, .to = r.to, .first = @min(r.first, last), .last = @min(r.last, last) }) catch |e| return ui.say(e);
    if (done) {
        // The second half is open then, for that is where the mark is.
        if (r.long() == 0) if (Timeline.under(s, @min(r.first, last), r.from)) |b| Timeline.show(s, b.id) catch |e| ui.say(e);
        return;
    }
    if (r.long() == 0) if (extent(s, s.time.open orelse 0)) |all| {
        const at = if (s.engine.where() != null) here(ui, s) else all.from;
        if (at > all.from and at < all.to) {
            _ = Timeline.split(s, .{ .from = at, .to = at, .first = all.first, .last = all.first }) catch |e| return ui.say(e);
            return;
        }
    };
    ui.status = "Click into a clip, below its title, where it should be cut.";
}
/// Takes cuts back in what is marked, at the mark, or at both ends of the open clip.
fn join(ui: *Ui, s: *Session) void {
    const last = tracks(s) - 1;
    var r = ui.timeline.range;
    r.first = @min(r.first, last);
    r.last = @min(r.last, last);
    var done = Timeline.join(s, r) catch |e| return ui.say(e);
    if (!done and r.long() == 0) if (extent(s, s.time.open orelse 0)) |all| {
        done = Timeline.join(s, all) catch |e| return ui.say(e);
    };
    ui.status = if (done) "Joined again." else "Nothing here to join. Only neighbours cut from one clip fit, as long as neither has changed.";
}
/// What is marked is played round and round from now on. Asked again, the song goes on.
pub fn loopIt(ui: *Ui, s: *Session) void {
    const l = &s.time.loop;
    const r = subject(ui, s) orelse return Timeline.toggleLoop(s);
    if (l.on and l.from == r.from and l.to == r.to) return Timeline.toggleLoop(s);
    Timeline.repeat(s, r.from, r.to);
    if (!l.on) Timeline.toggleLoop(s);
}

/// Keys that mean something here. False for all others.
pub fn key(ui: *Ui, s: *Session, ch: u16, mods: Ui.Mods) bool {
    const t = &ui.timeline;
    // The big clip editor covers it. Nothing is changed there that nobody can see.
    if (ui.expandedClip()) switch (ch) {
        '\r', 3, ',', '.', 'b', 'B', 0xf729, 0xf72b => {},
        0xf700...0xf703 => if (!mods.option) return false,
        else => return false,
    };
    switch (ch) {
        '\r', 3 => play(ui, s),
        '1'...'8' => edit(ui, s, tools[ch - '1']),
        'l', 'L' => loopIt(ui, s),
        'j', 'J' => join(ui, s),
        'f', 'F' => press(ui, s, .follow, 0, 0, false),
        'k', 'K' => press(ui, s, .add_mark, 0, 0, false),
        'y', 'Y' => press(ui, s, if (mods.shift) .clear_meter else .meter, 0, 0, false),
        'p', 'P' => press(ui, s, if (mods.shift) .{ .ramp = t.paced orelse 0 } else .add_tempo, 0, 0, false),
        ',' => walk(ui, s, -1),
        '.' => walk(ui, s, 1),
        'b', 'B' => s.backAll(),
        // Closer to what is marked, back to what was in sight before, and all of it.
        'z', 'Z' => {
            const r = subject(ui, s) orelse return true;
            if (t.before == null) t.before = .{ t.from, t.per };
            frame(ui, s, r.from, r.to);
        },
        'x', 'X' => if (t.before) |b| {
            t.before = null;
            t.from, t.per = b;
            scroll(ui, s, 0, 0);
        },
        'w', 'W' => frame(ui, s, 0, @max(Timeline.end(s), s.time.meters.span(0, 16))),
        '+', '=', '-' => {
            const f = shape(ui).field;
            zoom(ui, s, std.math.clamp(@divFloor(scale(ui).x(@floatFromInt(t.range.from)), 2), f.x, f.x + f.w), if (ch == '-') 0.7 else 1.0 / 0.7);
        },
        // To the beginning and to the end.
        0xf729 => go(ui, s, 0),
        0xf72b => go(ui, s, Timeline.end(s)),
        0xf700, 0xf701 => arrow(ui, s, 0, if (ch == 0xf700) -1 else 1, mods),
        0xf702, 0xf703 => arrow(ui, s, if (ch == 0xf702) -1 else 1, 0, mods),
        else => return false,
    }
    return true;
}
/// The arrows move what is marked, with Shift by whole bars, and otherwise the mark.
/// With Option they go to the next clip.
fn arrow(ui: *Ui, s: *Session, right: i64, below: i64, mods: Ui.Mods) void {
    const t = &ui.timeline;
    if (mods.option) return if (below == 0) next(ui, s, right) else track(ui, s, below);
    const step = if (mods.shift) @max(bar, stepOf(ui)) else @max(1, stepOf(ui));
    const limits = s.time.meters.grid(t.range.from - @as(i64, @intFromBool(right < 0)), step);
    const by = right * (limits[1] - limits[0]);
    if (subject(ui, s)) |r| {
        const last = tracks(s) - 1;
        const all = Range{ .from = r.from, .to = r.to, .first = r.first, .last = @min(r.last, last) };
        if (below == 0) return shift(ui, s, all, by, 0, false);
        if (holdsGroup(s, &all)) return;
        // Past what cannot have clips.
        var to = r.first;
        while (true) {
            const k = Groups.beside(s, to, below);
            if (k == to or k > last) return;
            to = k;
            if (!several(s, to)) break;
        }
        const down = @as(i64, @intCast(to)) - @as(i64, @intCast(r.first));
        if (@as(i64, @intCast(all.last)) + down > last) return;
        return shift(ui, s, all, by, down, false);
    }
    if (below != 0) return track(ui, s, below);
    const at = std.math.clamp(t.range.from + by, 0, longest - bar);
    put(ui, s, @min(t.range.first, tracks(s) - 1), at);
    reveal(ui, s, t.range.first, at, at);
}
/// To the track above or below. The mark comes along.
fn track(ui: *Ui, s: *Session, by: i64) void {
    const to = Groups.beside(s, s.open.strip, by);
    const i = if (to < tracks(s)) to else @min(s.open.strip, tracks(s) - 1);
    Timeline.choose(s, i);
    ui.timeline.range = .{ .from = ui.timeline.range.from, .to = ui.timeline.range.from, .first = i, .last = lastOf(s, i) };
    reveal(ui, s, i, ui.timeline.range.from, ui.timeline.range.from);
}
/// To the clip before or behind.
pub fn next(ui: *Ui, s: *Session, by: i64) void {
    const all = s.strip().line.items;
    if (all.len == 0) return;
    const at = if (s.time.open) |id| if (Timeline.find(s, id)) |r| Timeline.at(s, r).at else ui.timeline.range.from else ui.timeline.range.from;
    var best: ?usize = null;
    for (all, 0..) |*b, i| {
        if (by > 0 and b.at > at) {
            best = i;
            break;
        }
        if (by < 0 and b.at < at) best = i;
    }
    const b = all[best orelse if (s.time.open == null) (if (by > 0) all.len - 1 else 0) else return];
    lookAt(ui, s, b.id);
}
/// What the controls of a device do that go through the grid.
pub fn walkTo(ui: *Ui, s: *Session, right: i32, below: i32) void {
    attend(ui);
    if (right != 0) track(ui, s, right) else next(ui, s, below);
}

/// The page is turned to the timeline, or away from it.
pub fn enter(ui: *Ui, s: *Session) void {
    const t = &ui.timeline;
    if (ui.focus == .clip or ui.focus == .notes and s.slot() == null) ui.focus = .timeline;
    if (s.time.open == null) {
        // What was open before is open again, unless it hides in a group by now.
        const again = if (t.left) |id| Timeline.find(s, id) else null;
        if (again != null and !Groups.hidden(s, again.?.strip)) Timeline.show(s, t.left.?) catch {} else Timeline.choose(s, s.open.strip);
    }
    t.left = null;
    t.seen = null;
    const at = Timeline.place(s);
    reveal(ui, s, s.open.strip, at, at);
}
pub fn leave(ui: *Ui, s: *Session) void {
    ui.timeline.left = s.time.open;
    if (ui.focus == .timeline) ui.focus = .clip;
    s.show(s.open);
}

/// Where something would go that the mouse brings along.
pub fn aim(ui: *Ui, s: *const Session, what: Ui.Carried, cargo: Ui.Cargo, x: i32, y: i32) ?Ui.Goal {
    const f = shape(ui).field;
    const n = s.strips.items.len;
    const i = rowAt(ui, s, y);
    if (y < f.y) return null;
    const head = Area{ .x = f.x - heads, .y = 0, .w = heads + f.w, .h = 0 };
    if (cargo == .track) {
        const line = struct {
            fn at(all: Area, down: i32) Area {
                return .{ .x = all.x, .y = down, .w = all.w, .h = 3 };
            }
        }.at;
        const to = i orelse return ui.between(s, what.track, .{ .before = tracks(s) }, line(head, free(ui, s).y - 2), free(ui, s));
        if (to >= n) return null;
        const r = rowOf(ui, s, to);
        const w = Groups.gap(s, what.track, to, @as(f32, @floatFromInt(y - r.y)) / @as(f32, @floatFromInt(r.h + gap)));
        const at = if (w.before > to) blk: {
            const last = rowOf(ui, s, w.before - 1);
            break :blk last.y + last.h;
        } else rowOf(ui, s, w.before).y - 3;
        return ui.between(s, what.track, w, line(head, at), .{ .x = head.x, .y = r.y, .w = head.w, .h = r.h });
    }
    const at = stuck(ui, s, @max(0, scale(ui).tickAt(@max(x, f.x))));
    const left = std.math.clamp(@divFloor(scale(ui).x(@floatFromInt(at)), 2), f.x, f.x + f.w - 3);
    const to = i orelse {
        // A new track, and on it the sounds from there on.
        const a = free(ui, s);
        if (cargo == .clip or what == .module) return null;
        if ((cargo == .file or cargo == .paper) and x >= f.x) return .{ .to = .{ .lane = .{ .strip = null, .tick = at } }, .at = .{ .x = left, .y = a.y + 4, .w = 3, .h = a.h - 8 } };
        return .{ .to = .fresh, .at = .{ .x = head.x + 2, .y = a.y + 2, .w = head.w - 4, .h = a.h - 4 }, .fits = cargo != .part };
    };
    const r = rowOf(ui, s, to);
    const sort: ?Session.Kind = if (to < n) s.strips.items[to].sort() else null;
    if (cargo == .file and sort == .audio or cargo == .paper and sort == .midi) return .{ .to = .{ .lane = .{ .strip = to, .tick = if (x >= f.x) at else Timeline.place(s) } }, .at = .{ .x = left, .y = r.y, .w = 3, .h = r.h } };
    if (cargo == .clip) {
        if (sort == null or sort == .back or x < f.x) return null;
        const from: usize, const long: i64 = switch (what) {
            .cell => |spot| .{ spot.strip, (s.at(spot) orelse return null).length() },
            .block => |id| blk: {
                const b = Timeline.find(s, id) orelse return null;
                break :blk .{ b.strip, Timeline.at(s, b).long };
            },
            else => return null,
        };
        const right = std.math.clamp(@divFloor(scale(ui).x(@floatFromInt(at + long)), 2), left + 4, f.x + f.w);
        return .{ .to = .{ .lane = .{ .strip = to, .tick = at } }, .at = .{ .x = left, .y = r.y, .w = right - left, .h = r.h }, .fits = s.strips.items[from].sort() == sort };
    }
    var goal = ui.onto(s, cargo, to);
    goal.at = .{ .x = head.x, .y = r.y, .w = head.w, .h = r.h };
    return goal;
}

/// The title of the lower part: the track, where the open clip lies, and its name.
pub fn titleOf(s: *const Session, name: []const u8, buf: []u8) []const u8 {
    const r = Timeline.find(s, s.time.open orelse return name) orelse return name;
    var at: [24]u8 = undefined;
    var more: [32]u8 = undefined;
    return style.print(buf, "{s} · bar {s} · {s}", .{ name, blocks.position(s, Timeline.at(s, r).at, &at), grid.clipName(s.opened() orelse return name, &more) });
}
/// What is being recorded along the timeline.
pub fn records(s: *const Session, buf: *[160]u8) []const u8 {
    var names: [2][Label.room + 8]u8 = undefined;
    var first: [2][]const u8 = undefined;
    var n: usize = 0;
    for (0..s.strips.items.len) |i| if (s.trail.wants(s, i)) {
        if (n < 2) first[n] = style.fit(s.title(i, &names[n]), 20);
        n += 1;
    };
    var little: [60]u8 = undefined;
    const what = switch (n) {
        0 => "Nothing",
        1 => first[0],
        2 => style.print(&little, "{s} and {s}", .{ first[0], first[1] }),
        else => style.print(&little, "{s} and {d} more tracks", .{ first[0], n - 1 }),
    };
    return style.print(buf, "{s} {s}{s}. REC ends that and the song goes on, STOP ends both.", .{ if (Timeline.counted(s) != null) "Counts, then records" else "Records", what, if (s.time.loop.on) ", each time around a take" else "" });
}
/// What the foot of the window says.
pub fn hint(ui: *const Ui, s: *const Session) []const u8 {
    if (ui.timeline.paced) |n| {
        if (n == 0) return "Drag the starting tempo up or down. Double-click later in this lane to add a tempo point, then click STEP to ramp to it.";
        return "Shift+P switches between a step and a ramp into this point. Drag to move or adjust, Shift for tenths. Double-click to type. Delete removes it.";
    }
    if (Timeline.empty(s)) return "Drag clips and sounds here. TIMELINE also opens while you hold a clip of the grid. Or press WRITE, launch clips in the grid, and they come here as you play them.";
    for (0..s.strips.items.len) |i| if (away(s, i)) return "The grid has the grey tracks. BACK gives them back to the timeline, and so does ← at the head of each.";
    if (ui.timeline.range.long() > 0) return "This part can be moved, copied, deleted or looped. The arrows move it, with Shift by bars. Z looks closer, and X goes back.";
    return "Drag a clip by its title, with Option a copy of it, or pull at its ends. Below the titles, draw across time to mark a part. A double click makes a new clip.";
}
