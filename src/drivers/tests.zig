//! Runs the drivers against systems that are made up. Each of them plays into memory, and
//! can do what a real one does on a bad day.
const std = @import("std");
const drivers = @import("root.zig");
const Alsa = drivers.Alsa;
const Jack = drivers.Jack;
const Wasapi = drivers.Wasapi;
const pcm = drivers.pcm;
const testing = std.testing;
const expect = testing.expect;
const equal = testing.expectEqual;

/// Counts up from one frame to the next, a little on every channel, so that nothing can be
/// missing, doubled or on another channel without showing.
const Ramp = struct {
    at: u32 = 0,
    late: u32 = 0,
    asked: std.atomic.Value(u32) = .init(0),
    fn value(frame: u32, channel: u32) f32 {
        return @as(f32, @floatFromInt((frame % 4000 + 1) * 8 + channel)) / 32767.0;
    }
    fn fill(context: *anyopaque, to: []f32, channels: u32, late: u32) void {
        const r: *Ramp = @ptrCast(@alignCast(context));
        for (to, 0..) |*y, i| y.* = value(r.at + @as(u32, @intCast(i)) / channels, @intCast(i % channels));
        r.at += @intCast(to.len / channels);
        r.late = late;
        _ = r.asked.fetchAdd(1, .release);
    }
    fn source(r: *Ramp) drivers.Source {
        return .{ .context = r, .fill = &fill };
    }
};
/// Echo input on the same channel, wrapping around for extra outputs.
fn echo(_: *anyopaque, to: []f32, channels: u32, _: u32, input: []const f32, width: u32) void {
    for (to, 0..) |*v, i| v.* = input[i / channels * width + (i % channels) % width];
}
fn loopback() drivers.Source {
    return .{ .context = &Card.here, .fill = &unasked, .duplex = &echo };
}
fn unasked(_: *anyopaque, _: []f32, _: u32, _: u32) void {
    unreachable;
}
/// What a device has played.
const Tape = struct {
    bytes: [1 << 16]u8 = undefined,
    len: std.atomic.Value(usize) = .init(0),
    fn add(t: *Tape, from: []const u8) void {
        const at = t.len.load(.monotonic);
        const n = @min(from.len, t.bytes.len - at);
        @memcpy(t.bytes[at..][0..n], from[0..n]);
        t.len.store(at + n, .release);
    }
    fn sample(t: *const Tape, kind: pcm.Kind, i: usize) i64 {
        const b = t.bytes[i * kind.size() ..];
        return switch (kind) {
            .f32 => @intFromFloat(@round(@as(f32, @bitCast(std.mem.readInt(u32, b[0..4], .little))) * 32767)),
            .s16 => std.mem.readInt(i16, b[0..2], .little),
            .s24_packed => std.mem.readInt(i24, b[0..3], .little) >> 8,
            .s24_low => std.mem.readInt(i32, b[0..4], .little) >> 8,
            .s32, .s24_high => std.mem.readInt(i32, b[0..4], .little) >> 16,
        };
    }
    /// All that came is the ramp, from its first frame on.
    fn check(t: *const Tape, kind: pcm.Kind, channels: u32, skip: usize) !void {
        const count = t.len.load(.acquire) / kind.size();
        try expect(count > skip * channels + 100);
        for (skip * channels..count, 0..) |i, k| {
            const want: i64 = @intCast((k / channels % 4000 + 1) * 8 + k % channels);
            // The last bit can go either way where numbers are cut.
            try expect(@abs(t.sample(kind, i) - want) <= 1);
        }
    }
};
fn until(comptime f: anytype, x: anytype) !void {
    for (0..4000) |_| {
        if (f(x)) return;
        try testing.io.sleep(.fromMilliseconds(1), .awake);
    }
    return error.TookTooLong;
}
fn rest() void {
    testing.io.sleep(.fromMicroseconds(200), .awake) catch {};
}

