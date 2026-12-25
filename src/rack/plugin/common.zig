//! What an Audio Unit, a CLAP and a VST3 have in common.
const std = @import("std");
const sig = @import("../signal.zig");
const Label = @import("../label.zig");
const Atomic = std.atomic.Value;

/// A setting of a plug-in that a knob can turn.
pub const Parameter = struct {
    id: u32,
    min: f32 = 0,
    max: f32 = 1,
    log: bool = false,
    /// Steps from one end to the other, or 0 if it moves freely.
    steps: u32 = 0,
    name: Label = .{},
    /// Positions of a knob.
    pub const full = 1000;
    pub fn at(p: *const Parameter, f: f32) f32 {
        const n: f32 = @floatFromInt(p.steps);
        const x = if (p.steps > 0) @round(f * n) / n else f;
        return if (p.log) p.min * std.math.pow(f32, p.max / p.min, x) else p.min + x * (p.max - p.min);
    }
    /// As a position of the knob.
    pub fn knob(p: *const Parameter, v: f32) i32 {
        if (!std.math.isFinite(v)) return 0;
        const f = if (p.log) @log(@max(v, p.min) / p.min) / @log(p.max / p.min) else (v - p.min) / (p.max - p.min);
        return @intFromFloat(@round(std.math.clamp(f, 0, 1) * full));
    }
};

/// By how many frames a sound comes out late, as the plug-in says. More than two
/// seconds can only be a mistake.
pub fn latency(frames: f64, rate: f64) u32 {
    return if (frames >= 0 and frames <= 2 * rate) @intFromFloat(@round(frames)) else 0;
}

/// What the module and the plug-in share while they play.
pub const Desk = struct {
    rate: f64 = 48000,
    /// It may take its time, because it plays for a file.
    offline: bool = false,
    // Audio thread. Some units ask from threads of their own.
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
    /// What the plug-in plays itself during a block.
    notes: sig.Notes = .{},
    pub fn sound(d: *Desk, on: bool, pitch: i32, velocity: f64, frame: u32) void {
        if (pitch < 0 or pitch > 127) return;
        _ = d.notes.push(.{ .frame = @intCast(@min(frame, sig.block - 1)), .on = on, .lane = 0, .drum = false, .pitch = @intCast(pitch), .velocity = if (on) @intFromFloat(@round(std.math.clamp(velocity, 1.0 / 127.0, 1) * 127)) else 0 });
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
/// The bundle that a file from anywhere may ask for. Its code would run, so it
/// has to be where plug-ins are installed. From other places only the name
/// counts, which also finds it on another computer.
pub fn installed(path: []const u8, buf: *[1024]u8) ?[]const u8 {
    const end = std.fs.path.extension(path);
    const clap = std.ascii.eqlIgnoreCase(end, ".clap");
    if (!clap and !std.ascii.eqlIgnoreCase(end, ".vst3")) return null;
    var room: [1024]u8 = undefined;
    for ([_]bool{ true, false }) |inside| for ([_]bool{ true, false }) |own| {
        const folder = place(&room, own, clap) catch continue;
        const rest = if (inside) blk: {
            if (!std.mem.startsWith(u8, path, folder) or path.len == folder.len or path[folder.len] != '/') continue;
            var parts = std.mem.tokenizeScalar(u8, path[folder.len..], '/');
            while (parts.next()) |x| if (std.mem.eql(u8, x, "..")) break :blk null;
            break :blk path[folder.len + 1 ..];
        } else std.fs.path.basename(path);
        const name = rest orelse continue;
        const whole = std.fmt.bufPrintSentinel(buf, "{s}/{s}", .{ folder, name }, 0) catch continue;
        if (Bundle.find(whole) != null or access(whole, 0) == 0) return whole;
    };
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
