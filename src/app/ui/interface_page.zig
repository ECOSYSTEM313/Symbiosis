//! The draft is separate from the active input. Loading a preset or moving
//! a row cannot reroute a running take. All HAL work runs on the main thread.
const std = @import("std");
const Console = @import("console.zig");
const Interface = @import("../interface.zig");
const Aggregate = @import("../aggregate.zig");
const Input = @import("../input.zig");
const Group = Interface.Group;
const Device = Interface.Device;
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const Tracks = @import("../console_tracks.zig");
const style = @import("style.zig");
const Self = @This();
const fmt = style.print;
const Step = struct { row: usize, by: i32 };
pub const Action = union(enum) {
    slot: i32,
    mac: bool,
    inspect: usize,
    copy_order,
    load,
    save,
    rename,
    page: i32,
    add: u32,
    remove: usize,
    up: usize,
    pick: usize,
    clock,
    first: Step,
    amount: Step,
    ref: Step,
    all,
    suggested,
    none,
    activate,
    release,
    revert,
    check,
    measure,
    clear,
    cancel,
    tracks,
    tab: bool,
};
draft: Group = .{},
book: Group.Book = .{},
protect: bool = false,
slot: usize = 0,
selected: usize = 0,
page: usize = 0,
mac: bool = false,
layouts: [32]Aggregate.Existing = undefined,
layout_count: usize = 0,
inspecting: ?usize = null,
timing: bool = false,
editing: bool = false,
replace: bool = false,
confirm: bool = false,
pending: ?Aggregate = null,
original: [Group.max]Device = undefined,
started: u64 = 0,
poll_at: u64 = 0,
measuring: ?*Input = null,
previous: ?[Group.max]u16 = null,

