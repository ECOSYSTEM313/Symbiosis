//! The takes of a sound clip, one below the other, and above them what is heard
//! of them. A take is heard wherever the mouse is drawn across it. What else can
//! be done is in `app/takes.zig`, for buttons, keys and MIDI devices alike.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Recorder = @import("../recorder.zig");
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const clip = @import("clip.zig");
const pins = @import("pins.zig");
const Takes = Session.Takes;
const Tape = Module.Tape;
const Comp = Tape.Comp;
const Area = style.Area;

/// The names of the takes and their buttons stand between the knobs and the
/// picture.
pub const heads = 118;
const least = 30;
const most = 56;
const gap = 4;
const step = Track.ticks_per_step;

/// How far the lanes are scrolled, and whether they should go to the chosen one.
pub const State = struct { under: i32 = 0, seek: bool = false };
/// The parts of a lane.
pub const Part = enum { lane, name, listen, mute, like, remove };
/// What the mouse holds: a take that it draws across the clip, or the place where
/// one takes over from another.
pub const Grip = struct {
    how: enum { draw, seam },
    /// The clip, and how many takes it had. If that changes, the mouse lets go.
    id: u32,
    count: u8,
    /// The take, or the section that begins there.
    index: u16,
    /// The tick where the mouse went down.
    from: f64,
    x: i32,
    y: i32,
    to_x: i32,
    to_y: i32,
    moved: bool = false,
    /// The sections as they were before.
    parts: [Comp.most_parts]Comp.Part,
    cuts: u16,
};

/// Whether the open clip shows its takes: there are several, or the only one is
/// not simply heard from the beginning to the end, or somebody wants to see it.
pub fn shows(ui: *const Ui, s: *const Session) bool {
    if (ui.auto.on) return false;
    const c = s.sound() orelse return false;
    const x = &c.comp;
    return x.count > 1 or x.cuts > 1 or x.takes[0].muted or x.parts[0].take != 0 or ui.focus == .takes or Recorder.runOf(s, c.id) != null;
}
pub fn inSight(ui: *const Ui, s: *const Session) bool {
    return ui.low and ui.tab == .clip and shows(ui, s);
}
/// The keys are about the takes from now on.
pub fn enter(ui: *Ui, s: *Session) void {
    if (s.sound() == null) return;
    ui.low = true;
    ui.tab = .clip;
    ui.master = false;
    if (ui.auto.on) ui.automate(s, false);
    ui.focus = .takes;
    ui.stack.seek = true;
}
/// A take keeps its color, too.
pub fn colorOf(number: u32) u32 {
    return style.tracks[(number -| 1) % style.tracks.len];
}

/// What is recorded right now, one each time around: they are no takes yet.
const Run = struct { sound: *const Tape.Sound, tempo: u32, rounds: usize, heard: usize };
fn runOf(s: *const Session, c: *const Tape.Clip) ?Run {
    const k = Recorder.runOf(s, c.id) orelse return null;
    const live = &k.sound.live;
    return .{ .sound = k.sound, .tempo = k.tempo, .rounds = live.rounds.load(.acquire), .heard = live.heard.load(.acquire) };
}
/// Where everything is.
const Shape = struct {
    /// What is heard, and the lanes below it.
    top: Area,
    lanes: Area,
    /// How tall a lane is, and all of them together.
    lane: i32,
    tall: i32,
};
fn shape(ui: *const Ui, s: *const Session, c: *const Tape.Clip) Shape {
    const r = clip.roll(ui, s);
    const n = @as(i32, c.comp.count) + if (runOf(s, c)) |k| @as(i32, @intCast(k.rounds)) + 1 else 0;
    const top = std.math.clamp(@divTrunc(r.h, 4), 40, 72);
    const rest = r.h - top - gap;
    const lane = std.math.clamp(@divTrunc(rest, n), least, most);
    return .{ .top = .{ .x = r.x, .y = r.y, .w = r.w, .h = top }, .lanes = .{ .x = r.x, .y = r.y + top + gap, .w = r.w, .h = rest }, .lane = lane, .tall = n * lane };
}

