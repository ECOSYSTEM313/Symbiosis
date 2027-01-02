//! SH-4d setup in Settings. Selecting each side is explicit. Opening this
//! page never changes the clock, sends MIDI or enables the microphone.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Interface = @import("../interface.zig");
const Sh = @import("../sh4d.zig");
const style = @import("style.zig");
const Console = @import("console.zig");
const Module = @import("../../rack/module.zig");

pub const Press = union(enum) {
    choose: Interface.Side,
    audio: u6,
    channel: struct { part: u3, up: bool },
    map,
    learn: u3,
    open: u3,
};

fn device(ui: *const Ui) ?*const Interface.Device {
    const x = ui.interface orelse return null;
    var found: ?*const Interface.Device = null;
    for (x.devices[0..x.count]) |*d| {
        if (!Sh.main(d.name.text()) or d.uid.len == 0) continue;
        if (found != null) return null;
        found = d;
    }
    return found;
}

fn ready(ui: *const Ui, d: *const Interface.Device, side: Interface.Side) bool {
    const x = ui.interface orelse return false;
    if (!x.wish.uid[@backingInt(side)].is(&d.uid)) return false;
    if (side == .out) return x.state == .open and x.now != null and x.now.?.id == d.id and x.wish.main == 0;
    const mic = ui.input orelse return false;
    const setup = mic.found orelse return false;
    return x.group == null and !mic.away and mic.wish == d.id and setup.device == d.id and mic.channels() != 0;
}

pub fn inputReady(ui: *const Ui) bool {
    return ready(ui, device(ui) orelse return false, .in);
}

fn choose(ui: *Ui, s: *Session, side: Interface.Side) void {
    const d = device(ui) orelse {
        ui.status = "Connect one SH-4d audio interface and check its USB driver.";
        return;
    };
    if ((if (side == .in) d.ins else d.outs) < 2) {
        ui.status = "This device has no stereo pair on that side.";
        return;
    }
    const x = ui.interface.?;
    if (side == .in and x.group != null) {
        ui.status = "Release the merged inputs in Studio Consoles before switching to the SH-4d.";
        return;
    }
    if (x.cv.armed != 0) {
        ui.status = "Disarm CV outputs before changing the interface.";
        return;
    }
    const id = d.id;
    Ui.Preferences.selectDevice(ui, s, side, id);
    if (side == .in) {
        ui.status = "SH-4d selected for input. Add the mix or individual parts below.";
    } else {
        if (x.wish.main != 0) x.choosePair(false, 0);
        ui.status = switch (x.state) {
            .open => "Stereo master on SH-4d 1/2. Leave USB In to MFX off to avoid loopback.",
            .turning => "Waiting for the SH-4d sample rate.",
            else => "SH-4d playback unavailable. Check Audio settings.",
        };
    }
}

fn audio(ui: *Ui, s: *Session, mask: u6) !void {
    const d = device(ui) orelse return error.NoSuchPort;
    if (!ready(ui, d, .in)) return error.NoSuchPort;
    const last = @as(usize, 6 - @clz(mask)) * 2;
    if (last > d.ins or last > ui.input.?.channels()) return error.NotEnoughInputs;
    try s.history.mark(s);
    const before = s.strips.items.len;
    const first = try Sh.audio(s, mask);
    ui.select(s, first);
    ui.mark(s);
    ui.status = if (before == s.strips.items.len) "Selected the existing SH-4d audio track." else "Stereo tracks added. Arm the tracks to record. Monitoring starts off.";
}

fn map(ui: *Ui, s: *Session) !void {
    const m = ui.midi orelse return error.NoSuchPort;
    const from = Sh.port(m, .in) orelse return error.NoSuchPort;
    const to = Sh.port(m, .out) orelse return error.NoSuchPort;
    const src = &m.slots.getPtr(.in).items[from];
    try s.history.mark(s);
    const first = try Sh.map(s, src, &m.slots.getPtr(.out).items[to], ui.preferences.sh_channels);
    if (!src.use.remote) m.flip(.in, from, .remote);
    m.outs(&s.goals);
    _ = m.claim(Session.Pigeons.tend(s));
    Ui.Map.tick(ui, s, m);
    ui.select(s, first);
    ui.mark(s);
    ui.status = if (src.use.notes) "Five tracks mapped. OPEN a part to edit. MIDI Control starts disarmed and Hardware Synth starts muted." else "Knobs mapped. Enable NOTES for the SH-4d input in MIDI settings to record the keys.";
}

