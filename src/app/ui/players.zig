//! Local accompaniment is an explicit edit. Nothing in this panel runs in
//! the callback, changes the current row or launches a clip on generation.
const std = @import("std");
const Module = @import("../../rack/module.zig");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Model = Session.CompModel;
const Draft = @import("../comp.zig");
const Export = @import("../comp_export.zig");
const Track = @import("../../rack/track.zig");
const Label = @import("../../rack/label.zig");
const style = @import("style.zig");
const print = style.print;
const Players = @This();
const gold = 0xf2bc7f;

pub const Knob = enum { density, variation, feel, size, count, seed };
pub const Press = union(enum) {
    toggle,
    reload,
    band: bool,
    change: struct { knob: Knob, by: i8 },
    source: i8,
    role: usize,
    page: i8,
    write,
    play,
    go,
    more,
    midi,
};

open: bool = false,
draft: ?*Draft = null,
take: ?Draft.Take = null,
controls: Draft.Controls = .{},
first: usize = 0,
visible: usize = 1,
count: ?usize = null,
job: ?*Export = null,
progress: u32 = 0,

fn clear(p: *Players) void {
    if (p.draft) |d| d.destroy();
    p.draft = null;
    p.first = 0;
    p.take = null;
    p.count = null;
}
pub fn close(p: *Players) void {
    p.clear();
    p.open = false;
}
pub fn deinit(p: *Players) void {
    p.close();
    if (p.job) |j| j.destroy();
    p.* = .{};
}

fn explain(ui: *Ui, e: anyerror) void {
    ui.status = switch (e) {
        error.NeedsMidi => "Select a MIDI clip with a performance, then open PLAYERS.",
        error.NoMidi => "The first pass has no notes. Play an idea or enable a Chrono pattern, then press LEARN.",
        error.NoPlayers => "Choose a part for at least one instrument, or select NEW BAND.",
        error.ChangedIdea => "The idea or track layout changed. Press LEARN to update the preview.",
        error.TooManyClips => "All rows are in use. Make room for a new take or export MIDI instead.",
        error.TooManyTracks => "The band needs more track slots. Reduce its size or export MIDI.",
        error.Recording => "Finish recording or writing automation before creating a take.",
        error.Cancelled => "Cancelled the player MIDI export.",
        else => return ui.say(e),
    };
}

fn learn(ui: *Ui, s: *Session) void {
    const p = &ui.players;
    p.clear();
    p.draft = Draft.create(s, p.controls) catch |e| return explain(ui, e);
}

pub fn wheel(p: *Players, by: i32) void {
    const d = p.draft orelse return;
    const end = d.parts().len -| p.visible;
    p.first = @intCast(std.math.clamp(@as(i64, @intCast(p.first)) + by, 0, @as(i64, @intCast(end))));
}

fn adjusted(value: usize, by: i32, min: usize, max: usize) usize {
    return @intCast(std.math.clamp(@as(i64, @intCast(value)) + by, @as(i64, @intCast(min)), @as(i64, @intCast(max))));
}

fn changeControl(ui: *Ui, d: *Draft, k: Knob, by: i8) bool {
    const p = &ui.players;
    const step: i32 = by;
    switch (k) {
        .size => if (d.fresh) d.setSize(adjusted(d.band.len, step, 1, Session.max_strips - 1)) else return false,
        .count => {
            var roles: [Session.max_strips]Model.Role = undefined;
            p.count = adjusted(p.count orelse d.roles(&roles).len, step * @as(i32, if (ui.twin) 256 else if (ui.fine) 16 else 1), 1, Export.max_parts);
            return false;
        },
        .seed => p.controls.seed = @intCast(adjusted(p.controls.seed, step, 1, std.math.maxInt(u32))),
        inline .density, .variation, .feel => |field| {
            const val = &@field(p.controls, @tagName(field));
            val.* = @intCast(adjusted(val.*, step * @as(i32, if (ui.fine) 1 else 5), 0, 100));
        },
    }
    return true;
}

