//! Analog voice cards. The original single voice retains its own keyboard,
//! glide and trigger behavior. Multiple voices share the rack's key allocator.
const std = @import("std");
const analog = @import("analog");
const midi = @import("midi");
const synth = @import("synth");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Synth = analog.Vela08;
const Voices = @import("voices.zig");
const Param = Module.Param;
const Self = @This();

const Id = enum { rate, sync, wave, vibrato, range, tune, width, width_from, pulse, saw, sub, sub_shape, noise, cutoff, resonance, envelope, wobble, keys, cv, vca, trigger, attack, decay, sustain, release, glide, slide, volume, touch, age, bend, open, shake, press, voices };
fn choice(name: []const u8, comptime labels: []const []const u8, initial: i32) Param {
    return .{ .name = name, .max = labels.len - 1, .initial = initial, .labels = labels };
}
fn knob(name: []const u8, initial: i32) Param {
    return .{ .name = name, .initial = initial };
}
/// Tenths of a millisecond.
fn time(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial, .log = true, .digits = 1 };
}
pub const params = blk: {
    const all = std.enums.EnumArray(Id, Param).init(.{
        .rate = .{ .name = "LFO HZ", .min = 10, .max = 3000, .initial = 500, .log = true, .digits = 2 },
        .sync = choice("SYNC", &([_][]const u8{"Off"} ++ synth.lfo.division_names), 0),
        .wave = choice("LFO", &.{ "Triangle", "Square", "Random", "Noise" }, 0),
        .vibrato = knob("VCO MOD", 0),
        .range = choice("RANGE", &.{ "16'", "8'", "4'", "2'" }, 1),
        .tune = .{ .name = "TUNE", .min = -50, .max = 50, .initial = 0 },
        .width = knob("WIDTH", 0),
        .width_from = choice("PWM", &.{ "LFO", "Manual", "Env" }, 1),
        .pulse = knob("PULSE", 0),
        .saw = knob("SAW", 80),
        .sub = knob("SUB", 50),
        .sub_shape = choice("SUB TYPE", &.{ "1 oct", "2 oct", "2 oct 25%" }, 0),
        .noise = knob("NOISE", 0),
        .cutoff = .{ .name = "CUTOFF", .min = 10, .max = 20000, .initial = 220, .log = true },
        .resonance = knob("RESO", 35),
        .envelope = knob("VCF ENV", 38),
        .wobble = knob("VCF MOD", 0),
        .keys = knob("KEY", 40),
        .cv = .{ .name = "CV AMT", .min = -100, .initial = 50 },
        .vca = choice("VCA", &.{ "Env", "Gate" }, 0),
        .trigger = choice("TRIGGER", &.{ "Gate+Trig", "Gate", "LFO" }, 0),
        .attack = time("ATTACK", 15, 40000, 15),
        .decay = time("DECAY", 20, 100000, 4000),
        .sustain = knob("SUSTAIN", 30),
        .release = time("RELEASE", 20, 100000, 1500),
        .glide = .{ .name = "GLIDE MS", .max = 5000, .initial = 60 },
        .slide = choice("GLIDE", &.{ "Off", "Auto", "On" }, 0),
        .volume = knob("VOLUME", 80),
        .touch = knob("VELO", 0),
        .age = knob("AGE", 25),
        // What its lever does: sideways to pitch and filter, and pushed away.
        .bend = .{ .name = "BEND VCO", .max = 12, .initial = 2 },
        .open = knob("BEND VCF", 0),
        .shake = knob("MOD LFO", 30),
        // A key that is held down harder opens the filter, by four octaves at most.
        .press = knob("PRESS", 25),
        .voices = .{ .name = "VOICES", .min = 1, .max = sig.voices, .initial = 1, .fixed = true },
    });
    break :blk all.values;
};

const Card = struct {
    voice: Synth,
    awake: bool = false,
    since: u64 = 0,
    bend: f64 = 0,
    press: f64 = 0,
    push: f32 = 0,

    fn fresh(rate: f32, seed: u32, index: usize) Card {
        return .{ .voice = .init(rate, seed +% (0x9e3779b9 *% @as(u32, @intCast(index)))) };
    }
};

cards: [sig.voices]Card,
keys: Voices = .{},
used: usize = 1,
gain: f32 = 1,
// Short de-click ramp when the player changes voice count mid-song.
last: f32 = 0,
join: f32 = 0,
mix: f32 = 0,
started: bool = false,

