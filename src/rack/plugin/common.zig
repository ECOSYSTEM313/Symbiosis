//! What an Audio Unit, a CLAP and a VST3 have in common.
const std = @import("std");
const midi = @import("midi");
const sig = @import("../signal.zig");
const Label = @import("../label.zig");
const Atomic = @import("wide").Value;

/// A setting of a plug-in that a knob can turn.
pub const Parameter = struct {
    id: u32,
    min: f32 = 0,
    max: f32 = 1,
    log: bool = false,
    /// Steps from one end to the other, or 0 if it moves freely.
    steps: u32 = 0,
    name: Label = .{},
    /// It only shows something, such as a level. No knob turns it.
    reads: bool = false,
    /// A cable can move it without the knob, on top of where that stands.
    sways: bool = false,
    /// Each of its steps is a preset of the maker.
    program: bool = false,
    /// Positions of a knob.
    pub const full = 1000;
    pub fn at(p: *const Parameter, f: f32) f32 {
        const n: f32 = @floatFromInt(p.steps);
        const x = if (p.steps > 0) @round(f * n) / n else f;
        return if (p.log) p.min * std.math.pow(f32, p.max / p.min, x) else p.min + x * (p.max - p.min);
    }
    /// How far on its way a value is, from 0 to 1.
    pub fn share(p: *const Parameter, v: f32) f32 {
        if (!std.math.isFinite(v)) return 0;
        const f = if (p.log) @log(@max(v, p.min) / p.min) / @log(p.max / p.min) else (v - p.min) / (p.max - p.min);
        return std.math.clamp(f, 0, 1);
    }
    /// The same as a position of the knob.
    pub fn knob(p: *const Parameter, v: f32) i32 {
        return @intFromFloat(@round(p.share(v) * full));
    }
};
/// No plug-in has more settings than this, or a state that is larger. One that says so
/// is broken: nobody asks it that often, and nobody keeps that much for it. The same for
/// a plug-in in this program and for one in a program of its own.
pub const max_params = 32768;
pub const max_state = 256 * 1024 * 1024;
/// So many inputs and outputs have a jack besides the main ones and the side.
pub const more_ins = 6;
pub const more_outs = 15;
/// Two channels of a plug-in, or the only one of them, that have a jack of their own.
pub const Bus = struct { name: Label = .{}, channels: u8 = 2 };
pub const Buses = struct {
    ins: [more_ins]Bus = undefined,
    in_count: u8 = 0,
    outs: [more_outs]Bus = undefined,
    out_count: u8 = 0,
    /// Takes down another one, and tells which jack it gets.
    pub fn add(b: *Buses, input: bool, name: Label, pair: usize, channels: usize) ?usize {
        const n = if (input) &b.in_count else &b.out_count;
        const list: []Bus = if (input) &b.ins else &b.outs;
        if (n.* == list.len) return null;
        var bus = Bus{ .name = name, .channels = @intCast(@min(channels, 2)) };
        var buf: [Label.room + 16]u8 = undefined;
        // The third and the fourth channel of the same one, and so on.
        if (pair > 0) bus.name = .from(std.fmt.bufPrint(&buf, "{d}-{d} {s}", .{ 2 * pair + 1, 2 * pair + bus.channels, name.text() }) catch name.text());
        list[n.*] = bus;
        defer n.* += 1;
        return n.*;
    }
};
/// Which of the jacks have a cable, one bit each. The side is the first input.
pub const Plugs = packed struct {
    ins: u8 = 0,
    outs: u16 = 0,
    pub fn side(p: Plugs) bool {
        return p.ins & 1 != 0;
    }
    pub fn in(p: Plugs, i: usize) bool {
        return p.ins >> @intCast(i + 1) & 1 != 0;
    }
    pub fn out(p: Plugs, i: usize) bool {
        return p.outs >> @intCast(i) & 1 != 0;
    }
};

/// By how many frames a sound comes out late, as the plug-in says. More than two
/// seconds can only be a mistake.
pub fn latency(frames: f64, rate: f64) u32 {
    return if (frames >= 0 and frames <= 2 * rate) @intFromFloat(@round(frames)) else 0;
}

