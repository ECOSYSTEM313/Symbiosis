//! Connects the main thread and the MIDI threads to the audio thread.
//! `render` never waits, allocates or frees.
const std = @import("std");
const Meter = @import("meter.zig");
const sig = @import("signal.zig");
const Patch = @import("patch.zig");
const Track = @import("track.zig");
const Module = @import("module.zig");
const Ring = @import("ring.zig").Ring;
const Inlet = @import("inlet.zig");
const SynQ = @import("synq.zig");
const Transport = @import("transport.zig");
const Follower = @import("sync.zig");
const Outlet = @import("outlet.zig");
const Tempo = @import("tempo.zig");
const Retro = @import("retro.zig");
const Relay = @import("score.zig").Relay;
const Harmony = @import("theory").Harmony;
const Recital = @import("words").Recital;
const Spoken = @import("words").Spoken;
const Table = @import("theory").Tuning.Table;
const Calm = @import("calm.zig");
pub const Host = @import("host.zig");
const Plan = Patch.Plan;
const Engine = @This();
const Print = @import("../DJ/print.zig");
const Atomic = @import("wide").Value;

/// A message from a MIDI device. Times are the computer's own clock.
pub const Played = struct {
    time: u64,
    on: bool = false,
    pitch: u7 = 0,
    velocity: u7 = 0,
    trial: bool = false,
    pad: bool = false,
    port: u8 = sig.computer,
    channel: u4 = 0,
    move: ?sig.Move = null,
};
/// `late` is only for devices that follow the song since a moment ago. A message is for
/// all devices that play what the tracks play, or for a single one.
pub const Sent = struct {
    time: u64,
    message: [3]u8,
    late: bool = false,
    to: u8 = everybody,
    /// With a tick of the clock while the song plays: the seconds of the song by then, and
    /// those until the next tick. They pass as they do on a wall, whatever the tempo does.
    seconds: ?f64 = null,
    long: f32 = 0,
};
/// A complete control gesture, directed at one particular connected endpoint.
pub const Control = struct { time: u64, port: u8, endpoint: u32 = 0, bytes: [96]u8, len: u8 };
pub const everybody = 255;
pub const Clock = Inlet.Clock;
pub const no_cue = 255;
/// The part of the timeline that is played round and round, in ticks. Without a
/// length there is none.
pub const Loop = packed struct(u64) {
    from: u32 = 0,
    to: u32 = 0,
    pub fn on(l: Loop) bool {
        return l.to > l.from;
    }
};

/// A stage launch is copied once. The audio thread never reads the editable
/// set list. A zero id releases the stage and restores the ordinary loop.
pub const Section = struct {
    id: u32 = 0,
    from: u32 = 0,
    to: u32 = 0,
    stop: bool = false,
    count: u8 = 0,
    restart: bool = false,
};
sections: @import("exchange.zig").Exchange(Section) = .{ .slots = @splat(.{}) },
on_stage: Atomic(u32) = .init(0),
queued_section: Atomic(u32) = .init(0),
/// High half is the section id, low half is the direct backup channel.
backup: Atomic(u64) = .init(0),

