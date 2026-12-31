//! The score: the notes of the open clip on staves. Like the piano roll and the tracker
//! it is a way into the same notes, those on the lane of the keys. What the sequencer
//! adds is written as well, but dimly, for it can only be changed as notes. The notes
//! stay as they were played. Only the picture is tidy.
//!
//! The picture is engraved again when something has changed. It gives each value its own
//! width, so time is not even in it: `Page` knows where each tick is.
const std = @import("std");
const theory = @import("theory");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Track = @import("../../rack/track.zig");
const Screen = @import("../screen.zig");
const signs = @import("../signs.zig");
const style = @import("style.zig");
const clip = @import("clip.zig");
const notes = @import("notes.zig");
const Tools = @import("tools.zig");
const Verse = @import("verse.zig");
const Papers = @import("../papers.zig");
const Area = style.Area;
const Sign = signs.Sign;
const write = theory.write;
const Key = theory.Key;
const Note = Track.Clip.Played;
const State = @This();

const most = Track.Clip.max_played;
const beat = write.beat;
/// Notes of the sequencer have numbers from here on.
const foreign = 1 << 20;
/// The velocities of pp, p, mp, mf, f and ff.
const levels = [_]u7{ 36, 52, 66, 80, 98, 116 };
const level_names = [_][]const u8{ "pp", "p", "mp", "mf", "f", "ff" };

/// Instead of the rest of the clip view.
on: bool = false,
/// The value that is written next: 0 is a whole note and 5 a thirty-second.
value: write.Value = .{},
velocity: u7 = 80,
staves: write.Staves = .auto,
/// The finest value that is written, as parts of a beat.
fine: u8 = 4,
/// Where the last note was written. The next letter goes to the place nearest to it.
place: i32 = 32,
/// What is marked was written just now, so a value is meant for the next one.
fresh: bool = false,
follow: bool = true,
/// How far the music is scrolled, in device pixels.
from: i32 = 0,
under: i32 = 0,
zoom: f32 = 1,
shown: u32 = 0,
held: struct { clip: u32 = 0, key: Key = .{} } = .{},
page: ?*Page = null,
/// The live score under the CHORDS strip has no clip, and keeps its own scroll
/// position so returning to the piano roll or clip score loses no place.
harmony: bool = false,
progression: struct {
    page: ?*Page = null,
    from: i32 = 0,
    under: i32 = 0,
    at: ?u32 = null,
} = .{},
/// Where the ticks were when the mouse went down, for the picture changes under it.
still: std.ArrayList(Column) = .empty,

pub const Press = union(enum) {
    sheet,
    /// A note by its number in the clip.
    head: u32,
    value: u3,
    dot,
    triplet,
    rest,
    sign: write.Sign,
    touch: write.Touch,
    level: usize,
    meter,
    staves,
    fine,
    swing,
    key,
    follow,
    save: enum { xml, midi },
    bar: i32,
    pick_chord: usize,
    ideas,
};
const How = enum { move, band };
pub const Grip = struct { clip: u32, how: How, grabbed: usize = 0, x: i32, y: i32, to_x: i32, to_y: i32, tick: f64 };

const Column = struct { tick: u32, x: i32 };
/// The first head of a note, from the beginning of the music and the top of the picture.
const Spot = struct { note: u32, x: i32, y: i32 };
pub const Page = struct {
    score: write.Score,
    seed: u64,
    /// Which of the sizes the signs have, and its device pixels between two lines.
    size: usize,
    space: i32,
    /// In the order of time. The last one is the end.
    columns: []const Column,
    /// Where each bar begins, and the end.
    bars: []const i32,
    /// Whether a bar has two voices, for each staff.
    parted: []const [2]bool,
    spots: []const Spot,
    /// Room for the clefs, and the music behind it.
    left: i32,
    width: i32,
    /// The top line of each staff, from the top of the picture, and all of it.
    tops: [2]i32,
    height: i32,
    /// Where the words are, if there are any.
    words: ?i32,

    fn x(p: *const Page, tick: f64) i32 {
        return xIn(p.columns, tick);
    }
    fn y(p: *const Page, staff: usize, place: i32) i32 {
        return p.tops[staff] + @divTrunc((p.score.bottom(staff) + 8 - place) * p.space, 2);
    }
    /// The staff nearest to a height, and the place on it.
    fn placeAt(p: *const Page, at: i32) i32 {
        var staff: usize = 0;
        if (p.score.staves > 1 and at > @divTrunc(p.tops[0] + 4 * p.space + p.tops[1], 2)) staff = 1;
        return p.score.bottom(staff) + 8 - @divFloor((at - p.tops[staff]) * 2 + @divTrunc(p.space, 2), p.space);
    }
    fn head(p: *const Page) i32 {
        return signs.mask(p.size, .black).w;
    }
};
fn xIn(all: []const Column, tick: f64) i32 {
    var lo: usize = 0;
    var hi = all.len - 1;
    while (lo + 1 < hi) {
        const mid = (lo + hi) / 2;
        if (fl(all[mid].tick) <= tick) lo = mid else hi = mid;
    }
    const a = all[lo];
    const b = all[@min(lo + 1, all.len - 1)];
    if (b.tick <= a.tick) return a.x;
    return a.x + @as(i32, @intFromFloat(@round(std.math.clamp((tick - fl(a.tick)) / fl(b.tick - a.tick), 0, 1) * fl(b.x - a.x))));
}
fn tickIn(all: []const Column, x: i32) f64 {
    var lo: usize = 0;
    var hi = all.len - 1;
    while (lo + 1 < hi) {
        const mid = (lo + hi) / 2;
        if (all[mid].x <= x) lo = mid else hi = mid;
    }
    const a = all[lo];
    const b = all[@min(lo + 1, all.len - 1)];
    if (b.x <= a.x) return fl(a.tick);
    return fl(a.tick) + std.math.clamp(fl(x - a.x) / fl(b.x - a.x), 0, 1) * fl(b.tick - a.tick);
}
fn fl(x: anytype) f64 {
    return @floatFromInt(x);
}

pub fn deinit(t: *State, alloc: std.mem.Allocator) void {
    t.still.deinit(alloc);
    t.forget(alloc);
}
pub fn forget(t: *State, alloc: std.mem.Allocator) void {
    discard(&t.page, alloc);
    discard(&t.progression.page, alloc);
    t.progression = .{};
    t.harmony = false;
}
fn discard(cache: *?*Page, alloc: std.mem.Allocator) void {
    if (cache.*) |p| {
        p.score.deinit();
        alloc.destroy(p);
    }
    cache.* = null;
}
fn openClip(s: *const Session) ?*Track.Clip {
    return if (s.slot()) |n| &n.clip else null;
}
fn drums(s: *const Session) bool {
    return s.lane() == Track.drum_lane;
}
/// The key of the song, or else the one that the notes of the clip are in.
pub fn keyOf(s: *const Session) Key {
    if (s.chords.key != null or s.chords.on()) return s.chords.home;
    const c = openClip(s) orelse return .{};
    if (rowKey(s)) |k| return k;
    var list: [most]theory.hear.Note = undefined;
    var n: usize = 0;
    for (c.notes()) |m| if (m.lane != Track.drum_lane) {
        list[n] = .{ .start = m.start, .length = m.length, .pitch = m.pitch };
        n += 1;
    };
    return theory.hear.keyOf(list[0..n]) orelse .{};
}
/// The same for the score. A key that was found stays while somebody writes, for every
/// note could make it another one. An empty clip begins in C.
pub fn keyIn(ui: *Ui, s: *const Session) Key {
    if (rowKey(s)) |k| return k;
    if (s.chords.key != null or s.chords.on()) return s.chords.home;
    const c = openClip(s) orelse return .{};
    const t = &ui.score;
    if (t.held.clip != c.id) t.held = .{ .clip = c.id, .key = if (c.count < 5) .{} else keyOf(s) };
    return t.held.key;
}
/// A clip can transpose the progression without changing the song editor.
pub fn rowKey(s: *const Session) ?Key {
    const c = openClip(s) orelse return null;
    if (c.native_key == null) return null;
    return .{ .tonic = c.settings.root, .scale = c.settings.scale };
}

pub fn visibleChords(s: *const Session, long: u32, room: []write.At) []write.At {
    if (openClip(s)) |c| if (c.scene_chords.on()) {
        const list = c.scene_chords.over(visibleAt(s), long, room);
        for (list) |*step| step.chord = c.inRow(step.chord);
        return list;
    };
    return s.chords.over(visibleAt(s), long, room);
}
/// Where edits go on the timeline, independent of the transport.
pub fn placeOf(s: *const Session) f64 {
    const id = s.time.open orelse return 0;
    if (!s.time.front) return 0;
    const at = Session.Timeline.find(s, id) orelse return 0;
    return @floatFromInt(@max(0, Session.Timeline.at(s, at).origin()));
}
/// Where the visible pass begins in the round of the chords.
pub fn visibleAt(s: *const Session) f64 {
    const c = openClip(s) orelse return 0;
    return @floatFromInt(clip.songOrigin(s) + clip.passOf(s, c) * c.length());
}
fn meterOf(c: *const Track.Clip) write.Meter {
    return write.meters[c.meter];
}

/// The palette is under the buttons of the clip, and the music fills the rest.
const strip_h = 28;
const names_h = 34;
const words_h = 34;
fn field(ui: *const Ui, s: *const Session) Area {
    const d = ui.areas().detail;
    const y = clip.under(ui, s) + strip_h + 6;
    return .{ .x = d.x + 16, .y = y, .w = d.w - 32, .h = @max(0, d.y + d.h - y - 8) };
}

