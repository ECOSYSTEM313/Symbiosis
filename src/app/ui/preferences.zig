//! Preferences are local to this Mac. The same controls drive the device
//! panels here and in the workspace, including their recording safeguards.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Interface = @import("../interface.zig");
const Hardware = @import("../hardware.zig");
const Module = @import("../../rack/module.zig");
const Locations = @import("../locations.zig");
const style = @import("style.zig");
const Preferences = @This();
const Sh4d = @import("sh4d.zig");

pub const Kind = Locations.Kind;
pub const Page = enum {
    audio,
    midi,
    sh4d,
    xd,
    pro800,
    synth,
    dj,
    plugins,
    drums,
    look,

    pub fn kind(page: Page) ?Kind {
        return switch (page) {
            .dj => .dj,
            .plugins => .plugins,
            .drums => .drums,
            else => null,
        };
    }
};
pub const Press = union(enum) {
    latency,
    parallel_bounce,
    mode: bool,
    direct: u32,
    budget: u32,
    open,
    consoles,
    close,
    page: Page,
    sh4d: Sh4d.Press,
    xd: @import("minilogue.zig").Press,
    pro800: @import("pro800.zig").Press,
    synth: @import("synth_editor.zig").Press,
    add,
    rescan,
    reveal: usize,
    remove: usize,
    previous,
    next,
    device: struct { side: Interface.Side, id: u32 },
};
pub const FolderRequest = union(enum) { add: Kind, reveal: struct { kind: Kind, index: usize } };

latency: bool = false,
latency_top: i32 = 0,
locations: Locations = .{},
current: ?Page = null,
last: Page = .audio,
xd_channel: u4 = 1, // The studio xd transmits on channel 2.
xd_slot: u4 = 1,
pro: @import("pro800.zig") = .{},
synth: @import("synth_editor.zig") = .{},
sh_channels: @import("../sh4d.zig").Channels = @import("../sh4d.zig").defaults,
top: i32 = 0,
scroll_remainder: i32 = 0,
checks: @import("preferences_folders.zig") = .{},
notice: [256]u8 = undefined,

