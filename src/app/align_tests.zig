//! Tests of warping a sound by its drums.
const std = @import("std");
const Session = @import("session.zig");
const Align = @import("align.zig");
const Songs = @import("../rack/pulse_tests.zig");
const Tape = @import("../rack/module.zig").Tape;
const List = Tape.Pins;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;

fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
const Rig = struct {
    s: *Session,
    made: Songs.Made,
    fn init(song: Songs.Song) !Rig {
        const s = try Session.create(alloc, 48000);
        errdefer s.destroy();
        const i = try s.addTrack(.audio);
        const made = try Songs.make(song);
        errdefer made.deinit();
        const c = try s.bring(try Tape.Sound.init(alloc, "/somewhere/Song.wav", song.rate, try alloc.dupe(@Vector(2, f32), made.frames)));
        s.lay(.{ .strip = i, .scene = 0 }, c);
        s.show(.{ .strip = i, .scene = 0 });
        return .{ .s = s, .made = made };
    }
    fn deinit(r: Rig) void {
        r.made.deinit();
        r.s.destroy();
    }
    /// The greatest way in milliseconds from a beat of the song to one of the clip, for
    /// those that the clip has. The first one that it has begins a bar.
    fn off(r: Rig, from: usize) !f64 {
        const c = r.s.sound().?;
        const x = c.comp.open();
        var worst: f64 = 0;
        var n: usize = 0;
        for (r.made.beats[from..], from..) |b, i| {
            const beat = Session.Pins.tickOf(x, .{ .frame = 0, .at = List.placeOf(x.list(), b) }) / 960;
            if (beat < -0.2 or beat * 960 > fl(c.length())) continue;
            // Which one it is of its bar has to be right as well.
            try near(fl(i % 4), @mod(@round(beat), 4), 0.01);
            worst = @max(worst, @abs(beat - @round(beat)) * 60_000 / (fl(x.tempo) / 100));
            n += 1;
        }
        try expect(n > 30);
        return worst;
    }
};

test "a song from a file begins with its first bar and keeps the time of the project" {
    const r = try Rig.init(.{ .style = .house, .bpm = 124, .seconds = 70, .before = 0.731 });
    defer r.deinit();
    const c = r.s.sound().?;
    const x = c.comp.open();
    try equal(12400, x.tempo);
    try equal(null, x.pins);
    try expect(c.warp == .mix and !c.loop);
    try near(0.731 * 44100, fl(x.from), 220);
    try expect(try r.off(0) < 6);
    // A tempo between two hundredths gets a pin at both ends.
    const q = try Rig.init(.{ .style = .rock, .bpm = 97.3137, .seconds = 80, .before = 0.2 });
    defer q.deinit();
    try expect(q.s.sound().?.comp.open().list().len <= 2);
    try expect(try q.off(0) < 8);
}

test "a band without a click gets pins, and all of its beats are in time" {
    const r = try Rig.init(.{ .style = .rock, .bpm = 104, .seconds = 90, .before = 0.5, .drift = 0.03, .loose = 0.003 });
    defer r.deinit();
    const x = r.s.sound().?.comp.open();
    try expect(x.list().len > 20 and List.fits(x.list()));
    try near(10400, fl(x.tempo), 150);
    try expect(try r.off(0) < 25);
}

test "a loop that is cut to bars stays one" {
    const r = try Rig.init(.{ .style = .hiphop, .bpm = 92, .seconds = 60.0 / 92.0 * 16 });
    defer r.deinit();
    const c = r.s.sound().?;
    try expect(c.loop and c.comp.open().from == 0 and c.comp.open().pins == null);
    try equal(64, c.steps);
    try near(9200, fl(c.comp.open().tempo), 1);
}

test "a hit, a tone and silence stay what they were" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    for ([_]f64{ 0.5, 20 }, 0..) |long, k| {
        const frames = try alloc.alloc(@Vector(2, f32), @intFromFloat(long * 48000));
        for (frames, 0..) |*f, i| f.* = @splat(if (k == 0) 0 else @floatCast(0.5 * @sin(fl(i) * 0.05)));
        const plain = try s.wrap(try Tape.Sound.init(alloc, "tone", 48000, try alloc.dupe(@Vector(2, f32), frames)));
        defer s.discard(plain);
        const c = try s.bring(try Tape.Sound.init(alloc, "tone", 48000, frames));
        defer s.discard(c);
        try expect(c.body.sound.steps == plain.body.sound.steps and c.body.sound.warp == plain.body.sound.warp and c.body.sound.comp.open().tempo == plain.body.sound.comp.open().tempo);
        try equal(error.NoBeat, Align.again(s, &c.body.sound, 0));
    }
}

