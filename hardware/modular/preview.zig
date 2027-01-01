// The worklet owns the instance. Audio stays inside its render thread.
const device = @import("device.zig");
var voice: device.Voice = undefined;
var samples: [256]f32 = undefined;
var controls: [4]f32 = undefined;
var hz: f32 = 220;
var gate = false;

export fn init(rate: f32) [*]f32 {
    voice = .init(rate);
    controls = device.defaults;
    gate = false;
    return &samples;
}

export fn panel(a: f32, b: f32, c: f32, d: f32, pitch: f32, on: u32) void {
    controls = .{ a, b, c, d };
    hz = pitch;
    gate = on != 0;
}

export fn render(count: u32) void {
    for (0..@min(count, 128)) |i| {
        const out = voice.process(controls, hz, gate, .{ samples[i], samples[128 + i] });
        samples[i] = out[0];
        samples[128 + i] = out[1];
    }
}
