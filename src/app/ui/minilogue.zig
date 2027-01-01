//! minilogue xd setup. Browsing, mapping and inspecting a track are
//! independent of oscillator installation and of selecting a live USER slot.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Midi = @import("../midi.zig");
const Xd = @import("../minilogue.zig");
const style = @import("style.zig");
const Widget = @import("widget.zig");
const Console = @import("console.zig");
const amber = 0xffac5e;

pub const Press = union(enum) { channel: bool, slot: bool, widget, learn, select, file: Xd.Action };

pub fn soleTarget(m: *const Midi) bool {
    if (Xd.port(m, .in) == null or Xd.port(m, .out) == null) return false;
    for (std.enums.values(Midi.Side)) |side| {
        const slots = m.slots.getPtrConst(side);
        for (slots.items[0..slots.count]) |*slot| {
            if (slot.endpoint == 0) continue;
            const label = slot.name.text();
            for ([_][]const u8{ "prologue", "NTS-1", "NTS-3", "drumlogue", "Nu:Tekt" }) |other| {
                if (std.ascii.findIgnoreCase(label, other) != null) return false;
            }
        }
    }
    return true;
}

pub fn press(ui: *Ui, s: *Session, action: Press) void {
    const settings = &ui.preferences;
    if (settings.current != .xd) return;
    const ch = settings.xd_channel;
    ui.status = "";
    switch (action) {
        .channel => |up| settings.xd_channel = if (up) ch +% 1 else ch -% 1,
        .slot => |up| settings.xd_slot = if (up) settings.xd_slot +% 1 else settings.xd_slot -% 1,
        .widget => {
            if (Xd.existing(s, ch)) |p| {
                Widget.open(ui, s, p.id);
                ui.status = "Opened the existing minilogue xd route. Use EDIT to customize its mapping.";
                return;
            }
            const m = ui.midi orelse return;
            var d = Xd.panel(m, ch) catch {
                ui.status = "Connect one minilogue xd with both KBD/KNOB and SOUND ports.";
                return;
            };
            Xd.setVoice(&d, settings.xd_slot);
            if (!Console.canChange(ui, s)) {
                ui.status = "Stop playback and recording before adding a track.";
                return;
            }
            Widget.install(ui, s, &d, s.open.strip) catch |err| return ui.say(err);
        },
        .learn => {
            Ui.Discovery.profilePage(ui, s, Xd.profile());
            ui.discovery.opt.channel = ch;
            ui.draw(s);
        },
        .file => |which| {
            if ((which == .reveal or which == .upload) and Xd.resource(settings.xd_slot) == null) {
                ui.status = "Choose a library oscillator from USER 2 to 15.";
                return;
            }
            if (which == .upload) {
                if (!Console.canChange(ui, s) or s.engine.playing.load(.acquire) or s.recording()) {
                    ui.status = "Stop the transport before loading an oscillator.";
                    return;
                }
                if (ui.midi == null or !soleTarget(ui.midi.?)) {
                    ui.status = "Connect just one minilogue xd and disconnect other logue devices before transferring.";
                    return;
                }
            }
            ui.wants = .{ .xd = which };
        },
        .select => {
            if (ui.midi) |m| {
                if (m.selectXd(ch, settings.xd_slot)) {
                    Xd.retarget(s, ch, settings.xd_slot);
                    ui.status = "Sent USER type and slot to SOUND. Raise MULTI in the mixer. No program or slot was saved.";
                    return;
                }
            }
            ui.status = "No message sent. Check the unique minilogue xd SOUND port.";
        },
    }
}

