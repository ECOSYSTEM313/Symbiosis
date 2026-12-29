//! Plays a song without a window, on Windows and on Linux. It is the whole rack with all
//! of its devices, and shows that the sound of a computer works before there is an
//! interface for it.
const std = @import("std");
const builtin = @import("builtin");
const drivers = @import("drivers");
const Greeting = @import("app/greeting.zig");
const Project = @import("app/project.zig");
const Session = @import("app/session.zig");
const Audio = @import("app/audio.zig");
const sig = @import("rack/signal.zig");

comptime {
    if (builtin.os.tag != .macos) _ = @import("elsewhere.zig");
}
const Options = drivers.Options;
/// Between the rack and the device.
const Bridge = struct {
    engine: *@import("rack/engine.zig"),
    sides: sig.Sides = .{},
    scratch: [sig.Sides.room]sig.Pair = undefined,
    silent: bool,
    /// Thousandths: the loudest so far, and the longest share of its time a call has used.
    peak: std.atomic.Value(u32) = .init(0),
    load: std.atomic.Value(u32) = .init(0),
    /// Nanoseconds that all calls have used, and frames they have made.
    spent: std.atomic.Value(u64) = .init(0),
    made: std.atomic.Value(u64) = .init(0),
    rate: f64,
    io: std.Io,

    /// Thousandths of the time that these frames last.
    fn share(b: *const Bridge, nanoseconds: u64, frames: u64) u32 {
        if (frames == 0) return 0;
        return @intFromFloat(@min(1e6, @as(f64, @floatFromInt(nanoseconds)) * b.rate / @as(f64, @floatFromInt(frames)) / 1e6));
    }
    fn fill(context: *anyopaque, to: []f32, channels: u32, _: u32) void {
        if (to.len == 0) return;
        if (channels == 0 or to.len % channels != 0) {
            @memset(to, 0);
            return;
        }
        const b: *Bridge = @ptrCast(@alignCast(context));
        const began = std.Io.Clock.awake.now(b.io).nanoseconds;
        const frames = to.len / channels;
        var done: usize = 0;
        while (done < frames) {
            const part = b.scratch[0..@min(b.scratch.len, frames - done)];
            b.engine.render(part);
            const out = to[done * channels ..][0 .. part.len * channels];
            const peak = Audio.spread(&b.sides, part, 0, channels, out);
            if (std.math.isFinite(peak)) _ = b.peak.fetchMax(@intFromFloat(@min(1e6, peak * 1000)), .monotonic);
            done += part.len;
        }
        for (to) |*x| x.* = if (b.silent or !std.math.isFinite(x.*)) 0 else std.math.clamp(x.*, -1, 1);
        const spent: u64 = @intCast(@max(0, std.Io.Clock.awake.now(b.io).nanoseconds - began));
        _ = b.load.fetchMax(b.share(spent, frames), .monotonic);
        _ = b.spent.fetchAdd(spent, .monotonic);
        _ = b.made.fetchAdd(frames, .monotonic);
    }

    /// Main thread. A headless appliance may never reach the final report.
    fn report(b: *const Bridge, state: *const drivers.State, passed: u32) void {
        const calls = state.calls.load(.acquire);
        const drops = state.drops.load(.acquire);
        const mean = b.share(b.spent.load(.monotonic), b.made.load(.monotonic));
        std.debug.print("{d} s, {d} calls, {d} dropouts, peak {d:.3}, the calls used {d:.1}% of their time and the longest one {d:.1}%\n", .{ passed, calls, drops, @as(f64, @floatFromInt(b.peak.load(.monotonic))) / 1000, @as(f64, @floatFromInt(mean)) / 10, @as(f64, @floatFromInt(b.load.load(.monotonic))) / 10 });
    }
};

pub fn main(init: std.process.Init) !void {
    const alloc = std.heap.smp_allocator;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const o = Options.read(args[@min(1, args.len)..]) catch |err| {
        std.debug.print("{s}\n\n{s}", .{ @errorName(err), Options.help });
        std.process.exit(2);
    };
    if (o.task == .help) return std.debug.print("{s}", .{Options.help});
    if (drivers.systems.len == 0) return std.debug.print("On this system the sound is part of the app. This player is for Windows and Linux.\n", .{});
    if (o.task == .devices) {
        var room: [64]drivers.Device = undefined;
        const all = room[0..drivers.list(&room)];
        if (all.len == 0) std.debug.print("There is nothing that can play.\n", .{});
        for (all) |*d| {
            std.debug.print("{s} {t}  {s}\n    {s}", .{ if (d.usual) "*" else " ", d.system, d.id.text(), d.name.text() });
            if (d.channels > 0) std.debug.print(", {d} channels", .{d.channels});
            if (d.rate > 0) std.debug.print(", {d} Hz", .{d.rate});
            std.debug.print("\n", .{});
        }
        return;
    }
    if (!try play(init, alloc, o)) std.process.exit(1);
}

