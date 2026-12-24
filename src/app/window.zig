//! The Mac window. AppKit owns events and compositing. Main thread only.
const std = @import("std");
const Ui = @import("ui.zig");
const Screen = @import("screen.zig");
const Session = @import("session.zig");
const Audio = @import("audio.zig");
const Midi = @import("midi.zig");
const Input = @import("input.zig");
const Project = @import("project.zig");
const Greeting = @import("greeting.zig");
const Recorder = @import("recorder.zig");
const Collect = @import("collect.zig");
const Editor = @import("editor.zig");
const cocoa = @import("cocoa.zig");
const Module = @import("../rack/module.zig");
const Obj = cocoa.Obj;
const Text = cocoa.Text;
const Point = cocoa.Point;
const Size = cocoa.Size;
const Rect = cocoa.Rect;
const call = cocoa.call;
const string = cocoa.string;
const objc_getClass = cocoa.objc_getClass;
const sel_registerName = cocoa.sel_registerName;

extern fn objc_allocateClassPair(base: Obj, name: Text, extra: usize) ?Obj;
extern fn objc_registerClassPair(cls: Obj) void;
extern fn class_getInstanceMethod(cls: Obj, sel: Obj) ?Obj;
extern fn class_addMethod(cls: Obj, sel: Obj, imp: *const anyopaque, encoding: Text) bool;
extern const kCGColorSpaceSRGB: Obj;
extern const kIOSurfaceColorSpace: Obj;
extern fn NSHomeDirectory() Obj;
extern fn CFRunLoopGetMain() Obj;
extern fn CFRunLoopAddSource(loop: Obj, source: Obj, mode: Obj) void;
extern fn CFRunLoopRemoveSource(loop: Obj, source: Obj, mode: Obj) void;
extern fn CFRunLoopSourceCreate(alloc: ?Obj, order: isize, context: *SourceContext) ?Obj;
extern fn CFRunLoopSourceSignal(source: Obj) void;
extern fn CFRunLoopWakeUp(loop: Obj) void;
extern const kCFRunLoopCommonModes: Obj;
const SourceContext = extern struct { version: isize = 0, info: ?*anyopaque = null, unused: [7]?*const anyopaque = @splat(null), perform: *const fn (?*anyopaque) callconv(.c) void };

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
/// The pictures that the window shows. The system reads one of them while the
/// next one is written.
var sheets: [3]?Sheet = @splat(null);
const Sheet = struct { surface: Obj, w: usize, h: usize };
/// The first of the files that are dragged in from the Finder.
var guest: @import("ui/files.zig").File = .{ .path = "", .name = "" };
/// Rings when a MIDI device turns something.
var bell: ?Obj = null;
/// Where the folders of the browser are remembered, and the one for exports.
const folders_key = "SoundFolders";
const exports_key = "ExportFolder";
var exports: []u8 = &.{};
/// Keeps the computer awake while an export is under way.
var activity: ?Obj = null;

