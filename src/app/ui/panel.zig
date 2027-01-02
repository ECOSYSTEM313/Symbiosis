//! The knobs, choices and pads of one module. The rack and the device view
//! show the same ones.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Recorder = @import("../recorder.zig");
const Module = @import("../../rack/module.zig");
const Drum = @import("../../rack/drum.zig");
const DrumKeys = @import("drum_keys.zig");
const chrono = @import("clip");
const drums = @import("drums");
const Label = @import("../../rack/label.zig");
const style = @import("style.zig");
const Eighties = @import("eighties.zig");
const Pedals = @import("pedals.zig");
const stick = @import("stick.zig");
const gauge = @import("gauge.zig");
const motion = @import("motion.zig");
const bars = @import("bars.zig");
const grid = @import("treads.zig");
const Packs = @import("pack.zig");
const Reins = @import("reins.zig");
const Zones = @import("zones.zig");
const Courier = @import("courier.zig");
const Pigeon = @import("pigeon.zig");
const Stacks = @import("stacks.zig");
const Plugin = Module.Plugin;
const fit = style.fit;

/// A knob takes one unit, and a choice two. This many points each.
pub const unit = 50;
pub const line = 54;
/// The picture of a sample below the knobs.
pub const sample = 44;
pub const Cell = struct { x: i32, row: i32, index: usize };

