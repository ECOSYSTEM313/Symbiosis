//! Top-down RGB pixel surface shared by the editor and its preview. Layout uses
//! points. The surface holds two pixels per point, which is one to one on a Retina display.
const std = @import("std");
const font = @import("font.zig");
const signs = @import("signs.zig");
const Shapes = @import("shapes.zig");
pub const Ink = @import("ink.zig");
const alloc = std.heap.page_allocator;
pub const Face = font.Face;
const Screen = @This();
pub const scale = 2;
/// In points. The layout needs at least this much, and a display is not wider.
pub const least = .{ .w = 1000, .h = 640 };
pub const touch_least = .{ .w = 640, .h = 400 };
pub const most = .{ .w = 3840, .h = 2160 };
w: i32 = 1360,
h: i32 = 820,
/// Allocated on first use.
pixels: []u32 = &.{},
columns: usize = 0,
rows: usize = 0,
dials: [2]Dial(88) = undefined,
/// Active only while drawing a zoomed canvas. The window, toolbar and
/// inspector stay in screen coordinates.
zoom: Zoom = .{},
large_dials: ?*[2]Dial(176) = null,
dial_zoom: i32 = 0,
dialed: bool = false,
/// If there is one, everything is only written down there, and nobody paints here.
list: ?*Shapes = null,
/// Nothing is drawn outside this part, in device pixels.
window: Clip = .{ .x0 = 0, .x1 = 0, .y0 = 0, .y1 = 0 },
/// What another skin makes of the colors. Without one they stay what they are.
ink: ?*Ink = null,
/// The light around every frame. The skin says how it is.
edging: Rim = .{},

/// How an outline shines: how much of 256, how many points far, and whether only at
/// its corners.
pub const Rim = struct { light: u32 = 0, deep: u8 = 2, corners: bool = false };

// Knob arcs reuse one coverage and angle per pixel.
const sweep = 135;
pub const Zoom = struct {
    percent: i32 = 100,
    x: i32 = 0,
    y: i32 = 0,

    fn ratio(n: i32, by: i32, over_: i32) i32 {
        return @intCast(@divFloor(@as(i64, n) * by + @divTrunc(over_, 2), over_));
    }
    pub fn apply(z: Zoom, n: i32) i32 {
        return ratio(n, z.percent, 100);
    }
    pub fn undo(z: Zoom, n: i32) i32 {
        return ratio(n, 100, z.percent);
    }
    pub fn point(z: Zoom, x: i32, y: i32) [2]i32 {
        if (z.percent == 100) return .{ x, y };
        return .{ z.x + z.undo(x - z.x), z.y + z.undo(y - z.y) };
    }
    fn pixel(z: Zoom, n: i32, origin: i32) i32 {
        return origin * scale + z.apply(n - origin * scale);
    }
    fn length(z: Zoom, n: f32) f32 {
        return n * @as(f32, @floatFromInt(z.percent)) * 0.01;
    }
    fn coord(z: Zoom, n: f32, origin: i32) f32 {
        const base: f32 = @floatFromInt(origin * scale);
        return base + z.length(n - base);
    }
};
fn Dial(comptime max: usize) type {
    return struct {
        size: usize,
        cover: [max * max]u8,
        angle: [max * max]i16,
        fn init(d: *@This(), size: usize) void {
            d.size = size;
            const mid = @as(f32, @floatFromInt(size)) / 2;
            const ring = mid * 0.75;
            const half = mid / 12;
            for (0..size) |y| for (0..size) |x| {
                const dx = @as(f32, @floatFromInt(x)) + 0.5 - mid;
                const dy = @as(f32, @floatFromInt(y)) + 0.5 - mid;
                const deg = std.math.atan2(dx, -dy) * 180 / std.math.pi;
                const c = std.math.clamp(half + 0.5 - @abs(@sqrt(dx * dx + dy * dy) - ring), 0, 1);
                d.cover[y * size + x] = if (@abs(deg) > sweep) 0 else @intFromFloat(c * 255);
                d.angle[y * size + x] = @intFromFloat(deg * 10);
            };
        }
    };
}

