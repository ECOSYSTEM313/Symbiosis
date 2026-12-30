//! The shell for iPad and iPhone, and for the same app in a window of a Mac (Mac
//! Catalyst). UIKit is called through the runtime of Objective-C, as AppKit is in the
//! window of the Mac. The sound goes through the unit of the system that is closest to
//! the hardware.
const std = @import("std");
const control = @import("control");
const cocoa = @import("../app/cocoa.zig");
const Tablet = @import("tablet.zig");
const Network = control.Network;
const Obj = cocoa.Obj;
const Text = cocoa.Text;
const Rect = cocoa.Rect;
const Point = cocoa.Point;
const call = cocoa.call;
const string = cocoa.string;
const class = cocoa.objc_getClass;
const sel = cocoa.sel_registerName;
const alloc = std.heap.c_allocator;

extern fn UIApplicationMain(c_int, ?*anyopaque, ?Obj, ?Obj) c_int;
extern fn objc_allocateClassPair(Obj, Text, usize) ?Obj;
extern fn objc_registerClassPair(Obj) void;
extern fn class_addMethod(Obj, Obj, *const anyopaque, Text) bool;
extern fn objc_getProtocol(Text) ?Obj;
extern fn class_addProtocol(Obj, Obj) bool;
extern fn CGColorSpaceCreateDeviceRGB() Obj;
extern fn CGBitmapContextCreate(?*anyopaque, usize, usize, usize, usize, Obj, u32) ?Obj;
extern fn CGBitmapContextCreateImage(Obj) ?Obj;
extern fn CGContextRelease(Obj) void;
extern fn CGImageRelease(Obj) void;
/// The very object. One with the same letters is another mode, which never runs.
extern const kCFRunLoopCommonModes: Obj;
extern "c" fn arc4random_buf(*anyopaque, usize) void;

const Insets = extern struct { top: f64, left: f64, bottom: f64, right: f64 };

/// One app, one window. Only the main thread comes here, besides `Sound.fill`.
var tablet: ?*Tablet = null;
var window: ?Obj = null;
var pad: ?Obj = null;
var glass: ?Obj = null;
var space: ?Obj = null;
var pixels: []u32 = &.{};
var columns: u32 = 0;
var rows: u32 = 0;
/// The part of the window without rounded corners and cameras, and pixels per point.
var area: Rect = .{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = 0, .h = 0 } };
var scale: f64 = 1;
var sound: Sound = .{};

pub fn main() void {
    make("SymbiosisApp", "UIResponder", "UIApplicationDelegate", .{
        .{ "application:didFinishLaunchingWithOptions:", &launched, "B@:@@" },
        .{ "interrupted:", &interrupted, "v@:@" },
    });
    make("SymbiosisScene", "UIResponder", "UIWindowSceneDelegate", .{
        .{ "scene:willConnectToSession:options:", &connected, "v@:@@@" },
        .{ "sceneDidBecomeActive:", &active, "v@:@" },
        .{ "sceneWillResignActive:", &resigned, "v@:@" },
    });
    make("SymbiosisPad", "UIView", null, .{
        .{ "layoutSubviews", &laidOut, "v@:" },
        .{ "safeAreaInsetsDidChange", &laidOut, "v@:" },
        .{ "touchesBegan:withEvent:", &began, "v@:@@" },
        .{ "touchesMoved:withEvent:", &moved, "v@:@@" },
        .{ "touchesEnded:withEvent:", &ended, "v@:@@" },
        .{ "touchesCancelled:withEvent:", &ended, "v@:@@" },
        .{ "tick:", &tick, "v@:@" },
        .{ "beat:", &beat, "v@:@" },
    });
    make("SymbiosisRoom", "UIViewController", null, .{
        .{ "prefersStatusBarHidden", &yes, "B@:" },
        .{ "prefersHomeIndicatorAutoHidden", &no, "B@:" },
        // A slide from the edge belongs to the keys first.
        .{ "preferredScreenEdgesDeferringSystemGestures", &edges, "Q@:" },
    });
    std.process.exit(@truncate(@as(c_uint, @bitCast(UIApplicationMain(0, null, null, string("SymbiosisApp"))))));
}
fn make(comptime name: Text, comptime base: Text, comptime protocol: ?Text, comptime methods: anytype) void {
    const c = objc_allocateClassPair(class(base), name, 0) orelse return;
    inline for (methods) |m| _ = class_addMethod(c, sel(m[0]), @ptrCast(m[1]), m[2]);
    if (protocol) |p| if (objc_getProtocol(p)) |x| {
        _ = class_addProtocol(c, x);
    };
    objc_registerClassPair(c);
}
fn yes(_: Obj, _: Obj) callconv(.c) bool {
    return true;
}
fn no(_: Obj, _: Obj) callconv(.c) bool {
    return false;
}
fn edges(_: Obj, _: Obj) callconv(.c) usize {
    return 15;
}

