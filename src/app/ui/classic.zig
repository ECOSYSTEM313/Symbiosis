//! Native 3U plates for the R Series and the Atlas modular family.
//! The DSP, port positions, CV targets and host parameter numbers are unchanged.
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Screen = @import("../screen.zig");
const panel = @import("panel.zig");
const style = @import("style.zig");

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
            .system1 => "SYSTEM-1",
            .system100 => "SYSTEM 100",
            .sh1 => "SH-1",
            .sh2 => "SH-2",
            .sh5 => "SH-5",
            .sh101 => "SH-101",
            .juno => "JUNO",
            .acid => "TB-303",
            .atlas => "ATLAS",
        };
    }
    fn inks(self: Skin) Palette {
        return switch (self) {
            .system1 => .{ .face = 0x171821, .ink = 0xf2f5f8, .rule = 0x63707b, .accent = 0x2eebb0 },
            .system100 => .{ .face = 0x859693, .ink = 0x111b1d, .rule = 0x394947, .accent = 0x77321d },
            .sh1 => .{ .face = 0x252630, .ink = 0xf2f1e7, .rule = 0xaaaab3, .accent = 0xf2eee0 },
            .sh2 => .{ .face = 0x221f21, .ink = 0xf4ebda, .rule = 0xb89775, .accent = 0xe8ba8f },
            .sh5 => .{ .face = 0xaab8bc, .ink = 0x152329, .rule = 0x526568, .accent = 0x173849 },
            .sh101 => .{ .face = 0x929ba3, .ink = 0x121923, .rule = 0x586169, .accent = 0x222d3a },
            .juno => .{ .face = 0x252937, .ink = 0xf2f0e5, .rule = 0x8d939c, .accent = 0xe96c55 },
            .acid => .{ .face = 0xc6c7c9, .ink = 0x242529, .rule = 0x83858a, .accent = 0x8e2123 },
            .atlas => .{ .face = 0x1d1e20, .ink = 0xf6f3e8, .rule = 0xb6b6ac, .accent = 0xf5f2e9 },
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
        .model_d, .moog921 => .atlas,
        .r_vco => .system100,
        else => null,
    };
    if (item != .ready) return null;
    return switch (item.ready) {
        .r_system1 => .system1,
        .r_system100 => .system100,
        .r_sh1 => .sh1,
        .r_sh2 => .sh2,
        .r_sh5 => .sh5,
        .r_sh101 => .sh101,
        .atlas55, .atlas_six, .pleiades, .hyperion, .rigel => .atlas,
        else => null,
    };
}

