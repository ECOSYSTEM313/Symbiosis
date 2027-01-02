//! Exercise the real mouse targets on the wide panels and the 3U faces.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Test = @import("tests.zig").Test;
const rack = Ui.rack;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const row = Session.rows - 2;
const effects = [_]Module.Kind{
    .ecofx4,       .harmonize80, .cut_bloom80,  .copper_air80, .dusk_choir80,
    .reel_mist80,  .horizon80,   .vesper80,     .glass_nave80, .canal_loop80,
    .tide_relay80, .fuzz701,     .wah701,       .arc_flange80, .boost701,
    .fuzz702,      .fuzz703,     .drive701,     .vibe701,      .chorus701,
    .fang_x,       .board_split, .board_return, .spiral_d2,    .cinder_x,
    .velvet_sky80,
};

fn setup() !Test {
    const t = try Test.init();
    t.ui.screen.resize(1360, 880);
    t.ui.side = false;
    t.ui.low = false;
    t.ui.view = .rack;
    return t;
}

// Reuse one drawing for all settings. A registered hit hidden behind a
// later overlay, or belonging to the rack strip, cannot satisfy this check.
fn center(ui: *const Ui, b: *const rack.Box, action: Ui.Action) ![2]i32 {
    for (ui.hits[b.first..b.end]) |*hit| {
        if (!std.meta.eql(action, hit.action)) continue;
        const x = hit.at.x + @divTrunc(hit.at.w, 2);
        const y = hit.at.y + @divTrunc(hit.at.h, 2);
        const top = ui.over(x, y) orelse continue;
        if (top == hit and ui.areas().main.has(x, y)) return .{ x, y };
    }
    return error.UnreachableSetting;
}

fn checkJacks(ui: *const Ui, b: *const rack.Box, m: *const Module) !void {
    for ([_]bool{ false, true }) |output| {
        var audio = false;
        for (if (output) m.about.out else m.about.in, 0..) |jack, i| {
            if (!m.shows(output, i)) continue;
            errdefer std.debug.print("jack {s} output={} index={d}\n", .{ jack.name, output, i });
            const at = rack.jackAt(m, b, output, i);
            const p = rack.project(ui, .{ .x = at[0], .y = at[1], .w = 1, .h = 1 });
            try expect(ui.areas().main.has(p.x, p.y));
            const hit = ui.over(p.x, p.y) orelse return error.UnreachableJack;
            try expect(hit.action == .jack);
            try equal(Ui.Jack{ .id = m.id, .index = @intCast(i), .output = output }, hit.action.jack);
            if (jack.type == .audio) audio = true;
        }
        try expect(audio);
    }
}

fn checkPanel(t: Test, m: *Module, plate: bool, zoom: i32) !void {
    const ui = t.ui;
    errdefer std.debug.print("{t}, 3U={}, zoom={d}%\n", .{ m.kind, plate, zoom });
    rack.mode(ui, t.s, .panels, plate);
    const main = ui.areas().main;
    rack.zoomAt(ui, t.s, main.x + 20, main.y + 20, @floatFromInt(zoom));
    rack.reveal(ui, t.s, m.id);
    ui.draw(t.s);
    const b = rack.box(ui, m.id) orelse return error.MissingPanel;
    try equal(plate, b.plate);
    try equal(zoom, ui.rack_zoom);
    try checkJacks(ui, b, m);

    var changed_choice = false;
    for (m.about.params, 0..) |p, i| {
        if (m.hides(i)) continue;
        errdefer std.debug.print("parameter {d} {s}\n", .{ i, p.name });
        const setting = Ui.Setting{ .id = m.id, .index = i };
        if (p.labels) |labels| {
            const back = try center(ui, b, .{ .choice = .{ .setting = setting, .by = -1 } });
            const next = try center(ui, b, .{ .choice = .{ .setting = setting, .by = 1 } });
            if (zoom == 75 and !changed_choice and labels.len > 1) {
                const before = m.get(i);
                ui.down(t.s, next[0], next[1], 1);
                ui.up(t.s, next[0], next[1]);
                try equal(@mod(before + 1, @as(i32, @intCast(labels.len))), m.get(i));
                ui.down(t.s, back[0], back[1], 1);
                ui.up(t.s, back[0], back[1]);
                try equal(before, m.get(i));
                changed_choice = true;
            }
        } else {
            _ = try center(ui, b, .{ .knob = setting });
        }
    }
    if (zoom == 75) {
        const mix = m.settingIndex("MIX") orelse return error.MissingMix;
        const at = try center(ui, b, .{ .knob = .{ .id = m.id, .index = mix } });
        ui.down(t.s, at[0], at[1], 1);
        try expect(ui.turns(.{ .id = m.id, .index = mix }));
        ui.move(t.s, at[0] - 300, at[1]);
        ui.up(t.s, at[0] - 300, at[1]);
        try equal(0, m.get(mix));
        ui.down(t.s, at[0], at[1], 2);
        ui.up(t.s, at[0], at[1]);
        try equal(m.begins(mix), m.get(mix));
    }
}

test "80s FX settings and jacks stay reachable on both panel styles and at reduced zoom" {
    const t = try setup();
    defer t.deinit();
    for (effects) |kind| {
        const m = try t.s.put(kind, row, t.s.strip().module.id);
        defer t.s.drop(m.id);
        for ([_]bool{ false, true }) |plate| {
            try checkPanel(t, m, plate, 100);
            try checkPanel(t, m, plate, 75);
        }
    }
}

test "80s FX audio cable connects by mouse and survives a panel style change" {
    const t = try setup();
    defer t.deinit();
    const from = try t.s.loose(0, .{ .kind = .harmonize80 }, row);
    const to = try t.s.loose(0, .{ .kind = .ecofx4 }, row);
    rack.mode(t.ui, t.s, .panels, true);
    rack.reveal(t.ui, t.s, from.id);
    const before = t.s.patch.cables.items.len;
    try t.pull(.{ .jack = .{ .id = from.id, .output = true, .index = 0 } }, .{ .jack = .{ .id = to.id, .output = false, .index = 0 } });
    try equal(before + 1, t.s.patch.cables.items.len);
    rack.mode(t.ui, t.s, .panels, false);
    rack.reveal(t.ui, t.s, to.id);
    t.ui.draw(t.s);
    const cable = t.s.patch.cables.items[before];
    try equal(from.id, cable.from);
    try equal(to.id, cable.to);
    try equal(0, cable.output);
    try equal(0, cable.input);
}

test "70s Pedals footswitch operates the same bypass in both rack layouts" {
    const t = try setup();
    defer t.deinit();
    const ui = t.ui;
    for ([_]Module.Kind{ .fuzz701, .wah701, .boost701, .fuzz702, .fuzz703, .drive701, .vibe701, .chorus701, .cinder_x, .fang_x, .spiral_d2 }) |kind| {
        const m = try t.s.put(kind, row, t.s.strip().module.id);
        defer t.s.drop(m.id);
        for ([_]bool{ true, false }) |plate| {
            rack.mode(ui, t.s, .panels, plate);
            rack.reveal(ui, t.s, m.id);
            ui.draw(t.s);
            const b = rack.box(ui, m.id) orelse return error.MissingPanel;
            const xy = try center(ui, b, .{ .power = m.id });
            ui.down(t.s, xy[0], xy[1], 1);
            ui.up(t.s, xy[0], xy[1]);
            try equal(plate, m.off.load(.monotonic));
        }
    }
}
