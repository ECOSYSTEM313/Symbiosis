//! Turns notes into pitch, gate and velocity cables, one voice per note or
//! several, and what the wheels of a keyboard do to them.
const std = @import("std");
const midi = @import("midi");
const sig = @import("signal.zig");
const Voices = @This();
const Voice = struct {
    note: ?Id = null,
    target: f32 = 0,
    pitch: f32 = 0,
    velocity: f32 = 0,
    /// The gate stays low for one frame, so that an envelope sees a new note.
    low: bool = false,
    /// When it last began or ended.
    since: u64 = 0,
    /// Whose wheels move it, also after its end.
    lane: usize = 0,
    /// How hard its own key is held, on keyboards that know.
    press: f32 = 0,
    pressed: f32 = 0,
    axes: [4]f32 = @splat(0),
    release: f32 = 0,
    /// The key it played last, also after its end.
    last: ?Id = null,
};
/// Which of the voice cards that have nothing to do takes a new note: the one
/// that has rested longest, the next one around, the first one, any one, or the
/// one that played this key before.
pub const Cards = enum { rested, turn, lowest, random, same };
/// Which keys keep a card when there are more keys than cards: those pressed
/// last, the lowest, the highest, or those that were there first.
pub const Keep = enum { last, low, high, first };
/// One value for each lane.
const Lanes = @Vector(midi.lanes, f32);
const Wheel = struct {
    goal: Lanes = @splat(0),
    now: Lanes = @splat(0),
    fn set(w: *Wheel, lane: usize, value: f32) void {
        var all: [midi.lanes]f32 = w.goal;
        all[lane] = value;
        w.goal = all;
    }
    pub fn target(w: *const Wheel, lane: usize) f32 {
        const values: [midi.lanes]f32 = w.goal;
        return values[lane];
    }
    /// Its steps are coarse, so it only follows.
    fn next(w: *Wheel, reach: f32) [midi.lanes]f32 {
        w.now += (w.goal - w.now) * @as(Lanes, @splat(reach));
        return w.now;
    }
};
const Id = struct { lane: u4, pitch: u7, member: midi.Mpe.Member = .{} };
const Key = struct { id: Id, velocity: f32, axes: [4]f32 = @splat(0) };

// Integrated instruments can use more internal voices than a CV cable.
pub const capacity = 16;
list: [capacity]Voice = @splat(.{}),
slots: usize = 0,
unison: usize = 0,
/// Keys that are down, oldest first, also those whose voice was taken.
down: [64]Key = undefined,
count: usize = 0,
now: u64 = 0,
bend: Wheel = .{},
modulation: Wheel = .{},
pressure: Wheel = .{},
/// How hard each key is held, on keyboards that know, also while no card plays it.
weights: [midi.lanes][128]f32 = @splat(@splat(0)),
/// The exponent of the pressure: below 1 a light finger is enough.
curve: f32 = 1,
/// Where the vibrato is that a pressed key gets.
wave: f32 = 0,
/// Only good for the block that it was given for.
tuning: *const sig.Table = &.usual,
tuned: u32 = 0,
cards: Cards = .rested,
keep: Keep = .last,
/// The card after the one that began last, where they take turns.
next: usize = 0,
/// Where the chance for a random card comes from.
chance: u32 = 0x2545f491,

