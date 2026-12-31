//! The timeline of a song: which clips lie on its tracks, and from where to where.
//! A track plays them one after the other, unless the grid has something for it.
//! Blocks that were copied share what is in them until somebody changes one of
//! them. Main thread only.
const std = @import("std");
const Engine = @import("../rack/engine.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Label = @import("../rack/label.zig");
const Score = @import("../rack/score.zig").Score;
const Tempo = @import("../rack/tempo.zig");
const Mts = @import("../rack/mts.zig");
const Session = @import("session.zig");
const History = @import("history.zig");
const Tape = Module.Tape;
const Slot = Session.Slot;
const Timeline = @This();
pub const bar = Track.bar;
pub const Meter = @import("../rack/meter.zig");
/// Ticks. No song is longer, and no block is shorter.
pub const longest = 10_000 * bar;
pub const shortest = Track.ticks_per_step / 2;
pub const most_marks = 128;
/// So many blocks lie on all tracks together, for whoever adds one. A performance
/// can make more of them.
pub const most = 1 << 14;

/// What is in a block. Nobody changes it: whoever wants to makes another one.
pub const Leaf = struct {
    alloc: std.mem.Allocator,
    refs: usize = 1,
    slot: Slot,

    pub fn create(alloc: std.mem.Allocator, from: *const Slot) !*Leaf {
        std.debug.assert(!from.recording());
        const l = try alloc.create(Leaf);
        l.* = .{ .alloc = alloc, .slot = from.* };
        if (l.slot.body == .sound) l.slot.body.sound.comp.hold();
        return l;
    }
    pub fn hold(l: *Leaf) *Leaf {
        l.refs += 1;
        return l;
    }
    pub fn release(l: *Leaf) void {
        l.refs -= 1;
        if (l.refs > 0) return;
        if (l.slot.body == .sound) l.slot.body.sound.comp.release();
        l.alloc.destroy(l);
    }
    fn drop(x: *anyopaque) void {
        @as(*Leaf, @ptrCast(@alignCast(x))).release();
    }
};
pub const Edges = struct {
    up: i64 = 0,
    down: i64 = 0,
    blend: i64 = 0,

    pub fn slice(e: Edges, first: bool, last: bool, long: i64) Edges {
        const up = if (first) @min(e.up, long) else 0;
        const blend = if (first) @min(e.blend, long) else 0;
        return .{ .up = up, .blend = blend, .down = if (last) @min(e.down, long - @max(up, blend)) else 0 };
    }
    /// The same without a neighbour: what was a crossfade rises from silence.
    pub fn alone(e: Edges) Edges {
        return .{ .up = @max(e.up, e.blend), .down = e.down };
    }
    pub fn valid(e: Edges, long: i64) bool {
        return e.up >= 0 and e.down >= 0 and e.blend >= 0 and (e.up == 0 or e.blend == 0) and e.down <= long and @max(e.up, e.blend) <= long - e.down;
    }
    pub fn any(e: Edges) bool {
        return e.up != 0 or e.down != 0 or e.blend != 0;
    }
};

/// Lies on a track from one tick to another.
pub const Block = struct {
    /// Playback knows it by this number, and so does the editor.
    id: u32,
    at: i64,
    long: i64,
    /// So much of its clip is left out at the beginning. One that goes round can
    /// have done so before.
    from: i64 = 0,
    leaf: *Leaf,
    edges: Edges = .{},

    /// Keep a fade only at the edge it belongs to. A split must not
    /// introduce two new fades in the middle of a continuous take.
    pub fn section(b: *const Block, first: i64, last: i64) Block {
        var z = b.*;
        z.at = first;
        z.long = last - first;
        z.from += first - b.at;
        z.edges = b.edges.slice(first == b.at, last == b.end(), z.long);
        return z;
    }

    pub fn end(b: *const Block) i64 {
        return b.at + b.long;
    }
    /// Where its clip would begin if nothing was left out.
    pub fn origin(b: *const Block) i64 {
        return b.at - b.from;
    }
    /// How far its borders can go. What plays once has nothing before its beginning
    /// and after its end.
    pub fn limits(b: *const Block) [2]i64 {
        if (goesRound(&b.leaf.slot)) return .{ 0, longest };
        return .{ @max(0, b.origin()), @min(longest, @max(b.at + shortest, b.origin() + b.leaf.slot.length())) };
    }
};
pub fn goesRound(c: *const Slot) bool {
    return c.body == .notes or c.body.sound.loop;
}
/// The blocks of a track, one after the other. None lies on another one.
pub const Line = std.ArrayList(Block);
pub const SetList = @import("setlist.zig");
/// A place that has a name.
pub const Mark = struct { at: i64, name: Label = .{} };
/// From one tick to another on some tracks, the last one included. Without a length
/// it is a place.
pub const Range = struct {
    from: i64,
    to: i64,
    first: usize,
    last: usize,
    pub fn long(r: *const Range) i64 {
        return r.to - r.from;
    }
    pub fn has(r: *const Range, i: usize) bool {
        return i >= r.first and i <= r.last;
    }
    /// The tracks of it that there are.
    fn end(r: *const Range, s: *const Session) usize {
        return @min(r.last + 1, s.strips.items.len);
    }
};
pub const Loop = struct { on: bool = false, from: i64 = 0, to: i64 = 4 * bar };
/// The metronome: whether it knocks while the song plays, how many bars it counts before
/// a recording lets the song begin, and how loud it is, in decibels. Like the place where
/// Play begins, that is no change of the song.
pub const Click = struct {
    pub const most = 2;
    pub const levels = [2]i8{ -24, 6 };
    on: bool = false,
    bars: u8 = 0,
    level: i8 = 0,
};
/// What a MIDI device can do here: what is repeated, whether only that is written, and
/// whether anything is, all tracks back from the grid, the marks around, and a new one.
/// Also the metronome, how many bars it counts, and another tempo from here on.
pub const Deed = enum { auto_fade, loop, punch, write, back, before, after, mark, click, count, tempo, meter, clear_meter, select_track, trim, crop, ripple, insert, fade_in, fade_out, xfade, listen, accept, discard };
/// A copy of what is in a block, for whoever changes it.
const Bench = struct { id: u32, slot: *Slot };

/// Where Play begins.
start: i64 = 0,
/// What is played round and round. It keeps its place while it is off.
loop: Loop = .{},
/// Only what is played inside of the loop is recorded and written, also while the song
/// does not go round there.
punch: bool = false,
/// Audio blocks get short fades where they would click, and neighbours run into
/// each other. It is heard only, and changes no block.
auto_fade: bool = false,
/// In the order of their places.
marks: std.ArrayList(Mark) = .empty,
/// The order the player chose, including repeated sections.
set: SetList = .{},
/// The places from which on the song has another tempo, in the same order. Until the
/// first one it has the tempo that it begins with, and none is at the beginning itself.
meters: Meter = .{},
lanes: Track.Curves = .{},
write_song: bool = false,

tempos: std.ArrayList(Tempo.Step) = .empty,
click: Click = .{},
/// The editor is about the timeline, and not about the open place of the grid.
front: bool = false,
/// The block that is in it then. Without one, nothing is.
open: ?u32 = null,
benches: std.ArrayList(Bench) = .empty,

pub fn deinit(t: *Timeline, s: *Session) void {
    for (t.benches.items) |b| s.discard(b.slot);
    t.benches.deinit(s.engine.alloc);
    t.marks.deinit(s.engine.alloc);
    t.tempos.deinit(s.engine.alloc);
}
/// Lets go of some blocks.
pub fn free(alloc: std.mem.Allocator, line: *Line) void {
    for (line.items) |*b| b.leaf.release();
    line.deinit(alloc);
    line.* = .empty;
}
/// The same blocks once more.
pub fn copied(alloc: std.mem.Allocator, blocks: []const Block) !Line {
    var line = Line.empty;
    try line.appendSlice(alloc, blocks);
    for (line.items) |*b| _ = b.leaf.hold();
    return line;
}
/// What some blocks have in them, each once and in the order in which they come.
pub const Leaves = std.array_hash_map.Auto(*Leaf, void);
/// The caller lets go of the list.
pub fn leavesOf(alloc: std.mem.Allocator, blocks: []const Block) !Leaves {
    var all = Leaves.empty;
    errdefer all.deinit(alloc);
    for (blocks) |*b| try all.put(alloc, b.leaf, {});
    return all;
}
/// Whether there is room for some more blocks.
pub fn room(s: *const Session, more: usize) !void {
    var n = more;
    for (s.strips.items) |*x| n += x.line.items.len;
    if (n > most) return error.TimelineFull;
}

pub const Ref = struct { strip: usize, index: usize };
pub fn find(s: *const Session, id: u32) ?Ref {
    for (s.strips.items, 0..) |*x, i| for (x.line.items, 0..) |*b, k| if (b.id == id) return .{ .strip = i, .index = k };
    return null;
}
pub fn at(s: *const Session, r: Ref) *Block {
    return &s.strips.items[r.strip].line.items[r.index];
}
/// The block at a tick.
pub fn under(s: *const Session, i: usize, tick: i64) ?*Block {
    for (s.strips.items[i].line.items) |*b| if (tick >= b.at and tick < b.end()) return b;
    return null;
}
/// Where the last block ends.
pub fn end(s: *const Session) i64 {
    var last: i64 = 0;
    for (s.strips.items) |*x| if (x.line.items.len > 0) {
        last = @max(last, x.line.items[x.line.items.len - 1].end());
    };
    return last;
}
pub fn empty(s: *const Session) bool {
    for (s.strips.items) |*x| if (x.line.items.len > 0) return false;
    return true;
}
/// The next number for a clip or a block.
pub fn number(s: *Session) u32 {
    s.last_clip += 1;
    return s.last_clip;
}

/// Takes away what lies between two ticks. Of what sticks out on both sides, the
/// first part keeps its number. The second one gets a new one, unless this is only
/// for a look.
pub fn wipe(alloc: std.mem.Allocator, line: *Line, from: i64, to: i64, s: ?*Session) !void {
    if (to <= from) return;
    try line.ensureUnusedCapacity(alloc, 1);
    var i: usize = 0;
    while (i < line.items.len) {
        const b = &line.items[i];
        if (b.end() <= from) {
            i += 1;
            continue;
        }
        if (b.at >= to) {
            // What it was blended with is gone, even if something else takes that place.
            if (b.at == to) b.edges = b.edges.alone();
            return;
        }
        // Splinters go as well.
        const left = if (from - b.at >= shortest) from - b.at else 0;
        const right = if (b.end() - to >= shortest) b.end() - to else 0;
        var rest = if (right > 0) b.section(to, b.end()) else b.*;
        if (left > 0) {
            b.* = b.section(b.at, from);
            i += 1;
            if (right == 0) continue;
            if (s) |x| rest.id = number(x);
            _ = rest.leaf.hold();
            return line.insertAssumeCapacity(i, rest);
        }
        if (right > 0) {
            b.* = rest;
            return;
        }
        b.leaf.release();
        _ = line.orderedRemove(i);
    }
}
/// Puts a block on a line, over whatever is there. It takes the block over, unless
/// that fails.
pub fn lay(alloc: std.mem.Allocator, line: *Line, new: Block, s: ?*Session) !void {
    try line.ensureUnusedCapacity(alloc, 2);
    wipe(alloc, line, new.at, new.end(), s) catch unreachable;
    const i = for (line.items, 0..) |*b, k| {
        if (b.at > new.at) break k;
    } else line.items.len;
    line.insertAssumeCapacity(i, new);
}
/// What some tracks had before, for the case that something fails half way.
const Before = struct {
    first: usize,
    count: usize = 0,
    lines: [Session.max_strips]Line = @splat(.empty),

    fn init(s: *const Session, first: usize, last: usize) !Before {
        var x = Before{ .first = first };
        errdefer x.drop(s.engine.alloc);
        for (first..@min(last + 1, s.strips.items.len)) |i| {
            x.lines[x.count] = try copied(s.engine.alloc, s.strips.items[i].line.items);
            x.count += 1;
        }
        return x;
    }
    fn back(x: *Before, s: *Session) void {
        for (x.lines[0..x.count], x.first..) |*line, i| std.mem.swap(Line, line, &s.strips.items[i].line);
    }
    fn drop(x: *Before, alloc: std.mem.Allocator) void {
        for (x.lines[0..x.count]) |*line| free(alloc, line);
    }
    /// It has worked.
    fn done(x: *const Before, s: *Session) void {
        for (x.first..x.first + x.count) |i| settle(s, i);
        freshen(s);
    }
};

/// Prepare all affected tracks privately. A failed edit never publishes half
/// a selection, and a preview never changes project or version contents.
pub const Edit = struct {
    pub const Kind = enum { trim, crop, ripple, insert };
    range: Range,
    kind: Kind,
    lines: Before,
    generation: u64,
    changed: usize = 0,
    listening: bool = false,
    started: bool = false,
    start: i64 = 0,

    pub fn create(s: *Session, r: Range, kind: Kind) !*Edit {
        if (r.from < 0 or r.to > longest or r.long() < shortest or r.last >= s.strips.items.len or r.first > r.last) return error.BadRange;
        if (busy(s)) return error.Recording;
        try s.history.mark(s);
        const alloc = s.engine.alloc;
        const x = try alloc.create(Edit);
        errdefer alloc.destroy(x);
        x.* = .{ .range = r, .kind = kind, .generation = s.history.count, .lines = .{ .first = r.first, .count = r.last - r.first + 1 } };
        errdefer x.lines.drop(alloc);
        var total: usize = 0;
        var kept: usize = 0;
        for (s.strips.items, 0..) |*track, i| {
            if (!r.has(i)) {
                total += track.line.items.len;
                continue;
            }
            const line = &x.lines.lines[i - r.first];
            try line.ensureTotalCapacity(alloc, track.line.items.len + 1);
            for (track.line.items) |*b| {
                const intersects = b.at < r.to and b.end() > r.from;
                switch (kind) {
                    .crop, .trim => {
                        if (!intersects) {
                            if (kind == .trim) try append(line, b.*, 0) else x.changed += 1;
                            continue;
                        }
                        const a = @max(r.from, b.at);
                        const z = @min(r.to, b.end());
                        if (z - a < shortest) return error.EditTooShort;
                        kept += 1;
                        if (a != b.at or z != b.end()) x.changed += 1;
                        try append(line, b.section(a, z), 0);
                    },
                    .ripple => {
                        if (b.end() <= r.from) {
                            try append(line, b.*, 0);
                            continue;
                        }
                        x.changed += 1;
                        if (b.at >= r.to) {
                            var next = b.*;
                            if (b.at == r.to) next.edges = b.edges.alone();
                            try append(line, next, -r.long());
                            continue;
                        }
                        const left = b.at < r.from;
                        if (left) try append(line, b.section(b.at, r.from), 0);
                        if (b.end() > r.to) {
                            var next = b.section(r.to, b.end());
                            if (left) next.id = number(s);
                            try append(line, next, -r.long());
                        }
                    },
                    .insert => {
                        if (b.end() <= r.from) {
                            try append(line, b.*, 0);
                            continue;
                        }
                        if (b.end() > longest - r.long()) return error.TimelineFull;
                        x.changed += 1;
                        if (b.at >= r.from) {
                            try append(line, b.*, r.long());
                            continue;
                        }
                        try append(line, b.section(b.at, r.from), 0);
                        var next = b.section(r.from, b.end());
                        next.id = number(s);
                        try append(line, next, r.long());
                    },
                }
            }
            mendEdges(line.items);
            total += line.items.len;
        }
        if (total > most) return error.TimelineFull;
        if (x.changed == 0 or (kind == .crop and kept == 0)) return error.NoChange;
        return x;
    }
    fn busy(s: *const Session) bool {
        return s.recording() or s.trail.on() or s.chronicle.on() or s.hands.writing();
    }
    fn append(line: *Line, b: Block, by: i64) !void {
        if (b.long < shortest) return error.EditTooShort;
        var z = b;
        z.at += by;
        _ = z.leaf.hold();
        line.appendAssumeCapacity(z);
    }
    pub fn blocks(x: *const Edit, i: usize) []const Block {
        return x.lines.lines[i - x.range.first].items;
    }
    fn check(x: *const Edit, s: *Session) !void {
        if (busy(s)) return error.Recording;
        try s.history.mark(s);
        if (s.history.count != x.generation or x.range.last >= s.strips.items.len) return error.ChangedTrack;
    }
    pub fn listen(x: *Edit, s: *Session) !void {
        if (x.listening) return x.restore(s);
        try x.check(s);
        for (x.range.first..x.range.last + 1) |i| if (s.astray(i)) return error.GridPlaying;
        x.listening = true;
        errdefer x.restore(s);
        x.start = s.engine.start.load(.acquire);
        x.started = false;
        for (x.range.first..x.range.last + 1) |i| try publishBlocks(s, i, x.blocks(i));
        x.started = !s.engine.playing.load(.acquire);
        // A live transport stays in place. Starting an audition from rest
        // changes only the engine, never the saved project cursor.
        if (x.started) s.engine.start.store(if (x.kind == .ripple or x.kind == .insert) @max(0, x.range.from - 960) else x.range.from, .release);
        s.engine.playing.store(true, .release);
    }
    fn restore(x: *Edit, s: *Session) void {
        if (!x.listening) return;
        x.listening = false;
        if (x.started and !busy(s)) s.engine.playing.store(false, .release);
        if (x.started) s.engine.start.store(x.start, .release);
        for (x.range.first..x.range.end(s)) |i| settle(s, i);
    }
    pub fn apply(x: *Edit, s: *Session) !void {
        try x.check(s);
        x.restore(s);
        x.lines.back(s);
        x.lines.done(s);
    }
    pub fn deinit(x: *Edit, alloc: std.mem.Allocator) void {
        x.lines.drop(alloc);
        alloc.destroy(x);
    }
    pub fn close(x: *Edit, s: *Session) void {
        x.restore(s);
        x.deinit(s.engine.alloc);
    }
};

/// After every change of what lies on a track: playback hears it, and whoever
/// follows the timeline goes on doing so.
pub fn settle(s: *Session, i: usize) void {
    mendEdges(s.strips.items[i].line.items);
    publish(s, i) catch {};
    if (s.follows(i) != s.led(i)) s.lead(i);
}
/// The same for all tracks, and for what is open.
pub fn settleAll(s: *Session) void {
    for (0..s.strips.items.len) |i| settle(s, i);
    freshen(s);
}
/// Gives playback the list of what lies on a track. Without memory it goes by the
/// one that it has.
fn publish(s: *Session, i: usize) !void {
    const alloc = s.engine.alloc;
    var mixed: ?Line = if (s.chronicle.has(s, i)) try s.chronicle.over(s, i, null) else null;
    defer if (mixed) |*m| free(alloc, m);
    const blocks = if (mixed) |*m| m.items else s.strips.items[i].line.items;
    try publishBlocks(s, i, blocks);
}
fn publishBlocks(s: *Session, i: usize, blocks: []const Block) !void {
    const alloc = s.engine.alloc;
    switch (s.strips.items[i].module.state) {
        inline .track, .tape => |t| {
            const midi = @TypeOf(t) == *Track;
            const S = Score(if (midi) Track.Clip else Tape.Clip);
            const parts = try alloc.alloc(S.Part, blocks.len);
            defer alloc.free(parts);
            for (parts, blocks, 0..) |*p, *b, k| {
                p.* = .{ .at = b.at, .end = b.end(), .origin = b.origin(), .id = b.id, .clip = if (midi) &b.leaf.slot.body.notes.clip else &b.leaf.slot.body.sound, .owner = b.leaf };
                p.fade_in = b.edges.up;
                p.fade_out = b.edges.down;
                if (k == 0) continue;
                const a = &blocks[k - 1];
                if (!midi and b.edges.blend > 0 and a.end() == b.at and a.edges.down == 0) {
                    p.blend = overlap(a, b.edges.blend);
                }
                p.joined = !a.edges.any() and !b.edges.any() and a.end() == b.at and a.origin() == b.origin() and (a.leaf == b.leaf or alikeSound(a, b));
            }
            if (!midi and s.time.auto_fade) autoFade(parts, blocks);
            const new = try S.create(alloc, parts, Leaf.drop);
            for (blocks) |*b| _ = b.leaf.hold();
            t.score.relay.give(new);
        },
        else => {},
    }
}
/// Long enough not to click, in ticks: at 120 beats a minute about 8 and 16 ms.
const edge_fade = 15;
const edge_blend = 30;
/// Whatever somebody has faded by hand stays as it is.
fn autoFade(parts: anytype, blocks: []const Block) void {
    for (parts, blocks, 0..) |*p, *b, k| {
        if (p.joined or b.edges.up != 0 or b.edges.blend != 0) continue;
        const room_for = b.long - b.edges.down;
        const n = if (k > 0 and blocks[k - 1].end() == b.at and blocks[k - 1].edges.down == 0) overlap(&blocks[k - 1], @min(edge_blend, room_for)) else 0;
        if (n > 0) p.blend = n else p.fade_in = @min(edge_fade, room_for);
    }
    // An end that the next one runs over or goes on from needs no fade.
    for (parts, blocks, 0..) |*p, *b, k| {
        if (b.edges.down != 0 or k + 1 < parts.len and (parts[k + 1].joined or parts[k + 1].blend > 0)) continue;
        p.fade_out = @min(edge_fade, b.long - @max(p.fade_in, p.blend));
    }
}
/// Two clips play the same sound in the same way, whatever they are called.
fn alikeSound(a: *const Block, b: *const Block) bool {
    return a.leaf.slot.body == .sound and b.leaf.slot.body == .sound and a.leaf.slot.body.sound.alike(&b.leaf.slot.body.sound);
}
/// When an edit separates two blocks, retain the incoming ramp. It must
/// never start blending with unrelated material moved there later.
fn mendEdges(blocks: []Block) void {
    for (blocks, 0..) |*b, i| {
        b.edges = b.edges.slice(true, true, b.long);
        if (b.edges.blend == 0) continue;
        const n = if (i > 0 and blocks[i - 1].end() == b.at and blocks[i - 1].edges.down == 0) overlap(&blocks[i - 1], b.edges.blend) else 0;
        if (n == 0) b.edges.up = b.edges.blend;
        b.edges.blend = n;
    }
}
/// Extra audio to the right of the cut, bounded by one pass of the outgoing take.
pub fn overlap(a: *const Block, want: i64) i64 {
    if (a.leaf.slot.body != .sound) return 0;
    const c = &a.leaf.slot.body.sound;
    const past = a.from + a.long;
    const room_left = if (c.loop) c.length() - @mod(past, c.length()) else @max(0, c.length() - past);
    return @min(want, room_left);
}
pub fn setEdges(s: *Session, id: u32, edges: Edges) !void {
    const r = find(s, id) orelse return error.Gone;
    const b = at(s, r);
    if (b.leaf.slot.body != .sound or !edges.valid(b.long)) return error.InvalidFade;
    if (edges.blend > 0) {
        if (r.index == 0) return error.NoHandle;
        const a = &s.strips.items[r.strip].line.items[r.index - 1];
        if (a.end() != b.at or a.edges.down != 0 or overlap(a, edges.blend) < edges.blend) return error.NoHandle;
    }
    b.edges = edges;
    settle(s, r.strip);
}

/// Tells playback where it begins, what it repeats, where it records, how fast it goes,
/// and what the metronome does.
pub fn tell(s: *Session) void {
    const t = &s.time;
    // Without memory it goes on as before.
    if (!s.engine.sent_meters.same(&t.meters)) {
        s.engine.sent_meters = t.meters;
        s.engine.meters.publish(&t.meters);
    }
    s.engine.chart(t.tempos.items) catch {};
    s.engine.harmonize(&s.chords);
    s.engine.recite(s.lyrics.text.items);
    s.engine.tune(&Mts.pitches(&s.tuning));
    for (s.scene_settings, 0..) |row, i| if (row.follow_chords) s.syncScene(i);
    s.engine.start.store(t.start, .release);
    const part = Engine.Loop{ .from = @intCast(t.loop.from), .to = @intCast(t.loop.to) };
    s.engine.loop.store(@bitCast(if (t.loop.on) part else Engine.Loop{}), .release);
    s.engine.punch.store(@bitCast(if (t.punch and s.trail.begun) part else Engine.Loop{}), .release);
    const gain = std.math.pow(f32, 10, @as(f32, @floatFromInt(t.click.level)) / 20);
    s.engine.click.gain.store(@bitCast(gain), .monotonic);
    s.engine.click.on.store(t.click.on, .release);
}

/// Takes everything away in a range. What sticks out stays.
pub fn clear(s: *Session, r: Range) !void {
    var before = try Before.init(s, r.first, r.last);
    defer before.drop(s.engine.alloc);
    errdefer before.back(s);
    for (r.first..r.end(s)) |i| try wipe(s.engine.alloc, &s.strips.items[i].line, r.from, r.to, s);
    before.done(s);
}
pub fn remove(s: *Session, id: u32) void {
    const r = find(s, id) orelse return;
    const b = s.strips.items[r.strip].line.orderedRemove(r.index);
    b.leaf.release();
    settle(s, r.strip);
    freshen(s);
}
/// Cuts in two what lies across the ends of a range. Tells whether there was
/// anything.
pub fn split(s: *Session, r: Range) !bool {
    try room(s, 2 * (r.end(s) - r.first));
    var any = false;
    for (r.first..r.end(s)) |i| {
        const line = &s.strips.items[i].line;
        try line.ensureUnusedCapacity(s.engine.alloc, 2);
        var done = false;
        for ([_]i64{ r.from, r.to }) |tick| {
            const b = under(s, i, tick) orelse continue;
            if (tick - b.at < shortest or b.end() - tick < shortest) continue;
            var second = b.section(tick, b.end());
            second.id = number(s);
            _ = second.leaf.hold();
            b.* = b.section(b.at, tick);
            line.insertAssumeCapacity(find(s, b.id).?.index + 1, second);
            done = true;
        }
        if (done) settle(s, i);
        any = any or done;
    }
    return any;
}
/// The second goes on exactly where the first one stops, with the same clip.
fn continues(a: *const Block, b: *const Block) bool {
    return a.end() == b.at and b.from == a.from + a.long and (a.leaf == b.leaf or same(&a.leaf.slot, &b.leaf.slot));
}
/// Takes cuts back: what was one clip and still fits together is one block again, at
/// every seam from one end of the range to the other, both ends included. The fades
/// at the outer edges stay, and those at the seam go with it. Tells whether there was
/// anything.
pub fn join(s: *Session, r: Range) !bool {
    // What is open may have been changed since it was cut.
    seal(s);
    var any = false;
    var open = s.time.open;
    for (r.first..r.end(s)) |i| {
        const line = &s.strips.items[i].line;
        var done = false;
        var k: usize = 1;
        while (k < line.items.len) {
            const a = &line.items[k - 1];
            const b = &line.items[k];
            if (b.at < r.from or b.at > r.to or !continues(a, b)) {
                k += 1;
                continue;
            }
            a.long += b.long;
            a.edges.down = b.edges.down;
            if (open == b.id) open = a.id;
            line.orderedRemove(k).leaf.release();
            done = true;
        }
        if (done) settle(s, i);
        any = any or done;
    }
    if (!any) return false;
    freshen(s);
    if (open) |id| if (s.time.open != id) try show(s, id);
    return true;
}
/// Gives a block other borders, over whatever is there. Its clip stays where it is,
/// and what goes round fills as much as somebody wants.
pub fn trim(s: *Session, id: u32, from: i64, to: i64) !void {
    const r = find(s, id) orelse return;
    const line = &s.strips.items[r.strip].line;
    const b = trimmed(&line.items[r.index], from, to);
    if (std.meta.eql(b, line.items[r.index])) return;
    try line.ensureUnusedCapacity(s.engine.alloc, 2);
    const old_end = line.items[r.index].end();
    // It must not cut itself.
    _ = line.orderedRemove(r.index);
    // Whoever is blended with its end still is, if that has not moved.
    const next = if (b.end() == old_end and r.index < line.items.len) line.items[r.index] else null;
    lay(s.engine.alloc, line, b, s) catch unreachable;
    if (next) |x| line.items[find(s, x.id).?.index].edges = x.edges;
    settle(s, r.strip);
    freshen(s);
}
/// How it would be with other borders, as far as it can have them. One that nobody
/// moves stays where it is.
pub fn trimmed(old: *const Block, from: i64, to: i64) Block {
    var b = old.*;
    const low, const high = old.limits();
    const last = if (to == old.end()) to else std.math.clamp(to, @min(old.at + shortest, high), high);
    const first = if (from == old.at) from else std.math.clamp(from, low, @max(low, last - shortest));
    b.at = first;
    b.long = last - first;
    b.edges = b.edges.slice(true, true, b.long);
    if (first != old.at) b.edges = b.edges.alone();
    b.from += first - old.at;
    // It has gone round before that.
    if (b.from < 0) b.from = @mod(b.from, old.leaf.slot.length());
    return b;
}

/// A part of the timeline, for whoever puts it somewhere else. By then the song can
/// be another version of itself, or another song.
pub const Scrap = struct {
    long: i64,
    tracks: usize,
    items: []Item,
    sheets: []Sheet,
    /// `track` and `at` count from where the part begins. The number is that of the
    /// block, if all of it is here.
    pub const Item = struct { track: usize, at: i64, long: i64, from: i64, id: u32, sheet: usize, edges: Edges = .{} };
    /// What some of them have in them.
    pub const Sheet = struct { leaf: *Leaf, from: Session.Roots, track: usize };
    /// Another song is open.
    pub fn estrange(x: *Scrap) void {
        for (x.sheets) |*y| y.from.foreign = true;
    }
};
/// A copy of what lies in a range, for whoever keeps it until `forget`.
pub fn take(s: *Session, r: Range) !*Scrap {
    seal(s);
    const alloc = s.engine.alloc;
    var items: std.ArrayList(Scrap.Item) = .empty;
    defer items.deinit(alloc);
    var sheets: std.ArrayList(Scrap.Sheet) = .empty;
    defer sheets.deinit(alloc);
    for (r.first..r.end(s)) |i| for (s.strips.items[i].line.items) |*b| {
        const from = @max(b.at, r.from);
        const to = @min(b.end(), r.to);
        if (to - from < shortest) continue;
        const track = i - r.first;
        // Without the one before, there is nothing to blend with where it goes.
        const last = if (items.items.len > 0) &items.items[items.items.len - 1] else null;
        const beside = last != null and last.?.track == track and last.?.at + last.?.long == from - r.from;
        const edges = b.edges.slice(from == b.at, to == b.end(), to - from);
        const sheet = for (sheets.items, 0..) |*x, k| {
            if (x.leaf == b.leaf and x.track == track) break k;
        } else blk: {
            try sheets.append(alloc, .{ .leaf = b.leaf, .from = s.rootsOf(&b.leaf.slot, i), .track = track });
            break :blk sheets.items.len - 1;
        };
        try items.append(alloc, .{ .track = track, .at = from - r.from, .long = to - from, .from = b.from + from - b.at, .id = if (to - from == b.long) b.id else 0, .sheet = sheet, .edges = if (beside) edges else edges.alone() });
    };
    const x = try alloc.create(Scrap);
    errdefer alloc.destroy(x);
    const all = try alloc.dupe(Scrap.Item, items.items);
    errdefer alloc.free(all);
    x.* = .{ .long = r.long(), .tracks = r.last + 1 - r.first, .items = all, .sheets = try alloc.dupe(Scrap.Sheet, sheets.items) };
    for (x.sheets) |*y| _ = y.leaf.hold();
    return x;
}
pub fn forget(s: *Session, x: *Scrap) void {
    const alloc = s.engine.alloc;
    for (x.sheets) |*y| y.leaf.release();
    alloc.free(x.sheets);
    alloc.free(x.items);
    alloc.destroy(x);
}
/// Whether it can go to the tracks from this one on.
pub fn fits(s: *const Session, x: *const Scrap, strip: usize) !void {
    for (x.sheets) |*y| {
        if (strip + y.track >= s.strips.items.len) return error.NoTrackThere;
        try s.fits(strip + y.track, &y.leaf.slot);
    }
}
/// Puts it on the timeline from this track and this tick on. What was there before
/// goes, also where the part has gaps. Tells where it is then.
pub fn put(s: *Session, x: *const Scrap, strip: usize, tick: i64) !Range {
    try fits(s, x, strip);
    try room(s, x.items.len + x.tracks);
    var before = try Before.init(s, strip, strip + x.tracks - 1);
    defer before.drop(s.engine.alloc);
    errdefer before.back(s);
    const r = try insert(s, x, strip, tick, false);
    before.done(s);
    return r;
}
/// The same without telling anybody. `moves` if it was taken away somewhere else:
/// then the blocks keep their numbers.
fn insert(s: *Session, x: *const Scrap, strip: usize, tick: i64, moves: bool) !Range {
    const alloc = s.engine.alloc;
    const new = try alloc.alloc(*Leaf, x.sheets.len);
    defer alloc.free(new);
    var n: usize = 0;
    defer for (new[0..n]) |l| l.release();
    for (x.sheets, new) |*y, *l| {
        const c = try s.aimed(&y.leaf.slot, &y.from, strip + y.track);
        defer s.discard(c);
        // On its own track it goes on sharing what is in it.
        l.* = if (same(&y.leaf.slot, c)) y.leaf.hold() else try .create(alloc, c);
        n += 1;
    }
    const r = Range{ .from = tick, .to = @min(longest, tick + x.long), .first = strip, .last = @min(strip + x.tracks, s.strips.items.len) - 1 };
    for (r.first..r.last + 1) |i| try wipe(alloc, &s.strips.items[i].line, r.from, r.to, s);
    for (x.items) |*y| {
        const long = @min(y.long, longest - tick - y.at);
        if (long < shortest) continue;
        const id = if (moves and y.id != 0 and find(s, y.id) == null) y.id else number(s);
        const leaf = new[y.sheet].hold();
        errdefer leaf.release();
        try lay(alloc, &s.strips.items[strip + y.track].line, .{ .id = id, .at = tick + y.at, .long = long, .from = y.from, .leaf = leaf, .edges = y.edges.slice(true, long == y.long, long) }, s);
    }
    return r;
}
/// Brings what is in a range so many ticks and tracks further, or a copy of it.
/// Tells where it is then.
pub fn move(s: *Session, r: Range, by: i64, tracks: i64, copies: bool) !Range {
    const to = std.math.clamp(r.from + by, 0, longest - bar);
    const first: usize = @intCast(std.math.clamp(@as(i64, @intCast(r.first)) + tracks, 0, @as(i64, @intCast(s.strips.items.len - 1))));
    if (to == r.from and first == r.first) return r;
    const x = try take(s, r);
    defer forget(s, x);
    try fits(s, x, first);
    if (copies) try room(s, x.items.len + x.tracks);
    var before = try Before.init(s, @min(first, r.first), @max(first, r.first) + x.tracks - 1);
    defer before.drop(s.engine.alloc);
    errdefer before.back(s);
    if (!copies) for (r.first..r.end(s)) |i| try wipe(s.engine.alloc, &s.strips.items[i].line, r.from, r.to, s);
    const there = try insert(s, x, first, to, !copies);
    before.done(s);
    return there;
}
/// Once more, right behind it.
pub fn duplicate(s: *Session, r: Range) !Range {
    if (r.to + r.long() > longest) return error.TimelineFull;
    const x = try take(s, r);
    defer forget(s, x);
    return put(s, x, r.first, r.to);
}
/// The same for a single block. The new one is open then.
pub fn again(s: *Session, id: u32) !void {
    const r = find(s, id) orelse return;
    const b = at(s, r);
    const there = try duplicate(s, .{ .from = b.at, .to = b.end(), .first = r.strip, .last = r.strip });
    if (under(s, r.strip, there.from)) |new| try show(s, new.id);
}

/// Puts a clip on a track from its beginning on. Without a length it is there once.
/// Tells the number of the block.
pub fn add(s: *Session, i: usize, tick: i64, c: *const Slot, long: ?i64) !u32 {
    if (c.recording()) return error.Recording;
    try s.fits(i, c);
    try room(s, 2);
    const alloc = s.engine.alloc;
    const home = if (s.spotOf(c.id())) |x| x.strip else i;
    const leaf = if (home == i) try Leaf.create(alloc, c) else blk: {
        const y = try s.twin(c);
        defer s.discard(y);
        s.adapt(y, home, i);
        break :blk try Leaf.create(alloc, y);
    };
    errdefer leaf.release();
    const whole = c.length();
    const want = if (goesRound(c)) long orelse whole else @min(long orelse whole, whole);
    const start = std.math.clamp(tick, 0, longest - bar);
    const id = number(s);
    try lay(alloc, &s.strips.items[i].line, .{ .id = id, .at = start, .long = std.math.clamp(want, shortest, longest - start), .leaf = leaf }, s);
    settle(s, i);
    freshen(s);
    return id;
}
/// Place a set of aligned, independent deck slices as one edit. If any
/// allocation fails, restore all the lines including their published scores.
pub fn addLayers(s: *Session, r: Range, clips: *const [Session.max_strips]?*Slot) !void {
    var before = try Before.init(s, r.first, r.last);
    defer before.drop(s.engine.alloc);
    errdefer {
        before.back(s);
        settleAll(s);
    }
    for (r.first..r.last + 1) |i| if (clips[i]) |c| {
        _ = try add(s, i, r.from, c, r.to - r.from);
    };
}
/// Puts all clips of a scene there. It lasts as long as the longest of them, and the
/// others go round until then. Where the scene has nothing, there is silence.
pub fn addScene(s: *Session, scene: usize, tick: i64) !Range {
    var long: i64 = 0;
    for (s.strips.items) |*x| if (x.under == 0) if (x.clips[scene]) |c| {
        if (!c.recording()) long = @max(long, c.length());
    };
    if (long == 0) return error.EmptyScene;
    // Whole bars, or else the next scene would not begin with one.
    long = s.time.meters.ceil(tick + long) - tick;
    if (tick + long > longest) return error.TimelineFull;
    const r = Range{ .from = tick, .to = tick + long, .first = 0, .last = s.strips.items.len - 1 };
    var before = try Before.init(s, r.first, r.last);
    defer before.drop(s.engine.alloc);
    errdefer {
        before.back(s);
        settleAll(s);
    }
    try clear(s, r);
    for (s.strips.items, 0..) |*x, i| if (x.under == 0) if (x.clips[scene]) |c| if (!c.recording()) {
        _ = try add(s, i, tick, c, long);
    };
    // Only arranging an entire scene writes its tempo into the arrangement.
    if (s.scene_settings[scene].tempo) |bpm| {
        const n = try addTempo(s, tick, bpm);
        setRamp(s, n, false);
    }
    return r;
}
/// Silence for the keys or the sequencer to fill, as a new clip in the grid.
pub fn blank(s: *Session, i: usize, tick: i64, long: i64) !u32 {
    const c = try s.blankSlot(i);
    defer s.discard(c);
    c.body.notes.clip.meter = s.time.meters.at(tick).meter;
    c.body.notes.clip.steps = @intCast(std.math.clamp(@divFloor(long, Track.ticks_per_step), 1, Track.Clip.max_steps));
    return add(s, i, tick, c, long);
}

/// What is in a block, as it is in the editor if it is there.
pub fn inside(s: *const Session, id: u32) ?*const Slot {
    if (benchOf(s, id)) |b| return b.slot;
    return &at(s, find(s, id) orelse return null).leaf.slot;
}
/// Opens a block in the editor.
pub fn show(s: *Session, id: u32) !void {
    const r = find(s, id) orelse return error.Gone;
    seal(s);
    _ = try bench(s, id);
    s.time.open = id;
    s.time.front = true;
    s.open.strip = r.strip;
    sweep(s);
    s.attend();
}
/// The editor goes back to the grid.
pub fn close(s: *Session) void {
    seal(s);
    s.time.open = null;
    s.time.front = false;
    sweep(s);
}
/// Goes to a track without opening any of its blocks.
pub fn choose(s: *Session, i: usize) void {
    close(s);
    s.time.front = true;
    s.open.strip = i;
    s.attend();
}
pub fn opened(s: *const Session) ?*Slot {
    return (benchOf(s, s.time.open orelse return null) orelse return null).slot;
}
fn benchOf(s: *const Session, id: u32) ?*Bench {
    for (s.time.benches.items) |*b| if (b.id == id) return b;
    return null;
}
/// A copy of what is in a block, for whoever changes it. `changed` has to come after
/// that.
pub fn bench(s: *Session, id: u32) !*Slot {
    if (benchOf(s, id)) |b| return b.slot;
    const b = at(s, find(s, id) orelse return error.Gone);
    try s.time.benches.ensureUnusedCapacity(s.engine.alloc, 1);
    const c = try s.engine.alloc.create(Slot);
    copyInto(c, &b.leaf.slot, id);
    s.time.benches.appendAssumeCapacity(.{ .id = id, .slot = c });
    return c;
}
fn copyInto(c: *Slot, from: *const Slot, id: u32) void {
    c.* = from.*;
    switch (c.body) {
        .notes => |*n| n.clip.id = id,
        .sound => |*x| {
            x.id = id;
            x.comp.hold();
        },
    }
}
/// Somebody has changed what is on the bench of a block.
pub fn changed(s: *Session, id: u32) void {
    finish(s, id);
    if (s.time.open != id) sweep(s);
}
/// The block gets what is on its bench, if that is anything new.
fn finish(s: *Session, id: u32) void {
    const b = benchOf(s, id) orelse return;
    const r = find(s, id) orelse return;
    const x = at(s, r);
    if (same(&x.leaf.slot, b.slot)) return;
    renumber(s, b.slot, &x.leaf.slot);
    const new = Leaf.create(s.engine.alloc, b.slot) catch return;
    x.leaf.release();
    x.leaf = new;
    settle(s, r.strip);
}
/// All benches at once, before somebody looks at the blocks.
pub fn seal(s: *Session) void {
    var i = s.time.benches.items.len;
    while (i > 0) {
        i -= 1;
        finish(s, s.time.benches.items[i].id);
    }
}
/// Puts away the benches that nobody needs. Somebody may be in the middle of changing
/// more than one of them, so what is new on them stays.
fn sweep(s: *Session) void {
    var i = s.time.benches.items.len;
    while (i > 0) {
        i -= 1;
        const id = s.time.benches.items[i].id;
        if (id == s.time.open) continue;
        finish(s, id);
        s.discard(s.time.benches.swapRemove(i).slot);
    }
}
/// The blocks are others now. What is open shows that, or it is closed if its block
/// is gone.
pub fn freshen(s: *Session) void {
    var i = s.time.benches.items.len;
    while (i > 0) {
        i -= 1;
        const b = s.time.benches.items[i];
        if (find(s, b.id)) |r| {
            const now = &at(s, r).leaf.slot;
            if (same(now, b.slot)) continue;
            if (b.slot.body == .sound) b.slot.body.sound.comp.release();
            copyInto(b.slot, now, b.id);
            continue;
        }
        s.discard(b.slot);
        _ = s.time.benches.swapRemove(i);
    }
    const id = s.time.open orelse return;
    if (find(s, id)) |r| s.open.strip = r.strip else s.time.open = null;
}
/// Whatever the numbers of the clips are.
pub fn same(a: *const Slot, b: *const Slot) bool {
    return History.alike(a, b, false);
}
/// A new pattern gets a version that no other one in this song has. Otherwise two
/// that both came out of the same one, by way of Undo, could be taken for one.
fn renumber(s: *Session, new: *Slot, old: *const Slot) void {
    const v, const was = switch (new.body) {
        .notes => |*n| .{ &n.clip.version, old.body.notes.clip.version },
        .sound => |*c| .{ &c.version, old.body.sound.version },
    };
    if (v.* != was) v.* = 1 << 31 | number(s);
}
/// Changes what is in all blocks that this concerns. Those that share it go on doing
/// so. `f` tells whether it has changed anything.
pub fn remake(s: *Session, x: anytype, concerns: fn (@TypeOf(x), *const Slot, usize) bool, f: fn (@TypeOf(x), *Slot, usize) bool) !void {
    const alloc = s.engine.alloc;
    seal(s);
    defer freshen(s);
    for (0..s.strips.items.len) |i| {
        var done: std.AutoHashMapUnmanaged(*Leaf, *Leaf) = .empty;
        defer {
            var it = done.iterator();
            while (it.next()) |e| {
                e.key_ptr.*.release();
                e.value_ptr.*.release();
            }
            done.deinit(alloc);
        }
        defer if (done.count() > 0) settle(s, i);
        for (s.strips.items[i].line.items) |*b| {
            if (!done.contains(b.leaf)) {
                if (!concerns(x, &b.leaf.slot, i)) continue;
                try done.ensureUnusedCapacity(alloc, 1);
                const c = try alloc.create(Slot);
                copyInto(c, &b.leaf.slot, b.leaf.slot.id());
                defer s.discard(c);
                if (!f(x, c, i)) continue;
                renumber(s, c, &b.leaf.slot);
                const new = try Leaf.create(alloc, c);
                done.putAssumeCapacity(b.leaf.hold(), new);
            }
            const new = done.get(b.leaf).?.hold();
            b.leaf.release();
            b.leaf = new;
        }
    }
}

/// Where the song is on the timeline, or where Play would begin.
pub fn place(s: *const Session) i64 {
    return @intFromFloat(@floor((s.engine.place() orelse return s.time.start) + 0.001));
}
pub fn begin(s: *Session, tick: i64) void {
    s.time.start = std.math.clamp(tick, 0, longest - bar);
    tell(s);
}
/// A song that plays goes on there with the next bar. One that does not begins there
/// once it plays.
pub fn go(s: *Session, tick: i64) void {
    if (s.engine.where() == null or !s.engine.playing.load(.monotonic)) return begin(s, tick);
    s.engine.hop.store(std.math.clamp(tick, 0, longest - bar), .release);
}
/// The song goes to a block, and begins with it if it does not play yet.
pub fn play(s: *Session, id: u32) void {
    const r = find(s, id) orelse return;
    if (!s.follows(r.strip)) s.back(r.strip);
    go(s, at(s, r).at);
    s.engine.perform(true);
}
/// The song stands still, and the grid has every track for which the timeline has
/// anything. Whoever looks at the timeline then and lets the song begin means that.
pub fn returns(s: *const Session) bool {
    if (s.engine.where() != null or s.engine.playing.load(.monotonic) or s.chronicle.on()) return false;
    var any = false;
    for (0..s.strips.items.len) |i| {
        if (s.astray(i)) any = true else if (s.follows(i)) return false;
    }
    return any;
}
/// This part is played round and round from now on, if the loop is on.
pub fn repeat(s: *Session, from: i64, to: i64) void {
    const first = std.math.clamp(@min(from, to), 0, longest - shortest);
    s.time.loop.from = first;
    s.time.loop.to = std.math.clamp(@max(from, to), first + shortest, longest);
    tell(s);
}
pub fn toggleLoop(s: *Session) void {
    s.time.loop.on = !s.time.loop.on;
    tell(s);
}
pub fn togglePunch(s: *Session) void {
    s.time.punch = !s.time.punch;
    tell(s);
}
pub fn toggleClick(s: *Session) void {
    s.time.click.on = !s.time.click.on;
    tell(s);
}
pub fn nextCount(s: *Session) void {
    s.time.click.bars = (s.time.click.bars + 1) % (Click.most + 1);
}
pub fn setClick(s: *Session, level: i8) void {
    s.time.click.level = std.math.clamp(level, Click.levels[0], Click.levels[1]);
    tell(s);
}
/// Comes right before a recording lets the song begin. One that plays already goes on
/// without a count.
pub fn countIn(s: *Session) void {
    if (!s.engine.playing.load(.monotonic)) s.engine.click.count.store(s.time.click.bars, .release);
}
/// Where the song would be if it had begun with the bars that are being counted. That
/// can be before the beginning of everything.
pub fn counted(s: *const Session) ?i64 {
    const left = s.engine.click.left.load(.monotonic);
    if (left <= 0) return null;
    const set = &s.time.set;
    // A section of the set list begins at its own place.
    const from = if (set.index(s.engine.queued_section.load(.monotonic))) |i| set.all()[i].at else s.time.start;
    return from - left;
}
/// Gives a place a name. If it has one already, it gets this one. Tells which mark
/// that is.
pub fn mark(s: *Session, tick: i64, name: Label) !usize {
    const all = &s.time.marks;
    const i = for (all.items, 0..) |*m, k| {
        if (m.at >= tick) break k;
    } else all.items.len;
    if (i < all.items.len and all.items[i].at == tick) all.items[i].name = name else {
        if (all.items.len == most_marks) return error.TooManyMarks;
        try all.insert(s.engine.alloc, i, .{ .at = tick, .name = name });
    }
    return i;
}
pub fn unmark(s: *Session, i: usize) void {
    _ = s.time.marks.orderedRemove(i);
}
/// Brings one somewhere else, and the entries of the set list that begin there. Two at
/// the same place become one.
pub fn moveMark(s: *Session, i: usize, tick: i64) usize {
    return moveMarkWith(s, i, tick, s.time.set.startingAt(s.time.marks.items[i].at));
}
/// While it is dragged it passes other entries, which stay where they are.
pub fn moveMarkWith(s: *Session, i: usize, tick: i64, rows: SetList.Rows) usize {
    const all = &s.time.marks;
    var m = all.orderedRemove(i);
    m.at = std.math.clamp(tick, 0, longest);
    for (s.time.set.items(), 0..) |*section, k| if (rows.isSet(k)) {
        section.at = m.at;
    };
    const k = for (all.items, 0..) |*x, n| {
        if (x.at >= m.at) break n;
    } else all.items.len;
    if (k < all.items.len and all.items[k].at == m.at) all.items[k] = m else all.insertAssumeCapacity(k, m);
    return k;
}
/// Which tempo the song has at a place: 0 is the one that it begins with, and after that
/// they are counted like `tempos`.
pub fn tempoAt(s: *const Session, tick: i64) usize {
    return for (s.time.tempos.items, 0..) |*x, i| {
        if (x.at > tick) break i;
    } else s.time.tempos.items.len;
}
/// The one that somebody means who does not say which: where the song is, or where it
/// would begin.
pub fn tempoHere(s: *const Session) usize {
    return tempoAt(s, place(s));
}
/// The song's own tempo, including the part of a ramp before this tick.
pub fn bpmAt(s: *const Session, tick: i64) f64 {
    return s.engine.course().at(@floatFromInt(tick));
}
/// How fast the song goes where a clip begins. In the grid, that is wherever the song is.
pub fn speedOf(s: *const Session, id: u32) f64 {
    const r = find(s, id) orelse return s.engine.speed();
    return if (s.engine.measured.load(.monotonic) != 0) s.engine.speed() else bpmAt(s, at(s, r).at);
}
/// The slowest that it goes as long as this clip lies there.
pub fn slowestOf(s: *const Session, id: u32) f64 {
    const r = find(s, id) orelse return s.engine.speed();
    var bpm = speedOf(s, id);
    if (s.engine.measured.load(.monotonic) != 0) return bpm;
    const part = at(s, r);
    for (s.time.tempos.items, 1..) |*x, n| {
        if (x.at <= part.at) continue;
        if (x.at < part.end()) {
            bpm = @min(bpm, tempoOf(s, n));
        } else {
            if (x.ramp) bpm = @min(bpm, bpmAt(s, part.end()));
            break;
        }
    }
    return bpm;
}
/// In beats per minute.
pub fn tempoOf(s: *const Session, n: usize) f64 {
    return Tempo.clean(if (n == 0) s.engine.tempo.load(.monotonic) else s.time.tempos.items[n - 1].bpm);
}
pub fn tempered(bpm: f64) f32 {
    return @floatCast(@round(std.math.clamp(bpm, Session.slowest, Session.fastest) * 100) / 100);
}
/// The header, Tap and control surfaces act on the current clock. Edits
/// to timeline points always stay in the arrangement.
pub fn performTempo(s: *Session, n: usize, bpm: f64) void {
    if (s.engine.synq.on()) return s.engine.synq.tempo(tempered(bpm));
    if (!s.engine.follow.load(.acquire)) setTempo(s, n, bpm);
}
pub fn setTempo(s: *Session, n: usize, bpm: f64) void {
    if (n > s.time.tempos.items.len) return;
    if (n == 0) return s.engine.tempo.store(tempered(bpm), .monotonic);
    s.time.tempos.items[n - 1].bpm = tempered(bpm);
    tell(s);
}
/// Point zero sets the initial BPM. Other points own the segment into them.
pub fn setRamp(s: *Session, n: usize, ramp: bool) void {
    if (n == 0 or n > s.time.tempos.items.len) return;
    const point = &s.time.tempos.items[n - 1];
    if (point.ramp == ramp) return;
    point.ramp = ramp;
    tell(s);
}
/// Another tempo from this place on. If there is one already, it gets this one. Tells
/// which it is.
pub fn addTempo(s: *Session, where: i64, bpm: f64) !usize {
    const tick = @min(where, longest);
    const n = tempoAt(s, tick);
    const all = &s.time.tempos;
    if (tick <= 0 or n > 0 and all.items[n - 1].at == tick) {
        setTempo(s, n, bpm);
        return n;
    }
    if (all.items.len == Tempo.most) return error.TooManyTempos;
    // Splitting a ramp preserves the shape on both sides of the new point.
    const ramp = n < all.items.len and all.items[n].ramp;
    try all.insert(s.engine.alloc, n, .{ .at = tick, .bpm = tempered(bpm), .ramp = ramp });
    tell(s);
    return n + 1;
}
/// From there on the song goes at the tempo from before. The one that it begins with
/// stays.
pub fn dropTempo(s: *Session, n: usize) void {
    if (n == 0 or n > s.time.tempos.items.len) return;
    _ = s.time.tempos.orderedRemove(n - 1);
    tell(s);
}
/// It begins elsewhere, but not before or behind its neighbors.
pub fn moveTempo(s: *Session, n: usize, tick: i64) void {
    const all = s.time.tempos.items;
    if (n == 0 or n > all.len) return;
    const lo = (if (n > 1) all[n - 2].at else 0) + shortest;
    const hi = if (n < all.len) all[n].at - shortest else longest;
    if (lo > hi) return;
    all[n - 1].at = std.math.clamp(tick, lo, hi);
    tell(s);
}
/// What it is called. Those without a name have a number.
pub fn markName(s: *const Session, i: usize, buf: *[8]u8) []const u8 {
    const m = &s.time.marks.items[i];
    return if (m.name.len > 0) m.name.text() else std.fmt.bufPrint(buf, "{d}", .{i + 1}) catch "";
}
/// The next one after a place, or the one before it.
pub fn nextMark(s: *const Session, tick: i64, by: i32) ?usize {
    var best: ?usize = null;
    for (s.time.marks.items, 0..) |*m, i| {
        if (by > 0 and m.at > tick) return i;
        if (by < 0 and m.at < tick) best = i;
    }
    return best;
}

/// Publish a bounded, immutable copy. Disabled tracks keep their edits.
pub fn publishLanes(s: *Session) void {
    var playing = s.time.lanes;
    var i = playing.firstKnob();
    while (playing.from(i)) |curve| {
        const k = playing.knobOf(curve[0].wheel);
        if (s.patch.find(k.id)) |m| {
            const enabled = if (s.homeOf(m)) |j| s.strips.items[j].mode != .off else true;
            if (enabled and m.moves(k.index)) {
                i += curve.len;
                continue;
            }
        }
        _ = playing.put(curve[0].wheel, &.{});
    }
    s.engine.lanes.publish(&playing);
}
