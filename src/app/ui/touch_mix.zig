//! Compact performance mixer. The two banks move independently. Changing
//! channel controls never moves the faders or the master under a performer's hand.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Hands = Session.Hands;
const Knob = Hands.Knob;
const Module = @import("../../rack/module.zig");
const Strip = Module.Strip;
const Label = @import("../../rack/label.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const Area = style.Area;
const print = style.print;
const T = @import("touch.zig");
const Bank = u2;
const bank_labels = Ui.Mix.send_ranges;
const letters = Ui.Mix.send_letters;
const pan_row = 2;

// Each entry occupies one strip row. The same split governs the artwork
// and the full touch targets, including the space either side of a cap.
const Row = struct {
    left: usize,
    right: ?usize = null,

    fn param(r: Row, a: Area, x: i32) usize {
        return if (r.right != null and x >= mid(a)) r.right.? else r.left;
    }
    fn at(i: usize, bank: Bank) Row {
        if (i >= pan_row) return controls[i];
        const first = @as(usize, bank) * 4 + i * 2;
        return .{ .left = Strip.sendIndex(first), .right = Strip.sendIndex(first + 1) };
    }
};
const controls = [_]Row{
    .{ .left = Module.first_send, .right = Module.first_send + 1 },
    .{ .left = Module.first_send + 2, .right = Module.first_send + 3 },
    .{ .left = 1 },
    .{ .left = Strip.width, .right = Strip.trim },
    .{ .left = Strip.cue, .right = Strip.cue + 1 },
};
fn mini(k: usize) bool {
    return Strip.sendSlot(k) != null or k == Strip.cue or k == Strip.cue + 1;
}
const mini_top = 29;
const mini_bottom = 12;
const margin = 10;
const gap = 6;
const heading = 46;
const foot = 44;
const cap = 22;
const off = 0x67768a;

fn box(x: i32, y: i32, w: i32, h: i32) Area {
    return .{ .x = x, .y = y, .w = w, .h = h };
}
fn fl(i: anytype) f32 {
    return @floatFromInt(i);
}
fn steps(delta: i32, pitch: i32) i32 {
    return @intFromFloat(@round(fl(delta) / fl(pitch)));
}
fn mid(a: Area) i32 {
    return a.x + @divTrunc(a.w, 2);
}
fn center(a: Area) i32 {
    return a.y + @divTrunc(a.h, 2);
}

// Work with whole strips and whole rows so no half control can be hit at
// an edge. The last bank may overlap the previous one.
const Layout = struct {
    master: Area,
    channels: Area,
    bar: Area,
    count: i32,
    slots: i32,
    rows: i32,
    pitch: i32,

    fn of(a: Area, size: u8, count: i32) Layout {
        const n: i32 = @min(size, 4);
        const width = 96 + 10 * n;
        const master_w = 100 + 8 * n;
        const right = a.x + a.w - margin;
        const top = a.y + margin;
        const h = a.h - 2 * margin - 52;
        const available = a.w - 2 * margin - master_w - 10;
        const slots = @max(1, @min(count, @divTrunc(available + gap, width + gap)));
        const w = @min(available, slots * (width + gap + 32) - gap);
        const room = h - heading - foot;
        const space = @min(room - 100, @divTrunc(2 * room, 3));
        const min_pitch = 72 + 4 * n;
        const rows = std.math.clamp(@divTrunc(space, min_pitch), 1, @as(i32, controls.len));
        const pitch = @min(min_pitch + 18, @divTrunc(space, rows));
        return .{
            .master = box(right - master_w, top, master_w, h),
            .channels = box(a.x + margin, top, w, h),
            .bar = box(a.x + margin, top + h + 8, a.w - 2 * margin, foot),
            .count = count,
            .slots = slots,
            .rows = rows,
            .pitch = pitch,
        };
    }
    fn column(l: Layout, i: i32) Area {
        const w = l.channels.w + gap;
        const x = @divTrunc(w * i, l.slots);
        return box(l.channels.x + x, l.channels.y, @divTrunc(w * (i + 1), l.slots) - x - gap, l.channels.h);
    }
    fn headingAt(a: Area) Area {
        return box(a.x, a.y, a.w, heading);
    }
    fn row(l: Layout, a: Area, n: i32) Area {
        return box(a.x, a.y + heading + n * l.pitch, a.w, l.pitch);
    }
    fn fader(l: Layout, a: Area, main: bool) Area {
        const y = l.row(a, if (main) 1 else l.rows).y;
        const h = a.y + a.h - foot - y;
        return box(a.x, y, a.w, h - std.math.clamp(h - 88, 12, 24));
    }
    fn half(a: Area, right: bool) Area {
        const split = mid(a);
        return if (right) box(split, a.y, a.x + a.w - split, a.h) else box(a.x, a.y, split - a.x, a.h);
    }
    fn button(a: Area, solo: bool) Area {
        return half(box(a.x, a.y + a.h - foot, a.w, foot), solo);
    }
    fn pan(a: Area) Area {
        const w = @min(46, @divTrunc(a.w - 36, 2));
        return box(a.x + w, a.y, a.w - 2 * w, a.h);
    }
    fn bankKey(a: Area, n: Bank) Area {
        const knob = pan(a);
        const x = if (n < 2) a.x else knob.x + knob.w;
        const top = n % 2 == 0;
        const y = if (top) a.y else center(a);
        return box(x, y, knob.x - a.x, if (top) center(a) - y else a.y + a.h - y);
    }
    fn arrow(l: Layout, i: usize) Area {
        const w: i32 = if (l.bar.w < 800) 78 else 110;
        const end = l.bar.w - @as(i32, if (l.limit(true) > 0) 192 else 0);
        const x = [_]i32{ 0, end - w, l.bar.w - 180, l.bar.w - 48 };
        return box(l.bar.x + x[i], l.bar.y, if (i < 2) w else 48, l.bar.h);
    }
    fn slider(l: Layout) Area {
        const btn = l.arrow(0);
        return box(btn.x + btn.w + gap, l.bar.y, l.arrow(1).x - btn.x - btn.w - 2 * gap, l.bar.h);
    }
    fn handle(l: Layout, first: i32) Area {
        const a = l.slider();
        const w = @max(122, @divTrunc(a.w * l.slots, l.count));
        const last = l.limit(false);
        const dx = if (last == 0) 0 else @divTrunc(first * (a.w - w) + @divTrunc(last, 2), last);
        return box(a.x + dx, a.y, w, a.h);
    }
    fn limit(l: Layout, vertical: bool) i32 {
        return if (vertical) @as(i32, controls.len) - l.rows else @max(0, l.count - l.slots);
    }
};

const Button = enum { left, right, above, below };
const Target = union(enum) {
    space,
    browse,
    page: Button,
    bank: struct { id: u32, index: Bank },
    select: u32,
    toggle: Knob,
    adjust: Knob,
};

const Press = struct {
    target: Target,
    x: i32,
    y: i32,
    first: i32,
    row: i32,
    twice: bool,
    grab: i32 = 0,
    what: enum { tap, x, y, adjust } = .tap,
    value: f32 = 0,
    way: f32 = 0,
};

pub const State = struct {
    first: i32 = 0,
    row: i32 = 0,
    wheel_x: i32 = 0,
    wheel_y: i32 = 0,
    touch: ?Press = null,
    // Hit the controls in the last drawn frame. A wheel event or a project
    // edit can change the pending row or strip order before the next frame.
    layout: ?Layout = null,
    displayed_row: i32 = 0,
    displayed_first: i32 = 0,
    ids: [Session.max_strips]u32 = @splat(0),
    displayed_banks: [Session.max_strips]Bank = @splat(0),
    // Track numbers stay put across moves and folds. Check the channel ID
    // as a deleted track's number can be reused by a new one.
    banks: [Session.max_strips]struct { id: u32 = 0, index: Bank = 0 } = @splat(.{}),
    out: u32 = 0,

    fn scroll(st: *State, vertical: bool, to: i32) void {
        const l = st.layout orelse return;
        const at = if (vertical) &st.row else &st.first;
        at.* = std.math.clamp(to, 0, l.limit(vertical));
    }
    fn target(st: *const State, x: i32, y: i32) Target {
        const l = st.layout orelse return .space;
        if (l.bar.has(x, y)) {
            if (l.slider().has(x, y) and l.limit(false) > 0) return .browse;
            for (std.enums.values(Button), 0..) |b, i| {
                if (l.limit(i >= 2) > 0 and l.arrow(i).has(x, y)) return .{ .page = b };
            }
            return .space;
        }
        const main = l.master.has(x, y);
        const a, const id, const bank = if (main) .{ l.master, st.out, @as(Bank, 0) } else for (0..@intCast(l.slots)) |i| {
            const col = l.column(@intCast(i));
            if (col.has(x, y)) break .{ col, st.ids[i], st.displayed_banks[i] };
        } else return .space;
        if (id == 0) return .space;
        if (Layout.headingAt(a).has(x, y)) return .{ .select = id };
        const rail = l.fader(a, main);
        if (y < rail.y) {
            const r = @divTrunc(y - a.y - heading, l.pitch);
            const i = st.displayed_row + r;
            if (!main and i == pan_row) {
                const area = l.row(a, r);
                for (0..bank_labels.len) |n| {
                    if (Layout.bankKey(area, @intCast(n)).has(x, y))
                        return .{ .bank = .{ .id = id, .index = @intCast(n) } };
                }
            }
            const k: usize = if (main) Strip.output_trim else Row.at(@intCast(i), bank).param(a, x);
            return .{ .adjust = .{ .id = id, .index = @intCast(k) } };
        }
        if (y < a.y + a.h - foot) return .{ .adjust = .{ .id = id, .index = 0 } };
        if (main) return .space;
        return .{ .toggle = .{ .id = id, .index = if (Layout.button(a, true).has(x, y)) 3 else 2 } };
    }
};

fn channel(s: *const Session, id: u32) ?usize {
    if (id == s.out.id) return s.strips.items.len;
    for (s.strips.items, 0..) |*track, i| if (track.channel.id == id and !Session.Groups.hidden(s, i)) return i;
    return null;
}
fn valid(s: *const Session, k: Knob) ?*Module {
    const m = s.patch.find(k.id) orelse return null;
    if (k.index >= m.params.len or channel(s, k.id) == null) return null;
    return m;
}
fn mark(ui: *Ui, s: *Session) void {
    // Do not move focus, close the timeline or change a clip selection.
    if (!s.mix.preview and !s.hands.writing() and !s.trail.on()) s.history.mark(s) catch |e| ui.say(e);
}

pub fn down(ui: *Ui, s: *Session, _: *Ui, x: i32, y: i32, clicks: usize) void {
    resign(ui, s);
    const st = &ui.touch.mix;
    const l = st.layout orelse return;
    var p = Press{ .target = st.target(x, y), .first = st.first, .row = st.row, .x = x, .y = y, .twice = clicks > 1 };
    if (p.target == .adjust) {
        const k = p.target.adjust;
        const m = valid(s, k) orelse return;
        p.value = m.shareAt(k.index, m.baseValue(k.index));
        p.way = if (k.index == 0)
            fl(@max(1, l.fader(l.master, m == s.out).h - cap - 6))
        else if (m != s.out and mini(k.index))
            fl(l.pitch - mini_top - mini_bottom)
        else
            155;
    } else if (p.target == .browse) {
        const handle = l.handle(st.displayed_first);
        // Keep the exact initial position, even if several tracks share a pixel.
        const last = l.limit(false);
        const bar = l.slider();
        p.grab = if (handle.has(x, y))
            (x - bar.x) * last - st.displayed_first * (bar.w - handle.w)
        else
            @divTrunc(handle.w, 2) * last;
        browse(st, l, x, p.grab);
    }
    st.touch = p;
}
fn browse(st: *State, l: Layout, x: i32, grab: i32) void {
    const a = l.slider();
    const travel = a.w - l.handle(0).w;
    if (travel <= 0) return;
    const at = std.math.clamp(x - a.x, 0, a.w) * l.limit(false) - grab;
    st.scroll(false, @divTrunc(at + @divTrunc(travel, 2), travel));
}

pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const st = &ui.touch.mix;
    const l = st.layout orelse return;
    const p = if (st.touch) |*p| p else return;
    if (p.target == .browse) return browse(st, l, x, p.grab);
    const dx = p.x - x;
    const dy = p.y - y;
    if (p.what == .tap) {
        if (@max(@abs(dx), @abs(dy)) < 6) return;
        // Lock the direction on the first deliberate move. A swipe across
        // a row of faders never changes a level or fires a mute on release.
        if (@abs(dx) > @abs(dy)) {
            p.what = .x;
        } else if (p.target == .adjust) {
            const k = p.target.adjust;
            const m = valid(s, k) orelse return;
            p.value = m.shareAt(k.index, m.baseValue(k.index));
            Hands.hold(s, k, null);
            p.what = .adjust;
        } else p.what = .y;
    }
    switch (p.what) {
        .x => st.scroll(false, p.first + steps(dx, l.column(0).w + gap)),
        .y => st.scroll(true, p.row + steps(dy, l.pitch)),
        .adjust => {
            const k = p.target.adjust;
            if (valid(s, k) == null) return;
            const way = p.way * @as(f32, if (ui.fine) 10 else 1);
            p.value = std.math.clamp(p.value + fl(dy) / way, 0, 1);
            p.y = y;
            Hands.turn(s, k, p.value);
        },
        .tap => unreachable,
    }
}

