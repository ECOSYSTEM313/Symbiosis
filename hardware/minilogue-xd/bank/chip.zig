//! Z1 Chip's clocked pulse, NES triangle and VRC6 staircase on one board.
const d = @import("dsp.zig");

pub const spec = d.Spec{
    .name = "Z1 Chip",
    .params = .{ "Duty", "Bits", "Noise", "Fold", "Heat", "Sub" },
    .defaults = .{ 27, 42, 6, 10, 32, 22 },
    .shape = "Wave",
    .shift = "Clock",
    .what = "Morph pulse, stepped triangle and staircase saw through a clocked DAC.",
    .source = "src/synth/chip.zig",
};

pub const Voice = struct {
    phase: f32 = 0,
    sub: f32 = 0,
    due: f32 = 1,
    held: f32 = 0,
    board: f32 = 0,
    dc: f32 = 0,
    lfsr: u32 = 0x7fff,

    pub fn render(v: *Voice, step: f32, p: [8]f32, out: []i32) void {
        const duty = 0.5 - 0.375 * p[0];
        const bits: u5 = @intFromFloat(2.5 + 7 * p[1]);
        const levels: f32 = @floatFromInt((@as(u32, 1) << bits) - 1);
        const clock = @min(1, @max(2.25 * step, 1 / (1 + 8 * p[7] * p[7])));
        const slew = 0.87 - 0.64 * p[4];
        for (out) |*s| {
            if (v.due >= 1) {
                v.due -= 1;
                const shifted = d.wrap(v.phase + (1 - duty));
                const pulse = (d.saw(shifted, step) - d.saw(v.phase, step)) * (0.5 / (1 - duty));
                const q: u32 = @intFromFloat(d.wrap(v.phase + 0.75) * 32);
                const tri = @as(f32, @floatFromInt(if (q < 16) 15 - q else q - 16)) * (2.0 / 15.0) - 1;
                const stair: u32 = @intFromFloat(v.phase * 12);
                const saw = 1 - @as(f32, @floatFromInt(2 * stair + 1)) / 12;
                const wave = if (p[6] < 0.5) d.mix(pulse, tri, 2 * p[6]) else d.mix(tri, saw, 2 * p[6] - 1);
                const driven = wave * (1 + 2.25 * p[3]);
                const folded = 1 - @abs(4 * d.wrap(0.25 * driven + 0.25) - 2);
                const tap = (v.lfsr ^ (v.lfsr >> 1)) & 1;
                v.lfsr = (v.lfsr >> 1) | (tap << 14);
                const bit: f32 = if (v.lfsr & 1 == 1) 1 else -1;
                const x = d.mix(d.mix(wave, folded, 0.4 * p[3]), bit, 0.23 * p[2]);
                const code: i32 = @intFromFloat(x * levels + @as(f32, if (x < 0) -0.5 else 0.5));
                v.held = @as(f32, @floatFromInt(code)) / levels;
            }
            // The board and sub keep running between chip clock edges.
            v.board += slew * (v.held - v.board);
            v.dc += 0.0013 * (v.board - v.dc);
            s.* = d.q31(0.65 * (v.board - v.dc + 0.25 * p[5] * d.sine(v.sub)));
            v.due += clock;
            v.phase = d.wrap(v.phase + step);
            v.sub = d.wrap(v.sub + 0.5 * step);
        }
    }
};
