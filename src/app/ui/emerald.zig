//! Emerald, the window that shows what a sound is made of: the spectra of several tracks
//! over each other, the past of one of them running down below on the same axis, its wave
//! and its place between left and right. It only looks and never changes the song.
const std = @import("std");
const Emerald = @import("../emerald.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const Label = @import("../../rack/label.zig");
const Area = style.Area;
const print = style.print;
const Self = @This();

const night = 0x050a08;
const well = 0x08110e;
const grid = 0x12251d;
const rim = 0x1d3a2d;
const ink = 0xe6fff0;
const muted = 0x7fa593;
const green = 0x50f09a;
const amber = 0xffb84d;

const Action = union(enum) { pick: u32, show: u32, freeze, peaks, meet, tilt, range, plot };
const Hit = struct { at: Area, action: Action };
const tilts = [_]f32{ 0, 1.5, 3 };
const ranges = [_]f32{ 60, 90, 36 };

eye: ?*Emerald = null,
hits: [160]Hit = undefined,
count: usize = 0,
peaks: bool = true,
meet: bool = true,
tilt: usize = 0,
range: usize = 0,
/// Along the axis from 0 to 1.
cursor: ?f32 = null,
held: bool = false,
/// The first track of the list that shows.
top: usize = 0,
plot: Area = .{ .x = 0, .y = 0, .w = 1, .h = 1 },

pub fn open(c: *Self, s: *Session) !void {
    if (c.eye == null) c.eye = try .create(s.engine.alloc, @floatCast(s.engine.rate));
}
pub fn close(c: *Self, s: *Session) void {
    if (c.eye) |e| e.destroy(s.engine.alloc, s);
    c.* = .{};
}
pub fn tick(c: *Self, s: *Session) bool {
    return (c.eye orelse return false).tick(s);
}

fn fl(v: anytype) f32 {
    return @floatFromInt(v);
}
fn hit(c: *Self, x: i32, y: i32, w: i32, h: i32, a: Action) void {
    if (c.count == c.hits.len) return;
    c.hits[c.count] = .{ .at = .{ .x = x, .y = y, .w = w, .h = h }, .action = a };
    c.count += 1;
}
fn button(c: *Self, g: *Screen, x: i32, w: i32, label: []const u8, lit: bool, a: Action) void {
    g.rect(x, 7, w, 22, if (lit) 0x12392a else well);
    g.frame(x, 7, w, 22, if (lit) green else rim);
    g.center(.small, x + @divTrunc(w, 2), 18, if (lit) green else muted, label, 0);
    c.hit(x, 7, w, 22, a);
}
fn inkOf(s: *const Session, id: u32) u32 {
    for (s.strips.items) |*x| if (x.channel.id == id) return style.tracks[x.number % style.tracks.len];
    return green;
}
fn nameOf(s: *const Session, id: u32, buf: *[Label.room + 8]u8) []const u8 {
    for (s.strips.items, 0..) |*x, i| if (x.channel.id == id) return s.title(i, buf);
    return "Master";
}
fn hz(buf: *[16]u8, f: f32) []const u8 {
    return if (f < 1000) print(buf, "{d:.0} Hz", .{f}) else print(buf, "{d:.2} kHz", .{f / 1000});
}

pub fn draw(c: *Self, g: *Screen, s: *const Session, locked: bool) void {
    const e = c.eye orelse return;
    c.count = 0;
    var buf: [160]u8 = undefined;
    g.rect(0, 0, g.w, g.h, night);
    g.rect(0, 36, g.w, 1, rim);
    for ([_]f32{ 11, 7, 4 }, [_]u32{ 0x0d6b45, 0x23b974, 0xb8ffd8 }) |r, color| g.disc(40, 36, r, color, 1);
    g.spaced(.body, 34, 10, ink, "EMERALD", 2);
    g.text(.small, 106, 12, muted, "Sound analyser");
    if (locked) g.text(.small, 212, 12, style.cv, "LOCKED");
    c.button(g, g.w - 72, 62, "FREEZE", e.frozen, .freeze);
    c.button(g, g.w - 140, 62, "PEAKS", c.peaks, .peaks);
    c.button(g, g.w - 216, 70, "MEETING", c.meet, .meet);
    c.button(g, g.w - 322, 100, print(&buf, "RANGE {d:.0} dB", .{ranges[c.range]}), false, .range);
    c.button(g, g.w - 434, 106, print(&buf, "TILT {d:.1} dB/oct", .{tilts[c.tilt]}), c.tilt != 0, .tilt);

    const side = @min(320, @max(220, @divTrunc(g.w, 5)));
    const list = 176;
    c.tracks(g, s, e, .{ .x = 8, .y = 46, .w = list - 8, .h = g.h - 46 - 30 });
    const x = list + 40;
    const w = g.w - x - side - 24;
    const tall = @divTrunc((g.h - 46 - 30 - 22) * 11, 20);
    c.plot = .{ .x = x, .y = 46, .w = w, .h = tall };
    c.spectra(g, s, e, c.plot);
    c.past(g, e, .{ .x = x, .y = 46 + tall + 22, .w = w, .h = g.h - 30 - (46 + tall + 22) });
    c.hit(x, 46, w, g.h - 30 - 46, .plot);
    const right = g.w - side - 8;
    const color = inkOf(s, e.picked);
    const half = @divTrunc(g.h - 46 - 30 - 8, 2);
    scope(g, e, .{ .x = right, .y = 46, .w = side, .h = half - 20 }, color);
    c.field(g, e, .{ .x = right, .y = 46 + half + 8, .w = side, .h = half }, color);
    c.says(g, s, e);
}

fn tracks(c: *Self, g: *Screen, s: *const Session, e: *const Emerald, a: Area) void {
    const step = 22;
    const fits: usize = @intCast(@max(1, @divTrunc(a.h, step) - 1));
    var n: usize = 0;
    for (s.strips.items) |*x| n += @intFromBool(x.under == 0);
    c.top = @min(c.top, n -| fits);
    c.line(g, e, a.x, a.y, a.w, s.out.id, "Master", green, true);
    var k: usize = 0;
    for (s.strips.items, 0..) |*x, i| if (x.under == 0) {
        defer k += 1;
        if (k < c.top or k >= c.top + fits) continue;
        var buf: [Label.room + 8]u8 = undefined;
        c.line(g, e, a.x, a.y + step * @as(i32, @intCast(k - c.top + 1)), a.w, x.channel.id, s.title(i, &buf), style.tracks[x.number % style.tracks.len], false);
    };
    if (n > fits) {
        const way = step * @as(i32, @intCast(fits));
        const long = @divTrunc(way * @as(i32, @intCast(fits)), @as(i32, @intCast(n)));
        g.rect(a.x + a.w + 2, a.y + step + @divTrunc(way * @as(i32, @intCast(c.top)), @as(i32, @intCast(n))), 2, long, rim);
    }
}
fn line(c: *Self, g: *Screen, e: *const Emerald, x: i32, y: i32, w: i32, id: u32, name: []const u8, color: u32, always: bool) void {
    const picked = e.picked == id;
    const on = always or e.shows(id);
    if (picked) {
        g.rect(x, y, w, 20, 0x0e261c);
        g.rect(x, y, 2, 20, color);
    }
    g.disc(fl(x * 2 + 26), fl(y * 2 + 20), 8, if (on) color else rim, 1);
    if (!on) g.disc(fl(x * 2 + 26), fl(y * 2 + 20), 5, night, 1);
    g.text(.small, x + 26, y + 4, if (picked) ink else if (on) muted else 0x4a6457, style.fit(name, style.small(w - 30)));
    // The later one is on top.
    c.hit(x, y, w, 20, .{ .pick = id });
    if (!always) c.hit(x, y, 24, 20, .{ .show = id });
}

fn height(c: *const Self, a: Area, at: f32, db: f32) f32 {
    const range = ranges[c.range];
    // The tilt turns the picture around 1 kHz.
    const v = db + tilts[c.tilt] * (at * Emerald.octaves - @log2(1000.0 / Emerald.lowest));
    return fl(a.y * 2) + std.math.clamp(-v / range, 0, 1) * fl(a.h * 2);
}
fn curve(c: *const Self, g: *Screen, a: Area, levels: *const [Emerald.bands]f32, color: u32, thick: f32, alpha: f32) void {
    const step = 2;
    var before: ?[2]f32 = null;
    const bottom = fl((a.y + a.h) * 2) - 0.5;
    var i: usize = 0;
    while (i < Emerald.bands) : (i += step) {
        const at = fl(i) / (Emerald.bands - 1);
        const to = [2]f32{ fl(a.x * 2) + at * fl(a.w * 2), c.height(a, at, @max(levels[i], levels[@min(i + 1, Emerald.bands - 1)])) };
        defer before = to;
        const from = before orelse continue;
        if (from[1] >= bottom and to[1] >= bottom) continue;
        g.stroke(from[0], from[1], to[0], to[1], thick, color, alpha, alpha == 1);
    }
}
fn spectra(c: *Self, g: *Screen, s: *const Session, e: *Emerald, a: Area) void {
    var buf: [160]u8 = undefined;
    g.rect(a.x, a.y, a.w, a.h, well);
    const range = ranges[c.range];
    var db: f32 = 0;
    const each: f32 = if (range > 80) 18 else if (range > 40) 12 else 6;
    while (db < range) : (db += each) {
        const y = a.y + @as(i32, @intFromFloat(db / range * fl(a.h)));
        g.rect(a.x, y, a.w, 1, grid);
        const said = if (db == 0) "0" else print(&buf, "-{d:.0}", .{db});
        g.text(.small, a.x - 6 - Screen.measure(.small, said, 0), y - 5, muted, said);
    }
    for ([_]f32{ 30, 40, 50, 60, 70, 80, 90, 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000, 2000, 3000, 4000, 5000, 6000, 7000, 8000, 9000, 10000 }) |f| {
        const x = a.x + @as(i32, @intFromFloat(Emerald.along(f) * fl(a.w)));
        const main = f == 100 or f == 1000 or f == 10000;
        g.fine(x * 2, a.y * 2, 1, a.h * 2, if (main) 0x24503d else grid);
        const said: []const u8 = if (f == 50 or f == 100 or f == 200 or f == 500) print(&buf, "{d:.0}", .{f}) else if (f == 1000 or f == 2000 or f == 5000 or f == 10000) print(&buf, "{d:.0}k", .{f / 1000}) else continue;
        g.center(.small, x, a.y + a.h + 10, if (main) ink else muted, said, 0);
    }
    g.within(a.x, a.y, a.w, a.h);
    defer g.whole();
    var meetings: [3]Emerald.Meeting = undefined;
    if (c.meet) for (e.meetings(s, &meetings)) |m| {
        const from = a.x + @as(i32, @intFromFloat(fl(m.from) / (Emerald.bands - 1) * fl(a.w)));
        const to = a.x + @as(i32, @intFromFloat(fl(m.to) / (Emerald.bands - 1) * fl(a.w)));
        g.tint(from, a.y, to - from, a.h, amber, 26);
        g.rect(from, a.y, to - from, 2, amber);
    };
    // The picked one is on top, with its light.
    for (&e.sources) |*x| if (x.id != 0 and x.id != e.picked) {
        if (x.id == s.out.id) c.curve(g, a, &x.now, 0x2f8f63, 2, 0.8) else if (e.shows(x.id)) c.curve(g, a, &x.now, inkOf(s, x.id), 3, 0.85);
    };
    if (e.sourceOf(e.picked)) |x| {
        const color = inkOf(s, x.id);
        if (c.peaks) c.curve(g, a, &x.peak, color, 1.5, 0.4);
        for ([_]f32{ 22, 12, 6 }, [_]f32{ 0.05, 0.09, 0.2 }) |thick, alpha| c.curve(g, a, &x.now, color, thick, alpha);
        c.curve(g, a, &x.now, Screen.mix(0xffffff, color, 1, 4), 3, 1);
    }
    if (c.cursor) |at| g.fine(@intFromFloat(fl(a.x * 2) + at * fl(a.w * 2)), a.y * 2, 1, a.h * 2, ink);
}
fn past(c: *Self, g: *Screen, e: *Emerald, a: Area) void {
    g.rect(a.x, a.y, a.w, a.h, Screen.warm(0));
    const x = e.sourceOf(e.picked) orelse return;
    // Every look has a line, two device pixels high, and more if there is room for all.
    const high = @max(2, @divTrunc(a.h * 2, Emerald.history));
    for (0..@min(Emerald.history, @as(usize, @intCast(@divTrunc(a.h * 2, high))))) |ago| {
        const row, const serial = e.past(x, ago);
        if (serial == 0) break;
        g.heat(a.x * 2, a.y * 2 + high * @as(i32, @intCast(ago)), a.w * 2, high, row, serial);
    }
    const second = e.look.rate / Emerald.hop * fl(high) / 2;
    var y: f32 = second;
    var n: usize = 1;
    while (y < fl(a.h) - 4) : (y += second) {
        var buf: [16]u8 = undefined;
        const at = a.y + @as(i32, @intFromFloat(y));
        g.tint(a.x, at, a.w, 1, 0xffffff, 14);
        const said = print(&buf, "{d} s", .{n});
        g.text(.small, a.x - 6 - Screen.measure(.small, said, 0), at - 5, muted, said);
        n += 1;
    }
    if (c.cursor) |at| g.tint(a.x + @as(i32, @intFromFloat(at * fl(a.w))), a.y, 1, a.h, ink, 90);
}

fn scope(g: *Screen, e: *const Emerald, a: Area, color: u32) void {
    var buf: [48]u8 = undefined;
    g.rect(a.x, a.y, a.w, a.h, well);
    for (1..4) |k| g.rect(a.x, a.y + @divTrunc(a.h * @as(i32, @intCast(k)), 4), a.w, 1, grid);
    for (1..8) |k| g.rect(a.x + @divTrunc(a.w * @as(i32, @intCast(k)), 8), a.y, 1, a.h, grid);
    const length: usize = @intFromFloat(@min(4096, e.look.rate * 0.02));
    var top: f32 = 0;
    for (e.wave) |x| top = @max(top, @max(@abs(x[0]), @abs(x[1])));
    // As large as fits, in steps of 6 dB, so that it does not breathe with the sound.
    var zoom: f32 = 1;
    while (top * zoom < 0.45 and zoom < 256) zoom *= 2;
    const begin = e.trigger(length);
    g.within(a.x, a.y, a.w, a.h);
    const mid = fl(a.y * 2 + a.h);
    for ([_]f32{ 14, 7, 3 }, [_]f32{ 0.06, 0.14, 1 }) |thick, alpha| {
        var before: [2]f32 = undefined;
        const points: usize = @intCast(@min(320, a.w));
        for (0..points) |i| {
            const at = fl(i) / fl(points - 1);
            const n = at * fl(length - 1);
            const k: usize = @min(length - 2, @as(usize, @intFromFloat(n)));
            const t = n - fl(k);
            const p = e.wave[begin + k];
            const q = e.wave[begin + k + 1];
            const v = ((p[0] + p[1]) * (1 - t) + (q[0] + q[1]) * t) * 0.5 * zoom;
            const to = [2]f32{ fl(a.x * 2) + at * fl(a.w * 2), mid - std.math.clamp(v, -1.1, 1.1) * fl(a.h) * 0.92 };
            if (i > 0) g.stroke(before[0], before[1], to[0], to[1], thick, if (alpha == 1) Screen.mix(0xffffff, color, 1, 4) else color, alpha, alpha == 1);
            before = to;
        }
    }
    g.whole();
    g.frame(a.x, a.y, a.w, a.h, rim);
    g.text(.small, a.x, a.y + a.h + 5, muted, "WAVE, 20 ms");
    const said = if (top < 1e-5) "silent" else print(&buf, "x{d:.0}   peak {d:.1} dB", .{ zoom, 20 * std.math.log10(top) });
    g.text(.small, a.x + a.w - Screen.measure(.small, said, 0), a.y + a.h + 5, muted, said);
}
/// Left and right as the two diagonals: a voice in the middle is a line up, and what is
/// turned around on one side lies flat.
fn field(_: *Self, g: *Screen, e: *const Emerald, a: Area, color: u32) void {
    var buf: [48]u8 = undefined;
    const size = @min(a.w, a.h - 40);
    const x = a.x + @divTrunc(a.w - size, 2);
    g.rect(a.x, a.y, a.w, size, well);
    const mid = [2]f32{ fl(x * 2 + size), fl(a.y * 2 + size) };
    const r = fl(size) * 0.94;
    for ([_]f32{ -1, 1 }) |k| g.stroke(mid[0] - r * 0.7071 * k, mid[1] - r * 0.7071, mid[0] + r * 0.7071 * k, mid[1] + r * 0.7071, 2, grid, 1, true);
    g.rect(x + @divTrunc(size, 2), a.y, 1, size, grid);
    g.rect(a.x, a.y + @divTrunc(size, 2), a.w, 1, grid);
    g.text(.small, x + 10, a.y + 8, muted, "L");
    g.text(.small, x + size - 16, a.y + 8, muted, "R");
    var top: f32 = 0.02;
    const last = e.wave[e.wave.len - 2048 ..];
    for (last) |p| top = @max(top, @max(@abs(p[0]), @abs(p[1])));
    g.within(a.x, a.y, a.w, size);
    var before: ?[2]f32 = null;
    for (last, 0..) |p, i| {
        if (i % 3 != 0) continue;
        const to = [2]f32{ mid[0] + (p[1] - p[0]) * 0.5 / top * r, mid[1] - (p[0] + p[1]) * 0.5 / top * r };
        if (before) |b| g.stroke(b[0], b[1], to[0], to[1], 2, color, 0.12 + 0.4 * fl(i) / fl(last.len), false);
        before = to;
    }
    g.whole();
    g.frame(a.x, a.y, a.w, size, rim);
    // How alike both sides are, from -1 on the left to 1 on the right.
    const y = a.y + size + 8;
    const like = e.alike();
    g.rect(a.x, y, a.w, 6, well);
    g.rect(a.x + @divTrunc(a.w, 2), y - 2, 1, 10, muted);
    const at = a.x + @as(i32, @intFromFloat((like + 1) * 0.5 * fl(a.w - 4)));
    g.rect(at, y - 1, 4, 8, if (like < -0.1) style.red else green);
    g.text(.small, a.x, y + 14, muted, "LEFT AND RIGHT");
    const said = print(&buf, "correlation {d:.2}", .{like});
    g.text(.small, a.x + a.w - Screen.measure(.small, said, 0), y + 14, if (like < -0.1) style.red else muted, said);
}
/// The line at the foot of the window.
fn says(c: *Self, g: *Screen, s: *const Session, e: *Emerald) void {
    const y = g.h - 20;
    var x: i32 = 10;
    var buf: [200]u8 = undefined;
    var name: [2][Label.room + 8]u8 = undefined;
    var place: [2][16]u8 = undefined;
    if (c.cursor) |at| {
        const f = Emerald.hertz(at);
        const key = 69 + 12 * @log2(f / 440);
        const near = @round(key);
        const n: usize = @intFromFloat(@max(0, near));
        const level = if (e.sourceOf(e.picked)) |src| src.now[@intFromFloat(@round(at * (Emerald.bands - 1)))] else Emerald.floor;
        const said = print(&buf, "{s}   {s}{d} {s}{d:.0} ct   {d:.1} dB", .{ hz(&place[0], f), ([_][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" })[n % 12], @as(i32, @intCast(n / 12)) - 1, if (key >= near) "+" else "-", @abs(key - near) * 100, level });
        g.text(.small, x, y, ink, said);
        x += Screen.measure(.small, said, 0) + 30;
    }
    var meetings: [3]Emerald.Meeting = undefined;
    const all = if (c.meet) e.meetings(s, &meetings) else meetings[0..0];
    for (all) |m| {
        const from = Emerald.hertz(fl(m.from) / (Emerald.bands - 1));
        const to = Emerald.hertz(fl(m.to) / (Emerald.bands - 1));
        const said = print(&buf, "{s} and {s} meet at {s} to {s}", .{ nameOf(s, e.sources[m.a].id, &name[0]), nameOf(s, e.sources[m.b].id, &name[1]), hz(&place[0], from), hz(&place[1], to) });
        if (x + Screen.measure(.small, said, 0) > g.w - 10) break;
        g.text(.small, x, y, amber, said);
        x += Screen.measure(.small, said, 0) + 30;
    }
    if (x == 10) g.text(.small, x, y, muted, style.fit("Click a name to look at that track. Click its dot to show or hide it. Drag in the spectrum to read a frequency. Space plays and stops.", style.small(g.w - 20)));
}

pub fn over(c: *const Self, x: i32, y: i32) ?Action {
    var i = c.count;
    while (i > 0) {
        i -= 1;
        if (c.hits[i].at.has(x, y)) return c.hits[i].action;
    }
    return null;
}
pub fn down(c: *Self, s: *Session, x: i32, y: i32, clicks: usize) void {
    const e = c.eye orelse return;
    switch (c.over(x, y) orelse return) {
        .pick => |id| if (s.patch.find(id) != null) {
            e.picked = id;
            e.calm = false;
        },
        .show => |id| _ = e.toggle(id),
        .freeze => e.frozen = !e.frozen,
        .peaks => c.peaks = !c.peaks,
        .meet => c.meet = !c.meet,
        .tilt => c.tilt = (c.tilt + 1) % tilts.len,
        .range => c.range = (c.range + 1) % ranges.len,
        .plot => {
            c.held = clicks == 1;
            c.cursor = null;
            c.move(x);
        },
    }
}
pub fn move(c: *Self, x: i32) void {
    if (c.held) c.cursor = std.math.clamp(fl(x - c.plot.x) / fl(c.plot.w), 0, 1);
}
pub fn up(c: *Self) void {
    c.held = false;
}
pub fn wheel(c: *Self, x: i32, dy: i32) void {
    if (x > c.plot.x or dy == 0) return;
    if (dy > 0) c.top += 1 else c.top -|= 1;
}

const Test = @import("tests.zig").Test;
const expect = std.testing.expect;

test "Emerald draws in every size, and its buttons do what they say" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    while (s.strips.items.len < 40) _ = try s.addTrack(.audio);
    var c = Self{};
    var g = Screen{};
    defer g.deinit();
    // Without a sound to look at it draws nothing, and nothing goes wrong.
    c.draw(&g, s, false);
    try c.open(s);
    defer c.close(s);
    _ = c.tick(s);
    const e = c.eye.?;
    for ([_][2]i32{ .{ 1000, 640 }, .{ 1400, 860 }, .{ 2560, 1440 } }) |size| {
        g.resize(size[0], size[1]);
        try expect(g.ensure());
        c.cursor = 1;
        c.draw(&g, s, true);
        for (c.hits[0..c.count]) |h| {
            try expect(h.at.x >= 0 and h.at.x + h.at.w <= g.w);
            try expect(h.at.y >= 0 and h.at.y + h.at.h <= g.h);
        }
    }
    const press = struct {
        fn press(w: *Self, on: *Screen, song: *Session, a: Action) !void {
            w.draw(on, song, false);
            for (w.hits[0..w.count]) |h| if (std.meta.eql(h.action, a)) {
                w.down(song, h.at.x + h.at.w - 3, h.at.y + 3, 1);
                return w.up();
            };
            return error.NotOnScreen;
        }
    }.press;
    const first = s.strips.items[0].channel.id;
    try press(&c, &g, s, .{ .pick = first });
    try expect(e.picked == first and e.shows(first));
    try press(&c, &g, s, .{ .show = first });
    try expect(e.picked == first and !e.shows(first));
    try press(&c, &g, s, .freeze);
    try expect(e.frozen);
    try press(&c, &g, s, .tilt);
    try press(&c, &g, s, .range);
    try press(&c, &g, s, .peaks);
    try press(&c, &g, s, .meet);
    try expect(c.tilt == 1 and c.range == 1 and !c.peaks and !c.meet);
    // The list of forty tracks can be scrolled down to the last one, and no further.
    g.resize(1000, 640);
    try expect(g.ensure());
    for (0..60) |_| c.wheel(20, 1);
    const last = s.strips.items[s.strips.items.len - 1].channel.id;
    try press(&c, &g, s, .{ .pick = last });
    try expect(e.picked == last and c.top < 40);
    // A click reads a frequency, and a double click puts that away.
    const x = c.plot.x + @divTrunc(c.plot.w, 3);
    c.down(s, x, c.plot.y + 9, 1);
    try expect(@abs(Emerald.hertz(c.cursor.?) - 200) < 4);
    c.move(5000);
    try expect(c.cursor.? == 1);
    c.up();
    c.move(x);
    try expect(c.cursor.? == 1);
    c.down(s, x, c.plot.y + 9, 2);
    try expect(c.cursor == null);
}
