//! Tests of cutting a sound clip into the pads of a new track.
const std = @import("std");
const Session = @import("session.zig");
const Slicer = @import("slicer.zig");
const Songs = @import("../rack/pulse_tests.zig");
const Tape = @import("../rack/module.zig").Tape;
const Track = @import("../rack/track.zig");
const Drum = @import("../rack/drum.zig");
const Pair = @Vector(2, f32);
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;

/// Two bars of drums at 120, with nothing else, on the first track that is there.
fn rig(style: Songs.Style) !*Session {
    const s = try Session.create(alloc, 48000);
    errdefer s.destroy();
    while (s.strips.items.len > 1 and s.strips.items[0].sort() == .midi) try s.removeStrip(0);
    s.engine.tempo.store(120, .monotonic);
    const i = try s.addTrack(.audio);
    const made = try Songs.make(.{ .style = style, .bpm = 120, .seconds = 4, .rate = 48000, .music = 0 });
    defer alloc.free(made.beats);
    try s.addSound(.{ .strip = i, .scene = 0 }, try Tape.Sound.init(alloc, "/nowhere/Drums 120 bpm.wav", 48000, made.frames));
    s.stopAll();
    s.show(.{ .strip = i, .scene = 0 });
    try s.history.mark(s);
    return s;
}
fn notesOf(s: *Session, id: u32) *const Track.Clip {
    return &s.clipBy(id).?.body.notes.clip;
}
fn render(s: *Session, spot: Session.Spot, out: []Pair) void {
    s.stopAll();
    s.engine.playing.store(false, .monotonic);
    for (0..40) |_| s.engine.render(out[0..512]);
    s.launch(spot);
    s.engine.playing.store(true, .monotonic);
    var at: usize = 0;
    while (at < out.len) : (at += 512) s.engine.render(out[at..][0..@min(512, out.len - at)]);
}

test "each hit of a loop gets a pad that says what it is, and the notes play it as it was" {
    const s = try rig(.rock);
    defer s.destroy();
    const from = s.open;
    const tracks = s.strips.items.len;
    const x = try Slicer.cut(s, s.sound().?.id, .attacks);
    try equal(tracks + 1, s.strips.items.len);
    const spot = s.spotOf(x.made).?;
    // Right behind the sound, in the same scene, and that is still open.
    try equal(from.strip + 1, spot.strip);
    try equal(from.scene, spot.scene);
    try equal(from, s.open);
    const c = notesOf(s, x.made);
    try equal(x.count, c.count);
    try equal(32, c.steps);
    // A hat on every eighth, and on some of them a kick or a snare as well.
    try equal(16, x.count);
    var rack: u32 = 0;
    for (s.patch.modules.items) |m| if (m.kind == .drums) {
        rack = m.id;
    };
    var kicks: usize = 0;
    var snares: usize = 0;
    for (c.notes(), 0..) |n, i| {
        try equal(Drum.first_key + i, n.pitch);
        try equal(Track.drum_lane, n.lane);
        try near(@as(f64, @floatFromInt(480 * i)), @as(f64, @floatFromInt(n.start)), 24);
        const m = s.patch.onPad(rack, @intCast(i)).?;
        const name = Session.sampler(m).?.latest.?.name();
        const beat = i % 8;
        if (std.mem.startsWith(u8, name, "Kick")) {
            kicks += 1;
            try expect(beat != 2 and beat != 6);
        }
        if (std.mem.startsWith(u8, name, "Snare")) {
            snares += 1;
            try expect(beat == 2 or beat == 6);
        }
        // Each one ends the one before.
        try equal(1, s.patch.find(rack).?.nearest(Drum.control(Drum.choke, i)));
    }
    try expect(kicks >= 4 and snares == 4);
    try equal(null, s.patch.onPad(rack, @intCast(x.count)));

    // Both sound alike, and about as loud.
    const one = try alloc.alloc(Pair, 96000);
    defer alloc.free(one);
    const two = try alloc.alloc(Pair, 96000);
    defer alloc.free(two);
    render(s, from, one);
    render(s, spot, two);
    // From the middle between two hits to the next one.
    for (0..7) |k| {
        var a: f64 = 0;
        var b: f64 = 0;
        for (one[6000 + k * 12000 ..][0..12000], two[6000 + k * 12000 ..][0..12000]) |p, q| {
            a += p[0] * p[0];
            b += q[0] * q[0];
        }
        try near(0, 10 * @log10(@max(b, 1e-9) / a), 1.5);
    }

    // One step back, and there is nothing of it.
    _ = try s.history.undo(s);
    try equal(tracks, s.strips.items.len);
    try equal(null, s.clipBy(x.made));
}

test "a clip is cut at the grid, at its pins, and never into more pieces than there are pads" {
    const s = try rig(.house);
    defer s.destroy();
    const c = s.sound().?;
    try equal(32, Slicer.expect(c, .sixteenths).?);
    try equal(8, Slicer.expect(c, .beats).?);
    const x = try Slicer.cut(s, c.id, .beats);
    try equal(8, x.count);
    for (notesOf(s, x.made).notes(), 0..) |n, i| try near(@as(f64, @floatFromInt(960 * i)), @as(f64, @floatFromInt(n.start)), 24);
    // Half as long, and it has pins.
    s.sound().?.steps = 16;
    s.commit();
    _ = try Session.Pins.add(s, s.sound().?, 0, 48000);
    _ = try Session.Pins.add(s, s.sound().?, 0, 72000);
    try equal(3, Slicer.expect(s.sound().?, .pins).?);
    const y = try Slicer.cut(s, s.sound().?.id, .pins);
    try equal(3, y.count);
    try equal(16, notesOf(s, y.made).steps);
    // Backwards the last one comes first.
    s.sound().?.reverse = true;
    s.commit();
    const z = try Slicer.cut(s, s.sound().?.id, .pins);
    try near(960, @as(f64, @floatFromInt(notesOf(s, z.made).notes()[1].start)), 130);
    s.sound().?.reverse = false;
    s.sound().?.steps = Slicer.most + 1;
    s.commit();
    try std.testing.expectError(error.TooManySlices, Slicer.cut(s, s.sound().?.id, .sixteenths));
    const n = s.strips.items.len;
    s.sound().?.comp.takes[0].muted = true;
    s.commit();
    try std.testing.expectError(error.NothingHeard, Slicer.cut(s, s.sound().?.id, .beats));
    try std.testing.expectError(error.NoSoundToSlice, Slicer.cut(s, null, .beats));
    try equal(n, s.strips.items.len);
}

test "a clip of the timeline is cut at the same place there" {
    const s = try rig(.rock);
    defer s.destroy();
    const Timeline = Session.Timeline;
    const i = s.open.strip;
    const leaf = try Timeline.Leaf.create(s.engine.alloc, s.at(s.open).?);
    const b = Timeline.Block{ .id = Timeline.number(s), .leaf = leaf, .at = 3840, .long = 3840, .from = 960 };
    try Timeline.lay(s.engine.alloc, &s.strips.items[i].line, b, s);
    Timeline.settle(s, i);
    try s.history.mark(s);
    const x = try Slicer.cut(s, b.id, .eighths);
    const at = Timeline.find(s, x.made).?;
    try equal(i + 1, at.strip);
    const block = Timeline.at(s, at);
    try expect(block.at == 3840 and block.long == 3840 and block.from == 960);
    try equal(16, x.count);
}