alloc: std.mem.Allocator,
rate: f64,
// Main thread.
policy: Patch.Policy = .{},
// Main-thread choice for the next private export only.
parallel_bounce: bool = false,
stale: bool = false,
plans: std.ArrayList(*Plan) = .empty,
serial: u64 = 0,
/// How late the modules were when the last plan was made.
lateness: u64 = 0,
/// What `steps` was given last. It lives until that gets another one.
map: ?*const Tempo.Map = null,
/// What `harmony` was given last.
chords: Harmony = .{},
/// What `recite` was given last, and a sum over its text.
said: Recital = .{},
said_sum: u64 = 0,
/// The sum of the speech that `voice` was given last.
voiced: u64 = 0,
/// What `tuning` was given last.
tuned: Table = .usual,
tuning_busy: Atomic(bool) = .init(false),
// Shared.
next: Atomic(?*Plan) = .init(null),
/// The plan in use. Older ones are no longer touched.
seen: Atomic(u64) = .init(0),
profile: @import("load.zig").Switch = .{},
playing: Atomic(bool) = .init(false),
/// Beats per minute, in hundredths. That is the tempo until the timeline has another one.
tempo: Tempo.Clock = .{},
pulse_tempo: f64 = 0,
/// The places from which on it does.
steps: Relay(Tempo.Map) = .{},
voice: Relay(Spoken.Handle) = .{},
/// Last signature map sent to the audio thread.
lanes: @import("exchange.zig").Exchange(@import("curves.zig")) = .{ .slots = @splat(.{}) },
sent_meters: Meter = .{},
meters: @import("exchange.zig").Exchange(Meter) = .{ .slots = @splat(.{}) },
tuning: @import("exchange.zig").Exchange(Table) = .{ .slots = @splat(.usual) },
harmony: @import("exchange.zig").Exchange(Harmony) = .{ .slots = @splat(.{}) },
recital: @import("exchange.zig").Exchange(Recital) = .{ .slots = @splat(.{}) },
/// Song position in ticks, as float bits, and -1 while stopped.
clock: Atomic(u64) = .init(@bitCast(@as(f64, -1))),
frames: Atomic(u64) = .init(0),
/// Ticks heard by the performer since opening this session, including rests.
performance: f64 = 0,
heard_ticks: Atomic(u64) = .init(0),
/// Set by the main thread: the place on the timeline where Play begins, its
/// `Loop`, and where it goes on from the next bar on, or -1.
start: Atomic(i64) = .init(0),
loop: Atomic(u64) = .init(0),
hop: Atomic(i64) = .init(-1),
/// Set by the main thread: what the grid plays is written down.
writing: Atomic(bool) = .init(false),
/// Set by the main thread: a `Loop` outside of which nobody records, if it has a
/// length.
punch: Atomic(u64) = .init(0),
/// The place on the timeline in ticks, as float bits, and -1 while stopped.
line: Atomic(u64) = .init(@bitCast(@as(f64, -1))),
/// From the thread that reads the MIDI devices, and to the one that writes to them.
inbox: Ring(Played, 1024) = .{},
pad_repeat: @import("pad_repeat.zig") = .{},
outbox: Ring(Sent, 1024) = .{},
controls: Ring(Control, 128) = .{},
control_ports: [sig.devices]struct { wait: usize = 0, next: usize = 0 } = @splat(.{}),
sending: Atomic(bool) = .init(false),
/// The clock of another device, and whether the song follows it. In milliseconds,
/// how much later than the leader.
pulses: Ring(Follower.Pulse, 1024) = .{},
follow: Atomic(bool) = .init(false),
synq: SynQ = .{},
nudge: Atomic(i32) = .init(0),
/// Its tempo as float bits, below zero while it is silent, and zero while the
/// song goes its own way.
measured: Atomic(u32) = .init(0),
/// Main thread: the tempo that a launched row has asked for, as long as nobody has
/// looked at what came of it. 0 is none. A tempo that a row brings is played, not
/// edited, and so is no step to take back.
rowed: f32 = 0,
/// The same for the row before, whose tempo has come and which the next row
/// followed before anybody looked.
rowed_before: f32 = 0,
/// Others follow our clock, and somebody has just begun to.
ticking: Atomic(bool) = .init(false),
recall: Atomic(bool) = .init(false),
/// Keys of the computer and of the piano roll, from the main thread.
typed: Ring(Played, 256) = .{},
/// Opt-in post-master history. Only swapped while audio is stopped.
dj: Atomic(?*Print) = .init(null),
/// What the browser plays, past the rack, and the metronome.
preview: @import("preview.zig") = .{},
click: @import("click.zig") = .{},
/// Where a device writes what comes in from outside, if there is one. It is set
/// before playback begins.
inlet: ?*Inlet = null,
/// The outputs of the device beside the master, if there is one, and which of its pairs
/// plays the metronome and the browser. Without that pair, the master does. The first is
/// set before playback begins.
sides: ?*sig.Sides = null,
/// A whole new patch must never inherit the previous hardware permission.
cv_generation: Atomic(u32) = .init(0),
cue: Atomic(u8) = .init(no_cue),
room: @import("room.zig") = .{},
/// Takes along what is played. See `attach`.
outlet: Atomic(?*Outlet) = .init(null),
/// The outbox was full, so what sounds outside is no longer known.
lost: Atomic(bool) = .init(false),
/// How many frames before it is heard a buffer is surely worked out, as long as nothing
/// changes. So much earlier something can leave that takes a while outside.
lead: Atomic(u32) = .init(0),
/// The last minute of what the master plays, and whose that is. See `keepMix`.
retro: Retro.Seat = .{},
kept: ?*Retro = null,
/// Another program that all of this plays inside of. It is set before playback begins,
/// and only the audio thread looks into it.
host: ?*Host = null,
// Audio thread.
plan: ?*Plan = null,
/// Claimed by the audio thread, possibly waiting for a song fade to finish.
pending: ?*Plan = null,
running: bool = false,
position: f64 = 0,
/// So many ticks the timeline is behind that.
shift: i64 = 0,
transport: Transport = .{},
past: Tempo.Past = .{},
time: ?Clock = null,
/// That time in the last buffers.
ahead: struct { sum: f64 = 0, count: u32 = 0 } = .{},
/// A controller with MPE sends thousands of messages in a second, and large buffers
/// bring all of them at once.
live: [1024]sig.Live = undefined,
input: [sig.inputs][sig.block]f32 = undefined,
/// How many tracks hold each note on each MIDI channel.
outside: [16][128]u8 = @splat(@splat(0)),
/// When the last message to a device is due. None overtakes another.
due: u64 = 0,
/// How much of the song is let through, up to `veil`. One goes before another
/// one comes.
shade: usize = veil,
/// Seconds of silence while stopped, and the settings at that time.
quiet: f64 = 0,
settings: u64 = 0,
/// Oscillators run even when nobody hears them. After this many seconds of
/// silence the whole rack rests until a key, a knob, a cable or Play wakes it.
const patience = 10;
/// Frames.
const veil = 256;

