//! What the player without a window is told on the command line.
const std = @import("std");
const drivers = @import("root.zig");
const Options = @This();

pub const help =
    \\Symbiosis performance player. Linux hardware is opt-in.
    \\
    \\symbiosis-player devices                 list what can play
    \\symbiosis-player [SONG.symbiosis]        play a song, or the one that greets you
    \\
    \\  --system wasapi|alsa|jack   how to play. Otherwise the first that works
    \\  --device ID                 as "devices" shows it. Otherwise the usual one
    \\  --rate HZ                   48000 if nothing else is said
    \\  --frames N                  how many the device asks for at once, 256 if nothing is said
    \\  --channels N                number of output channels (1 to 256, default 2)
    \\  inputs                      list capture devices
    \\  midi                        list ALSA sequencer endpoints
    \\  --input ID                  enable capture (ALSA PCM or JACK default/manual)
    \\  --input-channels N          number of input channels (1 to 256, default 2)
    \\  --record-input FILE         save raw input to a new float WAV
    \\  --monitor                   add a live return for the first input pair or mono
    \\  --midi-in PORT              virtual or client:port
    \\  --midi-out PORT             virtual or client:port
    \\  --control-channel N         enable the performance CC map on channel 1 to 16
    \\  --panel PATH                evdev footswitch, keys or rotary encoder
    \\  --grab                      the keys of the panel reach nothing but the player
    \\  --touch PATH                evdev touchscreen with a performance display
    \\  --framebuffer PATH          Linux framebuffer (default /dev/fb0 with --touch)
    \\  --handheld                  SDL2 fullscreen with D-pad, shoulders and touch
    \\  --save-copy FILE            write a new .symbiosis on clean handheld exit
    \\  --paused                    start with transport stopped
    \\  --alone                     nobody else can use the device meanwhile (Windows)
    \\  --seconds N                 stop by itself
    \\  --silent                    everything runs, but nothing is heard
    \\
;

song: ?[]const u8 = null,
system: ?drivers.System = null,
wish: drivers.Wish = .{},
seconds: ?u32 = null,
silent: bool = false,
paused: bool = false,
handheld: bool = false,
save_copy: ?[]const u8 = null,
monitor: bool = false,
record_input: ?[]const u8 = null,
midi_in: ?[]const u8 = null,
midi_out: ?[]const u8 = null,
control_channel: ?u4 = null,
panel: ?[]const u8 = null,
grab: bool = false,
touch: ?[]const u8 = null,
framebuffer: ?[]const u8 = null,
task: enum { play, devices, inputs, midi, help } = .play,

