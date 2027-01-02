//! A MIDI track. Its clip holds a pattern for the built-in sequencer, notes
//! that were played by hand, how its wheels move and the knobs of the rack with
//! them, and a length of its own. Keys
//! and wheels of a MIDI device go through the same jacks and can be recorded
//! into the clip. The clip comes from the grid, or one after the other from the
//! timeline.
//! The audio thread owns everything here except where a comment says otherwise.
const std = @import("std");
const Meter = @import("meter.zig");
const chrono = @import("clip");
const midi = @import("midi");
pub const Mpe = midi.Mpe;
const theory = @import("theory");
const sig = @import("signal.zig");
const Score = @import("score.zig");
const Diary = @import("diary.zig");
pub const Curves = @import("curves.zig");
pub const Favorites = @import("favorites.zig");
const Selection = struct { id: u32 = 0, bank: Favorites = .{} };
const Wheel = Curves.Wheel;
const Pattern = chrono.Pattern;
const Stage = chrono.Stage;
const Atomic = @import("wide").Value;
const Track = @This();
pub const ticks_per_step = chrono.music.ticks_per_step;
pub const bar = 16 * ticks_per_step;
/// No tick at all.
pub const never = std.math.maxInt(i64);
/// Ticks. Larger than any rounding, much smaller than a frame.
const epsilon = 0.000001;
pub const lanes = 4;
pub const drum_lane = 3;
/// The jacks: every note, one for each lane, and the place in the clip.
pub const all = 0;
pub const first_lane = 1;
pub const phase = first_lane + lanes;

pub const Touch = theory.write.Touch;
pub const Clip = struct {
    pub const max_steps = 64 * 16;
    pub const max_played = 1024;
    pub const Route = struct { lane: u2, output: u2, previous: u4 };
    pub const Played = struct {
        /// Ticks from the start of the clip.
        start: u32,
        length: u32,
        lane: u2,
        pitch: u7,
        velocity: u7,
        /// Chosen in the piano roll. It plays no different.
        marked: bool = false,
        /// How often it plays, in percent of the times around the clip.
        chance: u7 = 100,
        /// Zero keeps independent dice. The same group shares a roll for
        /// a whole clip pass, so a fill can land or rest as a unit.
        chance_group: u3 = 0,
        condition: u4 = 0,
        /// So many hits, evenly spread over its length.
        repeats: u5 = 1,
        /// Where in its sound a sampler begins, in percent. Zero leaves it to
        /// the knob.
        offset: u7 = 0,
        /// A sampler runs the other way round.
        backwards: bool = false,
        locks: u32 = 0,
        /// The column of the tracker that it was written into. It plays no different.
        voice: u3 = 0,
        /// How it is meant to be played, as the score writes it.
        touch: Touch = .plain,
        /// The name that somebody gave it in the score. It plays no different.
        sign: theory.write.Sign = .auto,
        /// What is sung on it.
        sung: theory.Syllable = .{},
        expression: Mpe.Stored = .{},

        pub const conditions = [_][]const u8{ "All", "1st", ">1", "1/2", "2/2", "1/3", "2/3", "3/3", "1/4", "2/4", "3/4", "4/4", "1/8", "8/8" };

        pub fn eligible(n: Played, pass: i64) bool {
            return switch (n.condition) {
                0 => true,
                1 => pass == 0,
                2 => pass > 0,
                3...4 => @mod(pass, 2) == n.condition - 3,
                5...7 => @mod(pass, 3) == n.condition - 5,
                8...11 => @mod(pass, 4) == n.condition - 8,
                12 => @mod(pass, 8) == 0,
                13 => @mod(pass, 8) == 7,
                else => false,
            };
        }

        /// Its length and its velocity as they are heard.
        pub fn sounds(n: Played) struct { long: u32, loud: u7 } {
            const long: u32 = switch (n.touch) {
                .plain, .tenuto, .accent => n.length,
                .marcato => n.length - n.length / 4,
                .staccato => n.length / 2,
                .staccatissimo => n.length / 4,
            };
            const more: u8 = switch (n.touch) {
                .accent => 18,
                .marcato => 28,
                else => 0,
            };
            return .{ .long = @max(1, @min(n.length, long)), .loud = @intCast(@min(127, n.velocity + more)) };
        }
        /// Whether it plays this time around. The same every time the clip is
        /// started, so an export is what was heard.
        pub fn comes(n: Played, pass: i64) bool {
            if (!n.eligible(pass)) return false;
            if (n.chance >= 100) return true;
            const identity = if (n.chance_group == 0)
                @as(u64, n.start) << 20 ^ @as(u64, n.pitch) << 8 ^ @as(u64, n.voice) << 4 ^ n.lane
            else
                @as(u64, n.chance_group) << 60;
            const x = @as(u64, @bitCast(pass)) *% 0x9e3779b97f4a7c15 ^ identity;
            return std.hash.int(x) % 100 < n.chance;
        }
    };
    pattern: Pattern = .{},
    settings: chrono.music.Settings = .{},
    native_key: ?Pattern.Key = null,
    scene_chords: theory.Harmony = .{},
    favorites: Favorites = .{},
    sequencer: bool = true,
    /// Lanes that the sequencer leaves out, one bit each.
    silent: u4 = 0,
    /// A single-role track can feed an instrument wired to a different jack.
    /// Remember the original lane mutes so Auto restores the musician's mix.
    generator_route: ?Route = null,
    /// Sixteenths. The sequencer repeats or stops short to fit.
    steps: u16 = 16,
    /// How the score counts it, as a number in the list of meters, and whether that
    /// writes eighths as even ones that are played long and short. Both change nothing
    /// that is heard.
    meter: u3 = 0,
    swing: bool = false,
    /// Notes played by hand, in order of their start.
    played: [max_played]Played = undefined,
    gestures: Mpe.Bank = .{},
    count: usize = 0,
    /// The wheels, for all notes of a lane, and the knobs of the rack.
    curves: Curves = .{},
    id: u32 = 1,
    /// Counts the changes that make the sequencer let go of its notes.
    version: u32 = 0,

    /// Read the song at the transport step, even if the pattern wraps early.
    /// The style, manual steps and recorded notes stay untouched.
    pub fn inRow(c: *const Clip, chord: theory.Chord) theory.Chord {
        return chord.moved(@as(i32, c.settings.root) - c.scene_chords.home.tonic);
    }
    pub fn atTick(c: *const Clip, tick: i64) chrono.music.Settings {
        var settings = c.settings;
        if (c.scene_chords.chordAt(@floatFromInt(tick))) |chord| {
            const local = c.inRow(chord);
            settings.key = local.lowest();
            settings.chord = local.mask();
        }
        return settings;
    }

    pub fn styled(id: chrono.Flavor.Id, seed: u16) Clip {
        var c = Clip{};
        c.dress(.{ .id = id }, seed);
        c.steps = c.settings.steps();
        return c;
    }
    /// Rebuild the style under the musician's edits. Library choices, keys and
    /// explicit hits or rests belong to the clip, independent of its seed.
    pub fn dress(c: *Clip, flavor: chrono.Flavor, seed: u16) void {
        const keys = c.pattern.keys;
        const generator = c.pattern.generator;
        const cells = c.pattern.cells[0..lanes].*;
        c.pattern = .{};
        c.pattern.flavor = flavor;
        const previous = c.settings;
        c.settings = chrono.Flavor.apply(&c.pattern, .{}, flavor.id, seed);
        if (c.native_key != null) {
            c.native_key = .{ .tonic = c.settings.root, .scale = c.settings.scale };
            c.settings.root = previous.root;
            c.settings.scale = previous.scale;
        }
        c.pattern.keys = keys;
        c.pattern.generator = generator;
        c.pattern.cells[0..lanes].* = cells;
        c.version +%= 1;
    }
    /// Performance and file exchange use the same notes for a hand-drawn
    /// drum hit. Its original trigger stays in the editor and native project.
    pub const Voicing = struct {
        pad: ?*const Favorites.Pad,
        lane: u2,
        pitch: u7,
        strength: u7,
        long: u32,
        pub fn count(v: Voicing) usize {
            return if (v.pad) |p| p.count else 1;
        }
        pub fn tone(v: Voicing, i: usize) struct { pitch: u7, velocity: u7 } {
            return if (v.pad) |p|
                .{ .pitch = p.pitches[i], .velocity = p.velocityAt(i, v.strength) }
            else
                .{ .pitch = v.pitch, .velocity = v.strength };
        }
    };
    pub fn voicing(c: *const Clip, n: Played) Voicing {
        const pad = if (n.lane == drum_lane and n.expression.member.id == 0) c.favorites.trigger(n.pitch, false) else null;
        const how = n.sounds();
        return .{ .pad = pad, .lane = if (pad != null) c.favorites.lane else n.lane, .pitch = n.pitch, .strength = how.loud, .long = how.long };
    }
    pub fn notes(c: *const Clip) []const Played {
        return c.played[0..c.count];
    }
    pub fn addGesture(c: *Clip, note: Played, g: *const Mpe.Gesture) bool {
        if (c.count == c.played.len) return false;
        var n = note;
        if (!c.gestures.put(c.played[0..c.count], &n.expression, g)) return false;
        return c.add(n);
    }
    pub fn add(c: *Clip, note: Played) bool {
        if (c.count == c.played.len) return false;
        var i = c.count;
        while (i > 0 and c.played[i - 1].start > note.start) : (i -= 1) c.played[i] = c.played[i - 1];
        c.played[i] = note;
        c.count += 1;
        return true;
    }
    pub fn length(c: *const Clip) i64 {
        return @as(i64, c.steps) * ticks_per_step;
    }
    /// Which step of the sequence belongs to step `k` since the clip began,
    /// and how far its ticks have to move. A clip that is not a whole number
    /// of patterns long starts the pattern again each time around.
    const Place = struct { index: i64, shift: i64, first: bool, last: bool, end: ?i64 };
    pub fn place(c: *const Clip, k: i64) Place {
        const steps: i64 = c.steps;
        const native: i64 = c.settings.steps();
        if (@mod(steps, native) == 0) return .{ .index = k, .shift = 0, .first = false, .last = false, .end = null };
        const pass = @divFloor(k, steps);
        const s = @mod(k, steps);
        const index = pass * (@divFloor(steps, native) + 1) * native + s;
        return .{ .index = index, .shift = (k - index) * ticks_per_step, .first = s == 0, .last = s == steps - 1, .end = (pass + 1) * steps * ticks_per_step };
    }
};
/// Plays while no clip does.
pub const nothing = Clip{ .sequencer = false, .id = 0 };
/// Stands in the place of a clip of the grid while the track follows the timeline.
pub const along = Clip{ .sequencer = false, .id = std.math.maxInt(u32) };
/// What was recorded, on its way to the main thread. Ticks since the clip began. If
/// the track follows the timeline, `home` is the place there where that was, or where
/// the clip would begin if nothing of it were left out. Then there may be no clip, but
/// there is always a place.
pub const Take = union(enum) {
    /// A key has gone down where the timeline has nothing.
    press: struct { home: i64, at: f64 },
    note: Note,
    turn: Turn,
    /// Recording ended while somebody still held a wheel.
    over: Over,
    pub const Over = struct { clip: u32, home: ?i64 = null, wheel: Wheel, at: f64 };
    pub const Note = struct { clip: u32, home: ?i64 = null, lane: u2, pitch: u7, velocity: u7, start: f64, end: f64, expression: Mpe.Gesture = .{} };
    pub const Turn = struct {
        clip: u32,
        home: ?i64 = null,
        wheel: Wheel,
        /// A new movement begins here.
        first: bool,
        value: f32,
        /// What was heard before, if anybody knows.
        before: f32,
        at: f64,
        /// So long the hand is stronger than the clip.
        until: f64,
    };
};

