//! The row toolbar belongs to the session grid, even when the clip editor
//! occupies the window. Opening a row never triggers it.
const std = @import("std");
const music = @import("clip").music;
const Session = @import("../session.zig");
const Ui = @import("../ui.zig");
const style = @import("style.zig");
pub const View = @import("rowview.zig");
const Scene = Session.Scene;
const Row = @This();

const Override = struct { track: u32, role: ?Session.LaneRole };
const Copy = struct {
    scene: Scene,
    overrides: [Session.max_strips]Override = @splat(.{ .track = 0, .role = null }),
};
clipboard: ?Copy = null,
/// The step strips, or the notes of the row stacked.
view: View = .{},

pub const Press = union(enum) {
    open: usize,
    key,
    root: i8,
    scale: i8,
    tempo,
    bpm: i8,
    drag,
    follow,
    copy,
    paste,
    duplicate,
    lens: View.Lens,
    /// Opens the clip of this track.
    show: usize,
    /// Notes are edited here, on the part with this number.
    lane: usize,
    ruler,
    size: View.Size,
    follow_play,
};
pub const Grip = struct { scene: usize, y: i32, bpm: f32 };

pub fn open(ui: *Ui, s: *Session, scene: usize) void {
    if (ui.navigationBlocked()) return;
    var i = s.open.strip;
    if (s.strip().sort() != .midi or s.strip().clips[scene] == null) {
        var first: ?usize = null;
        for (s.strips.items, 0..) |*strip, k| {
            if (strip.sort() != .midi or Session.Groups.hidden(s, k)) continue;
            if (first == null) first = k;
            if (strip.clips[scene] != null) {
                i = k;
                break;
            }
        } else if (s.strip().sort() != .midi) {
            i = first orelse i;
        }
    }
    // Leave Timeline through normal navigation so Studio can reopen the block.
    Ui.Workspace.change(ui, s, .clip, .grid);
    s.show(.{ .strip = i, .scene = scene });
    ui.side = false;
    ui.low = true;
    ui.master = false;
    ui.workspace.pane = .maximum;
    ui.tab = .chrono;
    ui.players.close();
    ui.chrono.overview = false;
    ui.chrono.catalog = null;
    ui.focus = .clip;
}

fn home(s: *const Session) Scene.Key {
    if (s.chords.on() or s.chords.key != null) return .{ .tonic = s.chords.home.tonic, .scale = s.chords.home.scale };
    if (s.slot()) |n| return .{ .tonic = n.clip.settings.root, .scale = n.clip.settings.scale };
    return .{ .tonic = 0, .scale = 0 };
}
fn tempo(s: *const Session) f32 {
    return Session.Timeline.tempered(s.engine.tempo.load(.monotonic));
}

