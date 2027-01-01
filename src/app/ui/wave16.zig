//! The rack and expanded editor drive the same automation addresses.
//! Read-only previews use immutable UI tables, never the audio thread's scratch.
const std = @import("std");
const Module = @import("../../rack/module.zig");
const Wave = Module.Wave16;
const Metal = @import("wave16_metal.zig");
pub const Dials = Metal.Cache;
const banks = [_][]const u8{ "01   CORE", "02   STRIKE", "03   SWELL" };
const per_bank = 12;
const P = Wave.P;
const Table = Wave.Table;
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const Area = style.Area;
const print = style.print;
const ix = P.ix;
const pi = std.math.pi;

pub const width = 940;
pub const per_page = 12;
const pages = (P.count + per_page - 1) / per_page;
const ink = 0x06080c;
const deck = 0x19191e;
const cap = 0x232329;
const line = 0x37373f;
const label = 0xd9dde1;
const dim = 0xa0a7b2;
const bright = 0xfffbf4;
const red = 0xff4254;
const amber = 0xff943e;
const yellow = 0xffd05b;
const pink = 0xff518f;

pub const Load = struct { id: u32, lane: usize };
const Op = enum { open, close, rack_page, page, program, mode, env, routes, note, file, norm, scrub, clear, presets, keyboard, bank };
pub const Action = struct { id: u32, what: Op, value: usize = 0 };
fn int(x: anytype) i32 {
    return @intCast(x);
}
fn f(x: anytype) f32 {
    return @floatFromInt(x);
}
fn div(a: i32, b: i32) i32 {
    return @divTrunc(a, b);
}
fn round(x: f32) i32 {
    return @intFromFloat(@round(x));
}
fn shade(a: u32, b: u32, t: f32) u32 {
    return Screen.mix(a, b, @intFromFloat(std.math.clamp(t, 0, 1) * 255), 255);
}
fn accent(lane: usize) u32 {
    return if (lane == 0) amber else pink;
}
fn action(m: *const Module, what: Op, value: usize) Ui.Action {
    return .{ .wave16 = .{ .id = m.id, .what = what, .value = value } };
}
fn key(m: *const Module, i: usize) Ui.Setting {
    return .{ .id = m.id, .index = i };
}

pub fn close(ui: *Ui, s: *Session) void {
    ui.letGo(s);
    ui.wave16 = null;
    ui.count = 0;
    ui.draw(s);
}
pub fn load(ui: *Ui, s: *Session, request: Load, path: []const u8) !void {
    if (ui.view_locked or request.lane > 1) return error.Locked;
    const m = s.patch.find(request.id) orelse return error.Gone;
    if (m.state != .wave16) return error.Gone;
    const v = m.state.wave16;
    const bytes = try std.Io.Dir.cwd().readFileAlloc(ui.io orelse return error.NoFile, path, m.alloc, .limited(32 * 1024 * 1024));
    defer m.alloc.free(bytes);
    try s.history.mark(s);
    try v.user.load(m.alloc, request.lane, std.fs.path.stem(path), bytes, v.norm);
    m.set(7 * request.lane, Wave.Bank.names.len - 1);
    ui.status = if (request.lane == 0) "WAV loaded on A" else "WAV loaded on B";
    ui.mark(s);
    ui.draw(s);
}
pub fn press(ui: *Ui, s: *Session, a: Action, area: Area, x: i32, y: i32, twice: bool) void {
    const m = s.patch.find(a.id) orelse return;
    if (m.state != .wave16) return;
    const v = m.state.wave16;
    const n = a.value;
    if (ui.view_locked or ui.map.on) switch (a.what) {
        .program, .file, .clear => return,
        else => {},
    };
    switch (a.what) {
        .open => {
            if (ui.map.on or ui.view_locked) return;
            if (s.stripOf(m.id)) |track| ui.select(s, track);
            ui.wave16 = m.id;
            ui.focus = .{ .device = m.id };
            v.page = 0;
        },
        .close => return close(ui, s),
        .keyboard => ui.command(s, .keyboard),
        .page => v.page = n,
        .rack_page => v.rack_page = n % pages,
        .presets => {
            v.program_bank = v.program / per_bank;
            v.page = if (v.page == 2) 0 else 2;
        },
        .bank => v.program_bank = n % banks.len,
        .program => {
            if (n >= Wave.Patches.names.len) return;
            s.history.mark(s) catch |e| return ui.say(e);
            Wave.Patches.load(m, n);
            v.program = n;
            if (v.page == 2) v.page = 0;
            s.balance();
            ui.mark(s);
        },
        .env => v.mod_env = n == 1,
        .routes => v.matrix_page = n % 4,
        .mode => v.view[n] = (v.view[n] + 1) % 3,
        .norm => v.norm = switch (v.norm) {
            .none => .peak,
            .peak => .rms,
            .rms => .none,
        },
        .file => ui.wants = .{ .wavetable = .{ .id = m.id, .lane = n } },
        .note => {
            if (s.stripOf(m.id)) |owner| if (owner != s.open.strip) ui.select(s, owner);
            Ui.notes.hold(ui, s, @intCast(n), 102);
            ui.drag = .widget_preview;
        },
        .clear => {
            const i = P.route(n);
            s.history.mark(s) catch |e| return ui.say(e);
            m.set(i, 0);
            m.set(i + 1, 0);
            m.set(i + 2, 0);
            ui.mark(s);
        },
        .scrub => {
            const i = n * 7 + 1;
            const k = key(m, i);
            ui.turn(.{ .setting = k }, m.shareAt(i, m.baseValue(i)), x, y, f(area.h));
            Ui.Automation.touch(ui, s, Ui.knobOf(k));
            if (twice) ui.dial(s, m.shareAt(i, f(m.begins(i)))) else ui.dial(s, std.math.clamp(f(area.y + area.h - y) / f(area.h), 0, 1));
        },
    }
    ui.draw(s);
}

