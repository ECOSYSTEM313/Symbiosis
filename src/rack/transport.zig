//! Decides for every block whether the song plays, where it is and how fast it
//! goes: by the buttons of the window, or with the clock of another device. The
//! same beat goes out, so that others can follow. Only the audio thread is here.
const std = @import("std");
const sig = @import("signal.zig");
const Engine = @import("engine.zig");
const Track = @import("track.zig");
const Follower = @import("sync.zig");
const Tempo = @import("tempo.zig");
const Transport = @This();
const step = Follower.step;
/// Ticks. Larger than any rounding, much smaller than a frame.
const epsilon = 0.000001;
/// So long before its first tick a device hears that it starts.
const early = 0.001;

/// Null while the song goes its own way.
follower: ?Follower = null,
section: Engine.Section = .{},
queued: Engine.Section = .{},
/// Launched from a standstill, while the end of the last run was still being dealt with.
fresh: ?Engine.Section = null,
halted: bool = false,
/// For those who follow us: where the song is. While it stands still, the beat
/// goes on from there, for many devices want to know the tempo at all times.
beat: f64 = 0,
/// The seconds of the song at the next block. Where it jumps to, they are those that the
/// song takes until there, and from then on they pass.
elapsed: f64 = 0,
/// The next tick, and the one with which the others begin to play as well.
next: i64 = 0,
cue: ?i64 = null,
/// They were told to play.
sent: bool = false,
/// The frames until the song begins, if it is about to.
soon: ?f64 = null,
/// Count-in requested while waiting for a shared launch boundary.
link_bars: u32 = 0,
/// While bars are counted: how many, where the song begins then, and the ticks that are
/// left as a block begins.
count: ?struct { bars: u32, to: f64, left: f64 } = null,
/// The cue is only for those who joined while the song played.
late: bool = false,
/// The last block has ended where the timeline leaps: at the end of its loop, which
/// was here, or where somebody wants to go elsewhere.
due: struct { end: u32 = 0, hop: bool = false } = .{},
/// Speed at the far edge of the preceding block. At a tempo point or a
/// loop boundary part of the last frame belongs to the next segment.
previous: Tempo.Span = .{ .bpm = 0 },