fn play(init: std.process.Init, alloc: std.mem.Allocator, o: Options) !bool {
    // Stop and join the device before releasing anything reachable from fill,
    // including when project loading or a cancellable sleep fails.
    const b = try alloc.create(Bridge);
    defer alloc.destroy(b);
    var owner: ?*Session = null;
    defer if (owner) |s| {
        s.engine.sides = null;
        s.destroy();
    };
    const system, const stream = try open(alloc, &o);
    defer stream.stop();
    const got = stream.got();
    const s = (if (o.song) |path| Project.load(init.io, alloc, @floatFromInt(got.rate), path) else Greeting.demo(alloc, @floatFromInt(got.rate))) catch |err| {
        std.debug.print("The song could not be opened: {s}\n", .{@errorName(err)});
        return false;
    };
    owner = s;
    b.* = .{ .engine = &s.engine, .silent = o.silent, .rate = @floatFromInt(got.rate), .io = init.io };
    b.sides.count = (got.channels + 1) / 2;
    s.engine.sides = &b.sides;
    std.debug.print("{s} through {t}: {d} Hz, {d} channels, {t}, {d} frames at once and {d} in the device ({d:.1} ms)\n", .{ o.song orelse "The song that greets you", system, got.rate, got.channels, got.kind, got.frames, got.held, @as(f64, @floatFromInt(got.held)) * 1000 / @as(f64, @floatFromInt(got.rate)) });
    try absent(init.arena.allocator(), s);
    s.toggle();
    try stream.start(.{ .context = b, .fill = &Bridge.fill });
    const state = stream.state();
    var passed: u32 = 0;
    while (!state.lost.load(.acquire) and (o.seconds == null or passed < o.seconds.?)) {
        try init.io.sleep(.fromSeconds(1), .awake);
        passed +|= 1;
        if (passed == 1 and !state.first.load(.acquire)) std.debug.print("The system does not let the sound go ahead of everything else. If it drops out, choose more --frames.\n", .{});
        if (o.seconds == null and passed % 30 == 0) b.report(state, passed);
    }
    const lost = state.lost.load(.acquire);
    b.report(state, passed);
    if (lost) std.debug.print("The device is gone.\n", .{});
    return !lost;
}
/// What the song asks for and this computer does not have. Its tracks stay silent, or play
/// without the plug-in.
fn absent(a: std.mem.Allocator, s: *const Session) !void {
    for (try @import("app/lost.zig").missing(a, s)) |path| std.debug.print("Not found: {s}\n", .{path});
    for (s.patch.modules.items) |m| if (m.state == .plugin and m.state.plugin.core == null) {
        if (m.state.plugin.entry) |*e| std.debug.print("Plug-in not on this computer: {s}\n", .{e.name.text()});
    };
}
fn open(alloc: std.mem.Allocator, o: *const Options) !struct { drivers.System, drivers.Stream } {
    var err: drivers.Error = error.NoDriver;
    for (drivers.systems) |system| {
        if (o.system) |only| if (only != system) continue;
        // An id belongs to one system. The others do not know it.
        if (o.wish.id.len > 0 and o.system == null and system == .jack and !std.mem.eql(u8, o.wish.id, "jack")) continue;
        return .{ system, drivers.Stream.open(alloc, system, o.wish) catch |e| {
            err = e;
            continue;
        } };
    }
    std.debug.print("{s}\n", .{switch (err) {
        error.NoDriver => "This computer has no sound system that Symbiosis knows.",
        error.NoDevice => if (o.system == .jack) "No JACK is running that this could play into." else "That device is not there. \"devices\" lists those that are.",
        error.DeviceBusy => "Another program has the device.",
        error.NotAllowed => "The system does not allow it. Without --alone, or as another user, it may.",
        error.FormatNotSupported => "The device takes none of the formats, rates or sizes. Try another --rate.",
        error.DeviceFailed => "The device did not start.",
        error.OutOfMemory => "There is not enough memory.",
    }});
    std.process.exit(1);
}
