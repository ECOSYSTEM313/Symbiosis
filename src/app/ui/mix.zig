//! Selected strip, shared VCA masters, mix memories and the listening room.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Mix = Session.Mix;
const Module = @import("../../rack/module.zig");
const Strip = Module.Strip;
const Room = @import("../../rack/room.zig");
const Reading = Module.Analysis.Reading;
const panel = @import("panel.zig");
const style = @import("style.zig");
const print = style.print;
const Label = @import("../../rack/label.zig");
pub const Hardware = @import("hardware_stack.zig");

pub const Press = union(enum) {
    window,
    report,
    stack: Hardware.Press,
    page: Page,
    tone: u32,
    models: u32,
    equalizers: u32,
    model: u8,
    dismiss,
    insert: u32,
    step: struct { id: u32, by: i32 },
    inspect: u32,
    scroll: i32,
    send_bank: usize,
    store: usize,
    recall: usize,
    preview,
    keep,
    cancel,
    punch,
    write,
    slide: Slide,
    meter: bool,
    reset,
    reference,
    suggest,
    mono,
    mute,
    dim,
    talk,
    mic,
    pair: usize,
};
pub const Page = enum { tone, channel, stack, meters };
pub const Rack = struct { id: u32 = 0, first: i32 = 0 };
pub const Slide = enum { morph, volume, first, end };
page: Page = .tone,
route: ?Hardware.Picker = null,
picker: ?struct { id: u32, x: i32, y: i32, index: u16 = Strip.preamp } = null,
racks: [Session.max_strips + 1]Rack = @splat(.{}),
meter: bool = true,
reading: Reading = .{},
/// Goes up with every new reading, so that the detached desk sees it too.
heard: u32 = 0,
reference: ?Reading = null,
morph: f32 = 0,
first: f32 = 0,
end: f32 = 1,
/// In the detached desk, track selection follows a channel through reorders
/// without moving the editor's selection.
selected: u32 = 0,
scroll: i32 = 0,
send_bank: usize = 0,
editing: bool = false,
talking: bool = false,

// The grid and the Mix tab share a page. A detached mixer has its own Ui.
pub const send_rows = 4;
pub const send_letters = "ABCDEFGHIJKLMNOP";
pub const send_ranges = [Module.sends / send_rows][]const u8{ "A–D", "E–H", "I–L", "M–P" };

pub fn firstSend(desk: *const @This()) usize {
    return desk.send_bank * send_rows;
}

pub fn sendSelector(ui: *Ui, x: i32, y: i32, w: i32) void {
    const bank = ui.mix.send_bank;
    const prev = (bank + send_ranges.len - 1) % send_ranges.len;
    const next = (bank + 1) % send_ranges.len;
    var buf: [16]u8 = undefined;
    ui.small(x, y, 20, 21, "←", style.audio, false, .{ .mix = .{ .send_bank = prev } });
    ui.small(x + 22, y, w - 22, 21, print(&buf, "SENDS {s} →", .{send_ranges[bank]}), style.audio, false, .{ .mix = .{ .send_bank = next } });
}