// Text and layout use points. The continuous drawing API takes physical pixels.
const scale = Screen.scale;
fn pxline(g: *Screen, x: f32, y: f32, x1: f32, y1: f32, w: f32, c: u32) void {
    g.line(x * scale, y * scale, x1 * scale, y1 * scale, w * scale, c);
}
fn pxstroke(g: *Screen, x: f32, y: f32, x1: f32, y1: f32, w: f32, c: u32, a: f32, ends: bool) void {
    g.stroke(x * scale, y * scale, x1 * scale, y1 * scale, w * scale, c, a, ends);
}
fn pxdisc(g: *Screen, x: f32, y: f32, r: f32, c: u32, a: f32) void {
    g.disc(x * scale, y * scale, r * scale, c, a);
}
fn pxglow(g: *Screen, x: f32, y: f32, r: f32, c: u32, a: f32) void {
    g.glow(x * scale, y * scale, r * scale, c, a);
}

const Draw = struct {
    ui: *Ui,
    s: *const Session,
    m: *const Module,
    v: *Wave,
    g: *Screen,
    fn init(ui: *Ui, s: *const Session, m: *const Module) Draw {
        return .{ .ui = ui, .s = s, .m = m, .v = m.state.wave16, .g = &ui.screen };
    }
    fn val(d: Draw, i: usize) usize {
        return @intCast(d.m.nearest(i));
    }
    fn fraction(d: Draw, i: usize) f32 {
        return d.m.shareAt(i, d.m.heard(i));
    }
    fn act(d: Draw, x: i32, y: i32, w: i32, h: i32, what: Op, n: usize) void {
        d.ui.hit(x, y, w, h, action(d.m, what, n));
    }
    fn btn(d: Draw, x: i32, y: i32, w: i32, h: i32, txt: []const u8, color: u32, on: bool, what: Op, n: usize) void {
        Metal.button(d.g, x, y, w, h, color, on);
        d.g.center(.small, x + div(w, 2), y + div(h, 2), if (on) color else label, txt, 0);
        d.act(x, y, w, h, what, n);
    }
    fn choice(d: Draw, i: usize, x: i32, y: i32, w: i32, h: i32, color: u32, txt: ?[]const u8) void {
        const g = d.g;
        Metal.bezel(g, x, y, w, h);
        g.rect(x, y, w, h, ink);
        g.tint(x, y, w, div(h, 2), 0x98a0b5, 13);
        const half = div(w, 2);
        var b: [16]u8 = undefined;
        g.center(.small, x + half, y + div(h, 2), color, style.fit(txt orelse panel.valueOf(d.m, i, &b), style.small(w - 32)), 0);
        g.center(.body, x + 10, y + div(h, 2), dim, "<", 0);
        g.center(.body, x + w - 10, y + div(h, 2), dim, ">", 0);
        d.ui.hit(x, y, half, h, .{ .choice = .{ .setting = key(d.m, i), .by = -1 } });
        d.ui.hit(x + half, y, w - half, h, .{ .choice = .{ .setting = key(d.m, i), .by = 1 } });
        panel.dot(d.ui, d.s, d.m, i, x + w - 5, y + 5);
    }
    fn knob(d: Draw, i: usize, x: i32, y: i32, w: i32, h: i32, name: []const u8, color: u32) void {
        const g = d.g;
        const cx = x + div(w, 2);
        const cy = y + div(h, 2);
        const k = key(d.m, i);
        const hot = d.ui.turns(k);
        const value = d.fraction(i);
        const spec = P.params[i];
        const zero = if (spec.min < 0) d.m.shareAt(i, 0) else 0;
        const radius = std.math.clamp(@min(div(h - 36, 2), div(w - 12, 2)), 11, 32);
        g.center(.small, cx, y + 9, if (hot) bright else label, name, 1);
        const tint = if (hot) bright else color;
        Metal.dial(&d.ui.wave16_dials, g, cx, cy, radius, zero, value, color, hot);
        var b: [16]u8 = undefined;
        var buf: [32]u8 = undefined;
        const text = switch (@as(P.Id, @fromBackingInt(@intCast(i)))) {
            .pos_a, .pos_b => print(&buf, "{d:.1}%", .{value * 100}),
            .cutoff => print(&buf, "{d} Hz", .{d.val(i)}),
            .tune_a, .tune_b, .bend => print(&buf, "{d} st", .{d.m.nearest(i)}),
            .fine_a, .fine_b, .detune => print(&buf, "{d} ct", .{d.m.nearest(i)}),
            .attack, .decay, .release, .mod_attack, .mod_decay, .mod_release => print(&buf, "{d} ms", .{d.val(i)}),
            .level_a, .level_b, .spread, .sustain, .mod_sustain, .volume, .velocity, .noise, .sub, .depth, .drive, .resonance => print(&buf, "{d}%", .{d.val(i)}),
            else => panel.valueOf(d.m, i, &b),
        };
        g.center(.small, cx, y + h - 9, tint, text, 0);
        panel.dot(d.ui, d.s, d.m, i, x + w - 5, y + 6);
        d.ui.hit(x, y, w, h, .{ .knob = k });
    }

    fn chart(d: Draw, x: i32, y: i32, w: i32, h: i32, color: u32) void {
        const g = d.g;
        if (w >= 130 and h >= 30) Metal.bezel(g, x, y, w, h);
        g.rect(x, y, w, h, ink);
        for (0..20) |i| g.rect(x, y + div(int(i) * h, 20), w, div((int(i) + 1) * h, 20) - div(int(i) * h, 20), shade(ink, color, 0.014 + 0.032 * f(i) / 20));
        for (1..16) |i| g.rect(x + div(w * int(i), 16), y, 1, h, if (i % 4 == 0) 0x1d2027 else 0x11141a);
        for (1..8) |i| g.rect(x, y + div(h * int(i), 8), w, 1, if (i == 4) 0x2b2c34 else 0x16171d);
    }
    fn surface(d: Draw, lane: usize, area: Area, small: bool) void {
        const g = d.g;
        const base = 7 * lane;
        const t = d.v.preview(lane, d.val(base));
        const active = d.v.display.count.load(.monotonic) > 0;
        const pos = if (active) d.v.display.pos[lane].load(.monotonic) else d.fraction(base + 1);
        const mode: Table.Warp = @fromBackingInt(@intCast(d.val(base + 5)));
        const amount = if (active) d.v.display.warp[lane].load(.monotonic) else d.m.heard(base + 6) * 0.01;
        const hue = accent(lane);
        const top: u32 = if (lane == 0) yellow else 0xff8dc2;
        const x = area.x;
        const y = area.y;
        const w = area.w;
        const h = area.h;
        const view = if (small) 0 else d.v.view[lane];
        d.chart(x, y, w, h, hue);
        const window = g.window;
        defer g.window = window;
        if (!g.intersect(x, y, w, h)) return;
        if (!small) {
            // Glass inset, with two oblique softbox reflections.
            for ([_]f32{ 0.20, 0.82 }) |edge| {
                const dx = f(w) * edge;
                for (0..18) |i| {
                    const left = f(x) + dx + f(w) * f(i) / 240;
                    pxstroke(g, left, f(y - 1), left - 0.43 * f(h), f(y + h + 1), f(w) / 205, 0xb1cced, 0.045 * (1 - f(i) / 18), false);
                }
            }
            g.tint(x, y, w, 1, 0xa9bfd5, 96);
            g.tint(x, y + h - 1, w, 1, 0x667684, 90);
        }
        var cycle: Table.Frame = undefined;
        var scratch: Table.Scratch = undefined;
        // Compact rack previews show the source frames without running an inverse FFT.
        if (!small) t.warp(&cycle, &scratch, pos, mode, amount, 0, d.m.rate);
        if (view == 2) {
            const cols = 64;
            for (0..cols) |k| {
                const ang = std.math.tau * f(k + 1) / 2048;
                const cs = @cos(ang);
                const sn = @sin(ang);
                var co: f32 = 1;
                var si: f32 = 0;
                var re: f32 = 0;
                var im: f32 = 0;
                for (&cycle) |v| {
                    re += v * co;
                    im += v * si;
                    const n = cs * co - sn * si;
                    si = si * cs + co * sn;
                    co = n;
                }
                const amp = std.math.clamp((@log2(@max(0.00001, @sqrt(re * re + im * im) / 1024)) + 11) / 11, 0, 1);
                const height = round(amp * f(h - 36));
                const left = x + 6 + div(int(k) * (w - 12), cols);
                const right = x + 6 + div(int(k + 1) * (w - 12), cols);
                g.rect(left, y + h - 7 - height, right - left - 2, height, shade(hue, top, amp));
                g.rect(left, y + h - 9 - height, right - left - 2, 1, bright);
            }
        } else {
            const layers: usize = if (view == 0 and t.count() > 1) if (small) 10 else 25 else 0;
            // Reserve the readout above the waveform. All slices project onto
            // the same centered axis, including the single-cycle view.
            const plot_y = y + @as(i32, if (small) 2 else 21);
            const plot_h = h - (plot_y - y) - @as(i32, if (small) 2 else 6);
            const margin: i32 = if (small) 7 else 15;
            const depth = if (layers > 0) f(plot_h) * 0.43 else 0;
            const slope = if (layers > 0) f(w - 2 * margin) * 0.18 else 0;
            const span = f(w - 2 * margin) - slope;
            const mid = f(plot_y) + f(plot_h) * 0.5;
            if (!g.intersect(x + 1, plot_y, w - 2, plot_h)) return;
            const steps: usize = if (small) 80 else @intCast(@min(w, 640));
            const segments = @min(160, steps);
            var prev: [161]f32 = undefined;
            var prev_left: f32 = 0;
            var prev_span: f32 = 0;
            const mesh = layers > 0 and !small;
            for (0..layers + 1) |z| {
                const selected = z == layers;
                const a = if (selected) pos else 1 - f(z) / f(layers - 1);
                const left = f(x + margin) + a * slope;
                const length = span;
                const center = mid + depth * (0.5 - a);
                const gain = f(plot_h) * (if (layers > 0) @as(f32, 0.176) else 0.37);
                const color = shade(hue, top, a);
                const front = mesh and z + 1 == layers;
                var lx = left;
                var ly = center;
                const n = if (selected) steps else segments;
                for (0..n + 1) |k| {
                    const phase: u32 = if (k == n) 0 else @intCast((@as(u64, k) << 32) / n);
                    const sample = if (selected and !small) Table.read(&cycle, phase) else t.sample(a, 0, phase);
                    const u = f(k) / f(n);
                    const sx = left + length * u;
                    const sy = center - gain * std.math.clamp(sample, -1.18, 1.18);
                    if (mesh and !selected) {
                        // Join samples on adjacent frames so the mesh follows the actual surface.
                        if (z > 0 and k % 8 == 0) {
                            const edge = k == 0 or k == n;
                            pxstroke(g, prev_left + prev_span * u, prev[k], sx, sy, if (edge) 1.4 else 0.65, if (edge) color else 0xc2d3e3, if (edge) 0.86 else 0.22, true);
                        }
                        prev[k] = sy;
                    }
                    if (k != 0 and !front) {
                        if (selected) {
                            pxstroke(g, lx, ly + 1.8, sx, sy + 1.8, 3.4, 0x060608, 0.84, true);
                            pxstroke(g, lx, ly, sx, sy, 7, color, 0.15, true);
                            pxline(g, lx, ly, sx, sy, 2.4, color);
                            pxline(g, lx, ly, sx, sy, 0.85, shade(color, bright, 0.45));
                        } else {
                            const fade = 0.16 + 0.44 * (1 - @abs(pos - a));
                            const rim = z == 0;
                            pxstroke(g, lx, ly, sx, sy, if (rim) 1.45 else 0.87, if (rim) color else shade(red, color, 0.35 + 0.65 * a), if (rim) 0.96 else fade, true);
                        }
                    }
                    lx = sx;
                    ly = sy;
                }
                if (front) {
                    // Composite one continuous strip at a time. A whole bevel
                    // painted on every segment would cover the preceding one.
                    const lip = @min(f(h) * 0.043, 9);
                    const widths = [_]f32{ lip, lip * 0.61, 0.75, 1.35 };
                    const heights = [_]f32{ lip * 0.55, lip * 0.43, lip, 0 };
                    for (widths, heights, 0..) |thickness, offset, pass| {
                        for (1..n + 1) |k| {
                            const u = f(k) / f(n);
                            const x0 = left + length * f(k - 1) / f(n);
                            const x1 = left + length * u;
                            const gloss = 0.5 + 0.5 * @cos(27 * u);
                            const material: u32 = switch (pass) {
                                0 => 0x040507,
                                1 => shade(0x101215, 0x57616e, gloss),
                                2 => shade(0x454a54, 0xb3bdcc, gloss),
                                else => color,
                            };
                            pxline(g, x0, prev[k - 1] + offset, x1, prev[k] + offset, thickness, material);
                        }
                    }
                }
                prev_left = left;
                prev_span = length;
                if (selected) {
                    pxdisc(g, lx, ly, 2.5, bright, 1);
                    pxglow(g, lx, ly, 9, hue, 0.67);
                }
            }
        }
        if (!small) {
            g.window = window;
            var buf: [48]u8 = undefined;
            const frame: usize = @intCast(1 + round(pos * f(t.count() - 1)));
            g.text(.small, x + 10, y + 7, hue, print(&buf, "FRAME {d:0>2} / {d:0>2}", .{ frame, t.count() }));
            g.text(.small, x + w - 69, y + 7, dim, if (view == 0) "3D STACK" else if (view == 1) "2D CYCLE" else "PARTIALS");
            d.act(x, y, w, h, .scrub, lane);
        }
    }
};

