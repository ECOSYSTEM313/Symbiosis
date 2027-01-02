//! The channel at the left of a horizontal rack, and a single row of
//! performance controls for each device. All edits go to the original panel.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const Module = @import("../../rack/module.zig");
const Drum = @import("../../rack/drum.zig");
const Label = @import("../../rack/label.zig");
const style = @import("style.zig");
const Eighties = @import("eighties.zig");
const Pedals = @import("pedals.zig");
const panel = @import("panel.zig");

pub const strip_w: i32 = 232;
pub const strip_h: i32 = 62;
pub const core_h: i32 = 84;

fn meter(g: *Screen, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const loud: f32 = @bitCast(m.level.load(.monotonic));
    const lit: i32 = @intFromFloat(@min(1, @sqrt(@max(0, loud) / 1.25)) * @as(f32, @floatFromInt(w)));
    g.rect(x, y, w, h, style.back);
    g.rect(x, y, lit, h, style.teal);
    const hot = @divTrunc(w * 3, 4);
    if (lit > hot) g.rect(x + hot, y, lit - hot, h, style.cv);
    const unity = @divTrunc(w * 89, 100);
    if (lit > unity) g.rect(x + unity, y, lit - unity, h, style.red);
    const tick = @max(6, @divTrunc(w, 48));
    var at = tick;
    while (at < w) : (at += tick) g.rect(x + at, y, 1, h, style.panel);
    g.rect(x + unity, y - 2, 1, h + 4, if (loud > 0.98) style.red else style.dim);
}

pub fn drawStrip(ui: *Ui, s: *const Session, i: usize, x: i32, y: i32, w: i32, h: i32) void {
    const master = i == s.strips.items.len;
    const m = if (master) s.out else s.strips.items[i].channel;
    const selected = i == Ui.devices.strip(ui, s);
    const ink = Ui.grid.colorAt(s, i);
    const g = &ui.screen;
    const c = Ui.Mix.Column{ .ui = ui, .s = s, .x = x, .y = y, .w = w };
    var buf: [Label.room + 8]u8 = undefined;
    const name = if (master) "Master" else s.title(i, &buf);
    const wide = w >= 520;
    const space = if (wide) std.math.clamp(@divTrunc(w, 4), 142, 300) else w - @as(i32, if (master) 18 else 84);
    g.rect(x, y, w, h, if (selected) style.raised else style.panel);
    g.frame(x, y, w, h, if (selected) ink else style.edge);
    g.rect(x, y, 4, h, ink);
    ui.hit(x, y, w, h, .{ .strip = i });
    const top: i32 = if (wide) 12 else if (h >= core_h) 8 else 6;
    g.text(.body, x + 12, y + top, ink, style.fit(name, style.body(space)));
    if (wide) {
        const kind: []const u8 = if (master) "MAIN OUT" else switch (s.strips.items[i].sort()) {
            .audio => "AUDIO",
            .midi => "MIDI",
            .back => "RETURN",
            .group => "GROUP",
        };
        g.text(.small, x + 12, y + top + 19, style.dim, kind);
    }
    if (!master) {
        const left = if (wide) space + 20 else w - 66;
        const row = if (wide) @divTrunc(h - 21, 2) else top - 2;
        c.toggle(m, 2, left, row, 26, "M", style.red);
        c.toggle(m, 3, left + 30, row, 26, "S", style.cv);
    }
    const left = if (wide) space + 88 else 10;
    const row = if (wide) @divTrunc(h - 22, 2) else if (h >= core_h) @as(i32, 34) else 28;
    const level = if (wide) @as(i32, 118) else @divTrunc(w - 26, 2) + 8;
    const right = left + level + 6;
    const pan = if (wide) 92 else w - right - 10;
    c.param(m, 0, left, row, level, "LEVEL", ink);
    if (master) {
        c.param(m, Module.Strip.output_trim, right, row, pan, "TRIM dB", ink);
    } else {
        c.param(m, 1, right, row, pan, "PAN", ink);
    }
    if (wide) {
        const start = right + pan + 16;
        meter(g, m, x + start, y + @divTrunc(h, 2) - 5, w - start - 14, 10);
    } else if (h >= core_h) {
        meter(g, m, x + 10, y + h - 18, w - 20, 8);
    } else {
        meter(g, m, x + 10, y + h - 8, w - 20, 4);
    }
}