fn issue(ui: *Ui, err: anyerror) void {
    ui.status = switch (err) {
        error.NoSuchPort => "Check the main SH-4d ports. For audio, click USE INPUT and wait for the device.",
        error.NotEnoughInputs => "This pair needs the Roland driver. Set USB Driver to VENDOR and restart the SH-4d.",
        error.DuplicateChannel => "Select a different MIDI channel for each part.",
        error.AlreadyConnected => "This project already routes notes to one of these SH-4d channels. Use OPEN or MIDI LEARN.",
        error.MapFull => "The complete setup needs room for 112 MIDI mappings.",
        else => return ui.say(err),
    };
}

pub fn press(ui: *Ui, s: *Session, action: Press) void {
    if (ui.preferences.current != .sh4d or ui.view_locked) return;
    const channels = &ui.preferences.sh_channels;
    switch (action) {
        .channel => |a| {
            if (a.part >= channels.len) return;
            if (a.up) channels[a.part] +%= 1 else channels[a.part] -%= 1;
            ui.status = "Channels apply to new tracks and MIDI Learn. Set existing devices in the rack.";
        },
        .learn => |part| {
            const m = ui.midi orelse return issue(ui, error.NoSuchPort);
            const port = Sh.port(m, .in) orelse return issue(ui, error.NoSuchPort);
            if (part >= channels.len) return;
            if (Sh.instrument(s, channels[part])) |p| {
                if (s.stripOf(p.id)) |i| ui.select(s, i);
            }
            Ui.Preferences.show(ui, s, .midi);
            Ui.Discovery.press(ui, s, .{ .open = port });
            const x = &ui.discovery;
            x.opt.channel = channels[part];
            x.opt.mode = if (part == 4) .notes else .factory;
            if (part == 4) x.opt.profile = @import("../midi_profiles.zig").match("SH-4d Rhythm");
            ui.draw(s);
        },
        .open => |part| {
            if (part >= channels.len) return;
            const p = Sh.instrument(s, channels[part]) orelse return;
            @import("widget.zig").open(ui, s, p.id);
        },
        else => {
            if (!Console.canChange(ui, s)) {
                ui.status = "Stop playback and finish recording or preview before changing hardware routes.";
                return;
            }
            switch (action) {
                .choose => |side| choose(ui, s, side),
                .audio => |mask| audio(ui, s, mask) catch |err| issue(ui, err),
                .map => map(ui, s) catch |err| issue(ui, err),
                else => unreachable,
            }
        },
    }
}

fn button(ui: *Ui, x: i32, y: i32, w: i32, label: []const u8, color: u32, lit: bool, action: Press) void {
    ui.small(x, y, w, 26, label, color, lit, .{ .preferences = .{ .sh4d = action } });
}

