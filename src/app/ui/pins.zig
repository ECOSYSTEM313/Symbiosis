//! The pins of the open sound clip, on top of its picture: where something begins to
//! sound, and which beats somebody has put where they belong. What can be done with them
//! is in `app/pins.zig`.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const style = @import("style.zig");
const clip = @import("clip.zig");
const Pins = Session.Pins;
const Align = Session.Align;
const Tape = Module.Tape;
const Take = Tape.Comp.Take;
const Area = style.Area;
const step = Track.ticks_per_step;

/// The pin that the keys are about: its clip, the number of its take, and its frame.
pub const Chosen = struct { clip: u32, take: u16, frame: i64 };
/// The mouse holds that one. Where its beat was, and where the mouse went down.
pub const Grip = struct { pin: Chosen, tick: f64, x: i32, moved: bool = false };
/// Everything to the grid, no pins at all, or the beats found anew. The others are about
/// the chosen pin: the clip begins there, the beats behind it are found anew, or the
/// sound goes evenly from there to the last pin.
pub const Deed = enum { fit, clear, auto, one, onward, straight };

/// The tick from which a take that is played backwards is counted.
fn turned(c: *const Tape.Clip, x: *const Take, tempo: f64) f64 {
    const long: f64 = @floatFromInt(c.length());
    const y = x.sound orelse return long;
    return if (c.sections() == 1) @min(long, c.tickAt(x, tempo, @floatFromInt(y.frames.len))) else long;
}
/// The tick of a frame, as the clip is seen.
fn seen(s: *const Session, c: *const Tape.Clip, x: *const Take, frame: f64) f64 {
    const tempo = clip.tempoOf(s);
    const at = c.tickAt(x, tempo, frame);
    return if (c.reverse) turned(c, x, tempo) - at else at;
}
/// Where the pin is by now, if it is still there.
fn find(s: *const Session, p: Chosen) ?struct { clip: *Tape.Clip, take: u8, index: usize } {
    const c = s.sound() orelse return null;
    if (c.id != p.clip) return null;
    const i = c.comp.find(p.take) orelse return null;
    return .{ .clip = c, .take = i, .index = Pins.find(&c.comp.takes[i], p.frame) orelse return null };
}
/// Whether a button is about the chosen one.
pub fn about(action: Ui.Action) bool {
    return switch (action) {
        .pins => |what| what == .one or what == .onward or what == .straight,
        else => false,
    };
}
/// Whether the keys are about one.
pub fn chosen(ui: *const Ui, s: *const Session) bool {
    return ui.low and ui.tab == .clip and if (ui.pinned) |p| find(s, p) != null else false;
}

