//! The front panel shares normal rack gestures, parameter IDs and modulation
//! marks. Only the camera onto those parameters belongs to this view.
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const P = Module.Parsec.P;
const Patches = Module.Parsec.Patches;
const panel = @import("panel.zig");
const style = @import("style.zig");
const Reins = @import("reins.zig");

pub const w: i32 = 960;
const left = 222;
const width = w - left - 2;
const aqua = 0x55e1d0;
const lilac = 0xc49aff;
const amber = 0xffbb6b;
const blue = 0x75b8ff;
const ink = 0x0d111c;
const tile = 0x1c2231;
const rail = 0x384357;
const Tab = enum { main, slot, body, slot_env, envelope, filters, delays, net, lfo, mod, steps, arp, presets };
const tabs = [_][]const u8{ "MAIN", "SLOT", "BODY", "SLOT ENV", "MAIN ENV", "FILTERS", "DELAYS", "NET", "LFO", "MOD", "STEPS", "ARP", "PRESETS" };
const What = enum { tab, slot, row, patch };
pub const Action = struct { id: u32, what: What, value: usize };

fn tabAt(i: usize) Tab {
    return @fromBackingInt(@intCast(@min(i, tabs.len - 1)));
}
fn bank(i: usize) u32 {
    return if (i == 0) aqua else lilac;
}
fn int(i: usize) i32 {
    return @intCast(i);
}

pub fn press(ui: *Ui, s: *Session, a: Action) void {
    const m = s.patch.find(a.id) orelse return;
    if (m.state != .mega_parsec) return;
    const view = m.state.mega_parsec;
    switch (a.what) {
        .tab => {
            view.tab = @min(a.value, tabs.len - 1);
            view.row = 0;
        },
        .slot => {
            view.slot = @min(a.value, P.keys.len - 1);
            switch (tabAt(view.tab)) {
                .body, .slot_env => {},
                else => view.tab = @backingInt(Tab.slot),
            }
            view.row = 0;
        },
        .row => view.row = a.value,
        .patch => {
            if (a.value >= Patches.names.len) return;
            Patches.load(m, a.value);
            view.preset = a.value;
            s.balance();
            ui.mark(s);
        },
    }
    ui.count = 0;
}