/// What the grid has for it, or `along`.
exchange: @import("exchange.zig").Exchange(Clip) = .{ .slots = @splat(nothing) },
/// What the timeline has for it.
score: Score.Reader(Clip) = .{},
/// What the grid plays, for whoever puts it on the timeline.
diary: Diary = .{},
performance: @import("performance.zig") = .{},
takes: @import("ring.zig").Ring(Take, 1024) = .{},
/// Which track this is, for its MIDI channels.
number: Atomic(u32) = .init(0),
/// Set by the main thread: the clip that `exchange` holds, which channels of
/// each device the track hears, one bit each, the lane that they play, the one
/// for channel 10, where devices have their drums, and whether it is recorded.
queued: Atomic(u32) = .init(nothing.id),
/// When the queued one takes over.
turns: Atomic(u8) = .init(@backingInt(Timing.bar)),
hears: [sig.ports]Atomic(u16) = @splat(.init(0xffff)),
/// Set by the main thread: so many frames what a cable brings has been on its way
/// before it got to the rack.
behind: Atomic(u32) = .init(0),
lane: Atomic(u8) = .init(0),
tenth: Atomic(u8) = .init(0),
zone: Atomic(u16) = .init(@bitCast(Mpe.Zone{})),
recording: Atomic(bool) = .init(false),
/// Set by the main thread: the knobs of the rack move with its clips.
rides: Atomic(bool) = .init(true),
/// Read by the main thread: the clip that plays and the tick where it began, and
/// whether more can still come of what is recorded.
current: Atomic(u32) = .init(nothing.id),
began: Atomic(i64) = .init(0),
taking: Atomic(bool) = .init(false),
/// Set by the main thread before the track joins a song: where the clip began
/// that it goes on with.
former: Atomic(i64) = .init(never),

/// Not asked yet. A track that joins a song begins at the current bar, if it
/// goes on with nothing.
fresh: bool = true,
/// What plays, wherever it is from, and its number.
clip: *const Clip = &nothing,
id: u32 = nothing.id,
work: Stage.Workspace = undefined,
pending: Pattern.Attacks = .{},
group: Pattern.Attacks = .{},
place: Clip.Place = undefined,
cursor: usize = 0,
voices: Pattern.Voices = .{},
origin: i64 = 0,
/// From this tick on it is heard. The timeline can begin in the middle of a clip.
came: f64 = 0,
/// So many ticks the timeline was behind the song then.
shift: i64 = 0,
/// So many ticks it is behind the song in this block, whether the track follows it or
/// not. Chords are read at the place on the timeline, as the other devices read them, so
/// a loop hears those of its bars again each time around.
adrift: i64 = 0,
/// Nothing of it was heard before the next step.
opens: bool = false,
/// Its clip has begun in this block.
anew: bool = false,
/// The step that is due next, counted from the origin.
next: i64 = 0,
/// The pattern was replaced. Its notes end at the next step.
replaced: bool = false,
/// The next played note, the time around the clip it belongs to, and those that sound.
hand: usize = 0,
pass: i64 = 0,
held: [64]Held = undefined,
holding: usize = 0,
/// Keys that are down, and whether this block is recorded.
keys: [lanes][128]?Key = @splat(@splat(null)),
/// The selected clip can be played on the keyboard before it is launched.
selection: @import("exchange.zig").Exchange(Selection) = .{ .slots = @splat(.{}) },
/// Remember the pitches actually sent for each trigger, across edits,
/// selection changes and clip launches. Two octaves address the same pads.
chords: [lanes][16]Favorites.Pad = @splat(@splat(.{})),
down: usize = 0,
/// Member keys are independent even when their lane and pitch coincide.
fingers: [64]Finger = undefined,
touches: usize = 0,
serial: u21 = 0,
pre: [sig.ports][16][4]f32 = @splat(@splat(@splat(0))),
last_zone: Mpe.Zone = .{},
/// The wheels have gone to rest for another zone, which begins with the next block.
parting: bool = false,
records: bool = false,
wheels: [lanes][Curves.codes]Spot = @splat(resting),
/// Those that the clip has moved, and those that are being recorded.
moved: [lanes]Codes = @splat(.empty),
taken: [lanes]Codes = @splat(.empty),
/// The clip has just begun, so all of its wheels say where they are.
chase: bool = false,
/// The frame from which on the slopes of the curves are due again.
slope: u64 = 0,
/// They hold what goes out after its key, for each of the jacks with notes.
pedals: [phase]midi.Pedal = @splat(.{}),
/// How many sources hold each note. Only the last one lets go.
sounding: [lanes][128]u8 = @splat(@splat(0)),
total: usize = 0,
/// Where the song was as the last block ended.
last: f64 = 0,
/// Frames so far, as this block begins, and when each note began.
now: u64 = 0,
since: [lanes][128]u64 = @splat(@splat(0)),
/// On which MIDI channel each note began outside, counted from 1. It ends there, whatever
/// has become of the track since.
lines: [lanes][128]u8 = @splat(@splat(0)),
/// What cables have brought in the last block, and that together with what was played.
fed: [192]sig.Live = undefined,
feeding: usize = 0,
/// One of them holds the wheel.
bent: bool = false,
/// There was more than fits, so an end may be missing.
flood: bool = false,
merged: [192 + 1024]sig.Live = undefined,
/// Notes that ended on the frame where they began. That takes one more block.
late: [128]struct { lane: u2, pitch: u7, member: Mpe.Member = .{}, release: u7 = 0 } = undefined,
lates: usize = 0,
/// `at` counts frames, like `now`. A key that is recorded goes to the clip that played
/// when it went down, whatever plays by the time that somebody lets go.
const Finger = struct {
    key: Key,
    lane: u2,
    pitch: u7,
    member: Mpe.Member,
    capture: Mpe.Capture = .{},
    /// A cable retains its original ID when this track must supply a fresh one.
    input: Mpe.Member = .{},
};
const Key = struct { velocity: u7, port: u8, channel: u4, trial: bool, at: f64, chord: ?u4 = null, take: ?struct { clip: u32, origin: i64, home: ?i64, start: f64 } = null };
const Codes = std.StaticBitSet(Curves.codes);
/// A played note that sounds, and the hits that it still has in store.
const Held = struct {
    lane: u2,
    pitch: u7,
    end: i64,
    velocity: u7 = 0,
    cue: Cue = .{},
    left: u5 = 0,
    next: f64 = 0,
    every: f64 = 0,
    expression: Mpe.Gesture = .{},
    start: f64 = 0,
    duration: f64 = 1,
    last_values: [4]?u14 = @splat(null),
    cursor: u8 = 0,
    fn nextPoint(h: *const Held) f64 {
        if (h.cursor >= h.expression.count or h.cue.member.id == 0) return std.math.inf(f64);
        const p = h.expression.data[h.cursor];
        return h.start + @round(h.duration * fl(p.at) / Mpe.last);
    }
};
/// What a sampler is asked to do for one hit.
const Cue = struct { locks: u32 = 0, offset: u8 = 0, backwards: bool = false, member: Mpe.Member = .{} };
/// Where a wheel is. What nobody knows yet is no number.
const Spot = struct {
    /// On the device, and as the instruments were told last.
    hand: f32,
    given: f32,
    /// The place in the song up to which the hand is stronger than the clip.
    until: f64 = free,
};
const free = -std.math.inf(f64);
const held_down = std.math.inf(f64);
const resting = blk: {
    @setEvalBranchQuota(10000);
    var spots: [Curves.codes]Spot = undefined;
    for (&spots, 0..) |*x, i| {
        const rest = (Wheel{ .code = i, .lane = 0 }).rest() orelse std.math.nan(f32);
        x.* = .{ .hand = rest, .given = rest };
    }
    break :blk spots;
};

