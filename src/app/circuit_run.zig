//! Main thread only, after a deliberate STOP + TEST. The child owns no
//! interface and receives only electrical data. Never resume the transport.
const std = @import("std");
const Lab = @import("analog").Lab;
const Session = @import("session.zig");
const Interface = @import("interface.zig");
const Recorder = @import("recorder.zig");

fn ready(s: *const Session, desk: *const Interface) !void {
    const e = &s.engine;
    // Session.recording only looks at the selected grid track. A pending
    // take, a punch or the last block of a live bounce also needs its clock.
    if (s.capture or s.trail.on() or s.chronicle.on() or s.hands.writing() or
        s.recorder.reels.items.len != 0 or s.time.punch or s.bouncing or
        e.writing.load(.acquire) or e.punch.load(.acquire) != 0 or
        e.outlet.load(.acquire) != null) return error.Recording;
    for (0..s.strips.items.len) |i| if (Recorder.running(s, i) != null) return error.Recording;

    // Closing an interface also releases its dedicated silent sockets.
    // Never turn a verified, probing or reserved DC line into an audio route.
    const c = &desk.cv;
    if (c.receiving or c.rx_run != 0 or c.confirmed or c.armed != 0 or
        c.probe != null or c.tuning != null or desk.audio.cv.reserved.load(.acquire) != 0)
        return error.CircuitCVActive;
    if (desk.input) |mic| if (mic.inlet.cv_run.load(.acquire) != 0) return error.CircuitCVActive;
    if (e.host != null or e.follow.load(.acquire)) return error.ExternalTransport;
    if (desk.audio.engine) |engine| if (engine != e) return error.AudioDevice;
    if (desk.audio.unit != null and desk.now == null) return error.AudioDevice;
    if (!std.fs.path.isAbsolute(desk.exe)) return error.CircuitWorker;
}

fn decode(alloc: std.mem.Allocator, json: []const u8) !Lab.Report {
    const parsed = std.json.parseFromSlice(Lab.Report, alloc, json, .{}) catch return error.CircuitReport;
    defer parsed.deinit();
    const r = parsed.value;
    for ([_]f64{ r.peak_v, r.rms_v, r.dc_v, r.gain_db, r.phase_deg, r.residual_pct, r.residual_a, r.wdf_error_v orelse 0 }) |x| {
        if (!std.math.isFinite(x)) return error.CircuitReport;
    }
    for (r.trace) |x| if (!std.math.isFinite(x)) return error.CircuitReport;
    return r;
}

fn measure(s: *Session, desk: *Interface, io: std.Io, job: Lab.Job) !Lab.Report {
    const alloc = s.engine.alloc;
    if (job.parts.len > @import("analog").network.max_parts) return error.TooManyParts;
    const json = try std.json.Stringify.valueAlloc(alloc, job, .{});
    defer alloc.free(json);
    if (json.len > 16384) return error.RequestTooLarge;
    // One absolute deadline for both pipes, including repeated short writes.
    const child = try std.process.run(alloc, io, .{
        .argv = &.{ desk.exe, "circuit-lab", "measure", json },
        .stdout_limit = .limited(16384),
        .stderr_limit = .limited(8192),
        .timeout = .{ .deadline = .fromNow(io, .{ .clock = .awake, .raw = .fromMilliseconds(1500) }) },
    });
    defer alloc.free(child.stdout);
    defer alloc.free(child.stderr);
    if (!child.term.success()) return error.CircuitWorker;
    return decode(alloc, child.stdout);
}

pub fn run(s: *Session, desk: *Interface, io: std.Io, job: Lab.Job) !Lab.Report {
    return stopped(s, desk, io, job, measure);
}

fn stopped(s: *Session, desk: *Interface, io: std.Io, job: Lab.Job, comptime worker: anytype) !Lab.Report {
    try ready(s, desk);
    const output = desk.now != null;
    const input = if (desk.input) |mic| mic.running else false;
    const e = &s.engine;
    // Local stop. perform(false) would also request a stop from SynQ peers.
    e.playing.store(false, .release);
    e.cancelSceneTempo();
    e.releaseSection();
    e.click.count.store(0, .release);
    e.preview.give(null);
    // Both operations wait for their hardware callbacks. Closing the
    // playback unit alone leaves the independently clocked input running.
    if (output) desk.close();
    if (input) desk.input.?.detach();

    // A final callback may have received a remote play request. Discard
    // stale shared launches before the restored interface sees its first block.
    e.playing.store(false, .release);
    e.synq.intent.store(0, .release);
    e.synq.clear();
    const result = if (desk.audio.unit != null or (desk.input != null and desk.input.?.running))
        error.AudioDevice
    else
        worker(s, desk, io, job);

    // Hold any child error until both endpoints have had a chance to restart.
    // Normal interface discovery handles hot-plugging during the test.
    if (output) _ = desk.look();
    if (input) _ = desk.input.?.tick(true);
    if ((output and desk.now == null) or (input and !desk.input.?.running)) return error.AudioDevice;
    return result;
}

const T = std.testing;
const Input = @import("input.zig");
const Audio = @import("audio.zig");

