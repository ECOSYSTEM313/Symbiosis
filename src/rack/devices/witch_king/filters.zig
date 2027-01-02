//! Mono voicing for the same implicit circuit solvers as the vintage rack.
//! Levels and compensation are musical settings, pending hardware measurements.
const std = @import("std");
const analog = @import("analog");
const vcf = analog.vcf;
const all = analog.wide.all;
const Cem = analog.cells.Cem3320;
const Half = analog.Half(8, 0.0833);
pub const diode_caps_nf = analog.parts.diode_caps_nf;

const Core = union(enum) {
    diode: vcf.Diodes,
    ladder: vcf.Ladder,
    ota: vcf.Stages,
    cells: Cem,
};

pub const Filter = struct {
    core: Core = .{ .diode = .{} },
    up: Half = .{},
    down: Half = .{},
    last_g: f32 = -1,
    ratio: f32 = diode_caps_nf[1] / diode_caps_nf[0],
    pace: f32 = 1,
    dc: f32 = 0,

    /// First capacitor and the three equal upper capacitors, in nF. A swap
    /// leaves charge history intact. Restrict swaps to the tuning range.
    pub fn setCaps(self: *Filter, first_nf: f32, rest_nf: f32) void {
        const rest = @min(68, @max(15, rest_nf));
        self.ratio = rest / @min(68, @max(10, first_nf));
        self.pace = diode_caps_nf[1] / rest;
    }

    pub fn tick(self: *Filter, mode: usize, input: f32, hz: f32, resonance: f32, drive: f32, rate: f32) f32 {
        const r = @min(1, @max(0, resonance));
        const d = @min(1, @max(0, drive));
        const x = @min(2, @max(-2, input));
        const fc = @min(0.42 * rate, @max(8, hz));
        const boost = 1 + 5 * d * d;
        const y = switch (mode) {
            1 => blk: {
                if (self.core != .ladder) self.core = .{ .ladder = .{ .bass = 0.46 } };
                break :blk self.run(vcf.Ladder, &self.core.ladder, x, fc, r, boost, rate, 0.30, 1);
            },
            2 => blk: {
                if (self.core != .ota) self.core = .{ .ota = .{} };
                break :blk self.run(vcf.Stages, &self.core.ota, x, fc, r, boost, rate, 0.20, 1 + 1.3 * r);
            },
            3 => blk: {
                if (self.core != .cells) self.core = .{ .cells = .{ .bass = 0.16 } };
                break :blk self.run(Cem, &self.core.cells, x, fc, r, boost, rate, Cem.full * 1.5, 1 + 0.45 * r);
            },
            else => blk: {
                if (self.core != .diode) self.core = .{ .diode = .{} };
                self.core.diode.first_ratio = self.ratio;
                break :blk self.run(vcf.Diodes, &self.core.diode, x, fc * self.pace, r, boost, rate, 0.35, 1 + 5 * r);
            },
        };
        // AC-couple the output of the asymmetric cells before the VCA.
        self.dc += (y - self.dc) * (std.math.tau * 7 / rate);
        const out = y - self.dc;
        return out / @sqrt(1 + out * out * 0.45);
    }

    // Mono up/down conversion brackets the shared SIMD models. Each sample
    // uses the same two solver steps and interpolated cutoff at every rate.
    fn run(self: *Filter, comptime Model: type, core: *Model, x: f32, hz: f32, r: f32, boost: f32, rate: f32, ref: f32, compensation: f32) f32 {
        const control = vcf.Control{ .rate = rate * 2, .k = all(r * Model.top) };
        const goal = analog.wide.tune(all(hz), control.rate)[0] * Model.bend;
        if (self.last_g < 0) self.last_g = goal;
        const tuning = [2]f32{ (self.last_g + goal) * 0.5, goal };
        self.last_g = goal;
        var result: [2]f32 = undefined;
        for (self.up.up(x * ref * boost), tuning, &result) |sample, g, *y| {
            y.* = core.tick(all(@floatCast(sample)), all(g), &control)[0];
            if (Model == Cem) {
                // Adjacent inverting cells give a bandpass tap. Feed a little
                // of it into the output without disturbing the feedback solve.
                y.* += 0.65 * r * (core.s.y[1][0] + core.s.y[2][0]);
            }
        }
        return @as(f32, @floatCast(self.down.tick(result[0], result[1]))) * compensation / (ref * @sqrt(boost));
    }
};

fn level(filter: Filter, mode: usize, cutoff: f32, hz: f32, resonance: f32, drive: f32) f32 {
    var f = filter;
    var energy: f32 = 0;
    for (0..4800) |i| {
        const x = @sin(@as(f32, @floatFromInt(i)) * std.math.tau * hz / 48000);
        const y = f.tick(mode, 0.25 * x, cutoff, resonance, drive, 48000);
        if (i >= 2400) energy += y * y;
    }
    return @sqrt(energy / 2400);
}

test "Witch King four distinct lowpasses respond to cutoff, resonance and drive" {
    var levels: [4]f32 = undefined;
    for (0..4) |mode| {
        const pass = level(.{}, mode, 2200, 160, 0, 0);
        const stop = level(.{}, mode, 2200, 8000, 0, 0);
        const dry = level(.{}, mode, 2200, 2200, 0, 0);
        const resonant = level(.{}, mode, 2200, 2200, 0.85, 0);
        const bass = level(.{}, mode, 300, 80, 0.8, 0.5);
        const drive = level(.{}, mode, 2200, 160, 0, 1);
        for (levels[0..mode]) |other| try std.testing.expect(@abs(resonant - other) > 0.01);
        levels[mode] = resonant;
        try std.testing.expect(bass > 0.04);
        try std.testing.expect(pass > 0.04 and stop < 0.08 * pass);
        try std.testing.expect(resonant > dry * 1.5);
        try std.testing.expect(drive > pass * 1.1);
    }
}

test "Witch King C18 substitution affects only the diode ladder" {
    var custom = Filter{};
    custom.setCaps(33, 33);
    const ref = level(.{}, 0, 1200, 1200, 0.75, 0);
    const modified = level(custom, 0, 1200, 1200, 0.75, 0);
    try std.testing.expect(@abs(modified - ref) > 0.03 * ref);
    try std.testing.expectEqual(level(.{}, 2, 1200, 1200, 0.75, 0), level(custom, 2, 1200, 1200, 0.75, 0));
}

test "Witch King stays bounded at maximum drive and resonance across rate and part changes" {
    for ([_]f32{ 32000, 48000, 96000 }) |rate| {
        var f = Filter{};
        for (0..4) |mode| {
            for (0..4096) |i| {
                f.setCaps(if (i % 128 < 64) 10 else 68, if (i % 96 < 48) 15 else 68);
                const x: f32 = if (i % 27 < 13) -1 else 1;
                const y = f.tick(mode, x, if (i % 512 < 256) 30 else rate, 1, 1, rate);
                try std.testing.expect(std.math.isFinite(y) and @abs(y) < 1.5);
            }
        }
    }
}
