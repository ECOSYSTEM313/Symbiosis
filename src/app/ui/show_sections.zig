//! Read-only checks of the running order and its assigned backup tracks.
//! Called on request. All evidence comes from the current in-memory session.
const std = @import("std");
const Ui = @import("../ui.zig");
const Show = Ui.Show;
const Session = @import("../session.zig");
const Timeline = Session.Timeline;
const Cue = Timeline.SetList.Cue;
const Recorder = @import("../recorder.zig");

pub const Blocker = enum { recording, external_clock };

/// A temporary transport condition applies to every row, so report it once.
pub fn blocker(s: *const Session) ?Blocker {
    if (s.recording() or s.chronicle.on() or s.trail.on() or s.hands.writing()) return .recording;
    for (s.strips.items, 0..) |_, i| if (Recorder.running(s, i) != null) return .recording;
    if (s.engine.follow.load(.acquire)) return .external_clock;
    return null;
}

/// A CONTINUE launch has no stopping point. Loops and stops need an end
/// marker, a later section or enough material at the end of the timeline.
pub fn launchEnd(s: *const Session, item: *const Cue) ?i64 {
    if (item.at < 0 or item.at >= Timeline.longest) return null;
    if (item.transition == .through) return 0;
    const end = Show.end(s, item.at);
    return if (end - item.at >= Timeline.shortest) end else null;
}

pub const Issues = struct {
    count: usize = 0,
    /// Zero-based index in running order, independent of timeline order.
    first: ?usize = null,

    fn add(self: *Issues, row: usize) void {
        if (self.first == null) self.first = row;
        self.count += 1;
    }
};

pub const Report = struct {
    total: usize = 0,
    assigned: usize = 0,
    launch: Issues = .{},
    backup: Issues = .{},
    gaps: Issues = .{},
};

const Coverage = enum { ready, unavailable, gap };

pub fn inspect(s: *const Session) Report {
    const rows = s.time.set.all();
    var result = Report{ .total = rows.len };
    var coverage: [Timeline.SetList.most]Coverage = undefined;
    for (rows, 0..) |*row, n| {
        if (launchEnd(s, row) == null) result.launch.add(n);
        if (row.backup == 0) continue;
        result.assigned += 1;
        // Reprises can share both the backing track and the interval. Count
        // them separately without walking the same material again.
        coverage[n] = for (rows[0..n], 0..) |*earlier, i| {
            if (earlier.at == row.at and earlier.backup == row.backup) break coverage[i];
        } else check(s, row);
        switch (coverage[n]) {
            .ready => {},
            .unavailable => result.backup.add(n),
            .gap => result.gaps.add(n),
        }
    }
    return result;
}

/// Look for definite gaps in [start, section end), even for CONTINUE. The
/// live switch still checks the actual take at the moment of a request.
fn check(s: *const Session, item: *const Cue) Coverage {
    const i = Show.backupIndex(s, item) orelse return .unavailable;
    if (!Show.prepared(s, i, item.at)) return .unavailable;
    const end = Show.end(s, item.at);
    var at = item.at;
    var remaining: usize = @import("../../rack/comp.zig").most_parts;
    for (s.strips.items[i].line.items) |*block| {
        if (block.end() <= at) continue;
        if (block.at > at) return .gap;
        const to = @min(end, block.end());
        if (!Show.readyIn(s, block, at) or !Show.readyIn(s, block, to - 1)) return .gap;
        if (interiorGap(s, block, at, to, &remaining)) return .gap;
        at = to;
        if (at >= end) return .ready;
    }
    return .gap;
}

/// Check both sides of comp changes and loop wraps. Visit at most one
/// cycle per block and at most one full comp's worth of boundaries per
/// section. Long repeats, changing raw playback rates and silent PCM
/// still require listening. Never render audio or read a file here.
fn interiorGap(s: *const Session, block: *const Timeline.Block, from: i64, to: i64, remaining: *usize) bool {
    const clip = &block.leaf.slot.body.sound; // readyIn validated the slot and length.
    const length = clip.length();
    const limit = @min(to - 1, from + length);
    var at = from;
    while (at < limit and remaining.* > 0) {
        const offset = @mod(at - block.origin(), length);
        const part = clip.comp.partAt(if (clip.reverse) length - 1 - offset else offset);
        const section = clip.section(if (clip.reverse) clip.sections() - 1 - part else part);
        at += section.to - offset;
        if (at > limit) break;
        remaining.* -= 1;
        if (!Show.readyIn(s, block, at - 1) or !Show.readyIn(s, block, at)) return true;
    }
    return false;
}

const Test = @import("tests.zig").Test;
const hits = @import("../pins_tests.zig").hits;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

test "set list preflight permits continue without an ending but rejects malformed positions" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const set = &s.time.set;
    const row = try set.add(0, .from("Opening"));
    try equal(Report{ .total = 1 }, inspect(s));
    const invalid = Report{ .total = 1, .launch = .{ .count = 1, .first = row } };
    set.rows[row].transition = .stop;
    try equal(invalid, inspect(s));
    set.rows[row].transition = .loop;
    try equal(invalid, inspect(s));
    set.rows[row].transition = .through;
    set.rows[row].at = -1;
    try equal(invalid, inspect(s));
    Show.launch(t.ui, s, set.rows[row].id);
    try expect(!s.engine.playing.load(.acquire));
}

