//! One live reader at the input of an audio strip. The main thread owns
//! recordings and controls. The callback owns both playheads, including while
//! the song is stopped. It never opens files, allocates or releases recordings.
const std = @import("std");
const Wide = @import("wide").Value;
const sig = @import("../rack/signal.zig");
const Tape = @import("../rack/tape.zig");
const Tempo = @import("../rack/tempo.zig");
const Sound = Tape.Sound;
const Pins = @import("../rack/pins.zig");
const Relay = @import("../rack/score.zig").Relay;
const Exchange = @import("../rack/exchange.zig").Exchange;
const Ring = @import("../rack/ring.zig").Ring;
const Stretch = @import("../rack/stretch.zig");
const Pair = sig.Pair;
const both = sig.both;
const Deck = @This();

pub const Side = enum { left, thru, right };
pub const Settings = struct {
    bpm: f64 = 120,
    anchor: f64 = 0, // source seconds at beat zero
    speed: f64 = 1, // free-running ratio
    sync: bool = false,
    phase: bool = false,
    quantize: bool = false,
    slip: bool = true,
    lock: bool = false,
    cue: bool = false, // dry, pre-fader to Cue 1
    level: f32 = 1,
    side: Side = .thru,
    cross: f32 = 0.5,

    pub fn gain(s: Settings) f32 {
        const x = switch (s.side) {
            .left => 1 - s.cross,
            .right => s.cross,
            .thru => return s.level,
        };
        return s.level * @sin(x * (std.math.pi / 2.0));
    }
    pub fn ruler(s: *const Settings, rate: f64, pins: []const Pins.Pin) Ruler {
        return .{ .pins = pins, .rate = rate, .bpm = s.bpm, .anchor = s.anchor * rate };
    }
};

/// Where the beats of a recording are, in its frames. A steady one needs no pins.
pub const Ruler = struct {
    pins: []const Pins.Pin,
    rate: f64,
    bpm: f64,
    /// The frame of beat zero.
    anchor: f64,

    /// Even frames, as the pins count them.
    pub fn period(r: *const Ruler) f64 {
        return r.rate * 60 / r.bpm;
    }
    pub fn beatAt(r: *const Ruler, frame: f64) f64 {
        return (Pins.placeOf(r.pins, frame) - Pins.placeOf(r.pins, r.anchor)) / r.period();
    }
    pub fn frameAt(r: *const Ruler, beat: f64) f64 {
        return Pins.frameOf(r.pins, Pins.placeOf(r.pins, r.anchor) + beat * r.period());
    }
    /// How much faster than on average the recording goes there.
    pub fn pace(r: *const Ruler, frame: f64) f64 {
        if (r.pins.len < 2) return 1;
        return 1 / Pins.slope(r.pins, Pins.leg(r.pins, Pins.placeOf(r.pins, frame), true));
    }
};

pub const Command = union(enum) {
    play: bool,
    toggle,
    /// Immediate seek in source seconds. Keeps play/pause.
    seek: f64,
    /// Start from source seconds, optionally on the next host beat.
    launch: f64,
    /// Relative jump in source beats.
    jump: f64,
    /// Signed seconds of platter travel. Bend when playing without touch.
    jog: f64,
    touch: bool,
    /// Length in beats. Zero releases. A roll rejoins the unbroken take.
    loop: f64,
    roll: f64,
};

pub const Status = struct {
    seconds: f64 = 0,
    /// Straight source seconds ending at the playhead, for editable capture.
    captured: f64 = 0,
    speed: f64 = 0,
    playing: bool = false,
    queued: bool = false,
    touching: bool = false,
    looping: bool = false,
    rolling: bool = false,
    loop_start: f64 = 0,
    loop_beats: f64 = 0,
    loop_end: f64 = 0,
    locked: bool = false,
    /// Frames on the varispeed reader beyond key lock's supported speed.
    fallback: u64 = 0,
    dropped: u32 = 0,
    /// When that was, in ticks of the performance, and how many of them make a second. Decks
    /// report one after another, and one can already be a buffer ahead of the next.
    heard: f64 = 0,
    pace: f64 = 0,

    /// The same deck as it was at an earlier moment, on straight playback.
    pub fn earlier(x: Status, heard: f64) Status {
        if (x.pace <= 0 or heard >= x.heard) return x;
        const back = (x.heard - heard) / x.pace * x.speed;
        var y = x;
        y.heard = heard;
        y.seconds = @max(0, x.seconds - back);
        y.captured = @max(0, x.captured - back);
        return y;
    }
};

