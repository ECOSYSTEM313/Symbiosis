//! WING in MCU mode controls Symbiosis strips. No desk mix or audio
//! routing commands are issued on this page. Motor feedback is optional.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Midi = @import("../midi.zig");
const Console = @import("console.zig");
const Screen = @import("../screen.zig");
const USB = @import("../wing_usb.zig");
const Daw = @import("../wing_daw.zig");
const Label = @import("../../rack/label.zig");
const grid = @import("grid.zig");
const style = @import("style.zig");
const Self = @This();
const fmt = style.print;
const ink = 0xe7eced;
const dim = 0x9caebc;
const night = 0x11171e;
const surface = 0x19232d;
const teal = 0x66e1c9;
const sky = 0x81bdfb;
const gold = 0xf2bb75;
const red = 0xff8187;
const roles = [_]USB.Role{ .daw1, .daw2, .daw3, .control };

pub const Action = union(enum) {
    count: u8,
    start,
    stop,
    feedback,
    cancel,
    view: u8,
};
count: u8 = 1,
view: u8 = 0,
confirm: ?u64 = null,

pub fn resign(p: *Self) void {
    p.confirm = null;
}
fn ready(m: ?*const Midi) u8 {
    var n: u8 = 0;
    for (roles[0..3]) |role| {
        _ = USB.Pair.find(m orelse return 0, role) orelse break;
        n += 1;
    }
    return n;
}
fn enable(c: *Console, ui: *Ui, s: *Session, n: u8, feedback: bool) void {
    Daw.enable(ui, s, n, feedback) catch |err| {
        c.say("{s}", .{switch (err) {
            error.PortBusy => @as([]const u8, "Free the DAW port in MIDI Devices. Check its surface and output NOTES, LIGHTS, CLOCK and MTC."),
            error.NoSuchPort => "Check the WING USB connection and select only the available MCU units.",
            else => "Could not open the DAW surface.",
        }});
        return;
    };
    c.say("{s}", .{if (feedback) @as([]const u8, "Feedback on. Motor faders and displays follow Symbiosis.") else "Input only. WING controls Symbiosis without receiving feedback."});
}
pub fn press(p: *Self, c: *Console, ui: *Ui, s: *Session, act: Action) void {
    const pending = p.confirm;
    p.confirm = null;
    const state = Daw.status(ui);
    switch (act) {
        .count => |n| {
            if (state.count != 0 or n == 0 or n > ready(ui.midi)) return;
            p.count = n;
            p.view = 0;
        },
        .view => |i| if (i < state.count) {
            p.view = i;
        },
        .start => if (state.count == 0) enable(c, ui, s, p.count, false),
        .stop => {
            Daw.disable(ui, s);
            p.view = 0;
            c.say("WING DAW control off. Audio and desk routing are unchanged.", .{});
        },
        .cancel => {},
        .feedback => {
            if (state.count == 0) return;
            if (state.feedback) return enable(c, ui, s, state.count, false);
            if (pending != null and pending.? == ui.surfaces.wing.since) return enable(c, ui, s, state.count, true);
            p.confirm = ui.surfaces.wing.since;
            c.say("Keep hands clear. CONFIRM MOTORS sends current Symbiosis levels, names and lamps to the selected DAW ports.", .{});
        },
    }
}
fn button(c: *Console, g: *Screen, x: i32, y: i32, w: i32, title: []const u8, color: u32, on: bool, act: ?Action) void {
    c.button(g, x, y, w, title, color, on, if (act) |a| .{ .usb = a } else null);
}

