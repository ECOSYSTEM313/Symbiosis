//! Symbiosis on a tablet or a phone: a whole rack with its song, one surface to play it,
//! and the same surface for the songs of other computers. The bar on top chooses whose
//! song the fingers are on. Everything plays on meanwhile. The platform shells
//! bring touches, a picture and a thread for the sound.
const std = @import("std");
const control = @import("control");
const Session = @import("../app/session.zig");
const Greeting = @import("../app/greeting.zig");
const Audio = @import("../app/audio.zig");
const sig = @import("../rack/signal.zig");
const Live = @import("../performance/live.zig");
const Panel = @import("../performance/panel.zig");
const Control = @import("../performance/control.zig");
const Remote = @import("../performance/remote.zig");
const Station = control.Station;
const font = @import("../app/font.zig");
const Box = Panel.Box;
const Tablet = @This();
pub const Phase = Panel.Phase;

/// Whose song: the one on this tablet, or that of a computer.
pub const Where = union(enum) {
    here,
    there: u8,
    fn is(a: Where, b: Where) bool {
        return std.meta.eql(a, b);
    }
    fn keyboard(a: Where) usize {
        return switch (a) {
            .here => 0,
            .there => |i| 1 + @as(usize, i),
        };
    }
};
const Finger = struct {
    /// What the system calls it, or 0 for none.
    id: usize = 0,
    /// Where it was put down. If somebody turns to another song meanwhile, it stays there.
    where: Where = .here,
    link: u32 = 0,
    on: union(enum) { nothing, panel: Panel, key: u7 } = .nothing,
};
const most_fingers = 10;

alloc: std.mem.Allocator,
session: *Session,
live: Live,
station: ?Station,
panel: Panel = .{},
queue: Control.Queue = .{},
fingers: [most_fingers]Finger = @splat(.{}),
where: Where = .here,
/// The large keyboard lies over the panel.
keys: bool = false,
/// The keyboard plays this tablet, whatever is shown.
keys_here: bool = true,
octave: u4 = 3,
/// One reference count per note per destination. Two computers can play
/// the same pitch at once, even if a finger holds it across a tab change.
held: [1 + Station.most][128]u8 = @splat(@splat(0)),
/// Which connection a place in the list stands for. It counts up with every new one.
seen: [Station.most]u32 = @splat(0),
connections: u32 = 0,
w: u32 = 0,
h: u32 = 0,
dirty: bool = true,
last: Control.View = .{},
last_bar: u64 = 0,
sides: sig.Sides = .{},
scratch: [sig.Sides.room]sig.Pair = undefined,

pub fn create(alloc: std.mem.Allocator, rate: f64, how: ?Station.Options) !*Tablet {
    const t = try alloc.create(Tablet);
    errdefer alloc.destroy(t);
    const s = try Greeting.demo(alloc, rate);
    errdefer s.destroy();
    s.arm();
    // Without a network it is still an instrument.
    t.* = .{ .alloc = alloc, .session = s, .live = .{ .session = s }, .station = if (how) |x| Station.open(x) catch null else null };
    return t;
}
/// After the last call of `render`.
pub fn destroy(t: *Tablet) void {
    if (t.station) |*s| s.close();
    t.session.destroy();
    t.alloc.destroy(t);
}

/// The thread of the sound: stereo, `now` in nanoseconds, and how many frames later
/// that is heard.
pub fn render(t: *Tablet, out: []f32, now: u64, late: u32) void {
    const e = &t.session.engine;
    const ns = 1e9 / t.session.engine.rate;
    var done: usize = 0;
    const frames = out.len / 2;
    while (done < frames) {
        const part = t.scratch[0..@min(t.scratch.len, frames - done)];
        e.time = .{ .now = now, .heard = now +| @as(u64, @intFromFloat(@as(f64, @floatFromInt(done + late)) * ns)), .frame = ns };
        e.render(part);
        _ = Audio.spread(&t.sides, part, 0, 2, out[2 * done ..][0 .. 2 * part.len]);
        done += part.len;
    }
    for (out) |*x| x.* = if (std.math.isFinite(x.*)) std.math.clamp(x.*, -1, 1) else 0;
}

// ---- Computers.

