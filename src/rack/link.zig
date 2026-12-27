//! One opt-in Link session per live engine. The SDK runs discovery on its
//! own threads. The render callback works with one snapshot per buffer.
const std = @import("std");
const Engine = @import("engine.zig");
const Link = @This();
const Atomic = std.atomic.Value;
pub const available = @import("options").link;
const simulated = @import("builtin").is_test;
const native = available and !simulated;

const Peer = opaque {};
const Event = struct { playing: bool, micros: i64 };
extern fn sym_link_create(bpm: f64) ?*Peer;
extern fn sym_link_destroy(*Peer) void;
extern fn sym_link_enable(*Peer, bool) bool;
extern fn sym_link_start_stop(*Peer, bool) bool;
extern fn sym_link_peers(*Peer) u32;
extern fn sym_link_capture(*Peer) void;
extern fn sym_link_commit(*Peer) void;
extern fn sym_link_tempo(*Peer) f64;
extern fn sym_link_set_tempo(*Peer, f64, i64) void;
extern fn sym_link_beat(*Peer, i64, f64) f64;
extern fn sym_link_playing(*Peer) bool;
extern fn sym_link_play_time(*Peer) i64;
extern fn sym_link_set_playing(*Peer, bool, i64) void;
extern fn sym_link_request_beat(*Peer, f64, i64, f64) void;

// The main thread creates this once, before publishing the first generation.
// It outlives all callbacks, even during a rapid disable and re-enable.
peer: ?*Peer = null,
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

pub fn on(l: *const Link) bool {
    return l.generation.load(.acquire) != 0;
}

pub fn enable(l: *Link, yes: bool, initial: f64) !void {
    if (l.on() == yes) return;
    if (!available and !simulated) return error.LinkUnavailable;
    if (yes) {
        const again = l.serial != 0;
        if (native) {
            if (l.peer == null) l.peer = sym_link_create(initial) orelse return error.LinkUnavailable;
            const p = l.peer.?;
            if (!sym_link_start_stop(p, l.share.load(.acquire)) or !sym_link_enable(p, true)) return error.LinkUnavailable;
        }
        if (simulated) l.mock.bpm = initial;
        l.serial +%= 1;
        if (l.serial == 0) l.serial = 1;
        // A negative value seeds a reused local session. An explicit
        // tempo gesture always supersedes that seed, even on the first buffer.
        l.tempo_edit.store(if (again) @floatCast(-initial) else 0, .monotonic);
        l.generation.store(l.serial, .release);
    } else {
        if (native and !sym_link_enable(l.peer.?, false)) return error.LinkUnavailable;
        l.generation.store(0, .release);
        l.intent.store(0, .release);
        l.tempo_edit.store(0, .release);
        l.waiting.store(false, .release);
        l.peers.store(0, .release);
        l.phase.store(0, .release);
    }
}

pub fn deinit(l: *Link) void {
    if (native) if (l.peer) |p| sym_link_destroy(p);
}

pub fn shareTransport(l: *Link, yes: bool) !void {
    if (native and l.on() and !sym_link_start_stop(l.peer.?, yes)) return error.LinkUnavailable;
    l.intent.store(0, .release);
    l.share.store(yes, .release);
}

/// Only explicit performance edits are published. Loading or undoing a
/// project never writes its tempo map into somebody else's session.
pub fn tempo(l: *Link, value: f32) void {
    if (l.on()) l.tempo_edit.store(value, .release);
}
pub fn announce(l: *Link, play: bool) void {
    if (l.on() and l.share.load(.acquire)) l.intent.store(if (play) 1 else 2, .release);
}

fn beatAt(l: *const Link, time: i64, q: f64) f64 {
    if (native) return sym_link_beat(l.peer.?, time, q);
    if (simulated) return l.mock.zero + @as(f64, @floatFromInt(time)) * l.mock.bpm / 60e6;
    unreachable;
}
fn readEvent(l: *const Link) Event {
    if (native) return .{ .playing = sym_link_playing(l.peer.?), .micros = sym_link_play_time(l.peer.?) };
    if (simulated) return l.mock.event;
    unreachable;
}
fn send(l: *Link, value: Event) void {
    if (native) sym_link_set_playing(l.peer.?, value.playing, value.micros);
    if (simulated) {
        l.mock.event = value;
        l.mock.sends += 1;
    }
}