/// The signal and queued commands carry the same serial. A press for the
/// record being ejected must never reach its replacement.
const Source = struct {
    alloc: std.mem.Allocator,
    sound: ?*Sound,
    serial: u64,
    next: ?*Source = null,
    pub fn destroy(x: *Source) void {
        if (x.sound) |s| s.release();
        x.alloc.destroy(x);
    }
};
/// The pins of the record with the same serial. The main thread counts who uses them.
const Rule = struct {
    alloc: std.mem.Allocator,
    pins: ?*Pins,
    serial: u64,
    next: ?*Rule = null,
    pub fn destroy(x: *Rule) void {
        if (x.pins) |p| p.release();
        x.alloc.destroy(x);
    }
};
const Controls = struct { values: Settings = .{}, gain: f32 = 1 };
const Event = struct { serial: u64, command: Command };
const Report = struct { serial: u64 = 0, state: Status = .{} };
const budget = 64;

// Main thread. `sound` is borrowed from the latest Source until load/deinit.
sound: ?*Sound = null,
settings: Settings = .{},
/// Where the beats of the record are, if it does not keep its tempo.
pins: ?*Pins = null,
serial: u64 = 0,
// Shared.
/// What keeps the key. It comes with the first record.
stretch: std.atomic.Value(?*Stretch.Pool(1)) = .init(null),
source: Relay(Source) = .{},
rules: Relay(Rule) = .{},
controls: Exchange(Controls) = .{ .slots = @splat(.{}) },
report: Exchange(Report) = .{ .slots = @splat(.{}) },
events: Ring(Event, budget) = .{},
lost: Wide(u64) = .init(0),
// Audio thread only.
head: Head = .{},
output: Output = .{},

/// Retains an immutable recording. Null ejects it. Failure leaves the
/// currently playing record and any queued launch untouched. The beats of a new one are
/// steady until `pin` says something else.
pub fn load(d: *Deck, alloc: std.mem.Allocator, sound: ?*Sound) !void {
    if (sound) |s| {
        if (s.frames.len == 0 or !(s.rate >= Sound.slowest and s.rate <= Sound.fastest)) return error.NotASound;
        Tape.prepare();
        if (d.stretch.raw == null) d.stretch.store(try .create(alloc), .release);
    }
    const x = try alloc.create(Source);
    d.serial +%= 1;
    if (sound) |s| s.refs += 1;
    x.* = .{ .alloc = alloc, .sound = sound, .serial = d.serial };
    d.sound = sound;
    if (d.pins) |old| old.release();
    d.pins = null;
    d.source.give(x);
}

/// The beats of the record are where these say. They have to fit, see `Pins.fits`, and
/// fewer than two say nothing.
pub fn pin(d: *Deck, alloc: std.mem.Allocator, items: []const Pins.Pin) !void {
    if (items.len < 2 and d.pins == null) return;
    const x = try alloc.create(Rule);
    errdefer alloc.destroy(x);
    const new = try Pins.create(alloc, items);
    if (new) |p| p.refs += 1;
    x.* = .{ .alloc = alloc, .pins = new, .serial = d.serial };
    if (d.pins) |old| old.release();
    d.pins = new;
    d.rules.give(x);
}

/// Main thread. Null if there is no record.
pub fn ruler(d: *const Deck) ?Ruler {
    return d.settings.ruler((d.sound orelse return null).rate, Pins.listOf(d.pins));
}

pub fn collect(d: *Deck) void {
    d.source.collect();
    d.rules.collect();
}

