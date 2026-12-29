//! Portable performance controls. No device handles, UI objects, allocation or
//! audio-thread callbacks. The control thread owns the queue and its producers.
const std = @import("std");

pub const Source = enum { panel, touch, midi };
pub const Link = struct { source: Source, generation: u32 };
/// Same units as the rack's Strip level parameters. Unity for a track
/// is 100 and the last fifth of the travel provides additional gain.
pub const track_max: u8 = 125;
pub const master_max: u8 = 100;
pub const Target = struct { id: u32, value: u8 };
/// IDs name channel modules (or the master), never mutable row numbers.
pub const Action = union(enum) {
    play,
    stop,
    toggle,
    panic,
    select: u32,
    previous,
    next,
    scene: u8,
    launch,
    mute: u32,
    level: Target,
    nudge: struct { id: u32, steps: i8 },
    key: struct { pitch: u7, velocity: u7 },
    surface_bank: u2,
    parameter: struct { bank: u2, slot: u3, value: u8 },
    mix_bank: i8,
    step: u4,
    step_page: i8,
    lane: i8,
    sequence,
};
pub const Event = struct { link: Link, ns: u64, action: Action };

pub const Queue = struct {
    pub const capacity = 128;
    generations: std.enums.EnumArray(Source, u32) = .initFill(1),
    events: [capacity]Event = undefined,
    start: usize = 0,
    count: usize = 0,
    dropped: u32 = 0,
    release: bool = false,

    pub fn link(q: *const Queue, source: Source) Link {
        return .{ .source = source, .generation = q.generations.get(source) };
    }

    /// Old events must not be replayed when a cable returns.
    pub fn disconnect(q: *Queue, source: Source) void {
        q.generations.getPtr(source).* +%= 1;
    }

    pub fn push(q: *Queue, from: Link, ns: u64, action: Action) void {
        if (from.generation != q.generations.get(from.source)) return;
        const event = Event{ .link = from, .ns = ns, .action = action };
        if (q.count > 0 and (action == .level or action == .parameter)) {
            const last = &q.events[(q.start + q.count - 1) % capacity];
            const same = switch (action) {
                .level => |a| last.action == .level and last.action.level.id == a.id,
                .parameter => |a| last.action == .parameter and last.action.parameter.bank == a.bank and last.action.parameter.slot == a.slot,
                else => unreachable,
            };
            if (same and std.meta.eql(last.link, from)) {
                last.* = event;
                return;
            }
        }
        if (q.count == capacity) {
            const urgent = action == .stop or action == .panic;
            q.dropped +|= @intCast(capacity + @as(usize, @intFromBool(!urgent)));
            // Fail closed on an overload. A stale key-down must never sound
            // after its release was discarded, even if it was already queued.
            q.count = 0;
            q.release = true;
            if (!urgent) return;
        }
        q.events[(q.start + q.count) % capacity] = event;
        q.count += 1;
    }

    pub fn pop(q: *Queue) ?Event {
        while (q.count != 0) {
            const e = q.events[q.start];
            q.start = (q.start + 1) % capacity;
            q.count -= 1;
            if (e.link.generation == q.generations.get(e.link.source)) return e;
        }
        return null;
    }
};

pub const Text = struct {
    bytes: [48]u8 = @splat(0),
    len: u8 = 0,

    pub fn from(s: []const u8) Text {
        var t = Text{};
        var n = @min(s.len, t.bytes.len);
        while (n > 0 and n < s.len and s[n] & 0xc0 == 0x80) n -= 1;
        @memcpy(t.bytes[0..n], s[0..n]);
        t.len = @intCast(n);
        return t;
    }
    pub fn text(t: *const Text) []const u8 {
        return t.bytes[0..@min(t.len, t.bytes.len)];
    }
};
pub const Slot = struct {
    active: bool = false,
    name: Text = .{},
    kind: enum { knob, fader, button } = .knob,
    value: u8 = 0,
    display: Text = .{},
};
pub const Strip = struct {
    id: u32 = 0,
    name: Text = .{},
    level: u8 = 0,
    muted: bool = false,
};
pub const Steps = struct {
    available: bool = false,
    enabled: bool = false,
    reason: Text = .{},
    lane: Text = .{},
    lanes: usize = 0,
    page: usize = 0,
    pages: usize = 0,
    count: u8 = 0,
    valid: u16 = 0xffff,
    on: u16 = 0,
    current: ?u4 = null,
};

/// A snapshot owns every byte. Displays never borrow the rack or its meters.
pub const View = struct {
    playing: bool = false,
    channel: u32 = 0,
    master: u32 = 0,
    number: usize = 0,
    name: [104]u8 = @splat(0),
    len: usize = 0,
    level: u8 = 0,
    main: u8 = 0,
    muted: bool = false,
    scenes: u16 = 0,
    selected: ?u8 = null,
    peak: u8 = 0,
    input: u8 = 0,
    drops: u32 = 0,
    surface_bank: u2 = 0,
    bank_name: Text = .{},
    slots: [8]Slot = @splat(.{}),
    mix_bank: usize = 0,
    mix_banks: usize = 0,
    strips: [8]Strip = @splat(.{}),
    steps: Steps = .{},
};

