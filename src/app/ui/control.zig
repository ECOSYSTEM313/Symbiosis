//! A game controller on the open MIDI clip. The cross walks through the grid one step
//! and one key at a time, A writes a note or carries the one under the cursor, B takes
//! notes away, and the bumpers turn from one segment of the loop to the next. With
//! Menu it leaves the clip and walks through the clips of the song instead.
//!
//! | | in the piano roll | in the tracker |
//! |---|---|---|
//! | Cross, left stick | one step, one key | one row, one field |
//! | Right stick | a beat, an octave | a column, a beat |
//! | A | writes; held, it moves | writes; held, it turns the field |
//! | B | takes away, also a whole stroke | takes away |
//! | Y held | length and velocity | length and velocity |
//! | X | play and stop | play and stop |
//! | LB RB, LT RT | segment, lane | segment, lane |
//! | View, Menu | undo, out to the clips | undo, out to the clips |
//! | Left, right stick pressed | grid, record | rows, record |
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Track = @import("../../rack/track.zig");
const Drum = @import("../../rack/drum.zig");
const Gamepad = @import("../gamepad.zig");
const style = @import("style.zig");
const clip = @import("clip.zig");
const notes = @import("notes.zig");
const Tracker = @import("tracker.zig");
const Segments = @import("segments.zig");
const Control = @This();
const Buttons = Gamepad.Buttons;

/// The controller was used last, and not the mouse. Then its cursor shows.
active: bool = false,
id: usize = 0,
before: Buttons = .{},
/// Whatever is held now was already held when nobody listened.
stale: bool = false,
/// It walks through the clips, although one of them is open below.
out: bool = false,
/// The key of the cursor. Its time is where notes are pasted.
key: i32 = 60,
velocity: u7 = 100,
hold: ?Hold = null,
cross: Repeat = .{},
left: Repeat = .{},
right: Repeat = .{},
words: [96]u8 = undefined,

/// What a held button does to the cursor's note.
const Hold = struct {
    what: enum { carry, shape, sweep },
    clip: u32,
    /// The number of the note when it was taken, and how far it went since.
    index: usize = 0,
    over: i32 = 0,
    up: i32 = 0,
};
/// Fires once when a direction is pressed, and again and again while it stays.
const Repeat = struct {
    way: [2]i32 = .{ 0, 0 },
    wait: f32 = 0,
    fn pull(r: *Repeat, way: [2]i32, first: f32, then: f32, dt: f32) [2]i32 {
        defer r.way = way;
        if (way[0] == 0 and way[1] == 0) return way;
        if (!std.meta.eql(way, r.way)) {
            r.wait = first;
            // Only what is new. Letting go of one of two directions is no step.
            return .{ if (way[0] == r.way[0]) 0 else way[0], if (way[1] == r.way[1]) 0 else way[1] };
        }
        r.wait -= dt;
        if (r.wait > 0) return .{ 0, 0 };
        r.wait = @max(r.wait + then, 0);
        return way;
    }
};
/// A stick as a direction. It has to come back some way before it can count again.
fn wayOf(at: [2]f32, was: [2]i32) [2]i32 {
    var out: [2]i32 = undefined;
    for (&out, at, was) |*o, v, w| o.* = if (@abs(v) < @as(f32, if (w == 0) 0.55 else 0.4)) 0 else if (v > 0) 1 else -1;
    // Hardly anybody pushes a stick straight to one side.
    if (out[0] != 0 and out[1] != 0) {
        if (@abs(at[0]) > 1.6 * @abs(at[1])) out[1] = 0 else if (@abs(at[1]) > 1.6 * @abs(at[0])) out[0] = 0;
    }
    return out;
}

const Place = enum { roll, tracker, clips };
fn placeOf(ui: *const Ui, s: *const Session) Place {
    if (ui.control.out or !ui.low or ui.tab != .clip or ui.auto.on or s.slot() == null) return .clips;
    return if (ui.tracker.on) .tracker else if (ui.score.on) .clips else if (ui.roll.on) .roll else .clips;
}
/// The key under the cursor, if there is one to be shown.
pub fn cursor(ui: *const Ui, s: *const Session) ?i32 {
    return if (ui.control.active and placeOf(ui, s) == .roll) ui.control.key else null;
}
pub fn holds(c: *const Control) bool {
    return c.hold != null;
}