pub fn deinit(e: *Engine) void {
    e.synq.deinit();
    for (e.plans.items) |p| p.destroy();
    e.plans.deinit(e.alloc);
    if (e.dj.load(.monotonic)) |p| p.deinit();
    if (e.kept) |r| r.deinit();
    e.preview.deinit();
    e.steps.deinit();
    e.voice.deinit();
}
/// Main thread: the audio thread changes over at its next block.
pub fn monitor(e: *Engine, patch: *const Patch, policy: Patch.Policy) !void {
    const old = e.policy;
    errdefer e.policy = old;
    e.policy = policy;
    try e.publish(patch);
}
pub fn publish(e: *Engine, patch: *const Patch) !void {
    errdefer e.stale = true;
    try e.plans.ensureUnusedCapacity(e.alloc, 1);
    const plan = try patch.compileWith(e.policy);
    e.stale = false;
    e.serial += 1;
    plan.serial = e.serial;
    e.lateness = patch.lateness();
    for (patch.modules.items) |m| {
        if (m.kind == .plugin) {
            var cabled = Module.Plugin.Jacks{};
            for (patch.cables.items) |c| {
                if (c.muted) continue;
                if (c.to == m.id) cabled.in.set(c.input);
                if (c.from == m.id) cabled.out.set(c.output);
            }
            m.state.plugin.listen(&cabled, !m.planned);
        }
        m.planned = true;
    }
    e.plans.appendAssumeCapacity(plan);
    // Only the side that wins the exchange may touch the previous pointer.
    // An unclaimed edit never reached the audio thread and can retire now,
    // even if the device has stopped requesting buffers.
    if (e.next.swap(plan, .acq_rel)) |skipped| {
        const at = e.plans.items.len - 2;
        std.debug.assert(e.plans.items[at] == skipped);
        _ = e.plans.orderedRemove(at);
        skipped.destroy();
    }
    e.collect();
}
/// Main thread, and only while nothing renders: from now on it has another rate. What
/// still sounded is over.
pub fn pace(e: *Engine, rate: f64) void {
    if (e.dj.swap(null, .monotonic)) |p| p.deinit();
    e.dropMix();
    e.rate = rate;
    e.quiet = 2 * patience;
}
/// Main thread: free the plans that playback has left behind.
pub fn collect(e: *Engine) void {
    e.voice.collect();
    const seen = e.seen.load(.acquire);
    while (e.plans.items.len > 0 and e.plans.items[0].serial < seen) e.plans.orderedRemove(0).destroy();
}
/// From now on somebody takes along what is played, until `detach`.
pub fn attach(e: *Engine, o: *Outlet) void {
    std.debug.assert(e.outlet.load(.monotonic) == null);
    e.outlet.store(o, .release);
}
/// Not the audio thread. While that one works on a buffer, it has the outlet to
/// itself, and this waits for the rest of the buffer.
pub fn detach(e: *Engine, o: *Outlet) void {
    while (e.outlet.cmpxchgWeak(o, null, .acquire, .monotonic) != null) std.Thread.yield() catch {};
}
/// Queue overruns for notes, controllers and clock, in either direction.
pub fn midiDrops(e: *const Engine) u32 {
    return e.inbox.rejected.load(.monotonic) +| e.typed.rejected.load(.monotonic) +| e.outbox.rejected.load(.monotonic) +| e.controls.rejected.load(.monotonic) +| e.pulses.rejected.load(.monotonic);
}
pub fn clearMidiDrops(e: *Engine) void {
    inline for (.{ &e.inbox, &e.typed, &e.outbox, &e.controls, &e.pulses }) |q| q.rejected.store(0, .monotonic);
}
/// Audio thread: with the next block, a song that plays begins anew.
pub fn rewind(e: *Engine) void {
    e.running = false;
}
/// Main thread: the position in ticks, or null while stopped. It goes on and on,
/// whatever the timeline does.
pub fn where(e: *const Engine) ?f64 {
    const at: f64 = @bitCast(e.clock.load(.monotonic));
    return if (at < 0) null else at;
}
/// Main thread: the place on the timeline, or null while stopped.
pub fn place(e: *const Engine) ?f64 {
    const at: f64 = @bitCast(e.line.load(.monotonic));
    return if (at < 0) null else at;
}