fn launched(self: Obj, _: Obj, app: Obj, _: ?Obj) callconv(.c) bool {
    // An instrument that nobody touches for a while is still on stage.
    call(void, app, "setIdleTimerDisabled:", .{true});
    sound.prepare();
    tablet = Tablet.create(alloc, sound.rate, .{ .name = deviceName(), .id = identity(), .code = pairing(), .local = std.c.getenv("SYMBIOSIS_LOCAL") != null }) catch return false;
    sound.start();
    const center = call(Obj, class("NSNotificationCenter"), "defaultCenter", .{});
    for ([_]Text{ "AVAudioSessionInterruptionNotification", "AVAudioSessionMediaServicesWereResetNotification" }) |name|
        call(void, center, "addObserver:selector:name:object:", .{ self, sel("interrupted:"), string(name), @as(?Obj, null) });
    return true;
}
fn deviceName() []const u8 {
    const name = call(?Obj, call(Obj, class("UIDevice"), "currentDevice", .{}), "name", .{}) orelse return "Tablet";
    return std.mem.span(call(Text, name, "UTF8String", .{}));
}
/// Made once, so that computers know this tablet again.
fn identity() u64 {
    const store = call(Obj, class("NSUserDefaults"), "standardUserDefaults", .{});
    const key = string("SymbiosisId");
    if (call(?Obj, store, "stringForKey:", .{key})) |s| if (std.fmt.parseInt(u64, std.mem.span(call(Text, s, "UTF8String", .{})), 16) catch null) |id| return id;
    var id: u64 = 0;
    arc4random_buf(&id, 8);
    var buf: [17]u8 = undefined;
    call(void, store, "setObject:forKey:", .{ string(std.fmt.bufPrintSentinel(&buf, "{x}", .{id}, 0) catch unreachable), key });
    return id;
}
/// What a computer has to type before it is listened to. Made once, like the number.
fn pairing() control.Seal.Code {
    const store = call(Obj, class("NSUserDefaults"), "standardUserDefaults", .{});
    const key = string("SymbiosisCode");
    if (call(?Obj, store, "stringForKey:", .{key})) |s| if (control.Seal.read(std.mem.span(call(Text, s, "UTF8String", .{})))) |code| return code;
    var random: [12]u8 = undefined;
    arc4random_buf(&random, random.len);
    const code = control.Seal.make(random);
    var buf: [15]u8 = undefined;
    call(void, store, "setObject:forKey:", .{ string(std.fmt.bufPrintSentinel(&buf, "{s}", .{control.Seal.show(code)}, 0) catch unreachable), key });
    return code;
}
fn connected(self: Obj, _: Obj, scene: Obj, _: Obj, _: Obj) callconv(.c) void {
    const w = call(Obj, call(Obj, class("UIWindow"), "alloc", .{}), "initWithWindowScene:", .{scene});
    const room = call(Obj, class("SymbiosisRoom"), "new", .{});
    const view = call(Obj, class("SymbiosisPad"), "new", .{});
    call(void, view, "setMultipleTouchEnabled:", .{true});
    call(void, view, "setBackgroundColor:", .{call(Obj, class("UIColor"), "blackColor", .{})});
    const layer = call(Obj, class("CALayer"), "new", .{});
    call(void, call(Obj, view, "layer", .{}), "addSublayer:", .{layer});
    glass = layer;
    pad = view;
    call(void, room, "setView:", .{view});
    call(void, w, "setRootViewController:", .{room});
    call(void, w, "makeKeyAndVisible", .{});
    window = w;
    const link = call(Obj, class("CADisplayLink"), "displayLinkWithTarget:selector:", .{ view, sel("tick:") });
    call(void, link, "addToRunLoop:forMode:", .{ call(Obj, class("NSRunLoop"), "mainRunLoop", .{}), kCFRunLoopCommonModes });
    // Nobody asks for pictures of a covered window, or of an app in the background that
    // plays on. Computers still want an answer.
    _ = call(Obj, class("NSTimer"), "scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:", .{ @as(f64, 0.1), view, sel("beat:"), @as(?Obj, null), true });
    _ = self;
}
fn beat(_: Obj, _: Obj, _: Obj) callconv(.c) void {
    if (tablet) |t| _ = t.tick(Network.now());
}
fn active(_: Obj, _: Obj, _: Obj) callconv(.c) void {
    sound.start();
    if (tablet) |t| t.dirty = true;
}
/// The sound goes on, but no finger does.
fn resigned(_: Obj, _: Obj, _: Obj) callconv(.c) void {
    if (tablet) |t| t.release(Network.now());
}
fn interrupted(_: Obj, _: Obj, note: Obj) callconv(.c) void {
    const about = call(?Obj, note, "userInfo", .{});
    const kind = if (about) |a| call(?Obj, a, "objectForKey:", .{string("AVAudioSessionInterruptionTypeKey")}) else null;
    // 1 is the beginning of a call, for example, and the system has stopped us by then.
    if (kind) |k| if (call(usize, k, "unsignedIntegerValue", .{}) == 1) return sound.stop();
    sound.stop();
    sound.start();
}