pub fn compact(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
    const d = Draw.init(ui, s, m);
    const g = d.g;
    g.rect(x, y, width, 108, ink);
    d.btn(x + 5, y + 4, 204, 23, "WAVE 16   /   EXPAND", red, true, .open, 0);
    for (0..2) |j| d.surface(j, .{ .x = x + 5 + int(j) * 104, .y = y + 30, .w = 100, .h = 49 }, true);
    d.act(x + 5, y + 28, 204, 51, .open, 0);
    const page = d.v.rack_page;
    d.btn(x + 5, y + 82, 42, 22, "<", red, false, .rack_page, (page + pages - 1) % pages);
    d.btn(x + 167, y + 82, 42, 22, ">", red, false, .rack_page, (page + 1) % pages);
    var buf: [24]u8 = undefined;
    g.center(.small, x + 107, y + 93, label, print(&buf, "PAGE {d} / {d}", .{ page + 1, pages }), 0);
    const start = page * per_page;
    for (start..@min(P.count, start + per_page)) |i| {
        const left = x + 214 + 120 * int(i % 6);
        const a = y + 2 + 54 * int((i - start) / 6);
        const p = P.params[i];
        const hue: u32 = if (i < 7) amber else if (i < 14) pink else red;
        g.rect(left, a, 117, 50, deck);
        if (p.labels != null) {
            g.center(.small, left + 58, a + 11, label, p.name, 0);
            d.choice(i, left + 3, a + 21, 111, 26, hue, null);
        } else {
            var b: [16]u8 = undefined;
            Metal.dial(&ui.wave16_dials, g, left + 23, a + 24, 16, if (p.min < 0) m.shareAt(i, 0) else 0, d.fraction(i), hue, ui.turns(key(m, i)));
            g.text(.small, left + 44, a + 9, label, p.name);
            g.text(.small, left + 44, a + 26, hue, panel.valueOf(m, i, &b));
            d.ui.hit(left, a, 117, 50, .{ .knob = key(m, i) });
            panel.dot(ui, s, m, i, left + 110, a + 7);
        }
    }
}