/// The next `ensure` makes room for this many points.
pub fn resize(s: *Screen, w: i32, h: i32) void {
    s.w = std.math.clamp(w, least.w, most.w);
    s.h = std.math.clamp(h, least.h, most.h);
}
/// The touch windows show fewer controls on a small display, keeping
/// each pad and fader large enough to use at the native point size.
pub fn resizeTouch(s: *Screen, w: i32, h: i32) void {
    s.w = std.math.clamp(w, touch_least.w, most.w);
    s.h = std.math.clamp(h, touch_least.h, most.h);
}
pub fn ensure(s: *Screen) bool {
    const columns: usize = @intCast(s.w * scale);
    const rows: usize = @intCast(s.h * scale);
    if (!s.dialed) {
        s.dials[0].init(88);
        s.dials[1].init(60);
        s.dialed = true;
    }
    if (s.list) |l| {
        l.begin();
        alloc.free(s.pixels);
        s.pixels = &.{};
        s.columns = columns;
        s.rows = rows;
        s.whole();
        return true;
    }
    if (s.pixels.len == 0 or s.columns != columns or s.rows != rows) {
        const pixels = alloc.alloc(u32, columns * rows) catch {
            // Continue drawing at the previous resolution during memory pressure.
            if (s.pixels.len == 0) return false;
            s.w = @intCast(s.columns / scale);
            s.h = @intCast(s.rows / scale);
            s.whole();
            return true;
        };
        alloc.free(s.pixels);
        s.pixels = pixels;
        s.columns = columns;
        s.rows = rows;
    }
    s.whole();
    return true;
}
/// From now on it only writes down what there is to paint, or paints again by itself.
pub fn write(s: *Screen, on: bool) void {
    if (on == (s.list != null)) return;
    if (s.list) |l| {
        l.deinit();
        alloc.destroy(l);
        s.list = null;
        return;
    }
    const l = alloc.create(Shapes) catch return;
    l.* = .{ .alloc = alloc };
    s.list = l;
}
pub fn deinit(s: *Screen) void {
    if (s.large_dials) |d| alloc.destroy(d);
    s.large_dials = null;
    if (s.list) |l| {
        l.deinit();
        alloc.destroy(l);
        s.list = null;
    }
    alloc.free(s.pixels);
    s.pixels = &.{};
    s.columns = 0;
    s.rows = 0;
}
fn over(under: u32, color: u32, a: u32) u32 {
    const b = 256 - a;
    const rb = ((color & 0xff00ff) * a + (under & 0xff00ff) * b) >> 8 & 0xff00ff;
    const g = ((color & 0xff00) * a + (under & 0xff00) * b) >> 8 & 0xff00;
    return rb | g;
}
pub fn mix(a: u32, b: u32, v: u32, max: u32) u32 {
    return over(a, b, v * 256 / max);
}
const Clip = struct {
    x0: usize,
    x1: usize,
    y0: usize,
    y1: usize,
    fn area(c: Clip) [4]u16 {
        return .{ @intCast(c.x0), @intCast(c.y0), @intCast(c.x1), @intCast(c.y1) };
    }
};
fn clip(s: *const Screen, x: i32, y: i32, w: i32, h: i32) ?Clip {
    const x0 = @max(x, @as(i32, @intCast(s.window.x0)));
    const y0 = @max(y, @as(i32, @intCast(s.window.y0)));
    const x1 = @min(@as(i32, @intCast(s.window.x1)), x + w);
    const y1 = @min(@as(i32, @intCast(s.window.y1)), y + h);
    if (x0 >= x1 or y0 >= y1) return null;
    return .{ .x0 = @intCast(x0), .x1 = @intCast(x1), .y0 = @intCast(y0), .y1 = @intCast(y1) };
}
/// Keeps drawing inside a rectangle until `whole`.
pub fn within(s: *Screen, x: i32, y: i32, w: i32, h: i32) void {
    s.whole();
    s.window = s.clip(x * scale, y * scale, w * scale, h * scale) orelse .{ .x0 = 0, .x1 = 0, .y0 = 0, .y1 = 0 };
}
pub fn whole(s: *Screen) void {
    s.window = .{ .x0 = 0, .x1 = s.columns, .y0 = 0, .y1 = s.rows };
}
/// From now on colors are what they are, for what is made of metal or wood. The caller
/// puts back what it gets.
pub fn bare(s: *Screen) ?*Ink {
    defer s.ink = null;
    return s.ink;
}
pub fn dyed(s: *const Screen, color: u32) u32 {
    return if (s.ink) |ink| ink.of(color) else color;
}
// Map both edges so that adjacent fills always share a boundary.
fn projected(s: *const Screen, x: i32, y: i32, w: i32, h: i32) ?Clip {
    const z = s.zoom;
    if (z.percent == 100) return s.clip(x, y, w, h);
    const left = z.pixel(x, z.x);
    const top = z.pixel(y, z.y);
    return s.clip(left, top, z.pixel(x + w, z.x) - left, z.pixel(y + h, z.y) - top);
}
/// Narrow the existing clip to a panel in points, preserving the rack zoom.
pub fn intersect(s: *Screen, x: i32, y: i32, w: i32, h: i32) bool {
    s.window = s.projected(x * scale, y * scale, w * scale, h * scale) orelse return false;
    return true;
}
/// Device pixels, for thin marks and waveform columns.
pub fn fine(s: *Screen, x: i32, y: i32, w: i32, h: i32, named: u32) void {
    const c = s.projected(x, y, w, h) orelse return;
    const color = s.dyed(named);
    if (s.list) |l| return l.add(.{ .area = c.area(), .kind = .fill, .color = color });
    for (c.y0..c.y1) |row| @memset(s.pixels[row * s.columns + c.x0 .. row * s.columns + c.x1], color);
}
pub fn rect(s: *Screen, x: i32, y: i32, w: i32, h: i32, color: u32) void {
    s.fine(x * scale, y * scale, w * scale, h * scale, color);
}
/// Alpha runs from 0 to 256.
pub fn tint(s: *Screen, x: i32, y: i32, w: i32, h: i32, named: u32, alpha: u32) void {
    const c = s.projected(x * scale, y * scale, w * scale, h * scale) orelse return;
    const color = s.dyed(named);
    if (s.list) |l| return l.add(.{ .area = c.area(), .kind = .tint, .color = color, .other = alpha });
    for (c.y0..c.y1) |row| for (s.pixels[row * s.columns + c.x0 .. row * s.columns + c.x1]) |*px| {
        px.* = over(px.*, color, alpha);
    };
}
/// A light around the outside of a rectangle, weaker the further out.
pub fn rim(s: *Screen, x: i32, y: i32, w: i32, h: i32, color: u32) void {
    const e = s.edging;
    if (e.light == 0) return;
    var d: i32 = 1;
    while (d <= e.deep) : (d += 1) {
        const light = e.light / @as(u32, @intCast(2 * d - 1));
        if (e.corners) {
            const long = @min(6, @min(w, h));
            for ([_]i32{ x - d, x + w + d - long }) |at| {
                s.tint(at, y - d, long, 1, color, light);
                s.tint(at, y + h + d - 1, long, 1, color, light);
            }
            for ([_]i32{ y - d + 1, y + h + d - 1 - long }) |at| {
                s.tint(x - d, at, 1, long, color, light);
                s.tint(x + w + d - 1, at, 1, long, color, light);
            }
        } else {
            s.tint(x - d, y - d, w + 2 * d, 1, color, light);
            s.tint(x - d, y + h + d - 1, w + 2 * d, 1, color, light);
            s.tint(x - d, y - d + 1, 1, h + 2 * d - 2, color, light);
            s.tint(x + w + d - 1, y - d + 1, 1, h + 2 * d - 2, color, light);
        }
    }
}
pub fn frame(s: *Screen, x: i32, y: i32, w: i32, h: i32, color: u32) void {
    s.rim(x, y, w, h, color);
    s.rect(x, y, w, 1, color);
    s.rect(x, y + h - 1, w, 1, color);
    s.rect(x, y + 1, 1, h - 2, color);
    s.rect(x + w - 1, y + 1, 1, h - 2, color);
}
/// Masks with the same key are the same.
/// Cache an instrument's square alpha mask with the same scaling as labels.
/// Each detail ID names immutable pixels and a single size.
pub fn detail(s: *Screen, x: i32, y: i32, side: usize, mask: []const u8, color: u32, id: u16) void {
    std.debug.assert(side * side == mask.len);
    s.stamp(x * scale, y * scale, .{ .w = side, .h = side }, mask, color, 6 << 32 | @as(u64, id));
}
fn stamp(s: *Screen, x: i32, y: i32, size: font.Cell, mask: []const u8, named: u32, key: u64) void {
    const z = s.zoom;
    if (z.percent == 100) return s.paintMask(x, y, size, mask, named, key);
    const left = z.pixel(x, z.x);
    const top = z.pixel(y, z.y);
    const w = @max(1, z.apply(@intCast(size.w)));
    const h = @max(1, z.apply(@intCast(size.h)));
    const c = s.clip(left, top, w, h) orelse return;
    const id = key | (@as(u64, @intCast(z.percent)) << 40);
    // A GPU frame normally reuses the glyph made at this zoom last time.
    if (s.list) |l| if (l.places.get(id)) |at| {
        l.add(.{ .area = c.area(), .kind = .mask, .color = s.dyed(named), .mask = at, .from = .{ left, top }, .wide = @intCast(w) });
        return;
    };
    const width: usize = @intCast(w);
    const height: usize = @intCast(h);
    var bits: [128 * 160]u8 = undefined;
    if (width * height > bits.len) return;
    for (0..height) |row| {
        const v = sampleAt(row, height, size.h);
        for (0..width) |col| {
            const u = sampleAt(col, width, size.w);
            const a = u.blend(mask[v.a * size.w + u.a], mask[v.a * size.w + u.b]);
            const b = u.blend(mask[v.b * size.w + u.a], mask[v.b * size.w + u.b]);
            bits[row * width + col] = v.blend(a, b);
        }
    }
    s.paintMask(left, top, .{ .w = width, .h = height }, bits[0 .. width * height], named, id);
}
const Sample = struct {
    a: usize,
    b: usize,
    part: u32,
    fn blend(t: Sample, a: u8, b: u8) u8 {
        return @intCast((a * (256 - t.part) + b * t.part + 128) >> 8);
    }
};
fn sampleAt(i: usize, dest: usize, source: usize) Sample {
    const q = ((2 * i + 1) * source * 128 / dest) -| 128;
    return .{ .a = q >> 8, .b = @min((q >> 8) + 1, source - 1), .part = @intCast(q & 255) };
}
fn paintMask(s: *Screen, x: i32, y: i32, size: font.Cell, mask: []const u8, named: u32, key: u64) void {
    const c = s.clip(x, y, @intCast(size.w), @intCast(size.h)) orelse return;
    const color = s.dyed(named);
    if (s.list) |l| return l.add(.{ .area = c.area(), .kind = .mask, .color = color, .mask = l.maskOf(key, mask), .from = .{ x, y }, .wide = @intCast(size.w) });
    for (c.y0..c.y1) |row| for (c.x0..c.x1) |col| {
        const my: usize = @intCast(@as(i32, @intCast(row)) - y);
        const mx: usize = @intCast(@as(i32, @intCast(col)) - x);
        const a: u32 = mask[my * size.w + mx];
        if (a == 0) continue;
        const px = &s.pixels[row * s.columns + col];
        px.* = over(px.*, color, a + (a >> 7));
    };
}
/// A sign of the score with its origin at a point, in device pixels, and in one of its
/// three sizes.
pub fn sign(s: *Screen, x: i32, y: i32, size: usize, what: signs.Sign, color: u32) void {
    const m = signs.mask(size, what);
    s.stamp(x + m.left, y + m.top, .{ .w = @intCast(m.w), .h = @intCast(m.h) }, m.bits, color, 2 << 32 | size << 16 | @backingInt(what));
}
/// Width in points. Spacing is extra device pixels after each letter.
pub fn measure(face: Face, str: []const u8, spacing: i32) i32 {
    const n: i32 = @intCast(font.length(str));
    return @divTrunc(n * (@as(i32, @intCast(font.cell(face).w)) + spacing) - spacing + 1, scale);
}
/// The point is the top left of the first cell.
pub fn spaced(s: *Screen, face: Face, x: i32, y: i32, color: u32, str: []const u8, spacing: i32) void {
    const size = font.cell(face);
    var left = x * scale;
    var t = font.Text{ .str = str };
    while (t.next()) |ch| {
        s.stamp(left, y * scale, size, font.glyph(face, ch), color, @as(u64, @backingInt(face)) << 24 | ch);
        left += @as(i32, @intCast(size.w)) + spacing;
    }
}
pub fn text(s: *Screen, face: Face, x: i32, y: i32, color: u32, str: []const u8) void {
    s.spaced(face, x, y, color, str, 0);
}
/// Centered on the point in both directions.
pub fn center(s: *Screen, face: Face, x: i32, y: i32, color: u32, str: []const u8, spacing: i32) void {
    s.spaced(face, x - @divTrunc(measure(face, str, spacing), 2), y - @as(i32, @intCast(font.cell(face).h / 4)), color, str, spacing);
}
pub fn litText(s: *Screen, face: Face, x: i32, y: i32, color: u32, str: []const u8) void {
    if (face != .stage) {
        const size = font.cell(face);
        const reach = font.reach;
        const expanded = font.Cell{ .w = size.w + 2 * reach, .h = size.h + 2 * reach };
        var left = x * scale - reach;
        var t = font.Text{ .str = str };
        while (t.next()) |ch| {
            if (ch != ' ') s.stamp(left, y * scale - reach, expanded, font.halo(face, ch), color, 6 << 32 | @as(u64, @backingInt(face)) << 24 | ch);
            left += @intCast(size.w);
        }
    }
    s.text(face, x, y, color, str);
}
pub fn litCenter(s: *Screen, face: Face, x: i32, y: i32, color: u32, str: []const u8) void {
    s.litText(face, x - @divTrunc(measure(face, str, 0), 2), y - @as(i32, @intCast(font.cell(face).h / 4)), color, str);
}