pub fn draw(p: *Self, c: *Console, g: *Screen, ui: *Ui, s: *const Session) void {
    const st = Daw.status(ui);
    const active = st.count != 0;
    const available = ready(ui.midi);
    if (active) p.count = st.count else {
        p.confirm = null;
        p.count = @min(p.count, @max(1, available));
    }
    if (p.view >= st.count) p.view = 0;
    var buf: [126]u8 = undefined;
    g.rect(24, 147, 520, 323, surface);
    g.spaced(.body, 44, 166, teal, "USB MIDI PORTS", 1);
    g.text(.small, 44, 204, dim, "FUNCTION");
    g.text(.small, 186, 204, dim, "MATCHED INPUT AND OUTPUT");
    g.text(.small, 450, 204, dim, "STATE");
    for (roles, [_][]const u8{ "DAW 1   MCU", "DAW 2   EXT 1", "DAW 3   EXT 2", "MIDI CONTROL" }, 0..) |role, label, i| {
        const y = 226 + @as(i32, @intCast(i)) * 41;
        const pair = if (ui.midi) |m| USB.Pair.find(m, role) else null;
        const color: u32 = if (i == 3) sky else teal;
        g.rect(44, y, 480, 35, night);
        g.text(.small, 54, y + 12, if (pair != null) color else dim, label);
        g.text(.body, 186, y + 10, ink, if (pair) |v| style.fit(ui.midi.?.slots.getPtrConst(.in).items[v.input].name.text(), style.body(248)) else "—");
        g.text(.small, 450, y + 12, if (pair != null) color else dim, if (pair == null) "—" else if (i == 3) "SEPARATE" else if (i < st.count) "ACTIVE" else "READY");
    }
    g.text(.small, 44, 402, if (available == 0) gold else dim, if (available == 0) "Connect one WING to the computer using the rear USB-B port." else "The general MIDI port stays separate from DAW control.");
    g.text(.small, 44, 431, dim, "Full WING uses ports 1–3. Rack and Compact use port 1.");

    g.rect(560, 147, 536, 323, surface);
    g.spaced(.body, 580, 166, teal, "DAW CONTROL", 1);
    g.text(.small, 910, 169, if (active) teal else dim, if (!active) "OFF" else if (st.feedback) "FEEDBACK ON" else "INPUT ONLY");
    g.text(.small, 580, 207, ink, "On WING, choose SETUP / DAW. Enable USB and MCU emulation.");
    g.text(.small, 580, 231, dim, "Match the number of strips below and switch on DAW mode.");
    for ([_][]const u8{ "8    MCU", "16    MCU + 1", "24    MCU + 2" }, 1..) |label, i| {
        const n: u8 = @intCast(i);
        button(c, g, 580 + @as(i32, n - 1) * 168, 264, 158, label, sky, n == p.count and n <= available, if (!active and n <= available) .{ .count = n } else null);
    }
    button(c, g, 580, 315, 243, if (active) "STOP DAW CONTROL" else "ENABLE INPUT", if (active) red else teal, false, if (active) .stop else if (available >= p.count) .start else null);
    button(c, g, 833, 315, 243, if (st.feedback) "FEEDBACK OFF" else if (p.confirm != null) "CONFIRM MOTORS" else "ENABLE FEEDBACK", gold, p.confirm != null, if (active) .feedback else null);
    if (p.confirm != null) {
        g.text(.body, 580, 373, gold, "Motor faders may move immediately.");
        g.text(.small, 580, 417, ink, "Clear the surface before confirming.");
        button(c, g, 952, 405, 124, "CANCEL", dim, false, .cancel);
    } else {
        g.text(.small, 580, 374, if (st.feedback) gold else dim, "Feedback drives motor faders, lamps and strip displays.");
        g.text(.small, 580, 403, dim, "Use BANK and CHANNEL to move across your session.");
        g.text(.small, 580, 432, dim, "A USB disconnect ends control. Enable again after reconnecting.");
    }

    g.rect(24, 486, 1072, 176, surface);
    const first = st.first + @as(usize, p.view) * 8;
    g.spaced(.body, 44, 505, ink, if (active) "SYMBIOSIS TRACKS" else "TRACK PREVIEW", 1);
    g.text(.small, 254, 508, dim, if (active) "Select a unit to inspect its eight tracks." else "Select, mute, solo, level, pan and transport follow the MCU mapping.");
    if (active) for (0..st.count) |i| {
        const n: u8 = @intCast(i);
        button(c, g, 693 + @as(i32, n) * 129, 497, 123, fmt(&buf, "DAW {d}", .{n + 1}), sky, n == p.view, .{ .view = n });
    };
    var visible: usize = 0;
    var col: i32 = 0;
    for (s.strips.items, 0..) |*strip, i| {
        if (Session.Groups.hidden(s, i)) continue;
        visible += 1;
        if (visible < first) continue;
        if (col == 8) break;
        const x = 44 + col * 130;
        const channel = strip.channel;
        const muted = channel.nearest(2) != 0;
        const color = if (muted) red else grid.colorAt(s, i);
        const level = std.math.clamp(channel.shareAt(0, channel.heard(0)), 0, 1);
        var name: [Label.room + 8]u8 = undefined;
        g.rect(x, 542, 122, 99, night);
        g.rect(x, 542, 122, 3, color);
        g.text(.small, x + 10, 557, color, fmt(&buf, "{d:0>2}", .{visible}));
        if (muted or channel.nearest(3) != 0) g.text(.small, x + 72, 557, if (muted) red else gold, if (muted) "MUTE" else "SOLO");
        g.text(.body, x + 10, 583, if (i == s.open.strip) teal else ink, style.fit(s.title(i, &name), style.body(102)));
        g.rect(x + 10, 616, 102, 6, surface);
        g.rect(x + 10, 616, @intFromFloat(level * 102), 6, color);
        col += 1;
    }
    while (col < 8) : (col += 1) {
        const x = 44 + col * 130;
        g.rect(x, 542, 122, 99, night);
        g.center(.body, x + 61, 592, dim, "—", 0);
    }
}