pub fn press(ui: *Ui, s: *Session, p: Press, x: i32, y: i32, twice: bool) void {
    if (p == .open) {
        if (ui.navigationBlocked()) return;
        open(ui, s, p.open);
        ui.chrono.overview = true;
        return;
    }
    if (s.time.front) return;
    if (Ui.Chrono.rhythmView(ui, s)) switch (p) {
        .key, .root, .scale, .follow, .copy, .paste => return,
        else => {},
    };
    const scene = s.open.scene;
    switch (p) {
        .lens => |lens| {
            ui.players.close();
            ui.row.view.choose(lens);
            return;
        },
        .show => |i| {
            if (ui.navigationBlocked()) return;
            s.show(.{ .strip = i, .scene = scene });
            ui.tab = .clip;
            if (ui.row.view.lens == .notes) ui.showScore(s) else ui.unroll(s, true);
            return;
        },
        .lane => |k| return View.press(ui, s, k, x, y, twice),
        .ruler => return View.holdTime(ui, x, y),
        .size => |what| return View.size(ui, what),
        .follow_play => {
            ui.row.view.follow = !ui.row.view.follow;
            return;
        },
        else => {},
    }
    var row = s.scene_settings[scene];
    var k = row.key orelse home(s);
    switch (p) {
        .open, .lens, .show, .lane, .ruler, .size, .follow_play => unreachable,
        .key => row.key = if (row.key == null) k else null,
        .root => |by| {
            k.tonic = @intCast(@mod(@as(i16, k.tonic) + by, @as(i16, music.roots.len)));
            row.key = k;
        },
        .scale => |by| {
            k.scale = @intCast(@mod(@as(i16, k.scale) + by, @as(i16, music.scales.len)));
            row.key = k;
        },
        .tempo => row.tempo = if (row.tempo == null) tempo(s) else null,
        .bpm => |by| row.tempo = Session.Timeline.tempered((row.tempo orelse tempo(s)) + @as(f64, @floatFromInt(by)) * @as(f64, if (ui.fine) 0.01 else 1)),
        .drag => {
            const b = row.tempo orelse tempo(s);
            ui.drag = .{ .row_tempo = .{ .scene = scene, .y = y, .bpm = b } };
            row.tempo = b;
        },
        .follow => {
            row.follow_chords = !row.follow_chords;
            if (row.follow_chords and !s.chords.on()) ui.status = "Add a progression in CHORDS to give this row something to follow.";
        },
        .copy => {
            var copy = Copy{ .scene = row };
            for (s.strips.items, 0..) |*strip, i| copy.overrides[i] = .{ .track = strip.module.id, .role = strip.roles[scene] };
            ui.row.clipboard = copy;
            ui.status = "Key, tempo, chord follow and row parts copied. Select another scene and press PASTE SET.";
            return;
        },
        .paste => if (ui.row.clipboard) |copy| {
            row = copy.scene;
            for (s.strips.items) |*strip| {
                for (copy.overrides) |entry| if (strip.module.id == entry.track) {
                    strip.roles[scene] = entry.role;
                    break;
                };
            }
            s.syncScene(scene);
        } else {
            ui.status = "Use COPY SET on the source row first.";
            return;
        },
        .duplicate => {
            _ = s.duplicateScene(scene) catch |e| return ui.say(e);
            ui.status = "Copied clips and settings to the next unused row.";
            return;
        },
    }
    s.setScene(scene, row);
}

pub fn move(s: *Session, grip: Grip, y: i32, fine: bool) void {
    var row = s.scene_settings[grip.scene];
    row.tempo = Session.Timeline.tempered(grip.bpm + @as(f64, @floatFromInt(grip.y - y)) / @as(f64, if (fine) 100 else 4));
    s.setScene(grip.scene, row);
}

fn button(ui: *Ui, x: i32, y: i32, w: i32, text: []const u8, tint: u32, lit: bool, p: Press) void {
    ui.small(x, y, w, 22, text, tint, lit, .{ .row = p });
}

