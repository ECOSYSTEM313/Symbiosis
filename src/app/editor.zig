//! The windows that plugins bring along. Main thread only.
const std = @import("std");
const cocoa = @import("cocoa.zig");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Unit = Module.Plugin.Unit;
const Obj = cocoa.Obj;
const call = cocoa.call;
const class = cocoa.objc_getClass;
const Rect = cocoa.Rect;
const Size = cocoa.Size;
extern fn AudioUnitGetProperty(u: Unit, id: u32, scope: u32, element: u32, data: *anyopaque, size: *u32) i32;
extern fn AudioUnitGetPropertyInfo(u: Unit, id: u32, scope: u32, element: u32, size: ?*u32, writable: ?*u8) i32;
extern fn CFRelease(r: *anyopaque) void;

/// Keeps its module alive, because the view talks to the unit.
const Editor = struct { module: *Module, window: Obj, view: Obj };
var editors: [32]?Editor = @splat(null);
/// Their windows are closed. AppKit may only free a view at the end of the
/// event, and the unit has to be there until then.
var leaving: [32]?*Module = @splat(null);

pub fn open(m: *Module, alloc: std.mem.Allocator) !void {
    var free: ?*?Editor = null;
    for (&editors) |*slot| if (slot.*) |e| {
        if (e.module == m) return call(void, e.window, "makeKeyAndOrderFront:", .{@as(?Obj, null)});
    } else {
        free = free orelse slot;
    };
    const slot = free orelse return error.NoWindow;
    const unit = m.state.plugin.unit orelse return error.NoWindow;
    const view = (try custom(unit, alloc)) orelse generic(unit) orelse return error.NoWindow;
    const size = call(Rect, view, "frame", .{}).size;
    const frame = Rect{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = @max(80, size.w), .h = @max(40, size.h) } };
    // Titled, closable and miniaturizable. The view decides about the size.
    const window = call(Obj, call(Obj, class("NSWindow"), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ frame, @as(usize, 7), @as(usize, 2), false });
    call(void, window, "setReleasedWhenClosed:", .{false});
    const title = alloc.dupeSentinel(u8, m.title(), 0) catch |e| {
        call(void, window, "release", .{});
        return e;
    };
    defer alloc.free(title);
    call(void, window, "setTitle:", .{cocoa.string(title)});
    const content = call(Obj, window, "contentView", .{});
    call(void, content, "setAutoresizesSubviews:", .{false});
    call(void, content, "addSubview:", .{view});
    call(void, window, "center", .{});
    call(void, window, "makeKeyAndOrderFront:", .{@as(?Obj, null)});
    m.refs += 1;
    // Keys on the plugin's own keyboard have to sound, so the rack stays awake.
    m.poked.store(1, .monotonic);
    slot.* = .{ .module = m, .window = window, .view = view };
}
/// The view that the plugin's maker drew.
fn custom(unit: Unit, alloc: std.mem.Allocator) !?Obj {
    var size: u32 = 0;
    // The place of a bundle, and at least one class in it.
    if (AudioUnitGetPropertyInfo(unit, 31, 0, 0, &size, null) != 0 or size < 16) return null;
    const info = try alloc.alloc(?Obj, size / 8);
    defer alloc.free(info);
    @memset(info, null);
    if (AudioUnitGetProperty(unit, 31, 0, 0, @ptrCast(info.ptr), &size) != 0) return null;
    defer for (info) |x| if (x) |y| CFRelease(y);
    const place = info[0] orelse return null;
    const name = info[1] orelse return null;
    const bundle = call(?Obj, class("NSBundle"), "bundleWithURL:", .{place}) orelse return null;
    const maker = call(?Obj, bundle, "classNamed:", .{name}) orelse return null;
    const factory = call(?Obj, maker, "new", .{}) orelse return null;
    defer call(void, factory, "release", .{});
    return call(?Obj, factory, "uiViewForAudioUnit:withSize:", .{ unit, Size{ .w = 640, .h = 480 } });
}
/// Apple's plain list of sliders, for units without a view.
fn generic(unit: Unit) ?Obj {
    const bundle = call(?Obj, class("NSBundle"), "bundleWithPath:", .{cocoa.string("/System/Library/Frameworks/CoreAudioKit.framework")}) orelse return null;
    const maker = call(?Obj, bundle, "classNamed:", .{cocoa.string("AUGenericView")}) orelse return null;
    const view = call(?Obj, call(Obj, maker, "alloc", .{}), "initWithAudioUnit:", .{unit}) orelse return null;
    return call(Obj, view, "autorelease", .{});
}
fn close(i: usize) void {
    const e = editors[i].?;
    editors[i] = null;
    const pool = call(Obj, class("NSAutoreleasePool"), "new", .{});
    defer call(void, pool, "drain", .{});
    call(void, e.view, "removeFromSuperview", .{});
    call(void, e.window, "close", .{});
    call(void, e.window, "release", .{});
    e.module.poked.store(0, .monotonic);
    std.debug.assert(leaving[i] == null);
    leaving[i] = e.module;
}
fn part() void {
    for (&leaving) |*x| if (x.*) |m| {
        x.* = null;
        m.release();
    };
}
/// Follows views that change their size, and lets go of windows that were
/// closed and of modules that left the rack.
pub fn refresh(s: *const Session) void {
    part();
    for (&editors, 0..) |entry, i| {
        const e = entry orelse continue;
        const gone = s.patch.find(e.module.id) != e.module;
        if (gone or !call(bool, e.window, "isVisible", .{}) and !call(bool, e.window, "isMiniaturized", .{})) {
            close(i);
            continue;
        }
        const want = call(Rect, e.view, "frame", .{}).size;
        const have = call(Rect, call(Obj, e.window, "contentView", .{}), "frame", .{}).size;
        if (want.w >= 40 and want.h >= 20 and (@abs(want.w - have.w) > 0.5 or @abs(want.h - have.h) > 0.5)) call(void, e.window, "setContentSize:", .{want});
    }
}
pub fn closeAll() void {
    part();
    for (editors, 0..) |e, i| if (e != null) close(i);
    part();
}
