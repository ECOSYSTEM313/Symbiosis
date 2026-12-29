const std = @import("std");
const Ui = @import("../ui.zig");
const Test = @import("tests.zig").Test;
const Project = @import("../project.zig");
const Session = @import("../session.zig");
const Track = @import("../../rack/track.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const alloc = std.testing.allocator;

fn action(p: Ui.Favorites.Press) Ui.Action {
    return .{ .favorites = p };
}

fn setup() !Test {
    const t = try Test.init();
    errdefer t.deinit();
    t.ui.screen.resize(1000, 640);
    const c = &t.s.slot().?.clip;
    c.sequencer = false;
    for ([_]u7{ 67, 60, 64 }, [_]u7{ 80, 100, 92 }) |pitch, velocity| try expect(c.add(.{ .lane = 0, .start = 0, .length = 240, .pitch = pitch, .velocity = velocity, .marked = true }));
    t.ui.unroll(t.s, true);
    try t.click(action(.toggle));
    try expect(Ui.Favorites.visible(t.ui, t.s));
    return t;
}

test "favorites store eight selected voicings, insert a chord and restore the bank from disk" {
    const t = try setup();
    defer t.deinit();
    const s = t.s;
    const c = &s.slot().?.clip;
    for (0..8) |i| {
        try t.click(action(.{ .mode = .store }));
        try t.click(action(.{ .pad = @intCast(i) }));
        const pad = &c.favorites.pads[i];
        try equal(3, pad.count);
        try std.testing.expectEqualSlices(u7, &.{ 60, 64, 67 }, pad.pitches[0..3]);
        try std.testing.expectEqualSlices(u7, &.{ 100, 92, 80 }, pad.velocities[0..3]);
    }
    try t.click(action(.live));
    try t.click(action(.sequence));
    try expect(c.favorites.on and c.favorites.sequence);
    t.ui.roll.at = 480;
    try t.click(action(.{ .mode = .write }));
    try t.click(action(.{ .pad = 7 }));
    try equal(6, c.count);
    try equal(480, c.played[3].start);
    try expect(c.played[3].marked and !c.played[0].marked);
    try t.click(action(.{ .mode = .clear }));
    try t.click(action(.{ .pad = 4 }));
    try equal(0, c.favorites.pads[4].count);
    try expect(try s.history.undo(s));
    try equal(3, s.slot().?.clip.favorites.pads[4].count);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const copy = try Project.read(alloc, 48000, text);
    defer copy.destroy();
    try equal(s.slot().?.clip.favorites, copy.slot().?.clip.favorites);
    try s.copyClip();
    try equal(3, s.slot().?.clip.favorites.pads[7].count);
    try s.newClip(.{ .strip = 0, .scene = 7 });
    try expect(!s.slot().?.clip.favorites.on and !Ui.Favorites.visible(t.ui, s));
}

test "favorites computer and pointer triggers share a release and focus loss lets go" {
    const t = try setup();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    const q = &s.engine.typed;
    try t.click(action(.{ .mode = .store }));
    try t.click(action(.{ .pad = 0 }));
    try t.click(action(.live));
    while (q.pop()) |_| {}
    try expect(ui.key(s, 'a', .{}));
    try expect(ui.key(s, 'a', .{}));
    const start = q.pop().?;
    try expect(start.on and start.pitch == 60 and !start.trial);
    const pad = try t.spot(action(.{ .pad = 0 }));
    ui.down(s, pad[0], pad[1], 1);
    ui.release(s, 'A');
    try expect(q.pop() == null);
    ui.up(s, pad[0], pad[1]);
    const stop = q.pop().?;
    try expect(!stop.on and stop.pitch == 60);
    try expect(ui.key(s, 'a', .{}));
    try expect(q.pop().?.on);
    ui.letGo(s);
    try expect(!q.pop().?.on and q.pop() == null);
    try expect(ui.key(s, 0x1b, .{}));
    try expect(!Ui.Favorites.visible(ui, s));
}

test "favorites dock above an editable roll in a maximized pane" {
    const t = try setup();
    defer t.deinit();
    t.ui.screen.resize(1360, 900);
    try t.click(.{ .pane = .maximum });
    const pad = try t.spot(action(.{ .pad = 7 }));
    const roll = Ui.clip.roll(t.ui, t.s);
    try expect(pad[1] < roll.y and roll.h > 100);
    const spot = try t.spot(.{ .note = 0 });
    try expect(roll.has(spot[0], spot[1]));
    try t.click(.{ .note = 0 });
    try t.click(action(.{ .mode = .store }));
    try t.click(action(.{ .pad = 7 }));
    try expect(t.s.slot().?.clip.favorites.pads[7].count > 0);
    try t.click(action(.toggle));
    try expect(Ui.clip.roll(t.ui, t.s).h > roll.h);
}

test "favorites capture a transposed song chord at the cursor and write only into free space" {
    const t = try setup();
    defer t.deinit();
    const s = t.s;
    const c = &s.slot().?.clip;
    for (c.played[0..c.count]) |*note| note.marked = false;
    s.chords.key = .{ .tonic = 0, .scale = 0 };
    try expect(s.chords.put(0, .{ .root = 0 }));
    try expect(s.chords.put(960, .{ .root = 7, .bass = 11 }));
    s.setScene(0, .{ .key = .{ .tonic = 2, .scale = 0 }, .follow_chords = true });
    t.ui.roll.at = 960;
    try t.click(action(.{ .mode = .store }));
    try t.click(action(.{ .pad = 2 }));
    const pad = &c.favorites.pads[2];
    try equal(4, pad.count);
    try std.testing.expectEqualSlices(u7, &.{ 37, 57, 61, 64 }, pad.pitches[0..4]);
    try t.click(action(.{ .mode = .write }));
    t.ui.roll.at = 0;
    try t.click(action(.{ .pad = 2 }));
    try equal(0, t.ui.roll.at);
    try equal(3, c.count);
    t.ui.roll.at = 960;
    try t.click(action(.{ .pad = 2 }));
    try equal(7, c.count);
    try expect(t.ui.roll.at > 960);
}

test "favorites reject a damaged bank and never replace a chord with a partial selection" {
    const t = try setup();
    defer t.deinit();
    const c = &t.s.slot().?.clip;
    try t.click(action(.{ .mode = .store }));
    try t.click(action(.{ .pad = 2 }));
    const before = c.favorites.pads[2];
    for (0..17) |i| try expect(c.add(.{ .lane = 0, .start = 0, .length = 120, .pitch = @intCast(i), .velocity = 114, .marked = true }));
    try t.click(action(.{ .mode = .store }));
    try t.click(action(.{ .pad = 2 }));
    try equal(before, c.favorites.pads[2]);
    c.favorites.pads[2].count = 17;
    const text = try Project.write(alloc, t.s);
    defer alloc.free(text);
    try std.testing.expectError(error.NotAProject, Project.read(alloc, 48000, text));
}

test "favorites and Chrono roles survive scene copies, timeline arrangement and undo" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const original = s.slot().?.clip.silent;
    s.setRole(0, null, .melody);
    s.setRole(0, 0, .chords);
    try expect(s.slot().?.clip.favorites.pads[0].add(66, 97));
    s.slot().?.clip.version +%= 1;
    try s.history.mark(s);
    s.setRole(0, 3, .drums);
    s.setScene(1, .{ .tempo = 95 });
    const dest = try s.duplicateScene(0);
    try equal(2, dest);
    try equal(.chords, s.assignedRole(0, dest));
    try equal(.melody, s.assignedRole(0, 4));
    try equal(.drums, s.assignedRole(0, 3));
    try equal(1, s.slot().?.clip.favorites.pads[0].count);
    try equal(0b1011, s.slot().?.clip.silent);
    _ = try Session.Timeline.addScene(s, 0, 0);
    try s.history.mark(s);
    const saved = try Project.write(alloc, s);
    defer alloc.free(saved);
    const loaded = try Project.read(alloc, 48000, saved);
    defer loaded.destroy();
    try equal(s.strip().roles, loaded.strip().roles);
    try equal(s.strip().role, loaded.strip().role);
    const arranged = &loaded.strip().line.items[0].leaf.slot.body.notes.clip;
    try equal(1, arranged.favorites.pads[0].count);
    try equal(2, arranged.generator_route.?.lane);
    loaded.setRole(0, null, .bass);
    try equal(.chords, loaded.assignedRole(0, 0));
    loaded.setRole(0, 0, null);
    try equal(.bass, loaded.assignedRole(0, 0));
    try equal(0b1101, loaded.strip().clips[0].?.body.notes.clip.silent);
    loaded.setRole(0, 0, .auto);
    try equal(original, loaded.strip().clips[0].?.body.notes.clip.silent);
    try expect(try s.history.undo(s));
    try expect(s.strip().roles[3] == null and s.strip().clips[2] == null);
    try equal(.chords, s.assignedRole(0, 0));
}

