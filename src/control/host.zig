//! The side of Symbiosis: one for each connected controller. It keeps what the
//! controller shows and sends what is different by now. So nothing has to be queued,
//! a slow connection only skips values in between, and what was lost comes again.
const std = @import("std");
const wire = @import("wire.zig");
const State = wire.State;
const Host = @This();
const rest = 400 * std.time.ns_per_ms;

phase: enum { waiting, open, refused } = .waiting,
wants: wire.Wants = .{},
shadow: State = .{},
known: std.StaticBitSet(State.cells) = .empty,
known_texts: std.StaticBitSet(wire.What.count) = .empty,
text: ?struct { what: u8, at: u8, text: wire.Text } = null,
greets: bool = false,
/// What this computer is called, and the controller.
name: wire.Text = .{},
device: wire.Text = .{},
sent: u8 = 0,
heard: u8 = 0,
/// Frames that never came, and those that made no sense.
lost: u32 = 0,
bad: u32 = 0,
/// Until when somebody has a hand on it, and what it was then. It gets nothing back
/// before that, or a fader would work against the finger.
slots: [8]Touch = @splat(.{}),
strips: [8]Touch = @splat(.{}),
levels: u64 = 0,
const Touch = struct { until: u64 = 0, of: u32 = 0, level: u16 = 0 };

pub const Commands = struct {
    host: *Host,
    reader: wire.Reader(wire.Command),
    now: u64,
    /// What the controller wants from the song. Greetings are dealt with here.
    pub fn next(c: *Commands) ?wire.Command {
        const h = c.host;
        while (c.reader.next()) |x| switch (x) {
            .hello => |hello| {
                h.phase = if (hello.least <= wire.version and hello.version >= 1) .open else .refused;
                h.wants = @bitCast(hello.wants);
                h.greets = true;
                h.sent = 0;
                h.forget();
            },
            .again => h.forget(),
            .name => |s| if (std.unicode.utf8ValidateSlice(s)) {
                h.device = .from(s);
            },
            else => {
                if (h.phase != .open) continue;
                h.touch(&x, c.now);
                return x;
            },
        };
        if (c.reader.bad) h.bad +|= 1;
        c.reader.bad = false;
        return null;
    }
};
pub fn receive(h: *Host, frame: []const u8, now: u64) Commands {
    if (frame.len > 0) {
        if (h.phase == .open) h.lost +|= frame[0] -% h.heard;
        h.heard = frame[0] +% 1;
    }
    return .{ .host = h, .reader = .init(frame), .now = now };
}
fn forget(h: *Host) void {
    h.known = .empty;
    h.known_texts = .empty;
    h.text = null;
}
fn touch(h: *Host, x: *const wire.Command, now: u64) void {
    const until = now +| rest;
    switch (x.*) {
        .set => |a| {
            h.slots[a.slot] = .{ .until = until, .of = a.bank };
            h.known.unset(State.first_slot + @as(usize, a.slot));
        },
        .level => |a| {
            for (&h.shadow.strips, &h.strips, 0..) |*s, *t, i| if (s.id == a.id) {
                t.* = .{ .until = until, .of = a.id, .level = a.value };
                h.known.unset(State.first_strip + i);
            };
            if (a.id == h.shadow.song.channel or a.id == h.shadow.song.master) {
                h.levels = until;
                h.known.unset(State.levels_cell);
            }
        },
        // Steps are counted here, so the controller has to hear where that has led.
        else => {},
    }
}
fn rests(h: *const Host, s: *const State, i: usize, now: u64) bool {
    return switch (i) {
        State.levels_cell => now < h.levels and s.song.channel == h.shadow.song.channel,
        State.first_slot...State.first_strip - 1 => blk: {
            const t = &h.slots[i - State.first_slot];
            break :blk now < t.until and t.of == s.banks.knobs;
        },
        State.first_strip...State.first_strip + 7 => blk: {
            const t = &h.strips[i - State.first_strip];
            break :blk now < t.until and t.of == s.strips[i - State.first_strip].id;
        },
        else => false,
    };
}

/// The next frame, if there is anything to say. Ask again until there is none, as long
/// as the connection takes more. A frame that was asked for has to be sent.
pub fn next(h: *Host, s: *const State, now: u64, buf: []u8) ?[]const u8 {
    if (h.phase == .waiting or buf.len < wire.least_frame) return null;
    var w = wire.Writer.init(buf, h.sent);
    h.fill(&w, s, now);
    const frame = w.written() orelse return null;
    h.sent +%= 1;
    return frame;
}
fn fill(h: *Host, w: *wire.Writer, s: *const State, now: u64) void {
    if (h.greets) {
        _ = w.add(wire.Report{ .welcome = .{ .accepted = h.phase == .open } });
        const name = wire.Text.cut(h.name.text(), w.free() -| 2);
        if (h.phase == .open and name.len > 0) _ = w.add(wire.Report{ .host = name });
        h.greets = false;
    }
    if (h.phase != .open) return;
    for (0..State.cells) |i| {
        if (!wire.wanted(h.wants, i)) continue;
        var new = s.cell(i);
        if (h.rests(s, i, now)) {
            // The lamp of a strip does not wait for the finger on its fader.
            if (i < State.first_strip or i >= State.first_strip + 8) continue;
            const k = i - State.first_strip;
            if (s.strips[k].muted == h.shadow.strips[k].muted) continue;
            new.strip.strip.level = h.strips[k].level;
            if (!w.add(new)) return;
            _ = h.shadow.take(&new);
            continue;
        }
        if (h.known.isSet(i) and std.meta.eql(new, h.shadow.cell(i))) continue;
        if (!w.add(new)) return;
        _ = h.shadow.take(&new);
        h.known.set(i);
    }
    while (true) {
        if (h.text == null) h.text = for (&s.texts, &h.shadow.texts, 0..) |*new, *old, i| {
            if (!wire.wantedText(h.wants, i)) continue;
            if (!h.known_texts.isSet(i) or !std.mem.eql(u8, new.text(), old.text())) break .{ .what = @intCast(i), .at = 0, .text = new.* };
        } else return;
        const t = &h.text.?;
        const all = t.text.text();
        // Kind, length, and the three numbers of a piece.
        const n = @min(all.len - t.at, w.free() -| 5);
        if (n == 0 and all.len > 0 or !w.add(wire.Report{ .text = .{ .what = t.what, .total = @intCast(all.len), .offset = t.at, .bytes = all[t.at..][0..n] } })) return;
        t.at += @intCast(n);
        if (t.at < all.len) return;
        h.shadow.texts[t.what] = t.text;
        h.known_texts.set(t.what);
        h.text = null;
    }
}
