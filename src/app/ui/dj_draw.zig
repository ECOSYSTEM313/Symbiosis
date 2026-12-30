//! DJ performance view. Waveforms are derived from immutable source peaks.
const std = @import("std");
const Ui = @import("../ui.zig");
const DJ = @import("dj.zig");
const Session = @import("../session.zig");
const Decks = @import("../decks.zig");
const Op = Decks.Op;
const Tape = Decks.Tape;
const style = @import("style.zig");
const Area = style.Area;
const Screen = @import("../screen.zig");
const Library = @import("../../DJ/library.zig");
const shades = [6]u32{ 0x50e2c4, 0xffad65, 0x72bcff, 0xe4a0ff, 0xe5dc78, 0xfa779a };
const bins = 1024;
pub const Overview = struct {
    source: ?*Tape.Sound = null,
    peaks: [bins][2]i8 = undefined,
    fn update(v: *Overview, s: *Tape.Sound) void {
        if (v.source == s) return;
        v.source = s;
        for (&v.peaks, 0..) |*p, i| {
            const a = s.peaks(@intCast(i * s.frames.len / bins), @intCast((i + 1) * s.frames.len / bins));
            p.* = .{ @intFromFloat(@round(127 * a[0])), @intFromFloat(@round(127 * a[1])) };
        }
    }
};
pub fn window(j: *const DJ, n: u3, s: *Tape.Sound, at: f64) struct { start: f64, length: f64 } {
    const end = @as(f64, @floatFromInt(s.frames.len)) / s.rate;
    const len = if (j.zoom[n]) @min(8, end) else end;
    return .{ .start = std.math.clamp(at - len / 2, 0, end - len), .length = len };
}
const Layout = struct {
    first: u3,
    rows: i32,
    h: i32,
    y: i32,
    panel: i32,
    lib: i32,
    fn of(ui: *const Ui) Layout {
        const a = ui.areas().main;
        const j = &ui.dj;
        const rows = @min(j.shown, @max(1, @divTrunc(a.h - 194, 50)));
        const h = std.math.clamp(@divTrunc(a.h - 256, rows), 50, 122);
        const y = a.y + 40;
        const panel = y + rows * h;
        return .{ .first = @intCast(std.math.clamp(@as(i32, j.focus) + 1 - rows, 0, j.shown - rows)), .rows = rows, .h = h, .y = y, .panel = panel, .lib = panel + 68 };
    }
};
pub fn numberAt(ui: *const Ui, x: i32, y: i32) ?u3 {
    const a = ui.areas().main;
    const l = Layout.of(ui);
    if (!a.has(x, y) or y < l.y or y >= l.panel) return null;
    return @intCast(l.first + @divTrunc(y - l.y, l.h));
}
pub fn rowAt(ui: *const Ui, n: u3) Area {
    const l = Layout.of(ui);
    const a = ui.areas().main;
    return .{ .x = a.x + 10, .y = l.y + @as(i32, n - l.first) * l.h, .w = a.w - 20, .h = l.h - 4 };
}
fn action(n: u3, op: Op) Ui.Action {
    return .{ .dj = .{ .deck = .{ .number = n, .op = op } } };
}
pub fn draw(ui: *Ui, s: *const Session) void {
    const a = ui.areas().main;
    ui.within(a);
    defer ui.whole();
    const l = Layout.of(ui);
    const j = &ui.dj;
    const n = j.focus;
    const x = a.x + 12;
    const y = a.y + 8;
    const g = &ui.screen;
    var b: [48]u8 = undefined;
    g.text(.body, x, y + 6, style.bright, "DECKS");
    for ([_]u3{ 2, 4, 6 }, 0..) |total, i| ui.small(x + 46 + @as(i32, @intCast(i)) * 28, y, 25, 24, style.print(&b, "{d}", .{total}), style.teal, j.shown == total, .{ .dj = .{ .count = total } });
    ui.small(x + 137, y, 86, 24, style.print(&b, "MIDI   {s}", .{Decks.letters[2 * j.pair ..][0..2]}), style.audio, false, action(n, .pair));
    ui.small(x + 231, y, 59, 24, "STOP ALL", style.red, false, action(n, .stop_all));
    const w = a.w - 657;
    const at = x + 333;
    g.text(.small, at - 20, y + 6, shades[0], "L");
    g.text(.small, at + w + 9, y + 6, shades[1], "R");
    const f = Decks.cross(s);
    const pos = at + @as(i32, @intFromFloat(f * @as(f32, @floatFromInt(w))));
    g.rect(at, y + 10, w, 4, style.edge);
    g.rect(at + @divTrunc(w, 2), y + 3, 1, 18, style.dim);
    g.rect(pos - 4, y + 2, 8, 20, style.bright);
    ui.hit(at, y, w, 24, action(n, .cross));
    ui.small(a.x + a.w - 267, y, 65, 24, "PRINT 8", style.red, false, action(n, .print));
    ui.small(a.x + a.w - 199, y, 66, 24, "KEEP 8", style.cv, false, action(n, .keep));
    ui.small(a.x + a.w - 128, y, 55, 24, "+ GRID", style.bright, false, action(n, .slice));
    ui.small(a.x + a.w - 68, y, 56, 24, "+ LINE", style.bright, false, action(n, .arrange));
    for (0..@as(usize, @intCast(l.rows))) |i| {
        const id: u3 = @intCast(l.first + i);
        row(ui, s, id, rowAt(ui, id));
    }
    controls(ui, s, a, l.panel);
    library(ui, a, l.lib);
}
fn time(b: []u8, seconds: f64) []const u8 {
    const n: u32 = @intFromFloat(@max(0, seconds));
    return style.print(b, "{d}:{d:0>2}", .{ n / 60, n % 60 });
}
fn row(ui: *Ui, s: *const Session, n: u3, a: Area) void {
    const j = &ui.dj;
    const g = &ui.screen;
    const t = Decks.get(s, n);
    const active = j.focus == n;
    const tint = shades[n];
    const x = a.x + 6;
    const at = a.x + a.w - 225;
    const snd = if (t) |z| z.deck.sound else null;
    const state = if (t) |z| z.deck.status() else Tape.Deck.Status{};
    const settings = if (t) |z| z.deck.settings else Tape.Deck.Settings{ .side = if (n % 2 == 0) .left else .right };
    const y = a.y + @divTrunc(a.h - 42, 2);
    var b: [96]u8 = undefined;
    g.rect(a.x, a.y, a.w, a.h, if (active) Screen.mix(style.panel, tint, 1, 12) else style.panel);
    g.rect(a.x, a.y, 3, a.h, if (active) tint else style.edge);
    ui.hit(a.x, a.y, a.w, a.h, .{ .dj = .{ .focus = n } });
    ui.small(x + 1, y + 1, 23, 18, Decks.letters[n..][0..1], tint, active, .{ .dj = .{ .focus = n } });
    const target = ui.drag == .dj and ui.drag.dj.song != 0 and a.has(ui.drag.dj.x, ui.drag.dj.y);
    const blocked = state.playing or state.queued;
    if (target) g.frame(a.x, a.y, a.w, a.h, if (blocked) style.red else tint);
    const title = if (target) (if (blocked) "Pause to replace" else "Drop to load") else if (j.pending[n].id != 0) "Loading…" else if (snd) |m| m.name.text() else if (t != null and t.?.offline != null) "Missing source" else "Empty deck";
    g.text(.body, x + 31, y + 4, style.bright, style.fit(title, 22));
    ui.small(x + 1, y + 22, 44, 19, if (state.queued) "WAIT" else if (state.playing) "PAUSE" else "PLAY", tint, state.playing or state.queued, action(n, .play));
    ui.small(x + 48, y + 22, 37, 19, "CUE", style.bright, false, action(n, .home));
    ui.small(x + 88, y + 22, 40, 19, "SYNC", style.audio, settings.sync, action(n, .sync));
    ui.small(x + 131, y + 22, 43, 19, "LOAD", tint, false, action(n, .load));
    const wave = Area{ .x = x + 184, .y = a.y + 4, .w = at - x - 194, .h = a.h - 8 };
    g.rect(wave.x, wave.y, wave.w, wave.h, style.deep);
    ui.hit(wave.x, wave.y, wave.w, wave.h, .{ .dj = .{ .wave = n } });
    if (snd) |source| {
        waveform(ui, n, wave, t.?, source, state);
    } else {
        g.rect(wave.x + 8, wave.y + @divTrunc(wave.h, 2), wave.w - 16, 1, style.edge);
        g.rect(wave.x + @divTrunc(wave.w, 2) - 82, y + 10, 164, 22, style.deep);
        g.center(.small, wave.x + @divTrunc(wave.w, 2), y + 21, if (active) tint else style.dim, if (j.pending[n].id != 0) "CHECKING GRID AND KEY" else "DROP AUDIO OR PRESS LOAD", 0);
    }
    const song = if (t) |z| j.library.get(z.song) else null;
    const code = if (song != null and j.owns(t.?, song.?)) song.?.camelot else "";
    const speed = if (settings.sync) s.engine.speed() else settings.bpm * settings.speed;
    g.text(.small, at, y + 4, tint, if (snd != null) style.print(&b, "{d:.2} {s}", .{ speed, code }) else "— BPM");
    if (snd != null) {
        var clock: [12]u8 = undefined;
        var end: [12]u8 = undefined;
        g.text(.small, at + 75, y + 4, style.bright, style.print(&b, "{s} / {s}", .{ time(&clock, state.seconds), time(&end, snd.?.time()) }));
    }
    ui.small(at + 151, y + 1, 30, 17, "PFL", style.cv, settings.cue, action(n, .cue));
    ui.small(at + 184, y + 1, 35, 17, switch (settings.side) {
        .left => "L",
        .right => "R",
        .thru => "THRU",
    }, tint, settings.side != .thru, action(n, .side));
    g.rect(at, y + 26, 108, 10, style.deep);
    const level: i32 = @intFromFloat(@round(settings.level * 108));
    g.rect(at, y + 29, level, 4, tint);
    g.rect(at + level - 3, y + 23, 4, 16, style.bright);
    ui.hit(at, y + 21, 108, 20, action(n, .level));
    ui.small(at + 116, y + 22, 32, 19, if (j.zoom[n]) "ALL" else "8s", style.dim, j.zoom[n], .{ .dj = .{ .zoom = n } });
    ui.small(at + 151, y + 22, 30, 19, "FX", tint, ui.low and ui.tab == .devices and active, .{ .dj = .{ .fx = n } });
    ui.small(at + 184, y + 22, 35, 19, "RACK", style.bright, false, .{ .dj = .{ .patch = n } });
}
fn waveform(ui: *Ui, n: u3, a: Area, t: *Tape, s: *Tape.Sound, state: Tape.Deck.Status) void {
    const j = &ui.dj;
    const g = &ui.screen;
    const w = window(j, n, s, state.seconds);
    const pixels = @as(f64, @floatFromInt(a.w)) / w.length;
    const mid = a.y + @divTrunc(a.h, 2);
    const half = @as(f32, @floatFromInt(@divTrunc(a.h - 6, 2)));
    const head = std.math.clamp(@as(i32, @intFromFloat((state.seconds - w.start) * pixels)), 0, a.w - 1);
    const view = &j.views[n];
    if (!j.zoom[n]) view.update(s);
    const dim = Screen.mix(style.back, shades[n], 1, 2);
    const cfg = t.deck.settings;
    const beat = 60 / cfg.bpm;
    if (state.looping or state.rolling) {
        const left: i32 = @intFromFloat(std.math.clamp((state.loop_start - w.start) * pixels, 0, @as(f64, @floatFromInt(a.w))));
        const right: i32 = @intFromFloat(std.math.clamp((state.loop_end - w.start) * pixels, 0, @as(f64, @floatFromInt(a.w))));
        g.rect(a.x + left, a.y, right - left, a.h, 0x49412a);
    }
    const stride: f64 = if (beat * pixels >= 9) 1 else if (beat * pixels >= 2) 4 else 16;
    const r = t.deck.ruler().?;
    var k = @ceil(r.beatAt(w.start * r.rate) / stride) * stride;
    while (true) : (k += stride) {
        const p = r.frameAt(k) / r.rate - w.start;
        if (p >= w.length) break;
        if (p >= 0) g.rect(a.x + @as(i32, @intFromFloat(p * pixels)), a.y, 1, a.h, if (@mod(k, 4) == 0) 0x394256 else style.raised);
    }
    var i: i32 = 0;
    while (i < a.w) : (i += 1) {
        const point: f64 = @floatFromInt(i);
        const peak = if (j.zoom[n]) s.peaks(@intFromFloat((w.start + point / pixels) * s.rate), @intFromFloat((w.start + (point + 1) / pixels) * s.rate)) else blk: {
            const lo: usize = @intCast(@divTrunc(i * bins, a.w));
            const hi: usize = @intCast(@divTrunc((i + 1) * bins, a.w));
            var p = view.peaks[lo];
            for (view.peaks[lo..hi]) |q| {
                p[0] = @min(p[0], q[0]);
                p[1] = @max(p[1], q[1]);
            }
            break :blk [2]f32{ @as(f32, @floatFromInt(p[0])) / 127, @as(f32, @floatFromInt(p[1])) / 127 };
        };
        const top = mid - @as(i32, @intFromFloat(half * peak[1]));
        const bottom = mid - @as(i32, @intFromFloat(half * peak[0]));
        g.rect(a.x + i, top, 1, bottom - top + 1, if (i < head) dim else shades[n]);
    }
    if (j.beats and stride == 1) {
        k = @ceil(r.beatAt(w.start * r.rate));
        while (true) : (k += 1) {
            const p = r.frameAt(k) / r.rate - w.start;
            if (p >= w.length) break;
            if (p < 0) continue;
            const x = a.x + @as(i32, @intFromFloat(p * pixels));
            const one = @mod(k, 4) == 0;
            const held = if (j.held) |h| h.number == n and h.beat == k else false;
            const color: u32 = if (held) style.bright else if (Decks.pinAt(&r, k) != null) style.cv else if (one) style.teal else style.dim;
            g.tint(x, a.y, 1, a.h, color, if (one or held) 200 else 90);
            // What the mouse can take hold of.
            for (0..4) |q| g.rect(x - 3 + @as(i32, @intCast(q)), a.y + @as(i32, @intCast(q)), 7 - 2 * @as(i32, @intCast(q)), 1, color);
            if (one and k >= 0 and pixels * beat > 14) {
                var num: [12]u8 = undefined;
                g.text(.small, x + 4, a.y + a.h - 11, color, style.print(&num, "{d}", .{@as(i64, @intFromFloat(k / 4)) + 1}));
            }
        }
    }
    for (t.pads, 0..) |v, index| if (v) |sec| {
        if (sec < w.start or sec >= w.start + w.length) continue;
        const x = a.x + @as(i32, @intFromFloat((sec - w.start) * pixels));
        g.rect(x, a.y, 1, a.h, style.cv);
        if (x < a.x + a.w - 10) {
            g.rect(x, a.y, 10, 12, style.cv);
            g.center(.small, x + 5, a.y + 6, style.back, "12345678"[index..][0..1], 0);
        }
    };
    g.rect(a.x + head, a.y, 2, a.h, style.bright);
}
fn controls(ui: *Ui, s: *const Session, a: Area, y: i32) void {
    const j = &ui.dj;
    const n = j.focus;
    const x = a.x + 12;
    const g = &ui.screen;
    const t = Decks.get(s, n);
    const cfg = if (t) |z| z.deck.settings else Tape.Deck.Settings{};
    const state = if (t) |z| z.deck.status() else Tape.Deck.Status{};
    var b: [64]u8 = undefined;
    const tint = shades[n];
    g.rect(a.x + 10, y, a.w - 20, 60, style.raised);
    if (j.beats) return beats(ui, s, a, y);
    g.text(.small, x + 6, y + 10, tint, style.print(&b, "{c}   HOT CUES", .{Decks.letters[n]}));
    const pad_w = std.math.clamp(@divTrunc(a.w - 550, 8), 21, 39);
    for (0..8) |i| ui.small(x + 86 + @as(i32, @intCast(i)) * pad_w, y + 5, pad_w - 3, 23, "12345678"[i..][0..1], tint, t != null and t.?.pads[i] != null, action(n, .pad(i)));
    var left = x + 91 + 8 * pad_w;
    for ([_]Op{ .back, .halve, .loop, .double, .ahead, .roll, .slip, .quantize, .phase, .lock }, [_][]const u8{ "<", "/2", "LOOP", "x2", ">", "ROLL", "SLIP", "SNAP", "PHASE", "KEY" }, [_]i32{ 24, 26, 63, 26, 24, 40, 39, 40, 44, 33 }) |op, label, width| {
        const name = if (op == .loop) style.print(&b, "LOOP {d}", .{j.span[n]}) else label;
        ui.small(left, y + 5, width, 23, name, if (op == .lock and state.fallback > 0) style.cv else tint, Decks.current(s, .{ .op = op, .number = n }) > 0.5, action(n, op));
        left += width + 3;
    }
    const second = y + 32;
    ui.small(x + 4, second, 75, 23, style.print(&b, "{d:.2} BPM", .{cfg.bpm}), tint, false, action(n, .bpm));
    ui.small(x + 82, second, 29, 23, "ONE", style.bright, false, action(n, .anchor));
    ui.small(x + 114, second, 37, 23, "GRID", style.cv, false, .{ .dj = .{ .beats = .show } });
    ui.small(x + 154, second, 51, 23, style.print(&b, "{d:.2}%", .{cfg.speed * 100}), style.audio, false, action(n, .speed));
    const width = @min(96, @divTrunc(a.w - 404 - 70, 4));
    // Which equalizer the three knobs after it turn.
    if (Decks.model(s, n)) |eq| {
        const at = eq.m.nearest(eq.index);
        ui.small(x + 209, second, 66, 23, if (at == 0) "Clean EQ" else eq.m.about.params[eq.index].labels.?[@intCast(at)], tint, at > 0, .{ .choice = .{ .setting = .{ .id = eq.m.id, .index = eq.index }, .by = 1 } });
    } else g.text(.small, x + 224, second + 6, style.off, "NO EQ");
    for ([_]Op{ .low, .mid, .high, .filter }, [_][]const u8{ "LOW", "MID", "HIGH", "FILTER" }, 0..) |op, label, i| {
        const p = x + 279 + @as(i32, @intCast(i)) * width;
        const v = if (t == null) 0.5 else Decks.current(s, .{ .op = op, .number = n });
        const amount: i32 = @intFromFloat(@round((v - 0.5) * 200));
        ui.small(p, second, width - 4, 23, style.print(&b, "{s} {d}", .{ label, amount }), style.bright, false, action(n, op));
        g.rect(p, second + 21, @intFromFloat(v * @as(f32, @floatFromInt(width - 4))), 2, tint);
    }
    left = x + 284 + 4 * width;
    ui.small(left, second, 58, 23, "LAUNCH", style.audio, false, action(n, .launch));
    ui.small(left + 61, second, 47, 23, "EJECT", style.dim, false, action(n, .eject));
    ui.small(left + 111, second, 53, 23, if (t == null) "+ STRIP" else "STRIP", tint, false, .{ .dj = .{ .add = n } });
    if (a.x + a.w - left > 294) g.text(.small, left + 180, second + 6, if (state.dropped > 0) style.red else style.dim, if (state.dropped > 0) "MISSED COMMAND" else if (state.touching) "VINYL" else if (state.rolling) "ROLL" else if (state.locked) "KEY LOCK" else if (state.playing) "PLAYING" else "STANDBY");
}
/// In place of the hot cues and the loops: what can be done with the beats of a deck.
fn beats(ui: *Ui, s: *const Session, a: Area, y: i32) void {
    const g = &ui.screen;
    const n = ui.dj.focus;
    const tint = shades[n];
    const x = a.x + 12;
    const t = Decks.get(s, n);
    const cfg = if (t) |z| z.deck.settings else Tape.Deck.Settings{};
    const pins = if (t) |z| if (z.deck.pins) |p| p.items.len else 0 else 0;
    var b: [80]u8 = undefined;
    const tools = [_]DJ.Tool{ .find, .onward, .straight, .earlier, .later, .half, .twice };
    const labels = [_][]const u8{ "AUTO WARP", "FROM HERE", "STRAIGHT", "< 5 ms", "5 ms >", "/2", "×2" };
    const says = [_]u32{ style.cv, style.cv, if (pins > 0) style.bright else style.dim, style.dim, style.dim, style.dim, style.dim };
    g.text(.small, x + 6, y + 10, tint, style.print(&b, "{c}   BEATS", .{Decks.letters[n]}));
    var left = x + 86;
    for (tools, labels, says, [_]i32{ 74, 74, 68, 54, 54, 32, 32 }) |tool, label, color, width| {
        ui.small(left, y + 5, width, 23, label, color, false, .{ .dj = .{ .beats = tool } });
        left += width + 4;
    }
    const second = y + 32;
    ui.small(x + 4, second, 75, 23, style.print(&b, "{d:.2} BPM", .{cfg.bpm}), tint, false, action(n, .bpm));
    ui.small(x + 82, second, 29, 23, "ONE", style.bright, false, action(n, .anchor));
    ui.small(x + 114, second, 37, 23, "GRID", style.cv, true, .{ .dj = .{ .beats = .show } });
    g.text(.small, x + 164, second + 7, style.dim, style.fit(if (pins > 0) style.print(&b, "{d} pins hold the beats. Drag one, or let go of it with a double click.", .{pins}) else "Steady. Drag a beat on the wave to where it belongs. ONE sets the first beat at the playhead.", style.small(a.w - 190)));
}
fn library(ui: *Ui, a: Area, y: i32) void {
    if (y >= a.y + a.h) return;
    const j = &ui.dj;
    const l = &j.library;
    const g = &ui.screen;
    const x = a.x + 12;
    var b: [180]u8 = undefined;
    const all = j.songs();
    const selected = l.get(j.selected);
    const end = a.x + a.w - 12;
    g.text(.small, x, y + 6, style.bright, style.print(&b, "LIBRARY  {d}", .{all.len}));
    ui.small(x + 96, y, 60, 23, "FOLDERS", style.teal, false, .{ .preferences = .{ .page = .dj } });
    const hint = if (a.w < 919) "Search" else "Search title, tag, BPM or key";
    const words = if (ui.typing == .dj_search) style.print(&b, "{s}_", .{ui.text.text()}) else if (j.query.len == 0) hint else j.query.text();
    ui.small(x + 160, y, a.w - 714, 23, words, if (j.query.len > 0 or ui.typing == .dj_search) style.bright else style.dim, false, .{ .dj = .search });
    ui.small(end - 527, y, 41, 23, "CLEAR", style.dim, false, .{ .dj = .clear });
    for (0..8) |i| {
        const k: u3 = @intCast(i);
        const at = end - 474 + @as(i32, @intCast(i)) * 28;
        ui.small(at, y, 25, 23, style.print(&b, "C{d}", .{i + 1}), if (l.rules[k].len > 0) style.cv else style.teal, j.crate == k, .{ .dj = .{ .crate = k } });
    }
    const pinned = j.crate != null and selected != null and selected.?.crates & (@as(u8, 1) << j.crate.?) != 0;
    ui.small(end - 245, y, 46, 23, if (pinned) "UNPIN" else "PIN", style.teal, pinned, .{ .dj = .pin });
    ui.small(end - 196, y, 61, 23, if (j.query.len == 0 and j.crate != null and l.rules[j.crate.?].len > 0) "NO RULE" else "SET RULE", style.cv, false, .{ .dj = .rule });
    ui.small(end - 132, y, 63, 23, "ANALYZE", style.audio, false, .{ .dj = .analyze });
    ui.small(end - 65, y, 65, 23, if (l.busy()) "WORKING" else if (l.dirty) "SAVE *" else "SAVE", style.teal, false, .{ .dj = .save });
    const line = y + 28;
    const bpm = x + @divTrunc(a.w * 37, 100);
    const key = bpm + 74;
    const stars = key + 86;
    const tags = stars + 64;
    const col = [_]i32{ x, bpm, key, stars };
    // The playlists, between the heading of the songs and that of the tempo.
    if (l.lists.items.len > 0 and bpm - x > 220) {
        ui.small(x + 76, line, 22, 19, "<", style.teal, false, .{ .dj = .list_back });
        const name = if (l.shown) |i| l.lists.items[i].name else "All songs";
        ui.small(x + 100, line, bpm - x - 134, 19, style.fit(name, style.small(bpm - x - 146)), if (l.shown != null) style.bright else style.dim, l.shown != null, .{ .dj = .list_all });
        ui.small(bpm - 32, line, 22, 19, ">", style.teal, false, .{ .dj = .list_on });
    }
    for (col, [_][]const u8{ "SONG", "BPM", "KEY", "RATING" }, [_]Library.Order{ .title, .bpm, .key, .rating }) |p, label, order| {
        g.text(.small, p + 4, line + 4, if (j.order == order) style.teal else style.dim, label);
        ui.hit(p, line, 68, 20, .{ .dj = .{ .order = if (j.order == order) .added else order } });
    }
    g.text(.small, tags, line + 4, style.dim, if (j.crate) |c| if (l.rules[c].len > 0) style.fit(l.rules[c], style.small(end - tags - 232)) else "TAGS" else "TAGS");
    ui.small(end - 227, line, 54, 19, "RATE +", style.cv, false, .{ .dj = .rate });
    ui.small(end - 170, line, 47, 19, "TAGS", style.dim, false, .{ .dj = .tags });
    ui.small(end - 120, line, 55, 19, "RELINK", style.audio, j.relink != 0, .{ .dj = .relink });
    ui.small(end - 62, line, 62, 19, "REMOVE", style.red, j.remove != 0, .{ .dj = .remove });
    const start = line + 23;
    j.visible = @max(1, @divTrunc(a.y + a.h - start, 23));
    j.top = std.math.clamp(j.top, 0, @max(0, @as(i32, @intCast(all.len)) - j.visible));
    if (all.len == 0) {
        g.center(.body, x + @divTrunc(a.w, 2), start + 15, style.dim, if (j.query.len > 0 or j.crate != null) "No songs match this crate and search." else if (l.busy()) "Looking for songs…" else "Choose FOLDERS to find your collection, or drop songs here.", 0);
        return;
    }
    for (all[@intCast(j.top)..@min(all.len, @as(usize, @intCast(j.top + j.visible)))], 0..) |id, i| {
        const song = l.get(id) orelse continue;
        const top = start + @as(i32, @intCast(i)) * 23;
        const lit = id == j.selected;
        g.rect(x, top, end - x, 22, if (lit) 0x223e43 else if (i % 2 == 0) style.panel else style.deep);
        g.text(.body, x + 5, top + 4, if (lit) style.teal else style.bright, style.fit(if (song.artist.len > 0) style.print(&b, "{s} – {s}", .{ song.artist, song.title() }) else song.title(), style.body(bpm - x - 15)));
        g.text(.small, bpm + 4, top + 5, style.bright, if (song.bpm == 0) "—" else style.print(&b, "{d:.2}{s}", .{ song.bpm, if (song.manual) "*" else "" }));
        g.text(.small, key + 4, top + 5, style.audio, style.print(&b, "{s}  {s}", .{ song.camelot, song.key }));
        g.text(.small, stars + 4, top + 5, style.cv, "*****"[0..song.rating]);
        const text = if (lit and ui.typing == .dj_tags) style.print(&b, "{s}_", .{ui.text.text()}) else song.tags;
        g.text(.small, tags, top + 5, style.dim, style.fit(text, style.small(end - tags - 70)));
        if (song.seconds > 0) g.text(.small, end - 50, top + 5, style.bright, time(&b, song.seconds));
        ui.hit(x, top, end - x, 22, .{ .dj = .{ .song = id } });
    }
}
