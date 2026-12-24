//! Wolf 16, a sampler for one-shots that squeezes its sounds into four bits
//! per sample, as a console from the nineties does.
//! Ported from github.com/deastrobooking/Wolf-16-Sampler. The first sound is
//! the one it starts with. The other seven are new here, and so is ONE SHOT.
//! Its echo and its reverb are an effect of their own.
const std = @import("std");
const Control = @import("control.zig");
const Random = @import("math.zig").Random;
const share = Control.share;
const Self = @This();
const pi: f32 = std.math.pi;
const tau: f32 = std.math.tau;

pub const Source = enum(i32) { init_wolf, snare, closed_hat, open_hat, clap, tom, bell, howl, own };
/// Those that are built in.
const sources = std.enums.values(Source).len - 1;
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
};
pub const controls = [_]Control{
    .{ .field = "source", .name = "SOUND", .labels = &.{ "Init wolf", "Snare", "Closed hat", "Open hat", "Clap", "Tom", "Bell", "Howl", "Own sample" }, .initial = 0 },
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
};

/// As much as the memory of the original holds beside its echo is 80,000. No
/// sound here needs more than this.
const room = 26000;
pub const Sample = struct {
    data: []const i16 = &.{},
    rate: f32 = 44100,
    /// How far it swings, for a picture of it.
    outline: [200]u8 = @splat(0),

    fn init(data: []const i16, rate: f32) Sample {
        var s = Sample{ .data = data, .rate = rate };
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
    /// On a curve through four samples.
    fn read(s: *const Sample, position: f64) f32 {
        const i: i32 = @intFromFloat(@floor(position));
        const f: f32 = @floatCast(position - @floor(position));
        const g = f * f;
        const h = g * f;
        return s.at(i - 1) * (-0.5 * f + g - 0.5 * h) + s.at(i) * (1 - 2.5 * g + 1.5 * h) + s.at(i + 1) * (0.5 * f + 2 * g - 1.5 * h) + s.at(i + 2) * (-0.5 * g + 0.5 * h);
    }
};
/// Sixteen samples become nine bytes: a step size that they share, and four
/// bits for each.
pub const Squeezed = struct {
    pub const block = 9;
    pub fn size(samples: usize) usize {
        return (samples + 15) / 16 * block;
    }
    fn write(x: []const f32, out: []u8) void {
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
    fn whole(v: f32) i32 {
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
    sample: Sample,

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
        return restore(alloc, title, rate, part.len, bytes);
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
        return own;
    }
    pub fn destroy(own: *Own) void {
        own.alloc.free(own.sample.data);
        own.alloc.free(own.bytes);
        own.alloc.destroy(own);
    }
    pub fn name(own: *const Own) []const u8 {
        return own.text[0..own.letters];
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
        .init_wolf, .own => unreachable,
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
            .init_wolf, .own => unreachable,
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

parameters: Parameters = .{},
/// In half steps, from the wheel of a keyboard.
bend: f32 = 0,
sample_rate: f32 = 44100,
samples: [sources]Sample = undefined,
store: [sources][room]i16 = undefined,
/// The loaded sound that plays. The audio thread takes a new one with the next
/// hit and gives the old one back, because it never frees memory.
mine: ?*Own = null,
incoming: std.atomic.Value(?*Own) = .init(null),
outgoing: std.atomic.Value(?*Own) = .init(null),
/// Main thread: the one that was loaded last. It lives until the next one.
latest: ?*Own = null,
sounding: Source = .init_wolf,
playing: bool = false,
backwards: bool = false,
velocity: f32 = 1,
elapsed: f32 = 0,
position: f64 = 0,
first: i32 = 0,
last: i32 = 0,
window: f32 = 0,
stage: enum { off, attack, decay, sustain, release } = .off,
level: f32 = 0,
/// Per frame, as they were when the key went down.
steps: struct { attack: f32 = 1, decay: f32 = 0.001, release: f32 = 0.001, sustain: f32 = 0 } = .{},
wait: i32 = 0,
held: [2]f32 = @splat(0),
filters: [2][2]f32 = @splat(@splat(0)),
blocked: [2][2]f32 = @splat(@splat(0)),

pub fn prepare(self: *Self, rate: f64) void {
    self.sample_rate = @floatCast(@max(1000, rate));
    var work: [room]f32 = undefined;
    var bytes: [Squeezed.size(room)]u8 = undefined;
    for (&self.samples, &self.store, 0..) |*s, *data, i| {
        const x, const own_rate = make(@fromBackingInt(@intCast(i)), &work);
        Squeezed.write(x, &bytes);
        Squeezed.read(&bytes, data[0..x.len]);
        s.* = .init(data[0..x.len], own_rate);
    }
    self.reset();
}
pub fn deinit(self: *Self) void {
    for ([_]?*Own{ self.mine, self.incoming.raw, self.outgoing.raw }) |x| if (x) |own| own.destroy();
}
/// Main thread. The next hit plays it, if SOUND says so. It belongs to the
/// synth from here on.
pub fn load(self: *Self, own: *Own) void {
    if (self.outgoing.swap(null, .acquire)) |old| old.destroy();
    // Nobody hit the last one.
    if (self.incoming.swap(own, .acq_rel)) |old| old.destroy();
    self.latest = own;
}
fn take(self: *Self) void {
    if (self.outgoing.load(.acquire) != null) return;
    const own = self.incoming.swap(null, .acquire) orelse return;
    self.outgoing.store(self.mine, .release);
    self.mine = own;
}
/// Main thread: what the panel shows. Null if nothing is loaded.
pub fn seen(self: *const Self, source: Source) ?*const Sample {
    if (source != .own) return &self.samples[@intCast(@backingInt(source))];
    return if (self.latest) |own| &own.sample else null;
}
fn sound(self: *const Self) *const Sample {
    if (self.sounding != .own) return &self.samples[@intCast(@backingInt(self.sounding))];
    return if (self.mine) |own| &own.sample else &.{};
}
pub fn reset(self: *Self) void {
    self.playing = false;
    self.stage = .off;
    self.level = 0;
    self.window = 0;
    self.wait = 0;
    self.held = @splat(0);
    self.filters = @splat(@splat(0));
    self.blocked = @splat(@splat(0));
}
pub fn setParameters(self: *Self, p: Parameters) void {
    self.parameters = p;
}
fn perFrame(self: *const Self, ms: f32) f32 {
    if (ms <= 0.01) return 1;
    return 1 / (self.sample_rate * ms * 0.001);
}
pub fn trigger(self: *Self, velocity: f64) void {
    const p = &self.parameters;
    self.take();
    self.sounding = p.source;
    if (self.sound().data.len == 0) {
        self.playing = false;
        return;
    }
    self.velocity = @floatCast(std.math.clamp(velocity, 0, 1));
    self.elapsed = 0;
    self.frame();
    self.backwards = p.reverse != 0;
    self.position = @floatFromInt(if (self.backwards) self.last else self.first);
    self.window = 0;
    self.steps = .{ .attack = self.perFrame(p.attack), .decay = self.perFrame(p.decay), .release = self.perFrame(p.release), .sustain = std.math.clamp(p.sustain, 0, 1) };
    self.stage = if (self.steps.attack >= 1) .decay else .attack;
    self.level = if (self.stage == .decay) 1 else 0;
    self.playing = true;
}
pub fn release(self: *Self) void {
    if (self.parameters.one_shot == 0 and self.stage != .off) self.stage = .release;
}
pub fn isActive(self: *const Self) bool {
    if (self.playing) return true;
    for (self.filters) |f| for (f) |x| if (@abs(x) > 0.000001) return true;
    return false;
}
/// Which part of the sound plays.
fn frame(self: *Self) void {
    const p = &self.parameters;
    const end = @as(i32, @intCast(self.sound().data.len)) - 1;
    const e: f32 = @floatFromInt(end);
    const a = std.math.clamp(@min(p.start, p.end), 0, 1);
    const b = std.math.clamp(@max(p.start, p.end), 0, 1);
    self.first = std.math.clamp(@as(i32, @intFromFloat(@floor(a * e))), 0, end);
    self.last = std.math.clamp(@as(i32, @intFromFloat(@ceil(b * e))), 0, end);
    if (self.last <= self.first + 8) self.last = @min(end, self.first + 8);
}
fn envelope(self: *Self) f32 {
    const s = &self.steps;
    switch (self.stage) {
        .attack => {
            self.level += s.attack;
            if (self.level >= 1) {
                self.level = 1;
                self.stage = .decay;
            }
        },
        .decay => {
            self.level -= s.decay * (1 - s.sustain);
            if (self.level <= s.sustain) {
                self.level = s.sustain;
                self.stage = .sustain;
            }
        },
        .sustain => self.level = s.sustain,
        .release => {
            self.level -= s.release;
            if (self.level <= 0) {
                self.level = 0;
                self.stage = .off;
            }
        },
        .off => self.level = 0,
    }
    return std.math.clamp(self.level, 0, 1);
}
/// The ends of the part fade, so that nothing clicks.
fn edges(self: *const Self) f32 {
    const from = self.position - @as(f64, @floatFromInt(self.first));
    const to = @as(f64, @floatFromInt(self.last)) - self.position;
    if (self.last <= self.first or from < 0 or to < 0) return 0;
    const long = std.math.clamp(@as(i32, @intFromFloat(self.sample_rate * 0.006)), 4, @max(4, @divTrunc(self.last - self.first, 2)));
    const n: f32 = @floatFromInt(long);
    const g = std.math.clamp(@min(1, @as(f32, @floatCast(from)) / n, @as(f32, @floatCast(to)) / n), 0, 1);
    return g * g * (3 - 2 * g);
}
fn voice(self: *Self) [2]f32 {
    if (!self.playing) return @splat(0);
    const p = &self.parameters;
    self.frame();
    const level = self.envelope();
    if (self.stage == .off or level <= 0.000001) {
        self.playing = false;
        return @splat(0);
    }
    const goal = self.edges();
    const step = std.math.clamp(1 / (self.sample_rate * 0.003), 0.0001, 1);
    self.window = if (self.window < goal) @min(goal, self.window + step) else @max(goal, self.window - step);
    const lo: f64 = @floatFromInt(self.first);
    const hi: f64 = @floatFromInt(self.last);
    if ((self.position < lo or self.position > hi) and self.window <= 0.0001) {
        self.playing = false;
        return @splat(0);
    }
    const s = self.sound();
    const x = s.read(self.position) * self.window * level * self.velocity;
    const octaves = (@as(f64, p.tune) + self.bend) / 12 + @as(f64, p.drop) * 2.25 * @exp(-@as(f64, self.elapsed) / 0.042);
    const speed = @as(f64, s.rate) / self.sample_rate * @exp2(octaves);
    self.position += if (self.backwards) -speed else speed;
    self.elapsed += 1 / self.sample_rate;
    if ((self.position < lo - 4 or self.position > hi + 4) and self.window <= 0.0001) self.playing = false;
    const pan = std.math.clamp(p.pan, -1, 1);
    return .{ x * @sqrt(0.5 * (1 - pan)), x * @sqrt(0.5 * (1 + pan)) };
}
fn filter(self: *Self, side: usize, x: f32, g: f32, k: f32) f32 {
    const f = &self.filters[side];
    const a1 = 1 / (1 + g * (g + k));
    const a2 = g * a1;
    const v3 = x - f[1];
    const v1 = a1 * f[0] + a2 * v3;
    const v2 = f[1] + a2 * f[0] + g * a2 * v3;
    f[0] = std.math.clamp(2 * v1 - f[0], -8, 8);
    f[1] = std.math.clamp(2 * v2 - f[1], -8, 8);
    return v2;
}
pub fn next(self: *Self) [2]f64 {
    const p = &self.parameters;
    var x = self.voice();
    const hold = std.math.clamp(@as(i32, @intFromFloat(1 + p.crush * p.crush * 95)), 1, 96);
    if (hold > 1) {
        if (self.wait <= 0) {
            self.held = x;
            self.wait = hold;
        }
        x = self.held;
        self.wait -= 1;
    }
    const steps = @exp2(std.math.clamp(p.bits, 4, 16) - 1);
    const open = std.math.clamp(p.cutoff, 0, 1);
    const hz = std.math.clamp(34 * std.math.pow(f32, 20000.0 / 34.0, open * open), 20, self.sample_rate * 0.46);
    const g = @tan(pi * hz / self.sample_rate);
    const k = 1 / std.math.clamp(0.62 + p.resonance * 7, 0.45, 10);
    const gain = std.math.pow(f32, std.math.clamp(p.output, 0, 1), 1.35) * 1.45;
    var out: [2]f64 = undefined;
    for (&out, x, 0..) |*y, v, side| {
        var z = std.math.tanh(v * (1 + 23 * std.math.clamp(p.drive, 0, 1)));
        if (p.fold > 0.0001) z += (@sin(z * pi * (1 + p.fold * 5)) + std.math.tanh(z * (1 + p.fold * 8)) - z * 2) * p.fold * 0.5;
        z = @round(z * steps) / steps;
        z = std.math.clamp(self.filter(side, z, g, k) * gain, -1, 1);
        const b = &self.blocked[side];
        const free = z - b[0] + 0.995 * b[1];
        b.* = .{ z, free };
        y.* = std.math.clamp(free, -1, 1);
    }
    return out;
}
