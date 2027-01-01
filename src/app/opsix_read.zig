//! One opt-in, read-only MIDI-CI v1.1 transaction for opsix firmware 3.1+.
//! Korg Property Exchange MIDI Implementation, sections 4-1 through 4-6
//! https://www.korg.com/us/support/download/manual/0/874/5488/
//! Korg Property Exchange Resource List, X-ParameterList and X-ProgramEdit
//! https://www.korg.com/us/support/download/manual/0/874/5489/
//!
//! The caller owns the timeout, the USB endpoint identities and all I/O.
//! Send only a packet returned by start or .send, and cancel on disconnect
//! or a queue failure. An incomplete read never updates the instrument or DAW.
const std = @import("std");
const Read = @This();

pub const max_frame = 8192;
pub const Values = [128]?u7;
pub const Result = union(enum) { ignore, pending, send: []const u8, complete: Values, failed };

const broadcast = 0x0fffffff;
const reserved = 0x0fffff00;
const property_exchange = 1 << 3;
const prefix = [_]u8{ 0xf0, 0x7e, 0x7f, 0x0d };
const query =
    \\{"resource":"X-ProgramEdit"}
;
const query_len = 24 + query.len;
const request_id = 0; // A single request, scoped to a fresh pair of MUIDs.

phase: enum { idle, discovery, capabilities, data } = .idle,
port: u8 = 0,
local: u28 = 0,
peer: u28 = 0,
out: [query_len]u8 = undefined,
body: [16384]u8 = undefined,
used: usize = 0,
total: usize = 0,
received: usize = 0,

// MIDI-CI integers use little-endian groups of seven bits.
fn put(target: []u8, value: u28) void {
    var remaining = value;
    for (target) |*byte| {
        byte.* = @intCast(remaining & 127);
        remaining >>= 7;
    }
}

fn get(bytes: []const u8) u28 {
    var v: u28 = 0;
    var i = bytes.len;
    while (i != 0) {
        i -= 1;
        v = v << 7 | bytes[i];
    }
    return v;
}

fn envelope(out: []u8, op: u7, sender: u28, destination: u28) void {
    out[0..6].* = prefix ++ [_]u8{ op, 1 };
    put(out[6..10], sender);
    put(out[10..14], destination);
    out[out.len - 1] = 0xf7;
}

/// Supply a new random 28-bit MUID on every start. Returned packets borrow
/// this Read's output buffer and must be queued before calling receive again.
pub fn start(r: *Read, port: u8, muid: u28) []const u8 {
    r.phase = .discovery;
    r.port = port;
    r.local = if (muid == 0 or muid >= reserved) muid ^ 0x08000000 else muid;
    r.peer = 0;
    r.used = 0;
    r.total = 0;
    r.received = 0;
    const out = r.out[0..31];
    envelope(out, 0x70, r.local, broadcast);
    // Noncommercial development ID. The host must not impersonate Korg.
    out[14..26].* = .{ 0x7d, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, property_exchange };
    put(out[26..30], max_frame);
    return out;
}

pub fn active(r: *const Read) bool {
    return r.phase != .idle;
}

pub fn cancel(r: *Read) void {
    r.phase = .idle;
}

fn fail(r: *Read) Result {
    r.cancel();
    return .failed;
}

