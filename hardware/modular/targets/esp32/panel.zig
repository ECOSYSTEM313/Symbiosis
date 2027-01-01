//! ABI v1 for a freestanding Zig instrument. The SDK module is translated
//! from the host checkout for the chosen target, including pointer widths.
const sdk = @import("sdk");
const instrument = @import("instrument");
const Descriptor = sdk.host_plugin_descriptor;
const Panel = struct {
    voice: instrument.Voice,
    controls: [4]f32 = instrument.defaults,
    rate: f32,
    hz: f32 = 440,
    velocity: f32 = 1,
    level: f32 = 0.8,
    gate: bool = false,
};

comptime {
    if (sdk.HOST_PLUGIN_ABI_VERSION != 1) @compileError("Expected host v1");
    if (@hasDecl(instrument, "is_voice") and !instrument.is_voice) @compileError("ESP32 host v1 needs an oscillator");
    if (@sizeOf(Panel) > sdk.HOST_PLUGIN_MAX_STATE_BYTES) @compileError("Voice exceeds host state budget");
    if (@alignOf(Panel) > sdk.HOST_PLUGIN_STATE_ALIGNMENT) @compileError("Unsupported voice alignment");
    if (instrument.id.len == 0 or instrument.id.len >= 32) @compileError("Voice ID must be 1–31 bytes");
    if (instrument.name.len == 0 or instrument.name.len >= 48) @compileError("Voice name must be 1–47 bytes");
    for (instrument.defaults) |x| if (!(x >= 0 and x <= 1)) @compileError("Expected four normalized controls");
}

test "ten octave cutoff mapping tracks each panel code" {
    const testing = @import("std").testing;
    for (0..4096) |i| {
        const x = @as(f32, @floatFromInt(i)) / 4095;
        try testing.expectApproxEqAbs(x, cutoffKnob(20 * @exp2(10 * x)), 0.00001);
    }
}

fn panel(ptr: ?*anyopaque) *Panel {
    return @ptrCast(@alignCast(ptr.?));
}

fn initialize(ptr: ?*anyopaque, rate: f32, frames: u32) callconv(.c) c_int {
    if (ptr == null or !(rate >= 8000 and rate <= 192000) or frames == 0 or frames > sdk.HOST_PLUGIN_MAX_FRAMES) return -1;
    panel(ptr).* = .{ .voice = .init(rate), .rate = rate };
    return 0;
}

fn reset(ptr: ?*anyopaque) callconv(.c) void {
    const p = panel(ptr);
    p.voice = .init(p.rate);
    p.gate = false;
}

/// Inverse of the host's ten-octave knob scale. No libm import on Xtensa.
fn cutoffKnob(value: f32) f32 {
    if (value <= 20) return 0;
    if (value >= 20480) return 1;
    var hz = value;
    var octaves: f32 = 0;
    while (hz >= 40) : (octaves += 1) hz *= 0.5;
    const z = (hz - 20) / (hz + 20);
    const z2 = z * z;
    return 0.1 * (octaves + 2.88539008 * z * (1 + z2 * (1.0 / 3.0 + z2 * (1.0 / 5.0 + z2 / 7))));
}

fn parameter(ptr: ?*anyopaque, id: u32, value: f32) callconv(.c) void {
    const p = panel(ptr);
    switch (id) {
        sdk.HOST_PARAM_FREQUENCY_HZ => p.hz = value,
        sdk.HOST_PARAM_TIMBRE => p.controls[0] = value,
        sdk.HOST_PARAM_MORPH => p.controls[1] = value,
        sdk.HOST_PARAM_CUTOFF_HZ => p.controls[2] = cutoffKnob(value),
        sdk.HOST_PARAM_RESONANCE => p.controls[3] = value,
        sdk.HOST_PARAM_LEVEL => p.level = value,
        else => {},
    }
}

fn noteOn(ptr: ?*anyopaque, _: u32, velocity: f32, hz: f32) callconv(.c) void {
    const p = panel(ptr);
    p.velocity = velocity;
    p.hz = hz;
    p.gate = true;
}

fn noteOff(ptr: ?*anyopaque) callconv(.c) void {
    panel(ptr).gate = false;
}

fn active(ptr: ?*const anyopaque) callconv(.c) c_int {
    const p: *const Panel = @ptrCast(@alignCast(ptr.?));
    return @intFromBool(p.gate or p.voice.active());
}

fn process(ptr: ?*anyopaque, left: [*c]f32, right: [*c]f32, frames: u32) callconv(.c) void {
    const p = panel(ptr);
    const gain = p.level * p.velocity;
    for (0..frames) |i| {
        const stereo = p.voice.sample(p.controls, p.hz, p.gate);
        left[i] = stereo[0] * gain;
        right[i] = stereo[1] * gain;
    }
}

export fn host_plugin_query(abi: u32, out: [*c]Descriptor, size: u32) c_int {
    if (abi != sdk.HOST_PLUGIN_ABI_VERSION or out == null or size != @sizeOf(Descriptor)) return -1;
    out[0] = .{
        .struct_size = @sizeOf(Descriptor),
        .abi_version = abi,
        .state_size = @sizeOf(Panel),
        .state_alignment = @alignOf(Panel),
        .initialize = initialize,
        .shutdown = reset,
        .reset = reset,
        .set_parameter = parameter,
        .note_on = noteOn,
        .note_off = noteOff,
        .is_active = active,
        .process = process,
    };
    @memcpy(out[0].id[0..instrument.id.len], instrument.id);
    @memcpy(out[0].name[0..instrument.name.len], instrument.name);
    return 0;
}

test "host registration, panel gestures and audio blocks" {
    const testing = @import("std").testing;
    var d: Descriptor = undefined;
    try testing.expect(host_plugin_query(2, &d, @sizeOf(Descriptor)) != 0);
    try testing.expect(host_plugin_query(1, &d, 0) != 0);
    try testing.expect(host_plugin_query(1, null, @sizeOf(Descriptor)) != 0);
    try testing.expect(host_plugin_query(1, &d, @sizeOf(Descriptor)) == 0);
    var p: Panel = undefined;
    try testing.expect(d.initialize.?(&p, 48000, 64) == 0);
    try testing.expect(d.is_active.?(&p) == 0);
    d.note_on.?(&p, 69, 0.7, 441.5);
    try testing.expect(p.hz == 441.5 and d.is_active.?(&p) == 1);
    d.set_parameter.?(&p, sdk.HOST_PARAM_TIMBRE, 0.125);
    d.set_parameter.?(&p, sdk.HOST_PARAM_MORPH, 0.25);
    d.set_parameter.?(&p, sdk.HOST_PARAM_CUTOFF_HZ, 640);
    d.set_parameter.?(&p, sdk.HOST_PARAM_RESONANCE, 0.75);
    d.set_parameter.?(&p, sdk.HOST_PARAM_FREQUENCY_HZ, 220);
    try testing.expectEqualSlices(f32, &.{ 0.125, 0.25, 0.5, 0.75 }, &p.controls);
    var q = p;
    var left: [64]f32 = undefined;
    var right: [64]f32 = undefined;
    d.process.?(&p, &left, &right, 64);
    for (left, right) |l, r| {
        var a: [1]f32 = undefined;
        var b: [1]f32 = undefined;
        d.process.?(&q, &a, &b, 1);
        try testing.expect(l == a[0] and r == b[0]);
    }
    d.note_off.?(&p);
    try testing.expect(!p.gate);
    d.reset.?(&p);
    try testing.expect(d.is_active.?(&p) == 0);
}
