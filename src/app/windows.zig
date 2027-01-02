//! Secondary views of the project. Only the main window advances the session,
//! drains the audio queues and runs background jobs. AppKit calls on this thread.
const std = @import("std");
const builtin = @import("builtin");
const Ui = @import("ui.zig");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Editor = @import("editor.zig");
const Layers = @import("layers.zig");
const Displays = @import("displays.zig");
const cocoa = @import("cocoa.zig");
const Obj = cocoa.Obj;
const Text = cocoa.Text;
const Rect = cocoa.Rect;
const Size = cocoa.Size;
const call = cocoa.call;
const string = cocoa.string;
const class = cocoa.objc_getClass;
const selector = cocoa.sel_registerName;

extern fn objc_allocateClassPair(base: Obj, name: Text, extra: usize) ?Obj;
extern fn objc_registerClassPair(cls: Obj) void;
extern fn class_addMethod(cls: Obj, sel: Obj, imp: *const anyopaque, encoding: Text) bool;

const Console = @import("ui/console.zig");
var console: Console = .{};
const Role = enum { mixer, stage, fm1, consoles, emerald, touch_grid, quick_mix, rack };
/// The sound analyser. It lives as long as its window is open.
var emerald: Ui.EmeraldWindow = .{};
const Pane = struct {
    role: Role,
    native: ?Obj = null,
    view: ?Obj = null,
    ui: ?*Ui = null,
    layers: Layers = .{},
    redraw: bool = true,
    waiting: ?u32 = null,

    fn isTouch(p: *const Pane) bool {
        return p.role == .touch_grid or p.role == .quick_mix;
    }
    fn title(p: *const Pane) Text {
        const locked = p.ui != null and p.ui.?.view_locked;
        return switch (p.role) {
            .emerald => if (locked) "Emerald — Locked" else "Emerald",
            .consoles => if (locked) "Studio Consoles — Locked" else "Studio Consoles",
            .fm1 => if (locked) "FM-1 Studio — Locked" else "FM-1 Studio",
            .rack => if (locked) "Rack — Locked" else "Rack",
            .mixer => if (locked) "Mixer — Locked" else "Mixer",
            .stage => if (locked) "Stage Display — Locked" else "Stage Display",
            .touch_grid => if (locked) "Touch Grid — Locked" else "Touch Grid",
            .quick_mix => if (locked) "Quick Mix — Locked" else "Quick Mix",
        };
    }
    fn create(p: *Pane) void {
        // On first use, put the second touch panel on the next display.
        // A saved frame takes precedence on subsequent opens.
        const external = if (p.role == .stage or p.role == .rack) Displays.next(project) else if (p.isTouch()) blk: {
            const other = pane(if (p.role == .touch_grid) .quick_mix else .touch_grid);
            break :blk if (other.ui != null) Displays.next(other.native.?) else null;
        } else null;
        const area = external orelse Displays.area(project);
        const size = if (external != null)
            Size{ .w = area.size.w, .h = area.size.h - 36 }
        else if (p.role == .consoles) blk: {
            const scale = @min(1.0, (area.size.w - 48) / Console.width, (area.size.h - 65) / Console.height);
            break :blk Size{ .w = Console.width * scale, .h = Console.height * scale };
        } else if (p.role == .fm1) blk: {
            const scale = @min(1.0, (area.size.w - 48) / Ui.FmPanel.width, (area.size.h - 65) / Ui.FmPanel.height);
            break :blk Size{ .w = Ui.FmPanel.width * scale, .h = Ui.FmPanel.height * scale };
        } else if (p.role == .mixer or p.role == .rack)
            Size{ .w = @min(1600, area.size.w - 50), .h = @min(960, area.size.h - 70) }
        else
            Size{ .w = @min(1240, area.size.w - 50), .h = @min(760, area.size.h - 70) };
        const frame = Rect{ .origin = .{ .x = 0, .y = 0 }, .size = size };
        const v = call(Obj, call(Obj, pane_class.?, "alloc", .{}), "initWithFrame:", .{frame});
        const w = call(Obj, call(Obj, class("NSWindow"), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ frame, @as(usize, 15), @as(usize, 2), false });
        p.view = v;
        p.native = w;
        call(void, v, "setWantsLayer:", .{true});
        call(void, w, "setReleasedWhenClosed:", .{false});
        call(void, w, "setContentView:", .{v});
        call(void, w, "setContentMinSize:", .{Size{ .w = 640, .h = 400 }});
        if (p.role == .consoles) call(void, w, "setContentAspectRatio:", .{Size{ .w = Console.width, .h = Console.height }});
        if (p.role == .fm1) call(void, w, "setContentAspectRatio:", .{Size{ .w = Ui.FmPanel.width, .h = Ui.FmPanel.height }});
        call(void, w, "setCollectionBehavior:", .{@as(usize, 1 << 7)});
        Displays.center(w, area);
        if (!builtin.is_test) {
            const key = string(switch (p.role) {
                .rack => "Symbiosis Rack",
                .mixer => "Symbiosis Mixer",
                .stage => "Symbiosis Stage Display",
                .fm1 => "Symbiosis FM-1 Studio",
                .consoles => "Symbiosis Studio Consoles",
                .emerald => "Symbiosis Emerald",
                .touch_grid => "Symbiosis Touch Grid",
                .quick_mix => "Symbiosis Quick Mix",
            });
            _ = call(bool, w, "setFrameUsingName:", .{key});
            _ = call(bool, w, "setFrameAutosaveName:", .{key});
        }
        call(void, w, "setDelegate:", .{v});
    }
    fn prepare(p: *Pane) !void {
        if (p.ui != null) return;
        if (p.role == .emerald) try emerald.open(song);
        const u = try alloc.create(Ui);
        if (p.native == null) p.create();
        u.* = .{};
        u.screen.write(Layers.glass != null);
        p.ui = u;
        p.reset();
        const w = p.native.?;
        call(void, w, "setTitle:", .{string(p.title())});
        _ = call(bool, w, "makeFirstResponder:", .{p.view.?});
        Displays.recoverPane(w, false);
        cocoa.dress(w, owner.look.skin());
        p.draw();
    }
    fn open(p: *Pane) !void {
        try p.prepare();
        if (p.role == .consoles and owner.show_wing) {
            owner.show_wing = false;
            console.resign();
            if (console.profile != .wing) {
                owner.console_input = null;
                console.profile = .wing;
                console.first = 1;
                console.layout = 0;
            }
            console.page = .setup;
            p.redraw = true;
        }
        front(p.native.?);
    }
    fn reset(p: *Pane) void {
        const u = p.ui orelse return;
        u.session_generation = owner.session_generation;
        u.work.known = null;
        u.asked = null;
        u.wants = null;
        p.waiting = null;
        u.drag = .none;
        u.status = "";
        u.count = 0;
        u.mix = .{};
        u.touch = .{};
        u.fm_panel = .{};
        if (p.role == .consoles) {
            console.close(owner);
            console.init(owner);
            if (!builtin.is_test) {
                const defaults = call(Obj, class("NSUserDefaults"), "standardUserDefaults", .{});
                if (call(?Obj, defaults, "stringForKey:", .{string("Symbiosis WING IP")})) |addr| {
                    if (call(?Text, addr, "UTF8String", .{})) |ip| console.address(std.mem.span(ip));
                }
            }
        }
        u.interface = owner.interface;
        if (p.role == .emerald) if (emerald.eye) |e| e.restart();
        if (p.role == .stage) Ui.StageWindow.open(u, song);
        if (p.role == .rack) Ui.RackWindow.reset(u, owner);
        p.redraw = true;
    }
    fn finish(p: *Pane) void {
        const u = p.ui orelse return;
        p.waiting = null;
        u.mix.picker = null;
        if (p.role == .consoles) console.resign();
        if (p.role == .emerald) emerald.up();
        if (p.role == .fm1 and u.session_generation == owner.session_generation) Ui.FmPanel.resign(u, song);
        if (p.role == .rack and u.session_generation == owner.session_generation) Ui.RackWindow.resign(u, song);
        if (p.role == .mixer and u.session_generation == owner.session_generation) Ui.MixerWindow.resign(u, song);
        if (p.isTouch() and u.session_generation == owner.session_generation) Ui.Touch.resign(u, song);
    }
    fn retire(p: *Pane) void {
        const u = p.ui orelse return;
        p.finish();
        p.ui = null;
        if (p.role == .consoles) console.close(owner);
        if (p.role == .emerald) emerald.close(song);
        if (p.role == .rack) u.bundles.deinit();
        u.stage.deinit();
        u.verse.deinit(song.engine.alloc);
        u.screen.deinit();
        alloc.destroy(u);
        call(void, call(Obj, p.view.?, "layer", .{}), "setContents:", .{@as(?Obj, null)});
        p.layers.deinit();
        wake.* = 3;
    }
    fn draw(p: *Pane) void {
        const u = p.ui orelse return;
        if (u.session_generation != owner.session_generation) p.reset();
        const v = p.view.?;
        const size = call(Rect, v, "bounds", .{}).size;
        switch (p.role) {
            .consoles => u.screen.resize(Console.width, Console.height),
            .fm1 => u.screen.resize(Ui.FmPanel.width, Ui.FmPanel.height),
            .mixer, .emerald, .rack => Displays.resize(&u.screen, size, .mixer),
            .stage => Displays.resize(&u.screen, size, .stage),
            .touch_grid, .quick_mix => Displays.resize(&u.screen, size, .touch),
        }
        if (!u.screen.ensure()) return;
        p.redraw = false;
        u.look.follow(&owner.look);
        switch (p.role) {
            .consoles => console.draw(&u.screen, owner, song, u.view_locked),
            .touch_grid => Ui.Touch.draw(u, song, owner, .touch_grid),
            .quick_mix => Ui.Touch.draw(u, song, owner, .quick_mix),
            .emerald => {
                u.look.begin(&u.screen);
                emerald.draw(&u.screen, song, u.view_locked);
            },
            .fm1 => {
                u.fm1_slot = owner.fm1_slot;
                Ui.FmPanel.draw(u, song, false);
            },
            .rack => Ui.RackWindow.draw(u, song),
            .mixer => {
                u.mix.reading = owner.mix.reading;
                u.mix.heard = owner.mix.heard;
                u.interface = owner.interface;
                Ui.MixerWindow.draw(u, song);
            },
            .stage => {
                if (owner.stage.on and u.stage.all == null and (owner.stage.all == null or owner.stage.all.?.items.len == 0)) u.stage.at = owner.stage.at;
                Ui.StageWindow.drawFor(u, song, owner);
            },
        }
        call(void, v, "setNeedsDisplay:", .{true});
    }
};

