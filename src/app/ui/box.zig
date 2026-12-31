//! DRUM CANYON as a box with sixteen pads, laid out like the standalone groovebox that
//! `groovebox.zig` writes projects for. Nothing in here is of its own: the pads are
//! those of the drum rack, the steps are the notes of the open clip, and every knob is
//! one of the rack or the mixer. What only the box can do says so when it is pressed.
//!
//! The arrangement is that of the hardware. The drawing, the colors and the name are ours.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Drum = @import("../../rack/drum.zig");
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const Menus = @import("../menus.zig");
const Midi = @import("../midi.zig");
const Canyon = @import("canyon.zig");
const style = @import("style.zig");
const Screen = @import("../screen.zig");
const Box = @This();
const Clip = Track.Clip;
const Area = style.Area;
const ticks = Track.ticks_per_step;

/// What the sixteen pads are there for.
pub const Mode = enum { play, steps, levels, mute, mix, edit };
pub const Key = enum { full, levels, erase, main, browse, track_mix, track_mute, next, tap, repeat, menu, shift, steps, timing, sampler, edit, program, record, mic, stop, play, restart, bank_a, bank_b, bank_c, bank_d, undo, copy, less, more, input };
pub const Press = union(enum) { view, key: Key, pad: u8, step: u8 };

on: bool = false,
mode: Mode = .play,
shift: bool = false,
erase: bool = false,
repeat: bool = false,
/// How hard a hit is that is written.
velocity: u7 = 100,

/// One color for each pad of a bank.
const colors = [16]u32{ 0xc64bff, 0xff5a3c, 0xe9b8ff, 0xffd23c, 0xff4be1, 0xff3c6e, 0xff7a3c, 0x5ec8ff, 0xf4e6c0, 0xff3c55, 0xff8a4a, 0x52b4ff, 0xff4b8c, 0xc9f04a, 0x58d0ff, 0xff9a52 };
const shell = 0x1b1c1e;
const deep = 0x0a0b0c;
const rubber = 0x26272a;
const silver = 0xc9cbd0;
const faint = 0x6d7076;
/// How wide and how high the face is, in the parts that the places below are given in.
const size = 1256;
/// The steps beside it need so much room, or they are left out.
const beside = 520;

const Button = struct { key: Key, x: i32, y: i32, name: []const u8, other: []const u8 = "", color: u32 };
const buttons = [_]Button{
    .{ .key = .full, .x = 48, .y = 952, .name = "FULL LEVEL", .other = "HALF LEVEL", .color = 0xffa0d8 },
    .{ .key = .levels, .x = 48, .y = 1060, .name = "16 LEVELS", .color = 0xff6be8 },
    .{ .key = .erase, .x = 48, .y = 1168, .name = "ERASE", .color = 0xff8ad8 },
    .{ .key = .bank_a, .x = 804, .y = 627, .name = "A", .color = 0x3cc8ff },
    .{ .key = .bank_b, .x = 921, .y = 627, .name = "B", .color = 0xff6a4a },
    .{ .key = .bank_c, .x = 1038, .y = 627, .name = "C", .color = 0x4a9aff },
    .{ .key = .bank_d, .x = 1154, .y = 627, .name = "D", .color = 0xff8a5a },
    .{ .key = .main, .x = 804, .y = 733, .name = "MAIN", .other = "GRID", .color = 0x4aa8ff },
    .{ .key = .browse, .x = 891, .y = 733, .name = "BROWSE", .other = "SYNTHS", .color = 0xff4b9c },
    .{ .key = .track_mix, .x = 979, .y = 733, .name = "TRACK MIX", .other = "PAD MIX", .color = 0xffb0b8 },
    .{ .key = .track_mute, .x = 1066, .y = 733, .name = "TRACK MUTE", .other = "PAD MUTE", .color = 0x3ce0d8 },
    .{ .key = .next, .x = 1154, .y = 733, .name = "NEXT SEQ", .other = "FX", .color = 0x4aa8ff },
    .{ .key = .tap, .x = 804, .y = 838, .name = "TAP TEMPO", .color = 0xffa8c8 },
    .{ .key = .repeat, .x = 804, .y = 945, .name = "NOTE REPEAT", .color = 0x5a9cff },
    .{ .key = .menu, .x = 1154, .y = 838, .name = "MENU", .color = 0x3ce8a0 },
    .{ .key = .shift, .x = 1154, .y = 945, .name = "SHIFT", .color = 0x3cf0a0 },
    .{ .key = .steps, .x = 804, .y = 1050, .name = "STEP SEQ", .color = 0xffa0e0 },
    .{ .key = .timing, .x = 891, .y = 1050, .name = "TC", .color = 0xff6be8 },
    .{ .key = .sampler, .x = 979, .y = 1050, .name = "SAMPLER", .color = 0x4a78ff },
    .{ .key = .edit, .x = 1066, .y = 1050, .name = "SAMPLE EDIT", .color = 0xff5ac8 },
    .{ .key = .program, .x = 1154, .y = 1050, .name = "PROG EDIT", .color = 0x3ce0c0 },
};