/// Once the callback can no longer reach this deck.
pub fn deinit(d: *Deck) void {
    if (d.stretch.raw) |x| x.destroy();
    d.source.deinit();
    d.rules.deinit();
    if (d.pins) |old| old.release();
    d.pins = null;
}

fn limit(v: anytype, lo: @TypeOf(v), hi: @TypeOf(v), fallback: @TypeOf(v)) @TypeOf(v) {
    return if (std.math.isFinite(v)) std.math.clamp(v, lo, hi) else fallback;
}

pub fn set(d: *Deck, settings: Settings) void {
    var s = settings;
    s.bpm = limit(s.bpm, 20, 400, 120);
    s.speed = limit(s.speed, 0.25, 4, 1);
    s.anchor = limit(s.anchor, -Sound.seconds, Sound.seconds, 0);
    s.cross = limit(s.cross, 0, 1, 0.5);
    s.level = limit(s.level, 0, 2, 1);
    d.settings = s;
    d.controls.publish(&.{ .values = s, .gain = s.gain() });
}

pub fn send(d: *Deck, command: Command) void {
    if (d.sound == null) return;
    switch (command) {
        .seek, .jump, .launch, .jog, .loop, .roll => |x| if (!std.math.isFinite(x)) return,
        else => {},
    }
    // A turn of the jog wheel holds nothing that would have to be let go again.
    if (!d.events.push(.{ .serial = d.serial, .command = command }) and command != .jog) d.lost.store(d.serial, .release);
}

/// One coherent snapshot even if the callback is already on the next block.
pub fn status(d: *Deck) Status {
    const x = d.report.take() orelse d.report.current();
    var result = if (x.serial == d.serial) x.state else Status{};
    result.dropped = d.events.rejected.load(.monotonic);
    return result;
}

/// Audio thread. A pause or ejection may still have a short tail to deliver.
pub fn awake(d: *const Deck) bool {
    return d.head.playing or d.head.touching or d.head.launch != null or d.output.fading() or
        d.source.waiting() or d.rules.waiting() or !d.events.empty() or d.lost.load(.monotonic) != 0 or
        (d.source.now != null and d.controls.waiting());
}

fn fl(n: anytype) f64 {
    return @floatFromInt(n);
}

