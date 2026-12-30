//! The DJ's library lives across projects. It owns preparation and file names,
//! never the audio files. All calls here come from the interface thread. Jobs
//! only see immutable copies of requests, and publish their results once.
const std = @import("std");
const Library = @This();
const Project = @import("../app/project.zig");
const Sound = @import("../rack/recording.zig");
const Pins = @import("../rack/pins.zig");
const Key = @import("key.zig");
const Jobs = @import("library_jobs.zig");
const Import = @import("rekordbox_import.zig");
const Search = @import("library_search.zig");
const Allocator = std.mem.Allocator;
const Dir = std.Io.Dir;
pub const Order = Search.Order;
pub const Result = Jobs.Result;
/// Deck numbers are zero-based. This one prepares a record without playing it.
pub const analyze = 6;
/// Result code for a completed automatic library save.
pub const written = 7;

pub const Song = struct {
    id: u64,
    path: []const u8,
    tags: []const u8 = "",
    seconds: f64 = 0,
    /// BPM zero means unknown. Anchor and cues are source seconds, independent
    /// of deck speed or project tempo. Analysis never replaces a manual grid.
    bpm: f64 = 0,
    anchor: f64 = 0,
    manual: bool = false,
    /// Where the beats are if the song does not keep its tempo. Written only then.
    pins: ?[]const Pins.Pin = null,
    cues: [8]?f64 = @splat(null),
    rating: u8 = 0,
    crates: u8 = 0,
    key: []const u8 = "",
    camelot: []const u8 = "",
    /// Identifies unchanged PCM for the analysis cache, not the record itself.
    signature: u64 = 0,
    /// What another program calls it. Without that, the name of the file does.
    name: []const u8 = "",
    artist: []const u8 = "",
    /// Its beats and cues are as another program has them, and may be taken from there
    /// again. Never after a change here.
    imported: bool = false,

    pub fn title(s: *const Song) []const u8 {
        return if (s.name.len > 0) s.name else std.fs.path.stem(s.path);
    }

    fn prepared(s: *const Song) bool {
        if (s.manual or s.tags.len != 0 or s.rating != 0 or s.crates != 0) return true;
        for (s.cues) |cue| if (cue != null) return true;
        return false;
    }

    fn valid(s: *const Song) bool {
        if (!validPath(s.path) or s.id == 0 or s.rating > 5 or !validText(s.tags) or !validText(s.name) or !validText(s.artist)) return false;
        if (!(s.seconds >= 0 and s.seconds <= Sound.seconds + 1)) return false;
        if (!(s.bpm == 0 or (s.bpm >= 20 and s.bpm <= 400))) return false;
        if (!(s.anchor >= 0 and s.anchor <= s.seconds)) return false;
        for (s.cues) |cue| if (cue) |t| {
            if (!(t >= 0 and t <= s.seconds)) return false;
        };
        if (s.pins) |p| if (p.len < 2 or !Pins.fits(p)) return false;
        if (s.key.len == 0) return s.camelot.len == 0;
        const label = Key.lookup(s.key) orelse return false;
        return std.mem.eql(u8, label.code, s.camelot);
    }

    fn deinit(s: Song, a: Allocator) void {
        a.free(s.path);
        a.free(s.tags);
        a.free(s.name);
        a.free(s.artist);
        if (s.pins) |p| a.free(p);
    }
    /// Copies them. Fewer than two say nothing.
    pub fn pin(s: *Song, a: Allocator, items: []const Pins.Pin) !void {
        const own = if (items.len < 2) null else try a.dupe(Pins.Pin, items);
        if (s.pins) |old| a.free(old);
        s.pins = own;
    }
};

/// A playlist, in its order. It names its records by their IDs.
pub const List = struct { name: []const u8, ids: []const u64 };

const File = struct {
    version: u32 = 1,
    next: u64,
    songs: []const Song,
    rules: [8][]const u8 = @splat(""),
    excluded: ?[]const []const u8 = null,
    lists: ?[]const List = null,
};
pub const max_lists = 10_000;
pub const max_songs = 100_000;
const max_size = 128 * 1024 * 1024;