/// All notes that begin in one step, in order and before `place.shift`.
fn list(c: *const Clip, work: *Stage.Workspace, place: Clip.Place, origin: i64, opening: bool, out: *Pattern.Attacks) void {
    out.count = 0;
    if (!c.sequencer) return;
    const settings = c.atTick(origin + place.index * ticks_per_step + place.shift);
    for (0..@min(lanes, c.pattern.count)) |lane| {
        if (c.silent >> @intCast(lane) & 1 != 0 and !(lane == drum_lane and c.favorites.drives())) continue;
        const stage = Stage{ .p = &c.pattern, .s = settings, .lane = lane, .base = 0, .opening = opening or place.first, .more = !place.last, .workspace = work };
        stage.play(place.index, out);
    }
}
/// The group at `i` after the pattern's own effects, moved to where it is heard.
fn heard(c: *const Clip, place: Clip.Place, step: *Pattern.Attacks, i: *usize, out: *Pattern.Attacks) []Pattern.Attack {
    const raw = step.group(i.*);
    const first = i.*;
    i.* += raw.len;
    out.count = 0;
    for (chrono.performance.apply(&c.pattern, c.settings, 0, step.items[first..i.*])) |a| {
        var b = a;
        if (c.generator_route) |route| if (b.lane == route.lane) {
            b.note.channel = route.output;
        };
        b.tick += place.shift;
        b.end += place.shift;
        if (place.end) |end| {
            if (b.tick >= end) continue;
            b.end = @min(b.end, end);
        }
        if (b.lane == drum_lane) if (c.favorites.trigger(b.note.pitch, false)) |pad| {
            const strength = b.note.velocity;
            b.note.channel = c.favorites.lane;
            b.lane = c.favorites.lane;
            b.drum = c.favorites.lane == drum_lane;
            b.independent = false;
            for (0..pad.count) |k| {
                if (out.count == out.items.len) break;
                b.note.pitch = pad.pitches[k];
                b.note.velocity = pad.velocityAt(k, strength);
                out.items[out.count] = b;
                out.count += 1;
            }
            continue;
        } else if (c.silent & (1 << drum_lane) != 0) continue;
        if (out.count == out.items.len) break;
        out.items[out.count] = b;
        out.count += 1;
    }
    return out.items[0..out.count];
}