fn laidOut(self: Obj, _: Obj) callconv(.c) void {
    const all = call(Rect, self, "bounds", .{});
    const i = call(Insets, self, "safeAreaInsets", .{});
    area = .{ .origin = .{ .x = i.left, .y = i.top }, .size = .{ .w = @max(0, all.size.w - i.left - i.right), .h = @max(0, all.size.h - i.top - i.bottom) } };
    const screen = call(Obj, class("UIScreen"), "mainScreen", .{});
    // More than two pixels for a point is finer than this surface is drawn.
    scale = std.math.clamp(call(f64, screen, "scale", .{}), 1, 2);
    if (tablet) |t| t.dirty = true;
}
fn tick(_: Obj, _: Obj, _: Obj) callconv(.c) void {
    const t = tablet orelse return;
    const layer = glass orelse return;
    if (!t.tick(Network.now())) return;
    const w: u32 = @intFromFloat(area.size.w * scale);
    const h: u32 = @intFromFloat(area.size.h * scale);
    if (w == 0 or h == 0 or w > 8192 or h > 8192) return;
    if (w != columns or h != rows) {
        const new = alloc.alloc(u32, @as(usize, w) * h) catch return;
        alloc.free(pixels);
        pixels = new;
        columns = w;
        rows = h;
        // The places of all fingers were those of another size.
        t.release(Network.now());
    }
    t.paint(w, h, pixels);
    if (space == null) space = CGColorSpaceCreateDeviceRGB();
    // 32 bits, the highest eight unused, lowest byte first.
    const to = CGBitmapContextCreate(pixels.ptr, w, h, 8, @as(usize, w) * 4, space.?, 6 | 2 << 12) orelse return;
    defer CGContextRelease(to);
    const image = CGBitmapContextCreateImage(to) orelse return;
    defer CGImageRelease(image);
    const change = class("CATransaction");
    call(void, change, "begin", .{});
    call(void, change, "setDisableActions:", .{true});
    call(void, layer, "setFrame:", .{area});
    call(void, layer, "setContents:", .{image});
    call(void, change, "commit", .{});
}

fn began(self: Obj, _: Obj, touches: Obj, _: ?Obj) callconv(.c) void {
    each(self, touches, .down);
}
fn moved(self: Obj, _: Obj, touches: Obj, _: ?Obj) callconv(.c) void {
    each(self, touches, .move);
}
fn ended(self: Obj, _: Obj, touches: Obj, _: ?Obj) callconv(.c) void {
    each(self, touches, .up);
}
fn each(self: Obj, touches: Obj, phase: Tablet.Phase) void {
    const t = tablet orelse return;
    const all = call(Obj, touches, "allObjects", .{});
    for (0..call(usize, all, "count", .{})) |i| {
        const x = call(Obj, all, "objectAtIndex:", .{i});
        const at = call(Point, x, "locationInView:", .{self});
        // The same object for as long as the finger is down.
        t.touch(@intFromPtr(x), place(at.x - area.origin.x, columns), place(at.y - area.origin.y, rows), phase, Network.now());
    }
}
fn place(points: f64, most: u32) u32 {
    return @intFromFloat(std.math.clamp(points * scale, 0, @as(f64, @floatFromInt(most -| 1))));
}