/// Must be thread-safe, since a decoder may be allocating at the same time.
alloc: Allocator = std.heap.smp_allocator,
songs: std.ArrayList(Song) = .empty,
next: u64 = 1,
paths: std.StringHashMapUnmanaged(u64) = .empty,
/// REMOVE stays effective when the next launch scans the same music folders.
excluded: std.StringArrayHashMapUnmanaged(void) = .empty,
indices: std.AutoHashMapUnmanaged(u64, usize) = .empty,
dirty: bool = false,
revision: u64 = 0,
writer: ?*Checkpoint = null,
/// Optional searches for crates. The performer can still pin a song by hand.
rules: [8][]const u8 = @splat(""),
lists: std.ArrayList(List) = .empty,
/// The list that is looked at, if one is.
shown: ?usize = null,
/// A stick that is being read.
taking: ?*Import = null,
search: Search = .{},
jobs: Jobs = .{},

pub fn deinit(l: *Library) void {
    if (l.writer) |writer| writer.destroy();
    if (l.taking) |x| x.destroy();
    for (l.lists.items) |list| freeList(l.alloc, list);
    l.lists.deinit(l.alloc);
    l.jobs.deinit(l.alloc);
    l.search.deinit(l.alloc);
    for (l.rules) |rule| l.alloc.free(rule);
    for (l.excluded.keys()) |path| l.alloc.free(path);
    l.excluded.deinit(l.alloc);
    l.paths.deinit(l.alloc);
    l.indices.deinit(l.alloc);
    for (l.songs.items) |song| song.deinit(l.alloc);
    l.songs.deinit(l.alloc);
    l.* = .{ .alloc = l.alloc };
}

/// Call after changing numeric fields or cues in place.
pub fn changed(l: *Library) void {
    l.dirty = true;
    l.revision +%= 1;
    l.search.valid = false;
}

/// Borrowed until the collection is modified. Keep the ID across UI events.
pub fn get(l: *const Library, id: u64) ?*Song {
    return &l.songs.items[l.indices.get(id) orelse return null];
}

fn validText(text: []const u8) bool {
    return text.len <= 4096 and std.mem.findScalar(u8, text, 0) == null and std.unicode.utf8ValidateSlice(text);
}

fn validPath(path: []const u8) bool {
    return path.len > 0 and validText(path);
}

fn insert(l: *Library, src: Song) !void {
    if (l.songs.items.len == max_songs) return error.LibraryFull;
    if (l.paths.contains(src.path) or l.indices.contains(src.id)) return error.DuplicateRecord;
    const a = l.alloc;
    try l.paths.ensureUnusedCapacity(a, 1);
    try l.indices.ensureUnusedCapacity(a, 1);
    try l.songs.ensureUnusedCapacity(a, 1);
    var s = src;
    s.path = try a.dupe(u8, src.path);
    errdefer a.free(s.path);
    s.tags = try a.dupe(u8, src.tags);
    errdefer a.free(s.tags);
    s.name = try a.dupe(u8, src.name);
    errdefer a.free(s.name);
    s.artist = try a.dupe(u8, src.artist);
    errdefer a.free(s.artist);
    if (src.pins) |p| s.pins = try a.dupe(Pins.Pin, p);
    if (Key.lookup(src.key)) |label| {
        s.key = label.name;
        s.camelot = label.code;
    } else {
        s.key = "";
        s.camelot = "";
    }
    l.paths.putAssumeCapacity(s.path, s.id);
    l.indices.putAssumeCapacity(s.id, l.songs.items.len);
    l.songs.appendAssumeCapacity(s);
}

pub fn add(l: *Library, path: []const u8) !u64 {
    if (l.paths.get(path)) |id| return id;
    if (!validPath(path)) return error.InvalidPath;
    const id = l.next;
    if (id == std.math.maxInt(u64)) return error.LibraryFull;
    try l.insert(.{ .id = id, .path = path });
    l.include(path);
    l.next += 1;
    l.changed();
    return id;
}

