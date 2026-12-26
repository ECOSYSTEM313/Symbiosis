//! Standard MIDI files, written and read. A file that comes from elsewhere may be cut off
//! or wrong anywhere, and what can be read of it still counts.
const std = @import("std");
const Song = @import("song.zig");
const engraver = @import("write.zig");
const Key = @import("key.zig").Key;
const beat = engraver.beat;

pub fn write(alloc: std.mem.Allocator, s: *const Song) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(alloc);
    errdefer out.deinit();
    const w = &out.writer;
    try w.writeAll("MThd");
    try w.writeInt(u32, 6, .big);
    try w.writeInt(u16, 1, .big);
    try w.writeInt(u16, @intCast(s.parts.items.len + 1), .big);
    try w.writeInt(u16, beat, .big);
    var track: std.Io.Writer.Allocating = .init(alloc);
    defer track.deinit();
    const t = &track.writer;
    try text(t, 3, s.title);
    const m = s.meter orelse engraver.Meter{};
    try t.writeAll(&.{ 0, 0xff, 0x58, 4, m.beats, std.math.log2_int(u8, m.unit), if (m.triple()) 36 else 24, 8 });
    if (s.key) |k| try t.writeAll(&.{ 0, 0xff, 0x59, 2, @bitCast(@as(i8, @intCast(k.signature()))), @intFromBool(k.dark()) });
    // The tempo, and the names of the chords as markers.
    var at: u32 = 0;
    var i: usize = 0;
    var c: usize = 0;
    while (i < s.speeds.items.len or c < s.chords.items.len) {
        const speed_next = i < s.speeds.items.len and (c == s.chords.items.len or s.speeds.items[i].at <= s.chords.items[c].at);
        const to = if (speed_next) s.speeds.items[i].at else s.chords.items[c].at;
        try length(t, to -| at);
        at = @max(at, to);
        if (speed_next) {
            const us: u32 = @intFromFloat(@round(60_000_000 / std.math.clamp(s.speeds.items[i].bpm, 4, 960)));
            try t.writeAll(&.{ 0xff, 0x51, 3, @truncate(us >> 16), @truncate(us >> 8), @truncate(us) });
            i += 1;
        } else {
            var buf: [@import("chord.zig").longest]u8 = undefined;
            const says = s.chords.items[c].chord.text(s.key orelse .{}, &buf);
            try t.writeAll(&.{ 0xff, 6, @intCast(says.len) });
            try t.writeAll(says);
            c += 1;
        }
    }
    try close(w, &track);
    const Event = struct { at: u32, on: bool, pitch: u7, velocity: u7 };
    var events: std.ArrayList(Event) = .empty;
    defer events.deinit(alloc);
    var channel: u8 = 0;
    for (s.parts.items) |*p| {
        track.clearRetainingCapacity();
        try text(t, 3, p.name);
        events.clearRetainingCapacity();
        for (p.notes.items) |n| {
            try events.append(alloc, .{ .at = n.start, .on = true, .pitch = n.pitch, .velocity = @max(1, n.velocity) });
            try events.append(alloc, .{ .at = n.start + @max(1, n.length), .on = false, .pitch = n.pitch, .velocity = 64 });
        }
        std.mem.sort(Event, events.items, {}, struct {
            fn before(_: void, a: Event, b: Event) bool {
                return if (a.at != b.at) a.at < b.at else !a.on and b.on;
            }
        }.before);
        const own: u8 = if (p.drums) 9 else channel;
        if (!p.drums) channel = if (channel == 8) 10 else (channel + 1) % 16;
        at = 0;
        for (events.items) |e| {
            try length(t, e.at - at);
            at = e.at;
            try t.writeAll(&.{ (if (e.on) @as(u8, 0x90) else 0x80) | own, e.pitch, e.velocity });
        }
        try close(w, &track);
    }
    return out.toOwnedSlice();
}
fn text(t: *std.Io.Writer, kind: u8, str: []const u8) !void {
    if (str.len == 0) return;
    const n = @min(120, str.len);
    try t.writeAll(&.{ 0, 0xff, kind, @intCast(n) });
    try t.writeAll(str[0..n]);
}
fn close(w: *std.Io.Writer, track: *std.Io.Writer.Allocating) !void {
    try track.writer.writeAll(&.{ 0, 0xff, 0x2f, 0 });
    try w.writeAll("MTrk");
    try w.writeInt(u32, @intCast(track.written().len), .big);
    try w.writeAll(track.written());
}
fn length(w: *std.Io.Writer, value: u32) !void {
    var shift: u5 = 21;
    while (shift > 0) : (shift -= 7) if (value >> shift != 0) try w.writeByte(0x80 | @as(u8, @truncate(value >> shift & 127)));
    try w.writeByte(@truncate(value & 127));
}

