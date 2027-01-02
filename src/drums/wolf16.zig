//! Wolf 16, a sampler that squeezes its sounds into four bits per sample, as a
//! console from the nineties does.
//! Ported from github.com/deastrobooking/Wolf-16-Sampler, which is a drum with
//! one voice. `trigger` plays it like that. The first sound is the one it starts
//! with. Seven more sounds, Grain's fifteen drums and ONE SHOT are available
//! here. `press` gives the keys of a keyboard their pitch and a voice each.
//! Its echo and its reverb are an effect of their own.
//! LOOP, TOUCH and the `Pack`, which puts many sounds across the keys, are new too.
//! MODEL chooses the machine the sound seems to come from, and `Cue` lets a
//! tracker say for one hit where the sound begins and which way it runs.
const std = @import("std");
const grain = @import("grain").project;
const Control = @import("control.zig");
const math = @import("math.zig");
const Random = math.Random;
const share = Control.share;
const Self = @This();
const pi: f32 = std.math.pi;
const tau: f32 = std.math.tau;
/// The left and the right side.
const Pair = @Vector(2, f32);
fn both(x: f32) Pair {
    return @splat(x);
}

/// Keep the user sound at 8 in saved kits.
pub const Source = enum(i32) {
    init_wolf,
    snare,
    closed_hat,
    open_hat,
    clap,
    tom,
    bell,
    howl,
    own,
    grain_kick,
    grain_snare,
    grain_clap,
    grain_rim,
    grain_closed_hat,
    grain_open_hat,
    grain_maracas,
    grain_cymbal,
    grain_low_tom,
    grain_mid_tom,
    grain_hi_tom,
    grain_cowbell,
    grain_low_conga,
    grain_hi_conga,
    grain_claves,
};
/// How a machine holds a sound and reads it back. Console is the four bit blocks
/// that Wolf 16 began with. The other machines are original designs that
/// use techniques from vintage samplers. Keep the first six indices stable.
pub const Model = enum(i32) { console, clean, home, beat, rack, early, studio, punch, pocket, variable, snap };
/// What happens where the sound would end, for as long as it is held.
pub const Loop = enum(i32) { off, forward, swing };
/// What a tracker asks of one hit, over what the knobs say.
pub const Cue = struct {
    /// In percent of the sound. Zero leaves it to START.
    offset: u8 = 0,
    /// The other way round from what REVERSE says.
    backwards: bool = false,
    /// Nobody will let go of it, so it does not go round in a loop.
    once: bool = false,
    semitones: i8 = 0,
};
/// The rate of the memory of the drum machine.
const beat_rate = 26040;
const native_count = @backingInt(Source.own);
const grain_start = @backingInt(Source.grain_kick);
const sources = std.enums.values(Source).len;
const kit = grain.factory[6..];
const sounds = blk: {
    var labels: [sources][]const u8 = undefined;
    labels[0..grain_start].* = .{ "Init wolf", "Snare", "Closed hat", "Open hat", "Clap", "Tom", "Bell", "Howl", "Own sample" };
    for (labels[grain_start..], grain.names[0..kit.len]) |*label, name| label.* = "G " ++ name;
    break :blk labels;
};
pub const Filter = enum(i32) { low, band, high, notch, peak, off };
pub const Parameters = struct {
    source: Source = .init_wolf,
    tune: f32 = 0,
    start: f32 = 0,
    end: f32 = 1,
    reverse: i32 = 0,
    one_shot: i32 = 1,
    attack: f32 = 0,
    decay: f32 = 580,
    sustain: f32 = 0,
    release: f32 = 80,
    drop: f32 = 0.32,
    cutoff: f32 = 0.86,
    resonance: f32 = 0.12,
    drive: f32 = 0.18,
    fold: f32 = 0,
    bits: f32 = 16,
    crush: f32 = 0,
    pan: f32 = 0,
    output: f32 = 0.82,
    model: Model = .console,
    loop: Loop = .off,
    loop_from: f32 = 0,
    loop_to: f32 = 1,
    loop_fade: f32 = 0.1,
    touch: f32 = 0.25,
    filter_mode: Filter = .low,
    filter_env: f32 = 0,
};
pub const controls = [_]Control{
    .{ .field = "source", .name = "SOUND", .labels = &sounds, .initial = 0 },
    .{ .field = "tune", .name = "TUNE", .min = -240, .max = 240, .initial = 0, .per = 10, .digits = 1 },
    .{ .field = "start", .name = "START", .max = 98, .initial = 0 },
    .{ .field = "end", .name = "END", .min = 2, .initial = 100 },
    .{ .field = "reverse", .name = "REVERSE", .labels = &.{ "Off", "On" }, .initial = 0 },
    .{ .field = "one_shot", .name = "ONE SHOT", .labels = &.{ "Off", "On" }, .initial = 1 },
    .{ .field = "attack", .name = "ATTACK", .max = 500, .initial = 0, .per = 1 },
    .{ .field = "decay", .name = "DECAY", .min = 8, .max = 5000, .initial = 580, .per = 1, .log = true },
    share("sustain", "SUSTAIN", 0),
    .{ .field = "release", .name = "RELEASE", .min = 3, .max = 3000, .initial = 80, .per = 1, .log = true },
    share("drop", "DROP", 32),
    share("cutoff", "CUTOFF", 86),
    share("resonance", "RESO", 12),
    share("drive", "DRIVE", 18),
    share("fold", "FOLD", 0),
    .{ .field = "bits", .name = "BITS", .min = 4, .max = 16, .initial = 16, .per = 1 },
    share("crush", "CRUSH", 0),
    .{ .field = "pan", .name = "PAN", .min = -100, .initial = 0 },
    share("output", "OUTPUT", 82),
    .{ .field = "model", .name = "MODEL", .labels = &.{ "Console 4", "Clean 16", "Home 8", "Beat 12", "Rack 12", "Early 8", "Studio 16", "Punch 12", "Pocket 8", "Variable", "Snap 8" }, .initial = 0 },
    .{ .field = "loop", .name = "LOOP", .labels = &.{ "Off", "Forward", "To and fro" }, .initial = 0 },
    .{ .field = "loop_from", .name = "L FROM", .max = 990, .initial = 0, .per = 1000, .digits = 1 },
    .{ .field = "loop_to", .name = "L TO", .min = 10, .max = 1000, .initial = 1000, .per = 1000, .digits = 1 },
    share("loop_fade", "L FADE", 10),
    share("touch", "TOUCH", 25),
    .{ .field = "filter_mode", .name = "FILTER", .initial = 0, .labels = &.{ "Low", "Band", "High", "Notch", "Peak", "Off" } },
    .{ .field = "filter_env", .name = "FILTER ENV", .min = -100, .initial = 0 },
};

