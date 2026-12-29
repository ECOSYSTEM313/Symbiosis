//! A single-pointer performance surface. The panel borrows only a snapshot
//! and an RGB pixel buffer. Rendering and hit testing share the same layout.
const std = @import("std");
const font = @import("../app/font.zig");
const Control = @import("control.zig");
const Panel = @This();
pub const Phase = enum { down, move, up, cancel };
pub const Page = enum { perform, controls, mixer, steps };

page: Page = .perform,
link: Control.Link = .{ .source = .touch, .generation = 0 },
drag: union(enum) {
    none,
    level: struct { id: u32, rail: Box, top: u8, vertical: bool = false },
    parameter: struct { bank: u2, slot: u3, rail: Box, initial: u8, origin: ?u32 },
    key: u7,
} = .none,

pub const Box = struct {
    x: u32,
    y: u32,
    w: u32,
    h: u32,

    pub fn has(b: Box, x: u32, y: u32) bool {
        return x >= b.x and y >= b.y and x < b.x + b.w and y < b.y + b.h;
    }
    pub fn inset(b: Box, dx: u32, dy: u32) Box {
        const a = @min(b.w / 2, dx);
        const c = @min(b.h / 2, dy);
        return .{ .x = b.x + a, .y = b.y + c, .w = b.w - 2 * a, .h = b.h - 2 * c };
    }
    pub fn across(b: Box, start: u32, end: u32) Box {
        return .{ .x = b.x + start, .y = b.y, .w = end - start, .h = b.h };
    }
    pub fn column(b: Box, i: u32, count: u32) Box {
        return b.across(i * b.w / count, (i + 1) * b.w / count);
    }
    pub fn span(b: Box, start: u32, end: u32) Box {
        return .{ .x = b.x, .y = b.y + start * b.h / 100, .w = b.w, .h = end * b.h / 100 - start * b.h / 100 };
    }
    fn value(b: Box, x: u32, top: u8) u8 {
        const distance = @min(b.w - 1, x -| b.x);
        return @intCast((distance * top + (b.w - 1) / 2) / (b.w - 1));
    }
    fn vertical(b: Box, y: u32) u8 {
        const distance = b.h - 1 - @min(b.h - 1, y -| b.y);
        return @intCast((distance * Control.track_max + (b.h - 1) / 2) / (b.h - 1));
    }
    fn grid(b: Box, index: usize, columns: u32, count: u32) Box {
        const i: u32 = @intCast(index);
        const step = 100 / (count / columns);
        return b.span(i / columns * step, (i / columns + 1) * step).column(i % columns, columns);
    }
};

const white = [_]u7{ 60, 62, 64, 65, 67, 69, 71, 72 };
const black = [_]u32{ 1, 2, 4, 5, 6 };
pub const Layout = struct {
    gap: u32,
    unit: u32,
    brand: Box,
    transport: Box,
    tabs: Box,
    header: Box,
    body: Box,
    prev: Box,
    title: Box,
    next: Box,
    mute: Box,
    mixer: [2]Box,
    scenes: Box,
    pads: Box,
    columns: u32,
    keys: Box,

    pub fn init(w: u32, h: u32) ?Layout {
        if (w < 240 or h < 240 or w > 16384 or h > 16384) return null;
        const portrait = w < h or w < 400;
        const u = @max(6, @min(w / @as(u32, if (portrait) 40 else 58), h / 36));
        const gap = @max(2, u / 3);
        const area = (Box{ .x = 0, .y = 0, .w = w, .h = h }).inset(gap, gap);
        const bar = area.span(0, 12);
        const track = area.span(23, 35);
        const brand_w = if (bar.w >= 49 * u) 14 * u else 0;
        const arrow_w = @min(track.w / 7, @max(5 * u, track.h));
        const mute_w = @min(track.w / 4, 9 * u);
        const keyboard_at: u32 = if (portrait) 82 else 78;
        const scenes = area.span(if (portrait) 53 else 55, keyboard_at);
        return .{
            .gap = gap,
            .unit = u,
            .brand = bar.across(0, brand_w),
            .transport = bar.across(brand_w, bar.w),
            .tabs = area.span(12, 23),
            .header = track,
            .body = area.span(35, 100),
            .prev = track.across(0, arrow_w),
            .title = track.across(arrow_w, track.w - mute_w - arrow_w),
            .next = track.across(track.w - mute_w - arrow_w, track.w - mute_w),
            .mute = track.across(track.w - mute_w, track.w),
            .mixer = if (portrait) .{ area.span(35, 44), area.span(44, 53) } else .{ area.span(35, 45), area.span(45, 55) },
            .scenes = scenes.across(0, 8 * u),
            .pads = scenes.across(8 * u, scenes.w),
            .columns = if (portrait) 4 else 8,
            .keys = area.span(keyboard_at, 100).inset(gap, gap),
        };
    }
    fn tab(l: Layout, page: Page) Box {
        return l.tabs.column(@backingInt(page), 4);
    }
    fn bank(l: Layout, i: u2) Box {
        return l.header.across(l.header.w / 2, l.header.w).column(i, 4);
    }
    fn control(l: Layout, i: usize) Box {
        return l.body.grid(i, if (l.body.w * 4 < l.body.h * 5) 2 else 4, 8).inset(l.gap, l.gap);
    }
    fn strip(l: Layout, i: usize) Box {
        return l.body.grid(i, if (l.body.w >= 480 and l.body.w >= 2 * l.body.h) 8 else 4, 8).inset(l.gap, l.gap);
    }
    fn mixArrow(l: Layout, forward: bool) Box {
        const w = l.mute.w;
        return if (forward) l.mute else l.header.across(0, w);
    }
    fn navigator(l: Layout, right: bool) Box {
        return l.body.span(0, 20).column(@intFromBool(right), 2);
    }
    fn arrow(l: Layout, right: bool, forward: bool) Box {
        const b = l.navigator(right);
        const w = @min(b.w / 4, @max(b.h, 4 * l.unit));
        return if (forward) b.across(b.w - w, b.w) else b.across(0, w);
    }
    fn step(l: Layout, i: usize) Box {
        return l.body.span(20, 100).grid(i, if (l.body.w >= 2 * l.body.h) 8 else 4, 16).inset(l.gap, l.gap);
    }
    fn pad(l: Layout, index: u32) Box {
        return l.pads.grid(index, l.columns, 16);
    }
    fn slider(l: Layout, i: usize) Box {
        const row = l.mixer[i];
        return row.across(8 * l.unit, row.w - 5 * l.unit);
    }
    fn rail(l: Layout, i: usize) Box {
        return l.slider(i).inset(l.unit, 0);
    }
    fn sharp(l: Layout, index: u32) Box {
        const center = l.keys.w * index / @as(u32, white.len);
        const radius = l.keys.w / 26;
        return l.keys.across(center - radius, center + radius).span(0, 58);
    }
    fn keyAt(l: Layout, x: u32, y: u32) ?u7 {
        if (!l.keys.has(x, y)) return null;
        for (black) |i| if (l.sharp(i).has(x, y)) return white[i] - 1;
        for (white, 0..) |pitch, i| if (l.keys.column(@intCast(i), white.len).has(x, y)) return pitch;
        return null;
    }
};

