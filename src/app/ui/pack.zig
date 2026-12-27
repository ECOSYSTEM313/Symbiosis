//! The sounds of a sampler that has many: a map of the keys from left to right and of the
//! strengths from the bottom up, on which every sound has its field. A field is moved with
//! the mouse, and stretched at its edges. Beside the map is the key that plays the sound as
//! it is. Every change makes another pack, so that undo has the old one.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Wolf = @import("drums").Wolf16;
const names = @import("notes.zig").names;
const style = @import("style.zig");
const Zone = Wolf.Zone;

pub const Part = enum { map, lower, higher, remove, view };
pub const Action = struct { id: u32, part: Part };
/// Which sampler was looked at last, which of its sounds, and whether its wave is shown.
pub const State = struct { id: u32 = 0, chosen: usize = 0, wave: bool = false };
const Side = enum { body, low, high, soft, loud };
/// What the mouse holds. `zone` is what the field would become.
pub const Grip = struct { id: u32, index: usize, side: Side, x: i32, y: i32, was: Zone, zone: Zone };

const w = 200;
const h = 34;

pub fn packOf(m: *const Module) ?*const Wolf.Pack {
    const wolf = Session.sampler(m) orelse return null;
    return if (m.get(0) == @backingInt(Wolf.Source.own)) wolf.pack.raw else null;
}
/// Whether the map is there instead of the wave.
pub fn shows(ui: *const Ui, m: *const Module) bool {
    return packOf(m) != null and !(ui.packs.id == m.id and ui.packs.wave);
}
/// The sound whose wave is shown.
pub fn chosen(ui: *const Ui, m: *const Module) ?*const Zone {
    const p = packOf(m) orelse return null;
    return &p.zones[if (ui.packs.id == m.id) @min(ui.packs.chosen, p.zones.len - 1) else 0];
}
fn nameOf(buf: []u8, key: u7) []const u8 {
    return style.print(buf, "{s}{d}", .{ names[key % 12], @as(i32, key / 12) - 1 });
}
fn left(key: i32) i32 {
    return @divTrunc(key * w, 128);
}
fn area(z: *const Zone, x: i32, y: i32) style.Area {
    const a = left(z.low);
    const top = @divTrunc((127 - @as(i32, z.loud)) * h, 127);
    const bottom = @divTrunc((128 - @as(i32, z.soft)) * h, 127);
    return .{ .x = x + a, .y = y + top, .w = @max(2, left(@as(i32, z.high) + 1) - a), .h = @max(2, bottom - top) };
}
pub fn draw(ui: *Ui, m: *const Module, x: i32, y: i32) void {
    const g = &ui.screen;
    const p = packOf(m).?;
    g.rect(x, y, w, h, style.deep);
    for (0..11) |octave| g.rect(x + left(@intCast(12 * octave)), y, 1, h, style.panel);
    const now = chosen(ui, m).?;
    for (p.zones) |*z| if (z != now) {
        const a = area(z, x, y);
        g.rect(a.x, a.y, a.w, a.h, style.edge);
        g.frame(a.x, a.y, a.w, a.h, style.deep);
    };
    const held = ui.drag == .pack and ui.drag.pack.id == m.id;
    const z = if (held) &ui.drag.pack.zone else now;
    const a = area(z, x, y);
    g.rect(a.x, a.y, a.w, a.h, style.drums);
    const root: i32 = @intFromFloat(@round(z.root));
    g.rect(x + left(root), a.y, 2, a.h, style.bright);
    ui.hit(x, y, w, h, .{ .pack = .{ .id = m.id, .part = .map } });
}
/// The keys and the strengths of the chosen sound, in one line.
pub fn tell(ui: *const Ui, m: *const Module, buf: []u8) []const u8 {
    const z = if (ui.drag == .pack and ui.drag.pack.id == m.id) &ui.drag.pack.zone else chosen(ui, m).?;
    var a: [8]u8 = undefined;
    var b: [8]u8 = undefined;
    return style.print(buf, "{s} to {s}, {d} to {d}", .{ nameOf(&a, z.low), nameOf(&b, z.high), z.soft, z.loud });
}
/// The buttons beside it, where there is room for them.
pub fn buttons(ui: *Ui, m: *const Module, x: i32, y: i32) void {
    const g = &ui.screen;
    const z = if (ui.drag == .pack and ui.drag.pack.id == m.id) &ui.drag.pack.zone else chosen(ui, m).?;
    var a: [8]u8 = undefined;
    var buf: [24]u8 = undefined;
    ui.button(x, y + 6, 20, "←", style.dim, false, .{ .pack = .{ .id = m.id, .part = .lower } });
    g.center(.small, x + 58, y + 13, style.bright, style.print(&buf, "ROOT {s}", .{nameOf(&a, @intFromFloat(@round(z.root)))}), 0);
    ui.button(x + 96, y + 6, 20, "→", style.dim, false, .{ .pack = .{ .id = m.id, .part = .higher } });
    ui.button(x + 122, y + 6, 46, if (shows(ui, m)) "WAVE" else "KEYS", style.teal, false, .{ .pack = .{ .id = m.id, .part = .view } });
    if (packOf(m).?.zones.len > 1) ui.button(x + 174, y + 6, 20, "×", style.dim, false, .{ .pack = .{ .id = m.id, .part = .remove } });
}