var panes = blk: {
    const roles = std.enums.values(Role);
    var all: [roles.len]Pane = undefined;
    for (&all, roles) |*p, role| p.* = .{ .role = role };
    break :blk all;
};
fn pane(role: Role) *Pane {
    return &panes[@backingInt(role)];
}
var pane_class: ?Obj = null;
var owner: *Ui = undefined;
var project: Obj = undefined;
var song: *Session = undefined;
var alloc: std.mem.Allocator = undefined;
var wake: *u32 = undefined;

pub fn start(window: Obj, ui: *Ui, session: *Session, a: std.mem.Allocator, awake: *u32) !void {
    project = window;
    owner = ui;
    song = session;
    alloc = a;
    wake = awake;
    if (pane_class != null) return;
    const c = objc_allocateClassPair(class("NSView"), "SymbiosisCompanionView", 0) orelse return error.Window;
    inline for (.{ "acceptsFirstResponder", "isFlipped", "isOpaque", "wantsUpdateLayer" }) |name|
        _ = class_addMethod(c, selector(name), @ptrCast(&yes), "B@:");
    inline for (.{ .{ "acceptsFirstMouse:", &first }, .{ "windowShouldClose:", &canClose } }) |entry|
        _ = class_addMethod(c, selector(entry[0]), @ptrCast(entry[1]), "B@:@");
    inline for (.{
        .{ "windowDidResize:", &resize },        .{ "windowDidChangeBackingProperties:", &resize },
        .{ "windowDidDeminiaturize:", &resize }, .{ "windowDidResignKey:", &lostFocus },
        .{ "windowWillClose:", &closed },        .{ "mouseDown:", &pointer },
        .{ "mouseDragged:", &pointer },          .{ "mouseUp:", &pointer },
        .{ "undo:", &history },                  .{ "redo:", &history },
        .{ "keyUp:", &keyPressed },              .{ "scrollWheel:", &pointer },
        .{ "keyDown:", &keyPressed },            .{ "magnifyWithEvent:", &magnify },
    }) |entry| _ = class_addMethod(c, selector(entry[0]), @ptrCast(entry[1]), "v@:@");
    _ = class_addMethod(c, selector("updateLayer"), @ptrCast(&updateLayer), "v@:");
    objc_registerClassPair(c);
    pane_class = c;
}
pub fn stop() void {
    for (&panes) |*p| {
        if (p.native) |w| {
            p.retire();
            call(void, w, "setDelegate:", .{@as(?Obj, null)});
            call(void, w, "close", .{});
            call(void, w, "release", .{});
            call(void, p.view.?, "release", .{});
        }
        p.* = .{ .role = p.role };
    }
}
pub fn resign() void {
    for (&panes) |*p| p.finish();
}
/// The mixer can keep its selection independent while an external plug-in
/// opens. A native effect lives in the project's Devices panel instead.
/// Resolve the ID only on the owning event loop, after any undo or project
/// change. No module pointer crosses the gap between click and refresh.
fn takeInsert() ?*Module {
    const u = panes[0].ui orelse return null;
    const id = u.asked orelse return null;
    u.asked = null;
    panes[0].waiting = null;
    if (u.session_generation != owner.session_generation) return null;
    const m = song.patch.find(id) orelse return null;
    if (m.state == .plugin and m.state.plugin.core != null) {
        panes[0].waiting = id;
        return m;
    }
    reveal(id);
    return null;
}