/// A tick of the picture, inside of the clip.
fn tickAt(ui: *const Ui, s: *const Session, c: *const Tape.Clip, x: i32) f64 {
    return std.math.clamp(clip.scale(ui, s).tickAt(x), 0, @as(f64, @floatFromInt(c.length())));
}
/// The same tick in the takes, which are kept the way they were recorded. It lies
/// in a section of the clip.
fn own(c: *const Tape.Clip, tick: f64) u32 {
    const t: i64 = @intFromFloat(@floor(tick));
    return @intCast(std.math.clamp(if (c.reverse) c.length() - 1 - t else t, 0, c.length() - 1));
}
fn grip(c: *const Tape.Clip, how: @FieldType(Grip, "how"), index: usize, from: f64, x: i32, y: i32) Ui.Drag {
    return .{ .takes = .{ .how = how, .id = c.id, .count = c.comp.count, .index = @intCast(index), .from = from, .x = x, .y = y, .to_x = x, .to_y = y, .parts = c.comp.parts, .cuts = c.comp.cuts } };
}
/// A click on one part of a lane.
pub fn touch(ui: *Ui, s: *Session, i: u8, part: Part, x: i32, y: i32, twice: bool) void {
    const c = s.sound() orelse return;
    if (i >= c.comp.count) return;
    const take = &c.comp.takes[i];
    ui.focus = .takes;
    switch (part) {
        .lane => {
            Takes.choose(s, i);
            if (twice) return pins.add(ui, s, x);
            const tick = tickAt(ui, s, c, x);
            c.comp.at = own(c, tick);
            ui.drag = if (ui.twin) .{ .slip = .{ .from = take.from, .x = x } } else grip(c, .draw, i, tick, x, y);
        },
        .name => {
            Takes.choose(s, i);
            if (twice) ui.say(Takes.do(s, .everywhere));
        },
        .listen => {
            const same = Takes.heard(s) == take.number;
            c.comp.chosen = i;
            Takes.listen(s, if (same) null else take.number);
        },
        .mute => {
            take.muted = !take.muted;
            s.commit();
        },
        .like => take.liked = !take.liked,
        .remove => {
            Takes.remove(s, c, i) catch |e| return ui.say(e);
            s.commit();
        },
    }
}
/// A click on what is heard. The second one makes two sections of one.
pub fn pick(ui: *Ui, s: *Session, x: i32, twice: bool) void {
    const c = s.sound() orelse return;
    ui.focus = .takes;
    const tick = tickAt(ui, s, c, x);
    c.comp.at = own(c, tick);
    const i = c.comp.parts[Takes.section(c)].take;
    if (i < c.comp.count) Takes.choose(s, i);
    if (twice) {
        Takes.cutAt(c, own(c, tick), ui.fine) catch |e| return ui.say(e);
        return s.commit();
    }
    ui.stack.seek = true;
    if (ui.twin and i < c.comp.count) ui.drag = .{ .slip = .{ .from = c.comp.open().from, .x = x } };
}
/// The place where a section begins. A second click takes it away.
pub fn grab(ui: *Ui, s: *Session, i: usize, x: i32, y: i32, twice: bool) void {
    const c = s.sound() orelse return;
    if (i == 0 or i >= c.sections()) return;
    ui.focus = .takes;
    // The section that is heard after it.
    c.comp.at = c.comp.parts[if (c.reverse) i - 1 else i].at;
    if (twice) return ui.say(Takes.do(s, .join));
    ui.drag = grip(c, .seam, i, tickAt(ui, s, c, x), x, y);
}
/// The clip that the mouse holds something of, if nothing has come in between.
fn held(s: *Session, g: *const Grip) ?*Tape.Clip {
    const c = s.sound() orelse return null;
    return if (c.id == g.id and c.comp.count == g.count) c else null;
}
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const g = &ui.drag.takes;
    const c = held(s, g) orelse {
        ui.drag = .none;
        return;
    };
    g.to_x = x;
    g.to_y = y;
    g.moved = g.moved or @abs(x - g.x) > 3;
    if (!g.moved) return;
    const comp = &c.comp;
    const before = .{ comp.parts, comp.cuts };
    comp.parts = g.parts;
    comp.cuts = g.cuts;
    const length = c.length();
    const tick = tickAt(ui, s, c, x);
    switch (g.how) {
        .seam => {
            const to: i64 = @intFromFloat(@round(if (ui.fine) tick else @round(tick / step) * step));
            comp.shift(g.index, if (c.reverse) length - to else to, length);
            comp.at = comp.parts[if (c.reverse) g.index - 1 else g.index].at;
        },
        .draw => {
            // All sixteenths that it touches.
            const a = @min(g.from, tick);
            const b = @max(g.from, tick);
            const from: i64 = @intFromFloat(if (ui.fine) @round(a) else @floor(a / step) * step);
            const to = @max(from + 1, @as(i64, @intFromFloat(if (ui.fine) @round(b) else @ceil(b / step) * step)));
            const first = if (c.reverse) length - to else from;
            const last = if (c.reverse) length - from else to;
            comp.put(@intCast(std.math.clamp(first, 0, length - 1)), if (last >= length) null else @intCast(last), @intCast(g.index)) catch |e| ui.say(e);
            comp.at = @intCast(std.math.clamp(first, 0, length - 1));
        },
    }
    if (comp.cuts == before[1] and std.meta.eql(comp.parts, before[0])) return;
    s.commit();
}
/// Without having moved, the take gets the whole section.
pub fn drop(s: *Session, g: *const Grip) void {
    const c = held(s, g) orelse return;
    if (g.how == .draw and !g.moved and c.comp.parts[Takes.section(c)].take != g.index) {
        c.comp.parts[Takes.section(c)].take = @intCast(g.index);
        s.commit();
    }
}

