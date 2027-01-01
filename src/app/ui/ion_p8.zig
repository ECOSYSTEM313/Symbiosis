//! Ion P8. All visible controls refer to the same parameter addresses as the
//! rack and automation. Miniatures read the circuit's stateless preview.
const std = @import("std");
const Module = @import("../../rack/module.zig");
const Ion = Module.IonP8;
const P = Ion.P;
const Programs = Ion.Patches;
const ix = P.ix;
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const Metal = @import("wave16_metal.zig");
const panel = @import("panel.zig");
const style = @import("style.zig");
const Area = style.Area;
const print = style.print;

pub const width = 940;
pub const per_page = 12;
// Motion cells and route triplets have dedicated controls in the editor.
const pages = blk: {
    @setEvalBranchQuota(4000);
    var n: usize = 0;
    for (P.params, 0..) |spec, i| if (!spec.hidden) {
        n = i + 1;
    };
    break :blk (n + per_page - 1) / per_page;
};
const ink = 0x040c14;
const bed = 0x0b1722;
const navy = 0x112637;
const seam = 0x36516a;
const ivory = 0xfff1d6;
const legend = 0xd4e1e4;
const quiet = 0x90abba;
const copper = 0xff9355;
const gold = 0xffcc70;
const mint = 0x69f8cb;
const sky = 0x75cfff;
const colors = [_]u32{ copper, gold, mint, sky };
const scale = Screen.scale;
const rows = 8;

fn f(v: anytype) f32 {
    return @floatFromInt(v);
}
fn int(v: anytype) i32 {
    return @intCast(v);
}
fn div(a: i32, b: i32) i32 {
    return @divTrunc(a, b);
}
fn mix(a: u32, b: u32, amt: u32) u32 {
    return Screen.mix(a, b, amt, 255);
}
fn box(x: i32, y: i32, w: i32, h: i32) Area {
    return .{ .x = x, .y = y, .w = w, .h = h };
}
fn inset(a: Area, dx: i32, dy: i32) Area {
    return box(a.x + dx, a.y + dy, a.w - 2 * dx, a.h - 2 * dy);
}
fn col(a: Area, i: usize, n: usize, gap: i32) Area {
    const left = div((a.w + gap) * int(i), int(n));
    return box(a.x + left, a.y, div((a.w + gap) * int(i + 1), int(n)) - left - gap, a.h);
}
fn row(a: Area, i: usize, n: usize, gap: i32) Area {
    const top = div((a.h + gap) * int(i), int(n));
    return box(a.x, a.y + top, a.w, div((a.h + gap) * int(i + 1), int(n)) - top - gap);
}
fn line(g: *Screen, x: f32, y: f32, x1: f32, y1: f32, w: f32, hue: u32, alpha: f32) void {
    g.stroke(x * scale, y * scale, x1 * scale, y1 * scale, w * scale, hue, alpha, true);
}
fn lamp(g: *Screen, x: i32, y: i32, hue: u32, on: bool) void {
    const cx = f(x * scale);
    const cy = f(y * scale);
    g.disc(cx, cy + 1, 4.3 * scale, ink, 1);
    if (on) g.glow(cx, cy, 10 * scale, hue, 0.62);
    g.disc(cx, cy, 3 * scale, if (on) hue else mix(ink, hue, 50), 1);
    g.disc(cx - 1, cy - 2, 1.35 * scale, ivory, if (on) 0.85 else 0.18);
}
fn face(g: *Screen, a: Area, hue: u32) void {
    g.rect(a.x - 1, a.y, a.w + 2, a.h + 2, ink);
    for (0..24) |j| {
        const slice = row(a, j, 24, 0);
        const t = f(j) / 23;
        const amount: u32 = @intFromFloat(35 + 178 * (1 - t) * (1 - t) + 52 * t * t * t);
        g.rect(slice.x, slice.y, slice.w, slice.h, mix(bed, 0x233f55, amount));
    }
    Metal.brushed(g, a.x, a.y, a.w, a.h);
    g.rect(a.x, a.y, a.w, 1, 0x557189);
    g.rect(a.x, a.y + a.h - 1, a.w, 1, 0x1f3445);
    g.rect(a.x, a.y, 1, a.h - 1, 0x344f65);
    g.rect(a.x + a.w - 1, a.y + 1, 1, a.h - 2, 0x0c1821);
    g.rect(a.x + 1, a.y, @min(47, div(a.w, 3)), 2, hue);
}
fn title(g: *Screen, a: Area, hue: u32, label: []const u8) void {
    g.spaced(.small, a.x + 12, a.y + 14, ink, label, 2);
    g.spaced(.small, a.x + 12, a.y + 13, hue, label, 2);
}
fn cap(g: *Screen, a: Area, hue: u32, on: bool) void {
    const lit = if (on) hue else 0x688197;
    g.rect(a.x - 1, a.y - 1, a.w + 2, a.h + 3, 0x050c12);
    g.rect(a.x + 1, a.y, a.w - 2, a.h, lit);
    g.rect(a.x, a.y + 2, a.w, a.h - 4, lit);
    for (0..8) |j| {
        const block = row(inset(a, 1, 1), j, 8, 0);
        const base = mix(0x314a5e, 0x0d1b27, @intCast(34 * j));
        g.rect(block.x, block.y, block.w, block.h, if (on) mix(base, hue, 48) else base);
    }
    g.rect(a.x + 2, a.y + 1, a.w - 4, 1, mix(lit, ivory, if (on) 111 else 24));
    g.rect(a.x + 1, a.y + a.h - 2, a.w - 2, 1, mix(ink, lit, 77));
    if (on) g.rect(a.x + div(a.w, 3), a.y + a.h - 3, div(a.w, 3), 2, hue);
}
fn glass(g: *Screen, a: Area, hue: u32) void {
    Metal.bezel(g, a.x, a.y, a.w, a.h);
    g.rect(a.x, a.y, a.w, a.h, ink);
    g.tint(a.x, a.y, a.w, div(a.h, 2), hue, 8);
    g.tint(a.x, a.y, a.w, 1, ivory, 50);
}

