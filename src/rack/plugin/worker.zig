//! Optional, synchronous plug-in process for the offline copy of a song.
//! Both endpoints run the same executable. Only pointer-free data crosses
//! the private socket. Live audio must never call the blocking transport.
const std = @import("std");
const c = std.c;
const os = @import("builtin").os.tag;
const Plugin = @import("../plugin.zig");
const Module = @import("../module.zig");
const sig = @import("../signal.zig");
const common = @import("common.zig");
const Alloc = std.mem.Allocator;
const Worker = @This();
const Atomic = @import("wide").Value;

pub const Setup = struct { io: std.Io, exe: []const u8 };
pub var setup: ?Setup = null;
/// Windows has no such sockets. There, every plug-in still runs inside of the program.
/// Tablets let no app start another program, and Android has no shared memory by name.
pub const possible = os != .windows and os != .ios and !@import("builtin").abi.isAndroid();
pub const Link = struct {
    fd: c.fd_t,

    /// Whoever writes to somebody who is gone gets an error, and not the end.
    pub fn calm(l: Link) !void {
        if (os == .macos) try l.option(c.SO.NOSIGPIPE, &@as(c_int, 1));
    }

    pub fn option(l: Link, key: u32, v: anytype) !void {
        if (c.setsockopt(l.fd, c.SOL.SOCKET, key, v, @sizeOf(@TypeOf(v.*))) != 0) return error.PluginWorker;
    }
    pub fn send(l: Link, data: []const u8) !void {
        var remaining = data;
        while (remaining.len > 0) {
            // Linux wants to be asked every time not to end us when nobody listens any more.
            const n = if (os == .linux) c.send(l.fd, remaining.ptr, remaining.len, c.MSG.NOSIGNAL) else c.write(l.fd, remaining.ptr, remaining.len);
            if (n < 0 and c.errno(n) == .INTR) continue;
            if (n <= 0) return error.PluginWorker;
            remaining = remaining[@intCast(n)..];
        }
    }
    pub fn receive(l: Link, data: []u8) !void {
        var remaining = data;
        while (remaining.len > 0) {
            const n = c.read(l.fd, remaining.ptr, remaining.len);
            if (n < 0 and c.errno(n) == .INTR) continue;
            if (n <= 0) return error.PluginWorker;
            remaining = remaining[@intCast(n)..];
        }
    }
    pub fn put(l: Link, item: anytype) !void {
        try l.send(std.mem.asBytes(item));
    }
    pub fn get(l: Link, item: anytype) !void {
        try l.receive(std.mem.asBytes(item));
    }
};

const Hello = struct { sort: Plugin.Entry.Sort, rate: f32, face: Plugin.Face, bytes: usize };
const Ready = struct { latency: u32, hears: bool };
const Command = enum(u8) { quit, snapshot, render };
const Block = struct {
    frames: usize,
    from: usize,
    to: usize,
    musical: common.Musical,
    tempo: f64,
    place: f64,
    seconds: f64,
    playing: bool,
    jump: bool,
    rewired: bool,
    loop: bool,
    off: bool,
    jacks: Plugin.Jacks,
    knobs: [Plugin.params.len]i32,
    rides: [Plugin.params.len]f32,
    connected: std.StaticBitSet(Plugin.ins.len),
    lists: usize,
};
const Channels = [Plugin.ins.len][sig.block]sig.Pair;
const Response = struct {
    latency: u32,
    notes: sig.Notes,
    main: [sig.block]sig.Pair,
    extra: [common.more_outs][sig.block]sig.Pair,
    cv: [Plugin.taps][sig.block]f32,
};

io: std.Io,
child: std.process.Child,
link: Link,
late: Atomic(u32),
hears: bool,
ins: Atomic(u64) = .init(0),
outs: Atomic(u32) = .init(0),
failed: Atomic(bool) = .init(false),
input: Channels = @splat(@splat(sig.both(0))),
reply: Response = undefined,

