//! The keyboard is a view onto the open clip. No transport, timer, audio
//! callback or pattern of its own. A mouse-down names an absolute step.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Drum = @import("../../rack/drum.zig");
const Track = @import("../../rack/track.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const ticks = Track.ticks_per_step;
const Clip = Track.Clip;
pub const width = 420;
const steps = 16;

pub const Look = enum { retro, chrono };
pub const Palette = enum {
    classic,
    neon,
    rainbow,
    orange,
    red,
    yellow,
    white,
    lime,
    aqua,
    blue,
    violet,
    pink,
    const tones = [_]u32{ 0xff8830, 0xff4d46, 0xffd455, 0xfff6e6, 0x9bff44, 0x32f6db, 0x48a3ff, 0xa986ff, 0xff5bba };
    pub fn color(p: Palette, i: usize) u32 {
        const neon_colors = [_]u32{ 0x27fff4, 0xff43c1, 0xaf68ff, 0xaaff26 };
        const spectrum = [_]u32{ 0xff4864, 0xff6946, 0xff9332, 0xffc534, 0xffed3f, 0xbced41, 0x74f053, 0x38fa96, 0x2de2bf, 0x39e9f7, 0x22bcff, 0x568aff, 0x776bff, 0xaf63ff, 0xe856ff, 0xff4cbe };
        return switch (p) {
            .classic => tones[i / 4],
            .neon => neon_colors[i / 4],
            .rainbow => spectrum[i],
            else => tones[@backingInt(p) - @backingInt(Palette.orange)],
        };
    }
};
pub const Hit = struct { id: u32, clip: u32, step: u16, pitch: u7, lane: u2 };
pub const Page = struct { clip: u32, number: u16 };
const Row = struct {
    rack: ?*const Module = null,
    pad: u8 = 0,
    pitch: u7,
    lane: u2,
    fn matches(r: Row, pitch: u7) bool {
        if (r.rack) |rack| return Drum.padFor(rack, pitch) == r.pad;
        return pitch == r.pitch;
    }
};

// Own pad modules take their key from the kit, even when the keyboard
// is visible in a separate panel for a child other than the selected pad.
fn rowOf(s: *const Session, m: *const Module) ?Row {
    const owner = s.homeOf(m) orelse return null;
    if (owner != s.open.strip or s.strip().sort() != .midi) return null;
    const rack = if (m.parent != 0) s.patch.find(m.parent) orelse return null else if (m.kind == .drums) m else null;
    // All Drum Station surfaces address the clip's drum lane, including
    // when the track has other note paths. Only standalone voices follow
    // their individual note cables.
    if (rack) |kit| {
        if (kit.kind != .drums) return null;
        const pad = if (m.parent != 0) m.pad else kit.chosen;
        if (pad >= Drum.pads) return null;
        return .{ .rack = kit, .pad = pad, .pitch = Drum.keyOf(pad), .lane = Track.drum_lane };
    }
    var lane: u2 = Track.drum_lane;
    // Choose the lane feeding this module, not a different cable on the same track.
    var direct: u4 = 0;
    for (s.patch.cables.items) |c| {
        if (c.muted or c.from != s.strip().module.id or c.to != m.id or c.input != 0) continue;
        if (c.output == Track.all) direct = 0xf else if (c.output >= Track.first_lane and c.output < Track.first_lane + Track.lanes)
            direct |= @as(u4, 1) << @intCast(c.output - Track.first_lane);
    }
    if (direct == 0) lane = s.outputLane(owner, lane) else if (direct & (1 << Track.drum_lane) == 0) lane = @intCast(@ctz(direct));
    if (Module.synthOf(m.kind) == null) return null;
    const key = m.nearest(m.params.len - 1);
    return .{ .pitch = if (key == 0) Drum.first_key else @intCast(key), .lane = lane };
}

fn played(c: *const Clip, row: Row, step: u16) ?usize {
    if (row.rack) |kit| return Ui.Canyon.first(kit, c, .{ .pad = row.pad, .step = step });
    for (c.notes(), 0..) |n, i| {
        const at = n.start / ticks;
        if (at > step) break;
        if (at == step and n.lane == row.lane and row.matches(n.pitch)) return i;
    }
    return null;
}
fn generated(ui: *Ui, s: *const Session, c: *const Clip, row: Row, base: u16, velocity: ?*[steps]u8) u16 {
    if (!c.sequencer or c.silent & (@as(u4, 1) << row.lane) != 0 or c.pattern.count <= row.lane) return 0;
    const pass = Ui.clip.passOf(s, c);
    const start = pass * c.length() + @as(i64, base) * ticks;
    var mask: u16 = 0;
    for (ui.work.sequence(c, pass)) |n| {
        if (n.lane != row.lane or n.tick < start or n.tick >= start + steps * ticks or !row.matches(n.pitch)) continue;
        const index: u4 = @intCast(@divTrunc(n.tick - start, ticks));
        mask |= @as(u16, 1) << index;
        if (velocity) |v| v[index] = n.velocity;
    }
    return mask;
}
fn check(ui: *Ui, s: *const Session, hit: Hit) ?Row {
    const m = s.patch.find(hit.id) orelse return null;
    const row = rowOf(s, m) orelse return null;
    const c = &(s.slot() orelse return null).clip;
    if (c.id != hit.clip or row.pitch != hit.pitch or row.lane != hit.lane or hit.step >= c.steps) return null;
    if (!Ui.Canyon.editable(ui, s)) return null;
    if (!row.matches(row.pitch)) {
        ui.status = @import("tracker.zig").alias_warning;
        return null;
    }
    return row;
}
fn change(ui: *Ui, s: *Session, c: *Clip, row: Row, step: u16, erase: bool) bool {
    if (row.rack) |kit| return Ui.Canyon.paintKit(ui, s, kit, c, .{ .pad = row.pad, .step = step }, erase);
    if (played(c, row, step)) |i| {
        if (!erase) return false;
        std.mem.copyForwards(Clip.Played, c.played[i .. c.count - 1], c.played[i + 1 .. c.count]);
        c.count -= 1;
    } else {
        if (erase) return false;
        if (generated(ui, s, c, row, step - step % steps, null) & (@as(u16, 1) << @intCast(step % steps)) != 0) {
            ui.status = "Generated hit. Convert the sequenced lane to notes before editing it.";
            return false;
        }
        if (!c.add(.{ .start = @as(u32, step) * ticks, .length = ticks, .lane = row.lane, .pitch = row.pitch, .velocity = ui.canyon.box.velocity })) {
            ui.status = "This clip is full.";
            return false;
        }
    }
    return true;
}
pub const Layer = enum {
    hits,
    vel,
    pitch,
    filter,
    position,
    a,
    b,
    c,
    d,
    fn value(l: Layer, n: Clip.Played) i32 {
        const w: Drum.Locks = @bitCast(n.locks);
        return switch (l) {
            .hits => 0,
            .vel => n.velocity,
            .pitch => w.pitch,
            .filter => 127 - @as(i32, w.filter),
            .position => n.offset,
            inline .a, .b, .c, .d => |tag| @field(w, @tagName(tag)),
        };
    }
    fn put(l: Layer, n: *Clip.Played, v: i32) void {
        var w: Drum.Locks = @bitCast(n.locks);
        switch (l) {
            .hits => return,
            .vel => n.velocity = @intCast(std.math.clamp(v, 1, 127)),
            .pitch => w.pitch = @intCast(std.math.clamp(v, -12, 12)),
            .filter => w.filter = @intCast(127 - std.math.clamp(v, 0, 127)),
            .position => n.offset = @intCast(std.math.clamp(v, 0, 99)),
            inline .a, .b, .c, .d => |tag| @field(w, @tagName(tag)) = @intCast(std.math.clamp(v, 0, 31)),
        }
        n.locks = @bitCast(w);
    }
};
pub fn layers(ui: *Ui, x: i32, y: i32, w: i32) void {
    const labels = if (w < 45) [_][]const u8{ "HIT", "VEL", "TUNE", "LPF", "POS", "A", "B", "C", "D" } else [_][]const u8{ "HITS", "VEL", "PITCH", "FILTER", "POS", "SEND A", "SEND B", "SEND C", "SEND D" };
    for (labels, 0..) |label, i| {
        const l: Layer = @fromBackingInt(@intCast(i));
        ui.small(x + @as(i32, @intCast(i)) * w, y, w - 2, 21, label, style.teal, ui.canyon.layer == l, .{ .canyon = .{ .layer = l } });
    }
}
pub fn down(ui: *Ui, s: *Session, hit: Hit) void {
    return begin(ui, s, hit, 0, false);
}
pub fn begin(ui: *Ui, s: *Session, hit: Hit, y: i32, twice: bool) void {
    const r = check(ui, s, hit) orelse return;
    if (r.rack) |kit| if (kit.id != hit.id) {
        if (s.patch.find(kit.id)) |parent| Ui.Canyon.select(ui, parent, r.pad);
    };
    const c = &s.slot().?.clip;
    const layer = ui.canyon.layer;
    if (layer != .hits and r.rack != null) {
        const index = played(c, r, hit.step) orelse {
            ui.status = "Add a hit first in HITS.";
            return;
        };
        const n = &c.played[index];
        if (twice) {
            layer.put(n, switch (layer) {
                .vel => ui.canyon.box.velocity,
                .filter => 127,
                else => 0,
            });
            s.commit();
            return;
        }
        ui.drag = .{ .canyon = .{ .layer = layer, .keys = hit, .id = c.id, .rack = hit.id, .first = .{ .pad = r.pad, .step = hit.step }, .last = hit.step, .field = .note, .y = y, .original = layer.value(n.*), .note = index, .expected = n.* } };
        return;
    }
    const erase = played(c, r, hit.step) != null;
    const npage = hit.step / steps;
    if (ui.canyon.strip_steps and hit.id == (if (r.rack) |kit| kit.id else 0) and npage == ui.canyon.page + 1) {
        ui.canyon.second_row = npage;
    } else {
        ui.canyon.page = npage;
        ui.canyon.second_row = null;
    }
    if (!change(ui, s, c, r, hit.step, erase)) return;
    s.commit();
    ui.drag = .{ .canyon = .{ .keys = hit, .id = c.id, .rack = hit.id, .first = .{ .pad = r.pad, .step = hit.step }, .last = hit.step, .field = .note, .y = 0, .erase = erase, .visited = @as(u16, 1) << @intCast(hit.step % steps) } };
}
pub fn drag(ui: *Ui, s: *Session, g: *Ui.Canyon.Grip, x: i32, y: i32) void {
    const hit = g.keys.?;
    if (g.layer != .hits) {
        _ = check(ui, s, hit) orelse return;
        const clip = &s.slot().?.clip;
        if (g.note >= clip.count or !std.meta.eql(clip.played[g.note], g.expected.?)) return;
        const n = &clip.played[g.note];
        const scale: i32 = switch (g.layer) {
            .pitch => 4,
            .a, .b, .c, .d => 3,
            else => 1,
        };
        g.layer.put(n, g.original + @divTrunc(g.y - y, scale));
        if (!std.meta.eql(n.*, g.expected.?)) {
            g.expected = n.*;
            s.commit();
        }
        return;
    }
    const a = (ui.over(x, y) orelse return).action;
    if (a != .canyon or a.canyon != .keys) return;
    const to = a.canyon.keys;
    if (to.id != hit.id or to.clip != hit.clip or to.step / steps != hit.step / steps or to.lane != hit.lane or to.pitch != hit.pitch) return;
    const r = check(ui, s, to) orelse return;
    const c = &s.slot().?.clip;
    var changed = false;
    while (g.last != to.step) {
        if (g.last < to.step) g.last += 1 else g.last -= 1;
        const mask = @as(u16, 1) << @intCast(g.last % steps);
        if (g.visited & mask != 0) continue;
        g.visited |= mask;
        changed = change(ui, s, c, r, g.last, g.erase) or changed;
    }
    if (changed) s.commit();
}

pub fn page(ui: *Ui, s: *const Session, p: Page) void {
    const c = &(s.slot() orelse return).clip;
    if (p.clip != c.id or @as(u32, p.number) * steps >= c.steps) return;
    ui.canyon.second_row = null;
    ui.canyon.page = p.number;
    ui.canyon.follow = false;
}
fn readout(g: *Screen, x: i32, y: i32, w: i32, value: i32, color: u32) void {
    var buf: [8]u8 = undefined;
    g.rect(x, y, w, 15, style.deep);
    g.center(.small, x + @divTrunc(w, 2), y + 7, color, style.print(&buf, "{d}", .{value}), 0);
}
fn keycap(g: *Screen, x: i32, y: i32, i: usize, led: u32, active: bool, ghost: bool, cursor: bool, valid: bool, compact: bool) void {
    const trim: i32 = if (compact) 14 else 0;
    const body: u32 = if (active) Screen.mix(led, 0xffffff, 28, 100) else if (ghost) Screen.mix(0x202332, led, 32, 100) else if (valid) 0x303643 else 0x151821;
    const edge: u32 = if (active) led else if (ghost) Screen.mix(0x202332, led, 62, 100) else if (valid) 0x434a5a else 0x232635;
    const ink: u32 = if (active) 0x111420 else if (ghost) 0xfdfcff else if (valid) 0xc7cddc else 0x535865;
    const top = y + @as(i32, if (active) (if (compact) 1 else 3) else 0);
    g.rect(x - 1, y - 1, 25, 47 - trim, 0x080a10);
    // Raised skirt, bevel, matte top, light pipe and engraved step number.
    g.rect(x, top + 2, 23, y + 44 - trim - top, Screen.mix(edge, 0x060811, 45, 100));
    g.rect(x + 1, top, 21, y + 41 - trim - top, edge);
    g.rect(x + 2, top + 2, 19, y + 36 - trim - top, body);
    g.rect(x + 2, top + 1, 19, 1, Screen.mix(body, 0xffffff, 29, 100));
    g.rect(x + 2, top + 2, 1, y + 35 - trim - top, Screen.mix(body, 0xffffff, 13, 100));
    g.rect(x + 20, top + 2, 1, y + 35 - trim - top, Screen.mix(body, 0x000000, 19, 100));
    g.rect(x + 3, y + 34 - trim, 17, 3, Screen.mix(body, 0x000000, 11, 100));
    g.rect(x + 3, y + 37 - trim, 17, 1, Screen.mix(body, 0x000000, 40, 100));
    // Cast the LED onto the cap after drawing the chassis. Each glow is
    // clipped at the viewport so a long kit does not shade offscreen rows.
    if (valid) g.glow(@floatFromInt((x + 11) * Screen.scale), @floatFromInt((top + 6) * Screen.scale), 16, led, if (active or ghost) 0.66 else 0.26);
    if (active or cursor) g.glow(@floatFromInt((x + 11) * Screen.scale), @floatFromInt((y + 41 - trim) * Screen.scale), 14, led, 0.48);
    g.rect(x + 5, top + 5, 13, 3, if (active) 0xffffff else if (valid) led else 0x2b3039);
    var num: [4]u8 = undefined;
    g.center(.small, x + 11, top + 20 - @divTrunc(trim, 2), ink, style.print(&num, "{d:0>2}", .{i + 1}), 0);
    if (active) g.rect(x + 7, y + 31 - trim, 9, 2, ink);
    if (ghost and !active) g.rect(x + 10, y + 31 - trim, 3, 3, led);
    if (cursor) g.rect(x, y + 47 - trim, 23, 3, 0xffffff);
}
fn squareKey(g: *Screen, x: i32, y: i32, i: usize, led: u32, active: bool, ghost: bool, cursor: bool, valid: bool) void {
    const body: u32 = if (active) Screen.mix(led, 0xffffff, 24, 100) else if (ghost) Screen.mix(0x151822, led, 37, 100) else if (valid) 0x303643 else 0x151821;
    const edge: u32 = if (active or ghost) led else if (valid) 0x434a5a else 0x232635;
    const top = y + @as(i32, @intFromBool(active));
    g.rect(x, y, 24, 21, 0x080a10);
    g.rect(x + 1, top + 1, 22, y + 18 - top, edge);
    g.rect(x + 2, top + 2, 20, y + 15 - top, body);
    g.rect(x + 2, y + 17, 20, 2, Screen.mix(edge, 0x080a10, 47, 100));
    if (valid) {
        g.glow(@floatFromInt((x + 12) * Screen.scale), @floatFromInt((top + 3) * Screen.scale), 10, led, if (active or ghost) 0.64 else 0.28);
        g.rect(x + 7, top + 2, 10, 1, if (active) 0xffffff else led);
    }
    var num: [4]u8 = undefined;
    const ink: u32 = if (active) 0x111420 else if (valid) 0xdde3ee else 0x535865;
    g.center(.small, x + 12, top + 10, ink, style.print(&num, "{d}", .{i + 1}), 0);
    if (ghost and !active) g.rect(x + 3, top + 4, 2, 2, led);
    if (cursor) g.rect(x + 1, y + 19, 22, 2, 0xffffff);
}

/// Both looks use the same clip, hit rectangles, palette and page.
pub fn styleButtons(ui: *Ui, x: i32, y: i32) void {
    const retro = ui.canyon.key_style == .retro;
    ui.small(x, y, 49, 21, "RETRO", style.drums, retro, .{ .canyon = .{ .key_style = .retro } });
    ui.small(x + 52, y, 57, 21, "CHRONO", style.teal, !retro, .{ .canyon = .{ .key_style = .chrono } });
}
fn flatKey(g: *Screen, a: style.Area, i: usize, led: u32, velocity: u8, active: bool, ghost: bool, cursor: bool, valid: bool) void {
    const base: u32 = if (!valid) style.deep else if (i % 4 == 0) style.raised else style.panel;
    const fill = if (active or ghost) Screen.mix(base, led, if (active) 2 else 1, 5) else base;
    g.rect(a.x, a.y, a.w, a.h, fill);
    if (active or ghost) {
        const bar = @max(1, @divTrunc((a.w - 6) * velocity, 127));
        g.rect(a.x + 3, a.y + a.h - 4, bar, 2, led);
        if (active) g.rect(a.x + 2, a.y + 2, 4, 3, led);
        if (ghost) g.rect(a.x + a.w - 5, a.y + 2, 3, 3, led);
    }
    if (active or cursor) g.frame(a.x, a.y, a.w, a.h, led);
    if (cursor) g.rect(a.x, a.y, a.w, 2, style.teal);
    var buf: [4]u8 = undefined;
    const ink: u32 = if (!valid) style.off else if (active or ghost) style.bright else style.dim;
    g.center(.small, a.x + @divTrunc(a.w, 2), a.y + @divTrunc(a.h, 2), ink, style.print(&buf, "{d}", .{i + 1}), 0);
}
pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
    drawView(ui, s, m, x, y, .line);
}
/// Two consecutive sixteen-step rows in the 417 by 120 strip.
pub fn drawPair(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
    drawView(ui, s, m, x, y, .pair);
}
/// The same clip and page in a 96 by 84 voice faceplate.
pub fn drawSquare(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
    drawView(ui, s, m, x, y, .square);
}
const Layout = enum { line, pair, square };
pub fn navigation(ui: *Ui, s: *const Session, x: i32, y: i32) void {
    const c = &(s.slot() orelse return).clip;
    if (c.steps == 0) return;
    const v = &ui.canyon;
    const last = (c.steps - 1) / steps;
    var n = @min(v.page, last);
    if (v.follow and ui.drag != .canyon) if (s.where()) |t| {
        n = @as(u16, @intFromFloat(@mod(t, @as(f64, @floatFromInt(c.length()))) / ticks)) / steps;
    };
    var buf: [20]u8 = undefined;
    ui.small(x, y, 24, 21, "<", style.teal, false, .{ .canyon = .{ .keys_page = .{ .clip = c.id, .number = n -| 1 } } });
    ui.screen.center(.small, x + 62, y + 10, style.bright, style.print(&buf, "{d}-{d}", .{ n * 16 + 1, @min(c.steps, n * 16 + 16) }), 0);
    ui.small(x + 100, y, 24, 21, ">", style.teal, false, .{ .canyon = .{ .keys_page = .{ .clip = c.id, .number = @min(last, n + 1) } } });
    ui.small(x + 128, y, 55, 21, "FOLLOW", style.teal, v.follow, .{ .canyon = .{ .keys_follow = n } });
}
pub fn station(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, pair: bool) void {
    render(ui, s, m, x, y, if (pair) .pair else .line, width + 32, 0);
}
pub fn strip(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    render(ui, s, m, x, y, .line, w, h);
}
fn drawView(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, layout: Layout) void {
    render(ui, s, m, x, y, layout, 0, 0);
}
fn render(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, layout: Layout, span: i32, key_h: i32) void {
    const g = &ui.screen;
    const v = &ui.canyon;
    const row = rowOf(s, m);
    const c: ?*const Clip = if (row != null and s.slot() != null and s.slot().?.clip.steps > 0) &s.slot().?.clip else null;
    const when = s.where();
    const cursor: ?u16 = if (c != null and when != null) @intFromFloat(@mod(when.?, @as(f64, @floatFromInt(c.?.length()))) / ticks) else null;
    // Canyon, Touch, standalone drums and the squares share a page number in
    // units of 16, even with two adjacent rows visible.
    const pair = layout == .pair;
    const stride: u16 = if (pair) 2 else 1;
    const last = if (c) |clip| (clip.steps - 1) / steps else 0;
    const number = if (v.follow and cursor != null and ui.drag != .canyon) cursor.? / steps else @min(v.page, last);
    const start = number;
    const base = start * steps;
    const swatches = y + @as(i32, if (pair) 97 else 82);
    if (layout != .square and key_h == 0) {
        const h: i32 = if (pair) 120 else 105;
        g.rect(x, y, @max(span, width) - 3, h, 0x10121b);
        g.frame(x, y, @max(span, width) - 3, h, 0x373c4d);
        var buf: [44]u8 = undefined;
        const label = if (row) |r| if (c == null) "CHOOSE MIDI CLIP" else if (r.rack != null) style.print(&buf, "PAD {d:0>2}  /  MIDI {d}", .{ r.pad + 1, r.pitch }) else style.print(&buf, "MIDI {d}   LANE {d}", .{ r.pitch, @as(usize, r.lane) + 1 }) else "SELECT TRACK";
        g.text(.small, x + 9, y + 9, style.bright, label);
        ui.small(x + 126, y + 4, 53, 21, "FOLLOW", style.teal, v.follow, .{ .canyon = .{ .keys_follow = number } });
        ui.small(x + 184, y + 4, 22, 21, "<", style.dim, false, .{ .canyon = .{ .keys_page = .{ .clip = if (c) |clip| clip.id else 0, .number = start -| 1 } } });
        const page_name = if (pair and c != null) style.print(&buf, "{d}-{d}", .{ base + 1, @min(base + 32, c.?.steps) }) else style.print(&buf, "{d}/{d}", .{ start / stride + 1, last / stride + 1 });
        g.center(.small, x + 238, y + 14, style.bright, page_name, 0);
        ui.small(x + 270, y + 4, 22, 21, ">", style.dim, false, .{ .canyon = .{ .keys_page = .{ .clip = if (c) |clip| clip.id else 0, .number = @min(start + 1, last) } } });
        styleButtons(ui, x + 302, y + 4);
    }
    for (0..stride) |j| {
        const first = base + @as(u16, @intCast(j)) * steps;
        var mask: u16 = 0;
        var ghost: u16 = 0;
        var velocity: [steps]u8 = @splat(0);
        var values: [steps]i32 = @splat(0);
        if (c) |clip| {
            if (first < clip.steps) ghost = generated(ui, s, clip, row.?, first, &velocity);
            for (clip.notes()) |n| {
                const at = n.start / ticks;
                if (at >= @as(u32, first) + steps) break;
                if (at >= first and n.lane == row.?.lane and row.?.matches(n.pitch)) {
                    if (mask & (@as(u16, 1) << @intCast(at - first)) == 0) values[at - first] = v.layer.value(n);
                    mask |= @as(u16, 1) << @intCast(at - first);
                    velocity[at - first] = n.velocity;
                }
            }
        }
        for (0..steps) |i| {
            const k: i32 = @intCast(i);
            const step = first + @as(u16, @intCast(i));
            const bit = @as(u16, 1) << @intCast(i);
            const valid = c != null and step < c.?.steps;
            const px = if (span > 0) x + @divTrunc(k * span, 16) else if (layout == .square) x + @mod(k, 4) * 24 else x + 6 + k * 25 + @divTrunc(k, 4) * 3;
            const py = if (key_h > 0) y else switch (layout) {
                .square => y + @divTrunc(k, 4) * 21,
                .line => y + 29,
                .pair => y + 27 + 35 * @as(i32, @intCast(j)),
            };
            const on = mask & bit != 0;
            const generated_hit = ghost & bit != 0;
            const led = v.key_color.color(i);
            if (span > 0) {
                const kw = x + @divTrunc((k + 1) * span, 16) - px;
                const kh = if (key_h > 0) key_h else if (pair) @as(i32, 32) else 46;
                const light = if (key_h > 0) Palette.rainbow.color(i) else led;
                if (v.key_style == .chrono and key_h == 0) flatKey(g, .{ .x = px, .y = py, .w = kw - 2, .h = kh }, i + j * steps, light, velocity[i], on, generated_hit, cursor == step, valid) else {
                    const top = py + @as(i32, if (on) 3 else 0);
                    const body: u32 = if (!valid) style.deep else if (on) light else Screen.mix(0x252832, light, if (generated_hit) 48 else 14, 100);
                    g.rect(px, py, kw - 2, kh, 0x080911);
                    g.rect(px + 1, top, kw - 4, py + kh - top - 3, Screen.mix(body, 0x000000, 45, 100));
                    g.rect(px + 2, top, kw - 6, py + kh - top - 7, body);
                    g.rect(px + 2, top, kw - 6, 1, Screen.mix(body, 0xffffff, 35, 100));
                    if (valid) {
                        g.glow(@floatFromInt((px + @divTrunc(kw, 2)) * Screen.scale), @floatFromInt((top + 5) * Screen.scale), 16, light, if (on or generated_hit) 0.76 else 0.29);
                        g.rect(px + 5, top + 4, kw - 12, 3, if (on) 0xffffff else light);
                    }
                    var buf: [8]u8 = undefined;
                    g.center(.small, px + @divTrunc(kw - 2, 2), top + @divTrunc(kh, 2), if (on) style.back else if (valid) style.bright else style.off, style.print(&buf, "{d}", .{i + j * steps + 1}), 0);
                    if (cursor == step) g.rect(px, py + kh - 3, kw - 2, 3, 0xffffff);
                }
                if (on and v.layer != .hits) readout(g, px + 1, py + @divTrunc(kh, 2) - 6, kw - 4, values[i], light);
                if (valid) ui.hit(px, py, kw, kh, .{ .canyon = .{ .keys = .{ .id = m.id, .clip = c.?.id, .step = step, .lane = row.?.lane, .pitch = row.?.pitch } } });
                continue;
            }
            if (v.key_style == .chrono) {
                const height: i32 = switch (layout) {
                    .square => 19,
                    .line => 46,
                    .pair => 32,
                };
                flatKey(g, .{ .x = px, .y = py, .w = 22, .h = height }, i + j * steps, led, velocity[i], on, generated_hit, cursor == step, valid);
            } else if (layout == .square) {
                squareKey(g, px, py, i, led, on, generated_hit, cursor == step, valid);
            } else {
                keycap(g, px, py, i + j * steps, led, on, generated_hit, cursor == step, valid, pair);
            }
            if (on and v.layer != .hits and row.?.rack != null) readout(g, px, py + 2, 22, values[i], led);
            if (valid) {
                const hit_y = if (layout == .square) py else py - 1;
                const hit_h: i32 = switch (layout) {
                    .square => 21,
                    .line => 49,
                    .pair => 35,
                };
                ui.hit(px, hit_y, 24, hit_h, .{ .canyon = .{ .keys = .{ .id = m.id, .clip = c.?.id, .step = step, .lane = row.?.lane, .pitch = row.?.pitch } } });
            }
        }
    }
    if (layout != .square and key_h == 0) {
        if (span > 0 or (row != null and row.?.rack != null and (pair or v.layer != .hits))) {
            const spacing: i32 = if (span > 0) 34 else 30;
            layers(ui, x, swatches, spacing);
            for (std.enums.values(Palette), 0..) |p, i| {
                const px = x + spacing * 9 + 1 + @as(i32, @intCast(i)) * 12;
                for (0..4) |j| g.rect(px + 1, swatches + 2 + @as(i32, @intCast(j)) * 4, 9, 4, p.color(j * 4));
                if (p == v.key_color) g.frame(px, swatches, 11, 20, style.bright);
                ui.hit(px, swatches, 12, 21, .{ .canyon = .{ .key_color = p } });
            }
        } else swatchRow(ui, x, swatches);
    }
}