/// A key while they are about the takes. False if it means something else.
pub fn key(ui: *Ui, s: *Session, ch: u16, shift: bool) bool {
    const deed: Takes.Deed = switch (ch) {
        'u', 'U' => if (shift) .everywhere else .use,
        's', 'S' => .split,
        'j', 'J' => .join,
        'l', 'L' => .listen,
        'x', 'X' => .mute,
        'f', 'F' => .like,
        '0'...'9' => {
            ui.say(Takes.use(s, ch - '0'));
            ui.stack.seek = true;
            return true;
        },
        't', 'T' => {
            leave(ui, s);
            return true;
        },
        else => return false,
    };
    ui.say(Takes.do(s, deed));
    return true;
}
/// The keys are about the grid again, and the whole clip is heard.
pub fn leave(ui: *Ui, s: *Session) void {
    if (Takes.heard(s) != null) Takes.listen(s, null);
    ui.focus = .clip;
}
/// Up and down to another take, and to the sides to another section. With Shift
/// the beginning of the section moves.
pub fn arrow(ui: *Ui, s: *Session, right: i32, below: i32, far: bool) void {
    ui.stack.seek = true;
    ui.say(Takes.do(s, if (below != 0) (if (below > 0) .later else .earlier) else if (far) (if (right > 0) .farther else .sooner) else if (right > 0) .on else .back));
}

/// A star, a row of bits for each line of device pixels.
const star = blk: {
    @setEvalBranchQuota(100_000);
    const n = 17;
    var out: [n]u32 = @splat(0);
    for (&out, 0..) |*bits, row| for (0..n) |col| {
        const x = @as(f64, col) - (n - 1) / 2.0;
        const y = (n - 1) / 2.0 + 0.8 - @as(f64, row);
        // Inside of at least four of the five lines that it is made of.
        var sides = 0;
        for (0..5) |k| {
            const a = (90 + 72 * @as(f64, k)) * std.math.pi / 180.0;
            if (x * @cos(a) + y * @sin(a) < 0.309 * n / 2.0 + 0.3) sides += 1;
        }
        if (sides >= 4) bits.* |= 1 << col;
    };
    break :blk out;
};
fn drawStar(g: *Screen, x: i32, y: i32, color: u32) void {
    const half: i32 = star.len / 2;
    for (star, 0..) |bits, row| for (0..star.len) |col| {
        if (bits >> @intCast(col) & 1 != 0) g.fine(x * 2 - half + @as(i32, @intCast(col)), y * 2 - half + @as(i32, @intCast(row)), 1, 1, color);
    };
}

