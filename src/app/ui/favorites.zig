//! Per-clip performance pads. Gesture state belongs to the window. Voicings
//! and the two input switches belong to the MIDI clip.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Midi = @import("../midi.zig");
const Track = @import("../../rack/track.zig");
const Chord = @import("theory").Chord;
const style = @import("style.zig");
const chrono = @import("clip");
const notes = @import("notes.zig");
const Pad = Track.Favorites.Pad;
const letters = "ASDFGHJK";
const Mode = enum { play, store, write, clear };
pub const Press = union(enum) { toggle, face, mode: Mode, pad: u3, live, sequence, lane };

open: ?u32 = null,
mode: Mode = .play,
keyboard: [8]bool = @splat(false),
pointer: ?u3 = null,

pub fn visible(ui: *const Ui, s: *const Session) bool {
    if (!ui.low or ui.tab != .clip or s.time.write_song or !Ui.clip.rolls(ui, s)) return false;
    return ui.favorites.open == (s.slot() orelse return false).clip.id;
}

/// Compact panes use the full space under the toolbar. In a taller pane
/// reserve a strip above the roll so selection and capture can alternate.
pub fn dockedHeight(ui: *const Ui, s: *const Session, top: i32) i32 {
    if (!visible(ui, s)) return 0;
    const d = ui.areas().detail;
    const room = d.y + d.h - top;
    return if (room >= 224) std.math.clamp(@divTrunc(room, 3), 116, 170) else 0;
}

fn letter(ch: u16) ?u3 {
    if (ch >= 128) return null;
    return @intCast(std.mem.findScalar(u8, letters, std.ascii.toUpper(@intCast(ch))) orelse return null);
}

fn send(s: *Session, index: u3, on: bool, strength: u7) bool {
    return s.engine.typed.push(.{ .time = Midi.now(), .on = on, .pitch = 60 + @as(u7, index), .velocity = if (on) strength else 0 });
}

/// Mouse and computer keys share a trigger. Release only after both let go.
pub fn key(ui: *Ui, s: *Session, ch: u16) bool {
    const v = &ui.favorites;
    if (ch == 0x1b and visible(ui, s)) {
        press(ui, s, .toggle);
        return true;
    }
    if (!visible(ui, s) and !ui.keys.on) return false;
    const n = letter(ch) orelse return false;
    const bank = &(s.slot() orelse return false).clip.favorites;
    if (!bank.on) return false;
    if (!v.keyboard[n] and bank.pads[n].count > 0) v.keyboard[n] = v.pointer == n or send(s, n, true, ui.keys.velocity);
    return true;
}
pub fn release(ui: *Ui, s: *Session, ch: u16) bool {
    const n = letter(ch) orelse return false;
    if (!ui.favorites.keyboard[n]) return false;
    ui.favorites.keyboard[n] = false;
    if (ui.favorites.pointer != n) _ = send(s, n, false, 0);
    return true;
}
pub fn lift(ui: *Ui, s: *Session) void {
    const n = ui.favorites.pointer orelse return;
    ui.favorites.pointer = null;
    if (!ui.favorites.keyboard[n]) _ = send(s, n, false, 0);
}
pub fn end(ui: *Ui, s: *Session) void {
    lift(ui, s);
    for (letters) |ch| _ = release(ui, s, ch);
}

fn addNote(pad: *Pad, pitch: u7, velocity: u7) !void {
    for (pad.pitches[0..pad.count], 0..) |other, i| if (other == pitch) {
        pad.velocities[i] = @max(pad.velocities[i], velocity);
        return;
    };
    if (!pad.add(pitch, velocity)) return error.TooManyVoices;
}

/// Prefer exactly the pitches and dynamics the musician selected. Without a
/// selection take the chord sounding under the cursor, including Chrono.
fn capture(ui: *Ui, s: *const Session, c: *const Track.Clip) !Pad {
    var pad = Pad{};
    for (c.notes()) |m| if (m.marked and m.lane == s.lane()) try addNote(&pad, m.pitch, m.velocity);
    if (pad.count != 0) return pad;
    const at = @min(ui.roll.at, @as(u32, @intCast(c.length() - 1)));
    for (c.notes()) |m| if (m.lane == s.lane() and m.start <= at and m.length > at - m.start) try addNote(&pad, m.pitch, m.velocity);
    const pass = Ui.clip.passOf(s, c);
    const tick = pass * c.length() + at;
    const origin = Ui.clip.songOrigin(s);
    if (c.sequencer) {
        for (ui.work.sequenceAt(c, pass, origin)) |m| {
            if (m.lane == 2 and m.tick <= tick and m.end > tick) try addNote(&pad, m.pitch, m.velocity);
        }
    }
    if (pad.count > 0) return pad;
    const harmony = if (c.scene_chords.on()) &c.scene_chords else &s.chords;
    const found = harmony.chordAt(@floatFromInt(origin + tick)) orelse return error.NoChord;
    const chord = if (c.scene_chords.on()) c.inRow(found) else found;
    if (chord.bass) |bass| try addNote(&pad, 36 + @as(u7, bass), 96);
    for (chord.tones()) |tone| try addNote(&pad, 48 + @as(u7, chord.root) + tone[0], 96);
    return pad;
}

