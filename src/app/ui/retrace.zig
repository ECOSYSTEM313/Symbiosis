//! RECALL for sound: the last minute of an audio track or of the master, and the part of
//! it that somebody wants to keep. Nothing is written before that.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Recorder = @import("../recorder.zig");
const Retrace = @import("../retrace.zig");
const Label = @import("../../rack/label.zig");
const style = @import("style.zig");
const Area = style.Area;
pub const Press = enum { hear, snap, window, back, on, clip, line, apply, cancel, forget, idle, pick };
const w = 656;
const h = 372;
/// The pictures inside of the panel: all that there is, and the part of it.
const wide = 612;

/// The one of the open track or of the master.
pub fn open(ui: *Ui, s: *Session) void {
    if (ui.warp_edit != null or ui.retrace != null) return;
    const sort = s.strip().sort();
    if (!ui.master and sort != .audio) {
        ui.status = "Select the MIDI or audio track you played, or the master.";
        return;
    }
    ui.retrace = Retrace.open(s, if (ui.master) null else s.strip().module.id) catch |e| {
        if (e != error.NothingKept) return ui.say(e);
        if (!ui.master and Recorder.source(s, s.open.strip) == .none) return ui.say(error.NoSource);
        ui.status = if (ui.master) "Nothing of the master is kept yet. Play something first." else "Arm this track or switch its MONITOR on, then play. From then on RECALL has the last minute.";
        return;
    };
    ui.status = "";
}
pub fn close(ui: *Ui, s: *Session) void {
    const r = ui.retrace orelse return;
    r.close(s);
    ui.retrace = null;
    if (ui.drag == .retrace) ui.drag = .none;
}
pub fn press(ui: *Ui, s: *Session, action: Press, x: i32) void {
    const r = ui.retrace orelse return;
    ui.status = "";
    switch (action) {
        .idle => {},
        .cancel => close(ui, s),
        .hear => if (r.heard != null) r.quiet(s) else ui.say(r.hear(s)),
        .snap => {
            r.turn() catch |e| return ui.say(e);
            follow(ui, s);
        },
        .window => {
            if (!r.snap) return;
            r.window = (r.window + 1) % Retrace.windows.len;
            follow(ui, s);
        },
        .back, .on => {
            if (!r.step(if (action == .on) 1 else -1)) {
                if (action == .back) {
                    ui.status = "There is nothing before this.";
                    return;
                }
                // The song may have gone on since then.
                const new = r.again(s) catch |e| return ui.say(e);
                const same = new.past.first + new.part().last == r.past.first + r.part().last;
                const sounds = r.heard != null;
                r.close(s);
                ui.retrace = new;
                if (same) ui.status = "This is the newest." else if (sounds) ui.say(new.hear(s));
                return;
            }
            follow(ui, s);
        },
        .clip => r.way = .clip,
        .line => if (r.track == null) {
            ui.status = "The master goes into a clip on a new track.";
        } else if (!r.snap) {
            ui.say(error.NoBars);
        } else {
            r.way = .line;
        },
        .forget => {
            const master = r.track == null;
            r.forget(s);
            close(ui, s);
            ui.status = if (master) "Forgot what the master has played. Clips stay as they are." else "Forgot what this track has heard. Clips stay as they are.";
        },
        .pick => {
            r.quiet(s);
            const at = frameAt(ui, r, x);
            ui.drag = .{ .retrace = at };
            if (r.snap) return r.reach(at);
            for (r.passages) |p| if (at >= p.first and at < p.last) {
                r.free = p;
            };
        },
        .apply => {
            const spot = r.keep(s) catch |e| return ui.say(e);
            close(ui, s);
            if (spot) |to| {
                ui.master = false;
                if (!ui.view_locked) {
                    if (!s.time.front and ui.workspace.mode != .clip) ui.visit(s, .grid);
                    ui.select(s, to.strip);
                    s.show(to);
                    ui.tab = .clip;
                    ui.low = true;
                }
                ui.status = "Kept as a new clip. Undo takes it away again, and its file stays.";
            } else {
                if (!ui.view_locked) ui.visit(s, .timeline);
                ui.status = "It lies on the timeline where you played it. Undo takes it away again.";
            }
        },
    }
}
/// What is heard goes along with the window.
fn follow(ui: *Ui, s: *Session) void {
    const r = ui.retrace.?;
    if (r.heard != null) r.hear(s) catch |e| {
        r.quiet(s);
        ui.say(e);
    };
}
pub fn move(ui: *Ui, from: usize, x: i32) void {
    const r = ui.retrace orelse return;
    const at = frameAt(ui, r, x);
    if (r.snap) return r.reach(at);
    // A hand that trembles does not draw a new part.
    if (@max(at, from) - @min(at, from) >= r.past.frames.len / wide * 3) r.span(from, at);
}
pub fn key(ui: *Ui, s: *Session, ch: u16) void {
    press(ui, s, switch (ch) {
        0x1b => .cancel,
        '\r', 3 => .apply,
        '1' => .clip,
        '2' => .line,
        'b', 'B' => .window,
        's', 'S' => .snap,
        0xf702 => .back,
        0xf703 => .on,
        0x7f, 8 => .forget,
        ' ' => .hear,
        else => return,
    }, 0);
}
/// Whether there is something new to draw.
pub fn tick(ui: *Ui, s: *const Session) bool {
    const r = ui.retrace orelse return false;
    if (r.heard == null) return false;
    _ = r.sounding(s);
    return true;
}