pub fn clear(l: *Link) void {
    if (!l.live) return;
    l.live = false;
    l.seen = 0;
    l.event = null;
    l.connected = false;
    l.launch = null;
    l.waiting.store(false, .release);
}

/// Capture the session at the time the first frame reaches the speakers.
/// The host clock counts Mach ticks, Link counts microseconds from the same epoch.
pub fn capture(l: *Link, e: *Engine) bool {
    const gen = l.generation.load(.acquire);
    if ((!native and !simulated) or gen == 0 or e.time == null or e.host != null or e.follow.load(.acquire)) {
        l.clear();
        return false;
    }
    const clock = e.time.?;
    const micros: i64 = @intFromFloat(@round((@as(f64, @floatFromInt(clock.heard)) / clock.frame + @as(f64, @floatFromInt(e.behind()))) * (1e6 / e.rate)));
    if (native) sym_link_capture(l.peer.?);
    const others = if (native) sym_link_peers(l.peer.?) else l.mock.peers;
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
    var dirty = false;
    var start_at: ?f64 = null;
    const edit = l.tempo_edit.swap(0, .acq_rel);
    if (edit > 0 or (edit < 0 and !l.connected)) {
        const wanted = @abs(edit);
        if (native) sym_link_set_tempo(l.peer.?, wanted, micros);
        if (simulated) {
            const before = l.beatAt(micros, q);
            l.mock.bpm = wanted;
            l.mock.zero += before - l.beatAt(micros, q);
        }
        dirty = true;
    }
    l.bpm = if (native) sym_link_tempo(l.peer.?) else l.mock.bpm;
    e.measured.store(@bitCast(@as(f32, @floatCast(l.bpm))), .monotonic);

    const command = l.intent.swap(0, .acq_rel);
    if (!l.share.load(.acquire)) {
        l.event = null;
    } else {
        var event = l.readEvent();
        if (command != 0 and (command == 1) == e.playing.load(.acquire)) {
            event = .{ .playing = command == 1, .micros = micros };
            l.send(event);
            dirty = true;
        } else if (!fresh and !joined and l.connected) {
            // Joining observes the current state. Only a subsequent gesture
            // is a request to change the transport, never a seek.
            if (l.event) |prev| if (prev.playing != event.playing and event.micros != prev.micros) {
                if (event.playing and !e.playing.load(.acquire)) {
                    const pressed = l.beatAt(event.micros, q) * 960;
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
        if (native) sym_link_request_beat(l.peer.?, beat, micros, q);
        if (simulated) l.mock.zero += beat - l.beatAt(micros, q);
        dirty = true;
    }
    l.ticks = l.beatAt(micros, q) * 960;
    // A start packet can arrive just past the edge on a busy network.
    // Catch that launch and gently close the gap instead of losing a cycle.
    if (start_at) |target| if (target >= l.ticks - 120 and target <= l.ticks + l.grid + 1) {
        l.launch = target;
        l.start_tick = @floatFromInt(@max(0, e.start.load(.monotonic)));
    };
    if (native and dirty and l.generation.load(.acquire) == gen) sym_link_commit(l.peer.?);
    if (fresh and e.running) l.origin = 0;
    l.phase.store(@intFromFloat(@min(999, @mod(l.ticks, l.grid) * 1000 / l.grid)), .release);
    l.waiting.store(play and !e.running and l.connected, .release);
    return true;
}

/// Quantize a launch once. A tempo change moves the real time of the
/// boundary without adding a second quantum. The song keeps its own cursor.
pub fn delay(l: *Link, at: f64, to: f64) f64 {
    if (l.launch == null or l.start_tick != to or l.launch.? > at + l.grid + 1) {
        l.start_tick = to;
        const phase = @mod(at, l.grid);
        l.launch = if (!l.connected or phase < 0.001) at else at + l.grid - phase;
    }
    return @max(0, l.launch.? - at);
}
pub fn started(l: *Link, at: f64, to: f64) void {
    const target = l.launch orelse at;
    l.origin = to - (if (at - target > 0 and at - target <= 120) target else at);
    l.launch = null;
    l.waiting.store(false, .release);
}
/// The nearest phase match keeps the song independent of absolute Link beat numbers.
pub fn correction(l: *const Link, at: f64, position: f64) f64 {
    const delta = at + l.origin - position;
    return delta - @round(delta / l.grid) * l.grid;
}