pub fn tick(ui: *Ui, s: *Session) bool {
    const a = s.out.state.out.analysis;
    const visible = ui.tab == .mix and ui.low;
    if (visible) a.enabled.store(true, .monotonic);
    if (a.readings.take()) |r| {
        ui.mix.reading = r.*;
        ui.mix.heard +%= 1;
        return visible;
    }
    return false;
}
fn pairCount(ui: *const Ui) usize {
    return if (ui.interface) |x| x.pairs() else 0;
}
fn mainPair(ui: *const Ui) usize {
    const x = ui.interface orelse return 0;
    return if (x.wish.main < x.pairs()) x.wish.main else 0;
}
fn reserved(ui: *const Ui, pair: usize) bool {
    return if (ui.interface) |x| x.reserved(pair) else false;
}
fn usable(ui: *const Ui, pair: u8) bool {
    return pair < pairCount(ui) and pair != mainPair(ui) and !reserved(ui, pair);
}
fn suggestion(desk: *const @This(), s: *const Session) ?i32 {
    const target = if (desk.reference) |ref| ref.integrated else -14;
    const gain = desk.reading.advice(target) orelse return null;
    const i = Strip.output_trim;
    const spec = s.out.about.params[i];
    const current = s.out.nearest(i);
    return std.math.clamp(@as(i32, @intFromFloat(@floor(gain * 10))), spec.min - current, spec.max - current);
}
pub fn press(ui: *Ui, s: *Session, p: Press, x: i32, y: i32, twice: bool) void {
    const r = &s.engine.room;
    const desk = &ui.mix;
    if (p != .stack) desk.route = null;
    switch (p) {
        .stack => |what| Hardware.press(ui, s, what),
        .report => {
            if (desk.reading.integrated <= -70) {
                ui.status = "Play the mix first to collect measurements for the report.";
            } else ui.wants = .mix_report;
        },
        .window => if (!ui.navigationBlocked()) {
            ui.wants = .{ .menu = &@import("../menus.zig").mixer_window };
        },
        .page => |page| desk.page = page,
        .tone => |id| {
            desk.selected = id;
            desk.page = .tone;
        },
        .models, .equalizers => |id| {
            desk.picker = .{ .id = id, .x = x, .y = y, .index = if (p == .models) Strip.preamp else Strip.eq_model };
            desk.selected = id;
            desk.page = .tone;
        },
        .dismiss => desk.picker = null,
        .model => |value| {
            const picker = desk.picker orelse return;
            desk.picker = null;
            const m = s.patch.find(picker.id) orelse return;
            if (m.kind != .channel or value >= Strip.params[picker.index].labels.?.len) return;
            const k = Session.Hands.Knob{ .id = m.id, .index = picker.index };
            Session.Hands.pick(s, k, value);
            ui.owns(s, k);
        },
        .insert => |id| {
            const m = s.patch.find(id) orelse return;
            if (m.effect() or m.kind == .plugin) ui.asked = id;
        },
        .step => |step| {
            for (&desk.racks) |*row| if (row.id == step.id) {
                row.first = @max(0, row.first +| step.by);
                break;
            };
        },
        .inspect => |id| {
            desk.selected = id;
            desk.page = .tone;
        },
        .scroll => |at| desk.scroll = at,
        .send_bank => |bank| desk.send_bank = bank % send_ranges.len,
        .store => |slot| {
            ui.say(Mix.capture(s, slot));
            if (ui.status.len == 0) ui.status = "Stored the channel, master and native effect controls as heard.";
        },
        .recall => |slot| {
            Mix.audition(s, slot, slot, 0) catch {
                ui.status = "Store a mix here first.";
                return;
            };
            if (slot < 2) desk.morph = @floatFromInt(slot);
            ui.status = "Auditioning this mix. KEEP sets the controls. CANCEL restores the previous mix.";
        },
        .preview => if (!s.mix.preview) Mix.begin(s),
        .keep, .cancel => Mix.finish(s, p == .keep),
        .punch => {
            const n = if (s.opened()) |c| c.length() else 0;
            const length: f32 = @floatFromInt(n);
            const first: u32 = @intFromFloat(@round(length * desk.first));
            const end: u32 = @intFromFloat(@round(length * desk.end));
            Mix.punch(s, first, end) catch |e| {
                ui.status = switch (e) {
                    error.Full => "No room for all these lanes. The clip is unchanged.",
                    error.NoChanges => "Preview a control on the open track first.",
                    else => "Open a clip and start a preview before punching.",
                };
                return;
            };
            ui.status = "Wrote the open track's preview into the clip. Other tracks returned to their previous settings.";
        },
        .write => {
            if (!Session.Hands.writeAll(s)) ui.status = if (s.time.write_song) "Choose LATCH and play the song to write existing lanes on this track." else "Choose LATCH and play a clip with automation to write its lanes from here.";
        },
        .slide => |what| {
            const start = switch (what) {
                .morph => desk.morph,
                .first => desk.first,
                .end => desk.end,
                .volume => 1 + @as(f32, @floatFromInt(r.level.load(.monotonic))) / 60,
            };
            ui.turn(.{ .mix = what }, start, x, y, 180);
            if (twice) move(ui, s, what, if (what == .volume or what == .end) 1 else 0);
        },
        .meter => |v| desk.meter = v,
        .reset => {
            desk.reading = .{};
            s.out.state.out.analysis.reset.store(true, .release);
        },
        .suggest => {
            if (s.mix.preview) {
                ui.status = "Keep or cancel the current preview first.";
                return;
            }
            const delta = desk.suggestion(s) orelse return;
            Mix.begin(s);
            const i = Strip.output_trim;
            s.out.rides[i].preview.store(s.out.nearest(i) + delta, .release);
            desk.reading = .{};
            s.out.state.out.analysis.reset.store(true, .release);
            ui.status = "Auditioning master trim. Listen through the loudest section before choosing KEEP or CANCEL.";
        },
        .reference => {
            if (desk.reference != null) desk.reference = null else if (desk.reading.integrated > -70) {
                desk.reference = desk.reading;
                desk.reading = .{};
                s.out.state.out.analysis.reset.store(true, .release);
            } else ui.status = "Play the reference through the master until the integrated reading settles.";
        },
        .mono, .dim, .mute => {
            const flag = switch (p) {
                .mono => &r.mono,
                .dim => &r.dim,
                else => &r.mute,
            };
            flag.store(!flag.load(.monotonic), .monotonic);
        },
        .talk => {
            for (&r.pairs) |*pair| if (usable(ui, pair.load(.monotonic))) {
                r.talk.store(true, .release);
                return;
            };
            ui.status = "Choose a separate output pair for a cue mix first.";
        },
        .mic => r.mic.store(@intCast((@as(usize, r.mic.load(.monotonic)) + 1) % @max(1, s.inputs)), .monotonic),
        .pair => |k| {
            const pair = &r.pairs[k];
            const old = pair.load(.monotonic);
            var next: usize = if (old == Room.off) 0 else @as(usize, old) + 1;
            while (next < pairCount(ui) and (reserved(ui, next) or next == mainPair(ui) or next == r.pairs[1 - k].load(.monotonic))) next += 1;
            pair.store(if (next < pairCount(ui)) @intCast(next) else Room.off, .monotonic);
            if (pairCount(ui) < 2) ui.status = "Choose an interface with another output pair in AUDIO for separate headphones.";
        },
    }
}
pub fn move(ui: *Ui, s: *Session, what: Slide, share: f32) void {
    const d = &ui.mix;
    switch (what) {
        .volume => s.engine.room.level.store(@intFromFloat(@round((share - 1) * 60)), .monotonic),
        .morph => {
            Mix.audition(s, 0, 1, share) catch {
                ui.status = "Store both A and B to blend them.";
                return;
            };
            d.morph = share;
        },
        .first => d.first = @min(d.end - 0.01, share),
        .end => d.end = @max(d.first + 0.01, share),
    }
}

