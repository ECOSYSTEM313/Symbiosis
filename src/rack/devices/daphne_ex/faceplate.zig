//! The Daphne EX faceplates: a BBC workshop rack crossed with early service electronics.
//! Grey-green hammer paint, engraved black plates, pointer knobs, brass jacks and a
//! scope tube for the optical score. The metal keeps its own colors under every skin.
//! Each faceplate uses descriptor order for automation, labels and socket positions.
//!
//! PROTOTYPE: not yet compiled or looked at on screen. Before keeping it:
//!   - build, and run the "Daphne EX" tests (hit targets must not overlap);
//!   - check long words (SWING, SPLIT, SCATTER) in the narrow four-column cells;
//!   - check the jack field at 75 % zoom, with cables over it;
//!   - redraw Rack/Daphne EX/Preview/Daphne EX.png and reword "mint and peach
//!     sockets" in the README: they are now sage and orange collars on brass;
//!   - panel.zig still holds the old Daphne colors, footer and tape squares,
//!     which nothing reaches now.
const std = @import("std");
const Ui = @import("../../../app/ui.zig");
const Session = @import("../../../app/session.zig");
const Module = @import("../../module.zig");
const panel = @import("../../../app/ui/panel.zig");
const Screen = @import("../../../app/screen.zig");

const paint = 0x566055;
const paint_light = 0x7d877a;
const paint_dark = 0x343b34;
const cream = 0xeee5c6;
const paper = 0xd9cda8;
const black = 0x121411;
const bakelite = 0x1b1a18;
const chrome = 0xc3c5bc;
const brass = 0xb7974f;
const brass_dark = 0x6f5a2c;
const amber = 0xffbe55;
const jewel = 0xe0402c;
const signal = 0xf08a35;
const sage = 0x8fd6ac;
const phosphor = 0x7dffa0;

fn f(n: i32) f32 {
    return @floatFromInt(n);
}
fn upper(buf: []u8, s: []const u8) []const u8 {
    return std.ascii.upperString(buf[0..@min(buf.len, s.len)], s[0..@min(buf.len, s.len)]);
}

/// A slotted screw. `x` and `y` are its middle, in points.
fn screw(g: *Screen, x: i32, y: i32) void {
    const a = f(2 * x);
    const b = f(2 * y);
    g.disc(a, b, 10, paint_dark, 1);
    g.disc(a, b, 8, chrome, 1);
    g.disc(a, b, 6, 0x989b92, 1);
    g.line(a - 5, b + 3, a + 5, b - 3, 2.6, paint_dark);
}

/// A raised plate: lit from above, shaded below.
fn plate(g: *Screen, x: i32, y: i32, w: i32, h: i32, face: u32) void {
    g.rect(x, y, w, h, face);
    g.rect(x, y, w, 1, Screen.mix(0xffffff, face, 1, 4));
    g.rect(x, y + h - 1, w, 1, Screen.mix(0x000000, face, 1, 2));
}

/// A line engraved into the paint.
fn groove(g: *Screen, x: i32, y: i32, w: i32) void {
    g.rect(x, y, w, 1, paint_dark);
    g.rect(x, y + 1, w, 1, paint_light);
}

/// The speckle of hammer paint. The same places every time, so nothing shimmers.
fn hammer(g: *Screen, x: i32, y: i32, w: i32, h: i32) void {
    var seed: u32 = 1937;
    for (0..420) |i| {
        seed = 1664525 *% seed +% 1013904223;
        const dx: i32 = @intCast((seed >> 8) % @as(u32, @intCast(2 * w - 3)));
        seed = 1664525 *% seed +% 1013904223;
        const dy: i32 = @intCast((seed >> 8) % @as(u32, @intCast(2 * h - 3)));
        g.fine(2 * x + dx, 2 * y + dy, 3, 2, if (i % 2 == 0) 0x616b5f else 0x4b544a);
    }
}