/// Source positions here are fractional frames, host launch times are ticks.
const Head = struct {
    const Launch = struct { at: f64, start: ?f64 };
    const Loop = struct { start: f64, end: f64, roll: bool };
    const Clock = enum { performance, song, synq };
    const Grid = struct { tick: f64, increment: f64 };
    const beat = 960;
    const epsilon = 0.000001;

    at: f64 = 0,
    since: f64 = 0,
    playing: bool = false,
    touching: bool = false,
    clock: Clock = .performance,
    launch: ?Launch = null,
    loop: ?Loop = null,
    /// What the slip head plays during a roll or scratch.
    under: ?Loop = null,
    target: f64 = 0,
    shadow: f64 = 0,
    velocity: f64 = 0,
    /// How much of a scratch is heard. It rises from nothing, or else it would click.
    grip: f32 = 0,
    bend: f64 = 0,
    speed: f64 = 0,
    /// Frames since key lock has taken over, if it has.
    lock: ?usize = null,
    fallback: u64 = 0,
    pins: []const Pins.Pin = &.{},

    fn rolling(h: *const Head) bool {
        return if (h.loop) |l| l.roll else false;
    }

    fn readout(h: *const Head, s: *const Sound, c: *const Settings) Status {
        return .{
            .seconds = h.at / s.rate,
            .captured = if (h.touching or h.rolling()) 0 else @max(0, h.at - h.since) / s.rate,
            .speed = if (h.touching) h.velocity else if (h.playing) h.speed * (1 + h.bend) else 0,
            .playing = h.playing,
            .queued = h.launch != null,
            .touching = h.touching,
            .locked = h.playing and h.lock != null,
            .fallback = h.fallback,
            .looping = h.loop != null and !h.rolling(),
            .rolling = h.rolling(),
            .loop_start = if (h.loop) |l| l.start / s.rate else 0,
            .loop_beats = if (h.loop) |l| h.long(l, s, c) else 0,
            .loop_end = if (h.loop) |l| l.end / s.rate else 0,
        };
    }

    /// Beats in a loop.
    fn long(h: *const Head, l: Loop, s: *const Sound, c: *const Settings) f64 {
        if (h.pins.len < 2) return (l.end - l.start) / s.rate * c.bpm / 60;
        const r = c.ruler(s.rate, h.pins);
        return r.beatAt(l.end) - r.beatAt(l.start);
    }

    fn move(h: *Head, at: f64) void {
        h.at = at;
        h.since = at;
        h.loop = null;
        h.under = null;
        h.touching = false;
        h.bend = 0;
        h.lock = null;
    }

    fn release(h: *Head, c: *const Settings) void {
        if (h.rolling() or (h.touching and c.slip)) {
            const restore = h.under;
            h.move(h.shadow);
            h.loop = restore;
        } else if (h.touching) h.move(h.at);
    }

    fn start(h: *Head, at: ?f64, end: f64) void {
        if (at) |x| h.move(x) else if (h.at >= end) h.move(0);
        h.playing = true;
        h.launch = null;
    }

    fn nextBeat(tick: f64) f64 {
        return @ceil((tick - epsilon) / beat) * beat;
    }

    /// Link keeps ticking through a local start, jump or pause. Its beat runs at
    /// the shared tempo even while the song catches up to the other players.
    fn grid(h: *Head, ctx: *const sig.Context, from: usize) Grid {
        const clock: Clock = if (ctx.synq_ticks != null) .synq else if (ctx.playing) .song else .performance;
        const increment = if (clock == .synq) ctx.tempo * Tempo.unit / ctx.rate else ctx.increment;
        const tick = (ctx.synq_ticks orelse if (ctx.playing) ctx.position else ctx.performance) + fl(from) * increment;
        if (h.launch) |*q| {
            if (clock == .synq or h.clock == .synq) {
                // A different session can put beat zero far in the past or future.
                // Keep the queued cue on the next beat of the new grid. Allow a
                // frame of clock rounding as we cross the original boundary.
                if (clock != h.clock or q.at - tick >= beat - epsilon or tick - q.at > 2 * increment)
                    q.at = nextBeat(tick);
            } else if (h.clock != clock or (from == 0 and ctx.jump)) h.launch = null;
        }
        h.clock = clock;
        return .{ .tick = tick, .increment = increment };
    }

    /// Returns true for a discontinuity that needs a short crossfade.
    fn apply(h: *Head, command: Command, c: *const Settings, s: *const Sound, tick: f64) bool {
        const rate: f64 = s.rate;
        const end = fl(s.frames.len);
        const beats_of = c.ruler(rate, h.pins);
        const bent = h.pins.len > 1;
        const period = beats_of.period();
        switch (command) {
            .toggle, .play, .launch => {
                const go = switch (command) {
                    .toggle => !(h.playing or h.launch != null),
                    .play => |on| on,
                    .launch => true,
                    else => unreachable,
                };
                if (!go) {
                    h.launch = null;
                    h.release(c);
                    h.playing = false;
                    h.lock = null;
                    h.bend = 0;
                    return true;
                }
                const at = if (command == .launch) std.math.clamp(command.launch * rate, 0, end) else null;
                if (at == null and h.playing) return false;
                const boundary = nextBeat(tick);
                if (c.quantize and boundary > tick + epsilon) {
                    h.launch = .{ .at = boundary, .start = at };
                    return false;
                }
                h.start(at, end);
                return true;
            },
            .seek, .jump => |x| {
                const at = if (command == .seek) x * rate else if (bent) beats_of.frameAt(beats_of.beatAt(h.at) + x) else h.at + x * period;
                h.launch = null;
                h.move(std.math.clamp(at, 0, end));
                return true;
            },
            .touch => |on| {
                if (h.touching == on) return false;
                if (on) {
                    h.release(c);
                    h.launch = null;
                    const loop = h.loop;
                    h.move(h.at);
                    h.under = loop;
                    h.target = h.at;
                    h.shadow = h.at;
                    h.velocity = 0;
                    h.grip = 0;
                    h.touching = true;
                } else h.release(c);
                return true;
            },
            .jog => |delta| {
                if (h.touching) {
                    h.target = std.math.clamp(h.target + delta * rate, 0, end);
                } else if (h.playing) {
                    h.bend = std.math.clamp(h.bend + delta * 8, -0.08, 0.08);
                } else {
                    h.move(std.math.clamp(h.at + delta * rate, 0, end));
                }
            },
            .loop, .roll => |beats| {
                const roll = command == .roll;
                if (beats <= 0) {
                    if (h.rolling() != roll) return false;
                    if (roll) h.release(c) else h.loop = null;
                    return roll;
                }
                const was_roll = h.rolling();
                if (h.touching or (was_roll and !roll)) h.release(c);
                if (roll and !was_roll) {
                    h.shadow = h.at;
                    h.under = h.loop;
                }
                const first = c.anchor * rate;
                const snap = if (!c.quantize) h.at else if (bent) beats_of.frameAt(@round(beats_of.beatAt(h.at))) else first + @round((h.at - first) / period) * period;
                const point = if (h.loop != null and h.loop.?.roll == roll) h.loop.?.start else snap;
                // It is as long as its beats are where it is.
                const far = if (!bent) beats * period else blk: {
                    const from = std.math.clamp(point, 0, end);
                    const to = beats_of.frameAt(beats_of.beatAt(from) + beats);
                    break :blk if (to <= end) to - from else end - beats_of.frameAt(beats_of.beatAt(end) - beats);
                };
                const length = std.math.clamp(far, 1, end);
                const a = std.math.clamp(point, 0, end - length);
                h.loop = .{ .start = a, .end = a + length, .roll = roll };
                if (h.at < a or h.at >= a + length) {
                    h.at = if (h.at < a) a else a + @mod(h.at - a, length);
                    h.since = h.at;
                    h.lock = null;
                    return true;
                }
            },
        }
        return false;
    }

    fn follow(h: *Head, ctx: *const sig.Context, tick: f64, s: *const Sound, c: *const Settings) void {
        h.speed = if (c.sync) ctx.tempo / c.bpm else c.speed;
        const source = if (h.touching or h.rolling()) h.shadow else h.at;
        const bent = h.pins.len > 1;
        const r = c.ruler(s.rate, h.pins);
        // A band speeds up and slows down, and the deck takes that out again.
        if (c.sync and bent) h.speed /= r.pace(source);
        if (c.sync and c.phase) {
            const delta = tick / beat - if (bent) r.beatAt(source) else (source / s.rate - c.anchor) * c.bpm / 60;
            const err = delta - @floor(delta + 0.5);
            h.speed *= 1 + std.math.clamp(0.12 * err, -0.03, 0.03);
        }
        h.speed = std.math.clamp(h.speed, 0.25, 4);
    }
};

