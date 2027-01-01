//! An audio track. Its clip plays a part of a recorded sound, which goes at its
//! own speed or follows the tempo of the song, or it records what the jack of the
//! track brings. If the clip has several takes, it goes from one to the other. The
//! clip comes from the grid, or one after the other from the timeline. The audio
//! thread owns everything here except where a comment says otherwise.
const std = @import("std");
const sig = @import("signal.zig");
const Course = @import("tempo.zig").Course;
const Track = @import("track.zig");
const Timing = @import("meter.zig").Timing;
const Score = @import("score.zig");
const Diary = @import("diary.zig");
const Stretch = @import("stretch.zig");
const Module = @import("module.zig");
const Curves = Track.Curves;
pub const Sound = @import("recording.zig");
pub const Comp = @import("comp.zig");
const Take = Comp.Take;
pub const Pins = Comp.Pins;
const Pair = sig.Pair;
const Effects = @import("clip_fx.zig");
const both = sig.both;
const Atomic = @import("wide").Value;
const Tape = @This();
const epsilon = 0.000001;
/// The second jack: the place in the clip, from 0 to 1.
pub const phase = 1;

/// How a sound follows the song: not at all, like a tape that runs faster, or
/// at its own pitch. Then it is cut where something begins to sound, or taken
/// apart into short grains that fit together or fall as they like, or into its
/// frequencies, which suits a whole mix.
pub const Warp = enum { off, repitch, beats, tones, texture, mix };
pub const Fade = enum { linear, smooth, power };
pub const Clip = struct {
    pub const max_steps = 512 * 16;
    id: u32 = 0,
    /// Counts the changes that make playback start over where it is. Another
    /// choice among the takes is none.
    version: u32 = 0,
    /// Its sounds, and which one is heard from where on.
    comp: Comp = .{},
    /// Sixteenths of the song.
    steps: u16 = 16,
    /// Goes round, or falls silent after once.
    loop: bool = true,
    warp: Warp = .off,
    /// Decibels, half tones and hundredths of one.
    gain: i32 = 0,
    inverted: bool = false,
    /// Tenths of a percent of the clip. The envelope follows musical time.
    fade_in: i32 = 0,
    fade_out: i32 = 0,
    shape: Fade = .linear,
    transpose: i32 = 0,
    cents: i32 = 0,
    reverse: bool = false,
    /// It is being recorded into the sound of its only take, from the next bar on.
    record: bool = false,
    /// It is there already, and each time around is recorded into this, one after
    /// the other. Only the copies for playback have it.
    into: ?*Sound = null,
    /// The knobs of the rack that move with it.
    curves: Curves = .{},
    /// Its own effects: steps of volume, a tape that stops, and a filter.
    chop: i32 = 0,
    stop: i32 = 0,
    filter: i32 = 0,

    pub fn effects(c: *const Clip) Effects.Set {
        return .{ .chop = c.chop, .stop = c.stop, .filter = c.filter };
    }

    pub fn envelope(c: *const Clip, fraction: f64) f32 {
        const sign: f32 = if (c.inverted) -1 else 1;
        if (c.fade_in == 0 and c.fade_out == 0) return sign;
        const up = if (c.fade_in == 0) 1 else fraction * 1000 / fl(c.fade_in);
        const down = if (c.fade_out == 0) 1 else (1 - fraction) * 1000 / fl(c.fade_out);
        const x: f32 = @floatCast(std.math.clamp(@min(up, down), 0, 1));
        return sign * switch (c.shape) {
            .linear => x,
            .smooth => x * x * (3 - 2 * x),
            .power => @sin(x * std.math.pi / 2),
        };
    }
    pub fn length(c: *const Clip) i64 {
        return @as(i64, c.steps) * Track.ticks_per_step;
    }
    /// Everything but its number, its version and the knobs that move with it.
    pub fn alike(a: *const Clip, b: *const Clip) bool {
        inline for (.{ "steps", "loop", "warp", "gain", "inverted", "fade_in", "fade_out", "shape", "transpose", "cents", "reverse", "record", "into", "chop", "stop", "filter" }) |f| if (@field(a, f) != @field(b, f)) return false;
        return a.comp.alike(&b.comp);
    }
    /// Frames of a take that belong to a tick of the song, if it is even.
    pub fn pace(c: *const Clip, x: *const Take, song: f64) f64 {
        return if (x.sound) |s| c.stride(s.rate, x.tempo, song) else 0;
    }
    fn stride(c: *const Clip, rate: f32, tempo: u32, song: f64) f64 {
        const bpm = if (c.warp == .off) song else fl(tempo) / 100;
        const free = if (c.warp == .off) c.pitch() else 1;
        return rate * 60 / (bpm * 960) * free;
    }
    fn pitch(c: *const Clip) f64 {
        return @exp2((fl(c.transpose) + fl(c.cents) / 100) / 12);
    }
    /// The frame of a take that a tick of the clip has, if it goes forward. Pins only
    /// count with warping, but without it the clip begins with the same frame.
    pub fn frameAt(c: *const Clip, x: *const Take, song: f64, tick: f64) f64 {
        const from = fl(x.from);
        const long = tick * c.pace(x, song);
        return if (c.warp == .off) Pins.frameOf(x.list(), from) + long else Pins.frameOf(x.list(), from + long);
    }
    /// The tick that a frame of a take has.
    pub fn tickAt(c: *const Clip, x: *const Take, song: f64, frame: f64) f64 {
        const from = fl(x.from);
        return (if (c.warp == .off) frame - Pins.frameOf(x.list(), from) else Pins.placeOf(x.list(), frame) - from) / c.pace(x, song);
    }
    /// Frames of a take that one time around the clip covers.
    pub fn span(c: *const Clip, x: *const Take, song: f64) f64 {
        return c.frameAt(x, song, fl(c.length())) - c.frameAt(x, song, 0);
    }
    /// The sixteenths that hold a take from its beginning to its end.
    pub fn whole(c: *const Clip, x: *const Take, song: f64) f64 {
        const s = x.sound orelse return 16;
        return @max(0, c.tickAt(x, song, fl(s.frames.len))) / Track.ticks_per_step;
    }
    /// The highest sample that one time around plays, before gain and fades. It is read
    /// from the frames, for the outline is too coarse and knows nothing over full scale.
    pub fn loudest(c: *const Clip, song: f64) f32 {
        return c.loudestBetween(.{ .base = song }, 0, 0, c.length());
    }
    /// The part of a clip heard between two timeline ticks. A trimmed block can begin
    /// partway through a pass. Without warping each pass may cover different frames.
    pub fn loudestBetween(c: *const Clip, course: Course, origin: i64, from: i64, to: i64) f32 {
        const ticks = c.length();
        const first = from - @mod(from - origin, ticks);
        const last = if (c.loop) to else @min(to, origin + ticks);
        const pieces = c.sections();
        var most: f32 = 0;
        for (0..pieces) |k| {
            const z = c.section(k);
            const i = c.comp.parts[z.part].take;
            if (i >= c.comp.count or c.comp.takes[i].muted) continue;
            const x = &c.comp.takes[i];
            const s = x.sound orelse continue;
            const n = fl(s.frames.len);
            var seen_lo: usize = 0;
            var seen_hi: usize = 0;
            var at = first;
            while (at + z.from < last) : (at += ticks) {
                const a = @max(z.from, from - at);
                const b = @min(z.to, last - at);
                if (b <= a) continue;
                const pass = Pass{ .course = course, .at = fl(at) };
                const h = pass.head(c, x, pieces == 1);
                const left = h.boundary(pass.framesTo(c, x, fl(a)));
                const right = h.boundary(pass.framesTo(c, x, fl(b)));
                const lo: usize = @intFromFloat(std.math.clamp(@floor(@min(left, right) + epsilon), 0, n));
                const hi: usize = @intFromFloat(std.math.clamp(@ceil(@max(left, right) - epsilon), 0, n));
                // Across a ramp, repeated passes often differ only at the edges.
                if (hi > lo and lo < seen_lo) most = @max(most, s.loudest(lo, @min(hi, seen_lo)));
                if (hi > lo and hi > seen_hi) most = @max(most, s.loudest(@max(lo, seen_hi), hi));
                seen_lo = lo;
                seen_hi = hi;
                if (a == z.from and b == z.to and (c.warp != .off or course.steps.len == 0)) break;
            }
        }
        return most;
    }
    pub fn sections(c: *const Clip) usize {
        return c.comp.sections(c.length());
    }
    /// In the order in which they are heard.
    pub fn section(c: *const Clip, k: usize) Comp.Section {
        return c.comp.section(k, c.length(), c.reverse);
    }
    /// What it is recorded into.
    fn target(c: *const Clip) ?*Sound {
        return if (!c.record) null else c.into orelse c.comp.first();
    }
    fn rounds(c: *const Clip) bool {
        return c.record and c.into != null;
    }
};

