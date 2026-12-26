//! The window of a plug-in on the Mac: a view that the host puts into a window of its own.
//! AppKit owns events and compositing. Main thread only.
const std = @import("std");
const cocoa = @import("../app/cocoa.zig");
const Face = @import("face.zig");
const Core = @import("core.zig");
const Obj = cocoa.Obj;
const Text = cocoa.Text;
const Point = cocoa.Point;
const Rect = cocoa.Rect;
const call = cocoa.call;
const string = cocoa.string;
const classOf = cocoa.objc_getClass;
const sel = cocoa.sel_registerName;
const Extent = Face.Extent;

extern fn objc_allocateClassPair(base: Obj, name: Text, extra: usize) ?Obj;
extern fn objc_registerClassPair(cls: Obj) void;
extern fn class_addMethod(cls: Obj, sel: Obj, imp: *const anyopaque, encoding: Text) bool;
extern fn class_addIvar(cls: Obj, name: Text, size: usize, alignment: u8, types: Text) bool;
extern fn class_getMethodImplementation(cls: Obj, sel: Obj) *const anyopaque;
extern fn object_setInstanceVariable(obj: Obj, name: Text, value: ?*anyopaque) ?Obj;
extern fn object_getInstanceVariable(obj: Obj, name: Text, value: *?*anyopaque) ?Obj;
extern const kCGColorSpaceSRGB: Obj;
extern const kIOSurfaceColorSpace: Obj;
extern const kCFRunLoopCommonModes: Obj;
extern fn CFRunLoopGetMain() Obj;
extern fn CFRunLoopAddTimer(loop: Obj, timer: Obj, mode: Obj) void;
extern fn CFRunLoopTimerCreate(alloc: ?Obj, first: f64, interval: f64, flags: usize, order: isize, f: *const fn (Obj, ?*anyopaque) callconv(.c) void, context: *const TimerContext) ?Obj;
extern fn CFRunLoopTimerInvalidate(timer: Obj) void;
extern fn CFAbsoluteTimeGetCurrent() f64;
extern fn CFRelease(r: Obj) void;
const TimerContext = extern struct { version: isize = 0, info: ?*anyopaque, unused: [3]?*const anyopaque = @splat(null) };
const Image = extern struct { file: ?Text, base: ?*anyopaque, symbol: ?Text, at: ?*anyopaque };
extern fn dladdr(at: *const anyopaque, out: *Image) c_int;
extern fn dlopen(file: Text, how: c_int) ?*anyopaque;

/// All windows of one plug-in. Some hosts open several.
pub const Panes = struct {
    first: ?*Pane = null,

    pub fn open(p: *Panes, core: *Core) !*Pane {
        const class = try viewClass();
        const io = std.Io.Threaded.global_single_threaded.io();
        const x = try core.alloc.create(Pane);
        errdefer core.alloc.destroy(x);
        const face = try Face.create(core, io);
        errdefer face.destroy();
        const pool = call(Obj, classOf("NSAutoreleasePool"), "new", .{});
        defer call(void, pool, "drain", .{});
        const size = sizeOf(core.device);
        const view = call(Obj, call(Obj, class, "alloc", .{}), "initWithFrame:", .{Rect{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = size.w, .h = size.h } }});
        x.* = .{ .view = view, .face = face, .home = p, .next = p.first };
        // Thirty times a second, also while a menu is open.
        x.timer = CFRunLoopTimerCreate(null, CFAbsoluteTimeGetCurrent(), 1.0 / 30.0, 0, 0, &ring, &.{ .info = x }) orelse {
            call(void, view, "release", .{});
            return error.Window;
        };
        p.first = x;
        _ = object_setInstanceVariable(view, own, x);
        call(void, view, "setWantsLayer:", .{true});
        call(void, view, "registerForDraggedTypes:", .{call(Obj, classOf("NSArray"), "arrayWithObject:", .{string("public.file-url")})});
        CFRunLoopAddTimer(CFRunLoopGetMain(), x.timer.?, kCFRunLoopCommonModes);
        face.draw();
        return x;
    }
    fn busy(p: *const Panes) bool {
        var next = p.first;
        while (next) |x| : (next = x.next) if (x.face.busy()) return true;
        return false;
    }
    /// Before the plug-in goes. Views that a host still has stay empty.
    pub fn close(p: *Panes) void {
        while (p.first) |x| x.part();
    }
};
/// As large as its picture, unless the display is too small for that.
pub fn sizeOf(d: *const Core.Device) Extent {
    const all = Face.sizeOf(d);
    const wide: f64 = @floatFromInt(all.w);
    const tall: f64 = @floatFromInt(all.h);
    const screen = call(?Obj, classOf("NSScreen"), "mainScreen", .{}) orelse return .{ .w = wide, .h = tall };
    const free = call(Rect, screen, "visibleFrame", .{}).size;
    // The host needs some room for its own title and buttons.
    return Face.shaped(all, wide * std.math.clamp(@min((free.w - 40) / wide, (free.h - 110) / tall), 0.4, 1));
}