const Bytes = struct {
    data: []const u8,
    at: usize = 0,
    fn byte(b: *Bytes) ?u8 {
        if (b.at >= b.data.len) return null;
        defer b.at += 1;
        return b.data[b.at];
    }
    fn take(b: *Bytes, n: usize) ?[]const u8 {
        if (n > b.data.len - b.at) return null;
        defer b.at += n;
        return b.data[b.at..][0..n];
    }
    fn number(b: *Bytes) ?u32 {
        var v: u32 = 0;
        for (0..4) |_| {
            const x = b.byte() orelse return null;
            v = v << 7 | (x & 127);
            if (x < 128) return v;
        }
        return null;
    }
};
pub fn read(alloc: std.mem.Allocator, data: []const u8) !Song {
    var b = Bytes{ .data = data };
    const head = b.take(14) orelse return error.NoMidiFile;
    if (!std.mem.eql(u8, head[0..4], "MThd")) return error.NoMidiFile;
    b.at = 8 + @min(data.len - 8, std.mem.readInt(u32, head[4..8], .big));
    const division = std.mem.readInt(u16, head[12..14], .big);
    // Frames of film in place of beats: taken as if the song had 120 beats a minute.
    const per_beat: u64 = if (division & 0x8000 != 0) @as(u64, 256 - (division >> 8)) * (division & 255) / 2 else division;
    if (per_beat == 0) return error.NoMidiFile;
    var song = Song.init(alloc);
    errdefer song.deinit();
    var total: usize = 0;
    // A file of the third kind has songs one after the other. They come side by side.
    while (b.take(8)) |h| {
        const n = @min(data.len - b.at, std.mem.readInt(u32, h[4..8], .big));
        const body = b.take(n).?;
        if (!std.mem.eql(u8, h[0..4], "MTrk")) continue;
        try readTrack(&song, body, per_beat, &total);
    }
    song.settle();
    std.mem.sort(Song.Speed, song.speeds.items, {}, struct {
        fn before(_: void, x: Song.Speed, y: Song.Speed) bool {
            return x.at < y.at;
        }
    }.before);
    if (song.parts.items.len == 0) return error.NoNotes;
    return song;
}
fn readTrack(song: *Song, body: []const u8, per_beat: u64, total: *usize) !void {
    const a = song.arena.allocator();
    var b = Bytes{ .data = body };
    var parts: [16]?usize = @splat(null);
    const Down = struct { at: u32, velocity: u7 };
    var down: [16][128]?Down = @splat(@splat(null));
    var name: []const u8 = "";
    var now: u64 = 0;
    var status: u8 = 0;
    const first = song.parts.items.len;
    while (b.number()) |delta| {
        now += delta;
        const at = now * beat / per_beat;
        if (at > Song.latest) break;
        const tick: u32 = @intCast(at);
        var x = b.byte() orelse break;
        if (x < 0x80) {
            // The same kind of message as before.
            if (status < 0x80 or status >= 0xf0) break;
            b.at -= 1;
            x = status;
        }
        if (x < 0xf0) status = x;
        const channel: usize = x & 15;
        switch (x >> 4) {
            8, 9 => {
                const p = b.byte() orelse break;
                const v = b.byte() orelse break;
                const pitch: u7 = @truncate(p);
                const d = &down[channel][pitch];
                if (d.*) |old| {
                    if (total.* == Song.most_notes) return error.TooManyNotes;
                    total.* += 1;
                    const index = parts[channel] orelse blk: {
                        if (song.parts.items.len == Song.most_parts) return error.TooManyParts;
                        parts[channel] = song.parts.items.len;
                        try song.parts.append(a, .{ .drums = channel == 9 });
                        break :blk parts[channel].?;
                    };
                    try song.parts.items[index].notes.append(a, .{ .start = old.at, .length = @max(1, tick - old.at), .pitch = pitch, .velocity = old.velocity });
                    d.* = null;
                }
                if (x >> 4 == 9 and v > 0) d.* = .{ .at = tick, .velocity = @truncate(@max(1, v)) };
            },
            10, 11, 14 => _ = b.take(2) orelse break,
            12, 13 => _ = b.byte() orelse break,
            15 => {
                const kind = if (x == 0xff) b.byte() orelse break else 0;
                if (x > 0xf0 and x < 0xf7) break;
                const says = b.take(b.number() orelse break) orelse break;
                if (x == 0xff) switch (kind) {
                    3 => name = try clean(a, says),
                    6 => if (@import("chord.zig").read(says)) |c| if (song.chords.items.len < 4096) try song.chords.append(a, .{ .at = tick, .chord = c }),
                    0x2f => break,
                    0x51 => if (says.len == 3) {
                        const us = @as(u32, says[0]) << 16 | @as(u32, says[1]) << 8 | says[2];
                        if (us > 0 and song.speeds.items.len < 4096) try song.speeds.append(a, .{ .at = tick, .bpm = 60_000_000 / @as(f64, @floatFromInt(us)) });
                    },
                    0x58 => if (says.len >= 2 and song.meter == null and says[1] < 6) for (engraver.meters) |m| {
                        if (m.beats == says[0] and m.unit == @as(u8, 1) << @intCast(says[1])) song.meter = m;
                    },
                    0x59 => if (says.len == 2 and song.key == null) {
                        const f: i8 = @bitCast(says[0]);
                        if (@abs(@as(i32, f)) <= 7) song.key = Song.keyOf(f, says[1] == 1);
                    },
                    else => {},
                };
            },
            else => break,
        }
    }
    if (song.parts.items.len == first and song.title.len == 0) song.title = name;
    for (song.parts.items[first..]) |*p| p.name = name;
}
/// Letters that can be shown.
pub fn clean(a: std.mem.Allocator, str: []const u8) ![]const u8 {
    const t = std.mem.trim(u8, str[0..@min(str.len, 120)], " \t\r\n\x00");
    if (std.unicode.utf8ValidateSlice(t)) return a.dupe(u8, t);
    const out = try a.dupe(u8, t);
    for (out) |*c| if (c.* >= 127 or c.* < 32) {
        c.* = '?';
    };
    return out;
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const alloc_t = std.testing.allocator;
pub fn example(alloc: std.mem.Allocator) !Song {
    var s = Song.init(alloc);
    errdefer s.deinit();
    const a = s.arena.allocator();
    s.title = "Heron <& \"Lake\">";
    s.meter = .{ .beats = 3 };
    s.key = .{ .tonic = 3 };
    try s.speeds.appendSlice(a, &.{ .{ .at = 0, .bpm = 96 }, .{ .at = 2880, .bpm = 120 } });
    try s.chords.appendSlice(a, &.{ .{ .at = 0, .chord = .{ .root = 3, .kind = .maj7 } }, .{ .at = 2880, .chord = .{ .root = 10, .kind = .seventh, .bass = 2 } } });
    var one = Song.Part{ .name = "Flute" };
    for ([_]u7{ 75, 79, 82, 80, 78, 77 }, 0..) |p, i| try one.notes.append(a, .{ .start = @intCast(i * 960), .length = if (i == 5) 960 else 480, .pitch = p, .velocity = @intCast(60 + i * 10), .touch = @fromBackingInt(@intCast(i)), .sign = if (p == 78) .sharp else .auto });
    try one.notes.append(a, .{ .start = 0, .length = 2 * 2880, .pitch = 39, .velocity = 90 });
    var two = Song.Part{ .name = "Kit", .drums = true };
    for (0..6) |i| try two.notes.append(a, .{ .start = @intCast(i * 960), .length = 240, .pitch = if (i % 3 == 0) 36 else 42 });
    try s.parts.append(a, one);
    try s.parts.append(a, two);
    s.settle();
    return s;
}
test "a MIDI file comes back as it was written" {
    var s = try example(alloc_t);
    defer s.deinit();
    const file = try write(alloc_t, &s);
    defer alloc_t.free(file);
    var t = try read(alloc_t, file);
    defer t.deinit();
    try std.testing.expectEqualStrings(s.title, t.title);
    try equal(s.meter, t.meter);
    try equal(s.key, t.key);
    try equal(2, t.parts.items.len);
    try expect(t.parts.items[1].drums and !t.parts.items[0].drums);
    for (s.parts.items, t.parts.items) |*x, *y| {
        try std.testing.expectEqualStrings(x.name, y.name);
        try equal(x.notes.items.len, y.notes.items.len);
        for (x.notes.items, y.notes.items) |n, m| try expect(n.start == m.start and n.length == m.length and n.pitch == m.pitch and n.velocity == m.velocity);
    }
    for (s.speeds.items, t.speeds.items) |x, y| try expect(x.at == y.at and @abs(x.bpm - y.bpm) < 0.001);
    for (s.chords.items, t.chords.items) |x, y| try expect(x.at == y.at and x.chord.same(y.chord));
}
test "a broken MIDI file does no harm" {
    var s = try example(alloc_t);
    defer s.deinit();
    const file = try write(alloc_t, &s);
    defer alloc_t.free(file);
    var random = std.Random.DefaultPrng.init(3);
    const r = random.random();
    const bad = try alloc_t.dupe(u8, file);
    defer alloc_t.free(bad);
    for (0..3000) |_| {
        @memcpy(bad, file);
        for (0..1 + r.uintLessThan(usize, 6)) |_| bad[r.uintLessThan(usize, bad.len)] = r.int(u8);
        var t = read(alloc_t, bad[0..r.uintAtMost(usize, bad.len)]) catch |e| {
            try expect(e != error.OutOfMemory);
            continue;
        };
        t.deinit();
    }
}