pub fn receive(r: *Read, port: u8, bytes: []const u8) Result {
    if (!r.active() or port != r.port or bytes.len < 15 or bytes.len > max_frame or
        !std.mem.startsWith(u8, bytes, &prefix) or bytes[5] != 1 or bytes[bytes.len - 1] != 0xf7) return .ignore;
    for (bytes[1 .. bytes.len - 1]) |v| if (v >= 128) return .ignore;
    const sender = get(bytes[6..10]);
    const destination = get(bytes[10..14]);
    if (bytes[4] == 0x7e and destination == broadcast and bytes.len == 19 and r.peer != 0 and sender == r.peer) {
        const target = get(bytes[14..18]);
        if (target == r.local or target == r.peer) return r.fail();
    }
    if (destination != r.local or sender == 0 or sender >= reserved or (r.peer != 0 and sender != r.peer)) return .ignore;
    switch (r.phase) {
        .idle => return .ignore,
        .discovery => {
            if (bytes[4] != 0x71 or bytes.len != 31 or !std.mem.eql(u8, bytes[14..19], &.{ 0x42, 0, 0, 0x61, 1 }) or bytes[20] != 0) return .ignore;
            switch (bytes[19]) {
                1, 9, 0x14, 0x1d => {},
                else => return .ignore,
            }
            if (sender == r.local or bytes[25] & property_exchange == 0 or get(bytes[26..30]) < query_len) return r.fail();
            r.peer = sender;
            r.phase = .capabilities;
            const out = r.out[0..16];
            envelope(out, 0x30, r.local, r.peer);
            out[14] = 1;
            return .{ .send = out };
        },
        .capabilities => {
            if (bytes[4] != 0x31) return .ignore;
            if (bytes.len != 16 or bytes[14] == 0) return r.fail();
            const out = &r.out;
            envelope(out, 0x34, r.local, r.peer);
            out[14] = request_id;
            put(out[15..17], query.len);
            @memcpy(out[17..][0..query.len], query);
            out[17 + query.len ..][0..6].* = .{ 1, 0, 1, 0, 0, 0 }; // One chunk, number one, no property body.
            r.phase = .data;
            return .{ .send = out };
        },
        .data => {
            if (bytes[4] != 0x35 or bytes[14] != request_id) return .ignore;
            return r.acceptChunk(bytes);
        },
    }
}

fn acceptChunk(r: *Read, bytes: []const u8) Result {
    if (bytes.len < 24) return r.fail();
    const header_len: usize = get(bytes[15..17]);
    if (header_len > bytes.len - 24 or header_len > 1024) return r.fail();
    const at = 17 + header_len;
    const total: usize = get(bytes[at..][0..2]);
    const index: usize = get(bytes[at + 2 ..][0..2]);
    const size: usize = get(bytes[at + 4 ..][0..2]);
    if (total == 0 or total > 128 or (r.received != 0 and r.total != total) or index != r.received + 1 or index > total or
        size != bytes.len - at - 7 or size > r.body.len - r.used) return r.fail();
    if ((index == 1 or header_len != 0) and !accepted(bytes[17..at])) return r.fail();
    @memcpy(r.body[r.used..][0..size], bytes[at + 6 ..][0..size]);
    r.used += size;
    r.received = index;
    r.total = total;
    if (index < total) return .pending;
    r.cancel();
    return .{ .complete = decode(r.body[0..r.used]) orelse return .failed };
}

// std.json also accepts numeric strings and floats for integer fields.
// The wire format here requires unsigned JSON integers.
fn Integer(comptime T: type) type {
    return struct {
        n: T,
        pub fn jsonParse(_: std.mem.Allocator, source: anytype, _: std.json.ParseOptions) !@This() {
            const token = try source.next();
            if (token != .number or token.number[0] == '-') return error.UnexpectedToken;
            return .{ .n = try std.fmt.parseInt(T, token.number, 10) };
        }
    };
}

fn accepted(bytes: []const u8) bool {
    const Header = struct {
        status: Integer(u16),
        resource: []const u8 = "X-ProgramEdit",
        mediaType: []const u8 = "application/json",
        mutualEncoding: []const u8 = "ASCII",
    };
    var room: [2048]u8 = undefined;
    var arena = std.heap.FixedBufferAllocator.init(&room);
    const h = std.json.parseFromSliceLeaky(Header, arena.allocator(), bytes, .{ .ignore_unknown_fields = true, .max_value_len = 128 }) catch return false;
    return h.status.n == 200 and std.mem.eql(u8, h.resource, "X-ProgramEdit") and
        std.ascii.eqlIgnoreCase(h.mediaType, "application/json") and std.ascii.eqlIgnoreCase(h.mutualEncoding, "ASCII");
}