/// Main thread: the tempo of the timeline changes at these places from now on.
pub fn chart(e: *Engine, steps: []const Tempo.Step) !void {
    const old: []const Tempo.Step = if (e.map) |m| m.steps else &.{};
    const same = old.len == steps.len and for (old, steps) |a, b| {
        if (!std.meta.eql(a, b)) break false;
    } else true;
    if (same) return e.steps.collect();
    const new = try Tempo.Map.create(e.alloc, steps);
    if (steps.len != 0) e.cancelSceneTempo();
    e.map = new;
    e.steps.give(new);
}
/// Main thread: the keys have these pitches from now on.
pub fn tune(e: *Engine, table: *const Table) void {
    // In other programs it is the audio thread that hears of a new one.
    while (e.tuning_busy.swap(true, .acquire)) std.atomic.spinLoopHint();
    defer e.tuning_busy.store(false, .release);
    if (e.tuned.same(table)) return;
    const serial = e.tuned.serial +% 1;
    e.tuned = table.*;
    e.tuned.serial = serial;
    e.tuning.publish(&e.tuned);
}
/// Main thread: the song has these chords from now on.
pub fn harmonize(e: *Engine, chords: *const Harmony) void {
    if (e.chords.same(chords) and std.meta.eql(e.chords.home, chords.home)) return;
    // Two songs can have come to the same number.
    const serial = e.chords.serial +% 1;
    e.chords = chords.*;
    e.chords.serial = serial;
    e.harmony.publish(&e.chords);
}
/// Main thread: the song has these lyrics from now on.
pub fn recite(e: *Engine, text: []const u8) void {
    // Without any text the sum stays at where it starts.
    const sum = if (text.len == 0) 0 else std.hash.Wyhash.hash(1, text);
    if (sum == e.said_sum) return;
    e.said_sum = sum;
    e.said.read(text);
    e.recital.publish(&e.said);
}
/// Main thread: the tempo of the timeline.
pub fn course(e: *const Engine) Tempo.Course {
    return .{ .base = Tempo.clean(e.tempo.load(.monotonic)), .steps = if (e.map) |m| m.steps else &.{} };
}
/// Main thread: the beats in a minute that the song goes by now, or with which it
/// begins.
pub fn speed(e: *const Engine) f64 {
    const v: f32 = @bitCast(e.measured.load(.monotonic));
    return if (v == 0) e.course().at(e.place() orelse @floatFromInt(e.start.load(.monotonic))) else @abs(v);
}

/// Main thread: a row of the grid can bring its own tempo. Only the free-running
/// grid owns BPM: not under a host, a clock that is followed, SynQ, a show on
/// stage, or a timeline with tempo changes of its own. An export of the rows goes
/// by the same rule, so that it sounds as the rows do when they are launched.
pub fn rowsSetTempo(e: *const Engine) bool {
    return e.host == null and !e.follow.load(.acquire) and !e.synq.on() and
        e.on_stage.load(.acquire) == 0 and e.course().steps.len == 0;
}
/// Main thread: whether the tempo that counts now is one that a row has brought, and
/// not one that somebody set. Asking uses the answer up.
pub fn rowBrought(e: *Engine) bool {
    const now = e.tempo.load(.acquire);
    const yes = now == e.rowed or now == e.rowed_before;
    // A wish that still waits for its bar stays, unless the tempo was set by hand:
    // that has called it off.
    if (now == e.rowed or !yes) e.rowed = 0;
    e.rowed_before = 0;
    return yes;
}
/// Main thread: the tempo was set from outside of the rows.
pub fn forgetRows(e: *Engine) void {
    e.rowed = 0;
    e.rowed_before = 0;
}
/// Main thread. Launching a different row replaces the request, even if the
/// new row inherits the current tempo.
pub fn sceneTempo(e: *Engine, bpm: ?f32) void {
    const value = bpm orelse return e.cancelSceneTempo();
    if (!std.math.isFinite(value) or value <= 0 or !e.rowsSetTempo() or
        e.queued_section.load(.acquire) != 0) return e.cancelSceneTempo();
    if (e.rowed != 0 and e.tempo.load(.acquire) == e.rowed) e.rowed_before = e.rowed;
    e.rowed = value;
    if (e.playing.load(.acquire) and e.where() != null) {
        e.tempo.queue(value);
    } else {
        e.tempo.store(value, .release);
    }
}
pub fn cancelSceneTempo(e: *Engine) void {
    e.tempo.cancel();
    // What a row has set already stays its own.
    if (e.tempo.load(.acquire) != e.rowed) e.rowed = 0;
}

/// The clock source belongs to this performance, not to the project.
pub fn enableSynq(e: *Engine, yes: bool) !void {
    if (yes and e.host != null) return error.SynqUnavailable;
    try e.synq.enable(yes, e.speed());
    if (yes) {
        e.cancelSceneTempo();
        e.follow.store(false, .release);
    }
}
pub fn launchSection(e: *Engine, section: Section) void {
    e.cancelSceneTempo();
    var copy = section;
    copy.restart = !e.playing.load(.acquire) or e.where() == null;
    if (copy.restart) e.click.count.store(copy.count, .release);
    e.hop.store(-1, .release);
    e.queued_section.store(copy.id, .release);
    e.sections.publish(&copy);
    e.perform(true);
}
pub fn releaseSection(e: *Engine) void {
    e.sections.publish(&.{});
    e.on_stage.store(0, .release);
    e.queued_section.store(0, .release);
    e.backup.store(0, .release);
}

