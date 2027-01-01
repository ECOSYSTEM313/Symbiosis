//! Tests of Starling in the song: sounds that become notes, tracks that play what it
//! hears, and all of that with the mouse.
const std = @import("std");
const midi = @import("midi");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Ear = @import("../starling.zig");
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const Pair = @import("../../rack/signal.zig").Pair;
const Test = @import("tests.zig").Test;
const Curves = Track.Curves;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;
const near = std.testing.expectApproxEqAbs;
const alloc = std.testing.allocator;
const io = std.testing.io;

/// Half a second for each of these keys.
const tune = [_]u7{ 57, 60, 64, 62 };
/// The window with that on an audio track, two seconds at 120, which is one bar.
const Rig = struct {
    t: Test,
    spot: Session.Spot,
    fn init() !Rig {
        const t = try Test.init();
        errdefer t.deinit();
        const s = t.s;
        s.engine.tempo.store(120, .monotonic);
        const spot = Session.Spot{ .strip = try s.addTrack(.audio), .scene = 2 };
        const frames = try alloc.alloc(Pair, 96000);
        var phase: f64 = 0;
        for (frames, 0..) |*f, k| {
            const at = @as(f64, @floatFromInt(k % 24000)) / 48000;
            // The third note slides up by a semitone in its second half.
            const slide: f64 = if (k / 24000 == 2) std.math.clamp((at - 0.2) / 0.1, 0, 1) * 0.45 else 0;
            phase += 440 * @exp2((@as(f64, @floatFromInt(tune[k / 24000])) + slide - 69) / 12) / 48000;
            const env = @min(1, at / 0.005) * @min(1, (0.45 - @min(0.45, at)) / 0.01);
            f.* = @splat(@floatCast((@sin(2 * std.math.pi * phase) + 0.5 * @sin(4 * std.math.pi * phase)) * 0.4 * env));
        }
        const x = try Module.Tape.Sound.init(alloc, "Song", 48000, frames);
        x.tempo = 120;
        try s.addSound(spot, x);
        const c = &s.at(spot).?.body.sound;
        c.warp = .beats;
        c.steps = 16;
        c.comp.takes[0].tempo = 12000;
        s.show(spot);
        t.ui.tab = .clip;
        try s.history.mark(s);
        return .{ .t = t, .spot = spot };
    }
    fn deinit(r: *const Rig) void {
        r.t.deinit();
    }
    fn hear(r: *const Rig, what: Ui.Birds.Press) !void {
        try r.t.click(.{ .bird_job = what });
        try r.wait();
    }
    fn wait(r: *const Rig) !void {
        while (r.t.ui.birds.job != null) {
            _ = r.t.ui.tick(r.t.s);
            r.t.ui.draw(r.t.s);
            try io.sleep(.fromMilliseconds(1), .awake);
        }
    }
    fn made(r: *const Rig) *const Track.Clip {
        return &r.t.s.clipBy(r.t.ui.birds.last.?.made).?.body.notes.clip;
    }
    fn sound(r: *const Rig) *Module.Tape.Clip {
        return &r.t.s.at(r.spot).?.body.sound;
    }
    fn plays(r: *const Rig, keys: []const u7) !void {
        const all = r.made().notes();
        errdefer for (all) |n| std.debug.print("{d}+{d} {d} v{d}\n", .{ n.start, n.length, n.pitch, n.velocity });
        try equal(keys.len, all.len);
        for (all, keys, 0..) |n, k, i| {
            try equal(k, n.pitch);
            // Within ten milliseconds of their beats.
            try near(@as(f64, @floatFromInt(960 * i)), @as(f64, @floatFromInt(n.start)), 25);
            try expect(n.length > 700 and n.length <= 960);
        }
    }
};
test "a click makes notes of a sound, on a track beside it, and one step takes them back" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.t.s;
    try r.hear(.melody);
    try r.plays(&tune);
    try equal(3, s.strips.items.len);
    try expect(std.meta.eql(s.open, r.spot) and s.strips.items[2].sort() == .midi);
    try same("Melody", s.strips.items[2].name.text());
    try expect(s.strips.items[2].clips[2] != null and s.strips.items[1].clips[2] != null);
    try same("4 notes of Song on the track Melody. Launch scene 3 to hear both.", r.t.ui.status);
    r.t.ui.command(s, .undo);
    try equal(2, s.strips.items.len);
    // What can be changed about them has gone with them.
    try r.t.gone(.{ .bird_job = .more });
    r.t.ui.command(s, .redo);
    try equal(3, s.strips.items.len);
    // It can be heard.
    s.launch(.{ .strip = 2, .scene = 2 });
    s.engine.playing.store(true, .release);
    var room: [512]Pair = undefined;
    var peak: f32 = 0;
    for (0..200) |_| {
        s.engine.render(&room);
        for (room) |x| peak = @max(peak, @abs(x[0]));
    }
    try expect(peak > 0.01);
}
test "notes come out as the clip is heard: higher, backwards and at another tempo" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.t.s;
    r.sound().transpose = 3;
    try r.hear(.melody);
    try r.plays(&.{ 60, 63, 67, 65 });
    r.sound().transpose = 0;
    r.sound().reverse = true;
    try r.hear(.melody);
    const all = r.made().notes();
    try equal(4, all.len);
    for (all, [_]u7{ 62, 64, 60, 57 }) |n, k| try equal(k, n.pitch);
    try near(3840, @as(f64, @floatFromInt(all[3].start + all[3].length)), 25);
    r.sound().reverse = false;
    // A song that goes twice as fast plays the same beats, and like a tape an octave
    // higher.
    r.sound().warp = .repitch;
    s.engine.tempo.store(240, .monotonic);
    try r.hear(.melody);
    try r.plays(&.{ 69, 72, 76, 74 });
    // Without warping, more beats go by, so the clip hears half of it.
    r.sound().warp = .off;
    s.engine.tempo.store(60, .monotonic);
    r.sound().steps = 8;
    try r.hear(.melody);
    const slow = r.made().notes();
    try equal(4, slow.len);
    for (slow, tune, 0..) |n, k, i| {
        try equal(k, n.pitch);
        try near(@as(f64, @floatFromInt(480 * i)), @as(f64, @floatFromInt(n.start)), 15);
    }
}
test "the wheel goes along if somebody wants that, and what somebody has changed stays" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.t.s;
    try r.hear(.melody);
    const w = Curves.Wheel.of(0, midi.bend, null);
    try equal(0, r.made().curves.of(w).len);
    try r.t.click(.{ .bird_job = .bends });
    const curve = r.made().curves.of(w);
    try expect(curve.len > 2 and curve.len < 60);
    try near(0, Curves.at(curve, 2000) / 8192 * 2, 0.06);
    try near(0.45, Curves.at(curve, 2700) / 8192 * 2, 0.06);
    try r.plays(&tune);
    try r.t.click(.{ .bird_job = .bends });
    try equal(0, r.made().curves.of(w).len);
    r.t.ui.command(s, .undo);
    try expect(r.made().curves.of(w).len > 2);
    r.t.ui.command(s, .redo);
    // There is nothing more to hear in this, and never less than before.
    for (0..6) |_| try r.t.click(.{ .bird_job = .more });
    try expect(r.made().count >= 4);
    try equal(1, r.t.ui.birds.last.?.sense);
    const c = &s.benchBy(r.t.ui.birds.last.?.made).?.body.notes.clip;
    c.played[0].pitch = 40;
    try r.t.click(.{ .bird_job = .fewer });
    try same("Somebody has changed these notes, so they stay as they are.", r.t.ui.status);
    try equal(40, r.made().played[0].pitch);
}
test "on the timeline the notes lie where the sound does" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.t.s;
    const id = try Session.Timeline.add(s, 1, 3840 * 2, s.at(r.spot).?, null);
    try Session.Timeline.trim(s, id, 3840 * 2 + 120, 3840 * 3);
    const fades = Session.Timeline.Edges{ .up = 240, .down = 600 };
    try Session.Timeline.setEdges(s, id, fades);
    try Session.Timeline.show(s, id);
    r.t.ui.view = .timeline;
    try r.hear(.melody);
    const at = Session.Timeline.find(s, r.t.ui.birds.last.?.made).?;
    try equal(2, at.strip);
    const notes = Session.Timeline.at(s, at);
    try equal(3840 * 2 + 120, notes.at);
    try equal(120, notes.from);
    try equal(3840 - 120, notes.long);
    try expect(!notes.edges.any());
    try r.plays(&tune);
    try r.t.click(.{ .bird_job = .bends });
    try expect(r.made().curves.count > 0);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const loaded = try Project.read(alloc, 48000, text);
    defer loaded.destroy();
    const audio = loaded.strips.items[1].line.items[0];
    const midi_block = loaded.strips.items[2].line.items[0];
    try equal(fades, audio.edges);
    try expect(!midi_block.edges.any());
    try equal(audio.at, midi_block.at);
    try equal(audio.from, midi_block.from);
    try equal(audio.long, midi_block.long);
}
test "in a group the notes stay in it, and drums get their own kit" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.t.s;
    s.show(.{ .strip = 1, .scene = 2 });
    r.t.ui.command(s, .group);
    const g = for (s.strips.items, 0..) |*x, k| {
        if (x.group) break k;
    } else return error.NoGroup;
    s.show(.{ .strip = g + 1, .scene = 2 });
    try r.hear(.hits);
    const i = s.trackBy(r.t.ui.birds.last.?.made).?;
    try equal(g, Session.Groups.over(s, i).?);
    try expect(s.drummed(i) and r.made().notes()[0].lane == Track.drum_lane);
}
test "a clip that is silent, empty, gone or no sound says why nothing comes" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.t.s;
    const ui = r.t.ui;
    s.show(.{ .strip = 0, .scene = 0 });
    Ui.Birds.press(ui, s, .melody);
    try same("Open a sound clip first. Starling hears the notes of sounds.", ui.status);
    s.show(r.spot);
    // It has changed while somebody listened.
    try r.t.click(.{ .bird_job = .chords });
    r.sound().transpose = 1;
    try r.wait();
    try same("This clip plays something else by now. Try it once more.", ui.status);
    try r.t.click(.{ .bird_job = .chords });
    s.remove(r.spot);
    try r.wait();
    try same("The clip that this was about is not here any more.", ui.status);
    try equal(2, s.strips.items.len);
    // Nothing in it.
    const frames = try alloc.alloc(Pair, 48000);
    @memset(frames, @splat(0));
    try s.addSound(r.spot, try .init(alloc, "Nothing", 48000, frames));
    s.show(r.spot);
    try r.hear(.melody);
    try same("Starling hears no notes in this clip.", ui.status);
    // The window can close at any time.
    try r.t.click(.{ .bird_job = .hits });
}
/// There is no memory a single time, and then there is again.
const Once = struct {
    from: std.mem.Allocator,
    left: usize,
    fn allocator(o: *Once) std.mem.Allocator {
        return .{ .ptr = o, .vtable = &.{ .alloc = give, .resize = resize, .remap = remap, .free = free } };
    }
    fn give(x: *anyopaque, n: usize, a: std.mem.Alignment, at: usize) ?[*]u8 {
        const o: *Once = @ptrCast(@alignCast(x));
        defer o.left -%= 1;
        return if (o.left == 0) null else o.from.rawAlloc(n, a, at);
    }
    fn resize(x: *anyopaque, m: []u8, a: std.mem.Alignment, n: usize, at: usize) bool {
        return @as(*Once, @ptrCast(@alignCast(x))).from.rawResize(m, a, n, at);
    }
    fn remap(x: *anyopaque, m: []u8, a: std.mem.Alignment, n: usize, at: usize) ?[*]u8 {
        return @as(*Once, @ptrCast(@alignCast(x))).from.rawRemap(m, a, n, at);
    }
    fn free(x: *anyopaque, m: []u8, a: std.mem.Alignment, at: usize) void {
        @as(*Once, @ptrCast(@alignCast(x))).from.rawFree(m, a, at);
    }
};
test "without memory everything stays as it was" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.t.s;
    var k: usize = 0;
    const real = s.engine.alloc;
    while (k < 400) : (k += 1) {
        const j = try Ear.create(s, s.at(r.spot).?.id(), .melody);
        defer j.destroy();
        try j.start();
        while (!j.over()) try io.sleep(.fromMilliseconds(1), .awake);
        const before = .{ s.strips.items.len, s.patch.modules.items.len, s.patch.cables.items.len };
        var once = Once{ .from = real, .left = k };
        s.engine.alloc = once.allocator();
        s.patch.alloc = once.allocator();
        const result = j.insert(s);
        s.engine.alloc = real;
        s.patch.alloc = real;
        // Some of it can do without.
        if (result) |_| {
            if (once.left <= k) break;
            r.t.ui.command(s, .undo);
            continue;
        } else |e| try equal(error.OutOfMemory, e);
        try equal(before, .{ s.strips.items.len, s.patch.modules.items.len, s.patch.cables.items.len });
    }
    try expect(k > 5 and k < 400);
    try equal(3, s.strips.items.len);
}