pub fn down(ui: *Ui, s: *Session, a: Action, at: style.Area, x: i32, y: i32) !void {
    const m = s.patch.find(a.id) orelse return;
    const p = packOf(m) orelse return;
    if (ui.packs.id != a.id) ui.packs = .{ .id = a.id };
    ui.packs.chosen = @min(ui.packs.chosen, p.zones.len - 1);
    var z = p.zones[ui.packs.chosen];
    switch (a.part) {
        .view => ui.packs.wave = !ui.packs.wave,
        .lower, .higher => {
            // A whole step always ends on a key.
            z.root = std.math.clamp(if (a.part == .lower) @ceil(z.root) - 1 else @floor(z.root) + 1, 0, 127);
            try change(ui, s, m, ui.packs.chosen, z);
        },
        .remove => try change(ui, s, m, ui.packs.chosen, null),
        .map => {
            // Of those that lie there, the one after the last one that was chosen.
            const n = p.zones.len;
            const i = for (0..n) |k| {
                const i = (ui.packs.chosen + k) % n;
                if (area(&p.zones[i], at.x, at.y).has(x, y)) break i;
            } else return;
            ui.packs.chosen = i;
            const f = area(&p.zones[i], at.x, at.y);
            const side: Side = if (f.w > 7 and x < f.x + 3 or f.w <= 7 and x < f.x + 1) .low else if (x >= f.x + f.w - 2) .high else if (f.h > 9 and y < f.y + 3) .loud else if (f.h > 9 and y >= f.y + f.h - 3) .soft else .body;
            ui.drag = .{ .pack = .{ .id = a.id, .index = i, .side = side, .x = x, .y = y, .was = p.zones[i], .zone = p.zones[i] } };
        },
    }
}
pub fn move(ui: *Ui, x: i32, y: i32) void {
    const g = &ui.drag.pack;
    const keys = @divTrunc((x - g.x) * 128, w);
    const force = @divTrunc((g.y - y) * 127, h);
    const a = &g.was;
    const z = &g.zone;
    switch (g.side) {
        .low => z.low = @intCast(std.math.clamp(a.low + keys, 0, @as(i32, a.high))),
        .high => z.high = @intCast(std.math.clamp(a.high + keys, @as(i32, a.low), 127)),
        .soft => z.soft = @intCast(std.math.clamp(a.soft + force, 1, @as(i32, a.loud))),
        .loud => z.loud = @intCast(std.math.clamp(a.loud + force, @as(i32, a.soft), 127)),
        .body => {
            const root: i32 = @intFromFloat(@round(a.root));
            const by = std.math.clamp(keys, -@min(@as(i32, a.low), root), 127 - @max(@as(i32, a.high), root));
            z.low = @intCast(a.low + by);
            z.high = @intCast(a.high + by);
            z.root = a.root + @as(f32, @floatFromInt(by));
        },
    }
}
/// The mouse lets go. One that did not move only wants to hear it.
pub fn leave(ui: *Ui, s: *Session, g: Grip) !void {
    const m = s.patch.find(g.id) orelse return;
    if (!std.meta.eql(g.was, g.zone)) return change(ui, s, m, g.index, g.zone);
}
/// Another pack with this sound changed, or without it.
fn change(ui: *Ui, s: *Session, m: *const Module, index: usize, to: ?Zone) !void {
    const p = packOf(m) orelse return;
    if (index >= p.zones.len) return;
    var zones: [Wolf.Pack.most]Zone = undefined;
    @memcpy(zones[0..p.zones.len], p.zones);
    var n = p.zones.len;
    if (to) |z| zones[index] = z else {
        if (n == 1) return;
        n -= 1;
        std.mem.copyForwards(Zone, zones[index..n], p.zones[index + 1 ..]);
    }
    const next = try Wolf.Pack.create(s.engine.alloc, zones[0..n]);
    errdefer next.destroy();
    const made = try s.renew(m.id);
    Session.sampler(made).?.give(next);
    ui.packs = .{ .id = made.id, .chosen = @min(index, n - 1), .wave = ui.packs.wave };
    if (ui.focus == .device and ui.focus.device == m.id) ui.focus = .{ .device = made.id };
}