const Op = enum { assignment, open, close, page, rack_page, program, library, keyboard, note, routes, clear_route, env, prob, scrub, lane, rotate, reset };
pub const Action = struct { id: u32, what: Op, value: usize = 0 };
fn action(m: *const Module, what: Op, value: usize) Ui.Action {
    return .{ .ion_p8 = .{ .id = m.id, .what = what, .value = value } };
}
fn key(m: *const Module, i: usize) Ui.Setting {
    return .{ .id = m.id, .index = i };
}
pub fn close(ui: *Ui, s: *Session) void {
    ui.letGo(s);
    ui.ion_p8 = null;
    ui.count = 0;
    ui.draw(s);
}
pub fn press(ui: *Ui, s: *Session, a: Action, area: Area, x: i32, y: i32, twice: bool) void {
    const m = s.patch.find(a.id) orelse return;
    if (m.state != .ion_p8 or ((ui.map.on or ui.view_locked) and a.what != .close)) return;
    const v = m.state.ion_p8;
    const n = a.value;
    switch (a.what) {
        .open => {
            if (s.stripOf(m.id)) |track| ui.select(s, track);
            ui.ion_p8 = m.id;
            ui.focus = .{ .device = m.id };
            v.page = 0;
        },
        .close => return close(ui, s),
        .page => v.page = n,
        .rack_page => v.rack_page = n % pages,
        .library => v.page = if (v.page == 5) 0 else 5,
        .routes => v.matrix_page = n % (P.slots / rows),
        .assignment => {
            v.page = 3;
            v.matrix_page = n;
        },
        .program => {
            if (n >= Programs.names.len) return;
            s.history.mark(s) catch |e| return ui.say(e);
            Programs.apply(m, n);
            v.program = n;
            if (v.page == 5) v.page = 0;
            s.balance();
            ui.mark(s);
        },
        .keyboard => ui.command(s, .keyboard),
        .note => {
            if (s.stripOf(m.id)) |owner| if (owner != s.open.strip) ui.select(s, owner);
            Ui.notes.hold(ui, s, @intCast(n), 102);
            ui.drag = .widget_preview;
        },
        .env => v.envelope_page = n,
        .lane => v.motion_lane = n,
        .prob => v.motion_prob = n == 1,
        .clear_route => {
            s.history.mark(s) catch |e| return ui.say(e);
            for (0..3) |j| m.set(P.route(n) + j, 0);
            ui.mark(s);
        },
        .scrub => {
            const k = key(m, n);
            if (v.page == 4) for (0..4) |lane| {
                if (n >= P.step(lane, 0) and n <= P.step(lane, 15) + 1) v.motion_lane = lane;
            };
            ui.turn(.{ .setting = k }, m.shareAt(n, m.baseValue(n)), x, y, f(area.h));
            Ui.Automation.touch(ui, s, Ui.knobOf(k));
            ui.dial(s, if (twice) m.shareAt(n, f(m.begins(n))) else std.math.clamp(f(area.y + area.h - y) / f(area.h), 0, 1));
        },
        .reset, .rotate => {
            s.history.mark(s) catch |e| return ui.say(e);
            const lane = v.motion_lane;
            const count: usize = @intCast(m.get(P.motion(lane)));
            var old: [16][2]i32 = undefined;
            for (0..16) |j| {
                const i = P.step(lane, j);
                old[j] = .{ m.get(i), m.get(i + 1) };
            }
            for (0..count) |j| {
                const source = (j + (if (n == 0) @as(usize, 1) else count - 1)) % count;
                for (0..2) |p| m.set(P.step(lane, j) + p, if (a.what == .reset) (if (p == 0) @as(i32, 0) else 100) else old[source][p]);
            }
            ui.mark(s);
        },
    }
    ui.draw(s);
}

const Panel = struct {
    ui: *Ui,
    s: *const Session,
    g: *Screen,
    m: *const Module,
    v: *Ion,
    fn init(ui: *Ui, s: *const Session, m: *const Module) Panel {
        return .{ .ui = ui, .s = s, .g = &ui.screen, .m = m, .v = m.state.ion_p8 };
    }
    fn hit(d: Panel, a: Area, op: Op, n: usize) void {
        d.ui.hit(a.x, a.y, a.w, a.h, action(d.m, op, n));
    }
    fn button(d: Panel, a: Area, label: []const u8, hue: u32, on: bool, op: Op, n: usize) void {
        cap(d.g, a, hue, on);
        d.g.center(.small, a.x + div(a.w, 2), a.y + div(a.h, 2), if (on) hue else legend, label, 0);
        d.hit(a, op, n);
    }
    fn val(d: Panel, i: usize) usize {
        return @intCast(d.m.nearest(i));
    }
    fn share(d: Panel, i: usize) f32 {
        return std.math.clamp(d.m.shareAt(i, d.m.heard(i)), 0, 1);
    }
    fn choice(d: Panel, a: Area, i: usize, hue: u32) void {
        const half = div(a.w, 2);
        const y = a.y + div(a.h, 2);
        var buf: [16]u8 = undefined;
        const value = panel.valueOf(d.m, i, &buf);
        glass(d.g, a, hue);
        d.g.center(.small, a.x + half, y, hue, style.fit(value, style.small(a.w - 23)), 0);
        d.g.center(.small, a.x + 7, y, quiet, "<", 0);
        d.g.center(.small, a.x + a.w - 7, y, quiet, ">", 0);
        d.ui.hit(a.x, a.y, half, a.h, .{ .choice = .{ .setting = key(d.m, i), .by = -1 } });
        d.ui.hit(a.x + half, a.y, a.w - half, a.h, .{ .choice = .{ .setting = key(d.m, i), .by = 1 } });
        panel.dot(d.ui, d.s, d.m, i, a.x + a.w - 4, a.y + 4);
    }
    fn mark(d: Panel, a: Area, i: usize) void {
        d.ui.hit(a.x, a.y, a.w, a.h, .{ .knob = key(d.m, i) });
        panel.dot(d.ui, d.s, d.m, i, a.x + a.w - 5, a.y + 6);
    }
    fn control(d: Panel, a: Area, i: usize, label: []const u8, hue: u32) void {
        const spec = &P.params[i];
        const g = d.g;
        const hot = d.ui.turns(key(d.m, i));
        const x = a.x + div(a.w, 2);
        const y = a.y + div(a.h, 2);
        const span = @min(div(a.h, 2) - 9, 45);
        g.center(.small, x, y - span, if (hot) ivory else legend, style.fit(label, style.small(a.w - 2)), 0);
        if (spec.labels != null) {
            const h = std.math.clamp(a.h - 35, 21, 32);
            d.choice(box(a.x + 5, y - div(h, 2) + 4, a.w - 10, h), i, hue);
        } else {
            // Four housing sizes fit in the shared dial cache even when
            // every section has a different height at intermediate sizes.
            const room = @min(span - 12, div(a.w - 12, 2));
            const radius: i32 = if (room >= 30) 30 else if (room >= 24) 24 else if (room >= 18) 18 else 14;
            Metal.dial(&d.ui.wave16_dials, g, x, y, radius, if (spec.min < 0) d.m.shareAt(i, 0) else 0, d.share(i), hue, hot);
            var buf: [16]u8 = undefined;
            g.center(.small, x, y + span, if (hot) ivory else hue, style.fit(panel.valueOf(d.m, i, &buf), style.small(a.w - 2)), 0);
            d.mark(a, i);
        }
    }
    fn strip(d: Panel, a: Area, list: []const usize, names: []const []const u8, hue: u32) void {
        for (list, names, 0..) |i, name, j| d.control(col(a, j, list.len, 0), i, name, hue);
    }
    fn slider(d: Panel, a: Area, i: usize, hue: u32, balance: bool) void {
        const g = d.g;
        const left = a.x + (if (balance) @as(i32, 21) else 8);
        const right = a.x + a.w - (if (balance) @as(i32, 21) else 8);
        const mid = a.y + div(a.h, 2);
        const zero = if (balance or P.params[i].min < 0) div(left + right, 2) else left;
        const pos: i32 = left + @as(i32, @intFromFloat(@round(f(right - left) * d.share(i))));
        if (balance) {
            g.center(.small, a.x + 6, mid, copper, "A", 0);
            g.center(.small, a.x + a.w - 6, mid, mint, "B", 0);
        }
        g.rect(left - 1, mid - 2, right - left + 2, 6, seam);
        g.rect(left - 2, mid - 3, right - left + 4, 6, ink);
        g.rect(@min(zero, pos), mid - 1, int(@abs(pos - zero)), 2, hue);
        g.rect(zero, mid - 6, 1, 12, mix(hue, ink, 90));
        g.rect(pos - 6, mid - 8, 13, 18, ink);
        g.rect(pos - 5, mid - 7, 11, 14, 0x688091);
        g.rect(pos - 5, mid - 6, 11, 5, 0x384854);
        g.rect(pos - 5, mid - 1, 11, 7, 0x1e2a38);
        g.rect(pos - 1, mid - 7, 3, 13, if (d.ui.turns(key(d.m, i))) ivory else hue);
        d.mark(a, i);
    }
};