/// Short transitions use the last samples actually sent to each destination.
/// A deck playing only in headphones never leaves a tail on the main bus.
const Output = struct {
    const Buses = struct { main: Pair = both(0), phones: Pair = both(0) };
    last: Buses = .{},
    before: Buses = .{},
    progress: f32 = 1,
    level: f32 = 0,
    cue: f32 = 0,

    fn fading(o: *const Output) bool {
        return o.progress < 1;
    }

    fn cut(o: *Output) void {
        o.before = o.last;
        o.progress = 0;
    }

    fn glide(from: *f32, to: f32, alpha: f32) void {
        if (from.* == to) return;
        from.* += (to - from.*) * alpha;
        if (@abs(to - from.*) < 0.00001) from.* = to;
    }

    fn put(o: *Output, frame: Pair, out: *Pair, cue: ?*Pair, fade: f32) void {
        var now = Buses{ .main = frame * both(o.level), .phones = frame * both(o.cue) };
        if (o.fading()) {
            o.progress = @min(1, o.progress + fade);
            const x = both(o.progress);
            now.main = o.before.main + (now.main - o.before.main) * x;
            now.phones = o.before.phones + (now.phones - o.before.phones) * x;
        }
        out.* += now.main;
        if (cue) |dest| dest.* += now.phones;
        o.last = now;
    }

    /// At native rate and a settled gain, mix four stereo frames together.
    /// Split render blocks can begin on any sample and have an odd tail.
    fn straight(o: *Output, dst: []Pair, src: []const Pair) void {
        const V = @Vector(8, f32);
        const gain: V = @splat(o.level);
        var i: usize = 0;
        while (i + 4 <= dst.len) : (i += 4) {
            const x: V = @bitCast(src[i..][0..4].*);
            const y: V = @bitCast(dst[i..][0..4].*);
            dst[i..][0..4].* = @bitCast(@mulAdd(V, x, gain, y));
        }
        while (i < dst.len) : (i += 1) dst[i] += src[i] * both(o.level);
        o.last = .{ .main = src[dst.len - 1] * both(o.level) };
    }
};