pub fn press(ui: *Ui, s: *Session, action: Press) void {
    const p = &ui.players;
    if (s.time.front) return;
    if (Ui.Chrono.rhythmView(ui, s)) return p.close();
    switch (action) {
        .toggle => {
            if (p.open) return p.close();
            if (ui.navigationBlocked()) return;
            p.open = true;
            ui.chrono.catalog = null;
            return learn(ui, s);
        },
        else => if (!p.open) return,
    }
    switch (action) {
        .reload => return learn(ui, s),
        .source => |by| {
            if (ui.navigationBlocked()) return;
            const len: i32 = @intCast(s.strips.items.len);
            var i: i32 = @intCast(s.open.strip);
            for (0..s.strips.items.len) |_| {
                i = @mod(i + by, len);
                const k: usize = @intCast(i);
                if (!Draft.live(s, k) or s.strips.items[k].clips[s.open.scene] == null) continue;
                s.pick(k);
                return learn(ui, s);
            }
            ui.status = "This row needs a MIDI clip to learn from.";
            return;
        },
        .page => |by| return p.wheel(@as(i32, @intCast(p.visible)) * by),
        .midi => if (p.job) |j| return j.cancel(),
        .play, .go => {
            const take = p.take orelse return;
            if (!take.exists(s)) return;
            if (action == .play) {
                s.launchScene(take.scene);
                return;
            }
            if (ui.navigationBlocked()) return;
            for (s.strips.items, 0..) |*strip, i| {
                const clip = strip.clips[take.scene] orelse continue;
                if (clip.id() != take.anchor or clip.body != .notes) continue;
                p.close();
                s.show(.{ .strip = i, .scene = take.scene });
                const c = &clip.body.notes.clip;
                if (c.count != 0) s.pickLane(c.played[0].lane);
                ui.tab = .clip;
                ui.unroll(s, true);
                break;
            }
            return;
        },
        else => {},
    }
    const d = p.draft orelse return;
    if (!d.matches(s)) return explain(ui, error.ChangedIdea);
    switch (action) {
        .write => {
            if (ui.view_locked) return;
            const was_new = d.fresh;
            p.take = d.publish(s) catch |e| return explain(ui, e);
            if (was_new) p.first = d.existing.len -| d.band.len;
            ui.status = "Take saved on a free row. PLAY TAKE auditions it. OPEN MIDI shows its first part.";
            return;
        },
        .band => |new| {
            d.fresh = new;
            p.first = 0;
            p.count = null;
        },
        .change => |a| if (!changeControl(ui, d, a.knob, a.by)) return,
        .role => |i| {
            if (i >= d.parts().len) return;
            const dest = &d.parts()[i];
            dest.role = if (dest.role) |r| switch (r) {
                .melody => .bass,
                .bass => .chords,
                .chords => .drums,
                .drums => null,
            } else .melody;
        },
        .more => {
            var order: [Session.max_strips]Model.Role = undefined;
            const n = p.count orelse d.roles(&order).len;
            p.count = for ([_]usize{ 4, 8, 16, 32, 64, 128, 256, 512, 1024, 4096, 16384, Export.max_parts }) |limit| {
                if (n < limit) break limit;
            } else null;
            return;
        },
        .midi => {
            var order: [Session.max_strips]Model.Role = undefined;
            if (d.roles(&order).len == 0) return explain(ui, error.NoPlayers);
            ui.wants = .players;
            return;
        },
        else => return,
    }
    d.controls = p.controls;
    d.refresh() catch |e| explain(ui, e);
}

pub fn start(ui: *Ui, s: *const Session, path: []const u8) !void {
    const p = &ui.players;
    if (p.job != null) return error.Busy;
    const d = p.draft orelse return error.ChangedIdea;
    if (!d.ready or !d.matches(s)) return error.ChangedIdea;
    var order: [Session.max_strips]Model.Role = undefined;
    const roles = d.roles(&order);
    if (roles.len == 0) return error.NoPlayers;
    const tempo = s.scene_settings[d.scene].tempo orelse Session.Timeline.tempered(s.engine.tempo.load(.monotonic));
    p.progress = 0;
    p.job = try Export.start(ui.io orelse return error.NoFolder, s.engine.alloc, path, &d.idea.body.notes.clip, tempo, p.count orelse roles.len, d.controls.options(roles[0], 0), roles);
    ui.status = "Writing a local MIDI file. Open PLAYERS to check progress or cancel.";
}

