//! Write a Chrono performance one instrument at a time. The worker owns the
//! MIDI idea, the role order and the player's controls. Neither the live rack
//! nor the score importer's part limit determines the size of this file.
const std = @import("std");
const Wide = @import("wide").Value;
const theory = @import("theory");
const Track = @import("../rack/track.zig");
const Clip = Track.Clip;
const Model = @import("comp_model.zig");
const Export = @This();
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

// Standard MIDI format 1. Reserve one track for the conductor and another
// for the original idea. The track count in MThd is an unsigned 16-bit value.
pub const max_parts = std.math.maxInt(u16) - 2;
const State = enum(u8) { running, cancelling, publishing, done };

io: std.Io,
alloc: Allocator,
path: []const u8,
source: Clip,
tempo: f64,
parts: usize,
opts: Model.Options,
roles: []const Model.Role,
thread: std.Thread = undefined,
state: Wide(State) = .init(.running),
progress: std.atomic.Value(u32) = .init(0),
/// Read after over() returns true.
trouble: ?anyerror = null,

pub fn start(io: std.Io, alloc: Allocator, path: []const u8, source: *const Clip, tempo: f64, parts: usize, opts: Model.Options, roles: []const Model.Role) !*Export {
    if (parts == 0 or parts > max_parts or opts.part > std.math.maxInt(usize) - (parts - 1)) return error.TooManyParts;
    if (!std.math.isFinite(tempo) or tempo < 4 or tempo > 960) return error.InvalidTempo;
    if (source.steps == 0 or source.steps > Clip.max_steps) return error.NoMidi;
    const j = try alloc.create(Export);
    errdefer alloc.destroy(j);
    const dest = try alloc.dupe(u8, path);
    errdefer alloc.free(dest);
    const order = try alloc.dupe(Model.Role, roles[0..@min(roles.len, parts)]);
    errdefer alloc.free(order);
    j.* = .{ .io = io, .alloc = alloc, .path = dest, .source = source.*, .tempo = tempo, .parts = parts, .opts = opts, .roles = order };
    j.thread = try std.Thread.spawn(.{}, work, .{j});
    return j;
}

pub fn destroy(j: *Export) void {
    j.cancel();
    j.thread.join();
    j.alloc.free(j.roles);
    j.alloc.free(j.path);
    j.alloc.destroy(j);
}

/// Once the final rename begins, the job reports the actual outcome.
pub fn cancel(j: *Export) void {
    _ = j.state.cmpxchgStrong(.running, .cancelling, .monotonic, .monotonic);
}
pub fn over(j: *const Export) bool {
    return j.state.load(.acquire) == .done;
}
/// Thousandths, with 1000 reserved for a successfully published file.
pub fn share(j: *const Export) u32 {
    return j.progress.load(.monotonic);
}
fn work(j: *Export) void {
    j.write() catch |e| {
        j.trouble = e;
    };
    j.state.store(.done, .release);
}
fn check(j: *const Export) !void {
    if (j.state.load(.monotonic) == .cancelling) return error.Cancelled;
}

fn write(j: *Export) !void {
    try j.check();
    const a = j.alloc;
    var model = try Model.learn(a, &j.source);
    defer model.deinit(a);
    var tmp = try std.Io.Dir.cwd().createFileAtomic(j.io, j.path, .{ .replace = true });
    defer tmp.deinit(j.io);
    var buffer: [32768]u8 = undefined;
    var file = tmp.file.writer(j.io, &buffer);
    const out = &file.interface;
    j.stream(out, &model) catch |e| return file.err orelse e;
    out.flush() catch |e| return file.err orelse e;
    try tmp.file.sync(j.io);
    if (j.state.cmpxchgStrong(.running, .publishing, .monotonic, .monotonic) != null) return error.Cancelled;
    try tmp.replace(j.io);
    j.progress.store(1000, .monotonic);
}