fn include(l: *Library, path: []const u8) void {
    if (l.excluded.fetchSwapRemove(path)) |entry| l.alloc.free(entry.key);
}

fn exclude(l: *Library, path: []const u8) !void {
    if (l.excluded.count() >= max_songs) return error.LibraryFull;
    try l.excluded.ensureUnusedCapacity(l.alloc, 1);
    l.excluded.putAssumeCapacityNoClobber(try l.alloc.dupe(u8, path), {});
}

/// The performer's explicit REMOVE is stronger than deleting a library row.
/// A future manual file or crate import can opt it back in.
pub fn forget(l: *Library, id: u64) !void {
    const song = l.get(id) orelse return error.NoRecord;
    try l.exclude(song.path);
    l.remove(id);
}

pub fn remove(l: *Library, id: u64) void {
    const entry = l.indices.fetchRemove(id) orelse return;
    const old = l.songs.orderedRemove(entry.value);
    _ = l.paths.remove(old.path);
    for (l.songs.items[entry.value..], entry.value..) |s, i| l.indices.getPtr(s.id).?.* = i;
    old.deinit(l.alloc);
    l.changed();
}

/// Relink a moved file, preserving preparation and crate membership. An
/// in-flight decode of the old path will be discarded before publication.
pub fn relink(l: *Library, id: u64, path: []const u8) !void {
    const song = l.get(id) orelse return error.NoRecord;
    if (!validPath(path)) return error.InvalidPath;
    if (l.paths.get(path)) |other| {
        if (other == id) return;
        // A scan may already have discovered the moved recording. Only an
        // explicit RELINK can fold that unedited copy into the original ID.
        const found = l.get(other).?;
        if (found.prepared()) return error.PreparedRecord;
        if (song.signature == 0 or song.signature != found.signature) return error.DuplicateRecord;
        // Swap the owned paths before removing the redundant row. Neither
        // allocation nor borrowing a song across orderedRemove is necessary.
        std.mem.swap([]const u8, &song.path, &found.path);
        l.paths.getPtr(song.path).?.* = id;
        l.paths.getPtr(found.path).?.* = other;
        l.remove(other);
        return;
    }
    const copy = try l.alloc.dupe(u8, path);
    errdefer l.alloc.free(copy);
    try l.paths.put(l.alloc, copy, id);
    _ = l.paths.remove(song.path);
    l.alloc.free(song.path);
    song.path = copy;
    // The old analysis cannot establish the identity of the replacement.
    // If its first decode fails, the next source scan can retry it.
    song.signature = 0;
    l.include(copy);
    l.changed();
}

fn freeList(a: Allocator, list: List) void {
    a.free(list.name);
    a.free(list.ids);
}
fn addList(l: *Library, name: []const u8, ids: []const u64) !void {
    if (l.lists.items.len >= max_lists) return error.LibraryFull;
    try l.lists.ensureUnusedCapacity(l.alloc, 1);
    const own = try l.alloc.dupe(u8, name);
    errdefer l.alloc.free(own);
    l.lists.appendAssumeCapacity(.{ .name = own, .ids = try l.alloc.dupe(u64, ids) });
}
/// Which list is looked at. Null is the whole collection.
pub fn show(l: *Library, list: ?usize) void {
    l.shown = if (list) |i| (if (i < l.lists.items.len) i else null) else null;
    l.search.valid = false;
}
/// The one before or behind, with the whole collection between the last and the first.
pub fn turn(l: *Library, by: i32) void {
    const n: i32 = @intCast(l.lists.items.len + 1);
    const at: i32 = if (l.shown) |i| @intCast(i + 1) else 0;
    const to: usize = @intCast(@mod(at + by, n));
    l.show(if (to == 0) null else to - 1);
}

