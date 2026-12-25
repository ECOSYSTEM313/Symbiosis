//! Puts on the timeline what is played in the grid. While WRITE is on, every track
//! writes down which clip plays and where. This makes blocks of that, which are in
//! front of everything else on the timeline, and puts all of them there at once when
//! the performance is over. Main thread only.
const std = @import("std");
const Session = @import("session.zig");
const Timeline = @import("timeline.zig");
const Recorder = @import("recorder.zig");
const Track = @import("../rack/track.zig");
const Diary = @import("../rack/diary.zig");
const Block = Timeline.Block;
const Leaf = Timeline.Leaf;
const Line = Timeline.Line;
const Chronicle = @This();

/// Waits for the song to begin, writes, or waits for what the tracks have still to
/// say.
pub const State = enum { off, waits, writes, ends };
/// What one track has played.
const Page = struct {
    /// The track, by its module.
    module: u32,
    /// Silence is a block as well.
    line: Line = .empty,
    /// What plays now, and until when it has as far as anybody knows.
    now: ?struct { block: Block, clip: u32 } = null,
    /// What it has said since somebody listened last.
    said: std.ArrayList(Diary.Entry) = .empty,
    fn deinit(p: *Page, alloc: std.mem.Allocator) void {
        if (p.now) |*x| x.block.leaf.release();
        Timeline.free(alloc, &p.line);
        p.said.deinit(alloc);
    }
};
/// The newest copy of a clip. One that is still being recorded is owed: something
/// else stands in its place until it is there.
const Known = struct { clip: u32, leaf: *Leaf, owed: bool };
/// So often somebody listens before the tracks have to be done.
const patience = 60;

state: State = .off,
pages: std.ArrayList(Page) = .empty,
known: std.ArrayList(Known) = .empty,
/// Silence.
hush: ?*Leaf = null,
left: usize = 0,
/// Something has come to the timeline, until somebody has said so.
news: bool = false,

