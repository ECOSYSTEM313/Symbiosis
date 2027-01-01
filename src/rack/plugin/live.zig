//! Opt-in live hosting. A private socket carries main-thread requests only.
//! A slot belongs to the host until 'sent', to the child until 'done', then
//! to the host until it copies the response. Neither render thread waits
//! for the other. A late block cannot shift the rest of the track in time.
const std = @import("std");
const c = std.c;
const os = @import("builtin").os.tag;
const Atomic = std.atomic.Value;
const Alloc = std.mem.Allocator;
const Plugin = @import("../plugin.zig");
const Module = @import("../module.zig");
const sig = @import("../signal.zig");
const common = @import("common.zig");
const Worker = @import("worker.zig");
const Link = Worker.Link;
const Label = Plugin.Label;
const Live = @This();
pub var setup: ?Worker.Setup = null;
/// Leave one hardware callback for the worker to finish the previous one.
/// The default is for hosts without a device, including the test harness.
pub const delay = 512;
const max_delay = 8192;
/// A worker that falls further behind than this many blocks, a third of a second at
/// 48 kHz, is taken for one that hangs.
const slots = 256;
var target: u32 = delay;
pub fn buffer(frames: u32) void {
    target = if (frames == 0) delay else std.math.clamp(frames *| 2, 256, max_delay);
}
const max_params = 32768;
const max_state = 256 * 1024 * 1024;
const Stereo = [2][sig.block]f32;
const Edit = struct { i: u32, v: f32, sway: bool };
const Ring = @import("../ring.zig").Ring;
fn Scheduled(comptime T: type) type {
    return struct { at: usize, event: T };
}
/// Keep the delay in samples so even a succession of one-frame calls does
/// not pin the shared slots until their scheduled playback time.
const Future = struct {
    main: [max_delay]sig.Pair = undefined,
    extra: [common.more_outs][max_delay]sig.Pair = undefined,
    keys: Ring(Scheduled(sig.Note), 4096) = .{},
    turns: Ring(Scheduled(sig.Turn), 1024) = .{},
    until: usize = 0,
};
const Changes = struct {
    items: [192]Edit = undefined,
    count: usize = 0,
    keys: sig.Notes = .{},
};
const Block = struct {
    due: usize,
    frames: usize,
    musical: common.Musical,
    beat: f64,
    tempo: f64,
    second: f64,
    playing: bool,
    changed: bool,
    edits: Changes,
    input: Stereo,
    side: Stereo,
    more_in: [common.more_ins]Stereo,
    output: Stereo,
    more_out: [common.more_outs]Stereo,
    notes: sig.Notes,
};
const Setting = struct {
    value: Atomic(f32),
    pending: Atomic(u32),
    tell: Atomic(bool),
};
const Word = struct {
    state: Atomic(enum(u8) { empty, requested, ready }),
    i: usize,
    v: f32,
    text: Label,
};
const Shared = struct {
    words: [128]Word,
    formatted: Atomic(bool),
    sent: Atomic(usize),
    done: Atomic(usize),
    restart: Atomic(bool),
    editor: Atomic(bool),
    windows: Windows,
    settings: [max_params]Setting,
    blocks: [slots]Block,
};
/// A worker always gives its module the number 1. Use the instance number in
/// the song instead, so two copies remember separate window frames. Geometry
/// is the host's visible screen in AppKit points, including negative origins.
pub const Placement = struct { instance: u32, x: f64, y: f64, w: f64, h: f64 };
/// The two main threads exchange window requests without waiting for a socket
/// reply. The editor may itself be busy in AppKit tracking a drag or dialog.
const Windows = struct {
    // The host alone sets wanted. Removal can race with either reading place
    // or constructing the native editor. Only the worker releases pending.
    wanted: Atomic(bool) = .init(false),
    pending: Atomic(bool) = .init(false),
    place: Placement = undefined,
    failed: Atomic(bool) = .init(false),
    moves: Atomic(u8) = .init(0),

    pub fn request(w: *Windows, place: Placement) void {
        w.wanted.store(true, .release);
        if (w.pending.load(.acquire)) return;
        w.place = place;
        w.pending.store(true, .release);
    }
    pub fn dismiss(w: *Windows) void {
        w.wanted.store(false, .release);
        w.failed.store(false, .release);
        w.moves.store(0, .release);
    }
    fn take(w: *Windows) ?Placement {
        if (!w.pending.load(.acquire)) return null;
        const place = w.place;
        w.pending.store(false, .release);
        return if (w.wanted.load(.acquire)) place else null;
    }
    pub fn move(w: *Windows, force: bool) void {
        _ = w.moves.fetchOr(if (force) 2 else 1, .release);
    }
    fn takeMove(w: *Windows) ?bool {
        if (w.moves.load(.acquire) == 0) return null;
        return w.moves.swap(0, .acq_rel) & 2 != 0;
    }
};