const Row = struct {
    indices: [8]usize = undefined,
    count: usize = 0,
    units: i32 = 0,

    fn span(m: *const Module, i: usize) i32 {
        return if (m.about.params[i].labels == null) 1 else 2;
    }
    fn add(r: *Row, m: *const Module, i: usize, limit: i32) void {
        if (m.hides(i) or r.units + span(m, i) > limit) return;
        if (std.mem.findScalar(usize, r.indices[0..r.count], i) != null) return;
        r.indices[r.count] = i;
        r.count += 1;
        r.units += span(m, i);
    }
    fn choose(m: *const Module) Row {
        var r = Row{};
        if (m.kind == .drums) {
            for ([_]usize{ Drum.level, Drum.side, Drum.choke, Drum.attack, Drum.sustain }) |base|
                r.add(m, Drum.control(base, m.chosen), 8);
            return r;
        }
        if (m.state == .protein) {
            const p = m.state.protein;
            for (p.order[0..@min(8, p.many)]) |i| r.add(m, i, 8);
            return r;
        }
        // The most useful gesture varies by instrument. Leave room at the
        // right for the wet control, even when it is last on a long panel.
        const preferred: []const []const u8 = switch (m.kind) {
            .cl1_morph => &.{ "MORPH", "CUTOFF", "RESO", "FM DEPTH", "SUB", "ATTACK", "RELEASE", "LEVEL" },
            .grain => &.{ "POSITION", "SPRAY", "SIZE", "DENSITY", "SCAN", "TUNE", "Freeze" },
            .sh101 => &.{ "CUTOFF", "RESO", "VCF ENV", "ATTACK", "DECAY", "SUSTAIN", "RELEASE", "VOLUME" },
            .keys => &.{ "ENGINE", "HARDNESS", "LIFE", "BARK", "DAMP", "RELEASE", "VOLUME" },
            .mallet => &.{ "BODY A", "HARDNESS", "A LIFE", "A WARP", "BRIGHT", "VOLUME" },
            .helix_f8 => &.{ "ALGO A", "MORPH", "INDEX", "FEEDBACK", "CUTOFF", "RELEASE", "VOLUME" },
            .artemis, .octavia, .traveler, .leto, .ceres => &.{ "CUTOFF", "RES", "SWEEP", "ATTACK", "RELEASE", "TOUCH", "WET", "VOLUME" },
            .ion_p8 => &.{ "A CUTOFF", "A RES", "B CUTOFF", "X-MOD", "DRIFT", "MACRO 1", "MACRO 2", "VOLUME" },
            .sample_keys => &.{ "CUTOFF", "RESO", "ATTACK", "DECAY", "SUSTAIN", "RELEASE", "VIBRATO", "VOLUME" },
            .wave16 => &.{ "A FRAME", "B FRAME", "A AMOUNT", "CROSS DEPTH", "CUTOFF", "RESONANCE", "MACRO 1", "VOLUME" },
            .mega_parsec => &.{ "A/B MIX", "BUS TONE", "BUS DRIVE", "ATTACK", "DECAY", "SUSTAIN", "RELEASE", "VOLUME" },
            .filter, .z1_filter => &.{ "MODEL", "CUTOFF", "RESO", "DRIVE" },
            .eq8 => &.{ "FREQ 1", "GAIN 1", "FREQ 2", "GAIN 2", "FREQ 3", "GAIN 3", "FREQ 4", "GAIN 4" },
            .eq3 => &.{ "LOW", "MID", "HIGH", "LOW HZ", "HIGH HZ" },
            .compressor => &.{ "THRESH", "RATIO", "ATTACK", "RELEASE", "GAIN DB" },
            .saturator => &.{ "CURVE", "DRIVE DB", "BIAS", "COLOR DB", "OUT DB" },
            .c4_forge => &.{ "CIRCUIT", "DRIVE DB", "BIAS", "PROTECT", "OUT DB", "MIX" },
            .d1_pressure => &.{ "INPUT DB", "RATIO", "ATTACK MS", "RELEASE MS", "OUT DB", "MIX" },
            .c3_dynamics => &.{ "CIRCUIT", "DRIVE DB", "MEMORY", "SAG", "HEAT", "MIX" },
            .c2_saturation => &.{ "CIRCUIT", "DRIVE DB", "CHARACTER", "POS START", "NEG START", "MIX" },
            .rev => &.{ "WALLS", "FLOOR", "CEILING", "RESONANCE", "DECAY", "MIX" },
            .ecofx4 => &.{ "PATCH", "MOTION", "FEEDBACK", "BALANCE", "TIME" },
            .harmonize80 => &.{ "MODE", "FINE L", "FINE R", "SHIFT L", "SHIFT R" },
            .copper_air80 => &.{ "MODE", "SPEED", "DEPTH", "WIDTH", "CROSS" },
            .cut_bloom80 => &.{ "SHAPE", "LENGTH MS", "PRE MS", "DENSITY", "CONTOUR" },
            .dusk_choir80 => &.{ "MODE", "RATE HZ", "DEPTH", "DELAY MS", "ROOM" },
            .tide_relay80 => &.{ "MODE", "TIME MS", "FEEDBACK", "DUCK", "CENTS" },
            .fuzz701 => &.{ "CORE", "FUZZ", "TONE", "SAG", "LEVEL DB" },
            .board_split => &.{ "MODE", "NEXT", "SPLIT HZ", "SEND A", "SEND B" },
            .board_return => &.{ "MODE", "PHASE B", "WIDTH", "LEVEL DB", "MIX" },
            .boost701 => &.{ "CORE", "BOOST", "PICKUP K", "TEMP C", "LEVEL DB" },
            .fuzz702 => &.{ "CORE", "FUZZ", "GUITAR", "BATTERY V", "LEVEL DB" },
            .fuzz703 => &.{ "CORE", "SUSTAIN", "TONE", "FLAT", "LEVEL DB" },
            .drive701 => &.{ "CORE", "DRIVE", "FILTER", "SLEW", "LEVEL DB" },
            .vibe701 => &.{ "CORE", "RATE HZ", "DEPTH", "BIAS", "WIDTH" },
            .chorus701 => &.{ "CORE", "RATE HZ", "DEPTH", "DELAY MS", "WIDTH" },
            .fang_x => &.{ "CORE", "GAIN", "TIGHT", "GATE", "MID DB", "MIX" },
            .loop_loom => &.{ "QUANT", "REVERSE", "MONITOR", "LOOP DB", "FEEDBACK" },
            .cinder_x => &.{ "CORE", "PRE", "EQ", "DRIVE", "TONE", "MIX" },
            .spiral_d2 => &.{ "ROUTE", "A CORE", "B CORE", "BALANCE", "DUCK", "MIX" },
            .velvet_sky80 => &.{ "MODE", "RATE HZ", "DEPTH", "WIDTH", "PROTECT", "MIX" },
            .arc_flange80 => &.{ "MODE", "CENTER MS", "RATE HZ", "DEPTH", "FEEDBACK" },
            .wah701 => &.{ "CORE", "BASE HZ", "SENS", "SWEEP", "PEAK" },
            .canal_loop80 => &.{ "MODE", "TIME MS", "PITCH", "GRAB", "RETRIG" },
            .glass_nave80 => &.{ "MODE", "DECAY MS", "SIZE", "MOTION", "HOLD" },
            .reel_mist80 => &.{ "STATE", "PLAY", "LENGTH MS", "PITCH", "FEEDBACK" },
            .cl1_memory => &.{ "MODE", "LOW GRID", "MID GRID", "HIGH GRID", "SENSE", "MIX" },
            .cl1_repeat => &.{ "MODE", "GRID", "BAND", "PLAY", "SENSE", "MIX" },
            .slice_x4 => &.{ "RATE", "SWING", "PITCH", "CUTOFF", "SPECTRAL", "REVERB", "MIX", "VOLUME" },
            .beat_repeat => &.{ "INTERVAL", "OFFSET", "GATE", "GRID", "CHANCE", "PITCH" },
            .shift_r8 => &.{ "SYNC", "STEPS", "MODE", "REVERSE", "FEEDBACK", "GLIDE MS", "RATE HZ" },
            .fan_q7 => &.{ "SHIFT", "SPREAD", "ROTATE", "LIMIT" },
            .shuffle_s6 => &.{ "SYNC", "PAIRS", "SWING", "WIDTH", "OFFSET", "RATE HZ" },
            .stutter_p4 => &.{ "SYNC", "STEPS", "REPEATS", "REVERSE", "WIDTH", "OFFSET" },
            .polar_j2 => &.{ "TURN", "CV AMT", "X GAIN", "Y GAIN" },
            .compand_c8 => &.{ "CURVE", "LAW", "BITS", "DECODE" },
            .gate_echo_d4 => &.{ "SYNC", "TIME MS", "CV AMT", "DRY" },
            .ricochet => &.{ "SYNC", "TIME MS", "BOUNCES", "REBOUND", "DECAY", "WIDTH" },
            .flecks => &.{ "GRID", "CHANCE", "SIZE MS", "SCATTER", "REVERSE", "PITCH" },
            .echo => &.{ "SYNC", "TIME MS", "FEEDBACK", "HIGH CUT", "DRIVE", "WIDTH" },
            .reverb => &.{ "DECAY MS", "SIZE", "PRE MS", "DAMP HZ", "WIDTH" },
            else => &.{ "CUTOFF", "RESO", "ATTACK", "DECAY", "SUSTAIN", "RELEASE", "DRIVE", "WET", "FEEDBACK", "DEPTH", "RATE HZ", "AMOUNT", "TONE" },
        };
        const mix = m.settingIndex("MIX");
        const wet: i32 = if (mix) |i| if (m.hides(i)) 0 else span(m, i) else 0;
        for (preferred) |name| {
            if (m.settingIndex(name)) |i| r.add(m, i, 8 - wet);
            if (r.units + wet == 8) break;
        }
        // Fill the remaining space in panel order. An empty CV jack's depth
        // is rarely a useful performance control on its own.
        for (m.about.params, 0..) |p, i| {
            if (r.units + wet >= 6) break;
            if (i == mix or std.mem.eql(u8, p.name, "CV AMT")) continue;
            r.add(m, i, 6 - wet);
        }
        if (mix) |i| r.add(m, i, 8);
        return r;
    }
};

