//! MusicXML, which every program for scores reads. It is written from the same score that
//! is on the screen, so it looks the same elsewhere.
const std = @import("std");
const Song = @import("song.zig");
const engraver = @import("write.zig");
const keys = @import("key.zig");
const Key = keys.Key;
const Chord = @import("chord.zig");
const beat = engraver.beat;

const sizes = [_][]const u8{ "whole", "half", "quarter", "eighth", "16th", "32nd" };
const touches = std.enums.EnumArray(engraver.Touch, []const u8).init(.{ .plain = "", .staccato = "staccato", .tenuto = "tenuto", .accent = "accent", .marcato = "strong-accent", .staccatissimo = "staccatissimo" });

pub fn write(alloc: std.mem.Allocator, s: *const Song, how: engraver.Options) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(alloc);
    errdefer out.deinit();
    const w = &out.writer;
    try w.writeAll(
        \\<?xml version="1.0" encoding="UTF-8" standalone="no"?>
        \\<!DOCTYPE score-partwise PUBLIC "-//Recordare//DTD MusicXML 4.0 Partwise//EN" "http://www.musicxml.org/dtds/partwise.dtd">
        \\<score-partwise version="4.0">
        \\
    );
    try w.writeAll("<work><work-title>");
    try escaped(w, s.title);
    try w.writeAll("</work-title></work>\n<identification><encoding><software>Symbiosis</software></encoding></identification>\n<part-list>\n");
    for (s.parts.items, 1..) |*p, i| {
        try w.print("<score-part id=\"P{d}\"><part-name>", .{i});
        try escaped(w, p.name);
        try w.writeAll("</part-name></score-part>\n");
    }
    try w.writeAll("</part-list>\n");
    for (s.parts.items, 0..) |*p, i| {
        try w.print("<part id=\"P{d}\">\n", .{i + 1});
        var own = how;
        own.drums = p.drums;
        own.key = s.key orelse .{};
        own.meter = s.meter orelse .{};
        own.chords = s.chords.items;
        own.long = @max(how.long, s.end());
        var score = try engraver.write(alloc, p.notes.items, own);
        defer score.deinit();
        try part(w, s, p, &score, i == 0);
        try w.writeAll("</part>\n");
    }
    try w.writeAll("</score-partwise>\n");
    return out.toOwnedSlice();
}
fn escaped(w: *std.Io.Writer, str: []const u8) !void {
    for (str) |c| switch (c) {
        '<' => try w.writeAll("&lt;"),
        '>' => try w.writeAll("&gt;"),
        '&' => try w.writeAll("&amp;"),
        '"' => try w.writeAll("&quot;"),
        0...31 => try w.writeByte(' '),
        else => try w.writeByte(c),
    };
}
fn part(w: *std.Io.Writer, s: *const Song, p: *const Song.Part, score: *const engraver.Score, first: bool) !void {
    const bar = score.meter.bar();
    for (0..score.bars) |b| {
        const from: u32 = @intCast(b * bar);
        try w.print("<measure number=\"{d}\">\n", .{b + 1});
        if (b == 0) {
            try w.print("<attributes><divisions>{d}</divisions><key><fifths>{d}</fifths><mode>{s}</mode></key><time><beats>{d}</beats><beat-type>{d}</beat-type></time>", .{ beat, score.signature, if (score.key.dark()) "minor" else "major", score.meter.beats, score.meter.unit });
            if (score.staves > 1) try w.print("<staves>{d}</staves>", .{score.staves});
            for (score.clefs[0..score.staves], 1..) |c, n| {
                try w.print("<clef number=\"{d}\">", .{n});
                try w.writeAll(switch (c) {
                    .treble => "<sign>G</sign><line>2</line>",
                    .bass => "<sign>F</sign><line>4</line>",
                    .drums => "<sign>percussion</sign>",
                });
                try w.writeAll("</clef>");
            }
            try w.writeAll("</attributes>\n");
        }
        for (0..score.staves) |st| for (0..2) |v| {
            var any = false;
            var at = from;
            for (score.items) |*x| {
                if (x.staff != st or x.voice != v or x.at < from or x.at >= from + bar) continue;
                if (!any and (st > 0 or v > 0)) try w.print("<backup><duration>{d}</duration></backup>\n", .{bar});
                any = true;
                if (first and st == 0 and v == 0) try above(w, s, score, at, x.at + 1, x.at);
                at = x.at + 1;
                try item(w, p, score, x);
            }
            if (first and st == 0 and v == 0) try above(w, s, score, at, from + bar, if (at == from) from else at_end(score, from, bar));
        };
        try w.writeAll("</measure>\n");
    }
}
/// Where the first voice of a bar has come to when it is over.
fn at_end(score: *const engraver.Score, from: u32, bar: u32) u32 {
    var x = from;
    for (score.items) |*y| if (y.staff == 0 and y.voice == 0 and y.at >= from and y.at < from + bar) {
        x = if (y.whole) from + bar else y.end();
    };
    return x;
}
/// The chords and the tempo from one tick up to another. The file has come to `here`, so
/// what belongs elsewhere says how far away that is.
fn above(w: *std.Io.Writer, s: *const Song, score: *const engraver.Score, from: u32, to: u32, here: u32) !void {
    for (s.speeds.items) |x| if (x.at >= from and x.at < to) {
        try w.print("<direction placement=\"above\"><direction-type><metronome{s}><beat-unit>quarter</beat-unit><per-minute>{d}</per-minute></metronome></direction-type>", .{ if (x.mark == .hidden) " print-object=\"no\"" else "", x.bpm });
        if (x.mark == .faster or x.mark == .slower) try w.print("<direction-type><words>{s}</words></direction-type>", .{if (x.mark == .faster) "accel." else "rit."});
        try w.print("<offset sound=\"yes\">{d}</offset><sound tempo=\"{d}\"/></direction>\n", .{ @as(i64, x.at) - here, x.bpm });
    };
    for (s.chords.items) |x| if (x.at >= from and x.at < to) {
        const n = x.chord.rootName(score.key);
        try w.print("<harmony><root><root-step>{c}</root-step><root-alter>{d}</root-alter></root><kind text=\"", .{ keys.letters[n.step], n.alter });
        try escaped(w, Chord.about.getPtrConst(x.chord.kind).sign);
        try w.print("\">{s}</kind>", .{kindOf(x.chord.kind)});
        if (x.chord.inversion()) |i| if (i != 0) try w.print("<inversion>{d}</inversion>", .{i});
        if (x.chord.bass) |b| if (b != x.chord.root) {
            const m = x.chord.spell(b, score.key);
            try w.print("<bass><bass-step>{c}</bass-step><bass-alter>{d}</bass-alter></bass>", .{ keys.letters[m.step], m.alter });
        };
        // Other MusicXML readers can recognize the dyad even if they ignore the short label.
        if (x.chord.kind == .third or x.chord.kind == .minor_third)
            try w.writeAll("<degree print-object=\"no\"><degree-value>5</degree-value><degree-alter>0</degree-alter><degree-type>subtract</degree-type></degree>");
        if (x.at != here) try w.print("<offset>{d}</offset>", .{@as(i64, x.at) - here});
        try w.writeAll("</harmony>\n");
    };
}
fn kindOf(k: Chord.Kind) []const u8 {
    return switch (k) {
        .major, .add9, .third => "major",
        .minor, .minor_add9, .minor_third => "minor",
        .dim => "diminished",
        .aug => "augmented",
        .sus2 => "suspended-second",
        .sus4 => "suspended-fourth",
        .fifth => "power",
        .six, .six_nine => "major-sixth",
        .minor_six, .minor_six_nine => "minor-sixth",
        .seventh, .seven_sus4, .seven_flat9, .seven_sharp9, .seven_flat5, .seven_sharp11, .seven_flat13, .altered => "dominant",
        .maj7, .aug_maj7, .maj7_sharp11 => "major-seventh",
        .min7 => "minor-seventh",
        .half_dim => "half-diminished",
        .dim7 => "diminished-seventh",
        .minor_maj7, .minor_maj9 => "major-minor",
        .aug7 => "augmented-seventh",
        .ninth, .nine_sus4 => "dominant-ninth",
        .maj9 => "major-ninth",
        .min9 => "minor-ninth",
        .eleventh => "dominant-11th",
        .maj11 => "major-11th",
        .min11 => "minor-11th",
        .thirteenth => "dominant-13th",
        .maj13 => "major-13th",
        .min13 => "minor-13th",
    };
}
fn item(w: *std.Io.Writer, p: *const Song.Part, score: *const engraver.Score, x: *const engraver.Item) !void {
    const v = @as(u32, x.staff) * 4 + x.voice + 1;
    if (x.whole) {
        try w.print("<note><rest measure=\"yes\"/><duration>{d}</duration><voice>{d}</voice>", .{ score.meter.bar(), v });
        if (score.staves > 1) try w.print("<staff>{d}</staff>", .{@as(u32, x.staff) + 1});
        return w.writeAll("</note>\n");
    }
    for (0..@max(1, x.count)) |i| {
        try w.writeAll("<note");
        if (x.count > 0) try w.print(" dynamics=\"{d:.1}\"", .{@as(f32, @floatFromInt(p.notes.items[x.heads[i].note].velocity)) * 100 / 90});
        try w.writeByte('>');
        if (i > 0) try w.writeAll("<chord/>");
        const h: ?*const engraver.Head = if (x.count > 0) &x.heads[i] else null;
        if (h) |y| {
            if (p.drums) {
                try w.print("<unpitched><display-step>{c}</display-step><display-octave>{d}</display-octave></unpitched>", .{ keys.letters[@intCast(@mod(y.place, 7))], @divFloor(y.place, 7) });
            } else {
                try w.print("<pitch><step>{c}</step>", .{keys.letters[y.name.step]});
                if (y.name.alter != 0) try w.print("<alter>{d}</alter>", .{y.name.alter});
                try w.print("<octave>{d}</octave></pitch>", .{@divFloor(y.place, 7)});
            }
        } else try w.writeAll("<rest/>");
        try w.print("<duration>{d}</duration>", .{x.value.ticks()});
        if (h) |y| {
            if (y.held) try w.writeAll("<tie type=\"stop\"/>");
            if (y.tied) try w.writeAll("<tie type=\"start\"/>");
        }
        try w.print("<voice>{d}</voice><type>{s}</type>", .{ v, sizes[x.value.size] });
        if (x.value.dotted) try w.writeAll("<dot/>");
        if (h) |y| if (y.shown) try w.print("<accidental>{s}</accidental>", .{switch (y.name.alter) {
            0 => "natural",
            1 => "sharp",
            -1 => "flat",
            else => if (y.name.alter > 0) "double-sharp" else "flat-flat",
        }});
        if (x.value.triplet) try w.writeAll("<time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes></time-modification>");
        if (x.count > 0 and x.value.size > 0) try w.print("<stem>{s}</stem>", .{if (x.up) "up" else "down"});
        if (h) |y| if (y.cross) try w.writeAll("<notehead>x</notehead>");
        if (score.staves > 1) try w.print("<staff>{d}</staff>", .{@as(u32, x.staff) + 1});
        if (i == 0 and x.beam > 0) try beamsOf(w, score, x);
        if (h) |y| {
            const touch = if (i == 0 and !y.held) touches.get(x.touch) else "";
            if (y.held or y.tied or touch.len > 0) {
                try w.writeAll("<notations>");
                if (y.held) try w.writeAll("<tied type=\"stop\"/>");
                if (y.tied) try w.writeAll("<tied type=\"start\"/>");
                if (touch.len > 0) try w.print("<articulations><{s}/></articulations>", .{touch});
                try w.writeAll("</notations>");
            }
            if (i == 0) for (x.slice()) |*z| if (!z.held and p.notes.items[z.note].sung.on()) {
                try lyric(w, p, z.note);
                break;
            };
        }
        try w.writeAll("</note>\n");
    }
}
fn lyric(w: *std.Io.Writer, p: *const Song.Part, i: u32) !void {
    const s = &p.notes.items[i].sung;
    // Whether a word was left open before it.
    var k = i;
    const open = while (k > 0) {
        k -= 1;
        if (p.notes.items[k].sung.on()) break p.notes.items[k].sung.after == .more;
    } else false;
    const more = s.after == .more;
    try w.print("<lyric number=\"1\"><syllabic>{s}</syllabic><text>", .{if (open) (if (more) "middle" else "end") else if (more) "begin" else "single"});
    try escaped(w, s.text());
    try w.writeAll("</text>");
    if (s.after == .line) try w.writeAll("<end-line/>");
    try w.writeAll("</lyric>");
}
fn beamsOf(w: *std.Io.Writer, score: *const engraver.Score, x: *const engraver.Item) !void {
    var before: ?*const engraver.Item = null;
    var after: ?*const engraver.Item = null;
    for (score.items) |*y| if (y.beam == x.beam) {
        if (y.at < x.at) before = y;
        if (y.at > x.at and after == null) after = y;
    };
    for (1..@as(usize, x.value.size) - 1) |n| {
        const left = if (before) |y| y.value.size >= n + 2 else false;
        const right = if (after) |y| y.value.size >= n + 2 else false;
        try w.print("<beam number=\"{d}\">{s}</beam>", .{ n, if (left and right) "continue" else if (left) "end" else if (right) "begin" else if (before != null) "backward hook" else "forward hook" });
    }
}

