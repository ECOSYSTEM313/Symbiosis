//! Notes on their way out of a song and into it, as MusicXML for programs that print
//! scores and as MIDI files for everything else. One track becomes one part for each
//! lane that it uses, and a part becomes one track.
const std = @import("std");
const chrono = @import("clip");
const theory = @import("theory");
const words = @import("words");
const Ui = @import("ui.zig");
const Session = @import("session.zig");
const Groups = @import("groups.zig");
const Track = @import("../rack/track.zig");
const Tempo = @import("../rack/tempo.zig");
const Label = @import("../rack/label.zig");
const Score = @import("ui/score.zig");
const Sung = @import("sung.zig");
const grid = @import("ui/grid.zig");
const style = @import("ui/style.zig");
const Song = theory.Song;
const Timeline = Session.Timeline;
const Clip = Track.Clip;
const Curves = Track.Curves;

pub const Form = enum { xml, midi };
const endings = [_][]const u8{ "mid", "midi", "smf", "kar", "musicxml", "xml", "mxl", "lrc" };
/// Files are not larger than this.
const heaviest = 64 << 20;
/// So many ticks fit into a clip.
const longest = Clip.max_steps * Track.ticks_per_step;

/// Whether a file has notes instead of sound, by its name.
pub fn isPaper(path: []const u8) bool {
    const end = std.fs.path.extension(path);
    if (end.len < 2) return false;
    for (endings) |k| if (std.ascii.eqlIgnoreCase(end[1..], k)) return true;
    return false;
}

fn isWords(path: []const u8) bool {
    return std.ascii.endsWithIgnoreCase(path, ".lrc");
}

/// The open clip as it is played the first time, or the timeline from its beginning to
/// its end.
pub fn collect(alloc: std.mem.Allocator, s: *const Session, lister: *Track.Lister, whole: bool, form: Form) !Song {
    return collectFrom(alloc, s, lister, if (whole) .timeline else .opened, form);
}

/// A second window can keep following a grid clip without opening it in the editor.
pub const Source = union(enum) { timeline, opened, grid: Session.Spot };
pub fn collectFrom(alloc: std.mem.Allocator, s: *const Session, lister: *Track.Lister, source: Source, form: Form) !Song {
    var song = Song.init(alloc);
    errdefer song.deinit();
    const a = song.arena.allocator();
    song.key = Score.keyOf(s);
    lister.known = null;
    defer lister.known = null;
    if (source != .timeline) {
        const slot = (if (source == .grid) s.at(source.grid) else s.opened()) orelse return error.NothingToWrite;
        if (slot.body != .notes) return error.NothingToWrite;
        const c = &slot.body.notes.clip;
        const strip = if (source == .grid) source.grid.strip else s.open.strip;
        const origin = if (source == .grid) 0 else Ui.clip.songOrigin(s);
        if (c.native_key != null) song.key = .{ .tonic = c.settings.root, .scale = c.settings.scale };
        try voices(&song, s, strip, lister, form, &.{.{ .clip = c, .at = 0, .from = 0, .to = c.length(), .origin = origin }});
        song.meter = theory.write.meters[c.meter];
        const block = if (source == .opened) s.time.open else null;
        try song.speeds.append(a, .{ .at = 0, .bpm = if (block) |id| Timeline.speedOf(s, id) else s.engine.speed() });
        try chordsOf(&song, s, c, @floatFromInt(origin), @intCast(c.length()));
    } else {
        for (s.strips.items, 0..) |*x, i| if (x.sort() == .midi) {
            var pieces: std.ArrayList(Piece) = .empty;
            for (x.line.items) |*b| if (b.leaf.slot.body == .notes) {
                const c = &b.leaf.slot.body.notes.clip;
                if (song.meter == null) song.meter = theory.write.meters[c.meter];
                try pieces.append(a, .{ .clip = c, .at = b.origin(), .from = b.at, .to = b.end() });
            };
            try voices(&song, s, i, lister, form, pieces.items);
        };
        if (s.time.meters.len != 0) {
            song.meter = theory.write.meters[s.time.meters.at(0).meter];
            for (s.time.meters.items()) |p| if (p.at > 0) {
                try song.signatures.append(a, .{ .at = @intCast(p.at), .meter = p.meter });
            };
        }
        try speedsOf(&song, .{ .base = Timeline.tempoOf(s, 0), .steps = s.time.tempos.items });
        const end = song.end();
        if (end > 0) try chordsOf(&song, s, null, 0, full(end, Track.bar));
    }
    song.settle();
    if (song.parts.items.len == 0) return error.NothingToWrite;
    return song;
}

/// Both file formats play discrete tempo events. Keep every point the player
/// wrote, then share the remaining timeline slots between the ramps. Even a
/// very long score can come back without losing its last tempo changes.
fn speedsOf(song: *Song, course: Tempo.Course) !void {
    const a = song.arena.allocator();
    var wanted: [Tempo.most]usize = @splat(0);
    var total: usize = 0;
    var ramps: usize = 0;
    var from: i64 = 0;
    for (course.steps, 0..) |x, i| {
        defer from = x.at;
        if (!x.ramp or x.at <= from + 1) continue;
        const span = course.span(@floatFromInt(from));
        if (span.slope == 0) continue;
        // At equal time intervals the timing error falls with the square
        // of the number of intervals. Aim for a fraction of a millisecond.
        const duration = span.seconds(@floatFromInt(x.at - from));
        const change = @abs(@log(Tempo.clean(x.bpm) / span.bpm));
        wanted[i] = @min(@as(usize, @intCast(x.at - from - 1)), @as(usize, @intFromFloat(@ceil(@sqrt(duration * change * 1000)))));
        total += wanted[i];
        ramps += 1;
    }
    var room = Tempo.most - course.steps.len;
    try song.speeds.ensureTotalCapacity(a, 1 + course.steps.len + @min(room, total));
    song.speeds.appendAssumeCapacity(.{ .at = 0, .bpm = course.base });
    for (course.steps, 0..) |x, i| {
        const prev = &song.speeds.items[song.speeds.items.len - 1];
        const bpm = Tempo.clean(x.bpm);
        if (x.ramp and prev.bpm != bpm) prev.mark = if (bpm > prev.bpm) .faster else .slower;
        if (wanted[i] > 0) {
            // Leave one event for every later ramp whenever possible.
            const count = if (room < ramps) @as(usize, @intFromBool(room > 0)) else @min(wanted[i], room - ramps + 1, @max(1, room * wanted[i] / total));
            total -= wanted[i];
            room -= count;
            ramps -= 1;
            if (count > 0) addSamples(song, course.span(@floatFromInt(prev.at)), prev.at, @intCast(x.at), count);
        }
        song.speeds.appendAssumeCapacity(.{ .at = @intCast(x.at), .bpm = bpm });
    }
}

