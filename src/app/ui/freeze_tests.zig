//! Tests of freezing on the screen: with the button behind the devices, and the menus.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Freeze = @import("../freeze.zig");
const Track = @import("../../rack/track.zig");
const Test = @import("tests.zig").Test;
const Groups = Session.Groups;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const alloc = std.testing.allocator;
const io = std.testing.io;

const Rig = struct {
    t: Test,
    tmp: std.testing.TmpDir,
    folder: []u8,
    fn init() !Rig {
        const t = try Test.init();
        errdefer t.deinit();
        const tmp = std.testing.tmpDir(.{});
        const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}", .{tmp.sub_path});
        t.s.recorder.io = io;
        t.s.recorder.folder = folder;
        t.ui.view = .grid;
        t.ui.low = true;
        t.ui.tab = .devices;
        try expect(t.s.strip().sort() == .midi);
        // A single clip is enough, and quick.
        for (&t.s.strip().clips, 0..) |*c, k| if (c.*) |x| if (k != t.s.open.scene) {
            c.* = null;
            t.s.discard(x);
        };
        t.ui.draw(t.s);
        return .{ .t = t, .tmp = tmp, .folder = folder };
    }
    fn deinit(r: *Rig) void {
        r.t.deinit();
        alloc.free(r.folder);
        r.tmp.cleanup();
    }
    /// The button is behind the last device.
    fn far(r: *Rig) void {
        Ui.devices.scroll(r.t.ui, r.t.s, 100_000);
    }
    fn wait(r: *Rig) !void {
        while (r.t.ui.ice.job != null) {
            _ = r.t.ui.tick(r.t.s);
            r.t.ui.draw(r.t.s);
            try io.sleep(.fromMilliseconds(1), .awake);
        }
    }
    fn says(r: *Rig, text: []const u8) !void {
        if (std.mem.find(u8, r.t.ui.status, text) == null) {
            std.debug.print("says: {s}\n", .{r.t.ui.status});
            return error.TestUnexpectedResult;
        }
    }
};

/// Freezes a track before anything else happens.
pub fn cool(t: Test, i: usize) !void {
    const s = t.s;
    const tmp = std.testing.tmpDir(.{});
    var room: [64]u8 = undefined;
    const was = .{ s.recorder.io, s.recorder.folder };
    s.recorder.io = io;
    s.recorder.folder = try std.fmt.bufPrint(&room, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    const j = try Freeze.create(io, s, i, .freeze);
    defer j.destroy();
    while (!j.over()) {
        j.tend();
        try io.sleep(.fromMilliseconds(1), .awake);
    }
    try j.insert(s);
    s.recorder.io = was[0];
    s.recorder.folder = was[1];
    var dir = tmp;
    dir.cleanup();
}

test "a click freezes the open track, another one brings it back, and the rest of the screen knows it" {
    var r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const s = t.s;
    const i = s.open.strip;
    const id = s.strip().module.id;
    const many = s.strips.items.len;
    // Somebody holds on to something, so that it has to wait.
    r.far();
    try t.click(.{ .ice = .freeze });
    try r.says("is being frozen");
    var buf: [32]u8 = undefined;
    try expect(Ui.Ice.brief(t.ui, &buf) != null);
    _ = try t.spot(.{ .ice = .stop });
    t.ui.typing = .bounce;
    while (!t.ui.ice.job.?.over()) {
        _ = t.ui.tick(s);
        try io.sleep(.fromMilliseconds(1), .awake);
    }
    _ = t.ui.tick(s);
    try equal(many, s.strips.items.len);
    t.ui.typing = .none;
    try r.wait();
    try r.says("is frozen");
    try equal(i, s.open.strip);
    try equal(.audio, s.strip().sort());
    try equal(many + 1, s.strips.items.len);
    t.ui.draw(s);
    try t.gone(.{ .ice = .stop });
    _ = try t.spot(.{ .ice = .commit });
    // The hidden one cannot be reached, and the numbers have no gap.
    const o = Groups.below(s, i).?;
    try t.gone(.{ .header = o });
    t.ui.select(s, o);
    try equal(i, s.open.strip);
    for (0..s.strips.items.len) |k| if (k > o) try equal(k, s.nth(k));
    for ([_]Ui.View{ .timeline, .rack, .grid }) |view| {
        t.ui.view = view;
        t.ui.draw(s);
    }
    // Whoever comes next stands in front of it, and nothing on the timeline takes it for
    // a return.
    try equal(Groups.tracks(s), o);
    const fresh = try s.addTrack(.midi);
    try equal(o, fresh);
    try equal(o + 1, Groups.below(s, i).?);
    try equal(Groups.tracks(s), o + 1);
    const View = Ui.Timeline;
    try std.testing.expectEqualDeep(View.rowOf(t.ui, s, i), View.rowOf(t.ui, s, o + 1));
    for (0..s.strips.items.len) |k| {
        const row = View.rowOf(t.ui, s, k);
        try equal(if (k == o + 1) i else k, View.rowAt(t.ui, s, row.y + 1).?);
    }
    try s.removeStrip(fresh);
    t.ui.select(s, i);
    t.ui.draw(s);
    try t.click(.{ .ice = .freeze });
    try r.says("plays by itself again");
    try equal(many, s.strips.items.len);
    try equal(id, s.strip().module.id);
    // Undo and Redo go through both.
    t.ui.command(s, .undo);
    try expect(Groups.below(s, i) != null);
    t.ui.command(s, .undo);
    try equal(id, s.strips.items[i].module.id);
    try equal(null, Groups.below(s, i));
    // The other way leaves only the sound.
    t.ui.command(s, .commit);
    try r.wait();
    try r.says("is only its sound now");
    try equal(many, s.strips.items.len);
    try equal(.audio, s.strips.items[i].sort());
    try equal(null, s.patch.find(id));
}

test "freezing can be ended, and another project takes nothing of it" {
    var r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const many = t.s.strips.items.len;
    t.ui.command(t.s, .freeze);
    try expect(t.ui.ice.job != null);
    t.ui.command(t.s, .freeze);
    try r.says("still being frozen");
    r.far();
    try t.click(.{ .ice = .stop });
    try r.wait();
    try r.says("stays as it is");
    t.ui.command(t.s, .freeze);
    Ui.Ice.part(t.ui);
    var buf: [32]u8 = undefined;
    try equal(null, Ui.Ice.brief(t.ui, &buf));
    try r.wait();
    try equal(many, t.s.strips.items.len);
    t.ui.master = true;
    t.ui.command(t.s, .freeze);
    try r.says("Only a track with clips");
}
