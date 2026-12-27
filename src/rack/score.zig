//! What a track plays from the timeline: clips one after the other, each for a
//! while. The main thread makes a new list after every change, and from then on
//! nobody touches it. The audio thread hands back the lists that it is done with,
//! for only the main thread frees memory.
const std = @import("std");
const sig = @import("signal.zig");
const Atomic = std.atomic.Value;
/// Ticks. Larger than any rounding, much smaller than a frame.
const epsilon = 0.000001;

pub fn Score(comptime Clip: type) type {
    return struct {
        const Self = @This();
        pub const Part = struct {
            /// Ticks of the timeline. The next part does not begin before this one
            /// ends.
            at: i64,
            end: i64,
            /// Where its clip would begin if nothing of it were left out.
            origin: i64,
            /// The number by which everybody knows it, whatever the clip says.
            id: u32,
            /// It goes on right where the one before ends, as if they were one.
            joined: bool = false,
            fade_in: i64 = 0,
            fade_out: i64 = 0,
            blend: i64 = 0,
            clip: *const Clip,
            /// What the clip is in, and what it lives as long as.
            owner: *anyopaque,
        };
        alloc: std.mem.Allocator,
        parts: []Part,
        /// Lets go of an owner.
        drop: *const fn (*anyopaque) void,
        /// The one that went back before this.
        next: ?*Self = null,

        /// It takes over what the parts are in, unless this fails.
        pub fn create(alloc: std.mem.Allocator, parts: []const Part, drop: *const fn (*anyopaque) void) !*Self {
            const x = try alloc.create(Self);
            errdefer alloc.destroy(x);
            x.* = .{ .alloc = alloc, .parts = try alloc.dupe(Part, parts), .drop = drop };
            return x;
        }
        pub fn destroy(x: *Self) void {
            for (x.parts) |*p| x.drop(p.owner);
            x.alloc.free(x.parts);
            x.alloc.destroy(x);
        }
        /// The first part that is not over yet at a place on the timeline. It may
        /// begin later.
        pub fn after(x: *const Self, place: f64) usize {
            var first: usize = 0;
            var last = x.parts.len;
            while (first < last) {
                const mid = (first + last) / 2;
                if (@as(f64, @floatFromInt(x.parts[mid].end)) <= place) first = mid + 1 else last = mid;
            }
            return first;
        }
    };
}
/// Audio thread: goes along the timeline.
pub fn Reader(comptime Clip: type) type {
    return struct {
        const Self = @This();
        const Part = Score(Clip).Part;
        relay: Relay(Score(Clip)) = .{},
        /// The part that plays, or that comes next.
        part: usize = 0,
        inside: bool = false,

        /// Goes to a place on the timeline. Null if nothing is there.
        pub fn go(r: *Self, place: f64) ?*const Part {
            r.inside = false;
            const s = r.relay.now orelse return null;
            r.part = s.after(place + epsilon);
            r.inside = r.part < s.parts.len and @as(f64, @floatFromInt(s.parts[r.part].at)) <= place + epsilon;
            return r.here();
        }
        pub fn here(r: *const Self) ?*const Part {
            return if (r.inside) &r.relay.now.?.parts[r.part] else null;
        }
        /// Where this part ends or the next one begins, if that is in this block:
        /// its frame, and its tick in the song.
        pub const Border = struct { frame: usize, tick: i64 };
        pub fn border(r: *const Self, ctx: *const sig.Context) ?Border {
            const s = r.relay.now orelse return null;
            if (r.part >= s.parts.len) return null;
            const p = &s.parts[r.part];
            const tick = (if (r.inside) p.end else p.at) + ctx.shift;
            const frame = @max(0, @ceil((@as(f64, @floatFromInt(tick)) - ctx.position) / ctx.increment - epsilon));
            return if (frame < @as(f64, @floatFromInt(ctx.frames))) .{ .frame = @intFromFloat(frame), .tick = tick } else null;
        }
        /// The next part, if this one ends in this block and both are one, so that
        /// only their numbers differ. Nobody hears that it is a little early.
        pub fn seam(r: *Self, ctx: *const sig.Context) ?*const Part {
            if (!r.inside or r.border(ctx) == null) return null;
            const parts = r.relay.now.?.parts;
            if (r.part + 1 >= parts.len or !parts[r.part + 1].joined) return null;
            r.part += 1;
            return &parts[r.part];
        }
        /// Over the border.
        pub fn cross(r: *Self) ?*const Part {
            const parts = r.relay.now.?.parts;
            const place = if (r.inside) parts[r.part].end else parts[r.part].at;
            if (r.inside) r.part += 1;
            r.inside = r.part < parts.len and parts[r.part].at <= place;
            return r.here();
        }
    };
}
/// Brings something from the main thread to the audio thread, and back. `T` has a
/// `next` for the way back and `destroy`.
pub fn Relay(comptime T: type) type {
    return struct {
        const Self = @This();
        there: Atomic(?*T) = .init(null),
        /// A chain, the last one first.
        back: Atomic(?*T) = .init(null),
        /// Audio thread: what it goes by.
        now: ?*T = null,

        /// Main thread. The relay takes it over.
        pub fn give(x: *Self, new: *T) void {
            // One that is still on its way has never been seen by anybody.
            if (x.there.swap(new, .acq_rel)) |old| old.destroy();
            x.collect();
        }
        /// Main thread: frees what has come back.
        pub fn collect(x: *Self) void {
            var last = x.back.swap(null, .acquire);
            while (last) |old| {
                last = old.next;
                old.destroy();
            }
        }
        /// Main thread, when nobody plays any more.
        pub fn deinit(x: *Self) void {
            x.collect();
            if (x.there.load(.acquire)) |old| old.destroy();
            if (x.now) |old| old.destroy();
        }
        /// Audio thread: whether a newer one has come.
        pub fn waiting(x: *const Self) bool {
            return x.there.load(.monotonic) != null;
        }
        /// Audio thread: goes by the newer one from here on. The one before stays
        /// until it is handed back with `release`.
        pub fn take(x: *Self) ?*T {
            const new = x.there.swap(null, .acq_rel) orelse return null;
            defer x.now = new;
            return x.now;
        }
        pub fn release(x: *Self, old: ?*T) void {
            const o = old orelse return;
            o.next = x.back.load(.monotonic);
            while (x.back.cmpxchgWeak(o.next, o, .release, .monotonic)) |y| o.next = y;
        }
    };
}

