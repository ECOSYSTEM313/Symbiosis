//! Hands and clips that turn the same knobs, and what is kept of it.
const std = @import("std");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Hands = @import("hands.zig");
const Module = @import("../rack/module.zig");
const Curves = @import("../rack/curves.zig");
const Pair = @import("../rack/signal.zig").Pair;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const full = Curves.full;
/// Frames for each tick.
const per = 25;

/// A session with an echo on its first track, whose clip is one bar long.
const Rig = struct {
    s: *Session,
    echo: *Module,
    echo_id: u32,
    /// Which of its knobs says how loud it is, in percent.
    mix: usize,
    /// Ticks that were played so far.
    tick: i64 = 0,
    fn init(mode: Hands.Mode) !Rig {
        const s = try Session.create(alloc, 48000);
        errdefer s.destroy();
        s.engine.tempo.store(120, .monotonic);
        const m = try s.load(0, .{ .kind = .echo }, null);
        s.setLength(16);
        s.setMode(0, mode);
        try s.history.mark(s);
        const mix = for (m.about.params, 0..) |*p, i| {
            if (std.mem.eql(u8, p.name, "MIX")) break i;
        } else unreachable;
        return .{ .s = s, .echo = m, .echo_id = m.id, .mix = mix };
    }
    fn deinit(r: *Rig) void {
        r.s.destroy();
    }
    fn knob(r: *const Rig) Hands.Knob {
        return .{ .id = r.echo.id, .index = @intCast(r.mix) };
    }
    /// The clip's lane for the echo.
    fn lane(r: *const Rig) []const Curves.Point {
        const c = r.s.at(.{ .strip = 0, .scene = 0 }).?.curves();
        return c.of(c.lookup(r.knob()) orelse return &.{});
    }
    /// A corner for each pair of a tick and a value in percent of the way.
    fn draw(r: *const Rig, corners: []const [2]i32) !void {
        const c = r.s.at(.{ .strip = 0, .scene = 0 }).?.curves();
        const w = c.place(r.knob(), false).?;
        for (corners) |x| _ = c.set(w, 0, @intCast(x[0]), @intCast(@divTrunc(x[1] * full, 100))).?;
        r.s.commit();
    }
    fn play(r: *Rig) void {
        r.s.launch(.{ .strip = 0, .scene = 0 });
        r.go(1);
    }
    /// Plays so many ticks. Whoever writes is looked after sixty times a second.
    fn go(r: *Rig, ticks: i64) void {
        var buf: [32 * per]Pair = undefined;
        var left = ticks;
        while (left > 0) {
            const n = @min(left, 32);
            r.s.engine.render(buf[0..@intCast(n * per)]);
            _ = Hands.follow(r.s);
            left -= n;
        }
        r.tick += ticks;
    }
    /// The hand goes from one share of the way to another one in so many ticks.
    fn sweep(r: *Rig, from: f32, to: f32, ticks: i64) void {
        const n = @divTrunc(ticks, 32);
        for (1..@intCast(n + 1)) |i| {
            r.go(32);
            Hands.turn(r.s, r.knob(), from + (to - from) * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n)));
        }
    }
    /// In percent.
    fn heard(r: *const Rig) f32 {
        return r.echo.heard(r.mix);
    }
    /// Where the lane stands at a tick, in percent.
    fn at(r: *const Rig, tick: f64) f64 {
        return Curves.at(r.lane(), tick) / full * 100;
    }
};