/// Space to synthesize one original Wolf sound.
const room = 26000;
pub const Sample = struct {
    /// As Console holds it, in four bit blocks.
    data: []const i16 = &.{},
    /// As it came, in sixteen bits, for the other models. Where only the blocks
    /// were kept, it is `data`.
    clean: []const i16 = &.{},
    rate: f32 = 44100,
    /// How far it swings, for a picture of it.
    outline: [200]u8 = @splat(0),
    /// The right side, just as long, if both are not the same.
    right: ?*const Sample = null,

    /// Its frames in sixteen bits, of the side that is louder, for whoever listens to one.
    pub fn louder(s: *const Sample) []const i16 {
        const x = s.right orelse return s.clean;
        var level: [2]u64 = @splat(0);
        for (s.clean, x.clean) |a, b| {
            level[0] += @abs(@as(i32, a));
            level[1] += @abs(@as(i32, b));
        }
        return if (level[1] > level[0]) x.clean else s.clean;
    }
    fn init(data: []const i16, rate: f32) Sample {
        var s = Sample{ .data = data, .clean = data, .rate = rate };
        const n = s.outline.len;
        for (&s.outline, 0..) |*y, i| {
            const from = data.len * i / n;
            var most: u32 = 0;
            for (data[from..@max(@min(data.len, from + 1), data.len * (i + 1) / n)]) |x| most = @max(most, @abs(@as(i32, x)));
            y.* = @intCast(@min(255, most >> 7));
        }
        return s;
    }
    fn at(s: *const Sample, i: i32) f32 {
        return @as(f32, @floatFromInt(s.data[@intCast(std.math.clamp(i, 0, @as(i32, @intCast(s.data.len)) - 1))])) / 32768;
    }
    /// One frame of the sound as it came.
    fn whole(s: *const Sample, i: i32) f32 {
        return @as(f32, @floatFromInt(s.raw(i))) / 32768;
    }
    fn raw(s: *const Sample, i: i32) i16 {
        return s.clean[@intCast(std.math.clamp(i, 0, @as(i32, @intCast(s.clean.len)) - 1))];
    }
    /// On a curve through four samples.
    fn read(s: *const Sample, position: f64) f32 {
        const i: i32 = @intFromFloat(@floor(position));
        const f: f32 = @floatCast(position - @floor(position));
        if (i < 1 or i + 2 >= s.data.len) return curve(.{ s.at(i - 1), s.at(i), s.at(i + 1), s.at(i + 2) }, f);
        const x: @Vector(4, f32) = @floatFromInt(@as(@Vector(4, i16), s.data[@intCast(i - 1)..][0..4].*));
        return curve(x / @as(@Vector(4, f32), @splat(32768)), f);
    }
    fn curve(x: [4]f32, f: f32) f32 {
        const g = f * f;
        const h = g * f;
        return x[0] * (-0.5 * f + g - 0.5 * h) + x[1] * (1 - 2.5 * g + 1.5 * h) + x[2] * (0.5 * f + 2 * g - 1.5 * h) + x[3] * (-0.5 * g + 0.5 * h);
    }
    fn linear(s: *const Sample, position: f64) f32 {
        const i: i32 = @intFromFloat(@floor(position));
        const f: f32 = @floatCast(position - @floor(position));
        const a = s.whole(i);
        return a + (s.whole(i + 1) - a) * f;
    }
    /// Between the frames, without what is too high for the output: each step of it covers
    /// `speed` frames. At a whole frame and a speed of one this is that frame, bit by bit.
    fn smooth(s: *const Sample, position: f64, speed: f64) Pair {
        const i: i32 = @intFromFloat(@floor(position));
        const f: f32 = @floatCast(position - @floor(position));
        if (f == 0 and speed <= 1) return .{ s.whole(i), (s.right orelse s).whole(i) };
        var weights: [2 * Reader.most]f32 = undefined;
        const taps = Reader.weigh(f, @floatCast(speed), &weights);
        const left = s.sum(i, weights[0..taps]);
        return .{ left, if (s.right) |x| x.sum(i, weights[0..taps]) else left };
    }
    /// The frames around this one, each as strong as its weight.
    fn sum(s: *const Sample, i: i32, weights: []const f32) f32 {
        @setFloatMode(.optimized);
        const half: i32 = @intCast(weights.len / 2);
        const first = i + 1 - half;
        var edge: [2 * Reader.most]i16 = undefined;
        const frames = if (first >= 0 and i + half < s.clean.len) s.clean[@intCast(first)..][0..weights.len] else blk: {
            const last: i32 = @intCast(s.clean.len - 1);
            for (edge[0..weights.len], 0..) |*x, k| x.* = s.clean[@intCast(std.math.clamp(first + @as(i32, @intCast(k)), 0, last))];
            break :blk edge[0..weights.len];
        };
        var all: Reader.Lanes = @splat(0);
        var k: usize = 0;
        while (k < weights.len) : (k += Reader.wide) all += @as(Reader.Lanes, weights[k..][0..Reader.wide].*) * @as(Reader.Lanes, @floatFromInt(@as(@Vector(Reader.wide, i16), frames[k..][0..Reader.wide].*)));
        return @reduce(.Add, all) / 32768;
    }
    /// The same from both sides of a sound that has two.
    pub fn hear(s: *const Sample, converter: *const Converter, position: f64, speed: f64) Pair {
        if (converter.model == .clean) return s.smooth(position, speed);
        const left = s.fetch(converter, position, speed);
        return .{ left, if (s.right) |x| x.fetch(converter, position, speed) else left };
    }
    /// What the converter of a model gives for this place.
    fn fetch(s: *const Sample, converter: *const Converter, position: f64, speed: f64) f32 {
        const i: i32 = @intFromFloat(@floor(position));
        const f: f32 = @floatCast(position - @floor(position));
        switch (converter.model) {
            .console => return s.read(position),
            .clean => return s.smooth(position, speed)[0],
            // Eight bits, and each frame is held until the next.
            .home => return steps(s.whole(i), 8),
            // Memory at a low rate, and pitch by leaving frames out or saying
            // them twice.
            .beat => {
                const per = @as(f64, s.rate) / beat_rate;
                return steps(s.whole(@intFromFloat(@floor(@floor(position / per) * per))), 12);
            },
            .rack => return steps(s.whole(i) + (s.whole(i + 1) - s.whole(i)) * f, 12),
            // Eight bits that are finer where the sound is quiet.
            .early => return Curved.at(s.raw(i)),
            .studio, .punch, .pocket, .variable, .snap => return converter.read(s, position),
        }
    }
    fn steps(x: f32, bits: u4) f32 {
        const n: f32 = @floatFromInt(@as(i32, 1) << (bits - 1));
        return std.math.clamp(@round(x * n) / n, -1, 1 - 1 / n);
    }
};
/// What Clean reads its sounds with: a sine over its angle, ended by the window of Kaiser.
/// All samplers share the weights that this gives the frames around a place.
pub const Reader = struct {
    const zeros = 12;
    /// Frames on each side at most, which is enough for three octaves up.
    pub const most = 96;
    const octaves = 3;
    const fine = 256;
    pub const wide = 8;
    pub const Lanes = @Vector(wide, f32);
    /// The higher a sound plays, the less of its treble may pass. So many steps are in an
    /// octave, and each one has its own weights, for some places between two frames.
    const each = 16;
    const Bank = struct { taps: usize, places: usize, rows: []const f32 };
    var banks: [octaves * each + 1]Bank = undefined;
    var store: [total]f32 = undefined;
    const total = blk: {
        var n: usize = 0;
        for (0..octaves * each + 1) |i| {
            const s = shape(i);
            n += s.taps * (s.places + 1);
        }
        break :blk n;
    };
    fn passOf(i: usize) f64 {
        const part: f64 = @floatFromInt(i % each);
        return 1 / (@as(f64, @floatFromInt(@as(u32, 1) << @intCast(i / each))) * (1 + part / each));
    }
    fn shape(i: usize) struct { taps: usize, places: usize } {
        const pass = passOf(i);
        return .{ .taps = 2 * 4 * @as(usize, @intFromFloat(@ceil(zeros / 4 / pass))), .places = @intFromFloat(@ceil(fine * pass)) };
    }
    /// Once, before anything sounds.
    fn build() void {
        const top = bessel(8);
        var at: usize = 0;
        for (&banks, 0..) |*b, i| {
            const s = shape(i);
            const rows = store[at..][0 .. s.taps * (s.places + 1)];
            at += rows.len;
            for (0..s.places + 1) |place| {
                const row = rows[place * s.taps ..][0..s.taps];
                var all: f64 = 0;
                for (row, 0..) |*y, k| {
                    const x = (math.fl(k) + 1 - math.fl(s.taps / 2) - math.fl(place) / math.fl(s.places)) * passOf(i);
                    const left = 1 - x * x / (zeros * zeros);
                    const h = if (left <= 0) 0 else (if (x == 0) 1 else math.sin(math.pi * x) / (math.pi * x)) * bessel(8 * @sqrt(left)) / top;
                    y.* = @floatCast(h);
                    all += h;
                }
                for (row) |*y| y.* = @floatCast(y.* / all);
            }
            b.* = .{ .taps = s.taps, .places = s.places, .rows = rows };
        }
    }
    fn bessel(x: f64) f64 {
        const y = x * x / 4;
        var sum: f64 = 1;
        var term: f64 = 1;
        for (1..24) |k| {
            term *= y / math.fl(k * k);
            sum += term;
        }
        return sum;
    }
    /// How strong each frame around a place `f` behind one is, when each step covers so
    /// many frames. Tells how many there are, always whole vectors.
    pub fn weigh(f: f32, speed: f32, out: *[2 * most]f32) usize {
        // The bits of a number are nearly its logarithm, straight between two octaves.
        const step = (@as(u32, @bitCast(std.math.clamp(speed, 1, 1 << octaves))) - 0x3f800000 + (1 << 19) - 1) >> 19;
        const b = &banks[step];
        const at = f * @as(f32, @floatFromInt(b.places));
        const i = @min(b.places - 1, @as(usize, @intFromFloat(at)));
        const share_of: Lanes = @splat(at - @as(f32, @floatFromInt(i)));
        const rows = b.rows[i * b.taps ..][0 .. 2 * b.taps];
        var k: usize = 0;
        while (k < b.taps) : (k += wide) {
            const x: Lanes = rows[k..][0..wide].*;
            const y: Lanes = rows[b.taps + k ..][0..wide].*;
            out[k..][0..wide].* = x + (y - x) * share_of;
        }
        return b.taps;
    }
};
/// The eight bits of Early, finer where the sound is quiet: the code of every frame there
/// can be, and what that gives.
const Curved = struct {
    var codes: [65536]u8 = undefined;
    var values: [256]f32 = undefined;
    fn build() void {
        for (&codes, 0..) |*c, i| {
            const x = @as(f32, @floatFromInt(@as(i16, @bitCast(@as(u16, @intCast(i)))))) / 32768;
            const code = Sample.steps(std.math.sign(x) * std.math.log1p(255 * @abs(x)) / std.math.log1p(@as(f32, 255)), 8);
            c.* = @intFromFloat(code * 128 + 128);
        }
        for (&values, 0..) |*y, i| {
            const code = (@as(f32, @floatFromInt(i)) - 128) / 128;
            y.* = std.math.sign(code) * (std.math.pow(f32, 256, @abs(code)) - 1) / 255;
        }
    }
    fn at(x: i16) f32 {
        return values[codes[@as(u16, @bitCast(x))]];
    }
};
/// A virtual recording clock in the sample's time base. Quantize the memory
/// before playback so a velocity change, reverse or retrigger reads the same
/// codes. A voice can visit any frame without building a resampled buffer.
pub const Converter = struct {
    model: Model,
    hz: f32 = 0,
    steps: f32 = 0,
    gain: f32 = 0,
    mismatch: f32 = 0,

    pub fn init(p: *const Parameters) Converter {
        const clock: f32, const ceiling: f32, const mismatch: f32 = switch (p.model) {
            .studio => .{ 44100, 16, 0.005 },
            .punch => .{ beat_rate, 12, 0.04 },
            .pocket => .{ 16000, 8, 0.075 },
            .variable => .{ 48000, 16, 0 },
            .snap => .{ 26000, 8, 0 },
            else => return .{ .model = p.model },
        };
        const crush = std.math.clamp(p.crush, 0, 1);
        return .{
            .model = p.model,
            // Increase clock period quadratically, down to a 4 kHz clock.
            .hz = clock / (1 + crush * crush * (clock / 4000 - 1)),
            .steps = @exp2(@round(std.math.clamp(p.bits, 4, ceiling)) - 1),
            .gain = 1 + 15 * std.math.clamp(p.drive, 0, 1),
            .mismatch = mismatch,
        };
    }
    fn capture(c: *const Converter, s: *const Sample, at: f64, interval: f64) f32 {
        var x = s.linear(at);
        // A triangular aperture rounds the top octave as the clock falls.
        // Retain some aliasing on purpose, particularly on cymbals.
        if (interval > 1) {
            const half = 0.5 * (interval - 1);
            x = 0.25 * (s.linear(at - half) + s.linear(at + half)) + 0.5 * x;
        }
        // Input amplifier with a soft knee. Unity gain is transparent.
        x = x * c.gain / (1 + (c.gain - 1) * @abs(x));
        // A drum machine with a bent converter: the drive is in front of the bend, so
        // it fills the coarse codes at the top and leaves the fine ones for the tail.
        if (c.model == .snap) {
            const fine = @as(f32, @floatFromInt(Curved.codes[@as(u16, @bitCast(@as(i16, @intFromFloat(std.math.clamp(x, -1, 1) * 32767))))])) - 128;
            const coarse = std.math.clamp(@round(fine * c.steps / 128), -c.steps, c.steps - 1);
            return Curved.values[@intFromFloat(coarse * 128 / c.steps + 128)];
        }
        const code = std.math.clamp(@round(x * c.steps), -c.steps, c.steps - 1);
        // Model a mismatch between the upper and lower four bits of a DAC
        // ladder. The resulting step error repeats at the carry boundaries.
        const low = code - 16 * @round(code / 16);
        return (code - low * c.mismatch) / c.steps;
    }
    fn read(c: *const Converter, s: *const Sample, position: f64) f32 {
        const interval = @max(1, @as(f64, s.rate) / c.hz);
        const address = position / interval;
        const at = @floor(address) * interval;
        const held = c.capture(s, at, interval);
        if (c.model != .studio) return held;
        const next_code = c.capture(s, at + interval, interval);
        return held + (next_code - held) * @as(f32, @floatCast(address - @floor(address)));
    }
};
/// Sixteen samples become nine bytes: a step size that they share, and four
/// bits for each.
pub const Squeezed = struct {
    pub const block = 9;
    pub fn size(samples: usize) usize {
        return (samples + 15) / 16 * block;
    }
    fn write(x: anytype, out: []u8) void {
        var from: usize = 0;
        for (0..size(x.len) / block) |k| {
            const part = x[from..@min(x.len, from + 16)];
            from += part.len;
            var most: i32 = 0;
            for (part) |v| most = @max(most, @as(i32, @intCast(@abs(whole(v)))));
            var shift: u5 = 0;
            while (shift < 12 and most > @as(i32, 7) << shift) shift += 1;
            const step: f32 = @floatFromInt(@as(i32, 1) << shift);
            const y = out[k * block ..][0..block];
            y.* = @splat(0);
            y[0] = @as(u8, shift) << 4 | @intFromBool(from == x.len);
            for (part, 0..) |v, i| {
                const four: i32 = @intFromFloat(std.math.clamp(@round(@as(f32, @floatFromInt(whole(v))) / step), -8, 7));
                y[1 + i / 2] |= @as(u8, @intCast(four & 15)) << (if (i % 2 == 0) 4 else 0);
            }
        }
    }
    /// Blocks made elsewhere can also build on the two samples before.
    pub fn read(bytes: []const u8, out: []i16) void {
        var last: i32 = 0;
        var older: i32 = 0;
        for (out, 0..) |*y, i| {
            const b = bytes[i / 16 * block ..][0..block];
            const pair = b[1 + i % 16 / 2];
            const four: i4 = @bitCast(@as(u4, @truncate(if (i % 2 == 0) pair >> 4 else pair)));
            const now = @as(i32, four) * (@as(i32, 1) << @intCast(@min(12, b[0] >> 4))) + switch (@as(u2, @truncate(b[0] >> 2))) {
                0 => 0,
                1 => @divTrunc(last * 15, 16),
                2 => @divTrunc(last * 61, 32) - @divTrunc(older * 15, 16),
                3 => @divTrunc(last * 115, 64) - @divTrunc(older * 13, 16),
            };
            older = last;
            last = std.math.clamp(now, -32768, 32767);
            y.* = @intCast(last);
        }
    }
    fn whole(v: anytype) i32 {
        if (@TypeOf(v) == i16) return v;
        return @intFromFloat(@round(std.math.clamp(v, -1, 1) * 32767));
    }
};
/// A sound that somebody loaded. It never changes.
pub const Own = struct {
    alloc: std.mem.Allocator,
    text: [48]u8 = undefined,
    letters: usize = 0,
    /// As the project keeps it.
    bytes: []u8,
    /// The sound in sixteen bits, two bytes each, or nothing where only the
    /// blocks are known.
    pcm: []u8 = &.{},
    sample: Sample,
    /// The first frame of its loop and the one after the last, if the file knows one.
    loop: ?[2]u32 = null,
    /// Main thread: how many have it.
    refs: u32 = 1,
    /// The right side of a sound that has two. This one is the left.
    right: ?*Own = null,

    pub const longest = 1_500_000;
    pub const seconds = 30;
    pub const slowest = 1000;
    pub const fastest = 768_000;

    /// From a sound of one channel, which ends where there is no more room.
    pub fn init(alloc: std.mem.Allocator, title: []const u8, rate: u32, x: []const f32) !*Own {
        const part = x[0..@min(x.len, longest, @as(usize, rate) * seconds)];
        const bytes = try alloc.alloc(u8, Squeezed.size(part.len));
        defer alloc.free(bytes);
        Squeezed.write(part, bytes);
        const pcm = try alloc.alloc(u8, 2 * part.len);
        defer alloc.free(pcm);
        for (part, 0..) |v, i| std.mem.writeInt(i16, pcm[2 * i ..][0..2], @intCast(Squeezed.whole(v)), .little);
        const own = try restore(alloc, title, rate, part.len, bytes);
        errdefer own.destroy();
        try own.keep(pcm);
        return own;
    }
    /// Only its sixteen bits, for an instrument of many long sounds that has no use for the
    /// blocks. It takes less than a third of the memory.
    pub fn light(alloc: std.mem.Allocator, title: []const u8, rate: u32, left: []const f32, right: []const f32) !*Own {
        const n = @min(left.len, right.len, longest, @as(usize, rate) * seconds);
        const own = try plain(alloc, title, rate, left[0..n]);
        errdefer own.destroy();
        if (!std.mem.eql(f32, left[0..n], right[0..n])) try own.join(try plain(alloc, title, rate, right[0..n]));
        return own;
    }
    fn plain(alloc: std.mem.Allocator, title: []const u8, rate: u32, x: []const f32) !*Own {
        if (x.len < 8 or rate < slowest or rate > fastest) return error.NotASound;
        const own = try alloc.create(Own);
        errdefer alloc.destroy(own);
        const data = try alloc.alloc(i16, x.len);
        for (data, x) |*y, v| y.* = @intCast(Squeezed.whole(if (std.math.isFinite(v)) v else 0));
        own.* = .{ .alloc = alloc, .bytes = &.{}, .sample = .init(data, @floatFromInt(rate)) };
        own.call(title);
        return own;
    }
    /// From both sides. If they are the same, it is a sound of one.
    pub fn pair(alloc: std.mem.Allocator, title: []const u8, rate: u32, left: []const f32, right: []const f32) !*Own {
        const own = try init(alloc, title, rate, left);
        errdefer own.destroy();
        if (!std.mem.eql(f32, left, right)) try own.join(try init(alloc, title, rate, right));
        return own;
    }
    /// Takes the right side, also if it does not fit.
    pub fn join(own: *Own, right: *Own) !void {
        if (own.right != null or right.right != null or right.sample.data.len != own.sample.data.len or right.sample.rate != own.sample.rate) {
            right.destroy();
            return error.NotASound;
        }
        own.right = right;
        own.sample.right = &right.sample;
        for (&own.sample.outline, right.sample.outline) |*a, b| a.* = @max(a.*, b);
    }
    /// The same sound once more, which shares nothing with this one.
    pub fn copy(own: *const Own, alloc: std.mem.Allocator) !*Own {
        const x = try restore(alloc, own.name(), @intFromFloat(own.sample.rate), own.sample.data.len, own.bytes);
        errdefer x.destroy();
        x.loop = own.loop;
        if (own.pcm.len > 0) try x.keep(own.pcm);
        if (own.right) |y| try x.join(try y.copy(alloc));
        return x;
    }
    /// From sixteen bits, two bytes each, as a pack is kept.
    pub fn whole(alloc: std.mem.Allocator, title: []const u8, rate: u32, pcm: []const u8) !*Own {
        if (pcm.len % 2 != 0 or pcm.len / 2 < 8 or pcm.len / 2 > longest) return error.NotASound;
        const x = try alloc.alloc(i16, pcm.len / 2);
        defer alloc.free(x);
        for (x, 0..) |*y, i| y.* = std.mem.readInt(i16, pcm[2 * i ..][0..2], .little);
        const bytes = try alloc.alloc(u8, Squeezed.size(x.len));
        defer alloc.free(bytes);
        Squeezed.write(x, bytes);
        const own = try restore(alloc, title, rate, x.len, bytes);
        errdefer own.destroy();
        try own.keep(pcm);
        return own;
    }
    pub fn retain(own: *Own) *Own {
        own.refs += 1;
        return own;
    }
    /// An independent sound cut at sample boundaries. Only the console's
    /// four-bit blocks need repacking. Keep every original PCM bit.
    pub fn region(own: *const Own, alloc: std.mem.Allocator, title: []const u8, first: usize, end: usize) !*Own {
        if (end > own.sample.clean.len or end -| first < 8) return error.NotASound;
        const bytes = try alloc.alloc(u8, Squeezed.size(end - first));
        defer alloc.free(bytes);
        Squeezed.write(own.sample.clean[first..end], bytes);
        const part = try restore(alloc, title, @intFromFloat(own.sample.rate), end - first, bytes);
        errdefer part.destroy();
        if (own.pcm.len > 0) try part.keep(own.pcm[2 * first .. 2 * end]);
        if (own.right) |x| try part.join(try x.region(alloc, title, first, end));
        return part;
    }
    /// Takes the sixteen bits of the same sound, as a project has kept them.
    pub fn keep(own: *Own, pcm: []const u8) !void {
        const n = own.sample.data.len;
        if (pcm.len != 2 * n or own.pcm.len > 0) return error.NotASound;
        const kept = try own.alloc.dupe(u8, pcm);
        errdefer own.alloc.free(kept);
        const clean = try own.alloc.alloc(i16, n);
        for (clean, 0..) |*y, i| y.* = std.mem.readInt(i16, pcm[2 * i ..][0..2], .little);
        own.pcm = kept;
        own.sample.clean = clean;
    }
    /// From squeezed bytes, which can come from anywhere.
    pub fn restore(alloc: std.mem.Allocator, called: []const u8, rate: u32, samples: usize, bytes: []const u8) !*Own {
        if (samples < 8 or samples > longest or bytes.len != Squeezed.size(samples) or rate < slowest or rate > fastest) return error.NotASound;
        const own = try alloc.create(Own);
        errdefer alloc.destroy(own);
        const kept = try alloc.dupe(u8, bytes);
        errdefer alloc.free(kept);
        const data = try alloc.alloc(i16, samples);
        Squeezed.read(kept, data);
        own.* = .{ .alloc = alloc, .bytes = kept, .sample = .init(data, @floatFromInt(rate)) };
        own.call(called);
        return own;
    }
    fn call(own: *Own, called: []const u8) void {
        const title = if (called.len > 0 and std.unicode.utf8ValidateSlice(called)) called else "Sample";
        // As many whole letters as there is room for.
        var n: usize = 0;
        while (n < title.len) {
            const more = std.unicode.utf8ByteSequenceLength(title[n]) catch break;
            if (n + more > @min(title.len, own.text.len)) break;
            n += more;
        }
        @memcpy(own.text[0..n], title[0..n]);
        own.letters = n;
    }
    pub fn destroy(own: *Own) void {
        own.refs -= 1;
        if (own.refs > 0) return;
        if (own.right) |x| x.destroy();
        if (own.pcm.len > 0) {
            own.alloc.free(own.sample.clean);
            own.alloc.free(own.pcm);
        }
        own.alloc.free(own.sample.data);
        own.alloc.free(own.bytes);
        own.alloc.destroy(own);
    }
    pub fn name(own: *const Own) []const u8 {
        return own.text[0..own.letters];
    }
};
/// One sound of a pack, and the keys and strengths that it is there for.
pub const Zone = struct {
    own: *Own,
    low: u7 = 0,
    high: u7 = 127,
    soft: u7 = 1,
    loud: u7 = 127,
    /// The key that plays it as it is, with its cents behind the point.
    root: f32 = 60,

    pub fn has(z: *const Zone, pitch: ?u7, velocity: u7) bool {
        if (pitch) |k| if (k < z.low or k > z.high) return false;
        return velocity >= z.soft and velocity <= z.loud;
    }
};
/// Many sounds that make one instrument. It never changes: somebody who moves a zone
/// makes another pack, which shares the sounds. Main thread, but for `find`.
pub const Pack = struct {
    alloc: std.mem.Allocator,
    zones: []Zone,
    pub const most = 128;

    /// Takes a share of each sound.
    pub fn create(alloc: std.mem.Allocator, zones: []const Zone) !*Pack {
        if (zones.len == 0 or zones.len > most) return error.NotASound;
        const p = try alloc.create(Pack);
        errdefer alloc.destroy(p);
        p.* = .{ .alloc = alloc, .zones = try alloc.dupe(Zone, zones) };
        for (p.zones) |*z| {
            _ = z.own.retain();
            if (!std.math.isFinite(z.root)) z.root = 60;
            if (z.high < z.low) std.mem.swap(u7, &z.low, &z.high);
            if (z.loud < z.soft) std.mem.swap(u7, &z.soft, &z.loud);
        }
        return p;
    }
    pub fn destroy(p: *Pack) void {
        for (p.zones) |z| z.own.destroy();
        p.alloc.free(p.zones);
        p.alloc.destroy(p);
    }
    /// Those that lie on each other take turns.
    fn find(p: *const Pack, pitch: ?u7, velocity: u7, turn: u64) ?*const Zone {
        var n: u64 = 0;
        for (p.zones) |*z| n += @intFromBool(z.has(pitch, velocity));
        if (n == 0) return null;
        var left = turn % n;
        for (p.zones) |*z| if (z.has(pitch, velocity)) {
            if (left == 0) return z;
            left -= 1;
        };
        unreachable;
    }
};
fn fade(t: f32, seconds: f32) f32 {
    return @exp(-t / seconds);
}
/// One sound, before it is squeezed.
fn make(source: Source, out: *[room]f32) struct { []const f32, f32 } {
    if (source == .init_wolf) {
        const rate = 44100;
        const x = out[0..@intFromFloat(rate * 0.42)];
        var random = Random{ .seed = 0x574f4c463136 };
        var phase: f32 = 0;
        for (x, 0..) |*y, i| {
            const t: f32 = @floatCast(@as(f64, @floatFromInt(i)) / rate);
            phase += tau * (46 + 185 * fade(t, 0.038)) / rate;
            const body = @sin(phase) * fade(t, 0.24);
            const over = @sin(phase * 2.01 + 0.4) * 0.16 * fade(t, 0.075);
            const click = (@as(f32, @floatCast(random.float())) * 2 - 1) * 0.52 * fade(t, 0.0035);
            y.* = std.math.clamp((body + over + click) * 0.86, -1, 1);
        }
        return .{ x, rate };
    }
    const rate = 32000;
    const seconds: f32 = switch (source) {
        else => unreachable,
        .closed_hat => 0.09,
        .snare, .clap => 0.3,
        .open_hat, .tom => 0.5,
        .bell, .howl => 0.8,
    };
    const x = out[0..@intFromFloat(rate * seconds)];
    var random = Random{ .seed = 0x574f4c46 + @as(u64, @intCast(@backingInt(source))) };
    var phase: f32 = 0;
    // Two one-poles, to split the noise.
    var low: f32 = 0;
    var lower: f32 = 0;
    const metal = [_]f32{ 2060, 3010, 3730, 4390, 5240, 7850 };
    for (x, 0..) |*y, i| {
        const t = @as(f32, @floatFromInt(i)) / rate;
        const hiss: f32 = @as(f32, @floatCast(random.float())) * 2 - 1;
        low += (hiss - low) * 0.6;
        lower += (low - lower) * 0.12;
        const band = low - lower;
        const v: f32 = switch (source) {
            else => unreachable,
            .snare => blk: {
                phase += (178 + 90 * fade(t, 0.012)) / rate;
                break :blk @sin(tau * phase) * 0.55 * fade(t, 0.07) + @sin(tau * phase * 1.83) * 0.25 * fade(t, 0.04) + (band * 0.75 + (hiss - low) * 0.35) * fade(t, 0.085);
            },
            .closed_hat, .open_hat => blk: {
                var sum: f32 = 0;
                for (metal) |hz| sum += if (@mod(t * hz, 1) < 0.5) @as(f32, 1) else -1;
                const bright = sum / metal.len * 0.6 + (hiss - low) * 0.9;
                const thin = bright - lower;
                break :blk thin * 0.8 * fade(t, if (source == .open_hat) 0.16 else 0.022);
            },
            .clap => blk: {
                // Three quick hands, then the room.
                const k = @min(3, @floor(t / 0.011));
                const since = t - k * 0.011;
                break :blk band * 1.5 * (if (k < 3) fade(since, 0.004) else fade(since, 0.075));
            },
            .tom => blk: {
                phase += (88 + 75 * fade(t, 0.05)) / rate;
                break :blk @sin(tau * phase) * 0.85 * fade(t, 0.16) + band * 0.25 * fade(t, 0.008);
            },
            .bell => blk: {
                var sum: f32 = 0;
                for ([_]f32{ 1, 1.483, 2.01, 2.74, 4.07 }, [_]f32{ 0.4, 0.3, 0.2, 0.15, 0.1 }) |r, a| sum += @sin(tau * 562 * r * t) * a * fade(t, 0.32 / @sqrt(r));
                break :blk sum;
            },
            .howl => blk: {
                // Up, held with a shiver, and down.
                const bend = @sin(pi * @min(1, t / seconds * 1.15));
                phase += (190 + 330 * bend * (1 + 0.025 * @sin(tau * 6.5 * t))) / rate;
                const swell = @min(1, t / 0.05) * @min(1, (seconds - t) / 0.2);
                break :blk (@sin(tau * phase) * 0.6 + @sin(tau * phase * 2) * 0.25 + @sin(tau * phase * 3) * 0.1 + band * 0.06) * swell;
            },
        };
        y.* = std.math.clamp(v, -1, 1);
    }
    return .{ x, rate };
}

