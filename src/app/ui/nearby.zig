//! NEARBY in the MIDI tab: what can be used without a cable of its own, and whose
//! clock goes over the network.
const std = @import("std");
const control = @import("control");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Near = @import("../nearby.zig");
const Midi = @import("../midi.zig");
const style = @import("style.zig");
const Area = style.Area;
const Nearby = @This();

pub const Press = union(enum) {
    open,
    close,
    scan,
    network,
    lead,
    /// Uses it, or lets it go.
    connect: Near.Key,
    /// Begins to type the code of a controller.
    code: u64,
    follow: u64,
};

open: bool = false,
/// How far the list is scrolled.
under: i32 = 0,
words: [200]u8 = undefined,
const line = 27;
const top = 26;
const head = 62;
pub const hint = "CONNECT keeps a device, and it comes back by itself. Its MIDI is a port above. FOLLOW goes with the song of another computer.";

pub fn visible(ui: *const Ui) bool {
    return ui.nearby.open and !ui.maker.open and !ui.discovery.open and (if (ui.preferences.current) |p| p == .midi else ui.low and ui.tab == .midi);
}
pub fn press(ui: *Ui, s: *Session, p: Press) void {
    const x = &ui.nearby;
    switch (p) {
        .open => {
            Ui.Discovery.stop(ui);
            ui.discovery.open = false;
            if (ui.maker.open) Ui.Maker.press(ui, s, .close, 0, 0, false);
            x.open = true;
            return;
        },
        .close => {
            x.open = false;
            if (ui.near) |n| if (n.bluetooth.scanning) n.bluetooth.scan(false);
            return;
        },
        else => {},
    }
    const n = ui.near orelse return;
    if (ui.view_locked) {
        ui.status = "The view is locked. Unlock it to change what is connected.";
        return;
    }
    switch (p) {
        .open, .close => unreachable,
        .scan => n.bluetooth.scan(!n.bluetooth.scanning),
        .network => {
            const on = n.network == null;
            if (n.follows != null) unfollow(ui, s, n);
            n.setNetwork(on) catch |e| return fail(ui, e);
            ui.status = if (on) "This computer looks for others and can be seen by them. Only use this on a network that you trust: nothing is encrypted." else "This computer is no longer on the network. What was connected there is gone.";
        },
        .lead => {
            const on = !n.leads;
            if (on and n.follows != null) unfollow(ui, s, n);
            n.lead(on) catch |e| return fail(ui, e);
            ui.status = if (on) "Other computers can follow this song now: its tempo, its place, play and stop." else "This song keeps its clock to itself.";
        },
        .code => |id| ask(ui, id),
        .connect => |key| {
            var buf: [Near.most_rows]Near.Row = undefined;
            const it = for (n.rows(&buf)) |*r| {
                if (r.key.is(&key)) break r;
            } else return;
            if (it.state != .found) {
                n.disconnect(&key);
                ui.status = "It is let go, and does not come back by itself.";
                return;
            }
            n.connect(&key, &it.name) catch |e| return fail(ui, e);
            if (key == .network and it.control) {
                var again: [Near.most_rows]Near.Row = undefined;
                for (n.rows(&again)) |*r| if (r.key.is(&key) and r.state == .locked) return ask(ui, key.network);
            }
            ui.status = if (key == .bluetooth) "It connects. Some devices want to be paired first, and then macOS asks." else "It connects.";
        },
        .follow => |id| {
            if (n.follows == id) {
                unfollow(ui, s, n);
                ui.status = "The song goes its own way again.";
                return;
            }
            n.follow(id) catch |e| return if (e == error.NeedsCode) ask(ui, id) else fail(ui, e);
            following(ui, s);
        },
    }
}
fn following(ui: *Ui, s: *Session) void {
    if (!s.engine.follow.load(.monotonic)) ui.follow(s);
    ui.status = "The song starts, stops and goes on with that computer. EXT lights up while it follows.";
}
fn ask(ui: *Ui, id: u64) void {
    ui.typing = .{ .pair = id };
    ui.text = .{};
    ui.status = "Type the code that it shows, and press Return. Esc leaves it.";
}
/// What was typed counts: the code of a controller, or else of a computer to follow.
pub fn typed(ui: *Ui, s: *Session, id: u64) void {
    const n = ui.near orelse return;
    var room: [Near.most_rows]Near.Row = undefined;
    const controller = for (n.rows(&room)) |*r| {
        if (r.key == .network and r.key.network == id) break r.control;
    } else true;
    if (controller) {
        n.pair(id, ui.text.text()) catch |e| return fail(ui, e);
        ui.status = "It connects. If the code is wrong, the list says so.";
    } else {
        n.followWith(id, ui.text.text()) catch |e| return fail(ui, e);
        following(ui, s);
    }
}
fn unfollow(ui: *Ui, s: *Session, n: *Near) void {
    n.follow(null) catch {};
    if (s.engine.follow.load(.monotonic)) ui.follow(s);
}
fn fail(ui: *Ui, e: anyerror) void {
    ui.status = switch (e) {
        error.NotACode => "A code has 12 letters and figures, such as 7F3K-9QXM-2B8D. Try again.",
        error.PortTaken => "Another program uses the port of the network. Close it and try again.",
        error.NoMidi => "Without MIDI devices, macOS gives no clock to share.",
        error.NoNetwork => "Turn on NETWORK first.",
        error.TooManyDevices => "32 devices are remembered already. Let go of one of them.",
        error.TooManyControllers => "Four controllers at once is the most on the network.",
        else => style.print(&ui.nearby.words, "It did not work ({s}).", .{@errorName(e)}),
    };
}
/// What controllers ask for, and what they get to see. True if anything came.
pub fn hear(ui: *Ui, s: *Session) bool {
    const n = ui.near orelse return false;
    if (!n.hear(s, ui.view_locked)) return false;
    // Once it rests, it is one step that can be undone.
    ui.map.moved = Midi.now();
    return true;
}
pub fn scroll(ui: *Ui, by: i32) void {
    ui.nearby.under += by;
}