test "isolated editor removal cancels a pending open and leaves an in-flight open unwanted" {
    var w: Windows = .{};
    const place = Placement{ .instance = 9, .x = -800, .y = 10, .w = 800, .h = 640 };
    w.request(place);
    w.move(true);
    w.dismiss();
    try std.testing.expect(w.take() == null);
    try std.testing.expect(w.takeMove() == null);
    w.request(place);
    try std.testing.expectEqual(place, w.take().?);
    w.dismiss();
    try std.testing.expect(!w.wanted.load(.acquire));
    try std.testing.expect(w.take() == null);
    w.request(place);
    w.dismiss();
    w.request(place);
    try std.testing.expectEqual(place, w.take().?);
    try std.testing.expect(w.take() == null);
}

test "isolated editor carries the song's instance and target screen while recovery takes priority" {
    var w: Windows = .{};
    const left = Placement{ .instance = 37, .x = -1600, .y = -230, .w = 1600, .h = 1000 };
    const right = Placement{ .instance = 37, .x = 100, .y = 0, .w = 1920, .h = 1032 };
    w.request(left);
    w.request(right);
    w.move(false);
    w.move(true);
    w.move(false);
    try std.testing.expectEqual(left, w.take().?);
    try std.testing.expect(w.take() == null);
    try std.testing.expect(w.takeMove().?);
    try std.testing.expect(w.takeMove() == null);
    w.request(right);
    w.move(false);
    try std.testing.expectEqual(right, w.take().?);
    try std.testing.expect(!w.takeMove().?);
}

const Command = enum(u8) { quit, save, restore, restart, programs, program };
const Hello = struct { rate: f32, sort: Plugin.Entry.Sort };
const Info = struct {
    name: Label,
    ins: u32,
    hears: bool,
    late: u32,
    buses: common.Buses,
    count: usize,
};
extern "c" fn shm_open([*:0]const u8, c_int, ...) c_int;
extern "c" fn shm_unlink([*:0]const u8) c_int;
extern "c" fn arc4random() u32;
extern "c" fn usleep(u32) c_int;
extern "c" fn pthread_mach_thread_np(c.pthread_t) c_uint;
extern "c" fn thread_policy_set(c_uint, c_uint, *const [4]u32, c_uint) c_int;
extern "c" fn mach_timebase_info(*[2]u32) c_int;
/// Asks macOS to wake this thread in time, as it does for the thread of the audio
/// device. Without that a busy computer lets it wait behind everything else.
fn hurry() void {
    if (os != .macos) return;
    var base: [2]u32 = undefined;
    if (mach_timebase_info(&base) != 0 or base[0] == 0) return;
    const ms: u32 = @intCast(@as(u64, 1_000_000) * base[1] / base[0]);
    // Up to 2 of every 5 milliseconds, and finished within these 5.
    _ = thread_policy_set(pthread_mach_thread_np(c.pthread_self()), 2, &.{ 5 * ms, 2 * ms, 5 * ms, 1 }, 4);
}
fn map(name_: [*:0]const u8, create: bool) !*Shared {
    if (!Worker.possible) return error.PluginWorker;
    const flags = c.O{ .ACCMODE = .RDWR, .CREAT = create, .EXCL = create };
    const fd = shm_open(name_, @bitCast(flags), @as(c_int, 0o600));
    if (fd < 0) return error.PluginWorker;
    defer _ = c.close(fd);
    errdefer if (create) {
        _ = shm_unlink(name_);
    };
    if (create and c.ftruncate(fd, @sizeOf(Shared)) != 0) return error.PluginWorker;
    const ptr = c.mmap(null, @sizeOf(Shared), .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED }, fd, 0);
    if (ptr == c.MAP_FAILED) return error.PluginWorker;
    if (create) @memset(@as([*]u8, @ptrCast(ptr))[0..@sizeOf(Shared)], 0);
    return @ptrCast(@alignCast(ptr));
}
fn unmap(s: *Shared) void {
    if (!Worker.possible) return;
    _ = c.munmap(@ptrCast(@alignCast(s)), @sizeOf(Shared));
}
fn readable(link: Link, millis: i32) bool {
    if (!Worker.possible) return false;
    var fds = [_]c.pollfd{.{ .fd = link.fd, .events = c.POLL.IN, .revents = 0 }};
    return c.poll(&fds, 1, millis) > 0;
}

