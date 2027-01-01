//! Build input tracks for one USB audio interface. Numbers here are USB
//! streams as seen by the computer. WING's routing determines their sources.
//! The Model 24 order follows the owner's manual, USB AUDIO / MULTI INPUT.
const std = @import("std");
const Session = @import("session.zig");
const Recorder = @import("recorder.zig");
const Module = @import("../rack/module.zig");
const Patch = @import("../rack/patch.zig");
const Label = @import("../rack/label.zig");

pub const Layout = enum { wing24, wing48, model24, model24_main, model24_stereo };

pub fn count(layout: Layout) usize {
    return switch (layout) {
        .wing24 => 24,
        .wing48 => 48,
        .model24 => 17,
        .model24_main => 18,
        .model24_stereo => 1,
    };
}

/// Last input the layout needs, independent of how many strips it occupies.
pub fn required(layout: Layout) usize {
    return input(layout, @intCast(count(layout) - 1)).last;
}

pub const Input = struct {
    first: u16, // one-based, including 256
    last: u16,
    name: Label,

    fn route(in: Input) u16 {
        return Module.wayFor(@intCast(in.first - 1), @intCast(in.last - 1));
    }
};

fn named(prefix: []const u8, first: u8, stereo: bool) Input {
    const last = first + @as(u8, @intFromBool(stereo));
    var buf: [32]u8 = undefined;
    const text = if (stereo)
        std.fmt.bufPrint(&buf, "{s} {d:0>2}/{d:0>2}", .{ prefix, first, last }) catch unreachable
    else
        std.fmt.bufPrint(&buf, "{s} {d:0>2}", .{ prefix, first }) catch unreachable;
    return .{ .first = first, .last = last, .name = .from(text) };
}

fn input(layout: Layout, index: u8) Input {
    switch (layout) {
        .wing24, .wing48 => return named("WING USB", index + 1, false),
        .model24, .model24_main => {
            if (index < 12) return named("M24", index + 1, false);
            if (index < 17) return named("M24", 13 + (index - 12) * 2, true);
            return .{ .first = 23, .last = 24, .name = .from("M24 Main 23/24") };
        },
        // The desk's STEREO MIX mode replaces USB 1/2 with its main mix.
        .model24_stereo => return .{ .first = 1, .last = 2, .name = .from("M24 Main 01/02") },
    }
}

/// Return the first inserted strip. Selection and history belong to the UI.
/// Keep existing returns and frozen tracks in their normal positions.
pub fn add(s: *Session, layout: Layout) !usize {
    return install(s, layout, 0, count(layout));
}

/// A contiguous range of mono USB outputs, numbered like the console (1..48).
pub fn addWing(s: *Session, first: usize, n: usize) !usize {
    if (first == 0 or first > 48 or n == 0 or n > 49 - first) return error.InvalidRange;
    return (WingRange{ .first = first, .last = first + n - 1 }).add(s);
}

/// Input channels are numbered from one, and both endpoints are inclusive.
/// Stereo uses the same adjacent odd/even pairs as the rack's audio input.
pub const WingRange = struct {
    first: usize,
    last: usize,
    stereo: bool = false,

    pub fn tracks(r: WingRange) usize {
        if (r.first == 0 or r.first > r.last or r.last > 48) return 0;
        if (r.stereo and (r.first % 2 != 1 or r.last % 2 != 0)) return 0;
        const channels = r.last - r.first + 1;
        return if (r.stereo) channels / 2 else channels;
    }

    pub fn add(r: WingRange, s: *Session) !usize {
        const n = r.tracks();
        if (n == 0) return error.InvalidRange;
        if (r.last > s.inputs) return error.NotEnoughInputs;
        if (!r.stereo) return install(s, .wing48, r.first - 1, n);
        var sources: [24]Input = undefined;
        for (sources[0..n], 0..) |*source, i| source.* = named("WING USB", @intCast(r.first + i * 2), true);
        return publish(s, sources[0..n]);
    }
};

fn install(s: *Session, layout: Layout, offset: usize, n: usize) !usize {
    var sources: [48]Input = undefined;
    for (sources[0..n], 0..) |*spec, i| spec.* = input(layout, @intCast(offset + i));
    return publish(s, sources[0..n]);
}

