//! A single-pointer performance surface. The panel borrows only a snapshot
//! and an RGB pixel buffer. Rendering and hit testing share the same layout.
const std = @import("std");
const font = @import("../app/font.zig");
const Control = @import("control.zig");
const Panel = @This();
pub const Phase = enum { down, move, up, cancel };

link: Control.Link = .{ .source = .touch, .generation = 0 },
drag: union(enum) {
    none,
    level: struct { id: u32, rail: Box, top: u8 },
    key: u7,
} = .none,

const Box = struct {
    x: u32,
    y: u32,
    w: u32,
    h: u32,

    fn has(b: Box, x: u32, y: u32) bool {
        return x >= b.x and y >= b.y and x < b.x + b.w and y < b.y + b.h;
    }
    fn inset(b: Box, dx: u32, dy: u32) Box {
        const a = @min(b.w / 2, dx);
        const c = @min(b.h / 2, dy);
        return .{ .x = b.x + a, .y = b.y + c, .w = b.w - 2 * a, .h = b.h - 2 * c };
    }
    fn across(b: Box, start: u32, end: u32) Box {
        return .{ .x = b.x + start, .y = b.y, .w = end - start, .h = b.h };
    }
    fn column(b: Box, i: u32, count: u32) Box {
        return b.across(i * b.w / count, (i + 1) * b.w / count);
    }
    fn span(b: Box, start: u32, end: u32) Box {
        return .{ .x = b.x, .y = b.y + start * b.h / 100, .w = b.w, .h = end * b.h / 100 - start * b.h / 100 };
    }
    fn value(b: Box, x: u32, top: u8) u8 {
        const distance = @min(b.w - 1, x -| b.x);
        return @intCast((distance * top + (b.w - 1) / 2) / (b.w - 1));
    }
};

const white = [_]u7{ 60, 62, 64, 65, 67, 69, 71, 72 };
const black = [_]u32{ 1, 2, 4, 5, 6 };
const Layout = struct {
    gap: u32,
    unit: u32,
    brand: Box,
    transport: Box,
    prev: Box,
    title: Box,
    next: Box,
    mute: Box,
    mixer: [2]Box,
    scenes: Box,
    pads: Box,
    columns: u32,
    keys: Box,

    fn init(w: u32, h: u32) ?Layout {
        if (w < 240 or h < 240 or w > 16384 or h > 16384) return null;
        const portrait = w < h or w < 400;
        const u = @max(6, @min(w / @as(u32, if (portrait) 40 else 58), h / 36));
        const gap = @max(2, u / 3);
        const area = (Box{ .x = 0, .y = 0, .w = w, .h = h }).inset(gap, gap);
        const bar = area.span(0, if (portrait) 10 else 13);
        const track = area.span(if (portrait) 10 else 13, if (portrait) 22 else 27);
        const brand_w = if (bar.w >= 49 * u) 14 * u else 0;
        const arrow = @min(track.w / 7, @max(5 * u, track.h));
        const mute_w = @min(track.w / 4, 9 * u);
        const keyboard_at: u32 = if (portrait) 80 else 76;
        const scenes = area.span(if (portrait) 44 else 51, keyboard_at);
        return .{
            .gap = gap,
            .unit = u,
            .brand = bar.across(0, brand_w),
            .transport = bar.across(brand_w, bar.w),
            .prev = track.across(0, arrow),
            .title = track.across(arrow, track.w - mute_w - arrow),
            .next = track.across(track.w - mute_w - arrow, track.w - mute_w),
            .mute = track.across(track.w - mute_w, track.w),
            .mixer = if (portrait) .{ area.span(22, 33), area.span(33, 44) } else .{ area.span(27, 39), area.span(39, 51) },
            .scenes = scenes.across(0, 8 * u),
            .pads = scenes.across(8 * u, scenes.w),
            .columns = if (portrait) 4 else 8,
            .keys = area.span(keyboard_at, 100).inset(gap, gap),
        };
    }
    fn pad(l: Layout, index: u32) Box {
        const row = index / l.columns;
        const step = 100 / (16 / l.columns);
        return l.pads.span(row * step, (row + 1) * step).column(index % l.columns, l.columns);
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

/// The fader's channel and bounds belong to the original press. Changing
/// the selected track with an encoder during a drag cannot retarget it.
pub fn touch(p: *Panel, q: *Control.Queue, v: *const Control.View, ns: u64, width: u32, height: u32, x: u32, y: u32, phase: Phase) void {
    if (phase != .move) p.release(q, ns);
    if (phase == .up or phase == .cancel) return;
    const l = Layout.init(width, height) orelse return p.release(q, ns);
    if (phase == .move) {
        switch (p.drag) {
            .none => {},
            .level => |f| q.push(p.link, ns, .{ .level = .{ .id = f.id, .value = f.rail.value(x, f.top) } }),
            .key => p.play(q, ns, l.keyAt(x, y) orelse return p.release(q, ns)),
        }
        return;
    }
    p.link = q.link(.touch);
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
    for ([_]Control.Action{ .play, .stop, .panic }, 0..) |action, i| {
        if (l.transport.column(@intCast(i), 3).inset(l.gap, l.gap).has(x, y)) return q.push(p.link, ns, action);
    }
    if (l.prev.inset(l.gap, l.gap).has(x, y)) q.push(p.link, ns, .previous);
    if (l.next.inset(l.gap, l.gap).has(x, y)) q.push(p.link, ns, .next);
    if (v.channel != 0 and l.mute.inset(l.gap, l.gap).has(x, y)) q.push(p.link, ns, .{ .mute = v.channel });
}

fn available(v: *const Control.View, i: usize) bool {
    return v.scenes & (@as(u16, 1) << @intCast(i)) != 0;
}

const back = 0x0f1117;
const dark = 0x141722;
const raised = 0x222634;
const edge = 0x363f53;
const dim = 0x9da9c0;
const bright = 0xe9ecf5;
const teal = 0x45dcc0;
const gold = 0xffd23f;
const red = 0xff6278;

const Canvas = struct {
    pixels: []u32,
    stride: u32,
    layout: Layout,

    fn fill(c: Canvas, b: Box, color: u32) void {
        for (b.y..b.y + b.h) |y| @memset(c.pixels[y * c.stride + b.x ..][0..b.w], color);
    }
    fn border(c: Canvas, b: Box, line: u32, inside: u32) void {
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
    fn text(c: Canvas, b: Box, unit: u32, color: u32, str: []const u8) void {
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
    fn button(c: Canvas, b: Box, label: []const u8, accent: u32, active: bool) void {
        const l = c.layout;
        const face = b.inset(l.gap, l.gap);
        c.border(face, if (active or accent != bright) accent else edge, if (active) accent else raised);
        c.text(face, l.unit + l.unit / 4, if (active) back else accent, label);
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
    c.button(l.prev, "←", bright, false);
    c.button(l.next, "→", bright, false);
    c.button(l.mute, if (v.muted) "MUTED" else "MUTE", gold, v.muted);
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
    for (screens) |screen| {
        const w, const h = screen;
        const pixels = try alloc.alloc(u32, w * h + 2);
        defer alloc.free(pixels);
        @memset(pixels, 0xaabbccdd);
        draw(w, h, pixels[1..][0 .. w * h], &v);
        try equal(0xaabbccdd, pixels[0]);
        try equal(0xaabbccdd, pixels[pixels.len - 1]);
        for (pixels[1..][0 .. w * h]) |color| try expect(color <= 0xffffff);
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
