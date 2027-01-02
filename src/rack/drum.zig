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

/// Show the selected instrument on each pad. The device header keeps the
/// full engine name even when several pads use variants of the same engine.
pub fn padVariant(m: *const Module, compact: bool) ?[]const u8 {
    switch (m.kind) {
        .pulse_toms => return ([_][]const u8{ "Low tom", "Mid tom", "High tom" })[@intCast(m.nearest(0))],
        .pulse_hat => {
            const n: usize = @intCast(m.nearest(0));
            return if (compact) ([_][]const u8{ "Cl hat", "Open hat", "Ped hat" })[n] else ([_][]const u8{ "Closed hat", "Open hat", "Pedal hat" })[n];
        },
        .pulse_clap, .pulse_cymbal, .pulse_lab => return m.about.params[0].labels.?[@intCast(m.nearest(0))],
        .relay_skin, .relay_clap, .relay_metal => {
            const choice: usize = @intCast(m.nearest(0));
            if (m.kind == .relay_metal and choice < 2) return if (choice == 0)
                (if (compact) "Cl hat" else "Closed hat")
            else
                "Open hat";
            if (compact and m.kind == .relay_skin) {
                const names = [_][]const u8{ "Lo tom", "Mid tom", "Hi tom", "Lo conga", "Md conga", "Hi conga", "Rim", "Clave" };
                return names[choice];
            }
            return m.about.params[0].labels.?[choice];
        },
        else => return null,
    }
}

/// Short, distinguishable performance names. A kit often has several copies
/// of a single voice with different pitches, shells or decay times.
pub fn padTitle(m: *const Module, buf: *[48]u8) []const u8 {
    if (padVariant(m, false)) |sound| return sound;
    const title = m.title();
    switch (m.kind) {
        .wolf16 => {
            const source = m.nearest(0);
            if (source == @backingInt(drums.Wolf16.Source.own)) {
                if (m.state.drum.synth.wolf16.latest) |own| return own.name();
            }
            return m.about.params[0].labels.?[@intCast(source)];
        },
        .drumskin => {
            const shell = m.nearest(0);
            const name = m.about.params[0].labels.?[@intCast(shell)];
            const pitch = m.nearest(1);
            if (shell == @backingInt(drums.Drumskin.Shell.bass))
                return std.fmt.bufPrint(buf, "Bass {d:.1} Hz", .{@as(f32, @floatFromInt(pitch)) / 2}) catch name;
            return std.fmt.bufPrint(buf, "{s} {d} Hz", .{ name, pitch }) catch name;
        },
        .dust_hat => return std.fmt.bufPrint(buf, "{s} {d} ms", .{ title, m.nearest(1) }) catch title,
        .pulsar_kick, .pulsar_snare => return std.fmt.bufPrint(buf, "{s} {s}{d}", .{ title, m.about.params[0].labels.?[@intCast(m.nearest(0))], m.nearest(1) }) catch title,
        else => return title,
    }
}

/// Eight banks of a 4x4 pad controller. Each pad owns an independent module.
pub const bank = 16;
pub const pads = 8 * bank;
pub const banks = pads / bank;
pub const first_key = 36;
/// Keep every original mixer index in place. New banks repeat the entire
/// control layout, so a control ID always identifies one pad in one bank.
pub const level = 0;
pub const side = bank;
pub const choke = 2 * bank;
pub const mute = 3 * bank;
pub const solo = 4 * bank;
pub const attack = 5 * bank;
pub const sustain = 6 * bank;
pub const controls = [_]usize{ level, side, choke, mute, solo, attack, sustain };
const stride = controls.len * bank;
pub const slots = 3;
pub const fx_names = [_][]const u8{ "Off", "Drive", "Fold", "Crush", "Low pass", "High pass", "Band pass", "Punch", "Squash", "Ring" };
pub fn insert(pad: usize, slot: usize) usize {
    return legacy + 1 + (pad * slots + slot) * 2;
}
pub const legacy = controls.len * pads;
pub const outputs = [_][]const u8{ "Main", "A", "B", "C", "D" };
/// The front panel retains the five bus jacks. A dedicated stereo
/// output per pad is addressed by graph cables in the per-pad editor.
pub const jacks = blk: {
    @setEvalBranchQuota(100000);
    var ports: [outputs.len + pads]Module.Port = undefined;
    for (outputs, 0..) |name, i| ports[i] = .{ .name = if (i == 0) "Out" else name, .type = .audio };
    for (0..pads) |i| ports[tap(i)] = .{ .name = std.fmt.comptimePrint("Pad {d}", .{i + 1}), .type = .audio };
    break :blk ports;
};

