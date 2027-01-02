//! Native 3U plates for the Pluto1 and the Vesta1 modular family.
//! The DSP, port positions, CV targets and host parameter numbers are unchanged.
const hardware = @import("../../app/ui/theme/hardware.zig");
const Ui = @import("../../app/ui.zig");
const Session = @import("../../app/session.zig");
const Module = @import("../module.zig");
const Screen = @import("../../app/screen.zig");
const panel = @import("../../app/ui/panel.zig");
const style = @import("../../app/ui/style.zig");

pub const Skin = enum {
    system1,
    system100,
    sh1,
    sh2,
    sh5,
    sh101,
    juno,
    acid,
    atlas,
    fn title(self: Skin) []const u8 {
        return switch (self) {
            .system1 => "GLASS",
            .system100 => "WIRE",
            .sh1 => "REED",
            .sh2 => "WEIGHT",
            .sh5 => "EMBER",
            .sh101 => "FLICK",
            .juno => "AURORA",
            .acid => "ACID",
            .atlas => "VESTA1",
        };
    }
    fn enamel(self: Skin) ?hardware.Paint {
        return switch (self) {
            .atlas => hardware.olive_drab,
            .system100 => .{ .base = 0x344953, .light = 0x708893, .dark = 0x172830, .fleck = .{ 0x415761, 0x293c46 } },
            else => null,
        };
    }
    fn inks(self: Skin) Palette {
        return switch (self) {
            .system1 => .{ .face = 0x173648, .ink = 0xfff4de, .rule = 0x547588, .accent = 0x64e5d6 },
            .system100 => .{ .face = 0x344953, .ink = hardware.cream, .rule = 0x78949d, .accent = 0xb1dfe3 },
            .sh1 => .{ .face = 0x263349, .ink = 0xfff4de, .rule = 0x547588, .accent = 0xffb78d },
            .sh2 => .{ .face = 0x193348, .ink = 0xfff4de, .rule = 0x547588, .accent = 0xe5c685 },
            .sh5 => .{ .face = 0x1c4145, .ink = 0xfff4de, .rule = 0x547588, .accent = 0x79e5c2 },
            .sh101 => .{ .face = 0x233c52, .ink = 0xfff4de, .rule = 0x547588, .accent = 0x92d4ff },
            .juno => .{ .face = 0x25324b, .ink = 0xfff4de, .rule = 0x547588, .accent = 0xd4adff },
            .acid => .{ .face = 0x334453, .ink = 0xfff4de, .rule = 0x547588, .accent = 0xf0c678 },
            .atlas => .{ .face = hardware.olive_drab.base, .ink = hardware.cream, .rule = 0x858962, .accent = hardware.amber },
        };
    }
};
const Palette = struct { face: u32, ink: u32, rule: u32, accent: u32 };

fn family(s: *const Session, m: *const Module) ?Skin {
    const strip = s.stripOf(m.id) orelse return null;
    const item = s.strips.items[strip].made orelse return null;
    if (item == .voice) return switch (item.voice) {
        .juno_dco => .juno,
        .acid_vco => .acid,
        .model_d, .vesta1_vco => .atlas,
        .pluto1_vco => .system100,
        else => null,
    };
    if (item != .ready) return null;
    return switch (item.ready) {
        .pluto1_glass => .system1,
        .pluto1_wire => .system100,
        .pluto1_reed => .sh1,
        .pluto1_weight => .sh2,
        .pluto1_ember => .sh5,
        .pluto1_flick => .sh101,
        .vesta1_brass, .vesta1_orbit, .pleiades, .hyperion, .rigel => .atlas,
        else => null,
    };
}

pub fn skin(s: *const Session, m: *const Module) ?Skin {
    return switch (m.kind) {
        .pluto1_vco, .pluto1_vcf => switch (m.nearest(0)) {
            0 => .system1,
            1 => .system100,
            2 => .sh1,
            3 => .sh2,
            4 => .sh5,
            else => .sh101,
        },
        .sh101 => .sh101,
        .voices, .noise, .lfo, .mix, .hot_spring => family(s, m),
        .spillway => family(s, m) orelse .atlas,
        .vesta1_vco, .vesta1_vcf, .vesta1_env, .model_d, .ladder, .filter_bank => .atlas,
        .rc_envelope, .ba662 => family(s, m) orelse .sh101,
        .juno_dco, .ir3109 => .juno,
        .acid_vco, .diode_ladder => .acid,
        else => if (Module.cabinetOf(m.kind) != null) .atlas else null,
    };
}

