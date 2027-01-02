//! Session-only USB MCU assignment. WING DAW-CONTROL, pp. 3 and 7:
//! https://mediadl.musictribe.com/download/software/behringer/WING/WING_DAW_Documentation.pdf
//! The console determines the emulation. Symbiosis never switches modes,
//! enables a general control port, or sends motors to zero on disconnect.
const std = @import("std");
const Midi = @import("midi.zig");
const Ui = @import("ui.zig");
const Session = @import("session.zig");
const Usb = @import("wing_usb.zig");
const State = @This();
const roles = [_]Usb.Role{ .daw1, .daw2, .daw3 };

count: u8 = 0,
feedback: bool = false,
pairs: [3]Usb.Pair = undefined,
since: u64 = 0,

pub const Status = struct {
    count: u8 = 0,
    feedback: bool = false,
    /// First visible channel, one-based.
    first: usize = 1,
};

pub fn status(ui: *const Ui) Status {
    const state = &ui.surfaces.wing;
    if (state.count == 0 or !state.valid(ui.midi orelse return .{})) return .{};
    const main = ui.surfaces.live[state.pairs[0].input] orelse return .{};
    return .{ .count = state.count, .feedback = state.feedback, .first = @intCast(main.x + 1) };
}

pub fn member(state: *const State, slot: *const Midi.Slot) ?u8 {
    for (state.pairs[0..state.count], 0..) |pair, i| {
        if (pair.source == slot.endpoint and pair.uid == slot.unique) return @intCast(i);
    }
    return null;
}

fn busy(m: *const Midi, pair: Usb.Pair) bool {
    const input = &m.slots.getPtrConst(.in).items[pair.input];
    const out = &m.slots.getPtrConst(.out).items[pair.output];
    // LIGHTS lets learned controls echo values independently of MCU motor
    // permission. Don't share that route, even during input-only operation.
    return (input.surface.len != 0 and !std.mem.eql(u8, input.surface.text(), "-")) or
        out.use.notes or out.use.sync or out.use.code or out.use.remote or m.takes(pair.output);
}

pub fn valid(state: *const State, m: *const Midi) bool {
    for (state.pairs[0..state.count], 0..) |pair, i| {
        if (!pair.connected(m, roles[i]) or !m.slots.getPtrConst(.in).items[pair.input].use.remote or busy(m, pair)) return false;
    }
    return true;
}

/// Forget every extender if any one endpoint is lost. Output stays off
/// until the player re-enables the group, even on an immediate replug.
pub fn release(state: *State, m: *Midi) void {
    if (state.count == 0) return;
    for (state.pairs[0..state.count]) |pair| {
        const slot = &m.slots.getPtr(.in).items[pair.input];
        if (slot.wing_map) {
            slot.use.remote = false;
            slot.wing_map = false;
        }
    }
    state.* = .{};
    m.tell();
}

pub fn disable(ui: *Ui, s: *Session) void {
    const m = ui.midi orelse return;
    ui.surfaces.wing.release(m);
    Ui.Map.tick(ui, s, m);
}

/// Check all requested inputs and outputs before replacing an existing group.
/// No saved surface, note, clock or feedback setting is changed.
pub fn enable(ui: *Ui, s: *Session, count: u8, feedback: bool) !void {
    const m = ui.midi orelse return error.NoSuchPort;
    if (count == 0 or count > roles.len) return error.NoSuchPort;
    const surfaces = &ui.surfaces;
    var next = State{ .count = count, .feedback = feedback };
    for (0..count) |i| {
        const pair = Usb.Pair.find(m, roles[i]) orelse return error.NoSuchPort;
        if (busy(m, pair)) return error.PortBusy;
        for (surfaces.live, 0..) |item, port| if (item) |live| {
            if (live.wing == null and (port == pair.input or live.out == pair.output)) return error.PortBusy;
        };
        next.pairs[i] = pair;
    }
    // Changing motor permission must not reset banking or release a
    // currently held fader. Force a fresh display only after opting in.
    const old = &surfaces.wing;
    if (old.count == count and old.valid(m)) {
        if (old.feedback == feedback) return;
        for (old.pairs[0..count]) |pair| {
            if (surfaces.live[pair.input] == null) return error.NoSuchPort;
        }
        old.feedback = feedback;
        for (old.pairs[0..count]) |pair| {
            const live = surfaces.live[pair.input].?;
            live.out = if (feedback) pair.output else null;
            live.shown = @splat(null);
            live.said = @splat(@splat(0));
        }
        return;
    }
    try surfaces.shelf.read(s.engine.alloc, ui.io);
    surfaces.wing.release(m);
    for (next.pairs[0..count]) |pair| {
        const slot = &m.slots.getPtr(.in).items[pair.input];
        if (!slot.use.remote) {
            slot.wing_map = true;
            slot.use.remote = true;
        }
        m.quiet(pair.input);
    }
    next.since = Midi.now();
    surfaces.wing = next;
    m.tell();
    Ui.Map.tick(ui, s, m);
    for (next.pairs[0..count]) |pair| {
        if (surfaces.live[pair.input]) |live| if (live.wing != null) continue;
        disable(ui, s);
        return error.NoSuchPort;
    }
}

// Keep the console replay discoverable even when a test filter excludes
// the detached window that normally reaches these panels.
test {
    _ = @import("ui/wing_daw.zig");
    _ = @import("wing_midi.zig");
}