/// Writes the picture again if it would not look the same.
fn engrave(ui: *Ui, s: *const Session, c: *const Track.Clip, f: Area) !*Page {
    const t = &ui.score;
    const alloc = s.engine.alloc;
    const long: u32 = @intCast(c.length());
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const tmp = arena.allocator();
    var list: std.ArrayList(write.Note) = .empty;
    for (c.notes(), 0..) |m, i| if (m.lane == s.lane() and m.start < long) {
        try list.append(tmp, .{ .start = m.start, .length = @min(m.length, long - m.start), .pitch = m.pitch, .velocity = m.velocity, .touch = m.touch, .sign = m.sign, .sung = m.sung, .index = @intCast(i) });
    };
    if (c.sequencer) {
        const pass = clip.passOf(s, c);
        for (ui.work.sequenceAt(c, pass, clip.songOrigin(s)), 0..) |m, i| {
            const at = m.tick - pass * long;
            if (m.lane != s.lane() or at < 0 or at >= long) continue;
            try list.append(tmp, .{ .start = @intCast(at), .length = @intCast(std.math.clamp(m.end - m.tick, 1, long - at)), .pitch = m.pitch, .velocity = m.velocity, .index = @intCast(foreign + i) });
        }
    }
    const chords = visibleChords(s, long, try tmp.alloc(write.At, theory.Harmony.most));
    const how = write.Options{ .key = keyIn(ui, s), .meter = meterOf(c), .staves = t.staves, .drums = drums(s), .fine = t.fine, .swing = c.swing, .long = long, .chords = chords };
    var h = std.hash.Wyhash.init(0);
    for (list.items) |*n| {
        for ([_]u32{ n.start, n.length, n.pitch, @backingInt(n.touch), @backingInt(n.sign), n.index, @backingInt(n.sung.after) }) |v| h.update(std.mem.asBytes(&v));
        h.update(&n.sung.letters);
    }
    for (chords) |x| for ([_]u32{ x.at, x.chord.root, @backingInt(x.chord.kind), if (x.chord.bass) |b| b else 99 }) |v| h.update(std.mem.asBytes(&v));
    for ([_]u32{ how.key.tonic, how.key.scale, c.meter, @backingInt(how.staves), @intFromBool(how.drums), how.fine, @intFromBool(how.swing), long, @intCast(f.w), @intCast(f.h), @bitCast(t.zoom), c.id }) |v| h.update(std.mem.asBytes(&v));
    const seed = h.final();
    if (t.page) |p| if (p.seed == seed) return p;

    return renderPage(alloc, &t.page, seed, list.items, how, c, f, t.zoom, ui.typing == .sung);
}
fn renderPage(alloc: std.mem.Allocator, cache: *?*Page, seed: u64, list: []const write.Note, how: write.Options, c: ?*const Track.Clip, f: Area, zoom: f32, typing: bool) !*Page {
    const p = try alloc.create(Page);
    errdefer alloc.destroy(p);
    const score = try write.write(alloc, list, how);
    // From its place in the list to its number in the clip or the progression.
    for (score.items) |*x| for (x.heads[0..x.count]) |*y| {
        y.note = list[y.note].index;
    };
    p.* = try lay(score, c, f, zoom, typing, if (c == null) how.chords else &.{});
    p.seed = seed;
    discard(cache, alloc);
    cache.* = p;
    return p;
}
/// Finds a size that fits, and a place for everything.
fn lay(from: write.Score, own: ?*const Track.Clip, f: Area, zoom: f32, typing: bool, labels: []const write.At) !Page {
    var score = from;
    errdefer score.deinit();
    const a = score.arena.allocator();
    const bar = score.meter.bar();
    const over, const below, const between = reach(score);
    const two = score.staves > 1;
    const spaces = over[0] + 4 + if (two) between + 4 + below[1] else below[0];
    // Words have a row of their own below the first staff.
    const sings = typing or for (score.items) |*x| {
        if (wordsOf(own, x) != null) break true;
    } else false;
    const row: i32 = if (sings) words_h else 0;
    const room = f.h * 2 - names_h - row;
    var size: usize = signs.spaces.len - 1;
    while (size > 0 and spaces * signs.spaces[size] > room) size -= 1;
    const sp = signs.spaces[size];
    const top = names_h + over[0] * sp + @max(0, @divTrunc(room - spaces * sp, 2));

    // The clefs, the signature and the meter stay where they are.
    var left = @divTrunc(sp * 9, 2);
    left += @as(i32, @intCast(@abs(score.signature))) * sp + sp * 2 + @as(i32, if (score.meter.beats > 9) sp else 0) + @divTrunc(sp, 2);

    const parted = try a.alloc([2]bool, score.bars);
    @memset(parted, .{ false, false });
    for (score.items) |x| if (x.voice == 1) {
        parted[x.at / bar][x.staff] = true;
    };
    const view: f32 = @floatFromInt(f.w * 2 - left - sp);
    const columns, const lines = try spread(a, score.items, score.bars, bar, sp, labels, own, score.key, view, zoom);

    var p = Page{ .score = undefined, .seed = 0, .size = size, .space = sp, .columns = columns, .bars = lines, .parted = parted, .spots = &.{}, .left = left, .width = lines[score.bars], .tops = .{ top, top + (4 + between) * sp + row }, .height = names_h + spaces * sp + row, .words = if (sings) top + (4 + if (two) @min(below[0], between - over[1]) else below[0]) * sp else null };
    p.score = score;
    var spots: std.ArrayList(Spot) = .empty;
    for (score.items) |*y| for (y.slice()) |n| if (!n.held) try spots.append(a, .{ .note = n.note, .x = p.x(fl(y.at)), .y = p.y(y.staff, n.place) });
    p.spots = spots.items;
    // The arena has grown since.
    p.score.arena = score.arena;
    return p;
}
/// How far the notes go over and under each staff, in spaces, and the room between two
/// staves.
fn reach(score: write.Score) struct { [2]i32, [2]i32, i32 } {
    var over: [2]i32 = @splat(3);
    var below: [2]i32 = @splat(3);
    for (score.items) |*x| for (x.slice()) |n| {
        const low = score.bottom(x.staff);
        const stem: i32 = if (x.value.size > 0) 7 else 0;
        const up = @divFloor(n.place + (if (x.up) stem else 2) - low - 8 + 1, 2) + 1;
        const down = @divFloor(low - n.place + (if (x.up) 2 else stem) + 1, 2) + 1;
        over[x.staff] = @min(12, @max(over[x.staff], up));
        below[x.staff] = @min(12, @max(below[x.staff], down));
    };
    const between = if (score.staves > 1) @max(5, @max(below[0] + 1, over[1] + 1, @divTrunc(3 * (below[0] + over[1]), 4))) else 0;
    return .{ over, below, between };
}
/// Gives each moment of these values its place, and says where the bars begin. The items
/// are in the order of time, and may be those of several parts.
fn spread(a: std.mem.Allocator, items: []const write.Item, bars: u32, bar: u32, sp: i32, labels: []const write.At, own: ?*const Track.Clip, sung_key: Key, view: f32, zoom: f32) !struct { []Column, []i32 } {
    // For each column what it needs before it, and what the value takes that can be
    // stretched.
    const Cell = struct { tick: u32, fixed: f32, soft: f32, opens: bool };
    var cells: std.ArrayList(Cell) = .empty;
    var label: usize = 0;
    var i: usize = 0;
    const unit: f32 = @floatFromInt(sp);
    var fixed: f32 = 0;
    var soft: f32 = 0;
    for (0..bars) |b| {
        const start: u32 = @intCast(b * bar);
        var last: ?usize = null;
        // What the words of a column need, and those of the one before it.
        var least: f32 = 0;
        var held: f32 = 0;
        try cells.append(a, .{ .tick = start, .fixed = 1.3 * unit, .soft = 0, .opens = true });
        while (i < items.len and items[i].at < start + bar) {
            const at = items[i].at;
            var marks: i32 = 0;
            var wide: f32 = 0;
            var says: f32 = 0;
            while (i < items.len and items[i].at == at) : (i += 1) {
                var n: i32 = 0;
                for (items[i].slice()) |y| n += @intFromBool(y.shown);
                marks = @max(marks, @min(n, 3));
                if (items[i].value.dotted) wide = 0.5 * unit;
                if (wordsOf(own, &items[i])) |q| says = @floatFromInt((Screen.measure(.small, q.text(), 0) + 10) * 2);
            }
            // Keep room for every extended chord name, even on a 32nd grid.
            while (label < labels.len and labels[label].at < at) label += 1;
            if (label < labels.len and labels[label].at == at) {
                var buf: [theory.Chord.longest]u8 = undefined;
                const name = labels[label].chord.text(sung_key, &buf);
                says = @floatFromInt((Screen.measure(.body, name, 0) + 10) * 2);
            }
            const need = @as(f32, @floatFromInt(marks)) * 1.05 * unit;
            if (at != start) try cells.append(a, .{ .tick = at, .fixed = 0, .soft = 0, .opens = false });
            const cell = &cells.items[cells.items.len - 1];
            cell.fixed += need;
            least = says;
            if (last) |k| cells.items[k].soft = @max(widthOf(at - cells.items[k].tick) * unit, held);
            cell.soft = @max(widthOf(start + bar - at) * unit + wide, least);
            held = least;
            last = cells.items.len - 1;
        }
        const k = last orelse cells.items.len - 1;
        cells.items[k].soft = @max(cells.items[k].soft, if (cells.items[k].opens) 7 * unit else 0);
    }
    for (cells.items) |c| {
        fixed += c.fixed;
        soft += c.soft;
    }
    const k = zoom * std.math.clamp((view - fixed) / soft, 1, 2.4);
    const columns = try a.alloc(Column, cells.items.len + 1);
    const lines = try a.alloc(i32, bars + 1);
    var x: f32 = 0;
    var b: usize = 0;
    for (cells.items, columns[0..cells.items.len]) |c, *to| {
        if (c.opens) {
            lines[b] = @intFromFloat(@round(x));
            b += 1;
        }
        x += c.fixed;
        to.* = .{ .tick = c.tick, .x = @intFromFloat(@round(x)) };
        x += c.soft * k;
    }
    lines[b] = @intFromFloat(@round(x));
    columns[cells.items.len] = .{ .tick = bars * bar, .x = lines[b] };
    return .{ columns, lines };
}

// Several parts under one another, with one width for each moment, so that what sounds
// together stands together. All measures are device pixels.

