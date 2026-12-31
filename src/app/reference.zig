//! A finished record beside the mix: it is loaded and measured, heard in place of
//! the mix at the same loudness, and compared with it, as a whole and by voice,
//! drums, bass and the rest.
//!
//! The mix is rendered by the exporter into a folder of its own, which goes again.
//! The record is taken apart by Watershed, if that is there. A thread does the
//! measuring. The main thread makes, tends and frees, and nothing here changes the
//! song.
const std = @import("std");
const Watershed = @import("watershed");
const Session = @import("session.zig");
const Bounce = @import("bounce.zig");
const Apart = @import("apart.zig");
const Profile = @import("profile.zig");
const Advice = @import("advice.zig");
const read = @import("sound.zig");
const Room = @import("../rack/room.zig");
const Sound = @import("../rack/module.zig").Tape.Sound;
const Pair = @import("../rack/signal.zig").Pair;
const Dir = std.Io.Dir;
const Reference = @This();

pub const Stage = enum { empty, loading, ready, rendering, measuring };
/// Why the parts are not compared, if they are not.
pub const Missing = enum { nothing, no_network, old_system, failed };

/// What the thread works on, and what comes of it.
const Job = struct {
    io: std.Io,
    alloc: std.mem.Allocator,
    thread: ?std.Thread = null,
    finished: std.atomic.Value(bool) = .init(false),
    watch: Watershed.Watch = .{},
    trouble: ?anyerror = null,
    kind: union(enum) {
        load: struct { path: []u8, record: ?*Sound = null, profile: Profile = .{} },
        measure: Measure,
    },
};
const Measure = struct {
    /// What the exporter made: the master, and the parts that have sound.
    master: []const u8 = "",
    part: [Advice.parts][]const u8 = @splat(""),
    /// The record, if its parts are not known yet.
    record: ?*Sound,
    network: ?Apart.Network,
    mix: Advice.Side = .{},
    their: [Advice.parts]?Profile = @splat(null),
    missing: Missing = .nothing,
};

io: std.Io,
alloc: std.mem.Allocator,
job: ?*Job = null,
bounce: ?*Bounce = null,
/// Where the mix is rendered to. Set before `compare`.
scratch: []u8 = &.{},
network: ?Apart.Network = null,
record: ?*Sound = null,
path: []u8 = &.{},
theirs: Advice.Side = .{},
/// Whether their parts have been looked for.
split: bool = false,
missing: Missing = .nothing,
mine: ?Advice.Side = null,
findings: Advice.Findings = .{},
trouble: ?anyerror = null,
/// The audio thread reads the one that was published last.
decks: [2]Room.Deck = undefined,
deck: u1 = 0,
/// How much the record is turned up or down, in dB, and whether that is all it
/// would take. It is not, where its peaks would go over full scale.
gain: f32 = 0,
matched: bool = false,

pub fn init(io: std.Io, alloc: std.mem.Allocator) Reference {
    return .{ .io = io, .alloc = alloc };
}
/// Waits for what is under way, and takes the record out of the room.
pub fn deinit(r: *Reference, room: *Room) void {
    r.clear(room);
    r.alloc.free(r.scratch);
    r.* = undefined;
}
/// Back to nothing.
pub fn clear(r: *Reference, room: *Room) void {
    r.stop();
    room.other.store(false, .monotonic);
    room.play(r.io, null);
    if (r.record) |x| x.release();
    r.record = null;
    r.alloc.free(r.path);
    r.path = &.{};
    r.theirs = .{};
    r.split = false;
    r.missing = .nothing;
    r.mine = null;
    r.findings = .{};
    r.trouble = null;
    r.matched = false;
    r.gain = 0;
}
/// Ends what is under way. Nothing comes of it.
pub fn stop(r: *Reference) void {
    if (r.bounce) |b| {
        b.destroy();
        r.bounce = null;
        r.sweep();
    }
    const j = r.job orelse return;
    j.watch.enough.store(true, .monotonic);
    r.join(j);
    if (j.kind == .measure) r.sweep();
    r.drop(j);
}
fn join(_: *Reference, j: *Job) void {
    if (j.thread) |t| t.join();
    j.thread = null;
}
fn drop(r: *Reference, j: *Job) void {
    switch (j.kind) {
        .load => |*x| {
            r.alloc.free(x.path);
            if (x.record) |s| s.release();
        },
        .measure => |*x| {
            if (x.record) |s| s.release();
            r.alloc.free(x.master);
            for (x.part) |p| r.alloc.free(p);
        },
    }
    r.alloc.destroy(j);
    r.job = null;
}
/// Takes away what was rendered.
fn sweep(r: *Reference) void {
    if (r.scratch.len > 0) Dir.cwd().deleteTree(r.io, r.scratch) catch {};
}
/// The folder that the mix is rendered into. It is emptied and removed after use,
/// so it must be one that holds nothing else.
pub fn workIn(r: *Reference, folder: []const u8) !void {
    const to = try std.fmt.allocPrint(r.alloc, "{s}/Comparing", .{folder});
    r.alloc.free(r.scratch);
    r.scratch = to;
}

