const std = @import("std");
const N = 16384;
var pcm: [N]f32 = undefined;
var packed_pcm: [N]i16 = undefined;
var cues: [6][8]f64 = @splat(@splat(-1));

export fn input() [*]f32 {
    return &pcm;
}
export fn encode(n: usize) [*]i16 {
    for (0..@min(N, n)) |i| {
        const f = std.math.clamp(pcm[i], -1, 1);
        packed_pcm[i] = if (std.math.isFinite(f)) @intFromFloat(@round(f * (if (f < 0) @as(f32, 32768) else @as(f32, 32767)))) else 0;
    }
    return &packed_pcm;
}
export fn peak(n: usize) f32 {
    var p: f32 = 0;
    for (pcm[0..@min(n, N)]) |s| p = @max(p, @abs(s));
    return p;
}
// Seconds survive changes in playback sample rate. Negative means empty.
export fn cue(deck: u32, slot: u32, seconds: f64, mode: u32) f64 {
    if (deck >= cues.len or slot >= 8) return -1;
    const value = &cues[deck][slot];
    if (mode == 1) value.* = seconds;
    if (mode == 2) value.* = -1;
    return value.*;
}
export fn fade(x: f64) f64 {
    return @sin(std.math.clamp(x, 0, 1) * std.math.pi / 2.0);
}
// MIDI channels 1–6 target decks A–F. 1=play, 2=home, 3..10=cues,
// 11=volume, 12=crossfader. Ignore releases and unrelated messages.
export fn midi(status: u32, key: u32, value: u32) u32 {
    if ((status & 15) >= cues.len or value > 127) return 0;
    if (status & 240 == 144 and value > 0) {
        if (key == 44) return 1;
        if (key == 45) return 2;
        if (key >= 36 and key <= 43) return key - 33;
    }
    if (status & 240 == 176) {
        if (key == 7) return 11;
        if (key == 8) return 12;
    }
    return 0;
}
test "hot cues are isolated" {
    _ = cue(1, 0, 2.5, 1);
    try std.testing.expect(cue(0, 0, 0, 0) == -1 and cue(1, 0, 0, 0) == 2.5);
    try std.testing.expect(cue(1, 0, 0, 2) == -1);
}
test "midi release and channel filter" {
    try std.testing.expect(midi(145, 36, 90) == 3 and midi(144, 36, 0) == 0 and midi(149, 44, 1) == 1 and midi(150, 44, 1) == 0 and midi(176, 7, 0) == 11);
}
test "peak and clipping" {
    pcm[0] = -1.2;
    pcm[1] = 1;
    const s = encode(2);
    try std.testing.expect(s[0] == -32768 and s[1] == 32767 and peak(2) > 1);
}
test "equal power" {
    try std.testing.expectApproxEqAbs(@as(f64, 1), fade(0.5) * fade(0.5) * 2, 1e-10);
}