/// Leave the exact starting tempo on its tick. Each subsequent step covers
/// the same elapsed time as the corresponding part of the real curve.
fn addSamples(song: *Song, span: Tempo.Span, start: u32, end: u32, count: usize) void {
    const length = end - start;
    const duration = span.seconds(@floatFromInt(length));
    const last = span.bpm + span.slope * @as(f64, @floatFromInt(length));
    var at: u32 = 1;
    var elapsed = 1 / (Tempo.unit * span.bpm);
    for (1..count + 1) |i| {
        const time = duration * @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(count));
        const next = std.math.clamp(@as(u32, @intFromFloat(@round(span.ticks(time)))), at + 1, length - @as(u32, @intCast(count - i)));
        const remaining = span.seconds(@floatFromInt(next)) - elapsed;
        const ticks: f64 = @floatFromInt(next - at);
        const bpm = if (remaining <= 0) last else std.math.clamp(ticks / (Tempo.unit * remaining), @min(span.bpm, last), @max(span.bpm, last));
        song.speeds.appendAssumeCapacity(.{ .at = start + at, .bpm = bpm, .mark = .hidden });
        elapsed += ticks / (Tempo.unit * bpm);
        at = next;
    }
}
/// A clip that goes round from one tick to another. `at` is where it would
/// begin in the file. A clip exported alone keeps its song origin for chords.
const Piece = struct { clip: *const Clip, at: i64, from: i64, to: i64, origin: ?i64 = null };
/// Stands for the number of a note that the sequencer plays and nobody has written.
pub const sequenced = (1 << 20) - 1;
fn voices(song: *Song, s: *const Session, strip: usize, lister: *Track.Lister, form: Form, pieces: []const Piece) !void {
    const a = song.arena.allocator();
    var parts: [Track.lanes]Song.Part = @splat(.{});
    // Share the file budgets across parts so a dense lane can use the room
    // left by sparse ones, even when the session has hundreds of tracks.
    var moves: usize = Song.most_moves;
    var notes: usize = Song.most_notes;
    for (song.parts.items) |part| {
        moves -= part.moves.items.len;
        notes -= part.notes.items.len;
    }
    for (pieces) |p| {
        const long = p.clip.length();
        var pass = @divFloor(p.from - p.at, long);
        while (p.at + pass * long < p.to) : (pass += 1) {
            const base = p.at + pass * long;
            for (p.clip.notes(), 0..) |m, number| if (m.start < long and m.comes(pass)) {
                const voicing = p.clip.voicing(m);
                for (0..voicing.count()) |i| {
                    const tone = voicing.tone(i);
                    try put(a, &parts[voicing.lane], p, base + m.start, if (form == .midi) voicing.long else m.length, .{ .start = 0, .length = 0, .pitch = tone.pitch, .velocity = if (form == .midi or voicing.pad != null) tone.velocity else m.velocity, .touch = m.touch, .sign = m.sign, .sung = if (i == 0) m.sung else .{}, .index = @intCast(number) });
                }
            };
            if (p.clip.sequencer) for (lister.sequenceAt(p.clip, pass, p.origin orelse p.at)) |m| {
                // The one that is drawn begins with the clip, and this one with its pass.
                try put(a, &parts[m.lane], p, p.at + m.tick, m.end - m.tick, .{ .start = 0, .length = 0, .pitch = m.pitch, .velocity = m.velocity, .index = sequenced });
            };
            if (form == .midi) try movesOf(a, &parts, &p, base, &moves);
            var total: usize = 0;
            for (parts) |x| total += x.notes.items.len;
            if (total > notes) return error.TooManyNotes;
        }
    }
    var used: usize = 0;
    for (parts) |x| used += @intFromBool(x.notes.items.len > 0);
    // The passes of one clip come one after the other, but its wheels side by side.
    for (&parts) |*x| std.mem.sort(Song.Move, x.moves.items, {}, struct {
        fn before(_: void, m: Song.Move, n: Song.Move) bool {
            return m.at < n.at;
        }
    }.before);
    var room: [Label.room + 8]u8 = undefined;
    const name = s.called(strip, &room);
    for (&parts, 0..) |*x, lane| if (x.notes.items.len > 0) {
        if (song.parts.items.len == Song.most_parts) return error.TooManyParts;
        x.drums = lane == Track.drum_lane;
        x.lane = @intCast(lane);
        x.name = if (used == 1) try a.dupe(u8, name) else try std.fmt.allocPrint(a, "{s} - {s}", .{ name, chrono.Pattern.names[lane] });
        try song.parts.append(a, x.*);
    };
}
/// What the wheels of a clip do in one pass, as often as somebody can hear it.
fn movesOf(a: std.mem.Allocator, parts: *[Track.lanes]Song.Part, p: *const Piece, base: i64, remaining: *usize) !void {
    const every = 10;
    const first = @max(base, p.from);
    const last = @min(base + p.clip.length(), p.to);
    if (first >= last) return;
    var i: usize = 0;
    while (p.clip.curves.from(i)) |curve| : (i += curve.len) {
        const w = curve[0].wheel;
        // The knobs of the rack come after all wheels.
        if (w.knob) break;
        const to = &parts[w.lane].moves;
        const fine: f32 = if (w.number() == Song.Move.bend) 8192 else 127;
        var said: ?f32 = null;
        var tick = first;
        while (tick < last) : (tick += every) {
            const v = @round(Curves.shareOf(Curves.at(curve, @floatFromInt(tick - base))) * fine) / fine;
            if (v == said) continue;
            // A wheel that rests needs no word until it moves.
            if (said == null and v == 0 and Curves.springs(w.number())) continue;
            if (remaining.* == 0) return error.TooManyMoves;
            remaining.* -= 1;
            said = v;
            try to.append(a, .{ .at = @intCast(tick), .number = w.number(), .key = w.key(), .value = v });
        }
        // What nobody holds goes back.
        if (Curves.springs(w.number()) and (said orelse 0) != 0) {
            if (remaining.* == 0) return error.TooManyMoves;
            remaining.* -= 1;
            try to.append(a, .{ .at = @intCast(last), .number = w.number(), .key = w.key(), .value = 0 });
        }
    }
}
/// Draws into a clip what moves in a part from one tick on.
fn draw(alloc: std.mem.Allocator, c: *Clip, p: *const Song.Part, from: u32) !void {
    const lane: u2 = if (p.drums) Track.drum_lane else 0;
    const long: u32 = @intCast(c.length());
    var pens: [Curves.codes]?Curves.Pen = @splat(null);
    defer for (&pens) |*x| if (x.*) |*pen| pen.deinit(alloc);
    var stands: [Curves.codes]?i16 = @splat(null);
    for (p.moves.items) |x| {
        if (x.at >= from + long) break;
        const w = Curves.Wheel.of(lane, x.number, x.key);
        const value = Curves.valueOf(x.value);
        const springs = Curves.springs(x.number);
        const pen = &pens[w.code];
        if (x.at < from) {
            stands[w.code] = value;
            continue;
        }
        if (pen.* == null) {
            const rest: i16 = stands[w.code] orelse if (springs) 0 else value;
            // A wheel that rests and is told so says nothing.
            if (springs and rest == 0 and value == 0) continue;
            pen.* = try .init(alloc, c.id, w, if (springs) 0 else rest, &c.curves);
            if (rest != 0 or !springs) try pen.*.?.to(alloc, 0, rest, 60);
        }
        try pen.*.?.to(alloc, x.at - from, value, 60);
    }
    // What stood somewhere before, and does not move here.
    for (&pens, stands, 0..) |*pen, value, code| if (pen.* == null) if (value) |v| if (v != 0) {
        const w = Curves.Wheel{ .lane = lane, .code = @intCast(code) };
        pen.* = try .init(alloc, c.id, w, if (Curves.springs(w.number())) 0 else v, &c.curves);
        try pen.*.?.to(alloc, 0, v, 60);
    };
    for (&pens) |*x| if (x.*) |*pen| {
        // One that finds no room is left out, and the notes still come.
        if (!try pen.write(alloc, &c.curves, long, long - 1)) return;
    };
}
fn put(a: std.mem.Allocator, to: *Song.Part, p: Piece, start: i64, long: i64, note: theory.write.Note) !void {
    if (start < p.from or start >= p.to) return;
    var n = note;
    n.start = @intCast(start);
    n.length = @intCast(std.math.clamp(long, 1, p.to - start));
    try to.notes.append(a, n);
}
fn chordsOf(song: *Song, s: *const Session, clip: ?*const Track.Clip, from: f64, long: u32) !void {
    const row = if (clip) |c| if (c.scene_chords.on()) c else null else null;
    const harmony = if (row) |c| &c.scene_chords else &s.chords;
    if (!harmony.on()) return;
    const a = song.arena.allocator();
    // The round comes again and again, and a file has it as often as it is heard.
    var at: u32 = 0;
    const room = try a.alloc(theory.write.At, theory.Harmony.most);
    var last: ?theory.Chord = null;
    while (at < long) : (at += harmony.long) {
        for (harmony.over(from + @as(f64, @floatFromInt(at)), @min(harmony.long, long - at), room)) |x| {
            const chord = if (row) |c| c.inRow(x.chord) else x.chord;
            if (last) |y| if (x.at == 0 and std.meta.eql(chord, y)) continue;
            last = chord;
            try song.chords.append(a, .{ .at = at + x.at, .chord = chord });
        }
    }
}