pub fn init(p: *Self, x: *const Interface) void {
    if (x.group) |g| p.draft = g;
    const io = x.io orelse return;
    p.book.load(io, std.heap.page_allocator, x.file) catch {
        p.book = .{};
        p.protect = true;
    };
}
pub fn stop(p: *Self) void {
    p.confirm = false;
    p.editing = false;
    if (p.pending) |*a| a.destroy();
    p.pending = null;
    if (p.measuring) |mic| mic.inlet.alignment.cancel();
    p.measuring = null;
    p.previous = null;
}
fn busy(p: *const Self) bool {
    return p.pending != null or p.measuring != null;
}
pub fn key(p: *Self, ch: u16) void {
    if (!p.editing) return;
    const name = &p.draft.name;
    if (ch == 13 or ch == 3 or ch == 27) {
        p.editing = false;
    } else if (ch == 8 or ch == 127) {
        if (p.replace) name.len = 0 else name.shorten();
    } else if (ch >= 32 and ch < 127) {
        if (p.replace) name.len = 0;
        if (name.len < 26) {
            name.bytes[name.len] = @intCast(ch);
            name.len += 1;
        }
    } else return;
    p.replace = false;
}
fn writable(ui: *Ui, s: *Session, x: *const Interface) bool {
    return Console.canChange(ui, s) and !x.cv.confirmed and !x.cv.receiving and x.cv.probe == null and x.cv.tuning == null;
}
fn matches(p: *const Self, x: *const Interface) bool {
    const d = x.listener() orelse return false;
    if (p.draft.count == 1) return x.group == null and d.uid.is(&p.draft.members[0].uid) and d.ins == p.draft.width() and d.rate == @as(f64, @floatFromInt(p.draft.rate));
    return x.group != null and x.merged != null and p.draft.sameLayout(&x.group.?);
}
fn source(p: *const Self, x: *const Interface) ?*const Device {
    if (!p.matches(x)) return null;
    const mic = x.input orelse return null;
    const d = x.listener() orelse return null;
    const f = mic.found orelse return null;
    if (mic.away or mic.wish != d.id or f.device != d.id or f.count != p.draft.width() or f.rate != d.rate) return null;
    return d;
}
fn active(p: *const Self, x: *const Interface) bool {
    const d = p.source(x) orelse return false;
    const mic = x.input.?;
    return mic.running and mic.setup.device == d.id and mic.setup.count == d.ins and mic.setup.rate == d.rate;
}
fn shift(a: usize, by: i32, n: usize) usize {
    return @intCast(@mod(int(a) + by, int(n)));
}
fn nudge(a: u16, by: i32, lo: u16, hi: u16) u16 {
    return @intCast(std.math.clamp(@as(i32, a) + by, @as(i32, lo), @as(i32, hi)));
}
fn next(p: *Self, g: Group) void {
    p.draft = g;
    p.selected = 0;
}
fn persist(p: *Self, x: *const Interface, alloc: std.mem.Allocator) !void {
    const io = x.io orelse return error.NoSettings;
    if (p.protect) return error.ProtectedSettings;
    if (p.draft.name.len == 0 or p.draft.count == 0) return error.NamePreset;
    const old = p.book.saved[p.slot];
    p.book.saved[p.slot] = p.draft;
    errdefer p.book.saved[p.slot] = old;
    try p.book.save(io, alloc, x.file);
}
pub fn press(p: *Self, c: *Console, ui: *Ui, s: *Session, act: Action, ms: u64) void {
    const x = ui.interface orelse return;
    const confirm = p.confirm;
    p.confirm = false;
    p.editing = false;
    if (act == .cancel) {
        p.stop();
        return c.say("Cancelled. The previous input and its timing remain active.", .{});
    }
    if (p.busy()) return c.say("Wait for the check to finish or press CANCEL.", .{});
    if (act != .inspect and act != .copy_order and act != .page) p.inspecting = null;
    p.perform(c, ui, s, x, act, ms, confirm) catch |err| {
        c.say("{s}", .{problem(err)});
    };
}
fn perform(p: *Self, c: *Console, ui: *Ui, s: *Session, x: *Interface, act: Action, ms: u64, confirm: bool) !void {
    const g = &p.draft;
    switch (act) {
        .mac => |on| {
            p.page = 0;
            p.inspecting = null;
            p.mac = on;
            if (on) p.layout_count = x.system.layouts(&p.layouts);
        },
        .inspect => |row| {
            if (p.mac and row < p.layout_count) p.inspecting = row;
        },
        .copy_order => {
            const i = p.inspecting orelse return;
            const layout = &p.layouts[i];
            const copied = try fromMac(layout, x.devices[0..x.count]);
            p.next(copied);
            p.inspecting = null;
            p.mac = false;
            p.page = 0;
            c.say("Copied the input order only. Check the clock source and drift mode before pressing USE INPUTS. Mac settings are unchanged.", .{});
        },
        .slot => |by| p.slot = shift(p.slot, by, Group.Book.slots),
        .load => {
            const saved = p.book.saved[p.slot] orelse return;
            p.next(saved);
            c.say("Preset loaded for review. USE INPUTS activates the layout and its saved delays.", .{});
        },
        .rename => {
            p.editing = true;
            p.replace = true;
        },
        .save => {
            if (p.book.saved[p.slot] != null and !confirm) {
                p.confirm = true;
                return c.say("This slot already contains a preset. Click REPLACE to overwrite this slot.", .{});
            }
            try p.persist(x, s.engine.alloc);
            c.say("Saved input order, channel ranges, clock mode, reference inputs and alignment on this Mac.", .{});
        },
        .tab => |v| p.timing = v,
        .page => |by| p.page = shift(p.page, by, p.pageCount(x)),
        .add => |id| {
            for (x.devices[0..x.count]) |*d| if (d.id == id and Aggregate.accepts(d)) {
                try g.append(d);
                p.selected = g.count - 1;
                if (g.name.len == 0) g.name = .from("Studio inputs");
                break;
            };
        },
        .pick => |i| if (i < g.count) {
            p.selected = i;
        },
        .remove => |i| {
            g.remove(i);
            p.selected = @min(p.selected, g.count -| 1);
        },
        .up => |i| {
            if (i == 0 or i >= g.count) return;
            std.mem.swap(Group.Member, &g.members[i], &g.members[i - 1]);
            g.clearDelays();
            p.selected = i - 1;
        },
        .clock => {
            if (g.count < 2) return;
            g.external = !g.external;
            g.clearDelays();
            if (g.external) c.say("Only use shared clock when all devices are already locked to one hardware clock. No clock settings are changed.", .{});
        },
        .first, .amount, .ref => |v| {
            if (v.row >= g.count) return;
            p.selected = v.row;
            const m = &g.members[v.row];
            if (act == .ref) m.reference = nudge(m.reference, v.by, 1, m.width) else {
                if (act == .first) m.first = nudge(m.first, v.by, 1, m.width);
                m.tracks = nudge(m.tracks, if (act == .amount) v.by else 0, 0, m.width - m.first + 1);
            }
        },
        .all, .suggested, .none => {
            if (p.selected >= g.count) return;
            const m = &g.members[p.selected];
            m.first = 1;
            m.tracks = if (act == .none) 0 else if (act == .all) m.width else @min(m.width, m.model().initial);
        },
        .revert => p.next(x.group orelse .{}),
        .cancel => unreachable,
        .check => {
            if (ui.console_input != null) {
                ui.console_input = null;
                return;
            }
            const d = p.source(x) orelse return error.Inactive;
            ui.console_input = d.id;
        },
        .activate, .release, .measure, .clear, .tracks => {
            if (!writable(ui, s, x)) return error.Busy;
            const mic = x.input orelse return error.NoInput;
            if (act == .release) {
                if (x.group != null) {
                    ui.console_input = null;
                    x.choose(.in, 0);
                    c.say("Restored the previous single input. Existing track numbers stay unchanged.", .{});
                }
                return;
            }
            const devices = try g.resolve(x.devices[0..x.count], &p.original);
            if (act == .activate) {
                if (devices.len == 1) {
                    ui.console_input = null;
                    Ui.Preferences.selectDevice(ui, s, .in, devices[0].id);
                    mic.rest = 0;
                    return c.say("Selected one input interface. Playback routing stays as it was.", .{});
                }
                if (p.matches(x)) {
                    try x.adjustGroup(g);
                    return c.say("Applied saved input alignment. Output and existing track numbers are unchanged.", .{});
                }
                p.pending = try x.system.merge(devices, g.external);
                p.started = ms;
                p.poll_at = ms;
                return c.say("Verifying channel order, input count, rate, clock and drift correction ...", .{});
            }
            _ = p.source(x) orelse return error.Inactive;
            if (g.count > 1 and !x.groupReady()) return error.DeviceChanged;
            if (act == .tracks) {
                if (s.inputs != g.width()) return error.ChannelCountChanged;
                try s.history.mark(s);
                const first = try Tracks.addGroup(s, g);
                ui.select(s, first);
                ui.mark(s);
                c.say("Added {d} mono tracks. Monitoring and recording are off. Undo removes the entire set.", .{g.tracks()});
                return;
            }
            if (g.count < 2) return error.Inactive;
            if (act == .clear) {
                var reset = g.*;
                reset.clearDelays();
                try x.adjustGroup(&reset);
                g.* = reset;
                return c.say("Cleared the extra delays. Clock drift correction follows your selected mode.", .{});
            }
            if (!p.active(x)) return error.CheckFirst;
            try p.arm(mic);
            p.started = ms;
            p.measuring = mic;
            c.say("Comparing two captures of the common reference. Keep the source playing.", .{});
        },
    }
}
fn arm(p: *Self, mic: *Input) !void {
    var refs: [Group.max]u16 = undefined;
    for (p.draft.members[0..p.draft.count], 0..) |*m, i| refs[i] = m.reference;
    try mic.inlet.alignment.arm(refs[0..p.draft.count]);
}
pub fn tick(p: *Self, c: *Console, ui: *Ui, s: *Session, locked: bool, ms: u64) void {
    if (!p.busy()) return;
    const x = ui.interface orelse return p.stop();
    if (locked or !writable(ui, s, x)) {
        p.stop();
        return c.say("Stopped input setup. Existing routing and delays stay in place.", .{});
    }
    p.update(c, ui, x, ms) catch |err| {
        p.stop();
        c.say("{s}", .{problem(err)});
    };
}
fn update(p: *Self, c: *Console, ui: *Ui, x: *Interface, ms: u64) !void {
    const g = &p.draft;
    if (p.pending) |*a| {
        if (ms -| p.started > 5000) return error.AggregateUnavailable;
        if (ms < p.poll_at) return;
        p.poll_at = ms + 100;
        if (!x.system.ready(a, p.original[0..g.count])) return;
        try x.installGroup(g, a);
        p.pending = null;
        ui.console_input = null;
        c.say("Merged {d} devices into {d} inputs. Check the signal in ALIGNMENT before recording.", .{ g.count, g.width() });
    } else if (p.measuring) |mic| {
        if (ms -| p.started > 3000 or !p.active(x) or x.input != mic) return error.Interrupted;
        const delays = try mic.inlet.alignment.poll() orelse return;
        if (p.previous) |first| {
            var measured = g.*;
            for (measured.members[0..g.count], 0..) |*m, i| {
                if (@abs(@as(i32, first[i]) - delays[i]) > 1) return error.Unstable;
                m.delay = delays[i];
            }
            try x.adjustGroup(&measured);
            g.* = measured;
            p.stop();
            c.say("Applied the measured delays. Save the preset to keep this calibration. Direct hardware monitoring bypasses it.", .{});
        } else {
            p.previous = delays;
            try p.arm(mic);
        }
    }
}
fn problem(err: anyerror) []const u8 {
    return switch (err) {
        error.Busy => "Stop transport, recording, CV and preview, then unlock the session to change input routing.",
        error.RateMismatch => "Sample rates differ. Set every source to the preset rate in Audio MIDI Setup or the device mixer first.",
        error.MissingMember => "A saved interface is missing. Reconnect it or remove the row. No inputs were changed.",
        error.ChannelCountChanged => "Channel count changed. Check the USB or optical mode, or remove and re-add this device.",
        error.InvalidMember, error.DuplicateMember => "Choose distinct input devices with stable IDs. A group cannot contain another aggregate.",
        error.TooManyChannels, error.TooManyDevices => "One group can contain up to eight devices and 256 input channels.",
        error.TooManyTracks, error.TooManyModules, error.AudioBusy => "This session cannot add the whole set. Reduce the track count or audio load.",
        error.AggregateUnavailable => "macOS could not verify the group. Check clocks and drivers. Your previous input stays selected.",
        error.Inactive, error.DeviceChanged => "Inputs changed or are offline. Check the layout and press USE INPUTS again.",
        error.CheckFirst => "Press CHECK SIGNAL and wait for the reference meters before aligning.",
        error.WeakSignal => "Too little common signal. Feed the same broadband sound to each reference input. Delays were left unchanged.",
        error.Ambiguous, error.Unstable => "No stable match. Use one split, non-repeating source instead of a tone or different instruments.",
        error.OutOfRange => "Offset exceeds the 2048-frame alignment range. Check routing and buffer sizes.",
        error.Interrupted, error.Idle => "Capture was interrupted. Check all devices and try again. The earlier delays remain in place.",
        error.NamePreset => "Choose an input and enter a preset name before saving.",
        error.NoSettings, error.ProtectedSettings => "Preset storage is unavailable. No presets were overwritten.",
        else => "Could not complete the change. Check the interfaces, channel range and local storage.",
    };
}
fn int(n: usize) i32 {
    return @intCast(n);
}
fn available(x: *const Interface) usize {
    var n: usize = 0;
    for (x.devices[0..x.count]) |*d| if (Aggregate.accepts(d)) {
        n += 1;
    };
    return n;
}