const Group = @import("input_group.zig");
/// One batch and one undo step. Labels use local input numbers. Sources
/// always use the absolute channel, including holes for skipped inputs.
pub fn addGroup(s: *Session, group: *const Group) !usize {
    const cap = @import("../rack/signal.zig").inputs;
    if (group.count == 0 or group.count > Group.max) return error.InvalidRange;
    var sources: [cap]Input = undefined;
    var n: usize = 0;
    var offset: usize = 0;
    for (group.members[0..group.count], 0..) |*m, i| {
        if (m.width == 0 or m.width > cap - offset or m.first == 0 or m.first > m.width or m.tracks > m.width - m.first + 1) return error.InvalidRange;
        for (0..m.tracks) |k| {
            var buf: [80]u8 = undefined;
            const local = m.first + k;
            const label = try std.fmt.bufPrint(&buf, "{c} {s} {d:0>2}", .{ @as(u8, @intCast('A' + i)), m.model().tag, local });
            const channel: u16 = @intCast(offset + local);
            sources[n] = .{ .first = channel, .last = channel, .name = .from(label) };
            n += 1;
        }
        offset += m.width;
    }
    if (offset != s.inputs) return error.NotEnoughInputs;
    if (n == 0) return error.InvalidRange;
    return publish(s, sources[0..n]);
}

/// Prepare a set of new tracks without exposing a half-wired interface to
/// the audio callback. Only append new strips, modules, cables and mappings.
pub const Batch = struct {
    first: usize,
    strips: usize,
    places: usize,
    links: usize,
    last_id: u32,
    lookup: @FieldType(Patch, "by_id"),

    pub fn begin(s: *Session, tracks: usize, modules: usize) !Batch {
        if (s.mix.preview or s.trail.on() or s.capture or s.hands.writing() or s.chronicle.on()) return error.Busy;
        for (0..s.strips.items.len) |i| if (Recorder.running(s, i) != null) return error.Busy;
        if (s.headroom.full) return error.AudioBusy;
        const strips = s.strips.items.len;
        if (tracks > Session.max_strips - strips) return error.TooManyTracks;
        if (modules > Patch.max_modules - s.patch.modules.items.len or modules > std.math.maxInt(u32) - s.patch.last_id) return error.TooManyModules;
        try s.strips.ensureUnusedCapacity(s.engine.alloc, tracks);
        return .{ .first = Session.Groups.tracks(s), .strips = strips, .places = s.places.items.len, .links = s.remote.links.items.len, .last_id = s.patch.last_id, .lookup = s.patch.by_id };
    }
    pub fn cancel(batch: *const Batch, s: *Session) void {
        s.remote.links.shrinkRetainingCapacity(batch.links);
        while (s.strips.items.len > batch.strips) _ = s.strips.orderedRemove(batch.first);
        while (s.places.items.len > batch.places) s.drop(s.places.items[s.places.items.len - 1].id);
        s.patch.last_id = batch.last_id;
        s.patch.by_id = batch.lookup;
    }
    pub fn finish(batch: *const Batch, s: *Session) !usize {
        try s.engine.publish(&s.patch);
        if (s.open.strip >= batch.first and s.open.strip < batch.strips) s.open.strip += s.strips.items.len - batch.strips;
        s.balance();
        return batch.first;
    }
};