const Thing = struct {
    next: ?*Thing = null,
    n: u32,
    var alive: u32 = 0;
    fn make(n: u32) !*Thing {
        const x = try std.testing.allocator.create(Thing);
        x.* = .{ .n = n };
        alive += 1;
        return x;
    }
    fn destroy(x: *Thing) void {
        alive -= 1;
        std.testing.allocator.destroy(x);
    }
};
test "what the audio thread is done with is freed by the main thread, and what it never saw at once" {
    const equal = std.testing.expectEqual;
    var x = Relay(Thing){};
    try std.testing.expect(!x.waiting() and x.take() == null);
    x.give(try .make(1));
    x.give(try .make(2));
    try equal(1, Thing.alive);
    try std.testing.expect(x.waiting());
    try equal(null, x.take());
    try equal(2, x.now.?.n);
    // Two of them come back before anybody looks.
    for (3..5) |n| {
        x.give(try .make(@intCast(n)));
        const old = x.take();
        try equal(n - 1, old.?.n);
        try equal(n, x.now.?.n);
        x.release(old);
    }
    try equal(2, Thing.alive);
    x.collect();
    try equal(1, Thing.alive);
    x.give(try .make(5));
    x.deinit();
    try equal(0, Thing.alive);
}
test "nothing gets lost between two threads" {
    const Side = struct {
        fn run(x: *Relay(Thing), stop: *Atomic(bool), wrong: *Atomic(bool)) void {
            var last: u32 = 0;
            while (!stop.load(.acquire)) {
                if (!x.waiting()) continue;
                x.release(x.take());
                if (x.now.?.n <= last) wrong.store(true, .release);
                last = x.now.?.n;
            }
        }
    };
    var x = Relay(Thing){};
    var stop = Atomic(bool).init(false);
    var wrong = Atomic(bool).init(false);
    const other = try std.Thread.spawn(.{}, Side.run, .{ &x, &stop, &wrong });
    for (1..20_000) |n| x.give(try .make(@intCast(n)));
    stop.store(true, .release);
    other.join();
    try std.testing.expect(!wrong.load(.acquire));
    x.deinit();
    try std.testing.expectEqual(0, Thing.alive);
}
test "a place on the timeline finds the part that is there, or the one that comes next" {
    const S = Score(u8);
    const clip: u8 = 0;
    const none = struct {
        fn drop(x: *anyopaque) void {
            @as(*u32, @ptrCast(@alignCast(x))).* -= 1;
        }
    };
    var held: u32 = 3;
    var parts: [3]S.Part = undefined;
    for (&parts, [_][2]i64{ .{ 100, 200 }, .{ 200, 300 }, .{ 500, 600 } }, 1..) |*p, x, id| p.* = .{ .at = x[0], .end = x[1], .origin = x[0], .id = @intCast(id), .clip = &clip, .owner = &held };
    const s = try S.create(std.testing.allocator, &parts, none.drop);
    for ([_]f64{ 0, 100, 199.9, 200, 299.9, 300, 499, 599, 600, 1e9 }, [_]usize{ 0, 0, 0, 1, 1, 2, 2, 2, 3, 3 }) |place, want| try std.testing.expectEqual(want, s.after(place));
    // The same, step by step.
    var r = Reader(u8){ .relay = .{ .now = s } };
    try std.testing.expect(r.go(0) == null and r.part == 0);
    for ([_]?u32{ 1, 2, null, 3, null }) |want| try std.testing.expectEqual(want, if (r.cross()) |p| p.id else null);
    // Whoever is late crosses it with the first frame.
    const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 1100.01, .increment = 0.04, .frames = 64, .shift = 1000 };
    try std.testing.expectEqual(null, r.border(&ctx));
    try std.testing.expect(r.go(50) == null);
    try std.testing.expectEqual(Reader(u8).Border{ .frame = 0, .tick = 1100 }, r.border(&ctx).?);
    try std.testing.expectEqual(1, r.go(199.99).?.id);
    try std.testing.expectEqual(null, r.border(&ctx));
    s.destroy();
    try std.testing.expectEqual(0, held);
}
