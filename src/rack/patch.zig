//! The editable patch, and the plan the audio thread follows.
//!
//! A plan runs modules in the order their cables point. Modules in a feedback
//! loop form a group that runs one frame at a time. The one cable that closes
//! the loop delivers the frame before, so a loop costs exactly one sample.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Drum = @import("drum.zig");
const Patch = @This();

pub const Cable = struct { from: u32, output: u8, to: u32, input: u8 };
pub const max_modules = 256;

alloc: std.mem.Allocator,
rate: f32,
modules: std.ArrayList(*Module) = .empty,
cables: std.ArrayList(Cable) = .empty,
last_id: u32 = 0,

pub fn deinit(p: *Patch) void {
    for (p.modules.items) |m| m.release();
    p.modules.deinit(p.alloc);
    p.cables.deinit(p.alloc);
}
pub fn add(p: *Patch, kind: Module.Kind) !*Module {
    if (p.modules.items.len == max_modules) return error.TooManyModules;
    const m = try Module.create(p.alloc, kind, p.last_id + 1, p.rate);
    errdefer m.release();
    try p.modules.append(p.alloc, m);
    p.last_id += 1;
    return m;
}
/// Puts a synth on a pad of a drum rack, or clears the pad. It is a module
/// like any other, but has no jacks and leaves together with the rack.
pub fn setPad(p: *Patch, rack: *const Module, pad: u8, kind: ?Module.Kind) !?*Module {
    std.debug.assert(rack.kind == .drums and pad < Drum.pads);
    const old = p.onPad(rack.id, pad);
    const m = if (kind) |k| try p.add(k) else null;
    if (old) |o| p.remove(o.id);
    if (m) |x| {
        x.parent = rack.id;
        x.pad = pad;
    }
    return m;
}
pub fn onPad(p: *const Patch, rack: u32, pad: u8) ?*Module {
    for (p.modules.items) |m| if (m.parent == rack and m.pad == pad) return m;
    return null;
}
/// Plans that still use the module keep it alive.
pub fn remove(p: *Patch, id: u32) void {
    for (0..Drum.pads) |pad| if (p.onPad(id, @intCast(pad))) |m| p.remove(m.id);
    const i = p.indexOf(id) orelse return;
    p.modules.orderedRemove(i).release();
    var k: usize = 0;
    while (k < p.cables.items.len) {
        const c = p.cables.items[k];
        if (c.from == id or c.to == id) _ = p.cables.orderedRemove(k) else k += 1;
    }
}
pub fn find(p: *const Patch, id: u32) ?*Module {
    return p.modules.items[p.indexOf(id) orelse return null];
}
fn indexOf(p: *const Patch, id: u32) ?usize {
    for (p.modules.items, 0..) |m, i| if (m.id == id) return i;
    return null;
}
pub fn connect(p: *Patch, from: *const Module, output: u8, to: *const Module, input: u8) !void {
    const a = Module.describe(from.kind).out;
    const b = Module.describe(to.kind).in;
    if (output >= a.len or input >= b.len) return error.NoSuchPort;
    if (!a[output].type.feeds(b[input].type)) return error.TypeMismatch;
    const cable = Cable{ .from = from.id, .output = output, .to = to.id, .input = input };
    var notes: usize = 0;
    for (p.cables.items) |c| {
        if (std.meta.eql(c, cable)) return error.AlreadyConnected;
        if (c.to == to.id and c.input == input) notes += 1;
    }
    if (b[input].type == .notes and notes == Module.Inputs.max_notes) return error.TooManyCables;
    try p.cables.append(p.alloc, cable);
}
pub fn disconnect(p: *Patch, cable: Cable) void {
    for (p.cables.items, 0..) |c, i| if (std.meta.eql(c, cable)) {
        _ = p.cables.orderedRemove(i);
        return;
    };
}

