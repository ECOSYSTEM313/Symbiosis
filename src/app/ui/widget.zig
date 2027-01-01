//! Track hardware view. All sound, automation and step data belong to
//! ordinary devices and clips. This view only remembers editing choices.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const Device = @import("../widget.zig");
const Sh = @import("../sh4d.zig");
const Kit = @import("../sh4d_kit.zig");
const cap = @import("touch_grid.zig").cap;
const Steps = @import("../widget_steps.zig");
const style = @import("style.zig");
const Area = style.Area;
const CourierPanel = @import("courier.zig");
const Console = @import("console.zig");

pub const Press = union(enum) {
    open: u32,
    part: u8,
    pad: u7,
    step: u4,
    octave: i8,
    page: i8,
    velocity: i8,
    gate: i8,
    scene: i8,
    launch,
    notes,
    audio,
    bank: u8,
    fx,
    effect: enum { echo, reverb, next },
    knob: Ui.Setting,
    edit: u32,
    blank,
};
const Choice = struct {
    id: u32 = 0,
    seq: Steps.State = .{},
    base: u7 = 36,
    bank: u8 = 0,
    fx: bool = false,
    effect: usize = 0,
    fn init(p: *const Module) Choice {
        const kit = p.state.pigeon.widget_kit;
        return .{ .id = p.id, .seq = .{ .pitch = if (kit) 36 else 60, .gate = if (kit) 50 else 90 }, .base = if (kit) 36 else 60 };
    }
};
choices: [6]Choice = @splat(.{}),

/// Re-discover hardware from the track each frame. Undo can replace
/// every module, so no address from the graph lives in the UI state.
pub fn host(s: *const Session, i: usize) ?*Module {
    if (i >= s.strips.items.len or s.strips.items[i].sort() != .midi or s.strips.items[i].under != 0) return null;
    var room: [Session.longest]u32 = undefined;
    for (s.instrument(i, &room)) |id| {
        const m = s.patch.find(id) orelse continue;
        if (m.kind == .pigeon and m.state.pigeon.layer == 0) return m;
    }
    return null;
}
fn selected(ui: *Ui, p: *const Module) *Choice {
    const index = @min(5, p.state.pigeon.widget_part);
    const slot = &ui.controls_page.widget.choices[index];
    if (slot.id != p.id) slot.* = Choice.init(p);
    if (p.state.pigeon.widget_kit) {
        const pad: u7 = @intCast(@min(Kit.all.len - 1, p.chosen));
        slot.seq.pitch = 36 + pad;
        slot.base = if (pad >= 16) 52 else 36;
    }
    return slot;
}
pub fn open(ui: *Ui, s: *Session, id: u32) void {
    const i = s.stripOf(id) orelse return;
    if (host(s, i) == null) return;
    if (ui.preferences.current != null) Ui.Preferences.close(ui, s);
    if (ui.view != .controls) ui.visit(s, .controls);
    ui.select(s, i);
    ui.controls_page.page = .widget;
    ui.controls_page.learning = null;
    ui.draw(s);
}

pub fn install(ui: *Ui, s: *Session, d: *const Device.Device, which: ?usize) !void {
    if (!Console.canChange(ui, s)) return error.Busy;
    try s.history.mark(s);
    const i = try Device.install(s, d, which);
    if (ui.midi) |m| {
        if (d.links() > 0) if (Device.inputPort(m, d.input.text())) |from| {
            if (!m.slots.getPtr(.in).items[from].use.remote) m.flip(.in, from, .remote);
        };
        m.outs(&s.goals);
        _ = m.claim(Session.Pigeons.tend(s));
        Ui.Map.tick(ui, s, m);
    }
    const p = host(s, i) orelse return error.Gone;
    open(ui, s, p.id);
    ui.mark(s);
    ui.status = "Widget ready. Verify the output and values before enabling notes or arming a page.";
}

pub fn drop(ui: *Ui, s: *Session, path: []const u8, x: i32, y: i32) !void {
    const a = s.engine.alloc;
    const bytes = try std.Io.Dir.cwd().readFileAlloc(ui.io orelse return error.NoPreferences, path, a, .limited(128 * 1024));
    defer a.free(bytes);
    const d = Device.parse(a, bytes, ui.midi) catch {
        ui.status = "Invalid widget. Check its version, labels, control numbers, colors and message templates.";
        return;
    };
    const target: ?usize = if (ui.aim(s, .{ .pick = .{ .item = .{ .kind = .pigeon } } }, x, y)) |goal| switch (goal.to) {
        .cell => |a0| a0.strip,
        .chain => |a0| a0.strip,
        .lane => |a0| a0.strip,
        .rack => |a0| a0.strip,
        else => null,
    } else if (ui.view == .controls) s.open.strip else null;
    try install(ui, s, &d, target);
}

