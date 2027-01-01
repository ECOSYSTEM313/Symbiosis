const std = @import("std");
const Courier = @import("courier.zig");
const Module = @import("module.zig");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const fails = std.testing.expectError;
const bytes = std.testing.expectEqualSlices;

test "MIDI Control previews seven- and fourteen-bit CCs and one ordered NRPN packet" {
    var buf: [96]u8 = undefined;
    try equal(0, (try Courier.encode(.{}, 0, 0, &buf)).len);
    try bytes(u8, &.{ 0xb0, 0, 0 }, try Courier.encode(.{ .mode = .cc }, 0, 0, &buf));
    try bytes(u8, &.{ 0xbf, 119, 127 }, try Courier.encode(.{ .mode = .cc, .number = 119 }, 15, 16383, &buf));
    try bytes(u8, &.{ 0xb3, 31, 70, 0xb3, 63, 40 }, try Courier.encode(.{ .mode = .pair, .number = 31 }, 3, 9000, &buf));
    try bytes(u8, &.{ 0xb1, 99, 2, 0xb1, 98, 44, 0xb1, 6, 70, 0xb1, 38, 40 }, try Courier.encode(.{ .mode = .nrpn, .number = 300 }, 1, 9000, &buf));
    try bytes(u8, &.{ 0xbf, 99, 127, 0xbf, 98, 127, 0xbf, 6, 127, 0xbf, 38, 127 }, try Courier.encode(.{ .mode = .nrpn, .number = 16383 }, 15, 16383, &buf));
    try fails(error.BadControlNumber, Courier.encode(.{ .mode = .cc, .number = 120 }, 1, 0, &buf));
    try fails(error.BadControlNumber, Courier.encode(.{ .mode = .pair, .number = 32 }, 1, 0, &buf));
}

test "MIDI Control PRO-800 factory coarse and fine CCs form one packet across the gaps" {
    var buf: [96]u8 = undefined;
    const fine = [_]?u7{
        80,  81,  82,  83,  84,  85,  86,  87,  88,  89,  90,  91,  92,  93,  94,   95,
        100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, null, 114,
        115, 116, 117,
    };
    for (fine, 8..) |lsb, coarse| {
        const number: u7 = @intCast(coarse);
        try equal(lsb, Courier.pro800Fine(number));
        const slot = Courier.Slot{ .mode = .pro800_cc, .number = number };
        const low = lsb orelse continue;
        try bytes(u8, &.{ 0xbf, number, 70, 0xbf, low, 40 }, try Courier.encode(slot, 15, 9000, &buf));
    }
    for ([_]u14{ 0, 7, 38, 43, 64, 87, 99, 117, 120, 16383 }) |number| {
        try fails(error.BadControlNumber, Courier.encode(.{ .mode = .pro800_cc, .number = number }, 0, 0, &buf));
    }
}

test "MIDI Control PRO-800 cutoff sends fine-only motion and retries both CCs together" {
    const m = try Module.create(std.testing.allocator, .courier, 1, 48000);
    defer m.release();
    const c = m.state.courier;
    var cfg = one();
    cfg.slots[0] = .{ .mode = .pro800_cc, .number = 15 };
    try c.configure(cfg);
    c.route(2, 42);
    m.set(0, 8192);
    try expect(poll(c, m, 192) == null);
    c.arm(true);
    try packet(poll(c, m, 192), 2, 42, &.{ 0xb3, 15, 64, 0xb3, 87, 0 });
    m.set(0, 8193);
    const data = [_]u8{ 0xb3, 15, 64, 0xb3, 87, 1 };
    try packet(poll(c, m, 192), 2, 42, &data);
    c.retry();
    try packet(poll(c, m, 192), 2, 42, &data);
    try expect(poll(c, m, 192) == null);
}

