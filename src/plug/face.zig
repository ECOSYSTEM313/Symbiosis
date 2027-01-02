//! What a plug-in shows in the window of its host: the panels of its device, in rows,
//! below a line with its name. It knows nothing of the window system. Main thread only.
const std = @import("std");
const Ui = @import("../app/ui.zig");
const Screen = @import("../app/screen.zig");
const Session = @import("../app/session.zig");
const Sound = @import("../app/sound.zig");
const Module = @import("../rack/module.zig");
const panel = @import("../app/ui/panel.zig");
const Drum = @import("../rack/drum.zig");
const rack = @import("../app/ui/rack.zig");
const style = @import("../app/ui/style.zig");
const Shelf = @import("shelf.zig");
const Core = @import("core.zig");
const Face = @This();

core: *Core,
ui: Ui,
panels: [Shelf.most_parts]Panel = undefined,
count: usize = 0,
/// Pictures still to draw after the last thing that happened.
awake: u32 = 3,
/// What there was to see the last time.
seen: u64 = 0,
/// The song that it was drawn from.
turnover: u32 = 0,

const Panel = struct { part: u8, x: i32, y: i32, w: i32, h: i32, lines: i32 };
const top = 34;
const low = 22;
const gap = 6;
/// A row ends before the first of these if it can, and only goes on to the next one if the
/// window would not fit on a small display.
const wides = [_]i32{ 1080, 1300, 1500, 1700 };
const tallest = 720;
/// Room for the name, the switch and what is said below.
const narrow = 420;
pub const Size = struct { w: i32, h: i32 };
/// The same on the screen of a host, which may show it larger or smaller.
pub const Extent = extern struct { w: f64, h: f64 };
/// The nearest extent of this width with the shape of a picture.
pub fn shaped(size: Size, w: f64) Extent {
    const wide: f64 = @floatFromInt(size.w);
    const to = @round(std.math.clamp(w, wide * 0.4, wide * 2));
    return .{ .w = to, .h = @round(to * @as(f64, @floatFromInt(size.h)) / wide) };
}

fn linesOf(kind: Module.Kind) i32 {
    // The sound of a sampler needs the room of the third line.
    return if (kind == .wolf16) 2 else 3;
}
/// Panels with a picture have the height that it was drawn for.
fn tallOf(kind: Module.Kind, lines: i32) i32 {
    return 25 + (if (kind == .drums) panel.hostPads.h else if (kind == .wolf16) lines * panel.line + 6 + panel.sample else lines * panel.line) + 4;
}
/// Puts the panels side by side, as many as there is room for. All of a row are equally
/// tall.
fn arrange(d: *const Shelf.Device, out: *[Shelf.most_parts]Panel) struct { usize, Size } {
    if (d.part(0)) |kind| {
        if (std.mem.findScalar(Module.Kind, &Module.Pocket.kinds, kind) != null) {
            out[0] = .{ .part = 0, .x = 0, .y = 0, .w = Ui.FmPanel.width, .h = Ui.FmPanel.height, .lines = 3 };
            return .{ 1, .{ .w = Ui.FmPanel.width, .h = Ui.FmPanel.height } };
        }
    }
    for (wides) |w| {
        const n, const size = within(d, w, out);
        if (size.h <= tallest or w == wides[wides.len - 1]) return .{ n, size };
    }
    unreachable;
}
fn within(d: *const Shelf.Device, wide: i32, out: *[Shelf.most_parts]Panel) struct { usize, Size } {
    var n: usize = 0;
    var x: i32 = gap;
    var y: i32 = top;
    var tall: i32 = 0;
    var right: i32 = narrow;
    while (d.part(n)) |kind| : (n += 1) {
        const lines = linesOf(kind);
        const about = Module.describe(kind);
        const w = if (kind == .drums) panel.hostPads.w + 8 else if (Module.synthOf(kind) != null) blk: {
            var cells: [128]panel.Cell = undefined;
            const knobs = panel.arrange(null, about.params, lines, &cells)[1] * panel.unit;
            const least: i32 = if (kind == .wolf16) 700 else narrow - 2 * gap;
            break :blk @max(least, knobs + 8, headOf(kind, about) + 80);
        } else @max(panel.widthOf(kind, lines) + 8, headOf(kind, about));
        if (x > gap and x + w + gap > wide) {
            x = gap;
            y += tall + gap;
            tall = 0;
        }
        tall = @max(tall, tallOf(kind, lines));
        out[n] = .{ .part = @intCast(n), .x = x, .y = y, .w = w, .h = 0, .lines = lines };
        x += w + gap;
        right = @max(right, x);
    }
    for (out[0..n]) |*p| for (out[0..n]) |*q| if (p.y == q.y) {
        p.h = @max(p.h, tallOf(d.part(q.part).?, q.lines));
    };
    return .{ n, .{ .w = right, .h = y + tall + low + gap } };
}
fn headOf(kind: Module.Kind, about: *const Module.Descriptor) i32 {
    const voices = rack.voiceHeaderWidth(kind);
    // The rack draws the same selector and preset arrow in the host editor.
    const extra: i32 = if (voices != 0) voices + 18 else 0;
    return Screen.measure(.body, about.name, 0) + 26 + extra + Screen.measure(.small, about.what, 0);
}
/// How large the window of a device is, in points.
pub fn sizeOf(d: *const Shelf.Device) Size {
    var panels: [Shelf.most_parts]Panel = undefined;
    return arrange(d, &panels)[1];
}