test "whoever turns a knob is stronger than the clip, until the clip starts again" {
    var r = try Rig.init(.read);
    defer r.deinit();
    const s = r.s;
    const m = r.echo;
    try equal(100, m.about.params[r.mix].max);
    m.set(r.mix, 20);
    try r.draw(&.{ .{ 0, 0 }, .{ 3839, 100 } });
    r.play();
    r.go(1919);
    try near(50, r.heard(), 1);
    // It stays where the clip has brought it, until the hand moves.
    Hands.hold(s, r.knob(), null);
    try expect(!Hands.stubborn(s));
    try near(50, r.heard(), 1);
    r.go(960);
    try near(50, r.heard(), 1);
    Hands.turn(s, r.knob(), 0.1);
    try equal(10, r.heard());
    Hands.leave(s, r.knob());
    // Also when the clip goes round.
    r.go(2880);
    try expect(Hands.stubborn(s) and r.heard() == 10 and m.get(r.mix) == 10);
    try expect(!s.hands.writing() and r.lane().len == 2);
    // The clip has it back once it is launched, or if somebody says so.
    Hands.yield(s);
    try expect(!Hands.stubborn(s));
    const now: f32 = @floatFromInt(@mod(r.tick, 3840));
    try near(now / 38.39, r.heard(), 1);
    Hands.hold(s, r.knob(), null);
    Hands.turn(s, r.knob(), 0.9);
    Hands.leave(s, r.knob());
    try equal(90, r.heard());
    // Launched once more, it goes on from where it is.
    s.launch(.{ .strip = 0, .scene = 0 });
    try expect(!Hands.stubborn(s) and m.get(r.mix) == 90);
    try near(now / 38.39, r.heard(), 1);
    Hands.hold(s, r.knob(), null);
    Hands.turn(s, r.knob(), 0.9);
    Hands.leave(s, r.knob());
    // Another clip has no lane for it, and then this one begins anew.
    s.show(.{ .strip = 0, .scene = 1 });
    try s.newClip(s.open);
    s.launch(s.open);
    r.go(3840 - @mod(r.tick, 3840) + 64);
    try expect(r.heard() == 90 and !Hands.stubborn(s));
    s.launch(.{ .strip = 0, .scene = 0 });
    r.go(3840 - 64 + 960);
    try near(25, r.heard(), 1);
    try expect(!Hands.stubborn(s) and m.get(r.mix) == 90);
}
test "what is turned on a track that writes goes into the clip, and the knob goes back" {
    var r = try Rig.init(.touch);
    defer r.deinit();
    const s = r.s;
    r.echo.set(r.mix, 30);
    try s.history.mark(s);
    const states = s.history.states.items.len;
    r.play();
    r.go(959);
    // A knob that is only held is no change.
    Hands.hold(s, r.knob(), null);
    try expect(!s.hands.writes(r.knob()));
    r.sweep(0.3, 0.8, 960);
    try expect(s.hands.writing() and s.hands.writes(r.knob()));
    try near(80, r.heard(), 0.6);
    // While it is written, the project has it where it was.
    try equal(30, s.hands.standing(r.echo, r.mix));
    // The hand rests for half a beat, and that is written as well.
    r.go(480);
    Hands.leave(s, r.knob());
    try expect(!s.hands.writing() and r.echo.get(r.mix) == 30);
    try s.history.mark(s);
    try equal(states + 1, s.history.states.items.len);
    try near(30, r.at(0), 0.5);
    try near(30, r.at(955), 0.5);
    try near(55, r.at(1440), 2.5);
    try near(80, r.at(1930), 0.6);
    try near(80, r.at(2390), 0.6);
    try near(30, r.at(2440), 0.5);
    // A few corners do for all of it.
    try expect(r.lane().len < 12);
    // Then the clip goes on by itself.
    r.go(3840 - 2400 + 1440);
    try near(55, r.heard(), 2.5);
    // One step takes it all back.
    try expect(try s.history.undo(s));
    try expect(r.lane().len == 0 and r.echo.get(r.mix) == 30);
    r.go(64);
    try equal(30, r.heard());
    try expect(try s.history.redo(s));
    r.go(64);
    try near(61.7, r.heard(), 1);
}
test "a slow hand writes a line, and so does one that is only seen now and then" {
    // Ticks between two looks, and the steps in percent: a mouse that takes four
    // bars for the way, and a mapped knob, which is looked at thirty times a second.
    for ([_][2]i64{ .{ 150, 1 }, .{ 64, 4 } }) |x| {
        var r = try Rig.init(.touch);
        defer r.deinit();
        const s = r.s;
        s.setLength(64);
        r.play();
        r.go(959);
        Hands.hold(s, r.knob(), null);
        const n = @divTrunc(80, x[1]);
        for (0..@intCast(n + 1)) |i| {
            if (i > 0) r.go(x[0]);
            Hands.turn(s, r.knob(), 0.1 + 0.01 * @as(f32, @floatFromInt(@as(i64, @intCast(i)) * x[1])));
        }
        Hands.leave(s, r.knob());
        try expect(r.lane().len < 9);
        for (0..@intCast(2 * n)) |i| {
            const half: f64 = @floatFromInt(i);
            const way: f64 = @floatFromInt(x[1]);
            try near(10 + half / 2 * way, r.at(960 + half / 2 * @as(f64, @floatFromInt(x[0]))), 0.6);
        }
    }
}
test "over a lane that is there, a hand writes only as long as it holds on" {
    for ([_]Hands.Mode{ .touch, .latch }) |mode| {
        var r = try Rig.init(mode);
        defer r.deinit();
        const s = r.s;
        try r.draw(&.{.{ 0, 40 }});
        r.play();
        r.go(959);
        Hands.hold(s, r.knob(), null);
        // From where the clip has it.
        try equal(40, r.echo.get(r.mix));
        r.sweep(0.4, 1, 480);
        Hands.leave(s, r.knob());
        try equal(mode == .latch, s.hands.writing());
        r.go(960);
        try near(@as(f32, if (mode == .latch) 100 else 40), r.heard(), 0.1);
        // The song ends, and with it all that is written.
        s.toggle();
        r.go(32);
        r.go(32);
        try expect(!s.hands.writing());
        try near(40, r.at(900), 0.1);
        try near(100, r.at(1438), 1);
        try near(@as(f64, if (mode == .latch) 100 else 40), r.at(2300), 0.1);
        try near(40, r.at(2800), 0.1);
        try equal(Module.describe(.echo).params[r.mix].initial, r.echo.get(r.mix));
    }
}
test "what latches goes on around the clip until the clip ends" {
    var r = try Rig.init(.latch);
    defer r.deinit();
    const s = r.s;
    try r.draw(&.{ .{ 0, 0 }, .{ 3839, 100 } });
    r.play();
    r.go(2879);
    Hands.hold(s, r.knob(), null);
    Hands.turn(s, r.knob(), 0.6);
    Hands.leave(s, r.knob());
    r.go(1920);
    try expect(s.hands.writing());
    // Somebody takes hold of it once more.
    Hands.hold(s, r.knob(), null);
    Hands.turn(s, r.knob(), 0.2);
    Hands.leave(s, r.knob());
    r.go(480);
    try equal(1, s.hands.held.items.len);
    // The clip ends with the bar, and so does this.
    s.stop(0);
    r.go(3840);
    try expect(!s.hands.writing() and s.hands.held.items.len == 0);
    try near(60, r.at(400), 0.1);
    try near(20, r.at(1500), 0.1);
    try near(20, r.at(3839), 0.1);
}
test "choices are written as steps" {
    var r = try Rig.init(.touch);
    defer r.deinit();
    const s = r.s;
    // MUTE belongs to the track.
    const channel = s.strips.items[0].channel;
    const mute = Hands.Knob{ .id = channel.id, .index = 2 };
    r.play();
    r.go(959);
    Hands.pick(s, mute, 1);
    r.go(32);
    try expect(channel.nearest(2) == 1 and channel.get(2) == 0);
    r.go(960);
    Hands.pick(s, mute, 0);
    // Nothing is new, so nothing happens.
    Hands.pick(s, mute, 0);
    r.go(32);
    try expect(channel.nearest(2) == 0 and channel.get(2) == 0);
    const c = s.at(.{ .strip = 0, .scene = 0 }).?.curves();
    const curve = c.of(c.lookup(mute).?);
    try expect(curve.len == 3 and curve[0].wheel.holds);
    for (curve, [_][2]i64{ .{ 0, 0 }, .{ 960, full }, .{ 1952, 0 } }) |p, want| {
        try expect(@abs(p.at - want[0]) <= 1);
        try equal(want[1], p.value);
    }
    r.go(3840 - 1984 + 1200);
    try equal(1, channel.nearest(2));
    // Without a clip that writes, the button itself is pressed.
    s.setMode(0, .read);
    Hands.pick(s, mute, 0);
    try expect(Hands.stubborn(s) and channel.nearest(2) == 0 and channel.get(2) == 0);
    s.setMode(0, .off);
    Hands.pick(s, mute, 1);
    try expect(channel.get(2) == 1 and curve.len == 3);
}
test "a control of a device is let go of once it rests" {
    var r = try Rig.init(.touch);
    defer r.deinit();
    const s = r.s;
    r.play();
    r.go(959);
    for (1..11) |i| {
        Hands.hold(s, r.knob(), 100 * i);
        Hands.turn(s, r.knob(), @as(f32, @floatFromInt(i)) / 10);
        r.go(32);
        try expect(!Hands.loosen(s, 100 * i));
    }
    try expect(s.hands.writing());
    try expect(Hands.loosen(s, 1001) and !s.hands.writing());
    try near(100, r.at(1270), 0.1);
    // A mouse says by itself when it lets go.
    Hands.hold(s, r.knob(), null);
    try expect(!Hands.loosen(s, std.math.maxInt(u64)) and s.hands.held.items.len == 1);
    Hands.end(s);
    try equal(0, s.hands.held.items.len);
}
test "the song starts and stops while somebody holds a knob" {
    var r = try Rig.init(.touch);
    defer r.deinit();
    const s = r.s;
    r.echo.set(r.mix, 10);
    // While it stands still, only the knob turns.
    Hands.hold(s, r.knob(), null);
    Hands.turn(s, r.knob(), 0.5);
    try expect(!s.hands.writing() and r.echo.get(r.mix) == 50);
    r.play();
    r.go(480);
    try expect(s.hands.writing() and s.hands.standing(r.echo, r.mix) == 10);
    r.sweep(0.5, 0.7, 320);
    s.toggle();
    r.go(32);
    r.go(32);
    try expect(!s.hands.writing());
    try near(70, r.at(790), 1.5);
    // Whatever is turned from now on is the knob itself.
    Hands.turn(s, r.knob(), 0.9);
    Hands.leave(s, r.knob());
    try expect(r.echo.get(r.mix) == 90 and s.hands.held.items.len == 0);
}
test "a lane that is cleared while somebody writes it begins anew, in a place of its own" {
    var r = try Rig.init(.touch);
    defer r.deinit();
    const s = r.s;
    r.play();
    Hands.hold(s, r.knob(), null);
    r.sweep(0, 0.5, 640);
    const c = s.at(.{ .strip = 0, .scene = 0 }).?.curves();
    _ = c.put(c.lookup(r.knob()).?, &.{});
    // Another knob takes what is free.
    const pan = Hands.Knob{ .id = s.strips.items[0].channel.id, .index = 1 };
    const w = c.place(pan, false).?;
    try expect(c.set(w, 0, 0, 77) != null);
    r.sweep(0.5, 1, 640);
    Hands.leave(s, r.knob());
    try expect(c.lookup(pan).? == w and c.of(w).len == 1 and c.of(w)[0].value == 77);
    try near(100, r.at(1270), 1.5);
}
test "a clip with no room for more says so, and the knob turns by itself" {
    var r = try Rig.init(.touch);
    defer r.deinit();
    const s = r.s;
    const c = s.at(.{ .strip = 0, .scene = 0 }).?.curves();
    // Up and down with every tick, so that nothing can be left out.
    const other = c.place(.{ .id = s.strips.items[0].channel.id, .index = 1 }, false).?;
    var points: [Curves.most]Curves.Point = undefined;
    for (&points, 0..) |*p, i| p.* = .{ .at = @intCast(i), .value = if (i % 2 == 0) 0 else full, .wheel = other };
    s.setLength(32);
    try expect(c.put(other, points[0 .. Curves.most - 1]));
    s.commit();
    r.play();
    Hands.hold(s, r.knob(), null);
    r.sweep(0, 1, 640);
    try expect(s.scribe.brimful and !s.hands.writing());
    Hands.leave(s, r.knob());
    try equal(100, r.echo.get(r.mix));
    try equal(Curves.most - 1, c.of(other).len);
}
test "the last track that moves a knob is the one that keeps what is turned" {
    var r = try Rig.init(.touch);
    defer r.deinit();
    const s = r.s;
    const second = try s.addTrack(.audio);
    try expect(second == 1);
    // The master belongs to no track, so the open one has it.
    const master = Hands.Knob{ .id = s.out.id, .index = 0 };
    s.show(.{ .strip = 0, .scene = 0 });
    r.play();
    r.go(480);
    Hands.hold(s, master, null);
    Hands.turn(s, master, 0.5);
    r.go(64);
    try expect(s.hands.writes(master));
    Hands.leave(s, master);
    const c = s.at(.{ .strip = 0, .scene = 0 }).?.curves();
    try expect(c.lookup(master) != null);
    // On a track that only reads nothing is written, whoever writes elsewhere.
    s.setMode(0, .read);
    s.setMode(1, .touch);
    Hands.hold(s, r.knob(), null);
    Hands.turn(s, r.knob(), 0.5);
    r.go(64);
    try expect(!s.hands.writing());
    Hands.leave(s, r.knob());
    try expect(c.lookup(r.knob()) == null and r.echo.get(r.mix) == 50);
}
test "a project keeps the lanes with their bends and what the tracks do with them" {
    var r = try Rig.init(.latch);
    defer r.deinit();
    const s = r.s;
    const c = s.at(.{ .strip = 0, .scene = 0 }).?.curves();
    const w = c.place(r.knob(), false).?;
    try expect(c.bow(w, 0, 3840, 0, 100, 1920, full, 70) and c.bow(w, 0, 3840, 1921, full, 3839, 0, -33));
    const mute = c.place(.{ .id = s.strips.items[0].channel.id, .index = 2 }, true).?;
    try expect(c.set(mute, 0, 960, full) != null);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const other = try Project.read(alloc, 48000, text);
    defer other.destroy();
    try equal(Hands.Mode.latch, other.strips.items[0].mode);
    const got = other.at(.{ .strip = 0, .scene = 0 }).?.curves();
    try expect(c.count == 6 and Curves.same(c.all(), got.all()) and got.of(w)[0].bend == 70);
    // The devices have numbers of their own there.
    var room: [Session.longest]u32 = undefined;
    try equal(Hands.Knob{ .id = other.chain(0, &room)[0], .index = @intCast(r.mix) }, got.knobOf(w));
    // Whatever cannot be meant is refused, and lanes of knobs that are not there
    // are left out.
    const good = "\"setting\":\"MIX\"";
    try expect(std.mem.find(u8, text, good) != null);
    const gone = try std.mem.replaceOwned(u8, alloc, text, good, "\"setting\":\"NO SUCH KNOB\"");
    defer alloc.free(gone);
    const without = try Project.read(alloc, 48000, gone);
    defer without.destroy();
    try equal(2, without.at(.{ .strip = 0, .scene = 0 }).?.curves().count);
    // Older projects have none of this.
    var old = try alloc.dupe(u8, text);
    defer alloc.free(old);
    for ([_][2][]const u8{ .{ "\"symbiosis\":5", "\"symbiosis\":3" }, .{ "\"mode\":", "\"was\":" }, .{ "\"knobs\":", "\"had\":" } }) |change| {
        try expect(std.mem.find(u8, old, change[0]) != null);
        const next = try std.mem.replaceOwned(u8, alloc, old, change[0], change[1]);
        alloc.free(old);
        old = next;
    }
    const before = try Project.read(alloc, 48000, old);
    defer before.destroy();
    try expect(before.strips.items[0].mode == .read and before.at(.{ .strip = 0, .scene = 0 }).?.curves().count == 0);
    for ([_][]const u8{ "\"mode\":\"write\"", "\"mode\":\"\"" }) |bad| {
        const broken = try std.mem.replaceOwned(u8, alloc, text, "\"mode\":\"latch\"", bad);
        defer alloc.free(broken);
        try std.testing.expectError(error.NewerVersion, Project.read(alloc, 48000, broken));
    }
}
test "lanes go with their devices: copies, moves, new numbers and what is gone" {
    var r = try Rig.init(.touch);
    defer r.deinit();
    const s = r.s;
    const master = Hands.Knob{ .id = s.out.id, .index = 0 };
    try r.draw(&.{ .{ 0, 10 }, .{ 1920, 90 } });
    const c = s.at(.{ .strip = 0, .scene = 0 }).?.curves();
    _ = c.set(c.place(.{ .id = s.strips.items[0].channel.id, .index = 1 }, false).?, 0, 0, 5).?;
    _ = c.set(c.place(master, false).?, 0, 0, 7).?;
    try s.history.mark(s);
    // A copy of the track has its own echo.
    try Project.copyTrack(alloc, s, 0);
    try equal(1, s.open.strip);
    const copy = s.at(.{ .strip = 1, .scene = 0 }).?.curves();
    try expect(copy.count == c.count and s.strips.items[1].mode == .touch);
    var room: [Session.longest]u32 = undefined;
    const twin = s.chain(1, &room)[0];
    try expect(twin != r.echo.id);
    for ([_]Hands.Knob{ .{ .id = twin, .index = @intCast(r.mix) }, .{ .id = s.strips.items[1].channel.id, .index = 1 }, master }) |k| try expect(copy.lookup(k) != null);
    try expect(copy.lookup(r.knob()) == null);
    // On a track without an echo, a clip has nothing to move there.
    const third = try s.addTrack(.midi);
    try s.putClip(.{ .strip = third, .scene = 3 }, s.at(.{ .strip = 0, .scene = 0 }).?);
    const bare = s.at(.{ .strip = third, .scene = 3 }).?.curves();
    try expect(bare.count == 2 and bare.lookup(master) != null and bare.lookup(.{ .id = s.strips.items[third].channel.id, .index = 1 }) != null);
    // A clip that moves to the copy moves the echo that is there.
    s.remove(.{ .strip = 1, .scene = 0 });
    try s.moveClip(.{ .strip = 0, .scene = 0 }, .{ .strip = 1, .scene = 2 });
    const moved = s.at(.{ .strip = 1, .scene = 2 }).?.curves();
    try expect(moved.lookup(.{ .id = twin, .index = @intCast(r.mix) }) != null and moved.lookup(r.knob()) == null);
    try s.history.mark(s);
    // Without the echo there is no lane either, until it comes back.
    try s.removeModule(twin);
    s.prune();
    try expect(moved.count == 2);
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    const back = s.at(.{ .strip = 1, .scene = 2 }).?.curves();
    try expect(back.count == 4 and back.lookup(.{ .id = twin, .index = @intCast(r.mix) }) != null);
    // What an audio track has by itself is there on the next one as well.
    const from = try s.addTrack(.audio);
    const to = try s.addTrack(.audio);
    const frames = try alloc.alloc(Pair, 100);
    @memset(frames, @splat(0));
    try s.addSound(.{ .strip = from, .scene = 0 }, try .init(alloc, "Hum", 48000, frames));
    const hum = s.at(.{ .strip = from, .scene = 0 }).?.curves();
    _ = hum.set(hum.place(.{ .id = s.strips.items[from].module.id }, true).?, 0, 0, 5).?;
    try s.moveClip(.{ .strip = from, .scene = 0 }, .{ .strip = to, .scene = 0 });
    try expect(hum.count == 1 and hum.lookup(.{ .id = s.strips.items[to].module.id }) != null);
}
test "a copied clip moves what plays the same part in another song, and not what has the same number there" {
    var r = try Rig.init(.read);
    defer r.deinit();
    const s = r.s;
    const first = Session.Spot{ .strip = 0, .scene = 0 };
    const level = 1;
    const elsewhere = try s.addTrack(.midi);
    try r.draw(&.{ .{ 0, 10 }, .{ 1920, 90 } });
    const c = s.at(first).?.curves();
    for ([_]Hands.Knob{ .{ .id = s.strips.items[0].channel.id, .index = level }, .{ .id = s.out.id }, .{ .id = s.strips.items[elsewhere].channel.id, .index = level } }) |k| _ = c.set(c.place(k, false).?, 0, 0, 5).?;
    const copy = try s.copy(first);
    defer s.forget(copy);
    try expect(copy.clip.id() != s.at(first).?.id());
    // In the same song it does what the clip does, also on its own track.
    try s.paste(.{ .strip = 0, .scene = 1 }, copy);
    try expect(s.at(.{ .strip = 0, .scene = 1 }).?.curves().alike(c));
    // On another track it moves the level of that one, and it does not have two
    // lanes for it. There is no echo, until one comes.
    const bare = Session.Spot{ .strip = elsewhere, .scene = 1 };
    try s.paste(bare, copy);
    var x = s.at(bare).?.curves();
    try expect(x.count == 2 and x.lookup(.{ .id = s.out.id }) != null and x.lookup(.{ .id = s.strips.items[elsewhere].channel.id, .index = level }) != null);
    const twin = try s.load(elsewhere, .{ .kind = .echo }, null);
    try s.paste(bare, copy);
    x = s.at(bare).?.curves();
    try expect(x.count == 4 and x.lookup(.{ .id = twin.id, .index = @intCast(r.mix) }) != null and x.lookup(r.knob()) == null);
    // Without the first echo, the other one of its track has its place.
    const next = try s.load(0, .{ .kind = .echo }, null);
    try s.removeModule(r.echo.id);
    try s.paste(first, copy);
    x = s.at(first).?.curves();
    try expect(x.count == 5 and x.lookup(.{ .id = next.id, .index = @intCast(r.mix) }) != null);

    // Another song, in which every number means something else.
    const other = try Session.create(alloc, 48000);
    s.become(other) catch |e| {
        other.destroy();
        return e;
    };
    copy.from.foreign = true;
    const i = try s.addTrack(.midi);
    const fx = [2]*Module{ try s.load(i, .{ .kind = .reverb }, null), try s.load(i, .{ .kind = .echo }, null) };
    const channel = s.strips.items[i].channel;
    const lanes = copy.clip.curves();
    for (&lanes.knobs) |*k| k.id = if (k.id == r.echo_id) channel.id else if (k.id == 0) 0 else fx[1].id;
    const spot = Session.Spot{ .strip = i, .scene = 2 };
    try s.paste(spot, copy);
    x = s.at(spot).?.curves();
    try expect(x.count == 3);
    try equal(2, x.of(x.lookup(.{ .id = fx[1].id, .index = @intCast(r.mix) }).?).len);
    try equal(1, x.of(x.lookup(.{ .id = channel.id, .index = level }).?).len);
    // An audio track does not want it, and nothing changes there.
    try std.testing.expectError(error.NeedsAudio, s.paste(.{ .strip = try s.addTrack(.audio), .scene = 0 }, copy));
}