/// Places on the face, in points of the window.
const Face = struct {
    a: Area,
    fn x(f: Face, v: i32) i32 {
        return f.a.x + @divTrunc(v * f.a.w, size);
    }
    fn y(f: Face, v: i32) i32 {
        return f.a.y + @divTrunc(v * f.a.h, size);
    }
    fn box(f: Face, left: i32, top: i32, w: i32, h: i32) Area {
        return .{ .x = f.x(left), .y = f.y(top), .w = f.x(left + w) - f.x(left), .h = f.y(top + h) - f.y(top) };
    }
};

pub fn press(ui: *Ui, s: *Session, p: Press, twice: bool) void {
    const b = &ui.canyon.box;
    if (p == .view) {
        b.* = .{ .on = !b.on, .velocity = b.velocity };
        ui.canyon.pads = false;
        if (b.on) if (Canyon.kitOf(ui, s)) |rack| home(ui, rack);
        return;
    }
    const rack = s.patch.find((Canyon.kitOf(ui, s) orelse return).id) orelse return;
    switch (p) {
        .view => unreachable,
        .key => |k| key(ui, s, rack, k, twice),
        .step => |by| if (by < 2) move(ui, rack, if (by == 0) -1 else 1),
        .pad => |i| {
            if (i >= Drum.bank) return;
            const pad = rack.chosen / Drum.bank * Drum.bank + i;
            if (b.mode == .levels) {
                b.velocity = @intCast((@as(u32, i) + 1) * 8 - 1);
                _ = rack.poked.fetchOr(@as(u64, 1) << @intCast(rack.chosen), .monotonic);
                ui.status = "New hits are written this loud.";
                return;
            }
            rack.chosen = pad;
            const clip = &(s.slot() orelse {
                ui.status = "Choose or make a MIDI clip first.";
                return;
            }).clip;
            if (b.erase) wipe(ui, s, rack, clip, pad) else if (b.repeat) fill(ui, s, clip, pad);
        },
    }
}
/// Both the pads and the steps beside them show the bank of the chosen pad.
fn home(ui: *Ui, rack: *const Module) void {
    ui.canyon.first_row = rack.chosen / Drum.bank * Drum.bank;
}
fn move(ui: *Ui, rack: *Module, by: i32) void {
    rack.chosen = @intCast(@mod(@as(i32, rack.chosen) + by, Drum.pads));
    home(ui, rack);
}
fn show(b: *Box, mode: Mode) void {
    b.mode = if (b.mode == mode) .play else mode;
    b.erase = false;
    b.repeat = false;
}
fn key(ui: *Ui, s: *Session, rack: *Module, k: Key, twice: bool) void {
    const b = &ui.canyon.box;
    const other = b.shift;
    if (k != .shift) b.shift = false;
    switch (k) {
        .shift => b.shift = !b.shift,
        .full => {
            const to: u7 = if (other) 64 else 127;
            b.velocity = if (b.velocity == to) 100 else to;
            ui.status = if (b.velocity == 100) "New hits have the usual strength again." else if (other) "New hits are written half as loud." else "New hits are written as loud as they get.";
        },
        .levels => show(b, .levels),
        .erase => {
            const on = !b.erase;
            b.mode = .play;
            b.repeat = false;
            b.erase = on;
        },
        .repeat => {
            const on = !b.repeat;
            b.mode = .play;
            b.erase = false;
            b.repeat = on;
        },
        .bank_a, .bank_b, .bank_c => Canyon.press(ui, s, .{ .bank = .{ .id = rack.id, .index = @as(usize, @backingInt(k)) - @backingInt(Key.bank_a) } }, 0, twice),
        .bank_d => ui.status = "A drum rack has three banks, A to C. The box has eight.",
        .main => if (other) {
            b.on = false;
        } else {
            b.mode = .play;
            b.erase = false;
            b.repeat = false;
        },
        .browse => Canyon.press(ui, s, if (other) .synths else .samples, 0, twice),
        .track_mix => if (other) show(b, .mix) else {
            ui.tab = .mix;
        },
        .track_mute => if (other) show(b, .mute) else {
            const m = s.strip().channel;
            Session.Hands.pick(s, .{ .id = m.id, .index = 2 }, 1 - @min(1, m.baseNearest(2)));
            ui.owns(s, .{ .id = m.id, .index = 2 });
            s.balance();
        },
        .next => if (other) {
            ui.tab = .devices;
        } else next(ui, s),
        .tap => s.tap(@as(f64, @floatFromInt(Midi.now())) / Midi.second()),
        .menu => ui.wants = .{ .menu = &Menus.groovebox_export },
        .steps => show(b, .steps),
        .timing => tighten(ui, s),
        .edit => show(b, .edit),
        .program => Canyon.press(ui, s, .sound, 0, twice),
        .sampler, .mic => ui.status = "Record on an audio track here, then drop the clip or the file on a pad.",
        .input => ui.status = "The level of a recording is set at your audio interface.",
        .record => ui.say(s.record()),
        .stop => if (s.engine.playing.load(.monotonic)) ui.playOrStop(s),
        .play => if (!s.engine.playing.load(.monotonic)) ui.playOrStop(s),
        .restart => ui.start(s),
        .undo => ui.command(s, .undo),
        .copy => {
            ui.canyon.destination = @intCast((rack.chosen + 1) % Drum.pads);
            Canyon.perform(ui, s, rack, false, false);
        },
        .less => move(ui, rack, -1),
        .more => move(ui, rack, 1),
    }
}
/// The next row of the grid where this track has a clip.
fn next(ui: *Ui, s: *Session) void {
    if (s.time.front) {
        ui.status = "NEXT SEQ goes through the clips of the grid.";
        return;
    }
    for (1..Session.scenes) |n| {
        const spot = Session.Spot{ .strip = s.open.strip, .scene = (s.open.scene + n) % Session.scenes };
        if (s.at(spot) == null) continue;
        s.show(spot);
        s.pickLane(Track.drum_lane);
        if (s.engine.playing.load(.monotonic)) ui.say(s.press(spot));
        return;
    }
    ui.status = "This track has no other clip.";
}
fn wipe(ui: *Ui, s: *Session, rack: *const Module, c: *Clip, pad: u8) void {
    var kept: usize = 0;
    for (c.played[0..c.count]) |n| {
        if (n.lane == Track.drum_lane and Drum.padFor(rack, n.pitch) == pad) continue;
        c.played[kept] = n;
        kept += 1;
    }
    if (kept == c.count) {
        ui.status = "This pad has no hits of its own in this clip.";
        return;
    }
    c.count = kept;
    s.commit();
}
/// A hit on every step of the page that has none, as if the pad had been held.
fn fill(ui: *Ui, s: *Session, c: *Clip, pad: u8) void {
    var changed = false;
    const base = ui.canyon.page * 16;
    for (0..16) |i| changed = Canyon.paint(ui, s, c, .{ .pad = pad, .step = base + @as(u16, @intCast(i)) }, false) or changed;
    if (changed) s.commit();
}
/// Brings the hits of the drum lane to the nearest step.
fn tighten(ui: *Ui, s: *Session) void {
    const c = &(s.slot() orelse return).clip;
    var changed = false;
    const long: u32 = @intCast(c.length());
    for (c.played[0..c.count]) |*n| {
        if (n.lane != Track.drum_lane) continue;
        const to = (n.start + ticks / 2) / ticks * ticks % long;
        changed = changed or to != n.start;
        n.start = to;
    }
    if (!changed) {
        ui.status = "Every hit is on its step already.";
        return;
    }
    std.sort.insertion(Clip.Played, c.played[0..c.count], {}, struct {
        fn f(_: void, a: Clip.Played, b: Clip.Played) bool {
            return a.start < b.start;
        }
    }.f);
    s.commit();
    ui.status = "The hits are on their steps.";
}

