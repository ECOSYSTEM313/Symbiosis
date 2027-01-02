//! Build a board out of editable modules. All routing is resolved when the
//! user inserts a device. Playback only sees normal cables and the PDC plan.
const std = @import("std");
const Session = @import("session.zig");
const Chain = @import("chain.zig");
const Module = @import("../rack/module.zig");
const Patch = @import("../rack/patch.zig");

const Route = enum { auto, front, a_in, b_in, loop_a, loop_b, out };
const Jack = struct { m: *Module, input: u8 = 0 };

fn suggested(kind: Module.Kind) ?Route {
    return switch (kind) {
        .wah701, .boost701, .fuzz701, .fuzz702, .fuzz703, .drive701, .fuzz_pedals, .pedal, .cinder_x, .fang_x => .front,
        .vibe701, .chorus701, .arc_flange80 => .loop_a,
        .tide_relay80, .spiral_d2, .velvet_sky80 => .out,
        else => null,
    };
}
fn amp(k: Module.Kind) bool {
    return k == .tube_amp or k == .two_whales or k == .twin_buttes;
}
fn row(s: *const Session, m: *Module) u16 {
    for (s.places.items) |p| if (p.id == m.id) return p.row;
    return 0;
}
fn source(s: *const Session, j: Jack) ?Patch.Cable {
    var found: ?Patch.Cable = null;
    for (s.patch.cables.items) |c| if (c.to == j.m.id and c.input == j.input) {
        // Several manually patched sources are not a serial send.
        if (found != null) return null;
        found = c;
    };
    return found;
}

// Trace upstream from an actual return socket. Secondary inputs, key jacks
// and other tracks tapped from the same send stay exactly where they are.
fn branch(s: *const Session, split: *Module, ret: *Module, side: u8, loop: bool) !Jack {
    var end = Jack{ .m = ret, .input = side };
    var input: ?Jack = null;
    var send: ?Jack = null;
    for (0..Chain.longest) |_| {
        const c = source(s, end) orelse return error.CheckBoardWiring;
        const m = s.patch.find(c.from) orelse return error.CheckBoardWiring;
        if (m == split) {
            if (c.output != side) return error.CheckBoardWiring;
            return if (loop) send orelse Jack{ .m = ret, .input = side } else input orelse end;
        }
        if (c.output != 0 or !m.effect() or m.kind == .board_return or m.kind == .board_split) return error.CheckBoardWiring;
        if (m.kind == .mic_cabinet) send = .{ .m = m };
        if (amp(m.kind)) input = .{ .m = m };
        end = .{ .m = m };
    }
    return error.CheckBoardWiring;
}

fn target(s: *Session, track: usize, kind: Module.Kind) !?Jack {
    var room: [Chain.longest]u32 = undefined;
    const all = s.chain(track, &room);
    var first: ?*Module = null;
    var speaker: ?*Module = null;
    var split: ?*Module = null;
    var ret: ?*Module = null;
    for (all) |id| {
        const m = s.patch.find(id).?;
        if (m.kind == .board_split) split = m;
        if (m.kind == .board_return) ret = m;
        if (first == null and amp(m.kind)) first = m;
        if (first != null and m.kind == .mic_cabinet and speaker == null) speaker = m;
    }
    if (split) |board| {
        const setting: Route = @fromBackingInt(@intCast(board.get(1)));
        const dest = if (setting == .auto) suggested(kind) orelse return null else setting;
        return switch (dest) {
            .auto, .out => null,
            .front => .{ .m = board },
            .a_in, .b_in, .loop_a, .loop_b => try branch(s, board, ret orelse return error.CheckBoardWiring, @intFromBool(dest == .b_in or dest == .loop_b), dest == .loop_a or dest == .loop_b),
        };
    }
    // With a single amp keep gain pedals in front and modulation before
    // the speaker. With no amp, ordinary track insertion still applies.
    if (first) |pre| {
        const route = suggested(kind) orelse return null;
        if (route == .front) return .{ .m = pre };
        if (route == .loop_a) if (speaker) |cab| return .{ .m = cab };
    }
    return null;
}

