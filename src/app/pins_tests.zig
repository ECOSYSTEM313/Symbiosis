//! Pins in the clips of a song: made, moved and taken away, by hand and all at once.
const std = @import("std");
const sig = @import("../rack/signal.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Compare = @import("compare.zig");
const Tape = Module.Tape;
const Pins = Session.Pins;
const List = Tape.Pins;
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const failure = std.testing.expectError;

/// Hits at these frames.
pub fn hits(at: []const usize, frames: usize) !*Tape.Sound {
    const x = try alloc.alloc(Pair, frames);
    @memset(x, sig.both(0));
    for (at) |from| for (x[from..@min(frames, from + 3000)], 0..) |*y, i| {
        const n: f32 = @floatFromInt(i);
        y.* = sig.both(0.8 * @cos(n * 0.2) * @exp(-n / 500));
    };
    return .init(alloc, "/nowhere/Hits.wav", 48000, x);
}
/// A track with eight eighths that are up to a hundredth of a second beside the beat, and
/// get slower and slower. At 120 beats a minute, a tick has 25 frames.
const Rig = struct {
    s: *Session,
    c: *Tape.Clip,
    at: [16]usize,
    fn init() !Rig {
        const s = try Session.create(alloc, 48000);
        errdefer s.destroy();
        s.engine.tempo.store(120, .monotonic);
        const i = try s.addTrack(.audio);
        var at: [16]usize = undefined;
        var random = std.Random.DefaultPrng.init(3);
        for (&at, 0..) |*x, k| x.* = k * 12000 + k * k * 60 + if (k == 0) 0 else random.random().uintLessThan(usize, 480);
        try s.addSound(.{ .strip = i, .scene = 0 }, try hits(&at, 240_000));
        s.stopAll();
        s.show(.{ .strip = i, .scene = 0 });
        const c = s.sound().?;
        c.comp.takes[0].tempo = 12000;
        c.warp = .beats;
        c.steps = 34;
        try s.history.mark(s);
        return .{ .s = s, .c = c, .at = at };
    }
    fn deinit(r: *const Rig) void {
        r.s.destroy();
    }
    fn list(r: *const Rig) []const Pins.Pin {
        return r.s.sound().?.comp.takes[0].list();
    }
    fn tick(r: *const Rig, n: usize) f64 {
        const x = &r.s.sound().?.comp.takes[0];
        return Pins.tickOf(x, x.list()[n]);
    }
};

test "a beat is pinned where it is, then goes where it belongs, and the rest of the sound goes along" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.s;
    const c = r.c;
    const x = &c.comp.takes[0];
    x.from = 2400;
    const before = c.version;
    // Nothing moves yet, but the beginning of the clip is held from now on.
    try equal(1, try Pins.add(s, c, 0, 50_000));
    try std.testing.expectEqualSlices(Pins.Pin, &.{ .{ .frame = 2400, .at = 2400 }, .{ .frame = 50_000, .at = 50_000 } }, x.list());
    try expect(c.version != before);
    try equal(1, try Pins.add(s, c, 0, 50_000));
    try Pins.move(s, c, 0, 1, 1920);
    try equal(1920, Pins.tickOf(x, x.list()[1]));
    try near(50_000, c.frameAt(x, 99, 1920), 0.01);
    // Behind it, the sound is as fast as before it.
    try near(2400 + 2 * 47_600, c.frameAt(x, 99, 3840), 0.01);
    try equal(2, try Pins.add(s, c, 0, 80_000));
    const at = c.tickAt(x, 120, 80_000);
    try near(at, Pins.tickOf(x, x.list()[2]), 0.01);
    // It never comes past the next one, or so near that the sound would fly by.
    try Pins.move(s, c, 0, 1, 1e9);
    try expect(List.fits(x.list()) and Pins.tickOf(x, x.list()[1]) < at);
    try Pins.move(s, c, 0, 1, -1e9);
    try expect(List.fits(x.list()) and Pins.tickOf(x, x.list()[1]) > 0);
    try failure(error.PinTooNear, Pins.add(s, c, 0, 50_010));
    // Each step comes back.
    try s.history.mark(s);
    try Pins.drop(s, c, 0, 1);
    try s.history.mark(s);
    try equal(2, r.list().len);
    try expect(try s.history.undo(s));
    try equal(3, r.list().len);
    try expect(try s.history.undo(s));
    try equal(0, r.list().len);
    try expect(try s.history.redo(s));
    try equal(3, r.list().len);
}
test "without its last pins, a sound has its own tempo again" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.s;
    const c = r.c;
    const x = &c.comp.takes[0];
    x.from = 1200;
    _ = try Pins.add(s, c, 0, 49_200);
    try Pins.move(s, c, 0, 1, 1536);
    try Pins.drop(s, c, 0, 0);
    try expect(x.pins == null and x.from == 1200 and x.tempo == 12000);
    try near(49_200, c.frameAt(x, 120, 1920), 0.01);
    // The clip begins with the same frame, wherever that was.
    _ = try Pins.add(s, c, 0, 49_200);
    try Pins.move(s, c, 0, 1, 1600);
    x.from += 24_000;
    const first = c.frameAt(x, 120, 0);
    try Pins.clear(s, c, 0);
    try expect(x.pins == null and x.tempo == 12000);
    try near(first, c.frameAt(x, 120, 0), 0.5);
}
test "all beats go to the grid at once, also if the sound drifts away from its tempo" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.s;
    const c = r.c;
    const x = &c.comp.takes[0];
    const y = x.sound.?;
    try equal(16, y.onsets.len);
    try equal(15, try Pins.fit(s, c, 0));
    // By the last one it was almost an eighth late.
    for (y.onsets, 0..) |o, k| try near(@as(f64, @floatFromInt(k * 480)), c.tickAt(x, 77, @floatFromInt(o)), 0.02);
    // Once more changes nothing.
    const was = try alloc.dupe(Pins.Pin, x.list());
    defer alloc.free(was);
    try equal(15, try Pins.fit(s, c, 0));
    for (was, x.list()) |p, q| {
        try equal(p.frame, q.frame);
        try near(p.at, q.at, 0.02);
    }
    // Without warping, nothing would follow them. So it is switched on.
    c.warp = .off;
    try Pins.clear(s, c, 0);
    try equal(15, try Pins.fit(s, c, 0));
    try equal(.beats, c.warp);
    // Another tempo of the sound takes the pins along.
    x.tempo = 6000;
    try near(480 / 2, c.tickAt(x, 77, @floatFromInt(y.onsets[1])), 0.02);
    // In silence there is nothing to hold on to.
    x.from = @intFromFloat(List.placeOf(x.list(), 200_000));
    try Pins.clear(s, c, 0);
    try failure(error.NothingToPin, Pins.fit(s, c, 0));
    try expect(x.pins == null);
}
test "the metronome and the pinned hits come together" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.s;
    _ = try Pins.fit(s, r.c, 0);
    s.launch(s.open);
    s.engine.playing.store(true, .release);
    var out: [96_000]Pair = undefined;
    s.engine.render(&out);
    // An eighth has 12000 frames. Before each hit it is almost quiet.
    for (1..7) |k| {
        var top: f32 = 0;
        for (out[k * 12000 ..][0..100]) |a| top = @max(top, @abs(a[0]));
        var low: f32 = 0;
        for (out[k * 12000 - 300 ..][0..250]) |a| low = @max(low, @abs(a[0]));
        try expect(top > 5 * low and top > 0.1);
    }
}
test "pins come back from the file, and what makes no sense is refused" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.s;
    const plain = try Project.write(alloc, s);
    defer alloc.free(plain);
    try expect(std.mem.startsWith(u8, plain, "{\"symbiosis\":5,"));
    const now = try Project.essence(alloc, s);
    _ = try Pins.add(s, r.c, 0, 24_300);
    try Pins.move(s, r.c, 0, 1, 960);
    try expect(now != try Project.essence(alloc, s));
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    try expect(std.mem.startsWith(u8, text, "{\"symbiosis\":9,"));
    const said = "\"pins\":[{\"frame\":0,\"at\":0},{\"frame\":24300,\"at\":24000}]";
    const at = std.mem.find(u8, text, said) orelse return error.TestExpectedEqual;
    {
        const t = try Project.read(alloc, 48000, text);
        defer t.destroy();
        const again = try Project.write(alloc, t);
        defer alloc.free(again);
        try std.testing.expectEqualStrings(text, again);
    }
    for ([_][]const u8{ "{\"frame\":0,\"at\":0},{\"frame\":10,\"at\":10}", "{\"frame\":0,\"at\":0},{\"frame\":-9223372036854775808,\"at\":10000}", "{\"frame\":0,\"at\":1e300},{\"frame\":10000,\"at\":10}", "{\"frame\":5000,\"at\":0},{\"frame\":0,\"at\":5000}" }) |bad| {
        const odd = try std.mem.concat(alloc, u8, &.{ text[0..at], "\"pins\":[", bad, "]", text[at + said.len ..] });
        defer alloc.free(odd);
        try failure(error.NotAProject, Project.read(alloc, 48000, odd));
    }
    // One alone says nothing.
    const one = try std.mem.concat(alloc, u8, &.{ text[0..at], "\"pins\":[{\"frame\":5,\"at\":7}]", text[at + said.len ..] });
    defer alloc.free(one);
    const t = try Project.read(alloc, 48000, one);
    defer t.destroy();
    // A comparison of versions says it, too.
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const report = try Compare.compare(a, &try Compare.read(a, plain), &try Compare.read(a, text));
    try equal(1, report.lines.len);
    errdefer std.debug.print("{s}\n", .{report.lines[0].text});
    try expect(std.mem.endsWith(u8, report.lines[0].text, ": pins"));
}
test "blocks of the timeline and copies share pins until one of them is changed" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.s;
    const Timeline = Session.Timeline;
    _ = try Pins.add(s, r.c, 0, 24_300);
    const i = s.open.strip;
    _ = try Timeline.add(s, i, 0, s.opened().?, null);
    _ = try Timeline.split(s, .{ .from = 1920, .to = 1920, .first = i, .last = i });
    const line = s.strips.items[i].line.items;
    try equal(2, line.len);
    try Timeline.show(s, line[1].id);
    try Pins.move(s, s.sound().?, 0, 1, 1000);
    s.commit();
    try near(1000, r.tick(1), 0.01);
    Timeline.seal(s);
    const old = &s.strips.items[i].line.items[0].leaf.slot.body.sound.comp.takes[0];
    try near(972, Pins.tickOf(old, old.list()[1]), 0.01);
    try s.history.mark(s);
    try s.copyClip();
    s.removeClip();
    while (try s.history.undo(s)) {}
}