pub fn resign(ui: *Ui, s: *Session) void {
    const st = &ui.touch.mix;
    const p = st.touch orelse return;
    st.touch = null;
    if (p.what == .adjust) {
        Hands.leave(s, p.target.adjust);
        mark(ui, s);
    }
}

pub fn up(ui: *Ui, s: *Session, owner: *Ui, x: i32, y: i32) void {
    const st = &ui.touch.mix;
    defer resign(ui, s);
    const l = st.layout orelse return;
    const p = st.touch orelse return;
    // A touch driver may coalesce the last motion into the release.
    if (p.target == .browse) return browse(st, l, x, p.grab);
    if (p.what == .x or p.what == .y or (p.what == .adjust and p.y != y)) move(ui, s, x, y);
    if (p.what != .tap or @max(@abs(p.x - x), @abs(p.y - y)) >= 6 or !std.meta.eql(p.target, st.target(x, y))) return;
    switch (p.target) {
        .space, .browse => {},
        .bank => |b| {
            const i = channel(s, b.id) orelse return;
            if (i == s.strips.items.len) return;
            st.banks[s.strips.items[i].number] = .{ .id = b.id, .index = b.index };
            // On a short screen, bring the newly chosen sends into view.
            st.scroll(true, 0);
        },
        .select => |id| owner.select(s, channel(s, id) orelse return),
        .toggle => |k| {
            const m = valid(s, k) orelse return;
            Hands.pick(s, k, @intFromBool(m.baseNearest(k.index) == 0));
            s.balance();
            mark(ui, s);
        },
        .adjust => |k| if (p.twice) {
            const m = valid(s, k) orelse return;
            Hands.hold(s, k, null);
            Hands.turn(s, k, m.shareAt(k.index, fl(m.begins(k.index))));
            Hands.leave(s, k);
            mark(ui, s);
        },
        .page => |b| switch (b) {
            .left => st.scroll(false, st.first - l.slots),
            .right => st.scroll(false, st.first + l.slots),
            .above => st.scroll(true, st.row - l.rows),
            .below => st.scroll(true, st.row + l.rows),
        },
    }
}

