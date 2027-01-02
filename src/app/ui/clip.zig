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
const score = @import("score.zig");
const editor = @import("curve.zig");
const Automation = @import("automation.zig");
const takes = @import("takes.zig");
const pins = @import("pins.zig");
const Spectra = @import("spectrogram.zig");
const Slicer = @import("../slicer.zig");
const Tools = @import("tools.zig");
const Segments = @import("segments.zig");
const Control = @import("control.zig");
const Tape = Module.Tape;
const ClipFx = @import("../../rack/clip_fx.zig");
const Area = style.Area;

const top = 28;
/// The knobs of an audio clip stand beside its picture, and so does the list of
/// what can be automated.
pub const side = 224;

/// What can be turned on an audio clip. The tempo is that of the chosen take, and
/// the last one is how long two takes sound together where one takes over.
pub const Handle = enum { tempo, gain, transpose, cents, fade, fade_in, fade_out, chop, stop, filter };
pub const handles = std.enums.EnumArray(Handle, Module.Param).init(.{
    .tempo = .{ .name = "BPM", .min = 2000, .max = 40000, .initial = 12000, .log = true, .digits = 2 },
    .gain = .{ .name = "GAIN DB", .min = -70, .max = 24, .initial = 0 },
    .transpose = .{ .name = "TRANSP", .min = -48, .max = 48, .initial = 0 },
    .cents = .{ .name = "CENTS", .min = -50, .max = 50, .initial = 0 },
    .fade_in = .{ .name = "IN %", .max = 1000, .initial = 0, .digits = 1 },
    .fade_out = .{ .name = "OUT %", .max = 1000, .initial = 0, .digits = 1 },
    .fade = .{ .name = "FADE MS", .min = 1, .max = Tape.Comp.longest, .initial = 10, .log = true },
    .chop = .{ .name = "CHOP", .max = ClipFx.chops.len - 1, .initial = 0 },
    .stop = .{ .name = "STOP", .max = ClipFx.stops.len - 1, .initial = 0 },
    .filter = .{ .name = "FILTER", .min = -100, .max = 100, .initial = 0 },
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
    switch (h) {
        .gain, .fade, .fade_in, .fade_out, .chop, .stop, .filter => {},
        .tempo, .transpose, .cents => c.version +%= 1,
    }
    s.commit();
}
const warps = [_][]const u8{ "Off", "Re-pitch", "Beats", "Tones", "Texture", "Mix" };
comptime {
    std.debug.assert(warps.len == std.enums.values(Tape.Warp).len);
}
pub fn nextWarp(s: *Session, by: i32) void {
    const c = s.sound() orelse return;
    c.warp = @fromBackingInt(@intCast(@mod(@as(i32, @backingInt(c.warp)) + by, @as(i32, warps.len))));
    c.version +%= 1;
    s.commit();
}
pub const Switch = enum { loop, reverse, inverted, shape };
pub fn flip(s: *Session, what: Switch) void {
    const c = s.sound() orelse return;
    switch (what) {
        .loop => c.loop = !c.loop,
        .reverse => c.reverse = !c.reverse,
        .inverted => c.inverted = !c.inverted,
        .shape => c.shape = switch (c.shape) {
            .linear => .smooth,
            .smooth => .power,
            .power => .linear,
        },
    }
    c.version +%= 1;
    s.commit();
}
/// Makes an audio clip as long as its sound.
pub fn fill(s: *Session) void {
    const c = s.sound() orelse return;
    s.setLength(@intFromFloat(@min(Tape.Clip.max_steps, @max(1, @round(c.whole(c.comp.open(), tempoOf(s)))))));
}
/// Turns the clip up or down so that its loudest place comes as near to full scale as
/// whole decibels allow, and never over it. The sound itself stays as it is.
pub fn normalize(ui: *Ui, s: *Session) void {
    const c = s.sound() orelse {
        ui.status = "Open an audio clip first.";
        return;
    };
    if (s.opened().?.recording()) {
        ui.status = "The clip is still being recorded.";
        return;
    }
    const Timeline = Session.Timeline;
    const peak = if (s.time.open) |id| blk: {
        const block = Timeline.at(s, Timeline.find(s, id) orelse return);
        const course = if (s.engine.measured.load(.monotonic) == 0) s.engine.course() else @import("../../rack/tempo.zig").Course{ .base = s.engine.speed() };
        break :blk c.loudestBetween(course, block.origin(), block.at, block.end());
    } else c.loudest(s.engine.speed());
    if (!(peak > 0)) {
        ui.status = "This clip is silent. There is nothing to normalize.";
        return;
    }
    // Test the actual multiplier used by Tape. Rounding a logarithm near a whole
    // decibel can leave a sample just above full scale.
    const limits = handles.getPtrConst(.gain);
    var want = limits.max;
    while (peak * @exp2(@as(f32, @floatFromInt(want)) / 6.0206) > 1) : (want -= 1) {
        if (want == limits.min) {
            set(s, .gain, want);
            ui.status = "Even at the lowest gain the clip is above full scale.";
            return;
        }
    }
    if (c.gain == want) {
        ui.status = "This clip is as loud as it can be without clipping.";
        return;
    }
    set(s, .gain, want);
    ui.status = if (want == 24) "The gain is at its limit of 24 dB. The clip is still below full scale." else "The loudest place of this clip is now just below full scale. Only its gain has changed.";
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
/// A drum assignment limits the generator, while hand-played parts on
/// other lanes still need their editor.
fn firstLane(c: *const Track.Clip, rhythm: bool) usize {
    if (!rhythm) return 0;
    for (c.notes()) |n| if (n.lane != Track.drum_lane) return 0;
    return Track.drum_lane;
}

/// What is on the buttons above the clip. The automation has a sheet, but
/// how wide its buttons are does not depend on it.
pub fn equip(t: *Tools, ui: *const Ui, s: *const Session, entry: *const Session.Slot, sheet: ?*const editor.Sheet) void {
    const piano = entry.body == .notes and ui.roll.on and !ui.tracker.on and !ui.score.on and !ui.auto.on;
    const play_width: i32 = if (piano) 34 else 56;
    if (s.time.front) {
        // The song plays from here on, or ends.
        const plays = s.where() != null;
        t.add(.{ .group = .clip, .least = play_width, .label = if (plays) "■" else "▶", .color = style.teal, .lit = plays, .action = if (plays) .play else .{ .timeline = .hear } });
    } else {
        const state = grid.look(s, s.open);
        t.add(.{ .group = .clip, .least = play_width, .label = if (state == .plays) "■" else "▶", .color = if (state == .waits) style.cv else style.teal, .lit = state == .plays, .action = if (state == .plays) .{ .stop = s.open.strip } else .{ .launch = s.open } });
    }
    t.add(.{ .group = .clip, .least = if (piano) 46 else 64, .label = "COPY", .action = .copy });
    t.add(.{ .group = .clip, .least = if (piano) 56 else 74, .label = "DELETE", .action = .delete });
    // In the clip as it first shows. The editors need their room for their own.
    const plain = !ui.auto.on and !ui.tracker.on and !ui.score.on and (entry.body == .sound or !ui.roll.on);
    if (plain and !s.time.front and s.time.open == null and ui.screen.w >= 1100) {
        t.add(.{ .group = .clip, .least = if (entry.at == .song) 56 else 68, .label = if (entry.at == .song) "LAUNCH" else t.print("AT {s}", .{entry.at.words()}), .color = if (entry.at == .song) style.dim else style.teal, .lit = entry.at != .song, .action = .at });
        const then = entry.then;
        t.add(.{ .group = .clip, .least = if (then.on()) 56 else 44, .label = if (then.on()) t.print("AFTER {d}×", .{then.after}) else "THEN", .color = if (then.on()) style.teal else style.dim, .lit = then.on(), .action = .{ .then = .after } });
        if (then.on()) {
            t.add(.{ .group = .clip, .least = 52, .label = t.upper(@tagName(then.first)), .color = style.teal, .action = .{ .then = .first } });
            t.add(.{ .group = .clip, .least = 40, .label = t.print("{d}%", .{then.odds}), .color = if (then.odds > 0) style.teal else style.dim, .action = .{ .then = .odds } });
            if (then.odds > 0) t.add(.{ .group = .clip, .least = 52, .label = t.upper(@tagName(then.second)), .color = style.teal, .action = .{ .then = .second } });
        }
    }
    // What of the clip is in sight.
    const sound = entry.body == .sound;
    const tracking = ui.tracker.on and !sound;
    const scoring = ui.score.on and !sound;
    if (!tracking and !scoring) {
        t.add(.{ .group = .view, .least = 74, .label = if (sound) "SOUND" else "NOTES", .color = if (sound) style.audio else style.teal, .lit = !ui.auto.on and (sound or ui.roll.on), .action = .roll });
        t.add(.{ .group = .view, .least = 90, .label = "AUTOMATE", .color = style.cv, .lit = ui.auto.on, .action = .automate });
    }
    const n: u32 = @intCast(steps(s));
    t.add(.{ .group = .length, .least = 42, .label = "/2", .action = .{ .times = .half } });
    t.add(.{ .group = .length, .least = 42, .label = "-", .action = .{ .longer = -1 } });
    t.add(.{ .group = .length, .least = 60, .label = t.print("{d}.{d}.{d}", .{ n / 16, n % 16 / 4, n % 4 }), .color = style.bright, .sort = .words });
    t.add(.{ .group = .length, .least = 42, .label = "+", .action = .{ .longer = 1 } });
    t.add(.{ .group = .length, .least = 42, .label = "×2", .action = .{ .times = .double } });
    if (ui.auto.on) return Automation.addTools(t, ui, s, sheet);
    switch (entry.body) {
        .notes => |*own| {
            const c = &own.clip;
            const rhythm = Ui.Chrono.rhythmOnly(s, s.open.strip);
            const first = firstLane(c, rhythm);
            if (tracking or scoring or ui.roll.on) for (chrono.Pattern.names, 0..) |name, i| {
                if (i < first) continue;
                t.add(.{ .group = .tools, .least = if (piano) 48 else 80, .label = t.upper(name), .color = style.lanes[i], .lit = i == s.lane(), .action = .{ .lane_of = i } });
            };
            const freeze: Tools.Item = .{ .group = .tools, .least = if (piano) 64 else 90, .label = "TO NOTES", .color = style.teal, .action = if (c.sequencer) .freeze else null };
            if (tracking) {
                t.add(.{ .group = .tools, .least = 116, .label = t.print("ROWS {s}", .{tracker.sizeName(ui)}), .action = .tracker_size, .apart = true });
                t.add(.{ .group = .tools, .least = 76, .label = t.print("STEP {d}", .{ui.tracker.step}), .action = .tracker_step });
                t.add(.{ .group = .tools, .least = 78, .label = "FOLLOW", .color = style.teal, .lit = ui.tracker.follow, .action = .tracker_follow });
                return t.add(freeze);
            }
            if (scoring) {
                score.equip(t, ui, s, c);
                return t.add(freeze);
            }
            if (ui.roll.on) {
                t.add(.{ .group = .tools, .least = 84, .label = t.print("GRID {s}", .{notes.stepName(ui)}), .action = .next_step, .apart = true });
                t.add(.{ .group = .tools, .least = 38, .label = "LEN-", .color = style.bright, .action = .{ .note_tool = .shorter } });
                t.add(.{ .group = .tools, .least = 38, .label = "LEN+", .color = style.bright, .action = .{ .note_tool = .longer } });
                // Unless there is room for all of them, a click on the first word turns to
                // the next ones. They are no wider, so that the rest stays where it is.
                const all = rhythm or ui.areas().detail.w - 32 >= notes.all_tools;
                for (std.enums.values(notes.Page), [_][]const u8{ "STABS", "EDIT", "ADD" }) |page, name| {
                    if (rhythm and page == .add) continue;
                    if (!all and ui.roll.page != page) continue;
                    t.add(.{ .group = .tools, .least = 42, .label = name, .color = if (page == .edit) style.bright else style.cv, .sort = if (all) .words else .button, .lit = !all, .action = if (all) null else .next_tools, .apart = true });
                    switch (page) {
                        .stabs => {
                            t.add(.{ .group = .tools, .least = 32, .label = "1/4", .color = style.cv, .action = .{ .note_tool = .quarters } });
                            t.add(.{ .group = .tools, .least = 54, .label = "OFFBEAT", .color = style.cv, .action = .{ .note_tool = .offbeats } });
                            t.add(.{ .group = .tools, .least = 42, .label = "3+3+2", .color = style.cv, .action = .{ .note_tool = .tresillo } });
                            t.add(.{ .group = .tools, .least = 42, .label = "CLAVE", .color = style.cv, .action = .{ .note_tool = .clave } });
                        },
                        .edit => {
                            if (!rhythm) t.add(.{ .group = .tools, .least = 52, .label = "LEGATO", .color = style.bright, .action = .{ .note_tool = .legato } });
                            t.add(.{ .group = .tools, .least = 58, .label = "REVERSE", .color = style.bright, .action = .{ .note_tool = .reverse } });
                            t.add(.{ .group = .tools, .least = 66, .label = "HUMANIZE", .color = style.bright, .action = .{ .note_tool = .humanize } });
                        },
                        .add => {
                            t.add(.{ .group = .tools, .least = 34, .label = "3RD", .color = style.cv, .action = .{ .note_tool = .third } });
                            t.add(.{ .group = .tools, .least = 34, .label = "5TH", .color = style.cv, .action = .{ .note_tool = .fifth } });
                            t.add(.{ .group = .tools, .least = 34, .label = "OCT", .color = style.cv, .action = .{ .note_tool = .octave } });
                        },
                    }
                }
                t.add(.{ .group = .tools, .least = 54, .label = "PADS", .color = style.teal, .lit = ui.favorites.open == c.id, .action = .{ .favorites = .toggle } });
                return t.add(freeze);
            }
            if (Ui.Chrono.single(s)) |lane| {
                const fixed = s.instrumentType(s.open.strip) == .drums;
                t.add(.{ .group = .tools, .least = 76, .label = Ui.Chrono.roleName(s, lane), .color = style.lanes[lane], .action = if (fixed) null else .{ .chrono = .{ .clip_role = Ui.Chrono.nextRole(s, lane) } } });
            }
            const seq: u32 = if (c.sequencer) style.dim else style.edge;
            var name: [32]u8 = undefined;
            t.add(.{ .group = .tools, .least = 38, .label = "←", .color = seq, .action = .{ .style = -1 } });
            t.add(.{ .group = .tools, .least = 96, .label = t.print("{s}", .{grid.styleName(own.style, &name)}), .color = if (c.sequencer) style.bright else style.dim, .sort = .words });
            t.add(.{ .group = .tools, .least = 38, .label = "→", .color = seq, .action = .{ .style = 1 } });
            t.add(.{ .group = .tools, .least = 64, .label = chrono.Flavor.part_names[@backingInt(own.part)], .color = seq, .action = .part });
            t.add(.{ .group = .tools, .least = 78, .label = "NEW SEED", .color = seq, .action = .seed });
            t.add(.{ .group = .tools, .least = 90, .label = "SEQUENCER", .color = style.teal, .lit = c.sequencer, .action = .sequencer });
            t.add(.{ .group = .tools, .least = 72, .label = "SNAP 16", .lit = s.snap, .action = .snap });
            t.add(.{ .group = .tools, .least = 62, .label = "CLEAR", .color = style.red, .action = if (Session.played(c)) .clear else null });
            // When the toolbar already wraps, the spare ends of its two rows
            // fit full key selectors. Short lanes keep their pitch range.
            if (Ui.Chrono.single(s) == null and !rhythm and c.sequencer and t.rows(ui.areas().detail.w - 32) == 2) {
                for ([_]Tools.Group{ .length, .tools }, 0..) |group, lane| {
                    t.add(.{ .group = group, .least = 284, .label = t.upper(chrono.Pattern.names[lane]), .apart = true, .sort = .own, .action = .{ .generator_key = .{ .lane = lane, .field = .toggle } } });
                }
                // With more buttons than usual there is no room, and the keys
                // stand in their lanes.
                if (!t.fits(ui.areas().detail.w - 32)) t.count -= 2;
            }
        },
        .sound => |*c| {
            const runs = Recorder.runOf(s, c.id) != null;
            if (ui.slicing == c.id) {
                t.add(.{ .group = .tools, .least = 60, .label = "SLICE AT", .color = style.bright, .sort = .words });
                for (std.enums.values(Slicer.Way), [_][]const u8{ "ATTACKS", "1/16", "1/8", "BEATS", "BARS", "PINS" }) |way, name| {
                    // As many as there are pads.
                    const pieces = Slicer.expect(c, way);
                    const label = if (pieces) |k| t.print("{s} · {d}", .{ name, k }) else name;
                    t.add(.{ .group = .tools, .least = 76, .label = label, .color = style.teal, .action = if (pieces) |k| (if (k > 1 and k <= Slicer.most) .{ .slice = way } else null) else .{ .slice = way } });
                }
                return t.add(.{ .group = .tools, .least = 60, .label = "CANCEL", .action = .{ .slice = null }, .apart = true });
            }
            if (ui.effects == c.id) {
                t.add(.{ .group = .tools, .least = 60, .label = "EFFECTS", .color = style.bright, .sort = .words });
                t.add(.{ .group = .tools, .least = 90, .label = t.print("CHOP {s}", .{ClipFx.chops[@intCast(c.chop)]}), .color = style.cv, .lit = c.chop != 0, .action = .{ .clip_knob = .chop } });
                t.add(.{ .group = .tools, .least = 90, .label = t.print("STOP {s}", .{ClipFx.stops[@intCast(c.stop)]}), .color = style.cv, .lit = c.stop != 0, .action = .{ .clip_knob = .stop } });
                t.add(.{ .group = .tools, .least = 90, .label = t.print("FILTER {d}", .{c.filter}), .color = style.cv, .lit = c.filter != 0, .action = .{ .clip_knob = .filter } });
                return t.add(.{ .group = .tools, .least = 60, .label = "DONE", .action = .clip_effects, .apart = true });
            }
            t.add(.{ .group = .tools, .least = 44, .label = "LOOP", .color = style.teal, .lit = c.loop, .action = .{ .turn_clip = .loop } });
            t.add(.{ .group = .tools, .least = 64, .label = "REVERSE", .color = style.teal, .lit = c.reverse, .action = .{ .turn_clip = .reverse } });
            t.add(.{ .group = .tools, .least = 56, .label = "INVERT", .color = style.audio, .lit = c.inverted, .action = .{ .turn_clip = .inverted } });
            for ([_]Handle{ .fade_in, .fade_out }) |h| {
                const amount: f32 = @floatFromInt(valueOf(c, h));
                t.add(.{ .group = .tools, .least = 80, .label = t.print("{s} {d:.1}%", .{ if (h == .fade_in) "IN" else "OUT", amount / 10 }), .color = style.audio, .action = .{ .clip_knob = h } });
            }
            t.add(.{ .group = .tools, .least = 58, .label = switch (c.shape) {
                .linear => "LINEAR",
                .smooth => "SMOOTH",
                .power => "POWER",
            }, .action = .{ .turn_clip = .shape } });
            t.add(.{ .group = .tools, .least = 56, .label = if (runs) "● END" else "● TAKE", .color = style.red, .lit = runs, .action = .{ .takes = .record } });
            t.add(.{ .group = .tools, .least = 76, .label = "AUTO WARP", .color = style.cv, .action = .{ .pins = .auto }, .apart = true });
            t.add(.{ .group = .tools, .least = 76, .label = "WARP EDIT", .action = .{ .warp_edit = .open } });
            t.add(.{ .group = .tools, .least = 48, .label = "SLICE", .color = style.teal, .action = .{ .slice = null } });
            t.add(.{ .group = .tools, .least = 32, .label = "FX", .color = style.cv, .lit = c.effects().any(), .action = .clip_effects });
            if (takes.shows(ui, s)) {
                for ([_][]const u8{ "SPLIT", "JOIN", "TIDY", "FLATTEN" }, [_]Session.Takes.Deed{ .split, .join, .tidy, .flatten }, 0..) |label, deed, i| t.add(.{ .group = .tools, .least = if (deed == .flatten) 64 else 48, .label = label, .action = .{ .takes = deed }, .apart = i == 0 });
                return;
            }
            // What can be done with the pin that is chosen, in place of what is for all.
            if (pins.chosen(ui, s)) {
                t.add(.{ .group = .tools, .least = 84, .label = "BEAT ONE", .color = style.bright, .action = .{ .pins = .one }, .apart = true });
                t.add(.{ .group = .tools, .least = 70, .label = "FROM HERE", .color = style.bright, .action = .{ .pins = .onward } });
                t.add(.{ .group = .tools, .least = 62, .label = "STRAIGHT", .color = style.bright, .action = .{ .pins = .straight } });
                return;
            }
            t.add(.{ .group = .tools, .least = 88, .label = "WHOLE SOUND", .action = .fill_clip, .apart = true });
            t.add(.{ .group = .tools, .least = 64, .label = "TO GRID", .action = .{ .pins = .fit } });
            t.add(.{ .group = .tools, .least = 64, .label = "NO PINS", .color = style.cv, .action = if (c.comp.open().pins != null) .{ .pins = .clear } else null });
            // A narrow window leaves this one to the menu.
            t.add(.{ .group = .tools, .least = 74, .label = "NORMALIZE", .color = style.audio, .action = .normalize_clip });
            if (!t.fits(ui.areas().detail.w - 32)) t.count -= 1;
        },
    }
}
/// The place below the buttons and the segments, where the ruler begins.
pub fn under(ui: *const Ui, s: *const Session) i32 {
    const d = ui.areas().detail;
    if (s.time.write_song) {
        var t = Tools{};
        songTools(&t, ui, s, null);
        return d.y + top + t.rows(d.w - 32) * Tools.row_h;
    }
    var rows: i32 = 1;
    if (s.opened()) |entry| if (!entry.recording()) {
        var t = Tools{};
        equip(&t, ui, s, entry, null);
        rows = t.rows(d.w - 32);
    };
    return d.y + top + rows * Tools.row_h + if (Segments.shows(s)) @as(i32, Segments.h + 4) else 0;
}
/// Where the notes or the sound are.
pub fn roll(ui: *const Ui, s: *const Session) Area {
    const d = ui.areas().detail;
    const left: i32 = if (s.time.write_song and ui.view == .timeline) @max(side, Ui.Timeline.shape(ui).field.x - d.x) else if (takes.shows(ui, s)) side + takes.heads else if (s.sound() != null or Automation.shows(ui, s)) side else if (rolls(ui, s)) notes.keys_w + 8 else 16;
    const base = under(ui, s);
    const y = base + Ui.Favorites.dockedHeight(ui, s, base) + 20;
    return .{ .x = d.x + left, .y = y, .w = d.w - left - 16, .h = d.y + d.h - y - 8 };
}
/// Whether the open clip is shown as a piano roll.
pub fn rolls(ui: *const Ui, s: *const Session) bool {
    return ui.roll.on and !ui.listed() and !ui.auto.on and s.slot() != null;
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
    if (s.time.write_song) return .{ .left = @as(f64, @floatFromInt(roll(ui, s).x * 2)) - ui.timeline.from * ui.timeline.per, .per = ui.timeline.per };
    // It stays while the mouse changes the length.
    if (ui.drag == .length) return ui.drag.length;
    const r = roll(ui, s);
    const per = @as(f64, @floatFromInt(r.w * 2)) / (seen(ui, s) * Track.ticks_per_step);
    const from: f64 = if (Segments.chosen(ui, s)) |i| @floatFromInt(@as(i32, @intCast(i)) * Segments.long(ui, s)) else ui.sight.from;
    return .{ .left = @as(f64, @floatFromInt(r.x * 2)) - from * Track.ticks_per_step * per, .per = per };
}
/// Sixteenths in sight.
fn seen(ui: *const Ui, s: *const Session) f64 {
    if (Segments.chosen(ui, s) != null) return @floatFromInt(Segments.long(ui, s));
    return @as(f64, @floatFromInt(span(s))) / ui.sight.zoom;
}
/// From a segment to the free view, with the same time in sight.
fn free(ui: *Ui, s: *const Session) void {
    const i = Segments.chosen(ui, s) orelse return;
    const long = Segments.long(ui, s);
    ui.segments.at = null;
    ui.segments.follow = false;
    ui.sight.zoom = @max(1, @as(f64, @floatFromInt(span(s))) / @as(f64, @floatFromInt(long)));
    ui.sight.from = @floatFromInt(@as(i32, @intCast(i)) * long);
}
/// In sixteenths.
pub fn scroll(ui: *Ui, s: *const Session, by: f64) void {
    if (by != 0) free(ui, s) else if (Segments.chosen(ui, s) != null) return;
    ui.sight.from = std.math.clamp(ui.sight.from + by, 0, @as(f64, @floatFromInt(span(s))) - seen(ui, s));
}
/// The time under the mouse stays where it is.
pub fn zoom(ui: *Ui, s: *const Session, x: i32, by: f64) void {
    if (s.time.write_song) return Ui.Timeline.zoom(ui, s, x, by);
    free(ui, s);
    const r = roll(ui, s);
    const at = std.math.clamp(x, r.x, r.x + r.w);
    const tick = scale(ui, s).tickAt(at);
    ui.sight.zoom = std.math.clamp(ui.sight.zoom * by, 1, @max(1, @as(f64, @floatFromInt(span(s))) / 4));
    scroll(ui, s, (tick - scale(ui, s).tickAt(at)) / Track.ticks_per_step);
}
pub fn wheel(ui: *Ui, s: *const Session, dx: i32, dy: i32) void {
    if (s.time.write_song) return Ui.Timeline.scroll(ui, s, @as(f64, @floatFromInt(if (@abs(dx) > @abs(dy)) dx else dy)) * 2 / ui.timeline.per, 0);
    if (@abs(dx) > @abs(dy)) return if (Segments.chosen(ui, s) != null) Segments.wheel(ui, s, dx) else scroll(ui, s, @as(f64, @floatFromInt(dx)) * 2 / scale(ui, s).per / Track.ticks_per_step);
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
/// Song tick of the open clip's first step, including the part trimmed off
/// a block. A running clip reports its actual launch from the audio thread.
pub fn songOrigin(s: *const Session) i64 {
    if (s.engine.where() != null) if (s.opened()) |selected| {
        const id, const began = s.strip().current();
        if (id == selected.id()) return began;
    };
    if (s.time.front) {
        const block = Session.Timeline.find(s, s.time.open orelse return 0) orelse return 0;
        return Session.Timeline.at(s, block).origin();
    }
    return 0;
}

fn songTools(t: *Tools, ui: *const Ui, s: *const Session, a: ?*const @import("curve.zig").Sheet) void {
    t.add(.{ .group = .view, .least = 96, .label = "SONG AUTO", .lit = true, .color = style.cv, .action = .song_lanes });
    Automation.addTools(t, ui, s, a);
    t.add(.{ .group = .tools, .least = 63, .label = "RANGE", .lit = ui.auto.span != null, .action = .lane_range });
    t.add(.{ .group = .tools, .least = 68, .label = "SMOOTH", .action = if (ui.auto.span != null) .lane_smooth else null });
    t.add(.{ .group = .tools, .least = 62, .label = "RESET", .action = if (ui.auto.span != null) .lane_reset else null });
}
pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const d = ui.areas().detail;
    Automation.follow(ui, s);
    if (s.time.write_song) {
        g.rect(d.x, d.y + top - 2, d.w, d.h - top + 2, style.back);
        const lane = Automation.sheet(ui, s) orelse return;
        var tools = Tools{};
        songTools(&tools, ui, s, &lane);
        tools.place(d.x + 16, d.y + top, d.w - 32);
        tools.draw(ui);
        if (tools.own()) |at| Automation.drawStart(ui, s, at, &lane);
        const k = scale(ui, s);
        const z = lane.z;
        ui.within(.{ .x = z.x, .y = z.y - 19, .w = z.w, .h = 19 });
        ui.hit(z.x, z.y - 19, z.w, 19, .lane_cursor);
        var tick = s.time.meters.at(@intFromFloat(ui.timeline.from)).start;
        var last_x: i32 = -100;
        var num: [16]u8 = undefined;
        while (@as(f64, @floatFromInt(tick)) < k.tickAt(z.x + z.w) and tick < Session.Timeline.longest) {
            const b = s.time.meters.at(tick);
            const left = @divFloor(k.x(@floatFromInt(tick)), 2);
            if (left >= last_x + 42) {
                g.text(.small, left + 2, z.y - 16, style.dim, style.print(&num, "{d}", .{b.number + 1}));
                last_x = left;
            }
            tick = b.end;
        }
        ui.whole();
        return Automation.draw(ui, s);
    }
    const id = if (s.opened()) |c| c.id() else 0;
    if (ui.sight.id != id) {
        ui.sight = .{ .id = id };
        ui.segments.at = null;
        notes.center(ui, s);
        Control.meet(ui, s);
    }
    Segments.go(ui, s);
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
                wide(ui, x, y, 160, "+ NEW CLIP", style.teal, false, .new_clip);
                // Keep the prompt with its action even when the note roll has no height.
                const below = y + Tools.button_h + 8;
                const beside = below + 18 > d.y + d.h;
                const left = if (beside) x + 172 else x;
                const hint = if (lined) "Select a timeline clip or double-click an empty space to create one." else "Empty MIDI slot. Click + NEW CLIP or double-click a slot in the grid.";
                g.text(.body, left, if (beside) y + 8 else below, style.bright, style.fit(hint, style.body(@max(0, d.x + d.w - left - 8))));
            },
            .audio => {
                wide(ui, x, y, 118, "OPEN A SOUND", style.audio, false, .open_sound);
                const runs = Session.Trail.coming(s, s.open.strip, 0) != null;
                wide(ui, x + 126, y, 82, if (runs) "● END" else "● RECORD", style.red, runs, .record);
                wide(ui, x + 214, y, 24, "←", style.dim, false, .{ .source = .{ .strip = s.open.strip, .by = -1 } });
                var name: [@import("../../rack/label.zig").room + 8]u8 = undefined;
                g.center(.body, x + 311, y + 15, style.bright, style.fit(style.print(&buf, "from {s}", .{Recorder.sourceName(s, s.open.strip, &name)}), style.body(138)), 0);
                wide(ui, x + 384, y, 24, "→", style.dim, false, .{ .source = .{ .strip = s.open.strip, .by = 1 } });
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
        wide(ui, x, y, 84, if (ends) "ENDS" else "● END", style.red, !ends, .{ .launch = s.open });
        wide(ui, x + 90, y, 82, "DELETE", style.dim, false, .delete);
        var name: [@import("../../rack/label.zig").room + 8]u8 = undefined;
        g.text(.body, x + 188, y + 9, style.bright, style.print(&buf, "Records from {s}. {s}", .{ Recorder.sourceName(s, s.open.strip, &name), if (live.heard.load(.monotonic) == 0) "It begins with the next bar." else if (ends) "It ends with this bar." else "It goes round when it ends." }));
        drawRuler(ui, s, r, style.red);
        return drawWave(ui, s, c, r, style.red);
    }
    const sheet = if (ui.auto.on) Automation.sheet(ui, s) else null;
    var t = Tools{};
    equip(&t, ui, s, entry, if (sheet) |*z| z else null);
    t.place(x, y, d.w - 32);
    t.draw(ui);
    if (sheet) |*z| if (t.own()) |at| Automation.drawStart(ui, s, at, z);
    const below = under(ui, s);
    if (Segments.shows(s)) Segments.draw(ui, s, x, below - Segments.h - 4, d.w - 32);
    if (ui.tracker.on and entry.body == .notes) return tracker.draw(ui, s, &entry.body.notes.clip);
    if (ui.score.on and entry.body == .notes) return score.draw(ui, s, &entry.body.notes.clip);
    drawRuler(ui, s, r, color);
    if (ui.auto.on) return Automation.draw(ui, s);
    switch (entry.body) {
        .notes => |*own| if (ui.roll.on) notes.draw(ui, s, &own.clip) else {
            for (t.items[0..t.count]) |item| {
                if (item.sort != .own) continue;
                const lane = item.action.?.generator_key.lane;
                const right = item.at.x + item.at.w;
                g.text(.small, right - 280, item.at.y + 9, style.lanes[lane], item.label);
                keyTools(ui, s, lane, right - 231, item.at.y + 4);
            }
            drawNotes(ui, s, own, r, t.own() == null);
        },
        .sound => |*c| {
            drawKnobs(ui, c, x, below + 6, takes.shows(ui, s));
            // When the toolbar wraps, keep Starling's editing controls
            // accessible in the space below the separation buttons.
            const space = d.y + d.h - below;
            const roomy = space >= 204;
            Ui.Streams.draw(ui, c, x, below + @as(i32, if (roomy) 122 else 98), roomy);
            Ui.Birds.draw(ui, s, c, x, below + @as(i32, if (roomy) 166 else if (space >= 174) 139 else 122), space >= 174);
            if (takes.shows(ui, s)) return takes.draw(ui, s, c);
            drawWave(ui, s, c, r, color);
        },
    }
}
fn wide(ui: *Ui, x: i32, y: i32, w: i32, label: []const u8, color: u32, lit: bool, action: Ui.Action) void {
    ui.plate(x, y, w, Tools.button_h, .body, label, color, lit, action);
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
    if (ui.sight.zoom > 1 and Segments.chosen(ui, s) == null) {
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
    if (s.time.write_song) {
        while (@as(f64, @floatFromInt(by)) * k.per < 16) by *= 2;
        var at = s.time.meters.grid(@intFromFloat(ui.timeline.from), by)[0];
        while (@as(f64, @floatFromInt(at)) <= k.tickAt(a.x + a.w) and at < Session.Timeline.longest) {
            g.fine(k.x(@floatFromInt(at)), a.y * 2, 1, a.h * 2, if (s.time.meters.at(at).start == at) style.dim else style.edge);
            at = s.time.meters.grid(at, by)[1];
        }
        return;
    }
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
        if (h == .fade_in or h == .fade_out or h == .fade and !several) continue;
        // These have their places among the tools.
        if (h == .chop or h == .stop or h == .filter) continue;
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
            .gain, .fade, .fade_in, .fade_out, .chop, .stop, .filter => true,
        };
        panel.knob(ui, left + panel.unit / 2, line, says, if (turning) style.bright else style.dim, if (spec.min < 0 and h != .gain) style.share(spec, 0) else 0, style.share(spec, v), if (used) style.audio else style.edge);
        ui.hit(left, line, panel.unit, 50, .{ .clip_knob = h });
    }
}
/// What the open clip plays, dimly behind something else.
pub fn shadow(ui: *Ui, s: *const Session, r: Area) void {
    const entry = s.opened() orelse return;
    switch (entry.body) {
        .sound => |*c| heard(ui, s, c, r, Screen.mix(style.deep, 0xffffff, 1, 12), Screen.mix(style.deep, 0xffffff, 1, 40), null),
        .notes => |*own| {
            const c = &own.clip;
            const start = passOf(s, c) * c.length();
            const written = ui.work.sequenceAt(c, passOf(s, c), songOrigin(s));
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
    // A take that is still being recorded has nothing to take apart yet.
    const into = if (ui.spectra.on and !c.record) ui.spectra.begin(s.engine.alloc, r.w) else null;
    heard(ui, s, c, r, color, style.edge, into);
    if (into != null) ui.spectra.draw(&ui.screen, r);
    pins.draw(ui, s, c, r);
    drawHead(ui, s, r);
    if (!c.record and r.h >= 60 and r.w >= 120) ui.small(r.x + r.w - 52, r.y + r.h - 20, 50, 18, "SPEC", if (ui.spectra.on) style.bright else style.dim, ui.spectra.on, .spectrogram);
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
    if (r.h >= 90 and r.w >= 100) ui.small(x - 34, mid + 22, 68, 18, "FIND IT…", style.bright, false, .{ .find_sound = @import("../lost.zig").number(y.path) });
}
/// What is heard of the takes, and in another color what a single one still has
/// behind the end of the clip. A spectrogram is not painted here: what each place plays
/// is gathered for it.
fn heard(ui: *Ui, s: *const Session, c: *const Tape.Clip, r: Area, color: u32, rest: u32, into: ?*Spectra.Data) void {
    const n = c.sections();
    for (0..n) |k| {
        const part = c.section(k);
        const i = c.comp.parts[part.part].take;
        if (i >= c.comp.count) continue;
        const x = &c.comp.takes[i];
        const y = x.sound orelse continue;
        var what = Stretch{ .from = part.from, .to = part.to, .alone = n == 1, .into = into };
        // Only the audio thread knows what comes after that.
        if (c.record) what.limit = y.live.heard.load(.acquire);
        if (into) |d| d.faint = x.muted;
        wave(ui, s, c, x, r, what, if (x.muted) rest else color);
        if (n > 1) continue;
        what.from = part.to;
        what.to = null;
        if (into) |d| d.faint = true;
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
    ramp: ?struct { course: @import("../../rack/tempo.zig").Course, origin: f64, rate: f64 } = null,
    /// Where the frames of each place go, if they are wanted instead of a waveform.
    into: ?*Spectra.Data = null,

    fn offset(part: Stretch, tick: f64, pace: f64) f64 {
        if (part.ramp) |r| {
            const begin = r.origin + @as(f64, @floatFromInt(part.from));
            return part.ahead + r.course.seconds(begin, r.origin + tick) * r.rate;
        }
        return tick * pace + part.ahead;
    }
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
        piece.ahead = course.seconds(start, @floatFromInt(one)) * rate;
        if (n < course.steps.len and course.steps[n].ramp) {
            piece.ramp = .{ .course = course, .origin = start, .rate = rate };
        } else piece.ahead -= @as(f64, @floatFromInt(one - place)) * c.pace(x, tempo);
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
        const a = Tape.Pins.frameOf(list, start + way * part.offset(left, pace));
        const b = Tape.Pins.frameOf(list, start + way * part.offset(left + 1 / k.per, pace));
        const from: i64 = @intFromFloat(@floor(@min(a, b)));
        const to: i64 = @intFromFloat(@floor(@max(a, b)));
        if (from >= length or to < 0) continue;
        const level = loud * c.envelope(left / @as(f64, @floatFromInt(c.length())));
        if (part.into) |d| {
            d.add(i, y, from, @min(to, length), level);
            continue;
        }
        const p = y.peaks(from, @min(to, length));
        const hi: i32 = @intFromFloat(@min(1, @max(p[0] * level, p[1] * level)) * tall);
        const lo: i32 = @intFromFloat(@max(-1, @min(p[0] * level, p[1] * level)) * tall);
        g.fine(r.x * 2 + i, mid - hi, 1, @max(1, hi - lo), color);
    }
}
/// Where the clip plays.
pub fn drawHead(ui: *Ui, s: *const Session, r: Area) void {
    if (s.time.write_song) {
        const tick = s.engine.place() orelse return;
        return ui.screen.fine(scale(ui, s).x(tick), r.y * 2, 3, r.h * 2, style.bright);
    }
    const at = s.where() orelse return;
    const long: f64 = @floatFromInt(s.opened().?.length());
    ui.screen.fine(scale(ui, s).x(@mod(at, long)), r.y * 2, 3, r.h * 2, if (s.recording()) style.red else style.bright);
}
pub const GeneratorKey = struct {
    lane: usize,
    field: enum { toggle, root, scale },
    by: i8 = 0,
};

pub fn keyPress(ui: *Ui, s: *Session, action: GeneratorKey) void {
    const c = &(s.slot() orelse return).clip;
    if (action.lane >= c.pattern.keys.len or !Ui.Chrono.permitsLane(s, action.lane)) return;
    const slot = &c.pattern.keys[action.lane];
    var key = slot.* orelse chrono.Pattern.Key{ .tonic = c.settings.root, .scale = c.settings.scale };
    switch (action.field) {
        .toggle => {},
        .root => key.tonic = @intCast(@mod(@as(i16, key.tonic) + action.by, @as(i16, chrono.music.roots.len))),
        .scale => key.scale = @intCast(@mod(@as(i16, key.scale) + action.by, @as(i16, chrono.music.scales.len))),
    }
    slot.* = if (action.field == .toggle and slot.* != null) null else key;
    c.version +%= 1;
    s.commit();
    ui.status = if (slot.* == null) "Following the clip key and chords." else "Using this lane's own key. Click OWN to follow the clip again.";
}

/// The same key selector in the clip overview and the Chrono step editor.
pub fn keyTools(ui: *Ui, s: *const Session, lane: usize, x: i32, y: i32) void {
    keyToolsAt(ui, s, lane, x, y, 22);
}

fn keyToolsAt(ui: *Ui, s: *const Session, lane: usize, x: i32, y: i32, h: i32) void {
    const c = &(s.slot() orelse return).clip;
    if (lane >= c.pattern.keys.len) return;
    const own = c.pattern.keys[lane] != null;
    const key = c.pattern.settingsFor(c.settings, lane);
    const color = style.lanes[lane];
    const g = &ui.screen;
    const middle = y + @divTrunc(h, 2);
    g.rect(x, y, 231, h, style.panel);
    ui.small(x, y, 40, h, if (own) "OWN" else "FOLLOW", color, own, .{ .generator_key = .{ .lane = lane, .field = .toggle } });
    ui.small(x + 42, y, 18, h, "-", color, false, .{ .generator_key = .{ .lane = lane, .field = .root, .by = -1 } });
    g.center(.small, x + 69, middle, style.bright, chrono.music.roots[key.root], 0);
    ui.small(x + 78, y, 18, h, "+", color, false, .{ .generator_key = .{ .lane = lane, .field = .root, .by = 1 } });
    ui.small(x + 98, y, 18, h, "-", color, false, .{ .generator_key = .{ .lane = lane, .field = .scale, .by = -1 } });
    g.center(.small, x + 164, middle, style.bright, style.fit(chrono.music.scales[key.scale], 16), 0);
    ui.small(x + 213, y, 18, h, "+", color, false, .{ .generator_key = .{ .lane = lane, .field = .scale, .by = 1 } });
}

test "generator keys in the clip editor follow, pin, survive a new seed and undo independently" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const s = t.s;
    const initial = s.slot().?.clip.settings;
    const keys = &s.slot().?.clip.pattern.keys;
    try std.testing.expect(keys[0] == null and keys[1] == null);
    try t.click(.{ .generator_key = .{ .lane = 0, .field = .root, .by = 1 } });
    try std.testing.expectEqual((initial.root + 1) % 12, keys[0].?.tonic);
    try std.testing.expectEqual(initial.scale, keys[0].?.scale);
    try std.testing.expect(keys[1] == null);
    try t.click(.{ .generator_key = .{ .lane = 1, .field = .scale, .by = -1 } });
    try std.testing.expectEqual(initial.root, keys[1].?.tonic);
    try std.testing.expectEqual(@mod(@as(i16, initial.scale) - 1, @as(i16, chrono.music.scales.len)), keys[1].?.scale);
    const pinned = keys.*;
    try t.click(.seed);
    try std.testing.expectEqual(pinned, keys.*);
    try s.history.mark(s);
    try t.click(.{ .generator_key = .{ .lane = 0, .field = .toggle } });
    try std.testing.expect(keys[0] == null and keys[1] != null);
    try std.testing.expect(try s.history.undo(s));
    try std.testing.expectEqual(pinned, s.slot().?.clip.pattern.keys);
}

test "generator keys stay usable in the smallest clip pane and clear the other controls" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    t.s.setLength(128);
    try t.click(.{ .pane = .minimum });
    for ([_]i32{ Screen.least.w, 1280, 1440 }) |width| {
        t.ui.screen.resize(width, Screen.least.h);
        t.ui.draw(t.s);
        const r = roll(t.ui, t.s);
        var controls: usize = 0;
        const hits = t.ui.hits[0..t.ui.count];
        for (hits) |hit| {
            if (hit.action != .generator_key) continue;
            controls += 1;
            const a = hit.at;
            try std.testing.expect(a.w >= 18 and a.h >= 18);
            try std.testing.expect(a.x + a.w <= width - 16);
            if (width == Screen.least.w) try std.testing.expect(a.y + a.h <= r.y);
            for (hits) |other| {
                if (other.action == .notes_of or std.meta.eql(hit.action, other.action)) continue;
                try std.testing.expect(a.cut(other.at) == null);
            }
        }
        try std.testing.expectEqual(10, controls);
    }
}