fn blank(ui: *Ui, s: *Session) !void {
    var d = Device.Device{ .name = .from("MIDI widget"), .out = .{}, .channel = 0, .count = 1 };
    d.pages[0].config.title = .from("CONTROL");
    // Empty message slots remain disabled until edited.
    try install(ui, s, &d, s.open.strip);
}

fn toggleReturn(ui: *Ui, s: *Session, p: *Module) void {
    if (!Console.canChange(ui, s)) {
        ui.status = "Stop playback and recording before changing the audio return.";
        return;
    }
    if (p.get(1) != 0) {
        p.set(1, 0);
        return;
    }
    const pair = p.state.pigeon.widget_pair;
    if (pair == 0) {
        ui.status = "Use ROUTE to select a mono or stereo RETURN on Homing Pigeon.";
        return;
    }
    const end = @as(usize, pair) * 2;
    if (end > s.inputs or (Sh.main(p.state.pigeon.name.text()) and !@import("sh4d.zig").inputReady(ui))) {
        ui.status = "Select the matching device in Settings first. Check the stereo inputs before monitoring.";
        return;
    }
    p.set(1, @intCast(1 + Module.wayFor(@intCast(end - 2), @intCast(end - 1))));
    ui.status = "Monitor this return only once. Enable NOTES to hear the instrument and leave USB In to MFX off.";
}

fn knob(ui: *Ui, s: *Session, k: Ui.Setting, a: Area, x: i32, y: i32, twice: bool) void {
    const m = s.patch.find(k.id) orelse return;
    if (k.index >= m.params.len or s.stripOf(m.id) != s.open.strip) return;
    const face = if (m.kind == .courier) m.state.courier.config.slots[k.index].style else Module.Courier.Style.knob;
    const base = m.shareAt(k.index, m.baseValue(k.index));
    const fader = face == .fader;
    ui.turn(.{ .setting = k }, base, x, y, if (fader) @floatFromInt(a.h) else 160);
    ui.drag.knob.vertical = fader;
    if (face == .button) {
        ui.dial(s, if (base < 0.5) 1 else 0);
    } else if (twice) {
        ui.dial(s, m.shareAt(k.index, @floatFromInt(m.begins(k.index))));
    } else if (fader) {
        ui.dial(s, std.math.clamp(@as(f32, @floatFromInt(a.y + a.h - y)) / @as(f32, @floatFromInt(a.h)), 0, 1));
    }
}

fn addEffect(ui: *Ui, s: *Session, k: Module.Kind, c: *Choice) void {
    if (!Console.canChange(ui, s)) {
        ui.status = "Stop playback before adding an effect.";
        return;
    }
    const m = s.load(s.open.strip, .{ .kind = k }, null) catch |err| return ui.say(err);
    _ = m.setNamed("MIX", 20);
    var room: [Session.longest]u32 = undefined;
    const list = s.chain(s.open.strip, &room);
    c.effect = std.mem.findScalar(u32, list, m.id) orelse 0;
    ui.status = "Effect added to the audio return. Use EDIT for all its settings.";
}

fn lane(s: *const Session, p: *const Module) u2 {
    return if (p.state.pigeon.widget_kit) Track.drum_lane else @intCast(s.lane());
}