pub fn swatchRow(ui: *Ui, x: i32, swatches: i32) void {
    const g = &ui.screen;
    const v = &ui.canyon;
    for (std.enums.values(Palette), 0..) |p, i| {
        const px = x + 6 + @as(i32, @intCast(i)) * 34;
        const selected = p == v.key_color;
        g.rect(px, swatches, 30, 18, if (selected) 0xf6f8ff else 0x303442);
        g.rect(px + 1, swatches + 1, 28, 16, 0x12151e);
        for (0..4) |j| g.rect(px + 3 + @as(i32, @intCast(j)) * 6, swatches + 4, 6, 10, p.color(j * 4));
        ui.hit(px - 1, swatches - 1, 33, 22, .{ .canyon = .{ .key_color = p } });
    }
}

const Test = @import("tests.zig").Test;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

fn action(m: *const Module, clip: u32, pitch: u7, lane: u2, step: u16) Ui.Action {
    return .{ .canyon = .{ .keys = .{ .id = m.id, .clip = clip, .pitch = pitch, .lane = lane, .step = step } } };
}
test "Drum keys edit one kit pitch, drag both ways, page and select lighting independently" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    s.slot().?.clip.sequencer = false;
    s.setLength(19);
    const c = &s.slot().?.clip;
    const m = Ui.notes.kitOf(s).?;
    ui.screen.resize(1280, 800);
    try t.click(.{ .tab = .canyon });
    _ = try t.spot(.{ .canyon = .{ .kit_rack = m.id } });
    try t.click(.{ .canyon = .sound });
    _ = try t.spot(.{ .canyon = .{ .kit_rack = m.id } });
    try t.click(.{ .canyon = .{ .locate = .{ .id = m.id, .index = 127 } } });
    const first = action(m, c.id, 35, Track.drum_lane, 8);
    const last = action(m, c.id, 35, Track.drum_lane, 14);
    try t.pull(first, last);
    try equal(7, c.count);
    for (c.notes(), 8..) |n, k| {
        try equal(k * ticks, n.start);
        try equal(35, n.pitch);
        try equal(Track.drum_lane, n.lane);
    }
    try t.click(.{ .canyon = .{ .key_color = .rainbow } });
    try equal(Palette.rainbow, ui.canyon.key_color);
    try equal(7, c.count);
    try t.pull(last, first);
    try equal(0, c.count);
    try t.click(.{ .canyon = .{ .keys_page = .{ .clip = c.id, .number = 1 } } });
    try expect(!ui.canyon.follow);
    try t.gone(action(m, c.id, 35, Track.drum_lane, 19));
    try t.click(action(m, c.id, 35, Track.drum_lane, 18));
    try equal(1, c.count);
    try equal(18 * ticks, c.notes()[0].start);
    try t.click(.{ .canyon = .{ .open = m.id } });
    try t.click(.{ .canyon = .{ .cell = .{ .pad = 127, .step = 18 } } });
    try equal(0, c.count);
}