alloc: Alloc,
config: Worker.Setup,
entry: Plugin.Entry,
format: Plugin.Format,
desk: *Plugin.Desk,
connection: Worker.Connection,
shared: *Shared,
name: Label = .{},
ins: u32 = 0,
hears: bool = false,
late: u32 = 0,
lookahead: u32 = delay,
buses: common.Buses = .{},
values: common.Values = .{},
parameters: []Plugin.Parameter = &.{},
next: ?[]Plugin.Parameter = null,
checkpoint: []u8 = &.{},
failed: Atomic(bool) = .init(false),
attempts: u8 = 0,
edits: Changes = .{},
read: usize = 0,
future: *Future,
cursor: usize = 0,
missed: Atomic(usize) = .init(0),

pub fn open(alloc: Alloc, config: Worker.Setup, e: *const Plugin.Entry, desk: *Plugin.Desk) !*Live {
    if (!Worker.possible) return error.PluginWorker;
    const x = try alloc.create(Live);
    errdefer alloc.destroy(x);
    const path = try alloc.dupe(u8, e.path);
    errdefer alloc.free(path);
    const id = try e.id.text(alloc);
    defer alloc.free(id);
    var buf: [32]u8 = undefined;
    const key = try std.fmt.bufPrintSentinel(&buf, "/sym-{x}-{x}", .{ arc4random(), arc4random() }, 0);
    const shared = try map(key, true);
    defer _ = shm_unlink(key);
    errdefer unmap(shared);
    const future = try alloc.create(Future);
    errdefer alloc.destroy(future);
    future.* = .{};
    x.* = .{
        .future = future,
        .alloc = alloc,
        .config = config,
        .entry = e.*,
        .format = std.meta.activeTag(e.id),
        .desk = desk,
        .shared = shared,
        .connection = try Worker.spawn(config, &.{ config.exe, "live-worker", @tagName(e.id), id, e.path, key }),
    };
    x.entry.path = path;
    errdefer x.disconnect();
    try x.connection.link.put(&Hello{ .rate = @floatCast(desk.rate), .sort = e.sort });
    try x.describe();
    return x;
}
fn describe(x: *Live) !void {
    var info: Info = undefined;
    const link = x.connection.link;
    try link.get(&info);
    if (info.count > max_params or info.buses.in_count > common.more_ins or info.buses.out_count > common.more_outs or info.name.len > Label.room or info.late > 1_000_000) return error.PluginWorker;
    const params = try x.alloc.alloc(Plugin.Parameter, info.count);
    errdefer x.alloc.free(params);
    try link.receive(std.mem.sliceAsBytes(params));
    for (params) |*param| if (param.name.len > Label.room) return error.PluginWorker;
    x.name = info.name;
    x.buses = info.buses;
    x.ins = info.ins;
    x.hears = info.hears;
    x.lookahead = target;
    x.late = info.late + x.lookahead;
    if (x.next) |old| x.alloc.free(old);
    x.next = params;
}
pub const Survey = struct {
    parameters: []Plugin.Parameter,
    values: common.Values,
    pub fn deinit(s: *Survey, alloc: Alloc) void {
        s.values.deinit(alloc);
    }
};
pub fn collect(x: *Live) !Survey {
    return .{ .parameters = x.next.?, .values = try .init(x.alloc, x.next.?) };
}
pub fn install(x: *Live, s: Survey) void {
    x.values.deinit(x.alloc);
    x.values = s.values;
    x.parameters = s.parameters;
    x.next = null;
    for (x.parameters, 0..) |_, i| x.values.set(i, x.shared.settings[i].value.load(.acquire));
}
pub fn survey(x: *Live) ![]Plugin.Parameter {
    x.install(try x.collect());
    return x.parameters;
}
fn disconnect(x: *Live) void {
    _ = c.close(x.connection.link.fd);
    Worker.terminate(&x.connection.child, x.config.io);
}
pub fn close(x: *Live) void {
    const link = x.connection.link;
    if (!x.failed.load(.acquire)) {
        link.put(&Command.quit) catch {};
        if (readable(link, 500)) {
            var reply: u8 = 0;
            link.get(&reply) catch {};
        }
    }
    x.disconnect();
    unmap(x.shared);
    x.values.deinit(x.alloc);
    if (x.next) |params| x.alloc.free(params);
    x.alloc.free(x.entry.path);
    x.alloc.free(x.checkpoint);
    x.alloc.destroy(x.future);
    x.alloc.destroy(x);
}