/// Fine, stationary surface texture for molded pads. Reuse a single alpha
/// tile across all caps, even while the bank moves under the player's hand.
pub fn stipple(s: *Screen, x: i32, y: i32, w: i32, h: i32, color: u32) void {
    const side = 128;
    const texture = comptime blk: {
        @setEvalBranchQuota(side * side + 50);
        var tile: [side * side]u8 = undefined;
        var seed: u32 = 1129;
        for (&tile) |*v| {
            seed = 1664525 *% seed +% 1013904223;
            v.* = @intCast(seed >> 28);
        }
        break :blk tile;
    };
    const old = s.window;
    s.window = s.clip(x * scale, y * scale, w * scale, h * scale) orelse return;
    defer s.window = old;
    var top = y * scale;
    while (top < (y + h) * scale) : (top += side) {
        var left = x * scale;
        while (left < (x + w) * scale) : (left += side)
            s.paintMask(left, top, .{ .w = side, .h = side }, &texture, color, 7 << 32);
    }
}
pub fn logo(s: *Screen, x: i32, y: i32) void {
    for ([_]i32{ 3, -3, 0 }, [_]u32{ 0x7d1f3a, 0x2c5c55, 0xffffff }) |shift, color| for (0..5) |i| {
        s.stamp(x * scale + shift + @as(i32, @intCast(i * font.logo.w)), y * scale, font.logo, font.letter(i), color, 3 << 32 | i);
    };
}
/// From dark over green to nearly white, for how much there is of something.
const warmth = [5]u32{ 0x060d0b, 0x07402c, 0x0d9660, 0x5df5a4, 0xf6ffec };
pub fn warm(v: u32) u32 {
    return over(warmth[v / 64], warmth[v / 64 + 1], v % 64 * 4);
}
/// A row of numbers as colors, stretched to a width in device pixels. Rows with the same
/// key are the same.
pub fn heat(s: *Screen, x_: i32, y_: i32, w_: i32, h_: i32, row: []const u8, key: u64) void {
    const z = s.zoom;
    const x = if (z.percent == 100) x_ else z.pixel(x_, z.x);
    const y = if (z.percent == 100) y_ else z.pixel(y_, z.y);
    const w = if (z.percent == 100) w_ else z.apply(w_);
    const h = if (z.percent == 100) h_ else z.apply(h_);
    const c = s.clip(x, y, w, h) orelse return;
    const wide: u32 = @intCast(w);
    if (s.list) |l| return l.add(.{ .area = c.area(), .kind = .heat, .color = 0, .other = wide, .mask = l.maskOf(5 << 32 | key << 35, row), .from = .{ x, y }, .wide = @intCast(row.len) });
    for (c.x0..c.x1) |col| {
        const q = @as(u32, @intCast(@as(i32, @intCast(col)) - x)) * @as(u32, @intCast(row.len - 1)) * 256 / @max(1, wide - 1);
        const i = q >> 8;
        const next = @min(i + 1, row.len - 1);
        const color = warm((row[i] * (256 - (q & 255)) + row[next] * (q & 255)) >> 8);
        for (c.y0..c.y1) |down| s.pixels[down * s.columns + col] = color;
    }
}
/// Round shapes take device coordinates so they can move by less than a point.
pub fn disc(s: *Screen, x_: f32, y_: f32, r_: f32, named: u32, alpha: f32) void {
    const z = s.zoom;
    const x = if (z.percent == 100) x_ else z.coord(x_, z.x);
    const y = if (z.percent == 100) y_ else z.coord(y_, z.y);
    const r = if (z.percent == 100) r_ else z.length(r_);
    const c = s.around(x, y, r + 1) orelse return;
    const color = s.dyed(named);
    if (s.list) |l| return l.add(.{ .area = c.area(), .kind = .disc, .color = color, .alpha = alpha, .v = .{ x, y, r, 0, 0 } });
    for (c.y0..c.y1) |row| for (c.x0..c.x1) |col| {
        const a = std.math.clamp(r + 0.5 - distance(col, row, x, y), 0, 1) * alpha;
        const px = &s.pixels[row * s.columns + col];
        if (a > 0) px.* = over(px.*, color, @intFromFloat(a * 256));
    };
}
/// Adds light that fades out at the radius.
pub fn glow(s: *Screen, x_: f32, y_: f32, r_: f32, named: u32, alpha: f32) void {
    const z = s.zoom;
    const x = if (z.percent == 100) x_ else z.coord(x_, z.x);
    const y = if (z.percent == 100) y_ else z.coord(y_, z.y);
    const r = if (z.percent == 100) r_ else z.length(r_);
    const c = s.around(x, y, r) orelse return;
    const color = s.dyed(named);
    if (s.list) |l| return l.add(.{ .area = c.area(), .kind = .glow, .color = color, .alpha = alpha, .v = .{ x, y, r, 0, 0 } });
    for (c.y0..c.y1) |row| for (c.x0..c.x1) |col| {
        const dx = @as(f32, @floatFromInt(col)) + 0.5 - x;
        const dy = @as(f32, @floatFromInt(row)) + 0.5 - y;
        const k = 1 - (dx * dx + dy * dy) / (r * r);
        if (k <= 0) continue;
        const a: u32 = @intFromFloat(k * k * k * alpha * 256);
        const px = &s.pixels[row * s.columns + col];
        var sum: u32 = 0;
        inline for (.{ 0, 8, 16 }) |n| sum |= @as(u32, @min(255, (px.* >> n & 255) + ((color >> n & 255) * a >> 8))) << n;
        px.* = sum;
    };
}
fn distance(col: usize, row: usize, x: f32, y: f32) f32 {
    const dx = @as(f32, @floatFromInt(col)) + 0.5 - x;
    const dy = @as(f32, @floatFromInt(row)) + 0.5 - y;
    return @sqrt(dx * dx + dy * dy);
}
fn around(s: *const Screen, x: f32, y: f32, r: f32) ?Clip {
    const left: i32 = @intFromFloat(@floor(x - r));
    const top: i32 = @intFromFloat(@floor(y - r));
    const size: i32 = @intFromFloat(@ceil(2 * r) + 1);
    return s.clip(left, top, size, size);
}
pub fn line(s: *Screen, x0: f32, y0: f32, x1: f32, y1: f32, thick: f32, color: u32) void {
    s.stroke(x0, y0, x1, y1, thick, color, 1, true);
}
/// Without round ends, the parts of a translucent curve do not overlap.
pub fn stroke(s: *Screen, x0_: f32, y0_: f32, x1_: f32, y1_: f32, thick_: f32, named: u32, alpha: f32, round: bool) void {
    const z = s.zoom;
    const x0 = if (z.percent == 100) x0_ else z.coord(x0_, z.x);
    const y0 = if (z.percent == 100) y0_ else z.coord(y0_, z.y);
    const x1 = if (z.percent == 100) x1_ else z.coord(x1_, z.x);
    const y1 = if (z.percent == 100) y1_ else z.coord(y1_, z.y);
    const thick = if (z.percent == 100) thick_ else z.length(thick_);
    const left: i32 = @intFromFloat(@floor(@min(x0, x1) - thick));
    const top: i32 = @intFromFloat(@floor(@min(y0, y1) - thick));
    const w: i32 = @intFromFloat(@ceil(@abs(x1 - x0) + 2 * thick + 1));
    const h: i32 = @intFromFloat(@ceil(@abs(y1 - y0) + 2 * thick + 1));
    const c = s.clip(left, top, w, h) orelse return;
    const color = s.dyed(named);
    if (s.list) |l| return l.add(.{ .area = c.area(), .kind = .stroke, .color = color, .other = @intFromBool(round), .alpha = alpha, .v = .{ x0, y0, x1, y1, thick } });
    const dx = x1 - x0;
    const dy = y1 - y0;
    const len = @max(0.001, dx * dx + dy * dy);
    for (c.y0..c.y1) |row| for (c.x0..c.x1) |col| {
        const px = @as(f32, @floatFromInt(col)) + 0.5;
        const py = @as(f32, @floatFromInt(row)) + 0.5;
        const along = ((px - x0) * dx + (py - y0) * dy) / len;
        if (!round and (along < 0 or along >= 1)) continue;
        const t = std.math.clamp(along, 0, 1);
        const a = std.math.clamp(thick / 2 + 0.5 - distance(col, row, x0 + t * dx, y0 + t * dy), 0, 1) * alpha;
        const at = &s.pixels[row * s.columns + col];
        if (a > 0) at.* = over(at.*, color, @intFromFloat(a * 256));
    };
}
/// Both fractions run along the sweep. The lit arc joins them, and the pointer marks the value.
pub fn knob(s: *Screen, x: i32, y: i32, small: bool, from: f32, value: f32, under: u32, named: u32) void {
    const z = s.zoom;
    const i = @intFromBool(small);
    if (z.percent == 100) {
        s.arc(&s.dials[i], x, y, small, from, value, under, named);
    } else {
        if (s.large_dials == null) s.large_dials = alloc.create([2]Dial(176)) catch return;
        const dials = s.large_dials.?;
        if (s.dial_zoom != z.percent) {
            for (dials, &s.dials) |*out, *base| out.init(@intCast(z.apply(@intCast(base.size))));
            s.dial_zoom = z.percent;
        }
        s.arc(&dials[i], x, y, small, from, value, under, named);
    }
    const size = s.dials[i].size;
    const mid = @as(f32, @floatFromInt(size)) / 2;
    const cx: f32 = @floatFromInt(x * scale);
    const cy: f32 = @floatFromInt(y * scale);
    const turn = (value * 2 - 1) * sweep * std.math.pi / 180.0;
    const ax = @sin(turn) * mid;
    const ay = -@cos(turn) * mid;
    s.line(cx + ax * 0.36, cy + ay * 0.36, cx + ax * 0.76, cy + ay * 0.76, if (small) 3 else 4, 0xffffff);
}
fn arc(s: *Screen, d: anytype, x: i32, y: i32, small: bool, from: f32, value: f32, under: u32, named: u32) void {
    const track = s.dyed(under);
    const color = s.dyed(named);
    const z = s.zoom;
    const size: i32 = @intCast(d.size);
    const left = z.pixel(x * scale, z.x) - @divTrunc(size, 2);
    const top = z.pixel(y * scale, z.y) - @divTrunc(size, 2);
    const lo = (@min(from, value) * 2 - 1) * sweep * 10;
    const hi = (@max(from, value) * 2 - 1) * sweep * 10;
    if (s.clip(left, top, size, size)) |c| if (s.list) |l| {
        // What it covers, and behind that the angle of every pixel in two bytes.
        const n = d.size * d.size;
        const cover = l.maskOf(4 << 32 | @as(u64, @intCast(z.percent)) << 40 | @as(u64, @intFromBool(small)) << 1, d.cover[0..n]);
        const angle = l.maskOf(4 << 32 | @as(u64, @intCast(z.percent)) << 40 | @as(u64, @intFromBool(small)) << 1 | 1, std.mem.sliceAsBytes(d.angle[0..n]));
        l.add(.{ .area = c.area(), .kind = .knob, .color = color, .other = track, .mask = cover, .angles = angle, .from = .{ left, top }, .wide = @intCast(d.size), .v = .{ lo, hi, 0, 0, 0 } });
    } else for (c.y0..c.y1) |row| for (c.x0..c.x1) |col| {
        const i = @as(usize, @intCast(@as(i32, @intCast(row)) - top)) * d.size + @as(usize, @intCast(@as(i32, @intCast(col)) - left));
        const a: u32 = d.cover[i];
        if (a == 0) continue;
        const deg: f32 = @floatFromInt(d.angle[i]);
        const px = &s.pixels[row * s.columns + col];
        px.* = over(px.*, if (deg >= lo and deg <= hi and hi - lo > 4) color else track, a + (a >> 7));
    };
}
test "shapes stay inside the surface, whatever its size" {
    var s = Screen{};
    for ([_][2]i32{ .{ s.w, s.h }, .{ least.w, least.h }, .{ 10, 9000 } }) |size| {
        s.resize(size[0], size[1]);
        try std.testing.expect(s.ensure());
        try std.testing.expectEqual(s.columns * s.rows, s.pixels.len);
        const columns: f32 = @floatFromInt(s.columns);
        const rows: f32 = @floatFromInt(s.rows);
        @memset(s.pixels, 0);
        s.rect(-10, -10, 20, 20, 0xffffff);
        try std.testing.expectEqual(0xffffff, s.pixels[0]);
        try std.testing.expectEqual(0, s.pixels[20]);
        s.disc(-5, columns, 40, 0xff, 1);
        s.glow(columns, rows, 60, 0xffffff, 1);
        s.line(-50, -50, columns + 50, rows + 50, 3, 0xff00);
        s.text(.value, s.w - 4, s.h - 4, 0xffffff, "edge");
        s.tint(0, 0, s.w, 1, 0xff0000, 128);
        s.knob(-5, s.h, true, 0, 0.5, 0xff, 0xff);
        s.whole();
        @memset(s.pixels, 0);
        s.within(10, 10, 20, 20);
        s.rect(0, 0, 15, 15, 0xffffff);
        s.knob(10, 10, false, 0, 1, 0xff, 0xff);
        s.whole();
        try std.testing.expectEqual(0, s.pixels[19 * s.columns + 25]);
        try std.testing.expectEqual(0xffffff, s.pixels[21 * s.columns + 21]);
    }
    try std.testing.expectEqual(0, measure(.small, "", 0));
    s.deinit();
}

