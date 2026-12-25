//! The drum synths as modules: on their own, or on the pads of a drum rack.
const std = @import("std");
const drums = @import("drums");
const midi = @import("midi");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Pair = sig.Pair;
const both = sig.both;
const Drum = @This();
const Param = Module.Param;
const Inputs = Module.Inputs;

/// A drum rack answers to 16 keys in a row.
pub const pads = 16;
pub const first_key = 36;
/// Where a rack keeps the level, side and choke group of its first pad.
pub const level = 0;
pub const side = pads;
pub const choke = 2 * pads;
const longest = 32;

synth: drums.Synth,
/// The settings that the synth has.
values: [longest]i32 = undefined,
/// Something still sounds.
awake: bool = false,
/// Frames since it was last loud enough to hear. A few of the synths keep up a
/// faint hiss and never report that they are done.
faint: f32 = 0,

/// The settings of a synth, then how it takes notes.
pub fn params(comptime kind: drums.Kind) []const Param {
    const controls = drums.controls(kind);
    const play: []const Param = switch (kind) {
        .monster_hat => &.{.{ .name = "PLAY", .max = 2, .initial = 0, .labels = &.{ "By key", "Closed", "Open" } }},
        .butterfly_snare => &.{.{ .name = "PLAY", .max = 1, .initial = 0, .labels = &.{ "By key", "Voice" } }},
        .wolf16 => &.{ .{ .name = "PITCH", .max = 1, .initial = 0, .labels = &.{ "By key", "Fixed" } }, .{ .name = "VOICES", .min = 1, .max = drums.Wolf16.polyphony, .initial = drums.Wolf16.polyphony } },
        else => &.{},
    };
    comptime var list: [controls.len]Param = undefined;
    inline for (controls, 0..) |c, i| list[i] = .{ .name = c.name, .min = c.min, .max = if (c.labels) |l| l.len - 1 else c.max, .initial = c.initial, .labels = c.labels, .log = c.log, .hidden = c.hidden, .digits = c.digits };
    const done = list ++ play[0..play.len].* ++ [_]Param{.{ .name = "KEY", .max = 127, .initial = 0 }};
    comptime std.debug.assert(done.len <= longest);
    return &done;
}
/// How many of them count on a pad. The pad decides about the key, and a sampler
/// has one voice there, at the pitch of its sound.
pub fn onPad(kind: drums.Kind, count: usize) usize {
    return if (kind == .wolf16) drums.controls(kind).len else count - 1;
}
pub const rack_params = blk: {
    var a: [3 * pads]Param = undefined;
    for (0..pads) |i| {
        a[level + i] = .{ .name = std.fmt.comptimePrint("LEVEL {d}", .{i + 1}), .max = 125, .initial = 100 };
        a[side + i] = .{ .name = std.fmt.comptimePrint("PAN {d}", .{i + 1}), .min = -100, .max = 100, .initial = 0 };
        a[choke + i] = .{ .name = std.fmt.comptimePrint("CHOKE {d}", .{i + 1}), .max = 4, .initial = 0, .labels = &.{ "Off", "1", "2", "3", "4" } };
    }
    break :blk a;
};