pub fn device(t: *Tablet, i: usize) ?*control.Device {
    if (i >= Station.most) return null;
    return if (t.station) |*s| s.device(i) else null;
}
pub fn title(t: *Tablet, i: usize) []const u8 {
    const d = t.device(i) orelse return "";
    return if (d.host.len > 0) d.host.text() else "Computer";
}
pub fn view(t: *Tablet, where: Where) Control.View {
    switch (where) {
        .here => {},
        .there => |i| if (t.device(i)) |d| return Remote.view(d),
    }
    var v = t.live.view();
    const peak: f32 = @bitCast(t.session.out.level.load(.monotonic));
    if (peak > 0) v.peak = @intFromFloat(@round(@min(peak, 1) * 100));
    return v;
}
/// Once for every picture. True if there is something new to see.
pub fn tick(t: *Tablet, now: u64) bool {
    if (t.station) |*s| {
        s.poll(now);
        for (&t.seen, 0..) |*x, i| {
            if (s.device(i) == null) {
                if (x.* != 0) t.held[1 + i] = @splat(0);
                x.* = 0;
                if (t.where == .there and t.where.there == i) t.show(.here);
            } else if (x.* == 0) {
                t.connections += 1;
                x.* = t.connections;
            }
        }
    }
    t.live.dispatch(now);
    const v = t.view(t.where);
    var bar = std.hash.Wyhash.init(0);
    for (0..Station.most) |i| {
        bar.update(t.title(i));
        bar.update("/");
    }
    const sum = bar.final();
    if (!std.meta.eql(v, t.last) or sum != t.last_bar) t.dirty = true;
    t.last = v;
    t.last_bar = sum;
    return t.dirty;
}
pub fn show(t: *Tablet, where: Where) void {
    if (where == .there and t.device(where.there) == null) return;
    t.where = where;
    t.dirty = true;
}
/// Where the large keyboard plays.
fn sounds(t: *const Tablet) Where {
    return if (t.keys_here) .here else t.where;
}

// ---- Fingers.

/// Native coordinates in pixels relative to the painted surface. A press
/// outside the surface must never trigger a button along its edge. Captured
/// faders can still reach their limits, and release needs no valid position.
pub fn pointer(t: *Tablet, id: usize, x: f64, y: f64, phase: Phase, now: u64) void {
    if (phase == .up or phase == .cancel) return t.touch(id, 0, 0, phase, now);
    if (t.w == 0 or t.h == 0 or !std.math.isFinite(x) or !std.math.isFinite(y)) return;
    const width: f64 = @floatFromInt(t.w);
    const height: f64 = @floatFromInt(t.h);
    if (phase == .down and (x < 0 or x >= width or y < 0 or y >= height)) return;
    t.touch(id, @intFromFloat(std.math.clamp(x, 0, width - 1)), @intFromFloat(std.math.clamp(y, 0, height - 1)), phase, now);
}