/// Pointer-free musical context, also used across both worker transports.
pub const Musical = struct {
    bar: f64 = 0,
    number: i32 = 0,
    upper: u16 = 4,
    lower: u16 = 4,
    start: f64 = 0,
    end: f64 = 0,
    start_seconds: f64 = 0,
    end_seconds: f64 = 0,
    delta: f64 = 0,
    recording: bool = false,
    pub fn from(ctx: *const sig.Context) Musical {
        const local_tick = @max(0, ctx.place());
        const bar = ctx.meters.at(@intFromFloat(@floor(local_tick + 0.000001)));
        const meter = @import("../meter.zig").choices[bar.meter];
        const start: f64 = @floatFromInt(ctx.cycle_from);
        const end: f64 = @floatFromInt(ctx.cycle_to);
        const shift: f64 = @floatFromInt(ctx.shift);
        return .{ .bar = @as(f64, @floatFromInt(bar.start)) / 960, .number = std.math.cast(i32, bar.number) orelse std.math.maxInt(i32), .upper = meter.beats, .lower = meter.unit, .delta = ctx.slope * ctx.increment, .recording = ctx.playing and ctx.writes and ctx.takes, .start = start / 960, .end = end / 960, .start_seconds = if (end > start) ctx.secondsTo(start + shift) else 0, .end_seconds = if (end > start) ctx.secondsTo(end + shift) else 0 };
    }
};
/// AU can query these values from its own thread.
const Clock = struct {
    bar: Atomic(f64) = .init(0),
    number: Atomic(i32) = .init(0),
    upper: Atomic(u16) = .init(4),
    lower: Atomic(u16) = .init(4),
    start: Atomic(f64) = .init(0),
    end: Atomic(f64) = .init(0),
    start_seconds: Atomic(f64) = .init(0),
    end_seconds: Atomic(f64) = .init(0),
    delta: Atomic(f64) = .init(0),
    recording: Atomic(bool) = .init(false),
    pub fn set(c: *Clock, m: Musical) void {
        inline for (comptime std.meta.fieldNames(Musical)) |f| @field(c, f).store(@field(m, f), .monotonic);
    }
    pub fn get(c: *const Clock) Musical {
        var m: Musical = undefined;
        inline for (comptime std.meta.fieldNames(Musical)) |f| @field(m, f) = @field(c, f).load(.monotonic);
        return m;
    }
};
/// What the module and the plug-in share while they play.
pub const Desk = struct {
    rate: f64 = 48000,
    /// It may take its time, because it plays for a file.
    offline: bool = false,
    // Audio thread. Some units ask from threads of their own.
    musical: Clock = .{},
    beat: Atomic(f64) = .init(0),
    tempo: Atomic(f64) = .init(120),
    /// How long the song has been going by then.
    second: Atomic(f64) = .init(0),
    playing: Atomic(bool) = .init(false),
    /// The song started, stopped or moved since the last block.
    changed: Atomic(bool) = .init(false),
    // Audio thread.
    input: [2][sig.block]f32 = @splat(@splat(0)),
    /// A second sound that it only listens to.
    side: [2][sig.block]f32 = @splat(@splat(0)),
    output: [2][sig.block]f32 = @splat(@splat(0)),
    more_in: [more_ins][2][sig.block]f32 = @splat(@splat(@splat(0))),
    more_out: [more_outs][2][sig.block]f32 = @splat(@splat(@splat(0))),
    /// What the plug-in plays itself during a block.
    notes: sig.Notes = .{},
    links: [64]Link = undefined,
    linked: usize = 0,
    // Track member identities only while they are sounding, including the
    // return block of their release. Raw MIDI processors have only a channel.
    const Member = midi.Mpe.Member;
    const Link = struct { member: Member, since: u32, until: u32 = std.math.maxInt(u32) };
    pub fn record(d: *Desk, member: Member, on: bool, frame: u32) void {
        if (member.id == 0) return;
        if (on) {
            if (d.linked == d.links.len) return;
            d.links[d.linked] = .{ .member = member, .since = frame };
            d.linked += 1;
        } else for (d.links[0..d.linked]) |*link| {
            if (link.member == member and link.until == std.math.maxInt(u32)) {
                link.until = frame;
                break;
            }
        }
    }
    pub fn finishBlock(d: *Desk) void {
        var kept: usize = 0;
        for (d.links[0..d.linked]) |link| {
            if (link.until != std.math.maxInt(u32)) continue;
            d.links[kept] = .{ .member = link.member, .since = 0 };
            kept += 1;
        }
        d.linked = kept;
    }
    pub fn lookup(d: *const Desk, channel: i16, id: i32, frame: u32) Member {
        if (id < 0 and channel < 0) return .{};
        var found: Member = .{};
        for (d.links[0..d.linked]) |link| {
            if (id >= 0 and link.member.id != id or channel >= 0 and link.member.channel != channel) continue;
            if (link.since <= frame and frame <= link.until) found = link.member;
        }
        return found;
    }
    pub fn sound(d: *Desk, on: bool, pitch: i32, velocity: f64, frame: u32) void {
        d.play(on, pitch, velocity, frame, .{});
    }
    pub fn play(d: *Desk, on: bool, pitch: i32, velocity: f64, frame: u32, member: Member) void {
        if (pitch < 0 or pitch > 127 or !std.math.isFinite(velocity)) return;
        _ = d.notes.push(.{ .frame = @intCast(@min(frame, sig.block - 1)), .on = on, .lane = 0, .drum = false, .pitch = @intCast(pitch), .velocity = if (on or member.id != 0) @intFromFloat(@round(std.math.clamp(velocity, if (on) @as(f64, 1.0 / 127.0) else 0, 1) * 127)) else 0, .member = member });
    }
    /// A wheel, a pedal or a knob that the plug-in itself moves.
    pub fn wheel(d: *Desk, number: u8, v: f32, pitch: ?u7, frame: u32, member: Member) void {
        if (number >= midi.numbers or !std.math.isFinite(v)) return;
        _ = d.notes.turn(.{ .frame = @intCast(@min(frame, sig.block - 1)), .lane = 0, .number = number, .value = v, .pitch = pitch, .member = if (midi.Mpe.Axis.of(number) != null) member else .{} });
    }
    /// What the bytes of a MIDI message say.
    pub fn message(d: *Desk, bytes: [3]u8, frame: u32) void {
        const a = bytes[1] & 127;
        const b = bytes[2] & 127;
        const member = d.lookup(bytes[0] & 15, -1, frame);
        switch (bytes[0] & 0xf0) {
            0x80, 0x90 => d.play(bytes[0] & 0xf0 == 0x90 and b > 0, a, @as(f64, @floatFromInt(b)) / 127, frame, member),
            0xa0 => d.wheel(midi.pressure, fl(b) / 127, @intCast(a), frame, member),
            0xb0 => if (a < 120) d.wheel(a, fl(b) / 127, null, frame, member),
            0xd0 => d.wheel(midi.pressure, fl(a) / 127, null, frame, member),
            0xe0 => d.wheel(midi.bend, @max(-1, (fl(b) * 128 + fl(a) - 8192) / 8191), null, frame, member),
            else => {},
        }
    }
    fn fl(v: u8) f32 {
        return @floatFromInt(v);
    }
    pub fn mono(from: *const [2][sig.block]f32, out: []f32) void {
        for (out, from[0][0..out.len], from[1][0..out.len]) |*x, l, r| x.* = (l + r) * 0.5;
    }
};
/// The values of all settings, which any thread may read.
pub const Values = struct {
    all: []Atomic(f32) = &.{},
    /// Where each setting is, by its id.
    index: std.AutoHashMapUnmanaged(u32, u32) = .empty,
    pub fn init(alloc: std.mem.Allocator, parameters: []const Parameter) !Values {
        var v = Values{ .all = try alloc.alloc(Atomic(f32), parameters.len) };
        errdefer v.deinit(alloc);
        for (v.all) |*x| x.* = .init(0);
        try v.index.ensureTotalCapacity(alloc, @intCast(parameters.len));
        for (parameters, 0..) |*p, i| v.index.putAssumeCapacity(p.id, @intCast(i));
        return v;
    }
    pub fn deinit(v: *Values, alloc: std.mem.Allocator) void {
        alloc.free(v.all);
        v.index.deinit(alloc);
        v.* = .{};
    }
    pub fn get(v: *const Values, i: usize) f32 {
        return v.all[i].load(.monotonic);
    }
    pub fn set(v: *const Values, i: usize, x: f64) void {
        v.all[i].store(@floatCast(x), .monotonic);
    }
    pub fn hear(v: *const Values, id: u32, x: f64) void {
        if (v.index.get(id)) |i| v.set(i, x);
    }
};

