//! Slice X4 front panel. The grid and inspector share the same step addresses.
//! TRIG toggles steps. LOCK selects without erasing a trigger or its values.
const std = @import("std");
const Module = @import("../../rack/module.zig");
const Sx = Module.SliceX4;
const P = Sx.P;
const ix = P.ix;
const Session = @import("../session.zig");
const Import = @import("../slicex4_import.zig");
const Ui = @import("../ui.zig");
const Screen = @import("../screen.zig");
const Metal = @import("wave16_metal.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const print = style.print;
const Area = style.Area;
pub const width = 865;
const ink = 0x06080b;
const muted = 0x989faa;
const text = 0xe9eff6;
const ice = 0x50e8ff;
const lime = 0xbcff46;
const amber = 0xffac42;
const pink = 0xff538a;
const colors = [_]u32{ lime, ice, pink, amber };
fn int(i: anytype) i32 {
    return @intCast(i);
}
fn f(i: anytype) f32 {
    return @floatFromInt(i);
}
fn div(a: i32, b: i32) i32 {
    return @divTrunc(a, b);
}
fn blend(a: u32, b: u32, t: u32) u32 {
    return Screen.mix(a, b, t, 255);
}

// The border is one pixel wide. Use the exact same rounding for markers,
// waveform colour and touch so the marker itself selects the new slice.
fn marker(cut: usize, end: usize, width_px: i32) i32 {
    return 1 + int(@min(cut, end) * @as(usize, @intCast(width_px - 2)) / end);
}

const Op = enum { open, close, file, clip, transport, select, step, assign, mute, clear, fill, rotate, mode, page, rack_page, lock, unlock, wave, restore, shuffle, perform, latch };
pub const Action = struct { id: u32, what: Op, value: usize = 0 };
pub const Grip = struct { id: u32, index: usize, control: P.Id, value: f32, x: i32, y: i32, momentary: bool = false };
/// The mouse has come up: a held pad lets go.
pub fn release(ui: *Ui, s: *Session, k: Grip) void {
    if (!k.momentary) return;
    const m = s.patch.find(k.id) orelse return;
    if (m.kind != .slice_x4) return;
    m.set(k.index, 0);
    ui.mark(s);
    ui.draw(s);
}
pub fn close(ui: *Ui, s: *Session) void {
    ui.letGo(s);
    ui.slice_x4 = null;
    ui.count = 0;
    ui.draw(s);
}
fn attached(ui: *Ui, s: *Session, id: u32, new: u32) void {
    if (ui.slice_x4 == id) ui.slice_x4 = new;
    ui.focus = .{ .device = new };
    ui.status = "Clip loaded. Tap a slice to audition it.";
    ui.mark(s);
    ui.draw(s);
}
pub fn load(ui: *Ui, s: *Session, id: u32, path: []const u8) !void {
    if (ui.view_locked or ui.map.on) return error.Locked;
    attached(ui, s, id, try Import.file(s, id, path));
}
pub fn failed(ui: *Ui, e: anyerror) void {
    ui.status = switch (e) {
        error.TooMuch => "Choose a clip up to 32 seconds long.",
        error.NoSoundToSlice, error.NothingHeard => "Select a recorded audio clip in Session or choose LOAD FILE.",
        error.Recording => "Stop recording before importing the clip.",
        else => "Could not load this clip. Check the audio file.",
    };
}
fn history(ui: *Ui, s: *Session) bool {
    s.history.mark(s) catch |e| {
        ui.say(e);
        return false;
    };
    return true;
}
fn clearLocks(m: *Module, row: usize, step: usize) void {
    for (0..P.slots) |slot| m.set(P.lock(row, step, slot), P.none);
}
fn rotate(m: *Module, row: usize, right: bool) void {
    const len: usize = @intCast(m.get(P.dest(row) + 1));
    var before: [16][P.slots + 1]i32 = undefined;
    for (0..len) |i| for (0..P.slots + 1) |j| {
        before[i][j] = m.get(P.cell(row, i) + j);
    };
    // An unlocked slice normally follows its column. Move the actual sound.
    if (P.target(m, row) == .slice) for (0..len) |i| {
        if (before[i][1] == P.none) before[i][1] = int(i + 1);
    };
    for (0..len) |i| for (0..P.slots + 1) |j| m.set(P.cell(row, (i + if (right) @as(usize, 1) else len - 1) % len) + j, before[i][j]);
}
pub fn move(ui: *Ui, s: *Session, k: Grip, x: i32, y: i32) void {
    const m = s.patch.find(k.id) orelse return;
    if (m.kind != .slice_x4 or k.momentary) return;
    const share = std.math.clamp(k.value + f((x - k.x) - (y - k.y)) / @as(f32, if (ui.fine) 1500 else 150), 0, 1);
    m.set(k.index, @intFromFloat(@round(m.valueAt(ix(k.control), share))));
}
pub fn press(ui: *Ui, s: *Session, a: Action, area: Area, x: i32, y: i32, twice: bool) void {
    const m = s.patch.find(a.id) orelse return;
    if (m.kind != .slice_x4 or ((ui.map.on or ui.view_locked) and a.what != .close)) return;
    const v = m.state.slice_x4;
    const n = a.value;
    const row = v.row;
    const step = v.step;
    const cell = P.cell(row, step);
    switch (a.what) {
        .open => {
            ui.slice_x4 = m.id;
            ui.focus = .{ .device = m.id };
        },
        .close => return close(ui, s),
        .transport => ui.playOrStop(s),
        .file => ui.wants = .{ .sample = m.id },
        .clip => {
            const new = Import.selected(s, m.id) catch |e| {
                failed(ui, e);
                return;
            };
            return attached(ui, s, m.id, new);
        },
        .page => v.page = n,
        .rack_page => v.rack_page = n,
        .mode => {
            v.lock_mode = n == 1;
            v.page = 0;
        },
        .select => {
            v.row = n;
            v.page = 0;
        },
        .step => {
            const offset = P.cell(n / 16, n % 16);
            v.row = n / 16;
            v.step = n % 16;
            v.page = 0;
            if (!v.lock_mode and history(ui, s)) m.set(offset, 1 - m.get(offset));
        },
        .mute => if (history(ui, s)) m.set(P.dest(n) + 2, 1 - m.get(P.dest(n) + 2)),
        .assign => {
            if (!history(ui, s)) return;
            const lane = n / 2;
            const i = P.dest(lane);
            const old = P.controls(P.target(m, lane));
            const next = @mod(m.get(i) + @as(i32, if (n % 2 == 0) -1 else 1), int(P.titles.len));
            const new = P.controls(@fromBackingInt(@intCast(next)));
            // Preserve locks that name the same control. Never reinterpret Hz as a mix.
            for (0..16) |j| {
                var saved: [P.slots]i32 = @splat(P.none);
                for (new, 0..) |id, k| for (old, 0..) |prev, l| {
                    if (id == prev) saved[k] = m.get(P.lock(lane, j, l));
                };
                for (saved, 0..) |value, k| m.set(P.lock(lane, j, k), value);
            }
            m.set(i, next);
            v.row = lane;
            v.page = 0;
        },
        .lock => {
            const id = P.controls(P.target(m, row))[n];
            const index = P.lock(row, step, n);
            if (!history(ui, s)) return;
            if (twice) {
                m.set(index, P.none);
                return;
            }
            const spec = &P.params[ix(id)];
            const value = P.value(m, row, step, n, id);
            m.set(cell, 1);
            if (spec.labels) |labels| {
                m.set(index, @mod(value + @as(i32, if (x < area.x + div(area.w, 2)) -1 else 1), int(labels.len)));
            } else {
                m.set(index, value);
                ui.drag = .{ .sx_lock = .{ .id = m.id, .index = index, .control = id, .value = m.shareAt(ix(id), f(value)), .x = x, .y = y } };
            }
        },
        .wave => {
            const map = mapOf(m);
            if (map.count == 0 or map.cuts[map.count] == 0) {
                ui.status = "Start playback to capture a cycle or load an audio file.";
                return;
            }
            const end = map.cuts[map.count];
            var i: usize = 0;
            while (i + 1 < map.count and marker(map.cuts[i + 1], end, area.w) <= x - area.x) i += 1;
            if (v.lock_mode and P.target(m, row) == .slice and history(ui, s)) {
                m.set(cell, 1);
                m.set(P.lock(row, step, 0), int(i + 1));
            }
            v.preview.store(@intCast(i), .release);
        },
        .latch => {
            v.latch = !v.latch;
            if (!v.latch) for (pads) |p| m.set(ix(p.id), 0);
        },
        .perform => {
            // Played, not edited: pads stay out of undo.
            const id = pads[n].id;
            if (v.latch) m.set(ix(id), 1 - m.get(ix(id))) else {
                m.set(ix(id), 1);
                ui.drag = .{ .sx_lock = .{ .id = m.id, .index = ix(id), .control = id, .value = 0, .x = x, .y = y, .momentary = true } };
            }
        },
        .rotate => if (history(ui, s)) rotate(m, row, n == 1),
        .unlock => if (history(ui, s)) clearLocks(m, row, step),
        .clear, .fill, .shuffle, .restore => {
            if (!history(ui, s)) return;
            if (a.what == .restore) {
                for (ix(.dest_a)..P.matrix_end) |i| m.set(i, P.params[i].initial);
            } else {
                var rng = std.Random.DefaultPrng.init(@intCast(m.get(ix(.seed))));
                const random = rng.random();
                for (0..16) |j| {
                    const start = P.cell(row, j);
                    if (a.what == .shuffle) {
                        if (P.target(m, row) == .slice) {
                            m.set(start, 1);
                            m.set(start + 1, random.intRangeAtMost(i32, 1, int(if (mapOf(m).count > 0) mapOf(m).count else @as(usize, @intCast(m.nearest(ix(.divisions)))))));
                        } else m.set(start, @intFromBool(random.boolean()));
                    } else {
                        m.set(start, @intFromBool(a.what == .fill));
                        if (a.what == .clear) clearLocks(m, row, j);
                    }
                }
                if (a.what == .shuffle) m.set(ix(.seed), 1 + @mod(m.get(ix(.seed)), 999));
            }
        },
    }
    ui.mark(s);
    ui.draw(s);
}
fn clipOf(m: *const Module) ?*Sx.Source {
    return if (m.nearest(ix(.source)) == 1) m.state.slice_x4.source.load(.acquire) else null;
}
fn mapOf(m: *const Module) Sx.Source.Map {
    if (clipOf(m)) |clip| return clip.map(m.nearest(ix(.mode)) == 1, @intCast(m.nearest(ix(.sensitivity))), @intCast(m.nearest(ix(.divisions))));
    const v = &m.state.slice_x4.display;
    var map = Sx.Source.Map{ .count = v.count.load(.acquire) };
    for (0..map.count + 1) |j| map.cuts[j] = v.cuts[j].load(.monotonic);
    return map;
}
const Pad = struct { id: P.Id, label: []const u8, hue: u32 };
const pads = [_]Pad{
    .{ .id = .fx_x4, .label = "x4", .hue = lime },
    .{ .id = .fx_x8, .label = "x8", .hue = lime },
    .{ .id = .fx_x16, .label = "x16", .hue = lime },
    .{ .id = .fx_loop, .label = "LOOP", .hue = ice },
    .{ .id = .fx_rev, .label = "REV", .hue = ice },
    .{ .id = .fx_half, .label = "-12", .hue = ice },
    .{ .id = .fx_oct, .label = "+12", .hue = ice },
    .{ .id = .fx_stop, .label = "STOP", .hue = amber },
    .{ .id = .fx_scatter, .label = "SCAT", .hue = pink },
    .{ .id = .fx_crush, .label = "CRUSH", .hue = pink },
    .{ .id = .fx_freeze, .label = "FRZ", .hue = pink },
    .{ .id = .fx_throw, .label = "ECHO", .hue = amber },
};
const dice = [_]P.Id{ .chaos, .jump, .stutter, .flip, .warp, .bits };
/// The light a lit key throws on the metal around it.
fn halo(g: *Screen, x: i32, y: i32, w: i32, h: i32, hue: u32) void {
    for ([_]i32{ 7, 5, 3, 2, 1 }, [_]u32{ 12, 20, 34, 52, 80 }) |d, alpha|
        g.tint(x - d, y - d, w + 2 * d, h + 2 * d, hue, alpha);
}
/// A thick rubber cap in a black well. Lit, it is color all the way through
/// with a hot middle; dark, it keeps a thin line of its color.
fn cap(g: *Screen, x: i32, y: i32, w: i32, h: i32, hue: u32, lit: bool) void {
    g.rect(x - 2, y - 2, w + 4, h + 5, 0x020304);
    const top = if (lit) blend(hue, 0xffffff, 110) else 0x454b55;
    const face = if (lit) hue else 0x2b3038;
    const foot = if (lit) blend(ink, hue, 185) else 0x1b1f25;
    // The side of the cap shows below its face.
    g.rect(x + 1, y + h - 3, w - 2, 3, if (lit) blend(ink, hue, 110) else 0x101216);
    g.rect(x + 1, y, w - 2, 1, top);
    g.rect(x, y + 1, w, 2, top);
    const body = h - 6;
    const half = div(body, 2);
    g.rect(x, y + 3, w, half, face);
    g.rect(x, y + 3 + half, w, body - half, if (lit) blend(face, foot, 150) else foot);
    if (lit) {
        const sc = f(Screen.scale);
        const old = g.window;
        defer g.window = old;
        if (g.intersect(x, y, w, h - 3)) g.glow((f(x) + f(w) / 2) * sc, (f(y) + f(h) / 2) * sc, f(@max(w, h)) * 0.6 * sc, 0xffffff, 0.42);
    } else g.rect(x + div(w, 4), y + h - 7, w - 2 * div(w, 4), 2, blend(ink, hue, 150));
}
fn key(g: *Screen, x: i32, y: i32, w: i32, h: i32, label: []const u8, hue: u32, on: bool) void {
    if (on) halo(g, x, y, w, h, hue);
    cap(g, x, y, w, h, hue, on);
    g.center(.small, x + div(w, 2), y + div(h, 2) - 1, if (on) ink else text, label, 0);
}
const Draw = struct {
    ui: *Ui,
    s: *const Session,
    m: *const Module,
    v: *Sx,
    g: *Screen,
    fn init(ui: *Ui, s: *const Session, m: *const Module) Draw {
        return .{ .ui = ui, .s = s, .m = m, .v = m.state.slice_x4, .g = &ui.screen };
    }
    fn act(a: Draw, x: i32, y: i32, w: i32, h: i32, what: Op, n: usize) void {
        a.ui.hit(x, y, w, h, .{ .slice_x4 = .{ .id = a.m.id, .what = what, .value = n } });
    }
    fn btn(a: Draw, x: i32, y: i32, w: i32, h: i32, label: []const u8, hue: u32, on: bool, what: Op, n: usize) void {
        key(a.g, x, y, w, h, label, hue, on);
        a.act(x, y, w, h, what, n);
    }
    fn choice(a: Draw, x: i32, y: i32, w: i32, h: i32, id: P.Id, label: []const u8, hue: u32, on: bool) void {
        key(a.g, x, y, w, h, label, hue, on);
        a.ui.hit(x, y, w, h, .{ .choice = .{ .setting = .{ .id = a.m.id, .index = ix(id) }, .by = if (id == .mode and on) 0 else 1 } });
    }
    // The displayed units, labels and drag curves are shared with the rack.
    fn control(a: Draw, x: i32, y: i32, w: i32, h: i32, id: P.Id, hue: u32, slot: ?usize) void {
        const v = a.v;
        const g = a.g;
        const i = ix(id);
        const p = &P.params[i];
        const lock = if (slot) |k| a.m.get(P.lock(v.row, v.step, k)) != P.none else false;
        const val = if (slot) |k| P.value(a.m, v.row, v.step, k, id) else a.m.nearest(i);
        const k = Ui.Setting{ .id = a.m.id, .index = i };
        const cx = x + div(w, 2);
        const cy = y + div(h, 2);
        const r = std.math.clamp(@min(div(h - 40, 2), div(w - 12, 2)), 11, 32);
        if (lock) g.tint(x + 1, y + 1, w - 2, h - 2, hue, 16);
        g.center(.small, cx, y + 10, if (lock) hue else text, p.name, 0);
        if (lock) g.rect(cx - 9, y + 1, 18, 2, hue);
        var buf: [16]u8 = undefined;
        const str = if (p.labels) |labels| labels[@intCast(val)] else panel.shown(p, val, &buf);
        if (p.labels != null) {
            const box = @min(32, h - 42);
            Metal.bezel(g, x + 6, cy - div(box, 2), w - 12, box);
            g.rect(x + 6, cy - div(box, 2), w - 12, box, ink);
            g.center(.small, cx, cy, hue, str, 0);
            g.center(.small, cx, y + h - 11, muted, "<     >", 1);
            if (slot == null) {
                a.ui.hit(x, y, div(w, 2), h, .{ .choice = .{ .setting = k, .by = -1 } });
                a.ui.hit(cx, y, w - div(w, 2), h, .{ .choice = .{ .setting = k, .by = 1 } });
            }
        } else {
            Metal.dial(&a.ui.wave16_dials, g, cx, cy, r, if (p.min < 0) a.m.shareAt(i, 0) else 0, a.m.shareAt(i, f(val)), hue, if (slot != null) lock else a.ui.turns(k));
            g.center(.small, cx, y + h - 10, hue, str, 0);
            if (slot == null) a.ui.hit(x, y, w, h, .{ .knob = k });
        }
        if (slot) |n| a.act(x, y, w, h, .lock, n) else panel.dot(a.ui, a.s, a.m, i, x + w - 6, y + 7);
    }
    fn scope(a: Draw, x: i32, y: i32, w: i32, h: i32) void {
        const g = a.g;
        const v = a.v;
        const file = clipOf(a.m);
        const map = mapOf(a.m);
        const live = v.display.playing.load(.acquire);
        const cyan = 0x60fff0;
        const ready = map.count != 0 and map.cuts[map.count] > 0;
        const count = if (ready) map.count else @as(usize, @intCast(a.m.nearest(ix(.divisions))));
        const end = if (ready) map.cuts[count] else count;
        const selected = if (P.target(a.m, v.row) == .slice) @as(usize, @intCast(P.value(a.m, v.row, v.step, 0, .slice) - 1)) % count else 65;
        Metal.bezel(g, x, y, w, h);
        g.rect(x, y, w, h, ink);
        const old = g.window;
        defer g.window = old;
        if (!g.intersect(x, y, w, h)) return;
        const mid = y + div(h, 2);
        const drawable = w - 2;
        for (0..count) |j| {
            const start = x + marker(if (ready) map.cuts[j] else j, end, w);
            const finish = x + marker(if (ready) map.cuts[j + 1] else j + 1, end, w);
            const hue: u32 = if (j == selected) lime else if (j == live) ice else cyan;
            g.tint(start, y, finish - start, h, hue, if (j == live) 46 else if (j == selected) 28 else if (j % 2 == 0) 7 else 3);
            g.rect(start, y, 1, h, if (j == selected or j == live) hue else 0x315153);
            if (finish - start > 18) {
                var b: [8]u8 = undefined;
                g.text(.small, start + 4, y + 5, if (j == selected or j == live) hue else 0x9ebaba, print(&b, "{d:0>2}", .{j + 1}));
            }
            if (j == selected or j == live) g.rect(start, y + h - 3, finish - start, 3, hue);
        }
        g.rect(x, mid, w, 1, 0x1e4749);
        var j: usize = 0;
        if (ready) {
            for (0..@intCast(drawable)) |col| {
                const u = f(col) * 255 / f(drawable);
                const bin: usize = @intFromFloat(u);
                const t = u - f(bin);
                const l = if (file) |c| c.peaks[bin] else f(v.display.peaks[bin].load(.monotonic)) / 65535;
                const r = if (file) |c| c.peaks[bin + 1] else f(v.display.peaks[bin + 1].load(.monotonic)) / 65535;
                const mag = @min(1, @sqrt(l + (r - l) * t));
                const size: i32 = @intFromFloat(mag * f(div(h - 38, 2)));
                const px = x + 1 + int(col);
                while (j + 1 < count and 1 + int(col) >= marker(map.cuts[j + 1], end, w)) j += 1;
                const hue: u32 = if (j == selected) lime else if (j == live) text else if (j % 2 == 0) ice else cyan;
                g.tint(px, mid - size - 3, 1, 2 * size + 7, hue, 35);
                g.rect(px, mid - size, 1, 2 * size + 1, blend(ink, hue, if (col % 3 == 0) 115 else 178));
                g.rect(px, mid - size, 1, 1, hue);
                g.rect(px, mid + size, 1, 1, hue);
            }
            if (live < 64) g.rect(x + 1 + div(int(v.display.position.load(.monotonic)) * drawable, 65535), y, 2, h, text);
        } else {
            const prompt = if (a.m.nearest(ix(.source)) == 1) "LOAD FILE   /   USE CLIP" else if (v.display.overrun.load(.monotonic)) "OVER 8 SEC   /   INCREASE RATE" else "PLAY TO CAPTURE 16 STEPS   /   DROP AUDIO";
            g.rect(x + div(w, 2) - 155, mid - 12, 310, 24, ink);
            g.center(.small, x + div(w, 2), mid, ice, prompt, 1);
        }
        a.act(x, y, w, h, .wave, 0);
    }
    fn pad(a: Draw, row: usize, step: usize, x: i32, y: i32, w: i32, h: i32, mini: bool) void {
        const m = a.m;
        const g = a.g;
        const idx = P.cell(row, step);
        const active = m.get(idx) == 1;
        const enabled = m.nearest(P.dest(row) + 2) == 0 and int(step) < m.nearest(P.dest(row) + 1);
        const live = a.v.display.rows[row].load(.monotonic) == step and enabled;
        const selected = a.v.row == row and a.v.step == step;
        const hue = colors[row];
        const lit = enabled and active;
        const color: u32 = if (live) text else if (lit) hue else if (active) blend(ink, hue, 55) else 0x323840;
        if (mini) {
            g.rect(x, y, w, h, if (lit) blend(ink, hue, 139) else 0x1c2128);
            g.frame(x, y, w, h, color);
        } else {
            const dim = active and !lit;
            cap(g, x, y, w, h, if (dim) blend(ink, hue, 110) else hue, lit);
            if (live and !lit) g.tint(x, y + 1, w, h - 4, text, 44);
            if (live and lit) g.tint(x, y + 1, w, h - 4, text, 120);
            if (selected) {
                for ([_]i32{ x - 2, x + w - 6 }) |edge| for ([_]i32{ y - 2, y + h }) |py| g.rect(edge, py, 8, 2, text);
                g.rect(x - 2, y, 2, h, text);
                g.rect(x + w, y, 2, h, text);
            }
            const t = P.target(m, row);
            var b: [14]u8 = undefined;
            const label = if (!active) print(&b, "{d:0>2}", .{step + 1}) else switch (t) {
                .slice => print(&b, "{d:0>2}", .{@as(u8, @intCast(P.value(m, row, step, 0, .slice)))}),
                .filter => P.params[ix(.filter)].labels.?[@intCast(P.value(m, row, step, 0, .filter))],
                .spectrum => ([_][]const u8{ "FRZ", "SMR", "+12" })[@intCast(P.value(m, row, step, 0, .spectrum))],
                .reverb => print(&b, "{d}", .{P.value(m, row, step, 0, .reverb)}),
                .delay => P.params[ix(.time)].labels.?[@intCast(P.value(m, row, step, 2, .time))],
                .glitch => ([_][]const u8{ "12B", "6B", "GTE" })[@intCast(P.value(m, row, step, 0, .glitch))],
            };
            const fg: u32 = if (lit) ink else if (enabled) 0x89929c else 0x50555a;
            g.center(if (lit) .value else .small, x + div(w, 2), y + div(h, 2) - 1, fg, label, 0);
            var dot: i32 = 0;
            for (0..P.slots) |i| if (m.get(idx + 1 + i) != P.none) {
                g.rect(x + 4 + dot, y + 5, 3, 3, if (lit) ink else text);
                dot += 5;
            };
            if (t == .slice and lit) {
                const hits = P.repeats[@intCast(P.value(m, row, step, 3, .roll))];
                // One notch for each hit of a roll.
                if (hits > 1) for (0..hits) |n| g.rect(x + 5 + div((w - 10) * int(n), int(hits)), y + h - 8, @max(1, div(w - 10, int(hits)) - 2), 3, ink);
                if (P.value(m, row, step, 4, .reverse) != 0) g.text(.small, x + w - 11, y + 2, ink, "<");
            }
        }
        if (live) g.frame(x - 1, y - 1, w + 2, h + 2, text);
        a.act(x, y, w, h, .step, row * 16 + step);
    }
};

const banks = [_][]const P.Id{
    &.{ .pitch, .cutoff, .spectral, .reverb, .mix, .volume },
    &.{ .source, .hold, .mode, .sensitivity, .divisions, .speed },
    &.{ .swing, .level, .roll, .reverse, .gate, .play },
    &.{ .envelope, .attack, .decay, .sustain, .release, .fine },
    &.{ .filter, .resonance, .drive, .env, .fall, .sticking },
    &.{ .wave, .sync, .lfo_rate, .lfo, .spectrum, .size },
    &.{ .echo, .delay, .time, .feedback, .glitch, .crunch },
    &.{ .compress, .chance, .range, .random, .seed },
    &.{ .length_a, .mute_a, .length_b, .mute_b },
    &.{ .length_c, .mute_c, .length_d, .mute_d },
    &.{ .chaos, .jump, .stutter, .flip, .warp, .bits },
    &.{ .fx_x4, .fx_x8, .fx_x16, .fx_loop, .fx_rev, .fx_half },
    &.{ .fx_oct, .fx_stop, .fx_scatter, .fx_crush, .fx_freeze, .fx_throw },
};
pub fn bankOf(index: usize) ?usize {
    for (banks, 0..) |ids, j| for (ids) |id| {
        if (ix(id) == index) return j;
    };
    return null;
}
pub fn compact(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
    const a = Draw.init(ui, s, m);
    const g = a.g;
    g.rect(x, y, width, 108, ink);
    const bank = a.v.rack_page;
    a.btn(x + 5, y + 4, 177, 21, "SLICE X4   /   EXPAND", lime, true, .open, 0);
    a.btn(x + 188, y + 4, 30, 21, "<", ice, false, .rack_page, (bank + banks.len - 1) % banks.len);
    a.btn(x + 306, y + 4, 30, 21, ">", ice, false, .rack_page, (bank + 1) % banks.len);
    var buf: [20]u8 = undefined;
    g.center(.small, x + 262, y + 15, text, print(&buf, "{d:0>2} / {d}", .{ bank + 1, banks.len }), 0);
    for (0..4) |r| for (0..16) |k| a.pad(r, k, x + 6 + int(k) * 20 + div(int(k), 4) * 4, y + 31 + int(r) * 18, 16, 14, true);
    for (banks[bank], 0..) |id, j| a.control(x + 344 + 86 * int(j), y + 6, 86, 96, id, if (j < 4) colors[j] else text, null);
}

fn logo(g: *Screen) void {
    for ([_]i32{ 11, 23, 32, 19, 26, 12 }, 0..) |h, i| {
        const x = 19 + int(i) * 6;
        g.rect(x, 27 - div(h, 2), 4, h, if (i < 3) lime else ice);
    }
    g.spaced(.value, 68, 19, text, "SLICE", 3);
    g.spaced(.value, 126, 19, lime, "X4", 2);
}
fn perform(a: Draw, y: i32, h: i32) void {
    const g = a.g;
    Metal.plate(g, 16, y, g.w - 32, h, pink);
    const kw = std.math.clamp(div(g.w, 20), 54, 78);
    for (dice, 0..) |id, j| a.control(24 + kw * int(j), y + 3, kw, h - 5, id, if (j == 0) pink else ice, null);
    const ph = @min(h - 18, 62);
    const py = y + div(h - ph, 2);
    var x = 32 + kw * int(dice.len);
    a.btn(x, py, 52, ph, "LATCH", amber, a.v.latch, .latch, 0);
    x += 66;
    const room = g.w - 26 - x;
    // Halos first, so that no cap is washed out by its neighbor's light.
    for (0..2) |pass| for (pads, 0..) |p, j| {
        const x0 = x + div(int(j) * room, pads.len);
        const w = x + div(int(j + 1) * room, pads.len) - x0 - 8;
        const lit = a.m.get(ix(p.id)) != 0;
        if (pass == 0) {
            if (lit) halo(g, x0, py, w, ph, p.hue);
            continue;
        }
        cap(g, x0, py, w, ph, p.hue, lit);
        g.center(if (w >= 44) .value else .small, x0 + div(w, 2), py + div(ph, 2) - 1, if (lit) ink else text, p.label, 0);
        a.act(x0, py, w, ph, .perform, j);
    };
}
fn inspector(a: Draw, y: i32, h: i32) void {
    const g = a.g;
    const v = a.v;
    const hue = colors[v.row];
    const t = P.target(a.m, v.row);
    const w = div((g.w - 44) * 74, 100);
    const right = 26 + w;
    Metal.plate(g, 16, y, w, h, hue);
    Metal.plate(g, right, y, g.w - right - 16, h, text);
    g.spaced(.small, 28, y + 17, hue, if (v.page == 0) "PARAMETER LOCKS" else if (v.page == 1) "LANE DEFAULTS" else "SOUND ENGINE", 1);
    const tabs = [_][]const u8{ "STEP", "BASE", "AMP", "MOD", "RANDOM" };
    for (tabs, 0..) |label, i| a.btn(180 + int(i) * 73, y + 8, 68, 26, label, hue, i == v.page, .page, i);
    if (v.page == 0) a.btn(w - 90, y + 8, 96, 26, "CLEAR LOCKS", hue, false, .unlock, 0);
    g.spaced(.small, right + 12, y + 17, text, "MASTER", 2);
    g.rect(24, y + 40, w - 16, 1, ink);
    g.rect(right + 8, y + 40, g.w - right - 32, 1, ink);
    const ids: []const P.Id = switch (v.page) {
        0 => P.controls(t),
        1 => if (t == .slice) P.controls(t)[1..] else P.controls(t),
        2 => &.{ .play, .envelope, .attack, .decay, .sustain, .release, .fine, .sticking },
        3 => &.{ .wave, .sync, .lfo_rate, .lfo, .env, .fall, .drive },
        else => &.{ .chance, .range, .random, .seed },
    };
    const cell = div(w - 16, int(ids.len));
    for (ids, 0..) |id, j| a.control(24 + cell * int(j), y + 44, cell, h - 48, id, hue, if (v.page == 0) j else null);
    const mw = div(g.w - right - 25, 3);
    for ([_]P.Id{ .compress, .mix, .volume }, 0..) |id, j| a.control(right + 4 + int(j) * mw, y + 44, mw, h - 48, id, ice, null);
}
pub fn draw(ui: *Ui, s: *const Session, m: *const Module) void {
    const a = Draw.init(ui, s, m);
    const g = a.g;
    const v = a.v;
    const playing = s.engine.playing.load(.monotonic);
    const width_px = g.w;
    const row_hue = colors[v.row];
    const clip = clipOf(m);
    const live = m.nearest(ix(.source)) == 0;
    const grid = m.nearest(ix(.mode)) == 0;
    g.ink = null;
    g.rect(0, 0, g.w, g.h, ink);
    Metal.plate(g, 3, 2, g.w - 6, 50, lime);
    logo(g);
    const x = g.w - 628;
    a.btn(172, 10, 88, 32, if (playing) "STOP" else "PLAY", lime, playing, .transport, 0);
    a.btn(269, 10, 80, 32, "RESET ROWS", pink, false, .restore, 0);
    const vents = @max(0, @min(20, div(x - 380, 7)));
    for (0..@intCast(vents)) |j| {
        const px = div(x + 349 - vents * 7, 2) + int(j) * 7;
        g.rect(px, 18, 4, 22, 0x32363e);
        g.rect(px, 17, 4, 21, ink);
    }
    a.choice(x, 10, 103, 32, .source, if (live) "LIVE IN" else "CLIP", ice, live);
    a.choice(x + 110, 10, 78, 32, .hold, "HOLD", amber, m.nearest(ix(.hold)) == 1);
    a.btn(x + 210, 10, 118, 32, "USE CLIP", ice, false, .clip, 0);
    a.btn(x + 335, 10, 117, 32, "LOAD FILE", ice, false, .file, 0);
    a.btn(g.w - 112, 10, 98, 32, "RACK  X", pink, false, .close, 0);
    for ([_]i32{ 7, g.w - 9 }) |edge| for ([_]i32{ 70, div(g.h, 2), g.h - 45 }) |y| Metal.screw(g, edge, y);
    const top = 64;
    const short = g.h < 760;
    const th = if (short) 130 else std.math.clamp(div(g.h * 20, 100), 150, 250);
    const sw = div((g.w - 42) * 64, 100);
    Metal.plate(g, 16, top, sw, th, ice);
    const right = sw + 26;
    const side = g.w - right - 16;
    Metal.plate(g, right, top, side, th, ice);
    const name = if (clip) |src| src.name() else if (!live) "NO CLIP" else if (v.display.captured.load(.acquire)) "LIVE BUFFER" else "LIVE INPUT";
    var buf: [44]u8 = undefined;
    g.spaced(.small, 29, top + 14, ice, style.fit(name, @min(32, style.small(sw - 304))), 1);
    g.text(.small, sw - 257, top + 14, text, print(&buf, "{d:0>2} SLICES", .{mapOf(m).count}));
    a.choice(sw - 172, top + 7, 68, 25, .mode, "GRID", ice, grid);
    a.choice(sw - 98, top + 7, 103, 25, .mode, "TRANSIENT", ice, !grid);
    a.scope(28, top + 41, sw - 24, th - 53);
    g.spaced(.small, right + 12, top + 14, text, "SLICE ENGINE", 2);
    g.text(.small, right + side - 112, top + 14, ice, if (live) "16 STEP BUFFER" else "STEREO  /  PCM");
    g.rect(right + 8, top + 34, side - 16, 1, ink);
    const kw = div(side - 12, 4);
    for ([_]P.Id{ .divisions, .sensitivity, .speed, .swing }, 0..) |id, j| a.control(right + 6 + int(j) * kw, top + 39 + @max(0, div(th - 175, 2)), kw, @min(130, th - 45), id, ice, null);
    const bottom = if (short) 138 else std.math.clamp(div(g.h * 21, 100), 145, 183);
    const iy = g.h - bottom - 30;
    const gy = top + th + 12;
    const fh = if (short) 62 else std.math.clamp(div(g.h * 11, 100), 72, 104);
    const fy = iy - fh - 10;
    const gh = fy - gy - 10;
    Metal.plate(g, 16, gy, width_px - 32, gh, row_hue);
    const by = gy + 8;
    g.spaced(.small, 30, by + 9, text, "STEP SEQUENCER", 2);
    a.btn(183, by, 74, 26, "TRIG", lime, !v.lock_mode, .mode, 0);
    a.btn(263, by, 74, 26, "LOCK", amber, v.lock_mode, .mode, 1);
    const rx = g.w - 470;
    const pick = P.target(m, v.row);
    const step_title = print(&buf, "{c}  /  {s}   {d:0>2}", .{ "ABCD"[v.row], P.titles[@backingInt(pick)], v.step + 1 });
    g.center(.small, div(337 + rx, 2), by + 13, row_hue, step_title, 1);
    a.btn(rx, by, 55, 26, "< ROT", row_hue, false, .rotate, 0);
    a.btn(rx + 61, by, 55, 26, "ROT >", row_hue, false, .rotate, 1);
    a.btn(rx + 125, by, 85, 26, "SHUFFLE", row_hue, false, .shuffle, 0);
    a.btn(rx + 216, by, 60, 26, "FILL", row_hue, false, .fill, 0);
    a.btn(rx + 282, by, 65, 26, "CLEAR", pink, false, .clear, 0);
    const len = P.dest(v.row) + 1;
    Metal.button(g, rx + 358, by, 85, 26, row_hue, false);
    g.center(.small, rx + 400, by + 13, row_hue, print(&buf, "LENGTH {d:0>2}", .{@as(u8, @intCast(m.nearest(len)))}), 0);
    ui.hit(rx + 358, by, 85, 26, .{ .knob = .{ .id = m.id, .index = len } });
    panel.dot(ui, s, m, len, rx + 439, by + 6);
    const ry = gy + 41;
    const rh = div(gh - 48, 4);
    const left = 195;
    const cw = g.w - left - 29 - 3 * 6;
    for (0..4) |r| {
        const hue = colors[r];
        const y = ry + rh * int(r);
        const cy = y + div(rh, 2);
        const selected = r == v.row;
        const target = P.target(m, r);
        const mute = m.nearest(P.dest(r) + 2) != 0;
        g.rect(25, y, 161, rh - 1, if (selected) blend(ink, hue, 25) else 0x101218);
        g.rect(25, y, 3, rh - 1, hue);
        a.btn(33, cy - 13, 24, 26, if (mute) "M" else "ABCD"[r .. r + 1], hue, !mute, .mute, r);
        g.center(.small, 122, cy - 4, hue, P.titles[@backingInt(target)], 1);
        g.center(.small, 122, cy + 8, muted, print(&buf, "{d:0>2} STEPS", .{@as(u8, @intCast(m.nearest(P.dest(r) + 1)))}), 0);
        a.act(80, y, 82, rh, .select, r);
        g.center(.body, 69, cy, text, "<", 0);
        g.center(.body, 174, cy, text, ">", 0);
        a.act(58, y, 22, rh, .assign, 2 * r);
        a.act(162, y, 24, rh, .assign, 2 * r + 1);
        const enabled = !mute;
        for (0..16) |j| {
            const offset = left + div(int(j), 4) * 6;
            const x0 = div(int(j) * cw, 16);
            const x1 = div(int(j + 1) * cw, 16);
            if (enabled and int(j) < m.nearest(P.dest(r) + 1) and m.get(P.cell(r, j)) == 1)
                halo(g, offset + x0 + 3, y + 4, x1 - x0 - 6, rh - 8, hue);
        }
        for (0..16) |j| {
            const offset = left + div(int(j), 4) * 6;
            const x0 = div(int(j) * cw, 16);
            const x1 = div(int(j + 1) * cw, 16);
            a.pad(r, j, offset + x0 + 3, y + 4, x1 - x0 - 6, rh - 8, false);
        }
    }
    perform(a, fy, fh);
    inspector(a, iy, bottom);
    const hint = if (v.lock_mode) "LOCK    Select a step, then tap a waveform slice or drag a STEP control. Double-click a control to release it." else "TRIG    Tap pads to toggle. Select LOCK to edit without toggling. Use the row arrows to assign an effect.";
    g.text(.small, 22, g.h - 19, if (ui.status.len > 0) amber else muted, style.fit(if (ui.status.len > 0) ui.status else hint, style.small(g.w - 230)));
    g.spaced(.small, g.w - 171, g.h - 19, row_hue, "4 LANES  /  16 STEPS", 1);
}

test "Slice X4 rack opens, TRIG toggles, LOCK edits the selected step, resets and follows undo" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const expect = std.testing.expect;
    const eq = std.testing.expectEqual;
    t.ui.screen.resize(1000, 640);
    t.ui.view = .rack;
    t.ui.low = false;
    const m = try t.s.loose(0, .{ .kind = .slice_x4 }, 2);
    Ui.rack.reveal(t.ui, t.s, m.id);
    const act = struct {
        fn at(id: u32, op: Op, n: usize) Ui.Action {
            return .{ .slice_x4 = .{ .id = id, .what = op, .value = n } };
        }
    }.at;
    const id = m.id;
    try t.click(act(id, .open, 0));
    try eq(id, t.ui.slice_x4.?);
    try t.click(act(id, .step, 0));
    try eq(0, m.get(P.cell(0, 0)));
    try t.click(act(id, .mode, 1));
    try t.click(act(id, .step, 0));
    try eq(0, m.get(P.cell(0, 0)));
    const grip = try t.spot(act(id, .lock, 1));
    t.drag(grip, .{ grip[0], grip[1] - 160 });
    try eq(24, m.get(P.lock(0, 0, 1)));
    try eq(1, m.get(P.cell(0, 0)));
    try eq(0, m.get(ix(.pitch)));
    try t.click(act(id, .rotate, 1));
    try eq(24, m.get(P.lock(0, 1, 1)));
    try eq(16, m.get(P.lock(0, 0, 0)));
    try expect(try t.s.history.undo(t.s));
    try eq(24, m.get(P.lock(0, 0, 1)));
    try t.press(act(id, .lock, 1), 2);
    try eq(P.none, m.get(P.lock(0, 0, 1)));
    try t.click(act(id, .step, 16 + 6));
    try t.click(act(id, .lock, 0));
    try eq(1, m.get(P.lock(1, 6, 0)));
    try eq(2, m.get(P.lock(1, 10, 0)));
    try t.click(act(id, .assign, 3));
    try eq(P.Target.spectrum, P.target(m, 1));
    try eq(P.none, m.get(P.lock(1, 6, 1)));
    try t.click(act(id, .step, 63));
    try t.click(act(id, .mute, 3));
    try eq(1, m.get(ix(.mute_d)));
    // Restoring the pattern must not reset the performance section.
    m.set(ix(.chaos), 37);
    m.set(ix(.fx_throw), 1);
    try t.click(act(id, .restore, 0));
    try eq(37, m.get(ix(.chaos)));
    try eq(1, m.get(ix(.fx_throw)));
    try eq(P.Target.filter, P.target(m, 1));
    try eq(0, m.get(ix(.mute_d)));
    try expect(t.ui.key(t.s, 27, .{}));
    try expect(t.ui.slice_x4 == null);
}
test "Slice X4 all four rows share the waveform and all global controls have rack pages" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const m = try t.s.load(0, .{ .kind = .slice_x4 }, null);
    const v = m.state.slice_x4;
    for (P.params, 0..) |spec, i| if (!spec.hidden) {
        try std.testing.expect(bankOf(i) != null);
    };
    const frames: [1024]@Vector(2, f32) = @splat(.{ 0.2, -0.3 });
    v.source.store(try Sx.Source.init(m.alloc, "File", 48000, &frames), .release);
    m.set(ix(.source), 1);
    t.ui.slice_x4 = m.id;
    v.lock_mode = true;
    const at = try t.spot(.{ .slice_x4 = .{ .id = m.id, .what = .wave } });
    t.ui.down(t.s, at[0] - 1, at[1], 1);
    t.ui.up(t.s, at[0] - 1, at[1]);
    try std.testing.expectEqual(8, m.get(P.lock(0, v.step, 0)));
    try std.testing.expectEqual(7, v.preview.load(.acquire));
    t.ui.down(t.s, at[0], at[1], 1);
    t.ui.up(t.s, at[0], at[1]);
    try std.testing.expectEqual(9, m.get(P.lock(0, v.step, 0)));
    try std.testing.expectEqual(8, v.preview.load(.acquire));
    for (0..4) |row| {
        v.row = row;
        for (0..5) |page| {
            v.page = page;
            t.ui.draw(t.s);
        }
    }
}

test "Slice X4 pads hold while pressed and stay down when latched" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const eq = std.testing.expectEqual;
    const m = try t.s.load(0, .{ .kind = .slice_x4 }, null);
    t.ui.slice_x4 = m.id;
    for ([_][2]i32{ .{ 1000, 640 }, .{ 1440, 900 } }) |size| {
        t.ui.screen.resize(size[0], size[1]);
        t.ui.draw(t.s);
        const at = try t.spot(.{ .slice_x4 = .{ .id = m.id, .what = .perform, .value = 2 } });
        t.ui.down(t.s, at[0], at[1], 1);
        try eq(1, m.get(ix(.fx_x16)));
        t.ui.up(t.s, at[0], at[1]);
        try eq(0, m.get(ix(.fx_x16)));
    }
    try t.click(.{ .slice_x4 = .{ .id = m.id, .what = .latch } });
    try t.click(.{ .slice_x4 = .{ .id = m.id, .what = .perform, .value = 7 } });
    try eq(1, m.get(ix(.fx_stop)));
    try t.click(.{ .slice_x4 = .{ .id = m.id, .what = .latch } });
    try eq(0, m.get(ix(.fx_stop)));
}