pub fn wheel(ui: *Ui, _: *Session, x: i32, y: i32, dx: i32, dy: i32) void {
    const st = &ui.touch.mix;
    const l = st.layout orelse return;
    if (st.touch != null) return;
    const horizontal = @abs(dx) > @abs(dy);
    const over_rows = (l.channels.has(x, y) and y < l.fader(l.channels, false).y) or
        (l.bar.has(x, y) and x >= l.arrow(2).x and l.limit(true) > 0);
    const vertical = !horizontal and l.rows < controls.len and (over_rows or l.limit(false) == 0);
    const carry = if (vertical) &st.wheel_y else &st.wheel_x;
    carry.* +|= if (horizontal) dx else dy;
    const delta = @divTrunc(carry.*, 12);
    carry.* = @rem(carry.*, 12);
    if (delta != 0) st.scroll(vertical, (if (vertical) st.row else st.first) + delta);
}

fn peak(m: *const Module) f32 {
    const v: f32 = @bitCast(m.level.load(.monotonic));
    return if (std.math.isFinite(v)) @max(0, v) else 0;
}

fn title(g: *Screen, s: *const Session, a: Area, ink: u32, selected: bool, i: usize) void {
    const main = i == s.strips.items.len;
    const head = Layout.headingAt(a);
    const fill = Screen.mix(T.surface, ink, if (selected) 31 else 9, 100);
    T.box(g, head, 7, fill, if (selected) ink else Screen.mix(T.line, ink, 35, 100));
    const cx = mid(a);
    if (selected) g.glow(fl(cx * 2), fl(a.y * 2 + 5), 66, ink, 0.22);
    T.round(g, box(cx - 14, a.y + 1, 28, 3), 1, ink);
    var name: [Label.room + 8]u8 = undefined;
    const label = if (!main) s.called(i, &name) else if (s.mix.preview) "PREVIEW" else "Master";
    T.label(g, box(a.x + 3, a.y + 2, a.w - 6, heading - 2), .value, if (selected) T.text else ink, label);
}

