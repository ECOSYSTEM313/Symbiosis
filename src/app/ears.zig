//! Which MIDI device plays which track. A track can have a device of its own,
//! or some of its channels, and hears them at all times. Whatever is left over
//! plays the track that is open, and so do the keys of the computer.
const std = @import("std");
const sig = @import("../rack/signal.zig");
const Track = @import("../rack/track.zig");
const Label = @import("../rack/label.zig");
const Session = @import("session.zig");

pub const Source = struct {
    pub const From = enum { open, all, one };
    from: From = .open,
    /// By name, so that it is found again after it was unplugged.
    device: Label = .{},
    /// From 1 to 16, or 0 for all of them.
    channel: u5 = 0,

    pub fn same(a: *const Source, b: *const Source) bool {
        return a.from == b.from and a.channel == b.channel and std.mem.eql(u8, a.device.text(), b.device.text());
    }
    fn channels(x: *const Source) u16 {
        return if (x.channel == 0) 0xffff else @as(u16, 1) << @intCast(x.channel - 1);
    }
    fn has(x: *const Source, port: *const Label) bool {
        return switch (x.from) {
            .open => false,
            .all => true,
            .one => std.mem.eql(u8, port.text(), x.device.text()),
        };
    }
};
/// The lane that keys play on a track: the one it remembers, unless nothing in
/// the rack hears it any more.
pub fn laneOf(s: *const Session, i: usize) u2 {
    const x = &s.strips.items[i];
    const off = s.unheard(i);
    return if (off == 0xf or off >> x.keys & 1 == 0 or i == s.open.strip) x.keys else @intCast(@ctz(~off));
}
/// Tells every track what it hears from now on.
pub fn arm(s: *Session) void {
    for (s.strips.items, 0..) |*x, i| if (x.sort() == .midi) {
        const t = x.module.state.track;
        const open = i == s.open.strip;
        const own_lane = laneOf(s, i);
        t.lane.store(own_lane, .monotonic);
        t.tenth.store(if (s.drummed(i)) Track.drum_lane else own_lane, .monotonic);
        for (&t.hears, 0..) |*to, p| {
            var heard: u16 = if (open) 0xffff else 0;
            if (p != sig.computer) {
                const port = &s.ports[p];
                if (x.source.from == .open) heard &= x.source.channels();
                // The others take theirs away from the open track.
                for (s.strips.items) |*y| if (y.sort() == .midi and y.source.has(port)) {
                    heard &= ~y.source.channels();
                };
                if (x.source.has(port)) heard = x.source.channels();
                // Nothing is plugged in here.
                if (port.len == 0) heard = 0;
            }
            to.store(heard, .monotonic);
        }
        t.recording.store((open or x.source.from != .open) and s.capture, .release);
    };
}
/// What a track can listen to: the first two, and every device by its name.
pub fn count(s: *const Session) usize {
    var n: usize = 2;
    for (&s.ports) |*p| n += @intFromBool(p.len > 0);
    return n;
}
fn nth(s: *const Session, k: usize) Source {
    if (k < 2) return .{ .from = if (k == 0) .open else .all };
    var left = k - 2;
    for (&s.ports) |*p| if (p.len > 0) {
        if (left == 0) return .{ .from = .one, .device = p.* };
        left -= 1;
    };
    return .{};
}
pub fn next(s: *Session, i: usize, by: i32) void {
    const x = &s.strips.items[i].source;
    const n: i32 = @intCast(count(s));
    // One that is not there stands before the first device.
    var now: i32 = if (by > 0) 1 else 2;
    for (0..count(s)) |k| {
        var y = nth(s, k);
        y.channel = x.channel;
        if (y.same(x)) now = @intCast(k);
    }
    const channel = x.channel;
    x.* = nth(s, @intCast(@mod(now + by, n)));
    x.channel = channel;
    s.arm();
}
pub fn setChannel(s: *Session, i: usize, to: i32) void {
    s.strips.items[i].source.channel = @intCast(@mod(to, 17));
    s.arm();
}
/// Whether the device of a track is there.
pub fn there(s: *const Session, x: *const Source) bool {
    if (x.from != .one) return true;
    for (&s.ports) |*p| if (p.len > 0 and std.mem.eql(u8, p.text(), x.device.text())) return true;
    return false;
}
pub fn name(x: *const Source) []const u8 {
    return switch (x.from) {
        .open => "When open",
        .all => "All devices",
        .one => x.device.text(),
    };
}