/// Every clip of a row of the grid, as they sound together: each goes round until the
/// longest one is done. `from` says for each part which track it is and how long its
/// clip is. It lives in the arena of the song. A clip without notes is an empty part, so
/// that somebody can write in it.
pub const Origin = struct { strip: usize, once: u32 };
pub fn collectRow(alloc: std.mem.Allocator, s: *const Session, lister: *Track.Lister, scene: usize, from: *[]const Origin) !Song {
    var song = Song.init(alloc);
    errdefer song.deinit();
    const a = song.arena.allocator();
    song.key = Score.keyOf(s);
    lister.known = null;
    defer lister.known = null;
    var long: i64 = 0;
    var first: ?*const Clip = null;
    for (s.strips.items, 0..) |x, i| if (x.sort() == .midi) if (s.at(.{ .strip = i, .scene = scene })) |slot| if (slot.body == .notes) {
        long = @max(long, slot.body.notes.clip.length());
        if (first == null) first = &slot.body.notes.clip;
    };
    const lead = first orelse return error.NothingToWrite;
    song.meter = theory.write.meters[lead.meter];
    var list: std.ArrayList(Origin) = .empty;
    for (s.strips.items, 0..) |x, i| if (x.sort() == .midi) if (s.at(.{ .strip = i, .scene = scene })) |slot| if (slot.body == .notes) {
        const c = &slot.body.notes.clip;
        const before = song.parts.items.len;
        try voices(&song, s, i, lister, .xml, &.{.{ .clip = c, .at = 0, .from = 0, .to = long, .origin = 0 }});
        if (song.parts.items.len == before and before < Song.most_parts) {
            var room: [Label.room + 8]u8 = undefined;
            const lane = x.keys;
            try song.parts.append(a, .{ .name = try a.dupe(u8, s.called(i, &room)), .drums = lane == Track.drum_lane, .lane = lane });
        }
        for (before..song.parts.items.len) |_| try list.append(a, .{ .strip = i, .once = @intCast(c.length()) });
    };
    if (song.parts.items.len == 0) return error.NothingToWrite;
    try chordsOf(&song, s, lead, 0, @intCast(long));
    from.* = list.items;
    return song;
}