pub fn read(args: []const [:0]const u8) !Options {
    var o = Options{};
    var explicit_inputs = false;
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        const is = struct {
            fn f(x: []const u8, y: []const u8) bool {
                return std.mem.eql(u8, x, y);
            }
        }.f;
        if (is(a, "--help") or is(a, "-h") or is(a, "help")) {
            o.task = .help;
        } else if (is(a, "devices")) {
            o.task = .devices;
        } else if (is(a, "inputs")) {
            o.task = .inputs;
        } else if (is(a, "midi")) {
            o.task = .midi;
        } else if (is(a, "--alone")) {
            o.wish.alone = true;
        } else if (is(a, "--monitor")) {
            o.monitor = true;
        } else if (is(a, "--grab")) {
            o.grab = true;
        } else if (is(a, "--handheld")) {
            o.handheld = true;
        } else if (is(a, "--paused")) {
            o.paused = true;
        } else if (is(a, "--silent")) {
            o.silent = true;
        } else if (std.mem.startsWith(u8, a, "--")) {
            i += 1;
            if (i == args.len or args[i].len == 0 or std.mem.startsWith(u8, args[i], "--")) return error.ValueMissing;
            const v = args[i];
            if (is(a, "--system")) {
                o.system = std.meta.stringToEnum(drivers.System, v) orelse return error.UnknownSystem;
            } else if (is(a, "--device")) {
                o.wish.id = v;
            } else if (is(a, "--save-copy")) {
                o.save_copy = v;
            } else if (is(a, "--record-input")) {
                o.record_input = v;
            } else if (is(a, "--input")) {
                o.wish.capture = v;
            } else if (is(a, "--rate")) {
                o.wish.rate = try number(v, 8000, 192000);
            } else if (is(a, "--frames")) {
                o.wish.frames = try number(v, 16, drivers.most_frames);
            } else if (is(a, "--channels")) {
                o.wish.channels = try number(v, 1, drivers.most_channels);
            } else if (is(a, "--input-channels")) {
                explicit_inputs = true;
                o.wish.input_channels = try number(v, 1, drivers.most_channels);
            } else if (is(a, "--seconds")) {
                o.seconds = try number(v, 1, 1_000_000);
            } else if (is(a, "--midi-in")) {
                o.midi_in = v;
            } else if (is(a, "--midi-out")) {
                o.midi_out = v;
            } else if (is(a, "--control-channel")) {
                o.control_channel = @intCast((try number(v, 1, 16)) - 1);
            } else if (is(a, "--panel")) {
                o.panel = v;
            } else if (is(a, "--touch")) {
                o.touch = v;
            } else if (is(a, "--framebuffer")) {
                o.framebuffer = v;
            } else return error.UnknownOption;
        } else if (o.song == null) o.song = a else return error.OneSongAtATime;
    }
    if (o.handheld and (o.touch != null or o.framebuffer != null)) return error.OneDisplayAtATime;
    if (o.save_copy) |path| {
        if (!o.handheld) return error.HandheldRequired;
        if (!std.ascii.endsWithIgnoreCase(path, ".symbiosis")) return error.ExpectedProjectName;
    }
    if (o.framebuffer != null and o.touch == null) return error.TouchRequired;
    if (o.grab and o.panel == null) return error.PanelRequired;
    if (o.control_channel != null and o.midi_in == null) return error.MidiInputRequired;
    if (o.wish.capture == null and (explicit_inputs or o.monitor or o.record_input != null)) return error.InputRequired;
    if (o.touch != null and o.panel != null and std.mem.eql(u8, o.touch.?, o.panel.?)) return error.SeparateDevicesRequired;
    return o;
}
/// What the player ends with after a failure. 1 is for what a new start may mend, as
/// an interface that is plugged in late or pulled, or the wrong device standing in
/// for it meanwhile: a service tries again. 2 is for what stays wrong until somebody
/// changes it, as a path that may not be opened or an address that names nothing: a
/// service leaves it at that (RestartPreventExitStatus=2), where it would otherwise
/// start anew for ever.
pub fn status(err: anyerror) u8 {
    return switch (err) {
        error.NoDevice, error.DeviceBusy, error.DeviceFailed, error.FormatNotSupported, error.NoMidiDevice, error.MidiPortUnavailable, error.MidiDeviceLost, error.OutOfMemory, error.SystemResources, error.Canceled => 1,
        else => 2,
    };
}
test "only what a new start may mend lets a service try again" {
    for ([_]anyerror{ error.NoDevice, error.DeviceBusy, error.FormatNotSupported, error.MidiPortUnavailable, error.OutOfMemory }) |err| try std.testing.expectEqual(1, status(err));
    for ([_]anyerror{ error.NotAllowed, error.InvalidMidiAddress, error.AmbiguousMidiClient, error.NoControls, error.ScreenTooSmall, error.InvalidPath, error.AccessDenied, error.FileNotFound, error.SongUnreadable, error.NoDriver }) |err| try std.testing.expectEqual(2, status(err));
}
fn number(s: []const u8, least: u32, most: u32) !u32 {
    const n = std.fmt.parseInt(u32, s, 10) catch return error.NotANumber;
    return if (n < least or n > most) error.NumberOutOfRange else n;
}