test "mix desk preview leaves the file alone and punches just the chosen ticks" {
    var r = try Rig.init(.touch);
    defer r.deinit();
    const s = r.s;
    try r.draw(&.{ .{ 0, 20 }, .{ 3839, 20 } });
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    Session.Mix.begin(s);
    Hands.hold(s, r.knob(), null);
    Hands.turn(s, r.knob(), 0.7);
    Hands.leave(s, r.knob());
    try equal(70, r.echo.nearest(r.mix));
    try expect(!s.hands.writing());
    const preview = try Project.write(alloc, s);
    defer alloc.free(preview);
    try std.testing.expectEqualStrings(text, preview);
    try Session.Mix.punch(s, 960, 1920);
    try near(20, r.at(959), 0.1);
    try near(70, r.at(960), 0.1);
    try near(70, r.at(1919), 0.1);
    try near(20, r.at(1920), 0.1);
    try expect(!s.mix.preview);
}
test "mix desk touch latch releases the fader and keeps turning effects" {
    var r = try Rig.init(.touch_latch);
    defer r.deinit();
    const s = r.s;
    r.play();
    const level = Hands.Knob{ .id = s.strip().channel.id };
    for ([_]Hands.Knob{ level, r.knob() }) |k| {
        Hands.hold(s, k, null);
        Hands.turn(s, k, 0.7);
        r.go(128);
        Hands.leave(s, k);
    }
    try expect(s.hands.writes(r.knob()) and !s.hands.writes(level));
    Hands.end(s);
    s.setMode(0, .latch);
    try expect(Hands.writeAll(s));
    try expect(s.hands.writes(level) and s.hands.writes(r.knob()));
    Hands.end(s);
}