/// The score in CHORDS and both file formats share this exact performance. Reading
/// the actual steps keeps a repeated chord as a new attack, even across a bar.
pub fn chordSong(alloc: std.mem.Allocator, s: *const Session) !Song {
    const h = &s.chords;
    if (!h.on()) return error.NothingToWrite;
    var song = Song.init(alloc);
    errdefer song.deinit();
    const a = song.arena.allocator();
    song.key = h.home;
    song.meter = .{};
    try song.speeds.append(a, .{ .at = 0, .bpm = s.engine.speed() });
    try song.chords.appendSlice(a, h.list());
    const chords = try a.alloc(theory.Chord, h.count);
    const keys = try a.alloc(theory.voices.Keys, h.count);
    for (h.list(), chords) |step, *c| c.* = step.chord;
    try theory.voices.lead(alloc, chords, h.voicing, keys);
    var part = Song.Part{ .name = "Chords" };
    for (h.list(), keys, 0..) |step, *k, i| {
        for (k.slice()) |pitch| try part.notes.append(a, .{
            .start = step.at,
            .length = h.end(i) - step.at,
            .pitch = pitch,
            .velocity = 88,
            .index = @intCast(i),
        });
    }
    try song.parts.append(a, part);
    return song;
}

/// Writes a file into the folder for exports. With the timeline in front it is about all
/// of it, and with Option only about the open clip.
pub fn save(ui: *Ui, s: *const Session, form: Form) !void {
    const io = ui.io orelse return error.NoFolder;
    if (ui.exports.folder.len == 0) return error.NoFolder;
    const alloc = s.engine.alloc;
    const whole = s.time.front and !ui.twin;
    const harmony = Ui.Chords.sheetArea(ui, s) != null;
    var song = if (harmony) try chordSong(alloc, s) else try collect(alloc, s, &ui.work, whole, form);
    defer song.deinit();
    // As it is on the screen.
    if (!harmony and ui.score.on and !whole) song.key = Score.keyIn(ui, s);
    const tune = if (ui.exports.song.len > 0) ui.exports.song else "Untitled";
    var small: [32]u8 = undefined;
    var room: [Label.room + 8]u8 = undefined;
    const a = song.arena.allocator();
    song.title = if (harmony) try std.fmt.allocPrint(a, "{s} - Chords", .{tune}) else if (whole) tune else try std.fmt.allocPrint(a, "{s} {s} - {s}", .{ tune, s.called(s.open.strip, &room), grid.clipName(s.opened().?, &small) });
    const fine = if (harmony) 8 else ui.score.fine;
    const text = switch (form) {
        .midi => try theory.midi.write(alloc, &song),
        .xml => try theory.xml.write(alloc, &song, .{ .key = song.key.?, .meter = song.meter orelse .{}, .long = full(@max(1, song.end()), (song.meter orelse theory.write.Meter{}).bar()), .fine = fine, .exact = harmony, .swing = !harmony and !whole and s.slot().?.clip.swing }),
    };
    defer alloc.free(text);
    try keep(ui, io, a, song.title, if (form == .xml) "musicxml" else "mid", text);
}
/// Writes a file into the folder for exports, and never over another one.
fn keep(ui: *Ui, io: std.Io, a: std.mem.Allocator, title: []const u8, end: []const u8, text: []const u8) !void {
    const base = try a.dupe(u8, title);
    // A name is no path.
    for (base) |*ch| if (ch.* == '/' or ch.* == ':' or ch.* < 32) {
        ch.* = '-';
    };
    // Before the first export, there is no such folder.
    try std.Io.Dir.cwd().createDirPath(io, ui.exports.folder);
    for (1..1000) |k| {
        const name = if (k == 1) try std.fmt.allocPrint(a, "{s}.{s}", .{ base, end }) else try std.fmt.allocPrint(a, "{s} {d}.{s}", .{ base, k, end });
        const path = try std.fs.path.join(a, &.{ ui.exports.folder, name });
        const file = std.Io.Dir.cwd().createFile(io, path, .{ .exclusive = true }) catch |e| switch (e) {
            error.PathAlreadyExists => continue,
            else => return e,
        };
        {
            defer file.close(io);
            errdefer std.Io.Dir.cwd().deleteFile(io, path) catch {};
            try file.writeStreamingAll(io, text);
        }
        ui.status = style.print(&ui.words, "{s} is in the folder {s}.", .{ style.fit(name, 70), style.fit(std.fs.path.basename(ui.exports.folder), 40) });
        return;
    }
    return error.PathAlreadyExists;
}
/// Writes the words with their times, or as they stand in the text. With the timeline in
/// front they are those of the whole song, and with Option those of the open clip.
pub fn saveWords(ui: *Ui, s: *const Session, form: words.timed.Form) !void {
    const io = ui.io orelse return error.NoFolder;
    if (ui.exports.folder.len == 0) return error.NoFolder;
    const alloc = s.engine.alloc;
    const tune = if (ui.exports.song.len > 0) ui.exports.song else "Untitled";
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const title = try std.fmt.allocPrint(a, "{s} - Lyrics", .{tune});
    if (form == .txt) {
        if (!s.lyrics.on()) return error.NoWords;
        return keep(ui, io, a, title, "txt", s.lyrics.text.items);
    }
    var all = try Sung.gather(alloc, s, &ui.work, s.time.front and !ui.twin);
    defer all.deinit();
    if (all.items.len == 0) return error.NoTimes;
    try keep(ui, io, a, title, form.extension(), try words.timed.write(a, all.items, tune, form));
}

