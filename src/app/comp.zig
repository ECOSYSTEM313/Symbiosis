//! A local player draft lives outside playback and history. The same ordered
//! parts feed the note preview, a new grid row and the streaming MIDI writer.
const std = @import("std");
const Session = @import("session.zig");
const History = @import("history.zig");
const Recorder = @import("recorder.zig");
const Track = @import("../rack/track.zig");
const Clip = Track.Clip;
const Label = @import("../rack/label.zig");
const Model = Session.CompModel;
const Draft = @This();
const Allocator = std.mem.Allocator;

pub const Controls = struct {
    seed: u32 = 1,
    density: u8 = 50,
    variation: u8 = 45,
    feel: u8 = 80,

    pub fn options(k: Controls, role: Model.Role, part: usize) Model.Options {
        return .{ .seed = k.seed, .part = part, .role = role, .density = k.density, .variation = k.variation, .feel = k.feel };
    }
};

pub const Part = struct {
    // Zero reserves a new instrument. An omitted role keeps the original.
    track: u32,
    role: ?Model.Role,
    notes: []const Clip.Played = &.{},
};
const Set = struct {
    items: [Session.max_strips]Part = undefined,
    len: usize = 0,

    fn append(set: *Set, part: Part) void {
        set.items[set.len] = part;
        set.len += 1;
    }
    fn parts(set: *Set) []Part {
        return set.items[0..set.len];
    }
};

alloc: Allocator,
idea: Session.Slot,
source: u32,
scene: usize,
model: Model,
existing: Set = .{},
band: Set = .{},
fresh: bool = false,
controls: Controls = .{},
preview: std.heap.ArenaAllocator,
ready: bool = false,

pub fn live(s: *const Session, i: usize) bool {
    const strip = &s.strips.items[i];
    return strip.sort() == .midi and strip.under == 0 and !Session.Groups.hidden(s, i);
}

pub fn create(s: *const Session, controls: Controls) !*Draft {
    if (s.time.front or !live(s, s.open.strip)) return error.NeedsMidi;
    const slot = s.at(s.open) orelse return error.NeedsMidi;
    const alloc = s.engine.alloc;
    const d = try alloc.create(Draft);
    errdefer alloc.destroy(d);
    d.* = .{
        .alloc = alloc,
        .idea = slot.*,
        .source = s.strip().module.id,
        .scene = s.open.scene,
        .controls = controls,
        .model = try Model.learn(alloc, &slot.body.notes.clip),
        .preview = .init(alloc),
    };
    errdefer d.model.deinit(alloc);
    errdefer d.preview.deinit();
    var auto: usize = 0;
    const rotation = [_]Model.Role{ .chords, .bass, .melody };
    for (s.strips.items, 0..) |*x, i| {
        if (i == s.open.strip or !live(s, i)) continue;
        // Prefer an assigned role or an existing one-lane performance.
        var lane = s.roleFor(i, d.scene).lane() orelse 0;
        const single = if (x.clips[d.scene]) |c| @popCount(~c.body.notes.clip.silent) == 1 else false;
        if (s.assignedRole(i, d.scene) == .auto and !single and lane == 0 and s.unheard(i) != 0b0111) {
            lane = @backingInt(rotation[auto % rotation.len]);
            auto += 1;
        }
        d.existing.append(.{ .track = x.module.id, .role = @fromBackingInt(lane) });
    }
    // Even a one-track sketch can make a complete band. The file writer
    // can use this role order even when the rack has no more space.
    d.fresh = d.existing.len == 0;
    d.setSize(@min(4, @max(1, Session.max_strips - s.strips.items.len)));
    try d.refresh();
    return d;
}

pub fn destroy(d: *Draft) void {
    d.preview.deinit();
    d.model.deinit(d.alloc);
    d.alloc.destroy(d);
}

pub fn setSize(d: *Draft, n: usize) void {
    const cycle = [_]Model.Role{ .bass, .chords, .drums, .melody };
    const size = std.math.clamp(n, 1, Session.max_strips - 1);
    while (d.band.len < size) d.band.append(.{ .track = 0, .role = cycle[d.band.len % cycle.len] });
    d.band.len = size;
}

pub fn parts(d: *Draft) []Part {
    return if (d.fresh) d.band.parts() else d.existing.parts();
}

pub fn roles(d: *Draft, to: *[Session.max_strips]Model.Role) []const Model.Role {
    var n: usize = 0;
    for (d.parts()) |p| if (p.role) |r| {
        to[n] = r;
        n += 1;
    };
    return to[0..n];
}

/// The large clip scratch is reused for every instrument. Keep only the
/// actual notes in the draft, including the exact velocities and timing.
pub fn refresh(d: *Draft) !void {
    d.ready = false;
    for (d.existing.parts()) |*p| p.notes = &.{};
    for (d.band.parts()) |*p| p.notes = &.{};
    _ = d.preview.reset(.retain_capacity);
    const scratch = try d.alloc.create(Clip);
    defer d.alloc.destroy(scratch);
    scratch.* = .{ .steps = d.idea.body.notes.clip.steps, .sequencer = false };
    var n: usize = 0;
    for (d.parts()) |*p| {
        const role = p.role orelse continue;
        scratch.count = 0;
        try d.model.write(scratch, d.controls.options(role, n));
        if (scratch.count == 0) return error.NoMidi;
        p.notes = try d.preview.allocator().dupe(Clip.Played, scratch.notes());
        n += 1;
    }
    d.ready = true;
}

