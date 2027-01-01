//! Detached console window. A control connection and a USB audio interface are
//! independent. A project cannot save or initiate a connection or desk edits.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Interface = @import("../interface.zig");
const Clock = @import("../midi.zig");
const Screen = @import("../screen.zig");
const Wing = @import("../wing.zig");
const WingAudio = @import("wing_audio.zig");
const WingDaw = @import("wing_daw.zig");
const Tracks = @import("../console_tracks.zig");
const style = @import("style.zig");
const Self = @This();
pub const width = 1120;
pub const height = 720;
const Interfaces = @import("interface_page.zig");
const Profile = enum { wing, model, interfaces };
const Page = enum { setup, usb, remote, patch };
const Action = union(enum) {
    desk: Profile,
    usb: WingDaw.Action,
    usb_audio: WingAudio.Action,
    interfaces: Interfaces.Action,
    page: Page,
    prefs,
    address,
    clear,
    connect,
    control,
    device: struct { side: Interface.Side, id: u32 },
    signal: u32,
    returns: u32,
    tracks: u32,
    layout: u8,
    bank: usize,
    fader: usize,
    pan: usize,
    mute: usize,
    review: u8,
    apply,
    cancel,
};
const Hit = struct { at: style.Area, action: Action };
const Gesture = struct { channel: usize, pan: bool, x: i32, y: i32, initial: f32, value: f32, sent: u64 = 0, dirty: bool = false };
const Review = struct {
    first: usize,
    mask: u8,
    before: [8]Wing.Route = undefined,
    applying: bool = false,
    waiting: ?usize = null,
    confirmed: u8 = 0,
    next: u64 = 0,
};
profile: Profile = .wing,
inputs: Interfaces = .{},
page: Page = .setup,
wing: Wing = .{},
usb_audio: WingAudio = .{},
usb: WingDaw = .{},
ip: [16]u8 = @splat(0),
len: usize = 0,
editing: bool = false,
replace: bool = false,
remember: bool = false,
focus_main: bool = false,
first: usize = 1,
layout: u8 = 0,
writing: bool = false,
review: ?Review = null,
drag: ?Gesture = null,
hits: [96]Hit = undefined,
count: usize = 0,
message: [180]u8 = undefined,
used: usize = 0,
last: u64 = 0,
observed: Wing.Status = .disconnected,