/// Brings the notes of files into the song, one new track for each part. If there is
/// only one, it can go to a MIDI track that is there already.
pub fn open(ui: *Ui, s: *Session, paths: []const []const u8, to: Ui.Target) !void {
    const io = ui.io orelse return;
    const alloc = s.engine.alloc;
    for (paths) |path| {
        if (!isPaper(path)) continue;
        if (isWords(path)) {
            const text = std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .limited(words.Sheet.longest * 4)) catch |e| return if (e == error.OutOfMemory) e else error.UnreadableNotes;
            defer alloc.free(text);
            const lines = try words.timed.bare(alloc, text);
            defer alloc.free(lines);
            if (!std.unicode.utf8ValidateSlice(lines)) return error.NoText;
            try Ui.Verse.take(ui, s, lines);
            ui.status = style.print(&ui.words, "The words of {s} stand at the end of the text.", .{style.fit(std.fs.path.basename(path), 50)});
            continue;
        }
        const text = std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .limited(heaviest)) catch |e| return if (e == error.OutOfMemory) e else error.UnreadableNotes;
        defer alloc.free(text);
        var song = read(alloc, text) catch |e| return if (e == error.NoNotes) error.EmptyFile else e;
        defer song.deinit();
        try bring(ui, s, &song, to);
        // Its words are those of the song, unless that has some already.
        if (!s.lyrics.on()) if (try Sung.textOf(alloc, &song)) |lines| {
            defer alloc.free(lines);
            s.lyrics.set(alloc, std.mem.trimEnd(u8, lines, "\n")) catch {};
            s.lyrics.burst = 0;
        };
        const count = song.parts.items.len;
        const own = Timeline.tempoOf(s, 0);
        const its = if (song.speeds.items.len > 0) song.speeds.items[0].bpm else own;
        const name = style.fit(std.fs.path.basename(path), 50);
        ui.status = if (@abs(own - its) < 0.5)
            style.print(&ui.words, "{s}: {d} part{s} at {d:.0} BPM.", .{ name, count, if (count == 1) "" else "s", own })
        else
            style.print(&ui.words, "{s}: {d} part{s}. The file goes at {d:.0} BPM, and this song stays at {d:.0}.", .{ name, count, if (count == 1) "" else "s", its, own });
    }
}
/// The beginning tells what a file is, and not its name.
fn read(alloc: std.mem.Allocator, text: []const u8) !Song {
    const start = std.mem.trimStart(u8, text, "\xef\xbb\xbf \t\r\n");
    if (std.mem.startsWith(u8, start, "<") or std.mem.startsWith(u8, start, "PK")) return theory.xml.read(alloc, start);
    return theory.midi.read(alloc, text);
}
fn bring(ui: *Ui, s: *Session, song: *Song, to: Ui.Target) !void {
    const parts = song.parts.items;
    // Whether nothing was here before that the tempo and the chords belong to.
    const virgin = isBlank(s);
    var place: ?usize = null;
    var scene = if (s.time.front) 0 else s.open.scene;
    var tick: i64 = if (s.time.front) s.time.meters.at(@max(0, ui.timeline.range.from)).start else 0;
    switch (to) {
        .cell => |x| {
            place = x.strip;
            scene = x.scene;
        },
        .lane => |x| {
            place = x.strip;
            tick = x.tick;
        },
        .chain => |x| place = x.strip,
        else => {},
    }
    if (parts.len > 1) place = null;
    const added = if (place == null) parts.len else 0;
    if (s.strips.items.len + added > Session.max_strips) return error.TooManyTracks;
    // Validate the complete map before adding any tracks. Existing projects
    // keep their own timeline, just as they do for the tempo map.
    var meters = s.time.meters;
    const adopt = virgin and s.time.front and meters.len == 0 and (song.meter != null or song.signatures.items.len > 0);
    if (adopt) {
        if (song.meter) |m| for (theory.write.meters, 0..) |x, j| {
            if (std.meta.eql(m, x)) try meters.set(tick, @intCast(j));
        };
        // One that says nothing new needs no place, and one that this timeline cannot
        // hold is no reason to leave the notes out.
        for (song.signatures.items) |p| if (meters.at(tick + p.at).meter != p.meter) {
            meters.set(tick + p.at, p.meter) catch {};
        };
    }
    const bar = (song.meter orelse theory.write.Meter{}).bar();
    // A clip has room for so many bars and so many notes.
    var chunk: u32 = longest / bar * bar;
    while (chunk > bar and crowded(parts, chunk)) chunk = full(chunk / 2, bar);
    if (crowded(parts, chunk)) return error.TooManyInClip;
    const pieces = @max(1, std.math.divCeil(u32, song.end(), chunk) catch unreachable);
    // Every place is known before anything changes.
    if (!s.time.front) {
        if (to == .chain) if (place) |i| {
            scene = for (0..Session.scenes) |k| {
                const from = if (i == s.open.strip) s.open.scene else 0;
                if (s.strips.items[i].clips[(from + k) % Session.scenes] == null) break (from + k) % Session.scenes;
            } else return error.TooManyClips;
        };
        if (scene + pieces > Session.scenes) scene = Session.scenes -| pieces;
        if (pieces > Session.scenes) return error.TooLongForGrid;
        if (place) |i| for (s.strips.items[i].clips[scene..][0..pieces]) |c| {
            if (c != null) return error.NotesNeedRoom;
        };
    } else try Timeline.room(s, parts.len * pieces);
    var modules: [Song.most_parts]u32 = undefined;
    var made: usize = 0;
    errdefer for (modules[0..made]) |id| if (stripOf(s, id)) |i| s.removeStrip(i) catch {};
    var first: ?u32 = null;
    for (parts, 0..) |*p, k| {
        const i = place orelse blk: {
            const i = try s.addTrack(.midi);
            modules[made] = s.strips.items[i].module.id;
            made += 1;
            @import("starling.zig").pitched(try s.load(i, instrument(p), null));
            s.strips.items[i].name = .from(if (p.name.len > 0) p.name else if (song.title.len > 0) song.title else "Notes");
            break :blk i;
        };
        for (0..pieces) |n| {
            const from: u32 = @intCast(n * chunk);
            const slot = try s.blankSlot(i);
            var kept = false;
            defer if (!kept) s.discard(slot);
            const c = &slot.body.notes.clip;
            c.silent = 0;
            const last = p.end();
            // All parts of a song go round together.
            const rest = @min(chunk, @max(bar, song.end() -| from));
            const end = if (adopt) @min(chunk, meters.ceil(tick + from + @max(1, @min(chunk, song.end() -| from))) - tick - from) else full(rest, bar);
            c.steps = @intCast(@divFloor(end, Track.ticks_per_step));
            if (last <= from) if (s.time.front) continue;
            if (song.meter) |m| for (theory.write.meters, 0..) |x, j| if (std.meta.eql(x, m)) {
                c.meter = @intCast(j);
            };
            if (adopt) c.meter = meters.at(tick + from).meter;
            for (p.notes.items) |x| if (x.start >= from and x.start < from + chunk) {
                _ = c.add(.{ .start = x.start - from, .length = @min(x.length, @as(u32, @intCast(c.length())) - (x.start - from)), .lane = if (p.drums) Track.drum_lane else 0, .pitch = x.pitch, .velocity = @max(1, x.velocity), .touch = x.touch, .sign = x.sign, .sung = x.sung });
            };
            try draw(s.engine.alloc, c, p, from);
            if (s.time.front) {
                const id = try Timeline.add(s, i, tick + from, slot, null);
                if (first == null) first = id;
            } else {
                const spot = Session.Spot{ .strip = i, .scene = scene + n };
                s.strips.items[i].clips[spot.scene] = slot;
                kept = true;
                if (k == 0 and n == 0) first = s.strips.items[i].module.id;
            }
        }
    }
    // The first song that comes brings its tempo, its key and its chords along.
    if (virgin) {
        if (adopt) s.time.meters = meters;
        for (song.speeds.items, 0..) |x, n| {
            const bpm = std.math.clamp(x.bpm, Session.slowest, Session.fastest);
            if (n == 0) Timeline.setTempo(s, 0, bpm) else if (s.time.front) _ = Timeline.addTempo(s, tick + x.at, bpm) catch break;
        }
        if (song.key) |x| s.chords.key = x;
        if (song.chords.items.len > 0 and tick == 0) s.chords.take(full(@max(1, song.end()), Track.bar), song.chords.items);
        Timeline.tell(s);
    }
    s.balance();
    ui.master = false;
    ui.low = true;
    ui.tab = .clip;
    if (s.time.front) {
        if (first) |id| try Timeline.show(s, id);
        ui.focus = .timeline;
    } else {
        if (first) |id| s.show(.{ .strip = stripOf(s, id).?, .scene = scene });
        ui.focus = .clip;
    }
}
/// The next multiple of `by`.
fn full(x: u32, by: u32) u32 {
    return (x + by - 1) / by * by;
}
/// The track with this module.
fn stripOf(s: *const Session, id: u32) ?usize {
    for (s.strips.items, 0..) |*x, i| if (x.module.id == id) return i;
    return null;
}
fn isBlank(s: *const Session) bool {
    for (s.strips.items) |*x| {
        if (x.line.items.len > 0) return false;
        for (x.clips) |c| if (c) |y| if (y.body == .sound or y.body.notes.clip.count > 0 or y.body.notes.clip.sequencer) return false;
    }
    return true;
}
/// Whether some clip would get more notes than it has room for.
fn crowded(parts: []const Song.Part, chunk: u32) bool {
    for (parts) |*p| {
        var piece: u32 = 0;
        var n: usize = 0;
        for (p.notes.items) |x| {
            if (x.start / chunk != piece) {
                piece = x.start / chunk;
                n = 0;
            }
            n += 1;
            if (n > Clip.max_played) return true;
        }
    }
    return false;
}
/// Something that plays the part: drums, one voice, or many.
fn instrument(p: *const Song.Part) Session.Item {
    if (p.drums) return .{ .kind = .drums };
    var many = false;
    var until: u32 = 0;
    for (p.notes.items) |n| {
        many = many or n.start + 60 < until;
        until = @max(until, n.start + n.length);
    }
    return .{ .kind = if (many) .reef else .sh101 };
}
test "files are told apart by their names" {
    try std.testing.expect(isPaper("/a/Tune.MID") and isPaper("b.musicxml") and !isPaper("c.wav") and !isPaper("mid") and !isPaper(""));
}