const ink = 0xe7eced;
const dim = 0x9caebc;
const edge = 0x344653;
const night = 0x11171e;
const surface = 0x19232d;
const teal = 0x66e1c9;
const sky = 0x81bdfb;
const gold = 0xf2bb75;
const red = 0xff8187;
const keys = "ABCDEFGH";

fn button(c: *Console, g: *Screen, x: i32, y: i32, w: i32, label: []const u8, color: u32, lit: bool, action: ?Action) void {
    c.button(g, x, y, w, label, color, lit, if (action) |a| .{ .interfaces = a } else null);
}
fn stepper(c: *Console, g: *Screen, x: i32, y: i32, row: usize, value: u16, lo: u16, hi: u16, comptime tag: []const u8) void {
    var b: [8]u8 = undefined;
    button(c, g, x, y, 27, "-", dim, false, if (value > lo) @unionInit(Action, tag, .{ .row = row, .by = -1 }) else null);
    g.center(.body, x + 47, y + 16, ink, fmt(&b, "{d}", .{value}), 0);
    button(c, g, x + 67, y, 27, "+", dim, false, if (value < hi) @unionInit(Action, tag, .{ .row = row, .by = 1 }) else null);
}
pub fn draw(p: *Self, c: *Console, g: *Screen, ui: *Ui) void {
    const x = ui.interface orelse {
        g.text(.body, 24, 158, gold, "Connect an audio interface and open Audio Settings.");
        return;
    };
    const d = &p.draft;
    var b: [144]u8 = undefined;
    const saved = if (p.book.saved[p.slot]) |*slot| slot else null;
    const current = p.matches(x);
    const pending_delays = if (current and x.group != null) for (d.members[0..d.count], 0..) |*m, i| {
        if (m.delay != x.group.?.members[i].delay) break true;
    } else false else false;
    const valid = p.source(x) != null;
    const ready = p.active(x);
    button(c, g, 590, 16, 139, "SOURCES", sky, !p.timing, .{ .tab = false });
    button(c, g, 737, 16, 139, "ALIGNMENT", sky, p.timing, .{ .tab = true });
    g.rect(0, 67, 1120, 74, 0x141e27);
    button(c, g, 24, 91, 30, "<", dim, false, .{ .slot = -1 });
    g.text(.small, 65, 83, dim, fmt(&b, "PRESET   {d:0>2} / {d}", .{ p.slot + 1, Group.Book.slots }));
    g.text(.body, 65, 103, if (saved == null) dim else ink, if (saved) |s| style.fit(s.name.text(), 24) else "Empty slot");
    button(c, g, 253, 91, 30, ">", dim, false, .{ .slot = 1 });
    button(c, g, 290, 91, 68, "LOAD", sky, false, if (saved != null) .load else null);
    g.text(.small, 387, 79, dim, "PRESET NAME");
    g.rect(387, 95, 232, 31, night);
    g.frame(387, 95, 232, 31, if (p.editing) teal else edge);
    g.text(.body, 396, 103, if (p.editing) teal else ink, if (d.name.len > 0) style.fit(d.name.text(), 26) else "Click to name");
    c.hit(387, 95, 232, 31, .{ .interfaces = .rename });
    button(c, g, 626, 94, 87, if (p.confirm) "REPLACE" else "SAVE", if (p.confirm) gold else sky, p.confirm, if (!p.protect and d.count > 0) .save else null);
    g.text(.small, 746, 79, dim, "ACTIVE INPUT");
    g.text(.body, 746, 103, if (x.group != null and x.merged == null) red else teal, if (x.listener()) |dev| style.fit(dev.name.text(), 27) else if (x.group != null) "Group offline" else "None");
    button(c, g, 970, 91, 126, "END MERGE", gold, false, if (x.group != null) .release else null);

    if (p.timing) p.alignPage(c, g, ui, x, ready) else p.sourcePage(c, g, x);

    g.rect(24, 599, 1072, 65, surface);
    const status = if (p.inspecting != null) "DRAFT" else if (p.pending != null) "VERIFYING" else if (p.measuring != null) "LISTENING" else if (pending_delays) "DRAFT DELAYS" else if (!current) "DRAFT" else if (valid) "IN USE" else "CHECKING";
    g.spaced(.body, 42, 611, if (current) teal else gold, fmt(&b, "{s}    /    {d} SOURCES    /    {d} INPUTS", .{ status, d.count, d.width() }), 1);
    g.text(.small, 42, 638, dim, if (d.count == 0) "Playback stays on the selected output." else fmt(&b, "{d} HZ     /     OUTPUT   {s}", .{ d.rate, if (x.player()) |dev| style.fit(dev.name.text(), 34) else "None" }));
    if (p.inspecting != null) {
        button(c, g, 834, 615, 246, "BACK TO DRAFT", sky, false, .{ .mac = false });
    } else if (p.busy()) {
        button(c, g, 924, 615, 156, "CANCEL", gold, false, .cancel);
    } else if (p.timing) {
        button(c, g, 471, 615, 165, if (ui.console_input != null) "STOP CHECK" else "CHECK SIGNAL", sky, ui.console_input != null, if (valid or ui.console_input != null) .check else null);
        button(c, g, 646, 615, 166, "RESET DELAYS", gold, false, if (valid and d.count >= 2) .clear else null);
        button(c, g, 822, 615, 258, "AUTO ALIGN", teal, ready and d.count >= 2, if (ready and d.count >= 2) .measure else null);
    } else {
        button(c, g, 471, 615, 136, if (x.group != null) "ACTIVE LAYOUT" else "CLEAR DRAFT", dim, false, .revert);
        button(c, g, 617, 615, 165, "USE INPUTS", teal, d.count > 0 and (!current or pending_delays), if (d.count > 0) .activate else null);
        const n = d.tracks();
        button(c, g, 792, 615, 288, fmt(&b, "ADD {d} MONO TRACK{s}", .{ n, if (n == 1) @as([]const u8, "") else "S" }), sky, valid and n > 0, if (valid and n > 0) .tracks else null);
    }
}
fn sourcePage(p: *Self, c: *Console, g: *Screen, x: *const Interface) void {
    const d = &p.draft;
    var b: [160]u8 = undefined;
    g.rect(24, 155, 348, 430, surface);
    button(c, g, 36, 164, 84, "DEVICES", sky, !p.mac, .{ .mac = false });
    button(c, g, 125, 164, 105, "MAC GROUPS", sky, p.mac, .{ .mac = true });
    const pages = p.pageCount(x);
    p.page = @min(p.page, pages - 1);
    button(c, g, 241, 164, 28, "<", dim, false, if (pages > 1) .{ .page = -1 } else null);
    g.center(.small, 299, 180, dim, fmt(&b, "{d}/{d}", .{ p.page + 1, pages }), 0);
    button(c, g, 328, 164, 28, ">", dim, false, if (pages > 1) .{ .page = 1 } else null);
    if (p.mac) {
        p.macList(c, g, x);
        if (p.inspecting) |i| return preview(c, g, x, &p.layouts[i]);
    } else {
        var k: usize = 0;
        for (x.devices[0..x.count]) |*dev| {
            if (!Aggregate.accepts(dev)) continue;
            const at = k;
            k += 1;
            if (at / 8 != p.page) continue;
            const y = 205 + int(at % 8) * 46;
            const row = d.index(&dev.uid);
            const different = d.count > 0 and dev.rate != @as(f64, @floatFromInt(d.rate));
            g.rect(36, y, 324, 43, if (row != null) 0x1a353d else 0x141e27);
            g.text(.body, 47, y + 5, ink, style.fit(dev.name.text(), 32));
            g.text(.small, 47, y + 24, if (different) gold else dim, fmt(&b, "{d} IN    {d:.0} HZ    ID {d}", .{ dev.ins, dev.rate, dev.id }));
            button(c, g, 316, y + 5, 36, if (row) |r| keys[r .. r + 1] else "+", if (different) gold else sky, row != null, if (row) |r| .{ .pick = r } else .{ .add = dev.id });
        }
        if (k == 0) g.text(.body, 40, 233, dim, "No input interfaces available.");
    }
    g.rect(386, 155, 710, 430, surface);
    g.spaced(.body, 402, 172, ink, "INPUT ORDER", 1);
    g.text(.small, 540, 174, dim, "A SETS THE CLOCK");
    button(c, g, 755, 163, 324, if (d.external) "SHARED HARDWARE CLOCK" else "AUTO DRIFT CORRECTION", if (d.external) gold else teal, false, if (d.count >= 2) .clock else null);
    for ([_]i32{ 404, 456, 664, 762, 875 }, [_][]const u8{ "MOVE", "SOURCE", "DAW IN", "FIRST", "TRACKS" }) |left, text| g.text(.small, left, 204, dim, text);
    for (d.members[0..d.count], 0..) |*m, i| {
        const y = 222 + int(i) * 37;
        const on = p.selected == i;
        const off = d.offset(i);
        const live = m.find(x.devices[0..x.count]);
        const valid = if (live) |dev| dev.ins == m.width and dev.rate == @as(f64, @floatFromInt(d.rate)) else false;
        g.rect(398, y, 686, 35, if (on) 0x213642 else 0x141e27);
        if (i > 0) button(c, g, 401, y + 1, 32, "^", sky, false, .{ .up = i }) else g.center(.small, 417, y + 17, teal, "CLK", 0);
        g.text(.body, 444, y + 10, if (valid) teal else red, keys[i .. i + 1]);
        g.text(.body, 465, y + 10, if (valid) ink else red, style.fit(m.name.text(), 23));
        g.text(.body, 663, y + 10, if (valid) sky else red, if (valid) fmt(&b, "{d}-{d}", .{ off + 1, off + m.width }) else if (live == null) "OFFLINE" else "CHANGED");
        c.hit(436, y, 301, 35, .{ .interfaces = .{ .pick = i } });
        stepper(c, g, 743, y + 1, i, m.first, 1, m.width, "first");
        stepper(c, g, 860, y + 1, i, m.tracks, 0, m.width - m.first + 1, "amount");
        button(c, g, 1001, y + 1, 73, "REMOVE", dim, false, .{ .remove = i });
    }
    if (d.count == 0) {
        g.spaced(.value, 411, 281, sky, "BUILD AN INPUT GROUP", 1);
        g.text(.body, 411, 321, ink, "Add the clock source first, then the other interfaces in channel order.");
        g.text(.body, 411, 351, dim, "Use one sample rate across all devices. Playback stays on your current output.");
        g.text(.body, 411, 381, dim, "Choose the local inputs to make into tracks. Skipped channels keep their numbers.");
    } else {
        const m = &d.members[p.selected];
        g.text(.small, 404, 525, dim, fmt(&b, "{c}  /  LOCAL TRACKS", .{keys[p.selected]}));
        button(c, g, 604, 520, 100, "SUGGEST", sky, false, .suggested);
        button(c, g, 712, 520, 72, "ALL", dim, false, .all);
        button(c, g, 792, 520, 72, "NONE", dim, false, .none);
        g.text(.small, 878, 531, teal, if (m.tracks > 0) fmt(&b, "INPUTS {d} - {d}", .{ m.first, m.first + m.tracks - 1 }) else "NO TRACKS");
        g.text(.small, 404, 562, gold, style.fit(m.model().hint, 100));
    }
}
fn alignPage(p: *Self, c: *Console, g: *Screen, ui: *Ui, x: *const Interface, ready: bool) void {
    var b: [156]u8 = undefined;
    const d = &p.draft;
    g.rect(24, 155, 1072, 430, surface);
    g.spaced(.body, 42, 171, ink, "RELATIVE INPUT TIMING", 1);
    g.text(.body, 293, 171, if (d.external) gold else teal, if (d.external) "Shared hardware clock" else "Automatic clock drift correction");
    g.text(.small, 42, 199, dim, "Feed the same continuous, non-repeating source to one local input on every interface. Check levels, then align.");
    for ([_]i32{ 42, 315, 447, 635, 775, 934 }, [_][]const u8{ "INTERFACE", "REF INPUT", "SIGNAL", "DRIVER IN", "ACTIVE DELAY", "DRAFT DELAY" }) |left, text| g.text(.small, left, 230, dim, text);
    for (d.members[0..d.count], 0..) |*m, i| {
        const y = 249 + int(i) * 37;
        const dev = m.find(x.devices[0..x.count]);
        g.rect(36, y, 1048, 35, if (i == p.selected) 0x213642 else 0x141e27);
        g.text(.body, 46, y + 10, sky, keys[i .. i + 1]);
        g.text(.body, 70, y + 10, if (dev != null) ink else red, style.fit(m.name.text(), 28));
        stepper(c, g, 311, y + 1, i, m.reference, 1, m.width, "ref");
        const peak = if (ready) ui.wires.loud[d.offset(i) + m.reference - 1] else 0;
        const amount: i32 = if (peak > 0.001) @intFromFloat(std.math.clamp(155 + 50 * @log10(peak), 0, 155)) else 0;
        g.rect(447, y + 13, 155, 9, night);
        g.rect(447, y + 13, amount, 9, if (peak > 0.97) red else teal);
        g.text(.body, 635, y + 10, dim, if (dev) |dv| fmt(&b, "{d:.2} ms", .{1000.0 * @as(f64, @floatFromInt(dv.late_in)) / dv.rate}) else "OFFLINE");
        g.text(.body, 775, y + 10, teal, if (p.matches(x) and x.group != null) fmt(&b, "+{d} frames", .{x.group.?.members[i].delay}) else "-");
        g.text(.body, 934, y + 10, sky, fmt(&b, "+{d}   {d:.2} ms", .{ m.delay, 1000.0 * @as(f64, @floatFromInt(m.delay)) / @as(f64, @floatFromInt(d.rate)) }));
    }
    if (d.count < 2) g.text(.body, 43, 355, gold, "Add two or more interfaces in SOURCES to measure their relative timing.");
    const note = if (ui.console_input != null and x.input != null and x.input.?.text().len > 0) x.input.?.text() else if (!p.matches(x)) "Use SOURCES > USE INPUTS to activate this layout." else "The driver estimate is for reference. Alignment holds earlier inputs for the latest one, up to 2048 frames.";
    g.text(.body, 42, 558, gold, style.fit(note, 123));
}