// Clip the graticule, glass reflections, halos and traces together. The
// parent may already be clipped by the rack zoom or horizontal scroll.
fn trace(g: *Screen, a: Area, hue: u32, values: []const f32) void {
    glass(g, a, hue);
    const win = g.window;
    defer g.window = win;
    if (!g.intersect(a.x, a.y, a.w, a.h)) return;
    const compact_view = a.h < 36;
    for (1..8) |j| {
        g.tint(a.x + div(a.w * int(j), 8), a.y, 1, a.h, hue, if (j == 4) 32 else 16);
        if (j % 2 == 0) g.tint(a.x, a.y + div(a.h * int(j), 8), a.w, 1, hue, if (j == 4) 41 else 18);
    }
    if (!compact_view) {
        for ([_]f32{ 0.28, 0.91 }) |at| {
            const p = f(a.x) + f(a.w) * at;
            line(g, p, f(a.y), p - f(a.h) * 0.64, f(a.y + a.h), 13, 0xc8f0ff, 0.035);
            line(g, p + 8, f(a.y), p + 8 - f(a.h) * 0.64, f(a.y + a.h), 2, 0xc8f0ff, 0.049);
        }
    }
    const dim = mix(hue, ivory, 69);
    var lx: f32 = 0;
    var ly: f32 = 0;
    for (values, 0..) |v, j| {
        const x = f(a.x + 3) + f(a.w - 6) * f(j) / f(values.len - 1);
        const y = f(a.y + a.h - 3) - f(a.h - 6) * std.math.clamp(v, 0, 1);
        if (j != 0) {
            if (!compact_view) line(g, lx, ly, x, y, 6, hue, 0.116);
            line(g, lx, ly, x, y, 2.6, hue, 0.32);
            line(g, lx, ly, x, y, 1.25, dim, 1);
        }
        lx = x;
        ly = y;
    }
}
fn oscillator(d: Panel, a: Area, n: usize, mini: bool) void {
    const i = P.osc(n);
    const hue = colors[n];
    const w = d.val(i);
    const shape = d.share(i + 3);
    var data: [193]f32 = undefined;
    const count: usize = if (mini) 45 else data.len;
    for (data[0..count], 0..) |*v, j| {
        const p = f(j) / f(count - 1);
        v.* = 0.5 + 0.41 * Ion.Card.preview(w, shape, p - @floor(p));
    }
    if (mini) return trace(d.g, a, hue, data[0..count]);
    face(d.g, a, hue);
    const both = d.val(P.pair(n) + 4) != 0;
    const selectors = box(a.x + 8, a.y + 8, a.w - 16, 25);
    for ([_]usize{ i, P.pair(n) }, 0..) |idx, j| {
        const c = col(selectors, j, 2, 8);
        const wide = c.w >= 136;
        const caption: i32 = if (wide) 55 else 24;
        const tint = if (j == 0) hue else if (both) mix(hue, ivory, 98) else quiet;
        var b: [12]u8 = undefined;
        const name = print(&b, "{s}{d}{c}", .{ if (wide) @as([]const u8, "VCO ") else "", n + 1, "AB"[j] });
        d.g.spaced(.small, c.x + 1, c.y + 7, tint, name, 2);
        d.choice(box(c.x + caption, c.y, c.w - caption, c.h), idx, tint);
        if (j == 1) d.hit(box(c.x, c.y, caption, c.h), .page, 6);
    }
    const knob_h = std.math.clamp(div(a.h * 36, 100), 71, 103);
    const slider_h = std.math.clamp(div(a.h, 8), 26, 34);
    const ky = a.y + a.h - knob_h - slider_h - 6;
    const margin: i32 = if (both) 23 else 10;
    const display = box(a.x + margin, a.y + 43, a.w - margin - 10, ky - a.y - 50);
    const top = if (both) row(display, 0, 2, 5) else display;
    trace(d.g, top, hue, &data);
    d.hit(top, .scrub, i + 3);
    if (both) {
        const lower = row(display, 1, 2, 5);
        d.g.center(.small, a.x + 12, top.y + div(top.h, 2), hue, "A", 0);
        d.g.center(.small, a.x + 12, lower.y + div(lower.h, 2), mix(hue, ivory, 98), "B", 0);
        companionTrace(d, lower, n);
    }
    d.strip(box(a.x + 3, ky, a.w - 6, knob_h), &.{ i + 1, i + 2, i + 3, i + 4 }, &.{ "TUNE", "FINE", "SHAPE", "LEVEL" }, hue);
    d.slider(box(a.x + 9, ky + knob_h, a.w - 18, slider_h), i + 5, hue, true);
}

// Approximate small-signal shape for the selected topology. This readout
// follows the static cutoff, resonance and morph, before voice modulation.
fn filter(d: Panel, a: Area, n: usize) void {
    const hue = colors[2 * n];
    const i = P.filter(n);
    const model = d.val(i);
    face(d.g, a, hue);
    title(d.g, a, hue, if (n == 0) "VCF A" else "VCF B");
    const selector = div(a.w * 42, 100);
    d.choice(box(a.x + a.w - selector - 10, a.y + 8, selector, 25), i, hue);
    var buf: [24]u8 = undefined;
    d.g.center(.small, a.x + div(a.w - selector + 48, 2), a.y + 20, quiet, print(&buf, "{d} Hz", .{d.val(i + 1)}), 0);
    const knob_h = std.math.clamp(div(a.h * 42, 100), 69, 103);
    const ky = a.y + a.h - knob_h - 5;
    const area = box(a.x + 10, a.y + 41, a.w - 20, ky - a.y - 47);
    const cut = d.share(i + 1);
    const damping = 1.78 - 1.71 * d.share(i + 2);
    const morph = d.share(i + 4) * 2;
    var data: [192]f32 = undefined;
    for (&data, 0..) |*sample, j| {
        const w = @exp2((f(j) / f(data.len - 1) - cut) * 9.966);
        const den = @sqrt((1 - w * w) * (1 - w * w) + w * w * damping * damping);
        const amp: f32 = switch (model) {
            0, 1 => 1 / (den * @sqrt(1 + w * w * w * w)),
            2 => 1 / den,
            3 => w * w / den,
            4 => w / den,
            5 => (if (morph < 1) 1 + (w - 1) * morph else w + (w * w - w) * (morph - 1)) / den,
            else => 1,
        };
        sample.* = std.math.clamp(0.70 + 0.115 * @log2(@max(0.001, amp)), 0.03, 0.97);
    }
    trace(d.g, area, hue, &data);
    if (model != 6) {
        const pos: i32 = @intFromFloat(cut * f(area.w - 12));
        d.g.tint(area.x + 6 + pos, area.y, 1, area.h, hue, 148);
        const idx: usize = @intFromFloat(cut * f(data.len - 1));
        const yy: i32 = @intFromFloat(f(area.h - 6) * (1 - data[idx]));
        d.g.disc(f((area.x + 6 + pos) * scale), f((area.y + 3 + yy) * scale), 2.5 * scale, ivory, 1);
    }
    d.mark(area, i + 1);
    d.strip(box(a.x + 3, ky, a.w - 6, knob_h), &.{ i + 1, i + 2, i + 3, i + 4, i + 5, i + 6 }, &.{ "CUTOFF", "RES", "DRIVE", "MORPH", "ENV", "TRACK" }, hue);
}