fn stream(j: *Export, out: *Writer, model: *const Model) !void {
    const alloc = j.alloc;
    var data: Writer.Allocating = .init(alloc);
    defer data.deinit();
    const t = &data.writer;
    const end: u32 = @intCast(j.source.length());
    const meter = theory.write.meters[j.source.meter];
    const micros: u32 = @intFromFloat(@round(60_000_000 / j.tempo));
    try out.writeAll("MThd\x00\x00\x00\x06\x00\x01");
    try out.writeInt(u16, @intCast(j.parts + 2), .big);
    try out.writeInt(u16, theory.write.beat, .big);
    try name(t, "Chrono Players");
    try t.writeAll(&.{ 0, 0xff, 0x51, 3, @truncate(micros >> 16), @truncate(micros >> 8), @truncate(micros) });
    try t.writeAll(&.{ 0, 0xff, 0x58, 4, meter.beats, std.math.log2_int(u8, meter.unit), if (meter.triple()) 36 else 24, 8 });
    try flushTrack(out, &data, end);

    var events: std.ArrayList(Event) = .empty;
    defer events.deinit(alloc);
    try j.notes(&j.source, &events, 0);
    try part(out, &data, "Source", events.items, end);
    const clip = try alloc.create(Clip);
    defer alloc.destroy(clip);
    clip.* = .{ .sequencer = false, .steps = j.source.steps, .meter = j.source.meter };
    // Standard MIDI has only 16 channels per port. Keep instruments on
    // separate named tracks and cycle pitched channels around channel 10.
    var channel: u8 = 1;
    for (0..j.parts) |i| {
        try j.check();
        var opts = j.opts;
        opts.part += i;
        if (j.roles.len > 0) opts.role = j.roles[i % j.roles.len];
        clip.count = 0;
        try model.write(clip, opts);
        events.clearRetainingCapacity();
        try j.notes(clip, &events, if (opts.role == .drums) 9 else channel);
        if (opts.role != .drums) channel = if (channel == 8) 10 else (channel + 1) % 16;
        var buf: [48]u8 = undefined;
        const title = try std.fmt.bufPrint(&buf, "{d} {s}", .{ i + 1, @tagName(opts.role) });
        try part(out, &data, title, events.items, end);
        j.progress.store(@intCast((i + 1) * 999 / j.parts), .monotonic);
    }
}

const Event = struct {
    tick: u32,
    channel: u8,
    pitch: u7,
    velocity: u7,

    fn before(_: void, a: Event, b: Event) bool {
        if (a.tick != b.tick) return a.tick < b.tick;
        // On a retrigger the old note must end before the new attack.
        return a.velocity == 0 and b.velocity != 0;
    }
};

fn add(events: *std.ArrayList(Event), a: Allocator, channel: u8, pitch: u7, velocity: u7, start_tick: i64, end_tick: i64, limit: i64) !void {
    const on = @max(0, start_tick);
    const off = @min(limit, end_tick);
    if (off <= on or velocity == 0) return;
    try events.appendSlice(a, &.{
        .{ .tick = @intCast(on), .channel = channel, .pitch = pitch, .velocity = velocity },
        .{ .tick = @intCast(off), .channel = channel, .pitch = pitch, .velocity = 0 },
    });
}

/// Capture one pass, including pad voicings, conditional notes, articulation,
/// repeated attacks and the same sequencer output that the piano roll shows.
fn notes(j: *const Export, c: *const Clip, events: *std.ArrayList(Event), channel: u8) !void {
    const limit = c.length();
    for (c.notes()) |n| {
        if (n.start >= limit or !n.comes(0) or n.velocity == 0) continue;
        const voice = c.voicing(n);
        const count: i64 = @min(voice.long, @max(1, n.repeats));
        for (0..voice.count()) |k| {
            const tone = voice.tone(k);
            var from: i64 = n.start;
            var r: i64 = 1;
            while (r <= count and from < limit) : (r += 1) {
                const to = @as(i64, n.start) + @divTrunc(r * voice.long, count);
                try add(events, j.alloc, if (voice.lane == Track.drum_lane) 9 else channel, tone.pitch, tone.velocity, from, to, limit);
                from = to;
            }
        }
    }
    if (c.sequencer) {
        const lister = try j.alloc.create(Track.Lister);
        defer j.alloc.destroy(lister);
        lister.* = .{};
        for (lister.sequenceAt(c, 0, 0)) |m| {
            try add(events, j.alloc, if (m.lane == Track.drum_lane) 9 else channel, m.pitch, m.velocity, m.tick, m.end, limit);
        }
    }
}