pub fn value(x: *const Live, i: usize) f32 {
    const s = &x.shared.settings[i];
    if (s.pending.load(.acquire) > 0) return x.values.get(i);
    return s.value.load(.acquire);
}
pub fn tell(x: *Live, i: usize) void {
    x.shared.settings[i].tell.store(true, .release);
}
/// Painting can immediately fall back to numbers while the worker gets
/// the plug-in's own text. Only the two main threads use these mailboxes.
pub fn says(x: *const Live, i: usize, v: f32) Label {
    const s = x.shared;
    const word = &s.words[i % s.words.len];
    switch (word.state.load(.acquire)) {
        .requested => return .{},
        .ready => if (word.i == i and word.v == v and word.text.len <= Label.room) return word.text,
        .empty => {},
    }
    word.i = i;
    word.v = v;
    word.state.store(.requested, .release);
    return .{};
}
fn add(x: *Live, i: usize, v: f32, mod: bool) void {
    const e = &x.edits;
    if (e.count == e.items.len or x.failed.load(.acquire)) return;
    e.items[e.count] = .{ .i = @intCast(i), .v = v, .sway = mod };
    e.count += 1;
    if (!mod) {
        x.values.set(i, v);
        _ = x.shared.settings[i].pending.fetchAdd(1, .release);
    }
}
pub fn set(x: *Live, i: usize, v: f32) void {
    x.add(i, v, false);
}
pub fn sway(x: *Live, i: usize, v: f32) void {
    x.add(i, v, true);
}
pub fn memberNote(x: *Live, on: bool, pitch: u7, velocity: u7, offset: u32, member: @import("midi").Mpe.Member) void {
    _ = x.edits.keys.push(.{ .member = member, .lane = 0, .on = on, .pitch = pitch, .velocity = velocity, .frame = @intCast(offset), .drum = false });
}
pub fn bend(x: *Live, t: *const sig.Turn, offset: u32) void {
    var turn = t.*;
    turn.frame = @intCast(offset);
    _ = x.edits.keys.turn(turn);
}
pub fn run(x: *Live, frames: usize) bool {
    defer {
        x.edits.count = 0;
        x.edits.keys.clear();
    }
    if (x.failed.load(.acquire)) return false;
    const s = x.shared;
    const d = x.desk;
    const w = s.sent.load(.monotonic);
    if (!x.receive(w) or w -% x.read >= slots) {
        // Never lose a note-off or carry on using a stalled processor.
        x.failed.store(true, .release);
        return false;
    }
    const b = &s.blocks[w % slots];
    b.due = x.cursor + x.lookahead;
    b.frames = frames;
    b.musical = d.musical.get();
    b.beat = d.beat.load(.monotonic);
    b.tempo = d.tempo.load(.monotonic);
    b.second = d.second.load(.monotonic);
    b.playing = d.playing.load(.monotonic);
    b.changed = d.changed.load(.monotonic);
    b.input = d.input;
    b.side = d.side;
    @memcpy(b.more_in[0..x.buses.in_count], d.more_in[0..x.buses.in_count]);
    b.edits = x.edits;
    s.sent.store(w +% 1, .release);
    const f = x.future;
    const end = x.cursor + frames;
    for (0..frames) |i| {
        const at = x.cursor + i;
        const ready = at >= x.lookahead and at < f.until;
        const k = at % max_delay;
        inline for (0..2) |ch| {
            d.output[ch][i] = if (ready) f.main[k][ch] else 0;
            for (0..x.buses.out_count) |j| d.more_out[j][ch][i] = if (ready) f.extra[j][k][ch] else 0;
        }
    }
    while (f.keys.first()) |head| {
        if (head.at >= end) break;
        var event = f.keys.pop().?;
        if (event.at < x.cursor and event.event.on) continue;
        event.event.frame = @intCast(event.at -| x.cursor);
        _ = d.notes.push(event.event);
    }
    while (f.turns.first()) |head| {
        if (head.at >= end) break;
        var event = f.turns.pop().?;
        event.event.frame = @intCast(event.at -| x.cursor);
        _ = d.notes.turn(event.event);
    }
    if (end > x.lookahead and end > f.until) _ = x.missed.fetchAdd(1, .monotonic);
    x.cursor = end;
    return true;
}
fn receive(x: *Live, sent: usize) bool {
    const f = x.future;
    const done = x.shared.done.load(.acquire);
    if (done < x.read or done > sent or done - x.read > slots) return false;
    while (x.read < done) : (x.read += 1) {
        const r = &x.shared.blocks[x.read % slots];
        if (r.frames == 0 or r.frames > sig.block or r.notes.count > r.notes.items.len or r.notes.turns > r.notes.turned.len or
            r.due != @max(x.lookahead, f.until) or r.due + r.frames > x.cursor + x.lookahead) return false;
        for (0..r.frames) |i| {
            if (r.due + i < x.cursor) continue;
            const k = (r.due + i) % max_delay;
            f.main[k] = .{ r.output[0][i], r.output[1][i] };
            for (0..x.buses.out_count) |j| f.extra[j][k] = .{ r.more_out[j][0][i], r.more_out[j][1][i] };
        }
        for (r.notes.slice()) |event| {
            if (!f.keys.push(.{ .at = r.due + @min(event.frame, r.frames - 1), .event = event })) return false;
        }
        for (r.notes.moves()) |event| {
            if (!f.turns.push(.{ .at = r.due + @min(event.frame, r.frames - 1), .event = event })) return false;
        }
        f.until = r.due + r.frames;
    }
    return true;
}

