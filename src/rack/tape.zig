//! An audio track. Its clip plays a part of a recorded sound, which goes at its
//! own speed or follows the tempo of the song, or it records what the jack of the
//! track brings. The audio thread owns everything here except where a comment
//! says otherwise.
const std = @import("std");
const sig = @import("signal.zig");
const Track = @import("track.zig");
const Module = @import("module.zig");
const Curves = Track.Curves;
pub const Sound = @import("recording.zig");
const Pair = sig.Pair;
const both = sig.both;
const Atomic = std.atomic.Value;
const Tape = @This();
const bar = Track.bar;
const epsilon = 0.000001;
/// The second jack: the place in the clip, from 0 to 1.
pub const phase = 1;

/// How a sound follows the song: not at all, like a tape that runs faster, or
/// at its own pitch. Then it is cut where something begins to sound, or taken
/// apart into short grains that fit together or fall as they like.
pub const Warp = enum { off, repitch, beats, tones, texture };
pub const Clip = struct {
    pub const max_steps = 512 * 16;
    id: u32 = 0,
    /// Counts the changes that make playback start over where it is.
    version: u32 = 0,
    sound: ?*Sound = null,
    /// Where it begins, in frames of the sound.
    from: u32 = 0,
    /// Sixteenths of the song.
    steps: u16 = 16,
    /// Goes round, or falls silent after once.
    loop: bool = true,
    warp: Warp = .off,
    /// Of the sound itself, in hundredths of a beat per minute.
    tempo: u32 = 12000,
    /// Decibels, half tones and hundredths of one.
    gain: i32 = 0,
    transpose: i32 = 0,
    cents: i32 = 0,
    reverse: bool = false,
    /// It is being recorded into its sound, from the next bar on.
    record: bool = false,
    /// The knobs of the rack that move with it.
    curves: Curves = .{},

    pub fn length(c: *const Clip) i64 {
        return @as(i64, c.steps) * Track.ticks_per_step;
    }
    /// Everything but its number, its version and the knobs that move with it.
    pub fn alike(a: *const Clip, b: *const Clip) bool {
        inline for (.{ "sound", "from", "steps", "loop", "warp", "tempo", "gain", "transpose", "cents", "reverse", "record" }) |f| if (@field(a, f) != @field(b, f)) return false;
        return true;
    }
    /// Frames of the sound that belong to a tick of the song.
    pub fn pace(c: *const Clip, song: f64) f64 {
        const s = c.sound orelse return 0;
        const bpm = if (c.warp == .off) song else fl(c.tempo) / 100;
        const free = if (c.warp == .off) c.pitch() else 1;
        return s.rate * 60 / (bpm * 960) * free;
    }
    fn pitch(c: *const Clip) f64 {
        return @exp2((fl(c.transpose) + fl(c.cents) / 100) / 12);
    }
    /// Frames of the sound that one time around the clip covers.
    pub fn span(c: *const Clip, song: f64) f64 {
        return fl(c.length()) * c.pace(song);
    }
    /// The sixteenths that hold the sound from `from` to its end.
    pub fn whole(c: *const Clip, song: f64) f64 {
        const s = c.sound orelse return 16;
        return @max(0, fl(s.frames.len) - fl(c.from)) / (c.pace(song) * Track.ticks_per_step);
    }
};

exchange: @import("exchange.zig").Exchange(Clip) = .{ .slots = @splat(.{}) },
/// Which track this is.
number: Atomic(u32) = .init(0),
/// Set by the main thread: the clip that `exchange` holds, and its version.
queued: Atomic(u32) = .init(0),
edited: Atomic(u32) = .init(0),
/// Set by the main thread: the knobs of the rack move with its clips.
rides: Atomic(bool) = .init(true),
/// Set by the main thread: the track waits to record, and how many frames what
/// it records is behind the song.
armed: Atomic(bool) = .init(false),
behind: Atomic(u32) = .init(0),
/// Read by the main thread: the clip that plays and the tick where it began, and
/// the recent peak of what comes in, as float bits.
current: Atomic(u32) = .init(0),
began: Atomic(i64) = .init(0),
level: Atomic(u32) = .init(0),

