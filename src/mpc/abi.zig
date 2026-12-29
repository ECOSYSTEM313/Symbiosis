//! The interface through which an MPC talks to a plug-in: VST 2.4, as far as it is needed
//! here. Written from public descriptions of its layout and numbers, among them the MIT
//! licensed one of the MPC Plugin Builder SDK. No code of Steinberg is in it. VST is a
//! trademark of Steinberg Media Technologies GmbH.
pub const Ask = fn (?*Effect, i32, i32, isize, ?*anyopaque, f32) callconv(.c) isize;
pub const Process = fn (?*Effect, ?[*]const ?[*]f32, ?[*]const ?[*]f32, i32) callconv(.c) void;
pub const Set = fn (?*Effect, i32, f32) callconv(.c) void;
pub const Get = fn (?*Effect, i32) callconv(.c) f32;

pub const magic = 0x56737450;
pub const version = 2400;
pub const Effect = extern struct {
    magic: i32 = magic,
    ask: *const Ask,
    /// Adds to what is there. Nobody calls it any more.
    adds: ?*const Process = null,
    set: *const Set,
    get: *const Get,
    programs: i32,
    params: i32,
    inputs: i32,
    outputs: i32,
    flags: i32,
    reserved: [2]isize = @splat(0),
    /// Frames by which the sound comes out later.
    late: i32 = 0,
    qualities: [2]i32 = @splat(0),
    ratio: f32 = 1,
    object: ?*anyopaque,
    user: ?*anyopaque = null,
    id: i32,
    version: i32,
    process: *const Process,
    double: ?*const anyopaque = null,
    rest: [56]u8 = @splat(0),
};
pub const Flags = struct {
    pub const replaces = 1 << 4;
    pub const chunks = 1 << 5;
    pub const synth = 1 << 8;
};
/// What the host asks. Everything else gets a zero.
pub const op = struct {
    pub const open = 0;
    pub const close = 1;
    pub const set_program = 2;
    pub const get_program = 3;
    pub const program_name = 5;
    pub const param_label = 6;
    pub const param_text = 7;
    pub const param_name = 8;
    pub const set_rate = 10;
    pub const set_block = 11;
    pub const resumes = 12;
    pub const get_chunk = 23;
    pub const set_chunk = 24;
    pub const events = 25;
    pub const automatable = 26;
    pub const param_from_text = 27;
    pub const program_name_at = 29;
    pub const input_pin = 33;
    pub const output_pin = 34;
    pub const category = 35;
    pub const name = 45;
    pub const maker = 47;
    pub const product = 48;
    pub const its_version = 49;
    pub const can = 51;
    pub const tail = 52;
    pub const interface = 58;
    pub const precision = 77;
    pub const midi_inputs = 78;
};
/// What the plug-in asks the host.
pub const host = struct {
    pub const time = 7;
};
pub const Event = extern struct {
    /// 1 is MIDI.
    type: i32,
    size: i32,
    frame: i32,
    flags: i32,
    length: i32 = 0,
    offset: i32 = 0,
    data: [4]u8,
    detune: i8 = 0,
    off: u8 = 0,
    rest: [2]u8 = @splat(0),
};
pub const Events = extern struct {
    count: i32,
    reserved: isize = 0,
    /// As many as there are.
    list: [2]?*const Event,
};
pub const Time = extern struct {
    frame: f64 = 0,
    rate: f64 = 0,
    nanoseconds: f64 = 0,
    beat: f64 = 0,
    tempo: f64 = 120,
    bar: f64 = 0,
    cycle: [2]f64 = @splat(0),
    meter: [2]i32 = .{ 4, 4 },
    smpte: [2]i32 = @splat(0),
    to_clock: i32 = 0,
    flags: i32 = 0,

    pub const playing = 1 << 1;
    pub const has_beat = 1 << 9;
    pub const has_tempo = 1 << 10;
};
pub const Pin = extern struct {
    label: [64]u8 = @splat(0),
    /// 1 is there, 2 is the first of a stereo pair.
    flags: i32 = 0,
    arrangement: i32 = 0,
    short: [8]u8 = @splat(0),
    rest: [48]u8 = @splat(0),
};

test "every field lies where hosts look for it" {
    const equal = @import("std").testing.expectEqual;
    const wide = @sizeOf(usize) == 8;
    try equal(@as(usize, if (wide) 192 else 144), @sizeOf(Effect));
    try equal(@as(usize, if (wide) 56 else 36), @offsetOf(Effect, "flags"));
    try equal(@as(usize, if (wide) 96 else 64), @offsetOf(Effect, "object"));
    try equal(@as(usize, if (wide) 120 else 80), @offsetOf(Effect, "process"));
    try equal(@as(usize, 32), @sizeOf(Event));
    try equal(@as(usize, if (wide) 16 else 8), @offsetOf(Events, "list"));
    try equal(@as(usize, 88), @sizeOf(Time));
    try equal(@as(usize, 128), @sizeOf(Pin));
}
