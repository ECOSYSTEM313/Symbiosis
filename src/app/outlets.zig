//! Tracks that go straight to an output of the audio interface instead of the master: to
//! a mixing desk, to headphones, or into another synth. Each of them has a module for
//! that, which comes and goes with it and shows in the rack.
const std = @import("std");
const Session = @import("session.zig");
const Chain = @import("chain.zig");
const Module = @import("../rack/module.zig");
const Patch = @import("../rack/patch.zig");

pub const Goal = union(enum) {
    /// To its group or the master, or wherever else a cable leads in the rack.
    inside,
    pair: u8,
    /// Nobody hears it.
    none,
    several,
};
fn outlet(s: *const Session, c: Patch.Cable, from: u32) ?*Module {
    if (c.from != from or c.output != 0 or c.input != 0) return null;
    const m = s.patch.find(c.to).?;
    return if (m.kind == .outward) m else null;
}
/// Where the sound of a track goes. The one behind the last is the master.
pub fn goal(s: *const Session, i: usize) Goal {
    const from = s.goal(i).id;
    var found: Goal = if (i == s.strips.items.len) .inside else .none;
    for (s.patch.cables.items) |c| if (!c.muted and c.from == from and c.output == 0) {
        const m = s.patch.find(c.to).?;
        if (!Chain.carries(m, c.input)) continue;
        const to: Goal = if (m.kind == .outward) .{ .pair = @intCast(m.get(0)) } else .inside;
        if (i == s.strips.items.len and to == .inside) continue;
        if (found != .none and !std.meta.eql(found, to)) return .several;
        found = to;
    };
    return found;
}
/// Nobody else goes that way, or listens there.
fn alone(cables: []const Patch.Cable, from: u32, id: u32) bool {
    return for (cables) |c| {
        if (c.to == id and c.from != from or c.from == id) break false;
    } else true;
}
/// What a track leads to that takes over the way of another one, whose module may go: the
/// same, or an outlet of its own to the same pair.
pub fn like(s: *Session, i: usize, m: *Module) !*Module {
    if (m.kind != .outward or s.stripOf(m.id) == null) return m;
    const id = s.strips.items[i].module.id;
    const row = for (s.places.items) |p| {
        if (p.id == m.id) break p.row;
    } else 0;
    const new = try s.put(.outward, row, id);
    for (m.about.params, 0..) |_, k| new.set(k, m.get(k));
    return new;
}
/// The track goes to this pair from now on, or back to its group or the master.
pub fn send(s: *Session, i: usize, to: ?u8) !void {
    const me = s.strips.items[i].channel;
    const old = try s.engine.alloc.dupe(Patch.Cable, s.patch.cables.items);
    defer s.engine.alloc.free(old);
    var have: ?*Module = null;
    var made: ?*Module = null;
    errdefer if (made) |m| s.drop(m.id);
    for (old) |c| if (outlet(s, c, me.id)) |m| if (have == null and s.stripOf(m.id) == i and alone(old, me.id, m.id)) {
        have = m;
    };
    if (to != null and have == null) {
        const row = for (s.places.items) |p| {
            if (p.id == me.id) break p.row;
        } else 0;
        made = try s.put(.outward, row, s.strips.items[i].module.id);
    }
    try s.patch.cables.ensureUnusedCapacity(s.patch.alloc, 1);
    // All that it gave its whole sound to. What records it goes on.
    for (old) |c| if (c.from == me.id and c.output == 0 and (Chain.carries(s.patch.find(c.to).?, c.input) or outlet(s, c, me.id) != null)) s.patch.disconnect(c);
    const m = have orelse made;
    if (to) |pair| {
        m.?.set(0, pair);
        s.patch.connect(me, 0, m.?, 0) catch unreachable;
    } else {
        const leader = Session.Groups.over(s, i) orelse s.strips.items.len;
        s.patch.connect(me, 0, s.head(leader), 0) catch unreachable;
        if (have) |x| s.drop(x.id);
    }
    made = null;
    try s.engine.publish(&s.patch);
}