/// Begins to read a Rekordbox stick. `take` brings it in when it is read.
pub fn rekordbox(l: *Library, io: std.Io, root: []const u8) !void {
    if (l.taking != null) return error.LibraryBusy;
    l.taking = try Import.start(l.alloc, io, root);
}
pub const Took = struct { tracks: usize, lists: usize, trouble: ?anyerror = null };
/// Null as long as there is nothing new to tell.
pub fn take(l: *Library) ?Took {
    const x = l.taking orelse return null;
    if (!x.done.load(.acquire)) return null;
    defer {
        x.destroy();
        l.taking = null;
    }
    if (x.trouble) |e| return .{ .tracks = 0, .lists = 0, .trouble = e };
    l.merge(x.name, x.tracks, x.lists) catch |e| return .{ .tracks = 0, .lists = 0, .trouble = e };
    return .{ .tracks = x.tracks.len, .lists = x.lists.len };
}
/// How far the reading is.
pub fn taken(l: *const Library) ?[2]u32 {
    const x = l.taking orelse return null;
    return .{ x.read.load(.acquire), x.all.load(.acquire) };
}
/// Tracks and playlists from a stick. What was prepared here stays as it is; only
/// records that are new, bare or as the stick had them before are filled.
pub fn merge(l: *Library, stick: []const u8, tracks: []const Import.Track, lists: anytype) !void {
    const a = l.alloc;
    var ids: std.AutoHashMapUnmanaged(u32, u64) = .empty;
    defer ids.deinit(a);
    defer l.changed();
    for (tracks) |t| {
        if (!validPath(t.path) or !validText(t.name) or !validText(t.artist)) continue;
        const id = try l.add(t.path);
        try ids.put(a, t.number, id);
        const s = l.get(id).?;
        if (s.name.len == 0) try l.replace(&s.name, t.name);
        if (s.artist.len == 0) try l.replace(&s.artist, t.artist);
        if (s.prepared() and !s.imported) continue;
        var new = s.*;
        new.seconds = if (s.signature != 0) s.seconds else t.seconds;
        new.bpm = t.bpm;
        new.anchor = t.anchor;
        new.manual = t.bpm > 0;
        new.cues = t.cues;
        new.rating = @min(5, t.rating);
        new.imported = true;
        if (Key.lookup(t.key)) |label| {
            new.key = label.name;
            new.camelot = label.code;
        }
        const pins = if (t.pins.len < 2) null else try a.dupe(Pins.Pin, t.pins);
        new.pins = pins;
        // A file that turned out shorter than the stick says keeps what it had.
        if (!new.valid()) {
            if (pins) |p| a.free(p);
            continue;
        }
        if (s.pins) |old| a.free(old);
        s.* = new;
    }
    // The lists of this stick take the place of those that it had before.
    const prefix = try std.fmt.allocPrint(a, "{s}: ", .{stick});
    defer a.free(prefix);
    var kept: usize = 0;
    for (l.lists.items) |list| {
        if (std.mem.startsWith(u8, list.name, prefix)) freeList(a, list) else {
            l.lists.items[kept] = list;
            kept += 1;
        }
    }
    l.lists.shrinkRetainingCapacity(kept);
    l.shown = null;
    for (lists) |list| {
        var own: std.ArrayList(u64) = .empty;
        defer own.deinit(a);
        for (list.tracks) |n| if (ids.get(n)) |id| try own.append(a, id);
        if (own.items.len == 0) continue;
        const name = try std.fmt.allocPrint(a, "{s}{s}", .{ prefix, list.name });
        defer a.free(name);
        try l.addList(name, own.items);
    }
}

fn replace(l: *Library, old: *[]const u8, text: []const u8) !void {
    if (!validText(text)) return error.InvalidText;
    const copy = try l.alloc.dupe(u8, text);
    l.alloc.free(old.*);
    old.* = copy;
    l.changed();
}

/// The same for the same recording, wherever its file is.
pub fn signatureOf(sound: *const Sound) u64 {
    return std.hash.Wyhash.hash(@as(u32, @bitCast(sound.rate)), std.mem.sliceAsBytes(sound.frames));
}

pub fn setTags(l: *Library, id: u64, tags: []const u8) !void {
    const song = l.get(id) orelse return error.NoRecord;
    try l.replace(&song.tags, tags);
}

