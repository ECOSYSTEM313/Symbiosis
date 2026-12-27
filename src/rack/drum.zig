//! The drum synths as modules: on their own, or on the pads of a drum rack.
const std = @import("std");
const drums = @import("drums");
const midi = @import("midi");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Track = @import("track.zig");
const Pair = sig.Pair;
const both = sig.both;
const Drum = @This();
const Param = Module.Param;
const Inputs = Module.Inputs;

/// A drum rack answers to 16 keys in a row.
pub const pads = 16;
pub const first_key = 36;
/// Each control occupies one bank of pads. Existing projects address them by index.
pub const level = 0;
pub const side = pads;
pub const choke = 2 * pads;
pub const mute = 3 * pads;
pub const solo = 4 * pads;
const groups = 4;
const longest = 32;

synth: drums.Synth,
/// Follow the voice when two pads exchange places during a fade.
mix: Pad = .{},
/// The settings that the synth has.
values: [longest]i32 = undefined,
/// Something still sounds.
awake: bool = false,
/// How hard all keys are held together, for a sampler, and which keys the notes of an
/// MPE keyboard have.
weight: f32 = 0,
members: [8]struct { id: u21 = 0, code: u16 = 0 } = @splat(.{}),
oldest: u3 = 0,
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
    var a: [5 * pads]Param = undefined;
    for (0..pads) |i| {
        const suffix = std.fmt.comptimePrint(" {d}", .{i + 1});
        a[level + i] = .{ .name = "LEVEL" ++ suffix, .max = 125, .initial = 100 };
        a[side + i] = .{ .name = "PAN" ++ suffix, .min = -100, .max = 100, .initial = 0 };
        a[choke + i] = .{ .name = "CHOKE" ++ suffix, .max = groups, .initial = 0, .labels = &.{ "Off", "1", "2", "3", "4" } };
        a[mute + i] = .{ .name = "MUTE" ++ suffix, .max = 1, .initial = 0, .labels = &.{ "Off", "On" } };
        a[solo + i] = .{ .name = "SOLO" ++ suffix, .max = 1, .initial = 0, .labels = &.{ "Off", "On" } };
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
fn wake(d: *Drum) void {
    d.awake = true;
    d.faint = 0;
}
fn hit(d: *Drum, m: *const Module, velocity: f32, key: i32, cue: drums.Cue) void {
    d.wake();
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
    d.refresh(m);
    if (d.synth != .wolf16) return d.hit(m, velocity, key, cue);
    d.wake();
    const fixed, const count, const only = d.values[m.params.len - 3 ..][0..3].*;
    d.synth.wolf16.pressAs(hand.code, if (fixed != 0 or only > 0) 0 else @floatFromInt(hand.shift), velocity, @intCast(count), cue);
    d.synth.wolf16.hold(hand.code, d.weight);
}
/// What a sampler does with a wheel or a finger that presses. The other synths are drums.
fn turn(d: *Drum, t: *const sig.Turn) void {
    const w = if (d.synth == .wolf16) d.synth.wolf16 else return;
    if (t.member.id != 0) {
        const code = for (d.members) |x| {
            if (x.id == t.member.id) break x.code;
        } else return;
        switch (t.number) {
            midi.bend => w.lean(code, t.value * @as(f32, @floatFromInt(t.member.range))),
            midi.pressure => w.hold(code, t.value),
            else => {},
        }
        return;
    }
    switch (t.number) {
        midi.bend => d.bend(t.value),
        midi.pressure => if (t.pitch) |key| w.hold(@as(u16, t.lane) << 7 | key, t.value) else {
            d.weight = t.value;
            w.hold(null, t.value);
        },
        else => {},
    }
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
            d.weight = 0;
        }
        if (m.poked.swap(0, .monotonic) != 0) d.press(m, click, if (key > 0) key else first_key, .mouse, .{ .once = true });
    }
    for (from..to) |i| {
        for (in.notes[0..in.note_count]) |list| for (list.moves()) |*t| if (t.frame == i) d.turn(t);
        for (in.notes[0..in.note_count]) |list| for (list.slice()) |n| {
            if (n.frame != i or key > 0 and n.pitch != key) continue;
            if (n.on) {
                if (n.member.id != 0) {
                    d.members[d.oldest] = .{ .id = n.member.id, .code = Hand.of(n).code };
                    d.oldest +%= 1;
                }
                d.press(m, strength(n), n.pitch, .of(n), cueOf(n));
            } else d.lift(.of(n));
        };
        switch (m.gate(in, 1, 0, i)) {
            .rise => d.press(m, if (in.count[2] == 0) 1 else std.math.clamp(in.get(2, 0, i)[0], 0, 1), if (key > 0) key else first_key, .gate, .{}),
            .fall => d.lift(.gate),
            .none => {},
        }
        // A hit may have brought in another model, which is louder or less so.
        m.out[0].audio.data[0][i] = if (d.awake) d.next(drums.trim(d.synth), 0.5 * m.rate) else both(0);
    }
    if (d.awake and (from == 0 or to == sig.block)) d.awake = d.synth.active();
}