test "a track can listen to a Starling, and a project keeps that" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.t.s;
    const bird = try s.load(1, .{ .kind = .starling }, null);
    s.show(.{ .strip = 0, .scene = 0 });
    var buf: [120]u8 = undefined;
    // Backwards from "When open" is the last one, which is the bird.
    try Session.Ears.next(s, 0, -1);
    try expect(std.mem.startsWith(u8, Session.Ears.from(s, 0, &buf), "Starling P06: "));
    try expect(Session.Ears.own(s, 0));
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const other = try Project.read(alloc, 48000, text);
    defer other.destroy();
    try expect(std.mem.startsWith(u8, Session.Ears.from(other, 0, &buf), "Starling P06: "));
    // The sound plays the synth of that track.
    s.launch(r.spot);
    s.engine.playing.store(true, .release);
    var room: [512]Pair = undefined;
    var most: usize = 0;
    for (0..190) |_| {
        s.engine.render(&room);
        most = @max(most, s.strips.items[0].module.state.track.down);
    }
    try equal(1, most);
    try Session.Ears.next(s, 0, 1);
    try same("When open", Session.Ears.from(s, 0, &buf));
    try expect(!Session.Ears.own(s, 0));
    for (0..4) |_| s.engine.render(&room);
    try equal(0, s.strips.items[0].module.state.track.down);
    // A track that it hears itself is passed over.
    _ = try s.load(0, .{ .kind = .starling }, null);
    s.patch.disconnect(.{ .from = bird.id, .output = 1, .to = s.strips.items[0].module.id, .input = 0 });
    try s.removeModule(bird.id);
    try Session.Ears.next(s, 0, -1);
    try expect(Session.Ears.plugged(s, 0) == null);
}
test "one click makes a track that plays along" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.t.s;
    const bird = try s.load(1, .{ .kind = .starling }, null);
    s.show(.{ .strip = 1, .scene = 2 });
    r.t.ui.tab = .devices;
    try r.t.click(.{ .bird = bird.id });
    try equal(3, s.strips.items.len);
    try expect(Session.Ears.plugged(s, 2).?.from == bird.id);
    r.t.ui.command(s, .undo);
    try equal(2, s.strips.items.len);
}
test "in a low window the buttons are there without their headings, and nothing sticks out" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.t.s;
    const ui = r.t.ui;
    try r.hear(.melody);
    s.show(r.spot);
    for ([_][2]i32{ .{ 1000, 640 }, .{ 1480, 900 } }) |size| for ([_]i32{ 240, 276, 320, 396 }) |tall| {
        ui.screen.resize(size[0], size[1]);
        ui.tab = .clip;
        ui.tall.set(.clip, tall);
        ui.draw(s);
        var ways: usize = 0;
        var more: usize = 0;
        for (ui.hits[0..ui.count]) |*h| {
            if (h.action != .bird_job) continue;
            switch (h.action.bird_job) {
                .melody, .bass, .chords, .hits => ways += 1,
                .cl1 => {},
                else => more += 1,
            }
            try expect(h.at.x >= 0 and h.at.y + h.at.h <= size[1]);
        }
        try equal(4, ways);
        try expect(more == 0 or more == 3);
        if (tall == 396) try equal(3, more);
    };
}
test "the copy of a track that listens to a Starling listens to it as well" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.t.s;
    const bird = try s.load(1, .{ .kind = .starling }, null);
    try Session.Ears.follow(s, bird.id);
    const i = s.strips.items.len - 1;
    try expect(Session.Ears.plugged(s, i).?.from == bird.id);
    try Project.copyTrack(alloc, s, i);
    try expect(Session.Ears.plugged(s, i + 1).?.from == bird.id);
    // A copy of the bird's own track has a bird of its own, and nobody listens to that.
    try Project.copyTrack(alloc, s, 1);
    var birds: usize = 0;
    for (s.patch.modules.items) |m| birds += @intFromBool(m.kind == .starling);
    try equal(2, birds);
    try expect(Session.Ears.plugged(s, i).?.from == bird.id);
    var room: [512]Pair = undefined;
    for (0..20) |_| s.engine.render(&room);
}

