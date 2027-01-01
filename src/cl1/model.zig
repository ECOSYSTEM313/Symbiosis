//! Frozen CL1 music preview. Load only the pinned bytes for the requested
//! task. For example, a Kick checkpoint also has the Drums architecture ID.
const std = @import("std");
pub const Task = enum { pitch, voice, drums };

const Entry = struct {
    bytes: []const u8,
    id: u32,
    extra: usize,
    weights: usize,
};

fn entry(task: Task) Entry {
    return switch (task) {
        .pitch => .{ .bytes = @embedFile("pitch.cl1m"), .id = 0x50495401, .extra = 520, .weights = 73922 },
        .voice => .{ .bytes = @embedFile("voice.cl1m"), .id = 0x564f4901, .extra = 24, .weights = 35718 },
        .drums => .{ .bytes = @embedFile("drums.cl1m"), .id = 0x44525501, .extra = 0, .weights = 236513 },
    };
}

pub fn digest(task: Task) [32]u8 {
    return switch (task) {
        inline else => |t| comptime blk: {
            @setEvalBranchQuota(10000);
            var lines = std.mem.tokenizeScalar(u8, @embedFile("SHA256SUMS"), '\n');
            while (lines.next()) |line| {
                if (!std.mem.endsWith(u8, line, "  " ++ @tagName(t) ++ ".cl1m")) continue;
                var out: [32]u8 = undefined;
                _ = std.fmt.hexToBytes(&out, line[0..64]) catch @compileError("Bad CL1 manifest");
                break :blk out;
            }
            @compileError("Missing CL1 checksum for " ++ @tagName(t));
        },
    };
}

fn word(bytes: []const u8, offset: usize) u32 {
    return std.mem.readInt(u32, bytes[offset..][0..4], .little);
}

fn decode(a: std.mem.Allocator, task: Task, bytes: []const u8) ![]f32 {
    const e = entry(task);
    if (bytes.len != 20 + 4 * (e.extra + e.weights) or
        !std.mem.eql(u8, bytes[0..4], "CL1M") or word(bytes, 4) != e.id or
        word(bytes, 8) != e.extra or word(bytes, 12) != e.weights) return error.CL1Checkpoint;
    var actual: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(bytes, &actual, .{});
    if (!std.mem.eql(u8, &actual, &digest(task)) or std.hash.Crc32.hash(bytes[0 .. bytes.len - 4]) != word(bytes, bytes.len - 4)) return error.CL1Checkpoint;
    const values = try a.alloc(f32, e.extra + e.weights);
    errdefer a.free(values);
    for (values, 0..) |*v, i| {
        v.* = @bitCast(word(bytes, 16 + i * 4));
        if (!std.math.isFinite(v.*)) return error.CL1Checkpoint;
    }
    return values;
}

/// Normalization data first, followed by weights in CL1 graph order.
pub fn load(a: std.mem.Allocator, task: Task) ![]f32 {
    return decode(a, task, entry(task).bytes);
}

/// The owning analysis job supplies its own progress and cancellation atoms.
pub const Watch = struct {
    enough: ?*const std.atomic.Value(bool) = null,
    share: ?*std.atomic.Value(u32) = null,
    start: u32 = 0,
    end: u32 = 1000,

    pub fn pass(w: Watch, done: usize, total: usize) !void {
        if (w.enough) |stop| if (stop.load(.monotonic)) return error.Enough;
        if (w.share) |at| {
            const part = @as(u64, w.end - w.start) * @min(done, total) / @max(1, total);
            at.store(w.start + @as(u32, @intCast(part)), .monotonic);
        }
    }
};

test "each released checkpoint has its expected layout and identity" {
    const a = std.testing.allocator;
    for (std.enums.values(Task)) |t| {
        const v = try load(a, t);
        defer a.free(v);
        const damaged = try a.dupe(u8, entry(t).bytes);
        defer a.free(damaged);
        damaged[24] ^= 1;
        try std.testing.expectError(error.CL1Checkpoint, decode(a, t, damaged));
    }
    try std.testing.expectError(error.CL1Checkpoint, decode(a, .pitch, entry(.voice).bytes));
}