/// Main thread. Zero restores the bank belonging to the playing clip.
pub fn selectFavorites(t: *Track, id: u32, bank: *const Favorites) void {
    t.selection.publish(&.{ .id = id, .bank = bank.* });
}
fn liveFavorites(t: *const Track) *const Favorites {
    const selected = t.selection.current();
    return if (selected.id != 0) &selected.bank else &t.clip.favorites;
}
pub fn process(t: *Track, out: []sig.Signal, ctx: *const sig.Context) void {
    _ = t.selection.take();
    if (t.flood) t.unplug();
    if (t.feeding == 0) return t.go(out, ctx);
    // Both are in the order of time.
    const last = @as(u32, @intCast(ctx.frames)) - 1;
    var n: usize = 0;
    var k: usize = 0;
    for (t.fed[0..t.feeding]) |*x| {
        x.frame = @min(x.frame, last);
        while (k < ctx.live.len and ctx.live[k].frame <= x.frame) : (k += 1) {
            t.merged[n] = ctx.live[k];
            n += 1;
        }
        t.merged[n] = x.*;
        n += 1;
    }
    for (ctx.live[k..]) |x| {
        t.merged[n] = x;
        n += 1;
    }
    t.feeding = 0;
    var own = ctx.*;
    own.live = t.merged[0..n];
    t.go(out, &own);
}
/// The notes that a cable has brought in this block, for the next one. They began so
/// many frames earlier.
pub fn feed(t: *Track, from: *const sig.Notes, late: u32) void {
    const delay = fl(late + t.behind.load(.monotonic));
    const move = struct {
        fn f(to: *Track, x: *const sig.Turn, wait: f64) void {
            to.bring(.{ .frame = x.frame, .member = x.member, .channel = x.member.channel, .late = @floatCast(wait), .port = sig.cable, .move = .{ .number = x.number, .value = x.value, .pitch = x.pitch } });
        }
    }.f;
    // A pedal goes down before the notes of its frame. What belongs to one note only
    // comes after them, for the note before it on this channel has to end first.
    for (from.moves()) |*x| if (x.member.id == 0) move(t, x, delay);
    for (from.slice()) |*x| t.bring(.{ .frame = x.frame, .on = x.on, .pitch = x.pitch, .velocity = x.velocity, .late = @floatCast(delay + fl(x.late)), .port = sig.cable, .member = x.member, .channel = if (x.drum) 9 else x.member.channel });
    for (from.moves()) |*x| if (x.member.id != 0) move(t, x, delay);
}
fn bring(t: *Track, x: sig.Live) void {
    const room: usize = if (x.on or x.move != null) 96 else t.fed.len;
    if (t.feeding >= room) {
        t.flood = true;
        return;
    }
    var i = t.feeding;
    while (i > 0 and t.fed[i - 1].frame > x.frame) : (i -= 1) t.fed[i] = t.fed[i - 1];
    t.fed[i] = x;
    t.feeding += 1;
}
/// A cable came or went, so whatever they hold is let go of.
pub fn unplug(t: *Track) void {
    t.feeding = 0;
    t.flood = false;
    for (&t.keys) |*lane| for (lane, 0..) |*k, pitch| if (k.*) |*x| {
        if (x.port == sig.cable) t.bring(.{ .frame = 0, .pitch = @intCast(pitch), .port = sig.cable, .channel = x.channel });
    };
    for (t.fingers[0..t.touches]) |*x| if (x.key.port == sig.cable) t.bring(.{ .frame = 0, .pitch = x.pitch, .port = sig.cable, .member = x.input, .channel = x.key.channel });
    if (t.bent) t.bring(.{ .frame = 0, .port = sig.cable, .move = .{ .number = midi.bend, .value = 0 } });
    t.bent = false;
}
fn go(t: *Track, out: []sig.Signal, ctx: *const sig.Context) void {
    for (out[0..phase]) |*o| o.notes.clear();
    if (ctx.playing) t.adrift = ctx.shift;
    // The clip and the hand move wheels one after the other. One of them can be
    // the pedal.
    defer for (out[0..phase], &t.pedals) |*o, *p| {
        o.notes.order();
        p.process(&o.notes);
    };
    const records = ctx.playing and ctx.takes and t.recording.load(.acquire);
    const begins = records and !t.records;
    t.records = records;
    defer {
        t.now += ctx.frames;
        t.last = ctx.position + fl(ctx.frames) * ctx.increment;
        t.diary.pass(ctx);
        t.taking.store(records, .release);
    }
    const late = t.lates;
    t.lates = 0;
    for (t.late[0..late]) |k| if (k.member.id != 0) {
        t.releaseMember(out, 0, k.lane, k.pitch, k.member, k.release);
    } else t.lift(out, 0, k.lane, k.pitch);
    const zone: Mpe.Zone = @bitCast(t.zone.load(.acquire));
    if (zone != t.last_zone) {
        // Outside they go back on the channel where they were moved, so the new zone
        // begins a block later.
        t.parting = !t.parting and zone.mode != t.last_zone.mode and t.straighten(out);
        if (!t.parting) {
            t.pre = @splat(@splat(@splat(0)));
            t.last_zone = zone;
        }
    }
    if (!ctx.playing) {
        t.finish(ctx.position);
        t.diary.close();
        t.receive();
        t.renew();
        t.silence(out, 0);
        t.settle(out, 0, false);
        for (ctx.live) |*l| t.key(out, ctx, l);
        return;
    }
    if (ctx.jump or t.fresh) {
        // Also what it did before it was away.
        t.finish(t.last);
        t.fresh = false;
        t.receive();
        t.silence(out, 0);
        const this = joins(&t.former, ctx);
        if (t.follows()) t.enter(out, ctx) else t.begin(this, ctx.position);
        t.settle(out, 0, true);
    } else if (t.follows()) {
        if (ctx.leap) {
            t.leave(ctx.position);
            t.silence(out, 0);
            t.enter(out, ctx);
            t.settle(out, 0, true);
        } else if (t.score.relay.waiting()) t.rescore(out, ctx);
    }
    var turn: ?Bar = null;
    if (t.exchange.waiting()) {
        const id = t.queued.load(.acquire);
        if (id == t.exchange.current().id) {
            const version = t.clip.version;
            t.receive();
            if (!t.follows()) t.edit(out, ctx, version);
        } else if (id == along.id) {
            // Nobody has to wait for the timeline.
            t.finish(ctx.position);
            t.receive();
            t.silence(out, 0);
            t.enter(out, ctx);
            t.settle(out, 0, true);
        } else turn = boundary(ctx, @fromBackingInt(t.turns.load(.monotonic)));
    }
    t.diary.look(ctx, if (t.follows()) null else t.id, t.origin);
    // Whoever is only a little too early means the beginning.
    if (begins) for (&t.keys) |*lane| for (lane) |*k| if (k.*) |*x| {
        if (!x.trial and x.take == null and (fl(t.now) - x.at) * ctx.increment <= ticks_per_step / 2) t.hold(x, ctx.position);
    };
    if (begins) for (t.fingers[0..t.touches]) |*finger| {
        if (!finger.key.trial and finger.key.take == null and (fl(t.now) - finger.key.at) * ctx.increment <= ticks_per_step / 2) {
            t.hold(&finger.key, ctx.position);
            t.beginCapture(finger);
        }
    };
    var from: usize = 0;
    if (turn) |x| {
        // Another clip takes over.
        from = x.frame;
        t.play(out, ctx, 0, from);
        t.finish(ctx.position + fl(from) * ctx.increment);
        t.receive();
        t.silence(out, @intCast(from));
        t.begin(x.tick, fl(x.tick));
        t.settle(out, @intCast(from), true);
        t.diary.turn(ctx, t.id, x.tick);
    }
    t.play(out, ctx, from, ctx.frames);
}
const Timing = Meter.Timing;
pub const Bar = struct { frame: usize, tick: i64 };
/// The frame of this block where the next bar begins, and its tick in the song.
/// Where the timeline goes on elsewhere, that is as good as a bar.
pub fn downbeat(ctx: *const sig.Context) ?Bar {
    return boundary(ctx, .bar);
}
/// The same for a launch that goes by another timing than the bar.
pub fn boundary(ctx: *const sig.Context, timing: Timing) ?Bar {
    if (ctx.leap) return .{ .frame = 0, .tick = @intFromFloat(@floor(ctx.position + epsilon)) };
    // A tempo boundary can end a block a fraction of a frame past the
    // downbeat. The first sample in the next block still owns that tick.
    const here = ctx.tick() - fl(ctx.shift);
    const from: i64 = @intFromFloat(if (timing == .off) @floor(here + epsilon) else @ceil(here - epsilon));
    const start = fl(Meter.launchAt(ctx.meters, from, timing)) + fl(ctx.shift);
    const frame = @max(0, @ceil(ctx.frameOf(start) - epsilon));
    return if (frame < fl(ctx.frames)) .{ .frame = @intFromFloat(frame), .tick = @intFromFloat(start) } else null;
}
/// The timeline has the track, until a clip of the grid takes over.
fn follows(t: *const Track) bool {
    return t.exchange.current().id == along.id;
}
/// Plays up to a frame, and on the way goes from one part of the timeline to the
/// next.
fn play(t: *Track, out: []sig.Signal, ctx: *const sig.Context, first: usize, to: usize) void {
    var from = first;
    if (t.follows()) while (t.score.seam(ctx)) |p| t.carry(ctx, p.clip, p.id);
    while (if (t.follows()) t.score.border(ctx) else null) |x| {
        if (x.frame >= to) break;
        t.run(out, ctx, from, @max(from, x.frame));
        from = @max(from, x.frame);
        _ = t.score.cross();
        t.leave(ctx.position + fl(from) * ctx.increment);
        t.silence(out, @intCast(from));
        t.assume(out, ctx, @intCast(from), fl(x.tick));
        t.settle(out, @intCast(from), true);
    }
    t.run(out, ctx, from, to);
}
/// Goes by the newest list, from wherever the timeline is.
fn enter(t: *Track, out: []sig.Signal, ctx: *const sig.Context) void {
    t.renew();
    _ = t.score.go(ctx.place());
    t.assume(out, ctx, 0, ctx.tick());
}
/// Plays what the timeline has at this tick of the song, as if it had been there
/// all the time.
fn assume(t: *Track, out: []sig.Signal, ctx: *const sig.Context, frame: u16, tick: f64) void {
    t.shift = ctx.shift;
    if (t.score.here()) |p| {
        t.show(p.clip, p.id);
        t.begin(p.origin + ctx.shift, tick);
        t.opens = t.next <= 0;
        t.recall(out, frame, tick);
    } else {
        t.show(&nothing, nothing.id);
        t.begin(ctx.shift + ctx.meters.at(@intFromFloat(@floor(tick - fl(ctx.shift) + epsilon))).start, tick);
    }
    t.came = tick;
}
/// There is another list. What plays goes on if it is still there.
fn rescore(t: *Track, out: []sig.Signal, ctx: *const sig.Context) void {
    const inside = t.score.inside;
    const was = t.clip;
    const version = was.version;
    const old = t.score.relay.take();
    // The old clip may be gone after that.
    defer t.score.relay.release(old);
    if (t.score.go(ctx.place())) |p| {
        if (inside and p.origin + ctx.shift == t.origin and (p.id == t.id or p.clip == was)) {
            t.carry(ctx, p.clip, p.id);
            return if (p.clip != was) t.edit(out, ctx, version);
        }
    } else if (!inside) return;
    // Where nothing was, a clip may have been made of what somebody plays just now.
    if (inside) t.leave(ctx.position);
    t.silence(out, 0);
    t.assume(out, ctx, 0, ctx.tick());
    t.settle(out, 0, true);
}
/// The clip that plays has changed.
fn edit(t: *Track, out: []sig.Signal, ctx: *const sig.Context, version: u32) void {
    if (t.clip.version != version) t.replaced = true;
    // Notes that were due before this block have been played.
    t.seek(ctx.position - ctx.increment * (1 - epsilon));
    t.settle(out, 0, true);
}
/// Where the clip of a track begins that joins a song, or that jumps with it.
pub fn joins(former: *Atomic(i64), ctx: *const sig.Context) i64 {
    const at = former.swap(never, .acquire);
    if (!ctx.jump and at != never and fl(at) <= ctx.position + epsilon) return at;
    return ctx.meters.at(@intFromFloat(@floor(ctx.place() + epsilon))).start + ctx.shift;
}
/// What the grid has for the track counts, unless it still follows the timeline.
fn receive(t: *Track) void {
    const before = t.follows();
    _ = t.exchange.take();
    const now = t.exchange.current();
    if (!t.follows()) t.show(now, now.id) else if (!before) t.show(&nothing, nothing.id);
}
/// Takes the newest list. Nothing of the one before plays any more.
fn renew(t: *Track) void {
    if (t.follows()) t.show(&nothing, nothing.id);
    t.score.relay.release(t.score.relay.take());
}
fn show(t: *Track, clip: *const Clip, id: u32) void {
    t.clip = clip;
    t.id = id;
    t.current.store(id, .release);
}
/// The same goes on, but it may belong to another block from here on. That is another
/// movement for the wheels.
fn carry(t: *Track, ctx: *const sig.Context, clip: *const Clip, id: u32) void {
    if (id != t.id) t.leave(ctx.position);
    t.show(clip, id);
}
/// While stopped, a new clip takes over at once.
pub fn idle(t: *Track) void {
    t.taking.store(false, .release);
    if (t.exchange.waiting()) t.receive();
    if (t.score.relay.waiting()) t.renew();
}
fn begin(t: *Track, origin: i64, position: f64) void {
    t.anew = true;
    t.origin = origin;
    t.came = fl(origin);
    t.began.store(origin, .release);
    t.next = @intFromFloat(@floor((position - fl(origin) + epsilon) / ticks_per_step));
    if (t.due(t.next) + epsilon < position) t.next += 1;
    t.replaced = false;
    t.seek(position - epsilon);
    // It begins with its own wheels, but for those that somebody holds, or that are
    // being recorded. For these it is over with the clip.
    t.chase = true;
    const long = fl(t.clip.length());
    const over = fl(origin) + (@floor((position - fl(origin) + epsilon) / long) + 1) * long;
    for (&t.wheels, &t.taken) |*lane, *taken| for (lane, 0..) |*x, code| {
        if (x.until != held_down) x.until = if (taken.isSet(code)) over else free;
    };
}
/// Takes up step `k`, whose notes come next.
fn load(t: *Track, k: i64, opening: bool) void {
    t.place = t.clip.place(k);
    list(t.clip, &t.work, t.place, t.origin - t.adrift, opening, &t.pending);
    // From here on, song time instead of clip time.
    t.place.shift += t.origin;
    if (t.place.end) |*end| end.* += t.origin;
    t.cursor = 0;
}
/// The clip is taken up at this tick, and what began before that and goes on for a
/// while sounds from here on. Without that, a long chord would be missing until the
/// next one.
fn recall(t: *Track, out: []sig.Signal, frame: u16, tick: f64) void {
    const c = t.clip;
    var k = @max(0, t.next - 16);
    while (c.sequencer and k < t.next) : (k += 1) {
        t.load(k, k == 0);
        // What the last one of these steps still has in store is played as usual.
        while (t.cursor < t.pending.count and fl(t.pending.items[t.cursor].tick + t.place.shift) < tick - epsilon) {
            const group = heard(c, t.place, &t.pending, &t.cursor, &t.group);
            t.voices.cutGroup(group);
            if (group.len > 0) t.forget(fl(group[0].tick));
            for (group) |a| if (a.note.channel < lanes and t.voices.count < t.voices.items.len) t.voices.add(a);
        }
    }
    t.forget(tick + ticks_per_step - epsilon);
    var i: usize = 0;
    while (i < t.voices.count) {
        const n = t.voices.items[i].note;
        if (t.press(out, frame, @intCast(n.channel), n.pitch, n.velocity, .{})) i += 1 else t.voices.remove(i);
    }
    const long = c.length();
    const start = t.origin + @as(i64, @intFromFloat(@floor((tick - fl(t.origin) + epsilon) / fl(long)))) * long;
    const pass = @divFloor(start - t.origin, long);
    for (c.notes()) |n| {
        const at = start + n.start;
        if (n.start >= long or fl(at) >= tick - epsilon) break;
        const how = n.sounds();
        const end = @min(start + long, at + how.long);
        if (fl(end) < tick + ticks_per_step - epsilon or t.holding == t.held.len) continue;
        if (!n.comes(pass)) continue;
        // Of the hits of a rolled note, those that are still to come.
        const every = fl(how.long) / fl(@max(1, n.repeats));
        const gone: u32 = @intFromFloat(@min(16, @max(1, @ceil((tick - fl(at)) / every))));
        t.strikePlayed(out, frame, n, fl(at), end, gone, null);
    }
}
/// A drum clip may use its ordinary pad hits to play a voicing. Expand
/// once, after chance, and let the normal note lifetimes handle repeats,
/// cuts and seeks. Expressive member notes keep their own identity.
fn strikePlayed(t: *Track, out: []sig.Signal, frame: u16, n: Clip.Played, start: f64, end: i64, gone: u32, now: ?f64) void {
    const voicing = t.clip.voicing(n);
    const every = fl(voicing.long) / fl(@max(1, n.repeats));
    const cue = if (voicing.pad != null) Cue{} else Cue{ .offset = n.offset, .locks = n.locks, .backwards = n.backwards, .member = t.unique(n.expression.member) };
    for (0..voicing.count()) |i| {
        if (t.holding == t.held.len) break;
        const tone = voicing.tone(i);
        if (!t.press(out, frame, voicing.lane, tone.pitch, tone.velocity, cue)) continue;
        t.held[t.holding] = .{ .start = start, .duration = fl(voicing.long), .expression = n.expression.read(&t.clip.gestures), .lane = voicing.lane, .pitch = tone.pitch, .end = end, .velocity = tone.velocity, .cue = cue, .left = @intCast(@as(u32, n.repeats) -| gone), .next = start + fl(gone) * every, .every = every };
        if (now) |at| express(&t.held[t.holding], out, frame, at);
        t.holding += 1;
    }
}
/// Notes of the sequencer that end up to this tick, before anybody has heard them.
fn forget(t: *Track, tick: f64) void {
    while (t.voices.ended(tick)) |i| t.voices.remove(i);
}
/// The tick of step `k` with its swing.
fn due(t: *const Track, k: i64) f64 {
    const c = t.clip;
    const at = c.place(k);
    return fl(c.settings.tick(at.index) + at.shift + t.origin);
}
/// Points `hand` at the first played note later than `position`.
fn seek(t: *Track, position: f64) void {
    const c = t.clip;
    const local = position - fl(t.origin);
    t.pass = @intFromFloat(@floor(local / fl(c.length())));
    t.hand = 0;
    while (t.handDue()) |at| {
        if (at > position) break;
        t.advance();
    }
}
fn handDue(t: *const Track) ?f64 {
    const c = t.clip;
    if (c.count == 0 or c.played[0].start >= c.length()) return null;
    return fl(t.origin + t.pass * c.length() + c.played[t.hand].start);
}
fn advance(t: *Track) void {
    const c = t.clip;
    t.hand += 1;
    // What lies past the end waits until the clip is longer.
    if (t.hand < c.count and c.played[t.hand].start < c.length()) return;
    t.hand = 0;
    t.pass += 1;
}