/// The room for the name of a part above its staff.
const title = 34;
pub const Stacked = struct {
    parts: []Part = &.{},
    /// Room for the clefs, the music behind it, and all of them from top to bottom.
    left: i32 = 0,
    width: i32 = 0,
    height: i32 = 0,
    pub const Part = struct { page: Page, top: i32, tall: i32 };
};
/// Engraves the parts for a picture that is `wide`. Everything lives in `a`, which has
/// to be an arena. `hows` must agree on the meter and the length.
pub fn stack(a: std.mem.Allocator, lists: []const []const write.Note, hows: []const write.Options, wide: i32, size: usize, zoom: f32) !Stacked {
    var out = Stacked{};
    if (lists.len == 0) return out;
    const sp = signs.spaces[size];
    const parts = try a.alloc(Stacked.Part, lists.len);
    var every: std.ArrayList(write.Item) = .empty;
    var signature: i32 = 0;
    for (parts, lists, hows) |*part, list, how| {
        const score = try write.write(a, list, how);
        for (score.items) |*x| for (x.heads[0..x.count]) |*y| {
            y.note = list[y.note].index;
        };
        try every.appendSlice(a, score.items);
        signature = @max(signature, @as(i32, @intCast(@abs(score.signature))));
        const over, const below, const between = reach(score);
        const two = score.staves > 1;
        const top = title + over[0] * sp;
        const tall = title + (over[0] + 4 + if (two) between + 4 + below[1] else below[0]) * sp;
        part.* = .{ .page = .{ .score = score, .seed = 0, .size = size, .space = sp, .columns = &.{}, .bars = &.{}, .parted = &.{}, .spots = &.{}, .left = 0, .width = 0, .tops = .{ top, top + (4 + between) * sp }, .height = tall, .words = null }, .top = out.height, .tall = tall };
        out.height += tall;
    }
    std.mem.sort(write.Item, every.items, {}, struct {
        fn before(_: void, x: write.Item, y: write.Item) bool {
            return x.at < y.at;
        }
    }.before);
    const first = parts[0].page.score;
    const meter = first.meter;
    const bar = meter.bar();
    out.left = @divTrunc(sp * 9, 2) + signature * sp + sp * 2 + @as(i32, if (meter.beats > 9) sp else 0) + @divTrunc(sp, 2);
    const columns, const lines = try spread(a, every.items, first.bars, bar, sp, &.{}, null, first.key, @floatFromInt(wide - out.left - sp), zoom);
    out.width = lines[first.bars];
    for (parts) |*part| {
        const p = &part.page;
        const parted = try a.alloc([2]bool, first.bars);
        @memset(parted, .{ false, false });
        for (p.score.items) |x| if (x.voice == 1) {
            parted[x.at / bar][x.staff] = true;
        };
        p.columns = columns;
        p.bars = lines;
        p.parted = parted;
        p.left = out.left;
        p.width = out.width;
        var spots: std.ArrayList(Spot) = .empty;
        for (p.score.items) |*y| for (y.slice()) |n| if (!n.held) try spots.append(a, .{ .note = n.note, .x = p.x(fl(y.at)), .y = p.y(y.staff, n.place) });
        p.spots = spots.items;
    }
    out.parts = parts;
    return out;
}
/// Where a tick stands, from the beginning of the music.
pub fn stackedX(st: *const Stacked, tick: f64) i32 {
    return if (st.parts.len == 0) 0 else xIn(st.parts[0].page.columns, tick);
}
/// What a point is about, in device pixels from the beginning of the music and the top
/// of the picture: a note by its number, the place on the staff and the time.
pub fn stackedAt(st: *const Stacked, k: usize, x: i32, y: i32) struct { note: ?u32, place: i32, tick: f64 } {
    const part = &st.parts[k];
    const p = &part.page;
    const deep = y - part.top;
    var best: ?Spot = null;
    for (p.spots) |q| {
        if (x < q.x - 5 or x > q.x + p.head() + 5 or @abs(deep - q.y) > @divTrunc(p.space, 2) + 2) continue;
        if (best == null or @abs(deep - q.y) < @abs(deep - best.?.y)) best = q;
    }
    return .{ .note = if (best) |q| q.note else null, .place = p.placeAt(if (best) |q| q.y else deep), .tick = tickIn(p.columns, if (best) |q| q.x else @max(0, x)) };
}
/// The line for whoever writes at a tick.
pub fn lineFor(ui: *const Ui, c: *const Track.Clip, tick: f64) u32 {
    return ui.score.lineAt(c, tick, true);
}
/// Remembers where the ticks were, for the picture changes under the mouse.
pub fn keepColumns(ui: *Ui, s: *Session, st: *const Stacked) bool {
    ui.score.still.clearRetainingCapacity();
    ui.score.still.appendSlice(s.engine.alloc, st.parts[0].page.columns) catch return false;
    return true;
}
/// Moves what is marked: `x` is where the mouse is in the music, `tick` where it took
/// hold, and `up` how far it has gone up, in device pixels.
pub fn moveStacked(ui: *Ui, s: *Session, st: *const Stacked, grabbed: usize, far: bool, x: i32, tick: f64, up: i32) void {
    const t = &ui.score;
    const c = openClip(s) orelse return;
    if (t.still.items.len == 0 or st.parts.len == 0) return;
    const sp = st.parts[0].page.space;
    const base = ui.roll.base[0..ui.roll.base_count];
    const held = base[grabbed];
    const start = write.straight(held.start, c.swing);
    const to = if (far) write.straight(t.lineAt(c, @max(0, fl(held.start) + tickIn(t.still.items, x) - tick), true), c.swing) else start;
    shift(ui, s, base, @as(i64, to) - start, @divFloor(up * 2 + @divTrunc(sp, 2), sp), false);
}
/// Draws into `f`, which the caller has made the only place that may be painted. Notes
/// with a number of `repeated` or more are dim. The part `cursor` shows where the next
/// note is written.
pub fn drawStacked(ui: *Ui, s: *const Session, st: *const Stacked, f: Area, from: i32, under: i32, now: ?f64, names: []const []const u8, clips: []const ?*const Track.Clip, cursor: ?usize) void {
    const g = &ui.screen;
    _ = s;
    for (st.parts, names, clips, 0..) |*part, name, c, k| {
        const p = &part.page;
        const top = f.y * 2 + part.top - under;
        if (top > (f.y + f.h) * 2 or top + part.tall < f.y * 2) continue;
        const o = Pen{ .ui = ui, .g = g, .p = p, .c = c, .silent = true, .x = f.x * 2 + p.left - from, .y = top, .left = f.x * 2 + p.left - 4 * p.space, .right = (f.x + f.w) * 2 + 4 * p.space, .now = now, .color = style.cv };
        o.staves();
        o.music();
        if (cursor == k) o.cursor(ui.roll.at);
        if (now) |at| g.fine(o.x + p.x(at), top + title, 3, part.tall - title, style.cv);
        o.clefs(.{ .x = f.x, .y = @divFloor(top + title, 2), .w = f.w, .h = @divFloor(part.tall - title, 2) });
        g.text(.small, f.x + 4, @divFloor(top, 2) + 2, style.teal, name);
        g.rect(f.x, @divFloor(top + part.tall, 2) - 1, f.w, 1, style.edge);
    }
}
pub const repeated = foreign;

/// In spaces.
fn widthOf(ticks: u32) f32 {
    return 1.75 + 0.78 * @log2(@max(1, @as(f32, @floatFromInt(ticks)) / write.shortest));
}

// What the mouse does.
fn rate(t: *const State) u32 {
    // Something that is written lands on lines of its own value, and at least on eighths.
    return @min(beat / 2, t.value.ticks());
}
/// The line of the grid of the chosen value at or before a tick, for whoever writes
/// there.
fn lineAt(t: *const State, c: *const Track.Clip, tick: f64, near: bool) u32 {
    const by = t.rate();
    const even: u32 = @intFromFloat(@max(0, tick));
    const at = write.straight(even, c.swing) + if (near) by / 2 else 0;
    return write.swung(at / by * by, c.swing);
}
pub fn press(ui: *Ui, s: *Session, what: Press, x: i32, y: i32, twice: bool) void {
    const t = &ui.score;
    if (ui.tab == .chords and Ui.Chords.sheetArea(ui, s) != null) {
        ui.focus = .chords;
        switch (what) {
            .ideas => showHarmony(ui, s),
            .save => |form| ui.saveNotes(s, if (form == .xml) .xml else .midi),
            .pick_chord => |i| if (i < s.chords.count) selectChord(ui, s, s.chords.steps[i].at),
            .bar => |by| {
                const bar = theory.Harmony.bar;
                const last = (s.chords.long -| 1) / bar;
                const current: i64 = @min(last, ui.chords.at / bar);
                selectChord(ui, s, @intCast(std.math.clamp(current + by, 0, last) * bar));
            },
            else => {},
        }
        return;
    }
    const c = openClip(s) orelse return;
    ui.focus = .score;
    switch (what) {
        .bar, .pick_chord, .ideas => return,
        .sheet => sheet(ui, s, x, y, twice),
        .head => |i| if (i >= foreign) {
            ui.status = "The sequencer plays this one. TO NOTES writes it down, so that it can be changed.";
        } else if (i < c.count) t.grab(ui, s, i, x, y, twice),
        .value => |n| {
            t.value.size = n;
            t.value.dotted = false;
            measure(ui, s);
        },
        .dot => {
            t.value.dotted = !t.value.dotted and t.value.size < 5;
            t.value.triplet = false;
            measure(ui, s);
        },
        .triplet => {
            t.value.triplet = !t.value.triplet;
            t.value.dotted = false;
            measure(ui, s);
        },
        .rest => rest(ui, s),
        .sign => |a| alter(ui, s, a),
        .touch => |a| touch(ui, s, a),
        .level => |i| {
            t.velocity = levels[i];
            change(s, t.velocity, struct {
                fn f(v: u7, m: *Note) void {
                    m.velocity = v;
                }
            }.f);
        },
        .meter => {
            c.meter = @intCast((@as(usize, c.meter) + 1) % write.meters.len);
            s.commit();
        },
        .swing => {
            // The notes go where they are heard in the other way of counting.
            c.swing = !c.swing;
            for (c.played[0..c.count]) |*m| {
                const end = m.start + m.length;
                const a, const b = if (c.swing) .{ write.swung(m.start, true), write.swung(end, true) } else .{ write.straight(m.start, true), write.straight(end, true) };
                m.start = a;
                m.length = @max(1, b - a);
            }
            s.commit();
            ui.status = if (c.swing) "The second eighth of each beat comes late now, and is written as an even one." else "The eighths are even again.";
        },
        .staves => t.staves = @fromBackingInt(@intCast((@as(u32, @backingInt(t.staves)) + 1) % 4)),
        .fine => t.fine = if (t.fine == 4) 8 else 4,
        .follow => t.follow = !t.follow,
        .key => {
            if (ui.navigationBlocked()) return;
            if (!s.time.front and rowKey(s) != null) return Ui.Row.open(ui, s, s.open.scene);
            ui.tab = .chords;
            ui.focus = .chords;
            ui.status = "The key belongs to the song. KEY and SCALE choose it, and FOUND takes the one that the notes are in.";
        },
        .save => |form| ui.saveNotes(s, if (form == .xml) .xml else .midi),
    }
}
fn unmark(c: *Track.Clip) void {
    for (c.played[0..c.count]) |*m| m.marked = false;
}
fn on_lane(s: *const Session, m: Note) bool {
    return m.marked and m.lane == s.lane();
}
/// Changes whatever is marked.
fn change(s: *Session, v: anytype, f: *const fn (@TypeOf(v), *Note) void) void {
    const c = openClip(s) orelse return;
    for (c.played[0..c.count]) |*m| if (on_lane(s, m.*)) f(v, m);
    s.commit();
}
fn grab(t: *State, ui: *Ui, s: *Session, i: usize, x: i32, y: i32, twice: bool) void {
    const c = openClip(s).?;
    const m = &c.played[i];
    t.fresh = false;
    if (twice) {
        unmark(c);
        m.marked = true;
        return notes.erase(s);
    }
    if (!m.marked) {
        if (!ui.fine) unmark(c);
        m.marked = true;
    } else if (ui.fine) {
        m.marked = false;
        return;
    }
    ui.roll.at = m.start;
    ui.roll.whole = false;
    if (t.page) |p| for (p.spots) |q| if (q.note == i) {
        t.place = p.placeAt(q.y);
    };
    ui.trial.play(s, &.{m.pitch}, m.velocity);
    begin(ui, s, .move, i, x, y);
}
fn begin(ui: *Ui, s: *Session, how: How, grabbed: usize, x: i32, y: i32) void {
    const t = &ui.score;
    const c = openClip(s).?;
    const p = t.page orelse return;
    t.still.clearRetainingCapacity();
    t.still.appendSlice(s.engine.alloc, p.columns) catch return;
    @memcpy(ui.roll.base[0..c.count], c.notes());
    ui.roll.base_count = c.count;
    ui.drag = .{ .score = .{ .clip = c.id, .how = how, .grabbed = grabbed, .x = x, .y = y, .to_x = x, .to_y = y, .tick = tickIn(t.still.items, inside(ui, s, p, x)) } };
}
/// From a point of the window to the music.
fn inside(ui: *const Ui, s: *const Session, p: *const Page, x: i32) i32 {
    return x * 2 - field(ui, s).x * 2 - p.left + ui.score.from;
}
pub fn sheet(ui: *Ui, s: *Session, x: i32, y: i32, twice: bool) void {
    const t = &ui.score;
    const c = openClip(s) orelse return;
    const p = t.page orelse return;
    const f = field(ui, s);
    t.fresh = false;
    const tick = tickIn(p.columns, @max(0, inside(ui, s, p, x)));
    ui.roll.at = @min(t.lineAt(c, tick, true), @as(u32, @intCast(c.length())) - 1);
    ui.roll.whole = false;
    t.place = p.placeAt(y * 2 - f.y * 2 + t.under);
    if (!ui.fine) unmark(c);
    if (!twice) return begin(ui, s, .band, 0, x, y);
    _ = put(ui, s, t.place, false);
}
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const t = &ui.score;
    const c = openClip(s) orelse return;
    const g = &ui.drag.score;
    const p = t.page orelse return;
    if (c.id != g.clip or t.still.items.len == 0) return;
    g.to_x = x;
    g.to_y = y;
    const base = ui.roll.base[0..ui.roll.base_count];
    if (g.how == .band) {
        const a = Area{ .x = @min(x, g.x), .y = @min(y, g.y), .w = @intCast(@abs(x - g.x)), .h = @intCast(@abs(y - g.y)) };
        const f = field(ui, s);
        for (c.played[0..c.count], 0..) |*m, i| m.marked = i < base.len and base[i].marked;
        for (p.spots) |q| if (q.note < c.count) {
            const at = Area{ .x = f.x + @divFloor(q.x + p.left - t.from, 2), .y = f.y + @divFloor(q.y - t.under - @divTrunc(p.space, 2), 2), .w = @divTrunc(p.head(), 2), .h = @divTrunc(p.space, 2) };
            if (a.cut(at) != null) c.played[q.note].marked = true;
        };
        return;
    }
    const steps = @divFloor((g.y - y) * 4 + @divTrunc(p.space, 2), p.space);
    const far = @abs(x - g.x) >= 6;
    const held = base[g.grabbed];
    const start = write.straight(held.start, c.swing);
    const to = if (far) write.straight(t.lineAt(c, @max(0, fl(held.start) + tickIn(t.still.items, inside(ui, s, p, x)) - g.tick), true), c.swing) else start;
    shift(ui, s, base, @as(i64, to) - start, steps, false);
}
/// Moves what is marked in `base` by even ticks and by places of the staff, or by
/// semitones.
fn shift(ui: *Ui, s: *Session, base: []const Note, by: i64, steps: i32, chromatic: bool) void {
    const c = openClip(s) orelse return;
    const its = keyIn(ui, s);
    const long = c.length();
    var list: [most]Note = undefined;
    @memcpy(list[0..base.len], base);
    var first: ?u7 = null;
    for (list[0..base.len]) |*m| if (on_lane(s, m.*)) {
        const start = write.straight(m.start, c.swing) + by;
        if (start < 0 or start >= long) return;
        if (by != 0) {
            const end = write.swung(@intCast(start + write.straight(m.start + m.length, c.swing) - write.straight(m.start, c.swing)), c.swing);
            m.start = write.swung(@intCast(start), c.swing);
            m.length = @max(1, end - m.start);
        }
        if (steps != 0) {
            const pitch = if (chromatic) std.math.cast(u7, @as(i32, m.pitch) + steps) else if (drums(s)) blk: {
                const at, const cross = write.drumPlace(m.pitch);
                break :blk write.drumAt(at + steps, cross) orelse write.drumAt(at + steps, !cross);
            } else pitchAt(placeIn(ui, s, m.*) + steps, its);
            m.pitch = pitch orelse return;
            m.sign = .auto;
        }
        if (first == null) first = m.pitch;
    };
    const old = for (c.notes()) |m| {
        if (on_lane(s, m)) break m.pitch;
    } else null;
    @memcpy(c.played[0..base.len], list[0..base.len]);
    c.count = base.len;
    order(s, c);
    if (first) |f| if (old != f and steps != 0) ui.trial.play(s, &.{f}, ui.score.velocity);
}
fn order(s: *Session, c: *Track.Clip) void {
    std.sort.insertion(Note, c.played[0..c.count], {}, struct {
        fn before(_: void, a: Note, b: Note) bool {
            return a.start < b.start;
        }
    }.before);
    s.commit();
}
/// Where a note stands on the staff, by its name in this key.
fn placeIn(ui: *Ui, s: *const Session, m: Note) i32 {
    const class: u4 = @intCast(m.pitch % 12);
    const name = switch (m.sign) {
        .auto => keyIn(ui, s).spell(class, .nowhere),
        else => named(class, m.sign) orelse keyIn(ui, s).spell(class, .nowhere),
    };
    return theory.Spelled.of(m.pitch, name).place;
}
fn named(class: u4, sign: write.Sign) ?theory.Name {
    const wanted: i8 = switch (sign) {
        .auto => return null,
        .sharp => 1,
        .flat => -1,
        .natural => 0,
    };
    for (0..7) |step| {
        const n = theory.Name.near(@intCast(step), class);
        if (n.alter == wanted) return n;
    }
    return null;
}
/// The key of the piano for a place, as the signature has it.
fn pitchAt(place: i32, its: Key) ?u7 {
    if (place < 0) return null;
    return theory.Spelled.pitch(place, theory.key.signed(its.signature(), @intCast(@mod(place, 7))));
}
pub fn drop(ui: *Ui, s: *Session, how: How) void {
    _ = ui;
    if (how == .move) notes.settle(s);
}

