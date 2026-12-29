//! The panel of Twin Buttes and Two Whales: the two amplifiers as they stand in the
//! room, and beside them the knobs of the one that is chosen. In mono both stand on
//! one cabinet, and in stereo each on its own. The front of a head shows whose parts
//! are in it: the preamp on the left, the tone knobs in the middle and the output on
//! the right.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const Module = @import("../../rack/module.zig");
const fx = @import("fx");
const style = @import("style.zig");
const panel = @import("panel.zig");
const twins = fx.twins;
const Cab = twins.Cabs.Cab;
const Amp = twins.amps.Amp;
const Slot = twins.Slot;
const unit = panel.unit;
const line = panel.line;

const art = 244;
/// Units for the knobs of a head, and for what both share.
const own = 10;
const both = 5;
pub const width = art + 8 + own * unit + 12 + both * unit;
const height = 3 * line - 6;

pub fn has(kind: Module.Kind) bool {
    return kind == .twin_buttes or kind == .two_whales;
}
/// The head whose knobs have to be in sight to turn a setting, if it belongs to one.
pub fn headAt(i: usize) ?u1 {
    if (i < twins.shared or i >= twins.shared + 2 * twins.slots) return null;
    return @intCast((i - twins.shared) / twins.slots);
}
/// The settings of a head in three rows. Null leaves a gap of one knob.
const rows = [3][]const ?Slot{
    &.{ .amp, .gain, .bass, .mid, .treble, .presence, .master, .level, .edge },
    &.{ .preamp, .tone, .power, .tubes, .bias, .back },
    &.{ .supply, .cab, .mic, .sag, .volts },
};
const commons = [3][]const twins.Shared{
    &.{ .mode, .blend, .width },
    &.{ .phase, .split, .direct },
    &.{ .input, .output, .distance, .room },
};
fn valuesOf(m: *const Module, out: *[64]f32) []const f32 {
    const n = twins.shared + 2 * twins.slots;
    for (out[0..n], 0..) |*v, i| v.* = @floatFromInt(m.nearest(i));
    return out[0..n];
}
fn Of(comptime kind: Module.Kind) type {
    return if (kind == .twin_buttes) twins.Buttes else twins.Whales;
}
const Parts = struct { amp: Amp, build: twins.amps.Build, cab: Cab };
fn partsOf(m: *const Module, head: usize) Parts {
    var buf: [64]f32 = undefined;
    const v = valuesOf(m, &buf);
    switch (m.kind) {
        inline .twin_buttes, .two_whales => |k| {
            const c = Of(k).Choice.of(v, head);
            return .{ .amp = c.amp, .build = c.build, .cab = c.cab };
        },
        else => unreachable,
    }
}

pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
    const g = &ui.screen;
    room(ui, m, x + 2, y + 2);
    const head: usize = @min(1, m.chosen);
    const left = x + art + 8;
    const parts = partsOf(m, head);
    const mono = m.nearest(@backingInt(twins.Shared.mode)) == 0;
    for (rows, 0..) |row, r| {
        var at = left;
        for (row) |slot| {
            const i = twins.at(head, slot orelse {
                at += unit;
                continue;
            });
            const wide: i32 = if (m.about.params[i].labels == null) unit else 2 * unit;
            panel.setting(ui, s, m, i, at, y + @as(i32, @intCast(r)) * line);
            if (rests(parts.build, slot.?, mono and head == 1)) g.tint(at, y + @as(i32, @intCast(r)) * line, wide, 49, style.panel, 150);
            at += wide;
        }
    }
    // What it is, in the corner that is left.
    var buf: [16]u8 = undefined;
    const say = left + 8 * unit + 6;
    g.text(.small, say, y + 2 * line + 10, style.dim, Amp.hints[@backingInt(parts.build.front)]);
    g.text(.small, say, y + 2 * line + 26, style.dim, style.print(&buf, "{d} W", .{Amp.power[@backingInt(parts.build.power)]}));
    const right = left + own * unit + 12;
    g.rect(right - 7, y + 4, 1, height - 4, style.edge);
    for (commons, 0..) |row, r| {
        var at = right;
        for (row) |c| {
            const i = @backingInt(c);
            panel.setting(ui, s, m, i, at, y + @as(i32, @intCast(r)) * line);
            if (c == .width and mono) g.tint(at, y + @as(i32, @intCast(r)) * line, unit, 49, style.panel, 150);
            at += if (m.about.params[i].labels == null) unit else 2 * unit;
        }
    }
    // How far the cable reaches is the last of all.
    panel.setting(ui, s, m, twins.shared + 2 * twins.slots, right + 4 * unit, y);
}