/// Remote editors answer later. Never change the main window on a late
/// reply after focus moved, a different click or a new project.
pub fn rejected(id: u32) void {
    const p = &panes[0];
    const u = p.ui orelse return;
    if (p.waiting != id or u.asked != null) return;
    p.waiting = null;
    reveal(id);
}

fn reveal(id: u32) void {
    const u = panes[0].ui orelse return;
    if (u.session_generation != owner.session_generation) return;
    if (owner.view_locked) {
        u.status = "Unlock the main window to show the device.";
        return;
    }
    if (owner.drag != .none or owner.typing != .none or owner.preferences.current != null or owner.stage.on or owner.set_list.on or owner.finder.on or owner.timeline.pending != null or owner.warp_edit != null or Ui.Recall.on(owner)) {
        u.status = "Finish the current edit or close the panel in the main window first.";
        return;
    }
    const track = song.chainOf(id) orelse blk: {
        // Instrument plug-ins may have no custom editor. They sit in the
        // instrument patch, outside the chain of effects.
        const i = song.stripOf(id) orelse song.strips.items.len;
        var room: [Session.longest]u32 = undefined;
        if (i < song.strips.items.len and std.mem.findScalar(u32, song.instrument(i, &room), id) != null) break :blk i;
        // A processor in a parallel branch may only be visible in Rack.
        const m = song.patch.find(id) orelse return;
        if (!m.effect() and m.kind != .plugin) return;
        owner.visit(song, .rack);
        owner.focus = .{ .device = id };
        Ui.rack.reveal(owner, song, id);
        if (!builtin.is_test) front(project);
        return;
    };
    if (owner.view == .controls) owner.visit(song, .grid);
    owner.low = true;
    if (track != Ui.devices.strip(owner, song)) owner.select(song, track);
    owner.show(song, id);
    if (!builtin.is_test) front(project);
}

pub fn reportStatus(status: []const u8) void {
    if (panes[0].ui) |u| {
        u.status = status;
        panes[0].redraw = true;
    }
}