/// ALSA with one card. Its tests run one after the other.
const Card = struct {
    var format: c_int = 0;
    var channels: c_uint = 0;
    var rate: c_uint = 0;
    var period: c_ulong = 0;
    var buffer: c_ulong = 0;
    /// The only format it takes.
    var takes: c_int = 14;
    var most: c_uint = 8;
    var tape: Tape = .{};
    var threshold: c_ulong = 0;
    var opened: i32 = 0;
    var answer: c_int = 0;
    var writes: u32 = 0;
    /// What a write says, once, at which of them.
    var trouble: c_long = 0;
    var when: u32 = 0;
    var mended: u32 = 0;
    /// It never takes more frames than that at a time.
    var bite: c_ulong = 1 << 20;
    var name: [64]u8 = undefined;
    var name_len: usize = 0;
    var here: u8 = 0;
    var mic: u8 = 0;
    const mic_handle: *anyopaque = &mic;
    var mic_takes: c_int = 14;
    var mic_rate: c_uint = 0;
    var mic_channels: c_uint = 0;
    var mic_answer: c_int = 0;
    var start_answer: c_int = 0;
    var starts: u32 = 0;
    var waiting: u32 = 0;
    var mic_bite: c_ulong = 1 << 20;
    var mic_at: u32 = 0;
    var reads: u32 = 0;
    var fail_at: u32 = 0;
    var read_error: c_long = 0;
    var prepared: u32 = 0;
    var resumed: u32 = 0;
    fn reset() void {
        takes = 14;
        most = 8;
        tape.len.store(0, .release);
        answer = 0;
        writes = 0;
        trouble = 0;
        mended = 0;
        bite = 1 << 20;
        mic_takes = 14;
        mic_rate = 0;
        mic_channels = 0;
        mic_answer = 0;
        start_answer = 0;
        starts = 0;
        waiting = 0;
        mic_bite = 1 << 20;
        mic_at = 0;
        reads = 0;
        fail_at = 0;
        read_error = 0;
        prepared = 0;
        resumed = 0;
    }
    const api = Alsa.Api{
        .pcm_open = @ptrCast(&open),
        .pcm_close = @ptrCast(&close),
        .pcm_drop = @ptrCast(&fine),
        .pcm_start = @ptrCast(&startMic),
        .pcm_avail = @ptrCast(&available),
        .pcm_wait = @ptrCast(&wait),
        .pcm_delay = @ptrCast(&delay),
        .pcm_writei = @ptrCast(&writei),
        .pcm_readi = @ptrCast(&readi),
        .pcm_prepare = @ptrCast(&prepare),
        .pcm_resume = @ptrCast(&resumeMic),
        .pcm_recover = @ptrCast(&recover),
        .pcm_hw_params_malloc = @ptrCast(&make),
        .pcm_hw_params_free = @ptrCast(&nothing),
        .pcm_hw_params_any = @ptrCast(&fine),
        .pcm_hw_params_set_access = @ptrCast(&fine),
        .pcm_hw_params_test_format = @ptrCast(&testFormat),
        .pcm_hw_params_set_format = @ptrCast(&setFormat),
        .pcm_hw_params_set_channels_near = @ptrCast(&setChannels),
        .pcm_hw_params_set_rate_near = @ptrCast(&setRate),
        .pcm_hw_params_set_period_size_near = @ptrCast(&setPeriod),
        .pcm_hw_params_set_buffer_size_near = @ptrCast(&setBuffer),
        .pcm_hw_params_get_period_size = @ptrCast(&getPeriod),
        .pcm_hw_params_get_buffer_size = @ptrCast(&getBuffer),
        .pcm_hw_params = @ptrCast(&fine),
        .pcm_sw_params_malloc = @ptrCast(&make),
        .pcm_sw_params_free = @ptrCast(&nothing),
        .pcm_sw_params_current = @ptrCast(&fine),
        .pcm_sw_params_set_start_threshold = @ptrCast(&setThreshold),
        .pcm_sw_params_set_avail_min = @ptrCast(&fine),
        .pcm_sw_params = @ptrCast(&fine),
        .pcm_info_malloc = @ptrCast(&make),
        .pcm_info_free = @ptrCast(&nothing),
        .pcm_info_set_device = @ptrCast(&setDevice),
        .pcm_info_set_subdevice = @ptrCast(&nothing),
        .pcm_info_set_stream = @ptrCast(&setDirection),
        .pcm_info_get_name = @ptrCast(&infoName),
        .card_next = @ptrCast(&cardNext),
        .ctl_open = @ptrCast(&ctlOpen),
        .ctl_close = @ptrCast(&fine),
        .ctl_pcm_next_device = @ptrCast(&nextDevice),
        .ctl_pcm_info = @ptrCast(&pcmInfo),
        .ctl_card_info_malloc = @ptrCast(&make),
        .ctl_card_info_free = @ptrCast(&nothing),
        .ctl_card_info = @ptrCast(&fine),
        .ctl_card_info_get_id = @ptrCast(&cardId),
        .ctl_card_info_get_name = @ptrCast(&cardName),
    };
    fn fine(_: ?*anyopaque) callconv(.c) c_int {
        return 0;
    }
    fn nothing(_: ?*anyopaque) callconv(.c) void {}
    fn make(to: *?*anyopaque) callconv(.c) c_int {
        to.* = &here;
        return 0;
    }
    fn open(to: *?*anyopaque, id: [*:0]const u8, direction: c_int, flags: c_int) callconv(.c) c_int {
        if (flags != 1) return -22;
        if (direction == 1 and mic_answer < 0) return mic_answer;
        if (answer < 0) return answer;
        name_len = std.mem.len(id);
        @memcpy(name[0..name_len], id[0..name_len]);
        opened += 1;
        to.* = if (direction == 1) &mic else &here;
        return 0;
    }
    fn close(_: *anyopaque) callconv(.c) c_int {
        opened -= 1;
        return 0;
    }
    fn wait(_: *anyopaque, _: c_int) callconv(.c) c_int {
        rest();
        return 1;
    }
    fn startMic(h: *anyopaque) callconv(.c) c_int {
        std.debug.assert(h == mic_handle);
        starts += 1;
        return start_answer;
    }
    fn available(h: *anyopaque) callconv(.c) c_long {
        std.debug.assert(h == mic_handle and starts != 0);
        if (waiting == 0) return @intCast(2 * period);
        waiting -= 1;
        return @intCast(period - 1);
    }
    fn delay(_: *anyopaque, to: *c_long) callconv(.c) c_int {
        to.* = 77;
        return 0;
    }
    fn writei(_: *anyopaque, from: [*]const u8, frames: c_ulong) callconv(.c) c_long {
        writes += 1;
        if (trouble != 0 and writes == when) {
            defer trouble = 0;
            return trouble;
        }
        const n = @min(frames, bite);
        const kind: pcm.Kind = switch (format) {
            14 => .f32,
            10 => .s32,
            6 => .s24_low,
            32 => .s24_packed,
            else => .s16,
        };
        tape.add(from[0 .. n * channels * kind.size()]);
        return @intCast(n);
    }
    fn readi(h: *anyopaque, to: [*]u8, frames: c_ulong) callconv(.c) c_long {
        std.debug.assert(h == mic_handle);
        reads += 1;
        if (reads == fail_at) return read_error;
        const n = @min(frames, mic_bite);
        const kind: pcm.Kind = switch (mic_takes) {
            14 => .f32,
            10 => .s32,
            6 => .s24_low,
            32 => .s24_packed,
            else => .s16,
        };
        for (0..n) |frame| for (0..mic_channels) |ch| {
            const sample = Ramp.value(mic_at + @as(u32, @intCast(frame)), @intCast(ch));
            const offset = (frame * mic_channels + ch) * kind.size();
            pcm.write(kind, &.{sample}, to[offset..][0..kind.size()]);
        };
        mic_at += @intCast(n);
        return @intCast(n);
    }
    fn prepare(h: *anyopaque) callconv(.c) c_int {
        std.debug.assert(h == mic_handle);
        prepared += 1;
        return 0;
    }
    fn resumeMic(h: *anyopaque) callconv(.c) c_int {
        std.debug.assert(h == mic_handle);
        resumed += 1;
        return -11;
    }
    fn recover(_: *anyopaque, status: c_int, _: c_int) callconv(.c) c_int {
        mended += 1;
        return if (status == -19) status else 0;
    }
    fn testFormat(h: *anyopaque, _: *anyopaque, f: c_int) callconv(.c) c_int {
        return if (f == (if (h == mic_handle) mic_takes else takes)) 0 else -22;
    }
    fn setFormat(h: *anyopaque, _: *anyopaque, f: c_int) callconv(.c) c_int {
        if (h != mic_handle) format = f;
        return 0;
    }
    fn setChannels(h: *anyopaque, _: *anyopaque, n: *c_uint) callconv(.c) c_int {
        n.* = @min(n.*, most);
        if (h == mic_handle) mic_channels = n.* else channels = n.*;
        return 0;
    }
    fn setRate(h: *anyopaque, _: *anyopaque, r: *c_uint, _: ?*c_int) callconv(.c) c_int {
        if (r.* > 96000) r.* = 96000;
        if (h == mic_handle and mic_rate != 0) r.* = mic_rate;
        rate = r.*;
        return 0;
    }
    fn setPeriod(_: *anyopaque, _: *anyopaque, n: *c_ulong, _: ?*c_int) callconv(.c) c_int {
        n.* = @max(n.*, 48);
        period = n.*;
        return 0;
    }
    fn setBuffer(_: *anyopaque, _: *anyopaque, n: *c_ulong) callconv(.c) c_int {
        buffer = n.*;
        return 0;
    }
    fn getPeriod(_: *anyopaque, n: *c_ulong, _: ?*c_int) callconv(.c) c_int {
        n.* = period;
        return 0;
    }
    fn getBuffer(_: *anyopaque, n: *c_ulong) callconv(.c) c_int {
        n.* = buffer;
        return 0;
    }
    fn setThreshold(_: *anyopaque, _: *anyopaque, n: c_ulong) callconv(.c) c_int {
        threshold = n;
        return 0;
    }
    // Two cards: the first plays on two devices and has one that only records, the second
    // has nothing.
    var asked: c_uint = 0;
    var stream: c_int = 0;
    fn setDirection(_: *anyopaque, direction: c_int) callconv(.c) void {
        stream = direction;
    }
    fn cardNext(n: *c_int) callconv(.c) c_int {
        n.* = if (n.* < 1) n.* + 1 else -1;
        return 0;
    }
    fn ctlOpen(to: *?*anyopaque, id: [*:0]const u8, _: c_int) callconv(.c) c_int {
        to.* = &here;
        return if (std.mem.eql(u8, std.mem.span(id), "hw:0")) 0 else -2;
    }
    fn nextDevice(_: *anyopaque, n: *c_int) callconv(.c) c_int {
        n.* = if (n.* < 2) n.* + 1 else -1;
        return 0;
    }
    fn setDevice(_: *anyopaque, n: c_uint) callconv(.c) void {
        asked = n;
    }
    fn pcmInfo(_: *anyopaque, _: *anyopaque) callconv(.c) c_int {
        if (stream == 1) return if (asked == 1) 0 else -2;
        return if (asked == 1) -2 else 0;
    }
    fn infoName(_: *anyopaque) callconv(.c) ?[*:0]const u8 {
        if (stream == 1) return "Line In";
        return if (asked == 0) "Line Out" else "S/PDIF";
    }
    fn cardId(_: *anyopaque) callconv(.c) ?[*:0]const u8 {
        return "Scarlett";
    }
    fn cardName(_: *anyopaque) callconv(.c) ?[*:0]const u8 {
        return "Scarlett 18i8 USB";
    }
};
fn full(_: void) bool {
    return Card.tape.len.load(.acquire) == Card.tape.bytes.len;
}