// Only show numbers on the control being touched. The whole half-strip
// stays live, so there is no need to land directly on the small cap.
fn control(g: *Screen, a: Area, m: *const Module, k: usize, ink: u32, routed: bool, held: bool) void {
    const main = m.kind == .out;
    const slot = if (main) null else Strip.sendSlot(k);
    const slider = !main and mini(k);
    const color: u32 = if (!routed and !held) Screen.mix(off, ink, 1, 3) else ink;
    const share = m.shareAt(k, m.heard(k));
    const x = mid(a);
    var buf: [24]u8 = undefined;
    const v = m.nearest(k);
    const label: []const u8 = if (held) blk: {
        if (main or k == Strip.trim) break :blk print(&buf, "{d:.1} dB", .{fl(v) * 0.1});
        if (k == 1) break :blk if (v == 0) "Center" else print(&buf, "{s}{d}", .{ if (v < 0) "L " else "R ", @abs(v) });
        break :blk print(&buf, "{d}%", .{v});
    } else if (main) "TRIM" else switch (k) {
        1 => "PAN",
        Strip.trim => "TRIM",
        Strip.width => "WIDTH",
        Strip.cue => "CUE 1",
        Strip.cue + 1 => "CUE 2",
        else => letters[slot.? .. slot.? + 1],
    };
    if (held) T.box(g, box(a.x + 1, a.y + 1, a.w - 2, a.h - 2), 6, Screen.mix(T.surface, ink, 1, 6), color);
    const y = center(a) + 9;
    g.center(.small, x, if (slider) a.y + 12 else y - 28, if (held) T.text else if (routed) color else T.muted, label, 0);
    if (!slider) {
        const default = m.shareAt(k, fl(m.begins(k)));
        if (held or @abs(share - default) > 0.005) g.glow(fl(2 * x), fl(2 * y), 44, color, if (held) 0.37 else 0.16);
        g.disc(fl(x * 2), fl(y * 2), 30, 0x0a0c11, 1);
        g.disc(fl(x * 2), fl(y * 2 - 1), 22, 0x252e39, 1);
        g.knob(x, y, true, default, share, 0x445164, color);
        return;
    }
    if (slot != null and !held) {
        // A hollow LED marks a stored send with no live destination.
        g.disc(fl(2 * x - 23), fl(2 * a.y + 24), 4, if (routed) ink else T.muted, 1);
        if (!routed) g.disc(fl(2 * x - 23), fl(2 * a.y + 24), 2.5, T.surface, 1);
    }
    const top = a.y + mini_top;
    const floor = a.y + a.h - mini_bottom;
    const travel = floor - top;
    const thumb = floor - @as(i32, @intFromFloat(@round(share * fl(travel))));
    T.round(g, box(x - 4, top - 4, 8, travel + 8), 3, 0x070a0e);
    g.rect(x - 1, thumb, 2, floor - thumb + 1, color);
    for (0..5) |j| {
        const at = top + @divTrunc(travel * @as(i32, @intCast(j)), 4);
        const len: i32 = if (j % 2 == 0) 7 else 4;
        g.rect(x - 7 - len, at, len, 1, off);
        g.rect(x + 7, at, len, 1, off);
    }
    // A dark ridged slider with a bright pointer line and a short shadow.
    if (held or routed and share > 0.001) g.glow(fl(2 * x), fl(2 * thumb), 39, color, if (held) 0.43 else 0.21);
    T.round(g, box(x - 15, thumb - 5, 30, 15), 3, 0x080a0e);
    T.box(g, box(x - 15, thumb - 7, 30, 15), 3, 0x262e3a, if (held) ink else 0x556071);
    g.rect(x - 12, thumb - 5, 24, 1, 0x667284);
    g.rect(x - 12, thumb + 4, 24, 1, T.bg);
    g.rect(x - 13, thumb - 1, 26, 3, if (held) T.text else color);
}

