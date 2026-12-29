//! Tracks that belong together. One of them leads, and the others stand right
//! behind it and go through it. A group leads, which has no clips of its own, or
//! a track that was there before the others, such as one that Watershed has taken
//! apart. There are no groups inside of groups. Tracks are numbers here, in the
//! order of the grid.
const std = @import("std");
const Session = @import("session.zig");
const Chain = @import("chain.zig");
const Outlets = @import("outlets.zig");
const Patch = @import("../rack/patch.zig");
const Module = @import("../rack/module.zig");
const bit = Chain.bit;
const Bits = Chain.Bits;

/// Who leads a track, if somebody does.
pub fn over(s: *const Session, i: usize) ?usize {
    return indexOf(s, s.strips.items[i].leader);
}
fn indexOf(s: *const Session, id: u32) ?usize {
    if (id == 0) return null;
    return for (s.strips.items, 0..) |*x, i| {
        if (x.module.id == id) break i;
    } else null;
}
/// Where those end that a track takes along: behind the last one that it leads, or
/// else right behind itself.
pub fn end(s: *const Session, i: usize) usize {
    const id = s.strips.items[i].module.id;
    var k = i + 1;
    while (k < s.strips.items.len and s.strips.items[k].leader == id) k += 1;
    return k;
}
/// It is a group, or a track that leads others.
pub fn holds(s: *const Session, i: usize) bool {
    return s.strips.items[i].group or end(s, i) > i + 1;
}
/// Only the one that leads them shows.
pub fn folded(s: *const Session, i: usize) bool {
    return s.strips.items[i].folded and holds(s, i);
}
/// The one that shows in the place of a track: itself, or the one that leads it if
/// that is folded.
pub fn shown(s: *const Session, i: usize) usize {
    const me = awake(s, i);
    const k = over(s, me) orelse return me;
    return if (s.strips.items[k].folded) k else me;
}
/// The track that stands for one that is frozen, or itself.
pub fn awake(s: *const Session, i: usize) usize {
    return indexOf(s, s.strips.items[i].under) orelse i;
}
/// The frozen one that a track stands for, if it does.
pub fn below(s: *const Session, i: usize) ?usize {
    const id = s.strips.items[i].module.id;
    return for (s.strips.items, 0..) |*x, k| {
        if (x.under == id) break k;
    } else null;
}
pub fn hidden(s: *const Session, i: usize) bool {
    return shown(s, i) != i;
}
/// So many steps to the right, or to the left, over all that is hidden, but no further
/// than there is anything.
pub fn beside(s: *const Session, i: usize, by: i64) usize {
    var at = i;
    var k: i64 = @intCast(i);
    var left = @abs(by);
    while (left > 0) {
        k += std.math.sign(by);
        if (k < 0 or k >= s.strips.items.len) break;
        if (hidden(s, @intCast(k))) continue;
        at = @intCast(k);
        left -= 1;
    }
    return at;
}
/// How many there are. Behind them stand those that are frozen, which nobody sees, and
/// then the returns.
pub fn tracks(s: *const Session) usize {
    var n: usize = 0;
    for (s.strips.items) |*x| n += @intFromBool(x.sort() != .back and x.under == 0);
    return n;
}
/// The tracks of a group and the one that leads them, one bit for each.
fn family(s: *const Session, i: usize) Bits {
    return bit(end(s, i)) - bit(i);
}

/// Shows the tracks of a group, or only the one that leads them.
pub fn fold(s: *Session, i: usize, on: bool) void {
    if (!holds(s, i)) return;
    s.strips.items[i].folded = on;
    emerge(s);
}
/// Whoever stands on a track that hides goes to the one that leads it.
pub fn emerge(s: *Session) void {
    if (hidden(s, s.open.strip)) s.pick(shown(s, s.open.strip));
}
/// Launches the clips of a scene on a track and on all that it leads. Those without
/// one fall silent.
pub fn launch(s: *Session, spot: Session.Spot) void {
    for (spot.strip..end(s, spot.strip)) |i| s.launch(.{ .strip = i, .scene = spot.scene });
}
pub fn stop(s: *Session, i: usize) void {
    for (i..end(s, i)) |k| s.stop(k);
}
/// The timeline has all of them again.
pub fn back(s: *Session, i: usize) void {
    for (i..end(s, i)) |k| if (s.astray(k)) s.back(k);
}
pub fn astray(s: *const Session, i: usize) bool {
    return for (i..end(s, i)) |k| {
        if (s.astray(k)) break true;
    } else false;
}

