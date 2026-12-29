//! Cuts what a sound clip plays into pieces: each gets a pad of a new DRUM CANYON, and a
//! new track plays them where they were. So every hit can be moved, left out, changed or
//! replaced. The clip and its sound stay as they are. Main thread only.
const std = @import("std");
const sig = @import("../rack/signal.zig");
const Pulse = @import("../rack/pulse.zig");
const Track = @import("../rack/track.zig");
const Drum = @import("../rack/drum.zig");
const Tape = @import("../rack/module.zig").Tape;
const Wolf = @import("drums").Wolf16;
const Session = @import("session.zig");
const Recorder = @import("recorder.zig");
const Takes = @import("takes.zig");
const Canyon = @import("canyon.zig");
const Beside = @import("beside.zig");
const Timeline = Session.Timeline;
const Slicer = @This();

/// Where a piece begins: with each attack, at each step of the grid, or at each pin.
pub const Way = enum {
    attacks,
    sixteenths,
    eighths,
    beats,
    bars,
    pins,

    /// Sixteenths.
    fn step(w: Way) ?u32 {
        return switch (w) {
            .sixteenths => 1,
            .eighths => 2,
            .beats => 4,
            .bars => 16,
            .attacks, .pins => null,
        };
    }
};
pub const most = Drum.pads;
/// Seconds that an attack may be beside a step of the grid. The piece begins with it then.
const near = 0.035;
/// Seconds that a piece begins before its attack, for the sampler fades in for so long.
/// Its note is as early, so everything is heard when it was.
const early = 0.006;
/// Below this there is nothing.
const quiet = 0.0015;

const Piece = struct { from: usize, to: usize, own: *Wolf.Own };
pieces: [most]Piece = undefined,
count: usize = 0,
/// Ticks in a frame, and how long the clip is in sixteenths.
per: f64,
steps: u16,
rack: u32 = 0,
tune: i32,

/// How many pieces there would be, or null where only the sound tells it.
pub fn expect(c: *const Tape.Clip, way: Way) ?usize {
    if (way.step()) |n| return (c.steps + n - 1) / n;
    if (way == .attacks) return null;
    const x = c.comp.open();
    var n: usize = 1;
    for (x.list()) |p| {
        const tick = Session.Pins.tickOf(x, p);
        if (tick > Track.ticks_per_step / 4 and tick < fl(c.length() - Track.ticks_per_step / 4)) n += 1;
    }
    return n;
}