/// So many keys sound at once.
pub const polyphony = 8;
/// A note, with a drive and a filter of its own so that chords stay clean.
const Voice = struct {
    /// What plays it, and which note it was.
    hand: u16 = 0,
    turn: u64 = 0,
    /// In half steps, above the pitch of the sound.
    shift: f32 = 0,
    sounding: Source = .init_wolf,
    playing: bool = false,
    backwards: bool = false,
    velocity: f32 = 1,
    /// In seconds, which is all that the DROP has to know.
    elapsed: f32 = 0,
    position: f64 = 0,
    first: i32 = 0,
    last: i32 = 0,
    /// What the part was found for.
    part: struct { start: f32 = -1, end: f32 = -1, offset: u8 = 0 } = .{},
    /// Frames of the sound for each one that is heard, by the pitch in octaves.
    pace: struct { base: f64 = 1, octaves: f64 = 0, speed: f64 = 1 } = .{},
    window: f32 = 0,
    stage: enum { off, attack, decay, sustain, release } = .off,
    level: f32 = 0,
    /// Per frame, as they were when the key went down.
    steps: struct { attack: f32 = 1, decay: f32 = 0.001, release: f32 = 0.001, sustain: f32 = 0 } = .{},
    wait: i32 = 0,
    held: Pair = @splat(0),
    filters: [2]Pair = @splat(@splat(0)),
    blocked: [2]Pair = @splat(@splat(0)),
    /// What this hit was asked to do.
    cue: Cue = .{},
    /// The sound of a pack that it plays, instead of the only one.
    zone: ?*const Zone = null,
    /// Where it goes round, found out when it began.
    ring: Ring = .{},
    /// In a loop that goes to and fro, on its way back.
    returns: bool = false,
    /// How hard its key is held, and what has been followed of that.
    pressure: f32 = 0,
    pressed: f32 = 0,
    /// In half steps, for this note alone.
    bent: f32 = 0,
    /// The two filters behind the converter of a model.
    tone: [2][2]Pair = @splat(@splat(@splat(0))),
    /// Where they are, and what that means for them.
    corner: struct { hz: f32 = 0, g: f32 = 0 } = .{},
    /// The filter of a key that is held harder.
    leant: struct { cutoff: f32 = -1, set: Set = .{} } = .{},
    /// What it gave last, and what is left of the note that it cut off.
    given: Wide = @splat(0),
    rest: Wide = @splat(0),
    const Wide = @Vector(2, f64);

    fn start(v: *Voice, w: *const Self, velocity: f64) void {
        const p = &w.parameters;
        v.sounding = p.source;
        if (w.sound(v).data.len == 0) {
            v.playing = false;
            return;
        }
        v.velocity = @floatCast(std.math.clamp(velocity, 0, 1));
        v.elapsed = 0;
        v.part = .{};
        v.frame(w);
        const base = @as(f64, w.sound(v).rate) / w.sample_rate;
        v.pace = .{ .base = base, .speed = base };
        v.ring = .{};
        v.returns = false;
        v.backwards = (p.reverse != 0) != v.cue.backwards;
        v.position = @floatFromInt(if (v.backwards) v.last else v.first);
        v.window = 0;
        v.steps = .{ .attack = w.perFrame(p.attack), .decay = w.perFrame(p.decay), .release = w.perFrame(p.release), .sustain = std.math.clamp(p.sustain, 0, 1) };
        v.stage = if (v.steps.attack >= 1) .decay else .attack;
        v.level = if (v.stage == .decay) 1 else 0;
        v.playing = true;
    }
    fn release(v: *Voice, w: *const Self) void {
        if ((w.parameters.one_shot == 0 or v.loops(w)) and v.stage != .off) v.stage = .release;
    }
    fn loops(v: *const Voice, w: *const Self) bool {
        return w.parameters.loop != .off and !v.cue.once;
    }
    fn sounds(v: *const Voice) bool {
        if (v.playing) return true;
        return @reduce(.Max, @max(@abs(v.filters[0]), @abs(v.filters[1]))) > 0.000001 or @reduce(.Max, @abs(v.blocked[1])) > 0.00001 or @reduce(.Max, @abs(v.rest)) > 0.00001;
    }
    /// How much it would be missed.
    fn worth(v: *const Voice) u2 {
        return if (!v.playing) 0 else if (v.stage == .release) 1 else 2;
    }
    /// Which part of the sound plays.
    fn frame(v: *Voice, w: *const Self) void {
        const p = &w.parameters;
        const known = &v.part;
        if (known.start == p.start and known.end == p.end and known.offset == v.cue.offset) return;
        known.* = .{ .start = p.start, .end = p.end, .offset = v.cue.offset };
        const end = @as(i32, @intCast(w.sound(v).data.len)) - 1;
        const e: f32 = @floatFromInt(end);
        var a = std.math.clamp(@min(p.start, p.end), 0, 1);
        var b = std.math.clamp(@max(p.start, p.end), 0, 1);
        if (v.cue.offset > 0) {
            a = @min(0.99, @as(f32, @floatFromInt(v.cue.offset)) / 100);
            if (b <= a) b = 1;
        }
        v.first = std.math.clamp(@as(i32, @intFromFloat(@floor(a * e))), 0, end);
        v.last = std.math.clamp(@as(i32, @intFromFloat(@ceil(b * e))), 0, end);
        if (v.last <= v.first + 8) v.last = @min(end, v.first + 8);
    }
    fn envelope(v: *Voice) f32 {
        const s = &v.steps;
        switch (v.stage) {
            .attack => {
                v.level += s.attack;
                if (v.level >= 1) {
                    v.level = 1;
                    v.stage = .decay;
                }
            },
            .decay => {
                v.level -= s.decay * (1 - s.sustain);
                if (v.level <= s.sustain) {
                    v.level = s.sustain;
                    v.stage = .sustain;
                }
            },
            .sustain => v.level = s.sustain,
            .release => {
                v.level -= s.release;
                if (v.level <= 0) {
                    v.level = 0;
                    v.stage = .off;
                }
            },
            .off => v.level = 0,
        }
        return std.math.clamp(v.level, 0, 1);
    }
    /// The ends of the part fade, so that nothing clicks. Within a loop there are none.
    fn edges(v: *const Voice, rate: f32) f32 {
        const from = v.position - @as(f64, @floatFromInt(v.first));
        const to = @as(f64, @floatFromInt(v.last)) - v.position;
        if (v.last <= v.first) return 0;
        if (v.ring.on and v.position >= v.ring.from and v.position <= v.ring.to) return 1;
        if (v.ring.on) return @floatCast(std.math.clamp((if (v.backwards) to else from) / @max(4, rate * 0.006), 0, 1));
        if (from < 0 or to < 0) return 0;
        const long = std.math.clamp(@as(i32, @intFromFloat(rate * 0.006)), 4, @max(4, @divTrunc(v.last - v.first, 2)));
        const n: f32 = @floatFromInt(long);
        if (from >= n and to >= n) return 1;
        const g = std.math.clamp(@min(1, @as(f32, @floatCast(from)) / n, @as(f32, @floatCast(to)) / n), 0, 1);
        return g * g * (3 - 2 * g);
    }
    fn read(v: *Voice, w: *const Self, c: *const Chain) Pair {
        if (!v.playing) return @splat(0);
        const p = &w.parameters;
        v.frame(w);
        const level = v.envelope();
        if (v.stage == .off or level <= 0.000001) {
            v.playing = false;
            return @splat(0);
        }
        const s = w.sound(v);
        if (v.loops(w)) v.ring.fit(s, p, v.first, v.last, if (v.zone) |z| z.own.loop else if (v.sounding == .own) w.mine.?.loop else null) else v.ring.on = false;
        const goal = v.edges(w.sample_rate);
        if (v.window != goal) {
            const step = std.math.clamp(1 / (w.sample_rate * 0.003), 0.0001, 1);
            v.window = if (v.window < goal) @min(goal, v.window + step) else @max(goal, v.window - step);
        }
        const lo: f64 = @floatFromInt(v.first);
        const hi: f64 = @floatFromInt(v.last);
        if ((v.position < lo or v.position > hi) and v.window <= 0.0001) {
            v.playing = false;
            return @splat(0);
        }
        const speed = v.speedOf(w);
        const converter = &c.converter;
        var heard = s.hear(converter, v.position, speed);
        const back = v.backwards != v.returns;
        if (v.ring.on) heard = v.ring.blend(s, converter, heard, v.position, back, speed);
        if (p.model != .console) {
            // The reconstruction filter follows the playback clock, including
            // transposition, DROPs, pitch bend and the captured sample rate.
            const ratio = if (converter.hz > 0) @min(1, converter.hz / s.rate) else 1;
            heard = v.shade(p.model, heard, @as(f32, @floatCast(speed)) * ratio, w.sample_rate);
        }
        const x = heard * both(v.window * level * v.velocity * (1 + p.touch * v.pressed));
        v.position += if (back) -speed else speed;
        if (v.ring.on) v.ring.turn(&v.position, back, &v.returns);
        if ((v.position < lo - 4 or v.position > hi + 4) and v.window <= 0.0001) v.playing = false;
        return x * c.sides;
    }
    /// The pitch now, from all that moves it.
    fn speedOf(v: *Voice, w: *const Self) f64 {
        const p = &w.parameters;
        // After a second, less than a billionth of it is left.
        const sweep = if (p.drop == 0 or v.elapsed > 1) 0 else @as(f64, p.drop) * 2.25 * math.exp(-@as(f64, v.elapsed) / 0.042);
        if (v.elapsed <= 1) v.elapsed += 1 / w.sample_rate;
        const octaves = (@as(f64, p.tune) + w.bend + v.bent + v.shift) / 12 + sweep;
        const pace = &v.pace;
        if (pace.octaves != octaves) {
            pace.octaves = octaves;
            pace.speed = pace.base * math.exp(octaves * std.math.ln2);
        }
        return pace.speed;
    }
    /// The filters that follow the converter. A clean machine and the drum
    /// machine at its best have next to none.
    fn shade(v: *Voice, model: Model, x: Pair, speed: f32, rate: f32) Pair {
        // As many frames of the sound as pass in a second.
        const clock = speed * rate;
        const hz: f32, const damp: [2]f32, const count: usize = switch (model) {
            .console, .clean => return x,
            .home => .{ 4900, .{ 1.414, 0 }, 1 },
            .beat => .{ 11000, .{ 1.6, 0 }, 1 },
            // Four poles that follow the clock, so a sound played low is dark.
            .rack => .{ 0.45 * clock, .{ 1.848, 0.765 }, 2 },
            .early => .{ 0.42 * clock, .{ 1.414, 0 }, 1 },
            .studio => .{ @min(19000, 0.46 * clock), .{ 1.848, 0.765 }, 2 },
            .punch => .{ @min(10600, 0.43 * clock), .{ 1.65, 0.72 }, 2 },
            .pocket => .{ @min(5800, 0.37 * clock), .{ 1.5, 0 }, 1 },
            .variable => .{ 0.44 * clock, .{ 1.414, 0 }, 1 },
            // Four poles with a small peak. They only go half the way with the pitch,
            // so a low tom keeps some of its steps and a high one is not dull.
            .snap => .{ @min(9200 * @sqrt(clock / 44100), 0.45 * clock), .{ 1.7, 0.52 }, 2 },
        };
        // Nobody hears it move by less than two cents.
        if (!(@abs(v.corner.hz - hz) <= 0.001 * hz)) v.corner = .{ .hz = hz, .g = @tan(pi * std.math.clamp(hz, 40, rate * 0.45) / rate) };
        const g = v.corner.g;
        var y = x;
        for (v.tone[0..count], damp[0..count]) |*f, k| {
            const a1 = 1 / (1 + g * (g + k));
            const a2 = g * a1;
            const v3 = y - f[1];
            const v1 = both(a1) * f[0] + both(a2) * v3;
            const v2 = f[1] + both(a2) * f[0] + both(g * a2) * v3;
            f.* = .{ both(2) * v1 - f[0], both(2) * v2 - f[1] };
            y = v2;
        }
        return y;
    }
    fn filter(v: *Voice, x: Pair, set: *const Set, mode: Filter) Pair {
        const f = &v.filters;
        const v3 = x - f[1];
        const v1 = both(set.a1) * f[0] + both(set.a2) * v3;
        const v2 = f[1] + both(set.a2) * f[0] + both(set.a3) * v3;
        f[0] = limit(both(2) * v1 - f[0], 8);
        f[1] = limit(both(2) * v2 - f[1], 8);
        const band = v1 * both(set.k);
        return switch (mode) {
            .low => v2,
            .band => band,
            .high => x - band - v2,
            .notch => x - band,
            .peak => both(2) * v2 + band - x,
            .off => x,
        };
    }
    fn next(v: *Voice, w: *const Self, c: *const Chain) Wide {
        const p = &w.parameters;
        var set = &c.set;
        if (v.pressure != v.pressed) v.pressed += (v.pressure - v.pressed) * c.reach;
        // A key that is held harder also opens the filter.
        if ((p.touch * v.pressed > 0.0005 and p.cutoff < 1) or p.filter_env != 0) {
            const cutoff = std.math.clamp(p.cutoff + (1 - p.cutoff) * p.touch * v.pressed + p.filter_env * v.level, 0, 1);
            // Until it has moved by a few thousandths of a half step.
            if (@abs(v.leant.cutoff - cutoff) > 0.00002 or v.leant.set.k != c.set.k) v.leant = .{ .cutoff = cutoff, .set = .init(tangent(cutoff, w.sample_rate), c.set.k) };
            set = &v.leant.set;
        }
        var x = v.read(w, c);
        if (c.hold > 1) {
            if (v.wait <= 0) {
                v.held = x;
                v.wait = c.hold;
            }
            x = v.held;
            v.wait -= 1;
        }
        // The other machines have done that in their converter.
        const plain = c.converter.hz == 0;
        if (plain) x = math.soften(x * both(c.drive));
        if (p.fold > 0.0001) x += (math.sine(x * both(0.5 * (1 + p.fold * 5))) + math.soften(x * both(1 + p.fold * 8)) - x * both(2)) * both(p.fold * 0.5);
        if (plain) x = math.nearest(x * both(c.steps)) * both(1 / c.steps);
        x = limit(v.filter(x, set, p.filter_mode) * both(c.gain), 1);
        const b = &v.blocked;
        const free = x - b[0] + both(0.995) * b[1];
        b.* = .{ x, free };
        v.given = @as(Wide, @floatCast(limit(free, 1))) + v.rest;
        v.rest *= @splat(w.fall);
        return v.given;
    }
    fn limit(x: Pair, top: f32) Pair {
        return @max(both(-top), @min(both(top), x));
    }
};
/// The numbers that a filter works with.
const Set = struct {
    k: f32 = 0,
    a1: f32 = 0,
    a2: f32 = 0,
    a3: f32 = 0,
    fn init(g: f32, k: f32) Set {
        const a1 = 1 / (1 + g * (g + k));
        return .{ .k = k, .a1 = a1, .a2 = g * a1, .a3 = g * g * a1 };
    }
};
/// What is the same for every voice during a frame.
const Chain = struct {
    key: Key,
    converter: Converter,
    hold: i32,
    steps: f32,
    drive: f32,
    set: Set,
    gain: f32,
    sides: Pair,
    reach: f32,
    // Direct parameter writes and automation can change any of these between
    // samples. Compare just the inputs that affect converter and filter setup.
    const Key = struct {
        model: Model,
        bits: f32,
        drive: f32,
        crush: f32,
        cutoff: f32,
        resonance: f32,
        output: f32,
        pan: f32,
        rate: f32,
        slow: f32,
    };
};
fn tangent(cutoff: f32, rate: f32) f32 {
    const open = std.math.clamp(cutoff, 0, 1);
    return @tan(pi * std.math.clamp(34 * std.math.pow(f32, 20000.0 / 34.0, open * open), 20, rate * 0.46) / rate);
}
/// The part of a sound that is heard again and again, and how its end runs into its
/// beginning.
const Ring = struct {
    on: bool = false,
    from: f64 = 0,
    to: f64 = 0,
    /// Frames before the seam in which both sides are heard.
    fade: f64 = 0,
    mode: Loop = .off,
    /// What it was made for.
    known: struct { from: f32 = -1, to: f32 = -1, fade: f32 = -1, first: i32 = -1, last: i32 = -1 } = .{},
    const least = 16;

    fn fit(r: *Ring, s: *const Sample, p: *const Parameters, first: i32, last: i32, told: ?[2]u32) void {
        r.on = true;
        const k = &r.known;
        if (r.mode == p.loop and k.from == p.loop_from and k.to == p.loop_to and k.fade == p.loop_fade and k.first == first and k.last == last) return;
        r.* = .{ .on = true, .mode = p.loop, .known = .{ .from = p.loop_from, .to = p.loop_to, .fade = p.loop_fade, .first = first, .last = last } };
        const n: i32 = @intCast(s.data.len);
        var a = first;
        var b = last;
        // As long as nobody has moved the ends, the file knows best.
        const exact = told != null and p.loop_from == 0 and p.loop_to == 1;
        if (exact) {
            // Only as far as it lies in the part that is played.
            a = std.math.clamp(@as(i32, @intCast(@min(told.?[0], s.data.len - 1))), first, last);
            b = std.math.clamp(@as(i32, @intCast(@min(told.?[1], s.data.len - 1))), first, last);
        } else {
            const all: f32 = @floatFromInt(n - 1);
            a = @max(a, @as(i32, @intFromFloat(@round(@min(p.loop_from, p.loop_to) * all))));
            b = @min(b, @as(i32, @intFromFloat(@round(@max(p.loop_from, p.loop_to) * all))));
        }
        // A loop that lies outside of the part: then the part goes round as a whole,
        // which is a sound. A few frames at its beginning would be a buzz.
        if (b < a + least) {
            a = first;
            b = last;
        }
        if (b < a + least) {
            a = @max(0, @min(a, n - 1 - least));
            b = @min(n - 1, a + least);
        }
        if (!exact and p.loop == .forward) b = seam(s, a, b);
        r.from = @floatFromInt(a);
        r.to = @floatFromInt(b);
        r.fade = if (p.loop == .forward) @min(@as(f64, p.loop_fade) * (r.to - r.from), r.from) else 0;
    }
    /// The end near `b` where the sound goes on most as it does behind `a`.
    fn seam(s: *const Sample, a: i32, b: i32) i32 {
        const wide = 24;
        const reach = @min(@divTrunc(b - a, 8), 600);
        var best = b;
        var least_off = std.math.inf(f32);
        var at = b - reach;
        while (at <= b) : (at += 1) {
            var off: f32 = 0;
            var i: i32 = -wide;
            while (i < wide) : (i += 3) {
                off += @abs(s.whole(a + i) - s.whole(at + i));
                if (s.right) |x| off += @abs(x.whole(a + i) - x.whole(at + i));
            }
            if (off < least_off) {
                least_off = off;
                best = at;
            }
        }
        return best;
    }
    /// What is heard as the seam comes near: more and more of the other side.
    fn blend(r: *const Ring, s: *const Sample, converter: *const Converter, x: Pair, position: f64, back: bool, speed: f64) Pair {
        if (r.fade < 1) return x;
        const long = r.to - r.from;
        const left = if (back) position - r.from else r.to - position;
        if (left < 0 or left >= r.fade) return x;
        const other = if (back) position + long else position - long;
        if (other > @as(f64, @floatFromInt(s.data.len - 1))) return x;
        const share_of_it: f32 = @floatCast(1 - left / r.fade);
        return x + (s.hear(converter, other, speed) - x) * both(share_of_it);
    }
    fn turn(r: *const Ring, position: *f64, back: bool, returns: *bool) void {
        const long = r.to - r.from;
        if (if (back) position.* >= r.from else position.* < r.to) return;
        switch (r.mode) {
            .off => {},
            .forward => position.* = if (back) r.to - @mod(r.from - position.*, long) else r.from + @mod(position.* - r.to, long),
            .swing => {
                const over = @min(long, if (back) r.from - position.* else position.* - r.to);
                position.* = if (back) r.from + over else r.to - over;
                returns.* = !returns.*;
            },
        }
    }
};