fn fader(g: *Screen, m: *const Module, a: Area, readout: i32, color: u32, held: bool) void {
    const x = mid(a);
    const top = a.y + cap / 2 + 3;
    const travel = a.h - cap - 6;
    const floor = top + travel;
    const v = m.heard(0);
    const thumb = floor - @as(i32, @intFromFloat(@round(m.shareAt(0, v) * fl(travel))));
    const spec = &m.about.params[0];
    const meter = a.x + a.w - 17;
    const high = peak(m);
    const rise: i32 = @intFromFloat(@round(@min(1, Module.fadeOf(spec, high * 100)) * fl(travel)));
    const unity: i32 = @intFromFloat(@round(Module.fadeOf(spec, 100) * fl(travel)));
    T.round(g, box(x - 4, top - 3, 8, travel + 6), 4, T.bg);
    T.round(g, box(x - 1, thumb, 2, @max(1, floor - thumb)), 1, color);
    T.round(g, box(meter - 2, top - 3, 10, travel + 6), 4, T.bg);
    var d: i32 = 0;
    while (d < travel) : (d += 6) {
        const tone: u32 = if (d >= rise) 0x26303b else if (d >= unity) T.red else if (d * 4 > unity * 3) T.amber else T.accent;
        g.rect(meter, floor - d - 3, 6, 4, tone);
    }
    if (high >= 1) g.rect(meter, top, 6, 4, T.red);
    var buf: [28]u8 = undefined;
    inline for (.{ 0, -3, -6, -9, -12, -18, -24, -36, -48 }) |db| {
        const amp = comptime 100 * std.math.pow(f32, 10, @as(f32, db) / 20.0);
        const at = floor - @as(i32, @intFromFloat(@round(Module.fadeOf(spec, amp) * fl(travel))));
        const light = db == 0;
        const line: u32 = if (light) T.text else if (db == -6 or db == -12 or db == -24) T.muted else off;
        const len: i32 = if (light) 10 else 5;
        g.rect(x - 12 - len, at, len, 1, line);
        if (light or (m.kind == .out and travel >= 125 and (db == -6 or db == -12 or db == -24))) {
            g.center(.small, x - 32, at, line, print(&buf, "{d}", .{db}), 0);
        }
    }
    g.glow(fl(2 * x), fl(2 * thumb), 55, color, if (held) 0.43 else 0.23);
    T.round(g, box(x - 19, thumb - cap / 2 + 2, 38, cap), 5, 0x06080b);
    T.box(g, box(x - 19, thumb - cap / 2, 38, cap), 5, Screen.mix(0x232b37, color, if (held) 32 else 10, 100), color);
    g.rect(x - 15, thumb - 1, 30, 2, if (held) T.text else color);
    const text = if (v <= 0) "-inf dB" else print(&buf, "{d:.1} dB", .{@import("fx").dsp.decibels(v * 0.01)});
    T.label(g, box(a.x, a.y + a.h, a.w, readout), if (readout < 18) .small else .value, if (held) color else T.text, text);
}

fn switches(g: *Screen, m: *const Module, a: Area) void {
    for ([_]bool{ false, true }) |solo| {
        const at = Layout.button(a, solo);
        const on = m.nearest(if (solo) 3 else 2) != 0;
        const ink: u32 = if (solo) T.amber else T.red;
        if (on) g.glow(fl(mid(at) * 2), fl(center(at) * 2), 66, ink, 0.36);
        T.box(g, box(at.x + 3, at.y + 2, at.w - 6, at.h - 6), 6, if (on) ink else 0x202835, if (on) T.text else 0x384455);
        T.label(g, at, .value, if (on) T.bg else T.text, if (solo) "S" else "M");
    }
}

fn holding(st: *const State, m: *const Module, k: usize) bool {
    const p = st.touch orelse return false;
    return p.target == .adjust and p.what != .x and p.target.adjust.id == m.id and p.target.adjust.index == k;
}
fn banks(g: *Screen, st: *const State, a: Area, id: u32, current: Bank, ink: u32) void {
    for (bank_labels, 0..) |label, n| {
        const key = Layout.bankKey(a, @intCast(n));
        const size = @min(key.w, key.h, 40) - 4;
        const half = @divTrunc(size, 2);
        const face = box(mid(key) - half, center(key) - half, size, size);
        const held = if (st.touch) |p| p.what == .tap and p.target == .bank and
            p.target.bank.id == id and p.target.bank.index == n else false;
        const active = current == n;
        const fill: u32 = if (held) ink else if (active) Screen.mix(T.surface, ink, 1, 4) else 0x1b222d;
        if (active) g.glow(fl(mid(key) * 2), fl(center(key) * 2), fl(size + 12), ink, 0.19);
        T.box(g, face, 5, fill, if (active or held) ink else 0x374353);
        T.label(g, face, .small, if (held) T.bg else if (active) ink else T.muted, label);
    }
}
fn strip(g: *Screen, s: *const Session, st: *const State, l: Layout, i: usize, a: Area, selected: bool, bank: Bank) void {
    const main = i == s.strips.items.len;
    const m = if (main) s.out else s.strips.items[i].channel;
    const ink: u32 = if (main) T.amber else Ui.grid.colorAt(s, i);
    T.box(g, a, 8, if (main) 0x1e2023 else T.surface, if (selected) Screen.mix(T.line, ink, 1, 2) else T.line);
    title(g, s, a, ink, selected, i);
    if (main) {
        control(g, l.row(a, 0), m, Strip.output_trim, ink, true, holding(st, m, Strip.output_trim));
        const level = peak(m);
        const b = box(a.x + 4, a.y + a.h - foot + 2, a.w - 8, foot - 6);
        T.box(g, b, 5, T.bg, if (level >= 1) T.red else T.line);
        var text: [24]u8 = undefined;
        g.center(.small, mid(b), center(b) - 8, T.muted, "PEAK", 2);
        g.center(.body, mid(b), center(b) + 8, if (level >= 1) T.red else T.amber, if (level < 1e-5) "-inf dB" else print(&text, "{d:.1} dB", .{@import("fx").dsp.decibels(level)}), 0);
    } else {
        const routes = Ui.Mix.routed(s, m);
        var r: i32 = 0;
        while (r < l.rows) : (r += 1) {
            const row = Row.at(@intCast(st.row + r), bank);
            const area = l.row(a, r);
            if (st.row + r == pan_row) banks(g, st, area, m.id, bank, ink);
            for ([_]?usize{ row.left, row.right }, 0..) |idx, side| {
                const k = idx orelse continue;
                const region = if (row.right != null) Layout.half(area, side == 1) else Layout.pan(area);
                const routed = if (Strip.sendSlot(k)) |slot| routes[slot] else true;
                control(g, region, m, k, ink, routed, holding(st, m, k));
            }
            g.rect(a.x + 8, area.y + area.h - 1, a.w - 16, 1, T.line);
        }
        switches(g, m, a);
    }
    const rail = l.fader(a, main);
    fader(g, m, rail, a.y + a.h - foot - rail.y - rail.h, ink, holding(st, m, 0));
}