fn mixer(d: Panel, a: Area) void {
    face(d.g, a, gold);
    const head = box(a.x + 10, a.y + 7, a.w - 20, div(a.h * 40, 100));
    for ([_]usize{ ix(.routing), ix(.sync) }, [_][]const u8{ "ROUTE", "SYNC" }, 0..) |i, name, j| {
        const opt = row(head, j, 2, 0);
        const h = @min(30, opt.h - 8);
        d.g.text(.small, opt.x + 1, opt.y + div(opt.h - 12, 2), ivory, name);
        d.choice(box(opt.x + 54, opt.y + div(opt.h - h, 2), opt.w - 54, h), i, gold);
    }
    const ky = head.y + head.h;
    const balance_h = std.math.clamp(div(a.h, 6), 24, 34);
    d.slider(box(head.x, ky, head.w, balance_h), ix(.balance), gold, true);
    d.strip(box(a.x + 4, ky + balance_h, a.w - 8, a.y + a.h - ky - balance_h - 4), &.{ ix(.xmod), ix(.ring), ix(.noise) }, &.{ "X-MOD", "RING", "NOISE" }, gold);
}
fn synth(d: Panel, a: Area) void {
    const oscs = box(a.x, a.y, a.w, div((a.h - 16) * 42, 100));
    for (0..4) |n| oscillator(d, col(oscs, n, 4, 8), n, false);
    const middle = box(a.x, a.y + oscs.h + 8, a.w, div((a.h - 16) * 35, 100));
    const fw = div((a.w - 16) * 39, 100);
    filter(d, box(a.x, middle.y, fw, middle.h), 0);
    mixer(d, box(a.x + fw + 8, middle.y, a.w - fw * 2 - 16, middle.h));
    filter(d, box(a.x + a.w - fw, middle.y, fw, middle.h), 1);
    const py = middle.y + middle.h + 8;
    const ph = a.y + a.h - py;
    const p = box(a.x, py, div(a.w * 57, 100), ph);
    face(d.g, p, copper);
    title(d.g, p, copper, "VOICE CARDS");
    const assign_width = div(p.w, 3);
    d.choice(box(p.x + p.w - assign_width - 10, py + 7, assign_width, 24), ix(.assign), copper);
    for (0..8) |j| {
        const x = p.x + div(p.w - assign_width, 2) + 17 * int(j) - 26;
        if (j < d.val(ix(.voices))) lamp(d.g, x, py + 18, copper, d.v.display.notes[j].load(.monotonic) < 128) else d.g.rect(x - 3, py + 18, 6, 1, quiet);
    }
    d.strip(box(p.x + 6, py + 35, p.w - 12, ph - 39), &.{ ix(.voices), ix(.spread), ix(.glide), ix(.variation), ix(.drift), ix(.drive) }, &.{ "VOICES", "SPREAD", "GLIDE", "VARIATION", "DRIFT", "DRIVE" }, copper);
    const e = box(p.x + p.w + 8, py, a.w - p.w - 8, ph);
    const env = d.v.envelope_page;
    const color = colors[env];
    face(d.g, e, color);
    title(d.g, e, color, "CONTOUR");
    const selectors = box(e.x + 97, py + 6, e.w - 107, 24);
    for ([_][]const u8{ "AMP", "VCF", "AUX 1", "AUX 2" }, 0..) |name, j| d.button(col(selectors, j, 4, 6), name, color, env == j, .env, j);
    const i = P.env(env);
    d.strip(box(e.x + 6, py + 35, e.w - 12, ph - 39), &.{ i + 1, i + 3, i + 4, i + 5 }, &.{ "ATTACK", "DECAY", "SUSTAIN", "RELEASE" }, color);
}

fn controlRow(d: Panel, a: Area, name: []const u8, hue: u32, ids: []const P.Id) void {
    face(d.g, a, hue);
    title(d.g, a, hue, name);
    const h = @min(108, a.h - 36);
    const area = box(a.x + 8, a.y + 31 + div(a.h - h - 36, 2), a.w - 16, h);
    for (ids, 0..) |id, j| {
        const cell = col(area, j, ids.len, 0);
        if (j != 0) d.g.tint(cell.x, cell.y + 10, 1, h - 20, seam, 98);
        d.control(cell, ix(id), P.params[ix(id)].name, hue);
    }
}
fn circuits(d: Panel, a: Area) void {
    const first = row(a, 0, 4, 8);
    controlRow(d, first, "01   KEY ASSIGN", copper, &.{ .assign, .voices, .spread, .glide, .bend, .velocity, .macro1, .macro2 });
    controlRow(d, row(a, 1, 4, 8), "02   COMPONENTS", gold, &.{ .variation, .drift, .drive, .sync, .xmod, .ring, .noise, .color });
    controlRow(d, row(a, 2, 4, 8), "03   MIXER", mint, &.{ .routing, .balance, .ring_balance, .noise_balance, .bass, .treble, .volume });
    controlRow(d, row(a, 3, 4, 8), "04   STEREO FX", sky, &.{ .chorus, .delay, .time, .feedback, .reverb, .size });
    for (0..4) |i| {
        const band = row(a, i, 4, 8);
        const note = ([_][]const u8{
            "PERFORMANCE    /    PITCH BEND IN SEMITONES    /    GLIDE IN MS",
            "VOICE TOLERANCE    /    PITCH DRIFT    /    VCO SYNC AND CROSS MOD",
            "A / B FILTER FEEDS    /    SHELVING EQ IN dB",
            "CHORUS    /    CLOCKED DELAY    /    ROOM",
        })[i];
        d.g.text(.small, band.x + band.w - Screen.measure(.small, note, 0) - 13, band.y + 13, quiet, note);
    }
}