test "WING panel requires motor confirmation and preserves the chosen bank" {
    const b = try @import("surfaces_tests.zig").Bench.init(&.{ "WING 1", "WING 2", "WING 3", "WING 4" });
    defer b.deinit();
    const s = b.t.s;
    const ui = b.t.ui;
    for (0..24) |_| _ = try s.addTrack(.midi);
    var c = Console{};
    defer c.close(ui);
    const p = &c.usb;
    p.press(&c, ui, s, .{ .count = 2 });
    p.press(&c, ui, s, .start);
    b.hit(1, 0x90, 47);
    try std.testing.expectEqual(9, Daw.status(ui).first);
    p.press(&c, ui, s, .feedback);
    try std.testing.expect(p.confirm != null and !Daw.status(ui).feedback);
    p.resign();
    p.press(&c, ui, s, .feedback);
    try std.testing.expect(!Daw.status(ui).feedback and b.m.lights.empty());
    p.press(&c, ui, s, .feedback);
    try std.testing.expect(Daw.status(ui).feedback);
    try std.testing.expectEqual(9, Daw.status(ui).first);
    b.tick();
    try std.testing.expect(b.count.* > 0);
    p.press(&c, ui, s, .feedback);
    try std.testing.expect(!Daw.status(ui).feedback);
    b.tick();
    try std.testing.expectEqual(0, b.count.*);
    p.press(&c, ui, s, .stop);
    try std.testing.expectEqual(0, Daw.status(ui).count);
}

