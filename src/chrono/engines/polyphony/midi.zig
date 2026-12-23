const std = @import("std");
const o = @import("orchestration.zig");
pub const Error = error{ InvalidConfig, InvalidNote, DuplicateChannel, Overlap, BufferTooSmall, DeltaTooLarge, Overflow };
pub const Message = struct { tick: u32, note: u7, velocity: u7, on: bool };
pub const Config = struct { bpm: u16 = 120, numerator: u8 = 4, denominator_power: u8 = 2, ppq: u16 = 960, duration: u32 = 0 };
const Writer = struct {
    buf: []u8,
    pos: usize = 0,
    fn bytes(self: *Writer, b: []const u8) Error!void {
        if (b.len > self.buf.len - self.pos) return error.BufferTooSmall;
        @memcpy(self.buf[self.pos .. self.pos + b.len], b);
        self.pos += b.len;
    }
    fn byte(self: *Writer, b: u8) Error!void {
        try self.bytes(&.{b});
    }
    fn be16(self: *Writer, x: u16) Error!void {
        try self.bytes(&.{ @truncate(x >> 8), @truncate(x) });
    }
    fn be32(self: *Writer, x: u32) Error!void {
        try self.bytes(&.{ @truncate(x >> 24), @truncate(x >> 16), @truncate(x >> 8), @truncate(x) });
    }
    fn vlq(self: *Writer, x: u32) Error!void {
        if (x > 0x0fffffff) return error.DeltaTooLarge;
        var d = x;
        var b: [4]u8 = undefined;
        var n: usize = 1;
        b[3] = @truncate(d & 127);
        d >>= 7;
        while (d != 0) : (d >>= 7) {
            n += 1;
            b[4 - n] = @as(u8, @truncate(d & 127)) | 128;
        }
        try self.bytes(b[4 - n ..]);
    }
    fn beginTrack(self: *Writer) Error!usize {
        try self.bytes("MTrk");
        const p = self.pos;
        try self.be32(0);
        return p;
    }
    fn endTrack(self: *Writer, p: usize, delta: u32) Error!void {
        try self.vlq(delta);
        try self.bytes(&.{ 0xff, 0x2f, 0 });
        const len = self.pos - p - 4;
        if (len > std.math.maxInt(u32)) return error.Overflow;
        const n: u32 = @intCast(len);
        self.buf[p] = @truncate(n >> 24);
        self.buf[p + 1] = @truncate(n >> 16);
        self.buf[p + 2] = @truncate(n >> 8);
        self.buf[p + 3] = @truncate(n);
    }
};
fn less(_: void, a: Message, b: Message) bool {
    if (a.tick != b.tick) return a.tick < b.tick;
    if (a.on != b.on) return !a.on; // releases before attacks
    return a.note < b.note;
}
/// Format 1 SMF: conductor plus one MIDI track per unique-channel part.
/// No running status, SysEx or tempo changes. Caller-provided scratch/output.
/// Same-pitch overlap on a track is rejected; note-on/off pairing is explicit.
pub fn encode(parts: []const o.Part, notes: []const o.Span, c: Config, scratch: []Message, out: []u8) Error![]const u8 {
    if (parts.len == 0 or parts.len > 16 or c.bpm < 20 or c.bpm > 400 or c.numerator == 0 or c.denominator_power > 5 or c.ppq == 0 or c.ppq > 32767) return error.InvalidConfig;
    var channels: u16 = 0;
    for (parts) |part| {
        const b = @as(u16, 1) << part.channel;
        if (channels & b != 0) return error.DuplicateChannel;
        channels |= b;
        if ((part.instrument.family == .drums) != (part.channel == 9)) return error.InvalidConfig;
    }
    var end = c.duration;
    for (notes) |n| {
        if (n.voice >= parts.len or n.velocity == 0 or n.on >= n.off) return error.InvalidNote;
        const ins = parts[n.voice].instrument;
        if (n.midi < ins.low or n.midi > ins.high) return error.InvalidNote;
        end = @max(end, n.off);
    }
    var w: Writer = .{ .buf = out };
    try w.bytes("MThd");
    try w.be32(6);
    try w.be16(1);
    try w.be16(@intCast(parts.len + 1));
    try w.be16(c.ppq);
    const conductor = try w.beginTrack();
    const tempo: u32 = 60_000_000 / @as(u32, c.bpm);
    try w.bytes(&.{ 0, 0xff, 0x51, 3, @truncate(tempo >> 16), @truncate(tempo >> 8), @truncate(tempo) });
    try w.bytes(&.{ 0, 0xff, 0x58, 4, c.numerator, c.denominator_power, 24, 8 });
    try w.endTrack(conductor, end);
    for (parts, 0..) |part, i| {
        var count: usize = 0;
        for (notes) |n| {
            if (n.voice != i) continue;
            if (scratch.len - count < 2) return error.BufferTooSmall;
            scratch[count] = .{ .tick = n.on, .note = n.midi, .velocity = n.velocity, .on = true };
            scratch[count + 1] = .{ .tick = n.off, .note = n.midi, .velocity = 0, .on = false };
            count += 2;
        }
        const msgs = scratch[0..count];
        std.mem.sort(Message, msgs, {}, less);
        const start = try w.beginTrack();
        try w.byte(0);
        try w.bytes(&.{ 0xff, 3 });
        if (part.instrument.name.len > 0x0fffffff) return error.Overflow;
        try w.vlq(@intCast(part.instrument.name.len));
        try w.bytes(part.instrument.name);
        if (part.channel != 9) {
            try w.bytes(&.{ 0, 0xc0 | @as(u8, part.channel), part.instrument.program });
        }
        var active: [128]bool = @splat(false);
        var prev: u32 = 0;
        for (msgs) |m| {
            if (m.on == active[m.note]) return error.Overlap;
            active[m.note] = m.on;
            try w.vlq(m.tick - prev);
            prev = m.tick;
            try w.bytes(&.{ (if (m.on) @as(u8, 0x90) else @as(u8, 0x80)) | @as(u8, part.channel), m.note, m.velocity });
        }
        try w.endTrack(start, end - prev);
    }
    return out[0..w.pos];
}
