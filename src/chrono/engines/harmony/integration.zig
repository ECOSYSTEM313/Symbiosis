const h = @import("harmony.zig");
const v = @import("voicing.zig");
pub const Error = error{ UnsupportedContext, InvalidTimeline, BufferTooSmall };
pub const ParentContext = struct {
    scale: [12]u7 = @splat(0),
    scale_len: u8 = 0,
    chord_degrees: [12]i8 = @splat(0),
    chord_count: u8 = 0,
    chord_degree: i16 = 0,
    next_chord_degree: i16 = 0,
    pub fn scaleSlice(self: *const ParentContext) []const u7 {
        return self.scale[0..self.scale_len];
    }
    pub fn chordSlice(self: *const ParentContext) []const i8 {
        return self.chord_degrees[0..self.chord_count];
    }
};
fn indexOf(k: h.Key, p: h.Pc) ?i16 {
    for (k.scale.intervals, 0..) |x, i| {
        if (h.pc(@as(i32, k.tonic) + @as(i32, x)) == p) return @intCast(i);
    }
    return null;
}
/// Bridge for prior BassStep engine: same parent scale, current and target
/// roots must lie in parent scale, chord tones must form an in-scale rooted set.
/// False chromatic quantization is avoided by explicitly refusing all others.
pub fn parentContext(current: h.HarmonicEvent, next: h.HarmonicEvent) Error!ParentContext {
    const k = current.key;
    h.validateKey(k) catch return error.UnsupportedContext;
    const root = indexOf(k, current.chord.root) orelse return error.UnsupportedContext;
    const next_root = indexOf(k, next.chord.root) orelse return error.UnsupportedContext;
    const allowed = h.scaleMask(k);
    if (current.chord.mask & ~allowed != 0 or current.chord.mask & h.bit(current.chord.root) == 0) return error.UnsupportedContext;
    if (current.chord.bass_pc != null and current.chord.bass_pc.? != current.chord.root) return error.UnsupportedContext;
    var c: ParentContext = .{ .scale_len = @intCast(k.scale.intervals.len), .chord_degree = root, .next_chord_degree = next_root };
    for (k.scale.intervals, 0..) |x, i| c.scale[i] = @intCast(x);
    for (0..k.scale.intervals.len) |i| {
        const p = h.pc(h.degreePitch(k, @as(i32, root) + @as(i32, @intCast(i))));
        if (current.chord.mask & h.bit(p) != 0) {
            c.chord_degrees[c.chord_count] = @intCast(i);
            c.chord_count += 1;
        }
    }
    return c;
}
pub const ChordNote = struct { on_tick: u64, off_tick: u64, midi: u7, velocity: u7 };
/// Structural bridge for sorted rhythm.Trigger slices (or any compatible
/// on_tick/off_tick/velocity records). Preserves prepared voicings and clips
/// gate at harmonic boundaries if requested. Note-off dispatch is host work.
pub fn applyRhythm(events: []const h.HarmonicEvent, voicings: []const v.Voicing, triggers: anytype, clip_at_change: bool, out: []ChordNote) Error![]ChordNote {
    if (events.len != voicings.len) return error.InvalidTimeline;
    var used: usize = 0;
    for (triggers) |t| {
        const ev = h.eventAt(events, t.on_tick) orelse continue;
        if (t.off_tick <= t.on_tick) return error.InvalidTimeline;
        var lo: usize = 0;
        var hi = events.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (events[mid].end_tick <= t.on_tick) lo = mid + 1 else hi = mid;
        }
        const i = lo;
        const voice = voicings[i];
        if (voice.len == 0 or voice.len > h.max_voices) return error.InvalidTimeline;
        if (out.len - used < voice.len) return error.BufferTooSmall;
        const off = if (clip_at_change) @min(t.off_tick, ev.end_tick) else t.off_tick;
        for (voice.slice()) |note| {
            out[used] = .{ .on_tick = t.on_tick, .off_tick = off, .midi = note, .velocity = t.velocity };
            used += 1;
        }
    }
    return out[0..used];
}