fn headphones(ctx: *const sig.Context, from: usize, count: usize) ?[]Pair {
    const sides = ctx.sides orelse return null;
    const pair = ctx.cues[0];
    const start = sides.at + from;
    if (pair == sides.main or start + count > sides.frames) return null;
    return (sides.of(pair) orelse return null)[start..][0..count];
}

/// Add the deck to a slice of its track, preserving monitor and clip audio.
/// Only the audio thread enters this path. The work for commands is bounded
/// even if a controller floods the queue and the producer keeps writing.
pub fn mix(d: *Deck, ctx: *const sig.Context, from: usize, out: []Pair) void {
    if (out.len == 0 or !d.awake()) return;
    const h = &d.head;
    const o = &d.output;
    // Acquire the command boundary before taking the source and settings
    // they refer to. Anything sent while we work waits for the next slice.
    const lost = if (d.lost.load(.monotonic) == 0) 0 else d.lost.swap(0, .acquire);
    const ready = d.events.written.load(.acquire) -% d.events.read.load(.monotonic);
    const quiet = !h.playing and !h.touching;
    const replaced = d.source.waiting();
    if (replaced) {
        d.source.release(d.source.take());
        h.* = .{};
        o.cut();
    }
    if (d.rules.waiting()) d.rules.release(d.rules.take());
    const src = d.source.now orelse return;
    h.pins = if (d.rules.now) |x| if (x.serial == src.serial) Pins.listOf(x.pins) else &.{} else &.{};
    const prior = d.controls.current().values.lock;
    const controls = d.controls.take() orelse d.controls.current();
    const c = &controls.values;
    if (prior != c.lock) {
        h.lock = null;
        o.cut();
    }
    const grid = h.grid(ctx, from);
    for (0..ready) |_| {
        const e = d.events.pop().?;
        if (e.serial == src.serial) if (src.sound) |s| {
            if (h.apply(e.command, c, s, grid.tick)) o.cut();
        };
    }
    if (lost == src.serial) {
        // A release might have been lost. A stop is safer than a stuck
        // scratch or roll. Make this visible in the same status snapshot.
        if (src.sound) |s| _ = h.apply(.{ .play = false }, c, s, grid.tick);
        o.cut();
    }

    const level = controls.gain;
    const cue: f32 = @floatFromInt(@intFromBool(c.cue));
    if (replaced or quiet) {
        o.level = level;
        o.cue = cue;
    }
    const fade: f32 = @floatCast(1 / (ctx.rate * 0.002));
    const bus = if (cue != 0 or o.cue != 0 or o.last.phones[0] != 0 or o.last.phones[1] != 0) headphones(ctx, from, out.len) else null;
    if (bus == null) o.cue = cue;
    if (src.sound) |s| {
        d.render(ctx, grid, out, s, c, bus, level, cue, fade);
        var state = h.readout(s, c);
        state.heard = ctx.performance + fl(from + out.len) * ctx.increment;
        state.pace = ctx.increment * ctx.rate;
        d.report.publish(&.{ .serial = src.serial, .state = state });
    } else if (o.fading()) {
        for (out, 0..) |*y, i| o.put(both(0), y, if (bus) |b| &b[i] else null, fade);
    }
}