fn pageCount(p: *const Self, x: *const Interface) usize {
    const n = if (p.mac) p.layout_count else available(x);
    return @max(1, (n + 7) / 8);
}
fn member(uid: Interface.Uid, devices: []const Device) ?*const Device {
    const m = Group.Member{ .uid = uid };
    return m.find(devices);
}
fn fromMac(layout: *const Aggregate.Existing, devices: []const Device) !Group {
    var result = Group{ .name = layout.name };
    for (layout.members[0..layout.count]) |uid| {
        const d = member(uid, devices) orelse return error.MissingMember;
        if (d.ins > 0) try result.append(d);
    }
    if (result.count == 0) return error.NoInput;
    return result;
}
fn macList(p: *Self, c: *Console, g: *Screen, x: *const Interface) void {
    var b: [112]u8 = undefined;
    if (p.layout_count == 0) g.text(.body, 40, 233, dim, "No saved Mac groups with 2-8 members.");
    for (p.layouts[0..p.layout_count], 0..) |*layout, i| {
        if (i / 8 != p.page) continue;
        const y = 205 + int(i % 8) * 46;
        var n: usize = 0;
        for (layout.members[0..layout.count]) |uid| {
            if (member(uid, x.devices[0..x.count]) != null) n += 1;
        }
        g.rect(36, y, 324, 43, if (p.inspecting == i) 0x1a353d else 0x141e27);
        g.text(.body, 47, y + 5, ink, style.fit(layout.name.text(), 28));
        g.text(.small, 47, y + 24, if (n == layout.count) teal else gold, fmt(&b, "{d} / {d} ONLINE", .{ n, layout.count }));
        button(c, g, 274, y + 5, 78, "REVIEW", sky, p.inspecting == i, .{ .inspect = i });
    }
}
// Offline Apple USB descriptors often include a product and then a serial.
// Only show a known model tag. Neither raw UIDs nor serials are labels.
fn offlineName(uid: *const Interface.Uid) []const u8 {
    var it = std.mem.splitScalar(u8, uid.text(), ':');
    if (!std.mem.eql(u8, it.next() orelse "", "AppleUSBAudioEngine")) return "Device";
    _ = it.next() orelse return "Device";
    const model = Group.recognize(it.next() orelse return "Device");
    return if (std.mem.eql(u8, model.tag, "Audio")) "USB device" else model.tag;
}
fn preview(c: *Console, g: *Screen, x: *const Interface, layout: *const Aggregate.Existing) void {
    var b: [128]u8 = undefined;
    const devices = x.devices[0..x.count];
    g.rect(386, 155, 710, 430, surface);
    g.spaced(.body, 404, 176, sky, "MAC GROUP   /   READ ONLY", 1);
    g.text(.body, 404, 206, ink, style.fit(layout.name.text(), 62));
    g.text(.small, 404, 234, dim, "ORDER");
    g.text(.small, 484, 234, dim, "MEMBER");
    g.text(.small, 781, 234, dim, "INPUTS");
    g.text(.small, 963, 234, dim, "CLOCK");
    for (layout.members[0..layout.count], 0..) |uid, i| {
        const y = 249 + int(i) * 35;
        const d = member(uid, devices);
        g.rect(398, y, 686, 32, 0x141e27);
        g.text(.body, 411, y + 8, dim, keys[i .. i + 1]);
        g.text(.body, 484, y + 8, if (d == null) gold else ink, if (d) |dev| style.fit(dev.name.text(), 33) else fmt(&b, "{s}   /   Offline", .{offlineName(&uid)}));
        g.text(.body, 781, y + 8, sky, if (d) |dev| fmt(&b, "{d} CH    {d:.0} Hz", .{ dev.ins, dev.rate }) else "-");
        if (layout.primary == i) g.text(.small, 963, y + 10, teal, "MAC PRIMARY");
    }
    const imported = fromMac(layout, devices);
    if (imported) |_| {
        g.text(.small, 404, 541, dim, "Copies input order only. A sets the clock in Symbiosis.");
        g.text(.small, 404, 560, gold, "Review the clock mode before activating the draft.");
        button(c, g, 867, 539, 205, "COPY ORDER TO DRAFT", teal, true, .copy_order);
    } else |err| {
        g.text(.small, 404, 545, gold, if (err == error.MissingMember) "Reconnect the missing devices to copy their input order." else if (err == error.RateMismatch) "Set all interfaces to the same sample rate first." else "Use Audio Settings to select this Mac group directly when available.");
    }
}

