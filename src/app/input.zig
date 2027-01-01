//! The audio input, which has a clock of its own. What it hears
//! waits in an `Inlet` until playback fetches it. macOS asks the user before a
//! program may listen, so nothing is opened until the rack has a use for it.
//! Main thread, except for the callback.
const std = @import("std");
const cocoa = @import("cocoa.zig");
const Audio = @import("audio.zig");
const Midi = @import("midi.zig");
const Hardware = @import("hardware.zig");
const one = Hardware.one;
const Inlet = @import("../rack/inlet.zig");
const Input = @This();
const Obj = cocoa.Obj;
const Text = cocoa.Text;
const call = cocoa.call;

extern fn AudioUnitRender(unit: Audio.Unit, flags: *u32, stamp: *const Audio.Stamp, bus: u32, frames: u32, data: *Audio.Buffers) i32;
extern fn dlopen(path: Text, mode: c_int) ?Obj;
extern fn objc_lookUpClass(name: Text) ?Obj;
extern const _NSConcreteGlobalBlock: [32]?*anyopaque;

/// What the system says about a device. Nobody has to be asked for this.
pub const Setup = struct {
    /// Its number, which is another one when it comes back.
    device: u32,
    rate: f64,
    count: u32,
    /// Playback has the same clock, frame by frame.
    same: bool,
    /// Frames of the rack that the converters take on both ways together.
    converters: u32,
    /// And the one that listens alone.
    inward: u32 = 0,
};
pub const Permission = enum { unknown, impossible, refused, given };
/// What the system is asked for. Tests take its place.
pub const System = struct {
    look: *const fn (*const Input) ?Setup = look,
    allowed: *const fn () Permission = allowed,
    ask: *const fn () void = ask,
    start: *const fn (*Input) anyerror!void = start,
    stop: *const fn (*Input) void = stop,
};
pub const State = enum {
    /// Nobody listens.
    off,
    missing,
    /// The user has not answered yet.
    asking,
    refused,
    /// macOS only lets programs listen that say what for, and those are in a bundle.
    bare,
    /// Nothing has come in yet.
    starting,
    open,
    broken,
};
/// Calls from one look at the system to the next, at 30 in a second.
const pause = 30;
/// Looks without anything new before the device counts as broken.
const patience = 3;
/// Looks to skip after that.
const penance = 5;
/// The largest buffer of a device.
const room = 4096;

/// Of the rack.
rate: f64,
system: System = .{},
state: State = .off,
/// The device to listen to, or 0 for the one that the Mac has chosen. It is `away` if
/// that is another one than somebody wants.
wish: u32 = 0,
away: bool = false,
/// The HAL manages the shared input clock and buffer sizes.
merged: ?struct { uid: Hardware.Uid, channels: u32, rate: f64 } = null,
/// The one that plays, or 0 for the Mac's choice, and how much of the sound this one
/// hands over at once if it is another one.
output: u32 = 0,
frames: u32 = 128,
/// The device that there is, open or not.
found: ?Setup = null,
inlet: Inlet = .{},
wanted: bool = false,
rest: u32 = 0,
asked: bool = false,
running: bool = false,
/// How often it was opened.
runs: u32 = 0,
/// Frames that had come in at the last look, and looks since then.
heard: u64 = 0,
still: u32 = 0,

// What the callback uses. It does not change while the device runs.
unit: Audio.Unit = undefined,
setup: Setup = undefined,
device: Inlet.Device = undefined,
data: [room * Inlet.channels]f32 = undefined,