fn contours(d: Panel, a: Area) void {
    for ([_][]const u8{ "AMP", "VCF", "AUX 1", "AUX 2" }, 0..) |label, n| {
        const r = row(a, n, 4, 8);
        const i = P.env(n);
        const hue = colors[n];
        face(d.g, r, hue);
        title(d.g, r, hue, label);
        const width_plot = div(r.w * 28, 100);
        d.g.text(.small, r.x + width_plot - 102, r.y + 13, quiet, "D A H D S R / ms");
        const plot = box(r.x + 11, r.y + 35, width_plot - 19, r.h - 47);
        var points: [192]f32 = undefined;
        // Compress each time segment so a 1 ms attack and a long tail are
        // both visible. The vertical curve uses the voice's exact RC shape.
        var lengths: [6]f32 = undefined;
        var total: f32 = 0;
        for (&lengths, 0..) |*length, j| {
            const ms = f(d.val(i + j));
            length.* = if (j == 4) 6 else if (ms == 0) 0 else 1.5 + @log2(1 + ms);
            total += length.*;
        }
        const sustain = d.share(i + 4);
        const levels = [_]f32{ 0, 0, 1, 1, sustain, sustain, 0 };
        const curve = d.m.heard(i + 6) / 100;
        for (&points, 0..) |*sample, j| {
            var t = total * f(j) / f(points.len - 1);
            var seg: usize = 0;
            while (seg < 5 and t >= lengths[seg]) : (seg += 1) t -= lengths[seg];
            const k = Ion.Mod.curveAt(t / @max(0.001, lengths[seg]), curve);
            sample.* = 0.04 + 0.91 * (levels[seg] + (levels[seg + 1] - levels[seg]) * k);
        }
        trace(d.g, plot, hue, &points);
        d.mark(plot, i + 6);
        const knobs = box(r.x + width_plot + 8, r.y + 7, r.w - width_plot - 16, r.h - 14);
        for ([_][]const u8{ "DELAY", "ATTACK", "HOLD", "DECAY", "SUSTAIN", "RELEASE", "CURVE", "LOOP" }, 0..) |name, j| d.control(col(knobs, j, 8, 0), i + j, name, hue);
    }
}
fn lfo(d: Panel, a: Area, n: usize) void {
    const i = P.lfo(n);
    const hue = colors[(n + 2) % 4];
    face(d.g, a, hue);
    var b: [12]u8 = undefined;
    title(d.g, a, hue, print(&b, "LFO {d}", .{n + 1}));
    const k = std.math.clamp(div(a.w, 4), 66, 94);
    const ww = a.w - k - 19;
    const left = div(ww - 71, 2);
    d.choice(box(a.x + 72, a.y + 8, left, 22), i, hue);
    d.choice(box(a.x + 81 + left, a.y + 8, left, 22), i + 2, hue);
    const shape = d.val(i);
    const synced = d.val(i + 2) != 0;
    d.control(box(a.x + a.w - k - 4, a.y + 3, k, a.h - 6), i + 1, "FREE Hz", if (synced) quiet else hue);
    var points: [128]f32 = undefined;
    for (&points, 0..) |*sample, j| {
        const ph = f(j % 64) / 64;
        const v: f32 = switch (shape) {
            0 => @sin(std.math.tau * ph),
            1 => 1 - 4 * @abs(ph - 0.5),
            2 => 2 * ph - 1,
            3 => if (ph < 0.5) 1 else -1,
            else => ([_]f32{ 0.3, -0.8, 0.5, 0.05, -0.4, 0.7, -0.5, 0.6 })[j / 16],
        };
        sample.* = 0.5 + 0.37 * v;
    }
    trace(d.g, box(a.x + 11, a.y + 39, ww, a.h - 49), hue, &points);
}
fn matrix(d: Panel, a: Area) void {
    const left = box(a.x, a.y, div(a.w * 36, 100), a.h);
    for (0..5) |n| lfo(d, row(left, n, 5, 8), n);
    const r = box(a.x + left.w + 8, a.y, a.w - left.w - 8, a.h);
    const g = d.g;
    face(g, r, copper);
    title(g, r, copper, "MOD MATRIX");
    const pager = box(r.x + 122, r.y + 8, r.w - 134, 29);
    var b: [23]u8 = undefined;
    for (0..P.slots / rows) |j| d.button(col(pager, j, P.slots / rows, 5), print(&b, "{d:0>2}-{d:0>2}", .{ 1 + j * rows, (j + 1) * rows }), copper, j == d.v.matrix_page, .routes, j);
    const content = box(r.x + 10, r.y + 70, r.w - 20, r.h - 81);
    const unit = div(content.w - 108, 3);
    const first = content.x + 37;
    for ([_][]const u8{ "SOURCE", "DESTINATION", "DEPTH" }, 0..) |name, j| g.spaced(.small, first + (unit + 11) * int(j), r.y + 51, quiet, name, 1);
    for (0..rows) |j| {
        const n = d.v.matrix_page * rows + j;
        const i = P.route(n);
        const stripe = row(content, j, rows, 0);
        const mid = stripe.y + div(stripe.h, 2);
        const h = @min(41, stripe.h - 12);
        const y = mid - div(h, 2);
        const active = d.val(i) > 0;
        const hue: u32 = if (active) if (d.m.nearest(i + 2) < 0) copper else mint else quiet;
        g.rect(stripe.x, stripe.y, stripe.w, 1, seam);
        if (active) g.tint(stripe.x, stripe.y + 1, stripe.w, stripe.h - 1, hue, 9);
        g.center(.small, stripe.x + 15, mid, hue, print(&b, "{d:0>2}", .{n + 1}), 0);
        d.choice(box(first, y, unit, h), i, if (active) ivory else quiet);
        d.choice(box(first + unit + 11, y, unit, h), i + 1, hue);
        const at = first + 2 * (unit + 11);
        d.slider(box(at, y, unit - 31, h), i + 2, hue, false);
        g.center(.small, at + unit - 13, mid, hue, print(&b, "{d}", .{d.m.nearest(i + 2)}), 0);
        d.button(box(stripe.x + stripe.w - 35, y, 32, h), "X", copper, false, .clear_route, n);
    }
}