const Ref = *anyopaque;
extern fn CFRelease(r: Ref) void;
extern fn CFStringCreateWithCString(alloc: ?Ref, s: [*:0]const u8, encoding: u32) ?Ref;
extern fn CFURLCreateFromFileSystemRepresentation(alloc: ?Ref, path: [*]const u8, len: isize, folder: u8) ?Ref;
extern fn CFBundleCreate(alloc: ?Ref, url: Ref) ?Ref;
extern fn CFBundleLoadExecutable(b: Ref) u8;
extern fn CFBundleGetFunctionPointerForName(b: Ref, name: Ref) ?*const anyopaque;
extern fn CFBundleGetDataPointerForName(b: Ref, name: Ref) ?*const anyopaque;
/// The code of a plug-in. Once it is loaded it stays, because the system cannot
/// forget classes that came with it. Main thread only.
pub const Bundle = struct {
    path: []const u8,
    ref: Ref,
    /// What the format's own way in has returned.
    way: *const anyopaque,

    var known: std.ArrayList(Bundle) = .empty;
    pub fn find(path: []const u8) ?*const anyopaque {
        for (known.items) |*b| if (std.mem.eql(u8, b.path, path)) return b.way;
        return null;
    }
    pub fn keep(b: Ref, path: []const u8, way: *const anyopaque) !void {
        const alloc = std.heap.page_allocator;
        try known.append(alloc, .{ .path = try alloc.dupe(u8, path), .ref = b, .way = way });
    }
    pub fn open(path: []const u8) !Ref {
        const url = CFURLCreateFromFileSystemRepresentation(null, path.ptr, @intCast(path.len), 1) orelse return error.PluginMissing;
        defer CFRelease(url);
        const b = CFBundleCreate(null, url) orelse return error.PluginMissing;
        errdefer CFRelease(b);
        // For another processor, or damaged.
        if (CFBundleLoadExecutable(b) == 0) return error.Plugin;
        return b;
    }
    pub fn close(b: Ref) void {
        CFRelease(b);
    }
    pub fn function(b: Ref, comptime F: type, name: [*:0]const u8) ?*const F {
        const s = CFStringCreateWithCString(null, name, 0x08000100) orelse return null;
        defer CFRelease(s);
        return @ptrCast(@alignCast(CFBundleGetFunctionPointerForName(b, s) orelse return null));
    }
    pub fn data(b: Ref, comptime T: type, name: [*:0]const u8) ?*const T {
        const s = CFStringCreateWithCString(null, name, 0x08000100) orelse return null;
        defer CFRelease(s);
        return @ptrCast(@alignCast(CFBundleGetDataPointerForName(b, s) orelse return null));
    }
};
extern fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern fn access(path: [*:0]const u8, how: c_int) c_int;
/// Where bundles are installed, for one user and for everyone.
pub fn place(buf: []u8, own: bool, clap: bool) ![]u8 {
    const home = if (own) std.mem.span(getenv("HOME") orelse return error.NoHome) else "";
    return std.fmt.bufPrint(buf, "{s}/Library/Audio/Plug-Ins/{s}", .{ home, if (clap) "CLAP" else "VST3" });
}
/// Held for as long as it takes to copy a path, and never by the audio thread.
const Lock = if (@import("builtin").os.tag == .windows) struct {
    inner: std.atomic.Mutex = .unlocked,
    fn take(l: *Lock) void {
        while (!l.inner.tryLock()) std.Thread.yield() catch {};
    }
    fn give(l: *Lock) void {
        l.inner.unlock();
    }
} else struct {
    inner: std.c.pthread_mutex_t = .{},
    fn take(l: *Lock) void {
        _ = std.c.pthread_mutex_lock(&l.inner);
    }
    fn give(l: *Lock) void {
        _ = std.c.pthread_mutex_unlock(&l.inner);
    }
};
/// These come only from this Mac's preferences. A song, preset or scanner
/// cache cannot add a location. Each isolated worker loads its own copy.
const Folders = struct {
    var lock: Lock = .{};
    var paths: [64][1024]u8 = undefined;
    var count: usize = 0;

    /// Copy under the lock. Resolving paths on an external drive can wait.
    fn match(path: []const u8, buf: *[1024]u8) ?[:0]const u8 {
        lock.take();
        defer lock.give();
        for (paths[0..count]) |*p| {
            const folder = std.mem.sliceTo(p, 0);
            if (!inside(path, folder)) continue;
            @memcpy(buf[0 .. folder.len + 1], p[0 .. folder.len + 1]);
            return buf[0..folder.len :0];
        }
        return null;
    }
};
fn inside(path: []const u8, folder: []const u8) bool {
    return path.len > folder.len and path[folder.len] == '/' and std.mem.startsWith(u8, path, folder);
}
fn clean(path: []const u8) bool {
    if (std.mem.findScalar(u8, path, 0) != null) return false;
    var parts = std.mem.tokenizeScalar(u8, path, '/');
    while (parts.next()) |part| if (std.mem.eql(u8, part, "..") or std.mem.eql(u8, part, ".")) return false;
    return true;
}
pub fn approveFolders(places: []const []const u8) !void {
    if (places.len > Folders.paths.len) return error.TooManyPluginFolders;
    for (places) |p| {
        const name = std.mem.trimEnd(u8, p, "/");
        if (!std.fs.path.isAbsolute(name) or name.len >= Folders.paths[0].len or !clean(name))
            return error.InvalidPluginFolder;
    }
    Folders.lock.take();
    defer Folders.lock.give();
    for (places, 0..) |p, i| {
        const name = std.mem.trimEnd(u8, p, "/");
        @memcpy(Folders.paths[i][0..name.len], name);
        Folders.paths[i][name.len] = 0;
    }
    Folders.count = places.len;
}
/// A lexical prefix alone would also accept a link leading outside a folder.
fn custom(path: []const u8, buf: *[1024]u8) ?[]const u8 {
    // The Windows player cannot resolve or load macOS bundles.
    if (@import("builtin").os.tag == .windows) return null;
    var name: [1024]u8 = undefined;
    const root = Folders.match(path, &name) orelse return null;
    const whole = std.fmt.bufPrintSentinel(buf, "{s}", .{path}, 0) catch return null;
    var directory: [1024]u8 = undefined;
    var bundle: [1024]u8 = undefined;
    const prefix = std.mem.span(std.c.realpath(root.ptr, &directory) orelse return null);
    const target = std.mem.span(std.c.realpath(whole.ptr, &bundle) orelse return null);
    return if (inside(target, prefix)) whole else null;
}
/// The bundle that a file from anywhere may ask for. Its code would run, so it
/// has to be where plug-ins are installed. From other places only the name
/// counts, which also finds it on another computer.
pub fn installed(path: []const u8, buf: *[1024]u8) ?[]const u8 {
    const end = std.fs.path.extension(path);
    const clap = std.ascii.eqlIgnoreCase(end, ".clap");
    if (!clap and !std.ascii.eqlIgnoreCase(end, ".vst3")) return null;
    if (!clean(path)) return null;
    var room: [1024]u8 = undefined;
    for ([_]bool{ true, false }) |exact| {
        for ([_]bool{ true, false }) |own| {
            const folder = place(&room, own, clap) catch continue;
            if (exact and !inside(path, folder)) continue;
            const name = if (exact) path[folder.len + 1 ..] else std.fs.path.basename(path);
            const whole = std.fmt.bufPrintSentinel(buf, "{s}/{s}", .{ folder, name }, 0) catch continue;
            if (Bundle.find(whole) != null or access(whole, 0) == 0) return whole;
        }
        if (exact) if (custom(path, buf)) |here| return here;
    }
    return null;
}
/// The size of a plug-in's window in points.
pub const Size = struct { w: f64, h: f64 };
/// The window that a plug-in's view is in, as far as the plug-in is concerned.
pub const Frame = struct {
    context: *anyopaque,
    /// The view wants to be this large.
    resize: *const fn (*anyopaque, Size) void,
};
