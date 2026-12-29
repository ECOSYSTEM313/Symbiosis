//! MIDI over Bluetooth LE, as every system understands it. The Mac and Linux speak this
//! themselves, so this is for the controllers. A packet begins with the upper six bits
//! of a clock in milliseconds, and the lower seven stand in front of every message.
const std = @import("std");

pub const service = "03B80E5A-EDE8-4B33-A751-6CE34EC4C700";
pub const characteristic = "7772E5DB-3868-4112-A1A9-F2669D106BF3";

fn sizeOf(status: u8) ?usize {
    return switch (status) {
        0x80...0xbf, 0xe0...0xef, 0xf2 => 3,
        0xc0...0xdf, 0xf1, 0xf3 => 2,
        0xf6, 0xf8...0xff => 1,
        else => null,
    };
}
fn high(ms: u64) u8 {
    return 0x80 | @as(u8, @truncate(ms >> 7 & 0x3f));
}
fn low(ms: u64) u8 {
    return 0x80 | @as(u8, @truncate(ms & 0x7f));
}

/// Collects short messages for one packet.
pub const Writer = struct {
    buf: []u8,
    len: usize = 0,
    last: u64 = 0,

    /// False if it does not go into this packet any more, or is no whole message.
    pub fn add(w: *Writer, ms: u64, message: []const u8) bool {
        if (message.len == 0 or sizeOf(message[0]) != message.len) return false;
        for (message[1..]) |b| if (b > 127) return false;
        const first = w.len == 0;
        // The lower bits may go around once at most, and never back.
        if (!first and (ms < w.last or ms - w.last > 127)) return false;
        if (w.buf.len < w.len + @intFromBool(first) + 1 + message.len) return false;
        if (first) {
            w.buf[0] = high(ms);
            w.len = 1;
        }
        w.buf[w.len] = low(ms);
        @memcpy(w.buf[w.len + 1 ..][0..message.len], message);
        w.len += 1 + message.len;
        w.last = ms;
        return true;
    }
    pub fn written(w: *const Writer) ?[]const u8 {
        return if (w.len > 0) w.buf[0..w.len] else null;
    }
};
/// System exclusive data, from F0 to F7, in as many packets as it needs.
pub const Long = struct {
    bytes: []const u8,
    at: usize = 0,

    pub fn init(bytes: []const u8) ?Long {
        if (bytes.len < 2 or bytes[0] != 0xf0 or bytes[bytes.len - 1] != 0xf7) return null;
        for (bytes[1 .. bytes.len - 1]) |b| if (b > 127) return null;
        return .{ .bytes = bytes };
    }
    pub fn next(l: *Long, ms: u64, buf: []u8) ?[]const u8 {
        if (l.at == l.bytes.len or buf.len < 4) return null;
        buf[0] = high(ms);
        var n: usize = 1;
        if (l.at == 0) {
            buf[1..3].* = .{ low(ms), 0xf0 };
            n = 3;
            l.at = 1;
        }
        const data = l.bytes[l.at .. l.bytes.len - 1];
        const fits = @min(data.len, buf.len - n);
        @memcpy(buf[n..][0..fits], data[0..fits]);
        n += fits;
        l.at += fits;
        if (l.at == l.bytes.len - 1 and buf.len - n >= 2) {
            buf[n..][0..2].* = .{ low(ms), 0xf7 };
            n += 2;
            l.at += 1;
        }
        return buf[0..n];
    }
};

/// One message, or a piece of long data, with the 13 bits of its clock.
pub const Event = struct { ms: u13, len: usize, short: [3]u8 = @splat(0), long: ?[]const u8 = null };
pub const Reader = struct {
    /// Long data goes on in the next packet.
    long: bool = false,

    pub fn read(r: *Reader, packet: []const u8) Packet {
        // Data in front of the first clock only makes sense within long data.
        const sound = packet.len > 1 and packet[0] & 0xc0 == 0x80 and (packet[1] > 127 or r.long);
        return .{ .reader = r, .bytes = if (sound) packet else &.{}, .up = if (sound) @truncate(packet[0]) else 0 };
    }
};
pub const Packet = struct {
    reader: *Reader,
    bytes: []const u8,
    at: usize = 1,
    up: u6,
    down: ?u7 = null,
    /// A message may leave this out if it is the same as before.
    status: u8 = 0,

    fn time(p: *const Packet) u13 {
        return @as(u13, p.up) << 7 | (p.down orelse 0);
    }
    fn clock(p: *Packet, b: u8) void {
        const now: u7 = @truncate(b);
        if (p.down) |was| if (now < was) {
            p.up +%= 1;
        };
        p.down = now;
    }
    fn stop(p: *Packet) ?Event {
        p.at = p.bytes.len;
        return null;
    }
    /// From here to the next byte that is no data.
    fn data(p: *Packet, from: usize) Event {
        while (p.at < p.bytes.len and p.bytes[p.at] < 128) p.at += 1;
        return .{ .ms = p.time(), .len = p.at - from, .long = p.bytes[from..p.at] };
    }
    /// Whatever is broken ends the packet. The next one is read again.
    pub fn next(p: *Packet) ?Event {
        if (p.at >= p.bytes.len) return null;
        if (p.bytes[p.at] < 128) {
            if (p.reader.long) return p.data(p.at);
        } else {
            p.clock(p.bytes[p.at]);
            p.at += 1;
            if (p.at == p.bytes.len) return null;
            const b = p.bytes[p.at];
            if (b > 127) {
                p.at += 1;
                if (b == 0xf7) {
                    if (!p.reader.long) return p.stop();
                    p.reader.long = false;
                    return .{ .ms = p.time(), .len = 1, .long = p.bytes[p.at - 1 ..][0..1] };
                }
                if (b == 0xf0) {
                    p.reader.long = true;
                    p.status = 0;
                    return p.data(p.at - 1);
                }
                // A clock may tick within long data. Anything else has broken it off.
                if (b < 0xf8) p.reader.long = false;
                if (b >= 0xf0) return p.message(b);
                p.status = b;
            } else if (p.reader.long) return p.data(p.at);
        }
        return p.message(p.status);
    }
    fn message(p: *Packet, status: u8) ?Event {
        const size = sizeOf(status) orelse return p.stop();
        if (status < 0x80 or p.bytes.len - p.at < size - 1) return p.stop();
        var e = Event{ .ms = p.time(), .len = size };
        e.short[0] = status;
        for (p.bytes[p.at..][0 .. size - 1], e.short[1..][0 .. size - 1]) |b, *to| {
            if (b > 127) return p.stop();
            to.* = b;
        }
        p.at += size - 1;
        return e;
    }
};