// What is written.
/// Writes a note of the chosen value at the cursor, which goes on behind it. With
/// `more` it joins the notes that were written last.
pub fn put(ui: *Ui, s: *Session, place: i32, more: bool) bool {
    const t = &ui.score;
    const c = openClip(s) orelse return false;
    const pitch = (if (drums(s)) write.drumAt(place, false) orelse write.drumAt(place, true) else pitchAt(place, keyIn(ui, s))) orelse {
        ui.status = "There is no key for this place.";
        return false;
    };
    const joins = more and t.fresh;
    const at = if (joins) (notes.marked(s) orelse return false).start else ui.roll.at;
    if (at >= c.length()) {
        ui.status = "The clip ends before this. Make it longer first.";
        return false;
    }
    const even = write.straight(at, c.swing);
    const end = write.swung(even + t.value.ticks(), c.swing);
    if (!joins) unmark(c);
    // The same key once more takes the place of the old one.
    var i: usize = 0;
    while (i < c.count) {
        const m = c.played[i];
        if (m.lane == s.lane() and m.pitch == pitch and m.start == at) {
            std.mem.copyForwards(Note, c.played[i .. c.count - 1], c.played[i + 1 .. c.count]);
            c.count -= 1;
        } else i += 1;
    }
    if (!c.add(.{ .start = at, .length = @max(1, end - at), .lane = @intCast(s.lane()), .pitch = pitch, .velocity = t.velocity, .marked = true })) {
        ui.status = "This clip is full.";
        return false;
    }
    notes.settle(s);
    s.commit();
    t.place = place;
    t.fresh = true;
    ui.roll.at = end;
    ui.roll.whole = false;
    ui.trial.play(s, &.{pitch}, t.velocity);
    return true;
}
/// The cursor goes on by the chosen value.
fn rest(ui: *Ui, s: *Session) void {
    const c = openClip(s) orelse return;
    unmark(c);
    ui.score.fresh = false;
    const next = write.swung(write.straight(ui.roll.at, c.swing) + ui.score.value.ticks(), c.swing);
    ui.roll.at = @min(next, @as(u32, @intCast(c.length())));
}
/// What is marked gets the chosen value, unless it was written just now.
fn measure(ui: *Ui, s: *Session) void {
    const t = &ui.score;
    const c = openClip(s) orelse return;
    if (t.fresh or !notes.any(s)) return;
    for (c.played[0..c.count]) |*m| if (on_lane(s, m.*)) {
        const end = write.swung(write.straight(m.start, c.swing) + t.value.ticks(), c.swing);
        m.length = @max(1, end - m.start);
    };
    s.commit();
    notes.settle(s);
}
/// A sharp, a flat or a natural for the marked notes. Once more takes it away.
fn alter(ui: *Ui, s: *Session, a: write.Sign) void {
    const c = openClip(s) orelse return;
    if (!notes.any(s)) {
        ui.status = "Mark a note first, or write one.";
        return;
    }
    if (drums(s)) return;
    const its = keyIn(ui, s);
    var heard: ?u7 = null;
    for (c.played[0..c.count]) |*m| if (on_lane(s, m.*)) {
        const place = placeIn(ui, s, m.*);
        const wanted: i32 = switch (a) {
            .sharp => 1,
            .flat => -1,
            else => 0,
        };
        const new = theory.Spelled.pitch(place, wanted) orelse continue;
        if (new == m.pitch and m.sign == a) {
            m.pitch = pitchAt(place, its) orelse continue;
            m.sign = .auto;
        } else {
            m.pitch = new;
            m.sign = a;
        }
        heard = m.pitch;
    };
    s.commit();
    if (heard) |p| ui.trial.play(s, &.{p}, ui.score.velocity);
}
/// Once more takes it away again.
fn touch(ui: *Ui, s: *Session, a: write.Touch) void {
    const c = openClip(s) orelse return;
    if (!notes.any(s)) {
        ui.status = "Mark a note first, or write one.";
        return;
    }
    const all = for (c.notes()) |m| {
        if (on_lane(s, m) and m.touch != a) break false;
    } else true;
    change(s, if (all) write.Touch.plain else a, struct {
        fn f(v: write.Touch, m: *Note) void {
            m.touch = v;
        }
    }.f);
}
pub fn erase(ui: *Ui, s: *Session) void {
    const m = notes.marked(s) orelse return;
    // Whoever has written something wrong goes back to its place.
    if (ui.score.fresh) ui.roll.at = m.start;
    ui.score.fresh = false;
    notes.erase(s);
}
/// To the next or the last note or rest, and marks what begins there.
fn walk(ui: *Ui, s: *Session, by: i32) void {
    const t = &ui.score;
    const c = openClip(s) orelse return;
    const p = if (ui.row.view.open(ui, s)) Ui.Row.View.openPage(ui, s) orelse return else engrave(ui, s, c, field(ui, s)) catch return;
    const here = write.straight(ui.roll.at, c.swing);
    var to: i64 = if (by > 0) c.length() else 0;
    for (p.score.items) |*x| {
        if (by > 0 and x.at > here) to = @min(to, x.at);
        if (by < 0 and x.at < here) to = @max(to, x.at);
    }
    t.fresh = false;
    ui.roll.at = write.swung(@intCast(std.math.clamp(to, 0, c.length())), c.swing);
    ui.roll.whole = false;
    var room: [16]u7 = undefined;
    var n: usize = 0;
    for (c.played[0..c.count]) |*m| {
        m.marked = m.lane == s.lane() and m.start == ui.roll.at;
        if (!m.marked) continue;
        t.place = placeIn(ui, s, m.*);
        if (n < room.len) {
            room[n] = m.pitch;
            n += 1;
        }
    }
    if (n > 0) ui.trial.play(s, room[0..n], t.velocity);
}
/// The keys, while the score has them. False for those that are not its own.
pub fn key(ui: *Ui, s: *Session, ch: u16, mods: Ui.Mods) bool {
    const c = openClip(s) orelse return false;
    const stacked = ui.row.view.open(ui, s);
    if (!stacked and (!ui.score.on or ui.tab != .clip or !ui.low)) return false;
    const t = &ui.score;
    switch (ch) {
        'a'...'g', 'A'...'G' => {
            const step: i32 = @mod(@as(i32, std.ascii.toLower(@intCast(ch))) - 'c', 7);
            // The one of its name that is nearest to the last note.
            const near = t.place + @mod(step - t.place + 3, 7) - 3;
            _ = put(ui, s, near, mods.shift);
        },
        '1'...'6' => press(ui, s, .{ .value = @intCast(ch - '1') }, 0, 0, false),
        '.' => press(ui, s, .dot, 0, 0, false),
        't', 'T' => press(ui, s, .triplet, 0, 0, false),
        'r', 'R', '0' => rest(ui, s),
        '=', '+' => alter(ui, s, .sharp),
        '-', '_' => alter(ui, s, .flat),
        'n', 'N' => alter(ui, s, .natural),
        's', 'S' => touch(ui, s, .staccato),
        'l', 'L' => touch(ui, s, .tenuto),
        'v', 'V' => touch(ui, s, .accent),
        'm', 'M' => touch(ui, s, .marcato),
        'w', 'W' => if (stacked) return false else Verse.sing(ui, s),
        0x7f, 0xf728 => erase(ui, s),
        0xf702, 0xf703 => walk(ui, s, if (ch == 0xf702) -1 else 1),
        0xf729 => {
            ui.roll.at = 0;
            t.fresh = false;
        },
        0xf72b => {
            ui.roll.at = @intCast(c.length());
            t.fresh = false;
        },
        0xf700, 0xf701 => {
            const up: i32 = if (ch == 0xf700) 1 else -1;
            const far: i32 = if (mods.option) up else if (mods.shift) 7 * up else up;
            if (!notes.any(s)) {
                t.place = std.math.clamp(t.place + far, 0, 70);
                return true;
            }
            var base: [most]Note = undefined;
            const n = c.count;
            @memcpy(base[0..n], c.notes());
            shift(ui, s, base[0..n], 0, far, mods.option);
            if (notes.marked(s)) |m| t.place = placeIn(ui, s, m);
        },
        else => return false,
    }
    reveal(ui, s);
    return true;
}
/// The bar of a tick comes into sight at the left.
pub fn goTo(ui: *Ui, tick: u32) void {
    const t = &ui.score;
    t.follow = false;
    t.fresh = false;
    const p = t.page orelse return;
    t.from = p.x(fl(tick)) - 2 * p.space;
}
/// Turns to the cursor.
pub fn show(ui: *Ui, s: *const Session) void {
    reveal(ui, s);
}
fn reveal(ui: *Ui, s: *const Session) void {
    if (ui.row.view.open(ui, s)) return Ui.Row.View.reveal(ui, s);
    const t = &ui.score;
    const c = openClip(s) orelse return;
    const p = engrave(ui, s, c, field(ui, s)) catch return;
    const x = p.x(fl(ui.roll.at));
    const w = field(ui, s).w * 2 - p.left;
    if (x < t.from + 2 * p.space) t.from = x - 4 * p.space else if (x > t.from + w - 6 * p.space) t.from = x - w + @divTrunc(w, 3);
}
pub fn wheel(ui: *Ui, dx: i32, dy: i32) void {
    const t = &ui.score;
    if (@abs(dx) > @abs(dy)) {
        t.from += dx * 2;
        t.follow = false;
    } else t.under += dy * 2;
}
/// The time under the mouse stays where it is.
pub fn zoomAt(ui: *Ui, s: *const Session, x: i32, by: f64) void {
    const t = &ui.score;
    const c = openClip(s) orelse return;
    const f = field(ui, s);
    const old = t.page orelse return;
    const at = x * 2 - f.x * 2 - old.left;
    const tick = tickIn(old.columns, at + t.from);
    t.zoom = std.math.clamp(t.zoom * @as(f32, @floatCast(by)), 1, 5);
    const p = engrave(ui, s, c, f) catch return;
    t.from = p.x(tick) - at;
    t.follow = false;
}