test "the fields of a pack are moved, stretched and taken out, and undo has them all again" {
    const Test = @import("tests.zig").Test;
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const alloc = std.testing.allocator;
    const i = try s.addTrack(.midi);
    t.ui.select(s, i);
    const m = try s.load(i, .{ .kind = .wolf16 }, null);
    var tone: [2000]f32 = undefined;
    for (&tone, 0..) |*v, k| v.* = @sin(@as(f32, @floatFromInt(k)) * 0.05);
    const own = try Wolf.Own.init(alloc, "Tone", 48000, &tone);
    defer own.destroy();
    Session.setPack(m, try .create(alloc, &.{ .{ .own = own, .low = 0, .high = 59, .root = 48 }, .{ .own = own, .low = 60, .high = 100, .soft = 1, .loud = 127, .root = 72 } }));
    try s.history.mark(s);
    t.ui.show(s, m.id);
    const Now = struct {
        fn zones(x: *Session) []const Zone {
            var last: ?*const Module = null;
            for (x.patch.modules.items) |y| if (y.kind == .wolf16) {
                last = y;
            };
            return packOf(last.?).?.zones;
        }
        fn id(x: *Session) u32 {
            var last: u32 = 0;
            for (x.patch.modules.items) |y| if (y.kind == .wolf16) {
                last = y.id;
            };
            return last;
        }
    };
    _ = try t.spot(.{ .pack = .{ .id = Now.id(s), .part = .map } });
    const map = for (t.ui.hits[0..t.ui.count]) |*x| {
        if (x.action == .pack and x.action.pack.part == .map) break x.at;
    } else unreachable;
    // Twelve keys up.
    t.drag(.{ map.x + left(80), map.y + 17 }, .{ map.x + left(80) + 19, map.y + 17 });
    const equal = std.testing.expectEqual;
    try equal([3]u7{ 72, 112, 84 }, .{ Now.zones(s)[1].low, Now.zones(s)[1].high, @as(u7, @intFromFloat(Now.zones(s)[1].root)) });
    // The upper edge down by half.
    t.ui.draw(s);
    t.drag(.{ map.x + left(90), map.y + 1 }, .{ map.x + left(90), map.y + 18 });
    try equal(64, Now.zones(s)[1].loud);
    try t.click(.{ .pack = .{ .id = Now.id(s), .part = .lower } });
    try equal(83, Now.zones(s)[1].root);
    try t.click(.{ .pack = .{ .id = Now.id(s), .part = .remove } });
    try equal(1, Now.zones(s).len);
    for (0..2) |_| t.ui.command(s, .undo);
    try equal(84, Now.zones(s)[1].root);
    for (0..2) |_| t.ui.command(s, .undo);
    try equal(72, Now.zones(s)[1].root);
    try equal(60, Now.zones(s)[1].low);
}