/// Plays while no clip does, and what stands in the place of a clip of the grid
/// while the track follows the timeline.
const nothing = Clip{};
pub const along = Clip{ .id = Track.along.id };
pub const Deck = @import("../DJ/deck.zig");
/// Only DJ strips assign a deck number. The player is independent of clip transport.
deck: Deck = .{},
deck_number: ?u3 = null,
song: u64 = 0,
pads: [8]?f64 = @splat(null),
offline: ?*Sound = null,

/// What takes whole mixes apart, one for each head and one more.
stretches: ?*Stretch.Pool(4) = null,

/// What the grid has for it, or `along`.
exchange: @import("exchange.zig").Exchange(Clip) = .{ .slots = @splat(nothing) },
/// What the timeline has for it.
score: Score.Reader(Clip) = .{},
/// What the grid plays, for whoever puts it on the timeline.
diary: Diary = .{},
/// Which track this is.
number: Atomic(u32) = .init(0),
/// Set by the main thread: the clip that `exchange` holds, and its version.
queued: Atomic(u32) = .init(0),
due: Atomic(u8) = .init(@backingInt(Timing.bar)),
edited: Atomic(u32) = .init(0),
/// Set by the main thread, before it gives the same clip once more: that begins
/// again with the next bar.
again: Atomic(bool) = .init(false),
/// Set by the main thread: a clip and the number of the take that somebody
/// listens to instead of all of it.
only: Atomic(u64) = .init(0),
/// Set by the main thread: the knobs of the rack move with its clips.
rides: Atomic(bool) = .init(true),
/// Set by the main thread: the track waits to record, and how many frames what
/// it records is behind the song.
armed: Atomic(bool) = .init(false),
behind: Atomic(u32) = .init(0),
/// The last minute of what comes in, if somebody keeps it. See `Retrace`.
retro: @import("retro.zig").Seat = .{},
/// Set by the main thread: a sound that the track records into while the song goes
/// along the timeline. The audio thread takes it away once that is over.
trail: Atomic(?*Sound) = .init(null),
/// Main thread: holds that for as long as the track may still write to it.
lent: ?*Sound = null,
/// Read by the main thread: the clip that plays and the tick where it began, and
/// the recent peak of what comes in, as float bits.
current: Atomic(u32) = .init(0),
began: Atomic(i64) = .init(0),
level: Atomic(u32) = .init(0),
/// Set by the main thread before the track joins a song, or before it gets a clip
/// that goes on with what another track has played so far: where that began.
former: Atomic(i64) = .init(Track.never),
/// Set by the main thread before that: the other track falls silent at the same
/// moment, so this one comes in just as that goes out.
gently: Atomic(bool) = .init(false),

/// Not asked yet. A track that joins a song begins at the current bar, if it
/// goes on with nothing.
fresh: bool = true,
/// What plays, wherever it is from, and its number.
clip: *const Clip = &nothing,
id: u32 = 0,
rate: f32 = 48000,
origin: i64 = 0,
/// From this tick on it is heard. The timeline can begin in the middle of a clip.
came: f64 = 0,
/// Its clip has begun in this block.
anew: bool = false,
/// Times around the clip since then.
pass: i64 = 0,
/// The frame of this block where another clip of the grid takes over, and its
/// tick. And the first frame where anything does.
launch: ?usize = null,
goal: i64 = 0,
turn: ?usize = null,
/// Something of the clip sounds.
active: bool = false,
/// The one of the takes that is all there is to hear, whatever the clip says.
sole: ?u8 = null,
/// The section that plays, and the tick in the clip where the next one comes in.
part: usize = 0,
edge: f64 = 0,
/// The take of this section. The one before goes out beside it for so many more
/// frames, out of all that they have together.
/// The outgoing head is borrowed only while both parts belong to the
/// current score. A seek or replacement score starts it at the new position.
outgoing: ?Head = null,
/// Its clip and its level without the blend, and the share of the incoming part.
leaving: *const Clip = &nothing,
leaving_level: f32 = 0,
blended: f64 = 1,
head: Head = .{},
old: Head = .{},
left: usize = 0,
shared: usize = 1,
/// Frames until a start in the middle of a sound has faded in, and whether that
/// goes along with what fades out elsewhere.
rise: usize = 0,
soft: bool = false,
gain: Module.Glide = .{},
envelope_level: f32 = 1,
effects: Effects.State = .{},
memory: ?std.mem.Allocator = null,
random: u32 = 0x2545f491,
/// The end of what was cut off.
tail: [fade]Pair = @splat(both(0)),
tail_at: usize = fade,
/// Frames since this track came into the song.
now: i64 = 0,
/// What is recorded, and what was right before that: if the sound comes in late,
/// its end can still be on its way when the next one has begun.
reels: [2]Reel = @splat(.{}),
/// Nothing of the timeline is heard, because something is recorded there. And how
/// far along it the last block went.
hushed: bool = false,
spot: f64 = 0,
/// How much of what comes in is heard.
through: Module.Glide = .{},
const fade = 256;
const attack = 48;
const never = std.math.maxInt(i64);
/// A part of what comes in. Its first frame and the one after its last are
/// counted like `now`, and lie as far behind the song as `late`.
const Reel = struct { sound: ?*Sound = null, from: i64 = 0, to: i64 = never, late: i64 = 0, steps: u32 = 0, ticks: f64 = 0, rounds: bool = false, trails: bool = false };
/// Whether what comes in is heard: never, always, or only while the track waits
/// to record and plays nothing itself.
pub const Monitor = enum { off, on, auto };