parameters: Parameters = .{},
chain: ?Chain = null,
/// In half steps, from the wheel of a keyboard.
bend: f32 = 0,
sample_rate: f32 = 44100,
/// How much of a note that was cut off is left after one more frame.
fall: f64 = 0,
/// The same for a finger that presses harder.
slow: f32 = 0.99,
/// The built-in sounds.
samples: *const [sources]Sample = undefined,
/// The loaded sound that plays. The audio thread takes a new one with the next
/// hit and gives the old one back, because it never frees memory.
mine: ?*Own = null,
incoming: std.atomic.Value(?*Own) = .init(null),
outgoing: std.atomic.Value(?*Own) = .init(null),
/// Main thread: the one that was loaded last. It lives until the next one.
latest: ?*Own = null,
/// Many sounds instead of one. It is given once, before the module has been heard long,
/// and stays.
pack: std.atomic.Value(?*Pack) = .init(null),
/// `trigger` only plays the first one.
voices: [polyphony]Voice = @splat(.{}),
/// Pads always trigger voice zero. Only a keyboard can open additional
/// voices, whose filter tails may still ring after VOICES is turned down.
voice_limit: usize = 1,
turns: u64 = 0,

pub fn prepare(self: *Self, rate: f64) void {
    self.sample_rate = @floatCast(@max(1000, rate));
    self.fall = @exp(-1 / (0.001 * @as(f64, self.sample_rate)));
    self.slow = @exp(-1 / (0.01 * self.sample_rate));
    self.samples = Built.get();
    self.reset();
}
/// For another instrument that reads sounds the same way, before it sounds.
pub fn readies() void {
    _ = Built.get();
}
/// All samplers share what is built in, and the tables of the models. The first one makes it.
const Built = struct {
    var state: std.atomic.Value(enum(u8) { none, busy, there }) = .init(.none);
    var samples: [sources]Sample = undefined;
    var store: [native_count][room]i16 = undefined;
    var fine: [native_count][room]i16 = undefined;
    // Preserve the full length of each hit. These arrays belong to the process,
    // never to a pad or a voice. Only prepare() can enter this initializer.
    const size = blk: {
        var total: usize = 0;
        var largest: usize = room;
        for (kit) |hit| {
            total += hit.len;
            largest = @max(largest, hit.len);
        }
        break :blk .{ .frames = total, .longest = largest };
    };
    var console_kit: [size.frames]i16 = undefined;
    var clean_kit: [size.frames]i16 = undefined;
    fn get() *const [sources]Sample {
        if (state.load(.acquire) == .there) return &samples;
        if (state.cmpxchgStrong(.none, .busy, .acquire, .acquire) != null) {
            // Another thread is at it.
            while (state.load(.acquire) != .there) std.Thread.yield() catch std.atomic.spinLoopHint();
            return &samples;
        }
        Reader.build();
        Curved.build();
        var work: [room]f32 = undefined;
        var bytes: [Squeezed.size(size.longest)]u8 = undefined;
        for (samples[0..native_count], &store, 0..) |*s, *data, i| {
            const x, const own_rate = make(@fromBackingInt(@intCast(i)), &work);
            Squeezed.write(x, &bytes);
            Squeezed.read(&bytes, data[0..x.len]);
            s.* = .init(data[0..x.len], own_rate);
            for (x, fine[i][0..x.len]) |v, *y| y.* = @intCast(Squeezed.whole(v));
            s.clean = fine[i][0..x.len];
        }
        samples[native_count] = .{}; // User sample, kept by the individual instance.
        var at: usize = 0;
        for (samples[grain_start..], kit) |*s, hit| {
            const data = console_kit[at..][0..hit.len];
            const pcm = clean_kit[at..][0..hit.len];
            for (pcm, hit) |*x, frame| x.* = @intCast(@divTrunc(@as(i32, frame[0]) + frame[1], 2));
            Squeezed.write(pcm, &bytes);
            Squeezed.read(&bytes, data);
            s.* = .init(data, 44100);
            s.clean = pcm;
            at += hit.len;
        }
        state.store(.there, .release);
        return &samples;
    }
};
pub fn deinit(self: *Self) void {
    for ([_]?*Own{ self.mine, self.incoming.raw, self.outgoing.raw }) |x| if (x) |own| own.destroy();
    if (self.pack.raw) |p| p.destroy();
}
/// Main thread. The next hit plays it, if SOUND says so. It belongs to the
/// synth from here on.
pub fn load(self: *Self, own: *Own) void {
    if (self.outgoing.swap(null, .acquire)) |old| old.destroy();
    // Nobody hit the last one.
    if (self.incoming.swap(own, .acq_rel)) |old| old.destroy();
    self.latest = own;
}
/// Main thread, once: many sounds. The first one is what `latest` tells.
pub fn give(self: *Self, pack: *Pack) void {
    std.debug.assert(self.pack.raw == null);
    self.load(pack.zones[0].own.retain());
    self.pack.store(pack, .release);
}
fn take(self: *Self) void {
    if (self.outgoing.load(.acquire) != null) return;
    const own = self.incoming.swap(null, .acquire) orelse return;
    self.outgoing.store(self.mine, .release);
    self.mine = own;
    for (&self.voices) |*v| if (v.sounding == .own) {
        v.playing = false;
    };
}
/// Main thread: what the panel shows. Null if nothing is loaded.
pub fn seen(self: *const Self, source: Source) ?*const Sample {
    if (source != .own) return &self.samples[@intCast(@backingInt(source))];
    return if (self.latest) |own| &own.sample else null;
}
fn sound(self: *const Self, v: *const Voice) *const Sample {
    if (v.sounding != .own) return &self.samples[@intCast(@backingInt(v.sounding))];
    if (v.zone) |z| return &z.own.sample;
    return if (self.mine) |own| &own.sample else &.{};
}
pub fn reset(self: *Self) void {
    self.voices = @splat(.{});
    self.voice_limit = 1;
}
pub fn setParameters(self: *Self, p: Parameters) void {
    self.parameters = p;
}
fn perFrame(self: *const Self, ms: f32) f32 {
    if (ms <= 0.01) return 1;
    return 1 / (self.sample_rate * ms * 0.001);
}
pub fn trigger(self: *Self, velocity: f64) void {
    self.triggerAs(velocity, .{});
}
pub fn triggerAs(self: *Self, velocity: f64, cue: Cue) void {
    self.take();
    const v = &self.voices[0];
    v.cue = cue;
    v.zone = null;
    v.shift = @floatFromInt(cue.semitones);
    v.pressure = 0;
    if (self.several()) |p| {
        self.turns += 1;
        // A pad has no keys. How hard it is hit chooses the sound.
        v.zone = p.find(null, strength(velocity), self.turns) orelse return;
    }
    v.start(self, velocity);
}
fn strength(velocity: f64) u7 {
    return @intFromFloat(std.math.clamp(@round(velocity * 127), 1, 127));
}
fn several(self: *const Self) ?*const Pack {
    return if (self.parameters.source == .own) self.pack.load(.acquire) else null;
}
/// Plays the sound so many half steps higher, on one of the first `count`
/// voices. `hand` tells what plays it, and `lift` wants to hear the same.
pub fn press(self: *Self, hand: u16, shift: f32, velocity: f64, count: usize) void {
    self.pressAs(hand, shift, velocity, count, .{});
}
pub fn pressAs(self: *Self, hand: u16, shift: f32, velocity: f64, count: usize, cue: Cue) void {
    self.take();
    self.turns += 1;
    var zone: ?*const Zone = null;
    var by = shift;
    if (self.several()) |p| {
        const key = std.math.clamp(shift + 60, 0, 127);
        zone = p.find(@intFromFloat(@round(key)), strength(velocity), self.turns) orelse return;
        by = shift + 60 - zone.?.root;
    }
    const n = std.math.clamp(count, 1, polyphony);
    self.voice_limit = @max(self.voice_limit, n);
    const v = pick(self.voices[0..n], hand);
    const cut = v.given;
    v.* = .{ .hand = hand, .turn = self.turns, .shift = by, .rest = cut, .cue = cue, .zone = zone };
    v.start(self, velocity);
}
/// The voice that already plays for this hand, or the one that is missed least.
fn pick(from: []Voice, hand: u16) *Voice {
    var best = &from[0];
    for (from) |*v| {
        if (v.playing and v.hand == hand) return v;
        if (v.worth() < best.worth() or v.worth() == best.worth() and v.turn < best.turn) best = v;
    }
    return best;
}
/// How hard a key is held, or without a hand all of them.
pub fn hold(self: *Self, hand: ?u16, pressure: f32) void {
    for (&self.voices) |*v| if (hand == null or v.hand == hand.?) {
        v.pressure = std.math.clamp(pressure, 0, 1);
    };
}
/// Bends the note of one hand alone, in half steps.
pub fn lean(self: *Self, hand: u16, by: f32) void {
    for (&self.voices) |*v| if (v.hand == hand) {
        v.bent = by;
    };
}
pub fn lift(self: *Self, hand: u16) void {
    for (&self.voices) |*v| if (v.hand == hand) v.release(self);
}
pub fn release(self: *Self) void {
    for (&self.voices) |*v| v.release(self);
}
pub fn isActive(self: *const Self) bool {
    for (self.voices[0..self.voice_limit]) |*v| if (v.sounds()) return true;
    return false;
}
fn coefficients(self: *Self) *const Chain {
    const p = &self.parameters;
    const key = Chain.Key{
        .model = p.model,
        .bits = p.bits,
        .drive = p.drive,
        .crush = p.crush,
        .cutoff = p.cutoff,
        .resonance = p.resonance,
        .output = p.output,
        .pan = p.pan,
        .rate = self.sample_rate,
        .slow = self.slow,
    };
    if (self.chain) |*old| {
        if (std.meta.eql(old.key, key)) return old;
    }
    const converter = Converter.init(p);
    const pan = std.math.clamp(p.pan, -1, 1);
    self.chain = .{
        .key = key,
        .converter = converter,
        .hold = if (converter.hz > 0) 1 else std.math.clamp(@as(i32, @intFromFloat(1 + p.crush * p.crush * 95)), 1, 96),
        .steps = if (converter.hz > 0) 0 else @exp2(std.math.clamp(p.bits, 4, 16) - 1),
        .drive = 1 + 23 * std.math.clamp(p.drive, 0, 1),
        .set = .init(tangent(p.cutoff, self.sample_rate), 1 / std.math.clamp(0.62 + p.resonance * 7, 0.45, 10)),
        .gain = std.math.pow(f32, std.math.clamp(p.output, 0, 1), 1.35) * 1.45,
        .sides = .{ @sqrt(0.5 * (1 - pan)), @sqrt(0.5 * (1 + pan)) },
        .reach = 1 - self.slow,
    };
    return &self.chain.?;
}
pub fn next(self: *Self) [2]f64 {
    const c = self.coefficients();
    var out = self.voices[0].next(self, c);
    for (self.voices[1..self.voice_limit]) |*v| if (v.sounds()) {
        out += v.next(self, c);
    };
    return out;
}

