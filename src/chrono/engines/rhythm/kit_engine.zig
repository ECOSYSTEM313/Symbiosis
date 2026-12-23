const r = @import("rhythm.zig");
const catalog = @import("catalog.zig");
/// Shared tick window: each lane keeps independent grid, cycle length and swing.
/// Supply lane configs or leave empty for defaults. lane_id is always assigned
/// from kit position. Uses fixed caller scratch. Error may leave output partial.
pub fn renderKitWindow(kit: catalog.Kit, configs: []const r.Config, start: u64, end: u64, scratch: []r.Trigger, out: []r.Trigger) r.Error![]r.Trigger {
    if (configs.len != 0 and configs.len != kit.lanes.len) return error.LengthMismatch;
    if (kit.lanes.len > 65535) return error.InvalidRange;
    var used: usize = 0;
    for (kit.lanes, 0..) |id, i| {
        var c: r.Config = if (configs.len == 0) .{} else configs[i];
        c.lane_id = @intCast(i);
        const events = try r.renderWindow(catalog.get(id).*, c, start, end, scratch);
        if (out.len - used < events.len) return error.BufferTooSmall;
        @memcpy(out[used .. used + events.len], events);
        used += events.len;
    }
    r.sortTriggers(out[0..used]);
    return out[0..used];
}
pub fn defaultMidi(voice: r.Voice) u7 {
    return switch (voice) {
        .pulse => 60,
        .kick => 36,
        .snare => 38,
        .clap => 39,
        .hat_closed => 42,
        .hat_open => 46,
        .hat_pedal => 44,
        .ride => 51,
        .crash => 49,
        .tom => 45,
        .rim => 37,
        .claves => 75,
        .bell => 56,
        .shaker => 70,
        .conga => 64,
        .perc => 76,
    };
}
/// Structural adapter for the previous classical Generator.next() interface.
/// One pitch event per main trigger; graces reuse prior pitch if available.
/// The caller must sort triggers first and supply one intended melodic lane only.
/// A null MIDI from the pitch engine consumes an attack and emits no note.
/// Stop when the finite pitch phrase is exhausted.
pub const Pitched = struct { on_tick: u64, off_tick: u64, midi: u7, velocity: u7 };
pub fn assignPitch(generator: anytype, triggers: []const r.Trigger, out: []Pitched) r.Error![]Pitched {
    if (out.len < triggers.len) return error.BufferTooSmall;
    var last: ?u7 = null;
    var used: usize = 0;
    for (triggers) |t| {
        if (!t.grace) {
            const event = generator.next() orelse break;
            last = event.midi;
        }
        if (last) |note| {
            out[used] = .{ .on_tick = t.on_tick, .off_tick = t.off_tick, .midi = note, .velocity = t.velocity };
            used += 1;
        }
    }
    return out[0..used];
}