/// Show the entire progression without requiring a destination clip. Chord edits,
/// keyboard navigation and audition all remain with the chord strip above it.
pub fn showHarmony(ui: *Ui, s: *Session) void {
    const t = &ui.score;
    ui.focus = .chords;
    t.harmony = !t.harmony;
    t.progression.at = null;
    if (!t.harmony) discard(&t.progression.page, s.engine.alloc);
}
fn selectChord(ui: *Ui, s: *Session, at: u32) void {
    ui.chords.tour = null;
    ui.chords.at = at;
    ui.chords.under = 0;
    ui.score.progression.at = null;
    Ui.Chords.reveal(ui, s);
}
pub fn wheelHarmony(ui: *Ui, dx: i32, dy: i32) void {
    const t = &ui.score.progression;
    t.from +|= dx *| 2;
    t.under +|= dy *| 2;
}

fn harmonyPage(ui: *Ui, s: *const Session, f: Area) !*Page {
    const t = &ui.score.progression;
    const h = &s.chords;
    // Undo and switching songs can reuse a serial. Hash the actual steps before
    // doing voice leading, which can be expensive for long progressions.
    var hash = std.hash.Wyhash.init(0);
    std.hash.autoHash(&hash, .{ h.home, h.voicing, h.long, f.w, f.h });
    for (h.list()) |step| std.hash.autoHash(&hash, step);
    const seed = hash.final();
    if (t.page) |p| if (p.seed == seed) return p;
    const alloc = s.engine.alloc;
    var song = try Papers.chordSong(alloc, s);
    defer song.deinit();
    const how = write.Options{ .key = h.home, .fine = 8, .exact = true, .long = h.long, .chords = h.list() };
    const p = try renderPage(alloc, &t.page, seed, song.parts.items[0].notes.items, how, null, f, 1, false);
    t.at = null;
    return p;
}

pub fn drawHarmony(ui: *Ui, s: *const Session, area: Area) void {
    const g = &ui.screen;
    const t = &ui.score.progression;
    const h = &s.chords;
    const bar = theory.Harmony.bar;
    const at = @min(ui.chords.at, h.long -| 1);
    const bars = (h.long + bar - 1) / bar;
    ui.within(area);
    ui.small(area.x, area.y, 74, 22, if (ui.score.harmony) "← IDEAS" else "EXPAND", style.teal, false, .{ .score = .ideas });
    if (h.on()) {
        var buf: [48]u8 = undefined;
        const x = area.x + 86;
        ui.small(x, area.y, 28, 22, "←", style.dim, false, .{ .score = .{ .bar = -1 } });
        g.center(.small, x + 87, area.y + 11, style.bright, style.print(&buf, "BAR {d} / {d}", .{ at / bar + 1, bars }), 0);
        ui.small(x + 146, area.y, 28, 22, "→", style.dim, false, .{ .score = .{ .bar = 1 } });
        if (area.w >= 660) g.text(.small, x + 190, area.y + 4, style.dim, "Click a note to select its chord");
        if (area.w >= 408) {
            ui.small(area.x + area.w - 140, area.y, 68, 22, "SAVE XML", style.audio, false, .{ .score = .{ .save = .xml } });
            ui.small(area.x + area.w - 68, area.y, 68, 22, "SAVE MIDI", style.audio, false, .{ .score = .{ .save = .midi } });
        }
    } else {
        discard(&t.page, s.engine.alloc);
        g.text(.small, area.x + 86, area.y + 4, style.dim, "Type a chord above or return to IDEAS to start the score.");
    }
    ui.whole();
    if (!h.on() or area.h <= strip_h) return;
    const f = Area{ .x = area.x, .y = area.y + strip_h, .w = area.w, .h = area.h - strip_h };
    ui.within(f);
    defer ui.whole();
    g.rect(f.x, f.y, f.w, f.h, style.panel);
    if (f.h < 44) {
        g.text(.small, f.x + 8, f.y + 4, style.dim, "Expand the editor to see the score.");
        return;
    }
    const p = harmonyPage(ui, s, f) catch |e| return ui.say(e);
    const view = @max(1, f.w * 2 - p.left);
    const all = p.width + 2 * p.space;
    t.from = std.math.clamp(t.from, 0, @max(0, all - view));
    t.under = std.math.clamp(t.under, 0, @max(0, p.height - f.h * 2));
    if (t.at != at) {
        t.at = at;
        const x = p.x(fl(at));
        if (x < t.from + p.space or x > t.from + view - 6 * p.space)
            t.from = std.math.clamp(x - 3 * p.space, 0, @max(0, all - view));
    }
    const o = Pen{
        .ui = ui,
        .g = g,
        .p = p,
        .c = null,
        .selected = h.find(fl(at)),
        .x = f.x * 2 + p.left - t.from,
        .y = f.y * 2 - t.under,
        .left = f.x * 2 + p.left - 4 * p.space,
        .right = (f.x + f.w) * 2 + 4 * p.space,
        .now = null,
        .color = style.cv,
    };
    o.staves();
    o.music();
    o.chords(s);
    o.clefs(f);
    if (all > view) {
        const wide = @max(12, @divTrunc(f.w * view, all));
        const offset: i32 = @intCast(@divTrunc(@as(i64, f.w - wide) * t.from, all - view));
        g.rect(f.x + offset, f.y + f.h - 3, wide, 3, style.teal);
    }
}

