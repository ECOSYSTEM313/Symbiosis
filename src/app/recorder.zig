//! Records on the audio tracks. The audio thread fills the frames of a new sound
//! from the next bar on. This gives it memory ahead of time, draws the outline,
//! writes a file along with it, and makes the clip once it is over. Main thread
//! only.
const std = @import("std");
const Session = @import("session.zig");
const Patch = @import("../rack/patch.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Label = @import("../rack/label.zig");
const Tape = Module.Tape;
const Sound = Tape.Sound;
const Recorder = @This();

/// What writes the files, and the folder that they go to. Without it, a sound
/// only stays in memory.
io: ?std.Io = null,
folder: []const u8 = "",
takes: std.ArrayList(Take) = .empty,
/// Why a file could not be written, until somebody has said so.
trouble: ?anyerror = null,
/// The rack and the delay of the audio input that the tracks know of.
known: struct { u64, u32 } = .{ 0, 0 },

const Take = struct {
    /// The track, and the number of the clip.
    module: *Module,
    id: u32,
    sound: *Sound,
    file: ?std.Io.File,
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

/// What an audio track records.
pub const Source = union(enum) { none, input: u8, master, track: usize, other: u32, several };
pub fn source(s: *const Session, i: usize) Source {
    const me = s.strips.items[i].module.id;
    var found: ?Patch.Cable = null;
    for (s.patch.cables.items) |c| if (c.to == me) {
        if (found != null) return .several;
        found = c;
    };
    const c = found orelse return .none;
    if (c.from == s.out.id) return .master;
    for (s.strips.items, 0..) |*x, k| if (x.channel.id == c.from and c.output == 0) return .{ .track = k };
    if (s.patch.find(c.from).?.kind == .input) return .{ .input = c.output };
    return .{ .other = c.from };
}
pub fn sourceName(s: *const Session, i: usize, buf: *[Label.room + 8]u8) []const u8 {
    return switch (source(s, i)) {
        .none => "Nothing",
        .input => |jack| std.fmt.bufPrint(buf, "Input {s}", .{Module.describe(.input).out[jack].name}) catch "",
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
        if (c.to == me.id and m.kind == .input) break m;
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
        s.patch.connect(m, if (to == .input) to.input else 0, me, 0) catch unreachable;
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
    var all: [2 + Module.ways.len + Session.max_strips]Source = undefined;
    var n: usize = 1;
    all[0] = .none;
    for (Module.ways, 0..) |way, jack| if (way[1] < s.inputs) {
        all[n] = .{ .input = @intCast(jack) };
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
fn adjust(s: *Session) void {
    const late = if (s.engine.inlet) |x| blk: {
        const delay = x.delay.load(.acquire);
        break :blk if (delay == 0) 0 else delay + x.converters.load(.monotonic);
    } else 0;
    const now = .{ s.engine.serial, late };
    const plan = s.engine.plans.getLastOrNull() orelse return;
    if (std.meta.eql(now, s.recorder.known)) return;
    s.recorder.known = now;
    for (plan.taps) |*t| t.tape.state.tape.behind.store(t.late + if (late > 0 and outside(s, t.tape.id)) late + plan.late else 0, .monotonic);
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
    while (k < n) : (k += 1) {
        const to = queue[k];
        if (to.kind == .input) {
            any = true;
            continue;
        }
        if (k > 0 and sounds(to)) return false;
        for (s.patch.cables.items) |c| {
            // What only moves a knob, or ducks an effect, does not count.
            if (c.to != to.id or Module.describe(to.kind).in[c.input].type != .audio or c.input > 0 and to.effect()) continue;
            const v = s.patch.indexOf(c.from).?;
            if (seen.isSet(v)) continue;
            seen.set(v);
            queue[n] = s.patch.modules.items[v];
            n += 1;
        }
    }
    return any;
}

/// Records into an empty place of an audio track, from the next bar on.
pub fn start(s: *Session, spot: Session.Spot) !void {
    const r = &s.recorder;
    const alloc = s.engine.alloc;
    const x = &s.strips.items[spot.strip];
    if (x.sort() != .audio) return error.NeedsAudio;
    switch (source(s, spot.strip)) {
        .none => return error.NoSource,
        // Silence would be all there is to record.
        .input => if (s.engine.inlet == null or s.engine.inlet.?.delay.load(.acquire) == 0) return error.NoInput,
        else => {},
    }
    std.debug.assert(x.clips[spot.scene] == null);
    try r.takes.ensureUnusedCapacity(alloc, 1);
    var buf: [Label.room + 8]u8 = undefined;
    const path, const file = try r.create(alloc, s.title(spot.strip, &buf));
    defer alloc.free(path);
    errdefer if (file) |f| r.erase(f, path);
    const rate: f32 = @floatCast(s.engine.rate);
    const sound = try Sound.blank(alloc, path, rate, @intFromFloat(rate * Sound.seconds));
    errdefer sound.release();
    const c = try alloc.create(Session.Slot);
    s.last_clip += 1;
    c.* = .{ .body = .{ .sound = .{ .id = s.last_clip, .sound = sound, .record = true, .warp = .beats, .tempo = @intFromFloat(@round(100 * s.engine.speed())) } } };
    sound.refs += 1;
    x.module.refs += 1;
    r.takes.appendAssumeCapacity(.{ .module = x.module, .id = s.last_clip, .sound = sound, .file = file });
    r.write(&r.takes.items[r.takes.items.len - 1], 0);
    x.clips[spot.scene] = c;
    s.show(spot);
    adjust(s);
    s.launch(spot);
}
/// The recording ends with the bar, and goes round from there. If it has not
/// begun yet, it never will.
pub fn end(s: *Session, spot: Session.Spot) void {
    const live = &s.at(spot).?.body.sound.sound.?.live;
    if (live.heard.load(.acquire) > 0) live.enough.store(true, .release) else s.remove(spot);
}
/// The place where a track records, if it does.
pub fn running(s: *const Session, i: usize) ?Session.Spot {
    for (s.strips.items[i].clips, 0..) |entry, scene| if (entry) |c| {
        if (c.recording()) return .{ .strip = i, .scene = scene };
    };
    return null;
}

/// Goes along with the audio thread. True if a clip has come out of it, or gone.
pub fn follow(s: *Session) bool {
    const r = &s.recorder;
    var changed = false;
    adjust(s);
    var i = r.takes.items.len;
    while (i > 0) {
        i -= 1;
        const k = &r.takes.items[i];
        const live = &k.sound.live;
        // In this order, for once it is over, all of it is there.
        const over = live.over.load(.acquire);
        const n = live.heard.load(.acquire);
        r.write(k, n);
        if (!k.left) if (s.spotOf(k.id)) |spot| {
            if (over and n >= least) {
                // Without memory, it tries again.
                finish(s, k, spot, n, live.steps.load(.monotonic)) catch continue;
                k.left = true;
            } else if (over or n == 0 and !s.engine.playing.load(.monotonic)) {
                s.remove(spot);
                k.left = true;
            } else {
                // Whole bars, for the picture.
                const c = &s.at(spot).?.body.sound;
                c.steps = 16 * @as(u16, @intCast(@min(Tape.Clip.max_steps / 16, 1 + @divTrunc(@as(i64, @intFromFloat(s.progress(spot) orelse 0)), Track.bar))));
                continue;
            }
            changed = true;
        } else {
            k.left = true;
        };
        if (!k.left or !over and !gone(s, k)) continue;
        r.close(k);
        _ = r.takes.swapRemove(i);
    }
    return changed;
}
/// The clip gets what was recorded, and plays on if it does already.
fn finish(s: *Session, k: *const Take, spot: Session.Spot, frames: usize, steps: u32) !void {
    const made = try k.sound.keep(frames);
    const slot = s.at(spot).?;
    const c = &slot.body.sound;
    c.sound.?.release();
    c.sound = made;
    c.record = false;
    const ticks: f64 = @bitCast(k.sound.live.ticks.load(.monotonic));
    const heard = ticks / 960 * 60 / made.time();
    // The tempo moved in the meantime. The one in the middle fits best.
    if (steps > 0 and @abs(heard - @as(f64, @floatFromInt(c.tempo)) / 100) > 0.1) {
        c.tempo = @intFromFloat(std.math.clamp(@round(heard * 100), 2000, 40000));
        c.version +%= 1;
    }
    c.steps = if (steps > 0) @intCast(steps) else bars(c);
    // There was no room left, so playback has stopped.
    if (steps == 0) c.version +%= 1;
    if (s.strips.items[spot.strip].launched == spot.scene) s.hand(spot.strip, slot);
}
/// The whole bars that a sound takes at its own tempo.
fn bars(c: *const Tape.Clip) u16 {
    return @intFromFloat(std.math.clamp(@ceil(c.whole(0) / 16 - 0.01) * 16, 16, Tape.Clip.max_steps));
}
/// Makes clips of what is there by now, because the project is left.
pub fn settle(s: *Session) void {
    const r = &s.recorder;
    for (r.takes.items) |*k| if (!k.left) {
        const n = k.sound.live.heard.load(.acquire);
        r.write(k, n);
        k.left = true;
        const spot = s.spotOf(k.id) orelse continue;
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
    for (r.takes.items) |*k| k.left = true;
}
/// Playback has stopped for good.
pub fn deinit(r: *Recorder, alloc: std.mem.Allocator) void {
    for (r.takes.items) |*k| {
        r.write(k, k.sound.live.heard.load(.acquire));
        r.close(k);
    }
    r.takes.deinit(alloc);
}
/// The track is not in the rack any more, and playback knows it.
fn gone(s: *const Session, k: *Take) bool {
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
/// A new file that is called after the track. The caller frees its path.
fn create(r: *const Recorder, alloc: std.mem.Allocator, title: []const u8) !struct { []u8, ?std.Io.File } {
    var name: [Label.room + 8]u8 = undefined;
    for (title, name[0..title.len]) |ch, *to| to.* = if (ch == '/' or ch == ':' or ch < ' ') '-' else ch;
    const io = r.io orelse return .{ try std.fmt.allocPrint(alloc, "{s}.wav", .{name[0..title.len]}), null };
    const dir = std.Io.Dir.cwd();
    try dir.createDirPath(io, r.folder);
    for (1..100_000) |i| {
        const path = try std.fmt.allocPrint(alloc, "{s}/{s} take {d}.wav", .{ r.folder, name[0..title.len], i });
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
fn erase(r: *const Recorder, file: std.Io.File, path: []const u8) void {
    file.close(r.io.?);
    std.Io.Dir.cwd().deleteFile(r.io.?, path) catch {};
}
/// Takes over what has come in up to this frame.
fn write(r: *Recorder, k: *Take, n: usize) void {
    const s = k.sound;
    const far = @min(s.frames.len, n + @as(usize, @intFromFloat(4 * s.rate)));
    s.ready(k.ready, far);
    k.ready = @max(k.ready, far);
    if (n == k.done) return;
    s.trace(k.done, n);
    if (k.file) |f| r.put(f, s, k.done, n) catch |e| {
        r.trouble = e;
        f.close(r.io.?);
        k.file = null;
    };
    k.done = n;
}
/// The header is always right, so that nothing is lost whatever happens.
fn put(r: *const Recorder, file: std.Io.File, s: *const Sound, from: usize, to: usize) !void {
    try file.writePositionalAll(r.io.?, std.mem.sliceAsBytes(s.frames[from..to]), head + 8 * from);
    try file.writePositionalAll(r.io.?, &header(s.rate, to), 0);
}
fn close(r: *Recorder, k: *Take) void {
    if (k.file) |f| if (k.done > 0) f.close(r.io.?) else r.erase(f, k.sound.path);
    k.sound.release();
    k.module.release();
}
