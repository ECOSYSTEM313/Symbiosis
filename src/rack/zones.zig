//! Splits and layers instruments. Four zones each take the notes of some keys, struck
//! with some strength, and hand them on to whatever hears them, higher or lower if one
//! likes. Where zones overlap, all of them play, or they take turns. `Blend` brings the
//! sounds of up to four layers together again.
//!
//! A zone knows which notes it has begun, so each of them ends where it began, whatever
//! somebody turns in between.
const std = @import("std");
const Module = @import("module.zig");
const sig = @import("signal.zig");
const Track = @import("track.zig");
const midi = @import("midi");
const Atomic = @import("wide").Value;
const Zones = @This();

pub const count = 4;
const lanes = Track.lanes;
/// The settings that each zone has.
pub const Part = enum { low, high, from, to, shift, on };
pub const parts = std.enums.values(Part).len;
pub const mode = count * parts;
pub const Mode = enum { all, turns, random, first };
pub fn at(zone: usize, part: Part) usize {
    return zone * parts + @backingInt(part);
}
/// The zone and what about it, or null for what is about all of them.
pub fn partOf(index: usize) ?struct { zone: usize, part: Part } {
    if (index >= mode) return null;
    return .{ .zone = index / parts, .part = @fromBackingInt(@intCast(index % parts)) };
}

pub const params = blk: {
    var a: [mode + 1]Module.Param = undefined;
    for (0..count) |z| {
        const c = [1]u8{'A' + z};
        a[at(z, .low)] = .{ .name = c ++ " LOW", .max = 127, .initial = 0 };
        a[at(z, .high)] = .{ .name = c ++ " HIGH", .max = 127, .initial = 127 };
        a[at(z, .from)] = .{ .name = c ++ " SOFT", .min = 1, .max = 127, .initial = 1 };
        a[at(z, .to)] = .{ .name = c ++ " LOUD", .min = 1, .max = 127, .initial = 127 };
        a[at(z, .shift)] = .{ .name = c ++ " SHIFT", .min = -48, .max = 48, .initial = 0 };
        a[at(z, .on)] = .{ .name = c ++ " ON", .max = 1, .initial = 1, .labels = &.{ "Off", "On" } };
    }
    a[mode] = .{ .name = "WHO PLAYS", .max = 3, .initial = 0, .labels = &.{ "All", "In turn", "Random", "First" } };
    break :blk a;
};
pub const about: Module.Descriptor = .{
    .name = "Zones",
    .what = "Splits and layers",
    .words = "split layer key range velocity zone chain selector instrument rack round robin stack",
    .in = &.{.{ .name = "Notes", .type = .notes }},
    .out = &.{ .{ .name = "A", .type = .notes }, .{ .name = "B", .type = .notes }, .{ .name = "C", .type = .notes }, .{ .name = "D", .type = .notes } },
    .params = &params,
};

/// A key that is down, or was: how many hold it, and what it became in each zone.
const Key = struct { held: u8 = 0, zones: u8 = 0, pitch: [count]u7 = @splat(0) };
const Member = struct { note: midi.Note, mapping: Key };
members: [64]Member = undefined,
member_count: usize = 0,
keys: [lanes][128]Key = @splat(@splat(.{})),
/// How many keys hold each note of a zone. Only the last one lets go.
sounding: [count][lanes][128]u8 = @splat(@splat(@splat(0))),
since: [count][lanes][128]u64 = @splat(@splat(@splat(0))),
total: [count]usize = @splat(0),
now: u64 = 0,
last: usize = count - 1,
random: u32 = 0x3c6ef372,
/// The zones that something hears, one bit for each. The plan fills it in.
fed: u8 = 0,
/// For the picture: which notes each zone plays, by the keys that began them.
lit: [count][2]Atomic(u64) = @splat(@splat(.init(0))),