/// Not asked yet. A track that joins a song begins at the current bar.
fresh: bool = true,
rate: f32 = 48000,
origin: i64 = 0,
/// Its clip has begun in this block.
anew: bool = false,
/// Times around the clip since then.
pass: i64 = 0,
/// The frame of this block where another clip takes over, and its tick.
turn: ?usize = null,
goal: i64 = 0,
/// Something of the clip sounds.
active: bool = false,
/// Where the pass begins in the sound, and which way it goes from there. All
/// other places are counted from here.
base: i64 = 0,
way: i64 = 1,
/// Frames of the sound per frame of the song: as it is read, and as the song goes.
speed: f64 = 1,
drift: f64 = 1,
/// Where the sound is read, and where the song is.
where: f64 = 0,
nominal: f64 = 0,
/// Frames until a start in the middle of a sound has faded in.
rise: usize = 0,
gain: Module.Glide = .{},
/// The slice that plays, and whether it is read backwards at the moment.
slice: struct { from: f64 = 0, to: f64 = 0, back: bool = false } = .{},
/// Two grains overlap: where each began, and how far the younger one is.
grains: [2]f64 = @splat(0),
age: usize = 0,
random: u32 = 0x2545f491,
/// The end of what was cut off.
tail: [fade]Pair = @splat(both(0)),
tail_at: usize = fade,
/// Frames since this track came into the song.
now: i64 = 0,
/// What is recorded, and what was right before that: if the sound comes in late,
/// its end can still be on its way when the next one has begun.
takes: [2]Take = @splat(.{}),
/// How much of what comes in is heard.
through: Module.Glide = .{},
const fade = 256;
const attack = 48;
const never = std.math.maxInt(i64);
/// A part of what comes in. Its first frame and the one after its last are
/// counted like `now`, and lie as far behind the song as `late`.
const Take = struct { sound: ?*Sound = null, from: i64 = 0, to: i64 = never, late: i64 = 0, steps: u32 = 0, ticks: f64 = 0 };
/// Whether what comes in is heard: never, always, or only while the track waits
/// to record and plays nothing itself.
pub const Monitor = enum { off, on, auto };

/// Main thread. The clip begins at the next bar, or right away if it is the
/// one that plays.
pub fn give(t: *Tape, c: *const Clip) void {
    const back = &t.exchange.slots[t.exchange.back];
    const old = back.sound;
    if (c.sound) |s| s.refs += 1;
    if (c.record) c.sound.?.live.given += 1;
    t.queued.store(c.id, .release);
    t.edited.store(c.version, .release);
    if (t.exchange.replace(c)) {
        const missed = &t.exchange.slots[t.exchange.back];
        if (missed.record) {
            const live = &missed.sound.?.live;
            live.given -= 1;
            // Nobody has ever seen it.
            if (live.given == 0) live.over.store(true, .release);
        }
    }
    if (old) |s| s.release();
}
/// Main thread, when nobody plays it any more.
pub fn deinit(t: *Tape) void {
    for (&t.exchange.slots) |*c| if (c.sound) |s| s.release();
}

