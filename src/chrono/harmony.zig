//! Four scale-degree roots. Compute each voicing from the first chord,
//! keeping random seeks independent of any previously played notes.
const std = @import("std");
const music = @import("composition.zig");
const Harmony = @This();

pub const Voicing = enum(u2) { root, first, second, smooth };
pub const spans = [_]u8{ 2, 4, 8, 16 };
pub const Triad = [3]u16;

degrees: [4]u8 = .{ 0, 5, 2, 6 },
rate: u2 = 2,
voicing: Voicing = .root,
shared: bool = false,

pub fn slot(h: Harmony, step: u32) u2 {
    return @truncate(step / spans[h.rate]);
}

pub fn degree(h: Harmony, s: music.Settings, part: usize) u8 {
    return h.degrees[part] % @popCount(music.sets[s.scale].bits);
}

fn triad(h: Harmony, s: music.Settings, part: usize, inversion: usize) Triad {
    const scale = music.sets[s.scale];
    const base = h.degree(s, part);
    var notes: Triad = undefined;
    for (0..3) |i| {
        const tone = i + inversion;
        notes[i] = 48 + @as(u16, s.tonic()) + scale.interval(base + @as(u8, @intCast(2 * (tone % 3)))) + @as(u16, @intCast(12 * (tone / 3)));
    }
    return notes;
}

fn distance(a: Triad, b: Triad) u16 {
    var sum: u16 = 0;
    for (a, b) |x, y| sum += @max(x, y) - @min(x, y);
    return sum;
}

/// Keep the triad's voice leading and stack diatonic extensions above it.
pub fn voiced(h: Harmony, s: music.Settings, part: u2) [7]u16 {
    var tones: [7]u16 = undefined;
    tones[0..3].* = h.chord(s, part);
    for (3..@max(3, s.voices)) |i| {
        var pitch = 48 + @as(u16, s.tonic()) + music.sets[s.scale].interval(h.degree(s, part) + @as(u8, @intCast(2 * i)));
        while (pitch <= tones[i - 1]) pitch += 12;
        tones[i] = pitch;
    }
    return tones;
}

pub fn chord(h: Harmony, s: music.Settings, part: u2) Triad {
    if (h.voicing != .smooth) return h.triad(s, part, @backingInt(h.voicing));
    var previous = h.triad(s, 0, 0);
    for (1..@as(usize, part) + 1) |i| {
        var best = h.triad(s, i, 0);
        var cost = distance(previous, best);
        for (0..3) |inv| {
            const notes = h.triad(s, i, inv);
            for ([_]i16{ 0, -12, 12, -24 }) |shift| {
                var candidate: Triad = undefined;
                for (notes, 0..) |n, j| candidate[j] = @intCast(@as(i16, @intCast(n)) + shift);
                if (candidate[0] < 36 or candidate[2] > 88) continue;
                const d = distance(previous, candidate);
                if (d < cost) {
                    best = candidate;
                    cost = d;
                }
            }
        }
        previous = best;
    }
    return previous;
}

test "inversions preserve chord tones and smooth C major reduces successive voice motion" {
    const s = music.Settings{ .root = 0, .scale = 0 };
    var h = Harmony{};
    try std.testing.expectEqual(Triad{ 48, 52, 55 }, h.chord(s, 0));
    h.voicing = .first;
    try std.testing.expectEqual(Triad{ 52, 55, 60 }, h.chord(s, 0));
    h.voicing = .second;
    try std.testing.expectEqual(Triad{ 55, 60, 64 }, h.chord(s, 0));
    h.voicing = .smooth;
    const plain = Harmony{};
    var a: u16 = 0;
    var b: u16 = 0;
    for (1..4) |i| {
        a += distance(plain.chord(s, @intCast(i - 1)), plain.chord(s, @intCast(i)));
        b += distance(h.chord(s, @intCast(i - 1)), h.chord(s, @intCast(i)));
    }
    try std.testing.expect(b < a);
}

test "seven voices extend all scales and inversions without duplicate or out-of-range MIDI notes" {
    const s = music.Settings{ .voices = 7, .scale = 0, .root = 0 };
    const h = Harmony{};
    try std.testing.expectEqual([7]u16{ 48, 52, 55, 59, 62, 65, 69 }, h.voiced(s, 0));
    for (0..music.sets.len) |scale| for (std.enums.values(Voicing)) |v| for (0..4) |part| {
        var settings = s;
        settings.scale = @intCast(scale);
        settings.root = 11;
        var harmony = h;
        harmony.voicing = v;
        const notes = harmony.voiced(settings, @intCast(part));
        for (notes, 0..) |note, i| {
            try std.testing.expect(note < 128);
            for (notes[0..i]) |prev| try std.testing.expect(note != prev);
        }
    };
}