test "Drum keys respect exact standalone cable, child address, same-time notes and stale actions" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    const c = &s.slot().?.clip;
    c.sequencer = false;
    const m = try s.addModule(.drumskin, 2);
    try s.patch.connect(s.strip().module, Track.first_lane + 1, m, 0);
    try equal(36, rowOf(s, m).?.pitch);
    m.set(m.params.len - 1, 51);
    const r = rowOf(s, m).?;
    try equal(51, r.pitch);
    try equal(1, r.lane);
    try expect(c.add(.{ .start = 0, .length = ticks, .pitch = 51, .lane = 2, .velocity = 69 }));
    const hit = action(m, c.id, 51, 1, 0).canyon.keys;
    down(ui, s, hit);
    try equal(2, c.count);
    down(ui, s, hit);
    try equal(1, c.count);
    try equal(2, c.notes()[0].lane);
    m.set(m.params.len - 1, 52);
    down(ui, s, hit);
    try equal(1, c.count);
    const rack = Ui.notes.kitOf(s).?;
    try s.setPad(rack.id, 70, .wolf16);
    const voice = s.patch.onPad(rack.id, 70).?;
    const pad_hit = action(voice, c.id, Drum.keyOf(70), Track.drum_lane, 3).canyon.keys;
    down(ui, s, pad_hit);
    try equal(2, c.count);
    try equal(Drum.keyOf(70), c.notes()[1].pitch);
    try equal(70, rack.chosen);
    ui.count = 0;
    Ui.panel.draw(ui, s, voice, 0, 0, 2);
    var count: usize = 0;
    for (ui.hits[0..ui.count]) |h| {
        if (h.action == .canyon and h.action.canyon == .keys) count += 1;
        if (h.action == .knob) try expect(h.action.knob.index < Drum.onPad(.wolf16, voice.params.len));
    }
    try equal(16, count);
    s.capture = true;
    down(ui, s, pad_hit);
    s.capture = false;
    try equal(2, c.count);
    var stale = pad_hit;
    stale.clip +%= 1;
    down(ui, s, stale);
    try equal(2, c.count);
}

