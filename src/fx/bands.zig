//! A sound in bands that add up to it again, to the last bit: each band is what one low
//! pass lets through and the one below it does not, and the highest is what is left.
//! What changes a band adds only what it changed to the sound, so with nothing to do
//! the sound stays as it was.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;

pub fn Bank(comptime edges: []const f32) type {
    return struct {
        low: [edges.len][2]Pair = @splat(@splat(both(0))),
        share: [edges.len]f32 = @splat(1),
        pub const count = edges.len + 1;
        const Self = @This();
        pub fn set(b: *Self, rate: f32) void {
            // Two in a row are half as loud again an octave lower than one, so each is
            // set higher and both together let half of the power through at the edge.
            for (&b.share, edges) |*s, hz| s.* = d.corner(@min(hz * 1.554, rate * 0.45), rate);
        }
        pub fn split(b: *Self, x: Pair) [count]Pair {
            var out: [count]Pair = undefined;
            var under = both(0);
            for (&b.low, b.share, out[0..edges.len]) |*l, s, *y| {
                l[0] += (x - l[0]) * both(s);
                l[1] += (l[0] - l[1]) * both(s);
                y.* = l[1] - under;
                under = l[1];
            }
            out[edges.len] = x - under;
            return out;
        }
        /// Where the middle of a band is, for what takes longer the lower it is.
        pub fn middle(k: usize) f32 {
            if (k == 0) return edges[0] * 0.7;
            if (k == edges.len) return edges[k - 1] * 1.4;
            return @sqrt(edges[k - 1] * edges[k]);
        }
    };
}