fn card(d: Draw, a: Area, hue: u32) void {
    Metal.plate(d.g, a.x, a.y, a.w, a.h, hue);
}
fn controls(d: Draw, a: Area, ids: []const P.Id, names: []const []const u8, hue: u32) void {
    for (ids, names, 0..) |id, name, i| {
        const x = div(a.w * int(i), int(ids.len));
        const end = div(a.w * int(i + 1), int(ids.len));
        d.knob(ix(id), a.x + x, a.y, end - x, a.h, name, hue);
    }
}
fn osc(d: Draw, lane: usize, a: Area) void {
    const hue = accent(lane);
    const x = a.x + 9;
    const y = a.y + 9;
    const w = a.w - 18;
    const i = lane * 7;
    card(d, a, hue);
    Metal.bezel(d.g, x, y, 29, 28);
    d.g.rect(x, y, 29, 28, shade(ink, hue, 0.18));
    d.g.frame(x, y, 29, 28, hue);
    d.g.center(.value, x + 14, y + 14, hue, if (lane == 0) "A" else "B", 0);
    const title = d.v.user.name(lane);
    const custom = if (d.val(i) == Wave.Bank.names.len - 1) if (title.len > 0) title else "User (empty)" else null;
    const warp_w = std.math.clamp(div(w, 4), 102, 154);
    d.choice(i, x + 36, y, w - 172 - warp_w, 28, bright, custom);
    d.choice(i + 5, x + w - warp_w - 130, y, warp_w, 28, hue, null);
    d.btn(x + w - 124, y, 70, 28, "LOAD WAV", hue, false, .file, lane);
    d.btn(x + w - 48, y, 48, 28, "VIEW", hue, d.v.view[lane] != 0, .mode, lane);
    const k = std.math.clamp(div(a.h * 27, 100), 66, 98);
    d.surface(lane, .{ .x = x, .y = y + 35, .w = w, .h = a.h - k - 56 }, false);
    const names = [_][]const u8{ "FRAME", "TUNE", "FINE", "WARP", "LEVEL" };
    for ([_]usize{ 1, 2, 3, 6, 4 }, names, 0..) |n, name, j| {
        d.knob(i + n, x + div(int(j) * w, 5), a.y + a.h - k - 5, div(w, 5), k, name, hue);
    }
}

