//! The engine's side of SynQ, see src/synq: when to start, how to stay with the
//! beat and what to pass on. The render callback works with one snapshot per buffer.
const std = @import("std");
const Engine = @import("engine.zig");
const SynQ = @This();
const Atomic = std.atomic.Value;
pub const available = @import("options").synq;
const simulated = @import("builtin").is_test;
const native = available and !simulated;

const Session = if (native) @import("synq").Session else opaque {};
const Event = struct { playing: bool, micros: i64 };

// The main thread creates this once, before publishing the first generation.
// It outlives all callbacks, even during a rapid disable and re-enable.
session: ?*Session = null,
generation: Atomic(u32) = .init(0),
serial: u32 = 0,
share: Atomic(bool) = .init(false),
quantum: Atomic(u8) = .init(4),
tempo_edit: Atomic(f32) = .init(0),
intent: Atomic(u8) = .init(0),
peers: Atomic(u32) = .init(0),
phase: Atomic(u16) = .init(0),
waiting: Atomic(bool) = .init(false),

// Audio thread only. The session's beat numbers have no connection to
// the user's song position. Only the phase of the grid is shared.
seen: u32 = 0,
event: ?Event = null,
connected: bool = false,
live: bool = false,
ticks: f64 = 0,
bpm: f64 = 120,
grid: f64 = 3840,
launch: ?f64 = null,
origin: f64 = 0,
start_tick: f64 = 0,

// Gesture tests must never discover, change or start a musician's session.
mock: if (simulated) struct {
    peers: u32 = 0,
    bpm: f64 = 120,
    zero: f64 = 0,
    event: Event = .{ .playing = false, .micros = 0 },
    sends: u32 = 0,
} else void = if (simulated) .{} else {},

pub fn on(l: *const SynQ) bool {
    return l.generation.load(.acquire) != 0;
}

pub fn enable(l: *SynQ, yes: bool, initial: f64) !void {
    if (l.on() == yes) return;
    if (!available and !simulated) return error.SynqUnavailable;
    if (yes) {
        const again = l.serial != 0;
        if (native) {
            if (l.session == null) l.session = Session.create(std.heap.c_allocator, initial) catch return error.SynqUnavailable;
            l.session.?.start(.{}) catch return error.SynqUnavailable;
        }
        if (simulated) l.mock.bpm = initial;
        l.serial +%= 1;
        if (l.serial == 0) l.serial = 1;
        // A negative value seeds a reused local session. An explicit
        // tempo gesture always supersedes that seed, even on the first buffer.
        l.tempo_edit.store(if (again) @floatCast(-initial) else 0, .monotonic);
        l.generation.store(l.serial, .release);
    } else {
        l.generation.store(0, .release);
        if (native) l.session.?.stop();
        l.intent.store(0, .release);
        l.tempo_edit.store(0, .release);
        l.waiting.store(false, .release);
        l.peers.store(0, .release);
        l.phase.store(0, .release);
    }
}

pub fn deinit(l: *SynQ) void {
    if (native) if (l.session) |x| x.destroy(std.heap.c_allocator);
}

pub fn shareTransport(l: *SynQ, yes: bool) void {
    l.intent.store(0, .release);
    l.share.store(yes, .release);
}

/// Only explicit performance edits are published. Loading or undoing a
/// project never writes its tempo map into somebody else's session.
pub fn tempo(l: *SynQ, value: f32) void {
    if (l.on()) l.tempo_edit.store(value, .release);
}
pub fn announce(l: *SynQ, play: bool) void {
    if (l.on() and l.share.load(.acquire)) l.intent.store(if (play) 1 else 2, .release);
}

fn beatAt(l: *const SynQ, time: i64) f64 {
    if (native) return l.session.?.mine.line.beatAt(time);
    if (simulated) return l.mock.zero + @as(f64, @floatFromInt(time)) * l.mock.bpm / 60e6;
    unreachable;
}
fn readEvent(l: *const SynQ) Event {
    if (native) {
        const t = l.session.?.mine.transport;
        return .{ .playing = t.playing, .micros = t.at };
    }
    if (simulated) return l.mock.event;
    unreachable;
}
fn send(l: *SynQ, value: Event) void {
    if (native) l.session.?.setPlaying(value.playing, value.micros);
    if (simulated) {
        l.mock.event = value;
        l.mock.sends += 1;
    }
}

pub fn clear(l: *SynQ) void {
    if (!l.live) return;
    l.live = false;
    l.seen = 0;
    l.event = null;
    l.connected = false;
    l.launch = null;
    l.waiting.store(false, .release);
}

