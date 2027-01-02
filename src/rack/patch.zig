//! The editable patch, and the plan the audio thread follows.
//!
//! A plan runs modules in the order their cables point. Modules in a feedback
//! loop form a group that runs one frame at a time. The one cable that closes
//! the loop delivers the frame before, so a loop costs exactly one sample.
//! Audio tracks record after everything else has run. So a cable that leads back
//! to one, as from the master, only takes the sound there and closes no loop.
//!
//! Notes that a cable brings to a MIDI track wait there for the next block, as if
//! somebody had played them on a keyboard.
//!
//! Some effects and plug-ins look ahead, so their sound comes late. Whatever
//! meets it further on is held back for as long, and then all is in time again.
//! Only inside a loop nothing waits, for that would make the loop longer.
//!
//! The clips that play also move knobs, anywhere in the rack. That happens once
//! in every block, and in time with what each module hears. After them the macros
//! move theirs, and where both want a knob, the macro has it.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Drum = @import("drum.zig");
const Load = @import("load.zig");
const Curves = @import("curves.zig");
const Macros = Module.Macros;
pub const Rein = Macros.Rein;
const Patch = @This();

pub const Cable = struct {
    from: u32,
    output: u8,
    to: u32,
    input: u8,
    muted: bool = false,
    /// Signed percent of the control's travel per unit of CV.
    depth: i16 = 100,

    pub fn same(a: Cable, b: Cable) bool {
        return a.from == b.from and a.output == b.output and a.to == b.to and a.input == b.input;
    }
    pub fn validDepth(c: Cable) bool {
        return c.depth == 100 or (c.input >= Module.cv_base and c.depth >= -100 and c.depth <= 100);
    }
    fn scale(c: Cable) f32 {
        return @as(f32, @floatFromInt(c.depth)) / 100;
    }
};
pub const max_modules = 2048;

alloc: std.mem.Allocator,
rate: f32,
modules: std.ArrayList(*Module) = .empty,
/// Main-thread lookup hint for the editor's many cable walks. IDs can be
/// sparse or collide after imports. Always verify the actual ID before use.
by_id: [max_modules]u16 = @splat(0),
cables: std.ArrayList(Cable) = .empty,
/// What the macros lead.
reins: std.ArrayList(Rein) = .empty,
last_id: u32 = 0,
/// Nobody waits for its sound, because it goes to a file.
offline: bool = false,

pub fn deinit(p: *Patch) void {
    for (p.modules.items) |m| m.release();
    p.modules.deinit(p.alloc);
    p.cables.deinit(p.alloc);
    p.reins.deinit(p.alloc);
}
pub fn add(p: *Patch, kind: Module.Kind) !*Module {
    if (p.modules.items.len == max_modules) return error.TooManyModules;
    const m = try Module.create(p.alloc, kind, p.last_id + 1, p.rate);
    errdefer m.release();
    m.offline = p.offline;
    try p.modules.append(p.alloc, m);
    p.last_id += 1;
    p.by_id[m.id % max_modules] = @intCast(p.modules.items.len - 1);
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
    rack.state.drums.markPad(pad, m != null);
    return m;
}
pub fn onPad(p: *const Patch, rack: u32, pad: u8) ?*Module {
    for (p.modules.items) |m| if (m.parent == rack and m.pad == pad) return m;
    return null;
}
/// Plans that still use the module keep it alive.
pub fn remove(p: *Patch, id: u32) void {
    var i = p.indexOf(id) orelse return;
    const m = p.modules.items[i];
    // A pad cannot itself own children. Avoid rescanning the entire rack
    // for every removed voice, and reacquire the index after any removals.
    if (m.kind == .drums) {
        for (0..Drum.pads) |pad| if (p.onPad(id, @intCast(pad))) |child| p.remove(child.id);
        i = p.indexOf(id).?;
    }
    if (m.kind == .courier) m.state.courier.arm(false);
    if (m.kind == .plugin) m.state.plugin.dismissEditor();
    p.modules.orderedRemove(i).release();
    p.reindex(i);
    var k: usize = 0;
    while (k < p.cables.items.len) {
        const c = p.cables.items[k];
        if (c.from == id or c.to == id) _ = p.cables.orderedRemove(k) else k += 1;
    }
    k = 0;
    while (k < p.reins.items.len) {
        const r = &p.reins.items[k];
        if (r.from == id or r.to == id) _ = p.reins.orderedRemove(k) else k += 1;
    }
}
/// A macro leads a setting from now on, and nobody else does.
pub fn lead(p: *Patch, r: Rein) !void {
    const from = p.find(r.from) orelse return error.NoSuchModule;
    const to = p.find(r.to) orelse return error.NoSuchModule;
    if (from.kind != .macros or r.macro >= Macros.count or from == to or !to.movable(r.index)) return error.CannotLead;
    if (p.leader(r.to, r.index)) |old| {
        old.* = r;
        return;
    }
    if (p.reins.items.len == Macros.most) return error.TooManyReins;
    try p.reins.append(p.alloc, r);
}
/// The rein of a setting, if a macro leads it.
pub fn leader(p: *const Patch, id: u32, index: usize) ?*Rein {
    return for (p.reins.items) |*r| {
        if (r.holds(id, index)) break r;
    } else null;
}
pub fn unlead(p: *Patch, id: u32, index: usize) void {
    for (p.reins.items, 0..) |*r, i| if (r.holds(id, index)) {
        _ = p.reins.orderedRemove(i);
        return;
    };
}
pub fn find(p: *const Patch, id: u32) ?*Module {
    return p.modules.items[p.indexOf(id) orelse return null];
}
pub fn reindex(p: *Patch, first: usize) void {
    for (p.modules.items[first..], first..) |m, i| p.by_id[m.id % max_modules] = @intCast(i);
}
pub fn indexOf(p: *const Patch, id: u32) ?usize {
    const at = p.by_id[id % max_modules];
    if (at < p.modules.items.len and p.modules.items[at].id == id) return at;
    for (p.modules.items, 0..) |m, i| if (m.id == id) return i;
    return null;
}
pub fn connect(p: *Patch, from: *const Module, output: u8, to: *const Module, input: u8) !void {
    return p.join(from, to, .{ .from = from.id, .output = output, .to = to.id, .input = input });
}
pub fn connectCable(p: *Patch, cable: Cable) !void {
    return p.join(p.find(cable.from) orelse return error.NoSuchPort, p.find(cable.to) orelse return error.NoSuchPort, cable);
}
fn join(p: *Patch, from: *const Module, to: *const Module, cable: Cable) !void {
    if (cable.output >= from.about.out.len or !cable.validDepth()) return error.NoSuchPort;
    const src = from.about.out[cable.output].type;
    const dst = to.inputType(cable.input) orelse return error.NoSuchPort;
    if (!src.feeds(dst) or (cable.input >= Module.cv_base and src != .cv)) return error.TypeMismatch;
    var notes: usize = 0;
    for (p.cables.items) |c| {
        if (c.same(cable)) return error.AlreadyConnected;
        if (c.to == to.id and c.input == cable.input) notes += 1;
    }
    if (dst == .notes and notes == Module.Inputs.max_notes) return error.TooManyCables;
    try p.cables.append(p.alloc, cable);
}
/// After the ends of cables were moved, two of them may have become the same. One stays.
pub fn untwin(p: *Patch) void {
    var i: usize = 0;
    next: while (i < p.cables.items.len) {
        for (p.cables.items[0..i]) |*c| if (c.same(p.cables.items[i])) {
            if (c.muted) c.* = p.cables.items[i];
            _ = p.cables.orderedRemove(i);
            continue :next;
        };
        i += 1;
    }
}
pub fn disconnect(p: *Patch, cable: Cable) void {
    for (p.cables.items, 0..) |c, i| if (c.same(cable)) {
        _ = p.cables.orderedRemove(i);
        return;
    };
}

