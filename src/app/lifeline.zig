//! The last state of the song, for the day when the program or the computer stops
//! in the middle of somebody's work. The versions are minutes apart, and this is
//! seconds behind. It is one file that is written over again and again, on a thread
//! of its own, and it goes as soon as the song is saved or properly left. Whatever
//! is still there at the next start becomes a version. Main thread only.
const std = @import("std");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Dir = std.Io.Dir;
const Lifeline = @This();

/// Seconds after a change, so that what somebody does in one go is written once.
const soon = 5;
/// Seconds from one time to the next, at least and at most.
pub const least = 30;
pub const most = 300;
/// Large songs are written less often. No disk gets more bytes than that in a second,
/// except for the first of these times.
const pace = 1_000_000;
/// The main thread gives a thousandth of its time at most.
const share = 1000;

/// Without a file nothing is written.
path: []const u8 = "",
io: std.Io = undefined,
job: ?*Job = null,
/// When something changed that is not in the file yet, in seconds.
since: ?i64 = null,
/// When it was written last, and how long it rests after that.
wrote: ?i64 = null,
rest: i64 = least,
/// What is in the file, as a number that is the same if nothing has changed.
known: u64 = 0,
/// There is a file.
there: bool = false,
/// The plug-ins were not asked for their state, because the song played.
thin: bool = false,
/// Why it could not be written, until somebody has said so. And that is said once.
trouble: ?anyerror = null,
failed: bool = false,

const Job = struct {
    draft: Project.Draft,
    io: std.Io,
    path: []const u8,
    /// The song as it is in its own file, and what is in this one.
    saved: u64,
    known: u64,
    now: u64 = 0,
    there: bool,
    size: usize = 0,
    trouble: ?anyerror = null,
    over: std.atomic.Value(bool) = .init(false),
    thread: ?std.Thread = null,
    const heap = std.heap.smp_allocator;

    fn run(j: *Job) void {
        j.act() catch |e| {
            j.trouble = e;
        };
        j.over.store(true, .release);
    }
    fn act(j: *Job) !void {
        j.now = try j.draft.essence(heap);
        if (j.now == j.known and j.there) return;
        // Somebody has taken everything back.
        if (j.now == j.saved) {
            if (j.there) Dir.cwd().deleteFile(j.io, j.path) catch |e| if (e != error.FileNotFound) return e;
            j.there = false;
            return;
        }
        const text = try j.draft.text(heap);
        defer heap.free(text);
        if (std.fs.path.dirname(j.path)) |folder| try Dir.cwd().createDirPath(j.io, folder);
        try Project.save(j.io, heap, j.path, text);
        j.size = text.len;
        j.there = true;
    }
};

/// The path has to stay.
pub fn setup(l: *Lifeline, io: std.Io, path: []const u8) void {
    l.* = .{ .io = io, .path = path };
}
/// Somebody has changed the song.
pub fn touch(l: *Lifeline, now: i64) void {
    if (l.since == null) l.since = now;
}
/// Something is over that cannot be done again, like a take. It is written at once.
pub fn hurry(l: *Lifeline, now: i64) void {
    l.since = now - soon;
    l.wrote = null;
}
/// Called again and again. `saved` is the song as it is in its own file. `plays`
/// while nobody should disturb the plug-ins.
pub fn tick(l: *Lifeline, s: *Session, saved: u64, now: i64, plays: bool) void {
    if (l.path.len == 0) return;
    if (l.job) |j| {
        if (!j.over.load(.acquire)) return;
        l.take(now);
    }
    if (l.thin and !plays) {
        l.thin = false;
        l.touch(now);
    }
    var since = l.since orelse return;
    // Somebody has set the clock back.
    if (since > now) since = now;
    if (l.wrote) |x| if (x > now) {
        l.wrote = now;
    };
    l.since = since;
    if (now < since + soon) return;
    if (l.wrote) |x| if (now < x + l.rest) return;
    l.begin(s, saved, now, plays) catch |e| l.fail(e, now);
}
fn begin(l: *Lifeline, s: *Session, saved: u64, now: i64, plays: bool) !void {
    const clock = std.Io.Timestamp.now(l.io, .awake);
    var draft = try if (plays) Project.Draft.quiet(Job.heap, s) else Project.Draft.init(Job.heap, s);
    const j = Job.heap.create(Job) catch |e| {
        draft.deinit();
        return e;
    };
    j.* = .{ .draft = draft, .io = l.io, .path = l.path, .saved = saved, .known = l.known, .there = l.there };
    l.rest = std.math.clamp(@divTrunc(clock.durationTo(.now(l.io, .awake)).toMilliseconds() * share, 1000), least, most);
    l.job = j;
    l.since = null;
    l.wrote = now;
    if (plays) for (s.patch.modules.items) |m| {
        if (m.kind == .plugin) l.thin = true;
    };
    // Without a thread it takes its time here.
    j.thread = std.Thread.spawn(.{}, Job.run, .{j}) catch return j.run();
}
/// Takes over what the thread has done.
fn take(l: *Lifeline, now: i64) void {
    const j = l.job.?;
    l.job = null;
    if (j.thread) |t| t.join();
    defer {
        j.draft.deinit();
        Job.heap.destroy(j);
    }
    l.there = j.there;
    if (j.trouble) |e| return l.fail(e, now);
    l.known = j.now;
    l.failed = false;
    l.rest = std.math.clamp(@max(l.rest, @as(i64, @intCast(j.size / pace))), least, most);
}
fn fail(l: *Lifeline, e: anyerror, now: i64) void {
    if (!l.failed) l.trouble = e;
    l.failed = true;
    l.known = 0;
    l.touch(now);
    l.wrote = now;
    l.rest = @max(l.rest, 2 * least);
}
/// Waits until nothing is written any more.
pub fn finish(l: *Lifeline) void {
    if (l.job == null) return;
    l.take(l.wrote orelse 0);
}
/// The song is saved or left, and nobody needs this any more.
pub fn drop(l: *Lifeline) void {
    l.finish();
    if (l.there) Dir.cwd().deleteFile(l.io, l.path) catch {};
    l.* = .{ .io = l.io, .path = l.path };
}
