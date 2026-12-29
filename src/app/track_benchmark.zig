//! Deterministic channel-load fixtures shared by the offline benchmark
//! and the Core Audio silent device check.
const std = @import("std");
const Session = @import("session.zig");
const Tape = @import("../rack/tape.zig");
const sig = @import("../rack/signal.zig");

// One independently playing clip per strip. The MIDI fixtures sustain one
// test tone each. Audio fixtures loop unwarped, resident stereo test data.
// No disk, interface or feedback from the host's current load enters setup.
pub fn create(alloc: std.mem.Allocator, rate: f64, tracks: usize, midi: usize) !*Session {
    if (tracks == 0 or tracks > Session.max_strips or midi > tracks) return error.OutOfRange;
    const s = try Session.blank(alloc, rate);
    errdefer s.destroy();
    s.out = try s.put(.out, 0, 0);
    s.engine.tempo.store(120, .monotonic);
    for (0..tracks) |i| {
        if (i < midi) {
            const k = try s.addTrack(.midi);
            _ = try s.load(k, .{ .kind = .sh101 }, null);
            try s.newClip(.{ .strip = k, .scene = 0 });
            const c = &s.strips.items[k].clips[0].?.body.notes.clip;
            c.sequencer = false;
            c.steps = 16;
            if (!c.add(.{ .lane = s.outputLane(k, 0), .pitch = 60, .velocity = 32, .start = 0, .length = 3820 })) return error.NoMidi;
            s.strips.items[k].channel.set(0, 2);
        } else {
            const k = try s.addTrack(.audio);
            const data = try alloc.alloc(sig.Pair, @intFromFloat(@round(rate / 2)));
            const f = 194 + 2 * (i % 61);
            for (data, 0..) |*frame, j| {
                const phase = 2 * std.math.pi * @as(f64, @floatFromInt(f * j)) / rate;
                frame.* = .{ @floatCast(0.001 * @sin(phase)), @floatCast(0.001 * @cos(phase)) };
            }
            try s.addSound(.{ .strip = k, .scene = 0 }, try Tape.Sound.init(alloc, "test.wav", @floatCast(rate), data));
            const c = &s.strips.items[k].clips[0].?.body.sound;
            c.steps = 4;
            c.loop = true;
        }
    }
    s.launchScene(0);
    s.engine.playing.store(true, .release);
    return s;
}

pub fn verify(s: *const Session) !void {
    for (s.strips.items) |strip| if (strip.channel.level.load(.monotonic) == 0) return error.SilentChannel;
}
