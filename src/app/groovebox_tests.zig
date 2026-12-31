const std = @import("std");
const Groovebox = @import("groovebox.zig");
const Session = @import("session.zig");
const Drum = @import("../rack/drum.zig");
const Track = @import("../rack/track.zig");
const Xml = @import("dawproject/xml.zig");
const Sound = @import("sound.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const alloc = std.testing.allocator;

/// A session whose drum clip has these notes and nothing from the sequencer.
fn song() !struct { s: *Session, rack: u32 } {
    const s = try Session.create(alloc, 48000);
    errdefer s.destroy();
    const rack = for (0..s.strips.items.len) |i| {
        if (Groovebox.rackOf(s, i)) |m| break m.id;
    } else return error.NoDrumTrack;
    const i = s.stripOf(rack).?;
    for (s.strips.items, 0..) |*x, k| for (&x.clips, 0..) |*slot, scene| if (slot.* != null and (k != i or scene > 0)) {
        s.show(.{ .strip = k, .scene = scene });
        s.removeClip();
    };
    s.show(.{ .strip = i, .scene = 0 });
    if (s.slot() == null) try s.newClip(s.open);
    const c = &s.slot().?.clip;
    c.sequencer = false;
    c.count = 0;
    c.steps = 16;
    return .{ .s = s, .rack = rack };
}
fn hit(c: *Track.Clip, pad: u8, step: u32, condition: u4, repeats: u5) !void {
    try expect(c.add(.{ .start = step * Track.ticks_per_step, .length = Track.ticks_per_step, .lane = Track.drum_lane, .pitch = @intCast(Drum.first_key + pad), .velocity = 90, .chance = 70, .condition = condition, .repeats = repeats }));
}
fn folderOf(tmp: *const std.testing.TmpDir, buf: []u8) ![]const u8 {
    return std.fmt.bufPrint(buf, ".zig-cache/tmp/{s}", .{tmp.sub_path});
}

test "drum tracks become a groovebox project whose pads, hits and files belong together" {
    const io = std.testing.io;
    const x = try song();
    defer x.s.destroy();
    const s = x.s;
    const rack = s.patch.find(x.rack).?;
    try s.setPad(x.rack, 0, .dust_kick);
    try s.setPad(x.rack, 17, .dust_hat);
    rack.set(Drum.control(Drum.level, 0), 125);
    rack.set(Drum.control(Drum.side, 17), -50);
    rack.set(Drum.control(Drum.choke, 17), 2);
    const c = &s.slot().?.clip;
    try hit(c, 0, 0, 0, 1);
    try hit(c, 17, 6, 0, 4);
    // Every second time only, so the sequence is two bars long.
    try hit(c, 0, 10, 4, 1);
    s.commit();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [128]u8 = undefined;
    const parent = try folderOf(&tmp, &buf);
    const report = try Groovebox.write(io, alloc, s, parent, "Beat & <Friends>");
    try equal(1, report.sequences);
    try equal(5, report.notes);
    try equal(0, report.rounds);

    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("Beat Friends", std.fs.path.basename(report.path()));
    const text = try tmp.dir.readFileAlloc(io, "Beat Friends/Beat Friends.kickPrj", a, .limited(1 << 22));
    const document = try Xml.parse(a, text);
    const root = if (document.is("ROOT")) document else document.child("ROOT").?;
    const program = root.child("PROGRAMS").?.child("PROGRAM").?;
    const files = root.child("FILEMANAGER").?.child("ASSETS").?;
    try equal(report.pads, files.children.items.len);
    var found: usize = 0;
    for (program.child("CLIPS").?.children.items) |pad| {
        // Each pad has a sound that is in the list and on the disk, and that is one.
        const source = pad.child("LAYERS").?.children.items[0].get("source");
        try equal(4, pad.child("LAYERS").?.children.items.len);
        for (files.children.items) |f| {
            if (Xml.eq(f.get("path"), source)) break;
        } else return error.Unlisted;
        const start = Groovebox.home ++ "/Beat Friends/";
        try expect(std.mem.startsWith(u8, source, start));
        const at = try std.fmt.allocPrint(a, "{s}/{s}", .{ report.path(), source[start.len..] });
        const loaded = try Sound.read(io, alloc, at);
        defer loaded.own.destroy();
        const n = try pad.num("keyNote", -1);
        if (n == 0) {
            found += 1;
            try equal(1, try pad.num("gain", 0));
        }
        if (n == 17) {
            found += 1;
            try equal(-0.5, try pad.num("pan", 0));
            try equal(2, try pad.num("muteGroup", 0));
        }
    }
    try equal(2, found);
    const sequence = root.child("SEQUENCES").?.child("SEQUENCE").?;
    try equal(2, try sequence.num("length", 0));
    const track = sequence.child("TRACK").?;
    try std.testing.expectEqualStrings(program.get("id"), track.get("program"));
    const Want = struct { f64, f64, f64 };
    const want = [_]Want{ .{ 0, 0, 0 }, .{ 17, 144, 4 }, .{ 0, 384, 0 }, .{ 17, 528, 4 }, .{ 0, 624, 0 } };
    const notes = track.child("NOTELIST").?.children.items;
    try equal(want.len, notes.len);
    for (want, notes) |w, n| {
        try equal(w[0], try n.num("no", -1));
        try equal(w[1], try n.num("start", -1));
        try equal(w[2], try n.num("ratchet", -1));
        try equal(70, try n.num("probability", -1));
        try equal(90, try n.num("velocity", -1));
        try equal(24, try n.num("length", -1));
    }
    // A second one does not touch the first.
    const again = try Groovebox.write(io, alloc, s, parent, "Beat & <Friends>");
    try std.testing.expectEqualStrings("Beat Friends 2", std.fs.path.basename(again.path()));
}

test "a pad for the groovebox is heard, ends by itself, and is the same twice" {
    const x = try song();
    defer x.s.destroy();
    const s = x.s;
    const rack = s.patch.find(x.rack).?;
    for ([_]@import("drums").Kind{ .dust_kick, .monster_hat, .wolf16, .drumskin }) |kind| {
        try s.setPad(x.rack, 5, kind);
        const voice = s.patch.onPad(x.rack, 5).?;
        const one = try Groovebox.sound(alloc, rack, voice);
        defer alloc.free(one);
        const two = try Groovebox.sound(alloc, rack, voice);
        defer alloc.free(two);
        var peak: f32 = 0;
        for (one) |v| peak = @max(peak, @reduce(.Max, @abs(v)));
        errdefer std.debug.print("{t}: {d} frames, peak {d}\n", .{ kind, one.len, peak });
        try expect(peak > 0.01 and peak < 8 and one.len <= 5 * Groovebox.rate);
        try std.testing.expectEqualSlices(@import("../rack/signal.zig").Pair, one, two);
    }
}

test "a song without drum racks says so and leaves no folder behind" {
    const x = try song();
    defer x.s.destroy();
    for (0..Drum.pads) |i| try x.s.setPad(x.rack, @intCast(i), null);
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    var buf: [128]u8 = undefined;
    try std.testing.expectError(error.NoDrumTrack, Groovebox.write(std.testing.io, alloc, x.s, try folderOf(&tmp, &buf), "Nothing"));
    var it = tmp.dir.iterate();
    try expect(try it.next(std.testing.io) == null);
}