pub fn paths(p: *const Preferences, k: Kind) []const []const u8 {
    return p.locations.paths(k);
}
pub fn add(p: *Preferences, io: std.Io, a: std.mem.Allocator, k: Kind, chosen: []const []const u8) !void {
    try p.locations.add(io, a, k, chosen);
}
/// The path is owned by the window. Even a failed read must not let a
/// subsequent edit replace a newer or unreadable preferences file.
pub fn setup(ui: *Ui, s: *Session, file: []const u8) void {
    const p = &ui.preferences;
    const io = ui.io orelse return;
    p.locations.load(io, s.engine.alloc, file) catch return problem(ui, error.ProtectedSettings);
    sync(ui, s, .plugins, false) catch |err| problem(ui, err);
    sync(ui, s, .drums, false) catch |err| problem(ui, err);
    // DJ.init queues the first walk when that view is actually opened.
}
fn sync(ui: *Ui, s: *Session, k: Kind, rescan: bool) !void {
    switch (k) {
        .dj => Ui.DJ.rescan(ui, s),
        .drums => try Ui.Browser.syncDrums(ui, s),
        .plugins => {
            const roots = ui.preferences.paths(.plugins);
            try Module.Plugin.approveFolders(roots);
            if (ui.browser.picked) |pick| if (pick == .item and pick.item == .plugin) {
                ui.browser.picked = null;
            };
            try ui.browser.plugins.setFolders(s.engine.alloc, roots, rescan);
        },
    }
}
fn problem(ui: *Ui, err: anyerror) void {
    ui.status = switch (err) {
        error.ProtectedSettings => "Could not read folders.json. The original file is protected. Check it and reopen Symbiosis.",
        error.ChooseParent => "Select the folder containing your VST3 or CLAP bundles. macOS registers Audio Units.",
        error.AlreadyAdded => "Those folders are already on this list.",
        error.InvalidFolder => "Choose a specific folder with a path shorter than 1024 bytes.",
        error.UnavailableFolder => "Choose readable folders. Check the drive connection and permissions.",
        error.TooManyFolders => "Each list can hold up to 64 folders.",
        else => style.print(&ui.preferences.notice, "Folder setup failed ({s}). Check permissions and try again.", .{@errorName(err)}),
    };
}
pub fn tick(ui: *Ui) bool {
    const p = &ui.preferences;
    return p.checks.tick(&p.locations) catch {
        ui.status = "Could not check folder availability. Try refreshing the list.";
        return true;
    };
}
fn check(ui: *Ui, kind: ?Kind) void {
    // The window handles Finder requests on the next frame. A saved index
    // might point at a different folder by then.
    if (ui.wants) |what| if (what == .folders) {
        ui.wants = null;
    };
    ui.preferences.checks.request(kind);
}
pub fn reset(ui: *Ui) void {
    check(ui, null);
    ui.preferences.pro.waiting = null;
    ui.preferences.synth.cancel();
    ui.preferences.current = null;
}
pub fn deinit(p: *Preferences, a: std.mem.Allocator) void {
    p.pro.library.names.deinit(a);
    p.synth.library.names.deinit(a);
    p.synth.analog.library.names.deinit(a);
    p.checks.deinit();
    p.locations.deinit(a);
}
fn changed(ui: *Ui, s: *Session, k: Kind, message: []const u8) void {
    // Clear old hits before any file nodes or catalogue entries are replaced.
    ui.count = 0;
    defer ui.draw(s);
    check(ui, k);
    ui.status = message;
    sync(ui, s, k, true) catch |err| problem(ui, err);
}
pub fn choose(ui: *Ui, s: *Session, k: Kind, chosen: []const []const u8) void {
    const p = &ui.preferences;
    if (chosen.len == 0 or p.current == null or p.current.?.kind() != k) return;
    const io = ui.io orelse return;
    p.add(io, s.engine.alloc, k, chosen) catch |err| return problem(ui, err);
    p.top = @max(0, @as(i32, @intCast(p.paths(k).len)) - rows(ui));
    changed(ui, s, k, "Saved the folder list on this Mac.");
}
fn stopTest(ui: *Ui) void {
    const x = ui.interface orelse return;
    if (x.cv.tuning != null or x.cv.probe != null) Interface.Cv.off(x);
}
pub fn show(ui: *Ui, s: *Session, page: Page) void {
    if (ui.navigationBlocked()) return;
    const p = &ui.preferences;
    p.latency = false;
    if (page != .midi) Ui.Discovery.stop(ui);
    if (p.current != page) stopTest(ui);
    ui.finish(s, true);
    ui.empty(s);
    // RELINK and REMOVE wait for the next gesture in the library, not for one after this.
    Ui.DJ.leave(ui);
    // Replace the previous page's hit targets before the next pointer event.
    defer ui.draw(s);
    ui.status = "";
    if (page != .pro800) p.pro.waiting = null;
    if (page != .synth) p.synth.cancel();
    p.current = page;
    p.last = page;
    p.scroll_remainder = 0;
    p.top = 0;
    check(ui, page.kind());
    if (page == .look) Ui.Dresser.enter(ui, s);
    if (page.kind() != null and p.locations.protected) problem(ui, error.ProtectedSettings);
}
pub fn close(ui: *Ui, s: *Session) void {
    Ui.Discovery.stop(ui);
    stopTest(ui);
    ui.finish(s, true);
    ui.empty(s);
    Ui.Dresser.settle(ui);
    reset(ui);
    ui.status = "";
    ui.draw(s);
}
pub fn selectDevice(ui: *Ui, s: *Session, side: Interface.Side, id: u32) void {
    const x = ui.interface orelse return;
    var list: [Hardware.most]*const Interface.Device = undefined;
    var here: i32 = 0;
    var to: ?i32 = if (id == 0) 0 else null;
    for (x.of(side, &list), 1..) |d, n| {
        if (d.uid.is(&x.wish.uid[@backingInt(side)])) here = @intCast(n);
        if (d.id == id) to = @intCast(n);
    }
    const delta = (to orelse return) - here;
    if (delta != 0 or x.misses(side) or (side == .in and x.group != null)) Ui.Wires.press(ui, s, .{ .device = .{ .side = side, .by = delta } }, false);
}
pub fn press(ui: *Ui, s: *Session, action: Press, twice: bool) void {
    const p = &ui.preferences;
    switch (action) {
        .parallel_bounce => {
            if (p.current == .audio and p.latency and !twice) {
                s.engine.parallel_bounce = !s.engine.parallel_bounce;
                ui.draw(s);
            }
            return;
        },
        .latency, .mode, .direct, .budget => {
            if (p.current != .audio or twice) return;
            defer ui.draw(s);
            var policy = s.engine.policy;
            switch (action) {
                .latency => {
                    p.latency = !p.latency;
                    p.latency_top = 0;
                    return;
                },
                .mode => |live| policy.live = live,
                .direct => |id| policy.direct = if (policy.direct == id) 0 else id,
                .budget => |ms| policy.budget_ms = ms,
                else => unreachable,
            }
            s.engine.monitor(&s.patch, policy) catch return;
            return;
        },
        .open => return show(ui, s, p.last),
        .consoles => {
            if (p.current == .audio and !twice and ui.wants == null) {
                close(ui, s);
                ui.wants = .{ .menu = &@import("../menus.zig").consoles_window };
            }
            return;
        },
        .page => |page| return show(ui, s, page),
        .synth => |what| return if (!twice) @import("synth_editor.zig").press(ui, s, what),
        .pro800 => |what| return if (!twice) @import("pro800.zig").press(ui, s, what),
        .xd => |what| return if (!twice) @import("minilogue.zig").press(ui, s, what),
        .sh4d => |what| return if (!twice) Sh4d.press(ui, s, what),
        .close => return close(ui, s),
        else => {},
    }
    const page = p.current orelse return;
    if (action == .device) {
        if (page == .audio and !twice) selectDevice(ui, s, action.device.side, action.device.id);
        return;
    }
    if (action == .rescan and page == .midi) {
        if (ui.midi) |m| m.stale.store(true, .release);
        return;
    }
    const k = page.kind() orelse return;
    switch (action) {
        .add => if (!twice) {
            ui.wants = .{ .folders = .{ .add = k } };
        },
        .reveal => |n| {
            if (n < p.paths(k).len and p.checks.rows[n] == .connected)
                ui.wants = .{ .folders = .{ .reveal = .{ .kind = k, .index = n } } };
        },
        .remove => |n| {
            if (twice) return;
            p.locations.remove(ui.io orelse return, s.engine.alloc, k, n) catch |err| return problem(ui, err);
            changed(ui, s, k, "Removed the folder from this list. Files on disk are unchanged.");
        },
        .rescan => if (!twice) {
            changed(ui, s, k, switch (k) {
                .dj => "Checking music folders for new tracks.",
                .plugins => "Refreshing plug-in locations.",
                .drums => "Refreshed the drum sample browser.",
            });
            if (k == .dj) Ui.DJ.retry(ui);
        },
        .previous, .next => {
            p.scroll_remainder = 0;
            p.scrollFolders(ui, k, if (action == .previous) -rows(ui) else rows(ui));
        },
        else => {},
    }
}
fn scrollFolders(p: *Preferences, ui: *const Ui, k: Kind, by: i32) void {
    const count: i32 = @intCast(p.paths(k).len);
    p.top = std.math.clamp(p.top + by, 0, @max(0, count - rows(ui)));
}
pub fn wheel(ui: *Ui, x: i32, y: i32, dx: i32, dy: i32) void {
    const p = &ui.preferences;
    const page = p.current orelse return;
    if (page == .audio and p.latency) {
        p.latency_top = @max(0, p.latency_top + dy);
        return;
    }
    if (page == .audio and y < detail(ui).y + detail(ui).h) return Ui.Wires.wheel(ui, dx, dy);
    if (page == .sh4d or page == .xd or page == .pro800 or page == .synth) return;
    if (page == .look) return Ui.Dresser.wheel(ui, x, dy);
    if (page == .midi) {
        if (ui.discovery.open) return Ui.Discovery.scroll(ui, dy);
        if (ui.maker.open) return Ui.Maker.scroll(ui, x, dy);
        if (ui.nearby.open) return Ui.Nearby.scroll(ui, dy);
        ui.ports.under += dy;
        return;
    }
    // The native wheel supplies pixels, while these lists move in whole rows.
    const height: i32 = if (page == .audio) 27 else line;
    p.scroll_remainder += dy;
    const delta = @divTrunc(p.scroll_remainder, height);
    p.scroll_remainder = @rem(p.scroll_remainder, height);
    if (page.kind()) |k| p.scrollFolders(ui, k, delta) else p.top = @max(0, p.top + delta);
}

