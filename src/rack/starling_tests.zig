//! A Starling in the rack, and the tracks that play what it hears.
const std = @import("std");
const midi = @import("midi");
const sig = @import("signal.zig");
const Patch = @import("patch.zig");
const Module = @import("module.zig");
const Track = @import("track.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const approx = std.testing.expectApproxEqAbs;
const rate = 48000;

/// What comes in from outside goes through a Starling, whose notes lead to a track.
const Rig = struct {
    patch: Patch,
    plan: *Patch.Plan,
    in: *Module,
    bird: *Module,
    track: *Module,
    input: [sig.inputs][sig.block]f32 = @splat(@splat(0)),
    out: [sig.block]sig.Pair = undefined,
    phase: f64 = 0,
    at: usize = 0,
    playing: bool = false,

    fn init() !*Rig {
        const r = try alloc.create(Rig);
        r.* = .{ .patch = .{ .alloc = alloc, .rate = rate }, .plan = undefined, .in = undefined, .bird = undefined, .track = undefined };
        r.track = try r.patch.add(.track);
        r.in = try r.patch.add(.input);
        r.bird = try r.patch.add(.starling);
        const out = try r.patch.add(.out);
        out.set(0, 100);
        try r.patch.connect(r.in, 0, r.bird, 0);
        try r.patch.connect(r.bird, 0, out, 0);
        try r.patch.connect(r.bird, Module.Starling.notes, r.track, 0);
        r.plan = try r.patch.compile();
        r.plan.enter(null);
        return r;
    }
    fn deinit(r: *Rig) void {
        r.plan.destroy();
        r.patch.deinit();
        alloc.destroy(r);
    }
    /// The patch has changed.
    fn again(r: *Rig) !void {
        const new = try r.patch.compile();
        new.enter(r.plan);
        r.plan.destroy();
        r.plan = new;
    }
    /// One block of a tone, or of silence.
    fn block(r: *Rig, pitch: ?f64) *const sig.Notes {
        for (0..sig.block) |i| {
            const x: f32 = if (pitch) |p| blk: {
                r.phase += 440 * @exp2((p - 69) / 12) / rate;
                break :blk @floatCast(0.3 * (@sin(2 * std.math.pi * r.phase) + 0.5 * @sin(4 * std.math.pi * r.phase)));
            } else 0;
            r.input[0][i] = x;
            r.input[1][i] = x;
        }
        const step = 960.0 * 2 / @as(f64, rate);
        r.out = @splat(sig.both(0));
        const jump = r.playing and r.at == 0;
        r.plan.run(&.{ .rate = rate, .tempo = 120, .playing = r.playing, .jump = jump, .position = if (r.playing) @as(f64, @floatFromInt(r.at * sig.block)) * step else 0, .increment = step, .frames = sig.block, .input = .{ .count = 2, .data = &r.input } }, &r.out);
        if (r.playing) r.at += 1;
        return &r.track.out[Track.all].notes;
    }
};
test "a track plays what somebody sings, and lets go when they stop" {
    const r = try Rig.init();
    defer r.deinit();
    var down: ?u7 = null;
    var first: ?usize = null;
    for (0..200) |i| for (r.block(if (i < 100) 57 else null).slice()) |n| {
        if (n.on) {
            try expect(down == null);
            down = n.pitch;
            first = first orelse i;
        } else {
            try equal(down.?, n.pitch);
            down = null;
            try expect(i > 100 and i < 140);
        }
    };
    try expect(first.? * sig.block < rate / 25);
    try expect(down == null);
    try approx(-0.25, r.bird.out[2].cv.data[0][63], 0.01);
}
test "the sound goes through as it is, unless it shall be silent" {
    const r = try Rig.init();
    defer r.deinit();
    _ = r.block(57);
    for (r.out, r.input[0]) |a, b| try approx(b, a[0], 0.000001);
    try expect(r.bird.setNamed("SOUND", 1));
    for (0..200) |_| _ = r.block(57);
    for (r.out) |a| try approx(0, a[0], 0.0001);
    // One that is off is not there at all.
    r.bird.off.store(true, .monotonic);
    for (0..200) |_| _ = r.block(57);
    for (r.out, r.input[0]) |a, b| try approx(b, a[0], 0.0001);
    try expect(r.track.state.track.total == 0 and r.bird.state.starling.hears() == null);
}
test "a note that a cable holds ends when the cable goes, and the wheel goes home" {
    const r = try Rig.init();
    defer r.deinit();
    try expect(r.bird.setNamed("BENDS", 1));
    for (0..100) |_| _ = r.block(57.3);
    try equal(1, r.track.state.track.total);
    const w = Track.Curves.Wheel.of(0, midi.bend, null);
    try approx(0.15, r.track.state.track.wheels[0][w.code].given, 0.02);
    r.patch.disconnect(.{ .from = r.bird.id, .output = Module.Starling.notes, .to = r.track.id, .input = 0 });
    try r.again();
    _ = r.block(57.3);
    try equal(0, r.track.state.track.total);
    try equal(0, r.track.state.track.wheels[0][w.code].given);
}
test "no track can listen to itself, in whatever way" {
    var p = Patch{ .alloc = alloc, .rate = rate };
    defer p.deinit();
    const a = try p.add(.track);
    const b = try p.add(.track);
    const arp = try p.add(.arpeggiator);
    const synth = try p.add(.sh101);
    const bird = try p.add(.starling);
    try p.connect(a, Track.all, arp, 0);
    try p.connect(arp, Track.all, b, 0);
    try p.connect(b, Track.all, synth, 0);
    try p.connect(synth, 0, bird, 0);
    // Along a chain of them it is fine.
    (try p.compile()).destroy();
    try p.connect(bird, Module.Starling.notes, a, 0);
    try std.testing.expectError(error.NoteLoop, p.compile());
    p.disconnect(.{ .from = bird.id, .output = Module.Starling.notes, .to = a.id, .input = 0 });
    try p.connect(b, Track.all, b, 0);
    try std.testing.expectError(error.NoteLoop, p.compile());
}
test "what is sung is written down where it was sung" {
    const r = try Rig.init();
    defer r.deinit();
    const t = r.track.state.track;
    var clip = Track.Clip{ .sequencer = false, .id = 1 };
    clip.steps = 32;
    t.exchange.publish(&clip);
    t.queued.store(1, .release);
    t.recording.store(true, .release);
    r.playing = true;
    // From the frame 9600 on, which is a fifth of a second and 384 ticks.
    for (0..600) |i| _ = r.block(if (i >= 150 and i < 350) 64 else null);
    var found = false;
    while (t.takes.pop()) |x| switch (x) {
        .note => |n| {
            try expect(!found);
            found = true;
            try equal(64, n.pitch);
            // Within ten milliseconds.
            try approx(384, n.start, 20);
            try approx(896, n.end, 30);
        },
        else => {},
    };
    try expect(found);
    // The way from the microphone counts too.
    t.behind.store(4800, .monotonic);
    for (0..400) |i| _ = r.block(if (i >= 150 and i < 250) 64 else null);
    const n = while (t.takes.pop()) |x| {
        if (x == .note) break x.note;
    } else return error.Lost;
    try approx(@mod((600 + 150) * 64 * 0.04 - 192, 3840), @mod(n.start, 3840), 20);
}
test "any flood of notes leaves none behind" {
    const r = try Rig.init();
    defer r.deinit();
    const t = r.track.state.track;
    var prng = std.Random.DefaultPrng.init(4);
    const x = prng.random();
    var many: sig.Notes = .{};
    for (0..300) |_| {
        many.clear();
        for (0..x.uintLessThan(usize, 250)) |_| _ = many.push(.{ .frame = x.uintLessThan(u16, 64), .on = x.boolean(), .lane = 0, .pitch = x.int(u7), .velocity = 90, .drum = x.boolean() });
        t.feed(&many, 0);
        _ = r.block(null);
    }
    t.unplug();
    for (0..3) |_| _ = r.block(null);
    try equal(0, t.total);
    try equal(0, t.down);
}