fn motion(d: Panel, a: Area) void {
    const g = d.g;
    const selected = d.v.motion_lane;
    const on_prob = d.v.motion_prob;
    const color = colors[selected];
    face(g, box(a.x, a.y, a.w, 45), color);
    title(g, a, color, "MOTION");
    d.button(box(a.x + 85, a.y + 8, 86, 28), "VALUE", mint, !on_prob, .prob, 0);
    d.button(box(a.x + 177, a.y + 8, 100, 28), "PROBABILITY", gold, on_prob, .prob, 1);
    const toolbar = a.x + a.w - 292;
    var buf: [64]u8 = undefined;
    g.center(.small, div(a.x + 277 + toolbar, 2), a.y + 22, legend, "DRAG A STEP   /   DOUBLE-CLICK TO RESET", 0);
    g.text(.small, toolbar + 2, a.y + 16, color, print(&buf, "LANE {c}", .{"ABCD"[selected]}));
    d.button(box(toolbar + 53, a.y + 8, 72, 28), "< ROT", color, false, .rotate, 0);
    d.button(box(toolbar + 131, a.y + 8, 72, 28), "ROT >", color, false, .rotate, 1);
    d.button(box(toolbar + 209, a.y + 8, 72, 28), "CLEAR", color, false, .reset, 0);
    const grid = box(a.x, a.y + 53, a.w, a.h - 53);
    for (0..4) |n| {
        const hue = colors[n];
        const i = P.motion(n);
        const r = row(grid, n, 4, 8);
        const live = d.v.display.steps[n].load(.monotonic);
        const length = d.val(i);
        const first = std.math.clamp(div(r.w, 4), 236, 310);
        face(g, r, hue);
        d.button(box(r.x + 8, r.y + 7, 37, 24), print(&buf, "{c}", .{"ABCD"[n]}), hue, n == selected, .lane, n);
        // Link to the first matrix assignment for this lane. If it has no
        // destination, open the first page so a new route can be set.
        const dest = for (0..P.slots) |idx| {
            if (d.val(P.route(idx)) == @as(usize, @backingInt(P.Source.motion_a)) + n) break idx;
        } else P.slots;
        const target = if (dest < P.slots) P.targets[d.val(P.route(dest) + 1)] else "Unassigned";
        g.text(.small, r.x + 56, r.y + 13, hue, if (dest < P.slots) print(&buf, "{s}   /   MOD {d:0>2}", .{ target, dest + 1 }) else target);
        d.hit(box(r.x + 50, r.y + 5, first - 55, 27), .assignment, if (dest < P.slots) dest / rows else 0);
        const controls = box(r.x + 4, r.y + 33, first - 8, r.h - 36);
        d.strip(controls, &.{ i, i + 1, i + 2 }, &.{ "LENGTH", "RATE", "CHANCE" }, hue);
        const steps = box(r.x + first + 5, r.y + 6, r.w - first - 14, r.h - 12);
        for (0..16) |j| {
            const q = col(steps, j, 16, 4);
            const current = d.v.display.count.load(.monotonic) != 0 and j == live;
            const valid = j < length and d.val(i + 1) > 0;
            const tone: u32 = if (current and valid) ivory else if (valid) hue else seam;
            const index = P.step(n, j) + @intFromBool(on_prob);
            const p = d.share(index);
            const graph = box(q.x + 2, q.y + 17, q.w - 4, q.h - 34);
            const fill = graph.y + graph.h - @as(i32, @intFromFloat(@round(f(graph.h) * p)));
            const base = graph.y + (if (on_prob) graph.h else div(graph.h, 2));
            g.rect(q.x, q.y, q.w, q.h, ink);
            g.center(.small, q.x + div(q.w, 2), q.y + 9, if (current) ivory else if (valid) legend else quiet, print(&buf, "{d:0>2}", .{j + 1}), 0);
            g.tint(graph.x, graph.y, graph.w, graph.h, tone, if (j % 4 == 0) 26 else 11);
            if (!on_prob) g.rect(graph.x, base, graph.w, 1, seam);
            g.tint(graph.x + 1, @min(fill, base), graph.w - 2, int(@abs(fill - base)), tone, 123);
            g.rect(graph.x, fill - 1, graph.w, 2, tone);
            g.center(.small, q.x + div(q.w, 2), q.y + q.h - 8, tone, print(&buf, "{d}", .{d.m.nearest(index)}), 0);
            if (current and valid) g.frame(q.x, q.y, q.w, q.h, ivory);
            d.hit(graph, .scrub, index);
            d.mark(box(q.x, q.y + q.h - 16, q.w, 16), index);
        }
    }
}

fn companionTrace(d: Panel, a: Area, n: usize) void {
    const i = P.pair(n);
    const wave = d.val(i);
    const shape = d.share(i + 3);
    var data: [129]f32 = undefined;
    for (&data, 0..) |*v, j| {
        const p = f(j) / f(data.len - 1);
        v.* = 0.5 + 0.41 * Ion.Card.pairPreview(wave, shape, p - @floor(p));
    }
    const hue = if (d.val(i + 4) == 0) quiet else mix(colors[n], ivory, 98);
    trace(d.g, a, hue, &data);
    d.hit(a, .scrub, i + 3);
}

fn cards(d: Panel, a: Area) void {
    for (0..4) |n| {
        const r = col(row(a, n / 2, 2, 8), n % 2, 2, 8);
        const hue = colors[n];
        const i = P.pair(n);
        const active = d.val(i + 4) > 0;
        face(d.g, r, hue);
        const leader = std.math.clamp(div(r.w, 4), 115, 185);
        var b: [32]u8 = undefined;
        title(d.g, r, hue, print(&b, "VCO {d}B", .{n + 1}));
        lamp(d.g, r.x + 72, r.y + 19, hue, active);
        d.g.text(.small, r.x + 12, r.y + 33, quiet, print(&b, "PAIRED TO {d}A", .{n + 1}));
        const head = box(r.x + leader + 7, r.y + 6, r.w - leader - 14, 46);
        for ([_]usize{ i, i + 5, i + 6 }, [_][]const u8{ "WAVE", "FOLLOW", "LOCAL VCF" }, 0..) |idx, label, j| {
            const c = col(head, j, 3, 10);
            d.g.center(.small, c.x + div(c.w, 2), c.y + 7, legend, label, 1);
            d.choice(box(c.x, c.y + 18, c.w, 25), idx, hue);
        }
        const body = box(r.x + 4, r.y + 57, r.w - 8, r.h - 62);
        const lead = row(body, 0, 2, 8);
        const rest = row(body, 1, 2, 8);
        companionTrace(d, box(r.x + 10, lead.y + 6, leader - 14, lead.h - 12), n);
        d.strip(box(r.x + leader, lead.y, r.w - leader - 4, lead.h), &.{ i + 1, i + 2, i + 3, i + 4, i + 15 }, &.{ "TUNE", "FINE", "SHAPE", "LEVEL", "VCA ENV" }, hue);
        d.g.rect(r.x + 10, rest.y - 5, r.w - 20, 1, seam);
        d.g.rect(rest.x + div(rest.w, 2), rest.y + 2, 1, rest.h - 6, seam);
        d.strip(col(rest, 0, 2, 4), &.{ i + 7, i + 8, i + 9, i + 10 }, &.{ "CUTOFF", "RES", "MORPH", "ENV" }, hue);
        d.strip(col(rest, 1, 2, 4), &.{ i + 11, i + 12, i + 13, i + 14 }, &.{ "ATTACK", "DECAY", "SUSTAIN", "RELEASE" }, mint);
    }
}

fn programs(d: Panel, a: Area, selected: ?usize) void {
    const g = d.g;
    for (Programs.names, 0..) |name, n| {
        const r = col(row(a, n / 4, 4, 8), n % 4, 4, 8);
        const hue = colors[n / 4];
        const on = selected == n;
        face(g, r, hue);
        if (on) {
            g.frame(r.x, r.y, r.w, r.h, hue);
            g.tint(r.x + 1, r.y + 1, r.w - 2, r.h - 2, hue, 25);
        }
        var buf: [14]u8 = undefined;
        g.text(.small, r.x + 15, r.y + 13, hue, print(&buf, "PROGRAM  {d:0>2}", .{n + 1}));
        lamp(g, r.x + r.w - 19, r.y + 19, hue, on);
        g.spaced(.value, r.x + 14, r.y + div(r.h, 2) - 10, if (on) hue else ivory, name, 2);
        g.text(.small, r.x + 15, r.y + r.h - 28, legend, style.fit(Programs.hints[n], style.small(r.w - 29)));
        d.hit(r, .program, n);
    }
}

