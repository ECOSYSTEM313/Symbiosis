//! The detached console. All controls use the same channel addresses as the
//! rack, automation, mix memories and hardware surfaces.
const std = @import("std");
const Ui = @import("../ui.zig");
const Mix = Ui.Mix;
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const Module = @import("../../rack/module.zig");
const Strip = Module.Strip;
const Label = @import("../../rack/label.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const print = style.print;
const Area = style.Area;
const Column = Mix.Column;

const top = 42;
const bottom = 24;
const rail = 288;
const master = 132;
const frame = 0x111516;
const face = 0x292f31;
const well = 0x14191a;
const line = 0x40484a;
const ivory = 0xf4ead4;
const brass = 0xeeb875;
const muted = 0xacb5b2;
const bands = [_]u32{ 0xe48c69, 0xe7bd6b, 0x74c9ad, 0x8eb8ed };
const names = [_][]const u8{ "LF", "LM", "HM", "HF" };
const studio = @import("fx").studio;
const Model = @import("fx").heirloom.Model;
const Panel = @import("fx").heirloom.Panel;

fn fl(v: anytype) f32 {
    return @floatFromInt(v);
}

pub const Bank = struct {
    w: i32,
    step: i32,
    end: i32,
    count: i32,
    pub fn layout(ui: *const Ui, s: *const Session) Bank {
        var n: i32 = 0;
        // Frozen tracks have a replacement. Folding a group in the editor
        // should leave its member faders available here.
        for (s.strips.items) |*track| n += @intFromBool(track.under == 0);
        const available = ui.screen.w - rail - master - 16;
        const slots = @max(1, @min(n, @divTrunc(available, 130)));
        const step = @min(220, @divTrunc(available, slots));
        const w = slots * step;
        return .{ .w = w, .step = step, .end = @max(0, n * step - w), .count = n };
    }
};

// Keep the useful travel of the fader above 250 points even at 1000×640.
// Extra height uncovers a response graph and more insert slots first.
const Layout = struct {
    graph: i32,
    rows: i32,
    pitch: i32,
    send_h: i32,
    fn of(g: *const Screen) Layout {
        const extra: i32 = @max(0, g.h - 640);
        return .{
            .graph = if (extra < 46) 0 else @min(62, 30 + @divTrunc(extra - 46, 6)),
            .rows = std.math.clamp(2 + @divTrunc(extra - 36, 66), 2, 6),
            .pitch = if (extra >= 140) 21 else 18,
            .send_h = if (extra >= 100) 21 else 16,
        };
    }
    fn slots(l: Layout) i32 {
        return top + 96 + l.graph;
    }
    fn sends(l: Layout) i32 {
        return l.slots() + 18 + l.rows * l.pitch;
    }
    fn pan(l: Layout) i32 {
        return l.sends() + 4 * l.send_h;
    }
};

fn header(ui: *Ui, s: *const Session, bank: Bank) void {
    const g = &ui.screen;
    const scroll = ui.mix.scroll;
    var buf: [96]u8 = undefined;
    g.rect(0, 0, g.w, top - 6, 0x202627);
    g.rect(0, top - 6, g.w, 1, line);
    g.spaced(.body, 14, 10, ivory, "MIXER", 2);
    g.rect(73, 9, 1, 18, line);
    if (bank.end > 0) {
        const first = @divTrunc(scroll, bank.step) + 1;
        const last = @divTrunc(scroll + bank.w - 1, bank.step) + 1;
        ui.small(87, 7, 44, 22, "PREV", if (scroll == 0) style.off else muted, false, .{ .mix = .{ .scroll = @max(0, scroll - bank.w) } });
        g.center(.small, 190, 18, ivory, print(&buf, "{d} – {d}  /  {d}", .{ first, last, bank.count }), 0);
        ui.small(250, 7, 44, 22, "NEXT", if (scroll == bank.end) style.off else muted, false, .{ .mix = .{ .scroll = @min(bank.end, scroll + bank.w) } });
        const total = bank.w + bank.end;
        g.rect(8, g.h - bottom + 2, bank.w, 2, line);
        g.rect(8 + @divTrunc(scroll * bank.w, total), g.h - bottom + 2, @divTrunc(bank.w * bank.w, total), 2, brass);
    } else g.text(.small, 88, 12, muted, if (bank.count == 1) "1 CHANNEL" else print(&buf, "{d} CHANNELS", .{bank.count}));
    if (s.mix.preview) {
        g.text(.small, 316, 12, style.cv, "MIX PREVIEW");
        ui.small(413, 7, 60, 22, "KEEP", style.teal, false, .{ .mix = .keep });
        ui.small(481, 7, 60, 22, "CANCEL", style.cv, false, .{ .mix = .cancel });
    } else ui.small(316, 7, 102, 22, "PREVIEW MIX", brass, false, .{ .mix = .preview });
    if (ui.view_locked) g.text(.small, g.w - rail - 108, 12, style.cv, "VIEW LOCKED");
    g.spaced(.small, g.w - rail + 12, 12, brass, "SYMBIOSIS", 2);
    g.text(.small, g.w - 104, 12, muted, "CHANNEL STRIP");
    const help = "Click a name to inspect. Drag EQ dots for frequency and gain. Shift for fine changes. Double-click to reset. Scroll inserts to browse.";
    g.text(.small, 10, g.h - 16, muted, style.fit(if (ui.status.len != 0) ui.status else help, style.small(g.w - 20)));
}

fn choice(m: *const Module, index: usize, by: i32) Ui.Action {
    return .{ .choice = .{ .setting = .{ .id = m.id, .index = index }, .by = by } };
}

fn key(m: *const Module, index: usize) Ui.Action {
    return .{ .knob = .{ .id = m.id, .index = index } };
}

fn right(g: *Screen, edge: i32, y: i32, color: u32, value: []const u8) void {
    g.text(.small, edge - Screen.measure(.small, value, 0), y, color, value);
}

// The soft black rim and the coloured cap sit under the native dial's arc.
fn dial(g: *Screen, x: i32, y: i32, v: f32, ink: u32) void {
    const cx = fl(x * 2);
    const cy = fl(y * 2);
    g.disc(cx, cy + 2, 24, 0x0d1011, 1);
    g.disc(cx, cy, 19, Screen.mix(frame, ink, 1, 3), 1);
    g.disc(cx, cy - 2, 16, Screen.mix(frame, ink, 1, 6), 1);
    g.knob(x, y, true, 0.5, v, line, ink);
}

fn hzLabel(buf: *[16]u8, hz: i32) []const u8 {
    return if (hz >= 1000) print(buf, "{d:.2}k", .{fl(hz) / 1000}) else print(buf, "{d}", .{hz});
}

// The small and large plots both evaluate the actual cascade on a log axis.
// The sample positions are independent of pixel width and screen scale.
fn curve(ui: *Ui, m: *const Module, a: Area, large: bool) void {
    const g = &ui.screen;
    const active = m.nearest(Strip.eq_on) != 0;
    const mid = a.y + @divTrunc(a.h, 2);
    const scale = fl(a.h - 6) / 36;
    g.rect(a.x, a.y, a.w, a.h, well);
    for ([_]i32{ 100, 1000, 10000 }, [_][]const u8{ "100", "1k", "10k" }) |hz, name| {
        const at = a.x + @as(i32, @intFromFloat(@round(fl(a.w) * @log2(fl(hz) / 20) / @log2(1000.0))));
        g.rect(at, a.y + 2, 1, a.h - 4, face);
        if (large) g.text(.small, at + 2, a.y + a.h - 14, style.dim, name);
    }
    g.rect(a.x + 1, mid, a.w - 2, 1, line);
    const response = Strip.Response.of(m);
    const n: usize = if (large) 104 else 48;
    var last_x: f32 = 0;
    var last_y: f32 = 0;
    for (0..n + 1) |i| {
        const t = fl(i) / fl(n);
        const x = 2 * (fl(a.x + 1) + t * fl(a.w - 2));
        const db = response.db(20 * @exp2(t * @log2(1000.0)));
        const y = 2 * (fl(mid) - std.math.clamp(db, -18, 18) * scale);
        if (i > 0) g.line(last_x, last_y, x, y, if (large) 3 else 2, if (active) brass else style.off);
        last_x = x;
        last_y = y;
    }
    const old = Strip.Vintage.of(m);
    if (active) for (Strip.eq_hz, bands, 0..) |k, ink, i| {
        // Where the switch of an old model stands, and none for what it lacks.
        if (old) |*v| if (v.panel.bands[i].kind == .off) continue;
        const hz = if (old) |*v| v.panel.bands[i].hz else m.heard(k);
        const x = fl(a.x + 1) + fl(a.w - 2) * @log2(hz / 20) / @log2(1000.0);
        const y = fl(mid) - std.math.clamp(response.db(hz), -18, 18) * scale;
        g.disc(2 * x, 2 * y, if (large) 7 else 5, ink, 1);
        const p = m.about.params[k];
        const span = @log2(fl(p.max) / fl(p.min)) / @log2(1000.0);
        const size: i32 = if (large) 17 else 13;
        if (x < fl(a.x) or x > fl(a.x + a.w)) continue;
        const left = std.math.clamp(@as(i32, @intFromFloat(@round(x))) - @divTrunc(size, 2), a.x, a.x + a.w - size);
        const start = std.math.clamp(@as(i32, @intFromFloat(@round(y))) - @divTrunc(size, 2), a.y, a.y + a.h - size);
        ui.hit(left, start, size, size, .{ .stick = .{
            .id = m.id,
            .first = @intCast(k),
            .size = @intFromFloat(@round(fl(a.w - 2) * span)),
            .height = @intFromFloat(@round(scale * 30)),
        } });
    };
    if (large) {
        g.text(.small, a.x + 4, a.y + 3, muted, if (active) "+18" else "BYPASS");
        g.text(.small, a.x + 4, a.y + a.h - 14, muted, "-18");
    } else if (old) |*v| g.text(.small, a.x + 3, a.y + 1, if (active) brass else style.off, Model.names[@backingInt(v.model)]);
}

fn preamp(c: Column, m: *Module, layout: Layout) void {
    const ui = c.ui;
    const g = &ui.screen;
    const x = c.x;
    const y = c.y + 30;
    const w = c.w;
    var buf: [16]u8 = undefined;
    const model = panel.valueOf(m, Strip.preamp, &buf);
    const ink: u32 = if (m.nearest(Strip.preamp) == 0) muted else brass;
    const drive_w: i32 = if (w >= 140) 54 else 42;
    const model_w = w - drive_w - 3;
    g.rect(x, y, model_w, 20, well);
    g.text(.small, x + 4, y + 4, ink, style.fit(model, style.small(model_w - 18)));
    style.arrow(g, x + model_w - 8, y + 10, true, ink);
    ui.hit(x, y, model_w, 20, .{ .mix = .{ .models = m.id } });
    g.rect(x + model_w + 3, y, drive_w, 20, well);
    const drive = m.nearest(Strip.drive);
    const text = if (drive == 0) "DRIVE" else print(&buf, "+{d:.1}", .{fl(drive) / 10});
    g.center(.small, x + w - @divTrunc(drive_w, 2), y + 10, ink, text, 0);
    g.rect(x + model_w + 3, y + 18, @divTrunc(drive_w * drive, 300), 2, brass);
    ui.hit(x + model_w + 3, y, drive_w, 20, key(m, Strip.drive));

    const active = m.nearest(Strip.eq_on) != 0;
    const old = Strip.Vintage.of(m);
    const qw = @divTrunc(w, 4);
    for (Strip.eq_gain, bands, names, 0..) |k, color, name, j| {
        const dx = x + @divTrunc(w * @as(i32, @intCast(j)), 4);
        const center = dx + @divTrunc(qw, 2);
        const hue = if (active and (old == null or old.?.panel.bands[j].kind != .off)) color else style.off;
        dial(g, center, y + 38, m.shareAt(k, m.heard(k)), hue);
        const v = m.nearest(k);
        g.center(.small, center, y + 59, hue, if (v == 0) name else panel.valueOf(m, k, &buf), 0);
        ui.hit(dx, y + 23, qw, 44, key(m, k));
        panel.dot(ui, c.s, m, k, dx + qw - 3, y + 25);
    }
    if (layout.graph > 0) {
        const area = Area{ .x = x, .y = top + 100, .w = w, .h = layout.graph - 3 };
        ui.hit(area.x, area.y, area.w, area.h, .{ .mix = .{ .tone = m.id } });
        curve(ui, m, area, false);
    }
}

const Inserts = struct {
    ids: [@import("../../rack/patch.zig").max_modules]u32 = undefined,
    n: usize = 0,

    fn of(s: *const Session, i: usize) Inserts {
        var list = Inserts{};
        var buffer: [Session.longest]u32 = undefined;
        const serial = s.chain(i, &buffer);
        const owner = if (i == s.strips.items.len) 0 else s.strips.items[i].module.id;
        // A parallel sum ends the ordinary serial chain. Include the rest of
        // the channel's audio processors and instrument plug-ins in rack
        // order, then the serial tail in signal order, without duplicates.
        for (s.places.items) |place| {
            if (place.owner != owner or std.mem.findScalar(u32, serial, place.id) != null) continue;
            const m = s.patch.find(place.id) orelse continue;
            if (!m.effect() and !(m.state == .plugin and m.state.plugin.sort() == .instrument)) continue;
            list.ids[list.n] = place.id;
            list.n += 1;
        }
        @memcpy(list.ids[list.n..][0..serial.len], serial);
        list.n += serial.len;
        return list;
    }
};

fn inserts(c: Column, l: Layout, m: *Module, track: usize) void {
    const ui = c.ui;
    const g = &ui.screen;
    const rack = &ui.mix.racks[track];
    if (rack.id != m.id) rack.* = .{ .id = m.id };
    const list = Inserts.of(c.s, track);
    const end = @max(0, @as(i32, @intCast(list.n)) - l.rows);
    rack.first = std.math.clamp(rack.first, 0, end);
    const y = l.slots();
    var buf: [32]u8 = undefined;
    const label = if (end == 0) print(&buf, "INSERTS  {d}", .{list.n}) else print(&buf, "FX {d}–{d}/{d}", .{ rack.first + 1, rack.first + l.rows, list.n });
    g.text(.small, c.x + 2, y + 2, muted, label);
    if (end > 0) {
        for ([_]i32{ -1, 1 }, [_]i32{ c.x + c.w - 42, c.x + c.w - 20 }) |by, x| {
            const possible = if (by < 0) rack.first > 0 else rack.first < end;
            g.rect(x, y, 20, 16, well);
            const ink = if (possible) @as(u32, brass) else style.dim;
            var k: i32 = 0;
            while (k < 8) : (k += 1) g.fine(2 * x + 12 + k, 2 * y + 16 + by * (k - 4), 16 - 2 * k, 1, ink);
            if (possible) ui.hit(x, y, 20, 16, .{ .mix = .{ .step = .{ .id = m.id, .by = by } } });
        }
    }
    for (0..@intCast(l.rows)) |row| {
        const j = @as(usize, @intCast(rack.first)) + row;
        const at = y + 18 + @as(i32, @intCast(row)) * l.pitch;
        g.rect(c.x, at, c.w, l.pitch - 2, well);
        if (j >= list.n) {
            g.rect(c.x + 5, at + @divTrunc(l.pitch, 2) - 1, 6, 1, line);
            continue;
        }
        const device = c.s.patch.find(list.ids[j]) orelse continue;
        const asleep = device.state == .plugin and device.state.plugin.core == null;
        const off = asleep or device.off.load(.monotonic);
        const color: u32 = if (off) style.off else if (device.kind == .plugin) brass else style.teal;
        g.rect(c.x + 3, at + 3, 3, l.pitch - 8, if (asleep) style.red else color);
        g.text(.small, c.x + 11, at + @divTrunc(l.pitch - 14, 2), if (off) muted else ivory, style.fit(device.title(), style.small(c.w - 25)));
        style.arrow(g, c.x + c.w - 7, at + @divTrunc(l.pitch - 2, 2), false, color);
        ui.hit(c.x, at, c.w, l.pitch - 1, .{ .mix = .{ .insert = device.id } });
    }
}

// Wheel motion over long insert lists stays local to that channel, including
// the pinned master. A horizontal swipe always moves the fader bank.
pub fn scrollInserts(ui: *Ui, s: *const Session, x: i32, y: i32, dy: i32) bool {
    const g = &ui.screen;
    const l = Layout.of(g);
    if (y < l.slots() or y >= l.sends() or x < 8) return false;
    const bank = Bank.layout(ui, s);
    const i = if (x >= g.w - rail - master - 8 and x < g.w - rail - 8) s.strips.items.len else blk: {
        if (x >= bank.w + 8) return false;
        var n = @divTrunc(x - 8 + ui.mix.scroll, bank.step);
        for (s.strips.items, 0..) |*strip, index| {
            if (strip.under != 0) continue;
            if (n == 0) break :blk index;
            n -= 1;
        }
        return false;
    };
    const end = @as(i32, @intCast(Inserts.of(s, i).n)) - l.rows;
    if (end <= 0) return false;
    const rack = &ui.mix.racks[i];
    if (rack.id != s.goal(i).id) return false;
    rack.first = std.math.clamp(rack.first + std.math.sign(dy), 0, end);
    return true;
}

fn sends(c: Column, l: Layout, m: *Module) void {
    const g = &c.ui.screen;
    const routes = Mix.routed(c.s, m);
    for (routes, 0..) |connected, j| {
        const y = l.sends() + @as(i32, @intCast(j)) * l.send_h;
        const w = c.w - 36;
        const text = y + @divTrunc(l.send_h - 13, 2);
        const letter = "ABCD"[j..][0..1];
        if (!connected) {
            g.text(.small, c.x + 4, text, style.dim, letter);
            g.rect(c.x + 19, y + @divTrunc(l.send_h, 2), c.w - 23, 1, line);
            continue;
        }
        var title: [Label.room + 8]u8 = undefined;
        const label = for (c.s.strips.items, 0..) |*dest, k| {
            if (dest.sort() != .back or dest.send != j) continue;
            const name = c.s.called(k, &title);
            break if (name.len > 2 and name[0] == letter[0] and name[1] == ' ') name[2..] else name;
        } else "Send";
        const param = Module.first_send + j;
        const level = m.nearest(param);
        var v: [16]u8 = undefined;
        const color: u32 = if (level == 0) muted else style.audio;
        g.rect(c.x, y, w, l.send_h - 2, well);
        g.rect(c.x, y, @divTrunc(w * level, 100), l.send_h - 2, 0x294862);
        g.text(.small, c.x + 4, text, color, letter);
        g.text(.small, c.x + 15, text, ivory, style.fit(label, style.small(w - 43)));
        right(g, c.x + w - 4, text, color, print(&v, "{d}", .{level}));
        c.ui.hit(c.x, y, w, l.send_h - 1, key(m, param));
        const pre = m.nearest(Strip.pre + j) != 0;
        g.rect(c.x + w + 2, y, 34, l.send_h - 2, if (pre) style.audio else well);
        g.center(.small, c.x + w + 19, y + @divTrunc(l.send_h - 2, 2), if (pre) well else muted, if (pre) "PRE" else "POST", 0);
        c.ui.hit(c.x + w + 2, y, 34, l.send_h - 1, choice(m, Strip.pre + j, 1));
    }
    const y = l.pan();
    const pan = m.nearest(1);
    var number: [16]u8 = undefined;
    const pan_w = c.w - 34;
    g.rect(c.x, y, pan_w, 20, well);
    g.text(.small, c.x + 5, y + 4, muted, "PAN");
    right(g, c.x + pan_w - 4, y + 4, ivory, if (pan == 0) "C" else print(&number, "{s}{d}", .{ if (pan < 0) "L" else "R", @abs(pan) }));
    const mid = c.x + @divTrunc(pan_w, 2);
    const dx = @divTrunc(pan * (pan_w - 4), 200);
    g.rect(mid + @min(0, dx) - 1, y + 18, @as(i32, @intCast(@abs(dx))) + 2, 2, brass);
    c.ui.hit(c.x, y, pan_w, 20, key(m, 1));
    c.ui.small(c.x + pan_w + 3, y, 31, 20, "EQ", brass, m.nearest(Strip.eq_on) != 0, choice(m, Strip.eq_on, 1));
}

fn peak(m: *const Module) f32 {
    const sample: f32 = @bitCast(m.level.load(.monotonic));
    return if (std.math.isFinite(sample)) @max(0, sample) else 0;
}

pub const cap_height = 32;
const cap_width = 42;

// Reflections across a curved chrome face, with a warmer finish on the master.
// Half-point highlights stay crisp in both the native window and the preview.
pub fn chrome(g: *Screen, x: i32, y: i32, ink: u32, main: bool) void {
    const left = x - cap_width / 2;
    const at = y - cap_height / 2;
    const tint = if (main) @as(u32, brass) else ivory;
    g.tint(left - 1, at + 2, cap_width + 3, cap_height, 0x000000, 95);
    g.rect(left, at + 1, cap_width, cap_height - 2, 0x101416);
    g.rect(left + 1, at, cap_width - 2, cap_height, 0x101416);

    const stops = [_]struct { u32, u32 }{
        .{ 1, 0x92999c },  .{ 4, 0xfdfbf2 },  .{ 9, 0xb7c0c5 },  .{ 24, 0x657279 },
        .{ 29, 0x48555e }, .{ 35, 0x53636c }, .{ 50, 0xd5d8d4 }, .{ 54, 0xffffff },
        .{ 58, 0x929fa6 }, .{ 63, 0x30393d },
    };
    for (stops[0 .. stops.len - 1], stops[1..]) |a, b| {
        var row = a[0];
        while (row < b[0]) : (row += 1) {
            const silver = Screen.mix(a[1], b[1], row - a[0], b[0] - a[0]);
            const metal = Screen.mix(silver, tint, if (main) 4 else 1, 16);
            const inset: i32 = if (row < 3 or row >= 61) 4 else 2;
            g.fine(2 * left + inset, 2 * at + @as(i32, @intCast(row)), (cap_width * 2) - inset * 2, 1, metal);
        }
    }
    // Rolled edges and pairs of fluted finger grips.
    g.tint(left + 1, at + 2, 2, cap_height - 4, 0xffffff, 102);
    g.tint(left + cap_width - 4, at + 2, 3, cap_height - 4, frame, 96);
    g.fine(2 * left + 4, 2 * at + 5, 1, cap_height * 2 - 10, 0xfffff9);
    g.fine(2 * (left + cap_width) - 4, 2 * at + 5, 1, cap_height * 2 - 10, 0xd2d4cd);
    inline for (.{ -9, -6, 5, 8 }) |dy| {
        g.tint(left + 5, y + dy, cap_width - 10, 1, frame, 141);
        g.fine(2 * left + 10, 2 * (y + dy) + 2, 2 * (cap_width - 10), 1, 0xfefdf2);
    }
    // Light pipe in a dark enamel inlay. Its centre is the gain reference.
    g.rect(left + 1, y - 2, cap_width - 2, 4, 0x101719);
    g.fine(2 * left + 4, 2 * y - 2, 2 * cap_width - 8, 4, ink);
    g.fine(2 * left + 4, 2 * y - 1, 2 * cap_width - 8, 2, Screen.mix(ink, ivory, 1, 2));
}

fn fader(c: Column, l: Layout, m: *Module, ink: u32) void {
    const ui = c.ui;
    const g = &ui.screen;
    const x = c.x + @divTrunc(c.w, 2);
    const y = l.pan() + 22 + cap_height / 2;
    const floor = g.h - bottom - 70;
    const travel = floor - y;
    const spec = &m.about.params[0];
    const thumb = floor - @as(i32, @intFromFloat(@round(m.shareAt(0, m.heard(0)) * fl(travel))));
    var buf: [20]u8 = undefined;
    g.rect(x - 6, y - 4, 12, travel + 9, line);
    g.rect(x - 5, y - 5, 10, travel + 9, 0x080a0a);
    g.rect(x - 1, thumb, 2, floor - thumb, Screen.mix(frame, ink, 2, 3));
    for ([_]i32{ -1, 1 }) |side| g.glow(fl(2 * x + side * cap_width), fl(2 * thumb), 30, ink, 0.28);
    inline for (.{ 0, -3, -6, -9, -12, -15, -18, -21, -24, -30, -36, -48 }) |db| {
        const amplitude = comptime 100 * std.math.pow(f32, 10, @as(f32, db) / 20.0);
        const at = floor - @as(i32, @intFromFloat(@round(Module.fadeOf(spec, amplitude) * fl(travel))));
        const minor = db == -9 or db == -15 or db == -21 or db == -30;
        const color = if (db == 0) ivory else if (minor) style.dim else muted;
        const tick = if (minor) 3 else 7;
        g.rect(x - 23 - tick, at, tick, 1, color);
        g.rect(x + 23, at, tick, 1, color);
        if (!minor) g.center(.small, x - 42, at, color, print(&buf, "{d}", .{db}), 0);
    }

    // Segments use the fader scale. The peak indicator lights at full scale.
    const sample = peak(m);
    const lit: i32 = @intFromFloat(@round(@min(1, Module.fadeOf(spec, sample * 100)) * fl(travel)));
    const unity = @as(i32, @intFromFloat(@round(Module.fadeOf(spec, 100) * fl(travel))));
    g.rect(x + 34, y - 2, 15, travel + 4, well);
    var h: i32 = 0;
    while (h + 3 <= travel) : (h += 5) {
        const shade: u32 = if (h >= unity) 0xff6356 else if (h > @divTrunc(unity * 7, 10)) 0xf7bc60 else 0x73dfb0;
        g.rect(x + 36, floor - h - 3, 11, 3, if (h < lit) shade else Screen.mix(well, shade, 1, 9));
    }
    g.rect(x + 36, y - 8, 11, 4, if (sample >= 1) style.red else 0x663932);
    chrome(g, x, thumb, ink, m.kind == .out);
    panel.dot(ui, c.s, m, 0, x + 27, y - 6);
    ui.hit(c.x, y - cap_height / 2, c.w, travel + cap_height, .{ .fader = m.id });

    const value = m.heard(0);
    g.center(.small, x, floor + 21, ivory, if (value <= 0) "-inf dB" else print(&buf, "{d:.1} dB", .{@import("fx").dsp.decibels(value * 0.01)}), 0);
    if (m.kind != .out) {
        const py = floor + 28;
        const active = m.nearest(Strip.preamp) != 0;
        const p_ink: u32 = if (active) brass else muted;
        var pbuf: [16]u8 = undefined;
        const model_name = panel.valueOf(m, Strip.preamp, &pbuf);
        g.rect(c.x, py, c.w, 17, well);
        g.frame(c.x, py, c.w, 17, if (active) brass else line);
        g.text(.small, c.x + 5, py + 3, p_ink, style.fit(model_name, style.small(c.w - 20)));
        style.arrow(g, c.x + c.w - 8, py + 9, true, p_ink);
        ui.hit(c.x, py, c.w, 17, .{ .mix = .{ .models = m.id } });
    }
    const foot = g.h - bottom - 23 - c.y;
    if (m.kind == .out) {
        g.center(.small, x, c.y + foot + 10, brass, "MAIN OUT", 1);
    } else {
        const half = @divTrunc(c.w - 4, 2);
        c.toggle(m, 2, 0, foot, half, "MUTE", style.red);
        c.toggle(m, 3, half + 4, foot, half, "SOLO", style.cv);
    }
}

// A peak scale, not an averaged VU reading. The adjacent numeric true peak
// comes from the master analysis mailbox.
fn bridge(c: Column, m: *Module, l: Layout) void {
    const ui = c.ui;
    const g = &ui.screen;
    const y = top + 30;
    const cx = c.x + @divTrunc(c.w, 2);
    const cy = y + 59;
    g.rect(c.x, y, c.w, 65, 0x0e1010);
    g.rect(c.x + 2, y + 2, c.w - 4, 61, 0xd2bb8c);
    g.rect(c.x + 3, y + 4, c.w - 6, 56, 0xeddcb4);
    var buf: [24]u8 = undefined;
    for (0..21) |k| {
        const t = fl(k) / 20 - 0.5;
        const dx = t * 98;
        const at = fl(y) + 20 + t * t * 31;
        const color: u32 = if (k >= 16) 0xa5382a else 0x453a2f;
        const major = k % 4 == 0;
        g.line((fl(cx) + dx) * 2, at * 2, (fl(cx) + dx * 0.92) * 2, at * 2 + @as(f32, if (major) 10 else 5), 2, color);
        if (major) g.center(.small, cx + @as(i32, @intFromFloat(dx)), @as(i32, @intFromFloat(at)) - 8, color, print(&buf, "{d}", .{@as(i32, @intCast(k)) - 20}), 0);
    }
    g.center(.small, cx, y + 39, 0x55422d, "PEAK", 1);
    const t = std.math.clamp(@import("fx").dsp.decibels(@max(0.001, peak(m))) / 20, -1, 0) + 0.5;
    g.line(fl(cx * 2), fl(cy * 2), (fl(cx) + t * 98) * 2, (fl(y) + 19 + t * t * 31) * 2, 3, 0x952c1c);
    g.disc(fl(cx * 2), fl(cy * 2), 8, 0x493c31, 1);
    const reading = ui.mix.reading;
    if (l.graph > 0) {
        g.center(.small, cx, top + 98 + @divTrunc(l.graph, 2), if (reading.peak > -1) style.red else brass, if (reading.peak <= -100) "TP  — dBTP" else print(&buf, "TP {d:.1} dBTP", .{reading.peak}), 0);
    }
    for (0..4) |j| {
        const dy = l.sends() + @as(i32, @intCast(j)) * l.send_h;
        g.rect(c.x, dy, c.w, l.send_h - 2, well);
        g.text(.small, c.x + 5, dy + @divTrunc(l.send_h - 13, 2), muted, print(&buf, "VCA {d}", .{j + 1}));
        var number: [16]u8 = undefined;
        right(g, c.x + c.w - 4, dy + @divTrunc(l.send_h - 13, 2), ivory, print(&buf, "{s} dB", .{panel.valueOf(m, j + 1, &number)}));
        ui.hit(c.x, dy, c.w, l.send_h - 1, key(m, j + 1));
    }
    ui.small(c.x, l.pan(), c.w, 20, "METERS", brass, ui.mix.page == .meters, .{ .mix = .{ .page = .meters } });
}

fn column(ui: *Ui, s: *const Session, x: i32, w: i32, index: usize) void {
    const g = &ui.screen;
    const m = s.goal(index);
    const main = index == s.strips.items.len;
    const ink = if (main) brass else Ui.grid.colorAt(s, index);
    const chosen = !main and ui.mix.selected == m.id;
    const c = Column{ .ui = ui, .s = s, .x = x + 6, .y = top, .w = w - 12 };
    var buf: [Label.room + 8]u8 = undefined;
    const l = Layout.of(g);
    const color = if (main) 0x373431 else if (chosen) Screen.mix(face, ink, 1, 13) else face;
    g.rect(x, top, w, g.h - top - bottom, color);
    g.rect(x, top, 1, g.h - top - bottom, Screen.mix(color, ivory, 1, 8));
    g.rect(x, top, w, 25, if (chosen or main) ink else Screen.mix(well, ink, 1, 6));
    g.rect(x, top, w, 2, ink);
    const title = if (main) "MASTER" else s.title(index, &buf);
    const arrow: i32 = if (!main and s.strips.items[index].sort() == .midi) 22 else 0;
    g.center(.body, x + @divTrunc(w + arrow, 2), top + 14, if (chosen or main) frame else ink, style.fit(title, style.body(c.w - arrow)), 0);
    ui.hit(x, top, w, 25, if (main) .{ .mix = .{ .page = .meters } } else .{ .mix = .{ .inspect = m.id } });
    if (arrow != 0) Mix.Hardware.arrow(ui, s, index, x + 1, top + 1, if (chosen) frame else ink, true);
    if (main) bridge(c, m, l) else {
        preamp(c, m, l);
        sends(c, l, m);
    }
    inserts(c, l, m, index);
    fader(c, l, m, ink);
}

fn select(c: Column, m: *Module, i: usize, dx: i32, dy: i32, w: i32, name: []const u8) void {
    const g = &c.ui.screen;
    const x = c.x + dx;
    const y = c.y + dy;
    var buf: [16]u8 = undefined;
    g.rect(x, y, w, 22, well);
    g.text(.small, x + 6, y + 5, muted, name);
    right(g, x + w - 17, y + 5, brass, panel.valueOf(m, i, &buf));
    style.arrow(g, x + w - 8, y + 11, true, brass);
    c.ui.hit(x, y, w, 22, choice(m, i, 1));
}

fn filter(c: Column, m: *Module, i: usize, dx: i32, dy: i32, w: i32) void {
    const g = &c.ui.screen;
    const x = c.x + dx;
    const y = c.y + dy;
    const off = m.nearest(i) == m.begins(i);
    // The place of the switch, on an old model.
    const cut = if (Strip.Vintage.of(m)) |v| if (i == Strip.hp) v.panel.high else v.panel.low else null;
    const hz: i32 = if (cut) |place| @intFromFloat(@round(place.hz)) else m.nearest(i);
    var buf: [16]u8 = undefined;
    g.rect(x, y, w, 22, well);
    g.text(.small, x + 5, y + 5, muted, if (i == Strip.hp) "HP" else "LP");
    right(g, x + w - 4, y + 5, if (off) muted else ivory, if (off) "Off" else hzLabel(&buf, hz));
    c.ui.hit(x, y, w, 22, key(m, i));
}

fn equalizer(c: Column, m: *Module, dx: i32, dy: i32, w: i32) void {
    const g = &c.ui.screen;
    const x = c.x + dx;
    const y = c.y + dy;
    const at: usize = @intCast(m.nearest(Strip.eq_model));
    const ink: u32 = if (at == 0) muted else brass;
    g.rect(x, y, w, 22, well);
    g.text(.small, x + 6, y + 5, ink, if (at == 0) "Desk EQ" else Model.names[at - 1]);
    style.arrow(g, x + w - 8, y + 11, true, ink);
    c.ui.hit(x, y, w, 22, .{ .mix = .{ .equalizers = m.id } });
    panel.dot(c.ui, c.s, m, Strip.eq_model, x + w - 4, y + 2);
}

/// The place of a knob that a model does not have.
fn lacks(c: Column, dx: i32, dy: i32, w: i32, name: []const u8) void {
    const g = &c.ui.screen;
    g.rect(c.x + dx, c.y + dy, w, 22, Screen.mix(face, well, 1, 2));
    g.text(.small, c.x + dx + 5, c.y + dy + 5, style.off, name);
    right(g, c.x + dx + w - 5, c.y + dy + 5, style.off, "—");
}

/// A band of an old model: the values that its switches make of the knobs.
fn vintage(c: Column, m: *Module, v: *const Strip.Vintage, i: usize, dy: i32, cell: i32) void {
    const g = &c.ui.screen;
    var buf: [16]u8 = undefined;
    const own = &v.panel.bands[i];
    // The dip of the passive middle takes the row of the bass that it lacks.
    const dips = v.model == .clay_m5 and i == 0;
    const b = if (dips) &v.panel.dip else own;
    const ink = bands[i];
    const w = cell - 3;
    g.text(.small, c.x + 5, c.y + dy + 5, if (b.kind == .off) style.off else ink, if (dips) "DIP" else names[i]);
    if (b.kind == .off) {
        for (0..3) |k| lacks(c, 34 + @as(i32, @intCast(k)) * cell, dy, w, "");
        return;
    }
    const hz_knob = if (dips) Strip.dip_hz else Strip.eq_hz[i];
    const gain = if (dips) Strip.dip else Strip.eq_gain[i];
    const shape = Strip.eq_shape[i];
    const hz = hzLabel(&buf, @intFromFloat(@round(b.hz)));
    if (Panel.moves(v.model, i)) {
        c.field(34, dy, w, "", hz, m.shareAt(hz_knob, m.heard(hz_knob)), ink, .{ .knob = .{ .id = m.id, .index = hz_knob } });
        panel.dot(c.ui, c.s, m, hz_knob, c.x + 34 + w - 4, c.y + dy + 2);
    } else fixed(c, 34, dy, w, hz);
    c.field(34 + cell, dy, w, "", print(&buf, "{d:.1}", .{b.db + 0.0}), m.shareAt(gain, m.heard(gain)), ink, .{ .knob = .{ .id = m.id, .index = gain } });
    panel.dot(c.ui, c.s, m, gain, c.x + 34 + cell + w - 4, c.y + dy + 2);
    const at = 34 + 2 * cell;
    const edge = i == 0 or i == 3;
    const word = if (edge and !dips) (if (b.kind == .bell) "Bell" else "Shelf") else print(&buf, "{d:.1}", .{b.q});
    if (!Panel.shapes(v.model, i)) return fixed(c, at, dy, w, word);
    if (edge) return select(c, m, shape, at, dy, w, "");
    c.field(at, dy, w, "", word, m.shareAt(shape, m.heard(shape)), ink, .{ .knob = .{ .id = m.id, .index = shape } });
    panel.dot(c.ui, c.s, m, shape, c.x + at + w - 4, c.y + dy + 2);
}
/// What a model has, but nobody can turn.
fn fixed(c: Column, dx: i32, dy: i32, w: i32, value: []const u8) void {
    const g = &c.ui.screen;
    g.rect(c.x + dx, c.y + dy, w, 22, Screen.mix(face, well, 1, 2));
    right(g, c.x + dx + w - 5, c.y + dy + 5, muted, value);
}

fn tone(c: Column, m: *Module, h: i32) void {
    const g = &c.ui.screen;
    const half = @divTrunc(c.w - 4, 2);
    select(c, m, Strip.preamp, 0, 0, half, "PRE");
    select(c, m, Strip.iron, half + 4, 0, half, "IRON");
    c.param(m, Strip.drive, 0, 26, half, "DRIVE dB", brass);
    c.param(m, Strip.trim, half + 4, 26, half, "TRIM dB", brass);
    const plot = std.math.clamp(h - 250, 52, 184);
    curve(c.ui, m, .{ .x = c.x, .y = c.y + 55, .w = c.w, .h = plot }, true);
    const y = plot + 61;
    c.toggle(m, Strip.eq_on, 0, y, 39, "EQ", brass);
    const old = Strip.Vintage.of(m);
    const rest = c.w - 43 - 112;
    equalizer(c, m, 43, y, 108);
    if (old == null) select(c, m, Strip.eq_style, 155, y, rest, "") else {
        c.toggle(m, Strip.eq_amp, 155, y, 35, "AMP", brass);
        c.param(m, Strip.eq_drive, 194, y, c.w - 194, "DRV", brass);
    }
    const third = @divTrunc(c.w - 8, 3);
    filter(c, m, Strip.hp, 0, y + 26, third);
    filter(c, m, Strip.lp, third + 4, y + 26, third);
    if (old == null or Panel.dips(old.?.model)) {
        c.param(m, Strip.dip, 2 * (third + 4), y + 26, third, if (old != null and old.?.model == .clay_p1) "CUT dB" else "DIP dB", bands[0]);
    } else lacks(c, 2 * (third + 4), y + 26, third, "DIP");
    const cell = @divTrunc(c.w - 34, 3);
    for ([_][]const u8{ "FREQ Hz", "GAIN dB", "Q / TYPE" }, 0..) |label, i| {
        g.center(.small, c.x + 34 + cell * @as(i32, @intCast(i)) + @divTrunc(cell, 2), c.y + y + 65, muted, label, 0);
    }
    for (names, bands, 0..) |name, ink, i| {
        const dy = y + 77 + @as(i32, @intCast(i)) * 27;
        if (old) |*v| {
            vintage(c, m, v, i, dy, cell);
            continue;
        }
        g.text(.small, c.x + 5, c.y + dy + 5, ink, name);
        c.param(m, Strip.eq_hz[i], 34, dy, cell - 3, "", ink);
        c.param(m, Strip.eq_gain[i], 34 + cell, dy, cell - 3, "", ink);
        const shape = Strip.eq_shape[i];
        if (i == 0 or i == 3) select(c, m, shape, 34 + 2 * cell, dy, cell - 3, "") else c.param(m, shape, 34 + 2 * cell, dy, cell - 3, "", ink);
    }
}

fn inspector(ui: *Ui, s: *const Session, selected: usize) void {
    const g = &ui.screen;
    const track = &s.strips.items[selected];
    const m = track.channel;
    const x = g.w - rail;
    const ink = Ui.grid.colorAt(s, selected);
    const monitor = g.h - bottom - 190;
    g.rect(x, top, rail - 6, g.h - bottom - top, 0x202527);
    g.rect(x, top, rail - 6, 2, ink);
    var buf: [Label.room + 8]u8 = undefined;
    g.text(.body, x + 10, top + 10, ink, style.fit(s.title(selected, &buf), 28));
    if (track.sort().plays()) {
        const mode = track.mode;
        ui.small(g.w - 76, top + 6, 60, 21, Ui.Map.modes[@backingInt(mode)], if (mode.writes()) style.red else muted, mode.writes(), .{ .next_mode = selected });
    }
    const midi = track.sort() == .midi;
    if (!midi and ui.mix.page == .stack) ui.mix.page = .channel;
    const step: i32 = if (midi) 67 else 89;
    var left = x + 10;
    for ([_]Mix.Page{ .tone, .channel, .stack, .meters }, [_][]const u8{ "TONE", "CHANNEL", "STACK", "MASTER" }) |p, label| {
        if (p == .stack and !midi) continue;
        ui.small(left, top + 32, step - 4, 21, label, if (p == ui.mix.page) brass else muted, p == ui.mix.page, .{ .mix = .{ .page = p } });
        left += step;
    }
    var c = Column{ .ui = ui, .s = s, .x = x + 10, .y = top + 62, .w = rail - 26 };
    switch (ui.mix.page) {
        .tone => {
            tone(c, m, monitor - c.y - 6);
            c.y += 442;
        },
        .channel => {
            Mix.channel(c, s, selected, true);
            c.y += 197;
        },
        .stack => return Mix.Hardware.deskCards(c, selected, g.h - bottom - c.y),
        .meters => {
            Mix.meters(c);
            ui.small(c.x, c.y + 192, 99, 22, "SLM REPORT", brass, false, .{ .mix = .report });
            g.text(.small, c.x + 109, c.y + 197, muted, "Save measurements");
            c.y += 223;
        },
    }
    if (c.y + 52 < monitor) {
        g.rect(c.x, c.y - 3, c.w, 1, line);
        if (ui.mix.page == .meters) {
            g.text(.small, c.x, c.y + 4, brass, "VCA MASTERS");
            for (0..4) |j| c.param(s.out, j + 1, @as(i32, @intCast(j % 2)) * 133, 22 + @as(i32, @intCast(j / 2)) * 26, 129, print(&buf, "VCA {d} dB", .{j + 1}), brass);
            c.y += 86;
        } else {
            g.text(.small, c.x, c.y + 4, muted, "HEADPHONES  /  PRE-FADER");
            for (0..2) |j| c.param(m, Strip.cue + j, @as(i32, @intCast(j)) * 133, 22, 129, if (j == 0) "CUE 1" else "CUE 2", style.audio);
            c.y += 60;
        }
        if (ui.mix.page != .meters and c.y + 188 < monitor) {
            Mix.meters(c);
            c.y += 194;
        }
    }
    if (ui.mix.page != .tone and c.y + 310 < monitor) {
        c.y += 5;
        tone(c, m, monitor - c.y - 6);
    }
    c.y = monitor;
    g.rect(c.x, c.y - 5, c.w, 1, line);
    g.text(.small, c.x + 2, c.y + 4, brass, "CONTROL ROOM");
    Mix.control(c, s);
}

fn models(ui: *Ui, s: *const Session) void {
    const picker = ui.mix.picker orelse return;
    const m = s.patch.find(picker.id);
    if (m == null or m.?.kind != .channel) {
        ui.mix.picker = null;
        return;
    }
    const g = &ui.screen;
    const eq = picker.index == Strip.eq_model;
    const w: i32 = if (eq) 264 else 284;
    const items = Strip.params[picker.index].labels.?;
    const height = 30 + @as(i32, @intCast(items.len)) * 24;
    const x = std.math.clamp(picker.x - 60, 4, g.w - w - 6);
    const y = std.math.clamp(picker.y + 10, top, g.h - height - 8);
    ui.hit(0, 0, g.w, g.h, .{ .mix = .dismiss });
    g.rect(x + 3, y + 4, w, height, frame);
    g.rect(x, y, w, height, well);
    g.frame(x, y, w, height, brass);
    g.center(.small, x + @divTrunc(w, 2), y + 14, brass, if (eq) "EQUALIZER" else "PREAMP", 2);
    for (items, 0..) |item, j| {
        const at = y + 26 + @as(i32, @intCast(j)) * 24;
        const on = m.?.nearest(picker.index) == j;
        g.rect(x + 4, at, w - 8, 23, if (on) brass else face);
        g.text(.body, x + 11, at + 5, if (on) well else ivory, item);
        if (eq) {
            g.text(.small, x + 88, at + 6, if (on) well else muted, if (j == 0) "Clean, with three curves" else Model.hints[j - 1]);
        } else {
            g.text(.small, x + 116, at + 6, if (on) well else muted, if (j == 0) "Direct, no coloration" else studio.Circuit.hints[j - 1]);
        }
        ui.hit(x + 4, at, w - 8, 24, .{ .mix = .{ .model = @intCast(j) } });
    }
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    ui.count = 0;
    ui.window = null;
    if (!g.ensure()) return;
    g.rect(0, 0, g.w, g.h, frame);
    const bank = Bank.layout(ui, s);
    ui.mix.scroll = std.math.clamp(ui.mix.scroll, 0, bank.end);
    header(ui, s, bank);
    // The inspector follows the same channel if another window reorders tracks.
    const selected = for (s.strips.items, 0..) |*track, i| {
        if (track.under == 0 and track.channel.id == ui.mix.selected) break i;
    } else Session.Groups.awake(s, s.open.strip);
    ui.mix.selected = s.strips.items[selected].channel.id;
    ui.within(.{ .x = 8, .y = top, .w = bank.w, .h = g.h - top - bottom });
    var x = 8 - ui.mix.scroll;
    for (s.strips.items, 0..) |*track, i| {
        if (track.under != 0) continue;
        if (x >= 8 + bank.w) break;
        if (x + bank.step > 8) column(ui, s, x, bank.step - 4, i);
        x += bank.step;
    }
    ui.whole();
    column(ui, s, g.w - rail - master - 8, master - 5, s.strips.items.len);
    inspector(ui, s, selected);
    models(ui, s);
}
