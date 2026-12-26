//! The lyrics: a text editor that listens. Below each word stand its syllables, strong
//! and weak, and beside each line how many there are and what it rhymes with. At the
//! right are words that rhyme or mean the same, and what is to be known about the line.
//! The words can go to the notes of the open clip, get a melody of their own, and leave
//! as a file with times or for the stage.
const std = @import("std");
const theory = @import("theory");
const words = @import("words");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Lyrics = @import("../lyrics.zig");
const Sung = @import("../sung.zig");
const papers = @import("../papers.zig");
const Track = @import("../../rack/track.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const Score = @import("score.zig");
const Script = @import("script.zig");
const Tools = @import("tools.zig");
const Area = style.Area;
const Sheet = words.Sheet;
const Note = Track.Clip.Played;
const Alloc = std.mem.Allocator;
const State = @This();

const most_found = 120;
const most_lines = 512;
const gutter = 62;
const form = Script.Form{ .letter = 13, .line = 26, .gutter = gutter, .foot = 0 };
/// How wide the part at the right is.
const side_w = 330;
const chip_h = 19;

const Word = struct {
    letters: [64]u8 = undefined,
    len: usize = 0,
    fn of(str: []const u8) Word {
        var w = Word{};
        const x = style.fit(str, 30);
        w.len = @min(x.len, w.letters.len);
        @memcpy(w.letters[0..w.len], x[0..w.len]);
        return w;
    }
    fn text(w: *const Word) []const u8 {
        return w.letters[0..w.len];
    }
};
const Panel = enum { rhymes, related, line };

/// What is on the screen. The song has the same text, see `sync`.
script: Script = .{ .most = Lyrics.longest, .form = form },
memory: Sheet.Memory = .{},
/// What was read out of the text, and out of which one.
sheet: ?Sheet = null,
seen: u64 = 0,
/// Letters that are typed in one go have this number.
run: u32 = 1,
panel: Panel = .rhymes,
/// Only words with so many syllables, or any for zero, and also those that nobody uses.
syllables: u8 = 0,
rare: bool = false,
/// The word that the lists stay with, wherever the cursor goes.
held: ?Word = null,
under: i32 = 0,
/// What was found last, and for what.
asked: u64 = 0,
rhymes: [most_found]words.rhyme.Found = undefined,
rhymed: usize = 0,
kin: [most_found]words.book.Kin = undefined,
related: usize = 0,
/// How the lines at the cursor would lie on the notes of the open clip.
laid: struct { seed: u64 = 0, notes: usize = 0, syllables: usize = 0, on: usize = 0, agree: f32 = 0 } = .{},
/// Each melody is another one.
seed: u32 = 0,
/// Without a pasteboard, a text that was copied is here.
board: std.ArrayList(u8) = .empty,
says: [220]u8 = undefined,

pub const Press = union(enum) {
    text,
    panel: Panel,
    hold,
    count: u8,
    rare,
    rhyme: usize,
    kin: usize,
    onto,
    from,
    melody: words.fit.Mode,
    swap,
    heading: enum { verse, chorus, bridge },
    save: words.timed.Form,
    stage,
};
pub const Grip = struct {};

pub fn deinit(t: *State, alloc: Alloc) void {
    t.script.deinit(alloc);
    if (t.sheet) |*x| x.deinit();
    t.memory.deinit();
    t.board.deinit(alloc);
}
/// Another song is open. What was typed has its numbers for good.
pub fn reset(t: *State, alloc: Alloc) void {
    t.script.deinit(alloc);
    t.held = null;
    t.under = 0;
    t.run += 1;
}
pub fn inSight(ui: *const Ui) bool {
    return ui.low and ui.tab == .lyrics;
}

// The text.
/// Takes over what was changed elsewhere: by Undo, by another version, or by a file.
fn sync(ui: *Ui, s: *const Session) void {
    const t = &ui.verse;
    if (std.mem.eql(u8, t.script.text.items, s.lyrics.text.items)) return;
    t.script.follow(s.engine.alloc, s.lyrics.text.items) catch |e| return ui.say(e);
    t.run +%= 1;
}
/// Tells the song what the text says now.
fn told(ui: *Ui, s: *Session) void {
    const t = &ui.verse;
    s.lyrics.set(s.engine.alloc, t.script.text.items) catch |e| return ui.say(e);
    s.lyrics.burst = t.run;
    if (parts(ui).text) |a| t.script.reveal(a);
}
/// All that is known about the text.
fn read(ui: *Ui, s: *const Session) ?*const Sheet {
    const t = &ui.verse;
    const now = std.hash.Wyhash.hash(1, t.script.text.items);
    if (t.sheet != null and t.seen == now) return &t.sheet.?;
    const new = Sheet.read(s.engine.alloc, &t.memory, t.script.text.items) catch return null;
    if (t.sheet) |*x| x.deinit();
    t.sheet = new;
    t.seen = now;
    return &t.sheet.?;
}
/// The same for whoever shows the words somewhere else.
pub fn known(ui: *Ui, s: *const Session) ?*const Sheet {
    sync(ui, s);
    return read(ui, s);
}
/// Puts something in the place of what is marked, as one change.
fn insert(ui: *Ui, s: *Session, what: []const u8) void {
    const t = &ui.verse;
    t.run +%= 1;
    if (t.script.insert(s.engine.alloc, what, .other)) |done| {
        if (done) told(ui, s);
    } else |e| ui.say(e);
}

/// A key while the text has them.
pub fn letter(ui: *Ui, s: *Session, ch: u16, mods: Ui.Mods) void {
    const t = &ui.verse;
    if (!inSight(ui)) {
        ui.typing = .none;
        return;
    }
    if (ch == 0x1b) {
        ui.typing = .none;
        return;
    }
    sync(ui, s);
    if (ch == '\t') return press(ui, s, .hold, 0, 0, false);
    const was = t.script.last;
    const a = parts(ui).text;
    const done = t.script.key(s.engine.alloc, ch, mods, if (a) |x| t.script.page(x) else 10) catch |e| return ui.say(e);
    if (done == .changed) {
        if (t.script.last == .other or t.script.last != was) t.run +%= 1;
        told(ui, s);
    } else if (a) |x| t.script.reveal(x);
    t.under = 0;
}
/// What the menus mean while the text has the keys. Undo is about the song, for the text
/// is a part of it.
pub fn edits(ui: *Ui, s: *Session, what: Ui.Command) bool {
    const t = &ui.verse;
    const alloc = s.engine.alloc;
    sync(ui, s);
    switch (what) {
        .cut, .copy => {
            const some = t.script.marked();
            if (some.len == 0) return true;
            if (ui.board) |b| b.put(some) else {
                t.board.clearRetainingCapacity();
                t.board.appendSlice(alloc, some) catch |e| ui.say(e);
            }
            if (what == .cut) insert(ui, s, "");
        },
        .paste => {
            const from = if (ui.board) |b| b.get(alloc) else null;
            defer if (from) |x| alloc.free(x);
            const some = from orelse t.board.items;
            if (some.len > 0) insert(ui, s, some);
        },
        .all => t.script.all(),
        .delete => insert(ui, s, ""),
        else => return false,
    }
    ui.mark(s);
    return true;
}

// What is meant.
/// The lines that somebody has marked, or those of the part that the cursor is in. A
/// heading without lines means those that it repeats.
fn chosen(ui: *const Ui, sh: *const Sheet, room: *[most_lines]u32) []const u32 {
    const t = &ui.verse;
    const from = @min(t.script.at, t.script.other);
    const to = @max(t.script.at, t.script.other);
    var n: usize = 0;
    const some = from < to;
    const x = sh.meant(&sh.sections[sh.lines[sh.lineAt(t.script.at)].section]);
    const ends = if (some) [2]usize{ sh.lineAt(from), sh.lineAt(to) + 1 } else [2]usize{ x.lines[0], x.lines[1] };
    for (sh.lines[ends[0]..ends[1]], ends[0]..) |*l, i| {
        if (l.what != .sung or l.count() == 0 or n == room.len) continue;
        if (some and (l.text.to <= from or l.text.from >= to)) continue;
        room[n] = @intCast(i);
        n += 1;
    }
    return room[0..n];
}
fn unitsOf(alloc: Alloc, sh: *const Sheet, lines: []const u32) ![]words.fit.Unit {
    var list: std.ArrayList(words.fit.Unit) = .empty;
    errdefer list.deinit(alloc);
    for (lines) |i| {
        const l = &sh.lines[i];
        for (sh.syllables[l.syllables[0]..l.syllables[1]], l.syllables[0]..) |*y, k| try list.append(alloc, .{ .weight = y.weight, .last_of_line = k + 1 == l.syllables[1], .last_of_word = !y.more });
    }
    return list.toOwnedSlice(alloc);
}
/// What is written on the notes, in the same order.
fn sungOf(sh: *const Sheet, lines: []const u32, index: usize) theory.Syllable {
    var i = index;
    for (lines) |k| {
        const l = &sh.lines[k];
        if (i >= l.count()) {
            i -= l.count();
            continue;
        }
        const y = &sh.syllables[l.syllables[0] + i];
        return .of(y.text.of(sh.text), if (i + 1 == l.count()) .line else if (y.more) .more else .word);
    }
    return .{};
}
fn meterOf(c: *const Track.Clip) words.fit.Meter {
    const m = theory.write.meters[c.meter];
    return .{ .bar = m.bar(), .beat = m.pulse() };
}
/// The notes that words can lie on, by their numbers: those of the open lane, and only
/// the highest one of a chord. If some of them are marked, only those.
fn melody(s: *const Session, room: *[Track.Clip.max_played]u32) []const u32 {
    const c = &(s.slot() orelse return room[0..0]).clip;
    if (s.lane() == Track.drum_lane) return room[0..0];
    var marked: usize = 0;
    for (c.notes()) |m| marked += @intFromBool(m.marked and m.lane == s.lane());
    var n: usize = 0;
    for (c.notes(), 0..) |m, i| if (m.lane == s.lane() and m.start < c.length() and (marked < 2 or m.marked)) {
        room[n] = @intCast(i);
        n += 1;
    };
    std.mem.sort(u32, room[0..n], c, struct {
        fn before(k: *const Track.Clip, a: u32, b: u32) bool {
            const x = &k.played[a];
            const y = &k.played[b];
            return if (x.start != y.start) x.start < y.start else x.pitch > y.pitch;
        }
    }.before);
    var kept: usize = 0;
    for (room[0..n]) |i| if (kept == 0 or c.played[room[kept - 1]].start != c.played[i].start) {
        room[kept] = i;
        kept += 1;
    };
    return room[0..kept];
}
fn plainNotes(alloc: Alloc, c: *const Track.Clip, list: []const u32) ![]words.fit.Note {
    const out = try alloc.alloc(words.fit.Note, list.len);
    for (out, list) |*x, i| {
        const m = &c.played[i];
        x.* = .{ .start = m.start, .length = m.length, .pitch = m.pitch, .velocity = m.velocity };
    }
    return out;
}
/// Lays the chosen lines on the notes of the open clip.
fn onto(ui: *Ui, s: *Session) !void {
    const t = &ui.verse;
    const sh = read(ui, s) orelse return error.OutOfMemory;
    var room: [most_lines]u32 = undefined;
    const lines = chosen(ui, sh, &room);
    if (lines.len == 0) return nothing(ui);
    if (s.slot() == null) {
        ui.status = "Open a MIDI clip with a melody first. MELODY writes one for these words.";
        return;
    }
    const c = &s.slot().?.clip;
    if (s.lane() == Track.drum_lane) {
        ui.status = "This lane plays drums. Choose another one for the words, in the clip view.";
        return;
    }
    var list: [Track.Clip.max_played]u32 = undefined;
    const notes = melody(s, &list);
    if (notes.len == 0) {
        ui.status = if (c.sequencer) "The notes of this clip come from the sequencer. TO NOTES writes them down, and then they can have words." else "This clip has no notes yet. MELODY writes some for these words.";
        return;
    }
    const alloc = s.engine.alloc;
    const units = try unitsOf(alloc, sh, lines);
    defer alloc.free(units);
    const bare = try plainNotes(alloc, c, notes);
    defer alloc.free(bare);
    const on = try alloc.alloc(u32, units.len);
    defer alloc.free(on);
    const n = try words.fit.lay(alloc, units, bare, meterOf(c), on);
    const first = c.played[notes[0]].start;
    const last = c.played[notes[notes.len - 1]].start;
    for (c.played[0..c.count]) |*m| if (m.lane == s.lane() and m.start >= first and m.start <= last) {
        m.sung = .{};
    };
    for (on[0..n], 0..) |k, i| c.played[notes[k]].sung = sungOf(sh, lines, i);
    s.commit();
    const rest = units.len - n;
    ui.status = if (rest > 0)
        style.print(&t.says, "{d} syllable{s} found no note: there are {d} of them and {d} notes. Add notes, or mark fewer lines.", .{ rest, plural(rest), units.len, notes.len })
    else
        style.print(&t.says, "{d} syllables on {d} notes. SCORE shows them, and W changes one there.", .{ units.len, notes.len });
}
fn plural(n: usize) []const u8 {
    return if (n == 1) "" else "s";
}
fn nothing(ui: *Ui) void {
    ui.status = "There are no words here. Put the cursor into a part of the song, or mark some lines.";
}
/// Writes a rhythm and a melody for the chosen lines, in the key and on the chords of
/// the song. Only what was written like that before is lost.
fn compose(ui: *Ui, s: *Session, mode: words.fit.Mode) !void {
    const t = &ui.verse;
    const sh = read(ui, s) orelse return error.OutOfMemory;
    var room: [most_lines]u32 = undefined;
    const lines = chosen(ui, sh, &room);
    if (lines.len == 0) return nothing(ui);
    if (s.slot() == null) {
        if (s.time.front or s.strip().sort() != .midi or s.at(s.open) != null) {
            ui.status = "Open a MIDI clip first, or an empty place of a MIDI track in the grid.";
            return;
        }
        try s.blankClip(s.open);
        s.show(s.open);
    }
    const c = &s.slot().?.clip;
    if (s.lane() == Track.drum_lane) {
        ui.status = "This lane plays drums. Choose another one for the melody, in the clip view.";
        return;
    }
    for (c.notes()) |m| if (m.lane == s.lane() and !m.sung.on()) {
        ui.status = "This clip has notes of its own. TO CLIP lays the words on them, and an empty place gets a new melody.";
        return;
    };
    const alloc = s.engine.alloc;
    const units = try unitsOf(alloc, sh, lines);
    defer alloc.free(units);
    var counts: [most_lines]u32 = undefined;
    for (lines, counts[0..lines.len]) |i, *n| n.* = @intCast(sh.lines[i].count());
    var out: std.ArrayList(words.fit.Note) = .empty;
    defer out.deinit(alloc);
    t.seed +%= 1;
    const long = try words.fit.compose(alloc, units, counts[0..lines.len], .{ .meter = meterOf(c), .mode = mode, .key = Score.keyOf(s), .chords = if (s.chords.on()) &s.chords else null, .at = Score.placeOf(s), .seed = t.seed }, &out);
    var kept: usize = 0;
    var alone = !c.sequencer;
    for (c.notes()) |m| if (m.lane != s.lane()) {
        c.played[kept] = m;
        kept += 1;
        alone = false;
    };
    c.count = kept;
    // One that has nothing else becomes as long as its words.
    if (!s.time.front and alone) c.steps = @intCast(std.math.clamp((long + Track.ticks_per_step - 1) / Track.ticks_per_step, 1, Track.Clip.max_steps));
    var n: usize = 0;
    for (out.items, 0..) |x, i| {
        if (x.start >= c.length()) break;
        if (!c.add(.{ .start = x.start, .length = @min(x.length, @as(u32, @intCast(c.length())) - x.start), .lane = @intCast(s.lane()), .pitch = x.pitch, .velocity = x.velocity, .sung = sungOf(sh, lines, i) })) break;
        n += 1;
    }
    s.commit();
    const bar = theory.write.meters[c.meter].bar();
    ui.status = if (n < out.items.len)
        style.print(&t.says, "Only {d} of {d} syllables have room in this clip. Mark fewer lines, or make it longer.", .{ n, out.items.len })
    else
        style.print(&t.says, "{d} syllables in {d} bars of {s}. Once more writes another one.", .{ n, (long + bar - 1) / bar, if (mode == .sing) "melody" else "rhythm" });
}
/// The words that are on the notes of the open clip become lines of the text.
fn fromClip(ui: *Ui, s: *Session) !void {
    const alloc = s.engine.alloc;
    var all = try Sung.gather(alloc, s, &ui.work, false);
    defer all.deinit();
    if (all.items.len == 0) {
        ui.status = "The notes of this clip have no words. TO CLIP brings some there, and W types them in the score.";
        return;
    }
    const lines = try Sung.text(alloc, all.items);
    defer alloc.free(lines);
    try add(ui, s, lines);
    ui.status = style.print(&ui.verse.says, "{d} syllables from the clip stand at the end of the text.", .{all.items.len});
}
/// Lines come behind all others.
fn add(ui: *Ui, s: *Session, lines: []const u8) !void {
    const t = &ui.verse;
    sync(ui, s);
    const end = t.script.text.items.len;
    t.script.at = end;
    t.script.other = end;
    const body = std.mem.trimEnd(u8, lines, " \r\n");
    const old = std.mem.trimEnd(u8, t.script.text.items, " \r\n").len;
    const gap: usize = if (old == 0) 0 else 2 -| std.mem.countScalar(u8, t.script.text.items[old..], '\n');
    const both = try std.fmt.allocPrint(s.engine.alloc, "{s}{s}", .{ "\n\n"[0..gap], body });
    defer s.engine.alloc.free(both);
    insert(ui, s, both);
}
/// Words that came with a file.
pub fn take(ui: *Ui, s: *Session, lines: []const u8) !void {
    try add(ui, s, lines);
    ui.low = true;
    ui.tab = .lyrics;
}
/// The next one of the lines that could stand here takes the place of the one that does.
fn swap(ui: *Ui, s: *Session) void {
    const t = &ui.verse;
    const sh = read(ui, s) orelse return;
    const i = sh.lineAt(t.script.at);
    const ends = sh.choices(i);
    if (ends[1] - ends[0] < 2 or sh.lines[ends[0]].what != .sung) {
        ui.status = "A line below this one that begins with ~ could stand in its place. SWAP takes the next one of them.";
        return;
    }
    const alloc = s.engine.alloc;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(alloc);
    const bare = struct {
        fn f(x: *const Sheet, k: usize) []const u8 {
            const str = std.mem.trim(u8, x.lines[k].text.of(x.text), " \t\r");
            return if (x.lines[k].what == .other) std.mem.trimStart(u8, str[1..], " \t") else str;
        }
    }.f;
    for (0..ends[1] - ends[0]) |k| {
        const from = ends[0] + (k + 1) % (ends[1] - ends[0]);
        out.print(alloc, "{s}{s}{s}", .{ if (k == 0) "" else "\n~ ", bare(sh, from), "" }) catch |e| return ui.say(e);
    }
    const from = sh.lines[ends[0]].text.from;
    t.script.other = from;
    t.script.at = sh.lines[ends[1] - 1].text.to;
    insert(ui, s, out.items);
    t.script.at = from;
    t.script.other = from;
}
/// A heading with the next number, on a line of its own.
fn heading(ui: *Ui, s: *Session, comptime name: []const u8, numbers: bool) void {
    const t = &ui.verse;
    const sh = read(ui, s) orelse return;
    var n: usize = 1;
    for (sh.sections[1..]) |*x| if (std.ascii.startsWithIgnoreCase(std.mem.trim(u8, x.name.of(sh.text), " "), name)) {
        n += 1;
    };
    const text = t.script.text.items;
    t.script.at = sh.lines[sh.lineAt(t.script.at)].text.to;
    t.script.other = t.script.at;
    const empty = std.mem.trim(u8, text[sh.lines[sh.lineAt(t.script.at)].text.from..t.script.at], " ").len == 0;
    var buf: [48]u8 = undefined;
    var number: [12]u8 = undefined;
    insert(ui, s, style.print(&buf, "{s}[" ++ name ++ "{s}]\n", .{ if (empty) "" else "\n\n", if (numbers) style.print(&number, " {d}", .{n}) else "" }));
    ui.typing = .verse;
}

// The word that the lists are about.
const Asked = struct { word: Word, at: ?usize = null };
fn about(ui: *Ui, sh: *const Sheet) ?Asked {
    const t = &ui.verse;
    if (t.held) |w| return .{ .word = w };
    if (sh.wordAt(t.script.at)) |i| return .{ .word = .of(sh.words[i].text.of(sh.text)), .at = i };
    // On an empty line, the end of the line before it is what the next one has to rhyme
    // with.
    var k = sh.lineAt(t.script.at);
    while (k > 0) {
        k -= 1;
        if (sh.lines[k].what == .heading) break;
        if (sh.lines[k].what == .sung) if (sh.last(&sh.lines[k])) |w| return .{ .word = .of(w.text.of(sh.text)) };
    }
    return null;
}
/// Asks the dictionary again if it was about another word.
fn ask(t: *State, word: []const u8) words.say.Said {
    const said = words.say.say(word);
    var h = std.hash.Wyhash.init(7);
    h.update(word);
    h.update(&.{ t.syllables, @intFromBool(t.rare) });
    const now = h.final();
    if (now == t.asked) return said;
    t.asked = now;
    t.under = 0;
    t.rhymed = words.rhyme.search(said.first().list(), said.index, .{ .syllables = t.syllables, .rare = t.rare }, &t.rhymes).len;
    t.related = if (said.index) |i| words.book.kin(i, &t.kin).len else 0;
    return said;
}
/// Writes a word of a list: a rhyme goes to the cursor, and one that means the same takes
/// the place of the word that it was found for.
fn choose(ui: *Ui, s: *Session, index: u32, instead: bool) void {
    const t = &ui.verse;
    const sh = read(ui, s) orelse return;
    const e = words.book.get(index);
    var buf: [words.book.longest + 4]u8 = undefined;
    const own = style.print(&buf, "{s}", .{e.word()});
    const some = t.script.at != t.script.other;
    if (instead and !some) if (about(ui, sh)) |x| if (x.at) |i| {
        const old = sh.words[i].text;
        if (std.ascii.isUpper(sh.text[old.from]) and own.len > 0) buf[0] = std.ascii.toUpper(buf[0]);
        t.script.other = old.from;
        t.script.at = old.to;
        insert(ui, s, own);
        ui.typing = .verse;
        return;
    };
    const text = t.script.text.items;
    const from = @min(t.script.at, t.script.other);
    const to = @max(t.script.at, t.script.other);
    var room: [words.book.longest + 8]u8 = undefined;
    const open = from > 0 and !std.ascii.isWhitespace(text[from - 1]) and std.mem.findScalar(u8, "\"(-", text[from - 1]) == null;
    const close = to < text.len and (std.ascii.isAlphanumeric(text[to]) or text[to] >= 0x80);
    insert(ui, s, style.print(&room, "{s}{s}{s}", .{ if (open) " " else "", own, if (close) " " else "" }));
    ui.typing = .verse;
}

pub fn press(ui: *Ui, s: *Session, what: Press, x: i32, y: i32, twice: bool) void {
    const t = &ui.verse;
    ui.focus = .lyrics;
    sync(ui, s);
    switch (what) {
        .text => {
            const a = parts(ui).text orelse return;
            t.script.press(a, x, y, ui.fine, twice);
            ui.typing = .verse;
            if (!twice) ui.drag = .{ .verse = .{} };
            t.under = 0;
        },
        .panel => |p| {
            t.panel = p;
            t.under = 0;
        },
        .hold => t.held = if (t.held != null) null else if (read(ui, s)) |sh| (if (about(ui, sh)) |w| w.word else null) else null,
        .count => |n| t.syllables = if (t.syllables == n) 0 else n,
        .rare => t.rare = !t.rare,
        .rhyme => |i| if (i < t.rhymed) choose(ui, s, t.rhymes[i].index, false),
        .kin => |i| if (i < t.related) choose(ui, s, t.kin[i].index, true),
        .onto => ui.say(onto(ui, s)),
        .from => ui.say(fromClip(ui, s)),
        .melody => |m| ui.say(compose(ui, s, m)),
        .swap => swap(ui, s),
        .heading => |h| switch (h) {
            .verse => heading(ui, s, "Verse", true),
            .chorus => heading(ui, s, "Chorus", false),
            .bridge => heading(ui, s, "Bridge", false),
        },
        .save => |f| {
            if (ui.exports.folder.len == 0) ui.wants = .exports;
            ui.say(papers.saveWords(ui, s, f));
        },
        .stage => ui.stage.open(ui, s),
    }
    switch (what) {
        // The text has kept its keys, wherever else the mouse went.
        .panel, .hold, .count, .rare => ui.typing = .verse,
        else => {},
    }
}
pub fn move(ui: *Ui, x: i32, y: i32) void {
    if (parts(ui).text) |a| ui.verse.script.drag(a, x, y);
}
pub fn wheel(ui: *Ui, x: i32, dx: i32, dy: i32) void {
    const p = parts(ui);
    if (p.text) |a| if (x < a.x + a.w) return ui.verse.script.scroll(a, dx, dy);
    ui.verse.under += dy;
}
/// The keys while nothing is typed. Return and the arrows go back into the text.
pub fn key(ui: *Ui, s: *Session, ch: u16, mods: Ui.Mods) bool {
    if (!inSight(ui)) return false;
    switch (ch) {
        '\r', 3 => ui.typing = .verse,
        0xf700, 0xf701, 0xf702, 0xf703, 0xf729, 0xf72b, 0xf72c, 0xf72d => {
            ui.typing = .verse;
            letter(ui, s, ch, mods);
        },
        else => return false,
    }
    return true;
}

// The picture.
fn equip(b: *Tools) void {
    b.add(.{ .group = .clip, .least = 70, .label = "+ VERSE", .action = .{ .verse = .{ .heading = .verse } } });
    b.add(.{ .group = .clip, .least = 78, .label = "+ CHORUS", .action = .{ .verse = .{ .heading = .chorus } } });
    b.add(.{ .group = .clip, .least = 78, .label = "+ BRIDGE", .action = .{ .verse = .{ .heading = .bridge } } });
    b.add(.{ .group = .clip, .least = 60, .label = "SWAP ~", .action = .{ .verse = .swap }, .apart = true });
    b.add(.{ .group = .tools, .least = 74, .label = "TO CLIP", .color = style.teal, .action = .{ .verse = .onto } });
    b.add(.{ .group = .tools, .least = 74, .label = "MELODY", .color = style.teal, .action = .{ .verse = .{ .melody = .sing } } });
    b.add(.{ .group = .tools, .least = 64, .label = "SPEAK", .color = style.teal, .action = .{ .verse = .{ .melody = .speak } } });
    b.add(.{ .group = .tools, .least = 88, .label = "FROM CLIP", .action = .{ .verse = .from } });
    for ([_]words.timed.Form{ .lrc, .srt, .vtt, .txt }, [_][]const u8{ "LRC", "SRT", "VTT", "TXT" }) |f, label| b.add(.{ .group = .tools, .least = 40, .label = label, .action = .{ .verse = .{ .save = f } }, .apart = f == .lrc });
    b.add(.{ .group = .length, .least = 84, .label = "▶ STAGE", .color = style.cv, .action = .{ .verse = .stage } });
}
/// The text, and what is beside it. A low window has no text.
fn parts(ui: *const Ui) struct { text: ?Area, side: Area } {
    const d = ui.areas().detail;
    var b = Tools{};
    equip(&b);
    const y = d.y + 32 + b.rows(d.w - 32) * Tools.row_h;
    const h = d.y + d.h - y - 6;
    const w = d.w - 32 - side_w - 12;
    return .{ .text = if (h < 40) null else .{ .x = d.x + 16, .y = y, .w = w, .h = h }, .side = .{ .x = d.x + 16 + w + 12, .y = y, .w = side_w, .h = @max(0, h) } };
}
/// Lines that rhyme have the same color.
fn rhymeColor(group: u8) u32 {
    const hues = [_]u32{ style.teal, 0xff9a3c, 0xa77cff, style.audio, 0xff8fd8, 0x8fdc5a, style.cv, 0xff8364 };
    return hues[(group -% 1) % hues.len];
}
fn kindColor(k: Sheet.Kind) u32 {
    return switch (k) {
        .verse => style.audio,
        .chorus, .hook => style.lanes[1],
        .bridge => style.lanes[2],
        .intro, .outro => style.teal,
        .drop => style.red,
        .other => style.dim,
    };
}
pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const d = ui.areas().detail;
    g.rect(d.x, d.y, d.w, d.h, style.back);
    sync(ui, s);
    var b = Tools{};
    equip(&b);
    b.place(d.x + 16, d.y + 32, d.w - 32);
    b.draw(ui);
    const p = parts(ui);
    const sh = read(ui, s) orelse return;
    const a = p.text orelse return;
    drawText(ui, sh, a);
    drawSide(ui, s, sh, p.side);
}
fn letters(str: []const u8) usize {
    var n: usize = 0;
    for (str) |c| n += @intFromBool(c & 0xc0 != 0x80);
    return n;
}
fn drawText(ui: *Ui, sh: *const Sheet, a: Area) void {
    const g = &ui.screen;
    const t = &ui.verse;
    const z = &t.script;
    const f = Script.inside(form, a);
    // The window may have become larger or smaller.
    z.scroll(a, 0, 0);
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    ui.within(a);
    defer ui.whole();
    ui.hit(a.x, a.y, a.w, a.h, .{ .verse = .text });
    const from = @min(z.at, z.other);
    const to = @max(z.at, z.other);
    const writes = ui.typing == .verse;
    const now = sh.lineAt(z.at);
    var buf: [64]u8 = undefined;
    if (sh.text.len == 0) {
        const lines = [_][]const u8{ "The words of the song go here. Click and write, or paste them.", "[Verse 1] in brackets begins a part. ~ before a line is another way to say the", "one above it, and # is a note to yourself." };
        for (lines, 0..) |x, i| g.text(.body, f.x + 8, f.y + 4 + @as(i32, @intCast(i)) * 20, style.off, style.fit(x, style.body(f.w - 16)));
    }
    var row: usize = @intCast(@divTrunc(z.top, form.line));
    while (row < sh.lines.len) : (row += 1) {
        const l = &sh.lines[row];
        const y = f.y - z.top + @as(i32, @intCast(row)) * form.line;
        if (y >= a.y + a.h) break;
        const raw = l.text.of(sh.text);
        const section = &sh.sections[l.section];
        const hue = kindColor(section.kind);
        if (l.what == .heading) g.tint(a.x, y, a.w, form.line - 3, hue, 36) else if (row == now and writes) g.tint(a.x, y, a.w, form.line, style.bright, 10);
        g.rect(a.x, y, 3, form.line, if (section.name.from == section.name.to and l.section == 0) style.edge else hue);
        // How many syllables, and what it rhymes with.
        if ((l.what == .sung or l.what == .other) and l.count() > 0) {
            const count = style.print(&buf, "{d}", .{l.count()});
            g.text(.small, a.x + gutter - 12 - Screen.measure(.small, count, 0), y + 4, if (l.what == .sung) style.dim else style.off, count);
            if (l.rhyme > 0) g.text(.body, a.x + 12, y + 3, rhymeColor(l.rhyme), &.{'A' + (l.rhyme - 1) % 26});
        }
        ui.within(f.cut(a) orelse continue);
        defer ui.within(a);
        const left = f.x - z.left;
        if (from < to and to > l.text.from and from <= l.text.to) {
            const x0 = z.wide(letters(sh.text[l.text.from..@max(from, l.text.from)]));
            const x1 = if (to > l.text.to) z.wide(letters(raw) + 1) else z.wide(letters(sh.text[l.text.from..to]));
            g.rect(left + x0, y, x1 - x0, form.line, 0x2f4160);
        }
        const ink: u32 = switch (l.what) {
            .sung => style.bright,
            .other => style.dim,
            .remark => style.off,
            .heading => hue,
            .empty => style.dim,
        };
        if (l.words[0] == l.words[1]) g.text(.body, left, y + 2, ink, raw);
        if (l.what == .heading) {
            var more: [96]u8 = undefined;
            const its = if (section.again != null) "the same lines again" else if (section.foot) |x| style.print(&more, "{s} {s}, {s}", .{ x.foot.adjective(), words.meter.lengths[@min(x.feet, words.meter.lengths.len - 1)], x.foot.tune() }) else "";
            g.text(.small, left + z.wide(letters(raw) + 2), y + 4, style.dim, its);
            continue;
        }
        // Word by word, for some have a color of their own, and what is between them.
        var behind = l.text.from;
        for (sh.words[l.words[0]..l.words[1]], l.words[0]..) |*w, i| {
            const x0 = left + z.wide(letters(sh.text[l.text.from..w.text.from]));
            const str = w.text.of(sh.text);
            const wide = z.wide(letters(str));
            const color = if (l.what != .sung) ink else if (i + 1 == l.words[1] and l.rhyme > 0) rhymeColor(l.rhyme) else if (w.inner > 0) Screen.mix(style.bright, rhymeColor(w.inner +% 3), 1, 2) else ink;
            const between = sh.text[@min(behind, w.text.from)..w.text.from];
            g.text(.body, left + z.wide(letters(sh.text[l.text.from..@min(behind, w.text.from)])), y + 2, ink, between);
            g.text(.body, x0, y + 2, color, str);
            behind = w.text.to;
            // Nobody has told how this one is said.
            if (!w.said.known) {
                var k: i32 = 0;
                while (k < wide * 2) : (k += 6) g.fine(x0 * 2 + k, (y + 16) * 2, 3, 1, style.cv);
            }
        }
        if (l.words[0] < l.words[1]) g.text(.body, left + z.wide(letters(sh.text[l.text.from..behind])), y + 2, ink, sh.text[behind..l.text.to]);
        for (sh.syllables[l.syllables[0]..l.syllables[1]]) |*q| {
            const x0 = z.wide(letters(sh.text[l.text.from..q.letters.from]));
            const mid = (left + x0) * 2 + z.wide(letters(q.letters.of(sh.text)));
            const color: u32 = if (l.what == .sung) style.teal else style.dim;
            switch (q.stress) {
                .first => g.fine(mid - 5, (y + 18) * 2, 10, 5, color),
                .second, .unknown => g.fine(mid - 4, (y + 18) * 2 + 1, 8, 3, Screen.mix(style.deep, color, 2, 3)),
                .none => g.fine(mid - 2, (y + 18) * 2 + 1, 4, 3, style.dim),
            }
        }
    }
    if (writes or ui.focus == .lyrics) {
        const x = f.x - z.left + z.wide(z.columnOf(z.at));
        const y = f.y - z.top + @as(i32, @intCast(z.rowOf(z.at))) * form.line;
        if (x >= f.x - 1) g.rect(x, y + 1, if (writes) 2 else 1, 17, if (writes) style.cv else style.off);
    }
    const tall = @as(i32, @intCast(z.rows() + 1)) * form.line;
    if (tall > f.h) g.rect(a.x + a.w - 4, f.y + @divTrunc(z.top * f.h, tall), 3, @max(12, @divTrunc(f.h * f.h, tall)), style.edge);
}
fn drawSide(ui: *Ui, s: *const Session, sh: *const Sheet, a: Area) void {
    const g = &ui.screen;
    const t = &ui.verse;
    for ([_][]const u8{ "RHYMES", "RELATED", "LINE" }, std.enums.values(Panel), 0..) |label, p, i| {
        const w = @divTrunc(a.w - 8, 3);
        ui.small(a.x + @as(i32, @intCast(i)) * (w + 4), a.y, w, 18, label, style.dim, t.panel == p, .{ .verse = .{ .panel = p } });
    }
    const rest = Area{ .x = a.x, .y = a.y + 24, .w = a.w, .h = a.h - 24 };
    if (rest.h < 20) return;
    ui.within(rest);
    defer ui.whole();
    if (t.panel == .line) return drawFacts(ui, s, sh, rest);
    const x = about(ui, sh) orelse {
        g.text(.small, a.x, rest.y + 4, style.off, "Write a word, and what suits it comes here.");
        return;
    };
    const word = x.word.text();
    const said = t.ask(word);
    var buf: [96]u8 = undefined;
    g.text(.value, a.x, rest.y, style.bright, style.fit(word, 16));
    const way = said.first();
    const n = way.syllables();
    const at = a.x + Screen.measure(.value, style.fit(word, 16), 0) + 10;
    g.text(.small, at, rest.y + 3, if (said.known) style.dim else style.cv, style.fit(style.print(&buf, "{d} syllable{s}{s}", .{ n, plural(n), if (said.known) "" else ", a guess" }), style.small(a.x + a.w - 56 - at)));
    ui.small(a.x + a.w - 50, rest.y, 50, 17, "HOLD", style.cv, t.held != null, .{ .verse = .hold });
    const list = Area{ .x = a.x, .y = rest.y + 46, .w = a.w, .h = rest.h - 46 };
    if (t.panel == .rhymes) {
        for (1..5) |k| ui.small(a.x + @as(i32, @intCast(k - 1)) * 28, rest.y + 23, 25, 17, &.{'0' + @as(u8, @intCast(k))}, style.dim, t.syllables == k, .{ .verse = .{ .count = @intCast(k) } });
        g.text(.small, a.x + 116, rest.y + 25, style.off, "SYLLABLES");
        ui.small(a.x + a.w - 90, rest.y + 23, 90, 17, "RARE WORDS", style.dim, t.rare, .{ .verse = .rare });
    }
    const top = if (t.panel == .rhymes) list else Area{ .x = a.x, .y = rest.y + 23, .w = a.w, .h = rest.h - 23 };
    if (top.h < chip_h) return;
    ui.within(top);
    var flow = Flow{ .ui = ui, .a = top, .x = top.x, .y = top.y - t.under };
    if (t.panel == .rhymes) {
        if (t.rhymed == 0) g.text(.small, top.x, top.y + 2, style.off, "Nothing in the dictionary rhymes with this.");
        for (t.rhymes[0..t.rhymed], 0..) |*r, i| {
            const e = words.book.get(r.index);
            flow.chip(e.word(), switch (r.kind) {
                .same, .perfect => style.teal,
                .near => style.lanes[1],
                else => style.dim,
            }, .{ .verse = .{ .rhyme = i } });
        }
    } else {
        if (t.related == 0) g.text(.small, top.x, top.y + 2, style.off, if (said.index == null) "The dictionary does not have this word." else "The dictionary has nothing like it.");
        for ([_]words.book.Tie{ .same, .opposite, .wider, .close }, [_][]const u8{ "MEANS THE SAME", "THE OPPOSITE", "MORE GENERAL", "NEAR IT" }, [_]u32{ style.teal, style.red, style.audio, style.dim }) |tie, label, color| {
            var first = true;
            for (t.kin[0..t.related], 0..) |*k, i| if (k.tie == tie) {
                if (first) flow.title(label);
                first = false;
                const e = words.book.get(k.index);
                flow.chip(e.word(), color, .{ .verse = .{ .kin = i } });
            };
        }
    }
    // It cannot go further than its end.
    const tall = flow.y + t.under + chip_h + 4 - top.y;
    t.under = std.math.clamp(t.under, 0, @max(0, tall - top.h));
}
/// Words side by side, as many as go into a row.
const Flow = struct {
    ui: *Ui,
    a: Area,
    x: i32,
    y: i32,
    fn chip(f: *Flow, str: []const u8, color: u32, action: Ui.Action) void {
        const w = @min(f.a.w, Screen.measure(.small, str, 0) + 12);
        if (f.x > f.a.x and f.x + w > f.a.x + f.a.w) {
            f.x = f.a.x;
            f.y += chip_h + 3;
        }
        defer f.x += w + 4;
        if (f.y + chip_h < f.a.y or f.y > f.a.y + f.a.h) return;
        const g = &f.ui.screen;
        g.rect(f.x, f.y, w, chip_h, Screen.mix(style.panel, color, 1, 9));
        g.frame(f.x, f.y, w, chip_h, Screen.mix(style.panel, color, 2, 5));
        g.text(.small, f.x + 6, f.y + 3, if (color == style.dim) style.bright else color, style.fit(str, style.small(w - 10)));
        f.ui.hit(f.x, f.y, w, chip_h, action);
    }
    fn title(f: *Flow, label: []const u8) void {
        if (f.x > f.a.x) f.y += chip_h + 5;
        f.x = f.a.x;
        f.ui.screen.text(.small, f.x, f.y, style.off, label);
        f.y += 16;
    }
};
/// What is to be known about the line of the cursor, its part, and the open clip.
fn drawFacts(ui: *Ui, s: *const Session, sh: *const Sheet, a: Area) void {
    const g = &ui.screen;
    const t = &ui.verse;
    var y = a.y;
    var buf: [160]u8 = undefined;
    const row = struct {
        fn f(g_: *Screen, at: Area, y_: *i32, name: []const u8, value: []const u8, color: u32) void {
            g_.text(.small, at.x, y_.*, style.off, name);
            g_.text(.small, at.x + 72, y_.*, color, style.fit(value, style.small(at.w - 74)));
            y_.* += 17;
        }
    }.f;
    const i = sh.lineAt(t.script.at);
    const l = &sh.lines[i];
    const section = sh.meant(&sh.sections[l.section]);
    if (l.what == .sung or l.what == .other) if (l.count() > 0) {
        var strong: usize = 0;
        for (sh.syllables[l.syllables[0]..l.syllables[1]]) |*q| strong += @intFromBool(q.weight >= 0.5);
        const many = l.words[1] - l.words[0];
        row(g, a, &y, "LINE", style.print(&buf, "{d} syllables, {d} strong, {d} word{s}", .{ l.count(), strong, many, plural(many) }), style.bright);
        // The line that it rhymes with has the same melody most of the time.
        const twin: ?usize = if (l.rhyme == 0 or l.what != .sung) null else for (section.lines[0]..section.lines[1]) |k| {
            if (k != i and sh.lines[k].rhyme == l.rhyme) break k;
        } else null;
        if (twin) |k| {
            const other = &sh.lines[k];
            const far = @as(i64, @intCast(l.count())) - @as(i64, @intCast(other.count()));
            const last = sh.last(other).?.text.of(sh.text);
            row(g, a, &y, "RHYME", if (far == 0) style.print(&buf, "with {s}, and as long", .{last}) else style.print(&buf, "with {s}, {d} {s}", .{ last, @abs(far), if (far > 0) "longer" else "shorter" }), if (@abs(far) > 2) style.cv else rhymeColor(l.rhyme));
        } else row(g, a, &y, "RHYME", "with no line of its part", style.dim);
        const how = sh.sound(l);
        row(g, a, &y, "SOUND", if (how.starts + @as(u32, how.vowels) == 0) "no two words begin or ring alike" else style.print(&buf, "{d} % begin alike, {d} % ring alike", .{ how.starts, how.vowels }), if (how.starts >= 40 or how.vowels >= 40) style.teal else style.dim);
    };
    var lines: usize = 0;
    var least: usize = 999;
    var most: usize = 0;
    for (sh.lines[section.lines[0]..section.lines[1]]) |*x| if (x.what == .sung and x.count() > 0) {
        lines += 1;
        least = @min(least, x.count());
        most = @max(most, x.count());
    };
    if (lines == 0) {
        g.text(.small, a.x, y, style.off, "There are no words in this part yet.");
        return;
    }
    row(g, a, &y, "PART", style.print(&buf, "{d} line{s} of {d} to {d} syllables", .{ lines, plural(lines), least, most }), style.bright);
    if (section.foot) |x| row(g, a, &y, "METER", style.print(&buf, "{s} {s}: {s}", .{ x.foot.adjective(), words.meter.lengths[@min(x.feet, words.meter.lengths.len - 1)], x.foot.tune() }), style.audio) else row(g, a, &y, "METER", "free", style.dim);
    // How it would lie on the open clip.
    var room: [most_lines]u32 = undefined;
    const list = chosen(ui, sh, &room);
    const c = if (s.slot()) |n| &n.clip else null;
    trying(ui, s, sh, list);
    const q = &t.laid;
    if (c != null and q.notes > 0 and q.syllables > 0) {
        row(g, a, &y, "ON CLIP", style.print(&buf, "{d} syllables for {d} notes", .{ q.syllables, q.notes }), if (q.on < q.syllables) style.red else style.bright);
        if (q.on == q.syllables) row(g, a, &y, "ACCENTS", style.print(&buf, "{d} % fall where the melody is strong", .{@as(u32, @intFromFloat(@round(q.agree * 100)))}), if (q.agree > 0.75) style.teal else if (q.agree < 0.6) style.cv else style.bright);
        const long = @as(f64, @floatFromInt(c.?.length())) / theory.write.beat * 60 / @max(20, s.engine.speed());
        row(g, a, &y, "PACE", style.print(&buf, "{d:.1} syllables a second", .{@as(f64, @floatFromInt(q.syllables)) / long}), style.dim);
    } else row(g, a, &y, "ON CLIP", "no melody is open", style.dim);
}
/// Lays the lines on the notes without writing it down, if either has changed.
fn trying(ui: *Ui, s: *const Session, sh: *const Sheet, lines: []const u32) void {
    const q = &ui.verse.laid;
    var room: [Track.Clip.max_played]u32 = undefined;
    const notes = melody(s, &room);
    var h = std.hash.Wyhash.init(ui.verse.seen);
    h.update(std.mem.sliceAsBytes(lines));
    if (s.slot()) |n| for (notes) |i| {
        const m = &n.clip.played[i];
        for ([_]u32{ m.start, m.length, m.pitch, m.velocity, n.clip.meter }) |v| h.update(std.mem.asBytes(&v));
    };
    const now = h.final();
    if (q.seed == now) return;
    q.* = .{ .seed = now, .notes = notes.len };
    for (lines) |i| q.syllables += sh.lines[i].count();
    if (notes.len == 0 or lines.len == 0) return;
    const c = &s.slot().?.clip;
    var arena = std.heap.ArenaAllocator.init(s.engine.alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const units = unitsOf(a, sh, lines) catch return;
    const bare = plainNotes(a, c, notes) catch return;
    const on = a.alloc(u32, units.len) catch return;
    q.on = words.fit.lay(a, units, bare, meterOf(c), on) catch return;
    q.agree = words.fit.agreement(units, bare, on[0..q.on], meterOf(c));
}
/// What the line at the bottom says.
pub fn hint(ui: *const Ui) []const u8 {
    if (ui.typing != .verse) return "Click into the text, or press Return, to write. Space plays. TO CLIP lays the part at the cursor, or the marked lines, on the notes.";
    return switch (ui.verse.panel) {
        .rhymes => "Green rhymes, orange nearly does, and grey shares the vowel. A click writes a word. Tab holds on to this one, Esc ends writing.",
        .related => "A click takes the word in the place of yours. Tab holds on to this one, Esc ends writing.",
        .line => "A | within a word cuts its syllables by hand, as in fi|re. ~ is another way to say the line above. Esc ends writing.",
    };
}

// Words on notes, typed in the score or in the piano roll.
/// The note whose syllable is typed. False if there is none at or after the cursor.
pub fn sing(ui: *Ui, s: *Session) void {
    const c = &(s.slot() orelse return).clip;
    if (s.lane() == Track.drum_lane) {
        ui.status = "Drums have no words. Choose another lane.";
        return;
    }
    const m = for (c.notes()) |m| {
        if (m.marked and m.lane == s.lane()) break m.start;
    } else ui.roll.at;
    const i = beside(s, m, 0) orelse beside(s, m, 1) orelse beside(s, c.length(), -1) orelse {
        ui.status = "Words need notes. Write some first.";
        return;
    };
    aim(ui, s, i);
}
/// The highest note that begins at this tick, or at the next or the last place where one
/// does.
fn beside(s: *const Session, tick: i64, by: i32) ?usize {
    const c = &(s.slot() orelse return null).clip;
    var best: ?usize = null;
    for (c.notes(), 0..) |m, i| {
        if (m.lane != s.lane() or m.start >= c.length()) continue;
        if (switch (by) {
            0 => m.start != tick,
            1 => m.start <= tick,
            else => m.start >= tick,
        }) continue;
        const b = best orelse {
            best = i;
            continue;
        };
        const old = c.played[b];
        if (if (m.start == old.start) m.pitch > old.pitch else (m.start < old.start) == (by > 0)) best = i;
    }
    return best;
}
fn aim(ui: *Ui, s: *Session, i: usize) void {
    const c = &s.slot().?.clip;
    for (c.played[0..c.count]) |*m| m.marked = false;
    c.played[i].marked = true;
    ui.roll.at = c.played[i].start;
    ui.roll.whole = false;
    ui.typing = .sung;
    ui.text = .from(c.played[i].sung.text());
}
/// The note that gets what is typed.
pub fn aimed(s: *const Session) ?usize {
    const i = aimed_in(&(s.slot() orelse return null).clip) orelse return null;
    return if (s.slot().?.clip.played[i].lane == s.lane()) i else null;
}
/// It is the only one that is marked.
pub fn aimed_in(c: *const Track.Clip) ?usize {
    return for (c.notes(), 0..) |m, i| {
        if (m.marked) break i;
    } else null;
}
/// Writes what was typed onto its note.
pub fn typed(ui: *Ui, s: *Session, after: ?theory.Syllable.After) void {
    const i = aimed(s) orelse return;
    const m = &s.slot().?.clip.played[i];
    const str = std.mem.trim(u8, ui.text.text(), " ");
    const new = theory.Syllable.of(str, after orelse m.sung.after);
    if (std.meta.eql(new, m.sung)) return;
    m.sung = new;
    s.commit();
}
/// A key while a syllable is typed. False for those that belong to any text.
pub fn syllable(ui: *Ui, s: *Session, ch: u16) bool {
    const i = aimed(s) orelse {
        ui.typing = .none;
        return true;
    };
    const at = s.slot().?.clip.played[i].start;
    const by: i32 = switch (ch) {
        ' ', '-', '\r', 3, '\t', 0xf703 => 1,
        0xf702, 0x19 => -1,
        0x7f => if (ui.text.len == 0) @as(i32, -1) else return false,
        else => return false,
    };
    typed(ui, s, switch (ch) {
        ' ' => .word,
        '-' => .more,
        '\r', 3 => .line,
        else => null,
    });
    if (beside(s, at, by)) |k| aim(ui, s, k) else if (by > 0) {
        ui.typing = .none;
        ui.status = "That was the last note.";
    } else ui.text = .from(s.slot().?.clip.played[i].sung.text());
    if (ui.focus == .score) Score.show(ui, s);
    return true;
}
