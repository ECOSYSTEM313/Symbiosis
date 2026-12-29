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
        if (q.count > 0 and action == .level) {
            const last = &q.events[(q.start + q.count - 1) % capacity];
            if (last.action == .level and last.action.level.id == action.level.id and std.meta.eql(last.link, from)) {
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
            else => return false,
        };
        if (action == .level or (value >= 64 and !before)) q.push(q.link(.midi), at, action);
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
