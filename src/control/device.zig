//! The side of a controller. It keeps what it has to show and the commands that wait
//! for the radio. One owner, no allocation, about 3 KB.
const std = @import("std");
const wire = @import("wire.zig");
const State = wire.State;
const Device = @This();
pub const capacity = 32;

state: State = .{},
phase: enum { greeting, waiting, open, refused } = .greeting,
wants: wire.Wants = .{},
/// What has changed since somebody asked: the parts of the state, then its texts.
fresh: std.StaticBitSet(State.cells + wire.What.count) = .empty,
queue: [capacity]wire.Command = undefined,
start: usize = 0,
count: usize = 0,
sent: u8 = 0,
heard: u8 = 0,
again: bool = false,
/// What this controller is called, and the computer that it plays.
name: wire.Text = .{},
host: wire.Text = .{},
part: ?struct { what: u8, text: wire.Text = .{}, at: u8 = 0 } = null,

/// Symbiosis listens from now on: it has subscribed to the events.
pub fn begin(d: *Device, wants: wire.Wants) void {
    d.* = .{ .wants = wants, .name = d.name };
}
pub fn ready(d: *const Device) bool {
    return d.phase == .open;
}
/// Asks for something. False if nobody listens or too much waits already. Of a value
/// that is still waiting only the last one counts.
pub fn push(d: *Device, c: wire.Command) bool {
    if (d.phase != .open) return false;
    if (d.count > 0) {
        const last = &d.queue[(d.start + d.count - 1) % capacity];
        switch (c) {
            .set => |a| if (last.* == .set and last.set.bank == a.bank and last.set.slot == a.slot) {
                last.* = c;
                return true;
            },
            .level => |a| if (last.* == .level and last.level.id == a.id) {
                last.* = c;
                return true;
            },
            .turn => |a| if (last.* == .turn and last.turn.bank == a.bank and last.turn.slot == a.slot) {
                last.turn.steps +|= a.steps;
                return true;
            },
            else => {},
        }
    }
    if (d.count == capacity) return false;
    d.queue[(d.start + d.count) % capacity] = c;
    d.count += 1;
    return true;
}
/// The controls as they lie in front of the player. They aim at what is shown now.
pub fn set(d: *Device, slot: u3, value: u16) bool {
    if (d.state.slots[slot].kind == .empty or !d.push(.{ .set = .{ .bank = d.bank() orelse return false, .slot = slot, .value = value } })) return false;
    d.state.slots[slot].value = value;
    return true;
}
pub fn turn(d: *Device, slot: u3, steps: i16) bool {
    if (d.state.slots[slot].kind == .empty) return false;
    return d.push(.{ .turn = .{ .bank = d.bank() orelse return false, .slot = slot, .steps = steps } });
}
pub fn fade(d: *Device, strip: u3, value: u16) bool {
    const s = &d.state.strips[strip];
    if (s.id == 0 or !d.push(.{ .level = .{ .id = s.id, .value = value } })) return false;
    s.level = value;
    return true;
}
/// Any fader by the number of its channel, shown at once.
pub fn level(d: *Device, id: u32, value: u16) bool {
    if (id == 0 or !d.push(.{ .level = .{ .id = id, .value = value } })) return false;
    const s = &d.state;
    for (&s.strips) |*x| if (x.id == id) {
        x.level = value;
    };
    if (id == s.song.channel) s.levels.track = value;
    if (id == s.song.master) s.levels.main = value;
    return true;
}
pub fn mute(d: *Device, strip: u3) bool {
    const id = d.state.strips[strip].id;
    return id != 0 and d.push(.{ .mute = id });
}
pub fn select(d: *Device, strip: u3) bool {
    const id = d.state.strips[strip].id;
    return id != 0 and d.push(.{ .select = id });
}
pub fn step(d: *Device, i: u4) bool {
    return d.state.steps.valid >> i & 1 != 0 and d.push(.{ .step = .{ .place = d.state.steps.place, .step = i } });
}
fn bank(d: *const Device) ?u2 {
    return std.math.cast(u2, d.state.banks.knobs);
}
/// One part that has to be drawn again.
pub fn changed(d: *Device) ?usize {
    const i = d.fresh.findFirstSet() orelse return null;
    d.fresh.unset(i);
    return i;
}

/// The next frame to send, if there is one. A frame that was asked for has to be sent.
pub fn next(d: *Device, buf: []u8) ?[]const u8 {
    if (buf.len < wire.least_frame) return null;
    var w = wire.Writer.init(buf, d.sent);
    if (d.phase == .greeting) {
        _ = w.add(wire.Command{ .hello = .{ .wants = @bitCast(d.wants) } });
        const name = wire.Text.cut(d.name.text(), w.free() -| 2);
        if (name.len > 0) _ = w.add(wire.Command{ .name = name });
        d.phase = .waiting;
    }
    if (d.phase == .open) {
        if (d.again and w.add(@as(wire.Command, .again))) d.again = false;
        while (d.count > 0 and w.add(d.queue[d.start])) {
            d.start = (d.start + 1) % capacity;
            d.count -= 1;
        }
    }
    const frame = w.written() orelse return null;
    d.sent +%= 1;
    return frame;
}
pub fn receive(d: *Device, frame: []const u8) void {
    if (frame.len == 0) return;
    // Without one of them, what is shown may be wrong. All of it comes again.
    if (d.phase == .open and frame[0] != d.heard) {
        d.again = true;
        d.part = null;
    }
    d.heard = frame[0] +% 1;
    var r = wire.Reader(wire.Report).init(frame);
    while (r.next()) |x| switch (x) {
        .welcome => |a| d.phase = if (a.accepted) .open else .refused,
        .host => |s| if (std.unicode.utf8ValidateSlice(s)) {
            d.host = .from(s);
        },
        .text => |a| if (d.phase == .open) d.piece(a.what, a.total, a.offset, a.bytes),
        else => if (d.phase == .open) if (d.state.take(&x)) |i| d.fresh.set(i),
    };
}
fn piece(d: *Device, what: u8, total: u8, offset: u8, bytes: []const u8) void {
    if (what >= wire.What.count or total > wire.Text.room) return;
    if (offset == 0) d.part = .{ .what = what };
    const p = if (d.part) |*p| p else return;
    // A piece that begins behind the end of its own text is as wrong as one that is
    // too long.
    if (p.what != what or p.at != offset or offset > total or bytes.len > total - offset) {
        d.part = null;
        return;
    }
    @memcpy(p.text.bytes[offset..][0..bytes.len], bytes);
    p.at += @intCast(bytes.len);
    if (p.at < total) return;
    p.text.len = total;
    d.state.texts[what] = p.text;
    d.fresh.set(State.cells + @as(usize, what));
    d.part = null;
}