test "what was found wrongly is put right by hand and found again" {
    const r = try Rig.init(.{ .style = .rock, .bpm = 104, .seconds = 90, .before = 0.5, .drift = 0.03, .loose = 0.002 });
    defer r.deinit();
    const s = r.s;
    const c = s.sound().?;
    const x = &c.comp.takes[0];
    // Everything is lost, and the tempo is far off.
    try Session.Pins.clear(s, c, 0);
    x.tempo = 13000;
    x.from = 5000;
    var m = try Align.again(s, c, 0);
    m.deinit();
    try expect(try r.off(0) < 25);
    // Again changes nothing.
    const from = x.from;
    const n = x.list().len;
    m = try Align.again(s, c, 0);
    m.deinit();
    try equal(from, x.from);
    try equal(n, x.list().len);
    // The clip begins with a later bar, and stays there if the beats are found anew.
    const pin = for (x.list(), 0..) |p, i| {
        if (Session.Pins.tickOf(x, p) > 12000) break i;
    } else unreachable;
    const frame = x.list()[pin].frame;
    Align.first(s, c, 0, pin);
    try near(0, Session.Pins.tickOf(x, x.list()[pin]), 0.1);
    m = try Align.again(s, c, 0);
    m.deinit();
    try near(fl(frame), List.frameOf(x.list(), fl(x.from)), 500);

    // Only what is behind a pin is found anew. What is before it stays.
    const k = 8;
    const old = try alloc.dupe(List.Pin, x.list());
    defer alloc.free(old);
    try Align.straight(s, c, 0, k);
    try equal(k + 2, x.list().len);
    try expect(@abs(List.placeOf(x.list(), fl(old[k + 6].frame)) - old[k + 6].at) > 500);
    try expect(try Align.onward(s, c, 0, k) > 10);
    for (old[0 .. k + 1], x.list()[0 .. k + 1]) |a, b| try expect(a.frame == b.frame and a.at == b.at);
    try expect(try r.off(0) < 25);
    try std.testing.expectError(error.LastPin, Align.straight(s, c, 0, x.list().len - 1));
}

const Decks = @import("decks.zig");
const Project = @import("project.zig");
/// The greatest way in milliseconds from a beat of a song to the nearest one of a deck.
fn aside(t: *const Tape, beats: []const f64) f64 {
    const r = t.deck.ruler().?;
    var worst: f64 = 0;
    for (beats) |b| {
        const beat = r.beatAt(b);
        if (beat < -0.2 or b > fl(t.deck.sound.?.frames.len) - r.period()) continue;
        worst = @max(worst, @abs(r.frameAt(@round(beat)) - b) / r.rate * 1000);
    }
    return worst;
}
test "a deck finds the beats of a band, keeps them in the project and takes corrections" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const made = try Songs.make(.{ .style = .rock, .bpm = 104, .seconds = 90, .before = 0.5, .drift = 0.03, .loose = 0.002 });
    defer made.deinit();
    const snd = try s.recorder.store(alloc, "Band", "live", 44100, try alloc.dupe(@Vector(2, f32), made.frames));
    defer snd.release();
    const t = try Decks.ensure(s, 0);
    try std.testing.expectError(error.EmptyDeck, Decks.listen(s, 0));
    try t.deck.load(alloc, snd);
    try expect(aside(t, made.beats) > 60);
    try Decks.listen(s, 0);
    try expect(t.deck.pins.?.items.len > 20);
    try expect(aside(t, made.beats) < 25);
    try near(104, t.deck.settings.bpm, 1.5);

    // The project has them, and only then it needs a new version.
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    try expect(std.mem.indexOf(u8, text, "\"symbiosis\":28") != null);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    try expect(List.alike(t.deck.pins, Decks.get(again, 0).?.deck.pins));

    // A clip that is taken from the deck is in time as well.
    t.deck.send(.{ .seek = 20 });
    var out: [512]@Vector(2, f32) = undefined;
    s.engine.render(&out);
    const spot = try Decks.grid(s, 0);
    const x = s.at(spot).?.body.sound.comp.open();
    try expect(List.alike(t.deck.pins, x.pins));
    try near(20 * 44100, List.frameOf(x.list(), fl(x.from)), 1.5);

    // Counted twice as fast, every other beat is in between.
    const bpm = t.deck.settings.bpm;
    try Decks.times(s, 0, 2);
    try near(2 * bpm, t.deck.settings.bpm, 1e-9);
    try expect(aside(t, made.beats) < 25);
    try Decks.times(s, 0, 0.5);
    // All of them later.
    const first = t.deck.settings.anchor;
    try Decks.nudge(s, 0, 0.1);
    try near(first + 0.1, t.deck.settings.anchor, 1e-4);
    try expect(aside(t, made.beats) > 60);
    try Decks.nudge(s, 0, -0.1);
    try expect(aside(t, made.beats) < 25);
    // Everything is wrong behind the playhead, and is found again from there.
    try Decks.straight(s, 0);
    try equal(null, t.deck.pins);
    try expect(aside(t, made.beats) > 60);
    const good = made.beats[24];
    try Decks.bend(s, 0, .{ .bpm = bpm, .anchor = first, .pins = &.{} }, 24, good);
    t.deck.send(.{ .seek = good / 44100 });
    s.engine.render(&out);
    try Decks.onward(s, 0);
    try expect(aside(t, made.beats[24..]) < 25);
}

