//! Symbiosis player. The rack runs in the device callback. Hardware, display
//! and file operations stay on the control thread.
const linux = @import("builtin").os.tag == .linux;
const Ports = @import("performance/ports.zig");
const std = @import("std");
const Wide = @import("wide").Value;
const builtin = @import("builtin");
const drivers = @import("drivers");
const Greeting = @import("app/greeting.zig");
const Project = @import("app/project.zig");
const Session = @import("app/session.zig");
const Narrate = @import("app/narrate.zig");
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
    recorder: ?*drivers.Record = null,
    input_peak: std.atomic.Value(u32) = .init(0),
    display_out: std.atomic.Value(u32) = .init(0),
    display_in: std.atomic.Value(u32) = .init(0),
    /// Thousandths: the loudest so far, and the longest share of its time a call has used.
    peak: std.atomic.Value(u32) = .init(0),
    load: std.atomic.Value(u32) = .init(0),
    /// Nanoseconds that all calls have used, and frames they have made.
    spent: Wide(u64) = .init(0),
    made: Wide(u64) = .init(0),
    rate: f64,
    io: std.Io,

    /// Thousandths of the time that these frames last.
    fn share(b: *const Bridge, nanoseconds: u64, frames: u64) u32 {
        if (frames == 0) return 0;
        return @intFromFloat(@min(1e6, @as(f64, @floatFromInt(nanoseconds)) * b.rate / @as(f64, @floatFromInt(frames)) / 1e6));
    }
    fn fill(context: *anyopaque, to: []f32, channels: u32, late: u32) void {
        duplex(context, to, channels, late, &.{}, 0);
    }

    fn duplex(context: *anyopaque, to: []f32, channels: u32, late: u32, input: []const f32, input_channels: u32) void {
        if (to.len == 0) return;
        if (channels == 0 or to.len % channels != 0) {
            @memset(to, 0);
            return;
        }
        const b: *Bridge = @ptrCast(@alignCast(context));
        const began = std.Io.Clock.awake.now(b.io).nanoseconds;
        const frames = to.len / channels;
        const inputs = if (input.len == frames * input_channels) input_channels else 0;
        if (inputs != 0) {
            if (b.recorder) |r| r.submit(input);
            var high: f32 = 0;
            for (input) |x| high = @max(high, @abs(x));
            const level: u32 = @intFromFloat(@min(1e6, high * 1000));
            _ = b.input_peak.fetchMax(level, .monotonic);
            _ = b.display_in.fetchMax(level, .monotonic);
        }
        var done: usize = 0;
        while (done < frames) {
            const part = b.scratch[0..@min(b.scratch.len, frames - done)];
            if (linux) {
                const ns = 1e9 / b.rate;
                const now: u64 = @intCast(@max(0, began));
                b.engine.time = .{ .now = now, .heard = now +| @as(u64, @intFromFloat(@as(f64, @floatFromInt(done + late)) * ns)), .frame = ns };
            }
            b.engine.renderDuplex(part, input[done * inputs ..][0 .. part.len * inputs], inputs);
            const out = to[done * channels ..][0 .. part.len * channels];
            const peak = Audio.spread(&b.sides, part, 0, channels, out);
            if (std.math.isFinite(peak)) {
                const level: u32 = @intFromFloat(@min(1e6, peak * 1000));
                _ = b.peak.fetchMax(level, .monotonic);
                _ = b.display_out.fetchMax(level, .monotonic);
            }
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

var quitting: std.atomic.Value(bool) = .init(false);

fn quit(_: std.posix.SIG) callconv(.c) void {
    quitting.store(true, .release);
}

pub fn main(init: std.process.Init) !void {
    const alloc = std.heap.smp_allocator;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const o = Options.read(args[@min(1, args.len)..]) catch |err| {
        std.debug.print("{s}\n\n{s}", .{ @errorName(err), Options.help });
        std.process.exit(2);
    };
    if (o.task == .help) return std.debug.print("{s}", .{Options.help});
    if (drivers.systems.len == 0) return std.debug.print("On this system the sound is part of the app. This player is for Windows and Linux.\n", .{});
    if (!linux and (o.task == .midi or o.task == .inputs or o.wish.capture != null or Ports.enabled(o))) {
        std.debug.print("Inputs, MIDI and panels are for Linux so far.\n", .{});
        std.process.exit(2);
    }
    if (linux and o.task == .midi) return drivers.Seq.list();
    if (o.task == .devices or o.task == .inputs) {
        var room: [64]drivers.Device = undefined;
        const all = room[0..if (linux and o.task == .inputs) drivers.listInputs(&room) else drivers.list(&room)];
        if (all.len == 0) std.debug.print("No matching audio devices found.\n", .{});
        for (all) |*d| {
            std.debug.print("{s} {t}  {s}\n    {s}", .{ if (d.usual) "*" else " ", d.system, d.id.text(), d.name.text() });
            if (d.channels > 0) std.debug.print(", {d} channels", .{d.channels});
            if (d.rate > 0) std.debug.print(", {d} Hz", .{d.rate});
            std.debug.print("\n", .{});
        }
        return;
    }
    if (linux) {
        const action = std.posix.Sigaction{ .handler = .{ .handler = quit }, .mask = std.mem.zeroes(std.posix.sigset_t), .flags = 0 };
        std.posix.sigaction(.INT, &action, null);
        std.posix.sigaction(.TERM, &action, null);
    }
    const whole = play(init, alloc, o) catch |err| {
        std.debug.print("The player has stopped: {s}\n", .{@errorName(err)});
        std.process.exit(Options.status(err));
    };
    if (!whole) std.process.exit(1);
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
    var ports: ?Ports = null;
    defer if (ports) |*p| p.close();
    var recording: ?*drivers.Record = null;
    defer if (recording) |r| r.close();
    var stopped = false;
    defer if (!stopped) stream.stop();
    const got = stream.got();
    const s = (if (o.song) |path| Project.load(init.io, alloc, @floatFromInt(got.rate), path) else Greeting.demo(alloc, @floatFromInt(got.rate))) catch |err| {
        std.debug.print("The song could not be opened: {s}\n", .{@errorName(err)});
        // A song that cannot be read now cannot be read in ten seconds either.
        return if (err == error.OutOfMemory) false else error.SongUnreadable;
    };
    // It has no frame loop that would make the speech later.
    Narrate.now(s);
    owner = s;
    b.* = .{ .engine = &s.engine, .silent = o.silent, .rate = @floatFromInt(got.rate), .io = init.io };
    b.sides.count = (got.channels + 1) / 2;
    s.engine.sides = &b.sides;
    std.debug.print("{s} through {t}: {d} Hz, {d} channels, {t}, {d} frames at once and {d} in the device ({d:.1} ms)\n", .{ o.song orelse "The song that greets you", system, got.rate, got.channels, got.kind, got.frames, got.held, @as(f64, @floatFromInt(got.held)) * 1000 / @as(f64, @floatFromInt(got.rate)) });
    try absent(init.arena.allocator(), s);
    if (linux) {
        s.inputs = got.input_channels;
        if (o.monitor) {
            const before = s.open.strip;
            const i = try s.addTrack(.audio);
            try @import("app/recorder.zig").setSource(s, i, .{ .input = if (s.inputs == 1) 1 else 0 });
            s.strips.items[i].module.set(0, @backingInt(@import("rack/tape.zig").Monitor.on));
            s.pick(before);
        }
        if (Ports.enabled(o)) {
            ports = .{ .alloc = alloc, .options = o, .live = .{ .session = s, .control_channel = o.control_channel } };
            try ports.?.connect();
        }
        if (o.record_input) |path| {
            recording = drivers.Record.open(init.io, alloc, path, got.rate, got.input_channels) catch |err| {
                std.debug.print("No file for the recording at {s}\n", .{path});
                return err;
            };
            b.recorder = recording;
            std.debug.print("Recording {d} input channels to {s}\n", .{ got.input_channels, recording.?.path });
        }
    }
    if (o.paused) s.arm() else s.toggle();
    try stream.start(.{ .context = b, .fill = &Bridge.fill, .duplex = &Bridge.duplex });
    // Capture the result so a cancelled sleep, device loss or disk error still
    // joins the producer before the last drain and WAV header update.
    const result = run(b, stream.state(), if (ports) |*p| p else null, o, s);
    stream.stop();
    stopped = true;
    // A take that is not whole is a failure of this run, but nothing that a new
    // start could not follow.
    var whole = true;
    if (recording) |r| r.finish() catch |err| {
        whole = false;
        std.debug.print("The recording is not complete: {s}. {s} has what was written before.\n", .{ @errorName(err), r.path });
    };
    const complete = (try result) and whole;
    if (linux and complete) if (o.save_copy) |path| {
        const text = try Project.write(alloc, s);
        defer alloc.free(text);
        try writeCopy(init.io, path, text);
        std.debug.print("Saved handheld session to {s}\n", .{path});
    };
    return complete;
}

/// Save only after the stream stops. Exclusive creation protects the source
/// project even if the requested path is an alias or the launcher starts twice.
fn writeCopy(io: std.Io, path: []const u8, bytes: []const u8) !void {
    const cwd = std.Io.Dir.cwd();
    const file = try cwd.createFile(io, path, .{ .exclusive = true });
    errdefer cwd.deleteFile(io, path) catch {};
    defer file.close(io);
    try file.writeStreamingAll(io, bytes);
    try file.sync(io);
}

fn run(b: *Bridge, state: *const drivers.State, ports: ?*Ports, o: Options, s: *Session) !bool {
    const started = std.Io.Clock.awake.now(b.io).nanoseconds;
    var next_check = started;
    var passed: u32 = 0;
    var taking = b.recorder != null;
    while (!quitting.load(.acquire) and !state.lost.load(.acquire)) {
        const now = std.Io.Clock.awake.now(b.io).nanoseconds;
        // Clips of the grid that say what comes after them.
        _ = s.follow();
        if (now >= next_check) {
            next_check = now + 250 * std.time.ns_per_ms;
            const full = s.headroom.full;
            const frames: f64 = @floatFromInt(b.made.load(.monotonic));
            _ = s.headroom.sample(@intCast(@max(0, now)), .{
                .spent_ns = b.spent.load(.monotonic),
                .budget_ns = @intFromFloat(frames * 1e9 / b.rate),
            }, null);
            if (full != s.headroom.full) {
                if (s.headroom.full) {
                    std.debug.print("High load. New tracks paused at 95%. For more headroom try a larger --frames setting.\n", .{});
                } else std.debug.print("New tracks available again.\n", .{});
            }
        }
        const seconds: u32 = @intCast(@divTrunc(@max(0, now - started), std.time.ns_per_s));
        if (seconds != passed) {
            passed = seconds;
            if (passed == 1 and !state.first.load(.acquire)) std.debug.print("The system does not let the sound go ahead of everything else. If it drops out, choose more --frames.\n", .{});
            if (o.seconds == null and passed % 30 == 0) b.report(state, passed);
        }
        if (o.seconds) |limit| if (passed >= limit) break;
        if (linux) {
            // A take that fails, as on a full disk, is no reason to end the song
            // in the middle of a set. It stops and keeps what it has.
            if (taking) b.recorder.?.drain() catch |err| {
                taking = false;
                b.recorder.?.halt();
                std.debug.print("The recording has stopped: {s}. The song plays on.\n", .{@errorName(err)});
            };
            if (ports) |p| {
                p.poll(@intCast(@max(0, now)), &b.display_out, &b.display_in, state.drops.load(.acquire) +| state.input_gaps.load(.acquire));
                if (p.display_failed) return error.HandheldDisplay;
                if (p.gamepad.quit) break;
            }
        }
        try b.io.sleep(.fromMilliseconds(if (ports != null) 1 else if (taking) 10 else 50), .awake);
    }
    const lost = state.lost.load(.acquire);
    b.report(state, passed);
    if (o.wish.capture != null) std.debug.print("Input peak {d:.3}, {d} overruns, {d} blocks with input gaps\n", .{ @as(f64, @floatFromInt(b.input_peak.load(.monotonic))) / 1000, state.input_drops.load(.acquire), state.input_gaps.load(.acquire) });
    if (ports) |p| std.debug.print("MIDI received {d}, sent {d}, dropped commands {d}, MIDI queue rejects {d}\n", .{ p.live.received, p.live.sent, p.live.queue.dropped, b.engine.midiDrops() });
    if (lost) std.debug.print("The device is gone.\n", .{});
    return !lost;
}
/// What the song asks for and this computer does not have. Its tracks stay silent, or play
/// without the plug-in.
fn absent(a: std.mem.Allocator, s: *const Session) !void {
    for (try @import("app/lost.zig").missing(a, s)) |path| {
        // A file that is there and silent says why.
        const kind = @import("app/reader.zig").look(a, std.Io.Threaded.global_single_threaded.io(), path);
        if (kind) |k| std.debug.print("Silent: {s} ({s}{s})\n", .{ path, k.word(), if (k == .protected) "" else ", which this player cannot read" }) else std.debug.print("Not found: {s}\n", .{path});
    }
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
        if (o.wish.capture) |name| {
            if (o.system == null and system == .jack and !std.mem.eql(u8, name, "default") and !std.mem.eql(u8, name, "manual")) continue;
        }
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
    std.process.exit(Options.status(err));
}