test "mixed meter MIDI import adopts signatures only on an empty timeline" {
    const t = try @import("ui/tests.zig").Test.init();
    defer t.deinit();
    const s = t.s;
    s.remove(s.open);
    t.ui.visit(s, .timeline);
    var song = Song.init(std.testing.allocator);
    defer song.deinit();
    const a = song.arena.allocator();
    song.meter = theory.write.meters[1];
    try song.signatures.append(a, .{ .at = 2880, .meter = 5 });
    const part = try song.parts.addOne(a);
    part.* = .{};
    try part.notes.append(a, .{ .start = 3000, .length = 120, .pitch = 60, .velocity = 78 });
    try bring(t.ui, s, &song, .{ .chain = .{ .strip = 0 } });
    try std.testing.expectEqual(5, s.time.meters.at(2880).meter);
    try std.testing.expectEqual(6240, s.slot().?.clip.length());
    song.signatures.items[0].meter = 4;
    try bring(t.ui, s, &song, .fresh);
    try std.testing.expectEqual(5, s.time.meters.at(2880).meter);
}
test "wheels, pedals and aftertouch go into a MIDI file and come back" {
    const t = try @import("ui/tests.zig").Test.init();
    defer t.deinit();
    const s = t.s;
    const midi = @import("midi");
    const c = &s.slot().?.clip;
    c.sequencer = false;
    c.count = 0;
    c.curves = .{};
    try std.testing.expect(c.add(.{ .start = 0, .length = 1900, .pitch = 60, .velocity = 90, .lane = 0 }));
    const W = Curves.Wheel;
    const all = [_]W{ .of(0, midi.bend, null), .of(0, midi.modulation, null), .of(0, midi.pressure, null), .of(0, midi.pressure, 60), .of(0, midi.pedal, null), .of(0, 74, null) };
    for (all) |w| try std.testing.expect(c.curves.put(w, &.{ .{ .at = 0, .value = 0, .wheel = w }, .{ .at = 960, .value = Curves.full, .wheel = w }, .{ .at = 1440, .value = Curves.full / 4, .wheel = w } }));
    const was = c.curves;
    const long = c.length();
    var song = try collect(std.testing.allocator, s, &t.ui.work, false, .midi);
    defer song.deinit();
    const bytes = try theory.midi.write(std.testing.allocator, &song);
    defer std.testing.allocator.free(bytes);
    var back = try theory.midi.read(std.testing.allocator, bytes);
    defer back.deinit();
    try bring(t.ui, s, &back, .fresh);
    const d = &s.slot().?.clip;
    try std.testing.expect(d != c);
    for (all) |w| {
        errdefer std.debug.print("{any}\n", .{w});
        const x = was.of(w);
        const y = d.curves.of(w);
        try std.testing.expect(y.len > 0 and y.len < 40);
        var tick: u32 = 25;
        while (tick < @min(long, d.length()) - 25) : (tick += 50) {
            const p = Curves.at(x, @floatFromInt(tick));
            const q = Curves.at(y, @floatFromInt(tick));
            // The pedal is up or down, a few ticks sooner or later.
            if (w.steps()) {
                if (@abs(@as(i64, tick) - 960) > 30) try std.testing.expectEqual(p >= Curves.full / 2, q >= Curves.full / 2);
                continue;
            }
            try std.testing.expectApproxEqAbs(p, q, 250);
        }
    }
    // A song without them brings none.
    for (back.parts.items) |*p| p.moves.clearRetainingCapacity();
    try bring(t.ui, s, &back, .fresh);
    try std.testing.expectEqual(0, s.slot().?.clip.curves.count);
}

