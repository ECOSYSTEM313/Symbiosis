//! Korg minilogue xd user oscillator ABI 1.1-0. The selected voice is linked at build
//! time. There are no SDK objects, constructors or heap.
const Voice = if (@hasDecl(@import("root"), "BankVoice")) @import("root").BankVoice else @import("osc.zig").Voice;
var voice: Voice = undefined;

const Input = extern struct {
    shape_lfo: i32,
    pitch: u16,
    cutoff: u16,
    resonance: u16,
    reserved: [3]u16,
};

const Hooks = extern struct {
    magic: [4]u8 = "UOSC".*,
    api: u32 = 0x010100,
    platform: u8 = 2,
    padding: [7]u8 = @splat(0),
    init: *const @TypeOf(entry) = entry,
    render: *const @TypeOf(cycle) = cycle,
    on: *const @TypeOf(noteOn) = noteOn,
    off: *const @TypeOf(noteOff) = noteOff,
    mute: *const @TypeOf(mute) = mute,
    value: *const @TypeOf(valueChanged) = valueChanged,
    parameter: *const @TypeOf(parameterChanged) = parameterChanged,
    reserved: [5]u32 = @splat(0),
};

comptime {
    if (@sizeOf(Hooks) != 64 or @sizeOf(Input) != 16) @compileError("Expected 32-bit xd ABI");
}
export const hooks: Hooks linksection(".hooks") = .{};

export fn entry(_: u32, _: u32) callconv(.c) void {
    // This is the only mutable object. Reinitialize even on warm load.
    voice = .{};
}

fn cycle(input: *const Input, samples: [*]i32, n: u32) callconv(.c) void {
    voice.render(input.pitch, input.shape_lfo, samples[0..n]);
}

fn noteOn(_: *const Input) callconv(.c) void {
    voice.trigger();
}

fn noteOff(_: *const Input) callconv(.c) void {
    // The hardware VCA owns release.
}

fn mute(_: *const Input) callconv(.c) void {
    voice.trigger();
}

fn valueChanged(_: u16) callconv(.c) void {}

fn parameterChanged(index: u16, value: u16) callconv(.c) void {
    voice.set(index, value);
}
