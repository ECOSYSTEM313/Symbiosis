//! Puts notes on a MIDI track of their own, right behind the track of a sound clip, at
//! the same place of the grid or of the timeline. The clip stays as it is. Main thread.
const std = @import("std");
const Session = @import("session.zig");
const Groups = Session.Groups;
const Timeline = Session.Timeline;
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");

/// All of it is one thing to take back. `what` has the name of the new track, loads what
/// plays it, and writes the notes and the length of the clip. Gives the number of that.
pub fn lay(s: *Session, clip: u32, what: anytype) !u32 {
    const old = s.clipBy(clip) orelse return error.ClipGone;
    const name = old.name;
    const spot = s.spotOf(clip);
    const me = if (spot) |x| x.strip else (Timeline.find(s, clip) orelse return error.ClipGone).strip;
    try s.history.mark(s);
    const looks = .{ s.open, s.time.front, s.time.open };
    const source = s.strips.items[me].module;
    const added = try s.addTrack(.midi);
    const mine = s.strips.items[added].module;
    errdefer {
        s.removeStrip(indexOf(s, mine)) catch {};
        s.open = looks[0];
        s.time.front = looks[1];
        s.time.open = looks[2];
    }
    try what.equip(s, added);
    s.strips.items[added].name = .from(what.trackName());
    // It stands beside the other one, also in a group. One that leads others keeps
    // them together.
    const at = indexOf(s, source);
    const into = if (Groups.over(s, at)) |g| s.strips.items[g].module.id else 0;
    const i = Groups.move(s, added, .{ .before = Groups.end(s, at), .into = into }) catch |e| if (e == error.Nested) added else return e;
    const slot = try s.blankSlot(i);
    var kept = false;
    errdefer if (!kept) s.discard(slot);
    const c = &slot.body.notes.clip;
    c.silent = 0;
    slot.name = name;
    try what.write(c);
    var made = c.id;
    if (spot) |x| {
        const y = &s.strips.items[i];
        y.clips[x.scene] = slot;
        kept = true;
        // Who hears the sound hears the notes from the next bar on.
        if (s.strips.items[indexOf(s, source)].launched == x.scene and s.engine.where() != null) s.launch(.{ .strip = i, .scene = x.scene });
    } else {
        const leaf = try Timeline.Leaf.create(s.engine.alloc, slot);
        errdefer leaf.release();
        // Notes follow the timing of the take. Its fades belong to the audio alone.
        const audio = Timeline.at(s, Timeline.find(s, clip).?);
        const b = Timeline.Block{ .id = Timeline.number(s), .leaf = leaf, .at = audio.at, .long = audio.long, .from = audio.from };
        try Timeline.lay(s.engine.alloc, &s.strips.items[i].line, b, s);
        made = b.id;
        kept = true;
        s.discard(slot);
        Timeline.settle(s, i);
    }
    s.balance();
    // What somebody looks at stays open.
    if (spot) |x| s.show(.{ .strip = indexOf(s, source), .scene = x.scene }) else Timeline.show(s, clip) catch {};
    s.history.mark(s) catch {};
    return made;
}
fn indexOf(s: *const Session, m: *const Module) usize {
    return for (s.strips.items, 0..) |*x, i| {
        if (x.module == m) break i;
    } else unreachable;
}