pub fn tick(ui: *Ui) bool {
    const p = &ui.players;
    const job = p.job orelse return false;
    if (!job.over()) {
        const now = job.share();
        if (now == p.progress) return false;
        p.progress = now;
        return true;
    }
    p.job = null;
    defer job.destroy();
    if (job.trouble) |e| explain(ui, e) else ui.status = "MIDI exported with the original idea and separate accompaniment tracks.";
    return true;
}

fn button(ui: *Ui, x: i32, y: i32, w: i32, text: []const u8, color: u32, on: bool, action: Press) void {
    ui.small(x, y, w, 22, text, color, on, .{ .players = action });
}
fn adjust(ui: *Ui, x: i32, y: i32, w: i32, k: Knob, value: usize) void {
    var buf: [32]u8 = undefined;
    const tag = switch (k) {
        .density => "DENSITY",
        .variation => "VARIATION",
        .feel => "FEEL",
        .seed => "TAKE",
        .size => "PARTS",
        .count => "MIDI",
    };
    button(ui, x, y, 22, "-", style.dim, false, .{ .change = .{ .knob = k, .by = -1 } });
    button(ui, x + w - 22, y, 22, "+", style.bright, false, .{ .change = .{ .knob = k, .by = 1 } });
    const label = print(&buf, "{s} {d}", .{ tag, value });
    if (k == .count) button(ui, x + 25, y, w - 50, label, gold, false, .more) else ui.screen.center(.small, x + @divTrunc(w, 2), y + 11, if (k == .seed) gold else style.bright, label, 0);
    if (k == .density or k == .variation or k == .feel) {
        ui.screen.rect(x + 25, y + 20, w - 50, 2, style.edge);
        ui.screen.rect(x + 25, y + 20, @divTrunc((w - 50) * @as(i32, @intCast(value)), 100), 2, style.teal);
    }
}

fn atStep(a: style.Area, step: usize, steps: usize) i32 {
    return a.x + @as(i32, @intCast(@as(usize, @intCast(a.w)) * step / steps));
}

fn guides(ui: *Ui, a: style.Area, model: *const Model) void {
    const g = &ui.screen;
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    const m = @import("theory").write.meters[model.meter];
    const bar = m.bar() / Track.ticks_per_step;
    const beat = m.pulse() / Track.ticks_per_step;
    const steps = model.pulses.len;
    for (1..steps) |i| {
        if (i % bar != 0 and (i % beat != 0 or steps * 6 > a.w)) continue;
        g.rect(atStep(a, i, steps), a.y, 1, a.h, if (i % bar == 0) style.edge else style.panel);
    }
}

