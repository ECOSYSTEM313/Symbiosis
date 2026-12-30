//! Six decks and a shared collection. The UI owns preparation and asynchronous
//! jobs. Audio modules own playback, so leaving this view never interrupts a set.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Midi = @import("../midi.zig");
const Label = @import("../../rack/label.zig");
const Library = @import("../../DJ/library.zig");
const Rekordbox = @import("../../DJ/rekordbox_import.zig");
const Decks = @import("../decks.zig");
const Op = Decks.Op;
const Target = Decks.Target;
const Tape = Decks.Tape;
const style = @import("style.zig");
const Area = style.Area;
const DJ = @This();
const Paint = @import("dj_draw.zig");
const Pins = @import("../../rack/pins.zig");
pub const draw = Paint.draw;
pub fn aim(ui: *Ui, s: *const Session, cargo: Ui.Cargo, x: i32, y: i32) ?Ui.Goal {
    if (cargo != .effect) return null;
    const n = Paint.numberAt(ui, x, y) orelse return null;
    const i = Decks.index(s, n) orelse return null;
    return .{ .to = .{ .chain = .{ .strip = i } }, .at = Paint.rowAt(ui, n) };
}
pub const Press = union(enum) {
    deck: Target,
    wave: u3,
    focus: u3,
    count: u3,
    fx: u3,
    patch: u3,
    add: u3,
    zoom: u3,
    song: u64,
    search,
    clear,
    tags,
    rate,
    save,
    relink,
    remove,
    analyze,
    order: Library.Order,
    crate: u3,
    pin,
    rule,
    /// The playlist before or behind the one that is looked at.
    list_back,
    list_on,
    list_all,
    beats: Tool,
};
/// The beats of the deck that has the focus: seen and moved on its waveform, found anew
/// by its drums, all of them or those behind the playhead, all equally long, counted
/// twice or half as often, or a little earlier or later.
pub const Tool = enum { show, find, onward, straight, half, twice, earlier, later };
/// Somebody holds a beat on the waveform, and how all of them were before that.
pub const Held = struct { number: u3, beat: f64, frame: f64, x: i32, moved: bool = false, bpm: f64, anchor: f64, pins: ?*Pins };
pub const Grip = struct { key: Target, x: i32, y: i32, area: Area, start: f32 = 0, scratch: bool = false, song: u64 = 0 };
const Known = struct {
    frames: ?*const anyopaque = null,
    count: usize = 0,
    signature: u64 = 0,
    /// The song that it was before RELINK gave that another file. Until somebody has
    /// looked into the new one, nothing else tells that they belong together.
    kept: u64 = 0,
    fn of(k: *const Known, snd: *const Tape.Sound) bool {
        return k.frames == @as(*const anyopaque, snd.frames.ptr) and k.count == snd.frames.len;
    }
};
const Pending = struct { id: u64 = 0, module: u32 = 0 };
path: []const u8 = "",
library: Library = .{},
initialized: bool = false,
pending: [6]Pending = @splat(.{}),
selected: u64 = 0,
focus: u3 = 0,
pair: u3 = 0,
shown: u3 = 2,
query: Label = .{},
crate: ?u3 = null,
order: Library.Order = .added,
zoom: [6]bool = @splat(false),
span: [6]f64 = @splat(4),
/// The waveforms show their beats, to be moved.
beats: bool = false,
held: ?Held = null,
top: i32 = 0,
visible: i32 = 1,

relink: u64 = 0,
remove: u64 = 0,
words: [120]u8 = undefined,
/// The song whose tags are being typed.
tagged: u64 = 0,
due: ?u64 = null,

views: [6]Paint.Overview = @splat(.{}),
/// What `owns` has found out about the sounds of the decks.
known: [6]Known = @splat(.{}),