test "ALSA gets every frame once and on its channel, in each of its formats" {
    for ([_]c_int{ 14, 10, 6, 32, 2 }, [_]pcm.Kind{ .f32, .s32, .s24_low, .s24_packed, .s16 }) |takes, kind| {
        Card.reset();
        Card.takes = takes;
        Card.most = 6;
        // It takes less than it is given, and stops for a moment once.
        Card.bite = 37;
        Card.trouble = -11;
        Card.when = 9;
        const x = try Alsa.open(testing.allocator, &Card.api, .{ .id = "hw:CARD=Scarlett,DEV=0", .channels = 18, .frames = 64 });
        try testing.expectEqualStrings("hw:CARD=Scarlett,DEV=0", Card.name[0..Card.name_len]);
        try equal(drivers.Got{ .rate = 48000, .channels = 6, .frames = 64, .held = 192, .kind = kind }, x.got);
        try equal(192, Card.threshold);
        var ramp = Ramp{};
        try x.start(ramp.source());
        try until(full, {});
        try equal(0, x.state.drops.load(.acquire));
        x.stop();
        try equal(77, ramp.late);
        try equal(0, Card.opened);
        try Card.tape.check(kind, 6, 0);
    }
}
test "wide ALSA playback keeps all 256 channels separate and duplex negotiates the same width" {
    Card.reset();
    Card.most = 256;
    const x = try Alsa.open(testing.allocator, &Card.api, .{ .channels = 256, .frames = 64 });
    {
        defer x.stop();
        try equal(256, x.got.channels);
        var ramp = Ramp{};
        try x.start(ramp.source());
        try until(full, {});
    }
    try Card.tape.check(.f32, 256, 0);
    const duplex = try Alsa.open(testing.allocator, &Card.api, .{ .channels = 256, .capture = "default", .input_channels = 256 });
    defer duplex.stop();
    try equal(256, duplex.got.channels);
    try equal(256, duplex.got.input_channels);
}