pub fn coreWidth(m: *const Module) i32 {
    return @max(3, Row.choose(m).units) * panel.unit + 10;
}

pub fn drawCore(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const focused = ui.focus == .device and ui.focus.device == m.id;
    const power = m.switches();
    const off = power and m.off.load(.monotonic);
    const ink = if (off) style.dim else style.colorFor(m);
    g.rect(x, y, w, core_h, style.panel);
    g.rect(x, y, w, 24, style.raised);
    if (Pedals.forKind(m.kind)) |f| f.shell(g, x, y, w, core_h);
    if (Eighties.forKind(m.kind)) |fx| fx.panel(g, x, y, w, core_h);
    g.frame(x, y, w, core_h, if (focused) ink else style.edge);
    g.rect(x, y, 4, 24, ink);
    ui.hit(x, y, w, 24, .{ .rack_open = m.id });
    const left = x + @as(i32, if (power) 30 else 10);
    if (power) {
        panel.power(ui, x + 16, y + 12, off);
        ui.hit(x + 5, y + 1, 22, 22, .{ .power = m.id });
    }
    var right = x + w - 28;
    if (Ui.PolyVintage.supports(m.kind)) {
        ui.small(right - 58, y + 2, 56, 20, "EXPAND", Ui.PolyVintage.paint(m.kind).accent, false, .{ .poly_edit = .{ .id = m.id, .op = .open } });
        right -= 62;
    }
    if (Ui.Lab.Starters.onPanel(s, m)) |source| {
        g.center(.small, right - 17, y + 12, style.teal, "LAB+", 0);
        ui.hit(right - 34, y + 1, 34, 22, .{ .lab = .{ .derive = source } });
        right -= 36;
    }
    var short: [64]u8 = undefined;
    const title = style.brief(&short, m.title(), style.body(right - left));
    g.text(.body, left, y + 5, if (off) style.dim else style.bright, title);
    var buf: [24]u8 = undefined;
    const what = if (m.kind == .drums) style.print(&buf, "PAD {d}", .{m.chosen + 1}) else m.about.what;
    const at = left + Screen.measure(.body, title, 0) + 10;
    if (at + Screen.measure(.small, what, 0) <= right) g.text(.small, at, y + 6, style.dim, what);
    style.arrow(g, x + w - 13, y + 12, false, ink);
    const row = Row.choose(m);
    if (row.count == 0) {
        ui.small(x + 8, y + 40, w - 16, 24, "OPEN DEVICE", ink, false, .{ .rack_open = m.id });
        return;
    }
    var cursor = x + @divTrunc(w - row.units * panel.unit, 2);
    for (row.indices[0..row.count]) |i| {
        panel.setting(ui, s, m, i, cursor, y + 28);
        cursor += Row.span(m, i) * panel.unit;
    }
}