pub const Pane = struct {
    /// The host's, and ours until it goes into its window.
    view: Obj,
    face: *Face,
    home: *Panes,
    next: ?*Pane,
    timer: ?Obj = null,
    /// The system reads one of these pictures while the next one is written.
    sheets: [3]?Sheet = @splat(null),

    /// Puts it into a view of the host.
    pub fn enter(x: *Pane, parent: Obj) void {
        call(void, parent, "addSubview:", .{x.view});
    }
    pub fn size(x: *const Pane) Extent {
        const s = call(Rect, x.view, "frame", .{}).size;
        return .{ .w = s.w, .h = s.h };
    }
    pub fn resize(x: *const Pane, w: f64, h: f64) void {
        call(void, x.view, "setFrameSize:", .{cocoa.Size{ .w = w, .h = h }});
    }
    pub fn show(x: *const Pane, on: bool) void {
        call(void, x.view, "setHidden:", .{!on});
    }
    /// Takes it out of the window of the host and frees all.
    pub fn close(x: *Pane) void {
        const view = x.view;
        x.part();
        call(void, view, "removeFromSuperview", .{});
        call(void, view, "release", .{});
    }
    /// From now on the view is on its own.
    fn part(x: *Pane) void {
        var at = &x.home.first;
        while (at.*) |y| : (at = &y.next) if (y == x) {
            at.* = x.next;
            break;
        };
        if (x.timer) |t| {
            CFRunLoopTimerInvalidate(t);
            CFRelease(t);
        }
        _ = object_setInstanceVariable(x.view, own, null);
        for (x.sheets) |sheet| if (sheet) |y| call(void, y.surface, "release", .{});
        const alloc = x.face.core.alloc;
        x.face.destroy();
        alloc.destroy(x);
    }
    /// Where the mouse is in the picture.
    fn place(x: *const Pane, in_window: Point) [2]i32 {
        const at = call(Point, x.view, "convertPoint:fromView:", .{ in_window, @as(?Obj, null) });
        const k = @as(f64, @floatFromInt(x.face.ui.screen.w)) / @max(1, x.size().w);
        return .{ @intFromFloat(std.math.clamp(at.x * k, -10000, 10000)), @intFromFloat(std.math.clamp(at.y * k, -10000, 10000)) };
    }
    /// A surface of this size that nobody looks at.
    fn blank(x: *Pane, w: usize, h: usize) ?Obj {
        for (&x.sheets) |*sheet| {
            if (sheet.*) |old| {
                if (call(bool, old.surface, "isInUse", .{})) continue;
                if (old.w == w and old.h == h) return old.surface;
                call(void, old.surface, "release", .{});
                sheet.* = null;
            }
            const about = call(Obj, classOf("NSMutableDictionary"), "dictionary", .{});
            for ([_]Text{ "IOSurfaceWidth", "IOSurfaceHeight", "IOSurfaceBytesPerElement", "IOSurfacePixelFormat" }, [_]usize{ w, h, 4, std.mem.readInt(u32, "BGRA", .big) }) |name, v| {
                call(void, about, "setObject:forKey:", .{ call(Obj, classOf("NSNumber"), "numberWithUnsignedInteger:", .{v}), string(name) });
            }
            const surface = call(?Obj, call(Obj, classOf("IOSurface"), "alloc", .{}), "initWithProperties:", .{about}) orelse return null;
            call(void, surface, "setAttachment:forKey:", .{ kCGColorSpaceSRGB, kIOSurfaceColorSpace });
            sheet.* = .{ .surface = surface, .w = w, .h = h };
            return surface;
        }
        return null;
    }
};
const Sheet = struct { surface: Obj, w: usize, h: usize };