/// What the controller looks like now, and how many seconds after the last time.
/// Whether that changed anything.
pub fn update(ui: *Ui, s: *Session, pad: Gamepad.State, dt: f32) bool {
    const c = &ui.control;
    if (pad.id != c.id) {
        const had = c.id != 0;
        end(ui, s);
        c.* = .{ .id = pad.id, .key = c.key, .velocity = c.velocity, .stale = true };
        if (pad.id == 0) {
            if (had) ui.status = "The controller is gone.";
        } else ui.status = "A controller is connected. Its cross walks through the notes of a clip, and A writes them.";
        return true;
    }
    if (pad.id == 0) return false;
    if (c.stale) {
        c.before = pad.held;
        c.stale = @as(u16, @bitCast(pad.held)) != 0;
        return false;
    }
    // Somebody else has the clip in hand.
    if (ui.preferences.current != null or ui.typing != .none or ui.drag != .none) {
        end(ui, s);
        c.stale = true;
        return false;
    }
    const now: u16 = @bitCast(pad.held);
    const was: u16 = @bitCast(c.before);
    const pressed: Buttons = @bitCast(now & ~was);
    const released: Buttons = @bitCast(was & ~now);
    c.before = pad.held;
    const h = pad.held;
    // Two opposite directions at once are none.
    const step = c.cross.pull(.{ @as(i32, @intFromBool(h.right)) - @intFromBool(h.left), @as(i32, @intFromBool(h.up)) - @intFromBool(h.down) }, 0.32, 0.075, dt);
    // The further a stick is pushed, the faster it goes.
    const push = std.math.clamp((@max(@abs(pad.left[0]), @abs(pad.left[1])) - 0.4) / 0.6, 0, 1);
    const glide = c.left.pull(wayOf(pad.left, c.left.way), 0.26, 0.16 - 0.115 * push, dt);
    const far = c.right.pull(wayOf(pad.right, c.right.way), 0.32, 0.16, dt);
    const go = [2]i32{ std.math.clamp(step[0] + glide[0], -1, 1), std.math.clamp(step[1] + glide[1], -1, 1) };
    if (now == was and go[0] == 0 and go[1] == 0 and far[0] == 0 and far[1] == 0) return false;
    if (!c.active and placeOf(ui, s) == .roll) meet(ui, s);
    c.active = true;
    // What was said stays until something else happens. Letting go is nothing else.
    if (now & ~was != 0 or go[0] != 0 or go[1] != 0 or far[0] != 0 or far[1] != 0) ui.status = "";
    // Another clip may be open by now, or none.
    if (c.hold) |x| if (s.slot() == null or s.slot().?.clip.id != x.clip) end(ui, s);

    if (pressed.view) {
        end(ui, s);
        ui.command(s, .undo);
    }
    if (pressed.x) ui.playOrStop(s);
    if (pressed.r3) ui.say(s.record());
    switch (placeOf(ui, s)) {
        .clips => clips(ui, s, pressed, go),
        .roll => roll(ui, s, pressed, released, go, far),
        .tracker => tracker(ui, s, pressed, released, go, far),
    }
    // A gesture ends with the button that began it.
    if (c.hold == null) ui.mark(s);
    return true;
}
/// Lets go of what a button holds.
pub fn end(ui: *Ui, s: *Session) void {
    const x = ui.control.hold orelse return;
    ui.control.hold = null;
    notes.letGo(ui, s);
    Tracker.letGo(ui, s);
    if (x.what == .carry) notes.settle(s);
    ui.mark(s);
}
/// The mouse is there, or the window is not in front any more.
pub fn yield(ui: *Ui, s: *Session) void {
    end(ui, s);
    ui.control.active = false;
    ui.control.stale = ui.control.id != 0;
}