test "CL1 instrument and singer actions create editable notes and preserve the source" {
    for ([_]Ui.Birds.Press{ .cl1_pitch, .cl1_voice }) |method| {
        var r = try Rig.init();
        defer r.deinit();
        const s = r.t.s;
        const ui = r.t.ui;
        const source = r.sound().id;
        ui.tall.set(.clip, 396);
        try r.t.click(.{ .bird_job = .cl1 });
        try expect(ui.birds.cl1);
        try r.hear(method);
        const job = ui.birds.last orelse {
            std.debug.print("CL1 action failed: {s}\n", .{ui.status});
            return error.NoMidi;
        };
        try expect(job.bends);
        try equal(source, r.sound().id);
        try expect(!r.sound().comp.takes[0].muted);
        try equal(3, s.strips.items.len);
        try same(if (method == .cl1_pitch) "CL1 Pitch" else "CL1 Voice", s.strips.items[2].name.text());
        const found = r.made();
        try expect(found.count > 0);
        try equal(57, found.notes()[0].pitch);
        for (found.notes()) |n| try expect(n.length > 0 and n.start + n.length <= found.length());
        const w = Curves.Wheel.of(0, midi.bend, null);
        try expect(found.curves.of(w).len > 0);
        try r.t.click(.{ .bird_job = .bends });
        try equal(0, r.made().curves.of(w).len);
        ui.command(s, .undo);
        try expect(r.made().curves.of(w).len > 0);
        ui.command(s, .undo);
        try equal(2, s.strips.items.len);
        try equal(source, r.sound().id);
        try r.t.click(.{ .bird_job = .cl1 });
        try expect(!ui.birds.cl1);
    }
}