fn refresh(d: *Drum, m: *const Module) void {
    var changed = false;
    for (d.values[0..m.params.len], 0..) |*v, i| {
        const now = m.nearest(i);
        changed = changed or now != v.*;
        v.* = now;
    }
    if (changed) d.synth.set(d.values[0..drums.controls(d.synth).len]);
}
fn wake(d: *Drum, m: *const Module) void {
    d.refresh(m);
    d.awake = true;
    d.faint = 0;
}
fn hit(d: *Drum, m: *const Module, velocity: f32, key: i32, cue: drums.Cue) void {
    d.wake(m);
    const play = d.values[m.params.len - 2];
    switch (d.synth) {
        .wolf16 => |s| s.triggerAs(velocity, cue),
        .monster_hat => d.synth.trigger(velocity, key, play == 2 or play == 0 and key == 46),
        .butterfly_snare => |s| if (play == 1) s.triggerVoice(key, velocity) else s.trigger(key, velocity),
        else => d.synth.trigger(velocity, key, false),
    }
}
/// What makes a synth sound on its own: a note, the gate, or the mouse.
const Hand = struct {
    code: u16,
    /// Half steps above middle C, where a sampler plays its sound as it is.
    shift: i32 = 0,
    const gate = Hand{ .code = 1 << 15 };
    const mouse = Hand{ .code = gate.code + 1 };
    /// The notes for drums mean no pitch.
    fn of(n: sig.Note) Hand {
        return .{ .code = @as(u16, n.lane) << 7 | n.pitch, .shift = if (n.drum) 0 else @as(i32, n.pitch) - 60 };
    }
};
/// Off the pads, a sampler follows the keys and gives each a voice. If only one
/// key plays it, that one means no pitch either.
fn press(d: *Drum, m: *const Module, velocity: f32, key: i32, hand: Hand, cue: drums.Cue) void {
    if (d.synth != .wolf16) return d.hit(m, velocity, key, cue);
    d.wake(m);
    const fixed, const count, const only = d.values[m.params.len - 3 ..][0..3].*;
    d.synth.wolf16.pressAs(hand.code, if (fixed != 0 or only > 0) 0 else @floatFromInt(hand.shift), velocity, @intCast(count), cue);
}
fn lift(d: *Drum, hand: Hand) void {
    if (d.synth == .wolf16) d.synth.wolf16.lift(hand.code) else d.synth.release();
}
fn next(d: *Drum, gain: f32, patience: f32) Pair {
    const x = d.synth.next();
    if (!std.math.isFinite(x[0]) or !std.math.isFinite(x[1])) {
        d.stop();
        return both(0);
    }
    const y = Pair{ @floatCast(x[0]), @floatCast(x[1]) } * both(gain);
    d.faint = if (@reduce(.Max, @abs(y)) > 0.0005) 0 else d.faint + 1;
    // A sampler knows when it is done, and its sounds may have pauses.
    if (d.faint > patience and d.synth != .wolf16) d.awake = false;
    return y;
}
fn stop(d: *Drum) void {
    d.synth.reset();
    d.awake = false;
}
/// A sampler follows the wheel of a keyboard. The other synths are drums.
fn bend(d: *Drum, to: f32) void {
    if (d.synth == .wolf16) d.synth.wolf16.bend = 2 * to;
}
fn strength(n: sig.Note) f32 {
    return @as(f32, @floatFromInt(n.velocity)) / 127;
}
fn cueOf(n: sig.Note) drums.Cue {
    return .{ .offset = n.offset, .backwards = n.backwards };
}
/// How hard a pad is hit with the mouse.
const click = 0.8;

/// A synth on its own. It plays every note that arrives, or those of one key,
/// and also whenever its gate opens.
pub fn process(d: *Drum, m: *Module, in: *const Inputs, from: usize, to: usize) void {
    const key = m.nearest(m.params.len - 1);
    if (from == 0) {
        if (d.awake) d.refresh(m);
        if (in.rewired) {
            d.synth.release();
            d.bend(0);
        }
        if (m.poked.swap(0, .monotonic) != 0) d.press(m, click, if (key > 0) key else first_key, .mouse, .{});
    }
    for (from..to) |i| {
        for (in.notes[0..in.note_count]) |list| for (list.moves()) |*t| if (t.frame == i and t.number == midi.bend) d.bend(t.value);
        for (in.notes[0..in.note_count]) |list| for (list.slice()) |n| {
            if (n.frame != i or key > 0 and n.pitch != key) continue;
            if (n.on) d.press(m, strength(n), n.pitch, .of(n), cueOf(n)) else d.lift(.of(n));
        };
        switch (m.gate(in, 1, 0, i)) {
            .rise => d.press(m, if (in.count[2] == 0) 1 else std.math.clamp(in.get(2, 0, i)[0], 0, 1), if (key > 0) key else first_key, .gate, .{}),
            .fall => d.lift(.gate),
            .none => {},
        }
        // A hit may have brought in another model, which is louder or less so.
        m.out[0].audio.data[0][i] = if (d.awake) d.next(drums.trim(d.synth), 0.5 * m.rate) else both(0);
    }
    if (d.awake and to % sig.block == 0) d.awake = d.synth.active();
}