const list_y = 180;
const line = 50;
fn rows(ui: *const Ui) i32 {
    return @max(1, @divTrunc(ui.screen.h - list_y - 92, line));
}
pub fn detail(ui: *const Ui) style.Area {
    return .{ .x = 0, .y = 110, .w = ui.screen.w, .h = if (ui.preferences.current == .audio) 252 else ui.screen.h - 176 };
}
fn button(ui: *Ui, x: i32, y: i32, width: i32, text: []const u8, color: u32, on: bool, a: Press) void {
    ui.button(x, y, width, text, color, on, .{ .preferences = a });
}
pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const w = g.w;
    const page = ui.preferences.current.?;
    g.rect(0, 0, w, g.h, style.back);
    g.rect(0, 0, w, 48, style.panel);
    g.text(.body, 20, 16, style.bright, "PREFERENCES");
    g.text(.small, 124, 18, style.dim, "THIS MAC");
    _ = ui.cvOff(w - 192, 15);
    button(ui, w - 94, 11, 74, "DONE", style.teal, true, .close);
    var at: i32 = 20;
    for (std.enums.values(Page), [_][]const u8{ "AUDIO", "MIDI", "SH-4d", "MINILOGUE XD", "PRO-800", "SYNTHS", "DJ MUSIC", "PLUG-INS", "Drum Station", "LOOK" }, [_]i32{ 58, 54, 60, 100, 68, 62, 71, 72, 96, 52 }) |target, label, width| {
        const active = target == page;
        button(ui, at, 60, width, label, if (active) style.teal else style.dim, active, .{ .page = target });
        at += width + 6;
        if (target == .pro800) at += 6;
    }
    g.rect(0, 99, w, 1, style.edge);
    switch (page) {
        .audio => {
            button(ui, w - 202, 60, 182, "STUDIO CONSOLES", style.teal, false, .consoles);
            button(ui, w - 320, 11, 110, "LATENCY", style.audio, ui.preferences.latency, .latency);
            if (ui.preferences.latency) latencyView(ui, s) else {
                g.text(.small, 20, 116, style.audio, "AUDIO DEVICE AND ROUTING");
                Ui.Wires.draw(ui, s);
                devices(ui);
            }
        },
        .midi => {
            g.text(.small, 20, 116, style.audio, "MIDI PORTS AND CLOCK");
            if (ui.midi != null) button(ui, w - 144, 60, 124, "RESCAN MIDI", style.audio, false, .rescan);
            Ui.Ports.takeover(ui);
            if (ui.maker.open) Ui.Maker.draw(ui) else Ui.Ports.draw(ui, s);
        },
        .sh4d => Sh4d.draw(ui, s),
        .pro800 => @import("pro800.zig").draw(ui, s),
        .synth => @import("synth_editor.zig").draw(ui, s),
        .xd => @import("minilogue.zig").draw(ui, s),
        .look => Ui.Dresser.draw(ui, s),
        else => folders(ui, page.kind().?),
    }
    g.rect(0, g.h - 40, w, 40, style.panel);
    const hint = switch (page) {
        .audio => if (ui.preferences.latency) "Select one master feed. LIVE removes its final wait for all audio including clips. Budget warns only. Offline bounces use Studio." else if (ui.wires.cv_panel) Ui.Wires.hint(ui) else "Choose devices below. OUT routes tracks to output pairs. IN sets recording channels. CV opens voltage setup.",
        .midi => if (ui.discovery.open) Ui.Discovery.hint else if (ui.maker.open) Ui.Maker.hint(ui) else if (ui.nearby.open) Ui.Nearby.hint else "NOTES plays instruments. SYNC follows clock or time code, CLOCK and MTC send them. MAP enables control messages. Drag LATER BY to adjust timing.",
        .dj => "Removing a folder stops future scans. Songs, cue points and crates stay in the DJ library.",
        .plugins => "Only add folders you trust. Removing a location leaves its files on disk. Running plug-ins stay loaded.",
        .synth => ui.preferences.synth.hint(),
        .pro800 => switch (ui.preferences.pro.tab) {
            .setup => "Use Factory with Behringer firmware. Choose PRO-8000 for the alternative firmware. No firmware is installed here.",
            .morph => "Tap the blend bar. Unlit groups stay at A. Apply changes only the local track.",
            .library => "Track snapshots hold the displayed controls. Save them here to use again in another session.",
            .motion => "Choose an empty lane and preview the automation before writing. Use Undo to remove it.",
            .voices => "Adjust the preview here. Only SEND BOTH TRIMS changes the synth. The Symbiosis voice extension is required.",
        },
        .xd => "Use KBD/KNOB and SOUND. Loading the oscillator, selecting a slot and arming controls are separate actions.",
        .sh4d => "Audio and MIDI are independent. Select each device once. Reconnecting the same interface restores its routes.",
        .look => Ui.Dresser.hint,
        .drums => "In Drum Station, use SAMPLES to audition sounds. Drag to a pad or double-click to load the selected pad.",
    };
    const said = ui.status.len > 0;
    g.text(.body, 20, g.h - 27, if (said) style.cv else style.dim, style.fit(if (said) ui.status else hint, style.body(w - 126)));
    g.text(.small, w - 84, g.h - 26, style.dim, "ESC  CLOSE");
}

