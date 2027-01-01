//! Each faceplate uses descriptor order for automation, labels and socket positions.
const Ui = @import("../../../app/ui.zig");
const Session = @import("../../../app/session.zig");
const Module = @import("../../module.zig");
const panel = @import("../../../app/ui/panel.zig");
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
pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const kind = Module.workshopOf(m.kind).?;
    const east = kit.east(kind);
    const bg: u32 = if (east) night else paper;
    const ink: u32 = if (east) 0xf5f0de else 0x1c2531;
    const accent: u32 = if (east) sea else brick;
    const rule: u32 = if (east) 0x476778 else 0x9d9a90;
    g.rect(x + 1, y + 23, w - 2, 356, bg);
    g.rect(x + 7, y + 29, w - 14, 2, accent);
    g.text(.body, x + 16, y + 37, ink, m.about.name);
    g.text(.small, x + w - 148, y + 39, accent, m.about.what);
    g.rect(x + 8, y + 55, w - 16, 1, rule);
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
        const highlight: u32 = if (east and j == 0) 0xffbf65 else if (!east and @mod(idx, cols) == 0) brick else if (east) sea else 0x205894;
        if (east) g.rect(left + 1, top + 1, cw - 3, h - 3, 0x203747) else if (@mod(idx, cols) > 0) g.rect(left, top + 6, 1, h - 12, rule);
        g.center(.small, mid, top + 11, ink, p.name, 0);
        panel.dot(ui, s, m, j, left + 6, top + 8);
        if (p.labels) |labels| {
            g.rect(left + 6, cy - 14, cw - 12, 28, highlight);
            g.center(.body, mid, cy, bg, labels[@intCast(m.nearest(j))], 0);
            const half = @divTrunc(cw, 2);
            for (0..2) |i| ui.hit(left + if (i == 0) @as(i32, 0) else half, top, half, h, .{ .choice = .{ .setting = key, .by = if (i == 0) -1 else 1 } });
            g.center(.small, mid, top + h - 11, ink, "<    >", 0);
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
    g.center(.small, x + @divTrunc(w, 2), y + 366, ink, if (east) "F A R A D A Y    /    1X" else "V I D A R    /    E1", 0);
    for ([_]i32{ x + 14, x + w - 14 }) |sx| {
        g.disc(f(sx * 2), f(2 * y + 366 * 2), 8, rule, 1);
        g.rect(sx - 3, y + 366, 6, 1, bg);
    }
}
pub fn jack(ui: *Ui, m: *const Module, j: Ui.Jack, at: [2]i32, name: []const u8, fits: bool) void {
    const g = &ui.screen;
    const east = kit.east(Module.workshopOf(m.kind).?);
    const cv = (if (j.output) m.about.out else m.about.in)[j.index].type == .cv;
    const tint: u32 = if (fits) 0x41e589 else if (east) if (cv) sea else 0xffbf65 else if (cv) 0xcc3927 else 0x225691;
    const a = f(2 * at[0]);
    const b = f(2 * at[1]);
    if (j.output) g.rect(at[0] - 13, at[1] - 13, 26, 26, if (east) paper else night);
    g.disc(a, b, 22, 0x0b1017, 1);
    g.disc(a, b, 19, tint, 1);
    g.disc(a, b, 10, 0x10131b, 1);
    g.center(.small, at[0], at[1] + 19, if (east) paper else night, name, 0);
    ui.hit(at[0] - 25, at[1] - 14, 50, 42, .{ .jack = j });
}