/// Through the clips of the grid or of the timeline.
fn clips(ui: *Ui, s: *Session, pressed: Buttons, go: [2]i32) void {
    if (ui.view_locked and (ui.view == .dj or ui.view == .rack or ui.view == .lab)) return;
    if (go[0] != 0 or go[1] != 0) {
        if (ui.view == .lab or ui.view == .rack) ui.visit(s, ui.page);
        ui.step(s, go[0], -go[1]);
    }
    if (pressed.y) ui.start(s);
    if (!pressed.a and !pressed.menu) return;
    if (ui.view_locked and (!ui.low or ui.tab != .clip)) return;
    if (s.opened() == null and s.strip().sort() == .midi) ui.command(s, .new_clip);
    if (s.slot() == null) {
        ui.status = "The controller edits the notes of MIDI clips.";
        return;
    }
    const c = &ui.control;
    c.out = false;
    ui.low = true;
    ui.tab = .clip;
    if (ui.auto.on) ui.automate(s, false);
    if (!ui.tracker.on and !ui.roll.on) ui.unroll(s, true);
    ui.focus = if (ui.tracker.on) .tracker else .notes;
    meet(ui, s);
    clamp(ui, s);
}

/// Keeps the cursor on the clip and in sight.
fn clamp(ui: *Ui, s: *const Session) void {
    const c = &ui.control;
    const n = &ui.roll;
    const long: u32 = @intCast(s.slot().?.clip.length());
    if (n.at >= long) n.at = (long - 1) / notes.stepOf(ui) * notes.stepOf(ui);
    c.key = std.math.clamp(c.key, 0, 127);
    const see = notes.visible(ui, s);
    if (c.key < n.low) notes.scroll(ui, s, c.key - n.low);
    if (c.key >= n.low + see) notes.scroll(ui, s, c.key - n.low - see + 1);
    if (Segments.chosen(ui, s) != null) {
        ui.segments.at = Segments.of(ui, s, n.at);
        // The hand leads now, and not the song.
        ui.segments.follow = false;
        return;
    }
    // Seen by the mouse's own zoom, it stays inside of the picture.
    const r = clip.roll(ui, s);
    const k = clip.scale(ui, s);
    const from = k.tickAt(r.x);
    const to = k.tickAt(r.x + r.w);
    const at: f64 = @floatFromInt(n.at);
    // A long step can fill several screens. Keep its start visible instead
    // of alternating between the two ends on every controller update.
    const by = @min(to - from, @as(f64, @floatFromInt(notes.stepOf(ui))));
    if (at < from) clip.scroll(ui, s, (at - from) / Track.ticks_per_step) else if (at + by > to) clip.scroll(ui, s, (at + by - to) / Track.ticks_per_step);
}
/// The cursor comes to the keys in sight, and not the other way round.
pub fn meet(ui: *Ui, s: *const Session) void {
    ui.control.key = std.math.clamp(ui.control.key, ui.roll.low, ui.roll.low + notes.visible(ui, s) - 1);
}
/// Steps of the grid. A loop goes around at its ends.
fn walk(ui: *Ui, s: *const Session, by: i32) void {
    if (by == 0) return;
    const step = notes.stepOf(ui);
    const long: u32 = @intCast(s.slot().?.clip.length());
    const n: i32 = @intCast((long + step - 1) / step);
    const at: i32 = @intCast(ui.roll.at / step);
    // From between two lines, the one before it is the first step back.
    const back = @intFromBool(by < 0 and ui.roll.at % step != 0);
    ui.roll.at = @as(u32, @intCast(@mod(at + by + back, n))) * step;
    ui.roll.whole = false;
}
fn roll(ui: *Ui, s: *Session, pressed: Buttons, released: Buttons, go: [2]i32, far: [2]i32) void {
    const c = &ui.control;
    ui.focus = .notes;
    if (c.hold) |x| switch (x.what) {
        .carry => if (released.a) end(ui, s),
        .shape => if (released.y) end(ui, s),
        .sweep => if (released.b) end(ui, s),
    };
    if (pressed.menu) {
        end(ui, s);
        c.out = true;
        ui.status = "The cross goes through the clips. A opens one, Y launches it.";
        return;
    }
    if (pressed.lb or pressed.rb) {
        end(ui, s);
        turn(ui, s, if (pressed.lb) -1 else 1);
    }
    if (pressed.lt or pressed.rt) {
        end(ui, s);
        lane(s, if (pressed.lt) -1 else 1);
        notes.center(ui, s);
        meet(ui, s);
    }
    if (pressed.l3) {
        end(ui, s);
        notes.nextStep(ui);
        ui.status = style.print(&c.words, "GRID {s}", .{notes.stepName(ui)});
    }
    const beat: i32 = @intCast(@max(1, 4 * Track.ticks_per_step / notes.stepOf(ui)));
    const across = go[0] + far[0] * beat;
    const up = go[1] + 12 * far[1];
    if (c.hold == null) {
        const found = notes.under(ui, s, c.key);
        if (pressed.a) {
            const i = found orelse notes.add(ui, s, @intCast(c.key), c.velocity) orelse return clamp(ui, s);
            take(ui, s, .carry, i);
        } else if (pressed.y) {
            if (found) |i| take(ui, s, .shape, i) else ui.status = "Y held changes the length and the velocity of a note. Put the cursor on one first.";
        } else if (pressed.b) {
            c.hold = .{ .what = .sweep, .clip = s.slot().?.clip.id };
        }
    }
    const moved = across != 0 or up != 0;
    if (c.hold) |*x| switch (x.what) {
        .carry, .shape => if (moved) {
            const step: f64 = @floatFromInt(notes.stepOf(ui));
            const over = @as(f64, @floatFromInt(x.over + across)) * step;
            if (x.what == .carry) {
                notes.shift(ui, s, .move, x.index, over, x.up + up, 0);
            } else {
                // Both at once, one after the other from how the note was.
                x.over += across;
                x.up += up;
                notes.shift(ui, s, .stretch, x.index, over, 0, @floatFromInt(4 * x.up));
            }
            if (notes.marked(s)) |m| {
                if (x.what == .carry) {
                    // What an end of the clip or of the keys did not let through does not count.
                    const base = ui.roll.base[x.index];
                    x.over = @intFromFloat(@round((@as(f64, @floatFromInt(m.start)) - @as(f64, @floatFromInt(base.start))) / step));
                    x.up = @as(i32, m.pitch) - base.pitch;
                    ui.roll.at = m.start;
                    c.key = m.pitch;
                } else {
                    const base = ui.roll.base[x.index];
                    // Neither does what is louder than loud.
                    x.up = @divTrunc(@as(i32, m.velocity) - base.velocity, 4);
                    x.over = @intFromFloat(@round((@as(f64, @floatFromInt(m.length)) - @as(f64, @floatFromInt(base.length))) / step));
                    c.velocity = m.velocity;
                }
            }
        },
        .sweep => {
            walk(ui, s, across);
            c.key = std.math.clamp(c.key + up, 0, 127);
            if (notes.under(ui, s, c.key)) |i| notes.remove(s, i);
        },
    } else if (moved) {
        walk(ui, s, across);
        c.key += up;
    }
    clamp(ui, s);
    if (c.hold != null and c.hold.?.what != .sweep) if (notes.marked(s)) |m| {
        ui.status = style.print(&c.words, "{s}{d} at {d}.{d}.{d}, {d:.2} beats long, velocity {d}", .{ notes.names[m.pitch % 12], @as(i32, m.pitch / 12) - 1, m.start / Track.bar + 1, m.start % Track.bar / 960 + 1, m.start % 960 / Track.ticks_per_step + 1, @as(f64, @floatFromInt(m.length)) / 960, m.velocity });
    };
}
fn take(ui: *Ui, s: *Session, what: @FieldType(Hold, "what"), i: usize) void {
    ui.control.hold = .{ .what = what, .clip = s.slot().?.clip.id, .index = i };
    notes.take(ui, s, i);
}
/// The cursor stays as far into the segment as it was.
fn turn(ui: *Ui, s: *Session, by: i32) void {
    const long = Segments.start(ui, s, 1);
    const inside = ui.roll.at % long;
    const row = ui.tracker.row * Tracker.rowTicks(ui) % long;
    ui.segments.follow = false;
    if (ui.tracker.on) ui.tracker.follow = false;
    Segments.turn(ui, s, by);
    if (!Segments.shows(s)) return;
    if (ui.tracker.on) Tracker.goTo(ui, s, ui.roll.at + row) else {
        ui.roll.at += inside;
        ui.roll.whole = false;
    }
}
fn lane(s: *Session, by: i32) void {
    s.pickLane(@intCast(@mod(@as(i32, @intCast(s.lane())) + by, Track.lanes)));
}

