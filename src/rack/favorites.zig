//! A clip's eight playable voicings. The audio thread gets a value copy
//! with the clip. There is no allocation or lookup in a chord library.
const std = @import("std");
const Favorites = @This();

pub const size = 8;
pub const voices = 16;
on: bool = false,
sequence: bool = false,
lane: u2 = 2,
pads: [size]Pad = @splat(.{}),

pub const Pad = struct {
    count: u8 = 0,
    pitches: [voices]u7 = @splat(0),
    velocities: [voices]u7 = @splat(0),

    /// Keep pitches strictly ascending. A repeated pitch has one owner.
    pub fn add(p: *Pad, pitch: u7, velocity: u7) bool {
        if (p.count >= voices or velocity == 0) return false;
        var i: usize = 0;
        while (i < p.count and p.pitches[i] < pitch) i += 1;
        if (i < p.count and p.pitches[i] == pitch) return false;
        std.mem.copyBackwards(u7, p.pitches[i + 1 .. p.count + 1], p.pitches[i..p.count]);
        std.mem.copyBackwards(u7, p.velocities[i + 1 .. p.count + 1], p.velocities[i..p.count]);
        p.pitches[i] = pitch;
        p.velocities[i] = velocity;
        p.count += 1;
        return true;
    }
    pub fn valid(p: *const Pad) bool {
        if (p.count > voices) return false;
        for (0..p.count) |i| {
            if (p.velocities[i] == 0 or (i > 0 and p.pitches[i] <= p.pitches[i - 1])) return false;
        }
        return true;
    }
    /// A full-strength strike reproduces the captured dynamics.
    pub fn velocityAt(p: *const Pad, i: usize, strength: u7) u7 {
        return @intCast(@max(1, (@as(u16, p.velocities[i]) * strength + 63) / 127));
    }
};

pub fn valid(f: *const Favorites) bool {
    for (&f.pads) |*pad| if (!pad.valid()) return false;
    return true;
}
pub fn drives(f: *const Favorites) bool {
    if (f.sequence) for (&f.pads) |*pad| if (pad.count != 0) return true;
    return false;
}
/// Empty slots leave the original notes alone. The drum sequencer uses
/// only the lower bank, so melodic clips never trigger themselves.
pub fn trigger(f: *const Favorites, pitch: u7, live: bool) ?*const Pad {
    if (!(if (live) f.on else f.sequence)) return null;
    const index = if (pitch >= 36 and pitch < 36 + size) pitch - 36 else if (live and pitch >= 60 and pitch < 60 + size) pitch - 60 else return null;
    const pad = &f.pads[index];
    return if (pad.count > 0 and pad.valid()) pad else null;
}