/// The time around the clip that is playing, just as the audio thread hears it.
fn drawNotes(ui: *Ui, s: *const Session, own: *const Session.Notes, r: Area, keys_in_lanes: bool) void {
    const g = &ui.screen;
    const c = &own.clip;
    const at = s.where();
    const long = c.length();
    const start = passOf(s, c) * long;
    const written = ui.work.sequenceAt(c, passOf(s, c), songOrigin(s));
    const rhythm = Ui.Chrono.rhythmOnly(s, s.open.strip);
    const first = firstLane(c, rhythm);
    const focus = Ui.Chrono.single(s);
    var visible: u4 = if (focus) |l| @as(u4, 1) << l else if (first == Track.drum_lane) 8 else 15;
    for (c.notes()) |n| visible |= @as(u4, 1) << n.lane;
    for (written) |n| visible |= @as(u4, 1) << @intCast(n.lane);
    const lane_h = @divTrunc(r.h, @as(i32, @popCount(visible)));
    ui.within(r);
    lines(ui, s, r, Track.ticks_per_step);
    var line = Line{ .g = g, .scale = scale(ui, s), .now = if (at) |t| t - @as(f64, @floatFromInt(start)) else null, .tall = lane_h * 2 };
    var row: i32 = 0;
    for (0..Track.lanes) |lane| {
        if (visible & (@as(u4, 1) << @intCast(lane)) == 0) continue;
        const y = r.y + row * lane_h;
        row += 1;
        if (lane > first) g.fine(r.x * 2, y * 2, r.w * 2, 1, style.edge);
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
        const key_height = if ((focus == null or focus.? == lane) and !rhythm and keys_in_lanes and c.sequencer and lane < c.pattern.keys.len) @min(22, lane_h - 11) else 0;
        const reserve = @max(0, key_height - 14);
        line.top = y + reserve;
        line.tall = (lane_h - reserve) * 2;
        line.lo = 127;
        line.hi = 0;
        for (written) |n| if (n.lane == lane) line.widen(n.pitch);
        for (c.notes()) |n| if (n.lane == lane) line.widen(n.pitch);
        for (written) |n| if (n.lane == lane) line.note(n.pitch, n.tick - start, @min(n.end - start, long), Screen.mix(style.panel, style.lanes[lane], 60 + @as(u32, n.velocity), 187));
        for (c.notes()) |n| if (n.lane == lane) line.note(n.pitch, n.start, if (n.start < long) @min(n.start + n.length, long) else n.start + n.length, if (n.start < long) style.bright else style.edge);
        const off = c.silent >> @intCast(lane) & 1 != 0;
        g.text(.small, r.x + 5, y + 1, if (!off and lane == s.lane()) style.lanes[lane] else style.dim, chrono.Pattern.names[lane]);
        if ((focus != null and focus.? != lane) or (rhythm and lane != Track.drum_lane)) continue;
        ui.hit(r.x, y, 48, 15, .{ .voice = lane });
        if (off) g.text(.small, r.x + 50, y + 1, style.dim, "off") else if (c.sequencer) {
            g.text(.small, r.x + 50, y + 1, style.dim, chrono.Flavor.alternate_names[lane][own.takes[lane]]);
            ui.hit(r.x + 48, y, 48, 15, .{ .take = lane });
        }
        if (key_height > 0) keyToolsAt(ui, s, lane, r.x + 100, y, key_height);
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