/// `inside` a loop. `late` if it closes one.
pub const Policy = struct {
    live: bool = false,
    direct: u32 = 0,
    budget_ms: u32 = 10,
};
pub const Edge = struct {
    saved: u32 = 0,
    from: *Module,
    output: u8,
    input: u8,
    inside: bool,
    late: bool,
    order: usize = 0,
    line: ?*Line = null,
    /// The topology stays immutable while a performer changes depth.
    amount: ?*std.atomic.Value(f32) = null,

    /// Keep native inputs in their original order, then group incoming CV by
    /// target so the audio thread can sum it without a scratch allocation.
    fn byTarget(_: void, left: Edge, right: Edge) bool {
        return @max(left.input, Module.cv_base - 1) < @max(right.input, Module.cv_base - 1);
    }
};
/// Where an output leads, and whether the sound is held back on the way.
const Way = struct { output: u8, to: *Node, input: u8, held: bool };
/// Holds the sound of a cable back.
const Line = struct {
    const reserve = 2048;
    const fade = 64;
    /// Both plans retain their modules. Numbers alone can repeat in a new song.
    from: *const Module,
    to: *const Module,
    output: u8,
    input: u8,
    /// Frames.
    wait: usize,
    /// A ring for each voice, one after the other.
    data: []sig.Pair = &.{},
    voices: usize,
    /// Where the next block goes, and how long the last one was.
    at: usize = 0,
    last: usize = 0,
    // A single writer feeds both read positions during a transition.
    filled: usize = 0,
    old_wait: usize = 0,
    left: usize = 0,
    before: usize = 0,
    held: [sig.voices]sig.Pair = @splat(@splat(0)),
    hold_left: usize = 0,
    hold_before: usize = 0,

    fn init(a: std.mem.Allocator, to: *const Module, e: *const Edge, wait: usize) !*Line {
        const l = try a.create(Line);
        const many = multi(e);
        const voices: usize = if (many) sig.voices else 1;
        l.* = .{ .from = e.from, .output = e.output, .to = to, .input = e.input, .wait = wait, .voices = voices };
        return l;
    }
    fn multi(e: *const Edge) bool {
        return Module.poly(e.from.kind) or e.from.kind == .voices or e.from.kind == .confluence;
    }
    fn less(_: void, x: *const Line, y: *const Line) bool {
        if (x.from != y.from) return @intFromPtr(x.from) < @intFromPtr(y.from);
        if (x.to != y.to) return @intFromPtr(x.to) < @intFromPtr(y.to);
        if (x.output != y.output) return x.output < y.output;
        return x.input < y.input;
    }
    fn size(l: *const Line) usize {
        return l.data.len / l.voices;
    }
    fn push(l: *Line, from: *const sig.Signal, frames: usize) void {
        const n = l.size();
        for (0..l.voices) |v| for (0..frames) |i| {
            l.data[v * n + (l.at + i) % n] = if (v < from.count()) from.at(v, i) else sig.both(0);
        };
        l.hold_before = l.hold_left;
        l.hold_left -|= frames;
        const warming = l.wait -| l.filled;
        l.before = l.left + if (l.left > 0) warming else 0;
        l.left -|= frames -| warming;
        l.filled = @min(n, l.filled + frames);
        l.at = (l.at + frames) % n;
        l.last = frames;
    }
    /// What arrives with this frame of the last block.
    fn get(l: *const Line, voice: usize, i: usize) sig.Pair {
        if (voice >= l.voices) return sig.both(0);
        const n = l.size();
        const at = l.at + 2 * n - l.last + i;
        const sample = l.data[voice * n + (at - l.wait) % n];
        if (i >= l.before) return sample;
        var previous = l.data[voice * n + (at - l.old_wait) % n];
        if (i < l.hold_before) {
            const blend: f32 = @floatFromInt(l.hold_before - i);
            previous += (l.held[voice] - previous) * sig.both(blend / fade);
        }
        const remain: f32 = @floatFromInt(@min(fade, l.before - i));
        return sample + (previous - sample) * sig.both(remain / fade);
    }
    /// A new line, which has not been used yet, takes over from an old one.
    fn follow(l: *Line, old: *const Line) void {
        const n = l.size();
        const m = old.size();
        const both = @min(n, m, reserve + sig.block);
        const from = (old.at + m - both) % m;
        const first = @min(both, m - from);
        for (0..@min(l.voices, old.voices)) |v| {
            const to = l.data[v * n ..][n - both .. n];
            @memcpy(to[0..first], old.data[v * m + from ..][0..first]);
            @memcpy(to[first..], old.data[v * m ..][0 .. both - first]);
        }
    }
};
pub const Node = struct {
    meter: Load.Meter = .{},
    worker_frames: u32 = 0,
    module: *Module,
    edges: []Edge,
    /// Number of edges going to native jacks. The rest go to settings.
    native: usize,
    wiring: u64,
    ways: []Way = &.{},
    pads: *const [Drum.pads]?*Module = &@splat(null),
    /// Position in the plan.
    order: usize = 0,
    /// How many frames what comes in is behind the song, and what goes out.
    late: u32 = 0,
    ready: u32 = 0,
    loop: bool = false,
    /// Its jacks that have a cable, one bit for each of the first eight.
    fed: u8 = 0,
    /// Connected per-pad processor outputs, beyond the public bus jacks.
    drum_taps: u128 = 0,
    /// An audio track records it.
    tapped: bool = false,
    /// The voices that somebody hears, and the block for which that is known.
    wanted: u8 = 0,
    /// Headwaters has a second, independently controlled audio input.
    wanted_b: u8 = 0,
    known: u64 = 0,

    /// Parameter CV follows the same block clock as automation. A shared knob
    /// takes the mean of a polyphonic source, without adding voices to the
    /// instrument. Dedicated pitch, gate and audio-rate jacks stay per voice.
    fn controls(n: *const Node, frames: usize) void {
        const edges = n.edges[n.native..];
        var sum: f32 = 0;
        for (edges, 0..) |e, i| {
            const source = &e.from.out[e.output];
            if (e.line) |l| l.push(source, frames);
            const count = source.count();
            var level: f32 = 0;
            for (0..count) |v| {
                const sample = if (e.line) |l| l.get(v, 0) else if (e.late) e.from.tail[e.output][v] else source.at(v, 0);
                if (std.math.isFinite(sample[0])) level += sample[0];
            }
            if (count > 0) sum += e.amount.?.load(.monotonic) * (level / @as(f32, @floatFromInt(count)));
            if (i + 1 == edges.len or edges[i + 1].input != e.input) {
                n.module.modulate(e.input - Module.cv_base, sum);
                sum = 0;
            }
        }
    }
    fn releaseControls(n: *const Node) void {
        for (n.edges[n.native..]) |e| n.module.modulate(e.input - Module.cv_base, 0);
    }
};
pub const Group = struct {
    nodes: []Node,
    loop: bool,
    paired: bool = false,
    fn independent(g: Group) bool {
        if (g.loop or g.nodes.len != 1) return false;
        const n = g.nodes[0];
        if (n.module.parent != 0 or Module.heavy(n.module.kind)) return false;
        // No shared destinations, transport writes, demand traversal or host calls.
        return switch (n.module.kind) {
            .consus7_lpf, .consus7_formant, .consus7_ring, .consus7_vca, .limiter, .delay => true,
            else => false,
        };
    }
};
extern fn dispatch_apply_f(n: usize, queue: ?*anyopaque, ctx: ?*anyopaque, work: *const fn (?*anyopaque, usize) callconv(.c) void) void;
const PairWork = struct {
    plan: *Plan,
    context: *const sig.Context,
    first: usize,
    fn run(raw: ?*anyopaque, index: usize) callconv(.c) void {
        const job: *const PairWork = @ptrCast(@alignCast(raw.?));
        const p = job.plan;
        const n = &p.groups[job.first + index].nodes[0];
        const inputs = if (index == 0) &p.inputs else p.spare_inputs.?;
        inputs.voices = 1;
        for (n.edges[0..n.native]) |e| inputs.voices = @max(inputs.voices, e.from.out[e.output].count());
        p.stepWith(n, job.context, 0, job.context.frames, inputs);
    }
};
/// An audio track and what leads to it, which is so many frames behind the song.
const Tap = struct { tape: *Module, edges: []Edge, late: u32 = 0 };
/// A MIDI track and the notes that lead to it, with how far each is behind the song.
pub const Feed = struct { track: *Module, edges: []Edge, late: []u32 };
/// A module whose knobs a clip can move, and how many frames what it hears is
/// behind the song.
const Seat = struct { module: *Module, late: u32 };
/// A rein with both of its ends, and where the macro was in the last block.
const Pull = struct { rein: Rein, from: *Module, to: *Module, last: f32 = std.math.nan(f32) };
pub const Plan = struct {
    policy: Policy = .{},
    arena: std.heap.ArenaAllocator,
    serial: u64 = 0,
    groups: []Group = &.{},
    outputs: []*Module = &.{},
    tracks: []*Module = &.{},
    /// Those that play instruments outside.
    loopers: []*Module = &.{},
    pigeons: []*Module = &.{},
    couriers: []*Module = &.{},
    taps: []Tap = &.{},
    feeds: []Feed = &.{},
    /// All tracks that play clips, and all modules. Both by their numbers.
    players: []*Module = &.{},
    seats: []Seat = &.{},
    arrivals: []const u32 = &.{},
    pulls: []Pull = &.{},
    lines: []*Line = &.{},
    // Includes zero-delay inputs retained for a future lookahead change.
    storage: []*Line = &.{},
    rate: f32 = 0,
    /// How many frames the output is behind the song.
    late: u32 = 0,
    inputs: Module.Inputs = undefined,
    spare_inputs: ?*Module.Inputs = null,
    block: u64 = 0,

    /// Only on a private bounce copy, before its first render. Synchronous
    /// dispatch joins both jobs before the serial fan-in reads their outputs.
    pub fn prepareBounce(p: *Plan) void {
        if (@import("builtin").os.tag != .macos or p.spare_inputs != null) return;
        var i = p.tracks.len;
        while (i + 1 < p.groups.len) : (i += 1) {
            const a = &p.groups[i];
            const b = p.groups[i + 1];
            if (!a.independent() or !b.independent()) continue;
            // Groups are topologically sorted. Include modulation cables.
            for (b.nodes[0].edges) |edge| {
                if (edge.from == a.nodes[0].module) break;
            } else {
                if (p.spare_inputs == null) p.spare_inputs = p.arena.allocator().create(Module.Inputs) catch return;
                a.paired = true;
                i += 1;
            }
        }
    }
    /// Keep the rings outside the arena so ownership can move between plans.
    /// Only this index is sorted. Signal summation follows the original edges.
    fn prepareLines(p: *Plan) !void {
        const parent = p.arena.child_allocator;
        std.mem.sort(*Line, p.storage, {}, Line.less);
        for (p.storage, 0..) |l, i| {
            l.data = parent.alloc(sig.Pair, l.voices * (@max(l.wait, Line.reserve) + sig.block)) catch |err| {
                for (p.storage[0..i]) |ready| parent.free(ready.data);
                return err;
            };
            @memset(l.data, sig.both(0));
        }
    }
    /// Main thread, once the audio thread is done with it.
    pub fn destroy(p: *Plan) void {
        for (p.groups) |g| for (g.nodes) |n| n.module.release();
        const parent = p.arena.child_allocator;
        for (p.storage) |l| parent.free(l.data);
        p.arena.deinit();
        parent.destroy(p);
    }
    /// Main thread. The next control block hears the new depth. No plan
    /// allocation, graph publication or device restart while dragging.
    pub fn setDepth(p: *const Plan, c: Cable) void {
        for (p.groups) |g| for (g.nodes) |*n| {
            if (n.module.id != c.to) continue;
            for (n.edges[n.native..]) |*e| {
                if (e.input == c.input and e.from.id == c.from and e.output == c.output) {
                    e.amount.?.store(c.scale(), .monotonic);
                    return;
                }
            }
            return;
        };
    }
    /// Audio thread. Adds up to `sig.block` frames to `out`.
    pub fn run(p: *Plan, context: *const sig.Context, out: []sig.Pair) void {
        p.runProfile(context, out, 0);
    }
    pub fn runProfile(p: *Plan, context: *const sig.Context, out: []sig.Pair, stamp: u32) void {
        var local = context.*;
        const ctx = &local;
        const sample = stamp != 0 and p.block % 16 == 0 and context.frames != 0;
        p.block += 1;
        for (p.taps) |*x| x.tape.state.tape.look(ctx);
        var completed = false;
        for (p.groups, 0..) |g, k| {
            if (completed) {
                completed = false;
                continue;
            }
            // The tracks come first, so it is known what they play in this block.
            if (k == p.tracks.len) {
                p.lead(ctx);
                for (p.outputs) |m| if (m.kind == .out) {
                    for (&local.vca, 1..) |*v, i| v.* = m.heard(i);
                    break;
                };
            }
            if (@import("builtin").os.tag == .macos and g.paired) {
                var job = PairWork{ .plan = p, .context = ctx, .first = k };
                dispatch_apply_f(2, null, &job, PairWork.run);
                completed = true;
                continue;
            }
            // The rack runs what stands on its pads.
            if (g.nodes[0].module.parent != 0) continue;
            // Everything in a loop has as many voices as what enters it.
            // Otherwise voices could circle after their source is gone.
            var voices: usize = 1;
            for (g.nodes) |n| for (n.edges[0..n.native]) |e| {
                if (!e.inside) voices = @max(voices, e.from.out[e.output].count());
            };
            p.inputs.voices = voices;
            if (sample) {
                if (g.loop) {
                    // Rotate one measured frame through the feedback loop. Never
                    // call the timer at every sample or replay a stateful node.
                    const at: usize = @intCast(((p.block - 1) / 16) % ctx.frames);
                    for (0..at) |i| for (g.nodes) |*n| p.step(n, ctx, i, i + 1);
                    for (g.nodes) |*n| p.timed(n, ctx, at, at + 1, stamp);
                    for (at + 1..ctx.frames) |i| for (g.nodes) |*n| p.step(n, ctx, i, i + 1);
                } else for (g.nodes) |*n| p.timed(n, ctx, 0, ctx.frames, stamp);
            } else if (g.loop) {
                for (0..ctx.frames) |i| for (g.nodes) |*n| p.step(n, ctx, i, i + 1);
            } else for (g.nodes) |*n| p.step(n, ctx, 0, ctx.frames);
            // Another sound has begun in the middle of the block.
            if (g.nodes[0].module.kind == .tape) if (g.nodes[0].module.state.tape.anew) p.ride(g.nodes[0].module, ctx, ctx.frames);
        }
        for (p.groups) |g| for (g.nodes) |n| if (n.module.parent == 0) n.module.finish(ctx.frames);
        for (p.taps) |*x| p.tap(x, ctx);
        for (p.feeds) |*x| {
            const t = x.track.state.track;
            for (x.edges, x.late) |*e, late_by| t.feed(&e.from.out[e.output].notes, late_by + @as(u32, @intCast(ctx.frames)));
        }
        for (p.outputs) |m| {
            const sound = m.out[0].audio.data[0][0..ctx.frames];
            if (m.kind == .outward) {
                if (ctx.sides) |s| s.add(@intCast(m.get(0)), sound);
            } else for (out[0..ctx.frames], sound) |*a, b| {
                a.* += b;
            }
        }
    }
    /// Gives an audio track what arrives at its jack, with all voices together.
    fn tap(p: *Plan, x: *const Tap, ctx: *const sig.Context) void {
        const frames = ctx.frames;
        const t = x.tape.state.tape;
        const all = p.inputs.values[0][0][0..frames];
        @memset(all, sig.both(0));
        for (x.edges) |e| {
            const source = &e.from.out[e.output];
            if (e.line) |l| l.push(source, frames);
            for (0..source.count()) |v| for (all, 0..) |*y, i| {
                y.* += if (e.line) |l| l.get(v, i) else source.at(v, i);
            };
        }
        var peak = @as(f32, @bitCast(t.level.load(.monotonic))) * 0.99;
        for (all) |y| peak = @max(peak, @reduce(.Max, @abs(y)));
        t.level.store(@bitCast(peak), .monotonic);
        t.capture(all);
        t.retro.push(ctx, all, t.behind.load(.monotonic));
    }
    /// The clips move their knobs, and those that none moves any more go back to
    /// where the hand has put them.
    fn lead(p: *Plan, ctx: *const sig.Context) void {
        for (p.players) |m| p.ride(m, ctx, switch (m.state) {
            .tape => |t| t.turn orelse ctx.frames,
            else => ctx.frames,
        });
        // Song lanes follow the transport across clips, gaps and loop turns.
        // They take priority over clip lanes targeting the same knob.
        if (ctx.arrangement) |lanes| {
            var i = lanes.firstKnob();
            while (lanes.from(i)) |curve| : (i += curve.len) {
                const k = lanes.knobOf(curve[0].wheel);
                const x = p.seat(k.id) orelse continue;
                if (!x.module.movable(k.index)) continue;
                const r = &x.module.rides[k.index];
                if (!ctx.playing) {
                    r.block = p.block;
                    continue;
                }
                if (ctx.jump) _ = r.hand.cmpxchgStrong(.was, .away, .monotonic, .monotonic);
                const at = ctx.localAt(fl(ctx.frames - 1) - fl(x.late)) + epsilon;
                x.module.ride(k.index, Curves.shareOf(Curves.at(curve, @max(0, at))), p.block, 0);
            }
        }
        for (p.pulls) |*x| p.pull(x);
        for (p.seats) |*x| if (x.module.ridden) {
            const at = ctx.at(fl(ctx.frames - 1) - fl(x.late)) + epsilon;
            var left = false;
            for (x.module.rides, 0..) |*r, i| {
                // What is late keeps them until it hears the end of the clip.
                const waits_on = r.block == p.block or ctx.playing and for (p.players) |m| {
                    if (m.id == r.by) break at < reel(m).since;
                } else false;
                if (waits_on) left = true else x.module.free(i);
            }
            x.module.ridden = left;
        };
    }
    /// A macro moves what it leads. Whoever has turned that by hand keeps it until the
    /// macro moves again.
    fn pull(p: *Plan, x: *Pull) void {
        if (x.from.off.load(.monotonic)) return;
        const now = x.from.state.macros.at(x.from, x.rein.macro);
        if (@abs(now - x.last) > 0.0005) _ = x.to.rides[x.rein.index].hand.cmpxchgStrong(.was, .away, .monotonic, .monotonic);
        // So a slow way adds up as well.
        if (!(@abs(now - x.last) <= 0.0005)) x.last = now;
        x.to.ride(x.rein.index, x.rein.at(now), p.block, x.from.id);
    }
    /// What the clip of a track does with the knobs up to a frame of this block.
    /// A knob has to be there before the notes that begin together with it, so it
    /// goes at once to where it is by then.
    fn ride(p: *Plan, m: *Module, ctx: *const sig.Context, to: usize) void {
        const t = reel(m);
        defer switch (m.state) {
            inline .track, .tape => |x| x.anew = false,
            else => {},
        };
        if (!t.rides) return;
        var i = t.curves.firstKnob();
        while (t.curves.from(i)) |curve| : (i += curve.len) {
            const knob = t.curves.knobOf(curve[0].wheel);
            const x = p.seat(knob.id) orelse continue;
            if (!x.module.movable(knob.index)) continue;
            const r = &x.module.rides[knob.index];
            // Nobody holds on to it any more.
            if (t.anew) _ = r.hand.cmpxchgStrong(.was, .away, .monotonic, .monotonic);
            const at = ctx.at(fl(to) - 1 - fl(x.late)) - t.origin + epsilon;
            // Where the song stands still, so do the knobs. And what is late still
            // hears what came before this clip.
            if (!ctx.playing or at < t.since - t.origin and x.module.led(knob.index) != null) {
                r.block = p.block;
                continue;
            }
            const local = if (t.loops) @mod(@max(0, at), t.long) else std.math.clamp(at, 0, t.long);
            x.module.ride(knob.index, Curves.shareOf(Curves.at(curve, local)), p.block, m.id);
        }
    }
    /// Audio thread.
    pub fn moduleOf(p: *const Plan, id: u32) ?*Module {
        return if (p.seat(id)) |x| x.module else null;
    }
    fn seat(p: *const Plan, id: u32) ?*Seat {
        var lo: usize = 0;
        var hi = p.seats.len;
        while (lo < hi) {
            const mid = (lo + hi) / 2;
            if (p.seats[mid].module.id < id) lo = mid + 1 else hi = mid;
        }
        return if (lo < p.seats.len and p.seats[lo].module.id == id) &p.seats[lo] else null;
    }
    pub fn contains(p: *const Plan, m: *const Module) bool {
        const found = p.seat(m.id) orelse return false;
        return found.module == m;
    }
    /// Whether it belongs to another song, with a master of its own.
    pub fn strange(p: *const Plan, other: *const Plan) bool {
        return p.outputs.len > 0 and other.outputs.len > 0 and p.outputs[0] != other.outputs[0];
    }
    /// Both indexes were sorted at compile time. No allocation or reclamation
    /// on the audio thread, even when plans in between were never played.
    fn carryLines(p: *Plan, old: *const Plan) void {
        if (p.rate != old.rate) return;
        const a = p.arena.child_allocator;
        const b = old.arena.child_allocator;
        const movable = a.ptr == b.ptr and a.vtable == b.vtable;
        var i: usize = 0;
        for (p.storage) |l| {
            // If a newly delayed branch has no history, play it straight
            // through while the ring warms, then join at the new read head.
            if (l.wait != 0 and old.contains(l.from) and old.contains(l.to)) l.left = Line.fade;
            while (i < old.storage.len and Line.less({}, old.storage[i], l)) i += 1;
            if (i == old.storage.len) continue;
            const prior = old.storage[i];
            if (Line.less({}, l, prior)) continue;
            i += 1;
            if (l.voices != prior.voices) continue;
            const swap = movable and l.size() == prior.size();
            const available = if (swap) prior.filled else @min(prior.filled, l.size(), Line.reserve + sig.block);
            // Capture the last emitted sample BEFORE swapping storage. For
            // rapid edits or a very long old tap, decay to the direct signal
            // over one block while the new ring fills.
            if (prior.wait != l.wait and (prior.left != 0 or prior.wait + sig.block > l.size() or prior.wait > available) and prior.last > 0) {
                l.hold_left = Line.fade;
                for (0..l.voices) |v| l.held[v] = prior.get(v, prior.last - 1);
            }
            if (swap) {
                std.mem.swap([]sig.Pair, &l.data, &prior.data);
                l.at = prior.at;
                l.last = prior.last;
                l.filled = prior.filled;
            } else {
                l.follow(prior);
                l.filled = @min(prior.filled, l.size(), Line.reserve + sig.block);
            }
            if (prior.wait == l.wait) {
                l.left = prior.left;
                l.old_wait = prior.old_wait;
                l.hold_left = prior.hold_left;
                l.held = prior.held;
            } else {
                l.left = Line.fade;
                l.old_wait = if (l.hold_left > 0) 0 else prior.wait;
            }
        }
    }
    /// Audio thread, once before the first `run`. A module can come back after
    /// it was away, and must not go on with what was happening then.
    pub fn enter(p: *Plan, before: ?*const Plan) void {
        if (before) |old| for (old.groups) |g| for (g.nodes) |*n| n.releaseControls();
        if (before) |old| {
            p.carryLines(old);
            p.block = old.block;
        }
        // Both are in the order of their numbers. There may have been plans in
        // between that never played.
        const there: []const Seat = if (before) |old| old.seats else &.{};
        var k: usize = 0;
        for (p.seats) |*x| {
            const m = x.module;
            while (k < there.len and there[k].module.id < m.id) k += 1;
            if (k < there.len and there[k].module == m) continue;
            m.wiring = std.math.maxInt(u64);
            for (0..m.rides.len) |i| m.free(i);
            switch (m.state) {
                inline .track, .tape => |t| t.fresh = true,
                else => {},
            }
        }
    }
    /// Audio thread, instead of `run` while nothing sounds. Clips still arrive.
    pub fn rest(p: *Plan) void {
        for (p.tracks) |t| t.state.track.idle();
        for (p.groups) |g| for (g.nodes) |n| {
            n.releaseControls();
            if (n.module.kind == .tape) n.module.state.tape.idle();
            n.module.level.store(0, .monotonic);
        };
        p.block += 1;
        p.lead(&.{ .rate = 1, .tempo = 0, .playing = false, .jump = false, .position = 0, .increment = 0, .frames = 1 });
    }
    /// The voices of a module that reach something audible in this block. All
    /// of them if that cannot be told yet, for `now` is how far the plan got.
    fn wants(p: *Plan, n: *Node, now: usize) u8 {
        if (n.loop or n.tapped) return 0xff;
        if (n.known == p.block) return n.wanted;
        n.known = p.block;
        n.wanted = 0;
        // One on the same chip shuts out what the chip itself makes.
        const own = if (Module.heavy(n.module.kind)) Module.shutter(n.module.kind) else null;
        for (n.ways) |w| {
            // Infra runs independently of the two noise audio outputs. Its
            // downstream sample-and-hold still clocks when no gate is open.
            if (n.module.kind == .consus7_random and w.output == 2) continue;
            const there = p.listener(w, now);
            n.wanted |= if (w.output == 0 and own != null) there & opened(n, own.?, now) else there;
        }
        return n.wanted;
    }
    fn listener(p: *Plan, w: Way, now: usize) u8 {
        // A later block or a turn through a feedback loop may need all voices.
        if (w.held or w.to.loop) return 0xff;
        const kind = w.to.module.kind;
        // Follow only same-card paths to a known closing amplifier. These
        // processors still run, including their clocks, memory and tails.
        // Keep unrecognized taps, bypass paths and feedback conservative.
        switch (kind) {
            .pales3_mirage,
            .pales3_trace,
            .pales3_glow,
            .pales3_orbit,
            .pales3_prism,
            .consus7_ring,
            .consus7_mixer,
            .consus7_lpf,
            .consus7_formant,
            .mn_relay,
            .mn_filter,
            .rm_bus,
            .rm_sum,
            .rm_poles,
            .rm_modes,
            .pr_mix,
            .pr_filter,
            .ap_window,
            .vu_vector,
            .vu_fold,
            .vu_twin,
            => return if (w.input >= Module.cv_base) 0xff else p.wants(w.to, now),
            .consus7_vca => if (w.input == 0 or w.input == 2) return opened(w.to, w.input + 1, now),
            .ap_return => if (w.input < 4) return opened(w.to, 4 + w.input / 2, now),
            .rm_gain => if (w.input < 2 or w.input == 3) return cabinetGate(w.to, 2, 4, 4, now),
            .pr_amp => if (w.input == 0) return cabinetGate(w.to, 1, 2, 2, now),
            .vu_gate => if (w.input == 0) return cabinetGate(w.to, 1, 3, null, now),
            else => {},
        }
        if (kind == .headwaters and w.input < 2) return p.headwaters(w.to, w.input, now);
        if (Module.heavy(kind)) return p.wants(w.to, now);
        if (w.input != 0) return 0xff;
        const jack = Module.shutter(kind) orelse return 0xff;
        return opened(w.to, jack, now) & p.wants(w.to, now);
    }
    /// Cache both paths together. Out hears both, Linear hears A and Curve
    /// hears B. Only a cable at B breaks the internal connection from A.
    fn headwaters(p: *Plan, n: *Node, input: u8, now: usize) u8 {
        if (n.known != p.block) {
            n.known = p.block;
            var a: u8 = if (n.tapped) 0xff else 0;
            var b = a;
            for (n.ways) |w| {
                const there = p.listener(w, now);
                if (w.output != 2) a |= there;
                if (w.output != 1) b |= there;
            }
            n.wanted = if (a == 0) 0 else a & opened(n, 2, now);
            n.wanted_b = if (b == 0) 0 else b & opened(n, 3, now);
            for (n.edges[0..n.native]) |e| {
                if (e.input == 1) break;
            } else n.wanted |= n.wanted_b;
        }
        return if (input == 0) n.wanted else n.wanted_b;
    }
    /// Slewed gains still pass sound after their controlling CV falls.
    /// A bias, trim or open cable may supply gain without a key.
    fn cabinetGate(amp: *const Node, jack: u8, extra: u3, bias: ?usize, now: usize) u8 {
        const m = amp.module;
        for (amp.edges[0..amp.native]) |e| if (e.input == extra) return 0xff;
        if (bias) |index| {
            if (m.heard(index) > 0 or m.smooth[index] > 0) return 0xff;
            for (amp.edges[amp.native..]) |e| if (e.input == Module.cv_base + index) return 0xff;
        }
        var mask = opened(amp, jack, now);
        if (mask == 0xff) return mask;
        for (0..sig.voices) |i| {
            const tail = switch (m.state) {
                .primo1 => |x| x.lanes[i].gain > 1e-8,
                .romulus1 => |x| x.lanes[i].cell[0].cv_smooth > 1e-8 or x.lanes[i].cell[1].cv_smooth > 1e-8,
                .vulcan => |x| x.lanes[i].level > 0 or x.lanes[i].smooth > 1e-8,
                else => unreachable,
            };
            if (tail) mask |= @as(u8, 1) << @intCast(i);
        }
        return mask;
    }
    fn opened(amp: *const Node, jack: u8, now: usize) u8 {
        var sources: [8]*const sig.Signal = undefined;
        var n: usize = 0;
        for (amp.edges[0..amp.native]) |e| if (e.input == jack) {
            if (n == sources.len or e.order >= now or (e.line != null and e.line.?.wait != 0)) return 0xff;
            sources[n] = &e.from.out[e.output];
            n += 1;
        };
        return amp.module.opens(sources[0..n]);
    }
    fn timed(p: *Plan, n: *Node, ctx: *const sig.Context, from: usize, to: usize, stamp: u32) void {
        const began = Load.now();
        p.step(n, ctx, from, to);
        n.meter.publish(stamp, Load.now() -| began, to - from, ctx.rate);
    }
    fn step(p: *Plan, n: *Node, ctx: *const sig.Context, from: usize, to: usize) void {
        p.stepWith(n, ctx, from, to, &p.inputs);
    }
    fn stepWith(p: *Plan, n: *Node, ctx: *const sig.Context, from: usize, to: usize, in: *Module.Inputs) void {
        const poly = Module.poly(n.module.kind);
        in.rewired = n.module.wiring != n.wiring;
        n.module.wiring = n.wiring;
        if (n.module.state == .zones) n.module.state.zones.fed = n.fed;
        if (n.module.state == .drums) {
            const kit = n.module.state.drums;
            kit.fed = n.fed;
            var retired = kit.taps & ~n.drum_taps;
            while (retired != 0) : (retired &= retired - 1) {
                const port = Drum.tap(@ctz(retired));
                n.module.tail[port][0] = sig.both(0);
                @memset(&n.module.out[port].audio.data[0], sig.both(0));
            }
            kit.taps = n.drum_taps;
        }
        in.asleep = 0;
        in.loop = n.loop;
        in.pads = n.pads;
        if (Module.heavy(n.module.kind)) {
            const wanted = p.wants(n, n.order);
            in.asleep = if (in.voices == 1 and wanted != 0) 0 else ~wanted;
        }
        in.note_count = 0;
        in.part_count = 0;
        const jacks = n.module.about.in.len;
        @memset(in.count[0..jacks], 0);
        const ports = n.edges[0..n.native];
        if (from == 0 and n.native != n.edges.len) n.controls(ctx.frames);
        for (ports) |e| {
            const have = e.from.out[e.output].count();
            // A module that adds voices up takes them as they come.
            const want = if (have > 1 and poly) in.voices else have;
            in.count[e.input] = @max(in.count[e.input], want);
        }
        for (0..jacks) |k| for (0..in.count[k]) |v| @memset(in.values[k][v][from..to], sig.both(0));
        const mixes = n.module.kind == .console;
        for (ports) |e| switch (e.from.out[e.output]) {
            .notes => |*notes| {
                in.notes[in.note_count] = notes;
                in.note_count += 1;
            },
            else => {
                const source = &e.from.out[e.output];
                if (e.line) |l| if (from == 0) l.push(source, ctx.frames);
                const have = source.count();
                const part: ?*[sig.block]sig.Pair = if (mixes and e.input == 0) in.part(@as(u64, e.from.id) << 8 | e.output, from, to) else null;
                const fill = in.count[e.input];
                // One voice reaches all of them. Where voices are added up
                // instead, it must only arrive once.
                const spread = have == 1 and poly;
                for (0..if (spread) fill else @min(have, fill)) |v| {
                    const u = if (spread) 0 else v;
                    for (in.values[e.input][v][from..to], from..) |*x, i| {
                        const y = if (e.line) |l| l.get(u, i) else if (!e.late) source.at(u, i) else if (i == 0) e.from.tail[e.output][u] else source.at(u, i - 1);
                        x.* += y;
                        if (part) |to_there| to_there[i] += y;
                    }
                }
            },
        };
        if (n.late == 0) return n.module.process(in, ctx, from, to);
        // Whatever keeps time with the song has to do so with what it hears.
        var own = ctx.*;
        if (ctx.playing and ctx.past != null) {
            const was = ctx.past.?.ago(fl(n.late));
            own.position = was.position;
            own.shift = was.timeline.shift;
            own.leap = was.timeline.leap;
            own.cycle_from = was.timeline.cycle_from;
            own.cycle_to = was.timeline.cycle_to;
            own.round = if (own.cycle_to > own.cycle_from and own.place() >= fl(own.cycle_from) and own.place() < fl(own.cycle_to)) own.cycle_from else null;
            own.history_offset = n.late;
            own.increment = if (was.slope == 0) was.increment else (@import("tempo.zig").Span{ .bpm = was.tempo, .slope = was.slope }).ticks(fl(ctx.frames) / ctx.rate) / fl(ctx.frames);
            own.tempo = was.tempo;
            own.slope = was.slope;
        } else own.position = ctx.at(-fl(n.late));
        n.module.process(in, &own, from, to);
    }
};