test "MIDI Control PRO-800 switch output only uses zero and 64 on two-position controls" {
    var buf: [96]u8 = undefined;
    const switches = [_]u7{ 48, 49, 50, 51, 52, 53, 54, 55, 56, 58, 61, 62, 63, 65, 72, 74, 75, 76, 77, 79 };
    for (0..128) |n| {
        const number: u7 = @intCast(n);
        const slot = Courier.Slot{ .mode = .pro800_switch, .number = number };
        if (std.mem.findScalar(u7, &switches, number) == null) {
            try fails(error.BadControlNumber, Courier.encode(slot, 2, 0, &buf));
            continue;
        }
        for ([_]u14{ 0, 8191, 8192, 16383 }) |v| {
            try bytes(u8, &.{ 0xb2, number, if (v < 8192) 0 else 64 }, try Courier.encode(slot, 2, v, &buf));
        }
    }
    try fails(error.BadControlNumber, Courier.encode(.{ .mode = .pro800_switch, .number = 16383 }, 2, 0, &buf));
}

test "MIDI Control PRO-800 switch suppresses automation changes within either half" {
    const m = try Module.create(std.testing.allocator, .courier, 1, 48000);
    defer m.release();
    const c = m.state.courier;
    var cfg = one();
    cfg.slots[0] = .{ .mode = .pro800_switch, .number = 74 };
    try c.configure(cfg);
    c.route(2, 42);
    c.arm(true);
    try packet(poll(c, m, 192), 2, 42, &.{ 0xb3, 74, 0 });
    m.set(0, 8191);
    try expect(poll(c, m, 192) == null);
    m.set(0, 8192);
    try packet(poll(c, m, 192), 2, 42, &.{ 0xb3, 74, 64 });
    m.set(0, Courier.full);
    try expect(poll(c, m, 192) == null);
    m.set(0, 0);
    try packet(poll(c, m, 192), 2, 42, &.{ 0xb3, 74, 0 });
}

test "MIDI Control PRO-800 ON MOVE snapshots at arm time, follows automation and never flushes neighboring controls" {
    const m = try Module.create(std.testing.allocator, .courier, 1, 48000);
    defer m.release();
    const c = m.state.courier;
    var cfg = one();
    cfg.slots[0] = .{ .mode = .pro800_cc, .number = 15 };
    cfg.slots[1] = .{ .mode = .pro800_switch, .number = 65 };
    cfg.slots[2] = .{ .mode = .cc, .number = 60 };
    try c.configure(cfg);
    c.armChanges(m);
    try expect(!c.armed() and !c.changesOnly());
    c.route(2, 42);
    m.set(0, 8192);
    m.set(1, 8193);
    m.set(2, 8192);
    c.armChanges(m);
    try expect(c.armed() and c.changesOnly());
    // Move before the first audio callback. Only the cutoff fine CC changed.
    m.set(0, 8193);
    m.set(1, 16000);
    m.set(2, 8200);
    const data = [_]u8{ 0xb3, 15, 64, 0xb3, 87, 1 };
    try packet(poll(c, m, 64), 2, 42, &data);
    c.retry();
    try packet(poll(c, m, 192), 2, 42, &data);
    try expect(poll(c, m, 192) == null);
    m.ride(0, 1, 1, 3);
    try packet(poll(c, m, 64), 2, 42, &.{ 0xb3, 15, 127, 0xb3, 87, 127 });
    c.arm(false);
    c.armChanges(m);
    try expect(poll(c, m, 192) == null);
    c.route(null, 0);
    m.set(1, 0);
    c.route(2, 44);
    try expect(!c.armed() and !c.changesOnly() and poll(c, m, 192) == null);
    c.armChanges(m);
    try expect(poll(c, m, 192) == null);
    c.resend();
    try expect(c.armed() and !c.changesOnly());
    for (0..3) |_| try expect(poll(c, m, 192) != null);
    try expect(poll(c, m, 192) == null);
}