fn begin(x: *Live, cmd: Command) !Link {
    if (x.failed.load(.acquire)) return error.PluginWorker;
    const link = x.connection.link;
    try link.put(&cmd);
    return link;
}
pub fn save(x: *Live, alloc: Alloc) ![]u8 {
    if (x.failed.load(.acquire) and x.checkpoint.len != 0) return alloc.dupe(u8, x.checkpoint);
    var complete = false;
    errdefer if (!complete) x.failed.store(true, .release);
    const link = try x.begin(.save);
    var len: usize = 0;
    try link.get(&len);
    if (len == std.math.maxInt(usize)) {
        complete = true;
        return error.PluginState;
    }
    if (len > max_state) return error.PluginWorker;
    const data = try x.alloc.alloc(u8, len);
    errdefer x.alloc.free(data);
    try link.receive(data);
    complete = true;
    const result = try alloc.dupe(u8, data);
    x.alloc.free(x.checkpoint);
    x.checkpoint = data;
    return result;
}
fn ack(link: Link) !bool {
    var ok: u8 = 0;
    try link.get(&ok);
    return ok == 1;
}
pub fn restore(x: *Live, data: []const u8) !void {
    if (data.len > max_state) return error.PluginState;
    const backup = try x.alloc.dupe(u8, data);
    errdefer x.alloc.free(backup);
    var complete = false;
    errdefer if (!complete) x.failed.store(true, .release);
    const link = try x.begin(.restore);
    try link.put(&data.len);
    try link.send(data);
    const ok = try ack(link);
    complete = true;
    if (!ok) return error.PluginState;
    x.alloc.free(x.checkpoint);
    x.checkpoint = backup;
    x.flush();
}
fn flush(x: *Live) void {
    x.read = x.shared.done.load(.acquire);
    x.cursor = 0;
    x.future.* = .{};
    x.edits.count = 0;
    x.edits.keys.clear();
}
pub fn programs(x: *Live, alloc: Alloc) ![]Label {
    var complete = false;
    errdefer if (!complete) x.failed.store(true, .release);
    const link = try x.begin(.programs);
    var n: usize = 0;
    try link.get(&n);
    if (n > max_params) return error.PluginWorker;
    const list = try alloc.alloc(Label, n);
    errdefer alloc.free(list);
    try link.receive(std.mem.sliceAsBytes(list));
    for (list) |l| if (l.len > Label.room) return error.PluginWorker;
    complete = true;
    return list;
}
pub fn program(x: *Live, k: usize) !void {
    var complete = false;
    errdefer if (!complete) x.failed.store(true, .release);
    const link = try x.begin(.program);
    try link.put(&k);
    const ok = try ack(link);
    complete = true;
    if (!ok) return error.NoPreset;
    x.flush();
    x.alloc.free(try x.save(x.alloc));
}
pub fn minds(x: *const Live, a: common.Plugs, b: common.Plugs) bool {
    return x.format != .clap and a != b;
}
pub fn tick(x: *Live) bool {
    if (!x.failed.load(.acquire) and readable(x.connection.link, 0)) x.failed.store(true, .release);
    if (x.failed.load(.acquire)) {
        Worker.terminate(&x.connection.child, x.config.io);
        return x.attempts < 2;
    }
    return x.lookahead != target or x.shared.restart.load(.acquire);
}
pub fn rest(_: *Live) void {}
pub fn restart(x: *Live, plugs: common.Plugs) void {
    if (x.failed.load(.acquire)) {
        if (x.attempts >= 2) return;
        x.attempts += 1;
        x.recover(plugs) catch return;
        x.failed.store(false, .release);
    } else {
        x.rewire(plugs, null) catch x.failed.store(true, .release);
    }
    if (x.next) |params| {
        if (params.len == x.parameters.len) {
            for (params, x.parameters) |*a, *b| {
                if (!std.meta.eql(a.*, b.*)) return;
            }
            x.alloc.free(params);
            x.next = null;
        }
    }
}
fn rewire(x: *Live, plugs: common.Plugs, old: ?*Live) !void {
    const link = try x.begin(.restart);
    try link.put(&plugs);
    const n = if (old) |prev| prev.parameters.len else 0;
    try link.put(&n);
    if (old) |prev| {
        const changes = try x.alloc.alloc(Edit, n);
        defer x.alloc.free(changes);
        for (prev.parameters, changes, 0..) |*param, *e, i| e.* = .{ .i = param.id, .v = prev.value(i), .sway = false };
        try link.send(std.mem.sliceAsBytes(changes));
    }
    try x.describe();
    x.flush();
}
fn recover(x: *Live, plugs: common.Plugs) !void {
    const fresh = try open(x.alloc, x.config, &x.entry, x.desk);
    defer fresh.close();
    if (x.checkpoint.len > 0) try fresh.restore(x.checkpoint);
    try fresh.rewire(plugs, x);
    // The failed connection is disposed only after the replacement is ready.
    std.mem.swap(Worker.Connection, &x.connection, &fresh.connection);
    std.mem.swap(*Shared, &x.shared, &fresh.shared);
    std.mem.swap(?[]Plugin.Parameter, &x.next, &fresh.next);
    fresh.failed.store(true, .release);
    x.buses = fresh.buses;
    x.ins = fresh.ins;
    x.hears = fresh.hears;
    x.late = fresh.late;
    x.lookahead = fresh.lookahead;
    x.flush();
}