test "favorites export hand-drawn hits as played chords in MIDI and MusicXML, except MPE notes" {
    const t = try @import("ui/tests.zig").Test.init();
    defer t.deinit();
    const s = t.s;
    try s.newClip(.{ .strip = 0, .scene = 3 });
    const c = &s.slot().?.clip;
    c.sequencer = false;
    c.favorites = .{ .sequence = true, .lane = 1 };
    try std.testing.expect(c.favorites.pads[0].add(60, 100));
    try std.testing.expect(c.favorites.pads[0].add(67, 80));
    try std.testing.expect(c.add(.{ .lane = Track.drum_lane, .pitch = 36, .velocity = 64, .start = 120, .length = 240 }));
    try std.testing.expect(c.add(.{ .lane = Track.drum_lane, .pitch = 36, .velocity = 90, .start = 480, .length = 120, .expression = .{ .member = .{ .id = 1, .channel = 1 } } }));
    for ([_]Form{ .midi, .xml }) |form| {
        var song = try collect(std.testing.allocator, s, &t.ui.work, false, form);
        defer song.deinit();
        try std.testing.expectEqual(2, song.parts.items.len);
        const chord = song.parts.items[0];
        try std.testing.expect(!chord.drums);
        try std.testing.expectEqual(2, chord.notes.items.len);
        for (chord.notes.items, [_]u7{ 60, 67 }, [_]u7{ 50, 40 }) |note, pitch, velocity| {
            try std.testing.expectEqual(pitch, note.pitch);
            try std.testing.expectEqual(velocity, note.velocity);
            try std.testing.expectEqual(120, note.start);
            try std.testing.expectEqual(240, note.length);
        }
        const drum = song.parts.items[1];
        try std.testing.expect(drum.drums);
        try std.testing.expectEqual(1, drum.notes.items.len);
        try std.testing.expectEqual(36, drum.notes.items[0].pitch);
        try std.testing.expectEqual(480, drum.notes.items[0].start);
    }
    try std.testing.expectEqual(2, c.count);
    try std.testing.expectEqual(36, c.played[0].pitch);
}

