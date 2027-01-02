//! Sixteen pads for the selected clip. The piano roll, tracker and DRUM
//! CANYON all see these same notes. Only navigation belongs to the surface.
const std = @import("std");
const Session = @import("../app/session.zig");
const Label = @import("../rack/label.zig");
const Drum = @import("../rack/drum.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Steps = @This();
const ticks = Track.ticks_per_step;
const width = 16;

pub const Action = union(enum) { step: u4, page: i8, lane: i8, sequence };
pub const View = struct {
    /// Manual onsets, independent of the clip's built-in sequencer.
    bits: u16 = 0,
    valid: u16 = 0,
    enabled: bool = false,
    cursor: ?u4 = null,
    page: usize = 0,
    pages: usize = 0,
    /// Pitch row in the active keyboard lane, or pad for a drum kit.
    lane: usize = 0,
    lanes: usize = 0,
    name: Label = .{},
};

clip: ?u32 = null,
keys: u2 = 0,
kit: ?u32 = null,
page: usize = 0,
lane: usize = 0,

fn row(kit: ?*const Module, pitch: u7) ?usize {
    const m = kit orelse return pitch;
    if (m.kind == .drums) return Drum.padFor(m, pitch);
    if (pitch < Drum.first_key or pitch - Drum.first_key >= Session.padCount(m)) return null;
    return pitch - Drum.first_key;
}

fn title(p: *const Steps, s: *const Session, alias: bool) Label {
    var buf: [Label.room + 24]u8 = undefined;
    if (p.kit) |id| {
        var voice: [48]u8 = undefined;
        if (s.patch.find(id)) |m| if (m.kind == .pigeon)
            return .from(std.fmt.bufPrint(&buf, "Pad {d} {s}", .{ p.lane + 1, Session.externalPadName(m, p.lane, &voice) }) catch "Pad");
        const sound = if (alias) "Load sound (GM alias)" else if (s.patch.onPad(id, @intCast(p.lane))) |m| Drum.padTitle(m, &voice) else "Empty";
        return .from(std.fmt.bufPrint(&buf, "Pad {d} {s}", .{ p.lane + 1, sound }) catch "Pad");
    }
    const names = [_][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
    return .from(std.fmt.bufPrint(&buf, "{s}{d}", .{ names[p.lane % 12], @as(i32, @intCast(p.lane / 12)) - 1 }) catch "");
}

pub fn view(p: *Steps, s: *const Session) View {
    const empty = View{ .name = .from("Choose MIDI clip") };
    if (s.open.strip >= s.strips.items.len or s.open.scene >= Session.scenes or s.strip().sort() != .midi) return empty;
    if (s.strip().under != 0) return .{ .name = .from("Frozen") };
    const c = &(s.slot() orelse return empty).clip;
    if (c.steps == 0) return empty;
    if (s.recording()) return .{ .name = .from("Recording") };

    const m = s.drumPads();
    const kit = if (m) |drums| drums.id else null;
    const lanes: usize = if (m) |receiver| Session.padCount(receiver) else 128;
    if (c.id != p.clip or kit != p.kit or s.lane() != p.keys or p.lane >= lanes) {
        p.* = .{ .clip = c.id, .keys = @intCast(s.lane()), .kit = kit, .lane = if (kit != null) 0 else 60 };
        for (c.notes()) |*n| if (n.lane == p.keys and n.start < c.length()) {
            p.lane = row(m, n.pitch) orelse continue;
            p.page = n.start / (width * ticks);
            break;
        };
    }
    const pages = (c.steps - 1) / width + 1;
    p.page = @min(p.page, pages - 1);
    const alias = m != null and row(m, Drum.keyOf(@intCast(p.lane))) != p.lane;
    var v = View{
        .enabled = c.sequencer,
        .page = p.page,
        .pages = pages,
        .lane = p.lane,
        .lanes = lanes,
        .name = p.title(s, alias),
    };
    if (alias) return v;
    const start = p.page * width;
    const end = @min(c.steps, start + width);
    for (c.notes()) |*n| {
        const step = n.start / ticks;
        if (step >= end) break;
        if (step >= start and n.lane == p.keys and row(m, n.pitch) == p.lane) v.bits |= @as(u16, 1) << @intCast(step - start);
    }
    // At capacity, existing hits can still be removed.
    v.valid = if (c.count == c.played.len) v.bits else @as(u16, 0xffff) >> @intCast(width - (end - start));
    if (s.where()) |elapsed| {
        const step: usize = @intFromFloat(@mod(elapsed, @as(f64, @floatFromInt(c.length()))) / ticks);
        if (step >= start and step < end) v.cursor = @intCast(step - start);
    }
    return v;
}

fn move(current: usize, by: i8, count: usize) usize {
    return @intCast(std.math.clamp(@as(i32, @intCast(current)) + by, 0, @as(i32, @intCast(count - 1))));
}

pub fn press(p: *Steps, s: *Session, a: Action) void {
    const v = p.view(s);
    if (v.lanes == 0) return;
    switch (a) {
        .sequence => s.toggleSequencer(),
        .lane => |by| p.lane = move(v.lane, by, v.lanes),
        .page => |by| p.page = move(v.page, by, v.pages),
        .step => |index| {
            if (v.valid >> index & 1 == 0) return;
            const c = &s.slot().?.clip;
            const step = v.page * width + index;
            const m = if (p.kit) |id| s.patch.find(id) orelse return else null;
            // Erase a single onset, preserving other pitches, overlapping
            // voices, expressive data, and notes held across the boundary.
            for (c.notes(), 0..) |*n, i| {
                if (n.start / ticks != step or n.lane != p.keys or row(m, n.pitch) != v.lane) continue;
                std.mem.copyForwards(Track.Clip.Played, c.played[i .. c.count - 1], c.played[i + 1 .. c.count]);
                c.count -= 1;
                break;
            } else if (!c.add(.{
                .start = @intCast(step * ticks),
                .length = ticks,
                .pitch = if (p.kit != null) Drum.keyOf(v.lane) else @intCast(v.lane),
                .velocity = 100,
                .lane = p.keys,
            })) return;
            s.commit();
        },
    }
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;

test "performance steps share selected clip notes, last page and active playhead" {
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    var p = Steps{};
    s.pickLane(0);
    s.setLength(19);
    const c = &s.slot().?.clip;
    const first = p.view(s);
    try equal(0xffff, first.valid);
    try equal(60, first.lane);
    try equal(2, first.pages);
    try equal(null, first.cursor);
    p.press(s, .sequence);
    try expect(!p.view(s).enabled);
    p.press(s, .{ .page = 1 });
    try equal(7, p.view(s).valid);
    p.press(s, .{ .step = 3 });
    try equal(0, c.count);
    p.press(s, .{ .step = 2 });
    try equal(4, p.view(s).bits);
    try equal(18 * ticks, c.notes()[0].start);
    p.press(s, .{ .page = -1 });
    p.press(s, .{ .lane = 1 });
    p.press(s, .{ .step = 0 });
    try equal(1, p.view(s).bits);
    try equal(61, c.notes()[0].pitch);
    try equal(60, c.notes()[1].pitch);
    s.engine.perform(true);
    var out: [64]@import("../rack/signal.zig").Pair = undefined;
    s.engine.render(&out);
    try equal(0, p.view(s).cursor.?);
    p.press(s, .{ .page = 1 });
    try equal(null, p.view(s).cursor);
    s.setLength(8);
    try equal(0, p.view(s).page);
    try equal(255, p.view(s).valid);
    try equal(2, c.count);
}

test "performance steps follow drum pad aliases and leave other voices intact" {
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    var p = Steps{};
    s.pickLane(Track.drum_lane);
    const c = &s.slot().?.clip;
    const chord = Track.Clip.Played{ .lane = 0, .pitch = 36, .start = 0, .length = 320, .velocity = 88, .marked = true };
    try expect(c.add(chord));
    try expect(c.add(.{ .lane = Track.drum_lane, .pitch = 35, .start = 4, .length = 47, .velocity = 91 }));
    try equal(Drum.pads, p.view(s).lanes);
    try equal(1, p.view(s).bits);
    p.press(s, .{ .step = 0 });
    try equal(1, c.count);
    try equal(chord, c.notes()[0]);
    p.press(s, .{ .lane = 127 });
    p.press(s, .{ .step = 1 });
    try equal(Drum.keyOf(Drum.pads - 1), c.notes()[1].pitch);
    try equal(Track.drum_lane, c.notes()[1].lane);
}

test "performance steps keep external SH-4d notes literal and ignore unrelated pitches" {
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    const track = try s.prepareTrack(.midi);
    const page = try s.put(.courier, 1, track.strip.module.id);
    const receiver = try s.put(.pigeon, 1, track.strip.module.id);
    receiver.set(7, 1);
    receiver.state.pigeon.name = .from("SH-4d");
    receiver.state.pigeon.widget_pads[0] = .from("Low kick");
    try s.patch.connect(track.strip.module, Track.all, page, 0);
    try s.patch.connect(page, Track.first_lane + Track.drum_lane, receiver, 0);
    try s.patch.connect(receiver, 0, track.strip.channel, 0);
    const i = try s.finishTrack(track);
    try s.newClip(.{ .strip = i, .scene = 0 });
    const c = &s.slot().?.clip;
    var p = Steps{};
    try equal(Track.drum_lane, s.lane());
    try expect(c.add(.{ .lane = Track.drum_lane, .pitch = 35, .start = 0, .length = 100, .velocity = 100 }));
    try expect(c.add(.{ .lane = Track.drum_lane, .pitch = 62, .start = 0, .length = 100, .velocity = 100 }));
    try equal(26, p.view(s).lanes);
    try equal(0, p.view(s).bits);
    try std.testing.expectEqualStrings("Pad 1 Low kick", p.view(s).name.text());
    p.press(s, .{ .step = 0 });
    try equal(36, c.notes()[2].pitch);
    p.press(s, .{ .step = 0 });
    p.press(s, .{ .lane = 127 });
    try std.testing.expectEqualStrings("Pad 26 R26 C#4", p.view(s).name.text());
    p.press(s, .{ .step = 1 });
    try equal(2, p.view(s).bits);
    try equal(61, c.notes()[2].pitch);
    try equal(Track.drum_lane, c.notes()[2].lane);
    p.press(s, .{ .step = 1 });
    try equal(2, c.count);
    try equal(35, c.notes()[0].pitch);
    try equal(62, c.notes()[1].pitch);
    // A melodic receiver on the same port must keep the pitch keyboard.
    const tone = try s.prepareTrack(.midi);
    const second = try s.put(.pigeon, 2, tone.strip.module.id);
    second.state.pigeon.name = receiver.state.pigeon.name;
    try s.patch.connect(tone.strip.module, Track.all, second, 0);
    try s.patch.connect(second, 0, tone.strip.channel, 0);
    const j = try s.finishTrack(tone);
    try s.newClip(.{ .strip = j, .scene = 0 });
    try equal(null, s.externalDrums(j));
    try equal(128, p.view(s).lanes);
    try equal(60, p.view(s).lane);
}

test "performance steps guard absent, recording, frozen, full and non-MIDI clips" {
    const s = try Session.blank(std.testing.allocator, 48000);
    defer s.destroy();
    var p = Steps{};
    try equal(0, p.view(s).valid);
    s.out = try s.put(.out, 0, 0);
    const i = try s.addTrack(.midi);
    p.press(s, .{ .step = 0 });
    try expect(s.slot() == null);
    try s.newClip(.{ .strip = i, .scene = 0 });
    const c = &s.slot().?.clip;
    s.capture = true;
    p.press(s, .{ .step = 0 });
    p.press(s, .sequence);
    s.capture = false;
    s.strip().under = 99;
    p.press(s, .{ .step = 0 });
    s.strip().under = 0;
    try expect(c.count == 0 and !c.sequencer);
    for (0..c.played.len) |_| try expect(c.add(.{ .lane = 0, .pitch = 60, .start = 0, .length = 10, .velocity = 75 }));
    try equal(1, p.view(s).valid);
    p.press(s, .{ .step = 4 });
    p.press(s, .{ .step = 0 });
    try equal(c.played.len - 1, c.count);
    const audio = try s.addTrack(.audio);
    s.pick(audio);
    try equal(0, p.view(s).valid);
    p.press(s, .sequence);
    p.press(s, .{ .step = 0 });
    try expect(s.opened() == null);
}

test "performance steps follow a selected timeline block and its undo without changing the source clip" {
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    var p = Steps{};
    s.pickLane(0);
    s.setLength(32);
    p.press(s, .{ .page = 1 });
    p.press(s, .{ .lane = 5 });
    p.press(s, .{ .step = 7 });
    const source = s.open;
    const block = try Session.Timeline.add(s, source.strip, 0, s.opened().?, null);
    try Session.Timeline.show(s, block);
    try s.history.mark(s);
    try equal(65, p.view(s).lane);
    try equal(1, p.view(s).page);
    p.press(s, .{ .step = 7 });
    try equal(0, p.view(s).bits);
    try equal(1, s.at(source).?.body.notes.clip.count);
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    try equal(128, p.view(s).bits);
    try expect(try s.history.redo(s));
    try equal(0, p.view(s).bits);
    s.show(source);
    try equal(128, p.view(s).bits);
}

test "performance steps disable unassigned GM aliases only in the drum grid" {
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    var p = Steps{};
    s.pickLane(Track.drum_lane);
    const id = s.drumPads().?.id;
    s.patch.find(id).?.set(Drum.legacy, 1);
    const c = &s.slot().?.clip;
    p.press(s, .{ .lane = 2 * Drum.bank });
    try equal(0, p.view(s).valid);
    try std.testing.expectEqualStrings("Pad 33 Load sound (GM alias)", p.view(s).name.text());
    p.press(s, .{ .step = 0 });
    try equal(0, c.count);
    try s.setPad(id, 2 * Drum.bank, .dust_hat);
    p.press(s, .{ .step = 1 });
    try equal(1, c.count);
    try equal(68, c.played[0].pitch);
    p.press(s, .{ .lane = 1 });
    try equal(0, p.view(s).valid);
    s.pickLane(0);
    p.press(s, .{ .lane = 9 });
    p.press(s, .{ .step = 0 });
    try equal(2, c.count);
    try equal(69, c.played[0].pitch);
    try equal(0, c.played[0].lane);
}