test "CL1 cancellation after analysis still prevents MIDI insertion" {
    var r = try Rig.init();
    defer r.deinit();
    const ui = r.t.ui;
    try r.t.click(.{ .bird_job = .cl1 });
    try r.t.click(.{ .bird_job = .cl1_pitch });
    const j = ui.birds.job.?;
    while (!j.over()) try io.sleep(.fromMilliseconds(1), .awake);
    Ui.Birds.press(ui, r.t.s, .stop);
    try r.wait();
    try equal(2, r.t.s.strips.items.len);
    try expect(ui.birds.last == null);
}

test "CL1 Pitch follows reversed repitched clips and saves the pitch wheel with the notes" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.t.s;
    r.sound().reverse = true;
    r.sound().warp = .repitch;
    s.engine.tempo.store(240, .monotonic);
    try r.t.click(.{ .bird_job = .cl1 });
    try r.hear(.cl1_pitch);
    const c = r.made();
    const notes = c.notes();
    try expect(notes.len >= 4);
    try equal(74, notes[0].pitch);
    try equal(69, notes[notes.len - 1].pitch);
    const w = Curves.Wheel.of(0, midi.bend, null);
    const wheel = c.curves.of(w);
    try expect(wheel.len > 2);
    // The original rising slide at the end of note three is now falling in note two.
    try near(0.45, Curves.at(wheel, 1140) / 8192 * 2, 0.1);
    try near(0, Curves.at(wheel, 1740) / 8192 * 2, 0.1);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const back = try Project.read(alloc, 48000, text);
    defer back.destroy();
    const saved = &back.strips.items[2].clips[2].?.body.notes.clip;
    try equal(notes.len, saved.notes().len);
    try std.testing.expectEqualDeep(wheel, saved.curves.of(w));
}