pub fn clear(v: *Voices) void {
    v.count = 0;
    v.next = 0;
    for (&v.list) |*x| {
        x.note = null;
        x.last = null;
        x.axes = @splat(0);
        x.release = 0;
        x.press = 0;
    }
    for ([_]*Wheel{ &v.bend, &v.modulation, &v.pressure }) |w| w.goal = @splat(0);
    v.weights = @splat(@splat(0));
}
fn felt(v: *const Voices, value: f32) f32 {
    return if (v.curve == 1) value else std.math.pow(f32, std.math.clamp(value, 0, 1), v.curve);
}
fn turn(v: *Voices, t: *const sig.Turn) void {
    if (t.member.id != 0) {
        const axis = midi.Mpe.Axis.of(t.number) orelse return;
        const i = @backingInt(axis);
        const value = if (axis == .pitch) t.value * @as(f32, @floatFromInt(t.member.range)) / 12 else if (axis == .pressure) v.felt(t.value) else t.value;
        for (v.down[0..v.count]) |*k| if (k.id.member == t.member and k.id.lane == t.lane) {
            k.axes[i] = value;
        };
        for (&v.list) |*x| if (x.note) |n| {
            if (n.member == t.member and n.lane == t.lane) x.axes[i] = value;
        };
        return;
    }
    const lane = @min(t.lane, midi.lanes - 1);
    switch (t.number) {
        midi.bend => v.bend.set(lane, t.value),
        midi.modulation => v.modulation.set(lane, t.value),
        midi.pressure => {
            const value = v.felt(t.value);
            const k = t.pitch orelse return v.pressure.set(lane, value);
            v.weights[lane][k] = value;
            for (&v.list) |*x| if (x.note) |n| {
                if (n.pitch == k and n.lane == t.lane and n.member.id == 0) x.press = value;
            };
        },
        else => {},
    }
}
/// What a key sounds like, in half steps, by the tuning of the song.
pub fn pitchOf(v: *const Voices, key: u7) f32 {
    return @as(f32, @floatFromInt(key)) + v.tuning.off[key];
}
/// At the beginning of a block. Tells whether the pitches are others than in the last one.
/// Keys that are held then go there.
pub fn retune(v: *Voices, table: *const sig.Table) bool {
    v.tuning = table;
    if (v.tuned == table.serial) return false;
    v.tuned = table.serial;
    for (&v.list) |*x| if (x.note) |n| {
        x.target = (v.pitchOf(n.pitch) - 60) / 12;
    };
    return true;
}
fn start(v: *Voices, x: *Voice, k: Key, fresh: bool) void {
    v.now += 1;
    x.low = x.note != null and fresh;
    x.note = k.id;
    x.last = k.id;
    x.target = (v.pitchOf(k.id.pitch) - 60) / 12;
    x.velocity = k.velocity;
    x.axes = k.axes;
    x.release = 0;
    if (k.id.member.id != 0) x.pressed = 0;
    x.since = v.now;
    x.lane = @min(k.id.lane, midi.lanes - 1);
    x.press = if (k.id.member.id == 0) v.weights[x.lane][k.id.pitch] else 0;
}
/// With `legato`, a key only slides from another one that is still down, and
/// then a single voice goes on without a new start.
fn on(v: *Voices, used: usize, legato: bool, k: Key) void {
    v.forget(k.id);
    const slides = v.count > 0;
    if (v.count < v.down.len) {
        v.down[v.count] = k;
        v.count += 1;
    }
    // The same note again, else a free card, else one that gives way.
    for (v.list[0..used]) |*x| if (x.note) |n| if (std.meta.eql(n, k.id)) return v.start(x, k, true);
    const best = v.free(used, k.id) orelse v.taken(used, k.id) orelse return;
    v.next = (best + 1) % used;
    const x = &v.list[best];
    v.start(x, k, !(legato and slides and used == 1));
    if (legato and !slides) x.pitch = x.target;
}
/// The card without a note that the rule gives this one.
fn free(v: *Voices, used: usize, id: Id) ?usize {
    var open: [capacity]usize = undefined;
    var many: usize = 0;
    var rested: usize = 0;
    for (v.list[0..used], 0..) |x, i| if (x.note == null) {
        if (many == 0 or x.since < v.list[rested].since) rested = i;
        open[many] = i;
        many += 1;
    };
    if (many == 0) return null;
    switch (v.cards) {
        .rested => return rested,
        .lowest => return open[0],
        .turn => {
            for (0..used) |n| {
                const i = (v.next + n) % used;
                if (v.list[i].note == null) return i;
            }
            unreachable;
        },
        .random => {
            v.chance ^= v.chance << 13;
            v.chance ^= v.chance >> 17;
            v.chance ^= v.chance << 5;
            return open[v.chance % many];
        },
        .same => {
            for (open[0..many]) |i| if (v.list[i].last) |n| if (std.meta.eql(n, id)) return i;
            return rested;
        },
    }
}
/// The card that gives its note up for this one, or none, if the notes that
/// sound all go before it.
fn taken(v: *Voices, used: usize, id: Id) ?usize {
    var best: usize = 0;
    for (v.list[0..used], 0..) |x, i| {
        const y = v.list[best];
        const further = switch (v.keep) {
            .last, .first => x.since < y.since,
            .low => x.note.?.pitch > y.note.?.pitch,
            .high => x.note.?.pitch < y.note.?.pitch,
        };
        if (further) best = i;
    }
    const held = v.list[best].note.?.pitch;
    return switch (v.keep) {
        .last => best,
        .low => if (id.pitch < held) best else null,
        .high => if (id.pitch > held) best else null,
        .first => null,
    };
}
/// Of the keys that are down without a card, the one whose turn it is.
fn waiting(v: *const Voices, used: usize) ?Key {
    var best: ?Key = null;
    var i = v.count;
    find: while (i > 0) {
        i -= 1;
        const k = v.down[i];
        for (v.list[0..used]) |y| if (y.note) |n| if (std.meta.eql(n, k.id)) continue :find;
        const b = best orelse {
            best = k;
            continue;
        };
        // They are looked at from the newest to the oldest.
        const better = switch (v.keep) {
            .last => false,
            .low => k.id.pitch < b.id.pitch,
            .high => k.id.pitch > b.id.pitch,
            .first => true,
        };
        if (better) best = k;
    }
    return best;
}
fn off(v: *Voices, used: usize, id: Id, release: u7) void {
    v.forget(id);
    if (id.member.id == 0) v.weights[@min(id.lane, midi.lanes - 1)][id.pitch] = 0;
    for (v.list[0..used]) |*x| {
        if (x.note == null or !std.meta.eql(x.note.?, id)) continue;
        // A key that is still down without a card gets this one.
        x.note = null;
        if (v.waiting(used)) |k| return v.start(x, k, false);
        v.now += 1;
        x.since = v.now;
        x.note = null;
        x.release = @as(f32, @floatFromInt(release)) / 127;
        x.axes[1] = 0;
        x.press = 0;
    }
}
fn forget(v: *Voices, id: Id) void {
    for (v.down[0..v.count], 0..) |k, i| if (std.meta.eql(k.id, id)) {
        v.count -= 1;
        std.mem.copyForwards(Key, v.down[i..v.count], v.down[i + 1 .. v.count + 1]);
        return;
    };
}
/// How the notes are to be played. `glide` and `reach` are the share of the way
/// that one frame covers, to a new pitch and to where a wheel stands.
pub const Manner = struct {
    used: usize,
    glide: f32,
    legato: bool,
    /// Octaves at the end of the pitch wheel.
    bend: f32 = 0,
    reach: f32 = 1,
    /// So many voices play each key, with this many octaves between the lowest
    /// and the highest of them.
    each: usize = 1,
    detune: f32 = 0,
    /// Far steps take longer: `glide` is a way in octaves. This is an amplifier
    /// that cannot give more current than that, and only slows down at the end.
    even: bool = false,
    /// See `curve`.
    curve: f32 = 1,
    /// How far a key that is fully pressed sways in pitch, in octaves, and which share
    /// of a wave goes by in a frame.
    sway: f32 = 0,
    pace: f32 = 0,
};
/// Where voices stand that play alone, so that the next note is on the other side.
const places = [sig.voices]f32{ -1, 1, -3.0 / 7.0, 3.0 / 7.0, -5.0 / 7.0, 5.0 / 7.0, -1.0 / 7.0, 1.0 / 7.0 };
/// The step from one pitch to another in one frame.
fn step(how: *const Manner, way: f32) f32 {
    if (way == 0 or !how.even) return way * how.glide;
    return std.math.copysign(@min(@abs(way), how.glide * std.math.tanh(@abs(way) * 12)), way);
}
/// Dispatch one frame in the same order for the rack CV allocator and
/// integrated instruments whose individual oscillators take MIDI keys.
pub fn receive(v: *Voices, inputs: []const *const sig.Notes, i: usize, used: usize, legato: bool) void {
    for (inputs) |notes| for (notes.moves()) |*t| if (t.frame == i and t.member.id == 0) v.turn(t);
    // Releases come before attacks when several cables deliver on one frame.
    for ([_]bool{ false, true }) |attack| for (inputs) |notes| for (notes.slice()) |n| {
        if (n.frame != i or n.on != attack or n.drum or attack and !v.tuning.plays(n.pitch)) continue;
        const id = Id{ .lane = n.lane, .pitch = n.pitch, .member = n.member };
        if (attack) v.on(used, legato, .{ .id = id, .velocity = @as(f32, @floatFromInt(n.velocity)) / 127 }) else v.off(used, id, if (n.member.id == 0) 0 else n.velocity);
    };
    // Member controls on the same frame already belong to the new key.
    for (inputs) |notes| for (notes.moves()) |*t| if (t.frame == i and t.member.id != 0) v.turn(t);
}