fn run(t: *Track, out: []sig.Signal, ctx: *const sig.Context, from: usize, to: usize) void {
    const c = t.clip;
    const length = fl(c.length());
    for (out[phase].cv.data[0][from..to], from..) |*v, i| {
        v.* = @floatCast(@mod(ctx.position + fl(i) * ctx.increment - fl(t.origin), length) / length);
    }
    if (!t.records) t.finish(ctx.position + fl(from) * ctx.increment);
    if (to > from) for (t.held[0..t.holding]) |*h| express(h, out, @intCast(from), ctx.position + fl(from) * ctx.increment);
    // A hand that takes a wheel in this block is stronger already.
    defer t.follow(out, ctx, from, to);
    var opening = if (t.follows()) t.opens else ctx.jump and from == 0;
    var frame = from;
    var live: usize = 0;
    while (live < ctx.live.len and ctx.live[live].frame < from) live += 1;
    while (true) {
        var at = t.due(t.next);
        if (t.cursor < t.pending.count) at = @min(at, fl(t.pending.items[t.cursor].tick + t.place.shift));
        if (t.voices.count > 0) at = @min(at, fl(t.voices.due));
        if (t.handDue()) |h| at = @min(at, h);
        for (t.held[0..t.holding]) |*h| at = @min(at, h.nextPoint(), if (h.left > 0) @min(h.next, fl(h.end)) else fl(h.end));
        var wait = @ceil(ctx.frameOf(at) - epsilon);
        if (live < ctx.live.len) wait = @min(wait, fl(ctx.live[live].frame));
        if (wait >= fl(to)) return;
        frame = @max(frame, @as(usize, @intFromFloat(@max(0, wait))));
        if (frame >= to) return;
        const f: u16 = @intCast(frame);
        const now = ctx.at(fl(frame)) + epsilon;
        if (t.due(t.next) <= now) {
            if (t.replaced) t.voices.cut(0xffff, @intFromFloat(t.due(t.next)));
            t.replaced = false;
            t.load(t.next, opening);
            t.next += 1;
            opening = false;
            t.opens = false;
        }
        t.expire(out, f, now);
        while (t.cursor < t.pending.count and fl(t.pending.items[t.cursor].tick + t.place.shift) <= now) {
            const group = heard(c, t.place, &t.pending, &t.cursor, &t.group);
            t.voices.cutGroup(group);
            t.expire(out, f, now);
            for (group) |a| {
                // Lanes keep their own channel here, so the channel names the jack.
                if (a.note.channel >= lanes or t.voices.count == t.voices.items.len) continue;
                if (t.press(out, f, @intCast(a.note.channel), a.note.pitch, a.note.velocity, .{})) t.voices.add(a);
            }
        }
        while (t.handDue()) |h| {
            if (h > now) break;
            const n = c.played[t.hand];
            const end = t.origin + (t.pass + 1) * c.length();
            if (t.holding < t.held.len and n.comes(t.pass))
                t.strikePlayed(out, f, n, h, @min(end, @as(i64, @intFromFloat(h)) + n.sounds().long), 1, now);
            t.advance();
        }
        // The further hits of notes that are rolled.
        for (t.held[0..t.holding]) |*x| {
            if (x.nextPoint() <= now) express(x, out, f, now);
            if (x.left == 0 or x.next > now or x.next >= fl(x.end)) continue;
            x.left -= 1;
            x.next += x.every;
            // Where it does not fit, the note that sounds goes on.
            if (x.cue.member.id == 0 and t.since[x.lane][x.pitch] == t.now + f) continue;
            if (out[all].notes.count + t.total + 3 > out[all].notes.items.len) continue;
            t.liftHeld(out, f, x);
            x.last_values = @splat(null);
            express(x, out, f, now);
            if (!t.press(out, f, x.lane, x.pitch, x.velocity, x.cue)) x.end = std.math.minInt(i64);
        }
        while (live < ctx.live.len and ctx.live[live].frame <= frame) : (live += 1) t.key(out, ctx, &ctx.live[live]);
    }
}
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
/// Ends what the clip plays. Keys that are down stay down.
fn silence(t: *Track, out: []sig.Signal, frame: u16) void {
    t.pending.count = 0;
    t.cursor = 0;
    t.voices.cutAll();
    for (t.held[0..t.holding]) |*h| h.end = std.math.minInt(i64);
    t.expire(out, frame, 0);
}
/// Whoever turns MPE on has heard before how the bends of single notes move the whole
/// track. That one must not stay bent. False if no wheel was away from its rest.
fn straighten(t: *Track, out: []sig.Signal) bool {
    var any = false;
    for (&t.wheels, 0..) |*codes, lane| for (codes, 0..) |*x, code| {
        const w = Wheel{ .code = @intCast(code), .lane = @intCast(lane) };
        // The pedal is the same one before and after.
        if (Mpe.Axis.of(w.number()) == null or !Curves.springs(w.number()) or std.math.isNan(x.hand) or x.hand == 0) continue;
        x.hand = 0;
        x.until = free;
        t.tell(out, 0, w, 0);
        any = true;
    };
    return any;
}
fn expire(t: *Track, out: []sig.Signal, frame: u16, now: f64) void {
    while (t.voices.ended(now)) |i| {
        const n = t.voices.items[i].note;
        t.lift(out, frame, @intCast(n.channel), n.pitch);
        t.voices.remove(i);
    }
    var i: usize = 0;
    while (i < t.holding) {
        const h = t.held[i];
        if (fl(h.end) > now) {
            i += 1;
            continue;
        }
        t.liftHeld(out, frame, &h);
        t.holding -= 1;
        t.held[i] = t.held[t.holding];
    }
}
/// A note on, or false when there is no room for it. There is always room
/// left to end every note that sounds, so none can hang.
fn press(t: *Track, out: []sig.Signal, frame: u16, lane: u2, pitch: u7, velocity: u7, cue: Cue) bool {
    const n = &t.sounding[lane][pitch];
    const since = &t.since[lane][pitch];
    if (out[all].notes.count + t.total + 3 > out[all].notes.items.len or n.* == 255) return false;
    if (cue.member.id != 0) {
        t.total += 1;
        send(out, frame, lane, pitch, @max(1, velocity), cue);
        return true;
    }
    if (n.* == 0 or since.* != t.now + frame) {
        if (n.* > 0) send(out, frame, lane, pitch, 0, .{}) else t.total += 1;
        send(out, frame, lane, pitch, @max(1, velocity), cue);
        since.* = t.now + frame;
    }
    n.* += 1;
    return true;
}
fn lift(t: *Track, out: []sig.Signal, frame: u16, lane: u2, pitch: u7) void {
    const n = &t.sounding[lane][pitch];
    // Whoever listens takes the ends on a frame before the beginnings.
    if (n.* == 1 and t.since[lane][pitch] == t.now + frame and t.lates < t.late.len) {
        t.late[t.lates] = .{ .lane = lane, .pitch = pitch };
        t.lates += 1;
        return;
    }
    n.* -= 1;
    if (n.* > 0) return;
    t.total -= 1;
    send(out, frame, lane, pitch, 0, .{});
}
fn send(out: []sig.Signal, frame: u16, lane: u2, pitch: u7, velocity: u7, cue: Cue) void {
    for ([_]usize{ all, first_lane + @as(usize, lane) }) |jack| {
        _ = out[jack].notes.push(.{ .frame = frame, .on = velocity > 0, .lane = lane, .pitch = pitch, .velocity = velocity, .drum = lane == drum_lane, .member = cue.member, .offset = cue.offset, .locks = cue.locks, .backwards = cue.backwards });
    }
}
/// An immutable clip can be present more than once, or overlap live play.
/// Give such overlapping copies independent runtime IDs.
fn unique(t: *Track, wanted: Mpe.Member) Mpe.Member {
    if (wanted.id == 0) return wanted;
    var m = wanted;
    while (t.inUse(m.id)) m.id = t.nextId();
    return m;
}
fn inUse(t: *const Track, id: u21) bool {
    for (t.fingers[0..t.touches]) |*f| if (f.member.id == id) return true;
    for (t.held[0..t.holding]) |*h| if (h.cue.member.id == id) return true;
    for (t.late[0..t.lates]) |x| if (x.member.id == id) return true;
    return false;
}
fn nextId(t: *Track) u21 {
    t.serial +%= 1;
    if (t.serial == 0) t.serial = 1;
    return t.serial;
}
fn liftHeld(t: *Track, out: []sig.Signal, frame: u16, h: *const Held) void {
    if (h.cue.member.id == 0) return t.lift(out, frame, h.lane, h.pitch);
    t.releaseMember(out, frame, h.lane, h.pitch, h.cue.member, h.expression.release);
}
fn releaseMember(t: *Track, out: []sig.Signal, frame: u16, lane: u2, pitch: u7, member: Mpe.Member, release: u7) void {
    if (t.lates < t.late.len) for (out[all].notes.slice()) |*n| {
        if (n.frame == frame and n.on and n.member == member) {
            t.late[t.lates] = .{ .lane = lane, .pitch = pitch, .member = member, .release = release };
            t.lates += 1;
            return;
        }
    };
    t.total -= 1;
    for ([_]usize{ all, first_lane + @as(usize, lane) }) |jack| {
        _ = out[jack].notes.push(.{ .frame = frame, .lane = lane, .on = false, .pitch = pitch, .velocity = release, .drum = lane == drum_lane, .member = member });
    }
}
fn gesture(out: []sig.Signal, frame: u16, lane: u2, pitch: u7, member: Mpe.Member, axis: Mpe.Axis, value: f32) bool {
    var sent = true;
    for ([_]usize{ all, first_lane + @as(usize, lane) }) |jack| {
        sent = out[jack].notes.turn(.{ .frame = frame, .lane = lane, .pitch = pitch, .number = axis.number(), .value = value, .member = member }) and sent;
    }
    return sent;
}
/// Evaluate at a block boundary, seek or attack and send only changed values.
fn express(h: *Held, out: []sig.Signal, frame: u16, tick: f64) void {
    if (h.cue.member.id == 0 or tick >= fl(h.end)) return;
    var at = Mpe.Gesture.fraction(tick - h.start, h.duration);
    while (h.nextPoint() <= tick + epsilon) {
        at = @max(at, h.expression.data[h.cursor].at);
        h.cursor += 1;
    }
    for (Mpe.axes, &h.last_values) |axis, *prev| {
        const value = h.expression.at(axis, at);
        const v = axis.unit(value);
        if (prev.* != v and gesture(out, frame, h.lane, h.pitch, h.cue.member, axis, value)) prev.* = v;
    }
}
fn beginCapture(t: *Track, f: *Finger) void {
    f.capture.count = 0;
    for (Mpe.axes, t.pre[f.key.port][f.key.channel]) |axis, value| if (value != 0) f.capture.add(0, axis, value);
}
fn storeFinger(t: *Track, f: *Finger, end: f64, release: u7) void {
    const x = f.key.take orelse return;
    f.key.take = null;
    _ = t.takes.push(.{ .note = .{ .clip = x.clip, .home = x.home, .lane = f.lane, .pitch = f.pitch, .velocity = f.key.velocity, .start = x.start - fl(x.origin), .end = @max(x.start, end) - fl(x.origin), .expression = f.capture.finish(f.member, end - x.start, release) } });
}
fn memberKey(t: *Track, out: []sig.Signal, ctx: *const sig.Context, l: *const sig.Live, at: f64, hears: bool) bool {
    const z = t.last_zone;
    const routed = l.member.id != 0;
    const member = routed or (l.port < sig.devices and z.has(l.channel));
    if (!member and t.touches == 0) return false;
    const frame: u16 = @intCast(l.frame);
    const pre = &t.pre[l.port][l.channel];
    const found = for (t.fingers[0..t.touches], 0..) |*finger, i| {
        if (finger.key.port == l.port and finger.key.channel == l.channel and finger.input == l.member) break i;
    } else null;
    if (l.move) |move| {
        if (!member and found == null) return false;
        const axis = Mpe.Axis.of(move.number) orelse return false;
        if (!hears and found == null) return true;
        pre[@backingInt(axis)] = move.value;
        const f = &t.fingers[found orelse return true];
        if (!routed and move.pitch != null and move.pitch != f.pitch) return true;
        _ = gesture(out, frame, f.lane, f.pitch, f.member, axis, move.value);
        var event = l.*;
        event.member = f.member;
        t.performance.wheel(ctx, &event, Wheel.of(f.lane, move.number, null), move.value);
        if (f.key.take) |take| f.capture.add(at - take.start, axis, move.value);
        return true;
    }
    if (found) |index| {
        const f = &t.fingers[index];
        if (!l.on and l.pitch != f.pitch) return false;
        // A reused member channel implicitly releases its previous occupant.
        var event = l.*;
        event.member = f.member;
        event.pitch = f.pitch;
        if (l.on) {
            event.on = false;
            event.velocity = 0;
        }
        t.releaseMember(out, frame, f.lane, f.pitch, f.member, event.velocity);
        if (!f.key.trial) t.performance.note(ctx, &event, f.lane);
        t.storeFinger(f, at, event.velocity);
        t.touches -= 1;
        t.fingers[index] = t.fingers[t.touches];
        if (!l.on) {
            pre.* = @splat(0);
            return true;
        }
        // The channel is bent already for the note that begins now.
    }
    if (!l.on or !member) return routed;
    if (!hears or t.touches == t.fingers.len) return true;
    const lane: u2 = @intCast(t.lane.load(.monotonic));
    const id = t.unique(if (routed) l.member else .{ .channel = l.channel, .id = t.nextId(), .range = z.range });
    if (!t.press(out, frame, lane, l.pitch, l.velocity, .{ .member = id })) return true;
    const f = &t.fingers[t.touches];
    f.* = .{ .key = .{ .velocity = l.velocity, .port = l.port, .channel = l.channel, .trial = l.trial, .at = fl(t.now + l.frame) - l.late }, .member = id, .input = l.member, .lane = lane, .pitch = l.pitch };
    t.touches += 1;
    var event = l.*;
    event.member = id;
    t.performance.note(ctx, &event, lane);
    for (Mpe.axes, pre.*) |axis, value| {
        _ = gesture(out, frame, lane, l.pitch, id, axis, value);
        if (value != 0) t.performance.wheel(ctx, &event, Wheel.of(lane, axis.number(), null), value);
    }
    if (t.records and !l.trial) {
        t.hold(&f.key, at);
        t.beginCapture(f);
    }
    return true;
}
fn key(t: *Track, out: []sig.Signal, ctx: *const sig.Context, l: *const sig.Live) void {
    const heard_here = t.hears[l.port].load(.monotonic) >> l.channel & 1 != 0;
    const input: u2 = @intCast((if (l.channel == 9 and l.port != sig.computer) &t.tenth else &t.lane).load(.monotonic));
    const frame: u16 = @intCast(l.frame);
    // What the player heard at that moment, not what plays by now.
    const at = ctx.at(fl(l.frame) - l.late);
    if (t.memberKey(out, ctx, l, at, heard_here)) return;
    if (l.move) |*m| if (l.port == sig.cable and m.number == midi.bend) {
        t.bent = m.value != 0;
    };
    const bank = t.liveFavorites();
    const playable = !l.trial and l.port != sig.cable;
    if (l.move) |*m| {
        // Sustain on the keyboard also holds the chord jack. A pedal-up
        // already resets every lane it reached, even after changing clips.
        if (m.number == midi.pedal and m.value != 0 and playable and bank.on and bank.lane != input)
            t.steer(out, ctx, l, m, bank.lane, at - fl(t.origin), heard_here);
        return t.steer(out, ctx, l, m, input, at - fl(t.origin), heard_here);
    }
    if (l.on) {
        const pad = if (playable) bank.trigger(l.pitch, true) else null;
        const lane = if (pad != null) bank.lane else input;
        const k = &t.keys[lane][l.pitch];
        // A second press without a release is an echo of our own output.
        if (!heard_here or k.* != null) return;
        var struck = Key{ .velocity = l.velocity, .port = l.port, .channel = l.channel, .trial = l.trial, .at = fl(t.now + l.frame) - l.late };
        if (pad) |p| {
            const slot: u4 = @intCast(if (l.pitch < 60) l.pitch - 36 else l.pitch - 60 + 8);
            const held = &t.chords[lane][slot];
            held.* = .{};
            for (0..p.count) |i| {
                const pitch = p.pitches[i];
                const velocity = p.velocityAt(i, l.velocity);
                // Keep common tones sounding until their last key rises.
                const sources = &t.sounding[lane][pitch];
                if (sources.* > 0) {
                    if (sources.* == 255) continue;
                    sources.* += 1;
                } else if (!t.press(out, frame, lane, pitch, velocity, .{})) continue;
                _ = held.add(pitch, velocity);
                var event = l.*;
                event.pitch = pitch;
                event.velocity = velocity;
                t.performance.note(ctx, &event, lane);
            }
            if (held.count == 0) return;
            struck.chord = slot;
        } else {
            if (!t.press(out, frame, lane, l.pitch, l.velocity, .{})) return;
            t.performance.note(ctx, l, lane);
        }
        k.* = struck;
        t.down += 1;
        if (t.records and !l.trial) t.hold(&k.*.?, at);
    } else for (&t.keys, 0..) |*all_keys, i| {
        const k = if (all_keys[l.pitch]) |*x| x else continue;
        if (k.port != l.port or k.channel != l.channel or (l.trial and !k.trial)) continue;
        if (k.chord) |slot| {
            const held = &t.chords[i][slot];
            for (held.pitches[0..held.count]) |pitch| {
                t.lift(out, frame, @intCast(i), pitch);
                var event = l.*;
                event.pitch = pitch;
                t.performance.note(ctx, &event, @intCast(i));
            }
        } else {
            t.lift(out, frame, @intCast(i), l.pitch);
            if (!k.trial) t.performance.note(ctx, l, @intCast(i));
        }
        t.store(@intCast(i), l.pitch, k, at);
        all_keys[l.pitch] = null;
        t.down -= 1;
    }
}
/// Tells everybody where a wheel is now.
fn tell(t: *Track, out: []sig.Signal, frame: u16, w: Wheel, value: f32) void {
    var told = true;
    for ([_]usize{ all, first_lane + @as(usize, w.lane) }) |jack| told = out[jack].notes.turn(w.turn(frame, value)) and told;
    t.wheels[w.lane][w.code].given = if (told) value else std.math.nan(f32);
}
/// The same for a wheel that the clip moves. On its way it takes steps as fine
/// as those of a device, but where it arrives counts exactly.
fn give(t: *Track, out: []sig.Signal, frame: u16, w: Wheel, value: f32, way: enum { slope, corner, start }) void {
    const given = t.wheels[w.lane][w.code].given;
    const fine: f32 = if (w.number() == midi.bend) Curves.full else 127;
    if (switch (way) {
        .slope => @round(value * fine) != @round(given * fine),
        .corner => value != given,
        .start => true,
    }) t.tell(out, frame, w, value);
}
/// Hands on a wheel that somebody has moved. Whoever let go of one while the
/// track heard it has to let go of it here too, even if the device plays another
/// track by now. The clip goes on where the hand lets go. What does not go back
/// by itself stays where it was put until the clip starts over, or for a moment
/// longer if it still moves then.
fn steer(t: *Track, out: []sig.Signal, ctx: *const sig.Context, l: *const sig.Live, m: *const sig.Move, lane: u2, at: f64, heard_here: bool) void {
    const springs = Curves.springs(m.number);
    const rests = springs and m.value == 0;
    const long = fl(t.clip.length());
    for (&t.wheels, 0..) |*codes, i| {
        const w = Wheel.of(@intCast(i), m.number, m.pitch);
        const x = &codes[w.code];
        if (!(heard_here and i == lane) and !(rests and x.hand != 0)) continue;
        const before = x.*;
        x.hand = m.value;
        t.performance.wheel(ctx, l, w, m.value);
        t.tell(out, @intCast(l.frame), w, m.value);
        if (!ctx.playing) {
            x.until = if (springs and !rests) held_down else free;
            continue;
        }
        const goes_on = fl(t.origin) + at <= before.until;
        const until = if (rests) at else if (springs) held_down else @max(if (goes_on) before.until - fl(t.origin) else (@floor(at / long) + 1) * long, at + 0.05 * ctx.rate * ctx.increment);
        x.until = if (rests) ctx.position + fl(ctx.frames) * ctx.increment else fl(t.origin) + until;
        if (l.trial or !t.records) continue;
        const taken = t.taken[i].isSet(w.code) and goes_on;
        // It was held before the recording began.
        if (rests and !taken) continue;
        t.taken[i].setValue(w.code, !rests);
        _ = t.takes.push(.{ .turn = .{ .clip = t.id, .home = t.home(), .wheel = w, .first = !taken, .value = m.value, .before = before.given, .at = at, .until = until } });
    }
}
/// Moves the wheels as the clip wants, but for those that somebody holds.
fn follow(t: *Track, out: []sig.Signal, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == to) return;
    const c = t.clip;
    const chase = t.chase;
    t.chase = false;
    if (c.curves.count == 0) return;
    const long = fl(c.length());
    // In ticks since the clip began, and where it started over last.
    const here = ctx.position - fl(t.origin) + fl(from) * ctx.increment;
    const start = @floor((here + epsilon) / long) * long;
    // It starts over right here.
    const begins = chase or here - start < ctx.increment * (1 - epsilon);
    const slopes = begins or t.now + from >= t.slope;
    // Devices do not send more often than this either.
    if (slopes) t.slope = t.now + from + @as(u64, @intFromFloat(ctx.rate / 200));
    var i: usize = 0;
    while (c.curves.from(i)) |curve| : (i += curve.len) {
        const w = curve[0].wheel;
        // The plan moves the knobs of the rack.
        if (w.knob) break;
        const x = &t.wheels[w.lane][w.code];
        t.moved[w.lane].set(w.code);
        if (fl(t.origin) + here + epsilon < x.until) continue;
        const back = x.until != free;
        x.until = free;
        var pass = start;
        var at = @max(0, here - start);
        if (slopes or back) t.give(out, @intCast(from), w, Curves.shareOf(Curves.at(curve, at)), if (begins) .start else if (back) .corner else .slope);
        while (true) {
            var k = Curves.later(curve, at);
            while (k < curve.len and fl(curve[k].at) < long) : (k += 1) {
                const frame = t.frameOf(ctx, pass + fl(curve[k].at), from) orelse break;
                if (frame >= to) break;
                t.give(out, @intCast(frame), w, Curves.shareOf(fl(curve[k].value)), .corner);
            }
            // It may start over within this block.
            pass += long;
            at = 0;
            const frame = t.frameOf(ctx, pass, from) orelse break;
            if (frame >= to) break;
            t.give(out, @intCast(frame), w, Curves.shareOf(Curves.at(curve, 0)), .start);
        }
    }
}
/// The frame of this block that belongs to a tick of the clip, if it has one.
fn frameOf(t: *const Track, ctx: *const sig.Context, tick: f64, from: usize) ?usize {
    const frame = @ceil(ctx.frameOf(tick + fl(t.origin)) - epsilon);
    return if (frame < fl(ctx.frames)) @intFromFloat(@max(fl(from), frame)) else null;
}
/// Gives back the wheels that the clip has moved and leaves alone from now on.
fn settle(t: *Track, out: []sig.Signal, frame: u16, plays: bool) void {
    const curves = &t.clip.curves;
    for (&t.moved, 0..) |*codes, lane| {
        var it = codes.iterator(.{});
        while (it.next()) |code| {
            const w = Wheel{ .code = @intCast(code), .lane = @intCast(lane) };
            if (plays and curves.of(w).len > 0) continue;
            codes.unset(code);
            const hand = t.wheels[lane][code].hand;
            if (!std.math.isNan(hand)) t.give(out, frame, w, hand, .corner);
        }
    }
}
/// Where what plays lies on the timeline, if the track follows that.
fn home(t: *const Track) ?i64 {
    return if (t.follows()) t.origin - t.shift else null;
}
/// A key is recorded from this tick of the song on.
fn hold(t: *Track, k: *Key, at: f64) void {
    k.take = .{ .clip = t.id, .origin = t.origin, .home = t.home(), .start = at };
    if (t.id != nothing.id) return;
    if (k.take.?.home) |place| _ = t.takes.push(.{ .press = .{ .home = place, .at = at - fl(t.origin) } });
}
fn store(t: *Track, lane: u2, pitch: u7, k: *Key, end: f64) void {
    const x = k.take orelse return;
    k.take = null;
    if (k.chord) |slot| {
        const held = &t.chords[lane][slot];
        for (0..held.count) |i| {
            _ = t.takes.push(.{ .note = .{ .clip = x.clip, .home = x.home, .lane = lane, .pitch = held.pitches[i], .velocity = held.velocities[i], .start = x.start - fl(x.origin), .end = @max(x.start, end) - fl(x.origin) } });
        }
        return;
    }
    const start = x.start - fl(x.origin);
    _ = t.takes.push(.{ .note = .{ .clip = x.clip, .home = x.home, .lane = lane, .pitch = pitch, .velocity = k.velocity, .start = start, .end = @max(start, end - fl(x.origin)) } });
}
/// Another part of the timeline begins. The clip before gets no more of the wheels,
/// but keys that are down go on. How much of that counts is for the clip to say.
fn leave(t: *Track, position: f64) void {
    for (&t.taken, 0..) |*codes, lane| {
        var it = codes.iterator(.{});
        while (it.next()) |code| _ = t.takes.push(.{ .over = .{ .clip = t.id, .home = t.home(), .wheel = .{ .code = @intCast(code), .lane = @intCast(lane) }, .at = position - fl(t.origin) } });
        codes.* = .empty;
    }
}
/// Recording ends. Keys that are still down are stored as far as they got, and
/// wheels stay where they are held.
fn finish(t: *Track, position: f64) void {
    t.leave(position);
    for (t.fingers[0..t.touches]) |*finger| if (finger.key.take != null) t.storeFinger(finger, position, 0);
    if (t.down == 0) return;
    for (&t.keys, 0..) |*lane, i| for (lane, 0..) |*k, pitch| if (k.*) |*held_key| t.store(@intCast(i), @intCast(pitch), held_key, position);
}