pub fn skin(s: *const Session, m: *const Module) ?Skin {
    return switch (m.kind) {
        .r_vco, .r_vcf => switch (m.nearest(0)) {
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
        .moog921, .moog904, .moog911, .model_d, .ladder, .filter_bank => .atlas,
        .rc_envelope, .ba662 => family(s, m) orelse .sh101,
        .juno_dco, .ir3109 => .juno,
        .acid_vco, .diode_ladder => .acid,
        else => if (Module.cabinetOf(m.kind) != null) .atlas else null,
    };
}

fn code(kind: Module.Kind) []const u8 {
    return switch (kind) {
        .moog921 => "921",
        .trident => "921A",
        .moog904 => "904",
        .moog911 => "911",
        .twin_lag => "911A",
        .spillway => "CP3",
        .prism_cv => "992",
        .headwaters => "902",
        .mesa960 => "960",
        .relay962 => "962",
        .filter_bank => "914",
        .model_d, .ladder => "MODEL D",
        .hot_spring => "905",
        else => "ATLAS",
    };
}
fn heading(m: *const Module) []const u8 {
    return switch (m.kind) {
        .moog921, .r_vco, .model_d => "VOLTAGE CONTROLLED OSCILLATOR",
        .r_vcf, .moog904, .ladder => "VOLTAGE CONTROLLED FILTER",
        .moog911, .rc_envelope => "ENVELOPE GENERATOR",
        .trident => "OSCILLATOR CONTROLLER",
        .filter_bank => "FIXED FILTER BANK",
        .twin_lag => "DUAL TRIGGER DELAY",
        .prism_cv => "CONTROL VOLTAGES",
        .spillway => "MIXER",
        .mesa960 => "SEQUENTIAL CONTROLLER",
        .headwaters, .ba662 => "AMPLIFIER",
        .relay962 => "SEQUENTIAL SWITCH",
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
        .mesa960 => 9,
        .filter_bank => 7,
        .moog921 => 6,
        .moog911 => 4,
        .r_vco => 8,
        .r_vcf => 7,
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
    if (face != .sh101 and !ring) {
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
        .r_vco => switch (face) {
            .system1 => true,
            .sh5 => i <= 6 or i >= 12,
            .system100 => i <= 3 or i == 12,
            .sh101 => i == 2 or i == 3,
            else => i <= 3 or i == 16,
        },
        .r_vcf => switch (face) {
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
    const model = m.kind == .r_vco or m.kind == .r_vcf;
    const n: i32 = @intCast(m.about.params.len - @as(usize, @intFromBool(model)));
    const j = @as(i32, @intCast(i)) - @as(i32, @intFromBool(model));
    const cols = columns(m);
    const rows = frac(n, cols);
    if (m.kind == .mesa960) {
        const cw = @divTrunc(b.w, 9);
        if (i < 3) return .{ .x = b.x, .y = b.y + j * 68, .w = cw, .h = 68 };
        return .{ .x = b.x + cw * (1 + @mod(j - 3, 8)), .y = b.y + @divTrunc(j - 3, 8) * 51, .w = cw, .h = 51 };
    }
    // A pair of large frequency controls above the smaller modulation and mix controls.
    if (m.kind == .moog921) {
        if (i < 2) return .{ .x = b.x + @divTrunc(b.w, 2) * j, .y = b.y, .w = @divTrunc(b.w, 2), .h = 84 };
        const cw = @divTrunc(b.w, 6);
        return .{ .x = b.x + cw * @mod(j - 2, 6), .y = b.y + 84 + 60 * @divTrunc(j - 2, 6), .w = cw, .h = 60 };
    }
    if (m.kind == .moog904) {
        // Mode, cutoff and resonance above two rows of modulation controls.
        const cw = @divTrunc(b.w, 3);
        return .{ .x = b.x + cw * @mod(j, 3), .y = b.y + (if (j < 3) @as(i32, 0) else 84 + 60 * @divTrunc(j - 3, 3)), .w = cw, .h = if (j < 3) 84 else 60 };
    }
    if (m.kind == .moog911) {
        // Preserve the original vertical attack, decay, sustain and release order.
        const main = @divTrunc(b.w, 4);
        const adsr: ?i32 = switch (i) {
            1 => 0,
            3 => 1,
            4 => 2,
            5 => 3,
            else => null,
        };
        if (adsr) |pos| return .{ .x = b.x, .y = b.y + 51 * pos, .w = main, .h = 51 };
        const extra: i32 = switch (i) {
            0 => 0,
            2 => 1,
            else => j - 4,
        };
        const row = @divTrunc(extra, 2);
        const cw = if (row == 3) b.w - main else @divTrunc(b.w - main, 2);
        return .{ .x = b.x + main + @mod(extra, 2) * cw, .y = b.y + 51 * row, .w = cw, .h = 51 };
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
    const model = m.kind == .r_vco or m.kind == .r_vcf;
    g.rect(x + 1, y + 23, w - 2, 356, p.face);
    g.rect(x + 3, y + 23, w - 6, 2, p.rule);
    if (face == .juno) {
        g.rect(x + 3, y + 23, w - 6, 3, 0xd94a36);
        g.rect(x + 4, y + 261, w - 8, 5, 0x396ea9);
    }
    if (!atlas) {
        g.rect(x + 4, y + 26, w - 8, 22, if (face == .sh101) 0x68747f else p.face);
        g.text(.small, x + 10, y + 32, if (face == .sh101) 0xffffff else p.ink, style.fit(heading(m), style.small(w - 118)));
        if (model) {
            g.rect(x + w - 108, y + 28, 100, 18, p.ink);
            g.center(.small, x + w - 58, y + 37, p.face, face.title(), 0);
            g.text(.small, x + w - 104, y + 32, p.face, "<");
            g.text(.small, x + w - 18, y + 32, p.face, ">");
            choose(ui, .{ .id = m.id, .index = 0 }, .{ .x = x + w - 110, .y = y + 26, .w = 104, .h = 22 });
            panel.dot(ui, s, m, 0, x + w - 116, y + 37);
        } else g.center(.body, x + w - 54, y + 37, if (face == .sh101) 0xffffff else p.accent, face.title(), 0);
    } else g.center(.small, center, y + 37, p.ink, style.fit(heading(m), style.small(w - 14)), 1);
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
            if (m.kind == .mesa960 and i >= 27) {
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
        g.center(.body, center, y + 366, p.ink, code(m.kind), 1);
        for ([_]i32{ x + 11, x + w - 11 }) |a| {
            g.disc(px(a), px(y + 367), 9, 0x08090a, 1);
            g.disc(px(a), px(y + 367), 6, 0x747579, 1);
            g.rect(a - 3, y + 367, 6, 1, 0x131417);
        }
    } else {
        g.rect(x + 5, y + 359, 4, 13, p.accent);
        g.rect(x + 11, y + 359, 2, 13, p.accent);
        g.text(.small, x + 19, y + 361, p.ink, style.fit(m.title(), style.small(w - 112)));
        g.center(.small, x + w - 53, y + 366, p.accent, face.title(), 1);
    }
}
