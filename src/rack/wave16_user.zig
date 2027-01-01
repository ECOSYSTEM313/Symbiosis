//! Wave 16's two imported tables. The UI prepares the table and publishes an
//! immutable pointer. Each slot owns its reference. Only the UI releases one
//! when the exchange hands that slot back, or when dismantling the instrument.
const std = @import("std");
const Exchange = @import("exchange.zig").Exchange;
const Label = @import("label.zig");
const Table = @import("wave16_table.zig");
const Wav = @import("wave16_wav.zig");
const User = @This();
const Allocator = std.mem.Allocator;

// Canonical mono IEEE float WAV with room for the RIFF and metadata headers.
pub const max_bytes = Table.most * Table.size * @sizeOf(f32) + 4096;

const Source = struct {
    alloc: Allocator,
    title: Label,
    normalization: Table.Norm,
    wav: []u8,
    data: *Table,
    refs: usize = 1,

    fn hold(s: *Source) void {
        s.refs += 1;
    }
    fn release(s: *Source) void {
        s.refs -= 1;
        if (s.refs == 0) {
            s.data.destroy();
            s.alloc.free(s.wav);
            s.alloc.destroy(s);
        }
    }
};

const Slot = struct { source: ?*Source = null, revision: u64 = 0 };
const Lane = struct {
    handoff: Exchange(Slot) = .{ .slots = @splat(.{}) },
    latest: Slot = .{},

    fn publish(l: *Lane, source: ?*Source) void {
        if (source == l.latest.source) return;
        if (source) |s| s.hold();
        l.latest = .{ .source = source, .revision = l.latest.revision +% 1 };
        l.handoff.publish(&l.latest);
        const retired = &l.handoff.slots[l.handoff.back];
        if (retired.source) |s| s.release();
        retired.* = .{};
    }
};

lanes: [2]Lane = @splat(.{}),

pub fn deinit(u: *User, _: Allocator) void {
    for (&u.lanes) |*l| for (&l.handoff.slots) |*slot| {
        if (slot.source) |s| s.release();
    };
}

/// Main thread. A malformed file or allocation failure leaves both lanes intact.
pub fn load(u: *User, a: Allocator, lane: usize, title: []const u8, wav: []const u8, normalization: Table.Norm) !void {
    if (lane >= u.lanes.len) return error.InvalidLane;
    const label = Label.from(title);
    if (label.len == 0) return error.InvalidName;
    const samples = try Wav.decode(a, wav);
    defer a.free(samples);
    const data = try Table.create(a, samples, normalization);
    errdefer data.destroy();
    const canonical = try Wav.encode(a, samples);
    errdefer a.free(canonical);
    if (canonical.len > max_bytes) return error.TableTooLarge;
    const source = try a.create(Source);
    source.* = .{ .alloc = a, .title = label, .normalization = normalization, .wav = canonical, .data = data };
    u.lanes[lane].publish(source);
    source.release();
}

pub fn clear(u: *User, lane: usize) void {
    u.lanes[lane].publish(null);
}

/// UI views remain valid until the next publish on that lane.
pub fn table(u: *const User, lane: usize) ?*const Table {
    return (u.lanes[lane].latest.source orelse return null).data;
}
pub fn name(u: *const User, lane: usize) []const u8 {
    return (u.lanes[lane].latest.source orelse return "").title.text();
}
pub fn bytes(u: *const User, lane: usize) []const u8 {
    return (u.lanes[lane].latest.source orelse return "").wav;
}
pub fn norm(u: *const User, lane: usize) Table.Norm {
    return (u.lanes[lane].latest.source orelse return .peak).normalization;
}

/// Single audio reader. A pointer stays valid until audio() on the same lane
/// next consumes a publication. No lock, reference counting or heap activity.
pub fn audio(u: *User, lane: usize) ?*const Table {
    const exchange = &u.lanes[lane].handoff;
    const slot = exchange.take() orelse exchange.current();
    return (slot.source orelse return null).data;
}
pub fn audioRevision(u: *const User, lane: usize) u64 {
    return u.lanes[lane].handoff.current().revision;
}

/// History retains references only once a complete undo state has succeeded.
/// A hundred knob gestures on one table still hold only one set of samples.
pub const Snapshot = struct {
    sources: [2]?*Source,

    pub fn hold(snap: Snapshot) void {
        for (snap.sources) |source| if (source) |s| s.hold();
    }
    pub fn release(snap: Snapshot) void {
        for (snap.sources) |source| if (source) |s| s.release();
    }
};
pub fn snapshot(u: *const User) Snapshot {
    return .{ .sources = .{ u.lanes[0].latest.source, u.lanes[1].latest.source } };
}
pub fn restore(u: *User, snap: Snapshot) void {
    for (&u.lanes, snap.sources) |*l, source| l.publish(source);
}

test "Wave 16 table readers keep their block through repeated swaps and undo" {
    const a = std.testing.allocator;
    var u: User = .{};
    defer u.deinit(a);
    var cycle: [2048]f32 = @splat(0);
    cycle[0] = 0.375;
    const wav = try Wav.encode(a, &cycle);
    defer a.free(wav);
    try u.load(a, 0, "First", wav, .none);
    const first = u.audio(0).?;
    try std.testing.expectEqual(1, u.audioRevision(0));
    const v = first.sample(0, 0, 0);
    for (0..4) |_| try u.load(a, 0, "Second", wav, .peak);
    try std.testing.expectEqual(v, first.sample(0, 0, 0));
    try std.testing.expectEqual(1, u.audioRevision(0));
    try std.testing.expect(u.audio(0).? == u.table(0).?);
    try std.testing.expectEqual(5, u.audioRevision(0));
    const snap = u.snapshot();
    snap.hold();
    defer snap.release();
    u.clear(0);
    try std.testing.expect(u.audio(0) == null);
    try std.testing.expect(u.table(0) == null);
    try u.load(a, 1, "Other", wav, .rms);
    u.restore(snap);
    try std.testing.expectEqualStrings("Second", u.name(0));
    try std.testing.expectEqual(Table.Norm.peak, u.norm(0));
    try std.testing.expect(u.audio(1) == null);
    const last = u.audio(0);
    if (u.load(a, 0, "Broken", wav[0..31], .peak)) |_| return error.InvalidWavAccepted else |_| {}
    try std.testing.expect(last == u.audio(0));
    try std.testing.expectEqual(7, u.audioRevision(0));
}