pub fn draw(ui: *Ui, s: *const Session, rack: *const Module, clip: ?*const Clip, playing: ?u16, solo: bool, d: Area) void {
    const g = &ui.screen;
    const v = &ui.canyon;
    const top = d.y + 30;
    var buf: [64]u8 = undefined;
    // What the box itself has no button for.
    g.text(.body, d.x + 16, top + 4, style.bright, "GROOVEBOX");
    ui.small(d.x + 100, top, 58, 22, "STEPS", style.dim, false, .{ .canyon = .{ .box = .view } });
    if (clip) |c| {
        ui.small(d.x + 176, top, 60, 22, "FOLLOW", if (v.follow) style.drums else style.dim, v.follow, .{ .canyon = .follow });
        ui.small(d.x + 244, top, 24, 22, "<", style.dim, false, .{ .canyon = .{ .page = -1 } });
        g.center(.small, d.x + 299, top + 11, style.bright, style.print(&buf, "{d} / {d}", .{ v.page + 1, (c.steps + 15) / 16 }), 0);
        ui.small(d.x + 330, top, 24, 22, ">", style.dim, false, .{ .canyon = .{ .page = 1 } });
    } else if (!s.time.front) ui.small(d.x + 176, top, 90, 22, "NEW CLIP", style.drums, false, .new_clip);
    ui.small(d.x + d.w - 166, top, 150, 22, "EXPORT TO THE BOX", style.teal, false, .{ .canyon = .{ .box = .{ .key = .menu } } });

    const high = d.y + d.h - top - 34;
    if (high < 200) return;
    const wide = d.w - 32;
    const both = wide - high >= beside;
    const face = Face{ .a = .{ .x = d.x + 16, .y = top + 28, .w = if (both) high else @min(wide, @divTrunc(high * 17, 10)), .h = high } };
    const page = if (clip) |c| Canyon.tiles(ui, s, rack, c, v.page * 16) else null;
    drawFace(ui, s, rack, clip, if (page) |*p| p else null, playing, solo, face);
    if (!both) return;
    const left = face.a.x + face.a.w;
    var x = left + 16;
    var y = top + 30;
    for (Canyon.fields) |f| {
        const w: i32 = @intCast(f[1].len * 6 + 17);
        if (x + w > d.x + d.w - 16) {
            x = left + 16;
            y += 26;
        }
        ui.small(x, y, w, 22, f[1], if (v.field == f[0]) style.drums else style.dim, v.field == f[0], .{ .canyon = .{ .field = f[0] } });
        x += w + 5;
    }
    y += 26;
    Canyon.table(ui, s, rack, clip, if (page) |*p| p else null, playing, solo, .{ .x = left, .y = y - 92, .w = d.x + d.w - left, .h = face.a.y + face.a.h + 46 - (y - 92) });
}
/// A name in one line, or in two if it has two words.
fn label(g: *Screen, a: Area, ink: u32, name: []const u8) void {
    const x = a.x + @divTrunc(a.w, 2);
    const y = a.y + @divTrunc(a.h, 2);
    const room = style.small(a.w + 2);
    const gap = std.mem.findScalar(u8, name, ' ');
    if (gap == null or a.h < 20) return g.center(.small, x, y, ink, style.fit(name, room), 0);
    g.center(.small, x, y - 5, ink, style.fit(name[0..gap.?], room), 0);
    g.center(.small, x, y + 5, ink, style.fit(name[gap.? + 1 ..], room), 0);
}
fn lit(b: *const Box, s: *const Session, rack: *const Module, k: Key) bool {
    return switch (k) {
        .shift => b.shift,
        .full => b.velocity == 127 or b.velocity == 64,
        .levels => b.mode == .levels,
        .erase => b.erase,
        .repeat => b.repeat,
        .steps => b.mode == .steps,
        .edit => b.mode == .edit,
        .main => b.mode == .play and !b.erase and !b.repeat,
        .track_mute => b.mode == .mute or s.strip().channel.nearest(2) != 0,
        .track_mix => b.mode == .mix,
        .bank_a => rack.chosen / Drum.bank == 0,
        .bank_b => rack.chosen / Drum.bank == 1,
        .bank_c => rack.chosen / Drum.bank == 2,
        else => false,
    };
}
fn turn(ui: *Ui, m: *const Module, index: usize, x: i32, y: i32, name: []const u8) void {
    const share = m.shareAt(index, m.baseValue(index));
    const p = &m.about.params[index];
    ui.look.drawKnob(&ui.screen, x, y, true, if (p.min < 0) 0.5 else 0, share, silver);
    ui.screen.center(.small, x, y + 21, faint, name, 0);
    ui.hit(x - 20, y - 18, 40, 44, .{ .knob = .{ .id = m.id, .index = index } });
}
fn drawFace(ui: *Ui, s: *const Session, rack: *const Module, clip: ?*const Clip, page: ?*const Canyon.Page, playing: ?u16, solo: bool, f: Face) void {
    const g = &ui.screen;
    // Rubber and plastic look the same under every skin.
    const ink = g.bare();
    defer g.ink = ink;
    const b = &ui.canyon.box;
    const sound = Action.box;
    g.rect(f.a.x, f.a.y, f.a.w, f.a.h, shell);
    g.frame(f.a.x, f.a.y, f.a.w, f.a.h, 0x35373b);

    turn(ui, s.out, 0, f.x(88), f.y(120), "MASTER");
    {
        const x = f.x(88);
        const y = f.y(300);
        ui.look.drawKnob(g, x, y, true, 0, 0, faint);
        g.center(.small, x, y + 21, faint, "REC", 0);
        ui.hit(x - 20, y - 18, 40, 44, sound(.input));
    }
    if (@import("../../rack/synq.zig").available) {
        const a = f.box(48, 450, 80, 60);
        const on = s.engine.synq.on();
        g.rect(a.x, a.y, a.w, a.h, if (on) 0x3cf0a0 else rubber);
        label(g, a, if (on) deep else silver, "SYNQ");
        ui.hit(a.x, a.y, a.w, a.h, .{ .synq = .enable });
    }
    for ([_]usize{ Drum.level, Drum.side, Drum.attack, Drum.sustain }, [_][]const u8{ "LEVEL", "PAN", "ATTACK", "SUSTAIN" }, 0..) |base, name, i| {
        turn(ui, rack, Drum.control(base, rack.chosen), f.x(1150), f.y(70 + 140 * @as(i32, @intCast(i))), name);
    }
    display(ui, s, rack, clip, page, playing, solo, f.box(214, 38, 828, 530));

    // The strip at the side is the level of the chosen pad.
    {
        const a = f.box(48, 632, 72, 288);
        const index = Drum.control(Drum.level, rack.chosen);
        const share = rack.shareAt(index, rack.baseValue(index));
        g.rect(a.x, a.y, a.w, a.h, deep);
        for (0..12) |i| {
            const on = @as(f32, @floatFromInt(i)) < share * 12;
            g.rect(a.x + a.w - 12, a.y + a.h - 6 - @divTrunc(@as(i32, @intCast(i + 1)) * (a.h - 8), 12) + 4, 6, 4, if (on) 0xff3c3c else 0x2a1214);
        }
        ui.hit(a.x, a.y, a.w, a.h, .{ .knob = .{ .id = rack.id, .index = index } });
    }
    drawPads(ui, s, rack, clip, page, playing, solo, f);

    for (buttons) |x| {
        const a = f.box(x.x, x.y, 76, 56);
        const on = lit(b, s, rack, x.key);
        const second = b.shift and x.other.len > 0;
        g.rect(a.x, a.y, a.w, a.h, if (on) x.color else rubber);
        g.frame(a.x, a.y, a.w, a.h, if (on) x.color else deep);
        label(g, a, if (on) deep else if (x.key == .bank_d) faint else if (second) 0xffffff else x.color, if (second) x.other else x.name);
        ui.hit(a.x, a.y, a.w, a.h, sound(x.key));
    }
    // The wheel, with a word in each corner.
    {
        const a = f.box(909, 824, 214, 196);
        g.rect(a.x, a.y, a.w, a.h, deep);
        const w = @divTrunc(a.w, 2);
        const h = @divTrunc(a.h, 2);
        for ([_]Key{ .undo, .copy, .less, .more }, [_][]const u8{ "UNDO", "COPY", "-", "+" }, 0..) |k, name, i| {
            const x = a.x + @as(i32, @intCast(i % 2)) * w;
            const y = a.y + @as(i32, @intCast(i / 2)) * h;
            g.center(.small, x + (if (i % 2 == 0) @min(16, @divTrunc(w, 2)) else w - @min(16, @divTrunc(w, 2))), y + (if (i < 2) 8 else h - 8), silver, name, 0);
            ui.hit(x, y, w, h, sound(k));
        }
        const near = @max(10, @divTrunc(@min(a.w, a.h) * 3, 10));
        // Discs are measured in dots of the screen.
        const r: f32 = @floatFromInt(near * Screen.scale);
        const mx: f32 = @floatFromInt((a.x + w) * Screen.scale);
        const my: f32 = @floatFromInt((a.y + h) * Screen.scale);
        g.disc(mx, my, r, 0xff3c3c, 1);
        g.disc(mx, my, r - 2 * Screen.scale, 0x141516, 1);
        g.disc(mx, my, r * 0.62, 0x3a3c40, 1);
        ui.hit(a.x + w - near, a.y + h - near, 2 * near, 2 * near, .{ .pad = .{ .id = rack.id, .index = rack.chosen } });
    }
    const runs = s.engine.playing.load(.monotonic);
    for ([_]Key{ .record, .mic, .stop, .play, .restart }, [_][]const u8{ "REC", "MIC", "STOP", "PLAY", "START" }, 0..) |k, name, i| {
        const a = f.box(804 + 87 * @as(i32, @intCast(i)), 1164, 78, 60);
        const on = k == .play and runs or k == .record and s.recording();
        const color: u32 = if (k == .record) 0xff4040 else 0x3cf0b0;
        g.rect(a.x, a.y, a.w, a.h, if (on) color else rubber);
        label(g, a, if (on) deep else color, name);
        ui.hit(a.x, a.y, a.w, a.h, sound(k));
    }
}
const Action = struct {
    fn box(k: Key) Ui.Action {
        return .{ .canyon = .{ .box = .{ .key = k } } };
    }
};
fn drawPads(ui: *Ui, s: *const Session, rack: *const Module, clip: ?*const Clip, page: ?*const Canyon.Page, playing: ?u16, solo: bool, f: Face) void {
    const g = &ui.screen;
    const b = &ui.canyon.box;
    const bank = rack.chosen / Drum.bank * Drum.bank;
    const base = ui.canyon.page * 16;
    for (0..Drum.bank) |i| {
        const pad: u8 = @intCast(bank + i);
        const col: i32 = @intCast(i % 4);
        const row: i32 = @intCast(3 - i / 4);
        const a = f.box(182 + 151 * col, 632 + 148 * row, 136, 132);
        const voice = s.patch.onPad(rack.id, pad);
        const mute = Drum.control(Drum.mute, pad);
        const silent = rack.nearest(mute) != 0 or (solo and rack.nearest(Drum.control(Drum.solo, pad)) == 0);
        const level: f32 = if (voice) |m| std.math.clamp(@as(f32, @bitCast(m.level.load(.monotonic))), 0, 1) else 0;
        const step = base + @as(u16, @intCast(i));
        const there = clip != null and step < clip.?.steps;
        var color = colors[i];
        // How bright the edge is: the sound itself, the step, or how hard it would be.
        var light: f32 = 0;
        var buf: [64]u8 = undefined;
        var name: [48]u8 = undefined;
        var said: []const u8 = "";
        var action: Ui.Action = .{ .pad = .{ .id = rack.id, .index = pad } };
        switch (b.mode) {
            .steps => {
                color = colors[rack.chosen % Drum.bank];
                if (there) {
                    const tile = page.?[rack.chosen][i];
                    light = if (tile.note != null) 1 else if (tile.ghost != 0) 0.5 else 0.12;
                    if (playing == step) {
                        color = 0xffffff;
                        light = 1;
                    }
                    said = style.print(&buf, "{d}", .{step + 1});
                    action = .{ .canyon = .{ .cell = .{ .pad = rack.chosen, .step = step } } };
                }
            },
            .levels => {
                color = colors[rack.chosen % Drum.bank];
                light = @as(f32, @floatFromInt(i + 1)) / 16;
                said = style.print(&buf, "{d}", .{(i + 1) * 8 - 1});
                action = .{ .canyon = .{ .box = .{ .pad = @intCast(i) } } };
            },
            .mute => {
                light = if (voice == null) 0 else if (silent) 0.15 else 1;
                said = if (silent) "MUTE" else if (voice) |m| Drum.padTitle(m, &name) else "";
                action = .{ .choice = .{ .setting = .{ .id = rack.id, .index = mute }, .by = 1 } };
            },
            .play, .mix, .edit => {
                light = if (voice == null) 0 else if (silent) 0.15 else 0.45 + 0.55 * @min(1, 4 * level);
                said = if (voice) |m| Drum.padTitle(m, &name) else "";
                if (b.erase or b.repeat) action = .{ .canyon = .{ .box = .{ .pad = @intCast(i) } } };
            },
        }
        const chosen = pad == rack.chosen and b.mode != .steps and b.mode != .levels;
        const glow = Screen.mix(shell, color, @intFromFloat(light * 100), 100);
        g.rect(a.x, a.y, a.w, a.h, glow);
        g.rect(a.x + 2, a.y + 2, a.w - 4, a.h - 4, if (level > 0.02 and b.mode == .play) Screen.mix(rubber, color, @intFromFloat(@min(60, level * 200)), 100) else if (chosen) 0x34363b else rubber);
        // The names of the pads stand on them, because here nobody has printed them below.
        if (a.h >= 40) g.text(.small, a.x + 6, a.y + 5, faint, style.print(&buf, "{d}", .{i + 1}));
        if (b.mode == .steps or b.mode == .levels) said = style.print(&buf, "{d}", .{if (b.mode == .steps) step + 1 else (i + 1) * 8 - 1});
        if (b.mode != .steps or there) g.center(.small, a.x + @divTrunc(a.w, 2), a.y + a.h - 11, if (voice != null or b.mode == .steps) silver else faint, style.fit(said, style.small(a.w - 6)), 0);
        ui.hit(a.x, a.y, a.w, a.h, action);
    }
}
/// What the glass shows: the page of the bank, the levels, or the sound of a pad.
fn display(ui: *Ui, s: *const Session, rack: *const Module, clip: ?*const Clip, page: ?*const Canyon.Page, playing: ?u16, solo: bool, a: Area) void {
    const g = &ui.screen;
    const b = &ui.canyon.box;
    const v = &ui.canyon;
    var buf: [96]u8 = undefined;
    var name: [48]u8 = undefined;
    g.rect(a.x, a.y, a.w, a.h, deep);
    const x = a.x + 10;
    const w = a.w - 20;
    const y = a.y + 8;
    const voice = s.patch.onPad(rack.id, rack.chosen);
    const bank = rack.chosen / Drum.bank;
    g.text(.body, x, y, colors[rack.chosen % 16], style.print(&buf, "{c}{d:0>2}", .{ 'A' + @as(u8, @intCast(bank)), rack.chosen % 16 + 1 }));
    g.text(.body, x + 32, y, silver, style.fit(if (voice) |m| Drum.padTitle(m, &name) else "Empty", style.body(@max(0, w - 110))));
    const tempo = style.print(&buf, "{d:.1}", .{s.engine.speed()});
    g.text(.body, x + w - Screen.measure(.body, tempo, 0), y, 0x3cf0b0, tempo);
    const body = Area{ .x = x, .y = y + 20, .w = w, .h = a.h - 50 };
    const foot = a.y + a.h - 18;

    if (Canyon.waiting(ui, s, rack)) |r| {
        g.text(.small, x, foot + 2, 0xffd23c, if (r.slicing) "Replace what is on these pads?" else "Replace the next pad?");
        ui.small(x + w - 124, foot - 4, 58, 18, "CANCEL", silver, false, .{ .canyon = .cancel });
        ui.small(x + w - 62, foot - 4, 62, 18, "REPLACE", 0xffd23c, true, .{ .canyon = .confirm });
    } else g.text(.small, x, foot + 2, faint, style.fit(if (b.erase) "ERASE: a pad loses its hits in this clip" else if (b.repeat) "NOTE REPEAT: a pad fills the steps of this page" else switch (b.mode) {
        .play => "Tap to play, or drop a sound on a pad",
        .steps => "The pads are the steps of the chosen sound",
        .levels => "The pads choose how loud new hits are",
        .mute => "The pads mute their sounds",
        .mix => "Drag a bar for the level of its pad",
        .edit => "Cut the sound into pieces for the next pads",
    }, style.small(w)));

    if (body.h < 30) return;
    switch (b.mode) {
        .mix => for (0..16) |i| {
            const pad = bank * 16 + i;
            const index = Drum.control(Drum.level, pad);
            const at = body.x + @divTrunc(@as(i32, @intCast(i)) * body.w, 16);
            const each = @divTrunc(body.w, 16) - 2;
            const there = s.patch.onPad(rack.id, @intCast(pad)) != null;
            const h: i32 = @intFromFloat(rack.shareAt(index, rack.baseValue(index)) * @as(f32, @floatFromInt(body.h - 2)));
            g.rect(at, body.y, each, body.h, 0x17181a);
            g.rect(at, body.y + body.h - h, each, h, if (there) colors[i] else 0x2c2e32);
            ui.hit(at, body.y, each + 2, body.h, .{ .knob = .{ .id = rack.id, .index = index } });
        },
        .edit => {
            const m = voice orelse return;
            Canyon.waveform(ui, m, s.history.count, body.x, body.y, body.w);
            const row = body.y + 34;
            if (body.h < 54) return;
            ui.small(body.x, row, 46, 20, "EQUAL", silver, v.mode == .equal, .{ .canyon = .{ .mode = .equal } });
            ui.small(body.x + 50, row, 58, 20, "ATTACKS", silver, v.mode == .attacks, .{ .canyon = .{ .mode = .attacks } });
            for ([_]u8{ 2, 4, 8, 16 }, 0..) |n, i| ui.small(body.x + 114 + @as(i32, @intCast(i)) * 24, row, 22, 20, style.print(&buf, "{d}", .{n}), silver, v.pieces == n, .{ .canyon = .{ .pieces = n } });
            ui.small(body.x + 216, row, 50, 20, "SLICE", 0xff5ac8, true, .{ .canyon = .slice });
        },
        else => {
            const c = clip orelse return g.center(.small, a.x + @divTrunc(a.w, 2), a.y + @divTrunc(a.h, 2), faint, "Choose a MIDI clip to write hits", 0);
            for (0..16) |row| for (0..16) |col| {
                const pad = bank * 16 + 15 - row;
                const step = v.page * 16 + @as(u16, @intCast(col));
                if (step >= c.steps) break;
                const left = body.x + @divTrunc(@as(i32, @intCast(col)) * body.w, 16);
                const right = body.x + @divTrunc(@as(i32, @intCast(col + 1)) * body.w, 16);
                const over = body.y + @divTrunc(@as(i32, @intCast(row)) * body.h, 16);
                const under = body.y + @divTrunc(@as(i32, @intCast(row + 1)) * body.h, 16);
                const tile = page.?[pad][col];
                const silent = rack.nearest(Drum.control(Drum.mute, pad)) != 0 or (solo and rack.nearest(Drum.control(Drum.solo, pad)) == 0);
                const ground: u32 = if (playing == step) 0x3a3d42 else if (pad == rack.chosen) 0x26282c else if (col % 8 < 4) 0x1a1b1e else 0x131416;
                const color = if (tile.note == null and tile.ghost == 0) ground else if (silent) faint else if (tile.note != null) colors[pad % 16] else Screen.mix(ground, colors[pad % 16], 45, 100);
                g.rect(left, over, right - left - 1, @max(1, under - over - 1), color);
                ui.hit(left, over, right - left, under - over, .{ .canyon = .{ .cell = .{ .pad = @intCast(pad), .step = step } } });
            };
        },
    }
}

test {
    _ = @import("box_tests.zig");
}