/// What the tracks of a group have on the timeline, in pieces that can be moved without
/// cutting a clip. Asked again and again, it tells where each of them begins and ends.
pub const Pieces = struct {
    s: *const Session,
    first: usize,
    last: usize,
    next: [Session.max_strips]usize = @splat(0),

    pub fn of(s: *const Session, i: usize) Pieces {
        return .{ .s = s, .first = i, .last = end(s, i) };
    }
    pub fn step(p: *Pieces) ?[2]i64 {
        const all = p.s.strips.items[p.first..p.last];
        var from: i64 = std.math.maxInt(i64);
        for (all, p.next[0..all.len]) |*x, k| if (k < x.line.items.len) {
            from = @min(from, x.line.items[k].at);
        };
        if (from == std.math.maxInt(i64)) return null;
        var to = from + 1;
        var more = true;
        while (more) {
            more = false;
            for (all, p.next[0..all.len]) |*x, *k| while (k.* < x.line.items.len and x.line.items[k.*].at < to) : (k.* += 1) {
                to = @max(to, x.line.items[k.*].end());
                more = true;
            };
        }
        return .{ from, to };
    }
};

/// Where a cable from the channel of a track leads, if it gives all of its sound to
/// another one or to the master: to the first effect there, or to one behind it.
/// Whatever else somebody has wired in the rack is no such way.
fn way(s: *const Session, c: Patch.Cable) ?usize {
    if (c.output != 0 or c.input != 0) return null;
    var room: [Chain.longest]u32 = undefined;
    return for (0..s.strips.items.len + 1) |k| {
        if (c.to == s.goal(k).id or std.mem.findScalar(u32, s.chain(k, &room), c.to) != null) break k;
    } else null;
}
/// Returns null for no route, or whether every removed route was muted.
fn cut(s: *Session, i: usize, from: Bits) !?bool {
    const me = s.strips.items[i].channel;
    var gone: std.ArrayList(Patch.Cable) = .empty;
    defer gone.deinit(s.engine.alloc);
    for (s.patch.cables.items) |c| if (c.from == me.id) if (way(s, c)) |k| {
        if (from & bit(k) != 0) try gone.append(s.engine.alloc, c);
    };
    if (gone.items.len == 0) return null;
    var muted = true;
    for (gone.items) |c| {
        muted = muted and c.muted;
        s.patch.disconnect(c);
    }
    return muted;
}
fn join(s: *Session, from: *const Module, to: *const Module, input: u8, muted: bool) !void {
    try Chain.reroute(s, .{ .from = from.id, .output = 0, .to = to.id, .input = input, .muted = muted });
}
/// The track goes through another one instead of where it went. What it gives to
/// those that belong there as well, one bit for each, it gives them from now on. A
/// track that nobody hears stays like that.
fn enter(s: *Session, i: usize, to: usize, inside: Bits) !void {
    if (s.path(to) & bit(i) != 0) return error.GoesRound;
    const master = bit(s.strips.items.len);
    const all = master | (master - 1);
    if (try cut(s, i, all & ~inside)) |muted| try join(s, s.strips.items[i].channel, s.head(to), 0, muted);
}
/// The track goes where the one goes that it went through.
fn leave(s: *Session, i: usize, from: usize) !void {
    const me = s.strips.items[i].channel;
    const muted = try cut(s, i, bit(from)) orelse return;
    const all = try s.engine.alloc.dupe(Patch.Cable, s.patch.cables.items);
    defer s.engine.alloc.free(all);
    for (all) |c| if (c.from == s.strips.items[from].channel.id and c.output == 0) {
        const to = s.patch.find(c.to).?;
        if (to != me and Chain.carries(to, c.input)) try join(s, me, try Outlets.like(s, i, to), c.input, muted or c.muted);
    };
}