fn release(p: *Panel, q: *Control.Queue, ns: u64) void {
    if (p.drag == .key) q.push(p.link, ns, .{ .key = .{ .pitch = p.drag.key, .velocity = 0 } });
    p.drag = .none;
}
fn play(p: *Panel, q: *Control.Queue, ns: u64, pitch: u7) void {
    if (p.drag == .key and p.drag.key == pitch) return;
    p.release(q, ns);
    p.drag = .{ .key = pitch };
    q.push(p.link, ns, .{ .key = .{ .pitch = pitch, .velocity = 100 } });
}

fn valid(s: *const Control.Steps, i: u4) bool {
    return s.available and i < s.count and s.valid & (@as(u16, 1) << i) != 0;
}
fn parameterRail(tile: Box) Box {
    return tile.inset(tile.w / 10, 0).span(30, 73);
}
fn stripRail(tile: Box) Box {
    return tile.span(31, 73);
}

/// The fader's channel and bounds belong to the original press. Changing
/// the selected track with an encoder during a drag cannot retarget it.
pub fn touch(p: *Panel, q: *Control.Queue, v: *const Control.View, ns: u64, width: u32, height: u32, x: u32, y: u32, phase: Phase) void {
    if (phase != .move) p.release(q, ns);
    if (phase == .up or phase == .cancel) return;
    const l = Layout.init(width, height) orelse return p.release(q, ns);
    if (phase == .move) {
        switch (p.drag) {
            .none => {},
            .level => |f| q.push(p.link, ns, .{ .level = .{ .id = f.id, .value = if (f.vertical) f.rail.vertical(y) else f.rail.value(x, f.top) } }),
            .parameter => |a| {
                // Knobs respond to relative drag. A press for orientation never
                // changes the patch. Faders, in contrast, follow the finger.
                const value: u8 = if (a.origin) |origin| blk: {
                    const delta = @divTrunc((@as(i64, origin) - y) * 127, @max(64, height / 3));
                    break :blk @intCast(std.math.clamp(a.initial + delta, 0, 127));
                } else a.rail.value(x, 127);
                q.push(p.link, ns, .{ .parameter = .{ .bank = a.bank, .slot = a.slot, .value = value } });
            },
            .key => p.play(q, ns, l.keyAt(x, y) orelse return p.release(q, ns)),
        }
        return;
    }
    p.link = q.link(.touch);
    for ([_]Control.Action{ .play, .stop, .panic }, 0..) |action, i| {
        if (l.transport.column(@intCast(i), 3).inset(l.gap, l.gap).has(x, y)) return q.push(p.link, ns, action);
    }
    for (std.enums.values(Page)) |page| {
        if (l.tab(page).has(x, y)) {
            p.page = page;
            return;
        }
    }
    if (p.page == .controls) {
        for (0..4) |i| if (l.bank(@intCast(i)).has(x, y)) return q.push(p.link, ns, .{ .surface_bank = @intCast(i) });
        for (&v.slots, 0..) |*slot, i| {
            const tile = l.control(i);
            if (!slot.active or !tile.has(x, y)) continue;
            const rail = parameterRail(tile);
            if (slot.kind != .button) p.drag = .{ .parameter = .{
                .bank = v.surface_bank,
                .slot = @intCast(i),
                .rail = rail,
                .initial = slot.value,
                .origin = if (slot.kind == .knob) y else null,
            } };
            const value: u8 = switch (slot.kind) {
                .button => if (slot.value < 64) 127 else 0,
                .fader => rail.value(x, 127),
                .knob => return,
            };
            return q.push(p.link, ns, .{ .parameter = .{ .bank = v.surface_bank, .slot = @intCast(i), .value = value } });
        }
        return;
    }
    if (p.page == .mixer) {
        if (v.mix_bank > 0 and l.mixArrow(false).has(x, y)) return q.push(p.link, ns, .{ .mix_bank = -1 });
        if (v.mix_bank +| 1 < v.mix_banks and l.mixArrow(true).has(x, y)) return q.push(p.link, ns, .{ .mix_bank = 1 });
        for (&v.strips, 0..) |*strip, i| {
            const tile = l.strip(i);
            if (strip.id == 0 or !tile.has(x, y)) continue;
            if (tile.span(0, 24).has(x, y)) return q.push(p.link, ns, .{ .select = strip.id });
            if (tile.span(79, 100).has(x, y)) return q.push(p.link, ns, .{ .mute = strip.id });
            const rail = stripRail(tile);
            p.drag = .{ .level = .{ .id = strip.id, .rail = rail, .top = Control.track_max, .vertical = true } };
            return q.push(p.link, ns, .{ .level = .{ .id = strip.id, .value = rail.vertical(y) } });
        }
        return;
    }
    if (l.prev.inset(l.gap, l.gap).has(x, y)) return q.push(p.link, ns, .previous);
    if (l.next.inset(l.gap, l.gap).has(x, y)) return q.push(p.link, ns, .next);
    if (p.page == .steps) {
        const s = &v.steps;
        if (!s.available) return;
        if (l.mute.has(x, y)) return q.push(p.link, ns, .sequence);
        for ([_]bool{ false, true }) |forward| {
            const by: i8 = if (forward) 1 else -1;
            if (s.lanes > 1 and l.arrow(false, forward).has(x, y)) return q.push(p.link, ns, .{ .lane = by });
            if (canPage(s, forward) and l.arrow(true, forward).has(x, y)) return q.push(p.link, ns, .{ .step_page = by });
        }
        for (0..16) |i| if (valid(s, @intCast(i)) and l.step(i).has(x, y)) return q.push(p.link, ns, .{ .step = @intCast(i) });
        return;
    }
    if (l.keyAt(x, y)) |pitch| return p.play(q, ns, pitch);
    for ([_]u32{ v.channel, v.master }, 0..) |id, i| {
        if (!l.slider(i).has(x, y) or id == 0) continue;
        const rail = l.rail(i);
        const top = if (i == 0) Control.track_max else Control.master_max;
        p.drag = .{ .level = .{ .rail = rail, .id = id, .top = top } };
        return q.push(p.link, ns, .{ .level = .{ .id = id, .value = rail.value(x, top) } });
    }
    for (0..16) |i| {
        if (available(v, i) and l.pad(@intCast(i)).inset(l.gap, l.gap).has(x, y))
            return q.push(p.link, ns, .{ .scene = @intCast(i) });
    }
    if (v.channel != 0 and l.mute.inset(l.gap, l.gap).has(x, y)) q.push(p.link, ns, .{ .mute = v.channel });
}