fn button(ui: *Ui, x: i32, y: i32, w: i32, label: []const u8, color: u32, lit: bool, p: Press) void {
    ui.small(x, y, w, 34, label, color, lit, .{ .preferences = .{ .xd = p } });
}
fn stepper(ui: *Ui, x: i32, y: i32, label: []const u8, minus: Press, plus: Press, color: u32) void {
    button(ui, x, y, 36, "-", color, false, minus);
    ui.screen.center(.body, x + 96, y + 17, style.bright, label, 0);
    button(ui, x + 156, y, 36, "+", color, false, plus);
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const w = @divTrunc(g.w - 56, 2);
    const l = 36;
    const r = l + w + 16;
    const inner = w - 32;
    const half = @divTrunc(inner - 10, 2);
    const ch = ui.preferences.xd_channel;
    const src = if (ui.midi) |m| Xd.port(m, .in) else null;
    const dst = if (ui.midi) |m| Xd.port(m, .out) else null;
    const ready = src != null and dst != null;
    const mapped = Xd.existing(s, ch) != null;
    const slot = ui.preferences.xd_slot;
    const spec = Xd.library.bySlot(slot);
    var buf: [160]u8 = undefined;
    for ([_]i32{ l, r }) |x| {
        g.rect(x - 16, 116, w, 464, style.deep);
        g.rect(x - 16, 116, w, 2, if (x == l) amber else style.teal);
    }
    g.text(.body, l, 134, amber, "KORG    /    minilogue xd");
    g.text(.small, l + inner - 96, 136, if (ready) style.teal else style.dim, if (ready) "USB MIDI ON" else "CHECK PORTS");
    g.text(.small, l, 173, if (src != null) style.bright else style.dim, "IN       minilogue xd KBD/KNOB");
    g.text(.small, l, 195, if (dst != null) style.bright else style.dim, "OUT      minilogue xd SOUND");
    stepper(ui, l, 231, style.print(&buf, "CHANNEL {d}", .{@as(u8, ch) + 1}), .{ .channel = false }, .{ .channel = true }, amber);
    button(ui, l + 203, 231, inner - 203, if (mapped) "OPEN TRACK" else "ADD XD TRACK", amber, ready or mapped, .widget);
    g.text(.small, l, 282, style.dim, "Match Global MIDI Ch. Enable MIDI Tx CC and MIDI Rx CC.");
    g.text(.small, l, 304, style.dim, "MIDI IN and MIDI OUT are the external DIN jacks.");
    g.text(.body, l, 349, amber, "40 CC LINKS    /    6 USER PARAMETERS");
    g.text(.small, l, 380, style.bright, "TONE     MULTI     VCO     MOD     XD FX     USER");
    g.text(.small, l, 409, style.dim, "NOTES plays the synth. ARM PAGE transmits all values.");
    g.text(.small, l, 432, style.dim, "Use ROUTE to select audio inputs on your interface.");
    g.text(.small, l, 455, style.dim, "SELECT ON XD updates the stock USER page. Arm it to play.");
    button(ui, l, 507, inner, "CUSTOM MIDI LEARN", style.audio, false, .learn);

    const label = if (spec) |v| v.name else if (slot == 0) "Waves" else "Spare";
    g.text(.body, r, 134, style.teal, style.print(&buf, "{s}    /    USER {d}", .{ label, @as(u8, slot) + 1 }));
    if (spec) |v| {
        const capacity = style.small(inner);
        const first = if (v.what.len <= capacity) v.what.len else std.mem.findScalarLast(u8, v.what[0..capacity], ' ') orelse capacity;
        g.text(.small, r, 162, style.bright, v.what[0..first]);
        if (first < v.what.len) g.text(.small, r, 179, style.bright, std.mem.trimStart(u8, v.what[first..], " "));
        g.text(.small, r, 202, style.teal, style.print(&buf, "SHAPE   {s}       SHIFT + SHAPE   {s}", .{ v.shape, v.shift }));
        g.text(.small, r, 222, style.dim, style.print(&buf, "{s}   {s}   {s}   {s}   {s}   {s}", .{ v.params[0], v.params[1], v.params[2], v.params[3], v.params[4], v.params[5] }));
        button(ui, r, 248, half, "SHOW UNIT", style.teal, false, .{ .file = .reveal });
        button(ui, r + half + 10, 352, half, "LOAD TO FREE SLOT", style.audio, false, .{ .file = .upload });
    } else {
        g.text(.small, r, 169, style.bright, "Symbiosis voices occupy USER 2 through 15 in this bank.");
        g.text(.small, r, 191, style.dim, "Check the actual slot on your xd before selecting it.");
    }
    button(ui, r + half + 10, 248, half, "SOUND LIBRARIAN", style.teal, false, .{ .file = .librarian });
    g.text(.small, r, 296, style.bright, "Back up first. Drag the unit into a free USER OSC slot.");
    g.text(.small, r, 318, style.dim, "Review the entire list before using SEND ALL.");
    button(ui, r, 352, half, "GET LOGUE-CLI", style.audio, false, .{ .file = .cli });
    g.text(.small, r, 400, style.dim, "The CLI checks the first free slot and verifies the name.");
    g.text(.body, r, 449, style.teal, "BANK ORDER    /    CHECK TYPE ON XD");
    stepper(ui, r, 485, style.print(&buf, "USER {d}", .{@as(u8, ui.preferences.xd_slot) + 1}), .{ .slot = false }, .{ .slot = true }, style.teal);
    button(ui, r + 203, 485, inner - 203, "SELECT ON XD", style.teal, false, .select);
    g.text(.small, r, 538, style.dim, "Changes the live sound. No slot or program is written.");
}