/// `id` is anything but 0 and stays the same while a finger is down.
pub fn touch(t: *Tablet, id: usize, x: u32, y: u32, phase: Phase, now: u64) void {
    if (id == 0 or (t.w == 0 and (phase == .down or phase == .move))) return;
    t.dirty = true;
    var f = for (&t.fingers) |*f| {
        if (f.id == id) break f;
    } else null;
    if (phase == .down) {
        if (f) |old| t.lift(old, now);
        f = for (&t.fingers) |*free| {
            if (free.id == 0) break free;
        } else return;
        f.?.* = .{ .id = id };
        t.press(f.?, x, y, now);
    } else if (f) |g| {
        if (phase == .move) t.slide(g, x, y, now) else t.lift(g, now);
    }
    if (t.station) |*s| s.flush();
}
/// The system has taken all fingers away, or the app goes to sleep.
pub fn release(t: *Tablet, now: u64) void {
    for (&t.fingers) |*f| if (f.id != 0) {
        t.lift(f, now);
        t.dirty = true;
    };
    if (t.station) |*s| s.flush();
}
fn press(t: *Tablet, f: *Finger, x: u32, y: u32, now: u64) void {
    const l = Bar.init(t.w, t.h);
    if (y < l.height) return t.choose(l, x, y);
    if (t.keys) {
        const k = Keyboard.init(t.w, t.h, l.height);
        for (std.enums.values(Head)) |what| if (k.button(what).has(x, y)) return t.turn(what, now);
        t.aim(f, t.sounds());
        if (k.at(t.octave, x, y)) |key| t.play(f, key, k.force(x, y), now);
        return;
    }
    t.aim(f, t.where);
    f.on = .{ .panel = .{ .page = t.panel.page } };
    f.on.panel.touch(&t.queue, &t.view(f.where), now, t.w, t.h - l.height, x, y - l.height, .down);
    t.panel.page = f.on.panel.page;
    t.drain(f, now);
}
fn slide(t: *Tablet, f: *Finger, x: u32, y: u32, now: u64) void {
    const l = Bar.init(t.w, t.h);
    switch (f.on) {
        .nothing => {},
        .panel => |*p| {
            p.touch(&t.queue, &t.view(f.where), now, t.w, t.h - l.height, x, y -| l.height, .move);
            t.drain(f, now);
        },
        // From key to key, as on glass.
        .key => |was| {
            const k = Keyboard.init(t.w, t.h, l.height);
            const key = k.at(t.octave, x, y) orelse return;
            if (key == was) return;
            t.stop(f, now);
            t.play(f, key, k.force(x, y), now);
        },
    }
}
fn lift(t: *Tablet, f: *Finger, now: u64) void {
    switch (f.on) {
        .nothing => {},
        .panel => |*p| {
            p.touch(&t.queue, &t.view(f.where), now, t.w, t.h, 0, 0, .up);
            t.drain(f, now);
        },
        .key => t.stop(f, now),
    }
    f.* = .{};
}
fn aim(t: *const Tablet, f: *Finger, where: Where) void {
    f.where = where;
    f.link = if (where == .there) t.seen[where.there] else 0;
}
/// The computer that the finger plays, unless it has gone or another one has come.
fn target(t: *Tablet, f: *const Finger) ?*control.Device {
    if (t.seen[f.where.there] != f.link) return null;
    return t.device(f.where.there);
}
/// What the panel has asked for goes to the song that its finger is on.
fn drain(t: *Tablet, f: *Finger, now: u64) void {
    while (t.queue.pop()) |e| switch (e.action) {
        .key => |k| t.sound(f, k.pitch, k.velocity, now),
        else => |a| if (f.where == .here) {
            t.live.queue.push(t.live.queue.link(.touch), now, a);
            t.live.dispatch(now);
        } else if (t.target(f)) |d| {
            _ = Remote.send(d, a);
        },
    };
}
fn play(t: *Tablet, f: *Finger, key: u7, force: u7, now: u64) void {
    f.on = .{ .key = key };
    t.sound(f, key, force, now);
}
fn stop(t: *Tablet, f: *Finger, now: u64) void {
    t.sound(f, f.on.key, 0, now);
    f.on = .nothing;
}
/// Two fingers on one key are one note, and it ends with the second of them.
fn sound(t: *Tablet, f: *const Finger, key: u7, force: u7, now: u64) void {
    const there = f.where == .there;
    const d = if (there) t.target(f) orelse return else null;
    const n = &t.held[f.where.keyboard()][key];
    if (force > 0) {
        n.* += 1;
        if (n.* > 1) return;
    } else {
        if (n.* == 0) return;
        n.* -= 1;
        if (n.* > 0) return;
    }
    if (d) |x| {
        _ = Remote.note(x, key, force);
    } else t.live.receive(now, &.{ if (force > 0) 0x90 else 0x80, key, force });
}

// ---- The bar on top.

const Bar = struct {
    all: Box,
    height: u32,
    fn init(w: u32, h: u32) Bar {
        const height = std.math.clamp(@min(w, h) / 13, 24, 120);
        return .{ .height = height, .all = .{ .x = 0, .y = 0, .w = w, .h = height } };
    }
    fn keys(b: Bar) Box {
        const w = @min(b.all.w / 5, 4 * b.height);
        return b.all.across(b.all.w - w, b.all.w);
    }
    /// This tablet first, then up to four computers.
    fn tab(b: Bar, i: usize, count: usize) Box {
        const rest = b.all.across(0, b.all.w - b.keys().w);
        // With no host, reserve half the space for the pairing code.
        const w = @min(rest.w / @as(u32, @intCast(@max(2, count))), 7 * b.height);
        return rest.across(@as(u32, @intCast(i)) * w, @as(u32, @intCast(i + 1)) * w);
    }
};
fn tabs(t: *Tablet, to: *[1 + Station.most]Where) []const Where {
    to[0] = .here;
    var n: usize = 1;
    for (0..Station.most) |i| if (t.device(i) != null) {
        to[n] = .{ .there = @intCast(i) };
        n += 1;
    };
    return to[0..n];
}
fn choose(t: *Tablet, b: Bar, x: u32, y: u32) void {
    if (b.keys().has(x, y)) {
        t.keys = !t.keys;
        return;
    }
    var room: [1 + Station.most]Where = undefined;
    const all = t.tabs(&room);
    for (all, 0..) |where, i| if (b.tab(i, all.len).has(x, y)) return t.show(where);
}

