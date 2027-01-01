//! PRO-800 setup, offline A/B editing, clip motion and explicit voice trims.
//! Loading or applying a sound never arms a control page.
const std = @import("std");
const Ui = @import("../ui.zig");
const Midi = @import("../midi.zig");
const Pro = @import("../pro800.zig");
const Session = @import("../session.zig");
const Widget = @import("widget.zig");
const Console = @import("console.zig");
const style = @import("style.zig");
const orange = 0xffab55;
const violet = 0xbf9cff;
const State = @This();
const Sounds = @import("../pro800_sounds.zig");
const Shelf = @import("pro800_sounds.zig");
const Motion = @import("pro800_motion.zig");
const Voices = @import("pro800_voices.zig");
const Label = @import("../../rack/label.zig");
pub const Tab = enum { setup, library, morph, motion, voices };

tab: Tab = .setup,
motion: Motion = .{},
voices: Voices = .{},
library: Sounds.Library = .{},
mask: Sounds.Mask = .{},
names: [2]Label = .{ .{}, .{} },

fw: Pro.Firmware = .factory,
channel: u4 = 0,
token: u7 = 0,
ports: ?Pro.Ports = null,
waiting: ?struct { index: u1, since: u64 } = null,
bank: [2]?Sounds.Sound = .{ null, null },
blend: u8 = 0,

pub const Press = union(enum) {
    tab: Tab,
    shelf: Shelf.Press,
    motion: Motion.Press,
    voice: Voices.Press,
    firmware: Pro.Firmware,
    channel: bool,
    track,
    learn,
    read: u1,
    mix: i8,
    apply,
};

pub fn clear(st: *State) void {
    st.voices = .{};
    st.library.name = .{};
    st.names = .{ .{}, .{} };
    st.mask = .{};
    st.motion = .{};
    st.ports = null;
    st.waiting = null;
    st.bank = .{ null, null };
    st.blend = 0;
}

pub fn choose(st: *State, fw: Pro.Firmware) void {
    if (fw != st.fw) st.clear();
    st.tab = .setup;
    st.fw = fw;
}

pub fn mixed(st: *const State) ?Sounds.Sound {
    return Sounds.Sound.mix(&st.bank, st.blend, st.mask);
}

pub fn store(st: *State, index: u1, sound: Sounds.Sound, name: []const u8) void {
    st.bank[index] = sound;
    st.names[index] = .from(name);
    st.blend = if (index == 0) 0 else 100;
    st.mask = .{};
}

pub fn tick(ui: *Ui, m: *const Midi) bool {
    const st = &ui.preferences.pro;
    const ports = st.ports orelse return false;
    if (!ports.connected(m)) {
        st.clear();
        if (ui.preferences.current == .pro800) ui.status = "PRO-800 ports changed. Capture again before applying.";
        return true;
    }
    if (st.waiting) |w| {
        if (ui.preferences.current != .pro800) {
            st.waiting = null;
        } else if (Midi.now() -| w.since > @as(u64, @intFromFloat(2 * Midi.second()))) {
            st.waiting = null;
            ui.status = "No Symbiosis firmware reply. Check USB or use the panel without capture.";
            return true;
        }
    }
    return false;
}

pub fn receive(ui: *Ui, m: *const Midi, h: Midi.Heard, bytes: []const u8) bool {
    const st = &ui.preferences.pro;
    const w = st.waiting orelse return false;
    const ports = st.ports orelse return false;
    if (ui.preferences.current != .pro800 or st.fw != .klaine or h.port != ports.input or
        h.time < w.since or !ports.connected(m) or h.long != Pro.Snapshot.size) return false;
    const data = Pro.Snapshot.read(bytes, st.token) orelse return false;
    st.waiting = null;
    st.store(w.index, .{ .klaine = data }, "USB capture");
    st.voices.verified = true;
    ui.status = "Captured both layers. APPLY sets disarmed track controls. Notes and patch memory stay untouched.";
    return true;
}