pub fn setRule(l: *Library, crate: usize, query: []const u8) !void {
    if (crate >= l.rules.len) return error.NoCrate;
    try l.replace(&l.rules[crate], std.mem.trim(u8, query, " \t\n\r"));
}

/// A borrowed list of record IDs. A zero mask includes the entire collection.
/// Results are reused across draws until a filter or record actually changes.
pub fn filter(l: *Library, query: []const u8, crates: u8, order: Order) ![]const u64 {
    return l.search.find(l, query, crates, order);
}

/// Load transactionally. A malformed library can never replace the live one.
pub fn load(l: *Library, io: std.Io, path: []const u8) !void {
    if (l.busy()) return error.LibraryBusy;
    const text = try Dir.cwd().readFileAlloc(io, path, l.alloc, .limited(max_size));
    defer l.alloc.free(text);
    const parsed = try std.json.parseFromSlice(File, l.alloc, text, .{});
    defer parsed.deinit();
    const file = parsed.value;
    if (file.version != 1 or file.next == 0 or file.songs.len > max_songs) return error.InvalidLibrary;
    var fresh: Library = .{ .alloc = l.alloc, .next = file.next };
    errdefer fresh.deinit();
    for (file.songs) |s| {
        if (s.id >= file.next or !s.valid()) return error.InvalidLibrary;
        try fresh.insert(s);
    }
    if (file.excluded) |paths| {
        if (paths.len > max_songs) return error.InvalidLibrary;
        for (paths) |entry| {
            if (!validPath(entry) or fresh.paths.contains(entry) or fresh.excluded.contains(entry)) return error.InvalidLibrary;
            try fresh.exclude(entry);
        }
    }
    for (file.rules, 0..) |rule, i| if (rule.len > 0) try fresh.setRule(i, rule);
    if (file.lists) |lists| {
        if (lists.len > max_lists) return error.InvalidLibrary;
        for (lists) |list| {
            if (!validText(list.name) or list.ids.len > max_songs) return error.InvalidLibrary;
            try fresh.addList(list.name, list.ids);
        }
    }
    fresh.dirty = false;
    l.deinit();
    l.* = fresh;
}

fn data(l: *const Library) File {
    return .{
        .next = l.next,
        .songs = l.songs.items,
        .rules = l.rules,
        .excluded = if (l.excluded.count() == 0) null else l.excluded.keys(),
        .lists = if (l.lists.items.len == 0) null else l.lists.items,
    };
}

fn write(file: File, io: std.Io, alloc: Allocator, path: []const u8) !void {
    for (file.songs) |s| if (!s.valid()) return error.InvalidLibrary;
    const text = try std.json.Stringify.valueAlloc(alloc, file, .{ .emit_null_optional_fields = false });
    defer alloc.free(text);
    if (text.len > max_size) return error.LibraryFull;
    if (std.fs.path.dirname(path)) |dir| if (dir.len > 0) try Dir.cwd().createDirPath(io, dir);
    try Project.save(io, alloc, path, text);
}

/// Explicit SAVE or shutdown. Serialize writes so a slow earlier snapshot
/// cannot overwrite newer edits after this call returns.
pub fn save(l: *Library, io: std.Io, path: []const u8) !void {
    if (l.writer) |x| {
        x.destroy();
        l.writer = null;
    }
    try write(l.data(), io, l.alloc, path);
    l.dirty = false;
}