/// A take that is read. Without frames it is silent.
pub const Head = struct {
    /// All that is needed of the take and its sound, which may go as soon as there
    /// is an edit.
    frames: []const Pair = &.{},
    onsets: []const u32 = &.{},
    /// What decides where the grains go, and where in that the sound begins. This
    /// is the sound itself, or the one that it was taken out of.
    lead: []const Pair = &.{},
    ahead: i64 = 0,
    /// It has others beside it that were taken out of the same one.
    part: bool = false,
    rate: f32 = 48000,
    from: u32 = 0,
    tempo: u32 = 12000,
    /// Where the pass begins in the sound, and which way it goes from there. All
    /// other places are counted from here.
    base: i64 = 0,
    way: i64 = 1,
    /// Frames of the sound per frame of the song: as it is read, and as the song goes.
    speed: f64 = 1,
    drift: f64 = 1,
    /// The pins, and whether the song goes by them. If so, the pass begins at `start`,
    /// which is an even place, and at `zero`, which is a frame. `even` is what `drift`
    /// would be without them. It plays one of the stretches between them, and the next
    /// one begins once `nominal` has come to `edge`.
    pins: []const Pins.Pin = &.{},
    bent: bool = false,
    start: f64 = 0,
    zero: f64 = 0,
    even: f64 = 1,
    leg: usize = 0,
    edge: f64 = std.math.inf(f64),
    /// Where the sound is read, and where the song is.
    where: f64 = 0,
    nominal: f64 = 0,
    /// The slice that plays, and whether it is read backwards at the moment.
    slice: struct { from: f64 = 0, to: f64 = 0, back: bool = false } = .{},
    /// Two grains overlap: where each began, and how far the younger one is.
    grains: [2]f64 = @splat(0),
    age: usize = 0,
    /// The one of the stretches that it has taken.
    slot: ?u2 = null,

    /// Whether this is what it reads.
    fn plays(h: *const Head, take: ?*const Take) bool {
        const x = take orelse return h.frames.len == 0;
        if (!x.here()) return h.frames.len == 0;
        return h.frames.len > 0 and h.frames.ptr == x.sound.?.frames.ptr and h.from == x.from and h.pins.ptr == x.list().ptr;
    }
    fn adopt(h: *Head, x: *const Take) void {
        const s = x.sound orelse return;
        // A recording that is over comes back with its onsets.
        if (h.onsets.ptr != s.onsets.ptr) h.slice.to = @min(h.slice.to, h.nominal);
        h.frames = s.frames;
        h.onsets = s.onsets;
        const lead = s.lead();
        h.lead = lead.frames;
        h.ahead = lead.from;
        h.part = s.origin != null;
        h.rate = s.rate;
        h.from = x.from;
        h.tempo = x.tempo;
        h.pins = x.list();
    }
    /// Where the song is in the pass, if it has come so far from its beginning. That is
    /// counted in even frames.
    fn nominalAt(h: *const Head, gone: f64) f64 {
        return if (h.bent) fl(h.way) * (Pins.frameOf(h.pins, h.start + fl(h.way) * gone) - h.zero) else gone;
    }
    /// A boundary between frames. Reading backwards starts just before it.
    fn boundary(h: *const Head, gone: f64) f64 {
        return @round(h.zero) + fl(h.way) * h.nominalAt(gone);
    }
    /// The other way round.
    fn goneAt(h: *const Head, nominal: f64) f64 {
        return if (h.bent) fl(h.way) * (Pins.placeOf(h.pins, h.zero + fl(h.way) * nominal) - h.start) else nominal;
    }
    /// Where the song will be after so many frames.
    pub fn soon(h: *const Head, frames: f64) f64 {
        const there = h.nominal + frames * h.drift;
        return if (there <= h.edge) there else h.nominalAt(h.goneAt(h.nominal) + frames * h.even);
    }
    /// How many frames of the song ago it was there.
    pub fn since(h: *const Head, nominal: f64) f64 {
        return if (h.bent) (h.goneAt(h.nominal) - h.goneAt(nominal)) / h.even else (h.nominal - nominal) / h.drift;
    }
    /// Finds out between which pins it is, once it is known how far the song has come.
    fn settle(h: *Head, gone: f64) void {
        h.nominal = h.nominalAt(gone);
        if (!h.bent) return;
        h.leg = Pins.leg(h.pins, h.start + fl(h.way) * gone, h.way > 0);
        h.bound();
    }
    fn bound(h: *Head) void {
        const k = h.leg;
        h.edge = if (h.way > 0) (if (k + 2 < h.pins.len) fl(h.pins[k + 1].frame) - h.zero else std.math.inf(f64)) else if (k > 0) h.zero - fl(h.pins[k].frame) else std.math.inf(f64);
    }
    /// How fast it goes from here on, without and with warping.
    fn go(h: *Head, own: f64, tied: bool) void {
        h.drift = if (h.bent) h.even * Pins.slope(h.pins, h.leg) else h.even;
        h.speed = if (tied) h.drift else own;
        // Rounding must not keep a sound from passing through as it is.
        if (@abs(h.speed - 1) < 1e-9) h.speed = 1;
        if (@abs(h.drift - 1) < 1e-9) h.drift = 1;
    }
    /// One frame of the song goes by.
    fn tread(h: *Head, warp: Warp) void {
        h.nominal += h.drift;
        while (h.nominal >= h.edge) {
            const rest = (h.nominal - h.edge) / h.drift;
            h.nominal = h.edge;
            if (h.way > 0) h.leg += 1 else h.leg -= 1;
            h.bound();
            h.go(h.speed, warp == .repitch);
            h.nominal += rest * h.drift;
            if (warp == .repitch) h.where = h.nominal;
        }
    }
    /// The slice that the song is in. It begins where something begins to sound.
    fn cutAt(h: *Head) void {
        const at = h.base + h.way * @as(i64, @intFromFloat(@floor(h.nominal)));
        // The onsets on both sides of it, in the order in which they come.
        var first: usize = 0;
        var last = h.onsets.len;
        while (first < last) {
            const mid = (first + last) / 2;
            if (h.onsets[mid] <= at) first = mid + 1 else last = mid;
        }
        const end: i64 = @intCast(h.frames.len);
        const far = 1 << 40;
        // Silence goes on for ever before the sound and after it.
        const before: i64 = if (at >= end) end else if (first > 0) h.onsets[first - 1] else -far;
        const after: i64 = if (at >= end) far else if (first < h.onsets.len) h.onsets[first] else end;
        const from, const to = if (h.way > 0) .{ before - h.base, after - h.base } else .{ h.base - after + 1, h.base - before + 1 };
        h.slice = .{ .from = @max(0, fl(from)), .to = fl(to) };
        // The first frame may lie a little after the onset.
        const late = h.nominal - h.slice.from;
        h.where = if (late < h.drift) h.slice.from + (if (h.speed == 1) 0 else late / h.drift * h.speed) else h.nominal;
    }
    /// To where it would be if it had played since the slice began: at its own
    /// speed, and back and forth at the end if the slice was too short for that.
    fn catchUp(h: *Head) void {
        const s = &h.slice;
        const gone = @max(0, h.since(s.from));
        var left = @floor(gone);
        if (left == 0) return;
        h.where = s.from + (if (h.speed == 1) 0 else (gone - left) * h.speed);
        if (h.drift == h.speed) {
            h.where += left * h.speed;
            return;
        }
        for (0..1000) |_| {
            const until = @max(1, if (s.back) @ceil((h.where - (s.from + s.to) / 2) / h.speed) else @floor((s.to - 1 - h.where) / h.speed) + 1);
            const now = @min(until, left);
            h.where += now * (if (s.back) -h.speed else h.speed);
            if (now == until) s.back = !s.back;
            left -= now;
            if (left <= 0) return;
        }
    }
    fn frameAt(h: *const Head, i: i64) Pair {
        const k = h.base + h.way * i;
        return if (k < 0 or k >= h.frames.len) both(0) else h.frames[@intCast(k)];
    }
    /// Between two frames, and without the pitches that would fold back.
    pub fn read(h: *const Head, x: f64) Pair {
        const whole = @floor(x);
        const part: f32 = @floatCast(x - whole);
        const i: i64 = @intFromFloat(whole);
        if (part == 0 and h.speed <= 1) return h.frameAt(i);
        // Each table lets through a quarter of an octave less.
        const level: usize = if (h.speed <= 1) 0 else @intFromFloat(@min(levels - 1, @ceil(@log2(h.speed) * 4)));
        const f = part * phases;
        const k: usize = @intFromFloat(f);
        const g: @Vector(taps, f32) = @splat(f - @floor(f));
        const a: @Vector(taps, f32) = table[level][k];
        const b: @Vector(taps, f32) = table[level][@min(phases, k + 1)];
        const weights: [taps]f32 = a + (b - a) * g;
        var sum = both(0);
        for (weights, 0..) |w, n| sum += h.frameAt(i + @as(i64, @intCast(n)) - (taps / 2 - 1)) * both(w);
        return sum;
    }
    /// A grain near `ideal` that goes on as the one before would have from `natural`.
    pub fn match(h: *const Head, natural: f64, ideal: f64, half: usize) f64 {
        // At the sound's own tempo they are the same.
        if (@abs(natural - ideal) < 0.5 * h.speed) return natural;
        const points = 128;
        const reach = 80;
        // Both windows are folded so far that they have few enough points.
        const step: i64 = @max(1, @as(i64, @intFromFloat(fl(half) * h.speed / points)));
        const from: i64 = @intFromFloat(@floor(natural));
        const near: i64 = @as(i64, @intFromFloat(@floor(ideal))) - reach * step;
        var want: [points]f32 = undefined;
        var have: [points + 2 * reach]f32 = undefined;
        for (&want, 0..) |*w, j| w.* = h.folded(from + @as(i64, @intCast(j)) * step, step);
        for (&have, 0..) |*w, j| w.* = h.folded(near + @as(i64, @intCast(j)) * step, step);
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
        for (&want, 0..) |*w, j| w.* = h.mono(from + @as(i64, @intCast(j)) * thin);
        var d = -step;
        while (d <= step) : (d += 1) {
            for (&fine, 0..) |*w, j| w.* = h.mono(middle + d + @as(i64, @intCast(j)) * thin);
            const v = alike(points, &want, &fine);
            if (v > most) {
                most = v;
                place = middle + d;
            }
        }
        return fl(place) + (natural - @floor(natural));
    }
    /// Both sides, but not evenly, or else a wide sound could cancel itself.
    fn mono(h: *const Head, i: i64) f32 {
        const k = h.ahead + h.base + h.way * i;
        const x = if (k < 0 or k >= h.lead.len) both(0) else h.lead[@intCast(k)];
        return x[0] + 0.6 * x[1];
    }
    /// Nothing sounds right before this, in whatever it is a part of.
    fn begins(h: *const Head) bool {
        const at = h.ahead + h.base;
        return h.nominal < 1 and at == if (h.way > 0) 0 else @as(i64, @intCast(h.lead.len)) - 1;
    }
    fn folded(h: *const Head, i: i64, n: i64) f32 {
        var sum: f32 = 0;
        var k: i64 = 0;
        while (k < n) : (k += 1) sum += h.mono(i + k);
        return sum;
    }
};
fn alike(comptime n: usize, a: *const [n]f32, b: *const [n]f32) f32 {
    const x: @Vector(n, f32) = a.*;
    const y: @Vector(n, f32) = b.*;
    return @reduce(.Add, x * y) / @sqrt(@reduce(.Add, y * y) + 1e-9);
}