test "Wolf 16 keeps user sounds at 8 and shares every full Grain drum between instances" {
    const t = std.testing;
    var left = Self{};
    var right = Self{};
    left.prepare(44100);
    right.prepare(96000);
    try t.expectEqual(8, @backingInt(Source.own));
    try t.expectEqual(5, @backingInt(Model.early));
    try t.expectEqualStrings("Own sample", controls[0].labels.?[8]);
    try t.expect(left.seen(.own) == null);
    try t.expectEqual(15, kit.len);
    for (kit, 0..) |hit, i| {
        const source: Source = @fromBackingInt(@intCast(grain_start + i));
        const voice = left.seen(source).?;
        try t.expect(voice == right.seen(source).?);
        try t.expectEqual(44100, voice.rate);
        try t.expectEqual(hit.len, voice.data.len);
        try t.expect(voice.clean.ptr != voice.data.ptr);
        for (hit, voice.clean) |frame, sample| try t.expectEqual(@divTrunc(@as(i32, frame[0]) + frame[1], 2), sample);
    }
}

test "Wolf 16 Variable has exact signed PCM codes at every depth and never edits the source" {
    const t = std.testing;
    const pcm = [_]i16{ -32768, -25365, -501, -1, 0, 1, 95, 530, 6001, 32767 };
    const sample = Sample.init(&pcm, 48000);
    for (4..17) |depth| {
        const bits: f32 = @floatFromInt(depth);
        const converter = Converter.init(&.{ .model = .variable, .drive = 0, .bits = bits });
        const steps: f32 = @floatFromInt(@as(i32, 1) << @intCast(depth - 1));
        for (pcm, 0..) |raw, i| {
            const x = @as(f32, @floatFromInt(raw)) / 32768;
            const code = std.math.clamp(@round(x * steps), -steps, steps - 1);
            try t.expectEqual(code / steps, sample.fetch(&converter, @floatFromInt(i), 1));
            try t.expectEqual(x, sample.whole(@intCast(i)));
        }
    }
}