/// Audio thread, for a whole block, because notes never run in a loop.
pub fn process(x: *Zones, m: *Module, in: *const Module.Inputs, frames: usize) void {
    for (m.out[0..count]) |*o| o.notes.clear();
    defer x.now += frames;
    if (in.rewired) x.silence(m);
    const lists = in.notes[0..in.note_count];
    var any = false;
    var gestures = false;
    for (lists) |l| {
        any = any or l.count > 0;
        gestures = gestures or l.turns > 0;
    }
    if (any or gestures) for (0..frames) |i| {
        for ([_]bool{ false, true }) |on| for (lists) |l| for (l.slice()) |*n| {
            if (n.frame != i or n.on != on) continue;
            if (n.member.id != 0) x.memberKey(m, n) else if (on) x.press(m, n) else x.lift(m, n);
        };
        // A member may be reassigned later in the same block.
        if (gestures) for (lists) |l| for (l.moves()) |t| {
            if (t.frame != i) continue;
            const key: ?*const Key = if (t.member.id != 0) &x.members[x.find(t.member, t.lane) orelse continue].mapping else if (t.pitch) |pitch| &x.keys[@min(t.lane, lanes - 1)][pitch] else null;
            for (0..count) |z| {
                var y = t;
                if (key) |k| {
                    if (k.zones >> @intCast(z) & 1 == 0) continue;
                    y.pitch = k.pitch[z];
                }
                _ = m.out[z].notes.turn(y);
            }
        };
    };
    if (any or in.rewired) x.show();
}
/// The zones that would play a note, one bit for each.
fn fits(x: *const Zones, m: *const Module, pitch: u7, velocity: u7) u8 {
    var set: u8 = 0;
    for (0..count) |z| {
        if (x.fed >> @intCast(z) & 1 == 0 or m.nearest(at(z, .on)) == 0) continue;
        if (!between(pitch, m.nearest(at(z, .low)), m.nearest(at(z, .high)))) continue;
        if (!between(velocity, m.nearest(at(z, .from)), m.nearest(at(z, .to)))) continue;
        if (moved(pitch, m.nearest(at(z, .shift))) == null) continue;
        set |= @as(u8, 1) << @intCast(z);
    }
    if (@popCount(set) < 2) return set;
    switch (@as(Mode, @fromBackingInt(@intCast(m.nearest(mode))))) {
        .all => return set,
        .first => return set & -%set,
        .turns => {
            var z = x.last;
            while (true) {
                z = (z + 1) % count;
                if (set >> @intCast(z) & 1 != 0) return @as(u8, 1) << @intCast(z);
            }
        },
        .random => {
            var left = x.random % @popCount(set);
            while (left > 0) : (left -= 1) set &= set - 1;
            return set & -%set;
        },
    }
}
/// Either end may be the higher one.
fn between(v: i32, a: i32, b: i32) bool {
    return v >= @min(a, b) and v <= @max(a, b);
}
fn moved(pitch: u7, by: i32) ?u7 {
    return std.math.cast(u7, @as(i32, pitch) + by);
}
fn find(x: *const Zones, member: midi.Mpe.Member, lane: u4) ?usize {
    for (x.members[0..x.member_count], 0..) |*k, i| if (k.note.member == member and k.note.lane == lane) return i;
    return null;
}
fn memberKey(x: *Zones, m: *Module, n: *const midi.Note) void {
    if (n.on) {
        if (x.member_count == x.members.len) return;
        const k = &x.members[x.member_count];
        k.* = .{ .note = n.*, .mapping = .{ .zones = x.fits(m, n.pitch, n.velocity) } };
        x.member_count += 1;
        x.random ^= x.random << 13;
        x.random ^= x.random >> 17;
        x.random ^= x.random << 5;
        for (0..count) |z| if (k.mapping.zones >> @intCast(z) & 1 != 0) {
            const out = &m.out[z].notes;
            if (out.count + x.total[z] + 3 > out.items.len) {
                k.mapping.zones &= ~(@as(u8, 1) << @intCast(z));
                continue;
            }
            var y = n.*;
            y.pitch = moved(n.pitch, m.nearest(at(z, .shift))).?;
            k.mapping.pitch[z] = y.pitch;
            x.last = z;
            x.total[z] += 1;
            _ = out.push(y);
        };
    } else {
        const i = x.find(n.member, n.lane) orelse return;
        const k = &x.members[i].mapping;
        for (0..count) |z| if (k.zones >> @intCast(z) & 1 != 0) {
            var y = n.*;
            y.pitch = k.pitch[z];
            x.total[z] -= 1;
            _ = m.out[z].notes.push(y);
        };
        x.member_count -= 1;
        x.members[i] = x.members[x.member_count];
    }
}
fn press(x: *Zones, m: *Module, n: *const midi.Note) void {
    const lane = @min(n.lane, lanes - 1);
    const k = &x.keys[lane][n.pitch];
    if (k.held == 255) return;
    // Whoever strikes a key that is down already means the same notes.
    if (k.held == 0) {
        k.zones = x.fits(m, n.pitch, n.velocity);
        x.random ^= x.random << 13;
        x.random ^= x.random >> 17;
        x.random ^= x.random << 5;
        for (0..count) |z| if (k.zones >> @intCast(z) & 1 != 0) {
            k.pitch[z] = moved(n.pitch, m.nearest(at(z, .shift))).?;
            x.last = z;
        };
    }
    k.held += 1;
    for (0..count) |z| if (k.zones >> @intCast(z) & 1 != 0) {
        const p = k.pitch[z];
        const c = &x.sounding[z][lane][p];
        const since = &x.since[z][lane][p];
        const out = &m.out[z].notes;
        if (c.* > 0 and since.* == x.now + n.frame) {
            c.* += 1;
            continue;
        }
        // There is always room left to end every note that sounds.
        if (out.count + x.total[z] + 3 > out.items.len or c.* == 255) {
            // With nothing to end here, the key forgets about this zone.
            if (k.held == 1) k.zones &= ~(@as(u8, 1) << @intCast(z)) else c.* +|= 1;
            continue;
        }
        var y = n.*;
        y.pitch = p;
        if (c.* > 0) {
            y.on = false;
            y.velocity = 0;
            _ = out.push(y);
            y = n.*;
            y.pitch = p;
        } else x.total[z] += 1;
        c.* += 1;
        since.* = x.now + n.frame;
        _ = out.push(y);
    };
}
fn lift(x: *Zones, m: *Module, n: *const midi.Note) void {
    const lane = @min(n.lane, lanes - 1);
    const k = &x.keys[lane][n.pitch];
    if (k.held == 0) return;
    k.held -= 1;
    for (0..count) |z| if (k.zones >> @intCast(z) & 1 != 0) {
        const c = &x.sounding[z][lane][k.pitch[z]];
        if (c.* == 0) continue;
        c.* -= 1;
        if (c.* > 0) continue;
        x.total[z] -= 1;
        var y = n.*;
        y.pitch = k.pitch[z];
        _ = m.out[z].notes.push(y);
    };
}
/// Ends everything, because its keys may never hear their own ends.
fn silence(x: *Zones, m: *Module) void {
    while (x.member_count != 0) {
        var n = x.members[x.member_count - 1].note;
        n.on = false;
        n.frame = 0;
        n.velocity = 0;
        x.memberKey(m, &n);
    }
    for (&x.sounding, m.out[0..count], &x.total) |*zone, *o, *total| {
        for (zone, 0..) |*lane, l| for (lane, 0..) |*c, p| if (c.* > 0) {
            c.* = 0;
            _ = o.notes.push(.{ .frame = 0, .on = false, .lane = @intCast(l), .pitch = @intCast(p), .velocity = 0, .drum = l == Track.drum_lane });
        };
        total.* = 0;
    }
    x.keys = @splat(@splat(.{}));
}
fn show(x: *Zones) void {
    var all: [count][2]u64 = @splat(@splat(0));
    for (x.members[0..x.member_count]) |*k| for (&all, 0..) |*w, z| {
        const p = k.note.pitch;
        if (k.mapping.zones >> @intCast(z) & 1 != 0) w[p / 64] |= @as(u64, 1) << @intCast(p % 64);
    };
    for (&x.keys) |*lane| for (lane, 0..) |*k, p| if (k.held > 0) for (&all, 0..) |*w, z| {
        if (k.zones >> @intCast(z) & 1 != 0) w[p / 64] |= @as(u64, 1) << @intCast(p % 64);
    };
    for (&x.lit, &all) |*to, *from| for (to, from) |*a, v| a.store(v, .monotonic);
}

