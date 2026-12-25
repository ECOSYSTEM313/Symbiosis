//! The open clip: the notes that a MIDI clip plays, or the sound of an audio
//! clip with the knobs that fit it to the song. The piano roll is in `notes.zig`.
const std = @import("std");
const chrono = @import("clip");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Recorder = @import("../recorder.zig");
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const grid = @import("grid.zig");
const notes = @import("notes.zig");
const tracker = @import("tracker.zig");
const editor = @import("curve.zig");
const Automation = @import("automation.zig");
const takes = @import("takes.zig");
const pins = @import("pins.zig");
const Tape = Module.Tape;
const Area = style.Area;

const top = 28;
/// The knobs of an audio clip stand beside its picture, and so does the list of
/// what can be automated.
pub const side = 224;

/// What can be turned on an audio clip. The tempo is that of the chosen take, and
/// the last one is how long two takes sound together where one takes over.
pub const Handle = enum { tempo, gain, transpose, cents, fade };
pub const handles = std.enums.EnumArray(Handle, Module.Param).init(.{
    .tempo = .{ .name = "BPM", .min = 2000, .max = 40000, .initial = 12000, .log = true, .digits = 2 },
    .gain = .{ .name = "GAIN DB", .min = -70, .max = 24, .initial = 0 },
    .transpose = .{ .name = "TRANSP", .min = -48, .max = 48, .initial = 0 },
    .cents = .{ .name = "CENTS", .min = -50, .max = 50, .initial = 0 },
    .fade = .{ .name = "FADE MS", .min = 1, .max = Tape.Comp.longest, .initial = 10, .log = true },
});
pub fn valueOf(c: *const Tape.Clip, h: Handle) i32 {
    return switch (h) {
        .tempo => @intCast(c.comp.open().tempo),
        .fade => c.comp.fade,
        inline else => |x| @field(c, @tagName(x)),
    };
}
pub fn set(s: *Session, h: Handle, v: i32) void {
    const c = s.sound() orelse return;
    const spec = handles.getPtrConst(h);
    const x = std.math.clamp(v, spec.min, spec.max);
    if (x == valueOf(c, h)) return;
    switch (h) {
        .tempo => c.comp.takes[c.comp.chosen].tempo = @intCast(x),
        .fade => c.comp.fade = @intCast(x),
        inline else => |k| @field(c, @tagName(k)) = x,
    }
    // Everything else makes playback look at the sound anew.
    if (h != .gain and h != .fade) c.version +%= 1;
    s.commit();
}
const warps = [_][]const u8{ "Off", "Re-pitch", "Beats", "Tones", "Texture" };
comptime {
    std.debug.assert(warps.len == std.enums.values(Tape.Warp).len);
}
pub fn nextWarp(s: *Session, by: i32) void {
    const c = s.sound() orelse return;
    c.warp = @fromBackingInt(@intCast(@mod(@as(i32, @backingInt(c.warp)) + by, @as(i32, warps.len))));
    c.version +%= 1;
    s.commit();
}
pub const Switch = enum { loop, reverse };
pub fn flip(s: *Session, what: Switch) void {
    const c = s.sound() orelse return;
    switch (what) {
        .loop => c.loop = !c.loop,
        .reverse => c.reverse = !c.reverse,
    }
    c.version +%= 1;
    s.commit();
}
/// Makes an audio clip as long as its sound.
pub fn fill(s: *Session) void {
    const c = s.sound() orelse return;
    s.setLength(@intFromFloat(@min(Tape.Clip.max_steps, @max(1, @round(c.whole(c.comp.open(), tempoOf(s)))))));
}
/// Moves the place where the clip begins in the chosen take.
pub fn slip(s: *Session, to: i64) void {
    const c = s.sound() orelse return;
    const x = &c.comp.takes[c.comp.chosen];
    const y = x.sound orelse return;
    // Which place its last frame has.
    const end: i64 = @intFromFloat(@min(std.math.maxInt(u32), @max(0, Tape.Pins.placeOf(x.list(), @floatFromInt(y.frames.len -| 1)))));
    const from: u32 = @intCast(std.math.clamp(to, 0, end));
    if (from == x.from) return;
    x.from = from;
    c.version +%= 1;
    s.commit();
}
pub fn tempoOf(s: *const Session) f64 {
    return if (s.time.open) |id| Session.Timeline.speedOf(s, id) else s.engine.speed();
}
pub fn steps(s: *const Session) i32 {
    return if (s.opened()) |x| x.steps() else 16;
}
/// Sixteenths in sight: the clip and a little room to make it longer.
pub fn span(s: *const Session) i32 {
    const n = steps(s);
    return @divTrunc(n + @divTrunc(n, 8) + 16, 16) * 16;
}
/// Where the notes or the sound are.
pub fn roll(ui: *const Ui, s: *const Session) Area {
    const d = ui.areas().detail;
    const left: i32 = if (takes.shows(ui, s)) side + takes.heads else if (s.sound() != null or Automation.shows(ui, s)) side else if (rolls(ui, s)) notes.keys_w + 8 else 16;
    const y = d.y + top + 30 + 20;
    return .{ .x = d.x + left, .y = y, .w = d.w - left - 16, .h = d.y + d.h - y - 8 };
}
/// Whether the open clip is shown as a piano roll.
pub fn rolls(ui: *const Ui, s: *const Session) bool {
    return ui.roll.on and !ui.tracker.on and !ui.auto.on and s.slot() != null;
}
/// Which part of a clip is in sight. A clip is seen whole when it opens.
pub const Sight = struct { id: u32 = 0, zoom: f64 = 1, from: f64 = 0 };
/// Where time is in the picture, in device pixels.
pub const Scale = struct {
    left: f64,
    per: f64,
    pub fn x(k: Scale, tick: f64) i32 {
        return @intFromFloat(@round(k.left + tick * k.per));
    }
    pub fn tickAt(k: Scale, point: i32) f64 {
        return (@as(f64, @floatFromInt(point)) * 2 - k.left) / k.per;
    }
};
pub fn scale(ui: *const Ui, s: *const Session) Scale {
    // It stays while the mouse changes the length.
    if (ui.drag == .length) return ui.drag.length;
    const r = roll(ui, s);
    const per = @as(f64, @floatFromInt(r.w * 2)) / (seen(ui, s) * Track.ticks_per_step);
    return .{ .left = @as(f64, @floatFromInt(r.x * 2)) - ui.sight.from * Track.ticks_per_step * per, .per = per };
}
/// Sixteenths in sight.
fn seen(ui: *const Ui, s: *const Session) f64 {
    return @as(f64, @floatFromInt(span(s))) / ui.sight.zoom;
}
/// In sixteenths.
pub fn scroll(ui: *Ui, s: *const Session, by: f64) void {
    ui.sight.from = std.math.clamp(ui.sight.from + by, 0, @as(f64, @floatFromInt(span(s))) - seen(ui, s));
}
/// The time under the mouse stays where it is.
pub fn zoom(ui: *Ui, s: *const Session, x: i32, by: f64) void {
    const r = roll(ui, s);
    const at = std.math.clamp(x, r.x, r.x + r.w);
    const tick = scale(ui, s).tickAt(at);
    ui.sight.zoom = std.math.clamp(ui.sight.zoom * by, 1, @max(1, @as(f64, @floatFromInt(span(s))) / 4));
    scroll(ui, s, (tick - scale(ui, s).tickAt(at)) / Track.ticks_per_step);
}
pub fn wheel(ui: *Ui, s: *const Session, dx: i32, dy: i32) void {
    if (@abs(dx) > @abs(dy)) return scroll(ui, s, @as(f64, @floatFromInt(dx)) * 2 / scale(ui, s).per / Track.ticks_per_step);
    // Drawing brings back what went too far.
    if (takes.shows(ui, s)) ui.stack.under += dy;
    if (!rolls(ui, s)) return;
    ui.turned += dy;
    const keys = @divTrunc(ui.turned, notes.row);
    ui.turned -= keys * notes.row;
    notes.scroll(ui, s, -keys);
}
/// Frames of the sound behind one point of the picture.
pub fn framesPer(ui: *const Ui, s: *const Session) f64 {
    const c = s.sound() orelse return 0;
    return 2 / scale(ui, s).per * c.pace(c.comp.open(), tempoOf(s));
}
/// How often the clip has gone around.
pub fn passOf(s: *const Session, c: *const Track.Clip) i64 {
    const at = s.where() orelse return 0;
    return @intFromFloat(@floor(at / @as(f64, @floatFromInt(c.length()))));
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const d = ui.areas().detail;
    Automation.follow(ui, s);
    const id = if (s.opened()) |c| c.id() else 0;
    if (ui.sight.id != id) {
        ui.sight = .{ .id = id };
        notes.center(ui, s);
    }
    scroll(ui, s, 0);
    if (rolls(ui, s)) notes.scroll(ui, s, 0);
    const r = roll(ui, s);
    var buf: [96]u8 = undefined;
    const x = d.x + 16;
    const y = d.y + top;
    g.rect(d.x, y - 2, d.w, d.h - top + 2, style.back);
    const entry = s.opened() orelse {
        g.rect(r.x, r.y, r.w, r.h, style.deep);
        const mid = r.x + @divTrunc(r.w, 2);
        const lined = s.time.front;
        switch (s.strip().sort()) {
            .midi => {
                ui.button(x, y, 110, "+ NEW CLIP", style.teal, false, .new_clip);
                g.center(.body, mid, r.y + @divTrunc(r.h, 2), style.dim, if (lined) "Click a clip of the timeline to see it here, or double-click an empty place for a new one." else "This place is empty. Double-click it in the grid for a new clip.", 0);
            },
            .audio => {
                ui.button(x, y, 118, "OPEN A SOUND", style.audio, false, .open_sound);
                const runs = Session.Trail.coming(s, s.open.strip, 0) != null;
                ui.button(x + 126, y, 82, if (runs) "● END" else "● RECORD", style.red, runs, .record);
                ui.button(x + 214, y, 24, "←", style.dim, false, .{ .source = .{ .strip = s.open.strip, .by = -1 } });
                var name: [@import("../../rack/label.zig").room + 8]u8 = undefined;
                g.center(.body, x + 311, y + 13, style.bright, style.fit(style.print(&buf, "from {s}", .{Recorder.sourceName(s, s.open.strip, &name)}), style.body(138)), 0);
                ui.button(x + 384, y, 24, "→", style.dim, false, .{ .source = .{ .strip = s.open.strip, .by = 1 } });
                if (!lined) ui.hit(r.x, r.y, r.w, r.h, .{ .cell = s.open });
                g.center(.body, mid, r.y + @divTrunc(r.h, 2), style.dim, if (lined) "Click a clip of the timeline to see it here, drop a sound onto its track, or record one." else "Drop a sound here, from the browser or the Finder, or record one.", 0);
            },
            .back => g.center(.body, mid, r.y + @divTrunc(r.h, 2), style.dim, "A return plays what the other tracks send to it.", 0),
            .group => g.center(.body, mid, r.y + @divTrunc(r.h, 2), style.dim, if (s.time.front) "A group has no clips of its own. The bars at the top of its line move those of its tracks, all at once." else "A group has no clips of its own. ▶ at its left launches those of its tracks.", 0),
        }
        return;
    };
    const color = grid.colorAt(s, s.open.strip);
    if (entry.recording()) {
        const c = &entry.body.sound;
        const live = &c.comp.first().?.live;
        const ends = live.enough.load(.monotonic) or s.strip().launched != s.open.scene;
        ui.button(x, y, 62, if (ends) "ENDS" else "● END", style.red, !ends, .{ .launch = s.open });
        ui.button(x + 98, y, 66, "DELETE", style.dim, false, .delete);
        var name: [@import("../../rack/label.zig").room + 8]u8 = undefined;
        g.text(.body, x + 180, y + 7, style.bright, style.print(&buf, "Records from {s}. {s}", .{ Recorder.sourceName(s, s.open.strip, &name), if (live.heard.load(.monotonic) == 0) "It begins with the next bar." else if (ends) "It ends with this bar." else "It goes round when it ends." }));
        drawRuler(ui, s, r, style.red);
        return drawWave(ui, s, c, r, style.red);
    }
    if (s.time.front) {
        // The song plays from here on, or ends.
        const plays = s.where() != null;
        ui.button(x, y, 30, if (plays) "■" else "▶", style.teal, plays, if (plays) .play else .{ .timeline = .hear });
    } else {
        const state = grid.look(s, s.open);
        if (state == .plays) ui.button(x, y, 30, "■", style.teal, true, .{ .stop = s.open.strip }) else ui.button(x, y, 30, "▶", if (state == .waits) style.cv else style.teal, false, .{ .launch = s.open });
    }
    ui.button(x + 36, y, 44, "COPY", style.dim, false, .copy);
    ui.button(x + 84, y, 56, "DELETE", style.dim, false, .delete);
    // What of the clip is in sight.
    const sound = entry.body == .sound;
    const tracking = ui.tracker.on and !sound;
    if (!tracking) {
        ui.button(x + 148, y, 52, if (sound) "SOUND" else "NOTES", if (sound) style.audio else style.teal, !ui.auto.on and (sound or ui.roll.on), .roll);
        ui.button(x + 204, y, 68, "AUTOMATE", style.cv, ui.auto.on, .automate);
    }
    // The length, at the right.
    const right = d.x + d.w - 16;
    ui.button(right - 200, y, 28, "/2", style.dim, false, .{ .times = .half });
    ui.button(right - 168, y, 26, "-", style.dim, false, .{ .longer = -1 });
    const n: u32 = @intCast(steps(s));
    g.center(.value, right - 102, y + 13, style.bright, style.print(&buf, "{d}.{d}.{d}", .{ n / 16, n % 16 / 4, n % 4 }), 0);
    ui.button(right - 62, y, 26, "+", style.dim, false, .{ .longer = 1 });
    ui.button(right - 32, y, 32, "×2", style.dim, false, .{ .times = .double });
    if (tracking) return drawTracker(ui, s, entry, x, y);
    drawRuler(ui, s, r, color);
    if (ui.auto.on) {
        Automation.drawTools(ui, s, x + 280, y);
        return Automation.draw(ui, s);
    }
    switch (entry.body) {
        .notes => |*own| {
            const c = &own.clip;
            if (ui.roll.on) {
                for (chrono.Pattern.names, 0..) |name, i| {
                    var upper: [16]u8 = undefined;
                    ui.button(x + 280 + @as(i32, @intCast(i)) * 58, y, 54, std.ascii.upperString(&upper, name), style.lanes[i], i == s.lane(), .{ .lane_of = i });
                }
                ui.button(x + 520, y, 88, style.print(&buf, "GRID {s}", .{notes.stepName(ui)}), style.dim, false, .next_step);
                if (c.sequencer) ui.button(x + 614, y, 76, "TO NOTES", style.teal, false, .freeze);
                return notes.draw(ui, s, c);
            }
            const seq: u32 = if (c.sequencer) style.dim else style.edge;
            ui.button(x + 280, y, 24, "←", seq, false, .{ .style = -1 });
            var name: [32]u8 = undefined;
            g.center(.body, x + 349, y + 13, if (c.sequencer) style.bright else style.dim, grid.styleName(own.style, &name), 0);
            ui.button(x + 394, y, 24, "→", seq, false, .{ .style = 1 });
            ui.button(x + 424, y, 54, chrono.Flavor.part_names[@backingInt(own.part)], seq, false, .part);
            ui.button(x + 484, y, 64, "NEW SEED", seq, false, .seed);
            ui.button(x + 554, y, 76, "SEQUENCER", style.teal, c.sequencer, .sequencer);
            ui.button(x + 636, y, 58, "SNAP 16", style.dim, s.snap, .snap);
            if (Session.played(c)) ui.button(x + 700, y, 56, "CLEAR", style.red, false, .clear);
            drawNotes(ui, s, own, r);
        },
        .sound => |*c| {
            ui.button(x + 280, y, 60, "LOOP", style.teal, c.loop, .{ .turn_clip = .loop });
            ui.button(x + 346, y, 76, "REVERSE", style.teal, c.reverse, .{ .turn_clip = .reverse });
            const runs = Recorder.runOf(s, c.id) != null;
            ui.button(x + 428, y, 62, if (runs) "● END" else "● TAKE", style.red, runs, .{ .takes = .record });
            drawKnobs(ui, c, x, y + 36, takes.shows(ui, s));
            Ui.Streams.draw(ui, c, x, y + 152);
            if (takes.shows(ui, s)) {
                for ([_][]const u8{ "SPLIT", "JOIN", "TIDY", "FLATTEN" }, [_]Session.Takes.Deed{ .split, .join, .tidy, .flatten }, [_]i32{ 496, 550, 598, 646 }, [_]i32{ 50, 44, 44, 68 }) |label, deed, dx, w| ui.button(x + dx, y, w, label, style.dim, false, .{ .takes = deed });
                return takes.draw(ui, s, c);
            }
            ui.button(x + 496, y, 104, "WHOLE SOUND", style.dim, false, .fill_clip);
            ui.button(x + 606, y, 66, "TO GRID", style.dim, false, .{ .pins = .fit });
            ui.button(x + 678, y, 66, "NO PINS", if (c.comp.open().pins != null) style.cv else style.edge, false, .{ .pins = .clear });
            drawWave(ui, s, c, r, color);
        },
    }
}
/// The tracker's buttons beside those of the clip, and below them its grid.
fn drawTracker(ui: *Ui, s: *const Session, entry: *const Session.Slot, x: i32, y: i32) void {
    const c = &entry.body.notes.clip;
    var buf: [32]u8 = undefined;
    var at = x + 148;
    for (chrono.Pattern.names, 0..) |name, i| {
        var upper: [16]u8 = undefined;
        ui.button(at, y, 54, std.ascii.upperString(&upper, name), style.lanes[i], i == s.lane(), .{ .lane_of = i });
        at += 58;
    }
    ui.button(at, y, 96, style.print(&buf, "ROWS {s}", .{tracker.sizeName(ui)}), style.dim, false, .tracker_size);
    ui.button(at + 102, y, 64, style.print(&buf, "STEP {d}", .{ui.tracker.step}), style.dim, false, .tracker_step);
    ui.button(at + 172, y, 64, "FOLLOW", style.teal, ui.tracker.follow, .tracker_follow);
    at += 242;
    if (c.sequencer) {
        ui.button(at, y, 76, "TO NOTES", style.teal, false, .freeze);
        at += 82;
    }
    const room = x - 16 + ui.areas().detail.w - 222 - at;
    if (room > 60 and ui.focus == .tracker) ui.screen.text(.small, at + 4, y + 8, style.dim, style.fit(tracker.says(ui), style.small(room - 8)));
    tracker.draw(ui, s, c);
}
const beat = 4 * Track.ticks_per_step;
fn drawRuler(ui: *Ui, s: *const Session, r: Area, color: u32) void {
    const g = &ui.screen;
    const k = scale(ui, s);
    const n = steps(s);
    const end = std.math.clamp(@divFloor(k.x(@floatFromInt(n * Track.ticks_per_step)), 2), r.x, r.x + r.w);
    g.rect(r.x, r.y, r.w, r.h, style.deep);
    g.rect(r.x, r.y, end - r.x, r.h, style.panel);
    ui.within(.{ .x = r.x, .y = r.y - 20, .w = r.w, .h = 20 });
    g.rect(r.x, r.y - 18, end - r.x, 14, style.edge);
    ui.hit(r.x, r.y - 20, r.w, 20, .ruler);
    // Numbers stay a few letters apart.
    var by: i32 = beat;
    while (@as(f64, @floatFromInt(by)) * k.per < 70) by *= if (by == beat) 4 else 2;
    var i = @divFloor(@as(i32, @intFromFloat(@max(0, k.tickAt(r.x)))), by) * by;
    const last = k.tickAt(r.x + r.w);
    var buf: [16]u8 = undefined;
    while (@as(f64, @floatFromInt(i)) < last) : (i += by) {
        const x = k.x(@floatFromInt(i));
        const bar: u32 = @intCast(@divTrunc(i, 4 * beat));
        const part: u32 = @intCast(@divTrunc(@mod(i, 4 * beat), beat));
        g.fine(x, r.y * 2 - 36, 1, 28, style.dim);
        g.text(.small, @divFloor(x, 2) + 3, r.y - 17, if (i < n * Track.ticks_per_step) style.bright else style.dim, if (part == 0) style.print(&buf, "{d}", .{bar + 1}) else style.print(&buf, "{d}.{d}", .{ bar + 1, part + 1 }));
    }
    // The clip's end, with a foot that leaves the numbers readable.
    const at = @divFloor(k.x(@floatFromInt(n * Track.ticks_per_step)), 2);
    g.rect(at, r.y - 18, 1, 18, color);
    g.rect(at - 8, r.y - 5, 9, 5, color);
    ui.hit(at - 9, r.y - 20, 14, 20, .clip_end);
    ui.whole();
    if (ui.sight.zoom > 1) {
        // Where in the clip this is.
        const long: i32 = @max(12, @as(i32, @intFromFloat(@as(f64, @floatFromInt(r.w)) / ui.sight.zoom)));
        const share = ui.sight.from / (@as(f64, @floatFromInt(span(s))) - seen(ui, s));
        g.rect(r.x + @as(i32, @intFromFloat(@as(f64, @floatFromInt(r.w - long)) * share)), r.y + r.h + 3, long, 3, style.edge);
    }
}
/// One line for each step of a grid, as far as there is room, and for the beats
/// and bars.
pub fn lines(ui: *Ui, s: *const Session, a: Area, every: u32) void {
    const g = &ui.screen;
    const k = scale(ui, s);
    var by: i32 = @intCast(every);
    if (@as(f64, @floatFromInt(by)) * k.per < 16) by = beat;
    while (@as(f64, @floatFromInt(by)) * k.per < 16) by *= if (by == beat) 4 else 2;
    var i = @divFloor(@as(i32, @intFromFloat(@max(0, k.tickAt(a.x)))), by) * by;
    const last = k.tickAt(a.x + a.w);
    while (@as(f64, @floatFromInt(i)) <= last) : (i += by) {
        const color: u32 = if (@mod(i, 4 * beat) == 0) style.dim else if (@mod(i, beat) == 0) 0x3d4459 else style.edge;
        g.fine(k.x(@floatFromInt(i)), a.y * 2, 1, a.h * 2, color);
    }
}
fn drawKnobs(ui: *Ui, c: *const Tape.Clip, x: i32, y: i32, several: bool) void {
    panel.choice(ui, x - 4, y, "WARP", warps[@backingInt(c.warp)]);
    for ([_]i32{ -1, 1 }, 0..) |by, k| ui.hit(x - 4 + @as(i32, @intCast(k)) * panel.unit, y, panel.unit, 48, .{ .warp = by });
    ui.small(x + 152, y + 14, 24, 22, "/2", style.dim, false, .{ .tempo_times = .half });
    ui.small(x + 178, y + 14, 24, 22, "×2", style.dim, false, .{ .tempo_times = .double });
    for (std.enums.values(Handle)) |h| {
        // With a single take there is nothing to fade.
        if (h == .fade and !several) continue;
        const spec = handles.getPtrConst(h);
        const v = valueOf(c, h);
        const left, const line = switch (h) {
            .tempo => .{ x + 98, y },
            else => .{ x - 4 + (@as(i32, @backingInt(h)) - 1) * panel.unit, y + 58 },
        };
        var buf: [16]u8 = undefined;
        const turning = ui.drag == .knob and ui.drag.knob.what == .clip and ui.drag.knob.what.clip == h;
        // The tempo is worth more than its name.
        const says = if (turning or h == .tempo) panel.shown(spec, v, &buf) else spec.name;
        const used = switch (h) {
            .tempo => c.warp != .off,
            .transpose, .cents => c.warp != .repitch,
            .gain, .fade => true,
        };
        panel.knob(ui, left + panel.unit / 2, line, says, if (turning) style.bright else style.dim, if (spec.min < 0 and h != .gain) style.share(spec, 0) else 0, style.share(spec, v), if (used) style.audio else style.edge);
        ui.hit(left, line, panel.unit, 50, .{ .clip_knob = h });
    }
}
/// What the open clip plays, dimly behind something else.
pub fn shadow(ui: *Ui, s: *const Session, r: Area) void {
    const entry = s.opened() orelse return;
    switch (entry.body) {
        .sound => |*c| heard(ui, s, c, r, Screen.mix(style.deep, 0xffffff, 1, 12), Screen.mix(style.deep, 0xffffff, 1, 40)),
        .notes => |*own| {
            const c = &own.clip;
            const start = passOf(s, c) * c.length();
            const written = ui.work.sequence(c, passOf(s, c));
            // All lanes together, from the lowest key to the highest.
            var line = Line{ .g = &ui.screen, .scale = scale(ui, s), .now = null, .tall = r.h * 2, .top = r.y, .lo = 127 };
            for (written) |n| line.widen(n.pitch);
            for (c.notes()) |n| line.widen(n.pitch);
            for (written) |n| line.note(n.pitch, n.tick - start, @min(n.end - start, c.length()), Screen.mix(style.deep, style.lanes[n.lane], 1, 5));
            for (c.notes()) |n| line.note(n.pitch, n.start, n.start + n.length, Screen.mix(style.deep, style.lanes[n.lane], 1, 4));
        },
    }
}
/// The sound as the song meets it: what one time around the clip plays is lit.
fn drawWave(ui: *Ui, s: *const Session, c: *const Tape.Clip, r: Area, color: u32) void {
    lines(ui, s, r, Track.ticks_per_step);
    ui.hit(r.x, r.y, r.w, r.h, .wave);
    const y = c.comp.first() orelse return;
    if (y.frames.len == 0) return missing(ui, y, r);
    ui.within(r);
    heard(ui, s, c, r, color, style.edge);
    pins.draw(ui, s, c, r);
    drawHead(ui, s, r);
    ui.whole();
}
/// The file of a sound is gone.
pub fn missing(ui: *Ui, y: *const Tape.Sound, r: Area) void {
    const g = &ui.screen;
    const x = r.x + @divTrunc(r.w, 2);
    const mid = r.y + @divTrunc(r.h, 2);
    if (r.h < 50) {
        var buf: [240]u8 = undefined;
        return g.center(.small, x, mid, style.red, style.fit(style.print(&buf, "This file is not where it was: {s}", .{style.fit(y.path, 100)}), style.small(r.w - 20)), 0);
    }
    g.center(.body, x, mid - 10, style.red, "This file is not where it was:", 0);
    g.center(.small, x, mid + 10, style.dim, style.fit(y.path, style.small(r.w - 20)), 0);
}
/// What is heard of the takes, and in another color what a single one still has
/// behind the end of the clip.
fn heard(ui: *Ui, s: *const Session, c: *const Tape.Clip, r: Area, color: u32, rest: u32) void {
    const n = c.sections();
    for (0..n) |k| {
        const part = c.section(k);
        const i = c.comp.parts[part.part].take;
        if (i >= c.comp.count) continue;
        const x = &c.comp.takes[i];
        const y = x.sound orelse continue;
        var what = Stretch{ .from = part.from, .to = part.to, .alone = n == 1 };
        // Only the audio thread knows what comes after that.
        if (c.record) what.limit = y.live.heard.load(.acquire);
        wave(ui, s, c, x, r, what, if (x.muted) rest else color);
        if (n > 1) continue;
        what.from = part.to;
        what.to = null;
        wave(ui, s, c, x, r, what, rest);
    }
}
/// From one tick of the clip to another, or as far as there is room. All that
/// there is may end after so many frames. Backwards, a take that is alone begins
/// with its last sound, and any other stays where it belongs.
pub const Stretch = struct {
    from: i64 = 0,
    to: ?i64 = null,
    limit: ?usize = null,
    alone: bool = false,
    /// Without warping, the song can have had another tempo before: so many frames more
    /// than at this one have gone by then, and so many the whole clip has.
    ahead: f64 = 0,
    whole: ?f64 = null,
};
/// What a take plays there.
pub fn wave(ui: *Ui, s: *const Session, c: *const Tape.Clip, x: *const Tape.Comp.Take, r: Area, part: Stretch, color: u32) void {
    const at: ?i64 = if (s.time.open) |id| if (Session.Timeline.find(s, id)) |q| Session.Timeline.at(s, q).origin() else null else null;
    lay(&ui.screen, s, c, x, r, scale(ui, s), at, part, color);
}
/// The same for a clip that begins at a place of the timeline. Without warping, a sound
/// does not go along if the tempo changes, so its picture has other widths there.
pub fn lay(g: *Screen, s: *const Session, c: *const Tape.Clip, x: *const Tape.Comp.Take, r: Area, k: Scale, at: ?i64, part: Stretch, color: u32) void {
    const Timeline = Session.Timeline;
    const place = at orelse return paint(g, c, x, r, k, s.engine.speed(), part, color);
    if (s.engine.measured.load(.monotonic) != 0) return paint(g, c, x, r, k, s.engine.speed(), part, color);
    const from = place + part.from;
    // What is behind the clip goes on as far as the picture does.
    const to = if (part.to) |t| place + t else @max(from, place + @as(i64, @intFromFloat(k.tickAt(r.x + r.w))) + 1);
    var n = Timeline.tempoAt(s, @max(0, from));
    if (c.warp != .off or s.time.tempos.items.len == 0) return paint(g, c, x, r, k, Timeline.tempoOf(s, n), part, color);
    const course = s.engine.course();
    const rate = c.pace(x, 60) * 960;
    const start: f64 = @floatFromInt(place);
    const whole = course.seconds(start, start + @as(f64, @floatFromInt(c.length()))) * rate;
    var one = from;
    while (one < to) : (n += 1) {
        const two = if (n < s.time.tempos.items.len) @min(to, s.time.tempos.items[n].at) else to;
        const tempo = Timeline.tempoOf(s, n);
        var piece = part;
        piece.from = one - place;
        piece.to = two - place;
        piece.whole = whole;
        piece.ahead = course.seconds(start, @floatFromInt(one)) * rate - @as(f64, @floatFromInt(one - place)) * c.pace(x, tempo);
        paint(g, c, x, r, k, tempo, piece, color);
        one = two;
    }
}
/// The same at any place, for a song that goes this fast.
pub fn paint(g: *Screen, c: *const Tape.Clip, x: *const Tape.Comp.Take, r: Area, k: Scale, tempo: f64, part: Stretch, color: u32) void {
    const y = x.sound orelse return;
    const pace = c.pace(x, tempo);
    const list: []const Tape.Pins.Pin = if (c.warp == .off) &.{} else x.list();
    const length: i64 = @intCast(part.limit orelse y.frames.len);
    const first = c.frameAt(x, tempo, 0);
    const end = @round(if (part.whole) |w| first + w else c.frameAt(x, tempo, @floatFromInt(c.length())));
    const last = if (part.alone) @min(@as(f64, @floatFromInt(length)), end) else end;
    // Even frames from where the pass begins, and what is there.
    const start = if (c.reverse) Tape.Pins.placeOf(list, last) else if (c.warp == .off) first else @as(f64, @floatFromInt(x.from));
    const way: f64 = if (c.reverse) -1 else 1;
    const mid = r.y * 2 + r.h;
    const tall: f32 = @floatFromInt(r.h - 6);
    const loud = @exp2(@as(f32, @floatFromInt(c.gain)) / 6.0206);
    var i = @max(0, k.x(@floatFromInt(part.from)) - r.x * 2);
    const stop = if (part.to) |t| @min(r.w * 2, k.x(@floatFromInt(t)) - r.x * 2) else r.w * 2;
    while (i < stop) : (i += 1) {
        const left = (@as(f64, @floatFromInt(r.x * 2 + i)) - k.left) / k.per;
        const a = Tape.Pins.frameOf(list, start + way * (left * pace + part.ahead));
        const b = Tape.Pins.frameOf(list, start + way * ((left + 1 / k.per) * pace + part.ahead));
        const from: i64 = @intFromFloat(@floor(@min(a, b)));
        const to: i64 = @intFromFloat(@floor(@max(a, b)));
        if (from >= length or to < 0) continue;
        const p = y.peaks(from, @min(to, length));
        const hi: i32 = @intFromFloat(@min(1, p[1] * loud) * tall);
        const lo: i32 = @intFromFloat(@max(-1, p[0] * loud) * tall);
        g.fine(r.x * 2 + i, mid - hi, 1, @max(1, hi - lo), color);
    }
}
/// Where the clip plays.
pub fn drawHead(ui: *Ui, s: *const Session, r: Area) void {
    const at = s.where() orelse return;
    const long: f64 = @floatFromInt(s.opened().?.length());
    ui.screen.fine(scale(ui, s).x(@mod(at, long)), r.y * 2, 3, r.h * 2, if (s.recording()) style.red else style.bright);
}
/// The time around the clip that is playing, just as the audio thread hears it.
fn drawNotes(ui: *Ui, s: *const Session, own: *const Session.Notes, r: Area) void {
    const g = &ui.screen;
    const c = &own.clip;
    const at = s.where();
    const long = c.length();
    const start = passOf(s, c) * long;
    const written = ui.work.sequence(c, passOf(s, c));
    const lane_h = @divTrunc(r.h, Track.lanes);
    ui.within(r);
    lines(ui, s, r, Track.ticks_per_step);
    var line = Line{ .g = g, .scale = scale(ui, s), .now = if (at) |t| t - @as(f64, @floatFromInt(start)) else null, .tall = lane_h * 2 };
    for (0..Track.lanes) |lane| {
        const y: i32 = r.y + @as(i32, @intCast(lane)) * lane_h;
        if (lane > 0) g.fine(r.x * 2, y * 2, r.w * 2, 1, style.edge);
        ui.hit(r.x, y, r.w, lane_h, .{ .notes_of = lane });
        // How the wheels of the lane move, behind its notes. Those of single
        // keys are only seen in the piano roll.
        var i: usize = 0;
        while (c.curves.from(i)) |curve| : (i += curve.len) {
            const w = curve[0].wheel;
            // The knobs of the rack come after all wheels.
            if (w.knob) break;
            if (w.lane == lane and w.key() == null) editor.trace(ui, curve, line.scale, .{ .x = r.x, .y = y + 2, .w = r.w, .h = lane_h - 4 }, Screen.mix(style.panel, style.lanes[lane], 3, 8), 2);
        }
        line.top = y;
        line.lo = 127;
        line.hi = 0;
        for (written) |n| if (n.lane == lane) line.widen(n.pitch);
        for (c.notes()) |n| if (n.lane == lane) line.widen(n.pitch);
        for (written) |n| if (n.lane == lane) line.note(n.pitch, n.tick - start, @min(n.end - start, long), Screen.mix(style.panel, style.lanes[lane], 60 + @as(u32, n.velocity), 187));
        for (c.notes()) |n| if (n.lane == lane) line.note(n.pitch, n.start, if (n.start < long) @min(n.start + n.length, long) else n.start + n.length, if (n.start < long) style.bright else style.edge);
        const off = c.silent >> @intCast(lane) & 1 != 0;
        g.text(.small, r.x + 5, y + 1, if (!off and lane == s.lane()) style.lanes[lane] else style.dim, chrono.Pattern.names[lane]);
        ui.hit(r.x, y, 48, 15, .{ .voice = lane });
        if (off) g.text(.small, r.x + 50, y + 1, style.dim, "off") else if (c.sequencer) {
            g.text(.small, r.x + 50, y + 1, style.dim, chrono.Flavor.alternate_names[lane][own.takes[lane]]);
            ui.hit(r.x + 48, y, 48, 15, .{ .take = lane });
        }
    }
    drawHead(ui, s, r);
    ui.whole();
}
const Line = struct {
    g: *Screen,
    scale: Scale,
    now: ?f64,
    tall: i32,
    top: i32 = 0,
    lo: i32 = 127,
    hi: i32 = 0,
    fn widen(l: *Line, pitch: u7) void {
        l.lo = @min(l.lo, pitch);
        l.hi = @max(l.hi, pitch);
    }
    fn note(l: *const Line, pitch: u7, start: i64, end: i64, color: u32) void {
        const x = l.scale.x(@floatFromInt(start));
        const w = @max(5, l.scale.x(@floatFromInt(end)) - x - 2);
        const y = l.top * 2 + l.tall - 12 - @divTrunc((@as(i32, pitch) - l.lo) * (l.tall - 40), @max(1, l.hi - l.lo));
        const sounding = if (l.now) |t| t >= @as(f64, @floatFromInt(start)) and t < @as(f64, @floatFromInt(@max(end, start + 120))) else false;
        l.g.fine(x, y, w, 8, if (sounding) 0xffffff else color);
    }
};