/// Gives the clip with the notes, and how many pieces there are.
pub fn cut(s: *Session, clip: ?u32, way: Way) !struct { made: u32, count: usize } {
    const id = clip orelse return error.NoSoundToSlice;
    Timeline.seal(s);
    const slot = s.clipBy(id) orelse return error.NoSoundToSlice;
    if (slot.body != .sound) return error.NoSoundToSlice;
    if (slot.recording() or Recorder.runOf(s, id) != null) return error.Recording;
    const c = &slot.body.sound;
    if (c.steps > Track.Clip.max_steps) return error.TooLongForNotes;
    const lead = Takes.leadOf(c) orelse return error.NothingHeard;
    if (s.strips.items.len == Session.max_strips) return error.TooManyTracks;
    if (Slicer.expect(c, way)) |n| if (n > most) return error.TooManySlices;
    const alloc = s.engine.alloc;
    const song = Timeline.speedOf(s, id);
    // Exactly what the clip plays, with its sections and its pins.
    const all = try Takes.render(alloc, c, lead, song);
    defer alloc.free(all);
    const rate = lead.sound.?.rate;
    const bend = if (c.warp == .off) @exp2((fl(c.transpose) + fl(c.cents) / 100) / 12) else 1;
    const tempo = if (c.warp == .off) song / bend else fl(lead.tempo) / 100;
    const shift = if (c.warp == .repitch) 12 * @log2(song * 100 / fl(lead.tempo)) else fl(c.transpose) + fl(c.cents) / 100;
    var x = Slicer{ .per = tempo * 960 / 60 / rate, .steps = c.steps, .tune = @intFromFloat(@round(std.math.clamp(shift * 10, -240, 240))) };
    const frames = all[0..@min(all.len, @as(usize, @intFromFloat(@round(fl(c.length()) / x.per))))];
    if (c.reverse) std.mem.reverse(sig.Pair, frames);
    const loud = @exp2(@as(f32, @floatFromInt(c.gain)) / 6.0206);
    for (frames) |*f| f.* *= @splat(loud);

    const hits = try Pulse.strikes(alloc, rate, frames);
    defer alloc.free(hits);
    var cuts: std.ArrayList(usize) = .empty;
    defer cuts.deinit(alloc);
    try x.mark(alloc, &cuts, c, way, rate, frames.len, hits);
    errdefer if (x.rack == 0) for (x.pieces[0..x.count]) |p| p.own.destroy();
    var numbers = std.EnumArray(Pulse.Kind, usize).initFill(0);
    const mono = try alloc.alloc(f32, frames.len);
    defer alloc.free(mono);
    // What cancels itself in one channel is taken from one side.
    var both: f32 = 0;
    var side: f32 = 0;
    for (frames) |f| {
        both += (f[0] + f[1]) * (f[0] + f[1]);
        side += (f[0] - f[1]) * (f[0] - f[1]);
    }
    for (mono, frames) |*m, f| m.* = if (side > both) f[0] else (f[0] + f[1]) / 2;
    for (cuts.items, 0..) |from, i| {
        const to = if (i + 1 < cuts.items.len) cuts.items[i + 1] else frames.len;
        if (to < from + 32) continue;
        var peak: f32 = 0;
        for (mono[from..to]) |m| peak = @max(peak, @abs(m));
        if (peak < quiet) continue;
        // What it is, by what begins right there.
        const kind = for (hits) |h| {
            if (@abs(fl(h.frame) - fl(from)) < near * rate) break h.kind;
        } else .other;
        const n = numbers.getPtr(kind);
        n.* += 1;
        var buf: [32]u8 = undefined;
        const title = std.fmt.bufPrint(&buf, "{s} {d}", .{ switch (kind) {
            .kick => "Kick",
            .snare => "Snare",
            .hat => "Hat",
            .other => "Slice",
        }, n.* }) catch unreachable;
        x.pieces[x.count] = .{ .from = from, .to = to, .own = try Wolf.Own.init(alloc, title, @intFromFloat(@round(rate)), mono[from..to]) };
        x.count += 1;
    }
    if (x.count == 0) return error.NothingHeard;
    return .{ .made = try Beside.lay(s, id, &x), .count = x.count };
}
/// The frames where the pieces begin, the first one with the clip.
fn mark(x: *const Slicer, alloc: std.mem.Allocator, cuts: *std.ArrayList(usize), c: *const Tape.Clip, way: Way, rate: f32, long: usize, hits: []const Pulse.Hit) !void {
    try cuts.append(alloc, 0);
    const before: usize = @intFromFloat(early * rate);
    const least: usize = @intFromFloat(0.03 * rate);
    if (way == .attacks) {
        // If there are more than pads, the weakest ones stay with those before them.
        const some = try alloc.dupe(Pulse.Hit, hits);
        defer alloc.free(some);
        std.mem.sort(Pulse.Hit, some, {}, struct {
            fn more(_: void, a: Pulse.Hit, b: Pulse.Hit) bool {
                return a.force > b.force;
            }
        }.more);
        for (some) |h| {
            if (cuts.items.len == most) break;
            const at = h.frame -| before;
            // Two at once are one.
            const free = for (cuts.items) |k| {
                if (@max(k, at) - @min(k, at) < least) break false;
            } else at + least < long;
            if (free) try cuts.append(alloc, at);
        }
        std.mem.sort(usize, cuts.items, {}, std.sort.asc(usize));
        return;
    }
    var at: std.ArrayList(f64) = .empty;
    defer at.deinit(alloc);
    if (way.step()) |n| {
        var k: u32 = n;
        while (k < c.steps) : (k += n) try at.append(alloc, fl(k) * Track.ticks_per_step);
    } else {
        const t = c.comp.open();
        for (t.list()) |p| {
            const tick = Session.Pins.tickOf(t, p);
            try at.append(alloc, if (c.reverse) fl(c.length()) - tick else tick);
        }
        std.mem.sort(f64, at.items, {}, std.sort.asc(f64));
    }
    for (at.items) |tick| {
        const place = @round(tick / x.per);
        if (place < fl(least) or place + fl(least) > fl(long)) continue;
        var frame: usize = @intFromFloat(place);
        // A drummer who is late has a piece that begins late, or it would click.
        var best: f64 = near * rate;
        for (hits) |h| if (@abs(fl(h.frame) - place) < best) {
            best = @abs(fl(h.frame) - place);
            frame = h.frame -| before;
        };
        if (frame < cuts.items[cuts.items.len - 1] + least) continue;
        if (cuts.items.len == most) return error.TooManySlices;
        try cuts.append(alloc, frame);
    }
}

// What `Beside` asks for.
pub fn trackName(_: *const Slicer) []const u8 {
    return "Slices";
}
pub fn equip(x: *Slicer, s: *Session, track: usize) !void {
    const rack = try s.load(track, .{ .kind = .drums }, null);
    x.rack = rack.id;
    var all: [most]*Wolf.Own = undefined;
    for (all[0..x.count], x.pieces[0..x.count]) |*to, p| to.* = p.own;
    try Canyon.fill(s, rack.id, all[0..x.count], x.tune);
}
pub fn write(x: *const Slicer, c: *Track.Clip) !void {
    c.steps = x.steps;
    c.count = 0;
    const long = c.length();
    for (x.pieces[0..x.count], 0..) |p, i| {
        const from = @min(long - 1, @as(i64, @intFromFloat(@round(fl(p.from) * x.per))));
        const to = std.math.clamp(@as(i64, @intFromFloat(@round(fl(p.to) * x.per))), from + 1, long);
        _ = c.add(.{ .start = @intCast(from), .length = @intCast(to - from), .lane = Track.drum_lane, .pitch = @intCast(Drum.first_key + i), .velocity = 127 });
    }
    c.version +%= 1;
}
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
test {
    _ = @import("slicer_tests.zig");
}