fn part(out: *Writer, data: *Writer.Allocating, title: []const u8, events: []Event, end: u32) !void {
    if (events.len == 0) return error.NoMidi;
    std.mem.sort(Event, events, {}, Event.before);
    const t = &data.writer;
    try name(t, title);
    var tick: u32 = 0;
    for (events) |e| {
        try delta(t, e.tick - tick);
        tick = e.tick;
        const status: u8 = if (e.velocity == 0) 0x80 else 0x90;
        try t.writeAll(&.{ status | e.channel, e.pitch, e.velocity });
    }
    try flushTrack(out, data, end - tick);
}

fn name(w: *Writer, title: []const u8) !void {
    try w.writeAll(&.{ 0, 0xff, 3, @intCast(title.len) });
    try w.writeAll(title);
}
fn delta(w: *Writer, ticks: u32) !void {
    var shift: u5 = 21;
    while (shift > 0 and ticks >> shift == 0) shift -= 7;
    while (shift > 0) : (shift -= 7) try w.writeByte(0x80 | @as(u8, @truncate((ticks >> shift) & 127)));
    try w.writeByte(@truncate(ticks & 127));
}
fn flushTrack(out: *Writer, data: *Writer.Allocating, rest: u32) !void {
    // End-of-track carries the final silence, even for a short pickup.
    try delta(&data.writer, rest);
    try data.writer.writeAll(&.{ 0xff, 0x2f, 0 });
    try out.writeAll("MTrk");
    try out.writeInt(u32, @intCast(data.written().len), .big);
    try out.writeAll(data.written());
    data.clearRetainingCapacity();
}

const testing = std.testing;
const example = Model.Options{ .seed = 4687, .part = 0, .role = .bass, .density = 65, .variation = 38, .feel = 25 };

fn wait(j: *const Export) !void {
    var last: u32 = 0;
    while (!j.over()) {
        const now = j.share();
        try testing.expect(now >= last and now <= 1000);
        last = now;
        try testing.io.sleep(.fromMilliseconds(1), .awake);
    }
    if (j.trouble) |e| return e;
    try testing.expectEqual(1000, j.share());
}

test "local comp MIDI snapshots the idea and roles, preserves repeats and pads, and exports every part in time" {
    const a = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/row.mid", .{tmp.sub_path});
    defer a.free(path);
    const c = try a.create(Clip);
    defer a.destroy(c);
    c.* = .{ .steps = 12, .meter = 1, .sequencer = false };
    c.favorites.sequence = true;
    try testing.expect(c.favorites.pads[0].add(48, 75));
    try testing.expect(c.favorites.pads[0].add(55, 80));
    try testing.expect(c.add(.{ .start = 0, .length = 960, .pitch = 36, .velocity = 127, .lane = 3, .repeats = 2 }));
    try testing.expect(c.add(.{ .start = 2040, .length = 400, .pitch = 60, .velocity = 95, .lane = 2, .touch = .staccato }));
    try testing.expect(c.add(.{ .start = 2510, .length = 50, .pitch = 62, .velocity = 95, .lane = 2, .chance = 0 }));
    var roles = [_]Model.Role{ .chords, .bass, .melody, .drums };
    const job = try start(testing.io, a, path, c, 120, roles.len, example, &roles);
    defer job.destroy();
    c.count = 0;
    @memset(&roles, .melody);
    try wait(job);
    const raw = try tmp.dir.readFileAlloc(testing.io, "row.mid", a, .limited(65536));
    defer a.free(raw);
    try testing.expectEqualStrings("MThd\x00\x00\x00\x06\x00\x01\x00\x06\x03\xc0", raw[0..14]);
    var song = try theory.midi.read(a, raw);
    defer song.deinit();
    try testing.expectEqual(120, song.speeds.items[0].bpm);
    try testing.expectEqual(3, song.meter.?.beats);
    try testing.expectEqual(5, song.parts.items.len);
    var preview = try Model.learn(a, &job.source);
    defer preview.deinit(a);
    for (song.parts.items, [_][]const u8{ "Source", "1 chords", "2 bass", "3 melody", "4 drums" }, 0..) |track, title, i| {
        try testing.expectEqualStrings(title, track.name);
        try testing.expectEqual(i == 4, track.drums);
        try testing.expect(track.notes.items.len > 0 and track.end() <= c.length());
        if (i == 0) continue;
        var opts = example;
        opts.part = i - 1;
        opts.role = job.roles[i - 1];
        c.count = 0;
        try preview.write(c, opts);
        try testing.expectEqual(c.count, track.notes.items.len);
        for (c.notes(), track.notes.items) |heard, saved| {
            try testing.expectEqual(heard.pitch, saved.pitch);
            try testing.expectEqual(heard.velocity, saved.velocity);
            try testing.expectEqual(heard.start, saved.start);
            try testing.expectEqual(heard.length, saved.length);
        }
    }
    const idea = song.parts.items[0].notes.items;
    try testing.expectEqual(5, idea.len);
    try testing.expectEqual(48, idea[0].pitch);
    try testing.expectEqual(75, idea[0].velocity);
    try testing.expectEqual(480, idea[0].length);
    try testing.expectEqual(480, idea[2].start);
    try testing.expectEqual(200, idea[4].length);
}