pub fn open(alloc: Alloc, config: Setup, e: *const Plugin.Entry, rate: f32, face: *const Plugin.Face, state: []const u8) !*Worker {
    const id = try e.id.text(alloc);
    defer alloc.free(id);
    const connection = try spawn(config, &.{ config.exe, "export-worker", @tagName(e.id), id, e.path });
    const link = connection.link;
    errdefer _ = c.close(link.fd);
    var child = connection.child;
    errdefer terminate(&child, config.io);
    try link.put(&Hello{ .sort = e.sort, .rate = rate, .face = face.*, .bytes = state.len });
    try link.send(state);
    var ready: Ready = undefined;
    try link.get(&ready);
    const w = try alloc.create(Worker);
    w.* = .{ .child = child, .io = config.io, .link = link, .late = .init(ready.latency), .hears = ready.hears };
    return w;
}
pub const Connection = struct { link: Link, child: std.process.Child };
pub fn spawn(config: Setup, argv: []const []const u8) !Connection {
    if (!possible) return error.PluginWorker;
    var pair: [2]c.fd_t = undefined;
    if (c.socketpair(c.AF.UNIX, c.SOCK.STREAM, 0, &pair) != 0) return error.PluginWorker;
    errdefer _ = c.close(pair[0]);
    defer if (pair[1] >= 0) {
        _ = c.close(pair[1]);
    };
    const link = Link{ .fd = pair[0] };
    try link.calm();
    const timeout = c.timeval{ .sec = 10, .usec = 0 };
    try link.option(c.SO.RCVTIMEO, &timeout);
    try link.option(c.SO.SNDTIMEO, &timeout);
    const child = try std.process.spawn(config.io, .{
        .argv = argv,
        .stdin = .{ .file = .{ .handle = pair[1], .flags = .{ .nonblocking = false } } },
        .stdout = .ignore,
    });
    _ = c.close(pair[1]);
    pair[1] = -1;
    return .{ .link = link, .child = child };
}
/// A hung plug-in may ignore TERM. Only signal a still-owned, unreaped child.
pub fn terminate(child: *std.process.Child, io: std.Io) void {
    if (child.id) |pid| {
        if (!possible) return child.kill(io);
        _ = c.kill(pid, .KILL);
        _ = child.wait(io) catch child.kill(io);
    }
}
pub fn close(w: *Worker, alloc: Alloc) void {
    if (!w.failed.load(.acquire)) {
        w.link.put(&Command.quit) catch {};
        var done: u8 = 0;
        w.link.get(&done) catch {};
    }
    _ = c.close(w.link.fd);
    terminate(&w.child, w.io);
    alloc.destroy(w);
}
pub fn listen(w: *Worker, j: *const Plugin.Jacks) void {
    w.ins.store(j.in.mask, .release);
    w.outs.store(j.out.mask, .release);
}
pub fn snapshot(w: *Worker, k: usize, bytes: []const u8) !void {
    errdefer w.failed.store(true, .release);
    try w.link.put(&Command.snapshot);
    try w.link.put(&k);
    try w.link.put(&bytes.len);
    try w.link.send(bytes);
}
pub fn render(w: *Worker, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    std.debug.assert(m.offline);
    if (!w.failed.load(.acquire)) {
        if (w.exchange(m, in, ctx, from, to)) |_| return else |_| w.failed.store(true, .release);
    }
    for (m.out) |*out| out.* = .silent(std.meta.activeTag(out.*));
}
fn exchange(w: *Worker, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) !void {
    var b = Block{
        .frames = ctx.frames,
        .from = from,
        .to = to,
        .musical = common.Musical.from(ctx),
        .tempo = ctx.tempo,
        .place = ctx.place(),
        .seconds = ctx.secondsTo(ctx.position),
        .playing = ctx.playing,
        .jump = ctx.jump or ctx.leap,
        .off = m.off.load(.monotonic),
        .rewired = in.rewired,
        .loop = in.loop,
        .lists = in.note_count,
        .connected = .empty,
        .knobs = undefined,
        .rides = undefined,
        .jacks = .{ .in = .{ .mask = @intCast(w.ins.load(.acquire)) }, .out = .{ .mask = @intCast(w.outs.load(.acquire)) } },
    };
    for (&b.knobs, &b.rides, 0..) |*knob, *ride, i| {
        knob.* = m.get(i);
        ride.* = m.led(i) orelse std.math.nan(f32);
    }
    var count: usize = 0;
    for (0..Plugin.ins.len) |j| if (in.count[j] > 0) {
        b.connected.set(j);
        for (from..to) |i| w.input[count][i] = in.sum(j, i);
        count += 1;
    };
    try w.link.put(&Command.render);
    try w.link.put(&b);
    try w.link.send(std.mem.sliceAsBytes(w.input[0..count]));
    for (in.notes[0..in.note_count]) |list| try w.link.put(list);
    const r = &w.reply;
    try w.link.get(r);
    if (r.notes.count > r.notes.items.len or r.notes.turns > r.notes.turned.len) return error.PluginWorker;
    w.late.store(r.latency, .release);
    @memcpy(m.out[0].audio.data[0][from..to], r.main[from..to]);
    m.out[1].notes = r.notes;
    for (&r.extra, Plugin.first_out..) |*ch, j| @memcpy(m.out[j].audio.data[0][from..to], ch[from..to]);
    for (&r.cv, Plugin.first_tap..) |*ch, j| @memcpy(m.out[j].cv.data[0][from..to], ch[from..to]);
}