test "MIDI Control PRO-800 pending panel inputs never block a neighboring knob or outlive ON MOVE" {
    const m = try Module.create(std.testing.allocator, .courier, 1, 48000);
    defer m.release();
    const c = m.state.courier;
    var cfg = one();
    cfg.slots[0] = .{ .mode = .pro800_cc, .number = 15 };
    cfg.slots[1] = .{ .mode = .pro800_cc, .number = 16 };
    try c.configure(cfg);
    c.route(2, 42);
    c.armChanges(m);
    c.beginInput(0);
    m.set(0, 8192);
    m.set(1, 256);
    try packet(poll(c, m, 192), 2, 42, &.{ 0xb3, 16, 2, 0xb3, 88, 0 });
    c.endInput(0, 8192);
    try expect(poll(c, m, 192) == null);
    c.beginInput(0);
    m.set(0, 8193);
    c.endInput(0, 8193);
    // A user gesture can return to the previous position before the next block.
    m.set(0, 8192);
    try packet(poll(c, m, 192), 2, 42, &.{ 0xb3, 15, 64, 0xb3, 87, 0 });
    c.beginInput(0);
    m.set(0, 9000);
    c.endInput(0, 9000);
    c.arm(false);
    m.set(0, 1);
    c.armChanges(m);
    try expect(poll(c, m, 192) == null);
    m.set(0, 9000);
    try packet(poll(c, m, 192), 2, 42, &.{ 0xb3, 15, 70, 0xb3, 87, 40 });
    cfg.channel = 7;
    try c.configure(cfg);
    try expect(!c.armed() and !c.changesOnly() and poll(c, m, 192) == null);
}

test "MIDI Control minilogue xd ten-bit CC transmits the low three bits before each knob" {
    var buf: [96]u8 = undefined;
    try equal(0, Courier.xdCCValue(0));
    try equal(Courier.full, Courier.xdCCValue(1023));
    for ([_]u8{ 43, 44, 54, 104 }) |n| {
        const slot = Courier.Slot{ .mode = .xd_cc, .number = n };
        for (0..1024) |v| {
            const value = Courier.xdCCValue(@intCast(v));
            try bytes(u8, &.{ 0xb1, 63, @intCast(v % 8), 0xb1, n, @intCast(v / 8) }, try Courier.encode(slot, 1, value, &buf));
        }
    }
    for ([_]u14{ 0, 6, 53, 63, 103, 120, 16383 }) |number| try fails(error.BadControlNumber, Courier.encode(.{ .mode = .xd_cc, .number = number }, 0, 0, &buf));
}

test "MIDI Control minilogue xd USER values round-trip and preview one ordered packet" {
    var buf: [96]u8 = undefined;
    try equal(0, Courier.xdValue(0));
    try equal(Courier.full, Courier.xdValue(100));
    for (1..7) |i| {
        const slot = Courier.Slot{ .mode = .xd_user, .number = @intCast(i) };
        for (0..101) |n| {
            const value = Courier.xdValue(@intCast(n));
            try equal(n, Courier.xdPercent(value));
            try bytes(u8, &.{ 0xbf, 99, 0, 0xbf, 98, @intCast(71 + i), 0xbf, 63, @intCast(n % 8), 0xbf, 6, @intCast(n / 8) }, try Courier.encode(slot, 15, value, &buf));
        }
    }
    for ([_]u14{ 0, 7, 16383 }) |number| try fails(error.BadControlNumber, Courier.encode(.{ .mode = .xd_user, .number = number }, 0, 0, &buf));
}

test "MIDI Control minilogue xd USER sends only armed percentage changes and retries whole packets" {
    const m = try Module.create(std.testing.allocator, .courier, 1, 48000);
    defer m.release();
    const c = m.state.courier;
    var cfg = one();
    cfg.slots[0] = .{ .mode = .xd_user, .number = 1 };
    try c.configure(cfg);
    c.route(2, 42);
    m.set(0, Courier.xdValue(23));
    try expect(poll(c, m, 192) == null);
    c.arm(true);
    const data = [_]u8{ 0xb3, 99, 0, 0xb3, 98, 72, 0xb3, 63, 7, 0xb3, 6, 2 };
    try packet(poll(c, m, 192), 2, 42, &data);
    m.set(0, Courier.xdValue(23) + 1);
    try expect(poll(c, m, 192) == null);
    c.retry();
    try packet(poll(c, m, 192), 2, 42, &data);
    m.set(0, Courier.full);
    try packet(poll(c, m, 192), 2, 42, &.{ 0xb3, 99, 0, 0xb3, 98, 72, 0xb3, 63, 4, 0xb3, 6, 12 });
}

