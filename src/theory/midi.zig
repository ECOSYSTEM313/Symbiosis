//! Standard MIDI files, written and read. A file that comes from elsewhere may be cut off
//! or wrong anywhere, and what can be read of it still counts.
const std = @import("std");
const Song = @import("song.zig");
const engraver = @import("write.zig");
const Key = @import("key.zig").Key;
const Syllable = @import("syllable.zig");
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
    var change: usize = 0;
    while (i < s.speeds.items.len or c < s.chords.items.len or change < s.signatures.items.len) {
        if (change < s.signatures.items.len) {
            const p = s.signatures.items[change];
            if ((i >= s.speeds.items.len or p.at <= s.speeds.items[i].at) and (c >= s.chords.items.len or p.at <= s.chords.items[c].at)) {
                const meter = engraver.meters[p.meter];
                try length(t, p.at -| at);
                at = @max(at, p.at);
                try t.writeAll(&.{ 0xff, 0x58, 4, meter.beats, std.math.log2_int(u8, meter.unit), if (meter.triple()) 36 else 24, 8 });
                change += 1;
                continue;
            }
        }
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
    // On one tick notes end first, then the wheels move, then notes begin, and a key can
    // only be pressed further once it is down.
    const Event = struct { at: u32, rank: enum(u2) { off, move, on, press }, status: u8, data: [2]u7, sung: Syllable = .{} };
    var events: std.ArrayList(Event) = .empty;
    defer events.deinit(alloc);
    var channel: u8 = 0;
    for (s.parts.items) |*p| {
        track.clearRetainingCapacity();
        try text(t, 3, p.name);
        events.clearRetainingCapacity();
        for (p.notes.items) |n| {
            try events.append(alloc, .{ .at = n.start, .rank = .on, .status = 0x90, .data = .{ n.pitch, @max(1, n.velocity) }, .sung = n.sung });
            try events.append(alloc, .{ .at = n.start + @max(1, n.length), .rank = .off, .status = 0x80, .data = .{ n.pitch, 64 } });
        }
        for (p.moves.items) |x| {
            const seven: u7 = @intFromFloat(@round(std.math.clamp(x.value, 0, 1) * 127));
            try events.append(alloc, switch (x.number) {
                Song.Move.bend => blk: {
                    const v = std.math.clamp(x.value, -1, 1);
                    const wide: u14 = @intFromFloat(@round(8192 + v * @as(f32, if (v < 0) 8192 else 8191)));
                    break :blk .{ .at = x.at, .rank = .move, .status = 0xe0, .data = .{ @truncate(wide), @truncate(wide >> 7) } };
                },
                Song.Move.pressure => if (x.key) |k| .{ .at = x.at, .rank = .press, .status = 0xa0, .data = .{ k, seven } } else .{ .at = x.at, .rank = .move, .status = 0xd0, .data = .{ seven, 0 } },
                0...127 => |n| .{ .at = x.at, .rank = .move, .status = 0xb0, .data = .{ @intCast(n), seven } },
                else => continue,
            });
        }
        std.mem.sort(Event, events.items, {}, struct {
            fn before(_: void, a: Event, b: Event) bool {
                return if (a.at != b.at) a.at < b.at else @backingInt(a.rank) < @backingInt(b.rank);
            }
        }.before);
        const own: u8 = if (p.drums) 9 else channel;
        if (!p.drums) channel = if (channel == 8) 10 else (channel + 1) % 16;
        at = 0;
        for (events.items) |e| {
            try length(t, e.at - at);
            at = e.at;
            if (e.sung.on()) {
                // A word ends with a space, and a line with a return.
                const end: []const u8 = switch (e.sung.after) {
                    .word => " ",
                    .more => "",
                    .line => "\r",
                };
                try t.writeAll(&.{ 0xff, 5, @intCast(e.sung.len + end.len) });
                try t.writeAll(e.sung.text());
                try t.writeAll(end);
                try t.writeByte(0);
            }
            try t.writeByte(e.status | own);
            // The pressure of all keys has only one byte.
            try t.writeAll(@as([]const u8, &.{ e.data[0], e.data[1] })[0..if (e.status == 0xd0) 1 else 2]);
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
    var words: std.ArrayList(Sung) = .empty;
    // A file of the third kind has songs one after the other. They come side by side.
    while (b.take(8)) |h| {
        const n = @min(data.len - b.at, std.mem.readInt(u32, h[4..8], .big));
        const body = b.take(n).?;
        if (!std.mem.eql(u8, h[0..4], "MTrk")) continue;
        try readTrack(&song, body, per_beat, &total, &words);
    }
    song.settle();
    try sing(&song, words.items);
    std.mem.sort(Song.Signature, song.signatures.items, {}, struct {
        fn before(_: void, x: Song.Signature, y: Song.Signature) bool {
            return x.at < y.at;
        }
    }.before);
    std.mem.sort(Song.Speed, song.speeds.items, {}, struct {
        fn before(_: void, x: Song.Speed, y: Song.Speed) bool {
            return x.at < y.at;
        }
    }.before);
    if (song.parts.items.len == 0) return error.NoNotes;
    return song;
}
/// Words that came along, with the part of their track if it has one.
const Sung = struct { at: u32, says: []const u8, part: ?u32, track: u32, lyric: bool };
/// Puts the words on the notes that begin with them.
fn sing(song: *Song, words: []const Sung) !void {
    const a = song.arena.allocator();
    // Files for karaoke have plain texts, which begin with signs of their own.
    var lyrics = false;
    var karaoke = false;
    for (words) |x| {
        lyrics = lyrics or x.lyric;
        karaoke = karaoke or !x.lyric and x.says.len > 0 and (x.says[0] == '\\' or x.says[0] == '/' or std.mem.startsWith(u8, x.says, "@K"));
    }
    if (!lyrics and !karaoke) return;
    var from: usize = 0;
    while (from < words.len) {
        var to = from;
        while (to < words.len and words[to].track == words[from].track) to += 1;
        defer from = to;
        const own = words[from..to];
        // Whether the file says at all where a word ends.
        var spaces = false;
        var n: usize = 0;
        for (own) |x| if (x.lyric == lyrics) {
            n += 1;
            spaces = spaces or std.mem.findAny(u8, x.says, " \r\n\\/") != null;
        };
        if (n == 0) continue;
        const index = own[0].part orelse blk: {
            // They have a track without notes, so they belong to the part that goes along
            // with them.
            var best: ?u32 = null;
            var most: usize = 0;
            for (song.parts.items, 0..) |*p, i| {
                if (p.drums) continue;
                var hits: usize = 0;
                for (own) |x| hits += @intFromBool(x.lyric == lyrics and noteAt(p, x.at) != null);
                // Of two that fit alike, the one with fewer notes is the melody.
                if (hits > most or hits > 0 and hits == most and p.notes.items.len < song.parts.items[best.?].notes.items.len) {
                    best = @intCast(i);
                    most = hits;
                }
            }
            break :blk best orelse continue;
        };
        const p = &song.parts.items[index];
        var last: ?*Syllable = null;
        for (own) |x| {
            if (x.lyric != lyrics or x.says.len == 0 or x.says[0] == '@') continue;
            var says = x.says;
            // Here a line or a verse begins, so the one before is over.
            if (says[0] == '\\' or says[0] == '/' or says[0] == '\r' or says[0] == '\n') {
                if (last) |l| l.after = .line;
                says = says[1..];
            }
            if (says.len > 0 and says[0] == ' ') if (last) |l| if (l.after == .more) {
                l.after = .word;
            };
            const ends = says.len > 0 and (says[says.len - 1] == '\r' or says[says.len - 1] == '\n');
            const space = says.len > 0 and says[says.len - 1] == ' ';
            var bare = std.mem.trim(u8, says, " \r\n\t\x00");
            const hyphen = bare.len > 1 and bare[bare.len - 1] == '-';
            if (hyphen) bare = bare[0 .. bare.len - 1];
            if (bare.len == 0) {
                if (ends) if (last) |l| {
                    l.after = .line;
                };
                continue;
            }
            const note = noteAt(p, x.at) orelse continue;
            note.sung = .of(try clean(a, bare), if (ends) .line else if (hyphen or spaces and !space) .more else .word);
            if (note.sung.on()) last = &note.sung;
        }
        // The last word is over, whatever the file says.
        if (last) |l| if (l.after == .more) {
            l.after = .word;
        };
    }
}
/// The highest note that begins there, or a moment later or earlier. The notes are in
/// order by now.
fn noteAt(p: *Song.Part, at: u32) ?*engraver.Note {
    var low: usize = 0;
    var high = p.notes.items.len;
    while (low < high) {
        const m = (low + high) / 2;
        if (p.notes.items[m].start + 40 < at) low = m + 1 else high = m;
    }
    var best: ?*engraver.Note = null;
    for (p.notes.items[low..]) |*n| {
        if (n.start > at + 40) break;
        const far = @max(n.start, at) - @min(n.start, at);
        if (best) |b| {
            const old = @max(b.start, at) - @min(b.start, at);
            if (far > old or far == old and n.pitch < b.pitch) continue;
        }
        best = n;
    }
    return best;
}
fn readTrack(song: *Song, body: []const u8, per_beat: u64, total: *usize, words: *std.ArrayList(Sung)) !void {
    const own = words.items.len;
    const which: u32 = if (own > 0) words.items[own - 1].track + 1 else 0;
    const a = song.arena.allocator();
    var b = Bytes{ .data = body };
    var parts: [16]?usize = @splat(null);
    const Down = struct { at: u32, velocity: u7 };
    var down: [16][128]?Down = @splat(@splat(null));
    // What moves on a channel belongs to its part, which may begin only later.
    var moves: [16]std.ArrayList(Song.Move) = @splat(.empty);
    var moved: usize = 0;
    for (song.parts.items) |*p| moved += p.moves.items.len;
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
            10, 11, 14 => {
                const two = b.take(2) orelse break;
                const first_: u7 = @truncate(two[0]);
                const second: u7 = @truncate(two[1]);
                // The last eight controllers are about the whole channel, and the first is
                // the number of a bank.
                if (x >> 4 == 11 and (first_ >= 120 or first_ == 0) or moved == Song.most_moves) continue;
                const seven = @as(f32, @floatFromInt(second)) / 127;
                const wide = @as(f32, @floatFromInt(@as(i32, second) << 7 | first_)) - 8192;
                try moves[channel].append(a, switch (x >> 4) {
                    10 => .{ .at = tick, .number = Song.Move.pressure, .key = first_, .value = seven },
                    11 => .{ .at = tick, .number = first_, .value = seven },
                    else => .{ .at = tick, .number = Song.Move.bend, .value = wide / @as(f32, if (wide > 0) 8191 else 8192) },
                });
                moved += 1;
            },
            12 => _ = b.byte() orelse break,
            13 => {
                const v: u7 = @truncate(b.byte() orelse break);
                if (moved == Song.most_moves) continue;
                try moves[channel].append(a, .{ .at = tick, .number = Song.Move.pressure, .value = @as(f32, @floatFromInt(v)) / 127 });
                moved += 1;
            },
            15 => {
                const kind = if (x == 0xff) b.byte() orelse break else 0;
                if (x > 0xf0 and x < 0xf7) break;
                const says = b.take(b.number() orelse break) orelse break;
                if (x == 0xff) switch (kind) {
                    1, 5 => if (words.items.len < 50_000) try words.append(a, .{ .at = tick, .says = says, .part = null, .track = which, .lyric = kind == 5 }),
                    3 => name = try clean(a, says),
                    6 => if (@import("chord.zig").read(says)) |c| if (song.chords.items.len < 4096) try song.chords.append(a, .{ .at = tick, .chord = c }),
                    0x2f => break,
                    0x51 => if (says.len == 3) {
                        const us = @as(u32, says[0]) << 16 | @as(u32, says[1]) << 8 | says[2];
                        if (us > 0 and song.speeds.items.len < 4096) try song.speeds.append(a, .{ .at = tick, .bpm = 60_000_000 / @as(f64, @floatFromInt(us)) });
                    },
                    0x58 => if (says.len >= 2 and says[1] < 6) for (engraver.meters, 0..) |m, index| {
                        if (m.beats != says[0] or m.unit != @as(u8, 1) << @intCast(says[1])) continue;
                        if (tick == 0) song.meter = m else if (song.signatures.items.len < 4096) try song.signatures.append(a, .{ .at = tick, .meter = @intCast(index) });
                        break;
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
    for (&parts, &moves) |i, list| if (i) |k| {
        song.parts.items[k].moves = list;
    };
    if (song.parts.items.len > first) for (words.items[own..]) |*w| {
        w.part = @intCast(first);
    };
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
    for (one.notes.items[0..5], [_][]const u8{ "Her", "on", "&", "caf\xc3\xa9", "lake." }, [_]Syllable.After{ .more, .word, .word, .line, .word }) |*n, x, y| n.sung = .of(x, y);
    try one.notes.append(a, .{ .start = 0, .length = 2 * 2880, .pitch = 39, .velocity = 90 });
    var two = Song.Part{ .name = "Kit", .drums = true };
    for (0..6) |i| try two.notes.append(a, .{ .start = @intCast(i * 960), .length = 240, .pitch = if (i % 3 == 0) 36 else 42 });
    try one.moves.appendSlice(a, &.{ .{ .at = 0, .number = 1, .value = 0 }, .{ .at = 100, .number = 1, .value = 1 }, .{ .at = 200, .number = Song.Move.bend, .value = -1 }, .{ .at = 300, .number = Song.Move.bend, .value = 1 }, .{ .at = 400, .number = Song.Move.bend, .value = 0 }, .{ .at = 500, .number = Song.Move.pressure, .value = 1 }, .{ .at = 960, .number = Song.Move.pressure, .key = 79, .value = 1 } });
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
        for (x.notes.items, y.notes.items) |n, m| try expect(n.start == m.start and n.length == m.length and n.pitch == m.pitch and n.velocity == m.velocity and std.meta.eql(n.sung, m.sung));
        try equal(x.moves.items.len, y.moves.items.len);
        for (x.moves.items, y.moves.items) |n, m| try expect(std.meta.eql(n, m));
    }
    for (s.speeds.items, t.speeds.items) |x, y| try expect(x.at == y.at and @abs(x.bpm - y.bpm) < 0.001);
    for (s.chords.items, t.chords.items) |x, y| try expect(x.at == y.at and x.chord.same(y.chord));
}
test "256 MIDI parts keep individual notes and expression across channel reuse" {
    var s = Song.init(alloc_t);
    defer s.deinit();
    const a = s.arena.allocator();
    for (0..256) |i| {
        var p = Song.Part{ .drums = i % 12 == 0 };
        try p.notes.append(a, .{ .start = @intCast(i), .length = 50, .pitch = 40, .velocity = 77 });
        try p.moves.append(a, .{ .at = @intCast(i), .number = 11, .value = 1 });
        try s.parts.append(a, p);
    }
    const file = try write(alloc_t, &s);
    defer alloc_t.free(file);
    var result = try read(alloc_t, file);
    defer result.deinit();
    try equal(256, result.parts.items.len);
    for (result.parts.items, 0..) |p, i| {
        try equal(i % 12 == 0, p.drums);
        try equal(1, p.notes.items.len);
        try equal(i, p.notes.items[0].start);
        try equal(1, p.moves.items.len);
        try equal(i, p.moves.items[0].at);
        try equal(11, p.moves.items[0].number);
    }
}
test "the words of a karaoke file find the melody" {
    // One track with texts, one with the melody and one with an organ under it.
    const words = "\x00\xff\x01\x05@KMID\x00\xff\x01\x04\\Hel\x83\x60\xff\x01\x02lo\x83\x60\xff\x01\x03/my\x83\x60\xff\x01\x05 dear\x00\xff\x2f\x00";
    const tune = "\x00\x90\x48\x50\x83\x60\x80\x48\x00\x00\x90\x4a\x50\x83\x60\x80\x4a\x00\x00\x90\x4c\x50\x83\x60\x80\x4c\x00\x00\x90\x4d\x50\x83\x60\x80\x4d\x00\x00\xff\x2f\x00";
    const organ = "\x00\x91\x30\x50\x8f\x00\x81\x30\x00\x00\xff\x2f\x00";
    var file: std.Io.Writer.Allocating = .init(alloc_t);
    defer file.deinit();
    const w = &file.writer;
    try w.writeAll("MThd\x00\x00\x00\x06\x00\x01\x00\x03\x01\xe0");
    for ([_][]const u8{ words, organ, tune }) |x| {
        try w.writeAll("MTrk");
        try w.writeInt(u32, @intCast(x.len), .big);
        try w.writeAll(x);
    }
    var s = try read(alloc_t, file.written());
    defer s.deinit();
    const p = &s.parts.items[1];
    try equal(4, p.notes.items.len);
    try expect(!s.parts.items[0].notes.items[0].sung.on());
    for (p.notes.items, [_][]const u8{ "Hel", "lo", "my", "dear" }, [_]Syllable.After{ .more, .line, .word, .word }) |*n, x, y| {
        try std.testing.expectEqualStrings(x, n.sung.text());
        try equal(y, n.sung.after);
    }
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