test "ALSA goes on after a gap with the sound that was meant for it, and says when a device is gone" {
    for ([_]c_long{ -32, -86, -19 }) |trouble| {
        Card.reset();
        Card.trouble = trouble;
        Card.when = 5;
        const x = try Alsa.open(testing.allocator, &Card.api, .{});
        try equal(2, x.got.channels);
        var ramp = Ramp{};
        try x.start(ramp.source());
        if (trouble == -19) {
            try until(struct {
                fn f(y: *Alsa) bool {
                    return y.state.lost.load(.acquire);
                }
            }.f, x);
        } else {
            try until(full, {});
            try equal(1, Card.mended);
            try expect(!x.state.lost.load(.acquire));
        }
        try equal(@as(u32, if (trouble == -32) 1 else 0), x.state.drops.load(.acquire));
        x.stop();
        if (trouble != -19) try Card.tape.check(.f32, 2, 0);
        try equal(0, Card.opened);
    }
}
test "ALSA says why a device cannot be opened, and leaves nothing behind" {
    for ([_]c_int{ -16, -13, -2, -19 }, [_]drivers.Error{ error.DeviceBusy, error.NotAllowed, error.NoDevice, error.NoDevice }) |answer, want| {
        Card.reset();
        Card.answer = answer;
        try testing.expectError(want, Alsa.open(testing.allocator, &Card.api, .{}));
    }
    Card.reset();
    Card.takes = 99;
    try testing.expectError(error.FormatNotSupported, Alsa.open(testing.allocator, &Card.api, .{}));
    Card.reset();
    try testing.checkAllAllocationFailures(testing.allocator, struct {
        fn f(alloc: std.mem.Allocator) !void {
            (try Alsa.open(alloc, &Card.api, .{})).stop();
        }
    }.f, .{});
    try equal(0, Card.opened);
}
test "ALSA lists what the system has chosen and every output of the cards" {
    var room: [8]drivers.Device = undefined;
    const all = room[0..Alsa.list(&Card.api, &room)];
    try equal(3, all.len);
    try testing.expectEqualStrings("default", all[0].id.text());
    try expect(all[0].usual and !all[1].usual);
    try testing.expectEqualStrings("hw:CARD=Scarlett,DEV=0", all[1].id.text());
    try testing.expectEqualStrings("Scarlett 18i8 USB, Line Out", all[1].name.text());
    try testing.expectEqualStrings("hw:CARD=Scarlett,DEV=2", all[2].id.text());
    // There is not always room for all.
    try equal(2, Alsa.list(&Card.api, room[0..2]));
    try equal(1, Alsa.list(&Card.api, room[0..1]));
    try equal(0, Alsa.list(&Card.api, room[0..0]));
    const inputs = room[0..Alsa.listInputs(&Card.api, &room)];
    try equal(2, inputs.len);
    try testing.expectEqualStrings("hw:CARD=Scarlett,DEV=1", inputs[1].id.text());
    try testing.expectEqualStrings("Scarlett 18i8 USB, Line In", inputs[1].name.text());
}
test "ALSA keeps duplex in step across partial reads, writes and capture formats" {
    for ([_]c_int{ 14, 10, 6, 32, 2 }) |format| {
        Card.reset();
        Card.mic_bite = 17;
        Card.mic_takes = format;
        Card.bite = 37;
        const x = try Alsa.open(testing.allocator, &Card.api, .{ .capture = "hw:1", .frames = 96, .channels = 3, .input_channels = 3 });
        defer x.stop();
        try equal(3, x.got.input_channels);
        try equal(1, Card.threshold);
        try testing.expectEqualStrings("hw:1", Card.name[0..Card.name_len]);
        try x.start(loopback());
        try until(full, {});
        try equal(0, x.state.input_gaps.load(.acquire));
        try Card.tape.check(.f32, 3, 0);
    }
    try equal(0, Card.opened);
}
test "ALSA primes playback without consuming or recording missing input and bounds the wait" {
    for ([_]u32{ 4, 1000 }) |delay| {
        Card.reset();
        Card.waiting = delay;
        Card.bite = 37;
        const x = try Alsa.open(testing.allocator, &Card.api, .{ .capture = "default", .frames = 512 });
        {
            defer x.stop();
            try x.start(loopback());
            try until(full, {});
            try equal(0, x.state.input_gaps.load(.acquire));
            try equal(0, x.state.drops.load(.acquire));
            try expect(x.state.calls.load(.acquire) != 0);
        }
        try equal(1, Card.starts);
        const skipped = delay - Card.waiting;
        try expect(skipped >= 4 and skipped < 8);
        for (0..skipped * 512 * 2) |i| try equal(0, Card.tape.sample(.f32, i));
        try Card.tape.check(.f32, 2, skipped * 512);
    }
}
test "ALSA pads capture gaps exactly once and recovers without waiting on the mic" {
    for ([_]c_long{ -11, -4, -32, -86, 0 }) |failure| {
        Card.reset();
        Card.mic_bite = 32;
        Card.fail_at = 4; // A complete block, half a block and a missing half.
        Card.read_error = failure;
        const x = try Alsa.open(testing.allocator, &Card.api, .{ .capture = "default", .frames = 64, .input_channels = 1 });
        {
            defer x.stop();
            try x.start(loopback());
            try until(full, {});
            try equal(1, x.state.input_gaps.load(.acquire));
            try equal(0, x.state.drops.load(.acquire));
            try equal(@as(u32, @intFromBool(failure == -32)), x.state.input_drops.load(.acquire));
            for (0..192) |i| {
                const want: i64 = if (i >= 96 and i < 128) 0 else @intCast((i + 1 - (if (i >= 128) @as(usize, 32) else 0)) * 8);
                for (0..2) |ch| try equal(want, Card.tape.sample(.f32, 2 * i + ch));
            }
        }
        try equal(@as(u32, @intFromBool(failure == -32)), Card.prepared);
        try equal(1 + Card.prepared, Card.starts);
        try equal(@as(u32, @intFromBool(failure == -86)), Card.resumed);
        try equal(0, Card.opened);
    }
}
test "ALSA unwinds both directions on unplug, rate mismatch and failed setup" {
    const wish = drivers.Wish{ .capture = "default" };
    Card.reset();
    Card.mic_answer = -13;
    try testing.expectError(error.NotAllowed, Alsa.open(testing.allocator, &Card.api, wish));
    Card.mic_answer = 0;
    Card.mic_rate = 44100;
    try testing.expectError(error.FormatNotSupported, Alsa.open(testing.allocator, &Card.api, wish));
    Card.mic_rate = 0;
    try testing.expectError(error.FormatNotSupported, drivers.Stream.open(testing.allocator, .wasapi, wish));
    try testing.checkAllAllocationFailures(testing.allocator, struct {
        fn f(alloc: std.mem.Allocator) !void {
            (try Alsa.open(alloc, &Card.api, .{ .capture = "default" })).stop();
        }
    }.f, .{});
    for ([_]bool{ true, false }) |at_start| {
        Card.reset();
        if (at_start) Card.start_answer = -19;
        Card.fail_at = 2;
        Card.read_error = -19;
        const x = try Alsa.open(testing.allocator, &Card.api, wish);
        defer x.stop();
        var r = Ramp{};
        try testing.expectError(error.FormatNotSupported, x.start(r.source()));
        try x.start(loopback());
        try until(struct {
            fn f(y: *Alsa) bool {
                return y.state.lost.load(.acquire);
            }
        }.f, x);
        try equal(@as(u32, @intFromBool(!at_start)), x.state.calls.load(.acquire));
    }
    try equal(0, Card.opened);
}