/// After `look`, which comes once in every block.
pub fn process(t: *Tape, in: *const Module.Inputs, monitor: Monitor, out: []sig.Signal, ctx: *const sig.Context, from: usize, to: usize) void {
    const armed = t.armed.load(.monotonic);
    const c = t.exchange.current();
    const length = fl(t.exchange.current().length());
    for (out[0].audio.data[0][from..to], out[phase].cv.data[0][from..to], from..) |*y, *p, i| {
        if (t.turn == i) {
            t.turn = null;
            t.cut();
            t.close(ctx, i);
            t.receive();
            t.anew = true;
            t.begin(ctx, t.goal, i);
            // Everything else belongs to another clip now.
            return t.process(in, monitor, out, ctx, i, to);
        }
        const local = ctx.position + fl(i) * ctx.increment - fl(t.origin) - fl(t.pass) * length;
        if (t.active and local >= length - epsilon) {
            t.cut();
            t.pass += 1;
            if (c.loop) t.enter(ctx, @max(0, local - length)) else t.active = false;
        }
        y.* = t.next(c);
        if (in.count[0] > 0) {
            const heard = switch (monitor) {
                .off => false,
                .on => true,
                .auto => armed and !t.active,
            };
            const share = t.through.next(@floatFromInt(@intFromBool(heard)), t.rate);
            if (share > 0) y.* += in.sum(0, i) * both(share);
        }
        p.* = if (ctx.playing and c.id != 0 and local >= 0) @floatCast(@mod(local, length) / length) else 0;
    }
}
/// What the jack brought in this block. Everything in the rack has run by then,
/// so it is what was heard at these frames.
pub fn capture(t: *Tape, in: []const Pair) void {
    const until = t.now + @as(i64, @intCast(in.len));
    defer t.now = until;
    for (&t.takes, 0..) |*k, i| {
        const s = k.sound orelse continue;
        const full = k.from + @as(i64, @intCast(s.frames.len));
        const first = @max(k.from, t.now);
        const last = @min(k.to, until, full);
        if (last > first) {
            for (s.frames[@intCast(first - k.from)..@intCast(last - k.from)], in[@intCast(first - t.now)..@intCast(last - t.now)]) |*y, x| {
                y.* = if (@reduce(.And, @abs(x) < both(1e6))) x else both(0);
            }
            s.live.heard.store(@intCast(last - k.from), .release);
        }
        if (until < @min(k.to, full)) continue;
        // Without any room left it ends by itself, and plays nothing for now.
        if (i == 0 and k.to == never) t.mine().record = false;
        s.live.steps.store(k.steps, .monotonic);
        s.live.ticks.store(@bitCast(k.ticks), .monotonic);
        s.live.over.store(true, .release);
        k.* = .{};
    }
}
/// The clip that plays, which belongs to the audio thread until it takes another.
fn mine(t: *Tape) *Clip {
    return &t.exchange.slots[t.exchange.front];
}
/// The recording ends with this frame. From here on its clip is one like any
/// other, and can go round.
fn close(t: *Tape, ctx: *const sig.Context, frame: usize) void {
    const c = t.mine();
    const k = &t.takes[0];
    if (!c.record or k.sound == null or k.sound != c.sound) return;
    const ticks = ctx.position + fl(frame) * ctx.increment - fl(t.origin);
    var steps = @ceil(ticks / Track.ticks_per_step - 0.01);
    // More than a bar becomes whole ones.
    if (steps > 16) steps = @ceil(steps / 16) * 16;
    c.steps = @intFromFloat(std.math.clamp(steps, 1, Clip.max_steps));
    c.record = false;
    k.steps = c.steps;
    k.ticks = ticks;
    const here = t.now + @as(i64, @intCast(frame));
    k.to = here + k.late;
    // It never began.
    if (ticks <= 0 or k.to <= k.from) {
        k.from = here;
        k.to = here;
    }
}
/// What this block has in store for its clips. At its start another one may take
/// over, or an edit of the one that plays.
pub fn look(t: *Tape, ctx: *const sig.Context) void {
    t.turn = null;
    t.rate = @floatCast(ctx.rate);
    if (!ctx.playing) {
        t.close(ctx, 0);
        t.cut();
        t.active = false;
        t.receive();
        return;
    }
    if (ctx.jump or t.fresh) {
        t.fresh = false;
        t.close(ctx, 0);
        t.cut();
        t.receive();
        t.anew = true;
        return t.begin(ctx, @intFromFloat(@floor((ctx.position + epsilon) / bar) * bar), 0);
    }
    if (t.exchange.waiting()) {
        if (t.queued.load(.acquire) == t.exchange.current().id) {
            const over = t.edited.load(.acquire) != t.exchange.current().version;
            // The old sound must not be touched once the new one is here.
            if (over) t.cut();
            const old = t.exchange.current().sound;
            t.receive();
            // A recording that is over comes back with its onsets.
            if (over) t.begin(ctx, t.origin, 0) else if (t.exchange.current().sound != old) t.slice.to = @min(t.slice.to, t.nominal);
        } else t.wait(ctx);
    } else if (t.exchange.current().record) if (t.exchange.current().sound) |s| {
        if (s.live.enough.load(.acquire)) t.wait(ctx);
    };
    t.tune(ctx);
}
/// Something changes at the next bar, if that begins in this block.
fn wait(t: *Tape, ctx: *const sig.Context) void {
    const start = @ceil((ctx.position - epsilon) / bar) * bar;
    const frame = @max(0, @ceil((start - ctx.position) / ctx.increment - epsilon));
    if (frame >= fl(ctx.frames)) return;
    t.turn = @intFromFloat(frame);
    t.goal = @intFromFloat(start);
}
fn receive(t: *Tape) void {
    if (t.exchange.waiting()) {
        const recorded = if (t.mine().record) t.mine().sound else null;
        _ = t.exchange.take();
        const new = t.mine();
        // It was here, but it never began. Whoever records keeps the sound until
        // it is over.
        if (recorded) |s| if (s != new.sound and t.takeOf(s) == null) s.live.over.store(true, .release);
        // This copy was made before the recording ended.
        if (new.record) {
            const s = new.sound.?;
            const steps = if (t.takeOf(s)) |k| (if (k.to != never) k.steps else 0) else if (s.live.over.load(.monotonic)) s.live.steps.load(.monotonic) else 0;
            if (steps > 0) {
                new.record = false;
                new.steps = @intCast(steps);
            }
        }
    }
    t.current.store(t.exchange.current().id, .release);
}
fn takeOf(t: *const Tape, s: *const Sound) ?*const Take {
    for (&t.takes) |*k| if (k.sound == s) return k;
    return null;
}
/// While the rack rests, a new clip takes over at once.
pub fn idle(t: *Tape) void {
    if (t.exchange.waiting()) t.receive();
}
fn begin(t: *Tape, ctx: *const sig.Context, origin: i64, frame: usize) void {
    const c = t.exchange.current();
    if (c.record) return t.open(ctx, origin, frame);
    t.origin = origin;
    t.began.store(origin, .release);
    t.gain = .{};
    const length = fl(c.length());
    const local = @max(0, ctx.position + fl(frame) * ctx.increment - fl(origin));
    t.pass = @intFromFloat(@floor((local + epsilon) / length));
    if (t.pass > 0 and !c.loop) t.active = false else t.enter(ctx, @max(0, local - fl(t.pass) * length));
}
/// Begins to record, with this bar if it begins here, or else with the next.
fn open(t: *Tape, ctx: *const sig.Context, this: i64, frame: usize) void {
    const at = ctx.position + fl(frame) * ctx.increment;
    t.origin = if (at - fl(this) < ctx.increment) this else this + bar;
    t.began.store(t.origin, .release);
    t.pass = 0;
    t.active = false;
    const left: i64 = @intFromFloat(@max(0, @ceil((fl(t.origin) - at) / ctx.increment - epsilon)));
    if (t.takes[0].sound != null) {
        if (t.takes[1].sound) |s| s.live.over.store(true, .release);
        t.takes[1] = t.takes[0];
    }
    const late = t.behind.load(.monotonic);
    t.takes[0] = .{ .sound = t.exchange.current().sound, .from = t.now + @as(i64, @intCast(frame)) + left + late, .late = late };
}
/// The tempo may have moved.
fn tune(t: *Tape, ctx: *const sig.Context) void {
    const c = t.exchange.current();
    const s = c.sound orelse return;
    const own = s.rate / ctx.rate * c.pitch();
    // Without warping, a sound does not care about the song, not even while that
    // catches up with another device.
    t.drift = if (c.warp == .off) own else c.pace(ctx.tempo) * ctx.increment;
    t.speed = if (c.warp == .repitch) t.drift else own;
    // Rounding must not keep a sound from passing through as it is.
    if (@abs(t.speed - 1) < 1e-9) t.speed = 1;
    if (@abs(t.drift - 1) < 1e-9) t.drift = 1;
}
/// Starts to play, so many ticks into the clip.
fn enter(t: *Tape, ctx: *const sig.Context, local: f64) void {
    const c = t.exchange.current();
    const s = c.sound orelse {
        t.active = false;
        return;
    };
    t.active = s.frames.len > 0;
    if (!t.active) return;
    t.tune(ctx);
    t.base = c.from;
    t.way = 1;
    if (c.reverse) {
        t.base = @min(@as(i64, @intCast(s.frames.len)), t.base + @as(i64, @intFromFloat(@round(c.span(ctx.tempo))))) - 1;
        t.way = -1;
    }
    t.nominal = local * c.pace(ctx.tempo);
    if (t.drift == 1) t.nominal = @round(t.nominal);
    t.where = t.nominal;
    t.rise = if (t.nominal < 1 and (t.base == 0 or c.reverse and t.base == s.frames.len - 1)) 0 else attack;
    t.slice = .{};
    if (c.warp == .beats) t.cutAt();
    t.grains = .{ t.where - fl(t.hop()) * t.speed, t.where };
    t.age = 0;
}
/// Lets what plays now fade out beside what comes next.
fn cut(t: *Tape) void {
    if (!t.active) return;
    const c = t.exchange.current();
    const level = t.loudness(c);
    for (0..fade) |i| {
        const old = if (t.tail_at + i < fade) t.tail[t.tail_at + i] else both(0);
        const x = @as(f32, @floatFromInt(i + 1)) / (fade + 1);
        t.tail[i] = old + t.voice(c, true) * both(level * (0.5 + 0.5 * @cos(std.math.pi * x)));
    }
    t.tail_at = 0;
}
fn loudness(t: *const Tape, c: *const Clip) f32 {
    return if (t.gain.value < 0) @exp2(@as(f32, @floatFromInt(c.gain)) / 6.0206) else t.gain.value;
}
fn next(t: *Tape, c: *const Clip) Pair {
    var y = both(0);
    if (t.active) {
        if (c.warp == .beats and t.nominal >= t.slice.to) {
            // At the sound's own tempo the slices follow each other by themselves.
            if (@abs(t.where - t.slice.to) > @max(1, t.speed) or t.slice.back) {
                t.cut();
                t.cutAt();
            } else {
                const at = t.where;
                t.cutAt();
                t.where = at;
            }
        }
        y = t.voice(c, false) * both(t.gain.next(@exp2(@as(f32, @floatFromInt(c.gain)) / 6.0206), t.rate));
        t.nominal += t.drift;
        if (t.rise > 0) {
            y *= both(1 - @as(f32, @floatFromInt(t.rise)) / attack);
            t.rise -= 1;
        }
    }
    if (t.tail_at < fade) {
        y += t.tail[t.tail_at];
        t.tail_at += 1;
    }
    return y;
}
/// The next frame, without a look at where the song is.
fn voice(t: *Tape, c: *const Clip, leaving: bool) Pair {
    switch (c.warp) {
        .off, .repitch => {
            defer t.where += t.speed;
            return t.read(c, t.where);
        },
        .beats => {
            const s = &t.slice;
            const y = t.read(c, t.where);
            // A slice that is too short goes back and forth over its second half.
            if (s.back) {
                t.where -= t.speed;
                if (t.where <= (s.from + s.to) / 2) s.back = false;
            } else {
                t.where += t.speed;
                if (t.where > s.to - 1 and t.drift != t.speed) s.back = true;
            }
            return y;
        },
        .tones, .texture => {
            const half = t.hop();
            if (t.age >= half) {
                const natural = t.grains[1] + fl(half) * t.speed;
                t.grains[0] = t.grains[1];
                // The middle of a grain belongs where the song is by then.
                const ideal = t.nominal + fl(half) * (t.drift - t.speed);
                t.grains[1] = if (leaving) natural else if (c.warp == .tones) t.match(c, natural, ideal, half) else ideal + fl(half) * t.speed * 0.6 * (t.noise() - 0.5);
                t.age = 0;
            }
            const n = fl(t.age);
            const share: f32 = 0.5 - 0.5 * @cos(std.math.pi * @as(f32, @floatFromInt(t.age)) / @as(f32, @floatFromInt(half)));
            t.age += 1;
            const old = t.read(c, t.grains[0] + (fl(half) + n) * t.speed);
            const new = t.read(c, t.grains[1] + n * t.speed);
            return old * both(1 - share) + new * both(share);
        },
    }
}
/// Half a grain, in frames of the song.
fn hop(t: *const Tape) usize {
    return @intFromFloat(t.rate * @as(f32, if (t.exchange.current().warp == .texture) 0.045 else 0.03));
}
fn noise(t: *Tape) f64 {
    t.random ^= t.random << 13;
    t.random ^= t.random >> 17;
    t.random ^= t.random << 5;
    return fl(t.random) / fl(std.math.maxInt(u32));
}
/// The slice that the song is in. It begins where something begins to sound.
fn cutAt(t: *Tape) void {
    const s = t.exchange.current().sound.?;
    const at = t.base + t.way * @as(i64, @intFromFloat(@floor(t.nominal)));
    // The onsets on both sides of it, in the order in which they come.
    var first: usize = 0;
    var last = s.onsets.len;
    while (first < last) {
        const mid = (first + last) / 2;
        if (s.onsets[mid] <= at) first = mid + 1 else last = mid;
    }
    const before: i64 = if (first > 0) s.onsets[first - 1] else 0;
    const after: i64 = if (first < s.onsets.len) s.onsets[first] else @intCast(@max(s.frames.len, @as(usize, @intCast(@max(0, at + 1)))));
    const from, const to = if (t.way > 0) .{ before - t.base, after - t.base } else .{ t.base - after + 1, t.base - before + 1 };
    t.slice = .{ .from = @max(0, fl(from)), .to = fl(to) };
    // The first frame may lie a little after the onset.
    const late = t.nominal - t.slice.from;
    t.where = if (late < t.drift) t.slice.from + (if (t.speed == 1) 0 else late / t.drift * t.speed) else t.nominal;
}
fn frameAt(t: *const Tape, s: *const Sound, i: i64) Pair {
    const k = t.base + t.way * i;
    return if (k < 0 or k >= s.frames.len) both(0) else s.frames[@intCast(k)];
}
/// Between two frames, and without the pitches that would fold back.
fn read(t: *const Tape, c: *const Clip, x: f64) Pair {
    const s = c.sound.?;
    const whole = @floor(x);
    const part: f32 = @floatCast(x - whole);
    const i: i64 = @intFromFloat(whole);
    if (part == 0 and t.speed <= 1) return t.frameAt(s, i);
    // Each table lets through a quarter of an octave less.
    const level: usize = if (t.speed <= 1) 0 else @intFromFloat(@min(levels - 1, @ceil(@log2(t.speed) * 4)));
    const f = part * phases;
    const k: usize = @intFromFloat(f);
    const g: @Vector(taps, f32) = @splat(f - @floor(f));
    const a: @Vector(taps, f32) = table[level][k];
    const b: @Vector(taps, f32) = table[level][@min(phases, k + 1)];
    const weights: [taps]f32 = a + (b - a) * g;
    var sum = both(0);
    for (weights, 0..) |w, n| sum += t.frameAt(s, i + @as(i64, @intCast(n)) - (taps / 2 - 1)) * both(w);
    return sum;
}
/// A grain near `ideal` that goes on as the one before would have from `natural`.
fn match(t: *const Tape, c: *const Clip, natural: f64, ideal: f64, half: usize) f64 {
    // At the sound's own tempo they are the same.
    if (@abs(natural - ideal) < 0.5 * t.speed) return natural;
    const s = c.sound.?;
    const points = 128;
    const reach = 80;
    // Both windows are folded so far that they have few enough points.
    const step: i64 = @max(1, @as(i64, @intFromFloat(fl(half) * t.speed / points)));
    const from: i64 = @intFromFloat(@floor(natural));
    const near: i64 = @as(i64, @intFromFloat(@floor(ideal))) - reach * step;
    var want: [points]f32 = undefined;
    var have: [points + 2 * reach]f32 = undefined;
    for (&want, 0..) |*w, j| w.* = t.folded(s, from + @as(i64, @intCast(j)) * step, step);
    for (&have, 0..) |*h, j| h.* = t.folded(s, near + @as(i64, @intCast(j)) * step, step);
    var best: i64 = reach;
    var most: f32 = -std.math.inf(f32);
    for (0..2 * reach + 1) |q| {
        const v = alike(points, &want, have[@min(q, have.len - points)..][0..points]);
        // Of equals, the one that is nearer.
        const off: f32 = @floatFromInt(@abs(@as(i64, @intCast(q)) - reach));
        if (v - off * 0.0002 > most) {
            most = v - off * 0.0002;
            best = @intCast(q);
        }
    }
    // Then to the frame.
    var place = near + best * step;
    most = -std.math.inf(f32);
    const middle = place;
    var fine: [points]f32 = undefined;
    const thin = @max(1, step);
    for (&want, 0..) |*w, j| w.* = t.mono(s, from + @as(i64, @intCast(j)) * thin);
    var d = -step;
    while (d <= step) : (d += 1) {
        for (&fine, 0..) |*h, j| h.* = t.mono(s, middle + d + @as(i64, @intCast(j)) * thin);
        const v = alike(points, &want, &fine);
        if (v > most) {
            most = v;
            place = middle + d;
        }
    }
    return fl(place) + (natural - @floor(natural));
}
fn alike(comptime n: usize, a: *const [n]f32, b: *const [n]f32) f32 {
    const x: @Vector(n, f32) = a.*;
    const y: @Vector(n, f32) = b.*;
    return @reduce(.Add, x * y) / @sqrt(@reduce(.Add, y * y) + 1e-9);
}
/// Both sides, but not evenly, or else a wide sound could cancel itself.
fn mono(t: *const Tape, s: *const Sound, i: i64) f32 {
    const x = t.frameAt(s, i);
    return x[0] + 0.6 * x[1];
}
fn folded(t: *const Tape, s: *const Sound, i: i64, n: i64) f32 {
    var sum: f32 = 0;
    var k: i64 = 0;
    while (k < n) : (k += 1) sum += t.mono(s, i + k);
    return sum;
}
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}

