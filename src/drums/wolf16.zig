//! Wolf 16, a sampler that squeezes its sounds into four bits per sample, as a
//! console from the nineties does.
//! Ported from github.com/deastrobooking/Wolf-16-Sampler, which is a drum with
//! one voice. `trigger` plays it like that. The first sound is the one it starts
//! with. The other seven are new here, and so are ONE SHOT and `press`, which
//! gives the keys of a keyboard their pitch and a voice each.
//! Its echo and its reverb are an effect of their own.
//! LOOP, TOUCH and the `Pack`, which puts many sounds across the keys, are new too.
//! MODEL chooses the machine the sound seems to come from, and `Cue` lets a
//! tracker say for one hit where the sound begins and which way it runs.
const std = @import("std");
const Control = @import("control.zig");
const Random = @import("math.zig").Random;
const share = Control.share;
const Self = @This();
const pi: f32 = std.math.pi;
const tau: f32 = std.math.tau;

pub const Source = enum(i32) { init_wolf, snare, closed_hat, open_hat, clap, tom, bell, howl, own };
/// How a machine holds a sound and reads it back. Console is the four bit blocks
/// that Wolf 16 began with. The others are sketches from what is known of the
/// samplers of their day, not measured copies.
pub const Model = enum(i32) { console, clean, home, beat, rack, early };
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
};
/// The rate of the memory of the drum machine.
const beat_rate = 26040;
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
    model: Model = .console,
    loop: Loop = .off,
    loop_from: f32 = 0,
    loop_to: f32 = 1,
    loop_fade: f32 = 0.1,
    touch: f32 = 0.25,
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
    .{ .field = "model", .name = "MODEL", .labels = &.{ "Console 4", "Clean 16", "Home 8", "Beat 12", "Rack 12", "Early 8" }, .initial = 0 },
    .{ .field = "loop", .name = "LOOP", .labels = &.{ "Off", "Forward", "To and fro" }, .initial = 0 },
    .{ .field = "loop_from", .name = "L FROM", .max = 990, .initial = 0, .per = 1000, .digits = 1 },
    .{ .field = "loop_to", .name = "L TO", .min = 10, .max = 1000, .initial = 1000, .per = 1000, .digits = 1 },
    share("loop_fade", "L FADE", 10),
    share("touch", "TOUCH", 25),
};