fn devices(ui: *Ui) void {
    const g = &ui.screen;
    const a = detail(ui);
    const x = ui.interface orelse return;
    const y0 = a.y + a.h + 18;
    const wide = @divTrunc(g.w - 60, 2);
    const visible = @max(1, @divTrunc(g.h - y0 - 78, 27));
    var lists: [2][Hardware.most]*const Interface.Device = undefined;
    const choices = .{ x.of(.out, &lists[0]), x.of(.in, &lists[1]) };
    const many: i32 = @intCast(1 + @max(choices[0].len, choices[1].len));
    const p = &ui.preferences;
    p.top = std.math.clamp(p.top, 0, @max(0, many - visible));
    inline for ([_]Interface.Side{ .out, .in }, 0..) |side, col| {
        const left = 20 + @as(i32, @intCast(col)) * (wide + 20);
        const uid = &x.wish.uid[@backingInt(side)];
        g.text(.small, left, y0, style.dim, if (side == .in) "INPUT DEVICE" else "OUTPUT DEVICE");
        const grouped = side == .in and x.group != null;
        if (grouped) {
            g.text(.small, left + 142, y0, if (x.merged == null) style.red else style.teal, if (x.merged == null) "RECONNECT IN STUDIO CONSOLES" else "MERGED   /   SELECT ONE TO EXIT");
        } else if (x.misses(side)) g.text(.small, left + 142, y0, style.red, "SAVED DEVICE OFFLINE");
        for (0..@intCast(visible)) |row| {
            const index: usize = @as(usize, @intCast(p.top)) + row;
            if (index > choices[col].len) break;
            const d = if (index == 0) null else choices[col][index - 1];
            const on = !grouped and (if (d) |dev| uid.is(&dev.uid) else uid.len == 0);
            const y = y0 + 20 + @as(i32, @intCast(row)) * 27;
            const ink: u32 = if (on) style.teal else style.bright;
            g.rect(left, y, wide, 25, if (on) style.raised else style.deep);
            if (on) g.rect(left, y, 3, 25, style.teal);
            g.text(.body, left + 12, y + 5, ink, style.fit(if (d) |dev| dev.name.text() else "Follow macOS default", style.body(wide - 180)));
            var buf: [64]u8 = undefined;
            const info = if (d) |dev| style.print(&buf, "{d} ch    {d:.1} kHz", .{ if (side == .in) dev.ins else dev.outs, dev.rate / 1000 }) else "SYSTEM";
            g.text(.small, left + wide - 148, y + 7, if (on) style.teal else style.dim, info);
            if (on) g.text(.small, left + wide - 30, y + 7, style.teal, "ON");
            ui.hit(left, y, wide, 25, .{ .preferences = .{ .device = .{ .side = side, .id = if (d) |dev| dev.id else 0 } } });
        }
    }
    if (many > visible) {
        const height = visible * 27;
        g.rect(g.w - 10, y0 + 20 + @divTrunc(p.top * height, many), 3, @divTrunc(height * visible, many), style.dim);
    }
}