/// `inside` a loop. `late` if it closes one.
pub const Edge = struct { from: *Module, output: u8, input: u8, inside: bool, late: bool, order: usize = 0 };
/// Where an output leads.
const Way = struct { to: *Node, input: u8 };
pub const Node = struct {
    module: *Module,
    edges: []Edge,
    wiring: u64,
    ways: []Way = &.{},
    pads: *const [Drum.pads]?*Module = &@splat(null),
    /// Position in the plan.
    order: usize = 0,
    loop: bool = false,
    /// The voices that somebody hears, and the block for which that is known.
    wanted: u8 = 0,
    known: u64 = 0,
};
pub const Group = struct { nodes: []Node, loop: bool };
pub const Plan = struct {
    arena: std.heap.ArenaAllocator,
    serial: u64 = 0,
    groups: []Group = &.{},
    outputs: []*Module = &.{},
    tracks: []*Module = &.{},
    inputs: Module.Inputs = undefined,
    block: u64 = 0,

    /// Main thread, once the audio thread is done with it.
    pub fn destroy(p: *Plan) void {
        for (p.groups) |g| for (g.nodes) |n| n.module.release();
        const parent = p.arena.child_allocator;
        p.arena.deinit();
        parent.destroy(p);
    }
    /// Audio thread. Adds up to `sig.block` frames to `out`.
    pub fn run(p: *Plan, ctx: *const sig.Context, out: []sig.Pair) void {
        p.block += 1;
        for (p.groups) |g| {
            // The rack runs what stands on its pads.
            if (g.nodes[0].module.parent != 0) continue;
            // Everything in a loop has as many voices as what enters it.
            // Otherwise voices could circle after their source is gone.
            var voices: usize = 1;
            for (g.nodes) |n| for (n.edges) |e| {
                if (!e.inside) voices = @max(voices, e.from.out[e.output].count());
            };
            p.inputs.voices = voices;
            if (g.loop) {
                for (0..ctx.frames) |i| for (g.nodes) |*n| p.step(n, ctx, i, i + 1);
            } else for (g.nodes) |*n| p.step(n, ctx, 0, ctx.frames);
        }
        for (p.groups) |g| for (g.nodes) |n| if (n.module.parent == 0) n.module.finish(ctx.frames);
        for (p.outputs) |m| for (out[0..ctx.frames], m.out[0].audio.data[0][0..ctx.frames]) |*a, b| {
            a.* += b;
        };
    }
    /// Audio thread, instead of `run` while nothing sounds. Clips still arrive.
    pub fn rest(p: *Plan) void {
        for (p.tracks) |t| t.state.track.idle();
        for (p.groups) |g| for (g.nodes) |n| n.module.level.store(0, .monotonic);
    }
    /// The voices of a module that reach something audible in this block. All
    /// of them if that cannot be told yet, for `now` is how far the plan got.
    fn wants(p: *Plan, n: *Node, now: usize) u8 {
        if (n.loop) return 0xff;
        if (n.known == p.block) return n.wanted;
        n.known = p.block;
        n.wanted = 0;
        for (n.ways) |w| n.wanted |= switch (w.to.module.kind) {
            .amp => if (w.to.loop or w.input != 0) 0xff else opened(w.to, now) & p.wants(w.to, now),
            else => |kind| if (Module.heavy(kind)) p.wants(w.to, now) else 0xff,
        };
        return n.wanted;
    }
    fn opened(amp: *const Node, now: usize) u8 {
        var sources: [8]*const sig.Signal = undefined;
        var n: usize = 0;
        for (amp.edges) |e| if (e.input == 1) {
            if (n == sources.len or e.order >= now) return 0xff;
            sources[n] = &e.from.out[e.output];
            n += 1;
        };
        return amp.module.opens(sources[0..n]);
    }
    fn step(p: *Plan, n: *Node, ctx: *const sig.Context, from: usize, to: usize) void {
        const in = &p.inputs;
        const poly = Module.poly(n.module.kind);
        in.rewired = n.module.wiring != n.wiring;
        n.module.wiring = n.wiring;
        in.asleep = 0;
        in.loop = n.loop;
        in.pads = n.pads;
        if (Module.heavy(n.module.kind)) {
            const wanted = p.wants(n, n.order);
            in.asleep = if (in.voices == 1 and wanted != 0) 0 else ~wanted;
        }
        in.note_count = 0;
        in.count = @splat(0);
        for (n.edges) |e| {
            const have = e.from.out[e.output].count();
            // A module that adds voices up takes them as they come.
            const want = if (have > 1 and poly) in.voices else have;
            in.count[e.input] = @max(in.count[e.input], want);
        }
        for (0..Module.max_in) |k| for (0..in.count[k]) |v| @memset(in.values[k][v][from..to], sig.both(0));
        for (n.edges) |e| switch (e.from.out[e.output]) {
            .notes => |*notes| {
                in.notes[in.note_count] = notes;
                in.note_count += 1;
            },
            else => {
                const source = &e.from.out[e.output];
                const have = source.count();
                const fill = in.count[e.input];
                // One voice reaches all of them. Where voices are added up
                // instead, it must only arrive once.
                const spread = have == 1 and poly;
                for (0..if (spread) fill else @min(have, fill)) |v| {
                    const u = if (spread) 0 else v;
                    for (in.values[e.input][v][from..to], from..) |*x, i| {
                        x.* += if (!e.late) source.at(u, i) else if (i == 0) e.from.tail[e.output][u] else source.at(u, i - 1);
                    }
                }
            },
        };
        n.module.process(in, ctx, from, to);
    }
};