test "WING USB DAW replays MCU input and feedback through the console with reversed port order" {
    const b = try @import("surfaces_tests.zig").Bench.init(&.{});
    defer b.deinit();
    const ui = b.t.ui;
    const s = b.t.s;
    const expect = std.testing.expect;
    const equal = std.testing.expectEqual;
    var c = Console{};
    defer c.close(ui);
    // The input slot number must never be used as the feedback destination.
    const general = "WING-Compact Port 2";
    const daw = "WING-Compact Port 1";
    b.m.settle(.in, &.{
        .{ .endpoint = 11, .unique = 11, .name = .from(general) },
        .{ .endpoint = 12, .unique = 12, .name = .from(daw) },
    });
    b.m.settle(.out, &.{
        .{ .endpoint = 51, .unique = 51, .name = .from(daw) },
        .{ .endpoint = 52, .unique = 52, .name = .from(general) },
    });
    b.m.tell();
    b.tick();
    try c.clickTest(b.t, .{ .page = .usb });
    // A pre-existing LIGHTS route could independently echo a mapped bend.
    // Neither input-only assignment nor disconnect may change that setting.
    b.m.flip(.out, 1, .remote);
    try c.clickTest(b.t, .{ .usb = .start });
    try equal(0, Daw.status(ui).count);
    try expect(b.m.slots.getPtr(.out).items[1].use.remote);
    b.m.flip(.out, 1, .remote);
    try c.clickTest(b.t, .{ .usb = .start });
    try equal(1, Daw.status(ui).count);
    const channel = s.strips.items[0].channel;
    channel.set(1, 0);
    // Play, explicit Note Off, then a complete strip gesture in one packet.
    s.engine.perform(false);
    b.say(2, &.{ 0x90, 94, 127, 0x80, 94, 64 });
    try expect(s.engine.playing.load(.acquire));
    b.say(2, &.{
        0x90, 24, 127, 0x80, 24, 0,  0xb0, 16, 5,   0xe0, 77, 32,
        0x90, 16, 127, 0x90, 16, 0,  0x90, 8,  127, 0x80, 8,  0,
        0x90, 93, 127, 0x80, 93, 64,
    });
    try expect(!s.engine.playing.load(.acquire));
    try expect(channel.nearest(1) > 0);
    try std.testing.expectApproxEqAbs(@as(f32, 32 * 128 + 77) / 16383, channel.shareAt(0, channel.heard(0)), 0.01);
    try equal(1, channel.nearest(2));
    try equal(1, channel.nearest(3));
    try expect(b.count.* == 0 and b.long.items.len == 0);
    try c.clickTest(b.t, .{ .usb = .feedback });
    try c.clickTest(b.t, .{ .usb = .feedback });
    b.settle();
    try equal(127, b.lamps[1][0x90][16]);
    try equal(127, b.lamps[1][0x90][8]);
    try equal(null, b.lamps[2][0x90][16]);
    try expect(b.long.items.len != 0);
    try c.clickTest(b.t, .{ .usb = .stop });
    try equal(0, Daw.status(ui).count);
    try expect(b.m.lights.empty());
}

test "WING refuses ambiguous numbered duplicates and drops active feedback when a second desk appears" {
    const b = try @import("surfaces_tests.zig").Bench.init(&.{"WING 1"});
    defer b.deinit();
    const ui = b.t.ui;
    const s = b.t.s;
    try Daw.enable(ui, s, 1, true);
    b.settle();
    // Let Midi.settle assign the actual duplicate suffixes. A single
    // ambiguous direction is enough to make the entire pair unsafe.
    const duplicate = [_]Midi.Found{
        .{ .endpoint = 50, .unique = 50, .name = .from("WING 1") },
        .{ .endpoint = 59, .unique = 59, .name = .from("WING 1") },
    };
    b.m.settle(.out, &duplicate);
    b.m.tell();
    b.hit(1, 0x90, 16);
    try std.testing.expectEqual(0, s.strips.items[0].channel.nearest(2));
    try std.testing.expectEqual(0, Daw.status(ui).count);
    try std.testing.expect(ui.surfaces.live[1] == null and b.m.lights.empty());
    try std.testing.expectError(error.NoSuchPort, Daw.enable(ui, s, 1, true));
    b.plug(&.{"WING 1"});
    b.tick();
    try std.testing.expectEqual(0, Daw.status(ui).count);
    try Daw.enable(ui, s, 1, false);
    try std.testing.expect(!Daw.status(ui).feedback);
}