/// Automatic saves serialize and sync on a worker. Only metadata is copied.
/// Call poll to learn whether the write succeeded. Later edits stay dirty.
pub fn autosave(l: *Library, io: std.Io, path: []const u8) !void {
    if (!l.dirty or l.writer != null) return;
    const x = try l.alloc.create(Checkpoint);
    errdefer l.alloc.destroy(x);
    x.* = .{ .arena = .init(l.alloc), .file = l.data(), .revision = l.revision, .io = io };
    errdefer x.arena.deinit();
    const a = x.arena.allocator();
    x.path = try a.dupe(u8, path);
    const songs = try a.dupe(Song, x.file.songs);
    x.file.songs = songs;
    for (songs) |*s| {
        s.path = try a.dupe(u8, s.path);
        s.tags = try a.dupe(u8, s.tags);
        s.name = try a.dupe(u8, s.name);
        s.artist = try a.dupe(u8, s.artist);
        if (s.pins) |p| s.pins = try a.dupe(Pins.Pin, p);
        // key and camelot always come from the static analyzer table.
    }
    for (&x.file.rules) |*rule| rule.* = try a.dupe(u8, rule.*);
    if (x.file.lists) |lists| {
        const copy = try a.alloc(List, lists.len);
        for (lists, copy) |list, *to| to.* = .{ .name = try a.dupe(u8, list.name), .ids = try a.dupe(u64, list.ids) };
        x.file.lists = copy;
    }
    if (x.file.excluded) |paths| {
        const copy = try a.alloc([]const u8, paths.len);
        for (paths, copy) |p, *to| to.* = try a.dupe(u8, p);
        x.file.excluded = copy;
    }
    x.thread = try std.Thread.spawn(.{}, Checkpoint.work, .{x});
    l.writer = x;
}

const Checkpoint = struct {
    arena: std.heap.ArenaAllocator,
    file: File,
    revision: u64,
    io: std.Io,
    path: []const u8 = "",
    thread: std.Thread = undefined,
    done: std.atomic.Value(bool) = .init(false),
    trouble: ?anyerror = null,

    fn work(x: *Checkpoint) void {
        defer x.done.store(true, .release);
        write(x.file, x.io, x.arena.child_allocator, x.path) catch |err| {
            x.trouble = err;
        };
    }
    fn destroy(x: *Checkpoint) void {
        x.thread.join();
        const a = x.arena.child_allocator;
        x.arena.deinit();
        a.destroy(x);
    }
};

/// Request a deck load, or pass analyze to prepare the record for later.
pub fn start(l: *Library, id: u64, deck: usize) !void {
    if (l.get(id) == null) return error.NoRecord;
    try l.jobs.start(l, id, deck);
}

/// Eject or project change. Drop a pending load without blocking on I/O.
pub fn cancel(l: *Library, deck: usize) void {
    l.jobs.cancel(deck);
}

/// Non-recursive, asynchronous. New records are queued for analysis in title
/// order. Explicit deck loads always go before the next background analysis.
pub fn folder(l: *Library, path: []const u8) !void {
    try l.folderIn(path, 0);
}
/// Pin the folder's records to the selected crates, including any records
/// already in the collection. Each request preserves its own crate selection.
pub fn folderIn(l: *Library, path: []const u8, crates: u8) !void {
    if (!validPath(path)) return error.InvalidPath;
    try l.jobs.folder(l.alloc, path, crates, false);
}

/// Refresh the folders in Preferences. Already imported songs, crates,
/// explicit folder drops and deck requests survive a change of sources.
pub fn sources(l: *Library, roots: []const []const u8) !void {
    l.jobs.cancelSources(l.alloc);
    for (roots, 0..) |root, i| {
        if (!validPath(root)) return error.InvalidPath;
        for (roots[0..i]) |earlier| {
            if (std.mem.eql(u8, earlier, root)) break;
        } else try l.jobs.folder(l.alloc, root, 0, true);
    }
}

/// On first opening a library also resume work on individual imports,
/// including any songs outside the saved folders.
pub fn resumeAnalysis(l: *Library) !void {
    for (l.songs.items) |*song| try l.jobs.prepare(l, song);
}

pub fn busy(l: *const Library) bool {
    return l.writer != null or l.taking != null or l.jobs.busy();
}

/// Returns one completed load or error. Release the returned sound after
/// handing it to a deck. Only the interface thread changes the library.
pub fn poll(l: *Library) ?Result {
    if (l.writer) |x| if (x.done.load(.acquire)) {
        defer x.destroy();
        l.writer = null;
        if (x.trouble == null and l.revision == x.revision) l.dirty = false;
        return .{ .deck = written, .trouble = x.trouble };
    };
    return l.jobs.poll(l);
}

test {
    _ = @import("tests.zig");
    _ = @import("library_tests.zig");
    _ = @import("rekordbox_tests.zig");
}
