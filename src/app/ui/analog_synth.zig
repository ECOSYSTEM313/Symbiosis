//! Track controls, local patch sheets and hardware settings deliberately have
//! separate actions. Opening a panel, changing a sheet or loading a file is silent.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Label = @import("../../rack/label.zig");
const Synth = @import("../analog_synth.zig");
const Model = Synth.Model;
const Files = Synth.Library;
const Widget = @import("widget.zig");
const Console = @import("console.zig");
const style = @import("style.zig");
const State = @This();
pub const Tab = enum { setup, sheet, library, settings };
const Place = struct { r: u3, i: u3 };
pub const Grip = struct { place: Place, model: Model, x: i32, y: i32, value: u8 };
const params = std.enums.values(Synth.Parameter);
const visible = 6;
model: Model = .kobol,
tab: Tab = .setup,
channels: [4]u4 = @splat(0),
returns: [4]u16 = @splat(0),
sheets: [4]Synth.Sheet = .{ .init(.kobol), .init(.k2), .init(.model_d), .init(.cat) },
names: [4]Label = @splat(.{}),
dirty: [4]bool = @splat(false),
library: Files.Library = .{},
selected: Place = .{ .r = 0, .i = 0 },
device_id: u4 = 0,
values: [6]u7 = .{ 0, 0, 12, 12, 0, 0 },
confirm: ?struct { index: usize, out: Synth.Output, id: u4, value: u7, since: u64 } = null,
replace: ?usize = null,

pub const Press = union(enum) {
    model: Model,
    tab: Tab,
    channel: bool,
    track,
    all,
    learn,
    input: bool,
    apply_input,
    control: Place,
    step: bool,
    name,
    note: u2,
    save,
    load: usize,
    page: bool,
    refresh,
    cancel,
    device_id: bool,
    adjust: struct { index: usize, up: bool },
    review: usize,
    send,
};