/// Where the lever is, and where it is heard to be.
lever: [2]f32 = @splat(0),
bent: f64 = 0,
/// How hard each key is held, and after those how hard all of them are, and what the
/// filter has followed of that.
weights: [129]f32 = @splat(0),
pressed: f64 = 0,
pushed: bool = false,
/// A folded chord or expressive keyboard needs the winning key's own controls.
focused: bool = false,
member_pitch: f32 = 0,
timbre: f32 = 0,

pub fn init(rate: f32, seed: u32) Self {
    var cards: [sig.voices]Card = undefined;
    for (&cards, 0..) |*c, i| c.* = .fresh(rate, seed, i);
    return .{ .cards = cards };
}
fn settings(m: *const Module, tempo: f64, push: f32) Synth.Params {
    const get = struct {
        fn raw(x: *const Module, id: Id) f64 {
            const i = @backingInt(id);
            return if (params[i].log) @exp2(x.smooth[i]) else x.smooth[i];
        }
        fn part(x: *const Module, id: Id) f64 {
            return raw(x, id) * 0.01;
        }
        fn pick(x: *const Module, comptime E: type, id: Id) E {
            return @fromBackingInt(@intCast(x.nearest(@backingInt(id))));
        }
    };
    const sync = m.nearest(@backingInt(Id.sync));
    return .{
        .rate = if (sync == 0) get.raw(m, .rate) * 0.01 else tempo / 60 / synth.lfo.divisions[@intCast(sync - 1)],
        .shape = get.pick(m, Synth.Shape, .wave),
        .vibrato = @min(1, get.part(m, .vibrato) + push * get.part(m, .shake)),
        .range = @intCast(m.nearest(@backingInt(Id.range))),
        .tune = get.raw(m, .tune) / 1200,
        .width = get.part(m, .width),
        .width_from = get.pick(m, Synth.Source, .width_from),
        .pulse = get.part(m, .pulse),
        .saw = get.part(m, .saw),
        .sub = get.part(m, .sub),
        .sub_shape = get.pick(m, Synth.Sub, .sub_shape),
        .noise = get.part(m, .noise),
        .cutoff = get.raw(m, .cutoff),
        .resonance = get.part(m, .resonance),
        .envelope = get.part(m, .envelope),
        .wobble = get.part(m, .wobble),
        .keys = get.part(m, .keys),
        .gated = m.nearest(@backingInt(Id.vca)) == 1,
        .trigger = get.pick(m, Synth.Trigger, .trigger),
        .attack = get.raw(m, .attack) * 1e-4,
        .decay = get.raw(m, .decay) * 1e-4,
        .sustain = get.part(m, .sustain),
        .release = get.raw(m, .release) * 1e-4,
        .glide = get.raw(m, .glide) * 1e-3,
        .slide = get.pick(m, Synth.Slide, .slide),
        .volume = get.part(m, .volume),
        .touch = get.part(m, .touch),
        .age = get.part(m, .age),
    };
}
/// Gate+Trig plays the latest attack. Gate and LFO play the lowest key.
/// Among unisons the most recent surviving identity supplies expression.
fn winner(x: *const Self, low: bool) ?usize {
    if (x.keys.count == 0) return null;
    var k = x.keys.count - 1;
    if (low) for (x.keys.down[0..x.keys.count], 0..) |key, i| {
        if (key.id.pitch <= x.keys.down[k].id.pitch) k = i;
    };
    return k;
}

/// The circuit remembers pitches only. When two members play the same
/// pitch, removing one restores the surviving key's place and velocity
/// without retriggering the envelope, resetting the LFO or restarting glide.
fn restoreOrder(x: *const Self, voice: *Synth) void {
    const env = voice.envelope;
    const lfo = voice.lfo;
    const volts = voice.volts;
    voice.clear();
    for (x.keys.down[0..x.keys.count]) |key| voice.on(key.id.pitch, key.velocity);
    voice.envelope = env;
    voice.lfo = lfo;
    if (voice.p.slide != .off) voice.volts = volts;
}