/// Below the two rows of buttons.
pub fn fieldOf(d: style.Area) style.Area {
    return .{ .x = d.x, .y = d.y + 90, .w = d.w, .h = d.h - 90 };
}
/// How long and how tall the stacked clips are drawn, and the grid.
fn sizes(ui: *Ui, x: i32, y: i32) void {
    const g = &ui.screen;
    const v = &ui.row.view;
    var buf: [24]u8 = undefined;
    button(ui, x, y, 20, "-", style.teal, false, .{ .size = .shorter });
    g.center(.small, x + 37, y + 11, style.dim, "TIME", 0);
    button(ui, x + 54, y, 20, "+", style.teal, false, .{ .size = .longer });
    button(ui, x + 80, y, 20, "-", style.teal, false, .{ .size = .lower });
    g.center(.small, x + 117, y + 11, style.dim, "ROWS", 0);
    button(ui, x + 134, y, 20, "+", style.teal, false, .{ .size = .taller });
    button(ui, x + 160, y, 34, "FIT", style.teal, v.wide == 1 and v.high == 1, .{ .size = .fit });
    button(ui, x + 200, y, 54, "FOLLOW", style.cv, v.follow, .follow_play);
    if (v.lens == .roll) ui.small(x + 260, y, 66, 22, style.print(&buf, "GRID {s}", .{Ui.notes.stepName(ui)}), style.dim, false, .next_step);
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const d = ui.areas().detail;
    const g = &ui.screen;
    const x = d.x + 16;
    const right = d.x + d.w - 16;
    const top = d.y + 31;
    const y = top + 27;
    const scene = s.open.scene;
    const row = s.scene_settings[scene];
    var buf: [100]u8 = undefined;
    g.rect(d.x, d.y + 25, d.w, d.h - 25, style.back);
    if (s.time.front) {
        button(ui, x, top, 168, "OPEN CHRONO ROW", style.teal, false, .{ .open = scene });
        return;
    }
    g.text(.body, x, top + 4, style.teal, style.print(&buf, "ROW {d}", .{scene + 1}));
    ui.small(x + 72, top, 98, 22, "▶ PLAY ROW", style.teal, false, .{ .scene = scene });
    const rhythm = Ui.Chrono.rhythmView(ui, s);
    if (rhythm) {
        if (ui.players.open) ui.players.close();
        g.text(.body, x + 188, top + 4, style.drums, "DRUMS   /   RHYTHM + GROOVE");
        g.text(.small, x, y + 5, style.dim, "TRACKS opens shared row settings and other instruments.");
    } else {
        const k = row.key orelse home(s);
        const color = if (row.key == null) style.dim else style.lanes[0];
        button(ui, x + 188, top, 80, if (row.key == null) "KEY OFF" else "ROW KEY", color, row.key != null, .key);
        button(ui, x + 272, top, 22, "-", color, false, .{ .root = -1 });
        g.center(.small, x + 312, top + 11, color, music.roots[k.tonic], 0);
        button(ui, x + 330, top, 22, "+", color, false, .{ .root = 1 });
        button(ui, x + 360, top, 22, "-", color, false, .{ .scale = -1 });
        g.center(.small, x + 453, top + 11, color, style.fit(music.scales[k.scale], 21), 0);
        button(ui, x + 524, top, 22, "+", color, false, .{ .scale = 1 });
    }
    button(ui, x + 566, top, 82, if (row.tempo == null) "BPM OFF" else "ROW BPM", style.audio, row.tempo != null, .tempo);
    button(ui, x + 652, top, 22, "-", style.audio, false, .{ .bpm = -1 });
    button(ui, x + 678, top, 76, style.print(&buf, "{d:.2}", .{row.tempo orelse tempo(s)}), if (row.tempo == null) style.dim else style.bright, false, .drag);
    button(ui, x + 758, top, 22, "+", style.audio, false, .{ .bpm = 1 });
    button(ui, right - 126, top, 126, "DUPLICATE ROW", style.teal, false, .duplicate);
    if (!rhythm) {
        button(ui, x, y, 82, "COPY SET", style.bright, false, .copy);
        button(ui, x + 88, y, 82, "PASTE SET", if (ui.row.clipboard == null) style.off else style.teal, false, .paste);
        button(ui, x + 188, y, 132, "FOLLOW CHORDS", style.lanes[2], row.follow_chords, .follow);
        ui.small(x + 326, y, 108, 22, "EDIT CHORDS", style.lanes[2], false, .{ .tab = .chords });
        if (ui.row.view.lens == .steps) ui.small(right - 126, y, 126, 22, if (ui.players.job != null) "PLAYERS  / MIDI" else "PLAYERS", 0xf2bc7f, ui.players.open, .{ .players = .toggle });
    }
    const external = s.engine.host != null or s.engine.follow.load(.acquire) or s.engine.synq.on();
    const hint = if (row.tempo != null and external)
        "External sync controls the tempo. The row BPM is saved."
    else if (row.tempo != null and (s.engine.on_stage.load(.acquire) != 0 or s.engine.queued_section.load(.acquire) != 0))
        "Stage controls the tempo. The row BPM is saved."
    else if (row.tempo != null and s.time.tempos.items.len > 0)
        "The timeline tempo map takes priority over row BPM."
    else if (row.follow_chords and !rhythm)
        if (s.chords.on()) "Song chords guide unpinned lanes in the row key." else "Waiting for a progression in CHORDS."
    else if (rhythm)
        "Drag BPM for launch tempo."
    else
        "Drag BPM for launch tempo. Hold Shift to adjust by 0.01 BPM.";
    for ([_]View.Lens{ .steps, .roll, .notes }, [_][]const u8{ "STEPS", "ROLL", "NOTES" }, 0..) |lens, word, i| {
        button(ui, x + 446 + @as(i32, @intCast(i)) * 62, y, 58, word, style.cv, ui.row.view.lens == lens, .{ .lens = lens });
    }
    if (ui.row.view.lens != .steps) sizes(ui, x + 640, y) else if (right - x - 780 > 0) g.text(.small, x + 642, y + 6, style.dim, style.fit(hint, style.small(right - x - 780)));
    g.rect(x, d.y + 86, right - x, 1, style.edge);
    const a = fieldOf(d);
    ui.within(a);
    defer ui.whole();
    if (ui.row.view.lens != .steps) View.draw(ui, s, a) else if (ui.players.open and a.w >= 920 and a.h >= 240) Ui.Players.draw(ui, s, a) else Ui.Chrono.draw(ui, s, a);
}