/// The sounds of up to four layers, each with its level and its place.
pub const Blend = struct {
    gains: [count][2]f32 = @splat(@splat(0)),
    fresh: bool = true,

    pub const about: Module.Descriptor = .{
        .name = "Blend",
        .what = "Levels of four layers",
        .words = "mixer layer zones level pan balance",
        .in = &.{ .{ .name = "A", .type = .audio }, .{ .name = "B", .type = .audio }, .{ .name = "C", .type = .audio }, .{ .name = "D", .type = .audio } },
        .out = &.{.{ .name = "Out", .type = .audio }},
        .params = &.{
            .{ .name = "A", .max = 200, .initial = 100 },                .{ .name = "B", .max = 200, .initial = 100 },                .{ .name = "C", .max = 200, .initial = 100 },                .{ .name = "D", .max = 200, .initial = 100 },
            .{ .name = "A PAN", .min = -100, .max = 100, .initial = 0 }, .{ .name = "B PAN", .min = -100, .max = 100, .initial = 0 }, .{ .name = "C PAN", .min = -100, .max = 100, .initial = 0 }, .{ .name = "D PAN", .min = -100, .max = 100, .initial = 0 },
        },
    };
    pub fn process(b: *Blend, m: *Module, in: *const Module.Inputs, from: usize, to: usize) void {
        const reach = 1 - @exp(-1 / (0.005 * m.rate));
        var goal: [count][2]f32 = undefined;
        for (&goal, 0..) |*g, k| {
            const level = m.heard(k) * 0.01;
            const side = m.heard(count + k) * 0.01;
            // In the middle both are as they came.
            g.* = .{ level * @min(1, 1 - side), level * @min(1, 1 + side) };
        }
        if (b.fresh) b.gains = goal;
        b.fresh = false;
        for (from..to) |i| {
            var sum = sig.both(0);
            for (&b.gains, &goal, 0..) |*g, *want, k| {
                for (g, want) |*v, w| v.* += (w - v.*) * reach;
                if (in.count[k] > 0) sum += in.sum(k, i) * sig.Pair{ g[0], g[1] };
            }
            m.out[0].audio.data[0][i] = sum;
        }
    }
};
