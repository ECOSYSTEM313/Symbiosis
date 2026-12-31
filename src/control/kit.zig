//! The side of a controller for firmware in C: one controller for each board, no
//! allocation, no system. One task owns it. See symbiosis_control.h.
const std = @import("std");
const wire = @import("wire.zig");
const Device = @import("device.zig");
const ble = @import("midi.zig");
const lan = @import("lan.zig");
const Seal = @import("seal.zig");
var board = Device{ .phase = .waiting };
/// Over the network only: the line to the computer, and what waits to go over it.
var line: ?Seal = null;
var reply: [Seal.most_body]u8 = undefined;
var reply_len: usize = 0;
var midi_in = ble.Reader{};

const Slot = extern struct { value: u16, kind: u8 };
const Strip = extern struct { id: u32, level: u16, muted: u8 };
const Song = extern struct { channel: u32, master: u32, track: u16, track_level: u16, main_level: u16, scenes: u16, scene: u8, playing: u8, muted: u8, knob_bank: u8, mix_bank: u8, mix_banks: u8, peak: u8, input: u8 };
const Steps = extern struct { valid: u16, on: u16, page: u8, pages: u8, enabled: u8, cursor: u8 };

export fn symbiosis_control_begin(wants: u8) void {
    board.begin(@bitCast(wants));
}
export fn symbiosis_control_name(name: ?[*:0]const u8) void {
    board.name = .from(if (name) |p| std.mem.span(p) else "");
}
export fn symbiosis_control_end() void {
    board = .{ .phase = .waiting, .name = board.name };
    line = null;
    reply_len = 0;
    midi_in = .{};
}
export fn symbiosis_control_ready() bool {
    return board.ready();
}
export fn symbiosis_control_receive(data: ?[*]const u8, len: usize) void {
    if (data) |p| board.receive(p[0..len]);
}
export fn symbiosis_control_next(buf: ?[*]u8, room: usize) usize {
    const p = buf orelse return 0;
    return if (board.next(p[0..room])) |x| x.len else 0;
}
export fn symbiosis_control_changed() c_int {
    return if (board.changed()) |i| @intCast(i) else -1;
}

export fn symbiosis_control_press(what: u8) bool {
    return board.push(.{ .press = std.enums.fromInt(wire.Press, what) orelse return false });
}
export fn symbiosis_control_scene(i: u8) bool {
    return board.push(.{ .scene = std.math.cast(u4, i) orelse return false });
}
export fn symbiosis_control_set(slot: u8, value: u16) bool {
    return board.set(std.math.cast(u3, slot) orelse return false, value);
}
export fn symbiosis_control_turn(slot: u8, steps: i16) bool {
    return board.turn(std.math.cast(u3, slot) orelse return false, steps);
}
export fn symbiosis_control_fade(strip: u8, value: u16) bool {
    return board.fade(std.math.cast(u3, strip) orelse return false, value);
}
export fn symbiosis_control_level(id: u32, value: u16) bool {
    return board.level(id, value);
}
export fn symbiosis_control_mute(strip: u8) bool {
    return board.mute(std.math.cast(u3, strip) orelse return false);
}
export fn symbiosis_control_select(strip: u8) bool {
    return board.select(std.math.cast(u3, strip) orelse return false);
}
export fn symbiosis_control_step(i: u8) bool {
    return board.step(std.math.cast(u4, i) orelse return false);
}
export fn symbiosis_control_step_page(by: i8) bool {
    return board.push(.{ .step_page = by });
}
export fn symbiosis_control_lane(by: i8) bool {
    return board.push(.{ .lane = by });
}
export fn symbiosis_control_bank(i: u8) bool {
    return board.push(.{ .bank = std.math.cast(u2, i) orelse return false });
}
export fn symbiosis_control_mix_bank(by: i8) bool {
    return board.push(.{ .mix_bank = by });
}
export fn symbiosis_control_midi(status: u8, a: u8, b: u8) bool {
    if (status < 0x80 or a > 127 or b > 127) return false;
    return board.push(.{ .midi = .{ .status = status, .a = a, .b = b } });
}

