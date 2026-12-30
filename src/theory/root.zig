//! Keys, chords and scores: what notes are called, which chords they make, how one
//! chord goes to the next, and how all of that is written down.
pub const key = @import("key.zig");
pub const Key = key.Key;
pub const Name = key.Name;
pub const Spelled = key.Spelled;
pub const Chord = @import("chord.zig");
pub const voices = @import("voices.zig");
pub const Harmony = @import("harmony.zig");
pub const hear = @import("hear.zig");
pub const ways = @import("ways.zig");
pub const write = @import("write.zig");
pub const Syllable = @import("syllable.zig");
pub const Tuning = @import("tuning.zig");
pub const Song = @import("song.zig");
pub const midi = @import("midi.zig");
pub const xml = @import("xml.zig");
test {
    @import("std").testing.refAllDecls(@This());
}
