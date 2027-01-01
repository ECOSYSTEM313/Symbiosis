//! Exports the project as sound files. A copy of it plays as fast as the
//! computer can, while the project itself goes on. What is played live is taken
//! along as it sounds. Nobody knows how loud and how long a sound is before it is
//! over, so it first goes to files of floats beside the place where it belongs,
//! and what was asked for is made of those.
//!
//! One thread does the work. The main thread makes and frees the export, and
//! looks after the plug-ins of the copy.
const std = @import("std");
const builtin = @import("builtin");
const sig = @import("../rack/signal.zig");
const Engine = @import("../rack/engine.zig");
const Outlet = @import("../rack/outlet.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Label = @import("../rack/label.zig");
const Tempo = @import("../rack/tempo.zig");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Apart = @import("apart.zig");
const Chain = @import("chain.zig");
const Writer = @import("writer.zig");
pub const Options = @import("options.zig");
const Meter = @import("fx").Loudness.Meter;
const Timeline = Session.Timeline;
const Pair = sig.Pair;
const Atomic = @import("wide").Value;
const Bounce = @This();
const never = std.math.maxInt(u64);

/// It waits for a performance to begin, plays, or turns the sound into files.
pub const State = enum(u8) { waits, plays, writes, done, failed, cancelled };
/// How a performance ends: with the bar, or now. An export just stops now.
pub const Wish = enum(u8) { none, bar, now };
/// A finished file, the highest value in it, how loud it is in LUFS, and how high its
/// wave goes between the frames in decibels. `held` if it had to stay quieter than was
/// asked for, because of its peaks.
pub const Made = struct { path: []const u8, seconds: f64, peak: f32, loudness: f32, above: f32, held: bool };
/// A row of the grid, a part of the timeline from this tick on, or the clips that
/// play already, for so many ticks.
pub const Part = struct { scene: ?usize = null, from: ?i64 = null, ticks: i64 };
/// Where the files go and what they are called.
pub const Place = struct {
    folder: []const u8,
    name: []const u8,
    /// Without the dot. If it is empty, the format decides.
    end: []const u8 = "",
    /// Writes over what is there. Otherwise the names get a number.
    over: bool = false,
    /// The length of every part, whatever the project says.
    bars: ?u32 = null,
    /// Only one track, as it comes to its own fader.
    only: ?Only = null,
    /// By roles, a track that nobody has given a role counts as what it seems to be.
    guess: bool = false,
};
/// A track by itself: which one, the scene of its clip or a part of the timeline, and
/// the tempo for a clip.
pub const Only = struct { strip: usize, part: Part, speed: f64 };
/// One file: the master, or a part of the song by itself.
const Stream = struct {
    name: []const u8,
    stem: bool,
    /// What is in it, all together.
    taps: []Outlet.Tap,
    file: ?std.Io.File = null,
    path: []const u8 = "",
    frames: u64 = 0,
    peak: f32 = 0,
    /// What counts as silence after the song, and where the last sound above it
    /// ends.
    floor: f32 = 0,
    loud: u64 = 0,
};
/// How loud it was, for the picture. All of it always fits in.
pub const Outline = struct {
    pub const room = 512;
    pub const step = 256;
    columns: [room]Atomic(u8) = @splat(.init(0)),
    count: Atomic(u32) = .init(0),
    /// Frames behind one column.
    fold: Atomic(u32) = .init(step),
    fn add(o: *Outline, at: u64, top: f32) void {
        while (at / o.fold.load(.monotonic) >= room) o.halve();
        const k: usize = @intCast(at / o.fold.load(.monotonic));
        const v: u8 = @intFromFloat(@round(@min(1, top) * 255));
        o.columns[k].store(@max(v, o.columns[k].load(.monotonic)), .monotonic);
        if (k >= o.count.load(.monotonic)) o.count.store(@intCast(k + 1), .release);
    }
    fn halve(o: *Outline) void {
        for (0..room) |k| o.columns[k].store(if (k < room / 2) @max(o.columns[2 * k].load(.monotonic), o.columns[2 * k + 1].load(.monotonic)) else 0, .monotonic);
        o.count.store((o.count.load(.monotonic) + 1) / 2, .release);
        o.fold.store(o.fold.load(.monotonic) * 2, .monotonic);
    }
};
/// Below this there is nothing to hear.
const silence = 1e-5;
const buffer = 4096;
/// The first bytes of a file of floats.
const front = 94;

io: std.Io,
alloc: std.mem.Allocator,
arena: std.heap.ArenaAllocator,
how: Options,
/// It plays for nobody else. Null if what sounds anyway is taken along.
copy: ?*Session = null,
engine: *Engine,
outlet: Outlet,
rings: []Pair = &.{},
streams: []Stream = &.{},
room: [Session.scenes]Part = undefined,
parts: []const Part = &.{},
place: Place,
/// Several files have a folder of their own, which goes if nothing comes of it.
several: bool,
folder: []const u8 = "",
own: bool = false,
thread: ?std.Thread = null,
/// So many frames are played at a time. Plug-ins may start again after any
/// block.
slice: usize = 512,
/// Nobody else is there, so this thread looks after the plug-ins too.
alone: bool = false,
made: std.ArrayList(Made) = .empty,
/// Why it has failed.
trouble: ?anyerror = null,
/// Frames that will be played, and that have been.
planned: u64 = 1,
played: u64 = 0,
/// The file fades out over this many frames by itself.
ending: u64 = 0,
/// About how long the files will be, if anybody knows.
expected: ?u64 = null,
state: Atomic(State) = .init(.waits),
wish: Atomic(Wish) = .init(.none),
/// Thousandths of the work.
share: Atomic(u32) = .init(0),
outline: Outline = .{},
frames: [buffer]Pair = undefined,

/// What an export plays as the project is now, one part after the other. A
/// performance has none, for nobody knows them.
pub fn plan(s: *const Session, room: *[Session.scenes]Part, bars: ?u32) ![]const Part {
    const o = &s.bounce;
    const how_many = bars orelse @as(u32, @intCast(o.get(.bars)));
    const asked = s.time.meters.span(0, how_many);
    var n: usize = 0;
    switch (o.what()) {
        .live => return room[0..0],
        .clip => if (s.time.front) {
            if (Timeline.find(s, s.time.open orelse 0)) |r| {
                const b = Timeline.at(s, r);
                room[0] = .{ .from = b.at, .ticks = if (asked > 0) s.time.meters.span(b.at, how_many) else b.long };
                n = 1;
            }
        } else if (s.at(s.open)) |c| if (!c.recording()) {
            room[0] = .{ .scene = s.open.scene, .ticks = if (asked > 0) asked else c.length() };
            n = 1;
        },
        // The timeline goes to its end if any track is with it.
        .playing => if (lasts(s, along(s), 0, Timeline.longest)) |ticks| {
            room[0] = .{ .from = 0, .ticks = if (asked > 0) asked else @max(ticks, if (along(s)) 0 else longest(s, null) orelse 0) };
            n = 1;
        } else for ([_]?usize{ null, s.open.scene }) |scene| if (longest(s, scene)) |ticks| {
            room[0] = .{ .scene = scene, .ticks = if (asked > 0) asked else ticks };
            n = 1;
            break;
        },
        .timeline => if (lasts(s, true, 0, Timeline.longest)) |ticks| {
            room[0] = .{ .from = 0, .ticks = if (asked > 0) asked else ticks };
            n = 1;
        },
        .loop => if (lasts(s, true, s.time.loop.from, s.time.loop.to) != null) {
            room[0] = .{ .from = s.time.loop.from, .ticks = if (asked > 0) s.time.meters.span(s.time.loop.from, how_many) else s.time.loop.to - s.time.loop.from };
            n = 1;
        },
        .scenes => {
            const a: usize = @intCast(@min(o.get(.from), o.get(.to)) - 1);
            const b: usize = @intCast(@max(o.get(.from), o.get(.to)));
            var elapsed: i64 = 0;
            for (a..b) |scene| if (longest(s, scene)) |ticks| {
                const duration = if (asked > 0) s.time.meters.span(elapsed, how_many) else s.time.meters.ceil(elapsed + ticks) - elapsed;
                room[n] = .{ .scene = scene, .ticks = duration };
                elapsed += duration;
                n += 1;
            };
        },
    }
    // Motion and a Slice X4 with an embedded source can play with no clips.
    // Bound an automatic export to four bars, or respect the chosen length.
    if (n == 0 and o.what() == .playing) {
        var devices: [Session.longest]u32 = undefined;
        for (s.strips.items, 0..) |*strip, i| {
            if (strip.channel.get(2) + strip.channel.get(4) > 0 or s.drowned(i)) continue;
            for (s.chain(i, &devices)) |id| {
                const m = s.patch.find(id) orelse continue;
                if (m.state != .slice_x4 or m.off.load(.monotonic)) continue;
                if (m.get(Module.SliceX4.P.ix(.source)) == 1 and m.state.slice_x4.source.load(.acquire) != null) {
                    room[0] = .{ .ticks = if (asked > 0) asked else s.time.meters.span(0, 4) };
                    return room[0..1];
                }
            }
            for (s.devices(i, &devices)) |id| {
                const m = s.patch.find(id) orelse continue;
                if (m.state == .motion and !m.off.load(.monotonic)) {
                    room[0] = .{ .ticks = if (asked > 0) asked else s.time.meters.span(0, 4) };
                    return room[0..1];
                }
            }
        }
    }
    return if (n == 0) error.NothingToExport else room[0..n];
}
/// Whether every track goes with the timeline, whatever the grid has. What plays is
/// what Play begins with.
fn along(s: *const Session) bool {
    return switch (s.bounce.what()) {
        .timeline, .loop => true,
        .playing => s.time.front and Timeline.returns(s),
        else => false,
    };
}
/// The whole bars of the longest clip that is heard.
fn longest(s: *const Session, scene: ?usize) ?i64 {
    var most: i64 = 0;
    for (s.strips.items, 0..) |*x, i| {
        if (x.under != 0 or x.channel.get(2) + x.channel.get(4) > 0 or s.drowned(i)) continue;
        const c = x.clips[scene orelse x.launched orelse continue] orelse continue;
        if (!c.recording()) most = @max(most, c.length());
    }
    return if (most == 0) null else if (scene != null and s.bounce.what() == .scenes) most else s.time.meters.ceil(most);
}
/// Where the last block of the timeline ends that is heard between two ticks, on all
/// tracks or only on those that the grid does not have.
fn lasts(s: *const Session, all: bool, from: i64, to: i64) ?i64 {
    var last: i64 = 0;
    for (s.strips.items, 0..) |*x, i| {
        if (x.under != 0 or x.channel.get(2) + x.channel.get(4) > 0 or s.drowned(i) or !all and !s.follows(i)) continue;
        for (x.line.items) |*b| if (b.end() > from and b.at < to) {
            last = @max(last, b.end());
        };
    }
    return if (last == 0) null else last;
}
/// Freeze the row changes into a tempo map before rendering. Durations,
/// scene markers and audio then all use the same clock, including on loops.
/// Empty rows have already been left out by plan(). Where a launched row would
/// not change the tempo, as with SynQ or with tempo changes on the timeline, the
/// rows keep the tempo that is heard.
fn sceneCourse(s: *const Session, parts: []const Part, points: *[Session.scenes]Tempo.Step) Tempo.Course {
    var base = s.engine.speed();
    if (!s.engine.rowsSetTempo()) return .{ .base = base };
    var at: i64 = 0;
    var n: usize = 0;
    for (parts) |p| {
        if (p.scene) |row| if (s.scene_settings[row].tempo) |bpm| {
            if (at == 0) {
                base = Tempo.clean(bpm);
            } else {
                points[n] = .{ .at = at, .bpm = bpm };
                n += 1;
            }
        };
        at += p.ticks;
    }
    return .{ .base = base, .steps = points[0..n] };
}

/// How many seconds the parts take, without what follows the last bar.
pub fn long(s: *const Session, parts: []const Part) f64 {
    if (parts.len == 0) return 0;
    var ticks: f64 = 0;
    for (parts) |p| ticks += @floatFromInt(p.ticks);
    if (parts[0].from) |from| {
        if (s.engine.measured.load(.monotonic) == 0) return s.engine.course().seconds(@floatFromInt(from), @as(f64, @floatFromInt(from)) + ticks);
    } else if (parts[0].scene != null and s.bounce.what() != .clip) {
        var points: [Session.scenes]Tempo.Step = undefined;
        return sceneCourse(s, parts, &points).seconds(0, ticks);
    }
    return ticks / Tempo.unit / s.engine.speed();
}

/// Main thread. The files get their names from the project as it is now.
pub fn create(io: std.Io, alloc: std.mem.Allocator, s: *Session, place: Place) !*Bounce {
    const j = try alloc.create(Bounce);
    errdefer alloc.destroy(j);
    j.* = .{ .io = io, .alloc = alloc, .arena = .init(alloc), .how = s.bounce, .engine = &s.engine, .outlet = .{ .taps = &.{} }, .place = place, .several = place.only == null and s.bounce.files() != .master };
    errdefer j.arena.deinit();
    const a = j.arena.allocator();
    j.parts = if (place.only) |x| blk: {
        j.room[0] = x.part;
        break :blk j.room[0..1];
    } else try plan(s, &j.room, place.bars);
    j.place = .{ .folder = try a.dupe(u8, place.folder), .name = try clean(a, place.name, 160), .end = try a.dupe(u8, place.end), .over = place.over, .only = place.only, .guess = place.guess };
    const what = j.how.what();
    if (what != .live) {
        j.copy = try Project.fork(alloc, s, @floatFromInt(j.how.rate()));
        j.engine = &j.copy.?.engine;
        if (s.engine.parallel_bounce) {
            if (j.engine.plans.getLastOrNull()) |plan_copy| plan_copy.prepareBounce();
        }
    }
    errdefer if (j.copy) |c| c.destroy();
    const from = j.copy orelse s;
    if (j.copy) |c| {
        c.time.loop.on = false;
        Timeline.begin(c, j.parts[0].from orelse 0);
        if (along(s)) c.backAll();
        if (j.parts[0].from == null) {
            if (place.only == null and j.parts[0].scene != null and what != .clip) {
                // Keep the signatures used by plan() to quantize each row.
                var points: [Session.scenes]Tempo.Step = undefined;
                const course = sceneCourse(s, j.parts, &points);
                c.time.tempos.clearRetainingCapacity();
                try c.time.tempos.appendSlice(alloc, course.steps);
                Timeline.setTempo(c, 0, course.base);
                try c.engine.chart(course.steps);
            } else {
                // An individual clip or the current mix keeps its heard BPM.
                Project.steady(c, if (place.only) |x| x.speed else s.engine.speed());
            }
            // The tempo of the copy is all there now. A row that is launched in it
            // must not bring its own once more: that would count again where the
            // rows keep the tempo that is heard.
            for (&c.scene_settings) |*x| x.tempo = null;
        }
        if (place.only) |x| c.open = .{ .strip = x.strip, .scene = x.part.scene orelse 0 };
    }
    if (what == .clip) {
        from.stopAll();
        if (j.parts[0].from != null) from.back(from.open.strip);
        // Whoever wants this clip wants to hear it, whatever it goes through.
        const way = from.path(from.open.strip);
        for (from.strips.items, 0..) |*x, i| if (way >> @intCast(i) & 1 != 0) for ([_]usize{ 2, 4 }) |k| x.channel.set(k, 0);
    }
    const master = place.only == null and j.how.files() != .stems;
    const stems = if (place.only) |x| try j.lonely(from, x.strip) else if (j.several) try j.apart(s, from) else &.{};
    if (!master and stems.len == 0) return error.Silent;
    const streams = try a.alloc(Stream, @intFromBool(master) + stems.len);
    var count: usize = @intFromBool(master);
    for (stems) |*x| count += x.from.items.len;
    const taps = try a.alloc(Outlet.Tap, count);
    // A disk may take a moment.
    const each = if (what == .live) 4 * @as(usize, @intFromFloat(from.engine.rate)) else 1 << 15;
    j.rings = try alloc.alloc(Pair, count * each);
    errdefer alloc.free(j.rings);
    @memset(j.rings, sig.both(0));
    for (taps, 0..) |*t, k| t.* = .{ .module = null, .ring = j.rings[k * each ..][0..each] };
    if (master) streams[0] = .{ .name = j.place.name, .stem = false, .taps = taps[0..1] };
    var at: usize = @intFromBool(master);
    for (streams[at..], stems) |*x, *y| {
        x.* = .{ .name = y.name, .stem = true, .taps = taps[at..][0..y.from.items.len] };
        for (x.taps, y.from.items) |*t, z| {
            t.module = z.module;
            t.output = z.output;
        }
        at += x.taps.len;
    }
    j.streams = streams;
    j.outlet = .{ .taps = taps, .bar = what == .live, .ticks = if (what == .live and j.how.get(.bars) > 0) @floatFromInt(s.time.meters.span(0, @intCast(j.how.get(.bars)))) else null, .bars = if (what == .live) @intCast(j.how.get(.bars)) else 0 };
    if (j.outlet.ticks) |ticks| j.expected = j.frameOf(@intFromFloat(ticks));
    if (j.copy) |c| {
        var ticks: i64 = 0;
        for (j.parts) |p| ticks += p.ticks;
        j.expected = j.frameOf(ticks) + j.tail();
        try j.warm(c);
    }
    // Nothing can fail from here on.
    for (taps) |*t| if (t.module) |m| {
        m.refs += 1;
    };
    return j;
}
/// Main thread. Ends the work first, whatever is left of it.
pub fn destroy(j: *Bounce) void {
    j.wish.store(.now, .monotonic);
    if (j.thread) |t| t.join();
    for (j.outlet.taps) |*t| if (t.module) |m| m.release();
    if (j.copy) |c| c.destroy();
    j.alloc.free(j.rings);
    j.arena.deinit();
    j.alloc.destroy(j);
}
/// A sound of the rack.
const Source = struct { module: *Module, output: u8 = 0 };
/// A file besides the master, and what is in it.
const Stem = struct { name: []const u8, from: std.ArrayList(Source) = .empty };
/// The only one: all that comes into the channel of a track.
fn lonely(j: *Bounce, from: *const Session, i: usize) ![]Stem {
    const a = j.arena.allocator();
    const all = try a.alloc(Stem, 1);
    all[0] = .{ .name = j.place.name };
    for (from.patch.cables.items) |c| if (!c.muted and c.to == from.strips.items[i].channel.id and c.input == 0) {
        try all[0].from.append(a, .{ .module = from.patch.find(c.from).?, .output = c.output });
    };
    return if (all[0].from.items.len == 0) error.Silent else all;
}
/// All of them, in the order of the tracks. No sound of a track is in two. `s` is the
/// song, and `from` is what plays.
fn apart(j: *Bounce, s: *const Session, from: *const Session) ![]Stem {
    const a = j.arena.allocator();
    var all: std.ArrayList(Stem) = .empty;
    const many = from.strips.items.len;
    switch (j.how.stems()) {
        // A track that goes through another one is in the file of that.
        .groups => for (0..many) |i| if (from.strips.items[i].under == 0 and !from.within(i) and !from.stifled(i)) {
            try all.append(a, .{ .name = try j.stemName(s, i) });
            try all.items[all.items.len - 1].from.append(a, .{ .module = from.strips.items[i].channel });
        },
        .tracks => for (0..many) |i| if (from.strips.items[i].under == 0) {
            var x = Stem{ .name = try j.stemName(s, i) };
            try single(a, from, i, &x.from);
            if (x.from.items.len > 0) try all.append(a, x);
        },
        .roles => {
            var files = std.EnumArray(Session.Stem, std.ArrayList(Source)).initFill(.empty);
            var done: Chain.Bits = 0;
            for (0..many) |i| if (from.strips.items[i].under == 0 and !from.within(i) and !from.stifled(i)) {
                const role = if (j.place.guess) together(from, i) else from.strips.items[i].stem;
                // As a whole, unless only its tracks say what they are.
                if (role != null or !j.place.guess and for (0..many) |k| {
                    if (k != i and from.strips.items[k].stem != null and from.path(k) & Session.bit(i) != 0) break false;
                } else true) {
                    try files.getPtr(role orelse .rest).append(a, .{ .module = from.strips.items[i].channel });
                    continue;
                }
                for (0..many) |k| if (from.path(k) & Session.bit(i) != 0 and done & Session.bit(k) == 0) {
                    done |= Session.bit(k);
                    try single(a, from, k, files.getPtr(from.strips.items[k].stem orelse if (j.place.guess) guess(from, k) else .rest));
                };
            };
            for (Apart.order) |role| if (files.get(role).items.len > 0) {
                const name = try std.fmt.allocPrint(a, "{s} {s}", .{ cut(j.place.name, 100), Apart.names.get(role) });
                try all.append(a, .{ .name = try clean(a, name, 160), .from = files.get(role) });
            };
        },
    }
    return all.items;
}
/// The role that a track and all that goes through it have in common, or null.
fn together(s: *const Session, i: usize) ?Session.Stem {
    if (s.strips.items[i].stem) |x| return x;
    var all: ?Session.Stem = null;
    var members = false;
    for (0..s.strips.items.len) |k| {
        if (k == i or s.path(k) & Session.bit(i) == 0) continue;
        members = true;
        const x = s.strips.items[k].stem orelse guess(s, k);
        if (all != null and all != x) return null;
        all = x;
    }
    return if (members) all else guess(s, i);
}
/// What a track seems to be, by what plays it and what it is called.
pub fn guess(s: *const Session, i: usize) Session.Stem {
    var devices: [Session.longest]u32 = undefined;
    for (s.instrument(i, &devices)) |id| {
        const m = s.patch.find(id) orelse continue;
        if (m.kind == .drums or m.kind == .wolf16 or Module.synthOf(m.kind) != null) return .drums;
    }
    var buf: [Label.room + 8]u8 = undefined;
    var lower: [Label.room + 8]u8 = undefined;
    const name = std.ascii.lowerString(&lower, s.called(i, &buf));
    // "808" is a bass as often as a drum machine, and a bass drum is a drum.
    for ([_]struct { Session.Stem, []const []const u8 }{
        .{ .drums, &.{ "drum", "kick", "snare", "hat", "perc", "clap", "tom", "cymbal", "beat" } },
        .{ .bass, &.{ "bass", "sub", "808" } },
        .{ .voice, &.{ "vocal", "voice", "vox", "choir", "sing" } },
    }) |x| for (x[1]) |word| if (starts(name, word)) return x[0];
    return .rest;
}
/// Whether a word of the text begins with this one, so that "atom" is no tom.
fn starts(text: []const u8, word: []const u8) bool {
    var at: usize = 0;
    while (std.mem.findPos(u8, text, at, word)) |k| : (at = k + 1) {
        if (k == 0 or !std.ascii.isAlphabetic(text[k - 1])) return true;
    }
    return false;
}
/// What a track has besides others that go through it: all of its sound, or what
/// comes in there from its own clips.
fn single(a: std.mem.Allocator, s: *const Session, i: usize, to: *std.ArrayList(Source)) !void {
    const x = &s.strips.items[i];
    if (for (0..s.strips.items.len) |k| {
        if (k != i and s.leads(k) & Session.bit(i) != 0) break false;
    } else true) return if (!s.stifled(i)) to.append(a, .{ .module = x.channel });
    if (x.channel.get(2) + x.channel.get(4) > 0 or s.stifled(i)) return;
    const first = s.head(i).id;
    for (s.patch.cables.items) |c| if (!c.muted and c.to == first and c.input == 0) {
        if (!try foreign(a, s, c.from, c.output)) try to.append(a, .{ .module = s.patch.find(c.from).?, .output = c.output });
    };
}
/// The sound of a track is in what comes out here.
fn foreign(a: std.mem.Allocator, s: *const Session, module: u32, output: u8) !bool {
    var seen: std.array_hash_map.Auto(u32, void) = .empty;
    try seen.put(a, module, {});
    var k: usize = 0;
    while (k < seen.count()) : (k += 1) {
        const id = seen.keys()[k];
        for (s.strips.items) |*x| if (x.channel.id == id) return k > 0 or output == 0;
        for (s.patch.cables.items) |c| if (!c.muted and c.to == id and Chain.carries(s.patch.find(id).?, c.input)) try seen.put(a, c.from, {});
    }
    return false;
}
/// The song, the number of the track and what it is called, and its clip if only
/// one plays and has a name of its own.
fn stemName(j: *Bounce, s: *const Session, i: usize) ![]const u8 {
    const a = j.arena.allocator();
    const x = &s.strips.items[i];
    var room: [Label.room + 8]u8 = undefined;
    const track = s.called(i, &room);
    const clip: ?*const Session.Slot = switch (j.how.what()) {
        .live => null,
        .clip => if (i == s.open.strip) s.opened() else null,
        else => if (j.parts.len > 1 or along(s)) null else if (j.parts[0].scene orelse x.launched) |scene| x.clips[scene] else null,
    };
    const name = if (clip) |c| (if (c.name.len > 0) c.name.text() else if (c.body == .sound) (if (c.body.sound.comp.first()) |y| y.name.text() else "") else "") else "";
    return clean(a, try std.fmt.allocPrint(a, "{s} {d:0>2} {s}{s}{s}", .{ cut(j.place.name, 100), s.nth(i), track, if (name.len > 0) " - " else "", name }), 220);
}
fn cut(text: []const u8, most: usize) []const u8 {
    if (text.len <= most) return text;
    var n = most;
    // Not in the middle of a letter.
    while (n > 0 and text[n] & 0xc0 == 0x80) n -= 1;
    return std.mem.trimEnd(u8, text[0..n], " ");
}
/// What may stand in the name of a file, and not more than fits.
pub fn clean(a: std.mem.Allocator, text: []const u8, most: usize) ![]const u8 {
    const all = try a.dupe(u8, cut(std.mem.trim(u8, text, " "), most));
    for (all) |*c| if (c.* == '/' or c.* == ':' or c.* < ' ') {
        c.* = '-';
    };
    if (all.len == 0) return "Untitled";
    // The Finder hides what begins with a dot.
    if (all[0] == '.') all[0] = '_';
    return all;
}
/// Some plug-ins start again as soon as they have been asked for a sound, or say
/// only then how late they are. That should be over before the song begins.
fn warm(j: *Bounce, c: *Session) !void {
    // What talks has its words before the first sample is written.
    @import("narrate.zig").now(c);
    const any = for (c.patch.modules.items) |m| {
        if (m.kind == .plugin and (m.state.plugin.core != null or m.state.plugin.worker != null)) break true;
    } else false;
    if (!any) return;
    j.slice = sig.block;
    for (0..50) |_| {
        c.engine.render(j.frames[0..sig.block]);
        try checkWorkers(c);
        _ = c.tend();
        for (c.patch.modules.items) |m| if (m.kind == .plugin and m.state.plugin.leave()) {
            _ = c.tend();
        };
    }
}

/// Main thread: the work begins, in a thread of its own.
pub fn start(j: *Bounce) !void {
    j.thread = try std.Thread.spawn(.{}, work, .{j});
}
/// Does all of it here and now. Not for a performance.
pub fn run(j: *Bounce) void {
    j.alone = true;
    j.work();
}
/// Main thread, several times a second.
pub fn tend(j: *Bounce) void {
    if (j.copy) |c| _ = c.tend();
}
/// Main thread. A performance ends with the bar if it is under way, and at once
/// if it is asked twice or stands still. An export stops, and nothing is left.
pub fn stop(j: *Bounce) void {
    const under_way = j.copy == null and j.outlet.runs.load(.acquire) and j.outlet.stopped.load(.acquire) == never;
    j.wish.store(if (under_way and j.wish.load(.monotonic) == .none) .bar else .now, .monotonic);
}
/// Main thread. Ends a performance right here, and lets go of the rack. The files
/// are still written.
pub fn halt(j: *Bounce) void {
    j.wish.store(.now, .monotonic);
    while (switch (j.state.load(.acquire)) {
        .waits, .plays => true,
        else => false,
    }) j.io.sleep(.fromMilliseconds(1), .awake) catch return;
}
/// The same, and waits for the files as well.
pub fn settle(j: *Bounce) void {
    j.halt();
    while (!j.over()) j.io.sleep(.fromMilliseconds(1), .awake) catch return;
}
/// Whether the thread is through with it, and `made` and `trouble` can be read.
pub fn over(j: *const Bounce) bool {
    return switch (j.state.load(.acquire)) {
        .waits, .plays, .writes => false,
        .done, .failed, .cancelled => true,
    };
}
pub fn live(j: *const Bounce) bool {
    return j.how.what() == .live;
}
/// Seconds of the performance so far.
pub fn time(j: *const Bounce) f64 {
    return @as(f64, @floatFromInt(@min(j.outlet.count.load(.monotonic), j.outlet.end.load(.monotonic)))) / j.engine.rate;
}

fn work(j: *Bounce) void {
    // Decaying echoes reach numbers so small that the processor slows down.
    const before = if (builtin.cpu.arch == .aarch64) asm volatile ("mrs %[v], fpcr"
        : [v] "=r" (-> u64),
    ) else 0;
    control(before | 1 << 24);
    defer control(before);
    j.state.store(if (j.whole()) .done else |e| blk: {
        j.clear(e);
        if (e == error.Cancelled) break :blk .cancelled;
        j.trouble = e;
        break :blk .failed;
    }, .release);
}
fn control(v: u64) void {
    if (builtin.cpu.arch == .aarch64) asm volatile ("msr fpcr, %[v]"
        :
        : [v] "r" (v),
    );
}
fn whole(j: *Bounce) !void {
    try j.open();
    try j.finish(if (j.copy != null) try j.perform() else try j.follow());
}
/// Makes the files for the floats, and the folders that they are in.
fn open(j: *Bounce) !void {
    const dir = std.Io.Dir.cwd();
    const a = j.arena.allocator();
    if (j.place.folder.len > 0) try dir.createDirPath(j.io, j.place.folder);
    j.folder = j.place.folder;
    if (j.several) for (1..10_000) |i| {
        const path = try j.join(j.place.folder, j.place.name, i, "", "");
        j.own = if (dir.createDir(j.io, path, .default_dir)) true else |e| if (e != error.PathAlreadyExists) return e else if (j.place.over) false else continue;
        j.folder = path;
        break;
    } else return error.PathAlreadyExists;
    for (j.streams) |*x| {
        for (1..10_000) |i| {
            const path = try j.join(j.folder, x.name, i, ".unfinished", "wav");
            x.file = dir.createFile(j.io, path, .{ .read = true, .exclusive = true }) catch |e| if (e == error.PathAlreadyExists) continue else return e;
            x.path = path;
            break;
        } else return error.PathAlreadyExists;
        try j.head(x);
    }
    try j.made.ensureTotalCapacity(a, j.streams.len);
}
/// The path of a file. From the second one on, a number tells them apart.
fn join(j: *Bounce, folder: []const u8, name: []const u8, i: usize, more: []const u8, end: []const u8) ![]const u8 {
    const a = j.arena.allocator();
    const number = if (i > 1) try std.fmt.allocPrint(a, " {d}", .{i}) else "";
    return std.fmt.allocPrint(a, "{s}{s}{s}{s}{s}{s}{s}", .{ folder, if (folder.len > 0) "/" else "", name, number, more, if (end.len > 0) "." else "", end });
}
/// What is there so far can always be played, whatever happens later.
fn head(j: *Bounce, x: *const Stream) !void {
    var buf: [front]u8 = undefined;
    try x.file.?.writePositionalAll(j.io, Writer.header(&buf, @intFromFloat(j.engine.rate), 32, x.frames, 0, true), 0);
}
/// Takes away what nobody wants. A performance does not come back, so it stays.
fn clear(j: *Bounce, why: anyerror) void {
    const dir = std.Io.Dir.cwd();
    const keeps = j.live() and why != error.Cancelled and why != error.Silent and j.state.load(.monotonic) != .waits;
    for (j.streams) |*x| if (x.file) |f| {
        f.close(j.io);
        x.file = null;
        if (!keeps) dir.deleteFile(j.io, x.path) catch {};
    };
    if (keeps) return;
    for (j.made.items) |m| dir.deleteFile(j.io, m.path) catch {};
    j.made.clearRetainingCapacity();
    if (j.own) dir.deleteDir(j.io, j.folder) catch {};
}

/// The frame of the song at which so many ticks have passed.
fn frameOf(j: *const Bounce, ticks: i64) u64 {
    const from = j.begins();
    return @intFromFloat(j.engine.course().seconds(from, from + @as(f64, @floatFromInt(ticks))) * j.engine.rate + 0.0001);
}
/// The place on the timeline that all of it begins with.
fn begins(j: *const Bounce) f64 {
    return (if (j.copy == null) j.engine.place() else null) orelse @floatFromInt(j.engine.start.load(.monotonic));
}
/// Frames after the song. Till it is quiet, that is only a guess.
fn tail(j: *const Bounce) u64 {
    const seconds = j.how.get(.tail);
    const rate: u64 = @intFromFloat(j.engine.rate);
    return if (seconds == Options.quiet) 3 * rate else @as(u64, @intCast(@max(0, seconds))) * rate;
}
/// Plays the copy from its first bar to its end, and tells how many frames of
/// that are wanted.
fn perform(j: *Bounce) !u64 {
    const e = j.engine;
    const o = &j.outlet;
    const rate: u64 = @intFromFloat(e.rate);
    var ticks: i64 = 0;
    for (j.parts) |p| ticks += p.ticks;
    const song = j.frameOf(ticks);
    if (song == 0) return error.NothingToExport;
    const after = j.tail();
    // Echoes from the end of a loop are heard at its beginning, so it goes round
    // for a while before that.
    const rounds = if (j.how.loops()) (8 * rate + song - 1) / song else 0;
    j.planned = song * (rounds + 1) + after;
    j.outline.fold.store(@intCast(Outline.step * (1 + (song + after) / (Outline.step * (Outline.room - 40)))), .monotonic);
    e.attach(o);
    defer e.detach(o);
    j.state.store(.plays, .release);
    j.put(0);
    e.playing.store(true, .release);
    for (0..rounds) |_| {
        try j.playSong();
        j.again();
    }
    o.begin();
    try j.playSong();
    if (j.how.get(.tail) == Options.quiet) {
        e.playing.store(false, .release);
        try j.drain(1);
        j.hush();
        while (true) {
            if (j.ended(song)) |end| return end;
            try j.play(j.slice);
        }
    }
    // What looks ahead in a loop already sees its beginning.
    if (rounds > 0) j.again() else e.playing.store(false, .release);
    o.end.store(song + after, .release);
    while (!o.over()) try j.play(j.slice);
    try j.drain(1);
    return song + after;
}
/// The next part waits for its bar. Before the first one, the song stands still.
fn put(j: *Bounce, k: usize) void {
    const c = j.copy.?;
    const scene = j.parts[k].scene orelse return;
    if (j.how.what() == .clip) c.launch(c.open) else c.launchScene(scene);
}
fn again(j: *Bounce) void {
    j.put(0);
    j.engine.rewind();
}
fn playSong(j: *Bounce) !void {
    var ticks: i64 = 0;
    var at: u64 = 0;
    for (j.parts, 1..) |p, next| {
        ticks += p.ticks;
        // In the middle of the last bar, the next scene can only begin after it.
        if (next < j.parts.len) {
            const last = j.copy.?.time.meters.at(ticks - 1);
            try j.playTo(&at, j.frameOf(last.start + @divFloor(ticks - last.start, 2)));
            j.put(next);
        }
        try j.playTo(&at, j.frameOf(ticks));
    }
}
fn playTo(j: *Bounce, at: *u64, to: u64) !void {
    while (at.* < to) {
        const n: usize = @intCast(@min(j.slice, to - at.*));
        try j.play(n);
        at.* += n;
    }
}
fn checkWorkers(s: *const Session) !void {
    for (s.patch.modules.items) |m| if (m.kind == .plugin) {
        if (m.state.plugin.worker) |w| if (w.failed.load(.acquire)) return error.PluginWorker;
    };
}
fn play(j: *Bounce, n: usize) !void {
    if (j.wish.load(.monotonic) == .now) return error.Cancelled;
    j.engine.render(j.frames[0..n]);
    try checkWorkers(j.copy.?);
    // A clip that says what comes after it is followed, as on the stage.
    _ = j.copy.?.follow();
    if (j.alone) _ = j.copy.?.tend();
    // One that starts again does so on the main thread, and the song waits.
    for (j.copy.?.patch.modules.items) |m| if (m.kind == .plugin) while (m.state.plugin.leave()) {
        if (j.wish.load(.monotonic) == .now) return error.Cancelled;
        if (j.alone) _ = j.copy.?.tend() else try j.io.sleep(.fromMilliseconds(1), .awake);
    };
    try j.drain(1 << 14);
    j.played += n;
    j.share.store(@intCast(@min(900, j.played * 900 / j.planned)), .monotonic);
}
/// Moves what has come in to the files, as soon as there is enough of it.
fn drain(j: *Bounce, least: usize) !void {
    for (j.streams) |*x| {
        var ready: u64 = never;
        for (x.taps) |*t| ready = @min(ready, t.given.load(.acquire));
        if (ready - x.frames < least) continue;
        while (true) {
            // As much as all of them have in one piece.
            var some = x.taps[0].next();
            for (x.taps[1..]) |*t| some.len = @min(some.len, t.next().len);
            if (some.len == 0) break;
            for (x.taps[1..]) |*t| for (some, t.next()[0..some.len]) |*v, w| {
                v.* += w;
            };
            j.measure(x, some);
            try x.file.?.writePositionalAll(j.io, std.mem.sliceAsBytes(some), front + 8 * x.frames);
            x.frames += some.len;
            for (x.taps) |*t| t.drop(some.len);
        }
        if (j.copy == null) try j.head(x);
    }
}
fn measure(j: *Bounce, x: *Stream, some: []Pair) void {
    var i: usize = 0;
    while (i < some.len) {
        const at = x.frames + i;
        const n: usize = @intCast(@min(some.len - i, Outline.step - at % Outline.step));
        var top: f32 = 0;
        for (some[i..][0..n], at + 1..) |*v, k| {
            // Neither endless nor no number at all.
            if (@reduce(.Or, v.* - v.* != sig.both(0))) v.* = sig.both(0);
            const now = @reduce(.Max, @abs(v.*));
            if (now > x.floor) x.loud = k;
            top = @max(top, now);
        }
        x.peak = @max(x.peak, top);
        j.outline.add(at, top);
        i += n;
    }
}
/// The song is over. From now on only what is louder than this counts.
fn hush(j: *Bounce) void {
    for (j.streams) |*x| x.floor = @max(silence, x.peak * 0.00025);
}
/// Where the sound has died away after the song has stopped at `at`, once it has.
/// An echo may take a bar to come back. What never ends is faded out.
fn ended(j: *Bounce, at: u64) ?u64 {
    const rate = j.engine.rate;
    const second: u64 = @intFromFloat(rate);
    var heard: u64 = never;
    var loud = at;
    for (j.streams) |*x| {
        heard = @min(heard, x.frames);
        loud = @max(loud, x.loud);
    }
    const bar: u64 = @intFromFloat(240 / j.engine.speed() * rate);
    if (heard >= loud + @max(5 * second / 2, bar)) {
        const end = if (loud == at) at else loud + second / 2;
        j.ending = @min(end - at, second / 2);
        return end;
    }
    if (heard < at + 20 * second) return null;
    j.ending = 3 * second;
    return at + 20 * second;
}

/// Takes along what sounds, until somebody ends it, all bars are there, or the
/// song has stopped and it is quiet.
fn follow(j: *Bounce) !u64 {
    const e = j.engine;
    const o = &j.outlet;
    e.attach(o);
    defer e.detach(o);
    var seen = e.frames.load(.monotonic);
    var still: usize = 0;
    var stopped: u64 = never;
    while (true) {
        try j.io.sleep(.fromMilliseconds(20), .awake);
        const done = o.over();
        try j.drain(if (done) 1 else 2048);
        if (done) break;
        const begun = o.runs.load(.acquire);
        if (begun) j.state.store(.plays, .release);
        const wish = j.wish.load(.monotonic);
        if (!begun and wish != .none) return error.Cancelled;
        const now = e.frames.load(.monotonic);
        still = if (now == seen) still + 1 else 0;
        seen = now;
        if (still == 100) {
            // Nobody asks for sound any more.
            if (!begun) return error.NoOutput;
            try j.drain(1);
            var least: u64 = never;
            for (j.streams) |*x| least = @min(least, x.frames);
            o.end.store(least, .release);
            break;
        }
        if (!begun or o.end.load(.monotonic) != never) continue;
        if (wish == .bar) o.enough.store(true, .release);
        const at = o.stopped.load(.acquire);
        if (wish == .now) {
            o.end.store(o.count.load(.acquire), .release);
        } else if (at != never) {
            if (j.how.get(.tail) != Options.quiet) {
                o.end.store(at + j.tail(), .release);
                continue;
            }
            if (at != stopped) j.hush();
            stopped = at;
            if (j.ended(at)) |end| o.end.store(end, .release);
        } else stopped = never;
    }
    if (o.lost.load(.monotonic)) j.trouble = error.SlowDisk;
    const end = o.end.load(.monotonic);
    return if (end == 0) error.Cancelled else end;
}

/// Makes what was asked for of the first frames of every file.
fn finish(j: *Bounce, total: u64) !void {
    j.state.store(.writes, .release);
    // One measure for the master, and one for all tracks, so that they still fit
    // together.
    var tops = [2]f32{ 0, 0 };
    for (j.streams) |*x| tops[@intFromBool(x.stem)] = @max(tops[@intFromBool(x.stem)], x.peak);
    if (@max(tops[0], tops[1]) < silence) return error.Silent;
    const level = j.how.get(.level);
    var gains = [2]f32{ 1, 1 };
    var held = [2]bool{ false, false };
    if (level != Options.same_level) for (&gains, &held, tops, 0..) |*gain, *less, top, k| if (top >= silence) {
        const want: f32 = @floatFromInt(level);
        if (level > Options.loudest) {
            gain.* = linear(want) / top;
            continue;
        }
        const m = try j.listen(k == 1, total);
        if (m.integrated() <= -70) continue;
        gain.* = linear(want - m.integrated());
        // A file of a single track may go higher than all of them together.
        const most = linear(Options.ceiling) / @max(top, m.peak);
        less.* = gain.* > most * 1.0001;
        gain.* = @min(gain.*, most);
    };
    for (j.streams, 0..) |*x, i| {
        // Nobody needs a file without sound.
        const k = @intFromBool(x.stem);
        if (x.peak >= silence) try j.convert(x, total, gains[k], held[k], i);
        x.file.?.close(j.io);
        x.file = null;
        std.Io.Dir.cwd().deleteFile(j.io, x.path) catch {};
    }
    j.share.store(1000, .monotonic);
}
fn linear(db: f32) f32 {
    return std.math.pow(f32, 10, db / 20);
}
/// How much of a frame is left where the file begins and ends.
fn fades(j: *const Bounce, k: u64, total: u64) f32 {
    const rate: u64 = @intFromFloat(j.engine.rate);
    const in: u64 = if (j.how.loops()) 0 else @as(u64, @intCast(j.how.get(.fade_in))) * rate / 1000;
    const out: u64 = if (j.how.loops()) 0 else @as(u64, @intCast(j.how.get(.fade_out))) * rate / 1000;
    return ramp(k, in) * ramp(total - k, out) * ramp(total - k, j.ending);
}
/// How loud the master will be, or all of the tracks together.
fn listen(j: *Bounce, stems: bool, total: u64) !*Meter {
    const m = try j.arena.allocator().create(Meter);
    m.* = .init(@floatCast(j.engine.rate));
    const more = try j.arena.allocator().alloc(Pair, buffer);
    var at: u64 = 0;
    while (at < total) {
        if (!j.live() and j.wish.load(.monotonic) == .now) return error.Cancelled;
        const some = j.frames[0..@intCast(@min(buffer, total - at))];
        @memset(some, sig.both(0));
        for (j.streams) |*x| if (x.stem == stems) {
            const bytes = std.mem.sliceAsBytes(more[0..some.len]);
            if (try x.file.?.readPositionalAll(j.io, bytes, front + 8 * at) != bytes.len) return error.Unexpected;
            for (some, more[0..some.len]) |*v, w| v.* += w;
        };
        for (some, at..) |v, k| _ = m.next(v * sig.both(j.fades(k, total)));
        at += some.len;
    }
    m.end();
    return m;
}
fn convert(j: *Bounce, x: *const Stream, total: u64, gain: f32, held: bool, i: usize) !void {
    const dir = std.Io.Dir.cwd();
    const format = j.how.format();
    const end = if (j.place.end.len > 0) j.place.end else format.extension();
    const rate: u32 = @intFromFloat(j.engine.rate);
    var marks: std.ArrayList(Writer.Mark) = .empty;
    const spec = Writer.Spec{ .format = format, .bits = j.how.bits(), .rate = rate, .frames = total, .dither = j.how.get(.dither) == 1, .tags = if (j.how.get(.tags) == 1) .{ .title = x.name, .tempo = j.engine.speed(), .beats = (j.engine.course().later(j.begins(), @as(f64, @floatFromInt(total)) / j.engine.rate) - j.begins()) / 960, .loop = j.how.loops(), .marks = try j.places(&marks, total) } else null };
    const path = try j.join(j.folder, x.name, 1, ".writing", end);
    const m = try j.arena.allocator().create(Meter);
    m.* = .init(@floatCast(j.engine.rate));
    const w = try Writer.create(j.io, j.alloc, path, spec);
    {
        errdefer w.abandon();
        var at: u64 = 0;
        while (at < total) {
            if (!j.live() and j.wish.load(.monotonic) == .now) return error.Cancelled;
            const some = j.frames[0..@intCast(@min(buffer, total - at))];
            const bytes = std.mem.sliceAsBytes(some);
            if (try x.file.?.readPositionalAll(j.io, bytes, front + 8 * at) != bytes.len) return error.Unexpected;
            for (some, at..) |*v, k| {
                v.* *= sig.both(gain * j.fades(k, total));
                _ = m.next(v.*);
            }
            try w.put(some);
            at += some.len;
            j.share.store(@intCast(900 + 100 * (i * total + at) / (j.streams.len * total)), .monotonic);
        }
    }
    m.end();
    errdefer dir.deleteFile(j.io, path) catch {};
    try w.finish();
    for (1..10_000) |n| {
        const to = try j.join(j.folder, x.name, n, "", end);
        if (j.place.over) try dir.rename(path, dir, to, j.io) else Writer.settle(j.io, path, to) catch |e| if (e == error.PathAlreadyExists) continue else return e;
        j.made.appendAssumeCapacity(.{ .path = to, .seconds = @as(f64, @floatFromInt(total)) / j.engine.rate, .peak = x.peak * gain, .loudness = m.integrated(), .above = 20 * @log10(@max(m.peak, 1e-6)), .held = held });
        return;
    }
    return error.PathAlreadyExists;
}
/// From silence to all of it, without an edge at either end.
fn ramp(k: u64, n: u64) f32 {
    if (k >= n) return 1;
    return 0.5 - 0.5 * @cos(std.math.pi * @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(n)));
}
/// Where each scene begins or a mark of the timeline is, and where the song ends.
fn places(j: *Bounce, marks: *std.ArrayList(Writer.Mark), total: u64) ![]const Writer.Mark {
    const a = j.arena.allocator();
    var ticks: i64 = 0;
    for (j.parts) |p| {
        if (j.how.what() == .scenes) try marks.append(a, .{ .at = j.frameOf(ticks), .name = try std.fmt.allocPrint(a, "Scene {d}", .{p.scene.? + 1}) });
        if (p.from) |from| if (j.how.what() != .clip) for (j.copy.?.time.marks.items, 0..) |*m, i| if (m.at >= from and m.at < from + p.ticks) {
            var number: [8]u8 = undefined;
            try marks.append(a, .{ .at = j.frameOf(ticks + m.at - from), .name = try a.dupe(u8, Timeline.markName(j.copy.?, i, &number)) });
        };
        ticks += p.ticks;
    }
    const song = j.frameOf(ticks);
    if (ticks > 0 and song < total) try marks.append(a, .{ .at = song, .name = "End" });
    return marks.items;
}
