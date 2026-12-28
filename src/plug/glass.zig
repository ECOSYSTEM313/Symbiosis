//! Tests of the windows of plug-ins, in windows of a host that nobody gets to see.
const std = @import("std");
const cocoa = @import("../app/cocoa.zig");
const sig = @import("../rack/signal.zig");
const common = @import("../rack/plugin/common.zig");
const Vst3 = @import("../rack/plugin/vst3.zig");
const Clap = @import("../rack/plugin/clap.zig");
const Unit = @import("../rack/plugin/unit.zig");
const Shelf = @import("shelf.zig");
const Core = @import("core.zig");
const Face = @import("face.zig");
const visit = @import("visit.zig");
const Obj = cocoa.Obj;
const Rect = cocoa.Rect;
const Point = cocoa.Point;
const call = cocoa.call;
const class = cocoa.objc_getClass;
const expect = std.testing.expect;

extern fn objc_msgSend() void;
extern fn AudioUnitGetProperty(u: Unit.Handle, id: u32, scope: u32, element: u32, data: *anyopaque, size: *u32) i32;
extern fn CFRelease(r: Obj) void;
extern const kCFRunLoopDefaultMode: Obj;
extern fn CFRunLoopRunInMode(mode: Obj, seconds: f64, once: bool) i32;