pub const Column = struct {
    ui: *Ui,
    s: *const Session,
    x: i32,
    y: i32,
    w: i32,
    fn button(c: Column, dx: i32, dy: i32, w: i32, name: []const u8, ink: u32, on: bool, p: Press) void {
        c.ui.small(c.x + dx, c.y + dy, w, 21, name, ink, on, .{ .mix = p });
    }
    fn text(c: Column, dx: i32, dy: i32, name: []const u8, ink: u32) void {
        c.ui.screen.text(.small, c.x + dx, c.y + dy, ink, name);
    }
    pub fn field(c: Column, dx: i32, dy: i32, w: i32, name: []const u8, value: []const u8, share: f32, ink: u32, action: Ui.Action) void {
        const g = &c.ui.screen;
        const x = c.x + dx;
        const y = c.y + dy;
        g.rect(x, y, w, 22, style.deep);
        g.rect(x, y + 20, @intFromFloat(@round(@as(f32, @floatFromInt(w)) * share)), 2, ink);
        c.text(dx + 5, dy + 5, name, style.dim);
        g.text(.small, x + w - 5 - @import("../screen.zig").measure(.small, value, 0), y + 5, style.bright, value);
        c.ui.hit(x, y, w, 22, action);
    }
    pub fn param(c: Column, m: *Module, i: usize, dx: i32, dy: i32, w: i32, name: []const u8, ink: u32) void {
        const k = Ui.Setting{ .id = m.id, .index = i };
        var buf: [16]u8 = undefined;
        const v = m.heard(i);
        const label = if (m.fades(i)) if (v <= 0) "-inf" else print(&buf, "{d:.1} dB", .{@import("fx").dsp.decibels(v * 0.01)}) else panel.valueOf(m, i, &buf);
        c.field(dx, dy, w, name, label, m.shareAt(i, v), ink, .{ .knob = k });
        panel.dot(c.ui, c.s, m, i, c.x + dx + w - 4, c.y + dy + 2);
    }
    pub fn toggle(c: Column, m: *Module, i: usize, dx: i32, dy: i32, w: i32, label: []const u8, ink: u32) void {
        c.ui.small(c.x + dx, c.y + dy, w, 21, label, ink, m.nearest(i) != 0, .{ .choice = .{ .setting = .{ .id = m.id, .index = i }, .by = 1 } });
    }
    pub fn send(c: Column, m: *Module, i: usize, dy: i32, w: i32) void {
        const tap = Strip.tapIndex(i);
        c.param(m, Strip.sendIndex(i), 0, dy, w - 40, send_letters[i..][0..1], style.audio);
        c.toggle(m, tap, w - 36, dy, 36, if (m.nearest(tap) != 0) "PRE" else "POST", style.audio);
    }
};
pub fn channel(c: Column, s: *const Session, i: usize, desk: bool) void {
    const track = &s.strips.items[i];
    const m = track.channel;
    const ink = Ui.grid.colorAt(s, i);
    var buf: [Label.room + 8]u8 = undefined;
    const arrow: i32 = if (track.sort() == .midi) 23 else 0;
    if (arrow != 0) Hardware.arrow(c.ui, s, i, c.x, c.y - 2, ink, desk);
    c.text(arrow, 3, style.fit(s.title(i, &buf), style.small(c.w - 120 - arrow)), ink);
    if (track.sort().plays()) {
        const mode = track.mode;
        c.ui.small(c.x + c.w - 114, c.y, 54, 21, Ui.Map.modes[@backingInt(mode)], if (mode.writes()) style.red else style.dim, mode.writes(), .{ .next_mode = i });
    }
    c.toggle(m, 2, c.w - 56, 0, 26, "M", style.red);
    c.toggle(m, 3, c.w - 26, 0, 26, "S", style.cv);
    const half = @divTrunc(c.w - 6, 2);
    c.param(m, 0, 0, 27, half, "LEVEL", ink);
    c.param(m, 1, half + 6, 27, half, "PAN", ink);
    c.param(m, Strip.trim, 0, 54, half, "TRIM dB", ink);
    c.param(m, Strip.width, half + 6, 54, half, "WIDTH", ink);
    c.param(m, Strip.offset, 0, 81, half, "OFFSET dB", ink);
    c.toggle(m, Strip.format, half + 6, 81, half, if (m.nearest(Strip.format) == 0) "STEREO" else "MONO", ink);
    c.toggle(m, Strip.polarity, 0, 108, half, "INVERT", ink);
    c.toggle(m, Strip.safe, half + 6, 108, half, "SOLO SAFE", style.cv);
    if (!desk and c.ui.mix.page == .stack and track.sort() == .midi) {
        c.text(0, 141, style.fit(print(&buf, "MAIN   {s}", .{Hardware.instrument(s, i)}), style.small(c.w)), ink);
        if (s.mix.preview) {
            c.button(0, 161, half, "KEEP MIX", style.teal, false, .keep);
            c.button(half + 6, 161, half, "CANCEL", style.cv, false, .cancel);
        } else c.button(0, 161, c.w, "CLOSE HARDWARE STACK", style.dim, false, .{ .stack = .{ .id = track.module.id, .what = .grid } });
        return;
    }
    c.text(0, 141, "VCA MEMBERSHIP", style.dim);
    const q = @divTrunc(c.w + 4, 4);
    for (0..4) |k| c.toggle(m, Strip.vca + k, @as(i32, @intCast(k)) * q, 161, q - 4, print(&buf, "VCA {d}", .{k + 1}), style.teal);
}
pub fn routed(s: *const Session, m: *const Module) [Module.sends]bool {
    var connected: [Module.sends]bool = @splat(false);
    for (s.patch.cables.items) |wire| if (!wire.muted and wire.from == m.id and wire.output > 0 and wire.output <= Module.sends) {
        connected[wire.output - 1] = true;
    };
    return connected;
}
pub fn returnSlots(s: *const Session) [Module.sends]bool {
    var returns: [Module.sends]bool = @splat(false);
    for (s.strips.items) |*strip| if (strip.sort() == .back) {
        returns[strip.send] = true;
    };
    return returns;
}
fn sends(c: Column, s: *const Session) void {
    const m = s.strip().channel;
    const half = @divTrunc(c.w - 6, 2);
    sendSelector(c.ui, c.x, c.y, half);
    c.text(half + 6, 3, "VCA MASTERS", style.teal);
    var buf: [20]u8 = undefined;
    const connected = routed(s, m);
    const returns = returnSlots(s);
    const next = std.mem.findScalar(bool, &returns, false);
    for (0..send_rows) |i| {
        const y = 27 + @as(i32, @intCast(i)) * 27;
        const slot = c.ui.mix.firstSend() + i;
        const letter = send_letters[slot..][0..1];
        if (connected[slot]) {
            c.send(m, slot, y, half);
        } else if (next == slot and s.strip().sort() != .back) {
            c.ui.small(c.x, c.y + y, half, 21, print(&buf, "+ RETURN {s}", .{letter}), style.dim, false, .{ .add_track = .back });
        } else c.text(5, y + 5, print(&buf, "{s}   —", .{letter}), style.off);
        c.param(s.out, i + 1, half + 6, y, half, print(&buf, "{d} dB", .{i + 1}), style.teal);
    }
    c.text(0, 141, "HEADPHONES  /  PRE-FADER", style.dim);
    c.param(m, Strip.cue, 0, 161, half, "CUE 1", style.audio);
    c.param(m, Strip.cue + 1, half + 6, 161, half, "CUE 2", style.audio);
}
fn memories(c: Column, s: *const Session) void {
    const d = &c.ui.mix;
    const live = s.mix.preview;
    c.text(0, 3, "MIX SCENES", style.bright);
    c.button(c.w - 86, 0, 86, "PREVIEW", style.cv, live, .preview);
    const q = @divTrunc(c.w + 4, 3);
    var buf: [24]u8 = undefined;
    for (s.mix.scenes, 0..) |scene, k| {
        const dx = @as(i32, @intCast(k)) * q;
        const letter = "ABC"[k..][0..1];
        c.button(dx, 27, q - 4, print(&buf, "STORE {s}", .{letter}), style.dim, false, .{ .store = k });
        c.button(dx, 52, q - 4, print(&buf, "HEAR {s}", .{letter}), if (scene.items.len > 0) style.audio else style.off, false, .{ .recall = k });
    }
    c.field(0, 78, c.w, "A   /   B", print(&buf, "{d:.0}%", .{d.morph * 100}), d.morph, style.audio, .{ .mix = .{ .slide = .morph } });
    c.button(0, 105, q - 4, "KEEP", if (live) style.teal else style.off, false, .keep);
    c.button(q, 105, q - 4, "CANCEL", if (live) style.cv else style.off, false, .cancel);
    c.button(q * 2, 105, q - 4, "WRITE", style.red, s.hands.writing(), .write);
    const half = @divTrunc(c.w - 6, 2);
    c.field(0, 133, half, "FROM", print(&buf, "{d:.0}%", .{d.first * 100}), d.first, style.cv, .{ .mix = .{ .slide = .first } });
    c.field(half + 6, 133, half, "TO", print(&buf, "{d:.0}%", .{d.end * 100}), d.end, style.cv, .{ .mix = .{ .slide = .end } });
    c.button(0, 161, c.w, "PUNCH INTO OPEN CLIP", if (live) style.red else style.off, false, .punch);
}
pub fn control(c: Column, s: *const Session) void {
    const r = &s.engine.room;
    var buf: [52]u8 = undefined;
    const q = @divTrunc(c.w + 4, 3);
    const level = r.level.load(.monotonic);
    c.field(0, 27, c.w, "MONITOR", print(&buf, "{d} dB", .{level}), 1 + @as(f32, @floatFromInt(level)) / 60, style.teal, .{ .mix = .{ .slide = .volume } });
    c.button(0, 54, q - 4, "MONO", style.teal, r.mono.load(.monotonic), .mono);
    c.button(q, 54, q - 4, "DIM -20", style.cv, r.dim.load(.monotonic), .dim);
    c.button(2 * q, 54, q - 4, "CUT", style.red, r.mute.load(.monotonic), .mute);
    for (&r.pairs, 0..) |*p, i| {
        const pair = p.load(.monotonic);
        c.button(0, 81 + @as(i32, @intCast(i)) * 27, c.w, print(&buf, "CUE {d}    {s}", .{ i + 1, if (pair == Room.off) "OFF" else Module.pair_names[pair] }), if (usable(c.ui, pair)) style.audio else if (pair == Room.off) style.dim else style.red, false, .{ .pair = i });
    }
    c.text(0, 141, "TALKBACK TO CUES", style.dim);
    c.button(0, 161, q - 4, print(&buf, "IN {d}", .{@as(usize, r.mic.load(.monotonic)) + 1}), style.bright, false, .mic);
    c.button(q, 161, c.w - q, "HOLD TO TALK", style.red, r.talk.load(.monotonic), .talk);
}
pub fn meters(c: Column) void {
    const d = &c.ui.mix;
    const r = d.reading;
    var buf: [80]u8 = undefined;
    for ([_][]const u8{ "INT LUFS", "SHORT", "MOMENT" }, [_]f32{ r.integrated, r.short, r.momentary }, 0..) |name, v, i| {
        const width = @divTrunc(c.w, 3);
        const left = @as(i32, @intCast(i)) * width;
        c.text(left, 28, name, style.dim);
        c.text(left, 43, if (v <= -100) "--" else print(&buf, "{d:.1}", .{v}), style.bright);
        c.ui.screen.rect(c.x + left, c.y + 58, width - 6, 2, style.edge);
        c.ui.screen.rect(c.x + left, c.y + 58, @intFromFloat(std.math.clamp((v + 48) / 48, 0, 1) * @as(f32, @floatFromInt(width - 6))), 2, style.teal);
    }
    c.text(0, 66, print(&buf, "TP {d:.1} dBTP    LRA {d:.1} LU", .{ r.peak, r.range }), if (r.peak > -1) style.red else style.teal);
    c.text(0, 84, print(&buf, "CORR {d:.2}      CREST {d:.1} dB", .{ r.correlation, r.crest }), if (r.correlation < 0) style.cv else style.bright);
    const target = if (d.reference) |ref| ref.integrated else -14;
    var bands = r.bands;
    if (d.reference) |ref| for (&bands, ref.bands) |*v, b| {
        v.* -= b;
    };
    c.text(0, 103, print(&buf, "{s} {d:.0} / {d:.0} / {d:.0} dB", .{ if (d.reference != null) "L/M/H DIFF" else "L/M/H", bands[0], bands[1], bands[2] }), style.dim);
    const half = @divTrunc(c.w - 6, 2);
    c.param(c.s.out, Strip.output_trim, 0, 127, half, "TRIM dB", style.teal);
    if (d.suggestion(c.s)) |db| c.button(half + 6, 127, half, print(&buf, "TRY {d:.1} dB", .{@as(f32, @floatFromInt(db)) / 10}), if (c.s.mix.preview) style.off else style.cv, false, .suggest) else c.text(half + 6, 132, "PLAY TO MEASURE", style.dim);
    c.button(0, 161, c.w - 71, if (d.reference != null) print(&buf, "CLEAR REF {d:.1} LUFS", .{target}) else "SET REF  /  GOAL -14", style.audio, d.reference != null, .reference);
    c.button(c.w - 65, 161, 65, "RESET", style.dim, false, .reset);
}
pub fn draw(ui: *Ui, s: *const Session) void {
    if (ui.versus.open) return Ui.Versus.draw(ui, s);
    const d = ui.areas().detail;
    const stride = @divTrunc(d.w - 12, 4);
    const y = d.y + 36;
    for (0..4) |i| {
        const x = 14 + @as(i32, @intCast(i)) * stride;
        const c = Column{ .ui = ui, .s = s, .x = x, .y = y, .w = stride - 16 };
        if (i > 0) ui.screen.rect(x - 8, y, 1, 184, style.edge);
        switch (i) {
            0 => {
                channel(c, s, s.open.strip, false);
                if (ui.mix.page == .stack and s.strip().sort() == .midi) return Hardware.gridCards(c, stride);
            },
            1 => sends(c, s),
            2 => memories(c, s),
            else => {
                const third = @divTrunc(c.w - 12, 3);
                c.button(0, 0, third, "MASTER", style.teal, ui.mix.meter, .{ .meter = true });
                c.button(third + 6, 0, third, "ROOM", style.audio, !ui.mix.meter, .{ .meter = false });
                ui.small(c.x + 2 * (third + 6), c.y, c.w - 2 * (third + 6), 21, "REFERENCE", style.audio, Ui.Versus.other(s), .{ .versus = .show });
                if (ui.mix.meter) meters(c) else control(c, s);
            },
        }
    }
}