fn heading(m: *const Module) []const u8 {
    return switch (m.kind) {
        .vesta1_vco, .pluto1_vco, .model_d => "VOLTAGE CONTROLLED OSCILLATOR",
        .pluto1_vcf, .vesta1_vcf, .ladder => "VOLTAGE CONTROLLED FILTER",
        .vesta1_env, .rc_envelope => "ENVELOPE GENERATOR",
        .trident => "OSCILLATOR CONTROLLER",
        .filter_bank => "FIXED FILTER BANK",
        .twin_lag => "DUAL TRIGGER DELAY",
        .prism_cv => "CONTROL VOLTAGES",
        .spillway => "MIXER",
        .vesta1_steps => "SEQUENTIAL CONTROLLER",
        .headwaters, .ba662 => "AMPLIFIER",
        .vesta1_relay => "SEQUENTIAL SWITCH",
        .lfo => "MODULATOR",
        .voices => "KEYBOARD CONTROL",
        .sh101 => "SYNTHESIZER",
        else => m.title(),
    };
}
fn px(x: i32) f32 {
    return @floatFromInt(x * 2);
}
fn frac(value: i32, total: i32) i32 {
    return @divTrunc(value + total - 1, total);
}
fn columns(m: *const Module) i32 {
    const n: i32 = @intCast(m.about.params.len);
    return switch (m.kind) {
        .vesta1_steps => 9,
        .filter_bank => 7,
        .vesta1_vco => 6,
        .vesta1_env => 4,
        .pluto1_vco => 6,
        .pluto1_vcf => 5,
        .sh101 => 12,
        else => if (n <= 5) n else if (n <= 10) frac(n, 2) else frac(n, 3),
    };
}
pub fn width(m: *const Module) i32 {
    return @max(180, columns(m) * 65 + 12);
}

fn jackMetal(g: *Screen, x: f32, y: f32, fits: bool) void {
    g.disc(x, y + 2, 23, 0x0c0d10, 1);
    g.disc(x, y, 21, if (fits) 0x59ff9f else 0xb1b1ac, 1);
    g.disc(x, y, 17, 0x53565c, 1);
    g.disc(x, y, 14, 0xe3e4df, 1);
    g.disc(x, y, 11, 0x0b0c0f, 1);
}
pub fn jack(ui: *Ui, face: Skin, j: Ui.Jack, at: [2]i32, name: []const u8, fits: bool) void {
    const g = &ui.screen;
    const p = face.inks();
    const x = at[0];
    const y = at[1];
    if (j.output and face != .atlas) g.rect(x - 24, y - 12, 48, 37, p.ink);
    jackMetal(g, px(x), px(y), fits);
    g.center(.small, x, y + 18, if (j.output and face != .atlas) p.face else p.ink, style.fit(name, 8), 0);
    ui.hit(x - 25, y - 14, 50, 42, .{ .jack = j });
}