// The picture.
pub fn draw(ui: *Ui, s: *const Session, c: *const Track.Clip) void {
    const g = &ui.screen;
    const t = &ui.score;
    const f = field(ui, s);
    if (t.shown != c.id) {
        t.shown = c.id;
        t.from = 0;
        t.under = 0;
        t.fresh = false;
        t.follow = true;
    }
    drawPalette(ui, s, f.x, f.y - strip_h - 6);
    g.rect(f.x, f.y, f.w, f.h, style.panel);
    if (f.h < 60) return;
    const p = engrave(ui, s, c, f) catch return;
    const view = f.w * 2 - p.left;
    const long: f64 = @floatFromInt(c.length());
    const now: ?f64 = if (s.where()) |at| @mod(@max(0, at), long) else null;
    if (now) |at| if (t.follow and ui.drag == .none) {
        const x = p.x(at);
        if (x < t.from or x > t.from + view - 4 * p.space) t.from = x - 2 * p.space;
    };
    t.from = std.math.clamp(t.from, 0, @max(0, p.width + 2 * p.space - view));
    t.under = std.math.clamp(t.under, 0, @max(0, p.height - f.h * 2));
    ui.within(f);
    defer ui.whole();
    ui.hit(f.x, f.y, f.w, f.h, .{ .score = .sheet });
    const o = Pen{ .ui = ui, .g = g, .p = p, .c = c, .x = f.x * 2 + p.left - t.from, .y = f.y * 2 - t.under, .left = f.x * 2 + p.left - 4 * p.space, .right = (f.x + f.w) * 2 + 4 * p.space, .now = now, .color = style.lanes[s.lane()] };
    o.staves();
    if (ui.focus == .score) o.cursor(ui.roll.at);
    o.music();
    o.chords(s);
    if (p.words) |y| o.words(y);
    if (now) |at| g.fine(o.x + p.x(at), f.y * 2 + names_h, 3, f.h * 2 - names_h, if (s.recording()) style.red else style.cv);
    o.clefs(f);
    if (ui.drag == .score and ui.drag.score.how == .band) {
        const d = ui.drag.score;
        const w: i32 = @intCast(@abs(d.to_x - d.x));
        const h: i32 = @intCast(@abs(d.to_y - d.y));
        if (w > 1 and h > 1) {
            g.tint(@min(d.x, d.to_x), @min(d.y, d.to_y), w, h, style.bright, 24);
            g.frame(@min(d.x, d.to_x), @min(d.y, d.to_y), w, h, style.bright);
        }
    }
    if (p.width + 2 * p.space > view) {
        // Where in the clip this is.
        const all = p.width + 2 * p.space;
        const wide = @max(12, @divTrunc(f.w * view, all));
        g.rect(f.x + @divTrunc((f.w - wide) * t.from, @max(1, all - view)), f.y + f.h - 3, wide, 3, style.edge);
    }
}
/// Draws the music from its beginning at `x`, in device pixels.
const Pen = struct {
    ui: *Ui,
    g: *Screen,
    p: *const Page,
    c: ?*const Track.Clip,
    selected: ?usize = null,
    /// Nothing here can be clicked, and repeats are dim.
    silent: bool = false,
    x: i32,
    y: i32,
    left: i32,
    right: i32,
    now: ?f64,
    color: u32,

    const ink = style.bright;
    fn sign(o: *const Pen, x: i32, y: i32, what: Sign, color: u32) void {
        o.g.sign(x, y, o.p.size, what, color);
    }
    fn stroke(o: *const Pen, x0: i32, y0: i32, x1: i32, y1: i32, thick: f32, color: u32) void {
        o.g.stroke(ff(x0), ff(y0), ff(x1), ff(y1), thick, color, 1, false);
    }
    fn staves(o: *const Pen) void {
        const p = o.p;
        const sp = p.space;
        const end = @min(o.right, o.x + p.width);
        const from = o.left - p.left;
        for (0..p.score.staves) |st| for (0..5) |i| {
            o.g.fine(from, o.y + p.tops[st] + @as(i32, @intCast(i)) * sp, end - from, 1, 0x5d6478);
        };
        const bottom = p.tops[p.score.staves - 1] + 4 * sp;
        for (p.bars, 0..) |line, i| {
            const x = o.x + line;
            if (x < o.left or x > o.right) continue;
            if (i > 0) o.g.fine(x, o.y + p.tops[0], 2, bottom - p.tops[0] + 1, 0x7a8196);
            if (i + 1 == p.bars.len) {
                o.g.fine(x + 5, o.y + p.tops[0], 5, bottom - p.tops[0] + 1, 0x7a8196);
                continue;
            }
            var buf: [8]u8 = undefined;
            o.g.text(.small, @divFloor(x, 2) + 2, @divFloor(o.y + p.tops[0], 2) - 14, style.off, style.print(&buf, "{d}", .{i + 1}));
        }
    }
    fn cursor(o: *const Pen, tick: u32) void {
        const p = o.p;
        const x = o.x + p.x(@floatFromInt(tick)) + @divTrunc(p.head(), 2);
        const top = o.y + p.tops[0] - 2 * p.space;
        const tall = p.tops[p.score.staves - 1] - p.tops[0] + 8 * p.space;
        o.g.fine(x - 1, top, 2, tall, style.cv);
        o.g.fine(x - 5, top, 10, 2, style.cv);
        o.g.fine(x - 5, top + tall - 2, 10, 2, style.cv);
    }
    fn clefs(o: *const Pen, f: Area) void {
        const p = o.p;
        const sp = p.space;
        const x = f.x * 2;
        o.g.fine(x, f.y * 2, p.left - sp, f.h * 2, style.panel);
        for (0..p.score.staves) |st| {
            const low = p.score.bottom(st);
            for (0..5) |i| o.g.fine(x + @divTrunc(sp, 2), o.y + p.tops[st] + @as(i32, @intCast(i)) * sp, p.left - @divTrunc(3 * sp, 2), 1, 0x5d6478);
            const clef = p.score.clefs[st];
            const at = low + @as(i32, switch (clef) {
                .treble => 2,
                .bass => 6,
                .drums => 4,
            });
            o.sign(x + sp, o.y + p.y(st, at), switch (clef) {
                .treble => .treble,
                .bass => .bass,
                .drums => .drums,
            }, ink);
            var right = x + @divTrunc(sp * 9, 2);
            const sharp = p.score.signature > 0;
            const places = if (sharp) [7]i32{ 38, 35, 39, 36, 33, 37, 34 } else [7]i32{ 34, 37, 33, 36, 32, 35, 31 };
            for (places[0..@abs(p.score.signature)]) |place| {
                o.sign(right, o.y + p.y(st, place - @as(i32, if (clef == .bass) 14 else 0)), if (sharp) .sharp else .flat, ink);
                right += sp;
            }
            right += @divTrunc(sp, 2);
            const m = p.score.meter;
            o.number(right, o.y + p.y(st, low + 6), m.beats, if (m.beats > 9) 3 * sp else 2 * sp);
            o.number(right, o.y + p.y(st, low + 2), m.unit, if (m.beats > 9) 3 * sp else 2 * sp);
        }
        if (p.score.staves > 1) o.g.fine(x + @divTrunc(sp, 2), o.y + p.tops[0], 3, p.tops[1] - p.tops[0] + 4 * sp + 1, ink);
    }
    fn number(o: *const Pen, x: i32, y: i32, n: u8, room: i32) void {
        var list: [3]Sign = undefined;
        var count: usize = 0;
        var w: i32 = 0;
        var v = n;
        while (count == 0 or v > 0) : (v /= 10) {
            list[count] = signs.digit(v);
            w += signs.mask(o.p.size, list[count]).w + 2;
            count += 1;
        }
        var at = x + @divTrunc(room - w, 2);
        while (count > 0) {
            count -= 1;
            const m = signs.mask(o.p.size, list[count]);
            o.sign(at - m.left, y, list[count], ink);
            at += m.w + 2;
        }
    }
    fn chords(o: *const Pen, s: *const Session) void {
        var room: [theory.Harmony.most]write.At = undefined;
        const home = if (o.c == null) s.chords.home else rowKey(s) orelse s.chords.home;
        const list = if (o.c) |c| visibleChords(s, @intCast(c.length()), &room) else s.chords.list();
        var end: i32 = std.math.minInt(i32);
        for (list, 0..) |q, i| {
            const x = @divFloor(o.x + o.p.x(@floatFromInt(q.at)), 2);
            var buf: [theory.Chord.longest]u8 = undefined;
            const text = q.chord.text(home, &buf);
            // Names never lie over each other.
            if (x < end) continue;
            end = x + Screen.measure(.body, text, 0) + 5;
            const y = @divFloor(o.y, 2) + 3;
            o.g.text(.body, x, y, if (o.c == null and o.selected != i) style.bright else style.cv, text);
            if (o.c == null) o.chordHit(x - 2, y - 2, end - x, 17, i);
        }
    }
    /// The fixed clef column hides notes as the progression scrolls underneath.
    fn chordHit(o: *const Pen, x: i32, y: i32, w: i32, h: i32, i: usize) void {
        const left = @max(x, @divFloor(o.left + 3 * o.p.space, 2));
        if (left < x + w) o.ui.hit(left, y, x + w - left, h, .{ .score = .{ .pick_chord = i } });
    }
    /// The color of a note, by its number in the clip.
    fn colorOf(o: *const Pen, note: u32) u32 {
        const c = o.c orelse return if (o.silent) (if (note >= foreign) style.dim else ink) else if (o.selected == note) style.cv else ink;
        if (note >= foreign) return style.dim;
        if (note >= c.count) return ink;
        const m = c.played[note];
        if (m.marked) return style.cv;
        if (o.now) |at| if (at >= fl(m.start) and at < fl(m.start + m.length)) return o.color;
        return ink;
    }
    fn itemColor(o: *const Pen, x: *const write.Item) u32 {
        return if (x.count == 0) style.dim else o.colorOf(x.heads[0].note);
    }
    fn music(o: *const Pen) void {
        const p = o.p;
        var beams: u16 = 0;
        for (p.score.items, 0..) |*x, i| {
            const at = o.x + p.x(@floatFromInt(x.at));
            // A beam or a tie can begin further to the left.
            if (at < o.left - 160 * p.space or at > o.right) continue;
            if (x.count == 0) {
                o.rest(x, at);
                continue;
            }
            o.heads(x, i, at);
            if (x.beam > beams) {
                beams = x.beam;
                o.beam(i);
            } else if (x.beam == 0 and x.value.size > 0) o.stem(x, at, null);
        }
        var group: u16 = 0;
        for (p.score.items, 0..) |*x, i| if (x.group > group) {
            group = x.group;
            o.triplet(i);
        };
    }
    /// The words, each below its note. A line goes on while a syllable does, and a hyphen
    /// joins those of one word.
    fn words(o: *const Pen, row: i32) void {
        const p = o.p;
        const y = o.y + row + 4;
        const typed = if (o.ui.typing == .sung) Verse.aimed_in(o.c.?) else null;
        // From the syllable before: where its letters end, whether its word goes on, and
        // where the last of its notes is.
        var open: ?struct { x: i32, more: bool, to: i32 } = null;
        var at: u32 = std.math.maxInt(u32);
        for (p.score.items) |*x| {
            if (x.count == 0) continue;
            const left = o.x + p.x(fl(x.at));
            const own = for (x.slice()) |*n| {
                if (typed != null and n.note == typed.? and !n.held) break true;
            } else false;
            const q = wordsOf(o.c, x);
            if (q == null and !own) {
                if (open) |*z| if (x.at != at) {
                    z.to = left + p.head();
                };
                continue;
            }
            at = x.at;
            o.join(open, left, y);
            var buf: [@import("../../rack/label.zig").room + 1]u8 = undefined;
            const str = if (own) style.print(&buf, "{s}_", .{o.ui.text.text()}) else q.?.text();
            const wide = Screen.measure(.small, str, 0) * 2;
            if (own) o.g.fine(left - 6, y - 3, wide + 12, 30, style.raised);
            const sounds = if (o.now) |z| z >= fl(x.at) and z < fl(x.end()) else false;
            if (left + wide > o.left and left < o.right) o.g.text(.small, @divFloor(left, 2), @divFloor(y, 2), if (own or sounds) style.cv else style.bright, str);
            open = .{ .x = left + wide, .more = if (q) |z| z.after == .more else false, .to = left };
        }
        o.join(open, o.x + p.width, y);
    }
    fn join(o: *const Pen, open: anytype, next: i32, y: i32) void {
        const z = open orelse return;
        if (z.more) {
            const mid = @divTrunc(z.x + next, 2);
            if (next - z.x > 14 and mid > o.left) o.g.fine(mid - 5, y + 14, 10, 2, style.dim);
        } else if (z.to > z.x + 6) o.g.fine(z.x + 4, y + 21, z.to - z.x - 4, 2, style.dim);
    }
    fn rest(o: *const Pen, x: *const write.Item, at: i32) void {
        const p = o.p;
        const low = p.score.bottom(x.staff);
        const bar = x.at / p.score.meter.bar();
        var place = low + 4;
        if (p.parted[bar][x.staff]) place += if (x.voice == 0) 4 else -4;
        const what: Sign = switch (x.value.size) {
            0 => .rest_whole,
            1 => .rest_half,
            2 => .rest_quarter,
            3 => .rest_eighth,
            4 => .rest_sixteenth,
            else => .rest_thirty_second,
        };
        if (x.whole or x.value.size == 0) place += 2;
        const m = signs.mask(p.size, what);
        const left = if (x.whole) o.x + @divTrunc(p.bars[bar] + p.bars[bar + 1] - m.w, 2) else at;
        o.sign(left, o.y + p.y(x.staff, place), what, style.dim);
        if (x.value.dotted and !x.whole) o.sign(left + m.w + @divTrunc(p.space, 2), o.y + p.y(x.staff, place + 1), .dot, style.dim);
    }
    fn heads(o: *const Pen, x: *const write.Item, index: usize, left: i32) void {
        const p = o.p;
        const sp = p.space;
        const low = p.score.bottom(x.staff);
        const wide = p.head();
        // The second voice stands aside where its heads would lie on those of the first.
        const at = left + o.aside(x, index);
        const list = x.slice();
        // Ledger lines, from the staff outwards.
        var top = low + 8;
        var bottom = low;
        for (list) |n| {
            top = @max(top, n.place);
            bottom = @min(bottom, n.place);
        }
        var line = low + 10;
        while (line <= top) : (line += 2) o.g.fine(at - @divTrunc(sp, 3), o.y + p.y(x.staff, line), wide + @divTrunc(2 * sp, 3), 2, 0x8a91a6);
        line = low - 2;
        while (line >= bottom) : (line -= 2) o.g.fine(at - @divTrunc(sp, 3), o.y + p.y(x.staff, line), wide + @divTrunc(2 * sp, 3), 2, 0x8a91a6);
        var shifted: [write.most_heads]bool = @splat(false);
        // Of two heads side by side, one goes to the other side of the stem.
        for (0..list.len) |k| {
            const i = if (x.up) k else list.len - 1 - k;
            const other = if (x.up) (if (i > 0) i - 1 else continue) else (if (i + 1 < list.len) i + 1 else continue);
            shifted[i] = @abs(list[i].place - list[other].place) <= 1 and !shifted[other];
        }
        var taken: [4]i32 = @splat(1000);
        for (0..list.len) |k| {
            const i = list.len - 1 - k;
            const n = &list[i];
            const y = o.y + p.y(x.staff, n.place);
            const color = o.colorOf(n.note);
            const by: i32 = if (!shifted[i]) 0 else if (x.up) wide - 2 else 2 - wide;
            const what: Sign = if (n.cross) (switch (x.value.size) {
                0 => .cross_whole,
                1 => .cross_half,
                else => .cross,
            }) else switch (x.value.size) {
                0 => .whole,
                1 => .half,
                else => .black,
            };
            o.sign(at + by, y, what, color);
            if (n.shown) {
                // Those that would touch each other go further to the left.
                var column: usize = 0;
                while (column < 3 and taken[column] - n.place < 6) column += 1;
                taken[column] = n.place;
                const mark: Sign = switch (n.name.alter) {
                    2 => .two_sharps,
                    1 => .sharp,
                    -1 => .flat,
                    -2 => .two_flats,
                    else => .natural,
                };
                const m = signs.mask(p.size, mark);
                o.sign(at - @divTrunc(sp, 4) - m.w - m.left - @as(i32, @intCast(column)) * sp - @as(i32, if (!x.up) @max(0, -by) else 0), y, mark, color);
            }
            if (x.value.dotted) o.sign(at + wide + @divTrunc(2 * sp, 5) + @max(0, by), o.y + p.y(x.staff, if (@mod(n.place - low, 2) == 0) n.place + 1 else n.place), .dot, color);
            if (n.tied) o.tie(x, index, n, at + @max(0, by) + wide, y, color);
            if (!n.held or n.note < foreign) {
                const hx = @divFloor(at + by, 2) - 2;
                const hy = @divFloor(y, 2) - @divTrunc(sp, 4) - 1;
                const hw = @divTrunc(wide, 2) + 4;
                const hh = @divTrunc(sp, 2) + 2;
                if (o.silent) {} else if (o.c == null) o.chordHit(hx, hy, hw, hh, n.note) else o.ui.hit(hx, hy, hw, hh, .{ .score = .{ .head = n.note } });
            }
        }
        if (x.touch != .plain) o.touched(x, at);
    }
    fn aside(o: *const Pen, x: *const write.Item, index: usize) i32 {
        if (x.voice == 0) return 0;
        const all = o.p.score.items;
        var i = index;
        while (i > 0 and all[i - 1].at == x.at) {
            i -= 1;
            const y = &all[i];
            if (y.staff != x.staff or y.voice != 0 or y.count == 0) continue;
            const low = y.heads[0].place;
            const high = x.heads[x.count - 1].place;
            if (low - high <= 1) return o.p.head() + 3;
        }
        return 0;
    }
    fn tie(o: *const Pen, x: *const write.Item, index: usize, n: *const write.Head, from: i32, y: i32, color: u32) void {
        const p = o.p;
        // The next item of the note it belongs to.
        const to = for (p.score.items[index + 1 ..]) |*z| {
            if (z.staff != x.staff or z.at == x.at) continue;
            const goes_on = for (z.slice()) |q| {
                if (q.note == n.note and q.held) break true;
            } else false;
            if (goes_on) break o.x + p.x(@floatFromInt(z.at));
        } else from + 2 * p.space;
        const way: f32 = if (x.up) 1 else -1;
        const x0 = ff(from) + 1;
        const x1 = @max(x0 + 6, ff(to) - 2);
        const y0 = ff(y) + way * ff(p.space) * 0.45;
        const deep = way * @min(ff(p.space) * 0.9, 4 + (x1 - x0) * 0.12);
        var a = [2]f32{ x0, y0 };
        for (1..13) |k| {
            const t = @as(f32, @floatFromInt(k)) / 12;
            const b = [2]f32{ x0 + (x1 - x0) * t, y0 + deep * 4 * t * (1 - t) };
            // Thicker in the middle.
            o.g.stroke(a[0], a[1], b[0], b[1], 1.4 + 2.2 * @sin(std.math.pi * (t - 0.5 / 12.0)), color, 1, true);
            a = b;
        }
    }
    /// Where the stem begins and where it would end without a beam.
    const Stem = struct { x: i32, near: i32, far: i32 };
    fn stemOf(o: *const Pen, x: *const write.Item, at: i32) Stem {
        const p = o.p;
        const list = x.slice();
        const lo = o.y + p.y(x.staff, list[0].place);
        const hi = o.y + p.y(x.staff, list[list.len - 1].place);
        const middle = o.y + p.y(x.staff, p.score.bottom(x.staff) + 4);
        const long = @divTrunc(7 * p.space, 2) + @as(i32, if (x.value.size == 5) @divTrunc(p.space, 2) else 0);
        // Far from the staff it reaches at least the middle line.
        return if (x.up) .{ .x = at + p.head() - 2, .near = lo - 2, .far = @min(hi - long, middle) } else .{ .x = at, .near = hi + 2, .far = @max(lo + long, middle) };
    }
    fn stem(o: *const Pen, x: *const write.Item, left: i32, end: ?i32) void {
        const p = o.p;
        const index = (@intFromPtr(x) - @intFromPtr(p.score.items.ptr)) / @sizeOf(write.Item);
        const q = o.stemOf(x, left + o.aside(x, index));
        const far = end orelse q.far;
        const color = o.itemColor(x);
        o.g.fine(q.x, @min(q.near, far), 2, @intCast(@abs(q.near - far)), color);
        if (end != null or x.value.size < 3) return;
        o.sign(q.x, far, switch (x.value.size) {
            3 => if (x.up) .eighth_up else .eighth_down,
            4 => if (x.up) .sixteenth_up else .sixteenth_down,
            else => if (x.up) .thirty_second_up else .thirty_second_down,
        }, color);
    }
    fn beam(o: *const Pen, first: usize) void {
        const p = o.p;
        const sp = ff(p.space);
        const all = p.score.items;
        const id = all[first].beam;
        var list: [64]*const write.Item = undefined;
        var ends: [64]Stem = undefined;
        var n: usize = 0;
        for (all[first..], first..) |*x, i| {
            if (x.beam == id and n < list.len) {
                list[n] = x;
                ends[n] = o.stemOf(x, o.x + p.x(@floatFromInt(x.at)) + o.aside(x, i));
                n += 1;
            }
            if (x.at >= all[first].at + 4 * beat) break;
        }
        if (n < 2) return o.stem(&all[first], o.x + p.x(@floatFromInt(all[first].at)), null);
        const up = list[0].up;
        const way: f32 = if (up) 1 else -1;
        // A little slope from the first to the last note, and then as far out as the one
        // needs that is in the way.
        const x0 = ff(ends[0].x);
        const wide = @max(1, ff(ends[n - 1].x) - x0);
        const slope = std.math.clamp(ff(ends[n - 1].far - ends[0].far) * 0.5, -sp, sp) / wide;
        var deepest: u3 = 3;
        for (list[0..n]) |x| deepest = @max(deepest, x.value.size);
        const more = @as(f32, @floatFromInt(deepest - 3)) * 0.4 * sp;
        var y0: f32 = if (up) std.math.inf(f32) else -std.math.inf(f32);
        for (ends[0..n]) |e| {
            const y = ff(e.far) - (ff(e.x) - x0) * slope - way * more;
            y0 = if (up) @min(y0, y) else @max(y0, y);
        }
        const thick = sp * 0.5;
        for (list[0..n], ends[0..n]) |x, e| {
            const y = y0 + (ff(e.x) - x0) * slope;
            o.g.fine(e.x, @intFromFloat(@round(@min(ff(e.near), y))), 2, @intFromFloat(@round(@abs(ff(e.near) - y))), o.itemColor(x));
        }
        for (0..deepest - 2) |level| {
            const off = way * (@as(f32, @floatFromInt(level)) * 0.75 * sp + thick / 2);
            var i: usize = 0;
            while (i < n) {
                if (list[i].value.size < 3 + level) {
                    i += 1;
                    continue;
                }
                var j = i;
                while (j + 1 < n and list[j + 1].value.size >= 3 + level) j += 1;
                var a = ff(ends[i].x);
                var b = ff(ends[j].x) + 2;
                // One that is alone has only a piece of a beam, towards the middle.
                if (i == j) {
                    if (i > 0) a -= sp else b += sp;
                }
                o.g.stroke(a, y0 + (a - x0) * slope + off, b, y0 + (b - x0) * slope + off, thick, o.itemColor(list[i]), 1, false);
                i = j + 1;
            }
        }
    }
    fn triplet(o: *const Pen, first: usize) void {
        const p = o.p;
        const all = p.score.items;
        const id = all[first].group;
        var last = first;
        var top: i32 = std.math.maxInt(i32);
        var bottom: i32 = std.math.minInt(i32);
        var beamed = true;
        for (all[first..], first..) |*x, i| {
            if (x.at >= all[first].at + beat) break;
            if (x.group != id) continue;
            last = i;
            beamed = beamed and x.beam != 0;
            for (x.slice()) |n| {
                top = @min(top, p.y(x.staff, n.place));
                bottom = @max(bottom, p.y(x.staff, n.place));
            }
            if (x.count > 0 and x.value.size > 0) {
                const far = o.stemOf(x, 0).far - o.y;
                top = @min(top, far);
                bottom = @max(bottom, far);
            }
        }
        const x = &all[first];
        top = @min(top, p.tops[x.staff]);
        bottom = @max(bottom, p.tops[x.staff] + 4 * p.space);
        const m = signs.mask(p.size, .triplet);
        const from = o.x + p.x(@floatFromInt(x.at));
        const to = o.x + p.x(@floatFromInt(all[last].at)) + p.head();
        if (to < o.left or from > o.right) return;
        const up = x.up or x.count == 0;
        const y = o.y + if (up) top - @divTrunc(3 * p.space, 2) else bottom + @divTrunc(3 * p.space, 2);
        o.sign(@divTrunc(from + to - m.w, 2) - m.left, y + @divTrunc(m.h, 2), .triplet, style.dim);
        if (beamed) return;
        const hook: i32 = if (up) 8 else -8;
        const gap = @divTrunc(m.w, 2) + 5;
        const middle = @divTrunc(from + to, 2);
        o.g.fine(from, y, middle - gap - from, 2, style.dim);
        o.g.fine(middle + gap, y, to - middle - gap, 2, style.dim);
        for ([_]i32{ from, to - 2 }) |a| o.g.fine(a, @min(y, y + hook), 2, 8, style.dim);
    }
    fn touched(o: *const Pen, x: *const write.Item, at: i32) void {
        const p = o.p;
        const above = !x.up;
        const list = x.slice();
        const place = if (above) list[list.len - 1].place else list[0].place;
        const y = o.y + p.y(x.staff, place);
        const way: i32 = if (above) -1 else 1;
        const what: Sign = switch (x.touch) {
            .plain => return,
            .staccato => if (above) .staccato_above else .staccato_below,
            .tenuto => if (above) .tenuto_above else .tenuto_below,
            .accent => if (above) .accent_above else .accent_below,
            .marcato => if (above) .marcato_above else .marcato_below,
            .staccatissimo => if (above) .staccatissimo_above else .staccatissimo_below,
        };
        var to = y + way * p.space;
        // Dots and lines go into a space, larger ones out of the staff.
        const line = p.tops[x.staff] + o.y;
        if (x.touch == .staccato or x.touch == .tenuto) {
            if (@mod(place - p.score.bottom(x.staff), 2) == 0) to += @divTrunc(way * p.space, 2) - way * @divTrunc(p.space, 8);
        } else to = if (above) @min(to, line - @divTrunc(p.space, 2)) else @max(to, line + 4 * p.space + @divTrunc(p.space, 2));
        const m = signs.mask(p.size, what);
        o.sign(at + @divTrunc(p.head() - m.w, 2) - m.left, to, what, o.itemColor(x));
    }
};
/// The syllable of the first note of these that has one.
fn wordsOf(own: ?*const Track.Clip, x: *const write.Item) ?*const theory.Syllable {
    const c = own orelse return null;
    for (x.slice()) |*n| if (!n.held and n.note < c.count and c.played[n.note].sung.on()) return &c.played[n.note].sung;
    return null;
}
fn ff(x: anytype) f32 {
    return @floatFromInt(x);
}

