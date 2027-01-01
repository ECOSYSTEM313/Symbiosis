//! What can be taken back. After every gesture the session is compared with how
//! it was after the last one, and kept if anything has changed. Modules that
//! are gone from the rack stay alive here, so they come back as they were.
//! Playback, the selection, what is inside plugins and sounds that are still
//! recorded are not part of it. A patch for Pure Data is, for it is built here.
const std = @import("std");
const Session = @import("session.zig");
const Patch = @import("../rack/patch.zig");
const Module = @import("../rack/module.zig");
const Timeline = Session.Timeline;
const Protein = Module.Protein;
const Pd = Module.Plugin.Pd;
const Label = @import("../rack/label.zig");
const WaveUser = @import("../rack/wave16_user.zig");
const Tempo = @import("../rack/tempo.zig");
const Steps = @import("steps.zig");
const History = @This();
/// Gestures.
pub const most = 200;

/// A clip, shared by all the states in which it is the same.
pub const Kept = struct { refs: usize, slot: Session.Slot };
pub const Entry = struct {
    module: *Module,
    parent: u32,
    pad: u8,
    off: bool,
    skin: Label = .{},
    text: ?*Protein.Text = null,
    draft: ?*Pd.Draft = null,
    // Only devices that send MIDI need the extra space in each undo state.
    goal: ?*const Label = null,
    widget: ?*const Module.Pigeon.Widget = null,
    courier: ?*const Module.Courier.Config = null,
    wave16: ?*const WaveUser.Snapshot = null,
};
/// What somebody has built, if that is what a module is.
pub fn textOf(m: *const Module) ?*Protein.Text {
    return if (m.state == .protein) m.state.protein.text else null;
}
fn patchOf(m: *const Module) ?*Pd {
    if (!Pd.possible or m.state != .plugin) return null;
    const c = m.state.plugin.core orelse return null;
    return if (c == .pd) c.pd else null;
}
/// Whether a patch is still the one that it was. One that follows a file is that file.
fn stands(d: ?*const Pd.Draft, m: *const Module) bool {
    const x = patchOf(m) orelse return true;
    const y = d orelse return true;
    return x.linked and y.linked or x.draft == y and x.drafted == x.version;
}
pub const State = struct {
    arena: std.heap.ArenaAllocator,
    /// What somebody did to get here, in a few words, and when that was.
    word: []const u8 = "",
    at: i64 = 0,
    modules: []Entry,
    /// Of all modules, one after the other.
    settings: []i32,
    mix: Session.Mix.Snapshot,
    cables: []Patch.Cable,
    reins: []Patch.Rein,
    places: []Session.Place,
    out: *Module,
    snap: bool,
    /// Their clips are in `clips`, and what they have on the timeline is in `lines`.
    strips: []Session.Strip,
    clips: [][Session.scenes]?*Kept,
    lines: [][]Timeline.Block,
    loop: Timeline.Loop,
    punch: bool,
    marks: []Timeline.Mark,
    sections: []const Timeline.SetList.Cue,
    lanes: ?*@import("../rack/curves.zig"),
    meters: Timeline.Meter,
    tempos: []Tempo.Step,
    chords: @FieldType(Session, "chords"),
    tuning: @FieldType(Session, "tuning"),
    scene_settings: @FieldType(Session, "scene_settings"),
    lyrics: []const u8,
    burst: u32,
    links: []Session.Remote.Link,
    surface: @FieldType(Session, "surface"),
    bounce: @FieldType(Session, "bounce"),
    tempo: f32,
    open: Session.Spot,
};

states: std.ArrayList(*State) = .empty,
/// The state that the session is in.
now: usize = 0,
/// Goes up with every change, also with those that are taken back.
count: u64 = 0,