fn available(v: *const Control.View, i: usize) bool {
    return v.scenes & (@as(u16, 1) << @intCast(i)) != 0;
}
fn canPage(s: *const Control.Steps, forward: bool) bool {
    return if (forward) s.page +| 1 < s.pages else s.page != 0;
}

pub const back = 0x0f1117;
pub const dark = 0x141722;
pub const raised = 0x222634;
pub const edge = 0x363f53;
pub const dim = 0x9da9c0;
pub const bright = 0xe9ecf5;
pub const teal = 0x45dcc0;
pub const gold = 0xffd23f;
pub const red = 0xff6278;
pub const violet = 0xb4a1ff;
pub const blue = 0x6dc9ff;

pub const Canvas = struct {
    pixels: []u32,
    stride: u32,
    layout: Layout,

    pub fn fill(c: Canvas, b: Box, color: u32) void {
        for (b.y..b.y + b.h) |y| @memset(c.pixels[y * c.stride + b.x ..][0..b.w], color);
    }
    pub fn border(c: Canvas, b: Box, line: u32, inside: u32) void {
        c.fill(b, line);
        const thickness = @max(1, c.layout.gap / 2);
        c.fill(b.inset(thickness, thickness), inside);
    }
    fn blend(under: u32, ink: u32, a: u32) u32 {
        const b = 255 - a;
        const rb = (((under & 0xff00ff) * b + (ink & 0xff00ff) * a + 0x800080) >> 8) & 0xff00ff;
        const g = (((under & 0xff00) * b + (ink & 0xff00) * a + 0x8000) >> 8) & 0xff00;
        return rb | g;
    }
    pub fn text(c: Canvas, b: Box, unit: u32, color: u32, str: []const u8) void {
        const w = @min(unit, b.h * 13 / 28);
        if (w == 0 or b.w < w) return;
        const h = w * 28 / 13;
        const face: font.Face = if (w > 15) .stage else .body;
        const cell = font.cell(face);
        const length = font.length(str);
        const n = @min(length, b.w / w);
        const left = b.x + (b.w - n * w) / 2;
        const top = b.y + (b.h - h) / 2;
        var it = font.Text{ .str = str };
        for (0..n) |i| {
            const mark = if (i + 1 == n and n < length) '…' else it.next() orelse return;
            const mask = font.glyph(face, mark);
            for (0..h) |y| {
                const a = (4 * y + 1) * cell.h / (4 * h) * cell.w;
                const z = (4 * y + 3) * cell.h / (4 * h) * cell.w;
                for (0..w) |x| {
                    const s = (4 * x + 1) * cell.w / (4 * w);
                    const e = (4 * x + 3) * cell.w / (4 * w);
                    const coverage = (@as(u32, mask[a + s]) + mask[a + e] + mask[z + s] + mask[z + e]) / 4;
                    if (coverage == 0) continue;
                    const dst = &c.pixels[(top + y) * c.stride + left + i * w + x];
                    dst.* = blend(dst.*, color, coverage);
                }
            }
        }
    }
    pub fn button(c: Canvas, b: Box, label: []const u8, accent: u32, active: bool) void {
        const l = c.layout;
        const face = b.inset(l.gap, l.gap);
        c.border(face, if (active or accent != bright) accent else edge, if (active) accent else raised);
        c.text(face, l.unit + l.unit / 4, if (active) back else accent, label);
    }
    fn tabs(c: Canvas, chosen: Page) void {
        const l = c.layout;
        for (std.enums.values(Page), [_][]const u8{ "PERFORM", "CONTROLS", "MIXER", "STEPS" }, [_]u32{ teal, violet, blue, gold }) |page, title, color| {
            const b = l.tab(page).inset(l.gap, l.gap);
            const active = chosen == page;
            c.fill(b, if (active) blend(back, color, 56) else dark);
            c.fill(b.span(92, 100), if (active) color else edge);
            c.text(b, l.unit, if (active) color else dim, title);
        }
    }

    /// 270 degree sweep clockwise from lower left. All stroke pixels fit
    /// the circle, avoiding clipping work and per-pixel angle calculations.
    fn dial(c: Canvas, b: Box, value: u8, color: u32) void {
        const radius = @min(b.w, b.h) / 2;
        const r: i32 = @intCast(radius);
        const angle = (0.75 + 1.5 * @as(f32, @floatFromInt(value)) / 127) * std.math.pi;
        const vx: i32 = @intFromFloat(@cos(angle) * 4096);
        const vy: i32 = @intFromFloat(@sin(angle) * 4096);
        const x0 = b.x + b.w / 2 - radius;
        const y0 = b.y + b.h / 2 - radius;
        const inner = r - @max(2, @divTrunc(r, 6));
        const face = @max(0, inner - @max(1, @divTrunc(r, 12)));
        const spoke = @max(1, @divTrunc(r, 18)) * 4096;
        for (0..radius * 2) |j| {
            const dy = @as(i32, @intCast(j)) - r;
            for (0..radius * 2) |i| {
                const dx = @as(i32, @intCast(i)) - r;
                const d = dx * dx + dy * dy;
                if (d > r * r) continue;
                const dst = &c.pixels[(y0 + j) * c.stride + x0 + i];
                const cross = dx * vy - dy * vx;
                if (d < face * face) {
                    const ink: u32 = if (@abs(cross) <= spoke and dx * vx + dy * vy > r * 1024) bright else edge;
                    dst.* = blend(dst.*, ink, rimCoverage(face * face - d, face));
                } else if (d >= inner * inner and dy <= @abs(dx)) {
                    // Split the arc at 12 o'clock. On the pointer's side
                    // the sign of the cross product determines the fill.
                    const on = if ((dx < 0) != (vx < 0)) dx < 0 else cross >= 0;
                    const alpha = @min(rimCoverage(r * r - d, r), rimCoverage(d - inner * inner, inner));
                    dst.* = blend(dst.*, if (on) color else edge, alpha);
                }
            }
        }
    }
    fn rimCoverage(distance_squared: i32, radius: i32) u32 {
        // At the rim, one pixel changes the squared distance by about 2r.
        return @intCast(@divTrunc(@min(2 * radius, distance_squared) * 255, @max(1, 2 * radius)));
    }
    fn controls(c: Canvas, p: *const Panel, v: *const Control.View) void {
        const l = c.layout;
        const u = l.unit;
        const head = l.header.across(0, l.header.w / 2);
        var buf: [48]u8 = undefined;
        const label = if (v.bank_name.len > 0) v.bank_name.text() else std.fmt.bufPrint(&buf, "Bank {d}", .{@as(u8, v.surface_bank) + 1}) catch "";
        c.text(head.inset(l.gap, 0), u + u / 4, bright, label);
        for ([_][]const u8{ "1", "2", "3", "4" }, 0..) |number, i| {
            const active = i == v.surface_bank;
            c.button(l.bank(@intCast(i)), number, if (active) violet else bright, active);
        }
        const empty = for (v.slots) |s| {
            if (s.active) break false;
        } else true;
        if (empty) {
            c.text(l.body.span(24, 50), u + u / 3, violet, "No controls in this bank");
            c.text(l.body.span(50, 72), u, dim, "Map devices in the desktop Controls page");
            return;
        }
        for (&v.slots, 0..) |*s, i| {
            const tile = l.control(i);
            if (!s.active) {
                c.border(tile, edge, dark);
                c.text(tile, u, dim, std.fmt.bufPrint(&buf, "EMPTY {d}", .{i + 1}) catch "");
                continue;
            }
            const held = p.drag == .parameter and p.drag.parameter.bank == v.surface_bank and p.drag.parameter.slot == i;
            const accent: u32 = if (held) bright else violet;
            c.border(tile, if (held) accent else edge, raised);
            const inset = tile.inset(l.gap * 2, 0);
            c.text(inset.span(3, 24), u, bright, s.name.text());
            const value = @min(127, s.value);
            const readout = if (s.display.len > 0) s.display.text() else std.fmt.bufPrint(&buf, "{d}", .{value}) catch "";
            switch (s.kind) {
                .knob => c.dial(inset.span(26, 77), value, accent),
                .fader => {
                    const rail = parameterRail(tile);
                    const at = value * (rail.w - 1) / 127;
                    const bar = rail.span(41, 59);
                    c.fill(bar, edge);
                    c.fill(bar.across(0, at), accent);
                    c.fill(rail.across(at -| u / 3, @min(rail.w, at + u / 3 + 1)).span(15, 85), bright);
                },
                .button => {
                    const on = value >= 64;
                    const face = tile.inset(tile.w / 10, 0).span(30, 87);
                    c.border(face, if (on) accent else dim, if (on) accent else dark);
                    const text_value = if (s.display.len != 0) s.display.text() else if (on) "ON" else "OFF";
                    c.text(face.inset(l.gap, 0), u + u / 4, if (on) back else bright, text_value);
                    continue;
                },
            }
            c.text(inset.span(76, 97), u, accent, readout);
        }
    }
    fn strips(c: Canvas, v: *const Control.View) void {
        const l = c.layout;
        const u = l.unit;
        var buf: [48]u8 = undefined;
        const heading = l.header.across(l.mute.w, l.header.w - l.mute.w);
        c.text(heading, u, blue, std.fmt.bufPrint(&buf, "FADERS  {d}/{d}", .{ v.mix_bank +| 1, @max(1, v.mix_banks) }) catch "");
        if (v.mix_banks > 1) {
            c.button(l.mixArrow(false), "←", if (v.mix_bank > 0) bright else edge, false);
            c.button(l.mixArrow(true), "→", if (v.mix_bank +| 1 < v.mix_banks) bright else edge, false);
        }
        for (&v.strips, 0..) |*strip, i| {
            const tile = l.strip(i);
            if (strip.id == 0) {
                c.border(tile, edge, dark);
                continue;
            }
            const selected = strip.id == v.channel;
            c.border(tile, if (selected) blue else edge, dark);
            const head = tile.span(0, 24).inset(l.gap, l.gap / 2 + 1);
            c.fill(head, if (selected) blue else raised);
            const ink: u32 = if (selected) back else bright;
            const number = std.fmt.bufPrint(&buf, "{d}", .{strip.level}) catch "";
            if (head.h < 22) {
                const split = head.w - @min(3 * u + 1, head.w / 2);
                c.text(head.across(0, split), u, ink, strip.name.text());
                c.text(head.across(split, head.w), u, if (selected) back else blue, number);
            } else {
                c.text(head.span(0, 57), u * 4 / 5, ink, strip.name.text());
                c.text(head.span(53, 100), u * 4 / 5, ink, number);
            }
            const b = stripRail(tile);
            const center = b.w / 2;
            const width = @max(2, u / 3);
            const track = b.across(center - width, center + width);
            const pos = (b.h - 1) * (Control.track_max - @min(Control.track_max, strip.level)) / Control.track_max;
            c.fill(track, edge);
            c.fill(.{ .x = track.x, .y = b.y + pos, .w = track.w, .h = b.h - pos }, if (strip.muted) dim else blue);
            for (0..11) |j| {
                const tick = b.y + @as(u32, @intCast(j)) * (b.h - 1) / 10;
                const length = if (j == 2) u else u / 2;
                const color: u32 = if (j == 2) bright else edge;
                c.fill(.{ .x = b.x + center - 2 * width - length, .y = tick, .w = length, .h = 1 }, color);
                c.fill(.{ .x = b.x + center + 2 * width, .y = tick, .w = length, .h = 1 }, color);
            }
            const thumb = b.across(b.w / 5, b.w - b.w / 5);
            const h = @max(2, @min(u / 2, b.h / 10));
            c.fill(.{ .x = thumb.x, .y = b.y + pos - h, .w = thumb.w, .h = 2 * h + 1 }, bright);
            c.fill(.{ .x = thumb.x, .y = b.y + pos, .w = thumb.w, .h = 1 }, back);
            const mute = tile.span(79, 100).inset(l.gap, l.gap);
            c.fill(mute, if (strip.muted) red else raised);
            c.text(mute, u * 4 / 5, if (strip.muted) back else dim, if (strip.muted) "MUTED" else "MUTE");
        }
    }
    fn steps(c: Canvas, s: *const Control.Steps) void {
        const l = c.layout;
        const u = l.unit;
        if (!s.available) {
            c.text(l.body.span(20, 49), u, gold, if (s.reason.len != 0) s.reason.text() else "No MIDI clip");
            c.text(l.body.span(50, 72), u, dim, "Select a track with a MIDI clip");
            return;
        }
        c.button(l.mute, if (s.enabled) "SEQ ON" else "SEQ OFF", gold, s.enabled);
        var buf: [48]u8 = undefined;
        for ([_]bool{ false, true }) |right| {
            const prev = l.arrow(right, false);
            const next = l.arrow(right, true);
            const area = l.navigator(right);
            const many = if (right) s.pages > 1 else s.lanes > 1;
            const title = if (right) std.fmt.bufPrint(&buf, "{d}/{d}", .{ s.page +| 1, @max(1, s.pages) }) catch "" else s.lane.text();
            if (many) {
                c.button(prev, "-", if (!right or canPage(s, false)) bright else edge, false);
                c.button(next, "+", if (!right or canPage(s, true)) bright else edge, false);
            }
            const label = if (many) area.across(prev.w, area.w - next.w) else area;
            c.text(label.span(0, 40), u * 3 / 4, dim, if (right) "PAGE" else "LANE");
            c.text(label.span(40, 100), u, gold, title);
        }
        for (0..16) |i| {
            const b = l.step(i);
            const n: u4 = @intCast(i);
            const enabled = valid(s, n);
            const on = enabled and s.on & (@as(u16, 1) << n) != 0;
            const cursor = enabled and s.current == n;
            c.border(b, if (cursor) bright else if (on) gold else edge, if (on) gold else if (enabled) raised else dark);
            const label = std.fmt.bufPrint(&buf, "{d:0>2}", .{s.page *| 16 +| i +| 1}) catch "";
            c.text(b, u + u / 3, if (on) back else if (enabled) bright else edge, label);
            if (cursor) c.fill(b.span(86, 100), teal);
        }
    }
    fn mixer(c: Canvas, i: usize, value: u8, meter: u8) void {
        const l = c.layout;
        const u = l.unit;
        const color: u32 = if (i == 0) teal else gold;
        const b = l.mixer[i];
        c.fill(b.inset(l.gap, l.gap), dark);
        const range = l.rail(i);
        const top = if (i == 0) Control.track_max else Control.master_max;
        const depth = @min(top, value);
        const knob = (range.w - 1) * depth / top;
        c.text(b.across(0, 8 * u).span(0, 65), u, color, if (i == 0) "TRACK" else "MASTER");
        var buf: [8]u8 = undefined;
        c.text(b.across(b.w - 5 * u, b.w), u, bright, std.fmt.bufPrint(&buf, "{d}", .{depth}) catch "");
        for (0..11) |tick| {
            const x = @as(u32, @intCast(tick)) * (range.w - 1) / 10;
            c.fill(range.across(x, x + 1).span(15, 32), if (i == 0 and tick == 8) bright else dim);
        }
        c.fill(range.span(34, 46), edge);
        c.fill(range.across(0, knob).span(34, 46), color);
        const thumb = range.x + knob;
        c.fill(b.across(thumb - b.x - u / 2, thumb - b.x + u / 2).span(17, 61), bright);
        c.text(b.across(0, 8 * u).span(52, 100), @max(5, u * 3 / 4), dim, if (i == 0) "IN" else "OUT");
        const bar = range.span(71, 82);
        const segments: u32 = @min(48, bar.w / 5);
        for (0..segments) |j| {
            const at: u32 = @intCast(j);
            const section = bar.column(at, segments);
            const lit: u32 = if (at * 100 >= segments * 94) red else if (at * 100 >= segments * 80) gold else teal;
            c.fill(section.across(0, section.w - 1), if (at * 100 < @as(u32, meter) * segments) lit else edge);
        }
    }
};

