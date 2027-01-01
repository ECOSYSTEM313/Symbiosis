//! A sixteen-step view of the open session clip. Both pitched and rhythm
//! tracks use literal MIDI notes, including when an external kit has no
//! equivalent native pad. Merely browsing a page never changes a clip.
const std = @import("std");
const Session = @import("session.zig");
const Track = @import("../rack/track.zig");
const Ui = @import("ui.zig");

pub const columns = 16;
pub const pages = Track.Clip.max_steps / columns;
const ticks = Track.ticks_per_step;

pub const State = struct {
    page: u8 = 0,
    pitch: u7 = 36,
    velocity: u7 = 100,
    /// Percent of a sixteenth. Values above 100 sustain across steps.
    gate: u8 = 90,

    fn first(state: State) u16 {
        return @as(u16, state.page) * columns;
    }
};

pub fn turn(state: *State, by: i32) void {
    state.page = @intCast(std.math.clamp(@as(i32, state.page) +| by, 0, pages - 1));
}

fn opened(s: *const Session) ?*const Track.Clip {
    if (s.time.front or s.strip().sort() != .midi) return null;
    return &(s.slot() orelse return null).clip;
}

/// A hit belongs to the step where it starts. Several hits can fall in a
/// single step. Display and toggle the earliest, leaving the rest in place.
pub fn cells(s: *const Session, state: State, lane: u2) [columns]u7 {
    var result: [columns]u7 = @splat(0);
    const c = opened(s) orelse return result;
    const base = state.first();
    for (c.notes()) |n| {
        const step = n.start / ticks;
        if (step >= c.steps or step >= base + columns) break;
        if (step < base or n.lane != lane or n.pitch != state.pitch) continue;
        const col = step - base;
        if (result[col] == 0) result[col] = n.velocity;
    }
    return result;
}

/// Returns true for a hit switched on, false for a hit removed. A shortened
/// clip retains its later notes. Extending it reveals those hits intact.
pub fn toggle(s: *Session, state: State, lane: u2, col: u8) !bool {
    if (col >= columns or state.page >= pages) return error.InvalidRange;
    if (s.time.front) return error.NeedsGrid;
    if (s.strip().sort() != .midi) return error.NeedsMidi;
    if (s.at(s.open) == null) try s.blankClip(s.open);
    const c = &(s.slot() orelse return error.NeedsMidi).clip;
    const step = state.first() + col;
    const hit = for (c.notes(), 0..) |n, i| {
        if (n.start / ticks > step) break null;
        if (n.start / ticks == step and n.lane == lane and n.pitch == state.pitch) break i;
    } else null;

    if (hit) |i| {
        if (step < c.steps) {
            c.count -= 1;
            std.mem.copyForwards(Track.Clip.Played, c.played[i..c.count], c.played[i + 1 .. c.count + 1]);
            s.commit();
            return false;
        }
    } else if (!c.add(.{
        .start = @as(u32, step) * ticks,
        .length = @max(1, (@as(u32, state.gate) * ticks + 50) / 100),
        .lane = lane,
        .pitch = state.pitch,
        .velocity = @max(1, state.velocity),
    })) return error.PassageFull;

    if (step >= c.steps) {
        c.steps = state.first() + columns;
        c.version +%= 1;
    }
    s.commit();
    return true;
}

/// Clip time is relative to its actual launch and can span many loops.
pub fn playhead(s: *const Session, state: State) ?u8 {
    const c = opened(s) orelse return null;
    const at = s.where() orelse return null;
    const tick: u32 = @intFromFloat(@mod(at, @as(f64, @floatFromInt(c.length()))));
    const step = tick / ticks;
    if (step / columns != state.page) return null;
    return @intCast(step % columns);
}