fn write(ui: *Ui, s: *Session, c: *Track.Clip, pad: *const Pad) void {
    if (pad.count == 0) return;
    const at = ui.roll.at;
    if (at >= c.length() or c.count + pad.count > c.played.len) {
        ui.status = "There is no room for that chord in this clip.";
        return;
    }
    const length = @min(notes.stepOf(ui), @as(u32, @intCast(c.length())) - at);
    for (c.notes()) |m| {
        if (m.start >= at + length) break;
        if (m.lane != s.lane() or m.start + m.length <= at) continue;
        if (std.mem.findScalar(u7, pad.pitches[0..pad.count], m.pitch) != null) {
            ui.status = "A note of this chord is already here. Move the cursor or clear that note first.";
            return;
        }
    }
    for (c.played[0..c.count]) |*m| m.marked = false;
    for (0..pad.count) |i| {
        if (!c.add(.{ .lane = @intCast(s.lane()), .start = at, .length = length, .pitch = pad.pitches[i], .velocity = pad.velocities[i], .marked = true })) unreachable;
    }
    ui.roll.at += length;
    s.commit();
    ui.status = "Wrote the chord on the current lane. Its notes are selected.";
}

pub fn press(ui: *Ui, s: *Session, p: Press) void {
    if (!Ui.clip.rolls(ui, s)) return;
    const c = &(s.slot() orelse return).clip;
    const bank = &c.favorites;
    const v = &ui.favorites;
    ui.focus = .notes;
    if (p == .toggle) {
        end(ui, s);
        v.mode = .play;
        v.open = if (v.open == c.id) null else c.id;
        if (dockedHeight(ui, s, Ui.clip.under(ui, s)) != 0) notes.center(ui, s);
        return;
    }
    if (v.open != c.id) return;
    switch (p) {
        .face, .toggle => return,
        .mode => |mode| {
            v.mode = if (v.mode == mode) .play else mode;
            return;
        },
        .live => {
            ui.letGo(s);
            bank.on = !bank.on;
            if (bank.on and bank.lane == 2) bank.lane = s.outputLane(s.open.strip, 2);
        },
        .sequence => {
            bank.sequence = !bank.sequence;
            if (bank.sequence) {
                c.sequencer = true;
                if (bank.lane == 2) bank.lane = s.outputLane(s.open.strip, 2);
            }
        },
        .lane => bank.lane +%= 1,
        .pad => |index| {
            const pad = &bank.pads[index];
            switch (v.mode) {
                .clear => {
                    pad.* = .{};
                    v.mode = .play;
                },
                .write => return write(ui, s, c, pad),
                .play => {
                    if (pad.count == 0) {
                        ui.status = "Select a voicing or place the cursor on a chord. Choose STORE, then a pad.";
                    } else if (bank.on) {
                        lift(ui, s);
                        if (v.keyboard[index] or send(s, index, true, 127)) v.pointer = index;
                    } else {
                        ui.trial.play(s, pad.pitches[0..pad.count], pad.velocities[0]);
                    }
                    return;
                },
                .store => {
                    const captured = capture(ui, s, c) catch |err| {
                        ui.status = if (err == error.TooManyVoices) "A pad holds up to 16 different pitches." else "Choose notes in the active lane or place the cursor over a chord.";
                        return;
                    };
                    pad.* = captured;
                    v.mode = .play;
                    ui.status = "Chord stored. Click the pad to hear it or enable LIVE to perform.";
                },
            }
        },
    }
    c.version +%= 1;
    s.commit();
}

