//! The Mac window. AppKit owns events and compositing. Main thread only.
const std = @import("std");
const Ui = @import("ui.zig");
const Fm1 = @import("../fm1/exchange.zig");
const Screen = @import("screen.zig");
const Displays = @import("displays.zig");
const Speech = @import("speech.zig");
const Layers = @import("layers.zig");
const Windows = @import("windows.zig");
const Session = @import("session.zig");
const Audio = @import("audio.zig");
const Midi = @import("midi.zig");
const Mts = @import("../rack/mts.zig");
const Nearby = @import("nearby.zig");
const Interface = @import("interface.zig");
const Locations = @import("locations.zig");
const Project = @import("project.zig");
const Daw = @import("dawproject.zig");
const Groovebox = @import("groovebox.zig");
const Greeting = @import("greeting.zig");
const Recorder = @import("recorder.zig");
const Files = @import("sound.zig");
const Collect = @import("collect.zig");
const Parcel = @import("parcel.zig");
const Editor = @import("editor.zig");
const Archive = @import("archive.zig");
const Marker = @import("marker.zig");
const Menus = @import("menus.zig");
const XdUpload = @import("xd_upload.zig");
const HelpWindow = @import("help_window.zig");
const cocoa = @import("cocoa.zig");
const Gamepad = @import("gamepad.zig");
const Module = @import("../rack/module.zig");
const Watershed = @import("watershed");
const Narrate = @import("narrate.zig");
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
extern fn NSHomeDirectory() Obj;
extern fn CFRunLoopGetMain() Obj;
extern fn CFRunLoopAddSource(loop: Obj, source: Obj, mode: Obj) void;
extern fn CFRunLoopRemoveSource(loop: Obj, source: Obj, mode: Obj) void;
extern fn CFRunLoopSourceCreate(alloc: ?Obj, order: isize, context: *SourceContext) ?Obj;
extern fn CFRunLoopSourceSignal(source: Obj) void;
extern fn CFRunLoopWakeUp(loop: Obj) void;
extern const kCFRunLoopCommonModes: Obj;
const SourceContext = extern struct { version: isize = 0, info: ?*anyopaque = null, unused: [7]?*const anyopaque = @splat(null), perform: *const fn (?*anyopaque) callconv(.c) void };

// The project window owns the session, clock and shared device updates.
var ui: *Ui = undefined;
var session: *Session = undefined;
var audio: ?*Audio = null;
var view: Obj = undefined;
var window: Obj = undefined;
var io: std.Io = undefined;
var gpa: std.mem.Allocator = undefined;
/// Only native projects have a save path. Versions and imports may suggest
/// a name and directory when the user first saves a copy.
var path: ?[:0]u8 = null;
var offer: ?[:0]u8 = null;
/// The one file that the song lives in, if it does. `path` is then in its working folder.
var pack: ?[]u8 = null;
/// What the title says.
var titled: u64 = 0;
/// Notices when the last start came to a sudden end.
var marker: Marker = .{};
/// Frames still to draw after the last thing that happened.
var awake: u32 = 1;
/// Last position in the project canvas. Layout can change under a still mouse.
var pointer: ?[2]i32 = null;
var speech: Speech = .{};
extern fn NSAccessibilityPostNotificationWithUserInfo(element: Obj, notification: Obj, info: Obj) void;
extern const NSAccessibilityAnnouncementRequestedNotification: Obj;
extern const NSAccessibilityAnnouncementKey: Obj;
var resize_cursor = false;
var split_cursor = false;
var layers: Layers = .{};
/// Calls `glide` with every picture of the display, as long as something moves. Without
/// the graphics processor there is none, and `refresh` draws alone.
var link: ?Obj = null;
/// When it has drawn last.
var glided: u64 = 0;
/// If somebody has set this, the graphics processor does not draw the windows.
const plain_key = "PlainDrawing";
const Rates = extern struct { least: f32, most: f32, best: f32 };
/// The first of the files that are dragged in from the Finder.
var guest: @import("ui/files.zig").File = .{ .path = "", .name = "" };
var guest_path: [1024]u8 = undefined;
/// While there is a game controller, it is asked more often than the window is drawn,
/// so that no short press is lost. Without one, this looks for one now and then.
var pads: ?Obj = null;
var pads_at: u64 = 0;
var looked: u32 = 0;
/// Rings when a MIDI device turns something.
var bell: ?Obj = null;
/// Rings when a controller on the network or over Bluetooth says something.
var near_bell: ?Obj = null;
/// Where the folders of the browser are remembered, the one for exports, and the
/// one of the network that takes sounds apart.
const folders_key = "SoundFolders";
const songs_key = "SongFolders";
const most_songs = 12;
const exports_key = "ExportFolder";
const size_key = "TextSize";
const network_key = "WatershedFolder";
var exports: []u8 = &.{};
/// Patches for Pd that somebody edits, if they have no other place.
var patches: []const u8 = "";
var network: []u8 = &.{};
/// Says how to get it.
const network_page = "https://github.com/ECOSYSTEM313/Symbiosis#taking-a-sound-apart";
/// Keeps the computer awake while an export or something else of that kind is
/// under way.
var activity: ?Obj = null;