fn mono(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize, restore: bool) void {
    const voice = &x.cards[0].voice;
    if (from == 0) {
        if (in.rewired) {
            voice.clear();
            x.pushed = x.lever[1] != 0;
            x.lever = @splat(0);
            x.weights = @splat(0);
            x.focused = false;
            x.member_pitch = 0;
            x.timbre = 0;
        }
        // Preserve the original block-wide controls for plain mono parts.
        // Independent lanes and members are dispatched at their actual frames.
        var lane: ?u4 = if (x.keys.count > 0) x.keys.down[0].id.lane else null;
        for (in.notes[0..in.note_count]) |list| for (list.slice()) |n| {
            if (!n.on or n.drum) continue;
            if (n.member.id != 0 or (lane != null and lane.? != n.lane)) x.focused = true;
            lane = n.lane;
        };
        if (!x.focused) for (in.notes[0..in.note_count]) |list| for (list.moves()) |*t| if (t.member.id == 0) switch (t.number) {
            midi.bend => x.lever[0] = t.value,
            midi.modulation => {
                x.lever[1] = t.value;
                x.pushed = true;
            },
            midi.pressure => x.weights[if (t.pitch) |k| k else 128] = t.value,
            else => {},
        };
        const moved = m.follow(ctx.frames);
        const sync = m.nearest(@backingInt(Id.sync));
        if (restore or moved or sync > 0 or x.pushed) voice.set(&settings(m, ctx.tempo, x.lever[1]));
        x.pushed = false;
        if (restore) for (x.keys.down[0..x.keys.count]) |key| voice.on(key.id.pitch, key.velocity);
        // In time with the song, its LFO is where the song is.
        if (sync > 0 and ctx.playing) voice.lfo.follow(@mod(ctx.position / (960 * @as(f64, synth.lfo.divisions[@intCast(sync - 1)])), 1));
    }
    const amount = m.smooth[@backingInt(Id.cv)] * 0.04;
    const octaves = m.smooth[@backingInt(Id.bend)] / 12;
    const wide = m.smooth[@backingInt(Id.open)] * 0.04;
    const heavy = m.smooth[@backingInt(Id.press)] * 0.04;
    var weight: f32 = 0;
    for (x.weights) |v| weight = @max(weight, v);
    const reach = 1 - @exp(-1 / (0.004 * m.rate));
    // Remember which lane and MPE member each held key belongs to, so
    // switching to multiple voices can recover notes under a held chord.
    const lists = in.notes[0..in.note_count];
    const events = for (lists) |list| {
        if (list.count != 0 or list.turns != 0) break true;
    } else false;
    for (from..to) |i| {
        if (events) x.keys.receive(lists, i, 1, false);
        var rebuild = false;
        // Releases come before attacks when several cables deliver on one frame.
        for ([_]bool{ false, true }) |on| for (in.notes[0..in.note_count]) |list| for (list.slice()) |n| {
            if (n.frame != i or n.on != on or n.drum or on and !ctx.tuning.plays(n.pitch)) continue;
            if (on) {
                x.member_pitch = 0;
                x.timbre = 0;
                voice.on(n.pitch, @as(f64, @floatFromInt(n.velocity)) / 127);
            } else {
                for (x.keys.down[0..x.keys.count]) |held| {
                    if (held.id.pitch == n.pitch and (held.id.member != n.member or held.id.lane != n.lane)) {
                        rebuild = true;
                        break;
                    }
                }
                voice.off(n.pitch);
                x.weights[n.pitch] = 0;
            }
        };
        if (rebuild) x.restoreOrder(voice);
        if (x.focused) {
            if (x.winner(voice.p.trigger != .every)) |k| {
                const key = &x.keys.down[k];
                const lane = @min(key.id.lane, midi.lanes - 1);
                const push = x.keys.modulation.target(lane);
                if (push != x.lever[1]) voice.set(&settings(m, ctx.tempo, push));
                x.lever = .{ x.keys.bend.target(lane), push };
                x.member_pitch = key.axes[0];
                x.timbre = key.axes[2];
                const own = if (key.id.member.id == 0) x.keys.weights[lane][key.id.pitch] else key.axes[1];
                weight = @max(own, x.keys.pressure.target(lane));
            } else weight = 0;
        }
        x.bent += (x.lever[0] - x.bent) * reach;
        x.pressed += (weight - x.pressed) * reach;
        const y = voice.tick(std.math.clamp(in.cvAt(1, 0, i) + x.bent * octaves + x.member_pitch, -10, 10), std.math.clamp(in.cvAt(2, 0, i) * amount + x.bent * wide + x.pressed * heavy + 4 * x.timbre, -12, 12));
        // As loud as the other instruments.
        m.out[0].audio.data[0][i] = sig.both(2 * y);
        m.out[1].cv.data[0][i] = @floatCast(voice.envelope.voltage);
    }
}