fn curve(d: Draw, a: Area, hue: u32, data: []const f32) void {
    d.chart(a.x, a.y, a.w, a.h, hue);
    var lx = f(a.x);
    var ly = f(a.y);
    for (data, 0..) |v, j| {
        const x = f(a.x + 3) + f(a.w - 6) * f(j) / f(data.len - 1);
        const y = f(a.y + a.h - 4) - f(a.h - 8) * std.math.clamp(v, 0, 1);
        if (j != 0) {
            pxstroke(d.g, lx, ly, x, y, 6, hue, 0.13, true);
            pxline(d.g, lx, ly, x, y, 1.8, hue);
        }
        lx = x;
        ly = y;
    }
}
fn filter(d: Draw, a: Area, k: i32) void {
    card(d, a, red);
    d.g.spaced(.small, a.x + 12, a.y + 16, bright, "FILTER", 2);
    d.choice(ix(.filter), a.x + a.w - 153, a.y + 9, 144, 26, red, null);
    const plot = Area{ .x = a.x + 9, .y = a.y + 42, .w = a.w - 18, .h = a.h - k - 54 };
    var data: [256]f32 = undefined;
    const cut = d.fraction(ix(.cutoff));
    const q = 2 - 1.94 * d.fraction(ix(.resonance));
    for (&data, 0..) |*v, j| {
        const r = @exp2((f(j) / 255 - cut) * 9.966);
        const num: f32 = switch (d.val(ix(.filter))) {
            0 => 1,
            1 => r,
            2 => r * r,
            3 => @abs(1 - r * r),
            else => {
                v.* = 0.68;
                continue;
            },
        };
        const amp = num / @sqrt((1 - r * r) * (1 - r * r) + r * r * q * q);
        v.* = 0.68 + 0.105 * @log2(@max(amp, 0.001));
    }
    curve(d, plot, red, &data);
    const cx = f(plot.x + 3) + f(plot.w - 6) * cut;
    const cy = f(plot.y + plot.h - 4) - f(plot.h - 8) * std.math.clamp(data[@intFromFloat(cut * 255)], 0, 1);
    pxdisc(d.g, cx, cy, 3, bright, 1);
    pxglow(d.g, cx, cy, 9, red, 0.8);
    controls(d, .{ .x = a.x + 4, .y = a.y + a.h - k - 5, .w = a.w - 8, .h = k }, &.{ .cutoff, .resonance, .drive, .env_depth }, &.{ "CUTOFF", "RES", "DRIVE", "ENV" }, red);
}

fn envelope(d: Draw, a: Area, k: i32) void {
    card(d, a, yellow);
    d.g.spaced(.small, a.x + 12, a.y + 16, bright, "ENVELOPE", 2);
    const mod = d.v.mod_env;
    d.btn(a.x + a.w - 119, a.y + 9, 52, 26, "AMP", yellow, !mod, .env, 0);
    d.btn(a.x + a.w - 61, a.y + 9, 52, 26, "MOD", yellow, mod, .env, 1);
    const i: usize = if (mod) ix(.mod_attack) else ix(.attack);
    const attack = 0.016 + 0.255 * d.fraction(i);
    const decay = 0.02 + 0.29 * d.fraction(i + 1);
    const sustain = d.fraction(i + 2);
    const release = 0.02 + 0.29 * d.fraction(i + 3);
    var data: [256]f32 = undefined;
    for (&data, 0..) |*v, j| {
        const t = f(j) / 255;
        v.* = if (t < attack) t / attack else if (t < attack + decay) sustain + (1 - sustain) * (1 - (t - attack) / decay) else if (t < 1 - release) sustain else sustain * (1 - t) / release;
    }
    curve(d, .{ .x = a.x + 9, .y = a.y + 42, .w = a.w - 18, .h = a.h - k - 54 }, yellow, &data);
    const names = [_][]const u8{ "ATTACK", "DECAY", "SUSTAIN", "RELEASE" };
    for (names, 0..) |name, j| d.knob(i + j, a.x + 4 + div((a.w - 8) * int(j), 4), a.y + a.h - k - 5, div(a.w - 8, 4), k, name, yellow);
}
fn voicing(d: Draw, a: Area) void {
    card(d, a, pink);
    d.g.spaced(.small, a.x + 12, a.y + 16, bright, "B TO A", 2);
    d.choice(ix(.cross), a.x + a.w - 153, a.y + 9, 144, 26, pink, null);
    const k = div(a.h - 49, 2);
    const y = a.y + 41;
    controls(d, .{ .x = a.x + 4, .y = y, .w = a.w - 8, .h = k }, &.{ .depth, .sub, .noise, .volume }, &.{ "DEPTH", "SUB", "NOISE", "VOLUME" }, pink);
    d.g.rect(a.x + 10, y + k + 1, a.w - 20, 1, line);
    controls(d, .{ .x = a.x + 4, .y = y + k + 4, .w = a.w - 8, .h = k }, &.{ .unison, .detune, .spread, .voices }, &.{ "UNISON", "DETUNE", "SPREAD", "VOICES" }, amber);
}
fn synth(d: Draw, a: Area) void {
    const h = div((a.h - 10) * 56, 100);
    const w = div(a.w - 10, 2);
    for (0..2) |lane| osc(d, lane, .{ .x = a.x + int(lane) * (w + 10), .y = a.y, .w = w, .h = h });
    const column = div(a.w - 20, 3);
    var box = Area{ .x = a.x, .y = a.y + h + 10, .w = column, .h = a.h - h - 10 };
    const k = std.math.clamp(div(box.h * 38, 100), 68, 98);
    filter(d, box, k);
    box.x += column + 10;
    envelope(d, box, k);
    box.x += column + 10;
    box.w = a.x + a.w - box.x;
    voicing(d, box);
}