test "the player understands what it is told, and says what it does not" {
    const o = try Options.read(&.{ "a song.symbiosis", "--system", "alsa", "--device", "hw:CARD=x,DEV=0", "--frames", "128", "--silent", "--seconds", "3" });
    try std.testing.expectEqualStrings("a song.symbiosis", o.song.?);
    try std.testing.expect(o.system == .alsa and o.wish.frames == 128 and o.silent and o.seconds == 3 and !o.wish.alone);
    try std.testing.expectEqualStrings("hw:CARD=x,DEV=0", o.wish.id);
    try std.testing.expectEqual(.devices, (try Options.read(&.{"devices"})).task);
    try std.testing.expectError(error.ValueMissing, Options.read(&.{"--rate"}));
    try std.testing.expectError(error.NumberOutOfRange, Options.read(&.{ "--frames", "1" }));
    try std.testing.expectError(error.NotANumber, Options.read(&.{ "--rate", "fast" }));
    try std.testing.expectError(error.UnknownOption, Options.read(&.{ "--loud", "1" }));
    try std.testing.expectError(error.UnknownSystem, Options.read(&.{ "--system", "coreaudio" }));
    try std.testing.expectError(error.OneSongAtATime, Options.read(&.{ "a", "b" }));
}

test "Linux player controls are explicit and fail if incomplete" {
    const o = try read(&.{ "--midi-in", "22:3", "--midi-out", "virtual", "--control-channel", "16", "--input", "default", "--input-channels", "6", "--panel", "/dev/input/event0", "--touch", "/dev/input/event2", "--paused" });
    try std.testing.expect(o.paused and o.control_channel == 15 and o.wish.input_channels == 6 and !o.grab);
    try std.testing.expect((try read(&.{ "--panel", "/dev/input/event0", "--grab" })).grab);
    try std.testing.expectError(error.PanelRequired, read(&.{ "--grab", "--midi-in", "virtual" }));
    try std.testing.expectEqualStrings("virtual", o.midi_out.?);
    try std.testing.expectError(error.InputRequired, read(&.{"--monitor"}));
    try std.testing.expectError(error.InputRequired, read(&.{ "--input-channels", "2" }));
    try std.testing.expectError(error.InputRequired, read(&.{ "--record-input", "test.wav" }));
    try std.testing.expectError(error.MidiInputRequired, read(&.{ "--control-channel", "1" }));
    try std.testing.expectError(error.TouchRequired, read(&.{ "--framebuffer", "/dev/fb1" }));
    const wide = try read(&.{ "--channels", "256", "--input", "default", "--input-channels", "256" });
    try std.testing.expectEqual(256, wide.wish.channels);
    try std.testing.expectEqual(256, wide.wish.input_channels);
    try std.testing.expectError(error.NumberOutOfRange, read(&.{ "--input-channels", "257" }));
    try std.testing.expectError(error.NumberOutOfRange, read(&.{ "--channels", "257" }));
    try std.testing.expectError(error.ValueMissing, read(&.{ "--touch", "--silent" }));
    try std.testing.expectError(error.SeparateDevicesRequired, read(&.{ "--touch", "a", "--panel", "a" }));
}

test "handheld opts into SDL, reserves the screen and saves only project copies" {
    const o = try read(&.{ "--handheld", "--save-copy", "Take 1.symbiosis", "--frames", "512" });
    try std.testing.expect(o.handheld and o.wish.frames == 512);
    try std.testing.expectEqualStrings("Take 1.symbiosis", o.save_copy.?);
    try std.testing.expectError(error.HandheldRequired, read(&.{ "--save-copy", "Take 1.symbiosis" }));
    try std.testing.expectError(error.OneDisplayAtATime, read(&.{ "--handheld", "--touch", "/dev/x" }));
    try std.testing.expectError(error.ExpectedProjectName, read(&.{ "--handheld", "--save-copy", "project.mt" }));
}