/// JACK with three outputs. The tests are its server.
const Server = struct {
    var process: ?*const fn (u32, ?*anyopaque) callconv(.c) c_int = null;
    var gone: ?*const fn (?*anyopaque) callconv(.c) void = null;
    var context: ?*anyopaque = null;
    var there = true;
    var clients: i32 = 0;
    var ports: usize = 0;
    var rooms: [8][8192]f32 = undefined;
    var wires: usize = 0;
    var here: u8 = 0;
    var input_wires: usize = 0;
    var missing: ?*anyopaque = null;
    var playback = true;
    const physical = [_:null]?[*:0]const u8{ "system:playback_1", "system:playback_2", "system:playback_3" };
    const mics = [_:null]?[*:0]const u8{ "system:capture_1", "system:capture_2" };
    const api = Jack.Api{
        .client_open = @ptrCast(&open),
        .client_close = @ptrCast(&close),
        .activate = @ptrCast(&fine),
        .set_process_callback = @ptrCast(&setProcess),
        .set_xrun_callback = @ptrCast(&setOther),
        .on_shutdown = @ptrCast(&setGone),
        .get_sample_rate = @ptrCast(&rateOf),
        .get_buffer_size = @ptrCast(&sizeOf),
        .port_register = @ptrCast(&register),
        .port_get_buffer = @ptrCast(&bufferOf),
        .port_name = @ptrCast(&nameOf),
        .port_get_latency_range = @ptrCast(&latency),
        .get_ports = @ptrCast(&portsOf),
        .connect = @ptrCast(&connect),
        .free = @ptrCast(&nothing),
        .set_error_function = null,
    };
    fn open(_: [*:0]const u8, _: c_int, _: ?*c_int) callconv(.c) ?*anyopaque {
        if (!there) return null;
        clients += 1;
        return &here;
    }
    fn close(_: *anyopaque) callconv(.c) c_int {
        clients -= 1;
        ports = 0;
        return 0;
    }
    fn fine(_: *anyopaque) callconv(.c) c_int {
        return 0;
    }
    fn nothing(_: ?*anyopaque) callconv(.c) void {}
    fn setProcess(_: *anyopaque, f: *const fn (u32, ?*anyopaque) callconv(.c) c_int, c: ?*anyopaque) callconv(.c) c_int {
        process = f;
        context = c;
        return 0;
    }
    fn setOther(_: *anyopaque, _: *anyopaque, _: ?*anyopaque) callconv(.c) c_int {
        return 0;
    }
    fn setGone(_: *anyopaque, f: *const fn (?*anyopaque) callconv(.c) void, _: ?*anyopaque) callconv(.c) void {
        gone = f;
    }
    fn rateOf(_: *anyopaque) callconv(.c) u32 {
        return 44100;
    }
    fn sizeOf(_: *anyopaque) callconv(.c) u32 {
        return 128;
    }
    fn register(_: *anyopaque, name: [*:0]const u8, _: [*:0]const u8, flags: c_ulong, _: c_ulong) callconv(.c) ?*anyopaque {
        std.debug.assert(std.mem.startsWith(u8, std.mem.span(name), if (flags == 1) "in_" else "out_"));
        ports += 1;
        return &rooms[ports - 1];
    }
    fn bufferOf(p: *anyopaque, _: u32) callconv(.c) ?*anyopaque {
        if (missing == p) return null;
        return p;
    }
    fn nameOf(_: *anyopaque) callconv(.c) ?[*:0]const u8 {
        return "Symbiosis:out";
    }
    fn latency(_: *anyopaque, _: c_int, to: *[2]u32) callconv(.c) void {
        to.* = .{ 200, 300 };
    }
    fn portsOf(_: *anyopaque, _: ?*anyopaque, _: ?*anyopaque, flags: c_ulong) callconv(.c) ?[*:null]const ?[*:0]const u8 {
        if (flags == 6) return &mics;
        std.debug.assert(flags == 5);
        return if (playback) &physical else null;
    }
    fn connect(_: *anyopaque, from: [*:0]const u8, to: [*:0]const u8) callconv(.c) c_int {
        if (std.mem.startsWith(u8, std.mem.span(from), "system:capture_")) {
            std.debug.assert(std.mem.startsWith(u8, std.mem.span(to), "Symbiosis:"));
            input_wires += 1;
            return 0;
        }
        std.debug.assert(std.mem.startsWith(u8, std.mem.span(to), "system:playback_"));
        wires += 1;
        return 0;
    }
};
test "JACK gets a line of its own for every channel, however much it asks for at once" {
    Server.wires = 0;
    const x = try Jack.open(testing.allocator, &Server.api, .{ .channels = 8, .rate = 96000 });
    // It says how fast it goes, and there are only three outputs.
    try equal(drivers.Got{ .rate = 44100, .channels = 3, .frames = 128, .held = 128 }, x.got);
    var ramp = Ramp{};
    try x.start(ramp.source());
    try equal(3, Server.wires);
    var at: u32 = 0;
    for ([_]u32{ 128, 1, 6000, 128 }) |frames| {
        try equal(0, Server.process.?(frames, Server.context));
        for (0..frames) |i| for (0..3) |k| try equal(Ramp.value(at + @as(u32, @intCast(i)), @intCast(k)), Server.rooms[k][i]);
        at += frames;
    }
    try equal(300, ramp.late);
    try equal(4, x.state.calls.load(.acquire));
    Server.gone.?(Server.context);
    try expect(x.state.lost.load(.acquire));
    x.stop();
    try equal(0, Server.clients);
}
test "without a JACK that runs there is none, and none is started" {
    Server.there = false;
    defer Server.there = true;
    var room: [2]drivers.Device = undefined;
    try equal(0, Jack.list(&Server.api, &room));
    try testing.expectError(error.NoDevice, Jack.open(testing.allocator, &Server.api, .{}));
    Server.there = true;
    try equal(1, Jack.list(&Server.api, &room));
    try equal(3, room[0].channels);
    try testing.checkAllAllocationFailures(testing.allocator, struct {
        fn f(alloc: std.mem.Allocator) !void {
            (try Jack.open(alloc, &Server.api, .{})).stop();
        }
    }.f, .{});
    try equal(0, Server.clients);
}
test "JACK exposes physical and manual capture and reads each channel even across oversized blocks" {
    var room: [2]drivers.Device = undefined;
    try equal(2, Jack.listInputs(&Server.api, &room));
    try equal(2, room[0].channels);
    try testing.expectEqualStrings("default", room[0].id.text());
    try testing.expectEqualStrings("manual", room[1].id.text());
    try testing.expectError(error.NoDevice, Jack.open(testing.allocator, &Server.api, .{ .capture = "hw:1" }));
    try testing.expectError(error.FormatNotSupported, Jack.open(testing.allocator, &Server.api, .{ .capture = "default", .input_channels = 0 }));
    try testing.checkAllAllocationFailures(testing.allocator, struct {
        fn f(alloc: std.mem.Allocator) !void {
            (try Jack.open(alloc, &Server.api, .{ .capture = "default" })).stop();
        }
    }.f, .{});
    for ([_][]const u8{ "default", "manual" }, 0..) |mode, i| {
        Server.wires = 0;
        Server.input_wires = 0;
        Server.playback = i == 1;
        defer Server.playback = true;
        const x = try Jack.open(testing.allocator, &Server.api, .{ .capture = mode });
        defer x.stop();
        try equal(2, x.got.input_channels);
        try equal(4, Server.ports);
        try x.start(loopback());
        try equal(@as(usize, if (i == 0) 0 else 2), Server.wires);
        try equal(@as(usize, if (i == 0) 2 else 0), Server.input_wires);
        for (0..2) |ch| {
            for (0..6001) |frame| Server.rooms[2 + ch][frame] = Ramp.value(@intCast(frame), @intCast(ch));
        }
        try equal(0, Server.process.?(6001, Server.context));
        for (0..2) |ch| try testing.expectEqualSlices(f32, Server.rooms[2 + ch][0..6001], Server.rooms[ch][0..6001]);
        try equal(0, x.state.input_gaps.load(.acquire));
        Server.missing = &Server.rooms[3];
        defer Server.missing = null;
        Server.rooms[2][2] = std.math.nan(f32);
        try equal(0, Server.process.?(128, Server.context));
        try equal(1, x.state.input_gaps.load(.acquire));
        try equal(0, Server.rooms[0][2]);
        for (0..128) |k| try equal(0, Server.rooms[1][k]);
    }
    try equal(0, Server.clients);
}