/// What the radio has to say, if it is not simply on.
fn radio(n: *const Near) struct { []const u8, u32 } {
    return switch (n.bluetooth.power) {
        .unused => .{ "SEARCH looks for instruments and controllers. macOS asks for permission once.", style.dim },
        .waiting => .{ "Waiting for Bluetooth.", style.dim },
        .on => if (n.bluetooth.scanning) .{ "Searching for a minute. Put the device into pairing mode.", style.teal } else .{ "Bluetooth is on.", style.dim },
        .off => .{ "Bluetooth is off. Turn it on in Control Center.", style.cv },
        .forbidden => .{ "Allow Symbiosis under System Settings, Privacy & Security, Bluetooth.", style.red },
        .missing => .{ "This Mac has no Bluetooth LE.", style.dim },
        .bare => .{ "Bluetooth needs Symbiosis.app. Build it with zig build and open it from zig-out.", style.cv },
    };
}
pub fn draw(ui: *Ui) void {
    const g = &ui.screen;
    const d = ui.setupArea();
    const a = Area{ .x = d.x, .y = d.y + top, .w = d.w, .h = d.h - top };
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    g.rect(a.x, a.y, a.w, head, style.panel);
    g.rect(a.x, a.y + head - 1, a.w, 1, style.edge);
    ui.small(a.x + a.w - 76, a.y + 6, 60, 22, "CLOSE", style.dim, false, .{ .nearby = .close });
    const x = a.x + 16;
    const n = ui.near orelse return g.text(.body, x, a.y + 12, style.dim, "Nothing can be reached from here.");
    const w = a.w - 106;
    ui.small(x, a.y + 6, 82, 22, "SEARCH", style.audio, n.bluetooth.scanning, .{ .nearby = .scan });
    const says, const ink = radio(n);
    g.text(.small, x + 92, a.y + 12, ink, style.fit(says, style.small(w - 92)));
    ui.small(x, a.y + 33, 82, 22, "NETWORK", style.teal, n.network != null, .{ .nearby = .network });
    var buf: [120]u8 = undefined;
    if (n.network) |net| {
        ui.small(x + 90, a.y + 33, 82, 22, "LEAD", style.cv, n.leads, .{ .nearby = .lead });
        const st = net.status();
        const text = if (n.leads) style.print(&buf, "Code {s}. {d} follow this song.", .{ control.Seal.show(n.ownCode()), st.followers }) else switch (st.leader) {
            .none => "LEAD gives the clock of this song to other computers.",
            .seeking => "Waiting for the computer that leads.",
            .wrong => "The code is not the one that the leader shows. Press CODE.",
            .locked => style.print(&buf, "Following. The way there and back takes {d:.1} ms.", .{@as(f32, @floatFromInt(st.trip)) / 1000}),
        };
        g.text(.small, x + 182, a.y + 39, if (n.leads or st.leader == .locked) style.teal else if (st.leader == .seeking or st.leader == .wrong) style.cv else style.dim, style.fit(text, style.small(a.w - 200)));
    } else g.text(.small, x + 92, a.y + 39, style.dim, style.fit("Finds tablets, controllers and other computers over Ethernet, Wi-Fi and USB.", style.small(a.w - 110)));

    const list = Area{ .x = a.x, .y = a.y + head, .w = a.w, .h = a.h - head };
    var room: [Near.most_rows]Near.Row = undefined;
    const rows = n.rows(&room);
    if (rows.len == 0) return g.center(.body, a.x + @divTrunc(a.w, 2), list.y + @divTrunc(list.h, 2), style.dim, "Nothing found yet.", 0);
    const tall = @as(i32, @intCast(rows.len)) * line + 8;
    ui.nearby.under = std.math.clamp(ui.nearby.under, 0, @max(0, tall - list.h));
    ui.within(list);
    defer ui.whole();
    for (rows, 0..) |*r, i| row(ui, r, .{ .x = x, .y = list.y + 4 + @as(i32, @intCast(i)) * line - ui.nearby.under, .w = a.w - 32, .h = line - 3 });
    if (tall > list.h) {
        const long = @divTrunc(list.h * list.h, tall);
        g.rect(a.x + a.w - 5, list.y + @divTrunc((list.h - long) * ui.nearby.under, tall - list.h), 3, long, style.edge);
    }
}
fn row(ui: *Ui, r: *const Near.Row, a: Area) void {
    const g = &ui.screen;
    g.rect(a.x, a.y, a.w, a.h, style.panel);
    const lit = r.state == .connected or r.followed;
    Ui.Ports.dot(g, a.x + 11, a.y + 12, lit or r.state == .connecting, if (lit) style.teal else style.cv);
    // The columns stay in line, whatever a row can do.
    var at = a.x + a.w - 92;
    const usable = r.key == .bluetooth or r.control or r.state == .away;
    if (usable) {
        ui.small(at, a.y + 3, 88, 18, switch (r.state) {
            .found => "CONNECT",
            .connecting, .locked => "CANCEL",
            .away => "FORGET",
            .connected, .newer => "DISCONNECT",
        }, if (r.state == .found) style.teal else style.dim, r.state == .connected, .{ .nearby = .{ .connect = r.key } });
    }
    if (r.leads or r.followed) {
        if (usable) at -= 92;
        ui.small(at, a.y + 3, 88, 18, "FOLLOW", style.cv, r.followed, .{ .nearby = .{ .follow = r.key.network } });
    }
    const code_for: ?u64 = if (ui.typing == .pair and r.key == .network and ui.typing.pair == r.key.network) ui.typing.pair else null;
    if (r.state == .locked or r.wrong and r.leads) {
        at -= 92;
        ui.small(at, a.y + 3, 88, 18, "CODE", style.teal, code_for != null, .{ .nearby = .{ .code = r.key.network } });
    }
    var buf: [64]u8 = undefined;
    const where = switch (r.key) {
        .bluetooth => if (r.strength != 0) style.print(&buf, "BLUETOOTH {d} dBm", .{r.strength}) else "BLUETOOTH",
        .network => if (r.cable) "USB CABLE" else if (r.state == .away) "NETWORK" else style.print(&buf, "{d}.{d}.{d}.{d}", .{ r.ip[0], r.ip[1], r.ip[2], r.ip[3] }),
    };
    const what: []const u8 = switch (r.state) {
        .away => "NOT HERE",
        .connecting => "CONNECTING",
        .locked => if (r.wrong) "WRONG CODE" else "NEEDS ITS CODE",
        .found => if (r.wrong) "WRONG CODE" else if (r.apart) "MIDI: OPEN AUDIO MIDI SETUP" else if (r.control and r.midi) "CONTROL + MIDI" else if (r.control) "CONTROL" else if (r.midi) "MIDI" else if (r.key == .network) "SYMBIOSIS" else "",
        .newer => "NEEDS A NEWER SYMBIOSIS",
        else => if (r.apart) "MIDI: OPEN AUDIO MIDI SETUP" else if (r.control and r.midi) "CONTROL + MIDI" else if (r.control) "CONTROL" else if (r.midi) "MIDI" else if (r.key == .network) "SYMBIOSIS" else "",
    };
    const wide = a.w > 700;
    if (wide) {
        at -= 128;
        g.text(.small, at, a.y + 8, style.dim, where);
    }
    at -= 176;
    if (code_for != null) {
        g.text(.body, at, a.y + 5, style.bright, style.print(&buf, "{s}_", .{style.fit(ui.text.text(), style.body(160))}));
    } else g.text(.small, at, a.y + 8, if (r.state == .newer or r.apart or r.wrong) style.cv else if (lit) style.teal else style.dim, what);
    g.text(.body, a.x + 22, a.y + 5, if (r.state == .away) style.dim else style.bright, style.fit(if (r.name.len > 0) r.name.text() else "Without a name", style.body(at - a.x - 30)));
}