test "MIDI Control accepts one value-dependent SysEx and checks every byte before arming" {
    var buf: [96]u8 = undefined;
    const sum = Courier.Slot{ .mode = .sysex, .pattern = .from("F0 41 1{ch} [ 40 01 30 {v} {sum} F7") };
    try bytes(u8, &.{ 0xf0, 0x41, 0x13, 0x40, 1, 0x30, 2, 0x0d, 0xf7 }, try Courier.encode(sum, 3, 256, &buf));
    const extended = Courier.Slot{ .mode = .sysex, .number = 52, .pattern = .from("F0002029 {id} {v} {msb} {lsb} F7") };
    try bytes(u8, &.{ 0xf0, 0, 0x20, 0x29, 52, 70, 70, 40, 0xf7 }, try Courier.encode(extended, 0, 9000, &buf));
    const digits = Courier.Slot{ .mode = .sysex, .number = 300, .pattern = .from("F0 7D {nmsb} {nlsb} {n3} {n2} {n1} {n0} F7") };
    try bytes(u8, &.{ 0xf0, 0x7d, 2, 44, 3, 10, 5, 12, 0xf7 }, try Courier.encode(digits, 0, 0x3a5c, &buf));
    for ([_][]const u8{
        "",                          "B0 01 {v}",             "F0 7D {v}",          "F0 {v} 01 F7",        "F0 00 01 {v} F7",
        "F0 7D 01 F7",               "F0 7D {v} 80 F7",       "F0 7D B{ch} {v} F7", "F0 7D {v} {text} F7", "F0 7D {unknown} F7",
        "F0 7D {v} F7 F0 7D {v} F7", "F0 7D {v} F7 B0 00 7F", "FF F0 7D {v} F7",
    }) |pattern| try fails(error.BadSysEx, Courier.encode(.{ .mode = .sysex, .pattern = .from(pattern) }, 0, 0, &buf));
}

fn one() Courier.Config {
    var cfg = Courier.Config{ .channel = 3, .name = .from("Test output") };
    cfg.slots[0] = .{ .mode = .cc, .number = 74 };
    return cfg;
}
fn poll(c: *Courier, m: *const Module, frames: usize) ?Courier.Packet {
    c.advance(frames);
    _ = c.ready() orelse return null;
    return c.sample(m);
}
fn packet(actual: ?Courier.Packet, port: u8, endpoint: u32, wanted: []const u8) !void {
    const p = actual orelse return error.NoMessage;
    try equal(port, p.port);
    try equal(endpoint, p.endpoint);
    try bytes(u8, wanted, p.bytes[0..p.len]);
}

test "MIDI Control disarms on a new destination, reconnect or edit but ignores unchanged settings" {
    const m = try Module.create(std.testing.allocator, .courier, 1, 48000);
    defer m.release();
    const c = m.state.courier;
    var cfg = one();
    try c.configure(cfg);
    c.arm(true);
    try expect(!c.armed());
    c.route(0, 100);
    try expect(poll(c, m, 64) == null);
    c.arm(true);
    try packet(poll(c, m, 64), 0, 100, &.{ 0xb3, 74, 0 });
    try c.configure(cfg);
    c.route(0, 100);
    try expect(c.armed() and poll(c, m, 256) == null);
    cfg.slots[1] = .{ .mode = .sysex, .pattern = .from("F0 XX") };
    try fails(error.BadSysEx, c.configure(cfg));
    try expect(c.armed() and c.config.slots[1].mode == .off);
    c.resend();
    try packet(poll(c, m, 64), 0, 100, &.{ 0xb3, 74, 0 });
    c.route(0, 101);
    try expect(!c.armed() and poll(c, m, 256) == null);
    c.arm(true);
    c.route(1, 101);
    try expect(!c.armed());
    c.arm(true);
    c.route(null, 0);
    c.route(1, 101);
    try expect(!c.armed() and poll(c, m, 256) == null);
    c.arm(true);
    cfg.slots[1].pattern = .from("F0 7D {v} F7");
    try c.configure(cfg);
    try expect(!c.armed() and poll(c, m, 256) == null);
    c.arm(true);
    try expect(c.armed());
    cfg.name = .from("New output");
    try c.configure(cfg);
    c.arm(true);
    try expect(!c.armed() and poll(c, m, 256) == null);
}