pub fn tap(pad: usize) u8 {
    return @intCast(outputs.len + pad);
}
const buses = legacy + 1 + pads * slots * 2;
pub fn bus(pad: usize) usize {
    return buses + pad;
}
pub fn control(base: usize, pad: usize) usize {
    return pad / bank * stride + base + pad % bank;
}
pub fn padAt(index: usize) usize {
    if (index >= buses) return index - buses;
    if (index > legacy) return (index - legacy - 1) / (2 * slots);
    return index / stride * bank + index % bank;
}
pub fn controlAt(index: usize) usize {
    return index % stride / bank * bank;
}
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
/// Octaves that the last key and the cable have moved it by, for those that listen.
key: f32 = 0,
moved: f32 = 0,
/// Frames since it was last loud enough to hear. A few of the synths keep up a
/// faint hiss and never report that they are done.
faint: f32 = 0,

/// The settings of a synth, then how it takes notes.
pub fn params(comptime kind: drums.Kind) []const Param {
    const settings = drums.controls(kind);
    const play: []const Param = switch (kind) {
        .monster_hat => &.{.{ .name = "PLAY", .max = 2, .initial = 0, .labels = &.{ "By key", "Closed", "Open" } }},
        .butterfly_snare => &.{.{ .name = "PLAY", .max = 1, .initial = 0, .labels = &.{ "By key", "Voice" } }},
        .wolf16 => &.{ .{ .name = "PITCH", .max = 1, .initial = 0, .labels = &.{ "By key", "Fixed" } }, .{ .name = "VOICES", .min = 1, .max = drums.Wolf16.polyphony, .initial = drums.Wolf16.polyphony } },
        else => if (drums.Synth.follows(kind)) &.{.{ .name = "KEYS", .max = 1, .initial = 0, .labels = &.{ "Fixed", "Follow" } }} else &.{},
    };
    comptime var list: [settings.len]Param = undefined;
    inline for (settings, 0..) |c, i| list[i] = .{ .name = c.name, .min = c.min, .max = if (c.labels) |l| l.len - 1 else c.max, .initial = c.initial, .labels = c.labels, .log = c.log, .hidden = c.hidden, .digits = c.digits };
    const done = list ++ play[0..play.len].* ++ [_]Param{.{ .name = "KEY", .max = 127, .initial = 0 }};
    comptime std.debug.assert(done.len <= longest);
    return &done;
}
/// How many of them count on a pad. The pad decides about the key, and a sampler
/// has one voice there, at the pitch of its sound.
pub fn onPad(kind: drums.Kind, count: usize) usize {
    return if (kind == .wolf16 or drums.Synth.follows(kind)) drums.controls(kind).len else count - 1;
}
pub const rack_params = blk: {
    @setEvalBranchQuota(2000000);
    var a: [buses + pads]Param = undefined;
    for (0..pads) |i| {
        const suffix = std.fmt.comptimePrint(" {d}", .{i + 1});
        a[bus(i)] = .{ .name = "BUS" ++ suffix, .max = outputs.len - 1, .initial = 0, .labels = &outputs };
        a[control(level, i)] = .{ .name = "LEVEL" ++ suffix, .max = 125, .initial = 100 };
        a[control(side, i)] = .{ .name = "PAN" ++ suffix, .min = -100, .max = 100, .initial = 0 };
        a[control(choke, i)] = .{ .name = "CHOKE" ++ suffix, .max = groups, .initial = 0, .labels = &.{ "Off", "1", "2", "3", "4" } };
        a[control(mute, i)] = .{ .name = "MUTE" ++ suffix, .max = 1, .initial = 0, .labels = &.{ "Off", "On" } };
        a[control(solo, i)] = .{ .name = "SOLO" ++ suffix, .max = 1, .initial = 0, .labels = &.{ "Off", "On" } };
        a[control(attack, i)] = .{ .name = "ATTACK" ++ suffix, .min = -100, .max = 100, .initial = 0 };
        a[control(sustain, i)] = .{ .name = "SUSTAIN" ++ suffix, .min = -100, .max = 100, .initial = 0 };
    }
    for (0..pads) |i| for (0..slots) |slot| {
        const index = insert(i, slot);
        const suffix = std.fmt.comptimePrint(" {d}.{d}", .{ i + 1, slot + 1 });
        a[index] = .{ .name = "INSERT" ++ suffix, .labels = &fx_names, .max = fx_names.len - 1, .initial = 0 };
        a[index + 1] = .{ .name = "AMOUNT" ++ suffix, .initial = 50 };
    };
    // Written even at zero. Only old files lacking this setting fold GM
    // cymbals and percussion back into the first sixteen keys.
    a[legacy] = .{ .name = "GM LEGACY", .max = 1, .initial = 0, .hidden = true, .fixed = true };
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
/// For a synth that has a pitch.
fn move(d: *Drum, octaves: f32) void {
    if (octaves == d.moved) return;
    d.moved = octaves;
    d.synth.tune(octaves);
}
fn hit(d: *Drum, m: *const Module, velocity: f32, key: i32, cue: drums.Cue) void {
    d.wake();
    const play = d.values[m.params.len - 2];
    // A pad has a pitch of its own, whatever it played before it came there.
    if (m.parent != 0) d.move(@as(f32, @floatFromInt(cue.semitones)) / 12);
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
    if (d.synth != .wolf16) {
        const follow = drums.Synth.follows(d.synth) and d.values[m.params.len - 2] == 1 and d.values[m.params.len - 1] == 0;
        d.key = if (follow) @as(f32, @floatFromInt(hand.shift)) / 12 else 0;
        return d.hit(m, velocity, key, cue);
    }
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
    // Both can contain intentional silence between events. Their own clocks end playback.
    if (d.faint > patience and d.synth != .wolf16 and d.synth != .prism_16) d.awake = false;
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
    const tuned = m.about.in.len > 3;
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
            .rise => {
                const strong = if (in.count[2] > 0) std.math.clamp(in.cvAt(2, 0, i), 0, 1) else if (drums.Synth.follows(d.synth)) @min(1, in.cvAt(1, 0, i)) else 1;
                // A hit without any strength is none. Some drums would ring on, some
                // would stop with a click, and one would play it softly.
                if (strong > 0) d.press(m, strong, if (key > 0) key else first_key, .gate, .{});
            },
            .fall => d.lift(.gate),
            .none => {},
        }
        if (tuned) {
            const cable = if (in.count[3] == 0) 0 else in.cvAt(3, 0, i);
            d.move(d.key + if (std.math.isFinite(cable)) std.math.clamp(cable, -6, 6) else 0);
        }
        // A hit may have brought in another model, which is louder or less so.
        m.out[0].audio.data[0][i] = if (d.awake) d.next(drums.trim(d.synth), 0.5 * m.rate) else both(0);
    }
    if (d.awake and (from == 0 or to == sig.block)) d.awake = d.synth.active();
}

