//! Decides for every block whether the song plays, where it is and how fast it
//! goes: by the buttons of the window, or with the clock of another device. The
//! same beat goes out, so that others can follow. Only the audio thread is here.
const std = @import("std");
const sig = @import("signal.zig");
const Engine = @import("engine.zig");
const Follower = @import("sync.zig");
const Transport = @This();
const step = Follower.step;
/// So long before its first tick a device hears that it starts.
const ahead = 0.001;

/// Null while the song goes its own way.
follower: ?Follower = null,
/// For those who follow us: where the song is. While it stands still, the beat
/// goes on from there, for many devices want to know the tempo at all times.
beat: f64 = 0,
/// The next tick, and the one with which the others begin to play as well.
next: i64 = 0,
cue: ?i64 = null,
/// They were told to play.
sent: bool = false,
/// The frames until the song begins, if it is about to.
soon: ?f64 = null,
/// The cue is only for those who joined while the song played.
late: bool = false,

/// Once for every buffer: listens to the leader. Tells whether the song plays.
pub fn begin(x: *Transport, e: *Engine) bool {
    if (e.time != null and e.follow.load(.acquire)) {
        const t = e.time.?;
        if (x.follower == null) x.follower = .init(t.frame * e.rate, e.speed());
        const f = &x.follower.?;
        while (e.pulses.pop()) |p| {
            const here = Follower.Here{ .time = x.moment(e, 0), .position = e.position, .speed = step / f.slow.long };
            if (f.take(p, if (e.running) here else null)) e.playing.store(p.what != .halt, .release);
        }
        const tempo: f32 = @floatCast(f.calm);
        e.measured.store(@bitCast(if (f.alive(fl(t.now))) tempo else -tempo), .monotonic);
    } else {
        while (e.pulses.pop()) |_| {}
        x.follower = null;
        e.measured.store(0, .monotonic);
    }
    const playing = e.playing.load(.acquire);
    // Stopped here while it still waited for the leader.
    if (!playing) if (x.follower) |*f| {
        f.begin = null;
    };
    return playing;
}
/// When a frame of this buffer is heard, on the clock of the leader.
fn moment(_: *const Transport, e: *const Engine, frame: usize) f64 {
    const t = e.time.?;
    return fl(t.heard) + fl(frame + e.behind()) * t.frame - fl(e.nudge.load(.monotonic)) / 1000 * t.frame * e.rate;
}
/// Says how the song goes on in the next block, which ends early if something
/// changes in it.
pub fn block(x: *Transport, e: *Engine, ctx: *sig.Context, done: usize, playing: bool) void {
    ctx.tempo = fl(e.tempo.load(.monotonic));
    ctx.increment = ctx.tempo * 960 / (60 * e.rate);
    if (x.follower) |*f| {
        ctx.tempo = f.calm;
        ctx.increment = step * e.time.?.frame / f.slow.long;
    }
    ctx.jump = false;
    x.soon = null;
    if (!playing) e.running = false else if (!e.running or x.follower != null and x.follower.?.begin != null) x.start(e, ctx, done) else if (x.leader(e)) |f| {
        const ticks = f.at(x.moment(e, done)) - e.position;
        // Something has stood still for a while, maybe the whole computer.
        if (@abs(ticks) > 480) jump(e, ctx, e.position + ticks) else ctx.increment *= f.hurry(ticks);
    }
    ctx.playing = e.running;
    ctx.position = e.position;
    if (x.sent and (!ctx.playing or ctx.jump)) {
        x.say(e, .{ 0xfc, 0, 0 }, x.when(e, fl(done) - if (ctx.jump) 3 * ahead * e.rate else 0), false);
        x.sent = false;
        x.cue = null;
    }
    x.tell(e, ctx, done);
}
/// The leader, as long as its clock ticks.
fn leader(x: *Transport, e: *const Engine) ?*Follower {
    const f = if (x.follower) |*y| y else return null;
    return if (f.alive(fl(e.time.?.now))) f else null;
}
/// The song begins, or it goes on elsewhere.
fn start(x: *Transport, e: *Engine, ctx: *sig.Context, done: usize) void {
    var to: f64 = 0;
    // Frames until then. It is better to be less than one too early.
    var wait: f64 = 0;
    if (x.follower) |*f| {
        const now = x.moment(e, done);
        // Somebody has pressed Play here.
        if (f.begin == null and x.leader(e) != null) {
            if (f.rolling) to = @max(0, f.at(now)) else f.join(now);
        }
        if (f.begin) |b| {
            if (f.unknown) return;
            to = fl(b * step);
            wait = (to - f.at(now)) / ctx.increment;
            if (wait * ctx.increment < -480) to = f.at(now);
        }
    } else if (e.ticking.load(.acquire)) {
        // The others keep their time if the first tick comes when it would have
        // come anyway.
        wait = (fl(x.next * step) - x.beat) / ctx.increment;
    }
    if (wait < 1) {
        if (x.follower) |*f| f.begin = null;
        return jump(e, ctx, to);
    }
    ctx.frames = @intFromFloat(@min(fl(ctx.frames), wait));
    x.soon = wait;
}
fn jump(e: *Engine, ctx: *sig.Context, to: f64) void {
    e.position = to;
    e.running = true;
    ctx.jump = true;
}
/// Sends the ticks of one block to whoever follows us.
fn tell(x: *Transport, e: *Engine, ctx: *const sig.Context, done: usize) void {
    const giving = e.ticking.load(.acquire);
    var speed = ctx.increment;
    if (ctx.jump) x.next = @intFromFloat(@ceil(ctx.position / step - 1e-6));
    if (ctx.playing) x.beat = ctx.position else if (x.leader(e)) |f| {
        // Any tick is as good as the other, as long as it comes with theirs.
        const off = (f.at(x.moment(e, done)) - x.beat) / step;
        speed *= f.hurry((off - @round(off)) * step);
    }
    if (giving and ctx.playing) {
        const late = e.recall.swap(false, .acq_rel) and x.sent;
        if (!x.sent or late) {
            // A sixteenth is the smallest place that a device can go to.
            const place = @divFloor(x.next + Follower.unit - 1 + @as(i64, @intFromBool(late)), Follower.unit);
            x.cue = place * Follower.unit;
            if (ctx.jump and x.next == 0) x.cue = 0 else {
                const n: u14 = @intCast(@mod(place, 1 << 14));
                x.say(e, .{ 0xf2, @intCast(n & 127), @intCast(n >> 7) }, x.when(e, fl(done) - 2 * ahead * e.rate), late);
            }
            x.late = late;
            x.sent = true;
        }
    }
    while (true) {
        const frame = (fl(x.next * step) - x.beat) / speed;
        if (frame >= fl(ctx.frames)) break;
        const at = fl(done) + @max(0, frame);
        // The first tick of the song takes the place of one that comes with it.
        const same = if (x.soon) |s| (s - frame) * speed < step / 2 else false;
        if (giving and !same) {
            if (x.cue == x.next) {
                x.cue = null;
                x.say(e, .{ if (x.next == 0) 0xfa else 0xfb, 0, 0 }, x.when(e, at - ahead * e.rate), x.late);
            }
            x.say(e, .{ 0xf8, 0, 0 }, x.when(e, at), false);
        }
        x.next += 1;
    }
    x.beat += fl(ctx.frames) * speed;
}
fn when(_: *const Transport, e: *const Engine, frame: f64) u64 {
    const t = e.time orelse return 0;
    return @intFromFloat(@max(0, fl(t.heard) + (frame + fl(e.behind())) * t.frame));
}
fn say(_: *const Transport, e: *Engine, message: [3]u8, time: u64, late: bool) void {
    _ = e.outbox.push(.{ .time = time, .message = message, .late = late });
}
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