/// A pointer knob over an engraved scale. Middle and radius are in device pixels.
fn knob(g: *Screen, a: f32, b: f32, r: f32, value: f32) void {
    const sweep = 4.9;
    for (0..11) |i| {
        const t = (@as(f32, @floatFromInt(i)) / 10 - 0.5) * sweep;
        const long: f32 = if (i % 5 == 0) 9 else 5;
        g.line(a + (r + 5) * @sin(t), b - (r + 5) * @cos(t), a + (r + 5 + long) * @sin(t), b - (r + 5 + long) * @cos(t), 2.4, cream);
    }
    // Shadow, then the fluted skirt.
    g.disc(a + 2, b + 4, r + 2, paint_dark, 0.8);
    g.disc(a, b, r, bakelite, 1);
    for (0..20) |i| {
        const t = @as(f32, @floatFromInt(i)) / 20 * std.math.tau;
        g.disc(a + (r - 1) * @sin(t), b - (r - 1) * @cos(t), r * 0.09, bakelite, 1);
    }
    g.disc(a, b, r * 0.72, 0x35332f, 1);
    g.disc(a, b - 1, r * 0.64, bakelite, 1);
    // The beak of the pointer reaches over the skirt to the scale.
    const angle = (value - 0.5) * sweep;
    const sx = @sin(angle);
    const sy = -@cos(angle);
    g.line(a - sx * r * 0.45, b - sy * r * 0.45, a + sx * r * 0.55, b + sy * r * 0.55, r * 0.46, 0x2b2926);
    g.line(a + sx * r * 0.4, b + sy * r * 0.4, a + sx * (r + 1), b + sy * (r + 1), r * 0.24, 0x2b2926);
    g.line(a + sx * r * 0.2, b + sy * r * 0.2, a + sx * (r - 1), b + sy * (r - 1), 3, cream);
    g.disc(a, b, r * 0.18, chrome, 1);
    g.disc(a - 1, b - 1, r * 0.09, 0xeef0e8, 1);
}

/// A window with lit figures, as on a drum counter.
fn counter(g: *Screen, mid: i32, y: i32, text: []const u8) void {
    g.rect(mid - 20, y - 7, 40, 14, black);
    g.rect(mid - 20, y + 7, 40, 1, paint_light);
    g.center(.small, mid, y, amber, text, 0);
}

pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32, legend: []const u8) void {
    const g = &ui.screen;
    const kind = Module.workshopOf(m.kind).?;
    const ink = g.bare();
    defer g.ink = ink;

    g.rect(x + 1, y + 23, w - 2, 356, paint);
    hammer(g, x + 1, y + 23, w - 2, 356);
    g.rect(x + 1, y + 23, w - 2, 1, paint_light);
    g.rect(x + 1, y + 378, w - 2, 1, paint_dark);

    // The engraved name plate and its pilot lamp.
    var up: [40]u8 = undefined;
    plate(g, x + 25, y + 28, w - 50, 26, black);
    g.rect(x + 28, y + 31, w - 56, 1, paper);
    g.rect(x + 28, y + 50, w - 56, 1, paper);
    const prefix = "Daphne EX ";
    const short = if (std.mem.startsWith(u8, m.about.name, prefix)) m.about.name[prefix.len..] else m.about.name;
    g.spaced(.value, x + 34, y + 33, cream, upper(&up, short), 5);
    var what: [40]u8 = undefined;
    const label = upper(&what, m.about.what);
    g.text(.small, x + w - 51 - Screen.measure(.small, label, 0), y + 35, paper, label);
    const lamp = f(2 * (x + w - 39));
    g.disc(lamp, f(2 * (y + 41)), 12, chrome, 1);
    g.disc(lamp, f(2 * (y + 41)), 8, jewel, 1);
    g.glow(lamp, f(2 * (y + 41)), 18, jewel, 0.5);
    g.disc(lamp - 3, f(2 * (y + 41)) - 3, 2.5, 0xffd8c8, 1);
    screw(g, x + 13, y + 41);
    screw(g, x + w - 13, y + 41);

    if (kind == .de_film) score(ui, s, m, x, y, w) else controls(ui, s, m, x, y, w);

    // The function chart, printed on card and held by two rivets.
    plate(g, x + 8, y + 230, w - 16, 24, paper);
    g.center(.small, x + @divTrunc(w, 2), y + 242, black, legend, 0);
    for ([_]i32{ x + 15, x + w - 15 }) |at| g.disc(f(2 * at), f(2 * (y + 242)), 5, brass_dark, 1);

    // The jack field.
    g.rect(x + 8, y + 259, w - 16, 95, 0x1d211c);
    g.rect(x + 8, y + 259, w - 16, 1, paint_dark);
    g.rect(x + 8, y + 354, w - 16, 1, paint_light);
    g.rect(x + 14, y + 311, w - 28, 1, 0x57604f);
    g.text(.small, x + w - 58, y + 276, brass, "IN");
    g.text(.small, x + 18, y + 320, brass, "OUT");

    // The maker's plate, with a reference number for each unit.
    const number = @backingInt(kind) - @backingInt(Module.Workshop.Kind.de_motor) + 1;
    var ref: [32]u8 = undefined;
    const stamp = std.fmt.bufPrint(&ref, "DAPHNE EX  REF {d:0>2}", .{number}) catch unreachable;
    const half = @divTrunc(Screen.measure(.small, stamp, 1), 2) + 9;
    const mid = x + @divTrunc(w, 2);
    plate(g, mid - half, y + 359, 2 * half, 16, brass);
    g.center(.small, mid, y + 367, black, stamp, 1);
    for ([_]i32{ x + 14, x + w - 14 }) |at| screw(g, at, y + 367);
}

/// Ink densities are real automatable settings. The tube shows the linear
/// interpolation used before the optical response.
fn score(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const stride = @divTrunc(w - 16, 8);
    plate(g, x + 8, y + 61, w - 16, 163, black);
    g.rect(x + 11, y + 82, w - 22, 118, 0x0c2216);
    for (0..5) |i| g.rect(x + 11, y + 88 + 26 * @as(i32, @intCast(i)), w - 22, 1, 0x1f4a30);
    var prior: [2]i32 = undefined;
    for (m.about.params, 0..) |spec, j| {
        const left = x + 8 + stride * @as(i32, @intCast(j));
        const mid = left + @divTrunc(stride, 2);
        const py = y + 192 - @as(i32, @intFromFloat(104 * m.shareAt(j, m.heard(j))));
        g.rect(mid, y + 82, 1, 118, 0x1f4a30);
        g.rect(left + 6, py, stride - 11, y + 199 - py, 0x1c5234);
        g.center(.body, mid, y + 73, cream, spec.name, 0);
        panel.dot(ui, s, m, j, left + 5, y + 73);
        if (j != 0) {
            g.stroke(f(2 * prior[0]), f(2 * prior[1]), f(2 * mid), f(2 * py), 11, phosphor, 0.18, false);
            g.line(f(2 * prior[0]), f(2 * prior[1]), f(2 * mid), f(2 * py), 3, phosphor);
        }
        prior = .{ mid, py };
        var buf: [16]u8 = undefined;
        counter(g, mid, y + 212, panel.shown(&spec, m.nearest(j), &buf));
        ui.hit(left, y + 61, stride, 163, .{ .knob = .{ .id = m.id, .index = j } });
    }
    // The spots lie over the trace, so they go on last.
    for (m.about.params, 0..) |_, j| {
        const mid = x + 8 + stride * @as(i32, @intCast(j)) + @divTrunc(stride, 2);
        const py = y + 192 - @as(i32, @intFromFloat(104 * m.shareAt(j, m.heard(j))));
        g.glow(f(2 * mid), f(2 * py), 20, phosphor, 0.6);
        g.disc(f(2 * mid), f(2 * py), 7, 0xdcffe4, 1);
    }
}

