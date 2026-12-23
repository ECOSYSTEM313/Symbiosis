const std = @import("std");
const im = @import("imitation.zig");
pub const Span = im.Span;
pub const Family = enum { keys, mallet, guitar, bass, synth, strings, voice, brass, winds, world, drums };
pub const Instrument = struct {
    id: []const u8,
    name: []const u8,
    family: Family,
    program: u7,
    low: u7,
    high: u7,
    preferred_low: u7,
    preferred_high: u7,
};
pub const Part = struct { instrument: Instrument, source_voice: u8, channel: u4 };
pub const Section = struct {
    repeats: u16 = 1,
    active_mask: u16 = 0xffff,
    velocity_percent: u8 = 100,
    transpose: i8 = 0,
};
pub const Form = struct { id: []const u8, name: []const u8, sections: []const Section };
pub const Error = error{ InvalidPart, InvalidSection, InvalidPhrase, RangeImpossible, BufferTooSmall, Overflow };
pub fn buildParts(instruments: []const Instrument, out: []Part) Error![]Part {
    if (instruments.len == 0 or instruments.len > 16) return error.InvalidPart;
    if (out.len < instruments.len) return error.BufferTooSmall;
    var channel: u8 = 0;
    var drum = false;
    for (instruments, 0..) |ins, i| {
        if (ins.low > ins.high or ins.preferred_low < ins.low or ins.preferred_high > ins.high or ins.preferred_low > ins.preferred_high) return error.InvalidPart;
        if (ins.family == .drums) {
            if (drum) return error.InvalidPart;
            drum = true;
            out[i] = .{ .instrument = ins, .source_voice = @intCast(i), .channel = 9 };
        } else {
            if (channel == 9) channel += 1;
            if (channel > 15) return error.InvalidPart;
            out[i] = .{ .instrument = ins, .source_voice = @intCast(i), .channel = @intCast(channel) };
            channel += 1;
        }
    }
    return out[0..instruments.len];
}
/// Pick a single octave shift for an entire phrase. Never fold individual notes:
/// that would alter contour. Minimize distance of phrase center to preferred
/// center, then prefer smallest absolute shift. Drums are not transposed.
pub fn fitOctave(source: []const Span, part: Part, transpose: i8) Error!i16 {
    var lo: i32 = 128;
    var hi: i32 = -1;
    for (source) |e| {
        if (e.voice == part.source_voice) {
            lo = @min(lo, e.midi);
            hi = @max(hi, e.midi);
        }
    }
    if (hi < 0) return 0;
    const ins = part.instrument;
    if (ins.family == .drums) {
        if (lo < ins.low or hi > ins.high) return error.RangeImpossible;
        return 0;
    }
    lo += transpose;
    hi += transpose;
    var best: ?i16 = null;
    var best_cost: u32 = std.math.maxInt(u32);
    var k: i32 = -24;
    while (k <= 24) : (k += 1) {
        const shift = 12 * k;
        if (lo + shift < ins.low or hi + shift > ins.high) continue;
        const target = @as(i32, ins.preferred_low) + @as(i32, ins.preferred_high);
        const delta = lo + hi + 2 * shift - target;
        const cost = @abs(delta) * 100 + @abs(shift);
        if (cost < best_cost) {
            best_cost = cost;
            best = @intCast(shift);
        }
    }
    return best orelse error.RangeImpossible;
}
pub const Arrangement = struct { notes: []const Span, duration: u32 };
/// Repeat a source phrase in section order, with per-section layer masks,
/// velocity multipliers and concert-pitch transposition. Source IDs are voices,
/// destination voice indices correspond to parts. Omitted lanes remain silent.
/// A part can reuse a source_voice for octave doubling. No heap or I/O.
pub fn arrange(source: []const Span, phrase_ticks: u32, parts: []const Part, sections: []const Section, out: []Span) Error!Arrangement {
    if (phrase_ticks == 0 or parts.len == 0 or parts.len > 16 or sections.len == 0 or sections.len > 128) return error.InvalidPhrase;
    for (source) |e| {
        if (e.on >= e.off or e.off > phrase_ticks or e.velocity == 0) return error.InvalidPhrase;
    }
    for (parts) |p| {
        if (p.instrument.low > p.instrument.high or p.instrument.preferred_low < p.instrument.low or p.instrument.preferred_high > p.instrument.high or p.instrument.preferred_low > p.instrument.preferred_high) return error.InvalidPart;
    }
    var used: usize = 0;
    var cursor: u64 = 0;
    for (sections) |s| {
        if (s.repeats == 0 or s.velocity_percent == 0) return error.InvalidSection;
        const duration = @as(u64, phrase_ticks) * s.repeats;
        if (cursor + duration > std.math.maxInt(u32)) return error.Overflow;
        for (parts, 0..) |part, i| {
            if (s.active_mask & (@as(u16, 1) << @as(u4, @intCast(i))) == 0) continue;
            const shift = try fitOctave(source, part, s.transpose);
            for (0..s.repeats) |rep| {
                const offset = cursor + @as(u64, @intCast(rep)) * phrase_ticks;
                for (source) |e| {
                    if (e.voice != part.source_voice) continue;
                    if (used == out.len) return error.BufferTooSmall;
                    const raw = @as(i32, e.midi) + @as(i32, shift) + @as(i32, if (part.instrument.family == .drums) 0 else s.transpose);
                    if (raw < part.instrument.low or raw > part.instrument.high) return error.RangeImpossible;
                    out[used] = .{ .voice = @intCast(i), .on = @intCast(offset + e.on), .off = @intCast(offset + e.off), .midi = @intCast(raw), .velocity = @intCast(std.math.clamp(@as(u32, e.velocity) * s.velocity_percent / 100, 1, 127)) };
                    used += 1;
                }
            }
        }
        cursor += duration;
    }
    im.sort(out[0..used]);
    return .{ .notes = out[0..used], .duration = @intCast(cursor) };
}