/// A second click where the sound is: what begins to sound near there is pinned, or with
/// Shift just this place. The mouse can go on with it.
pub fn add(ui: *Ui, s: *Session, x: i32) void {
    const c = s.sound() orelse return;
    const take = c.comp.chosen;
    const t = &c.comp.takes[take];
    const y = t.sound orelse return;
    if (y.frames.len == 0) return;
    const k = clip.scale(ui, s);
    const tempo = clip.tempoOf(s);
    const tick = k.tickAt(x);
    var frame: i64 = @intFromFloat(@round(c.frameAt(t, tempo, if (c.reverse) turned(c, t, tempo) - tick else tick)));
    frame = std.math.clamp(frame, 0, @as(i64, @intCast(y.frames.len)) - 1);
    if (!ui.fine) {
        var best: i32 = 9;
        for (y.onsets) |o| {
            const far: i32 = @intCast(@min(1000, @abs(k.x(seen(s, c, t, @floatFromInt(o))) - x * 2)));
            if (@divTrunc(far, 2) >= best) continue;
            best = @divTrunc(far, 2);
            frame = o;
        }
    }
    _ = Pins.add(s, c, take, frame) catch |e| return ui.say(e);
    grab(ui, s, .{ .clip = c.id, .take = t.number, .frame = frame }, x);
}
/// The mouse takes one, or takes it away with a second click.
pub fn touch(ui: *Ui, s: *Session, n: usize, x: i32, twice: bool) void {
    const c = s.sound() orelse return;
    const t = c.comp.open();
    if (n >= t.list().len) return;
    if (twice) return ui.say(Pins.drop(s, c, c.comp.chosen, n));
    grab(ui, s, .{ .clip = c.id, .take = t.number, .frame = t.list()[n].frame }, x);
}
fn grab(ui: *Ui, s: *Session, p: Chosen, x: i32) void {
    const q = find(s, p) orelse return;
    const t = &q.clip.comp.takes[q.take];
    ui.pinned = p;
    ui.drag = .{ .pin = .{ .pin = p, .tick = seen(s, q.clip, t, @floatFromInt(p.frame)), .x = x } };
    report(ui, s, p);
}
fn report(ui: *Ui, s: *const Session, p: Chosen) void {
    const q = find(s, p) orelse return;
    const t = &q.clip.comp.takes[q.take];
    const frame: f64 = @floatFromInt(p.frame);
    const rate = (t.sound orelse return).rate;
    ui.status = style.print(&ui.timeline.words, "Source {d:.2} ms  Frame {d}  Clip tick {d:.2}   Shift moves freely. Delete removes the pin.", .{ frame * 1000 / rate, p.frame, seen(s, q.clip, t, frame) });
}
pub fn move(ui: *Ui, s: *Session, x: i32) void {
    const g = &ui.drag.pin;
    if (!g.moved and @abs(x - g.x) < 3) return;
    g.moved = true;
    const to = g.tick + @as(f64, @floatFromInt(x - g.x)) * 2 / clip.scale(ui, s).per;
    put(ui, s, g.pin, if (ui.fine) to else @round(to / step) * step);
}
fn put(ui: *Ui, s: *Session, p: Chosen, tick: f64) void {
    const q = find(s, p) orelse {
        ui.drag = .none;
        return;
    };
    const t = &q.clip.comp.takes[q.take];
    Pins.move(s, q.clip, q.take, q.index, if (q.clip.reverse) turned(q.clip, t, clip.tempoOf(s)) - tick else tick) catch |e| return ui.say(e);
    report(ui, s, p);
}
/// An arrow: to the next sixteenth, or with Shift a little.
pub fn nudge(ui: *Ui, s: *Session, by: i32, little: bool) void {
    const p = ui.pinned orelse return;
    const q = find(s, p) orelse return;
    const at = seen(s, q.clip, &q.clip.comp.takes[q.take], @floatFromInt(p.frame));
    const way: f64 = @floatFromInt(by);
    if (little) return put(ui, s, p, at + way * step / 24);
    put(ui, s, p, (if (by > 0) @floor(at / step + 1.001) else @ceil(at / step - 1.001)) * step);
}
/// Delete, while one is chosen.
pub fn remove(ui: *Ui, s: *Session) void {
    const q = find(s, ui.pinned orelse return) orelse return;
    ui.pinned = null;
    ui.say(Pins.drop(s, q.clip, q.take, q.index));
}
pub fn press(ui: *Ui, s: *Session, what: Deed) void {
    const c = s.sound() orelse return ui.say(error.NoSoundClip);
    const p = if (ui.pinned) |p| find(s, p) else null;
    switch (what) {
        .one, .onward, .straight => {
            const q = p orelse return;
            switch (what) {
                .one => {
                    Align.first(s, c, q.take, q.index);
                    ui.status = "The clip begins with this beat.";
                },
                .onward => {
                    const n = Align.onward(s, c, q.take, q.index) catch |e| return ui.say(e);
                    ui.status = style.print(&ui.timeline.words, "The beats behind this pin are found anew. {d} pin{s} hold{s} them.", .{ n, if (n == 1) "" else "s", if (n == 1) "s" else "" });
                },
                else => {
                    Align.straight(s, c, q.take, q.index) catch |e| return ui.say(e);
                    ui.status = "From here the sound goes evenly to the last pin. Drag that one if the end is not in time.";
                },
            }
            return;
        },
        else => ui.pinned = null,
    }
    switch (what) {
        .auto => {
            var m = Align.again(s, c, c.comp.chosen) catch |e| return ui.say(e);
            defer m.deinit();
            greeting(ui, c);
        },
        .one, .onward, .straight => unreachable,
        .fit => {
            const n = Pins.fit(s, c, c.comp.chosen) catch |e| return ui.say(e);
            ui.status = style.print(&ui.timeline.words, "{d} beat{s} pinned to the nearest sixteenth. Each pin can be dragged, and NO PINS takes all of them away.", .{ n, if (n == 1) " is" else "s are" });
        },
        .clear => {
            if (c.comp.open().pins == null) ui.status = "This sound has no pins. A double click on it makes one.";
            ui.say(Pins.clear(s, c, c.comp.chosen));
        },
    }
}

/// Tells what is known of the beats of a clip that was warped by itself.
pub fn greeting(ui: *Ui, c: *const Tape.Clip) void {
    const t = c.comp.open();
    if (c.warp == .off or t.sound == null) return;
    const n = t.list().len;
    const tempo = @as(f64, @floatFromInt(t.tempo)) / 100;
    ui.status = if (n > 2)
        style.print(&ui.timeline.words, "About {d:.2} BPM, but not steady. {d} pins hold its beats. Drag one that is wrong, or choose it and take FROM HERE.", .{ tempo, n })
    else
        style.print(&ui.timeline.words, "{d:.2} BPM. If that is wrong: AUTO WARP, /2, ×2, or a double click on the wave for a pin.", .{tempo});
}

/// Where the chosen take begins to sound, and its pins. They lie on top of its picture.
pub fn draw(ui: *Ui, s: *const Session, c: *const Tape.Clip, a: Area) void {
    const t = c.comp.open();
    const y = t.sound orelse return;
    if (c.warp == .off or c.record or y.frames.len == 0) return;
    const g = &ui.screen;
    const k = clip.scale(ui, s);
    const left = a.x * 2;
    const right = (a.x + a.w) * 2;
    var last: i32 = -1;
    for (y.onsets) |o| {
        const at = k.x(std.math.clamp(seen(s, c, t, @floatFromInt(o)), -1e6, 1e6));
        if (at == last or at < left or at >= right) continue;
        last = at;
        g.fine(at, a.y * 2, 2, 12, style.dim);
    }
    for (t.list(), 0..) |p, n| {
        const at = k.x(std.math.clamp(seen(s, c, t, @floatFromInt(p.frame)), -1e6, 1e6));
        if (at < left or at >= right) continue;
        const lit = if (ui.pinned) |q| q.clip == c.id and q.take == t.number and q.frame == p.frame else false;
        const color: u32 = if (lit) style.bright else style.cv;
        g.fine(at, a.y * 2, 1, a.h * 2, color);
        // A head that gets narrower towards the line.
        for (0..5) |i| g.fine(at - 8 + @as(i32, @intCast(i)) * 2, a.y * 2 + @as(i32, @intCast(i)) * 2, 17 - @as(i32, @intCast(i)) * 4, 2, color);
        const x = @max(a.x, @divFloor(at, 2) - 5);
        ui.hit(x, a.y, @min(11, a.x + a.w - x), @min(a.h, 16), .{ .pin = n });
    }
}