/// A new group over some tracks, one bit for each. They come together where the
/// first of them is, and go through it from now on. It goes where all of them went,
/// if that was the same place. Tells where the group is.
pub fn gather(s: *Session, which: Bits) !usize {
    const many = s.strips.items.len;
    if (which == 0 or which >> @intCast(tracks(s)) != 0) return error.NoGroup;
    for (0..many) |i| if (which & bit(i) != 0 and (holds(s, i) or s.strips.items[i].leader != 0)) return error.Nested;
    const goal = try common(s, which);
    const g = try s.addTrack(.group);
    errdefer s.removeStrip(g) catch {};
    const x = &s.strips.items[g];
    {
        const old = try s.engine.alloc.dupe(Patch.Cable, s.patch.cables.items);
        defer s.engine.alloc.free(old);
        errdefer Chain.restore(s, old);
        for (0..many) |i| if (which & bit(i) != 0) try enter(s, i, g, which | bit(g));
        if (goal) |m| {
            _ = try cut(s, g, bit(s.strips.items.len));
            const to = for (s.strips.items, 0..) |*y, k| {
                if (y.module == m) break k;
            } else unreachable;
            try join(s, x.channel, s.head(to), 0, false);
        }
        try s.engine.publish(&s.patch);
    }
    // Nothing can fail from here on.
    var all: [Session.max_strips]Session.Strip = undefined;
    const first = @ctz(which);
    var n: usize = 0;
    for (s.strips.items[0..first]) |y| add(&all, &n, y);
    add(&all, &n, x.*);
    for (s.strips.items[0..g], 0..) |y, i| if (which & bit(i) != 0) {
        add(&all, &n, y);
        all[n - 1].leader = x.module.id;
    };
    for (s.strips.items[first..], first..) |y, i| if (i != g and which & bit(i) == 0) add(&all, &n, y);
    @memcpy(s.strips.items, all[0..n]);
    s.open.strip = first;
    s.balance();
    return first;
}
fn add(all: *[Session.max_strips]Session.Strip, n: *usize, x: Session.Strip) void {
    all[n.*] = x;
    n.* += 1;
}
/// The one other track that all of these lead to, or null if that is the master or
/// not the same for all.
fn common(s: *const Session, which: Bits) !?*const Module {
    var to: Bits = 0;
    for (s.patch.cables.items) |c| for (s.strips.items, 0..) |*x, i| {
        if (which & bit(i) != 0 and c.from == x.channel.id) if (way(s, c)) |k| {
            to |= bit(k);
        };
    };
    to &= ~which;
    if (@popCount(to) != 1 or @ctz(to) == s.strips.items.len) return null;
    return s.strips.items[@ctz(to)].module;
}
/// Takes a group away. Its tracks stay, and go where it went. If a track leads
/// them, it stays as well.
pub fn dissolve(s: *Session, i: usize) !void {
    if (!holds(s, i)) return;
    if (s.strips.items[i].group) return s.erase(i);
    const old = try s.engine.alloc.dupe(Patch.Cable, s.patch.cables.items);
    defer s.engine.alloc.free(old);
    {
        errdefer Chain.restore(s, old);
        for (i + 1..end(s, i)) |k| try leave(s, k, i);
        try s.engine.publish(&s.patch);
    }
    disband(s, i);
    s.balance();
}
/// Those that a track has led belong to nobody any more.
pub fn disband(s: *Session, i: usize) void {
    const last = end(s, i);
    for (s.strips.items[i + 1 .. last]) |*x| x.leader = 0;
    s.strips.items[i].folded = false;
}