pub fn deinit(h: *History, alloc: std.mem.Allocator) void {
    for (h.states.items) |x| forget(alloc, x);
    h.states.deinit(alloc);
}
fn forget(alloc: std.mem.Allocator, x: *State) void {
    for (x.modules) |m| {
        if (m.text) |t| t.release();
        if (m.draft) |d| d.release();
        if (m.wave16) |snap| snap.release();
        m.module.release();
    }
    for (x.clips) |row| for (row) |entry| if (entry) |k| {
        k.refs -= 1;
        if (k.refs > 0) continue;
        if (k.slot.body == .sound) k.slot.body.sound.comp.release();
        alloc.destroy(k);
    };
    for (x.lines) |line| for (line) |*b| b.leaf.release();
    x.arena.deinit();
    alloc.destroy(x);
}
/// A row that brings its own tempo is played, not edited. Its tempo becomes that of
/// the state that the session is in, and of the states around it that had the tempo
/// from before, so that it is no step of its own and taking another change back leaves
/// it alone.
fn settle(h: *History, s: *Session) void {
    if (h.states.items.len == 0) return;
    const now = s.engine.tempo.load(.monotonic);
    const old = h.states.items[h.now].tempo;
    if (now == old or !s.engine.rowBrought()) return;
    var first = h.now;
    while (first > 0 and h.states.items[first - 1].tempo == old) first -= 1;
    var end = h.now + 1;
    while (end < h.states.items.len and h.states.items[end].tempo == old) end += 1;
    for (h.states.items[first..end]) |x| x.tempo = now;
}
/// Keeps the session as it is now, if a gesture has changed it.
pub fn mark(h: *History, s: *Session) !void {
    Timeline.seal(s);
    s.syncScenes();
    h.settle(s);
    try sketch(s);
    if (h.states.items.len > 0) {
        const last = h.states.items[h.now];
        const spoken = std.mem.eql(u8, last.lyrics, s.lyrics.text.items);
        // Letters of the lyrics that are typed in one go are one change.
        const goes_on = !spoken and s.lyrics.burst != 0 and s.lyrics.burst == last.burst and h.now + 1 == h.states.items.len and h.now > 0;
        if (same(last, s)) {
            if (spoken) return;
            if (goes_on) return h.replace(s);
        }
    }
    const alloc = s.engine.alloc;
    try h.states.ensureUnusedCapacity(alloc, 1);
    const x = try h.keep(s);
    if (h.states.items.len > 0) x.word = Steps.word(x.arena.allocator(), h.states.items[h.now], x, s) catch "";
    // What was taken back is lost now.
    while (h.states.items.len > h.now + 1) forget(alloc, h.states.pop().?);
    if (h.states.items.len == most) forget(alloc, h.states.orderedRemove(0));
    h.states.appendAssumeCapacity(x);
    h.now = h.states.items.len - 1;
    h.count += 1;
}
/// What still came in after the end of a recording belongs to it. There is no
/// way forward from here either.
pub fn amend(h: *History, s: *Session) !void {
    Timeline.seal(s);
    h.settle(s);
    try sketch(s);
    if (h.states.items.len == 0 or same(h.states.items[h.now], s) and std.mem.eql(u8, h.states.items[h.now].lyrics, s.lyrics.text.items)) return;
    try h.replace(s);
}
fn sketch(s: *const Session) !void {
    for (s.patch.modules.items) |m| if (patchOf(m)) |x| {
        _ = try x.sketch();
    };
}
/// The knobs of a patch come a moment after it has changed. They belong to that change.
pub fn learn(h: *History, m: *const Module) void {
    if (h.states.items.len == 0) return;
    const x = h.states.items[h.now];
    var i: usize = 0;
    for (x.modules) |e| {
        if (e.module == m) for (x.settings[i..][0..m.params.len], 0..) |*to, k| {
            to.* = m.get(k);
        };
        i += e.module.params.len;
    }
}
fn replace(h: *History, s: *Session) !void {
    const alloc = s.engine.alloc;
    const x = try h.keep(s);
    if (h.now > 0) x.word = Steps.word(x.arena.allocator(), h.states.items[h.now - 1], x, s) catch "";
    while (h.states.items.len > h.now) forget(alloc, h.states.pop().?);
    h.states.appendAssumeCapacity(x);
    h.count += 1;
}
fn keep(h: *const History, s: *const Session) !*State {
    const alloc = s.engine.alloc;
    const x = try alloc.create(State);
    errdefer alloc.destroy(x);
    x.* = undefined;
    x.word = "";
    x.at = time(null);
    x.arena = .init(alloc);
    errdefer x.arena.deinit();
    const a = x.arena.allocator();
    var settings: std.ArrayList(i32) = .empty;
    const modules = try a.alloc(Entry, s.patch.modules.items.len);
    for (modules, s.patch.modules.items) |*e, m| {
        e.* = .{ .module = m, .parent = m.parent, .pad = m.pad, .off = m.off.load(.monotonic), .skin = m.skin, .text = textOf(m), .draft = if (patchOf(m)) |x_| x_.draft else null };
        switch (m.state) {
            .pigeon => |p| {
                const name = try a.create(Label);
                name.* = p.name;
                e.goal = name;
                const widget = p.widget();
                if (!widget.empty()) {
                    const saved = try a.create(Module.Pigeon.Widget);
                    saved.* = widget;
                    e.widget = saved;
                }
            },
            .courier => |c| {
                const cfg = try a.create(Module.Courier.Config);
                cfg.* = c.config;
                e.courier = cfg;
            },
            .wave16 => |synth| {
                const snap = try a.create(WaveUser.Snapshot);
                snap.* = synth.user.snapshot();
                e.wave16 = snap;
            },
            else => {},
        }
        for (0..m.params.len) |i| try settings.append(a, m.get(i));
    }
    x.modules = modules;
    x.settings = settings.items;
    x.mix = try s.mix.save(a);
    x.cables = try a.dupe(Patch.Cable, s.patch.cables.items);
    x.reins = try a.dupe(Patch.Rein, s.patch.reins.items);
    x.places = try a.dupe(Session.Place, s.places.items);
    x.out = s.out;
    x.snap = s.snap;
    x.strips = try a.dupe(Session.Strip, s.strips.items);
    x.clips = try a.alloc([Session.scenes]?*Kept, x.strips.len);
    for (x.clips) |*row| row.* = @splat(null);
    errdefer for (x.clips) |row| for (row) |entry| if (entry) |k| {
        k.refs -= 1;
        if (k.refs == 0) alloc.destroy(k);
    };
    x.lines = try a.alloc([]Timeline.Block, x.strips.len);
    for (x.strips, x.lines) |*strip, *line| {
        line.* = try a.dupe(Timeline.Block, strip.line.items);
        strip.line = .empty;
    }
    x.loop = s.time.loop;
    x.punch = s.time.punch;
    x.marks = try a.dupe(Timeline.Mark, s.time.marks.items);
    x.sections = try a.dupe(Timeline.SetList.Cue, s.time.set.all());
    x.meters = s.time.meters;
    x.lanes = if (s.time.lanes.count != 0) try a.create(@TypeOf(s.time.lanes)) else null;
    if (x.lanes) |lanes| lanes.* = s.time.lanes;
    x.tempos = try a.dupe(Tempo.Step, s.time.tempos.items);
    x.chords = s.chords;
    x.tuning = s.tuning;
    x.scene_settings = s.scene_settings;
    x.lyrics = try a.dupe(u8, s.lyrics.text.items);
    x.burst = s.lyrics.burst;
    for (x.strips, x.clips, 0..) |*strip, *row, i| for (&strip.clips, row, 0..) |*from, *to, scene| {
        const slot = from.* orelse continue;
        from.* = null;
        if (slot.recording()) continue;
        if (h.known(slot, i, scene)) |k| {
            k.refs += 1;
            to.* = k;
            continue;
        }
        const k = try alloc.create(Kept);
        k.* = .{ .refs = 1, .slot = slot.* };
        to.* = k;
    };
    x.links = try a.dupe(Session.Remote.Link, s.remote.links.items);
    x.surface = s.surface;
    x.bounce = s.bounce;
    x.tempo = s.engine.tempo.load(.monotonic);
    x.open = s.open;
    // Nothing can fail from here on.
    for (modules) |m| {
        m.module.refs += 1;
        if (m.text) |t| _ = t.hold();
        if (m.draft) |d| _ = d.hold();
        if (m.wave16) |snap| snap.hold();
    }
    for (x.clips) |row| for (row) |entry| if (entry) |k| {
        if (k.refs == 1 and k.slot.body == .sound) k.slot.body.sound.comp.hold();
    };
    for (x.lines) |line| for (line) |*b| {
        _ = b.leaf.hold();
    };
    return x;
}
/// The copy of a clip that the last state has. Nearly all of them are still where they
/// were, so a large song does not look for each one among all the others.
fn known(h: *const History, slot: *const Session.Slot, strip: usize, scene: usize) ?*Kept {
    if (h.states.items.len == 0) return null;
    const clips = h.states.items[h.now].clips;
    if (strip < clips.len) if (clips[strip][scene]) |k| if (alike(&k.slot, slot, true)) return k;
    for (clips) |row| for (row) |entry| if (entry) |k| {
        if (alike(&k.slot, slot, true)) return k;
    };
    return null;
}
/// Whether two clips are the same. Their numbers may not matter.
pub fn alike(a: *const Session.Slot, b: *const Session.Slot, numbers: bool) bool {
    if (numbers and a.id() != b.id()) return false;
    if (std.meta.activeTag(a.body) != std.meta.activeTag(b.body) or !std.mem.eql(u8, a.name.text(), b.name.text())) return false;
    // What it does when it has played is part of the clip, so Undo takes that back too.
    if (!std.meta.eql(a.then, b.then)) return false;
    switch (a.body) {
        .sound => |*x| {
            const y = &b.body.sound;
            return x.version == y.version and x.alike(y) and x.curves.alike(&y.curves);
        },
        .notes => |*x| {
            const y = &b.body.notes;
            const p = &x.clip;
            const q = &y.clip;
            // Every change of the pattern counts the version up.
            if (x.style != y.style or x.seed != y.seed or p.version != q.version or p.sequencer != q.sequencer or p.silent != q.silent or p.steps != q.steps or p.meter != q.meter or p.swing != q.swing or p.count != q.count) return false;
            // Which ones are marked is no change.
            for (p.notes(), q.notes()) |m, n| {
                var twin = n;
                twin.marked = m.marked;
                if (!std.meta.eql(m, twin)) return false;
                if (m.expression.count != 0 and !std.mem.eql(@import("midi").Mpe.Point, m.expression.points(&p.gestures), n.expression.points(&q.gestures))) return false;
            }
            return p.curves.alike(&q.curves);
        },
    }
}
/// All but the lyrics.
fn same(x: *const State, s: *const Session) bool {
    if (!s.mix.same(x.mix) or !x.surface.same(&s.surface)) return false;
    if (x.tempo != s.engine.tempo.load(.monotonic) or !x.bounce.same(&s.bounce)) return false;
    if (x.modules.len != s.patch.modules.items.len or x.cables.len != s.patch.cables.items.len or x.reins.len != s.patch.reins.items.len or x.places.len != s.places.items.len or x.strips.len != s.strips.items.len or x.links.len != s.remote.links.items.len) return false;
    var i: usize = 0;
    for (x.modules, s.patch.modules.items) |e, m| {
        if (e.module != m or e.parent != m.parent or e.pad != m.pad or e.off != m.off.load(.monotonic) or !std.mem.eql(u8, e.skin.text(), m.skin.text()) or e.text != textOf(m) or !stands(e.draft, m)) return false;
        if (e.goal) |name| {
            if (!std.mem.eql(u8, name.text(), m.state.pigeon.name.text())) return false;
            const widget = m.state.pigeon.widget();
            if (e.widget) |saved| {
                if (!std.meta.eql(saved.*, widget)) return false;
            } else if (!widget.empty()) return false;
        }
        if (e.courier) |cfg| if (!std.meta.eql(cfg.*, m.state.courier.config)) return false;
        if (e.wave16) |snap| if (!std.meta.eql(snap.*, m.state.wave16.user.snapshot())) return false;
        for (0..m.params.len) |k| if (x.settings[i + k] != m.get(k)) return false;
        i += m.params.len;
    }
    for (x.cables, s.patch.cables.items) |a, b| if (!std.meta.eql(a, b)) return false;
    for (x.reins, s.patch.reins.items) |a, b| if (!std.meta.eql(a, b)) return false;
    for (x.places, s.places.items) |a, b| if (!std.meta.eql(a, b)) return false;
    for (x.links, s.remote.links.items) |*a, *b| if (!a.same(b)) return false;
    for (x.strips, x.clips, s.strips.items) |*a, *row, *b| {
        if (a.module != b.module or a.number != b.number or a.send != b.send or a.mode != b.mode or a.leader != b.leader or a.under != b.under or a.stem != b.stem or a.role != b.role or !std.meta.eql(a.roles, b.roles) or !std.mem.eql(u8, a.name.text(), b.name.text()) or !a.source.same(&b.source)) return false;
        for (row, b.clips) |p, entry| {
            const q = if (entry) |c| (if (c.recording()) null else c) else null;
            if ((p == null) != (q == null)) return false;
            if (p) |k| if (!alike(&k.slot, q.?, true)) return false;
        }
    }
    if (!std.meta.eql(x.loop, s.time.loop) or x.punch != s.time.punch or x.marks.len != s.time.marks.items.len or x.tempos.len != s.time.tempos.items.len) return false;
    if (x.lanes) |lanes| {
        if (!lanes.alike(&s.time.lanes)) return false;
    } else if (s.time.lanes.count != 0) return false;
    if (!s.time.set.same(x.sections)) return false;
    if (!x.meters.same(&s.time.meters)) return false;
    for (x.tempos, s.time.tempos.items) |a, b| if (!std.meta.eql(a, b)) return false;
    if (!std.meta.eql(x.scene_settings, s.scene_settings)) return false;
    if (!x.chords.same(&s.chords) or !x.tuning.same(&s.tuning)) return false;
    for (x.marks, s.time.marks.items) |*a, *b| if (a.at != b.at or !std.mem.eql(u8, a.name.text(), b.name.text())) return false;
    for (x.lines, s.strips.items) |line, *strip| {
        if (line.len != strip.line.items.len) return false;
        for (line, strip.line.items) |a, b| if (!std.meta.eql(a, b)) return false;
    }
    return true;
}
/// Back to before the last gesture. False if there is none.
pub fn undo(h: *History, s: *Session) !bool {
    Session.Hands.end(s);
    try h.mark(s);
    if (h.now == 0) return false;
    try h.restore(s, h.now - 1);
    return true;
}
pub fn redo(h: *History, s: *Session) !bool {
    Session.Hands.end(s);
    h.settle(s);
    try sketch(s);
    if (h.now + 1 >= h.states.items.len or !same(h.states.items[h.now], s)) return false;
    try h.restore(s, h.now + 1);
    return true;
}
/// To any of the states at once, counted from the oldest one. False if it is there no
/// more, because something has changed in the meantime.
pub fn leap(h: *History, s: *Session, to: usize) !bool {
    Session.Hands.end(s);
    try h.mark(s);
    if (to >= h.states.items.len or to == h.now) return false;
    try h.restore(s, to);
    return true;
}
extern "c" fn time(to: ?*i64) i64;
fn restore(h: *History, s: *Session, to: usize) !void {
    const x = h.states.items[to];
    const Decks = @import("decks.zig");
    var fader: ?f32 = null;
    for (s.strips.items) |strip| if (strip.module.state == .tape and strip.module.state.tape.deck_number != null) {
        fader = Decks.cross(s);
        break;
    };
    const alloc = s.engine.alloc;
    for (&s.mix.scenes, x.mix) |*scene, saved| try scene.ensureTotalCapacity(alloc, saved.len);
    try s.patch.modules.ensureTotalCapacity(alloc, x.modules.len);
    try s.patch.cables.ensureTotalCapacity(alloc, x.cables.len);
    try s.patch.reins.ensureTotalCapacity(alloc, x.reins.len);
    try s.places.ensureTotalCapacity(alloc, x.places.len);
    try s.strips.ensureTotalCapacity(alloc, x.strips.len);
    try s.remote.links.ensureTotalCapacity(alloc, x.links.len);
    // Clips that differ get new places in memory, the others stay.
    var fresh: std.ArrayList(*Session.Slot) = .empty;
    defer fresh.deinit(alloc);
    errdefer for (fresh.items) |c| alloc.destroy(c);
    for (x.clips, 0..) |row, i| for (row, 0..) |entry, scene| if (entry) |k| {
        if (i < s.strips.items.len) if (s.strips.items[i].clips[scene]) |c| if (alike(c, &k.slot, true)) continue;
        if (find(s, k.slot.id())) |c| if (alike(c, &k.slot, true)) continue;
        try fresh.ensureUnusedCapacity(alloc, 1);
        fresh.appendAssumeCapacity(try alloc.create(Session.Slot));
    };
    try s.time.marks.ensureTotalCapacity(alloc, x.marks.len);
    try s.lyrics.text.ensureTotalCapacity(alloc, x.lyrics.len);
    try s.time.tempos.ensureTotalCapacity(alloc, x.tempos.len);
    var lines: [Session.max_strips]Timeline.Line = @splat(.empty);
    errdefer for (&lines) |*l| Timeline.free(alloc, l);
    for (x.lines, lines[0..x.lines.len]) |from, *l| l.* = try Timeline.copied(alloc, from);
    for (x.modules) |e| if (e.text) |t| try e.module.state.protein.restore(t);
    for (x.modules) |e| if (e.draft) |d| if (patchOf(e.module)) |p| try p.revert(d);
    // Nothing can fail from here on, but for the plan at the end.
    Session.Mix.finish(s, false);
    for (&s.mix.scenes, x.mix) |*scene, saved| {
        scene.clearRetainingCapacity();
        scene.appendSliceAssumeCapacity(saved);
    }
    for (x.modules) |*e| {
        e.module.refs += 1;
        if (e.wave16) |snap| e.module.state.wave16.user.restore(snap.*);
        if (e.goal) |name| {
            e.module.state.pigeon.name = name.*;
            e.module.state.pigeon.setWidget(e.widget orelse &.{});
        }
        if (e.courier) |cfg| {
            const c = e.module.state.courier;
            if (s.patch.find(e.module.id) != e.module) c.arm(false);
            // Only validated assignments enter history. A knob undo can leave the port live.
            if (!std.meta.eql(c.config, cfg.*)) c.configure(cfg.*) catch unreachable;
        }
    }
    for (s.patch.modules.items) |m| {
        // A removed device can still be held by a plan or by a later undo state.
        if (m.state == .plugin or (m.state == .courier and m.state.courier.armed())) {
            for (x.modules) |e| {
                if (e.module == m) break;
            } else if (m.state == .plugin) m.state.plugin.dismissEditor() else m.state.courier.arm(false);
        }
        m.release();
    }
    s.patch.modules.clearRetainingCapacity();
    var i: usize = 0;
    for (x.modules) |e| {
        const m = e.module;
        m.parent = e.parent;
        m.pad = e.pad;
        m.off.store(e.off, .monotonic);
        m.skin = e.skin;
        for (0..m.params.len) |k| if (m.get(k) != x.settings[i + k]) {
            m.set(k, x.settings[i + k]);
            // Whoever turned it did not do so any more.
            m.yield(k);
        };
        i += m.params.len;
        s.patch.modules.appendAssumeCapacity(m);
    }
    s.patch.reindex(0);
    s.patch.cables.clearRetainingCapacity();
    s.patch.cables.appendSliceAssumeCapacity(x.cables);
    s.patch.reins.clearRetainingCapacity();
    s.patch.reins.appendSliceAssumeCapacity(x.reins);
    s.places.clearRetainingCapacity();
    s.places.appendSliceAssumeCapacity(x.places);
    var old: [Session.max_strips]Session.Strip = undefined;
    const had = s.strips.items.len;
    @memcpy(old[0..had], s.strips.items);
    s.strips.clearRetainingCapacity();
    var used = std.StaticBitSet(Session.max_strips * Session.scenes).empty;
    var n: usize = 0;
    for (x.strips, x.clips, lines[0..x.lines.len], 0..) |*from, *row, *line, here| {
        var strip = from.*;
        strip.line = line.*;
        line.* = .empty;
        // Unless the whole song comes back.
        if (x.out == s.out or strip.launched != null and row[strip.launched.?] == null) strip.launched = null;
        const before: ?*const Session.Strip = for (old[0..had]) |*o| {
            if (o.module == strip.module) break o;
        } else null;
        if (before == null and strip.module.state == .tape and strip.module.state.tape.deck_number != null) {
            // Undo can bring a deck back long after it was removed. Its old
            // play state, headphone send and crossfader must not take over.
            const deck = &strip.module.state.tape.deck;
            deck.send(.{ .play = false });
            var settings = deck.settings;
            settings.cue = false;
            settings.cross = fader orelse settings.cross;
            fader = settings.cross;
            deck.set(settings);
        }
        const played: u32 = if (before) |b| if (b.launched) |l| b.clips[l].?.id() else 0 else 0;
        for (&strip.clips, row, 0..) |*to_place, entry, scene| {
            const k = entry orelse continue;
            to_place.* = blk: {
                if (here < had) if (old[here].clips[scene]) |slot| if (alike(slot, &k.slot, true)) {
                    used.set(here * Session.scenes + scene);
                    break :blk slot;
                };
                for (old[0..had], 0..) |*o, a| for (o.clips, 0..) |c, b| if (c) |slot| if (alike(slot, &k.slot, true)) {
                    used.set(a * Session.scenes + b);
                    break :blk slot;
                };
                const slot = fresh.items[n];
                n += 1;
                slot.* = k.slot;
                switch (slot.body) {
                    // Playback has to see that it is another one.
                    .notes => |*c| c.clip.version = newer(old[0..had], k.slot.id(), c.clip.version),
                    .sound => |*c| {
                        // Unless only its takes are chosen in another way. Then it
                        // finds out by itself what has changed.
                        if (current(old[0..had], c.id) != c.version) c.version = newer(old[0..had], c.id, c.version);
                        c.comp.hold();
                    },
                }
                break :blk slot;
            };
            if (played != 0 and k.slot.id() == played) strip.launched = scene;
        }
        strip.armed = false;
        strip.away = false;
        for (old[0..had], 0..) |*o, a| if (o.module == strip.module) {
            strip.armed = o.armed;
            strip.keys = o.keys;
            strip.away = o.away;
            strip.folded = o.folded;
            // What is recorded goes on, if its place is free.
            for (o.clips, &strip.clips, 0..) |c, *place, b| if (c) |slot| if (slot.recording() and place.* == null) {
                used.set(a * Session.scenes + b);
                place.* = slot;
                if (o.launched == b) strip.launched = b;
            };
        };
        s.strips.appendAssumeCapacity(strip);
    }
    for (old[0..had], 0..) |*o, a| {
        Timeline.free(alloc, &o.line);
        for (o.clips, 0..) |c, b| if (c) |slot| {
            if (!used.isSet(a * Session.scenes + b)) s.discard(slot);
        };
    }
    s.time.loop = x.loop;
    s.time.punch = x.punch;
    s.time.marks.clearRetainingCapacity();
    s.time.marks.appendSliceAssumeCapacity(x.marks);
    s.time.set.restore(x.sections);
    s.time.meters = x.meters;
    s.time.lanes = if (x.lanes) |lanes| lanes.* else .{};
    Timeline.publishLanes(s);
    s.time.tempos.clearRetainingCapacity();
    s.time.tempos.appendSliceAssumeCapacity(x.tempos);
    s.chords = x.chords;
    s.tuning = x.tuning;
    s.scene_settings = x.scene_settings;
    // There is room for it already.
    s.lyrics.text.clearRetainingCapacity();
    s.lyrics.text.appendSliceAssumeCapacity(x.lyrics);
    s.lyrics.burst = 0;
    Timeline.tell(s);
    if (x.out != s.out) {
        Session.succeed(s.strips.items, old[0..had], true);
        s.snap = x.snap;
        s.out = x.out;
    }
    s.remote.links.clearRetainingCapacity();
    for (x.links) |*l| s.remote.links.appendAssumeCapacity(l.fresh());
    s.surface = x.surface;
    s.bounce = x.bounce;
    // Only a step that changed the tempo sets it. Any other one leaves alone what a
    // launched row still waits to bring at the next bar.
    if (x.tempo != h.states.items[h.now].tempo) {
        s.engine.tempo.store(x.tempo, .monotonic);
        s.engine.forgetRows();
    }
    s.open = .{ .strip = Session.Groups.shown(s, @min(s.open.strip, s.strips.items.len - 1)), .scene = s.open.scene };
    h.now = to;
    h.count += 1;
    for (0..s.strips.items.len) |k| {
        Timeline.settle(s, k);
        s.lead(k);
    }
    Timeline.freshen(s);
    s.attend();
    // The versions are newer than in the state. It takes over what is there now.
    for (x.clips, s.strips.items) |*row, *strip| for (row, strip.clips) |entry, c| if (entry) |k| switch (k.slot.body) {
        .notes => |*y| y.clip.version = c.?.body.notes.clip.version,
        .sound => |*y| y.version = c.?.body.sound.version,
    };
    // They are in the grid by now, whatever happens.
    fresh.clearRetainingCapacity();
    s.chill();
    _ = Session.Pigeons.tend(s);
    try s.engine.publish(&s.patch);
}
fn find(s: *const Session, id: u32) ?*Session.Slot {
    for (s.strips.items) |*x| for (x.clips) |c| if (c) |slot| {
        if (slot.id() == id) return slot;
    };
    return null;
}
fn current(old: []const Session.Strip, id: u32) ?u32 {
    for (old) |*o| for (o.clips) |c| if (c) |slot| if (slot.id() == id) return switch (slot.body) {
        .notes => |*n| n.clip.version,
        .sound => |*n| n.version,
    };
    return null;
}
fn newer(old: []const Session.Strip, id: u32, version: u32) u32 {
    return @max(version, current(old, id) orelse 0) + 1;
}
