//! Starling hears the notes in a sound, as a starling repeats what others sing.
//! `listen` takes its time and hears a whole sound: one voice, a bass, chords or drums.
//! `Live` follows one voice while it sounds, for whoever plays with it.
const std = @import("std");
const Melody = @import("melody.zig");
const Chords = @import("chords.zig");
const Hits = @import("hits.zig");
pub const Live = @import("live.zig");
pub const Tuner = @import("tuner.zig");
pub const tone = @import("tone.zig");
pub const Score = @import("score.zig");
pub const Partials = @import("partials.zig");
pub const Frame = @Vector(2, f32);

/// What somebody else may look at and do meanwhile.
pub const Watch = struct {
    /// Thousandths of the work.
    share: std.atomic.Value(u32) = .init(0),
    /// It is not wanted any more.
    enough: std.atomic.Value(bool) = .init(false),
    pub fn pass(w: *Watch, done: usize, of: usize) !void {
        w.share.store(@intCast(done * 1000 / @max(1, of)), .monotonic);
        if (w.enough.load(.monotonic)) return error.Enough;
    }
};
/// What there is to hear.
pub const Way = enum { melody, bass, chords, hits };
/// Times are seconds from the first frame.
pub const Note = struct {
    start: f64,
    end: f64,
    pitch: u7,
    velocity: u7,
    /// From 0 to 1, how far it stands out from what is no note.
    sure: f32,
};
/// Where one voice is, in semitones like the notes, but not on the keys.
pub const Point = struct { at: f64, pitch: f32 };
pub const Found = struct {
    /// In the order of time.
    notes: []Note = &.{},
    /// Only of a melody, and only where it has a pitch.
    line: []Point = &.{},
    /// How many semitones the whole sound is higher than the keys. The line has that
    /// taken out already.
    tuning: f32 = 0,

    pub fn deinit(f: *Found, alloc: std.mem.Allocator) void {
        alloc.free(f.notes);
        alloc.free(f.line);
        f.* = .{};
    }
};
/// The keys of the drums that are told from each other, as everybody has them.
pub const kick = 36;
pub const snare = 38;
pub const closed_hat = 42;
pub const open_hat = 46;

pub fn listen(alloc: std.mem.Allocator, sound: []const Frame, rate: f64, way: Way, watch: *Watch) !Found {
    return switch (way) {
        .melody => Melody.hear(alloc, sound, rate, watch),
        .bass => Melody.hearBass(alloc, sound, rate, watch),
        .chords => Chords.hear(alloc, sound, rate, watch),
        .hits => Hits.hear(alloc, sound, rate, watch),
    };
}
/// Whether a note is there for somebody who wants to hear so much, from 0 to 1.
pub fn counts(n: *const Note, sense: f32) bool {
    return n.sure >= 1 - std.math.clamp(sense, 0, 1);
}
test {
    _ = @import("tests.zig");
    _ = Tuner;
    _ = Score;
    _ = Partials;
}