/// As much as the memory of the original holds beside its echo is 80,000. No
/// sound here needs more than this.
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
        return @as(f32, @floatFromInt(s.clean[@intCast(std.math.clamp(i, 0, @as(i32, @intCast(s.clean.len)) - 1))])) / 32768;
    }
    /// On a curve through four samples.
    fn read(s: *const Sample, position: f64) f32 {
        const i: i32 = @intFromFloat(@floor(position));
        return curve(.{ s.at(i - 1), s.at(i), s.at(i + 1), s.at(i + 2) }, @floatCast(position - @floor(position)));
    }
    fn curve(x: [4]f32, f: f32) f32 {
        const g = f * f;
        const h = g * f;
        return x[0] * (-0.5 * f + g - 0.5 * h) + x[1] * (1 - 2.5 * g + 1.5 * h) + x[2] * (0.5 * f + 2 * g - 1.5 * h) + x[3] * (-0.5 * g + 0.5 * h);
    }
    /// What the converter of a model gives for this place.
    fn fetch(s: *const Sample, model: Model, position: f64) f32 {
        const i: i32 = @intFromFloat(@floor(position));
        const f: f32 = @floatCast(position - @floor(position));
        switch (model) {
            .console => return s.read(position),
            .clean => return curve(.{ s.whole(i - 1), s.whole(i), s.whole(i + 1), s.whole(i + 2) }, f),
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
            .early => {
                const x = s.whole(i);
                const code = steps(std.math.sign(x) * std.math.log1p(255 * @abs(x)) / std.math.log1p(@as(f32, 255)), 8);
                return std.math.sign(code) * (std.math.pow(f32, 256, @abs(code)) - 1) / 255;
            },
        }
    }
    fn steps(x: f32, bits: u4) f32 {
        const n: f32 = @floatFromInt(@as(i32, 1) << (bits - 1));
        return std.math.clamp(@round(x * n) / n, -1, 1 - 1 / n);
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
        own.refs -= 1;
        if (own.refs > 0) return;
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
    tone: [2][2]f32 = @splat(@splat(0)),
    /// What it gave last, and what is left of the note that it cut off.
    given: [2]f64 = @splat(0),
    rest: [2]f64 = @splat(0),

    fn start(v: *Voice, w: *const Self, velocity: f64) void {
        const p = &w.parameters;
        v.sounding = p.source;
        if (w.sound(v).data.len == 0) {
            v.playing = false;
            return;
        }
        v.velocity = @floatCast(std.math.clamp(velocity, 0, 1));
        v.elapsed = 0;
        v.frame(w);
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
        for (v.filters, v.blocked, v.rest) |f, b, r| {
            if (@max(@abs(f[0]), @abs(f[1])) > 0.000001 or @max(@abs(b[1]), @abs(r)) > 0.00001) return true;
        }
        return false;
    }
    /// How much it would be missed.
    fn worth(v: *const Voice) u2 {
        return if (!v.playing) 0 else if (v.stage == .release) 1 else 2;
    }
    /// Which part of the sound plays.
    fn frame(v: *Voice, w: *const Self) void {
        const p = &w.parameters;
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
        const g = std.math.clamp(@min(1, @as(f32, @floatCast(from)) / n, @as(f32, @floatCast(to)) / n), 0, 1);
        return g * g * (3 - 2 * g);
    }
    fn read(v: *Voice, w: *const Self) [2]f32 {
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
        const step = std.math.clamp(1 / (w.sample_rate * 0.003), 0.0001, 1);
        v.window = if (v.window < goal) @min(goal, v.window + step) else @max(goal, v.window - step);
        const lo: f64 = @floatFromInt(v.first);
        const hi: f64 = @floatFromInt(v.last);
        if ((v.position < lo or v.position > hi) and v.window <= 0.0001) {
            v.playing = false;
            return @splat(0);
        }
        const octaves = (@as(f64, p.tune) + w.bend + v.bent + v.shift) / 12 + @as(f64, p.drop) * 2.25 * @exp(-@as(f64, v.elapsed) / 0.042);
        const speed = @as(f64, s.rate) / w.sample_rate * @exp2(octaves);
        var heard = s.fetch(p.model, v.position);
        const back = v.backwards != v.returns;
        if (v.ring.on) heard = v.ring.blend(s, p.model, heard, v.position, back);
        if (p.model != .console) heard = v.shade(p.model, heard, @floatCast(speed), w.sample_rate);
        const x = heard * v.window * level * v.velocity * (1 + p.touch * v.pressed);
        v.position += if (back) -speed else speed;
        if (v.ring.on) v.ring.turn(&v.position, back, &v.returns);
        v.elapsed += 1 / w.sample_rate;
        if ((v.position < lo - 4 or v.position > hi + 4) and v.window <= 0.0001) v.playing = false;
        const pan = std.math.clamp(p.pan, -1, 1);
        return .{ x * @sqrt(0.5 * (1 - pan)), x * @sqrt(0.5 * (1 + pan)) };
    }
    /// The filters that follow the converter. A clean machine and the drum
    /// machine at its best have next to none.
    fn shade(v: *Voice, model: Model, x: f32, speed: f32, rate: f32) f32 {
        // As many frames of the sound as pass in a second.
        const clock = speed * rate;
        const hz: f32, const damp: [2]f32, const count: usize = switch (model) {
            .console, .clean => return x,
            .home => .{ 4900, .{ 1.414, 0 }, 1 },
            .beat => .{ 11000, .{ 1.6, 0 }, 1 },
            // Four poles that follow the clock, so a sound played low is dark.
            .rack => .{ 0.45 * clock, .{ 1.848, 0.765 }, 2 },
            .early => .{ 0.42 * clock, .{ 1.414, 0 }, 1 },
        };
        const g = @tan(pi * std.math.clamp(hz, 40, rate * 0.45) / rate);
        var y = x;
        for (v.tone[0..count], damp[0..count]) |*f, k| {
            const a1 = 1 / (1 + g * (g + k));
            const a2 = g * a1;
            const v3 = y - f[1];
            const v1 = a1 * f[0] + a2 * v3;
            const v2 = f[1] + a2 * f[0] + g * a2 * v3;
            f.* = .{ 2 * v1 - f[0], 2 * v2 - f[1] };
            y = v2;
        }
        return y;
    }
    fn filter(v: *Voice, side: usize, x: f32, g: f32, k: f32) f32 {
        const f = &v.filters[side];
        const a1 = 1 / (1 + g * (g + k));
        const a2 = g * a1;
        const v3 = x - f[1];
        const v1 = a1 * f[0] + a2 * v3;
        const v2 = f[1] + a2 * f[0] + g * a2 * v3;
        f[0] = std.math.clamp(2 * v1 - f[0], -8, 8);
        f[1] = std.math.clamp(2 * v2 - f[1], -8, 8);
        return v2;
    }
    fn next(v: *Voice, w: *const Self, c: *const Chain) [2]f64 {
        const p = &w.parameters;
        v.pressed += (v.pressure - v.pressed) * c.reach;
        var g = c.g;
        // A key that is held harder also opens the filter.
        if (p.touch * v.pressed > 0.0005 and p.cutoff < 1) g = tangent(p.cutoff + (1 - p.cutoff) * p.touch * v.pressed, w.sample_rate);
        var x = v.read(w);
        if (c.hold > 1) {
            if (v.wait <= 0) {
                v.held = x;
                v.wait = c.hold;
            }
            x = v.held;
            v.wait -= 1;
        }
        for (&v.given, &v.rest, x, 0..) |*y, *r, dry, side| {
            var z = std.math.tanh(dry * (1 + 23 * std.math.clamp(p.drive, 0, 1)));
            if (p.fold > 0.0001) z += (@sin(z * pi * (1 + p.fold * 5)) + std.math.tanh(z * (1 + p.fold * 8)) - z * 2) * p.fold * 0.5;
            z = @round(z * c.steps) / c.steps;
            z = std.math.clamp(v.filter(side, z, g, c.k) * c.gain, -1, 1);
            const b = &v.blocked[side];
            const free = z - b[0] + 0.995 * b[1];
            b.* = .{ z, free };
            y.* = std.math.clamp(free, -1, 1) + r.*;
            r.* *= w.fall;
        }
        return v.given;
    }
};
/// What is the same for every voice during a frame.
const Chain = struct { hold: i32, steps: f32, g: f32, k: f32, gain: f32, reach: f32 };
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
            a = @intCast(@min(told.?[0], s.data.len - 1));
            b = @intCast(@min(told.?[1], s.data.len - 1));
        } else {
            const all: f32 = @floatFromInt(n - 1);
            a = @max(a, @as(i32, @intFromFloat(@round(@min(p.loop_from, p.loop_to) * all))));
            b = @min(b, @as(i32, @intFromFloat(@round(@max(p.loop_from, p.loop_to) * all))));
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
            while (i < wide) : (i += 3) off += @abs(s.whole(a + i) - s.whole(at + i));
            if (off < least_off) {
                least_off = off;
                best = at;
            }
        }
        return best;
    }
    /// What is heard as the seam comes near: more and more of the other side.
    fn blend(r: *const Ring, s: *const Sample, model: Model, x: f32, position: f64, back: bool) f32 {
        if (r.fade < 1) return x;
        const long = r.to - r.from;
        const left = if (back) position - r.from else r.to - position;
        if (left < 0 or left >= r.fade) return x;
        const other = if (back) position + long else position - long;
        if (other > @as(f64, @floatFromInt(s.data.len - 1))) return x;
        const share_of_it: f32 = @floatCast(1 - left / r.fade);
        return x + (s.fetch(model, other) - x) * share_of_it;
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
turns: u64 = 0,

pub fn prepare(self: *Self, rate: f64) void {
    self.sample_rate = @floatCast(@max(1000, rate));
    self.fall = @exp(-1 / (0.001 * @as(f64, self.sample_rate)));
    self.slow = @exp(-1 / (0.01 * self.sample_rate));
    self.samples = Built.get();
    self.reset();
}
/// All samplers share what is built in. The first one makes it.
const Built = struct {
    var state: std.atomic.Value(enum(u8) { none, busy, there }) = .init(.none);
    var samples: [sources]Sample = undefined;
    var store: [sources][room]i16 = undefined;
    var fine: [sources][room]i16 = undefined;
    fn get() *const [sources]Sample {
        if (state.load(.acquire) == .there) return &samples;
        if (state.cmpxchgStrong(.none, .busy, .acquire, .acquire) != null) {
            // Another thread is at it.
            while (state.load(.acquire) != .there) std.Thread.yield() catch std.atomic.spinLoopHint();
            return &samples;
        }
        var work: [room]f32 = undefined;
        var bytes: [Squeezed.size(room)]u8 = undefined;
        for (&samples, &store, 0..) |*s, *data, i| {
            const x, const own_rate = make(@fromBackingInt(@intCast(i)), &work);
            Squeezed.write(x, &bytes);
            Squeezed.read(&bytes, data[0..x.len]);
            s.* = .init(data[0..x.len], own_rate);
            for (x, fine[i][0..x.len]) |v, *y| y.* = @intCast(Squeezed.whole(v));
            s.clean = fine[i][0..x.len];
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
    v.shift = 0;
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
    const v = pick(self.voices[0..std.math.clamp(count, 1, polyphony)], hand);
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
    for (&self.voices) |*v| if (v.sounds()) return true;
    return false;
}
pub fn next(self: *Self) [2]f64 {
    const p = &self.parameters;
    const c = Chain{
        .hold = std.math.clamp(@as(i32, @intFromFloat(1 + p.crush * p.crush * 95)), 1, 96),
        .steps = @exp2(std.math.clamp(p.bits, 4, 16) - 1),
        .g = tangent(p.cutoff, self.sample_rate),
        .k = 1 / std.math.clamp(0.62 + p.resonance * 7, 0.45, 10),
        .gain = std.math.pow(f32, std.math.clamp(p.output, 0, 1), 1.35) * 1.45,
        .reach = 1 - self.slow,
    };
    var out = self.voices[0].next(self, &c);
    for (self.voices[1..]) |*v| if (v.sounds()) {
        for (&out, v.next(self, &c)) |*y, x| y.* += x;
    };
    return out;
}