test "local comp MIDI streams the maximum track count, keeps trailing rests and repeats exactly" {
    const a = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/wide.mid", .{tmp.sub_path});
    defer a.free(path);
    const c = try a.create(Clip);
    defer a.destroy(c);
    c.* = .{ .steps = 16, .sequencer = false };
    try testing.expect(c.add(.{ .start = 0, .length = 240, .pitch = 60, .velocity = 80, .lane = 0 }));
    const tracks = max_parts;
    var sparse = example;
    sparse.density = 0;
    var first: ?[]u8 = null;
    defer if (first) |b| a.free(b);
    for (0..2) |_| {
        const j = try start(testing.io, a, path, c, 100, tracks, sparse, &.{});
        defer j.destroy();
        try wait(j);
        const bytes = try tmp.dir.readFileAlloc(testing.io, "wide.mid", a, .limited(8 * 1024 * 1024));
        if (first) |b| {
            defer a.free(bytes);
            try testing.expectEqualSlices(u8, b, bytes);
            break;
        }
        first = bytes;
        try testing.expectEqual(tracks + 2, std.mem.readInt(u16, bytes[10..12], .big));
        var where: usize = 14;
        for (0..tracks + 2) |i| {
            try testing.expectEqualStrings("MTrk", bytes[where..][0..4]);
            where += 8 + std.mem.readInt(u32, bytes[where + 4 ..][0..4], .big);
            try testing.expectEqualStrings("\xff\x2f\x00", bytes[where - 3 .. where]);
            // After 240 ticks of sound leave 3600 ticks before the end.
            if (i == 1) try testing.expectEqualStrings("\x9c\x10", bytes[where - 5 .. where - 3]);
        }
        try testing.expectEqual(bytes.len, where);
    }
}

test "local comp MIDI rejects invalid counts and keeps an earlier file on failure and cancellation" {
    const a = testing.allocator;
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/safe.mid", .{tmp.sub_path});
    defer a.free(path);
    try tmp.dir.writeFile(io, .{ .sub_path = "safe.mid", .data = "existing data" });
    const c = try a.create(Clip);
    defer a.destroy(c);
    c.* = .{ .sequencer = false };
    for ([_]usize{ 0, max_parts + 1 }) |count| {
        try testing.expectError(error.TooManyParts, start(io, a, path, c, 120, count, example, &.{}));
    }
    const empty = try start(io, a, path, c, 120, 1, example, &.{});
    defer empty.destroy();
    try testing.expectError(error.NoMidi, wait(empty));
    try testing.expect(c.add(.{ .start = 0, .length = 240, .pitch = 65, .velocity = 80, .lane = 0 }));
    const job = try start(io, a, path, c, 120, max_parts, example, &.{});
    defer job.destroy();
    while (!job.over() and job.share() == 0) try io.sleep(.fromMilliseconds(1), .awake);
    job.cancel();
    try testing.expectError(error.Cancelled, wait(job));
    const data = try tmp.dir.readFileAlloc(io, "safe.mid", a, .limited(512));
    defer a.free(data);
    try testing.expectEqualStrings("existing data", data);
}
