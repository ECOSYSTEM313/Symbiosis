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
const Curves = @import("curves.zig");
const Macros = Module.Macros;
pub const Rein = Macros.Rein;
const Patch = @This();

pub const Cable = struct { from: u32, output: u8, to: u32, input: u8 };
pub const max_modules = 1024;

alloc: std.mem.Allocator,
rate: f32,
modules: std.ArrayList(*Module) = .empty,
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
    const m = p.modules.items[i];
    if (m.kind == .courier) m.state.courier.arm(false);
    if (m.kind == .plugin) m.state.plugin.dismissEditor();
    p.modules.orderedRemove(i).release();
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
pub fn indexOf(p: *const Patch, id: u32) ?usize {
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
/// After the ends of cables were moved, two of them may have become the same. One stays.
pub fn untwin(p: *Patch) void {
    var i: usize = 0;
    next: while (i < p.cables.items.len) {
        for (p.cables.items[0..i]) |c| if (std.meta.eql(c, p.cables.items[i])) {
            _ = p.cables.orderedRemove(i);
            continue :next;
        };
        i += 1;
    }
}
pub fn disconnect(p: *Patch, cable: Cable) void {
    for (p.cables.items, 0..) |c, i| if (std.meta.eql(c, cable)) {
        _ = p.cables.orderedRemove(i);
        return;
    };
}

/// `inside` a loop. `late` if it closes one.
pub const Edge = struct { from: *Module, output: u8, input: u8, inside: bool, late: bool, order: usize = 0, line: ?*Line = null };
/// Where an output leads, and whether the sound is held back on the way.
const Way = struct { output: u8, to: *Node, input: u8, held: bool };
/// Holds the sound of a cable back.
const Line = struct {
    /// The next plan goes on with what is in here.
    cable: Cable,
    /// Frames.
    wait: usize,
    /// A ring for each voice, one after the other.
    data: []sig.Pair,
    voices: usize,
    /// Where the next block goes, and how long the last one was.
    at: usize = 0,
    last: usize = 0,

    fn init(a: std.mem.Allocator, to: *const Module, e: *const Edge, wait: usize) !*Line {
        const l = try a.create(Line);
        const many = Module.poly(e.from.kind) or e.from.kind == .voices;
        const voices: usize = if (many) sig.voices else 1;
        l.* = .{ .cable = .{ .from = e.from.id, .output = e.output, .to = to.id, .input = e.input }, .wait = wait, .voices = voices, .data = try a.alloc(sig.Pair, voices * (wait + sig.block)) };
        @memset(l.data, sig.both(0));
        return l;
    }
    fn size(l: *const Line) usize {
        return l.data.len / l.voices;
    }
    fn push(l: *Line, from: *const sig.Signal, frames: usize) void {
        const n = l.size();
        for (0..l.voices) |v| for (0..frames) |i| {
            l.data[v * n + (l.at + i) % n] = if (v < from.count()) from.at(v, i) else sig.both(0);
        };
        l.at = (l.at + frames) % n;
        l.last = frames;
    }
    /// What arrives with this frame of the last block.
    fn get(l: *const Line, voice: usize, i: usize) sig.Pair {
        if (voice >= l.voices) return sig.both(0);
        const n = l.size();
        return l.data[voice * n + (l.at + 2 * n - l.last - l.wait + i) % n];
    }
    /// A new line, which has not been used yet, takes over from an old one.
    fn follow(l: *Line, old: *const Line) void {
        const n = l.size();
        const m = old.size();
        const both = @min(n, m);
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
    module: *Module,
    edges: []Edge,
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
    /// An audio track records it.
    tapped: bool = false,
    /// The voices that somebody hears, and the block for which that is known.
    wanted: u8 = 0,
    known: u64 = 0,
};
pub const Group = struct { nodes: []Node, loop: bool };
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
    arena: std.heap.ArenaAllocator,
    serial: u64 = 0,
    groups: []Group = &.{},
    outputs: []*Module = &.{},
    tracks: []*Module = &.{},
    /// Those that play instruments outside.
    pigeons: []*Module = &.{},
    couriers: []*Module = &.{},
    taps: []Tap = &.{},
    feeds: []Feed = &.{},
    /// All tracks that play clips, and all modules. Both by their numbers.
    players: []*Module = &.{},
    seats: []Seat = &.{},
    pulls: []Pull = &.{},
    lines: []*Line = &.{},
    /// How many frames the output is behind the song.
    late: u32 = 0,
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
    pub fn run(p: *Plan, context: *const sig.Context, out: []sig.Pair) void {
        var local = context.*;
        const ctx = &local;
        p.block += 1;
        for (p.taps) |*x| x.tape.state.tape.look(ctx);
        for (p.groups, 0..) |g, k| {
            // The tracks come first, so it is known what they play in this block.
            if (k == p.tracks.len) {
                p.lead(ctx);
                for (p.outputs) |m| if (m.kind == .out) {
                    for (&local.vca, 1..) |*v, i| v.* = m.heard(i);
                    break;
                };
            }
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
                const at = ctx.at(fl(ctx.frames - 1) - fl(x.late)) - fl(ctx.shift) + epsilon;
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
    /// Whether it belongs to another song, with a master of its own.
    pub fn strange(p: *const Plan, other: *const Plan) bool {
        return p.outputs.len > 0 and other.outputs.len > 0 and p.outputs[0] != other.outputs[0];
    }
    /// Audio thread, once before the first `run`. A module can come back after
    /// it was away, and must not go on with what was happening then.
    pub fn enter(p: *Plan, before: ?*const Plan) void {
        if (before) |old| for (p.lines) |l| for (old.lines) |k| {
            if (std.meta.eql(l.cable, k.cable)) l.follow(k);
        };
        if (before) |old| p.block = old.block;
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
        for (n.ways) |w| {
            const kind = w.to.module.kind;
            // What is held back is heard at another time. An amplifier shuts out
            // what comes in at its first jack.
            const there = if (w.held) 0xff else if (Module.heavy(kind)) p.wants(w.to, now) else if (Module.shutter(kind) == null or w.to.loop or w.input != 0) 0xff else opened(w.to, now) & p.wants(w.to, now);
            // One that is on the same chip shuts out what the chip itself makes.
            n.wanted |= if (w.output == 0 and Module.heavy(n.module.kind) and Module.shutter(n.module.kind) != null) there & opened(n, now) else there;
        }
        return n.wanted;
    }
    fn opened(amp: *const Node, now: usize) u8 {
        var sources: [8]*const sig.Signal = undefined;
        var n: usize = 0;
        const jack = Module.shutter(amp.module.kind).?;
        for (amp.edges) |e| if (e.input == jack) {
            if (n == sources.len or e.order >= now or e.line != null) return 0xff;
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
        if (n.module.state == .zones) n.module.state.zones.fed = n.fed;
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
        for (n.edges) |e| {
            const have = e.from.out[e.output].count();
            // A module that adds voices up takes them as they come.
            const want = if (have > 1 and poly) in.voices else have;
            in.count[e.input] = @max(in.count[e.input], want);
        }
        for (0..jacks) |k| for (0..in.count[k]) |v| @memset(in.values[k][v][from..to], sig.both(0));
        const mixes = n.module.kind == .console;
        for (n.edges) |e| switch (e.from.out[e.output]) {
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
            own.increment = was.increment;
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

/// Tarjan's strongly connected components. They come out in reverse order of
/// flow, and the walk also numbers the modules within each loop.
const Walk = struct {
    p: *const Patch,
    loose: *const Bits,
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
        for (w.p.cables.items, 0..) |c, i| {
            if (c.from != w.p.modules.items[v].id or w.loose.isSet(i)) continue;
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

/// One for each cable.
const Bits = std.DynamicBitSetUnmanaged;
/// Whether a sound could get from one module to another.
fn leads(p: *const Patch, from: u32, to: u32, loose: *const Bits) bool {
    var seen = std.StaticBitSet(max_modules).empty;
    var queue: [max_modules]u32 = undefined;
    var n: usize = 1;
    var k: usize = 0;
    queue[0] = from;
    seen.set(p.indexOf(from).?);
    while (k < n) : (k += 1) {
        if (queue[k] == to) return true;
        for (p.cables.items, 0..) |c, i| {
            if (c.from != queue[k] or loose.isSet(i)) continue;
            const v = p.indexOf(c.to).?;
            if (seen.isSet(v)) continue;
            seen.set(v);
            queue[n] = c.to;
            n += 1;
        }
    }
    return false;
}
/// Main thread. The result is independent of later edits to the patch.
pub fn compile(p: *const Patch) !*Plan {
    for (p.modules.items) |m| if (m.cold) break else continue else return build(p);
    var arena = std.heap.ArenaAllocator.init(p.alloc);
    defer arena.deinit();
    return build(&try p.awake(arena.allocator()));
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
    return q;
}
fn build(p: *const Patch) !*Plan {
    const items = p.modules.items;
    var loose = try Bits.initEmpty(p.alloc, p.cables.items.len);
    defer loose.deinit(p.alloc);
    for (p.cables.items, 0..) |c, i| {
        if (p.find(c.to).?.kind == .tape and p.leads(c.to, c.from, &loose)) loose.set(i);
    }
    // Whoever listens to itself would hold its notes for good.
    for (p.cables.items) |c| if (p.find(c.to).?.kind == .track and p.leads(c.to, c.from, &loose)) return error.NoteLoop;
    for (p.cables.items, 0..) |c, i| if (p.find(c.to).?.kind == .track) loose.set(i);
    var w = Walk{ .p = p, .loose = &loose };
    // Begin at the sources, so that a loop is entered where signal enters it.
    for (0..2) |pass| for (items, 0..) |m, v| {
        if (w.index[v] == 0 and (pass == 1 or !p.fed(m.id, &loose))) w.visit(v);
    };
    for (p.cables.items, 0..) |c, i| {
        if (loose.isSet(i)) continue;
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
    var pigeons: std.ArrayList(*Module) = .empty;
    var couriers: std.ArrayList(*Module) = .empty;
    var taps: std.ArrayList(Tap) = .empty;
    var feeds: std.ArrayList(Feed) = .empty;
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
            for (p.cables.items, 0..) |c, i| {
                if (c.to != items[v].id or loose.isSet(i)) continue;
                const u = p.indexOf(c.from).?;
                const inside = w.group[u] == id;
                loop = loop or inside;
                try edges.append(a, .{ .from = items[u], .output = c.output, .input = c.input, .inside = inside, .late = inside and w.done[u] <= w.done[v] });
                if (items[u].out[c.output] == .notes) wiring +%= (@as(u64, c.from) << 8 | c.output) *% 0x9e3779b97f4a7c15;
            }
            n.* = .{ .module = items[v], .edges = edges.items, .wiring = wiring };
            for (p.cables.items, 0..) |c, i| {
                n.tapped = n.tapped or c.from == items[v].id and loose.isSet(i);
                if (c.from == items[v].id and c.output < 8) n.fed |= @as(u8, 1) << @intCast(c.output);
            }
            if (items[v].kind == .drums) {
                const pads = try a.create([Drum.pads]?*Module);
                pads.* = @splat(null);
                for (items) |m| if (m.parent == items[v].id) {
                    pads[m.pad] = m;
                };
                n.pads = pads;
            }
            if (items[v].kind == .track) {
                try tracks.append(a, items[v]);
                var in: std.ArrayList(Edge) = .empty;
                for (p.cables.items) |c| if (c.to == items[v].id) {
                    try in.append(a, .{ .from = p.find(c.from).?, .output = c.output, .input = c.input, .inside = false, .late = false });
                    n.wiring +%= (@as(u64, c.from) << 8 | c.output) *% 0x9e3779b97f4a7c15;
                };
                if (in.items.len > 0) try feeds.append(a, .{ .track = items[v], .edges = in.items, .late = try a.alloc(u32, in.items.len) });
            }
            if (items[v].kind == .tape) {
                var in: std.ArrayList(Edge) = .empty;
                for (p.cables.items) |c| if (c.to == items[v].id) try in.append(a, .{ .from = p.find(c.from).?, .output = c.output, .input = c.input, .inside = false, .late = false });
                try taps.append(a, .{ .tape = items[v], .edges = in.items });
            }
            if (items[v].kind == .pigeon) try pigeons.append(a, items[v]);
            if (items[v].kind == .courier) try couriers.append(a, items[v]);
            if (items[v].kind == .out or items[v].kind == .outward) try outputs.append(a, items[v]);
        }
        for (nodes) |*n| n.loop = loop;
        g.* = .{ .nodes = nodes, .loop = loop };
    }
    plan.outputs = outputs.items;
    plan.tracks = tracks.items;
    plan.pigeons = pigeons.items;
    plan.couriers = couriers.items;
    plan.taps = taps.items;
    plan.feeds = feeds.items;
    try hold(a, plan, groups);
    try arrange(a, groups);
    try seatAll(a, plan, groups);
    const pulls = try a.alloc(Pull, p.reins.items.len);
    for (pulls, p.reins.items) |*x, r| x.* = .{ .rein = r, .from = p.find(r.from).?, .to = p.find(r.to).? };
    plan.pulls = pulls;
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
fn hold(a: std.mem.Allocator, plan: *Plan, groups: []const Group) !void {
    var h = Hold{ .a = a };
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
            try h.late.put(a, n.module, n.ready);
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
    a: std.mem.Allocator,
    /// How many frames the output of each module is behind.
    late: std.AutoHashMapUnmanaged(*const Module, u32) = .empty,
    lines: std.ArrayList(*Line) = .empty,
    fn latest(h: *const Hold, edges: []const Edge) u32 {
        var most: u32 = 0;
        for (edges) |*e| if (waits(e)) {
            most = @max(most, h.late.get(e.from).?);
        };
        return most;
    }
    fn wait(h: *Hold, to: *const Module, edges: []Edge, until: u32) !void {
        for (edges) |*e| if (waits(e) and h.late.get(e.from).? < until) {
            e.line = try .init(h.a, to, e, until - h.late.get(e.from).?);
            try h.lines.append(h.a, e.line.?);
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
    plan.seats = seats.items;
    plan.players = players.items;
    // What stands on a pad hears the same as its rack.
    for (plan.seats) |*x| if (x.module.parent != 0) if (plan.seat(x.module.parent)) |rack| {
        x.late = rack.late;
    };
}
/// Puts light modules as early as their cables allow, and the tracks before all
/// others. When an oscillator's turn comes, the envelopes that decide whether
/// anyone hears it are known.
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
        ways[from.node.ways.len] = .{ .output = e.output, .to = n, .input = e.input, .held = e.line != null };
        from.node.ways = ways;
    };
    const sorted = try a.alloc(Group, groups.len);
    const taken = try a.alloc(bool, groups.len);
    @memset(taken, false);
    var order: usize = 0;
    for (sorted) |*out| {
        var best: ?usize = null;
        var most: u8 = 0;
        for (groups, 0..) |g, i| {
            if (taken[i] or waiting[i] > 0) continue;
            const heavy = for (g.nodes) |n| {
                if (Module.heavy(n.module.kind)) break true;
            } else false;
            const early: u8 = if (g.nodes[0].module.kind == .track) 3 else if (heavy) 1 else 2;
            if (early > most) {
                most = early;
                best = i;
            }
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
fn fed(p: *const Patch, id: u32, loose: *const Bits) bool {
    for (p.cables.items, 0..) |c, i| if (c.to == id and !loose.isSet(i)) return true;
    return false;
}