pub fn press(ui: *Ui, s: *Session, action: Press, a: Area, x: i32, y: i32, twice: bool) void {
    if (ui.view_locked or ui.map.on) switch (action) {
        .part, .pad, .octave, .page, .gate, .velocity, .scene, .launch, .bank, .fx, .knob => {},
        else => return,
    };
    switch (action) {
        .open => |id| return open(ui, s, id),
        .blank => return if (!twice) ui.say(blank(ui, s)),
        else => {},
    }
    const p = host(s, s.open.strip) orelse return;
    const c = selected(ui, p);
    const kit = p.state.pigeon.widget_kit;
    switch (action) {
        .open, .blank => unreachable,
        .part => |part| {
            for (s.strips.items, 0..) |_, i| {
                const m = host(s, i) orelse continue;
                if (m.state.pigeon.widget_part == part and std.mem.eql(u8, p.state.pigeon.name.text(), m.state.pigeon.name.text())) {
                    ui.select(s, i);
                    return;
                }
            }
            ui.status = "This part is absent from the project.";
        },
        .pad => |pitch| {
            if (kit) {
                if (pitch < 36 or pitch >= 36 + Kit.all.len) return;
                p.chosen = pitch - 36;
            }
            c.seq.pitch = pitch;
            if (p.get(7) != 0) {
                ui.status = "Selected a pitch. Turn on NOTES to audition the hardware.";
            } else {
                if (kit and s.lane() != Track.drum_lane) s.pickLane(Track.drum_lane);
                Steps.preview(ui, s, pitch, c.seq.velocity);
            }
        },
        .step => |col| {
            if (s.recording()) {
                ui.status = "Finish recording before editing hits.";
                return;
            }
            _ = Steps.toggle(s, c.seq, lane(s, p), col) catch |err| return ui.say(err);
        },
        .octave => |by| {
            c.base = if (kit) (if (c.base == 36) @as(u7, 52) else 36) else @intCast(std.math.clamp(@as(i32, c.base) + 12 * @as(i32, by), 0, 112));
            c.seq.pitch = c.base;
            if (kit) p.chosen = c.base - 36;
        },
        .page => |by| Steps.turn(&c.seq, by),
        .velocity => |by| c.seq.velocity = @intCast(std.math.clamp(@as(i32, c.seq.velocity) + by, 1, 127)),
        .gate => |by| c.seq.gate = @intCast(std.math.clamp(@as(i32, c.seq.gate) + by, 5, 250)),
        .scene => |by| {
            ui.step(s, 0, by);
            c.seq.page = 0;
        },
        .launch => {
            if (s.at(s.open) == null) {
                ui.status = "Tap a step to create a clip first.";
                return;
            }
            if (s.strip().launched == s.open.scene and s.engine.playing.load(.acquire)) s.stop(s.open.strip) else s.launch(s.open);
        },
        .notes => if (!twice) {
            if (p.get(7) != 0 and Session.Pigeons.portOf(s, &p.state.pigeon.name) == null) {
                ui.status = "Connect the MIDI output or select one with ROUTE.";
                return;
            }
            p.set(7, if (p.get(7) == 0) 1 else 0);
            ui.status = if (p.get(7) == 0) "Notes on. Disable local or thru doubling on the synth." else "Hardware notes and return muted.";
        },
        .audio => if (!twice) toggleReturn(ui, s, p),
        .bank => |k| {
            c.bank = k;
            c.fx = false;
        },
        .fx => c.fx = true,
        .effect => |id| {
            if (id != .next) {
                if (!twice) addEffect(ui, s, if (id == .echo) .echo else .reverb, c);
            } else {
                var room: [Session.longest]u32 = undefined;
                const list = s.chain(s.open.strip, &room);
                if (list.len != 0) c.effect = (c.effect + 1) % list.len;
            }
        },
        .knob => |k| knob(ui, s, k, a, x, y, twice),
        .edit => |id| {
            if (s.stripOf(id) != s.open.strip) return;
            ui.visit(s, .grid);
            ui.low = true;
            ui.master = false;
            ui.show(s, id);
        },
    }
}

const ink = style.teal;
fn key(ui: *Ui, x: i32, y: i32, w: i32, h: i32, label: []const u8, color: u32, lit: bool, action: Press) void {
    ui.small(x, y, w, h, label, color, lit, .{ .board = .{ .widget = action } });
}
fn meterPair(ui: *Ui, x: i32, y: i32, w: i32, h: i32, caption: []const u8, color: u32, down: Press, up: Press) void {
    const n = @min(40, @divTrunc(w, 4));
    key(ui, x, y, n, h, "-", color, false, down);
    ui.screen.center(.small, x + @divTrunc(w, 2), y + @divTrunc(h, 2), style.bright, caption, 0);
    key(ui, x + w - n, y, n, h, "+", color, false, up);
}

