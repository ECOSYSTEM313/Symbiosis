//! The editor and the widget address the same track parameters. USB reads
//! only populate one preview slot and cannot arm, play or write a program.
const std = @import("std");
const Ui = @import("../ui.zig");
const Midi = @import("../midi.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Label = @import("../../rack/label.zig");
const Synth = @import("../synth_editor.zig");
const Model = Synth.Model;
const Sound = Synth.Sound;
const Files = @import("../synth_library.zig").Store(Model, Sound, ".synth.json");
const Korg = @import("../opsix_read.zig");
const DM = @import("../deepmind_read.zig");
const Widget = @import("widget.zig");
const Courier = @import("courier.zig");
const Motion = @import("pro800_motion.zig");
const Console = @import("console.zig");
const style = @import("style.zig");
const violet = 0xb09aff;
const orange = 0xffb960;
const State = @This();
const Analog = @import("analog_synth.zig");

pub const Tab = enum { setup, editor, sounds, motion };
model: Model = .deepmind_nrpn,
analog: Analog = .{},
show_analog: bool = false,
channel: u4 = 0,
device_id: u4 = 0,
tab: Tab = .setup,
motion: Motion = .{},
operator: u3 = 0,
reader: Korg = .{},
waiting: ?struct { ports: Synth.Ports, since: u64 } = null,
bank: [2]?Sound = @splat(null),
names: [2]Label = @splat(.{}),
selected: u1 = 0,
amount: u8 = 0,
library: Files.Library = .{},

pub const Press = union(enum) {
    model: Model,
    analog: Analog.Press,
    tab: Tab,
    channel: bool,
    device_id: bool,
    learn,
    track,
    arm: u32,
    disarm,
    operator: u3,
    fine: struct { ratio: bool, up: bool },
    toggle: Ui.Setting,
    motion: Motion.Press,
    select: u1,
    from_track,
    read,
    amount: u8,
    apply,
    name,
    save,
    page: bool,
    load: usize,
    refresh,
};

pub fn hint(st: *const State) []const u8 {
    if (st.show_analog) return st.analog.hint();
    return switch (st.tab) {
        .setup => "Start with ADD TRACK. Notes and control output are off until you enable them on the track.",
        .editor => "Drag up or down. ON MOVE sends changes on one row, including automation. Tap DISARM to stop.",
        .sounds => "Select A or B before loading. APPLY changes the local track only. Disarm all rows and stop playback first.",
        .motion => "Choose an empty lane, preview the automation and write it to a clip. Undo removes the edit.",
    };
}
pub fn cancel(st: *State) void {
    st.analog.confirm = null;
    st.waiting = null;
    st.reader.cancel();
}
fn choose(st: *State, model: Model, ch: u4) void {
    st.cancel();
    st.tab = .setup;
    st.show_analog = false;
    if (st.model == model and st.channel == ch) return;
    st.model = model;
    st.channel = ch;
    st.motion = .{};
    st.bank = @splat(null);
    st.names = @splat(.{});
    st.amount = 0;
    st.selected = 0;
    st.library.names.clearRetainingCapacity();
    st.library.name = .{};
    st.library.first = 0;
}
pub fn open(ui: *Ui, s: *Session, model: Model, ch: u4) void {
    ui.preferences.synth.choose(model, ch);
    Ui.Preferences.show(ui, s, .synth);
}
fn stage(st: *State, sound: Sound, title: []const u8) void {
    st.bank[st.selected] = sound;
    st.names[st.selected] = .from(title);
    st.amount = if (st.selected == 0) 0 else 100;
}
fn preview(st: *const State) ?Sound {
    if (st.amount == 0) return st.bank[0];
    if (st.amount == 100) return st.bank[1];
    return Sound.blend(&(st.bank[0] orelse return null), &(st.bank[1] orelse return null), st.amount);
}
fn begin(ui: *Ui, st: *State) void {
    if (st.model == .deepmind) return;
    const m = ui.midi orelse return;
    const ports = Synth.Ports.find(st.model, m) orelse {
        ui.status = "Connect just one matching USB MIDI pair to read the current sound.";
        return;
    };
    const since = Midi.now();
    var seed: u32 = @truncate(since);
    if (ui.io) |io| io.random(std.mem.asBytes(&seed));
    const request = DM.request(st.device_id);
    const bytes = if (st.model == .opsix) st.reader.start(ports.input, @truncate(seed)) else &request;
    if (!m.requestEdit(ports, bytes)) {
        st.cancel();
        ui.status = "Could not send the read request. Check the MIDI connection.";
        return;
    }
    st.waiting = .{ .ports = ports, .since = since };
    ui.status = "Reading the current edit into the selected preview. Leave SOUNDS to cancel.";
}
pub fn tick(ui: *Ui, m: *const Midi) bool {
    const st = &ui.preferences.synth;
    const w = st.waiting orelse return false;
    if (ui.preferences.current != .synth or st.tab != .sounds or w.ports.model != st.model or !w.ports.connected(m)) {
        st.cancel();
        if (ui.preferences.current == .synth) ui.status = "The read was canceled. Check the USB ports before trying again.";
        return true;
    }
    if (Midi.now() -| w.since > @as(u64, @intFromFloat(5 * Midi.second()))) {
        st.cancel();
        ui.status = if (st.model == .opsix) "No complete MIDI-CI reply. Check opsix version 3.1 or later and the USB MIDI connection." else "No edit buffer reply. Check the DeepMind device ID and USB SysEx settings.";
        return true;
    }
    return false;
}
pub fn receive(ui: *Ui, m: *Midi, h: Midi.Heard, bytes: []const u8) bool {
    const st = &ui.preferences.synth;
    const w = st.waiting orelse return false;
    if (h.port != w.ports.input or h.time < w.since or bytes.len != h.long) return false;
    if (tick(ui, m)) return true;
    var sound = Sound{ .model = st.model };
    switch (st.model) {
        .deepmind => return false,
        .deepmind_nrpn => {
            const raw = DM.read(bytes, st.device_id) orelse return false;
            for (&sound.values, 0..) |*v, i| if (Module.Courier.dmNumber(@intCast(i))) {
                v.* = Module.Courier.dmValue(raw[i]);
            };
        },
        .opsix => switch (st.reader.receive(h.port, bytes)) {
            .ignore => return false,
            .pending => return true,
            .send => |msg| {
                if (!m.requestEdit(w.ports, msg)) {
                    st.cancel();
                    ui.status = "Read interrupted. Check the opsix connection.";
                }
                return true;
            },
            .failed => {
                st.cancel();
                ui.status = "Incomplete or invalid opsix reply. The preview is unchanged.";
                return true;
            },
            .complete => |values| for (values, 0..) |v, i| if (v) |x| {
                sound.values[i] = @as(u14, x) << 7;
            },
        },
    }
    st.cancel();
    st.stage(sound, "USB edit");
    ui.status = if (st.model == .opsix) "Read 22 controls. Mod wheel, volume, pan and expression stay at their track values." else "DeepMind edit staged. APPLY sets the 64 local controls without sending MIDI.";
    return true;
}
fn reload(ui: *Ui, s: *Session) void {
    const st = &ui.preferences.synth;
    st.library.refresh(s.engine.alloc, ui.io orelse return, ui.presets.list.folder, st.model) catch {
        ui.status = "Choose a preset folder in Settings to keep sounds.";
    };
}
fn canChange(ui: *Ui, s: *Session) bool {
    if (!Console.canChange(ui, s) or s.engine.playing.load(.acquire) or s.recording()) {
        ui.status = "Stop playback and recording before changing this track.";
        return false;
    }
    return true;
}
fn change(ui: *Ui, s: *Session, k: Ui.Setting, value: i32) void {
    const knob = Ui.knobOf(k);
    @import("../hands.zig").pick(s, knob, value);
    ui.owns(s, knob);
    Ui.Automation.touch(ui, s, knob);
}
fn armedRows(s: *const Session, p: *Module, disarm: bool) usize {
    var room: [Session.longest]u32 = undefined;
    const ids = s.devices(s.stripOf(p.id) orelse return 0, &room);
    var n: usize = 0;
    for (ids) |id| {
        const m = row(s, p, id) orelse continue;
        const c = m.state.courier;
        if (!c.armed()) continue;
        n += 1;
        if (disarm) c.arm(false);
    }
    return n;
}
fn row(s: *const Session, p: *Module, id: u32) ?*Module {
    const m = s.patch.find(id) orelse return null;
    if (m.kind != .courier or s.stripOf(m.id) != (s.stripOf(p.id) orelse return null)) return null;
    const cfg = m.state.courier.config;
    if (cfg.channel != p.get(0) or !std.mem.eql(u8, cfg.name.text(), p.state.pigeon.name.text())) return null;
    return m;
}
pub fn press(ui: *Ui, s: *Session, action: Press) void {
    if (ui.preferences.current != .synth) return;
    const st = &ui.preferences.synth;
    if (action == .analog) {
        if (!st.show_analog) {
            st.cancel();
            st.show_analog = true;
        }
        return st.analog.press(ui, s, action.analog);
    }
    if (st.show_analog and action != .model) return;
    if (st.waiting != null and action != .tab and action != .model) return;
    ui.status = "";
    const track = Synth.existing(s, st.channel, st.model);
    const lib = &st.library;
    const a = s.engine.alloc;
    switch (action) {
        .analog => unreachable,
        .tab => |tab| {
            st.cancel();
            st.tab = tab;
            if (tab == .sounds) reload(ui, s);
        },
        .model => |model| st.choose(model, st.channel),
        .channel => |up| st.choose(st.model, if (up) st.channel +% 1 else st.channel -% 1),
        .device_id => |up| st.device_id = if (up) st.device_id +% 1 else st.device_id -% 1,
        .learn => {
            Ui.Discovery.profilePage(ui, s, st.model.profile());
            ui.discovery.opt.channel = st.channel;
            ui.draw(s);
        },
        .track => {
            if (track) |p| return Widget.open(ui, s, p.id);
            if (!canChange(ui, s)) return;
            const d = Synth.panel(a, ui.midi orelse return, st.channel, st.model) catch |e| {
                if (e == error.NoSuchPort) {
                    ui.status = "Connect one matching USB MIDI pair. Use MIDI LEARN for a different interface.";
                    return;
                }
                return ui.say(e);
            };
            Widget.install(ui, s, &d, s.open.strip) catch |e| return ui.say(e);
        },
        .motion => |p| if (st.tab == .motion) Motion.press(ui, s, p),
        .arm => |id| {
            if (st.tab != .editor) return;
            const m = row(s, track orelse return, id) orelse return;
            if (!m.state.courier.armed()) {
                const midi = ui.midi orelse return;
                const ports = Synth.Ports.find(st.model, midi);
                if (ports == null or !ports.?.connected(midi) or !std.mem.eql(u8, midi.slots.getPtrConst(.out).items[ports.?.output].name.text(), m.state.courier.config.name.text())) {
                    ui.status = "Connect the matching MIDI pair and check the track output before arming.";
                    return;
                }
            }
            Courier.press(ui, s, .{ .id = id, .what = .changes });
        },
        .toggle => |k| {
            const m = row(s, track orelse return, k.id) orelse return;
            if (st.tab != .editor or k.index >= 8 or m.state.courier.config.slots[k.index].style != .button) return;
            change(ui, s, k, if (m.baseNearest(k.index) < 8192) Module.Courier.full else 0);
        },
        .operator => |i| if (st.model == .opsix and i < 6) {
            st.operator = i;
        },
        .fine => |fine| {
            if (st.tab != .editor or st.model != .opsix) return;
            const pages = operators(s, track orelse return) orelse return;
            const m = pages[@intFromBool(fine.ratio)];
            const value = m.baseNearest(st.operator) >> 7;
            const next = std.math.clamp(value + @as(i32, if (fine.up) 1 else -1), 0, 127);
            if (next != value) change(ui, s, .{ .id = m.id, .index = st.operator }, next << 7);
        },
        .disarm => {
            _ = armedRows(s, track orelse return, true);
            ui.status = "Control output is off for all rows on this track.";
        },
        .select => |i| {
            st.selected = i;
            st.amount = if (i == 0) 0 else 100;
        },
        .from_track => {
            const p = track orelse {
                ui.status = "Add a track in SETUP first.";
                return;
            };
            const sound = Sound.track(s, p, st.model) catch {
                ui.status = "Disarm all pages and check that the track still matches the mapping.";
                return;
            };
            st.stage(sound, "Track");
        },
        .read => if (st.tab == .sounds) begin(ui, st),
        .amount => |amount| if (st.bank[0] != null and st.bank[1] != null and amount <= 100) {
            st.amount = amount;
        },
        .apply => {
            const sound = st.preview() orelse return;
            const p = track orelse {
                ui.status = "Add a track in SETUP first.";
                return;
            };
            if (!canChange(ui, s)) return;
            sound.apply(s, p) catch {
                ui.status = "Could not apply. Disarm every page and check the mapping first.";
                return;
            };
            ui.mark(s);
            ui.status = "Local controls updated. No MIDI sent. Open EDITOR to make changes.";
        },
        .name => {
            ui.typing = .synth_sound;
            ui.text = lib.name;
        },
        .save => {
            const sound = st.preview() orelse return;
            const title = std.mem.trim(u8, lib.name.text(), " ");
            if (title.len == 0) {
                ui.typing = .synth_sound;
                ui.text = .{};
                ui.status = "Enter a name, press Return and choose SAVE.";
                return;
            }
            Files.save(a, ui.io orelse return, ui.presets.list.folder, title, sound) catch |e| {
                ui.status = switch (e) {
                    error.PathAlreadyExists => "Choose a new name. An existing sound has that name.",
                    error.InvalidName => "Choose a name without a slash, colon or leading period.",
                    else => "Cannot save. Check the preset folder.",
                };
                return;
            };
            lib.name = .{};
            reload(ui, s);
            ui.status = "Saved in the local preset folder.";
        },
        .refresh => reload(ui, s),
        .page => |next| {
            if (next) {
                if (lib.first + visible < lib.names.items.len) lib.first += visible;
            } else lib.first -|= visible;
        },
        .load => |i| {
            if (i >= lib.names.items.len) return;
            const name = lib.names.items[i].text();
            const sound = Files.load(a, ui.io orelse return, ui.presets.list.folder, st.model, name) catch {
                ui.status = "Cannot read this sound. Check its model and version.";
                return;
            };
            st.stage(sound, name);
        },
    }
}
const visible = 6;
fn key(ui: *Ui, x: i32, y: i32, w: i32, text: []const u8, color: u32, on: bool, action: Press) void {
    ui.small(x, y, w, 35, text, color, on, .{ .preferences = .{ .synth = action } });
}
pub fn draw(ui: *Ui, s: *const Session) void {
    const st = &ui.preferences.synth;
    const g = &ui.screen;
    if (st.show_analog) return st.analog.draw(ui, s);
    const op = st.model == .opsix;
    const tint: u32 = if (op) orange else violet;
    key(ui, 20, 109, 129, "DEEPMIND 12", violet, !op, .{ .model = if (op) .deepmind_nrpn else st.model });
    key(ui, 155, 109, 85, "opsix", orange, op, .{ .model = .opsix });
    key(ui, 246, 109, 91, "ANALOG", style.bright, false, .{ .analog = .{ .model = st.analog.model } });
    var buf: [48]u8 = undefined;
    const p = Synth.existing(s, st.channel, st.model);
    const armed = if (p) |host| armedRows(s, host, false) else 0;
    if (armed != 0) key(ui, 344, 109, 128, style.print(&buf, "DISARM ALL  ({d})", .{armed}), style.red, true, .disarm) else g.text(.small, 351, 121, style.bright, style.print(&buf, "CH {d}    {s}", .{ @as(u8, st.channel) + 1, if (st.model == .deepmind_nrpn) @as([]const u8, "NRPN") else "CC" }));
    const tw = @min(162, @divTrunc(g.w - 490, 4));
    for (std.enums.values(Tab), [_][]const u8{ "SETUP", "EDITOR", "SOUNDS", "MOTION" }, 0..) |tab, title, i| {
        key(ui, g.w - 14 - tw * (4 - @as(i32, @intCast(i))), 109, tw - 6, title, style.teal, st.tab == tab, .{ .tab = tab });
    }
    switch (st.tab) {
        .setup => setup(ui, st, p, tint),
        .sounds => sounds(ui, st, tint),
        .motion => Motion.draw(ui, s),
        .editor => if (p) |host| editor(ui, s, host) else {
            g.rect(20, 156, g.w - 40, 432, style.deep);
            g.text(.body, 42, 184, tint, st.model.title());
            g.text(.body, 42, 232, style.bright, "Add the instrument track to edit its controls here.");
            g.text(.small, 42, 265, style.dim, "Check the USB ports and channel in SETUP. You can edit a saved track offline.");
            key(ui, 42, 320, 168, "ADD TRACK", style.teal, false, .track);
            key(ui, 222, 320, 132, "SETUP", tint, false, .{ .tab = .setup });
        },
    }
}
fn setup(ui: *Ui, st: *const State, track: ?*Module, tint: u32) void {
    const g = &ui.screen;
    const op = st.model == .opsix;
    const wide = st.model == .deepmind_nrpn;
    const w = @divTrunc(g.w - 56, 2);
    const l = 40;
    const r = l + w + 16;
    const inner = w - 40;
    const half = @divTrunc(inner - 10, 2);
    var buf: [128]u8 = undefined;
    const ports = if (ui.midi) |m| Synth.Ports.find(st.model, m) else null;
    for ([_]i32{ l, r }) |x| {
        g.rect(x - 20, 156, w, 432, style.deep);
        g.rect(x - 20, 156, w, 2, if (x == l) tint else style.teal);
    }
    g.text(.body, l, 178, tint, if (op) "KORG    /    opsix" else "BEHRINGER    /    DEEPMIND 12");
    g.text(.small, l, 224, style.dim, "USB MIDI IN");
    g.text(.small, l, 265, style.dim, "USB MIDI OUT");
    for ([_]Midi.Side{ .in, .out }, [_]i32{ 221, 262 }) |side, y| {
        const portname = if (ports) |p| ui.midi.?.slots.getPtrConst(side).items[if (side == .in) p.input else p.output].name.text() else "Check USB pair";
        g.text(.body, l + 136, y, if (ports == null) style.cv else style.bright, style.fit(portname, style.body(inner - 140)));
    }
    g.rect(l, 301, inner, 1, style.edge);
    for ([_]bool{ false, true }, [_]i32{ 322, 370 }) |id, y| {
        if (id and !wide) break;
        g.text(.small, l, y + 12, style.bright, if (id) "DEVICE ID   /   READ" else "MIDI CHANNEL");
        const n: u8 = if (id) st.device_id else st.channel;
        for ([_]bool{ false, true }, [_]i32{ l + inner - 159, l + inner - 48 }) |up, x| key(ui, x, y, 48, if (up) "+" else "-", tint, false, if (id) .{ .device_id = up } else .{ .channel = up });
        g.center(.body, l + inner - 79, y + 17, tint, style.print(&buf, "{d}", .{n + 1}), 0);
    }
    if (!op) {
        key(ui, l, 428, half, "NRPN    0 - 255", tint, wide, .{ .model = .deepmind_nrpn });
        key(ui, l + half + 10, 428, half, "CC    0 - 127", tint, !wide, .{ .model = .deepmind });
        g.text(.small, l, 478, style.dim, "Match the USB-CTRL setting on the synth.");
    } else {
        g.text(.body, l, 398, style.bright, "Global MIDI");
        g.text(.small, l, 432, style.dim, "Enable Tx CC and Rx CC. Match the global channel.");
        g.text(.small, l, 461, style.dim, "READ EDIT uses MIDI-CI on system 3.1 or later.");
    }
    key(ui, l, 531, half, "MIDI LEARN", style.dim, false, .learn);
    key(ui, l + half + 10, 531, half, if (track != null) "OPEN TRACK" else "ADD TRACK", style.teal, track != null or ports != null, .track);
    g.text(.body, r, 178, style.teal, if (op) "26 CONTROLS    /    4 ROWS" else "64 CONTROLS    /    8 ROWS");
    g.text(.body, r, 222, style.bright, if (op) "Six operator levels and ratios" else "Oscillators, filters and envelopes");
    g.text(.small, r, 255, style.dim, if (op) "Filter, algorithm, attack, decay, FX and performance." else if (wide) "LFOs, envelope curves and eight modulation depths." else "LFOs, arpeggiator, effect parameters and mix.");
    g.rect(r, 301, inner, 1, style.edge);
    for ([_]Tab{ .editor, .sounds, .motion }, [_][]const u8{ "EDITOR", "SOUNDS", "MOTION" }, [_][]const u8{ "Arm one row at a time with ON MOVE.", if (wide or op) "Read an edit or blend two local sounds." else "Save or blend two local sounds.", "Write a control curve into a MIDI clip." }, 0..) |tab, title, desc, i| {
        const y = 322 + @as(i32, @intCast(i)) * 52;
        key(ui, r, y, 105, title, style.teal, false, .{ .tab = tab });
        g.text(.small, r + 120, y + 11, style.bright, style.fit(desc, style.small(inner - 120)));
    }
    g.rect(r, 494, inner, 1, style.edge);
    g.text(.small, r, 513, tint, "AUDIO RETURN");
    g.text(.small, r, 542, style.bright, "Connect L/R to your interface. Choose the input on ROUTE.");
}
fn cell(ui: *Ui, s: *const Session, m: *Module, i: usize, x: i32, y: i32, w: i32, h: i32, color: u32) void {
    const g = &ui.screen;
    const slot = &m.state.courier.config.slots[i];
    const k = Ui.Setting{ .id = m.id, .index = i };
    const f = std.math.clamp(m.shareAt(i, m.heard(i)), 0, 1);
    const mid = x + @divTrunc(w, 2);
    const tall = h > 80;
    var tip: [24]u8 = undefined;
    var buf: [16]u8 = undefined;
    const pickup = Widget.pickup(ui, s, m, i, &tip);
    const value = Courier.shown(m, i, m.nearest(i), &buf);
    g.rect(x, y, w, h, if (ui.turns(k)) style.raised else style.panel);
    g.center(.small, mid, y + 12, style.bright, style.fit(slot.name.text(), style.small(w - 6)), 0);
    if (slot.style == .button) {
        ui.small(x + 6, y + 23, w - 12, h - 30, if (f >= 0.5) "ON" else "OFF", color, f >= 0.5, .{ .preferences = .{ .synth = .{ .toggle = k } } });
        return;
    }
    if (tall) {
        const box = style.Area{ .x = x + 4, .w = w - 8, .y = y + 20, .h = h - 42 };
        if (slot.style == .fader) Ui.Board.fader(ui, .{ .x = box.x, .w = box.w, .y = box.y + 8, .h = box.h - 16 }, f, color) else Ui.Board.dial(ui, box, f, color);
    } else {
        g.rect(x + 9, y + h - 7, w - 18, 3, style.edge);
        g.rect(x + 9, y + h - 7, @intFromFloat(f * @as(f32, @floatFromInt(w - 18))), 3, color);
    }
    g.center(.small, mid, y + h - (if (tall) @as(i32, 12) else 18), if (pickup != null) style.cv else color, style.fit(pickup orelse value, style.small(w - 4)), 0);
    ui.hit(x, y, w, h, .{ .knob = k });
}
fn editor(ui: *Ui, s: *const Session, p: *Module) void {
    const g = &ui.screen;
    var room: [Session.longest]u32 = undefined;
    const ids = s.devices(s.stripOf(p.id) orelse return, &room);
    var count: i32 = 0;
    for (ids) |id| if (row(s, p, id) != null) {
        count += 1;
    };
    if (count == 0 or count > 8) {
        g.text(.body, 40, 189, style.dim, "Check the control pages and output on the track.");
        return;
    }
    const h = @divTrunc(@min(900, g.h - 208), count);
    const col = @divTrunc(g.w - 164, 8);
    if (ui.preferences.synth.model == .opsix) if (operators(s, p)) |pages| {
        finePanel(ui, pages, 144 + 6 * col, 156 + h, 2 * col - 4, 3 * h - 4);
    };
    var y: i32 = 156;
    for (ids) |id| {
        const m = row(s, p, id) orelse continue;
        const c = m.state.courier;
        const cfg = &c.config;
        const color = if (cfg.accent == 0) style.teal else cfg.accent;
        const armed = c.armed();
        g.rect(20, y, 119, h - 4, style.deep);
        g.rect(20, y, 3, h - 4, color);
        g.center(.small, 81, y + @divTrunc(h - 30, 2), color, style.fit(cfg.title.text(), style.small(110)), 0);
        ui.small(30, y + @divTrunc(h - 30, 2) + 10, 100, 26, if (armed) "DISARM" else "ON MOVE", if (armed) style.red else color, armed, .{ .preferences = .{ .synth = .{ .arm = id } } });
        for (cfg.order(), 0..) |i, j| {
            if (cfg.slots[i].mode == .off) continue;
            const x = 144 + @as(i32, @intCast(j)) * col;
            cell(ui, s, m, i, x, y, col - 4, h - 4, color);
        }
        y += h;
    }
}
// Reserve the last two columns for exact operator adjustments only when
// they are unused. A customized widget keeps all its own controls instead.
fn operators(s: *const Session, p: *Module) ?[2]*Module {
    var room: [Session.longest]u32 = undefined;
    const ids = s.devices(s.stripOf(p.id) orelse return null, &room);
    if (ids.len != 4) return null;
    var pages: [2]*Module = undefined;
    for (ids, 0..) |id, r| {
        const m = row(s, p, id) orelse return null;
        const cfg = &m.state.courier.config;
        const order = cfg.order();
        if (r != 0) for (order[6..]) |i| if (cfg.slots[i].mode != .off) return null;
        if (r < 2) {
            for (cfg.slots[0..6], 0..) |slot, i| if (slot.mode != .cc or slot.number != 102 + 6 * r + i) return null;
            pages[r] = m;
        }
    }
    return pages;
}
fn finePanel(ui: *Ui, pages: [2]*Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const op = ui.preferences.synth.operator;
    const left = x + 12;
    const inner = w - 24;
    var buf: [32]u8 = undefined;
    g.rect(x, y, w, h, style.deep);
    g.rect(x, y, w, 2, orange);
    g.text(.small, left, y + 16, orange, "FINE EDIT   /   OPERATOR");
    const third = @divTrunc(inner + 6, 3);
    for (0..6) |i| {
        const n: i32 = @intCast(i);
        key(ui, left + @mod(n, 3) * third, y + 43 + @divTrunc(n, 3) * 42, third - 6, style.print(&buf, "{d}", .{i + 1}), orange, op == i, .{ .operator = @intCast(i) });
    }
    const step = @divTrunc(h - 138, 2);
    for (pages, [_][]const u8{ "LEVEL", "RATIO" }, 0..) |m, title, i| {
        const top = y + 136 + @as(i32, @intCast(i)) * step;
        const color = if (i == 0) @as(u32, style.teal) else style.audio;
        g.text(.small, left, top + 5, color, style.print(&buf, "{s}    /    CC {d}", .{ title, m.state.courier.config.slots[op].number }));
        for ([_]bool{ false, true }, [_]i32{ left, left + inner - 49 }) |up, xx| key(ui, xx, top + 28, 49, if (up) "+" else "-", color, false, .{ .fine = .{ .ratio = i == 1, .up = up } });
        g.center(.body, x + @divTrunc(w, 2), top + 46, style.bright, style.print(&buf, "{d}", .{m.baseNearest(op) >> 7}), 0);
    }
}
fn sounds(ui: *Ui, st: *const State, tint: u32) void {
    const g = &ui.screen;
    const w = @divTrunc(g.w - 56, 2);
    const l = 40;
    const r = l + w + 16;
    const inner = w - 40;
    const half = @divTrunc(inner - 10, 2);
    var buf: [128]u8 = undefined;
    for ([_]i32{ l, r }) |x| {
        g.rect(x - 20, 156, w, 432, style.deep);
        g.rect(x - 20, 156, w, 2, if (x == l) tint else style.teal);
    }
    const lib = &st.library;
    g.text(.body, l, 178, tint, style.print(&buf, "{s}    /    LOCAL SOUNDS", .{st.model.title()}));
    key(ui, l + inner - 91, 169, 91, "REFRESH", style.dim, false, .refresh);
    if (lib.names.items.len == 0) g.text(.small, l, 246, style.dim, "Use TRACK or READ EDIT to start a collection.");
    for (lib.first..@min(lib.first + visible, lib.names.items.len)) |i| {
        const y = 219 + @as(i32, @intCast(i - lib.first)) * 45;
        const title = lib.names.items[i].text();
        g.text(.body, l, y + 9, style.bright, style.fit(title, style.body(inner - 96)));
        key(ui, l + inner - 88, y, 88, "LOAD", style.teal, false, .{ .load = i });
    }
    if (lib.names.items.len > visible) {
        key(ui, l, 525, half, "PREVIOUS", style.dim, false, .{ .page = false });
        key(ui, l + half + 10, 525, half, "NEXT", style.dim, false, .{ .page = true });
    }
    g.text(.body, r, 178, style.teal, "A / B    PREVIEW");
    if (st.waiting != null) g.text(.small, r + inner - 116, 180, style.cv, "READING EDIT...");
    for ([_]u1{ 0, 1 }, [_][]const u8{ "A", "B" }, [_]u32{ style.teal, violet }) |i, label, color| {
        const y = 218 + @as(i32, i) * 44;
        key(ui, r, y, 58, label, color, st.selected == i, .{ .select = i });
        g.text(.body, r + 74, y + 9, if (st.bank[i] != null) style.bright else style.dim, if (st.bank[i] != null) style.fit(st.names[i].text(), style.body(inner - 82)) else "Empty");
    }
    key(ui, r, 315, if (st.model == .deepmind) inner else half, "TRACK", style.teal, false, .from_track);
    if (st.model != .deepmind) key(ui, r + half + 10, 315, half, "READ EDIT", tint, false, .read);
    if (st.bank[0] != null and st.bank[1] != null) {
        g.text(.small, r, 377, style.bright, style.print(&buf, "BLEND    /    {d}% A    {d}% B", .{ 100 - st.amount, st.amount }));
        for (0..21) |i| {
            const x = r + @divTrunc(@as(i32, @intCast(i)) * inner, 21);
            const width = r + @divTrunc(@as(i32, @intCast(i + 1)) * inner, 21) - x;
            g.rect(x, 404, width - 2, 30, if (i * 5 == st.amount) style.bright else if (i * 5 < st.amount) violet else style.edge);
            ui.hit(x, 400, width, 38, .{ .preferences = .{ .synth = .{ .amount = @intCast(i * 5) } } });
        }
    } else g.text(.small, r, 394, style.dim, "Fill both slots to blend their shared controls.");
    const editing = ui.typing == .synth_sound;
    const text = if (editing) ui.text.text() else lib.name.text();
    key(ui, r, 467, inner, if (editing) style.print(&buf, "{s}|", .{style.tail(text, style.small(inner - 20))}) else if (text.len == 0) "NAME NEW SOUND" else text, if (editing) style.teal else style.dim, false, .name);
    if (st.preview() != null) {
        key(ui, r, 525, half, "SAVE", style.teal, false, .save);
        key(ui, r + half + 10, 525, half, "APPLY", tint, false, .apply);
    }
}