pub fn press(ui: *Ui, s: *Session, action: Press) void {
    if (ui.preferences.current != .pro800) return;
    const st = &ui.preferences.pro;
    ui.status = "";
    const channel = st.channel;
    const existing = Pro.existing(s, channel);
    switch (action) {
        .tab => |tab| {
            if (tab == .voices and st.fw != .klaine) return;
            st.tab = tab;
            if (tab == .library) Shelf.refresh(ui, s);
        },
        .shelf => |p| if (st.tab == .library or st.tab == .morph) Shelf.press(ui, s, p),
        .motion => |p| if (st.tab == .motion) Motion.press(ui, s, p),
        .voice => |p| if (st.tab == .voices and st.fw == .klaine) Voices.press(ui, s, p),
        .firmware => |fw| st.choose(fw),
        .channel => |up| {
            st.clear();
            st.channel = if (up) channel +% 1 else channel -% 1;
        },
        .learn => {
            if (st.fw != .factory) return;
            Ui.Discovery.profilePage(ui, s, Pro.profile());
            ui.discovery.opt.channel = channel;
            ui.draw(s);
        },
        .read => |index| {
            if (st.fw != .klaine or st.waiting != null) return;
            const m = ui.midi orelse return;
            const ports = Pro.Ports.find(m) orelse {
                ui.status = "Connect exactly one PRO 800 USB input and output.";
                return;
            };
            if (st.ports) |old| if (!old.connected(m)) st.clear();
            st.token +%= 1;
            const since = Midi.now();
            if (!m.requestPro800(st.token)) {
                ui.status = "Cannot request a snapshot. Check the PRO 800 USB ports.";
                return;
            }
            st.ports = ports;
            st.waiting = .{ .index = index, .since = since };
            ui.status = "Waiting for a read-only reply from Symbiosis firmware.";
        },
        .mix => |step| {
            if (st.bank[0] == null or st.bank[1] == null or st.waiting != null) return;
            st.blend = @intCast(std.math.clamp(@as(i16, st.blend) + step, 0, 100));
            if (st.mixed() == null) ui.status = "Use ALL and choose A or B. Blending needs matching sources, firmware and links.";
        },
        .track, .apply => {
            if (action == .track) if (existing) |p| {
                Widget.open(ui, s, p.id);
                ui.status = "Opened the existing PRO-800 route on this channel. Check its firmware mapping before arming.";
                return;
            };
            if (!Console.canChange(ui, s) or s.engine.playing.load(.acquire) or s.recording()) {
                ui.status = "Stop playback and recording before editing this track.";
                return;
            }
            var d = if (action == .apply and existing != null)
                Pro.layout(s.engine.alloc, channel, st.fw, existing.?.state.pigeon.name) catch |err| return ui.say(err)
            else
                Pro.panel(s.engine.alloc, ui.midi orelse return, channel, st.fw) catch |err| {
                    if (err != error.NoSuchPort) return ui.say(err);
                    ui.status = "Connect one PRO 800 USB input and output. Use a custom widget for DIN routing.";
                    return;
                };
            if (action == .apply) {
                if (st.waiting != null) return;
                if (st.ports) |ports| if (!ports.connected(ui.midi orelse return)) return;
                const snapshot = st.mixed() orelse return;
                snapshot.populate(&d) catch |err| return ui.say(err);
                if (existing) |p| {
                    Pro.apply(s, p, &d) catch |err| {
                        ui.status = switch (err) {
                            error.Busy => "Disarm every page before applying a snapshot.",
                            error.InvalidWidget => "This track has a different mapping. Use the original panel assignments.",
                            else => return ui.say(err),
                        };
                        return;
                    };
                    ui.mark(s);
                    Widget.open(ui, s, p.id);
                    ui.status = "Captured controls applied. Review the disarmed pages before sending.";
                    return;
                }
            }
            Widget.install(ui, s, &d, s.open.strip) catch |err| return ui.say(err);
        },
    }
}

