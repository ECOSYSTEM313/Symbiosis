//! Takes tracks and devices from one song into another one.
const std = @import("std");
const sig = @import("../rack/signal.zig");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Luggage = @import("luggage.zig");
const Freeze = @import("freeze.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const whole = @import("groups_tests.zig").whole;
const lines = @import("timeline_tests.zig").whole;
const Groups = Session.Groups;
const Timeline = Session.Timeline;
const Tape = Module.Tape;
const Pair = sig.Pair;
const bit = Session.bit;
const bar = Track.bar;
const alloc = std.testing.allocator;
const io = std.testing.io;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;
const refused = std.testing.expectError;

fn wave(hz: f32) !*Tape.Sound {
    const x = try alloc.alloc(Pair, 48000);
    for (x, 0..) |*y, i| y.* = sig.both(0.2 * @sin(@as(f32, @floatFromInt(i)) * hz * 2 * std.math.pi / 48000));
    return .init(alloc, "/nowhere/wave.wav", 48000, x);
}
fn ramp(c: *Session.Slot, m: *const Module, index: u16) !void {
    const w = c.curves().place(.{ .id = m.id, .index = index }, false).?;
    try expect(c.curves().put(w, &.{ .{ .at = 0, .value = 1000, .wheel = w }, .{ .at = bar - 1, .value = 7000, .wheel = w } }));
}
const Song = struct {
    s: *Session,
    kit: *Module,
    macros: *Module,
    filter: *Module,
    /// Track 0 with Grain, then a group with a drum rack and a sound in it, and two
    /// returns behind them.
    const group = 1;
    const drums = 2;
    const sound = 3;
    fn init() !Song {
        const s = try Session.create(alloc, 48000);
        errdefer s.destroy();
        s.stop(0);
        try equal(1, try s.addTrack(.midi));
        const kit = try s.load(1, .{ .kind = .drums }, null);
        try s.setPad(kit.id, 3, .comet);
        s.patch.onPad(kit.id, 3).?.set(0, 7);
        const macros = try s.load(1, .{ .kind = .macros }, null);
        const filter = try s.load(1, .{ .kind = .auto_filter }, null);
        filter.set(0, filter.about.params[0].max);
        try s.patch.lead(.{ .from = macros.id, .macro = 2, .to = filter.id, .index = 0, .low = 0.25, .high = 0.75 });
        try s.patch.lead(.{ .from = macros.id, .macro = 0, .to = s.patch.onPad(kit.id, 3).?.id, .index = 1 });
        try s.blankClip(.{ .strip = 1, .scene = 2 });
        const c = s.at(.{ .strip = 1, .scene = 2 }).?;
        try expect(c.body.notes.clip.add(.{ .start = 0, .length = 240, .lane = Track.drum_lane, .pitch = 39, .velocity = 100 }));
        c.name = .from("Hits");
        try ramp(c, s.patch.onPad(kit.id, 3).?, 0);
        try ramp(c, s.strips.items[1].channel, 1);
        _ = try Timeline.add(s, 1, 2 * bar, c, 3 * bar);
        _ = try Timeline.add(s, 1, 6 * bar, c, bar);
        try equal(2, try s.addTrack(.audio));
        try s.addSound(.{ .strip = 2, .scene = 0 }, try wave(300));
        _ = try s.load(2, .{ .kind = .chorus }, null);
        for (0..2) |_| _ = try s.addTrack(.back);
        _ = try s.load(3, .{ .kind = .reverb }, null);
        s.strips.items[4].name = .from("Far away");
        s.strips.items[1].name = .from("Kit");
        s.strips.items[1].channel.set(0, 61);
        s.strips.items[1].channel.set(Module.first_send, 30);
        s.strips.items[1].channel.set(Module.first_send + 1, 70);
        try equal(group, try Groups.gather(s, bit(1) | bit(2)));
        s.strips.items[group].name = .from("Beat");
        {
            const w = s.time.lanes.place(.{ .id = filter.id, .index = 1 }, false).?;
            try expect(s.time.lanes.put(w, &.{ .{ .at = 0, .value = 0, .wheel = w }, .{ .at = 4 * bar, .value = 8000, .wheel = w } }));
        }
        Timeline.publishLanes(s);
        s.commit();
        try s.history.mark(s);
        return .{ .s = s, .kit = kit, .macros = macros, .filter = filter };
    }
};
fn kinds(s: *const Session, ids: []const u32, want: []const Module.Kind) !void {
    try equal(want.len, ids.len);
    for (ids, want) |id, k| try equal(k, s.patch.find(id).?.kind);
}
/// Another song, whose modules have the numbers of the first one's.
fn elsewhere() !*Session {
    const s = try Session.create(alloc, 48000);
    errdefer s.destroy();
    s.stop(0);
    // Its returns are the other way round, and one of them is missing.
    _ = try s.addTrack(.back);
    s.strips.items[1].name = .from("far away");
    _ = try s.addTrack(.audio);
    for (0..12) |_| _ = try s.load(1, .{ .kind = .crusher }, null);
    try s.history.mark(s);
    return s;
}

test "transferring 16 returns follows names, preserving blank buses, pre taps and automation" {
    const Strip = Module.Strip;
    const source = try Session.create(alloc, 48000);
    defer source.destroy();
    const dest = try Session.create(alloc, 48000);
    defer dest.destroy();
    const m = source.strips.items[0].channel;
    for (0..Module.sends) |k| {
        _ = try source.addTrack(.back);
        _ = try dest.addTrack(.back);
        m.set(Strip.sendIndex(k), if (k == 15) 0 else @intCast(k + 20));
        m.set(Strip.tapIndex(k), @intCast(k % 2));
    }
    // Swap A and P and leave fourteen indistinguishable unnamed buses in between.
    source.strips.items[1].name = .from("Spring");
    source.strips.items[16].name = .from("Dub");
    dest.strips.items[1].name = .from("DUB");
    dest.strips.items[16].name = .from("Spring");
    m.set(Strip.trim, -75);
    m.set(Strip.width, 121);
    m.set(Strip.cue, 36);
    m.set(Strip.drive, 48);
    const spot = Session.Spot{ .strip = 0, .scene = 2 };
    try source.newClip(spot);
    const clip = source.at(spot).?;
    try ramp(clip, m, @intCast(Strip.sendIndex(15)));
    _ = try Timeline.add(source, 0, 0, clip, bar);
    const w = source.time.lanes.place(.{ .id = m.id, .index = Module.first_send }, false).?;
    try expect(source.time.lanes.put(w, &.{.{ .at = 0, .value = 4000, .wheel = w }}));
    const bytes = try Luggage.write(alloc, source, bit(0));
    defer alloc.free(bytes);
    const imported = try Luggage.take(alloc, dest, bytes, &.{}, null);
    try equal(0, imported.sends);
    const track = &dest.strips.items[imported.first];
    const copy = track.channel;
    for (0..Module.sends) |k| {
        const to = if (k == 0 or k == 15) 15 - k else k;
        try equal(m.get(Strip.sendIndex(k)), copy.get(Strip.sendIndex(to)));
        try equal(m.get(Strip.tapIndex(k)), copy.get(Strip.tapIndex(to)));
    }
    for ([_]usize{ Strip.trim, Strip.width, Strip.cue, Strip.drive }) |i| try equal(m.get(i), copy.get(i));
    for ([_]*Session.Slot{ track.clips[2].?, &track.line.items[0].leaf.slot }) |slot| {
        try expect(slot.lanes().lookup(.{ .id = copy.id, .index = Module.first_send }) != null);
    }
    try expect(dest.time.lanes.lookup(.{ .id = copy.id, .index = @intCast(Strip.sendIndex(15)) }) != null);
}

test "track transfer keeps direct channel sends and counts missing automated returns once" {
    const Strip = Module.Strip;
    const source = try Session.create(alloc, 48000);
    defer source.destroy();
    const dest = try Session.create(alloc, 48000);
    defer dest.destroy();
    const second = try source.addTrack(.midi);
    const m = source.strips.items[0].channel;
    try source.patch.connect(m, 16, source.strips.items[second].channel, 0);
    const level: u16 = @intCast(Strip.sendIndex(15));
    m.set(level, 74);
    m.set(Strip.tapIndex(15), 1);
    const spot = Session.Spot{ .strip = 0, .scene = 2 };
    try source.newClip(spot);
    const clip = source.at(spot).?;
    try ramp(clip, m, level);
    const direct = try Luggage.write(alloc, source, bit(0) | bit(second));
    defer alloc.free(direct);
    const imported = try Luggage.take(alloc, dest, direct, &.{}, null);
    try equal(0, imported.sends);
    const track = &dest.strips.items[imported.first];
    try equal(74, track.channel.get(level));
    try equal(1, track.channel.get(Strip.tapIndex(15)));
    try expect(track.clips[2].?.lanes().lookup(.{ .id = track.channel.id, .index = level }) != null);
    for (dest.patch.cables.items) |c| {
        if (c.from == track.channel.id and c.output == 16 and c.to == dest.strips.items[imported.first + 1].channel.id and c.input == 0) break;
    } else return error.MissingCable;

    _ = try source.addTrack(.back);
    try ramp(clip, m, Module.first_send);
    const w = source.time.lanes.place(.{ .id = m.id, .index = Module.first_send }, false).?;
    try expect(source.time.lanes.put(w, &.{.{ .at = 0, .value = 4096, .wheel = w }}));
    const with_return = try Luggage.write(alloc, source, bit(0) | bit(second));
    defer alloc.free(with_return);
    const other = try Luggage.take(alloc, dest, with_return, &.{}, null);
    try equal(1, other.sends);
    const copied = &dest.strips.items[other.first];
    try expect(copied.clips[2].?.lanes().lookup(.{ .id = copied.channel.id, .index = Module.first_send }) == null);
    try expect(dest.time.lanes.lookup(.{ .id = copied.channel.id, .index = Module.first_send }) == null);
}

test "a group goes into another song, and everything in it still belongs together there" {
    const a = try Song.init();
    defer a.s.destroy();
    const text = try Luggage.write(alloc, a.s, bit(Song.group));
    defer alloc.free(text);
    const s = try elsewhere();
    defer s.destroy();
    const before = try Project.write(alloc, s);
    defer alloc.free(before);
    const x = try Luggage.take(alloc, s, text, &.{}, null);
    try whole(s);
    try lines(s);
    try equal(Luggage.Taken{ .first = 2, .many = 3, .sends = 1, .silent = 1 }, x);
    try equal(6, s.strips.items.len);
    try equal(2, s.open.strip);
    const top = &s.strips.items[2];
    const drums = &s.strips.items[3];
    const sound = &s.strips.items[4];
    try expect(top.group and drums.leader == top.module.id and sound.leader == top.module.id);
    try same("Beat", top.name.text());
    try same("Kit", drums.name.text());
    // Both go through the group, and only the group goes to the master.
    try equal(bit(2), s.leads(3));
    try equal(bit(2), s.leads(4));
    try equal(bit(s.strips.items.len), s.leads(2));
    var room: [Session.longest]u32 = undefined;
    try kinds(s, s.instrument(3, &room), &.{.drums});
    const kit = s.patch.find(room[0]).?;
    try kinds(s, s.chain(3, &room), &.{ .macros, .auto_filter });
    const macros = s.patch.find(room[0]).?;
    const filter = s.patch.find(room[1]).?;
    try kinds(s, s.chain(4, &room), &.{.chorus});
    const pad = s.patch.onPad(kit.id, 3).?;
    try expect(pad.kind == .comet and pad.get(0) == a.s.patch.onPad(a.kit.id, 3).?.get(0));
    try expect(kit != a.kit and kit.id != a.kit.id);
    try equal(a.filter.get(0), filter.get(0));
    try equal(61, drums.channel.get(0));
    // The return with the same name has another letter here.
    try equal(70, drums.channel.get(Module.first_send));
    try equal(0, drums.channel.get(Module.first_send + 1));
    // The macros lead what came with them.
    try equal(2, s.patch.reins.items.len);
    try expect(s.patch.leader(filter.id, 0).?.from == macros.id and s.patch.leader(pad.id, 1).?.from == macros.id);
    try equal(@as(f32, 0.25), s.patch.leader(filter.id, 0).?.low);
    // Clips have their notes and move the knobs of the new devices.
    const c = drums.clips[2].?;
    try same("Hits", c.name.text());
    try equal(1, c.body.notes.clip.notes().len);
    for ([_]*const Module{ pad, drums.channel }, [_]u16{ 0, 1 }) |m, index| try equal(2, c.lanes().of(c.lanes().lookup(.{ .id = m.id, .index = index }).?).len);
    try equal(2, drums.line.items.len);
    try expect(drums.line.items[0].at == 2 * bar and drums.line.items[1].at == 6 * bar);
    try expect(drums.line.items[0].leaf.slot.lanes().lookup(.{ .id = pad.id, .index = 0 }) != null);
    try expect(s.time.lanes.lookup(.{ .id = filter.id, .index = 1 }) != null);
    // One step brings back what was there.
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    s.pick(1);
    const after = try Project.write(alloc, s);
    defer alloc.free(after);
    try same(before, after);
}

test "a single track leaves its group, and sounds as it did" {
    const a = try Song.init();
    defer a.s.destroy();
    a.s.strips.items[Song.drums].channel.set(Module.first_send, 0);
    a.s.strips.items[Song.drums].channel.set(Module.first_send + 1, 0);
    const text = try Luggage.write(alloc, a.s, bit(Song.drums));
    defer alloc.free(text);
    const s = try elsewhere();
    defer s.destroy();
    const x = try Luggage.take(alloc, s, text, &.{}, null);
    try equal(Luggage.Taken{ .first = 2, .many = 1 }, x);
    try equal(0, s.strips.items[2].leader);
    try equal(bit(s.strips.items.len), s.leads(2));
    var loud: [2]f32 = undefined;
    for (&loud, [_]*Session{ a.s, s }, [_]usize{ Song.drums, 2 }) |*l, song, i| {
        song.launch(.{ .strip = i, .scene = 2 });
        song.engine.playing.store(true, .release);
        var buf: [480]Pair = undefined;
        l.* = 0;
        for (0..400) |_| {
            song.engine.render(&buf);
            l.* = @max(l.*, @as(f32, @bitCast(song.strips.items[i].channel.level.load(.monotonic))));
        }
    }
    try expect(loud[0] > 0.01);
    try std.testing.expectApproxEqRel(loud[0], loud[1], 0.1);
}

test "a file tells which tracks it has, and gives any one of them" {
    const a = try Song.init();
    defer a.s.destroy();
    const text = try Project.write(alloc, a.s);
    defer alloc.free(text);
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const all = try Luggage.list(arena.allocator(), text);
    try equal(4, all.len);
    var name0: [@import("../rack/label.zig").room + 8]u8 = undefined;
    for (all, [_][]const u8{ a.s.called(0, &name0), "Beat", "Kit", "Audio" }, [_]Session.Kind{ .midi, .group, .midi, .audio }, 0..) |t, name, sort, i| {
        try same(name, t.name);
        try equal(sort, t.sort);
        try equal(i, t.index);
    }
    try expect(all[2].clips == 1 and all[2].blocks == 2);
    const s = try elsewhere();
    defer s.destroy();
    // Its file is nowhere, so the sound cannot be found.
    const x = try Luggage.take(alloc, s, text, &.{}, Song.sound);
    try equal(Luggage.Taken{ .first = 2, .many = 1, .silent = 1 }, x);
    try equal(.audio, s.strips.items[2].sort());
    // The song that it is from has the sound, and shares it.
    const y = try Luggage.take(alloc, a.s, text, &.{}, Song.sound);
    try equal(0, y.silent);
    const slot = a.s.at(.{ .strip = y.first, .scene = 0 }).?;
    try equal(a.s.at(.{ .strip = Song.sound, .scene = 0 }).?.body.sound.comp.first().?, slot.body.sound.comp.first().?);
    // Returns stay where they are, and so does what is not there.
    try refused(error.NoCopy, Luggage.take(alloc, s, text, &.{}, 4));
    try refused(error.Gone, Luggage.take(alloc, s, text, &.{}, 40));
    try refused(error.NoCopy, Luggage.write(alloc, a.s, bit(a.s.strips.items.len - 1)));
    try refused(error.NoCopy, Luggage.write(alloc, a.s, 0));
}

test "what cannot come leaves the song as it was" {
    const a = try Song.init();
    defer a.s.destroy();
    const text = try Luggage.write(alloc, a.s, bit(Song.group));
    defer alloc.free(text);
    const s = try elsewhere();
    defer s.destroy();
    try refused(error.NotAProject, Luggage.take(alloc, s, "{}", &.{}, null));
    try refused(error.NotAProject, Luggage.take(alloc, s, text[0 .. text.len / 2], &.{}, null));
    const before = try Project.write(alloc, s);
    defer alloc.free(before);
    // Every number of the file may be wrong.
    var random = std.Random.DefaultPrng.init(5);
    const r = random.random();
    var bad: usize = 0;
    for (0..60) |_| {
        const damaged = try alloc.dupe(u8, text);
        defer alloc.free(damaged);
        for (0..3) |_| {
            const at = r.uintLessThan(usize, damaged.len);
            if (std.mem.findAnyPos(u8, damaged, at, "0123456789")) |k| damaged[k] = '0' + r.uintLessThan(u8, 10);
        }
        const many = s.strips.items.len;
        if (Luggage.take(alloc, s, damaged, &.{}, null)) |x| {
            try whole(s);
            for (0..x.many) |_| if (s.strips.items.len > many) try s.removeStrip(x.first);
        } else |_| bad += 1;
        try equal(many, s.strips.items.len);
        try whole(s);
        try lines(s);
    }
    try expect(bad > 0);
    s.pick(1);
    s.prune();
    const after = try Project.write(alloc, s);
    defer alloc.free(after);
    try same(before, after);
    while (s.strips.items.len < Session.max_strips) _ = try s.addTrack(.audio);
    try refused(error.TooManyTracks, Luggage.take(alloc, s, text, &.{}, null));
}

test "a frozen track comes with its devices, and they can be woken there" {
    const a = try Song.init();
    defer a.s.destroy();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var room: [64]u8 = undefined;
    a.s.recorder.io = io;
    a.s.recorder.folder = try std.fmt.bufPrint(&room, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    const j = try Freeze.create(io, a.s, Song.drums, .freeze);
    defer j.destroy();
    while (!j.over()) {
        j.tend();
        try io.sleep(.fromMilliseconds(1), .awake);
    }
    try j.insert(a.s);
    a.s.recorder.folder = "";
    const text = try Luggage.write(alloc, a.s, bit(Song.drums) | bit(0));
    defer alloc.free(text);
    const s = try elsewhere();
    defer s.destroy();
    const x = try Luggage.take(alloc, s, text, &.{}, null);
    try whole(s);
    try equal(2, x.many);
    try equal(0, x.silent);
    try equal(.audio, s.strips.items[3].sort());
    const o = Groups.below(s, 3).?;
    try expect(s.strips.items[o].channel.cold);
    _ = try Freeze.thaw(s, 3);
    try whole(s);
    try equal(.midi, s.strips.items[3].sort());
    try same("Kit", s.strips.items[3].name.text());
}

test "a device goes along as it is, behind the chosen one" {
    const a = try Song.init();
    defer a.s.destroy();
    const s = try elsewhere();
    defer s.destroy();
    var room: [Session.longest]u32 = undefined;
    a.filter.off.store(true, .monotonic);
    for ([_]u32{ a.filter.id, a.kit.id }, 0..) |id, n| {
        const text = try Luggage.writeDevice(alloc, a.s, id);
        defer alloc.free(text);
        if (n == 1) {
            try refused(error.NeedsMidi, Luggage.takeDevice(alloc, s, text, 1, null));
            const m = try Luggage.takeDevice(alloc, s, text, 0, null);
            try kinds(s, s.instrument(0, &room), &.{.drums});
            try equal(a.s.patch.onPad(id, 3).?.get(0), s.patch.onPad(m.id, 3).?.get(0));
            continue;
        }
        const all = s.chain(1, &room);
        const second = all[1];
        const m = try Luggage.takeDevice(alloc, s, text, 1, second);
        try expect(m.off.load(.monotonic));
        for (0..m.params.len) |k| try equal(a.filter.get(k), m.get(k));
        try equal(2, std.mem.findScalar(u32, s.chain(1, &room), m.id).?);
        // Without a chosen one it is the last.
        const last = try Luggage.takeDevice(alloc, s, text, 1, null);
        const now = s.chain(1, &room);
        try equal(last.id, now[now.len - 1]);
    }
    try refused(error.NoCopy, Luggage.writeDevice(alloc, a.s, a.s.strips.items[0].channel.id));
    const lfo = try a.s.load(0, .{ .kind = .lfo }, null);
    try refused(error.NoDeviceCopy, Luggage.writeDevice(alloc, a.s, lfo.id));
    try refused(error.NoPreset, Luggage.takeDevice(alloc, s, "{", 0, null));
}
test "a track takes its skins along, and the other song keeps what it has" {
    const Skin = @import("ui/theme/skin.zig");
    const a = try Song.init();
    defer a.s.destroy();
    var mine = Skin.plain;
    mine.group = .own;
    mine.name = .from("Harbor");
    mine.set(.teal, 0x5fd3c4);
    try a.s.keepSkin(&mine);
    a.filter.skin = mine.name;
    a.s.strips.items[Song.drums].module.skin = .from("Winter");
    const text = try Luggage.write(alloc, a.s, bit(Song.drums));
    defer alloc.free(text);
    for ([_]bool{ false, true }) |has| {
        const s = try Session.create(alloc, 48000);
        defer s.destroy();
        s.stop(0);
        if (has) {
            var other = mine;
            other.set(.teal, 0x112233);
            try s.keepSkin(&other);
        }
        const x = try Luggage.take(alloc, s, text, &.{}, null);
        try same("Winter", s.strips.items[x.first].module.skin.text());
        var found = false;
        for (s.patch.modules.items) |m| found = found or std.mem.eql(u8, m.skin.text(), "Harbor");
        try expect(found);
        try equal(1, s.skins.items.len);
        try equal(@as(u32, if (has) 0x112233 else 0x5fd3c4), s.skinBy("Harbor").?.get(.teal));
    }
}
