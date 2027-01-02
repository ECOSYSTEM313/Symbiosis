//! Each faceplate uses descriptor order for automation, labels and socket positions.
const Ui = @import("../../../app/ui.zig");
const Session = @import("../../../app/session.zig");
const Module = @import("../../module.zig");
const panel = @import("../../../app/ui/panel.zig");
const daphne = @import("../daphne_ex/faceplate.zig");
const kit = Module.Workshop;
const night = 0x172937;
const paper = 0xe4dfcd;
const sea = 0x72e4d4;
const brick = 0xa53326;
fn f(n: i32) f32 {
    return @floatFromInt(n);
}
fn legend(k: kit.Kind) []const u8 {
    return switch (k) {
        .de_motor => "SERVO   /   FILM   /   CLOCK",
        .dl_source => "RC + TRIANGLE    /    SUB DIVIDER",
        .dl_env => "GATE    >    SWEEP + VELOCITY",
        .dl_filter => "C18   DIODE    /    C36   ACCENT",
        .b21_cells => "16 CELLS   /   90 + 150",
        .b21_matrix => "A B C D    >    1 2 3 4",
        .b21_bank => "16 BANDS    /    FOUR GROUP TAPS",
        .b21_voc => "DESTINATION ABOVE    SOURCE BELOW",
        .b21_caps => "SYNC   >   TWO BANKS OF EIGHT",
        .b21_asr => "CLOCK    /    A  >  B  >  C  >  D",
        .b21_phase => "FOUR SWEEPS   /   CONTINUOUS",
        .b21_shift => "I + Q    /    UPPER AND LOWER",
        .b21_osc => "CORE A   >   SYNC   >   CORE B",
        .b21_shape => "BREAKPOINT   >   FOLD",
        .b21_clip => "ASYMMETRIC DIODE PAIR",
        .b21_ladder => "FOUR POLES    /    RETURN SHAPE",
        .b21_gain => "X   x   Y   >   GAIN",
        .b21_env => "ADSR   x   DAMPED SINE",
        .b21_svf => "LOW   BAND   HIGH   NOTCH",
        .b21_noise => "7   15   23     /     BIT STREAM",
        .b21_hold => "SLEW   /   SAMPLE   /   HOLD",
        .b21_pll => "REFERENCE   >   PHASE   >   VCO",
        .b21_walk => "X   Y   Z    /    SLOW CHAOS",
        .b21_rect => "A + B    MINUS    C + D",
        .b21_clock => "PULSE   /   2   /   3   /   4",
        .b21_seq => "SEMITONES    /    8 STEPS",
        .b21_quant => "PITCH    >    SCALE    >    GLIDE",
        .de_film => "INK   >   SLIT   >   PHOTOCELL",
        .de_relay => "CLOCK   >   COIL   >   CONTACT",
        .de_pad => "IMPACT   /   BEND   /   NOISE",
        .de_bank => "FOUR TEST TONES   /   BUS",
        .de_life => "A   >   B   >   C   >   D   >   A",
        .de_bus => "A   B   /   CROSSFADE   +   C",
        .de_key => "GATE   /   LIGHT   /   GAIN",
        .de_spring => "THREE SPRINGS   /   RETURN",
        .de_tape => "RECORD   >   A   B   C   D",
        .dx_osc => "SYNC  /  TRI   SAW   PWM   SINE",
        .dx_lfo => "0   /   90   /   TRI   /   PULSE",
        .dx_env => "GATE   >   RC   >   END",
        .dx_sum => "A   B   C    +    A x B",
        .dx_vcf => "I   >   II   >   III   >   IV",
        .dx_vca => "LINEAR   x   EXPONENTIAL",
        .st_osc => "RAMP   >   DIVIDE BY TWO",
        .st_lfo => "TRI   /   SQUARE   /   NOISE",
        .st_env => "A   D   S   R    /    INVERT",
        .st_mix => "SAW   PULSE   SUB   HISS",
        .st_vcf => "BAND RETURN   +   BASS",
        .st_vca => "BIASED OTA   /   LEVEL",
        .sc_osc => "TRI   >   DIFFERENTIAL PAIR",
        .sc_lfo => "CORE A   /   CORE B   >   CLOCK",
        .sc_hold => "SAMPLE   >   LEAK   >   SLEW",
        .sc_env => "TRIGGER   /   GATE   /   END",
        .sc_ring => "X   Y   +   FOUR QUADRANTS",
        .sc_vcf => "BUFFER   >   OTA   >   BUFFER",
        .sc_multi => "LOW   BAND   HIGH   NOTCH",
        .sc_vca => "LINEAR   +   EXPONENTIAL",
        .fx_core => "PITCH   >   RAMP   >   WAVE MIX",
        .fx_air => "RESET   >   3 LFO    /    WHITE + PINK",
        .fx_ring => "A x B   +   A B C   >   SUM",
        .fx_poles => "OTA   >   6   >   12   >   18   >   24",
        .fx_modes => "3 BANDS    /    MID FILTER TAPS",
        .fx_env => "GATE   >   A D S R   >   END",
        .fx_gain => "SIGNAL   x   ENVELOPE",
        .ve_core => "LINEAR FM   /   SINE TO SAW",
        .ve_slope => "A + B    /    RISE   FALL   END",
        .ve_step => "CLOCK   >   STORE   >   GLIDE",
        .ve_math => "A + B  >  X       C + D  >  Y",
        .ve_fold => "FOLD   >   FOLD   >   FOLD",
        .ve_q => "PING    /    LP   BP   HP   NOTCH",
        .ve_phase => "SIX ALL-PASS CELLS   +   RETURN",
        .ve_gain => "ENVELOPE   >   TONE + LEVEL",
    };
}
const Finish = struct { body: u32, ink: u32, accent: u32, rule: u32, cell: u32, mark: u32, footer: []const u8 };
fn finish(k: kit.Kind) Finish {
    return switch (kit.family(k)) {
        .faraday1x => .{ .body = night, .ink = 0xf5f0de, .accent = sea, .rule = 0x476778, .cell = 0x203747, .mark = 0xffbf65, .footer = "F A R A D A Y    /    1X" },
        .vidar_e1 => .{ .body = paper, .ink = 0x1c2531, .accent = brick, .rule = 0x9d9a90, .cell = paper, .mark = 0x205894, .footer = "V I D A R    /    E1" },
        .witch_king => .{ .body = 0x1b161f, .ink = 0xffebd9, .accent = 0xff6750, .rule = 0x80515c, .cell = 0x332334, .mark = 0xffc066, .footer = "W I T C H    /    K I N G" },
        .bode21 => .{ .body = 0x192531, .ink = 0xffedce, .accent = 0xffc34a, .rule = 0x5e7283, .cell = 0x253748, .mark = 0x73ecf2, .footer = "B O D E    /    21" },
        .daphne_ex => .{ .body = 0x352837, .ink = 0xffedc7, .accent = 0xffae80, .rule = 0x896377, .cell = 0x493548, .mark = 0x99e4cb, .footer = "D A P H N E    /    E X" },
        .digitalis_x => .{ .body = 0x202039, .ink = 0xf6f3ff, .accent = 0x93d7ff, .rule = 0x625e89, .cell = 0x303052, .mark = 0xff99bd, .footer = "D I G I T A L I S    /    X" },
        .substation01 => .{ .body = 0x39312a, .ink = 0xfff4d4, .accent = 0xffd355, .rule = 0x92785d, .cell = 0x493e34, .mark = 0xffa478, .footer = "S U B S T A T I O N    /    01" },
        .scorpio900 => .{ .body = 0x122923, .ink = 0xfff9de, .accent = 0xa6ee97, .rule = 0x557963, .cell = 0x1d3931, .mark = 0xffb670, .footer = "S C O R P I O    /    900" },
    };
}
pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const kind = Module.workshopOf(m.kind).?;
    // Daphne EX has a faceplate of its own (prototype).
    if (kit.family(kind) == .daphne_ex) return daphne.draw(ui, s, m, x, y, w, legend(kind));
    const skin = finish(kind);
    const east = kit.family(kind) != .vidar_e1;
    const bg = skin.body;
    const ink = skin.ink;
    const accent = skin.accent;
    const rule = skin.rule;
    g.rect(x + 1, y + 23, w - 2, 356, bg);
    g.rect(x + 7, y + 29, w - 14, 2, accent);
    g.text(.body, x + 16, y + 37, ink, m.about.name);
    g.text(.small, x + w - 148, y + 39, accent, m.about.what);
    g.rect(x + 8, y + 55, w - 16, 1, rule);
    const rows: i32 = if (m.about.params.len > 4) 2 else 1;
    const cols: i32 = @intCast((m.about.params.len + @as(usize, @intCast(rows)) - 1) / @as(usize, @intCast(rows)));
    const cw = @divTrunc(w - 16, cols);
    const h = @divTrunc(168, rows);
    if (kind == .b21_voc or kind == .b21_bank) {
        const stride = @divTrunc(w - 16, 16);
        const routing = kind == .b21_voc;
        const labels = if (routing) [8][]const u8{ "Q", "Atk", "Rel", "Shift", "Drv", "Gate", "Wet", "Hold" } else [8][]const u8{ "Q", "Tilt", "Bass", "Body", "Edge", "Air", "Wet", "Lev" };
        g.rect(x + 8, y + 116, w - 16, 110, 0x101a24);
        for (m.about.params, 0..) |spec, j| {
            const k = Ui.Setting{ .id = m.id, .index = j };
            const idx: i32 = @intCast(j);
            var buf: [16]u8 = undefined;
            const n = m.nearest(j);
            const txt = panel.shown(&spec, n, &buf);
            if (j < 8) {
                const left = x + 8 + 2 * stride * idx;
                g.rect(left, y + 60, 2 * stride - 2, 52, skin.cell);
                g.center(.small, left + stride, y + 73, ink, labels[j], 0);
                g.center(.small, left + stride, y + 92, skin.mark, txt, 0);
                panel.dot(ui, s, m, j, left + 4, y + 65);
                g.rect(left + 3, y + 104, @intFromFloat(f(2 * stride - 8) * m.shareAt(j, m.heard(j))), 3, accent);
                if (spec.labels != null) {
                    for (0..2) |half| ui.hit(left + stride * @as(i32, @intCast(half)), y + 60, stride, 52, .{ .choice = .{ .setting = k, .by = if (half == 0) -1 else 1 } });
                } else ui.hit(left, y + 60, 2 * stride - 1, 52, .{ .knob = k });
            } else {
                const left = x + 8 + stride * (idx - 8);
                const mid = left + @divTrunc(stride, 2);
                const pos = y + 199 - @as(i32, @intFromFloat(56 * m.shareAt(j, m.heard(j))));
                const names = [16][]const u8{ "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14", "15", "16" };
                const tint: u32 = if (((j - 8) / 4) % 2 == 0) skin.mark else accent;
                g.center(.small, mid, y + 127, ink, names[j - 8], 0);
                g.rect(mid - 2, y + 140, 4, 62, skin.cell);
                if (!routing) g.rect(mid - 2, pos, 4, y + 202 - pos, tint);
                g.rect(mid - 6, pos - 2, 12, 5, tint);
                panel.dot(ui, s, m, j, mid, y + 136);
                g.center(.small, mid, y + 215, tint, txt, 0);
                ui.hit(left, y + 116, stride, 110, .{ .knob = k });
            }
        }
    } else if (kind == .de_film) {
        // Ink densities are real automatable settings. The adjoining segments
        // show the linear interpolation used before the optical response.
        const stride = @divTrunc(w - 16, 8);
        g.rect(x + 8, y + 61, w - 16, 163, 0x191c27);
        var prior: [2]i32 = undefined;
        for (m.about.params, 0..) |spec, j| {
            const left = x + 8 + stride * @as(i32, @intCast(j));
            const mid = left + @divTrunc(stride, 2);
            const py = y + 192 - @as(i32, @intFromFloat(104 * m.shareAt(j, m.heard(j))));
            g.rect(left + 1, y + 83, 1, 114, rule);
            g.rect(left + 4, py, stride - 7, y + 198 - py, 0x845169);
            g.center(.body, mid, y + 73, ink, spec.name, 0);
            panel.dot(ui, s, m, j, left + 5, y + 73);
            if (j != 0) g.line(f(2 * prior[0]), f(2 * prior[1]), f(2 * mid), f(2 * py), 4, accent);
            g.disc(f(2 * mid), f(2 * py), 10, skin.mark, 1);
            prior = .{ mid, py };
            var buf: [16]u8 = undefined;
            g.center(.small, mid, y + 211, skin.mark, panel.shown(&spec, m.nearest(j), &buf), 0);
            ui.hit(left, y + 61, stride, 163, .{ .knob = .{ .id = m.id, .index = j } });
        }
    } else for (m.about.params, 0..) |*p, j| {
        const idx: i32 = @intCast(j);
        const left = x + 8 + @mod(idx, cols) * cw;
        const top = y + 59 + @divTrunc(idx, cols) * h;
        const mid = left + @divTrunc(cw, 2);
        const cy = top + @divTrunc(h, 2);
        const key = Ui.Setting{ .id = m.id, .index = j };
        const highlight: u32 = if (if (east) j == 0 else @mod(idx, cols) != 0) skin.mark else accent;
        if (east) g.rect(left + 1, top + 1, cw - 3, h - 3, skin.cell) else if (@mod(idx, cols) > 0) g.rect(left, top + 6, 1, h - 12, rule);
        g.center(.small, mid, top + 11, ink, p.name, 0);
        panel.dot(ui, s, m, j, left + 6, top + 8);
        if (p.labels) |labels| {
            g.rect(left + 6, cy - 14, cw - 12, 28, highlight);
            g.center(.body, mid, cy, bg, labels[@intCast(m.nearest(j))], 0);
            const half = @divTrunc(cw, 2);
            for (0..2) |i| ui.hit(left + if (i == 0) @as(i32, 0) else half, top, half, h, .{ .choice = .{ .setting = key, .by = if (i == 0) -1 else 1 } });
            g.center(.small, mid, top + h - 11, ink, "<    >", 0);
        } else {
            if (kit.family(kind) == .digitalis_x and (kind == .dx_env or kind == .dx_sum)) {
                const v = m.shareAt(j, m.heard(j));
                const lo = top + 29;
                const length = h - 58;
                const pos = lo + length - @as(i32, @intFromFloat(v * f(length)));
                g.rect(mid - 3, lo, 6, length, 0x10111f);
                g.rect(mid - 2, pos, 4, lo + length - pos, highlight);
                for (0..11) |tick| g.rect(mid - 17, lo + @divTrunc(@as(i32, @intCast(tick)) * length, 10), 9, 1, rule);
                g.rect(mid - 13, pos - 5, 26, 11, ink);
                g.rect(mid - 11, pos, 22, 2, bg);
            } else {
                const a = f(2 * mid);
                const b = f(2 * cy);
                const r: f32 = if (rows == 1) 51 else 32;
                const angle = (m.shareAt(j, m.heard(j)) - 0.5) * 4.9;
                for (0..21) |i| {
                    const t = (@as(f32, @floatFromInt(i)) / 20 - 0.5) * 4.9;
                    const len: f32 = if (i % 5 == 0) 8 else 3;
                    g.line(a + (r + 5) * @sin(t), b - (r + 5) * @cos(t), a + (r + 5 + len) * @sin(t), b - (r + 5 + len) * @cos(t), 2.4, if (t <= angle) highlight else rule);
                }
                g.disc(a, b, r, 0x0b1219, 1);
                g.disc(a, b, r - 5, if (east) 0x435260 else 0x303338, 1);
                g.disc(a, b, r - 10, if (east) 0x152532 else 0x222329, 1);
                g.line(a, b, a + r * @sin(angle), b - r * @cos(angle), 5, if (east) highlight else 0xfff9df);
            }
            var buf: [16]u8 = undefined;
            g.center(.small, mid, top + h - 10, highlight, panel.shown(p, m.nearest(j), &buf), 0);
            ui.hit(left, top, cw - 1, h - 1, .{ .knob = key });
        }
    }
    g.rect(x + 8, y + 230, w - 16, 24, if (east) 0x0d1c26 else 0xd2cbb7);
    g.center(.small, x + @divTrunc(w, 2), y + 242, ink, legend(kind), 0);
    g.rect(x + 8, y + 261, w - 16, 1, rule);
    g.rect(x + 8, y + 311, w - 16, 1, rule);
    g.text(.small, x + w - 58, y + 276, ink, "IN");
    g.text(.small, x + 18, y + 320, ink, "OUT");
    g.rect(x + 8, y + 353, w - 16, 2, accent);
    if (kit.family(kind) == .daphne_ex) {
        for (0..6) |i| {
            const dx = 25 + @as(i32, @intCast(i)) * 12;
            g.rect(x + dx, y + 362, 7, 8, rule);
            g.rect(x + w - dx - 7, y + 362, 7, 8, rule);
        }
    }
    g.center(.small, x + @divTrunc(w, 2), y + 366, ink, skin.footer, 0);
    for ([_]i32{ x + 14, x + w - 14 }) |sx| {
        g.disc(f(sx * 2), f(2 * y + 366 * 2), 8, rule, 1);
        g.rect(sx - 3, y + 366, 6, 1, bg);
    }
}
pub fn jack(ui: *Ui, m: *const Module, j: Ui.Jack, at: [2]i32, name: []const u8, fits: bool) void {
    if (kit.family(Module.workshopOf(m.kind).?) == .daphne_ex) return daphne.jack(ui, m, j, at, name, fits);
    const g = &ui.screen;
    const skin = finish(Module.workshopOf(m.kind).?);
    const east = kit.family(Module.workshopOf(m.kind).?) != .vidar_e1;
    const cv = (if (j.output) m.about.out else m.about.in)[j.index].type == .cv;
    const tint: u32 = if (fits) 0x41e589 else if (cv) skin.accent else skin.mark;
    const a = f(2 * at[0]);
    const b = f(2 * at[1]);
    if (j.output) g.rect(at[0] - 13, at[1] - 13, 26, 26, if (east) paper else night);
    g.disc(a, b, 22, 0x0b1017, 1);
    g.disc(a, b, 19, tint, 1);
    g.disc(a, b, 10, 0x10131b, 1);
    g.center(.small, at[0], at[1] + 19, if (east) paper else night, name, 0);
    ui.hit(at[0] - 25, at[1] - 14, 50, 42, .{ .jack = j });
}