const Panel = struct {
    ui: *Ui,
    s: *const Session,
    m: *const Module,
    x: i32,
    y: i32,
    span: i32 = width,

    fn button(c: Panel, x: i32, y: i32, wide: i32, h: i32, title: []const u8, color: u32, on: bool, what: What, value: usize) void {
        const g = &c.ui.screen;
        g.rect(x + 1, y + 1, wide - 2, h - 2, if (on) color else tile);
        g.center(.small, x + @divTrunc(wide, 2), y + @divTrunc(h, 2), if (on) ink else color, title, 0);
        c.ui.hit(x, y, wide, h, .{ .parsec = .{ .id = c.m.id, .what = what, .value = value } });
    }

    fn header(c: Panel, tab: Tab, focus: usize) void {
        const view = c.m.state.mega_parsec;
        const g = &c.ui.screen;
        const x = c.x - left + 2;
        const y = c.y - 22;
        const index = view.preset;
        const n = Patches.names.len;
        const title = if (index < n) Patches.names[index] else "MEGAPARSEC";
        c.button(x, y, 24, 20, "<", amber, false, .patch, if (index < n) (index + n - 1) % n else n - 1);
        c.button(x + 24, y, 168, 20, title, amber, tab == .presets, .tab, @backingInt(Tab.presets));
        c.button(x + 192, y, 24, 20, ">", amber, false, .patch, if (index < n) (index + 1) % n else 0);
        for (P.keys, 0..) |key, i| {
            const px = x + int(i % 4) * 54;
            const py = c.y + int(i / 4) * 42;
            const level = c.m.nearest(P.slot(i, .level));
            const engine = c.m.nearest(P.slot(i, .engine));
            const active = engine > 0 and level > 0;
            const color = bank(i / 4);
            const fill: u32 = if (!active) style.deep else if (i < 4) 0x153637 else 0x302646;
            g.rect(px + 1, py + 1, 52, 40, fill);
            if (focus == i) g.frame(px + 1, py + 1, 52, 40, color);
            g.center(.small, px + 27, py + 10, if (active or focus == i) color else style.dim, key, 1);
            const engine_name = if (engine == @backingInt(P.Engine.wavetable)) "Wave" else P.engines[@intCast(engine)];
            g.center(.small, px + 27, py + 24, if (active) style.bright else style.dim, engine_name, 0);
            g.rect(px + 6, py + 34, 42, 2, rail);
            if (active) g.rect(px + 6, py + 34, @max(1, @divTrunc(42 * level, 100)), 2, color);
            c.ui.hit(px, py, 54, 42, .{ .parsec = .{ .id = c.m.id, .what = .slot, .value = i } });
        }
        for (tabs, 0..) |label, i| {
            const t = tabAt(i);
            const color: u32 = switch (t) {
                .main, .envelope => style.bright,
                .slot, .body, .slot_env => bank(focus / 4),
                .filters, .delays, .net => blue,
                .lfo, .mod, .steps => lilac,
                .arp, .presets => amber,
            };
            const x0 = @divTrunc(int(i) * width, int(tabs.len));
            const x1 = @divTrunc(int(i + 1) * width, int(tabs.len));
            c.button(c.x + x0, y, x1 - x0, 20, label, color, t == tab, .tab, i);
        }
    }

    /// The selector sits at the left of paged controls so that the previous
    /// and next buttons remain together even in a scrolled rack.
    fn pages(c: *Panel, count: usize, label: []const u8, color: u32) usize {
        const page = c.m.state.mega_parsec.row % count;
        var buf: [16]u8 = undefined;
        const pos = style.print(&buf, "{d}/{d}", .{ page + 1, count });
        c.ui.screen.center(.small, c.x + 32, c.y + 13, color, label, 0);
        c.ui.screen.center(.small, c.x + 32, c.y + 31, style.bright, pos, 0);
        c.button(c.x, c.y + 43, 31, 40, "<", color, false, .row, (page + count - 1) % count);
        c.button(c.x + 31, c.y + 43, 31, 40, ">", color, false, .row, (page + 1) % count);
        c.x += 64;
        c.span -= 64;
        return page;
    }

    fn cell(c: Panel, row: usize, col: usize, cols: usize, i: usize, name: []const u8, color: u32) void {
        const x = c.x + @divTrunc(c.span * int(col), int(cols));
        const y = c.y + 42 * int(row);
        const wide = c.x + @divTrunc(c.span * int(col + 1), int(cols)) - x;
        const mid = x + @divTrunc(wide, 2);
        const ui = c.ui;
        const g = &ui.screen;
        const p = &c.m.about.params[i];
        const k = Ui.Setting{ .id = c.m.id, .index = i };
        const hot = ui.turns(k);
        g.rect(x + 1, y + 1, wide - 2, 40, if (hot) style.raised else tile);
        var buf: [16]u8 = undefined;
        const value = panel.valueOf(c.m, i, &buf);
        if (p.labels != null) {
            g.center(.small, mid, y + 11, style.dim, style.fit(name, style.small(wide - 6)), 0);
            g.rect(x + 4, y + 19, wide - 8, 19, ink);
            g.center(.small, x + 9, y + 28, color, "<", 0);
            g.center(.small, x + wide - 9, y + 28, color, ">", 0);
            g.center(.small, mid, y + 28, style.bright, style.fit(value, style.small(wide - 24)), 0);
            ui.hit(x, y, mid - x, 42, .{ .choice = .{ .setting = k, .by = -1 } });
            ui.hit(mid, y, x + wide - mid, 42, .{ .choice = .{ .setting = k, .by = 1 } });
        } else {
            const from = if (p.min < 0) c.m.shareAt(i, 0) else 0;
            g.knob(x + 19, y + 21, true, from, c.m.shareAt(i, c.m.heard(i)), rail, color);
            const tx = mid + 16;
            g.center(.small, tx, y + 13, if (hot) style.bright else 0xb2bacd, style.fit(name, style.small(wide - 36)), 0);
            g.center(.small, tx, y + 29, color, value, 0);
            ui.hit(x, y, wide, 42, .{ .knob = k });
        }
        if (Reins.mark(ui, c.s, c.m, i)) |has| g.frame(x + 1, y + 1, wide - 2, 40, if (has) style.teal else style.off);
        panel.dot(ui, c.s, c.m, i, x + wide - 5, y + 6);
    }

    fn line(c: Panel, row: usize, indices: []const usize, names: ?[]const []const u8, color: u32) void {
        for (indices, 0..) |i, j| c.cell(row, j, indices.len, i, if (names) |labels| labels[j] else c.m.about.params[i].name, color);
    }

    fn slotPage(c: Panel, i: usize) void {
        const color = bank(i / 4);
        const engine: P.Engine = @fromBackingInt(@intCast(c.m.nearest(P.slot(i, .engine))));
        const labels: [5][]const u8 = switch (engine) {
            .space => .{ "FIELD", "DENSITY", "MORPH", "WARP", "PATH" },
            .va => .{ "MODEL", "SHAPE", "WIDTH", "FOLD", "DETUNE" },
            .wavetable => .{ "WARP", "FRAME", "AMOUNT", "DETUNE", "SPREAD" },
            .granular => .{ "BODY", "POSITION", "SIZE", "DENSITY", "SPRAY" },
            .terrain => .{ "PATH", "X POS", "Y POS", "RADIUS", "ROTATE" },
            .fm => .{ "ALGORITHM", "INDEX", "MORPH", "RATIO", "OP FEED" },
            else => .{ "VARIANT", "TONE", "MORPH", "DETAIL", "AUX" },
        };
        c.line(0, &.{ P.slot(i, .engine), P.slot(i, .level), P.slot(i, .pan), P.slot(i, .tune), P.slot(i, .fine), P.extra(i, .variant), P.extra(i, .mode) }, &.{ "ENGINE", "LEVEL", "PAN", "TUNE", "FINE", labels[0], "FILTER" }, color);
        c.line(1, &.{ P.slot(i, .tone), P.slot(i, .morph), P.slot(i, .detail), P.slot(i, .aux), P.slot(i, .cutoff), P.extra(i, .reso), P.extra(i, .sweep) }, &.{ labels[1], labels[2], labels[3], labels[4], "CUTOFF", "RESONANCE", "SWEEP" }, color);
    }

    fn envelopes(c: Panel, base: usize) void {
        c.line(0, &.{ base, base + 1, base + 2, base + 3, base + 8, base + 9 }, &.{ "A ATTACK", "A DECAY", "A SUSTAIN", "A RELEASE", "A/B MIX", "VEL MIX" }, aqua);
        c.line(1, &.{ base + 4, base + 5, base + 6, base + 7, base + 10 }, &.{ "B ATTACK", "B DECAY", "B SUSTAIN", "B RELEASE", "KEY MIX" }, lilac);
    }

    fn network(c: *Panel) void {
        const src = c.pages(P.nodes.len, "FROM", blue);
        for (P.nodes, 0..) |name, j| {
            var buf: [16]u8 = undefined;
            c.cell(0, j, 8, P.matrix(src, j), style.print(&buf, "{s}>{s}", .{ P.nodes[src], name }), blue);
        }
        c.cell(0, 6, 8, P.master(.energy), "ENERGY", amber);
        c.cell(0, 7, 8, P.master(.tone), "TONE", amber);
        for (0..9) |j| {
            const i = P.master(.drive) + j;
            c.cell(1, j, 9, i, if (j == 0) "DRIVE" else c.m.about.params[i].name, aqua);
        }
    }

    fn modulators(c: *Panel, is_lfo: bool) void {
        const count: usize = if (is_lfo) P.count_lfo else P.count_mod;
        const page = c.pages((count + 3) / 4, if (is_lfo) "LFO" else "ROUTES", lilac);
        const names = if (is_lfo) [_][]const u8{ "WAVE", "HZ", "SYNC", "DEPTH" } else [_][]const u8{ "SOURCE", "SLOT", "DEST", "DEPTH" };
        for (0..4) |j| {
            const index = page * 4 + j;
            if (index >= count) break;
            const first = if (is_lfo) P.lfo(index, .wave) else P.route(index, .source);
            const cols: usize = if (count - page * 4 < 4) 4 else 8;
            const row = j % 2;
            for (names, 0..) |name, k| {
                var buf: [16]u8 = undefined;
                const caption = if (k == 0) style.print(&buf, "{d} {s}", .{ index + 1, name }) else name;
                c.cell(row, (j / 2) * 4 + k, cols, first + k, caption, bank(j / 2));
            }
        }
    }

    fn steps(c: *Panel) void {
        const page = c.pages(4, "LANE", lilac);
        const base = P.lane(page);
        const len = c.m.nearest(base + 1);
        const g = &c.ui.screen;
        var rail_controls = c.*;
        rail_controls.span = 96;
        rail_controls.cell(0, 0, 1, base, "SYNC", lilac);
        rail_controls.cell(1, 0, 1, base + 1, "LENGTH", lilac);
        for (0..P.step_count) |j| {
            const x = c.x + 96 + int(j) * 36;
            const y = c.y;
            const i = base + 2 + j;
            const v = c.m.nearest(i);
            const color: u32 = if (int(j) >= len) style.off else if (v < 0) lilac else aqua;
            const h = @divTrunc(24 * v, 100);
            var buf: [16]u8 = undefined;
            g.rect(x + 1, y + 1, 34, 82, if ((j / 4) % 2 == 0) tile else style.deep);
            g.center(.small, x + 18, y + 10, if (int(j) >= len) style.off else style.dim, style.print(&buf, "{d}", .{j + 1}), 0);
            g.rect(x + 5, y + 42, 26, 1, rail);
            g.rect(x + 10, y + 42 - @max(0, h), 16, @max(1, @as(i32, @intCast(@abs(h)))), color);
            g.center(.small, x + 18, y + 74, color, style.print(&buf, "{d}", .{v}), 0);
            if (Reins.mark(c.ui, c.s, c.m, i)) |has| g.frame(x + 1, y + 1, 34, 82, if (has) style.teal else style.off);
            panel.dot(c.ui, c.s, c.m, i, x + 29, y + 7);
            c.ui.hit(x, y, 36, 84, .{ .knob = .{ .id = c.m.id, .index = i } });
        }
    }
};

pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
    const view = m.state.mega_parsec;
    const tab = tabAt(view.tab);
    const i = @min(view.slot, P.keys.len - 1);
    var c = Panel{ .ui = ui, .s = s, .m = m, .x = x + left, .y = y + 23 };
    ui.screen.rect(x, y, w, 108, ink);
    c.header(tab, i);
    switch (tab) {
        .main => {
            for (0..14) |j| c.cell(j / 7, j % 7, 7, j, m.about.params[j].name, if (j < 7) aqua else lilac);
        },
        .slot => c.slotPage(i),
        .body => {
            c.line(0, &.{ P.slot(i, .feedback), P.slot(i, .damping), P.extra(i, .exciter), P.extra(i, .invert), P.extra(i, .wet), P.extra(i, .drone) }, &.{ "FEEDBACK", "DAMPING", "EXCITER", "POLARITY", "WET", "SUSTAINER" }, bank(i / 4));
            c.line(1, &.{ P.extra(i, .drift), P.extra(i, .drive), P.extra(i, .noise), P.extra(i, .clock), P.extra(i, .spread), P.extra(i, .live) }, &.{ "DRIFT", "DRIVE", "NOISE", "CLOCK", "SPREAD", "INPUT" }, bank(i / 4));
        },
        .slot_env => c.envelopes(P.extra(i, .a)),
        .envelope => c.envelopes(P.main(.env_a)),
        .filters, .delays => {
            const filters = tab == .filters;
            for (0..2) |row| {
                const first = if (filters) P.filter(row, .mode) else P.delay(row, .time);
                for (0..7) |j| c.cell(row, j, 8, first + j, m.about.params[first + j].name, bank(row));
                const path = if (filters) P.master(.routing) else P.master(.delay_mode);
                c.cell(row, 7, 8, path + row, if (row == 0) "PATH" else if (filters) "A/B MIX" else "LOOP SEND", blue);
            }
        },
        .net => c.network(),
        .lfo, .mod => c.modulators(tab == .lfo),
        .steps => c.steps(),
        .arp => {
            c.cell(0, 0, 5, P.main(.arp), "ARP", amber);
            for (P.arp_params, 0..) |p, j| c.cell((j + 1) / 5, (j + 1) % 5, if (j < 4) 5 else 4, P.arp_start + j, p.name, amber);
        },
        .presets => {
            for (Patches.names, 0..) |name, j| c.button(c.x + int(j % 6) * 122, c.y + int(j / 6) * 42, 122, 42, name, if (j < 6) aqua else lilac, j == view.preset, .patch, j);
        },
    }
}