/// Rebuild the active cards for a last-note-priority instrument when its
/// voice count changes. Keep the held stack, expression and wheel positions.
pub fn recallLast(v: *Voices, used: usize) void {
    std.debug.assert(v.keep == .last and used > 0 and used <= capacity);
    for (&v.list) |*card| card.note = null;
    for (v.down[v.count -| used..v.count], 0..) |key, k| v.start(&v.list[k], key, false);
}

/// A live VOICES or UNISON edit can change both the number of notes
/// and the CV lanes assigned to each one. Reclaim keys in KEEP order.
fn resize(v: *Voices, used: usize, each: usize) void {
    const changed = v.unison != each;
    v.slots = used;
    v.unison = each;
    if (v.count == 0) {
        for (v.list[used..]) |*x| x.note = null;
        return;
    }
    const previous = v.list;
    if (v.keep == .last) {
        v.recallLast(used);
    } else {
        for (&v.list) |*x| x.note = null;
        for (v.list[0..used]) |*x| v.start(x, v.waiting(used) orelse break, false);
    }
    // Keep the same gate open when its pitch is still among the winners.
    if (!changed) for (previous[0..used], 0..) |old, i| {
        if (old.note == null) continue;
        for (v.list[0..used]) |*candidate| if (std.meta.eql(candidate.note, old.note)) {
            std.mem.swap(Voice, &v.list[i], candidate);
            break;
        };
    };
    for (v.list[0..used], previous[0..used]) |*x, old| {
        if (x.note == null) continue;
        if (!changed and std.meta.eql(x.note, old.note)) {
            x.pitch = old.pitch;
            x.pressed = old.pressed;
        } else {
            // Downstream envelopes may still remember a high gate on a
            // lane that was out of use. Give them a fresh rising edge.
            x.low = true;
            x.pitch = x.target;
        }
    }
}