pub fn init(c: *Self, owner: *Ui) void {
    c.* = .{};
    if (owner.interface) |x| {
        c.inputs.init(x);
        if (x.group != null) {
            c.profile = .interfaces;
            return;
        }
        if (x.listener()) |d| {
            if (matches(.model, d)) c.profile = .model;
            if (matches(.model, d) or matches(.wing, d)) return;
            if (!std.mem.eql(u8, Interface.Group.recognize(d.name.text()).tag, "Audio")) {
                c.profile = .interfaces;
                if (x.wish.uid[0].len > 0) {
                    c.inputs.draft.append(d) catch return;
                    c.inputs.draft.name = .from("Studio inputs");
                }
                return;
            }
        }
        if (unique(x, .wing, .in) == null and unique(x, .model, .in) != null) c.profile = .model;
    }
}
pub fn close(c: *Self, owner: *Ui) void {
    c.inputs.stop();
    c.wing.disconnect();
    owner.console_input = null;
    c.* = .{};
}
fn now() u64 {
    return @intFromFloat(@as(f64, @floatFromInt(Clock.now())) * 1000 / Clock.second());
}
pub fn say(c: *Self, comptime pattern: []const u8, args: anytype) void {
    c.used = style.print(&c.message, pattern, args).len;
}
pub fn address(c: *Self, ip: []const u8) void {
    if (ip.len > 15 or c.wing.status(now()) != .disconnected) return;
    for (ip) |ch| if (!std.ascii.isDigit(ch) and ch != '.') return;
    c.len = ip.len;
    @memcpy(c.ip[0..c.len], ip);
    c.ip[c.len] = 0;
}
pub fn matches(profile: Profile, d: *const Interface.Device) bool {
    var buf: [128]u8 = undefined;
    var len: usize = 0;
    for (d.name.text()) |ch| if (std.ascii.isAlphanumeric(ch) and len < buf.len) {
        buf[len] = std.ascii.toLower(ch);
        len += 1;
    };
    const name = buf[0..len];
    return switch (profile) {
        .interfaces => false,
        .model => if (std.mem.find(u8, name, "model24")) |i| i + 7 == len or !std.ascii.isDigit(name[i + 7]) else false,
        .wing => std.mem.eql(u8, name, "wing") or std.mem.startsWith(u8, name, "wingrack") or std.mem.startsWith(u8, name, "wingcompact") or std.mem.startsWith(u8, name, "wingusb") or std.mem.find(u8, name, "behringerwing") != null,
    };
}
fn unique(x: *const Interface, p: Profile, side: Interface.Side) ?*const Interface.Device {
    var found: ?*const Interface.Device = null;
    for (x.devices[0..x.count]) |*d| {
        if ((if (side == .in) d.ins else d.outs) == 0 or !matches(p, d)) continue;
        if (found != null) return null;
        found = d;
    }
    return found;
}
fn input(c: *const Self, owner: *const Ui) ?*const Interface.Device {
    const x = owner.interface orelse return null;
    const d = x.listener() orelse return null;
    if (!matches(c.profile, d)) return null;
    const mic = owner.input orelse return null;
    const setup = mic.found orelse return null;
    if (mic.away or mic.wish != d.id or setup.device != d.id or mic.channels() == 0) return null;
    return d;
}
pub fn canChange(owner: *Ui, s: *Session) bool {
    return !owner.view_locked and owner.versions.waiting == null and owner.drag == .none and owner.typing == .none and
        !s.engine.playing.load(.acquire) and !s.recording() and !s.mix.preview and !owner.set_list.on and !owner.stage.on and owner.exports.job == null;
}
fn layoutOf(c: *const Self) Tracks.Layout {
    if (c.profile == .wing) return if (c.layout == 1) .wing48 else .wing24;
    return switch (c.layout) {
        0 => .model24,
        1 => .model24_main,
        else => .model24_stereo,
    };
}
fn required(c: *const Self) usize {
    return if (c.profile == .wing) c.usb_audio.required(c) else Tracks.required(c.layoutOf());
}
fn amount(c: *const Self) usize {
    return if (c.profile == .wing) c.usb_audio.amount(c) else Tracks.count(c.layoutOf());
}
fn add(c: *Self, owner: *Ui, s: *Session, id: u32) !void {
    const d = c.input(owner) orelse return error.NotEnoughInputs;
    if (d.id != id or d.ins < c.required() or s.inputs < c.required()) return error.NotEnoughInputs;
    try s.history.mark(s);
    const i = if (c.profile == .wing) try c.usb_audio.add(c, s) else try Tracks.add(s, c.layoutOf());
    owner.select(s, i);
    owner.mark(s);
    c.say("Added {d} audio tracks. Monitoring and record arm are off. Use Undo in the project to remove this set.", .{c.amount()});
}
fn connect(c: *Self) void {
    c.resign();
    c.observed = .disconnected;
    if (c.wing.status(now()) != .disconnected) {
        c.wing.disconnect();
        c.say("Disconnected from WING. USB audio stays on its current interface.", .{});
        return;
    }
    c.wing.connect(c.ip[0..c.len]) catch |e| {
        c.editing = true;
        c.say("{s}", .{ifAddress(e)});
        return;
    };
    c.say("Waiting for the WING to identify itself on UDP 2223.", .{});
}
fn ifAddress(e: anyerror) []const u8 {
    return if (e == error.InvalidAddress) "Enter the WING IPv4 address from SETUP / REMOTE, e.g. 192.168.1.42." else "Could not open the WING connection. Check your network and local network permission.";
}
pub fn key(c: *Self, ch: u16, locked: bool) void {
    if (ch == 27) {
        c.resign();
        return;
    }
    if (!locked and c.profile == .interfaces) return c.inputs.key(ch);
    if (locked or !c.editing or c.wing.status(now()) != .disconnected) return;
    if (ch == 13 or ch == 3) return c.connect();
    if (ch == 8 or ch == 127) {
        c.len = if (c.replace) 0 else c.len -| 1;
    } else if ((ch >= '0' and ch <= '9') or ch == '.') {
        if (c.replace) c.len = 0;
        if (c.len >= 15) return;
        c.ip[c.len] = @intCast(ch);
        c.len += 1;
    } else return;
    c.ip[c.len] = 0;
    c.replace = false;
    c.used = 0;
}
pub fn resign(c: *Self) void {
    c.usb.resign();
    c.inputs.stop();
    c.editing = false;
    c.drag = null;
    c.writing = false;
    if (c.review != null) c.abort("Stopped");
}
fn abort(c: *Self, why: []const u8) void {
    const r = c.review orelse return;
    c.review = null;
    if (r.applying) c.say("{s}. {d} routes verified. Recheck the desk. Changes already sent stay in place.", .{ why, r.confirmed }) else c.say("{s}. No USB routes written.", .{why});
}
fn local(route: Wing.Route, n: usize) bool {
    return std.mem.eql(u8, route.group, "LCL") and route.input == n;
}
fn same(a: Wing.Route, b: Wing.Route) bool {
    return a.input == b.input and std.mem.eql(u8, a.group, b.group);
}
fn preview(c: *Self, mask: u8, ms: u64) void {
    if (c.first + 7 > c.wing.maxLocal() or c.page != .patch or !c.writing or c.review != null) return;
    var review = Review{ .first = c.first, .mask = mask };
    for (0..8) |i| {
        const bit = @as(u8, 1) << @intCast(i);
        if (mask & bit == 0) continue;
        const n = c.first + i;
        const route = c.wing.usb(n, ms) orelse return c.say("Wait for all selected USB routes to be read before reviewing.", .{});
        if (local(route, n)) review.mask &= ~bit;
        review.before[i] = route;
    }
    if (review.mask == 0) return c.say("The selected USB outputs already receive the matching Local inputs.", .{});
    c.review = review;
    c.say("Review {d} highlighted changes. Applying replaces these USB recording feeds on the physical WING.", .{@popCount(review.mask)});
}
// Never send the following change until the desk acknowledges and reads back
// the preceding one. Recheck every outstanding source before each write.
fn progress(c: *Self, ms: u64) void {
    const r = if (c.review) |*r| r else return;
    if (!c.writing or c.page != .patch or c.first != r.first) return c.abort("Control disabled");
    if (r.waiting) |i| {
        switch (c.wing.patchStatus(r.first + i, ms)) {
            .pending => return,
            .verified => {
                r.confirmed += 1;
                r.mask &= ~(@as(u8, 1) << @intCast(i));
                r.waiting = null;
            },
            else => return c.abort("No confirmed reply"),
        }
    }
    if (r.mask == 0) {
        c.say("Readback confirmed {d} USB routes on the WING.", .{r.confirmed});
        c.review = null;
        return;
    }
    for (0..8) |i| if (r.mask & (@as(u8, 1) << @intCast(i)) != 0) {
        const route = c.wing.usb(r.first + i, ms) orelse return c.abort("Readback expired");
        if (!same(route, r.before[i])) return c.abort("Routing changed on the desk");
    };
    if (!r.applying or ms < r.next) return;
    const i: usize = @ctz(r.mask);
    c.wing.patchLocal(r.first + i, ms) catch return c.abort("Could not send route");
    r.waiting = i;
    r.next = ms + 150;
}
pub fn tick(c: *Self, owner: *Ui, s: *Session, locked: bool) bool {
    const ms = now();
    if (c.profile == .interfaces) c.inputs.tick(c, owner, s, locked, ms);
    if (c.profile == .wing) {
        if (c.writing and c.wing.status(ms) != .online) c.resignRemote();
        if (c.page == .patch) c.wing.tickUsb(c.first, ms) else c.wing.tick(@min(c.first, 33), ms);
        const state = c.wing.status(ms);
        if (state != c.observed) {
            c.observed = state;
            if (state == .online) {
                c.remember = true;
                c.say("Connected in read-only mode. Check the desk identity before enabling control.", .{});
            }
            if (state == .stale) c.say("No reply. Check SETUP / REMOTE, OSC lock, Mac Local Network access and the IP address.", .{});
        }
        if (state != .online or locked) c.resignRemote();
        if (c.review != null) {
            if (!canChange(owner, s)) c.abort("Stop transport before patching") else c.progress(ms);
        }
    }
    if (ms -| c.last < 80) return false;
    c.last = ms;
    return c.profile == .interfaces or (c.profile == .wing and c.page == .usb) or c.wing.status(ms) != .disconnected or owner.console_input != null;
}
fn resignRemote(c: *Self) void {
    c.writing = false;
    c.drag = null;
    c.abort("Remote control stopped");
}
pub fn move(c: *Self, x: i32, y: i32, fine: bool) void {
    const grip = if (c.drag) |*v| v else return;
    const ms = now();
    const factor: f32 = if (fine) 0.15 else 1;
    const delta: f32 = @floatFromInt(if (grip.pan) x - grip.x + grip.y - y else grip.y - y);
    grip.dirty = true;
    grip.value = if (grip.pan) std.math.clamp(grip.initial + delta * factor, -100, 100) else dbAt(position(grip.initial) + delta * factor / travel);
    if (ms >= grip.sent + 33) c.sendDrag(ms);
}
fn sendDrag(c: *Self, ms: u64) void {
    const v = if (c.drag) |*v| v else return;
    if (!c.writing) return;
    const change: Wing.Change = if (v.pan) .{ .pan = v.value } else .{ .fader = v.value };
    c.wing.set(v.channel, change, ms) catch {
        c.resignRemote();
        return c.say("Control paused. Wait for a fresh value before enabling control again.", .{});
    };
    v.sent = ms;
    v.dirty = false;
}
pub fn up(c: *Self) void {
    if (c.drag) |v| if (v.dirty) c.sendDrag(now());
    c.drag = null;
}
pub fn down(c: *Self, owner: *Ui, s: *Session, x: i32, y: i32, locked: bool) void {
    const act = for (c.hits[0..c.count]) |h| {
        if (h.at.has(x, y)) break h.action;
    } else return;
    c.count = 0;
    c.editing = false;
    c.used = 0;
    const ms = now();
    if (c.writing and c.wing.status(ms) != .online) c.resignRemote();
    if (c.review != null and act != .apply and act != .cancel and act != .connect and act != .control) return c.say("Finish or cancel the USB routing review first.", .{});
    if (locked and act != .connect and act != .cancel and act != .bank and act != .page and act != .control) return c.say("Unlock Studio Consoles to make changes.", .{});
    switch (act) {
        .usb_audio => |a| if (c.profile == .wing and c.page == .setup) c.usb_audio.press(c, owner, s, a),
        .usb => |a| if (c.profile == .wing and c.page == .usb and !owner.view_locked) c.usb.press(c, owner, s, a),
        .interfaces => |a| if (c.profile == .interfaces) c.inputs.press(c, owner, s, a, ms),
        .desk => |which| {
            if (which == c.profile) return;
            c.resign();
            c.wing.disconnect();
            c.observed = .disconnected;
            owner.console_input = null;
            c.profile = which;
            c.layout = 0;
            c.first = 1;
            c.page = .setup;
        },
        .prefs => {
            if (owner.view_locked or owner.drag != .none or owner.typing != .none) return;
            Ui.Preferences.show(owner, s, .audio);
            c.focus_main = true;
        },
        .page => |p| {
            if (c.page != p) c.resign();
            c.page = p;
            c.drag = null;
            if (p == .remote) c.first = @min(c.first, 33);
        },
        .bank => |first| {
            c.first = first;
            c.drag = null;
        },
        .layout => |l| c.layout = l,
        .address, .clear => {
            if (c.wing.status(ms) != .disconnected) return;
            if (act == .clear) c.address("");
            c.editing = true;
            c.replace = true;
        },
        .connect => if (!locked or c.wing.status(ms) != .disconnected) c.connect(),
        .control => {
            if (c.writing) return c.resignRemote();
            if (!locked and c.wing.status(ms) == .online) c.writing = true;
        },
        .review => |mask| if (canChange(owner, s)) c.preview(mask, ms) else c.say("Stop playback and recording before patching.", .{}),
        .cancel => c.abort("Cancelled"),
        .apply => {
            if (c.review) |*r| if (!r.applying and canChange(owner, s) and c.writing) {
                r.applying = true;
                c.progress(ms);
            };
        },
        .mute, .pan, .fader => {
            if (!c.writing or c.wing.status(ms) != .online) return c.say("Connect and enable control before moving a desk parameter.", .{});
            const n = switch (act) {
                .mute, .pan, .fader => |n| n,
                else => unreachable,
            };
            const strip = c.wing.channel(n, ms);
            if (act == .mute) {
                const mute = strip.mute orelse return;
                c.wing.set(n, .{ .mute = !mute }, ms) catch c.say("No current mute reply. Check the WING connection.", .{});
            } else {
                const v = (if (act == .pan) strip.pan else strip.fader) orelse return;
                c.drag = .{ .channel = n, .pan = act == .pan, .x = x, .y = y, .initial = v, .value = v };
            }
        },
        .signal => |id| {
            if (owner.console_input != null) {
                owner.console_input = null;
                return;
            }
            const d = c.input(owner) orelse return;
            if (d.id == id) owner.console_input = id;
        },
        .device, .returns, .tracks => {
            if (!canChange(owner, s)) return c.say("Stop playback and recording, leave preview and unlock the project to change setup.", .{});
            const a = owner.interface orelse return;
            if (a.cv.confirmed or a.cv.probe != null or a.cv.tuning != null or a.cv.receiving) return c.say("Turn off CV before changing interface routing.", .{});
            switch (act) {
                .device => |request| {
                    const d = unique(a, c.profile, request.side) orelse return;
                    if (d.id != request.id) return;
                    owner.console_input = null;
                    Ui.Preferences.selectDevice(owner, s, request.side, d.id);
                    c.say("Check the active device and channel count below before adding tracks.", .{});
                },
                .returns => |id| {
                    const d = a.now orelse return;
                    const pair = c.returnPair();
                    if (!matches(c.profile, &d) or d.id != id or a.state != .open or a.misses(.out) or d.outs < 2 * (@as(u32, pair) + 1) or a.reserved(pair) or a.wish.cue == pair) return c.say("Check available playback channels, CV reservations and the cue pair in Audio Settings.", .{});
                    a.choosePair(false, @as(i32, pair) - a.wish.main);
                    c.say("Main playback moved. Lower the desk return before switching its source.", .{});
                },
                .tracks => |id| c.add(owner, s, id) catch |e| c.say("No track set added ({s}). Check input count, track capacity and audio load.", .{@errorName(e)}),
                else => unreachable,
            }
        },
    }
}
fn returnPair(c: *const Self) u8 {
    return if (c.profile == .wing) 23 else 10;
}