/// Windows with one device. All of its objects count who holds them.
const Desk = struct {
    const Answer = Wasapi.Answer;
    const cc = Wasapi.cc;
    fn bad(n: u32) Answer {
        return @bitCast(0x88890000 | n);
    }
    var held: i32 = 0;
    var entered: std.atomic.Value(i32) = .init(0);
    var given: i32 = 0;
    var events: i32 = 0;
    var signal: std.atomic.Value(bool) = .init(false);
    /// The device itself.
    var tape: Tape = .{};
    var plays: std.atomic.Value(bool) = .init(false);
    var exclusive = false;
    var set_up = false;
    var size: u32 = 0;
    var period: u32 = 0;
    var filled: std.atomic.Value(u32) = .init(0);
    var room: [1 << 17]u8 = undefined;
    var frame: u32 = 8;
    var starts: u32 = 0;
    // What it is like.
    var modern = true;
    var alone_kind: pcm.Kind = .s24_high;
    var alone_rate: u32 = 48000;
    /// It only takes whole multiples of so many frames.
    var grain: u32 = 1;
    var refuses: Answer = 0;
    var dies_after: usize = 1 << 40;
    var mix = Wasapi.Format{ .channels = 2, .rate = 48000, .bytes_each_second = 384000, .frame = 8, .bits = 32, .valid = 32, .mask = 3, .sort = Wasapi.ids.float };

    fn reset() void {
        tape.len.store(0, .release);
        modern = true;
        alone_kind = .s24_high;
        alone_rate = 48000;
        grain = 1;
        refuses = 0;
        dies_after = 1 << 40;
        filled.store(0, .release);
        starts = 0;
    }
    fn clean() !void {
        try equal(0, held);
        try equal(0, entered.load(.acquire));
        try equal(0, given);
        try equal(0, events);
    }
    /// The next step of its converter: what is there is played, and more is asked for.
    fn turn() void {
        const n = if (exclusive) size else @min(period, filled.load(.acquire));
        if (filled.load(.acquire) >= n) {
            tape.add(room[0 .. n * frame]);
            const left = filled.load(.acquire) - n;
            std.mem.copyForwards(u8, room[0 .. left * frame], room[n * frame ..][0 .. left * frame]);
            filled.store(left, .release);
        }
    }

    const api = Wasapi.Api{
        .CoInitializeEx = &coInit,
        .CoUninitialize = &coLeave,
        .CoCreateInstance = &create,
        .CoTaskMemFree = &free,
        .PropVariantClear = &clear,
        .CreateEventW = &createEvent,
        .SetEvent = &setEvent,
        .WaitForSingleObject = &wait,
        .CloseHandle = &closeHandle,
        .AvSetMmThreadCharacteristicsW = &hurry,
        .AvSetMmThreadPriority = &priority,
        .AvRevertMmThreadCharacteristics = &revert,
    };
    fn coInit(_: ?*anyopaque, _: u32) callconv(cc) Answer {
        _ = entered.fetchAdd(1, .acq_rel);
        return 1;
    }
    fn coLeave() callconv(cc) void {
        _ = entered.fetchSub(1, .acq_rel);
    }
    fn create(id: *const Wasapi.Guid, _: ?*anyopaque, _: u32, sort: *const Wasapi.Guid, to: *?*Wasapi.Enumerator) callconv(cc) Answer {
        if (!id.is(&Wasapi.ids.MMDeviceEnumerator) or !sort.is(&Wasapi.ids.IMMDeviceEnumerator)) return -1;
        held += 1;
        to.* = &enumerator;
        return 0;
    }
    fn free(p: ?*anyopaque) callconv(cc) void {
        if (p != null) given -= 1;
    }
    fn clear(_: *Wasapi.Value) callconv(cc) Answer {
        given -= 1;
        return 0;
    }
    fn createEvent(_: ?*anyopaque, _: c_int, _: c_int, _: ?[*:0]const u16) callconv(cc) ?*anyopaque {
        events += 1;
        signal.store(false, .release);
        return &signal;
    }
    fn setEvent(_: *anyopaque) callconv(cc) c_int {
        signal.store(true, .release);
        return 1;
    }
    /// The driver waits for the next step, and here that is when it comes.
    fn wait(_: *anyopaque, _: u32) callconv(cc) u32 {
        rest();
        if (plays.load(.acquire)) turn();
        signal.store(false, .release);
        return 0;
    }
    fn closeHandle(_: *anyopaque) callconv(cc) c_int {
        events -= 1;
        return 1;
    }
    var here: u8 = 0;
    fn hurry(_: [*:0]const u16, _: *u32) callconv(cc) ?*anyopaque {
        return &here;
    }
    fn priority(_: *anyopaque, _: c_int) callconv(cc) c_int {
        return 1;
    }
    fn revert(_: *anyopaque) callconv(cc) c_int {
        return 1;
    }

    fn Object(comptime T: type) type {
        return struct {
            fn query(_: *T, _: *const Wasapi.Guid, _: *?*anyopaque) callconv(cc) Answer {
                return -1;
            }
            fn hold(_: *T) callconv(cc) u32 {
                held += 1;
                return 1;
            }
            fn drop(_: *T) callconv(cc) u32 {
                held -= 1;
                return 0;
            }
            const base = Wasapi.Base(T){ .QueryInterface = &query, .AddRef = &hold, .Release = &drop };
        };
    }
    var enumerator = Wasapi.Enumerator{ .table = &.{
        .base = Object(Wasapi.Enumerator).base,
        .EnumAudioEndpoints = &endpoints,
        .GetDefaultAudioEndpoint = &usual,
        .GetDevice = &byId,
        .RegisterEndpointNotificationCallback = &here,
        .UnregisterEndpointNotificationCallback = &here,
    } };
    fn endpoints(_: *Wasapi.Enumerator, flow: c_int, state: u32, to: *?*Wasapi.Collection) callconv(cc) Answer {
        if (flow != 0 or state != 1) return -1;
        held += 1;
        to.* = &collection;
        return 0;
    }
    fn usual(_: *Wasapi.Enumerator, flow: c_int, _: c_int, to: *?*Wasapi.Endpoint) callconv(cc) Answer {
        if (flow != 0) return -1;
        held += 1;
        to.* = &endpoint;
        return 0;
    }
    const name = std.unicode.utf8ToUtf16LeStringLiteral("{0.0.0.00000000}.{abc}");
    fn byId(_: *Wasapi.Enumerator, id: [*:0]const u16, to: *?*Wasapi.Endpoint) callconv(cc) Answer {
        if (!std.mem.eql(u16, std.mem.span(id), name)) return -1;
        held += 1;
        to.* = &endpoint;
        return 0;
    }
    var collection = Wasapi.Collection{ .table = &.{ .base = Object(Wasapi.Collection).base, .GetCount = &count, .Item = &item } };
    fn count(_: *Wasapi.Collection, n: *u32) callconv(cc) Answer {
        n.* = 1;
        return 0;
    }
    fn item(_: *Wasapi.Collection, _: u32, to: *?*Wasapi.Endpoint) callconv(cc) Answer {
        held += 1;
        to.* = &endpoint;
        return 0;
    }
    var endpoint = Wasapi.Endpoint{ .table = &.{ .base = Object(Wasapi.Endpoint).base, .Activate = &activate, .OpenPropertyStore = &store, .GetId = &getId, .GetState = &state_ } };
    fn activate(_: *Wasapi.Endpoint, id: *const Wasapi.Guid, _: u32, _: ?*const anyopaque, to: *?*Wasapi.Client) callconv(cc) Answer {
        if (id.is(&Wasapi.ids.IAudioClient3)) {
            if (!modern) return -1;
        } else if (!id.is(&Wasapi.ids.IAudioClient)) return -1;
        held += 1;
        set_up = false;
        to.* = &client;
        return 0;
    }
    fn store(_: *Wasapi.Endpoint, _: u32, to: *?*Wasapi.Properties) callconv(cc) Answer {
        held += 1;
        to.* = &properties;
        return 0;
    }
    fn getId(_: *Wasapi.Endpoint, to: *?[*:0]u16) callconv(cc) Answer {
        given += 1;
        to.* = @constCast(name);
        return 0;
    }
    fn state_(_: *Wasapi.Endpoint, _: *u32) callconv(cc) Answer {
        return 0;
    }
    var properties = Wasapi.Properties{ .table = &.{ .base = Object(Wasapi.Properties).base, .GetCount = &here, .GetAt = &here, .GetValue = &getValue, .SetValue = &here, .Commit = &here } };
    fn getValue(_: *Wasapi.Properties, _: *const Wasapi.Key, to: *Wasapi.Value) callconv(cc) Answer {
        given += 1;
        to.* = .{ .kind = 31, .text = std.unicode.utf8ToUtf16LeStringLiteral("Lautsprecher (Gerät)") };
        return 0;
    }
    var client = Wasapi.Client{ .table = &.{
        .base = Object(Wasapi.Client).base,
        .Initialize = &initialize,
        .GetBufferSize = &getSize,
        .GetStreamLatency = &getLatency,
        .GetCurrentPadding = &padding,
        .IsFormatSupported = &supported,
        .GetMixFormat = &getMix,
        .GetDevicePeriod = &getPeriod,
        .Start = &startIt,
        .Stop = &stopIt,
        .Reset = &stopIt,
        .SetEventHandle = &setHandle,
        .GetService = &service,
        .IsOffloadCapable = &here,
        .SetClientProperties = &here,
        .GetBufferSizeLimits = &here,
        .GetSharedModeEnginePeriod = &engine,
        .GetCurrentSharedModeEnginePeriod = &here,
        .InitializeSharedAudioStream = &quick,
    } };
    fn initialize(_: *Wasapi.Client, mode: c_int, flags: u32, long: i64, step: i64, f: *const Wasapi.Format, _: ?*const Wasapi.Guid) callconv(cc) Answer {
        if (set_up) return bad(2);
        if (refuses != 0) return refuses;
        if (flags != 0x40000) return bad(0x21);
        exclusive = mode == 1;
        const frames: u32 = @intCast(@divFloor(long * f.rate + 5_000_000, 10_000_000));
        if (exclusive) {
            if (long != step) return bad(0x13);
            size = (frames + grain - 1) / grain * grain;
            if (size != frames) return bad(0x19);
        } else {
            if (step != 0) return -1;
            size = frames;
            period = 480;
        }
        frame = f.frame;
        set_up = true;
        return 0;
    }
    fn getSize(_: *Wasapi.Client, n: *u32) callconv(cc) Answer {
        n.* = size;
        return 0;
    }
    fn getLatency(_: *Wasapi.Client, n: *i64) callconv(cc) Answer {
        n.* = 10_000;
        return 0;
    }
    fn padding(_: *Wasapi.Client, n: *u32) callconv(cc) Answer {
        if (tape.len.load(.acquire) > dies_after) return bad(4);
        n.* = filled.load(.acquire);
        return 0;
    }
    fn supported(_: *Wasapi.Client, mode: c_int, f: *const Wasapi.Format, closest: ?*?*Wasapi.Format) callconv(cc) Answer {
        if (mode != 1 or closest != null) return -1;
        const float = f.sort.is(&Wasapi.ids.float);
        return if (float == (alone_kind == .f32) and f.bits == alone_kind.size() * 8 and f.valid == alone_kind.bits() and f.rate == alone_rate) 0 else bad(8);
    }
    fn getMix(_: *Wasapi.Client, to: *?*Wasapi.Format) callconv(cc) Answer {
        given += 1;
        to.* = &mix;
        return 0;
    }
    fn getPeriod(_: *Wasapi.Client, a: ?*i64, b: ?*i64) callconv(cc) Answer {
        if (a) |x| x.* = 100_000;
        if (b) |x| x.* = 30_000;
        return 0;
    }
    fn startIt(_: *Wasapi.Client) callconv(cc) Answer {
        starts += 1;
        plays.store(true, .release);
        return 0;
    }
    fn stopIt(_: *Wasapi.Client) callconv(cc) Answer {
        plays.store(false, .release);
        return 0;
    }
    fn setHandle(_: *Wasapi.Client, _: *anyopaque) callconv(cc) Answer {
        return 0;
    }
    fn service(_: *Wasapi.Client, id: *const Wasapi.Guid, to: *?*Wasapi.Render) callconv(cc) Answer {
        if (!id.is(&Wasapi.ids.IAudioRenderClient)) return -1;
        held += 1;
        to.* = &render;
        return 0;
    }
    fn engine(_: *Wasapi.Client, _: *const Wasapi.Format, a: *u32, b: *u32, c: *u32, d: *u32) callconv(cc) Answer {
        a.*, b.*, c.*, d.* = .{ 480, 32, 128, 480 };
        return 0;
    }
    fn quick(_: *Wasapi.Client, flags: u32, frames: u32, f: *const Wasapi.Format, _: ?*const Wasapi.Guid) callconv(cc) Answer {
        if (refuses != 0) return refuses;
        if (flags != 0x40000 or frames % 32 != 0 or frames < 128) return -1;
        exclusive = false;
        period = frames;
        size = 2 * frames + 48;
        frame = f.frame;
        set_up = true;
        return 0;
    }
    var render = Wasapi.Render{ .table = &.{ .base = Object(Wasapi.Render).base, .GetBuffer = &getBuffer, .ReleaseBuffer = &give } };
    var lent: u32 = 0;
    fn getBuffer(_: *Wasapi.Render, n: u32, to: *?[*]u8) callconv(cc) Answer {
        if (filled.load(.acquire) + n > size) return bad(6);
        lent = n;
        to.* = room[filled.load(.acquire) * frame ..].ptr;
        return 0;
    }
    fn give(_: *Wasapi.Render, n: u32, flags: u32) callconv(cc) Answer {
        if (n > lent) return bad(9);
        if (flags == 2) @memset(room[filled.load(.acquire) * frame ..][0 .. n * frame], 0);
        _ = filled.fetchAdd(n, .acq_rel);
        return 0;
    }
};
fn heard(_: void) bool {
    return Desk.tape.len.load(.acquire) == Desk.tape.bytes.len;
}

