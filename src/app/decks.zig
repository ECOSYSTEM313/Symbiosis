//! Main-thread DJ operations. Deck letters follow the audio module across
//! reordering and grouping. A deck's inserts are ordinary, editable rack devices.
const std = @import("std");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Timeline = Session.Timeline;
pub const Tape = Module.Tape;
const Status = @TypeOf(@as(Tape, undefined).deck).Status;
pub const count = 6;
pub const letters = "ABCDEF";

// Stable numbers in exported surface models. The first eight are pads 1..8.
pub const Op = enum(u8) {
    pad1,
    pad2,
    pad3,
    pad4,
    pad5,
    pad6,
    pad7,
    pad8,
    play,
    home,
    sync,
    loop,
    cue,
    level,
    cross,
    speed,
    low,
    mid,
    high,
    filter,
    jog,
    touch,
    browse,
    load,
    back,
    ahead,
    slip,
    lock,
    quantize,
    phase,
    roll,
    launch,
    keep,
    slice,
    arrange,
    side,
    halve,
    double,
    eject,
    anchor,
    bpm,
    stop_all,
    pair,
    print,

    pub fn pad(i: usize) Op {
        std.debug.assert(i < 8);
        return @fromBackingInt(@intCast(i));
    }
    pub fn continuous(op: Op) bool {
        return switch (op) {
            .level, .cross, .speed, .low, .mid, .high, .filter, .bpm, .jog => true,
            else => false,
        };
    }
};
/// Names stay distinct when a controller sends a separate jog address for
/// the rim, platter in vinyl mode and platter in bend mode.
pub const Dial = enum(u8) {
    level,
    cross,
    speed,
    low,
    mid,
    high,
    filter,
    jog,
    rim,
    bend,
    browse,
    pub fn op(which: Dial) Op {
        return switch (which) {
            .rim, .bend => .jog,
            inline else => |v| @field(Op, @tagName(v)),
        };
    }
};
pub const Target = struct {
    number: u3,
    op: Op,
    pub fn dial(pair: u3, data: [2]u8) ?Target {
        if (data[1] >= std.enums.values(Dial).len) return null;
        const which: Dial = @fromBackingInt(data[1]);
        return surface(pair, .{ data[0], @backingInt(which.op()) });
    }
    pub fn surface(pair: u3, data: [2]u8) ?Target {
        if (data[0] >= 2 or data[1] >= 32 or pair >= 3) return null;
        return .{ .number = pair * 2 + @as(u3, @intCast(data[0])), .op = @fromBackingInt(data[1]) };
    }
};
pub fn index(s: *const Session, n: u3) ?usize {
    for (s.strips.items, 0..) |*strip, i| if (strip.module.state == .tape and strip.module.state.tape.deck_number == n) return i;
    return null;
}
pub fn get(s: *const Session, n: u3) ?*Tape {
    return s.strips.items[index(s, n) orelse return null].module.state.tape;
}
pub fn cross(s: *const Session) f32 {
    for (s.strips.items) |*x| if (x.module.state == .tape and x.module.state.tape.deck_number != null) return x.module.state.tape.deck.settings.cross;
    return 0.5;
}
pub fn ensure(s: *Session, n: u3) !*Tape {
    if (n >= count) return error.NoDeck;
    if (get(s, n)) |old| return old;
    const f = cross(s);
    const i = try s.addTrack(.audio);
    errdefer s.removeStrip(i) catch {};
    const strip = &s.strips.items[i];
    const t = strip.module.state.tape;
    t.deck_number = n;
    var name = "Deck A".*;
    name[5] = letters[n];
    strip.name = .from(&name);
    t.deck.set(.{ .cross = f, .side = if (n % 2 == 0) .left else .right });
    _ = try s.load(i, .{ .kind = .eq3 }, null);
    const filter = try s.load(i, .{ .kind = .auto_filter }, null);
    filter.set(5, 0);
    filter.set(8, 0);
    filter.off.store(true, .monotonic);
    return t;
}
pub fn effect(s: *const Session, n: u3, kind: Module.Kind) ?*Module {
    const i = index(s, n) orelse return null;
    var ids: [@import("chain.zig").longest]u32 = undefined;
    for (s.chain(i, &ids)) |id| {
        const m = s.patch.find(id) orelse continue;
        if (m.kind == kind) return m;
    }
    return null;
}
/// The knob of a deck's EQ that chooses its model.
pub fn model(s: *const Session, n: u3) ?struct { m: *Module, index: usize } {
    const m = effect(s, n, .eq3) orelse return null;
    for (m.about.params, 0..) |p, i| if (std.mem.eql(u8, p.name, "MODEL")) return .{ .m = m, .index = i };
    return null;
}
pub fn current(s: *const Session, k: Target) f32 {
    if (k.op == .cross) return cross(s);
    const t = get(s, k.number) orelse return 0;
    const d = &t.deck;
    const a = d.settings;
    switch (k.op) {
        .level => return a.level,
        .speed => return @floatCast((a.speed - 0.84) / 0.32),
        .bpm => return @floatCast((a.bpm - 20) / 380),
        .low, .mid, .high => {
            const m = effect(s, k.number, .eq3) orelse return 0.5;
            return @as(f32, @floatFromInt(m.get(@backingInt(k.op) - @backingInt(Op.low)))) / 200;
        },
        .filter => {
            const m = effect(s, k.number, .auto_filter) orelse return 0.5;
            if (m.off.load(.monotonic)) return 0.5;
            return (m.shareAt(2, @floatFromInt(m.get(2))) + @as(f32, if (m.get(0) == 2) 1 else 0)) / 2;
        },
        .jog => return 0.5,
        else => {},
    }
    const lit = switch (k.op) {
        .play => d.status().playing or d.status().queued,
        .loop => d.status().looping,
        .roll => d.status().rolling,
        .sync => a.sync,
        .phase => a.phase,
        .cue => a.cue,
        .slip => a.slip,
        .lock => a.lock,
        .quantize => a.quantize,
        else => @backingInt(k.op) < 8 and t.pads[@backingInt(k.op)] != null,
    };
    return @floatFromInt(@intFromBool(lit));
}
pub fn set(s: *Session, k: Target, value: f32) void {
    const v = std.math.clamp(value, 0, 1);
    if (k.op == .cross) {
        for (s.strips.items) |*x| if (x.module.state == .tape and x.module.state.tape.deck_number != null) {
            const d = &x.module.state.tape.deck;
            var a = d.settings;
            a.cross = v;
            d.set(a);
        };
        return;
    }
    const t = get(s, k.number) orelse return;
    var a = t.deck.settings;
    switch (k.op) {
        .level => a.level = v,
        .speed => {
            a.speed = 0.84 + 0.32 * @as(f64, v);
            a.sync = false;
            a.phase = false;
        },
        .bpm => a.bpm = @round((20 + 380 * @as(f64, v)) * 100) / 100,
        .low, .mid, .high => {
            const m = effect(s, k.number, .eq3) orelse return;
            const i = @backingInt(k.op) - @backingInt(Op.low);
            m.set(i, @intFromFloat(@round(v * 200)));
            m.set(3 + i, @intFromBool(v == 0));
            return;
        },
        .filter => {
            const m = effect(s, k.number, .auto_filter) orelse return;
            m.set(0, if (v > 0.5) 2 else 0);
            m.set(2, @intFromFloat(@round(m.valueAt(2, if (v > 0.5) (v - 0.5) * 2 else v * 2))));
            m.off.store(@abs(v - 0.5) < 0.009, .monotonic);
            return;
        },
        .jog => return t.deck.send(.{ .jog = (v - 0.5) * 0.25 }),
        else => return,
    }
    t.deck.set(a);
}
pub fn snap(t: *const Tape, seconds: f64) f64 {
    const a = t.deck.settings;
    if (!a.quantize) return seconds;
    return @max(0, a.anchor + @round((seconds - a.anchor) * a.bpm / 60) * 60 / a.bpm);
}
pub fn stop(s: *Session) void {
    for (s.strips.items) |*x| if (x.module.state == .tape and x.module.state.tape.deck_number != null) {
        const d = &x.module.state.tape.deck;
        d.send(.{ .touch = false });
        d.send(.{ .roll = 0 });
        d.send(.{ .play = false });
    };
}

