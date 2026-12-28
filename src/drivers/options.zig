//! What the player without a window is told on the command line.
const std = @import("std");
const drivers = @import("root.zig");
const Options = @This();

pub const help =
    \\Plays songs of Symbiosis without a window.
    \\
    \\symbiosis-player devices                 list what can play
    \\symbiosis-player [SONG.symbiosis]        play a song, or the one that greets you
    \\
    \\  --system wasapi|alsa|jack   how to play. Otherwise the first that works
    \\  --device ID                 as "devices" shows it. Otherwise the usual one
    \\  --rate HZ                   48000 if nothing else is said
    \\  --frames N                  how many the device asks for at once, 256 if nothing is said
    \\  --channels N                2 if nothing else is said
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
task: enum { play, devices, help } = .play,

pub fn read(args: []const [:0]const u8) !Options {
    var o = Options{};
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        const is = struct {
            fn f(x: []const u8, y: []const u8) bool {
                return std.mem.eql(u8, x, y);
            }
        }.f;
        if (is(a, "--help") or is(a, "-h") or is(a, "help")) o.task = .help else if (is(a, "devices")) o.task = .devices else if (is(a, "--alone")) o.wish.alone = true else if (is(a, "--silent")) o.silent = true else if (std.mem.startsWith(u8, a, "--")) {
            i += 1;
            if (i == args.len) return error.ValueMissing;
            const v = args[i];
            if (is(a, "--system")) o.system = std.meta.stringToEnum(drivers.System, v) orelse return error.UnknownSystem else if (is(a, "--device")) o.wish.id = v else if (is(a, "--rate")) o.wish.rate = try number(v, 8000, 192000) else if (is(a, "--frames")) o.wish.frames = try number(v, 16, drivers.most_frames) else if (is(a, "--channels")) o.wish.channels = try number(v, 1, drivers.most_channels) else if (is(a, "--seconds")) o.seconds = try number(v, 1, 1_000_000) else return error.UnknownOption;
        } else if (o.song == null) o.song = a else return error.OneSongAtATime;
    }
    return o;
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