test "WASAPI gets every frame once, shared by the new way and by the old one" {
    for ([_]bool{ true, false }) |modern| {
        Desk.reset();
        Desk.modern = modern;
        const x = try Wasapi.open(testing.allocator, &Desk.api, .{ .rate = 96000, .frames = 300 });
        // 300 frames at 96000 are 150 here, and the next step is 160.
        try equal(drivers.Got{ .rate = 48000, .channels = 2, .frames = if (modern) 160 else 480, .held = if (modern) 368 else 960 }, x.got);
        var ramp = Ramp{};
        try x.start(ramp.source());
        try until(heard, {});
        try expect(!x.state.lost.load(.acquire) and x.state.first.load(.acquire));
        try equal(0, x.state.drops.load(.acquire));
        x.stop();
        // A millisecond in the device, behind what waits in front of it.
        try expect(ramp.late >= 48 and ramp.late <= 48 + x.got.held);
        try Desk.tape.check(.f32, 2, if (modern) 368 else 960);
        try Desk.clean();
    }
}
test "wide WASAPI accepts a 256-channel mix format, rejects 257" {
    Desk.reset();
    const original = Desk.mix;
    defer Desk.mix = original;
    Desk.mix.channels = 256;
    Desk.mix.frame = 1024;
    Desk.mix.mask = 0;
    Desk.mix.bytes_each_second = 48000 * 1024;
    {
        const x = try Wasapi.open(testing.allocator, &Desk.api, .{});
        defer x.stop();
        try equal(256, x.got.channels);
    }
    try Desk.clean();
    Desk.mix.channels = 257;
    Desk.mix.frame = 1028;
    Desk.mix.bytes_each_second = 48000 * 1028;
    try testing.expectError(error.FormatNotSupported, Wasapi.open(testing.allocator, &Desk.api, .{}));
    try Desk.clean();
}