/// An editable slice. A loop retains its source beat count. KEEP uses
/// contiguous source history and refuses to pretend a seek was a performance.
fn slice(s: *Session, t: *Tape, state: Status, last: bool) !*Session.Slot {
    const d = &t.deck;
    const snd = d.sound orelse return error.EmptyDeck;
    const a = d.settings;
    if (last and state.captured + 0.0001 < 8 * 60 / a.bpm) return error.ShortRun;
    const loop = !last and state.looping;
    const beats = if (loop) state.loop_beats else 8;
    const seconds = if (last) @max(0, state.seconds - 8 * 60 / a.bpm) else if (loop) state.loop_start else snap(t, state.seconds);
    const start: usize = @intFromFloat(@round(seconds * snd.rate));
    if (start >= snd.frames.len) return error.EmptyDeck;
    const steps: u16 = @intFromFloat(std.math.clamp(@round(beats * 4), 1, Tape.Clip.max_steps));
    snd.refs += 1;
    const slot = try s.soundSlot(.one(.{ .sound = snd, .from = @intCast(start), .tempo = @intFromFloat(@round(a.bpm * 100)) }));
    var label = "Deck A".*;
    label[5] = letters[t.deck_number.?];
    slot.name = .from(&label);
    const c = &slot.body.sound;
    c.steps = steps;
    c.warp = if (a.lock) .tones else .repitch;
    c.loop = true;
    return slot;
}
pub fn grid(s: *Session, n: u3) !Session.Spot {
    const i = index(s, n) orelse return error.EmptyDeck;
    const row = for (s.strips.items[i].clips, 0..) |x, k| {
        if (x == null) break k;
    } else return error.NoEmptySlot;
    const spot = Session.Spot{ .strip = i, .scene = row };
    const t = get(s, n).?;
    const c = try slice(s, t, t.deck.status(), false);
    defer s.discard(c);
    try s.putClip(spot, c);
    return spot;
}
pub fn arrange(s: *Session, n: u3, all: bool) !Timeline.Range {
    if (s.recording()) return error.Recording;
    var clips: [Session.max_strips]?*Session.Slot = @splat(null);
    defer for (clips) |x| if (x) |c| s.discard(c);
    const live = s.engine.playing.load(.acquire);
    // Ask every deck once, and take them all back to the moment the slowest of
    // them has reported. Otherwise a buffer that ends in between shifts one deck
    // against the other in what is kept.
    var states: [Session.max_strips]?Status = @splat(null);
    var heard = std.math.inf(f64);
    for (s.strips.items, 0..) |*strip, i| {
        if (strip.module.state != .tape) continue;
        const t = strip.module.state.tape;
        if (t.deck_number == null) continue;
        const x = t.deck.status();
        if (if (all) !x.playing else t.deck_number != n) continue;
        states[i] = x;
        if (all) heard = @min(heard, x.heard);
    }
    var begin: i64 = s.time.start;
    var first: usize = Session.max_strips;
    var last: usize = 0;
    var len: i64 = 0;
    for (s.strips.items, 0..) |*strip, i| {
        const state = states[i] orelse continue;
        if (live and s.follows(i)) return error.DeckOnTimeline;
        clips[i] = try slice(s, strip.module.state.tape, state.earlier(heard), all);
        first = @min(first, i);
        last = @max(last, i);
        len = @max(len, clips[i].?.length());
        if (strip.line.items.len > 0) {
            const b = strip.line.items[strip.line.items.len - 1];
            begin = @max(begin, b.at + b.long);
        }
    }
    if (first > last) return error.EmptyDeck;
    if (begin + len > Timeline.longest) return error.TimelineFull;
    const range = Timeline.Range{ .first = first, .last = last, .from = begin, .to = begin + len };
    // Publishing a first block normally hands the strip to the timeline.
    // During a set that would immediately duplicate the live deck.
    var held = std.StaticBitSet(Session.max_strips).empty;
    errdefer {
        var it = held.iterator(.{});
        while (it.next()) |i| s.strips.items[i].away = false;
    }
    if (live) for (s.strips.items, 0..) |*strip, i| {
        if (clips[i] == null or strip.away or strip.launched != null) continue;
        held.set(i);
        strip.away = true;
    };
    try Timeline.addLayers(s, range, &clips);
    return range;
}