pub fn refresh(changed: bool) void {
    if (pane(.rack).ui) |u| {
        if (u.asked != null and owner.asked == null) {
            if (owner.session_generation == u.session_generation) owner.asked = u.asked;
            u.asked = null;
            wake.* = 3;
        }
    }
    if (panes[0].ui) |u| {
        if (u.wants != null and u.wants.? == .mix_report and owner.wants == null) {
            if (u.session_generation == owner.session_generation) owner.wants = .mix_report;
            u.wants = null;
            wake.* = 3;
        }
        if (u.wants != null and u.wants.? == .look) {
            const what = u.wants.?.look;
            u.wants = null;
            Ui.Dresser.press(owner, song, what, 0, 0);
            wake.* = 3;
        }
    }
    if (takeInsert()) |m| {
        const id = m.id;
        // Opening an editor can run a nested AppKit event loop.
        Editor.open(m, song.engine.alloc) catch {
            if (song.patch.find(id) == m) rejected(id);
        };
    }
    for (&panes) |*p| {
        const u = p.ui orelse continue;
        if (u.session_generation != owner.session_generation) p.reset();
        // The project loop brings the other window forward outside mouse-up.
        // Keep both panels' scroll positions and avoid losing a pending file action.
        if (p.isTouch() and u.wants != null and u.wants.? == .menu and owner.wants == null) {
            owner.wants = u.wants;
            u.wants = null;
            wake.* = 3;
        }
        if (p.role == .consoles) {
            if (call(bool, p.native.?, "isMiniaturized", .{})) {
                console.resign();
                owner.console_input = null;
                continue;
            }
            if (console.tick(owner, song, u.view_locked)) p.redraw = true;
            if (!builtin.is_test and console.remember) {
                console.remember = false;
                const defaults = call(Obj, class("NSUserDefaults"), "standardUserDefaults", .{});
                call(void, defaults, "setObject:forKey:", .{ string(console.ip[0..console.len :0]), string("Symbiosis WING IP") });
            }
        }
        if (call(bool, p.native.?, "isMiniaturized", .{})) continue;
        // It looks at nothing that nobody sees.
        if (p.role == .emerald and (builtin.is_test or seen(p)) and emerald.tick(song)) p.redraw = true;
        if (u.look.stamp != owner.look.stamp) {
            cocoa.dress(p.native.?, owner.look.skin());
            p.redraw = true;
        }
        if (p.role == .mixer) song.out.state.out.analysis.enabled.store(true, .monotonic);
        // The meters fall for a while after the song has stopped.
        const stale = (changed and p.role != .emerald) or p.redraw or (p.role == .mixer and u.mix.heard != owner.mix.heard);
        if (!stale) continue;
        // Nobody sees the mixer: covered, hidden or in another space. It is drawn
        // once when it comes back, and costs a playing song nothing until then.
        // Another program may film the stage even while a window covers it.
        if (!builtin.is_test and p.role != .stage and !seen(p)) {
            p.redraw = true;
            continue;
        }
        p.draw();
    }
}
fn seen(p: *const Pane) bool {
    return call(usize, p.native.?, "occlusionState", .{}) & (1 << 1) != 0;
}
pub fn recover(force: bool) void {
    Displays.recoverPane(project, force);
    for (&panes) |*p| if (p.ui != null) {
        Displays.recoverPane(p.native.?, force);
        p.redraw = true;
        if (force) front(p.native.?);
    };
    if (force) front(project);
}
pub fn keyWindow() ?Obj {
    return call(?Obj, call(Obj, class("NSApplication"), "sharedApplication", .{}), "keyWindow", .{});
}
fn front(window: Obj) void {
    if (call(bool, window, "isMiniaturized", .{})) call(void, window, "deminiaturize:", .{@as(?Obj, null)});
    call(void, window, "makeKeyAndOrderFront:", .{@as(?Obj, null)});
}
pub fn toggleLock(w: Obj) void {
    for (&panes) |*p| if (p.native == w) {
        const u = p.ui orelse return;
        u.view_locked = !u.view_locked;
        if (p.isTouch() or p.role == .rack) p.finish();
        if (p.role == .consoles) console.resign();
        call(void, w, "setTitle:", .{string(p.title())});
        p.redraw = true;
        return;
    };
}
fn byView(v: Obj) ?*Pane {
    for (&panes) |*p| if (p.view == v) return p;
    return null;
}
fn yes(_: Obj, _: Obj) callconv(.c) bool {
    return true;
}
fn first(_: Obj, _: Obj, _: ?Obj) callconv(.c) bool {
    return true;
}
fn canClose(v: Obj, _: Obj, _: Obj) callconv(.c) bool {
    const p = byView(v) orelse return true;
    return if (p.ui) |u| !u.view_locked else true;
}
fn closed(v: Obj, _: Obj, _: Obj) callconv(.c) void {
    if (byView(v)) |p| p.retire();
}
fn lostFocus(v: Obj, _: Obj, _: Obj) callconv(.c) void {
    if (byView(v)) |p| p.finish();
    wake.* = 3;
}
fn resize(v: Obj, _: Obj, _: Obj) callconv(.c) void {
    if (byView(v)) |p| {
        if (p.isTouch() or p.role == .rack) p.finish();
        p.draw();
    }
}
fn updateLayer(v: Obj, _: Obj) callconv(.c) void {
    const p = byView(v) orelse return;
    const u = p.ui orelse return;
    if (!p.layers.publish(v, &u.screen)) p.redraw = true;
}
fn magnify(v: Obj, _: Obj, event: Obj) callconv(.c) void {
    const p = byView(v) orelse return;
    const u = p.ui orelse return;
    if (p.role != .rack or u.session_generation != owner.session_generation or u.view_locked) return;
    const at = cocoa.mapped(call(cocoa.Point, v, "convertPoint:fromView:", .{ call(cocoa.Point, event, "locationInWindow", .{}), @as(?Obj, null) }), call(Rect, v, "bounds", .{}), u.screen.w, u.screen.h);
    u.zoom(song, at[0], at[1], @exp(call(f64, event, "magnification", .{})));
    p.redraw = true;
    wake.* = 3;
}
fn pointer(v: Obj, sel: Obj, event: Obj) callconv(.c) void {
    const p = byView(v) orelse return;
    const u = p.ui orelse return;
    if (p.role == .stage or u.session_generation != owner.session_generation) return;
    const at = cocoa.mapped(call(cocoa.Point, v, "convertPoint:fromView:", .{ call(cocoa.Point, event, "locationInWindow", .{}), @as(?Obj, null) }), call(Rect, v, "bounds", .{}), u.screen.w, u.screen.h);
    const mods = call(usize, event, "modifierFlags", .{});
    u.fine = mods & (1 << 17) != 0;
    u.twin = mods & (1 << 19) != 0;
    if (p.role == .rack) {
        if (sel == selector("mouseDown:")) {
            Ui.RackWindow.down(u, song, at[0], at[1], @intCast(@max(1, call(isize, event, "clickCount", .{}))));
        } else if (sel == selector("mouseDragged:")) {
            Ui.RackWindow.move(u, song, at[0], at[1]);
        } else if (sel == selector("mouseUp:")) {
            Ui.RackWindow.up(u, song, at[0], at[1]);
        } else {
            const k: f64 = if (call(bool, event, "hasPreciseScrollingDeltas", .{})) -1 else -12;
            u.wheel(song, at[0], at[1], @intFromFloat(call(f64, event, "scrollingDeltaX", .{}) * k), @intFromFloat(call(f64, event, "scrollingDeltaY", .{}) * k));
        }
        p.redraw = true;
        wake.* = 3;
        return;
    }
    if (p.isTouch()) {
        if (sel == selector("mouseDown:")) {
            Ui.Touch.down(u, song, owner, at[0], at[1], @intCast(@max(1, call(isize, event, "clickCount", .{}))));
        } else if (sel == selector("mouseDragged:")) {
            Ui.Touch.move(u, song, at[0], at[1]);
        } else if (sel == selector("mouseUp:")) {
            Ui.Touch.up(u, song, owner, at[0], at[1]);
        } else {
            const k: f64 = if (call(bool, event, "hasPreciseScrollingDeltas", .{})) -1 else -12;
            Ui.Touch.wheel(u, song, at[0], at[1], @intFromFloat(call(f64, event, "scrollingDeltaX", .{}) * k), @intFromFloat(call(f64, event, "scrollingDeltaY", .{}) * k));
        }
        p.redraw = true;
        wake.* = 3;
        return;
    }
    if (p.role == .consoles) {
        if (sel == selector("mouseDown:")) {
            if (call(isize, event, "clickCount", .{}) == 1) console.down(owner, song, at[0], at[1], u.view_locked);
            if (console.focus_main) {
                console.focus_main = false;
                if (!builtin.is_test) front(project);
            }
        } else if (sel == selector("mouseDragged:")) {
            console.move(at[0], at[1], u.fine);
        } else if (sel == selector("mouseUp:")) console.up();
        wake.* = 3;
        return;
    }
    if (p.role == .emerald) {
        if (sel == selector("mouseDown:")) {
            emerald.down(song, at[0], at[1], @intCast(@max(1, call(isize, event, "clickCount", .{}))));
        } else if (sel == selector("mouseDragged:")) {
            emerald.move(at[0]);
        } else if (sel == selector("mouseUp:")) {
            emerald.up();
        } else {
            const k: f64 = if (call(bool, event, "hasPreciseScrollingDeltas", .{})) -0.2 else -1;
            emerald.wheel(at[0], @intFromFloat(call(f64, event, "scrollingDeltaY", .{}) * k));
        }
        p.redraw = true;
        wake.* = 3;
        return;
    }
    if (p.role == .fm1) {
        if (sel == selector("mouseDown:")) {
            Ui.FmPanel.down(u, song, owner, at[0], at[1], @intCast(@max(1, call(isize, event, "clickCount", .{}))));
            if (u.fm_panel.show_main) {
                u.fm_panel.show_main = false;
                if (!builtin.is_test) front(project);
            }
        } else if (sel == selector("mouseDragged:")) {
            Ui.FmPanel.move(u, song, at[0], at[1]);
        } else if (sel == selector("mouseUp:")) {
            Ui.FmPanel.up(u, song, at[0], at[1]);
        } else {
            const k: f64 = if (call(bool, event, "hasPreciseScrollingDeltas", .{})) 1 else 12;
            Ui.FmPanel.wheel(u, song, owner, at[0], at[1], @intFromFloat(call(f64, event, "scrollingDeltaY", .{}) * k));
        }
        wake.* = 3;
        return;
    }
    if (sel == selector("mouseDown:")) {
        Ui.MixerWindow.down(u, song, at[0], at[1], @intCast(@max(1, call(isize, event, "clickCount", .{}))));
    } else if (sel == selector("mouseDragged:")) {
        Ui.MixerWindow.move(u, song, at[0], at[1]);
    } else if (sel == selector("mouseUp:")) {
        Ui.MixerWindow.up(u, song, at[0], at[1]);
    } else {
        const k: f64 = if (call(bool, event, "hasPreciseScrollingDeltas", .{})) -1 else -12;
        Ui.MixerWindow.wheel(u, song, at[0], at[1], @intFromFloat(call(f64, event, "scrollingDeltaX", .{}) * k), @intFromFloat(call(f64, event, "scrollingDeltaY", .{}) * k));
    }
    wake.* = 3;
}
fn history(v: Obj, sel: Obj, _: ?Obj) callconv(.c) void {
    const p = byView(v) orelse return;
    const u = p.ui orelse return;
    if (p.role == .consoles or p.role == .stage or keyWindow() != p.native or u.drag != .none or owner.drag != .none or owner.typing != .none or owner.preferences.current != null) return;
    if (p.isTouch() or p.role == .rack) p.finish();
    owner.command(song, if (sel == selector("undo:")) .undo else .redo);
    wake.* = 3;
}
fn keyPressed(v: Obj, sel: Obj, event: Obj) callconv(.c) void {
    const p = byView(v) orelse return;
    if (p.ui == null or p.role == .stage) return;
    if (call(bool, event, "isARepeat", .{}) and (p.role != .rack or call(u16, event, "keyCode", .{}) == 49)) return;
    const pressed = sel != selector("keyUp:");
    if (p.role == .rack and call(u16, event, "keyCode", .{}) != 49) {
        if (!pressed or p.ui.?.session_generation != owner.session_generation) return;
        const flags = call(usize, event, "modifierFlags", .{});
        if (flags & ((1 << 20) | (1 << 19) | (1 << 18)) != 0) return;
        const str = call(?Obj, event, "charactersIgnoringModifiers", .{}) orelse return;
        if (call(usize, str, "length", .{}) == 0) return;
        Ui.RackWindow.key(p.ui.?, song, call(u16, str, "characterAtIndex:", .{@as(usize, 0)}), flags & (1 << 17) != 0);
        p.redraw = true;
        wake.* = 3;
        return;
    }
    if (p.role == .consoles) {
        if (!pressed or p.ui.?.session_generation != owner.session_generation) return;
        if (call(usize, event, "modifierFlags", .{}) & ((1 << 20) | (1 << 19) | (1 << 18)) != 0) return;
        const str = call(?Obj, event, "charactersIgnoringModifiers", .{}) orelse return;
        if (call(usize, str, "length", .{}) == 0) return;
        console.key(call(u16, str, "characterAtIndex:", .{@as(usize, 0)}), p.ui.?.view_locked);
        wake.* = 3;
        return;
    }
    if (p.role == .fm1) {
        if (p.ui.?.session_generation != owner.session_generation) return;
        if (pressed and call(usize, event, "modifierFlags", .{}) & ((1 << 20) | (1 << 19) | (1 << 18)) != 0) return;
        const str = call(?Obj, event, "charactersIgnoringModifiers", .{}) orelse return;
        if (call(usize, str, "length", .{}) == 0) return;
        Ui.FmPanel.key(p.ui.?, song, owner, call(u16, str, "characterAtIndex:", .{@as(usize, 0)}), pressed);
        wake.* = 3;
        return;
    }
    if (!pressed) return;
    if (call(u16, event, "keyCode", .{}) == 53 and p.ui.?.mix.picker != null) {
        p.ui.?.mix.picker = null;
        wake.* = 3;
        return;
    }
    if (call(u16, event, "keyCode", .{}) == 49) {
        // Set List owns launches, count-ins, endings and the stop gesture.
        if (owner.set_list.on) Ui.Show.key(owner, song, ' ', .{}) else owner.playOrStop(song);
        wake.* = 3;
    }
}