/// Main thread: the notes of one time around the clip, for drawing.
pub const Lister = struct {
    const Known = struct { pass: i64, origin: i64, id: u32, version: u32, steps: u16, sequencer: bool };
    work: Stage.Workspace = undefined,
    step: Pattern.Attacks = .{},
    group: Pattern.Attacks = .{},
    notes: [8192]Drawn = undefined,
    count: usize = 0,
    known: ?Known = null,
    pub const Drawn = struct { lane: usize, pitch: u7, velocity: u7, tick: i64, end: i64 };
    /// Ticks since the clip's first bar.
    pub fn sequence(l: *Lister, c: *const Clip, index: i64) []const Drawn {
        return l.sequenceAt(c, index, 0);
    }
    /// The clip starts at `origin` on the song's chord clock. Return clip
    /// ticks as before so the caller can trim or move this pass independently.
    pub fn sequenceAt(l: *Lister, c: *const Clip, index: i64, origin: i64) []const Drawn {
        const want = Known{ .pass = index, .origin = origin, .id = c.id, .version = c.version, .steps = c.steps, .sequencer = c.sequencer };
        if (l.known) |k| if (std.meta.eql(k, want)) return l.notes[0..l.count];
        l.known = want;
        l.count = 0;
        const steps: i64 = c.steps;
        var k = index * steps;
        while (k < (index + 1) * steps) : (k += 1) {
            const at = c.place(k);
            list(c, &l.work, at, origin, k == 0, &l.step);
            var i: usize = 0;
            while (i < l.step.count) for (heard(c, at, &l.step, &i, &l.group)) |a| {
                if (l.count == l.notes.len) return &l.notes;
                l.notes[l.count] = .{ .lane = a.lane, .pitch = a.note.pitch, .velocity = a.note.velocity, .tick = a.tick, .end = a.end };
                l.count += 1;
            };
        }
        return l.notes[0..l.count];
    }
};