/// The actual master, post-inserts and before hardware monitoring, the
/// browser and click. A new, unlaunched track never doubles the live mix.
pub fn printMix(s: *Session) !Session.Spot {
    if (s.strips.items.len >= Session.max_strips) return error.TooManyTracks;
    const history = s.engine.dj.load(.acquire) orelse return error.IncompleteHistory;
    if (s.engine.seen.load(.acquire) < s.engine.serial) return error.IncompleteHistory;
    const alloc = s.engine.alloc;
    const frames = try history.last(alloc);
    const bpm = 480 * s.engine.rate / @as(f64, @floatFromInt(frames.len));
    const sound = try s.recorder.store(alloc, "DJ Print", "8 beats", @floatCast(s.engine.rate), frames);
    const slot = try s.soundSlot(.one(.{ .sound = sound, .tempo = @intFromFloat(@round(bpm * 100)) }));
    defer s.discard(slot);
    slot.name = .from("Print 8");
    slot.body.sound.steps = 32;
    slot.body.sound.loop = false;
    slot.body.sound.warp = .off;
    const i = try s.addTrack(.audio);
    errdefer s.removeStrip(i) catch {};
    s.strips.items[i].name = .from("DJ Print");
    const spot = Session.Spot{ .strip = i, .scene = 0 };
    try s.putClip(spot, slot);
    return spot;
}