/// Child process only. A clean quit acknowledges disposal before the parent
/// reaps us. A crash or timeout instead aborts the export.
pub fn serve(alloc: Alloc, args: []const [:0]const u8) !void {
    if (args.len != 3) return error.PluginWorker;
    const link = Link{ .fd = 0 };
    try link.calm();
    const fmt = std.meta.stringToEnum(Plugin.Format, args[0]) orelse return error.PluginWorker;
    var path: [1024]u8 = undefined;
    var e = Plugin.Entry{
        .id = Plugin.Id.parse(fmt, args[1]) orelse return error.PluginWorker,
        .path = if (fmt == .unit) "" else common.installed(args[2], &path) orelse return error.PluginMissing,
        .sort = .effect,
    };
    var hello: Hello = undefined;
    try link.get(&hello);
    e.sort = hello.sort;
    const m = try Module.create(alloc, .plugin, 1, hello.rate);
    {
        defer m.release();
        m.offline = true;
        const p = m.state.plugin;
        try p.load(m, &e);
        {
            const state = try alloc.alloc(u8, hello.bytes);
            defer alloc.free(state);
            try link.receive(state);
            try p.take(m, &hello.face, state);
        }
        try link.put(&Ready{ .latency = p.behind(), .hears = p.hears() });
        try play(alloc, link, m);
    }
    try link.put(&@as(u8, 1));
}
fn play(alloc: Alloc, link: Link, m: *Module) !void {
    const p = m.state.plugin;
    const in = try alloc.create(Module.Inputs);
    defer alloc.destroy(in);
    var notes: [Module.Inputs.max_notes]sig.Notes = undefined;
    var positions: [Plugin.params.len]i32 = @splat(std.math.minInt(i32));
    var response: Response = undefined;
    var elapsed: usize = 0;
    while (true) {
        var cmd: Command = undefined;
        try link.get(&cmd);
        switch (cmd) {
            .quit => return,
            .snapshot => {
                var k: usize = undefined;
                var n: usize = undefined;
                try link.get(&k);
                try link.get(&n);
                if (k >= Plugin.corners) return error.PluginWorker;
                const data = try alloc.alloc(u8, n);
                defer alloc.free(data);
                try link.receive(data);
                try p.takeShot(k, data, "");
                continue;
            },
            .render => {},
        }
        var b: Block = undefined;
        try link.get(&b);
        if (b.from >= b.to or b.to > b.frames or b.frames > sig.block or b.lists > notes.len) return error.PluginWorker;
        in.count = @splat(0);
        in.voices = 1;
        in.loop = b.loop;
        in.rewired = b.rewired;
        in.note_count = b.lists;
        var it = b.connected.iterator(.{});
        while (it.next()) |j| {
            in.count[j] = 1;
            try link.get(&in.values[j][0]);
        }
        for (notes[0..b.lists], 0..) |*list, i| {
            try link.get(list);
            in.notes[i] = list;
        }
        for (b.knobs, b.rides, &positions, 0..) |v, ride, *old, i| {
            if (old.* != v) m.set(i, v);
            old.* = v;
            m.rides[i].value.store(@bitCast(ride), .monotonic);
        }
        m.off.store(b.off, .monotonic);
        p.listen(&b.jacks, false);
        if (b.from == 0 and (elapsed == 0 or elapsed >= 1024)) {
            _ = p.watch(m);
            if (p.leave()) _ = p.watch(m);
            elapsed = 0;
        }
        elapsed += b.to - b.from;
        p.worker_second = b.seconds;
        p.worker_music = b.musical;
        const ctx = sig.Context{ .rate = m.rate, .tempo = b.tempo, .playing = b.playing, .jump = b.jump, .position = b.place, .increment = 0, .frames = b.frames };
        p.process(m, in, &ctx, b.from, b.to);
        response.latency = p.behind();
        response.main = m.out[0].audio.data[0];
        response.notes = m.out[1].notes;
        for (&response.extra, Plugin.first_out..) |*ch, j| ch.* = m.out[j].audio.data[0];
        for (&response.cv, Plugin.first_tap..) |*ch, j| ch.* = m.out[j].cv.data[0];
        try link.put(&response);
    }
}