pub fn create(alloc: std.mem.Allocator, rate: f64) !*Input {
    Inlet.prepare();
    const x = try alloc.create(Input);
    x.* = .{ .rate = rate };
    return x;
}
/// Playback must have stopped.
pub fn destroy(x: *Input, alloc: std.mem.Allocator) void {
    x.close();
    alloc.destroy(x);
}
/// Another rate for the rack, which must not run. The device begins anew.
pub fn pace(x: *Input, rate: f64) void {
    x.close();
    x.rate = rate;
    x.rest = 0;
}
/// How many channels there are to choose from.
pub fn channels(x: *const Input) usize {
    // Aggregate devices may advertise more channels than we can capture.
    // Match the actual stream width, including for talkback selection.
    return if (x.found) |f| @min(f.count, Inlet.channels) else 0;
}
/// What the user should know, if anything.
pub fn text(x: *const Input) []const u8 {
    return switch (x.state) {
        .off, .starting, .open => "",
        .missing => if (x.away) "The interface that you listen to is not there. Connect it, or choose another one in the AUDIO tab." else "There is no audio input. Connect one, or choose one in the AUDIO tab.",
        .asking => "macOS asks whether Symbiosis may listen to your audio input.",
        .refused => "macOS does not let Symbiosis listen. Allow it in System Settings, Privacy & Security, Microphone, and open Symbiosis again.",
        .bare => "Only Symbiosis.app may listen to an audio input. Open it from the Finder.",
        .broken => "The audio input does not work. Choose another one in the AUDIO tab.",
    };
}

/// Many times a second. The device runs while it is wanted, and is opened again
/// if it stops, changes or is another one. True if the state is a new one.
pub fn tick(x: *Input, wanted: bool) bool {
    x.rest -|= 1;
    if (wanted == x.wanted and x.rest > 0) return false;
    x.wanted = wanted;
    x.rest = pause;
    x.found = x.system.look(x);
    const old = x.state;
    x.state = x.next();
    return x.state != old;
}
fn next(x: *Input) State {
    const now = x.found orelse {
        x.close();
        return if (x.wanted) .missing else .off;
    };
    if (!x.wanted) {
        x.close();
        return .off;
    }
    if (x.running) {
        x.tell(&now);
        const heard = x.inlet.written.load(.acquire);
        x.still = if (heard == x.heard) x.still + 1 else 0;
        x.heard = heard;
        const other = now.device != x.setup.device or now.rate != x.setup.rate or now.count != x.setup.count or now.same != x.setup.same;
        if (!other and x.still < patience) return if (x.still == 0) .open else x.state;
        x.close();
        if (!other) return x.fail();
    }
    switch (x.system.allowed()) {
        .given => {},
        .refused => return .refused,
        .impossible => return .bare,
        .unknown => {
            // The answer is there at one of the next looks.
            if (!x.asked) x.system.ask();
            x.asked = true;
            return .asking;
        },
    }
    x.runs += 1;
    x.setup = now;
    x.device = .{ .run = x.runs, .frame = Midi.second() / now.rate, .count = @min(now.count, Inlet.channels), .same = now.same };
    x.heard = x.inlet.written.load(.monotonic);
    x.still = 0;
    x.tell(&now);
    x.system.start(x) catch return x.fail();
    x.running = true;
    return .starting;
}
fn tell(x: *Input, now: *const Setup) void {
    x.inlet.converters.store(now.converters, .monotonic);
    x.inlet.inward.store(now.inward, .monotonic);
}
fn fail(x: *Input) State {
    x.rest = penance * pause;
    return .broken;
}
pub fn detach(x: *Input) void {
    x.close();
    x.found = null;
    x.state = .off;
    x.rest = 0;
}
fn close(x: *Input) void {
    x.inlet.cv_run.store(0, .release);
    if (x.running) x.system.stop(x);
    x.running = false;
}

pub fn look(x: *const Input) ?Setup {
    if (x.away or (x.merged != null and x.wish == 0)) return null;
    const device = if (x.wish != 0) x.wish else Hardware.usual(Hardware.inward);
    if (device == 0) return null;
    const count = Hardware.channels(device, Hardware.inward);
    const speed = one(f64, device, "nsrt", Hardware.global) orelse 0;
    if (count == 0 or !(speed >= 1000 and speed <= 1e6)) return null;
    // A reduced aggregate can surface between the interface checks. Do
    // not open that device or shift existing track inputs in the gap.
    if (x.merged) |m| {
        var buf: [256]u8 = undefined;
        if (count != m.channels or speed != m.rate or
            !std.mem.eql(u8, m.uid.text(), Hardware.says(device, "uid ", &buf))) return null;
    }
    const output = x.player();
    const other = one(f64, output, "nsrt", Hardware.global) orelse 0;
    return .{
        .device = device,
        .rate = speed,
        .count = count,
        .same = device == output and speed == x.rate and other == x.rate,
        .inward = @intFromFloat(@round(way(device, Hardware.inward, speed) * x.rate)),
        .converters = @intFromFloat(@round((way(device, Hardware.inward, speed) + way(output, Hardware.outward, other)) * x.rate)),
    };
}
fn player(x: *const Input) u32 {
    return if (x.output != 0) x.output else Hardware.usual(Hardware.outward);
}
/// Seconds between the converter and what a device says about its time.
fn way(object: u32, scope: u32, rate: f64) f64 {
    return if (rate > 0) @min(2, @as(f64, @floatFromInt(Hardware.way(object, scope))) / rate) else 0;
}
/// The name of a device, as the Sound settings show it.
pub fn nameOf(device: u32, buf: []u8) []const u8 {
    return Hardware.says(device, "lnam", buf);
}