// One velocity bar per occupied pulse, with chord changes above the attacks.
// Keep this row in sight when paging through a large ensemble.
fn idea(ui: *Ui, d: *const Draft, a: style.Area) void {
    const g = &ui.screen;
    const model = &d.model;
    const steps = model.pulses.len;
    const from_song = d.idea.body.notes.clip.scene_chords.on();
    g.rect(a.x, a.y, a.w, a.h, 0x26242a);
    g.rect(a.x, a.y, 3, a.h, gold);
    g.text(.small, a.x + 10, a.y + 5, gold, "SOURCE ACCENTS");
    g.text(.small, a.x + 170, a.y + 5, if (from_song) style.teal else gold, if (from_song) "SONG CHORDS" else "ESTIMATED CHORDS");
    if (a.h >= 42) g.text(.small, a.x + 10, a.y + 23, style.dim, "Mean velocity per occupied sixteenth");
    const plot = style.Area{ .x = a.x + 342, .y = a.y, .w = a.w - 346, .h = a.h };
    guides(ui, plot, model);
    var last_label = plot.x;
    for (model.pulses, 0..) |pulse, i| {
        const x = atStep(plot, i, steps);
        const next = atStep(plot, i + 1, steps);
        if (i == 0 or !pulse.chord.same(model.pulses[i - 1].chord)) {
            g.rect(x, a.y, 1, a.h, 0x766048);
            var text: [@import("theory").Chord.longest]u8 = undefined;
            const chord = pulse.chord.text(model.key, &text);
            const right = x + 6 + @import("../screen.zig").measure(.small, chord, 0);
            if (x >= last_label and right <= plot.x + plot.w) {
                g.text(.small, x + 4, a.y + 2, gold, chord);
                last_label = right;
            }
        }
        if (pulse.touch.count == 0) continue;
        const strength: i32 = @intCast(pulse.touch.strength / pulse.touch.count);
        const h = @max(1, @divTrunc((a.h - 18) * strength, 127));
        g.rect(x, a.y + a.h - h - 1, std.math.clamp(next - x - 2, 1, 8), h, gold);
    }
}

fn roll(ui: *Ui, a: style.Area, notes: []const Track.Clip.Played, model: *const Model, color: u32) void {
    const g = &ui.screen;
    guides(ui, a, model);
    const length: u32 = @intCast(model.pulses.len * Track.ticks_per_step);
    var hi: u7 = 0;
    var lo: u7 = 127;
    for (notes) |note| {
        hi = @max(hi, note.pitch);
        lo = @min(lo, note.pitch);
    }
    for (notes) |note| {
        const x: i32 = @intCast(@divTrunc(@as(i64, note.start) * a.w, length));
        const width: i32 = @intCast(@divTrunc(@as(i64, note.length) * a.w, length));
        const y = @divTrunc(a.h - 9, 2) + @divTrunc((a.h - 12) * (@as(i32, hi) + lo - 2 * @as(i32, note.pitch)), 2 * @max(12, @as(i32, hi - lo)));
        g.rect(a.x + x, a.y + 3 + y, @min(a.w - x, @max(2, width - 1)), 3, @import("../screen.zig").mix(style.dim, color, note.velocity, 127));
    }
}

