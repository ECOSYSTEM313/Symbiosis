//! Four times the rate and back, for the circuits that fold sound over: the
//! pedals and the amplifier. The same halving filters as in front of the analog
//! filters, which add next to no delay.
const Band = @import("analog").Band;
const d = @import("dsp.zig");
const Pair = d.Pair;
const Four = @This();

first: Band(Pair, 8, 0.0833) = .{},
second: Band(Pair, 4, 0.29) = .{},
last: Band(Pair, 8, 0.0833) = .{},
before: Band(Pair, 4, 0.29) = .{},

/// One frame becomes four.
pub fn up(f: *Four, x: Pair) [4]Pair {
    const two = f.first.up(x);
    const early = f.second.up(two[0]);
    const late = f.second.up(two[1]);
    return .{ early[0], early[1], late[0], late[1] };
}
/// And four become one again.
pub fn down(f: *Four, y: [4]Pair) Pair {
    const early = f.before.tick(y[0], y[1]);
    const late = f.before.tick(y[2], y[3]);
    return f.last.tick(early, late);
}