pub fn compact(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
    const d = Panel.init(ui, s, m);
    const g = d.g;
    g.rect(x, y, width, 108, bed);
    const page = d.v.rack_page;
    d.button(box(x + 6, y + 4, 201, 22), "ION  P8    /    EXPAND", copper, true, .open, 0);
    const displays = box(x + 7, y + 33, 199, 42);
    for (0..4) |n| oscillator(d, col(displays, n, 4, 4), n, true);
    d.hit(displays, .open, 0);
    d.button(box(x + 6, y + 82, 42, 21), "<", copper, false, .rack_page, (page + pages - 1) % pages);
    d.button(box(x + 165, y + 82, 42, 21), ">", copper, false, .rack_page, (page + 1) % pages);
    var b: [24]u8 = undefined;
    g.center(.small, x + 106, y + 93, legend, print(&b, "PAGE {d} / {d}", .{ page + 1, pages }), 0);
    const start = per_page * page;
    for (start..@min(start + per_page, P.params.len)) |i| {
        const p = &P.params[i];
        if (p.hidden) continue;
        const a = box(x + 214 + 120 * int(i % 6), y + 2 + 54 * int((i - start) / 6), 117, 50);
        const hue = colors[(i / 6) % 4];
        g.rect(a.x, a.y, a.w, a.h, navy);
        if (p.labels != null) {
            g.center(.small, a.x + 58, a.y + 11, legend, p.name, 0);
            d.choice(box(a.x + 4, a.y + 21, 109, 25), i, hue);
        } else {
            Metal.dial(&ui.wave16_dials, g, a.x + 22, a.y + 24, 16, if (p.min < 0) m.shareAt(i, 0) else 0, d.share(i), hue, ui.turns(key(m, i)));
            var buf: [16]u8 = undefined;
            g.text(.small, a.x + 43, a.y + 9, legend, style.fit(p.name, 12));
            g.text(.small, a.x + 43, a.y + 26, hue, panel.valueOf(m, i, &buf));
            d.mark(a, i);
        }
    }
}

// A slanted four-stripe badge and stamped lettering on the left cheek.
fn header(d: Panel, selected: ?usize) void {
    const g = d.g;
    face(g, box(4, 2, g.w - 8, 53), copper);
    for (colors, 0..) |hue, j| {
        const x = 18 + f(j) * 7;
        line(g, x, 38, x + 9, 17, 4.5, hue, 1);
    }
    g.spaced(.value, 61, 13, ivory, "ION", 5);
    g.spaced(.value, 102, 13, copper, "P8", 4);
    g.spaced(.small, 61, 31, quiet, "4 x 2 / 8 OSC", 0);
    const end = g.w - 89;
    d.button(box(end, 11, 74, 34), "RACK  X", copper, false, .close, 0);
    if (g.w < 1000 or g.h < 640) return;
    const tabs_w = std.math.clamp(div(g.w, 2), 500, 740);
    const tabs = box(end - tabs_w - 11, 11, tabs_w, 34);
    const ids = [_]usize{ 0, 6, 1, 2, 3, 4 };
    for ([_][]const u8{ "SYNTH", "CARDS", "CIRCUIT+FX", "ENVELOPES", "MATRIX", "MOTION" }, ids, 0..) |name, page, j| d.button(col(tabs, j, ids.len, 7), name, copper, d.v.page == page, .page, page);
    const bank_w = std.math.clamp(tabs.x - 174, 226, 385);
    const start = div(145 + tabs.x - bank_w, 2);
    if (selected) |idx| d.v.program = idx;
    const program = d.v.program;
    const count = Programs.names.len;
    d.button(box(start, 11, 33, 34), "<", mint, false, .program, (program + count - 1) % count);
    d.button(box(start + bank_w - 33, 11, 33, 34), ">", mint, false, .program, (program + 1) % count);
    const display = box(start + 40, 11, bank_w - 80, 34);
    glass(g, display, mint);
    var buf: [24]u8 = undefined;
    g.text(.small, display.x + 10, 22, mint, if (selected) |j| print(&buf, "{d:0>2}", .{j + 1}) else "--");
    g.litCenter(.small, display.x + div(display.w, 2), 28, mint, if (selected) |j| Programs.names[j] else "Custom");
    g.center(.small, display.x + display.w - 10, 28, mint, if (d.v.page == 5) "^" else "▾", 0);
    d.hit(display, .library, 0);
}
fn footer(d: Panel) void {
    const g = d.g;
    const y = g.h - 72;
    face(g, box(4, y - 3, g.w - 8, 72), mint);
    const left = 146;
    const right = g.w - 225;
    const notes = [_]usize{ 0, 2, 4, 5, 7, 9, 11 };
    const count: usize = if (g.w >= 1230) 35 else 28;
    const white = div(right - left, int(count));
    const start = left + div(right - left - int(count) * white, 2);
    const lit = &d.v.display;
    var buf: [32]u8 = undefined;
    g.center(.small, 76, y + 14, ivory, print(&buf, "{d} / {d}  VOICES", .{ lit.count.load(.monotonic), d.val(ix(.voices)) }), 1);
    d.button(box(19, y + 27, 114, 30), if (d.ui.keys.on) "KEYS   ON" else "KEYS   OFF", mint, d.ui.keys.on, .keyboard, 0);
    var held: [128]bool = @splat(false);
    for (&lit.notes) |*atom| {
        const n = atom.load(.monotonic);
        if (n < 128) held[n] = true;
    }
    g.rect(start - 2, y + 1, white * int(count) + 3, 63, ink);
    for (0..2) |black| for (0..count) |j| {
        if (black != 0 and (j % 7 == 2 or j % 7 == 6)) continue;
        const n = 36 + (j / 7) * 12 + notes[j % 7] + black;
        const x = start + int(j) * white + if (black == 1) div(white * 2, 3) else 0;
        const w = if (black == 1) div(white * 2, 3) else white - 1;
        const h: i32 = if (black == 1) 34 else 59;
        const on = held[n] or d.ui.roll.held == @as(u7, @intCast(n));
        const top: u32 = if (on) mint else if (black == 1) 0x314352 else 0xeee6d7;
        const bottom: u32 = if (on) 0x309880 else if (black == 1) 0x090f14 else 0xa6a59e;
        if (black != 0) g.rect(x - 1, y + 4, w + 2, h + 2, ink);
        g.rect(x, y + 3, w, h, top);
        g.rect(x, y + 3, w, 3, bottom);
        g.tint(x, y + 6, w, 6, ink, 40);
        g.rect(x, y + 3, 1, h, bottom);
        g.rect(x + 1, y + 7, 1, h - 9, if (black == 0) ivory else 0x657887);
        g.rect(x, y + h - 3, w, 6, bottom);
        g.rect(x + 1, y + h - 4, w - 2, 1, if (black == 0) ivory else 0x536777);
        if (black != 0) g.tint(x + 2, y + 11, w - 4, h - 17, ink, 124);
        if (n % 12 == 0) g.center(.small, x + div(w, 2), y + 49, bed, print(&buf, "C{d}", .{n / 12 - 1}), 0);
        d.hit(box(x, y + 3, w, h), .note, n);
    };
    d.strip(box(right + 4, y, 213, 67), &.{ ix(.macro1), ix(.macro2), ix(.volume) }, &.{ "MACRO 1", "MACRO 2", "VOLUME" }, mint);
}
pub fn draw(ui: *Ui, s: *const Session, m: *const Module) void {
    const d = Panel.init(ui, s, m);
    const g = d.g;
    g.ink = null;
    g.rect(0, 0, g.w, g.h, ink);
    const selected = Programs.match(m);
    header(d, selected);
    if (g.w < 1000 or g.h < 640) {
        g.center(.body, div(g.w, 2), div(g.h, 2), ivory, "Enlarge the editor to 1000 x 640.", 0);
        return;
    }
    for ([_]i32{ 4, g.w - 17 }) |edge| {
        g.rect(edge, 58, 13, g.h - 136, 0x1b3347);
        g.rect(edge + 1, 58, 1, g.h - 136, 0x507089);
        g.rect(edge + 9, 58, 4, g.h - 136, 0x0d1a27);
        for ([_]i32{ 69, div(g.h, 2), g.h - 91 }) |y| Metal.screw(g, edge + 6, y);
    }
    const a = box(22, 63, g.w - 44, g.h - 146);
    switch (d.v.page) {
        1 => circuits(d, a),
        2 => contours(d, a),
        3 => matrix(d, a),
        4 => motion(d, a),
        5 => programs(d, a, selected),
        6 => cards(d, a),
        else => synth(d, a),
    }
    footer(d);
}