const Pad = struct {
    gain: [2]Module.Glide = @splat(.{}),
    /// A choke, a mute or a solo on another pad fades the current strike to rest.
    fade: f32 = 1,
    choked: bool = false,

    /// Adds a pad to `out` and returns its peak.
    fn sound(p: *Pad, m: *const Module, d: *Drum, i: usize, out: []Pair, fall: f32) f32 {
        if (!d.awake or out.len == 0) return 0;
        var peak: f32 = 0;
        const loud = m.heard(level + i) * 0.01;
        const trim = drums.trim(d.synth);
        const pan = m.heard(side + i) * 0.01;
        const left = loud * @min(1, 1 - pan);
        const right = loud * @min(1, 1 + pan);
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
            const gain = Pair{ p.gain[0].next(left, m.rate), p.gain[1].next(right, m.rate) };
            const y = d.next(trim, 0.5 * m.rate) * gain * both(p.fade);
            x.* += y;
            peak = @max(peak, @reduce(.Max, @abs(y)));
        }
        return peak;
    }
};
/// Notes for one pad, or one shared choke group. Each occupied frame heads
/// a list of references into the original cables. Prepending in reverse cable
/// and note order keeps ties stable, without sorting or dropping dense rolls.
const Route = struct {
    frames: u64 = 0,
    first: [sig.block]Ref = undefined,
    clicks: u16 = 0,

    const Ref = struct {
        cable: u8,
        item: u8,
        const end = Ref{ .cable = Inputs.max_notes, .item = 0 };
    };
    fn push(r: *Route, frame: u16, ref: Ref) Ref {
        const bit = @as(u64, 1) << @intCast(frame);
        const tail = if (r.frames & bit != 0) r.first[frame] else Ref.end;
        r.first[frame] = ref;
        r.frames |= bit;
        return tail;
    }
};

fn padBit(i: usize) u16 {
    return @as(u16, 1) << @intCast(i);
}