export fn symbiosis_control_song(to: *Song) void {
    const s = &board.state;
    to.* = .{
        .channel = s.song.channel,
        .master = s.song.master,
        .track = s.song.track,
        .track_level = s.levels.track,
        .main_level = s.levels.main,
        .scenes = s.scenes.filled,
        .scene = s.scenes.playing,
        .playing = @intFromBool(s.song.playing),
        .muted = @intFromBool(s.song.muted),
        .knob_bank = s.banks.knobs,
        .mix_bank = s.banks.mix,
        .mix_banks = s.banks.mixes,
        .peak = s.meters.peak,
        .input = s.meters.input,
    };
}
export fn symbiosis_control_slot(i: u8, to: *Slot) bool {
    if (i >= 8) return false;
    const x = &board.state.slots[i];
    to.* = .{ .value = x.value, .kind = @backingInt(x.kind) };
    return x.kind != .empty;
}
export fn symbiosis_control_strip(i: u8, to: *Strip) bool {
    if (i >= 8) return false;
    const x = &board.state.strips[i];
    to.* = .{ .id = x.id, .level = x.level, .muted = @intFromBool(x.muted) };
    return x.id != 0;
}
export fn symbiosis_control_steps(to: *Steps) void {
    const x = &board.state.steps;
    to.* = .{ .valid = x.valid, .on = x.on, .page = x.page, .pages = x.pages, .enabled = @intFromBool(x.enabled), .cursor = board.state.cursor };
}
/// UTF-8 with a zero behind it, as many whole letters as there is room for.
export fn symbiosis_control_text(what: u8, to: ?[*]u8, room: usize) usize {
    const p = to orelse return 0;
    if (room == 0) return 0;
    p[0] = 0;
    if (what >= wire.What.count) return 0;
    const s = board.state.texts[what].text();
    var n = @min(s.len, room - 1);
    while (n > 0 and n < s.len and s[n] & 0xc0 == 0x80) n -= 1;
    @memcpy(p[0..n], s[0..n]);
    p[n] = 0;
    return n;
}

/// One short message as a packet of Bluetooth LE MIDI.
export fn symbiosis_ble_midi_pack(to: ?[*]u8, room: usize, ms: u32, message: ?[*]const u8, len: usize) usize {
    if (to == null or message == null) return 0;
    var w = ble.Writer{ .buf = to.?[0..room] };
    return if (w.add(ms, message.?[0..len])) w.len else 0;
}
/// Calls `each` with every message of a packet, and with the pieces of long data.
export fn symbiosis_ble_midi_unpack(data: ?[*]const u8, len: usize, each: *const fn (?*anyopaque, u16, [*]const u8, usize) callconv(.c) void, context: ?*anyopaque) void {
    const p = data orelse return;
    var it = midi_in.read(p[0..len]);
    while (it.next()) |e| {
        const bytes = e.long orelse e.short[0..e.len];
        each(context, e.ms, bytes.ptr, bytes.len);
    }
}
/// A code for the board, from twelve bytes that nobody can guess. It is made once,
/// kept, and shown to whoever sits at the computer.
export fn symbiosis_lan_code(random: ?*const [12]u8, to: ?*[15]u8) void {
    const from = random orelse return;
    const out = to orelse return;
    out[0..14].* = Seal.show(Seal.make(from.*));
    out[14] = 0;
}
/// A computer has connected by TCP. `random` is new for every call. False if the code
/// is none.
export fn symbiosis_lan_begin(code: ?[*:0]const u8, random: ?*const [16]u8, wants: u8) bool {
    symbiosis_control_end();
    const known = Seal.read(std.mem.span(code orelse return false)) orelse return false;
    line = .init(.controller, known, (random orelse return false).*);
    board.begin(@bitCast(wants));
    reply_len = line.?.greet(&reply).len;
    return true;
}
/// What came behind one byte of length. False: hang up.
export fn symbiosis_lan_receive(body: ?[*]const u8, len: usize) bool {
    const s = if (line) |*s| s else return false;
    const from = body orelse return false;
    var out: [Seal.most_body]u8 = undefined;
    switch (s.hear(from[0..len], &out)) {
        .frame => |frame| board.receive(frame),
        .answer => |a| {
            if (reply_len != 0) return false;
            @memcpy(reply[0..a.len], a);
            reply_len = a.len;
        },
        .done => {},
        .stranger => {
            symbiosis_control_end();
            return false;
        },
    }
    return true;
}
/// The next that has to go out, with one byte of length in front of it, or 0.
export fn symbiosis_lan_next(to: ?[*]u8, room: usize) usize {
    const s = if (line) |*s| s else return 0;
    const out = to orelse return 0;
    if (room < Seal.most_body) return 0;
    if (reply_len != 0) {
        defer reply_len = 0;
        @memcpy(out[0..reply_len], reply[0..reply_len]);
        return reply_len;
    }
    if (!s.sealed()) return 0;
    var frame: [wire.most_frame]u8 = undefined;
    return s.put(board.next(&frame) orelse return 0, out[0..Seal.most_body]).len;
}
/// The datagram with which a controller on the network says where it can be called.
export fn symbiosis_lan_announce(to: ?[*]u8, room: usize, id: u64, data_port: u16, control_port: u16, name: ?[*:0]const u8) usize {
    if (to == null or room < lan.most or data_port == 0) return 0;
    const all = std.mem.span(name orelse "");
    return lan.write(to.?[0..lan.most], .{ .announce = .{ .id = id, .leads = false, .data = data_port, .control = control_port, .name = all[0..@min(all.len, lan.longest_name)] } }).len;
}