fn caption(p: *const Pad, buf: *[48]u8) []const u8 {
    if (p.count == 0) return "EMPTY";
    var weights: [12]f32 = @splat(0);
    for (p.pitches[0..p.count]) |pitch| weights[pitch % 12] = 1;
    var guesses: [1]Chord.Match = undefined;
    if (p.count > 1 and Chord.find(&weights, @intCast(p.pitches[0] % 12), null, &guesses).len != 0) {
        var text: [Chord.longest]u8 = undefined;
        return style.print(buf, "{s}", .{guesses[0].chord.text(.{}, &text)});
    }
    return Ui.Tracker.pitchName(buf, p.pitches[0]);
}
fn button(ui: *Ui, x: i32, y: i32, w: i32, text: []const u8, lit: bool, action: Press) void {
    ui.small(x, y, w, 22, text, style.lanes[2], lit, .{ .favorites = action });
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const c = &(s.slot() orelse return).clip;
    const bank = &c.favorites;
    const v = &ui.favorites;
    const d = ui.areas().detail;
    const top = @min(Ui.clip.under(ui, s), d.y + d.h - 88);
    const x = d.x + 16;
    const width = d.w - 32;
    const docked = dockedHeight(ui, s, top);
    const height = if (docked != 0) docked else d.y + d.h - top;
    const g = &ui.screen;
    g.rect(d.x, top, d.w, height, style.back);
    ui.hit(d.x, top, d.w, height, .{ .favorites = .face });
    g.text(.small, x, top + 7, style.lanes[2], "CHORD PADS");
    const modes = [_][]const u8{ "PLAY", "STORE", "WRITE", "CLEAR" };
    for (modes, 0..) |label, i| {
        const mode: Mode = @fromBackingInt(@intCast(i));
        button(ui, x + 86 + @as(i32, @intCast(i)) * 62, top + 1, 58, label, v.mode == mode, .{ .mode = mode });
    }
    button(ui, x + 352, top + 1, 112, "LIVE  C4–G4", bank.on, .live);
    button(ui, x + 470, top + 1, 138, "DRUM SEQ  36–43", bank.sequence, .sequence);
    var buf: [48]u8 = undefined;
    button(ui, x + 614, top + 1, 134, style.print(&buf, "OUT  {s}", .{chrono.Pattern.names[bank.lane]}), false, .lane);
    button(ui, x + width - 62, top + 1, 62, "CLOSE", false, .toggle);
    const y = top + 29;
    const h = @min(160, height - @as(i32, if (height >= 116) 58 else 36));
    for (&bank.pads, 0..) |*pad, i| {
        const k: i32 = @intCast(i);
        const at = x + @divTrunc(width * k, 8);
        const w = @divTrunc(width * (k + 1), 8) - (at - x) - 5;
        const lit = v.keyboard[i] or v.pointer == @as(u3, @intCast(i));
        const color: u32 = if (pad.count != 0) style.lanes[2] else style.dim;
        g.rect(at, y, w, h, if (lit) color else style.panel);
        g.frame(at, y, w, h, if (v.mode == .clear) style.red else color);
        const ink: u32 = if (lit) style.back else color;
        g.text(.small, at + 7, y + 6, ink, style.print(&buf, "{d}  {c}   {s}4", .{ i + 1, letters[i], chrono.music.roots[i] }));
        g.center(.body, at + @divTrunc(w, 2), y + @divTrunc(h, 2) + 6, if (lit) style.back else if (pad.count > 0) style.bright else style.off, style.fit(caption(pad, &buf), style.body(w - 8)), 0);
        if (pad.count > 0 and h >= 78) {
            var left: [8]u8 = undefined;
            g.text(.small, at + 7, y + h - 17, ink, style.print(&buf, "{s}   {d} tones", .{ Ui.Tracker.pitchName(&left, pad.pitches[0]), pad.count }));
        }
        ui.hit(at, y, w, h, .{ .favorites = .{ .pad = @intCast(i) } });
    }
    const help = switch (v.mode) {
        .store => "Tap a pad to save the selected notes or the chord at the cursor. A filled pad will be replaced.",
        .write => "Tap a pad to write a chord at the cursor and advance one grid step.",
        .clear => "Tap the pad you want to clear.",
        .play => if (bank.on) "Play A S D F G H J K, MIDI 60–67 or pads 36–43. DRUM SEQ uses the drum lane as a trigger." else "Select a chord in NOTES. Press STORE then a pad. Enable LIVE for computer keys and MIDI.",
    };
    if (height >= 116) g.text(.small, x, y + h + 7, style.dim, help);
}