pub fn draw(ui: *Ui, s: *const Session, a: style.Area) void {
    const p = &ui.players;
    const g = &ui.screen;
    const x = a.x + 16;
    const y = a.y + 8;
    const right = a.x + a.w - 16;
    const bottom = a.y + a.h - 30;
    var buf: [160]u8 = undefined;
    g.spaced(.body, x, y + 4, gold, "LOCAL PLAYERS", 1);
    button(ui, x + 136, y, 24, "←", style.dim, false, .{ .source = -1 });
    var title_room: [Label.room + 8]u8 = undefined;
    const title = if (s.slot() != null) s.title(s.open.strip, &title_room) else "Choose a MIDI clip";
    g.center(.small, x + 257, y + 11, style.teal, style.fit(title, 28), 0);
    button(ui, x + 354, y, 24, "→", style.dim, false, .{ .source = 1 });
    button(ui, x + 386, y, 62, "LEARN", style.teal, false, .reload);
    button(ui, right - 66, y, 66, "CLOSE", style.bright, false, .toggle);
    if (p.job != null) button(ui, right - 190, bottom, 190, print(&buf, "CANCEL MIDI   {d}%", .{p.progress / 10}), style.red, false, .midi);
    const d = p.draft orelse {
        g.center(.body, x + @divTrunc(right - x, 2), y + 84, style.dim, "Select a MIDI idea with the arrows, then press LEARN.", 0);
        return;
    };
    if (s.open.scene != d.scene or s.strip().module.id != d.source or s.slot() == null or s.slot().?.clip.id != d.idea.id() or
        s.slot().?.clip.version != d.idea.body.notes.clip.version or s.slot().?.clip.count != d.idea.body.notes.clip.count or !d.ready)
    {
        g.text(.body, x, y + 50, style.dim, "Press LEARN to update the preview.");
        return;
    }
    const stats = d.model.stats();
    const music = @import("clip").music;
    const info = print(&buf, "{d} NOTES   {d} PULSES   {s} {s}   {d} STEPS", .{ stats.notes, stats.onsets, music.roots[stats.tonic], music.scales[d.model.key.scale], d.idea.steps() });
    g.text(.small, x + 460, y + 5, style.dim, style.fit(info, style.small(right - x - 536)));
    const bar = y + 32;
    button(ui, x, bar, 75, "TRACKS", style.teal, !d.fresh, .{ .band = false });
    button(ui, x + 81, bar, 86, "NEW BAND", gold, d.fresh, .{ .band = true });
    if (d.fresh) adjust(ui, x + 175, bar, 119, .size, d.band.len);
    const space = @divTrunc(right - x - 302, 4);
    adjust(ui, x + 302, bar, space - 6, .density, p.controls.density);
    adjust(ui, x + 302 + space, bar, space - 6, .variation, p.controls.variation);
    adjust(ui, x + 302 + 2 * space, bar, space - 6, .feel, p.controls.feel);
    adjust(ui, x + 302 + 3 * space, bar, space, .seed, p.controls.seed);
    const ruler = y + 84;
    const source_h = std.math.clamp(@divTrunc(a.h, 8), 30, 88);
    idea(ui, d, .{ .x = x, .y = ruler, .w = right - x, .h = source_h });
    const top = ruler + source_h + 6;
    const height = bottom - top - 8;
    const parts = d.parts();
    p.visible = @min(@max(1, parts.len), @as(usize, @intCast(@max(1, @divTrunc(height, 34)))));
    p.first = @min(p.first, parts.len -| p.visible);
    const h = @min(166, @divTrunc(height, @as(i32, @intCast(p.visible))));
    g.rect(x, bar + 29, right - x, 1, style.edge);
    g.text(.small, x + 4, ruler - 17, style.dim, if (d.fresh) "NEW INSTRUMENT" else "MIDI TRACK");
    g.text(.small, x + 170, ruler - 17, style.dim, "PART");
    g.text(.small, x + 292, ruler - 17, style.dim, "NOTES");
    g.text(.small, x + 342, ruler - 17, style.dim, "PIANO ROLL PREVIEW");
    if (parts.len == 0) g.text(.body, x + 4, top + 12, style.dim, "No other visible MIDI tracks. Select NEW BAND to add instruments.");
    if (p.visible < parts.len) {
        button(ui, right - 165, ruler - 23, 47, "PREV", style.dim, false, .{ .page = -1 });
        g.center(.small, right - 83, ruler - 12, style.bright, print(&buf, "{d}–{d}/{d}", .{ p.first + 1, p.first + p.visible, parts.len }), 0);
        button(ui, right - 47, ruler - 23, 47, "NEXT", style.dim, false, .{ .page = 1 });
    }
    for (parts[p.first..], 0..) |part, j| {
        if (j >= p.visible) break;
        const yy = top + h * @as(i32, @intCast(j));
        const cy = yy + @divTrunc(h - 26, 2);
        const color = if (part.role) |r| style.lanes[@backingInt(r)] else style.dim;
        g.rect(x, yy, right - x, h - 4, style.panel);
        g.rect(x, yy, 3, h - 4, color);
        var title_buf: [Label.room + 8]u8 = undefined;
        const name = if (d.fresh) (if (part.role) |r| switch (r) {
            .drums => "Drum Station",
            .bass => Module.describe(.sh101).name,
            .melody => @import("../voice.zig").name(.string),
            .chords => Module.describe(.reef).name,
        } else "Skip") else if (s.stripOf(part.track)) |i| s.title(i, &title_buf) else "Removed";
        g.text(.small, x + 10, cy + 5, style.bright, style.fit(name, 23));
        button(ui, x + 170, cy, 106, if (part.role) |r| Draft.name(r) else if (d.fresh) "SKIP" else "KEEP", color, false, .{ .role = j + p.first });
        g.center(.small, x + 308, cy + 11, color, print(&buf, "{d}", .{part.notes.len}), 0);
        if (part.role != null) roll(ui, .{ .x = x + 342, .y = yy + 3, .w = right - x - 346, .h = h - 10 }, part.notes, &d.model, color);
    }
    var order: [Session.max_strips]Model.Role = undefined;
    const active = d.roles(&order).len;
    if (p.job == null) {
        adjust(ui, x, bottom, 164, .count, p.count orelse active);
        button(ui, x + 172, bottom, 113, "EXPORT MIDI", gold, false, .midi);
    }
    const foot = if (p.job != null) right - 198 else right;
    if (p.job != null) {
        g.text(.small, x, bottom + 5, style.bright, "Writing tracks in the background");
    }
    button(ui, foot - 137, bottom, 137, if (s.unusedScene(d.scene)) |n| print(&buf, "WRITE ROW {d}", .{n + 1}) else "NO FREE ROW", if (active > 0) style.teal else style.off, false, .write);
    if (p.take) |take| if (take.exists(s)) {
        button(ui, foot - 378, bottom, 114, print(&buf, "PLAY TAKE {d}", .{take.scene + 1}), style.teal, false, .play);
        button(ui, foot - 257, bottom, 112, "OPEN MIDI", style.bright, false, .go);
        return;
    };
    if (p.job == null) g.text(.small, x + 302, bottom + 5, style.dim, style.fit("Click a part to change it. MIDI sets the file track count.", style.small(foot - 448 - x)));
}