/// Tarjan's strongly connected components. They come out in reverse order of
/// flow, and the walk also numbers the modules within each loop.
const Walk = struct {
    p: *const Patch,
    count: u32 = 0,
    order: u32 = 0,
    index: [max_modules]u32 = @splat(0),
    low: [max_modules]u32 = @splat(0),
    /// Modules that finish the walk later run earlier.
    done: [max_modules]u32 = @splat(0),
    group: [max_modules]u32 = @splat(0),
    groups: u32 = 0,
    stack: [max_modules]u16 = undefined,
    depth: usize = 0,
    fn visit(w: *Walk, v: usize) void {
        w.count += 1;
        w.index[v] = w.count;
        w.low[v] = w.count;
        w.stack[w.depth] = @intCast(v);
        w.depth += 1;
        for (w.p.cables.items) |c| {
            if (c.from != w.p.modules.items[v].id) continue;
            const to = w.p.indexOf(c.to).?;
            if (w.index[to] == 0) {
                w.visit(to);
                w.low[v] = @min(w.low[v], w.low[to]);
            } else if (w.group[to] == 0) w.low[v] = @min(w.low[v], w.index[to]);
        }
        w.order += 1;
        w.done[v] = w.order;
        if (w.low[v] != w.index[v]) return;
        w.groups += 1;
        while (true) {
            w.depth -= 1;
            const top = w.stack[w.depth];
            w.group[top] = w.groups;
            if (top == v) break;
        }
    }
};

