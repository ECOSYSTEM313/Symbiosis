//! The shell for Android: a NativeActivity, so there is no Java. Pictures go into the
//! surface of the window, touches come from its queue, and AAudio asks for the sound.
//! Everything besides `fill` and `lost` happens on the main thread.
const std = @import("std");
const control = @import("control");
const Tablet = @import("tablet.zig");
const Network = control.Network;
const c = std.c;
const alloc = std.heap.c_allocator;

const Window = opaque {};
const Queue = opaque {};
const Event = opaque {};
const Looper = opaque {};
const Choreographer = opaque {};
const Stream = opaque {};
const Builder = opaque {};
const Rect = extern struct { left: i32, top: i32, right: i32, bottom: i32 };
const Buffer = extern struct { width: i32, height: i32, stride: i32, format: i32, bits: ?[*]u32, reserved: [6]u32 };
const On = ?*const fn (*Activity) callconv(.c) void;
const OnWindow = ?*const fn (*Activity, *Window) callconv(.c) void;
const OnQueue = ?*const fn (*Activity, *Queue) callconv(.c) void;
const Callbacks = extern struct {
    onStart: On,
    onResume: On,
    onSaveInstanceState: ?*const fn (*Activity, *usize) callconv(.c) ?*anyopaque,
    onPause: On,
    onStop: On,
    onDestroy: On,
    onWindowFocusChanged: ?*const fn (*Activity, c_int) callconv(.c) void,
    onNativeWindowCreated: OnWindow,
    onNativeWindowResized: OnWindow,
    onNativeWindowRedrawNeeded: OnWindow,
    onNativeWindowDestroyed: OnWindow,
    onInputQueueCreated: OnQueue,
    onInputQueueDestroyed: OnQueue,
    onContentRectChanged: ?*const fn (*Activity, *const Rect) callconv(.c) void,
    onConfigurationChanged: On,
    onLowMemory: On,
};
const Activity = extern struct { callbacks: *Callbacks, vm: *anyopaque, env: *anyopaque, clazz: *anyopaque, internal_path: ?[*:0]const u8, external_path: ?[*:0]const u8, sdk: i32, instance: ?*anyopaque, assets: ?*anyopaque, obb_path: ?[*:0]const u8 };

extern fn ANativeActivity_setWindowFlags(*Activity, u32, u32) void;
extern fn ANativeWindow_getWidth(*Window) i32;
extern fn ANativeWindow_getHeight(*Window) i32;
extern fn ANativeWindow_setBuffersGeometry(*Window, i32, i32, i32) i32;
extern fn ANativeWindow_lock(*Window, *Buffer, ?*Rect) i32;
extern fn ANativeWindow_unlockAndPost(*Window) i32;
extern fn ALooper_forThread() ?*Looper;
extern fn AInputQueue_attachLooper(*Queue, *Looper, c_int, ?*const fn (c_int, c_int, ?*anyopaque) callconv(.c) c_int, ?*anyopaque) void;
extern fn AInputQueue_detachLooper(*Queue) void;
extern fn AInputQueue_getEvent(*Queue, *?*Event) i32;
extern fn AInputQueue_preDispatchEvent(*Queue, *Event) i32;
extern fn AInputQueue_finishEvent(*Queue, *Event, c_int) void;
extern fn AInputEvent_getType(*const Event) i32;
extern fn AMotionEvent_getAction(*const Event) i32;
extern fn AMotionEvent_getPointerCount(*const Event) usize;
extern fn AMotionEvent_getPointerId(*const Event, usize) i32;
extern fn AMotionEvent_getX(*const Event, usize) f32;
extern fn AMotionEvent_getY(*const Event, usize) f32;
extern fn AChoreographer_getInstance() ?*Choreographer;
extern fn AChoreographer_postFrameCallback64(*Choreographer, *const fn (i64, ?*anyopaque) callconv(.c) void, ?*anyopaque) void;
extern fn AAudio_createStreamBuilder(*?*Builder) i32;
extern fn AAudioStreamBuilder_setPerformanceMode(*Builder, i32) void;
extern fn AAudioStreamBuilder_setSharingMode(*Builder, i32) void;
extern fn AAudioStreamBuilder_setFormat(*Builder, i32) void;
extern fn AAudioStreamBuilder_setChannelCount(*Builder, i32) void;
extern fn AAudioStreamBuilder_setSampleRate(*Builder, i32) void;
extern fn AAudioStreamBuilder_setDataCallback(*Builder, *const fn (*Stream, ?*anyopaque, *anyopaque, i32) callconv(.c) i32, ?*anyopaque) void;
extern fn AAudioStreamBuilder_setErrorCallback(*Builder, *const fn (*Stream, ?*anyopaque, i32) callconv(.c) void, ?*anyopaque) void;
extern fn AAudioStreamBuilder_openStream(*Builder, *?*Stream) i32;
extern fn AAudioStreamBuilder_delete(*Builder) i32;
extern fn AAudioStream_getSampleRate(*Stream) i32;
extern fn AAudioStream_getFramesPerBurst(*Stream) i32;
extern fn AAudioStream_setBufferSizeInFrames(*Stream, i32) i32;
extern fn AAudioStream_getBufferSizeInFrames(*Stream) i32;
extern fn AAudioStream_requestStart(*Stream) i32;
extern fn AAudioStream_close(*Stream) i32;

