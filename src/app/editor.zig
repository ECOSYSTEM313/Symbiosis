//! The windows that plug-ins bring along. Main thread only.
const std = @import("std");
const cocoa = @import("cocoa.zig");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Plugin = Module.Plugin;
const Unit = Plugin.Unit.Handle;
const Obj = cocoa.Obj;
const call = cocoa.call;
const class = cocoa.objc_getClass;
const Rect = cocoa.Rect;
const Size = cocoa.Size;
extern fn AudioUnitGetProperty(u: Unit, id: u32, scope: u32, element: u32, data: *anyopaque, size: *u32) i32;
extern fn AudioUnitGetPropertyInfo(u: Unit, id: u32, scope: u32, element: u32, size: ?*u32, writable: ?*u8) i32;
extern fn CFRelease(r: *anyopaque) void;

/// Keeps its module alive, because the view talks to the plug-in. The view of an
/// Audio Unit is its own. The others put theirs into one of ours.
const Editor = struct {
    module: *Module,
    window: Obj,
    view: Obj,
    /// How large the window's inside was when somebody last looked.
    size: Size,
    stretches: bool = false,
};
var editors: [32]?Editor = @splat(null);
/// Their windows are closed. AppKit may only free a view at the end of the
/// event, and the plug-in has to be there until then.
var leaving: [32]?*Module = @splat(null);

