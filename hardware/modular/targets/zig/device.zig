//! Edit this wrapper or the Protein source. Regenerate into a new directory.
//! The generated Lab program in dsp.zig needs no C++ runtime.
const lab = @import("dsp.zig");
pub const Router = @import("router.zig").Router;
pub const id = lab.SYM_DEVICE_ID;
pub const name = lab.SYM_DEVICE_NAME;
pub const defaults = lab.sym_control_defaults;
pub const is_voice = lab.SYM_KIND_VOICE == 1;

pub const Voice = struct {
    state: lab.SymDevice,
    router: Router = .{},

    pub fn init(rate: f32) Voice {
        var voice: Voice = .{ .state = undefined };
        lab.sym_init(&voice.state, rate);
        return voice;
    }

    pub fn active(self: *const Voice) bool {
        return lab.sym_active(&self.state) != 0;
    }

    // Direct voice entry point for the ESP32 host adapter.
    pub fn sample(self: *Voice, knobs: [4]f32, hz: f32, gate: bool) [2]f32 {
        return self.process(knobs, hz, gate, .{ 0, 0 });
    }

    pub fn process(self: *Voice, knobs: [4]f32, hz: f32, gate: bool, input: [2]f32) [2]f32 {
        var out: [2]f32 = undefined;
        lab.sym_process(&self.state, &knobs, hz, @intFromBool(gate), input[0], input[1], &out[0], &out[1]);
        return out;
    }

    // Use when this instance, rather than the host, owns the MIDI/CV router.
    pub fn tick(self: *Voice, knobs: [4]f32, input: [2]f32) [2]f32 {
        const note = self.router.take();
        if (note.retrigger and lab.SYM_KIND_VOICE == 1) {
            // A one-sample falling edge retriggers prev()/envelope cells.
            _ = self.process(knobs, note.hz, false, input);
        }
        const out = self.process(knobs, note.hz, note.on, input);
        const gain = if (lab.SYM_KIND_VOICE == 1) note.velocity else 1;
        return .{ out[0] * gain, out[1] * gain };
    }
};

test "panel controls remain bounded across gate transitions" {
    const std = @import("std");
    // The 1e-9 guard must survive translation to Zig.
    try std.testing.expectEqual(@as(f32, 0), lab.sym_div(1, 1e-10));
    var voice = Voice.init(48000);
    for (0..4096) |i| {
        voice.router.setCv(220, i < 2000);
        const x = voice.tick(if (i < 1024) defaults else @splat(0.9), .{ 0.1, -0.4 });
        for (x) |v| try std.testing.expect(@abs(v) <= 1);
    }
    try std.testing.expect(!voice.active());
    _ = @import("router.zig");
}