/// Use the piano roll's trial key so auditioning never records a note.
/// The widget drag releases it on mouse-up or focus loss without glissando.
pub fn preview(ui: *Ui, s: *Session, pitch: u7, velocity: u7) void {
    if (s.strip().sort() != .midi) return;
    // Do not use the last queue slot on a press that needs a release.
    const needed: usize = if (ui.roll.held == null) 2 else 3;
    if (s.engine.typed.free() < needed) return;
    Ui.notes.hold(ui, s, pitch, @max(1, velocity));
    ui.drag = .widget_preview;
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;

test "widget steps create a clip on demand, page without edits and retain exact drum pitches" {
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    s.show(.{ .strip = 0, .scene = 2 });
    var state = State{ .pitch = 61, .gate = 150, .velocity = 121 };
    turn(&state, 1);
    try equal(0, cells(s, state, 3)[15]);
    try expect(s.slot() == null);
    try expect(try toggle(s, state, 3, 15));
    const c = &s.slot().?.clip;
    try equal(32, c.steps);
    try expect(!c.sequencer);
    try equal(31 * ticks, c.notes()[0].start);
    try equal(3 * ticks / 2, c.notes()[0].length);
    try equal(61, c.notes()[0].pitch);
    try equal(121, cells(s, state, 3)[15]);
    try equal(0, cells(s, state, 0)[15]);
    state.pitch = 49;
    try equal(0, cells(s, state, 3)[15]);
    try expect(try toggle(s, state, 3, 15));
    try expect(try toggle(s, state, 0, 15));
    try expect(!try toggle(s, state, 3, 15));
    try equal(2, c.count);
    try equal(61, c.notes()[0].pitch);
    try equal(121, cells(s, state, 0)[15]);
    turn(&state, std.math.maxInt(i32));
    try equal(pages - 1, state.page);
    try equal(32, c.steps);
    try expect(try toggle(s, state, 0, 15));
    try equal(Track.Clip.max_steps, c.steps);
    try equal((Track.Clip.max_steps - 1) * ticks, c.notes()[2].start);
    turn(&state, std.math.minInt(i32));
    try equal(0, state.page);
}

test "widget steps preserve hidden notes, overlapping melodic voices and other pitches" {
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    try s.newClip(.{ .strip = 0, .scene = 2 });
    const c = &s.slot().?.clip;
    const state = State{ .pitch = 127, .velocity = 0, .gate = 0 };
    const chord = Track.Clip.Played{ .start = 11 * ticks, .pitch = 120, .velocity = 120, .length = 8 * ticks, .lane = 1, .repeats = 2, .chance = 70 };
    const later = Track.Clip.Played{ .start = 11 * ticks + 50, .pitch = 127, .velocity = 100, .length = ticks, .lane = 1, .voice = 2 };
    try expect(c.add(chord));
    try expect(try toggle(s, state, 1, 11));
    try expect(c.add(later));
    try equal(1, c.notes()[1].length);
    try equal(1, cells(s, state, 1)[11]);
    try expect(!try toggle(s, state, 1, 11));
    try equal(100, cells(s, state, 1)[11]);
    s.setLength(8);
    try equal(0, cells(s, state, 1)[11]);
    try expect(try toggle(s, state, 1, 11));
    try equal(16, c.steps);
    try equal(2, c.count);
    try std.testing.expectEqualDeep(chord, c.notes()[0]);
    try std.testing.expectEqualDeep(later, c.notes()[1]);
}

test "widget steps reject invalid targets without creating or extending clips" {
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    s.show(.{ .strip = 0, .scene = 2 });
    try std.testing.expectError(error.InvalidRange, toggle(s, .{}, 0, columns));
    try std.testing.expectError(error.InvalidRange, toggle(s, .{ .page = pages }, 0, 0));
    try expect(s.slot() == null);
    Session.Timeline.choose(s, 0);
    try std.testing.expectError(error.NeedsGrid, toggle(s, .{}, 0, 0));
    s.show(.{ .strip = 0, .scene = 2 });
    try expect(s.slot() == null);
    try s.newClip(s.open);
    const c = &s.slot().?.clip;
    const hit = Track.Clip.Played{ .start = 0, .pitch = 40, .velocity = 90, .length = ticks, .lane = 0 };
    @memset(&c.played, hit);
    c.count = c.played.len;
    try std.testing.expectError(error.PassageFull, toggle(s, .{ .page = 3 }, 0, 0));
    try equal(16, c.steps);
    try equal(c.played.len, c.count);
    s.show(.{ .strip = try s.addTrack(.audio), .scene = 2 });
    try std.testing.expectError(error.NeedsMidi, toggle(s, .{}, 0, 0));
    try expect(s.at(s.open) == null);
}

test "widget steps follow the launched clip through partial pages and loop boundaries" {
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    s.setLength(19);
    try expect(playhead(s, .{}) == null);
    const track = s.strip().module.state.track;
    track.current.store(s.slot().?.clip.id, .release);
    track.began.store(8 * ticks, .release);
    s.engine.clock.store(@bitCast(@as(f64, (8 + 19 + 18) * ticks + 10)), .monotonic);
    try expect(playhead(s, .{}) == null);
    try equal(2, playhead(s, .{ .page = 1 }).?);
    s.engine.clock.store(@bitCast(@as(f64, (8 + 2 * 19) * ticks)), .monotonic);
    try equal(0, playhead(s, .{}).?);
    try s.newClip(.{ .strip = 0, .scene = 2 });
    try expect(playhead(s, .{}) == null);
}

test "widget steps preview exact pitches, release on retap and mouse-up without writing" {
    const t = try @import("ui/tests.zig").Test.init();
    defer t.deinit();
    const s = t.s;
    s.show(.{ .strip = 0, .scene = 2 });
    s.pickLane(Track.drum_lane);
    preview(t.ui, s, 36, 84);
    t.ui.move(s, 200, 250);
    preview(t.ui, s, 61, 93);
    t.ui.up(s, 200, 250);
    try expect(t.ui.roll.held == null and s.slot() == null);
    for ([_]u7{ 36, 36, 61, 61 }, [_]u7{ 84, 0, 93, 0 }) |pitch, velocity| {
        const key = s.engine.typed.pop().?;
        try expect(key.trial);
        try equal(velocity != 0, key.on);
        try equal(pitch, key.pitch);
        try equal(velocity, key.velocity);
    }
    try expect(s.engine.typed.pop() == null);
    preview(t.ui, s, 48, 90);
    t.ui.empty(s);
    try expect(s.engine.typed.pop().?.on);
    try expect(!s.engine.typed.pop().?.on);
    try expect(t.ui.roll.held == null);
    while (s.engine.typed.free() > 1) try expect(s.engine.typed.push(.{ .time = 0 }));
    preview(t.ui, s, 41, 90);
    try expect(t.ui.roll.held == null);
    try equal(1, s.engine.typed.free());
}