/// Explicit transport gestures may be shared with peers. Auditions, imports
/// and automatic stops are local and write playing directly.
pub fn perform(e: *Engine, play_now: bool) void {
    if (!play_now) {
        e.cancelSceneTempo();
        e.click.count.store(0, .release);
        e.releaseSection();
    }
    if (e.playing.swap(play_now, .acq_rel) != play_now) e.synq.announce(play_now);
}
/// Main thread. Allocate once, after opening the performance view.
pub fn rememberMix(e: *Engine) !void {
    if (e.dj.load(.monotonic) == null) e.dj.store(try Print.init(e.alloc, e.rate), .release);
}
/// Main thread: from now on so many seconds of the master stay in memory.
pub fn keepMix(e: *Engine, seconds: f64) !void {
    if (e.kept) |r| if (r.rate == e.rate) return;
    e.dropMix();
    const r = try Retro.init(e.alloc, e.rate, seconds);
    e.kept = r;
    e.retro.lend(r);
}
pub fn dropMix(e: *Engine) void {
    const r = e.kept orelse return;
    e.retro.withdraw(r);
    r.deinit();
    e.kept = null;
}
pub fn render(e: *Engine, out: []sig.Pair) void {
    e.renderDuplex(out, &.{}, 0);
}

/// Synchronous device input for this callback only. The driver has already
/// aligned the input frames to playback. Never retain the borrowed samples.
pub fn renderDuplex(e: *Engine, out: []sig.Pair, samples: []const f32, channels: usize) void {
    const calm = Calm.hold();
    defer calm.drop();
    if (e.sides) |s| s.begin(out.len);
    if (out.len == 0) return;
    const valid = channels > 0 and channels <= sig.inputs and samples.len % channels == 0 and samples.len / channels == out.len;
    e.play(out, samples, if (valid) channels else 0);
    const ear = if (e.sides) |s| s.of(e.cue.load(.monotonic)) orelse out else out;
    e.preview.mix(@floatCast(e.rate), ear);
    e.click.mix(@floatCast(e.rate), ear);
}
fn play(e: *Engine, out: []sig.Pair, samples: []const f32, channels: usize) void {
    // Another song waits until this one is gone, unless that is silent anyway.
    var leaves = if (e.staged()) |new| e.quiet <= patience and e.plan != null and new.strange(e.plan.?) else false;
    if (!leaves) e.change(0);
    @memset(out, sig.both(0));
    const outlet = e.outlet.swap(null, .acquire);
    defer if (outlet) |o| e.outlet.store(o, .release);
    e.measure();
    const history = e.dj.load(.acquire);
    const playing = e.transport.begin(e);
    const live = e.listen(out.len);
    const open = if (channels != 0) true else if (e.host) |h| h.loud(out.len) else if (e.inlet) |x| x.begin(e.time, out.len) else false;
    if (playing or live.len > 0 or e.pad_repeat.count > 0 or open or outlet != null or e.turned()) e.quiet = 0;
    // A loop can outlast both its source and the transport. A queued first
    // punch or a long silent stretch inside a take must also advance.
    if (e.quiet > patience) if (e.plan) |p| {
        for (p.loopers) |m| if (m.state.fx.fx.loop_loom.state.awake()) {
            e.quiet = 0;
            break;
        };
    };
    const rests = e.quiet > patience;
    const profile = e.profile.begin(rests);
    if (rests) if (e.plan) |p| p.rest();
    defer _ = e.frames.fetchAdd(out.len, .monotonic);
    var heard: usize = 0;
    var ctx = sig.Context{ .rate = e.rate, .tempo = 0, .playing = false, .jump = false, .position = 0, .increment = 0, .frames = 0, .past = &e.past };
    if (e.sides) |s| ctx.cues = e.room.destinations(s);
    var done: usize = 0;
    while (done < out.len) : (done += ctx.frames) {
        ctx.frames = @min(sig.block, out.len - done);
        if (rests) e.pulse_tempo = 0;
        e.transport.block(e, &ctx, done, playing);
        e.pulse_tempo = 0;
        ctx.external_tempo = &e.pulse_tempo;
        ctx.performance = e.performance;
        e.performance += ctx.increment * @as(f64, @floatFromInt(ctx.frames));
        defer e.past.pass(ctx.frames);
        // Before the song begins, somebody may want to hear some beats of it.
        const counted = e.transport.ahead();
        if (counted != null or ctx.playing and e.click.on.load(.monotonic)) e.click.lookAt(&ctx, counted orelse ctx.place(), done, e.behind());
        if (rests) {
            if (history) |p| p.push(&ctx, out[done..][0..ctx.frames]);
            e.retro.push(&ctx, out[done..][0..ctx.frames], 0);
            continue;
        }
        if (leaves and e.shade == 0) {
            e.change(done);
            leaves = false;
        }
        const first = heard;
        while (heard < live.len and live[heard].frame < done + ctx.frames) : (heard += 1) live[heard].frame -= @intCast(done);
        ctx.live = e.pad_repeat.play(&ctx, live[first..heard]);
        ctx.input = if (channels != 0) blk: {
            for (0..ctx.frames) |i| for (0..channels) |c| {
                const x = samples[(done + i) * channels + c];
                e.input[c][i] = if (std.math.isFinite(x)) x else 0;
            };
            break :blk .{ .count = channels, .data = &e.input };
        } else if (e.host) |h| h.read(&e.input, done, ctx.frames) else if (e.inlet) |x| x.read(&e.input, ctx.frames) else null;
        if (e.sides) |s| {
            s.at = done;
            if (s.calibration) |*tap| if (ctx.input) |input| {
                if (tap.channel < input.count and e.host == null) {
                    const source = e.input[tap.channel][0..ctx.frames];
                    if (input.cv_enabled and tap.collected == done and done + ctx.frames <= s.frames) {
                        @memcpy(tap.data[done..][0..ctx.frames], source);
                        tap.collected += ctx.frames;
                    }
                    // Do not echo a tuning return through monitoring or the patch.
                    @memset(source, 0);
                }
            };
        }
        ctx.sides = e.sides;
        e.room.talkback(&ctx);
        if (e.plan) |p| {
            if (e.host) |h| h.turn(p, done + ctx.frames, ctx.frames, e.rate);
            p.runProfile(&ctx, out[done..], profile);
            e.dim(out[done..][0..ctx.frames], done, leaves);
            if (history) |bus| bus.push(&ctx, out[done..][0..ctx.frames]);
            e.retro.push(&ctx, out[done..][0..ctx.frames], p.late);
            e.share(p, done);
            for (p.pigeons) |m| e.fly(m, done);
            if (p.couriers.len > 0) e.sendControls(p.couriers, done, ctx.frames);
            if (outlet) |o| o.take(p, &ctx, out[done..][0..ctx.frames]);
        }
        const ticks = @as(f64, @floatFromInt(ctx.frames)) * ctx.increment;
        if (ctx.playing) e.position += ticks else if (e.transport.count) |*c| c.left -= ticks;
    }
    e.heard_ticks.store(@intFromFloat(@round(e.performance)), .release);
    e.clock.store(@bitCast(if (e.running) e.position else -1), .monotonic);
    e.line.store(@bitCast(if (e.running) @max(0, e.position - @as(f64, @floatFromInt(e.shift))) else -1), .monotonic);
    if (rests) return;
    for (out) |x| if (@reduce(.Max, @abs(x)) > 0.00001) {
        e.quiet = 0;
        return;
    };
    if (e.sides) |s| for (&s.data, 0..) |*pair, k| if (s.used >> @intCast(k) & 1 != 0) for (pair[0..s.frames]) |x| if (@reduce(.Max, @abs(x)) > 0.00001) {
        e.quiet = 0;
        return;
    };
    e.quiet += @as(f64, @floatFromInt(out.len)) / e.rate;
}
/// Audio thread only, including host parameter flushes. Claim before reading
/// any fields. A load alone does not protect against producer replacement.
pub fn staged(e: *Engine) ?*Plan {
    if (e.pending == null and e.next.load(.monotonic) != null)
        e.pending = e.next.swap(null, .acq_rel);
    return e.pending;
}
/// Goes on with the newest plan, if there is one.
fn change(e: *Engine, done: usize) void {
    const claimed = e.pending orelse return;
    // Once silent we can skip to the latest edit. While sounding, only use
    // the plan whose song identity was checked before deciding to fade.
    const silent = e.plan == null or e.shade == 0 or e.quiet > patience;
    const plan = if (silent) e.next.swap(null, .acq_rel) orelse claimed else claimed;
    e.pending = null;
    if (e.plan) |old| {
        for (old.tracks) |t| {
            if (!plan.contains(t)) e.forget(t.state.track, done);
        }
        for (old.pigeons) |m| if (!plan.contains(m)) {
            m.state.pigeon.leave();
            e.fly(m, done);
        };
        if (plan.strange(old)) {
            e.pad_repeat.count = 0;
            e.shade = 0;
            if (e.dj.load(.acquire)) |p| p.reset();
            e.retro.forget();
        }
    }
    plan.enter(e.plan);
    e.plan = plan;
    e.seen.store(plan.serial, .release);
    e.quiet = 0;
}
fn dim(e: *Engine, out: []sig.Pair, done: usize, leaves: bool) void {
    if (!leaves and e.shade == veil) return;
    for (out, done..) |*x, i| {
        e.shade = if (leaves) e.shade -| 1 else @min(veil, e.shade + 1);
        const gain = sig.both(@as(f32, @floatFromInt(e.shade)) / veil);
        x.* *= gain;
        if (e.sides) |s| for (&s.data, 0..) |*pair, k| if (s.used >> @intCast(k) & 1 != 0) {
            pair[i] *= gain;
        };
    }
}
/// Whether a pad was hit or any setting changed since the last buffer.
fn turned(e: *Engine) bool {
    const p = e.plan orelse return false;
    // ARM and SEND ALL can be pressed after the rack has gone to sleep.
    for (p.couriers) |m| if (m.state.courier.exchange.waiting()) return true;
    var sum: u64 = 0;
    var poked = false;
    for (p.groups) |g| for (g.nodes) |n| {
        if (n.module.state == .tape and n.module.state.tape.deck.awake()) return true;
        if (n.module.state == .drums and n.module.state.drums.high_hits.load(.monotonic) != 0) return true;
        poked = poked or n.module.poked.load(.monotonic) != 0 or n.module.state == .plugin and (!n.module.state.plugin.asks.empty() or n.module.state.plugin.recall.load(.monotonic));
        for (n.module.params, n.module.rides) |*v, *r| {
            const trial = r.preview.load(.monotonic);
            const value = if (trial == Module.Ride.none) v.load(.monotonic) else trial;
            sum = (sum ^ @as(u32, @bitCast(value))) *% 0x100000001b3;
        }
    };
    defer e.settings = sum;
    return poked or sum != e.settings;
}
/// Everything played since the last buffer keeps its rhythm, one buffer late.
fn listen(e: *Engine, frames: usize) []sig.Live {
    var n: usize = 0;
    var last: u32 = 0;
    while (n < e.live.len) : (n += 1) {
        const p = e.inbox.pop() orelse e.typed.pop() orelse break;
        var l = sig.Live{ .frame = last, .on = p.on, .pitch = p.pitch, .velocity = p.velocity, .trial = p.trial, .pad = p.pad, .port = p.port, .channel = p.channel, .move = p.move };
        if (e.time) |t| {
            const ago = @as(f64, @floatFromInt(t.now -| p.time)) / t.frame;
            const at = @as(f64, @floatFromInt(frames)) - ago;
            l.frame = @max(last, @as(u32, @intFromFloat(std.math.clamp(at, 0, @as(f64, @floatFromInt(frames - 1))))));
            l.late = @floatCast(@as(f64, @floatFromInt(t.heard -| p.time)) / t.frame + @as(f64, @floatFromInt(l.frame + e.behind())));
        }
        last = l.frame;
        e.live[n] = l;
    }
    return e.live[0..n];
}
/// A track was removed. What it still plays elsewhere has to end.
fn forget(e: *Engine, t: *Track, done: usize) void {
    for (t.fingers[0..t.touches]) |*f| e.send(t, .{ .frame = 0, .on = false, .lane = f.lane, .pitch = f.pitch, .member = f.member, .velocity = 0, .drum = false }, done);
    for (t.held[0..t.holding]) |*h| if (h.cue.member.id != 0) e.send(t, .{ .frame = 0, .on = false, .lane = h.lane, .pitch = h.pitch, .member = h.cue.member, .velocity = 0, .drum = false }, done);
    for (t.late[0..t.lates]) |h| if (h.member.id != 0) e.send(t, .{ .frame = 0, .on = false, .lane = h.lane, .pitch = h.pitch, .member = h.member, .velocity = 0, .drum = false }, done);
    const pedal = &t.pedals[Track.all];
    for (pedal.members[0..pedal.count]) |n| e.send(t, n, done);
    for (t.sounding, 0..) |lane, i| for (lane, 0..) |n, pitch| if (n > 0 or t.pedals[Track.all].keeps(i, pitch)) {
        e.send(t, .{ .frame = 0, .on = false, .lane = @intCast(i), .pitch = @intCast(pitch), .velocity = 0, .drum = i == Track.drum_lane }, done);
    };
    for (&t.wheels, 0..) |*codes, lane| for (codes, 0..) |*x, code| {
        const w = Track.Curves.Wheel{ .code = @intCast(code), .lane = @intCast(lane) };
        const rest = w.rest() orelse continue;
        if (x.given == rest) continue;
        x.given = rest;
        e.turn(t, &w.turn(0, rest), done);
    };
}
/// Each track has three channels of its own, and all drums share channel 10.
/// After five tracks the channels start over.
fn channelOf(t: *const Track, lane: u4) u8 {
    if (t.last_zone.mode != .off and lane != Track.drum_lane) return t.last_zone.manager();
    if (lane == Track.drum_lane) return 9;
    const c: u8 = @intCast((t.number.load(.monotonic) * 3 + lane) % 15);
    return if (c >= 9) c + 1 else c;
}
/// Sends out what the tracks play in one block, in the order of time.
fn share(e: *Engine, p: *const Plan, done: usize) void {
    if (!e.sending.load(.acquire)) return e.count(p);
    var from: u16 = 0;
    while (true) {
        var next: u16 = sig.block;
        for (p.tracks) |t| {
            const all = &t.out[Track.all].notes;
            for (all.slice()) |n| if (n.frame >= from) {
                next = @min(next, n.frame);
            };
            for (all.moves()) |x| if (x.frame >= from) {
                next = @min(next, x.frame);
            };
        }
        if (next == sig.block) return;
        for (p.tracks) |t| {
            const all = &t.out[Track.all].notes;
            for (all.moves()) |*x| if (x.frame == next) e.turn(t.state.track, x, done);
            for (all.slice()) |n| if (n.frame == next) e.send(t.state.track, n, done);
        }
        from = next + 1;
    }
}
/// Nobody listens, but what is held has to be known once somebody does.
fn count(e: *Engine, p: *const Plan) void {
    for (p.tracks) |t| for (t.out[Track.all].notes.slice()) |n| {
        const held = &e.outside[lineOf(t.state.track, &n)][n.pitch];
        if (n.on) held.* +|= 1 else held.* -|= 1;
    };
}
/// The channel of a note. It ends where it began, even if somebody has turned MPE on or
/// off meanwhile.
fn lineOf(t: *Track, n: *const sig.Note) u8 {
    if (n.member.id != 0) return n.member.channel;
    const line = &t.lines[n.lane][n.pitch];
    if (n.on) {
        line.* = channelOf(t, n.lane) + 1;
        return line.* - 1;
    }
    defer line.* = 0;
    return if (line.* > 0) line.* - 1 else channelOf(t, n.lane);
}
fn send(e: *Engine, t: *Track, n: sig.Note, done: usize) void {
    const channel = lineOf(t, &n);
    const held = &e.outside[channel][n.pitch];
    const off = [3]u8{ 0x80 | channel, n.pitch, if (n.member.id != 0 and !n.on) n.velocity else 64 };
    if (n.on) {
        // Another track holds this note, so it has to begin anew.
        if (held.* > 0) e.deliver(off, n.frame, done);
        held.* +|= 1;
        e.deliver(.{ 0x90 | channel, n.pitch, n.velocity }, n.frame, done);
    } else {
        held.* -|= 1;
        if (held.* == 0) e.deliver(off, n.frame, done);
    }
}
fn turn(e: *Engine, t: *const Track, x: *const sig.Turn, done: usize) void {
    e.deliver(x.message(@intCast(channelOf(t, x.lane))), x.frame, done);
}
/// Share the wire time of each output between all the devices aimed there.
/// Start after the last sender and wrap once, so a busy lane cannot starve
/// another track. No sorting or allocation in the callback.
fn sendControls(e: *Engine, devices: []*Module, done: usize, frames: usize) void {
    for (&e.control_ports) |*p| p.wait -|= frames;
    for ([_]bool{ false, true }) |wrapped| {
        for (devices, 0..) |m, i| {
            const c = m.state.courier;
            if (!wrapped) c.advance(frames);
            const port = c.ready() orelse continue;
            if (port >= e.control_ports.len) continue;
            const p = &e.control_ports[port];
            if (p.wait != 0 or (i < p.next) != wrapped) continue;
            const packet = c.sample(m) orelse continue;
            const time = if (e.time) |t| t.heard + @as(u64, @intFromFloat(@as(f64, @floatFromInt(done + e.behind())) * t.frame)) else 0;
            if (e.controls.push(.{ .time = time, .port = port, .endpoint = packet.endpoint, .bytes = packet.bytes, .len = packet.len })) {
                p.wait = c.wait;
                p.next = i + 1;
            } else c.retry();
        }
    }
}
/// What an instrument outside gets, each message at its own time.
fn fly(e: *Engine, m: *Module, done: usize) void {
    const p = m.state.pigeon;
    const after = p.after(m, e.behind());
    for (p.said[0..p.count]) |*s| if (s.port != Module.Pigeon.nobody) {
        const time = if (e.time) |t| blk: {
            const wait = @as(f64, @floatFromInt(@as(i64, @intCast(done + s.frame)) + after)) * t.frame;
            break :blk @max(p.due, t.now, @as(u64, @intFromFloat(@max(1, @as(f64, @floatFromInt(t.heard)) + wait))));
        } else 0;
        p.due = time;
        if (!e.outbox.push(.{ .time = time, .message = s.message, .to = s.port })) p.spilt = true;
    };
    p.count = 0;
    if (p.spilt) e.lost.store(true, .release);
    p.spilt = false;
}
/// How long before it is heard a buffer is asked for. A single one that comes late does
/// not count, and small differences change nothing.
fn measure(e: *Engine) void {
    const t = e.time orelse return;
    e.ahead.sum += @as(f64, @floatFromInt(t.heard -| t.now)) / t.frame;
    e.ahead.count += 1;
    if (e.ahead.count < 64) return;
    const safe = @max(0, e.ahead.sum / 64 - 96);
    e.ahead = .{};
    const new: u32 = @intFromFloat(@floor(@min(safe, 1 << 20) / 64) * 64);
    const old = e.lead.load(.monotonic);
    if (new >= old + 128 or old >= new + 128 or old == 0) e.lead.store(new, .monotonic);
}
/// How many frames after the song the rack is heard.
pub fn behind(e: *const Engine) u32 {
    return if (e.plan) |p| p.late else 0;
}
fn deliver(e: *Engine, message: [3]u8, frame: usize, done: usize) void {
    if (!e.sending.load(.acquire)) return;
    const time = if (e.time) |t| @max(e.due, t.heard + @as(u64, @intFromFloat(@as(f64, @floatFromInt(done + frame + e.behind())) * t.frame))) else 0;
    e.due = time;
    if (!e.outbox.push(.{ .time = time, .message = message })) e.lost.store(true, .release);
}