test "an arranged part follows a cable that takes another output of its track, as the clips of the grid do" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    s.setRole(0, 0, .bass);
    _ = try Session.Timeline.addScene(s, 0, 0);
    try s.history.mark(s);
    const Places = struct {
        fn grid(x: *const Session) Track.Clip.Route {
            return x.strip().clips[0].?.body.notes.clip.generator_route.?;
        }
        fn block(x: *const Session) Track.Clip.Route {
            return x.strip().line.items[0].leaf.slot.body.notes.clip.generator_route.?;
        }
    };
    try equal(1, Places.block(s).lane);
    try equal(1, Places.block(s).output);
    try equal(Places.grid(s), Places.block(s));
    const version = s.strip().line.items[0].leaf.slot.body.notes.clip.version;
    // The cable for the bass is muted. Its part now plays for the first output that
    // somebody still listens to, that of the melody.
    var cables: usize = 0;
    for (s.patch.cables.items) |*cord| if (cord.from == s.strip().module.id and cord.output == Track.first_lane + 1) {
        cord.muted = true;
        cables += 1;
    };
    try equal(1, cables);
    try s.engine.publish(&s.patch);
    try s.history.mark(s);
    try equal(0, Places.grid(s).output);
    try equal(0, Places.block(s).output);
    try equal(1, Places.block(s).lane);
    try expect(version != s.strip().line.items[0].leaf.slot.body.notes.clip.version);
    // Nothing more to do: the next look leaves the block as it is.
    const leaf = s.strip().line.items[0].leaf;
    try s.history.mark(s);
    try expect(leaf == s.strip().line.items[0].leaf);
    // Taken back, both play for the output of before, and the song as it is saved too.
    try expect(try s.history.undo(s));
    try equal(1, Places.grid(s).output);
    try equal(1, Places.block(s).output);
    try expect(try s.history.redo(s));
    try equal(0, Places.block(s).output);
    const saved = try Project.write(alloc, s);
    defer alloc.free(saved);
    const loaded = try Project.read(alloc, 48000, saved);
    defer loaded.destroy();
    try equal(0, Places.block(loaded).output);
    try equal(Places.grid(loaded), Places.block(loaded));
}