fn rectOf(s: Size) Rect {
    return .{ .origin = .{ .x = 0, .y = 0 }, .size = s };
}
pub fn open(m: *Module, alloc: std.mem.Allocator) !void {
    const core = m.state.plugin.core orelse return error.NoWindow;
    if (core == .live) {
        if (core.live.failed.load(.acquire)) {
            core.live.attempts = 0;
            m.poked.store(1, .monotonic);
            return;
        }
        try core.live.editor();
        m.poked.store(1, .monotonic);
        return;
    }
    var free: ?*?Editor = null;
    for (&editors) |*slot| if (slot.*) |e| {
        if (e.module == m) return call(void, e.window, "makeKeyAndOrderFront:", .{@as(?Obj, null)});
    } else {
        free = free orelse slot;
    };
    const slot = free orelse return error.NoWindow;
    const title = try alloc.dupeSentinel(u8, m.title(), 0);
    defer alloc.free(title);
    const own: ?Obj = if (core == .unit) (try custom(core.unit.handle, alloc)) orelse generic(core.unit.handle) orelse return error.NoWindow else null;
    const size = if (own) |v| call(Rect, v, "frame", .{}).size else Size{ .w = 640, .h = 480 };
    const first = Size{ .w = @max(80, size.w), .h = @max(40, size.h) };
    // Titled, closable and miniaturizable. The view decides about the size.
    const window = call(Obj, call(Obj, class("NSWindow"), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ rectOf(first), @as(usize, 7), @as(usize, 2), false });
    call(void, window, "setReleasedWhenClosed:", .{false});
    call(void, window, "setTitle:", .{cocoa.string(title)});
    // Some plug-ins bring it to the front themselves, before it has its size.
    call(void, window, "setAlphaValue:", .{@as(f64, 0)});
    const content = call(Obj, window, "contentView", .{});
    call(void, content, "setAutoresizesSubviews:", .{false});
    const view = own orelse call(Obj, call(Obj, call(Obj, class("NSView"), "alloc", .{}), "initWithFrame:", .{rectOf(first)}), "autorelease", .{});
    call(void, content, "addSubview:", .{view});
    slot.* = .{ .module = m, .window = window, .view = view, .size = first };
    switch (core) {
        .live => unreachable,
        .unit => {},
        inline .clap, .vst3 => |x| {
            const wants = x.attach(view, .{ .context = slot, .resize = &resize }) catch |e| {
                slot.* = null;
                call(void, window, "close", .{});
                call(void, window, "release", .{});
                return e;
            };
            resize(slot, wants);
            slot.*.?.stretches = x.stretches();
            if (slot.*.?.stretches) call(void, window, "setStyleMask:", .{@as(usize, 7 | 8)});
        },
    }
    call(void, window, "center", .{});
    call(void, window, "setAlphaValue:", .{@as(f64, 1)});
    call(void, window, "makeKeyAndOrderFront:", .{@as(?Obj, null)});
    m.refs += 1;
    // Keys on the plug-in's own keyboard have to sound, so the rack stays awake.
    m.poked.store(1, .monotonic);
}
/// The plug-in made its view another size.
fn resize(context: *anyopaque, to: Plugin.Size) void {
    const slot: *?Editor = @ptrCast(@alignCast(context));
    const e = if (slot.*) |*x| x else return;
    if (!(to.w >= 1 and to.h >= 1 and to.w < 10000 and to.h < 10000)) return;
    e.size = .{ .w = to.w, .h = to.h };
    call(void, e.window, "setContentSize:", .{e.size});
    call(void, e.view, "setFrame:", .{rectOf(e.size)});
}
/// The view that the maker of an Audio Unit drew.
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
    const local_pool = call(Obj, class("NSAutoreleasePool"), "new", .{});
    defer call(void, local_pool, "drain", .{});
    if (e.module.state.plugin.core) |core| switch (core) {
        .live => unreachable,
        .unit => {},
        inline .clap, .vst3 => |x| x.detach(),
    };
    editors[i] = null;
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
/// Follows views that change their size and windows that are pulled, and lets go
/// of windows that were closed and of modules that left the rack.
pub fn refresh(s: ?*const Session) void {
    part();
    for (&editors, 0..) |*slot, i| {
        const e = if (slot.*) |*x| x else continue;
        const gone = s != null and s.?.patch.find(e.module.id) != e.module;
        if (gone or !call(bool, e.window, "isVisible", .{}) and !call(bool, e.window, "isMiniaturized", .{})) {
            close(i);
            continue;
        }
        const have = call(Rect, call(Obj, e.window, "contentView", .{}), "frame", .{}).size;
        switch (e.module.state.plugin.core.?) {
            .live => unreachable,
            .unit => {
                const want = call(Rect, e.view, "frame", .{}).size;
                if (want.w >= 40 and want.h >= 20 and differ(want, have)) call(void, e.window, "setContentSize:", .{want});
            },
            inline .clap, .vst3 => |x| if (e.stretches and differ(have, e.size)) {
                const got = x.stretch(.{ .w = have.w, .h = have.h });
                resize(slot, got);
            },
        }
    }
}
fn differ(a: Size, b: Size) bool {
    return @abs(a.w - b.w) > 0.5 or @abs(a.h - b.h) > 0.5;
}
/// Whether there is one. What somebody does in there is only known to the plug-in.
pub fn remote(s: *const Session) bool {
    for (s.patch.modules.items) |m| {
        if (m.state != .plugin) continue;
        const c = m.state.plugin.core orelse continue;
        if (c == .live and !c.live.failed.load(.acquire) and c.live.shared.editor.load(.acquire)) return true;
    }
    return false;
}
pub fn any() bool {
    return for (editors) |e| {
        if (e != null) break true;
    } else false;
}
pub fn closeAll() void {
    part();
    for (editors, 0..) |e, i| if (e != null) close(i);
    part();
}

/// The worker has a native window and its own AppKit event queue. Rendering
/// continues on a separate thread during menu tracking and window drags.
var application: ?Obj = null;
pub fn start() void {
    if (application != null) return;
    const app = call(Obj, class("NSApplication"), "sharedApplication", .{});
    _ = call(bool, app, "setActivationPolicy:", .{@as(isize, 1)});
    call(void, app, "finishLaunching", .{});
    application = app;
}
pub fn pump() void {
    const app = application orelse return;
    const mode = cocoa.string("kCFRunLoopDefaultMode");
    const past = call(Obj, class("NSDate"), "distantPast", .{});
    for (0..64) |_| {
        const event = call(?Obj, app, "nextEventMatchingMask:untilDate:inMode:dequeue:", .{ @as(usize, std.math.maxInt(usize)), past, mode, true }) orelse break;
        call(void, app, "sendEvent:", .{event});
    }
    call(void, app, "updateWindows", .{});
    refresh(null);
}
pub fn pool() Obj {
    return call(Obj, class("NSAutoreleasePool"), "new", .{});
}
pub fn drain(p: Obj) void {
    call(void, p, "drain", .{});
}
