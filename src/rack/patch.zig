//! The editable patch, and the plan the audio thread follows.
//!
//! A plan runs modules in the order their cables point. Modules in a feedback
//! loop form a group that runs one frame at a time. The one cable that closes
//! the loop delivers the frame before, so a loop costs exactly one sample.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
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
/// Plans that still use the module keep it alive.
pub fn remove(p: *Patch, id: u32) void {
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
pub const Edge = struct { from: *Module, output: u8, input: u8, inside: bool, late: bool };
pub const Node = struct { module: *Module, edges: []Edge, wiring: u64 };
pub const Group = struct { nodes: []Node, loop: bool };
pub const Plan = struct {
    arena: std.heap.ArenaAllocator,
    serial: u64 = 0,
    groups: []Group = &.{},
    outputs: []*Module = &.{},
    tracks: []*Module = &.{},
    inputs: Module.Inputs = undefined,

    /// Main thread, once the audio thread is done with it.
    pub fn destroy(p: *Plan) void {
        for (p.groups) |g| for (g.nodes) |n| n.module.release();
        const parent = p.arena.child_allocator;
        p.arena.deinit();
        parent.destroy(p);
    }
    /// Audio thread. Adds up to `sig.block` frames to `out`.
    pub fn run(p: *Plan, ctx: *const sig.Context, out: []sig.Pair) void {
        for (p.groups) |g| {
            // Everything in a loop has as many voices as what enters it.
            // Otherwise voices could circle after their source is gone.
            var voices: usize = 1;
            for (g.nodes) |n| for (n.edges) |e| {
                if (!e.inside) voices = @max(voices, e.from.out[e.output].count());
            };
            p.inputs.voices = voices;
            if (g.loop) {
                for (0..ctx.frames) |i| for (g.nodes) |n| p.step(n, ctx, i, i + 1);
            } else for (g.nodes) |n| p.step(n, ctx, 0, ctx.frames);
        }
        for (p.groups) |g| for (g.nodes) |n| n.module.finish(ctx.frames);
        for (p.outputs) |m| for (out[0..ctx.frames], m.out[0].audio.data[0][0..ctx.frames]) |*a, b| {
            a.* += b;
        };
    }
    /// Audio thread, instead of `run` while nothing sounds. Clips still arrive.
    pub fn rest(p: *Plan) void {
        for (p.tracks) |t| t.state.track.idle();
        for (p.groups) |g| for (g.nodes) |n| n.module.level.store(0, .monotonic);
    }
    fn step(p: *Plan, n: Node, ctx: *const sig.Context, from: usize, to: usize) void {
        const in = &p.inputs;
        const poly = Module.poly(n.module.kind);
        in.rewired = n.module.wiring != n.wiring;
        n.module.wiring = n.wiring;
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
            if (items[v].kind == .track) try tracks.append(a, items[v]);
            if (items[v].kind == .out) try outputs.append(a, items[v]);
        }
        g.* = .{ .nodes = nodes, .loop = loop };
    }
    for (items) |m| m.refs += 1;
    plan.groups = groups;
    plan.outputs = outputs.items;
    plan.tracks = tracks.items;
    return plan;
}
fn fed(p: *const Patch, id: u32) bool {
    for (p.cables.items) |c| if (c.to == id) return true;
    return false;
}