pub fn matches(d: *const Draft, s: *const Session) bool {
    if (s.time.front or s.open.scene != d.scene or s.strip().module.id != d.source) return false;
    const slot = s.at(s.open) orelse return false;
    return History.alike(slot, &d.idea, true) and
        std.meta.eql(slot.body.notes.clip.settings, d.idea.body.notes.clip.settings) and
        slot.body.notes.clip.scene_chords.same(&d.idea.body.notes.clip.scene_chords);
}

pub fn name(role: Model.Role) []const u8 {
    return switch (role) {
        .melody => "Melody",
        .bass => "Bass",
        .chords => "Chords",
        .drums => "Drums",
    };
}

fn instrument(s: *Session, role: Model.Role) !usize {
    const i = try s.addTrack(.midi);
    errdefer s.removeStrip(i) catch {};
    _ = try s.load(i, switch (role) {
        .bass => .{ .kind = .sh101 },
        .chords => .{ .kind = .reef },
        .drums => .{ .kind = .drums },
        .melody => .{ .voice = .string },
    }, null);
    const x = &s.strips.items[i];
    x.name = Label.from(name(role));
    x.channel.set(0, if (role == .drums) 40 else 58);
    return i;
}

pub const Take = struct {
    scene: usize,
    // Never launch an unrelated row after an undo, move or deletion.
    anchor: u32,
    pub fn exists(t: Take, s: *const Session) bool {
        for (s.strips.items) |*x| if (x.clips[t.scene]) |slot| {
            if (slot.id() == t.anchor) return true;
        };
        return false;
    }
};

/// Prepare all new MIDI first. duplicateScene stages every other clip and
/// reserves settings-only rows. No playing slot is replaced by this edit.
pub fn publish(d: *Draft, s: *Session) !Take {
    if (!d.ready or !d.matches(s)) return error.ChangedIdea;
    if (s.recording() or s.hands.writing() or s.trail.on()) return error.Recording;
    if (s.unusedScene(d.scene) == null) return error.TooManyClips;
    for (s.strips.items) |*x| if (x.clips[d.scene]) |c| {
        if (c.recording() or Recorder.runOf(s, c.id()) != null) return error.Recording;
    };
    var ordered: [Session.max_strips]Model.Role = undefined;
    const count = d.roles(&ordered).len;
    if (count == 0) return error.NoPlayers;
    if (d.fresh and count > Session.max_strips - s.strips.items.len) return error.TooManyTracks;
    // The grid can still be changed by shortcuts while a draft is open.
    // Check every destination, even one marked Keep, before adding a band.
    for (d.existing.parts()) |p| {
        const index = s.stripOf(p.track) orelse return error.ChangedIdea;
        if (!live(s, index) or index == s.open.strip or s.strips.items[index].module.id != p.track) return error.ChangedIdea;
    }
    if (d.fresh and count > Session.max_strips - d.existing.len) return error.ChangedIdea;

    const open = s.open;
    defer s.show(open);
    var made: [Session.max_strips]u32 = undefined;
    var n: usize = 0;
    errdefer while (n > 0) {
        n -= 1;
        if (s.stripOf(made[n])) |i| s.removeStrip(i) catch {};
    };
    const New = struct { id: u32, slot: *Session.Slot, lane: u2 };
    var staged: [Session.max_strips]New = undefined;
    var used: usize = 0;
    errdefer for (staged[0..used]) |entry| s.discard(entry.slot);
    for (d.parts()) |part| {
        const role = part.role orelse continue;
        const i = if (d.fresh) blk: {
            const added = try instrument(s, role);
            made[n] = s.strips.items[added].module.id;
            n += 1;
            break :blk added;
        } else s.stripOf(part.track) orelse return error.ChangedIdea;
        if (!live(s, i) or i == open.strip) return error.ChangedIdea;
        const lane = @backingInt(role);
        const output = s.outputLane(i, lane);
        const slot = try s.blankSlot(i);
        staged[used] = .{ .slot = slot, .id = s.strips.items[i].module.id, .lane = lane };
        used += 1;
        var title: [64]u8 = undefined;
        slot.name = .from(try std.fmt.bufPrint(&title, "{s} / Take {d}", .{ name(role), d.controls.seed }));
        const c = &slot.body.notes.clip;
        c.steps = d.idea.body.notes.clip.steps;
        c.meter = d.idea.body.notes.clip.meter;
        c.swing = d.idea.body.notes.clip.swing;
        for (part.notes) |note| {
            var copy = note;
            copy.lane = output;
            if (!c.add(copy)) return error.TooManyInClip;
        }
    }
    const scene = try s.duplicateScene(d.scene);
    for (staged[0..used]) |entry| {
        const x = &s.strips.items[s.stripOf(entry.id).?];
        if (x.clips[scene]) |prev| s.discard(prev);
        x.clips[scene] = entry.slot;
        x.roles[scene] = .of(entry.lane);
    }
    s.syncScene(scene);
    // Keep the instruments for another take. A second Write uses these same
    // tracks until the musician explicitly asks for another new band.
    if (d.fresh) {
        for (d.existing.parts()) |*p| p.role = null;
        var j: usize = 0;
        for (d.band.parts()) |p| if (p.role) |role| {
            d.existing.append(.{ .track = made[j], .role = role, .notes = p.notes });
            j += 1;
        };
        d.fresh = false;
    }
    return .{ .scene = scene, .anchor = staged[0].slot.id() };
}
