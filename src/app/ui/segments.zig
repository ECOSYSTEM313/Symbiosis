//! The segments of a loop: a row of wide buttons above a MIDI clip that is longer than
//! a bar. Each stands for a few bars and has a small picture of their notes. A click
//! brings one of them into the whole width of the view, so that its steps are wide
//! enough to be hit. The tracker, which is a list, goes to its first row.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const Track = @import("../../rack/track.zig");
const style = @import("style.zig");
const clip = @import("clip.zig");
const Tracker = @import("tracker.zig");
const Score = @import("score.zig");
const Segments = @This();

pub const h = 26;
/// How many bars a segment can have.
const sizes = [_]i32{ 1, 2, 4, 8 };
/// More would be too narrow to be read. The segments of a long clip are longer.
const most = 16;

/// The segment in sight. Without one, the clip is seen as the mouse left it.
at: ?u32 = null,
size: usize = 0,
/// The view goes along while the clip plays.
follow: bool = false,
/// What the wheel has turned since the last segment.
turned: i32 = 0,

pub const Press = union(enum) { pick: u32, by: i32, all, size, follow };

/// Whether the open clip has any.
pub fn shows(s: *const Session) bool {
    return s.slot() != null and clip.steps(s) > 16;
}
/// Sixteenths of a segment.
pub fn long(ui: *const Ui, s: *const Session) i32 {
    var n = sizes[ui.segments.size] * 16;
    while (n * most < clip.steps(s)) n *= 2;
    return n;
}
pub fn count(ui: *const Ui, s: *const Session) u32 {
    const n = long(ui, s);
    return @intCast(@divTrunc(clip.steps(s) + n - 1, n));
}
/// Which one a tick of the clip is in.
pub fn of(ui: *const Ui, s: *const Session, tick: u32) u32 {
    return @min(tick / Track.ticks_per_step / @as(u32, @intCast(long(ui, s))), count(ui, s) - 1);
}
/// The first tick of one.
pub fn start(ui: *const Ui, s: *const Session, i: u32) u32 {
    return i * @as(u32, @intCast(long(ui, s))) * Track.ticks_per_step;
}
/// The one that fills the view.
pub fn chosen(ui: *const Ui, s: *const Session) ?u32 {
    if (!shows(s)) return null;
    return @min(ui.segments.at orelse return null, count(ui, s) - 1);
}
/// The one that the keys are about.
fn here(ui: *const Ui, s: *const Session) u32 {
    if (ui.tracker.on) return of(ui, s, ui.tracker.row * Tracker.rowTicks(ui));
    if (ui.score.on) return of(ui, s, ui.roll.at);
    return chosen(ui, s) orelse of(ui, s, ui.roll.at);
}
fn playing(ui: *const Ui, s: *const Session) ?u32 {
    const at = s.where() orelse return null;
    return of(ui, s, @intFromFloat(@mod(@max(0, at), @as(f64, @floatFromInt(s.opened().?.length())))));
}
/// Goes to a segment. The place where notes are pasted comes along.
pub fn pick(ui: *Ui, s: *const Session, i: u32) void {
    if (!shows(s)) return;
    const x = &ui.segments;
    const to = @min(i, count(ui, s) - 1);
    x.at = to;
    x.turned = 0;
    ui.roll.at = start(ui, s, to);
    ui.roll.whole = true;
    if (ui.tracker.on) Tracker.goTo(ui, s, start(ui, s, to));
    if (ui.score.on) Score.goTo(ui, start(ui, s, to));
}
/// On to the next one. A loop goes around at its ends.
pub fn turn(ui: *Ui, s: *const Session, by: i32) void {
    if (!shows(s)) {
        ui.status = "A clip of up to one bar is a single segment.";
        return;
    }
    // Out of the whole clip, the first step leads to where the hand is.
    const from: i32 = @intCast(here(ui, s));
    const next = if (chosen(ui, s) == null and !ui.listed()) from else @mod(from + by, @as(i32, @intCast(count(ui, s))));
    pick(ui, s, @intCast(next));
}
pub fn press(ui: *Ui, s: *const Session, what: Press) void {
    const x = &ui.segments;
    // From now on, copying is about its notes, and not about the clip.
    if (what == .pick or what == .by) {
        if (ui.tracker.on and s.slot() != null) ui.focus = .tracker else if (ui.score.on and s.slot() != null) ui.focus = .score else if (clip.rolls(ui, s)) ui.focus = .notes;
    } else if (!shows(s)) return;
    switch (what) {
        .pick => |i| {
            // Otherwise it would be gone right away.
            x.follow = false;
            if (ui.tracker.on) ui.tracker.follow = false;
            pick(ui, s, i);
        },
        .by => |by| {
            x.follow = false;
            if (ui.tracker.on) ui.tracker.follow = false;
            turn(ui, s, by);
        },
        .all => {
            x.at = null;
            x.follow = false;
            ui.sight.zoom = 1;
            ui.sight.from = 0;
        },
        .size => {
            // The same time stays in sight.
            const at = start(ui, s, chosen(ui, s) orelse 0);
            // Those that would look the same are left out.
            const before = long(ui, s);
            for (sizes) |_| {
                x.size = (x.size + 1) % sizes.len;
                if (long(ui, s) != before and (count(ui, s) > 1 or x.size == 0)) break;
            }
            if (x.at != null) x.at = of(ui, s, at);
        },
        .follow => {
            x.follow = !x.follow;
            if (x.follow and x.at == null) x.at = playing(ui, s) orelse here(ui, s);
        },
    }
}
/// Sideways, the wheel leafs through them.
pub fn wheel(ui: *Ui, s: *const Session, dx: i32) void {
    const x = &ui.segments;
    // The other way it begins anew.
    if (x.turned > 0 and dx < 0 or x.turned < 0 and dx > 0) x.turned = 0;
    x.turned += dx;
    if (@abs(x.turned) < 90) return;
    const by: i32 = if (x.turned > 0) 1 else -1;
    // At the ends the wheel stops, for it never stops on time by itself.
    const to = @as(i32, @intCast(chosen(ui, s) orelse return)) + by;
    x.turned = 0;
    if (to >= 0 and to < count(ui, s)) pick(ui, s, @intCast(to));
}
/// Before the clip is drawn.
pub fn go(ui: *Ui, s: *const Session) void {
    const x = &ui.segments;
    if (x.at != null and x.follow and ui.drag == .none and !ui.control.holds()) if (playing(ui, s)) |i| {
        x.at = i;
    };
}