// Keep both the volume and the innermost directories visible.
fn folderLabel(buf: *[1030]u8, path: []const u8, room: usize) []const u8 {
    const first = style.fit(path, room);
    if (first.len == path.len or room < 8) return first;
    const start = room / 3;
    var end = path.len;
    for (0..room - start - 3) |_| {
        end -= 1;
        while (end > 0 and path[end] & 0xc0 == 0x80) end -= 1;
    }
    return style.print(buf, "{s}...{s}", .{ style.fit(path, start), path[end..] });
}
fn folders(ui: *Ui, k: Kind) void {
    const p = &ui.preferences;
    const g = &ui.screen;
    const w = g.w;
    const roots = p.paths(k);
    const count: i32 = @intCast(roots.len);
    const visible = rows(ui);
    p.scrollFolders(ui, k, 0);
    const heading, const tip = switch (k) {
        .dj => .{ "MUSIC FOLDERS", "Search these folders and their subfolders for new music when DJ opens." },
        .plugins => .{ "CUSTOM PLUG-IN FOLDERS", "Search for VST3 and CLAP bundles in addition to the standard plug-in folders." },
        .drums => .{ "DRUM SAMPLE FOLDERS", "Browse kits and one-shots under Drum samples in the browser." },
    };
    g.text(.body, 20, 116, style.bright, heading);
    g.text(.body, 20, 141, style.dim, tip);
    button(ui, w - 286, 122, 116, if (k == .drums) "REFRESH" else "RESCAN", style.audio, false, .rescan);
    button(ui, w - 160, 122, 140, "+ ADD FOLDERS", style.teal, true, .add);
    const list_bottom = list_y + visible * line;
    var buf: [128]u8 = undefined;
    if (count == 0) {
        const h = list_bottom - list_y;
        const mid = list_y + @divTrunc(h, 2);
        g.rect(20, list_y, w - 40, h, style.deep);
        g.frame(20, list_y, w - 40, h, style.edge);
        const cx = @divTrunc(w, 2);
        // Tab and body of a folder with a plus mark.
        g.rect(cx - 20, mid - 47, 16, 6, style.teal);
        g.frame(cx - 20, mid - 43, 40, 26, style.teal);
        g.rect(cx - 6, mid - 31, 12, 2, style.teal);
        g.rect(cx - 1, mid - 36, 2, 12, style.teal);
        g.center(.body, cx, mid + 10, style.bright, switch (k) {
            .dj => "Drop music folders here",
            .plugins => "Drop trusted plug-in folders here",
            .drums => "Drop drum sample folders here",
        }, 0);
        g.center(.small, cx, mid + 35, style.dim, "Or click to choose folders in Finder", 0);
        ui.hit(20, list_y, w - 40, h, .{ .preferences = .add });
    } else {
        const begin: usize = @intCast(p.top);
        const end = @min(begin + @as(usize, @intCast(visible)), roots.len);
        for (roots[begin..end], begin..) |root, n| {
            const y = list_y + @as(i32, @intCast(n - begin)) * line;
            g.rect(20, y, w - 40, line - 2, if (n % 2 == 0) style.panel else style.deep);
            const state = p.checks.rows[n];
            const ink: u32 = switch (state) {
                .checking, .unknown => style.dim,
                .connected => style.teal,
                .unavailable => style.cv,
            };
            g.rect(20, y, 3, line - 2, ink);
            g.text(.body, 36, y + 7, style.bright, style.fit(std.fs.path.basename(root), style.body(w - 345)));
            var label: [1030]u8 = undefined;
            g.text(.small, 36, y + 27, style.dim, folderLabel(&label, root, style.small(w - 345)));
            g.text(.small, w - 284, y + 18, ink, switch (state) {
                .checking => "CHECKING",
                .connected => "CONNECTED",
                .unavailable => "UNAVAILABLE",
                .unknown => "UNKNOWN",
            });
            if (state == .connected) button(ui, w - 200, y + 11, 76, "FINDER", style.dim, false, .{ .reveal = n });
            button(ui, w - 116, y + 11, 84, "REMOVE", style.red, false, .{ .remove = n });
        }
        if (end < roots.len) button(ui, w - 94, list_bottom + 6, 74, "NEXT", style.bright, false, .next);
        if (begin > 0) button(ui, w - 180, list_bottom + 6, 80, "PREV", style.bright, false, .previous);
    }
    const plugins = &ui.browser.plugins;
    const info = switch (k) {
        .dj => if (ui.dj.library.busy()) style.print(&buf, "Scanning and analyzing    {d} tracks in the DJ library", .{ui.dj.library.songs.items.len}) else if (ui.dj.initialized) style.print(&buf, "{d} folders    {d} tracks in the DJ library", .{ count, ui.dj.library.songs.items.len }) else "Tracks stay in their original folders. No music is copied.",
        .plugins => if (plugins.progress()) |v| style.print(&buf, "Checking {s}    {d} of {d}", .{ if (plugins.listing != null) "folders" else "plug-ins", v[0], v[1] }) else if (plugins.known) style.print(&buf, "{d} plug-ins listed    Audio Units are registered by macOS.", .{plugins.all.items.len}) else "Standard VST3 and CLAP locations are always included. macOS registers Audio Units.",
        .drums => style.print(&buf, "{d} folders    Your regular Sounds folders stay separate.", .{count}),
    };
    g.text(.small, 20, list_bottom + 12, style.dim, style.fit(info, style.small(w - 210)));
}

