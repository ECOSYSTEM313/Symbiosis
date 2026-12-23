//! The Mac window. AppKit owns events and compositing. Main thread only.
const std = @import("std");
const Ui = @import("ui.zig");
const Screen = @import("screen.zig");
const Session = @import("session.zig");
const Audio = @import("audio.zig");
const Midi = @import("midi.zig");
const Obj = *anyopaque;
const Text = [*:0]const u8;
const Point = extern struct { x: f64, y: f64 };
const Size = extern struct { w: f64, h: f64 };
const Rect = extern struct { origin: Point, size: Size };

extern fn objc_getClass(name: Text) Obj;
extern fn sel_registerName(name: Text) Obj;
extern fn objc_msgSend() void;
extern fn objc_allocateClassPair(base: Obj, name: Text, extra: usize) ?Obj;
extern fn objc_registerClassPair(cls: Obj) void;
extern fn class_addMethod(cls: Obj, sel: Obj, imp: *const anyopaque, encoding: Text) bool;
extern fn CGColorSpaceCreateDeviceRGB() ?Obj;
extern fn CGColorSpaceRelease(space: Obj) void;
extern fn CGBitmapContextCreate(data: *anyopaque, w: usize, h: usize, bits: usize, stride: usize, space: Obj, info: u32) ?Obj;
extern fn CGContextRelease(ctx: Obj) void;
extern fn CGBitmapContextCreateImage(ctx: Obj) ?Obj;
extern fn CGContextDrawImage(ctx: Obj, rect: Rect, image: Obj) void;
extern fn CGContextTranslateCTM(ctx: Obj, x: f64, y: f64) void;
extern fn CGContextScaleCTM(ctx: Obj, x: f64, y: f64) void;
extern fn CGContextSetInterpolationQuality(ctx: Obj, quality: i32) void;
extern fn CGImageRelease(image: Obj) void;

/// Calls a method whose arguments and result have exactly these types.
fn call(comptime R: type, obj: Obj, name: Text, args: anytype) R {
    const s = sel_registerName(name);
    const f = &objc_msgSend;
    return switch (args.len) {
        0 => @as(*const fn (Obj, Obj) callconv(.c) R, @ptrCast(f))(obj, s),
        1 => @as(*const fn (Obj, Obj, @TypeOf(args[0])) callconv(.c) R, @ptrCast(f))(obj, s, args[0]),
        2 => @as(*const fn (Obj, Obj, @TypeOf(args[0]), @TypeOf(args[1])) callconv(.c) R, @ptrCast(f))(obj, s, args[0], args[1]),
        3 => @as(*const fn (Obj, Obj, @TypeOf(args[0]), @TypeOf(args[1]), @TypeOf(args[2])) callconv(.c) R, @ptrCast(f))(obj, s, args[0], args[1], args[2]),
        4 => @as(*const fn (Obj, Obj, @TypeOf(args[0]), @TypeOf(args[1]), @TypeOf(args[2]), @TypeOf(args[3])) callconv(.c) R, @ptrCast(f))(obj, s, args[0], args[1], args[2], args[3]),
        5 => @as(*const fn (Obj, Obj, @TypeOf(args[0]), @TypeOf(args[1]), @TypeOf(args[2]), @TypeOf(args[3]), @TypeOf(args[4])) callconv(.c) R, @ptrCast(f))(obj, s, args[0], args[1], args[2], args[3], args[4]),
        else => comptime unreachable,
    };
}
fn string(s: Text) Obj {
    return call(Obj, objc_getClass("NSString"), "stringWithUTF8String:", .{s});
}

// One window, so its state can live here.
var ui: *Ui = undefined;
var session: *Session = undefined;
var audio: ?*Audio = null;
var view: Obj = undefined;
/// Frames still to draw after the last thing that happened.
var awake: u32 = 1;

