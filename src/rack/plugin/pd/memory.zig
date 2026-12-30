//! The memory of Pure Data. A patch may ask for some with every message, so while it
//! plays it gets it from a store of its own that the main thread keeps full. Each patch
//! has one, and all of it goes at once when the patch does.
const std = @import("std");
const Atomic = std.atomic.Value;
const c = std.c;
const Pool = @This();

/// Before every piece. `size` is what was asked for, and `class` how much there is.
const Head = extern struct {
    pool: ?*Pool align(16),
    size: u64 align(8),
    class: u16 = big,
    /// Somebody wants to know when this goes, and this is its number, from 1.
    watch: u16 = 0,
    next: u32 = 0,
};
const room = 32;
comptime {
    std.debug.assert(@sizeOf(Head) == room);
}
/// It has a place of its own in the memory of the computer.
const big = 0xffff;
/// Four sizes from each power of two to the next, from 48 bytes up to 128 KB.
const classes = 46;
fn sizeOf(class: usize) usize {
    return @as(usize, 16) * (4 + class % 4) << @intCast(class / 4);
}
fn classOf(n: usize) ?usize {
    if (n <= sizeOf(0)) return 0;
    const x = (n + 15) / 16;
    // As a whole number, for the type of this has only five bits on small machines.
    const power: usize = std.math.log2_int(usize, x - 1);
    // The upper two bits after the first one.
    const class = 4 * (power - 2) + ((x - 1) >> @intCast(power - 2)) - 4 + 1;
    return if (class < classes) class else null;
}
const Chunk = extern struct { next: ?*Chunk align(16), size: usize };
const Free = struct { next: ?*Free };
const chunk = 512 * 1024;

/// Threads that read sound files may give something back.
lock: Atomic(bool) = .init(false),
free: [classes]?*Free = @splat(null),
/// What nobody has had yet.
fresh: []align(16) u8 = &.{},
chunks: ?*Chunk = null,
/// The main thread brings a chunk here, once `low` says so.
gift: Atomic(?*Chunk) = .init(null),
low: Atomic(bool) = .init(false),
/// How often memory came from the system while the patch played.
starved: Atomic(u32) = .init(0),
/// Pieces that nobody has given back, and those among them with a place of their own.
pieces: Atomic(i32) = .init(0),
large: Atomic(i32) = .init(0),
/// The watched pieces that are gone, one bit each.
gone: [768]Atomic(bool) = @splat(.init(false)),

/// Whose memory this thread uses. Without one it comes from the system.
pub threadlocal var at: ?*Pool = null;