pub fn draw(width: u32, height: u32, pixels: []u32, v: *const Control.View) void {
    const p = Panel{};
    p.paint(width, height, pixels, v);
}
pub fn paint(p: *const Panel, width: u32, height: u32, pixels: []u32, v: *const Control.View) void {
    if (@as(u64, width) * height != pixels.len) return;
    @memset(pixels, back);
    const l = Layout.init(width, height) orelse return;
    const c = Canvas{ .pixels = pixels, .stride = width, .layout = l };
    const u = l.unit;
    var buf: [40]u8 = undefined;
    if (l.brand.w > 0) {
        if (v.drops > 0) {
            c.text(l.brand, u, red, std.fmt.bufPrint(&buf, "DROPS {d}", .{v.drops}) catch "");
        } else {
            for ([_]u32{ 35, 65, 90, 53, 28 }, 0..) |h, i| {
                const x = u / 2 + @as(u32, @intCast(i)) * (u / 2);
                c.fill(l.brand.across(x, x + @max(1, u / 3)).span((100 - h) / 2, (100 + h) / 2), teal);
            }
            c.text(l.brand.across(3 * u, l.brand.w), u, bright, "SYMBIOSIS");
        }
    }
    c.button(l.transport.column(0, 3), "▶ PLAY", teal, v.playing);
    c.button(l.transport.column(1, 3), "■ STOP", bright, false);
    c.button(l.transport.column(2, 3), "PANIC", red, false);
    c.tabs(p.page);
    if (p.page == .controls) return c.controls(p, v);
    if (p.page == .mixer) return c.strips(v);
    c.button(l.prev, "←", bright, false);
    c.button(l.next, "→", bright, false);
    if (p.page == .perform) c.button(l.mute, if (v.muted) "MUTED" else "MUTE", gold, v.muted);
    const title = l.title.inset(l.gap, l.gap);
    c.fill(title, raised);
    const name = if (v.len == 0) "Track" else v.name[0..@min(v.len, v.name.len)];
    if (title.w < 18 * u) {
        c.text(title.span(0, 40), @max(5, u * 3 / 4), teal, std.fmt.bufPrint(&buf, "TRACK {d:0>2}", .{v.number}) catch "");
        c.text(title.span(36, 100).inset(l.gap, 0), u + u / 5, bright, name);
    } else {
        c.text(title.across(0, 5 * u), u, teal, std.fmt.bufPrint(&buf, "{d:0>2}", .{v.number}) catch "");
        c.text(title.across(5 * u, title.w).inset(l.gap, 0), u + u / 3, bright, name);
    }
    if (p.page == .steps) return c.steps(&v.steps);
    c.mixer(0, v.level, v.input);
    c.mixer(1, v.main, v.peak);
    c.text(l.scenes.span(10, 45), u, dim, "SCENE");
    const current = if (v.selected) |n| std.fmt.bufPrint(&buf, "{d:0>2}", .{@as(u16, n) + 1}) catch "" else "–";
    c.text(l.scenes.span(43, 78), u + u / 3, teal, current);
    if (l.brand.w == 0 and v.drops != 0) c.text(l.scenes.span(78, 100), @max(5, u * 3 / 4), red, std.fmt.bufPrint(&buf, "DROP {d}", .{v.drops}) catch "");
    for (0..16) |i| {
        const pad = l.pad(@intCast(i)).inset(l.gap, l.gap);
        const ready = available(v, i);
        const chosen = ready and v.selected == @as(u8, @intCast(i));
        const ink: u32 = if (chosen) back else if (ready) bright else 0x69758b;
        c.border(pad, if (ready) teal else edge, if (chosen) teal else if (ready) 0x183a39 else dark);
        c.text(pad, u + u / 4, ink, std.fmt.bufPrint(&buf, "{d:0>2}", .{i + 1}) catch "");
    }
    for (white, 0..) |pitch, i| {
        const b = l.keys.column(@intCast(i), white.len).inset(@max(1, l.gap / 3), 0);
        const held = p.drag == .key and p.drag.key == pitch;
        c.fill(b, if (held) teal else 0xd4dae6);
        c.fill(b.span(0, 94), if (held) teal else bright);
        c.text(b.span(58, 98), u, back, ([_][]const u8{ "C4", "D", "E", "F", "G", "A", "B", "C5" })[i]);
    }
    for (black) |i| {
        const b = l.sharp(i);
        const held = p.drag == .key and p.drag.key == white[i] - 1;
        c.fill(b, back);
        c.fill(b.inset(@max(1, l.gap / 2), 0).span(0, 90), if (held) teal else raised);
    }
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const screens = [_][2]u32{ .{ 240, 240 }, .{ 320, 240 }, .{ 320, 480 }, .{ 480, 320 }, .{ 399, 250 }, .{ 400, 400 }, .{ 720, 1280 }, .{ 800, 480 }, .{ 1920, 1080 } };

test "touch panel rendering stays within every screen and a mismatched buffer is untouched" {
    const alloc = std.testing.allocator;
    var v = Control.View{ .number = 42, .main = 101, .level = 255, .peak = 255, .input = 123, .scenes = 0xa5a5, .selected = 15, .len = 110 };
    v.name = @splat('W');
    v.name[0] = 0xff;
    for (&v.slots, &v.strips, 0..) |*slot, *strip, i| {
        slot.* = .{ .kind = std.enums.values(@TypeOf(slot.kind))[i % 3], .active = i != 7, .name = .from(&v.name), .value = if (i & 1 == 0) 255 else 0, .display = .from("2.4 kHz") };
        strip.* = .{ .id = @intCast(i), .name = .from(&v.name), .level = slot.value, .muted = i == 2 };
    }
    v.steps = .{ .available = true, .count = 16, .lanes = 128, .lane = .from("Pad 1"), .pages = 4, .page = 1, .current = 15, .on = 0x5678 };
    v.mix_banks = 3;
    for (screens) |screen| {
        const w, const h = screen;
        const pixels = try alloc.alloc(u32, w * h + 2);
        defer alloc.free(pixels);
        for (std.enums.values(Page)) |page| {
            @memset(pixels, 0xaabbccdd);
            const p = Panel{ .page = page };
            p.paint(w, h, pixels[1..][0 .. w * h], &v);
            try equal(0xaabbccdd, pixels[0]);
            try equal(0xaabbccdd, pixels[pixels.len - 1]);
            for (pixels[1..][0 .. w * h]) |color| try expect(color <= 0xffffff);
            p.paint(w, h, pixels[1..][0 .. w * h], &.{});
        }
        v.playing = !v.playing;
        v.muted = !v.muted;
        v.drops = if (v.drops == 0) 101 else 0;
    }
    var tiny: [32]u32 = @splat(5);
    draw(1920, 1080, &tiny, &v);
    draw(std.math.maxInt(u32), 2, &tiny, &v);
    for (tiny) |pixel| try equal(5, pixel);
    draw(8, 4, &tiny, &v);
    for (tiny) |pixel| try equal(back, pixel);
}

fn tap(p: *Panel, q: *Control.Queue, v: *const Control.View, screen: [2]u32, b: Box) ?Control.Action {
    p.touch(q, v, 1, screen[0], screen[1], b.x + b.w / 2, b.y + b.h / 2, .down);
    p.touch(q, v, 2, screen[0], screen[1], 0, 0, .up);
    return if (q.pop()) |event| event.action else null;
}

test "touch page changes stay local and every page keeps the same transport" {
    var p = Panel{};
    var q = Control.Queue{};
    const view = Control.View{};
    for (screens) |screen| {
        const l = Layout.init(screen[0], screen[1]).?;
        for (std.enums.values(Page)) |page| {
            try equal(null, tap(&p, &q, &view, screen, l.tab(page)));
            try equal(page, p.page);
            for ([_]Control.Action{ .play, .stop, .panic }, 0..) |a, i| {
                try expect(std.meta.eql(a, tap(&p, &q, &view, screen, l.transport.column(@intCast(i), 3)).?));
            }
        }
    }
}

test "touch controls capture their original bank, use relative knob drags and ignore unassigned slots" {
    var p = Panel{ .page = .controls };
    var q = Control.Queue{};
    var v = Control.View{};
    v.slots[0] = .{ .active = true, .value = 44 };
    v.slots[2] = .{ .active = true, .kind = .button };
    v.slots[7] = .{ .active = true, .kind = .fader };
    for (screens) |screen| {
        const w, const h = screen;
        const l = Layout.init(w, h).?;
        for (0..4) |i| try equal(i, tap(&p, &q, &v, screen, l.bank(@intCast(i))).?.surface_bank);
        try equal(null, tap(&p, &q, &v, screen, l.control(1)));
        try equal(127, tap(&p, &q, &v, screen, l.control(2)).?.parameter.value);
        v.slots[2].value = 127;
        try equal(0, tap(&p, &q, &v, screen, l.control(2)).?.parameter.value);
        v.slots[2].value = 0;
        const knob = l.control(0);
        v.surface_bank = 0;
        p.touch(&q, &v, 1, w, h, knob.x + 2, knob.y + 2, .down);
        try equal(null, q.pop());
        v.surface_bank = 3;
        p.touch(&q, &v, 2, w, h, 0, 0, .move);
        const up = q.pop().?.action.parameter;
        try expect(up.bank == 0 and up.slot == 0 and up.value == 127);
        p.touch(&q, &v, 3, w, h, w, h, .move);
        try equal(0, q.pop().?.action.parameter.value);
        p.touch(&q, &v, 4, w, h, 0, 0, .cancel);
        p.touch(&q, &v, 5, w, h, 0, 0, .move);
        try equal(null, q.pop());
        const slider = l.control(7);
        p.touch(&q, &v, 6, w, h, slider.x, slider.y, .down);
        try equal(0, q.pop().?.action.parameter.value);
        v.surface_bank = 2;
        p.touch(&q, &v, 7, w, h, w, 0, .move);
        const far = q.pop().?.action.parameter;
        try expect(far.bank == 3 and far.slot == 7 and far.value == 127);
    }
}

test "touch mixer strip selection, mute and fader are independent across bank changes" {
    var p = Panel{ .page = .mixer };
    var q = Control.Queue{};
    var v = Control.View{ .mix_bank = 1, .mix_banks = 3 };
    for (screens) |screen| {
        const w, const h = screen;
        const l = Layout.init(w, h).?;
        try equal(-1, tap(&p, &q, &v, screen, l.mixArrow(false)).?.mix_bank);
        try equal(1, tap(&p, &q, &v, screen, l.mixArrow(true)).?.mix_bank);
        for (&v.strips, 0..) |*strip, i| {
            const b = l.strip(i);
            try equal(null, tap(&p, &q, &v, screen, b));
            const id: u32 = @intCast(100 + i);
            strip.id = id;
            try equal(id, tap(&p, &q, &v, screen, b.span(0, 24)).?.select);
            try equal(id, tap(&p, &q, &v, screen, b.span(79, 100)).?.mute);
            p.touch(&q, &v, 3, w, h, b.x + b.w / 2, b.y + b.h / 2, .down);
            try equal(id, q.pop().?.action.level.id);
            strip.id = 0;
            p.touch(&q, &v, 4, w, h, 0, h, .move);
            try equal(Control.Target{ .id = id, .value = 0 }, q.pop().?.action.level);
            p.touch(&q, &v, 5, w, h, 0, 0, .move);
            try equal(Control.Target{ .id = id, .value = Control.track_max }, q.pop().?.action.level);
        }
    }
}

test "touch steps respect the page, unavailable rows and valid onset mask" {
    var p = Panel{ .page = .steps };
    var q = Control.Queue{};
    var v = Control.View{};
    for (screens) |screen| {
        const l = Layout.init(screen[0], screen[1]).?;
        v.steps = .{};
        try equal(null, tap(&p, &q, &v, screen, l.mute));
        try equal(null, tap(&p, &q, &v, screen, l.step(0)));
        try expect(tap(&p, &q, &v, screen, l.next).? == .next);
        v.steps = .{ .available = true, .count = 16, .pages = 4, .page = 1, .lanes = 128 };
        try expect(tap(&p, &q, &v, screen, l.mute).? == .sequence);
        try equal(-1, tap(&p, &q, &v, screen, l.arrow(false, false)).?.lane);
        try equal(1, tap(&p, &q, &v, screen, l.arrow(false, true)).?.lane);
        try equal(-1, tap(&p, &q, &v, screen, l.arrow(true, false)).?.step_page);
        try equal(1, tap(&p, &q, &v, screen, l.arrow(true, true)).?.step_page);
        for (0..16) |i| try equal(i, tap(&p, &q, &v, screen, l.step(i)).?.step);
        v.steps.valid = 0x0005;
        try equal(null, tap(&p, &q, &v, screen, l.step(1)));
        try equal(2, tap(&p, &q, &v, screen, l.step(2)).?.step);
        v.steps.count = 2;
        try equal(null, tap(&p, &q, &v, screen, l.step(2)));
    }
}

test "touch panel buttons and scene pads agree with their displayed positions in both orientations" {
    var p = Panel{};
    var q = Control.Queue{};
    var v = Control.View{ .channel = 28, .master = 3, .scenes = 0xffff };
    for (screens) |screen| {
        const w, const h = screen;
        const l = Layout.init(w, h).?;
        for ([_]Box{ l.transport.column(0, 3), l.transport.column(1, 3), l.transport.column(2, 3), l.prev, l.next, l.mute }, [_]Control.Action{ .play, .stop, .panic, .previous, .next, .{ .mute = 28 } }) |area, action| {
            p.touch(&q, &v, 100, w, h, area.x + area.w / 2, area.y + area.h / 2, .down);
            p.touch(&q, &v, 101, w, h, w / 2, h - 2, .move);
            p.touch(&q, &v, 102, w, h, 0, 0, .up);
            const event = q.pop().?;
            try equal(.touch, event.link.source);
            try equal(100, event.ns);
            try expect(std.meta.eql(action, event.action));
            try equal(null, q.pop());
        }
        for (0..16) |i| {
            const area = l.pad(@intCast(i));
            p.touch(&q, &v, i, w, h, area.x + area.w / 2, area.y + area.h / 2, .down);
            try equal(i, q.pop().?.action.scene);
        }
        v.scenes = 0;
        const last = l.pad(15);
        p.touch(&q, &v, 101, w, h, last.x + last.w / 2, last.y + last.h / 2, .down);
        p.touch(&q, &v, 102, w, h, w, h, .down);
        try equal(null, q.pop());
        v.scenes = 0xffff;
    }
}

test "touch faders capture the channel and clamp drags beyond the active area" {
    var p = Panel{};
    var q = Control.Queue{};
    const l = Layout.init(800, 480).?;
    for ([_]u32{ 28, 3 }, 0..) |id, i| {
        var v = Control.View{ .channel = 28, .master = 3 };
        const b = l.rail(i);
        p.touch(&q, &v, 1, 800, 480, b.x + b.w / 2, b.y + b.h / 2, .down);
        try equal(Control.Target{ .id = id, .value = if (i == 0) 63 else 50 }, q.pop().?.action.level);
        v.channel = 29;
        p.touch(&q, &v, 2, 800, 480, 0, 0, .move);
        try equal(Control.Target{ .id = id, .value = 0 }, q.pop().?.action.level);
        p.touch(&q, &v, 3, 800, 480, 799, 479, .move);
        try equal(Control.Target{ .id = id, .value = if (i == 0) 125 else 100 }, q.pop().?.action.level);
        p.touch(&q, &v, 4, 800, 480, 799, 479, .cancel);
        p.touch(&q, &v, 5, 800, 480, 123, 99, .move);
        try equal(null, q.pop());
    }
}

test "touch keyboard respects black key overlap and releases on glissando, cancellation and stolen gestures" {
    var p = Panel{};
    var q = Control.Queue{};
    const v = Control.View{};
    const l = Layout.init(480, 320).?;
    const x = l.keys.x + l.keys.w / 8;
    const y = l.keys.y + 2;
    p.touch(&q, &v, 1, 480, 320, x, y, .down);
    const sharp = q.pop().?.action.key;
    try expect(sharp.pitch == 61 and sharp.velocity > 0);
    p.touch(&q, &v, 2, 480, 320, x, y + 1, .move);
    try equal(null, q.pop());
    p.touch(&q, &v, 3, 480, 320, x, l.keys.y + l.keys.h - 1, .move);
    const off = q.pop().?.action.key;
    try expect(off.pitch == 61 and off.velocity == 0);
    try equal(62, q.pop().?.action.key.pitch);
    p.touch(&q, &v, 4, 480, 320, x, y, .down);
    try equal(0, q.pop().?.action.key.velocity);
    try equal(61, q.pop().?.action.key.pitch);
    p.touch(&q, &v, 5, 480, 320, 0, 0, .cancel);
    p.touch(&q, &v, 6, 480, 320, 0, 0, .up);
    try equal(0, q.pop().?.action.key.velocity);
    try equal(null, q.pop());
    p.touch(&q, &v, 7, 480, 320, x, y, .down);
    p.touch(&q, &v, 8, 480, 320, 0, 0, .move);
    try equal(61, q.pop().?.action.key.pitch);
    try equal(0, q.pop().?.action.key.velocity);
    try equal(null, q.pop());
}

pub const Gamepad = @import("gamepad.zig");
test {
    _ = Gamepad;
}

/// A high-contrast cursor and a persistent legend for small, button-only
/// handhelds. The original touch target geometry stays exact above the footer.
pub fn paintHandheld(p: *const Panel, pad: *const Gamepad, w: u32, h: u32, pixels: []u32, v: *const Control.View) void {
    if (h < 240 + Gamepad.footer or @as(u64, w) * h != pixels.len) return;
    const body = h - Gamepad.footer;
    const l = Layout.init(w, body) orelse return;
    p.paint(w, body, pixels[0 .. w * body], v);
    const c = Canvas{ .layout = l, .pixels = pixels, .stride = w };
    const i = pad.index(p.page);
    const b = switch (p.page) {
        .perform => l.pad(i),
        .controls => l.control(i),
        .mixer => l.strip(i),
        .steps => l.step(i),
    };
    const color: u32 = if (pad.shift) gold else bright;
    for (0..3) |n| {
        const k: u32 = @intCast(n);
        const r = b.inset(k, k);
        c.fill(.{ .x = r.x, .y = r.y, .w = r.w, .h = 1 }, color);
        c.fill(.{ .x = r.x, .y = r.y + r.h - 1, .w = r.w, .h = 1 }, color);
        c.fill(.{ .x = r.x, .y = r.y, .w = 1, .h = r.h }, color);
        c.fill(.{ .x = r.x + r.w - 1, .y = r.y, .w = 1, .h = r.h }, color);
    }
    const status = Box{ .x = 0, .y = body, .w = w, .h = Gamepad.footer };
    c.fill(status, raised);
    c.text(status.span(0, 50), 10, color, pad.help(p.page));
    c.text(status.span(50, 100), 9, teal, if (pad.shift) "Left/Right track level   Release Select to return" else "Left/Right focus    Start play    Hold Select for more");
}

test "handheld paints compact and wide panels at every focus without touching the next row" {
    for ([_][2]u32{ .{ 640, 480 }, .{ 800, 450 } }) |size| {
        const n = size[0] * size[1];
        const pixels = try std.testing.allocator.alloc(u32, n + 1);
        defer std.testing.allocator.free(pixels);
        pixels[n] = 0xabcdef;
        for (std.enums.values(Page)) |page| {
            var pad = Gamepad{};
            pad.cursor[@backingInt(page)] = if (page == .controls or page == .mixer) 7 else 15;
            const panel = Panel{ .page = page };
            panel.paintHandheld(&pad, size[0], size[1], pixels[0..n], &.{});
            try equal(0xabcdef, pixels[n]);
            try expect(std.mem.findScalar(u32, pixels[n - size[0] * Gamepad.footer .. n], raised) != null);
        }
    }
}
