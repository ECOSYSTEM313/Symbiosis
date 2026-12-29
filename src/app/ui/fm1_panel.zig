//! The FM-1 front panel, shared by the detachable studio and instrument editors.
//! All controller assignments live in the project. The panel owns only its
//! display page, comparison patches and gestures, never a device pointer.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const Module = @import("../../rack/module.zig");
const Midi = @import("../midi.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const Panel = @This();

pub const width = 1000;
pub const height = 760;
const teal = 0x60e1ce;
const amber = 0xffbb72;
const pale = 0xdddedb;
const graph = 0x11171d;
const labels = [_][]const u8{ "1  VOICE", "2  A", "3  B", "4  C", "5  D", "6  FX" };
const controls = [_][]const u8{ "FX", "SEL", "ENV", "LFO", "EDIT", "GLO", "HOME", "SAVE", "ARP", "SEQ", "PLAY", "REC", "OCT-", "OCT+" };
const Op = enum(u8) { fx, sel, env, lfo, edit, glo, home, save, arp, seq, play, rec, oct_down, oct_up, previous, next, select, presets, store, recall, reset, create, eq, slot_down, slot_up };
const bank_start = 40;
const key_start = 64;
const memory_start = 96;
const memory_count = 8;
const natural = [_]u7{ 0, 2, 4, 6, 7, 9, 11, 12, 14, 16, 18, 19, 21, 23, 24, 26 };
const raised = [_]u7{ 1, 3, 5, 8, 10, 13, 15, 17, 20, 22, 25 };
const raised_x = [_]i32{ 0, 1, 2, 4, 5, 7, 8, 9, 11, 12, 14 };
const legends = [_][]const u8{ "OP1", "OP2", "OP3", "OP4", "OP5", "OP6", "PIT", "GLO", "MONO", "POLY", "" };
const Patch = [9]u8;
const Dial = struct { op: Op, start: i32, x: i32, y: i32 };
const Target = struct {
    module: *Module,
    index: usize,
    label: []const u8,
    fn share(t: Target) f32 {
        return std.math.clamp(t.module.shareAt(t.index, t.module.heard(t.index)), 0, 1);
    }
    fn touch(t: Target) Ui.Action {
        return .{ .knob = .{ .id = t.module.id, .index = t.index } };
    }
};
id: u32 = 0,
bank: u8 = 0,
second: bool = false,
octave: i8 = 0,
memory: u3 = 0,
patches: [memory_count]?Patch = @splat(null),
mouse: ?u7 = null,
held: [27]?u7 = @splat(null),
dial: ?Dial = null,
editing: bool = false,
host: bool = false,
show_main: bool = false,
rendered: u32 = 0,

pub fn first(s: *const Session) ?*Module {
    var fallback: ?*Module = null;
    for (s.patch.modules.items) |m| if (m.state == .pocket) {
        if (s.stripOf(m.id) == s.open.strip) return m;
        if (fallback == null) fallback = m;
    };
    return fallback;
}
fn subject(p: *const Panel, s: *const Session) ?*Module {
    const m = s.patch.find(p.id) orelse return null;
    return if (m.state == .pocket) m else null;
}
pub fn bind(ui: *Ui, s: *Session, id: u32) void {
    if (ui.fm_panel.id == id) return;
    resign(ui, s);
    ui.fm_panel = .{ .id = id, .host = ui.fm_panel.host };
    ui.status = "";
    ui.count = 0;
}
fn target(p: *const Panel, s: *const Session, m: *Module, i: usize) ?Target {
    if (p.bank == 0) return .{ .module = m, .index = i, .label = m.about.params[i].name };
    if (p.bank == 5) {
        const channel = s.strips.items[s.stripOf(m.id) orelse return null].channel;
        if (p.host and i >= 4) {
            const index = Module.Strip.eq_hz[i - 4];
            return .{ .module = channel, .index = index, .label = channel.about.params[index].name };
        }
        const k = if (i < 4) Module.Strip.eq_gain[i] else Module.first_send + i - 4;
        const names = [_][]const u8{ "Low", "Low mid", "High mid", "High", "Send A", "Send B", "Send C", "Send D" };
        return .{ .module = channel, .index = k, .label = names[i] };
    }
    const slot = &s.surface.banks[p.bank - 1].slots[i];
    const to = slot.resolve(s) orelse return null;
    return .{ .module = to, .index = slot.index, .label = if (slot.name.len != 0) slot.name.text() else to.about.params[slot.index].name };
}
fn actuator(id: u32, code: u8) Ui.Action {
    return .{ .fm1 = .{ .id = id, .what = .hardware, .code = code } };
}
fn action(id: u32, op: Op) Ui.Action {
    return actuator(id, @backingInt(op));
}
fn f(x: i32) f32 {
    return @floatFromInt(x);
}
// Low-level primitives use backing pixels. Layout and hit testing use points.
fn disc(g: *Screen, x: f32, y: f32, r: f32, color: u32, alpha: f32) void {
    g.disc(x * Screen.scale, y * Screen.scale, r * Screen.scale, color, alpha);
}
fn rounded(g: *Screen, x: i32, y: i32, w: i32, h: i32, r: i32, col: u32) void {
    g.rect(x + r, y, w - 2 * r, h, col);
    g.rect(x, y + r, w, h - 2 * r, col);
    for ([_]i32{ x + r, x + w - r }) |cx| for ([_]i32{ y + r, y + h - r }) |cy| disc(g, f(cx), f(cy), f(r), col, 1);
}
fn recess(g: *Screen, x: i32, y: i32, w: i32, h: i32, radius: i32) void {
    rounded(g, x, y + 1, w, h, radius, 0x737478);
    rounded(g, x, y - 1, w, h, radius, 0x090a0b);
    rounded(g, x + 2, y + 2, w - 4, h - 4, radius - 2, 0x252628);
}
fn encoder(ui: *Ui, x: i32, y: i32, name: []const u8, value: f32, color: u32, hit: ?Ui.Action) void {
    const g = &ui.screen;
    g.center(.body, x, y - 40, pale, name, 0);
    const cx = f(x);
    const cy = f(y);
    disc(g, cx + 3, cy + 4, 24, 0x151618, 0.67);
    disc(g, cx, cy, 23, 0x08090a, 1);
    disc(g, cx, cy - 1, 20, 0x64676a, 1);
    disc(g, cx, cy, 20, 0x111214, 1);
    for (0..28) |j| {
        const a = @as(f32, @floatFromInt(j)) * std.math.tau / 28;
        disc(g, cx + @cos(a) * 18, cy + @sin(a) * 18, 0.85, 0x444649, 1);
    }
    disc(g, cx - 1, cy - 1, 16.5, 0x070709, 1);
    disc(g, cx - 2, cy - 2, 15, 0x333437, 1);
    disc(g, cx - 3, cy - 4, 12.5, 0x393a3d, 1);
    if (hit) |h| {
        const a = value * 4.8 - 2.4;
        const z = Screen.scale;
        g.line((cx - 2 + @sin(a) * 9) * z, (cy - 2 - @cos(a) * 9) * z, (cx - 2 + @sin(a) * 14) * z, (cy - 2 - @cos(a) * 14) * z, 3 * z, color);
        ui.hit(x - 29, y - 27, 58, 54, h);
    }
}
fn button(ui: *Ui, x: i32, y: i32, w: i32, h: i32, op: Op, lit: bool, enabled: bool) void {
    const g = &ui.screen;
    rounded(g, x, y, w, h, 8, 0x08090b);
    rounded(g, x + 3, y + 3, w - 6, h - 7, 6, if (lit) 0x456862 else 0x37383b);
    rounded(g, x + 3, y + 5, w - 6, h - 9, 5, if (lit) 0x28423f else 0x202124);
    const ink: u32 = if (!enabled) 0x727479 else if (lit) teal else pale;
    const cx = x + @divTrunc(w, 2);
    const cy = y + @divTrunc(h, 2);
    if (op == .play) {
        g.center(.small, cx, cy - 7, ink, "PLAY", 0);
        g.rect(cx - 14, cy, 28, 1, ink);
        g.center(.small, cx, cy + 7, ink, "STOP", 0);
    } else g.center(.small, cx, cy, ink, controls[@backingInt(op)], 0);
    if (enabled) ui.hit(x, y, w, h, action(ui.fm_panel.id, op));
}
fn cap(ui: *Ui, m: *Module, x: i32, y: i32, k: u7, legend: []const u8) void {
    const g = &ui.screen;
    const p = &ui.fm_panel;
    const pitch = p.pitchOf(k);
    const on = m.state.pocket.lights[pitch / 64].load(.monotonic) & (@as(u64, 1) << @truncate(pitch)) != 0 or p.mouse == pitch or p.held[k] != null;
    rounded(g, x - 23, y, 46, 84, 23, 0x08090a);
    rounded(g, x - 19, y + 4, 38, 74, 19, if (on) 0x48817c else 0x414244);
    rounded(g, x - 19, y + 6, 38, 74, 19, if (on) 0x234846 else 0x222326);
    if (on) g.glow(f(x) * Screen.scale, f(y + 36) * Screen.scale, 21 * Screen.scale, teal, 0.36);
    rounded(g, x - 2, y + 21, 5, if (legend.len == 0) 43 else 23, 2, if (on) teal else 0xe2e1df);
    if (legend.len != 0) g.center(.small, x, y + 59, if (on) teal else 0xc2c4c7, legend, 0);
    ui.hit(x - 23, y, 46, 84, actuator(m.id, key_start + k));
}
fn lcd(ui: *Ui, s: *const Session, m: *Module, x: i32, y: i32) void {
    const g = &ui.screen;
    const p = &ui.fm_panel;
    var buf: [48]u8 = undefined;
    const bg = 0xc5e3ed;
    const ink = 0x123044;
    rounded(g, x - 31, y - 30, 215, 214, 28, 0x626365);
    rounded(g, x - 31, y - 32, 215, 215, 28, 0x090b0c);
    rounded(g, x - 2, y - 2, 158, 158, 4, 0x20262d);
    g.rect(x, y, 154, 154, bg);
    g.rect(x, y, 154, 25, ink);
    g.text(.body, x + 6, y + 5, 0xe5f6fc, style.fit(m.title(), 17));
    for (0..4) |i| {
        const j = i + if (p.second) @as(usize, 4) else 0;
        const to = p.target(s, m, j);
        const yy = y + 27 + @as(i32, @intCast(i)) * 25;
        if (i % 2 == 0) g.rect(x, yy, 154, 24, 0xb3d4e0);
        g.text(.small, x + 6, yy + 4, ink, if (to) |t| style.fit(t.label, 13) else "Unmapped");
        if (to) |t| {
            var printed: [16]u8 = undefined;
            g.center(.small, x + 126, yy + 9, ink, style.fit(panel.valueOf(t.module, t.index, &printed), 7), 0);
            g.rect(x + 6, yy + 18, 142, 3, 0x92b1bd);
            g.rect(x + 6, yy + 18, @intFromFloat(t.share() * 142), 3, 0x226877);
            ui.hit(x, yy, 154, 24, t.touch());
        }
    }
    g.rect(x, y + 128, 154, 26, ink);
    g.center(.small, x + 77, y + 141, 0xeafaff, style.print(&buf, "{s}   V{d}   OCT {d}   P{d}", .{ if (p.second) @as([]const u8, "B") else "A", m.get(8), p.octave, @as(u8, p.memory) + 1 }), 0);
    g.center(.value, x + 77, y + 207, 0xf2f2ed, "M-VAVE", 3);
}
fn isArp(s: *const Session, m: *const Module) ?*Module {
    const i = s.stripOf(m.id) orelse return null;
    for (s.patch.modules.items) |a| if (a.kind == .arpeggiator and s.stripOf(a.id) == i) return a;
    return null;
}
fn board(ui: *Ui, s: *const Session, m: *Module) void {
    const g = &ui.screen;
    const p = &ui.fm_panel;
    const t = 135;
    rounded(g, 47, t, 906, 536, 52, 0x07080a);
    rounded(g, 50, t, 900, 530, 50, 0x646566);
    rounded(g, 52, t + 3, 896, 524, 48, 0x363739);
    // A brushed top plate, slightly lighter along the center of the case.
    for (0..522) |k| {
        const y: i32 = @intCast(k);
        const corner = @max(0, 47 - @min(y, 521 - y));
        const inset = 47 - @as(i32, @intFromFloat(@sqrt(f(47 * 47 - corner * corner))));
        const v: u32 = @intCast(256 - @abs(y - 160) / 2);
        const tone = Screen.mix(0x212227, 0x49494b, v, 256);
        g.rect(53 + inset, t + 4 + y, 894 - 2 * inset, 1, if (k % 4 == 0) Screen.mix(tone, 0xe1e6e7, 4, 256) else tone);
    }
    if (s.stripOf(m.id)) |i| {
        const channel = s.strips.items[i].channel;
        encoder(ui, 124, t + 81, "MASTER", channel.shareAt(0, channel.heard(0)), pale, .{ .knob = .{ .id = channel.id, .index = 0 } });
    } else encoder(ui, 124, t + 81, "MASTER", 0, pale, null);
    encoder(ui, 220, t + 81, "SELECT", if (p.second) 1 else 0, teal, action(m.id, .select));
    encoder(ui, 124, t + 175, "PRESETS", @as(f32, @floatFromInt(p.memory)) / 7, amber, action(m.id, .presets));
    encoder(ui, 220, t + 175, "ALGORITHM", f(m.get(8) - 1) / 7, teal, .{ .knob = .{ .id = m.id, .index = 8 } });
    recess(g, 100, t + 225, 145, 47, 12);
    button(ui, 110, t + 231, 55, 35, .oct_down, p.octave < 0, true);
    button(ui, 180, t + 231, 55, 35, .oct_up, p.octave > 0, true);
    lcd(ui, s, m, 313, t + 67);
    for (0..4) |k| {
        const j = k + if (p.second) @as(usize, 4) else 0;
        const to = p.target(s, m, j);
        const names = [_][]const u8{ "KNOB 1", "KNOB 2", "KNOB 3", "KNOB 4" };
        encoder(ui, 558 + @as(i32, @intCast(k)) * 102, t + 81, names[k], if (to) |u| u.share() else 0, if (p.second) amber else teal, if (to) |u| u.touch() else null);
    }
    recess(g, 529, t + 144, 364, 128, 17);
    for (0..12) |k| {
        const op: Op = @fromBackingInt(@intCast(k));
        const lit = switch (op) {
            .fx => p.bank == 5,
            .sel => p.second,
            .home => p.bank == 0 and !p.second,
            .save => p.patches[p.memory] != null,
            .play => s.engine.playing.load(.acquire),
            .rec => s.recording(),
            .arp => if (isArp(s, m)) |a| !a.off.load(.monotonic) else false,
            else => false,
        };
        const enabled = !p.host or switch (op) {
            .play, .rec, .seq, .arp, .glo, .edit => false,
            else => true,
        };
        button(ui, 545 + @as(i32, @intCast(k % 6)) * 57, t + 155 + @as(i32, @intCast(k / 6)) * 56, 50, 49, op, lit, enabled);
    }
    recess(g, 80, t + 302, 840, 198, 34);
    for (raised, raised_x, legends) |k, i, name| cap(ui, m, 144 + i * 51, t + 314, k, name);
    for (natural, 0..) |k, i| cap(ui, m, 118 + @as(i32, @intCast(i)) * 51, t + 401, k, "");
    for ([_]f32{ 298, 450, 653, 805 }) |x| disc(g, x, t + 400, 2.4, 0x050609, 1);
    disc(g, 711, t + 208, 2.4, 0x050609, 1);
}
fn stripControls(ui: *Ui, s: *const Session, m: *Module) void {
    const p = &ui.fm_panel;
    const g = &ui.screen;
    var buf: [64]u8 = undefined;
    g.rect(0, 0, width, 38, 0x161d24);
    if (!p.host) {
        ui.small(16, 7, 25, 24, "<", style.dim, false, action(m.id, .previous));
        ui.small(226, 7, 25, 24, ">", style.dim, false, action(m.id, .next));
        g.center(.body, 134, 19, style.bright, m.title(), 0);
    }
    var left: i32 = 280;
    for (labels, 0..) |label, k| {
        if (p.host and k > 0 and k < 5) continue;
        const w: i32 = if (k == 0) 86 else if (k == 5) 68 else 52;
        ui.small(left, 7, w, 24, label, if (p.bank == k) teal else style.dim, p.bank == k, actuator(m.id, bank_start + @as(u8, @intCast(k))));
        left += w + 4;
    }
    {
        const start: i32 = if (p.host) 522 else 756;
        g.text(.small, start - 56, 14, style.dim, "VOICES");
        for (1..9) |k| {
            ui.small(start + @as(i32, @intCast(k - 1)) * 28, 7, 25, 24, style.print(&buf, "{d}", .{k}), if (m.get(8) == k) teal else style.dim, m.get(8) == k, .{ .voice_count = .{ .id = m.id, .notes = @intCast(k) } });
        }
    }
    for (0..8) |i| {
        const x = 52 + @as(i32, @intCast(i)) * 113;
        const active = (i >= 4) == p.second;
        const ink: u32 = if (i < 4) teal else amber;
        rounded(g, x, 47, 105, 74, 8, if (active) 0x1b2830 else 0x151c23);
        if (active) g.rect(x + 9, 47, 87, 2, ink);
        if (p.target(s, m, i)) |to| {
            var printed: [16]u8 = undefined;
            const value = panel.valueOf(to.module, to.index, &printed);
            g.center(.small, x + 52, 64, if (active) style.bright else style.dim, style.fit(to.label, 13), 0);
            g.knob(x + 30, 94, false, 0, to.share(), 0x3e494f, ink);
            g.center(if (value.len > 5) .small else .body, x + 77, 94, ink, style.fit(value, 7), 0);
            ui.hit(x, 47, 105, 74, to.touch());
        } else {
            g.center(.small, x + 52, 77, style.off, "UNMAPPED", 0);
            g.center(.small, x + 52, 96, style.dim, "+ LEARN", 0);
            ui.hit(x, 47, 105, 74, actuator(m.id, 112 + @as(u8, @intCast(i))));
        }
    }
}
fn footer(ui: *Ui, s: *const Session, m: *Module) void {
    const g = &ui.screen;
    const p = &ui.fm_panel;
    g.rect(0, 682, width, 78, 0x161d24);
    var buf: [48]u8 = undefined;
    g.text(.small, 30, 699, style.dim, "MEMORY");
    for (0..8) |k| {
        const ink: u32 = if (p.patches[k] != null) amber else style.dim;
        ui.small(86 + @as(i32, @intCast(k)) * 30, 691, 27, 26, style.print(&buf, "{d}", .{k + 1}), ink, k == p.memory, actuator(m.id, memory_start + @as(u8, @intCast(k))));
    }
    ui.small(340, 691, 67, 26, "STORE", amber, false, action(m.id, .store));
    ui.small(412, 691, 67, 26, "RECALL", if (p.patches[p.memory] != null) teal else style.dim, false, action(m.id, .recall));
    ui.small(484, 691, 64, 26, "INIT", style.dim, false, action(m.id, .reset));
    if (p.bank == 5) {
        if (s.stripOf(m.id)) |i| {
            const enabled = s.strips.items[i].channel.nearest(Module.Strip.eq_on) != 0;
            ui.small(561, 691, 96, 26, if (enabled) "EQ ON" else "EQ OFF", teal, enabled, action(m.id, .eq));
        }
    } else if (!p.host) {
        ui.small(559, 691, 22, 26, "<", style.dim, false, action(m.id, .slot_down));
        g.center(.small, 609, 704, style.bright, style.print(&buf, "SLOT {d}", .{@as(u8, ui.fm1_slot) + 1}), 0);
        ui.small(637, 691, 22, 26, ">", style.dim, false, action(m.id, .slot_up));
    }
    if (!p.host) {
        ui.small(668, 691, 74, 26, "OPEN", teal, false, .{ .fm1 = .{ .id = m.id, .what = .read } });
        ui.small(747, 691, 100, 26, if (m.kind == .fm1_pocket) "SAVE TONE" else "SAVE NOTES", teal, false, .{ .fm1 = .{ .id = m.id, .what = if (m.kind == .fm1_pocket) .patch else .clip } });
        ui.small(852, 691, 119, 26, "EXPORT SOURCE", amber, false, .{ .fm1 = .{ .id = m.id, .what = .source } });
    } else {
        g.text(.small, 686, 699, style.dim, "SEL swaps knobs 1–4 and 5–8");
    }
    g.text(.small, 30, 733, if (ui.status.len != 0) teal else style.dim, style.fit(if (ui.status.len != 0) ui.status else if (p.host) "Click the keys to audition. PRESETS selects a local memory. SAVE stores it. ALGORITHM sets polyphony." else "TAB  Swap encoders     1–6  Mappings     [ ]  Octave     Z–M  Play     SHIFT  Fine     SPACE  Play / stop", 126));
}
pub fn draw(ui: *Ui, s: *Session, host: bool) void {
    const g = &ui.screen;
    if (!g.ensure()) return;
    ui.count = 0;
    ui.window = null;
    ui.fm_panel.host = host;
    g.rect(0, 0, width, height, graph);
    if (ui.fm_panel.subject(s) == null) bind(ui, s, if (first(s)) |u| u.id else 0);
    const m = ui.fm_panel.subject(s) orelse {
        g.center(.value, 500, 320, style.bright, "FM-1 STUDIO", 2);
        g.center(.body, 500, 360, style.dim, "Add a new instrument track to start.", 0);
        ui.small(395, 389, 210, 34, "+ PULSAR 8", teal, false, action(0, .create));
        g.center(.small, 500, 450, style.dim, ui.status, 0);
        return;
    };
    ui.fm_panel.rendered = m.id;
    stripControls(ui, s, m);
    board(ui, s, m);
    footer(ui, s, m);
}

fn pitchOf(p: *const Panel, k: u7) u7 {
    return @intCast(53 + @as(i16, k) + 12 * @as(i16, p.octave));
}
fn send(s: *Session, pitch: u7, on: bool) void {
    _ = s.engine.typed.push(.{ .time = Midi.now(), .on = on, .pitch = pitch, .velocity = if (on) 104 else 0 });
}
fn still(p: *const Panel, pitch: u7) bool {
    if (p.mouse == pitch) return true;
    for (p.held) |v| if (v == pitch) return true;
    return false;
}
fn release(p: *Panel, s: *Session, slot: *?u7) void {
    const pitch = slot.* orelse return;
    slot.* = null;
    if (!p.still(pitch)) send(s, pitch, false);
}
fn strike(ui: *Ui, s: *Session, owner: *Ui, k: u7, mouse: bool) void {
    const p = &ui.fm_panel;
    const m = p.subject(s) orelse return;
    const i = s.stripOf(m.id) orelse return;
    if (s.open.strip != i) {
        if (s.recording() or ui.view_locked or owner.view_locked or owner.set_list.on) {
            ui.status = "Select this instrument track before playing.";
            return;
        }
        owner.select(s, i);
    }
    const pitch = p.pitchOf(k);
    const slot = if (mouse) &p.mouse else &p.held[k];
    if (slot.* == pitch) return;
    p.release(s, slot);
    if (s.engine.typed.free() < 32) return;
    if (!p.still(pitch)) send(s, pitch, true);
    slot.* = pitch;
}
pub fn up(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const p = &ui.fm_panel;
    p.release(s, &p.mouse);
    p.dial = null;
    if (p.editing) {
        p.editing = false;
        if (ui.drag == .knob) ui.up(s, x, y) else mark(ui, s);
    }
}
pub fn resign(ui: *Ui, s: *Session) void {
    const p = &ui.fm_panel;
    for (&p.held) |*slot| p.release(s, slot);
    up(ui, s, -1, -1);
}
fn mark(ui: *Ui, s: *Session) void {
    if (!s.hands.writing() and !s.trail.on()) s.history.mark(s) catch |e| ui.say(e);
}
fn switchPage(ui: *Ui, k: u8) void {
    const p = &ui.fm_panel;
    if (p.host and k > 0 and k < 5) return;
    p.bank = k;
    p.second = false;
    ui.status = if (k > 0 and k < 5) "Choose an empty slot to learn a control. Edit this bank in Controls." else if (k == 5) (if (p.host) "FX   /   EQ gain and frequency. Switch EQ ON below to hear the four bands." else "FX   /   Channel EQ gain and sends. Switch EQ ON below to hear the four bands.") else "";
}
fn selectMemory(ui: *Ui, n: u3) void {
    ui.fm_panel.memory = n;
    ui.status = if (ui.fm_panel.patches[n] == null) "Empty window memory. SAVE stores all eight controls and the voice count." else "Memory selected. RECALL applies it to this instrument.";
}
fn store(ui: *Ui, m: *Module) void {
    const p = &ui.fm_panel;
    var a: Patch = undefined;
    for (&a, 0..) |*v, i| v.* = @intCast(m.get(i));
    p.patches[p.memory] = a;
    ui.status = "Stored for this window and instrument. Export the sound to keep it after switching or closing.";
}
fn restore(ui: *Ui, s: *Session, m: *Module, init: bool) void {
    const p = &ui.fm_panel;
    if (!init and p.patches[p.memory] == null) {
        ui.status = "This window memory is empty.";
        return;
    }
    for (0..9) |i| Session.Hands.pick(s, .{ .id = m.id, .index = @intCast(i) }, if (init) m.begins(i) else p.patches[p.memory].?[i]);
    mark(ui, s);
    switchPage(ui, 0);
}
fn cycle(ui: *Ui, s: *Session, owner: *Ui, by: i32) void {
    const list = s.patch.modules.items;
    const id = ui.fm_panel.id;
    const start = for (list, 0..) |m, i| {
        if (m.id == id) break i;
    } else return;
    for (1..list.len + 1) |k| {
        const j = if (by == 1) (start + k) % list.len else (start + list.len - k) % list.len;
        const m = list[j];
        if (m.state != .pocket or m.id == id) continue;
        bind(ui, s, m.id);
        if (s.stripOf(m.id)) |idx| owner.select(s, idx);
        break;
    }
}
fn create(ui: *Ui, s: *Session, owner: *Ui) !void {
    const before = s.open;
    const index = try s.addTrack(.midi);
    errdefer {
        s.removeStrip(index) catch {};
        s.show(before);
    }
    const m = try s.load(index, .{ .kind = .fm1_pocket }, null);
    try s.newClip(.{ .strip = index, .scene = 0 });
    owner.select(s, index);
    bind(ui, s, m.id);
    mark(ui, s);
}
fn invoke(ui: *Ui, s: *Session, owner: *Ui, op: Op) void {
    const p = &ui.fm_panel;
    const locked = ui.view_locked or owner.view_locked;
    const blocked = locked or owner.drag != .none or owner.typing != .none or owner.preferences.current != null or owner.finder.on or owner.stage.on or owner.set_list.on;
    if (op == .create) {
        if (!blocked and !s.recording() and !s.mix.preview) ui.say(create(ui, s, owner));
        return;
    }
    const m = p.subject(s) orelse return;
    const i = s.stripOf(m.id);
    switch (op) {
        .create => unreachable,
        .eq => if (i) |track| {
            const channel = s.strips.items[track].channel;
            const index = Module.Strip.eq_on;
            Session.Hands.pick(s, .{ .id = channel.id, .index = index }, 1 - channel.baseNearest(index));
            mark(ui, s);
        },
        .slot_up, .slot_down => if (!locked and !p.host) {
            if (op == .slot_up) owner.fm1_slot +%= 1 else owner.fm1_slot -%= 1;
            ui.fm1_slot = owner.fm1_slot;
        },
        .home => switchPage(ui, 0),
        .fx => switchPage(ui, if (p.bank == 5) 0 else 5),
        .env, .lfo => {
            switchPage(ui, 0);
            p.second = op == .lfo;
        },
        .sel, .select => p.second = !p.second,
        .presets => selectMemory(ui, p.memory +% 1),
        .save, .store => store(ui, m),
        .recall, .reset => if (!locked) restore(ui, s, m, op == .reset),
        .oct_down => p.octave = @max(-2, p.octave - 1),
        .oct_up => p.octave = @min(2, p.octave + 1),
        .play => if (!p.host) {
            if (owner.set_list.on) Ui.Show.key(owner, s, ' ', .{}) else owner.playOrStop(s);
        },
        .rec => if (!p.host and !owner.set_list.on and i == s.open.strip) ui.say(s.record()),
        .previous, .next => if (!p.host and !blocked and !s.recording()) cycle(ui, s, owner, if (op == .next) 1 else -1),
        .arp, .seq, .edit, .glo => {
            if (p.host or blocked) return;
            const track = i orelse return;
            if (s.recording() and track != s.open.strip) return;
            owner.select(s, track);
            if (op == .arp) {
                if (s.recording() or s.mix.preview or s.strips.items[track].under != 0) return;
                if (isArp(s, m)) |a| a.off.store(!a.off.load(.monotonic), .monotonic) else {
                    _ = s.load(track, .{ .kind = .arpeggiator }, null) catch |e| return ui.say(e);
                }
                owner.mark(s);
                return;
            }
            p.show_main = true;
            if (op == .glo) {
                if (p.bank > 0 and p.bank < 5) owner.controls_page.selected.bank = @intCast(p.bank - 1);
                owner.controls_page.page = .custom;
                owner.visit(s, .controls);
            } else {
                owner.visit(s, .grid);
                owner.low = true;
                if (op == .edit) owner.show(s, m.id) else {
                    owner.tab = .clip;
                    owner.showTracker(s, true);
                }
            }
        },
    }
}
pub fn down(ui: *Ui, s: *Session, owner: *Ui, x: i32, y: i32, clicks: usize) void {
    up(ui, s, x, y);
    if (owner.versions.waiting != null) return;
    const p = &ui.fm_panel;
    const h = (ui.over(x, y) orelse return).*;
    ui.status = "";
    if (h.action == .fm1) {
        const a = h.action.fm1;
        if (a.id != p.id) return;
        if (a.what != .hardware) {
            if (!p.host and !ui.view_locked and !owner.view_locked and owner.wants == null and !s.recording() and !owner.navigationBlocked()) {
                if (p.subject(s) == null) return;
                p.show_main = true;
                owner.wants = .{ .fm1 = a };
                ui.status = "Continue in the main window.";
            }
            return;
        }
        const k = a.code;
        if (k >= 112) {
            if (p.bank < 1 or p.bank > 4 or k >= 120 or p.host or ui.view_locked or owner.view_locked or owner.map.on or owner.navigationBlocked() or owner.drag != .none or owner.typing != .none) return;
            p.show_main = true;
            owner.controls_page.selected = .{ .bank = @intCast(p.bank - 1), .slot = @intCast(k - 112) };
            owner.controls_page.device = p.id;
            Ui.Board.press(owner, s, .learn, h.at, x, y, false);
            ui.status = "Click the control to assign in the main window.";
        } else if (k >= memory_start) {
            selectMemory(ui, @truncate(k - memory_start));
        } else if (k >= key_start) {
            if (k - key_start < 27) strike(ui, s, owner, @intCast(k - key_start), true);
        } else if (k >= bank_start) {
            if (k - bank_start < 6) switchPage(ui, k - bank_start);
        } else {
            const op: Op = @fromBackingInt(k);
            if (op == .presets or op == .select) p.dial = .{ .op = op, .start = if (op == .presets) p.memory else @intFromBool(p.second), .x = x, .y = y };
            invoke(ui, s, owner, op);
        }
        return;
    }
    const m = p.subject(s) orelse return;
    if (m.id != p.rendered) return;
    if (h.action == .knob) {
        const k = h.action.knob;
        const dest = s.patch.find(k.id) orelse return;
        if (k.index >= dest.about.params.len) return;
        if (k.id != m.id or k.index != 8) {
            var valid = if (s.stripOf(m.id)) |i| s.strips.items[i].channel == dest and k.index == 0 else false;
            for (0..8) |index| {
                const t = p.target(s, m, index) orelse continue;
                if (t.module == dest and t.index == k.index) valid = true;
            }
            if (!valid) return;
        }
    } else if (h.action != .voice_count or h.action.voice_count.id != m.id) return;
    ui.down(s, x, y, clicks);
    p.editing = true;
}
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const p = &ui.fm_panel;
    if (p.mouse != null) {
        const h = ui.over(x, y) orelse {
            p.release(s, &p.mouse);
            return;
        };
        if (h.action == .fm1 and h.action.fm1.code >= key_start and h.action.fm1.code < key_start + 27)
            strike(ui, s, ui, @intCast(h.action.fm1.code - key_start), true);
    } else if (p.dial) |d| {
        const n = d.start + @divTrunc(x - d.x + d.y - y, 18);
        if (d.op == .presets) selectMemory(ui, @intCast(@mod(n, 8))) else p.second = @mod(n, 2) == 1;
    } else if (p.editing and ui.drag == .knob) ui.move(s, x, y);
}
pub fn wheel(ui: *Ui, s: *Session, owner: *Ui, x: i32, y: i32, delta: i32) void {
    if (delta == 0 or ui.fm_panel.editing or ui.fm_panel.mouse != null) return;
    const h = ui.over(x, y) orelse return;
    if (h.action == .knob) {
        down(ui, s, owner, x, y, 1);
        move(ui, s, x, y - delta);
        up(ui, s, x, y);
    } else if (h.action == .fm1 and h.action.fm1.code == @backingInt(Op.presets)) {
        selectMemory(ui, if (delta > 0) ui.fm_panel.memory +% 1 else ui.fm_panel.memory -% 1);
    }
}
pub fn key(ui: *Ui, s: *Session, owner: *Ui, ch: u16, on: bool) void {
    const p = &ui.fm_panel;
    if (ch > 127) return;
    const c = switch (ch) {
        '<' => @as(u8, ','),
        '>' => '.',
        ':' => ';',
        '?' => '/',
        '{' => '[',
        '}' => ']',
        else => std.ascii.toLower(@intCast(ch)),
    };
    if (std.mem.findScalar(u8, "zsxdcfvbhnjm,l.;/", c)) |i| {
        if (!on) p.release(s, &p.held[i]) else if (owner.versions.waiting == null) strike(ui, s, owner, @intCast(i), false);
        return;
    }
    if (!on or p.editing or owner.versions.waiting != null) return;
    switch (c) {
        '1'...'6' => switchPage(ui, c - '1'),
        '\t' => invoke(ui, s, owner, .sel),
        '[' => invoke(ui, s, owner, .oct_down),
        ']' => invoke(ui, s, owner, .oct_up),
        ' ' => invoke(ui, s, owner, .play),
        27 => resign(ui, s),
        else => {},
    }
}