const Test = @import("tests.zig").Test;
const expect = std.testing.expect;

fn answers(ui: *const Ui, action: Ui.Action) bool {
    for (ui.hits[0..ui.count]) |h| if (std.meta.eql(h.action, action)) {
        const top = ui.over(h.at.x + @divTrunc(h.at.w, 2), h.at.y + @divTrunc(h.at.h, 2)) orelse continue;
        if (std.meta.eql(top.action, action)) return true;
    };
    return false;
}

test "horizontal rack strips select tracks and master with separate level, pan, mute and solo targets" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.whole();
    for ([_]i32{ strip_w, 520, 940 }, [_]i32{ core_h, strip_h, strip_h }) |w, h| {
        for ([_]usize{ 0, s.strips.items.len }) |i| {
            ui.count = 0;
            drawStrip(ui, s, i, 0, 0, w, h);
            try expect(std.meta.eql((ui.over(18, 14) orelse return error.MissingTitle).action, Ui.Action{ .strip = i }));
            const master = i == s.strips.items.len;
            const id = if (master) s.out.id else s.strips.items[i].channel.id;
            try expect(answers(ui, .{ .knob = .{ .id = id, .index = 0 } }));
            try expect(answers(ui, .{ .knob = .{ .id = id, .index = if (master) Module.Strip.output_trim else 1 } }));
            for (2..4) |k| try expect(answers(ui, .{ .choice = .{ .setting = .{ .id = id, .index = k }, .by = 1 } }) != master);
        }
    }
}