test "Ion P8 rack opens the full panel, oscillator scrub, envelopes and factory programs at minimum size" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const eq = std.testing.expectEqual;
    t.ui.screen.resize(1000, 640);
    t.ui.low = false;
    t.ui.view = .rack;
    const m = try t.s.loose(0, .{ .kind = .ion_p8 }, 2);
    Ui.rack.reveal(t.ui, t.s, m.id);
    try t.click(action(m, .open, 0));
    try eq(m.id, t.ui.ion_p8.?);
    const i = P.osc(3) + 3;
    const scrub = action(m, .scrub, i);
    const at = try t.spot(scrub);
    t.drag(at, .{ at[0], at[1] - 400 });
    try eq(100, m.get(i));
    try t.press(scrub, 2);
    try eq(m.begins(i), m.get(i));
    try t.click(action(m, .page, 6));
    const other = P.pair(3);
    _ = try t.spot(.{ .choice = .{ .setting = key(m, other + 6), .by = 1 } });
    _ = try t.spot(.{ .knob = key(m, other + 14) });
    const level = try t.spot(.{ .knob = key(m, other + 4) });
    t.drag(level, .{ level[0], level[1] - 400 });
    try eq(100, m.get(other + 4));
    try t.click(action(m, .page, 0));
    _ = try t.spot(action(m, .scrub, other + 3));
    try t.click(action(m, .env, 3));
    _ = try t.spot(.{ .knob = key(m, P.env(3) + 1) });
    try t.click(action(m, .page, 1));
    _ = try t.spot(.{ .knob = key(m, ix(.drift)) });
    try t.click(action(m, .page, 2));
    _ = try t.spot(.{ .choice = .{ .setting = key(m, P.env(3) + 7), .by = 1 } });
    try t.click(action(m, .library, 0));
    try t.click(action(m, .program, 9));
    try eq(9, Programs.match(m).?);
    try eq(0, m.state.ion_p8.page);
    try t.click(action(m, .close, 0));
    try std.testing.expect(t.ui.ion_p8 == null);
    Ui.rack.reveal(t.ui, t.s, m.id);
    try t.click(action(m, .rack_page, 1));
    try eq(1, m.state.ion_p8.rack_page);
}

test "Ion P8 last matrix route and motion step are reachable and rotations keep probability with value" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const eq = std.testing.expectEqual;
    t.ui.screen.resize(1440, 900);
    const m = try t.s.load(0, .{ .kind = .ion_p8 }, null);
    t.ui.ion_p8 = m.id;
    try t.click(action(m, .page, 3));
    try t.click(action(m, .routes, 7));
    const i = P.route(63);
    try t.click(.{ .choice = .{ .setting = key(m, i), .by = 1 } });
    try eq(1, m.get(i));
    const dial = try t.spot(.{ .knob = key(m, i + 2) });
    t.drag(dial, .{ dial[0] + 500, dial[1] });
    try eq(100, m.get(i + 2));
    try t.click(action(m, .clear_route, 63));
    try eq(0, m.get(i));
    try eq(0, m.get(i + 2));
    try t.click(action(m, .page, 4));
    const last = P.step(3, 15);
    const a = try t.spot(action(m, .scrub, last));
    t.drag(a, .{ a[0], a[1] - 400 });
    try eq(100, m.get(last));
    try eq(3, m.state.ion_p8.motion_lane);
    try t.click(action(m, .prob, 1));
    const b = try t.spot(action(m, .scrub, last + 1));
    t.drag(b, .{ b[0], b[1] + 400 });
    try eq(0, m.get(last + 1));
    try t.click(action(m, .rotate, 1));
    try eq(100, m.get(P.step(3, 0)));
    try eq(0, m.get(P.step(3, 0) + 1));
    try t.click(action(m, .reset, 0));
    try eq(0, m.get(P.step(3, 0)));
    try eq(100, m.get(P.step(3, 0) + 1));
}

test "Ion P8 every control including both oscillator banks, 64 routes and motion probabilities fits at 1000 x 640" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const m = try t.s.load(0, .{ .kind = .ion_p8 }, null);
    const v = m.state.ion_p8;
    t.ui.ion_p8 = m.id;
    const g = &t.ui.screen;
    g.resize(1000, 640);
    g.write(true);
    var seen: [P.count]bool = @splat(false);
    for (0..7) |page| {
        v.page = page;
        const count: usize = switch (page) {
            3 => P.slots / rows,
            4 => 2,
            else => 1,
        };
        for (0..count) |k| {
            v.motion_prob = k != 0;
            v.matrix_page = k;
            t.ui.draw(t.s);
            for (t.ui.hits[0..t.ui.count]) |entry| {
                const a = entry.at;
                try std.testing.expect(a.x >= 0 and a.y >= 0 and a.x + a.w <= g.w and a.y + a.h <= g.h);
                const i = switch (entry.action) {
                    .knob => |ctrl| ctrl.index,
                    .choice => |ctrl| ctrl.setting.index,
                    .ion_p8 => |op| if (op.what == .scrub) op.value else continue,
                    else => continue,
                };
                const top = t.ui.over(a.x + div(a.w, 2), a.y + div(a.h, 2)) orelse return error.NotOnScreen;
                if (std.meta.eql(top.action, entry.action)) seen[i] = true;
            }
        }
    }
    for (seen, 0..) |found, i| if (!found) {
        std.debug.print("Ion P8 control missing {s}\n", .{P.params[i].name});
        return error.NotOnScreen;
    };
}