test "MIDI Control coalesces automation, ignores unused bits and retries dropped messages" {
    const m = try Module.create(std.testing.allocator, .courier, 1, 48000);
    defer m.release();
    const c = m.state.courier;
    try c.configure(one());
    c.route(2, 42);
    c.arm(true);
    try packet(poll(c, m, 64), 2, 42, &.{ 0xb3, 74, 0 });
    m.set(0, 127);
    try expect(poll(c, m, 192) == null);
    m.ride(0, 0.5, 1, 3);
    try packet(poll(c, m, 64), 2, 42, &.{ 0xb3, 74, 64 });
    m.ride(0, 0.7, 2, 3);
    try expect(poll(c, m, 64) == null);
    m.ride(0, 0.8, 3, 3);
    try expect(poll(c, m, 64) == null);
    m.ride(0, 1, 4, 3);
    try packet(poll(c, m, 64), 2, 42, &.{ 0xb3, 74, 127 });
    c.retry();
    try packet(poll(c, m, 192), 2, 42, &.{ 0xb3, 74, 127 });
    m.free(0);
    m.off.store(true, .monotonic);
    try expect(poll(c, m, 192) == null);
    m.off.store(false, .monotonic);
    m.offline = true;
    try expect(poll(c, m, 192) == null);
    m.offline = false;
    try packet(poll(c, m, 64), 2, 42, &.{ 0xb3, 74, 0 });
    c.arm(false);
    m.set(0, 16383);
    try expect(poll(c, m, 256) == null);
}

test "MIDI Control widget columns change presentation without moving assignments or resending" {
    const m = try Module.create(std.testing.allocator, .courier, 1, 48000);
    defer m.release();
    const c = m.state.courier;
    var cfg = one();
    try equal([8]u3{ 0, 1, 2, 3, 4, 5, 6, 7 }, cfg.order());
    try c.configure(cfg);
    c.route(2, 42);
    c.arm(true);
    try packet(poll(c, m, 64), 2, 42, &.{ 0xb3, 74, 0 });
    cfg.title = .from("Filter");
    cfg.accent = 0xffffff;
    cfg.slots[0].name = .from("Cutoff");
    cfg.slots[0].column = 7;
    cfg.slots[0].style = .fader;
    cfg.slots[2].column = 7;
    cfg.slots[3].column = 0;
    try equal([8]u3{ 3, 1, 2, 4, 5, 6, 7, 0 }, cfg.order());
    try c.configure(cfg);
    try expect(c.armed() and poll(c, m, 256) == null);
    m.set(0, 8192);
    try packet(poll(c, m, 256), 2, 42, &.{ 0xb3, 74, 64 });
    cfg.accent += 1;
    try fails(error.BadWidgetColor, Courier.validate(cfg));
    try fails(error.BadWidgetColor, c.configure(cfg));
    try expect(c.armed() and c.config.accent == 0xffffff);
}

test "MIDI Control gives each knob a turn and leaves wire time for long SysEx" {
    const m = try Module.create(std.testing.allocator, .courier, 1, 48000);
    defer m.release();
    const c = m.state.courier;
    var cfg = one();
    for (&cfg.slots, 0..) |*slot, i| slot.* = .{ .mode = .cc, .number = @intCast(i + 1) };
    cfg.slots[7] = .{ .mode = .sysex, .pattern = .from("F0 7D 01 02 03 04 05 06 07 08 09 0A 0B 0C {v} F7") };
    try c.configure(cfg);
    c.route(1, 5);
    c.arm(true);
    for (0..7) |i| {
        m.set(0, @intCast(i * 128));
        try packet(poll(c, m, 192), 1, 5, &.{ 0xb3, @intCast(i + 1), 0 });
    }
    try packet(poll(c, m, 192), 1, 5, &.{ 0xf0, 0x7d, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 0, 0xf7 });
    // Sixteen bytes take just under 246 frames at this sample rate.
    try expect(poll(c, m, 245) == null);
    try packet(poll(c, m, 1), 1, 5, &.{ 0xb3, 1, 6 });
}