const Test = @import("tests.zig").Test;
const Project = @import("../project.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const alloc = std.testing.allocator;
fn actionOf(a: Press) Ui.Action {
    return .{ .players = a };
}

test "local comp players add an editable band to an unused row with one undo step and preserve the idea" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.screen.resize(1000, 640);
    const source = s.slot().?.clip.id;
    s.setScene(0, .{ .tempo = 92 });
    s.setScene(1, .{ .tempo = 103 });
    try s.history.mark(s);
    try t.click(.{ .row = .{ .open = 0 } });
    try t.click(actionOf(.toggle));
    const d = ui.players.draft orelse return error.NoDraft;
    try expect(d.fresh and d.model.stats().notes > 0);
    try equal(4, d.parts().len);
    try t.click(actionOf(.{ .change = .{ .knob = .seed, .by = 1 } }));
    try equal(2, d.controls.seed);
    const before = s.history.now;
    try t.click(actionOf(.write));
    const take = ui.players.take orelse return error.NoTake;
    try equal(2, take.scene);
    try expect(take.exists(s) and !d.fresh);
    try equal(5, s.strips.items.len);
    try equal(before + 1, s.history.now);
    try equal(source, s.slot().?.clip.id);
    try equal(0, s.open.scene);
    try expect(d.matches(s));
    try equal(@as(?f32, 92), s.scene_settings[take.scene].tempo);
    for (d.parts()) |part| {
        const i = s.stripOf(part.track).?;
        const c = &s.strips.items[i].clips[take.scene].?.body.notes.clip;
        try expect(!c.sequencer and c.count != 0);
        try equal(part.notes.len, c.count);
        try equal(d.idea.body.notes.clip.steps, c.steps);
        for (c.notes(), part.notes) |note, preview| {
            try equal(preview.pitch, note.pitch);
            try equal(preview.velocity, note.velocity);
            try equal(preview.start, note.start);
            try equal(preview.length, note.length);
            try equal(s.outputLane(i, @backingInt(part.role.?)), note.lane);
        }
    }
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const copy = try Project.read(alloc, 48000, text);
    defer copy.destroy();
    for (1..5) |i| {
        const notes = s.strips.items[i].clips[2].?.body.notes.clip.notes();
        try std.testing.expectEqualDeep(notes, copy.strips.items[i].clips[2].?.body.notes.clip.notes());
    }
    try t.click(actionOf(.write));
    try equal(5, s.strips.items.len);
    try equal(3, ui.players.take.?.scene);
    try expect(try s.history.undo(s));
    try expect(take.exists(s) and !ui.players.take.?.exists(s));
    try expect(try s.history.undo(s));
    try equal(1, s.strips.items.len);
    try equal(source, s.slot().?.clip.id);
}