fn poly(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize, restore: bool) void {
    if (from == 0) {
        const moved = m.follow(ctx.frames);
        const sync = m.nearest(@backingInt(Id.sync));
        for (x.cards[0..x.used]) |*card| {
            if (restore or moved or sync > 0) card.voice.set(&settings(m, ctx.tempo, card.push));
            if (sync > 0 and ctx.playing) card.voice.lfo.follow(@mod(ctx.position / (960 * @as(f64, synth.lfo.divisions[@intCast(sync - 1)])), 1));
        }
    }
    const reach = 1 - @exp(-1 / (0.004 * m.rate));
    const amount = m.smooth[@backingInt(Id.cv)] * 0.04;
    const octaves = m.smooth[@backingInt(Id.bend)] / 12;
    const wide = m.smooth[@backingInt(Id.open)] * 0.04;
    const heavy = m.smooth[@backingInt(Id.press)] * 0.04;
    for (from..to) |i| {
        x.keys.receive(in.notes[0..in.note_count], i, x.used, false);
        var sum: f32 = 0;
        var envelope: f64 = 0;
        for (x.cards[0..x.used], x.keys.list[0..x.used]) |*card, *key| {
            const voice = &card.voice;
            if (key.note) |note| {
                if (card.since != key.since) {
                    // Release or steal the previous key, retaining the circuit
                    // state so the oscillator and filter remain continuous.
                    voice.clear();
                    voice.envelope.gate(false);
                    voice.on(note.pitch, key.velocity);
                    if (note.member.id != 0) card.press = 0;
                    card.awake = true;
                    card.since = key.since;
                }
            } else if (voice.count != 0) voice.clear();
            if (!card.awake) continue;
            const push = x.keys.modulation.target(key.lane);
            if (card.push != push) {
                card.push = push;
                voice.set(&settings(m, ctx.tempo, push));
            }
            card.bend += (x.keys.bend.target(key.lane) - card.bend) * reach;
            const pressure = @max(key.press, key.axes[1], x.keys.pressure.target(key.lane));
            card.press += (pressure - card.press) * reach;
            // Member bends already include the member's own bend range.
            // Timbre opens only this card's filter, up to four octaves.
            const pitch = in.cvAt(1, 0, i) + card.bend * octaves + key.axes[0];
            const cutoff = in.cvAt(2, 0, i) * amount + card.bend * wide + card.press * heavy + 4 * key.axes[2];
            const y = voice.tick(std.math.clamp(pitch, -10, 10), std.math.clamp(cutoff, -12, 12));
            sum += y;
            envelope = @max(envelope, voice.envelope.voltage);
            if (voice.count == 0 and voice.door < 1e-5 and voice.envelope.voltage < 1e-4 and @abs(y) < 1e-5) card.awake = false;
        }
        // The audio and envelope jacks retain their original widths. The
        // loudest envelope drives any patched destination as keys overlap.
        m.out[0].audio.data[0][i] = sig.both(2 * x.gain * sum);
        m.out[1].cv.data[0][i] = @floatCast(envelope);
    }
}