test "WASAPI alone finds the format, the rate and the size that the device takes" {
    for ([_]pcm.Kind{ .f32, .s32, .s24_high, .s24_packed, .s16 }, [_]u32{ 44100, 48000, 96000, 44100, 48000 }) |kind, rate| {
        Desk.reset();
        Desk.alone_kind = kind;
        Desk.alone_rate = rate;
        Desk.grain = 128;
        const x = try Wasapi.open(testing.allocator, &Desk.api, .{ .rate = if (rate == 96000) 96000 else 88200, .frames = 200, .alone = true, .id = "{0.0.0.00000000}.{abc}" });
        try equal(kind, x.got.kind);
        try equal(rate, x.got.rate);
        try expect(x.got.frames % 128 == 0 and x.got.frames == x.got.held);
        var ramp = Ramp{};
        try x.start(ramp.source());
        try until(heard, {});
        const held = x.got.held;
        x.stop();
        try Desk.tape.check(kind, 2, held);
        try Desk.clean();
    }
}
test "WASAPI says when a device goes, and gives everything back" {
    Desk.reset();
    Desk.dies_after = 20_000;
    const x = try Wasapi.open(testing.allocator, &Desk.api, .{});
    var ramp = Ramp{};
    try x.start(ramp.source());
    try until(struct {
        fn f(y: *Wasapi) bool {
            return y.state.lost.load(.acquire);
        }
    }.f, x);
    x.stop();
    try Desk.clean();
    // The reasons why it does not open.
    for ([_]u32{ 0xa, 0xe, 4 }, [_]drivers.Error{ error.DeviceBusy, error.NotAllowed, error.NoDevice }) |n, want| {
        Desk.reset();
        Desk.refuses = Desk.bad(n);
        for ([_]bool{ false, true }) |alone| try testing.expectError(want, Wasapi.open(testing.allocator, &Desk.api, .{ .alone = alone }));
        try Desk.clean();
    }
    Desk.reset();
    Desk.alone_rate = 11025;
    try testing.expectError(error.FormatNotSupported, Wasapi.open(testing.allocator, &Desk.api, .{ .alone = true }));
    try testing.expectError(error.NoDevice, Wasapi.open(testing.allocator, &Desk.api, .{ .id = "{somebody else}" }));
    try Desk.clean();
    Desk.reset();
    try testing.checkAllAllocationFailures(testing.allocator, struct {
        fn f(alloc: std.mem.Allocator) !void {
            (try Wasapi.open(alloc, &Desk.api, .{})).stop();
        }
    }.f, .{});
    try Desk.clean();
}
test "WASAPI lists its devices by the names that Windows shows" {
    Desk.reset();
    var room: [4]drivers.Device = undefined;
    try equal(1, Wasapi.list(&Desk.api, &room));
    try testing.expectEqualStrings("Lautsprecher (Gerät)", room[0].name.text());
    try testing.expectEqualStrings("{0.0.0.00000000}.{abc}", room[0].id.text());
    try expect(room[0].usual and room[0].channels == 2 and room[0].rate == 48000);
    try equal(0, Wasapi.list(&Desk.api, room[0..0]));
    try Desk.clean();
}