test {
    _ = @import("sh4d_tests.zig");
    _ = @import("minilogue_tests.zig");
    _ = @import("pro800_tests.zig");
    _ = @import("synth_editor_tests.zig");
    _ = @import("pro800_motion.zig");
    _ = @import("../xd_upload.zig");
}

// Read immutable timing fields from the latest publication on the UI thread.
// Delay buffers, read heads and the active audio-thread pointer stay private.
fn latencyView(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const plan = s.engine.plans.getLastOrNull() orelse return;
    const policy = plan.policy;
    if (@import("builtin").os.tag == .macos) button(ui, g.w - 545, 11, 214, "PARALLEL BOUNCE (BETA)", style.audio, s.engine.parallel_bounce, .parallel_bounce);
    var buf: [256]u8 = undefined;
    button(ui, 20, 114, 80, "STUDIO", style.teal, !policy.live, .{ .mode = false });
    button(ui, 106, 114, 65, "LIVE", style.audio, policy.live, .{ .mode = true });
    button(ui, 188, 114, 144, style.print(&buf, "BUDGET {d} ms", .{policy.budget_ms}), style.dim, false, .{ .budget = switch (policy.budget_ms) {
        5 => 10,
        10 => 20,
        else => 5,
    } });
    var route_count: i32 = 0;
    var selected: ?u32 = null;
    for (plan.groups) |group| for (group.nodes) |n| {
        var found = false;
        for (n.edges) |e| if (e.from.out[e.output] == .audio) {
            found = true;
            route_count += 1;
            if (n.module.kind == .out and e.input == 0 and e.from.id == policy.direct) selected = n.ready - e.saved;
        };
        if (!found and n.ready > n.late) route_count += 1;
    };
    const scale = 1000.0 / plan.rate;
    const device = if (ui.interface) |it| it.delay() else 0;
    const ms = @as(f64, @floatFromInt(selected orelse plan.late)) * scale + device;
    const warning = ms > @as(f64, @floatFromInt(policy.budget_ms));
    g.text(.body, 350, 120, if (warning) style.audio else style.bright, style.print(&buf, "{s} {d:.2} ms   (output {d:.2} ms)   {s}", .{ if (selected != null) "Feed + output" else "Master + output", ms, device, if (warning) "OVER BUDGET" else "" }));
    g.text(.small, 20, 158, style.audio, if (s.engine.stale) "PUBLISH FAILED   Showing the last valid plan" else style.print(&buf, "Master {d} frames / {d:.2} ms    Values in frames    Input hardware excluded    {s}", .{ plan.late, @as(f64, @floatFromInt(plan.late)) * scale, if (selected == null) "No feed selected" else "One master feed selected" }));
    const x = g.w - 498;
    g.text(.small, 20, 191, style.dim, "FEED");
    g.text(.small, 118, 191, style.dim, "SOURCE  >  DESTINATION");
    for ([_][]const u8{ "ARRIVE", "WAIT", "DEVICE", "WORKER", "THRU", "SAVED" }, 0..) |title, i| g.text(.small, x + 80 * @as(i32, @intCast(i)), 191, style.dim, title);
    const top = &ui.preferences.latency_top;
    top.* = @min(top.*, @max(0, route_count * 32 - (g.h - 256)));
    var y: i32 = 213 - top.*;
    for ([_]bool{ true, false }) |master| for (plan.groups) |group| for (group.nodes) |n| {
        if ((n.module.kind == .out) != master) continue;
        var found = false;
        for (0..n.edges.len + 1) |i| {
            const edge = if (i < n.edges.len) &n.edges[i] else null;
            if (edge) |e| {
                if (e.from.out[e.output] != .audio) continue;
                found = true;
            } else if (found or n.ready == n.late) continue;
            defer y += 32;
            if (y < 210) continue;
            if (y + 27 > g.h - 40) return;
            const wait: u32 = if (edge) |e| if (e.line) |l| @intCast(l.wait) else 0 else 0;
            const saved = if (edge) |e| e.saved else 0;
            if (edge) |e| if (n.module.kind == .out and e.input == 0) {
                button(ui, 20, y, 82, if (policy.direct == e.from.id) "SELECTED" else "SELECT", style.teal, policy.direct == e.from.id, .{ .direct = e.from.id });
            };
            var name: [@import("../../rack/label.zig").room + 8]u8 = undefined;
            const source = if (edge) |e| blk: {
                if (master) for (s.strips.items, 0..) |strip, j| {
                    if (strip.channel == e.from) break :blk s.title(j, &name);
                };
                break :blk e.from.title();
            } else "";
            const label = if (edge) |e| style.print(&buf, "{d} {s}  >  {d} {s}", .{ e.from.id, style.fit(source, 20), n.module.id, n.module.title() }) else n.module.title();
            g.text(.small, 118, y + 7, style.bright, style.fit(label, style.small(x - 130)));
            for ([_]u32{ n.late -| wait -| saved, wait, n.ready - n.late - n.worker_frames, n.worker_frames, n.ready - saved, saved }, 0..) |v, j| g.text(.small, x + 80 * @as(i32, @intCast(j)), y + 7, if (v > 0) style.teal else style.dim, style.print(&buf, "{d}", .{v}));
        }
    };
}