fn navigation(g: *Screen, st: *const State, l: Layout) void {
    const vertical = l.limit(true) > 0;
    for (0..4) |i| {
        const v = i >= 2;
        if (v and !vertical) break;
        const a = l.arrow(i);
        const at = if (v) st.row else st.first;
        const back = i % 2 == 0;
        const on = if (back) at > 0 else at < l.limit(v);
        const ink: u32 = if (on) T.accent else off;
        T.box(g, a, 7, if (on) 0x1b2b30 else T.surface, if (on) 0x355155 else T.line);
        const x = fl(2 * if (v) mid(a) else if (back) a.x + 18 else a.x + a.w - 18);
        const y = fl(2 * center(a));
        const d: f32 = if (back) -1 else 1;
        for ([_]f32{ -1, 1 }) |sign| {
            if (v) g.line(x + sign * 12, y - d * 6, x, y + d * 6, 4, ink) else g.line(x - d * 6, y + sign * 12, x + d * 6, y, 4, ink);
        }
        if (!v) g.center(.value, mid(a) + @as(i32, if (back) 10 else -10), center(a), ink, "PAGE", 0);
    }
    var text: [48]u8 = undefined;
    if (vertical) {
        const rows = l.arrow(2);
        const x = rows.x + 90;
        g.center(.small, x, rows.y + 13, T.muted, "ROWS", 1);
        g.center(.body, x, rows.y + 31, T.text, print(&text, "{d}–{d} / {d}", .{ st.row + 1, st.row + l.rows, controls.len }), 0);
    }
    const bar = l.slider();
    const handle = l.handle(st.first);
    const live = l.limit(false) > 0;
    const held = st.touch != null and st.touch.?.target == .browse;
    T.box(g, bar, 7, 0x090d12, T.line);
    if (live) {
        const count = @min(l.count, @divTrunc(bar.w, 8));
        var i: i32 = 0;
        while (i < count) : (i += 1) {
            const x = bar.x + @divTrunc((2 * i + 1) * bar.w, 2 * count);
            const h: i32 = if (@mod(i, 4) == 0) 14 else 8;
            g.rect(x, center(bar) - @divTrunc(h, 2), 2, h, if (h == 14) 0x505c6b else T.line);
        }
        T.box(g, box(handle.x, handle.y + 3, handle.w, handle.h - 6), 6, if (held) 0x255d53 else 0x193633, if (held) T.text else T.accent);
        for ([_]i32{ 9, 12, handle.w - 13, handle.w - 10 }) |offset| g.rect(handle.x + offset, handle.y + 16, 1, 12, T.accent);
    }
    const prefix = if (handle.w >= 196) "TRACKS " else "";
    T.label(g, handle, .body, if (live) T.text else T.muted, print(&text, "{s}{d}–{d} / {d}", .{ prefix, st.first + 1, st.first + l.slots, l.count }));
}

pub fn draw(ui: *Ui, s: *Session, owner: *Ui, area: Area) void {
    const g = &ui.screen;
    const st = &ui.touch.mix;
    st.layout = null;
    if (area.w < 580 or area.h < 310) return;
    var tracks: [Session.max_strips]usize = undefined;
    var count: usize = 0;
    for (s.strips.items, 0..) |_, i| {
        if (Session.Groups.hidden(s, i)) continue;
        tracks[count] = i;
        count += 1;
    }
    if (count == 0) return;
    const l = Layout.of(area, ui.touch.size, @intCast(count));
    st.layout = l;
    st.scroll(false, st.first);
    st.scroll(true, st.row);
    st.displayed_row = st.row;
    st.displayed_first = st.first;
    var j: i32 = 0;
    while (j < l.slots) : (j += 1) {
        const index = tracks[@intCast(st.first + j)];
        const track = &s.strips.items[index];
        const saved = st.banks[track.number];
        const bank = if (saved.id == track.channel.id) saved.index else 0;
        st.ids[@intCast(j)] = track.channel.id;
        st.displayed_banks[@intCast(j)] = bank;
        strip(g, s, st, l, index, l.column(j), !owner.master and s.open.strip == index, bank);
    }
    st.out = s.out.id;
    strip(g, s, st, l, s.strips.items.len, l.master, owner.master, 0);
    navigation(g, st, l);
}

const Test = @import("tests.zig").Test;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

fn show(t: Test, w: i32, h: i32) Layout {
    t.ui.screen.resizeTouch(w, h);
    T.draw(t.ui, t.s, t.ui, .quick_mix);
    return t.ui.touch.mix.layout.?;
}

fn tap(t: Test, a: Area, clicks: usize) void {
    T.down(t.ui, t.s, t.ui, mid(a), center(a), clicks);
    T.up(t.ui, t.s, t.ui, mid(a), center(a));
}