test "Wolf 16 capture clocks, code ceilings, preamp and sample hold work in source time" {
    const t = std.testing;
    const pcm = [_]i16{ 2020, 1200, 3200, 4600, 5500, 6750, 7300, 8200, 9990, 10107, 10655, 12900, 13000, 14000, 16000, 18000 };
    const sample = Sample.init(&pcm, 48000);
    for ([_]Model{ .studio, .punch, .pocket, .variable, .snap }, [_]f32{ 44100, 26040, 16000, 48000, 26000 }, [_]f32{ 32768, 2048, 128, 32768, 128 }) |model, hz, n| {
        const base = Converter.init(&.{ .model = model, .drive = 0 });
        const reduced = Converter.init(&.{ .model = model, .drive = 0, .crush = 1, .bits = 5 });
        const hot = Converter.init(&.{ .model = model, .drive = 1 });
        try t.expectEqual(hz, base.hz);
        try t.expectEqual(n, base.steps);
        try t.expectEqual(16, reduced.steps);
        try t.expectApproxEqAbs(@as(f32, 4000), reduced.hz, 0.01);
        try t.expect(hot.read(&sample, 3) > base.read(&sample, 3));
        const a = reduced.read(&sample, 0);
        const b = reduced.read(&sample, 11);
        const c = reduced.read(&sample, 12.01);
        if (model == .studio) try t.expect(a < b) else try t.expectEqual(a, b);
        try t.expect(b < c);
    }
}