test "row chord follow uses the same song origin in preview, MIDI and MusicXML" {
    const t = try @import("ui/tests.zig").Test.init();
    defer t.deinit();
    const s = t.s;
    const lister = &t.ui.work;
    try s.newClip(.{ .strip = 0, .scene = 3 });
    const c = &s.slot().?.clip;
    c.pattern = .{};
    c.settings = .{ .root = 0, .scale = 0, .mode = 1, .bass = 100, .swing = 0 };
    c.sequencer = true;
    c.silent = 0b1101;
    c.steps = 4;
    s.chords.key = .{ .tonic = 0, .scale = 0 };
    try std.testing.expect(s.chords.put(0, .{ .root = 0 }));
    try std.testing.expect(s.chords.put(1920, .{ .root = 7 }));
    s.setScene(3, .{ .follow_chords = true });
    // Only the origin changes between lookups. The cached notes must change too.
    try std.testing.expectEqual(36, lister.sequence(c, 0)[0].pitch);
    try std.testing.expectEqual(43, lister.sequenceAt(c, 0, 1920)[0].pitch);
    try std.testing.expectEqual(36, lister.sequence(c, 0)[0].pitch);
    s.setScene(3, .{ .key = .{ .tonic = 2, .scale = 0 }, .follow_chords = true });
    const id = try Timeline.add(s, 0, 1920, s.opened().?, null);
    try Timeline.show(s, id);
    try std.testing.expectEqual(1920, Ui.clip.songOrigin(s));
    for ([_]Form{ .midi, .xml }) |form| {
        for ([_]bool{ true, false }) |whole| {
            var song = try collect(std.testing.allocator, s, lister, whole, form);
            defer song.deinit();
            const first = song.parts.items[0].notes.items[0];
            try std.testing.expectEqual(45, first.pitch);
            if (!whole) {
                try std.testing.expectEqual(2, song.key.?.tonic);
                try std.testing.expectEqual(9, song.chords.items[0].chord.root);
            }
            try std.testing.expectEqual(@as(u32, if (whole) 1920 else 0), first.start);
        }
    }
}

test "tempo ramp export in MIDI and MusicXML tracks song time and prints only the endpoints" {
    const alloc = std.testing.allocator;
    const t = try @import("ui/tests.zig").Test.init();
    defer t.deinit();
    const s = t.s;
    try s.newClip(.{ .strip = 0, .scene = 3 });
    s.setLength(32);
    const clip = &s.slot().?.clip;
    try std.testing.expect(clip.add(.{ .start = 511, .length = 751, .pitch = 65, .lane = 0, .velocity = 100, .sung = .of("here", .line) }));
    try std.testing.expect(clip.add(.{ .start = 7200, .length = 240, .pitch = 63, .lane = 0, .velocity = 100 }));
    s.commit();
    _ = try Timeline.add(s, 0, 0, s.at(.{ .strip = 0, .scene = 3 }).?, null);
    Timeline.setTempo(s, 0, 60);
    Timeline.setRamp(s, try Timeline.addTempo(s, 1920, 180), true);
    Timeline.setRamp(s, try Timeline.addTempo(s, 4800, 90), true);
    _ = try Timeline.addTempo(s, 5400, 120);
    const c = s.engine.course();
    var lyrics = try Sung.gather(alloc, s, &t.ui.work, true);
    defer lyrics.deinit();
    try std.testing.expectEqual(1, lyrics.items.len);
    try std.testing.expectApproxEqAbs(c.seconds(0, 511), lyrics.items[0].from, 1e-10);
    try std.testing.expectApproxEqAbs(c.seconds(0, 1262), lyrics.items[0].to, 1e-10);

    for ([_]Form{ .midi, .xml }) |form| {
        var song = try collect(alloc, s, &t.ui.work, true, form);
        defer song.deinit();
        const file = if (form == .midi) try theory.midi.write(alloc, &song) else try theory.xml.write(alloc, &song, .{ .long = 7680 });
        defer alloc.free(file);
        if (form == .xml) {
            try std.testing.expectEqual(4, std.mem.count(u8, file, "<metronome>"));
            try std.testing.expectEqual(1, std.mem.count(u8, file, "<words>accel.</words>"));
            try std.testing.expectEqual(1, std.mem.count(u8, file, "<words>rit.</words>"));
        }
        var back = try read(alloc, file);
        defer back.deinit();
        const speeds = back.speeds.items;
        try std.testing.expect(speeds.len > 4 and speeds.len <= Tempo.most + 1);
        try std.testing.expectEqual(song.speeds.items.len, speeds.len);
        var elapsed: f64 = 0;
        for (speeds, 0..) |point, i| {
            try std.testing.expectEqual(song.speeds.items[i].at, point.at);
            const end = if (i + 1 == speeds.len) 7680 else speeds[i + 1].at;
            try std.testing.expect(end > point.at);
            const from: f64 = @floatFromInt(point.at);
            const duration = @as(f64, @floatFromInt(end - point.at)) / (point.bpm * Tempo.unit);
            try std.testing.expectApproxEqAbs(c.seconds(0, from + @as(f64, @floatFromInt(end - point.at)) / 2), elapsed + duration / 2, 0.00025);
            elapsed += duration;
            try std.testing.expectApproxEqAbs(c.seconds(0, @floatFromInt(end)), elapsed, 0.00001);
        }
    }
}

test "tempo ramp export always fits the timeline and keeps the authored changes" {
    const alloc = std.testing.allocator;
    var points: [Tempo.most]Tempo.Step = undefined;
    for (&points, 0..) |*p, i| p.* = .{ .at = @intCast((i + 1) * 64000), .bpm = if (i % 2 == 0) 240 else 40, .ramp = true };
    for ([_]usize{ 1, 9, 300, Tempo.most - 1, Tempo.most }) |n| {
        var song = Song.init(alloc);
        defer song.deinit();
        try speedsOf(&song, .{ .base = 40, .steps = points[0..n] });
        try std.testing.expect(song.speeds.items.len <= Tempo.most + 1);
        if (n > 1) try std.testing.expectEqual(Tempo.most + 1, song.speeds.items.len);
        var point: usize = 0;
        var last: u32 = 0;
        for (song.speeds.items[1..]) |speed| {
            try std.testing.expect(speed.at > last and speed.bpm >= 40 - 1e-7 and speed.bpm <= 240 + 1e-7);
            last = speed.at;
            if (speed.mark == .hidden) continue;
            try std.testing.expectEqual(points[point].at, speed.at);
            try std.testing.expectEqual(points[point].bpm, speed.bpm);
            point += 1;
        }
        try std.testing.expectEqual(n, point);
    }
}