test "core panels keep useful knobs, choices, bypass and device titles in one row" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    ui.whole();
    const cases = [_]struct { Module.Kind, []const []const u8 }{
        .{ .grain, &.{ "POSITION", "DENSITY", "Freeze" } },
        .{ .filter, &.{ "MODEL", "CUTOFF", "RESO", "DRIVE", "MIX" } },
        .{ .sh101, &.{ "ATTACK", "DECAY", "SUSTAIN", "RELEASE" } },
        .{ .keys, &.{ "ENGINE", "HARDNESS", "LIFE", "BARK", "DAMP", "RELEASE", "VOLUME" } },
        .{ .mallet, &.{ "BODY A", "HARDNESS", "A LIFE", "A WARP", "BRIGHT", "VOLUME", "MIX" } },
        .{ .echo, &.{ "SYNC", "FEEDBACK", "MIX" } },
        .{ .beat_repeat, &.{ "GRID", "CHANCE" } },
        .{ .drums, &.{ "LEVEL 17", "PAN 17", "CHOKE 17" } },
    };
    for (cases) |case| {
        const m = try t.s.patch.add(case[0]);
        if (m.kind == .drums) m.chosen = 16;
        const w = coreWidth(m);
        try expect(w <= 410);
        ui.count = 0;
        drawCore(ui, t.s, m, 0, 0, w);
        try expect(answers(ui, .{ .rack_open = m.id }));
        try expect(answers(ui, .{ .power = m.id }) == m.switches());
        for (case[1]) |name| {
            const i = m.settingIndex(name) orelse return error.MissingParameter;
            const k = Ui.Setting{ .id = m.id, .index = i };
            if (m.about.params[i].labels != null) {
                try expect(answers(ui, .{ .choice = .{ .setting = k, .by = -1 } }));
                try expect(answers(ui, .{ .choice = .{ .setting = k, .by = 1 } }));
            } else try expect(answers(ui, .{ .knob = k }));
        }
        for (ui.hits[0..ui.count]) |hit| {
            try expect(hit.at.x >= 0 and hit.at.x + hit.at.w <= w);
            try expect(hit.at.y >= 0 and hit.at.y + hit.at.h <= core_h);
        }
    }
}