pub fn process(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    var restore = false;
    if (from == 0) {
        const others = x.keys.retune(ctx.tuning);
        for (&x.cards) |*card| {
            card.voice.keyboard = &ctx.tuning.off;
            if (others) card.voice.retune();
        }
        if (in.rewired) x.keys.clear();
        const used: usize = @intCast(m.nearest(@backingInt(Id.voices)));
        if (used != x.used) {
            if (x.started) {
                x.join = x.last;
                x.mix = 1;
            }
            restore = true;
            // Keep the circuit running through release on retained cards.
            // A retired card must not thaw with a held gate when re-enabled.
            if (x.used == 1 and x.started) {
                const first = &x.cards[0];
                first.awake = first.voice.count > 0 or first.voice.door >= 1e-5 or first.voice.envelope.voltage >= 1e-4;
                first.bend = x.bent;
                first.press = x.pressed;
            }
            if (used == 1) {
                x.focused = x.keys.count != 0;
                x.weights = @splat(0);
                x.lever = @splat(0);
                x.member_pitch = 0;
                x.timbre = 0;
                x.bent = 0;
                x.pressed = 0;
                // Restore smoothing from the card that actually owned the
                // winning key before the polyphonic slots are reassigned.
                if (x.winner(m.nearest(@backingInt(Id.trigger)) != 0)) |k| {
                    const winner_id = x.keys.down[k].id;
                    for (x.keys.list[0..x.used], 0..) |key, j| {
                        if (key.note == null or !std.meta.eql(key.note.?, winner_id)) continue;
                        x.bent = x.cards[j].bend;
                        x.pressed = x.cards[j].press;
                        break;
                    }
                }
            }
            for (x.cards[0..x.used], 0..) |*card, k| {
                if (k < used) card.voice.clear() else card.* = .fresh(m.rate, m.id, k);
            }
            x.used = used;
            x.gain = 1 / @sqrt(@as(f32, @floatFromInt(used)));
            x.keys.recallLast(used);
        }
        x.started = true;
    }
    if (x.used == 1) x.mono(m, in, ctx, from, to, restore) else x.poly(m, in, ctx, from, to, restore);
    const data = m.out[0].audio.data[0][from..to];
    if (x.mix > 0) for (data) |*frame| {
        frame.* += (sig.both(x.join) - frame.*) * sig.both(x.mix);
        x.mix = @max(0, x.mix - 1 / (0.003 * m.rate));
        if (x.mix == 0) break;
    };
    if (data.len != 0) x.last = data[data.len - 1][0];
}

const Fixture = struct {
    module: *Module,
    in: Module.Inputs = .{ .values = undefined, .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false },
    notes: sig.Notes = .{},

    fn create() !*Fixture {
        return seeded(1);
    }
    fn seeded(seed: u32) !*Fixture {
        const f = try std.testing.allocator.create(Fixture);
        errdefer std.testing.allocator.destroy(f);
        f.* = .{ .module = try Module.create(std.testing.allocator, .sh101, seed, 48000) };
        f.in.notes[0] = &f.notes;
        return f;
    }
    fn destroy(f: *Fixture) void {
        f.module.release();
        std.testing.allocator.destroy(f);
    }
    fn note(f: *Fixture, pitch: u7, on: bool) void {
        std.debug.assert(f.notes.push(.{ .pitch = pitch, .on = on, .frame = 0, .lane = 0, .velocity = 93, .drum = false }));
    }
    fn identity(f: *Fixture, pitch: u7, on: bool, lane: u4, member: midi.Mpe.Member) void {
        f.note(pitch, on);
        const n = &f.notes.items[f.notes.count - 1];
        n.member = member;
        n.lane = lane;
    }
    fn wheel(f: *Fixture, lane: u4, member: midi.Mpe.Member, number: u8, value: f32) void {
        std.debug.assert(f.notes.turn(.{ .member = member, .number = number, .frame = 0, .lane = lane, .value = value }));
    }
    fn block(f: *Fixture) void {
        f.module.process(&f.in, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block }, 0, sig.block);
        f.notes.clear();
    }
};

test "analog voice cards keep mono by default and recall a held chord across live changes" {
    const f = try Fixture.create();
    defer f.destroy();
    const m = f.module;
    const s = m.state.sh101;
    try std.testing.expectEqual(1, m.get(34));
    try std.testing.expect(m.cvInput(34) == null);
    for (0..8) |i| f.note(@intCast(48 + i), true);
    f.block();
    try std.testing.expectEqual(8, s.cards[0].voice.count);
    try std.testing.expectEqual(1, s.used);
    try std.testing.expect(m.setNamed("VOICES", 8));
    const last = s.last;
    f.block();
    try std.testing.expectEqual(last, m.out[0].audio.data[0][0][0]);
    for (&s.cards, 0..) |*c, i| {
        try std.testing.expectEqual(1, c.voice.count);
        try std.testing.expectEqual(i + 48, c.voice.down[0].pitch);
        try std.testing.expect(c.voice.envelope.voltage > 0);
    }
    for (0..7) |_| f.block();
    var peak: f32 = 0;
    for (m.out[0].audio.data[0]) |y| peak = @max(peak, @abs(y[0]));
    try std.testing.expect(peak > 0.001 and peak < 2);
    try std.testing.expect(m.setNamed("VOICES", 1));
    f.block();
    try std.testing.expectEqual(8, s.cards[0].voice.count);
    for (s.cards[1..]) |*retired| {
        try std.testing.expect(!retired.awake);
        try std.testing.expectEqual(0, retired.voice.envelope.voltage);
    }
    for (0..8) |i| f.note(@intCast(48 + i), false);
    f.block();
    try std.testing.expectEqual(0, s.cards[0].voice.count);
    try std.testing.expectEqual(0, s.keys.count);
}