test "a board on the network lets in who knows its code, and nobody else" {
    const Host = @import("host.zig");
    const t = std.testing;
    defer symbiosis_control_end();
    var shown: [15]u8 = undefined;
    symbiosis_lan_code(&@splat(5), &shown);
    const code = shown[0..14 :0];
    for ([_]Seal.Code{ Seal.read("0000-0000-0000").?, Seal.read(code).? }, [_]bool{ false, true }) |typed, known| {
        try t.expect(symbiosis_lan_begin(code, &@splat(9), 0x1f));
        var computer = Seal.init(.computer, typed, @splat(1));
        var body: [Seal.most_body]u8 = undefined;
        var out: [Seal.most_body]u8 = undefined;
        var n = symbiosis_lan_next(&body, body.len);
        const answer = computer.hear(body[0..n], &out).answer;
        try t.expectEqual(known, symbiosis_lan_receive(answer.ptr, answer.len));
        if (!known) {
            try t.expectEqual(0, symbiosis_lan_next(&body, body.len));
            continue;
        }
        n = symbiosis_lan_next(&body, body.len);
        try t.expect(computer.hear(body[0..n], &out) == .done);
        var h = Host{};
        n = symbiosis_lan_next(&body, body.len);
        var it = h.receive(computer.hear(body[0..n], &out).frame, 0);
        try t.expectEqual(null, it.next());
        var s = wire.State{ .song = .{ .channel = 5 } };
        var frame: [wire.most_frame]u8 = undefined;
        while (h.next(&s, 0, &frame)) |f| {
            const sealed = computer.put(f, &out);
            try t.expect(symbiosis_lan_receive(sealed.ptr, sealed.len));
        }
        try t.expect(symbiosis_control_ready());
    }
    try t.expect(!symbiosis_lan_begin("no code", &@splat(9), 0x1f));
}
test "a board in C greets, shows a knob and turns it" {
    const Host = @import("host.zig");
    const t = std.testing;
    defer symbiosis_control_end();
    var buf: [64]u8 = undefined;
    try t.expect(symbiosis_control_next(&buf, buf.len) == 0 and !symbiosis_control_press(0));
    symbiosis_control_begin(0x1f);
    try t.expectEqual(0, symbiosis_control_next(&buf, wire.least_frame - 1));
    var h = Host{};
    var it = h.receive(buf[0..symbiosis_control_next(&buf, buf.len)], 0);
    try t.expectEqual(null, it.next());
    var s = wire.State{ .song = .{ .playing = true, .channel = 5 } };
    s.slots[3] = .{ .kind = .fader, .value = 99 };
    s.texts[wire.What.slot + 3] = .from("Cutöff");
    var out: [64]u8 = undefined;
    while (h.next(&s, 0, &out)) |f| symbiosis_control_receive(f.ptr, f.len);
    try t.expect(symbiosis_control_ready());
    var slot: Slot = undefined;
    try t.expect(symbiosis_control_slot(3, &slot) and slot.value == 99 and slot.kind == 2);
    try t.expect(!symbiosis_control_slot(2, &slot) and !symbiosis_control_slot(8, &slot));
    var song: Song = undefined;
    symbiosis_control_song(&song);
    try t.expect(song.playing == 1 and song.channel == 5);
    try t.expect(symbiosis_control_text(wire.What.slot + 3, &out, 5) == 3);
    try t.expectEqualStrings("Cut", out[0..3]);
    try t.expect(symbiosis_control_set(3, 1000) and !symbiosis_control_set(2, 1000) and !symbiosis_control_set(9, 0) and !symbiosis_control_press(200));
    it = h.receive(buf[0..symbiosis_control_next(&buf, buf.len)], 0);
    try t.expectEqual(1000, it.next().?.set.value);
    try t.expectEqual(5, symbiosis_ble_midi_pack(&buf, buf.len, 300, &[_]u8{ 0x90, 60, 1 }, 3));
    // The sizes that the header promises.
    try t.expect(@sizeOf(Song) == 24 and @sizeOf(Slot) == 4 and @sizeOf(Strip) == 8 and @sizeOf(Steps) == 8);
}