/// What a track of either kind plays.
const Reel = struct { curves: *const Curves, origin: f64, since: f64, long: f64, loops: bool, rides: bool, anew: bool };
fn reel(m: *const Module) Reel {
    switch (m.state) {
        inline .track, .tape => |t| {
            const c = t.clip;
            return .{ .curves = &c.curves, .origin = @floatFromInt(t.origin), .since = t.came, .long = @floatFromInt(c.length()), .loops = if (@hasField(@TypeOf(c.*), "loop")) c.loop else true, .rides = t.rides.load(.monotonic), .anew = t.anew };
        },
        else => unreachable,
    }
}
/// Ticks. Larger than any rounding, much smaller than a frame.
const epsilon = 0.000001;
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}

/// Scratch index for the active patch. Resolve sparse module IDs once and
/// keep both adjacency lists in document order, including recorder taps.
const Wire = struct {
    cable: *const Cable,
    from: u16,
    to: u16,
    loose: bool = false,
};
const Ports = struct {
    incoming: []*const Wire,
    outgoing: []*const Wire,
    live: usize = 0,
};
const Routing = struct {
    wires: []Wire,
    ports: []Ports,

    fn init(a: std.mem.Allocator, p: *const Patch) !Routing {
        const items = p.modules.items;
        var ids: std.AutoHashMapUnmanaged(u32, u16) = .empty;
        try ids.ensureTotalCapacity(a, @intCast(items.len));
        for (items, 0..) |m, i| ids.putAssumeCapacity(m.id, @intCast(i));
        const Count = struct { in: usize = 0, out: usize = 0 };
        const counts = try a.alloc(Count, items.len);
        @memset(counts, .{});
        const wires = try a.alloc(Wire, p.cables.items.len);
        for (wires, p.cables.items) |*w, *c| {
            w.* = .{
                .cable = c,
                .from = ids.get(c.from) orelse return error.NoSuchPort,
                .to = ids.get(c.to) orelse return error.NoSuchPort,
            };
            counts[w.from].out += 1;
            counts[w.to].in += 1;
        }
        const ports = try a.alloc(Ports, items.len);
        var refs = try a.alloc(*const Wire, 2 * wires.len);
        for (ports, counts) |*port, *count| {
            const end = count.in + count.out;
            port.* = .{ .incoming = refs[0..count.in], .outgoing = refs[count.in..end] };
            refs = refs[end..];
            count.* = .{};
        }
        for (wires) |*w| {
            ports[w.from].outgoing[counts[w.from].out] = w;
            ports[w.to].incoming[counts[w.to].in] = w;
            counts[w.from].out += 1;
            counts[w.to].in += 1;
        }
        return .{ .wires = wires, .ports = ports };
    }

    /// Whether this cable closes a path through the current graph.
    fn closes(r: Routing, wire: *const Wire) bool {
        var seen = std.StaticBitSet(max_modules).empty;
        var queue: [max_modules]u16 = undefined;
        var n: usize = 1;
        var k: usize = 0;
        queue[0] = wire.to;
        seen.set(wire.to);
        while (k < n) : (k += 1) {
            if (queue[k] == wire.from) return true;
            for (r.ports[queue[k]].outgoing) |w| {
                if (w.loose or seen.isSet(w.to)) continue;
                seen.set(w.to);
                queue[n] = w.to;
                n += 1;
            }
        }
        return false;
    }
};