/// Main thread. The clip begins at the next bar, or right away if it is the
/// one that plays.
pub fn give(t: *Tape, c: *const Clip) void {
    const back = &t.exchange.slots[t.exchange.back];
    const old = back.comp;
    const into = back.into;
    c.comp.hold();
    if (c.into) |s| s.refs += 1;
    if (c.target()) |s| s.live.given += 1;
    t.queued.store(c.id, .release);
    t.edited.store(c.version, .release);
    if (t.exchange.replace(c)) if (t.exchange.slots[t.exchange.back].target()) |s| {
        s.live.given -= 1;
        // Nobody has ever seen it.
        if (s.live.given == 0) s.live.over.store(true, .release);
    };
    old.release();
    if (into) |s| s.release();
}
/// Seconds that can be silent at the beginning of what is recorded there.
pub const silence = 60;
/// Main thread: records into this from the next block of the timeline on. Whatever it
/// was before has to be over, see `reclaim`.
pub fn lend(t: *Tape, s: *Sound) void {
    std.debug.assert(t.lent == null);
    s.refs += 1;
    t.lent = s;
    t.trail.store(s, .release);
}
/// Main thread: lets go of what was recorded. False if the track can still write to it.
pub fn reclaim(t: *Tape) bool {
    const s = t.lent orelse return true;
    if (!s.live.over.load(.acquire)) return false;
    t.lent = null;
    s.release();
    return true;
}
/// Main thread, while playback does not know the track: it writes no more to this, even
/// if it comes back. Then it begins as if it was new.
pub fn forget(t: *Tape, s: *Sound) void {
    for (&t.reels) |*k| if (k.sound == s) {
        k.* = .{};
    };
    _ = t.trail.cmpxchgStrong(s, null, .release, .monotonic);
    t.fresh = true;
    s.live.over.store(true, .release);
}
/// Main thread, when nobody plays it any more.
pub fn sourceOf(t: *const Tape) ?*Sound {
    return t.deck.sound orelse t.offline;
}

/// Main thread, before anybody plays it.
pub fn furnish(t: *Tape, alloc: std.mem.Allocator) !void {
    t.stretches = try .create(alloc);
    t.effects = try .init(alloc);
    t.memory = alloc;
}
pub fn deinit(t: *Tape) void {
    if (t.stretches) |p| p.destroy();
    if (t.memory) |alloc| t.effects.deinit(alloc);
    if (t.offline) |s| s.release();
    t.deck.deinit();
    if (t.lent) |s| s.release();
    for (&t.exchange.slots) |*c| {
        c.comp.release();
        if (c.into) |s| s.release();
    }
    t.score.relay.deinit();
}