pub fn publish(s: *Session, sources: []const Input) !usize {
    if (sources.len == 0) return error.InvalidRange;
    for (sources) |spec| {
        if (spec.last > s.inputs) return error.NotEnoughInputs;
        if (spec.first == 0 or (spec.first != spec.last and (spec.first % 2 == 0 or spec.last -| spec.first != 1))) return error.InvalidRange;
    }
    const batch = try Batch.begin(s, sources.len, 3 * sources.len);
    errdefer batch.cancel(s);
    for (sources, 0..) |spec, i| {
        var prepared = try s.prepareTrack(.audio);
        std.debug.assert(prepared.index == batch.first + i);
        prepared.strip.name = spec.name;
        const tape = prepared.strip.module;
        tape.set(0, @backingInt(Module.Tape.Monitor.off));
        // Same per-track .input and bank selector as Recorder.setSource, with
        // publication deferred until the entire bank is connected.
        const row = s.places.items[s.places.items.len - 1].row;
        const source = try s.put(.input, row, tape.id);
        const way = spec.route();
        source.set(1, @intCast(way / Module.ways.len));
        try s.patch.connect(source, @intCast(way % Module.ways.len), tape, 0);
        s.moveModule(source.id, row, tape.id);
        s.strips.insertAssumeCapacity(prepared.index, prepared.strip);
    }
    return batch.finish(s);
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const alloc = std.testing.allocator;
const Project = @import("project.zig");

fn expectInput(s: *Session, i: usize, l: u8, r: u8) !void {
    const x = &s.strips.items[i];
    try equal(.audio, x.sort());
    try expect(!x.armed and !x.module.state.tape.armed.load(.monotonic));
    try equal(@backingInt(Module.Tape.Monitor.off), x.module.get(0));
    const from = Recorder.source(s, i);
    try expect(from == .input);
    try equal([2]u8{ l - 1, r - 1 }, Module.wayOf(from.input));
}

test "console tracks WING 48 publishes once, leaves returns and selection intact and undoes together" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.inputs = 48;
    const back = try s.addTrack(.back);
    const ret = s.strips.items[back].module;
    const original = s.strips.items[0].channel;
    const serial = s.engine.serial;
    try s.history.mark(s);
    const first = try add(s, .wing48);
    try equal(back, first);
    try equal(serial + 1, s.engine.serial);
    try expect(s.strips.items[0].channel == original);
    try expect(s.strips.items[first + 48].module == ret and s.strip().module == ret);
    for (0..48) |i| try expectInput(s, first + i, @intCast(i + 1), @intCast(i + 1));
    try std.testing.expectEqualStrings("WING USB 48", s.strips.items[first + 47].name.text());
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    try equal(first + 1, s.strips.items.len);
    try expect(try s.history.redo(s));
    try expectInput(s, first + 47, 48, 48);
}

test "console tracks WING stereo range survives save and covers the high USB input pairs" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.inputs = 48;
    const all = WingRange{ .first = 1, .last = 48, .stereo = true };
    try equal(24, all.tracks());
    const serial = s.engine.serial;
    try s.history.mark(s);
    const first = try all.add(s);
    try equal(serial + 1, s.engine.serial);
    try equal(first + 24, s.strips.items.len);
    const data = try Project.write(alloc, s);
    defer alloc.free(data);
    const copy = try Project.read(alloc, 48000, data);
    defer copy.destroy();
    for (0..24) |i| try expectInput(copy, first + i, @intCast(2 * i + 1), @intCast(2 * i + 2));
    try std.testing.expectEqualStrings("WING USB 47/48", copy.strips.items[first + 23].name.text());
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    try equal(first, s.strips.items.len);
}

test "console tracks WING range rejects incomplete pairs and unavailable inputs without changing the session" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.inputs = 8;
    const serial = s.engine.serial;
    const before = s.strips.items.len;
    for ([_][2]usize{ .{ 0, 2 }, .{ 7, 4 }, .{ 2, 5 }, .{ 1, 7 }, .{ 47, 49 }, .{ 1, std.math.maxInt(usize) } }) |bounds| {
        const r = WingRange{ .first = bounds[0], .last = bounds[1], .stereo = true };
        try equal(0, r.tracks());
        try std.testing.expectError(error.InvalidRange, r.add(s));
    }
    const wider = WingRange{ .first = 5, .last = 10, .stereo = true };
    try std.testing.expectError(error.NotEnoughInputs, wider.add(s));
    try equal(before, s.strips.items.len);
    try equal(serial, s.engine.serial);
    const custom = WingRange{ .first = 3, .last = 8, .stereo = true };
    const first = try custom.add(s);
    try equal(before + 3, s.strips.items.len);
    try expectInput(s, first, 3, 4);
    try expectInput(s, first + 2, 7, 8);
}

test "console tracks Model 24 separates mono, stereo and optional main after saving" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.inputs = 24;
    const first = try add(s, .model24_main);
    try equal(first + 18, s.strips.items.len);
    const data = try Project.write(alloc, s);
    defer alloc.free(data);
    const reopened = try Project.read(alloc, 48000, data);
    defer reopened.destroy();
    for (0..12) |i| try expectInput(reopened, first + i, @intCast(i + 1), @intCast(i + 1));
    for (0..6) |i| try expectInput(reopened, first + 12 + i, @intCast(13 + 2 * i), @intCast(14 + 2 * i));
    try std.testing.expectEqualStrings("M24 21/22", reopened.strips.items[first + 16].name.text());
    try std.testing.expectEqualStrings("M24 Main 23/24", reopened.strips.items[first + 17].name.text());
    s.inputs = 2;
    try expectInput(s, try add(s, .model24_stereo), 1, 2);
}