/// Poles are common to all pads, computed once for the actual sample rate.
const Timing = struct {
    choke_fall: f32,
    fast: f32,
    rise: f32,
    release: f32,
    smooth: f32,

    fn at(rate: f32) Timing {
        return .{
            .choke_fall = @exp(-1 / (0.0015 * rate)),
            .fast = @exp(-1 / (0.008 * rate)),
            .rise = 1 - @exp(-1 / (0.020 * rate)),
            .release = 1 - @exp(-1 / (0.080 * rate)),
            .smooth = 1 - @exp(-1 / (0.0004 * rate)),
        };
    }
};

/// A stereo-linked, level-independent detector. The peak outruns the slower
/// body envelope on a strike. Their relative separation crossfades between
/// two gains. Both knobs have a two-octave gain range each side of unity.
/// Keep the detector with the voice so a pad swap preserves a ringing tail.
const Shaper = struct {
    fast: f32 = 0,
    body: f32 = 0,
    gain: f32 = 1,
    impact: f32 = 1,
    tail: f32 = 1,

    fn configure(sh: *Shaper, a: f32, b: f32, waking: bool) bool {
        if (waking) sh.* = .{};
        if (a == 0 and b == 0 and @abs(sh.gain - 1) < 0.00001) {
            sh.* = .{};
            return false;
        }
        sh.impact = @exp2(a * 0.02);
        sh.tail = @exp2(b * 0.02);
        if (waking) sh.gain = sh.impact;
        return true;
    }
    fn next(sh: *Shaper, input: Pair, time: *const Timing) Pair {
        sh.fast = @max(@reduce(.Max, @abs(input)), sh.fast * time.fast);
        sh.body += (sh.fast - sh.body) * (if (sh.fast > sh.body) time.rise else time.release);
        const edge = @max(0, sh.fast - sh.body) / @max(sh.fast, 1e-16);
        const target = sh.tail + (sh.impact - sh.tail) * edge * edge;
        sh.gain += (target - sh.gain) * time.smooth;
        return input * both(sh.gain);
    }
};
// Fixed state per pad and insert. Process before the pad fader and meter.
// Shape controls move continuously. A slot change clears only its own state.
const Insert = struct {
    kind: i32 = 0,
    amount: f32 = 0,
    goal: f32 = 0,
    z1: Pair = @splat(0),
    z2: Pair = @splat(0),
    envelope: f32 = 0,
    phase: f32 = 0,

    fn prepare(f: *Insert, m: *const Module, index: usize) void {
        const kind = m.nearest(index);
        const amt = m.heard(index + 1) * 0.01;
        if (f.kind != kind) f.* = .{ .kind = kind, .amount = amt };
        f.goal = amt;
    }

    fn process(f: *Insert, x: Pair, rate: f32, time: *const Timing) Pair {
        if (f.kind == 0) return x;
        f.amount += time.smooth * (f.goal - f.amount);
        const a = f.amount;
        switch (f.kind) {
            1 => {
                const u = x * both(1 + 11 * a);
                return u / (both(1) + @abs(u)) * both(1 - 0.33 * a);
            },
            2 => return @sin(x * both(1 + 9 * a)) * both(1 - 0.36 * a),
            3 => {
                f.phase -= 1;
                if (f.phase <= 0) {
                    const n = @exp2(14 - 11 * a);
                    f.z1 = @round(x * both(n)) / both(n);
                    f.phase += @max(1, rate * a * a / 4200);
                }
                return f.z1;
            },
            4, 5, 6 => {
                const hz = @min(0.44 * rate, 45 * @exp2(8.45 * a));
                const g = @tan(std.math.pi * hz / rate);
                const band = (f.z1 + both(g) * (x - f.z2)) / both(1 + g * (g + 1.25));
                const low = f.z2 + both(g) * band;
                f.z1 = both(2) * band - f.z1;
                f.z2 = both(2) * low - f.z2;
                return if (f.kind == 4) low else if (f.kind == 5) x - low - both(1.25) * band else band * both(1.25);
            },
            7, 8 => {
                const peak = @reduce(.Max, @abs(x));
                f.envelope += (peak - f.envelope) * (if (peak > f.envelope) time.rise else time.release);
                if (f.kind == 7) return x * both(1 + 3 * a * @max(0, peak - f.envelope) / @max(peak, 1e-8));
                return x * both((1 + a) / (1 + 5 * a * f.envelope));
            },
            9 => {
                f.phase += (24 + a * a * 1550) / rate;
                f.phase -= @floor(f.phase);
                return x * both(@cos(std.math.tau * f.phase));
            },
            else => return x,
        }
    }
};
// One word per strike. Signed semitones, filter closure and four independent sends.
pub const Locks = packed struct(u32) {
    pitch: i5 = 0,
    filter: u7 = 0,
    a: u5 = 0,
    b: u5 = 0,
    c: u5 = 0,
    d: u5 = 0,
};
const Pad = struct {
    low: Pair = both(0),
    alpha: f32 = 1,
    sends: [4]f32 = @splat(0),
    chain: [slots]Insert = @splat(.{}),
    shaper: Shaper = .{},
    gain: [2]Module.Glide = @splat(.{}),
    /// A choke, a mute or a solo on another pad fades the current strike to rest.
    fade: f32 = 1,
    choked: bool = false,

    fn strike(p: *Pad, word: u32, rate: f32) i8 {
        const l: Locks = @bitCast(word);
        p.alpha = if (l.filter == 0) 1 else 1 - @exp(-std.math.tau * 20000 * @exp2(-@as(f32, @floatFromInt(l.filter)) / 14) / rate);
        for (&p.sends, [_]u5{ l.a, l.b, l.c, l.d }) |*amt, q| amt.* = @as(f32, @floatFromInt(q)) / 31;
        return l.pitch;
    }

    /// Adds a pad to `out` and returns its peak.
    fn sound(p: *Pad, m: *const Module, d: *Drum, i: usize, out: []Pair, start: usize, fed: u8, port: usize, time: *const Timing, shaping: bool) f32 {
        if (!d.awake or out.len == 0) return 0;
        var peak: f32 = 0;
        const loud = m.heard(control(level, i)) * 0.01;
        const trim = drums.trim(d.synth);
        const pan = m.heard(control(side, i)) * 0.01;
        const left = loud * @min(1, 1 - pan);
        const right = loud * @min(1, 1 + pan);
        for (out, start..) |*x, index| {
            if (!d.awake) break;
            if (p.choked) {
                p.fade *= time.choke_fall;
                if (p.fade < 0.001) {
                    p.choked = false;
                    d.stop();
                    break;
                }
            }
            const gain = Pair{ p.gain[0].next(left, m.rate), p.gain[1].next(right, m.rate) };
            // One mono excitation per synth pad. Stereo samples and the
            // stereo insert chain retain their channels before the pan stage.
            const frame = d.next(trim, 0.5 * m.rate);
            const dry = if (d.synth == .wolf16) frame else both(0.5 * (frame[0] + frame[1]));
            var wet = if (shaping) p.shaper.next(dry, time) else dry;
            for (&p.chain) |*fx| wet = fx.process(wet, m.rate, time);
            if (p.alpha == 1) p.low = wet else p.low += (wet - p.low) * both(p.alpha);
            const y = p.low * gain * both(p.fade);
            for (p.sends, 1..) |amt, b| if (amt > 0 and port != b and fed & (@as(u8, 1) << @intCast(b)) != 0) {
                m.out[b].audio.data[0][index] += y * both(amt);
            };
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
    clicks: u128 = 0,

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

fn padBit(i: usize) u128 {
    return @as(u128, 1) << @intCast(i);
}

/// Standalone voices use the first word. A rack has a second word for its upper banks.
pub fn audition(m: *Module, pad: usize) void {
    if (pad >= pads or (pad >= 64 and m.kind != .drums)) return;
    const word = if (pad < 64) &m.poked else &m.state.drums.high_hits;
    _ = word.fetchOr(@as(u64, 1) << @intCast(pad % 64), .monotonic);
}

pub const Kit = struct {
    /// Output connections from the active audio plan. Unpatched buses
    /// return to Main, including in a stereo-only host.
    fed: u8 = 0,
    /// Audio thread only. The immutable plan owns the active tap mask.
    taps: u128 = 0,
    high_hits: @import("wide").Value(u64) = .init(0),
    /// Main thread only. A draft edit may already have moved a voice while
    /// the audio thread is still running the previous plan's pad map.
    assigned: u128 = 0,
    /// Main-thread recall for the last bypassed effect on each pad.
    fx_memory: [pads][slots]u8 = @splat(@splat(1)),
    route: [pads]usize = undefined,
    allowed: u128 = 0,
    aliases: u128 = 0,
    rate: f32 = 0,
    time: Timing = undefined,
    routes: [pads + groups]Route = @splat(.{}),
    next: [Inputs.max_notes][(sig.Notes{}).items.len]Route.Ref = undefined,

    pub fn markPad(k: *Kit, pad: u8, present: bool) void {
        if (present) k.assigned |= padBit(pad) else k.assigned &= ~padBit(pad);
    }

    fn prepare(k: *Kit, m: *const Module, populated: u128) void {
        // Only populated pads can solo. Solos add together, and mute always wins.
        var solos: u128 = 0;
        k.allowed = 0;
        var occupied = populated;
        while (occupied != 0) : (occupied &= occupied - 1) {
            const i = @ctz(occupied);
            if (m.nearest(control(solo, i)) != 0) solos |= padBit(i);
            if (m.nearest(control(mute, i)) == 0) k.allowed |= padBit(i);
            const group: usize = @intCast(m.nearest(control(choke, i)));
            k.route[i] = if (group == 0) i else pads + group - 1;
            k.routes[k.route[i]].frames = 0;
            k.routes[k.route[i]].clicks = 0;
        }
        if (solos != 0) k.allowed &= solos;
    }

    fn collect(k: *Kit, in: *const Inputs, poked: u128, from: usize, to: usize) u128 {
        var strikes: u128 = poked & k.allowed;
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
                const i = routedPad(n.pitch, k.aliases);
                // Suppressed strikes cannot choke a playing pad. Keep releases.
                if (in.pads[i] == null or (n.on and k.allowed & padBit(i) == 0)) continue;
                if (n.on) strikes |= padBit(i);
                k.next[cable][item] = k.routes[k.route[i]].push(n.frame, .{ .cable = @intCast(cable), .item = @intCast(item) });
            }
        }
        return strikes;
    }

    fn renderPad(k: *const Kit, m: *Module, in: *const Inputs, i: usize, from: usize, to: usize) f32 {
        const c = in.pads[i].?;
        const d = c.state.drum;
        // Held voices refresh at block start. A resting pad only needs
        // its knobs once, even when a roll wakes it many times.
        if (!d.awake) d.refresh(c);
        const p = &d.mix;
        for (&p.chain, 0..) |*fx, slot| fx.prepare(m, insert(i, slot));
        const shaping = p.shaper.configure(m.heard(control(attack, i)), m.heard(control(sustain, i)), !d.awake);
        const selected: u3 = @intCast(m.nearest(bus(i)));
        const port = if (k.taps & padBit(i) != 0) tap(i) else if (k.fed & (@as(u8, 1) << selected) != 0) selected else 0;
        const out = m.out[port].audio.data[0][0..];
        var peak: f32 = 0;
        if (k.allowed & padBit(i) == 0) p.choked = true;
        const r = &k.routes[k.route[i]];
        // Mouse strikes precede notes on the first frame, in pad order.
        if (r.clicks & padBit(i) != 0) {
            p.fade = 1;
            _ = p.strike(0, m.rate);
            d.hit(c, click, keyOf(i), .{ .once = true });
        }
        if (r.clicks != 0) p.choked = std.math.log2_int(u128, r.clicks) != i;
        var at = from;
        var frames = r.frames;
        while (frames != 0) : (frames &= frames - 1) {
            const frame = @ctz(frames);
            peak = @max(peak, p.sound(m, d, i, out[at..frame], at, k.fed, port, &k.time, shaping));
            at = frame;
            var ref = r.first[frame];
            while (ref.cable != Inputs.max_notes) : (ref = k.next[ref.cable][ref.item]) {
                const n = in.notes[ref.cable].items[ref.item];
                if (routedPad(n.pitch, k.aliases) != i) {
                    if (n.on) p.choked = true;
                } else if (n.on) {
                    p.choked = false;
                    p.fade = 1;
                    var cue = cueOf(n);
                    cue.semitones = p.strike(n.locks, m.rate);
                    d.hit(c, strength(n), n.pitch, cue);
                } else d.synth.release();
            }
        }
        peak = @max(peak, p.sound(m, d, i, out[at..to], at, k.fed, port, &k.time, shaping));
        // A callback can end before frame 64, especially at low latency.
        if (d.awake and (from == 0 or to == sig.block)) d.awake = d.synth.active();
        return peak;
    }

    pub fn process(k: *Kit, m: *Module, in: *const Inputs, from: usize, to: usize) void {
        for (m.out[0..outputs.len]) |*out| @memset(out.audio.data[0][from..to], both(0));
        var live = k.taps;
        while (live != 0) : (live &= live - 1)
            @memset(m.out[tap(@ctz(live))].audio.data[0][from..to], both(0));
        const poked: u128 = if (from == 0) @as(u128, m.poked.swap(0, .monotonic)) | (@as(u128, k.high_hits.swap(0, .monotonic)) << 64) else 0;
        var populated: u128 = 0;
        var awake: u128 = 0;
        var metering: u128 = 0;
        for (in.pads, 0..) |child, i| {
            const c = child orelse continue;
            populated |= padBit(i);
            const d = c.state.drum;
            if (d.awake) {
                awake |= padBit(i);
                if (from == 0) d.refresh(c);
            }
            if (from == 0 and in.rewired) d.synth.release();
            if (c.level.load(.monotonic) != 0) metering |= padBit(i);
        }
        // Occupied slots take priority even when muted or excluded by solo.
        k.aliases = if (m.get(legacy) != 0) ~populated else 0;
        const cables = in.notes[0..in.note_count];
        for (cables) |list| for (list.moves()) |*t| if (t.frame >= from and t.frame < to and t.number == midi.pressure and t.lane == Track.drum_lane and t.member.id == 0) {
            for (in.pads, 0..) |child, i| if (child) |c| if (t.pitch == null or routedPad(t.pitch.?, k.aliases) == i) {
                if (c.state.drum.synth == .wolf16) c.state.drum.synth.wolf16.hold(null, t.value);
            };
        };
        const incoming = for (cables) |list| {
            if (list.count > 0) break true;
        } else false;
        if (awake == 0 and metering == 0 and poked == 0 and !incoming) return;

        var strikes: u128 = 0;
        if (awake != 0 or poked != 0 or incoming) {
            if (k.rate != m.rate) {
                k.time = .at(m.rate);
                k.rate = m.rate;
            }
            k.prepare(m, populated);
            strikes = k.collect(in, poked, from, to);
        }
        const decay = @exp(-@as(f32, @floatFromInt(to - from)) / (0.15 * m.rate));
        var work = awake | strikes | metering;
        while (work != 0) : (work &= work - 1) {
            const i = @ctz(work);
            const c = in.pads[i].?;
            const peak = if ((awake | strikes) & padBit(i) != 0) k.renderPad(m, in, i, from, to) else 0;
            const old: f32 = @bitCast(c.level.load(.monotonic));
            const meter = @max(peak, old * decay);
            c.level.store(@bitCast(if (meter < 0.000001) @as(f32, 0) else meter), .monotonic);
        }
    }
};
/// Keep slots 1–48 at notes 36–83. Extend upward, wrapping after note 127.
pub fn keyOf(pad: usize) u7 {
    return @truncate(pad + first_key);
}
pub fn padOf(key: u7) usize {
    return key -% @as(u7, first_key);
}
/// Legacy GM projects used pitches above the first bank as aliases for
/// cymbals, toms and percussion. Each new pad overrides only its own alias.
pub fn padFor(rack: *const Module, key: u7) usize {
    return routedPad(key, if (rack.get(legacy) != 0) ~rack.state.drums.assigned else 0);
}
fn routedPad(key: u7, aliases: u128) usize {
    const direct = padOf(key);
    if (direct < bank or aliases & padBit(direct) == 0) return direct;
    return switch (key) {
        35 => 0,
        52, 55, 57 => 49 - first_key,
        53, 59 => 51 - first_key,
        54, 69, 70, 82 => 44 - first_key,
        60, 62, 63, 65 => 50 - first_key,
        61, 64, 66 => 45 - first_key,
        else => 37 - first_key,
    };
}

test {
    _ = @import("drum_tests.zig");
}