var tablet: ?*Tablet = null;
var window: ?*Window = null;
var queue: ?*Queue = null;
var stream: ?*Stream = null;
/// The headphones were pulled, for example. The next picture opens another stream.
var broken: std.atomic.Value(bool) = .init(false);
var pixels: []u32 = &.{};
var columns: u32 = 0;
var rows: u32 = 0;
var beating = false;
var awake = false;
var focused = true;

export fn ANativeActivity_onCreate(a: *Activity, _: ?*anyopaque, _: usize) void {
    a.callbacks.onResume = resumed;
    a.callbacks.onPause = paused;
    a.callbacks.onDestroy = destroyed;
    a.callbacks.onWindowFocusChanged = focus;
    a.callbacks.onNativeWindowCreated = opened;
    a.callbacks.onNativeWindowResized = resized;
    a.callbacks.onNativeWindowDestroyed = closed;
    a.callbacks.onInputQueueCreated = heard;
    a.callbacks.onInputQueueDestroyed = unheard;
    // The screen stays on, and nothing of the system lies over it.
    ANativeActivity_setWindowFlags(a, 0x80 | 0x400, 0);
    // The rate of the device is only known once a stream is open.
    listen() catch {};
    const rate: f64 = if (stream) |s| @floatFromInt(AAudioStream_getSampleRate(s)) else 48000;
    tablet = Tablet.create(alloc, rate, .{ .name = "Android tablet", .id = identity(a), .code = pairing(a) }) catch null;
}
/// Made once, so that computers know this tablet again.
fn identity(a: *Activity) u64 {
    var id: u64 = 0;
    var buf: [512]u8 = undefined;
    const path = std.fmt.bufPrintSentinel(&buf, "{s}/id", .{if (a.internal_path) |p| std.mem.span(p) else "."}, 0) catch return 1;
    const old = c.open(path, .{});
    if (old >= 0) {
        defer _ = c.close(old);
        if (c.read(old, @ptrCast(&id), 8) == 8 and id != 0) return id;
    }
    _ = c.getrandom(@ptrCast(&id), 8, 0);
    const new = c.open(path, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, @as(c_uint, 0o600));
    if (new >= 0) {
        _ = c.write(new, @ptrCast(&id), 8);
        _ = c.close(new);
    }
    return id;
}
/// What a computer has to type before it is listened to. Made once, like the number.
fn pairing(a: *Activity) control.Seal.Code {
    var buf: [512]u8 = undefined;
    const path = std.fmt.bufPrintSentinel(&buf, "{s}/code", .{if (a.internal_path) |p| std.mem.span(p) else "."}, 0) catch "code";
    var typed: [12]u8 = undefined;
    const old = c.open(path, .{});
    if (old >= 0) {
        defer _ = c.close(old);
        if (c.read(old, &typed, typed.len) == typed.len) if (control.Seal.read(&typed)) |code| return code;
    }
    var random: [12]u8 = undefined;
    Network.random(&random);
    const code = control.Seal.make(random);
    const new = c.open(path, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, @as(c_uint, 0o600));
    if (new >= 0) {
        _ = c.write(new, &code, code.len);
        _ = c.close(new);
    }
    return code;
}
fn resumed(_: *Activity) callconv(.c) void {
    awake = true;
    if (stream == null) listen() catch {};
    if (stream) |s| _ = AAudioStream_requestStart(s);
    beat();
}
/// Somebody has another app in front of them. Fingers are gone, and so is the sound.
fn paused(_: *Activity) callconv(.c) void {
    awake = false;
    if (tablet) |t| t.release(Network.now());
    hush();
}
fn focus(_: *Activity, has_focus: c_int) callconv(.c) void {
    focused = has_focus != 0;
    if (!focused) cancelPointers();
}
fn cancelPointers() void {
    if (tablet) |t| t.release(Network.now());
}
fn destroyed(_: *Activity) callconv(.c) void {
    awake = false;
    cancelPointers();
    hush();
    if (tablet) |t| t.destroy();
    tablet = null;
    alloc.free(pixels);
    pixels = &.{};
    columns = 0;
    rows = 0;
}
fn opened(_: *Activity, w: *Window) callconv(.c) void {
    window = w;
    // 8 bits each for red, green, blue and nothing.
    _ = ANativeWindow_setBuffersGeometry(w, 0, 0, 2);
    if (tablet) |t| t.dirty = true;
    beat();
}
fn resized(_: *Activity, _: *Window) callconv(.c) void {
    if (tablet) |t| t.dirty = true;
}
fn closed(_: *Activity, _: *Window) callconv(.c) void {
    cancelPointers();
    window = null;
}
fn heard(_: *Activity, q: *Queue) callconv(.c) void {
    queue = q;
    AInputQueue_attachLooper(q, ALooper_forThread() orelse return, 1, touched, null);
}
fn unheard(_: *Activity, q: *Queue) callconv(.c) void {
    cancelPointers();
    AInputQueue_detachLooper(q);
    queue = null;
}