test "console tracks prevent partial banks for unavailable inputs, recording, overload and invalid ranges" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const n = s.strips.items.len;
    const serial = s.engine.serial;
    try std.testing.expectError(error.NotEnoughInputs, add(s, .model24_stereo));
    s.inputs = 22;
    try std.testing.expectError(error.NotEnoughInputs, add(s, .model24_main));
    try std.testing.expectError(error.NotEnoughInputs, add(s, .wing24));
    try std.testing.expectError(error.NotEnoughInputs, addWing(s, 21, 3));
    try std.testing.expectError(error.InvalidRange, addWing(s, 0, 2));
    try std.testing.expectError(error.InvalidRange, addWing(s, 48, 2));
    try std.testing.expectError(error.InvalidRange, addWing(s, 2, std.math.maxInt(usize)));
    s.headroom.full = true;
    try std.testing.expectError(error.AudioBusy, add(s, .model24));
    s.headroom.full = false;
    s.capture = true;
    try std.testing.expectError(error.Busy, add(s, .model24));
    s.capture = false;
    try equal(n, s.strips.items.len);
    try equal(serial, s.engine.serial);
    const first = try addWing(s, 18, 5);
    try expectInput(s, first, 18, 18);
    try expectInput(s, first + 4, 22, 22);
}

test "console tracks Model 24 input 13/14 preserves both sides, never monitors until requested" {
    const sig = @import("../rack/signal.zig");
    const s = try Session.blank(alloc, 48000);
    defer s.destroy();
    s.out = try s.put(.out, 0, 0);
    s.out.set(0, 100);
    s.inputs = 24;
    try equal(0, try add(s, .model24));
    try equal(0, s.open.strip);
    try equal(17, s.strips.items.len);
    var out: [2 * sig.block + 7]sig.Pair = undefined;
    var samples: [24 * out.len]f32 = @splat(0.5);
    for (0..out.len) |i| {
        samples[i * 24 + 12] = 0.125;
        samples[i * 24 + 13] = -0.25;
    }
    s.engine.renderDuplex(&out, &samples, 24);
    for (out) |x| try equal(sig.both(0), x);
    s.strips.items[12].module.set(0, @backingInt(Module.Tape.Monitor.on));
    for (0..32) |_| s.engine.renderDuplex(&out, &samples, 24);
    try std.testing.expectApproxEqAbs(@as(f32, 0.125), out[out.len - 1][0], 0.0001);
    try std.testing.expectApproxEqAbs(@as(f32, -0.25), out[out.len - 1][1], 0.0001);
}

test "console tracks allocation failure during a bank leaves the project and published plan intact" {
    var failing = std.testing.FailingAllocator.init(alloc, .{});
    const s = try Session.create(failing.allocator(), 48000);
    defer s.destroy();
    s.inputs = 48;
    _ = try s.addTrack(.back);
    const before = try Project.write(alloc, s);
    defer alloc.free(before);
    const serial = s.engine.serial;
    const id = s.patch.last_id;
    const places = s.places.items.len;
    // Let some tracks be staged before forcing an allocation failure.
    failing.fail_index = failing.alloc_index + 75;
    try std.testing.expectError(error.OutOfMemory, add(s, .wing24));
    try equal(serial, s.engine.serial);
    try equal(places, s.places.items.len);
    try equal(id, s.patch.last_id);
    failing.fail_index = std.math.maxInt(usize);
    const after = try Project.write(alloc, s);
    defer alloc.free(after);
    try std.testing.expectEqualStrings(before, after);
    try equal(1, try add(s, .wing24));
}

test "merged inputs keep gaps and the final channel across one track transaction" {
    const Interface = @import("interface.zig");
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var group = Group{};
    try group.append(&Interface.Fake.device(1, "Scarlett 16i16", 18, 18));
    try group.append(&Interface.Fake.device(2, "RME", 238, 0));
    group.members[1].first = 237;
    group.members[1].tracks = 2;
    s.inputs = 255;
    try std.testing.expectError(error.NotEnoughInputs, addGroup(s, &group));
    s.inputs = 256;
    try s.history.mark(s);
    const start = try addGroup(s, &group);
    try equal(start + 8, s.strips.items.len);
    try expectInput(s, start + 5, 6, 6);
    try expectInput(s, start + 6, 255, 255);
    try equal([2]u8{ 255, 255 }, Module.wayOf(Recorder.source(s, start + 7).input));
    try std.testing.expectEqualStrings("B RME 238", s.strips.items[start + 7].name.text());
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    try equal(start, s.strips.items.len);
}