/// The pads of a rack, as far as sound is concerned. Their synths are modules.
pub const Kit = struct {
    route: [pads]usize = undefined,
    allowed: u16 = 0,
    routes: [pads + groups]Route = @splat(.{}),
    next: [Inputs.max_notes][(sig.Notes{}).items.len]Route.Ref = undefined,

    fn prepare(k: *Kit, m: *const Module, in: *const Inputs) void {
        // Only populated pads can solo. Solos add together, and mute always wins.
        var solos: u16 = 0;
        k.allowed = 0;
        for (in.pads, 0..) |child, i| {
            if (child == null) continue;
            if (m.nearest(solo + i) != 0) solos |= padBit(i);
            if (m.nearest(mute + i) == 0) k.allowed |= padBit(i);
            const group: usize = @intCast(m.nearest(choke + i));
            k.route[i] = if (group == 0) i else pads + group - 1;
            k.routes[k.route[i]].frames = 0;
            k.routes[k.route[i]].clicks = 0;
        }
        if (solos != 0) k.allowed &= solos;
    }

    fn collect(k: *Kit, in: *const Inputs, poked: u16, from: usize, to: usize) u16 {
        var strikes: u16 = poked & k.allowed;
        var clicks = strikes;
        while (clicks != 0) : (clicks &= clicks - 1) {
            const i = @ctz(clicks);
            k.routes[k.route[i]].clicks |= padBit(i);
        }
        const cables = in.notes[0..in.note_count];
        var cable = cables.len;
        while (cable > 0) {
            cable -= 1;
            const list = cables[cable];
            var item = list.count;
            while (item > 0) {
                item -= 1;
                const n = list.items[item];
                if (!n.drum or n.frame < from or n.frame >= to) continue;
                const i = padOf(n.pitch);
                // Suppressed strikes cannot choke a playing pad. Keep releases.
                if (in.pads[i] == null or (n.on and k.allowed & padBit(i) == 0)) continue;
                if (n.on) strikes |= padBit(i);
                k.next[cable][item] = k.routes[k.route[i]].push(n.frame, .{ .cable = @intCast(cable), .item = @intCast(item) });
            }
        }
        return strikes;
    }

    fn renderPad(k: *const Kit, m: *Module, in: *const Inputs, i: usize, from: usize, to: usize, fall: f32) f32 {
        const c = in.pads[i].?;
        const d = c.state.drum;
        // Held voices refresh at block start. A resting pad only needs
        // its knobs once, even when a roll wakes it many times.
        if (!d.awake) d.refresh(c);
        const p = &d.mix;
        const out = m.out[0].audio.data[0][0..];
        var peak: f32 = 0;
        if (k.allowed & padBit(i) == 0) p.choked = true;
        const r = &k.routes[k.route[i]];
        // Mouse strikes precede notes on the first frame, in pad order.
        if (r.clicks & padBit(i) != 0) {
            p.fade = 1;
            d.hit(c, click, @intCast(first_key + i), .{ .once = true });
        }
        if (r.clicks != 0) p.choked = std.math.log2_int(u16, r.clicks) != i;
        var at = from;
        var frames = r.frames;
        while (frames != 0) : (frames &= frames - 1) {
            const frame = @ctz(frames);
            peak = @max(peak, p.sound(m, d, i, out[at..frame], fall));
            at = frame;
            var ref = r.first[frame];
            while (ref.cable != Inputs.max_notes) : (ref = k.next[ref.cable][ref.item]) {
                const n = in.notes[ref.cable].items[ref.item];
                if (padOf(n.pitch) != i) {
                    if (n.on) p.choked = true;
                } else if (n.on) {
                    p.choked = false;
                    p.fade = 1;
                    d.hit(c, strength(n), n.pitch, cueOf(n));
                } else d.synth.release();
            }
        }
        peak = @max(peak, p.sound(m, d, i, out[at..to], fall));
        // A callback can end before frame 64, especially at low latency.
        if (d.awake and (from == 0 or to == sig.block)) d.awake = d.synth.active();
        return peak;
    }

    pub fn process(k: *Kit, m: *Module, in: *const Inputs, from: usize, to: usize) void {
        const out = m.out[0].audio.data[0][0..];
        @memset(out[from..to], both(0));
        const poked: u16 = if (from == 0) @truncate(m.poked.swap(0, .monotonic)) else 0;
        var awake: u16 = 0;
        var metering: u16 = 0;
        for (in.pads, 0..) |child, i| {
            const c = child orelse continue;
            const d = c.state.drum;
            if (d.awake) {
                awake |= padBit(i);
                if (from == 0) d.refresh(c);
            }
            if (from == 0 and in.rewired) d.synth.release();
            if (c.level.load(.monotonic) != 0) metering |= padBit(i);
        }
        const cables = in.notes[0..in.note_count];
        for (cables) |list| for (list.moves()) |*t| if (t.frame >= from and t.frame < to and t.number == midi.pressure and t.lane == Track.drum_lane and t.member.id == 0) {
            for (in.pads, 0..) |child, i| if (child) |c| if (t.pitch == null or padOf(t.pitch.?) == i) {
                if (c.state.drum.synth == .wolf16) c.state.drum.synth.wolf16.hold(null, t.value);
            };
        };
        const incoming = for (cables) |list| {
            if (list.count > 0) break true;
        } else false;
        if (awake == 0 and metering == 0 and poked == 0 and !incoming) return;

        var strikes: u16 = 0;
        if (awake != 0 or poked != 0 or incoming) {
            k.prepare(m, in);
            strikes = k.collect(in, poked, from, to);
        }
        const fall = @exp(-1 / (0.0015 * m.rate));
        const decay = @exp(-@as(f32, @floatFromInt(to - from)) / (0.15 * m.rate));
        var work = awake | strikes | metering;
        while (work != 0) : (work &= work - 1) {
            const i = @ctz(work);
            const c = in.pads[i].?;
            const peak = if ((awake | strikes) & padBit(i) != 0) k.renderPad(m, in, i, from, to, fall) else 0;
            const old: f32 = @bitCast(c.level.load(.monotonic));
            const meter = @max(peak, old * decay);
            c.level.store(@bitCast(if (meter < 0.000001) @as(f32, 0) else meter), .monotonic);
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

test {
    _ = @import("drum_tests.zig");
}
