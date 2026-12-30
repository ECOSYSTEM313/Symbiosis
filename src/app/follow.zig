//! What comes after a clip of the grid, if it says so with THEN: after so many times
//! round, another clip of its track, or silence. The next one begins with a bar, as
//! if somebody had launched it, so WRITE has it on the timeline like any other.
//!
//! This runs where the clips are launched from, not where they are heard. It hands
//! the next clip over half a bar early. If the window stands still for longer than
//! that, the change comes one bar later.
const std = @import("std");
const Session = @import("session.zig");
const Track = @import("../rack/track.zig");

pub const Then = struct {
    /// What is done. Those that name a place go by the clips that stand in one piece
    /// with this one: an empty place above or below ends the piece.
    pub const Act = enum { again, stop, next, previous, first, last, any, other };
    pub const rounds = [_]u8{ 0, 1, 2, 3, 4, 8, 16 };
    pub const chances = [_]u8{ 0, 10, 25, 50, 75 };

    /// So many times round, and then. None: it goes on until somebody else does something.
    after: u8 = 0,
    first: Act = .next,
    /// Done instead of the first one, in so many of a hundred times.
    second: Act = .again,
    odds: u8 = 0,

    pub fn on(t: Then) bool {
        return t.after != 0;
    }
};
/// What a track has done about it.
pub const Mind = struct {
    id: u32 = 0,
    began: i64 = 0,
    /// How often the clip has come to its end since then.
    done: i64 = 0,
    /// Counts the choices since the song started, so that the dice fall the same way
    /// when the same is done again.
    turns: u32 = 0,
};

/// The place that an act points to, or none for silence.
pub fn aim(clips: []const ?*Session.Slot, from: usize, act: Then.Act, dice: u64) ?usize {
    var low = from;
    while (low > 0 and clips[low - 1] != null) low -= 1;
    var high = from;
    while (high + 1 < clips.len and clips[high + 1] != null) high += 1;
    const n = high - low + 1;
    return switch (act) {
        .again => from,
        .stop => null,
        .next => if (from == high) low else from + 1,
        .previous => if (from == low) high else from - 1,
        .first => low,
        .last => high,
        .any => low + @as(usize, @intCast(dice % n)),
        .other => if (n == 1) from else low + (from - low + 1 + @as(usize, @intCast(dice % (n - 1)))) % n,
    };
}

/// Called again and again. True if another clip was chosen.
pub fn tend(s: *Session) bool {
    if (s.engine.where() == null or !s.engine.playing.load(.monotonic)) {
        for (s.strips.items) |*x| x.mind = .{};
        return false;
    }
    var any = false;
    for (0..s.strips.items.len) |i| {
        const x = &s.strips.items[i];
        const scene = x.launched orelse continue;
        const slot = x.clips[scene] orelse continue;
        const then = slot.then;
        if (!then.on() or slot.recording()) continue;
        // Nothing while it still waits for its bar.
        const passed = s.passed(slot.id()) orelse continue;
        const total: f64 = @floatFromInt(slot.length() * then.after);
        const done: i64 = @intFromFloat(@floor((passed + Track.bar / 2) / total));
        if (done < 1) continue;
        const began = x.current()[1];
        if (x.mind.id == slot.id() and x.mind.began == began and x.mind.done >= done) continue;
        x.mind = .{ .id = slot.id(), .began = began, .done = done, .turns = x.mind.turns + 1 };
        const dice = std.hash.int(@as(u64, slot.id()) << 32 | x.mind.turns);
        const act = if (dice % 100 < then.odds) then.second else then.first;
        const to = aim(&x.clips, scene, act, dice >> 32) orelse {
            s.stop(i);
            any = true;
            continue;
        };
        if (to == scene) continue;
        s.launch(.{ .strip = i, .scene = to });
        any = true;
    }
    return any;
}