pub fn run(system: std.Io, alloc: std.mem.Allocator, s: *Session, sockets: *Interface, midi: ?*Midi, file: ?[]const u8) !void {
    io = system;
    gpa = alloc;
    defer for ([_]?[:0]u8{ path, offer }) |x| if (x) |p| alloc.free(p);
    // The names of the folders outlive the interface. And nothing has ended as it
    // should before the last version is written.
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    defer marker.close();
    session = s;
    audio = sockets.audio;
    ui = try alloc.create(Ui);
    ui.* = .{ .midi = midi, .input = sockets.input, .interface = sockets, .io = system };
    defer {
        ui.deinit(s);
        alloc.destroy(ui);
    }
    const pool = call(Obj, call(Obj, objc_getClass("NSAutoreleasePool"), "alloc", .{}), "init", .{});
    defer call(void, pool, "drain", .{});
    const app = call(Obj, objc_getClass("NSApplication"), "sharedApplication", .{});
    _ = call(bool, app, "setActivationPolicy:", .{@as(isize, 0)});

    const class = objc_allocateClassPair(objc_getClass("NSView"), "SymbiosisView", 0) orelse return error.Window;
    inline for (.{ .{ "mouseDown:", &down }, .{ "mouseDragged:", &dragged }, .{ "mouseUp:", &up }, .{ "keyDown:", &keyDown }, .{ "keyUp:", &keyUp }, .{ "scrollWheel:", &wheel }, .{ "magnifyWithEvent:", &pinch }, .{ "refresh:", &refresh }, .{ "hearPad:", &hearPad }, .{ "glide:", &glide }, .{ "command:", &command }, .{ "windowAction:", &windowAction }, .{ "applicationDidChangeScreenParameters:", &displaysChanged }, .{ "windowDidChangeBackingProperties:", &resized }, .{ "windowDidResize:", &resized }, .{ "windowDidResignKey:", &resigned }, .{ "draggingExited:", &dragOut }, .{ "draggingEnded:", &dragOut }, .{ "quit:", &quit }, .{ "newProject:", &newProject }, .{ "openProject:", &openProject }, .{ "openAsleep:", &openAsleep }, .{ "saveProject:", &saveProject }, .{ "saveProjectAs:", &saveProjectAs }, .{ "collectSounds:", &collectSounds }, .{ "collectAll:", &collectAll }, .{ "importDAWproject:", &importDAWproject }, .{ "exportDAWproject:", &exportDAWproject }, .{ "exportGroovebox:", &exportGroovebox } }) |m| _ = class_addMethod(class, sel_registerName(m[0]), @ptrCast(m[1]), "v@:@");
    inline for (.{ "acceptsFirstResponder", "isFlipped", "isOpaque", "wantsUpdateLayer" }) |name| _ = class_addMethod(class, sel_registerName(name), @ptrCast(&yes), "B@:");
    _ = class_addMethod(class, sel_registerName("acceptsFirstMouse:"), @ptrCast(&yesTo), "B@:@");
    _ = class_addMethod(class, sel_registerName("windowShouldClose:"), @ptrCast(&shouldClose), "B@:@");
    _ = class_addMethod(class, sel_registerName("applicationShouldTerminate:"), @ptrCast(&shouldTerminate), "Q@:@");
    _ = class_addMethod(class, sel_registerName("updateLayer"), @ptrCast(&updateLayer), "v@:");
    inline for (.{ "draggingEntered:", "draggingUpdated:" }) |name| _ = class_addMethod(class, sel_registerName(name), @ptrCast(&dragOver), "Q@:@");
    _ = class_addMethod(class, sel_registerName("performDragOperation:"), @ptrCast(&dropped), "B@:@");
    registerPointer(class);
    registerEdits(class);
    registerHelp(class);
    objc_registerClassPair(class);

    // There is only one project, so there is nothing to put into tabs.
    call(void, objc_getClass("NSWindow"), "setAllowsAutomaticWindowTabbing:", .{false});
    // As large as the display allows, but not larger than the layout asks for.
    const free = Displays.area(null).size;
    const frame = Rect{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = std.math.clamp(free.w - 40, Screen.least.w, 1440), .h = std.math.clamp(free.h - 60, Screen.least.h, 900) } };
    view = call(Obj, call(Obj, class, "alloc", .{}), "initWithFrame:", .{frame});
    call(void, view, "setWantsLayer:", .{true});
    call(void, view, "registerForDraggedTypes:", .{call(Obj, objc_getClass("NSArray"), "arrayWithObject:", .{string("public.file-url")})});
    // Titled, closable, miniaturizable and resizable.
    window = call(Obj, call(Obj, objc_getClass("NSWindow"), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ frame, @as(usize, 15), @as(usize, 2), false });
    call(void, window, "setReleasedWhenClosed:", .{false});
    call(void, window, "setTitle:", .{string("Symbiosis")});
    call(void, window, "setContentView:", .{view});
    trackPointer();
    defer clearPointer();
    call(void, window, "setContentMinSize:", .{Size{ .w = 780, .h = 500 }});
    // It may fill the display.
    call(void, window, "setCollectionBehavior:", .{@as(usize, 1 << 7)});
    call(void, window, "setDelegate:", .{view});
    _ = call(bool, window, "makeFirstResponder:", .{view});
    call(void, window, "center", .{});
    // Where it was the last time.
    _ = call(bool, window, "setFrameUsingName:", .{string("Symbiosis")});
    _ = call(bool, window, "setFrameAutosaveName:", .{string("Symbiosis")});
    Displays.recoverPane(window, false);
    Displays.larger = Displays.sizes[textSize()];
    if (!call(bool, call(Obj, objc_getClass("NSUserDefaults"), "standardUserDefaults", .{}), "boolForKey:", .{string(plain_key)})) Layers.glass = Layers.Glass.init() catch null;
    ui.screen.write(Layers.glass != null);
    defer layers.deinit();
    try Windows.start(window, ui, s, alloc, &awake);
    defer Windows.stop();
    call(void, app, "setDelegate:", .{view});
    defer call(void, app, "setDelegate:", .{@as(?Obj, null)});
    menu(app);
    defer HelpWindow.shutdown();
    folders();
    songFolders();
    // Beside the user's music, and in the browser with it.
    s.recorder.io = system;
    s.recorder.folder = try beside(arena.allocator(), "Music/Symbiosis/Recordings");
    defer s.recorder.folder = "";
    s.recorder.keeps = 60;
    const chosen = call(?Obj, call(Obj, objc_getClass("NSUserDefaults"), "standardUserDefaults", .{}), "stringForKey:", .{string(exports_key)});
    exportTo(chosen orelse stringOf(try beside(arena.allocator(), "Music/Symbiosis/Exports")) orelse return error.OutOfMemory);
    defer alloc.free(exports);
    ui.lab.shapes.folder = try beside(arena.allocator(), "Music/Symbiosis/Proteins");
    ui.bundles.folder = try beside(arena.allocator(), "Music/Symbiosis/Premade");
    ui.dj.path = try beside(arena.allocator(), "Music/Symbiosis/DJ Library.json");
    ui.presets.list.folder = try beside(arena.allocator(), "Music/Symbiosis/Presets");
    ui.presets.list.shared = .{ try beside(arena.allocator(), "Library/Audio/Presets"), "/Library/Audio/Presets" };
    ui.surfaces.shelf.folder = try beside(arena.allocator(), "Music/Symbiosis/Surfaces");
    if (Ui.Theme.Wardrobe.create(alloc)) |w| {
        ui.look.wardrobe = w;
        w.io = system;
        w.folder = try beside(arena.allocator(), "Music/Symbiosis/Skins");
        w.file = try beside(arena.allocator(), support ++ "look.json");
        w.read() catch {};
        if (w.last()) |*skin| ui.look.wear(skin);
        w.faceplates = w.stoodInPlates();
        ui.faceplates = w.faceplates;
        ui.rack_mode = switch (w.rack_mode) {
            1 => .core,
            2 => .strips,
            else => .panels,
        };
    } else |_| {}
    ui.board = .{ .put = &putText, .get = &getText };
    ui.streams.usual = try beside(arena.allocator(), support ++ "Watershed");
    if (call(?Obj, call(Obj, objc_getClass("NSBundle"), "mainBundle", .{}), "resourcePath", .{})) |p| ui.streams.bundled = try std.fmt.allocPrint(arena.allocator(), "{s}/Watershed", .{std.mem.span(call(Text, p, "UTF8String", .{}))});
    ui.versus.folder = try beside(arena.allocator(), support);
    if (call(?Obj, call(Obj, objc_getClass("NSUserDefaults"), "standardUserDefaults", .{}), "stringForKey:", .{string(network_key)})) |p| networkAt(alloc.dupe(u8, std.mem.span(call(Text, p, "UTF8String", .{}))) catch return error.OutOfMemory);
    defer alloc.free(network);
    // Only the program itself knows how to look into plug-ins.
    patches = try beside(arena.allocator(), "Music/Symbiosis/Patches");
    ui.browser.plugins.setup = plugins(system, arena.allocator()) catch null;
    Ui.Preferences.setup(ui, s, try beside(arena.allocator(), support ++ Locations.filename));
    ui.versions.setup(system, alloc, try beside(arena.allocator(), "Music/Symbiosis"), try beside(arena.allocator(), support ++ "versions.json"));
    marker = .open(system, alloc, try beside(arena.allocator(), support ++ "open.json"));
    // A second Symbiosis must not write over what the first one keeps there.
    if (marker.file != null) ui.versions.lifeline.setup(system, try beside(arena.allocator(), support ++ "Last State.symbiosis"));
    Mts.memo = .{ .io = system, .path = try beside(arena.allocator(), support ++ Mts.memo_name) };
    defer Mts.quit();
    // It has to be out of the way before anything of this start is written there.
    if (marker.left) |*left| {
        if (ui.versions.adopt(left.project, left.since)) |how| {
            if (how == .astray) left.project = "";
        } else |_| ui.versions.lifeline.path = "";
    } else std.Io.Dir.cwd().deleteFile(system, ui.versions.lifeline.path) catch {};
    if (midi) |m| {
        // What each device is there for.
        m.remember(system, alloc, try beside(arena.allocator(), support ++ "midi.json"));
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
    var near = Nearby{ .alloc = alloc, .midi = midi, .name = hostName(arena.allocator()) catch "Symbiosis", .finds = .{} };
    var near_context = SourceContext{ .perform = &nearRung };
    near_bell = CFRunLoopSourceCreate(null, 0, &near_context);
    if (near_bell) |b| CFRunLoopAddSource(CFRunLoopGetMain(), b, kCFRunLoopCommonModes);
    near.bell.store(&nearRing, .release);
    near.bluetooth.ring = &nearRing;
    ui.near = &near;
    near.remember(system, try beside(arena.allocator(), support ++ "nearby.json"));
    defer {
        near.close(session);
        ui.near = null;
        if (near_bell) |b| CFRunLoopRemoveSource(CFRunLoopGetMain(), b, kCFRunLoopCommonModes);
    }
    fit();
    try session.history.mark(session);
    try ui.versions.begin(session, "");
    rename(null);
    // The program can be started from another folder the next time.
    if (file) |f| open(std.mem.span(call(Text, call(Obj, call(Obj, objc_getClass("NSURL"), "fileURLWithPath:", .{stringOf(f) orelse return error.OutOfMemory}), "path", .{}), "UTF8String", .{})));
    const timer = call(Obj, objc_getClass("NSTimer"), "scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:", .{ @as(f64, 1.0 / 30.0), view, sel_registerName("refresh:"), @as(?Obj, null), true });
    // Keep drawing while the window is resized or a menu is open.
    call(void, call(Obj, objc_getClass("NSRunLoop"), "currentRunLoop", .{}), "addTimer:forMode:", .{ timer, string("NSEventTrackingRunLoopMode") });
    keepTime();
    defer if (link) |l| call(void, l, "invalidate", .{});
    defer Editor.closeAll();
    ui.draw(session);
    call(void, window, "makeKeyAndOrderFront:", .{@as(?Obj, null)});
    call(void, app, "activateIgnoringOtherApps:", .{true});
    // Return through the ordinary shutdown path on termination signals so MIDI can
    // relinquish DAW mode. CoreMIDI and AppKit are unsafe in signal handlers.
    const signals = [_]std.posix.SIG{ .TERM, .INT, .HUP };
    var prior: [signals.len]std.posix.Sigaction = undefined;
    const action = std.posix.Sigaction{ .handler = .{ .handler = requestTermination }, .mask = std.mem.zeroes(std.posix.sigset_t), .flags = 0 };
    for (signals, &prior) |signal, *old| std.posix.sigaction(signal, &action, old);
    defer for (signals, &prior) |signal, *old| std.posix.sigaction(signal, old, null);
    call(void, app, "run", .{});
    call(void, timer, "invalidate", .{});
    if (pads) |t| call(void, t, "invalidate", .{});
    pads = null;
}
pub const support = "Library/Application Support/Symbiosis/";
/// The path of something in the user's folder.
pub fn beside(a: std.mem.Allocator, name: Text) ![]const u8 {
    return a.dupe(u8, std.mem.span(call(Text, call(Obj, NSHomeDirectory(), "stringByAppendingPathComponent:", .{string(name)}), "UTF8String", .{})));
}
/// CoreMIDI's thread. A knob on a device should not wait for the next picture.
fn ring() void {
    CFRunLoopSourceSignal(bell orelse return);
    CFRunLoopWakeUp(CFRunLoopGetMain());
}
fn rung(_: ?*anyopaque) callconv(.c) void {
    if (Ui.Map.hear(ui, session)) awake = @max(awake, 1);
}
fn nearRing() void {
    CFRunLoopSourceSignal(near_bell orelse return);
    CFRunLoopWakeUp(CFRunLoopGetMain());
}
fn nearRung(_: ?*anyopaque) callconv(.c) void {
    if (Ui.Nearby.hear(ui, session)) awake = @max(awake, 1);
}
/// What this Mac is called, for the others on the network.
fn hostName(a: std.mem.Allocator) ![]const u8 {
    const host = call(?Obj, objc_getClass("NSHost"), "currentHost", .{}) orelse return error.NoName;
    const name = call(?Obj, host, "localizedName", .{}) orelse return error.NoName;
    return a.dupe(u8, std.mem.span(call(Text, name, "UTF8String", .{})));
}
/// Where to look for plug-ins, the user's own before those for everyone.
fn plugins(system: std.Io, a: std.mem.Allocator) !@import("plugins.zig").Setup {
    var places: std.ArrayList([]const u8) = .empty;
    var buf: [1024]u8 = undefined;
    for ([_]bool{ true, false }) |own| for ([_]bool{ true, false }) |clap| try places.append(a, try a.dupe(u8, try Module.Plugin.place(&buf, own, clap)));
    if (Module.Plugin.Pd.possible) try places.append(a, patches);
    return .{
        .io = system,
        .places = places.items,
        .file = try beside(a, support ++ "plugins.json"),
        .program = try a.dupe([]const u8, &.{ try std.process.executablePathAlloc(system, a), "scan" }),
    };
}
const edits = [_]struct { name: Text, what: Ui.Command }{
    .{ .name = "cut:", .what = .cut },       .{ .name = "copy:", .what = .copy },
    .{ .name = "paste:", .what = .paste },   .{ .name = "selectAll:", .what = .all },
    .{ .name = "delete:", .what = .delete }, .{ .name = "duplicate:", .what = .duplicate },
    .{ .name = "undo:", .what = .undo },     .{ .name = "redo:", .what = .redo },
};
fn registerEdits(c: Obj) void {
    for (edits) |e| _ = class_addMethod(c, sel_registerName(e.name), @ptrCast(&command), "v@:@");
}
fn registerHelp(c: Obj) void {
    _ = class_addMethod(c, sel_registerName("showHelpCard:"), @ptrCast(&showHelpCard), "v@:@");
    _ = class_addMethod(c, sel_registerName("fitHelpCard:"), @ptrCast(&HelpWindow.fit), "v@:@");
    _ = class_addMethod(c, sel_registerName("printHelpCard:"), @ptrCast(&HelpWindow.print), "v@:@");
}
fn editSelector(what: Ui.Command) ?Text {
    for (edits) |e| if (e.what == what) return e.name;
    return null;
}
fn menu(app: Obj) void {
    const new = struct {
        fn f(class: Text) Obj {
            return call(Obj, objc_getClass(class), "new", .{});
        }
    }.f;
    const bar = new("NSMenu");
    for (Menus.all) |m| {
        const title = m.title;
        const slot = new("NSMenuItem");
        const list = call(Obj, call(Obj, objc_getClass("NSMenu"), "alloc", .{}), "initWithTitle:", .{string(title)});
        for (m.items) |i| {
            const text = i.title orelse {
                call(void, list, "addItem:", .{call(Obj, objc_getClass("NSMenuItem"), "separatorItem", .{})});
                continue;
            };
            const edit = if (i.what) |what| editSelector(what) else null;
            const action: Text = if (i.window != null) "windowAction:" else if (i.card != null) "showHelpCard:" else edit orelse if (i.action) |x| x.ptr else "command:";
            const item = call(Obj, call(Obj, objc_getClass("NSMenuItem"), "alloc", .{}), "initWithTitle:action:keyEquivalent:", .{ string(text), sel_registerName(action), string(i.key) });
            call(void, item, "setKeyEquivalentModifierMask:", .{Menus.command | i.with});
            if (i.what) |w| call(void, item, "setTag:", .{@as(isize, @backingInt(w))});
            if (i.window) |w| call(void, item, "setTag:", .{@as(isize, @backingInt(w))});
            if (i.card) |card| call(void, item, "setTag:", .{@as(isize, @backingInt(card))});
            // Let the active text field, plug-in or window handle standard edits.
            if (edit == null and class_getInstanceMethod(call(Obj, view, "class", .{}), sel_registerName(action)) != null) call(void, item, "setTarget:", .{view});
            call(void, list, "addItem:", .{item});
        }
        if (std.mem.eql(u8, title, "Window")) call(void, app, "setWindowsMenu:", .{list});
        if (std.mem.eql(u8, title, "Help")) call(void, app, "setHelpMenu:", .{list});
        call(void, slot, "setSubmenu:", .{list});
        call(void, bar, "addItem:", .{slot});
    }
    call(void, app, "setMainMenu:", .{bar});
}
/// Leaves the run loop, so that the audio device is closed in order.
fn leave() bool {
    if (XdUpload.active()) {
        ui.status = "Finish the minilogue xd transfer before quitting.";
        awake = 3;
        return false;
    }
    if (ui.view_locked and session.engine.playing.load(.acquire) and
        ask("Quit during the show?", "The view is locked and the song is playing. It stops if you quit.", &.{ "Cancel", "Quit" }) == .first) return false;
    if (ui.exports.job) |j| {
        const live = j.live();
        if (ask(if (live) "Quit while a performance is recorded?" else "Quit before the export is finished?", if (live) "It ends here. What was played until now is kept." else "It ends here, and its files are not kept.", &.{ "Cancel", "Quit" }) == .first) return false;
    }
    if (ui.streams.job != null and !ui.streams.left and ask("Quit while a clip is taken apart?", "It ends here, and the clip stays as it is.", &.{ "Cancel", "Quit" }) == .first) return false;
    if (!settled()) return false;
    Ui.DJ.save(ui);
    if (ui.dj.initialized and ui.dj.path.len > 0 and ui.dj.library.dirty and
        ask("The DJ library was not saved.", "Check its folder and the space on the disk. If you quit now, the last cues, tags and grids are lost.", &.{ "Cancel", "Quit" }) == .first) return false;
    const app = call(Obj, objc_getClass("NSApplication"), "sharedApplication", .{});
    call(void, app, "stop:", .{@as(?Obj, null)});
    // It only ends after another event, and from the Dock none has to come.
    call(void, app, "postEvent:atStart:", .{ cocoa.nudge(), true });
    return true;
}
fn quit(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (leave()) call(void, window, "orderOut:", .{@as(?Obj, null)});
}
/// File commands target the main window even when a different window has
/// the keyboard. Check before opening a chooser or settling any recording.
fn projectLocked() bool {
    if (!ui.view_locked) return false;
    ui.status = "Unlock the main view before closing or replacing this project.";
    awake = 3;
    return true;
}
fn shouldClose(_: Obj, _: Obj, _: ?Obj) callconv(.c) bool {
    return !projectLocked() and leave();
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
/// The same about a song in one file, for which some errors have words of their own.
fn torn(title: Text, e: anyerror) void {
    _ = ask(title, Parcel.explain(e) orelse Project.explain(e), &.{"OK"});
}
/// Whether the project may be left: it is saved, or nobody wants it.
fn settled() bool {
    Session.Trail.settle(session);
    Recorder.settle(session);
    Session.Chronicle.settle(session);
    const v = &ui.versions;
    if (v.waiting != null) {
        // The song is what counts. What was changed in the version is kept beside it.
        Ui.Exports.part(ui);
        v.leave(session) catch |e| {
            complain("The song did not come back.", e);
            return false;
        };
        ui.renew(session);
        awake = 3;
    }
    if (!(v.dirty(session) catch return false)) return true;
    switch (ask("Save the changes to this project?", if (v.most > 0) "Otherwise they stay in VERSIONS for a while, but not in the project." else "They are lost otherwise.", &.{ "Save", "Cancel", "Don't Save" })) {
        .first => return store(false),
        .second => return false,
        .third => {},
    }
    if (v.most == 0) return true;
    // Somebody relies on that, so it has to be true.
    v.trouble = null;
    v.snapshot(session) catch |e| {
        v.trouble = e;
    };
    v.finish();
    const e = v.trouble orelse return true;
    v.trouble = null;
    var buf: [400]u8 = undefined;
    const why = std.fmt.bufPrintSentinel(&buf, "{s} If you go on, they are lost.", .{Project.explain(e)}, 0) catch "If you go on, they are lost.";
    return ask("The changes were not kept in VERSIONS.", why, &.{ "Cancel", "Go On" }) == .second;
}
/// Files and exports are about the song, not about what is in its place.
fn away() bool {
    if (ui.versions.waiting == null) return false;
    ui.status = "This is an earlier version. RESTORE makes it the song, which you can save then. BACK TO THE SONG leads back to what was there.";
    awake = 3;
    return true;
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
/// Everything that somebody has chosen in it. The names last as long as the panel.
fn chosenIn(panel: Obj, paths: [][]const u8) []const []const u8 {
    const urls = call(?Obj, panel, "URLs", .{}) orelse return paths[0..0];
    var n: usize = 0;
    for (0..@min(paths.len, call(usize, urls, "count", .{}))) |i| {
        const name = call(?Obj, call(Obj, urls, "objectAtIndex:", .{i}), "path", .{}) orelse continue;
        paths[n] = std.mem.span(call(Text, name, "UTF8String", .{}));
        n += 1;
    }
    return paths[0..n];
}
/// Null if it has no file yet.
fn rename(to: ?[:0]u8) void {
    for ([_]*?[:0]u8{ &path, &offer }) |x| {
        if (x.*) |p| gpa.free(p);
        x.* = null;
    }
    path = to;
    if (pack) |p| gpa.free(p);
    pack = if (to) |p| homeOf(p) else null;
    if (to) |p| addSongs(pack orelse p);
    ui.exports.song = if (to) |p| std.fs.path.stem(p) else "";
    tell(ui.versions.seconds(), false);
    entitle();
}
/// The note says which song is open.
fn tell(since: i64, opening: bool) void {
    if (returning) return;
    marker.note(path orelse "", since, opening);
    opened = Midi.now();
}
/// The window is called after the song, and says so while a version is in its
/// place.
fn entitle() void {
    var buf: [40]u8 = undefined;
    var room: [400]u8 = undefined;
    const song = if (pack orelse path) |p| std.fs.path.stem(p) else "Symbiosis";
    const text = if (Ui.Past.shownName(ui, &buf)) |x| std.fmt.bufPrint(&room, "{s} ({s})", .{ song, x }) catch song else song;
    const now = std.hash.Wyhash.hash(1, text);
    if (now == titled) return;
    titled = now;
    call(void, window, "setTitle:", .{stringOf(text) orelse return});
}
var told: [400]u8 = undefined;
/// When the note was written last, whether somebody is asked about the last one just now,
/// and whether that song is open again.
var opened: u64 = 0;
var asking: bool = false;
var resumed: bool = false;
/// It is on its way, and the note stays as it is until it is there.
var returning: bool = false;
/// The file that a project lies unpacked from, which the caller frees.
fn homeOf(project: []const u8) ?[]u8 {
    const root = packs() catch return null;
    defer gpa.free(root);
    return Parcel.homeOf(io, gpa, root, project);
}
/// Asks where a song should go: beside its file, or beside that which it is a version
/// of. The folder in which a song lies that is open from one file is nobody's concern.
fn askWhere(kind: Text) ?[:0]u8 {
    const root = packs() catch return null;
    defer gpa.free(root);
    const panel = call(Obj, objc_getClass("NSSavePanel"), "savePanel", .{});
    const near = pack orelse path orelse offer orelse "";
    const from: ?[]u8 = if (Parcel.within(root, near)) homeOf(near) else null;
    defer if (from) |f| gpa.free(f);
    const shown = from orelse near;
    if (shown.len > 0 and !Parcel.within(root, shown)) if (stringOf(std.fs.path.dirname(shown) orelse "/")) |folder| call(void, panel, "setDirectoryURL:", .{call(Obj, objc_getClass("NSURL"), "fileURLWithPath:isDirectory:", .{ folder, true })});
    call(void, panel, "setNameFieldStringValue:", .{stringOf(if (near.len > 0) std.fs.path.stem(near) else "Untitled") orelse string("Untitled")});
    const to = choose(panel, &.{kind}) orelse return null;
    if (!Parcel.within(root, to)) return to;
    gpa.free(to);
    _ = ask("Choose another place.", "This folder is where Symbiosis unpacks songs that are one file. It clears it by itself.", &.{"OK"});
    return null;
}
fn store(elsewhere: bool) bool {
    if (away()) return false;
    if (!elsewhere and pack != null) return storePack();
    const chosen = elsewhere or path == null;
    const to = if (chosen) askWhere(Project.extension) orelse return false else path.?;
    // It leaves its pack, and what it plays lies in the folder of that.
    const leaves = pack != null;
    ui.versions.save(session, to) catch |e| {
        if (chosen) gpa.free(to);
        complain("The project was not saved.", e);
        return false;
    };
    if (chosen) rename(to);
    ui.status = saidNothing();
    awake = 3;
    if (leaves) return takeAlong();
    return true;
}
/// If a plug-in did not give its state, that it did not.
fn saidNothing() []const u8 {
    const m = Project.silent(session) orelse return "";
    return std.fmt.bufPrint(&told, "Saved. {s} did not give its state, so the file has the last one that is known.", .{m.title()}) catch "";
}
/// The song was in one file and is a project of its own now: its sounds come along,
/// for the folder of the pack is cleared when somebody opens that again.
fn takeAlong() bool {
    const done = Collect.collect(io, gpa, session, path.?, &.{}) catch |e| {
        if (e == error.Recording) {
            ui.status = "Saved. Its sounds are still in the folder of the pack, because something records. File, Collect Sounds brings them beside the song.";
            return true;
        }
        complain("The song is saved, but its sounds are still in the folder of the pack. File, Collect Sounds brings them beside the song.", e);
        return true;
    };
    ui.versions.save(session, path.?) catch |e| return failed("The project was not saved.", e);
    if (ui.status.len == 0) ui.status = Collect.says(done, path.?, &collected);
    return true;
}
/// Save, for a song in one file: what came to it since the last time goes in with it.
fn storePack() bool {
    const root = packs() catch |e| return failed("The song was not saved.", e);
    defer gpa.free(root);
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    // The song is saved in any case, even if a sound cannot come along.
    var trouble: ?anyerror = null;
    var lost: usize = 0;
    if (Collect.collect(io, gpa, session, path.?, ui.versions.paths(arena.allocator()) catch &.{})) |r| {
        lost = r.missing;
    } else |e| trouble = e;
    ui.versions.save(session, path.?) catch |e| return failed("The project was not saved.", e);
    // It writes and clears away files in the same folder, on a thread of its own.
    ui.versions.finish();
    ui.status = saidNothing();
    awake = 3;
    const done = Parcel.store(io, gpa, root, path.?) catch |e| {
        torn("The song is saved in its working folder, but its file was not written.", e);
        return false;
    };
    defer if (done.moved) |m| gpa.free(m);
    if (trouble) |e| if (e != error.Recording) {
        complain("The file is written, but not all sounds of the song are in it.", e);
        return true;
    };
    if (done.moved != null) {
        ui.status = Parcel.says(done, pack.?, &collected);
    } else if (trouble != null) {
        ui.status = "Saved in one file, without what is being recorded. The next Save after that takes it along.";
    } else if (lost > 0) {
        ui.status = std.fmt.bufPrint(&collected, "Saved in one file, but {d} {s} could not be found and {s} not in it. File, Find Missing Sounds looks for them.", .{ lost, if (lost == 1) "sound" else "sounds", if (lost == 1) "is" else "are" }) catch "";
    } else if (ui.status.len == 0) ui.status = Parcel.says(done, pack.?, &collected);
    return true;
}
fn failed(title: Text, e: anyerror) bool {
    complain(title, e);
    return false;
}
/// Where the songs lie that are open from one file.
fn packs() ![]const u8 {
    return beside(gpa, support ++ "Packs");
}
/// The song, every sound that it plays and its versions go into one file, and stay
/// there with every Save from now on.
fn collectAll(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (away()) return;
    if (pack != null) {
        _ = storePack();
        return;
    }
    if (session.recorder.reels.items.len > 0) return ui.say(error.Recording);
    const to = askWhere(Parcel.extension) orelse return;
    defer gpa.free(to);
    const root = packs() catch |e| return complain("The song was not collected.", e);
    defer gpa.free(root);
    const g = Parcel.gather(io, gpa, session, &ui.versions, root, to) catch |e| {
        if (e == error.Recording) return ui.say(e);
        return torn("The song was not collected. It is as it was.", e);
    };
    defer if (g.done.moved) |m| gpa.free(m);
    // Only now, when the file is there, is the song the one in it.
    ui.versions.begin(session, g.project) catch |e| complain("VERSIONS could not be read.", e);
    rename(g.project);
    awake = 3;
    const gone = g.report.missing + g.report.gone;
    ui.status = if (gone > 0) std.fmt.bufPrint(&collected, "Saved in one file, but {d} {s} could not be found and {s} not in it. File, Find Missing Sounds looks for them.", .{ gone, if (gone == 1) "sound" else "sounds", if (gone == 1) "is" else "are" }) catch "" else Parcel.says(g.done, pack orelse to, &collected);
}
/// Opens a song that is one file: from its working folder, which is unpacked if it has to be.
fn unpacked(from: []const u8) void {
    const root = packs() catch |e| return complain("The project was not opened.", e);
    defer gpa.free(root);
    // The versions of the song that is open now may lie in the same folder.
    ui.versions.finish();
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const o = Parcel.open(io, arena.allocator(), root, from) catch |e| return torn("The project was not opened.", e);
    enter(o.project, false) catch |e| return complain("The project was not opened.", e);
    // Old working folders that only repeat their file make room.
    _ = Parcel.tidy(io, gpa, root, std.Io.Clock.real.now(io).toSeconds(), std.fs.path.dirname(o.project) orelse "") catch 0;
    if (o.kept) |k| {
        ui.status = std.fmt.bufPrint(&collected, "This file was written somewhere else since. What you had not got into it is kept in {s}.", .{k[0..@min(k.len, 240)]}) catch "";
    } else if (o.newer and ui.status.len == 0) ui.status = "The working folder has newer work than the file. It is open, and Save writes the file.";
}
/// Another project, and its file if it has one.
fn begin(fresh: *Session, file: []const u8) !void {
    try replaceSession(fresh);
    try session.history.mark(session);
    try ui.versions.begin(session, file);
}
fn replaceSession(fresh: *Session) !void {
    // The tracks that a performance is taken from are about to go, and so is the
    // clip that is taken apart.
    Ui.Exports.part(ui);
    Ui.Streams.part(ui, session);
    Ui.Versus.newSong(ui, session);
    Ui.Birds.part(ui);
    Ui.Ice.part(ui);
    Ui.WarpEdit.close(ui, session);
    Ui.Recall.close(ui, session);
    Windows.resign();
    session.become(fresh) catch |e| {
        fresh.destroy();
        return e;
    };
    ui.reset(session);
    awake = 3;
}
fn open(from: []const u8) void {
    if (Daw.matches(from) or Fm1.recognizes(from)) {
        _ = importFrom(from);
        return;
    }
    if (std.ascii.endsWithIgnoreCase(from, "." ++ Parcel.extension)) return unpacked(from);
    enter(from, false) catch |e| complain("The project was not opened.", e);
}
fn load(from: []const u8, asleep: bool) !*Session {
    return if (asleep) Project.loadAsleep(io, gpa, session.engine.rate, from) else Project.load(io, gpa, session.engine.rate, from);
}
fn enter(from: []const u8, asleep: bool) !void {
    // A version stays as it is. Save asks where the song should go.
    if (Archive.origin(from)) |x| {
        const like = try std.fmt.allocPrintSentinel(gpa, "{s}{s}{s}." ++ Project.extension, .{ x.folder, if (x.folder.len > 1) "/" else "", x.title }, 0);
        errdefer gpa.free(like);
        const since = marker.since;
        if (!returning) marker.note(from, ui.versions.seconds(), true);
        errdefer tell(since, false);
        try begin(try load(from, asleep), "");
        rename(null);
        offer = like;
        ui.status = "This is a version of a project. It stays as it is, and Save asks where the song should go.";
        return;
    }
    const to = try gpa.dupeSentinel(u8, from, 0);
    errdefer gpa.free(to);
    // A plug-in may bring everything down, now or when it is heard for the first time.
    const since = marker.since;
    if (!returning) marker.note(from, ui.versions.seconds(), true);
    errdefer tell(since, false);
    try begin(try load(from, asleep), from);
    rename(to);
    tell(marker.since, true);
    if (asleep) if (Project.sleeper(session) != null) {
        ui.status = drowsy;
        return;
    };
    if (Collect.absent(gpa, session, &told) catch null) |x| ui.status = x;
    // Somebody has not saved the last changes.
    ui.versions.finish();
    if (ui.versions.unsaved()) |e| ui.status = Ui.Past.newer(ui, e);
}
const drowsy = "The plug-ins are asleep. WAKE in the head of a device starts one, and File > Wake All Plug-ins the rest.";
/// The last start came to a sudden end, while somebody was at work. What it says stays in
/// the note until somebody has answered, and until the song is back.
fn remember(left: Marker.Left) void {
    const v = &ui.versions;
    const stamp = v.lost(left.project, left.since) catch null;
    const named = left.project.len > 0;
    var takes: usize = 0;
    for (left.takes) |*t| takes += @intFromBool(Files.readable(t.path));
    // The song on the screen, if it is nothing but that.
    defer {
        marker.forget();
        if (!resumed) tell(v.seconds(), false);
    }
    resumed = false;
    if (left.opening and (named or stamp != null)) {
        var line: [600]u8 = undefined;
        const title = (if (named) std.fmt.bufPrintSentinel(&line, "Symbiosis came to a sudden end while it opened {s}.", .{std.fs.path.stem(left.project)}, 0) else std.fmt.bufPrintSentinel(&line, "Symbiosis came to a sudden end while it brought a song back.", .{}, 0)) catch return;
        return switch (ask(title, "A plug-in is the most likely reason. Without its plug-ins the song has everything else, and you can wake them one at a time.", &.{ "Open without Plug-ins", "Not Now", "Open as Usual" })) {
            .first => carryOn(left, stamp != null, true),
            .second => {},
            .third => carryOn(left, stamp != null, false),
        };
    }
    if (stamp == null and takes == 0) return;
    var room: [600]u8 = undefined;
    var buf: [24]u8 = undefined;
    var more: [80]u8 = undefined;
    const also = if (takes == 0) "" else std.fmt.bufPrint(&more, " It also has {d} recording{s} that had not ended.", .{ takes, if (takes == 1) "" else "s" }) catch "";
    const text = (if (stamp) |*t| blk: {
        const time = Ui.Past.timeOf(ui, t, &buf);
        break :blk if (named) std.fmt.bufPrintSentinel(&room, "The last version of {s} is from {s}, and it has something that was never saved.{s} If you go on with it, the project itself stays as it is until you save.", .{ std.fs.path.stem(left.project), time, also }, 0) else std.fmt.bufPrintSentinel(&room, "The last version of a song without a name is from {s}. It was never saved.{s}", .{ time, also }, 0);
    } else std.fmt.bufPrintSentinel(&room, "{s} was being recorded into. {d} recording{s} had not ended and can go where {s} belong{s}. The project itself stays as it is until you save.", .{ if (named) std.fs.path.stem(left.project) else "A song without a name", takes, if (takes == 1) "" else "s", if (takes == 1) "it" else "they", if (takes == 1) "s" else "" }, 0)) catch return;
    if (ask("Symbiosis came to a sudden end the last time.", text, &.{ "Go On with It", "Not Now" }) != .first) {
        ui.status = if (named) "It stays where it is. Open the project, and VERSIONS has it." else "It stays where it is, and VERSIONS has it for some time.";
        return;
    }
    carryOn(left, stamp != null, false);
}
/// Brings back what was lost. If that comes to a sudden end too, the next start knows.
fn carryOn(left: Marker.Left, version: bool, asleep: bool) void {
    const v = &ui.versions;
    const named = left.project.len > 0;
    // The strings belong to what is forgotten now.
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const own = Project.copied(arena.allocator(), left) catch return;
    marker.forget();
    marker.again(own);
    returning = true;
    defer returning = false;
    if (named) enter(own.project, asleep) catch |e| return complain("The project was not opened.", e) else session.drowsy = asleep;
    if (version) {
        if (v.recover(session, own.since)) |_| {
            ui.renew(session);
            ui.status = if (Project.sleeper(session) != null) drowsy else if (named) "This is the last version. Save makes it the project, and undo leads back to what is in there now." else "This is the last version. It has no name yet, and Save asks for one.";
        } else |e| complain("The last version did not come back.", e);
    }
    if (Project.sleeper(session) == null) session.drowsy = false;
    var brought: usize = 0;
    for (own.takes) |*t| brought += @intFromBool(Recorder.bring(session, t) catch false);
    if (brought > 0) {
        session.history.mark(session) catch {};
        v.hurry();
        ui.status = if (brought == 1) "The recording that had not ended is in its place." else std.fmt.bufPrint(&told, "{d} recordings that had not ended are in their places.", .{brought}) catch "";
    } else if (own.takes.len > 0) ui.status = "What was recorded at the end is in the Recordings folder. It has no place in this song any more.";
    awake = 3;
    if (!version and brought == 0) return;
    // For as long as nothing of it is saved, it would be lost again.
    returning = false;
    tell(own.since, true);
    resumed = true;
}
fn newProject(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (projectLocked() or !settled()) return;
    begin(Greeting.empty(gpa, session.engine.rate) catch |e| return complain("There is no new project.", e), "") catch |e| return complain("There is no new project.", e);
    rename(null);
}
fn openProject(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (projectLocked()) return;
    const from = choose(call(Obj, objc_getClass("NSOpenPanel"), "openPanel", .{}), &.{ Project.extension, Parcel.extension, daw_extension, "fm1", "fm1t" }) orelse return;
    defer gpa.free(from);
    if (!Daw.matches(from) and !Fm1.recognizes(from) and !settled()) return;
    open(from);
}
fn openAsleep(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (projectLocked()) return;
    const from = choose(call(Obj, objc_getClass("NSOpenPanel"), "openPanel", .{}), &.{Project.extension}) orelse return;
    defer gpa.free(from);
    if (settled()) enter(from, true) catch |e| complain("The project was not opened.", e);
}
/// It may bring everything down, and then the next start should know what to do.
/// Opens the file of a patch in Pure Data, or whatever else opens such files here. The
/// device follows every change that is saved.
fn editPatch(pd: *Module.Plugin.Pd) void {
    pd.settleIn(patches) catch return complain("The patch could not be written into a file.", error.PluginMissing);
    const space = call(Obj, objc_getClass("NSWorkspace"), "sharedWorkspace", .{});
    const file = stringOf(pd.path) orelse return;
    if (call(bool, space, "openFile:", .{file})) {
        ui.status = "The device takes every change as soon as you save the patch in Pd.";
        return;
    }
    _ = call(bool, space, "selectFile:inFileViewerRootedAtPath:", .{ file, string("") });
    ui.status = "Pure Data is not installed. It is free, at puredata.info. This is the file of the patch.";
}
fn wakePlugins(id: ?u32) void {
    marker.note(path orelse "", marker.since, true);
    opened = Midi.now();
    ui.wake(session, id);
}
fn saveProject(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    _ = store(false);
}
fn saveProjectAs(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    _ = store(true);
}
const daw_extension = "dawproject";

/// Even a long device list must be readable before the project is replaced
/// or a file is written. The report can be selected and copied.
fn reviewDaw(report: []const u8, direction: enum { import, export_copy }) !bool {
    const importing = direction == .import;
    const alert = call(Obj, objc_getClass("NSAlert"), "new", .{});
    defer call(void, alert, "release", .{});
    call(void, alert, "setMessageText:", .{string(if (importing) "Import DAWproject?" else "Export DAWproject?")});
    call(void, alert, "setInformativeText:", .{string(if (importing)
        "Review the conversion below. Import opens a new, unsaved song and leaves the original file intact."
    else
        "Review what the other DAW will receive. Your Symbiosis project stays open and keeps its native features.")});

    const content = call(?Obj, call(Obj, objc_getClass("NSString"), "alloc", .{}), "initWithBytes:length:encoding:", .{ report.ptr, report.len, @as(usize, 4) }) orelse return error.InvalidUtf8;
    defer call(void, content, "release", .{});
    const frame = Rect{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = 520, .h = 220 } };
    const scroll = call(Obj, call(Obj, objc_getClass("NSScrollView"), "alloc", .{}), "initWithFrame:", .{frame});
    defer call(void, scroll, "release", .{});
    call(void, scroll, "setHasVerticalScroller:", .{true});
    const area = Rect{ .origin = frame.origin, .size = call(Size, scroll, "contentSize", .{}) };
    const text = call(Obj, call(Obj, objc_getClass("NSTextView"), "alloc", .{}), "initWithFrame:", .{area});
    defer call(void, text, "release", .{});
    call(void, text, "setEditable:", .{false});
    call(void, text, "setSelectable:", .{true});
    call(void, text, "setVerticallyResizable:", .{true});
    call(void, text, "setHorizontallyResizable:", .{false});
    call(void, text, "setAutoresizingMask:", .{@as(usize, 2)});
    call(void, text, "setTextContainerInset:", .{Size{ .w = 6, .h = 8 }});
    call(void, text, "setFont:", .{call(Obj, objc_getClass("NSFont"), "systemFontOfSize:", .{@as(f64, 13)})});
    call(void, text, "setString:", .{content});
    call(void, scroll, "setDocumentView:", .{text});
    call(void, alert, "setAccessoryView:", .{scroll});
    _ = call(Obj, alert, "addButtonWithTitle:", .{string(if (importing) "Import" else "Choose Destination…")});
    _ = call(Obj, alert, "addButtonWithTitle:", .{string("Cancel")});
    return call(isize, alert, "runModal", .{}) == 1000;
}

fn importDAWproject(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (projectLocked()) return;
    const from = choose(call(Obj, objc_getClass("NSOpenPanel"), "openPanel", .{}), &.{daw_extension}) orelse return;
    defer gpa.free(from);
    _ = importFrom(from);
}

fn importFrom(from: []const u8) bool {
    if (projectLocked()) return false;
    defer awake = 3;
    if (Fm1.recognizes(from)) return importFm1(from) catch |e| {
        var msg: [260]u8 = undefined;
        _ = ask("FM1 Open import failed.", std.fmt.bufPrintSentinel(&msg, "{s}", .{Fm1.explain(e)}, 0) catch "Could not import this file.", &.{"OK"});
        return false;
    };
    return importDawFile(from) catch |e| {
        _ = ask("DAWproject import failed.", Daw.explain(e), &.{"OK"});
        return false;
    };
}
fn importFm1(from: []const u8) !bool {
    const bytes = try Fm1.read(io, gpa, from);
    defer gpa.free(bytes);
    const fresh = try Fm1.fromFile(gpa, session.engine.rate, from, bytes, null);
    var transferred = false;
    defer if (!transferred) fresh.destroy();
    const whole = std.ascii.endsWithIgnoreCase(from, ".fm1");
    const notice: Text = if (whole)
        "Open eight tracks of notes at the project tempo. Bass settings map to Pulsar 8. Other sounds use preview instruments. Sample audio, effects, swing, tuning and parameter locks stay in the original file."
    else
        "Map the bass controls to Pulsar 8 in a new song. The sound will differ from FM1 Open. To load the tone into your current song, use OPEN on the Pulsar 8 panel.";
    if (ask("Import FM1 Open into a new song?", notice, &.{ "Import", "Cancel" }) != .first or !settled()) return false;
    const suggestion = try gpa.dupeSentinel(u8, from, 0);
    errdefer gpa.free(suggestion);
    transferred = true; // replaceSession consumes the incoming session even on failure.
    try replaceSession(fresh);
    rename(null);
    offer = suggestion;
    ui.visit(session, .grid);
    ui.low = true;
    ui.tab = .devices;
    session.history.mark(session) catch |e| complain("The song opened without an undo history.", e);
    ui.versions.begin(session, "") catch |e| complain("The song opened without versions.", e);
    ui.versions.saved = 0;
    ui.versions.known = 0;
    ui.versions.touch();
    ui.status = if (whole) "FM1 Open notes imported with preview instruments. Save as a new Symbiosis song." else "Pulsar 8 bass settings imported. Save as a new Symbiosis song.";
    return true;
}

fn importDawFile(from: []const u8) !bool {
    const known = &ui.browser.plugins;
    known.find(gpa) catch {};
    _ = known.tick();
    var incoming = try Daw.read(io, gpa, session.engine.rate, from, .{ .all = known.all.items, .looking = known.progress() != null });
    defer incoming.deinit();
    if (!try reviewDaw(incoming.report(), .import) or !settled()) return false;
    const suggestion = try gpa.dupeSentinel(u8, from, 0);
    errdefer gpa.free(suggestion);
    // Resolve the embedded media before swapping out the current song.
    try replaceSession(try incoming.take());
    rename(null);
    offer = suggestion;
    if (!ui.view_locked) ui.visit(session, if (Session.Timeline.empty(session)) .grid else .timeline);
    session.history.mark(session) catch |e| complain("The song opened without an undo history.", e);
    ui.versions.begin(session, "") catch |e| complain("The song opened without versions.", e);
    // Versions.begin treats a native file as already saved and backed up.
    // Neither is true of this fresh conversion, even before the first edit.
    ui.versions.saved = 0;
    ui.versions.known = 0;
    ui.versions.touch();
    ui.status = std.fmt.bufPrint(&told, "DAWproject imported. Save to keep a Symbiosis project of your own.{s}", .{incoming.trouble.items}) catch "DAWproject imported. Several plug-ins did not start or did not take their settings.";
    return true;
}
fn exportDAWproject(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (away()) return;
    defer awake = 3;
    if (session.recording()) {
        ui.status = "Finish recording before exporting a DAWproject file.";
        return;
    }
    exportDawFile() catch |e| {
        _ = ask("DAWproject export failed.", Daw.explain(e), &.{"OK"});
    };
}
/// Asks where, and writes a folder there. Every pad is played once, which takes a moment.
fn exportGroovebox(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (away()) return;
    defer awake = 3;
    const folder = askFolder() orelse return;
    const to = std.mem.span(call(Text, folder, "UTF8String", .{}));
    const report = Groovebox.write(io, gpa, session, to, std.fs.path.stem(path orelse offer orelse "Symbiosis")) catch |e| {
        _ = ask("The export for the groovebox failed.", Groovebox.explain(e), &.{"OK"});
        return;
    };
    ui.status = report.tell(&told);
}
fn fm1File(action: Ui.Fm1.Action) !void {
    if (away()) return;
    const exchange = Fm1;
    const m = session.patch.find(action.id) orelse return error.NoFm1Device;
    if (m.state != .pocket or ui.view_locked) return;
    if (action.what == .panel) return Windows.openFm1(action.id);
    const index = ui.fm1_slot;
    switch (action.what) {
        .source => {
            const folder = askFolder() orelse return;
            const parent = std.mem.span(call(Text, folder, "UTF8String", .{}));
            const name = try std.fmt.allocPrint(gpa, "{s} FM-1", .{m.title()});
            defer gpa.free(name);
            const to = try std.fs.path.join(gpa, &.{ parent, name });
            defer gpa.free(to);
            try exchange.source(io, gpa, to, m);
            ui.status = "Wrote an FM-1 source folder with the instrument and knob values. See README.txt inside.";
        },
        .read => {
            const file = choose(call(Obj, objc_getClass("NSOpenPanel"), "openPanel", .{}), if (m.kind == .fm1_pocket) &.{ "fm1", "fm1t" } else &.{"fm1"}) orelse return;
            defer gpa.free(file);
            const bytes = try exchange.read(io, gpa, file);
            defer gpa.free(bytes);
            ui.status = try exchange.openInto(session, m, file, bytes, index);
            ui.mark(session);
        },
        .patch, .clip, .merge => {
            const tone = action.what == .patch;
            const base = if (action.what == .merge) choose(call(Obj, objc_getClass("NSOpenPanel"), "openPanel", .{}), &.{"fm1"}) orelse return else null;
            defer if (base) |p| gpa.free(p);
            const template = if (base) |p| try exchange.read(io, gpa, p) else null;
            defer if (template) |raw| gpa.free(raw);
            var data: exchange.work.File = undefined;
            if (tone) {
                data.len = exchange.work.timbre_size;
                data.data[0..exchange.work.timbre_size].* = try exchange.timbre(m, null);
            } else {
                const track = session.stripOf(m.id) orelse return error.NoFm1Clip;
                data = try exchange.sequence(session, m, .{ .strip = track, .scene = session.open.scene }, index, template);
            }
            const save = call(Obj, objc_getClass("NSSavePanel"), "savePanel", .{});
            const name = try std.fmt.allocPrintSentinel(gpa, "{s} {d}.{s}", .{ m.title(), @as(u8, index) + 1, if (tone) "fm1t" else "fm1" }, 0);
            defer gpa.free(name);
            call(void, save, "setNameFieldStringValue:", .{string(name)});
            const dest = choose(save, if (tone) &.{"fm1t"} else &.{"fm1"}) orelse return;
            defer gpa.free(dest);
            // A one-clip export could otherwise overwrite a whole backup.
            try exchange.create(io, dest, data.bytes());
            ui.status = if (tone) "Wrote eight bass settings to an FM1 Open timbre." else if (m.kind == .fm1_pocket) "Wrote bass settings and grid notes. Check gates and probability in Workbench." else "Wrote notes only. The Felucca sound goes with EXPORT SOURCE.";
        },
        else => {},
    }
}

fn savePlayerMidi() void {
    const panel = call(Obj, objc_getClass("NSSavePanel"), "savePanel", .{});
    call(void, panel, "setNameFieldStringValue:", .{string("Chrono Players.mid")});
    const to = choose(panel, &.{"mid"}) orelse return;
    defer gpa.free(to);
    ui.say(Ui.Players.start(ui, session, to));
}

fn chooseReference() void {
    var kinds: [Files.kinds.len]Text = undefined;
    inline for (Files.kinds, &kinds) |k, *to| to.* = (k ++ "\x00")[0..k.len :0];
    const panel = call(Obj, objc_getClass("NSOpenPanel"), "openPanel", .{});
    const chosen = choose(panel, &kinds) orelse return;
    defer gpa.free(chosen);
    Ui.Versus.take(ui, session, chosen);
}
fn saveMixReport() void {
    const reading = ui.mix.reading;
    const panel = call(Obj, objc_getClass("NSSavePanel"), "savePanel", .{});
    call(void, panel, "setNameFieldStringValue:", .{string("Symbiosis-mix.json")});
    const to = choose(panel, &.{"json"}) orelse return;
    defer gpa.free(to);
    @import("mix_report.zig").write(io, gpa, to, session, reading, ui.versus.findings()) catch |e| {
        Windows.reportStatus(if (e == error.NoMeasurement) "Play the mix to measure it first." else "Could not save the mix report.");
        return;
    };
    Windows.reportStatus("Mix measurements saved locally. Run tools/local_mix.py with a local GGUF model to review them.");
}

fn exportDawFile() !void {
    var outgoing = try Daw.prepare(session);
    defer outgoing.deinit();
    if (!try reviewDaw(outgoing.report(), .export_copy)) return;
    const panel = call(Obj, objc_getClass("NSSavePanel"), "savePanel", .{});
    const stem = std.fs.path.stem(path orelse offer orelse "Untitled");
    const name = try std.fmt.allocPrintSentinel(gpa, "{s} Export." ++ daw_extension, .{stem}, 0);
    defer gpa.free(name);
    call(void, panel, "setNameFieldStringValue:", .{string(name)});
    const to = choose(panel, &.{daw_extension}) orelse return;
    defer gpa.free(to);
    try outgoing.write(io, to);
    ui.status = "DAWproject exported. Save keeps your native Symbiosis project.";
}

/// Copies all sounds into a folder beside the project, which is saved with that.
fn collectSounds(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (away() or path == null and !store(false)) return;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const earlier = ui.versions.paths(arena.allocator()) catch &.{};
    const done = Collect.collect(io, gpa, session, path.?, earlier) catch |e| {
        if (e == error.Recording) return ui.say(e);
        return complain("Not all sounds were collected.", e);
    };
    if (!store(false)) return;
    ui.status = Collect.says(done, path.?, &collected);
    awake = 3;
}
/// Room for what is said about it.
var collected: [400]u8 = undefined;
fn location(event: Obj) [2]i32 {
    return place(call(Point, event, "locationInWindow", .{}));
}
fn place(in_window: Point) [2]i32 {
    const at = call(Point, view, "convertPoint:fromView:", .{ in_window, @as(?Obj, null) });
    return cocoa.mapped(at, call(Rect, view, "bounds", .{}), ui.screen.w, ui.screen.h);
}
fn registerPointer(class: Obj) void {
    inline for (.{ "mouseEntered:", "mouseMoved:", "cursorUpdate:" }) |name|
        _ = class_addMethod(class, sel_registerName(name), @ptrCast(&moved), "v@:@");
    _ = class_addMethod(class, sel_registerName("mouseExited:"), @ptrCast(&exited), "v@:@");
}
fn trackPointer() void {
    // Enter/exit, motion and cursor updates, active in the key window. AppKit
    // keeps the area in sync with the visible rect through live resizing.
    const options: usize = 0x01 | 0x02 | 0x04 | 0x20 | 0x200;
    const area = call(Obj, call(Obj, objc_getClass("NSTrackingArea"), "alloc", .{}), "initWithRect:options:owner:userInfo:", .{ call(Rect, view, "bounds", .{}), options, view, @as(?Obj, null) });
    defer call(void, area, "release", .{});
    call(void, view, "addTrackingArea:", .{area});
    call(void, window, "setAcceptsMouseMovedEvents:", .{true});
}
fn moved(_: Obj, selector: Obj, event: Obj) callconv(.c) void {
    if (!call(bool, window, "isKeyWindow", .{})) return;
    pointAt(location(event), selector == sel_registerName("cursorUpdate:"));
}
fn exited(_: Obj, _: Obj, _: Obj) callconv(.c) void {
    clearPointer();
}
fn clearPointer() void {
    pointAt(.{ -1, -1 }, false);
}
fn pointAt(at: [2]i32, update: bool) void {
    const inside = at[0] >= 0 and at[1] >= 0 and at[0] < ui.screen.w and at[1] < ui.screen.h;
    pointer = if (inside) at else null;
    const old = ui.roll.hovered;
    const edge = ui.roll.on_edge;
    const resize = if (inside) ui.hover(at[0], at[1]) else ui.hover(-1, -1);
    if (old != ui.roll.hovered or edge != resize) awake = @max(awake, 2);
    // A cursorUpdate: explicitly asks us to reassert the current shape.
    const split = inside and ui.splitHover(at[0], at[1]);
    if (resize != resize_cursor or split != split_cursor or update) {
        resize_cursor = resize;
        split_cursor = split;
        call(void, call(Obj, objc_getClass("NSCursor"), if (split) "resizeUpDownCursor" else if (resize) "resizeLeftRightCursor" else "arrowCursor", .{}), "set", .{});
    }
}
/// Follows the size of the window.
fn fit() void {
    const size = call(Rect, view, "bounds", .{}).size;
    Displays.resize(&ui.screen, size, .project);
}
fn resized(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    fit();
    if (pointer != null) pointer = place(call(Point, window, "mouseLocationOutsideOfEventStream", .{}));
    show();
}
/// Draws everything in the next size, or in the one that was chosen last.
fn sizeText(step: usize) void {
    Displays.larger = Displays.sizes[step % Displays.sizes.len];
    call(void, call(Obj, objc_getClass("NSUserDefaults"), "standardUserDefaults", .{}), "setInteger:forKey:", .{ @as(isize, @intCast(step % Displays.sizes.len)), string(size_key) });
}
fn textSize() usize {
    const at = call(isize, call(Obj, objc_getClass("NSUserDefaults"), "standardUserDefaults", .{}), "integerForKey:", .{string(size_key)});
    return @intCast(std.math.clamp(at, 0, @as(isize, Displays.sizes.len - 1)));
}
/// Tells VoiceOver what is new, while it is on.
fn speak() void {
    if (!call(bool, call(Obj, objc_getClass("NSWorkspace"), "sharedWorkspace", .{}), "isVoiceOverEnabled", .{})) return;
    var room: [192]u8 = undefined;
    const text = speech.next(ui.status, ui.described(session, pointer, &room)) orelse return;
    const content = call(?Obj, call(Obj, objc_getClass("NSString"), "alloc", .{}), "initWithBytes:length:encoding:", .{ text.ptr, text.len, @as(usize, 4) }) orelse return;
    defer call(void, content, "release", .{});
    const info = call(Obj, objc_getClass("NSDictionary"), "dictionaryWithObject:forKey:", .{ content, NSAccessibilityAnnouncementKey });
    NSAccessibilityPostNotificationWithUserInfo(window, NSAccessibilityAnnouncementRequestedNotification, info);
}
fn resigned(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    ui.letGo(session);
    if (ui.drag == .knob or ui.drag == .stick or ui.drag == .bars or ui.drag == .notes or ui.drag == .cable_depth) ui.up(session, -1, -1);
    clearPointer();
    session.engine.room.talk.store(false, .release);
    awake = 3;
}
fn displaysChanged(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    Windows.recover(false);
    Editor.checkDisplays(session);
    awake = 3;
}
fn windowAction(_: Obj, _: Obj, item: Obj) callconv(.c) void {
    arrange(@fromBackingInt(@intCast(call(isize, item, "tag", .{}))));
}
fn showHelpCard(_: Obj, _: Obj, item: Obj) callconv(.c) void {
    const index = std.math.cast(usize, call(isize, item, "tag", .{})) orelse return;
    if (index < Menus.cards.len) carryOut(&Menus.cards[index]);
}
/// The finder has found one of the menu items that only the window system can carry out.
fn carryOut(i: *const Menus.Item) void {
    if (i.card) |card| {
        HelpWindow.show(card, view, window) catch {
            ui.status = "The quick reference could not be read. Check the PDF in the app’s Resources folder.";
            awake = 3;
        };
        return;
    }
    if (i.window) |w| return arrange(w);
    const sel = sel_registerName(i.action orelse return);
    const to: ?Obj = if (class_getInstanceMethod(call(Obj, view, "class", .{}), sel) != null) view else null;
    _ = call(bool, call(Obj, objc_getClass("NSApplication"), "sharedApplication", .{}), "sendAction:to:from:", .{ sel, to, view });
}
fn arrange(action: Menus.Window) void {
    Windows.act(action) catch |err| {
        ui.status = switch (err) {
            error.OneScreen => "Connect another display to move this window.",
            error.LockedLayout => "Unlock the view before changing the window layout.",
            error.FullScreen => "Leave full screen before changing the window layout.",
            error.EmptyLayout => "Save a window layout in this slot first.",
            else => "The window could not be opened.",
        };
    };
}
fn command(_: Obj, sel: Obj, item: ?Obj) callconv(.c) void {
    const what: Ui.Command = for (edits) |e| {
        if (sel == sel_registerName(e.name)) break e.what;
    } else @fromBackingInt(@intCast(call(isize, item orelse return, "tag", .{})));
    awake = 3;
    // AppKit can reach the app delegate after the key window declines an edit.
    const active = Windows.keyWindow() orelse return;
    if (active != window) switch (what) {
        .view_lock => return Windows.toggleLock(active),
        // Project views have one home even when a touch window has focus.
        // Keep ordinary edits and the window lock local to the key window.
        .preferences, .mappings, .session_view, .clip_view, .studio_view, .controls_view, .dj_view, .page, .rack, .lab => Windows.act(.project_window) catch return,
        else => return,
    };
    ui.command(session, what);
}
/// The pasteboard of the system, for text only.
fn putText(text: []const u8) void {
    const s = stringOf(text) orelse return;
    const board = call(Obj, objc_getClass("NSPasteboard"), "generalPasteboard", .{});
    _ = call(isize, board, "clearContents", .{});
    _ = call(bool, board, "setString:forType:", .{ s, string("public.utf8-plain-text") });
}
fn getText(alloc: std.mem.Allocator) ?[]u8 {
    const board = call(Obj, objc_getClass("NSPasteboard"), "generalPasteboard", .{});
    const s = call(?Obj, board, "stringForType:", .{string("public.utf8-plain-text")}) orelse return null;
    return alloc.dupe(u8, std.mem.span(call(?Text, s, "UTF8String", .{}) orelse return null)) catch null;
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
    if (call(bool, window, "isKeyWindow", .{})) pointAt(at, false);
    awake = 3;
}
fn dragged(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    const at = location(event);
    modify(event);
    ui.move(session, at[0], at[1]);
    if (call(bool, window, "isKeyWindow", .{})) pointAt(at, false);
    awake = 3;
}
fn up(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    const at = location(event);
    modify(event);
    ui.up(session, at[0], at[1]);
    if (call(bool, window, "isKeyWindow", .{})) pointAt(at, false);
    awake = 3;
}
fn wheel(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    // A mouse with a plain wheel counts in lines instead of points.
    const k: f64 = if (call(bool, event, "hasPreciseScrollingDeltas", .{})) 1 else 12;
    const dx = call(f64, event, "scrollingDeltaX", .{}) * k;
    const dy = call(f64, event, "scrollingDeltaY", .{}) * k;
    const at = location(event);
    modify(event);
    // With the Command key it zooms.
    if (call(usize, event, "modifierFlags", .{}) & 1 << 20 != 0) ui.zoom(session, at[0], at[1], @exp(dy / 100)) else ui.wheel(session, at[0], at[1], @intFromFloat(-dx), @intFromFloat(-dy));
    awake = 3;
}
fn pinch(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    const at = location(event);
    modify(event);
    ui.zoom(session, at[0], at[1], @exp(call(f64, event, "magnification", .{})));
    awake = 3;
}
fn letterOf(event: Obj) ?u16 {
    const text = call(Obj, event, "charactersIgnoringModifiers", .{});
    if (Ui.DJ.listens(ui)) if (Ui.DJ.digit(call(u16, event, "keyCode", .{}))) |ch| return ch;
    return if (call(usize, text, "length", .{}) == 0) null else call(u16, text, "characterAtIndex:", .{@as(usize, 0)});
}
fn keyDown(_: Obj, _: Obj, event: Obj) callconv(.c) void {
    // Those with a command key belong to the menus.
    if (call(usize, event, "modifierFlags", .{}) & 1 << 20 != 0) return;
    const ch = letterOf(event) orelse return;
    // Only the arrows and what is typed repeat.
    if (call(bool, event, "isARepeat", .{}) and ui.typing == .none and !ui.finder.on and (ch < 0xf700 or ch > 0xf703)) return;
    awake = 3;
    modify(event);
    _ = ui.key(session, ch, .{ .shift = ui.fine, .option = ui.twin, .text = std.mem.span(call(Text, call(Obj, event, "characters", .{}), "UTF8String", .{})) });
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
/// Where songs are kept, and where some of the last ones were.
fn songFolders() void {
    const files = call(Obj, objc_getClass("NSFileManager"), "defaultManager", .{});
    const songs = &ui.browser.songs;
    const usual = call(Obj, NSHomeDirectory(), "stringByAppendingPathComponent:", .{string("Music/Symbiosis")});
    const all = call(Obj, objc_getClass("NSMutableArray"), "arrayWithObject:", .{usual});
    if (call(?Obj, call(Obj, objc_getClass("NSUserDefaults"), "standardUserDefaults", .{}), "stringArrayForKey:", .{string(songs_key)})) |own| call(void, all, "addObjectsFromArray:", .{own});
    for (0..call(usize, all, "count", .{})) |i| {
        const p = call(Obj, all, "objectAtIndex:", .{i});
        if (call(bool, files, "fileExistsAtPath:", .{p})) songs.add(gpa, std.mem.span(call(Text, p, "UTF8String", .{}))) catch {};
    }
}
/// Songs are looked for where this one is, and where others were.
fn addSongs(file: []const u8) void {
    const folder = std.fs.path.dirname(file) orelse return;
    const many = ui.browser.songs.places.items.len;
    ui.browser.songs.add(gpa, folder) catch return;
    if (ui.browser.songs.places.items.len == many) return;
    const p = stringOf(folder) orelse return;
    const defaults = call(Obj, objc_getClass("NSUserDefaults"), "standardUserDefaults", .{});
    const all = call(Obj, objc_getClass("NSMutableArray"), "array", .{});
    call(void, all, "addObject:", .{p});
    if (call(?Obj, defaults, "stringArrayForKey:", .{string(songs_key)})) |old| for (0..@min(most_songs - 1, call(usize, old, "count", .{}))) |i| {
        const x = call(Obj, old, "objectAtIndex:", .{i});
        if (!call(bool, x, "isEqualToString:", .{p})) call(void, all, "addObject:", .{x});
    };
    call(void, defaults, "setObject:forKey:", .{ all, string(songs_key) });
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
/// The network belongs to this from now on.
fn networkAt(folder: []u8) void {
    gpa.free(network);
    network = folder;
    ui.streams.chosen = folder;
}
/// The network does not come with the program. Asks where it is, and remembers
/// that.
fn chooseNetwork() void {
    const way = ask("Where is the network for Watershed?", "It tells voice, drums and bass from each other, and this copy of Symbiosis was built without it. The page says how to get it. If you have it already, choose its folder.", &.{ "Choose the Folder…", "Open the Page", "Cancel" });
    if (way == .second) {
        const url = call(Obj, objc_getClass("NSURL"), "URLWithString:", .{string(network_page)});
        _ = call(bool, call(Obj, objc_getClass("NSWorkspace"), "sharedWorkspace", .{}), "openURL:", .{url});
    }
    const p = if (way == .first) askFolder() else null;
    const found = Watershed.find(io, gpa, std.mem.span(call(Text, p orelse {
        ui.streams.next = null;
        return;
    }, "UTF8String", .{}))) catch |e| return complain("The network was not found.", e);
    networkAt(found orelse {
        ui.streams.next = null;
        _ = ask("There is no network for Watershed in this folder.", "Choose the folder in which dsp.safetensors and mask.mlmodelc lie side by side.", &.{"OK"});
        return;
    });
    call(void, call(Obj, objc_getClass("NSUserDefaults"), "standardUserDefaults", .{}), "setObject:forKey:", .{ stringOf(network) orelse return, string(network_key) });
    Ui.Streams.proceed(ui, session);
}
fn xdEligible() bool {
    const m = ui.midi orelse return false;
    return !session.engine.playing.load(.acquire) and !session.recording() and
        !m.stale.load(.acquire) and @import("ui/minilogue.zig").soleTarget(m);
}

fn xdFile(action: @import("minilogue.zig").Action) void {
    const space = call(Obj, objc_getClass("NSWorkspace"), "sharedWorkspace", .{});
    switch (action) {
        .upload, .reveal => {
            const resource = @import("minilogue.zig").resource(ui.preferences.xd_slot) orelse {
                ui.status = "Choose a Symbiosis library oscillator.";
                return;
            };
            if (action == .upload) {
                ui.status = XdUpload.begin(&xdEligible, resource);
                return;
            }
            const bundle = call(Obj, objc_getClass("NSBundle"), "mainBundle", .{});
            const file = call(?Obj, bundle, "pathForResource:ofType:", .{ string(resource), string("mnlgxdunit") }) orelse blk: {
                var relative_buf: [128]u8 = undefined;
                const relative = string(std.fmt.bufPrintSentinel(&relative_buf, "hardware/minilogue-xd/{s}{s}.mnlgxdunit", .{ if (ui.preferences.xd_slot == 1) "" else "units/", resource }, 0) catch return);
                if (call(?Obj, bundle, "bundleIdentifier", .{}) != null) {
                    ui.status = "Oscillator is missing from the application bundle.";
                    return;
                }
                break :blk call(Obj, call(Obj, objc_getClass("NSURL"), "fileURLWithPath:", .{relative}), "path", .{});
            };
            if (!call(bool, space, "selectFile:inFileViewerRootedAtPath:", .{ file, string("") })) ui.status = "Could not reveal the bundled oscillator.";
        },
        .cli, .librarian => {
            if (action == .librarian and call(bool, space, "launchApplication:", .{string("minilogue xd Sound Librarian")})) return;
            const webpage: Text = if (action == .librarian) "https://www.korg.com/us/support/download/software/0/811/4223/" else "https://github.com/korginc/logue-sdk/tree/main/tools/logue-cli";
            const url = call(Obj, objc_getClass("NSURL"), "URLWithString:", .{string(webpage)});
            if (!call(bool, space, "openURL:", .{url})) ui.status = "Unable to open Korg's download page.";
        },
    }
}

/// Shows the newest file in the Finder, or the folder.
fn reveal() void {
    const space = call(Obj, objc_getClass("NSWorkspace"), "sharedWorkspace", .{});
    const file: ?Obj = if (ui.exports.made.items.len > 0) stringOf(ui.exports.made.items[0].file.path) else null;
    if (file) |f| if (call(bool, space, "selectFile:inFileViewerRootedAtPath:", .{ f, string("") })) return;
    if (!call(bool, space, "openFile:", .{stringOf(exports) orelse return})) ui.status = "There is no export in this folder yet.";
}
/// The folder is there as soon as somebody looks for it, so that skins can be put into it.
fn showSkins() void {
    const w = ui.look.wardrobe orelse return;
    std.Io.Dir.cwd().createDirPath(io, w.folder) catch {};
    const space = call(Obj, objc_getClass("NSWorkspace"), "sharedWorkspace", .{});
    if (!call(bool, space, "openFile:", .{stringOf(w.folder) orelse return})) ui.status = "The folder with your skins could not be opened.";
}
/// Shows the chosen version in the Finder, or the folder of all of them.
fn revealVersion() void {
    const v = &ui.versions;
    const space = call(Obj, objc_getClass("NSWorkspace"), "sharedWorkspace", .{});
    if (v.chosen()) |e| if (v.place.pathOf(gpa, e)) |file| {
        defer gpa.free(file);
        if (stringOf(file)) |f| if (call(bool, space, "selectFile:inFileViewerRootedAtPath:", .{ f, string("") })) return;
    } else |_| {};
    if (!call(bool, space, "openFile:", .{stringOf(v.place.folder) orelse return})) ui.say(error.NoVersion);
}
/// The chosen version can come back from there.
fn trashVersion() void {
    const v = &ui.versions;
    const e = v.chosen() orelse return ui.say(error.NoVersion);
    const file = v.place.pathOf(gpa, e) catch |x| return ui.say(x);
    defer gpa.free(file);
    const url = call(Obj, objc_getClass("NSURL"), "fileURLWithPath:", .{stringOf(file) orelse return});
    const none: ?*?Obj = null;
    const gone = call(bool, call(Obj, objc_getClass("NSFileManager"), "defaultManager", .{}), "trashItemAtURL:resultingItemURL:error:", .{ url, none, none });
    ui.status = if (gone) "This version is in the Trash. From there it can come back into the folder." else "This version did not go to the Trash. Its disk may have none.";
    v.refresh() catch |x| ui.say(x);
}
fn stringOf(text: []const u8) ?Obj {
    const z = gpa.dupeSentinel(u8, text, 0) catch return null;
    defer gpa.free(z);
    return string(z);
}
/// An export does not mind that nobody touches the computer, nor does Watershed.
fn stayAwake(on: bool) void {
    if (on == (activity != null)) return;
    const process = call(Obj, objc_getClass("NSProcessInfo"), "processInfo", .{});
    if (activity) |a| {
        activity = null;
        call(void, process, "endActivity:", .{a});
        call(void, a, "release", .{});
    } else {
        // Somebody asked for it, and waits for it.
        const a = call(?Obj, process, "beginActivityWithOptions:reason:", .{ @as(u64, 0x00ffffff), string("Working on audio") }) orelse return;
        activity = call(Obj, a, "retain", .{});
    }
}
/// Asks for a folder, and remembers it.
fn searchFolders(request: Ui.Preferences.FolderRequest) void {
    switch (request) {
        .add => |kind| {
            const panel = call(Obj, objc_getClass("NSOpenPanel"), "openPanel", .{});
            call(void, panel, "setCanChooseDirectories:", .{true});
            call(void, panel, "setCanChooseFiles:", .{false});
            call(void, panel, "setCanCreateDirectories:", .{true});
            call(void, panel, "setAllowsMultipleSelection:", .{true});
            call(void, panel, "setPrompt:", .{string("Add Folders")});
            call(void, panel, "setMessage:", .{string(switch (kind) {
                .dj => "Choose music folders to scan for the DJ library, including subfolders.",
                .plugins => "Choose trusted folders containing VST3 or CLAP plug-ins. Plug-ins run code on your Mac.",
                .drums => "Choose sample folders to browse in Drum Station.",
            })});
            if (call(isize, panel, "runModal", .{}) != 1) return;
            var names: [Locations.most + 1][]const u8 = undefined;
            Ui.Preferences.choose(ui, session, kind, chosenIn(panel, &names));
        },
        .reveal => |entry| {
            const paths = ui.preferences.paths(entry.kind);
            if (entry.index >= paths.len) return;
            const folder = stringOf(paths[entry.index]) orelse return;
            const space = call(Obj, objc_getClass("NSWorkspace"), "sharedWorkspace", .{});
            if (!Locations.available(io, paths[entry.index]) or !call(bool, space, "openFile:", .{folder}))
                ui.status = "This folder is unavailable. Reconnect the drive and refresh.";
        },
    }
}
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
/// What a game controller does. It is silent while another program is in front.
fn hearPad(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    const now = Midi.now();
    const pad = Gamepad.read(ui.control.id);
    // After a pause nothing repeats at once.
    const passed = @min(0.1, @as(f64, @floatFromInt(now -| pads_at)) / Midi.second());
    pads_at = now;
    if (Ui.Control.update(ui, session, pad, @floatCast(passed))) awake = 3;
    if (pad.id == 0) if (pads) |t| {
        pads = null;
        call(void, t, "invalidate", .{});
    };
}
var terminating: std.atomic.Value(bool) = .init(false);
fn requestTermination(_: std.posix.SIG) callconv(.c) void {
    terminating.store(true, .release);
}

/// The look that the head of the window belongs to.
var worn: u32 = 0;
fn refresh(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (terminating.swap(false, .acq_rel)) {
        const app = call(Obj, objc_getClass("NSApplication"), "sharedApplication", .{});
        call(void, app, "stop:", .{@as(?Obj, null)});
        call(void, app, "postEvent:atStart:", .{ cocoa.nudge(), true });
        return;
    }
    session.engine.collect();
    Narrate.tend(session);
    if (audio) |a| {
        const now = @as(f32, @floatFromInt(a.load.swap(0, .monotonic))) / 1000;
        ui.load = @max(now, ui.load * 0.97);
    }
    if (ui.tick(session)) awake = 3;
    if (XdUpload.poll()) |message| {
        ui.status = message;
        awake = 3;
    }
    speak();
    looked +%= 1;
    if (pads == null and looked % 30 == 0 and Gamepad.read(0).id != 0) {
        pads_at = Midi.now();
        pads = call(Obj, objc_getClass("NSTimer"), "scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:", .{ @as(f64, 1.0 / 120.0), view, sel_registerName("hearPad:"), @as(?Obj, null), true });
    }
    stayAwake(ui.players.job != null or ui.exports.job != null or ui.streams.job != null or ui.birds.job != null or ui.ice.job != null);
    if (Editor.refresh(session)) |id| {
        ui.status = "This plug-in has no window.";
        Windows.rejected(id);
        awake = 3;
    }
    // Its knobs may move without a word to us. If nothing did, nothing is kept.
    if (Editor.any() or Editor.remote(session)) ui.versions.touch();
    entitle();
    // The window goes on behind the question.
    if (marker.left) |left| if (!asking) {
        awake = 3;
        asking = true;
        defer asking = false;
        return remember(left);
    };
    marker.record(session);
    if (marker.opening and Midi.now() -| opened > @as(u64, @intFromFloat(10 * Midi.second()))) marker.calm();
    if (ui.asked) |id| {
        ui.asked = null;
        awake = 3;
        if (session.patch.find(id)) |m| if (m.state == .plugin and m.state.plugin.core != null and m.state.plugin.core.? == .pd) editPatch(m.state.plugin.core.?.pd) else Editor.open(m, session.engine.alloc) catch {
            ui.status = "This plugin has no window.";
        };
    }
    if (ui.wants) |what| {
        ui.wants = null;
        awake = 3;
        switch (what) {
            .fm1 => |action| fm1File(action) catch |e| {
                ui.status = @import("../fm1/exchange.zig").explain(e);
            },
            .players => savePlayerMidi(),
            .mix_report => saveMixReport(),
            .reference_file => chooseReference(),
            .folder => chooseFolder(),
            .folders => |request| searchFolders(request),
            .exports => chooseExports(),
            .xd => |action| xdFile(action),
            .reveal => reveal(),
            .notes => openNotes(),
            .tuning => |file| openTuning(file),
            .skins => showSkins(),
            .look => |p| Ui.Dresser.press(ui, session, p, 0, 0),
            .versions => revealVersion(),
            .trash => trashVersion(),
            .network => chooseNetwork(),
            .larger_text => {
                const step = (textSize() + 1) % Displays.sizes.len;
                sizeText(step);
                fit();
                ui.status = ([_][]const u8{ "Text and controls at their usual size.", "Text and controls a quarter larger.", "Text and controls half as large again." })[step];
            },
            .pace => pace(),
            .lost => |n| findSounds(n),
            .wake => |id| wakePlugins(id),
            .menu => |i| carryOut(i),
            .wavetable => |request| {
                const panel = call(Obj, objc_getClass("NSOpenPanel"), "openPanel", .{});
                if (choose(panel, &.{ "wav", "wave" })) |chosen| {
                    defer gpa.free(chosen);
                    Ui.Wave16.load(ui, session, request, chosen) catch |e| complain("Choose a WAV with complete cycles of 2048 samples.", e);
                }
            },
            .instrument => |x| {
                const panel = call(Obj, objc_getClass("NSSavePanel"), "savePanel", .{});
                call(void, panel, "setNameFieldStringValue:", .{string(switch (x.kind) {
                    inline else => |k| "Instrument." ++ @tagName(k),
                })});
                if (choose(panel, &.{switch (x.kind) {
                    inline else => |k| @tagName(k),
                }})) |to| {
                    defer gpa.free(to);
                    ui.say(Ui.SampleKeys.save(ui, session, x.id, to));
                }
            },
            .sample => |id| hearing(.{ .sampler = id }),
            .sound => |spot| hearing(.{ .cell = spot }),
            .lay => |to| hearing(.{ .lane = to }),
        }
    }
    if (session.busy() or ui.spectra.pending) awake = 3;
    if (worn != ui.look.stamp) {
        worn = ui.look.stamp;
        cocoa.dress(window, ui.look.skin());
        awake = 3;
    }
    Windows.refresh(awake != 0);
    if (link) |l| call(void, l, "setPaused:", .{awake == 0 or Layers.glass == null});
    if (awake == 0) return;
    awake -= 1;
    // The display asks for pictures by itself, unless it does not show this window.
    if (link != null and Midi.now() -| glided < @as(u64, @intFromFloat(0.05 * Midi.second()))) return;
    show();
}
fn show() void {
    ui.draw(session);
    if (pointer) |at| pointAt(at, false);
    call(void, view, "setNeedsDisplay:", .{true});
}
/// Between two rounds of `refresh`, only what moves by itself is drawn anew.
fn glide(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {
    if (Layers.glass == null) return;
    const now = Midi.now();
    if (session.headroom.ease_graphics and now -| glided < @as(u64, @intFromFloat(0.029 * Midi.second()))) return;
    glided = now;
    show();
}
/// Sixty pictures in a second are smooth, and more would only take power.
fn keepTime() void {
    if (Layers.glass == null or class_getInstanceMethod(call(Obj, view, "class", .{}), sel_registerName("displayLinkWithTarget:selector:")) == null) return;
    const l = call(?Obj, view, "displayLinkWithTarget:selector:", .{ view, sel_registerName("glide:") }) orelse return;
    call(void, l, "setPreferredFrameRateRange:", .{Rates{ .least = 30, .most = 60, .best = 60 }});
    for ([_]Text{ "kCFRunLoopDefaultMode", "NSEventTrackingRunLoopMode" }) |mode| call(void, l, "addToRunLoop:forMode:", .{ call(Obj, objc_getClass("NSRunLoop"), "currentRunLoop", .{}), string(mode) });
    link = l;
}
/// The song is built anew at the rate of the audio interface.
fn pace() void {
    if (away()) return;
    if (ui.exports.job != null or ui.streams.job != null or ui.birds.job != null or ui.ice.job != null) {
        ui.status = "Something is still being worked out from this song. Wait until it is done.";
        return;
    }
    Windows.resign();
    ui.interface.?.pace(session) catch |e| return complain("The song keeps its rate.", e);
    ui.renew(session);
    session.history.mark(session) catch {};
    ui.status = "The song plays at the rate of the interface now. Undo begins anew from here.";
}
/// Asks where the sounds are that are gone: a folder with them, or a single one.
fn findSounds(which: u64) void {
    if (away()) return;
    if (!@import("lost.zig").any(gpa, session)) {
        ui.status = "No sound of this song is missing.";
        return;
    }
    const panel = call(Obj, objc_getClass("NSOpenPanel"), "openPanel", .{});
    call(void, panel, "setCanChooseDirectories:", .{true});
    call(void, panel, "setMessage:", .{string("Choose the folder that the missing sounds are in now. Folders inside it are searched too. Or choose one missing sound.")});
    const place_now = choose(panel, &.{"public.audio"}) orelse return;
    defer gpa.free(place_now);
    const stat = std.Io.Dir.cwd().statFile(io, place_now, .{}) catch |e| return complain("The sounds were not found.", e);
    ui.findSounds(session, io, place_now, stat.kind == .directory, which) catch |e| ui.say(e);
}
/// Asks for a sound, and puts it there.
fn hearing(to: Ui.Target) void {
    // What macOS counts as sound, and the raw blocks of the console.
    const panel = call(Obj, objc_getClass("NSOpenPanel"), "openPanel", .{});
    // A sampler takes many at once, or a folder of them.
    const keys = to == .sampler and if (session.patch.find(to.sampler)) |m| m.kind == .sample_keys else false;
    const many = keys or to == .sampler and if (session.patch.find(to.sampler)) |m| Session.sampler(m) != null else false;
    call(void, panel, "setAllowsMultipleSelection:", .{many});
    call(void, panel, "setCanChooseDirectories:", .{many});
    const from = choose(panel, if (keys) &.{ "public.audio", "brr", "sfz", "multisample" } else &.{ "public.audio", "brr" }) orelse {
        ui.sampler.adding = false;
        return;
    };
    defer gpa.free(from);
    ui.status = "";
    var room: [@import("drums").Wolf16.Pack.most][]const u8 = undefined;
    const all = if (many) chosenIn(panel, &room) else room[0..0];
    ui.receive(session, if (all.len > 1) all else &.{from}, to) catch |e| complain("The sound was not loaded.", e);
    session.history.mark(session) catch {};
}
/// Asks for a scale or a keyboard, by which the song is tuned from now on.
fn openTuning(file: Ui.Tunings.File) void {
    const from = choose(call(Obj, objc_getClass("NSOpenPanel"), "openPanel", .{}), &.{switch (file) {
        inline else => |x| @tagName(x),
    }}) orelse return;
    defer gpa.free(from);
    ui.say(Ui.Tunings.open(ui, session, from));
    session.history.mark(session) catch {};
}
/// Asks for a file with notes, which go to new tracks.
fn openNotes() void {
    const from = choose(call(Obj, objc_getClass("NSOpenPanel"), "openPanel", .{}), &.{ "public.midi-audio", "mid", "midi", "kar", "musicxml", "xml", "lrc" }) orelse return;
    defer gpa.free(from);
    ui.status = "";
    ui.say(ui.receive(session, &.{from}, .fresh));
    session.history.mark(session) catch {};
}
/// Files from the Finder. Shows where they would go. 1 asks for a copy, which
/// is what the arrow shows.
fn dragOver(_: Obj, _: Obj, info: Obj) callconv(.c) usize {
    if (ui.preferences.current) |page| return @intFromBool(page.kind() != null);
    const at = place(call(Point, info, "draggingLocation", .{}));
    // What it is decides where it can go.
    var first: [1][]const u8 = undefined;
    const known = pathsOf(info, &first);
    const long = if (known.len > 0) @min(known[0].len, guest_path.len) else 0;
    if (long > 0) @memcpy(guest_path[0..long], known[0][known[0].len - long ..]);
    guest.path = guest_path[0..long];
    if (Daw.matches(guest.path) or Fm1.recognizes(guest.path)) {
        if (projectLocked()) return 0;
        // The archive opens as a whole song, without a clip drop target.
        ui.drag = .none;
        awake = 3;
        return 1;
    }
    ui.drag = .{ .carry = .{ .what = .{ .pick = .{ .file = &guest } }, .x = at[0], .y = at[1], .moved = true } };
    ui.leaf(session, at[0], at[1]);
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
    // As many as a sampler can put across the keys. Whatever has less room takes the first.
    var room: [@import("drums").Wolf16.Pack.most][]const u8 = undefined;
    return dropPaths(at, pathsOf(info, &room));
}
fn dropPaths(at: [2]i32, paths: []const []const u8) bool {
    if (paths.len == 0) return false;
    if (Ui.Dresser.accepts(paths[0])) {
        Ui.Dresser.import(ui, session, paths[0]);
        awake = 3;
        return true;
    }
    if (Ui.Tunings.kindOf(paths[0]) != null) {
        // A scale and its keyboard may come together.
        for (paths) |p| if (Ui.Tunings.kindOf(p) != null) ui.say(Ui.Tunings.open(ui, session, p));
        session.history.mark(session) catch {};
        awake = 3;
        return true;
    }
    if (ui.preferences.current) |page| {
        const kind = page.kind() orelse return false;
        Ui.Preferences.choose(ui, session, kind, paths);
        awake = 3;
        return true;
    }
    for (paths) |p| if (Daw.matches(p) or Fm1.recognizes(p)) {
        if (paths.len == 1) return importFrom(p);
        ui.status = "Drop one exchange file at a time to open it as a new song.";
        awake = 3;
        return false;
    };
    ui.drop(session, at[0], at[1], paths);
    awake = 3;
    return true;
}
/// The files that somebody drags over the window.
fn pathsOf(info: Obj, paths: [][]const u8) []const []const u8 {
    const classes = call(Obj, objc_getClass("NSArray"), "arrayWithObject:", .{objc_getClass("NSURL")});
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
fn updateLayer(obj: Obj, _: Obj) callconv(.c) void {
    if (!layers.publish(obj, &ui.screen)) awake = @max(awake, 1);
}

test {
    _ = Editor;
    _ = Windows;
    _ = Layers;
    _ = Displays;
    _ = cocoa;
}

test "display native view hit testing and responder-directed editing across aspect ratios" {
    const t = try @import("ui/tests.zig").Test.init();
    defer t.deinit();
    const pool = call(Obj, objc_getClass("NSAutoreleasePool"), "new", .{});
    defer call(void, pool, "drain", .{});
    const app = call(Obj, objc_getClass("NSApplication"), "sharedApplication", .{});
    const class = objc_allocateClassPair(objc_getClass("NSView"), "SymbiosisTestDisplayView", 0) orelse return error.Window;
    inline for (.{ "acceptsFirstResponder", "isFlipped", "isOpaque", "wantsUpdateLayer" }) |name|
        _ = class_addMethod(class, sel_registerName(name), @ptrCast(&yes), "B@:");
    _ = class_addMethod(class, sel_registerName("command:"), @ptrCast(&command), "v@:@");
    _ = class_addMethod(class, sel_registerName("windowAction:"), @ptrCast(&windowAction), "v@:@");
    registerPointer(class);
    registerEdits(class);
    registerHelp(class);
    objc_registerClassPair(class);
    ui = t.ui;
    session = t.s;
    ui.view_locked = true;
    try std.testing.expect(!shouldClose(app, app, null));
    ui.view_locked = false;
    const frame = Rect{ .origin = .{ .x = 30, .y = 40 }, .size = .{ .w = 1100, .h = 700 } };
    window = call(Obj, call(Obj, objc_getClass("NSWindow"), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ frame, @as(usize, 15), @as(usize, 2), false });
    call(void, window, "setReleasedWhenClosed:", .{false});
    defer call(void, window, "release", .{});
    defer call(void, window, "close", .{});
    view = call(Obj, call(Obj, class, "alloc", .{}), "initWithFrame:", .{frame});
    defer call(void, view, "release", .{});
    call(void, window, "setContentView:", .{view});
    trackPointer();
    try std.testing.expect(call(bool, window, "acceptsMouseMovedEvents", .{}));
    try std.testing.expect(call(usize, call(Obj, view, "trackingAreas", .{}), "count", .{}) > 0);
    const previous = call(?Obj, app, "mainMenu", .{});
    const windows_menu = call(?Obj, app, "windowsMenu", .{});
    const help_menu = call(?Obj, app, "helpMenu", .{});
    defer call(void, app, "setMainMenu:", .{previous});
    defer call(void, app, "setWindowsMenu:", .{windows_menu});
    defer call(void, app, "setHelpMenu:", .{help_menu});
    menu(app);
    for (Menus.cards, 0..) |card, i| {
        const item = call(Obj, call(Obj, app, "helpMenu", .{}), "itemWithTitle:", .{string(card.title.?)});
        try std.testing.expect(call(?Obj, item, "target", .{}) == view);
        try std.testing.expectEqual(@as(isize, @intCast(i)), call(isize, item, "tag", .{}));
    }
    const bar = call(Obj, app, "mainMenu", .{});
    const edit = call(Obj, call(Obj, bar, "itemAtIndex:", .{@as(isize, 2)}), "submenu", .{});
    inline for (.{ "Cut", "Paste", "Delete", "Undo" }) |title| {
        const item = call(Obj, edit, "itemWithTitle:", .{string(title)});
        try std.testing.expect(call(?Obj, item, "target", .{}) == null);
    }
    const views = call(Obj, call(Obj, bar, "itemAtIndex:", .{@as(isize, 4)}), "submenu", .{});
    for ([_]Text{ "Session View", "Clip Editor", "Grid or Timeline" }, [_]Ui.Command{ .session_view, .clip_view, .page }) |title, action| {
        const item = call(?Obj, views, "itemWithTitle:", .{string(title)}) orelse return error.MissingView;
        try std.testing.expect(call(?Obj, item, "target", .{}) == view);
        try std.testing.expectEqual(@as(isize, @backingInt(action)), call(isize, item, "tag", .{}));
    }
    inline for (.{ "Mixer Window", "Touch Grid", "Quick Mix", "Stage Display", "Bring All Windows Back" }) |title| {
        const item = call(Obj, call(Obj, app, "windowsMenu", .{}), "itemWithTitle:", .{string(title)});
        try std.testing.expect(call(?Obj, item, "target", .{}) == view);
    }
    for ([_]Size{ .{ .w = 1200, .h = 800 }, .{ .w = 5120, .h = 1440 }, .{ .w = 1920, .h = 3000 }, .{ .w = 10000, .h = 850 } }) |size| {
        call(void, view, "setFrameSize:", .{size});
        fit();
        ui.draw(session);
        const want = for (ui.hits[0..ui.count]) |h| {
            if (h.action == .preferences and h.action.preferences == .open) break h.at;
        } else return error.NoSettings;
        const pt = Point{
            .x = (@as(f64, @floatFromInt(want.x)) + @as(f64, @floatFromInt(want.w)) / 2) * size.w / @as(f64, @floatFromInt(ui.screen.w)),
            .y = (@as(f64, @floatFromInt(want.y)) + @as(f64, @floatFromInt(want.h)) / 2) * size.h / @as(f64, @floatFromInt(ui.screen.h)),
        };
        const at = place(call(Point, view, "convertPoint:toView:", .{ pt, @as(?Obj, null) }));
        try std.testing.expect(want.has(at[0], at[1]));
    }
}

test "display MIDI roll resize cursor follows a stretch, releases on exit or lost focus and idles" {
    const expect = std.testing.expect;
    const pool = call(Obj, objc_getClass("NSAutoreleasePool"), "new", .{});
    defer call(void, pool, "drain", .{});
    const app = call(Obj, objc_getClass("NSApplication"), "sharedApplication", .{});
    const cursors = objc_getClass("NSCursor");
    const original = call(Obj, cursors, "currentCursor", .{});
    defer call(void, original, "set", .{});
    const r = try @import("ui/tests.zig").Roll.init();
    defer r.t.deinit();
    ui = r.t.ui;
    session = r.t.s;
    view = call(Obj, objc_getClass("NSView"), "new", .{});
    defer call(void, view, "release", .{});
    defer clearPointer();
    try expect(r.clip().add(.{ .start = 480, .length = 960, .lane = 1, .pitch = @intCast(ui.roll.low + 4), .velocity = 90 }));
    const body = try r.t.spot(.{ .note = 0 });
    const end = try r.t.spot(.{ .note_end = 0 });
    awake = 0;
    pointAt(body, false);
    try expect(awake != 0 and !resize_cursor and ui.roll.hovered == 0);
    awake = 0;
    pointAt(end, false);
    try expect(awake != 0 and resize_cursor);
    try expect(call(Obj, cursors, "currentCursor", .{}) == call(Obj, cursors, "resizeLeftRightCursor", .{}));
    awake = 0;
    pointAt(end, true);
    pointAt(end, false);
    show();
    try expect(awake == 0);
    // A keyboard shortcut can hide or restore the roll under a still mouse.
    ui.roll.on = false;
    show();
    try expect(!resize_cursor and ui.roll.hovered == null);
    ui.roll.on = true;
    show();
    try expect(resize_cursor and ui.roll.hovered == 0);
    awake = 0;
    exited(app, app, app);
    try expect(awake != 0 and !resize_cursor and pointer == null and ui.roll.hovered == null);
    try expect(call(Obj, cursors, "currentCursor", .{}) == call(Obj, cursors, "arrowCursor", .{}));
    ui.down(session, end[0], end[1], 1);
    try expect(ui.drag == .notes and ui.drag.notes.how == .stretch);
    pointAt(body, false);
    try expect(resize_cursor);
    resigned(app, app, null);
    try expect(ui.drag == .none and pointer == null and !resize_cursor and ui.roll.hovered == null);
}

test "performance lock guards project commands and DAWproject drops before settling a live set" {
    const t = try @import("ui/tests.zig").Test.init();
    defer t.deinit();
    const pool = call(Obj, objc_getClass("NSAutoreleasePool"), "new", .{});
    defer call(void, pool, "drain", .{});
    const app = call(Obj, objc_getClass("NSApplication"), "sharedApplication", .{});
    ui = t.ui;
    session = t.s;
    gpa = std.testing.allocator;
    io = std.testing.io;
    const frame = Rect{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = 1100, .h = 700 } };
    window = call(Obj, call(Obj, objc_getClass("NSWindow"), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ frame, @as(usize, 15), @as(usize, 2), false });
    call(void, window, "setReleasedWhenClosed:", .{false});
    defer call(void, window, "release", .{});
    defer call(void, window, "close", .{});
    try Windows.start(window, ui, session, gpa, &awake);
    defer Windows.stop();
    try session.lyrics.set(gpa, "Cue one\nCue two");
    try session.history.mark(session);
    ui.command(session, .stage);
    ui.command(session, .view_lock);
    ui.draw(session);
    _ = ui.key(session, ' ', .{});
    t.render(5);
    try ui.versions.begin(session, "");
    try std.testing.expect(!try ui.versions.dirty(session));
    try std.testing.expect(ui.stage.on and ui.view_locked and session.engine.playing.load(.acquire));
    try std.testing.expect(!shouldClose(app, app, null));
    const before = ui.session_generation;
    newProject(app, app, null);
    openProject(app, app, null);
    importDAWproject(app, app, null);
    try std.testing.expect(!dropPaths(.{ 0, 0 }, &.{"other.dawproject"}));
    try std.testing.expect(!dropPaths(.{ 0, 0 }, &.{"other.fm1"}));
    try std.testing.expect(!dropPaths(.{ 0, 0 }, &.{"other.FM1T"}));
    try std.testing.expectEqual(before, ui.session_generation);
    try std.testing.expect(ui.stage.on and ui.view_locked and session.engine.playing.load(.acquire));
    try std.testing.expectEqualStrings("Cue one\nCue two", session.lyrics.text.items);

    ui.command(session, .view_lock);
    try std.testing.expect(!projectLocked());
    newProject(app, app, null);
    try std.testing.expectEqual(before + 1, ui.session_generation);
    try std.testing.expect(!ui.stage.on and !session.engine.playing.load(.acquire));
}
