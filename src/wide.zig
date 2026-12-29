//! Values that several threads share. On most systems this is what the standard library
//! has. A 32-bit ARM processor can share 64 bits as well, since ARMv7, but Zig does not
//! offer that, so it is done here with the instructions that are made for it.
const std = @import("std");
const builtin = @import("builtin");
const arm = builtin.cpu.arch == .arm and builtin.cpu.has(.arm, .has_v7);

pub fn Value(comptime T: type) type {
    if (!arm or @bitSizeOf(T) <= 32) return std.atomic.Value(T);
    return Pair(T);
}
/// The same for 64 bits that lie among others, such as the frames of a recording.
pub fn put(at: *u64, v: u64) void {
    if (!arm) return @atomicStore(u64, at, v, .release);
    const to: *Pair(u64) = @ptrCast(at);
    to.store(v, .release);
}
pub fn get(at: *const u64) u64 {
    if (!arm) return @atomicLoad(u64, at, .acquire);
    const from: *const Pair(u64) = @ptrCast(at);
    return from.load(.acquire);
}
/// Every access is as strict as the strictest order. Few enough of them happen that this
/// costs nothing that could be heard.
fn Pair(comptime T: type) type {
    if (@sizeOf(T) != 8) @compileError("no processor shares " ++ @typeName(T));
    return extern struct {
        bits: u64 align(8),
        const Self = @This();
        const Order = std.builtin.AtomicOrder;

        pub fn init(v: T) Self {
            return .{ .bits = to(v) };
        }
        fn to(v: T) u64 {
            return switch (@typeInfo(T)) {
                .@"enum" => @backingInt(v),
                else => @bitCast(v),
            };
        }
        fn from(v: u64) T {
            return switch (@typeInfo(T)) {
                .@"enum" => @fromBackingInt(@intCast(v)),
                else => @bitCast(v),
            };
        }
        pub fn load(s: *const Self, comptime _: Order) T {
            const v = asm volatile (
                \\ldrexd %[v], %[v:H], [%[p]]
                \\clrex
                \\dmb ish
                : [v] "=&r" (-> u64),
                : [p] "r" (&s.bits),
                : .{ .memory = true });
            return from(v);
        }
        pub fn store(s: *Self, v: T, comptime order: Order) void {
            _ = s.swap(v, order);
        }
        pub fn swap(s: *Self, v: T, comptime order: Order) T {
            var old = s.load(order);
            while (s.cmpxchgStrong(old, v, order, .monotonic)) |other| old = other;
            return old;
        }
        /// Null if it had the value that was expected, and has the new one now.
        pub fn cmpxchgStrong(s: *Self, expected: T, new: T, comptime _: Order, comptime _: Order) ?T {
            const want = to(expected);
            var failed: u32 = undefined;
            const was = asm volatile (
                \\dmb ish
                \\1: mov %[f], #0
                \\ldrexd %[o], %[o:H], [%[p]]
                \\teq %[o], %[w]
                \\it eq
                \\teqeq %[o:H], %[w:H]
                \\bne 2f
                \\strexd %[f], %[n], %[n:H], [%[p]]
                \\teq %[f], #0
                \\bne 1b
                \\2: clrex
                \\dmb ish
                : [o] "=&r" (-> u64),
                  [f] "=&r" (failed),
                : [p] "r" (&s.bits),
                  [w] "r" (want),
                  [n] "r" (to(new)),
                : .{ .memory = true, .cpsr = true });
            return if (was == want) null else from(was);
        }
        pub fn cmpxchgWeak(s: *Self, expected: T, new: T, comptime a: Order, comptime b: Order) ?T {
            return s.cmpxchgStrong(expected, new, a, b);
        }
        fn change(s: *Self, x: T, comptime order: Order, comptime f: fn (T, T) T) T {
            var old = s.load(order);
            while (s.cmpxchgStrong(old, f(old, x), order, .monotonic)) |other| old = other;
            return old;
        }
        pub fn fetchAdd(s: *Self, x: T, comptime order: Order) T {
            return s.change(x, order, struct {
                fn f(a: T, b: T) T {
                    return if (@typeInfo(T) == .int) a +% b else a + b;
                }
            }.f);
        }
        pub fn fetchSub(s: *Self, x: T, comptime order: Order) T {
            return s.change(x, order, struct {
                fn f(a: T, b: T) T {
                    return if (@typeInfo(T) == .int) a -% b else a - b;
                }
            }.f);
        }
        pub fn fetchMax(s: *Self, x: T, comptime order: Order) T {
            return s.change(x, order, struct {
                fn f(a: T, b: T) T {
                    return @max(a, b);
                }
            }.f);
        }
        pub fn fetchMin(s: *Self, x: T, comptime order: Order) T {
            return s.change(x, order, struct {
                fn f(a: T, b: T) T {
                    return @min(a, b);
                }
            }.f);
        }
        pub fn fetchOr(s: *Self, x: T, comptime order: Order) T {
            return s.change(x, order, struct {
                fn f(a: T, b: T) T {
                    return a | b;
                }
            }.f);
        }
        pub fn fetchAnd(s: *Self, x: T, comptime order: Order) T {
            return s.change(x, order, struct {
                fn f(a: T, b: T) T {
                    return a & b;
                }
            }.f);
        }
    };
}