pub fn create(core: *Core, io: ?std.Io) !*Face {
    const f = try core.alloc.create(Face);
    f.* = .{ .core = core, .ui = .{ .io = io }, .turnover = core.turnover };
    const n, const size = arrange(core.device, &f.panels);
    f.count = n;
    // Nothing here is as large as the window of a song.
    f.ui.screen.w = size.w;
    f.ui.screen.h = size.h;
    // No other part of the window of a song is there.
    f.ui.side = false;
    f.ui.low = false;
    return f;
}
pub fn destroy(f: *Face) void {
    if (f.ui.fm_panel.host and f.turnover == f.core.turnover) f.letGo();
    f.core.loosen();
    f.ui.deinit(f.core.session);
    f.core.alloc.destroy(f);
}

pub fn draw(f: *Face) void {
    f.core.seize();
    defer f.core.free();
    const ui = &f.ui;
    const s = f.core.session;
    const g = &ui.screen;
    if (!g.ensure()) return;
    ui.count = 0;
    ui.window = null;
    if (f.core.module(0)) |m| if (m.state == .pocket) {
        Ui.FmPanel.draw(ui, s, true);
        f.head();
        return;
    };
    g.rect(0, 0, g.w, g.h, style.back);
    f.head();
    for (f.panels[0..f.count]) |*p| {
        const m = f.core.module(p.part) orelse continue;
        g.rect(p.x, p.y, p.w, p.h, style.panel);
        g.frame(p.x, p.y, p.w, p.h, style.edge);
        if (m.kind == .drums or m.state == .drum) {
            drumFace(ui, s, m, p);
        } else {
            rack.drawHead(ui, s, m, p.x, p.y, p.w, style.colorFor(m), false);
            panel.draw(ui, s, m, p.x + 4, p.y + 25, p.lines);
        }
        if (m.kind == .wolf16) panel.drawSample(ui, m, p.x + 4, p.y + 25 + 2 * panel.line + 6);
    }
    const d = f.core.device;
    const says = if (ui.status.len > 0) ui.status else if (d.sort == .drum or d.sort == .sampler)
        "Use your host's MIDI track to record and edit patterns."
    else
        d.what;
    g.text(.small, gap + 2, g.h - low + 5, if (ui.status.len > 0) style.bright else style.dim, style.fit(says, style.small(g.w - 2 * gap)));
}
// Clip keys, rack browsers and patch outputs belong to a project. A
// host owns the arrangement, but can always audition the same DSP here.
fn drumFace(ui: *Ui, s: *const Session, m: *const Module, p: *const Panel) void {
    const g = &ui.screen;
    const x = p.x + 4;
    const y = p.y + 25;
    g.rect(p.x, p.y, p.w, 2, style.drums);
    if (m.kind == .drums) {
        g.text(.small, x + 4, p.y + 7, style.drums, "DRUM STATION    /    128 PADS");
        g.text(.small, x + 288, p.y + 7, style.dim, "VOICE   /   MIX");
        return panel.hostPads.draw(ui, s, m, x, y);
    }
    ui.small(x, p.y + 4, 72, 19, "PREVIEW", style.drums, false, .{ .hear = m.id });
    const right = x + 82;
    if (Module.voiceIndex(m.kind)) |index| rack.voiceButtons(ui, m, index, right, p.y);
    const meter = right + rack.voiceHeaderWidth(m.kind);
    const level: f32 = @bitCast(m.level.load(.monotonic));
    const w = p.x + p.w - meter - 8;
    g.rect(meter, p.y + 10, w, 4, style.deep);
    g.rect(meter, p.y + 10, @intFromFloat(std.math.clamp(level, 0, 1) * @as(f32, @floatFromInt(w))), 4, style.teal);
    panel.settings(ui, s, m, m.about.params, x, y, p.lines);
}

