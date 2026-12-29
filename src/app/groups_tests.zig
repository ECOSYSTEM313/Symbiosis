const std = @import("std");
const sig = @import("../rack/signal.zig");
const Session = @import("session.zig");
const Groups = Session.Groups;
const Project = @import("project.zig");
const Compare = @import("compare.zig");
const Module = @import("../rack/module.zig");
const Patch = @import("../rack/patch.zig");
const Track = @import("../rack/track.zig");
const Recorder = @import("recorder.zig");
const Label = @import("../rack/label.zig");
const Tape = Module.Tape;
const Pair = sig.Pair;
const bit = Session.bit;
const alloc = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

fn wave(hz: f32, seconds: f32) !*Tape.Sound {
    const x = try alloc.alloc(Pair, @intFromFloat(48000 * seconds));
    for (x, 0..) |*y, i| y.* = sig.both(0.2 * @sin(@as(f32, @floatFromInt(i % 48000)) * hz * 2 * std.math.pi / 48000));
    return .init(alloc, "/nowhere/wave.wav", 48000, x);
}
/// Two empty tracks and so many with a sound each in their first scene, which goes
/// round for a bar.
fn song(many: usize) !*Session {
    const s = try Session.create(alloc, 48000);
    errdefer s.destroy();
    s.stop(0);
    s.engine.tempo.store(120, .monotonic);
    _ = try s.addTrack(.midi);
    for (0..many) |k| {
        const i = try s.addTrack(.audio);
        try s.addSound(.{ .strip = i, .scene = 0 }, try wave(@floatFromInt(200 * (k + 1)), 2));
    }
    return s;
}
/// A song of four sounds, with a return, and the first and the last of them in a
/// group: MIDI, MIDI, the group, two tracks in it, two others and the return.
fn grouped() !*Session {
    const s = try song(4);
    errdefer s.destroy();
    _ = try s.addTrack(.back);
    try equal(2, try Groups.gather(s, bit(2) | bit(5)));
    return s;
}
/// How loud a track is, or the master.
fn level(s: *Session, i: usize, seconds: f32) f32 {
    var buf: [480]Pair = undefined;
    var most: f32 = 0;
    // What came before falls first.
    for (0..150) |_| s.engine.render(&buf);
    for (0..@intFromFloat(seconds * 100)) |_| {
        s.engine.render(&buf);
        const m = s.goal(i);
        most = @max(most, @as(f32, @bitCast(m.level.load(.monotonic))));
    }
    return most;
}
fn cut(s: *const Session) Session.Bits {
    var all: Session.Bits = 0;
    for (s.strips.items, 0..) |*y, i| all |= @as(Session.Bits, @intCast(y.channel.get(4))) << @intCast(i);
    return all;
}
/// The tracks of a group stand behind the one that leads them, nobody leads who
/// belongs to somebody, and the returns are at the end.
pub fn whole(s: *const Session) !void {
    errdefer for (s.strips.items, 0..) |*x, i| std.debug.print("{d}: {t} {d} in {d}\n", .{ i, x.sort(), x.module.id, x.leader });
    var leader: usize = 0;
    var returns = false;
    // Frozen ones that nobody sees stand between the tracks and the returns, each with
    // an audio track of its own that stands for it.
    var below = false;
    for (s.strips.items, 0..) |*x, i| {
        returns = returns or x.sort() == .back;
        try equal(returns, x.sort() == .back);
        below = below or x.under != 0;
        try equal(below and !returns, x.under != 0);
        if (x.under != 0) {
            const k = Groups.awake(s, i);
            try expect(k < i and s.strips.items[k].sort() == .audio and s.strips.items[k].under == 0);
            try equal(i, Groups.below(s, k).?);
        }
        try equal(x.under != 0, x.channel.cold);
        if (x.leader == 0) {
            leader = i;
            try equal(null, Groups.over(s, i));
            continue;
        }
        try expect(!returns and i > leader and x.sort().plays());
        try equal(leader, Groups.over(s, i).?);
    }
    try expect(!Groups.hidden(s, s.open.strip));
}