/// Intercept only automatic placement. An explicit destination always wins.
pub fn insert(s: *Session, track: usize, m: *Module) !bool {
    if (!m.effect() or m.kind == .board_return) return false;
    const j = try target(s, track, m.kind) orelse return false;
    if (j.input == 0) {
        // Front accepts the whole bus, including an empty instrument slot.
        try wireBefore(s, m, j.m);
        s.moveModule(m.id, row(s, j.m), j.m.id);
        return true;
    }
    const c = source(s, j) orelse return error.CheckBoardWiring;
    const prev = s.patch.find(c.from).?;
    s.patch.disconnect(c);
    try s.patch.connectCable(.{ .from = c.from, .output = c.output, .to = m.id, .input = 0, .muted = c.muted, .depth = c.depth });
    try s.patch.connect(m, 0, j.m, j.input);
    s.moveModule(m.id, row(s, prev), null);
    return true;
}

fn wireBefore(s: *Session, node: *Module, dest: *Module) !void {
    for (s.patch.cables.items) |*c| if (c.to == dest.id and c.input == 0) {
        c.to = node.id;
    };
    try s.patch.connect(node, 0, dest, 0);
}

fn set(m: *Module, name: []const u8, value: i32) void {
    const ok = m.setNamed(name, value);
    std.debug.assert(ok);
}

/// Adding Pedalboard to a track expands one undoable edit into two sends,
/// two independently editable amp paths and a return. Reuse an existing
/// amp/cab on A and keep any post-cab processors after the return.
pub fn build(s: *Session, track: usize, before: ?u32) !*Module {
    var room: [Chain.longest]u32 = undefined;
    const all = s.chain(track, &room);
    var amp_index: ?usize = null;
    var cab_index: ?usize = null;
    var index: usize = all.len;
    for (all, 0..) |id, i| {
        const m = s.patch.find(id).?;
        if (m.kind == .board_split) return m;
        if (id == before) index = i;
        if (before == null and index == all.len and (suggested(m.kind) == .out or suggested(m.kind) == .loop_a)) index = i;
        if (before == null and amp_index == null and amp(m.kind)) amp_index = i;
        if (amp_index != null and cab_index == null and m.kind == .mic_cabinet) cab_index = i;
    }
    const old = try s.patch.alloc.dupe(Patch.Cable, s.patch.cables.items);
    defer s.patch.alloc.free(old);
    const n = s.places.items.len;
    errdefer {
        Chain.restore(s, old);
        while (s.places.items.len > n) s.drop(s.places.items[s.places.items.len - 1].id);
    }
    const owner = if (track < s.strips.items.len) s.strips.items[track].module.id else 0;
    const goal = s.goal(track);
    var top = row(s, goal);
    for (s.places.items) |p| if (p.owner == owner) {
        top = @max(top, p.row);
    };
    const arow = @min(top + 1, Session.rows - 2);
    const brow = arow + 1;
    const split = try s.put(.board_split, arow, owner);
    const a = if (amp_index) |i| s.patch.find(all[i]).? else try s.put(.tube_amp, arow, owner);
    const left = if (cab_index) |i| s.patch.find(all[i]).? else try s.put(.mic_cabinet, arow, owner);
    const b = try s.put(.tube_amp, brow, owner);
    const right = try s.put(.mic_cabinet, brow, owner);
    const ret = try s.put(.board_return, arow, owner);
    set(b, "MODEL", 0);
    set(b, "GAIN", 26);
    set(right, "CAB", 0);
    set(right, "MIC", 1);
    const stop = if (amp_index) |i| (cab_index orelse i) + 1 else index;
    const after = if (stop < all.len) s.patch.find(all[stop]).? else goal;
    try wireBefore(s, ret, after);
    if (cab_index == null) try wireBefore(s, left, ret);
    if (amp_index == null) try wireBefore(s, a, left);
    try wireBefore(s, split, a);
    try s.patch.connect(split, 1, b, 0);
    try s.patch.connect(b, 0, right, 0);
    try s.patch.connect(right, 0, ret, 1);
    try s.engine.publish(&s.patch);
    // The graph has published successfully. These edits only affect layout.
    if (amp_index != null) s.moveModule(split.id, row(s, a), a.id);
    return split;
}

