//! Records on the audio tracks. The audio thread fills the frames of a new sound
//! from the next bar on, or from the next time around a clip that is there
//! already. This gives it memory ahead of time, draws the outline, writes a file
//! along with it, and once it is over makes a clip of it, or more takes for the
//! one that is there. Main thread only.
const std = @import("std");
const Session = @import("session.zig");
const Trail = @import("trail.zig");
const Retrace = @import("retrace.zig");
const Patch = @import("../rack/patch.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Label = @import("../rack/label.zig");
const Files = @import("sound.zig");
const Tempo = @import("../rack/tempo.zig");
const sig = @import("../rack/signal.zig");
const Pair = sig.Pair;
const Tape = Module.Tape;
const Comp = Tape.Comp;
const Sound = Tape.Sound;
const Recorder = @This();

/// What writes the files, and the folder that they go to. Without it, a sound
/// only stays in memory.
io: ?std.Io = null,
folder: []const u8 = "",
reels: std.ArrayList(Reel) = .empty,
/// Why a file could not be written, until somebody has said so.
trouble: ?anyerror = null,
/// The rack and the delay of the audio input that the tracks know of.
known: struct { u64, u32 } = .{ 0, 0 },
/// So many seconds of what the tracks hear and the master plays stay in memory, for
/// whoever finds afterwards that it was good. None, unless there is somebody to ask.
keeps: f64 = 0,
kept: std.ArrayList(Retrace.Kept) = .empty,
round: u64 = 0,

pub const Reel = struct {
    /// The track, and the number of the clip. What goes along the timeline has none.
    module: *Module,
    id: u32,
    trails: bool = false,
    sound: *Sound,
    file: ?std.Io.File,
    /// If more takes are recorded into a clip that is there already: the
    /// sixteenths of each, and the tempo when it began.
    rounds: u16 = 0,
    tempo: u32 = 0,
    /// Frames that have memory, and those that are in the outline and the file.
    ready: usize = 0,
    done: usize = 0,
    /// Its clip is finished or gone. Only the audio thread may still write.
    left: bool = false,
    /// The first plan without its track.
    serial: ?u64 = null,
};
/// Shorter ones are nothing.
const least = 64;
/// All that is needed to make a clip of what is in a file, if the program stopped
/// before it could do that itself.
pub const Note = struct {
    path: []const u8,
    /// The number of the track, and where the clip is in it if that is in the grid.
    track: u32,
    scene: ?u8 = null,
    /// The sixteenths of a clip that gets more takes.
    steps: u16 = 0,
    tempo: u32 = 12000,
    /// The frame of each round, and on the timeline the ticks where it began and ended.
    rounds: []const [3]f64 = &.{},
};

/// What an audio track records. An input is one of `Module.wayOf`.
pub const Source = union(enum) { none, input: u16, master, track: usize, other: u32, several };
pub fn source(s: *const Session, i: usize) Source {
    const me = s.strips.items[i].module.id;
    var found: ?Patch.Cable = null;
    for (s.patch.cables.items) |c| if (!c.muted and c.to == me and c.input == 0) {
        if (found != null) return .several;
        found = c;
    };
    const c = found orelse return .none;
    if (c.from == s.out.id) return .master;
    for (s.strips.items, 0..) |*x, k| if (x.channel.id == c.from and c.output == 0) return .{ .track = k };
    const from = s.patch.find(c.from).?;
    if (from.kind == .input) return .{ .input = @intCast(@as(usize, @intCast(from.get(1))) * Module.ways.len + c.output) };
    return .{ .other = c.from };
}
pub fn sourceName(s: *const Session, i: usize, buf: *[Label.room + 8]u8) []const u8 {
    return switch (source(s, i)) {
        .none => "Nothing",
        .input => |n| std.fmt.bufPrint(buf, "Input {s}", .{Module.wayName(n)}) catch "",
        .master => "Master",
        .track => |k| s.title(k, buf),
        .other => |id| s.patch.find(id).?.title(),
        .several => "Several",
    };
}
/// Another cable leads to the track. What is heard anyway is not heard twice, and
/// what comes from outside would howl if there are loudspeakers.
pub fn setSource(s: *Session, i: usize, to: Source) !void {
    const me = s.strips.items[i].module;
    // Each track has an audio input of its own, which comes and goes with this.
    const old: ?*Module = for (s.patch.cables.items) |c| {
        const m = s.patch.find(c.from).?;
        if (c.to == me.id and c.input == 0 and m.kind == .input) break m;
    } else null;
    var made: ?*Module = null;
    errdefer if (made) |m| s.drop(m.id);
    const from = switch (to) {
        .none => null,
        .input => old orelse blk: {
            const row = for (s.places.items) |p| {
                if (p.id == me.id) break p.row;
            } else 0;
            made = try s.put(.input, row, me.id);
            s.moveModule(made.?.id, row, me.id);
            break :blk made;
        },
        .master => s.out,
        .track => |k| s.strips.items[k].channel,
        .other => |id| s.patch.find(id) orelse return,
        .several => return,
    };
    try s.patch.cables.ensureUnusedCapacity(s.patch.alloc, 1);
    s.unplug(me.id);
    if (from) |m| {
        if (to == .input) m.set(1, @intCast(to.input / Module.ways.len));
        s.patch.connect(m, if (to == .input) @intCast(to.input % Module.ways.len) else 0, me, 0) catch unreachable;
        me.set(0, @backingInt(Tape.Monitor.off));
    }
    made = null;
    if (old) |m| if (m != from and s.stripOf(m.id) == i) for (s.patch.cables.items) |c| {
        if (c.from == m.id) break;
    } else s.drop(m.id);
    try s.engine.publish(&s.patch);
}
/// The next one: nothing, what the device brings in, the master, and all tracks
/// but this one.
pub fn nextSource(s: *Session, i: usize, by: i32) !void {
    const banks = sig.inputs / Module.bank;
    var all: [2 + banks * Module.ways.len + Session.max_strips]Source = undefined;
    var n: usize = 1;
    all[0] = .none;
    for (0..banks * Module.ways.len) |k| if (Module.wayOf(@intCast(k))[1] < s.inputs) {
        all[n] = .{ .input = @intCast(k) };
        n += 1;
    };
    all[n] = .master;
    n += 1;
    for (0..s.strips.items.len) |k| if (k != i) {
        all[n] = .{ .track = k };
        n += 1;
    };
    const now = source(s, i);
    const k: i32 = for (all[0..n], 0..) |x, k| {
        if (std.meta.eql(x, now)) break @intCast(k);
    } else 0;
    try setSource(s, i, all[@intCast(@mod(k + by, @as(i32, @intCast(n))))]);
}
/// Tells the tracks how far behind the song they get what they record, so that
/// it lies where it belongs. Who plays along follows what they hear, and what
/// they play takes its time to come in.
pub fn adjust(s: *Session) void {
    const late = if (s.engine.inlet) |x| blk: {
        const delay = x.delay.load(.acquire);
        break :blk if (delay == 0) 0 else delay + x.converters.load(.monotonic);
    } else 0;
    const now = .{ s.engine.serial, late };
    const plan = s.engine.plans.getLastOrNull() orelse return;
    if (std.meta.eql(now, s.recorder.known)) return;
    s.recorder.known = now;
    for (plan.taps) |*t| t.tape.state.tape.behind.store(t.late + if (late > 0 and outside(s, t.tape.id)) late + plan.late else 0, .monotonic);
    for (plan.feeds) |*x| {
        const far = late > 0 and for (x.edges) |*e| {
            if (outside(s, ofNotes(s, e.from).id)) break true;
        } else false;
        x.track.state.track.behind.store(if (far) late + plan.late else 0, .monotonic);
    }
}
/// What the notes come from that pass MIDI devices on their way.
fn ofNotes(s: *const Session, last: *const Module) *const Module {
    var m = last;
    for (0..Session.longest) |_| {
        if (!m.player()) break;
        m = for (s.patch.cables.items) |c| {
            if (!c.muted and c.to == m.id and m.inputType(c.input) == .notes) break s.patch.find(c.from) orelse return m;
        } else break;
    }
    return m;
}
/// Has a sound of its own, whatever comes in.
fn sounds(m: *const Module) bool {
    if (m.kind == .plugin) return !m.effect();
    return m.kind == .tape or for (Module.describe(m.kind).in) |port| {
        if (port.type == .audio) break false;
    } else true;
}
/// Whether all the sound that gets to a module comes from outside.
fn outside(s: *const Session, id: u32) bool {
    var seen = std.StaticBitSet(Patch.max_modules).empty;
    var queue: [Patch.max_modules]*const Module = undefined;
    var n: usize = 1;
    var k: usize = 0;
    var any = false;
    queue[0] = s.patch.find(id).?;
    seen.set(s.patch.indexOf(id).?);
    while (k < n) : (k += 1) {
        const to = queue[k];
        if (to.kind == .input) {
            any = true;
            continue;
        }
        if (k > 0 and sounds(to)) return false;
        for (s.patch.cables.items) |c| {
            // What only moves a knob, or ducks an effect, does not count.
            if (c.muted or c.to != to.id or to.inputType(c.input) != .audio or c.input > 0 and to.effect()) continue;
            const v = s.patch.indexOf(c.from).?;
            if (seen.isSet(v)) continue;
            seen.set(v);
            queue[n] = s.patch.modules.items[v];
            n += 1;
        }
    }
    return any;
}

test "routing cable recording sources and latency ignore muted paths and knob CV" {
    const expect = std.testing.expect;
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    const i = try s.addTrack(.audio);
    const x = &s.strips.items[i];
    const input = try s.put(.input, 0, x.module.id);
    const lfo = try s.put(.lfo, 0, x.module.id);
    const filter = try s.put(.filter, 0, x.module.id);
    try s.connect(.{ .from = lfo.id, .output = 0, .to = filter.id, .input = filter.cvInput(0).?, .depth = -37 });
    const feed = Patch.Cable{ .from = input.id, .output = 0, .to = filter.id, .input = 0 };
    const recording = Patch.Cable{ .from = filter.id, .output = 0, .to = x.module.id, .input = 0 };
    try s.connect(feed);
    try s.connect(recording);
    try expect(source(s, i).other == filter.id and outside(s, x.module.id));
    try s.setCable(feed, true, 100);
    try expect(!outside(s, x.module.id));
    try s.setCable(recording, true, 100);
    try expect(source(s, i) == .none);
    const player = try s.put(.arpeggiator, 0, x.module.id);
    const knob = for (player.params, 0..) |_, k| {
        if (player.cvInput(k)) |jack| break jack;
    } else return error.NoKnob;
    try s.connect(.{ .from = lfo.id, .output = 0, .to = player.id, .input = knob });
    try expect(ofNotes(s, player) == player);
}

/// Records into an empty place of an audio track, from the next bar on.
pub fn start(s: *Session, spot: Session.Spot) !void {
    const alloc = s.engine.alloc;
    const x = &s.strips.items[spot.strip];
    const k = try load(s, spot.strip, "take");
    errdefer s.recorder.unload();
    std.debug.assert(x.clips[spot.scene] == null);
    const c = try alloc.create(Session.Slot);
    s.last_clip += 1;
    k.id = s.last_clip;
    c.* = .{ .body = .{ .sound = .{ .id = s.last_clip, .comp = .one(.{ .sound = k.sound, .tempo = k.tempo }), .record = true, .warp = .beats } } };
    k.sound.refs += 1;
    x.clips[spot.scene] = c;
    s.show(spot);
    adjust(s);
    Session.Timeline.countIn(s);
    s.launch(spot);
}
/// Records more takes into a clip, one each time around, from the next one on. If
/// it does not play yet, it starts.
pub fn roll(s: *Session, spot: Session.Spot) !void {
    const slot = s.at(spot).?;
    if (slot.recording() or runOf(s, slot.id()) != null) return error.Recording;
    if (slot.body.sound.comp.count == Comp.most) return error.TooManyTakes;
    const over = s.done(spot);
    const k = try load(s, spot.strip, "takes");
    k.id = slot.id();
    k.rounds = slot.body.sound.steps;
    s.show(spot);
    Session.Takes.listen(s, null);
    adjust(s);
    if (over) k.module.state.tape.again.store(true, .release);
    Session.Timeline.countIn(s);
    s.launch(spot);
}
/// Room for a new sound, and its file.
fn load(s: *Session, strip: usize, what: []const u8) !*Reel {
    const r = &s.recorder;
    const alloc = s.engine.alloc;
    const x = &s.strips.items[strip];
    if (x.sort() != .audio) return error.NeedsAudio;
    switch (source(s, strip)) {
        .none => return error.NoSource,
        // Silence would be all there is to record.
        .input => if (s.engine.inlet == null or s.engine.inlet.?.delay.load(.acquire) == 0) return error.NoInput,
        else => {},
    }
    try r.reels.ensureUnusedCapacity(alloc, 1);
    var buf: [Label.room + 8]u8 = undefined;
    const path, const file = try r.create(alloc, s.title(strip, &buf), what);
    defer alloc.free(path);
    errdefer if (file) |f| r.erase(f, path);
    const rate: f32 = @floatCast(s.engine.rate);
    const sound = try Sound.blank(alloc, path, rate, @intFromFloat(rate * Sound.seconds));
    x.module.refs += 1;
    r.reels.appendAssumeCapacity(.{ .module = x.module, .id = 0, .sound = sound, .file = file, .tempo = @intFromFloat(@round(100 * s.engine.speed())) });
    const k = &r.reels.items[r.reels.items.len - 1];
    r.write(k, 0);
    return k;
}
fn unload(r: *Recorder) void {
    var k = r.reels.pop().?;
    r.close(&k);
}
/// Room for what some tracks record along the timeline. Nothing happens before `go`.
pub fn prepare(s: *Session, strips: []const usize) !void {
    for (strips) |i| if (!s.strips.items[i].module.state.tape.reclaim()) return error.Recording;
    var n: usize = 0;
    errdefer for (0..n) |_| s.recorder.unload();
    for (strips) |i| {
        (try load(s, i, "take")).trails = true;
        n += 1;
    }
}
/// They begin with the next block of the song, which goes on or starts from here.
pub fn go(s: *Session, here: i64) void {
    adjust(s);
    // The sound begins before that: with the loop, or with the bar.
    const l = &s.time.loop;
    const bar_line = s.time.meters.at(here).start;
    const led = s.engine.measured.load(.monotonic) != 0;
    const course = if (led) Tempo.Course{ .base = s.engine.speed() } else s.engine.course();
    const at: f64 = @floatFromInt(here);
    const inside = l.on and here >= l.from and here < l.to and course.seconds(@floatFromInt(l.from), at) <= Tape.silence;
    const before = course.seconds(@floatFromInt(if (inside) l.from else bar_line), at);
    for (s.recorder.reels.items) |*k| if (k.trails and !k.left) {
        const first: usize = @intFromFloat(before * k.sound.rate);
        k.sound.ready(first, first + ahead(k.sound));
        k.module.state.tape.lend(k.sound);
    };
}
/// So many frames have memory before anybody writes them.
fn ahead(s: *const Sound) usize {
    return @intFromFloat(4 * s.rate);
}
/// They end at once.
pub fn enough(s: *Session) void {
    for (s.recorder.reels.items) |*k| if (k.trails) k.sound.live.enough.store(true, .release);
}
/// What a track records along the timeline.
pub fn along(s: *const Session, i: usize) ?*const Reel {
    for (s.recorder.reels.items) |*k| if (k.trails and !k.left and k.module == s.strips.items[i].module) return k;
    return null;
}
/// Whether any of them does, or has not got its place there yet.
pub fn trails(s: *const Session) bool {
    for (s.recorder.reels.items) |*k| if (k.trails and !k.left) return true;
    return false;
}
/// Nobody waits for them any more.
pub fn forget(s: *Session) void {
    for (s.recorder.reels.items) |*k| if (k.trails) {
        k.left = true;
    };
}
/// A new recording ends with the bar, and goes round from there. More takes end
/// at once. What has not begun yet never will.
pub fn end(s: *Session, spot: Session.Spot) void {
    const slot = s.at(spot).?;
    const run = runOf(s, slot.id());
    const live = if (run) |k| &k.sound.live else &slot.body.sound.comp.first().?.live;
    if (live.heard.load(.acquire) > 0) return live.enough.store(true, .release);
    const k = run orelse return s.remove(spot);
    k.left = true;
    if (s.strips.items[spot.strip].launched == spot.scene) s.hand(spot.strip, slot);
}
/// The place where a track records, if it does.
pub fn running(s: *const Session, i: usize) ?Session.Spot {
    for (s.strips.items[i].clips, 0..) |entry, scene| if (entry) |c| {
        if (c.recording() or runOf(s, c.id()) != null) return .{ .strip = i, .scene = scene };
    };
    return null;
}
/// What records more takes into a clip.
pub fn runOf(s: *const Session, id: u32) ?*Reel {
    for (s.recorder.reels.items) |*k| if (k.rounds > 0 and k.id == id and !k.left) return k;
    return null;
}

/// Goes along with the audio thread. True if a clip has come out of it, or gone.
pub fn follow(s: *Session) bool {
    const r = &s.recorder;
    var changed = false;
    adjust(s);
    Retrace.tend(s);
    var i = r.reels.items.len;
    while (i > 0) {
        i -= 1;
        const k = &r.reels.items[i];
        const live = &k.sound.live;
        // In this order, for once it is over, all of it is there.
        const over = live.over.load(.acquire);
        const n = live.heard.load(.acquire);
        r.write(k, n);
        // It has not begun, and now nothing plays any more.
        const none = n == 0 and !s.engine.playing.load(.monotonic);
        if (!k.left) if (k.trails) {
            if (!over and !gone(s, k)) continue;
            if (n >= least) Trail.lay(s, k, n) catch continue;
            k.left = true;
            // Nothing may have come of it.
            Trail.follows(s);
            changed = true;
        } else if (s.spotOf(k.id)) |spot| {
            if (k.rounds > 0) {
                if (!over and !none) continue;
                gather(s, k, spot, n) catch continue;
            } else if (over and n >= least) {
                // Without memory, it tries again.
                finish(s, k, spot, n, live.steps.load(.monotonic)) catch continue;
                k.left = true;
            } else if (over or none) {
                s.remove(spot);
                k.left = true;
            } else {
                // Whole bars, for the picture.
                const c = &s.at(spot).?.body.sound;
                const now = Session.Timeline.place(s);
                const played: i64 = @intFromFloat(s.progress(spot) orelse 0);
                const long = played + s.time.meters.at(now).end - now;
                c.steps = @intCast(std.math.clamp(@divFloor(long + Track.ticks_per_step - 1, Track.ticks_per_step), 1, Tape.Clip.max_steps));
                continue;
            }
            changed = true;
        } else {
            k.left = true;
        };
        if (!k.left) continue;
        if (!over) if (gone(s, k)) k.module.state.tape.forget(k.sound) else continue;
        r.close(k);
        _ = r.reels.swapRemove(i);
    }
    return changed;
}
/// The clip gets what was recorded, and plays on if it does already.
fn finish(s: *Session, k: *const Reel, spot: Session.Spot, frames: usize, steps: u32) !void {
    const made = try k.sound.keep(frames);
    const slot = s.at(spot).?;
    const c = &slot.body.sound;
    const take = &c.comp.takes[0];
    take.sound.?.release();
    take.sound = made;
    c.record = false;
    const tempo = tempoOf(k, frames, if (steps > 0) @bitCast(k.sound.live.ticks.load(.monotonic)) else 0);
    if (tempo != take.tempo) {
        take.tempo = tempo;
        c.version +%= 1;
    }
    c.steps = if (steps > 0) @intCast(steps) else bars(c);
    // There was no room left, so playback has stopped.
    if (steps == 0) c.version +%= 1;
    if (s.strips.items[spot.strip].launched == spot.scene) s.hand(spot.strip, slot);
}
/// The one at which so many frames take so many ticks, or that of the song when
/// it began if nobody knows. If it moved in the meantime, the one in the middle
/// fits best.
pub fn tempoOf(k: *const Reel, frames: usize, ticks: f64) u32 {
    const heard = ticks / 960 * 60 / (@as(f64, @floatFromInt(frames)) / k.sound.rate);
    if (ticks == 0 or @abs(heard - @as(f64, @floatFromInt(k.tempo)) / 100) <= 0.1) return k.tempo;
    return @intFromFloat(std.math.clamp(@round(heard * 100), 2000, 40000));
}
/// The whole bars that a sound takes at its own tempo.
fn bars(c: *const Tape.Clip) u16 {
    return @intFromFloat(std.math.clamp(@ceil(c.whole(c.comp.open(), 0) / 16 - 0.01) * 16, 16, Tape.Clip.max_steps));
}
/// The clip gets a take for each time around, and one more for what was broken
/// off if that is a bar or half of the clip. If it was one take before, it is the
/// newest whole one now. What somebody has put together stays.
fn gather(s: *Session, k: *Reel, spot: Session.Spot, frames: usize) !void {
    const live = &k.sound.live;
    const slot = s.at(spot).?;
    const c = &slot.body.sound;
    const rounds = live.rounds.load(.acquire);
    const length = @as(f64, @floatFromInt(k.rounds)) * Track.ticks_per_step;
    if (frames >= least) {
        const made = try k.sound.keep(frames);
        defer made.release();
        const alone = c.comp.cuts == 1;
        var from: usize = 0;
        for (0..rounds + 1) |i| {
            const whole = i < rounds;
            const to = if (whole) @min(frames, live.marks[i].load(.monotonic)) else frames;
            defer from = to;
            if (to < from + least) continue;
            const tempo = tempoOf(k, to - from, if (whole) length else @bitCast(live.ticks.load(.monotonic)));
            const ticks = @as(f64, @floatFromInt(to - from)) / made.rate / 60 * @as(f64, @floatFromInt(tempo)) / 100 * 960;
            if (!whole and ticks < @min(Track.bar, length / 2) - 1) break;
            const take = c.comp.add(.{ .sound = made, .from = @intCast(from), .tempo = tempo }) catch break;
            made.refs += 1;
            if (!whole and rounds > 0) break;
            c.comp.chosen = take;
            if (!alone) continue;
            // Behind a part of one, the clip goes on as before.
            if (whole) c.comp.everywhere(take) else c.comp.put(0, if (ticks < length - 1) @intFromFloat(ticks) else null, take) catch {};
        }
    }
    k.left = true;
    if (s.strips.items[spot.strip].launched == spot.scene) s.hand(spot.strip, slot);
}
/// A number that changes whenever there is something else to note.
pub fn sum(r: *const Recorder) u64 {
    var h = std.hash.Wyhash.init(1);
    for (r.reels.items) |*k| if (!k.left and k.file != null and k.done >= least) {
        h.update(std.mem.asBytes(&k.sound));
        h.update(std.mem.asBytes(&k.sound.live.rounds.load(.acquire)));
    };
    return h.final();
}
/// What is recorded now, for the day after a sudden end. All of it belongs to the arena.
pub fn notes(s: *const Session, a: std.mem.Allocator) ![]const Note {
    var all: std.ArrayList(Note) = .empty;
    for (s.recorder.reels.items) |*k| if (!k.left and k.file != null and k.done >= least) {
        const live = &k.sound.live;
        const rounds = try a.alloc([3]f64, @min(live.rounds.load(.acquire), live.marks.len));
        for (rounds, 0..) |*to, i| to.* = .{
            @floatFromInt(live.marks[i].load(.monotonic)),
            @bitCast(live.places[i].load(.monotonic)),
            @bitCast(live.ends[i].load(.monotonic)),
        };
        const spot = if (k.trails) null else s.spotOf(k.id) orelse continue;
        try all.append(a, .{ .path = k.sound.path, .track = k.module.id, .scene = if (spot) |x| @intCast(x.scene) else null, .steps = k.rounds, .tempo = k.tempo, .rounds = rounds });
    };
    return all.items;
}
/// Puts a recording where it would have gone if it had come to its end. False if it is
/// there already, or if there is nothing in its file.
pub fn bring(s: *Session, n: *const Note) !bool {
    const i = for (s.strips.items, 0..) |*x, i| {
        if (x.module.id == n.track and x.sort() == .audio) break i;
    } else return error.Gone;
    var all = Session.Walk{ .s = s };
    while (all.next()) |c| if (c.body == .sound and !c.recording()) {
        const comp = &c.body.sound.comp;
        for (comp.takes[0..comp.count]) |*t| if (t.sound) |x| if (std.mem.eql(u8, x.path, n.path)) return false;
    };
    const alloc = s.engine.alloc;
    const got = try Files.open(alloc, n.path);
    defer got.release();
    const frames = got.frames.len;
    if (frames < least) return false;
    const live = &got.live;
    live.rounds.store(@intCast(@min(n.rounds.len, live.marks.len)), .monotonic);
    for (n.rounds[0..@min(n.rounds.len, live.marks.len)], 0..) |*x, j| {
        // Whatever the note says, nothing may lie behind the end.
        live.marks[j].store(@intFromFloat(std.math.clamp(x[0], 0, @as(f64, @floatFromInt(frames)))), .monotonic);
        live.places[j].store(@bitCast(std.math.clamp(x[1], 0, @as(f64, @floatFromInt(Session.Timeline.longest)))), .monotonic);
        live.ends[j].store(@bitCast(std.math.clamp(x[2], 0, @as(f64, @floatFromInt(Session.Timeline.longest)))), .monotonic);
    }
    const strip = &s.strips.items[i];
    var k = Reel{ .module = strip.module, .id = 0, .sound = got, .file = null, .tempo = std.math.clamp(n.tempo, 2000, 40000), .trails = n.scene == null };
    const scene = n.scene orelse {
        try Trail.lay(s, &k, frames);
        return true;
    };
    if (scene >= Session.scenes) return error.Gone;
    if (n.steps > 0) if (strip.clips[scene]) |c| if (c.body == .sound and !c.recording() and c.body.sound.steps == n.steps and c.body.sound.comp.count < Comp.most) {
        k.rounds = n.steps;
        try gather(s, &k, .{ .strip = i, .scene = scene }, frames);
        return true;
    };
    // Something else may be in its place by now.
    const to = if (strip.clips[scene] == null) scene else for (strip.clips, 0..) |c, free| {
        if (c == null) break free;
    } else return error.NoRoom;
    const c = try alloc.create(Session.Slot);
    s.last_clip += 1;
    c.* = .{ .body = .{ .sound = .{ .id = s.last_clip, .comp = .one(.{ .sound = got, .tempo = k.tempo }), .record = true, .warp = .beats } } };
    got.refs += 1;
    strip.clips[to] = c;
    const spot = Session.Spot{ .strip = i, .scene = to };
    finish(s, &k, spot, frames, 0) catch |e| {
        s.remove(spot);
        return e;
    };
    return true;
}
/// Makes clips of what is there by now, because the project is left.
pub fn settle(s: *Session) void {
    const r = &s.recorder;
    for (r.reels.items) |*k| if (!k.left) {
        const n = k.sound.live.heard.load(.acquire);
        r.write(k, n);
        if (k.trails) {
            if (n >= least) Trail.lay(s, k, n) catch {};
            k.left = true;
            continue;
        }
        const place = s.spotOf(k.id);
        // Without memory, only the file has it.
        if (k.rounds > 0) if (place) |spot| gather(s, k, spot, n) catch {};
        k.left = true;
        if (k.rounds > 0) continue;
        const spot = place orelse continue;
        if (n < least) {
            s.remove(spot);
            continue;
        }
        // Playback lets go of the old one, and this counts as another.
        if (s.strips.items[spot.strip].launched == spot.scene) s.stop(spot.strip);
        finish(s, k, spot, n, 0) catch {
            s.remove(spot);
            continue;
        };
        s.last_clip += 1;
        s.at(spot).?.body.sound.id = s.last_clip;
    };
}
/// Another project is open. The files keep what they have.
pub fn leave(r: *Recorder) void {
    for (r.reels.items) |*k| {
        k.left = true;
        if (k.trails) k.sound.live.enough.store(true, .release);
    }
}
/// Playback has stopped for good.
pub fn deinit(r: *Recorder, alloc: std.mem.Allocator) void {
    for (r.reels.items) |*k| {
        r.write(k, k.sound.live.heard.load(.acquire));
        r.close(k);
    }
    r.reels.deinit(alloc);
}
/// The track is not in the rack any more, and playback knows it.
fn gone(s: *const Session, k: *Reel) bool {
    if (s.patch.find(k.module.id) == k.module) {
        k.serial = null;
        return false;
    }
    if (k.serial == null) k.serial = s.engine.serial;
    return s.engine.seen.load(.acquire) >= k.serial.?;
}

const head = 58;
/// The beginning of a file with two channels of floats.
fn header(rate: f32, frames: usize) [head]u8 {
    var out: [head]u8 = undefined;
    const hz: u32 = @intFromFloat(rate);
    const size: u32 = @intCast(frames * 8);
    @memcpy(out[0..4], "RIFF");
    @memcpy(out[8..16], "WAVEfmt ");
    @memcpy(out[38..42], "fact");
    @memcpy(out[50..54], "data");
    for ([_]usize{ 4, 16, 24, 28, 42, 46, 54 }, [_]u32{ size + head - 8, 18, hz, hz * 8, 4, @intCast(frames), size }) |at, v| std.mem.writeInt(u32, out[at..][0..4], v, .little);
    for ([_]usize{ 20, 22, 32, 34, 36 }, [_]u16{ 3, 2, 8, 32, 0 }) |at, v| std.mem.writeInt(u16, out[at..][0..2], v, .little);
    return out;
}
/// A new file that is called after the track and what is in it. The caller frees
/// its path.
fn create(r: *const Recorder, alloc: std.mem.Allocator, title: []const u8, what: []const u8) !struct { []u8, ?std.Io.File } {
    var name: [Label.room + 8]u8 = undefined;
    for (title, name[0..title.len]) |ch, *to| to.* = if (ch == '/' or ch == ':' or ch < ' ') '-' else ch;
    const io = r.io orelse return .{ try std.fmt.allocPrint(alloc, "{s}.wav", .{name[0..title.len]}), null };
    const dir = std.Io.Dir.cwd();
    try dir.createDirPath(io, r.folder);
    for (1..100_000) |i| {
        const path = try std.fmt.allocPrint(alloc, "{s}/{s} {s} {d}.wav", .{ r.folder, name[0..title.len], what, i });
        errdefer alloc.free(path);
        const file = dir.createFile(io, path, .{ .exclusive = true }) catch |e| {
            if (e != error.PathAlreadyExists) return e;
            alloc.free(path);
            continue;
        };
        return .{ path, file };
    }
    return error.NoSpaceLeft;
}
/// Makes a sound of these frames, which it takes over even if it fails, and a file
/// that is called after what is in it.
pub fn store(r: *const Recorder, alloc: std.mem.Allocator, title: []const u8, what: []const u8, rate: f32, frames: []Pair) !*Sound {
    const path, const file = r.create(alloc, title, what) catch |e| {
        alloc.free(frames);
        return e;
    };
    defer alloc.free(path);
    errdefer if (file) |f| r.erase(f, path);
    const sound = try Sound.init(alloc, path, rate, frames);
    errdefer sound.release();
    if (file) |f| {
        try r.put(f, rate, frames, 0);
        f.close(r.io.?);
    }
    return sound;
}
/// A new file with all of these frames, as they are in memory. Any thread may do
/// this.
pub fn writeAll(io: std.Io, path: []const u8, rate: f32, frames: []const Pair) !void {
    const dir = std.Io.Dir.cwd();
    const file = try dir.createFile(io, path, .{ .exclusive = true });
    defer file.close(io);
    errdefer dir.deleteFile(io, path) catch {};
    const r = Recorder{ .io = io };
    try r.put(file, rate, frames, 0);
}
fn erase(r: *const Recorder, file: std.Io.File, path: []const u8) void {
    file.close(r.io.?);
    std.Io.Dir.cwd().deleteFile(r.io.?, path) catch {};
}
/// Takes over what has come in up to this frame.
fn write(r: *Recorder, k: *Reel, n: usize) void {
    const s = k.sound;
    const far = @min(s.frames.len, n + ahead(s));
    s.ready(k.ready, far);
    k.ready = @max(k.ready, far);
    if (n == k.done) return;
    s.trace(k.done, n);
    if (k.file) |f| r.put(f, s.rate, s.frames[0..n], k.done) catch |e| {
        r.trouble = e;
        f.close(r.io.?);
        k.file = null;
    };
    k.done = n;
}
/// The frames from this one on. The header is always right, so that nothing is lost
/// whatever happens.
fn put(r: *const Recorder, file: std.Io.File, rate: f32, frames: []const Pair, from: usize) !void {
    try file.writePositionalAll(r.io.?, std.mem.sliceAsBytes(frames[from..]), head + 8 * from);
    try file.writePositionalAll(r.io.?, &header(rate, frames.len), 0);
}
fn close(r: *Recorder, k: *Reel) void {
    if (k.file) |f| if (k.done > 0) f.close(r.io.?) else r.erase(f, k.sound.path);
    if (k.trails) _ = k.module.state.tape.reclaim();
    k.sound.release();
    k.module.release();
}
