const std = @import("std");
const im = @import("polyphony/imitation.zig");
pub const Span = im.Span;
pub const ppq: u32 = 960;
pub const max_notes: usize = 32768;
pub const Role = enum(u8) { bass, harmony, melody, answer, drums };
pub const roles = 5;
pub const Error = error{ BufferTooSmall, InvalidSpan };
pub const Buffer = struct {
    data: []Span,
    used: usize = 0,
    pub fn add(self: *Buffer, n: Span) Error!void {
        if (n.voice >= roles or n.on >= n.off or n.velocity == 0) return error.InvalidSpan;
        if (self.used == self.data.len) return error.BufferTooSmall;
        self.data[self.used] = n;
        self.used += 1;
    }
    pub fn slice(self: *Buffer) []Span {
        return self.data[0..self.used];
    }
};
fn pitchLess(_: void, a: Span, b: Span) bool {
    if (a.voice != b.voice) return a.voice < b.voice;
    if (a.midi != b.midi) return a.midi < b.midi;
    if (a.on != b.on) return a.on < b.on;
    if (a.off != b.off) return a.off < b.off;
    return a.velocity < b.velocity;
}
/// Merge simultaneous equal pitches and truncate preceding gates at next onset.
/// Explicit overlap policy makes SMF note pairing unambiguous. Voice IDs map
/// one-to-one to MIDI channels after orchestration. Returns sorted output.
pub fn normalize(notes: []Span) []Span {
    std.mem.sort(Span, notes, {}, pitchLess);
    var used: usize = 0;
    for (notes) |n| {
        if (used > 0) {
            const p = &notes[used - 1];
            if (p.voice == n.voice and p.midi == n.midi) {
                if (p.on == n.on) {
                    p.off = @max(p.off, n.off);
                    p.velocity = @max(p.velocity, n.velocity);
                    continue;
                }
                p.off = @min(p.off, n.on);
            }
        }
        notes[used] = n;
        used += 1;
    }
    im.sort(notes[0..used]);
    return notes[0..used];
}
pub fn role(r: Role) u8 {
    return @backingInt(r);
}