test "Drum keys light four groups, a rainbow or one solid color" {
    for (std.enums.values(Palette)) |p| {
        for (0..steps) |i| {
            const rgb = p.color(i);
            try expect(rgb != 0 and rgb <= 0xffffff);
            if (p == .classic or p == .neon) try equal(p.color(i / 4 * 4), rgb) else if (p != .rainbow) try equal(p.color(0), rgb);
        }
    }
    try expect(Palette.rainbow.color(0) != Palette.rainbow.color(1));
    try expect(Palette.classic.color(0) != Palette.classic.color(4));
}

test "Drum keys preserve generated hits until converted to editable notes" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const c = &s.slot().?.clip;
    const m = s.patch.find(Ui.notes.kitOf(s).?.id).?;
    const pass = Ui.clip.passOf(s, c);
    for (t.ui.work.sequence(c, pass)) |event| {
        if (event.lane != Track.drum_lane) continue;
        const at = event.tick - pass * c.length();
        if (at < 0 or at >= c.length()) continue;
        m.chosen = @intCast(Drum.padFor(m, event.pitch));
        const target = action(m, c.id, Drum.keyOf(m.chosen), Track.drum_lane, @intCast(@divTrunc(at, ticks))).canyon.keys;
        const before = c.count;
        down(t.ui, s, target);
        try equal(before, c.count);
        c.sequencer = false;
        down(t.ui, s, target);
        try equal(before + 1, c.count);
        return;
    }
    return error.NoGeneratedDrums;
}

