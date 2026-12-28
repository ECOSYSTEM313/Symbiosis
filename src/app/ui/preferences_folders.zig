//! Drive availability for Settings. A superseded check can still be inside an
//! OS call. Keep one spare slot and coalesce further edits into the latest list.
const std = @import("std");
const Locations = @import("../locations.zig");
const Folders = @This();
const Atomic = std.atomic.Value;
const heap = std.heap.smp_allocator;

pub const State = enum { checking, connected, unavailable, unknown };

rows: [Locations.most]State = @splat(.unknown),
pending: ?Locations.Kind = null,
jobs: [2]?*Job = @splat(null),

pub fn request(f: *Folders, kind: ?Locations.Kind) void {
    for (f.jobs) |job| if (job) |j| j.cancelled.store(true, .release);
    f.pending = kind;
    f.rows = @splat(if (kind == null) .unknown else .checking);
}

pub fn deinit(f: *Folders) void {
    f.request(null);
    for (&f.jobs) |*slot| {
        if (slot.*) |j| j.release();
        slot.* = null;
    }
}

/// Only the UI reads the list, schedules checks and writes the displayed rows.
/// A worker publishes a prefix as it goes so an unreachable drive does not
/// delay earlier results.
pub fn tick(f: *Folders, locations: *const Locations) !bool {
    var changed = false;
    for (&f.jobs) |*slot| {
        const j = slot.* orelse continue;
        const done = j.references.load(.acquire) == 1;
        if (!j.cancelled.load(.acquire)) {
            const ready = j.completed.load(.acquire);
            if (ready > j.shown) {
                @memcpy(f.rows[j.shown..ready], j.results[j.shown..ready]);
                j.shown = ready;
                changed = true;
            }
        }
        if (done) {
            j.release();
            slot.* = null;
        }
    }
    const kind = f.pending orelse return changed;
    for (&f.jobs) |*slot| {
        if (slot.* != null) continue;
        f.pending = null;
        const roots = locations.paths(kind);
        if (roots.len != 0) slot.* = Job.start(roots) catch |err| {
            f.rows = @splat(.unknown);
            return err;
        };
        break;
    }
    return changed;
}

// The UI and the worker each own one reference. Neither the paths, allocator
// nor I/O context depend on the lifetime of a window or project.
const Job = struct {
    arena: std.heap.ArenaAllocator = .init(heap),
    paths: []const []const u8 = &.{},
    references: Atomic(u8) = .init(2),
    cancelled: Atomic(bool) = .init(false),
    completed: Atomic(usize) = .init(0),
    results: [Locations.most]State = undefined,
    shown: usize = 0,

    fn start(roots: []const []const u8) !*Job {
        const j = try heap.create(Job);
        errdefer heap.destroy(j);
        j.* = .{};
        errdefer j.arena.deinit();
        const a = j.arena.allocator();
        const paths = try a.alloc([]const u8, roots.len);
        for (paths, roots) |*to, from| to.* = try a.dupe(u8, from);
        j.paths = paths;
        const thread = try std.Thread.spawn(.{}, run, .{j});
        thread.detach();
        return j;
    }

    fn release(j: *Job) void {
        if (j.references.fetchSub(1, .acq_rel) == 1) {
            j.arena.deinit();
            heap.destroy(j);
        }
    }

    fn run(j: *Job) void {
        defer j.release();
        var threaded: std.Io.Threaded = .init_single_threaded;
        const io = threaded.io();
        for (j.paths, 0..) |path, i| {
            if (j.cancelled.load(.acquire)) return;
            j.results[i] = if (Locations.available(io, path)) .connected else .unavailable;
            j.completed.store(i + 1, .release);
        }
    }
};

test "preferences publish finished folders, coalesce changes and drop both workers without waiting" {
    // Stand in for two blocked OS calls so the exact order of completions is
    // independent of the scheduler. Hold the worker references until the end.
    const expect = std.testing.expect;
    const equal = std.testing.expectEqual;
    const first = try heap.create(Job);
    first.* = .{};
    defer first.release();
    var checks: Folders = .{};
    checks.jobs[0] = first;
    defer checks.deinit();
    var locations: Locations = .{};
    checks.rows = @splat(.checking);
    first.results[0] = .connected;
    first.completed.store(1, .release);
    try expect(try checks.tick(&locations));
    try equal(.connected, checks.rows[0]);
    try equal(.checking, checks.rows[1]);

    checks.request(.dj);
    const second = try heap.create(Job);
    second.* = .{};
    defer second.release();
    checks.jobs[1] = second;
    checks.pending = null;
    first.results[1] = .unavailable;
    first.completed.store(2, .release);
    try expect(!try checks.tick(&locations));
    try equal(.checking, checks.rows[1]);
    try expect(first.cancelled.load(.acquire));

    for (0..16) |_| {
        checks.request(.drums);
        checks.request(.plugins);
        try expect(!try checks.tick(&locations));
        try equal(.plugins, checks.pending.?);
        try expect(checks.jobs[0] == first and checks.jobs[1] == second);
    }
    checks.deinit();
    try expect(checks.pending == null and checks.jobs[0] == null and checks.jobs[1] == null);
    for ([_]*Job{ first, second }) |job| {
        try expect(job.cancelled.load(.acquire));
        try equal(1, job.references.load(.acquire));
    }
}