const Action = @import("menus.zig").Window;
const slots = [_]Text{ "Symbiosis Layout 1", "Symbiosis Layout 2", "Symbiosis Layout 3" };
const keys = [_]Text{ "Mixer", "Stage", "FM-1", "Consoles", "Emerald", "Touch Grid", "Quick Mix", "Rack" };

/// Store named native frames, including the original display bounds. The
/// dictionaries live in app defaults, never in shared project files.
fn capture() Obj {
    const saved = call(Obj, class("NSMutableDictionary"), "dictionary", .{});
    call(void, saved, "setObject:forKey:", .{ call(Obj, project, "stringWithSavedFrame", .{}), string("Project") });
    for (panes, keys) |p, name| if (p.ui != null) {
        call(void, saved, "setObject:forKey:", .{ call(Obj, p.native.?, "stringWithSavedFrame", .{}), string(name) });
    };
    return saved;
}
fn restoreFrame(w: Obj, frame: Obj) void {
    call(void, w, "setFrameFromString:", .{frame});
    Displays.recoverPane(w, false);
}
fn recall(saved: Obj) !void {
    if (owner.view_locked) return error.LockedLayout;
    for (panes) |p| if (p.ui) |u| {
        if (u.view_locked) return error.LockedLayout;
        if (Displays.fullscreen(p.native.?)) return error.FullScreen;
    };
    if (Displays.fullscreen(project)) return error.FullScreen;
    const base = call(?Obj, saved, "objectForKey:", .{string("Project")}) orelse return error.EmptyLayout;
    if (!call(bool, base, "isKindOfClass:", .{class("NSString")})) return error.EmptyLayout;
    var frames: [panes.len]?Obj = undefined;
    for (&frames, keys) |*item, name| {
        item.* = call(?Obj, saved, "objectForKey:", .{string(name)});
        if (item.*) |frame| if (!call(bool, frame, "isKindOfClass:", .{class("NSString")})) return error.EmptyLayout;
    }
    restoreFrame(project, base);
    for (&panes, frames) |*p, item| {
        if (item) |frame| {
            try p.prepare();
            restoreFrame(p.native.?, frame);
            if (!builtin.is_test) front(p.native.?);
        } else if (p.ui != null) call(void, p.native.?, "close", .{});
    }
    if (!builtin.is_test) front(project);
}
pub fn openFm1(id: u32) !void {
    const p = &panes[2];
    try p.prepare();
    const u = p.ui.?;
    if (u.session_generation != owner.session_generation) p.reset();
    if (!u.view_locked) Ui.FmPanel.bind(u, song, id);
    p.draw();
    front(p.native.?);
    wake.* = 3;
}
pub fn act(action: Action) !void {
    defer wake.* = 3;
    switch (action) {
        .project_window => front(project),
        .touch_grid => try pane(.touch_grid).open(),
        .quick_mix => try pane(.quick_mix).open(),
        .mixer => try panes[0].open(),
        .rack => {
            const p = pane(.rack);
            const target = owner.rack_window.pending;
            owner.rack_window.pending = null;
            // An explicit pop-out also opens on a single display. The same
            // Drum Station stays visible and editable in the project.
            try p.open();
            const u = p.ui orelse return;
            if (u.session_generation != owner.session_generation) p.reset();
            if (target) |id| {
                if (u.view_locked) return error.LockedLayout;
                Ui.RackWindow.focus(u, song, id);
                if (u.drum_rack.kit == id) {
                    u.canyon.xox = owner.canyon.xox;
                    u.canyon.layer = owner.canyon.layer;
                    u.canyon.rack_faces = owner.canyon.rack_faces;
                    u.canyon.page = owner.canyon.page;
                    u.canyon.key_style = owner.canyon.key_style;
                    u.canyon.key_color = owner.canyon.key_color;
                    u.canyon.follow = owner.canyon.follow;
                    u.canyon.field = owner.canyon.field;
                    if (owner.low and owner.tab == .canyon and !owner.canyon.modules and !owner.canyon.pads) {
                        u.drum_rack.mode = .steps;
                        u.canyon.first_row = owner.canyon.first_row;
                    }
                }
                p.draw();
            }
        },
        .stage => try panes[1].open(),
        .consoles => try panes[3].open(),
        .emerald => try panes[4].open(),
        .fm1 => try openFm1(if (Ui.FmPanel.first(song)) |m| m.id else 0),
        .move => {
            const w = keyWindow() orelse project;
            if (Displays.fullscreen(w)) return error.FullScreen;
            const to = Displays.next(w) orelse return error.OneScreen;
            for (panes) |p| if (p.native == w and p.ui != null) {
                if (p.ui.?.view_locked) return error.LockedLayout;
                return Displays.fit(w, to);
            };
            if (w == project) {
                if (owner.view_locked) return error.LockedLayout;
                Displays.fit(w, to);
            } else @import("editor.zig").move(w, to);
        },
        .recover_all => {
            recover(true);
            @import("editor.zig").recover(song);
        },
        .save1, .save2, .save3 => {
            if (Displays.fullscreen(project)) return error.FullScreen;
            for (panes) |p| if (p.ui != null and Displays.fullscreen(p.native.?)) return error.FullScreen;
            const slot = slots[@backingInt(action) - @backingInt(Action.save1)];
            const defaults = call(Obj, class("NSUserDefaults"), "standardUserDefaults", .{});
            call(void, defaults, "setObject:forKey:", .{ capture(), string(slot) });
            owner.status = "Window layout saved on this Mac.";
        },
        .recall1, .recall2, .recall3 => {
            const slot = slots[@backingInt(action) - @backingInt(Action.recall1)];
            const defaults = call(Obj, class("NSUserDefaults"), "standardUserDefaults", .{});
            const saved = call(?Obj, defaults, "dictionaryForKey:", .{string(slot)}) orelse return error.EmptyLayout;
            try recall(saved);
        },
    }
}

