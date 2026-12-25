//! Writes down which clips of the grid a track plays, and where on the timeline,
//! so that a performance can be put there. The audio thread writes and the main
//! thread reads.
const std = @import("std");
const sig = @import("signal.zig");
const Ring = @import("ring.zig").Ring;
const Diary = @This();

/// Something else plays from here on.
pub const Entry = struct {
    /// Up to this tick of the timeline the one before was heard, if there was one.
    until: i64,
    /// Where this one goes on, and how many ticks that is after the clip began.
    at: i64 = 0,
    from: i64 = 0,
    /// The number of the clip, or 0 for silence. Null if nothing is written down
    /// any more, or if the track follows the timeline.
    clip: ?u32 = null,
};
ring: Ring(Entry, 256) = .{},
// Audio thread.
open: bool = false,
/// How far the timeline was as the last block ended.
last: i64 = 0,

/// Comes first in every block, with the clip of the grid that plays then, if one
/// does, and the tick of the song where it began.
pub fn look(d: *Diary, ctx: *const sig.Context, clip: ?u32, origin: i64) void {
    const writes = ctx.writes and ctx.playing and clip != null;
    if (!writes) return d.close();
    if (d.open and !ctx.leap and !ctx.jump) return;
    const here = floor(ctx.position);
    d.put(.{ .until = if (d.open) d.last else here - ctx.shift, .at = here - ctx.shift, .from = here - origin, .clip = clip });
}
/// Another clip takes over within the block, or silence. It begins here.
pub fn turn(d: *Diary, ctx: *const sig.Context, clip: u32, tick: i64) void {
    if (!ctx.writes) return;
    d.put(.{ .until = tick - ctx.shift, .at = tick - ctx.shift, .from = 0, .clip = clip });
}
/// The timeline has the track again, or nobody writes any more.
pub fn close(d: *Diary) void {
    if (!d.open) return;
    d.put(.{ .until = d.last });
    d.open = false;
}
/// Comes last in every block.
pub fn pass(d: *Diary, ctx: *const sig.Context) void {
    d.last = floor(ctx.position + @as(f64, @floatFromInt(ctx.frames)) * ctx.increment) - ctx.shift;
}
/// The main thread reads far more often than anything changes. If it does not for
/// minutes, the end of what it has missed is lost.
fn put(d: *Diary, e: Entry) void {
    _ = d.ring.push(e);
    d.open = e.clip != null;
}
fn floor(x: f64) i64 {
    return @intFromFloat(@floor(x + 0.000001));
}

test "a clip is written down from where it is heard, and once more where the timeline leaps" {
    var d = Diary{};
    var ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = true, .position = 0, .increment = 0.04, .frames = 64 };
    const Go = struct {
        fn on(x: *Diary, c: *sig.Context, clip: ?u32, origin: i64) void {
            x.look(c, clip, origin);
            x.pass(c);
            c.position += 64 * 0.04;
            c.jump = false;
            c.leap = false;
        }
    };
    // Nobody wants to know yet.
    for (0..100) |_| Go.on(&d, &ctx, 7, 0);
    try std.testing.expect(d.ring.empty());
    // From the middle of a clip on, and then another one after 1000 ticks.
    ctx.writes = true;
    for (0..10) |_| Go.on(&d, &ctx, 7, 0);
    d.look(&ctx, 7, 0);
    d.turn(&ctx, 8, 282);
    d.pass(&ctx);
    ctx.position += 64 * 0.04;
    try std.testing.expectEqual(Entry{ .until = 256, .at = 256, .from = 256, .clip = 7 }, d.ring.pop().?);
    try std.testing.expectEqual(Entry{ .until = 282, .at = 282, .from = 0, .clip = 8 }, d.ring.pop().?);
    // Back to the beginning, while the clip goes on.
    ctx.position = 400.01;
    d.last = 400;
    ctx.shift = 400;
    ctx.leap = true;
    Go.on(&d, &ctx, 8, 282);
    try std.testing.expectEqual(Entry{ .until = 400, .at = 0, .from = 118, .clip = 8 }, d.ring.pop().?);
    // The timeline has the track, and then the song stops while nothing is open.
    Go.on(&d, &ctx, null, 0);
    try std.testing.expectEqual(Entry{ .until = 2 }, d.ring.pop().?);
    ctx.playing = false;
    Go.on(&d, &ctx, 8, 282);
    try std.testing.expect(d.ring.empty() and !d.open);
}