test "merged inputs import follows saved order without live ID fallback or serial disclosure" {
    const f = Interface.Fake;
    var mac = Aggregate.Existing{ .name = .from("Old group"), .count = 3, .primary = 1 };
    var devices = [_]Device{
        f.device(11, "TASCAM Model 24", 24, 22),
        f.device(14, "Scarlett 18i20", 20, 20),
        f.device(9, "Output", 0, 2),
    };
    devices[1].uid = .from("AppleUSBAudioEngine:Focusrite:Scarlett 18i20 USB:do-not-display");
    mac.members[0] = devices[1].uid;
    mac.members[1] = devices[0].uid;
    mac.members[2] = devices[2].uid;
    try std.testing.expectEqualStrings("18i20", offlineName(&mac.members[0]));
    try std.testing.expectEqualStrings("Device", offlineName(&mac.members[1]));
    const loaded = try fromMac(&mac, &devices);
    try std.testing.expectEqual(2, loaded.count);
    try std.testing.expectEqual(20, loaded.offset(1));
    try std.testing.expectEqual(44, loaded.width());
    try std.testing.expect(loaded.members[0].uid.is(&devices[1].uid));
    try std.testing.expectError(error.MissingMember, fromMac(&mac, devices[1..]));
    devices[0].rate = 44100;
    try std.testing.expectError(error.RateMismatch, fromMac(&mac, &devices));
}