test "analog voice cards steal oldest first, return to a waiting key and sleep after release" {
    const f = try Fixture.create();
    defer f.destroy();
    const m = f.module;
    const s = m.state.sh101;
    try std.testing.expect(m.setNamed("VOICES", 2));
    try std.testing.expect(m.setNamed("RELEASE", 20));
    f.note(60, true);
    f.note(65, true);
    f.block();
    f.note(72, true);
    f.block();
    try std.testing.expectEqual(72, s.cards[0].voice.down[0].pitch);
    try std.testing.expectEqual(65, s.cards[1].voice.down[0].pitch);
    f.note(65, false);
    f.block();
    try std.testing.expectEqual(60, s.cards[1].voice.down[0].pitch);
    const peak = s.cards[1].voice.envelope.voltage;
    f.note(60, false);
    f.block();
    try std.testing.expect(s.cards[1].voice.envelope.voltage < peak and s.cards[1].voice.envelope.voltage > 0);
    try std.testing.expectEqual(1, s.cards[0].voice.count);
    f.in.rewired = true;
    f.block();
    f.in.rewired = false;
    try std.testing.expectEqual(0, s.keys.count);
    for (0..900) |_| f.block();
    for (&s.cards) |*c| try std.testing.expect(!c.awake);
}

test "analog voice cards isolate simultaneous unisons, pitch, timbre and pressure by MPE member" {
    const f = try Fixture.create();
    defer f.destroy();
    const m = f.module;
    const s = m.state.sh101;
    try std.testing.expect(m.setNamed("VOICES", 8));
    try std.testing.expect(m.setNamed("AGE", 0));
    const a = midi.Mpe.Member{ .id = 9, .channel = 1, .range = 24 };
    const b = midi.Mpe.Member{ .id = 10, .channel = 2, .range = 24 };
    for ([_]midi.Mpe.Member{ a, b }) |member| {
        f.note(60, true);
        f.notes.items[f.notes.count - 1].member = member;
    }
    for ([_]u8{ midi.bend, midi.pressure, 74 }) |number| try std.testing.expect(f.notes.turn(.{ .member = a, .number = number, .frame = 0, .lane = 0, .value = 0.5 }));
    f.block();
    const x = &s.cards[0];
    const y = &s.cards[1];
    try std.testing.expectApproxEqAbs(@as(f64, 2), x.voice.cycles / y.voice.cycles, 0.0001);
    try std.testing.expect(x.voice.tuning > y.voice.tuning and x.press > 0);
    try std.testing.expectEqual(0, y.press);
    f.note(60, false);
    f.notes.items[0].member = a;
    f.block();
    try std.testing.expect(x.voice.count == 0 and y.voice.count == 1);
}

test "analog voice cards mix the independent filters and envelopes of both mono circuits" {
    const chord = try Fixture.create();
    defer chord.destroy();
    const first = try Fixture.create();
    defer first.destroy();
    const second = try Fixture.seeded(1 + 0x9e3779b9);
    defer second.destroy();
    try std.testing.expect(chord.module.setNamed("VOICES", 2));
    first.note(45, true);
    second.note(62, true);
    chord.note(45, true);
    chord.note(62, true);
    for (0..24) |i| {
        if (i == 9) {
            first.note(45, false);
            chord.note(45, false);
            chord.notes.items[0].frame = 13;
            first.notes.items[0].frame = 13;
        }
        first.block();
        second.block();
        chord.block();
        for (0..sig.block) |frame| {
            const a = first.module.out[0].audio.data[0][frame][0];
            const b = second.module.out[0].audio.data[0][frame][0];
            try std.testing.expectApproxEqAbs((a + b) / @sqrt(@as(f32, 2)), chord.module.out[0].audio.data[0][frame][0], 1e-6);
            const env = @max(first.module.out[1].cv.data[0][frame], second.module.out[1].cv.data[0][frame]);
            try std.testing.expectEqual(env, chord.module.out[1].cv.data[0][frame]);
        }
    }
}