pub fn run(system: std.Io, alloc: std.mem.Allocator, s: *Session, device: ?*Audio, input: ?*Input, midi: ?*Midi, file: ?[]const u8) !void {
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
    ui.* = .{ .midi = midi, .input = input, .io = system };
    defer {
        ui.deinit(s);
        alloc.destroy(ui);
    }
    if (device == null) ui.status = "No audio output. Connect one and open Symbiosis again.";
    const pool = call(Obj, call(Obj, objc_getClass("NSAutoreleasePool"), "alloc", .{}), "init", .{});
    defer call(void, pool, "drain", .{});
    const app = call(Obj, objc_getClass("NSApplication"), "sharedApplication", .{});
    _ = call(bool, app, "setActivationPolicy:", .{@as(isize, 0)});

    const class = objc_allocateClassPair(objc_getClass("NSView"), "SymbiosisView", 0) orelse return error.Window;
    inline for (.{ .{ "mouseDown:", &down }, .{ "mouseDragged:", &dragged }, .{ "mouseUp:", &up }, .{ "keyDown:", &keyDown }, .{ "keyUp:", &keyUp }, .{ "scrollWheel:", &wheel }, .{ "magnifyWithEvent:", &pinch }, .{ "refresh:", &refresh }, .{ "command:", &command }, .{ "windowDidResize:", &resized }, .{ "windowDidResignKey:", &resigned }, .{ "draggingExited:", &dragOut }, .{ "draggingEnded:", &dragOut }, .{ "quit:", &quit }, .{ "newProject:", &newProject }, .{ "openProject:", &openProject }, .{ "saveProject:", &saveProject }, .{ "saveProjectAs:", &saveProjectAs }, .{ "collectSounds:", &collectSounds } }) |m| _ = class_addMethod(class, sel_registerName(m[0]), @ptrCast(m[1]), "v@:@");
    inline for (.{ "acceptsFirstResponder", "isFlipped", "isOpaque", "wantsUpdateLayer" }) |name| _ = class_addMethod(class, sel_registerName(name), @ptrCast(&yes), "B@:");
    _ = class_addMethod(class, sel_registerName("acceptsFirstMouse:"), @ptrCast(&yesTo), "B@:@");
    _ = class_addMethod(class, sel_registerName("windowShouldClose:"), @ptrCast(&shouldClose), "B@:@");
    _ = class_addMethod(class, sel_registerName("applicationShouldTerminate:"), @ptrCast(&shouldTerminate), "Q@:@");
    _ = class_addMethod(class, sel_registerName("updateLayer"), @ptrCast(&updateLayer), "v@:");
    inline for (.{ "draggingEntered:", "draggingUpdated:" }) |name| _ = class_addMethod(class, sel_registerName(name), @ptrCast(&dragOver), "Q@:@");
    _ = class_addMethod(class, sel_registerName("performDragOperation:"), @ptrCast(&dropped), "B@:@");
    objc_registerClassPair(class);

    // There is only one project, so there is nothing to put into tabs.
    call(void, objc_getClass("NSWindow"), "setAllowsAutomaticWindowTabbing:", .{false});
    // As large as the display allows, but not larger than the layout asks for.
    const free = call(Rect, call(Obj, objc_getClass("NSScreen"), "mainScreen", .{}), "visibleFrame", .{}).size;
    const frame = Rect{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = std.math.clamp(free.w - 40, Screen.least.w, 1440), .h = std.math.clamp(free.h - 60, Screen.least.h, 900) } };
    view = call(Obj, call(Obj, class, "alloc", .{}), "initWithFrame:", .{frame});
    call(void, view, "setWantsLayer:", .{true});
    call(void, view, "registerForDraggedTypes:", .{call(Obj, objc_getClass("NSArray"), "arrayWithObject:", .{string("public.file-url")})});
    // Titled, closable, miniaturizable and resizable.
    window = call(Obj, call(Obj, objc_getClass("NSWindow"), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ frame, @as(usize, 15), @as(usize, 2), false });
    call(void, window, "setReleasedWhenClosed:", .{false});
    call(void, window, "setTitle:", .{string("Symbiosis")});
    call(void, window, "setContentView:", .{view});
    call(void, window, "setContentMinSize:", .{Size{ .w = Screen.least.w, .h = Screen.least.h }});
    // It may fill the display.
    call(void, window, "setCollectionBehavior:", .{@as(usize, 1 << 7)});
    call(void, window, "setDelegate:", .{view});
    call(void, app, "setDelegate:", .{view});
    _ = call(bool, window, "makeFirstResponder:", .{view});
    call(void, window, "center", .{});
    // Where it was the last time.
    _ = call(bool, window, "setFrameAutosaveName:", .{string("Symbiosis")});
    menu(app);
    folders();
    // Beside the user's music, and in the browser with it.
    const home = call(Obj, NSHomeDirectory(), "stringByAppendingPathComponent:", .{string("Music/Symbiosis/Recordings")});
    const recordings = try alloc.dupe(u8, std.mem.span(call(Text, home, "UTF8String", .{})));
    defer alloc.free(recordings);
    s.recorder.io = system;
    s.recorder.folder = recordings;
    defer s.recorder.folder = "";
    const chosen = call(?Obj, call(Obj, objc_getClass("NSUserDefaults"), "standardUserDefaults", .{}), "stringForKey:", .{string(exports_key)});
    exportTo(chosen orelse call(Obj, NSHomeDirectory(), "stringByAppendingPathComponent:", .{string("Music/Symbiosis/Exports")}));
    defer alloc.free(exports);
    // Only the program itself knows how to look into plug-ins.
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    defer ui.browser.plugins.deinit();
    ui.browser.plugins.setup = plugins(system, arena.allocator()) catch null;
    if (midi) |m| {
        // What each device is there for.
        const place_of = call(Obj, NSHomeDirectory(), "stringByAppendingPathComponent:", .{string("Library/Application Support/Symbiosis/midi.json")});
        m.remember(system, alloc, try arena.allocator().dupe(u8, std.mem.span(call(Text, place_of, "UTF8String", .{}))));
        var context = SourceContext{ .perform = &rung };
        bell = CFRunLoopSourceCreate(null, 0, &context);
        if (bell) |b| CFRunLoopAddSource(CFRunLoopGetMain(), b, kCFRunLoopCommonModes);
        m.bell.store(&ring, .release);
    }
    defer if (midi) |m| {
        m.bell.store(null, .release);
        // The name of the file goes with this function.
        m.io = null;
        if (bell) |b| CFRunLoopRemoveSource(CFRunLoopGetMain(), b, kCFRunLoopCommonModes);
    };
    fit();
    if (file) |f| open(f);
    try session.history.mark(session);
    const timer = call(Obj, objc_getClass("NSTimer"), "scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:", .{ @as(f64, 1.0 / 30.0), view, sel_registerName("refresh:"), @as(?Obj, null), true });
    // Keep drawing while the window is resized or a menu is open.
    call(void, call(Obj, objc_getClass("NSRunLoop"), "currentRunLoop", .{}), "addTimer:forMode:", .{ timer, string("NSEventTrackingRunLoopMode") });
    defer Editor.closeAll();
    ui.draw(session);
    call(void, window, "makeKeyAndOrderFront:", .{@as(?Obj, null)});
    call(void, app, "activateIgnoringOtherApps:", .{true});
    call(void, app, "run", .{});
    call(void, timer, "invalidate", .{});
}
/// CoreMIDI's thread. A knob on a device should not wait for the next picture.
fn ring() void {
    CFRunLoopSourceSignal(bell orelse return);
    CFRunLoopWakeUp(CFRunLoopGetMain());
}
fn rung(_: ?*anyopaque) callconv(.c) void {
    if (Ui.Map.hear(ui, session)) awake = @max(awake, 1);
}
/// Where to look for plug-ins, the user's own before those for everyone.
fn plugins(system: std.Io, a: std.mem.Allocator) !@import("plugins.zig").Setup {
    var places: std.ArrayList([]const u8) = .empty;
    var buf: [1024]u8 = undefined;
    for ([_]bool{ true, false }) |own| for ([_]bool{ true, false }) |clap| try places.append(a, try a.dupe(u8, try Module.Plugin.place(&buf, own, clap)));
    const home = call(Obj, NSHomeDirectory(), "stringByAppendingPathComponent:", .{string("Library/Application Support/Symbiosis/plugins.json")});
    return .{
        .io = system,
        .places = places.items,
        .file = try a.dupe(u8, std.mem.span(call(Text, home, "UTF8String", .{}))),
        .program = try a.dupe([]const u8, &.{ try std.process.executablePathAlloc(system, a), "scan" }),
    };
}
fn menu(app: Obj) void {
    const new = struct {
        fn f(class: Text) Obj {
            return call(Obj, objc_getClass(class), "new", .{});
        }
    }.f;
    const bar = new("NSMenu");
    // With a command key, and Shift, Option or Control if it says so.
    const shift = 1 << 17;
    const control = 1 << 18;
    const option = 1 << 19;
    const held = 1 << 20;
    const Item = struct { title: ?Text, action: Text = "command:", key: Text = "", with: usize = 0, what: ?Ui.Command = null };
    const line: Item = .{ .title = null };
    for ([_]Text{ "Symbiosis", "File", "Edit", "Create", "View", "Window" }, [_][]const Item{
        &.{ .{ .title = "About Symbiosis", .action = "orderFrontStandardAboutPanel:" }, line, .{ .title = "Hide Symbiosis", .action = "hide:", .key = "h" }, .{ .title = "Hide Others", .action = "hideOtherApplications:", .key = "h", .with = option }, .{ .title = "Show All", .action = "unhideAllApplications:" }, line, .{ .title = "Quit Symbiosis", .action = "quit:", .key = "q" } },
        &.{ .{ .title = "New", .action = "newProject:", .key = "n" }, .{ .title = "Open…", .action = "openProject:", .key = "o" }, line, .{ .title = "Save", .action = "saveProject:", .key = "s" }, .{ .title = "Save As…", .action = "saveProjectAs:", .key = "s", .with = shift }, .{ .title = "Collect Sounds", .action = "collectSounds:" }, line, .{ .title = "Export Audio…", .key = "r", .with = shift, .what = .bounce } },
        &.{ .{ .title = "Undo", .key = "z", .what = .undo }, .{ .title = "Redo", .key = "z", .with = shift, .what = .redo }, line, .{ .title = "Cut", .key = "x", .what = .cut }, .{ .title = "Copy", .key = "c", .what = .copy }, .{ .title = "Paste", .key = "v", .what = .paste }, .{ .title = "Duplicate", .key = "d", .what = .duplicate }, .{ .title = "Delete", .what = .delete }, .{ .title = "Select All Notes", .key = "a", .what = .all }, line, .{ .title = "Rename", .key = "r", .what = .rename }, .{ .title = "Search the Browser", .key = "f", .what = .search } },
        &.{ .{ .title = "MIDI Track", .key = "t", .with = shift, .what = .midi_track }, .{ .title = "Audio Track", .key = "t", .what = .audio_track }, .{ .title = "Return Track", .key = "t", .with = option, .what = .return_track }, line, .{ .title = "Clip", .key = "m", .with = shift, .what = .new_clip }, line, .{ .title = "Record Takes of a Sound", .key = "e", .with = shift, .what = .takes }, .{ .title = "Flatten the Takes", .key = "e", .with = option, .what = .flatten } },
        &.{ .{ .title = "Grid or Rack", .key = "1", .what = .page }, .{ .title = "Clip or Devices", .key = "2", .what = .tab }, .{ .title = "Automation", .key = "4", .what = .automation }, .{ .title = "Resume Automation", .key = "a", .with = shift, .what = .regain }, line, .{ .title = "Browser", .key = "b", .with = option, .what = .browser }, .{ .title = "Lower Part", .key = "l", .with = option, .what = .detail }, line, .{ .title = "Computer Keys Play Notes", .key = "k", .what = .keyboard }, .{ .title = "MIDI Map", .key = "m", .what = .map }, .{ .title = "MIDI Devices", .key = "3", .what = .midi }, .{ .title = "Follow a MIDI Clock", .what = .follow }, line, .{ .title = "Full Screen", .action = "toggleFullScreen:", .key = "f", .with = control } },
        &.{ .{ .title = "Minimize", .action = "performMiniaturize:" }, .{ .title = "Zoom", .action = "performZoom:" } },
    }) |title, items| {
        const slot = new("NSMenuItem");
        const list = call(Obj, call(Obj, objc_getClass("NSMenu"), "alloc", .{}), "initWithTitle:", .{string(title)});
        for (items) |i| {
            const text = i.title orelse {
                call(void, list, "addItem:", .{call(Obj, objc_getClass("NSMenuItem"), "separatorItem", .{})});
                continue;
            };
            const item = call(Obj, call(Obj, objc_getClass("NSMenuItem"), "alloc", .{}), "initWithTitle:action:keyEquivalent:", .{ string(text), sel_registerName(i.action), string(i.key) });
            call(void, item, "setKeyEquivalentModifierMask:", .{held | i.with});
            if (i.what) |w| call(void, item, "setTag:", .{@as(isize, @backingInt(w))});
            // What the system knows by itself finds its own way.
            if (class_getInstanceMethod(call(Obj, view, "class", .{}), sel_registerName(i.action)) != null) call(void, item, "setTarget:", .{view});
            call(void, list, "addItem:", .{item});
        }
        call(void, slot, "setSubmenu:", .{list});
        call(void, bar, "addItem:", .{slot});
    }
    call(void, app, "setMainMenu:", .{bar});
}
/// Leaves the run loop, so that the audio device is closed in order.
fn leave() bool {
    if (ui.exports.job) |j| {
        const live = j.live();
        if (ask(if (live) "Quit while a performance is recorded?" else "Quit before the export is finished?", if (live) "It ends here. What was played until now is kept." else "It ends here, and its files are not kept.", &.{ "Cancel", "Quit" }) == .first) return false;
    }
    if (!settled()) return false;
    const app = call(Obj, objc_getClass("NSApplication"), "sharedApplication", .{});
    call(void, app, "stop:", .{@as(?Obj, null)});
    // It only ends after another event, and from the Dock none has to come.
    call(void, app, "postEvent:atStart:", .{ cocoa.nudge(), true });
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
    Recorder.settle(session);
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
fn choose(panel: Obj, kinds: []const Text) ?[:0]u8 {
    const types = call(Obj, objc_getClass("NSMutableArray"), "array", .{});
    for (kinds) |k| call(void, types, "addObject:", .{string(k)});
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
    ui.exports.song = if (to) |p| std.fs.path.stem(p) else "";
    const name = if (to) |p| string(p) else string("Symbiosis");
    call(void, window, "setTitle:", .{call(Obj, call(Obj, name, "lastPathComponent", .{}), "stringByDeletingPathExtension", .{})});
}
fn store(elsewhere: bool) bool {
    var to = if (elsewhere) null else path;
    if (to == null) {
        const panel = call(Obj, objc_getClass("NSSavePanel"), "savePanel", .{});
        call(void, panel, "setNameFieldStringValue:", .{string("Untitled")});
        to = choose(panel, &.{Project.extension}) orelse return false;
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
    // The tracks that a performance is taken from are about to go.
    Ui.Exports.part(ui);
    session.become(fresh) catch |e| {
        fresh.destroy();
        return e;
    };
    const text = try Project.write(gpa, session);
    gpa.free(saved);
    saved = text;
    ui.reset();
    try session.history.mark(session);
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
    begin(Greeting.empty(gpa, session.engine.rate) catch |e| return complain("There is no new project.", e)) catch |e| return complain("There is no new project.", e);
    rename(null);
}
fn openProject(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (!settled()) return;
    const name = choose(call(Obj, objc_getClass("NSOpenPanel"), "openPanel", .{}), &.{Project.extension}) orelse return;
    defer gpa.free(name);
    open(name);
}
fn saveProject(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    _ = store(false);
}
fn saveProjectAs(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    _ = store(true);
}
/// Copies all sounds into a folder beside the project, which is saved with that.
fn collectSounds(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (path == null and !store(false)) return;
    const done = Collect.collect(io, gpa, session, path.?) catch |e| {
        if (e == error.Recording) return ui.say(e);
        return complain("Not all sounds were collected.", e);
    };
    if (!store(false)) return;
    ui.status = Collect.says(done, path.?, &collected);
    awake = 3;
}
/// Room for what is said about it.
var collected: [240]u8 = undefined;
fn location(event: Obj) [2]i32 {
    return place(call(Point, event, "locationInWindow", .{}));
}
fn place(in_window: Point) [2]i32 {
    const at = call(Point, view, "convertPoint:fromView:", .{ in_window, @as(?Obj, null) });
    const k = @as(f64, @floatFromInt(ui.screen.w)) / call(Rect, view, "bounds", .{}).size.w;
    return .{ @intFromFloat(at.x * k), @intFromFloat(at.y * k) };
}
/// Follows the size of the window.
fn fit() void {
    const size = call(Rect, view, "bounds", .{}).size;
    ui.screen.resize(@intFromFloat(size.w), @intFromFloat(size.h));
}
fn resized(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    fit();
    ui.draw(session);
    call(void, view, "setNeedsDisplay:", .{true});
}
fn resigned(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    ui.letGo(session);
}
fn command(_: Obj, _: Obj, item: Obj) callconv(.c) void {
    ui.command(session, @fromBackingInt(@intCast(call(isize, item, "tag", .{}))));
    awake = 3;
}
fn shifted(event: Obj) bool {
    return call(usize, event, "modifierFlags", .{}) & 1 << 17 != 0;
}
/// Shift and Option change what the mouse does.
fn modify(event: Obj) void {
    ui.fine = shifted(event);
    ui.twin = call(usize, event, "modifierFlags", .{}) & 1 << 19 != 0;
}
fn down(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    const at = location(event);
    modify(event);
    ui.down(session, at[0], at[1], @intCast(@max(1, call(isize, event, "clickCount", .{}))));
    awake = 3;
}
fn dragged(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    const at = location(event);
    modify(event);
    ui.move(session, at[0], at[1]);
    awake = 3;
}
fn up(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    const at = location(event);
    modify(event);
    ui.up(session, at[0], at[1]);
    awake = 3;
}
fn wheel(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    // A mouse with a plain wheel counts in lines instead of points.
    const k: f64 = if (call(bool, event, "hasPreciseScrollingDeltas", .{})) 1 else 12;
    const dx = call(f64, event, "scrollingDeltaX", .{}) * k;
    const dy = call(f64, event, "scrollingDeltaY", .{}) * k;
    const at = location(event);
    // With the Command key it zooms.
    if (call(usize, event, "modifierFlags", .{}) & 1 << 20 != 0) ui.zoom(session, at[0], at[1], @exp(dy / 100)) else ui.wheel(session, at[0], at[1], @intFromFloat(-dx), @intFromFloat(-dy));
    awake = 3;
}
fn pinch(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    const at = location(event);
    ui.zoom(session, at[0], at[1], @exp(call(f64, event, "magnification", .{})));
    awake = 3;
}
fn letterOf(event: Obj) ?u16 {
    const text = call(Obj, event, "charactersIgnoringModifiers", .{});
    return if (call(usize, text, "length", .{}) == 0) null else call(u16, text, "characterAtIndex:", .{@as(usize, 0)});
}
fn keyDown(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    // Those with a command key belong to the menus.
    if (call(usize, event, "modifierFlags", .{}) & 1 << 20 != 0) return;
    const ch = letterOf(event) orelse return;
    // Only the arrows and what is typed repeat.
    if (call(bool, event, "isARepeat", .{}) and ui.typing == .none and (ch < 0xf700 or ch > 0xf703)) return;
    awake = 3;
    _ = ui.key(session, ch, .{ .shift = shifted(event), .text = std.mem.span(call(Text, call(Obj, event, "characters", .{}), "UTF8String", .{})) });
}
fn keyUp(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    if (letterOf(event)) |ch| ui.release(session, ch);
}
/// The folders of the browser: where sounds usually are, and those that were
/// added.
fn folders() void {
    const files = call(Obj, objc_getClass("NSFileManager"), "defaultManager", .{});
    const home = NSHomeDirectory();
    for ([_]Obj{ call(Obj, home, "stringByAppendingPathComponent:", .{string("Music")}), call(Obj, home, "stringByAppendingPathComponent:", .{string("Library/Audio/Apple Loops")}), string("/Library/Audio/Apple Loops") }) |p| {
        if (call(bool, files, "fileExistsAtPath:", .{p})) addFolder(p);
    }
    const own = call(?Obj, call(Obj, objc_getClass("NSUserDefaults"), "standardUserDefaults", .{}), "stringArrayForKey:", .{string(folders_key)}) orelse return;
    for (0..call(usize, own, "count", .{})) |i| addFolder(call(Obj, own, "objectAtIndex:", .{i}));
}
fn addFolder(p: Obj) void {
    ui.browser.files.add(gpa, std.mem.span(call(Text, p, "UTF8String", .{}))) catch {};
}
fn askFolder() ?Obj {
    const panel = call(Obj, objc_getClass("NSOpenPanel"), "openPanel", .{});
    call(void, panel, "setCanChooseDirectories:", .{true});
    call(void, panel, "setCanChooseFiles:", .{false});
    call(void, panel, "setCanCreateDirectories:", .{true});
    if (call(isize, panel, "runModal", .{}) != 1) return null;
    return call(?Obj, call(?Obj, panel, "URL", .{}) orelse return null, "path", .{});
}
/// The folder that exports go to. It is made with the first of them.
fn exportTo(p: Obj) void {
    const own = gpa.dupe(u8, std.mem.span(call(Text, p, "UTF8String", .{}))) catch return;
    gpa.free(exports);
    exports = own;
    ui.exports.folder = own;
}
fn chooseExports() void {
    const p = askFolder() orelse return;
    exportTo(p);
    call(void, call(Obj, objc_getClass("NSUserDefaults"), "standardUserDefaults", .{}), "setObject:forKey:", .{ p, string(exports_key) });
}
/// Shows the newest file in the Finder, or the folder.
fn reveal() void {
    const space = call(Obj, objc_getClass("NSWorkspace"), "sharedWorkspace", .{});
    const file: ?Obj = if (ui.exports.made.items.len > 0) stringOf(ui.exports.made.items[0].file.path) else null;
    if (file) |f| if (call(bool, space, "selectFile:inFileViewerRootedAtPath:", .{ f, string("") })) return;
    if (!call(bool, space, "openFile:", .{stringOf(exports) orelse return})) ui.status = "There is no export in this folder yet.";
}
fn stringOf(text: []const u8) ?Obj {
    const z = gpa.dupeSentinel(u8, text, 0) catch return null;
    defer gpa.free(z);
    return string(z);
}
/// An export does not mind that nobody touches the computer.
fn stayAwake(on: bool) void {
    if (on == (activity != null)) return;
    const process = call(Obj, objc_getClass("NSProcessInfo"), "processInfo", .{});
    if (activity) |a| {
        activity = null;
        call(void, process, "endActivity:", .{a});
        call(void, a, "release", .{});
    } else {
        // Somebody asked for it, and waits for it.
        const a = call(?Obj, process, "beginActivityWithOptions:reason:", .{ @as(u64, 0x00ffffff), string("Exporting audio") }) orelse return;
        activity = call(Obj, a, "retain", .{});
    }
}
/// Asks for a folder, and remembers it.
fn chooseFolder() void {
    const p = askFolder() orelse return;
    addFolder(p);
    const defaults = call(Obj, objc_getClass("NSUserDefaults"), "standardUserDefaults", .{});
    const all = call(Obj, objc_getClass("NSMutableArray"), "array", .{});
    if (call(?Obj, defaults, "stringArrayForKey:", .{string(folders_key)})) |old| call(void, all, "addObjectsFromArray:", .{old});
    if (!call(bool, all, "containsObject:", .{p})) call(void, all, "addObject:", .{p});
    call(void, defaults, "setObject:forKey:", .{ all, string(folders_key) });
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
    if (ui.tick(session)) awake = 3;
    stayAwake(ui.exports.job != null);
    Editor.refresh(session);
    if (ui.asked) |id| {
        ui.asked = null;
        awake = 3;
        if (session.patch.find(id)) |m| Editor.open(m, session.engine.alloc) catch {
            ui.status = "This plugin has no window.";
        };
    }
    if (ui.wants) |what| {
        ui.wants = null;
        awake = 3;
        // What macOS counts as sound, and the raw blocks of the console.
        if (what == .folder) chooseFolder() else if (what == .exports) chooseExports() else if (what == .reveal) reveal() else if (choose(call(Obj, objc_getClass("NSOpenPanel"), "openPanel", .{}), &.{ "public.audio", "brr" })) |name| {
            defer gpa.free(name);
            ui.status = "";
            ui.receive(session, &.{name}, switch (what) {
                .sample => |id| .{ .sampler = id },
                .sound => |spot| .{ .cell = spot },
                .folder, .exports, .reveal => unreachable,
            }) catch |e| complain("The sound was not loaded.", e);
            session.history.mark(session) catch {};
        }
    }
    if (session.busy()) awake = 3;
    if (awake == 0) return;
    awake -= 1;
    ui.draw(session);
    call(void, view, "setNeedsDisplay:", .{true});
}
/// Files from the Finder. Shows where they would go. 1 asks for a copy, which
/// is what the arrow shows.
fn dragOver(_: Obj, _: Obj, info: Obj) callconv(.c) usize {
    const at = place(call(Point, info, "draggingLocation", .{}));
    ui.drag = .{ .carry = .{ .what = .{ .pick = .{ .file = &guest } }, .x = at[0], .y = at[1], .moved = true } };
    awake = 3;
    return 1;
}
fn dragOut(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (ui.drag == .carry and ui.drag.carry.what == .pick and ui.drag.carry.what.pick == .file and ui.drag.carry.what.pick.file == &guest) ui.drag = .none;
    awake = 3;
}
fn dropped(_: Obj, _: Obj, info: Obj) callconv(.c) bool {
    const at = place(call(Point, info, "draggingLocation", .{}));
    ui.drag = .none;
    const classes = call(Obj, objc_getClass("NSArray"), "arrayWithObject:", .{objc_getClass("NSURL")});
    const urls = call(?Obj, call(Obj, info, "draggingPasteboard", .{}), "readObjectsForClasses:options:", .{ classes, @as(?Obj, null) }) orelse return false;
    var paths: [@import("../rack/drum.zig").pads][]const u8 = undefined;
    var n: usize = 0;
    for (0..call(usize, urls, "count", .{})) |i| {
        const url = call(Obj, urls, "objectAtIndex:", .{i});
        if (n == paths.len or !call(bool, url, "isFileURL", .{})) continue;
        const name = call(?Obj, url, "path", .{}) orelse continue;
        paths[n] = std.mem.span(call(Text, name, "UTF8String", .{}));
        n += 1;
    }
    if (n == 0) return false;
    ui.drop(session, at[0], at[1], paths[0..n]);
    awake = 3;
    return true;
}
/// Hands the picture over to the system, which only has to show it.
fn updateLayer(obj: Obj, _: Obj) callconv(.c) void {
    const g = &ui.screen;
    if (g.pixels.len == 0) return;
    const surface = blank(g.columns, g.rows) orelse {
        // All of them are still in use, so this is for the next time.
        awake = @max(awake, 1);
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
    call(void, call(Obj, obj, "layer", .{}), "setContents:", .{surface});
}
/// A surface of this size that nobody looks at.
fn blank(w: usize, h: usize) ?Obj {
    for (&sheets) |*sheet| {
        if (sheet.*) |old| {
            if (call(bool, old.surface, "isInUse", .{})) continue;
            if (old.w == w and old.h == h) return old.surface;
            call(void, old.surface, "release", .{});
            sheet.* = null;
        }
        const about = call(Obj, objc_getClass("NSMutableDictionary"), "dictionary", .{});
        for ([_]Text{ "IOSurfaceWidth", "IOSurfaceHeight", "IOSurfaceBytesPerElement", "IOSurfacePixelFormat" }, [_]usize{ w, h, 4, std.mem.readInt(u32, "BGRA", .big) }) |name, v| {
            call(void, about, "setObject:forKey:", .{ call(Obj, objc_getClass("NSNumber"), "numberWithUnsignedInteger:", .{v}), string(name) });
        }
        const surface = call(?Obj, call(Obj, objc_getClass("IOSurface"), "alloc", .{}), "initWithProperties:", .{about}) orelse return null;
        call(void, surface, "setAttachment:forKey:", .{ kCGColorSpaceSRGB, kIOSurfaceColorSpace });
        sheet.* = .{ .surface = surface, .w = w, .h = h };
        return surface;
    }
    return null;
}