test "mixer inserts resolve native channels, master and plug-in instruments without stale selection" {
    const fake = @import("../rack/plugin/fake.zig");
    try fake.reset();
    const t = try @import("ui/tests.zig").Test.init();
    defer t.deinit();
    const u = try std.testing.allocator.create(Ui);
    defer std.testing.allocator.destroy(u);
    u.* = .{};
    owner = t.ui;
    song = t.s;
    panes[0].ui = u;
    defer panes[0].ui = null;
    panes[0].reset();
    const i = try song.addTrack(.audio);
    try std.testing.expectError(error.NoWindow, Editor.open(song.out, std.testing.allocator));
    const fx = try song.load(i, .{ .kind = .eq3 }, null);
    const main = try song.load(song.strips.items.len, .{ .kind = .compressor }, null);
    owner.select(song, 0);
    owner.low = false;
    owner.view_locked = true;
    Ui.Mix.press(u, song, .{ .insert = fx.id }, 0, 0, false);
    try std.testing.expect(takeInsert() == null and !owner.low and u.status.len != 0);
    try std.testing.expectEqual(0, song.open.strip);
    owner.view_locked = false;
    Ui.Mix.press(u, song, .{ .insert = fx.id }, 0, 0, false);
    try std.testing.expect(takeInsert() == null and u.asked == null);
    try std.testing.expect(owner.low and owner.tab == .devices and owner.focus.device == fx.id);
    try std.testing.expectEqual(i, song.open.strip);
    Ui.Mix.press(u, song, .{ .insert = main.id }, 0, 0, false);
    try std.testing.expect(takeInsert() == null and owner.master and owner.focus.device == main.id);
    for (fake.formats) |format| {
        const instrument = try song.load(0, .{ .plugin = &fake.entry(format, .instrument) }, null);
        const effect = try song.load(i, .{ .plugin = &fake.entry(format, .effect) }, null);
        for ([_]*Module{ effect, instrument }) |m| {
            Ui.Mix.press(u, song, .{ .insert = m.id }, 0, 0, false);
            try std.testing.expect(takeInsert() == m and u.asked == null);
            try std.testing.expect(owner.master and owner.focus.device == main.id);
        }
        // A plug-in without its own window can still show the native panel.
        rejected(effect.id);
        try std.testing.expect(owner.master);
        rejected(instrument.id);
        try std.testing.expect(!owner.master and song.open.strip == 0 and owner.focus.device == instrument.id);
        reveal(main.id);
    }
    u.asked = fx.id;
    try song.removeModule(fx.id);
    try std.testing.expect(takeInsert() == null and owner.master);
    u.asked = main.id;
    owner.reset(song);
    try std.testing.expect(takeInsert() == null and !owner.master and u.asked == null);
}