fn matrix(d: Draw, a: Area) void {
    const g = d.g;
    const left = div(a.w * 35, 100);
    const perf = std.math.clamp(div(a.h, 4), 114, 143);
    const h = div(a.h - perf - 20, 2);
    for (0..2) |lane| {
        const hue = accent(lane);
        const y = a.y + int(lane) * (h + 10);
        const i = ix(.shape1) + 2 * lane;
        card(d, .{ .x = a.x, .y = y, .w = left, .h = h }, hue);
        g.spaced(.small, a.x + 14, y + 17, bright, if (lane == 0) "LFO 1" else "LFO 2", 2);
        d.choice(i, a.x + left - 171, y + 10, 160, 28, hue, null);
        var samples: [256]f32 = undefined;
        for (&samples, 0..) |*v, j| v.* = 0.5 + 0.42 * Wave.lfo(d.val(i), f(j) / 128 - @floor(f(j) / 128));
        curve(d, .{ .x = a.x + 11, .y = y + 48, .w = left - 106, .h = h - 60 }, hue, &samples);
        const k = @min(h - 58, 100);
        d.knob(i + 1, a.x + left - 90, y + 43 + div(h - 49 - k, 2), 84, k, "RATE / Hz", hue);
    }
    const bottom = a.y + a.h - perf;
    card(d, .{ .x = a.x, .y = bottom, .w = left, .h = perf }, yellow);
    g.spaced(.small, a.x + 14, bottom + 12, bright, "PERFORMANCE", 2);
    controls(d, .{ .x = a.x + 5, .y = bottom + 30, .w = left - 10, .h = perf - 36 }, &.{ .bend, .velocity, .macro1, .macro2 }, &.{ "BEND", "VELOCITY", "MACRO 1", "MACRO 2" }, yellow);
    const x = a.x + left + 10;
    const w = a.w - left - 10;
    card(d, .{ .x = x, .y = a.y, .w = w, .h = a.h }, red);
    g.spaced(.small, x + 17, a.y + 20, bright, "MODULATION MATRIX", 2);
    for ([_][]const u8{ "01 - 08", "09 - 16", "17 - 24", "25 - 32" }, 0..) |name, j| d.btn(x + w - 316 + int(j) * 77, a.y + 11, 71, 30, name, red, d.v.matrix_page == j, .routes, j);
    const col = div(w - 119, 3);
    const first = x + 49;
    const second = first + col + 11;
    const third = second + col + 11;
    for ([_]i32{ first, second, third }, [_][]const u8{ "SOURCE", "DESTINATION", "DEPTH" }) |at, name| g.spaced(.small, at + 3, a.y + 57, dim, name, 1);
    for (0..8) |j| {
        const n = d.v.matrix_page * 8 + j;
        const i = P.route(n);
        const height = div(a.h - 83, 8);
        const y = a.y + 76 + height * int(j);
        const rh = @min(height - 10, 50);
        const cy = y + div(height, 2);
        const ry = cy - div(rh, 2);
        var b: [16]u8 = undefined;
        const on = d.val(i) != 0;
        const hue: u32 = if (on) if (d.m.nearest(i + 2) < 0) pink else amber else dim;
        g.rect(x + 11, y, w - 22, 1, line);
        g.center(.small, x + 25, cy, hue, print(&b, "{d:0>2}", .{n + 1}), 0);
        d.choice(i, first, ry, col, rh, if (on) bright else dim, null);
        d.choice(i + 1, second, ry, col, rh, if (on) bright else dim, null);
        const k = key(d.m, i + 2);
        const unit = col - 50;
        const mid = third + div(unit, 2);
        const marker = third + round(f(unit) * d.fraction(i + 2));
        g.rect(third, cy - 2, unit, 4, ink);
        g.rect(@min(mid, marker), cy - 2, int(@abs(mid - marker)), 4, hue);
        g.rect(mid, cy - 7, 1, 14, label);
        g.rect(marker - 2, cy - 9, 5, 18, if (d.ui.turns(k)) bright else hue);
        g.center(.small, third + col - 21, cy, hue, panel.valueOf(d.m, i + 2, &b), 0);
        d.ui.hit(third - 3, ry, col + 4, rh, .{ .knob = k });
        panel.dot(d.ui, d.s, d.m, i + 2, third + col - 6, ry + 4);
        d.btn(x + w - 43, ry, 31, rh, "X", red, false, .clear, n);
    }
}