const travel = 220.0;
fn position(db: f32) f32 {
    return if (db < -60) (db + 144) / 840 else if (db < -20) 0.1 + (db + 60) * 0.01 else 0.5 + (db + 20) / 60;
}
fn dbAt(a: f32) f32 {
    const v = std.math.clamp(a, 0, 1);
    return if (v < 0.1) v * 840 - 144 else if (v < 0.5) (v - 0.1) * 100 - 60 else (v - 0.5) * 60 - 20;
}

const ink = 0xe7eced;
const dim = 0x9caebc;
const night = 0x11171e;
const surface = 0x19232d;
const edge = 0x344653;
const teal = 0x66e1c9;
const gold = 0xf2bb75;
const sky = 0x81bdfb;
const red = 0xff8187;
const fmt = style.print;
fn int(n: usize) i32 {
    return @intCast(n);
}
pub fn hit(c: *Self, x: i32, y: i32, w: i32, h: i32, a: Action) void {
    c.hits[c.count] = .{ .at = .{ .x = x, .y = y, .w = w, .h = h }, .action = a };
    c.count += 1;
}
pub fn button(c: *Self, g: *Screen, x: i32, y: i32, w: i32, label: []const u8, color: u32, lit: bool, act: ?Action) void {
    g.rect(x, y, w, 32, if (lit) color else 0x202c38);
    if (!lit) g.frame(x, y, w, 32, if (act == null) 0x2c3944 else edge);
    g.center(.body, x + @divTrunc(w, 2), y + 16, if (lit) night else if (act != null) color else 0x738291, label, 0);
    if (act) |a| c.hit(x, y, w, 32, a);
}
fn title(g: *Screen, x: i32, y: i32, color: u32, number: []const u8, label: []const u8) void {
    g.rect(x, y, 28, 21, color);
    g.center(.small, x + 14, y + 10, night, number, 0);
    g.spaced(.body, x + 40, y + 3, ink, label, 1);
}
fn nav(c: *Self, g: *Screen, locked: bool, ms: u64) void {
    const w = c.profile == .wing;
    const accent: u32 = if (w) teal else if (c.profile == .interfaces) sky else gold;
    g.rect(0, 0, width, 64, surface);
    for (0..5) |i| g.rect(24 + int(i) * 6, 31 - @as(i32, @intCast(@abs(int(i) - 2))) * 4, 3, 4 + @as(i32, @intCast(@abs(int(i) - 2))) * 8, accent);
    g.spaced(.value, 67, 22, ink, "STUDIO CONSOLES", 1);
    c.button(g, 237, 16, 102, "WING RACK", teal, w, .{ .desk = .wing });
    c.button(g, 345, 16, 102, "MODEL 24", gold, c.profile == .model, .{ .desk = .model });
    c.button(g, 453, 16, 120, "INTERFACES", sky, c.profile == .interfaces, .{ .desk = .interfaces });
    c.button(g, 955, 16, 141, "AUDIO SETTINGS", dim, false, .prefs);
    if (c.profile == .interfaces) return;
    if (w) {
        c.button(g, 589, 16, 70, "AUDIO", teal, c.page == .setup, .{ .page = .setup });
        c.button(g, 665, 16, 87, "USB DAW", teal, c.page == .usb, .{ .page = .usb });
        c.button(g, 758, 16, 84, "PATCH", teal, c.page == .patch, .{ .page = .patch });
        c.button(g, 848, 16, 95, "OSC MIX", teal, c.page == .remote, .{ .page = .remote });
    } else g.text(.body, 590, 26, dim, "Analog mixer    /    24 in    22 out");
    g.rect(0, 67, width, 64, 0x141e27);
    if (!w) {
        g.spaced(.small, 24, 82, gold, "ON THE MODEL 24", 1);
        g.text(.body, 24, 101, ink, "Stop the recorder and choose SYSTEM / USB AUDIO. Match the mode below to the desk.");
        g.text(.small, 818, 82, dim, "CHANNEL MODE");
        g.text(.body, 818, 101, gold, "LIVE   Input      PC   DAW return");
        return;
    }
    if (c.page == .usb) {
        g.text(.body, 24, 79, teal, "USB MIDI    /    DAW CONTROL");
        g.text(.body, 24, 104, dim, "SETUP  >  DAW    Enable DAW, choose USB and MCU. The general MIDI port stays separate from the fader banks.");
        return;
    }
    const state = c.wing.status(ms);
    const offline = state == .disconnected;
    const online = state == .online;
    g.text(.small, 24, 78, dim, "WING IP    /    SETUP  >  REMOTE");
    g.rect(24, 94, 194, 29, night);
    g.frame(24, 94, 194, 29, if (c.editing) teal else edge);
    g.text(.body, 34, 101, if (c.len == 0) dim else ink, if (c.len == 0) "Enter IPv4 address" else c.ip[0..c.len]);
    if (c.editing) g.rect(30, 119, 179, 2, teal);
    if (offline) {
        c.hit(24, 94, 158, 29, .address);
        g.center(.body, 200, 108, dim, "x", 0);
        c.hit(182, 94, 36, 29, .clear);
    }
    c.button(g, 228, 92, 114, if (offline) "CONNECT" else "DISCONNECT", sky, false, .connect);
    const color: u32 = switch (state) {
        .online => teal,
        .stale => red,
        .waiting => gold,
        else => dim,
    };
    g.rect(369, 87, 7, 7, color);
    g.spaced(.small, 385, 84, color, switch (state) {
        .online => "ONLINE",
        .stale => "NO REPLY",
        .waiting => "WAITING",
        else => "OFFLINE",
    }, 1);
    var b: [140]u8 = undefined;
    g.text(.body, 369, 102, ink, switch (state) {
        .online => fmt(&b, "{s}    {s}", .{ style.fit(c.wing.name(), 28), style.fit(c.wing.version(), 15) }),
        .disconnected => "Ethernet for OSC. USB for audio and DAW control.",
        .waiting => "Checking desk identity on UDP 2223 ...",
        .stale => "Check the address, network and OSC lock.",
    });
    g.text(.small, 871, 78, if (c.writing) gold else dim, if (locked) "WINDOW LOCKED" else if (c.writing) "CHANGES AFFECT THE DESK" else "READ ONLY");
    c.button(g, 871, 92, 225, if (c.writing) "DISABLE CONTROL" else "ENABLE CONTROL", gold, c.writing, if (online and !locked) .control else null);
}
pub fn banks(c: *Self, g: *Screen, x: i32, y: i32, w: i32, total: usize) void {
    var b: [20]u8 = undefined;
    for (0..total) |k| {
        const first = 1 + k * 8;
        c.button(g, x + int(k) * (w + 5), y, w, fmt(&b, "{d}-{d}", .{ first, first + 7 }), sky, c.first == first, .{ .bank = first });
    }
}
fn audio(c: *Self, g: *Screen, owner: *Ui, s: *Session) void {
    const a = owner.interface;
    const w = c.profile == .wing;
    const accent: u32 = if (w) teal else gold;
    var b: [132]u8 = undefined;
    g.rect(24, 147, 520, 327, surface);
    title(g, 44, 166, accent, "01", "USB AUDIO");
    const listener = if (a) |x| x.listener() else null;
    const player = if (a) |x| x.now else null;
    const selected = c.input(owner);
    for ([_]Interface.Side{ .in, .out }, 0..) |side, j| {
        const y = 206 + int(j) * 59;
        const device = if (side == .in) listener else if (player) |*d| d else null;
        const choice = if (a) |a_dev| unique(a_dev, c.profile, side) else null;
        g.text(.small, 44, y, dim, if (side == .in) "RECORD FROM" else "PLAY THROUGH");
        if (device) |d| {
            const n = if (side == .in) d.ins else d.outs;
            g.text(.body, 44, y + 18, if (matches(c.profile, d)) accent else ink, fmt(&b, "{s}   /   {d} ch   {d:.0} Hz", .{ style.fit(d.name.text(), 21), n, d.rate }));
        } else g.text(.body, 44, y + 18, ink, "No device selected");
        const active = choice != null and (side != .in or a.?.group == null) and choice.?.uid.is(&a.?.wish.uid[@backingInt(side)]);
        c.button(g, 381, y + 3, 142, if (active) "SELECTED" else if (choice == null) "NOT FOUND" else if (side == .in) "USE INPUT" else "USE OUTPUT", if (active) accent else sky, false, if (choice != null and !active) .{ .device = .{ .side = side, .id = choice.?.id } } else null);
    }
    const have: usize = if (selected) |d| @min(s.inputs, d.ins) else 0;
    if (w) c.usb_audio.draw(c, g, owner, s, selected) else {
        g.rect(44, 318, 479, 1, edge);
        g.text(.small, 44, 332, dim, "DAW MAIN OUTPUT    /    PLAYBACK TO THE DESK");
        const pair = c.returnPair();
        const current: u32 = if (a) |x| @as(u32, x.wish.main) * 2 + 1 else 1;
        const out = if (player) |*d| if (matches(c.profile, d) and d.outs >= 2 * (@as(u32, pair) + 1)) d else null else null;
        const actual = if (player) |d| if (current <= d.outs) current else 1 else 0;
        g.text(.body, 44, 355, ink, if (player == null) "No active output" else fmt(&b, "Current pair    {d} / {d}", .{ actual, actual + 1 }));
        const routed = out != null and current == pair * 2 + 1;
        c.button(g, 335, 344, 188, if (routed) "RETURN SELECTED" else if (w) "USE OUT 47 / 48" else "USE OUT 21 / 22", sky, false, if (!routed and out != null) .{ .returns = out.?.id } else null);
        g.text(.body, 44, 396, accent, if (w) "Route USB 47/48 to a spare stereo channel." else "Set strip 21/22 to PC and press MAIN.");
        g.text(.body, 44, 419, dim, if (w) "Keep that return out of your recording feeds." else "Use LIVE on channels you want to monitor at the desk.");
        g.text(.small, 44, 447, gold, "Lower the return before changing playback. Stop transport for setup.");
        g.rect(558, 147, 538, 327, surface);
        title(g, 578, 166, accent, "02", "CREATE INPUT TRACKS");
        const opts = if (w) [_][]const u8{ "24 INPUTS", "48 INPUTS", "BANK OF 8" } else [_][]const u8{ "MULTI INPUT", "MULTI + MAIN", "STEREO MIX" };
        for (opts, 0..) |word, i| c.button(g, 578 + int(i) * 168, 203, 161, word, accent, c.layout == i, .{ .layout = @intCast(i) });
        if (w) {
            g.text(.body, 578, 255, ink, "SETUP / AUDIO    Choose USB AUDIO 48 x 48.");
            g.text(.body, 578, 278, dim, "Use USB PATCH to check what reaches the computer.");
            if (c.layout == 2) c.banks(g, 578, 309, 78, 6) else g.text(.body, 578, 312, sky, fmt(&b, "USB 1-{d}     /     {d} mono tracks", .{ c.amount(), c.amount() }));
        } else {
            g.text(.body, 578, 255, ink, if (c.layout == 2) "STEREO MIX     Main L/R arrives on USB 1/2." else "MULTI INPUT    1-12 mono, 13/14 to 21/22 stereo.");
            g.text(.body, 578, 278, dim, switch (c.layout) {
                0 => "17 tracks. Main L/R is excluded.",
                1 => "18 tracks. Includes Main L/R on USB 23/24.",
                else => "One stereo track. Leave input monitoring off.",
            });
            g.text(.body, 578, 312, gold, "The desk's physical switches set the USB mode.");
        }
        g.rect(578, 357, 498, 1, edge);
        const ready = selected != null and selected.?.ins >= c.required() and s.inputs >= c.required();

        g.text(.body, 578, 376, if (ready) teal else gold, if (selected == null) "Choose the matching USB input." else fmt(&b, "{d} inputs available    /    {d} required", .{ have, c.required() }));
        g.text(.small, 578, 417, dim, "NEW TRACKS ARE UNARMED");
        g.text(.small, 578, 436, dim, "INPUT MONITORING OFF");
        c.button(g, 819, 414, 257, fmt(&b, "ADD {d} AUDIO TRACK{s}", .{ c.amount(), if (c.amount() == 1) @as([]const u8, "") else "S" }), accent, ready, if (ready) .{ .tracks = selected.?.id } else null);
    }
    g.rect(24, 489, 1072, 173, surface);
    title(g, 44, 506, accent, "03", "USB INPUT CHECK");
    const testing = owner.console_input != null;
    const mic = owner.input;
    const live = selected != null and mic != null and mic.?.running and mic.?.setup.device == selected.?.id;
    const hint = if (testing and mic != null and mic.?.text().len != 0) mic.?.text() else if (live) "Input peaks from the Mac. No extra monitor path." else if (testing) "Waiting for audio input ..." else "Play a source, then check its USB input below.";
    g.text(.body, 285, 509, dim, style.fit(hint, 68));
    c.button(g, 882, 500, 194, if (testing) "STOP CHECK" else "CHECK SIGNAL", accent, testing, if (testing or selected != null) .{ .signal = if (selected) |d| d.id else 0 } else null);
    const n: usize = if (w) 48 else 24;
    const cell: i32 = if (w) 21 else 42;
    for (0..n) |k| {
        const left = 56 + int(k) * cell;
        const v = if (live and k < have) owner.wires.loud[k] else 0;
        const h: i32 = if (v > 0.001) @intFromFloat(std.math.clamp(55 + 18 * @log10(v), 0, 55)) else 0;
        const enabled = k < have;
        g.rect(left, 550, cell - 4, 55, if (enabled) 0x0d141a else 0x16202a);
        g.rect(left, 605 - h, cell - 4, h, if (v >= 0.98) red else if (v > 0.7) gold else accent);
        g.center(.small, left + @divTrunc(cell - 4, 2), 622, if (!enabled) style.off else if (h > 0) ink else dim, fmt(&b, "{d}", .{k + 1}), 0);
    }
    g.text(.small, 44, 640, dim, if (w) "Numbers are computer input channels. The WING output patch determines which sources appear here." else "MULTI INPUT sends the main mix on 23/24. STEREO MIX sends the main mix on 1/2.");
}
fn patch(c: *Self, g: *Screen, ms: u64) void {
    var b: [90]u8 = undefined;
    title(g, 24, 157, teal, "01", "WING USB OUTPUTS");
    c.banks(g, 501, 151, 95, 6);
    g.rect(24, 199, 1072, 35, edge);
    g.text(.small, 46, 210, ink, "DESK SOURCE");
    g.text(.small, 299, 210, ink, "USB OUTPUT");
    g.text(.small, 509, 210, ink, "DAW INPUT");
    g.text(.small, 701, 210, ink, "PROPOSED SOURCE");
    g.text(.small, 947, 210, ink, "ACTION");
    var all = true;
    for (0..8) |k| {
        const n = c.first + k;
        const y = 236 + int(k) * 43;
        const route = c.wing.usb(n, ms);
        const matches_local = if (route) |r| local(r, n) else false;
        const bit = @as(u8, 1) << @intCast(k);
        const proposed = if (c.review) |r| r.mask & bit != 0 else false;
        if (route == null) all = false;
        g.rect(24, y, 1072, 41, if (proposed) 0x372e24 else if (k % 2 == 0) surface else 0x16202a);
        if (route) |r| {
            g.text(.body, 46, y + 13, if (matches_local) teal else ink, fmt(&b, "{s}   {d}", .{ r.group, r.input }));
        } else g.text(.body, 46, y + 13, dim, "No readback");
        g.text(.body, 249, y + 13, style.dim, "-->");
        g.text(.body, 299, y + 13, ink, fmt(&b, "USB  {d:0>2}", .{n}));
        g.text(.body, 459, y + 13, style.dim, "-->");
        g.text(.body, 509, y + 13, sky, fmt(&b, "INPUT  {d:0>2}", .{n}));
        if (n <= c.wing.maxLocal()) {
            g.text(.body, 701, y + 13, if (proposed) gold else dim, fmt(&b, "Local {d}  {s}", .{ n, style.fit(c.wing.localName(n, ms), 15) }));
            if (matches_local) {
                g.text(.small, 947, y + 14, teal, "MATCHED");
            } else if (c.review) |r| {
                g.text(.small, 947, y + 14, if (proposed) gold else dim, if (r.waiting == k) "VERIFYING" else if (proposed) "CHANGE" else "KEEP");
            } else c.button(g, 914, y + 4, 161, "REVIEW", gold, false, if (c.writing and route != null) .{ .review = bit } else null);
        } else g.text(.body, 701, y + 13, dim, "Inspect only");
    }
    g.rect(24, 591, 1072, 71, surface);
    if (c.review) |r| {
        g.text(.body, 46, 605, gold, if (r.applying) "Writing one route at a time. Waiting for desk readback." else "Replace only the highlighted USB feeds with the matching Local inputs?");
        g.text(.small, 46, 633, dim, "Stop recording on other systems first. Project Undo cannot restore console routing.");
        c.button(g, 767, 611, 112, if (r.applying) "STOP" else "CANCEL", dim, false, .cancel);
        if (!r.applying) c.button(g, 889, 611, 187, fmt(&b, "APPLY {d} TO WING", .{@popCount(r.mask)}), gold, true, .apply);
    } else {
        g.text(.body, 46, 605, ink, fmt(&b, "Raw inputs    /    Local 1-{d} can feed USB 1-{d} directly.", .{ c.wing.maxLocal(), c.wing.maxLocal() }));
        g.text(.small, 46, 633, dim, "Review each change first. Existing sends, buses and processed feeds may be replaced.");
        if (c.first + 7 <= c.wing.maxLocal()) c.button(g, 853, 611, 223, "REVIEW BANK OF 8", gold, false, if (c.writing and all) .{ .review = 255 } else null);
    }
}
fn remote(c: *Self, g: *Screen, ms: u64) void {
    title(g, 24, 157, teal, "01", "WING INPUT CHANNELS");
    c.banks(g, 576, 151, 100, 5);
    var b: [70]u8 = undefined;
    for (0..8) |k| {
        const n = c.first + k;
        const x = 24 + int(k) * 135;
        const mid = x + 63;
        var ch = c.wing.channel(n, ms);
        if (c.drag) |d| if (d.channel == n) {
            if (d.pan) ch.pan = d.value else ch.fader = d.value;
        };
        const mute = ch.mute orelse false;
        const color: u32 = if (mute) red else teal;
        g.rect(x, 202, 127, 458, surface);
        g.rect(x, 202, 127, 3, if (ch.fader == null) edge else color);
        g.center(.small, mid, 225, dim, fmt(&b, "CH  {d:0>2}", .{n}), 1);
        g.center(.body, mid, 249, ink, if (ch.name.len == 0) "-" else style.fit(ch.name, 15), 0);
        if (ch.pan) |pan| {
            g.knob(mid, 292, false, 0.5, (pan + 100) / 200, edge, sky);
            g.center(.small, mid, 322, sky, fmt(&b, "PAN  {d:.0}", .{pan}), 0);
            c.hit(x + 4, 266, 119, 65, .{ .pan = n });
        } else {
            g.knob(mid, 292, false, 0.5, 0.5, edge, edge);
            g.center(.small, mid, 322, dim, "PAN   --", 0);
        }
        g.rect(mid - 5, 350, 10, 233, 0x10161c);
        g.rect(mid - 2, 354, 4, 225, 0x080c11);
        for ([_]f32{ 10, 5, 0, -5, -10, -15, -20, -30, -40, -50, -60 }) |db| {
            const yy = 576 - @as(i32, @intFromFloat(position(db) * travel));
            const lcolor: u32 = if (db == 0) ink else style.off;
            g.rect(mid - 31, yy, 21, 1, lcolor);
            g.rect(mid + 10, yy, 21, 1, lcolor);
            if (db >= 0 or db <= -10) g.center(.small, mid + 46, yy, lcolor, fmt(&b, "{d:.0}", .{db}), 0);
        }
        if (ch.fader) |db| {
            const yy = 576 - @as(i32, @intFromFloat(position(db) * travel));
            g.rect(mid - 1, yy, 2, 576 - yy, color);
            Ui.Theme.faders.chrome(g, mid, yy, color, null);
            g.center(.body, mid, 603, color, fmt(&b, "{d:.1} dB", .{db}), 0);
            c.hit(x + 3, 337, 120, 262, .{ .fader = n });
        } else g.center(.body, mid, 603, dim, "-- dB", 0);
        c.button(g, x + 11, 618, 105, if (mute) "MUTED" else "MUTE", red, mute, if (ch.mute != null) .{ .mute = n } else null);
    }
}
pub fn draw(c: *Self, g: *Screen, owner: *Ui, s: *Session, locked: bool) void {
    const ms = now();
    c.count = 0;
    g.rect(0, 0, width, height, night);
    c.nav(g, locked, ms);
    if (c.profile == .interfaces) {
        c.inputs.draw(c, g, owner);
    } else switch (c.page) {
        .setup => c.audio(g, owner, s),
        .usb => c.usb.draw(c, g, owner, s),
        .patch => c.patch(g, ms),
        .remote => c.remote(g, ms),
    }
    g.rect(0, 680, width, 40, 0x0d1218);
    const hint = if (locked) "Window locked. Unlock to change hardware or add tracks." else if (c.profile == .interfaces)
        if (c.inputs.protect) "Preset file could not be read. Saving is disabled to protect your existing presets." else if (c.inputs.editing) "Type a name and press Return. Use SAVE to store the preset on this Mac." else if (c.inputs.timing) "Alignment affects software monitoring and recording. No signal is sent to the speakers." else "Select a row for track suggestions. The entire interface keeps its channel numbers. New tracks start unarmed with monitoring off."
    else if (c.editing) "Enter the WING IPv4 address, then press Return. Escape cancels." else if (c.profile == .model) "USB modes are set on the Model 24. Its analog faders, pans and mutes are operated on the desk." else switch (c.page) {
        .usb => "Start in input-only mode. Feedback can move motorized faders. Disable the MCU assignment before changing the desk configuration.",
        .setup => "USB audio works without Ethernet. For remote mixing, connect both devices to the same network and allow OSC on the WING.",
        .patch => "Connect using the address shown on the WING. Enable control to review Local to USB changes.",
        .remote => "Enable control to move real desk faders, pan or mute. Drag from the current position. Shift for fine adjustment. Esc disables control.",
    };
    g.text(.body, 24, 692, if (c.used > 0) gold else dim, style.fit(if (c.used > 0) c.message[0..c.used] else hint, 144));
}