/// The buttons with the signs.
fn drawPalette(ui: *Ui, s: *const Session, left: i32, y: i32) void {
    const g = &ui.screen;
    const t = &ui.score;
    const m = notes.marked(s);
    var x = left;
    const w = 28;
    const Icon = struct {
        fn key(u: *Ui, at: *i32, top: i32, lit: bool, what: Press) [2]i32 {
            const a = at.*;
            u.screen.rect(a, top, w - 2, strip_h - 4, if (lit) style.teal else style.raised);
            u.screen.frame(a, top, w - 2, strip_h - 4, if (lit) style.teal else style.edge);
            u.hit(a, top, w - 2, strip_h - 4, .{ .score = what });
            at.* += w;
            return .{ (a + (w - 2) / 2) * 2, (top + (strip_h - 4) / 2) * 2 };
        }
        fn center(u: *Ui, at: [2]i32, what: Sign, color: u32) void {
            const q = signs.mask(0, what);
            u.screen.sign(at[0] - @divTrunc(q.w, 2) - q.left, at[1] - @divTrunc(q.h, 2) - q.top, 0, what, color);
        }
    };
    for (0..6) |n| {
        const lit = t.value.size == n;
        const at = Icon.key(ui, &x, y, lit, .{ .value = @intCast(n) });
        const color: u32 = if (lit) style.back else style.bright;
        const head: Sign = switch (n) {
            0 => .whole,
            1 => .half,
            else => .black,
        };
        const q = signs.mask(0, head);
        const low = if (n == 0) at[1] else at[1] + 15;
        const from = at[0] - @divTrunc(q.w, 2) - @as(i32, if (n > 2) 5 else 0);
        g.sign(from, low, 0, head, color);
        const tall: i32 = if (n == 5) 32 else 36;
        if (n > 0) g.fine(from + q.w - 2, low - tall, 2, tall - 1, color);
        if (n > 2) g.sign(from + q.w - 2, low - tall, 0, switch (n) {
            3 => .eighth_up,
            4 => .sixteenth_up,
            else => .thirty_second_up,
        }, color);
    }
    for ([_]Sign{ .dot, .triplet, .rest_quarter }, [_]Press{ .dot, .triplet, .rest }, [_]bool{ t.value.dotted, t.value.triplet, false }) |icon, what, lit| Icon.center(ui, Icon.key(ui, &x, y, lit, what), icon, if (lit) style.back else style.bright);
    x += 10;
    for ([_]Sign{ .flat, .natural, .sharp }, [_]write.Sign{ .flat, .natural, .sharp }) |icon, a| {
        const lit = if (m) |n| n.sign == a else false;
        Icon.center(ui, Icon.key(ui, &x, y, lit, .{ .sign = a }), icon, if (lit) style.back else style.bright);
    }
    x += 10;
    for ([_]Sign{ .staccato_above, .staccatissimo_above, .tenuto_above, .accent_above, .marcato_above }, [_]write.Touch{ .staccato, .staccatissimo, .tenuto, .accent, .marcato }) |icon, a| {
        const lit = if (m) |n| n.touch == a else false;
        Icon.center(ui, Icon.key(ui, &x, y, lit, .{ .touch = a }), icon, if (lit) style.back else style.bright);
    }
    x += 10;
    const v = if (m) |n| n.velocity else t.velocity;
    var near: usize = 0;
    for (levels, 0..) |l, i| if (@abs(@as(i32, l) - v) < @abs(@as(i32, levels[near]) - v)) {
        near = i;
    };
    for (level_names, 0..) |name, i| {
        const lit = i == near;
        const at = Icon.key(ui, &x, y, lit, .{ .level = i });
        var all: i32 = 0;
        for (name) |ch| all += signs.mask(0, letter(ch)).w;
        var from = at[0] - @divTrunc(all, 2);
        for (name) |ch| {
            const q = signs.mask(0, letter(ch));
            g.sign(from - q.left, at[1] + 5, 0, letter(ch), if (lit) style.back else style.bright);
            from += q.w;
        }
    }
    x += 10;
    const right = left + field(ui, s).w;
    for ([_][]const u8{ "SAVE XML", "SAVE MIDI" }, 0..) |label, i| {
        const wide = 64;
        const at = right - @as(i32, @intCast(2 - i)) * (wide + 4) + 4;
        if (at >= x) ui.plate(at, y, wide, strip_h - 4, .small, label, style.audio, false, .{ .score = .{ .save = if (i == 0) .xml else .midi } });
    }
}
fn letter(ch: u8) Sign {
    return switch (ch) {
        'p' => .piano,
        'm' => .mezzo,
        else => .forte,
    };
}
/// What the buttons above the clip do for it.
pub fn equip(b: *Tools, ui: *const Ui, s: *const Session, c: *const Track.Clip) void {
    const m = meterOf(c);
    const k = rowKey(s) orelse if (s.chords.key == null and !s.chords.on() and ui.score.held.clip == c.id) ui.score.held.key else keyOf(s);
    var buf: [4]u8 = undefined;
    b.add(.{ .group = .tools, .least = 48, .label = b.print("{d}/{d}", .{ m.beats, m.unit }), .action = .{ .score = .meter }, .apart = true });
    b.add(.{ .group = .tools, .least = 72, .label = b.print("KEY {s}{s}", .{ k.name().text(&buf), if (k.dark()) "m" else "" }), .color = if (s.chords.key == null) style.dim else style.cv, .action = .{ .score = .key } });
    b.add(.{ .group = .tools, .least = 96, .label = switch (ui.score.staves) {
        .auto => "STAFF AUTO",
        .treble => "STAFF HIGH",
        .bass => "STAFF LOW",
        .both => "TWO STAVES",
    }, .action = if (drums(s)) null else .{ .score = .staves } });
    b.add(.{ .group = .tools, .least = 72, .label = if (ui.score.fine == 4) "FINE 16" else "FINE 32", .action = .{ .score = .fine } });
    b.add(.{ .group = .tools, .least = 60, .label = "SWING", .color = style.teal, .lit = c.swing, .action = .{ .score = .swing } });
    b.add(.{ .group = .tools, .least = 68, .label = "FOLLOW", .color = style.teal, .lit = ui.score.follow, .action = .{ .score = .follow } });
}
/// What the line at the bottom says.
pub fn hint(ui: *const Ui, s: *const Session) []const u8 {
    if (drums(s)) return "Double-click writes a drum. 1 to 6 value, . dot, T triplet, R rest, S V L M touch. Arrows walk, Delete takes away.";
    _ = ui;
    return "A to G write, Shift: into the chord. 1 to 6 value, . dot, T triplet, R rest, - = N signs, S V L M touch, W words. Arrows walk and move.";
}