/// Goes through a file tag by tag. Whatever it does not know, it leaves out.
const Tags = struct {
    text: []const u8,
    at: usize = 0,
    const Tag = struct { name: []const u8, rest: []const u8, kind: enum { open, close, single } };
    /// The next tag, with `before` as the words in front of it.
    fn next(t: *Tags, before: *[]const u8) ?Tag {
        while (true) {
            const from = t.at;
            const a = std.mem.findScalarPos(u8, t.text, t.at, '<') orelse return null;
            before.* = t.text[from..a];
            if (std.mem.startsWith(u8, t.text[a..], "<!--")) {
                t.at = (std.mem.findPos(u8, t.text, a, "-->") orelse return null) + 3;
                continue;
            }
            const z = std.mem.findScalarPos(u8, t.text, a, '>') orelse return null;
            t.at = z + 1;
            const body = t.text[a + 1 .. z];
            if (body.len == 0 or body[0] == '?' or body[0] == '!') continue;
            const shut = body[0] == '/';
            const inner = std.mem.trim(u8, if (shut) body[1..] else body, "/ \t\r\n");
            const n = std.mem.findAny(u8, inner, " \t\r\n") orelse inner.len;
            return .{ .name = inner[0..n], .rest = inner[n..], .kind = if (shut) .close else if (body[body.len - 1] == '/') .single else .open };
        }
    }
    fn value(tag: Tag, name: []const u8) ?[]const u8 {
        var from: usize = 0;
        while (std.mem.findPos(u8, tag.rest, from, name)) |i| {
            from = i + name.len;
            if (i == 0 or !std.ascii.isWhitespace(tag.rest[i - 1])) continue;
            const r = std.mem.trimStart(u8, tag.rest[from..], " ");
            if (r.len < 3 or r[0] != '=') continue;
            const q = std.mem.trimStart(u8, r[1..], " ");
            if (q.len == 0 or q[0] != '"' and q[0] != '\'') continue;
            const end = std.mem.findScalarPos(u8, q, 1, q[0]) orelse return null;
            return q[1..end];
        }
        return null;
    }
};
fn plain(a: std.mem.Allocator, str: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    outer: while (i < str.len and out.items.len < 120) {
        for ([_][]const u8{ "&lt;", "&gt;", "&amp;", "&quot;", "&apos;" }, "<>&\"'") |code, c| if (std.mem.startsWith(u8, str[i..], code)) {
            try out.append(a, c);
            i += code.len;
            continue :outer;
        };
        try out.append(a, str[i]);
        i += 1;
    }
    return @import("midi.zig").clean(a, out.items);
}
fn is(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}
fn number(str: []const u8) f64 {
    const x = std.fmt.parseFloat(f64, std.mem.trim(u8, str, " \t\r\n")) catch return 0;
    return if (std.math.isFinite(x)) std.math.clamp(x, -1e6, 1e6) else 0;
}
pub fn read(alloc: std.mem.Allocator, text: []const u8) !Song {
    if (std.mem.startsWith(u8, text, "PK")) return error.SqueezedScore;
    if (std.mem.find(u8, text, "<score-timewise") != null) return error.TimewiseScore;
    if (std.mem.find(u8, text, "<score-partwise") == null) return error.NoScore;
    var song = Song.init(alloc);
    errdefer song.deinit();
    const a = song.arena.allocator();
    var t = Tags{ .text = text };
    var words: []const u8 = "";
    // The names of the parts, in the order in which they come later.
    var ids: std.ArrayList([2][]const u8) = .empty;
    var part_now: ?*Song.Part = null;
    var divisions: f64 = 1;
    var at: f64 = 0;
    var start: f64 = 0;
    var widest: f64 = 0;
    var last: f64 = 0;
    var total: usize = 0;
    var fifths: i32 = 0;
    var mode: []const u8 = "";
    var beats: u8 = 0;
    var ties: std.ArrayList(struct { pitch: u7, note: usize }) = .empty;
    var note: struct { step: ?u3 = null, alter: i32 = 0, octave: i32 = 4, long: f64 = 0, chord: bool = false, rest: bool = false, grace: bool = false, tie: bool = false, held: bool = false, drums: bool = false, touch: engraver.Touch = .plain, loud: f64 = 100, verse: u32 = 0, words: [48]u8 = undefined, letters: usize = 0, more: bool = false, line: bool = false } = .{};
    var chord: struct {
        root: keys.Name = .{},
        bass: ?keys.Name = null,
        kind: Chord.Kind = .major,
        sign: []const u8 = "",
        inversion: u8 = 0,
        degree: u8 = 0,
    } = .{};
    var inside: enum { nothing, note, harmony } = .nothing;
    var offset: f64 = 0;
    while (t.next(&words)) |tag| {
        const done = tag.kind == .close;
        if (is(tag.name, "score-part") and tag.kind == .open) {
            if (ids.items.len < Song.most_parts) try ids.append(a, .{ Tags.value(tag, "id") orelse "", "" });
        } else if (is(tag.name, "part-name") and done) {
            if (ids.items.len > 0) ids.items[ids.items.len - 1][1] = try plain(a, words);
        } else if ((is(tag.name, "work-title") or is(tag.name, "movement-title")) and done) {
            song.title = try plain(a, words);
        } else if (is(tag.name, "part") and tag.kind == .open) {
            if (song.parts.items.len == Song.most_parts) return error.TooManyParts;
            try song.parts.append(a, .{});
            part_now = &song.parts.items[song.parts.items.len - 1];
            const id = Tags.value(tag, "id") orelse "";
            for (ids.items) |x| if (is(x[0], id)) {
                part_now.?.name = x[1];
            };
            at = 0;
            start = 0;
            widest = 0;
            ties.clearRetainingCapacity();
        } else if (is(tag.name, "measure")) {
            if (done) {
                at = @max(at, widest);
            } else start = at;
            widest = at;
        } else if (is(tag.name, "divisions") and done) {
            divisions = @max(0.001, number(words));
        } else if (is(tag.name, "fifths") and done) {
            fifths = @intFromFloat(std.math.clamp(number(words), -7, 7));
        } else if (is(tag.name, "mode") and done) {
            mode = std.mem.trim(u8, words, " \r\n\t");
        } else if (is(tag.name, "key") and done) {
            if (song.key == null) song.key = Song.keyOf(fifths, is(mode, "minor"));
        } else if (is(tag.name, "beats") and done) {
            beats = @intFromFloat(std.math.clamp(number(words), 0, 99));
        } else if (is(tag.name, "beat-type") and done) {
            const unit = number(words);
            if (song.meter == null) for (engraver.meters) |m| {
                if (m.beats == beats and @as(f64, @floatFromInt(m.unit)) == unit) song.meter = m;
            };
        } else if (is(tag.name, "direction") and !done or is(tag.name, "harmony") and tag.kind == .open) {
            offset = 0;
            chord = .{};
            inside = if (tag.name[0] == 'h') .harmony else .nothing;
        } else if (is(tag.name, "offset") and done) {
            offset = number(words) / divisions * beat;
        } else if (is(tag.name, "sound") and !done) {
            if (Tags.value(tag, "tempo")) |x| {
                const bpm = number(x);
                if (bpm > 0 and song.speeds.items.len < 4096) try song.speeds.append(a, .{ .at = tick(at + offset), .bpm = bpm });
            }
        } else if (is(tag.name, "note") and tag.kind == .open) {
            note = .{};
            inside = .note;
            if (Tags.value(tag, "dynamics")) |x| note.loud = number(x);
        } else if (is(tag.name, "backup") and tag.kind == .open or is(tag.name, "forward") and tag.kind == .open) {
            note = .{};
            inside = .nothing;
        } else if (is(tag.name, "duration") and done) {
            note.long = @max(0, number(words)) / divisions * beat;
        } else if (is(tag.name, "backup") and done) {
            at = @max(start, at - note.long);
        } else if (is(tag.name, "forward") and done) {
            at += note.long;
            widest = @max(widest, at);
        } else if (inside == .harmony) {
            if (is(tag.name, "root-step") and done or is(tag.name, "bass-step") and done) {
                const n = keys.Name.read(std.mem.trim(u8, words, " \r\n\t")) orelse continue;
                if (tag.name[0] == 'r') chord.root = n[0] else chord.bass = n[0];
            } else if (is(tag.name, "root-alter") and done) {
                chord.root.alter = @intFromFloat(std.math.clamp(number(words), -2, 2));
            } else if (is(tag.name, "bass-alter") and done) {
                if (chord.bass) |*b| b.alter = @intFromFloat(std.math.clamp(number(words), -2, 2));
            } else if (is(tag.name, "inversion") and done) {
                chord.inversion = std.fmt.parseInt(u8, std.mem.trim(u8, words, " \r\n\t"), 10) catch 0;
            } else if (is(tag.name, "degree-value") and done) {
                chord.degree = std.fmt.parseInt(u8, std.mem.trim(u8, words, " \r\n\t"), 10) catch 0;
            } else if (is(tag.name, "degree-type") and done) {
                if (chord.degree == 5 and is(std.mem.trim(u8, words, " \r\n\t"), "subtract")) {
                    if (chord.kind == .major) chord.kind = .third;
                    if (chord.kind == .minor) chord.kind = .minor_third;
                }
                chord.degree = 0;
            } else if (is(tag.name, "kind")) {
                if (!done) chord.sign = Tags.value(tag, "text") orelse "?" else {
                    // What stands on the paper says more than the plain kind.
                    var room: [24]u8 = undefined;
                    const sign = try plain(a, chord.sign);
                    const told = std.fmt.bufPrint(&room, "C{s}", .{sign}) catch "?";
                    const by_text = if (is(sign, "?")) null else Chord.read(told);
                    chord.kind = if (by_text) |c| c.kind else for (Chord.kinds) |k| {
                        if (is(kindOf(k), std.mem.trim(u8, words, " \r\n\t"))) break k;
                    } else .major;
                }
            } else if (is(tag.name, "harmony") and done) {
                inside = .nothing;
                if (song.chords.items.len < 4096 and song.parts.items.len == 1) {
                    var c = Chord{ .root = chord.root.class(), .kind = chord.kind };
                    if (chord.bass) |b| {
                        if (b.class() != c.root) c.bass = b.class();
                    } else if (chord.inversion > 0 and chord.inversion < c.tones().len) {
                        c = c.inverted(chord.inversion);
                    }
                    try song.chords.append(a, .{ .at = tick(at + offset), .chord = c });
                }
            }
        } else if (inside == .note) {
            if (!done) {
                if (is(tag.name, "chord")) note.chord = true;
                if (is(tag.name, "rest")) note.rest = true;
                if (is(tag.name, "grace")) note.grace = true;
                if (is(tag.name, "unpitched")) note.drums = true;
                // Only the first verse is read.
                if (is(tag.name, "lyric")) note.verse += 1;
                if (is(tag.name, "end-line") and note.verse == 1) note.line = true;
                if (is(tag.name, "tie")) if (Tags.value(tag, "type")) |x| {
                    if (is(x, "start")) note.tie = true else note.held = true;
                };
                for (std.enums.values(engraver.Touch)) |x| if (x != .plain and is(tag.name, touches.get(x))) {
                    note.touch = x;
                };
            } else if (is(tag.name, "step") or is(tag.name, "display-step")) {
                if (keys.Name.read(std.mem.trim(u8, words, " \r\n\t"))) |n| note.step = n[0].step;
            } else if (is(tag.name, "alter")) {
                note.alter = @intFromFloat(@round(std.math.clamp(number(words), -2, 2)));
            } else if (note.verse == 1 and is(tag.name, "syllabic")) {
                const how = std.mem.trim(u8, words, " \r\n\t");
                note.more = is(how, "begin") or is(how, "middle");
            } else if (note.verse == 1 and (is(tag.name, "text") or is(tag.name, "elision"))) {
                // Two that are drawn together come one after the other.
                const says = if (tag.name[0] == 'e') " " else std.mem.trim(u8, try plain(a, words), " \r\n\t");
                const n = @min(says.len, note.words.len - note.letters);
                @memcpy(note.words[note.letters..][0..n], says[0..n]);
                note.letters += n;
            } else if (is(tag.name, "octave") or is(tag.name, "display-octave")) {
                note.octave = @intFromFloat(std.math.clamp(number(words), -1, 10));
            } else if (is(tag.name, "notehead")) {
                if (is(std.mem.trim(u8, words, " "), "x")) note.alter = 9;
            } else if (is(tag.name, "note")) {
                inside = .nothing;
                const p = part_now orelse continue;
                if (note.grace) continue;
                const from = if (note.chord) last else at;
                if (!note.chord) {
                    last = at;
                    at += note.long;
                    widest = @max(widest, at);
                }
                if (note.rest or note.long <= 0 or at > Song.latest) continue;
                const place = note.octave * 7 + (note.step orelse continue);
                const pitch = if (note.drums) engraver.drumAt(place, note.alter == 9) orelse 38 else keys.Spelled.pitch(place, if (note.alter == 9) 0 else note.alter) orelse continue;
                if (note.drums) p.drums = true;
                const end = tick(from + note.long);
                if (note.held) if (for (ties.items, 0..) |x, i| {
                    if (x.pitch == pitch) break i;
                } else null) |i| {
                    const old = &p.notes.items[ties.items[i].note];
                    if (end > old.start) old.length = end - old.start;
                    if (!note.tie) _ = ties.swapRemove(i);
                    continue;
                };
                if (total == Song.most_notes) return error.TooManyNotes;
                total += 1;
                try p.notes.append(a, .{
                    .start = tick(from),
                    .length = @max(1, end -| tick(from)),
                    .pitch = pitch,
                    .velocity = @intFromFloat(std.math.clamp(@round(note.loud * 0.9), 1, 127)),
                    .touch = note.touch,
                    .sung = .of(note.words[0..note.letters], if (note.line) .line else if (note.more) .more else .word),
                    // The names stay as they were written, where the key would choose others.
                    .sign = if (note.drums or (song.key orelse Key{}).spell(@intCast(pitch % 12), .nowhere).step == note.step.?) .auto else switch (note.alter) {
                        1 => .sharp,
                        -1 => .flat,
                        0 => .natural,
                        else => .auto,
                    },
                });
                if (note.tie and ties.items.len < 256) try ties.append(a, .{ .pitch = pitch, .note = p.notes.items.len - 1 });
            }
        }
    }
    song.settle();
    if (song.parts.items.len == 0) return error.NoNotes;
    return song;
}
fn tick(x: f64) u32 {
    return @intFromFloat(@round(std.math.clamp(x, 0, 2 * Song.latest)));
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const alloc_t = std.testing.allocator;
test "dyads, extended harmony and slash bass retain their symbols and offsets" {
    var s = try @import("midi.zig").example(alloc_t);
    defer s.deinit();
    s.chords.clearRetainingCapacity();
    for ([_][]const u8{ "C3", "Cm3/Eb", "C5", "Cmaj11/F", "C13/A", "C/F#" }, 0..) |name, i| {
        try s.chords.append(s.arena.allocator(), .{ .at = @intCast(i * beat / 4), .chord = Chord.read(name).? });
    }
    const file = try write(alloc_t, &s, .{ .long = 0 });
    defer alloc_t.free(file);
    try equal(2, std.mem.count(u8, file, "<degree-type>subtract</degree-type>"));
    try equal(3, std.mem.count(u8, file, "<inversion>"));
    try expect(std.mem.find(u8, file, "<inversion>6</inversion>") != null);
    try expect(std.mem.find(u8, file, ">major-11th</kind>") != null);
    var t = try read(alloc_t, file);
    defer t.deinit();
    try equal(s.chords.items.len, t.chords.items.len);
    for (s.chords.items, t.chords.items) |x, y| try expect(x.at == y.at and x.chord.same(y.chord));
}
test "MusicXML imports inversion numbers alone and prefers explicit bass notes" {
    const file =
        \\<score-partwise><part id="P1"><measure number="1">
        \\<harmony><root><root-step>C</root-step></root><kind>major</kind><inversion>2</inversion></harmony>
        \\<harmony><root><root-step>C</root-step></root><kind>minor</kind><inversion>1</inversion>
        \\<degree><degree-value>5</degree-value><degree-alter>0</degree-alter><degree-type>subtract</degree-type></degree><offset>1</offset></harmony>
        \\<harmony><root><root-step>C</root-step></root><kind>major</kind><inversion>1</inversion>
        \\<bass><bass-step>F</bass-step><bass-alter>1</bass-alter></bass><offset>2</offset></harmony>
        \\<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration></note></measure></part></score-partwise>
    ;
    var song = try read(alloc_t, file);
    defer song.deinit();
    try equal(3, song.chords.items.len);
    for (song.chords.items, [_][]const u8{ "C/G", "Cm3/Eb", "C/F#" }) |x, name| try expect(x.chord.same(Chord.read(name).?));
}
test "a score comes back as it was written" {
    var s = try @import("midi.zig").example(alloc_t);
    defer s.deinit();
    const file = try write(alloc_t, &s, .{ .long = 0 });
    defer alloc_t.free(file);
    var t = try read(alloc_t, file);
    defer t.deinit();
    try std.testing.expectEqualStrings(s.title, t.title);
    try equal(s.meter, t.meter);
    try equal(s.key, t.key);
    for (s.parts.items, t.parts.items) |*x, *y| {
        try std.testing.expectEqualStrings(x.name, y.name);
        try equal(x.drums, y.drums);
        try equal(x.notes.items.len, y.notes.items.len);
        for (x.notes.items, y.notes.items) |n, m| {
            try expect(n.start == m.start and n.pitch == m.pitch and n.velocity == m.velocity and n.touch == m.touch and std.meta.eql(n.sung, m.sung));
            if (!x.drums) try equal(n.length, m.length);
        }
    }
    try equal(engraver.Sign.sharp, for (t.parts.items[0].notes.items) |n| {
        if (n.pitch == 78) break n.sign;
    } else unreachable);
    for (s.speeds.items, t.speeds.items) |x, y| try expect(x.at == y.at and @abs(x.bpm - y.bpm) < 0.001);
    try equal(2, t.chords.items.len);
    for (s.chords.items, t.chords.items) |x, y| try expect(x.at == y.at and x.chord.same(y.chord));
}
test "random scores survive the way there and back" {
    var random = std.Random.DefaultPrng.init(2);
    const r = random.random();
    for (0..120) |_| {
        var s = Song.init(alloc_t);
        defer s.deinit();
        const a = s.arena.allocator();
        s.key = Song.keyOf(r.intRangeAtMost(i32, -6, 6), r.boolean());
        s.meter = engraver.meters[r.uintLessThan(usize, engraver.meters.len)];
        var p = Song.Part{ .name = "One" };
        // One voice in sixteenths, so nothing has to be cut short.
        var at: u32 = 0;
        while (at < 20 * beat) {
            const long = beat / 4 * (1 + r.uintLessThan(u32, 9));
            if (r.uintLessThan(u8, 4) > 0) try p.notes.append(a, .{ .start = at, .length = long, .pitch = r.intRangeAtMost(u7, 50, 90) });
            at += long;
        }
        if (p.notes.items.len == 0) continue;
        try s.parts.append(a, p);
        for (0..6) |i| try s.chords.append(a, .{ .at = @intCast(i * 2400 + 480), .chord = .{ .root = @intCast(i * 2), .kind = r.enumValue(Chord.Kind) } });
        const file = try write(alloc_t, &s, .{ .long = 0, .triplets = false, .staves = .treble });
        defer alloc_t.free(file);
        var t = try read(alloc_t, file);
        defer t.deinit();
        try equal(p.notes.items.len, t.parts.items[0].notes.items.len);
        for (p.notes.items, t.parts.items[0].notes.items) |n, m| {
            // A gap of a sixteenth behind a note is not written.
            try expect(n.start == m.start and n.pitch == m.pitch and (n.length == m.length or n.length + beat / 4 == m.length));
        }
        const long = file_end: {
            var bars: u32 = 0;
            while (bars * s.meter.?.bar() < s.end()) bars += 1;
            break :file_end bars * s.meter.?.bar();
        };
        var n: usize = 0;
        for (s.chords.items) |x| if (x.at < long) {
            try expect(t.chords.items[n].at == x.at and t.chords.items[n].chord.same(x.chord));
            n += 1;
        };
        try equal(n, t.chords.items.len);
    }
}
test "a broken score does no harm" {
    var s = try @import("midi.zig").example(alloc_t);
    defer s.deinit();
    const file = try write(alloc_t, &s, .{ .long = 0 });
    defer alloc_t.free(file);
    var random = std.Random.DefaultPrng.init(3);
    const r = random.random();
    const bad = try alloc_t.dupe(u8, file);
    defer alloc_t.free(bad);
    for (0..600) |_| {
        @memcpy(bad, file);
        for (0..1 + r.uintLessThan(usize, 12)) |_| bad[r.uintLessThan(usize, bad.len)] = "<>/\"9-e.&x"[r.uintLessThan(usize, 10)];
        var t = read(alloc_t, bad[0..r.uintAtMost(usize, bad.len)]) catch |e| {
            try expect(e != error.OutOfMemory);
            continue;
        };
        t.deinit();
    }
}
