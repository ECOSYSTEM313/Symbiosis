//! What travels through a cable.
const std = @import("std");
const midi = @import("midi");
const Tempo = @import("tempo.zig");
/// The rack works in blocks of at most this many frames.
pub const block = 64;
/// Audio and CV cables carry up to this many voices side by side.
pub const voices = 8;
pub const Pair = @Vector(2, f32);
pub fn both(v: f32) Pair {
    return @splat(v);
}
pub const Type = enum {
    /// Stereo, around -1 to 1.
    audio,
    /// Pitch is one unit per octave, with 0 at middle C. Gates and envelopes
    /// run from 0 to 1.
    cv,
    notes,
    /// Audio and CV convert to each other. Notes only go to notes.
    pub fn feeds(from: Type, to: Type) bool {
        return (from == .notes) == (to == .notes);
    }
};
pub const Note = midi.Note;
pub const Notes = midi.Notes;
pub const Turn = midi.Turn;
pub fn Poly(comptime T: type) type {
    return struct { voices: usize = 1, data: [voices][block]T };
}
pub const Signal = union(Type) {
    audio: Poly(Pair),
    cv: Poly(f32),
    notes: Notes,
    pub fn silent(t: Type) Signal {
        return switch (t) {
            .audio => .{ .audio = .{ .data = @splat(@splat(both(0))) } },
            .cv => .{ .cv = .{ .data = @splat(@splat(0)) } },
            .notes => .{ .notes = .{} },
        };
    }
    pub fn count(s: *const Signal) usize {
        return switch (s.*) {
            .audio => |*a| a.voices,
            .cv => |*c| c.voices,
            .notes => 0,
        };
    }
    /// One frame as audio, which is also how CV is carried between modules.
    pub fn at(s: *const Signal, voice: usize, i: usize) Pair {
        return switch (s.*) {
            .audio => |*a| a.data[voice][i],
            .cv => |*v| both(v.data[voice][i]),
            .notes => both(0),
        };
    }
};
/// So many devices can play at once. After them comes the computer itself, with
/// its keyboard and its mouse.
pub const devices = 32;
pub const computer = devices;
pub const ports = devices + 2;
/// What comes to a track by a cable, and not from any device.
pub const cable = devices + 1;
/// A wheel, a lever or a knob of a device, and where it is now.
pub const Move = struct { number: u8, value: f32, pitch: ?u7 = null };
/// A key played on a MIDI device.
pub const Live = struct {
    member: midi.Mpe.Member = .{},
    frame: u32,
    on: bool = false,
    pitch: u7 = 0,
    velocity: u7 = 0,
    /// Frames from the moment it was played to the moment it is heard.
    late: f32 = 0,
    /// Only to be heard. Nobody records it.
    trial: bool = false,
    /// A translated Push key eligible for momentary note repeat.
    pad: bool = false,
    /// Where it came from.
    port: u8 = computer,
    channel: u4 = 0,
    /// If it was no key at all.
    move: ?Move = null,
};
/// Channels of the audio input. A device may have more, but nobody hears them.
pub const inputs = 256;
/// Pairs of channels that can go out.
pub const pairs = 128;
/// The live audio interface lends this buffer to the rack during a callback.
/// Values are still in volts. Only the interface knows their physical outlets.
pub const Voltage = struct {
    pub const buses = 8;
    volts: [buses][Sides.room]f32 = undefined,
    active: [Sides.room]u8 = undefined,
    claimed: [Sides.room]u8 = undefined,
    /// Oscillator tracking compensation belongs only to 1 V/oct pitch.
    pitch: [Sides.room]u8 = undefined,

    /// Conflicting sources must never add or depend on rack order. Keep
    /// the claim through the whole frame, even if a third source follows.
    pub fn put(cv: *Voltage, bus: u3, frame: usize, value: f32) void {
        const bit = @as(u8, 1) << bus;
        if (cv.claimed[frame] & bit != 0 or !std.math.isFinite(value)) {
            cv.active[frame] &= ~bit;
            cv.pitch[frame] &= ~bit;
        } else {
            cv.volts[bus][frame] = value;
            cv.active[frame] |= bit;
        }
        cv.claimed[frame] |= bit;
    }
};
/// What goes out beside the master, pair by pair, during one buffer. Several things may
/// go to the same pair, which adds them up.
pub const Sides = struct {
    /// Frames of the longest buffer.
    pub const room = 4096;
    main: usize = 0,
    /// How many pairs the device has. Whatever goes to others is not heard.
    count: usize = 0,
    /// Where the block begins in the buffer, and how long that is.
    at: usize = 0,
    frames: usize = 0,
    /// The pairs that something has gone to, one bit each. The others hold nothing.
    used: u128 = 0,
    data: [pairs][room]Pair = undefined,
    cv: ?*Voltage = null,
    /// Exclusive mono return during an oscillator sweep.
    calibration: ?struct { channel: usize, data: *[room]f32, collected: usize = 0 } = null,

    pub fn begin(s: *Sides, frames: usize) void {
        s.used = 0;
        s.at = 0;
        s.frames = @min(frames, room);
        if (s.cv) |cv| {
            @memset(cv.active[0..s.frames], 0);
            @memset(cv.claimed[0..s.frames], 0);
            @memset(cv.pitch[0..s.frames], 0);
        }
    }
    /// All of a pair in this buffer. Null if the device has no such pair.
    pub fn of(s: *Sides, pair: usize) ?[]Pair {
        if (pair >= @min(s.count, pairs)) return null;
        const to = s.data[pair][0..s.frames];
        const bit = @as(u128, 1) << @intCast(pair);
        if (s.used & bit == 0) @memset(to, both(0));
        s.used |= bit;
        return to;
    }
    /// One block of a sound goes to a pair.
    pub fn add(s: *Sides, pair: usize, from: []const Pair) void {
        const to = s.of(pair) orelse return;
        if (s.at + from.len > to.len) return;
        for (to[s.at..][0..from.len], from) |*y, x| y.* += x;
    }
};
/// What comes in from outside during one block.
pub const Input = struct {
    count: usize,
    data: *const [inputs][block]f32,
    /// Jacks whose channels are not there are as good as unplugged.
    bare: bool = false,
    /// Only the live input selected and enabled in the audio interface.
    cv_enabled: bool = false,
};
/// Where the song is during one block.
pub const Table = @import("theory").Tuning.Table;
pub const Context = struct {
    rate: f64,
    tempo: f64,
    playing: bool,
    /// The song started or moved, so nothing carries over from the last block.
    jump: bool,
    /// Monotonic musical time, also while the transport rests.
    performance: f64 = 0,
    /// Direct channel for a stage backup mix, or zero for the normal mix.
    backup: u32 = 0,
    /// A shared grid keeps running even when the local transport is stopped.
    external_tempo: ?*f64 = null,
    synq_ticks: ?f64 = null,
    /// Song position of the first frame, in ticks of 1/960 beat.
    position: f64,
    /// Average ticks per frame across this block.
    increment: f64,
    /// Change in BPM per tick on this part of a timeline ramp.
    slope: f64 = 0,
    frames: usize,
    live: []const Live = &.{},
    input: ?Input = null,
    /// Where sound goes that does not go through the master.
    sides: ?*Sides = null,
    cues: [2]u8 = @splat(255),
    /// Tenths of a decibel from the master controls.
    vca: [4]f32 = @splat(0),
    /// So many ticks the timeline is behind the song. At the end of its loop it
    /// starts over, while the song itself goes on, and with it all that keeps time.
    shift: i64 = 0,
    /// The timeline goes on elsewhere from the first frame on.
    leap: bool = false,
    cycle_from: u32 = 0,
    cycle_to: u32 = 0,
    history_offset: u32 = 0,
    /// What the grid plays is written down for the timeline.
    writes: bool = false,
    /// Whoever records takes along what comes in now.
    takes: bool = true,
    /// Where the loop of the timeline begins, for as long as the song is in it.
    round: ?i64 = null,
    /// The tempo at every place of the timeline, unless another device decides about
    /// that, and where the song was before this block.
    arrangement: ?*const @import("curves.zig") = null,
    meters: *const @import("meter.zig") = &.{},
    course: ?Tempo.Course = null,
    past: ?*const Tempo.Past = null,
    /// The chords of the song, if it has some.
    harmony: ?*const @import("theory").Harmony = null,
    /// The words of the song, if it has lyrics.
    recital: ?*const @import("words").Recital = null,
    /// Speech made ahead of time, if something in the song talks.
    spoken: ?*const @import("words").Spoken = null,
    /// How far each key is from its usual pitch, and which ones do not sound. Instruments
    /// go by it, and drums do not.
    tuning: *const Table = &.usual,

    /// From one tick of the song to another, as if the timeline had been as it is now all
    /// the time.
    pub fn seconds(c: *const Context, from: f64, to: f64) f64 {
        const shift: f64 = @floatFromInt(c.shift);
        return (c.course orelse Tempo.Course{ .base = c.tempo }).seconds(from - shift, to - shift);
    }
    /// From the beginning of the timeline.
    pub fn secondsTo(c: *const Context, to: f64) f64 {
        return c.seconds(@floatFromInt(c.shift), to);
    }
    /// Where the song is with a frame of this block, or where it was so many frames
    /// before it.
    pub fn at(c: *const Context, frame: f64) f64 {
        if (frame < 0 and c.playing) if (c.past) |p| return p.ago(@as(f64, @floatFromInt(c.history_offset)) - frame).position;
        if (c.slope != 0 and frame >= 0) return c.position + c.span().ticks(frame / c.rate);
        return c.position + frame * c.increment;
    }
    pub fn localAt(c: *const Context, frame: f64) f64 {
        if (frame < 0 and c.playing) if (c.past) |p| {
            const spot = p.ago(@as(f64, @floatFromInt(c.history_offset)) - frame);
            return spot.position - @as(f64, @floatFromInt(spot.timeline.shift));
        };
        return c.at(frame) - @as(f64, @floatFromInt(c.shift));
    }
    pub fn span(c: *const Context) Tempo.Span {
        return .{ .bpm = c.tempo, .slope = c.slope };
    }
    /// Exact frame offset for an event within this block. For a later
    /// event the caller only needs to know that it lies beyond this block.
    pub fn frameOf(c: *const Context, when: f64) f64 {
        const distance = when - c.position;
        const estimate = distance / c.increment;
        if (c.slope == 0 or estimate <= 0 or estimate >= @as(f64, @floatFromInt(c.frames))) return estimate;
        return c.span().seconds(distance) * c.rate;
    }
    /// The place on the timeline that belongs to the first frame, in ticks.
    pub fn place(c: *const Context) f64 {
        return c.position - @as(f64, @floatFromInt(c.shift));
    }
    /// The whole tick that is due with the first frame, if one is, and otherwise
    /// where the song is.
    pub fn tick(c: *const Context) f64 {
        const whole = @floor(c.position + 0.000001);
        return if (whole > c.position - c.increment) whole else c.position;
    }
};