/// All plug-ins of a host share the names of their classes, and another version of this
/// one may be there as well. So the name says where in memory this one is.
var made: ?Obj = null;
const own = "symbiosisPane";
fn viewClass() !Obj {
    if (made) |c| return c;
    // A host may let go of the file, but classes cannot go while there may be views.
    var image: Image = undefined;
    if (dladdr(@ptrCast(&made), &image) != 0) if (image.file) |f| {
        _ = dlopen(f, 0x1 | 0x10 | 0x80);
    };
    var buf: [64]u8 = undefined;
    const name = std.fmt.bufPrintSentinel(&buf, "SymbiosisFace_{x}", .{@intFromPtr(&made)}, 0) catch unreachable;
    const c = objc_allocateClassPair(classOf("NSView"), name, 0) orelse return error.Window;
    _ = class_addIvar(c, own, 8, 3, "^v");
    inline for (.{ .{ "mouseDown:", &down }, .{ "mouseDragged:", &dragged }, .{ "mouseUp:", &up }, .{ "scrollWheel:", &wheel } }) |m| _ = class_addMethod(c, sel(m[0]), @ptrCast(m[1]), "v@:@");
    inline for (.{ "isFlipped", "isOpaque", "wantsUpdateLayer" }) |x| _ = class_addMethod(c, sel(x), @ptrCast(&yes), "B@:");
    _ = class_addMethod(c, sel("acceptsFirstMouse:"), @ptrCast(&yesTo), "B@:@");
    _ = class_addMethod(c, sel("updateLayer"), @ptrCast(&updateLayer), "v@:");
    _ = class_addMethod(c, sel("dealloc"), @ptrCast(&dealloc), "v@:");
    inline for (.{ "draggingEntered:", "draggingUpdated:" }) |x| _ = class_addMethod(c, sel(x), @ptrCast(&dragOver), "Q@:@");
    _ = class_addMethod(c, sel("performDragOperation:"), @ptrCast(&dropped), "B@:@");
    objc_registerClassPair(c);
    made = c;
    return c;
}
fn paneOf(view: Obj) ?*Pane {
    var out: ?*anyopaque = null;
    _ = object_getInstanceVariable(view, own, &out);
    return @ptrCast(@alignCast(out orelse return null));
}
fn yes(_: Obj, _: Obj) callconv(.c) bool {
    return true;
}
fn yesTo(_: Obj, _: Obj, _: ?Obj) callconv(.c) bool {
    return true;
}
/// The host has let go of a view that was its own.
fn dealloc(view: Obj, name: Obj) callconv(.c) void {
    if (paneOf(view)) |x| x.part();
    const super: *const fn (Obj, Obj) callconv(.c) void = @ptrCast(@alignCast(class_getMethodImplementation(classOf("NSView"), name)));
    super(view, name);
}
fn ring(_: Obj, info: ?*anyopaque) callconv(.c) void {
    const x: *Pane = @ptrCast(@alignCast(info.?));
    const pool = call(Obj, classOf("NSAutoreleasePool"), "new", .{});
    defer call(void, pool, "drain", .{});
    const view = x.view;
    if (x.face.tick(x.home.busy())) call(void, view, "setNeedsDisplay:", .{true});
    // The host has heard of something and may have closed the window.
    if (paneOf(view) != x) return;
    if (x.face.wish()) |id| choose(x, id);
}
/// Asks for a sound. The window may be gone when somebody has found one.
fn choose(x: *Pane, id: u32) void {
    const view = call(Obj, x.view, "retain", .{});
    defer call(void, view, "release", .{});
    const kinds = call(Obj, classOf("NSMutableArray"), "array", .{});
    for ([_]Text{ "public.audio", "brr" }) |k| call(void, kinds, "addObject:", .{string(k)});
    const panel = call(Obj, classOf("NSOpenPanel"), "openPanel", .{});
    call(void, panel, "setAllowedFileTypes:", .{kinds});
    if (call(isize, panel, "runModal", .{}) != 1) return;
    const still = paneOf(view) orelse return;
    const url = call(?Obj, panel, "URL", .{}) orelse return;
    const path = call(?Obj, url, "path", .{}) orelse return;
    still.face.load(id, std.mem.span(call(Text, path, "UTF8String", .{})));
}
fn modsOf(event: Obj) Face.Mods {
    const f = call(usize, event, "modifierFlags", .{});
    return .{ .shift = f & 1 << 17 != 0, .option = f & 1 << 19 != 0 };
}
fn where(x: *const Pane, event: Obj) [2]i32 {
    return x.place(call(Point, event, "locationInWindow", .{}));
}
fn down(view: Obj, _: Obj, event: Obj) callconv(.c) void {
    const x = paneOf(view) orelse return;
    const at = where(x, event);
    x.face.down(at[0], at[1], @intCast(@max(1, call(isize, event, "clickCount", .{}))), modsOf(event));
}
fn dragged(view: Obj, _: Obj, event: Obj) callconv(.c) void {
    const x = paneOf(view) orelse return;
    const at = where(x, event);
    x.face.move(at[0], at[1], modsOf(event));
}
fn up(view: Obj, _: Obj, event: Obj) callconv(.c) void {
    const x = paneOf(view) orelse return;
    const at = where(x, event);
    x.face.up(at[0], at[1], modsOf(event));
}
fn wheel(view: Obj, _: Obj, event: Obj) callconv(.c) void {
    const x = paneOf(view) orelse return;
    // A mouse with a plain wheel counts in lines instead of points.
    const k: f64 = if (call(bool, event, "hasPreciseScrollingDeltas", .{})) 1 else 6;
    const at = where(x, event);
    x.face.wheel(at[0], at[1], @intFromFloat(std.math.clamp(-call(f64, event, "scrollingDeltaY", .{}) * k, -1000, 1000)), modsOf(event));
}
/// Hands the picture over to the system, which only has to show it.
fn updateLayer(view: Obj, _: Obj) callconv(.c) void {
    const x = paneOf(view) orelse return;
    const g = &x.face.ui.screen;
    if (g.pixels.len == 0) return;
    const surface = x.blank(g.columns, g.rows) orelse {
        // All of them are still in use, so this is for the next time.
        x.face.awake = @max(x.face.awake, 1);
        return;
    };
    if (call(i32, surface, "lockWithOptions:seed:", .{ @as(u32, 0), @as(?*u32, null) }) != 0) return;
    const base: [*]u8 = @ptrCast(call(Obj, surface, "baseAddress", .{}));
    const stride: usize = @intCast(call(isize, surface, "bytesPerRow", .{}));
    for (0..g.rows) |y| {
        const row: [*]u32 = @ptrCast(@alignCast(base + y * stride));
        for (row[0..g.columns], g.pixels[y * g.columns ..][0..g.columns]) |*to, from| to.* = from | 0xff000000;
    }
    _ = call(i32, surface, "unlockWithOptions:seed:", .{ @as(u32, 0), @as(?*u32, null) });
    const layer = call(Obj, view, "layer", .{});
    // Smoother where it is shown smaller than it is.
    call(void, layer, "setMinificationFilter:", .{string("trilinear")});
    call(void, layer, "setContents:", .{surface});
}
/// The files that somebody drags over the window.
fn pathsOf(info: Obj, paths: [][]const u8) []const []const u8 {
    const classes = call(Obj, classOf("NSArray"), "arrayWithObject:", .{classOf("NSURL")});
    const urls = call(?Obj, call(Obj, info, "draggingPasteboard", .{}), "readObjectsForClasses:options:", .{ classes, @as(?Obj, null) }) orelse return paths[0..0];
    var n: usize = 0;
    for (0..call(usize, urls, "count", .{})) |i| {
        const url = call(Obj, urls, "objectAtIndex:", .{i});
        if (n == paths.len or !call(bool, url, "isFileURL", .{})) continue;
        const name = call(?Obj, url, "path", .{}) orelse continue;
        paths[n] = std.mem.span(call(Text, name, "UTF8String", .{}));
        n += 1;
    }
    return paths[0..n];
}
fn dragOver(view: Obj, _: Obj, info: Obj) callconv(.c) usize {
    const x = paneOf(view) orelse return 0;
    const at = x.place(call(Point, info, "draggingLocation", .{}));
    var first: [1][]const u8 = undefined;
    const known = pathsOf(info, &first);
    // 1 is a copy, which is what the arrow shows.
    return @intFromBool(known.len > 0 and x.face.welcomes(at[0], at[1], known[0]));
}
fn dropped(view: Obj, _: Obj, info: Obj) callconv(.c) bool {
    const x = paneOf(view) orelse return false;
    const at = x.place(call(Point, info, "draggingLocation", .{}));
    var some: [@import("../rack/drum.zig").pads][]const u8 = undefined;
    const paths = pathsOf(info, &some);
    if (paths.len == 0) return false;
    x.face.drop(at[0], at[1], paths);
    return true;
}