fn render(d: *Deck, ctx: *const sig.Context, grid: Head.Grid, out: []Pair, s: *const Sound, c: *const Settings, bus: ?[]Pair, level: f32, cue: f32, fade: f32) void {
    const h = &d.head;
    const o = &d.output;
    const end = fl(s.frames.len);
    const natural = s.rate / ctx.rate;
    h.follow(ctx, grid.tick, s, c);
    if (h.playing and !h.touching and h.loop == null and h.launch == null and
        h.bend == 0 and h.speed == 1 and natural == 1 and !c.lock and h.at == @floor(h.at) and
        h.at + fl(out.len) < end and !o.fading() and level == o.level and bus == null)
    {
        o.straight(out, s.frames[@intFromFloat(h.at)..]);
        h.at += fl(out.len);
        return;
    }
    const lead = s.lead();
    const keeper = d.stretch.load(.acquire);
    var r = Tape.Head{ .frames = s.frames, .lead = lead.frames, .ahead = lead.from, .part = s.origin != null };
    const chase = 1 / (0.003 * ctx.rate);
    const glide: f32 = @floatCast(1 / (ctx.rate * 0.004));
    for (out, 0..) |*y, i| {
        if (h.launch) |q| {
            const now = grid.tick + fl(i) * grid.increment;
            if (now + Head.epsilon >= q.at) {
                h.start(q.start, end);
                h.follow(ctx, now, s, c);
                o.cut();
            }
        }
        Output.glide(&o.level, level, glide);
        Output.glide(&o.cue, cue, glide);
        var frame = both(0);
        const step = h.speed * (1 + h.bend) * natural;
        if (h.bend != 0) {
            h.bend *= 1 - 12 / ctx.rate;
            if (@abs(h.bend) < 0.000001) h.bend = 0;
        }
        if (h.playing and (h.touching or h.rolling())) {
            h.shadow += step;
            if (h.under) |l| {
                if (h.shadow >= l.end) h.shadow = l.start + @mod(h.shadow - l.start, l.end - l.start);
            } else h.shadow = @min(end, h.shadow);
        }
        if (h.touching) {
            const want = std.math.clamp((h.target - h.at) / (0.006 * s.rate), -4, 4);
            h.velocity += (want - h.velocity) * chase;
            // Also while the record turns around, or there would be a hole of one frame.
            if (h.grip > 0) {
                r.speed = @max(0.001, @abs(h.velocity)) * natural;
                frame = r.read(h.at) * both(h.grip);
            }
            Output.glide(&h.grip, @floatCast(@min(1, @abs(h.velocity) * 15)), @min(1, 4 * glide));
            h.at = std.math.clamp(h.at + h.velocity * natural, 0, end);
        } else if (h.playing and h.at < end) {
            const locked = c.lock and keeper != null and step >= (0.5 - 1e-8) * natural and step <= (2 + 1e-8) * natural;
            if (locked) {
                const x = &keeper.?.all[0];
                r.speed = natural;
                r.drift = step;
                r.nominal = h.at;
                if (h.lock == null) {
                    o.cut();
                    x.begin(&r, @floatCast(ctx.rate));
                    h.lock = 0;
                }
                frame = x.next(&r, h.lock.?, false);
                h.lock.? += 1;
            } else {
                if (h.lock != null) {
                    h.lock = null;
                    o.cut();
                }
                if (c.lock) h.fallback +|= 1;
                r.speed = step;
                frame = r.read(h.at);
            }
            h.at += step;
        }
        o.put(frame, y, if (bus) |b| &b[i] else null, fade);
        if (h.playing and !h.touching) {
            if (h.loop) |l| {
                if (h.at >= l.end) {
                    h.at = l.start + @mod(h.at - l.start, l.end - l.start);
                    h.since = h.at;
                    h.lock = null;
                    o.cut();
                }
            } else if (h.at >= end) {
                h.at = end;
                h.playing = false;
                o.cut();
            }
        }
    }
}

test {
    _ = @import("deck_tests.zig");
}