test "Drum keys pair edits both rows, pages by 16 and preserves the selected half and clip" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    s.slot().?.clip.sequencer = false;
    s.setLength(35);
    const c = &s.slot().?.clip;
    const m = Ui.notes.kitOf(s).?;
    ui.screen.resize(1280, 800);
    try t.click(.{ .tab = .canyon });
    try t.click(.{ .canyon = .sound });
    try t.click(.{ .canyon = .{ .strip_steps = true } });
    const first = action(m, c.id, Drum.first_key, Track.drum_lane, 0);
    const lower = action(m, c.id, Drum.first_key, Track.drum_lane, 16);
    const last = action(m, c.id, Drum.first_key, Track.drum_lane, 31);
    const a = try t.spot(first);
    const b = try t.spot(lower);
    try equal(a[0], b[0]);
    try expect(b[1] > a[1]);
    try t.click(first);
    try t.pull(lower, last);
    try equal(17, c.count);
    try equal(31 * ticks, c.notes()[16].start);
    try t.click(.{ .canyon = .{ .key_style = .chrono } });
    try equal(Look.chrono, ui.canyon.key_style);
    try equal(17, c.count);
    try equal(b, try t.spot(lower));
    try t.click(last);
    try equal(16, c.count);
    try t.click(last);
    try t.click(.{ .canyon = .{ .strip_steps = false } });
    _ = try t.spot(lower);
    try t.gone(first);
    try t.click(.{ .canyon = .{ .strip_steps = true } });
    try t.click(.{ .canyon = .{ .keys_page = .{ .clip = c.id, .number = 2 } } });
    try t.gone(last);
    try t.gone(action(m, c.id, Drum.first_key, Track.drum_lane, 35));
    try t.click(action(m, c.id, Drum.first_key, Track.drum_lane, 34));
    try equal(18, c.count);
    try equal(34 * ticks, c.notes()[17].start);
    try t.click(.{ .canyon = .{ .open = m.id } });
    try equal(Look.chrono, ui.canyon.key_style);
    try t.click(.{ .canyon = .{ .key_style = .retro } });
    try equal(Look.retro, ui.canyon.key_style);
    try t.click(.{ .canyon = .{ .cell = .{ .pad = 0, .step = 34 } } });
    try equal(17, c.count);
}