// ---- The large keyboard.

const Head = enum { down, up, previous, next, target };
const Keyboard = struct {
    head: Box,
    keys: Box,
    whites: u32,
    fn init(w: u32, h: u32, top: u32) Keyboard {
        const all = Box{ .x = 0, .y = top, .w = w, .h = h - top };
        const keys = all.span(14, 100).inset(all.w / 100, all.h / 100);
        // About as wide as a finger, and always whole octaves.
        const octaves = std.math.clamp(all.w * 3 / (all.h * 2), 1, 3);
        return .{ .head = all.span(0, 14), .keys = keys, .whites = 7 * octaves };
    }
    fn button(k: Keyboard, what: Head) Box {
        const part: [2]u32 = switch (what) {
            .down => .{ 0, 9 },
            .up => .{ 9, 18 },
            .previous => .{ 24, 33 },
            .next => .{ 65, 74 },
            .target => .{ 76, 100 },
        };
        return k.head.across(k.head.w * part[0] / 100, k.head.w * part[1] / 100);
    }
    fn name(k: Keyboard) Box {
        return k.head.across(k.head.w * 33 / 100, k.head.w * 65 / 100);
    }
    fn white(k: Keyboard, i: u32) Box {
        return k.keys.column(i, k.whites);
    }
    /// The black key to the left of a white one, if there is one.
    fn black(k: Keyboard, i: u32) ?Box {
        if (i % 7 == 0 or i % 7 == 3) return null;
        const middle = k.white(i).x - k.keys.x;
        const half = k.keys.w / k.whites * 3 / 10;
        return k.keys.across(middle - half, middle + half).span(0, 58);
    }
    fn pitch(octave: u4, i: u32) u7 {
        const steps = [_]u32{ 0, 2, 4, 5, 7, 9, 11 };
        return @intCast(@min(127, 12 * (@as(u32, octave) + 1 + i / 7) + steps[i % 7]));
    }
    fn at(k: Keyboard, octave: u4, x: u32, y: u32) ?u7 {
        if (!k.keys.has(x, y)) return null;
        for (0..k.whites) |i| if (k.black(@intCast(i))) |b| if (b.has(x, y)) return pitch(octave, @intCast(i)) - 1;
        for (0..k.whites) |i| if (k.white(@intCast(i)).has(x, y)) return pitch(octave, @intCast(i));
        return null;
    }
    /// Further down a key is louder, as on most glass keyboards.
    fn force(k: Keyboard, x: u32, y: u32) u7 {
        const long = for (0..k.whites) |i| {
            if (k.black(@intCast(i))) |b| if (b.has(x, y)) break b.h;
        } else k.keys.h;
        return @intCast(@min(127, 45 + (y -| k.keys.y) * 82 / @max(1, long)));
    }
};
const highest = 6;
fn turn(t: *Tablet, what: Head, now: u64) void {
    switch (what) {
        .down => t.octave = @max(1, t.octave - 1),
        .up => t.octave = @min(highest, t.octave + 1),
        // The track is chosen where the keyboard sounds.
        .previous, .next => {
            var f = Finger{};
            t.aim(&f, t.sounds());
            t.queue.push(t.queue.link(.touch), now, if (what == .next) .next else .previous);
            t.drain(&f, now);
        },
        .target => if (t.where != .here) {
            t.keys_here = !t.keys_here;
        },
    }
}

// ---- The picture.

