const std = @import("std");
const tl = @import("timeline.zig");
const o = @import("polyphony/orchestration.zig");
pub const Event = struct { tick: u32, channel: u4, pitch: u7, velocity: u7, on: bool };
pub const SampleEvent = struct { frame: u32, channel: u4, pitch: u7, velocity: u7, on: bool };
pub const Error = error{ BufferTooSmall, InvalidSpan, InvalidWindow, Discontinuity };
fn less(_: void, a: Event, b: Event) bool {
    if (a.tick != b.tick) return a.tick < b.tick;
    if (a.on != b.on) return !a.on;
    if (a.channel != b.channel) return a.channel < b.channel;
    return a.pitch < b.pitch;
}
/// Worker-only: pre-sort note attacks/releases once. Call with normalized spans.
pub fn prepare(notes: []const tl.Span, parts: []const o.Part, out: []Event) Error![]const Event {
    if (notes.len > out.len / 2) return error.BufferTooSmall;
    for (notes, 0..) |n, i| {
        if (n.voice >= parts.len or n.on >= n.off or n.velocity == 0) return error.InvalidSpan;
        const ch = parts[n.voice].channel;
        out[2 * i] = .{ .tick = n.on, .channel = ch, .pitch = n.midi, .velocity = n.velocity, .on = true };
        out[2 * i + 1] = .{ .tick = n.off, .channel = ch, .pitch = n.midi, .velocity = 0, .on = false };
    }
    std.mem.sort(Event, out[0 .. notes.len * 2], {}, less);
    return out[0 .. notes.len * 2];
}
fn lowerBound(events: []const Event, tick: u32) usize {
    var lo: usize = 0;
    var hi = events.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        if (events[mid].tick < tick) lo = mid + 1 else hi = mid;
    }
    return lo;
}
pub const Cursor = struct {
    index: usize = 0,
    next_tick: u32 = 0,
    bound: bool = false,
    active: [16][128]bool = @splat(@splat(false)),
    /// Caller must panic before seeking/replacing a playing snapshot.
    pub fn seek(self: *Cursor, events: []const Event, tick: u32) Error!void {
        for (self.active) |channel| for (channel) |is_on| {
            if (is_on) return error.Discontinuity;
        };
        self.index = lowerBound(events, tick);
        self.next_tick = tick;
        self.bound = true;
    }
    /// Half-open integer tick window. Host supplies its tempo-map-derived tick
    /// endpoints; linear interpolation is only exact under constant tempo.
    /// Unmatched note-offs after seeking are suppressed (no note chase).
    /// Failure leaves cursor untouched. No sort/alloc/lock/I/O.
    pub fn block(self: *Cursor, events: []const Event, start: u32, end: u32, frames: u32, out: []SampleEvent) Error![]SampleEvent {
        if (end <= start or frames == 0) return error.InvalidWindow;
        if (!self.bound or self.next_tick != start or self.index > events.len) return error.Discontinuity;
        if (self.index < events.len and events[self.index].tick < start) return error.Discontinuity;
        var stop = self.index;
        while (stop < events.len and events[stop].tick < end) : (stop += 1) {}
        if (stop - self.index > out.len) return error.BufferTooSmall;
        var used: usize = 0;
        for (events[self.index..stop]) |e| {
            if (!e.on and !self.active[e.channel][e.pitch]) continue;
            const frame: u32 = @intCast(@as(u64, e.tick - start) * frames / (end - start));
            out[used] = .{ .frame = frame, .channel = e.channel, .pitch = e.pitch, .velocity = e.velocity, .on = e.on };
            self.active[e.channel][e.pitch] = e.on;
            used += 1;
        }
        self.index = stop;
        self.next_tick = end;
        return out[0..used];
    }
    /// Call at stop, loop wrap, seek, or before retiring a snapshot.
    pub fn panic(self: *Cursor, out: []SampleEvent) Error![]SampleEvent {
        var needed: usize = 0;
        for (self.active) |channel| for (channel) |is_on| {
            if (is_on) needed += 1;
        };
        if (out.len < needed) return error.BufferTooSmall;
        var i: usize = 0;
        for (&self.active, 0..) |*channel, ch| for (channel, 0..) |*is_on, n| {
            if (is_on.*) {
                out[i] = .{ .frame = 0, .channel = @intCast(ch), .pitch = @intCast(n), .velocity = 0, .on = false };
                i += 1;
                is_on.* = false;
            }
        };
        self.bound = false;
        return out[0..i];
    }
};
/// Owns its event data; no borrowed workspace slice crosses thread boundary.
pub const Snapshot = struct {
    storage: [tl.max_notes * 2]Event = undefined,
    len: usize = 0,
    duration: u32 = 0,
    revision: u64 = 0,
    pub fn load(self: *Snapshot, notes: []const tl.Span, parts: []const o.Part, duration: u32, revision: u64) Error!void {
        for (notes) |n| if (n.off > duration) return error.InvalidSpan;
        const prepared = try prepare(notes, parts, &self.storage);
        self.len = prepared.len;
        self.duration = duration;
        self.revision = revision;
    }
    pub fn events(self: *const Snapshot) []const Event {
        return self.storage[0..self.len];
    }
};
