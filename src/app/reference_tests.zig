//! A made-up record beside a made-up song, from the file to the advice.
const std = @import("std");
const Session = @import("session.zig");
const Writer = @import("writer.zig");
const Reference = @import("reference.zig");
const Apart = @import("apart.zig");
const Advice = @import("advice.zig");
const Bounce = @import("bounce.zig");
const Watershed = @import("watershed");
const Pair = @import("../rack/signal.zig").Pair;
const alloc = std.testing.allocator;
const io = std.testing.io;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

fn tone(hertz: f32, level: f32, frames: usize) ![]Pair {
    const all = try alloc.alloc(Pair, frames);
    for (all, 0..) |*x, i| x.* = @splat(level * @sin(std.math.tau * hertz * @as(f32, @floatFromInt(i)) / 48000));
    return all;
}
/// Takes "apart" by handing out half of the record as drums and half as bass.
fn halves(_: std.Io, _: std.mem.Allocator, _: []const u8, sound: Apart.Part, to: *const [Watershed.count][]Pair, _: Watershed.Set, _: *Watershed.Watch) anyerror!Watershed.Set {
    for ([_]Watershed.Stream{ .drums, .bass }) |stream| {
        for (to[@backingInt(stream)], sound.whole[sound.from..]) |*y, x| y.* = x * @as(Pair, @splat(0.5));
    }
    return .init(.{ .drums = true, .bass = true });
}
fn there(_: std.Io, _: []const u8) anyerror!bool {
    return true;
}
fn wait(r: *Reference, stage: Reference.Stage) !void {
    for (0..20_000) |_| {
        _ = r.tick();
        if (r.stage() == stage) return;
        try io.sleep(.fromMilliseconds(1), .awake);
    }
    return error.TookTooLong;
}

test "compare a reference with the mix, as a whole and by instrument" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer alloc.free(folder);
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.recorder.io = io;
    s.recorder.folder = folder;
    s.stop(0);
    // A kick drum much louder than the bass, in the song.
    for ([_][]const u8{ "Kick", "Sub bass" }, [_]f32{ 60, 110 }, [_]f32{ 0.5, 0.1 }) |name, hertz, level| {
        const sound = try s.recorder.store(alloc, "Song", name, 48000, try tone(hertz, level, 96000));
        const i = try s.addTrack(.audio);
        s.strips.items[i].name = .from(name);
        try s.addSound(.{ .strip = i, .scene = 0 }, sound);
        try equal(if (name[0] == 'K') Session.Stem.drums else Session.Stem.bass, Bounce.guess(s, i));
        s.strips.items[i].launched = 0;
    }
    // The record: a tone in the middle, on both sides.
    const record = try tone(1000, 0.25, 96000);
    defer alloc.free(record);
    var head: [94]u8 = undefined;
    const wav = try std.fmt.allocPrint(alloc, "{s}/Theirs.wav", .{folder});
    defer alloc.free(wav);
    {
        const file = try std.Io.Dir.cwd().createFile(io, wav, .{});
        defer file.close(io);
        const front = Writer.header(&head, 48000, 32, record.len, 0, true);
        try file.writePositionalAll(io, front, 0);
        try file.writePositionalAll(io, std.mem.sliceAsBytes(record), front.len);
    }

    var r = Reference.init(io, alloc);
    defer r.deinit(&s.engine.room);
    try r.workIn(folder);
    r.network = .{ .folder = "", .here = there, .run = halves };
    try std.testing.expectError(error.NoReference, r.compare(s));
    try r.load(&s.engine.room, wav);
    try equal(.loading, r.stage());
    try wait(&r, .ready);
    try equal(null, r.trouble);
    try std.testing.expectEqualStrings("Theirs", r.title());
    try expect(r.theirs.whole.sounds() and r.mine == null);

    const kept = s.bounce;
    try r.compare(s);
    try expect(s.bounce.same(&kept));
    try wait(&r, .ready);
    try equal(null, r.trouble);
    const mine = &r.mine.?;
    try expect(mine.part[@backingInt(Advice.Part.drums)] != null and mine.part[@backingInt(Advice.Part.bass)] != null);
    try expect(mine.part[@backingInt(Advice.Part.voice)] == null);
    try expect(r.theirs.part[@backingInt(Advice.Part.drums)] != null);
    try equal(.nothing, r.missing);
    // What was rendered is gone again.
    try std.testing.expectError(error.FileNotFound, std.Io.Dir.cwd().access(io, r.scratch, .{}));
    var drums = false;
    var low = false;
    for (r.findings.slice()) |*f| {
        if (f.part == .drums and std.mem.startsWith(u8, f.words(), "Your drums sit ")) drums = std.mem.indexOf(u8, f.words(), " higher ") != null;
        if (std.mem.endsWith(u8, f.words(), "more between 60 and 200 Hz.")) low = true;
    }
    try expect(drums and low);

    // Heard in place of the mix, at its loudness.
    r.flip(&s.engine.room, null);
    try expect(s.engine.room.other.load(.monotonic));
    try expect(@abs(r.gain - (mine.whole.integrated - r.theirs.whole.integrated)) < 0.1 or !r.matched);
    r.flip(&s.engine.room, null);
    try expect(!s.engine.room.other.load(.monotonic));
    // Put away in the middle of a comparison, nothing is left.
    try r.compare(s);
    r.clear(&s.engine.room);
    try equal(.empty, r.stage());
    try equal(null, s.engine.room.record.load(.monotonic));
}