fn head(f: *Face) void {
    const g = &f.ui.screen;
    const d = f.core.device;
    g.text(.value, gap + 2, 8, style.bright, d.name);
    const w = Screen.measure(.small, Shelf.maker, 0);
    g.text(.small, g.w - gap - 2 - w, 12, style.dim, Shelf.maker);
    const h = &f.core.session.history;
    for (f.keys(), [_][]const u8{ "UNDO", "REDO" }, [_]bool{ h.now > 0, h.now + 1 < h.states.items.len }) |a, word, can| {
        g.frame(a.x, a.y, a.w, a.h, style.edge);
        g.center(.small, a.x + @divTrunc(a.w, 2), a.y + @divTrunc(a.h, 2), if (can) style.bright else style.off, word, 0);
    }
}
/// Where the two buttons at the top stand.
fn keys(f: *const Face) [2]style.Area {
    const right = f.ui.screen.w - gap - 12 - Screen.measure(.small, Shelf.maker, 0);
    return .{ .{ .x = right - 96, .y = 7, .w = 44, .h = 20 }, .{ .x = right - 48, .y = 7, .w = 44, .h = 20 } };
}

/// Whether somebody holds something.
pub fn busy(f: *const Face) bool {
    return f.ui.drag != .none or f.ui.fm_panel.mouse != null or f.ui.fm_panel.dial != null or f.ui.fm_panel.editing;
}
/// Again and again. True if there is something new to see. `held` says that somebody holds
/// something in another window of the same plug-in.
pub fn tick(f: *Face, held: bool) bool {
    f.core.seize();
    defer f.core.free();
    if (f.turnover != f.core.turnover) {
        // What somebody holds belongs to a song that is gone.
        f.turnover = f.core.turnover;
        f.ui.drag = .none;
        f.ui.fm_panel = .{};
        f.ui.status = "";
        f.awake = 3;
    }
    f.core.pulse(held or f.busy());
    // The host may turn a knob at any time, and the meters move.
    if (f.moving()) f.awake = @max(f.awake, 1);
    if (f.awake == 0) return false;
    f.awake -= 1;
    f.draw();
    return true;
}
/// A number for everything that the panels show, so that a window at rest costs nothing.
fn moving(f: *Face) bool {
    var h = std.hash.Wyhash.init(f.core.turnover);
    for (0..f.count) |i| {
        const m = f.core.module(i) orelse continue;
        if (m.state == .pocket) for (&m.state.pocket.lights) |*bits| h.update(std.mem.asBytes(&bits.load(.monotonic)));
        h.update(std.mem.asBytes(&m.level.load(.monotonic)));
        h.update(&.{@intFromBool(m.off.load(.monotonic))});
        for (m.about.params, 0..) |*p, k| {
            if (p.hidden and m.kind != .drums) continue;
            h.update(std.mem.asBytes(&m.heard(k)));
        }
    }
    const now = h.final();
    defer f.seen = now;
    return now != f.seen;
}