/// Whether a knob has nothing to do in what this head is made of. In mono, the second
/// one plays through the cabinet of the first.
fn rests(b: twins.amps.Build, slot: Slot, guest: bool) bool {
    const amps = twins.amps;
    return switch (slot) {
        .bass, .mid => !amps.hasTones(b.tone),
        .presence => !amps.hasPresence(b.power),
        .back => !amps.feedsBack(b.power),
        .tubes, .supply, .sag, .bias => amps.bottleOf(b.power) == null,
        .cab, .mic, .edge => guest,
        else => false,
    };
}
/// What an amplifier is covered with: its box, the cloth in front of the speakers and
/// the plate with the knobs.
const Look = struct { box: u32, cloth: u32, plate: u32 };
fn look(a: Amp) Look {
    return switch (a) {
        .prairie => .{ .box = 0xb98f4e, .cloth = 0x5d4030, .plate = 0x8d6b3c },
        .wheatfield => .{ .box = 0xcaa564, .cloth = 0x6d5136, .plate = 0x4c4038 },
        .salt_flat => .{ .box = 0x24262b, .cloth = 0x8f9aa0, .plate = 0x15161a },
        .chalk_cliff => .{ .box = 0x2a2422, .cloth = 0x7b5642, .plate = 0xa8654a },
        .slate => .{ .box = 0x26262a, .cloth = 0x4a4b50, .plate = 0xc39c4c },
        .granite => .{ .box = 0x222226, .cloth = 0x35363b, .plate = 0xd3ab58 },
        .lighthouse => .{ .box = 0x2b2c30, .cloth = 0x6e6a60, .plate = 0x3a3c42 },
        .lava_field => .{ .box = 0x1e1d20, .cloth = 0x2c2a2e, .plate = 0x9b3b2a },
        .ice_shelf => .{ .box = 0x3c4650, .cloth = 0x71828c, .plate = 0x5f8ca8 },
        .old_harbor => .{ .box = 0x52677c, .cloth = 0x39434d, .plate = 0x93a4b2 },
        .deep_trench => .{ .box = 0x1f2329, .cloth = 0x7e8c98, .plate = 0x2f5a78 },
        .peat_bog => .{ .box = 0x2a2822, .cloth = 0x575042, .plate = 0xa98f48 },
        .sequoia => .{ .box = 0x4a2a22, .cloth = 0x87796a, .plate = 0xb2a48e },
        .long_canyon => .{ .box = 0x2c3036, .cloth = 0x24282e, .plate = 0x5a93b4 },
        .steel_pier => .{ .box = 0x33363c, .cloth = 0x26292e, .plate = 0x71767e },
    };
}
/// How large a cabinet is drawn, and how its speakers stand.
const Shape = struct { w: i32, h: i32, across: i32, down: i32, r: f32, horn: bool = false };
fn shape(c: Cab) Shape {
    return switch (c) {
        .one_open => .{ .w = 62, .h = 54, .across = 1, .down = 1, .r = 19 },
        .four_tens => .{ .w = 82, .h = 76, .across = 2, .down = 2, .r = 15 },
        .two_open => .{ .w = 96, .h = 52, .across = 2, .down = 1, .r = 18 },
        .two_blue => .{ .w = 96, .h = 58, .across = 2, .down = 1, .r = 18 },
        .four_green, .four_late => .{ .w = 88, .h = 86, .across = 2, .down = 2, .r = 17 },
        .one_fifteen => .{ .w = 70, .h = 72, .across = 1, .down = 1, .r = 26 },
        .eight_tens => .{ .w = 64, .h = 100, .across = 2, .down = 4, .r = 11 },
        .one_eighteen => .{ .w = 82, .h = 92, .across = 1, .down = 1, .r = 32 },
        .four_horn => .{ .w = 78, .h = 86, .across = 2, .down = 2, .r = 14, .horn = true },
        .wire => .{ .w = 50, .h = 26, .across = 0, .down = 0, .r = 0 },
    };
}
fn f(x: i32) f32 {
    return @floatFromInt(x);
}
/// Round things in points.
fn disc(g: *Screen, x: f32, y: f32, r: f32, color: u32) void {
    g.disc(x * Screen.scale, y * Screen.scale, r * Screen.scale, color, 1);
}
/// A box with its light from above.
fn block(g: *Screen, x: i32, y: i32, w: i32, h: i32, color: u32) void {
    g.rect(x + 1, y, w - 2, h, color);
    g.rect(x, y + 1, w, h - 2, color);
    g.rect(x + 1, y, w - 2, 1, Screen.mix(color, 0xffffff, 1, 4));
    g.rect(x + 1, y + h - 1, w - 2, 1, Screen.mix(color, 0x000000, 1, 2));
}
/// Both amplifiers where they stand.
fn room(ui: *Ui, m: *const Module, x: i32, y: i32) void {
    const g = &ui.screen;
    const w = art - 4;
    g.rect(x, y, w, height, style.deep);
    g.rect(x + 1, y + height - 12, w - 2, 11, style.panel);
    g.rect(x + 1, y + height - 12, w - 2, 1, style.edge);
    g.frame(x, y, w, height, style.edge);
    const mono = m.nearest(@backingInt(twins.Shared.mode)) == 0;
    const blend = m.nearest(@backingInt(twins.Shared.blend));
    const loud = [2]bool{ blend < 100, blend > 0 };
    const floor = y + height - 6;
    const levels: [2]f32 = switch (m.state) {
        .fx => |e| switch (e.fx) {
            inline .twin_buttes, .two_whales => |b| .{ @bitCast(b.state.shown[0].load(.monotonic)), @bitCast(b.state.shown[1].load(.monotonic)) },
            else => .{ 0, 0 },
        },
        else => .{ 0, 0 },
    };
    if (mono) {
        const parts = [2]Parts{ partsOf(m, 0), partsOf(m, 1) };
        const c = shape(parts[0].cab);
        const mid = x + @divTrunc(w, 2);
        // Two heads side by side, on the one cabinet.
        const top = floor - c.h;
        cabinet(g, parts[0], mid, floor, @max(levels[0], levels[1]), true, f(m.nearest(twins.at(0, .edge))) / 100);
        for (0..2) |h| header(ui, m, parts[h], h, mid + (if (h == 0) @as(i32, -45) else 45), top - 1, 84, levels[h], loud[h]);
    } else for (0..2) |h| {
        const parts = partsOf(m, h);
        const mid = x + @divTrunc(w * (1 + 2 * @as(i32, @intCast(h))), 4);
        cabinet(g, parts, mid, floor, levels[h], loud[h], f(m.nearest(twins.at(h, .edge))) / 100);
        header(ui, m, parts, h, mid, floor - shape(parts.cab).h - 1, 98, levels[h], loud[h]);
    }
}
fn cabinet(g: *Screen, parts: Parts, mid: i32, floor: i32, level: f32, on: bool, edge: f32) void {
    const c = shape(parts.cab);
    const l = look(parts.amp);
    const x = mid - @divTrunc(c.w, 2);
    const y = floor - c.h;
    const fade = struct {
        fn of(color: u32, lit: bool) u32 {
            return if (lit) color else Screen.mix(color, style.deep, 5, 8);
        }
    }.of;
    block(g, x, y, c.w, c.h, fade(l.box, on));
    if (parts.cab == .wire) {
        // A box that only takes the power: the sound goes on by wire.
        g.center(.small, mid, y + 13, style.dim, "LOAD", 0);
        return;
    }
    const cloth = fade(l.cloth, on);
    g.rect(x + 4, y + 4, c.w - 8, c.h - 8, cloth);
    const weave = Screen.mix(cloth, 0x000000, 1, 6);
    var i: i32 = x + 6;
    while (i < x + c.w - 5) : (i += 3) g.rect(i, y + 4, 1, c.h - 8, weave);
    const slot: i32 = if (c.horn) 16 else 0;
    const tall = c.h - 8 - slot;
    // The cones move a little with what they play.
    const push = @min(1, level) * 2.2;
    const bright = if (on) Screen.mix(cloth, 0x0c0d10, 5, 8) else Screen.mix(cloth, 0x0c0d10, 3, 8);
    var j: i32 = 0;
    while (j < c.down) : (j += 1) {
        i = 0;
        while (i < c.across) : (i += 1) {
            const cx = f(x + 4) + f(c.w - 8) * (f(i) + 0.5) / f(c.across);
            const cy = f(y + 4 + slot) + f(tall) * (f(j) + 0.5) / f(c.down);
            disc(g, cx, cy, c.r, Screen.mix(bright, 0x000000, 3, 8));
            disc(g, cx, cy, c.r - 2, bright);
            disc(g, cx, cy, c.r * 0.62 + push, Screen.mix(bright, 0x000000, 1, 4));
            disc(g, cx, cy, c.r * 0.3 + push, Screen.mix(cloth, 0xffffff, 1, 8));
        }
    }
    if (c.horn) {
        g.rect(x + 14, y + 7, c.w - 28, 11, Screen.mix(cloth, 0x000000, 5, 8));
        g.rect(x + @divTrunc(c.w, 2) - 4, y + 9, 8, 7, style.back);
    }
    // The microphone, from the middle of the lowest cone on the left towards its edge.
    const cx = f(x + 4) + f(c.w - 8) * 0.5 / f(c.across) + edge * c.r * 0.9;
    const cy = f(y + 4 + slot) + f(tall) * (f(c.down) - 0.5) / f(c.down);
    const z = Screen.scale;
    g.line(cx * z, cy * z, (cx + 9) * z, @as(f32, @floatFromInt(floor + 3)) * z, 1.5 * z, 0x8a8f9c);
    disc(g, cx, cy, 3.4, 0x14151a);
    disc(g, cx, cy, 2.5, 0xc4c9d4);
}
/// A head: its plate in the colors of its parts, its lamp, its tubes and its name.
fn header(ui: *Ui, m: *const Module, parts: Parts, h: usize, mid: i32, floor: i32, w: i32, level: f32, on: bool) void {
    const g = &ui.screen;
    const tall = 27;
    const x = mid - @divTrunc(w, 2);
    const y = floor - tall;
    const chosen = @min(1, m.chosen) == h;
    const b = parts.build;
    block(g, x, y, w, tall, if (on) look(parts.amp).box else Screen.mix(look(parts.amp).box, style.deep, 5, 8));
    const inner = w - 6;
    const third = @divTrunc(inner, 3);
    for ([_]Amp{ b.front, b.tone, b.power }, 0..) |a, i| {
        const at = x + 3 + @as(i32, @intCast(i)) * third;
        const wide = if (i == 2) inner - 2 * third else third;
        const plate = look(a).plate;
        g.rect(at, y + 14, wide, 10, if (on) plate else Screen.mix(plate, style.deep, 5, 8));
        for (0..3) |k| disc(g, f(at) + f(wide) * (@as(f32, @floatFromInt(k)) + 0.5) / 3, f(y + 19), 2.4, 0x15161a);
    }
    // Where the parts of two amplifiers meet, they are stitched together.
    for ([_]bool{ b.front != b.tone, b.tone != b.power }, 1..) |seam, i| if (seam) {
        const at = x + 3 + @as(i32, @intCast(i)) * third;
        g.rect(at, y + 13, 1, 12, style.bright);
        for (0..3) |k| g.rect(at - 2, y + 15 + @as(i32, @intCast(k)) * 4, 5, 1, style.bright);
    };
    // Behind the vent the tubes glow, more so while they work.
    const tubes = twins.amps.bottleOf(b.power) != null;
    g.rect(x + 3, y + 3, inner, 9, 0x0b0c0f);
    if (tubes and on) {
        const many: i32 = twins.amps.manyOf(b.power);
        for (0..@intCast(many)) |k| {
            const at = f(x + 3 + inner) - 7 - @as(f32, @floatFromInt(k)) * 6;
            g.glow(at * Screen.scale, f(y + 8) * Screen.scale, 7 * Screen.scale, 0xff8a30, 0.45 + 0.5 * @min(1, level));
            g.rect(@intFromFloat(at), y + 5, 2, 6, 0xffb060);
        }
    } else if (on) g.rect(x + w - 10, y + 6, 4, 3, 0x5ad1ff);
    g.text(.small, x + 6, y + 2, if (!on) style.off else if (chosen) style.bright else style.dim, &.{'A' + @as(u8, @intCast(h))});
    const name = Amp.names[@backingInt(parts.amp)];
    // Its name stands above, where there is room for it.
    g.center(.small, mid, y - 8, if (chosen) style.bright else style.dim, style.fit(name, style.small(w + 10)), 0);
    if (chosen) g.frame(x - 2, y - 2, w + 4, tall + 4, style.teal);
    ui.hit(x - 2, y - 14, w + 4, tall + 16 + shape(parts.cab).h, .{ .head = .{ .id = m.id, .head = @intCast(h) } });
}