/// Main thread. The result is independent of later edits to the patch.
pub fn compile(p: *const Patch) !*Plan {
    const items = p.modules.items;
    var w = Walk{ .p = p };
    // Begin at the sources, so that a loop is entered where signal enters it.
    for (0..2) |pass| for (items, 0..) |m, v| {
        if (w.index[v] == 0 and (pass == 1 or !p.fed(m.id))) w.visit(v);
    };
    for (p.cables.items) |c| {
        const a = p.indexOf(c.from).?;
        const b = p.indexOf(c.to).?;
        const notes = Module.describe(items[a].kind).out[c.output].type == .notes;
        if (notes and w.group[a] == w.group[b]) return error.NoteLoop;
    }
    const plan = try p.alloc.create(Plan);
    errdefer p.alloc.destroy(plan);
    plan.* = .{ .arena = .init(p.alloc) };
    errdefer plan.arena.deinit();
    const a = plan.arena.allocator();
    const groups = try a.alloc(Group, w.groups);
    var outputs: std.ArrayList(*Module) = .empty;
    var tracks: std.ArrayList(*Module) = .empty;
    for (groups, 0..) |*g, k| {
        const id = w.groups - k;
        var members: std.ArrayList(u16) = .empty;
        for (0..items.len) |v| if (w.group[v] == id) try members.append(a, @intCast(v));
        std.mem.sort(u16, members.items, &w, struct {
            fn before(walk: *Walk, x: u16, y: u16) bool {
                return walk.done[x] > walk.done[y];
            }
        }.before);
        const nodes = try a.alloc(Node, members.items.len);
        var loop = false;
        for (nodes, members.items) |*n, v| {
            var edges: std.ArrayList(Edge) = .empty;
            var wiring: u64 = 0;
            for (p.cables.items) |c| {
                if (c.to != items[v].id) continue;
                const u = p.indexOf(c.from).?;
                const inside = w.group[u] == id;
                loop = loop or inside;
                try edges.append(a, .{ .from = items[u], .output = c.output, .input = c.input, .inside = inside, .late = inside and w.done[u] <= w.done[v] });
                if (items[u].out[c.output] == .notes) wiring +%= (@as(u64, c.from) << 8 | c.output) *% 0x9e3779b97f4a7c15;
            }
            n.* = .{ .module = items[v], .edges = edges.items, .wiring = wiring };
            if (items[v].kind == .drums) {
                const pads = try a.create([Drum.pads]?*Module);
                pads.* = @splat(null);
                for (items) |m| if (m.parent == items[v].id) {
                    pads[m.pad] = m;
                };
                n.pads = pads;
            }
            if (items[v].kind == .track) try tracks.append(a, items[v]);
            if (items[v].kind == .out) try outputs.append(a, items[v]);
        }
        for (nodes) |*n| n.loop = loop;
        g.* = .{ .nodes = nodes, .loop = loop };
    }
    try arrange(a, groups);
    for (items) |m| m.refs += 1;
    plan.groups = groups;
    plan.outputs = outputs.items;
    plan.tracks = tracks.items;
    return plan;
}
/// Puts light modules as early as their cables allow. When an oscillator's turn
/// comes, the envelopes that decide whether anyone hears it are known.
fn arrange(a: std.mem.Allocator, groups: []Group) !void {
    const Info = struct { group: usize, node: *Node };
    var info: std.AutoHashMapUnmanaged(*Module, Info) = .empty;
    for (groups, 0..) |g, i| for (g.nodes) |*n| try info.put(a, n.module, .{ .group = i, .node = n });
    const waiting = try a.alloc(usize, groups.len);
    @memset(waiting, 0);
    for (groups, 0..) |g, i| for (g.nodes) |*n| for (n.edges) |*e| {
        const from = info.get(e.from).?;
        if (from.group != i) waiting[i] += 1;
        const ways = try a.alloc(Way, from.node.ways.len + 1);
        @memcpy(ways[0..from.node.ways.len], from.node.ways);
        ways[from.node.ways.len] = .{ .to = n, .input = e.input };
        from.node.ways = ways;
    };
    const sorted = try a.alloc(Group, groups.len);
    const taken = try a.alloc(bool, groups.len);
    @memset(taken, false);
    var order: usize = 0;
    for (sorted) |*out| {
        var best: ?usize = null;
        for (groups, 0..) |g, i| {
            if (taken[i] or waiting[i] > 0) continue;
            const light = for (g.nodes) |n| {
                if (Module.heavy(n.module.kind)) break false;
            } else true;
            if (light) {
                best = i;
                break;
            }
            if (best == null) best = i;
        }
        const i = best.?;
        taken[i] = true;
        out.* = groups[i];
        for (out.nodes) |*n| {
            order += 1;
            n.order = order;
            for (n.ways) |w| {
                const to = info.get(w.to.module).?.group;
                if (to != i) waiting[to] -= 1;
            }
        }
    }
    @memcpy(groups, sorted);
    for (groups) |g| for (g.nodes) |*n| for (n.edges) |*e| {
        e.order = info.get(e.from).?.node.order;
    };
}
fn fed(p: *const Patch, id: u32) bool {
    for (p.cables.items) |c| if (c.to == id) return true;
    return false;
}