pub const Mods = struct { shift: bool = false, option: bool = false };
fn modify(f: *Face, mods: Mods) void {
    f.ui.fine = mods.shift;
    f.ui.twin = mods.option;
    f.awake = 3;
}
pub fn down(f: *Face, x: i32, y: i32, clicks: usize, mods: Mods) void {
    f.core.seize();
    defer f.core.free();
    f.modify(mods);
    for (f.keys(), [_]bool{ false, true }) |a, again| if (a.has(x, y)) return f.undo(again);
    Core.enter();
    defer Core.leave();
    if (f.ui.fm_panel.host) return Ui.FmPanel.down(&f.ui, f.core.session, &f.ui, x, y, clicks);
    f.ui.down(f.core.session, x, y, clicks);
    // Nothing can be carried out of here.
    if (f.ui.drag == .carry) f.ui.drag = .none;
}
pub fn move(f: *Face, x: i32, y: i32, mods: Mods) void {
    f.core.seize();
    defer f.core.free();
    f.modify(mods);
    if (f.ui.fm_panel.host) return Ui.FmPanel.move(&f.ui, f.core.session, x, y);
    f.ui.move(f.core.session, x, y);
}
pub fn up(f: *Face, x: i32, y: i32, mods: Mods) void {
    f.core.seize();
    defer f.core.free();
    f.modify(mods);
    Core.enter();
    defer Core.leave();
    if (f.ui.fm_panel.host) return Ui.FmPanel.up(&f.ui, f.core.session, x, y);
    f.ui.up(f.core.session, x, y);
}
/// The wheel turns the knob below the mouse.
pub fn wheel(f: *Face, x: i32, y: i32, dy: i32, mods: Mods) void {
    if (f.busy() or dy == 0) return;
    const h = f.ui.over(x, y) orelse return;
    if (h.action != .knob) return;
    f.down(x, y, 1, mods);
    f.move(x, y - dy, mods);
    f.up(x, y - dy, mods);
}
/// The window has gone away, with whatever was held.
pub fn letGo(f: *Face) void {
    if (f.busy()) f.up(-1, -1, .{});
}
/// Takes back the last thing that somebody has done here, or does it again.
pub fn undo(f: *Face, again: bool) void {
    f.core.seize();
    defer f.core.free();
    f.letGo();
    f.awake = 3;
    f.ui.status = "";
    Core.enter();
    defer Core.leave();
    const s = f.core.session;
    _ = (if (again) s.history.redo(s) else s.history.undo(s)) catch |e| return f.ui.say(e);
}
/// The sampler that asks for a file since the last time, if one does.
pub fn wish(f: *Face) ?u32 {
    const w = f.ui.wants orelse return null;
    f.ui.wants = null;
    return if (w == .sample) w.sample else null;
}
/// Which part takes a sound at this place, or the first that does.
fn taker(f: *const Face, x: i32, y: i32) ?Ui.Target {
    if (f.ui.over(x, y)) |h| if (h.action == .pad) return .{ .pad = h.action.pad };
    var first: ?u32 = null;
    for (f.panels[0..f.count]) |*p| {
        const m = f.core.module(p.part) orelse continue;
        if (m.kind == .drums) return .{ .pad = .{ .id = m.id, .index = m.chosen } };
        if (!takes(m)) continue;
        if (x >= p.x and y >= p.y and x < p.x + p.w and y < p.y + p.h) return .{ .sampler = m.id };
        first = first orelse m.id;
    }
    return .{ .sampler = first orelse return null };
}
fn takes(m: *const Module) bool {
    return Session.sampler(m) != null or Session.convolver(m) != null or Session.takesSound(m);
}
/// Whether a file could be let go of here.
pub fn welcomes(f: *const Face, x: i32, y: i32, path: []const u8) bool {
    return Sound.isSound(path) and f.taker(x, y) != null;
}
pub fn drop(f: *Face, x: i32, y: i32, paths: []const []const u8) void {
    if (paths.len == 0) return;
    f.awake = 3;
    f.receive(paths, f.taker(x, y) orelse {
        f.ui.status = "This device takes no sounds.";
        return;
    });
}
/// Loads a file into the part that has asked for one.
pub fn load(f: *Face, id: u32, path: []const u8) void {
    f.receive(&.{path}, .{ .sampler = id });
}
fn receive(f: *Face, paths: []const []const u8, to: Ui.Target) void {
    f.core.seize();
    defer f.core.free();
    f.awake = 3;
    f.ui.status = "";
    for (paths) |p| if (!Sound.isSound(p)) {
        f.ui.status = "This is no sound file.";
        return;
    };
    Core.enter();
    defer Core.leave();
    const s = f.core.session;
    f.ui.say(f.ui.receive(s, paths, to));
    f.ui.mark(s);
}

test "plug-in voice headers fit and click through to the host" {
    const alloc = std.testing.allocator;
    for ([_][]const u8{ "sh101", "grain", "reef", "bison", "wolf16" }) |word| {
        const c = try Core.create(alloc, Shelf.byWord(word).?, 48000);
        defer c.destroy();
        const f = try Face.create(c, null);
        defer f.destroy();
        const k = for (c.params, 0..) |p, i| {
            if (std.mem.eql(u8, p.about.name, "VOICES")) break i;
        } else return error.NoVoiceCount;
        const p = c.params[k];
        const box = f.panels[p.part];
        const m = c.module(p.part).?;
        try std.testing.expect(box.w >= rack.headWidth(m, false));
        for ([_]u4{ 1, 8, 0 }) |n| {
            if (n < p.about.min) continue;
            f.draw();
            const area = for (f.ui.hits[0..f.ui.count]) |hit| {
                if (hit.action == .voice_count and hit.action.voice_count.id == m.id and hit.action.voice_count.notes == n)
                    break hit.at;
            } else return error.MissingSelector;
            try std.testing.expect(area.x >= box.x and area.x + area.w <= box.x + box.w - 18);
            const x = area.x + @divTrunc(area.w, 2);
            const y = area.y + @divTrunc(area.h, 2);
            try std.testing.expect(f.ui.over(x, y).?.action == .voice_count);
            f.down(x, y, 1, .{});
            f.up(x, y, .{});
            _ = f.tick(false);
            try std.testing.expectEqual(n, m.get(p.index));
            try std.testing.expectEqual(m.shareAt(p.index, @floatFromInt(n)), c.shareOf(k));
        }
    }
}