pub fn deinit(c: *Chronicle, alloc: std.mem.Allocator) void {
    c.clear(alloc);
    c.pages.deinit(alloc);
    c.known.deinit(alloc);
}
fn clear(c: *Chronicle, alloc: std.mem.Allocator) void {
    for (c.pages.items) |*p| p.deinit(alloc);
    c.pages.clearRetainingCapacity();
    for (c.known.items) |k| k.leaf.release();
    c.known.clearRetainingCapacity();
    if (c.hush) |l| l.release();
    c.hush = null;
}
/// WRITE: from now on, or from when the song begins. Pressed again, that is over, and
/// the song goes on.
pub fn toggle(s: *Session) void {
    const c = &s.chronicle;
    switch (c.state) {
        .off => {
            // Whatever somebody has said too late.
            for (s.strips.items) |*x| switch (x.module.state) {
                inline .track, .tape => |t| while (t.diary.ring.pop()) |_| {},
                else => {},
            };
            c.state = .waits;
            s.engine.writing.store(true, .release);
        },
        .waits => {
            c.state = .off;
            s.engine.writing.store(false, .release);
        },
        .writes => c.end(s),
        .ends => {},
    }
}
fn end(c: *Chronicle, s: *Session) void {
    s.engine.writing.store(false, .release);
    c.state = .ends;
    c.left = patience;
}
fn pageOf(c: *const Chronicle, s: *const Session, i: usize) ?*Page {
    const id = s.strips.items[i].module.id;
    for (c.pages.items) |*p| if (p.module == id) return p;
    return null;
}
/// Whether a track has played anything that is not on the timeline yet.
pub fn has(c: *const Chronicle, s: *const Session, i: usize) bool {
    const p = c.pageOf(s, i) orelse return false;
    return for (p.line.items) |*b| {
        if (c.sounds(b.leaf)) break true;
    } else false;
}
/// What this stands for is there already, and is no silence.
pub fn sounds(c: *const Chronicle, leaf: *const Leaf) bool {
    return leaf != c.hush and !c.owes(leaf);
}
pub fn owes(c: *const Chronicle, leaf: *const Leaf) bool {
    for (c.known.items) |k| if (k.leaf == leaf) return k.owed;
    return false;
}
/// What a track has on the timeline, with what it has played so far in front of it.
/// Whoever wants to keep that gives the session, and all blocks get numbers of their
/// own. The caller frees the line.
pub fn over(c: *const Chronicle, s: *const Session, i: usize, keeps: ?*Session) !Line {
    const alloc = s.engine.alloc;
    var line = try Timeline.copied(alloc, s.strips.items[i].line.items);
    errdefer Timeline.free(alloc, &line);
    const p = c.pageOf(s, i) orelse return line;
    for (p.line.items) |b| {
        if (!c.sounds(b.leaf)) {
            try Timeline.wipe(alloc, &line, b.at, b.end(), keeps);
            continue;
        }
        const leaf = b.leaf.hold();
        errdefer leaf.release();
        try Timeline.lay(alloc, &line, b, keeps);
    }
    return line;
}
/// What a track would have on the timeline if the performance were over here, for a
/// file. The caller frees the line.
pub fn kept(c: *const Chronicle, s: *const Session, i: usize, here: i64) !Line {
    const alloc = s.engine.alloc;
    var line = try c.over(s, i, null);
    errdefer Timeline.free(alloc, &line);
    const p = c.pageOf(s, i) orelse return line;
    const now = p.now orelse return line;
    var b = c.within(s, &now.block, here) orelse return line;
    try Timeline.wipe(alloc, &line, b.at, b.end(), null);
    if (!c.sounds(b.leaf)) return line;
    const x = s.clipBy(now.clip);
    const leaf = if (x == null or x.?.recording() or Timeline.same(&b.leaf.slot, x.?)) b.leaf.hold() else try Leaf.create(alloc, x.?);
    errdefer leaf.release();
    b.leaf = leaf;
    // What plays once is silent after that.
    if (!Timeline.goesRound(&leaf.slot)) b.long = @min(b.long, leaf.slot.length() - b.from);
    if (b.long < Timeline.shortest) leaf.release() else try Timeline.lay(alloc, &line, b, null);
    return line;
}
/// For the picture: what a track has played, and what it plays right now up to where
/// the song is.
pub fn played(c: *const Chronicle, s: *const Session, i: usize) []const Block {
    return if (c.pageOf(s, i)) |p| p.line.items else &.{};
}
pub fn playing(c: *const Chronicle, s: *const Session, i: usize) ?Block {
    const p = c.pageOf(s, i) orelse return null;
    const x = &(p.now orelse return null).block;
    const here = Timeline.place(s);
    return if (here - x.at < Timeline.shortest) null else c.within(s, x, here);
}
/// So much of a block counts, if it goes as far as this.
fn within(_: *const Chronicle, s: *const Session, b: *const Block, until: i64) ?Block {
    var x = b.*;
    var to = @min(until, Timeline.longest);
    if (s.time.punch) {
        x.at = @max(x.at, s.time.loop.from);
        to = @min(to, s.time.loop.to);
    }
    x.from += x.at - b.at;
    x.long = to - x.at;
    return if (x.long < Timeline.shortest) null else x;
}