/// Tarjan's strongly connected components. They come out in reverse order of
/// flow, and the walk also numbers the modules within each loop.
const Walk = struct {
    ports: []const Ports,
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
        for (w.ports[v].outgoing) |wire| {
            if (wire.loose) continue;
            const to = wire.to;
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
    return p.compileWith(.{});
}
pub fn compileWith(p: *const Patch, policy: Policy) !*Plan {
    const cold = for (p.modules.items) |m| {
        if (m.cold) break true;
    } else false;
    const muted = for (p.cables.items) |c| {
        if (c.muted) break true;
    } else false;
    var arena = std.heap.ArenaAllocator.init(p.alloc);
    defer arena.deinit();
    const scratch = arena.allocator();
    // Keep disabled cables in the editable patch. Exclude them before
    // computing feedback loops, latency, MIDI ownership and frozen paths.
    var active = p.*;
    if (muted) {
        active.cables = .empty;
        for (p.cables.items) |c| if (!c.muted) try active.cables.append(scratch, c);
    }
    if (cold) active = try active.awake(scratch);
    const plan = try build(&active, scratch, if (p.offline) .{} else policy);
    // Swaps, slices and undo can change pad membership without setPad.
    // Refresh only after a successful build, including frozen kits omitted
    // from the audio plan. Only old projects use this editor-side mask.
    for (p.modules.items) |rack| if (rack.kind == .drums and rack.get(Drum.legacy) != 0) {
        rack.state.drums.assigned = 0;
        for (p.modules.items) |m| if (m.parent == rack.id) rack.state.drums.markPad(m.pad, true);
    };
    return plan;
}
/// The same patch without what is frozen: the cold channels, and whatever leads to them
/// and to nothing else. It only lives as long as the lists that it is made of.
fn awake(p: *const Patch, a: std.mem.Allocator) !Patch {
    const items = p.modules.items;
    var cold = std.StaticBitSet(max_modules).empty;
    for (items, 0..) |m, i| cold.setValue(i, m.cold);
    var rests = cold;
    for ([_]bool{ true, false }) |first| {
        // First all that leads there, and then nothing of that which leads elsewhere too.
        var grows = true;
        while (grows) {
            grows = false;
            for (p.cables.items) |c| {
                const from = p.indexOf(c.from).?;
                const to = p.indexOf(c.to).?;
                if (cold.isSet(from) or rests.isSet(from) == first or rests.isSet(to) != first) continue;
                rests.setValue(from, first);
                grows = true;
            }
        }
    }
    var q = Patch{ .alloc = p.alloc, .rate = p.rate, .last_id = p.last_id, .offline = p.offline };
    for (items, 0..) |m, i| {
        const home = if (m.parent != 0) p.indexOf(m.parent) orelse i else i;
        if (!rests.isSet(home)) try q.modules.append(a, m);
    }
    for (p.cables.items) |c| if (q.indexOf(c.from) != null and q.indexOf(c.to) != null) try q.cables.append(a, c);
    for (p.reins.items) |r| if (q.indexOf(r.from) != null and q.indexOf(r.to) != null) try q.reins.append(a, r);
    q.reindex(0);
    return q;
}
fn build(p: *const Patch, scratch: std.mem.Allocator, policy: Policy) !*Plan {
    const items = p.modules.items;
    const routing = try Routing.init(scratch, p);
    // Each recorder return is cut in cable order. Validate all MIDI returns
    // before removing any of them, so a loop across two tracks is rejected.
    for (routing.wires) |*wire| {
        if (items[wire.to].kind == .tape and routing.closes(wire)) wire.loose = true;
    }
    for (routing.wires) |*wire| {
        if (items[wire.to].kind == .track and routing.closes(wire)) return error.NoteLoop;
    }
    for (routing.wires) |*wire| {
        if (items[wire.to].kind == .track) wire.loose = true;
        if (!wire.loose) routing.ports[wire.to].live += 1;
    }
    var w = Walk{ .ports = routing.ports };
    // Begin at the sources, so that a loop is entered where signal enters it.
    for (0..2) |pass| for (routing.ports, 0..) |port, v| {
        if (w.index[v] == 0 and (pass == 1 or port.live == 0)) w.visit(v);
    };
    for (routing.wires) |wire| {
        if (wire.loose or w.group[wire.from] != w.group[wire.to]) continue;
        if (items[wire.from].out[wire.cable.output] == .notes) return error.NoteLoop;
    }
    const plan = try p.alloc.create(Plan);
    errdefer p.alloc.destroy(plan);
    plan.* = .{ .policy = policy, .arena = .init(p.alloc), .rate = p.rate };
    errdefer plan.arena.deinit();
    const a = plan.arena.allocator();
    const groups = try a.alloc(Group, w.groups);
    var outputs: std.ArrayList(*Module) = .empty;
    var tracks: std.ArrayList(*Module) = .empty;
    var loopers: std.ArrayList(*Module) = .empty;
    var pigeons: std.ArrayList(*Module) = .empty;
    var couriers: std.ArrayList(*Module) = .empty;
    var taps: std.ArrayList(Tap) = .empty;
    var feeds: std.ArrayList(Feed) = .empty;
    // Each member goes straight to its component. Sorting only the members
    // inside a loop preserves the walk's sample-by-sample execution order.
    const components = try scratch.alloc(std.ArrayList(u16), w.groups);
    @memset(components, .empty);
    for (0..items.len) |v| try components[w.groups - w.group[v]].append(scratch, @intCast(v));
    for (groups, components, 0..) |*g, members, k| {
        const id = w.groups - k;
        std.mem.sort(u16, members.items, &w, struct {
            fn before(walk: *Walk, x: u16, y: u16) bool {
                return walk.done[x] > walk.done[y];
            }
        }.before);
        const nodes = try a.alloc(Node, members.items.len);
        var loop = false;
        for (nodes, members.items) |*n, v| {
            const port = routing.ports[v];
            const edges = try a.alloc(Edge, port.live);
            var used: usize = 0;
            var native: usize = 0;
            var wiring: u64 = 0;
            for (port.incoming) |wire| {
                if (wire.loose) continue;
                const c = wire.cable;
                const u = wire.from;
                const inside = w.group[u] == id;
                loop = loop or inside;
                var edge = Edge{ .from = items[u], .output = c.output, .input = c.input, .inside = inside, .late = inside and w.done[u] <= w.done[v] };
                if (c.input < Module.cv_base) {
                    native += 1;
                } else {
                    const amount = try a.create(std.atomic.Value(f32));
                    amount.* = .init(c.scale());
                    edge.amount = amount;
                }
                edges[used] = edge;
                used += 1;
                if (items[u].out[c.output] == .notes) wiring +%= (@as(u64, c.from) << 8 | c.output) *% 0x9e3779b97f4a7c15;
            }
            if (native != edges.len) std.mem.sort(Edge, edges, {}, Edge.byTarget);
            n.* = .{ .module = items[v], .edges = edges, .native = native, .wiring = wiring };
            for (port.outgoing) |wire| {
                n.tapped = n.tapped or wire.loose;
                if (items[v].kind == .drums and wire.cable.output >= Drum.outputs.len) {
                    n.drum_taps |= @as(u128, 1) << @intCast(wire.cable.output - Drum.outputs.len);
                } else if (wire.cable.output < 8) n.fed |= @as(u8, 1) << @intCast(wire.cable.output);
            }
            if (items[v].kind == .drums) {
                const pads = try a.create([Drum.pads]?*Module);
                pads.* = @splat(null);
                for (items) |m| if (m.parent == items[v].id) {
                    pads[m.pad] = m;
                };
                n.pads = pads;
            }
            if (items[v].kind == .track or items[v].kind == .tape) {
                const in = try a.alloc(Edge, port.incoming.len);
                for (port.incoming, in) |wire, *edge| {
                    const c = wire.cable;
                    edge.* = .{ .from = items[wire.from], .output = c.output, .input = c.input, .inside = false, .late = false };
                    if (items[v].kind == .track) n.wiring +%= (@as(u64, c.from) << 8 | c.output) *% 0x9e3779b97f4a7c15;
                }
                if (items[v].kind == .track) {
                    try tracks.append(a, items[v]);
                    if (in.len > 0) try feeds.append(a, .{ .track = items[v], .edges = in, .late = try a.alloc(u32, in.len) });
                } else try taps.append(a, .{ .tape = items[v], .edges = in });
            }
            if (items[v].kind == .loop_loom) try loopers.append(a, items[v]);
            if (items[v].kind == .pigeon) try pigeons.append(a, items[v]);
            if (items[v].kind == .courier) try couriers.append(a, items[v]);
            if (items[v].kind == .out or items[v].kind == .outward) try outputs.append(a, items[v]);
        }
        for (nodes) |*n| n.loop = loop;
        g.* = .{ .nodes = nodes, .loop = loop };
    }
    plan.outputs = outputs.items;
    plan.tracks = tracks.items;
    plan.loopers = loopers.items;
    plan.pigeons = pigeons.items;
    plan.couriers = couriers.items;
    plan.taps = taps.items;
    plan.feeds = feeds.items;
    try hold(a, scratch, plan, groups);
    try arrange(a, scratch, groups);
    try seatAll(a, plan, groups);
    const pulls = try a.alloc(Pull, p.reins.items.len);
    for (pulls, p.reins.items) |*x, r| x.* = .{ .rein = r, .from = p.find(r.from).?, .to = p.find(r.to).? };
    plan.pulls = pulls;
    try plan.prepareLines();
    for (items) |m| m.refs += 1;
    plan.groups = groups;
    return plan;
}
/// Changes as soon as a module takes more or less time than before, and then
/// others have to be held back.
pub fn lateness(p: *const Patch) u64 {
    var sum: u64 = 0;
    for (p.modules.items) |m| sum = (sum ^ m.late()) *% 0x100000001b3 +% m.id;
    return sum;
}
/// Works out how far behind the song everything is, and holds back what would
/// be too early where several sounds meet. The groups come in order of flow.
fn hold(a: std.mem.Allocator, scratch: std.mem.Allocator, plan: *Plan, groups: []const Group) !void {
    var h = Hold{ .a = a, .policy = plan.policy };
    // What leaves by another output comes last, for it waits for the master.
    for ([_]bool{ false, true }) |last| for (groups) |g| {
        if (last != ends(groups, g)) continue;
        var most: u32 = if (last) plan.late else 0;
        // An audio track plays its clips in time, whatever comes in meanwhile.
        if (g.nodes[0].module.kind != .tape) {
            for (g.nodes) |*n| most = @max(most, h.latest(n.edges));
            for (g.nodes) |*n| try h.wait(n.module, n.edges, most);
        }
        for (g.nodes) |*n| {
            n.late = most;
            // In a loop, what counts is the first time around.
            for (n.edges) |*e| if (e.inside and !e.late and e.from.out[e.output] != .notes) {
                n.late = @max(n.late, h.late.get(e.from).?);
            };
            const block: u32 = if (g.loop and n.module.kind == .plugin) sig.block else 0;
            n.ready = n.late + n.module.late() + block;
            if (n.module.kind == .plugin) {
                if (n.module.state.plugin.core) |core| if (core == .live) {
                    n.worker_frames = @min(n.ready - n.late - block, core.live.lookahead);
                };
            }
            try h.late.put(scratch, n.module, n.ready);
            if (n.ready > n.late or n.module.kind == .plugin or n.module.kind == .send_return or n.module.kind == .limiter or h.changes(n.edges)) try h.adjustable.put(scratch, n.module, {});
            if (n.module.kind == .out) plan.late = @max(plan.late, n.ready);
        }
    };
    for (plan.taps) |*t| {
        t.late = h.latest(t.edges);
        try h.wait(t.tape, t.edges, t.late);
    }
    for (plan.feeds) |*x| for (x.edges, x.late) |*e, *y| {
        y.* = h.late.get(e.from).?;
    };
    plan.lines = h.lines.items;
    plan.storage = h.storage.items;
}
/// It goes to the outputs of the device, and nothing in the rack comes after it.
fn ends(groups: []const Group, g: Group) bool {
    if (g.loop or g.nodes[0].module.kind != .outward) return false;
    for (groups) |other| for (other.nodes) |*n| for (n.edges) |*e| {
        if (e.from == g.nodes[0].module) return false;
    };
    return true;
}
const Hold = struct {
    policy: Policy,
    a: std.mem.Allocator,
    /// How many frames the output of each module is behind.
    late: std.AutoHashMapUnmanaged(*const Module, u32) = .empty,
    lines: std.ArrayList(*Line) = .empty,
    storage: std.ArrayList(*Line) = .empty,
    // Only retain spare inputs on sums downstream of an adjustable path.
    adjustable: std.AutoHashMapUnmanaged(*const Module, void) = .empty,
    spare: usize = 16 * 1024 * 1024,
    fn changes(h: *const Hold, edges: []const Edge) bool {
        for (edges) |e| if (!e.inside and h.adjustable.contains(e.from)) return true;
        return false;
    }
    fn latest(h: *const Hold, edges: []const Edge) u32 {
        var most: u32 = 0;
        for (edges) |*e| if (waits(e)) {
            most = @max(most, h.late.get(e.from).?);
        };
        return most;
    }
    fn wait(h: *Hold, to: *const Module, edges: []Edge, until: u32) !void {
        const warm = edges.len > 1 and h.changes(edges);
        for (edges) |*e| if (waits(e)) {
            // Live only affects the final sum. All upstream devices, taps,
            // parallel effects and sidechains retain their Studio timing.
            const full = until - h.late.get(e.from).?;
            if (h.policy.live and h.policy.direct != 0 and to.kind == .out and e.input == 0 and e.from.id == h.policy.direct and e.from.out[e.output] == .audio) e.saved = full;
            const delay = full - e.saved;
            if (delay == 0) {
                if (!warm or e.from.out[e.output] != .audio) continue;
                const cost = (Line.reserve + sig.block) * @sizeOf(sig.Pair) * @as(usize, if (Line.multi(e)) sig.voices else 1);
                if (cost > h.spare) continue;
                h.spare -= cost;
            }
            e.line = try .init(h.a, to, e, delay);
            try h.storage.append(h.a, e.line.?);
            if (delay != 0) try h.lines.append(h.a, e.line.?);
        };
    }
};
/// Notes are never late, and nothing can wait inside a loop.
fn waits(e: *const Edge) bool {
    return !e.inside and e.from.out[e.output] != .notes;
}
/// Lists the modules by their numbers, for the clips that move their knobs.
fn seatAll(a: std.mem.Allocator, plan: *Plan, groups: []const Group) !void {
    var seats: std.ArrayList(Seat) = .empty;
    var players: std.ArrayList(*Module) = .empty;
    for (groups) |g| for (g.nodes) |n| {
        try seats.append(a, .{ .module = n.module, .late = n.late });
        if (n.module.kind == .track or n.module.kind == .tape) try players.append(a, n.module);
    };
    std.mem.sort(Seat, seats.items, {}, struct {
        fn before(_: void, x: Seat, y: Seat) bool {
            return x.module.id < y.module.id;
        }
    }.before);
    std.mem.sort(*Module, players.items, {}, struct {
        fn before(_: void, x: *Module, y: *Module) bool {
            return x.id < y.id;
        }
    }.before);
    var arrivals: std.ArrayList(u32) = .empty;
    for (seats.items) |seat| if (seat.late > 0) {
        try arrivals.append(a, seat.late);
    };
    std.mem.sort(u32, arrivals.items, {}, std.sort.asc(u32));
    var count: usize = 0;
    for (arrivals.items) |d| {
        if (count == 0 or arrivals.items[count - 1] != d) {
            arrivals.items[count] = d;
            count += 1;
        }
    }
    plan.arrivals = arrivals.items[0..count];
    plan.seats = seats.items;
    plan.players = players.items;
    // What stands on a pad hears the same as its rack.
    for (plan.seats) |*x| if (x.module.parent != 0) if (plan.seat(x.module.parent)) |rack| {
        x.late = rack.late;
    };
}
/// Only groups whose predecessors have run enter the queue. Within a tier,
/// the first group in the original walk wins, even if it became ready later.
const Ready = struct {
    index: usize,
    tier: enum { track, light, heavy },

    fn of(g: Group, index: usize) Ready {
        var r = Ready{ .index = index, .tier = .light };
        if (g.nodes[0].module.kind == .track) {
            r.tier = .track;
        } else for (g.nodes) |n| if (Module.heavy(n.module.kind)) {
            r.tier = .heavy;
            break;
        };
        return r;
    }
    fn before(_: void, x: Ready, y: Ready) std.math.Order {
        if (x.tier != y.tier) return std.math.order(@backingInt(x.tier), @backingInt(y.tier));
        return std.math.order(x.index, y.index);
    }
};

/// Puts light modules as early as their cables allow, and the tracks before all
/// others. When an oscillator's turn comes, the envelopes that decide whether
/// anyone hears it are known.
fn arrange(a: std.mem.Allocator, scratch: std.mem.Allocator, groups: []Group) !void {
    const Info = struct { group: usize, node: *Node, count: usize = 0 };
    var info: std.AutoHashMapUnmanaged(*Module, Info) = .empty;
    for (groups, 0..) |g, i| for (g.nodes) |*n| try info.put(scratch, n.module, .{ .group = i, .node = n });
    const waiting = try scratch.alloc(usize, groups.len);
    @memset(waiting, 0);
    // Count before allocating. Growing each list by one in the plan arena
    // would keep every discarded prefix alive for as long as the song plays.
    var total: usize = 0;
    for (groups, 0..) |g, i| for (g.nodes) |*n| for (n.edges) |*e| {
        const from = info.getPtr(e.from).?;
        if (from.group != i) waiting[i] += 1;
        from.count += 1;
        total += 1;
    };
    var ways = try a.alloc(Way, total);
    for (groups) |g| for (g.nodes) |*n| {
        const x = info.getPtr(n.module).?;
        n.ways = ways[0..x.count];
        ways = ways[x.count..];
        x.count = 0;
    };
    // Preserve each source's destination order, including intra-loop edges.
    for (groups) |g| for (g.nodes) |*n| for (n.edges) |*e| {
        const from = info.getPtr(e.from).?;
        from.node.ways[from.count] = .{ .output = e.output, .to = n, .input = e.input, .held = e.line != null and e.line.?.wait != 0 };
        from.count += 1;
    };

    const sorted = try scratch.alloc(Group, groups.len);
    var ready: std.PriorityQueue(Ready, void, Ready.before) = .empty;
    try ready.ensureTotalCapacityPrecise(scratch, groups.len);
    for (waiting, 0..) |count, i| if (count == 0) try ready.push(scratch, Ready.of(groups[i], i));
    var order: usize = 0;
    for (sorted) |*out| {
        const i = ready.pop().?.index;
        out.* = groups[i];
        for (out.nodes) |*n| {
            order += 1;
            n.order = order;
            for (n.ways) |w| {
                const to = info.get(w.to.module).?.group;
                if (to == i) continue;
                waiting[to] -= 1;
                if (waiting[to] == 0) try ready.push(scratch, Ready.of(groups[to], to));
            }
        }
    }
    @memcpy(groups, sorted);
    for (groups) |g| for (g.nodes) |*n| for (n.edges) |*e| {
        e.order = info.get(e.from).?.node.order;
    };
}
test {
    _ = @import("fanout_tests.zig");
    _ = @import("devices/cabinet_sleep_tests.zig");
}