fn tracker(ui: *Ui, s: *Session, pressed: Buttons, released: Buttons, go: [2]i32, far: [2]i32) void {
    const c = &ui.control;
    ui.focus = .tracker;
    Tracker.settle(ui, s);
    if (c.hold) |x| if (x.what == .carry and released.a or x.what == .shape and released.y) end(ui, s);
    if (pressed.menu) {
        end(ui, s);
        c.out = true;
        ui.status = "The cross goes through the clips. A opens one, Y launches it.";
        return;
    }
    if (pressed.lb or pressed.rb) {
        end(ui, s);
        turn(ui, s, if (pressed.lb) -1 else 1);
    }
    if (pressed.lt or pressed.rt) {
        end(ui, s);
        lane(s, if (pressed.lt) -1 else 1);
        Tracker.settle(ui, s);
    }
    if (pressed.l3) {
        end(ui, s);
        Tracker.nextSize(ui);
        ui.status = style.print(&c.words, "ROWS {s}", .{Tracker.sizeName(ui)});
    }
    if (c.hold == null) {
        if (pressed.b) return Tracker.erase(ui, s);
        if (pressed.a or pressed.y) {
            if (Tracker.chosen(ui, s) == null) {
                if (pressed.y) {
                    ui.status = "Y held changes the length and the velocity of a note. Put the cursor on one first.";
                    return;
                }
                if (!Tracker.put(ui, s, if (Tracker.drums(s)) @intCast(Drum.first_key + ui.tracker.column) else @intCast(c.key), c.velocity)) return;
            }
            const m = Tracker.noteHere(ui, s).?;
            c.hold = .{ .what = if (pressed.a) .carry else .shape, .clip = s.slot().?.clip.id };
            Tracker.hear(ui, s, m.pitch, m.velocity);
        }
    }
    if (c.hold) |x| {
        if (x.what == .shape) {
            if (go[1] + far[1] != 0) Tracker.turn(ui, s, .vel, 4 * go[1] + 16 * far[1]);
            if (go[0] + far[0] != 0) Tracker.turn(ui, s, .length, go[0] + 4 * far[0]);
        } else {
            const much: i32 = if (ui.tracker.field == .note) 12 else 10;
            const by = go[1] + much * (go[0] + far[1]);
            if (by != 0) Tracker.turn(ui, s, ui.tracker.field, by);
        }
        const m = Tracker.noteHere(ui, s) orelse return;
        if (!Tracker.drums(s)) {
            if (ui.tracker.held != m.pitch) Tracker.hear(ui, s, m.pitch, m.velocity);
            c.key = m.pitch;
        }
        c.velocity = m.velocity;
        return;
    }
    // The hand leads now, and not the song.
    if (go[0] != 0 or go[1] != 0 or far[0] != 0 or far[1] != 0) ui.tracker.follow = false;
    if (go[1] != 0 or far[1] != 0) Tracker.walk(ui, s, -go[1], -far[1]);
    if (go[0] != 0) Tracker.across(ui, s, go[0]);
    if (far[0] != 0) Tracker.sideways(ui, s, far[0]);
}

/// What the buttons do now, for the foot of the window.
pub fn hint(ui: *const Ui, s: *const Session) []const u8 {
    return switch (placeOf(ui, s)) {
        .clips => "Controller: the cross goes through the clips, A opens one, Y launches it, X plays and stops, View undoes.",
        .roll => "Controller: A writes and carries, B takes away, Y held: length and velocity. LB RB segment, LT RT lane, X plays, View undoes, Menu: clips.",
        .tracker => "Controller: A writes, held it turns the field. B takes away, Y held: length and velocity. LB RB segment, LT RT lane, X plays, Menu: clips.",
    };
}