test "pedalboard builds parallel amp sends and recalls front, loop and stereo routing" {
    const T = std.testing;
    const s = try Session.create(T.allocator, 48000);
    defer s.destroy();
    const i = try s.addTrack(.audio);
    const amp_a = try s.load(i, .{ .kind = .tube_amp }, null);
    const cab = try s.load(i, .{ .kind = .mic_cabinet }, null);
    const front = try s.load(i, .{ .kind = .wah701 }, null);
    const split = try s.load(i, .{ .kind = .board_split }, null);
    const vibe = try s.load(i, .{ .kind = .vibe701 }, null);
    try T.expectEqual(front.id, source(s, .{ .m = split }).?.from);
    try T.expectEqual(split.id, source(s, .{ .m = amp_a }).?.from);
    try T.expectEqual(amp_a.id, source(s, .{ .m = vibe }).?.from);
    try T.expectEqual(vibe.id, source(s, .{ .m = cab }).?.from);
    try T.expect(split.setNamed("NEXT", 3));
    const fuzz = try s.load(i, .{ .kind = .fuzz703 }, null);
    try T.expectEqual(@as(u8, 1), source(s, .{ .m = fuzz }).?.output);
    try T.expectEqual(split.id, source(s, .{ .m = fuzz }).?.from);
    try T.expect(split.setNamed("NEXT", 5));
    const chorus = try s.load(i, .{ .kind = .chorus701 }, null);
    const b = s.patch.find(source(s, .{ .m = chorus }).?.from).?;
    try T.expectEqual(fuzz.id, source(s, .{ .m = b }).?.from);
    try T.expect(split.setNamed("NEXT", 0));
    const echo = try s.load(i, .{ .kind = .tide_relay80 }, null);
    const ret = s.patch.find(source(s, .{ .m = echo }).?.from).?;
    try T.expectEqual(Module.Kind.board_return, ret.kind);
    const right = s.patch.find(source(s, .{ .m = ret, .input = 1 }).?.from).?;
    try T.expectEqual(chorus.id, source(s, .{ .m = right }).?.from);
    const Project = @import("project.zig");
    const bytes = try Project.write(T.allocator, s);
    defer T.allocator.free(bytes);
    const copy = try Project.read(T.allocator, 44100, bytes);
    defer copy.destroy();
    try T.expectEqual(s.patch.cables.items.len, copy.patch.cables.items.len);
    try T.expectEqual(chorus.id, source(copy, .{ .m = copy.patch.find(right.id).? }).?.from);
    try copy.removeModule(chorus.id);
    try T.expectEqual(b.id, source(copy, .{ .m = copy.patch.find(right.id).? }).?.from);
}

test "pedalboard keeps the whole bus at the front and leaves manual key cables alone" {
    const T = std.testing;
    const s = try Session.create(T.allocator, 48000);
    defer s.destroy();
    const i = try s.addTrack(.audio);
    const j = try s.addTrack(.audio);
    const master = s.strips.items.len;
    const split = try s.load(master, .{ .kind = .board_split }, null);
    const repeat = try s.load(master, .{ .kind = .board_split }, null);
    try T.expectEqual(split.id, repeat.id);
    const gain = try s.load(master, .{ .kind = .boost701 }, null);
    try T.expectEqual(gain.id, source(s, .{ .m = split }).?.from);
    for ([_]usize{ i, j }) |k| {
        for (s.patch.cables.items) |c| {
            if (c.from == s.strips.items[k].channel.id and c.to == gain.id) break;
        } else return error.MissingBusInput;
    }
    try T.expectError(error.DisconnectBoardB, s.removeModule(split.id));
    const echo = try s.load(master, .{ .kind = .tide_relay80 }, null);
    const key = Patch.Cable{ .from = s.strips.items[i].channel.id, .output = 0, .to = echo.id, .input = 1 };
    try s.connect(key);
    _ = try s.load(master, .{ .kind = .fuzz702 }, null);
    try T.expect(source(s, .{ .m = echo, .input = 1 }).?.same(key));
}

test "pedalboard Auto keeps Cinder X in front of both sends and stereo delays and ensembles after the return" {
    const T = std.testing;
    const s = try Session.create(T.allocator, 48000);
    defer s.destroy();
    const i = try s.addTrack(.audio);
    const split = try s.load(i, .{ .kind = .board_split }, null);
    const drive = try s.load(i, .{ .kind = .cinder_x }, null);
    const delay = try s.load(i, .{ .kind = .spiral_d2 }, null);
    const chorus = try s.load(i, .{ .kind = .velvet_sky80 }, null);
    try T.expectEqual(drive.id, source(s, .{ .m = split }).?.from);
    const ret = s.patch.find(source(s, .{ .m = delay }).?.from).?;
    try T.expectEqual(Module.Kind.board_return, ret.kind);
    try T.expectEqual(delay.id, source(s, .{ .m = chorus }).?.from);
}