test "Wolf 16 Snap has fine codes where the sound is quiet, and drive moves it up to the coarse ones" {
    const t = std.testing;
    const pcm = [_]i16{ 40, 60, 90, 130, 9000, 9300, 9600, 9900 };
    const sample = Sample.init(&pcm, 26000);
    const snap = Converter.init(&.{ .model = .snap, .drive = 0 });
    const straight = Converter.init(&.{ .model = .pocket, .drive = 0 });
    // Eight straight bits have 256 to a step, so they lose all of the quiet ones.
    for (0..4) |i| {
        const x = @as(f32, @floatFromInt(pcm[i])) / 32768;
        try t.expectApproxEqRel(x, snap.read(&sample, @floatFromInt(i)), 0.3);
        try t.expect(@abs(straight.read(&sample, @floatFromInt(i))) < 0.0001);
    }
    for (4..8) |i| try t.expectApproxEqRel(@as(f32, @floatFromInt(pcm[i])) / 32768, snap.read(&sample, @floatFromInt(i)), 0.03);
    const hot = Converter.init(&.{ .model = .snap, .drive = 0.5 });
    try t.expect(hot.read(&sample, 2) > 4 * snap.read(&sample, 2));
    try t.expect(hot.read(&sample, 7) < 1);
    // Four bits are still curved: a middling sound is not lost.
    const four = Converter.init(&.{ .model = .snap, .drive = 0, .bits = 4 });
    try t.expect(four.read(&sample, 3) != 0);
}