/// Capture the session at the time the first frame reaches the speakers.
/// The host clock counts Mach ticks, SynQ counts microseconds from the same epoch.
pub fn capture(l: *SynQ, e: *Engine) bool {
    const gen = l.generation.load(.acquire);
    if ((!native and !simulated) or gen == 0 or e.time == null or e.host != null or e.follow.load(.acquire)) {
        l.clear();
        return false;
    }
    const clock = e.time.?;
    const micros: i64 = @intFromFloat(@round((@as(f64, @floatFromInt(clock.heard)) / clock.frame + @as(f64, @floatFromInt(e.behind()))) * (1e6 / e.rate)));
    if (native) l.session.?.capture();
    const others = if (native) l.session.?.mine.peers else l.mock.peers;
    l.peers.store(others, .release);
    const joined = !l.connected and others > 0;
    const left = l.connected and others == 0;
    l.connected = others > 0;
    const q: f64 = @floatFromInt(l.quantum.load(.acquire));
    const fresh = l.seen != gen;
    const changed = l.grid != q * 960;
    l.seen = gen;
    l.live = true;
    l.grid = q * 960;
    var start_at: ?f64 = null;
    const edit = l.tempo_edit.swap(0, .acq_rel);
    if (edit > 0 or (edit < 0 and !l.connected)) {
        const wanted = @abs(edit);
        if (native) l.session.?.setTempo(wanted, micros);
        if (simulated) {
            const before = l.beatAt(micros);
            l.mock.bpm = wanted;
            l.mock.zero += before - l.beatAt(micros);
        }
    }
    l.bpm = if (native) l.session.?.mine.line.bpm else l.mock.bpm;
    e.measured.store(@bitCast(@as(f32, @floatCast(l.bpm))), .monotonic);

    const command = l.intent.swap(0, .acq_rel);
    if (!l.share.load(.acquire)) {
        l.event = null;
    } else {
        var event = l.readEvent();
        if (command != 0 and (command == 1) == e.playing.load(.acquire)) {
            event = .{ .playing = command == 1, .micros = micros };
            l.send(event);
        } else if (!fresh and !joined and l.connected) {
            // Joining observes the current state. Only a subsequent gesture
            // is a request to change the transport, never a seek.
            if (l.event) |prev| if (prev.playing != event.playing and event.micros != prev.micros) {
                if (event.playing and !e.playing.load(.acquire)) {
                    const pressed = l.beatAt(event.micros) * 960;
                    const phase = @mod(pressed, l.grid);
                    start_at = if (phase < 0.001) pressed else pressed + l.grid - phase;
                }
                e.playing.store(event.playing, .release);
            };
        }
        l.event = event;
    }
    const play = e.playing.load(.acquire);
    if (!play or fresh or changed or joined or left) l.launch = null;
    if (!l.connected and play and ((!e.running and l.launch == null) or fresh)) {
        const beat = if (e.running) e.position / 960 else 0;
        if (native) l.session.?.place(beat, micros);
        if (simulated) l.mock.zero += beat - l.beatAt(micros);
    }
    l.ticks = l.beatAt(micros) * 960;
    // A start packet can arrive just past the edge on a busy network.
    // Catch that launch and gently close the gap instead of losing a cycle.
    if (start_at) |target| if (target >= l.ticks - 120 and target <= l.ticks + l.grid + 1) {
        l.launch = target;
        l.start_tick = @floatFromInt(@max(0, e.start.load(.monotonic)));
    };
    if (native and l.generation.load(.acquire) == gen) l.session.?.commit();
    if (fresh and e.running) l.origin = 0;
    l.phase.store(@intFromFloat(@min(999, @mod(l.ticks, l.grid) * 1000 / l.grid)), .release);
    l.waiting.store(play and !e.running and l.connected, .release);
    return true;
}

/// Quantize a launch once. A tempo change moves the real time of the
/// boundary without adding a second quantum. The song keeps its own cursor.
pub fn delay(l: *SynQ, at: f64, to: f64) f64 {
    if (l.launch == null or l.start_tick != to or l.launch.? > at + l.grid + 1) {
        l.start_tick = to;
        const phase = @mod(at, l.grid);
        l.launch = if (!l.connected or phase < 0.001) at else at + l.grid - phase;
    }
    return @max(0, l.launch.? - at);
}
pub fn started(l: *SynQ, at: f64, to: f64) void {
    const target = l.launch orelse at;
    l.origin = to - (if (at - target > 0 and at - target <= 120) target else at);
    l.launch = null;
    l.waiting.store(false, .release);
}
/// The nearest phase match keeps the song independent of absolute beat numbers of the session.
pub fn correction(l: *const SynQ, at: f64, position: f64) f64 {
    const delta = at + l.origin - position;
    return delta - @round(delta / l.grid) * l.grid;
}
