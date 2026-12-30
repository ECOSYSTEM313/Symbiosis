//! The windows that plug-ins bring along. Main thread only.
const std = @import("std");
const cocoa = @import("cocoa.zig");
const Displays = @import("displays.zig");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Plugin = Module.Plugin;
const Unit = Plugin.Unit.Handle;
const Obj = cocoa.Obj;
const call = cocoa.call;
const class = cocoa.objc_getClass;
const Rect = cocoa.Rect;
const Size = cocoa.Size;
const Placement = Plugin.Live.Placement;
extern fn AudioUnitGetProperty(u: Unit, id: u32, scope: u32, element: u32, data: *anyopaque, size: *u32) i32;
extern fn AudioUnitGetPropertyInfo(u: Unit, id: u32, scope: u32, element: u32, size: ?*u32, writable: ?*u8) i32;
extern fn CFRelease(r: *anyopaque) void;

/// Keeps its module alive, because the view talks to the plug-in. The view of an
/// Audio Unit is its own. The others put theirs into one of ours.
const Editor = struct {
    module: *Module,
    window: Obj,
    view: Obj,
    /// The plug-in's requested size and the area the host can show.
    size: Size,
    viewport: Size,
    limit: Size,
    scroll: ?Obj = null,
    screen: ?Obj = null,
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
    if (m.state != .plugin) return error.NoWindow;
    const core = m.state.plugin.core orelse return error.NoWindow;
    const app = call(Obj, class("NSApplication"), "sharedApplication", .{});
    const area = Displays.area(call(?Obj, app, "keyWindow", .{}));
    const place = Placement{ .instance = m.id, .x = area.origin.x, .y = area.origin.y, .w = area.size.w, .h = area.size.h };
    if (core == .live) {
        if (core.live.failed.load(.acquire)) {
            core.live.attempts = 0;
            m.poked.store(1, .monotonic);
            return;
        }
        core.live.shared.windows.request(place);
        m.poked.store(1, .monotonic);
        return;
    }
    try openHere(m, alloc, place);
}
/// Frame names are stable for a device instance across saves and between
/// in-process and isolated operation. Do not use the potentially edited title.
fn frameName(id: Plugin.Id, instance: u32, alloc: std.mem.Allocator) ![:0]u8 {
    const bytes = try id.text(alloc);
    defer alloc.free(bytes);
    return std.fmt.allocPrintSentinel(alloc, "Symbiosis editor {s} {x} {d}", .{ @tagName(id), std.hash.Wyhash.hash(0, bytes), instance }, 0);
}
pub fn openHere(m: *Module, alloc: std.mem.Allocator, place: Placement) !void {
    const core = m.state.plugin.core orelse return error.NoWindow;
    var free: ?*?Editor = null;
    for (&editors) |*slot| if (slot.*) |e| {
        if (e.module == m) {
            Displays.recover(e.window, false);
            return call(void, e.window, "makeKeyAndOrderFront:", .{@as(?Obj, null)});
        }
    } else {
        free = free orelse slot;
    };
    const slot = free orelse return error.NoWindow;
    const title = try alloc.dupeSentinel(u8, m.title(), 0);
    defer alloc.free(title);
    const name = try frameName(m.state.plugin.entry.?.id, place.instance, alloc);
    defer alloc.free(name);
    const bounds = Rect{ .origin = .{ .x = place.x, .y = place.y }, .size = .{ .w = place.w, .h = place.h } };
    const own: ?Obj = if (core == .unit) (try custom(core.unit.handle, alloc)) orelse generic(core.unit.handle) orelse return error.NoWindow else null;
    const size = if (own) |v| call(Rect, v, "frame", .{}).size else Size{ .w = 640, .h = 480 };
    const first = Size{ .w = @max(80, size.w), .h = @max(40, size.h) };
    // Titled, closable and miniaturizable. The view decides about the size.
    const window = call(Obj, call(Obj, class("NSWindow"), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ rectOf(first), @as(usize, 7), @as(usize, 2), false });
    call(void, window, "setReleasedWhenClosed:", .{false});
    call(void, window, "setTitle:", .{cocoa.string(title)});
    // Allow the editor to accompany a full-screen project.
    call(void, window, "setCollectionBehavior:", .{@as(usize, 1 << 8)});
    // Some plug-ins bring it to the front themselves, before it has its size.
    call(void, window, "setAlphaValue:", .{@as(f64, 0)});
    const content = call(Obj, window, "contentView", .{});
    call(void, content, "setAutoresizesSubviews:", .{false});
    const view = own orelse call(Obj, call(Obj, call(Obj, class("NSView"), "alloc", .{}), "initWithFrame:", .{rectOf(first)}), "autorelease", .{});
    call(void, content, "addSubview:", .{view});
    slot.* = .{ .module = m, .window = window, .view = view, .size = first, .viewport = first, .limit = limitFor(window, bounds) };
    switch (core) {
        .live => unreachable,
        .pd => unreachable,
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
    const key = cocoa.string(name);
    // Without force, AppKit leaves a window alone that cannot be resized.
    // Its old size does no harm: the view decides about that again below.
    const restored = call(bool, window, "setFrameUsingName:force:", .{ key, true });
    _ = call(bool, window, "setFrameAutosaveName:", .{key});
    if (restored) Displays.recover(window, false);
    adapt(&slot.*.?, restored, if (restored) null else bounds);
    Displays.recover(window, false);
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
    layout(e, .{ .w = to.w, .h = to.h });
}
fn limitFor(window: Obj, bounds: Rect) Size {
    return call(Rect, window, "contentRectForFrameRect:", .{bounds}).size;
}
fn limitSize(size: Size, limit: Size) Size {
    // Respect the requested aspect ratio when asking a resizable editor to fit.
    const k = @min(1.0, limit.w / size.w, limit.h / size.h);
    return .{ .w = @max(1, @floor(size.w * k)), .h = @max(1, @floor(size.h * k)) };
}
fn layout(e: *Editor, to: Size) void {
    if (!(to.w >= 1 and to.h >= 1 and to.w < 10000 and to.h < 10000)) return;
    e.size = to;
    e.viewport = .{ .w = @min(to.w, e.limit.w), .h = @min(to.h, e.limit.h) };
    call(void, e.window, "setContentSize:", .{e.viewport});
    call(void, e.view, "setFrame:", .{rectOf(to)});
    // Preserve the native drawing scale and hit testing of fixed-size editors.
    // A scroller is only added when there is no way to show all the controls.
    if (e.scroll) |scroll| {
        if (differ(e.viewport, to)) {
            call(void, scroll, "setFrame:", .{rectOf(e.viewport)});
        } else {
            // Give the view direct control of wheel gestures again as soon
            // as the display or the plug-in's own zoom allows it to fit.
            const content = call(Obj, e.window, "contentView", .{});
            _ = call(Obj, e.view, "retain", .{});
            call(void, scroll, "setDocumentView:", .{@as(?Obj, null)});
            call(void, content, "addSubview:", .{e.view});
            call(void, e.view, "release", .{});
            call(void, scroll, "removeFromSuperview", .{});
            e.scroll = null;
        }
    } else if (differ(e.viewport, to)) {
        const scroll = call(Obj, call(Obj, class("NSScrollView"), "alloc", .{}), "initWithFrame:", .{rectOf(e.viewport)});
        call(void, scroll, "setHasVerticalScroller:", .{true});
        call(void, scroll, "setHasHorizontalScroller:", .{true});
        call(void, scroll, "setAutohidesScrollers:", .{true});
        const content = call(Obj, e.window, "contentView", .{});
        call(void, content, "addSubview:", .{scroll});
        call(void, scroll, "setDocumentView:", .{e.view});
        e.scroll = scroll;
        call(void, scroll, "release", .{});
        const top = if (call(bool, e.view, "isFlipped", .{})) 0 else to.h;
        call(void, e.view, "scrollPoint:", .{cocoa.Point{ .x = 0, .y = top }});
    }
}
fn adjust(e: *Editor, want: Size) void {
    if (e.stretches and differ(want, e.size)) {
        switch (e.module.state.plugin.core.?) {
            .unit, .live, .pd => unreachable,
            inline .clap, .vst3 => |x| {
                const got = x.stretch(.{ .w = want.w, .h = want.h });
                return layout(e, .{ .w = got.w, .h = got.h });
            },
        }
    }
    layout(e, e.size);
}
fn adapt(e: *Editor, restored: bool, target: ?Rect) void {
    e.limit = limitFor(e.window, target orelse Displays.area(e.window));
    const want = if (restored and e.stretches) call(Rect, call(Obj, e.window, "contentView", .{}), "frame", .{}).size else e.size;
    adjust(e, limitSize(want, e.limit));
    // Fit first. A huge frame moved to a narrow laptop display could still
    // have its largest intersection with the monitor it came from.
    if (target) |bounds| Displays.center(e.window, bounds);
    e.screen = call(?Obj, e.window, "screen", .{});
}
pub fn move(window: Obj, bounds: Rect) void {
    for (&editors) |*slot| if (slot.*) |*e| {
        if (e.window == window) return adapt(e, false, bounds);
    };
    Displays.center(window, bounds);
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
        .unit, .pd => {},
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
/// Drain one rejected editor per refresh so each can fall back to its host controls.
pub fn refresh(s: ?*const Session) ?u32 {
    part();
    for (&editors, 0..) |*slot, i| {
        const e = if (slot.*) |*x| x else continue;
        const gone = s != null and s.?.patch.find(e.module.id) != e.module;
        if (gone or !call(bool, e.window, "isVisible", .{}) and !call(bool, e.window, "isMiniaturized", .{})) {
            close(i);
            continue;
        }
        if (e.screen != call(?Obj, e.window, "screen", .{}) and !call(bool, e.window, "isMiniaturized", .{})) adapt(e, false, null);
        const have = call(Rect, call(Obj, e.window, "contentView", .{}), "frame", .{}).size;
        switch (e.module.state.plugin.core.?) {
            .live, .pd => unreachable,
            .unit => {
                const want = call(Rect, e.view, "frame", .{}).size;
                if (want.w >= 40 and want.h >= 20 and differ(want, e.size)) layout(e, want);
            },
            .clap, .vst3 => if (e.stretches and differ(have, e.viewport)) adjust(e, limitSize(have, e.limit)),
        }
    }
    if (s) |session| for (session.patch.modules.items) |m| {
        const x = isolated(m) orelse continue;
        if (x.shared.windows.failed.load(.acquire) and x.shared.windows.failed.swap(false, .acq_rel) and x.shared.windows.wanted.load(.acquire)) return m.id;
    };
    return null;
}
fn isolated(m: *const Module) ?*Plugin.Live {
    if (m.state != .plugin) return null;
    const c = m.state.plugin.core orelse return null;
    return if (c == .live and !c.live.failed.load(.acquire)) c.live else null;
}
/// Run by the host and by each worker on its own AppKit thread.
pub fn relocate(force: bool) void {
    for (&editors) |*slot| if (slot.*) |*e| {
        if (force) {
            if (call(bool, e.window, "isMiniaturized", .{})) call(void, e.window, "deminiaturize:", .{@as(?Obj, null)});
            adapt(e, false, Displays.primary());
            call(void, e.window, "orderFront:", .{@as(?Obj, null)});
        } else {
            Displays.recover(e.window, false);
            adapt(e, false, null);
            Displays.recover(e.window, false);
        }
    };
}
fn moveAll(s: *const Session, force: bool) void {
    relocate(force);
    for (s.patch.modules.items) |m| {
        const x = isolated(m) orelse continue;
        x.shared.windows.move(force);
    }
}
pub fn recover(s: *const Session) void {
    moveAll(s, true);
}
pub fn checkDisplays(s: *const Session) void {
    moveAll(s, false);
}
fn differ(a: Size, b: Size) bool {
    return @abs(a.w - b.w) > 0.5 or @abs(a.h - b.h) > 0.5;
}
/// Whether there is one. What somebody does in there is only known to the plug-in.
pub fn remote(s: *const Session) bool {
    for (s.patch.modules.items) |m| {
        const x = isolated(m) orelse continue;
        if (x.shared.editor.load(.acquire)) return true;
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
    _ = refresh(null);
}
pub fn pool() Obj {
    return call(Obj, class("NSAutoreleasePool"), "new", .{});
}
pub fn drain(p: Obj) void {
    call(void, p, "drain", .{});
}

test {
    _ = Plugin.Live;
}

test "editor frame memory separates formats and instances" {
    const alloc = std.testing.allocator;
    const text = "000102030405060708090a0b0c0d0e0f";
    const id = Plugin.Id.parse(.clap, text).?;
    const one = try frameName(id, 42, alloc);
    defer alloc.free(one);
    const again = try frameName(Plugin.Id.parse(.clap, text).?, 42, alloc);
    defer alloc.free(again);
    const two = try frameName(id, 43, alloc);
    defer alloc.free(two);
    const vst = try frameName(Plugin.Id.parse(.vst3, text).?, 42, alloc);
    defer alloc.free(vst);
    try std.testing.expectEqualStrings(one, again);
    try std.testing.expect(!std.mem.eql(u8, one, two));
    try std.testing.expect(!std.mem.eql(u8, one, vst));
}

test "editor preserves native fixed controls in a scrollable window on a smaller screen" {
    const local_pool = pool();
    defer drain(local_pool);
    _ = call(Obj, class("NSApplication"), "sharedApplication", .{});
    const size = Size{ .w = 640, .h = 480 };
    const small = Size{ .w = 350, .h = 222 };
    try std.testing.expectEqual(Size{ .w = 296, .h = 222 }, limitSize(size, small));
    try std.testing.expectEqual(size, limitSize(size, .{ .w = 1920, .h = 1080 }));
    const window = call(Obj, call(Obj, class("NSWindow"), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ rectOf(size), @as(usize, 7), @as(usize, 2), true });
    call(void, window, "setReleasedWhenClosed:", .{false});
    defer call(void, window, "release", .{});
    defer call(void, window, "close", .{});
    const content = call(Obj, window, "contentView", .{});
    call(void, content, "setAutoresizesSubviews:", .{false});
    const view = call(Obj, call(Obj, class("NSView"), "alloc", .{}), "initWithFrame:", .{rectOf(size)});
    call(void, content, "addSubview:", .{view});
    call(void, view, "release", .{});
    var e = Editor{ .module = undefined, .window = window, .view = view, .size = size, .viewport = size, .limit = size };
    adapt(&e, false, call(Rect, window, "frameRectForContentRect:", .{rectOf(small)}));
    try std.testing.expect(e.scroll != null);
    try std.testing.expect(call(?Obj, e.scroll.?, "documentView", .{}) == view);
    try std.testing.expectEqual(small, call(Rect, content, "frame", .{}).size);
    try std.testing.expectEqual(size, call(Rect, view, "frame", .{}).size);
    adapt(&e, false, call(Rect, window, "frameRectForContentRect:", .{rectOf(size)}));
    try std.testing.expect(e.scroll == null);
    try std.testing.expect(call(?Obj, view, "superview", .{}) == content);
    try std.testing.expectEqual(size, call(Rect, content, "frame", .{}).size);
    try std.testing.expectEqual(size, call(Rect, view, "frame", .{}).size);
}

extern fn getenv(name: [*:0]const u8) ?[*:0]const u8;

// Opt in separately from the audio-only worker tests. This opens a real
// native window in another process for the duration of the test.
test "isolated editor recovers and follows an Audio Unit through removal, undo and project changes" {
    const exe = std.mem.span(getenv("SYMBIOSIS_TEST_EDITOR_WORKER") orelse return error.SkipZigTest);
    const local_pool = pool();
    defer drain(local_pool);
    const alloc = std.testing.allocator;
    const previous = Plugin.Live.setup;
    Plugin.Live.setup = .{ .io = std.testing.io, .exe = exe };
    defer Plugin.Live.setup = previous;
    const session = try Session.create(alloc, 48000);
    defer session.destroy();
    const code = Plugin.Unit.code;
    const lowpass = Plugin.Entry{ .id = .{ .unit = .{ .type = code("aufx"), .subtype = code("lpas"), .maker = code("appl") } }, .sort = .effect };
    const m = try session.addPlugin(&lowpass, 1);
    try session.history.mark(session);
    const x = isolated(m) orelse return error.NoWorker;
    try open(m, alloc);
    try waitForEditor(session, x, true);
    try std.testing.expect(remote(session));
    try std.testing.expect(!any());
    checkDisplays(session);
    recover(session);
    for (0..1000) |_| {
        if (x.shared.windows.moves.load(.acquire) == 0) break;
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    } else return error.WorkerStalled;
    alloc.free(try x.save(alloc));
    try std.testing.expect(remote(session));
    try session.removeModule(m.id);
    try session.history.mark(session);
    try std.testing.expect(session.patch.find(m.id) == null);
    try std.testing.expect(!remote(session));
    try waitForEditor(session, x, false);
    alloc.free(try x.save(alloc));

    // The undo state keeps this exact instance and its worker. Undo does
    // not ask it to show a window, but the user can reopen the same one.
    try std.testing.expect(try session.history.undo(session));
    try std.testing.expect(session.patch.find(m.id) == m);
    try std.testing.expect(isolated(m) == x and !remote(session));
    try open(m, alloc);
    try waitForEditor(session, x, true);
    try std.testing.expect(try session.history.redo(session));
    try waitForEditor(session, x, false);

    try std.testing.expect(try session.history.undo(session));
    try open(m, alloc);
    try waitForEditor(session, x, true);
    const other = try Session.create(alloc, 48000);
    defer other.destroy();
    try session.trade(other);
    try std.testing.expect(other.patch.find(m.id) == m);
    try waitForEditor(session, x, false);
    alloc.free(try x.save(alloc));
}

fn waitForEditor(session: *Session, x: *Plugin.Live, showing: bool) !void {
    try std.testing.expectEqual(showing, x.shared.windows.wanted.load(.acquire));
    for (0..1000) |_| {
        try std.testing.expect(refresh(session) == null);
        if (x.shared.editor.load(.acquire) == showing) return;
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.WorkerStalled;
}