test "analog voice cards in mono keep unisons until the last lane or MPE member releases" {
    for ([_]bool{ false, true }) |mpe| {
        const f = try Fixture.create();
        defer f.destroy();
        const a = midi.Mpe.Member{ .id = if (mpe) 7 else 0 };
        const b = midi.Mpe.Member{ .id = if (mpe) 8 else 0 };
        const lane: u4 = if (mpe) 0 else 1;
        const s = f.module.state.sh101;
        const v = &s.cards[0].voice;
        f.identity(60, true, 0, a);
        f.identity(62, true, 0, .{});
        f.identity(60, true, lane, b);
        f.block();
        try std.testing.expectEqual(2, v.count);
        f.identity(60, false, lane, b);
        f.block();
        try std.testing.expectEqual(2, v.count);
        try std.testing.expectEqual(62, v.down[v.count - 1].pitch);
        f.identity(62, false, 0, .{});
        f.identity(60, false, lane, b);
        f.block();
        try std.testing.expect(v.count == 1 and v.down[0].pitch == 60);
        f.identity(60, false, 0, a);
        f.block();
        try std.testing.expect(v.count == 0 and s.keys.count == 0);
        // A repeat from the same source retriggers one key.
        f.identity(60, true, lane, b);
        f.identity(60, true, lane, b);
        f.block();
        f.identity(60, false, lane, b);
        f.block();
        try std.testing.expect(v.count == 0 and s.keys.count == 0);
    }
}

test "analog voice cards restore the winning expression on folding to mono and releasing" {
    for ([_]i32{ 0, 1, 2 }) |trigger| {
        const f = try Fixture.create();
        defer f.destroy();
        const m = f.module;
        const s = m.state.sh101;
        try std.testing.expect(m.setNamed("VOICES", 8));
        try std.testing.expect(m.setNamed("TRIGGER", trigger));
        const lo = midi.Mpe.Member{ .id = 1, .channel = 2, .range = 24 };
        const hi = midi.Mpe.Member{ .id = 2, .channel = 3, .range = 48 };
        f.identity(55, true, 1, lo);
        f.identity(72, true, 2, hi);
        f.wheel(1, .{}, midi.bend, 0.25);
        f.wheel(2, .{}, midi.bend, -0.25);
        f.wheel(1, lo, midi.bend, 0.5);
        f.wheel(2, hi, midi.bend, -0.5);
        f.wheel(1, lo, 74, 0.75);
        f.wheel(2, hi, 74, 0.25);
        f.wheel(1, lo, midi.pressure, 1);
        f.block();
        const latest = trigger == 0;
        const pressed = s.cards[if (latest) @as(usize, 1) else 0].press;
        try std.testing.expect(m.setNamed("VOICES", 1));
        f.block();
        try std.testing.expectEqual(@as(f32, if (latest) -0.25 else 0.25), s.lever[0]);
        try std.testing.expectEqual(@as(f32, if (latest) -2 else 1), s.member_pitch);
        try std.testing.expectEqual(@as(f32, if (latest) 0.25 else 0.75), s.timbre);
        try std.testing.expect(if (latest) s.pressed == 0 else s.pressed > pressed);
        f.wheel(1, lo, 74, 0.125);
        f.wheel(2, hi, 74, 0.625);
        f.block();
        try std.testing.expectEqual(@as(f32, if (latest) 0.625 else 0.125), s.timbre);
        if (latest) f.identity(72, false, 2, hi) else f.identity(55, false, 1, lo);
        f.block();
        try std.testing.expectEqual(@as(f32, if (latest) 1 else -2), s.member_pitch);
        try std.testing.expectEqual(@as(f32, if (latest) 0.125 else 0.625), s.timbre);
        f.in.rewired = true;
        f.block();
        try std.testing.expect(s.keys.count == 0 and s.cards[0].voice.count == 0);
        try std.testing.expect(s.timbre == 0 and s.member_pitch == 0 and !s.focused);
    }
}