pub fn hint(st: *const State) []const u8 {
    return switch (st.tab) {
        .setup => "Set each track to the rear MIDI channel. Enable NOTES to play a clip. ON MOVE sends only changes.",
        .sheet => "Local reference only. Drag continuous controls, tap switches, or use - / +. Match these positions by hand.",
        .library => "Patch sheets and cable notes stay on this Mac. Loading a sheet sends no MIDI.",
        .settings => "One addressed Model D global setting at a time. Check the device ID and stop playback before sending.",
    };
}
fn index(st: *const State) usize {
    return @backingInt(st.model);
}
pub fn sheet(st: *State) *Synth.Sheet {
    return &st.sheets[st.index()];
}
fn choose(st: *State, model: Model) void {
    st.confirm = null;
    st.replace = null;
    if (st.model != model) {
        st.selected = .{ .r = 0, .i = 0 };
        st.library.names.clearRetainingCapacity();
        st.library.first = 0;
        st.library.name = .{};
    }
    st.model = model;
    st.tab = .setup;
}
pub fn open(ui: *Ui, s: *Session, model: Model, ch: ?u4) void {
    const host = &ui.preferences.synth;
    host.cancel();
    host.show_analog = true;
    host.analog.choose(model);
    // Find the saved channel when opening an existing session from Mappings.
    const st = &host.analog;
    for (std.enums.values(Model), &st.channels) |which, *channel| {
        if (Synth.existing(s, which, channel.*) != null) continue;
        for (s.patch.modules.items) |m| {
            if (m.kind == .pigeon and Synth.identify(m.state.pigeon.widget_name.text()) == which and which.matches(m.state.pigeon.name.text())) {
                channel.* = @intCast(m.get(0));
                break;
            }
        }
    }
    if (ch) |channel| st.channels[@backingInt(model)] = channel;
    st.syncReturn(s);
    Ui.Preferences.show(ui, s, .synth);
}
fn syncReturn(st: *State, s: *const Session) void {
    const i = st.index();
    const track = Synth.existing(s, st.model, st.channels[i]) orelse return;
    const current = Module.Pigeon.way(track) orelse return;
    const pair = Module.wayOf(current);
    if (pair[0] == pair[1]) st.returns[i] = @as(u16, pair[0]) + 1;
}
fn edit(st: *State, place: Place, value: u8) void {
    const dest = &st.sheet().values[place.r][place.i];
    if (dest.* != value) {
        dest.* = value;
        st.dirty[st.index()] = true;
    }
}
pub fn begin(st: *State, ui: *Ui, place: Place, x: i32, y: i32, twice: bool) void {
    if (st.tab != .sheet or ui.preferences.current != .synth or !ui.preferences.synth.show_analog or place.r >= st.model.rows().len) return;
    const control = st.model.rows()[place.r].slots[place.i];
    if (control.name.len == 0) return;
    st.selected = place;
    const value = st.sheet().values[place.r][place.i];
    if (control.choices.len != 0) {
        st.edit(place, if (value == control.max()) 0 else value + 1);
    } else if (twice) st.edit(place, control.initial) else ui.drag = .{ .analog = .{ .place = place, .x = x, .y = y, .value = value, .model = st.model } };
}
pub fn move(st: *State, grip: Grip, x: i32, y: i32, fine: bool) void {
    if (st.tab != .sheet or st.model != grip.model) return;
    const diff = @divTrunc((x - grip.x) + (grip.y - y), if (fine) @as(i32, 8) else 2);
    st.edit(grip.place, @intCast(std.math.clamp(@as(i32, grip.value) + diff, 0, 100)));
}
fn refresh(st: *State, ui: *Ui, s: *Session) void {
    st.library.refresh(s.engine.alloc, ui.io orelse return, ui.presets.list.folder, st.model) catch {
        ui.status = "Choose a preset folder before saving patch sheets.";
    };
}
fn ready(ui: *Ui, s: *Session) bool {
    if (!Console.canChange(ui, s)) {
        ui.status = "Stop playback and recording and leave preview before changing the setup.";
        return false;
    }
    return true;
}
pub fn press(st: *State, ui: *Ui, s: *Session, act: Press) void {
    const i = st.index();
    const ch = st.channels[i];
    const track = Synth.existing(s, st.model, ch);
    const a = s.engine.alloc;
    const lib = &st.library;
    ui.status = "";
    if (act != .send) st.confirm = null;
    if (act != .load) st.replace = null;
    switch (act) {
        .model => |model| {
            st.choose(model);
            st.syncReturn(s);
        },
        .tab => |tab| {
            if (tab == .settings and st.model != .model_d) return;
            st.tab = tab;
            if (tab == .library) st.refresh(ui, s);
        },
        .control => {},
        .step => |up| {
            if (st.tab != .sheet) return;
            const place = st.selected;
            const v = st.sheet().values[place.r][place.i];
            const top = st.model.rows()[place.r].slots[place.i].max();
            st.edit(place, if (up) @min(top, v +| 1) else v -| 1);
        },
        .channel => |up| {
            st.channels[i] = if (up) ch +% 1 else ch -% 1;
            st.syncReturn(s);
        },
        .learn => {
            const profile = @import("../midi_profiles.zig").match(st.model.title()) orelse return;
            Ui.Discovery.profilePage(ui, s, profile);
            ui.discovery.opt.channel = ch;
            ui.draw(s);
        },
        .track, .all => {
            if (act == .track) if (track) |p| return Widget.open(ui, s, p.id);
            if (!ready(ui, s)) return;
            const midi = ui.midi orelse return;
            if (act == .all) {
                const first = Synth.installAll(s, midi, st.channels) catch |err| {
                    ui.status = switch (err) {
                        error.NoSuchPort => "Connect one of each synth before adding the group. No tracks added.",
                        error.AlreadyAdded => "All four tracks already exist for these channels.",
                        else => "Could not add all four tracks. Check available tracks and modules.",
                    };
                    return;
                };
                midi.outs(&s.goals);
                _ = midi.claim(Session.Pigeons.tend(s));
                const p = Widget.host(s, first) orelse return;
                Widget.open(ui, s, p.id);
                ui.mark(s);
                ui.status = "Analog tracks ready. Set the audio returns and enable NOTES only on the tracks you want to play.";
            } else {
                const d = Synth.panel(midi, st.model, ch) catch {
                    ui.status = "Connect one matching USB MIDI output, or use MIDI LEARN for a different interface.";
                    return;
                };
                Widget.install(ui, s, &d, s.open.strip) catch |e| return ui.say(e);
            }
        },
        .input => |up| {
            const n = &st.returns[i];
            n.* = if (up) @min(n.* + 1, @min(s.inputs, 256)) else n.* -| 1;
        },
        .apply_input => {
            if (!ready(ui, s)) return;
            const p = track orelse return;
            const n = st.returns[i];
            if (n > s.inputs) return;
            const next: i32 = if (n == 0) 0 else @as(i32, Module.wayFor(@intCast(n - 1), @intCast(n - 1))) + 1;
            if (p.get(1) != next) {
                s.history.mark(s) catch |e| return ui.say(e);
                p.set(1, next);
                ui.mark(s);
            }
            ui.status = if (n == 0) "Audio return off." else "Mono return selected. Monitor the signal in one place to avoid doubling.";
        },
        .name => {
            ui.typing = .patch_name;
            ui.text = lib.name;
        },
        .note => |line| {
            if (line >= 3) return;
            ui.typing = .{ .patch_note = line };
            ui.text = st.sheet().cables[line];
        },
        .page => |next| {
            if (next) {
                if (lib.first + visible < lib.names.items.len) lib.first += visible;
            } else lib.first -|= visible;
        },
        .refresh => st.refresh(ui, s),
        .save => {
            const name = std.mem.trim(u8, lib.name.text(), " ");
            if (name.len == 0) {
                ui.typing = .patch_name;
                ui.text = .{};
                ui.status = "Enter a new name, press Return and choose SAVE.";
                return;
            }
            Files.save(a, ui.io orelse return, ui.presets.list.folder, name, st.sheet().*) catch |e| {
                ui.status = if (e == error.PathAlreadyExists) "Name already in use. Enter another name to keep both versions." else "Check the patch name and preset folder.";
                return;
            };
            st.names[i] = .from(name);
            st.dirty[i] = false;
            lib.name = .{};
            st.refresh(ui, s);
            ui.status = "Saved local positions and cable notes. The hardware is unchanged.";
        },
        .load => |slot| {
            if (slot >= lib.names.items.len) return;
            if (st.dirty[i] and st.replace != slot) {
                st.replace = slot;
                ui.status = "Unsaved patch sheet. Confirm LOAD again to replace it or save a copy first.";
                return;
            }
            st.replace = null;
            const label = lib.names.items[slot];
            const data = Files.load(a, ui.io orelse return, ui.presets.list.folder, st.model, label.text()) catch {
                ui.status = "Cannot load this patch sheet. Check the model and file.";
                return;
            };
            st.sheet().* = data;
            st.names[i] = label;
            st.dirty[i] = false;
            st.tab = .sheet;
            ui.status = "Reference loaded. Match the positions on the hardware by hand.";
        },
        .device_id => |up| st.device_id = if (up) st.device_id +% 1 else st.device_id -% 1,
        .adjust => |d| {
            if (d.index >= params.len) return;
            const v = &st.values[d.index];
            v.* = if (d.up) @min(params[d.index].limit(), v.* +| 1) else v.* -| 1;
        },
        .review => |n| {
            if (st.tab != .settings or st.model != .model_d or n >= params.len or !ready(ui, s)) return;
            const out = Synth.Output.find(ui.midi orelse return, .model_d) orelse {
                ui.status = "Connect exactly one Model D USB output.";
                return;
            };
            st.confirm = .{ .index = n, .out = out, .value = st.values[n], .id = st.device_id, .since = @import("../midi.zig").now() };
            ui.status = "This changes one hardware global setting. Verify the device ID and value, then confirm within 15 seconds.";
        },
        .cancel => {},
        .send => {
            const d = st.confirm orelse return;
            st.confirm = null;
            if (st.tab != .settings or st.model != .model_d or !ready(ui, s)) return;
            const Midi = @import("../midi.zig");
            if (d.id != st.device_id or st.values[d.index] != d.value or Midi.now() -| d.since > @as(u64, @intFromFloat(15 * Midi.second())) or
                !(ui.midi orelse return).modelDSetting(d.out, d.id, params[d.index], d.value))
            {
                ui.status = "No setting sent. Review the port, device ID and proposed value again.";
                return;
            }
            ui.status = "One Model D setting queued. Check the hardware. No acknowledgement is expected.";
        },
    }
}
fn key(ui: *Ui, x: i32, y: i32, w: i32, text: []const u8, color: u32, on: bool, act: Press) void {
    ui.small(x, y, w, 35, text, color, on, .{ .preferences = .{ .synth = .{ .analog = act } } });
}
fn int(n: usize) i32 {
    return @intCast(n);
}
fn field(ui: *Ui, x: i32, y: i32, w: i32, text: []const u8, tint: u32, less: Press, more: Press) void {
    key(ui, x, y, 39, "-", tint, false, less);
    key(ui, x + w - 39, y, 39, "+", tint, false, more);
    ui.screen.center(.body, x + @divTrunc(w, 2), y + 17, tint, text, 0);
}
pub fn draw(st: *State, ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const tint = st.model.tint();
    ui.small(20, 109, 91, 35, "SYNTHS", style.dim, false, .{ .preferences = .{ .synth = .{ .model = ui.preferences.synth.model } } });
    var x: i32 = 119;
    for (std.enums.values(Model), [_]i32{ 129, 64, 89, 62 }) |model, w| {
        key(ui, x, 109, w, model.title(), model.tint(), st.model == model, .{ .model = model });
        x += w + 6;
    }
    const n: i32 = if (st.model == .model_d) 4 else 3;
    const tw = @min(157, @divTrunc(g.w - 519, n));
    for (std.enums.values(Tab), [_][]const u8{ "SETUP", "PATCH SHEET", "LIBRARY", "MODEL D MIDI" }, 0..) |tab, label, i| {
        if (int(i) >= n) break;
        key(ui, g.w - 14 - tw * (n - int(i)), 109, tw - 6, label, if (tab == .settings) style.cv else tint, st.tab == tab, .{ .tab = tab });
    }
    switch (st.tab) {
        .sheet => drawSheet(st, ui, tint),
        .library => drawLibrary(st, ui, tint),
        .settings => drawSettings(st, ui, tint),
        .setup => drawSetup(st, ui, s, tint),
    }
}
fn drawSetup(st: *State, ui: *Ui, s: *const Session, tint: u32) void {
    const g = &ui.screen;
    const w = @divTrunc(g.w - 56, 2);
    const l = 38;
    const r = l + w + 16;
    const inner = w - 36;
    const i = st.index();
    const track = Synth.existing(s, st.model, st.channels[i]);
    var buf: [128]u8 = undefined;
    for ([_]i32{ l, r }) |x| {
        g.rect(x - 18, 156, w, 432, style.deep);
        g.rect(x - 18, 156, w, 2, if (x == l) tint else style.audio);
    }
    g.text(.body, l, 176, tint, "BEHRINGER    /    ANALOG DESKTOPS");
    g.text(.small, l, 210, style.dim, "USB MIDI OUTPUT");
    g.text(.small, l + inner - 144, 210, style.dim, "CHANNEL      TRACK");
    for (std.enums.values(Model), 0..) |model, k| {
        const y = 234 + int(k) * 51;
        const out = if (ui.midi) |m| Synth.Output.find(m, model) else null;
        const existing = Synth.existing(s, model, st.channels[k]);
        key(ui, l, y, inner - 165, if (out) |d| style.fit(d.name.text(), style.small(inner - 181)) else model.title(), if (out != null) model.tint() else style.dim, model == st.model, .{ .model = model });
        g.center(.body, l + inner - 119, y + 18, style.bright, style.print(&buf, "{d}", .{@as(u8, st.channels[k]) + 1}), 0);
        g.center(.small, l + inner - 45, y + 18, if (existing != null) style.teal else style.dim, if (existing != null) "ADDED" else if (out != null) "READY" else "NO USB", 0);
    }
    g.rect(l, 441, inner, 1, style.edge);
    g.text(.body, l, 468, style.bright, "MIDI CHANNEL");
    field(ui, l + inner - 168, 459, 168, style.print(&buf, "{d}", .{@as(u8, st.channels[i]) + 1}), tint, .{ .channel = false }, .{ .channel = true });
    const half = @divTrunc(inner - 8, 2);
    key(ui, l, 530, half, "ADD ALL FOUR", style.teal, false, .all);
    key(ui, l + half + 8, 530, half, if (track == null) "ADD TRACK" else "OPEN TRACK", tint, true, .track);
    g.text(.body, r, 176, style.audio, "MONO AUDIO RETURN");
    g.text(.small, r, 210, style.dim, "Connect the synth's audio output to your interface.");
    const ret = st.returns[i];
    field(ui, r, 242, half, if (ret == 0) "OFF" else style.print(&buf, "IN {d}", .{ret}), style.audio, .{ .input = false }, .{ .input = true });
    if (track != null) key(ui, r + half + 8, 242, half, "SET RETURN", style.audio, false, .apply_input) else g.text(.small, r + half + 24, 254, style.dim, "Add a track first");
    const current = if (track) |p| Module.Pigeon.way(p) else null;
    g.text(.small, r, 298, style.bright, style.print(&buf, "Current   {s}      /      {d} inputs available", .{ if (current) |way| Module.wayName(way) else "OFF", s.inputs }));
    g.rect(r, 336, inner, 1, style.edge);
    g.text(.body, r, 359, tint, "PERFORMANCE");
    g.text(.small, r, 393, style.bright, switch (st.model) {
        .kobol => "Notes and pitch bend. Set oscillator shape on the panel.",
        .k2 => "Notes and pitch bend. Set both filters on the panel.",
        .model_d => "Notes, pitch bend and mod wheel. See MODEL D MIDI.",
        .cat => "In POLY, play two notes for high and low oscillator parts.",
    });
    g.text(.small, r, 427, style.dim, "Release the ribbon to center. Double-click to reset the knob.");
    g.text(.small, r, 461, style.dim, "Save knob positions and patch cables in the local library.");
    key(ui, r, 530, half, "MIDI LEARN", style.dim, false, .learn);
    key(ui, r + half + 8, 530, half, "PATCH SHEET", tint, false, .{ .tab = .sheet });
}