/// Exercise AppKit's conversion from logical points to per-window events.
fn mouseEvent(p: *const Pane, button: @import("ui/style.zig").Area, kind: usize) Obj {
    const u = p.ui.?;
    const v = p.view.?;
    const size = call(Rect, v, "bounds", .{}).size;
    const point = cocoa.Point{
        .x = @as(f64, @floatFromInt(button.x + @divTrunc(button.w, 2))) * size.w / @as(f64, @floatFromInt(u.screen.w)),
        .y = @as(f64, @floatFromInt(button.y + @divTrunc(button.h, 2))) * size.h / @as(f64, @floatFromInt(u.screen.h)),
    };
    const at = call(cocoa.Point, v, "convertPoint:toView:", .{ point, @as(?Obj, null) });
    const native = struct {
        extern fn objc_msgSend() void;
    };
    const make: *const fn (Obj, Obj, usize, cocoa.Point, usize, f64, isize, ?Obj, isize, isize, f32) callconv(.c) Obj = @ptrCast(&native.objc_msgSend);
    return make(class("NSEvent"), selector("mouseEventWithType:location:modifierFlags:timestamp:windowNumber:context:eventNumber:clickCount:pressure:"), kind, at, 0, 0, call(isize, p.native.?, "windowNumber", .{}), null, 0, 1, 1);
}

fn checkTouchSwitch(p: *Pane, to: Action) !void {
    const u = p.ui.?;
    const v = p.view.?;
    const target: Ui.Touch.View = if (to == .touch_grid) .touch_grid else .quick_mix;
    const button = for (u.hits[0..u.count]) |hit| {
        if (hit.action == .touch_window and hit.action.touch_window == target) break hit.at;
    } else return error.TouchSwitchMissing;
    const down = mouseEvent(p, button, 1);
    const up = mouseEvent(p, button, 2);
    try std.testing.expect(call(bool, v, "acceptsFirstMouse:", .{down}));
    // A tap that loses focus before release must never bring another
    // window forward. A fresh tap works without a prior activation click.
    call(void, v, "mouseDown:", .{down});
    call(void, v, "windowDidResignKey:", .{v});
    call(void, v, "mouseUp:", .{up});
    try std.testing.expect(u.wants == null and owner.wants == null);
    call(void, v, "mouseDown:", .{down});
    call(void, v, "mouseUp:", .{up});
    try std.testing.expect(u.wants != null and u.wants.? == .menu);
    owner.wants = .skins;
    refresh(false);
    try std.testing.expect(owner.wants.? == .skins and u.wants != null);
    owner.wants = null;
    refresh(false);
    try std.testing.expect(u.wants == null and owner.wants != null and owner.wants.? == .menu);
    try std.testing.expectEqual(to, owner.wants.?.menu.window.?);
    owner.wants = null;
}

test "display layout recall restores separate windows, respects locks and retires their buffers" {
    const t = try @import("ui/tests.zig").Test.init();
    defer t.deinit();
    const pool = call(Obj, class("NSAutoreleasePool"), "new", .{});
    defer call(void, pool, "drain", .{});
    _ = call(Obj, class("NSApplication"), "sharedApplication", .{});
    const frame = Rect{ .origin = .{ .x = 30, .y = 40 }, .size = .{ .w = 1100, .h = 700 } };
    const main = call(Obj, call(Obj, class("NSWindow"), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ frame, @as(usize, 15), @as(usize, 2), false });
    call(void, main, "setReleasedWhenClosed:", .{false});
    defer call(void, main, "release", .{});
    defer call(void, main, "close", .{});
    var frames: u32 = 0;
    try start(main, t.ui, t.s, std.testing.allocator, &frames);
    defer stop();
    const single = capture();
    const mixer = &panes[0];
    const stage = &panes[1];
    try mixer.prepare();
    try stage.prepare();
    const fm1 = &panes[2];
    try fm1.prepare();
    try panes[3].prepare();
    try panes[4].prepare();
    const grid = pane(.touch_grid);
    const quick = pane(.quick_mix);
    try grid.prepare();
    try quick.prepare();
    const rack = pane(.rack);
    try rack.prepare();
    const ru = rack.ui.?;
    try std.testing.expect(ru != t.ui and ru.view == .rack and ru.count > 0);
    try std.testing.expect(ru.screen.pixels.ptr != t.ui.screen.pixels.ptr);
    const original = t.ui.rack_zoom;
    const zoom = for (ru.hits[0..ru.count]) |hit| {
        if (hit.action == .rack_zoom and hit.action.rack_zoom == 25) break hit.at;
    } else return error.NoRackZoom;
    call(void, rack.view.?, "mouseDown:", .{mouseEvent(rack, zoom, 1)});
    call(void, rack.view.?, "mouseUp:", .{mouseEvent(rack, zoom, 2)});
    try std.testing.expect(ru.rack_zoom == original + 25 and t.ui.rack_zoom == original);
    try std.testing.expect(grid.native != quick.native and grid.ui != quick.ui);
    try std.testing.expect(grid.ui.?.screen.pixels.ptr != quick.ui.?.screen.pixels.ptr);
    try std.testing.expect(emerald.eye != null and emerald.count > 0);
    try std.testing.expect(console.count > 0 and console.wing.status(0) == .disconnected);
    try std.testing.expectEqual(Console.width, panes[3].ui.?.screen.w);
    try std.testing.expect(fm1.ui.?.count == 1);
    try std.testing.expectEqual(Ui.FmPanel.width, fm1.ui.?.screen.w);
    try std.testing.expect(mixer.ui.?.count > 0 and stage.ui.?.count == 0);
    try std.testing.expect(t.ui.screen.pixels.ptr != mixer.ui.?.screen.pixels.ptr and mixer.ui.?.screen.pixels.ptr != stage.ui.?.screen.pixels.ptr);
    for (&panes) |*p| {
        try std.testing.expect(p.layers.publish(p.view.?, &p.ui.?.screen));
        try std.testing.expect(!call(bool, p.native.?, "isVisible", .{}));
    }
    call(void, grid.native.?, "setContentSize:", .{Size{ .w = 640, .h = 400 }});
    call(void, quick.native.?, "setContentSize:", .{Size{ .w = 780, .h = 540 }});
    refresh(true);
    try std.testing.expectEqual(640, grid.ui.?.screen.w);
    try std.testing.expectEqual(400, grid.ui.?.screen.h);
    try std.testing.expectEqual(780, quick.ui.?.screen.w);
    try checkTouchSwitch(grid, .quick_mix);
    try checkTouchSwitch(quick, .touch_grid);
    toggleLock(quick.native.?);
    try std.testing.expect(!canClose(quick.view.?, quick.view.?, quick.native.?));
    try std.testing.expectError(error.LockedLayout, recall(single));
    toggleLock(quick.native.?);
    // Exercise AppKit's event path with a smaller window than the minimum
    // logical canvas. The same event on Stage must never edit the mix.
    call(void, mixer.native.?, "setContentSize:", .{Size{ .w = 690, .h = 420 }});
    refresh(true);
    const u = mixer.ui.?;
    const button = for (u.hits[0..u.count]) |h| {
        if (h.action == .mix and h.action.mix == .mono) break h.at;
    } else return error.NoMonitor;
    const v = mixer.view.?;
    const event = mouseEvent(mixer, button, 1);
    const mono = &t.s.engine.room.mono;
    const start_mono = mono.load(.monotonic);
    call(void, stage.view.?, "mouseDown:", .{event});
    try std.testing.expectEqual(start_mono, mono.load(.monotonic));
    call(void, v, "mouseDown:", .{event});
    try std.testing.expectEqual(!start_mono, mono.load(.monotonic));
    const saved = capture();
    const before = call(Rect, mixer.native.?, "frame", .{});
    toggleLock(stage.native.?);
    try std.testing.expect(!canClose(stage.view.?, stage.view.?, stage.native.?));
    try std.testing.expectError(error.LockedLayout, recall(single));
    try std.testing.expect(mixer.ui != null and stage.ui != null);
    toggleLock(stage.native.?);
    t.ui.view_locked = true;
    try std.testing.expectError(error.LockedLayout, recall(single));
    t.ui.view_locked = false;
    try recall(single);
    for (&panes) |*p| {
        try std.testing.expect(p.ui == null);
        for (p.layers.sheets) |sheet| try std.testing.expect(sheet == null);
    }
    try std.testing.expect(emerald.eye == null);
    call(void, mixer.native.?, "setContentSize:", .{Size{ .w = 800, .h = 500 }});
    call(void, grid.native.?, "setContentSize:", .{Size{ .w = 760, .h = 520 }});
    try recall(saved);
    try std.testing.expect(stage.ui != null and mixer.ui != null and fm1.ui != null and panes[3].ui != null);
    try std.testing.expect(grid.ui != null and quick.ui != null);
    try std.testing.expectApproxEqAbs(@as(f64, 640), call(Rect, grid.view.?, "bounds", .{}).size.w, 1);
    try std.testing.expectApproxEqAbs(@as(f64, 780), call(Rect, quick.view.?, "bounds", .{}).size.w, 1);
    const after = call(Rect, mixer.native.?, "frame", .{});
    try std.testing.expectApproxEqAbs(before.size.w, after.size.w, 1);
    t.ui.reset(t.s);
    refresh(true);
    for (panes) |p| try std.testing.expectEqual(t.ui.session_generation, p.ui.?.session_generation);
}