const Server = struct {
    m: *Module,
    s: *Shared,
    link: Link,
    stop: Atomic(bool) = .init(false),
    pause: Atomic(bool) = .init(false),
    paused: Atomic(bool) = .init(false),

    fn audio(self: *Server) void {
        hurry();
        const s = self.s;
        var i: usize = 0;
        var idle: u8 = 0;
        while (!self.stop.load(.acquire)) {
            if (self.pause.load(.acquire)) {
                self.paused.store(true, .release);
                while (self.pause.load(.acquire) and !self.stop.load(.acquire)) _ = usleep(100);
                self.paused.store(false, .release);
                continue;
            }
            if (i == s.sent.load(.acquire)) {
                idle +|= 1;
                _ = usleep(if (idle > 100) 500 else 150);
                continue;
            }
            idle = 0;
            const b = &s.blocks[i % slots];
            switch (self.m.state.plugin.core.?) {
                .live => unreachable,
                inline else => |x| self.process(b, x),
            }
            i +%= 1;
            s.done.store(i, .release);
        }
    }
    fn process(self: *Server, b: *Block, x: anytype) void {
        const d = &self.m.state.plugin.desk;
        d.musical.set(b.musical);
        d.tempo.store(b.tempo, .monotonic);
        d.beat.store(b.beat, .monotonic);
        d.second.store(b.second, .monotonic);
        d.playing.store(b.playing, .monotonic);
        d.changed.store(b.changed, .monotonic);
        d.input = b.input;
        d.side = b.side;
        @memcpy(d.more_in[0..x.buses.in_count], b.more_in[0..x.buses.in_count]);
        d.notes.clear();
        const edits = b.edits.items[0..b.edits.count];
        for (edits) |e| {
            if (!e.sway) x.set(e.i, e.v) else if (@TypeOf(x) == *Plugin.Clap) x.sway(e.i, e.v);
        }
        var turns = b.edits.keys.moves();
        for (b.edits.keys.slice()) |n| {
            while (turns.len != 0 and (turns[0].frame < n.frame or (turns[0].frame == n.frame and turns[0].member.id == 0 and turns[0].pitch == null))) : (turns = turns[1..]) x.bend(&turns[0], turns[0].frame);
            x.memberNote(n.on, n.pitch, n.velocity, n.frame, n.member);
        }
        for (turns) |*t| x.bend(t, t.frame);
        const good = x.run(b.frames);
        b.output = if (good) d.output else @splat(@splat(0));
        for (0..x.buses.out_count) |j| b.more_out[j] = if (good) d.more_out[j] else @splat(@splat(0));
        b.notes = d.notes;
        for (edits) |e| if (!e.sway) {
            const setting = &self.s.settings[e.i];
            setting.value.store(x.value(e.i), .release);
            _ = setting.pending.fetchSub(1, .release);
        };
    }
    fn sync(self: *Server) void {
        const p = self.m.state.plugin;
        switch (p.core.?) {
            .live => unreachable,
            inline else => |x| for (p.parameters, 0..) |_, i| {
                const setting = &self.s.settings[i];
                if (setting.pending.load(.acquire) != 0) continue;
                if (setting.tell.swap(false, .acq_rel)) x.tell(i);
                setting.value.store(x.value(i), .release);
            },
        }
    }
    fn formatWords(self: *Server) void {
        const p = self.m.state.plugin;
        for (&self.s.words) |*word| {
            if (word.state.load(.acquire) != .requested) continue;
            word.text = if (word.i >= p.parameters.len) .{} else switch (p.core.?) {
                .live => unreachable,
                inline else => |x| x.says(word.i, word.v),
            };
            word.state.store(.ready, .release);
            self.s.formatted.store(true, .release);
        }
    }
    fn describe(self: *Server) !void {
        const p = self.m.state.plugin;
        if (p.parameters.len > max_params) return error.PluginWorker;
        for (&self.s.words) |*word| word.state.store(.empty, .release);
        self.sync();
        const ins = switch (p.core.?) {
            inline else => |x| x.ins,
        };
        try self.link.put(&Info{ .name = p.entry.?.name, .ins = ins, .buses = p.buses().*, .hears = p.hears(), .late = p.behind(), .count = p.parameters.len });
        try self.link.send(std.mem.sliceAsBytes(p.parameters));
    }
    /// Waits until everything that was turned before this moment has arrived.
    fn settle(self: *Server) void {
        const boundary = self.s.sent.load(.acquire);
        while (self.s.done.load(.acquire) < boundary) _ = usleep(100);
    }
    fn suspendAudio(self: *Server) void {
        // The parent has stopped submitting for state changes.
        self.settle();
        self.pause.store(true, .release);
        while (!self.paused.load(.acquire)) _ = usleep(100);
    }
    fn resumeAudio(self: *Server) void {
        self.pause.store(false, .release);
        while (self.paused.load(.acquire)) _ = usleep(100);
    }
    fn loop(self: *Server, alloc: Alloc, io: std.Io, comptime Editor: type) !void {
        const p = self.m.state.plugin;
        const link = self.link;
        const thread = try std.Thread.spawn(.{}, audio, .{self});
        defer {
            self.stop.store(true, .release);
            thread.join();
        }
        while (true) {
            const pool = Editor.pool();
            defer Editor.drain(pool);
            Editor.pump();
            if (self.s.windows.take()) |place| {
                Editor.start();
                Editor.openHere(self.m, alloc, place) catch self.s.windows.failed.store(true, .release);
            }
            // A deleted module may live on for undo. Close on this AppKit
            // thread, even if deletion happened while openHere was running.
            if (!self.s.windows.wanted.load(.acquire) and Editor.any()) Editor.closeAll();
            if (self.s.windows.takeMove()) |force| Editor.relocate(force);
            self.s.editor.store(Editor.any(), .release);
            const again = switch (p.core.?) {
                .live => unreachable,
                inline else => |x| x.tick(),
            };
            if (again) self.s.restart.store(true, .release);
            self.sync();
            self.formatWords();
            if (!readable(link, 10)) continue;
            var command: Command = undefined;
            try link.get(&command);
            switch (command) {
                .quit => return,
                .programs => {
                    const list = try p.programsWithIo(alloc, io);
                    defer alloc.free(list);
                    try link.put(&list.len);
                    try link.send(std.mem.sliceAsBytes(list));
                    continue;
                },
                .save => {
                    // As in the host itself, the sound goes on meanwhile. A large
                    // state would hold it up for longer than the queue lasts.
                    self.settle();
                    const data = p.save(alloc) catch {
                        try link.put(&@as(usize, std.math.maxInt(usize)));
                        continue;
                    };
                    defer alloc.free(data);
                    try link.put(&data.len);
                    try link.send(data);
                    continue;
                },
                else => {},
            }
            self.suspendAudio();
            defer self.resumeAudio();
            switch (command) {
                .restore => {
                    var n: usize = 0;
                    try link.get(&n);
                    if (n > max_state) return error.PluginState;
                    const data = try alloc.alloc(u8, n);
                    defer alloc.free(data);
                    try link.receive(data);
                    const ok = if (p.take(self.m, &p.face(), data)) |_| true else |_| false;
                    self.sync();
                    try link.put(&@as(u8, @intFromBool(ok)));
                },
                .program => {
                    var k: usize = 0;
                    try link.get(&k);
                    const ok = if (p.program(self.m, k)) |_| true else |_| false;
                    self.sync();
                    try link.put(&@as(u8, @intFromBool(ok)));
                },
                .restart => {
                    try link.get(&p.plugs);
                    var n: usize = 0;
                    try link.get(&n);
                    if (n > max_params) return error.PluginWorker;
                    const changes = try alloc.alloc(Edit, n);
                    defer alloc.free(changes);
                    try link.receive(std.mem.sliceAsBytes(changes));
                    switch (p.core.?) {
                        .live => unreachable,
                        inline else => |x| x.rest(),
                    }
                    p.restart();
                    const core = p.core.?;
                    if (core == .clap and core.clap.needs_scan.load(.acquire)) try p.remap(self.m, core.clap);
                    if (changes.len > 0) {
                        var values = try common.Values.init(alloc, p.parameters);
                        defer values.deinit(alloc);
                        for (changes) |e| if (values.index.get(e.i)) |i| {
                            const param = p.parameters[i];
                            if (param.reads or !std.math.isFinite(e.v)) continue;
                            switch (core) {
                                .live => unreachable,
                                inline else => |x| if (x.value(i) != e.v) x.set(i, std.math.clamp(e.v, param.min, param.max)),
                            }
                        };
                    }
                    self.s.restart.store(false, .release);
                    try self.describe();
                },
                else => unreachable,
            }
        }
    }
};

pub fn serve(alloc: Alloc, io: std.Io, args: []const [:0]const u8, comptime Editor: type) !void {
    if (args.len != 4) return error.PluginWorker;
    const link = Link{ .fd = 0 };
    try link.calm();
    var hello: Hello = undefined;
    try link.get(&hello);
    const s = try map(args[3], false);
    defer unmap(s);
    const fmt = std.meta.stringToEnum(Plugin.Format, args[0]) orelse return error.PluginWorker;
    var path: [1024]u8 = undefined;
    const e = Plugin.Entry{
        .id = Plugin.Id.parse(fmt, args[1]) orelse return error.PluginWorker,
        .path = if (fmt == .unit) "" else common.installed(args[2], &path) orelse return error.PluginMissing,
        .sort = hello.sort,
    };
    const pool = Editor.pool();
    defer Editor.drain(pool);
    {
        const m = try Module.create(alloc, .plugin, 1, hello.rate);
        defer m.release();
        try m.state.plugin.load(m, &e);
        defer Editor.closeAll();
        var server = Server{ .m = m, .s = s, .link = link };
        try server.describe();
        try server.loop(alloc, io, Editor);
    }
    try link.put(&@as(u8, 1));
}