// The response contains names, not addresses. Match the Korg names, never
// the order of the array, and leave all unrelated CCs absent from the result.
const parameter = [_]struct { name: []const u8, cc: u7 }{
    .{ .name = "OP1 Level", .cc = 102 }, .{ .name = "OP2 Level", .cc = 103 },
    .{ .name = "OP3 Level", .cc = 104 }, .{ .name = "OP4 Level", .cc = 105 },
    .{ .name = "OP5 Level", .cc = 106 }, .{ .name = "OP6 Level", .cc = 107 },
    .{ .name = "Attack", .cc = 73 },     .{ .name = "Decay", .cc = 79 },
    .{ .name = "OP1 Ratio", .cc = 108 }, .{ .name = "OP2 Ratio", .cc = 109 },
    .{ .name = "OP3 Ratio", .cc = 110 }, .{ .name = "OP4 Ratio", .cc = 111 },
    .{ .name = "OP5 Ratio", .cc = 112 }, .{ .name = "OP6 Ratio", .cc = 113 },
    .{ .name = "Cutoff", .cc = 74 },     .{ .name = "Resonance", .cc = 71 },
    .{ .name = "Algorithm", .cc = 70 },  .{ .name = "FX1 Depth", .cc = 81 },
    .{ .name = "FX2 Depth", .cc = 82 },  .{ .name = "FX3 Depth", .cc = 83 },
    .{ .name = "Glide Mode", .cc = 65 }, .{ .name = "Glide Time", .cc = 5 },
};

fn decode(bytes: []const u8) ?Values {
    const Entry = struct { name: []const u8, value: Integer(u7) };
    const Body = struct { currentValues: [parameter.len]Entry };
    var room: [8192]u8 = undefined;
    var arena = std.heap.FixedBufferAllocator.init(&room);
    const data = std.json.parseFromSliceLeaky(Body, arena.allocator(), bytes, .{ .ignore_unknown_fields = true, .max_value_len = 128 }) catch return null;
    var values: Values = @splat(null);
    for (data.currentValues) |item| {
        const cc = for (parameter) |p| {
            if (std.ascii.eqlIgnoreCase(p.name, item.name)) break p.cc;
        } else return null;
        if (values[cc] != null) return null;
        values[cc] = item.value.n;
    }
    return values;
}