pub fn draw(ui: *Ui, s: *const Session, c: *const Tape.Clip) void {
    const g = &ui.screen;
    const f = shape(ui, s, c);
    const x = &c.comp;
    const run = runOf(s, c);
    const lone = Takes.heard(s);
    const r = clip.roll(ui, s);
    g.rect(r.x - heads, r.y, heads, r.h, style.back);
    drawTop(ui, s, c, f.top, lone != null or run != null);
    // The one that is recorded is always in sight.
    const under = &ui.stack.under;
    const farthest = @max(0, f.tall - f.lanes.h);
    if (run != null) under.* = farthest else if (ui.stack.seek) {
        const at = @as(i32, x.chosen) * f.lane;
        under.* = std.math.clamp(under.*, at + f.lane - f.lanes.h, @max(at, at + f.lane - f.lanes.h));
    }
    ui.stack.seek = false;
    under.* = std.math.clamp(under.*, 0, farthest);
    const all = Area{ .x = r.x - heads, .y = f.lanes.y, .w = heads + r.w, .h = f.lanes.h };
    g.rect(f.lanes.x, f.lanes.y, f.lanes.w, f.lanes.h, style.back);
    ui.within(all);
    defer ui.whole();
    var y = f.lanes.y - under.*;
    for (0..@intCast(@divTrunc(f.tall, f.lane))) |i| {
        defer y += f.lane;
        if (y + f.lane <= all.y or y >= all.y + all.h) continue;
        const a = Area{ .x = r.x, .y = y, .w = r.w, .h = f.lane - 2 };
        if (i < x.count) drawLane(ui, s, c, @intCast(i), a, lone, run != null) else drawRound(ui, s, c, &run.?, i - x.count, a);
    }
    ui.within(all);
    // Where it plays: in the takes, or in the one that somebody listens to.
    clip.drawHead(ui, s, f.lanes);
    if (farthest > 0) {
        const long = @max(16, @divTrunc(all.h * all.h, f.tall));
        g.rect(all.x + all.w - 3, all.y + @divTrunc((all.h - long) * under.*, farthest), 3, long, style.dim);
    }
}
/// The ground of a lane, as long as the clip and a little darker behind it.
fn ground(ui: *Ui, s: *const Session, c: *const Tape.Clip, a: Area) void {
    const g = &ui.screen;
    const end = clip.scale(ui, s).x(@floatFromInt(c.length()));
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    g.fine(a.x * 2, a.y * 2, std.math.clamp(end - a.x * 2, 0, a.w * 2), a.h * 2, style.panel);
}
/// Two device pixels around a section.
fn around(ui: *Ui, s: *const Session, part: Comp.Section, a: Area, color: u32) void {
    const g = &ui.screen;
    const k = clip.scale(ui, s);
    const x0 = k.x(@floatFromInt(part.from));
    const x1 = k.x(@floatFromInt(part.to));
    for ([_]i32{ a.y * 2, (a.y + a.h) * 2 - 2 }) |y| g.fine(x0, y, x1 - x0, 2, color);
    for ([_]i32{ x0, x1 - 2 }) |x| g.fine(x, a.y * 2, 2, a.h * 2, color);
}
/// The section that everything is about, as it is heard.
fn open(c: *const Tape.Clip) Comp.Section {
    const i = Takes.section(c);
    return c.section(if (c.reverse) c.sections() - 1 - i else i);
}
/// What is heard of the takes.
fn drawTop(ui: *Ui, s: *const Session, c: *const Tape.Clip, a: Area, quiet: bool) void {
    const g = &ui.screen;
    const x = &c.comp;
    const k = clip.scale(ui, s);
    const n = c.sections();
    var buf: [32]u8 = undefined;
    const head = Area{ .x = a.x - heads, .y = a.y, .w = heads - 4, .h = a.h };
    g.rect(head.x, head.y, head.w, head.h, style.raised);
    ui.small(head.x + 6, head.y + 5, 18, 18, "▶", style.teal, !quiet, .hear_all);
    g.text(.body, head.x + 30, head.y + 8, if (quiet) style.dim else style.bright, "COMP");
    if (a.h >= 40) g.text(.small, head.x + 8, head.y + a.h - 15, style.dim, if (n == 1) "one section" else style.print(&buf, "{d} sections", .{n}));
    ground(ui, s, c, a);
    ui.within(a);
    defer ui.whole();
    for (0..n) |i| {
        const part = c.section(i);
        const take = x.parts[part.part].take;
        if (take >= x.count) continue;
        const y = &x.takes[take];
        const from = k.x(@floatFromInt(part.from));
        const color = colorOf(y.number);
        if (!y.muted) g.fine(from, a.y * 2, k.x(@floatFromInt(part.to)) - from, a.h * 2, Screen.mix(style.panel, color, 1, if (quiet) 12 else 6));
    }
    clip.lines(ui, s, a, step);
    ui.hit(a.x, a.y, a.w, a.h, .comp);
    for (0..n) |i| {
        const part = c.section(i);
        const from = k.x(@floatFromInt(part.from));
        const wide = k.x(@floatFromInt(part.to)) - from;
        const take = x.parts[part.part].take;
        const y: ?*const Comp.Take = if (take < x.count) &x.takes[take] else null;
        const color: u32 = if (y == null or y.?.muted) style.off else if (quiet) Screen.mix(style.panel, colorOf(y.?.number), 3, 8) else colorOf(y.?.number);
        if (y) |t| {
            if (t.here()) clip.wave(ui, s, c, t, a, .{ .from = part.from, .to = part.to, .alone = n == 1 }, color) else if (t.sound) |file| if (wide > 400) clip.missing(ui, file, .{ .x = @divTrunc(from, 2), .y = a.y, .w = @divTrunc(wide, 2), .h = a.h });
        }
        const says = if (y) |t| style.print(&buf, "{d}{s}", .{ t.number, if (t.muted) " muted" else "" }) else "silent";
        if (Screen.measure(.small, says, 0) * 2 + 12 < wide) g.text(.small, @divTrunc(from, 2) + 4, a.y + 2, if (y == null or quiet) style.dim else style.bright, says);
        if (i > 0) drawFade(ui, s, c, i, a);
    }
    if (ui.focus == .takes) around(ui, s, open(c), a, style.bright);
    // The places where one takes over lie on top.
    for (1..n) |i| {
        const at = if (c.reverse) c.length() - x.parts[i].at else x.parts[i].at;
        const left = k.x(@floatFromInt(at));
        g.fine(left - 1, a.y * 2, 2, a.h * 2, style.bright);
        g.fine(left - 4, a.y * 2, 8, 8, style.bright);
        ui.hit(@divFloor(left, 2) - 4, a.y, 9, a.h, .{ .seam = i });
    }
    clip.drawHead(ui, s, a);
}
/// How the section before goes out while this one comes in, if there is room to
/// see it.
fn drawFade(ui: *Ui, s: *const Session, c: *const Tape.Clip, i: usize, a: Area) void {
    const before = c.section(i - 1);
    const after = c.section(i);
    const x = &c.comp;
    if (x.parts[before.part].take == x.parts[after.part].take) return;
    const k = clip.scale(ui, s);
    const shorter: f64 = @floatFromInt(@min(before.to - before.from, after.to - after.from));
    const ticks = @min(shorter, @as(f64, @floatFromInt(x.fade)) / 1000 * s.engine.speed() / 60 * 960);
    const wide = ticks * k.per;
    if (wide < 8) return;
    const left = k.x(@as(f64, @floatFromInt(after.from)) - ticks / 2);
    const tall: f64 = @floatFromInt(a.h * 2 - 4);
    const n: usize = @intFromFloat(wide);
    for (0..n) |j| {
        const way = (@as(f64, @floatFromInt(j)) + 0.5) / wide * std.math.pi / 2;
        for ([_]f64{ @sin(way), @cos(way) }) |loud| ui.screen.fine(left + @as(i32, @intCast(j)), a.y * 2 + 2 + @as(i32, @intFromFloat((1 - loud) * (tall - 2))), 1, 2, style.bright);
    }
}
fn drawLane(ui: *Ui, s: *const Session, c: *const Tape.Clip, i: u8, a: Area, lone: ?u32, quiet: bool) void {
    const g = &ui.screen;
    const x = &c.comp;
    const take = &x.takes[i];
    const k = clip.scale(ui, s);
    const color = colorOf(take.number);
    const chosen = i == x.chosen;
    const alone = lone == take.number;
    var buf: [16]u8 = undefined;
    // Its head: whether somebody listens to it, its name, and what becomes of it.
    const h = Area{ .x = a.x - heads, .y = a.y, .w = heads - 4, .h = a.h };
    const mid = h.y + @divTrunc(h.h, 2);
    g.rect(h.x, h.y, h.w, h.h, if (chosen) style.raised else style.panel);
    g.rect(h.x, h.y, 3, h.h, color);
    if (chosen and ui.focus == .takes) g.frame(h.x, h.y, h.w, h.h, style.bright);
    ui.hit(h.x, h.y, h.w, h.h, .{ .take_of = .{ .index = i, .what = .name } });
    ui.small(h.x + 6, mid - 9, 18, 18, "▶", style.teal, alone, .{ .take_of = .{ .index = i, .what = .listen } });
    g.text(.small, h.x + 29, mid - 6, if (take.muted) style.off else if (chosen) 0xffffff else style.bright, style.print(&buf, "{s}{d}", .{ if (take.number > 99) "" else "Take ", take.number }));
    ui.small(h.x + 71, mid - 7, 14, 14, "M", if (take.muted) style.red else style.dim, take.muted, .{ .take_of = .{ .index = i, .what = .mute } });
    drawStar(g, h.x + 94, mid, if (take.liked) style.cv else style.off);
    ui.hit(h.x + 86, h.y, 16, h.h, .{ .take_of = .{ .index = i, .what = .like } });
    if (x.count > 1) {
        g.center(.small, h.x + 107, mid, style.dim, "×", 0);
        ui.hit(h.x + 102, h.y, 12, h.h, .{ .take_of = .{ .index = i, .what = .remove } });
    }
    // Where it is heard, it is lit.
    ground(ui, s, c, a);
    const n = c.sections();
    const all = Area{ .x = a.x, .y = ui.window.?.y, .w = a.w, .h = ui.window.?.h };
    const outer = ui.window.?;
    ui.within(all);
    defer ui.within(outer);
    if (!take.muted) for (0..n) |j| {
        const part = c.section(j);
        if (x.parts[part.part].take != i) continue;
        const from = k.x(@floatFromInt(part.from));
        g.fine(from, a.y * 2, k.x(@floatFromInt(part.to)) - from, a.h * 2, Screen.mix(style.panel, color, 1, 5));
    };
    clip.lines(ui, s, a, step);
    ui.hit(a.x, a.y, a.w, a.h, .{ .take_of = .{ .index = i, .what = .lane } });
    if (!take.here()) {
        if (take.sound) |file| clip.missing(ui, file, a);
    } else {
        const dim: u32 = if (take.muted) style.off else Screen.mix(style.panel, color, 3, 8);
        for (0..n) |j| {
            const part = c.section(j);
            const lit = !take.muted and !quiet and (alone or lone == null and x.parts[part.part].take == i);
            clip.wave(ui, s, c, take, a, .{ .from = part.from, .to = part.to }, if (lit) color else dim);
        }
        clip.wave(ui, s, c, take, a, .{ .from = c.length() }, style.edge);
        if (chosen) pins.draw(ui, s, c, a);
    }
    // The section that the keys are about.
    if (chosen and ui.focus == .takes) around(ui, s, open(c), a, style.dim);
}
/// One time around that is recorded right now, or was a moment ago.
fn drawRound(ui: *Ui, s: *const Session, c: *const Tape.Clip, run: *const Run, i: usize, a: Area) void {
    const g = &ui.screen;
    const number = @as(u32, c.comp.last) + 1 + @as(u32, @intCast(i));
    const now = i == run.rounds;
    var buf: [16]u8 = undefined;
    const h = Area{ .x = a.x - heads, .y = a.y, .w = heads - 4, .h = a.h };
    const mid = h.y + @divTrunc(h.h, 2);
    const color: u32 = if (now) style.red else colorOf(number);
    g.rect(h.x, h.y, h.w, h.h, style.panel);
    g.rect(h.x, h.y, 3, h.h, color);
    const blink = now and run.heard == 0 and @mod(ui.beats, 1) < 0.5;
    if (now) g.center(.body, h.x + 15, mid, if (blink) style.dim else style.red, "●", 0);
    g.text(.small, h.x + 29, mid - 6, if (now) style.bright else style.dim, style.print(&buf, "Take {d}", .{number}));
    if (now and run.heard == 0) g.text(.small, h.x + 78, mid - 6, style.dim, "next");
    ground(ui, s, c, a);
    clip.lines(ui, s, a, step);
    const marks = &run.sound.live.marks;
    const take = Comp.Take{ .sound = @constCast(run.sound), .from = if (i == 0) 0 else marks[i - 1].load(.monotonic), .tempo = run.tempo };
    clip.wave(ui, s, c, &take, a, .{ .to = c.length(), .limit = if (now) run.heard else marks[i].load(.monotonic) }, color);
}

test "the star is there once, and even" {
    var bits: usize = 0;
    for (star) |row| {
        bits += @popCount(row);
        // Its left side is like its right one.
        try std.testing.expectEqual(row, @bitReverse(row) >> (32 - star.len));
    }
    try std.testing.expect(bits > 70 and bits < 160);
}