fn programs(d: Draw, a: Area, selected: ?usize) void {
    const g = d.g;
    g.spaced(.small, a.x + 8, a.y + 13, bright, "FACTORY PROGRAMS", 2);
    const bank = d.v.program_bank;
    for (banks, 0..) |name, j| d.btn(a.x + a.w - 369 + int(j) * 125, a.y + 2, 117, 30, name, red, j == bank, .bank, j);
    const w = div(a.w + 10, 4);
    const h = div(a.h - 36, 3);
    const start = bank * per_bank;
    for (Wave.Patches.names[start..][0..per_bank], 0..) |name, slot| {
        const j = start + slot;
        const x = a.x + int(slot % 4) * w;
        const y = a.y + 46 + int(slot / 4) * h;
        const hue: u32 = switch (j % 3) {
            0 => amber,
            1 => pink,
            else => yellow,
        };
        card(d, .{ .x = x, .y = y, .w = w - 10, .h = h - 10 }, hue);
        if (selected == j) g.frame(x, y, w - 10, h - 10, bright);
        var buf: [32]u8 = undefined;
        g.text(.small, x + 14, y + 14, hue, print(&buf, "{d:0>2}", .{j + 1}));
        g.spaced(.value, x + 41, y + 12, bright, name, 1);
        const info = Wave.Patches.preview(j);
        const table = d.v.preview(0, info.bank);
        var samples: [256]f32 = undefined;
        for (&samples, 0..) |*v, n| v.* = 0.5 + 0.4 * table.sample(info.pos, 0, @as(u32, @intCast(n)) << 24);
        curve(d, .{ .x = x + 11, .y = y + 37, .w = w - 32, .h = h - 79 }, hue, &samples);
        g.text(.small, x + 14, y + h - 34, label, Wave.Patches.hints[j]);
        if (selected == j) pxdisc(g, f(x + w - 32), f(y + 20), 4, hue, 1);
        d.act(x, y, w - 10, h - 10, .program, j);
    }
}

fn footer(d: Draw) void {
    const g = d.g;
    const y = g.h - 65;
    const start = 235;
    const end = g.w - 166;
    const notes = [_]usize{ 0, 2, 4, 5, 7, 9, 11 };
    const count = if (g.w >= 1250) @as(usize, 35) else 28;
    const white = div(end - start, int(count));
    const left = start + div(end - start - int(count) * white, 2);
    Metal.plate(g, 3, y - 6, g.w - 6, 69, red);
    const live = &d.v.display;
    const lit = [_]u64{ live.held[0].load(.monotonic), live.held[1].load(.monotonic) };
    for (0..2) |dark| for (0..count) |j| {
        if (dark != 0 and (j % 7 == 2 or j % 7 == 6)) continue;
        const n = 36 + 12 * (j / 7) + notes[j % 7] + dark;
        const x = left + white * int(j) + (if (dark != 0) div(white * 2, 3) else 0);
        const w = if (dark != 0) div(white * 2, 3) else white - 1;
        const h: i32 = if (dark != 0) 32 else 55;
        const held = d.ui.roll.held == @as(u7, @intCast(n)) or (lit[n / 64] & (@as(u64, 1) << @truncate(n))) != 0;
        const top: u32 = if (held) red else if (dark != 0) 0x3a3e46 else 0xdfe3e7;
        const bottom: u32 = if (held) 0x991d35 else if (dark != 0) 0x07090c else 0x9c9fa8;
        if (dark != 0) g.rect(x - 1, y + 1, w + 2, h + 2, 0x030508);
        g.rect(x, y + 1, w, h, top);
        g.rect(x, y + 1, w, 4, bottom);
        g.tint(x, y + 5, w, 5, ink, 45);
        g.rect(x, y + 1, 1, h, bottom);
        g.rect(x + 1, y + 5, 1, h - 7, if (dark == 0) bright else 0x656973);
        g.rect(x, y + h - 5, w, 6, bottom);
        g.rect(x + 1, y + h - 6, w - 2, 1, if (dark == 0) bright else 0x5c606b);
        if (dark != 0) g.tint(x + 2, y + 9, w - 4, h - 15, ink, 125);
        if (n % 12 == 0) {
            var b: [8]u8 = undefined;
            g.center(.small, x + div(w, 2), y + 43, deck, print(&b, "C{d}", .{n / 12 - 1}), 0);
        }
        d.act(x, y + 1, w, h, .note, n);
    };
    g.text(.small, 14, y + 1, dim, "OUTPUT");
    var b: [32]u8 = undefined;
    g.text(.small, 104, y + 1, bright, print(&b, "{d} / {d} VOICES", .{ live.count.load(.monotonic), d.val(ix(.voices)) }));
    const cursor = live.cursor.load(.acquire);
    var values: [256]f32 = undefined;
    for (&values, 0..) |*v, j| v.* = 0.5 + live.scope[(@as(usize, cursor) + j * 2) % 512].load(.monotonic) * 0.72;
    curve(d, .{ .x = 14, .y = y + 18, .w = 205, .h = 38 }, red, &values);
    g.center(.small, g.w - 83, y + 10, dim, "WAV NORMALIZE", 1);
    d.btn(g.w - 152, y + 24, 137, 31, switch (d.v.norm) {
        .none => "RAW",
        .peak => "PEAK",
        .rms => "RMS",
    }, yellow, true, .norm, 0);
}