/// A piece of code the way Objective-C hands it around.
const Block = extern struct {
    isa: *const anyopaque,
    /// It is never copied, and nothing belongs to it.
    flags: u32 = 1 << 28,
    reserved: u32 = 0,
    run: *const anyopaque,
    about: *const [2]usize = &.{ 0, 32 },
    fn of(f: *const anyopaque) Block {
        return .{ .isa = &_NSConcreteGlobalBlock, .run = f };
    }
};
var answer: Block = undefined;
/// The class that knows about permissions, from a framework that nothing else
/// here needs.
fn guard() ?Obj {
    _ = dlopen("/System/Library/Frameworks/AVFoundation.framework/AVFoundation", 1);
    return objc_lookUpClass("AVCaptureDevice");
}
fn allowed() Permission {
    const class = guard() orelse return .impossible;
    return switch (call(isize, class, "authorizationStatusForMediaType:", .{cocoa.string("soun")})) {
        // To ask without a reason ends the program.
        0 => if (call(?Obj, call(Obj, cocoa.objc_getClass("NSBundle"), "mainBundle", .{}), "objectForInfoDictionaryKey:", .{cocoa.string("NSMicrophoneUsageDescription")}) == null) .impossible else .unknown,
        3 => .given,
        else => .refused,
    };
}
fn ask() void {
    const class = guard() orelse return;
    answer = .of(&answered);
    call(void, class, "requestAccessForMediaType:completionHandler:", .{ cocoa.string("soun"), @as(Obj, &answer) });
}
/// On a thread of the system. The next look finds out what the answer was.
fn answered(_: *Block, _: bool) callconv(.c) void {}

fn start(x: *Input) !void {
    const unit = try Audio.make("ahal");
    errdefer Audio.dispose(unit);
    // It only listens. Which device to is said after that.
    try Audio.set(unit, 2003, 1, 1, &@as(u32, 1));
    try Audio.set(unit, 2003, 2, 0, &@as(u32, 0));
    // Short buffers come sooner. Playback keeps its own if it has this device, too.
    if (x.merged == null and x.setup.device != x.player()) _ = Hardware.setFrames(x.setup.device, x.frames);
    try Audio.set(unit, 2000, 0, 0, &x.setup.device);
    // It cannot change the rate, only the format.
    const actual = Audio.get(Audio.Format, unit, 8, 1, 1) orelse return error.AudioDevice;
    if (actual.rate != x.setup.rate) return error.AudioDevice;
    try x.listen(unit, 1);
    try Audio.set(unit, 2005, 0, 0, &Audio.Callback{ .run = &hear, .context = x });
    try Audio.run(unit);
}
/// What the unit hands over on this bus.
fn listen(x: *Input, unit: Audio.Unit, bus: u32) !void {
    const n = x.device.count;
    try Audio.set(unit, 8, 2, bus, &Audio.Format{ .rate = x.setup.rate, .packet_bytes = 4 * n, .frame_bytes = 4 * n, .channels = n });
    try Audio.set(unit, 14, 0, 0, &@as(u32, room));
    x.unit = unit;
}
fn stop(x: *Input) void {
    Audio.dispose(x.unit);
}
/// The device's thread: a buffer is there.
fn hear(context: *anyopaque, flags: *u32, stamp: *const Audio.Stamp, bus: u32, frames: u32, _: ?*Audio.Buffers) callconv(.c) i32 {
    const x: *Input = @ptrCast(@alignCast(context));
    const n = frames * x.device.count;
    if (n > x.data.len) return 0;
    var list = Audio.Buffers{ .channels = x.device.count, .bytes = 4 * n, .data = &x.data };
    const status = AudioUnitRender(x.unit, flags, stamp, bus, frames, &list);
    if (status != 0) return status;
    const here = Midi.now();
    const long: u64 = @intFromFloat(@as(f64, @floatFromInt(frames)) * x.device.frame);
    const data = list.data orelse return 0;
    x.inlet.write(&x.device, if (stamp.flags & 2 != 0) stamp.host else here -| long, here, data[0..n], x.device.count);
    return 0;
}

