//! Runs every n-th test, so that several processes can share the work.
//! Arguments: which part, how many parts there are, and a word that has to be in
//! the name. Without them, or with TIMES in the environment, it prints how long
//! each test takes.
const std = @import("std");
const builtin = @import("builtin");
const testing = std.testing;

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const part = if (args.len > 2) try std.fmt.parseInt(usize, args[1], 10) else 0;
    const parts = if (args.len > 2) try std.fmt.parseInt(usize, args[2], 10) else 1;
    var failed: usize = 0;
    var i: usize = 0;
    for (builtin.test_functions) |t| {
        if (args.len > 3 and std.mem.find(u8, t.name, args[3]) == null) continue;
        defer i += 1;
        if (i % parts != part) continue;
        testing.allocator_instance = .init(std.heap.page_allocator, .{ .canary = 0xc3a701ba, .check_write_after_free = true });
        testing.io_instance = .init(testing.allocator, .{ .argv0 = .init(init.minimal.args), .environ = init.minimal.environ });
        testing.log_level = .warn;
        testing.environ = init.minimal.environ;
        const start = std.Io.Clock.awake.now(init.io);
        const result = t.func();
        const ms = start.durationTo(std.Io.Clock.awake.now(init.io)).toMilliseconds();
        testing.io_instance.deinit();
        const leaks = testing.allocator_instance.deinit();
        if (result) |_| {
            if (leaks != 0) std.debug.print("LEAK {s}\n", .{t.name});
            if (parts == 1 or init.environ_map.contains("TIMES")) std.debug.print("{d}.{d} s {s}\n", .{ @divTrunc(ms, 1000), @divTrunc(@mod(ms, 1000), 100), t.name });
        } else |e| if (e != error.SkipZigTest) {
            std.debug.print("FAILED {s}: {t}\n", .{ t.name, e });
            if (@errorReturnTrace()) |trace| std.debug.dumpErrorReturnTrace(trace);
        }
        failed += @intFromBool(leaks != 0 or if (result) |_| false else |e| e != error.SkipZigTest);
    }
    if (failed > 0) std.process.exit(1);
}
