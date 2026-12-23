const std = @import("std");
const cp = @import("counterpoint.zig");
const im = @import("imitation.zig");
/// Convert any existing timed-note records with on_tick/off_tick/midi/velocity.
pub fn fromTimed(comptime T: type, source: []const T, voice: u8, out: []im.Span) error{ BufferTooSmall, InvalidNote }![]im.Span {
    if (out.len < source.len) return error.BufferTooSmall;
    for (source, 0..) |n, i| {
        if (n.on_tick >= n.off_tick or n.velocity == 0) return error.InvalidNote;
        out[i] = .{ .voice = voice, .on = n.on_tick, .off = n.off_tick, .midi = n.midi, .velocity = n.velocity };
    }
    return out[0..source.len];
}
/// Construct a 12-bit absolute pitch-class mask from root-relative intervals.
pub fn scaleMask(root: u7, scale: []const u7) im.Error!cp.Mask {
    try im.validateScale(scale);
    var mask: cp.Mask = 0;
    for (scale) |p| mask |= cp.pitchBit(@intCast((@as(u16, root) + p) % 12));
    return mask;
}
pub fn speciesSpans(cf: []const u7, other: []const u7, s: cp.Species, unit: u32, out: []im.Span) error{ InvalidPhrase, BufferTooSmall, Overflow }![]im.Span {
    const n = cp.noteCount(cf.len, s) catch return error.InvalidPhrase;
    const r: u32 = @intCast(cp.ratio(s));
    if (other.len != n or unit == 0 or unit % r != 0) return error.InvalidPhrase;
    if (out.len < cf.len + n) return error.BufferTooSmall;
    if (@as(u64, @intCast(cf.len)) * unit > std.math.maxInt(u32)) return error.Overflow;
    for (cf, 0..) |p, i| {
        const a = @as(u32, @intCast(i)) * unit;
        out[i] = .{ .voice = 0, .on = a, .off = a + unit, .midi = p, .velocity = 82 };
    }
    const step = unit / r;
    for (other, 0..) |p, i| {
        const a = @as(u32, @intCast(i)) * step;
        out[cf.len + i] = .{ .voice = 1, .on = a, .off = a + (if (i + 1 == n) unit else step), .midi = p, .velocity = 92 };
    }
    im.sort(out[0 .. cf.len + n]);
    return out[0 .. cf.len + n];
}