fn dial(g: *Screen, face: Skin, cx: i32, cy: i32, r: f32, f: f32) void {
    const p = face.inks();
    const x = px(cx);
    const y = px(cy);
    const atlas = face == .atlas;
    const ring = face == .system1;
    var last: [2]f32 = undefined;
    for (0..41) |i| {
        const a = (@as(f32, @floatFromInt(i)) - 20) * 0.125663706;
        const sx = @sin(a);
        const sy = -@cos(a);
        const end = [2]f32{ x + (r + 10) * sx, y + (r + 10) * sy };
        if ((atlas or ring) and i != 0) g.line(last[0], last[1], end[0], end[1], if (ring) 4 else 1, if (ring) p.accent else p.rule);
        if (i % 4 == 0 or (atlas and i % 2 == 0)) {
            const inner = r + (if (i % 4 == 0) @as(f32, 3) else 7);
            g.line(x + inner * sx, y + inner * sy, end[0], end[1], if (i % 4 == 0) 2.4 else 1, p.ink);
        }
        last = end;
    }
    g.disc(x + 2, y + 4, r + 1, 0x090b0d, 0.55);
    g.disc(x, y, r, 0x08090a, 1);
    g.disc(x, y - 1, r - 3, 0x34363a, 1);
    for (0..24) |i| {
        const a = @as(f32, @floatFromInt(i)) * 0.2617994;
        g.line(x + 0.78 * r * @sin(a), y + 0.78 * r * @cos(a), x + 0.98 * r * @sin(a), y + 0.98 * r * @cos(a), 2, 0x0f1013);
    }
    const a = (f - 0.5) * 5.026548;
    g.line(x, y, x + r * @sin(a), y - r * @cos(a), 4, 0xffffff);
    if (face.enamel() != null) {
        // Long ivory pointer and recessed brass pivot on the bakelite skirt.
        g.disc(x, y, r * 0.69, 0x141511, 1);
        g.line(x, y, x + r * @sin(a), y - r * @cos(a), 5, hardware.cream);
        g.disc(x, y, r * 0.23, 0x080906, 1);
        g.disc(x, y, r * 0.16, if (atlas) 0xb29460 else hardware.chrome, 1);
    } else if (face != .sh101 and !ring) {
        const cap = r * 0.56;
        g.disc(x, y, cap + 1, 0x08090b, 1);
        g.disc(x, y, cap, 0xd3d2cc, 1);
        // Brushed centre with two opposing highlights, inset inside the knurled rim.
        const metal = [_]u32{ 0x969690, 0xa5a5a2, 0xbebeb7, 0xd4d4cf, 0xe4e4df, 0xf8f8f3, 0xeaeae6, 0xc3c3bf, 0xb1b1ae, 0xa6a6a2 };
        for (0..40) |i| {
            const t = @as(f32, @floatFromInt(i)) * 0.15707963;
            g.line(x, y, x + (cap - 1) * @sin(t), y + (cap - 1) * @cos(t), cap * 0.17, metal[(i / 2) % 10]);
        }
        g.disc(x, y, cap * 0.12, 0xd4d4cf, 1);
    }
}
fn slider(g: *Screen, face: Skin, cx: i32, y: i32, h: i32, f: f32) void {
    const p = face.inks();
    const travel = h - 39;
    const top = y + 24;
    for (0..11) |j| {
        const dy = @divTrunc(@as(i32, @intCast(j)) * travel, 10);
        const mark: i32 = if (j % 5 == 0) 14 else 10;
        g.rect(cx - mark, top + dy, mark * 2, 1, p.rule);
    }
    g.rect(cx - 3, top - 4, 6, travel + 9, 0x101115);
    g.rect(cx - 1, top - 3, 1, travel + 7, 0x3d4345);
    const cy = top + travel - @as(i32, @intFromFloat(@round(@as(f32, @floatFromInt(travel)) * f)));
    if (face == .sh1 or face == .sh2 or face == .juno) g.frame(cx - 12, cy - 7, 25, 17, p.rule);
    g.rect(cx - 11, cy - 6, 23, 15, 0x101216);
    g.rect(cx - 10, cy - 5, 20, 11, 0x34373b);
    g.rect(cx - 10, cy - 5, 20, 1, 0x727376);
    g.rect(cx - 10, cy, 20, 2, if (face == .system1) p.accent else 0xf6f2e8);
}
fn rotary(face: Skin, kind: Module.Kind, i: usize) bool {
    if (face == .atlas or face == .acid) return true;
    return switch (kind) {
        .pluto1_vco => switch (face) {
            .system1 => true,
            .sh5 => i <= 6 or i >= 12,
            .system100 => i <= 3 or i == 12,
            .sh101 => i == 2 or i == 3,
            else => i <= 3 or i == 16,
        },
        .pluto1_vcf => switch (face) {
            .system1 => i != 3 and i != 4,
            .sh5 => i <= 2 or i == 7 or i == 8,
            .system100 => i == 6 or i == 7,
            else => false,
        },
        .sh101 => i == 0 or i == 5 or i == 25 or i == 27,
        .rc_envelope => false,
        .voices => i == 1 or i >= 10,
        else => face == .system1 or face == .sh5 or kind == .lfo or kind == .noise,
    };
}
const Box = struct { x: i32, y: i32, w: i32, h: i32 };
fn cell(m: *const Module, b: Box, i: usize) Box {
    const model = m.kind == .pluto1_vco or m.kind == .pluto1_vcf;
    const n: i32 = @intCast(m.about.params.len - @as(usize, @intFromBool(model)));
    const j = @as(i32, @intCast(i)) - @as(i32, @intFromBool(model));
    const cols = columns(m);
    const rows = frac(n, cols);
    if (m.kind == .vesta1_steps) {
        const cw = @divTrunc(b.w, 9);
        if (i < 3) return .{ .x = b.x, .y = b.y + j * 68, .w = cw, .h = 68 };
        return .{ .x = b.x + cw * (1 + @mod(j - 3, 8)), .y = b.y + @divTrunc(j - 3, 8) * 51, .w = cw, .h = 51 };
    }
    // Pitch and cutoff occupy a vertical spine. Modulation fills the right bank.
    if (m.kind == .vesta1_vco or m.kind == .vesta1_vcf) {
        const spine = @divTrunc(b.w, 4);
        if (j < 2) return .{ .x = b.x, .y = b.y + 102 * j, .w = spine, .h = 102 };
        const count = frac(n - 2, 3);
        const cw = @divTrunc(b.w - spine, count);
        return .{ .x = b.x + spine + cw * @mod(j - 2, count), .y = b.y + 68 * @divTrunc(j - 2, count), .w = cw, .h = 68 };
    }
    // The four envelope times run left to right along the crown.
    if (m.kind == .vesta1_env) {
        const slot: i32 = switch (i) {
            1 => 0,
            3 => 1,
            4 => 2,
            5 => 3,
            0 => 4,
            2 => 5,
            else => j,
        };
        const cw = @divTrunc(b.w, 4);
        return .{ .x = b.x + cw * @mod(slot, 4), .y = b.y + 68 * @divTrunc(slot, 4), .w = cw, .h = 68 };
    }
    if (model) {
        const cw = @divTrunc(b.w, cols);
        const h = @divTrunc(b.h, rows);
        return .{ .x = b.x + cw * @divTrunc(j, rows), .y = b.y + h * @mod(j, rows), .w = cw, .h = h };
    }
    const row = @divTrunc(j, cols);
    const count = @min(cols, n - row * cols);
    const cw = @divTrunc(b.w, count);
    const h = @divTrunc(b.h, rows);
    return .{ .x = b.x + cw * @mod(j, cols), .y = b.y + row * h, .w = cw, .h = h };
}

