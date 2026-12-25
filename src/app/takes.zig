//! What can be done with the takes of the open sound clip: record more of them,
//! listen to one alone, choose which one is heard from where on, and make a sound
//! of its own out of that. By mouse, by key and from a MIDI device. Main thread
//! only.
const std = @import("std");
const sig = @import("../rack/signal.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Session = @import("session.zig");
const Recorder = @import("recorder.zig");
const Label = @import("../rack/label.zig");
const Tape = Module.Tape;
const Comp = Tape.Comp;
pub const silence = Comp.silence;

/// Most of them are about the chosen take, or about the section at `Comp.at`.
/// Projects know them by these names.
pub const Deed = enum { record, earlier, later, back, on, use, everywhere, listen, mute, like, split, join, sooner, farther, remove, tidy, flatten };

pub fn do(s: *Session, deed: Deed) !void {
    if (deed == .record) return s.recordTakes();
    const c = s.sound() orelse return error.NoTakes;
    const x = &c.comp;
    const i = section(c);
    switch (deed) {
        .record => unreachable,
        .earlier, .later => return choose(s, if (deed == .later) @min(x.chosen + 1, x.count - 1) else x.chosen -| 1),
        .back, .on => return step(c, if (deed == .on) 1 else -1),
        .use => x.parts[i].take = x.chosen,
        .everywhere => x.everywhere(x.chosen),
        .listen => return listen(s, if (heard(s) == x.open().number) null else x.open().number),
        .mute => x.takes[x.chosen].muted = !x.open().muted,
        .like => x.takes[x.chosen].liked = !x.open().liked,
        .split => try cut(s, c),
        .join => join(c),
        .sooner, .farther => try nudge(c, if (deed == .farther) 1 else -1),
        .remove => try remove(s, c, x.chosen),
        .tidy => {
            var k = x.count;
            const before = k;
            while (k > 0) {
                k -= 1;
                if (!x.uses(k) and !x.takes[k].liked) remove(s, c, k) catch break;
            }
            if (x.count == before) return error.NothingToTidy;
        },
        .flatten => return flatten(s),
    }
    s.commit();
}
/// The section gets the take with this number, or silence for 0.
pub fn use(s: *Session, number: u32) !void {
    const c = s.sound() orelse return error.NoTakes;
    const x = &c.comp;
    const take = if (number == 0) silence else x.find(number) orelse return error.NoSuchTake;
    if (take != silence) choose(s, take);
    x.parts[section(c)].take = take;
    s.commit();
}
pub fn choose(s: *Session, take: u8) void {
    const c = s.sound() orelse return;
    c.comp.chosen = take;
    // Who listens goes from one to the next.
    if (heard(s) != null) listen(s, c.comp.open().number);
}
/// The one of `Comp.parts` that everything is about.
pub fn section(c: *const Tape.Clip) usize {
    return @min(c.comp.partAt(c.comp.at), c.sections() - 1);
}
/// To the next section or the one before, as they are heard.
fn step(c: *Tape.Clip, by: i64) void {
    const n: i64 = @intCast(c.sections());
    const i: i64 = @intCast(section(c));
    c.comp.at = c.comp.parts[@intCast(std.math.clamp(if (c.reverse) i - by else i + by, 0, n - 1))].at;
}
/// Its beginning moves by so many sixteenths. The first one begins with the clip.
fn nudge(c: *Tape.Clip, by: i64) !void {
    const x = &c.comp;
    const i = section(c);
    // Backwards it begins where the one behind it does.
    const k = if (c.reverse) i + 1 else i;
    if (k == 0 or k == c.sections()) return error.FirstSection;
    x.shift(k, x.parts[k].at + (if (c.reverse) -by else by) * Track.ticks_per_step, c.length());
    x.at = x.parts[i].at;
}
/// Where the song plays, or else in the middle of the section.
fn cut(s: *Session, c: *Tape.Clip) !void {
    const x = &c.comp;
    const length = c.length();
    if (s.where()) |t| {
        const local: i64 = @intFromFloat(@mod(t, @as(f64, @floatFromInt(length))));
        return cutAt(c, if (c.reverse) length - local else local, false);
    }
    const i = section(c);
    try cutAt(c, @divTrunc(@as(i64, x.parts[i].at) + if (i + 1 < c.sections()) x.parts[i + 1].at else length, 2), false);
}
/// One section becomes two at this tick of the takes, or at the nearest sixteenth
/// if that is possible. The one that is heard after it is what comes next.
pub fn cutAt(c: *Tape.Clip, tick: i64, exact: bool) !void {
    const length = c.length();
    const grid = @divFloor(tick + Track.ticks_per_step / 2, Track.ticks_per_step) * Track.ticks_per_step;
    for ([_]i64{ if (exact) tick else grid, tick }) |at| if (at >= 0 and at < length and try c.comp.split(@intCast(at), length)) {
        c.comp.at = @intCast(if (c.reverse) at - 1 else at);
        return;
    };
    return error.TooShort;
}
/// The section that is heard before this one goes on instead of it. The first one
/// takes the next in.
fn join(c: *Tape.Clip) void {
    const x = &c.comp;
    const n = c.sections();
    const i = section(c);
    if (n == 1) return;
    if (!c.reverse) return x.join(@max(i, 1));
    if (i + 1 < n) x.parts[i].take = x.parts[i + 1].take;
    x.join(if (i + 1 < n) i + 1 else i);
}
pub fn remove(s: *Session, c: *Tape.Clip, take: u8) !void {
    const gone = try c.comp.remove(take);
    if (heard(s) == gone.number) listen(s, null);
    gone.release();
}

fn tapeOf(s: *const Session, i: usize) ?*Tape {
    return switch (s.strips.items[i].module.state) {
        .tape => |t| t,
        else => null,
    };
}
/// The number of the take that plays instead of the whole clip, for whoever
/// listens. It changes nothing in the clip.
pub fn heard(s: *const Session) ?u32 {
    const t = tapeOf(s, s.open.strip) orelse return null;
    const c = s.opened() orelse return null;
    const x = t.only.load(.monotonic);
    return if (x != 0 and x >> 32 == c.id()) @truncate(x) else null;
}
/// A clip that does not play yet starts, and the song goes to a block of the
/// timeline.
pub fn listen(s: *Session, number: ?u32) void {
    const t = tapeOf(s, s.open.strip) orelse return;
    const c = s.opened() orelse return;
    // While more takes are recorded, there is nothing to hear.
    const n = if (Recorder.runOf(s, c.id()) == null) number else null;
    t.only.store(if (n) |k| @as(u64, c.id()) << 32 | k else 0, .monotonic);
    if (n == null) return;
    if (s.time.open) |id| {
        if (s.where() == null) Session.Timeline.play(s, id);
    } else if (s.strip().launched != s.open.scene or s.where() == null) s.launch(s.open);
}
/// Another clip is open now. The others play as they are.
pub fn hush(s: *Session) void {
    const id = if (s.opened()) |c| c.id() else 0;
    for (0..s.strips.items.len) |i| if (tapeOf(s, i)) |t| {
        if (i != s.open.strip or t.only.load(.monotonic) >> 32 != id) t.only.store(0, .monotonic);
    };
}

/// Makes a sound of what is heard, and a clip for it in the next empty place. The
/// one with the takes stays. In a block of the timeline the sound takes the place of
/// the takes.
fn flatten(s: *Session) !void {
    if (s.time.open != null) {
        const c = &s.opened().?.body.sound;
        const made = try bake(s);
        c.comp.release();
        c.comp = .one(made);
        c.version +%= 1;
        return s.commit();
    }
    const from = s.at(s.open).?;
    const scene = for (1..Session.scenes) |k| {
        const x = (s.open.scene + k) % Session.scenes;
        if (s.strip().clips[x] == null) break x;
    } else return error.TooManyClips;
    if (leadOf(&from.body.sound) == null) return error.NothingHeard;
    const c = try s.twin(from);
    errdefer s.discard(c);
    const made = try bake(s);
    c.body.sound.comp.release();
    c.body.sound.comp = .one(made);
    s.strip().clips[scene] = c;
    s.show(.{ .strip = s.open.strip, .scene = scene });
}
/// A sound of what is heard of the open clip, with a file of its own.
fn bake(s: *Session) !Comp.Take {
    const from = s.opened().?;
    const lead = leadOf(&from.body.sound) orelse return error.NothingHeard;
    const frames = try render(s.engine.alloc, &from.body.sound, lead, Session.Timeline.speedOf(s, from.id()));
    var buf: [Label.room + 8]u8 = undefined;
    const made = try s.recorder.store(s.engine.alloc, if (from.name.len > 0) from.name.text() else s.title(s.open.strip, &buf), "comp", lead.sound.?.rate, frames);
    return .{ .sound = made, .tempo = lead.tempo };
}
/// The take that is heard most. The new sound has its tempo and its rate, so that
/// most of it comes out as it is.
pub fn leadOf(c: *const Tape.Clip) ?Comp.Take {
    var sums: [Comp.most]i64 = @splat(0);
    for (0..c.sections()) |k| {
        const x = c.section(k);
        const take = c.comp.parts[x.part].take;
        if (take < c.comp.count and !c.comp.takes[take].muted and c.comp.takes[take].here()) sums[take] += x.to - x.from;
    }
    const best = std.mem.findMax(i64, &sums);
    return if (sums[best] > 0) c.comp.takes[best] else null;
}
/// Whether somebody has switched the clip off: it has sounds, but all of them are
/// muted.
pub fn quiet(c: *const Tape.Clip) bool {
    var any = false;
    for (c.comp.takes[0..c.comp.count]) |*x| if (x.here()) {
        if (!x.muted) return false;
        any = true;
    };
    return any;
}
/// How the clip sounds without its gain, its pitch and its direction, for these
/// go on to belong to the clip. A little more than that follows, for the moment in
/// which it goes round.
pub fn render(alloc: std.mem.Allocator, own: *const Tape.Clip, lead: Comp.Take, song: f64) ![]sig.Pair {
    const rate: f64 = lead.sound.?.rate;
    // Without warping, a higher pitch takes more of the sound for each beat.
    const pitch = if (own.warp == .off) @exp2((@as(f64, @floatFromInt(own.transpose)) + @as(f64, @floatFromInt(own.cents)) / 100) / 12) else 1;
    const tempo = if (own.warp == .off) song / pitch else @as(f64, @floatFromInt(lead.tempo)) / 100;
    const increment = tempo * 960 / 60 / rate;
    const long = @ceil(@as(f64, @floatFromInt(own.length())) / increment);
    if (long > rate * Tape.Sound.seconds) return error.TooMuch;
    const frames = try alloc.alloc(sig.Pair, @as(usize, @intFromFloat(long)) + 256);
    errdefer alloc.free(frames);
    const work = try alloc.create(struct { tape: Tape, clip: Tape.Clip, in: Module.Inputs, out: [2]sig.Signal });
    defer alloc.destroy(work);
    const c = &work.clip;
    c.* = .{ .id = 1, .comp = own.comp, .steps = own.steps + 1, .loop = false, .warp = own.warp };
    c.comp.cuts = @intCast(own.sections());
    c.comp.fade = @intFromFloat(std.math.clamp(@round(@as(f64, @floatFromInt(own.comp.fade)) * pitch), 1, Comp.longest));
    work.tape = .{};
    work.in.count = @splat(0);
    work.out = .{ .silent(.audio), .silent(.cv) };
    work.tape.give(c);
    defer work.tape.deinit();
    var at: usize = 0;
    while (at < frames.len) {
        const n = @min(sig.block, frames.len - at);
        const ctx = sig.Context{ .rate = rate, .tempo = tempo, .playing = true, .jump = false, .position = @as(f64, @floatFromInt(at)) * increment, .increment = increment, .frames = n };
        work.tape.look(&ctx);
        work.tape.process(&work.in, .off, &work.out, &ctx, 0, n);
        @memcpy(frames[at..][0..n], work.out[0].audio.data[0][0..n]);
        at += n;
    }
    return frames;
}