test "where the standard library can do it, it does" {
    if (!arm) try std.testing.expect(Value(u64) == std.atomic.Value(u64));
    try std.testing.expect(Value(u32) == std.atomic.Value(u32));
}
test "64 bits are shared as a whole, whatever is in them" {
    const Two = packed struct(u64) { a: u32, b: u32 };
    var x: Value(Two) = .init(.{ .a = 1, .b = 2 });
    try std.testing.expectEqual(Two{ .a = 1, .b = 2 }, x.swap(.{ .a = 3, .b = 4 }, .acq_rel));
    try std.testing.expectEqual(@as(u32, 4), x.load(.acquire).b);
    var beat: Value(f64) = .init(0.5);
    beat.store(-1.25, .release);
    try std.testing.expectEqual(@as(f64, -1.25), beat.load(.monotonic));
    var n: Value(u64) = .init(0xffffffff);
    try std.testing.expectEqual(@as(u64, 0xffffffff), n.fetchAdd(1, .monotonic));
    try std.testing.expectEqual(@as(?u64, 1 << 32), n.cmpxchgStrong(5, 6, .acq_rel, .acquire));
    try std.testing.expectEqual(@as(?u64, null), n.cmpxchgStrong(1 << 32, 7, .acq_rel, .acquire));
    _ = n.fetchOr(1 << 40, .monotonic);
    try std.testing.expectEqual(@as(u64, 1 << 40 | 7), n.fetchAnd(1 << 40, .monotonic));
    try std.testing.expectEqual(@as(u64, 1 << 40), n.fetchMax(1 << 41, .monotonic));
    try std.testing.expectEqual(@as(u64, 1 << 41), n.load(.monotonic));
    var frames = [_]u64{ 1, 2, 3 };
    put(&frames[1], 1 << 50);
    try std.testing.expectEqual([3]u64{ 1, 1 << 50, 3 }, frames);
    try std.testing.expectEqual(@as(u64, 1 << 50), get(&frames[1]));
    // Two threads that count lose nothing.
    var sum: Value(u64) = .init(0xfffffff0);
    const count = struct {
        fn f(to: *Value(u64)) void {
            for (0..20000) |_| _ = to.fetchAdd(0x100000001, .monotonic);
        }
    }.f;
    const other = try std.Thread.spawn(.{}, count, .{&sum});
    count(&sum);
    other.join();
    try std.testing.expectEqual(@as(u64, 0xfffffff0) +% 40000 *% 0x100000001, sum.load(.monotonic));
}
