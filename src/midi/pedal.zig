//! A pedal holds the notes whose keys have come up, until it comes up itself.
const std = @import("std");
const flow = @import("flow.zig");
const Note = flow.Note;
const Notes = flow.Notes;
const Pedal = @This();

down: [flow.lanes]bool = @splat(false),
/// Notes that only the pedal still holds, one bit each.
kept: [flow.lanes]u128 = @splat(0),
/// Sustain must remember the actual member and release velocity.
members: [64]Note = undefined,
count: usize = 0,
/// How many more notes fit into this block.
spare: usize = 0,

/// Goes through one block, whose notes and wheels are in the order of time.
pub fn process(p: *Pedal, n: *Notes) void {
    const moves = for (n.moves()) |*t| {
        if (t.number == flow.pedal) break true;
    } else false;
    if (!moves and !p.holds()) return;
    const old = n.*;
    const notes = old.slice();
    const turns = old.moves();
    n.count = 0;
    p.spare = n.items.len - notes.len;
    // Those that found no room in the block before.
    for (0..flow.lanes) |lane| if (!p.down[lane]) p.let(n, 0, @intCast(lane));
    var i: usize = 0;
    var k: usize = 0;
    while (i < notes.len or k < turns.len) {
        const frame = @min(if (i < notes.len) notes[i].frame else std.math.maxInt(u16), if (k < turns.len) turns[k].frame else std.math.maxInt(u16));
        var end = i;
        while (end < notes.len and notes[end].frame <= frame) end += 1;
        // Within a frame, keys come up before the pedal moves and go down after it.
        for (notes[i..end]) |*x| if (!x.on) p.lift(n, x);
        while (k < turns.len and turns[k].frame <= frame) : (k += 1) if (turns[k].number == flow.pedal) {
            const lane: u2 = @intCast(turns[k].lane);
            p.down[lane] = turns[k].value >= 0.5;
            if (!p.down[lane]) p.let(n, frame, lane);
        };
        for (notes[i..end]) |*x| if (x.on) p.strike(n, x);
        i = end;
    }
}
fn holds(p: *const Pedal) bool {
    if (p.count != 0) return true;
    for (p.down, p.kept) |down, kept| if (down or kept != 0) return true;
    return false;
}
/// Whether a note sounds although its key is up.
pub fn keeps(p: *const Pedal, lane: usize, pitch: usize) bool {
    return p.kept[lane] >> @intCast(pitch) & 1 != 0;
}
fn bit(x: *const Note) u128 {
    return @as(u128, 1) << x.pitch;
}
fn lift(p: *Pedal, n: *Notes, x: *const Note) void {
    if (!p.down[x.lane]) {
        _ = n.push(x.*);
        return;
    }
    if (x.member.id != 0) {
        if (p.count == p.members.len) {
            _ = n.push(x.*);
            return;
        }
        p.members[p.count] = x.*;
        p.count += 1;
        p.spare += 1;
        return;
    }
    p.kept[x.lane] |= bit(x);
    p.spare += 1;
}
fn strike(p: *Pedal, n: *Notes, x: *const Note) void {
    if (x.member.id != 0) {
        // Reusing an MPE channel must not bend a sustained note.
        for (p.members[0..p.count], 0..) |m, i| if (m.lane == x.lane and m.member.channel == x.member.channel) {
            p.freeMember(n, x.frame, i);
            if (p.spare == 0) return;
            p.spare -= 1;
            break;
        };
        _ = n.push(x.*);
        return;
    }
    if (p.kept[x.lane] & bit(x) != 0) {
        // It has to end before it can begin again.
        p.kept[x.lane] &= ~bit(x);
        stop(n, x.frame, @intCast(x.lane), x.pitch);
        if (p.spare == 0) return;
        p.spare -= 1;
    }
    _ = n.push(x.*);
}
fn freeMember(p: *Pedal, n: *Notes, frame: u16, i: usize) void {
    var m = p.members[i];
    m.frame = frame;
    _ = n.push(m);
    p.count -= 1;
    p.members[i] = p.members[p.count];
}
/// The pedal comes up.
fn let(p: *Pedal, n: *Notes, frame: u16, lane: u2) void {
    var i = p.count;
    while (i > 0 and p.spare > 0) {
        i -= 1;
        if (p.members[i].lane != lane) continue;
        p.freeMember(n, frame, i);
        p.spare -= 1;
    }
    while (p.kept[lane] != 0 and p.spare > 0) : (p.spare -= 1) {
        stop(n, frame, lane, @intCast(@ctz(p.kept[lane])));
        p.kept[lane] &= p.kept[lane] - 1;
    }
}
fn stop(n: *Notes, frame: u16, lane: u2, pitch: u7) void {
    _ = n.push(.{ .frame = frame, .on = false, .lane = lane, .pitch = pitch, .velocity = 0, .drum = lane == flow.lanes - 1 });
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
fn play(p: *Pedal, notes: []const struct { u16, bool, u4, u7 }, feet: []const struct { u16, u4, f32 }) Notes {
    var n = Notes{};
    for (notes) |x| _ = n.push(.{ .frame = x[0], .on = x[1], .lane = x[2], .pitch = x[3], .velocity = 90, .drum = x[2] == 3 });
    for (feet) |x| _ = n.turn(.{ .frame = x[0], .lane = x[1], .number = flow.pedal, .value = x[2] });
    p.process(&n);
    return n;
}
fn heard(n: *const Notes, want: []const struct { u16, bool, u4, u7 }) !void {
    errdefer for (n.slice()) |x| std.debug.print("{any}\n", .{x});
    try equal(want.len, n.count);
    for (want, n.slice()) |w, x| try expect(w[0] == x.frame and w[1] == x.on and w[2] == x.lane and w[3] == x.pitch and x.drum == (x.lane == 3));
}
test "a pedal holds the notes of its lane until it comes up" {
    var p = Pedal{};
    try heard(&play(&p, &.{ .{ 1, true, 0, 60 }, .{ 5, false, 0, 60 } }, &.{}), &.{ .{ 1, true, 0, 60 }, .{ 5, false, 0, 60 } });
    try heard(&play(&p, &.{ .{ 1, true, 0, 60 }, .{ 2, true, 1, 60 }, .{ 5, false, 0, 60 }, .{ 6, false, 1, 60 } }, &.{.{ 3, 0, 1 }}), &.{ .{ 1, true, 0, 60 }, .{ 2, true, 1, 60 }, .{ 6, false, 1, 60 } });
    // Half way up it still holds.
    try heard(&play(&p, &.{}, &.{.{ 3, 0, 0.6 }}), &.{});
    // Struck again it begins anew, and a key that is down needs no pedal.
    try heard(&play(&p, &.{ .{ 7, true, 0, 60 }, .{ 9, true, 0, 62 }, .{ 10, false, 0, 62 } }, &.{}), &.{ .{ 7, false, 0, 60 }, .{ 7, true, 0, 60 }, .{ 9, true, 0, 62 } });
    try expect(p.keeps(0, 62) and !p.keeps(0, 60) and !p.keeps(1, 62));
    try heard(&play(&p, &.{}, &.{.{ 12, 0, 0.4 }}), &.{.{ 12, false, 0, 62 }});
    try heard(&play(&p, &.{.{ 1, false, 0, 60 }}, &.{}), &.{.{ 1, false, 0, 60 }});
    // What happens on one frame: a key that comes up with the pedal is not held.
    try heard(&play(&p, &.{ .{ 0, true, 3, 40 }, .{ 9, false, 3, 40 } }, &.{.{ 9, 3, 1 }}), &.{ .{ 0, true, 3, 40 }, .{ 9, false, 3, 40 } });
    // The pedal makes way for the next chord.
    try heard(&play(&p, &.{ .{ 1, true, 3, 41 }, .{ 2, false, 3, 41 }, .{ 9, true, 3, 41 } }, &.{ .{ 9, 3, 0 }, .{ 9, 3, 1 } }), &.{ .{ 1, true, 3, 41 }, .{ 9, false, 3, 41 }, .{ 9, true, 3, 41 } });
    try expect(!p.keeps(3, 41));
}
test "whatever feet and hands do, every note ends once, and none too early" {
    var prng = std.Random.DefaultPrng.init(5);
    const r = prng.random();
    for (0..60) |round| {
        var p = Pedal{};
        // As the hands have it, and as it sounds.
        var keys: [4][128]bool = @splat(@splat(false));
        var sounds: [4][128]bool = @splat(@splat(false));
        var feet: [4]bool = @splat(false);
        const busy = round % 3 == 0;
        for (0..80) |b| {
            var n = Notes{};
            const last = b == 79;
            var frame: u16 = 0;
            if (last) for (&keys, 0..) |*lane, i| for (lane, 0..) |*k, pitch| if (k.*) {
                k.* = false;
                if (!n.push(.{ .frame = 0, .on = false, .lane = @intCast(i), .pitch = @intCast(pitch), .velocity = 0, .drum = i == 3 })) k.* = true;
            };
            if (!last) while (frame < 64 and n.count < 250) : (frame += r.uintLessThan(u16, if (busy) 2 else 9)) {
                const lane = r.uintLessThan(u2, 3);
                const pitch = r.uintLessThan(u7, if (busy) 127 else 20);
                if (r.uintLessThan(u8, if (busy) 60 else 5) == 0) {
                    feet[lane] = !feet[lane];
                    if (!n.turn(.{ .frame = frame, .lane = lane, .number = flow.pedal, .value = if (feet[lane]) 1 else 0 })) feet[lane] = !feet[lane];
                } else {
                    const k = &keys[lane][pitch];
                    // No key ends on the frame on which it begins.
                    const fresh = for (n.slice()) |*x| {
                        if (x.lane == lane and x.pitch == pitch and x.frame == frame) break true;
                    } else false;
                    if (fresh) continue;
                    k.* = !k.*;
                    _ = n.push(.{ .frame = frame, .on = k.*, .lane = lane, .pitch = pitch, .velocity = 1, .drum = false });
                }
            };
            if (last) for (&feet, 0..) |*f, lane| {
                f.* = false;
                _ = n.turn(.{ .frame = 1, .lane = @intCast(lane), .number = flow.pedal, .value = 0 });
            };
            p.process(&n);
            for (n.slice(), 0..) |*x, i| {
                try expect(i == 0 or n.items[i - 1].frame <= x.frame);
                const s = &sounds[x.lane][x.pitch];
                // Nothing begins twice or ends twice, but for a block without room.
                try expect(s.* != x.on or n.count == n.items.len);
                s.* = x.on;
            }
            if (n.count == n.items.len) continue;
            for (keys, sounds, feet, 0..) |lane, sound, foot, i| for (lane, sound, 0..) |k, s, pitch| {
                try expect(if (k) s else !s or foot and p.keeps(i, pitch));
            };
        }
        for (0..20) |_| {
            var n = Notes{};
            p.process(&n);
            for (n.slice()) |*x| sounds[x.lane][x.pitch] = x.on;
        }
        for (keys, sounds) |lane, sound| for (lane, sound) |k, s| try expect(k or !s);
        try expect(!p.holds());
    }
}