const Test = @import("tests.zig").Test;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

pub fn clickTest(c: *Self, t: Test, a: Action) !void {
    t.ui.screen.resize(width, height);
    try expect(t.ui.screen.ensure());
    c.draw(&t.ui.screen, t.ui, t.s, false);
    for (c.hits[0..c.count]) |h| if (std.meta.eql(h.action, a)) {
        c.down(t.ui, t.s, h.at.x + @divTrunc(h.at.w, 2), h.at.y + @divTrunc(h.at.h, 2), false);
        return;
    };
    return error.MissingButton;
}
test "studio consoles setup matches USB hardware and checks input before adding tracks" {
    const Audio = @import("../audio.zig");
    const Input = @import("../input.zig");
    const f = Interface.Fake;
    const alloc = std.testing.allocator;
    const t = try Test.init();
    defer t.deinit();
    const audio_unit = try Audio.create(alloc, 48000);
    defer audio_unit.destroy(alloc);
    const mic = try Input.create(alloc, 48000);
    defer mic.destroy(alloc);
    f.reset();
    defer f.reset();
    f.there[2] = f.device(3, "TASCAM Model 24", 24, 22);
    try expect(!matches(.model, &f.device(5, "Model 2400", 24, 22)));
    var a = Interface{ .audio = audio_unit, .system = f.system, .input = mic };
    defer a.close();
    t.ui.interface = &a;
    t.ui.input = mic;
    defer {
        t.ui.interface = null;
        t.ui.input = null;
    }
    _ = a.look();
    var c = Self{};
    c.init(t.ui);
    defer c.close(t.ui);
    try equal(.model, c.profile);
    try c.clickTest(t, .{ .device = .{ .side = .in, .id = 3 } });
    try c.clickTest(t, .{ .device = .{ .side = .out, .id = 3 } });
    try equal(3, a.listener().?.id);
    try equal(3, a.now.?.id);
    try c.clickTest(t, .{ .returns = 3 });
    try equal(10, a.wish.main);
    try std.testing.expectError(error.MissingButton, c.clickTest(t, .{ .tracks = 3 }));
    mic.found = .{ .device = 3, .rate = 48000, .count = 24, .same = true, .converters = 0 };
    t.s.inputs = mic.channels();
    try c.clickTest(t, .{ .signal = 3 });
    try equal(3, t.ui.console_input.?);
    try c.clickTest(t, .{ .layout = 1 });
    const before = t.s.strips.items.len;
    try c.clickTest(t, .{ .tracks = 3 });
    try equal(before + 18, t.s.strips.items.len);
    try expect(!t.s.strips.items[t.s.open.strip].armed);
    try c.clickTest(t, .{ .desk = .wing });
    try equal(null, t.ui.console_input);
    try std.testing.expectError(error.MissingButton, c.clickTest(t, .{ .tracks = 3 }));
    f.there[2] = f.device(4, "BEHRINGER WING RACK", 48, 48);
    _ = a.look();
    try c.clickTest(t, .{ .device = .{ .side = .in, .id = 4 } });
    mic.found = .{ .device = 4, .rate = 48000, .count = 48, .same = true, .converters = 0 };
    t.s.inputs = mic.channels();
    try c.clickTest(t, .{ .layout = 2 });
    try c.clickTest(t, .{ .bank = 41 });
    t.ui.view_locked = true;
    try c.clickTest(t, .{ .tracks = 4 });
    try equal(before + 18, t.s.strips.items.len);
    t.ui.view_locked = false;
    try c.clickTest(t, .{ .tracks = 4 });
    try equal(before + 18 + 8, t.s.strips.items.len);
    try std.testing.expectEqualStrings("WING USB 41", t.s.strips.items[t.s.open.strip].name.text());
}
test "studio consoles no connect on load, no invalid IP and no UDP writes on a stale review" {
    var c = Self{ .page = .patch, .first = 17 };
    c.address("192.168.0.24");
    try equal(.disconnected, c.wing.status(now()));
    c.editing = true;
    c.replace = true;
    for ("192.168.222.333") |ch| c.key(ch, false);
    c.key(13, false);
    try expect(c.editing and c.wing.status(now()) == .disconnected);
    const desk = try Wing.Mock.open(&c.wing);
    defer desk.close();
    defer c.wing.disconnect();
    try desk.identify(&c.wing);
    c.wing.tickUsb(17, 2);
    for (17..19) |n| {
        try desk.query("/io/out/USB/{d}/grp", .{n});
        try desk.query("/io/out/USB/{d}/in", .{n});
        try desk.query("/io/in/LCL/{d}/name", .{n});
    }
    try desk.reply("/io/out/USB/17/grp", "BUS");
    try desk.integer("/io/out/USB/17/in", 4);
    try desk.reply("/io/out/USB/18/grp", "BUS");
    try desk.integer("/io/out/USB/18/in", 6);
    try Wing.Mock.read(&c.wing, 6, 4);
    c.preview(3, 6);
    try expect(c.review == null);
    c.writing = true;
    c.preview(3, 6);
    try equal(3, c.review.?.mask);
    try desk.quiet();
    try desk.integer("/io/out/USB/18/in", 7);
    try Wing.Mock.read(&c.wing, 7, 1);
    c.review.?.applying = true;
    c.progress(7);
    try expect(c.review == null);
    try desk.quiet();
    c.preview(3, 8);
    c.review.?.applying = true;
    c.progress(8);
    try desk.expect("/io/out/USB/17\x00\x00,s\x00\x00grp=LCL,in=17\x00\x00\x00");
    c.progress(250);
    try desk.quiet();
    c.progress(2010);
    try expect(c.review == null);
    try desk.quiet();
}
test "studio consoles fader taper and fine adjustment preserve the current position" {
    for ([_]f32{ -144, -60, -37, -20, -10, -3, 0, 10 }) |db| try std.testing.expectApproxEqAbs(db, dbAt(position(db)), 0.0001);
    try equal(-144, dbAt(-1));
    try equal(10, dbAt(2));
}