/// Comes before what was recorded is filed: the end of a clip only counts once all of
/// its notes are there.
pub fn listen(s: *Session) void {
    const c = &s.chronicle;
    if (c.state == .off) return;
    const alloc = s.engine.alloc;
    for (s.strips.items, 0..) |*x, i| switch (x.module.state) {
        inline .track, .tape => |t| while (!t.diary.ring.empty()) {
            const p = c.pageOf(s, i) orelse blk: {
                c.pages.append(alloc, .{ .module = x.module.id }) catch break;
                break :blk &c.pages.items[c.pages.items.len - 1];
            };
            p.said.ensureUnusedCapacity(alloc, 1) catch break;
            p.said.appendAssumeCapacity(t.diary.ring.pop() orelse break);
        },
        else => {},
    };
}
/// Goes along with playback. True if something has come to the timeline.
pub fn follow(s: *Session) bool {
    const c = &s.chronicle;
    if (c.state == .off) return false;
    if (c.state == .waits and s.engine.where() != null) c.state = .writes;
    if (c.state == .writes and !s.engine.playing.load(.monotonic)) c.end(s);
    // Without memory it tries again.
    for (0..s.strips.items.len) |i| c.read(s, i) catch return false;
    c.pay(s) catch return false;
    if (c.state != .ends) return false;
    c.left -|= 1;
    for (0..s.strips.items.len) |i| if (c.pageOf(s, i)) |p| if (p.now != null and c.left > 0) return false;
    // Whoever records something still has all the time in the world.
    for (c.known.items) |k| if (k.owed) return false;
    return c.merge(s);
}
/// Nobody says any more what plays, so that goes as far as the song has come.
fn close(c: *Chronicle, s: *Session) !void {
    const here = Timeline.place(s);
    for (0..s.strips.items.len) |i| {
        const p = c.pageOf(s, i) orelse continue;
        const x = &(p.now orelse continue);
        try c.stop(s, p, &x.block, x.clip, here);
        x.block.leaf.release();
        p.now = null;
    }
}
/// Makes blocks of what a track has said.
fn read(c: *Chronicle, s: *Session, i: usize) !void {
    const p = c.pageOf(s, i) orelse return;
    if (p.said.items.len == 0) return;
    var n: usize = 0;
    defer {
        p.said.replaceRangeAssumeCapacity(0, n, &.{});
        Timeline.settle(s, i);
    }
    for (p.said.items) |*e| {
        if (p.now) |*x| {
            try c.stop(s, p, &x.block, x.clip, e.until);
            x.block.leaf.release();
            p.now = null;
        }
        if (e.clip) |clip| p.now = .{ .block = .{ .id = Timeline.number(s), .at = @max(0, e.at), .long = 0, .from = @max(0, e.from), .leaf = try c.leafOf(s, clip) }, .clip = clip };
        n += 1;
    }
}
/// What has played until here goes to the page, with what is in its clip by now.
fn stop(c: *Chronicle, s: *Session, p: *Page, was: *const Block, clip: u32, until: i64) !void {
    var b = c.within(s, was, until) orelse return;
    b.leaf = try c.leafOf(s, clip);
    defer b.leaf.release();
    const all = b.long;
    // What plays once is silent after that.
    if (c.sounds(b.leaf) and !Timeline.goesRound(&b.leaf.slot)) b.long = @min(b.long, b.leaf.slot.length() - b.from);
    if (b.long < Timeline.shortest) b.long = 0;
    if (b.long > 0) try c.lay(s, p, b);
    if (all - b.long < Timeline.shortest) return;
    const rest = Block{ .id = 0, .at = b.at + b.long, .long = all - b.long, .leaf = try c.silence(s) };
    try c.lay(s, p, rest);
}
fn lay(_: *Chronicle, s: *Session, p: *Page, b: Block) !void {
    const leaf = b.leaf.hold();
    errdefer leaf.release();
    try Timeline.lay(s.engine.alloc, &p.line, b, s);
}
fn silence(c: *Chronicle, s: *Session) !*Leaf {
    if (c.hush == null) c.hush = try stand(s);
    return c.hush.?;
}
/// Stands for something that is not there.
fn stand(s: *Session) !*Leaf {
    const x = try s.engine.alloc.create(Session.Slot);
    defer s.engine.alloc.destroy(x);
    x.* = .{ .body = .{ .notes = .{ .clip = Track.nothing, .style = .techno, .seed = 0 } } };
    return .create(s.engine.alloc, x);
}
/// What is in a clip of the grid now, for whoever lets go of it. If somebody has
/// deleted it, that is what was in it before.
fn leafOf(c: *Chronicle, s: *Session, clip: u32) !*Leaf {
    if (clip == Track.nothing.id) return (try c.silence(s)).hold();
    const old: ?*Known = for (c.known.items) |*k| {
        if (k.clip == clip) break k;
    } else null;
    const now = s.clipBy(clip) orelse return if (old) |k| k.leaf.hold() else (try c.silence(s)).hold();
    const owed = now.recording() or Recorder.runOf(s, clip) != null;
    if (old) |k| if (owed and k.owed or !owed and !k.owed and Timeline.same(&k.leaf.slot, now)) return k.leaf.hold();
    if (old == null) try c.known.ensureUnusedCapacity(s.engine.alloc, 1);
    const new = if (owed) try stand(s) else try Leaf.create(s.engine.alloc, now);
    if (old) |k| {
        // What was owed gets its due.
        if (k.owed) c.swap(k.leaf, new);
        k.leaf.release();
        k.leaf = new;
        k.owed = owed;
    } else c.known.appendAssumeCapacity(.{ .clip = clip, .leaf = new, .owed = owed });
    return new.hold();
}
fn swap(c: *Chronicle, old: *Leaf, new: *Leaf) void {
    for (c.pages.items) |*p| {
        for (p.line.items) |*b| replace(b, old, new);
        if (p.now) |*x| replace(&x.block, old, new);
    }
}
fn replace(b: *Block, old: *Leaf, new: *Leaf) void {
    if (b.leaf != old) return;
    b.leaf = new.hold();
    old.release();
}
/// Recordings that are over by now.
fn pay(c: *Chronicle, s: *Session) !void {
    for (0..c.known.items.len) |i| {
        const k = &c.known.items[i];
        if (!k.owed) continue;
        // Nothing has come of it.
        if (s.clipBy(k.clip) == null) {
            const nothing = try c.silence(s);
            c.swap(k.leaf, nothing);
            k.leaf.release();
            k.* = .{ .clip = k.clip, .leaf = nothing.hold(), .owed = false };
        } else (try c.leafOf(s, k.clip)).release();
        if (!c.known.items[i].owed) for (0..s.strips.items.len) |n| if (c.pageOf(s, n) != null) Timeline.settle(s, n);
    }
}
/// The performance is a part of the timeline from now on. That is one thing to take
/// back. False without memory: then it tries again.
fn merge(c: *Chronicle, s: *Session) bool {
    const alloc = s.engine.alloc;
    c.close(s) catch return false;
    if (!s.hands.writing()) s.history.mark(s) catch return false;
    var lines: [Session.max_strips]?Line = @splat(null);
    defer for (&lines) |*l| if (l.*) |*x| Timeline.free(alloc, x);
    var any = false;
    for (0..s.strips.items.len) |i| if (c.pageOf(s, i)) |p| if (p.line.items.len > 0) {
        lines[i] = c.over(s, i, s) catch return false;
        any = any or c.has(s, i);
    };
    // Where the song has stopped, everybody hears next what was played. As long as
    // it goes on, the grid does too.
    const over_now = !s.engine.playing.load(.monotonic);
    for (s.strips.items, 0..) |*x, i| if (lines[i]) |*l| {
        std.mem.swap(Line, l, &x.line);
        if (over_now) {
            x.launched = null;
            x.away = false;
        }
    };
    c.clear(alloc);
    c.state = .off;
    for (0..s.strips.items.len) |i| if (lines[i] != null) {
        Timeline.settle(s, i);
        s.lead(i);
    };
    Timeline.freshen(s);
    if (!s.hands.writing()) s.history.mark(s) catch {};
    c.news = any;
    return true;
}
/// The project is left. What was played until now counts.
pub fn settle(s: *Session) void {
    const c = &s.chronicle;
    if (c.state == .off) return;
    listen(s);
    s.engine.writing.store(false, .release);
    for (0..s.strips.items.len) |i| c.read(s, i) catch {};
    c.pay(s) catch {};
    if (c.merge(s)) return;
    c.clear(s.engine.alloc);
    c.state = .off;
}
/// Whether somebody writes on the timeline, or is about to.
pub fn on(c: *const Chronicle) bool {
    return c.state != .off;
}