// ---- Pictures.

/// One call for the next picture at a time.
fn beat() void {
    if (beating or !awake) return;
    AChoreographer_postFrameCallback64(AChoreographer_getInstance() orelse return, frame, null);
    beating = true;
}
fn frame(_: i64, _: ?*anyopaque) callconv(.c) void {
    beating = false;
    beat();
    if (broken.swap(false, .acq_rel)) {
        hush();
        listen() catch {};
        if (stream) |s| _ = AAudioStream_requestStart(s);
    }
    const t = tablet orelse return;
    if (!t.tick(Network.now())) return;
    const w = window orelse return;
    var to: Buffer = undefined;
    if (ANativeWindow_lock(w, &to, null) != 0) return;
    defer _ = ANativeWindow_unlockAndPost(w);
    const width = std.math.cast(u32, to.width) orelse return;
    const height = std.math.cast(u32, to.height) orelse return;
    if (width == 0 or height == 0 or to.stride < to.width) return;
    if (width != columns or height != rows) {
        const new = alloc.alloc(u32, @as(usize, width) * height) catch return;
        alloc.free(pixels);
        pixels = new;
        columns = width;
        rows = height;
        t.release(Network.now());
    }
    t.paint(width, height, pixels);
    const bits = to.bits orelse return;
    for (0..height) |y| {
        const from = pixels[y * width ..][0..width];
        const row = bits[y * @as(usize, @intCast(to.stride)) ..][0..width];
        // Red comes first in memory here.
        for (row, from) |*x, p| x.* = 0xff000000 | (p & 0xff) << 16 | (p & 0xff00) | (p >> 16 & 0xff);
    }
}

