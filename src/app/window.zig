//! The Mac window. AppKit owns events and compositing. Main thread only.
const std = @import("std");
const Ui = @import("ui.zig");
const Screen = @import("screen.zig");
const Session = @import("session.zig");
const Audio = @import("audio.zig");
const Midi = @import("midi.zig");
const Project = @import("project.zig");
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
var window: Obj = undefined;
var io: std.Io = undefined;
var gpa: std.mem.Allocator = undefined;
/// The file of the project, and its contents as they were last saved.
var path: ?[:0]u8 = null;
var saved: []u8 = &.{};
/// Frames still to draw after the last thing that happened.
var awake: u32 = 1;

pub fn run(system: std.Io, alloc: std.mem.Allocator, s: *Session, device: ?*Audio, midi: ?*Midi, file: ?[]const u8) !void {
    io = system;
    gpa = alloc;
    saved = try Project.write(alloc, s);
    defer {
        alloc.free(saved);
        if (path) |p| alloc.free(p);
    }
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
    inline for (.{ .{ "mouseDown:", &down }, .{ "mouseDragged:", &dragged }, .{ "mouseUp:", &up }, .{ "keyDown:", &keyDown }, .{ "scrollWheel:", &wheel }, .{ "refresh:", &refresh }, .{ "quit:", &quit }, .{ "newProject:", &newProject }, .{ "openProject:", &openProject }, .{ "saveProject:", &saveProject }, .{ "saveProjectAs:", &saveProjectAs } }) |m| _ = class_addMethod(class, sel_registerName(m[0]), @ptrCast(m[1]), "v@:@");
    inline for (.{ "acceptsFirstResponder", "isFlipped" }) |name| _ = class_addMethod(class, sel_registerName(name), @ptrCast(&yes), "B@:");
    _ = class_addMethod(class, sel_registerName("acceptsFirstMouse:"), @ptrCast(&yesTo), "B@:@");
    _ = class_addMethod(class, sel_registerName("windowShouldClose:"), @ptrCast(&shouldClose), "B@:@");
    _ = class_addMethod(class, sel_registerName("applicationShouldTerminate:"), @ptrCast(&shouldTerminate), "Q@:@");
    _ = class_addMethod(class, sel_registerName("drawRect:"), @ptrCast(&drawRect), "v@:{CGRect={CGPoint=dd}{CGSize=dd}}");
    objc_registerClassPair(class);

    const frame = Rect{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = Screen.width, .h = Screen.height } };
    view = call(Obj, call(Obj, class, "alloc", .{}), "initWithFrame:", .{frame});
    // Titled, closable, miniaturizable and resizable.
    window = call(Obj, call(Obj, objc_getClass("NSWindow"), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ frame, @as(usize, 15), @as(usize, 2), false });
    call(void, window, "setReleasedWhenClosed:", .{false});
    call(void, window, "setTitle:", .{string("Symbiosis")});
    call(void, window, "setContentView:", .{view});
    call(void, window, "setContentAspectRatio:", .{frame.size});
    call(void, window, "setContentMinSize:", .{Size{ .w = Screen.width / 2, .h = Screen.height / 2 }});
    call(void, window, "setDelegate:", .{view});
    call(void, app, "setDelegate:", .{view});
    _ = call(bool, window, "makeFirstResponder:", .{view});
    call(void, window, "center", .{});
    menu(app);
    if (file) |f| open(f);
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
    const Item = struct { title: Text, action: Text, key: Text };
    for ([_]Text{ "Symbiosis", "File" }, [_][]const Item{
        &.{.{ .title = "Quit Symbiosis", .action = "quit:", .key = "q" }},
        // A capital letter means that Shift is held as well.
        &.{ .{ .title = "New", .action = "newProject:", .key = "n" }, .{ .title = "Open…", .action = "openProject:", .key = "o" }, .{ .title = "Save", .action = "saveProject:", .key = "s" }, .{ .title = "Save As…", .action = "saveProjectAs:", .key = "S" } },
    }) |title, items| {
        const slot = new("NSMenuItem");
        const list = call(Obj, call(Obj, objc_getClass("NSMenu"), "alloc", .{}), "initWithTitle:", .{string(title)});
        for (items) |i| {
            const item = call(Obj, call(Obj, objc_getClass("NSMenuItem"), "alloc", .{}), "initWithTitle:action:keyEquivalent:", .{ string(i.title), sel_registerName(i.action), string(i.key) });
            call(void, item, "setTarget:", .{view});
            call(void, list, "addItem:", .{item});
        }
        call(void, slot, "setSubmenu:", .{list});
        call(void, bar, "addItem:", .{slot});
    }
    call(void, app, "setMainMenu:", .{bar});
}
/// Leaves the run loop, so that the audio device is closed in order.
fn leave() bool {
    if (!settled()) return false;
    call(void, call(Obj, objc_getClass("NSApplication"), "sharedApplication", .{}), "stop:", .{@as(?Obj, null)});
    return true;
}
fn quit(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (leave()) call(void, window, "orderOut:", .{@as(?Obj, null)});
}
fn shouldClose(_: Obj, _: Obj, _: ?Obj) callconv(.c) bool {
    return leave();
}
/// From the Dock. The answer is no, because we leave by ourselves.
fn shouldTerminate(_: Obj, _: Obj, _: ?Obj) callconv(.c) usize {
    _ = leave();
    return 0;
}