fn drawSheet(st: *State, ui: *Ui, tint: u32) void {
    const g = &ui.screen;
    const rows = st.model.rows();
    const data = st.sheet();
    const col = @divTrunc(g.w - 156, 8);
    const h = @min(125, @divTrunc(g.h - 257, int(rows.len)));
    var buf: [128]u8 = undefined;
    for (rows, 0..) |*r, n| {
        const y = 156 + int(n) * h;
        g.rect(20, y, 111, h - 4, style.deep);
        g.rect(20, y, 3, h - 4, tint);
        g.center(.small, 77, y + @divTrunc(h - 4, 2), tint, r.title, 0);
        for (r.slots, 0..) |ctl, j| {
            if (ctl.name.len == 0) continue;
            const x = 136 + int(j) * col;
            const mid = x + @divTrunc(col - 4, 2);
            const pl = Place{ .r = @intCast(n), .i = @intCast(j) };
            const selected = std.meta.eql(pl, st.selected);
            const value = data.values[n][j];
            const color = if (selected) style.bright else tint;
            g.rect(x, y, col - 4, h - 4, if (selected) style.raised else style.panel);
            if (selected) g.frame(x, y, col - 4, h - 4, tint);
            g.center(.small, mid, y + 12, style.bright, style.fit(ctl.name, style.small(col - 10)), 0);
            const tall = h >= 83;
            const fraction = @as(f32, @floatFromInt(value)) / @as(f32, @floatFromInt(@max(1, ctl.max())));
            if (tall and ctl.choices.len == 0) {
                Ui.Board.dial(ui, .{ .x = x + 2, .y = y + 18, .w = col - 8, .h = h - 42 }, fraction, tint);
            } else if (ctl.choices.len == 0) {
                g.rect(x + 9, y + h - 12, col - 22, 3, style.edge);
                g.rect(x + 9, y + h - 12, @intFromFloat(fraction * @as(f32, @floatFromInt(col - 22))), 3, tint);
            } else {
                const sw = @divTrunc(col - 21, int(ctl.choices.len));
                for (0..ctl.choices.len) |k| g.rect(x + 9 + int(k) * sw, y + h - 13, sw - 2, 4, if (k == value) tint else style.edge);
            }
            const label = if (ctl.choices.len != 0) ctl.choices[value] else style.print(&buf, "{d}", .{value});
            g.center(.small, mid, if (tall and ctl.choices.len != 0) y + @divTrunc(h, 2) else y + h - (if (tall) @as(i32, 18) else 25), color, style.fit(label, style.small(col - 9)), 0);
            ui.hit(x, y, col - 4, h - 4, .{ .preferences = .{ .synth = .{ .analog = .{ .control = pl } } } });
        }
    }
    const y = g.h - 91;
    const pl = st.selected;
    const chosen = rows[pl.r].slots[pl.i];
    const value = data.values[pl.r][pl.i];
    g.text(.small, 20, y + 13, tint, style.print(&buf, "{s}    /    {s}", .{ rows[pl.r].title, chosen.name }));
    field(ui, 270, y, 193, if (chosen.choices.len == 0) style.print(&buf, "{d}", .{value}) else chosen.choices[value], tint, .{ .step = false }, .{ .step = true });
    const name = st.names[st.index()].text();
    g.text(.small, 488, y + 13, style.dim, style.fit(if (name.len == 0) "Manual positions" else name, style.small(g.w - 712)));
    key(ui, g.w - 211, y, 191, if (st.dirty[st.index()]) "SAVE + CABLE NOTES *" else "SAVE + CABLE NOTES", tint, false, .{ .tab = .library });
}
fn drawLibrary(st: *State, ui: *Ui, tint: u32) void {
    const g = &ui.screen;
    const w = @divTrunc(g.w - 56, 2);
    const l = 38;
    const r = l + w + 16;
    const inner = w - 36;
    var buf: [144]u8 = undefined;
    for ([_]i32{ l, r }) |x| {
        g.rect(x - 18, 156, w, 432, style.deep);
        g.rect(x - 18, 156, w, 2, tint);
    }
    g.text(.body, l, 178, tint, style.print(&buf, "{s}    /    LOCAL SHEETS", .{st.model.title()}));
    key(ui, l + inner - 96, 169, 96, "REFRESH", style.dim, false, .refresh);
    const lib = &st.library;
    if (lib.names.items.len == 0) g.text(.small, l, 234, style.dim, "Save your first set of panel positions on the right.");
    for (lib.first..@min(lib.first + visible, lib.names.items.len)) |k| {
        const y = 215 + int(k - lib.first) * 48;
        g.text(.body, l, y + 9, style.bright, style.fit(lib.names.items[k].text(), style.body(inner - 105)));
        key(ui, l + inner - 96, y, 96, if (st.replace == k) "REPLACE?" else "LOAD", if (st.replace == k) style.cv else tint, false, .{ .load = k });
    }
    if (lib.names.items.len > visible) {
        key(ui, l, 530, 138, "PREVIOUS", style.dim, false, .{ .page = false });
        key(ui, l + 146, 530, 138, "NEXT", style.dim, false, .{ .page = true });
    }
    g.text(.body, r, 178, tint, "PATCH CABLES + NOTES");
    g.text(.small, r, 214, style.dim, "Record the output jack, destination and any adjustments.");
    for (&st.sheet().cables, 0..) |*label, k| {
        const typing = ui.typing == .patch_note and ui.typing.patch_note == k;
        const text = if (typing) ui.text.text() else label.text();
        key(ui, r, 244 + int(k) * 52, inner, if (typing) style.print(&buf, "{s}|", .{style.tail(text, style.small(inner - 25))}) else if (text.len != 0) text else style.print(&buf, "NOTE {d}", .{k + 1}), if (typing) tint else style.bright, false, .{ .note = @intCast(k) });
    }
    g.rect(r, 415, inner, 1, style.edge);
    const name = if (ui.typing == .patch_name) ui.text.text() else lib.name.text();
    key(ui, r, 451, inner, if (ui.typing == .patch_name) style.print(&buf, "{s}|", .{style.tail(name, style.small(inner - 25))}) else if (name.len != 0) name else "NEW SHEET NAME", tint, false, .name);
    const half = @divTrunc(inner - 10, 2);
    key(ui, r, 530, half, "PATCH SHEET", style.dim, false, .{ .tab = .sheet });
    key(ui, r + half + 10, 530, half, "SAVE", tint, true, .save);
}
fn settingsValue(which: usize, v: u7, buf: []u8) []const u8 {
    return switch (params[which]) {
        .priority => ([_][]const u8{ "Low", "High", "Last" })[v],
        .trigger => ([_][]const u8{ "Off", "1.05", "1.06" })[v],
        .curve => ([_][]const u8{ "Soft", "Medium", "Hard" })[v],
        .bend_mode => if (v == 0) "Fixed" else "Settable",
        .bend_range => style.print(buf, "{d} st", .{v}),
        .transpose => style.print(buf, "{d} st", .{@as(i32, v) - 12}),
    };
}
fn drawSettings(st: *State, ui: *Ui, tint: u32) void {
    const g = &ui.screen;
    const names = [_][]const u8{ "Key priority", "Multi trigger", "Pitch bend range", "MIDI transpose", "Modulation curve", "Pitch bend mode" };
    var buf: [96]u8 = undefined;
    const right = g.w - 378;
    g.rect(20, 156, right - 36, 432, style.deep);
    g.rect(right, 156, 358, 432, style.deep);
    g.text(.body, 42, 178, tint, "MODEL D    /    PROPOSED GLOBAL SETTINGS");
    g.text(.small, 42, 210, style.dim, "Values start at manual defaults. The panel does not read the synth.");
    for (names, 0..) |label, k| {
        const y = 245 + int(k) * 54;
        g.text(.body, 42, y + 9, style.bright, label);
        field(ui, right - 377, y, 205, settingsValue(k, st.values[k], &buf), tint, .{ .adjust = .{ .index = k, .up = false } }, .{ .adjust = .{ .index = k, .up = true } });
        key(ui, right - 152, y, 114, "REVIEW", style.dim, false, .{ .review = k });
    }
    const x = right + 20;
    g.text(.body, x, 178, style.cv, "SYSEX DEVICE ID");
    field(ui, x, 222, 318, style.print(&buf, "{d}", .{st.device_id}), style.cv, .{ .device_id = false }, .{ .device_id = true });
    g.text(.small, x, 279, style.dim, "Use the Poly Chain ID (0 to 15).");
    g.text(.small, x, 301, style.dim, "The MIDI note channel is separate.");
    g.rect(x, 343, 318, 1, style.edge);
    if (st.confirm) |c| {
        g.text(.body, x, 368, style.bright, style.fit(c.out.name.text(), style.body(309)));
        g.text(.body, x, 407, tint, names[c.index]);
        g.text(.body, x, 447, style.cv, settingsValue(c.index, c.value, &buf));
        key(ui, x, 523, 100, "CANCEL", style.dim, false, .cancel);
        key(ui, x + 110, 523, 208, "SEND TO MODEL D", style.red, false, .send);
    } else {
        g.text(.body, x, 368, style.bright, "One setting per send");
        g.text(.small, x, 410, style.dim, "Stop playback before reviewing.");
        g.text(.small, x, 438, style.dim, "Set Pitch bend mode to Settable");
        g.text(.small, x, 461, style.dim, "to use a custom range.");
        g.text(.small, x, 505, style.cv, "Changes affect the hardware.");
    }
}

test {
    _ = @import("analog_tests.zig");
}