fn corner(ui: *const Ui) [2]i32 {
    return .{ @divTrunc(ui.screen.w - w, 2), @divTrunc(ui.screen.h - h, 2) };
}
fn frameAt(ui: *const Ui, r: *const Retrace, x: i32) usize {
    const at = std.math.clamp(x - corner(ui)[0] - 22, 0, wide);
    return r.past.frames.len * @as(usize, @intCast(at)) / wide;
}
/// Device pixels from the left of a picture that shows these frames.
fn pixel(p: Retrace.Part, frame: usize) i32 {
    return @intCast((std.math.clamp(frame, p.first, p.last) - p.first) * wide * 2 / @max(1, p.last - p.first));
}
fn paint(ui: *Ui, r: *const Retrace, p: Retrace.Part, a: Area, color: u32, lit: Retrace.Part) void {
    const g = &ui.screen;
    const mid = a.y * 2 + a.h;
    const tall = @as(f32, @floatFromInt(a.h - 4)) / @max(0.0001, r.loudest);
    const long = p.last - p.first;
    for (0..wide * 2) |i| {
        const from = p.first + long * i / (wide * 2);
        const y = r.peaks(from, @max(from + 1, p.first + long * (i + 1) / (wide * 2)));
        const hi: i32 = @intFromFloat(y[1] * tall);
        const lo: i32 = @intFromFloat(y[0] * tall);
        g.fine(a.x * 2 + @as(i32, @intCast(i)), mid - hi, 1, @max(1, hi - lo), if (from >= lit.first and from < lit.last) color else style.dim);
    }
}
fn button(ui: *Ui, x: i32, y: i32, wide_: i32, text: []const u8, color: u32, lit: bool, action: Press) void {
    ui.small(x, y, wide_, 24, text, color, lit, .{ .retrace = action });
}
pub fn draw(ui: *Ui, s: *const Session) void {
    const r = ui.retrace orelse return;
    const g = &ui.screen;
    const x, const y = corner(ui);
    ui.count = 0;
    ui.hit(0, 0, g.w, g.h, .{ .retrace = .cancel });
    ui.hit(x, y, w, h, .{ .retrace = .idle });
    g.rect(x, y, w, h, style.panel);
    g.frame(x, y, w, h, style.teal);
    var buf: [128]u8 = undefined;
    const p = r.part();
    const list = r.chosen();
    const rate = r.past.rate;
    g.text(.body, x + 20, y + 16, style.bright, "RECALL AUDIO");
    var name: [Label.room + 8]u8 = undefined;
    const title = if (r.track) |id| for (s.strips.items, 0..) |*t, i| {
        if (t.module.id == id) break s.title(i, &name);
    } else "" else "Master";
    const age = fl(r.past.frames.len - p.first) / rate;
    g.text(.small, x + 152, y + 17, style.dim, style.print(&buf, "{s}    {d:.1} s, begins {d:.1} s before you opened this", .{ style.fit(title, 24), fl(p.last - p.first) / rate, age }));
    button(ui, x + 510, y + 10, 126, if (r.heard != null) "SPACE   STOP" else "SPACE   HEAR", style.teal, r.heard != null, .hear);

    button(ui, x + 20, y + 44, 116, if (r.snap) "S   WHOLE BARS" else "S   FREE", style.teal, r.snap, .snap);
    if (r.snap) button(ui, x + 144, y + 44, 100, style.print(&buf, "B   {d} BAR{s}", .{ Retrace.windows[r.window], if (r.window == 0) "" else "S" }), style.teal, false, .window);
    button(ui, x + 252, y + 44, 30, "<", style.teal, false, .back);
    button(ui, x + 288, y + 44, 30, ">", style.teal, false, .on);
    g.text(.small, x + 332, y + 50, style.bright, if (list.len > 0) blk: {
        const one = s.time.meters.at(list[0].tick).number + 1;
        const two = s.time.meters.at(list[list.len - 1].tick).number + 1;
        const bpm = @as(f64, @floatFromInt(r.tempo(s))) / 100;
        break :blk if (one == two) style.print(&buf, "Bar {d}   {d:.2} BPM", .{ one, bpm }) else style.print(&buf, "Bars {d} to {d}   {d:.2} BPM", .{ one, two, bpm });
    } else "Drag across the upper picture to choose a part.");

    // Everything, with what was chosen in color.
    const all = Retrace.Part{ .first = 0, .last = r.past.frames.len };
    const over = Area{ .x = x + 22, .y = y + 78, .w = wide, .h = 40 };
    g.rect(over.x - 2, over.y, wide + 4, over.h, style.deep);
    const left = pixel(all, p.first);
    g.fine(over.x * 2 + left, over.y * 2, @max(2, pixel(all, p.last) - left), over.h * 2, style.edge);
    paint(ui, r, all, over, style.teal, p);
    for (r.past.marks) |*m| switch (m.kind) {
        .bar => {},
        else => g.fine(over.x * 2 + pixel(all, @intCast(m.frame - r.past.first)), over.y * 2, 1, over.h * 2, if (m.kind == .gap) style.red else style.cv),
    };
    ui.hit(over.x - 2, over.y, wide + 4, over.h, .{ .retrace = .pick });

    // Only that, with its bars.
    const one = Area{ .x = x + 22, .y = y + 124, .w = wide, .h = 110 };
    g.rect(one.x - 2, one.y, wide + 4, one.h, style.deep);
    for (list) |b| {
        const at = one.x * 2 + pixel(p, b.first);
        g.fine(at, one.y * 2, 1, one.h * 2, style.off);
        if (list.len <= 8) g.text(.small, @divTrunc(at, 2) + 4, one.y + 3, style.dim, style.print(&buf, "{d}", .{s.time.meters.at(b.tick).number + 1}));
    }
    paint(ui, r, p, one, style.audio, p);
    if (r.sounding(s)) |at| {
        g.fine(one.x * 2 + pixel(p, at), one.y * 2, 3, one.h * 2, style.bright);
        g.fine(over.x * 2 + pixel(all, at), over.y * 2, 2, over.h * 2, style.bright);
    }

    const loud = r.peaks(p.first, p.last);
    const peak = @max(-loud[0], loud[1]);
    g.text(.small, x + 20, y + 242, if (peak > 1) style.red else style.dim, if (peak < 0.00001) "Nothing but silence here." else style.print(&buf, "Loudest at {d:.1} dB.{s}", .{ 20 * @log10(peak), if (r.past.marks.len > 0) " Yellow lines show where the song started, stopped or jumped." else "" }));
    button(ui, x + 20, y + 264, 148, "1   NEW CLIP", style.teal, r.way == .clip, .clip);
    if (r.track != null) button(ui, x + 176, y + 264, 148, "2   TIMELINE", if (r.snap) style.teal else style.off, r.way == .line, .line);
    const what: []const u8 = if (r.track == null) "Keep in a clip on a new audio track. It does not play until you start it." else switch (r.way) {
        .clip => if (r.snap) "Keep in an empty slot on this track, as a loop at the tempo you played it." else "Keep in an empty slot on this track. It plays once, at its own speed.",
        .line => "Put it where the song was when you played it. Rounds of a loop become takes.",
    };
    g.text(.small, x + 20, y + 298, style.bright, if (ui.status.len > 0) style.fit(ui.status, 100) else what);
    button(ui, x + 20, y + 326, 112, "CLEAR BUFFER", style.red, false, .forget);
    button(ui, x + 398, y + 326, 106, "ESC  CANCEL", style.teal, false, .cancel);
    button(ui, x + 512, y + 326, 124, "RETURN  KEEP", style.teal, true, .apply);
}
fn fl(n: usize) f64 {
    return @floatFromInt(n);
}