fn controls(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const rows: i32 = if (m.about.params.len > 4) 2 else 1;
    const cols: i32 = @intCast((m.about.params.len + @as(usize, @intCast(rows)) - 1) / @as(usize, @intCast(rows)));
    const cw = @divTrunc(w - 16, cols);
    const h = @divTrunc(168, rows);
    for (m.about.params, 0..) |*p, j| {
        const idx: i32 = @intCast(j);
        const left = x + 8 + @mod(idx, cols) * cw;
        const top = y + 59 + @divTrunc(idx, cols) * h;
        const mid = left + @divTrunc(cw, 2);
        const cy = top + @divTrunc(h, 2);
        const key = Ui.Setting{ .id = m.id, .index = j };
        // Engraved divisions between the cells.
        if (@mod(idx, cols) > 0) {
            g.rect(left - 1, top + 5, 1, h - 10, paint_dark);
            g.rect(left, top + 5, 1, h - 10, paint_light);
        }
        if (idx >= cols) groove(g, left + 5, top - 1, cw - 10);
        var up: [24]u8 = undefined;
        g.center(.small, mid, top + 11, cream, upper(&up, p.name), 1);
        panel.dot(ui, s, m, j, left + 6, top + 8);
        if (p.labels) |labels| {
            const now: usize = @intCast(m.nearest(j));
            plate(g, left + 8, cy - 14, cw - 16, 28, black);
            g.rect(left + 11, cy - 11, cw - 22, 1, brass);
            g.rect(left + 11, cy + 10, cw - 22, 1, brass);
            g.center(.body, mid, cy, cream, upper(&up, labels[now]), 1);
            // One lamp for each position.
            const first = mid - 6 * @as(i32, @intCast(labels.len - 1));
            for (0..labels.len) |i| {
                const a = f(2 * (first + 12 * @as(i32, @intCast(i))));
                const b = f(2 * (cy + 21));
                g.disc(a, b, 7, chrome, 1);
                g.disc(a, b, 5, if (i == now) amber else 0x3a2418, 1);
                if (i == now) g.glow(a, b, 12, amber, 0.5);
            }
            const half = @divTrunc(cw, 2);
            for (0..2) |i| ui.hit(left + if (i == 0) @as(i32, 0) else half, top, half, h, .{ .choice = .{ .setting = key, .by = if (i == 0) -1 else 1 } });
            g.center(.small, mid, top + h - 10, paper, "<    >", 0);
        } else {
            knob(g, f(2 * mid), f(2 * cy), if (rows == 1) 46 else 28, m.shareAt(j, m.heard(j)));
            var buf: [16]u8 = undefined;
            counter(g, mid, top + h - 10, panel.shown(p, m.nearest(j), &buf));
            ui.hit(left, top, cw - 1, h - 1, .{ .knob = key });
        }
    }
}

/// A brass jack. Its collar says what it carries, and an output sits on a card square.
pub fn jack(ui: *Ui, m: *const Module, j: Ui.Jack, at: [2]i32, name: []const u8, fits: bool) void {
    const g = &ui.screen;
    const ink = g.bare();
    defer g.ink = ink;
    const cv = (if (j.output) m.about.out else m.about.in)[j.index].type == .cv;
    const collar: u32 = if (fits) 0x41e589 else if (cv) signal else sage;
    const a = f(2 * at[0]);
    const b = f(2 * at[1]);
    if (j.output) plate(g, at[0] - 13, at[1] - 13, 26, 26, paper);
    g.disc(a, b, 22, brass_dark, 1);
    g.disc(a, b, 20, brass, 1);
    g.disc(a, b, 16, collar, 1);
    g.disc(a, b, 10, black, 1);
    g.center(.small, at[0], at[1] + 19, cream, name, 0);
    ui.hit(at[0] - 25, at[1] - 14, 50, 42, .{ .jack = j });
}