const Pad = struct {
    gain: [2]Module.Glide = @splat(.{}),
    /// Another pad of the group was hit. Falls from 1 until the pad is silent.
    fade: f32 = 1,
    choked: bool = false,

    /// Adds a pad to `out` and returns its peak.
    fn sound(p: *Pad, m: *const Module, d: *Drum, i: usize, out: []Pair, fall: f32) f32 {
        var peak: f32 = 0;
        const loud = m.heard(level + i) * 0.01;
        const trim = drums.trim(d.synth);
        const pan = m.heard(side + i) * 0.01;
        for (out) |*x| {
            if (!d.awake) break;
            if (p.choked) {
                p.fade *= fall;
                if (p.fade < 0.001) {
                    p.choked = false;
                    d.stop();
                    break;
                }
            }
            const gain = Pair{ p.gain[0].next(loud * @min(1, 1 - pan), m.rate), p.gain[1].next(loud * @min(1, 1 + pan), m.rate) };
            const y = d.next(trim, 0.5 * m.rate) * gain * both(p.fade);
            x.* += y;
            peak = @max(peak, @reduce(.Max, @abs(y)));
        }
        return peak;
    }
};
/// The pads of a rack, as far as sound is concerned. Their synths are modules.
pub const Kit = struct {
    state: [pads]Pad = @splat(.{}),

    const Event = struct { frame: usize, pad: usize, on: bool, velocity: f32, key: i32, cue: drums.Cue = .{} };

    pub fn process(k: *Kit, m: *Module, in: *const Inputs, from: usize, to: usize) void {
        const out = m.out[0].audio.data[0][0..];
        @memset(out[from..to], both(0));
        var events: [128]Event = undefined;
        var count: usize = 0;
        if (from == 0) {
            var poked = m.poked.swap(0, .monotonic);
            while (poked != 0) : (poked &= poked - 1) {
                const pad = @ctz(poked);
                events[count] = .{ .frame = 0, .pad = pad, .on = true, .velocity = click, .key = first_key + @as(i32, pad) };
                count += 1;
            }
            for (in.pads) |child| if (child) |c| {
                if (c.state.drum.awake) c.state.drum.refresh(c);
                if (in.rewired) c.state.drum.synth.release();
            };
        }
        for (in.notes[0..in.note_count]) |list| for (list.slice()) |n| {
            if (!n.drum or n.frame < from or n.frame >= to or count == events.len) continue;
            events[count] = .{ .frame = n.frame, .pad = padOf(n.pitch), .on = n.on, .velocity = strength(n), .key = n.pitch, .cue = cueOf(n) };
            count += 1;
        };
        // Several cables deliver their notes one after the other.
        std.sort.insertion(Event, events[0..count], {}, struct {
            fn before(_: void, a: Event, b: Event) bool {
                return a.frame < b.frame;
            }
        }.before);
        const fall = @exp(-1 / (0.0015 * m.rate));
        for (in.pads, &k.state, 0..) |child, *p, i| {
            const c = child orelse continue;
            const d = c.state.drum;
            const group = m.nearest(choke + i);
            var peak: f32 = 0;
            var at = from;
            for (events[0..count]) |e| {
                const mine = e.pad == i;
                if (!mine and (group == 0 or !e.on or !d.awake or m.nearest(choke + e.pad) != group)) continue;
                peak = @max(peak, p.sound(m, d, i, out[at..e.frame], fall));
                at = e.frame;
                if (!mine) {
                    p.choked = true;
                } else if (e.on) {
                    p.choked = false;
                    p.fade = 1;
                    d.hit(c, e.velocity, e.key, e.cue);
                } else d.synth.release();
            }
            peak = @max(peak, p.sound(m, d, i, out[at..to], fall));
            if (d.awake and to % sig.block == 0) d.awake = d.synth.active();
            const old: f32 = @bitCast(c.level.load(.monotonic));
            c.level.store(@bitCast(@max(peak, old * @exp(-@as(f32, @floatFromInt(to - from)) / (0.15 * m.rate)))), .monotonic);
        }
    }
};
/// The keys of General MIDI that lie outside the rack go to a pad like them.
pub fn padOf(key: u7) usize {
    return switch (key) {
        first_key...first_key + pads - 1 => key - first_key,
        35 => 0, // the other kick
        52, 55, 57 => 49 - first_key, // cymbals
        53, 59 => 51 - first_key, // rides
        54, 69, 70, 82 => 44 - first_key, // shakers
        60, 62, 63, 65 => 50 - first_key, // high drums
        61, 64, 66 => 45 - first_key, // low drums
        else => 37 - first_key, // sticks, bells and blocks
    };
}
