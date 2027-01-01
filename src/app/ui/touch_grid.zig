//! Live clip matrix. Keep the scene edge, track names and stop keys pinned.
//! Only the gesture which ended on the same key is allowed to launch.
const std = @import("std");
const Ui = @import("../ui.zig");
const Screen = @import("../screen.zig");
const Session = @import("../session.zig");
const Groups = Session.Groups;
const Label = @import("../../rack/label.zig");
const Recorder = @import("../recorder.zig");
const style = @import("style.zig");
const T = @import("touch.zig");
const Area = style.Area;
const rect = T.rect;
const print = style.print;
const Key = T.Key;
const max = Session.scenes;

pub const State = struct {
    x: i32 = 0,
    y: i32 = 0,
    select: bool = false,
};
const Layout = struct {
    field: Area,
    rail: i32,
    pitch: i32,
    step: i32,
    cols: i32,
    rows: i32,
    tracks: [Session.max_strips]usize = undefined,
    count: i32 = 0,

    fn columns(width: i32, height: i32, count: i32, size: u8) i32 {
        const sizes = [_]i32{ 46, 54, 67, 89, 112 };
        var cols = @divTrunc(width, 44) + 1;
        for (sizes[0 .. size + 1], 0..) |preferred, n| {
            const target = @max(preferred, @divTrunc(height, max));
            const aim = @divTrunc(width + @divTrunc(target, 3), target);
            // Stretch the bank by up to a quarter to fit a few tracks.
            // Leave at least three columns on the largest setting and
            // reserve a column per step so that every zoom tap has an effect.
            const bank = if (n == sizes.len - 1) @max(count, @divTrunc(width * 4 + 2 * target, target * 5)) else aim;
            const left: i32 = @intCast(sizes.len - n - 1);
            cols = std.math.clamp(@min(aim, bank), 3 + left, cols - 1);
        }
        return cols;
    }
    fn make(a: Area, size: u8, s: *const Session) Layout {
        const rail: i32 = if (a.w < 850) 76 else 104;
        const width = a.w - rail - 28;
        const height = a.h - 174;
        var all: [Session.max_strips]usize = undefined;
        var count: i32 = 0;
        for (s.strips.items, 0..) |*strip, i| {
            if (strip.sort() == .back or Groups.hidden(s, i)) continue;
            all[@intCast(count)] = i;
            count += 1;
        }
        const cols = columns(width, height, count, size);
        const pitch = @divTrunc(width, cols);
        const rows = std.math.clamp(@divTrunc(height * 5 + pitch * 2, pitch * 4), 1, @min(max, @divTrunc(height, 44)));
        const step = @min(pitch, @divTrunc(height, rows));
        return .{
            .field = rect(10 + @divTrunc(width - cols * pitch, 2), a.y + 54, cols * pitch, rows * step),
            .rail = rail,
            .pitch = pitch,
            .step = step,
            .cols = cols,
            .rows = rows,
            .tracks = all,
            .count = count,
        };
    }
    fn bound(l: *const Layout, state: *State, x: i32, y: i32) void {
        state.x = std.math.clamp(x, 0, @max(0, l.count - l.cols) * l.pitch);
        state.y = std.math.clamp(y, 0, (max - l.rows) * l.step);
    }
    fn first(l: *const Layout, state: State) i32 {
        return @divTrunc(state.x + @divTrunc(l.pitch, 2), l.pitch);
    }
    fn top(l: *const Layout, state: State) i32 {
        return @divTrunc(state.y + @divTrunc(l.step, 2), l.step);
    }
};
test "Touch Grid sizes change the actual pad width even on small and portrait screens" {
    for ([_]i32{ 640, 768, 1024, 1240, 1920, 2560 }) |w| {
        const width = w - @as(i32, if (w < 850) 76 else 104) - 28;
        for ([_]i32{ 400, 650, 790, 1180, 1920 }) |h| {
            for ([_]i32{ 1, 8, Session.max_strips }) |count| {
                var last: i32 = 0;
                for (0..5) |size| {
                    const pitch = @divTrunc(width, Layout.columns(width, h - 242, count, @intCast(size)));
                    try std.testing.expect(pitch > last and pitch >= 44);
                    last = pitch;
                }
            }
        }
    }
}
pub fn pan(ui: *Ui, s: *const Session, x: i32, y: i32) void {
    const l = Layout.make(ui.touch.area, ui.touch.size, s);
    l.bound(&ui.touch.grid, x, y);
}
pub fn resize(ui: *Ui, s: *const Session, old: u8) void {
    const before = Layout.make(ui.touch.area, old, s);
    const l = Layout.make(ui.touch.area, ui.touch.size, s);
    const state = &ui.touch.grid;
    l.bound(state, before.first(state.*) * l.pitch, before.top(state.*) * l.step);
}
pub fn settle(ui: *Ui, s: *const Session) void {
    const l = Layout.make(ui.touch.area, ui.touch.size, s);
    const state = &ui.touch.grid;
    l.bound(state, l.first(state.*) * l.pitch, l.top(state.*) * l.step);
}
fn padKey(s: *const Session, spot: Session.Spot) Key {
    const strip = &s.strips.items[spot.strip];
    return .{ .pad = .{ .spot = spot, .track_id = strip.channel.id, .clip_id = if (s.at(spot)) |c| c.id() else 0, .armed = strip.armed } };
}
fn identify(s: *const Session, id: u32) ?usize {
    for (s.strips.items, 0..) |*strip, i| if (strip.channel.id == id and strip.sort() != .back and !Groups.hidden(s, i)) return i;
    return null;
}
// Keep an accidental tap on an unused row from stopping the entire set.
// A tempo-only scene is intentional, and still runs at the next bar.
fn launchable(s: *const Session, scene: usize) bool {
    if (s.scene_settings[scene].tempo != null) return true;
    for (s.strips.items) |*strip| if (strip.clips[scene] != null) return true;
    return false;
}
fn choose(owner: *Ui, s: *Session, spot: Session.Spot) void {
    if (owner.drag != .none or owner.typing != .none) return;
    if (s.time.front) {
        owner.visit(s, .grid);
        if (s.time.front) return;
    }
    owner.master = false;
    s.show(spot);
    if (owner.view == .grid and !owner.expandedClip()) Ui.grid.reveal(owner, s);
}
pub fn perform(ui: *Ui, s: *Session, owner: *Ui, key: Key) void {
    const state = &ui.touch.grid;
    const l = Layout.make(ui.touch.area, ui.touch.size, s);
    switch (key) {
        .pad => |p| {
            if (p.spot.strip >= s.strips.items.len or p.spot.scene >= max or Groups.hidden(s, p.spot.strip) or !std.meta.eql(padKey(s, p.spot), key)) return;
            if (state.select) {
                choose(owner, s, p.spot);
            } else {
                owner.say(s.press(p.spot));
            }
        },
        .track => |id| if (identify(s, id)) |i| {
            if (owner.drag == .none and owner.typing == .none) owner.select(s, i);
        },
        .scene => |i| if (i < max) {
            if (state.select) {
                choose(owner, s, .{ .strip = s.open.strip, .scene = i });
            } else if (launchable(s, i)) s.launchScene(i);
        },
        .stop => |id| if (identify(s, id)) |i| Groups.stop(s, i),
        .stop_all => s.stopAll(),
        .select => state.select = !state.select,
        .left, .right => l.bound(state, state.x + if (key == .left) -l.field.w else l.field.w, state.y),
        .up, .down, .page_up, .page_down => {
            const rows: i32 = if (key == .up or key == .down) 1 else l.rows;
            const by = if (key == .up or key == .page_up) -rows else rows;
            l.bound(state, state.x, (l.top(state.*) + by) * l.step);
        },
        .locate => {
            const selected = Groups.shown(s, s.open.strip);
            for (l.tracks[0..@intCast(l.count)], 0..) |i, k| if (i == selected) {
                l.bound(state, (@as(i32, @intCast(k)) - @divTrunc(l.cols, 2)) * l.pitch, (@as(i32, @intCast(s.open.scene)) - @divTrunc(l.rows, 2)) * l.step);
                break;
            };
        },
        else => {},
    }
}
fn fl(n: i32) f32 {
    return @floatFromInt(n * Screen.scale);
}
fn inset(a: Area, d: i32) Area {
    return rect(a.x + d, a.y + d, a.w - 2 * d, a.h - 2 * d);
}
fn dot(g: *Screen, x: i32, y: i32, color: u32) void {
    g.glow(fl(x), fl(y), 19, color, 0.35);
    g.disc(fl(x), fl(y), 6, color, 1);
}
fn triangle(g: *Screen, x: i32, y: i32, color: u32) void {
    for (0..16) |n| {
        const i: i32 = @intCast(n);
        const h = 12 - @divTrunc(i * 12, 16);
        g.fine(2 * x - 6 + i, 2 * y - h, 1, h * 2, color);
    }
}
fn heading(ui: *Ui, s: *const Session, owner: *const Ui, i: usize, a: Area) void {
    const g = &ui.screen;
    const key = Key{ .track = s.strips.items[i].channel.id };
    const color = Ui.grid.colorAt(s, i);
    const chosen = !owner.master and s.open.strip == i;
    const hot = chosen or T.held(ui, key);
    T.round(g, inset(a, 4), 6, Screen.mix(T.surface, color, if (hot) 18 else 4, 100));
    var buf: [Label.room + 8]u8 = undefined;
    const title = s.title(i, &buf);
    const cx = a.x + @divTrunc(a.w, 2);
    var small: [64]u8 = undefined;
    const face: Screen.Face = if (a.w < 90) .small else .value;
    g.center(face, cx, a.y + 22, if (hot) T.text else color, style.brief(&small, title, style.body(a.w - @divTrunc(a.w, 7) - 12)), 0);
    g.rect(a.x + 10, a.y + a.h - 6, a.w - 20, 2, if (hot) color else Screen.mix(T.surface, color, 1, 3));
    const raw: f32 = @bitCast(s.strips.items[i].channel.level.load(.monotonic));
    if (std.math.isFinite(raw) and raw > 0) {
        const amount = std.math.clamp(@sqrt(raw), 0, 1);
        const w: i32 = @intFromFloat(amount * @as(f32, @floatFromInt(a.w - 20)));
        g.rect(a.x + 10, a.y + a.h - 7, w, 3, if (raw >= 1) T.red else color);
    }
    T.hit(ui, a, key);
}
// Molded key with a recessed surround, a scalloped rim and a fine diffuser.
// Touch targets continue to occupy the entire cell between neighbouring caps.
pub fn cap(g: *Screen, a: Area, hue: u32, filled: bool, on: bool, held: bool, focus: bool) Area {
    const well = inset(a, 1);
    const rim = if (focus) T.text else if (on) Screen.mix(hue, T.text, 1, 2) else if (filled) hue else 0x3b414b;
    const body = if (on) Screen.mix(hue, 0xffffff, 1, 6) else if (filled) Screen.mix(0x14191f, hue, 27, 100) else 0x1e2229;
    const r: i32 = if (a.h >= 68) 9 else 6;
    T.round(g, well, r + 2, if (on) Screen.mix(T.bg, hue, 2, 5) else 0x06080b);
    var face = inset(a, 3);
    face.h -= 2;
    if (held) face.y += 2;
    var base = face;
    base.h += if (held) @as(i32, 0) else 2;
    T.round(g, base, r, if (on) Screen.mix(T.bg, hue, 5, 8) else if (filled) Screen.mix(T.bg, hue, 2, 8) else 0x101319);
    T.box(g, face, r, body, rim);
    const middle = face.x + @divTrunc(face.w, 2);
    const top = face.y + 1;
    const bottom = face.y + face.h - 2;
    g.tint(face.x + r, top, face.w - 2 * r, 1, T.text, if (on) 120 else if (filled) 55 else 25);
    g.tint(face.x + 2, top + 2, face.w - 4, 2, T.text, if (filled) 15 else 6);
    g.tint(face.x + r, bottom - 1, face.w - 2 * r, 2, 0x030509, if (on) 22 else 45);
    g.stipple(face.x + 2, face.y + 2, face.w - 4, face.h - 4, if (on) 0x191e28 else 0xbac4d4);
    if (filled or on) {
        const radius = fl(@divTrunc(@min(face.w, face.h), 2));
        g.glow(fl(middle), fl(face.y + @divTrunc(face.h, 2)), radius, if (on) T.text else hue, if (on) 0.36 else 0.18);
    }
    return face;
}
fn drawPad(ui: *Ui, s: *const Session, owner: *const Ui, a: Area, spot: Session.Spot) void {
    const g = &ui.screen;
    const strip = &s.strips.items[spot.strip];
    const key = padKey(s, spot);
    const state = Ui.grid.look(s, spot);
    const down = T.held(ui, key);
    const c = s.at(spot);
    const selected = !s.time.front and !owner.master and std.meta.eql(spot, s.open);
    const rec = if (c) |entry| entry.recording() or Recorder.runOf(s, entry.id()) != null or (selected and state == .plays and s.recording()) else false;
    const armed = state == .empty and strip.armed and !ui.touch.grid.select;
    const color = if (rec or armed) T.red else if (state == .waits) T.amber else Ui.grid.colorAt(s, spot.strip);
    const plays = state == .plays or rec;
    const pulse = state == .waits and @mod(owner.beats, 1) < 0.5;
    const bright = plays or down or pulse;
    const face = cap(g, a, color, state != .empty or armed, bright, down, selected and ui.touch.grid.select);
    const cx = face.x + @divTrunc(face.w, 2);
    const cy = face.y + @divTrunc(face.h, 2);
    T.hit(ui, a, key);
    if (state == .empty) {
        if (armed) dot(g, cx, cy, T.red) else T.round(g, rect(cx - 2, cy - 2, 4, 4), 1, if (down) T.bg else 0x404653);
        return;
    }
    const fg: u32 = if (bright) 0x080d15 else T.text;
    const ink: u32 = if (bright) fg else color;
    const roomy = face.h >= 59;
    const y = face.y + (if (roomy) @as(i32, 15) else 9);
    const left = face.x + @as(i32, if (roomy) 14 else 10);
    if (rec) {
        g.disc(fl(left), fl(y), 7, fg, 1);
    } else if (state == .waits) {
        g.rect(left - 3, y - 4, 2, 8, ink);
        g.rect(left + 1, y - 4, 2, 8, ink);
    } else if (roomy) {
        triangle(g, left, y, ink);
    } else {
        // A small status lamp leaves room for the clip name on a 44pt pad.
        g.disc(fl(cx), fl(y), 4, ink, 1);
        if (!bright) g.glow(fl(cx), fl(y), 14, ink, 0.42);
    }
    var desc: [32]u8 = undefined;
    if (roomy and face.w >= 76) {
        const info = if (rec) "REC" else if (state == .waits) "QUEUED" else if (c) |entry| blk: {
            const meter = if (entry.body == .notes) entry.body.notes.clip.meter else s.time.meters.at(Session.Timeline.place(s)).meter;
            const bar = Session.Timeline.Meter.choices[meter].bar();
            if (@mod(entry.length(), bar) == 0) {
                const bars = @divTrunc(entry.length(), bar);
                break :blk if (bars == 1) "1 BAR" else print(&desc, "{d} BARS", .{bars});
            }
            break :blk print(&desc, "{d} STEPS", .{entry.steps()});
        } else "GROUP";
        const info_w = Screen.measure(.small, info, 0);
        if (info_w <= face.w - 32) g.text(.small, face.x + face.w - 10 - info_w, y - 6, ink, info);
    }
    var buf: [32]u8 = undefined;
    const title = if (c) |entry| Session.clipName(entry, &buf) else "Group";
    const font: Screen.Face = if (face.w >= 99 and roomy) .value else if (face.w >= 72) .body else .small;
    var trimmed: [64]u8 = undefined;
    const room: usize = @intCast(@divTrunc(2 * (face.w - 6), @as(i32, @intCast(@import("../font.zig").cell(font).w))));
    g.center(font, cx, cy + (if (roomy) @as(i32, 8) else 2), fg, style.brief(&trimmed, title, room), 0);
    if (plays and c != null) {
        const length: f64 = @floatFromInt(@max(1, c.?.length()));
        const pos = @mod(s.progress(spot) orelse 0, length) / length;
        const w = face.w - 16;
        g.tint(face.x + 8, face.y + face.h - 7, w, 2, fg, 50);
        g.rect(face.x + 8, face.y + face.h - 7, @intFromFloat(pos * @as(f64, @floatFromInt(w))), 2, fg);
    }
}
fn sceneNav(ui: *Ui, a: Area, key: Key, enabled: bool) void {
    const g = &ui.screen;
    const page = key == .page_up or key == .page_down;
    const dy: i32 = if (key == .up or key == .page_up) -1 else 1;
    const ink: u32 = if (enabled) T.text else 0x566172;
    T.button(ui, a, key, "", T.accent, false, enabled);
    const stacked = a.w < 66;
    const mid = a.x + @divTrunc(a.w, 2);
    const x = if (stacked) mid else a.x + 17;
    const y = a.y + @as(i32, if (stacked) 14 else 22);
    const tint = if (enabled and page) T.accent else ink;
    for (0..@as(usize, if (page) 2 else 1)) |k| {
        const cy = y + @as(i32, if (!page) 0 else if (k == 0) -3 else 3);
        for ([_]i32{ -6, 6 }) |dx| g.line(fl(x + dx), fl(cy - dy * 3), fl(x), fl(cy + dy * 3), 3, tint);
    }
    g.center(.small, if (stacked) mid else mid + 10, if (stacked) a.y + 32 else y, ink, if (page) "PAGE" else "ROW", 1);
}
fn controls(ui: *Ui, s: *const Session, l: *const Layout) void {
    const g = &ui.screen;
    const st = ui.touch.grid;
    const y = g.h - 54;
    const w: i32 = if (g.w < 820) 88 else 126;
    var buf: [64]u8 = undefined;
    const first = l.first(st);
    const row = l.top(st);
    g.rect(12, y - 11, g.w - 24, 1, T.line);
    T.button(ui, rect(12, y, 46, 44), .left, "←", T.accent, false, st.x > 0);
    T.button(ui, rect(60 + w, y, 46, 44), .right, "→", T.accent, false, st.x + l.field.w < l.pitch * l.count);
    g.center(.small, 59 + @divTrunc(w, 2), y + 13, T.muted, "TRACKS", 1);
    g.center(.value, 59 + @divTrunc(w, 2), y + 31, T.text, print(&buf, "{d}-{d} / {d}", .{ @min(first + 1, l.count), @min(l.count, first + l.cols), l.count }), 0);
    const center = @divTrunc(g.w, 2);
    const big = g.w >= 940;
    const control_w: i32 = if (big) 136 else 102;
    T.button(ui, rect(center - control_w - 3, y, control_w, 44), .select, if (st.select) "SELECT ON" else "SELECT", T.accent, st.select, true);
    T.button(ui, rect(center + 3, y, control_w, 44), .locate, if (big) print(&buf, "LOCATE · {d}", .{s.open.scene + 1}) else "LOCATE", T.accent, false, true);
    // On compact displays the scene range moves above the launch column.
    const available = g.w - 12 - (center + control_w + 15);
    const range: i32 = if (g.w >= 880) 96 else 0;
    const key_w = @min(86, @divTrunc(available - range - 12, 4));
    const start = g.w - 12 - (4 * key_w + range + 12);
    for ([_]Key{ .page_up, .up, .down, .page_down }, 0..) |key, i| {
        const x = start + @as(i32, @intCast(i)) * (key_w + 4) + if (i < 2) 0 else range;
        sceneNav(ui, rect(x, y, key_w, 44), key, if (i < 2) st.y > 0 else st.y + l.field.h < max * l.step);
    }
    if (range != 0) {
        const cx = start + 2 * key_w + 6 + @divTrunc(range, 2);
        g.center(.small, cx, y + 13, T.muted, "SCENES", 1);
        g.center(.value, cx, y + 31, T.text, print(&buf, "{d}–{d} / {d}", .{ row + 1, row + l.rows, max }), 0);
    }
}
pub fn draw(ui: *Ui, s: *const Session, owner: *const Ui) void {
    const g = &ui.screen;
    const st = &ui.touch.grid;
    const l = Layout.make(ui.touch.area, ui.touch.size, s);
    l.bound(st, st.x, st.y);
    const field = l.field;
    const top = field.y - 49;
    const foot = field.y + field.h + 4;
    const rail = rect(g.w - l.rail - 10, field.y, l.rail, field.h);
    const bottom = field.y + field.h;
    const first = @divTrunc(st.x, l.pitch);
    const row = @divTrunc(st.y, l.step);
    const across = field.x - @mod(st.x, l.pitch);
    const below = field.y - @mod(st.y, l.step);
    T.hit(ui, ui.touch.area, .canvas);
    // Each channel has a fixed header and stop. Filled pads and the edge
    // keys use the very same offsets so scenes and tracks stay aligned.
    ui.within(rect(field.x, top, field.w, foot + 47 - top));
    for (0..@intCast(l.cols + 1)) |column| {
        const k: i32 = @intCast(column);
        const x = across + k * l.pitch;
        if (x >= field.x + field.w) break;
        const index = k + first;
        if (index >= l.count) continue;
        const i = l.tracks[@intCast(index)];
        heading(ui, s, owner, i, rect(x, top, l.pitch, 46));
        const strip = &s.strips.items[i];
        const active = for (s.strips.items[i..Groups.end(s, i)]) |*member| {
            if (member.launched != null) break true;
        } else false;
        const stop = Key{ .stop = strip.channel.id };
        const a = rect(x + 4, foot, l.pitch - 8, 44);
        T.box(g, a, 6, if (T.held(ui, stop)) T.line else T.surface, if (active) Ui.grid.colorAt(s, i) else T.line);
        T.label(g, a, .value, if (active) Ui.grid.colorAt(s, i) else T.muted, "■");
        T.hit(ui, a, stop);
    }
    ui.whole();
    ui.within(field);
    for (0..@intCast(l.cols + 1)) |column| {
        const k: i32 = @intCast(column);
        const x = across + k * l.pitch;
        if (x >= field.x + field.w) break;
        for (0..@intCast(l.rows + 1)) |r| {
            const y = below + @as(i32, @intCast(r)) * l.step;
            if (y >= bottom or row + @as(i32, @intCast(r)) >= max) break;
            const a = rect(x, y, l.pitch, l.step);
            if (k + first >= l.count) {
                T.box(g, inset(a, 3), 6, 0x10141a, 0x171d25);
                continue;
            }
            drawPad(ui, s, owner, a, .{ .strip = l.tracks[@intCast(k + first)], .scene = @as(usize, @intCast(row)) + r });
        }
    }
    ui.whole();
    const scene_x = rail.x + @divTrunc(rail.w, 2);
    if (g.w < 880) {
        var range: [24]u8 = undefined;
        const current = l.top(st.*);
        g.center(.small, scene_x, top + 15, T.muted, "SCENES", 1);
        g.center(.body, scene_x, top + 31, T.text, print(&range, "{d}–{d} / {d}", .{ current + 1, current + l.rows, max }), 0);
    } else g.center(.body, scene_x, top + 23, T.muted, "SCENES", 1);
    ui.within(rail);
    for (0..@intCast(l.rows + 1)) |k| {
        const y = below + @as(i32, @intCast(k)) * l.step;
        const n = @as(usize, @intCast(row)) + k;
        if (y >= bottom or n >= max) break;
        const key = Key{ .scene = n };
        const a = rect(rail.x + 2, y + 5, rail.w - 4, l.step - 10);
        var buf: [32]u8 = undefined;
        if (!st.select and !launchable(s, n)) {
            T.round(g, a, 7, 0x131820);
            T.label(g, a, .value, 0x566172, print(&buf, "{d:0>2}", .{n + 1}));
            continue;
        }
        const live = for (s.strips.items) |*strip| {
            if (strip.launched == n) break true;
        } else false;
        const color = if (live or T.held(ui, key)) T.accent else T.muted;
        T.box(g, a, 7, if (live) 0x15352f else T.surface, if (live) T.accent else T.line);
        const tempo = s.scene_settings[n].tempo;
        const cy = y + @divTrunc(l.step, 2) - @as(i32, if (tempo != null) 8 else 0);
        if (live) dot(g, scene_x - 16, cy, color) else triangle(g, scene_x - 16, cy, color);
        g.center(.value, scene_x + 8, cy, color, print(&buf, "{d:0>2}", .{n + 1}), 1);
        if (tempo) |b| g.center(.small, scene_x, cy + 18, color, print(&buf, "{d:.0} BPM", .{b}), 0);
        T.hit(ui, a, key);
    }
    ui.whole();
    T.button(ui, rect(rail.x + 2, foot, rail.w - 4, 44), .stop_all, "■ ALL", T.red, true, true);
    controls(ui, s, &l);
}