/// Stands in for the system in tests.
pub const Fake = struct {
    pub var there: ?Setup = null;
    pub var permission: Permission = .unknown;
    pub var questions: usize = 0;
    pub var starts: usize = 0;
    pub var stops: usize = 0;
    pub var works = true;
    pub const system = System{ .look = find, .allowed = may, .ask = question, .start = begin, .stop = end };
    pub const first = Setup{ .device = 7, .rate = 44100, .count = 6, .same = false, .converters = 99 };
    fn find(x: *const Input) ?Setup {
        std.debug.assert(x.rate == 48000);
        return there;
    }
    fn may() Permission {
        return permission;
    }
    fn question() void {
        questions += 1;
    }
    fn begin(x: *Input) !void {
        std.debug.assert(!x.running);
        starts += 1;
        if (!works) return error.AudioDevice;
    }
    fn end(x: *Input) void {
        std.debug.assert(x.running);
        stops += 1;
    }
    pub fn reset() void {
        there = first;
        permission = .given;
        questions = 0;
        starts = 0;
        stops = 0;
        works = true;
    }
};
/// Up to the next look, with or without something new. Returns how often the
/// state has changed.
fn wait(x: *Input, wanted: bool, sound: bool) usize {
    var changes: usize = 0;
    for (0..pause) |_| {
        if (sound and x.running) _ = x.inlet.written.fetchAdd(128, .release);
        changes += @intFromBool(x.tick(wanted));
    }
    return changes;
}
test "large aggregate devices offer only the 256 channels the input can open" {
    Fake.reset();
    defer Fake.reset();
    Fake.there.?.count = 512;
    const x = try create(std.testing.allocator, 48000);
    defer x.destroy(std.testing.allocator);
    x.system = Fake.system;
    _ = x.tick(true);
    try std.testing.expectEqual(256, x.channels());
    try std.testing.expectEqual(256, x.device.count);
}
test "the input opens while somebody listens, and asks only once" {
    const alloc = std.testing.allocator;
    const equal = std.testing.expectEqual;
    Fake.reset();
    Fake.permission = .unknown;
    const x = try create(alloc, 48000);
    defer x.destroy(alloc);
    x.system = Fake.system;
    // What there is to choose from is known all the time, and nothing is opened.
    try equal(0, x.channels());
    try std.testing.expect(!x.tick(false) and x.state == .off);
    try equal(6, x.channels());
    for (0..5) |_| try equal(0, wait(x, false, true));
    try equal(0, Fake.questions + Fake.starts);
    // At once, not only at the next look.
    try std.testing.expect(x.tick(true) and x.state == .asking and x.text().len > 0);
    for (0..5) |_| try equal(0, wait(x, true, true));
    try equal([2]usize{ 1, 0 }, .{ Fake.questions, Fake.starts });
    Fake.permission = .given;
    try equal(1, wait(x, true, true));
    try std.testing.expect(x.state == .starting and x.inlet.converters.load(.monotonic) == 99);
    try equal(1, wait(x, true, true));
    try std.testing.expect(x.state == .open and x.text().len == 0);
    for (0..5) |_| try equal(0, wait(x, true, true));
    try equal([3]usize{ 1, 1, 0 }, .{ Fake.questions, Fake.starts, Fake.stops });
    try std.testing.expect(x.device.run == 1 and x.device.count == 6 and !x.device.same);
    try std.testing.expectApproxEqRel(Midi.second() / 44100, x.device.frame, 1e-12);
    // Nobody listens any more, and then somebody does again.
    try std.testing.expect(x.tick(false) and x.state == .off);
    try equal([3]usize{ 1, 1, 1 }, .{ Fake.questions, Fake.starts, Fake.stops });
    try std.testing.expect(x.tick(true) and x.state == .starting and x.device.run == 2);
    // Nobody misses a device that is not there.
    Fake.there = null;
    try std.testing.expect(x.tick(false) and x.state == .off);
    try equal(0, wait(x, false, false));
    try std.testing.expect(x.state == .off and x.channels() == 0);
    // The answer was no.
    Fake.reset();
    Fake.permission = .unknown;
    x.close();
    x.asked = false;
    _ = wait(x, false, false);
    try std.testing.expect(x.tick(true) and x.state == .asking);
    Fake.permission = .refused;
    try equal(1, wait(x, true, false));
    try std.testing.expect(x.state == .refused and x.text().len > 0 and Fake.starts == 0);
    Fake.permission = .impossible;
    try equal(1, wait(x, true, false));
    try std.testing.expect(x.state == .bare and x.text().len > 0 and Fake.starts == 0 and Fake.questions == 1);
}
test "the input follows the device that the user chooses, and one that fails is tried again" {
    const alloc = std.testing.allocator;
    const equal = std.testing.expectEqual;
    Fake.reset();
    const x = try create(alloc, 48000);
    defer x.destroy(alloc);
    x.system = Fake.system;
    _ = x.tick(true);
    _ = wait(x, true, true);
    try equal(State.open, x.state);
    // Anything that playback has to know of makes it another one.
    const changes = [_]Setup{
        .{ .device = 8, .rate = 44100, .count = 6, .same = false, .converters = 99 },
        .{ .device = 8, .rate = 48000, .count = 6, .same = false, .converters = 99 },
        .{ .device = 8, .rate = 48000, .count = 6, .same = true, .converters = 99 },
        .{ .device = 8, .rate = 48000, .count = 1, .same = true, .converters = 99 },
    };
    for (changes, 1..) |other, i| {
        Fake.there = other;
        try equal(1, wait(x, true, true));
        try equal(State.starting, x.state);
        try equal([2]usize{ i + 1, i }, .{ Fake.starts, Fake.stops });
        try std.testing.expect(x.device.run == i + 1 and x.device.same == other.same and x.device.count == other.count);
        try equal(1, wait(x, true, true));
        try equal(State.open, x.state);
    }
    // How long the converters take can be told without a new beginning.
    Fake.there.?.converters = 700;
    try equal(0, wait(x, true, true));
    try std.testing.expect(x.inlet.converters.load(.monotonic) == 700 and Fake.stops == changes.len);
    // Somebody pulls the plug, and puts it in again.
    Fake.there = null;
    try equal(1, wait(x, true, true));
    try std.testing.expect(x.state == .missing and !x.running and x.channels() == 0 and x.text().len > 0);
    Fake.there = Fake.first;
    try equal(1, wait(x, true, true));
    try equal(State.starting, x.state);
    // It is there, but nothing comes, not even at the beginning.
    Fake.reset();
    for (1..patience) |_| {
        try equal(0, wait(x, true, false));
        try equal(State.starting, x.state);
    }
    try equal(1, wait(x, true, false));
    try std.testing.expect(x.state == .broken and !x.running and x.text().len > 0);
    try equal([2]usize{ 0, 1 }, .{ Fake.starts, Fake.stops });
    // After a while it is tried again. It may fail right away.
    Fake.works = false;
    for (0..penance - 1) |_| try equal(0, wait(x, true, false));
    try equal(0, Fake.starts);
    try equal(0, wait(x, true, false));
    try std.testing.expect(x.state == .broken and !x.running and Fake.starts == 1 and Fake.stops == 1);
    Fake.works = true;
    for (0..penance - 1) |_| try equal(0, wait(x, true, false));
    try equal(1, wait(x, true, true));
    try equal(State.starting, x.state);
    // It has as much time as the first one.
    for (1..patience) |_| try equal(0, wait(x, true, false));
    try equal(1, wait(x, true, true));
    try equal(State.open, x.state);
    // A device that stops for a moment is left alone.
    for (0..3) |_| {
        for (1..patience) |_| try equal(0, wait(x, true, false));
        try equal(0, wait(x, true, true));
    }
    try equal(1, Fake.stops);
}
test "what the device hands over gets into the rack with its time" {
    const alloc = std.testing.allocator;
    const x = try create(alloc, 48000);
    defer x.destroy(alloc);
    // A unit without any device that the test asks for sound by itself.
    const Source = struct {
        fn play(_: *anyopaque, _: *u32, stamp: *const Audio.Stamp, _: u32, frames: u32, list: ?*Audio.Buffers) callconv(.c) i32 {
            const from: usize = @intFromFloat(stamp.sample);
            const stride = list.?.channels;
            for (0..frames * stride) |i| list.?.data.?[i] = value(from + i / stride, i % stride);
            return 0;
        }
        fn value(frame: usize, channel: usize) f32 {
            return @as(f32, @floatFromInt(frame * 16 + channel)) / 32768;
        }
    };
    for ([_]u32{ 1, 2, 3, 12 }, 1..) |count, run| {
        const unit = try Audio.make("genr");
        defer Audio.dispose(unit);
        x.setup = .{ .device = 0, .rate = 44100, .count = count, .same = false, .converters = 0 };
        x.device = .{ .run = @intCast(run), .frame = 500, .count = count };
        // Exercise both a narrowed stream and the SH-4d's 12 interleaved
        // channels, which span two eight-lane groups in the inlet.
        const width = @max(count, 3);
        const frames: u32 = if (count == 12) 512 else 300;
        try Audio.set(unit, 8, 1, 0, &Audio.Format{ .rate = 44100, .packet_bytes = 4 * width, .frame_bytes = 4 * width, .channels = width });
        try x.listen(unit, 0);
        try Audio.set(unit, 23, 1, 0, &Audio.Callback{ .run = &Source.play, .context = x });
        try std.testing.expectEqual(0, AudioUnitInitialize(unit));
        const from = x.inlet.written.load(.monotonic);
        var stamp = std.mem.zeroes(Audio.Stamp);
        var flags: u32 = 0;
        for (0..3) |k| {
            stamp.sample = @floatFromInt(k * frames);
            stamp.host = 1_000_000 * (k + 1);
            // The second one does not know when it was heard.
            stamp.flags = if (k == 1) 1 else 3;
            const before = Midi.now();
            try std.testing.expectEqual(0, hear(x, &flags, &stamp, 0, frames, null));
            const mark = x.inlet.marks.pop().?;
            try std.testing.expect(mark.here >= before and mark.here <= Midi.now());
            try std.testing.expectEqual(if (k == 1) mark.here - frames * 500 else stamp.host, mark.heard);
            try std.testing.expect(mark.first == from + frames * k and mark.frames == frames and mark.device.run == run);
        }
        for (0..3 * frames) |i| for (0..Inlet.channels) |c| {
            const want = if (c < count) Source.value(i, c) else 0;
            const have = @as([8]f32, x.inlet.ring[@intCast(from + i)][c / 8])[c % 8];
            // One channel can be all of them together. This unit takes the first.
            if (@abs(have - want) > 0.00001) {
                std.debug.print("{d} channels, frame {d}, channel {d}: {d} instead of {d}\n", .{ count, i, c, have, want });
                return error.Different;
            }
        };
        // More than there is room for is left out.
        try std.testing.expectEqual(0, hear(x, &flags, &stamp, 0, room * Inlet.channels / count + 1, null));
        try std.testing.expect(x.inlet.marks.pop() == null);
    }
}
extern fn AudioUnitInitialize(unit: Audio.Unit) i32;
test "the system calls the code that it is given, and tells about its devices" {
    const Said = struct {
        var times: usize = 0;
        fn f(b: *Block) callconv(.c) void {
            if (b.run == @as(*const anyopaque, &f)) times += 1;
        }
    };
    var block = Block.of(&Said.f);
    try std.testing.expectEqual(32, @sizeOf(Block));
    const operation = call(Obj, cocoa.objc_getClass("NSBlockOperation"), "blockOperationWithBlock:", .{@as(Obj, &block)});
    call(void, operation, "start", .{});
    try std.testing.expectEqual(1, Said.times);
    // Neither of these asks the user for anything.
    _ = allowed();
    const x = try create(std.testing.allocator, 48000);
    defer x.destroy(std.testing.allocator);
    const found = look(x) orelse return;
    try std.testing.expect(found.count > 0 and found.rate >= 1000);
    var buf: [128]u8 = undefined;
    try std.testing.expect(nameOf(found.device, &buf).len > 0);
}