const midi = @import("midi");

test "MIDI Control passes sample and MPE events while bypassed and releases disconnected keys" {
    const m = try Module.create(std.testing.allocator, .courier, 1, 48000);
    defer m.release();
    const c = m.state.courier;
    m.off.store(true, .monotonic);
    var a = midi.Notes{};
    var b = midi.Notes{};
    const pad = midi.Note{ .frame = 7, .on = true, .lane = 3, .pitch = 36, .velocity = 97, .drum = true, .offset = 19, .backwards = true, .late = 431 };
    const key = midi.Note{ .frame = 1, .on = true, .lane = 2, .pitch = 64, .velocity = 101, .drum = false, .member = .{ .id = 112, .channel = 5 } };
    try expect(a.push(pad) and b.push(key));
    try expect(a.turn(.{ .frame = 8, .lane = 2, .number = midi.pedal, .value = 1 }));
    try expect(b.turn(.{ .frame = 1, .lane = 2, .member = key.member, .number = midi.pressure, .pitch = 64, .value = 0.9 }));
    c.forward(m, &.{ &a, &b }, false);
    const all = &m.out[0].notes;
    try bytes(midi.Note, &.{ key, pad }, all.slice());
    try bytes(midi.Note, &.{key}, m.out[3].notes.slice());
    try bytes(midi.Note, &.{pad}, m.out[4].notes.slice());
    try equal(2, all.turns);
    try equal(key.member, all.moves()[0].member);
    try equal(midi.pedal, m.out[3].notes.moves()[1].number);
    c.forward(m, &.{}, true);
    try equal(2, all.count);
    try equal(1, all.turns);
    try equal(0, all.moves()[0].value);
    for (all.slice()) |n| try expect(!n.on and n.frame == 0);
    try equal(key.member, m.out[3].notes.slice()[0].member);
    try expect(m.out[4].notes.slice()[0].drum);
    c.forward(m, &.{}, true);
    try expect(all.count == 0 and all.turns == 0);
}

test "MIDI Control merges overlapping keys and orders releases before same-frame attacks" {
    const m = try Module.create(std.testing.allocator, .courier, 1, 48000);
    defer m.release();
    const c = m.state.courier;
    var a = midi.Notes{};
    var b = midi.Notes{};
    const hit = midi.Note{ .frame = 2, .on = true, .lane = 0, .pitch = 60, .velocity = 113, .drum = false };
    var lift = hit;
    lift.on = false;
    lift.velocity = 51;
    try expect(a.push(hit) and b.push(hit));
    c.forward(m, &.{ &a, &b }, false);
    const all = &m.out[0].notes;
    try bytes(midi.Note, &.{hit}, all.slice());
    a.clear();
    b.clear();
    try expect(a.push(lift));
    c.forward(m, &.{ &a, &b }, false);
    try equal(0, all.count);
    a.clear();
    try expect(a.push(hit) and b.push(lift));
    c.forward(m, &.{ &a, &b }, false);
    try bytes(midi.Note, &.{ lift, hit }, all.slice());
    try bytes(midi.Note, all.slice(), m.out[1].notes.slice());
}

test "MIDI Control keeps enough room to end every accepted attack under overload" {
    const m = try Module.create(std.testing.allocator, .courier, 1, 48000);
    defer m.release();
    const c = m.state.courier;
    var list = midi.Notes{};
    for (0..list.items.len) |i| {
        try expect(list.push(.{ .frame = 0, .on = true, .lane = @intCast(i / 128), .pitch = @intCast(i % 128), .velocity = 90, .drum = false }));
    }
    c.forward(m, &.{&list}, false);
    const all = &m.out[0].notes;
    const heard = all.count;
    try expect(heard > 0 and heard < list.count);
    c.forward(m, &.{}, true);
    try equal(heard, all.count);
    for (all.slice()) |n| try expect(!n.on and n.frame == 0);
}