test "plug-in FM-1 hardware keyboard reaches the audio graph and releases on close" {
    for (Module.Pocket.kinds) |kind| {
        const c = try Core.create(std.testing.allocator, Shelf.byWord(@tagName(kind)).?, 48000);
        defer c.destroy();
        const f = try Face.create(c, null);
        defer f.destroy();
        f.draw();
        try std.testing.expect(f.ui.fm_panel.host);
        try std.testing.expectEqual(Ui.FmPanel.width, f.ui.screen.w);
        try std.testing.expectEqual(Ui.FmPanel.height, f.ui.screen.h);
        const m = c.module(0).?;
        f.down(118, 575, 1, .{});
        try std.testing.expect(f.busy());
        var out: [2][512]f32 = undefined;
        c.run(512, .{}, &.{}, &.{ &out[0], &out[1] });
        const mask = @as(u64, 1) << 53;
        try std.testing.expect(m.state.pocket.lights[0].load(.monotonic) & mask != 0);
        if (kind == .fm1_pocket) {
            var peak: f32 = 0;
            for (out[0]) |v| peak = @max(peak, @abs(v));
            try std.testing.expect(peak > 0);
        }
        f.letGo();
        try std.testing.expect(!f.busy());
        c.run(512, .{}, &.{}, &.{ &out[0], &out[1] });
        try std.testing.expectEqual(0, m.state.pocket.lights[0].load(.monotonic));
    }
}

test "plug-in drums preview without a clip and export only stereo controls" {
    for ([_]Module.Kind{ .drumskin, .wolf16, .drums }) |kind| {
        const c = try Core.create(std.testing.allocator, Shelf.byWord(Module.word(kind)).?, 48000);
        defer c.destroy();
        const f = try Face.create(c, null);
        defer f.destroy();
        const m = c.module(0).?;
        if (kind == .drums) {
            // Exercise the second word of the kit's audition mask.
            try c.session.setPad(m.id, 127, .monster_hat);
            m.chosen = 127;
            var last_insert = false;
            for (c.params) |p| {
                try std.testing.expect(p.index < Drum.bus(0));
                if (p.index == Drum.insert(127, Drum.slots - 1) + 1) last_insert = true;
            }
            try std.testing.expect(last_insert);
        }
        f.draw();
        var play: ?style.Area = null;
        var pads: usize = 0;
        for (f.ui.hits[0..f.ui.count]) |hit| {
            const a = hit.at;
            try std.testing.expect(a.x >= 0 and a.y >= 0 and a.x + a.w <= f.ui.screen.w and a.y + a.h <= f.ui.screen.h);
            switch (hit.action) {
                .preset => return error.MissingProjectBrowser,
                .canyon => |act| switch (act) {
                    .preview_pad, .locate, .bank, .fx_move => {},
                    else => return error.ProjectOnlyAction,
                },
                .choice => |v| if (kind == .drums and v.setting.id == m.id) {
                    try std.testing.expect(v.setting.index < Drum.bus(0));
                },
                .pad => |v| {
                    pads += 1;
                    if (v.index == 127) play = a;
                },
                .hear => if (kind != .drums and play == null) {
                    play = a;
                },
                else => {},
            }
        }
        try std.testing.expectEqual(if (kind == .drums) @as(usize, 16) else 0, pads);
        const button = play orelse return error.NoDrumPreview;
        const x = button.x + @divTrunc(button.w, 2);
        const y = button.y + @divTrunc(button.h, 2);
        if (kind == .drums) m.chosen = 126;
        f.down(x, y, 1, .{});
        f.up(x, y, .{});
        if (kind == .drums) try std.testing.expect(m.chosen == 127);
        var out: [2][512]f32 = undefined;
        var peak: f32 = 0;
        for (0..8) |_| {
            c.run(512, .{}, &.{}, &.{ &out[0], &out[1] });
            for (out[0]) |v| peak = @max(peak, @abs(v));
        }
        try std.testing.expect(peak > 0.0001);
    }
}

test "every exported drum voice fits on the selected pad panel" {
    for (Shelf.all) |*d| {
        const kind = d.part(0) orelse continue;
        const synth = Module.synthOf(kind) orelse continue;
        const params = Module.describe(kind).params;
        var cells: [128]panel.Cell = undefined;
        const cols = panel.arrange(null, params[0..Drum.onPad(synth, params.len)], 2, &cells)[1];
        try std.testing.expect(cols * panel.unit <= panel.hostPads.w);
    }
}