test "FM-1 Studio clicks every key, shares pitches and releases through octave and focus changes" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(width, height);
    draw(ui, s, false);
    try std.testing.expect(first(s) == null);
    down(ui, s, ui, 500, 405, 1);
    up(ui, s, 500, 405);
    draw(ui, s, false);
    const p = &ui.fm_panel;
    const m = p.subject(s) orelse return error.NoPulsar;
    try std.testing.expectEqual(.fm1_pocket, m.kind);
    for (0..27) |k| {
        const at = for (ui.hits[0..ui.count]) |h| {
            if (std.meta.eql(h.action, actuator(m.id, key_start + @as(u8, @intCast(k))))) break h.at;
        } else return error.MissingKey;
        down(ui, s, ui, at.x + 23, at.y + 42, 1);
        const on = s.engine.typed.pop() orelse return error.NoStrike;
        try std.testing.expect(on.on and on.pitch == 53 + k);
        up(ui, s, at.x + 23, at.y + 42);
        const off = s.engine.typed.pop() orelse return error.NoRelease;
        try std.testing.expect(!off.on and off.pitch == on.pitch);
    }
    down(ui, s, ui, 118, 575, 1);
    key(ui, s, ui, 'z', true);
    up(ui, s, 0, 0);
    try std.testing.expect(s.engine.typed.pop().?.on and s.engine.typed.pop() == null);
    key(ui, s, ui, ']', true);
    key(ui, s, ui, 'Z', false);
    const off = s.engine.typed.pop().?;
    try std.testing.expect(!off.on and off.pitch == 53);
    key(ui, s, ui, 'b', true);
    try std.testing.expectEqual(72, s.engine.typed.pop().?.pitch);
    resign(ui, s);
    try std.testing.expect(!s.engine.typed.pop().?.on and s.engine.typed.pop() == null);
}
test "FM-1 Studio encoder pages, mapped control, recall, lock and arpeggiator" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const owner = t.ui;
    const ui = try std.testing.allocator.create(Ui);
    defer std.testing.allocator.destroy(ui);
    ui.* = .{ .io = std.testing.io };
    defer ui.deinit(t.s);
    const s = t.s;
    const m = try s.load(0, .{ .kind = .fm1_pocket }, null);
    ui.screen.resize(width, height);
    draw(ui, s, false);
    try std.testing.expectEqual(m.id, ui.fm_panel.id);
    key(ui, s, owner, '\t', true);
    draw(ui, s, false);
    try std.testing.expectEqual(4, ui.over(558, 216).?.action.knob.index);
    down(ui, s, owner, 558, 216, 1);
    move(ui, s, 558, 0);
    up(ui, s, 558, 0);
    try std.testing.expect(m.get(4) > 64);
    try std.testing.expectEqual(64, m.get(0));
    try std.testing.expect(s.surface.banks[1].slots[0].bind(s, m.id, 2));
    key(ui, s, owner, '3', true);
    draw(ui, s, false);
    try std.testing.expectEqual(2, ui.over(558, 216).?.action.knob.index);
    wheel(ui, s, owner, 558, 216, -50);
    const saved = m.get(2);
    try std.testing.expect(saved < 64);
    down(ui, s, owner, 965, 19, 1);
    up(ui, s, 965, 19);
    try std.testing.expectEqual(8, m.get(8));
    invoke(ui, s, owner, .save);
    m.set(2, 64);
    m.set(8, 1);
    owner.view_locked = true;
    invoke(ui, s, owner, .recall);
    try std.testing.expectEqual(64, m.get(2));
    owner.view_locked = false;
    invoke(ui, s, owner, .recall);
    try std.testing.expectEqual(saved, m.get(2));
    try std.testing.expectEqual(8, m.get(8));
    invoke(ui, s, owner, .arp);
    const a = isArp(s, m) orelse return error.MissingArpeggiator;
    try std.testing.expect(!a.off.load(.monotonic));
    invoke(ui, s, owner, .arp);
    try std.testing.expect(a.off.load(.monotonic));
    try std.testing.expect(s.patch.find(m.id) == m);
    const i = try s.addTrack(.midi);
    const next = try s.load(i, .{ .kind = .fm1_wheel }, null);
    invoke(ui, s, owner, .next);
    try std.testing.expectEqual(next.id, ui.fm_panel.id);
    try std.testing.expect(ui.fm_panel.patches[0] == null);
    draw(ui, s, false);
    down(ui, s, owner, 648, 700, 1);
    try std.testing.expectEqual(1, owner.fm1_slot);
    invoke(ui, s, owner, .fx);
    draw(ui, s, false);
    const channel = s.strips.items[i].channel;
    const before = channel.get(Module.Strip.eq_on);
    down(ui, s, owner, 610, 701, 1);
    try std.testing.expectEqual(1 - before, channel.get(Module.Strip.eq_on));
    try std.testing.expectEqual(Module.first_send, ui.over(527, 84).?.action.knob.index);
}
