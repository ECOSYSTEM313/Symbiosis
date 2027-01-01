//! What somebody did from one state of the undo history to the next, in a few words. It
//! is worked out right after the gesture, while the song is still as that has left it.
const std = @import("std");
const Session = @import("session.zig");
const History = @import("history.zig");
const Module = @import("../rack/module.zig");
const Label = @import("../rack/label.zig");
const State = History.State;
const Alloc = std.mem.Allocator;

/// The first change that counts, and how many others came with it.
const Work = struct {
    a: Alloc,
    s: *const Session,
    old: *const State,
    new: *const State,
    text: []const u8 = "",
    more: usize = 0,

    fn say(x: *Work, comptime f: []const u8, args: anytype) !void {
        if (x.text.len > 0) {
            x.more += 1;
            return;
        }
        x.text = try std.fmt.allocPrint(x.a, f, args);
    }
    /// What a track is called. One that is gone has only its own name.
    fn track(x: *Work, t: *const Session.Strip) ![]const u8 {
        var buf: [Label.room + 8]u8 = undefined;
        for (x.s.strips.items, 0..) |*now, i| if (now.module == t.module) return x.a.dupe(u8, x.s.title(i, &buf));
        if (t.name.len > 0) return x.a.dupe(u8, t.name.text());
        return "a track";
    }
    fn owner(x: *Work, state: *const State, m: *const Module) ?*const Session.Strip {
        const id = if (m.parent != 0) m.parent else m.id;
        const place = for (state.places) |p| {
            if (p.id == id) break p.owner;
        } else 0;
        _ = x;
        return for (state.strips) |*t| {
            if (t.module == m or t.channel == m or place != 0 and t.module.id == place) break t;
        } else null;
    }
    /// "Bass", or "Banyan on Bass" for a device.
    fn device(x: *Work, state: *const State, m: *const Module) ![]const u8 {
        const t = x.owner(state, m) orelse return if (m.kind == .out) "the master" else x.a.dupe(u8, m.title());
        if (t.module == m or t.channel == m) return x.track(t);
        return std.fmt.allocPrint(x.a, "{s} on {s}", .{ m.title(), try x.track(t) });
    }

    fn tracks(x: *Work) !void {
        for (x.new.strips) |*t| if (stripOf(x.old, t.module) == null) try x.say("New track {s}", .{try x.track(t)});
        for (x.old.strips) |*t| if (stripOf(x.new, t.module) == null) try x.say("Removed {s}", .{try x.track(t)});
    }
    /// Those that come and go with a track are not told by themselves.
    fn devices(x: *Work) !void {
        var came: ?*const Module = null;
        var went: ?*const Module = null;
        var many: usize = 0;
        for (x.new.modules) |*e| if (entryOf(x.old, e.module) == null and x.counts(x.new, x.old, e)) {
            came = came orelse e.module;
            many += 1;
        };
        for (x.old.modules) |*e| if (entryOf(x.new, e.module) == null and x.counts(x.old, x.new, e)) {
            went = went orelse e.module;
            many += 1;
        };
        if (came != null and went != null and many == 2) {
            if (came.?.kind == went.?.kind) return x.say("Changed {s}", .{try x.device(x.new, came.?)});
            return x.say("{s} instead of {s}", .{ try x.device(x.new, came.?), try x.a.dupe(u8, went.?.title()) });
        }
        if (came) |m| try x.say("New {s}", .{try x.device(x.new, m)});
        if (went) |m| try x.say("Removed {s}", .{try x.device(x.old, m)});
        if (many > 1) x.more += many - @intFromBool(came != null) - @intFromBool(went != null);
    }
    fn counts(x: *Work, here: *const State, there: *const State, e: *const History.Entry) bool {
        if (e.module.kind == .channel or e.module.kind == .track or e.module.kind == .tape) return false;
        const t = x.owner(here, e.module) orelse return true;
        return stripOf(there, t.module) != null;
    }
    fn clips(x: *Work) !void {
        const Spot = struct { t: *const Session.Strip, scene: usize, k: *const History.Kept };
        var came: ?Spot = null;
        var went: ?Spot = null;
        var many: usize = 0;
        for (x.new.strips, x.new.clips) |*t, *row| {
            const j = stripOf(x.old, t.module) orelse continue;
            for (row, x.old.clips[j], 0..) |now, was, scene| {
                if (now == was) continue;
                if (now != null and was != null and now.?.slot.id() == was.?.slot.id()) {
                    try x.clip(t, scene, &was.?.slot, &now.?.slot);
                    continue;
                }
                many += 1;
                if (now) |k| came = came orelse .{ .t = t, .scene = scene, .k = k };
                if (was) |k| went = went orelse .{ .t = t, .scene = scene, .k = k };
            }
        }
        if (many == 0) return;
        const had = x.text.len > 0;
        if (came != null and went != null and came.?.k.slot.id() == went.?.k.slot.id())
            try x.say("Moved a clip to {d} of {s}", .{ came.?.scene + 1, try x.track(came.?.t) })
        else if (came) |c|
            try x.say("New clip {d} of {s}", .{ c.scene + 1, try x.track(c.t) })
        else if (went) |c|
            try x.say("Removed clip {d} of {s}", .{ c.scene + 1, try x.track(c.t) });
        if (!had and !(many == 2 and came != null and went != null)) x.more += many - 1;
    }
    fn clip(x: *Work, t: *const Session.Strip, scene: usize, old: *const Session.Slot, new: *const Session.Slot) !void {
        const where = try std.fmt.allocPrint(x.a, "clip {d} of {s}", .{ scene + 1, try x.track(t) });
        if (!std.mem.eql(u8, old.name.text(), new.name.text())) return x.say("Name of {s}", .{where});
        try x.inside(where, old, new);
    }
    /// What has changed in a clip, on the grid or on the timeline.
    fn inside(x: *Work, where: []const u8, old: *const Session.Slot, new: *const Session.Slot) !void {
        if (old.steps() != new.steps()) return x.say("Length of {s}", .{where});
        if (std.meta.activeTag(old.body) != std.meta.activeTag(new.body)) return x.say("Changed {s}", .{where});
        switch (new.body) {
            .notes => |*n| {
                const p = &old.body.notes.clip;
                const q = &n.clip;
                if (q.count > p.count) return x.say("{d} new note{s} in {s}", .{ q.count - p.count, if (q.count - p.count == 1) "" else "s", where });
                if (q.count < p.count) return x.say("{d} note{s} less in {s}", .{ p.count - q.count, if (p.count - q.count == 1) "" else "s", where });
                if (!p.curves.alike(&q.curves)) return x.say("Automation in {s}", .{where});
                try x.say("Notes in {s}", .{where});
            },
            .sound => |*n| {
                const p = &old.body.sound;
                if (p.comp.count != n.comp.count) return x.say("Takes of {s}", .{where});
                if (!p.curves.alike(&n.curves)) return x.say("Automation in {s}", .{where});
                try x.say("Sound of {s}", .{where});
            },
        }
    }
    fn timeline(x: *Work) !void {
        for (x.new.strips, x.new.lines) |*t, line| {
            const was = x.old.lines[stripOf(x.old, t.module) orelse continue];
            if (line.len == was.len) {
                const odd = for (line, was, 0..) |*b, *a, i| {
                    if (!std.meta.eql(a.*, b.*)) break i;
                } else continue;
                const a = &was[odd];
                const b = &line[odd];
                const name = try x.track(t);
                if (a.id == b.id and a.at == b.at and a.long == b.long and a.from == b.from and a.leaf != b.leaf)
                    try x.inside(try std.fmt.allocPrint(x.a, "a clip on the timeline of {s}", .{name}), &a.leaf.slot, &b.leaf.slot)
                else if (a.long == b.long and a.at != b.at)
                    try x.say("Moved a clip on the timeline of {s}", .{name})
                else if (a.long != b.long or a.from != b.from)
                    try x.say("Cut a clip on the timeline of {s}", .{name})
                else
                    try x.say("Fades on the timeline of {s}", .{name});
                continue;
            }
            const n = @max(line.len, was.len) - @min(line.len, was.len);
            try x.say("{d} clip{s} {s} on the timeline of {s}", .{ n, if (n == 1) "" else "s", if (line.len > was.len) "more" else "less", try x.track(t) });
        }
    }
    fn settings(x: *Work) !void {
        const starts = try x.a.alloc(usize, x.old.modules.len);
        var n: usize = 0;
        for (x.old.modules, starts) |*e, *to| {
            to.* = n;
            n += e.module.params.len;
        }
        var i: usize = 0;
        for (x.new.modules) |*e| {
            const values = x.new.settings[i..][0..e.module.params.len];
            i += values.len;
            const k = entryOf(x.old, e.module) orelse continue;
            const o = &x.old.modules[k];
            if (o.wave16 != null and e.wave16 != null and !std.meta.eql(o.wave16.?.*, e.wave16.?.*)) try x.say("Wavetables of {s}", .{try x.device(x.new, e.module)});
            if (o.off != e.off) try x.say("Switched {s} {s}", .{ if (e.off) "off" else "on", try x.device(x.new, e.module) });
            if (o.text != e.text or o.draft != e.draft and o.draft != null and e.draft != null and !(o.draft.?.linked and e.draft.?.linked)) try x.say("Changed what is in {s}", .{try x.device(x.new, e.module)});
            if (o.goal != null and e.goal != null and !std.mem.eql(u8, o.goal.?.text(), e.goal.?.text()) or o.courier != null and e.courier != null and !std.meta.eql(o.courier.?.*, e.courier.?.*)) try x.say("MIDI output of {s}", .{try x.device(x.new, e.module)});
            if (o.parent != e.parent or o.pad != e.pad) try x.say("Moved {s}", .{try x.a.dupe(u8, e.module.title())});
            var many: usize = 0;
            var one: usize = 0;
            for (values, x.old.settings[starts[k]..][0..values.len], 0..) |now, was, j| if (now != was) {
                if (many == 0) one = j;
                many += 1;
            };
            if (many == 0) continue;
            const where = try x.device(x.new, e.module);
            if (many > 1) try x.say("{d} settings of {s}", .{ many, where }) else try x.say("{s} of {s}", .{ nameOf(e.module, one), where });
        }
    }
    fn strips(x: *Work) !void {
        for (x.new.strips, 0..) |*t, i| {
            const j = stripOf(x.old, t.module) orelse continue;
            const o = &x.old.strips[j];
            if (!std.mem.eql(u8, o.name.text(), t.name.text())) try x.say("Name of {s}", .{try x.track(t)});
            if (o.under != t.under) try x.say("{s} {s}", .{ if (t.under != 0) "Froze" else "Thawed", try x.track(t) });
            if (o.leader != t.leader) try x.say("Group of {s}", .{try x.track(t)});
            if (!o.source.same(&t.source)) try x.say("MIDI input of {s}", .{try x.track(t)});
            if (o.mode != t.mode) try x.say("Automation mode of {s}", .{try x.track(t)});
            if (o.role != t.role or !std.meta.eql(o.roles, t.roles)) try x.say("Chrono role of {s}", .{try x.track(t)});
            if (o.stem != t.stem) try x.say("Role of {s}", .{try x.track(t)});
            if (i != j and x.old.strips.len == x.new.strips.len) try x.say("Moved {s}", .{try x.track(t)});
        }
    }
    fn cables(x: *Work) !void {
        const p = x.old.cables;
        const q = x.new.cables;
        if (p.len == q.len and for (p, q) |a, b| {
            if (!std.meta.eql(a, b)) break false;
        } else true) return;
        const all: []const @TypeOf(p[0]) = if (q.len >= p.len) q else p;
        const others = if (q.len >= p.len) p else q;
        const state = if (q.len >= p.len) x.new else x.old;
        for (all) |c| {
            const known = for (others) |o| {
                if (o.same(c)) break o;
            } else null;
            if (known) |o| if (q.len < p.len or std.meta.eql(o, c)) continue;
            const from = moduleOf(state, c.from) orelse continue;
            const to = moduleOf(state, c.to) orelse continue;
            if (known) |o| {
                if (o.muted != c.muted) return x.say("{s} cable from {s} to {s}", .{ if (c.muted) "Muted" else "Unmuted", from.title(), to.title() });
                return x.say("CV depth from {s} to {s} at {d}%", .{ from.title(), to.title(), c.depth });
            }
            return x.say("{s} from {s} to {s}", .{ if (q.len >= p.len) "Cable" else "Removed the cable", try x.a.dupe(u8, from.title()), try x.a.dupe(u8, to.title()) });
        }
        try x.say("Cables", .{});
    }
    fn rest(x: *Work) !void {
        const s = x.s;
        const p = x.old;
        const q = x.new;
        if (p.tempo != q.tempo) try x.say("Tempo {d:.2}", .{q.tempo});
        if (p.tempos.len != q.tempos.len or for (p.tempos, q.tempos) |a, b| {
            if (!std.meta.eql(a, b)) break true;
        } else false) try x.say("Tempo on the timeline", .{});
        if (!p.meters.same(&q.meters)) try x.say("Meter", .{});
        if (!std.meta.eql(p.loop, q.loop)) try x.say("Loop", .{});
        if (p.punch != q.punch) try x.say("Punch", .{});
        if (p.marks.len != q.marks.len or for (p.marks, q.marks) |*a, *b| {
            if (a.at != b.at or !std.mem.eql(u8, a.name.text(), b.name.text())) break true;
        } else false) try x.say("Marks on the timeline", .{});
        if (!s.time.set.same(p.sections)) try x.say("Set list", .{});
        if (if (p.lanes) |lanes| !lanes.alike(&s.time.lanes) else s.time.lanes.count != 0) try x.say("Song automation", .{});
        if (!std.meta.eql(p.scene_settings, q.scene_settings)) try x.say("Scene settings", .{});
        if (!p.chords.same(&q.chords)) try x.say("Chords", .{});
        if (!p.tuning.same(&q.tuning)) try x.say("Tuning", .{});
        if (!std.mem.eql(u8, p.lyrics, q.lyrics)) try x.say("Lyrics", .{});
        if (!s.mix.same(p.mix)) try x.say("Mix scenes", .{});
        if (p.reins.len != q.reins.len or for (p.reins, q.reins) |a, b| {
            if (!std.meta.eql(a, b)) break true;
        } else false) try x.say("Macros", .{});
        if (p.links.len != q.links.len or for (p.links, q.links) |*a, *b| {
            if (!a.same(b)) break true;
        } else false) try x.say("MIDI map", .{});
        if (!p.bounce.same(&q.bounce)) try x.say("Export settings", .{});
        for (q.modules) |*e| if (entryOf(p, e.module)) |i| if (!std.mem.eql(u8, p.modules[i].skin.text(), e.skin.text())) {
            if (e.skin.len > 0) try x.say("Skin {s}", .{e.skin.text()}) else try x.say("Skin taken off", .{});
        };
    }
};
fn stripOf(state: *const State, m: *const Module) ?usize {
    return for (state.strips, 0..) |*t, i| {
        if (t.module == m) break i;
    } else null;
}
fn entryOf(state: *const State, m: *const Module) ?usize {
    return for (state.modules, 0..) |*e, i| {
        if (e.module == m) break i;
    } else null;
}
fn moduleOf(state: *const State, id: u32) ?*const Module {
    return for (state.modules) |*e| {
        if (e.module.id == id) break e.module;
    } else null;
}
fn nameOf(m: *const Module, i: usize) []const u8 {
    return if (i < m.about.params.len) m.about.params[i].name else "A setting";
}

/// Everything belongs to the arena `a`. The session is as in the new state.
pub fn word(a: Alloc, old: *const State, new: *const State, s: *const Session) ![]const u8 {
    var scrap = std.heap.ArenaAllocator.init(s.engine.alloc);
    defer scrap.deinit();
    var x = Work{ .a = scrap.allocator(), .s = s, .old = old, .new = new };
    // What came first is what somebody did, and the rest follows from it.
    try x.tracks();
    try x.devices();
    try x.clips();
    try x.timeline();
    try x.strips();
    try x.settings();
    const alone = x.text.len == 0;
    // Whatever comes, goes or moves takes its cables along.
    if (alone) try x.cables();
    try x.rest();
    if (x.text.len == 0 and !old.surface.same(&new.surface)) return "Performance controls";
    if (x.text.len == 0) return "Order of the devices";
    return if (x.more == 0) a.dupe(u8, x.text) else std.fmt.allocPrint(a, "{s}, and {d} more", .{ x.text, x.more });
}