test "local comp players respect overrides, keep a track and audition without navigating away" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const bass = try s.addTrack(.midi);
    _ = try s.load(bass, .{ .kind = .sh101 }, null);
    s.setRole(bass, null, .melody);
    s.setRole(bass, 0, .bass);
    const kit = try s.addTrack(.midi);
    _ = try s.load(kit, .{ .kind = .drums }, null);
    try s.newClip(.{ .strip = kit, .scene = 0 });
    s.slot().?.clip.sequencer = true;
    const original = s.slot().?.clip.id;
    s.pick(0);
    try t.click(.{ .tab = .chrono });
    try t.click(actionOf(.toggle));
    const d = ui.players.draft.?;
    try expect(d.parts()[0].role == .bass and d.parts()[1].role == .drums);
    try t.click(actionOf(.{ .role = 1 }));
    try expect(d.parts()[1].role == null);
    try t.click(actionOf(.write));
    try expect(s.strips.items[kit].clips[1].?.body.notes.clip.sequencer);
    try equal(original, s.strips.items[kit].clips[0].?.id());
    try expect(s.assignedRole(bass, 1) == .bass and s.assignedRole(bass, 2) == .melody);
    try t.click(actionOf(.play));
    try equal(0, s.open.scene);
    try equal(@as(?usize, 1), s.strips.items[bass].launched);
    t.render(8);
    try t.click(actionOf(.go));
    try expect(!ui.players.open and ui.tab == .clip and ui.roll.on);
    try equal(bass, s.open.strip);
    try equal(1, s.open.scene);
    try expect(s.slot().?.clip.count > 0);
}

test "local comp players guard against empty, changed and full projects and support large MIDI counts" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    try t.click(.{ .tab = .chrono });
    s.slot().?.clip.sequencer = false;
    try t.click(actionOf(.toggle));
    try expect(ui.players.draft == null);
    try expect(s.slot().?.clip.add(.{ .start = 0, .length = 400, .lane = 0, .pitch = 57, .velocity = 100 }));
    try t.click(actionOf(.reload));
    const d = ui.players.draft.?;
    s.slot().?.clip.played[0].pitch = 58;
    try std.testing.expectError(error.ChangedIdea, d.publish(s));
    s.slot().?.clip.played[0].pitch = 57;
    for (1..Session.scenes) |n| s.setRole(0, n, .drums);
    try std.testing.expectError(error.TooManyClips, d.publish(s));
    try equal(1, s.strips.items.len);
    for (0..12) |_| {
        if (ui.players.count == Export.max_parts) break;
        try t.click(actionOf(.more));
    }
    try equal(Export.max_parts, ui.players.count.?);
    try t.click(actionOf(.{ .change = .{ .knob = .count, .by = 1 } }));
    try equal(Export.max_parts, ui.players.count.?);
    try t.click(actionOf(.midi));
    try expect(ui.wants.? == .players);
    ui.wants = null;
    ui.players.count = 7;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path: [160]u8 = undefined;
    try start(ui, s, try std.fmt.bufPrint(&path, ".zig-cache/tmp/{s}/parts.mid", .{tmp.sub_path}));
    ui.players.close();
    while (ui.players.job != null) {
        _ = tick(ui);
        try std.Io.sleep(std.testing.io, .fromMilliseconds(1), .awake);
    }
    const bytes = try tmp.dir.readFileAlloc(std.testing.io, "parts.mid", alloc, .limited(1024 * 256));
    defer alloc.free(bytes);
    try equal(9, std.mem.readInt(u16, bytes[10..12], .big));
}
