//! Hands on the knobs. Whoever turns one is stronger than the clip that moves
//! it. And on a track that writes, what somebody turns goes into the clip that
//! plays, while the knob itself stays where it was. Main thread only.
const std = @import("std");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Curves = @import("../rack/curves.zig");
pub const Knob = Curves.Knob;
const Hands = @This();

/// What the clips of a track do with the knobs, and the knobs with the clips.
pub const Mode = enum {
    /// The knobs follow their lanes.
    read,
    /// What is turned goes into the clip, as long as somebody holds the knob.
    touch,
    /// It goes on from there until the clip or the song ends.
    latch,
    /// The knobs stay where a hand has put them. The lanes wait.
    off,
    /// Touch faders, latch everything else.
    touch_latch,
    fn latches(mode: Mode, m: *const Module, index: usize) bool {
        return mode == .latch or mode == .touch_latch and !m.fades(index);
    }
    pub fn writes(m: Mode) bool {
        return m == .touch or m == .latch or m == .touch_latch;
    }
};
const Held = struct {
    knob: Knob,
    /// Where the knob itself was. It goes back there once the clip has it all.
    before: i32,
    /// Where the hand is, as a value of the lane.
    value: i16,
    /// Writes into a clip. Without one, only the knob turns.
    pen: ?Curves.Pen = null,
    /// How far that is written, in ticks since the clip began, and whether any
    /// of it is.
    at: i64 = 0,
    wrote: bool = false,
    /// When a control of a device turned it last. A mouse says when it lets go.
    seen: ?u64 = null,
    /// Nobody holds it any more, but it still writes.
    alone: bool = false,
    /// The clip takes no more of it.
    full: bool = false,
};
/// What becomes of a pen: it goes on, or its clip is over, or full.
const Outcome = enum { done, over, full };
held: std.ArrayList(Held) = .empty,

pub fn deinit(h: *Hands, alloc: std.mem.Allocator) void {
    for (h.held.items) |*x| if (x.pen) |*p| p.deinit(alloc);
    h.held.deinit(alloc);
}
fn find(h: *const Hands, k: Knob) ?usize {
    for (h.held.items, 0..) |*x, i| if (std.meta.eql(x.knob, k)) return i;
    return null;
}
/// Whether something goes into a clip right now.
pub fn writing(h: *const Hands) bool {
    for (h.held.items) |*x| if (x.pen != null) return true;
    return false;
}
/// The same for one knob.
pub fn writes(h: *const Hands, k: Knob) bool {
    return if (h.find(k)) |i| h.held.items[i].pen != null else false;
}
/// Where a knob itself is. What somebody writes is not a part of that.
pub fn standing(h: *const Hands, m: *const Module, index: usize) i32 {
    if (h.find(.{ .id = m.id, .index = @intCast(index) })) |i| if (h.held.items[i].pen != null) return h.held.items[i].before;
    return m.get(index);
}