test "studio consoles UI requires deliberate enable and relocks the WING on focus loss" {
    const t = try Test.init();
    defer t.deinit();
    Ui.Preferences.show(t.ui, t.s, .audio);
    try t.click(.{ .preferences = .consoles });
    try expect(t.ui.wants.?.menu.window == .consoles and t.ui.preferences.current == null);
    t.ui.wants = null;
    var c = Self{ .page = .remote };
    const desk = try Wing.Mock.open(&c.wing);
    defer desk.close();
    defer c.close(t.ui);
    c.wing.tick(1, now());
    try desk.expect("/?\x00\x00");
    try desk.reply("/?", "WING,127.0.0.1,Test Room,wing-rack,TEST0001,3.1.0");
    try desk.integer("/ch/1/mute", 0);
    try desk.respond("/ch/1/fdr\x00\x00\x00,sff\x00\x00\x00\x000.0\x00\x3f\x40\x00\x00\x00\x00\x00\x00");
    try Wing.Mock.read(&c.wing, now(), 3);
    try c.clickTest(t, .{ .mute = 1 });
    try desk.quiet();
    try c.clickTest(t, .control);
    try expect(c.writing);
    try c.clickTest(t, .{ .mute = 1 });
    try desk.expect("/ch/1/mute\x00\x00,i\x00\x00\x00\x00\x00\x01");
    try desk.query("/ch/1/mute", .{});
    try c.clickTest(t, .{ .fader = 1 });
    const d = c.drag.?;
    try desk.quiet();
    c.move(d.x, d.y + 10, true);
    try expect(c.drag.?.value < 0 and c.drag.?.value > -1);
    c.resign();
    try expect(c.drag == null and !c.writing);
}

