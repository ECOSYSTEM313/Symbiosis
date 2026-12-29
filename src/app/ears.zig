//! Which MIDI device plays which track. A track can have a device of its own,
//! or some of its channels, and hears them at all times. Whatever is left over
//! plays the track that is open, and so do the keys of the computer. A track also
//! hears what a cable brings to it: the notes of a Starling, that is of a voice or a
//! guitar, or of anything else in the rack that gives notes.
const std = @import("std");
const sig = @import("../rack/signal.zig");
const Track = @import("../rack/track.zig");
const Label = @import("../rack/label.zig");
const Chain = @import("chain.zig");
const Module = @import("../rack/module.zig");
const Patch = @import("../rack/patch.zig");
const Session = @import("session.zig");

pub const Source = struct {
    pub const From = enum { open, all, one };
    from: From = .open,
    /// By name, so that it is found again after it was unplugged.
    device: Label = .{},
    /// From 1 to 16, or 0 for all of them.
    channel: u5 = 0,
    zone: @import("midi").Mpe.Zone = .{},

    pub fn same(a: *const Source, b: *const Source) bool {
        return a.from == b.from and a.zone == b.zone and a.channel == b.channel and std.mem.eql(u8, a.device.text(), b.device.text());
    }
    fn channels(x: *const Source) u16 {
        if (x.zone.mode != .off) return x.zone.mask();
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
        t.zone.store(@bitCast(x.source.zone), .release);
        t.tenth.store(if (s.drummed(i)) Track.drum_lane else own_lane, .monotonic);
        for (t.hears[0..sig.cable], 0..) |*to, p| {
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
        t.recording.store((open or own(s, i)) and s.capture, .release);
    };
}
/// What is plugged into a track, if anything is.
pub fn plugged(s: *const Session, i: usize) ?Patch.Cable {
    const x = &s.strips.items[i];
    if (x.sort() != .midi) return null;
    return for (s.patch.cables.items) |c| {
        if (!c.muted and c.to == x.module.id and x.module.inputType(c.input) == .notes) break c;
    } else null;
}
/// Whether something plays a track that does not care which one is open.
pub fn own(s: *const Session, i: usize) bool {
    return s.strips.items[i].source.from != .open or plugged(s, i) != null;
}
/// What a track can listen to: the first two, every device by its name, and every
/// Starling.
pub fn count(s: *const Session) usize {
    return devices(s) + birds(s);
}
fn birds(s: *const Session) usize {
    var n: usize = 0;
    for (s.patch.modules.items) |m| n += @intFromBool(m.kind == .starling);
    return n;
}
fn devices(s: *const Session) usize {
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
fn bird(s: *const Session, k: usize) *Module {
    var left = k;
    for (s.patch.modules.items) |m| if (m.kind == .starling) {
        if (left == 0) return m;
        left -= 1;
    };
    unreachable;
}
pub fn next(s: *Session, i: usize, by: i32) !void {
    const x = &s.strips.items[i].source;
    const n: i32 = @intCast(count(s));
    const all = devices(s);
    const cable = plugged(s, i);
    // One that is not there stands before the first device.
    var now: i32 = if (by > 0) 1 else 2;
    for (0..all) |k| {
        var y = nth(s, k);
        y.channel = x.channel;
        y.zone = x.zone;
        if (y.same(x)) now = @intCast(k);
    }
    if (cable) |c| for (0..birds(s)) |k| if (bird(s, k).id == c.from) {
        now = @intCast(all + k);
    };
    for (0..@intCast(n)) |_| {
        now = @mod(now + by, n);
        const k: usize = @intCast(now);
        if (k >= all) {
            // The one that hears this very track is passed over.
            plug(s, i, bird(s, k - all)) catch |e| if (e == error.NoteLoop) continue else return e;
            break;
        }
        if (cable != null) try unplug(s, i);
        const channel = x.channel;
        const zone = x.zone;
        x.* = nth(s, k);
        x.channel = channel;
        x.zone = zone;
        break;
    }
    s.arm();
}
/// The notes of a module lead to a track, instead of whatever did before.
pub fn plug(s: *Session, i: usize, m: *Module) !void {
    const x = &s.strips.items[i];
    const old = try s.patch.alloc.dupe(Patch.Cable, s.patch.cables.items);
    defer s.patch.alloc.free(old);
    try s.patch.cables.ensureUnusedCapacity(s.patch.alloc, 1);
    s.unplug(x.module.id);
    errdefer Chain.restore(s, old);
    try s.patch.connect(m, if (m.kind == .starling) Module.Starling.notes else m.mouth(), x.module, 0);
    try s.engine.publish(&s.patch);
    x.source = .{ .channel = x.source.channel, .zone = x.source.zone };
    s.arm();
}
fn unplug(s: *Session, i: usize) !void {
    s.unplug(s.strips.items[i].module.id);
    try s.engine.publish(&s.patch);
}
/// Another track, with an instrument, that plays what a Starling hears.
pub fn follow(s: *Session, id: u32) !void {
    const m = s.patch.find(id) orelse return;
    try s.addStrip(.synth);
    try plug(s, s.open.strip, m);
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
/// The same for all that a track hears.
pub fn from(s: *const Session, i: usize, buf: *[Label.room + 24]u8) []const u8 {
    const c = plugged(s, i) orelse return name(&s.strips.items[i].source);
    const m = s.patch.find(c.from).?;
    var room: [Label.room + 8]u8 = undefined;
    const where = if (s.stripOf(m.id)) |k| s.title(k, &room) else "Master";
    return std.fmt.bufPrint(buf, "{s}: {s}", .{ m.title(), where }) catch m.title();
}
pub fn name(x: *const Source) []const u8 {
    return switch (x.from) {
        .open => "When open",
        .all => "All devices",
        .one => x.device.text(),
    };
}