fn choose(ui: *Ui, k: Ui.Setting, b: Box) void {
    const half = @divTrunc(b.w, 2);
    ui.hit(b.x, b.y, half, b.h, .{ .choice = .{ .setting = k, .by = -1 } });
    ui.hit(b.x + half, b.y, b.w - half, b.h, .{ .choice = .{ .setting = k, .by = 1 } });
}

pub fn draw(ui: *Ui, s: *const Session, m: *const Module, face: Skin, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const p = face.inks();
    const atlas = face == .atlas;
    const center = x + @divTrunc(w, 2);
    const model = m.kind == .pluto1_vco or m.kind == .pluto1_vcf;
    const saved = g.ink;
    defer g.ink = saved;
    if (face.enamel()) |paint| {
        _ = g.bare();
        hardware.sheet(g, x + 1, y + 23, w - 2, 356, paint);
        hardware.groove(g, x + 5, y + 261, w - 10, paint);
        hardware.plate(g, x + 5, y + 355, w - 10, 22, hardware.black);
        if (atlas) {
            hardware.plate(g, x + 20, y + 26, w - 40, 22, hardware.black);
            hardware.screw(g, x + 11, y + 37, paint.dark);
            hardware.screw(g, x + w - 11, y + 37, paint.dark);
        }
    } else {
        g.rect(x + 1, y + 23, w - 2, 356, p.face);
        g.rect(x + 3, y + 23, w - 6, 2, p.rule);
        // Shallow brushed ridges, inlaid rails and a contrasting identity tab.
        for (0..71) |j| g.rect(x + 4, y + 24 + @as(i32, @intCast(j)) * 5, w - 8, 1, p.face + 0x030303);
        g.rect(x + 3, y + 23, 3, 331, p.accent);
        g.rect(x + 6, y + 24, w - 10, 1, p.rule);
        g.rect(x + 7, y + 261, w - 12, 2, p.accent);
    }
    if (!atlas) {
        hardware.plate(g, x + 4, y + 26, w - 8, 22, if (face == .system100) hardware.black else p.face);
        g.text(.small, x + 10, y + 32, if (face == .sh101) 0xffffff else p.ink, style.fit(heading(m), style.small(w - 118)));
        if (model) {
            g.rect(x + w - 108, y + 28, 100, 18, p.ink);
            g.center(.small, x + w - 58, y + 37, p.face, face.title(), 0);
            g.text(.small, x + w - 104, y + 32, p.face, "<");
            g.text(.small, x + w - 18, y + 32, p.face, ">");
            choose(ui, .{ .id = m.id, .index = 0 }, .{ .x = x + w - 110, .y = y + 26, .w = 104, .h = 22 });
            panel.dot(ui, s, m, 0, x + w - 116, y + 37);
        } else g.center(.body, x + w - 54, y + 37, if (face == .sh101) 0xffffff else p.accent, face.title(), 0);
    } else g.center(.small, center, y + 37, p.ink, style.fit(heading(m), style.small(w - 46)), 1);
    const area = Box{ .x = x + 6, .y = y + 53, .w = w - 12, .h = 204 };
    g.frame(x + 4, y + 50, w - 8, 210, p.rule);
    for (m.about.params, 0..) |*param, i| {
        if (model and i == 0) continue;
        const b = cell(m, area, i);
        const cx = b.x + @divTrunc(b.w, 2);
        const cy = b.y + @divTrunc(b.h, 2) + 7;
        const k = Ui.Setting{ .id = m.id, .index = i };
        if (b.y > area.y) g.rect(b.x, b.y - 1, b.w, 1, p.rule);
        if (b.x > area.x and (atlas or i % 4 == 0)) g.rect(b.x - 1, b.y, 1, b.h, p.rule);
        var buf: [16]u8 = undefined;
        const label = if (ui.turns(k)) panel.shown(param, m.nearest(i), &buf) else param.name;
        g.center(.small, cx, b.y + (if (atlas and b.h > 120) @as(i32, 40) else 8), p.ink, style.fit(label, style.small(b.w - 6)), 0);
        panel.dot(ui, s, m, i, b.x + 4, b.y + 8);
        if (param.labels) |labels| {
            const index: usize = @intCast(m.nearest(i));
            const sw = @min(92, b.w - 6);
            const left = cx - @divTrunc(sw, 2);
            const offset: i32 = if (b.h >= 60) 9 else 2;
            if (offset > 2) {
                g.rect(cx - 17, cy - 12, 34, 9, 0x101114);
                const tx = cx - 12 + @as(i32, @intCast(@divTrunc(24 * index, @max(1, labels.len - 1))));
                g.rect(tx - 4, cy - 13, 8, 11, 0xb9b9b6);
                g.rect(tx - 3, cy - 11, 6, 3, 0xffffff);
            }
            g.rect(left, cy + offset - 7, sw, 15, if (atlas) 0x343537 else p.ink);
            g.center(.small, cx, cy + offset, if (atlas) p.ink else p.face, style.fit(labels[index], style.small(sw - 3)), 0);
            if (m.kind == .vesta1_steps and i >= 27) {
                const enabled = i - 27 < @as(usize, @intCast(m.nearest(1))) and index != 1;
                g.disc(px(cx), px(b.y + 43), 7, if (enabled) 0xf44329 else 0x562422, 1);
            }
            choose(ui, k, b);
        } else {
            const f = m.shareAt(i, m.heard(i));
            if (rotary(face, m.kind, i)) {
                const r: f32 = @floatFromInt(@min(57, b.h - 30, b.w - 19));
                dial(g, face, cx, cy, r, f);
                if (atlas and b.w >= 100 and b.h >= 80 and param.min == 0 and param.max == 100) {
                    g.center(.small, cx - @as(i32, @intFromFloat(r * 0.5)) - 4, cy + @as(i32, @intFromFloat(r * 0.5)), p.ink, "0", 0);
                    g.center(.small, cx + @as(i32, @intFromFloat(r * 0.5)) + 4, cy + @as(i32, @intFromFloat(r * 0.5)), p.ink, "10", 0);
                }
            } else slider(g, face, cx, b.y, b.h, f);
            ui.hit(b.x, b.y, b.w, b.h, .{ .knob = k });
        }
    }
    g.rect(x + 5, y + 311, w - 10, 1, p.rule);
    g.rect(x + 5, y + 354, w - 10, 1, p.rule);
    if (atlas) {
        g.center(.body, center, y + 366, p.accent, "V E S T A 1", 1);
        hardware.screw(g, x + 13, y + 366, hardware.black);
        hardware.screw(g, x + w - 13, y + 366, hardware.black);
    } else {
        g.rect(x + 5, y + 359, 4, 13, p.accent);
        g.rect(x + 11, y + 359, 2, 13, p.accent);
        g.text(.small, x + 19, y + 361, p.ink, style.fit(m.title(), style.small(w - 112)));
        g.center(.small, x + w - 53, y + 366, p.accent, "PLUTO1", 1);
    }
}