pub fn draw(ui: *Ui, s: *const Session, left: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const n = count(ui, s);
    const track = ui.listed();
    const now = if (track) here(ui, s) else chosen(ui, s);
    const bars = @divTrunc(long(ui, s), 16);
    var buf: [16]u8 = undefined;
    ui.plate(left, y, 40, h, .body, "←", style.bright, false, .{ .segment = .{ .by = -1 } });
    var x = left + 46;
    if (!track) {
        ui.plate(x, y, 56, h, .body, "ALL", style.bright, now == null, .{ .segment = .all });
        x += 62;
    }
    var right = left + w;
    if (!track) {
        right -= 80;
        ui.plate(right, y, 80, h, .body, "FOLLOW", style.teal, ui.segments.follow, .{ .segment = .follow });
        right -= 6;
    }
    right -= 70;
    ui.plate(right, y, 70, h, .body, style.print(&buf, "{d} BAR{s}", .{ bars, if (bars == 1) "" else "S" }), style.dim, false, .{ .segment = .size });
    right -= 46;
    ui.plate(right, y, 40, h, .body, "→", style.bright, false, .{ .segment = .{ .by = 1 } });
    right -= 6;
    const c = &s.slot().?.clip;
    const pass = clip.passOf(s, c);
    const written = ui.work.sequenceAt(c, pass, clip.songOrigin(s));
    const each: f64 = @floatFromInt(start(ui, s, 1));
    const head: ?f64 = if (s.where()) |at| @mod(@max(0, at), @as(f64, @floatFromInt(c.length()))) else null;
    const all = right - x;
    for (0..n) |k| {
        const i: u32 = @intCast(k);
        const a = x + @divTrunc(all * @as(i32, @intCast(i)), @as(i32, @intCast(n)));
        const b = x + @divTrunc(all * @as(i32, @intCast(i + 1)), @as(i32, @intCast(n))) - 4;
        const lit = now == i;
        const from: i64 = start(ui, s, i);
        const field = style.Area{ .x = a + 2, .y = y + 2, .w = b - a - 4, .h = h - 4 };
        g.rect(a, y, b - a, h, if (lit) style.raised else style.panel);
        // Its notes, all lanes together, as they lie in the clip.
        const p = Picture{ .g = g, .a = field, .from = from, .per = @as(f64, @floatFromInt(field.w * 2)) / each };
        for (written) |m| p.note(m.tick - pass * c.length(), m.pitch, style.lanes[m.lane], lit);
        for (c.notes()) |m| if (m.start < c.length()) p.note(m.start, m.pitch, style.lanes[m.lane], lit);
        if (head) |t| if (of(ui, s, @intFromFloat(t)) == i) {
            g.fine(a * 2 + @as(i32, @intFromFloat((t - @as(f64, @floatFromInt(from))) / each * @as(f64, @floatFromInt((b - a) * 2)))), y * 2, 3, h * 2, style.bright);
        };
        g.frame(a, y, b - a, h, if (lit) style.bright else style.edge);
        if (lit) g.frame(a + 1, y + 1, b - a - 2, h - 2, style.bright);
        const first: i32 = @as(i32, @intCast(i)) * bars + 1;
        const last = @min(first + bars - 1, @divTrunc(clip.steps(s) + 15, 16));
        const name = if (last > first and b - a >= 48) style.print(&buf, "{d}-{d}", .{ first, last }) else style.print(&buf, "{d}", .{first});
        // The number stays readable over the notes.
        g.rect(a + 3, y + 3, Screen.measure(.small, name, 0) + 5, 13, if (lit) style.bright else style.panel);
        g.text(.small, a + 5, y + 3, if (lit) style.back else style.bright, name);
        ui.hit(a, y, b - a, h, .{ .segment = .{ .pick = i } });
    }
}
const Picture = struct {
    g: *Screen,
    a: style.Area,
    from: i64,
    per: f64,
    fn note(p: Picture, tick: i64, pitch: u7, color: u32, lit: bool) void {
        const x: i32 = @intFromFloat(@as(f64, @floatFromInt(tick - p.from)) * p.per);
        if (x < 0 or x >= p.a.w * 2) return;
        // From the second octave to the seventh one.
        const up = std.math.clamp(@as(i32, pitch) - 24, 0, 72);
        const y = p.a.y * 2 + p.a.h * 2 - 4 - @divTrunc(up * (p.a.h * 2 - 6), 72);
        p.g.fine(p.a.x * 2 + x, y, @min(5, p.a.w * 2 - x), 3, if (lit) color else Screen.mix(style.panel, color, 1, 2));
    }
};