/// Once for every buffer: listens to the leader. Tells whether the song plays.
pub fn begin(x: *Transport, e: *Engine) bool {
    if (e.steps.waiting()) e.steps.release(e.steps.take());
    _ = e.harmony.take();
    _ = e.recital.take();
    if (e.voice.waiting()) e.voice.release(e.voice.take());
    _ = e.tuning.take();
    _ = e.meters.take();
    _ = e.lanes.take();
    const linked = e.synq.capture(e);
    if (linked or e.follow.load(.acquire) or e.host != null) e.cancelSceneTempo();
    if (e.host) |h| {
        while (e.pulses.pop()) |_| {}
        // Before the first bar there is only the count.
        return h.playing and std.math.isFinite(h.position) and h.position >= 0;
    }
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
        if (!linked) e.measured.store(0, .monotonic);
    }
    x.halted = false;
    const playing = e.playing.load(.acquire);
    if (playing) {
        const waited = x.fresh;
        x.fresh = null;
        if (if (e.sections.take()) |r| r.* else waited) |request| {
            if (request.id == 0 or request.restart or !e.running) {
                x.section = request;
                x.queued = .{};
                if (request.id != 0) {
                    e.running = false;
                    x.count = null;
                    x.link_bars = 0;
                    e.click.count.store(request.count, .release);
                }
                x.due = .{};
            } else x.queued = request;
        }
    } else {
        // A peer can stop the transport without a local button press.
        // Discard launches left over from that run, but never take the first
        // launch while the main thread is still starting a stopped song.
        if (e.running or x.section.id != 0 or x.queued.id != 0) {
            e.cancelSceneTempo();
            // It may be starting one this very moment. That launch is not left over.
            if (e.sections.take()) |r| x.fresh = if (r.id != 0 and r.restart) r.* else null;
            if (x.fresh == null) e.queued_section.store(0, .release);
            e.click.count.store(0, .release);
        }
        x.section = .{};
        x.queued = .{};
        e.on_stage.store(0, .release);
        e.backup.store(0, .release);
    }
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
pub fn block(x: *Transport, e: *Engine, ctx: *sig.Context, done: usize, requested: bool) void {
    const playing = requested and !x.halted;
    ctx.backup = 0;
    ctx.slope = 0;
    ctx.meters = e.meters.current();
    ctx.arrangement = if (e.lanes.current().count == 0) null else e.lanes.current();
    ctx.cycle_from = 0;
    ctx.cycle_to = 0;
    if (e.host) |h| {
        hosted(h, e, ctx, done, playing);
        if (ctx.playing) recordTime(e, ctx);
        return;
    }
    const clock = e.tempo.state.load(.acquire);
    ctx.course = .{ .base = Tempo.clean(clock.current), .steps = if (e.steps.now) |m| m.steps else &.{} };
    ctx.harmony = if (e.harmony.current().on()) e.harmony.current() else null;
    ctx.recital = if (e.recital.current().count > 0) e.recital.current() else null;
    ctx.spoken = if (e.voice.now) |v| v.bank else null;
    ctx.tuning = e.tuning.current();
    x.pace(e, ctx, if (e.running) e.position - fl(e.shift) else x.startAt(e));
    if (e.synq.live) {
        ctx.course = null;
        ctx.tempo = e.synq.bpm;
        ctx.increment = ctx.tempo * Tempo.unit / e.rate;
        ctx.synq_ticks = e.synq.ticks + fl(done) * ctx.increment;
    } else if (x.follower) |*f| {
        ctx.course = null;
        ctx.tempo = f.calm;
        ctx.increment = step * e.time.?.frame / f.slow.long;
    } else if (e.pulse_tempo > 0 and ctx.course.?.steps.len == 0 and e.on_stage.load(.acquire) == 0) {
        // Follow the previous native block without writing tempo automation
        // or taking ownership away from an active host, map or MIDI clock.
        ctx.course = null;
        ctx.tempo = e.pulse_tempo;
        ctx.increment = ctx.tempo * Tempo.unit / e.rate;
        e.measured.store(@bitCast(@as(f32, @floatCast(ctx.tempo))), .monotonic);
    }
    ctx.jump = false;
    x.soon = null;
    if (!playing) {
        x.count = null;
        x.link_bars = 0;
    }
    if (!playing) e.running = false else if (!e.running or x.follower != null and x.follower.?.begin != null) x.start(e, ctx, done) else if (ctx.synq_ticks) |at| {
        const error_ticks = e.synq.correction(at, e.position);
        // Joining another grid can move phase by several beats. Between
        // joins, gently track clock drift and latency without retriggering.
        if (@abs(error_ticks) > 120 and e.position + error_ticks >= 0) {
            x.skip(e, ctx, error_ticks);
        } else {
            const adjust = error_ticks / (e.rate * 0.1);
            ctx.increment += std.math.clamp(adjust, -0.02 * ctx.increment, 0.02 * ctx.increment);
        }
    } else if (x.leader(e)) |f| {
        const ticks = f.at(x.moment(e, done)) - e.position;
        // Something has stood still for a while, maybe the whole computer.
        if (@abs(ticks) > 480) x.skip(e, ctx, ticks) else ctx.increment *= f.hurry(ticks);
    }
    ctx.playing = e.running;
    ctx.position = e.position;
    ctx.leap = false;
    ctx.takes = true;
    ctx.round = null;
    ctx.writes = e.writing.load(.acquire);
    if (ctx.playing) x.wind(e, ctx, clock);
    if (ctx.playing and x.section.id != 0) {
        const backup = e.backup.load(.acquire);
        if (backup >> 32 == x.section.id) ctx.backup = @truncate(backup);
    }
    x.previous = if (ctx.playing and ctx.course != null) ctx.span() else .{ .bpm = 0 };
    x.previous.bpm += ctx.slope * ctx.increment * fl(ctx.frames);
    ctx.shift = e.shift;
    e.click.left.store(if (x.count) |c| @intFromFloat(@ceil(c.left)) else 0, .monotonic);
    if (x.sent and (!ctx.playing or ctx.jump)) {
        x.say(e, .{ 0xfc, 0, 0 }, x.when(e, fl(done) - if (ctx.jump) 3 * early * e.rate else 0), false);
        x.sent = false;
        x.cue = null;
    }
    x.tell(e, ctx, done);
}
/// The song is that of another program, which says anew with each buffer where it is.
fn hosted(h: *const Engine.Host, e: *Engine, ctx: *sig.Context, done: usize, playing: bool) void {
    ctx.tempo = h.pace();
    ctx.increment = ctx.tempo * Tempo.unit / e.rate;
    ctx.course = .{ .base = ctx.tempo, .steps = &.{} };
    ctx.harmony = if (e.harmony.current().on()) e.harmony.current() else null;
    ctx.recital = if (e.recital.current().count > 0) e.recital.current() else null;
    ctx.spoken = if (e.voice.now) |v| v.bank else null;
    ctx.tuning = e.tuning.current();
    ctx.jump = false;
    if (playing) {
        const at = h.position + fl(done) * ctx.increment;
        // It rounds, and it may have changed its tempo within the last buffer.
        if (!e.running or @abs(at - e.position) > @max(4, 2 * ctx.increment)) jump(e, ctx, at) else e.position = at;
    }
    e.running = playing;
    ctx.playing = playing;
    ctx.position = e.position;
    ctx.leap = false;
    ctx.takes = true;
    ctx.round = null;
    ctx.writes = false;
    ctx.shift = 0;
}
/// Goes at the tempo of a place on the timeline.
fn pace(_: *const Transport, e: *const Engine, ctx: *sig.Context, place: f64) void {
    ctx.tempo = ctx.course.?.at(place);
    ctx.increment = ctx.tempo * Tempo.unit / e.rate;
}
/// While bars are counted: the place on the timeline where the song would be if it had
/// begun with them. That can be before all of it.
pub fn ahead(x: *const Transport) ?f64 {
    const c = x.count orelse return null;
    return c.to - c.left;
}
fn startAt(x: *const Transport, e: *const Engine) f64 {
    return if (x.section.id != 0) fl(x.section.from) else fl(@max(0, e.start.load(.monotonic)));
}
fn range(x: *const Transport, e: *const Engine) Engine.Loop {
    return if (x.section.id == 0) @bitCast(e.loop.load(.monotonic)) else .{ .from = x.section.from, .to = x.section.to };
}
fn arrived(x: *Transport, e: *Engine) void {
    e.on_stage.store(x.section.id, .release);
    _ = e.queued_section.cmpxchgStrong(x.section.id, 0, .acq_rel, .acquire);
}
/// The timeline goes along with the song until its loop ends, or up to the bar
/// after which somebody wants to be elsewhere. There it leaps, and the song itself
/// goes on. The block ends where that happens.
fn wind(x: *Transport, e: *Engine, ctx: *sig.Context, clock: Tempo.Clock.State) void {
    var loop = x.range(e);
    const due = x.due;
    x.due = .{};
    // Where another part of the timeline has begun, if one has.
    var edge: ?f64 = null;
    if (ctx.jump and x.section.id != 0) x.arrived(e);
    if (!ctx.jump) {
        var hop = if (due.hop) e.hop.swap(-1, .acq_rel) else -1;
        if ((due.hop or due.end != 0) and x.queued.id != 0) {
            x.section = x.queued;
            x.queued = .{};
            e.backup.store(0, .release);
            x.arrived(e);
            hop = x.section.from;
            loop = x.range(e);
        } else if (hop >= 0 and x.section.id != 0) {
            x.section = .{};
            x.arrived(e);
            e.backup.store(0, .release);
            loop = x.range(e);
        }
        if (hop >= 0) {
            e.shift = @as(i64, @intFromFloat(@floor(ctx.position + epsilon))) - hop;
            ctx.leap = true;
            edge = @floor(ctx.position + epsilon);
        } else if (loop.on() and due.end == loop.to) {
            if (x.section.stop) {
                x.section = .{};
                x.halted = true;
                ctx.playing = false;
                e.running = false;
                // Somebody may launch a section during this very buffer. If it is ready
                // by now, the next one begins it. If it is not, whoever launches says
                // afterwards that the song plays, and that comes after this here.
                _ = e.playing.swap(false, .acq_rel);
                if (e.sections.waiting() and e.queued_section.load(.acquire) != 0) {
                    _ = e.playing.swap(true, .acq_rel);
                    // Unless they have stopped it since.
                    if (e.queued_section.load(.acquire) == 0) e.playing.store(false, .release);
                }
                e.on_stage.store(0, .release);
                e.backup.store(0, .release);
                return;
            }
            edge = fl(e.shift + loop.to);
            e.shift += loop.to - loop.from;
            ctx.leap = true;
        }
    }
    // A row tempo and the queued clips must turn on the very same sample.
    // Split there first, then carry the fraction of the old frame below.
    if (clock.queued != 0 and ctx.course != null and ctx.course.?.steps.len == 0 and x.section.id == 0) {
        ctx.shift = e.shift;
        const turn = Track.downbeat(ctx);
        if (ctx.jump or (turn != null and turn.?.frame == 0)) {
            if (e.tempo.apply(clock)) {
                ctx.course.?.base = Tempo.clean(clock.queued);
                if (!ctx.jump) edge = fl(turn.?.tick);
            }
        } else if (turn) |bar| ctx.frames = bar.frame;
    }
    var next: ?i64 = null;
    if (ctx.course) |c| {
        const shift = fl(e.shift);
        if (edge == null) if (c.before(ctx.position - shift)) |at| {
            edge = fl(at + e.shift);
        };
        // Carry the fraction of a frame across the boundary in seconds.
        if (edge) |at| if (!ctx.jump and x.previous.bpm > 0 and ctx.position > at) {
            const over = ctx.position - at;
            if (over < -x.previous.ticks(-1 / e.rate)) {
                const elapsed = -x.previous.seconds(-over);
                e.position = at + c.span(at - shift).ticks(elapsed);
                ctx.position = e.position;
            }
        };
        const span = c.span(ctx.position - shift);
        ctx.tempo = span.bpm;
        ctx.slope = span.slope;
        ctx.increment = span.bpm * Tempo.unit / e.rate;
        next = c.after(ctx.position - shift);
    }
    ctx.shift = e.shift;
    if (loop.on() and !x.section.stop) {
        ctx.cycle_from = loop.from;
        ctx.cycle_to = loop.to;
    }
    recordTime(e, ctx);
    const here = ctx.position - fl(e.shift);
    var end = fl(ctx.frames);
    // Events use the exact frame offset. Keep the linear approximation for
    // devices that read a single increment within a fraction of a sample.
    if (ctx.slope != 0) end = @min(end, @max(1, @floor(@sqrt(0.25 * e.rate / (Tempo.unit * @abs(ctx.slope))))));
    const boundary = Boundary{ .ctx = ctx, .here = here, .next = next };
    if (next) |at| end = @min(end, boundary.frame(fl(at)));
    if (ctx.meters.len != 0) {
        const bar = ctx.meters.at(@intFromFloat(@floor(here + epsilon)));
        if (ctx.meters.has(bar.end)) end = @min(end, boundary.frame(fl(bar.end)));
    }
    // Recording begins and ends with the first frame of a block.
    const punch: Engine.Loop = @bitCast(e.punch.load(.monotonic));
    if (punch.on()) {
        const from = here >= fl(punch.from) - epsilon;
        const over = here >= fl(punch.to) - epsilon;
        ctx.takes = from and !over;
        if (!over) end = @min(end, boundary.frame(fl(if (from) punch.to else punch.from)));
    }
    // Whoever is behind the end already goes on from there.
    if (loop.on() and here < fl(loop.to) - epsilon) {
        if (!x.section.stop and here >= fl(loop.from) - epsilon) ctx.round = loop.from;
        const left = boundary.frame(fl(loop.to));
        if (left <= end) {
            end = left;
            x.due.end = loop.to;
        }
    }
    // The end of the loop is as good as a bar.
    if (x.queued.id != 0 or e.hop.load(.acquire) >= 0) {
        const bar = ctx.meters.at(@intFromFloat(@floor(here + epsilon))).end;
        const left = boundary.frame(fl(bar));
        x.due.hop = left <= end or x.due.end != 0;
        end = @min(end, left);
    }
    ctx.frames = @intFromFloat(@max(1, end));
    if (ctx.slope != 0) ctx.increment = ctx.span().ticks(fl(ctx.frames) / e.rate) / fl(ctx.frames);
}