/// `pixels` are 0xRRGGBB. It has to be called once before touches mean anything.
pub fn paint(t: *Tablet, w: u32, h: u32, pixels: []u32) void {
    t.w = 0;
    if (w < 240 or h < 280 or pixels.len != @as(u64, w) * h) return;
    t.w = w;
    t.h = h;
    t.dirty = false;
    const b = Bar.init(w, h);
    const below = pixels[@as(usize, b.height) * w ..];
    const layout = Panel.Layout.init(w, h - b.height) orelse return;
    const c = Panel.Canvas{ .pixels = pixels, .stride = w, .layout = layout };
    if (t.keys) {
        @memset(below, Panel.back);
        t.drawKeys(c, .init(w, h, b.height));
    } else {
        var p = t.panel;
        for (&t.fingers) |*f| if (f.on == .panel and f.on.panel.drag != .none and f.where.is(t.where)) {
            p.drag = f.on.panel.drag;
        };
        p.paint(w, h - b.height, below, &t.view(t.where));
    }
    c.fill(b.all, Panel.dark);
    var room: [1 + Station.most]Where = undefined;
    const all = t.tabs(&room);
    for (all, 0..) |where, i| {
        const box = b.tab(i, all.len);
        const active = where.is(t.where);
        const color: u32 = if (where == .here) Panel.teal else Panel.gold;
        button(c, box, if (where == .here) "THIS TABLET" else t.title(where.there), color, active);
    }
    if (all.len == 1) {
        const rest = b.all.across(b.tab(0, 1).w, b.all.w - b.keys().w).inset(layout.gap * 2, 0);
        if (t.station) |*s| {
            const code = control.Seal.show(s.how.code);
            var says: [96]u8 = undefined;
            const hint = std.fmt.bufPrint(&says, "On a computer, open MIDI > NEARBY > CONNECT. Code {s}", .{code}) catch unreachable;
            const text = if (rest.w >= 6 * hint.len) hint else &code;
            c.text(rest, @max(6, fits(rest, text, layout.unit)), Panel.dim, text);
        } else {
            const text = "Local only";
            c.text(rest, @max(6, fits(rest, text, layout.unit)), Panel.dim, text);
        }
    }
    button(c, b.keys(), "KEYS", Panel.violet, t.keys);
}
/// How wide a letter may be, so that all of them have room and some air around them.
fn fits(b: Box, text: []const u8, most: u32) u32 {
    return @min(most, b.w / @as(u32, @intCast(1 + font.length(text))));
}
/// As the buttons of the panel, but long words get smaller letters.
fn button(c: Panel.Canvas, b: Box, text: []const u8, accent: u32, active: bool) void {
    const l = c.layout;
    const face = b.inset(l.gap, l.gap);
    c.border(face, accent, if (active) accent else Panel.raised);
    const inside = face.inset(l.gap, 0);
    c.text(inside, @max(6, fits(inside, text, l.unit + l.unit / 4)), if (active) Panel.back else accent, text);
}
fn drawKeys(t: *Tablet, c: Panel.Canvas, k: Keyboard) void {
    const u = c.layout.unit;
    var buf: [80]u8 = undefined;
    const v = t.view(t.sounds());
    button(c, k.button(.down), "OCT -", Panel.bright, false);
    button(c, k.button(.up), "OCT +", Panel.bright, false);
    button(c, k.button(.previous), "←", Panel.bright, false);
    button(c, k.button(.next), "→", Panel.bright, false);
    c.text(k.name().inset(u, 0), u + u / 4, Panel.bright, v.name[0..@min(v.len, v.name.len)]);
    const there = t.where == .there;
    const label = if (there and !t.keys_here) std.fmt.bufPrint(&buf, "PLAYS {s}", .{t.title(t.where.there)}) catch "PLAYS THERE" else "PLAYS TABLET";
    button(c, k.button(.target), label, if (there and !t.keys_here) Panel.gold else Panel.teal, there);
    const held = &t.held[t.sounds().keyboard()];
    for (0..k.whites) |i| {
        const n: u32 = @intCast(i);
        const b = k.white(n).inset(@max(1, c.layout.gap / 3), 0);
        const pitch = Keyboard.pitch(t.octave, n);
        const down = held[pitch] > 0;
        c.fill(b, if (down) Panel.teal else 0xd4dae6);
        c.fill(b.span(0, 97), if (down) Panel.teal else Panel.bright);
        if (n % 7 == 0) c.text(b.span(84, 96), u, Panel.back, std.fmt.bufPrint(&buf, "C{d}", .{@as(u32, t.octave) + n / 7}) catch "");
    }
    for (0..k.whites) |i| if (k.black(@intCast(i))) |b| {
        const down = held[Keyboard.pitch(t.octave, @intCast(i)) - 1] > 0;
        c.fill(b, Panel.back);
        c.fill(b.inset(@max(1, c.layout.gap / 2), 0).span(0, 97), if (down) Panel.teal else Panel.raised);
    };
}