test "merged inputs UI saves and reviews presets, aligns twice, and never substitutes a missing member" {
    const Aggregate = @import("../aggregate.zig");
    const Input = @import("../input.zig");
    const f = Interface.Fake;
    const alloc = std.testing.allocator;
    const Driver = struct {
        fn make(devices: []const Interface.Device, external: bool) !Aggregate {
            if (try Aggregate.validate(devices) != 26) return error.InvalidCount;
            return .{ .id = 99, .uid = .from("fake-private"), .external = external };
        }
        fn check(a: *const Aggregate, devices: []const Interface.Device) bool {
            return a.id == 99 and devices.len == 2 and devices[0].id == 3 and devices[1].id == 2;
        }
    };
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/audio.json", .{tmp.sub_path});
    defer alloc.free(file);
    const t = try Test.init();
    defer t.deinit();
    const audio_unit = try @import("../audio.zig").create(alloc, 48000);
    defer audio_unit.destroy(alloc);
    const mic = try Input.create(alloc, 48000);
    defer mic.destroy(alloc);
    f.reset();
    defer f.reset();
    Input.Fake.reset();
    defer Input.Fake.reset();
    mic.system = Input.Fake.system;
    f.there[2] = f.device(3, "Scarlett 16i16", 18, 18);
    f.there[1] = f.device(2, "UMC1820", 8, 8);
    var x = Interface{ .audio = audio_unit, .system = f.system, .input = mic };
    x.system.ready = Driver.check;
    x.system.merge = Driver.make;
    x.remember(std.testing.io, alloc, file);
    defer x.close();
    defer x.stopGroup();
    t.ui.interface = &x;
    t.ui.input = mic;
    defer {
        t.ui.interface = null;
        t.ui.input = null;
    }
    _ = x.look();
    var c = Self{};
    c.init(t.ui);
    defer c.close(t.ui);
    try c.clickTest(t, .{ .desk = .interfaces });
    try c.clickTest(t, .{ .interfaces = .{ .add = 3 } });
    try c.clickTest(t, .{ .interfaces = .{ .add = 2 } });
    try c.clickTest(t, .{ .interfaces = .rename });
    for ("Studio B") |ch| c.key(ch, false);
    c.key(13, false);
    try c.clickTest(t, .{ .interfaces = .save });
    try c.clickTest(t, .{ .interfaces = .{ .up = 1 } });
    try equal(8, c.inputs.draft.offset(1));
    try c.clickTest(t, .{ .interfaces = .load });
    try equal(18, c.inputs.draft.offset(1));
    try equal(2, x.listener().?.id);
    try c.clickTest(t, .{ .interfaces = .activate });
    try expect(x.group == null);
    _ = c.tick(t.ui, t.s, false);
    try equal(99, x.listener().?.id);
    try equal(1, x.player().?.id);
    try equal(0, Input.Fake.starts);
    Input.Fake.there = .{ .device = 99, .rate = 48000, .count = 26, .same = false, .converters = 30 };
    _ = mic.tick(false);
    t.s.inputs = mic.channels();
    try c.clickTest(t, .{ .interfaces = .tracks });
    try equal(15, t.s.strips.items.len);
    try c.clickTest(t, .{ .interfaces = .{ .tab = true } });
    try c.clickTest(t, .{ .interfaces = .check });
    try equal(99, t.ui.console_input.?);
    _ = mic.tick(true);
    try c.clickTest(t, .{ .interfaces = .measure });
    try expect(c.inputs.measuring != null);
    var random: std.Random.DefaultPrng = .init(456);
    const signal = try alloc.alloc(f32, 2 * 8192 + 64);
    defer alloc.free(signal);
    for (signal) |*v| v.* = random.random().float(f32) - 0.5;
    const block = try alloc.alloc(f32, 26 * 8192);
    defer alloc.free(block);
    @memset(block, 0);
    for (0..2) |pass| {
        for (0..8192) |i| {
            block[i * 26] = signal[pass * 8192 + i + 64];
            block[i * 26 + 18] = signal[pass * 8192 + i];
        }
        _ = mic.inlet.alignment.begin(1, 26, pass * 8192, 1, block, 26);
        _ = c.tick(t.ui, t.s, false);
        try equal(if (pass == 0) @as(u16, 0) else 64, x.group.?.members[0].delay);
    }
    try expect(c.inputs.measuring == null);
    try c.clickTest(t, .{ .interfaces = .save });
    try expect(c.inputs.confirm);
    try c.clickTest(t, .{ .interfaces = .save });
    var saved = Interface.Group.Book{};
    try saved.load(std.testing.io, alloc, file);
    try equal(64, saved.saved[0].?.members[0].delay);
    try std.testing.expectEqualStrings("Studio B", saved.saved[0].?.name.text());
    var again = Interface{ .audio = audio_unit, .system = f.system };
    again.remember(std.testing.io, alloc, file);
    try expect(again.group != null and again.group.?.sameLayout(&x.group.?));
    try expect(again.listener() == null and again.misses(.in));
    try c.clickTest(t, .{ .interfaces = .clear });
    try equal(0, x.group.?.members[0].delay);
    f.there[2].uid = .from("another Scarlett with the same name");
    _ = x.look();
    try expect(!mic.running and mic.away and x.listener() == null and x.misses(.in));
    try c.clickTest(t, .{ .interfaces = .release });
    try expect(x.group == null and x.listener().?.id == 2 and !mic.away);
}

test {
    _ = @import("../wing_midi.zig");
    _ = @import("../wing_usb.zig");
}