const Answer = enum { first, second, third };
fn ask(title: Text, text: Text, buttons: []const Text) Answer {
    const alert = call(Obj, objc_getClass("NSAlert"), "new", .{});
    defer call(void, alert, "release", .{});
    call(void, alert, "setMessageText:", .{string(title)});
    call(void, alert, "setInformativeText:", .{string(text)});
    for (buttons) |b| _ = call(Obj, alert, "addButtonWithTitle:", .{string(b)});
    return switch (call(isize, alert, "runModal", .{})) {
        1000 => .first,
        1001 => .second,
        else => .third,
    };
}
fn complain(title: Text, e: anyerror) void {
    _ = ask(title, Project.explain(e), &.{"OK"});
}
/// Whether the project may be left: it is saved, or nobody wants it.
fn settled() bool {
    const now = Project.write(gpa, session) catch return false;
    defer gpa.free(now);
    if (std.mem.eql(u8, now, saved)) return true;
    return switch (ask("Save the changes to this project?", "They are lost otherwise.", &.{ "Save", "Cancel", "Don't Save" })) {
        .first => store(false),
        .second => false,
        .third => true,
    };
}
/// The path that a panel ends with, which the caller frees.
fn choose(panel: Obj) ?[:0]u8 {
    const types = call(Obj, objc_getClass("NSArray"), "arrayWithObject:", .{string(Project.extension)});
    call(void, panel, "setAllowedFileTypes:", .{types});
    if (call(isize, panel, "runModal", .{}) != 1) return null;
    const url = call(?Obj, panel, "URL", .{}) orelse return null;
    const name = call(?Obj, url, "path", .{}) orelse return null;
    return gpa.dupeSentinel(u8, std.mem.span(call(Text, name, "UTF8String", .{})), 0) catch null;
}
/// Null if it has no file yet.
fn rename(to: ?[:0]u8) void {
    if (path) |p| gpa.free(p);
    path = to;
    const name = if (to) |p| string(p) else string("Symbiosis");
    call(void, window, "setTitle:", .{call(Obj, call(Obj, name, "lastPathComponent", .{}), "stringByDeletingPathExtension", .{})});
}
fn store(elsewhere: bool) bool {
    var to = if (elsewhere) null else path;
    if (to == null) {
        const panel = call(Obj, objc_getClass("NSSavePanel"), "savePanel", .{});
        call(void, panel, "setNameFieldStringValue:", .{string("Untitled")});
        to = choose(panel) orelse return false;
    }
    const chosen = to.?.ptr != if (path) |p| p.ptr else null;
    write(to.?) catch |e| {
        if (chosen) gpa.free(to.?);
        complain("The project was not saved.", e);
        return false;
    };
    if (chosen) rename(to);
    return true;
}
fn write(to: []const u8) !void {
    const text = try Project.write(gpa, session);
    errdefer gpa.free(text);
    try Project.save(io, gpa, to, text);
    gpa.free(saved);
    saved = text;
}
fn begin(fresh: *Session) !void {
    session.become(fresh) catch |e| {
        fresh.destroy();
        return e;
    };
    const text = try Project.write(gpa, session);
    gpa.free(saved);
    saved = text;
    ui.drag = .none;
    ui.scroll_x = 0;
    ui.scroll_y = 0;
    ui.status = "";
    // Another project can reuse the numbers of the last one's clips.
    ui.work.known = null;
    awake = 3;
}
fn open(from: []const u8) void {
    const name = gpa.dupeSentinel(u8, from, 0) catch return;
    const fresh = Project.load(io, gpa, session.engine.rate, from) catch |e| {
        gpa.free(name);
        return complain("The project was not opened.", e);
    };
    begin(fresh) catch |e| {
        gpa.free(name);
        return complain("The project was not opened.", e);
    };
    rename(name);
}
fn newProject(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (!settled()) return;
    begin(Session.create(gpa, session.engine.rate) catch |e| return complain("There is no new project.", e)) catch |e| return complain("There is no new project.", e);
    rename(null);
}
fn openProject(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (!settled()) return;
    const name = choose(call(Obj, objc_getClass("NSOpenPanel"), "openPanel", .{})) orelse return;
    defer gpa.free(name);
    open(name);
}
fn saveProject(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    _ = store(false);
}
fn saveProjectAs(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    _ = store(true);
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
    _ = ui.key(session, call(u16, text, "characterAtIndex:", .{@as(usize, 0)}));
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
