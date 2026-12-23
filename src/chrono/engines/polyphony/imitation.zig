const std = @import("std");
pub const ppq: u32 = 960;
pub const Transform = enum { prime, retrograde, inversion, retrograde_inversion };
pub const MotifStep = struct { degree: ?i16, ticks: u32 = ppq, velocity: u7 = 90 };
pub const Entry = struct {
    voice: u8,
    delay: u32 = 0,
    degree_shift: i16 = 0,
    semitone_shift: i16 = 0,
    transform: Transform = .prime,
    time_num: u16 = 1,
    time_den: u16 = 1,
    velocity_percent: u8 = 100,
};
pub const Span = struct { voice: u8, on: u32, off: u32, midi: u7, velocity: u7 };
pub const Error = error{ InvalidScale, InvalidMotif, InvalidEntry, BufferTooSmall, OutOfRange, Overflow };
pub fn validateScale(scale: []const u7) Error!void {
    if (scale.len == 0 or scale.len > 12 or scale[0] != 0) return error.InvalidScale;
    for (scale, 0..) |p, i| {
        if (p >= 12 or (i > 0 and p <= scale[i - 1])) return error.InvalidScale;
    }
}
fn degreeMidi(scale: []const u7, root: u7, d: i32) i32 {
    const n: i32 = @intCast(scale.len);
    return @as(i32, root) + @as(i32, scale[@intCast(@mod(d, n))]) + 12 * @divFloor(d, n);
}
fn less(_: void, a: Span, b: Span) bool {
    if (a.on != b.on) return a.on < b.on;
    if (a.voice != b.voice) return a.voice < b.voice;
    if (a.midi != b.midi) return a.midi < b.midi;
    return a.off < b.off;
}
pub fn sort(spans: []Span) void {
    std.mem.sort(Span, spans, {}, less);
}
/// An original degree motif, transformed independently per entry. Rests reverse
/// with motif under retrograde. Augmentation/diminution uses cumulative rational
/// boundaries rather than accumulating per-note truncation.
pub fn render(scale: []const u7, root: u7, motif: []const MotifStep, entries: []const Entry, out: []Span) Error![]Span {
    try validateScale(scale);
    if (motif.len == 0 or motif.len > 256 or entries.len == 0 or entries.len > 32) return error.InvalidMotif;
    var notes: usize = 0;
    for (motif) |s| {
        if (s.ticks == 0 or (s.degree != null and s.velocity == 0)) return error.InvalidMotif;
        if (s.degree != null) notes += 1;
    }
    if (out.len < notes * entries.len) return error.BufferTooSmall;
    var used: usize = 0;
    for (entries) |e| {
        if (e.time_num == 0 or e.time_den == 0 or e.velocity_percent == 0) return error.InvalidEntry;
        const rev = e.transform == .retrograde or e.transform == .retrograde_inversion;
        const inv = e.transform == .inversion or e.transform == .retrograde_inversion;
        var t: u64 = 0;
        for (0..motif.len) |i| {
            const s = motif[if (rev) motif.len - 1 - i else i];
            const a = t * @as(u64, e.time_num) / e.time_den + e.delay;
            t += s.ticks;
            const b = t * @as(u64, e.time_num) / e.time_den + e.delay;
            if (b > std.math.maxInt(u32) or b <= a) return error.Overflow;
            if (s.degree) |d| {
                const wide: i32 = d;
                const degree = (if (inv) -wide else wide) + @as(i32, e.degree_shift);
                const raw = degreeMidi(scale, root, degree) + @as(i32, e.semitone_shift);
                if (raw < 0 or raw > 127) return error.OutOfRange;
                const velocity: u7 = @intCast(std.math.clamp(@as(u32, s.velocity) * @as(u32, e.velocity_percent) / 100, 1, 127));
                out[used] = .{ .voice = e.voice, .on = @intCast(a), .off = @intCast(b), .midi = @intCast(raw), .velocity = velocity };
                used += 1;
            }
        }
    }
    sort(out[0..used]);
    return out[0..used];
}
pub const Answer = enum { real_fifth, diatonic_fifth };
/// Fugue-style exposition: alternating subject/answer entries only, no generated
/// countersubject or tonal-answer repair. Diatonic fifth means +4 scale degrees
/// (intended for seven-note scales), exact real fifth = +7 semitones.
pub fn exposition(out: []Entry, voices: u8, spacing: u32, answer: Answer, stretto: bool) Error![]Entry {
    if (voices < 2 or voices > 8 or spacing == 0 or (stretto and spacing < 2)) return error.InvalidEntry;
    if (out.len < voices) return error.BufferTooSmall;
    const gap = if (stretto) spacing / 2 else spacing;
    for (0..voices) |i| {
        const t = @as(u64, @intCast(i)) * gap;
        if (t > std.math.maxInt(u32)) return error.Overflow;
        out[i] = .{ .voice = @intCast(i), .delay = @intCast(t), .degree_shift = if (i % 2 == 1 and answer == .diatonic_fifth) 4 else 0, .semitone_shift = if (i % 2 == 1 and answer == .real_fifth) 7 else 0 };
    }
    return out[0..voices];
}