const taps = 16;
const phases = 256;
const levels = 12;
var table: [levels][phases + 1][taps]f32 = undefined;
var ready = false;
/// Main thread, before the first one plays.
pub fn prepare() void {
    if (ready) return;
    for (&table, 0..) |*rows, l| for (rows, 0..) |*row, p| {
        const pass = @exp2(-@as(f64, @floatFromInt(l)) / 4);
        var sum: f64 = 0;
        var wide: [taps]f64 = undefined;
        for (&wide, 0..) |*h, n| {
            const x = fl(n) - (taps / 2 - 1) - fl(p) / phases;
            const edge = x / (taps / 2.0);
            h.* = if (@abs(edge) >= 1) 0 else (if (x == 0) 1 else @sin(std.math.pi * x * pass) / (std.math.pi * x * pass)) * bessel(7 * @sqrt(1 - edge * edge));
            sum += h.*;
        }
        for (row, wide) |*to, h| to.* = @floatCast(h / sum);
    };
    ready = true;
}
/// The modified Bessel function of order zero, for the window.
fn bessel(x: f64) f64 {
    var sum: f64 = 1;
    var term: f64 = 1;
    for (1..30) |k| {
        term *= (x / 2 / fl(k)) * (x / 2 / fl(k));
        sum += term;
    }
    return sum;
}
test {
    _ = Sound;
    _ = @import("tape_tests.zig");
}