fn bars(ui: *Ui, k: usize, left: i32, y: i32, width: i32) void {
    const g = &ui.screen;
    for (0..2) |c| {
        const at = y + @as(i32, @intCast(c)) * 7;
        g.rect(left, at, width, 4, style.edge);
        const v = ui.wires.loud[k * 2 + c];
        if (v > 0 and std.math.isFinite(v)) {
            const lit: i32 = @intFromFloat(@sqrt(@min(1, v)) * @as(f32, @floatFromInt(width)));
            g.rect(left, at, lit, 4, if (v >= 1) style.red else style.teal);
        }
    }
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const w = @divTrunc(g.w - 56, 2);
    const l = 20;
    const r = l + w + 16;
    const panel_h = @min(550, g.h - 160);
    const stride = @divTrunc(panel_h - 256, 6);
    const after = 256 + 6 * stride;
    const d = device(ui);
    const input = if (d) |dev| ready(ui, dev, .in) else false;
    const out = if (d) |dev| ready(ui, dev, .out) else false;
    const from = if (ui.midi) |m| Sh.port(m, .in) else null;
    const to = if (ui.midi) |m| Sh.port(m, .out) else null;
    const online = from != null and to != null;
    const violet = style.lanes[2];
    var buf: [120]u8 = undefined;
    ui.small(g.w - 202, 60, 182, 26, "QUICK REFERENCE", style.teal, false, .{ .help_card = .sh4d });
    for ([_]i32{ l, r }) |x| g.rect(x, 116, w, panel_h, style.deep);
    g.text(.body, l + 15, 132, style.audio, "SH-4d    /    USB AUDIO");
    g.text(.body, r + 15, 132, violet, "SH-4d    /    MIDI PARTS");
    const stats = if (d) |dev| style.print(&buf, "{d} IN    {d} OUT     {d:.1} kHz", .{ dev.ins, dev.outs, dev.rate / 1000 }) else "CONNECT ONE SH-4d";
    g.text(.small, l + w - 203, 134, if (d != null) style.teal else style.dim, stats);
    g.text(.small, r + w - 203, 134, if (online) style.teal else style.dim, if (online) "MAIN MIDI PORT ONLINE" else "CONNECT MAIN MIDI PORTS");
    const half = @divTrunc(w - 40, 2);
    button(ui, l + 15, 164, half, if (input) "INPUT SELECTED" else "USE INPUT", style.audio, input, .{ .choose = .in });
    button(ui, l + 25 + half, 164, half, if (out) "OUTPUT 1/2" else "USE OUTPUT", style.teal, out, .{ .choose = .out });
    button(ui, r + 15, 164, half, "MAP 5 PARTS", if (online) violet else style.dim, false, .map);
    button(ui, r + 25 + half, 164, half, "MIDI LEARN", style.teal, false, .{ .learn = 0 });
    g.text(.small, l + 15, 202, style.cv, "Set USB In to MFX to OFF before stereo playback.");
    g.text(.small, r + 15, 202, style.dim, "Set Tx CC on and USB-MIDI Thru off. Match the channels below.");
    g.text(.small, l + 15, 232, style.dim, "SOURCE");
    g.text(.small, l + 132, 232, style.dim, "USB IN");
    g.text(.small, l + 213, 232, style.dim, "LEVEL");
    g.text(.small, r + 15, 232, style.dim, "SOURCE");
    g.text(.small, r + 123, 232, style.dim, "CHANNEL");
    g.text(.small, r + w - 195, 232, style.dim, "RACK  /  LEARN");
    for (Sh.pairs, 0..) |pair, i| {
        const y = 250 + @as(i32, @intCast(i)) * stride;
        const available = input and d.?.ins >= 2 * (i + 1);
        const mapped = Sh.audioTrack(s, i) != null;
        g.rect(l + 8, y, w - 16, stride - 3, style.panel);
        g.text(.body, l + 15, y + 9, if (available) style.bright else style.dim, if (i == 0) "Mix" else Sh.parts[i - 1]);
        g.text(.body, l + 132, y + 9, style.audio, pair);
        if (available) bars(ui, i, l + 213, y + 12, w - 342);
        button(ui, l + w - 112, y + 4, 96, if (mapped) "SELECT" else "+ TRACK", if (!available) style.dim else style.audio, mapped and available, .{ .audio = @as(u6, 1) << @intCast(i) });
    }
    for (Sh.parts, 0..) |part, i| {
        const y = 250 + @as(i32, @intCast(i)) * stride;
        const ch = ui.preferences.sh_channels[i];
        g.rect(r + 8, y, w - 16, stride - 3, style.panel);
        g.text(.body, r + 15, y + 9, style.bright, part);
        inline for (.{ false, true }) |up| button(ui, r + (if (up) @as(i32, 187) else 117), y + 4, 30, if (up) "+" else "-", style.bright, false, .{ .channel = .{ .part = @intCast(i), .up = up } });
        g.center(.body, r + 167, y + 17, violet, style.print(&buf, "{d}", .{@as(u5, ch) + 1}), 0);
        if (Sh.instrument(s, ch) != null) button(ui, r + w - 195, y + 4, 80, "OPEN", violet, true, .{ .open = @intCast(i) }) else g.text(.small, r + w - 191, y + 12, style.dim, if (i == 4) "DRUMS" else "28 CC");
        button(ui, r + w - 106, y + 4, 90, if (i == 4) "NOTES" else "BANKS", style.teal, false, .{ .learn = @intCast(i) });
    }
    g.text(.small, r + 15, 260 + 5 * stride, style.dim, "Channel changes apply to new mappings.");
    button(ui, l + 15, after, half, "+ MIX", style.audio, false, .{ .audio = 1 });
    button(ui, l + 25 + half, after, half, "+ PARTS", style.audio, false, .{ .audio = 62 });
    g.text(.small, l + 15, after + 43, style.bright, "Arm tracks in Session. Monitoring starts off.");
    g.text(.small, l + 15, after + 63, style.dim, "Use the Roland VENDOR driver to see all six pairs.");
    g.text(.small, l + 15, after + 83, style.dim, "MIX IN stays local to the synth.");
    g.text(.small, r + 15, after + 9, violet, "FILTER     AMP     LFO     OSCILLATOR");
    g.text(.small, r + 15, after + 43, style.bright, "Check the values before arming each MIDI Control device.");
    g.text(.small, r + 15, after + 63, style.dim, "Unmute Hardware Synth to send notes to that part.");
    g.text(.small, r + 15, after + 83, style.dim, "The separate SH-4d CTRL port stays free.");
}