test "CL1 Analysis starter opens the bundled S5 audio, tracks A3 and keeps the Morph instrument" {
    const s = try Project.load(io, alloc, 48000, "CL1/CL1 Analysis.symbiosis");
    defer s.destroy();
    try equal(2, s.strips.items.len);
    const source = s.opened().?.id();
    // Each one-second stage of the S5 comparison has the same A3 attack.
    for ([_]Ear.Method{ .cl1_pitch, .cl1_voice }) |method| {
        const job = try Ear.create(s, source, .melody);
        defer job.destroy();
        try equal(288000, job.lead.sound.?.frames.len);
        job.method = method;
        job.bends = true;
        try job.start();
        while (!job.over()) try io.sleep(.fromMilliseconds(1), .awake);
        if (job.trouble) |err| return err;
        try job.insert(s);
        const notes = s.clipBy(job.made).?.body.notes.clip.notes();
        try equal(6, notes.len);
        for (notes, 0..) |n, i| {
            try equal(57, n.pitch);
            try near(@as(f64, @floatFromInt(i * 1920)), @as(f64, @floatFromInt(n.start)), 40);
        }
    }
    try equal(4, s.strips.items.len);
    try same("CL1 Morph", s.strips.items[3].name.text());
    try expect(s.clipBy(source).?.body == .sound);
    for (s.patch.modules.items) |m| if (m.kind == .cl1_morph) return;
    return error.MissingMorph;
}