pub fn run(alloc: std.mem.Allocator, s: *Session, device: ?*Audio, midi: ?*Midi) !void {
    session = s;
    audio = device;
    ui = try alloc.create(Ui);
    ui.* = .{ .midi = midi };
    defer {
        ui.screen.deinit();
        alloc.destroy(ui);
    }
    if (device == null) ui.status = "No audio output. Connect one and open Symbiosis again.";
    const pool = call(Obj, call(Obj, objc_getClass("NSAutoreleasePool"), "alloc", .{}), "init", .{});
    defer call(void, pool, "drain", .{});
    const app = call(Obj, objc_getClass("NSApplication"), "sharedApplication", .{});
    _ = call(bool, app, "setActivationPolicy:", .{@as(isize, 0)});

    const class = objc_allocateClassPair(objc_getClass("NSView"), "SymbiosisView", 0) orelse return error.Window;
    inline for (.{ .{ "mouseDown:", &down }, .{ "mouseDragged:", &dragged }, .{ "mouseUp:", &up }, .{ "keyDown:", &keyDown }, .{ "scrollWheel:", &wheel }, .{ "refresh:", &refresh }, .{ "windowWillClose:", &closing } }) |m| _ = class_addMethod(class, sel_registerName(m[0]), @ptrCast(m[1]), "v@:@");
    inline for (.{ "acceptsFirstResponder", "isFlipped" }) |name| _ = class_addMethod(class, sel_registerName(name), @ptrCast(&yes), "B@:");
    _ = class_addMethod(class, sel_registerName("acceptsFirstMouse:"), @ptrCast(&yesTo), "B@:@");
    _ = class_addMethod(class, sel_registerName("drawRect:"), @ptrCast(&drawRect), "v@:{CGRect={CGPoint=dd}{CGSize=dd}}");
    objc_registerClassPair(class);

    const frame = Rect{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = Screen.width, .h = Screen.height } };
    view = call(Obj, call(Obj, class, "alloc", .{}), "initWithFrame:", .{frame});
    // Titled, closable, miniaturizable and resizable.
    const window = call(Obj, call(Obj, objc_getClass("NSWindow"), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ frame, @as(usize, 15), @as(usize, 2), false });
    call(void, window, "setReleasedWhenClosed:", .{false});
    call(void, window, "setTitle:", .{string("Symbiosis")});
    call(void, window, "setContentView:", .{view});
    call(void, window, "setContentAspectRatio:", .{frame.size});
    call(void, window, "setContentMinSize:", .{Size{ .w = Screen.width / 2, .h = Screen.height / 2 }});
    call(void, window, "setDelegate:", .{view});
    _ = call(bool, window, "makeFirstResponder:", .{view});
    call(void, window, "center", .{});
    menu(app);
    const timer = call(Obj, objc_getClass("NSTimer"), "scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:", .{ @as(f64, 1.0 / 30.0), view, sel_registerName("refresh:"), @as(?Obj, null), true });
    // Keep drawing while the window is resized or a menu is open.
    call(void, call(Obj, objc_getClass("NSRunLoop"), "currentRunLoop", .{}), "addTimer:forMode:", .{ timer, string("NSEventTrackingRunLoopMode") });
    ui.draw(session);
    call(void, window, "makeKeyAndOrderFront:", .{@as(?Obj, null)});
    call(void, app, "activateIgnoringOtherApps:", .{true});
    call(void, app, "run", .{});
    call(void, timer, "invalidate", .{});
}
fn menu(app: Obj) void {
    const new = struct {
        fn f(class: Text) Obj {
            return call(Obj, objc_getClass(class), "new", .{});
        }
    }.f;
    const bar = new("NSMenu");
    const slot = new("NSMenuItem");
    const items = new("NSMenu");
    // `stop:` leaves the run loop, so the audio device is closed in order.
    const quit = call(Obj, call(Obj, objc_getClass("NSMenuItem"), "alloc", .{}), "initWithTitle:action:keyEquivalent:", .{ string("Quit Symbiosis"), sel_registerName("windowWillClose:"), string("q") });
    call(void, quit, "setTarget:", .{view});
    call(void, items, "addItem:", .{quit});
    call(void, slot, "setSubmenu:", .{items});
    call(void, bar, "addItem:", .{slot});
    call(void, app, "setMainMenu:", .{bar});
}
fn closing(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    const app = call(Obj, objc_getClass("NSApplication"), "sharedApplication", .{});
    call(void, app, "stop:", .{@as(?Obj, null)});
}
fn location(event: Obj) [2]i32 {
    const at = call(Point, view, "convertPoint:fromView:", .{ call(Point, event, "locationInWindow", .{}), @as(?Obj, null) });
    const k = Screen.width / call(Rect, view, "bounds", .{}).size.w;
    return .{ @intFromFloat(at.x * k), @intFromFloat(at.y * k) };
}
fn down(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    const at = location(event);
    ui.down(session, at[0], at[1], @intCast(@max(1, call(isize, event, "clickCount", .{}))));
    awake = 3;
}
fn dragged(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    const at = location(event);
    ui.move(session, at[0], at[1]);
    awake = 3;
}
fn up(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    const at = location(event);
    ui.up(session, at[0], at[1]);
    awake = 3;
}
fn wheel(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    // A mouse with a plain wheel counts in lines instead of points.
    const k: f64 = if (call(bool, event, "hasPreciseScrollingDeltas", .{})) 1 else 12;
    const dx = call(f64, event, "scrollingDeltaX", .{}) * k;
    const dy = call(f64, event, "scrollingDeltaY", .{}) * k;
    ui.wheel(session, location(event)[1], @intFromFloat(-dx), @intFromFloat(-dy));
    awake = 3;
}
fn keyDown(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    if (call(bool, event, "isARepeat", .{})) return;
    const text = call(Obj, event, "charactersIgnoringModifiers", .{});
    if (call(usize, text, "length", .{}) == 0) return;
    awake = 3;
    _ = Ui.key(session, call(u16, text, "characterAtIndex:", .{@as(usize, 0)}));
}
fn yes(_: Obj, _: Obj) callconv(.c) bool {
    return true;
}
fn yesTo(_: Obj, _: Obj, _: ?Obj) callconv(.c) bool {
    return true;
}
fn refresh(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    session.engine.collect();
    if (audio) |a| {
        const now = @as(f32, @floatFromInt(a.load.swap(0, .monotonic))) / 1000;
        ui.load = @max(now, ui.load * 0.97);
    }
    if (session.collect()) awake = 3;
    if (ui.midi) |m| if (m.stale) {
        m.scan();
        awake = 3;
    };
    if (session.busy()) awake = 3;
    if (awake == 0) return;
    awake -= 1;
    ui.draw(session);
    call(void, view, "setNeedsDisplay:", .{true});
}
fn drawRect(obj: Obj, _: Obj, _: Rect) callconv(.c) void {
    if (ui.screen.pixels.len == 0) return;
    const rgb = CGColorSpaceCreateDeviceRGB() orelse return;
    defer CGColorSpaceRelease(rgb);
    // 32-bit little endian, first byte unused.
    const bitmap = CGBitmapContextCreate(ui.screen.pixels.ptr, Screen.columns, Screen.rows, 8, Screen.columns * 4, rgb, 0x2006) orelse return;
    defer CGContextRelease(bitmap);
    const image = CGBitmapContextCreateImage(bitmap) orelse return;
    defer CGImageRelease(image);
    const context = call(Obj, call(?Obj, objc_getClass("NSGraphicsContext"), "currentContext", .{}) orelse return, "CGContext", .{});
    const bounds = call(Rect, obj, "bounds", .{});
    // The view counts down from the top and Core Graphics counts up.
    CGContextTranslateCTM(context, 0, bounds.size.h);
    CGContextScaleCTM(context, 1, -1);
    CGContextSetInterpolationQuality(context, 3);
    CGContextDrawImage(context, bounds, image);
}