test "Mixer Space launches and stops the prepared Set List entry like the main view" {
    const t = try @import("ui/tests.zig").Test.init();
    defer t.deinit();
    const pool = call(Obj, class("NSAutoreleasePool"), "new", .{});
    defer call(void, pool, "drain", .{});
    _ = call(Obj, class("NSApplication"), "sharedApplication", .{});
    var frames: u32 = 0;
    const frame = Rect{ .origin = .{ .x = 30, .y = 40 }, .size = .{ .w = 1100, .h = 700 } };
    const main = call(Obj, call(Obj, class("NSWindow"), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ frame, @as(usize, 15), @as(usize, 2), false });
    call(void, main, "setReleasedWhenClosed:", .{false});
    defer call(void, main, "release", .{});
    defer call(void, main, "close", .{});
    try start(main, t.ui, t.s, std.testing.allocator, &frames);
    defer stop();
    try panes[0].prepare();
    const fake = struct {
        fn isARepeat(_: Obj, _: Obj) callconv(.c) bool {
            return false;
        }
        fn keyCode(_: Obj, _: Obj) callconv(.c) u16 {
            return 49;
        }
    };
    const c = objc_allocateClassPair(class("NSObject"), "SymbiosisTestSpaceEvent", 0) orelse return error.NoClass;
    _ = class_addMethod(c, selector("isARepeat"), @ptrCast(&fake.isARepeat), "B@:");
    _ = class_addMethod(c, selector("keyCode"), @ptrCast(&fake.keyCode), "S@:");
    objc_registerClassPair(c);
    const event = call(Obj, c, "new", .{});
    defer call(void, event, "release", .{});
    const s = t.s;
    _ = try s.time.set.add(0, .from("Verse"));
    _ = try s.time.set.add(7680, .from("Chorus"));
    t.ui.command(s, .set_list);
    Ui.Show.control(t.ui, s, .next);
    const selected = t.ui.set_list.selected;
    try std.testing.expectEqual(selected, s.time.set.all()[1].id);

    // An external clock blocks launches from either window. The audience
    // display never sends transport commands, even when it has focus.
    try panes[1].prepare();
    call(void, panes[1].view.?, "keyDown:", .{event});
    try std.testing.expect(!s.engine.playing.load(.acquire));
    s.engine.follow.store(true, .release);
    call(void, panes[0].view.?, "keyDown:", .{event});
    try std.testing.expect(!s.engine.playing.load(.acquire));
    try std.testing.expectEqual(0, s.engine.queued_section.load(.acquire));
    s.engine.follow.store(false, .release);
    call(void, panes[0].view.?, "keyDown:", .{event});
    t.render(2);
    try std.testing.expect(s.engine.playing.load(.acquire));
    try std.testing.expectEqual(selected, s.engine.on_stage.load(.acquire));
    const from_mixer = Session.Timeline.place(s);
    try std.testing.expect(from_mixer >= 7680);
    call(void, panes[0].view.?, "keyDown:", .{event});
    t.render(1);
    try std.testing.expect(!s.engine.playing.load(.acquire));

    _ = t.ui.key(s, ' ', .{});
    t.render(2);
    try std.testing.expectEqual(selected, s.engine.on_stage.load(.acquire));
    try std.testing.expectEqual(from_mixer, Session.Timeline.place(s));
}