test "Wolf 16 Clean gives back the frames as they are, and nothing folds when it plays higher" {
    const t = std.testing;
    const rate = 48000;
    const long = 6000;
    var data: [long]i16 = undefined;
    const clean = Converter.init(&.{ .model = .clean });
    _ = Built.get();
    // From this many frames a second, so many hertz, this much faster by the key.
    const Case = struct { from: f64, hz: f64, key: f64, falls: bool = false };
    for ([_]Case{
        .{ .from = 44100, .hz = 1000, .key = 1 },
        .{ .from = 44100, .hz = 10000, .key = 1 },
        .{ .from = 44100, .hz = 15000, .key = 1 },
        .{ .from = 48000, .hz = 1000, .key = 1.4983 },
        .{ .from = 48000, .hz = 8000, .key = 2 },
        .{ .from = 48000, .hz = 3000, .key = 4 },
        .{ .from = 48000, .hz = 7000, .key = 0.5 },
        // These would be above what the output can hold.
        .{ .from = 44100, .hz = 15000, .key = 2, .falls = true },
        .{ .from = 96000, .hz = 32000, .key = 1, .falls = true },
    }) |c| {
        for (&data, 0..) |*x, i| x.* = @intFromFloat(@round(16000 * @sin(std.math.tau * c.hz / c.from * @as(f64, @floatFromInt(i)))));
        const s = Sample{ .data = &data, .clean = &data, .rate = @floatCast(c.from) };
        for (0..long) |i| try t.expectEqual(s.whole(@intCast(i)), s.fetch(&clean, @floatFromInt(i), 1));
        const speed = c.from / rate * c.key;
        const w = std.math.tau * c.hz * c.key / rate;
        const n: usize = @intFromFloat(@min(4000, (long - 200) / speed));
        // Whatever is not this tone, found by taking the best fit of it away.
        var ss: f64 = 0;
        var cc: f64 = 0;
        var sc: f64 = 0;
        var xs: f64 = 0;
        var xc: f64 = 0;
        var xx: f64 = 0;
        for (0..n) |i| {
            const k: f64 = @floatFromInt(i);
            const x: f64 = s.fetch(&clean, 100 + k * speed, speed);
            const a = @sin(w * k);
            const b = @cos(w * k);
            ss += a * a;
            cc += b * b;
            sc += a * b;
            xs += x * a;
            xc += x * b;
            xx += x * x;
        }
        const m: f64 = @floatFromInt(n);
        const full = 0.5 * (16000.0 / 32768.0) * (16000.0 / 32768.0);
        if (c.falls) {
            try t.expect(10 * @log10(xx / m / full) < -70);
            continue;
        }
        const det = ss * cc - sc * sc;
        const p = (xs * cc - xc * sc) / det;
        const q = (xc * ss - xs * sc) / det;
        const rest = @max(1e-12, (xx - p * xs - q * xc) / m);
        try t.expectApproxEqAbs(0, 10 * @log10((p * p + q * q) / 2 / full), 0.05);
        try t.expect(10 * @log10(rest / full) < -70);
    }
}
test "Wolf 16 plays both sides of a sound apart, in every model, forth and back" {
    const t = std.testing;
    const alloc = t.allocator;
    var waves: [2][6000]f32 = undefined;
    for (&waves, [_]f32{ 0.05, 0.023 }) |*wave, step| for (wave, 0..) |*y, i| {
        y.* = 0.5 * @sin(@as(f32, @floatFromInt(i)) * step);
    };
    const silent: [6000]f32 = @splat(0);
    for (std.enums.values(Model)) |model| for ([_]i32{ 0, 1 }) |reverse| {
        var two = Self{};
        var left = Self{};
        var right = Self{};
        const all = [_]*Self{ &two, &left, &right };
        defer for (all) |w| w.deinit();
        for (all, [_][2][]const f32{ .{ &waves[0], &waves[1] }, .{ &waves[0], &silent }, .{ &silent, &waves[1] } }) |w, x| {
            w.prepare(48000);
            const own = try Own.pair(alloc, "Two", 44100, x[0], x[1]);
            try t.expect(own.right != null);
            own.loop = .{ 1000, 4000 };
            w.load(own);
            w.setParameters(.{ .source = .own, .model = model, .reverse = reverse, .drop = 0.1, .sustain = 1, .loop = .forward, .loop_from = 0, .loop_to = 1, .loop_fade = 0.2, .pan = -0.3 });
            w.press(1, 5, 0.9, 8);
        }
        var loudest: [2]f64 = @splat(0);
        for (0..12000) |_| {
            const x = two.next();
            const a = left.next();
            const b = right.next();
            // Nothing of one side is in the other.
            try t.expectEqual(x[0], a[0]);
            try t.expectEqual(x[1], b[1]);
            try t.expect(@abs(a[1]) < 0.02 and @abs(b[0]) < 0.02);
            for (&loudest, x) |*y, v| y.* = @max(y.*, @abs(v));
        }
        try t.expect(loudest[0] > 0.1 and loudest[1] > 0.1);
    };
}
test "Wolf 16 keeps, cuts and copies a sound of two sides, and one with equal sides has one" {
    const t = std.testing;
    const alloc = t.allocator;
    var x: [1000]f32 = undefined;
    for (&x, 0..) |*y, i| y.* = 0.2 * @sin(@as(f32, @floatFromInt(i)) * 0.1);
    var y = x;
    for (&y) |*v| v.* *= -2;
    const one = try Own.pair(alloc, "One", 8000, &x, &x);
    defer one.destroy();
    try t.expect(one.right == null);
    const two = try Own.pair(alloc, "Two", 8000, &x, &y);
    defer two.destroy();
    two.loop = .{ 5, 900 };
    try t.expect(two.sample.louder().ptr == two.right.?.sample.clean.ptr and one.sample.louder().ptr == one.sample.clean.ptr);
    const part = try two.region(alloc, "Part", 100, 300);
    defer part.destroy();
    try t.expectEqualSlices(i16, two.right.?.sample.clean[100..300], part.right.?.sample.clean);
    const twin = try two.copy(alloc);
    defer twin.destroy();
    try t.expectEqual(two.loop, twin.loop);
    try t.expectEqualSlices(i16, two.right.?.sample.clean, twin.right.?.sample.clean);
    try t.expectError(error.NotASound, one.join(try .init(alloc, "Short", 8000, x[0..500])));
}
test "Wolf 16 converter precedes velocity even during reverse looping and stops on release" {
    const t = std.testing;
    var soft = Self{};
    var loud = Self{};
    for ([_]Model{ .studio, .punch, .pocket, .variable, .snap }) |model| {
        for ([_]*Self{ &soft, &loud }, [_]f64{ 0.25, 1 }) |w, velocity| {
            w.prepare(48000);
            w.setParameters(.{
                .model = model,
                .source = .grain_rim,
                .drive = 0.8,
                .bits = 8,
                .crush = 0.75,
                .reverse = 1,
                .loop = .forward,
                .loop_from = 0.07,
                .loop_to = 0.35,
                .sustain = 1,
                .cutoff = 0.92,
                .output = 0.15,
                .drop = 0,
                .release = 6,
            });
            w.press(7, -5, velocity, 1);
        }
        var peak: f64 = 0;
        for (0..12000) |_| {
            const x = loud.next()[0];
            peak = @max(peak, @abs(x));
            try t.expectApproxEqAbs(x * 0.25, soft.next()[0], 0.000001);
        }
        try t.expect(peak > 0.005 and loud.isActive());
        loud.lift(7);
        for (0..12000) |_| _ = loud.next();
        try t.expect(!loud.isActive());
    }
}

test "Wolf 16 cached coefficients follow live changes and a lower voice count preserves ringing notes" {
    var cached = Self{};
    var full = Self{};
    for ([_]f64{ 48000, 44100 }) |rate| {
        for ([_]*Self{ &cached, &full }) |w| {
            w.prepare(rate);
            w.setParameters(.{ .source = .grain_kick, .drop = 0 });
            w.trigger(0.85);
        }
        for (0..1024) |i| {
            for ([_]*Self{ &cached, &full }) |w| {
                switch (i) {
                    120 => w.parameters.cutoff = 0.6,
                    160 => w.parameters.output = 0.37,
                    180 => w.parameters.model = .punch,
                    200 => w.parameters.drive = 0.3,
                    220 => w.parameters.bits = 7,
                    240 => w.parameters.crush = 0.6,
                    280 => w.parameters.resonance = 0.8,
                    360 => w.press(1, 7, 0.9, 4),
                    420 => w.press(2, -2, 0.8, 1),
                    else => {},
                }
            }
            full.chain = null;
            full.voice_limit = polyphony;
            try std.testing.expectEqual(full.next(), cached.next());
        }
    }
}

test "Wolf 16 multimode taps preserve the input split and bypass independently for stereo" {
    var voices: [6]Voice = @splat(.{});
    const filter_set = Set.init(0.14, 0.77);
    var energy: [6]f32 = @splat(0);
    for (0..512) |i| {
        const x = Pair{ if (i == 0) 1 else 0, if (i == 4) -0.5 else 0 };
        var y: [6]Pair = undefined;
        for (&voices, &y, &energy, 0..) |*v, *out, *total, j| {
            out.* = v.filter(x, &filter_set, @fromBackingInt(@as(i32, @intCast(j))));
            total.* += @reduce(.Add, @abs(out.*));
        }
        inline for (0..2) |ch| {
            try std.testing.expectApproxEqAbs(x[ch], y[0][ch] + y[1][ch] + y[2][ch], 0.00001);
            try std.testing.expectApproxEqAbs(x[ch], y[1][ch] + y[3][ch], 0.00001);
            try std.testing.expectApproxEqAbs(y[4][ch], y[0][ch] - y[2][ch], 0.00001);
            try std.testing.expectEqual(x[ch], y[5][ch]);
        }
    }
    for (energy) |sum| try std.testing.expect(sum > 0.01 and sum < 20);
}