// Schedule arrivals before committing punch, loop or launch decisions.
fn recordTime(e: *Engine, ctx: *sig.Context) void {
    const bar = ctx.meters.at(@intFromFloat(@floor(ctx.place() + epsilon)));
    e.past.stamp(ctx.jump, ctx.position, ctx.increment, ctx.span(), .{ .shift = ctx.shift, .leap = ctx.leap, .cycle_from = ctx.cycle_from, .cycle_to = ctx.cycle_to, .meter = bar.meter });
    if (e.plan) |plan| ctx.frames = e.past.limit(plan.arrivals, ctx.frames);
}
const Boundary = struct {
    ctx: *const sig.Context,
    here: f64,
    next: ?i64,

    fn frame(b: Boundary, tick: f64) f64 {
        // The current slope is only defined as far as the next point.
        if (b.next) |n| if (tick > fl(n)) return std.math.inf(f64);
        const distance = tick - b.here;
        const frames = if (b.ctx.slope == 0) distance / b.ctx.increment else b.ctx.span().seconds(distance) * b.ctx.rate;
        return @ceil(frames - epsilon);
    }
};
/// The leader, as long as its clock ticks.
fn leader(x: *Transport, e: *const Engine) ?*Follower {
    const f = if (x.follower) |*y| y else return null;
    return if (f.alive(fl(e.time.?.now))) f else null;
}
/// The song begins, or it goes on elsewhere.
fn start(x: *Transport, e: *Engine, ctx: *sig.Context, done: usize) void {
    var to = x.startAt(e);
    // Frames until then. It is better to be less than one too early.
    var wait: f64 = 0;
    const bars = @max(x.link_bars, e.click.count.swap(0, .acquire));
    x.link_bars = 0;
    if (ctx.synq_ticks) |at| {
        if (x.count == null) {
            wait = e.synq.delay(at, to) / ctx.increment;
            if (wait >= 1 - epsilon) {
                x.link_bars = bars;
                ctx.frames = @intFromFloat(@max(1, @min(fl(ctx.frames), wait + epsilon)));
                x.soon = wait;
                return;
            }
        }
    } else if (x.follower) |*f| {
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
    // Whoever follows another device begins with that. The count begins with a bar,
    // wherever the song does, and anew if somebody wants it to begin elsewhere.
    const n = if (x.follower != null) 0 else if (x.count) |c| c.bars else bars;
    if (n == 0) x.count = null else {
        if (x.count == null or x.count.?.to != to) x.count = .{ .bars = n, .to = to, .left = @max(0, wait) * ctx.increment + to - fl(ctx.meters.earlier(@intFromFloat(@floor(to + epsilon)), n)) };
        wait = x.count.?.left / ctx.increment;
    }
    if (wait < 1 - epsilon) {
        x.count = null;
        if (x.follower) |*f| f.begin = null;
        if (ctx.synq_ticks) |at| e.synq.started(at, to);
        return jump(e, ctx, to);
    }
    ctx.frames = @intFromFloat(@max(1, @min(fl(ctx.frames), wait + epsilon)));
    x.soon = wait;
}
/// The song goes on so many ticks later, or earlier. The timeline does not leave
/// its loop for that.
fn skip(x: *Transport, e: *Engine, ctx: *sig.Context, ticks: f64) void {
    const loop = x.range(e);
    const before = e.position - fl(e.shift);
    var shift = e.shift;
    const over = before + ticks - fl(loop.from);
    if (loop.on() and before < fl(loop.to) and over >= 0) {
        const long: i64 = loop.to - loop.from;
        shift += @as(i64, @intFromFloat(@floor(over / fl(long)))) * long;
    }
    jump(e, ctx, e.position + ticks);
    if (e.position >= fl(shift)) e.shift = shift;
}
fn jump(e: *Engine, ctx: *sig.Context, to: f64) void {
    e.position = to;
    e.shift = 0;
    e.hop.store(-1, .release);
    e.running = true;
    ctx.jump = true;
}
/// Sends the ticks of one block to whoever follows us.
fn tell(x: *Transport, e: *Engine, ctx: *const sig.Context, done: usize) void {
    const giving = e.ticking.load(.acquire);
    var speed = ctx.increment;
    if (ctx.jump) {
        x.next = @intFromFloat(@ceil(ctx.position / step - 1e-6));
        x.elapsed = (ctx.course orelse Tempo.Course{ .base = ctx.tempo }).seconds(0, ctx.position);
    }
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
                x.say(e, .{ 0xf2, @intCast(n & 127), @intCast(n >> 7) }, x.when(e, fl(done) - 2 * early * e.rate), late);
            }
            x.late = late;
            x.sent = true;
        }
    }
    while (true) {
        const frame = if (ctx.slope != 0) ctx.frameOf(fl(x.next * step)) else (fl(x.next * step) - x.beat) / speed;
        if (frame >= fl(ctx.frames)) break;
        const at = fl(done) + @max(0, frame);
        // The first tick of the song takes the place of one that comes with it.
        const same = if (x.soon) |s| (s - frame) * speed < step / 2 else false;
        if (giving and !same) {
            if (x.cue == x.next) {
                x.cue = null;
                x.say(e, .{ if (x.next == 0) 0xfa else 0xfb, 0, 0 }, x.when(e, at - early * e.rate), x.late);
            }
            _ = e.outbox.push(.{
                .time = x.when(e, at),
                .message = .{ 0xf8, 0, 0 },
                .seconds = if (ctx.playing) x.elapsed + @max(0, frame) / e.rate else null,
                .long = @floatCast(x.tickSeconds(e, ctx, speed)),
            });
        }
        x.next += 1;
    }
    x.beat += fl(ctx.frames) * speed;
    if (ctx.playing) x.elapsed += fl(ctx.frames) / e.rate;
}
/// Time code fills the interval up to the next clock tick. A ramp or tempo
/// change can span several audio blocks within that interval.
fn tickSeconds(x: *const Transport, e: *const Engine, ctx: *const sig.Context, speed: f64) f64 {
    const even = step / (speed * e.rate);
    const course = ctx.course orelse return even;
    if (!ctx.playing or course.steps.len == 0) return even;
    const from = x.next * step - ctx.shift;
    const to = from + step;
    const loop = x.range(e);
    if (!loop.on() or x.section.stop or from >= loop.to or to <= loop.to) return course.seconds(fl(from), fl(to));
    // The clock goes on, but the tempo map returns to the loop start.
    const left = to - loop.to;
    const length = loop.to - loop.from;
    var sum = course.seconds(fl(from), fl(loop.to));
    if (left >= length) sum += fl(@divTrunc(left, length)) * course.seconds(fl(loop.from), fl(loop.to));
    return sum + course.seconds(fl(loop.from), fl(loop.from + @mod(left, length)));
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