/// A place among the tracks: before the one with this number, and among those that
/// this module leads, or in no group.
pub const Gap = struct { before: usize, into: u32 = 0 };
/// Whether a track may go there. One that leads others takes them along. It cannot
/// belong to another one, and nobody comes between those of a group without
/// belonging to it. Returns stay behind the tracks.
pub fn fits(s: *const Session, from: usize, to: Gap) bool {
    const x = &s.strips.items[from];
    const n = tracks(s);
    // Frozen ones stay where they are, below what stands for them.
    if (x.under != 0) return false;
    if (x.sort() == .back) return to.into == 0 and to.before >= n and to.before <= s.strips.items.len;
    if (to.before > n) return false;
    if (to.into != 0) {
        const k = indexOf(s, to.into) orelse return false;
        return k != from and s.strips.items[k].sort() != .back and s.strips.items[k].leader == 0 and !holds(s, from) and to.before > k and to.before <= end(s, k);
    }
    if (to.before == n) return true;
    const next = s.strips.items[to.before].leader;
    return next == 0 or next == x.module.id;
}
/// Where a track goes that somebody lets go of over another one, and `share` of the way
/// through that. Between the tracks of a group is a place in that group, also right
/// behind the one that leads them, and in the middle of a folded one is its last place.
/// Whoever leads others goes past the whole of it.
pub fn gap(s: *const Session, from: usize, i: usize, share: f32) Gap {
    const lead = over(s, i) orelse i;
    if (!holds(s, lead)) return .{ .before = side(s, from, i, i + 1, share) };
    const last = end(s, lead);
    const into = s.strips.items[lead].module.id;
    if (holds(s, from)) {
        if (from == lead) return .{ .before = from };
        const long: f32 = if (folded(s, lead)) 1 else @floatFromInt(last - lead);
        return .{ .before = side(s, from, lead, last, (@as(f32, @floatFromInt(i - lead)) + share) / long) };
    }
    if (folded(s, lead)) {
        if (@abs(share - 0.5) < 0.2) return .{ .before = last, .into = into };
        return .{ .before = if (share < 0.5) lead else last };
    }
    if (i == lead) return if (share < 0.5) .{ .before = i } else .{ .before = i + 1, .into = into };
    return .{ .before = side(s, from, i, i + 1, share), .into = into };
}
/// Before the tracks from `first` up to `last`, or behind them. Whoever stands right
/// beside them goes to their other side, for on this one it is already.
fn side(s: *const Session, from: usize, first: usize, last: usize, share: f32) usize {
    if (s.strips.items[from].leader == s.strips.items[first].leader) {
        if (end(s, from) == first) return last;
        if (from == last) return first;
    }
    return if (share < 0.5) first else last;
}
/// Puts a track there. If it comes to another group or leaves its own, it goes
/// another way as well. Tells where it is then.
pub fn move(s: *Session, from: usize, where: Gap) !usize {
    if (!fits(s, from, where)) return error.Nested;
    var to = where;
    // Behind the last track is the first place of the returns, after all that sleeps.
    if (s.strips.items[from].sort() == .back) {
        while (to.before < s.strips.items.len and s.strips.items[to.before].under != 0) to.before += 1;
    }
    const last = end(s, from);
    const was = s.strips.items[from].leader;
    if (was != to.into) {
        const old = try s.engine.alloc.dupe(Patch.Cable, s.patch.cables.items);
        defer s.engine.alloc.free(old);
        errdefer Chain.restore(s, old);
        if (indexOf(s, was)) |k| try leave(s, from, k);
        if (indexOf(s, to.into)) |k| try enter(s, from, k, family(s, k));
        try s.engine.publish(&s.patch);
        s.strips.items[from].leader = to.into;
    }
    const open = s.strip().module;
    const long = last - from;
    const at = if (to.before < from) to.before else if (to.before > last) to.before - long else from;
    if (at < from) std.mem.rotate(Session.Strip, s.strips.items[at..last], from - at);
    if (at > from) std.mem.rotate(Session.Strip, s.strips.items[from..to.before], long);
    for (s.strips.items, 0..) |*x, i| if (x.module == open) {
        s.open.strip = i;
    };
    if (was != to.into) s.balance();
    emerge(s);
    return at;
}
/// Lets go of what cannot be. A project may come from somewhere else.
pub fn mend(s: *Session) void {
    var leader: u32 = 0;
    for (s.strips.items, 0..) |*x, i| {
        if (x.under != 0) {
            // One audio track stands for one frozen track, and that one is behind all
            // that show.
            const k = indexOf(s, x.under) orelse i;
            const y = &s.strips.items[k];
            const early = for (s.strips.items[i + 1 ..]) |*z| {
                if (z.sort() != .back and z.under == 0) break true;
            } else false;
            if (early or k == i or y.sort() != .audio or y.under != 0 or !x.sort().plays() or below(s, k) != i) x.under = 0 else x.leader = 0;
        }
        if (x.leader != 0 and (x.leader != leader or !x.sort().plays())) x.leader = 0;
        if (x.leader == 0) leader = if (x.sort() == .back) 0 else x.module.id;
    }
}