pub fn button(ui: *Ui, x: i32, y: i32, w: i32, label: []const u8, color: u32, lit: bool, action: Press) void {
    ui.small(x, y, w, 36, label, color, lit, .{ .preferences = .{ .pro800 = action } });
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const st = &ui.preferences.pro;
    const factory = st.fw == .factory;
    var caption: [64]u8 = undefined;
    g.text(.body, 22, 120, if (factory) orange else violet, style.print(&caption, "{s}    /    CH {d}", .{ st.fw.title(), @as(u8, st.channel) + 1 }));
    const tabs = [_]Tab{ .setup, .library, .morph, .motion, .voices };
    const names_tab = [_][]const u8{ "SETUP", "LIBRARY", "MORPH", "MOTION", "VOICES" };
    const total: i32 = if (factory) 4 else 5;
    const width = @min(162, @divTrunc(g.w - 232, total));
    const left = g.w - 20 - width * total;
    for (tabs, names_tab, 0..) |tab, title, i| {
        if (factory and tab == .voices) break;
        button(ui, left + @as(i32, @intCast(i)) * width, 109, width - 6, title, if (tab == .voices) violet else style.teal, st.tab == tab, .{ .tab = tab });
    }
    switch (st.tab) {
        .setup => {},
        .library => return Shelf.drawLibrary(ui, s),
        .morph => return Shelf.drawMorph(ui, s),
        .motion => return Motion.draw(ui, s),
        .voices => return Voices.draw(ui),
    }
    const ready = if (ui.midi) |m| Pro.Ports.find(m) != null else false;
    const track = Pro.existing(s, st.channel);
    const w = @divTrunc(g.w - 56, 2);
    const l = 36;
    const r = l + w + 16;
    const inner = w - 32;
    const half = @divTrunc(inner - 10, 2);
    const tint: u32 = if (factory) orange else violet;
    var buf: [120]u8 = undefined;
    for ([_]i32{ l, r }) |x| {
        g.rect(x - 16, 156, w, 432, style.deep);
        g.rect(x - 16, 156, w, 2, if (x == l) orange else style.teal);
    }
    g.text(.body, l, 176, orange, "BEHRINGER    /    PRO-800");
    g.text(.small, l + inner - 96, 178, if (ready) style.teal else style.dim, if (ready) "PRO 800 USB" else "CHECK PORTS");
    g.text(.small, l, 214, style.dim, "Choose the firmware already running on your synth.");
    button(ui, l, 240, half, "FACTORY", orange, factory, .{ .firmware = .factory });
    button(ui, l + half + 10, 240, half, "PRO-8000  0.10+", violet, !factory, .{ .firmware = .klaine });
    g.text(.small, l, 287, style.bright, "Both use the same USB name. This only changes the map.");
    button(ui, l, 317, 38, "-", tint, false, .{ .channel = false });
    g.center(.body, l + 96, 335, style.bright, style.print(&buf, "CHANNEL {d}", .{@as(u8, st.channel) + 1}), 0);
    button(ui, l + 154, 317, 38, "+", tint, false, .{ .channel = true });
    button(ui, l + 204, 317, inner - 204, if (track != null) "OPEN TRACK" else "ADD TRACK", tint, ready or track != null, .track);
    g.text(.small, l, 369, style.dim, "Match the synth's MIDI channel. NOTES starts off.");
    g.text(.small, l, 393, style.dim, "Use ROUTE for a mono input on your audio interface.");
    g.text(.body, l, 443, style.teal, "BEFORE YOU PLAY");
    g.text(.small, l, 468, style.bright, "ON MOVE sends changes. ARM PAGE sends the full page.");
    g.text(.small, l, 492, style.bright, "Enable NOTES for the sequencer. Save sounds in LIBRARY.");
    if (track) |p| {
        g.text(.small, l, 539, style.audio, style.print(&buf, "Existing route    /    {s}", .{p.state.pigeon.widget_name.text()}));
    } else g.text(.small, l, 539, style.dim, "Adding a track leaves the synth's patch memory alone.");
    g.text(.body, r, 176, style.teal, if (factory) "FACTORY    /    55 CONTROLS" else "PRO-8000    /    63 CONTROLS");
    if (factory) {
        const names = [_][]const u8{ "TONE", "VCO", "ENV", "MOD", "PLAY", "WAVE", "SWITCH" };
        const details = [_][]const u8{ "Filter, noise, glide and unison", "A and B pitch, level, pulse width and sync", "Filter and amplifier ADSR", "Poly mod, LFO, delay and vibrato", "Velocity, pressure, bend and spread", "Waveforms and poly mod destinations", "LFO targets, envelope curves and speeds" };
        for (names, details, 0..) |title, detail, i| {
            const y = 222 + 34 * @as(i32, @intCast(i));
            g.text(.small, r, y, orange, title);
            g.text(.small, r + 76, y, style.bright, detail);
        }
        g.text(.small, r, 454, style.dim, "Set MIDI CC to TxRx. Knobs listen on this USB input.");
        g.text(.small, r, 478, style.dim, "34 continuous controls send coarse and fine CC pairs.");
        button(ui, r, 527, inner, "CUSTOM MIDI LEARN", style.audio, false, .learn);
    } else {
        g.text(.small, r, 211, style.bright, "Layer 1 and 2     /    Tone, filter, amp, Env 3 and 4");
        g.text(.small, r, 233, style.bright, "Two LFOs per layer plus seven shared controls.");
        g.text(.small, r, 255, style.dim, "Uses fixed NRPN addresses. Linked controls follow L1.");
        g.rect(r, 282, inner, 1, style.edge);
        g.text(.body, r, 302, violet, "CAPTURE    /    SYMBIOSIS FIRMWARE ONLY");
        g.text(.small, r, 328, style.dim, "Read A, change the sound on the synth, then read B.");
        for (0..2) |i| {
            const x = r + @as(i32, @intCast(i)) * (half + 10);
            const pending = st.waiting != null and st.waiting.?.index == i;
            const name = if (i == 0) "A" else "B";
            const label = if (pending) "READING..." else style.print(&buf, "READ {s}   {s}", .{ name, style.fit(st.names[i].text(), 18) });
            button(ui, x, 351, half, label, violet, st.bank[i] != null, .{ .read = @intCast(i) });
        }
        if (st.bank[0] != null and st.bank[1] != null) {
            button(ui, r, 407, 44, "A", style.teal, st.blend == 0, .{ .mix = -100 });
            button(ui, r + 50, 407, 44, "-", style.teal, false, .{ .mix = -5 });
            g.center(.body, r + @divTrunc(inner, 2), 425, style.bright, style.print(&buf, "{d}% A     {d}% B", .{ 100 - st.blend, st.blend }), 0);
            button(ui, r + inner - 94, 407, 44, "+", style.teal, false, .{ .mix = 5 });
            button(ui, r + inner - 44, 407, 44, "B", style.teal, st.blend == 100, .{ .mix = 100 });
        }
        if (st.mixed()) |sound| {
            const snap = sound.klaine;
            g.text(.small, r, 458, style.bright, style.print(&buf, "Cutoff 1   {d}      Cutoff 2   {d}      Res   {d}", .{ snap.knobs[0][24], snap.knobs[1][24], snap.knobs[0][8] }));
            g.text(.small, r, 483, style.dim, if (std.meta.eql(snap.version, [3]u8{ 0, 0, 0 })) "LINKS ?" else "LINKS");
            for ([_][]const u8{ "AMP", "ENV", "E3", "E4", "LFO1", "LFO2", "VCF" }, 0..) |name, i| {
                const linked = snap.links & (@as(u7, 1) << @intCast(i)) != 0;
                const step = @divTrunc(inner - 55, 7);
                g.text(.small, r + 54 + @as(i32, @intCast(i)) * step, 483, if (linked) style.teal else style.dim, name);
            }
            if (st.waiting == null) button(ui, r, 527, inner, if (track == null) "ADD TRACK FROM CAPTURE" else "APPLY TO DISARMED TRACK", style.teal, false, .apply);
        } else {
            g.text(.small, r, 461, style.dim, "Apply imports knob positions only. It sends no MIDI.");
            g.text(.small, r, 486, style.dim, "Klaine 0.10+ supports NRPN without capture.");
        }
    }
}