pub fn init(ui: *Ui, s: *Session) bool {
    const j = &ui.dj;
    if (j.initialized) return true;
    j.library.alloc = s.engine.alloc;
    if (ui.io) |io| if (j.path.len > 0) {
        j.library.load(io, j.path) catch |e| if (e != error.FileNotFound) {
            ui.status = "Cannot read DJ Library.json. The original file is protected.";
            return false;
        };
    };
    j.initialized = true;
    scan(ui);
    retry(ui);
    return true;
}
fn scan(ui: *Ui) void {
    if (ui.io == null) return;
    ui.say(ui.dj.library.sources(ui.preferences.paths(.dj)));
}
/// Songs that could not be read get another try, also those from other folders. Only
/// when Symbiosis starts or somebody asks for it, for each failure says so.
pub fn retry(ui: *Ui) void {
    if (ui.dj.initialized and ui.io != null and ui.dj.path.len > 0) ui.say(ui.dj.library.resumeAnalysis());
}
/// Preferences can add music before the DJ view has ever been opened.
/// The first init already schedules the saved roots after loading metadata.
pub fn rescan(ui: *Ui, s: *Session) void {
    if (!ui.dj.initialized) {
        if (ui.preferences.paths(.dj).len != 0) _ = init(ui, s);
        return;
    }
    scan(ui);
}
pub fn enter(ui: *Ui, s: *Session) void {
    const j = &ui.dj;
    ui.low = false;
    ui.side = false;
    ui.focus = .track;
    if (s.time.front) Ui.Timeline.leave(ui, s);
    _ = init(ui, s);
    ui.say(s.engine.rememberMix());
    refresh(j, s);
}
fn refresh(j: *DJ, s: *const Session) void {
    for (s.strips.items) |x| if (x.module.state == .tape) {
        if (x.module.state.tape.deck_number) |n| j.shown = @max(j.shown, (n / 2 + 1) * 2);
    };
}
pub fn reset(j: *DJ, s: *const Session) void {
    j.relink = 0;
    j.remove = 0;
    for (0..6) |i| j.library.cancel(i);
    j.pending = @splat(.{});
    j.shown = 2;
    j.focus = 0;
    j.beats = false;
    letBeat(j);
    j.pair = 0;
    j.views = @splat(.{});
    j.known = @splat(.{});
    refresh(j, s);
}
pub fn leave(ui: *Ui) void {
    if (ui.typing == .dj_search or ui.typing == .dj_tags) ui.typing = .none;
    ui.dj.remove = 0;
    ui.dj.relink = 0;
}
pub fn save(ui: *Ui) void {
    const j = &ui.dj;
    const io = ui.io orelse return;
    if (!j.initialized or j.path.len == 0 or !j.library.dirty) return;
    j.library.save(io, j.path) catch {
        ui.status = "Could not save the DJ library. Check its folder and disk space, then press SAVE.";
        return;
    };
}
fn later() u64 {
    return Midi.now() + @as(u64, @intFromFloat(60 * Midi.second()));
}
pub fn tick(ui: *Ui, s: *Session) bool {
    const j = &ui.dj;
    if (!j.initialized) return false;
    if (ui.view == .dj and s.engine.dj.load(.monotonic) == null) ui.say(s.engine.rememberMix());
    const l = &j.library;
    var changed = false;
    const busy = l.busy();
    if (l.poll()) |r| {
        if (r.deck == Library.written and r.trouble != null) {
            ui.status = "DJ library autosave failed. Check disk space. It tries again in a minute.";
            j.due = later();
            return true;
        }
        changed = true;
        defer if (r.sound) |y| y.release();
        if (r.deck < 6 and j.pending[r.deck].id == r.id) {
            const wanted = j.pending[r.deck];
            j.pending[r.deck] = .{};
            if (r.trouble == null) load(ui, s, @intCast(r.deck), wanted, r.sound.?) catch |e| ui.say(e);
        }
        if (r.trouble) |e| ui.status = switch (e) {
            error.SongTooLong => "This song exceeds the 12 minute audio limit.",
            error.SourceTooShort => "The new file ends before a saved cue or beat anchor. Use RELINK to choose the full recording.",
            error.LibraryFull => "The DJ library is full. Check the selected music folders.",
            else => if (r.id == 0) "A DJ folder could not be read. Check the drive and permissions, then rescan in FOLDERS." else "DJ could not open a source. Check its format or use RELINK.",
        };
    }
    if (l.take()) |took| {
        changed = true;
        ui.status = if (took.trouble != null) "Could not read the Rekordbox stick. Check that it is still there." else std.fmt.bufPrint(&j.words, "Took {d} tracks and {d} playlists from the stick.", .{ took.tracks, took.lists }) catch "Took the stick.";
    }
    if (l.dirty and ui.drag == .none and ui.io != null and j.path.len > 0) {
        if (j.due == null) j.due = Midi.now() + @as(u64, @intFromFloat(@as(f64, if (busy) 20 else 1.5) * Midi.second()));
        if (Midi.now() >= j.due.?) {
            j.due = null;
            l.autosave(ui.io.?, j.path) catch {
                ui.status = "Could not start DJ library autosave. It tries again in a minute.";
                j.due = later();
            };
        }
    } else if (!l.dirty) j.due = null;
    if (busy and ui.preferences.current == .dj) return true;
    if (ui.view == .dj) {
        if (busy or changed) return true;
        for (0..j.shown) |n| if (Decks.get(s, @intCast(n))) |t| {
            const state = t.deck.status();
            if (state.playing or state.queued or state.touching) return true;
        };
    }
    return changed;
}
fn load(ui: *Ui, s: *Session, n: u3, wanted: Pending, source: *Tape.Sound) !void {
    const j = &ui.dj;
    const song = j.library.get(wanted.id) orelse return;
    const i = Decks.index(s, n) orelse return;
    if (s.strips.items[i].module.id != wanted.module) return;
    const t = Decks.get(s, n).?;
    const d = &t.deck;
    if (d.status().playing or d.status().queued) return error.DeckMoving;
    var a = d.settings;
    a.bpm = if (song.bpm > 0) song.bpm else 120;
    a.anchor = song.anchor;
    a.speed = 1;
    try d.load(s.engine.alloc, source);
    d.set(a);
    d.pin(s.engine.alloc, song.pins orelse &.{}) catch {};
    if (t.offline) |m| m.release();
    t.offline = null;
    t.song = song.id;
    t.pads = song.cues;
    j.views[n] = .{};
    j.known[n] = .{};
    if (song.bpm == 0) ui.status = "Grid unknown. Drag BPM and set ONE at a downbeat." else ui.status = "Loaded. Press PLAY or use a hot cue.";
    ui.mark(s);
}
fn request(ui: *Ui, s: *Session, n: u3, id: u64) !void {
    const j = &ui.dj;
    if (j.library.get(id) == null) return error.NoRecord;
    const t = try Decks.ensure(s, n);
    if (t.deck.status().playing or t.deck.status().queued) return error.DeckMoving;
    const module = s.strips.items[Decks.index(s, n).?].module.id;
    try j.library.start(id, n);
    j.pending[n] = .{ .id = id, .module = module };
    j.focus = n;
    j.shown = @max(j.shown, (n / 2 + 1) * 2);
    ui.status = "Decoding and checking the beat grid…";
}
pub fn songs(j: *DJ) []const u64 {
    return j.library.filter(j.query.text(), if (j.crate) |n| @as(u8, 1) << n else 0, j.order) catch &.{};
}
pub fn browse(ui: *Ui, by: i32) void {
    const j = &ui.dj;
    const all = j.songs();
    if (all.len == 0) {
        j.selected = 0;
        return;
    }
    const i = std.mem.findScalar(u64, all, j.selected);
    const next = std.math.clamp(if (i) |k| @as(i32, @intCast(k)) + by else 0, 0, @as(i32, @intCast(all.len)) - 1);
    j.selected = all[@intCast(next)];
    j.top = std.math.clamp(j.top, next - j.visible + 1, next);
}
pub fn import(ui: *Ui, s: *Session, x: i32, y: i32, paths: []const []const u8) void {
    if (!init(ui, s)) return;
    const j = &ui.dj;
    const l = &j.library;
    const target = Paint.numberAt(ui, x, y);
    for (paths, 0..) |path, i| {
        if (ui.io) |io| if (Rekordbox.rootOf(io, path)) |root| {
            if (l.rekordbox(io, root)) |_| {
                ui.status = "Reading the Rekordbox stick. You can go on playing.";
            } else |e| ui.say(e);
            continue;
        };
        if (!@import("../sound.zig").isSound(path)) {
            if (ui.io != null) ui.say(l.folderIn(path, if (j.crate) |c| @as(u8, 1) << c else 0));
            continue;
        }
        if (j.relink != 0) {
            const id = j.relink;
            j.relink = 0;
            if (l.paths.get(path)) |other| if (other != id) {
                // Removing a row underneath a playing deck would disconnect
                // its hot cues and grid from future library updates.
                for (j.pending, 0..) |pending, n| {
                    const deck = Decks.get(s, @intCast(n));
                    if (pending.id == other or (deck != null and deck.?.song == other and j.owns(deck.?, l.get(other).?))) {
                        ui.status = "Eject the replacement song from its deck before using RELINK.";
                        return;
                    }
                }
            };
            var decks: [6]bool = @splat(false);
            for (&decks, 0..) |*mine, n| if (Decks.get(s, @intCast(n))) |deck| {
                mine.* = deck.song == id and j.owns(deck, l.get(id) orelse break);
            };
            l.relink(id, path) catch |e| {
                switch (e) {
                    error.PreparedRecord => ui.status = "Both entries kept. To discard the other song's edits, REMOVE it first.",
                    error.DuplicateRecord => ui.status = "Path already in use. RELINK needs matching, analyzed recordings.",
                    else => ui.say(e),
                }
                return;
            };
            for (decks, &j.known, 0..) |mine, *k, n| {
                // A deck that had an earlier recording of it has another song by now.
                if (mine) j.heard(n, Decks.get(s, @intCast(n)).?.deck.sound.?).kept = id else if (k.kept == id) k.kept = 0;
            }
            j.cancel(id);
            l.start(id, Library.analyze) catch |e| return ui.say(e);
            ui.status = "Library path updated. LOAD refreshes a paused deck.";
            return;
        }
        const id = l.add(path) catch |e| return ui.say(e);
        if (i == 0) j.selected = id;
        if (j.crate) |c| {
            l.get(id).?.crates |= @as(u8, 1) << c;
            l.changed();
        }
        if (i == 0 and target != null) ui.say(request(ui, s, target.?, id)) else ui.say(l.start(id, Library.analyze));
    }
}
fn cancel(j: *DJ, id: u64) void {
    for (&j.pending, 0..) |*p, i| if (p.id == id) {
        j.library.cancel(i);
        p.* = .{};
    };
}
/// Whether a deck has the very recording of this song. A project that has collected
/// its sounds plays a copy of it, so what is in it counts as well.
pub fn owns(j: *DJ, t: *const Tape, song: *const Library.Song) bool {
    const snd = t.deck.sound orelse return false;
    if (std.mem.eql(u8, song.path, snd.path)) return true;
    const n = t.deck_number orelse return false;
    if (song.signature == 0) {
        const k = &j.known[n];
        return k.kept == song.id and k.of(snd);
    }
    return j.heard(n, snd).signature == song.signature;
}
fn heard(j: *DJ, n: usize, snd: *const Tape.Sound) *Known {
    const k = &j.known[n];
    if (!k.of(snd)) k.* = .{ .frames = snd.frames.ptr, .count = snd.frames.len, .signature = Library.signatureOf(snd) };
    return k;
}
fn store(j: *DJ, s: *Session, t: *Tape, pad: ?u3) void {
    const snd = t.deck.sound orelse return;
    const song = j.library.get(t.song) orelse return;
    // IDs are local to a collection. Opening somebody else's project must
    // never write to a different recording with the same local number.
    if (!j.owns(t, song)) return;
    // One that nobody has looked at yet does not know how long it is.
    if (song.seconds == 0) song.seconds = snd.time();
    if (pad) |i| {
        song.imported = false;
        song.cues[i] = if (t.pads[i]) |at| @min(at, song.seconds) else null;
        for (s.strips.items) |x| if (x.module.state == .tape) {
            const other = x.module.state.tape;
            if (other.song == song.id and j.owns(other, song)) other.pads[i] = song.cues[i];
        };
    } else {
        song.anchor = @min(t.deck.settings.anchor, song.seconds);
        song.bpm = t.deck.settings.bpm;
        song.manual = true;
        song.imported = false;
        song.pin(j.library.alloc, Pins.listOf(t.deck.pins)) catch {};
    }
    j.library.changed();
}
pub fn letGo(s: *Session, k: Target) void {
    const t = Decks.get(s, k.number) orelse return;
    switch (k.op) {
        .roll => t.deck.send(.{ .roll = 0 }),
        .touch => t.deck.send(.{ .touch = false }),
        else => {},
    }
}
pub fn perform(ui: *Ui, s: *Session, k: Target, clear: bool) void {
    if (k.op == .load and !init(ui, s)) return;
    act(ui, s, k, clear) catch |e| ui.say(e);
}
fn releasePair(j: *DJ, s: *Session) void {
    for (0..2) |i| {
        const n = j.pair * 2 + @as(u3, @intCast(i));
        letGo(s, .{ .number = n, .op = .touch });
        letGo(s, .{ .number = n, .op = .roll });
    }
}
fn visibleSong(j: *DJ) bool {
    return j.selected != 0 and std.mem.findScalar(u64, j.songs(), j.selected) != null;
}
fn act(ui: *Ui, s: *Session, k: Target, clear: bool) !void {
    const j = &ui.dj;
    const n = k.number;
    const op = k.op;
    if (n >= 6) return;
    if (op == .stop_all) return Decks.stop(s);
    if (op == .pair) {
        j.releasePair(s);
        j.pair = (j.pair + 1) % 3;
        j.focus = 2 * j.pair;
        j.shown = @max(j.shown, j.focus + 2);
        return;
    }
    if (op == .load) {
        if (!j.visibleSong()) return error.NoRecord;
        return request(ui, s, n, j.selected);
    }
    if (op == .print) {
        const spot = try Decks.printMix(s);
        s.show(spot);
        ui.status = "Printed eight complete beats of the master to a new Grid track. Launch it to listen.";
        ui.mark(s);
        return;
    }
    if (op == .keep or op == .arrange) {
        const range = try Decks.arrange(s, n, op == .keep);
        ui.timeline.range = range;
        ui.status = if (s.engine.playing.load(.monotonic)) "Saved to Timeline. Stop the decks, then use BACK to hear the new clips." else "Added editable source clips to Timeline. Stop live decks before playing the arrangement.";
        ui.mark(s);
        return;
    }
    if (op == .slice) {
        const spot = try Decks.grid(s, n);
        s.show(spot);
        ui.status = "Saved in the first empty Grid slot on this deck. The source stays intact.";
        ui.mark(s);
        return;
    }
    const t = Decks.get(s, n) orelse return error.EmptyDeck;
    const d = &t.deck;
    var a = d.settings;
    const state = d.status();
    switch (op) {
        .sync => {
            a.sync = !a.sync;
            if (!a.sync) a.phase = false;
        },
        .phase => {
            a.phase = !a.phase;
            if (a.phase) a.sync = true;
        },
        .quantize => a.quantize = !a.quantize,
        .slip => a.slip = !a.slip,
        .lock => a.lock = !a.lock,
        .cue => {
            a.cue = !a.cue;
            if (a.cue and s.engine.room.pairs[0].load(.monotonic) == 255) ui.status = "Assign Cue 1 to a separate output in Audio to hear pre-fader sound.";
        },
        .side => a.side = switch (a.side) {
            .left => .thru,
            .thru => .right,
            .right => .left,
        },
        .eject => {
            if (state.playing or state.queued) return error.DeckMoving;
            try d.load(s.engine.alloc, null);
            if (t.offline) |y| y.release();
            t.offline = null;
            t.pads = @splat(null);
            t.song = 0;
            j.library.cancel(n);
            j.pending[n] = .{};
            j.views[n] = .{};
            return;
        },
        .halve, .double => {
            j.span[n] = std.math.clamp(j.span[n] * @as(f64, if (op == .halve) 0.5 else 2), 0.25, 32);
            if (state.looping) d.send(.{ .loop = j.span[n] });
            return;
        },
        .anchor => {
            if (d.sound == null) return error.EmptyDeck;
            a.anchor = @min(d.sound.?.time(), state.seconds);
            d.set(a);
            j.store(s, t, null);
            return;
        },
        else => {
            if (d.sound == null) return error.EmptyDeck;
            switch (op) {
                .play => d.send(.toggle),
                .launch => d.send(.{ .launch = a.anchor }),
                .home => d.send(.{ .seek = a.anchor }),
                .loop => d.send(.{ .loop = if (state.looping) 0 else j.span[n] }),
                .roll => d.send(.{ .roll = j.span[n] }),
                .touch => d.send(.{ .touch = true }),
                .back, .ahead => d.send(.{ .jump = if (op == .ahead) j.span[n] else -j.span[n] }),
                else => {
                    const i = @backingInt(op);
                    if (i >= 8) return;
                    if (clear) t.pads[i] = null else if (t.pads[i]) |at| return d.send(.{ .seek = at }) else {
                        const snd = d.sound.?;
                        t.pads[i] = @min(@as(f64, @floatFromInt(snd.frames.len - 1)) / snd.rate, Decks.snap(t, state.seconds));
                    }
                    j.store(s, t, @intCast(i));
                },
            }
            return;
        },
    }
    d.set(a);
}
/// What the tools do with the beats of the focused deck.
fn tune(ui: *Ui, s: *Session, what: Tool) !void {
    const j = &ui.dj;
    const n = j.focus;
    if (what == .show) {
        j.beats = !j.beats;
        // Beats can only be told apart from nearby.
        if (j.beats) j.zoom[n] = true;
        ui.status = if (j.beats) "Drag a beat to where it belongs, with Shift off the attacks. The first one takes all of them along. A double click lets go of a pin." else "";
        return;
    }
    const t = Decks.get(s, n) orelse return error.EmptyDeck;
    switch (what) {
        .show => unreachable,
        .find => try Decks.listen(s, n),
        .onward => try Decks.onward(s, n),
        .straight => try Decks.straight(s, n),
        .half => try Decks.times(s, n, 0.5),
        .twice => try Decks.times(s, n, 2),
        .earlier, .later => try Decks.nudge(s, n, if (what == .later) 0.005 else -0.005),
    }
    j.store(s, t, null);
    if (what == .find or what == .onward) {
        const pins = Pins.listOf(t.deck.pins).len;
        ui.status = if (pins == 0) style.print(&j.words, "Steady at {d:.2} BPM.", .{t.deck.settings.bpm}) else style.print(&j.words, "About {d:.2} BPM, but not steady. {d} pins hold its beats.", .{ t.deck.settings.bpm, pins });
    }
    ui.mark(s);
}
fn letBeat(j: *DJ) void {
    const h = j.held orelse return;
    if (h.pins) |p| p.release();
    j.held = null;
}
/// The mouse takes the beat next to it, if one is near enough. True if it did.
fn takeBeat(ui: *Ui, s: *Session, n: u3, area: Area, x: i32, twice: bool) bool {
    const j = &ui.dj;
    const d = &Decks.get(s, n).?.deck;
    const r = d.ruler() orelse return false;
    const w = Paint.window(j, n, d.sound.?, d.status().seconds);
    const per = @as(f64, @floatFromInt(area.w)) / w.length;
    const beat = @round(r.beatAt((w.start + @as(f64, @floatFromInt(x - area.x)) / per) * r.rate));
    const frame = r.frameAt(beat);
    const at = @as(f64, @floatFromInt(area.x)) + (frame / r.rate - w.start) * per;
    if (@abs(at - @as(f64, @floatFromInt(x))) > 8) return false;
    letBeat(j);
    if (twice) {
        Decks.loosen(s, n, beat) catch |e| {
            ui.say(e);
            return true;
        };
        j.store(s, Decks.get(s, n).?, null);
        return true;
    }
    if (d.pins) |p| p.refs += 1;
    j.held = .{ .number = n, .beat = beat, .frame = frame, .x = x, .bpm = d.settings.bpm, .anchor = d.settings.anchor, .pins = d.pins };
    ui.drag = .{ .dj = .{ .key = .{ .number = n, .op = .anchor }, .x = x, .y = 0, .area = area } };
    return true;
}
fn moveBeat(ui: *Ui, s: *Session, x: i32) void {
    const j = &ui.dj;
    const h = &j.held.?;
    if (!h.moved and @abs(x - h.x) < 3) return;
    const d = &(Decks.get(s, h.number) orelse return letBeat(j)).deck;
    const snd = d.sound orelse return letBeat(j);
    h.moved = true;
    const w = Paint.window(j, h.number, snd, d.status().seconds);
    const per = @as(f64, @floatFromInt(ui.drag.dj.area.w)) / w.length;
    var frame = h.frame + @as(f64, @floatFromInt(x - h.x)) / per * snd.rate;
    if (!ui.fine) {
        var best = 7 / per * snd.rate;
        const to = frame;
        for (snd.onsets) |o| if (@abs(@as(f64, @floatFromInt(o)) - to) < best) {
            best = @abs(@as(f64, @floatFromInt(o)) - to);
            frame = @floatFromInt(o);
        };
    }
    // One that would go too far stays where it has come to.
    Decks.bend(s, h.number, .{ .bpm = h.bpm, .anchor = h.anchor, .pins = Pins.listOf(h.pins) }, h.beat, frame) catch return;
    ui.status = style.print(&j.words, "{d:.2} BPM", .{d.settings.bpm});
}
pub fn finish(ui: *Ui, tags: bool) void {
    const j = &ui.dj;
    if (tags) ui.say(j.library.setTags(j.tagged, ui.text.text())) else {
        j.query = ui.text;
        j.top = 0;
        browse(ui, 0);
    }
}
pub fn press(ui: *Ui, s: *Session, p: Press, area: Area, x: i32, y: i32, twice: bool) void {
    const j = &ui.dj;
    const l = &j.library;
    if (p != .remove) j.remove = 0;
    if (p != .relink) j.relink = 0;
    switch (p) {
        .tags, .rate, .remove, .analyze, .relink => if (!j.visibleSong()) return ui.say(error.NoRecord),
        else => {},
    }
    switch (p) {
        .deck => |k| {
            j.focus = k.number;
            if (k.op.continuous()) {
                if (twice) {
                    Decks.set(s, k, if (k.op == .level) 1 else if (k.op == .bpm) @floatCast((s.engine.speed() - 20) / 380) else 0.5);
                    if (k.op == .bpm) if (Decks.get(s, k.number)) |t| j.store(s, t, null);
                    return;
                }
                ui.drag = .{ .dj = .{ .key = k, .x = x, .y = y, .area = area, .start = Decks.current(s, k) } };
                if (k.op == .cross or k.op == .level) move(ui, s, x, y);
            } else {
                perform(ui, s, k, ui.fine);
                if (k.op == .roll) ui.drag = .{ .dj = .{ .key = k, .x = x, .y = y, .area = area } };
            }
        },
        .focus => |n| {
            j.focus = n;
            if (Decks.index(s, n)) |i| ui.select(s, i);
        },
        .count => |n| {
            if (n <= j.pair * 2) j.releasePair(s);
            j.shown = n;
            j.focus = @min(n - 1, j.focus);
            j.pair = @min(n / 2 - 1, j.pair);
        },
        .patch, .fx, .add => |n| {
            if (p != .add and ui.navigationBlocked()) return;
            _ = Decks.ensure(s, n) catch |e| return ui.say(e);
            j.focus = n;
            const switch_strip = s.open.strip != Decks.index(s, n).?;
            ui.select(s, Decks.index(s, n).?);
            if (p == .patch) {
                ui.visit(s, .rack);
                ui.focus = .{ .device = s.strip().module.id };
                Ui.rack.reveal(ui, s, s.strip().module.id);
            } else if (p == .fx) {
                ui.low = switch_strip or !(ui.low and ui.tab == .devices);
                ui.side = ui.low;
                ui.tab = .devices;
            }
        },
        .zoom => |n| j.zoom[n] = !j.zoom[n],
        .beats => |what| if (!twice or what != .show) ui.say(tune(ui, s, what)),
        .wave => |n| {
            j.focus = n;
            const t = Decks.get(s, n) orelse return;
            const d = &t.deck;
            if (d.sound == null) return;
            if (j.beats and takeBeat(ui, s, n, area, x, twice)) return;
            if (ui.fine or twice) {
                const window = Paint.window(j, n, d.sound.?, d.status().seconds);
                d.send(.{ .seek = window.start + window.length * @as(f64, @floatFromInt(x - area.x)) / @as(f64, @floatFromInt(area.w)) });
            } else {
                d.send(.{ .touch = true });
                ui.drag = .{ .dj = .{ .key = .{ .number = n, .op = .touch }, .x = x, .y = y, .area = area, .scratch = true } };
            }
        },
        .search => {
            ui.text = j.query;
            ui.typing = .dj_search;
        },
        .clear => {
            j.query = .{};
            j.top = 0;
            j.crate = null;
            l.show(null);
        },
        .tags => {
            const song = l.get(j.selected) orelse return;
            ui.text = .from(song.tags);
            j.tagged = song.id;
            ui.typing = .dj_tags;
        },
        .song => |id| {
            j.selected = id;
            if (twice) {
                ui.say(request(ui, s, j.focus, id));
            } else {
                ui.drag = .{ .dj = .{ .key = .{ .number = j.focus, .op = .load }, .song = id, .x = x, .y = y, .area = area } };
            }
        },
        .order => |order| {
            j.order = order;
            j.top = 0;
        },
        .save => {
            save(ui);
            if (!l.dirty) ui.status = "Library saved.";
        },
        .rate => if (l.get(j.selected)) |song| {
            song.rating = (song.rating + 1) % 6;
            song.imported = false;
            l.changed();
        },
        .analyze => ui.say(l.start(j.selected, Library.analyze)),
        .relink => {
            j.relink = if (j.relink != 0) 0 else j.selected;
            ui.status = "Drop the replacement audio file here to update this library entry.";
        },
        .remove => if (j.selected != 0) {
            if (j.remove == j.selected) {
                l.forget(j.selected) catch |e| return ui.say(e);
                j.cancel(j.selected);
                j.selected = 0;
                j.remove = 0;
                browse(ui, 0);
            } else {
                j.remove = j.selected;
                ui.status = "Press REMOVE again to forget this entry and skip it on future scans. Drop the file to add it back.";
            }
        },
        .list_back => {
            l.turn(-1);
            j.top = 0;
        },
        .list_on => {
            l.turn(1);
            j.top = 0;
        },
        .list_all => {
            l.show(null);
            j.top = 0;
        },
        .crate => |n| {
            j.crate = if (j.crate == n) null else n;
            j.top = 0;
        },
        .pin => if (j.crate) |n| {
            if (l.get(j.selected)) |song| {
                song.crates ^= @as(u8, 1) << n;
                l.changed();
            }
        },
        .rule => if (j.crate) |n| {
            ui.say(l.setRule(n, j.query.text()));
            j.query = .{};
            j.top = 0;
        },
    }
}
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const g = &ui.drag.dj;
    const k = g.key;
    if (g.song != 0) {
        g.x = x;
        g.y = y;
    } else if (ui.dj.held != null) {
        moveBeat(ui, s, x);
    } else if (g.scratch) {
        if (Decks.get(s, k.number)) |t| t.deck.send(.{ .jog = @as(f64, @floatFromInt(x - g.x)) / 180 });
        g.x = x;
    } else if (k.op.continuous()) {
        const steps: f32 = @floatFromInt(g.y - y);
        const v = if (k.op == .level or k.op == .cross) @as(f32, @floatFromInt(x - g.area.x)) / @as(f32, @floatFromInt(@max(1, g.area.w - 1))) else g.start + steps / (if (k.op == .bpm) @as(f32, if (ui.fine) 38000 else 3800) else @as(f32, if (ui.fine) 1200 else 150));
        Decks.set(s, k, v);
    }
}
/// Emptying the drag on a view change or lost focus must never load a record.
pub fn drop(ui: *Ui, s: *Session, g: Grip, x: i32, y: i32) void {
    if (g.song == 0) return release(ui, s, g);
    if (ui.view != .dj or g.area.has(x, y)) return;
    const n = Paint.numberAt(ui, x, y) orelse return;
    ui.say(request(ui, s, n, g.song));
}
pub fn release(ui: *Ui, s: *Session, g: Grip) void {
    if (ui.dj.held) |h| {
        defer letBeat(&ui.dj);
        if (h.moved) if (Decks.get(s, h.number)) |t| {
            ui.dj.store(s, t, null);
            ui.mark(s);
        };
        return;
    }
    letGo(s, g.key);
    if (g.key.op == .bpm) if (Decks.get(s, g.key.number)) |t| ui.dj.store(s, t, null);
}
/// The keys 1 to 8 by their place on the keyboard. Shift makes other characters of
/// them, and some layouts have the figures only with Shift.
pub fn digit(place: u16) ?u16 {
    const row = [_]u16{ 18, 19, 20, 21, 23, 22, 26, 28 };
    const i = std.mem.findScalar(u16, &row, place) orelse return null;
    return '1' + @as(u16, @intCast(i));
}
/// Whether the keys mean the decks at the moment, not a text or a letter keyboard.
pub fn listens(ui: *const Ui) bool {
    return ui.view == .dj and ui.typing == .none and !ui.stage.on and !ui.map.on and !ui.keys.on and !ui.low;
}
pub fn key(ui: *Ui, s: *Session, ch: u16, mods: Ui.Mods) bool {
    if (ui.map.on or ui.keys.on or ui.low) return false;
    const j = &ui.dj;
    const n = j.focus;
    if (ch >= 'a' and ch <= 'f') {
        j.focus = @intCast(ch - 'a');
        j.shown = @max(j.shown, (j.focus / 2 + 1) * 2);
        return true;
    }
    if (ch >= '1' and ch <= '8') {
        perform(ui, s, .{ .number = n, .op = .pad(ch - '1') }, mods.shift);
        return true;
    }
    switch (ch) {
        0xf700, 0xf701 => browse(ui, if (ch == 0xf700) -1 else 1),
        0xf702, 0xf703 => perform(ui, s, .{ .number = n, .op = if (ch == 0xf702) .back else .ahead }, false),
        13 => perform(ui, s, .{ .number = n, .op = .load }, false),
        ' ' => perform(ui, s, .{ .number = n, .op = .play }, false),
        'k', 'K' => perform(ui, s, .{ .number = n, .op = .lock }, false),
        'l', 'L' => perform(ui, s, .{ .number = n, .op = .loop }, false),
        'z', 'Z' => j.zoom[n] = !j.zoom[n],
        'g', 'G' => ui.say(tune(ui, s, .show)),
        27 => Decks.stop(s),
        else => return false,
    }
    return true;
}