test "a group stands where the first of its tracks was, and they go through it" {
    const s = try song(4);
    defer s.destroy();
    var ids: [6]u32 = undefined;
    for (&ids, s.strips.items) |*id, *x| id.* = x.module.id;
    s.launchScene(0);
    s.stop(0);
    const before = level(s, s.strips.items.len, 1);
    const g = try Groups.gather(s, bit(2) | bit(5));
    try whole(s);
    try expect(g == 2 and s.open.strip == 2 and s.strips.items.len == 7);
    for ([_]usize{ 0, 1, 3, 5, 6, 4 }, ids) |i, id| try equal(id, s.strips.items[i].module.id);
    for (s.strips.items, 0..) |*x, i| {
        try equal(if (i == 3 or i == 4) s.strips.items[g].module.id else 0, x.leader);
        try equal(if (i == 3 or i == 4) bit(g) else bit(7), s.leads(i));
    }
    try expect(Groups.holds(s, g) and Groups.end(s, g) == 5 and s.strips.items[g].sort() == .group);
    try expect(s.within(3) and s.within(4) and !s.within(g));
    // Nothing has become louder or softer.
    try std.testing.expectApproxEqRel(before, level(s, 7, 1), 0.02);
    var buf: [Label.room + 8]u8 = undefined;
    try std.testing.expectEqualStrings("3 Group", s.title(g, &buf));
    s.strips.items[g].name = .from("Drums");
    try std.testing.expectEqualStrings("Drums", s.title(g, &buf));
    // There are no groups inside of groups, and none of returns.
    const back = try s.addTrack(.back);
    for ([_]Session.Bits{ bit(g), bit(3), bit(3) | bit(5), bit(g) | bit(6) }) |x| try std.testing.expectError(error.Nested, Groups.gather(s, x));
    for ([_]Session.Bits{ 0, bit(back), bit(5) | bit(back), bit(8) }) |x| try std.testing.expectError(error.NoGroup, Groups.gather(s, x));
    try equal(8, s.strips.items.len);
}
test "level, mute and solo of a group count for all of its tracks" {
    const s = try grouped();
    defer s.destroy();
    const master = s.strips.items.len;
    s.launchScene(0);
    s.stop(0);
    s.engine.playing.store(true, .release);
    const full = level(s, 2, 1);
    try expect(full > 0.1);
    s.strips.items[2].channel.set(0, 50);
    try std.testing.expectApproxEqRel(full / 2, level(s, 2, 1), 0.05);
    s.strips.items[2].channel.set(0, 100);
    // They send nothing to a return while the group is mute.
    s.strips.items[3].channel.set(5, 100);
    try expect(level(s, 7, 1) > 0.05);
    s.strips.items[2].channel.set(2, 1);
    s.balance();
    try equal(bit(3) | bit(4), cut(s));
    try expect(level(s, 7, 1) < 0.001 and level(s, 2, 1) < 0.001 and level(s, master, 1) > 0.05);
    s.strips.items[2].channel.set(2, 0);
    s.balance();
    try equal(0, cut(s));
    // Solo of the group is solo of its tracks, and one of them has the group with it.
    for ([_][2]Session.Bits{ .{ bit(2), bit(0) | bit(1) | bit(5) | bit(6) }, .{ bit(3), bit(0) | bit(1) | bit(4) | bit(5) | bit(6) }, .{ bit(5), bit(0) | bit(1) | bit(2) | bit(3) | bit(4) | bit(6) }, .{ bit(2) | bit(4), bit(0) | bit(1) | bit(5) | bit(6) } }) |x| {
        for (s.strips.items, 0..) |*y, i| y.channel.set(3, @intCast(x[0] >> @intCast(i) & 1));
        s.balance();
        try equal(x[1], cut(s));
    }
    // A track with a way of its own belongs to the group all the same.
    for (s.strips.items) |*y| y.channel.set(3, 0);
    s.balance();
    try s.disconnect(.{ .from = s.strips.items[3].channel.id, .output = 0, .to = s.strips.items[2].channel.id, .input = 0 });
    try s.connect(.{ .from = s.strips.items[3].channel.id, .output = 0, .to = s.out.id, .input = 0 });
    s.strips.items[2].channel.set(3, 1);
    s.balance();
    try equal(bit(0) | bit(1) | bit(5) | bit(6), cut(s));
    s.strips.items[2].channel.set(3, 0);
    s.strips.items[2].channel.set(2, 1);
    s.balance();
    try equal(bit(3) | bit(4), cut(s));
}
/// The cables from the channel of a track, but for what it sends to returns.
fn ways(s: *const Session, i: usize) usize {
    var many: usize = 0;
    for (s.patch.cables.items) |c| many += @intFromBool(c.from == s.strips.items[i].channel.id and c.output == 0);
    return many;
}
test "a track in a group keeps what ducks, what records and what somebody has wired" {
    const s = try song(4);
    defer s.destroy();
    // The first ducks the third, the second is recorded by the fourth, and goes
    // through the first as well.
    const squeeze = try s.load(4, .{ .kind = .compressor }, null);
    const duck = Patch.Cable{ .from = s.strips.items[2].channel.id, .output = 0, .to = squeeze.id, .input = 1 };
    try s.connect(duck);
    try Recorder.setSource(s, 5, .{ .track = 3 });
    const tape = for (s.patch.cables.items) |c| {
        if (c.from == s.strips.items[3].channel.id and s.patch.find(c.to).?.kind == .tape) break c;
    } else unreachable;
    const inside = Patch.Cable{ .from = s.strips.items[3].channel.id, .output = 0, .to = s.strips.items[2].channel.id, .input = 0 };
    try s.connect(inside);
    const has = struct {
        fn f(x: *const Session, c: Patch.Cable) bool {
            return for (x.patch.cables.items) |y| {
                if (std.meta.eql(y, c)) break true;
            } else false;
        }
    }.f;
    const g = try Groups.gather(s, bit(2) | bit(3));
    try expect(g == 2 and has(s, duck) and has(s, tape) and has(s, inside));
    try equal(bit(2), s.leads(3));
    try equal(bit(2) | bit(3), s.leads(4));
    // The second one goes away, and its way through the first one stays its own.
    try equal(6, try Groups.move(s, 4, .{ .before = 7 }));
    try whole(s);
    try expect(has(s, duck) and has(s, tape) and has(s, inside));
    // What goes through a mixer of its own goes there in a group too.
    const i = try s.addTrack(.audio);
    const mix = try s.addModule(.mix, 20);
    const c = s.strips.items[i].channel;
    try s.disconnect(.{ .from = c.id, .output = 0, .to = s.out.id, .input = 0 });
    try s.connect(.{ .from = c.id, .output = 0, .to = mix.id, .input = 1 });
    try s.connect(.{ .from = mix.id, .output = 0, .to = s.out.id, .input = 0 });
    const count = s.patch.cables.items.len;
    try equal(4, try Groups.move(s, i, .{ .before = 4, .into = s.strips.items[2].module.id }));
    try equal(count, s.patch.cables.items.len);
    try equal(bit(s.strips.items.len), s.leads(4));
    // Neither does one that nobody hears become loud there.
    const quiet = try s.addTrack(.audio);
    try s.disconnect(.{ .from = s.strips.items[quiet].channel.id, .output = 0, .to = s.out.id, .input = 0 });
    try equal(3, try Groups.move(s, quiet, .{ .before = 3, .into = s.strips.items[2].module.id }));
    try equal(0, ways(s, 3));
    try whole(s);
}
test "a group goes where all of its tracks went, and they go there without it" {
    const s = try song(4);
    defer s.destroy();
    var room: [Session.longest]u32 = undefined;
    const crusher = (try s.load(2, .{ .kind = .crusher }, null)).id;
    for (3..6) |i| try s.pour(i, 2);
    const bus = s.strips.items[2].module;
    const g = try Groups.gather(s, bit(3) | bit(4));
    try expect(g == 3 and s.leads(3) == bit(2) and s.leads(4) == bit(3) and s.leads(5) == bit(3) and s.leads(6) == bit(2));
    for (s.patch.cables.items) |c| if (c.from == s.strips.items[3].channel.id and c.output == 0) try equal(crusher, c.to);
    // Its own effects stand where its tracks meet.
    const filter = (try s.load(3, .{ .kind = .auto_filter }, null)).id;
    try equal(1, s.chain(3, &room).len);
    try equal(filter, s.head(3).id);
    try equal(1, ways(s, 4));
    // The bus cannot go through a group that goes through it.
    const cables = s.patch.cables.items.len;
    try std.testing.expectError(error.GoesRound, Groups.move(s, 2, .{ .before = 4, .into = s.strips.items[3].module.id }));
    try expect(cables == s.patch.cables.items.len and s.strips.items[2].module == bus);
    // Another one comes into it, and goes out again.
    try equal(5, try Groups.move(s, 6, .{ .before = 5, .into = s.strips.items[3].module.id }));
    try whole(s);
    try expect(s.leads(5) == bit(3) and ways(s, 5) == 1 and Groups.end(s, 3) == 7);
    try equal(6, try Groups.move(s, 5, .{ .before = 7 }));
    try whole(s);
    try expect(s.leads(6) == bit(2) and ways(s, 6) == 1 and Groups.end(s, 3) == 6);
    try Groups.dissolve(s, 3);
    try whole(s);
    try equal(6, s.strips.items.len);
    for (3..6) |i| try expect(s.leads(i) == bit(2) and ways(s, i) == 1 and s.strips.items[i].leader == 0);
    try expect(s.patch.find(filter) == null);
}
test "a group goes with its tracks, and the last track stays" {
    const s = try grouped();
    defer s.destroy();
    const modules = s.patch.modules.items.len;
    try s.history.mark(s);
    try s.removeStrip(2);
    try whole(s);
    try expect(s.strips.items.len == 5 and s.patch.modules.items.len == modules - 5);
    try expect(try s.history.undo(s));
    try whole(s);
    try expect(s.strips.items.len == 8 and Groups.end(s, 2) == 5 and s.leads(3) == bit(2) and s.patch.modules.items.len == modules);
    // Only tracks with clips count.
    for ([_]usize{ 6, 5, 1, 0 }) |i| try s.removeStrip(i);
    try expect(s.strips.items.len == 4 and s.strips.items[0].sort() == .group);
    try std.testing.expectError(error.LastTrack, s.removeStrip(0));
    try s.removeStrip(1);
    try std.testing.expectError(error.LastTrack, s.removeStrip(1));
    try std.testing.expectError(error.LastTrack, s.removeStrip(0));
    // Without the group it is a track like any other.
    try Groups.dissolve(s, 0);
    try whole(s);
    try expect(s.strips.items.len == 2 and s.leads(0) == bit(2) and !Groups.holds(s, 0));
}
test "a track can lead others, and goes without them" {
    const s = try song(3);
    defer s.destroy();
    const me = s.strips.items[2].module.id;
    for (3..5) |i| try equal(i, try Groups.move(s, i, .{ .before = i, .into = me }));
    try whole(s);
    try expect(Groups.holds(s, 2) and Groups.end(s, 2) == 5 and s.leads(3) == bit(2) and s.leads(4) == bit(2));
    // It is moved with them, and belongs to nobody else.
    const g = try Groups.gather(s, bit(0));
    try std.testing.expectError(error.Nested, Groups.move(s, 3, .{ .before = 2, .into = s.strips.items[g].module.id }));
    try equal(0, try Groups.move(s, 3, .{ .before = 0 }));
    try whole(s);
    try expect(Groups.end(s, 0) == 3 and s.strips.items[3].sort() == .group and Groups.end(s, 3) == 5);
    s.strips.items[0].channel.set(2, 1);
    s.balance();
    try equal(bit(1) | bit(2), cut(s));
    s.strips.items[0].channel.set(2, 0);
    s.balance();
    // A copy of it leads nobody.
    try Project.copyTrack(alloc, s, 0);
    try whole(s);
    try expect(s.open.strip == 6 and !Groups.holds(s, 6) and Groups.end(s, 0) == 3);
    try s.removeStrip(6);
    try Groups.dissolve(s, 0);
    for (0..3) |i| try expect(!Groups.holds(s, i) and s.leads(i) == bit(6) and ways(s, i) == 1);
    for (1..3) |i| _ = try Groups.move(s, i, .{ .before = i, .into = me });
    try s.removeStrip(0);
    try whole(s);
    for (0..2) |i| try expect(!Groups.holds(s, i) and s.leads(i) == bit(5) and ways(s, i) == 1);
}
test "what hides in a group cannot be open" {
    const s = try grouped();
    defer s.destroy();
    s.pick(4);
    Groups.fold(s, 2, true);
    try expect(s.open.strip == 2 and Groups.hidden(s, 3) and Groups.hidden(s, 4) and !Groups.hidden(s, 2) and !Groups.hidden(s, 5));
    try expect(Groups.shown(s, 4) == 2 and Groups.shown(s, 6) == 6);
    // Folding is no step to take back.
    try s.history.mark(s);
    Groups.fold(s, 2, false);
    try s.history.mark(s);
    try equal(1, s.history.states.items.len);
    s.strips.items[3].name = .from("One");
    s.pick(3);
    try s.history.mark(s);
    Groups.fold(s, 2, true);
    try expect(try s.history.undo(s));
    try expect(s.open.strip == 2 and s.strips.items[2].folded);
    // One that leads nobody has nothing to fold.
    Groups.fold(s, 0, true);
    try expect(!s.strips.items[0].folded);
    // Neither is it open once the one behind it is gone.
    while (s.strips.items.len > 5) {
        s.pick(s.strips.items.len - 1);
        try s.removeStrip(s.strips.items.len - 1);
    }
    try expect(s.open.strip == 2 and s.strips.items[2].folded);
    try whole(s);
    try Groups.dissolve(s, 2);
    try whole(s);
}
test "steps to the side go over what hides" {
    const s = try grouped();
    defer s.destroy();
    for ([_][3]i64{ .{ 1, 1, 2 }, .{ 1, 3, 4 }, .{ 5, -1, 4 }, .{ 0, -3, 0 }, .{ 6, 9, 7 }, .{ 3, 0, 3 } }) |x| try equal(x[2], @as(i64, @intCast(Groups.beside(s, @intCast(x[0]), x[1]))));
    Groups.fold(s, 2, true);
    for ([_][3]i64{ .{ 1, 1, 2 }, .{ 1, 2, 5 }, .{ 1, 3, 6 }, .{ 5, -1, 2 }, .{ 5, -2, 1 }, .{ 2, 1, 5 }, .{ 2, 90, 7 } }) |x| try equal(x[2], @as(i64, @intCast(Groups.beside(s, @intCast(x[0]), x[1]))));
    // Nothing comes behind it.
    _ = try Groups.move(s, 5, .{ .before = 2 });
    _ = try Groups.move(s, 6, .{ .before = 2 });
    try s.removeStrip(7);
    try expect(Groups.folded(s, 4) and Groups.end(s, 4) == s.strips.items.len);
    try equal(4, Groups.beside(s, 4, 1));
    try equal(4, Groups.beside(s, 3, 2));
}
test "where a track is let go of says whether it goes into the group" {
    const s = try grouped();
    defer s.destroy();
    const in = s.strips.items[2].module.id;
    const Gap = Groups.Gap;
    const check = struct {
        fn f(x: *const Session, from: usize, i: usize, share: f32, want: Gap) !void {
            const to = Groups.gap(x, from, i, share);
            try equal(want, to);
            try expect(Groups.fits(x, from, to));
        }
    }.f;
    // Between tracks that are in no group.
    try check(s, 6, 1, 0.2, .{ .before = 1 });
    try check(s, 6, 1, 0.8, .{ .before = 2 });
    // It is beside its neighbors already, so it goes past them.
    for ([_]f32{ 0.1, 0.5, 0.9 }) |share| {
        try check(s, 0, 1, share, .{ .before = 2 });
        try check(s, 1, 0, share, .{ .before = 0 });
        try check(s, 3, 4, share, .{ .before = 5, .into = in });
        try check(s, 4, 3, share, .{ .before = 3, .into = in });
    }
    try check(s, 4, 5, 0.2, .{ .before = 5 });
    // The first half of a group is before it, the other one is its first place.
    try check(s, 0, 2, 0.2, .{ .before = 2 });
    try check(s, 0, 2, 0.8, .{ .before = 3, .into = in });
    for ([_]usize{ 0, 1, 6 }) |from| {
        try check(s, from, 3, 0.2, .{ .before = 3, .into = in });
        try check(s, from, 3, 0.8, .{ .before = 4, .into = in });
        try check(s, from, 4, 0.8, .{ .before = 5, .into = in });
        try check(s, from, 5, 0.2, .{ .before = 5 });
    }
    // Another group goes past the whole of it, and stays where it is over itself.
    const other = try Groups.gather(s, bit(6));
    try equal(6, other);
    for ([_]usize{ 2, 3 }, [_]f32{ 0.9, 0.4 }) |i, share| try check(s, other, i, share, .{ .before = 2 });
    for ([_]usize{ 3, 4 }, [_]f32{ 0.6, 0.1 }) |i, share| try check(s, other, i, share, .{ .before = 5 });
    try check(s, other, 7, 0.9, .{ .before = 6 });
    try check(s, other, 5, 0.9, .{ .before = 5 });
    // The middle of a folded one is its last place.
    Groups.fold(s, 2, true);
    try check(s, 0, 2, 0.1, .{ .before = 2 });
    try check(s, 0, 2, 0.5, .{ .before = 5, .into = in });
    try check(s, 0, 2, 0.9, .{ .before = 5 });
    try check(s, other, 2, 0.4, .{ .before = 2 });
    try check(s, other, 2, 0.6, .{ .before = 5 });
    // Two groups side by side change places.
    _ = try Groups.move(s, 5, .{ .before = 0 });
    try expect(Groups.end(s, 3) == 6 and Groups.end(s, 6) == 8);
    for ([_]f32{ 0.1, 0.9 }) |share| {
        try check(s, 6, 3, share, .{ .before = 3 });
        try check(s, 3, 7, share, .{ .before = 8 });
    }
    try equal(5, try Groups.move(s, 0, .{ .before = 6 }));
    Groups.fold(s, 2, true);
    // Wherever it is, there is a place for it.
    for (0..2) |k| {
        Groups.fold(s, 2, k == 0);
        for (0..Groups.tracks(s)) |from| for (0..Groups.tracks(s)) |i| for (0..11) |n| {
            const to = Groups.gap(s, from, i, @as(f32, @floatFromInt(n)) / 10);
            errdefer std.debug.print("{d} over {d} at {d}: {any}\n", .{ from, i, n, to });
            try expect(Groups.fits(s, from, to));
        };
    }
    // Returns only go to other returns.
    const back = try s.addTrack(.back);
    try expect(Groups.fits(s, back, Groups.gap(s, back, back - 1, 0.2)));
    try expect(!Groups.fits(s, back, Groups.gap(s, back, 3, 0.8)) and !Groups.fits(s, 0, Groups.gap(s, 0, back, 0.8)));
}
test "what a group has on the timeline comes in pieces that no clip crosses" {
    const s = try grouped();
    defer s.destroy();
    const Timeline = Session.Timeline;
    const bar = Timeline.bar;
    const check = struct {
        fn f(x: *const Session, i: usize, want: []const [2]i64) !void {
            var all = Groups.Pieces.of(x, i);
            for (want) |w| try equal(w, all.step().?);
            try equal(null, all.step());
            try equal(null, all.step());
        }
    }.f;
    try check(s, 2, &.{});
    const c = s.at(.{ .strip = 3, .scene = 0 }).?;
    for ([_][3]i64{ .{ 3, 0, 2 }, .{ 3, 4, 2 }, .{ 4, 1, 1 }, .{ 4, 2, 1 }, .{ 4, 5, 2 }, .{ 3, 6, 2 }, .{ 5, 3, 1 } }) |x| _ = try Timeline.add(s, @intCast(x[0]), x[1] * bar, c, x[2] * bar);
    // One behind the other are two, and what lies over the edge of both keeps them
    // together.
    try check(s, 2, &.{ .{ 0, 2 * bar }, .{ 2 * bar, 3 * bar }, .{ 4 * bar, 8 * bar } });
    try check(s, 5, &.{.{ 3 * bar, 4 * bar }});
    // A track that leads others has clips of its own.
    try Groups.dissolve(s, 2);
    _ = try Groups.move(s, 3, .{ .before = 3, .into = s.strips.items[2].module.id });
    _ = try Timeline.add(s, 2, 9 * bar, c, bar);
    try check(s, 2, &.{ .{ 0, 2 * bar }, .{ 2 * bar, 3 * bar }, .{ 4 * bar, 8 * bar }, .{ 9 * bar, 10 * bar } });
}
test "a click on a group launches and stops the clips of all its tracks" {
    const s = try grouped();
    defer s.destroy();
    try s.addSound(.{ .strip = 3, .scene = 1 }, try wave(300, 2));
    try s.newClip(.{ .strip = 0, .scene = 1 });
    s.stopAll();
    s.launch(.{ .strip = 5, .scene = 0 });
    try s.press(.{ .strip = 2, .scene = 1 });
    const launched = struct {
        fn f(x: *const Session, want: [7]?usize) !void {
            for (x.strips.items[0..7], want) |*y, w| try equal(w, y.launched);
        }
    }.f;
    try launched(s, .{ null, null, null, 1, null, 0, null });
    try s.press(.{ .strip = 2, .scene = 0 });
    try launched(s, .{ null, null, null, 0, 0, 0, null });
    // One of them alone, and an empty place of the group for silence.
    try s.press(.{ .strip = 3, .scene = 1 });
    try launched(s, .{ null, null, null, 1, 0, 0, null });
    try s.press(.{ .strip = 2, .scene = 3 });
    try launched(s, .{ null, null, null, null, null, 0, null });
    // A row launches each of them once, whoever leads.
    s.launchScene(0);
    try launched(s, .{ 0, null, null, 0, 0, 0, 0 });
    Groups.stop(s, 2);
    try launched(s, .{ 0, null, null, null, null, 0, 0 });
    // There are no clips on it.
    try std.testing.expectError(error.NoGroupClips, s.newClip(.{ .strip = 2, .scene = 0 }));
    try std.testing.expectError(error.NoGroupClips, s.moveClip(.{ .strip = 3, .scene = 0 }, .{ .strip = 2, .scene = 0 }));
    try std.testing.expectError(error.NoGroupClips, s.putClip(.{ .strip = 2, .scene = 0 }, s.at(.{ .strip = 3, .scene = 0 }).?));
}
test "a copy of a track stays in its group, and a group is copied as a whole" {
    const s = try grouped();
    defer s.destroy();
    // The first track of the group goes through the second, which it ducks as well.
    const squeeze = try s.load(4, .{ .kind = .compressor }, null);
    try s.connect(.{ .from = s.strips.items[3].channel.id, .output = 0, .to = squeeze.id, .input = 1 });
    const crusher = (try s.load(2, .{ .kind = .crusher }, null)).id;
    s.strips.items[2].name = .from("Drums");
    s.strips.items[3].stem = .drums;
    // A clip of the group's track moves the level of the group.
    const c = &s.strips.items[3].clips[0].?.body.sound;
    const w = c.curves.place(.{ .id = s.strips.items[2].channel.id, .index = 0 }, false).?;
    try expect(c.curves.put(w, &.{.{ .at = 0, .value = 4000, .wheel = w }}));
    try Project.copyTrack(alloc, s, 3);
    try whole(s);
    try expect(s.open.strip == 4 and s.strips.items.len == 9 and Groups.end(s, 2) == 6);
    try expect(s.leads(4) == bit(2) and ways(s, 4) == 2 and s.strips.items[4].stem == .drums);
    // Both have the same group, so the copy moves the same fader.
    try expect(s.strips.items[4].clips[0].?.lanes().turnsIn(s.strips.items[2].channel.id));
    try s.removeStrip(4);

    try s.history.mark(s);
    const cables = s.patch.cables.items.len;
    try Project.copyTrack(alloc, s, 2);
    try whole(s);
    try expect(s.strips.items.len == 11 and s.open.strip == 7 and Groups.end(s, 7) == 10 and s.strips.items[7].sort() == .group);
    try std.testing.expectEqualStrings("Drums", s.strips.items[7].name.text());
    var room: [Session.longest]u32 = undefined;
    try expect(s.chain(7, &room).len == 1 and s.chain(7, &room)[0] != crusher);
    // The copies go through the copy, and duck each other.
    try expect(s.leads(8) == bit(7) and s.leads(9) == bit(7) and s.leads(7) == bit(11) and s.leads(3) == bit(2) and ways(s, 8) == 2 and ways(s, 9) == 1);
    const twin = s.chain(9, &room)[0];
    try expect(for (s.patch.cables.items) |x| {
        if (x.from == s.strips.items[8].channel.id and x.to == twin and x.input == 1) break true;
    } else false);
    try expect(s.strips.items[8].clips[0].?.lanes().turnsIn(s.strips.items[7].channel.id) and !s.strips.items[8].clips[0].?.lanes().turnsIn(s.strips.items[2].channel.id));
    // Three up to the channels of the tracks and one that ducks, two into the group,
    // two behind that, and three to the return.
    try equal(11, s.patch.cables.items.len - cables);
    try expect(try s.history.undo(s));
    try whole(s);
    try equal(8, s.strips.items.len);
    // Not a part of it if there is no room for all.
    while (s.strips.items.len < Session.max_strips - 2) _ = try s.addTrack(.audio);
    try std.testing.expectError(error.TooManyTracks, Project.copyTrack(alloc, s, 2));
    try equal(Session.max_strips - 2, s.strips.items.len);
}
/// The same project from its text.
fn again(s: *const Session) !*Session {
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    return Project.read(alloc, 48000, text);
}
test "a project keeps its groups, and older programs only miss what they do not know" {
    const s = try grouped();
    defer s.destroy();
    const version = struct {
        fn f(x: *const Session) !u8 {
            const text = try Project.write(alloc, x);
            defer alloc.free(text);
            const word = "{\"symbiosis\":";
            try expect(std.mem.startsWith(u8, text, word));
            return text[word.len];
        }
    }.f;
    s.strips.items[3].stem = .voice;
    s.strips.items[2].folded = true;
    s.strips.items[2].channel.set(2, 1);
    s.balance();
    s.open.strip = 2;
    try equal('7', try version(s));
    {
        const t = try again(s);
        defer t.destroy();
        try whole(t);
        try expect(t.strips.items[2].sort() == .group and Groups.end(t, 2) == 5 and t.strips.items[2].folded and t.strips.items[3].stem == .voice and t.strips.items[4].stem == null);
        try equal(cut(s), cut(t));
        for (0..8) |i| try equal(s.leads(i), t.leads(i));
    }
    // Tracks that a track leads are nothing that an older program could trip over.
    const me = s.strips.items[1].module.id;
    try Groups.dissolve(s, 2);
    _ = try Groups.move(s, 2, .{ .before = 2, .into = me });
    try equal('5', try version(s));
    const t = try again(s);
    defer t.destroy();
    try expect(Groups.over(t, 2) == 1 and Groups.end(t, 1) == 3);
}
test "the last of all tracks there can be is a track like any other" {
    const s = try song(2);
    defer s.destroy();
    const version = struct {
        fn f(x: *const Session) ![]const u8 {
            const text = try Project.write(alloc, x);
            defer alloc.free(text);
            if (std.mem.startsWith(u8, text, "{\"symbiosis\":25,")) return "wide";
            return if (std.mem.startsWith(u8, text, "{\"symbiosis\":8,")) "newer" else "older";
        }
    }.f;
    for (0..2) |_| _ = try s.addTrack(.back);
    while (s.strips.items.len < 16) _ = try s.addTrack(.audio);
    try std.testing.expectEqualStrings("older", try version(s));
    while (s.strips.items.len < 24) _ = try s.addTrack(.audio);
    try std.testing.expectEqualStrings("newer", try version(s));
    while (s.strips.items.len < Session.max_strips - 1) _ = try s.addTrack(if (s.strips.items.len % 2 == 0) .midi else .audio);
    try std.testing.expectEqualStrings("wide", try version(s));
    const n = Session.max_strips;
    // The last four before the returns go into a group, and with that it is full.
    const g = try Groups.gather(s, bit(n - 4) | bit(n - 5) | bit(n - 6) | bit(n - 7));
    try expect(g == n - 7 and s.strips.items.len == n);
    for ([_]Session.Kind{ .midi, .audio, .group, .back }) |kind| try std.testing.expectError(error.TooManyTracks, s.addTrack(kind));
    try std.testing.expectError(error.TooManyTracks, Groups.gather(s, bit(0)));
    try whole(s);
    // Each of them has a number and a row of its own.
    var numbers: Session.Bits = 0;
    for (s.strips.items) |*x| numbers |= bit(x.number);
    try equal(bit(n) - 1, numbers);
    // It is heard through its group, and its solo silences all others.
    const i: usize = if (s.strips.items[n - 3].sort() == .audio) n - 3 else n - 4;
    try s.addSound(.{ .strip = i, .scene = 0 }, try wave(500, 2));
    s.launchScene(0);
    s.engine.playing.store(true, .release);
    try expect(level(s, i, 1) > 0.05 and level(s, g, 1) > 0.05);
    s.strips.items[i].channel.set(3, 1);
    s.balance();
    try equal(bit(n - 2) - 1 & ~(bit(i) | bit(g)), cut(s));
    try expect(level(s, n, 1) > 0.05);
    s.strips.items[g].channel.set(2, 1);
    s.balance();
    try expect(level(s, n, 1) < 0.001);
    const t = try again(s);
    defer t.destroy();
    try whole(t);
    try expect(t.strips.items.len == n and Groups.end(t, g) == n - 2);
    try equal(cut(s), cut(t));
}
test "groups that cannot be are taken apart when a project is read" {
    const s = try grouped();
    defer s.destroy();
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    var room: [64]u8 = undefined;
    const into = try std.fmt.bufPrint(&room, "\"into\":{d}", .{s.strips.items[2].module.id});
    try equal(2, std.mem.count(u8, text, into));
    // Nobody has this number, the track itself, one that stands behind it, the
    // return, and a track that belongs to somebody.
    for ([_]u32{ 9999, s.strips.items[3].module.id, s.strips.items[5].module.id, s.strips.items[7].module.id, s.strips.items[4].module.id }) |id| {
        var other: [64]u8 = undefined;
        const at = std.mem.find(u8, text, into).?;
        const wrong = try std.mem.concat(alloc, u8, &.{ text[0..at], try std.fmt.bufPrint(&other, "\"into\":{d}", .{id}), text[at + into.len ..] });
        defer alloc.free(wrong);
        const t = try Project.read(alloc, 48000, wrong);
        defer t.destroy();
        try whole(t);
        // The second one has lost its place behind the group.
        for (t.strips.items) |*x| try equal(0, x.leader);
    }
    // A track that says it is a group.
    const at = std.mem.find(u8, text, "\"group\":false").?;
    const wrong = try std.mem.concat(alloc, u8, &.{ text[0..at], "\"group\":true", text[at + 13 ..] });
    defer alloc.free(wrong);
    try std.testing.expectError(error.NotAProject, Project.read(alloc, 48000, wrong));
}
test "what has become of the groups is said in words" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try song(3);
    defer s.destroy();
    s.strips.items[2].name = .from("One");
    const tell = struct {
        fn f(in: std.mem.Allocator, old: []const u8, x: *const Session, brief: []const u8, lines: []const [2][]const u8) !void {
            const p = try Compare.read(in, old);
            const q = try Compare.read(in, try Project.sketch(in, x));
            const report = try Compare.compare(in, &p, &q);
            errdefer for (report.lines) |l| std.debug.print("{s} | {s}\n", .{ l.name, l.text });
            try std.testing.expectEqualStrings(brief, report.brief);
            try equal(lines.len, report.lines.len);
            for (report.lines, lines) |l, want| {
                try std.testing.expectEqualStrings(want[0], l.name);
                try std.testing.expectEqualStrings(want[1], l.text);
            }
        }
    }.f;
    const first = try Project.sketch(a, s);
    const g = try Groups.gather(s, bit(2) | bit(4));
    s.strips.items[g].name = .from("Drums");
    s.strips.items[3].stem = .drums;
    try tell(a, first, s, "New track Drums, groups", &.{ .{ "One", "It is in Drums now" }, .{ "One", "Its role is drums now" }, .{ "Audio", "It is in Drums now" }, .{ "Drums", "The track is new" } });
    const second = try Project.sketch(a, s);
    Groups.fold(s, g, true);
    try tell(a, second, s, Compare.nothing, &.{});
    _ = try Groups.move(s, 3, .{ .before = 2 });
    s.strips.items[2].stem = null;
    try tell(a, second, s, "Groups", &.{ .{ "One", "It is not in Drums any more" }, .{ "One", "It has no role any more" } });
    try Groups.dissolve(s, 3);
    try tell(a, second, s, "Drums gone, groups", &.{ .{ "Drums", "The track is gone" }, .{ "One", "It is not in Drums any more" }, .{ "One", "It has no role any more" }, .{ "Audio", "It is not in Drums any more" } });
}
fn sketch(s: *const Session) ![]u8 {
    return Project.sketch(alloc, s);
}
test "whatever is grouped, moved, copied and taken apart, the groups stay whole" {
    var random = std.Random.DefaultPrng.init(31);
    const r = random.random();
    var buf: [256]Pair = undefined;
    var done: [4]usize = @splat(0);
    for (0..8) |_| {
        const s = try song(3);
        defer s.destroy();
        var texts: std.ArrayList([]u8) = .empty;
        defer {
            for (texts.items) |t| alloc.free(t);
            texts.deinit(alloc);
        }
        try s.history.mark(s);
        try texts.append(alloc, try sketch(s));
        for (0..120) |n| {
            const many = s.strips.items.len;
            const i = r.uintLessThan(usize, many);
            switch (r.uintLessThan(u32, 18)) {
                0, 1, 2 => {
                    var which: Session.Bits = 0;
                    for (0..r.intRangeAtMost(usize, 1, 3)) |_| which |= bit(r.uintLessThan(usize, many));
                    if (Groups.gather(s, which)) |g| {
                        done[0] += 1;
                        try expect(s.strips.items[g].sort() == .group and Groups.end(s, g) == g + 1 + @popCount(which) and s.open.strip == g);
                    } else |e| try expect(e == error.Nested or e == error.NoGroup or e == error.TooManyTracks);
                },
                3, 4 => if (Groups.holds(s, i)) {
                    try Groups.dissolve(s, i);
                    done[1] += 1;
                },
                5, 6, 7, 8, 9 => {
                    const into = if (r.boolean()) null else r.uintLessThan(usize, many);
                    const to = Groups.Gap{ .before = if (into) |k| r.intRangeAtMost(usize, k + 1, Groups.end(s, k)) else r.uintAtMost(usize, many), .into = if (into) |k| s.strips.items[k].module.id else 0 };
                    const me = s.strips.items[i].module;
                    const open = s.strip().module;
                    const long = Groups.end(s, i) - i;
                    if (Groups.move(s, i, to)) |k| {
                        done[2] += 1;
                        try expect(s.strips.items[k].module == me and s.strips.items[k].leader == to.into and (s.strip().module == open or s.strip().folded));
                        try expect(Groups.end(s, k) - k == long);
                    } else |e| try expect(e == error.Nested or e == error.GoesRound);
                },
                10 => s.removeStrip(i) catch |e| try expect(e == error.LastTrack),
                11 => if (s.patch.modules.items.len < 200) {
                    if (Project.copyTrack(alloc, s, i)) |_| {
                        done[3] += 1;
                    } else |e| try expect(e == error.NoCopy or e == error.TooManyTracks);
                },
                12 => _ = s.addTrack(r.enumValue(Session.Kind)) catch |e| try expect(e == error.TooManyReturns or e == error.TooManyTracks),
                13, 14 => _ = try s.load(i, .{ .kind = ([_]Module.Kind{ .echo, .eq8, .crusher, .auto_filter })[r.uintLessThan(usize, 4)] }, null),
                15 => {
                    s.strips.items[i].channel.set(2, @intFromBool(r.boolean()));
                    s.strips.items[i].channel.set(3, @intFromBool(r.boolean()));
                    s.balance();
                },
                16 => Groups.fold(s, i, r.boolean()),
                else => try s.press(.{ .strip = i, .scene = r.uintLessThan(usize, 2) }),
            }
            try whole(s);
            for (s.strips.items, 0..) |*x, k| {
                // All of it is heard, and what belongs to a group goes through it.
                const to = s.leads(k);
                try expect(to != 0 and s.path(k) & bit(s.strips.items.len) != 0 and ways(s, k) == @popCount(to));
                if (Groups.over(s, k)) |g| try equal(bit(g), to) else if (x.sort() != .back) try equal(bit(s.strips.items.len), to);
                if (x.sort() == .back) try equal(0, x.channel.get(4));
            }
            s.engine.render(&buf);
            for (buf) |x| try expect(@reduce(.And, @abs(x) < sig.both(10)));
            const before = s.history.states.items[s.history.now];
            try s.history.mark(s);
            const now = s.history.now;
            if (s.history.states.items[now] != before) {
                while (texts.items.len > now) alloc.free(texts.pop().?);
                try texts.append(alloc, try sketch(s));
            }
            if (n % 8 == 7) {
                var gone: usize = 0;
                for (0..r.intRangeAtMost(usize, 1, 6)) |_| gone += @intFromBool(try s.history.undo(s));
                try whole(s);
                const text = try sketch(s);
                defer alloc.free(text);
                try std.testing.expectEqualStrings(texts.items[now - gone], text);
                for (0..r.uintAtMost(usize, gone)) |_| try expect(try s.history.redo(s));
                try whole(s);
            }
            if (n % 30 == 29) {
                const t = try again(s);
                defer t.destroy();
                try whole(t);
                const one = try sketch(s);
                defer alloc.free(one);
                const two = try sketch(t);
                defer alloc.free(two);
                try std.testing.expectEqualStrings(one, two);
            }
            s.engine.collect();
        }
    }
    errdefer std.debug.print("{any}\n", .{done});
    for (done) |n| try expect(n > 10);
}