pub fn process(v: *Voices, how: *const Manner, inputs: []const *const sig.Notes, out: []sig.Signal, frames: usize) void {
    const each = @min(how.each, how.used);
    const used = how.used / each;
    const legato = how.legato;
    v.curve = how.curve;
    if (v.slots != used or v.unison != each) v.resize(used, each);
    for (out) |*o| o.cv.voices = used * each;
    for (0..frames) |i| {
        v.receive(inputs, i, used, legato);
        const bend = v.bend.next(how.reach);
        const modulation = v.modulation.next(how.reach);
        const pressure = v.pressure.next(how.reach);
        v.wave += how.pace;
        v.wave -= @floor(v.wave);
        const sway = if (how.sway > 0) how.sway * @sin(2 * std.math.pi * v.wave) else 0;
        for (v.list[0..used], 0..) |*x, n| {
            x.pitch += step(how, x.target - x.pitch);
            x.pressed += (x.press - x.pressed) * how.reach;
            const pressed = @max(pressure[x.lane], x.pressed, x.axes[1]);
            for (0..each) |c| {
                const k = n * each + c;
                const place = if (each == 1) places[n] else @as(f32, @floatFromInt(2 * c)) / @as(f32, @floatFromInt(each - 1)) - 1;
                out[0].cv.data[k][i] = x.pitch + x.axes[0] + bend[x.lane] * how.bend + sway * pressed + if (each == 1) 0 else place * how.detune / 2;
                out[1].cv.data[k][i] = if (x.note != null and !x.low) 1 else 0;
                out[2].cv.data[k][i] = x.velocity;
                out[3].cv.data[k][i] = modulation[x.lane];
                out[4].cv.data[k][i] = pressed;
                out[5].cv.data[k][i] = place;
                if (out.len >= 9) {
                    out[6].cv.data[k][i] = x.axes[2];
                    out[7].cv.data[k][i] = x.axes[3];
                    out[8].cv.data[k][i] = x.release;
                }
            }
            x.low = false;
        }
    }
}

test "polyphony limits on modular instruments reassign held keys using every KEEP rule" {
    const equal = std.testing.expectEqual;
    for ([_]Keep{ .last, .first, .high, .low }, [_]u7{ 61, 60, 66, 56 }) |keep, winner| {
        var v = Voices{ .keep = keep };
        var out: [6]sig.Signal = @splat(.silent(.cv));
        var list = sig.Notes{};
        var how = Manner{ .used = 8, .glide = 1, .legato = true };
        for ([_]u7{ 60, 66, 56, 61 }) |pitch| {
            try std.testing.expect(list.push(.{ .frame = 0, .on = true, .pitch = pitch, .lane = 0, .velocity = 100, .drum = false }));
        }
        v.process(&how, &.{&list}, &out, 8);
        list.clear();
        how.used = 1;
        v.process(&how, &.{&list}, &out, 8);
        try equal(winner, v.list[0].note.?.pitch);
        try equal(1, out[1].cv.data[0][7]);
        how.used = 8;
        v.process(&how, &.{&list}, &out, 8);
        try equal(winner, v.list[0].note.?.pitch);
        try equal(1, out[1].cv.data[0][0]);
        for (0..8) |i| try equal(@as(f32, if (i < 4) 1 else 0), out[1].cv.data[i][7]);
        how.each = 8;
        v.process(&how, &.{&list}, &out, 8);
        try equal(winner, v.list[0].note.?.pitch);
        for (0..8) |i| {
            try equal(0, out[1].cv.data[i][0]);
            try equal(1, out[1].cv.data[i][7]);
        }
        for ([_]u7{ 60, 66, 56, 61 }) |pitch| {
            try std.testing.expect(list.push(.{ .frame = 0, .on = false, .pitch = pitch, .lane = 0, .velocity = 0, .drum = false }));
        }
        how.each = 1;
        v.process(&how, &.{&list}, &out, 8);
        for (0..8) |i| try equal(0, out[1].cv.data[i][7]);
    }
}
