//! North Tuner measures audio without changing its pitch or delaying the signal.
//! Its pitch jack follows the oscillator. Its error jack follows the chosen target.
const std = @import("std");
const Wide = @import("wide").Value;
const sig = @import("signal.zig");
const Module = @import("module.zig");
const dsp = @import("fx").dsp;
const Detector = @import("starling").Tuner;
const Tuner = @This();

const Preset = struct { name: []const u8, keys: []const u7 };
pub const presets = [_]Preset{
    .{ .name = "Chromatic", .keys = &.{} },
    .{ .name = "Guitar", .keys = &.{ 40, 45, 50, 55, 59, 64 } },
    .{ .name = "Drop D", .keys = &.{ 38, 45, 50, 55, 59, 64 } },
    .{ .name = "DADGAD", .keys = &.{ 38, 45, 50, 55, 57, 62 } },
    .{ .name = "Open G", .keys = &.{ 38, 43, 50, 55, 59, 62 } },
    .{ .name = "Open D", .keys = &.{ 38, 45, 50, 54, 57, 62 } },
    .{ .name = "7 string", .keys = &.{ 35, 40, 45, 50, 55, 59, 64 } },
    .{ .name = "Bass", .keys = &.{ 28, 33, 38, 43 } },
    .{ .name = "Bass 5", .keys = &.{ 23, 28, 33, 38, 43 } },
    .{ .name = "Bass 6", .keys = &.{ 23, 28, 33, 38, 43, 48 } },
    .{ .name = "Ukulele", .keys = &.{ 67, 60, 64, 69 } },
    .{ .name = "Violin", .keys = &.{ 55, 62, 69, 76 } },
    .{ .name = "Cello", .keys = &.{ 36, 43, 50, 57 } },
};
const names = blk: {
    var a: [presets.len][]const u8 = undefined;
    for (presets, &a) |p, *v| v.* = p.name;
    break :blk a;
};
pub const target = 1;
pub const offset = 8;
pub const targets = blk: {
    @setEvalBranchQuota(100000);
    const pitches = [_][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
    var a: [111 - offset + 1][]const u8 = undefined;
    a[0] = "Auto";
    for (a[1..], offset + 1..) |*v, k| v.* = std.fmt.comptimePrint("{s}{d}", .{ pitches[k % 12], @as(i32, k / 12) - 1 });
    break :blk a;
};
pub const about = Module.Descriptor{
    .name = "North Tuner",
    .what = "Chromatic tuner",
    .words = "pitch tuning meter cents hertz guitar bass modular synth oscillator strings violin cello ukulele frequency intonation",
    .in = &.{.{ .name = "In", .type = .audio }},
    .out = &.{ .{ .name = "Out", .type = .audio }, .{ .name = "Pitch", .type = .cv }, .{ .name = "Gate", .type = .cv }, .{ .name = "Error", .type = .cv } },
    .params = &.{
        dsp.choice("TUNING", &names, 0),
        dsp.choice("TARGET", &targets, 0),
        dsp.tenths("A4 HZ", 4000, 4800, 4400),
        dsp.range("GATE DB", -90, -20, -60),
        dsp.choice("INPUT", &.{ "Auto", "Left", "Right", "Mid" }, 0),
        dsp.choice("OUTPUT", &.{ "Through", "Mute" }, 0),
    },
};
pub const Settings = struct {
    tuning: usize = 0,
    lock: u7 = 0,
    a4: f32 = 440,
    pub fn of(m: *const Module) Settings {
        return .{ .tuning = @intCast(m.nearest(0)), .lock = @intCast(m.nearest(target)), .a4 = m.heard(2) * 0.1 };
    }
    pub fn frequency(s: Settings, key: u7) f32 {
        return s.a4 * @exp2((@as(f32, @floatFromInt(key)) - 69) / 12);
    }
    pub fn note(s: Settings, hz: f32) ?u7 {
        if (s.lock != 0) return s.lock + offset;
        if (hz <= 0) return null;
        const pitch = 69 + 12 * @log2(hz / s.a4);
        const keys = presets[s.tuning].keys;
        if (keys.len == 0) return @intFromFloat(std.math.clamp(@round(pitch), offset + 1, 111));
        var key = keys[0];
        for (keys[1..]) |k| {
            if (@abs(pitch - @as(f32, @floatFromInt(k))) < @abs(pitch - @as(f32, @floatFromInt(key)))) key = k;
        }
        return key;
    }
    pub fn cents(s: Settings, hz: f32) f32 {
        if (hz <= 0) return 0;
        return 1200 * @log2(hz / s.frequency(s.note(hz).?));
    }
};

pub const Reading = packed struct { hz: f32 = 0, level: f32 = 0 };
detector: Detector,
shown: Wide(u64) = .init(0),
dirty: std.atomic.Value(bool) = .init(false),
gain: f32 = -1,
step: f32,
side: usize = 0,
energy: sig.Pair = @splat(0),
weight: f32,
source: i32 = -1,
pitch: f32 = 0,

pub fn create(alloc: std.mem.Allocator, rate: f32) !*Tuner {
    const t = try alloc.create(Tuner);
    t.* = .{ .detector = .init(rate), .step = 1 / (rate * 0.005), .weight = 1 - @exp(-1 / (0.012 * rate)) };
    return t;
}
pub fn reading(t: *const Tuner) Reading {
    return @bitCast(t.shown.load(.acquire));
}
fn publish(t: *Tuner) void {
    const value = Reading{ .hz = t.detector.hz, .level = t.detector.level };
    const bits: u64 = @bitCast(value);
    if (t.shown.swap(bits, .release) != bits) t.dirty.store(true, .release);
}
pub fn process(t: *Tuner, m: *Module, in: *const Module.Inputs, from: usize, to: usize) void {
    const off = m.off.load(.monotonic);
    const source = if (off) -1 else m.nearest(4);
    if (t.source != source or (from == 0 and in.rewired)) {
        t.source = source;
        t.detector.clear();
        t.energy = @splat(0);
        t.pitch = 0;
        t.publish();
    }
    const set = Settings.of(m);
    const threshold = dsp.linear(m.heard(3));
    const gain: f32 = if (!off and m.nearest(5) == 1) 0 else 1;
    if (t.gain < 0) t.gain = gain;
    var err = set.cents(t.detector.hz);
    for (from..to) |i| {
        const x = Module.finite(in.sum(0, i));
        // The five millisecond fade lands exactly at silence or unity.
        t.gain += std.math.clamp(gain - t.gain, -t.step, t.step);
        m.out[0].audio.data[0][i] = x * sig.both(t.gain);
        if (!off) {
            const sample = switch (source) {
                1 => x[0],
                2 => x[1],
                3 => (x[0] + x[1]) * 0.5,
                else => blk: {
                    // Choose a stable side even when stereo is out of phase.
                    t.energy += (x * x - t.energy) * sig.both(t.weight);
                    if (t.energy[1] > 2 * t.energy[0]) t.side = 1 else if (t.energy[0] > 2 * t.energy[1]) t.side = 0;
                    break :blk if (t.side == 0) x[0] else x[1];
                },
            };
            if (t.detector.push(sample, threshold)) {
                if (t.detector.hz > 0) t.pitch = 0.75 + @log2(t.detector.hz / 440);
                err = set.cents(t.detector.hz);
                t.publish();
            }
        }
        m.out[1].cv.data[0][i] = t.pitch;
        m.out[2].cv.data[0][i] = if (t.detector.hz > 0) 1 else 0;
        m.out[3].cv.data[0][i] = std.math.clamp(err / 50, -1, 1);
    }
}