pub fn init(p: *Pool) !void {
    p.* = .{};
    p.adopt(chunkOf() orelse return error.OutOfMemory);
}
/// Pieces of the system that patches have never given back. Those out of chunks go with
/// their pool.
pub var lost: Atomic(i32) = .init(0);
pub fn deinit(p: *Pool) void {
    _ = lost.fetchAdd(p.large.load(.monotonic), .monotonic);
    if (p.gift.swap(null, .acquire)) |g| c.free(g);
    while (p.chunks) |x| {
        p.chunks = x.next;
        c.free(x);
    }
    p.* = .{};
}
/// In multiples of 16, which `malloc` alone does not promise with 32 bits.
fn system(n: usize) ?*anyopaque {
    if (@sizeOf(usize) >= 8) return c.malloc(n);
    var p: ?*anyopaque = null;
    return if (posix_memalign(&p, 16, n) == 0) p else null;
}
extern "c" fn posix_memalign(*?*anyopaque, usize, usize) c_int;
fn chunkOf() ?*Chunk {
    const x: *Chunk = @ptrCast(@alignCast(system(chunk) orelse return null));
    x.* = .{ .next = null, .size = chunk };
    return x;
}
fn adopt(p: *Pool, x: *Chunk) void {
    x.next = p.chunks;
    p.chunks = x;
    const all: [*]align(16) u8 = @ptrCast(@alignCast(x));
    p.fresh = @alignCast(all[@sizeOf(Chunk)..chunk]);
}
/// Main thread, again and again.
pub fn fill(p: *Pool) void {
    if (!p.low.load(.acquire) or p.gift.load(.acquire) != null) return;
    const x = chunkOf() orelse return;
    p.low.store(false, .release);
    p.gift.store(x, .release);
}
fn hold(p: *Pool) void {
    while (p.lock.swap(true, .acquire)) std.atomic.spinLoopHint();
}
fn let(p: *Pool) void {
    p.lock.store(false, .release);
}
fn piece(p: *Pool, class: usize) ?*Head {
    p.hold();
    defer p.let();
    if (p.free[class]) |f| {
        p.free[class] = f.next;
        return @ptrCast(@alignCast(f));
    }
    const n = sizeOf(class);
    if (p.fresh.len < n) {
        const x = p.gift.swap(null, .acquire) orelse blk: {
            _ = p.starved.fetchAdd(1, .monotonic);
            break :blk chunkOf() orelse return null;
        };
        p.adopt(x);
    }
    const h: *Head = @ptrCast(p.fresh.ptr);
    p.fresh = @alignCast(p.fresh[n..]);
    if (p.fresh.len < chunk / 2) p.low.store(true, .release);
    return h;
}
fn bytes(h: *Head) [*]u8 {
    return @as([*]u8, @ptrCast(h)) + room;
}
fn headOf(ptr: *anyopaque) *Head {
    return @ptrCast(@alignCast(@as([*]u8, @ptrCast(ptr)) - room));
}
/// The patch that a piece goes with, or null if it stays.
pub fn ownerOf(ptr: *const anyopaque) ?*Pool {
    return headOf(@constCast(ptr)).pool;
}
fn give(n: usize) ?*Head {
    const whole = std.math.add(usize, n, room) catch return null;
    if (at) |p| {
        if (classOf(whole)) |class| {
            const h = p.piece(class) orelse return null;
            h.* = .{ .pool = p, .size = n, .class = @intCast(class) };
            _ = p.pieces.fetchAdd(1, .monotonic);
            return h;
        }
        _ = p.pieces.fetchAdd(1, .monotonic);
        _ = p.large.fetchAdd(1, .monotonic);
    }
    const h: *Head = @ptrCast(@alignCast(system(whole) orelse return null));
    h.* = .{ .pool = at, .size = n };
    return h;
}
pub fn get(n: usize) ?*anyopaque {
    const h = give(@max(1, n)) orelse return null;
    @memset(bytes(h)[0..@max(1, n)], 0);
    return bytes(h);
}
pub fn resize(old: ?*anyopaque, n_: usize) ?*anyopaque {
    const ptr = old orelse return get(n_);
    const n = @max(1, n_);
    const h = headOf(ptr);
    const had: usize = @intCast(h.size);
    if (h.class != big and n + room <= sizeOf(h.class)) {
        h.size = n;
        if (n > had) @memset(bytes(h)[had..n], 0);
        return ptr;
    }
    // It stays with whoever had it, whoever asks.
    const before = at;
    at = h.pool;
    defer at = before;
    const next = get(n) orelse return null;
    @memcpy(@as([*]u8, @ptrCast(next))[0..@min(had, n)], bytes(h)[0..@min(had, n)]);
    drop(ptr);
    return next;
}
pub fn drop(old: ?*anyopaque) void {
    const h = headOf(old orelse return);
    if (h.pool) |p| {
        if (h.watch > 0) p.gone[h.watch - 1].store(true, .release);
        _ = p.pieces.fetchSub(1, .monotonic);
        if (h.class != big) {
            const class = h.class;
            const f: *Free = @ptrCast(@alignCast(h));
            p.hold();
            defer p.let();
            f.next = p.free[class];
            p.free[class] = f;
            return;
        }
        _ = p.large.fetchSub(1, .monotonic);
    }
    c.free(h);
}
/// From now on `gone` tells whether this is still there.
pub fn watch(ptr: *anyopaque, number: usize) void {
    headOf(ptr).watch = @intCast(number + 1);
}
/// Nobody wants to know it any more. It has to be there still.
pub fn unwatch(ptr: *anyopaque) void {
    headOf(ptr).watch = 0;
}

test "the memory of a patch comes back empty, keeps what is in it and goes as a whole" {
    const testing = std.testing;
    for (0..classes) |i| {
        try testing.expectEqual(i, classOf(sizeOf(i)).?);
        if (i > 0) try testing.expectEqual(i, classOf(sizeOf(i - 1) + 1).?);
    }
    try testing.expectEqual(null, classOf(sizeOf(classes - 1) + 1));
    var p: Pool = undefined;
    try p.init();
    defer p.deinit();
    at = &p;
    defer at = null;
    var rng = std.Random.DefaultPrng.init(3);
    const r = rng.random();
    var all: [200]?[]u8 = @splat(null);
    for (0..40_000) |k| {
        const i = r.uintLessThan(usize, all.len);
        const n = @as(usize, 1) << @intCast(r.uintLessThan(u6, if (k % 500 == 0) 19 else 12)) | r.uintLessThan(usize, 99);
        if (all[i]) |x| {
            for (x) |b| try testing.expectEqual(@as(u8, @intCast(i)), b);
            if (r.boolean()) {
                const y = @as([*]u8, @ptrCast(resize(x.ptr, n).?))[0..n];
                for (y, 0..) |b, j| if (b != if (j < x.len) @as(u8, @intCast(i)) else 0) return error.TestUnexpectedResult;
                @memset(y, @intCast(i));
                all[i] = y;
            } else {
                drop(x.ptr);
                all[i] = null;
            }
        } else {
            const y = @as([*]u8, @ptrCast(get(n).?))[0..n];
            try testing.expect(@intFromPtr(y.ptr) % 16 == 0 and std.mem.allEqual(u8, y, 0));
            @memset(y, @intCast(i));
            all[i] = y;
        }
        if (k % 50 == 0) p.fill();
    }
    const x = get(100).?;
    watch(x, 7);
    try testing.expect(!p.gone[7].load(.monotonic));
    drop(x);
    try testing.expect(p.gone[7].load(.monotonic));
    for (all) |x_| if (x_) |y| drop(y.ptr);
    try testing.expectEqual(0, p.pieces.load(.monotonic));
    try testing.expectEqual(0, p.large.load(.monotonic));
}