test "Drum keys square shares the page and edits a child in place without stray off-panel glow" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    s.slot().?.clip.sequencer = false;
    s.setLength(30);
    const c = &s.slot().?.clip;
    const kit = Ui.notes.kitOf(s).?;
    const v = s.patch.onPad(kit.id, 1).?;
    ui.screen.resize(1200, 760);
    ui.whole();
    ui.count = 0;
    ui.canyon.page = 1;
    const g = &ui.screen;
    @memset(g.pixels, 0);
    drawSquare(ui, s, v, 610, 410);
    try equal(14, ui.count);
    const a = ui.over(622, 420).?.action.canyon.keys;
    const b = ui.over(646, 483).?.action.canyon.keys;
    try equal(16, a.step);
    try equal(29, b.step);
    try expect(ui.over(670, 483) == null);
    down(ui, s, a);
    drag(ui, s, &ui.drag.canyon, 646, 483);
    try equal(1, kit.chosen);
    try equal(14, c.count);
    try equal(29 * ticks, c.notes()[13].start);
    ui.canyon.key_style = .chrono;
    ui.count = 0;
    drawSquare(ui, s, v, 610, 410);
    try equal(14, ui.count);
    try equal(b, ui.over(646, 483).?.action.canyon.keys);
    ui.canyon.key_style = .retro;
    draw(ui, s, v, 610, 410);
    for (g.pixels[0 .. 400 * Screen.scale * g.columns]) |pixel| if (pixel != 0) return error.LightOutsidePanel;
}

test "Drum Station compact editor keeps one selected pad through modules, steps and pad grid" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(1000, 680);
    try t.click(.{ .tab = .canyon });
    const kit = Ui.notes.kitOf(s).?;
    const clip = s.slot().?.clip.id;
    const view = ui.view;
    try t.click(.{ .canyon = .modules });
    try expect(ui.canyon.modules and !ui.canyon.pads);
    try equal(view, ui.view);
    try equal(.canyon, ui.tab);
    try t.click(.{ .canyon = .{ .bank = .{ .id = kit.id, .index = 7 } } });
    try equal(112, kit.chosen);
    try t.click(.{ .canyon = .pads });
    try expect(ui.canyon.pads and !ui.canyon.modules);
    try t.click(.{ .canyon = .steps });
    try expect(!ui.canyon.pads and !ui.canyon.modules);
    try equal(112, kit.chosen);
    try equal(clip, s.slot().?.clip.id);
    _ = try t.spot(.{ .canyon = .{ .cell = .{ .pad = 112, .step = 0 } } });
}