/// The output of the system. Its functions are looked up in their own library, because
/// this program has stand-ins of the same names for the plug-ins of a Mac.
const Sound = struct {
    rate: f64 = 48000,
    late: std.atomic.Value(u32) = .init(0),
    unit: ?Obj = null,
    on: bool = false,

    const Kind = extern struct { type: u32 = code("auou"), sub: u32 = code("rioc"), maker: u32 = code("appl"), flags: u32 = 0, mask: u32 = 0 };
    const Format = extern struct { rate: f64, id: u32 = code("lpcm"), flags: u32 = 1 | 8, packet_bytes: u32 = 8, packet_frames: u32 = 1, frame_bytes: u32 = 8, channels: u32 = 2, bits: u32 = 32, unused: u32 = 0 };
    const Buffers = extern struct { count: u32, channels: u32, bytes: u32, data: ?[*]f32 };
    const Render = extern struct { f: *const fn (?*anyopaque, *u32, *const anyopaque, u32, u32, *Buffers) callconv(.c) i32, context: ?*anyopaque };
    fn code(comptime s: *const [4]u8) u32 {
        return std.mem.readInt(u32, s, .big);
    }
    fn look(comptime F: type, name: Text) ?F {
        const lib = std.c.dlopen("/System/Library/Frameworks/AudioToolbox.framework/AudioToolbox", .{ .LAZY = true }) orelse return null;
        return @ptrCast(@alignCast(std.c.dlsym(lib, name) orelse return null));
    }
    fn session() Obj {
        return call(Obj, class("AVAudioSession"), "sharedInstance", .{});
    }
    /// Before the rack is made, since it needs to know the rate.
    fn prepare(x: *Sound) void {
        const s = session();
        const none: ?*?Obj = null;
        // It is heard with the switch on silent, and goes on in the background.
        _ = call(bool, s, "setCategory:error:", .{ string("AVAudioSessionCategoryPlayback"), none });
        _ = call(bool, s, "setPreferredSampleRate:error:", .{ @as(f64, 48000), none });
        _ = call(bool, s, "setPreferredIOBufferDuration:error:", .{ @as(f64, 0.005), none });
        _ = call(bool, s, "setActive:error:", .{ true, none });
        const rate = call(f64, s, "sampleRate", .{});
        if (rate >= 8000 and rate <= 192000) x.rate = rate;
    }
    fn start(x: *Sound) void {
        if (x.on or tablet == null) return;
        const none: ?*?Obj = null;
        _ = call(bool, session(), "setActive:error:", .{ true, none });
        if (x.unit == null) x.open() catch return;
        const f = look(*const fn (Obj) callconv(.c) i32, "AudioOutputUnitStart") orelse return;
        x.on = f(x.unit.?) == 0;
        const later = call(f64, session(), "outputLatency", .{}) + call(f64, session(), "IOBufferDuration", .{});
        if (later > 0 and later < 1) x.late.store(@intFromFloat(later * x.rate), .monotonic);
    }
    /// Until the next `start`, `fill` is not called any more.
    fn stop(x: *Sound) void {
        const u = x.unit orelse return;
        if (look(*const fn (Obj) callconv(.c) i32, "AudioOutputUnitStop")) |f| _ = f(u);
        if (look(*const fn (Obj) callconv(.c) i32, "AudioComponentInstanceDispose")) |f| _ = f(u);
        x.unit = null;
        x.on = false;
    }
    fn open(x: *Sound) !void {
        const find = look(*const fn (?Obj, *const Kind) callconv(.c) ?Obj, "AudioComponentFindNext") orelse return error.NoSound;
        const new = look(*const fn (Obj, *?Obj) callconv(.c) i32, "AudioComponentInstanceNew") orelse return error.NoSound;
        const set = look(*const fn (Obj, u32, u32, u32, *const anyopaque, u32) callconv(.c) i32, "AudioUnitSetProperty") orelse return error.NoSound;
        const ready = look(*const fn (Obj) callconv(.c) i32, "AudioUnitInitialize") orelse return error.NoSound;
        var unit: ?Obj = null;
        if (new(find(null, &.{}) orelse return error.NoSound, &unit) != 0) return error.NoSound;
        x.unit = unit;
        errdefer x.stop();
        const most: u32 = 4096;
        // The format of what goes in, the longest step with a dark screen, and who fills it.
        const format = Format{ .rate = x.rate };
        const render = Render{ .f = fill, .context = x };
        if (set(unit.?, 8, 1, 0, &format, @sizeOf(Format)) != 0 or
            set(unit.?, 14, 0, 0, &most, 4) != 0 or
            set(unit.?, 23, 1, 0, &render, @sizeOf(Render)) != 0 or
            ready(unit.?) != 0) return error.NoSound;
    }
    fn fill(context: ?*anyopaque, _: *u32, _: *const anyopaque, _: u32, frames: u32, to: *Buffers) callconv(.c) i32 {
        const x: *Sound = @ptrCast(@alignCast(context.?));
        const out = (to.data orelse return 0)[0..@min(2 * frames, to.bytes / 4)];
        if (tablet) |t| t.render(out, Network.now(), x.late.load(.monotonic)) else @memset(out, 0);
        return 0;
    }
};