test "zoom is local to the canvas and paints the same clipped edges in both renderers" {
    var s = Screen{};
    defer s.deinit();
    s.resize(1000, 640);
    try std.testing.expect(s.ensure());
    s.zoom = .{ .percent = 150, .x = 100, .y = 50 };
    s.within(110, 50, 100, 100);
    @memset(s.pixels, 0);
    s.rect(100, 60, 20, 10, 0xabcdef);
    for ([_]usize{ 129, 130, 159, 160 }) |y| {
        for ([_]usize{ 219, 220, 259, 260 }) |x| {
            const inside = x >= 220 and x < 260 and y >= 130 and y < 160;
            try std.testing.expectEqual(@as(u32, if (inside) 0xabcdef else 0), s.pixels[y * s.columns + x]);
        }
    }
    s.write(true);
    try std.testing.expect(s.ensure());
    s.within(110, 50, 100, 100);
    s.rect(100, 60, 20, 10, 0xabcdef);
    const shapes = s.list.?;
    try std.testing.expectEqual([4]u16{ 220, 130, 260, 160 }, shapes.list.items[0].area);
    for ([_]i32{ 50, 125, 200, 100 }) |percent| {
        s.zoom.percent = percent;
        s.whole();
        s.knob(140, 90, false, 0, 1, 0, 0xff);
        const ring = shapes.list.items[shapes.list.items.len - 2];
        try std.testing.expectEqual(.knob, ring.kind);
        try std.testing.expectEqual(@as(u32, @intCast(s.zoom.apply(88))), ring.wide);
        s.text(.small, 120, 60, 0xffffff, "Tap");
        const before = shapes.masks.items.len;
        s.text(.small, 120, 60, 0xffffff, "Tap");
        try std.testing.expectEqual(before, shapes.masks.items.len);
    }
}