test "Quick Mix pages every row at minimum size and pins the master across track banks" {
    const t = try Test.init();
    defer t.deinit();
    for (0..10) |_| _ = try t.s.addTrack(.audio);
    const last = try t.s.addTrack(.back);
    const st = &t.ui.touch.mix;
    const l = show(t, 640, 400);
    const first = l.column(0);
    const rail = l.fader(first, false);
    try expect(l.slots >= 3 and l.slots < l.count);
    try expect(rail.h >= 88 and l.pitch >= 44 and Layout.button(first, false).w >= 44);
    const master = l.fader(l.master, true);
    const value = l.row(first, 0);
    for (controls, 0..) |row, i| {
        try equal(@as(i32, @intCast(i)), st.row);
        const left = if (i == pan_row) mid(value) else mid(Layout.half(value, false));
        const right = if (i == pan_row) mid(value) else mid(Layout.half(value, true));
        try expect(Layout.half(value, false).w >= 44);
        try equal(row.left, st.target(left, center(value)).adjust.index);
        try equal(row.right orelse row.left, st.target(right, center(value)).adjust.index);
        try equal(0, st.target(mid(rail), center(rail)).adjust.index);
        tap(t, l.arrow(3), 1);
        try equal(row.left, st.target(left, center(value)).adjust.index);
        _ = show(t, 640, 400);
    }
    tap(t, l.arrow(1), 1);
    _ = show(t, 640, 400);
    try equal(l.slots, st.first);
    T.wheel(t.ui, t.s, mid(rail), center(rail), std.math.maxInt(i32), 0);
    _ = show(t, 640, 400);
    try equal(t.s.strips.items[last].channel.id, st.ids[@intCast(l.slots - 1)]);
    try equal(t.s.out.id, st.target(mid(master), center(master)).adjust.id);
    const big = show(t, 2000, 1050);
    try equal(@as(i32, controls.len), big.rows);
    try equal(0, st.row);
    try equal(0, st.first);
    try expect(big.fader(big.column(0), false).h > 250);
}

test "Quick Mix gestures write only after a vertical drag and undo in the project" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const second = try s.addTrack(.audio);
    Session.Timeline.choose(s, second);
    ui.view = .timeline;
    const l = show(t, 1040, 720);
    const c = l.column(0);
    const m = s.strips.items[0].channel;
    const before = m.get(0);
    try s.history.mark(s);
    const a = l.fader(c, false);
    tap(t, a, 1);
    try equal(before, m.get(0));
    T.down(ui, s, ui, mid(a), center(a), 1);
    T.move(ui, s, mid(a) + 20, center(a) - 2);
    T.move(ui, s, mid(a), center(a) + 100);
    T.up(ui, s, ui, mid(a), center(a));
    try equal(before, m.get(0));
    T.down(ui, s, ui, mid(a), center(a), 1);
    T.move(ui, s, mid(a), center(a) + a.h);
    try equal(0, m.get(0));
    try equal(1, s.hands.held.items.len);
    T.resign(ui, s);
    try equal(0, s.hands.held.items.len);
    try expect(s.time.front and s.open.strip == second and ui.view == .timeline);
    try expect(try s.history.undo(s));
    try equal(before, s.strips.items[0].channel.get(0));
}

test "Quick Mix carries a stored send into a return, resets it and never fires a cancelled mute" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    const m = s.strips.items[0].channel;
    const l = show(t, 980, 780);
    const a = Layout.half(l.row(l.column(0), 0), false);
    try expect(!Ui.Mix.routed(s, m)[0]);
    T.down(ui, s, ui, mid(a), center(a), 1);
    T.move(ui, s, mid(a), center(a) - 80);
    T.up(ui, s, ui, mid(a), center(a) - 80);
    try expect(m.get(Module.first_send) > 0);
    _ = try s.addTrack(.back);
    try expect(Ui.Mix.routed(s, m)[0]);
    _ = show(t, 980, 780);
    tap(t, a, 2);
    try equal(0, m.get(Module.first_send));
    const mute = Layout.button(l.column(0), false);
    T.down(ui, s, ui, mid(mute), center(mute), 1);
    T.resign(ui, s);
    T.up(ui, s, ui, mid(mute), center(mute));
    try equal(0, m.get(2));
    tap(t, mute, 1);
    try equal(1, m.get(2));
    tap(t, Layout.button(l.column(0), true), 1);
    try equal(1, m.get(3));
}

test "Quick Mix skips folded members and discards stale targets after deleting a strip" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    _ = try s.addTrack(.audio);
    const other = try s.addTrack(.audio);
    const leader = try Session.Groups.gather(s, Session.bit(1) | Session.bit(other));
    Session.Groups.fold(s, leader, true);
    const compact = show(t, 1050, 700);
    try equal(2, compact.count);
    try equal(s.strips.items[leader].channel.id, t.ui.touch.mix.ids[1]);
    Session.Groups.fold(s, leader, false);
    const all = show(t, 1050, 700);
    try equal(4, all.count);
    const mute = Layout.button(all.column(2), false);
    try s.removeStrip(2);
    tap(t, mute, 1);
    try equal(0, s.strips.items[2].channel.get(2));
}