/// Offline synthetic peer for tests. The example body reverses the published
/// order and puts each CC's number in its value for transparent routing checks.
pub const Simulation = if (@import("builtin").is_test) struct {
    const peer_id = 0x1234567;
    const ok = "{\"status\":200}";
    const sample = blk: {
        @setEvalBranchQuota(40000);
        var body: []const u8 = "{\"currentValues\":[";
        for (0..parameter.len) |i| {
            const p = parameter[parameter.len - 1 - i];
            if (i != 0) body = body ++ ",";
            body = body ++ std.fmt.comptimePrint("{{\"name\":\"{s}\",\"value\":{d},\"displayValue\":\"0.0\",\"displayUnit\":\"%\"}}", .{ p.name, p.cc });
        }
        break :blk body ++ "]}";
    };

    frame: [max_frame]u8 = undefined,

    pub fn discovery(s: *@This(), r: *const Read) []const u8 {
        const out = s.frame[0..31];
        envelope(out, 0x71, peer_id, r.local);
        out[14..26].* = .{ 0x42, 0, 0, 0x61, 1, 0x14, 0, 12, 0, 3, 0, 8 };
        put(out[26..30], 4096);
        return out;
    }
    pub fn capabilities(s: *@This(), r: *const Read) []const u8 {
        const out = s.frame[0..16];
        envelope(out, 0x31, peer_id, r.local);
        out[14] = 1;
        return out;
    }
    pub fn data(s: *@This(), r: *const Read) []const u8 {
        return s.chunk(r, ok, sample, 1, 1);
    }
    fn chunk(s: *@This(), r: *const Read, h: []const u8, part: []const u8, n: u14, index: u14) []u8 {
        const out = s.frame[0 .. 24 + h.len + part.len];
        envelope(out, 0x35, peer_id, r.local);
        out[14] = request_id;
        put(out[15..17], @intCast(h.len));
        @memcpy(out[17..][0..h.len], h);
        const at = 17 + h.len;
        put(out[at..][0..2], n);
        put(out[at + 2 ..][0..2], index);
        put(out[at + 4 ..][0..2], @intCast(part.len));
        @memcpy(out[at + 6 ..][0..part.len], part);
        return out;
    }
    fn open(s: *@This(), r: *Read) !void {
        _ = r.start(7, 0x650321);
        try std.testing.expect(r.receive(7, s.discovery(r)) == .send);
        try std.testing.expect(r.receive(7, s.capabilities(r)) == .send);
    }
} else void;

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
test "opsix MIDI-CI discovery, capabilities and one bounded read stage exactly 22 named values" {
    var r = Read{};
    var sim = Simulation{};
    const d = r.start(7, 0x103);
    try std.testing.expectEqualSlices(u8, &.{
        0xf0, 0x7e, 0x7f, 0x0d, 0x70, 1, 3, 2, 0, 0, 127, 127, 127, 127, 0x7d, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 8, 0, 64, 0, 0, 0xf7,
    }, d);
    const cap = r.receive(7, sim.discovery(&r));
    try expect(cap == .send);
    try std.testing.expectEqualSlices(u8, &.{ 0xf0, 0x7e, 0x7f, 0x0d, 0x30, 1, 3, 2, 0, 0, 0x67, 0x0a, 0x0d, 0x09, 1, 0xf7 }, cap.send);
    const req = r.receive(7, sim.capabilities(&r));
    try expect(req == .send);
    try equal(0x34, req.send[4]);
    try equal(0, req.send[14]);
    try equal(28, req.send[15]);
    try std.testing.expectEqualStrings("{\"resource\":\"X-ProgramEdit\"}", req.send[17..45]);
    try std.testing.expectEqualSlices(u8, &.{ 1, 0, 1, 0, 0, 0, 247 }, req.send[45..]);
    const out = r.receive(7, sim.data(&r));
    try expect(out == .complete);
    for (out.complete, 0..) |value, i| {
        switch (i) {
            102...113, 73, 79, 74, 71, 70, 81, 82, 83, 65, 5 => try equal(i, value.?),
            else => try expect(value == null),
        }
    }
    try expect(!r.active());
    try expect(r.receive(7, sim.data(&r)) == .ignore);
}

test "opsix reads are isolated to the port, synth family, session, peer and request" {
    var r = Read{};
    var sim = Simulation{};
    _ = r.start(7, 0x650321);
    try expect(r.receive(6, sim.discovery(&r)) == .ignore);
    for ([_]usize{ 2, 4, 5, 10, 14, 17, 18, 19, 20, 30 }) |i| {
        const packet = sim.discovery(&r);
        sim.frame[i] ^= 1;
        try expect(r.receive(7, packet) == .ignore);
    }
    try expect(r.receive(7, sim.discovery(&r)) == .send);
    const caps = sim.capabilities(&r);
    sim.frame[6] ^= 1;
    try expect(r.receive(7, caps) == .ignore);
    try expect(r.receive(7, sim.capabilities(&r)) == .send);
    for ([_]usize{ 4, 6, 10, 14, 17 }) |i| {
        const packet = sim.data(&r);
        sim.frame[i] ^= if (i == 17) @as(u8, 128) else 1;
        try expect(r.receive(7, packet) == .ignore);
    }
    const old = sim.data(&r);
    r.cancel();
    try expect(r.receive(7, old) == .ignore);
    _ = r.start(7, 1234);
    var fresh = Simulation{};
    try expect(r.receive(7, fresh.discovery(&r)) == .send);
    try expect(r.receive(7, fresh.capabilities(&r)) == .send);
    try expect(r.receive(7, old) == .ignore);
    var invalid: [19]u8 = undefined;
    envelope(&invalid, 0x7e, r.peer, broadcast);
    put(invalid[14..18], r.local);
    try expect(r.receive(7, &invalid) == .failed);
    try expect(!r.active());
}