/// Reserve only the documented CCs on the explicitly chosen channel. High
/// values are edges for buttons, continuous for absolute encoders.
pub const Mapping = struct {
    held: u128 = 0,

    pub fn control(m: *Mapping, q: *Queue, at: u64, v: *const View, cc: u7, value: u7) bool {
        const bit = @as(u128, 1) << cc;
        const before = m.held & bit != 0;
        if (value >= 64) m.held |= bit else m.held &= ~bit;
        const action: Action = switch (cc) {
            20 => .toggle,
            21 => .stop,
            22 => .previous,
            23 => .next,
            24 => .{ .mute = v.channel },
            25 => .panic,
            26, 27 => .{ .level = .{ .id = if (cc == 26) v.channel else v.master, .value = @intCast((@as(u16, value) * (if (cc == 26) track_max else master_max) + 63) / 127) } },
            32...47 => .{ .scene = cc - 32 },
            48...55 => blk: {
                const slot: u3 = @truncate(cc);
                const control_slot = v.slots[slot];
                if (!control_slot.active) return true;
                const button = control_slot.kind == .button;
                if (button and (value < 64 or before)) return true;
                const next: u8 = if (!button) value else if (control_slot.value >= 64) 0 else 127;
                break :blk .{ .parameter = .{ .bank = v.surface_bank, .slot = slot, .value = next } };
            },
            56...59 => .{ .surface_bank = @truncate(cc) },
            60, 61 => .{ .mix_bank = if (cc == 60) -1 else 1 },
            70...77 => blk: {
                const id = v.strips[cc - 70].id;
                if (id == 0) return true;
                break :blk .{ .level = .{ .id = id, .value = @intCast((@as(u16, value) * track_max + 63) / 127) } };
            },
            else => return false,
        };
        if (action == .level or action == .parameter or (value >= 64 and !before)) q.push(q.link(.midi), at, action);
        return true;
    }
};

test "hardware queue coalesces only adjacent same-source fader moves, preserving edges and epochs" {
    var q = Queue{};
    const link = q.link(.touch);
    q.push(link, 1, .{ .level = .{ .id = 4, .value = 8 } });
    q.push(link, 2, .{ .level = .{ .id = 4, .value = 12 } });
    q.push(link, 3, .{ .mute = 4 });
    q.push(link, 4, .{ .level = .{ .id = 4, .value = 8 } });
    try std.testing.expectEqual(3, q.count);
    const first = q.pop().?;
    try std.testing.expect(first.ns == 2 and first.action.level.value == 12);
    try std.testing.expect(q.pop().?.action == .mute);
    q.push(q.link(.panel), 5, .play);
    q.disconnect(.touch);
    q.push(link, 6, .stop);
    try std.testing.expect(q.pop().?.action == .play and q.pop() == null and !q.release);
    for (0..Queue.capacity + 1) |i| q.push(q.link(.touch), i, .{ .key = .{ .pitch = 60, .velocity = 88 } });
    try std.testing.expect(q.pop() == null and q.release and q.dropped == Queue.capacity + 1);
    for (0..Queue.capacity) |i| q.push(q.link(.touch), i, .toggle);
    q.push(q.link(.panel), Queue.capacity, .panic);
    try std.testing.expect(q.pop().?.action == .panic and q.pop() == null);
}

test "hardware remote faders and button edges leave ordinary controllers available" {
    var q = Queue{};
    var m = Mapping{};
    const v = View{ .channel = 47, .master = 1 };
    try std.testing.expect(!m.control(&q, 1, &v, 1, 127));
    for ([_]u7{ 127, 100, 0, 64 }) |value| try std.testing.expect(m.control(&q, 2, &v, 20, value));
    try std.testing.expectEqual(2, q.count);
    try std.testing.expect(m.control(&q, 3, &v, 26, 127));
    try std.testing.expect(q.pop().?.action == .toggle and q.pop().?.action == .toggle);
    try std.testing.expectEqual(Target{ .id = 47, .value = track_max }, q.pop().?.action.level);
}

test "hardware bank mapping captures the correct source and coalesces only the same continuous destination" {
    var q = Queue{};
    var m = Mapping{};
    var v = View{ .surface_bank = 1 };
    v.slots[0] = .{ .active = true, .kind = .fader };
    v.slots[7] = .{ .active = true, .kind = .button, .value = 127 };
    v.strips[7].id = 512;
    for ([_]u7{ 32, 0, 76 }) |value| try std.testing.expect(m.control(&q, 1, &v, 48, value));
    v.surface_bank = 2;
    try std.testing.expect(m.control(&q, 2, &v, 48, 0));
    try std.testing.expect(m.control(&q, 3, &v, 49, 34));
    for ([_]u7{ 127, 100, 25 }) |value| try std.testing.expect(m.control(&q, 4, &v, 55, value));
    for ([_]u7{ 59, 60, 61, 70, 77 }) |cc| try std.testing.expect(m.control(&q, 5, &v, cc, 127));
    try std.testing.expect(!m.control(&q, 6, &v, 64, 127));
    const first = q.pop().?.action.parameter;
    try std.testing.expect(first.bank == 1 and first.slot == 0 and first.value == 76);
    const second = q.pop().?.action.parameter;
    try std.testing.expect(second.bank == 2 and second.slot == 0 and second.value == 0);
    const third = q.pop().?.action.parameter;
    try std.testing.expect(third.slot == 7 and third.value == 0);
    try std.testing.expectEqual(3, q.pop().?.action.surface_bank);
    try std.testing.expectEqual(-1, q.pop().?.action.mix_bank);
    try std.testing.expectEqual(1, q.pop().?.action.mix_bank);
    try std.testing.expectEqual(Target{ .id = 512, .value = track_max }, q.pop().?.action.level);
    try std.testing.expectEqual(null, q.pop());
}