test "a beat that is moved on a deck takes those along that nothing holds" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const snd = try Tape.Sound.init(alloc, "x", 48000, blk: {
        const f = try alloc.alloc(@Vector(2, f32), 48000 * 40);
        @memset(f, @splat(0));
        break :blk f;
    });
    defer snd.release();
    const t = try Decks.ensure(s, 0);
    try t.deck.load(alloc, snd);
    const none = Decks.Beats{ .bpm = 120, .anchor = 1, .pins = &.{} };
    // The first one shifts everything.
    try Decks.bend(s, 0, none, 0, 50_000);
    try near(50_000.0 / 48000.0, t.deck.settings.anchor, 1e-9);
    try equal(120, t.deck.settings.bpm);
    try equal(null, t.deck.pins);
    // Another one stretches them, from the first one on.
    try Decks.bend(s, 0, none, 32, 48_000 + 32 * 25_000);
    try near(115.2, t.deck.settings.bpm, 0.01);
    var r = t.deck.ruler().?;
    try near(48_000, r.frameAt(0), 1);
    try near(48_000 + 16 * 25_000, r.frameAt(16), 1);
    // One between two pins moves only what is between them.
    const was = Decks.Beats{ .bpm = t.deck.settings.bpm, .anchor = t.deck.settings.anchor, .pins = try alloc.dupe(List.Pin, r.pins) };
    defer alloc.free(was.pins);
    // As the mouse goes, and all of that counts from where it began.
    for ([_]f64{ 5000, -9000, 2000 }) |by| try Decks.bend(s, 0, was, 16, 48_000 + 16 * 25_000 + by);
    r = t.deck.ruler().?;
    try equal(3, r.pins.len);
    try near(48_000, r.frameAt(0), 1);
    try near(48_000 + 32 * 25_000, r.frameAt(32), 1);
    try near(48_000 + 16 * 25_000 + 2000, r.frameAt(16), 1);
    try near(48_000 + 8 * 25_000 + 1000, r.frameAt(8), 1);
    // Not past another one.
    try std.testing.expectError(error.PinTooNear, Decks.bend(s, 0, was, 16, 48_000 + 33 * 25_000));
    try expect(Decks.pinAt(&r, 16) != null and Decks.pinAt(&r, 15) == null);
    try Decks.loosen(s, 0, 16);
    try near(48_000 + 16 * 25_000, t.deck.ruler().?.frameAt(16), 1);
    try Decks.loosen(s, 0, 32);
    try equal(null, t.deck.pins);
    // Who sets the tempo by hand wants a steady one.
    try Decks.bend(s, 0, none, 32, 48_000 + 32 * 25_000);
    Decks.set(s, .{ .number = 0, .op = .bpm }, 0.3);
    try equal(null, t.deck.pins);
}