/// Somebody takes hold of a knob, or still has it. It stands still until they
/// turn it. `seen` is the time if this is a control of a device.
pub fn hold(s: *Session, k: Knob, seen: ?u64) void {
    const m = s.patch.find(k.id) orelse return;
    // Nothing else moves it.
    if (!m.moves(k.index) or s.mix.preview) return;
    if (s.hands.find(k)) |i| {
        const x = &s.hands.held.items[i];
        x.seen = seen;
        x.alone = false;
        return;
    }
    const before = m.get(k.index);
    const from = m.baseValue(k.index);
    s.hands.held.append(s.engine.alloc, .{ .knob = k, .before = before, .value = Curves.valueOf(m.shareAt(k.index, from)), .seen = seen }) catch return;
    m.set(k.index, m.baseNearest(k.index));
    m.rides[k.index].hand.store(.holds, .release);
}
/// Brings a knob to a share of its way.
pub fn turn(s: *Session, k: Knob, share: f32) void {
    const m = s.patch.find(k.id) orelse return;
    const v = m.valueAt(k.index, share);
    if (s.mix.preview and m.moves(k.index)) return m.rides[k.index].preview.store(@intFromFloat(@round(v)), .release);
    m.set(k.index, @intFromFloat(@round(v)));
    const i = s.hands.find(k) orelse return;
    const x = &s.hands.held.items[i];
    x.value = Curves.valueOf(m.shareAt(k.index, v));
    if (x.pen == null) start(s, x);
    if (x.pen != null and stroke(s, x, true) == .done) return;
    // This was the knob itself, whatever is in the clip by now.
    x.wrote = false;
    lift(s, x);
}
fn latched(s: *Session, x: *const Held) bool {
    return modeOf(s, x.pen.?.clip, x.knob).latches(s.patch.find(x.knob.id) orelse return false, x.knob.index);
}
/// Start a write pass on the existing lanes of the playing clip. Explicitly
/// armed on each pass so opening a project can never erase automation.
pub fn writeAll(s: *Session) bool {
    if (s.mix.preview or s.strip().mode != .latch) return false;
    const id: u32 = if (s.time.write_song) 0 else playing(s, s.open.strip) orelse return false;
    const lanes = if (id == 0) &s.time.lanes else s.clipBy(id).?.lanes();
    var keys: [Curves.room]Knob = undefined;
    var n: usize = 0;
    var i = lanes.firstKnob();
    while (lanes.from(i)) |curve| : (i += curve.len) {
        const k = lanes.knobOf(curve[0].wheel);
        if (id == 0 and (s.homeOf(s.patch.find(k.id) orelse continue) orelse s.open.strip) != s.open.strip) continue;
        if (s.hands.find(k) != null or writer(s, k) != id) continue;
        keys[n] = k;
        n += 1;
    }
    for (keys[0..n]) |k| {
        const m = s.patch.find(k.id) orelse continue;
        if (!m.moves(k.index)) continue;
        const v = m.shareAt(k.index, m.baseValue(k.index));
        hold(s, k, null);
        if (s.hands.find(k) == null) continue;
        turn(s, k, v);
        leave(s, k);
    }
    return n != 0;
}
/// They let go of it.
pub fn leave(s: *Session, k: Knob) void {
    const i = s.hands.find(k) orelse return;
    const x = &s.hands.held.items[i];
    if (x.pen != null and stroke(s, x, false) == .done and latched(s, x)) x.alone = true else close(s, i);
}
/// Turns a knob that has only a few positions, all at once.
pub fn pick(s: *Session, k: Knob, v: i32) void {
    const m = s.patch.find(k.id) orelse return;
    if (m.baseNearest(k.index) == v) return;
    if (s.mix.preview and m.moves(k.index)) {
        const p = m.about.params[k.index];
        return m.rides[k.index].preview.store(std.math.clamp(v, p.min, p.max), .release);
    }
    if (m.moves(k.index)) {
        if (if (s.patch.leader(k.id, k.index) == null) writer(s, k) else null) |id| {
            const share = m.shareAt(k.index, @floatFromInt(v));
            if (modeOf(s, id, k).latches(m, k.index)) {
                hold(s, k, null);
                turn(s, k, share);
                return leave(s, k);
            }
            // From here to the next step that the clip has.
            if (target(s, id)) |c| {
                const all = c.all;
                const rest = Curves.valueOf(m.shareAt(k.index, @floatFromInt(m.get(k.index))));
                const tick: u32 = @intCast(@mod(tickOf(s, id).?, c.ticks));
                const fits = if (all.place(k, true)) |w| all.set(w, rest, tick, Curves.valueOf(share)) != null else false;
                if (fits) {
                    m.rides[k.index].hand.store(.away, .release);
                    return changed(s, id);
                }
            }
            s.scribe.brimful = true;
        }
        overrule(m, k.index);
    }
    m.set(k.index, v);
}
/// The clip that moves a knob has to wait until it begins anew.
fn overrule(m: *Module, i: usize) void {
    m.rides[i].hand.store(if (m.wanted(i)) .was else .away, .release);
}

