//! Speech that was made ahead of time: every letter and digit, and every word and line
//! of the lyrics, as samples. The audio thread only reads it.
const std = @import("std");
const Spoken = @This();

/// Samples in a second, and in a second of the smaller copy that a speech chip hears.
pub const rate = 24000;
pub const low_rate = 8000;

/// Where one thing that is said lies, in samples at `rate`. It begins at a multiple of
/// three, so that it is found in the smaller copy too.
pub const Clip = struct { from: u32 = 0, len: u32 = 0 };

alloc: std.mem.Allocator,
/// One for each who holds it.
held: std.atomic.Value(u32) = .init(1),
/// A sum over the text that it was made of.
sum: u64,
samples: []i16,
low: []i16,
/// A to Z, then 0 to 9.
letters: [36]Clip = @splat(.{}),
words: []Clip,
lines: []Clip,

pub fn hold(s: *Spoken) *Spoken {
    _ = s.held.fetchAdd(1, .monotonic);
    return s;
}
pub fn release(s: *Spoken) void {
    if (s.held.fetchSub(1, .acq_rel) != 1) return;
    const a = s.alloc;
    a.free(s.samples);
    a.free(s.low);
    a.free(s.words);
    a.free(s.lines);
    a.destroy(s);
}

/// What an engine is given: its own hold on a bank.
pub const Handle = struct {
    bank: *Spoken,
    next: ?*Handle = null,
    pub fn destroy(h: *Handle) void {
        const a = h.bank.alloc;
        h.bank.release();
        a.destroy(h);
    }
};