test "Quick Mix page buttons and session slider reach the last track and leave volume untouched" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    for (0..17) |_| _ = try s.addTrack(.midi);
    const st = &ui.touch.mix;
    const l = show(t, 640, 400);
    const bar = l.slider();
    const h = l.handle(0);
    try expect(bar.h >= 44 and h.w >= 100 and h.w < bar.w);
    try expect(bar.x > l.arrow(0).x + l.arrow(0).w and bar.x + bar.w < l.arrow(1).x);
    const m = s.strips.items[0].channel;
    const before = m.get(0);
    const x = h.x + 7;
    const y = center(bar);
    T.down(ui, s, ui, x, y, 1);
    try equal(0, st.first);
    T.move(ui, s, x + @divTrunc(bar.w - h.w, 2), y - 44);
    try expect(st.first > 0 and st.first < l.limit(false));
    _ = show(t, 640, 400);
    T.up(ui, s, ui, bar.x + bar.w, 20);
    try equal(l.limit(false), st.first);
    _ = show(t, 640, 400);
    try equal(s.strips.items[17].channel.id, st.ids[@intCast(l.slots - 1)]);
    tap(t, l.arrow(0), 1);
    try equal(l.limit(false) - l.slots, st.first);
    _ = show(t, 640, 400);
    tap(t, l.arrow(1), 1);
    try equal(l.limit(false), st.first);
    _ = show(t, 640, 400);
    T.down(ui, s, ui, bar.x + 1, y, 1);
    T.up(ui, s, ui, bar.x + 1, y);
    try equal(0, st.first);
    try equal(0, st.row);
    try equal(before, m.get(0));
    try equal(0, s.hands.held.items.len);
    // The grip remains legible at the maximum session size.
    const dense = Layout.of(ui.touch.area, 4, Session.max_strips);
    const last = dense.handle(dense.limit(false));
    try equal(dense.slider().x + dense.slider().w, last.x + last.w);
}

test "Quick Mix vertical mini sliders travel independently in pairs" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    const m = s.strips.items[0].channel;
    const l = show(t, 1280, 900);
    try equal(@as(i32, controls.len), l.rows);
    for ([_]i32{ 0, 1, 4 }) |r| {
        const area = l.row(l.column(0), r);
        const row = controls[@intCast(r)];
        const a = Layout.half(area, true);
        const x = mid(a);
        const y = a.y + a.h - mini_bottom;
        const top = a.y + mini_top;
        T.down(ui, s, ui, x, y, 1);
        T.move(ui, s, x, top);
        T.up(ui, s, ui, x, top);
        try equal(100, m.get(row.right.?));
        try equal(0, m.get(row.left));
        tap(t, a, 2);
        try equal(0, m.get(row.right.?));
    }
    try equal(0, s.hands.held.items.len);
}

test "Quick Mix banks switch the four sliders per strip through send P without moving pan" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    _ = try s.addTrack(.audio);
    const m = s.strips.items[0].channel;
    const other = s.strips.items[1].channel;
    const st = &ui.touch.mix;
    const l = show(t, 1000, 910);
    const a = l.column(0);
    const pan = l.row(a, pan_row);
    for (0..bank_labels.len) |n| {
        const key = Layout.bankKey(pan, @intCast(n));
        try equal(n, st.target(mid(key), center(key)).bank.index);
        tap(t, key, 1);
        _ = show(t, 1000, 910);
        try equal(n, st.displayed_banks[0]);
        try equal(0, st.displayed_banks[1]);
        try equal(1, st.target(mid(pan), center(pan)).adjust.index);
        for (0..4) |j| {
            const area = Layout.half(l.row(a, @intCast(j / 2)), j % 2 == 1);
            const x = mid(area);
            const y = area.y + area.h - mini_bottom;
            const k = Strip.sendIndex(n * 4 + j);
            try equal(k, st.target(x, y).adjust.index);
            T.down(ui, s, ui, x, y, 1);
            T.move(ui, s, x, area.y + mini_top);
            T.up(ui, s, ui, x, area.y + mini_top);
            try equal(100, m.get(k));
            try equal(0, other.get(k));
        }
    }
    for (0..Module.sends) |slot| {
        try equal(100, m.get(Strip.sendIndex(slot)));
        try equal(0, m.get(Strip.tapIndex(slot)));
    }
    try equal(0, m.get(1));
    try equal(0, m.get(Strip.trim));
    try equal(100, m.get(Strip.width));
    try equal(0, m.get(Strip.cue));
    for (0..Module.sends) |_| _ = try s.addTrack(.back);
    try expect(Ui.Mix.routed(s, m)[15]);
    _ = show(t, 1000, 910);
    tap(t, st.layout.?.arrow(1), 1);
    _ = show(t, 1000, 910);
    tap(t, st.layout.?.arrow(0), 1);
    _ = show(t, 1000, 910);
    try equal(3, st.displayed_banks[0]);
    try equal(0, st.displayed_banks[1]);
    tap(t, Layout.half(l.row(st.layout.?.column(0), 1), true), 2);
    try equal(0, m.get(Strip.sendIndex(15)));
    try equal(100, m.get(Strip.sendIndex(3)));
}

test "Quick Mix small screens reveal the chosen send bank and a swipe cancels the bank button" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    const st = &ui.touch.mix;
    const l = show(t, 640, 400);
    st.scroll(true, pan_row);
    _ = show(t, 640, 400);
    const pan = l.row(l.column(0), 0);
    const key = Layout.bankKey(pan, 3);
    T.down(ui, s, ui, mid(key), center(key), 1);
    T.move(ui, s, mid(key) - 60, center(key));
    T.up(ui, s, ui, mid(key), center(key));
    try equal(pan_row, st.row);
    tap(t, key, 1);
    try equal(0, st.row);
    // Until the next frame, the user still sees the pan control.
    try equal(1, st.target(mid(pan), center(pan)).adjust.index);
    _ = show(t, 640, 400);
    try equal(Strip.sendIndex(12), st.target(mid(Layout.half(pan, false)), center(pan)).adjust.index);
    tap(t, l.arrow(3), 1);
    _ = show(t, 640, 400);
    try equal(Strip.sendIndex(15), st.target(mid(Layout.half(pan, true)), center(pan)).adjust.index);
}