pub fn stage(r: *const Reference) Stage {
    if (r.bounce != null) return .rendering;
    const j = r.job orelse return if (r.record == null) .empty else .ready;
    return if (j.kind == .load) .loading else .measuring;
}
/// What the record is called.
pub fn title(r: *const Reference) []const u8 {
    return std.fs.path.stem(r.path);
}
pub fn load(r: *Reference, room: *Room, path: []const u8) !void {
    r.stop();
    const own = try r.alloc.dupe(u8, path);
    errdefer r.alloc.free(own);
    const j = try r.alloc.create(Job);
    errdefer r.alloc.destroy(j);
    j.* = .{ .io = r.io, .alloc = r.alloc, .kind = .{ .load = .{ .path = own } } };
    j.thread = try std.Thread.spawn(.{}, work, .{j});
    r.clear(room);
    r.job = j;
}

/// Renders the mix as it is now, and measures it against the record.
pub fn compare(r: *Reference, s: *Session) !void {
    if (r.record == null) return error.NoReference;
    if (r.stage() != .ready) return error.Busy;
    std.debug.assert(r.scratch.len > 0);
    r.trouble = null;
    r.sweep();
    const kept = s.bounce;
    defer s.bounce = kept;
    s.bounce = .{};
    const o = &s.bounce;
    const rate: i32 = @intFromFloat(s.engine.rate);
    _ = o.set(.rate, rate);
    _ = o.set(.files, @backingInt(Bounce.Options.Files.both));
    _ = o.set(.stems, @backingInt(Bounce.Options.Stems.roles));
    _ = o.set(.bits, 32);
    _ = o.set(.tail, 0);
    _ = o.set(.tags, 0);
    _ = o.set(.what, @backingInt(Bounce.Options.What.timeline));
    const place = Bounce.Place{ .folder = r.scratch, .name = "Mix", .guess = true };
    const b = Bounce.create(r.io, r.alloc, s, place) catch |e| blk: {
        if (e != error.NothingToExport) return e;
        _ = o.set(.what, @backingInt(Bounce.Options.What.playing));
        break :blk try Bounce.create(r.io, r.alloc, s, place);
    };
    errdefer b.destroy();
    try b.start();
    r.bounce = b;
}

/// Main thread, again and again. True if there is something new to see.
pub fn tick(r: *Reference) bool {
    if (r.bounce) |b| {
        b.tend();
        if (!b.over()) return true;
        r.bounce = null;
        defer b.destroy();
        r.measure(b) catch |e| {
            r.trouble = e;
            r.sweep();
        };
        return true;
    }
    const j = r.job orelse return false;
    if (!j.finished.load(.acquire)) return j.kind == .measure;
    r.join(j);
    defer r.drop(j);
    switch (j.kind) {
        .load => |*x| {
            if (j.trouble) |e| {
                r.trouble = e;
            } else {
                r.record = x.record;
                x.record = null;
                r.path = x.path;
                x.path = &.{};
                r.theirs = .{ .whole = x.profile };
            }
        },
        .measure => |*x| {
            r.sweep();
            if (j.trouble) |e| {
                r.trouble = e;
                return true;
            }
            if (x.record != null) {
                r.theirs.part = x.their;
                r.missing = x.missing;
                // Without a network it may be there the next time.
                r.split = x.missing == .nothing;
            }
            r.mine = x.mix;
            r.findings = Advice.compare(&r.mine.?, &r.theirs);
        },
    }
    return true;
}
/// The exporter is done: what it made goes to the thread.
fn measure(r: *Reference, b: *Bounce) !void {
    if (b.trouble) |e| return e;
    const j = try r.alloc.create(Job);
    j.* = .{ .io = r.io, .alloc = r.alloc, .kind = .{ .measure = .{ .record = null, .network = if (r.split) null else r.network } } };
    r.job = j;
    errdefer r.drop(j);
    const x = &j.kind.measure;
    for (b.made.items) |made| {
        const name = std.fs.path.stem(made.path);
        const into = for (Apart.order, 0..) |role, i| {
            const end = Apart.names.get(role);
            if (name.len > end.len and std.mem.endsWith(u8, name, end) and name[name.len - end.len - 1] == ' ') break &x.part[i];
        } else &x.master;
        std.debug.assert(into.len == 0);
        into.* = try r.alloc.dupe(u8, made.path);
    }
    if (x.master.len == 0) return error.Silent;
    if (!r.split) {
        r.record.?.refs += 1;
        x.record = r.record;
    }
    j.thread = try std.Thread.spawn(.{}, work, .{j});
}