// ---- Fingers.

fn touched(_: c_int, _: c_int, _: ?*anyopaque) callconv(.c) c_int {
    const q = queue orelse return 1;
    var event: ?*Event = null;
    while (AInputQueue_getEvent(q, &event) >= 0) {
        const e = event orelse break;
        if (AInputQueue_preDispatchEvent(q, e) != 0) continue;
        const ours = AInputEvent_getType(e) == 2;
        if (ours) motion(e);
        AInputQueue_finishEvent(q, e, @intFromBool(ours));
    }
    return 1;
}
fn motion(e: *const Event) void {
    const t = tablet orelse return;
    if (!awake or !focused or window == null) return;
    const action = AMotionEvent_getAction(e);
    const which: usize = @intCast(action >> 8 & 0xff);
    const count = AMotionEvent_getPointerCount(e);
    const now = Network.now();
    switch (action & 0xff) {
        0, 5 => if (which < count) one(t, e, which, .down, now),
        1, 6 => if (which < count) one(t, e, which, .up, now),
        2 => for (0..count) |i| one(t, e, i, .move, now),
        // The system needs the fingers for itself.
        3 => t.release(now),
        else => {},
    }
}
fn one(t: *Tablet, e: *const Event, i: usize, phase: Tablet.Phase, now: u64) void {
    const id = std.math.cast(usize, AMotionEvent_getPointerId(e, i)) orelse return;
    t.pointer(id + 1, AMotionEvent_getX(e, i), AMotionEvent_getY(e, i), phase, now);
}

// ---- Sound.

fn listen() !void {
    var maker: ?*Builder = null;
    if (AAudio_createStreamBuilder(&maker) != 0) return error.NoSound;
    const b = maker orelse return error.NoSound;
    defer _ = AAudioStreamBuilder_delete(b);
    AAudioStreamBuilder_setPerformanceMode(b, 12);
    AAudioStreamBuilder_setSharingMode(b, 0);
    AAudioStreamBuilder_setFormat(b, 2);
    AAudioStreamBuilder_setChannelCount(b, 2);
    // A second stream has to fit to the rack that there is already.
    if (tablet) |t| AAudioStreamBuilder_setSampleRate(b, @intFromFloat(t.session.engine.rate));
    AAudioStreamBuilder_setDataCallback(b, fill, null);
    AAudioStreamBuilder_setErrorCallback(b, lost, null);
    var s: ?*Stream = null;
    if (AAudioStreamBuilder_openStream(b, &s) != 0) return error.NoSound;
    stream = s;
    // One step plays while the next one is made.
    _ = AAudioStream_setBufferSizeInFrames(s.?, 2 * AAudioStream_getFramesPerBurst(s.?));
}
/// `fill` is not called any more once this returns.
fn hush() void {
    if (stream) |s| _ = AAudioStream_close(s);
    stream = null;
}
fn fill(s: *Stream, _: ?*anyopaque, to: *anyopaque, frames: i32) callconv(.c) i32 {
    const out = @as([*]f32, @ptrCast(@alignCast(to)))[0 .. 2 * @as(usize, @intCast(frames))];
    if (tablet) |t| t.render(out, Network.now(), @intCast(@max(0, AAudioStream_getBufferSizeInFrames(s)))) else @memset(out, 0);
    return 0;
}
/// A thread of the system. The stream may not be closed here.
fn lost(_: *Stream, _: ?*anyopaque, _: i32) callconv(.c) void {
    broken.store(true, .release);
}