pub fn draw(ui: *Ui, s: *const Session, m: *const Module) void {
    const d = Draw.init(ui, s, m);
    const g = d.g;
    g.ink = null;
    g.rect(0, 0, g.w, g.h, ink);
    Metal.plate(g, 3, 2, g.w - 6, 51, red);
    for ([_]i32{ 8, g.w - 17 }) |x| {
        g.rect(x - 6, 55, 16, g.h - 130, 0x2d3037);
        g.rect(x - 4, 55, 1, g.h - 130, 0x6e737b);
        g.rect(x + 2, 55, 5, g.h - 130, 0x191b20);
        for ([_]i32{ 68, div(g.h, 2), g.h - 87 }) |y| Metal.screw(g, x + 1, y);
    }
    const logo = [_]f32{ 29, 19, 40, 11, 34, 17, 26 };
    for (1..logo.len) |j| pxline(g, 10 + f(j) * 6, logo[j - 1], 16 + f(j) * 6, logo[j], 3, red);
    g.spaced(.value, 65, 18, bright, "WAVE", 3);
    g.spaced(.value, 111, 18, red, "16", 1);
    d.btn(151, 10, 85, 32, if (ui.keys.on) "KEYS  ON" else "KEYS  OFF", yellow, ui.keys.on, .keyboard, 0);
    const vent_count = @min(30, div(div(g.w, 2) - 440, 7));
    for (0..@intCast(@max(0, vent_count))) |j| {
        for ([_]i32{ 251 + 7 * int(j), g.w - 286 - 7 * int(j) }) |x| {
            g.rect(x, 18, 4, 20, 0x43484e);
            g.rect(x, 17, 4, 20, 0x0f1116);
            g.rect(x, 17, 1, 20, 0x040508);
        }
    }
    const sel = Wave.Patches.match(m, d.v.program);
    if (sel) |idx| d.v.program = idx;
    const names = Wave.Patches.names;
    const center = div(g.w, 2);
    const current = d.v.program;
    d.btn(center - 157, 10, 34, 32, "<", red, false, .program, (current + names.len - 1) % names.len);
    const preset = if (sel) |n| names[n] else "Custom";
    Metal.bezel(g, center - 118, 10, 236, 32);
    g.rect(center - 118, 10, 236, 32, 0x070b10);
    g.tint(center - 118, 10, 236, 14, 0x98a3ab, 15);
    var program_buf: [12]u8 = undefined;
    g.text(.small, center - 106, 19, red, if (sel) |j| print(&program_buf, "{d:0>2}", .{j + 1}) else "--");
    g.center(.value, center, 26, bright, preset, 1);
    g.text(.body, center + 96, 18, red, "▾");
    d.act(center - 118, 10, 236, 32, .presets, 0);
    d.btn(center + 123, 10, 34, 32, ">", red, false, .program, (current + 1) % names.len);
    d.btn(g.w - 266, 10, 78, 32, "SYNTH", red, d.v.page == 0, .page, 0);
    d.btn(g.w - 182, 10, 78, 32, "MATRIX", red, d.v.page == 1, .page, 1);
    d.btn(g.w - 87, 10, 73, 32, "RACK  X", red, false, .close, 0);
    if (g.w < 1000 or g.h < 640) {
        g.center(.body, center, div(g.h, 2), label, "Enlarge the editor window to 1000 x 640.", 0);
        return;
    }
    const area = Area{ .x = 23, .y = 63, .w = g.w - 46, .h = g.h - 144 };
    switch (d.v.page) {
        1 => matrix(d, area),
        2 => programs(d, area, sel),
        else => synth(d, area),
    }
    footer(d);
    if (ui.status.len > 0) {
        const w = div(g.w, 2) - 17;
        g.rect(12, g.h - 104, w, 26, ink);
        g.frame(12, g.h - 104, w, 26, red);
        g.text(.small, 21, g.h - 98, bright, style.fit(ui.status, style.small(w - 18)));
    }
}
test {
    _ = @import("wave16_tests.zig");
}

test "Wave 16 traces stay inside the display and below its readout in both renderers" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const m = try t.s.loose(0, .{ .kind = .wave16 }, 2);
    const d = Draw.init(t.ui, t.s, m);
    const g = d.g;
    const expect = std.testing.expect;
    g.ink = null;
    g.resize(1440, 900);
    // Draw each display by itself so even a single escaping pixel is visible.
    for ([_]bool{ false, true }) |shapes| {
        g.write(shapes);
        for ([_]i32{ 100, 50, 100, 150, 200 }, 0..) |zoom, layout| for (0..2) |lane| {
            const compact_view = layout != 0;
            const x: i32 = if (lane == 0) 145 else 814;
            const y = 170;
            const a = Area{ .x = x, .y = y, .w = if (compact_view) 100 else 540, .h = if (compact_view) 49 else 196 };
            g.zoom = .{ .percent = zoom, .x = x, .y = y };
            const lo = x * scale;
            const hi = lo + g.zoom.apply(a.w * scale);
            const bottom = y * scale + g.zoom.apply(a.h * scale);
            const top = y * scale + g.zoom.apply((if (compact_view) @as(i32, 2) else 21) * scale);
            for (0..if (compact_view) @as(usize, 1) else 3) |mode| {
                m.state.wave16.view[lane] = mode;
                try expect(g.ensure());
                // Simulate a zoomed module partially scrolled out of the rack.
                if (zoom == 150) g.within(x + 15, y + 9, 100, 55);
                const initial = g.window;
                @memset(g.pixels, 0);
                d.surface(lane, a, compact_view);
                try std.testing.expectEqual(initial, g.window);
                if (g.list) |list| {
                    var found = false;
                    for (list.list.items) |shape| {
                        const box = shape.area;
                        try expect(box[0] >= initial.x0 and box[1] >= initial.y0 and box[2] <= initial.x1 and box[3] <= initial.y1);
                        // The backlight reflection has square ends and spans the glass.
                        const trace = shape.kind == .stroke and shape.other != 0;
                        if (!trace and shape.kind != .disc and shape.kind != .glow) continue;
                        try expect(box[0] >= lo and box[1] >= top and box[2] <= hi and box[3] <= bottom);
                        found = found or trace;
                    }
                    if (mode != 2) try expect(found);
                } else {
                    // The metal bezel intentionally extends by three points.
                    const rim = if (compact_view) @as(i32, 0) else 3 * scale;
                    var lit: usize = 0;
                    for (g.pixels, 0..) |pixel, i| {
                        if (pixel == 0) continue;
                        const col = int(i % g.columns);
                        const row = int(i / g.columns);
                        if (col < initial.x0 or col >= initial.x1 or row < initial.y0 or row >= initial.y1) return error.OutsideViewport;
                        if (col < lo - rim or col >= hi + rim or row < y * scale - rim or row >= bottom + rim) return error.OutsideDisplay;
                        if (row >= top and row < bottom and (pixel >> 16) > 200) lit += 1;
                    }
                    try expect(lit > 10);
                }
            }
        };
    }
    g.zoom = .{};
}