fn work(j: *Job) void {
    (switch (j.kind) {
        .load => loadNow(j),
        .measure => measureNow(j),
    }) catch |e| {
        j.trouble = e;
    };
    j.finished.store(true, .release);
}
fn loadNow(j: *Job) !void {
    const x = &j.kind.load;
    x.record = try read.open(j.alloc, x.path);
    x.profile = try Profile.of(j.alloc, x.record.?.frames, x.record.?.rate);
    if (!x.profile.sounds()) return error.NothingHeard;
}
fn measureNow(j: *Job) !void {
    const x = &j.kind.measure;
    const whole = try read.open(j.alloc, x.master);
    defer whole.release();
    x.mix.whole = try Profile.of(j.alloc, whole.frames, whole.rate);
    if (!x.mix.whole.sounds()) return error.Silent;
    // The parts before the master, all together: what each of them is loud against.
    var sum: []Pair = &.{};
    defer j.alloc.free(sum);
    for (x.part, 0..) |path, i| {
        if (path.len == 0) continue;
        const part = try read.open(j.alloc, path);
        defer part.release();
        x.mix.part[i] = try Profile.of(j.alloc, part.frames, part.rate);
        if (part.frames.len > sum.len) {
            const more = try j.alloc.realloc(sum, part.frames.len);
            @memset(more[sum.len..], @splat(0));
            sum = more;
        }
        for (part.frames, sum[0..part.frames.len]) |a, *to| to.* += a;
    }
    if (sum.len > 0) x.mix.base = (try Profile.of(j.alloc, sum, whole.rate)).integrated;
    takeApart(j) catch |e| switch (e) {
        error.Enough, error.OutOfMemory => return e,
        error.NoNetwork => x.missing = .no_network,
        error.OldSystem => x.missing = .old_system,
        else => x.missing = .failed,
    };
}
/// The record in its parts, each measured.
fn takeApart(j: *Job) !void {
    const x = &j.kind.measure;
    const record = x.record orelse return;
    const network = x.network orelse return error.NoNetwork;
    if (!try network.here(j.io, network.folder)) return error.NoNetwork;
    var to: [Watershed.count][]Pair = @splat(&.{});
    defer for (to) |one| j.alloc.free(one);
    for (&to) |*one| one.* = try j.alloc.alloc(Pair, record.frames.len);
    const got = try network.run(j.io, j.alloc, network.folder, .{ .whole = record.frames, .rate = record.rate, .from = 0 }, &to, .full, &j.watch);
    for (to, std.enums.values(Watershed.Stream)) |one, stream| {
        if (!got.contains(stream)) continue;
        const i = for (Apart.order, 0..) |role, i| {
            if (std.mem.eql(u8, @tagName(role), @tagName(stream))) break i;
        } else unreachable;
        x.their[i] = try Profile.of(j.alloc, one, record.rate);
    }
}
/// Thousandths of the taking apart, which is what takes long.
pub fn share(r: *const Reference) u32 {
    return if (r.job) |j| j.watch.share.load(.monotonic) else 0;
}

/// Hears the record in place of the mix, or the mix again. `heard` is how loud the
/// mix is at the master right now, if that is known.
pub fn flip(r: *Reference, room: *Room, heard: ?f32) void {
    if (r.record == null) return;
    const on = !room.other.load(.monotonic);
    if (on) r.level(room, heard);
    room.other.store(on, .monotonic);
}
/// The record is brought to the loudness of the mix: as last compared, else as
/// heard at the master, else to the usual level of a stream.
pub fn level(r: *Reference, room: *Room, heard: ?f32) void {
    const record = r.record orelse return;
    const mix: f32 = if (r.mine) |*m| m.whole.integrated else if (heard) |x| if (x > -70) x else -14 else -14;
    const wanted = mix - r.theirs.whole.integrated;
    const most = @max(0, -0.1 - r.theirs.whole.peak);
    const db = @min(wanted, most);
    const same = room.record.load(.monotonic) != null and @abs(db - r.gain) < 0.05;
    r.matched = wanted <= most + 0.05;
    if (same) return;
    r.gain = db;
    r.deck ^= 1;
    r.decks[r.deck] = .{ .frames = record.frames, .rate = record.rate, .gain = std.math.pow(f32, 10, db / 20) };
    room.play(r.io, &r.decks[r.deck]);
}