test "opsix requires unique MUIDs and Property Exchange support" {
    var r = Read{};
    var sim = Simulation{};
    _ = r.start(7, Simulation.peer_id);
    try expect(r.receive(7, sim.discovery(&r)) == .failed);
    _ = r.start(7, 1);
    const reply = sim.discovery(&r);
    sim.frame[25] = 0;
    try expect(r.receive(7, reply) == .failed);
    _ = r.start(7, 2);
    try expect(r.receive(7, sim.discovery(&r)) == .send);
    const caps = sim.capabilities(&r);
    sim.frame[14] = 0;
    try expect(r.receive(7, caps) == .failed);
}

test "opsix assembles complete ordered chunks and refuses partial or oversized reads" {
    var r = Read{};
    var sim = Simulation{};
    const ok = Simulation.ok;
    const sample = Simulation.sample;
    try sim.open(&r);
    try expect(r.receive(7, sim.chunk(&r, ok, sample[0..19], 3, 1)) == .pending);
    try expect(r.receive(7, sim.chunk(&r, "", sample[19..355], 3, 2)) == .pending);
    const finished = r.receive(7, sim.chunk(&r, ok, sample[355..], 3, 3));
    try expect(finished == .complete);
    try equal(108, finished.complete[108].?);

    try sim.open(&r);
    try expect(r.receive(7, sim.chunk(&r, ok, sample, 2, 2)) == .failed);
    try sim.open(&r);
    const first = sim.chunk(&r, ok, sample, 2, 1);
    try expect(r.receive(7, first) == .pending);
    try expect(r.receive(7, first) == .failed);
    try sim.open(&r);
    try expect(r.receive(7, sim.chunk(&r, ok, sample, 2, 1)) == .pending);
    try expect(r.receive(7, sim.chunk(&r, "", "", 3, 2)) == .failed);
    try sim.open(&r);
    try expect(r.receive(7, sim.chunk(&r, ok, sample, 129, 1)) == .failed);
    try sim.open(&r);
    const malformed = sim.chunk(&r, ok, sample, 1, 1);
    put(sim.frame[15..17], 16383);
    try expect(r.receive(7, malformed) == .failed);
    try sim.open(&r);
    const large: [8000]u8 = @splat(' ');
    try expect(r.receive(7, sim.chunk(&r, ok, &large, 4, 1)) == .pending);
    try expect(r.receive(7, sim.chunk(&r, "", &large, 4, 2)) == .pending);
    try expect(r.receive(7, sim.chunk(&r, "", large[0..385], 4, 3)) == .failed);
    try expect(!r.active());
}

test "opsix rejects error replies, other properties and invalid control data" {
    var r = Read{};
    var sim = Simulation{};
    for ([_][]const u8{
        "",
        "{\"status\":404}",
        "{\"status\":\"200\"}",
        "{\"status\":200,\"resource\":\"X-ParameterList\"}",
        "{\"status\":200,\"mediaType\":\"text/plain\"}",
        "{\"status\":200,\"mutualEncoding\":\"Mcoded7\"}",
    }) |header| {
        try sim.open(&r);
        try expect(r.receive(7, sim.chunk(&r, header, Simulation.sample, 1, 1)) == .failed);
    }
    const sample = Simulation.sample;
    var raw = sample[0..sample.len].*;
    const op = std.mem.find(u8, &raw, "OP1 Level").? + 2;
    const number = std.mem.find(u8, &raw, "102").?;
    raw[op] = '2';
    try expect(decode(&raw) == null);
    raw[op] = '7';
    try expect(decode(&raw) == null);
    raw[op] = '1';
    for ([_]*const [3]u8{ "128", "-10", "\"1\"", "1.0" }) |bad| {
        @memcpy(raw[number..][0..3], bad);
        try sim.open(&r);
        try expect(r.receive(7, sim.chunk(&r, Simulation.ok, &raw, 1, 1)) == .failed);
    }
    try expect(decode("{\"currentValues\":[]}") == null);
}