/// Pads, the settings of the one that is chosen, and those of its synth.
pub const pads = struct {
    const step = 59;
    const h = 30;
    const controls = 44 + 4 * step + 8;
    const keys = controls + 4 * unit + 8;
    const inserts = keys + DrumKeys.width + 36;
    pub const synth = inserts + 168;
    /// Wide enough for the synth with the most knobs.
    pub const w = synth + 18 * unit + 8;
    pub const tall = 2 * line + sample;
    fn at(x: i32, y: i32, i: usize) [2]i32 {
        const k: i32 = @intCast(i);
        // The kick is at the bottom left, as on hardware.
        return .{ x + 44 + @mod(k, 4) * step, y + (3 - @divTrunc(k, 4)) * h };
    }
};
/// Lays the settings out in so many lines, and returns how many units they take.
/// Those that have no place on the panel of this module right now are left out.
pub fn arrange(m: ?*const Module, params: []const Module.Param, lines: i32, cells: *[128]Cell) struct { []const Cell, i32 } {
    var total: i32 = 0;
    var widest: i32 = 0;
    for (params, 0..) |*p, i| if (!hides(m, p, i)) {
        total += units(p);
        widest = @max(widest, units(p));
    };
    var across = @max(widest, @divTrunc(total + lines - 1, lines));
    while (true) : (across += 1) {
        var n: usize = 0;
        var x: i32 = 0;
        var row: i32 = 0;
        for (0..params.len) |k| {
            const i = if (m != null and m.?.kind == .plugin) Plugin.order[k] else k;
            const p = &params[i];
            if (hides(m, p, i)) continue;
            if (x + units(p) > across) {
                x = 0;
                row += 1;
            }
            cells[n] = .{ .x = x, .row = row, .index = i };
            n += 1;
            x += units(p);
        }
        if (row < lines) return .{ cells[0..n], across };
    }
}
fn hides(m: ?*const Module, p: *const Module.Param, i: usize) bool {
    return if (m) |x| x.hides(i) else p.hidden;
}
fn units(p: *const Module.Param) i32 {
    return if (p.labels == null) 1 else 2;
}
fn drumParams(kind: Module.Kind, m: ?*const Module) []const Module.Param {
    const params = Module.describe(kind).params;
    if (m != null and m.?.parent != 0) return params[0..Drum.onPad(Module.synthOf(kind).?, params.len)];
    return params;
}
/// Whether its controls may stand in more lines than two, as on a faceplate. Those
/// with a picture or a layout of their own may not.
pub fn stacks(kind: Module.Kind) bool {
    if (std.mem.findScalar(Module.Kind, &Module.Pocket.kinds, kind) != null) return false;
    switch (kind) {
        .loop_loom, .midi_scope, .pulse_follow, .keys, .mallet, .helix_f8, .artemis, .octavia, .traveler, .leto, .ceres, .cl1_morph, .slice_x4, .ion_p8, .wave16, .sample_keys, .mega_parsec, .drums, .zones, .courier, .wolf16, .pigeon => return false,
        else => {},
    }
    if (Stacks.has(kind)) return false;
    return stick.width(kind, 2) + bars.width(kind) + grid.width(kind) + motion.width(kind) + gauge.width(kind) == 0;
}
/// How wide the controls of a module are.
pub fn width(m: *const Module, lines: i32) i32 {
    return wide(m.kind, m, lines) + Ui.PolyVintage.rail(m.kind);
}
/// The same for a module that does not exist yet.
pub fn widthOf(kind: Module.Kind, lines: i32) i32 {
    return wide(kind, null, lines) + Ui.PolyVintage.rail(kind);
}
fn wide(kind: Module.Kind, m: ?*const Module, lines: i32) i32 {
    if (Pedals.forKind(kind)) |f| return f.width();
    if (std.mem.findScalar(Module.Kind, &Module.Pocket.kinds, kind) != null) return Ui.Fm1.width;
    if (kind == .loop_loom) return @import("loop_loom.zig").width;
    if (kind == .midi_scope or kind == .pulse_follow) return 354;
    if (kind == .slice_x4) return Ui.SliceX4.width;
    if (kind == .cl1_morph) return Ui.Spectral.width;
    if (kind == .keys or kind == .mallet or kind == .helix_f8 or kind == .artemis or kind == .octavia or kind == .traveler or kind == .leto or kind == .ceres) return @import("poly_keys.zig").width;
    if (kind == .ion_p8) return Ui.IonP8.width;
    if (kind == .wave16) return Ui.Wave16.width;
    if (kind == .sample_keys) return Ui.SampleKeys.width;
    if (kind == .mega_parsec) return Ui.Parsec.w;
    if (kind == .drums) return pads.w;
    if (kind == .zones) return Zones.width;
    if (Stacks.has(kind)) return Stacks.width;
    if (kind == .courier) return Courier.width;
    var cells: [128]Cell = undefined;
    const params = Module.describe(kind).params;
    if (Module.synthOf(kind) != null) return DrumKeys.width + arrange(m, drumParams(kind, m), lines, &cells)[1] * unit;
    const w = arrange(m, if (m == null and kind == .mod_matrix) params[0..11] else params, lines, &cells)[1] * unit;
    return stick.width(kind, lines) + bars.width(kind) + grid.width(kind) + motion.width(kind) + gauge.width(kind) + (if (kind == .pigeon) Pigeon.width else 0) + w;
}
/// What an audio track records, whether it is heard, and how loud it is.
pub fn input(ui: *Ui, s: *const Session, i: usize, x: i32, y: i32) void {
    const g = &ui.screen;
    const strip = &s.strips.items[i];
    var buf: [@import("../../rack/label.zig").room + 8]u8 = undefined;
    choice(ui, x, y, "FROM", Recorder.sourceName(s, i, &buf));
    for ([_]i32{ -1, 1 }, [_]i32{ x, x + unit }) |by, left| ui.hit(left, y, unit, 48, .{ .source = .{ .strip = i, .by = by } });
    setting(ui, s, strip.module, 0, x, y + line);
    ui.small(x + 4, y + 2 * line + 8, 44, 22, "● ARM", style.red, strip.armed, .{ .arm = i });
    const loud: f32 = @bitCast(strip.module.state.tape.level.load(.monotonic));
    const lit: i32 = @intFromFloat(@min(1, @sqrt(@max(0, loud))) * 44);
    g.rect(x + 52, y + 2 * line + 16, 44, 6, style.back);
    g.rect(x + 52, y + 2 * line + 16, lit, 6, if (loud > 0.98) style.red else style.teal);
}
pub const MpeAction = struct { strip: usize, what: enum { mode, members, bend }, by: i32 = 1 };
pub fn setMpe(ui: *Ui, s: *Session, a: MpeAction) void {
    if (a.strip >= s.strips.items.len or s.strips.items[a.strip].sort() != .midi) return;
    const zone = &s.strips.items[a.strip].source.zone;
    switch (a.what) {
        .mode => zone.* = switch (zone.mode) {
            .off => .{ .mode = .lower },
            .lower => .{ .mode = .upper, .members = zone.members, .range = zone.range },
            .upper => .{},
        },
        .members => zone.members = @intCast(1 + @mod(@as(i32, zone.members) - 1 + a.by, 15)),
        .bend => {
            const ranges = [_]u7{ 2, 12, 24, 48, 96 };
            const i: i32 = @intCast(std.mem.findScalar(u7, &ranges, zone.range) orelse 3);
            zone.range = ranges[@intCast(@mod(i + a.by, @as(i32, ranges.len)))];
        },
    }
    if (a.strip == s.open.strip and zone.mode == .off) ui.roll.expression = null;
    ui.status = if (zone.mode == .off) "MPE off. Recorded gestures keep their member channels." else "Match the member count and bend range to the controller. Use the arrows under the piano roll to edit each note.";
    s.arm();
}
/// Which MIDI device plays a track, on which channel, and the lane that it plays.
pub const ears_w = 3 * unit;
pub fn ears(ui: *Ui, s: *const Session, i: usize, x: i32, y: i32) void {
    const strip = &s.strips.items[i];
    const from = &strip.source;
    var buf: [8]u8 = undefined;
    var upper: [16]u8 = undefined;
    var long: [Label.room + 24]u8 = undefined;
    // A device that is not there is still remembered.
    pick(ui, x, y, ears_w, "FROM", Session.Ears.from(s, i, &long), if (Session.Ears.there(s, from)) style.bright else style.red);
    const z = from.zone;
    const top = y + line;
    const enabled = z.mode != .off;
    ui.small(x + 4, top + 17, 56, 22, switch (z.mode) {
        .off => "MPE OFF",
        .lower => "MPE LOW",
        .upper => "MPE HIGH",
    }, style.cv, enabled, .{ .mpe = .{ .strip = i, .what = .mode } });
    if (enabled) {
        ui.screen.center(.small, x + 32, top + 7, style.dim, "ZONE", 0);
        for ([_]i32{ x + 62, x + 105 }, [_]u7{ z.members, z.range }, 0..) |left, value, k| {
            ui.screen.center(.small, left + 20, top + 7, style.dim, if (k == 0) "KEYS" else "BEND", 0);
            ui.screen.rect(left, top + 17, 41, 22, style.deep);
            ui.screen.center(.small, left + 20, top + 28, style.bright, style.print(&buf, "< {d} >", .{value}), 0);
            for ([_]i32{ -1, 1 }, 0..) |by, j| ui.hit(left + @as(i32, @intCast(j)) * 21, top + 15, 21, 27, .{ .mpe = .{ .strip = i, .what = if (k == 0) .members else .bend, .by = by } });
        }
    } else {
        pick(ui, x + 62, top, 88, "CHANNEL", if (from.channel == 0) "All" else style.print(&buf, "{d}", .{from.channel}), style.bright);
        for ([_]i32{ -1, 1 }, [_]i32{ x + 62, x + 106 }) |by, left| ui.hit(left, top, 44, 48, .{ .channel = .{ .strip = i, .by = by } });
    }
    pick(ui, x, y + 2 * line, ears_w, "PLAYS", std.ascii.upperString(&upper, chrono.Pattern.names[strip.keys]), style.lanes[strip.keys]);
    const half = ears_w / 2;
    for ([_]i32{ -1, 1 }, [_]i32{ x, x + half }) |by, left| {
        ui.hit(left, y, half, 48, .{ .ear = .{ .strip = i, .by = by } });
        ui.hit(left, y + 2 * line, half, 48, .{ .keys = by });
    }
}
/// Everything that can be turned on a module, from the top left corner.
pub fn draw(ui: *Ui, s: *const Session, m: *const Module, origin: i32, y: i32, lines: i32) void {
    if (Pedals.forKind(m.kind)) |f| return f.wide(ui, s, m, origin, y);
    const x = origin + Ui.PolyVintage.mini(ui, m, origin, y, lines);
    if (m.state == .pocket) return Ui.Fm1.draw(ui, s, m, x, y, lines);
    if (m.kind == .loop_loom) return @import("loop_loom.zig").draw(ui, s, m, x, y, lines);
    if (m.kind == .midi_scope or m.kind == .pulse_follow) return @import("live_tools.zig").draw(ui, s, m, x, y);
    if (m.kind == .slice_x4) return Ui.SliceX4.compact(ui, s, m, x, y);
    if (m.kind == .cl1_morph) return Ui.Spectral.compact(ui, s, m, x, y);
    if (m.state == .poly_keys) return @import("poly_keys.zig").draw(ui, s, m, x, y);
    if (m.kind == .ion_p8) return Ui.IonP8.compact(ui, s, m, x, y);
    if (m.kind == .wave16) return Ui.Wave16.compact(ui, s, m, x, y);
    if (m.kind == .sample_keys) return Ui.SampleKeys.compact(ui, s, m, x, y);
    if (m.kind == .mega_parsec) return Ui.Parsec.draw(ui, s, m, x, y);
    if (m.kind == .drums) return drawPads(ui, s, m, x, y);
    if (Module.synthOf(m.kind) != null) {
        DrumKeys.draw(ui, s, m, x, y);
        return settings(ui, s, m, drumParams(m.kind, m), x + DrumKeys.width, y, lines);
    }
    if (m.kind == .courier) return Courier.draw(ui, s, m, x, y, lines);
    if (m.kind == .zones) return Zones.draw(ui, s, m, x, y, lines);
    if (Stacks.has(m.kind)) return Stacks.draw(ui, s, m, x, y);
    const front = stick.width(m.kind, lines) + bars.width(m.kind) + grid.width(m.kind) + motion.width(m.kind) + gauge.width(m.kind) + (if (m.kind == .pigeon) Pigeon.width else 0);
    if (stick.width(m.kind, lines) > 0) stick.draw(ui, m, x + 2, y, lines);
    if (m.state == .motion) motion.draw(ui, m, x + 2 + bars.width(m.kind), y, lines);
    if (bars.width(m.kind) > 0) bars.draw(ui, m, x + 2, y, lines);
    if (grid.width(m.kind) > 0) grid.draw(ui, m, x + 2, y, lines);
    if (gauge.width(m.kind) > 0) gauge.draw(ui, m, x + 2, y, lines);
    if (m.kind == .pigeon) Pigeon.draw(ui, s, m, x + 2, y, lines);
    settings(ui, s, m, Module.describe(m.kind).params, x + front, y, lines);
}
pub fn settings(ui: *Ui, s: *const Session, m: *const Module, params: []const Module.Param, x: i32, y: i32, lines: i32) void {
    var cells: [128]Cell = undefined;
    const all = arrange(m, params, lines, &cells)[0];
    if (m.state == .protein) {
        // In the order of its text, and without gaps.
        const p = m.state.protein;
        for (p.order[0..p.many], all[0..p.many]) |i, c| setting(ui, s, m, i, x + c.x * unit, y + c.row * line);
        return;
    }
    for (all) |c| setting(ui, s, m, c.index, x + c.x * unit, y + c.row * line);
}
/// The color of what a clip moves, which is that of control signals. It is grey
/// while a hand is stronger, and red while that is written down.
pub fn mark(s: *const Session, m: *const Module, index: usize) ?u32 {
    const k = Session.Hands.Knob{ .id = m.id, .index = @intCast(index) };
    if (s.hands.writes(k)) return style.red;
    // What a macro leads has its color, for as long as that is stronger.
    if (s.patch.leader(m.id, index)) |r| if (s.patch.find(r.from)) |from| return if (m.led(index) != null) style.colorFor(from) else style.dim;
    if (m.rides[index].preview.load(.monotonic) != Module.Ride.none) return style.audio;
    if (m.wanted(index)) return if (m.led(index) != null) style.cv else style.dim;
    // The clip that is open does not have to play.
    const c = s.opened() orelse return null;
    if (c.recording() or c.curves().lookup(k) == null) return null;
    return if (s.strip().mode == .off) style.dim else style.cv;
}
/// A dot in that color beside the knob.
pub fn dot(ui: *Ui, s: *const Session, m: *const Module, index: usize, x: i32, y: i32) void {
    ui.screen.disc(@floatFromInt(x * 2), @floatFromInt(y * 2), 5, mark(s, m, index) orelse return, 1);
}
// The panel fits eight letters. Keep the full names for cable targets,
// automation, host parameters and saved settings.
fn knobLabel(kind: Module.Kind, name: []const u8) []const u8 {
    if (kind == .wolf16 and std.mem.eql(u8, name, "FILTER ENV")) return "FILT ENV";
    if (kind == .grain) {
        if (std.mem.eql(u8, name, "Ratchet max")) return "Rat max";
        if (std.mem.eql(u8, name, "Loop seed")) return "Seed";
        if (std.mem.eql(u8, name, "Fine cents")) return "Fine ct";
    }
    if (kind == .fuzz702 and std.mem.eql(u8, name, "BATTERY V")) return "BATT V";
    if (kind == .arc_flange80 and std.mem.eql(u8, name, "CENTER MS")) return "CTR MS";
    if (kind == .tide_relay80 and std.mem.eql(u8, name, "RELEASE MS")) return "REL MS";
    if ((kind == .tide_relay80 or kind == .flecks) and std.mem.eql(u8, name, "THRESH DB")) return "THR dB";
    if (kind == .canal_loop80 and std.mem.eql(u8, name, "OFFSET MS")) return "OFFS MS";
    if (kind == .canal_loop80 and std.mem.eql(u8, name, "TRIGGER DB")) return "TRIG DB";
    if (kind == .cut_bloom80 and std.mem.eql(u8, name, "ATTACK MS")) return "ATK MS";
    if (kind == .cut_bloom80 and std.mem.eql(u8, name, "RELEASE MS")) return "REL MS";
    if (kind == .cut_bloom80 and std.mem.eql(u8, name, "DIFFUSION")) return "DIFFUSE";
    if (kind == .vesper80 and std.mem.eql(u8, name, "PRE DELAY")) return "PRE MS";
    if (kind == .horizon80 and std.mem.eql(u8, name, "MOD DEPTH")) return "DEPTH";
    if ((kind == .glass_nave80 or kind == .vesper80) and std.mem.eql(u8, name, "BASS MULT")) return "BASS MUL";
    if ((kind == .reel_mist80 or kind == .cut_bloom80) and std.mem.eql(u8, name, "LENGTH MS")) return "LEN MS";
    return name;
}
pub fn setting(ui: *Ui, s: *const Session, m: *const Module, index: usize, x: i32, y: i32) void {
    const p = &m.about.params[index];
    // What a clip makes of it is what is heard.
    const v = m.nearest(index);
    const what = Ui.Setting{ .id = m.id, .index = index };
    if (Reins.mark(ui, s, m, index)) |has| {
        const w: i32 = if (p.labels == null) unit else 2 * unit;
        if (has) ui.screen.rect(x + 1, y, w - 2, 49, style.raised);
        ui.screen.frame(x + 1, y, w - 2, 49, if (has) style.teal else style.edge);
    }
    if (p.labels) |labels| {
        if (Pedals.forKind(m.kind)) |f| f.select(&ui.screen, x, y, ui.alias orelse p.name, labels[@intCast(v)]) else if (Eighties.forKind(m.kind)) |fx| fx.select(&ui.screen, x, y, ui.alias orelse p.name, labels[@intCast(v)]) else choice(ui, x, y, ui.alias orelse if (m.kind == .drums) "CHOKE" else p.name, labels[@intCast(v)]);
        dot(ui, s, m, index, x + 2 * unit - 9, y + 8);
        for ([_]i32{ -1, 1 }, [_]i32{ x, x + unit }) |by, left| ui.hit(left, y, unit, 48, .{ .choice = .{ .setting = what, .by = by } });
        return;
    }
    const turning = ui.turns(what);
    // While a knob turns, its value takes the place of its name.
    var buf: [16]u8 = undefined;
    const own = if (m.kind == .plugin) Plugin.knobAt(index) else null;
    var push: [Label.room + 8]u8 = undefined;
    var brief: [64]u8 = undefined;
    const built: ?*const Module.Protein = if (m.state == .protein) m.state.protein else null;
    const learning = own != null and m.state.plugin.learning == own;
    var led: [48]u8 = undefined;
    const name = ui.alias orelse if (m.kind == .courier) nameOf(m, index).? else if (m.kind == .macros) (if (index < Module.Macros.count) Reins.nameOf(s, m.id, index, &led) else null) orelse p.name else if (own) |k| m.state.plugin.knobName(k) orelse if (m.state.plugin.core == null) p.name else "-" else if (built) |z| (z.knobName(index) orelse return) else if (amount(m, index)) |of| style.print(&push, "±{s}", .{style.brief(&brief, of, 7)}) else if (m.kind == .drums) p.name[0..std.mem.findScalar(u8, p.name, ' ').?] else p.name;
    const says = if (learning) "MOVE IT" else if (!turning) knobLabel(m.kind, name) else if (own) |k| actual(m.state.plugin, k, v, &buf) else if (built) |z| z.shown(index, v, &buf) else if (m.kind == .courier) Courier.shown(m, index, v, &buf) else shown(p, v, &buf);
    if (Pedals.forKind(m.kind)) |f| {
        f.control(&ui.screen, x, y, says, m.shareAt(index, m.heard(index)), turning, index == 1);
    } else if (Eighties.forKind(m.kind)) |fx| {
        fx.control(&ui.screen, x, y, says, m.shareAt(index, m.heard(index)), turning, std.mem.eql(u8, p.name, "MIX"));
    } else {
        ui.screen.center(.small, x + unit / 2, y + 7, if (learning) style.cv else if (turning) style.bright else style.dim, if (own != null) style.brief(&brief, says, 8) else fit(says, 8), 0);
        ui.look.drawKnob(&ui.screen, x + unit / 2, y + 31, true, if (p.min < 0) m.shareAt(index, 0) else 0, m.shareAt(index, m.heard(index)), style.colorFor(m));
    }
    dot(ui, s, m, index, x + unit / 2, y + 43);
    ui.hit(x, y, unit, 50, .{ .knob = what });
    // Its name asks for another parameter.
    if (own != null and m.state.plugin.core != null) ui.hit(x, y, unit, 14, .{ .learn = what });
}
/// The setting that this one is about, if it only says how far a jack moves another.
fn amount(m: *const Module, index: usize) ?[]const u8 {
    if (m.kind != .plugin) return null;
    const k = Plugin.amountOf(index) orelse return null;
    return m.state.plugin.knobName(k);
}
/// What a knob is called, or null if there is nothing to turn.
pub fn nameOf(m: *const Module, index: usize) ?[]const u8 {
    const p = &m.about.params[index];
    if (m.kind != .mod_matrix and m.hides(index)) return null;
    if (m.kind == .plugin) if (Plugin.knobAt(index)) |k| return m.state.plugin.knobName(k);
    if (m.state == .protein) return m.state.protein.knobName(index);
    if (m.kind == .courier) {
        const name = &m.state.courier.config.slots[index].name;
        if (name.len > 0) return name.text();
    }
    if (m.kind == .drums) return if (std.mem.findScalar(u8, p.name, ' ')) |i| p.name[0..i] else p.name;
    return p.name;
}
/// Where it is, as its knob says it.
pub fn valueOf(m: *const Module, index: usize, buf: *[16]u8) []const u8 {
    const p = &m.about.params[index];
    const v = m.nearest(index);
    if (p.labels) |labels| return labels[@intCast(v)];
    if (m.kind == .plugin) if (Plugin.knobAt(index)) |k| return actual(m.state.plugin, k, v, buf);
    if (m.kind == .courier) return Courier.shown(m, index, v, buf);
    if (m.state == .protein) return m.state.protein.shown(index, v, buf);
    return keyOf(m, index, v, buf) orelse shown(p, v, buf);
}
/// A key as musicians call it.
fn keyOf(m: *const Module, index: usize, v: i32, buf: *[16]u8) ?[]const u8 {
    if (m.kind != .zones) return null;
    const x = Module.Zones.partOf(index) orelse return null;
    if (x.part != .low and x.part != .high) return null;
    const names = [_][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
    return style.print(buf, "{s}{d}", .{ names[@intCast(@mod(v, 12))], @divFloor(v, 12) - 1 });
}
/// A name with a knob below. The caller says what it does.
pub fn knob(ui: *Ui, x: i32, y: i32, name: []const u8, ink: u32, from: f32, value: f32, color: u32) void {
    ui.screen.center(.small, x, y + 7, ink, name, 0);
    ui.look.drawKnob(&ui.screen, x, y + 31, true, from, value, color);
}
/// A name above a word between two arrows. The caller says what they do.
pub fn choice(ui: *Ui, x: i32, y: i32, name: []const u8, word: []const u8) void {
    pick(ui, x, y, 2 * unit, name, word, style.bright);
}
pub fn pick(ui: *Ui, x: i32, y: i32, w: i32, name: []const u8, word: []const u8, ink: u32) void {
    const g = &ui.screen;
    const mid = x + @divTrunc(w, 2);
    const around: u32 = if (ink == style.off) style.off else style.dim;
    g.center(.small, mid, y + 7, around, name, 0);
    g.rect(x + 4, y + 17, w - 8, 22, style.deep);
    g.frame(x + 4, y + 17, w - 8, 22, style.edge);
    g.center(.small, mid, y + 28, ink, fit(word, style.small(w - 34)), 0);
    g.center(.small, x + 10, y + 28, around, "←", 0);
    g.center(.small, x + w - 10, y + 28, around, "→", 0);
}
/// A setting at a share of its way, as its knob says it.
pub fn worded(m: *const Module, index: usize, share: f32, buf: *[16]u8) []const u8 {
    const p = &m.about.params[index];
    const v: i32 = @intFromFloat(@round(m.valueAt(index, share)));
    if (p.labels) |all| return all[@intCast(v)];
    if (m.kind == .plugin) if (Plugin.knobAt(index)) |k| return actual(m.state.plugin, k, v, buf);
    if (m.kind == .courier) return Courier.shown(m, index, v, buf);
    if (m.state == .protein) return m.state.protein.shown(index, v, buf);
    return if (m.fades(index)) style.decibels(v, buf) else keyOf(m, index, v, buf) orelse shown(p, v, buf);
}
pub fn shown(p: *const Module.Param, v: i32, buf: *[16]u8) []const u8 {
    if (p.digits == 0) return style.print(buf, "{d}", .{v});
    const x = @as(f32, @floatFromInt(v)) / std.math.pow(f32, 10, @floatFromInt(p.digits));
    return style.print(buf, "{d:.[1]}", .{ x, @as(usize, p.digits) });
}
/// A setting of a plug-in in its own words, or else in its own numbers.
pub fn actual(p: *const Plugin, k: usize, position: i32, buf: *[16]u8) []const u8 {
    const words = p.says(k, position);
    if (words.len > 0) return style.print(buf, "{s}", .{fit(words.text(), 8)});
    const v = p.shown(k, position) orelse return "";
    const digits: usize = if (@abs(v) >= 1000) 0 else if (@abs(v) >= 100) 1 else 2;
    return style.print(buf, "{d:.[1]}", .{ v, digits });
}
/// The mixer and the rack send the same mappable parameter actions.
pub fn padSwitch(ui: *Ui, m: *const Module, index: usize, x: i32, y: i32, w: i32, h: i32, label: []const u8) void {
    const lit = m.nearest(index) != 0;
    const color = if (Drum.controlAt(index) == Drum.solo) style.cv else style.drums;
    ui.small(x, y, w, h, label, if (lit or w > 30) color else style.dim, lit, .{ .choice = .{ .setting = .{ .id = m.id, .index = index }, .by = 1 } });
}
/// Shared insert strip for the compact rack and the expanded pad editor.
pub fn padEffects(ui: *Ui, m: *const Module, x: i32, y: i32) void {
    const g = &ui.screen;
    g.text(.small, x, y, style.dim, "PAD FX          AMOUNT");
    for (0..Drum.slots) |slot| {
        const i = Drum.insert(m.chosen, slot);
        const at = y + 17 + @as(i32, @intCast(slot)) * 37;
        var buf: [16]u8 = undefined;
        const kind: usize = @intCast(m.nearest(i));
        const color: u32 = if (kind == 0) style.dim else style.teal;
        const amt = m.nearest(i + 1);
        ui.small(x, at, 21, 27, if (slot == 0) "v" else "^", style.dim, false, .{ .canyon = .{ .fx_move = .{ .id = m.id, .index = slot } } });
        ui.small(x + 23, at, 21, 14, "^", color, false, .{ .choice = .{ .setting = .{ .id = m.id, .index = i }, .by = 1 } });
        ui.small(x + 23, at + 14, 21, 14, "v", color, false, .{ .choice = .{ .setting = .{ .id = m.id, .index = i }, .by = -1 } });
        ui.small(x + 46, at, 66, 27, Drum.fx_names[kind], color, kind != 0, .{ .canyon = .{ .fx_toggle = .{ .id = m.id, .index = slot } } });
        g.rect(x + 115, at, 40, 27, style.deep);
        g.center(.small, x + 135, at + 12, color, style.print(&buf, "{d}%", .{amt}), 0);
        g.rect(x + 115, at + 24, @divTrunc(amt * 40, 100), 3, color);
        ui.hit(x + 115, at, 40, 27, .{ .knob = .{ .id = m.id, .index = i + 1 } });
    }
}
/// One row per four notes, lowest at the bottom. A click on this map selects
/// silently, so finding a drum during a take cannot trigger the wrong sound.
pub fn overview(ui: *Ui, s: *const Session, rack: *const Module, a: style.Area, first: usize, count: usize, selected: usize) void {
    if (a.h < 96 or a.w < 28) return;
    const g = &ui.screen;
    const gutter: i32 = if (a.w >= 44) 14 else 0;
    const left = a.x + gutter;
    const map_width = a.w - gutter;
    g.rect(left, a.y, map_width, a.h, style.back);
    for (0..Drum.pads) |i| {
        const col: i32 = @intCast(i % 4);
        const row: i32 = @intCast(31 - i / 4);
        const top = a.y + @divTrunc(row * a.h, 32);
        const bottom = a.y + @divTrunc((row + 1) * a.h, 32);
        const x = left + @divTrunc(col * map_width, 4);
        const w = @divTrunc((col + 1) * map_width, 4) - @divTrunc(col * map_width, 4);
        const inside = i >= first and i < first + count;
        const color: u32 = if (i == selected) style.drums else if (s.patch.onPad(rack.id, @intCast(i))) |sound| blk: {
            if (rack.nearest(Drum.control(Drum.mute, i)) != 0) break :blk style.dim;
            if (rack.nearest(Drum.control(Drum.solo, i)) != 0) break :blk style.cv;
            if (@as(f32, @bitCast(sound.level.load(.monotonic))) > 0.05) break :blk style.bright;
            break :blk style.teal;
        } else if (inside) style.edge else style.raised;
        g.rect(x, top, w - 1, bottom - top - 1, color);
        ui.hit(x, top, w, bottom - top, .{ .canyon = .{ .locate = .{ .id = rack.id, .index = i } } });
    }
    if (gutter != 0) for (0..Drum.banks) |bank| {
        const at: i32 = @intCast(7 - bank);
        const top = a.y + @divTrunc(at * a.h, 8);
        const bottom = a.y + @divTrunc((at + 1) * a.h, 8);
        g.center(.small, a.x + 5, @divTrunc(top + bottom, 2), if (bank == selected / Drum.bank) style.drums else style.dim, &.{'A' + @as(u8, @intCast(bank))}, 0);
        ui.hit(a.x, top, gutter, bottom - top, .{ .canyon = .{ .bank = .{ .id = rack.id, .index = bank } } });
    };
    const top = a.y + a.h - @divTrunc(@as(i32, @intCast(first + count)) * a.h, Drum.pads);
    const bottom = a.y + a.h - @divTrunc(@as(i32, @intCast(first)) * a.h, Drum.pads);
    g.frame(left - 1, top - 1, map_width + 1, bottom - top + 1, style.bright);
}

pub fn anySolo(s: *const Session, rack: *const Module) bool {
    for (0..Drum.pads) |i| if (rack.nearest(Drum.control(Drum.solo, i)) != 0 and s.patch.onPad(rack.id, @intCast(i)) != null) return true;
    return false;
}

pub fn pitchName(buf: *[8]u8, pad: usize) []const u8 {
    const key: i32 = Drum.keyOf(pad);
    const names = [_][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
    return style.print(buf, "{s}{d}", .{ names[@intCast(@mod(key, 12))], @divTrunc(key, 12) - 1 });
}

/// Shared by the rack, pad grid and performance page. The name is the
/// original playable drop target. The triangle previews without changing focus.
pub fn padTile(ui: *Ui, s: *const Session, m: *const Module, i: usize, a: style.Area, selected: usize, any_solo: bool) void {
    const g = &ui.screen;
    const voice = s.patch.onPad(m.id, @intCast(i));
    const is_solo = m.nearest(Drum.control(Drum.solo, i)) != 0;
    const muted = m.nearest(Drum.control(Drum.mute, i)) != 0 or (any_solo and !is_solo);
    const chosen = selected == i or Ui.Canyon.marked(ui, m.id, i);
    const accent: u32 = if (chosen) style.drums else if (is_solo) style.cv else if (muted or voice == null) style.edge else style.teal;
    const ink: u32 = if (muted or voice == null) style.dim else style.bright;
    const background: u32 = if (chosen) 0x412630 else if (voice == null) style.deep else style.raised;
    const small = a.h < 44;
    const footer = if (a.h < 26) 0 else if (small) @as(i32, 13) else std.math.clamp(@divTrunc(a.h * 2, 5), 20, 38);
    const h = a.h - footer;
    const loud = if (voice) |m1| std.math.clamp(@as(f32, @bitCast(m1.level.load(.monotonic))), 0, 1) else 0;
    g.rect(a.x, a.y, a.w, h, @import("../screen.zig").mix(background, style.drums, @intFromFloat(loud * 180), 255));
    g.frame(a.x, a.y, a.w, h, if (chosen) style.drums else style.edge);
    g.rect(a.x, a.y, if (small) 2 else 3, h, accent);
    var buf: [64]u8 = undefined;
    var pitch: [8]u8 = undefined;
    var caption: [48]u8 = undefined;
    const note = pitchName(&pitch, i);
    if (small or a.w < 105) {
        var brief: [16]u8 = undefined;
        const title = if (voice) |v| compactPad(v, &brief) else note;
        g.center(.small, a.x + @divTrunc(a.w, 2), a.y + @divTrunc(h, 2), ink, style.fit(title, style.small(a.w - 5)), 0);
    } else {
        const mid = a.y + @divTrunc(h, 2);
        const title = if (voice) |v| Drum.padTitle(v, &caption) else note;
        g.text(.small, a.x + 8, mid - 5, if (chosen) style.drums else style.dim, style.print(&buf, "{d:0>2}", .{i + 1}));
        const tail: i32 = if (a.w >= 165) 46 else 6;
        g.text(.body, a.x + 33, mid - 7, ink, style.brief(&buf, title, @intCast(@max(4, @divTrunc(a.w - tail - 33, 8)))));
        if (a.w >= 165) g.center(.small, a.x + a.w - 24, mid, style.dim, if (voice == null) "+" else note, 0);
        for (0..Drum.slots) |j| {
            const enabled = m.nearest(Drum.insert(i, j)) != 0;
            g.rect(a.x + 7 + @as(i32, @intCast(j)) * 10, a.y + h - 4, 8, 2, if (enabled) style.teal else style.edge);
        }
    }
    if (loud > 0) g.rect(a.x + 2, a.y + h - 2, @intFromFloat(loud * @as(f32, @floatFromInt(a.w - 3))), 2, style.teal);
    ui.hit(a.x, a.y, a.w, h, .{ .pad = .{ .id = m.id, .index = i } });
    if (footer == 0) return;
    const part = @divTrunc(a.w, 3);
    const y = a.y + h;
    padSwitch(ui, m, Drum.control(Drum.mute, i), a.x, y, part, footer, "M");
    ui.small(a.x + part, y, a.w - 2 * part, footer, "▶", if (voice != null) style.teal else style.edge, false, .{ .canyon = .{ .preview_pad = .{ .id = m.id, .index = i } } });
    padSwitch(ui, m, Drum.control(Drum.solo, i), a.x + a.w - part, y, part, footer, "S");
}

fn padControls(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, host: bool) void {
    const bank = m.chosen / Drum.bank;
    const first: usize = bank * Drum.bank;
    const solo = anySolo(s, m);
    overview(ui, s, m, .{ .x = x, .y = y + 1, .w = 40, .h = 144 }, first, Drum.bank, m.chosen);
    for (0..Drum.bank) |local| {
        const at = pads.at(x, y, local);
        padTile(ui, s, m, first + local, .{ .x = at[0], .y = at[1], .w = pads.step - 3, .h = pads.h - 2 }, m.chosen, solo);
    }
    const chosen = s.patch.onPad(m.id, m.chosen);
    const left = x + pads.controls - 4;
    var buf: [24]u8 = undefined;
    choice(ui, left, y, style.print(&buf, "PAD {d} · KEY {d}", .{ m.chosen + 1, Drum.keyOf(m.chosen) }), if (chosen) |c| drums.short(Module.synthOf(c.kind).?) else "EMPTY");
    for ([_]i32{ -1, 1 }, [_]i32{ left, left + unit }) |by, side| ui.hit(side, y, unit, 48, .{ .synth = .{ .id = m.id, .by = by } });
    setting(ui, s, m, Drum.control(Drum.level, m.chosen), left + 2 * unit, y);
    setting(ui, s, m, Drum.control(Drum.choke, m.chosen), left, y + line);
    setting(ui, s, m, Drum.control(Drum.side, m.chosen), left + 2 * unit, y + line);
    const bottom = y + 2 * line + 6;
    setting(ui, s, m, Drum.control(Drum.attack, m.chosen), left + 3 * unit, y);
    setting(ui, s, m, Drum.control(Drum.sustain, m.chosen), left + 3 * unit, y + line);
    for (0..Drum.banks) |b| ui.small(x + 44 + @as(i32, @intCast(b)) * 23, y + 122, 21, 23, &.{'A' + @as(u8, @intCast(b))}, style.drums, bank == b, .{ .canyon = .{ .bank = .{ .id = m.id, .index = b } } });
    if (host) {
        var pitch: [8]u8 = undefined;
        ui.screen.center(.small, x + 252, y + 133, style.teal, pitchName(&pitch, m.chosen), 0);
        padSwitch(ui, m, Drum.control(Drum.mute, m.chosen), left, bottom, 98, 26, "MUTE");
        padSwitch(ui, m, Drum.control(Drum.solo, m.chosen), left + 102, bottom, 98, 26, "SOLO");
        return;
    }
    ui.small(x + 229, y + 122, 48, 23, "TOUCH", style.teal, false, .{ .canyon = .{ .touch = m.id } });
    ui.button(left + 150, bottom, 50, "STEPS", style.drums, false, .{ .canyon = .{ .open = m.id } });
    padSwitch(ui, m, Drum.control(Drum.mute, m.chosen), left, bottom, 71, 26, "MUTE");
    padSwitch(ui, m, Drum.control(Drum.solo, m.chosen), left + 76, bottom, 70, 26, "SOLO");
}

fn drawPads(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
    padControls(ui, s, m, x, y, false);
    const g = &ui.screen;
    const chosen = s.patch.onPad(m.id, m.chosen);
    var buf: [24]u8 = undefined;
    const pair = ui.canyon.strip_steps;
    const keys = x + pads.keys;
    DrumKeys.station(ui, s, m, keys, y, pair);
    const bar = y + 122;
    ui.small(keys, bar, 80, 23, "4x4 PADS", style.drums, !pair, .{ .canyon = .{ .strip_steps = false } });
    ui.small(keys + 83, bar, 88, 23, "32 STEPS", style.drums, pair, .{ .canyon = .{ .strip_steps = true } });
    const bus = Ui.Setting{ .id = m.id, .index = Drum.bus(m.chosen) };
    const port: usize = @intCast(m.nearest(bus.index));
    const ink: u32 = if (port == 0) style.dim else style.teal;
    ui.small(keys + 178, bar, 24, 23, "<", ink, false, .{ .choice = .{ .setting = bus, .by = -1 } });
    ui.small(keys + 205, bar, 106, 23, style.print(&buf, "BUS {s}  >", .{Drum.outputs[port]}), ink, false, .{ .choice = .{ .setting = bus, .by = 1 } });
    ui.small(keys + 317, bar, 100, 23, "POP OUT", style.teal, false, .{ .canyon = .{ .kit_rack = m.id } });
    padEffects(ui, m, x + pads.inserts, y + 6);
    g.rect(x + pads.synth - 9, y, 1, 140, style.edge);
    const c = chosen orelse return;
    const params = Module.describe(c.kind).params;
    settings(ui, s, c, params[0..Drum.onPad(Module.synthOf(c.kind).?, params.len)], x + pads.synth - 4, y, 2);
    if (c.kind == .wolf16) drawSample(ui, c, x + pads.synth - 4, y + 2 * line + 2);
}
/// An exported kit has one stereo pair. Keep the selected voice below
/// the pad grid so changing drums never resizes the host window.
pub const hostPads = struct {
    pub const w = pads.w - pads.synth;
    pub const h = pads.tall * 2 + 26;

    pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
        padControls(ui, s, m, x, y, true);
        padEffects(ui, m, x + pads.keys, y + 6);
        const g = &ui.screen;
        const guide = x + pads.keys + 200;
        g.rect(guide, y + 4, w - pads.keys - 204, 140, style.deep);
        g.text(.small, guide + 12, y + 17, style.teal, "MIDI IN   /   STEREO OUT");
        g.text(.small, guide + 12, y + 42, style.bright, "Play pads or send MIDI.");
        g.text(.small, guide + 12, y + 62, style.dim, "Sequence in your host.");
        g.text(.small, guide + 12, y + 94, style.bright, "Drop audio onto a pad");
        g.text(.small, guide + 12, y + 114, style.dim, "or choose a voice with < >.");
        const top = y + pads.tall;
        g.rect(x, top, w, 22, style.raised);
        var buf: [48]u8 = undefined;
        g.text(.small, x + 8, top + 5, style.drums, style.print(&buf, "PAD {d}   /   MIDI {d}", .{ m.chosen + 1, Drum.keyOf(m.chosen) }));
        const voice = s.patch.onPad(m.id, m.chosen) orelse {
            g.text(.small, x + 172, top + 5, style.dim, "EMPTY");
            g.center(.body, x + w / 2, top + 96, style.dim, "Choose a drum with the pad selector or drop a sample here.", 0);
            return;
        };
        g.text(.small, x + 172, top + 5, style.bright, voice.title());
        settings(ui, s, voice, drumParams(voice.kind, voice), x, top + 26, 2);
        if (voice.kind == .wolf16) drawSample(ui, voice, x, top + 26 + 2 * line);
    }
};

/// Seven characters fit a rack square and a drum key. Show pitch or
/// duration so neighbouring instances can be told apart at a glance.
pub fn compactPad(m: *const Module, buf: []u8) []const u8 {
    switch (m.kind) {
        .drumskin => {
            const pitch = m.nearest(1);
            return switch (m.nearest(0)) {
                0 => style.print(buf, "Tom {d}", .{pitch}),
                1 => style.print(buf, "Snr {d}", .{pitch}),
                else => style.print(buf, "BD {d:.0}", .{@as(f32, @floatFromInt(pitch)) / 2}),
            };
        },
        .dust_hat => return style.print(buf, "Hat {d}", .{m.nearest(1)}),
        else => return padName(m),
    }
}
/// A sampler with a sound of its own is called after it.
pub fn padName(m: *const Module) []const u8 {
    if (Drum.padVariant(m, true)) |sound| return sound;
    if (Session.sampler(m)) |w| if (w.latest) |own| if (m.get(0) == @backingInt(drums.Wolf16.Source.own)) return own.name();
    if (m.kind == .drumskin) return m.about.params[0].labels.?[@intCast(m.nearest(0))];
    if (m.kind == .wolf16 and m.get(0) >= @backingInt(drums.Wolf16.Source.grain_kick)) return m.about.params[0].labels.?[@intCast(m.get(0))];
    return drums.short(Module.synthOf(m.kind).?);
}
/// The sound of a sampler: a button to load one, its picture with the part that
/// plays, and its name.
pub fn drawSample(ui: *Ui, m: *const Module, x: i32, y: i32) void {
    const g = &ui.screen;
    const h = 34;
    const w = Session.sampler(m).?;
    ui.button(x, y + 4, 52, "LOAD", style.drums, false, .{ .sample = m.id });
    const wave = x + 60;
    const own = m.nearest(0) == @backingInt(drums.Wolf16.Source.own);
    var buf: [48]u8 = undefined;
    const zone = Packs.chosen(ui, m);
    if (zone) |z| {
        const n = z.own.name();
        g.text(.small, wave + 208, y + 4, style.bright, fit(n, 24));
        g.text(.small, wave + 208, y + 18, style.dim, Packs.tell(ui, m, &buf));
        Packs.buttons(ui, m, wave + 372, y);
        if (Packs.shows(ui, m)) return Packs.draw(ui, m, wave, y);
    }
    const sound = if (zone) |z| &z.own.sample else w.seen(@fromBackingInt(m.nearest(0))) orelse {
        g.text(.small, wave, y + 11, style.dim, "Drop a sound file here");
        return;
    };
    const n: i32 = sound.outline.len;
    g.rect(wave, y, n, h, style.deep);
    const a = m.nearest(2);
    const b = m.nearest(3);
    for (sound.outline, 0..) |v, i| {
        const at: i32 = @intCast(i);
        const tall = @max(1, @divTrunc(@as(i32, v) * h, 255));
        const inside = at * 100 >= @min(a, b) * n and at * 100 <= @max(a, b) * n;
        g.rect(wave + at, y + @divTrunc(h - tall, 2), 1, tall, if (inside) style.drums else style.edge);
    }
    ui.hit(wave, y, n, h, .{ .hear = m.id });
    if (zone != null) return;
    g.text(.small, wave + n + 8, y + 4, style.bright, fit(if (own) w.latest.?.name() else "Built in", 14));
    g.text(.small, wave + n + 8, y + 18, style.dim, style.print(&buf, "{d:.2} s", .{@as(f32, @floatFromInt(sound.data.len)) / sound.rate}));
}
/// The dot that switches an effect off and on.
pub fn power(ui: *Ui, x: i32, y: i32, off: bool) void {
    ui.screen.disc(@floatFromInt(x * 2), @floatFromInt(y * 2), 8, if (off) style.dim else style.teal, 1);
    if (off) ui.screen.disc(@floatFromInt(x * 2), @floatFromInt(y * 2), 5, style.deep, 1);
}