/// A window that never comes to the screen.
const Host = struct {
    pool: Obj,
    window: Obj,
    view: Obj,
    asked: ?common.Size = null,

    fn init() Host {
        const pool = call(Obj, class("NSAutoreleasePool"), "new", .{});
        // Neither in the Dock nor ever at the front.
        _ = call(bool, call(Obj, class("NSApplication"), "sharedApplication", .{}), "setActivationPolicy:", .{@as(isize, 2)});
        const r = Rect{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = 900, .h = 600 } };
        const window = call(Obj, call(Obj, class("NSWindow"), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ r, @as(usize, 7), @as(usize, 2), true });
        call(void, window, "setReleasedWhenClosed:", .{false});
        const view = call(Obj, call(Obj, class("NSView"), "alloc", .{}), "initWithFrame:", .{r});
        call(void, call(Obj, window, "contentView", .{}), "addSubview:", .{view});
        return .{ .pool = pool, .window = window, .view = view };
    }
    fn deinit(h: *Host) void {
        call(void, h.view, "removeFromSuperview", .{});
        call(void, h.view, "release", .{});
        call(void, h.window, "release", .{});
        call(void, h.pool, "drain", .{});
    }
    fn resize(context: *anyopaque, to: common.Size) void {
        const h: *Host = @ptrCast(@alignCast(context));
        h.asked = to;
    }
    fn frame(h: *Host) common.Frame {
        return .{ .context = h, .resize = &resize };
    }
    /// What the plug-in has put into the view.
    fn inside(h: *const Host) ?Obj {
        const all = call(Obj, h.view, "subviews", .{});
        return if (call(usize, all, "count", .{}) == 0) null else call(Obj, all, "objectAtIndex:", .{@as(usize, 0)});
    }
};
fn wait(seconds: f64) void {
    _ = CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, false);
}
/// One movement of the mouse, at a place in the picture of the plug-in.
fn mouse(h: *const Host, view: Obj, d: *const Shelf.Device, kind: usize, name: cocoa.Text, x: i32, y: i32) void {
    const size = call(Rect, view, "frame", .{}).size;
    const canvas = Face.sizeOf(d);
    const at = call(Point, view, "convertPoint:toView:", .{ Point{
        .x = @as(f64, @floatFromInt(x)) * size.w / @as(f64, @floatFromInt(canvas.w)),
        .y = @as(f64, @floatFromInt(y)) * size.h / @as(f64, @floatFromInt(canvas.h)),
    }, @as(?Obj, null) });
    // More arguments than any other message has.
    const make: *const fn (Obj, Obj, usize, Point, usize, f64, isize, ?Obj, isize, isize, f32) callconv(.c) Obj = @ptrCast(&objc_msgSend);
    const event = make(class("NSEvent"), cocoa.sel_registerName("mouseEventWithType:location:modifierFlags:timestamp:windowNumber:context:eventNumber:clickCount:pressure:"), kind, at, 0, 0, call(isize, h.window, "windowNumber", .{}), null, 0, 1, 1);
    call(void, view, name, .{event});
}
/// The view that an Audio Unit has for its host. In a bundle the class comes from there.
fn viewOf(x: *const Unit) !Obj {
    var info: [2]?Obj = @splat(null);
    var size: u32 = @sizeOf(@TypeOf(info));
    if (AudioUnitGetProperty(x.handle, 31, 0, 0, @ptrCast(&info), &size) != 0) return error.NoView;
    defer for (info) |r| if (r) |y| CFRelease(y);
    const name = call(cocoa.Text, info[1] orelse return error.NoView, "UTF8String", .{});
    const maker = call(Obj, class(name), "new", .{});
    defer call(void, maker, "release", .{});
    return call(?Obj, maker, "uiViewForAudioUnit:withSize:", .{ x.handle, cocoa.Size{ .w = 640, .h = 480 } }) orelse error.NoView;
}
/// Where the first knob of a device is, and which one it is.
fn knobOf(d: *const Shelf.Device) !struct { x: i32, y: i32, id: u32, begins: f32 } {
    const c = try Core.create(std.testing.allocator, d, 48000);
    defer c.destroy();
    const f = try Face.create(c, null);
    defer f.destroy();
    f.draw();
    for (f.ui.hits[0..f.ui.count]) |*hit| if (hit.action == .knob) {
        const s = hit.action.knob;
        for (c.params, 0..) |*p, i| {
            if (p.part >= Shelf.most_parts or p.steps() != 0) continue;
            const m = c.module(p.part) orelse continue;
            if (m.id == s.id and p.index == s.index) return .{ .x = hit.at.x + @divTrunc(hit.at.w, 2), .y = hit.at.y + @divTrunc(hit.at.h, 2), .id = p.id, .begins = c.shareOf(i) };
        }
    };
    return error.NoKnob;
}
fn plays(x: anytype) !void {
    for (0..4) |_| if (!x.run(sig.block)) return error.Stopped;
}
/// Turns the knob with the mouse and looks whether the host hears of it.
fn turns(h: *const Host, x: anytype, view: Obj, d: *const Shelf.Device) !void {
    const all = try x.survey();
    const knob = try knobOf(d);
    const i = for (all, 0..) |*p, i| {
        if (p.id == knob.id) break i;
    } else return error.Missing;
    const before = x.value(i);
    // The other way if it is at its end already.
    const dy: i32 = if (knob.begins > 0.5) 40 else -40;
    mouse(h, view, d, 1, "mouseDown:", knob.x, knob.y);
    mouse(h, view, d, 6, "mouseDragged:", knob.x, knob.y + dy);
    wait(0.05);
    try plays(x);
    mouse(h, view, d, 2, "mouseUp:", knob.x, knob.y + dy);
    wait(0.05);
    try plays(x);
    _ = x.tick();
    const after = x.value(i);
    try expect(if (dy < 0) after > before + 0.05 else after < before - 0.05);
}
const some = [_][]const u8{ "bison", "eq8", "wolf16" };
fn deviceOf(word: []const u8) *const Shelf.Device {
    return Shelf.byWord(word) orelse std.debug.panic("no {s}", .{word});
}
/// The plug-in comes into a window, is used and goes, twice.
fn opens(comptime F: type, x: *F, d: *const Shelf.Device) !void {
    for (0..2) |_| {
        var h = Host.init();
        defer h.deinit();
        const size = try x.attach(h.view, h.frame());
        try expect(size.w > 100 and size.h > 60);
        const view = h.inside() orelse return error.Empty;
        const is = call(Rect, view, "frame", .{}).size;
        try std.testing.expectEqual(size.w, is.w);
        try std.testing.expectEqual(size.h, is.h);
        try turns(&h, x, view, d);
        // Half as large, with the same shape, and the mouse still finds its knob.
        const less = x.stretch(.{ .w = @round(size.w * 0.6), .h = 9000 });
        try std.testing.expectApproxEqAbs(size.w / size.h, less.w / less.h, 0.02);
        try std.testing.expectEqual(less.w, call(Rect, view, "frame", .{}).size.w);
        x.detach();
        try expect(h.inside() == null);
    }
}
test "the window of a VST3 plug-in opens, turns its knobs and closes" {
    // What the host knows goes with this. The plug-ins have a memory of their own.
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    for (some) |word| {
        const d = deviceOf(word);
        var desk = common.Desk{};
        const x = try visit.vst3Of(alloc, d, &desk);
        defer x.close();
        try opens(Vst3, x, d);
    }
}
test "the window of a CLAP plug-in opens, turns its knobs and closes" {
    // What the host knows goes with this. The plug-ins have a memory of their own.
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    for (some) |word| {
        const d = deviceOf(word);
        var desk = common.Desk{};
        const x = try visit.clapOf(alloc, d, &desk);
        defer x.close();
        try opens(Clap, x, d);
    }
}
test "plug-in pointer hits the displayed knob when a host stretches only one axis" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const d = deviceOf("bison");
    inline for (.{ visit.vst3Of, visit.clapOf }) |make| {
        var desk = common.Desk{};
        const x = try make(arena.allocator(), d, &desk);
        defer x.close();
        var h = Host.init();
        defer h.deinit();
        const size = try x.attach(h.view, h.frame());
        defer x.detach();
        const view = h.inside() orelse return error.Empty;
        // Some hosts ignore the plug-in's preferred aspect ratio.
        call(void, view, "setFrameSize:", .{cocoa.Size{ .w = size.w, .h = size.h / 2 }});
        try turns(&h, x, view, d);
    }
}
test "the view of an Audio Unit is found by its class and turns its knobs" {
    // What the host knows goes with this. The plug-ins have a memory of their own.
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    for (some) |word| {
        const d = deviceOf(word);
        var desk = common.Desk{};
        const x = try visit.unitOf(alloc, d, &desk);
        defer x.close();
        for (0..2) |_| {
            var h = Host.init();
            defer h.deinit();
            const view = try viewOf(x);
            call(void, h.view, "addSubview:", .{view});
            try turns(&h, x, view, d);
            call(void, view, "removeFromSuperview", .{});
        }
    }
}
test "a view may outlive its Audio Unit" {
    // What the host knows goes with this. The plug-ins have a memory of their own.
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    const d = deviceOf("bison");
    var h = Host.init();
    defer h.deinit();
    var desk = common.Desk{};
    const x = try visit.unitOf(alloc, d, &desk);
    const view = try viewOf(x);
    call(void, h.view, "addSubview:", .{view});
    wait(0.05);
    x.close();
    // It stays empty and hears nothing any more.
    mouse(&h, view, d, 1, "mouseDown:", 100, 100);
    mouse(&h, view, d, 2, "mouseUp:", 100, 100);
    wait(0.1);
}
test "a plug-in may go while its window is open" {
    // What the host knows goes with this. The plug-ins have a memory of their own.
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    const d = deviceOf("bison");
    var h = Host.init();
    defer h.deinit();
    var desk = common.Desk{};
    const x = try visit.clapOf(alloc, d, &desk);
    _ = try x.attach(h.view, h.frame());
    wait(0.05);
    x.close();
    wait(0.1);
}