test "set list preflight separates invalid launches from transport blockers" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const set = &s.time.set;
    try equal(Report{}, inspect(s));
    try expect(blocker(s) == null);
    const first = try set.add(0, .from("Continue"));
    const short = try set.add(Timeline.bar, .from("Too short to loop"));
    set.rows[short].transition = .loop;
    _ = try set.add(Timeline.bar + Timeline.shortest - 1, .from("Second"));
    const stop = try set.add(2 * Timeline.bar, .from("Just long enough"));
    set.rows[stop].transition = .stop;
    _ = try set.add(2 * Timeline.bar + Timeline.shortest, .from("Third"));
    _ = try set.add(Timeline.longest, .from("Past the end"));
    try equal(0, launchEnd(s, &set.rows[first]).?);
    try equal(2 * Timeline.bar + Timeline.shortest, launchEnd(s, &set.rows[stop]).?);
    const report = Report{ .total = 6, .launch = .{ .count = 2, .first = short } };
    try equal(report, inspect(s));
    s.engine.follow.store(true, .release);
    try equal(Blocker.external_clock, blocker(s).?);
    s.capture = true;
    try equal(Blocker.recording, blocker(s).?);
    try equal(report, inspect(s));
    s.capture = false;
    s.engine.follow.store(false, .release);
}

test "set list preflight counts reprises, distinguishes missing assignments and checks contiguous blocks" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    s.engine.tempo.store(120, .monotonic);
    const i = try s.addTrack(.audio);
    const x = &s.strips.items[i];
    x.channel.set(2, 1);
    const slot = try s.soundSlot(.one(.{ .sound = try hits(&.{0}, 96000) }));
    defer s.discard(slot);
    _ = try Timeline.add(s, i, 0, slot, 960);
    _ = try Timeline.add(s, i, 1920, slot, 1920);
    const set = &s.time.set;
    _ = try set.add(0, .from("Optional"));
    const start = try set.add(0, .from("Opening"));
    set.rows[start].backup = x.module.id;
    const missing = try set.add(0, .from("Lost backup"));
    set.rows[missing].backup = Timeline.SetList.missing_backup;
    const reprise = try set.add(0, .from("Encore"));
    set.rows[reprise].backup = x.module.id;
    try equal(Report{
        .total = 4,
        .assigned = 3,
        .backup = .{ .count = 1, .first = missing },
        .gaps = .{ .count = 2, .first = start },
    }, inspect(s));
    try equal(1, x.channel.get(2));
    try equal(0, s.engine.backup.load(.acquire));
    try expect(!s.engine.playing.load(.acquire));
    _ = try Timeline.add(s, i, 960, slot, 960);
    try equal(Issues{}, inspect(s).gaps);
    x.channel.set(2, 0);
    try equal(Report{ .total = 4, .assigned = 3, .backup = .{ .count = 3, .first = start } }, inspect(s));
}

test "set list preflight finds missing interior takes in both directions up to the next marker" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    s.engine.tempo.store(120, .monotonic);
    const i = try s.addTrack(.audio);
    s.strips.items[i].channel.set(2, 1);
    const row = try s.time.set.add(0, .from("Opening"));
    s.time.set.rows[row].backup = s.strips.items[i].module.id;
    const slot = try s.soundSlot(.one(.{ .sound = try hits(&.{0}, 96000) }));
    defer s.discard(slot);
    const clip = &slot.body.sound;
    const Sound = @import("../../rack/recording.zig");
    const missing = try clip.comp.add(.{ .sound = try Sound.missing(std.testing.allocator, "/missing.wav") });
    try clip.comp.put(960, 1920, missing);
    clip.comp.chosen = missing;
    for ([_]bool{ false, true }) |reverse| {
        clip.reverse = reverse;
        _ = try Timeline.add(s, i, 0, slot, null);
        try expect(Show.ready(s, i, 0));
        try expect(Show.ready(s, i, Timeline.bar - 1));
        try equal(Issues{ .count = 1, .first = row }, inspect(s).gaps);
    }
    _ = try Timeline.mark(s, 1920, .from("Next"));
    try equal(Report{ .total = 1, .assigned = 1 }, inspect(s));
}

test "set list preflight probes a loop wrap when both ends of a long block are playable" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    s.engine.tempo.store(120, .monotonic);
    const i = try s.addTrack(.audio);
    s.strips.items[i].channel.set(2, 1);
    const row = try s.time.set.add(0, .from("Long loop"));
    s.time.set.rows[row].backup = s.strips.items[i].module.id;
    const slot = try s.soundSlot(.one(.{ .sound = try hits(&.{0}, 48000) }));
    defer s.discard(slot);
    const end = Timeline.longest - Timeline.bar + 480;
    _ = try Timeline.add(s, i, 0, slot, end);
    try expect(Show.ready(s, i, 0));
    try expect(Show.ready(s, i, end - 1));
    try equal(Issues{ .count = 1, .first = row }, inspect(s).gaps);
}