const Test = @import("tests.zig").Test;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
test "a click on an amplifier shows its knobs, and what it is made of can be changed there" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    for ([_]Module.Kind{ .twin_buttes, .two_whales }) |kind| {
        _ = try s.addTrack(.audio);
        const m = try s.load(s.strips.items.len - 1, .{ .kind = kind }, null);
        s.open.strip = s.strips.items.len - 1;
        t.ui.tab = .devices;
        const gain = [2]Ui.Action{ .{ .knob = .{ .id = m.id, .index = twins.at(0, .gain) } }, .{ .knob = .{ .id = m.id, .index = twins.at(1, .gain) } } };
        _ = try t.spot(gain[0]);
        try t.gone(gain[1]);
        try t.click(.{ .head = .{ .id = m.id, .head = 1 } });
        try equal(1, m.chosen);
        _ = try t.spot(gain[1]);
        try t.gone(gain[0]);
        // The output stage of another amplifier.
        try t.click(.{ .choice = .{ .setting = .{ .id = m.id, .index = twins.at(1, .power) }, .by = 1 } });
        const parts = partsOf(m, 1);
        try equal(Amp.prairie, parts.build.power);
        try expect(parts.build.front == parts.amp and parts.build.tone == parts.amp);
        // In mono both still can be chosen, on their one cabinet.
        m.set(@backingInt(twins.Shared.mode), 0);
        try t.click(.{ .head = .{ .id = m.id, .head = 0 } });
        _ = try t.spot(gain[0]);
    }
}
test "every cabinet has a place in the picture, with a head on it" {
    for (std.enums.values(Cab)) |c| {
        const x = shape(c);
        // Its name, the head and the floor also need some room.
        try expect(x.h + 27 + 14 + 6 <= height and x.w <= @divTrunc(art, 2) - 4);
    }
}