fn padName(p: *const Module, n: u7, buf: []u8) []const u8 {
    if (p.state.pigeon.widget_kit) {
        const index = n - 36;
        if (index < 16 and p.state.pigeon.widget_pads[index].len != 0) return p.state.pigeon.widget_pads[index].text();
        return Kit.all[index].name;
    }
    const notes = [_][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
    return style.print(buf, "{s}{d}", .{ notes[n % 12], @as(i32, n / 12) - 1 });
}

fn pads(ui: *Ui, s: *const Session, p: *const Module, c: *const Choice, a: Area, color: u32) void {
    const g = &ui.screen;
    const kit = p.state.pigeon.widget_kit;
    var text: [32]u8 = undefined;
    const w = @min(@divTrunc(a.w, 3), @max(228, a.h + 48));
    const pad_w = @divTrunc(w - 4, 4);
    const pad_h = @divTrunc(a.h - 36, 4);
    const lane_ = lane(s, p);
    var active = std.StaticBitSet(128).empty;
    if (s.slot()) |slot| {
        for (slot.clip.notes()) |n| if (n.lane == lane_ and n.start < slot.clip.length()) {
            active.set(n.pitch);
        };
    }
    for (0..16) |i| {
        const note = @as(usize, c.base) + i;
        if (note > 127 or (kit and note >= 36 + Kit.all.len)) break;
        const n: u7 = @intCast(note);
        const x = a.x + pad_w * @as(i32, @intCast(i % 4));
        const y = a.y + pad_h * @as(i32, @intCast(3 - i / 4));
        const sel = n == c.seq.pitch;
        const filled = active.isSet(n);
        const area = Area{ .x = x, .y = y, .w = pad_w, .h = pad_h };
        const face = cap(g, area, color, filled, sel, ui.roll.held == n, false);
        const label = padName(p, n, &text);
        const tint: u32 = if (sel) style.back else if (filled) color else style.bright;
        const size = if (kit or label.len > 4) @import("../screen.zig").Face.small else .body;
        g.center(size, face.x + @divTrunc(face.w, 2), face.y + @divTrunc(face.h, 2), tint, style.fit(label, style.small(face.w - 6)), 0);
        if (filled) g.rect(x + 10, y + pad_h - 11, pad_w - 20, 2, if (sel) style.deep else color);
        ui.hit(x, y, pad_w, pad_h, .{ .board = .{ .widget = .{ .pad = n } } });
    }
    meterPair(ui, a.x, a.y + a.h - 32, 4 * pad_w - 4, 32, if (kit) (if (c.base == 36) "PADS 01-16" else "PADS 17-26") else "OCTAVE", color, .{ .octave = -1 }, .{ .octave = 1 });
    const x0 = a.x + w + 12;
    const right = a.x + a.w;
    const rw = right - x0;
    const width = @divTrunc(rw + 5, 8);
    const h = @divTrunc(a.h - 79, 2);
    const steps = Steps.cells(s, c.seq, lane_);
    const playing = Steps.playhead(s, c.seq);
    g.text(.body, x0, a.y + 8, color, style.fit(padName(p, c.seq.pitch, &text), style.body(rw - 324)));
    g.text(.small, x0 + 126, a.y + 10, style.dim, style.print(&text, "NOTE {d}", .{c.seq.pitch}));
    meterPair(ui, right - 176, a.y, 176, 31, style.print(&text, "PAGE {d}", .{@as(u16, c.seq.page) + 1}), style.dim, .{ .page = -1 }, .{ .page = 1 });
    for (steps, 0..) |v, i| {
        const x = x0 + width * @as(i32, @intCast(i % 8));
        const y = a.y + 37 + h * @as(i32, @intCast(i / 8));
        const lit = v != 0;
        const current = playing != null and playing.? == i;
        const area = Area{ .x = x, .y = y, .w = width, .h = h };
        const face = cap(g, area, color, false, lit, false, current);
        const tint: u32 = if (lit) style.back else if (i % 4 == 0) color else style.bright;
        g.center(.body, face.x + @divTrunc(face.w, 2), face.y + @divTrunc(face.h, 2), tint, style.print(&text, "{d:0>2}", .{@as(usize, c.seq.page) * 16 + i + 1}), 0);
        if (lit) g.rect(x + 10, y + h - 15, @divTrunc((width - 20) * @as(i32, v), 127), 3, style.deep);
        if (current) g.rect(x + 8, y + 6, width - 16, 5, style.cv);
        ui.hit(x, y, width, h, .{ .board = .{ .widget = .{ .step = @intCast(i) } } });
    }
    const edge = a.y + a.h - 32;
    const half = @divTrunc(rw - 18, 2);
    meterPair(ui, x0, edge, half, 32, style.print(&text, "VELOCITY {d}", .{c.seq.velocity}), style.dim, .{ .velocity = -5 }, .{ .velocity = 5 });
    meterPair(ui, right - half, edge, half, 32, style.print(&text, "GATE {d}%", .{c.seq.gate}), style.dim, .{ .gate = -5 }, .{ .gate = 5 });
}

fn control(ui: *Ui, m: *Module, index: usize, a: Area, color: u32) void {
    const g = &ui.screen;
    const slot = if (m.kind == .courier) &m.state.courier.config.slots[index] else null;
    const face = if (slot) |f| f.style else Module.Courier.Style.knob;
    const name = if (slot != null and slot.?.name.len > 0) slot.?.name.text() else m.about.params[index].name;
    const fraction = m.shareAt(index, m.heard(index));
    const action = Press{ .knob = .{ .id = m.id, .index = index } };
    const x = a.x + @divTrunc(a.w, 2);
    var buf: [16]u8 = undefined;
    const value = if (slot != null) CourierPanel.shown(m, index, m.nearest(index), &buf) else style.print(&buf, "{d}", .{m.nearest(index)});
    g.rect(a.x, a.y, a.w, a.h, style.panel);
    g.rect(a.x, a.y, a.w, 2, color);
    g.center(.small, x, a.y + 15, style.bright, style.fit(name, style.small(a.w - 8)), 0);
    const box = Area{ .x = a.x + 3, .y = a.y + 21, .w = a.w - 6, .h = a.h - 43 };
    switch (face) {
        .knob => Ui.Board.dial(ui, box, fraction, color),
        .fader => Ui.Board.fader(ui, .{ .x = box.x, .w = box.w, .y = box.y + 8, .h = box.h - 16 }, fraction, color),
        .button => key(ui, box.x, box.y + 4, box.w, box.h - 8, if (fraction >= 0.5) "ON" else "OFF", color, fraction >= 0.5, action),
    }
    g.center(.small, x, a.y + a.h - 12, color, value, 0);
    if (face != .button) ui.hit(a.x, a.y, a.w, a.h, .{ .board = .{ .widget = action } });
}

fn controls(ui: *Ui, s: *const Session, c: *Choice, a: Area, color: u32) void {
    var room: [Session.longest]u32 = undefined;
    var banks: [Device.max_pages]*Module = undefined;
    var count: usize = 0;
    for (s.devices(s.open.strip, &room)) |id| {
        const m = s.patch.find(id) orelse continue;
        if (m.kind != .courier or count >= banks.len) continue;
        banks[count] = m;
        count += 1;
    }
    var buf: [48]u8 = undefined;
    var at = a.x;
    const right = a.x + a.w;
    const fx = c.fx or count == 0;
    const w = @min(104, @divTrunc(a.w - 334, @as(i32, @intCast(@max(count, 1)))));
    const index = @min(c.bank, count -| 1);
    for (banks[0..count], 0..) |bank, i| {
        const cfg = &bank.state.courier.config;
        const name = if (cfg.title.len > 0) cfg.title.text() else style.print(&buf, "PAGE {d}", .{i + 1});
        key(ui, at, a.y, w - 4, 31, style.fit(name, style.small(w - 12)), if (cfg.accent != 0) cfg.accent else color, !fx and index == i, .{ .bank = @intCast(i) });
        at += w;
    }
    key(ui, at, a.y, 64, 31, "FX", style.audio, fx, .fx);
    const top = a.y + 39;
    const height = a.h - 39;
    var m: *Module = undefined;
    var hue = color;
    if (fx) {
        const effects = s.chain(s.open.strip, &room);
        if (effects.len == 0) {
            ui.screen.rect(a.x, top, a.w, height, style.panel);
            ui.screen.text(.body, a.x + 16, top + 15, style.bright, "FX on the audio return");
            ui.screen.text(.small, a.x + 16, top + 42, style.dim, "Select the interface and enable the return to process live audio.");
            key(ui, right - 275, top + 12, 122, 40, "+ ECHO", style.audio, false, .{ .effect = .echo });
            key(ui, right - 145, top + 12, 132, 40, "+ REVERB", style.audio, false, .{ .effect = .reverb });
            return;
        }
        if (at + 236 < right - 261) {
            key(ui, at + 70, a.y, 73, 31, "+ ECHO", style.audio, false, .{ .effect = .echo });
            key(ui, at + 148, a.y, 85, 31, "+ REVERB", style.audio, false, .{ .effect = .reverb });
        }
        m = s.patch.find(effects[c.effect % effects.len]) orelse return;
        hue = style.audio;
        key(ui, right - 196, a.y, 112, 31, style.fit(m.title(), 16), hue, false, .{ .effect = .next });
    } else {
        m = banks[index];
        const bank = m.state.courier;
        if (bank.config.accent != 0) hue = bank.config.accent;
        ui.small(right - 180, a.y, 96, 31, if (bank.armed()) "DISARM" else "ARM PAGE", style.red, bank.armed(), .{ .courier = .{ .id = m.id, .what = .arm } });
    }
    key(ui, right - 78, a.y, 78, 31, "EDIT", style.dim, false, .{ .edit = m.id });
    for (0..@min(8, m.params.len, m.about.params.len)) |i| {
        const k = if (fx) i else @as(usize, m.state.courier.config.order()[i]);
        if (!fx and m.state.courier.config.slots[k].mode == .off) continue;
        const cell = Ui.Board.column(a, i, 8);
        control(ui, m, k, .{ .x = cell.x, .w = cell.w, .y = top, .h = height }, hue);
    }
}

pub fn draw(ui: *Ui, s: *const Session, a: Area) void {
    const g = &ui.screen;
    const right = a.x + a.w;
    const p = host(s, s.open.strip) orelse {
        g.rect(a.x, a.y, a.w, a.h, style.deep);
        const x = a.x + @divTrunc(a.w, 2);
        const y = a.y + @divTrunc(a.h, 2);
        g.center(.stage, x, y - 74, style.bright, "Hardware widget", 0);
        g.center(.body, x, y - 34, style.dim, "Drop a .symbiosis-widget file here or connect a synth.", 0);
        key(ui, x - 203, y, 196, 44, "+ MIDI WIDGET", style.teal, false, .blank);
        ui.small(x + 7, y, 196, 44, "SH-4d SETUP", style.audio, false, .{ .preferences = .{ .page = .sh4d } });
        g.center(.small, x, y + 78, style.dim, "Each panel uses the track's MIDI clips, hardware output and audio return.", 0);
        return;
    };
    const d = p.state.pigeon;
    const c = selected(ui, p);
    const color = if (d.widget_color != 0) d.widget_color else ink;
    const y = a.y;
    var buf: [64]u8 = undefined;
    if (d.widget_part != 0) {
        for (Sh.parts, 0..) |name, i| {
            const w = @divTrunc(a.w - 478, 5);
            key(ui, a.x + w * @as(i32, @intCast(i)), y, w - 5, 35, name, Sh.colors[i], d.widget_part == i + 1, .{ .part = @intCast(i + 1) });
        }
    } else {
        g.text(.value, a.x, y + 9, color, style.fit(if (d.widget_name.len != 0) d.widget_name.text() else p.title(), style.body(a.w - 500)));
    }
    meterPair(ui, right - 471, y, 153, 35, style.print(&buf, "CLIP {d}", .{s.open.scene + 1}), style.dim, .{ .scene = -1 }, .{ .scene = 1 });
    const running = s.strip().launched == s.open.scene and s.engine.playing.load(.acquire);
    key(ui, right - 312, y, 78, 35, if (running) "STOP" else "LAUNCH", style.teal, running, .launch);
    key(ui, right - 228, y, 104, 35, if (p.get(7) != 0) "NOTES OFF" else "NOTES ON", color, p.get(7) == 0, .notes);
    key(ui, right - 118, y, 118, 35, if (Module.Pigeon.way(p)) |way| style.print(&buf, "IN {s}", .{Module.wayName(way)}) else if (d.widget_pair != 0) style.print(&buf, "+ IN {d}/{d}", .{ @as(u16, d.widget_pair) * 2 - 1, @as(u16, d.widget_pair) * 2 }) else "RETURN OFF", style.audio, p.get(1) != 0, .audio);
    const ph = std.math.clamp(@divTrunc(a.h * 53, 100), 162, @max(162, a.h - 176));
    pads(ui, s, p, c, .{ .x = a.x, .y = y + 46, .w = a.w, .h = ph }, color);
    const bottom = y + ph + 57;
    controls(ui, s, c, .{ .x = a.x, .y = bottom, .w = a.w, .h = a.y + a.h - bottom }, color);
    key(ui, right - 261, bottom, 59, 31, "ROUTE", style.dim, false, .{ .edit = p.id });
}