/// The clip of a track that plays, by its number, if that can be changed.
fn playing(s: *const Session, i: usize) ?u32 {
    if (!s.engine.playing.load(.monotonic)) return null;
    const id, _ = s.strips.items[i].current();
    const c = s.clipBy(id) orelse return null;
    return if (!c.recording() and tickOf(s, id) != null) id else null;
}
/// Ticks since a clip began, if it plays.
fn tickOf(s: *const Session, id: u32) ?i64 {
    if (id == 0) {
        if (!s.time.write_song or !s.engine.playing.load(.acquire)) return null;
        const at = @round(s.engine.place() orelse return null);
        return if (at < Session.Timeline.longest) @intFromFloat(at) else null;
    }
    return @intFromFloat(@round(s.passed(id) orelse return null));
}
/// The clip that keeps what is turned now, if its track writes. Where several
/// move a knob, it is the one that is heard. Otherwise it is the clip of the
/// knob's own track, or of the open one if the knob belongs to none that has clips.
fn writer(s: *const Session, k: Knob) ?u32 {
    const m = s.patch.find(k.id) orelse return null;
    if (s.time.write_song) return if (modeOf(s, 0, k).writes() and tickOf(s, 0) != null) 0 else null;
    var best: ?u32 = null;
    var top: u32 = 0;
    for (s.strips.items, 0..) |*x, i| if (x.mode != .off) if (playing(s, i)) |id| {
        if (s.clipBy(id).?.lanes().lookup(k) == null) continue;
        if (best != null and x.module.id <= top) continue;
        best = id;
        top = x.module.id;
    };
    const home = s.homeOf(m);
    const own = if (home != null and s.strips.items[home.?].sort().plays()) home.? else s.open.strip;
    const id = best orelse playing(s, own) orelse return null;
    return if (modeOf(s, id, k).writes()) id else null;
}
/// What the track of a clip does with the knobs.
fn modeOf(s: *const Session, clip: u32, k: Knob) Mode {
    if (clip == 0) return s.strips.items[s.homeOf(s.patch.find(k.id) orelse return .off) orelse s.open.strip].mode;
    return if (s.trackBy(clip)) |i| s.strips.items[i].mode else .off;
}
// Zero is reserved for the song. Clips retain copy-on-write semantics.
const Target = struct { all: *Curves, ticks: i64 };
fn target(s: *Session, id: u32) ?Target {
    if (id == 0) return .{ .all = &s.time.lanes, .ticks = Session.Timeline.longest };
    const c = s.benchBy(id) orelse return null;
    return .{ .all = c.curves(), .ticks = c.length() };
}
fn changed(s: *Session, id: u32) void {
    if (id == 0) Session.Timeline.publishLanes(s) else s.changed(id);
}
fn start(s: *Session, x: *Held) void {
    // What a macro leads belongs into no clip. The macro itself does.
    if (x.full or s.patch.leader(x.knob.id, x.knob.index) != null) return;
    const id = writer(s, x.knob) orelse return;
    const c = target(s, id) orelse return;
    // Nothing is written yet.
    defer changed(s, id);
    const m = s.patch.find(x.knob.id).?;
    const rest = Curves.valueOf(m.shareAt(x.knob.index, @floatFromInt(x.before)));
    if (c.all.place(x.knob, m.about.params[x.knob.index].labels != null)) |w| x.pen = Curves.Pen.init(s.engine.alloc, id, w, rest, c.all) catch null;
    if (x.pen == null) tell(s, x);
    x.at = 0;
}
fn tell(s: *Session, x: *Held) void {
    x.full = true;
    s.scribe.brimful = true;
}
/// The pen is put away. The hand may still be there.
fn lift(s: *Session, x: *Held) void {
    if (x.pen) |*p| p.deinit(s.engine.alloc);
    x.pen = null;
}
/// Writes down where the hand has been until now. A clip that has begun anew is
/// another one.
fn stroke(s: *Session, x: *Held, moved: bool) Outcome {
    const alloc = s.engine.alloc;
    const p = &x.pen.?;
    const at = tickOf(s, p.clip) orelse return .over;
    if (at < x.at or !modeOf(s, p.clip, x.knob).writes()) return .over;
    x.at = at;
    const c = target(s, p.clip) orelse return .full;
    defer changed(s, p.clip);
    // Somebody may have cleared the lane, and another knob got its place.
    p.wheel = c.all.place(x.knob, p.wheel.holds) orelse {
        tell(s, x);
        return .full;
    };
    // The window looks thirty times a second. After more than two looks
    // without a change they rest.
    const pause = 0.08 * s.engine.speed() / 60 * 960;
    if (moved) p.to(alloc, at, x.value, @intFromFloat(pause)) catch return .full;
    if (!(p.write(alloc, c.all, c.ticks, at) catch false)) {
        tell(s, x);
        return .full;
    }
    x.wrote = true;
    return .done;
}
/// Nobody has the knob any more, or there is nothing left to write into. What is
/// in the clip leads again, and the knob goes back to where it was.
fn close(s: *Session, i: usize) void {
    var x = s.hands.held.swapRemove(i);
    lift(s, &x);
    const m = s.patch.find(x.knob.id) orelse return;
    if (!x.wrote) return overrule(m, x.knob.index);
    m.set(x.knob.index, x.before);
    m.rides[x.knob.index].hand.store(.away, .release);
}
/// Called again and again: whoever writes goes on. True if anything was written.
pub fn follow(s: *Session) bool {
    var any = false;
    var i = s.hands.held.items.len;
    while (i > 0) {
        i -= 1;
        const x = &s.hands.held.items[i];
        const first = x.pen == null;
        // The song has begun while somebody holds it.
        if (first) start(s, x);
        if (x.pen == null) continue;
        any = true;
        // Only what latches writes without a hand.
        if ((!x.alone or latched(s, x)) and stroke(s, x, first) == .done) continue;
        // A hand that is still there has to begin again.
        if (x.alone) close(s, i) else lift(s, x);
    }
    return any;
}
/// Controls of devices never say that nobody touches them any more. Those that
/// have not moved since then are let go of. True if there were any.
pub fn loosen(s: *Session, since: u64) bool {
    var any = false;
    var i = s.hands.held.items.len;
    while (i > 0) {
        i -= 1;
        const x = &s.hands.held.items[i];
        if (x.alone or (x.seen orelse continue) >= since) continue;
        any = true;
        leave(s, x.knob);
    }
    return any;
}
/// Everybody lets go, and nothing writes any more.
pub fn end(s: *Session) void {
    while (s.hands.held.items.len > 0) {
        const last = s.hands.held.items.len - 1;
        const x = &s.hands.held.items[last];
        if (x.pen != null) _ = stroke(s, x, false);
        close(s, last);
    }
}

/// Whether somebody has turned a knob that a clip would move.
pub fn stubborn(s: *const Session) bool {
    for (s.patch.modules.items) |m| for (m.rides, 0..) |*r, i| {
        if (r.hand.load(.monotonic) == .was and m.wanted(i)) return true;
    };
    return false;
}
/// The clips move everything again.
pub fn yield(s: *Session) void {
    for (s.patch.modules.items) |m| for (0..m.rides.len) |i| m.yield(i);
}
/// The same for the knobs of one clip.
pub fn regain(s: *Session, c: *const Curves) void {
    var i = c.firstKnob();
    while (c.from(i)) |curve| : (i += curve.len) {
        const k = c.knobOf(curve[0].wheel);
        if (s.patch.find(k.id)) |m| if (m.moves(k.index)) m.yield(k.index);
    }
}