const Fake = struct {
    const job = Lab.Job{ .fixture = .diodes };
    fn deskFor(s: *Session) !Interface {
        Interface.Fake.reset();
        Input.Fake.reset();
        const audio = try Audio.create(T.allocator, 48000);
        errdefer audio.destroy(T.allocator);
        const input = try Input.create(T.allocator, 48000);
        input.system = Input.Fake.system;
        audio.feed(&s.engine, null);
        s.engine.inlet = &input.inlet;
        var desk = Interface{ .audio = audio, .input = input, .system = Interface.Fake.system, .exe = "/test/Symbiosis" };
        desk.wish.uid[1] = Interface.Fake.there[2].uid;
        _ = desk.look();
        _ = input.tick(true);
        return desk;
    }
    fn release(desk: *Interface) void {
        desk.close();
        desk.input.?.destroy(T.allocator);
        desk.audio.destroy(T.allocator);
    }
    fn inspect(s: *Session, desk: *Interface, _: std.Io, request: Lab.Job) !Lab.Report {
        try T.expect(request.fixture == .diodes);
        try T.expect(!s.engine.playing.load(.acquire));
        try T.expect(desk.now == null and Interface.Fake.running == null);
        try T.expect(!desk.input.?.running);
        try T.expect(Interface.Fake.stops == 1 and Input.Fake.stops == 1);
        return .{ .peak_v = 0.45 };
    }
    fn fail(s: *Session, desk: *Interface, io: std.Io, request: Lab.Job) !Lab.Report {
        _ = try inspect(s, desk, io, request);
        return error.Timeout;
    }
    fn unplug(s: *Session, desk: *Interface, io: std.Io, request: Lab.Job) !Lab.Report {
        const report = try inspect(s, desk, io, request);
        Interface.Fake.works = false;
        return report;
    }
};

test "Circuit stop waits for both callbacks and restores the previous routes even on timeout" {
    const s = try Session.blank(T.allocator, 48000);
    defer s.destroy();
    inline for (.{ Fake.inspect, Fake.fail }) |worker| {
        var desk = try Fake.deskFor(s);
        defer Fake.release(&desk);
        s.engine.playing.store(true, .release);
        const report = stopped(s, &desk, T.io, Fake.job, worker);
        if (worker == Fake.fail) {
            try T.expectError(error.Timeout, report);
        } else {
            try T.expectEqual(@as(f64, 0.45), (try report).peak_v);
        }
        try T.expect(!s.engine.playing.load(.acquire));
        try T.expect(Interface.Fake.running == 3 and desk.input.?.running);
        try T.expect(Interface.Fake.starts == 2 and Input.Fake.starts == 2);
    }
}

test "Circuit stop rejects CV and pending takes before touching playback or recording" {
    const s = try Session.create(T.allocator, 48000);
    defer s.destroy();
    var desk = try Fake.deskFor(s);
    defer Fake.release(&desk);
    s.engine.playing.store(true, .release);
    for ([_]Interface.Cv{
        .{ .armed = 1 },  .{ .confirmed = true },                        .{ .receiving = true },
        .{ .tuning = 0 }, .{ .probe = .{ .bus = 1, .positive = true } },
    }) |state| {
        desk.cv = state;
        try T.expectError(error.CircuitCVActive, stopped(s, &desk, T.io, Fake.job, Fake.inspect));
    }
    desk.cv = .{};
    desk.audio.cv.reserved.store(4, .release);
    try T.expectError(error.CircuitCVActive, stopped(s, &desk, T.io, Fake.job, Fake.inspect));
    desk.audio.cv.reserved.store(0, .release);
    desk.input.?.inlet.cv_run.store(1, .release);
    try T.expectError(error.CircuitCVActive, stopped(s, &desk, T.io, Fake.job, Fake.inspect));
    desk.input.?.inlet.cv_run.store(0, .release);
    s.time.punch = true;
    try T.expectError(error.Recording, stopped(s, &desk, T.io, Fake.job, Fake.inspect));
    s.time.punch = false;
    s.trail.state = .ends;
    try T.expectError(error.Recording, stopped(s, &desk, T.io, Fake.job, Fake.inspect));
    s.trail.state = .off;
    const other = try s.addTrack(.audio);
    try Recorder.setSource(s, other, .master);
    try Recorder.start(s, .{ .strip = other, .scene = 0 });
    s.open = .{ .strip = 0, .scene = 0 };
    try T.expect(!s.recording());
    try T.expectError(error.Recording, stopped(s, &desk, T.io, Fake.job, Fake.inspect));
    try T.expect(s.engine.playing.load(.acquire));
    try T.expect(Interface.Fake.stops == 0 and Input.Fake.stops == 0);
}

test "Circuit stop refuses PATH lookup and attempts input restoration even if playback fails" {
    const s = try Session.blank(T.allocator, 48000);
    defer s.destroy();
    var desk = try Fake.deskFor(s);
    defer Fake.release(&desk);
    desk.exe = "Symbiosis";
    try T.expectError(error.CircuitWorker, run(s, &desk, T.io, Fake.job));
    try T.expect(Interface.Fake.stops == 0 and Input.Fake.stops == 0);
    desk.exe = "/test/Symbiosis";
    try T.expectError(error.AudioDevice, stopped(s, &desk, T.io, Fake.job, Fake.unplug));
    try T.expect(desk.state == .broken and desk.input.?.running);
}