/// After `look`, which comes once in every block.
pub fn process(t: *Tape, in: *const Module.Inputs, monitor: Monitor, out: []sig.Signal, ctx: *const sig.Context, from: usize, to: usize) void {
    const armed = t.armed.load(.monotonic);
    const c = t.clip;
    const length = fl(c.length());
    const part = if (ctx.playing and t.follows() and !t.hushed) t.score.here() else null;
    for (out[0].audio.data[0][from..to], out[phase].cv.data[0][from..to], from..) |*y, *p, i| {
        if (t.turn == i) {
            if (t.launch == i) {
                t.launch = null;
                t.cut();
                t.quit(ctx.place() + fl(i) * ctx.increment, i);
                t.close(ctx, i);
                t.receive();
                t.anew = true;
                t.begin(ctx, t.goal, i);
                t.diary.turn(ctx, t.id, t.goal);
            } else t.cross(ctx, i);
            t.plan(ctx);
            // Everything else belongs to another clip now.
            return t.process(in, monitor, out, ctx, i, to);
        }
        const local = ctx.position + fl(i) * ctx.increment - fl(t.origin) - fl(t.pass) * length;
        if (local >= length - epsilon and (t.active or c.rounds())) {
            t.cut();
            t.pass += 1;
            if (c.rounds()) t.round(ctx, i) else if (c.loop) t.enter(ctx, @max(0, local - length)) else t.active = false;
        } else if (t.active and local >= t.edge - epsilon) t.join(ctx, local);
        if (t.active) t.envelope_level = c.envelope(if (c.fade_in == 0 and c.fade_out == 0) 0 else @mod(@max(0, local), length) / length);
        const song = ctx.place() + fl(i) * ctx.increment;
        if (part) |b| {
            if (b.fade_in > 0) t.envelope_level *= ramp((song - fl(b.at)) / fl(b.fade_in));
            if (b.fade_out > 0) t.envelope_level *= ramp((fl(b.end) - song) / fl(b.fade_out));
        }
        const blends = if (part) |b| b.blend > 0 and song < fl(b.at + b.blend) else false;
        t.blended = if (blends) std.math.clamp((song - fl(part.?.at)) / fl(part.?.blend), 0, 1) else 1;
        y.* = t.next(c);
        if (blends) y.* += t.overhang(ctx, song, i == from) * both(ramp(1 - t.blended));
        const own = c.effects();
        if (own.any()) y.* = t.effects.run(own, y.*, if (t.active) @mod(local, length) else -1, length, ctx.increment, t.rate);
        if (in.count[0] > 0) {
            const heard_now = switch (monitor) {
                .off => false,
                .on => true,
                .auto => (armed or t.hushed) and !t.active,
            };
            const share = t.through.next(@floatFromInt(@intFromBool(heard_now)), t.rate);
            if (share > 0) y.* += in.sum(0, i) * both(share);
        }
        p.* = if (ctx.playing and t.id != 0 and local >= 0) @floatCast(@mod(local, length) / length) else 0;
    }
}
fn ramp(share: f64) f32 {
    if (share >= 1) return 1;
    if (share <= 0) return 0;
    return @floatCast(@sin(share * (std.math.pi / 2.0)));
}
/// Both heads read immutable material in this score. Continue the outgoing
/// take beyond its edit point. Seeking into a blend cues that head directly.
fn overhang(t: *Tape, ctx: *const sig.Context, song: f64, first: bool) Pair {
    const previous = &t.score.relay.now.?.parts[t.score.part - 1];
    const c = previous.clip;
    const active = t.clip;
    defer t.clip = active;
    t.clip = c;
    const local = @mod(@max(0, song - fl(previous.origin)), fl(c.length()));
    if (t.outgoing == null) {
        const origin = t.origin;
        const pass = t.pass;
        const sole = t.sole;
        defer {
            t.origin = origin;
            t.pass = pass;
            t.sole = sole;
        }
        t.sole = null;
        t.origin = previous.origin + ctx.shift;
        t.pass = @intFromFloat(@floor((song - fl(previous.origin) + epsilon) / fl(c.length())));
        t.outgoing = t.cue(ctx, t.heard(t.sectionAt(ctx, local)), local);
        if (c.warp == .beats and t.outgoing.?.frames.len != 0) t.outgoing.?.catchUp();
    }
    const h = &t.outgoing.?;
    t.leaving = c;
    if (h.frames.len == 0) return both(0);
    if (first) t.pitch(ctx, h);
    if (c.warp == .beats and h.nominal >= h.slice.to) h.cutAt();
    const value = t.voice(h, false);
    h.tread(c.warp);
    t.leaving_level = @exp2(@as(f32, @floatFromInt(c.gain)) / 6.0206) * c.envelope(local / fl(c.length()));
    return value * both(t.leaving_level);
}
/// What the jack brought in this block. Everything in the rack has run by then,
/// so it is what was heard at these frames.
pub fn capture(t: *Tape, in: []const Pair) void {
    const until = t.now + @as(i64, @intCast(in.len));
    defer t.now = until;
    for (&t.reels, 0..) |*k, i| {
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
        if (i == 0 and k.to == never and !k.trails) t.mine().record = false;
        s.live.steps.store(k.steps, .monotonic);
        s.live.ticks.store(@bitCast(k.ticks), .monotonic);
        s.live.over.store(true, .release);
        k.* = .{};
    }
}
/// The clip of the grid, which belongs to the audio thread until it takes another.
fn mine(t: *Tape) *Clip {
    return &t.exchange.slots[t.exchange.front];
}
/// The recording ends with this frame. From here on its clip is one like any
/// other, and can go round.
fn close(t: *Tape, ctx: *const sig.Context, frame: usize) void {
    const c = t.mine();
    const k = &t.reels[0];
    if (k.sound == null or k.sound != c.target()) return;
    const here = t.now + @as(i64, @intCast(frame));
    const ticks = ctx.position + fl(frame) * ctx.increment - fl(t.origin);
    c.record = false;
    k.to = here + k.late;
    if (c.into != null) return t.shut(if (ctx.jump) 0 else ticks - fl(t.pass) * fl(c.length()));
    var steps = @ceil(ticks / Track.ticks_per_step - 0.01);
    // More than a bar becomes whole ones.
    const start = t.origin - ctx.shift;
    if (steps * Track.ticks_per_step > fl(ctx.meters.at(start).end - start)) {
        const end = ctx.meters.ceil(start + @as(i64, @intFromFloat(steps * Track.ticks_per_step)));
        steps = @ceil(fl(end - start) / Track.ticks_per_step);
    }
    c.steps = @intFromFloat(std.math.clamp(steps, 1, Clip.max_steps));
    k.steps = c.steps;
    k.ticks = ticks;
    // It never began.
    if (ticks <= 0 or k.to <= k.from) {
        k.from = here;
        k.to = here;
    }
}
/// The last time around ends so many ticks after it began, if anybody knows. The
/// clip is silent until it comes back with what was recorded.
fn shut(t: *Tape, ticks: f64) void {
    const k = &t.reels[0];
    k.to = @max(k.from, k.to);
    k.ticks = @max(0, ticks);
}
/// What this block has in store for its clips. At its start another one may take
/// over, or an edit of the one that plays.
pub fn look(t: *Tape, ctx: *const sig.Context) void {
    t.launch = null;
    t.rate = @floatCast(ctx.rate);
    t.arrive(ctx, t.pursue(ctx));
    if (ctx.playing) t.diary.look(ctx, if (t.follows()) null else t.id, t.origin) else t.diary.close();
    t.diary.pass(ctx);
    if (ctx.playing and t.follows()) while (t.score.seam(ctx)) |p| if (!t.hushed) t.show(p.clip, p.id);
    t.plan(ctx);
    t.spot = ctx.place() + fl(ctx.frames) * ctx.increment;
}
/// Records along the timeline, from the first frame of a block on. Meanwhile nothing
/// is heard of what lies there. True if that begins or ends here.
fn pursue(t: *Tape, ctx: *const sig.Context) bool {
    const k = &t.reels[0];
    const wanted = t.trail.load(.acquire);
    const enough_now = if (wanted) |s| s.live.enough.load(.acquire) else true;
    const follows_now = t.follows() or t.exchange.waiting() and t.queued.load(.acquire) == along.id;
    const goes = ctx.playing and ctx.takes and follows_now and !enough_now;
    const rolls = k.trails and k.to == never;
    if (rolls) {
        const s = k.sound.?;
        const n = s.live.rounds.load(.monotonic);
        const leaps = ctx.leap or ctx.jump;
        // There has to be room for what is still on its way.
        const full = t.now + k.late + 2 * sig.block - k.from > s.frames.len or leaps and n == s.live.marks.len;
        if (goes and !full) {
            if (leaps) t.mark(ctx, s);
            return false;
        }
        t.quit(t.spot, 0);
    } else if (goes) {
        const here = ctx.place();
        // It begins with the bar, or with the loop if that is not long ago, however late
        // somebody comes. Until then it is silent.
        const line = fl(ctx.meters.at(@intFromFloat(@floor(here + epsilon))).start);
        const since_bar = ctx.seconds(line + fl(ctx.shift), ctx.position);
        const since = if (ctx.round) |x| at_loop: {
            const since_loop = ctx.seconds(fl(x + ctx.shift), ctx.position);
            break :at_loop if (since_loop <= silence) since_loop else since_bar;
        } else since_bar;
        const before: i64 = @intFromFloat(@round(since * ctx.rate));
        // What it records in the grid is over with that.
        t.close(ctx, 0);
        t.roll(wanted.?, t.now - @max(0, before), false);
        k.trails = true;
        t.mark(ctx, wanted.?);
    } else if (wanted) |s| if (enough_now) {
        // It never began.
        t.trail.store(null, .release);
        s.live.over.store(true, .release);
    };
    defer t.hushed = goes and !rolls;
    return t.hushed != (goes and !rolls);
}
/// What is recorded along the timeline is over with this frame, at this place there.
fn quit(t: *Tape, place: f64, frame: usize) void {
    const k = &t.reels[0];
    if (!k.trails or k.to != never) return;
    const s = k.sound.?;
    s.live.ends[s.live.rounds.load(.monotonic) - 1].store(@bitCast(place), .monotonic);
    k.to = t.now + @as(i64, @intCast(frame)) + k.late;
    _ = t.trail.cmpxchgStrong(s, null, .release, .monotonic);
}
/// From this frame on it is another part of the timeline.
fn mark(t: *Tape, ctx: *const sig.Context, s: *Sound) void {
    const n = s.live.rounds.load(.monotonic);
    if (n > 0) s.live.ends[n - 1].store(@bitCast(t.spot), .monotonic);
    s.live.marks[n].store(@intCast(t.now + t.reels[0].late - t.reels[0].from), .monotonic);
    s.live.places[n].store(@bitCast(ctx.place()), .monotonic);
    s.live.rounds.store(n + 1, .release);
}
/// `turned` if what is heard of the timeline is another thing from here on.
fn arrive(t: *Tape, ctx: *const sig.Context, turned: bool) void {
    if (!ctx.playing) {
        t.close(ctx, 0);
        t.cut();
        t.active = false;
        t.receive();
        t.renew();
        return;
    }
    if (ctx.jump or t.fresh or t.exchange.waiting() and t.former.load(.acquire) != Track.never) {
        t.fresh = false;
        t.close(ctx, 0);
        t.cut();
        t.receive();
        t.anew = true;
        const gently = t.gently.swap(false, .acquire);
        const this = Track.joins(&t.former, ctx);
        if (!t.follows()) t.quit(ctx.place(), 0);
        if (t.follows()) t.follow(ctx) else t.begin(ctx, this, 0);
        t.soft = gently and t.rise > 0;
        if (t.soft) t.rise = fade;
        return;
    }
    if (t.follows()) {
        if (ctx.leap or turned) {
            t.cut();
            t.follow(ctx);
        } else if (t.score.relay.waiting()) t.rescore(ctx);
    }
    if (t.exchange.waiting()) {
        const id = t.queued.load(.acquire);
        if (id == along.id) {
            // Nobody has to wait for the timeline.
            const before = t.follows();
            if (!before) {
                t.close(ctx, 0);
                t.cut();
            }
            t.receive();
            if (!before) t.follow(ctx);
        } else if (id == t.exchange.current().id and !t.again.load(.acquire)) t.edit(ctx) else t.wait(ctx, @fromBackingInt(t.due.load(.monotonic)));
    } else if (t.enough() and !t.clip.rounds()) t.wait(ctx, .bar);
    // What has a length already need not wait for the bar.
    if (t.enough() and t.clip.rounds()) t.close(ctx, 0);
    if (!t.clip.record and t.sole != t.listening()) {
        t.cut();
        t.sole = t.listening();
        t.begin(ctx, t.origin, 0);
    }
    t.tune(ctx);
}
/// The timeline has the track, until a clip of the grid takes over.
fn follows(t: *const Tape) bool {
    return t.exchange.current().id == along.id;
}
/// Goes by the newest list, from wherever the timeline is.
fn follow(t: *Tape, ctx: *const sig.Context) void {
    t.renew();
    _ = t.score.go(ctx.place());
    t.assume(ctx, 0, ctx.tick());
}
/// Another part of the timeline begins, or a gap.
fn cross(t: *Tape, ctx: *const sig.Context, frame: usize) void {
    const x = t.score.border(ctx).?;
    const next_part = t.score.cross();
    const blend = if (next_part) |b| !t.hushed and b.blend > 0 else false;
    const carry = blend and t.active and @mod(x.tick - t.origin, t.clip.length()) != 0;
    const prior = t.head;
    if (!blend) t.cut();
    t.assume(ctx, frame, fl(x.tick));
    if (blend) {
        if (carry) t.outgoing = prior;
        t.rise = 0;
    }
}
/// Plays what the timeline has at this frame, as if it had been there all the time.
fn assume(t: *Tape, ctx: *const sig.Context, frame: usize, tick: f64) void {
    t.anew = true;
    if (if (t.hushed) null else t.score.here()) |p| {
        t.show(p.clip, p.id);
        t.begin(ctx, p.origin + ctx.shift, frame);
    } else {
        t.show(&nothing, 0);
        t.begin(ctx, ctx.shift + ctx.meters.at(@intFromFloat(@floor(tick - fl(ctx.shift) + epsilon))).start, frame);
    }
    t.came = tick;
}
/// There is another list. What plays goes on if it is still there.
fn rescore(t: *Tape, ctx: *const sig.Context) void {
    const inside = t.score.inside;
    const was = t.clip;
    const old = t.score.relay.take();
    // The old clip and its sounds may be gone after that.
    defer t.score.relay.release(old);
    const now = t.score.go(ctx.place());
    if (t.hushed or now == null and !inside) return;
    const same = if (now) |p| inside and p.origin + ctx.shift == t.origin and (p.id == t.id or p.clip == was) else false;
    if (same and now.?.clip == was) return t.show(was, now.?.id);
    const heads = t.keep();
    const over = !same or now.?.clip.version != was.version;
    t.cut();
    if (!same) return t.assume(ctx, 0, ctx.tick());
    t.show(now.?.clip, now.?.id);
    if (over or !t.active or !t.carryOn(ctx, &heads)) t.begin(ctx, t.origin, 0);
}
/// Somebody has ended the recording.
fn enough(t: *const Tape) bool {
    return if (t.clip.target()) |s| s.live.enough.load(.acquire) else false;
}
/// Something changes at the next bar, if that begins in this block.
fn wait(t: *Tape, ctx: *const sig.Context, timing: Timing) void {
    const x = Track.boundary(ctx, timing) orelse return;
    t.launch = x.frame;
    t.goal = x.tick;
}
/// What comes first in the rest of this block: another clip of the grid, or another
/// part of the timeline.
fn plan(t: *Tape, ctx: *const sig.Context) void {
    t.turn = t.launch;
    if (!ctx.playing or !t.follows()) return;
    const x = t.score.border(ctx) orelse return;
    t.turn = @min(x.frame, t.launch orelse x.frame);
}
/// What the grid has for the track counts, unless it still follows the timeline.
fn receive(t: *Tape) void {
    const before = t.follows();
    if (t.exchange.waiting()) {
        t.again.store(false, .release);
        const recorded = t.mine().target();
        _ = t.exchange.take();
        const new = t.mine();
        // It was here, but it never began. Whoever records keeps the sound until
        // it is over.
        if (recorded) |s| if (s != new.target() and t.reelOf(s) == null) s.live.over.store(true, .release);
        // This copy was made before the recording ended.
        if (new.target()) |s| {
            const reel = t.reelOf(s);
            const ended = if (reel) |k| k.to != never else s.live.over.load(.monotonic);
            const steps = if (!ended) 0 else if (reel) |k| k.steps else s.live.steps.load(.monotonic);
            if (ended and new.into != null) new.record = false;
            if (steps > 0) {
                new.record = false;
                new.steps = @intCast(steps);
            }
        }
    }
    const now = t.exchange.current();
    if (!t.follows()) t.show(now, now.id) else if (!before) t.show(&nothing, 0);
}
/// Takes the newest list. Nothing of the one before plays any more.
fn renew(t: *Tape) void {
    if (t.follows()) t.show(&nothing, 0);
    t.score.relay.release(t.score.relay.take());
}
fn show(t: *Tape, clip: *const Clip, id: u32) void {
    t.outgoing = null;
    t.clip = clip;
    t.id = id;
    t.current.store(id, .release);
    t.sole = t.listening();
}
fn reelOf(t: *const Tape, s: *const Sound) ?*const Reel {
    for (&t.reels) |*k| if (k.sound == s) return k;
    return null;
}
/// The take that somebody listens to instead of the whole clip.
fn listening(t: *const Tape) ?u8 {
    const x = t.only.load(.monotonic);
    return if (t.id != 0 and x >> 32 == t.id) t.clip.comp.find(@truncate(x)) else null;
}
/// While the rack rests, a new clip takes over at once.
pub fn idle(t: *Tape) void {
    if (t.exchange.waiting()) t.receive();
    if (t.score.relay.waiting()) t.renew();
}
/// The clip that plays is another one now. What it does not touch goes on as if
/// nothing had happened.
fn edit(t: *Tape, ctx: *const sig.Context) void {
    const over = t.edited.load(.acquire) != t.clip.version;
    const was = t.keep();
    // The old sounds must not be touched once the new ones are here.
    t.cut();
    t.receive();
    const c = t.clip;
    if (c.record and c.into == null) return if (over) t.begin(ctx, t.origin, 0);
    const k = &t.reels[0];
    if (k.rounds and k.to == never) {
        if (k.sound == c.target()) return;
        // Somebody has changed their mind.
        k.to = t.now + k.late;
        t.shut(0);
    }
    // Made before the last round was over. The next copy has the new takes.
    if (c.into != null and !c.record) return;
    if (over or !t.active or !t.carryOn(ctx, &was)) t.begin(ctx, t.origin, 0);
}
/// What sounded before an edit.
const Was = struct { head: Head, old: Head, left: usize, tail: [fade]Pair, tail_at: usize };
fn keep(t: *const Tape) Was {
    return .{ .head = t.head, .old = t.old, .left = t.left, .tail = t.tail, .tail_at = t.tail_at };
}
fn carryOn(t: *Tape, ctx: *const sig.Context, was: *const Was) bool {
    const c = t.clip;
    const k = t.sectionAt(ctx, ctx.position - fl(t.origin) - fl(t.pass) * fl(c.length()));
    const x = t.heard(k);
    if (!was.head.plays(x)) return false;
    var old = was.old;
    if (was.left > 0 and old.frames.len > 0) for (c.comp.takes[0..c.comp.count]) |*y| {
        if (!old.plays(y)) continue;
        old.adopt(y);
        break;
    } else return false;
    t.part = k;
    t.head = was.head;
    if (x) |y| t.head.adopt(y);
    t.old = old;
    t.left = was.left;
    t.tail = was.tail;
    t.tail_at = was.tail_at;
    return true;
}
fn begin(t: *Tape, ctx: *const sig.Context, origin: i64, frame: usize) void {
    const c = t.clip;
    if (c.record and c.into == null) return t.open(ctx, origin, frame);
    t.origin = origin;
    t.came = fl(origin);
    t.began.store(origin, .release);
    t.gain = .{};
    const length = fl(c.length());
    const local = @max(0, ctx.position + fl(frame) * ctx.increment - fl(origin));
    t.pass = @intFromFloat(@floor((local + epsilon) / length));
    if (c.rounds() and local - fl(t.pass) * length < ctx.increment) {
        // It is recorded from its first frame on, as if a round ended here.
        t.pass -= 1;
        t.active = false;
    } else if (t.pass > 0 and !c.loop) t.active = false else t.enter(ctx, @max(0, local - fl(t.pass) * length));
}
/// Begins to record, with this bar if it begins here, or else with the next.
fn open(t: *Tape, ctx: *const sig.Context, this: i64, frame: usize) void {
    const at = ctx.position + fl(frame) * ctx.increment;
    t.origin = if (at - fl(this) < ctx.increment) this else ctx.meters.at(this - ctx.shift).end + ctx.shift;
    t.came = fl(t.origin);
    t.began.store(t.origin, .release);
    t.pass = 0;
    t.active = false;
    const left: i64 = @intFromFloat(@max(0, @ceil((fl(t.origin) - at) / ctx.increment - epsilon)));
    t.roll(t.clip.comp.first().?, t.now + @as(i64, @intCast(frame)) + left, false);
}
/// Records into a sound, from a frame of the song on.
fn roll(t: *Tape, s: *Sound, from: i64, rounds: bool) void {
    if (t.reels[0].sound != null) {
        if (t.reels[1].sound) |x| x.live.over.store(true, .release);
        t.reels[1] = t.reels[0];
        if (@import("builtin").is_test) std.debug.assert(t.reels[1].to != never);
        // Nothing goes on behind the back of another one.
        if (t.reels[1].to == never) t.reels[1].to = t.now;
    }
    const late = t.behind.load(.monotonic);
    t.reels[0] = .{ .sound = s, .from = from + late, .late = late, .rounds = rounds };
}
/// Another time around the clip begins, and with it another take.
fn round(t: *Tape, ctx: *const sig.Context, frame: usize) void {
    const c = t.mine();
    const s = c.into.?;
    const here = t.now + @as(i64, @intCast(frame));
    t.active = false;
    const k = &t.reels[0];
    if (k.sound != s) return t.roll(s, here, true);
    const n = s.live.rounds.load(.monotonic);
    s.live.marks[n].store(@intCast(here + k.late - k.from), .monotonic);
    s.live.rounds.store(n + 1, .release);
    // There is no room for yet another one.
    if (n + 1 == s.live.marks.len or c.comp.count + n + 1 >= Comp.most) t.close(ctx, frame);
}
/// The tempo may have moved, and with it where the next section comes in.
fn tune(t: *Tape, ctx: *const sig.Context) void {
    t.pitch(ctx, &t.head);
    if (t.left > 0) t.pitch(ctx, &t.old);
    t.edge = if (t.active and t.part + 1 < t.sections()) t.border(ctx, t.part + 1).at else std.math.inf(f64);
}
fn pitch(t: *const Tape, ctx: *const sig.Context, h: *Head) void {
    const c = t.clip;
    const own = h.rate / ctx.rate * c.pitch();
    // Without warping, a sound does not care about the song, not even while that
    // catches up with another device.
    h.even = if (c.warp == .off) own else c.stride(h.rate, h.tempo, ctx.tempo) * ctx.increment;
    h.go(own, c.warp == .repitch);
}
/// Who listens to one take hears nothing else.
fn sections(t: *const Tape) usize {
    return if (t.sole == null) t.clip.sections() else 1;
}
/// The take of a section, or null if that is silent.
fn heard(t: *const Tape, k: usize) ?*const Take {
    const c = t.clip;
    if (t.sole) |i| return &c.comp.takes[i];
    const i = c.comp.parts[c.section(k).part].take;
    return if (i >= c.comp.count or c.comp.takes[i].muted) null else &c.comp.takes[i];
}
/// Where a section begins to come in, and for how many frames it shares the clip
/// with the one before. Half of them lie on either side, so none gets more than
/// the shorter one has.
fn border(t: *const Tape, ctx: *const sig.Context, k: usize) struct { at: f64, frames: usize } {
    const c = t.clip;
    const a = c.section(k - 1);
    const b = c.section(k);
    const n = @max(1, @floor(@min(fl(c.comp.fade) * t.rate / 1000, fl(@min(a.to - a.from, b.to - b.from)) / ctx.increment)));
    return .{ .at = fl(b.from) - n / 2 * ctx.increment, .frames = @intFromFloat(n) };
}
/// The section that sounds at a tick of the clip.
fn sectionAt(t: *const Tape, ctx: *const sig.Context, local: f64) usize {
    const n = t.sections();
    if (n == 1) return 0;
    const c = t.clip;
    const at: i64 = @intFromFloat(@floor(local + epsilon));
    const k = if (c.reverse) n - 1 - @min(n - 1, c.comp.partAt(c.length() - 1 - at)) else @min(n - 1, c.comp.partAt(at));
    // The next one may be coming in already.
    return if (k + 1 < n and local >= t.border(ctx, k + 1).at - epsilon) k + 1 else k;
}
/// Starts to play, so many ticks into the clip.
fn enter(t: *Tape, ctx: *const sig.Context, local: f64) void {
    const c = t.clip;
    t.left = 0;
    t.active = c.comp.sounds();
    if (!t.active) return;
    t.part = t.sectionAt(ctx, local);
    t.head = t.cue(ctx, t.heard(t.part), local);
    const h = &t.head;
    if (c.warp == .beats and h.frames.len > 0) h.catchUp();
    t.rise = if (h.frames.len == 0 or h.begins()) 0 else attack;
    t.soft = false;
    t.tune(ctx);
}
/// A take, read from where it belongs at this tick of the clip.
fn cue(t: *const Tape, ctx: *const sig.Context, take: ?*const Take, local: f64) Head {
    const x = take orelse return .{};
    if (!x.here()) return .{};
    const c = t.clip;
    const pass = Pass{ .course = ctx.course orelse .{ .base = ctx.tempo }, .at = fl(t.origin + t.pass * c.length() - ctx.shift) };
    var h = pass.head(c, x, c.reverse and t.sections() == 1);
    h.settle(pass.framesTo(c, x, local));
    t.pitch(ctx, &h);
    if (h.drift == 1 and !h.bent) h.nominal = @round(h.nominal);
    h.where = h.nominal;
    if (c.warp == .beats) h.cutAt();
    h.grains = .{ h.where - fl(t.hop()) * h.speed, h.where };
    return h;
}
/// The source position of each take in a pass, shared by playback and normalization.
const Pass = struct {
    course: Course,
    at: f64,

    /// Without warping the distance into the sound follows elapsed seconds.
    fn framesTo(p: Pass, c: *const Clip, x: *const Take, local: f64) f64 {
        if (c.warp != .off) return local * c.pace(x, p.course.base);
        return p.course.seconds(p.at, p.at + local) * x.sound.?.rate * c.pitch();
    }
    fn head(p: Pass, c: *const Clip, x: *const Take, alone: bool) Head {
        var h = Head{ .start = fl(x.from) };
        h.adopt(x);
        h.bent = h.pins.len > 0 and c.warp != .off;
        h.zero = Pins.frameOf(h.pins, h.start);
        if (c.reverse) {
            // Alone it begins with the last sound there is. Beside others it has to
            // stay where it belongs.
            const long = p.framesTo(c, x, fl(c.length()));
            const last = fl(h.lead.len) - fl(h.ahead);
            const end = if (h.bent) Pins.frameOf(h.pins, h.start + long) else h.zero + long;
            const early = alone and last < end;
            h.start = if (!early) h.start + long else if (h.bent) Pins.placeOf(h.pins, last) else last;
            h.zero = if (early) last else end;
            h.way = -1;
        }
        h.base = @as(i64, @intFromFloat(@round(h.zero))) - @intFromBool(c.reverse);
        return h;
    }
};
/// The next section comes in. If it has the same take, nobody hears that.
fn join(t: *Tape, ctx: *const sig.Context, local: f64) void {
    t.part += 1;
    const x = t.heard(t.part);
    if (!t.head.plays(x)) {
        // After an edit, the one before may still be coming in.
        const early = t.left > 0;
        if (early) t.cut();
        t.old = t.head;
        t.head = t.cue(ctx, x, local);
        if (early) {
            t.rise = attack;
            t.soft = false;
        } else {
            t.shared = t.border(ctx, t.part).frames;
            t.left = t.shared;
        }
    }
    t.tune(ctx);
}
/// How loud the two are, so many frames from now. Together they have the same
/// power all the time.
fn shares(t: *const Tape, ahead: usize) [2]f32 {
    if (t.left <= ahead) return .{ 1, 0 };
    const x = (@as(f32, @floatFromInt(t.shared - t.left + ahead)) + 0.5) / @as(f32, @floatFromInt(t.shared));
    return .{ @sin(x * std.math.pi / 2.0), @cos(x * std.math.pi / 2.0) };
}
/// Lets what plays now fade out beside what comes next.
fn cut(t: *Tape) void {
    if (t.active) {
        if (t.left > 0) t.shed(&t.old);
        t.shed(&t.head);
        t.left = 0;
    }
    // The other side of a crossfade goes the same way.
    if (t.blended < 1) if (t.outgoing) |*h| if (h.frames.len > 0) {
        const c = t.clip;
        defer t.clip = c;
        t.clip = t.leaving;
        t.fall(h, t.leaving_level * ramp(1 - t.blended));
    };
    t.outgoing = null;
    t.blended = 1;
}
/// Only one of the two.
fn shed(t: *Tape, h: *Head) void {
    t.fall(h, t.loudness(t.clip) * t.envelope_level * ramp(t.blended));
}
fn fall(t: *Tape, h: *Head, level: f32) void {
    if (h.frames.len == 0) return;
    for (0..fade) |i| {
        const rest = if (t.tail_at + i < fade) t.tail[t.tail_at + i] else both(0);
        const x = @as(f32, @floatFromInt(i + 1)) / (fade + 1);
        const share = t.shares(i)[@intFromBool(h == &t.old)];
        t.tail[i] = rest + t.voice(h, true) * both(level * (0.5 + 0.5 * @cos(std.math.pi * x)) * share);
    }
    t.tail_at = 0;
}
fn loudness(t: *const Tape, c: *const Clip) f32 {
    return if (t.gain.value < 0) @exp2(@as(f32, @floatFromInt(c.gain)) / 6.0206) else t.gain.value;
}
fn next(t: *Tape, c: *const Clip) Pair {
    var y = both(0);
    if (t.active) {
        t.keepUp(&t.head);
        y = t.voice(&t.head, false);
        if (t.left > 0) {
            t.keepUp(&t.old);
            const new, const old = t.shares(0);
            y = y * both(new) + t.voice(&t.old, false) * both(old);
            t.old.tread(c.warp);
            t.left -= 1;
        }
        y *= both(ramp(t.blended) * t.envelope_level * t.gain.next(@exp2(@as(f32, @floatFromInt(c.gain)) / 6.0206), t.rate));
        t.head.tread(c.warp);
        if (t.rise > 0) {
            const left: f32 = @floatFromInt(t.rise);
            y *= both(if (t.soft) 0.5 - 0.5 * @cos(std.math.pi * (fade + 1 - left) / (fade + 1)) else 1 - left / attack);
            t.rise -= 1;
        }
    }
    if (t.tail_at < fade) {
        y += t.tail[t.tail_at];
        t.tail_at += 1;
    }
    return y;
}
/// The song may have come to the next slice.
fn keepUp(t: *Tape, h: *Head) void {
    if (t.clip.warp != .beats or h.nominal < h.slice.to or h.frames.len == 0) return;
    // At the sound's own tempo the slices follow each other by themselves.
    if (@abs(h.where - h.slice.to) > @max(1, h.speed) or h.slice.back) {
        t.shed(h);
        h.cutAt();
    } else {
        const at = h.where;
        h.cutAt();
        h.where = at;
    }
}
/// The next frame, without a look at where the song is.
fn voice(t: *Tape, h: *Head, leaving: bool) Pair {
    if (h.frames.len == 0) return both(0);
    const warp = t.clip.warp;
    switch (warp) {
        .off, .repitch => {
            defer h.where += h.speed;
            return h.read(h.where);
        },
        .beats => {
            const s = &h.slice;
            const y = h.read(h.where);
            // A slice that is too short goes back and forth over its second half.
            if (s.back) {
                h.where -= h.speed;
                if (h.where <= (s.from + s.to) / 2) s.back = false;
            } else {
                h.where += h.speed;
                if (h.where > s.to - 1 and h.drift != h.speed) s.back = true;
            }
            return y;
        },
        .tones, .texture => {
            const half = t.hop();
            if (h.age >= half) {
                const natural = h.grains[1] + fl(half) * h.speed;
                h.grains[0] = h.grains[1];
                // The middle of a grain belongs where the song is by then.
                const ideal = h.soon(fl(half)) - fl(half) * h.speed;
                h.grains[1] = if (leaving) natural else if (warp == .tones) h.match(natural, ideal, half) else ideal + fl(half) * h.speed * 0.6 * ((if (h.part) chance(h.ahead + h.base + h.way * @as(i64, @intFromFloat(@round(ideal)))) else t.noise()) - 0.5);
                h.age = 0;
            }
            const n = fl(h.age);
            const share: f32 = 0.5 - 0.5 * @cos(std.math.pi * @as(f32, @floatFromInt(h.age)) / @as(f32, @floatFromInt(half)));
            h.age += 1;
            const old = h.read(h.grains[0] + (fl(half) + n) * h.speed);
            const new = h.read(h.grains[1] + n * h.speed);
            return old * both(1 - share) + new * both(share);
        },
        .mix => {
            const s = if (h.slot) |k| &t.stretches.?.all[k] else blk: {
                // At the sound's own tempo there is nothing to do.
                if (leaving or h.drift == h.speed or t.stretches == null) {
                    if (!leaving) h.where = h.nominal;
                    defer h.where += h.speed;
                    return h.read(h.where);
                }
                h.slot = t.room();
                h.age = 0;
                const s = &t.stretches.?.all[h.slot.?];
                s.begin(h, t.rate);
                break :blk s;
            };
            defer h.age += 1;
            return s.next(h, h.age, leaving);
        },
    }
}
/// A stretch that no head has.
fn room(t: *const Tape) u2 {
    var taken: u4 = 0;
    for ([_]?u2{ t.head.slot, t.old.slot, if (t.outgoing) |*h| h.slot else null }) |k| {
        if (k) |x| taken |= @as(u4, 1) << x;
    }
    return @intCast(@ctz(~taken));
}
/// Half a grain, in frames of the song.
fn hop(t: *const Tape) usize {
    return @intFromFloat(t.rate * @as(f32, if (t.clip.warp == .texture) 0.045 else 0.03));
}
fn noise(t: *Tape) f64 {
    t.random ^= t.random << 13;
    t.random ^= t.random >> 17;
    t.random ^= t.random << 5;
    return fl(t.random) / fl(std.math.maxInt(u32));
}
/// As random as that, but always the same for one place in a sound, so that the
/// grains of all its parts stay together.
fn chance(place: i64) f64 {
    var x: u64 = @bitCast(place);
    x = (x ^ x >> 30) *% 0xbf58476d1ce4e5b9;
    x = (x ^ x >> 27) *% 0x94d049bb133111eb;
    return fl(@as(u32, @truncate(x ^ x >> 31))) / fl(std.math.maxInt(u32));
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
    _ = Comp;
    _ = @import("tape_tests.zig");
    _ = @import("parts_tests.zig");
}
