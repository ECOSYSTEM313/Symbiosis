//! The automation view: what moves with the open clip, one lane at a time and as
//! tall as there is room. The list at the left has the lanes of the clip and
//! everything that could have one, by track and device.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const Drum = @import("../../rack/drum.zig");
const Label = @import("../../rack/label.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const clip = @import("clip.zig");
const Tools = @import("tools.zig");
const grid = @import("grid.zig");
const notes = @import("notes.zig");
const wheels = @import("wheels.zig");
const editor = @import("curve.zig");
const Map = @import("map.zig");
const Area = style.Area;
const Curves = Track.Curves;
const Knob = Curves.Knob;
const Which = editor.Which;
const Mode = Session.Hands.Mode;
const full = Curves.full;
const Automation = @This();

/// One device of the list, or the wheels of a MIDI clip. One at a time is open.
pub const Fold = union(enum) { none, midi, module: u32, pad: Ui.Setting };
const Row = union(enum) {
    title: []const u8,
    /// A lane that the clip has.
    lane: Which,
    /// Whose knobs come next, with the way to the others.
    track,
    fold: Fold,
    /// Something that could have a lane.
    knob: Which,
};
const row = 17;
const title_h = 17;
const most_rows = 600;
const most_folds = 256;
const most_knobs = @max(Module.Cl1Morph.params.len, Module.Parsec.P.count);

preview: ?Preview = null,
explicit_clip: ?u32 = null,
on: bool = false,
tool: editor.Tool = .step,
/// What is in sight, as long as it is there, and whether somebody wanted that.
chosen: ?Which = null,
meant: bool = false,
/// Whose knobs are listed, by the number of its module, or zero for the master.
/// Without one it is the track of the clip.
of: ?u32 = null,
open: Fold = .none,
/// The clip that was in sight before, and its track.
entry: u32 = 0,
home: u32 = 0,
/// Where the keys are, in ticks.
at: u32 = 0,
/// How far the list is scrolled, how long it is, and whether it should go to
/// what is chosen: to its knob, or first to its lane if there is one.
under: i32 = 0,
tall: i32 = 0,
seek: enum { no, knob, lane } = .no,
/// A copied lane.
shelf: [Curves.most]Curves.Point = undefined,
shelf_count: usize = 0,
partial: bool = false,
/// The highlighted half-open song interval.
span: ?[2]u32 = null,

/// Another project is open. The tool and the view stay.
pub fn forget(x: *Automation, s: *const Session) void {
    x.stopAudition(s);
    x.explicit_clip = null;
    x.preview = null;
    x.chosen = null;
    x.meant = false;
    x.of = null;
    x.open = .none;
    x.entry = 0;
    x.home = 0;
    x.at = 0;
    x.span = null;
}
const clipOf = editor.clipOf;
/// Whether the open clip is shown like this.
pub fn shows(ui: *const Ui, s: *const Session) bool {
    return ui.auto.on and clipOf(s) != null;
}
/// Whether that can be seen, too.
pub fn inSight(ui: *const Ui, s: *const Session) bool {
    return ui.low and ui.tab == .clip and shows(ui, s);
}
/// What the editor shows. Without anything else it is the first lane of the clip,
/// or the level of the track.
pub fn seen(ui: *const Ui, s: *const Session) Which {
    if (ui.auto.chosen) |x| switch (x) {
        // It is about the lane of the keys, as in the piano roll.
        .wheel => |w| if (!s.time.write_song and s.slot() != null) return .{ .wheel = .{ .code = w.code, .lane = @intCast(s.lane()) } },
        .knob => |k| if (s.patch.find(k.id)) |m| if (m.moves(k.index)) return x,
    };
    if (clipOf(s)) |y| {
        const c = y.curves();
        var i: usize = 0;
        while (c.from(i)) |curve| : (i += curve.len) switch (laneOf(c, curve[0].wheel)) {
            .wheel => |w| if (w.lane == s.lane()) return .{ .wheel = w },
            .knob => |k| if (s.patch.find(k.id)) |m| if (m.moves(k.index)) return .{ .knob = k },
        };
    }
    return .{ .knob = .{ .id = s.strip().channel.id } };
}
/// None without an open clip.
pub fn sheet(ui: *const Ui, s: *const Session) ?editor.Sheet {
    if (clipOf(s) == null) return null;
    return .of(s, seen(ui, s), clip.roll(ui, s));
}

/// Whether it makes sense to move a setting. Nobody hears a send without a
/// return, or the knob of a plug-in that turns nothing.
fn offers(s: *const Session, m: *const Module, i: usize) bool {
    if (!m.moves(i)) return false;
    if (m.kind == .channel) {
        const slot = Module.Strip.sendSlot(i) orelse Module.Strip.tapSlot(i) orelse return true;
        const home = s.homeOf(m) orelse return false;
        if (s.strips.items[home].sort() == .back) return false;
        return for (s.strips.items) |*x| {
            if (x.sort() == .back and x.send == slot) break true;
        } else false;
    }
    if (m.kind == .plugin) if (Module.Plugin.knobAt(i)) |k| return m.state.plugin.knobName(k) != null;
    if (m.state == .protein) return m.state.protein.knobName(i) != null;
    return true;
}
/// The track whose knobs are listed, or the number after the last one.
fn trackOf(ui: *const Ui, s: *const Session) usize {
    const id = ui.auto.of orelse return s.open.strip;
    if (id == 0) return s.strips.items.len;
    for (s.strips.items, 0..) |*x, i| if (x.module.id == id) return i;
    return s.open.strip;
}
fn turnTo(ui: *Ui, s: *const Session, i: usize) void {
    ui.auto.of = if (i == s.open.strip) null else if (i == s.strips.items.len) 0 else s.strips.items[i].module.id;
}
fn mixerOf(s: *const Session, i: usize) *Module {
    return if (i == s.strips.items.len) s.out else s.strips.items[i].channel;
}
/// What a track has to offer: its mixer, and its devices in the order of the
/// sound. Every pad of a drum rack counts as one.
fn folds(s: *const Session, i: usize, out: *[most_folds]Fold) []const Fold {
    var n: usize = 0;
    if (!s.time.write_song and i == s.open.strip and s.slot() != null) add(.midi, out, &n);
    addModule(s, mixerOf(s, i).id, out, &n);
    var room: [Session.longest]u32 = undefined;
    for (s.devices(i, &room)) |id| addModule(s, id, out, &n);
    for (s.instrument(i, &room)) |id| addModule(s, id, out, &n);
    for (s.chain(i, &room)) |id| addModule(s, id, out, &n);
    // And whatever else stands in its rack.
    const owner = if (i == s.strips.items.len) 0 else s.strips.items[i].module.id;
    for (s.places.items) |p| if (p.owner == owner) addModule(s, p.id, out, &n);
    return out[0..n];
}
fn addModule(s: *const Session, id: u32, out: *[most_folds]Fold, n: *usize) void {
    const m = s.patch.find(id) orelse return;
    if (m.kind == .drums) {
        for (0..Drum.pads) |i| if (s.patch.onPad(id, @intCast(i)) != null) add(.{ .pad = .{ .id = id, .index = i } }, out, n);
        return;
    }
    for (0..m.params.len) |i| if (offers(s, m, i)) return add(.{ .module = id }, out, n);
}
fn add(x: Fold, out: *[most_folds]Fold, n: *usize) void {
    for (out[0..n.*]) |y| if (std.meta.eql(x, y)) return;
    if (n.* == out.len) return;
    out[n.*] = x;
    n.* += 1;
}
/// Everything in a fold that can move.
fn inside(s: *const Session, x: Fold, out: *[most_knobs]Which) []const Which {
    var n: usize = 0;
    switch (x) {
        .none => {},
        .midi => if (s.slot()) |c| {
            var room: [wheels.most]u9 = undefined;
            const lane: u2 = @intCast(s.lane());
            for (wheels.choices(&c.clip, lane, notes.keyOf(s), &room)) |code| if (n < out.len) {
                out[n] = .{ .wheel = .{ .code = code, .lane = lane } };
                n += 1;
            };
        },
        .module => |id| if (s.patch.find(id)) |m| addKnobs(s, m, m.params.len, out, &n),
        .pad => |p| if (s.patch.find(p.id)) |m| {
            for (Drum.controls) |first| if (m.kind == .drums) {
                out[n] = .{ .knob = .{ .id = p.id, .index = @intCast(Drum.control(first, p.index)) } };
                n += 1;
            };
            if (s.patch.onPad(p.id, @intCast(p.index))) |synth| addKnobs(s, synth, Drum.onPad(Module.synthOf(synth.kind).?, synth.params.len), out, &n);
            if (m.kind == .drums) for (0..Drum.slots * 2) |j| {
                out[n] = .{ .knob = .{ .id = p.id, .index = @intCast(Drum.insert(p.index, 0) + j) } };
                n += 1;
            };
            if (m.kind == .drums) {
                out[n] = .{ .knob = .{ .id = p.id, .index = @intCast(Drum.bus(p.index)) } };
                n += 1;
            }
        },
    }
    return out[0..n];
}
fn addKnobs(s: *const Session, m: *const Module, count: usize, out: *[most_knobs]Which, n: *usize) void {
    for (0..count) |i| if (n.* < out.len and offers(s, m, i)) {
        out[n.*] = .{ .knob = .{ .id = m.id, .index = @intCast(i) } };
        n.* += 1;
    };
}
fn foldOf(s: *const Session, x: Which) Fold {
    const k = switch (x) {
        .wheel => return .midi,
        .knob => |k| k,
    };
    const m = s.patch.find(k.id) orelse return .none;
    if (m.parent != 0) return .{ .pad = .{ .id = m.parent, .index = m.pad } };
    if (m.kind == .drums) return .{ .pad = .{ .id = m.id, .index = Drum.padAt(k.index) } };
    return .{ .module = m.id };
}
fn rows(ui: *const Ui, s: *const Session, out: *[most_rows]Row) []const Row {
    var n: usize = 0;
    const put = struct {
        fn f(to: *[most_rows]Row, count: *usize, x: Row) void {
            if (count.* == to.len) return;
            to[count.*] = x;
            count.* += 1;
        }
    }.f;
    const c = clipOf(s).?.curves();
    if (c.count > 0) put(out, &n, .{ .title = if (s.time.write_song) "IN THIS SONG" else "IN THIS CLIP" });
    var i: usize = 0;
    while (c.from(i)) |curve| : (i += curve.len) if (n < most_rows / 3) put(out, &n, .{ .lane = laneOf(c, curve[0].wheel) });
    put(out, &n, .track);
    var room: [most_folds]Fold = undefined;
    for (folds(s, trackOf(ui, s), &room)) |x| {
        put(out, &n, .{ .fold = x });
        if (!std.meta.eql(x, ui.auto.open)) continue;
        var some: [most_knobs]Which = undefined;
        for (inside(s, x, &some)) |k| put(out, &n, .{ .knob = k });
    }
    return out[0..n];
}
fn laneOf(c: *const Curves, w: Curves.Wheel) Which {
    return if (w.knob) .{ .knob = c.knobOf(w) } else .{ .wheel = w };
}
fn has(c: *const Curves, x: Which) bool {
    return switch (x) {
        .wheel => |w| c.of(w).len > 0,
        .knob => |k| c.lookup(k) != null,
    };
}

/// Somebody wants to see the lane of something.
pub fn choose(ui: *Ui, s: *const Session, x: Which) void {
    show(ui, s, x);
    ui.auto.meant = true;
    if (clipOf(s)) |doc| ui.auto.explicit_clip = doc.number;
}
/// Shows it, and where it is in the list.
fn show(ui: *Ui, s: *const Session, x: Which) void {
    ui.auto.stopAudition(s);
    ui.auto.explicit_clip = null;
    ui.auto.preview = null;
    ui.auto.chosen = x;
    ui.auto.open = foldOf(s, x);
    turnTo(ui, s, switch (x) {
        .wheel => s.open.strip,
        .knob => |k| s.homeOf(s.patch.find(k.id) orelse return) orelse s.strips.items.len,
    });
}
/// Somebody has turned a knob, so the view is about that one.
pub fn touch(ui: *Ui, s: *const Session, k: Knob) void {
    const m = s.patch.find(k.id) orelse return;
    if (!m.moves(k.index) or std.meta.eql(ui.auto.chosen, @as(?Which, .{ .knob = k }))) return;
    choose(ui, s, .{ .knob = k });
    ui.auto.seek = .knob;
}
/// The next one or the one before, through all the devices of the track.
pub fn next(ui: *Ui, s: *const Session, by: i32) void {
    const now = seen(ui, s);
    const here = foldOf(s, now);
    var all: [most_folds]Fold = undefined;
    var room: [most_knobs]Which = undefined;
    // The list may be about another track by now.
    for (folds(s, trackOf(ui, s), &all)) |x| if (std.meta.eql(x, here)) {
        const near = inside(s, x, &room);
        for (near, 0..) |y, i| if (std.meta.eql(y, now)) {
            const k = @as(i32, @intCast(i)) + by;
            if (k < 0 or k >= near.len) break;
            ui.auto.seek = .knob;
            return choose(ui, s, near[@intCast(k)]);
        };
    };
    beyond(ui, s, by, by < 0);
}
/// The first knob of the next device, or of the one before.
pub fn leap(ui: *Ui, s: *const Session, by: i32) void {
    beyond(ui, s, by, false);
}
fn beyond(ui: *Ui, s: *const Session, by: i32, last: bool) void {
    var all: [most_folds]Fold = undefined;
    const list = folds(s, trackOf(ui, s), &all);
    const here = foldOf(s, seen(ui, s));
    const at: i32 = for (list, 0..) |x, i| {
        if (std.meta.eql(x, here)) break @intCast(i);
    } else if (by > 0) -1 else 0;
    var room: [most_knobs]Which = undefined;
    const some = inside(s, list[@intCast(@mod(at + by, @as(i32, @intCast(list.len))))], &room);
    ui.auto.seek = .knob;
    choose(ui, s, some[if (last) some.len - 1 else 0]);
}
/// Lists the knobs of the next track, of a return or of the master.
pub fn nextTrack(ui: *Ui, s: *const Session, by: i32) void {
    const i: usize = @intCast(@mod(@as(i32, @intCast(trackOf(ui, s))) + by, @as(i32, @intCast(s.strips.items.len + 1))));
    turnTo(ui, s, i);
    ui.auto.open = .{ .module = mixerOf(s, i).id };
}
pub fn unfold(ui: *Ui, x: Fold) void {
    ui.auto.open = if (std.meta.eql(x, ui.auto.open)) .none else x;
}
/// When a clip of another track opens, the same knob of that track is meant. As
/// long as nobody has chosen any, it is the first one that moves with the clip.
pub fn follow(ui: *Ui, s: *const Session) void {
    const x = &ui.auto;
    const id = s.strip().module.id;
    const c = if (clipOf(s)) |y| y.id() else 0;
    if (x.preview) |draft| if (draft.target.clip_id != c) {
        x.stopAudition(s);
        x.preview = null;
    };
    if (x.home == id and (x.meant or x.entry == c)) return;
    const before = x.home;
    x.home = id;
    x.entry = c;
    if (!x.meant) x.chosen = null;
    if (x.chosen) |now| if (now == .knob) for (s.strips.items, 0..) |*old, i| if (old.module.id == before) {
        const m = s.patch.find(now.knob.id) orelse break;
        if (s.homeOf(m) != i) continue;
        const other = s.counterpart(m.id, i, s.open.strip);
        x.chosen = if (other) |k| .{ .knob = .{ .id = k, .index = now.knob.index } } else null;
        x.meant = other != null;
    };
    show(ui, s, seen(ui, s));
    x.seek = .lane;
}
/// The view opens.
pub fn enter(ui: *Ui, s: *const Session) void {
    follow(ui, s);
    show(ui, s, seen(ui, s));
    ui.auto.seek = .lane;
}
pub fn setMode(ui: *Ui, s: *Session, i: usize, mode: Mode) void {
    s.setMode(i, mode);
    if (s.time.write_song and mode.writes()) {
        ui.status = "Song automation writes to the timeline while playing. Shift+A exits song automation.";
        return;
    }
    ui.status = switch (mode) {
        .read => "READ: the knobs follow the lanes of the clips. What you turn yourself is yours until RESUME.",
        .touch => "TOUCH: while the song plays, what you turn goes into the clip, as long as you hold it.",
        .latch => "LATCH: what you turn goes into the clip, and on from there until the clip or the song ends.",
        .touch_latch => "T/L touches level faders and latches other controls until the clip or song ends.",
        .off => "OFF: the knobs stay where you put them, and the lanes of this track wait.",
    };
}

/// The first value of the lane, or of the knob as long as it has none, as a
/// share of the way.
pub fn start(ui: *const Ui, s: *const Session) f32 {
    const x = sheet(ui, s) orelse return 0;
    const curve = x.curve(clipOf(s).?.curves());
    return x.share(if (curve.len > 0) Curves.at(curve, 0) else @floatFromInt(x.rest orelse 0));
}
pub fn setStart(ui: *Ui, s: *Session, share: f32) void {
    const x = sheet(ui, s) orelse return;
    if (editor.set(s, &x, 0, x.tidy(ui.fine, x.at(share))) == null) ui.status = editor.taken;
}
/// Begins with what the knob itself says.
pub fn resetStart(ui: *Ui, s: *Session) void {
    const x = sheet(ui, s) orelse return;
    if (editor.set(s, &x, 0, x.rest orelse 0) == null) ui.status = editor.taken;
}

/// The arrows go along the lane by steps of the grid, with Shift by bars. Up and
/// down they set a corner there, or another value for it.
pub fn nudge(ui: *Ui, s: *Session, right: i32, up: i32, far: bool) void {
    const x = sheet(ui, s) orelse return;
    const c = clipOf(s).?;
    const last = c.length() - 1;
    const by: i64 = if (far) Track.bar else notes.stepOf(ui);
    var to: i64 = @min(ui.auto.at, last);
    if (s.time.write_song and right != 0) {
        const pair = s.time.meters.grid(@max(0, to - @as(i64, @intFromBool(right < 0))), by);
        to = if (right > 0) pair[1] else pair[0];
    } else if (right > 0) to = (@divFloor(to, by) + 1) * by;
    if (!s.time.write_song and right < 0) to = -(@divFloor(-to, by) + 1) * by;
    ui.auto.at = @intCast(std.math.clamp(to, 0, last));
    if (s.time.write_song) {
        const k = clip.scale(ui, s);
        const at: f64 = @floatFromInt(ui.auto.at);
        if (at < k.tickAt(x.z.x) or at >= k.tickAt(x.z.x + x.z.w)) Ui.Timeline.scroll(ui, s, at - k.tickAt(x.z.x + @divTrunc(x.z.w, 2)), 0);
    }
    if (up == 0) return;
    const curve = x.curve(c.curves());
    const now: f64 = if (curve.len > 0) Curves.at(curve, @floatFromInt(ui.auto.at)) else @floatFromInt(x.rest orelse 0);
    if (editor.set(s, &x, ui.auto.at, x.next(now, up, far)) == null) ui.status = editor.taken;
}
/// Takes the corner away where the keys are, or else the whole lane.
pub fn erase(ui: *Ui, s: *Session) void {
    const x = sheet(ui, s) orelse return;
    const curve = x.curve(clipOf(s).?.curves());
    if (curve.len == 0) return;
    for (curve, 0..) |p, i| if (p.at == ui.auto.at and curve.len > 1) return editor.unset(s, x.which, i);
    editor.remove(s, x.which);
    ui.status = "The whole lane is gone. Undo brings it back.";
}
pub const Change = enum { range, smooth, reset };
pub fn change(ui: *Ui, s: *Session, how: Change) void {
    if (!s.time.write_song) return;
    ui.focus = .lane;
    const a = &ui.auto;
    if (how == .range) {
        if (a.span != null) {
            a.span = null;
            ui.status = "Editing the whole lane.";
            return;
        }
        const selected = ui.timeline.range;
        const marked = s.time.front and selected.to > selected.from;
        const first = if (marked) selected.from else s.time.loop.from;
        const to = if (marked) selected.to else s.time.loop.to;
        if (first < 0 or to <= first or to > Session.Timeline.longest) return;
        a.span = .{ @intCast(first), @intCast(to) };
        a.at = @intCast(first);
        ui.status = if (marked) "Using the highlighted timeline selection. Click the lane ruler to place a copy." else "Using the loop interval. Click the lane ruler to place a copy.";
        return;
    }
    const r = a.span orelse {
        ui.status = "Select RANGE first to edit just part of this lane.";
        return;
    };
    const x = sheet(ui, s) orelse return;
    const all = &s.time.lanes;
    const curve = x.curve(all);
    if (curve.len == 0) return;
    const w = curve[0].wheel;
    const rest = x.rest orelse 0;
    const fits = switch (how) {
        .range => unreachable,
        .reset => all.draw(w, rest, Session.Timeline.longest, r[0], rest, r[1] - 1, rest),
        .smooth => blk: {
            if (w.steps()) {
                ui.status = "Stepped controls keep their exact values.";
                return;
            }
            var buffer: [Curves.most]Curves.Point = undefined;
            const part = Curves.section(curve, r[0], r[1] - 1, &buffer) orelse break :blk false;
            if (part.len < 3) return;
            // A single triangular smoothing pass. Keep the two edges fixed.
            var prev = part[0].value;
            for (part, 0..) |*p, i| {
                const v = p.value;
                if (i > 0 and i + 1 < part.len) p.value = @intCast(@divFloor(@as(i32, prev) + 2 * @as(i32, v) + part[i + 1].value + 2, 4));
                prev = v;
                p.at += r[0];
            }
            break :blk all.overlay(w, rest, Session.Timeline.longest, part);
        },
    };
    if (!fits) {
        ui.status = editor.taken;
        return;
    }
    editor.done(s, x.which);
}
/// Keeps the lane for `paste`. False if there is none.
pub fn copy(ui: *Ui, s: *const Session) bool {
    const x = sheet(ui, s) orelse return false;
    const curve = x.curve(clipOf(s).?.curves());
    if (curve.len == 0) return false;
    if (s.time.write_song) if (ui.auto.span) |r| {
        var buf: [Curves.most]Curves.Point = undefined;
        const part = Curves.section(curve, r[0], r[1] - 1, &buf) orelse {
            ui.status = editor.taken;
            return false;
        };
        @memcpy(ui.auto.shelf[0..part.len], part);
        ui.auto.shelf_count = part.len;
        ui.auto.partial = true;
        return true;
    };
    ui.auto.partial = false;
    @memcpy(ui.auto.shelf[0..curve.len], curve);
    ui.auto.shelf_count = curve.len;
    return true;
}
/// Puts it in the place of the lane in sight, whatever that belongs to.
pub fn paste(ui: *Ui, s: *Session) void {
    const x = sheet(ui, s) orelse return;
    if (ui.auto.shelf_count == 0) return;
    if (ui.auto.partial) {
        const doc = clipOf(s) orelse return;
        const source = ui.auto.shelf[0..ui.auto.shelf_count];
        if (@as(i64, ui.auto.at) + source[source.len - 1].at >= doc.length() or x.which != .knob) {
            ui.status = "Choose a knob lane with enough space after the cursor.";
            return;
        }
        const all = doc.curves();
        const w = x.place(all) orelse {
            ui.status = editor.taken;
            return;
        };
        var buffer: [Curves.most]Curves.Point = undefined;
        const part = buffer[0..source.len];
        for (part, source) |*p, q| p.* = .{ .at = q.at + ui.auto.at, .wheel = w, .value = x.tidy(true, q.value), .bend = if (w.steps()) 0 else q.bend };
        if (!all.overlay(w, x.rest orelse 0, doc.length(), part)) {
            ui.status = editor.taken;
            return;
        }
        return editor.done(s, x.which);
    }
    if (!s.time.write_song and ui.auto.shelf[ui.auto.shelf_count - 1].at >= Track.Clip.max_steps * Track.ticks_per_step) {
        ui.status = "This lane extends beyond the maximum clip length.";
        return;
    }
    if (!editor.replace(s, &x, ui.auto.shelf[0..ui.auto.shelf_count])) ui.status = editor.taken;
}

fn listArea(ui: *const Ui, s: *const Session) Area {
    const d = ui.areas().detail;
    const y = clip.under(ui, s) + 26;
    return .{ .x = d.x + 16, .y = y, .w = if (s.time.write_song) clip.roll(ui, s).x - d.x - 24 else clip.side - 24, .h = d.y + d.h - y - 8 };
}
/// Whether the wheel of the mouse turns the list.
pub fn scrolls(ui: *Ui, s: *const Session, x: i32, dy: i32) bool {
    const a = listArea(ui, s);
    if (!shows(ui, s) or x >= a.x + a.w) return false;
    // Drawing brings it back if it went too far.
    ui.auto.under += dy;
    return true;
}
/// What it is called, and where it is.
pub fn nameOf(s: *const Session, x: Which, buf: *[64]u8) []const u8 {
    return switch (x) {
        .wheel => |w| wheels.nameOf(w.code, buf[0..12]),
        .knob => |k| Map.nameOf(s, .{ .setting = .{ .id = k.id, .index = k.index } }, buf),
    };
}
fn placeOf(s: *const Session, x: Which, buf: *[96]u8) []const u8 {
    switch (x) {
        .wheel => |w| return @import("clip").Pattern.names[w.lane],
        .knob => |k| {
            const m = s.patch.find(k.id) orelse return "";
            if (s.homeOf(m) != s.open.strip) return if (m.kind == .out) "Master" else Map.placeOf(s, .{ .setting = .{ .id = k.id, .index = k.index } }, buf);
            // Nobody has to be told the track of the open clip.
            return if (m.kind == .channel) "Mixer" else if (m.parent != 0) style.print(buf, "pad {d} · {s}", .{ @as(u32, m.pad) + 1, panel.padName(m) }) else m.title();
        },
    }
}

/// The buttons above the picture. Without a sheet it is only about how wide they are.
pub fn addTools(t: *Tools, ui: *const Ui, s: *const Session, a: ?*const editor.Sheet) void {
    if (ui.auto.preview) |draft| {
        const r = draft.request;
        if (draft.picks.count > 1) t.add(.{ .group = .tools, .least = 78, .label = t.print("{s} {d}/{d}", .{ if (draft.group != null) @as([]const u8, "A3") else "A2", draft.pick + 1, draft.picks.count }), .color = style.teal, .action = .{ .a1 = .next } });
        const labels = [_][]const u8{ switch (r.shape) {
            .lift => "LIFT",
            .dip => "DIP",
            .answer => "ANSWER",
        }, t.print("DEPTH {d}", .{r.depth}), if (r.late) "LATE" else "EARLY", if (r.return_early) "SHORT" else "RETURN", "ORIGINAL", "HEAR", "KEEP", "CANCEL" };
        for (labels, [_]Gesture{ .shape, .depth, .timing, .tail, .original, .hear, .keep, .cancel }) |label, action| t.add(.{ .group = .tools, .least = 78, .label = label, .color = if (action == .cancel) style.red else style.cv, .action = .{ .a1 = action } });
        return;
    }
    if (ui.auto.meant and !s.time.write_song) if (a) |x| {
        if (x.m != null and x.m.?.kind == .cl1_morph) {
            t.add(.{ .group = .tools, .least = 50, .label = "A1", .color = style.teal, .action = .{ .a1 = .start } });
            t.add(.{ .group = .tools, .least = 50, .label = "A2", .color = style.teal, .action = .{ .a1 = .suggest } });
            t.add(.{ .group = .tools, .least = 50, .label = "A3", .color = style.teal, .action = .{ .a1 = .arrange } });
        }
    };
    for (std.enums.values(editor.Tool), [_][]const u8{ "STEP", "LINE", "CURVE", "FREE" }) |tool, label| {
        // What has only a few positions knows nothing but steps.
        const works = a != null and (!a.?.holds() or tool == .step or tool == .free);
        t.add(.{ .group = .tools, .least = 62, .label = label, .color = if (works) style.cv else style.off, .lit = ui.auto.tool == tool and works, .action = .{ .tool = tool } });
    }
    t.add(.{ .group = .tools, .least = 112, .label = t.print("GRID {s}", .{notes.stepName(ui)}), .action = .next_step, .apart = true });
    t.add(.{ .group = .tools, .least = 110, .sort = .own });
    const any = a != null and has(clipOf(s).?.curves(), a.?.which);
    t.add(.{ .group = .tools, .least = 66, .label = "CLEAR", .color = style.red, .action = if (any) .wipe else null });
}
/// The value at the beginning. It turns like a knob.
pub fn drawStart(ui: *Ui, s: *const Session, at: Area, a: *const editor.Sheet) void {
    const g = &ui.screen;
    var little: [16]u8 = undefined;
    const held = ui.drag == .knob and ui.drag.knob.what == .start;
    g.rect(at.x, at.y, at.w, at.h, style.deep);
    g.frame(at.x, at.y, at.w, at.h, if (held) style.bright else style.edge);
    const v = start(ui, s);
    g.rect(at.x + 1, at.y + at.h - 3, @intFromFloat(@as(f32, @floatFromInt(at.w - 2)) * std.math.clamp(v, 0, 1)), 2, a.color);
    g.text(.small, at.x + 6, at.y + 8, style.dim, "START");
    const says = a.says(a.at(v), &little);
    g.text(.small, at.x + at.w - 6 - Screen.measure(.small, says, 0), at.y + 8, if (held) 0xffffff else style.bright, says);
    ui.hit(at.x, at.y, at.w, at.h, .start);
}
pub fn draw(ui: *Ui, s: *const Session) void {
    const d = ui.areas().detail;
    for (std.enums.values(Mode), Map.modes, 0..) |mode, label, i| {
        const now = s.strip().mode == mode;
        ui.small(d.x + 16 + @as(i32, @intCast(i)) * 41, clip.under(ui, s) + 4, 40, 18, label, if (mode.writes()) style.red else if (mode == .read) style.teal else style.dim, now, .{ .mode = mode });
    }
    drawList(ui, s, listArea(ui, s));
    const x = sheet(ui, s) orelse return;
    editor.draw(ui, s, &x);
    drawTitle(ui, s, &x);
}
/// What the picture is about, and the value that the mouse holds or that is heard.
fn drawTitle(ui: *Ui, s: *const Session, x: *const editor.Sheet) void {
    const g = &ui.screen;
    const z = x.z;
    var name: [64]u8 = undefined;
    var place: [96]u8 = undefined;
    var buf: [16]u8 = undefined;
    const curve = x.curve(clipOf(s).?.curves());
    const held = editor.holding(ui, s, x);
    const long: f64 = @floatFromInt(clipOf(s).?.length());
    const value = if (held) |h| @as(f64, @floatFromInt(h.to.value)) else if (x.heard()) |v| v else if (curve.len > 0) Curves.at(curve, if (if (s.time.write_song) s.engine.place() else s.where()) |t| @mod(t, long) else @floatFromInt(ui.auto.at)) else @as(f64, @floatFromInt(x.rest orelse 0));
    const parts = [_][]const u8{ style.fit(nameOf(s, x.which, &name), 24), style.fit(placeOf(s, x.which, &place), 36), x.says(value, &buf) };
    var at = z.x + 7;
    var wide: i32 = 7;
    for (parts) |p| wide += Screen.measure(.small, p, 0) + 8;
    const top = titleAt(ui, s, x, wide - Screen.measure(.small, parts[2], 0));
    g.tint(z.x, top, wide, title_h, style.back, 190);
    for (parts, [_]u32{ style.bright, style.dim, x.color }) |p, color| {
        g.text(.small, at, top + 2, color, p);
        at += Screen.measure(.small, p, 0) + 8;
    }
    // Beside the mouse, where it is.
    const h = held orelse return;
    if (!h.moved) return;
    var more: [40]u8 = undefined;
    const tick: u32 = @intFromFloat(@max(0, h.to.tick));
    const steps = tick / Track.ticks_per_step;
    const bar = s.time.meters.at(tick);
    const says = if (s.time.write_song) style.print(&more, "{s} · bar {d} + {d} ticks", .{ parts[2], bar.number + 1, tick - bar.start }) else style.print(&more, "{s} · {d}.{d}.{d}", .{ parts[2], steps / 16 + 1, steps % 16 / 4 + 1, steps % 4 + 1 });
    const w = Screen.measure(.small, says, 0) + 10;
    const left = std.math.clamp(h.to_x + 12, z.x, @max(z.x, z.x + z.w - w));
    const y = std.math.clamp(h.to_y - 22, z.y, z.y + z.h - 16);
    g.rect(left, y, w, 16, style.raised);
    g.frame(left, y, w, 16, x.color);
    g.text(.small, left + 5, y + 1, style.bright, says);
}
/// The title is at the top, unless the curve runs there and leaves the bottom
/// free. How long the value is right now doesn't matter, or it would jump.
fn titleAt(ui: *const Ui, s: *const Session, x: *const editor.Sheet, wide: i32) i32 {
    const top: Area = .{ .x = x.z.x, .y = x.z.y, .w = wide + 44, .h = title_h };
    var foot = top;
    foot.y += x.z.h - title_h;
    return if (editor.crosses(ui, s, x, top) and !editor.crosses(ui, s, x, foot)) foot.y else top.y;
}
fn drawList(ui: *Ui, s: *const Session, a: Area) void {
    const g = &ui.screen;
    const x = &ui.auto;
    var room: [most_rows]Row = undefined;
    const all = rows(ui, s, &room);
    const now = seen(ui, s);
    x.tall = @as(i32, @intCast(all.len)) * row;
    if (x.seek != .no) for (all, 0..) |r, i| if (switch (r) {
        .lane => |y| x.seek == .lane and std.meta.eql(y, now),
        .knob => |y| std.meta.eql(y, now),
        else => false,
    }) {
        const y = @as(i32, @intCast(i)) * row;
        if (y - row < x.under) x.under = y - row else if (y + 2 * row > x.under + a.h) x.under = y + 2 * row - a.h;
        break;
    };
    x.seek = .no;
    x.under = std.math.clamp(x.under, 0, @max(0, x.tall - a.h));
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    ui.within(a);
    defer ui.whole();
    for (all, 0..) |r, i| {
        const y = a.y + @as(i32, @intCast(i)) * row - x.under;
        if (y + row > a.y and y < a.y + a.h) drawRow(ui, s, r, .{ .x = a.x, .y = y, .w = a.w, .h = row }, now);
    }
    if (x.tall > a.h) {
        const long = @max(16, @divTrunc(a.h * a.h, x.tall));
        g.rect(a.x + a.w - 3, a.y + @divTrunc((a.h - long) * x.under, x.tall - a.h), 3, long, style.edge);
    }
}
fn drawRow(ui: *Ui, s: *const Session, r: Row, a: Area, now: Which) void {
    const g = &ui.screen;
    const c = clipOf(s).?.curves();
    var name: [64]u8 = undefined;
    var place: [96]u8 = undefined;
    const y = a.y + 2;
    const right = a.x + a.w - 6;
    switch (r) {
        .title => |text| g.text(.small, a.x + 5, y, style.dim, text),
        .lane => |x| {
            const this = std.meta.eql(x, now);
            if (this) g.rect(a.x, a.y, a.w, a.h - 1, style.raised);
            ui.hit(a.x, a.y, a.w, a.h, .{ .ride = x });
            const color = switch (x) {
                .wheel => |w| style.lanes[w.lane],
                .knob => |k| if (s.patch.find(k.id)) |m| editor.colorOf(s, m) else style.dim,
            };
            dot(g, a.x + 9, a.y + 8, color);
            const says = style.fit(nameOf(s, x, &name), 14);
            g.text(.small, a.x + 17, y, if (this) 0xffffff else style.bright, says);
            const from = a.x + 23 + Screen.measure(.small, says, 0);
            g.text(.small, from, y, style.dim, style.fit(placeOf(s, x, &place), style.small(right - 14 - from)));
            g.center(.body, right - 3, a.y + 8, style.dim, "×", 0);
            ui.hit(right - 12, a.y, 18, a.h, .{ .unride = x });
        },
        .track => {
            const i = trackOf(ui, s);
            var buf: [Label.room + 8]u8 = undefined;
            g.rect(a.x, a.y, a.w, a.h - 1, style.panel);
            ui.small(a.x, a.y, 18, a.h - 1, "←", style.dim, false, .{ .rides_of = -1 });
            ui.small(right - 16, a.y, 18, a.h - 1, "→", style.dim, false, .{ .rides_of = 1 });
            g.center(.small, a.x + @divTrunc(a.w, 2), a.y + 8, grid.colorAt(s, i), style.fit(if (i == s.strips.items.len) "Master" else s.title(i, &buf), style.small(a.w - 44)), 0);
        },
        .fold => |x| {
            const open = std.meta.eql(x, ui.auto.open);
            ui.hit(a.x, a.y, a.w, a.h, .{ .unfold = x });
            style.arrow(g, a.x + 9, a.y + 8, open, if (open) style.bright else style.dim);
            g.text(.small, a.x + 19, y, style.bright, style.fit(titleOf(s, x, &place), style.small(a.w - 36)));
            // Something in there moves.
            var i: usize = 0;
            if (!open) while (c.from(i)) |curve| : (i += curve.len) if (std.meta.eql(foldOf(s, laneOf(c, curve[0].wheel)), x)) {
                dot(g, right - 3, a.y + 8, style.cv);
                break;
            };
        },
        .knob => |x| {
            const this = std.meta.eql(x, now);
            if (this) {
                g.rect(a.x, a.y, a.w, a.h - 1, style.raised);
                g.rect(a.x, a.y, 2, a.h - 1, style.cv);
            }
            ui.hit(a.x, a.y, a.w, a.h, .{ .ride = x });
            if (has(c, x)) dot(g, a.x + 13, a.y + 8, if (x == .knob) panel.mark(s, s.patch.find(x.knob.id).?, x.knob.index) orelse style.cv else style.cv);
            var buf: [16]u8 = undefined;
            const says = if (editor.Sheet.of(s, x, a)) |k| if (k.heard()) |v| k.says(v, &buf) else "" else "";
            const wide = Screen.measure(.small, says, 0);
            g.text(.small, right - wide, y, style.dim, says);
            g.text(.small, a.x + 21, y, if (this) 0xffffff else style.bright, style.fit(nameOf(s, x, &name), style.small(right - wide - 6 - a.x - 21)));
        },
    }
}
fn dot(g: *Screen, x: i32, y: i32, color: u32) void {
    g.disc(@floatFromInt(x * 2), @floatFromInt(y * 2), 5, color, 1);
}
fn titleOf(s: *const Session, x: Fold, buf: *[96]u8) []const u8 {
    return switch (x) {
        .none => "",
        .midi => style.print(buf, "MIDI · {s}", .{@import("clip").Pattern.names[s.lane()]}),
        .module => |id| if (s.patch.find(id)) |m| (if (m.kind == .channel or m.kind == .out) "Mixer" else m.title()) else "",
        .pad => |p| if (s.patch.onPad(p.id, @intCast(p.index))) |m| style.print(buf, "Pad {d} · {s}", .{ p.index + 1, panel.padName(m) }) else "",
    };
}

const motion = @import("../../cl1/gesture.zig");
const phrase = @import("../../cl1/phrase.zig");
pub const Gesture = enum { start, suggest, arrange, next, shape, depth, timing, tail, original, hear, keep, cancel };
const Target = struct { revision: u64, clip_id: u32, knob: Knob, length: u32, step: u32, rest: i16 };
const Audition = struct { bus: *@import("../../rack/preview.zig"), serial: u32 };
const ensemble = @import("../../cl1/ensemble.zig");
const audition = @import("motion_preview.zig");
const Group = struct {
    lead: usize = 0,
    rest: ensemble.Rest = undefined,
    lanes: [ensemble.names.len]audition.Lane = undefined,
};
const Preview = struct { group: ?Group = null, picks: phrase.Picks = .{}, pick: usize = 0, audition: ?Audition = null, target: Target, request: motion.Request = .{}, points: [5]Curves.Point = undefined };

fn target(ui: *const Ui, s: *const Session) !Target {
    if (!ui.auto.on or !ui.auto.meant or s.time.write_song) return error.Select;
    const which = ui.auto.chosen orelse return error.Select;
    if (which != .knob) return error.Select;
    const k = which.knob;
    const m = s.patch.find(k.id) orelse return error.Select;
    if (m.kind != .cl1_morph or !m.moves(k.index) or s.homeOf(m) != s.open.strip) return error.Select;
    const p = m.about.params[k.index];
    if ((!std.mem.eql(u8, p.name, "OPEN") and !std.mem.eql(u8, p.name, "MORPH")) or p.min != 0 or p.max != 100 or p.labels != null or p.log) return error.Select;
    if (s.recording() or s.hands.writing() or s.strip().mode != .read) return error.Busy;
    if (has(&s.time.lanes, which)) return error.Song;
    if (s.patch.leader(k.id, k.index) != null) return error.Macro;
    const doc = clipOf(s) orelse return error.Select;
    if (ui.auto.explicit_clip != doc.number or s.slot() == null) return error.Select;
    const c = doc.curves();
    if (has(c, which)) return error.Occupied;
    if (c.count > Curves.most - 5) return error.Full;
    var lane = c.firstKnob();
    var used: usize = 0;
    while (c.from(lane)) |curve| : (lane += curve.len) used += 1;
    if (used >= Curves.room) return error.Full;
    const a = sheet(ui, s) orelse return error.Select;
    return .{ .revision = s.history.count, .clip_id = doc.number, .knob = k, .length = @intCast(doc.length()), .step = notes.gridOf(ui), .rest = a.rest orelse return error.Select };
}

// A lane change can come from a read-only view. Retain the playback
// handle from Hear and never silence a later use of the shared preview bus.
fn stopAudition(x: *Automation, s: *const Session) void {
    const draft = if (x.preview) |*p| p else return;
    const playing = draft.audition orelse return;
    draft.audition = null;
    if (playing.bus == &s.engine.preview and playing.serial == s.engine.preview.serial) playing.bus.give(null);
}

fn suggestions(s: *const Session, pin: Target) !phrase.Picks {
    const slot = s.slot() orelse return error.InvalidPhrase;
    const source = slot.clip.notes();
    var events: [256]phrase.Note = undefined;
    if (source.len > events.len) return error.InvalidPhrase;
    for (source, events[0..source.len]) |n, *event| {
        if (n.condition != 0 or n.repeats != 1 or n.chance != 100) return error.InvalidPhrase;
        event.* = .{ .start = n.start, .length = n.length, .pitch = n.pitch, .velocity = n.velocity };
    }
    return phrase.suggest(events[0..source.len], pin.length, pin.step, Curves.shareOf(@floatFromInt(pin.rest)));
}

// Only empty, independently owned lanes on this same Morph may move.
fn groupFor(s: *const Session, pin: Target) ?Group {
    const m = s.patch.find(pin.knob.id) orelse return null;
    const c = (clipOf(s) orelse return null).curves();
    if (c.count > Curves.most - 5 * ensemble.names.len) return null;
    var used: usize = 0;
    var i = c.firstKnob();
    while (c.from(i)) |curve| : (i += curve.len) used += 1;
    if (used > Curves.room - ensemble.names.len) return null;
    var g = Group{};
    for (ensemble.names, 0..) |name, j| {
        const index = m.settingIndex(name) orelse return null;
        const k = Knob{ .id = m.id, .index = @intCast(index) };
        if (!m.moves(index) or c.lookup(k) != null or has(&s.time.lanes, .{ .knob = k }) or s.patch.leader(k.id, k.index) != null) return null;
        if (k.index == pin.knob.index) g.lead = j;
        g.lanes[j].knob = k;
        g.rest[j] = Curves.shareOf(@floatFromInt(Curves.valueOf(m.shareAt(index, @floatFromInt(s.hands.standing(m, index))))));
    }
    return g;
}

fn validGroup(s: *const Session, pin: Target, old: *const Group) bool {
    const fresh = groupFor(s, pin) orelse return false;
    return std.meta.eql(fresh.rest, old.rest) and fresh.lead == old.lead;
}

fn keepGroup(s: *Session, g: *const Group) bool {
    const c = (clipOf(s) orelse return false).curves();
    // Stage the complete edit before publishing to playback or history.
    var staged = c.*;
    for (&g.lanes) |*lane| {
        const w = staged.place(lane.knob, false) orelse return false;
        if (!staged.put(w, &lane.points)) return false;
    }
    c.* = staged;
    s.commit();
    for (&g.lanes) |*lane| if (s.patch.find(lane.knob.id)) |m| m.yield(lane.knob.index);
    return true;
}

pub fn gesture(ui: *Ui, s: *Session, action: Gesture) void {
    ui.auto.stopAudition(s);
    if (action == .cancel) {
        ui.auto.preview = null;
        return;
    }
    const pin = target(ui, s) catch |err| {
        ui.auto.preview = null;
        ui.status = switch (err) {
            error.Song => "A Song lane overrides this control.",
            error.Macro => "A macro controls this knob.",
            error.Busy => "Stop recording and switch to READ first.",
            error.Full => editor.taken,
            error.Occupied => "Motion protects existing points. Choose an empty lane.",
            else => "Select OPEN or MORPH on this clip's CL1 Morph.",
        };
        return;
    };
    var draft = if (action == .start or action == .suggest or action == .arrange) Preview{ .target = pin } else ui.auto.preview orelse return;
    if (!std.meta.eql(draft.target, pin)) {
        ui.auto.preview = null;
        ui.status = "The project changed. Start Motion again.";
        return;
    }
    if (action == .arrange) {
        draft.group = groupFor(s, pin) orelse {
            ui.status = "A3 needs six free lanes. Check OPEN, MORPH, WAVE, FM DEPTH, WIDTH and ROOM SEND.";
            return;
        };
    } else if (draft.group) |*g| {
        if (!validGroup(s, pin, g)) {
            ui.auto.preview = null;
            ui.status = "A3 targets changed. Start again.";
            return;
        }
    }
    const r = &draft.request;
    switch (action) {
        .start => {},
        .suggest, .arrange => {
            draft.picks = suggestions(s, pin) catch |err| {
                ui.status = if (err == error.CoarseGrid) "Use a finer grid for Motion." else "Motion needs 1 to 256 simple notes without repeats or conditions.";
                return;
            };
            r.* = draft.picks.choices[0];
        },
        .next => {
            if (draft.picks.count < 2) return;
            draft.pick = (draft.pick + 1) % draft.picks.count;
            r.* = draft.picks.choices[draft.pick];
        },
        .shape => r.shape = switch (r.shape) {
            .lift => .dip,
            .dip => .answer,
            .answer => .lift,
        },
        .depth => r.depth = if (r.depth == 75) 25 else r.depth + 25,
        .timing => r.late = !r.late,
        .tail => r.return_early = !r.return_early,
        .original, .hear => {
            const extra: []const audition.Lane = if (action == .hear and draft.group != null) &draft.group.?.lanes else &.{};
            const sound = audition.renderMany(s, pin.knob, if (action == .hear) &draft.points else null, extra) catch |err| {
                ui.status = switch (err) {
                    error.TooLong => "Motion can audition clips up to 12 seconds.",
                    error.NoClip, error.Conditional, error.Dense => "Motion needs 1 to 256 simple notes without repeats or conditions.",
                    else => "Could not render Motion preview.",
                };
                return;
            };
            s.engine.preview.give(sound);
            ui.auto.preview.?.audition = .{ .bus = &s.engine.preview, .serial = s.engine.preview.serial };
            return;
        },
        .keep => {
            ui.auto.preview = null;
            if (draft.group) |*g| {
                if (!keepGroup(s, g)) ui.status = editor.taken;
                return;
            }
            const a = sheet(ui, s) orelse return;
            if (!editor.replace(s, &a, &draft.points)) ui.status = editor.taken;
            return;
        },
        .cancel => unreachable,
    }
    const rest = Curves.shareOf(@floatFromInt(pin.rest));
    if ((rest == 1 and r.shape != .dip) or (rest == 0 and r.shape == .dip)) r.shape = if (rest == 1) .dip else .answer;
    const points = motion.propose(pin.length, pin.step, rest, r.*) catch {
        ui.status = "Use a finer grid or longer clip for this gesture.";
        return;
    };
    for (&draft.points, points) |*to, v| to.* = .{ .at = v.tick, .value = Curves.valueOf(v.share), .wheel = .{ .code = 0, .lane = 0, .knob = true } };
    if (draft.group) |*g| {
        const plan = ensemble.arrange(pin.length, pin.step, g.rest, g.lead, r.*) catch return;
        for (&g.lanes, plan) |*lane, curve| for (&lane.points, curve) |*p, v| {
            p.* = .{ .at = v.tick, .value = Curves.valueOf(v.share), .wheel = .{ .code = 0, .lane = 0, .knob = true } };
        };
        ui.status = "A3 moves OPEN, MORPH, WAVE, FM DEPTH, WIDTH and ROOM SEND together.";
    }
    ui.auto.preview = draft;
}

pub fn ghost(ui: *Ui, s: *const Session) ?[]const Curves.Point {
    const draft = ui.auto.preview orelse return null;
    const pin = target(ui, s) catch return null;
    if (!std.meta.eql(draft.target, pin)) return null;
    if (draft.group) |*g| if (!validGroup(s, pin, g)) return null;
    return &ui.auto.preview.?.points;
}
