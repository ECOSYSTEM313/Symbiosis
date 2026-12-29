//! Plays sound on Windows and Linux. Each system has a file of its own that calls what is
//! there already, without any C of ours: WASAPI on Windows, ALSA and JACK on Linux. The
//! Mac has Core Audio, which the app talks to by itself.
//!
//! What a system offers comes in as a table of functions, so the tests can put one of
//! their own in its place and run each driver on any computer.
const std = @import("std");
const builtin = @import("builtin");
pub const pcm = @import("pcm.zig");
pub const Wasapi = @import("wasapi.zig");
pub const Alsa = @import("alsa.zig");
pub const Jack = @import("jack.zig");
pub const Record = @import("record.zig");
pub const Seq = @import("seq.zig");
pub const Handheld = @import("handheld.zig");
pub const Touch = @import("touch.zig");
pub const Options = @import("options.zig");

/// A device may expose 128 stereo pairs. Storage follows the negotiated size.
pub const most_channels = 256;
/// More than this is never asked for at once.
pub const most_frames = 4096;

/// A name with its place in memory. What does not fit is cut at a whole letter.
pub fn Name(comptime room: usize) type {
    return struct {
        bytes: [room]u8 = @splat(0),
        len: usize = 0,
        const Self = @This();
        pub fn from(s: []const u8) Self {
            var n = Self{};
            n.len = @min(room, s.len);
            while (n.len > 0 and n.len < s.len and s[n.len] & 0xc0 == 0x80) n.len -= 1;
            @memcpy(n.bytes[0..n.len], s[0..n.len]);
            return n;
        }
        pub fn text(n: *const Self) []const u8 {
            return n.bytes[0..n.len];
        }
    };
}
pub const System = enum { wasapi, alsa, jack };
pub const Device = struct {
    system: System,
    /// By this it is found again.
    id: Name(200),
    name: Name(120),
    channels: u32 = 0,
    /// Zero if that only shows once it is open.
    rate: u32 = 0,
    /// The one that the system would take.
    usual: bool = false,
};
pub const Wish = struct {
    /// Empty for the usual one.
    id: []const u8 = "",
    /// Input is off unless a capture device is explicitly requested.
    capture: ?[]const u8 = null,
    input_channels: u32 = 2,
    rate: u32 = 48000,
    frames: u32 = 256,
    channels: u32 = 2,
    /// Nobody else can use the device meanwhile, and it is quicker for that. Windows only:
    /// a device of ALSA that is called by its number always belongs to one program.
    alone: bool = false,
};
/// What has come of a wish.
pub const Got = struct {
    rate: u32,
    channels: u32,
    input_channels: u32 = 0,
    /// Asked for at once, and what the device holds in all.
    frames: u32,
    held: u32,
    kind: pcm.Kind = .f32,
};
/// Who makes the sound. It is called on the thread of the device, with room for all of its
/// channels, frame after frame, and with how many frames later that will be heard.
pub const Source = struct {
    context: *anyopaque,
    fill: *const fn (context: *anyopaque, to: []f32, channels: u32, late: u32) void,
    /// Same frame count in both directions. Input is interleaved and borrowed
    /// only for this call. The driver fills any gaps with silence.
    duplex: ?*const fn (context: *anyopaque, to: []f32, channels: u32, late: u32, input: []const f32, input_channels: u32) void = null,
    pub fn ask(s: Source, to: []f32, channels: u32, late: u32) void {
        s.fill(s.context, to, channels, late);
    }
    pub fn exchange(s: Source, to: []f32, channels: u32, late: u32, input: []const f32, input_channels: u32) void {
        if (input_channels == 0) return s.ask(to, channels, late);
        std.debug.assert(input.len == to.len / channels * input_channels);
        s.duplex.?(s.context, to, channels, late, input, input_channels);
    }
};
/// What the thread of a device tells everyone else.
pub const State = struct {
    /// So often the device had nothing to play.
    drops: std.atomic.Value(u32) = .init(0),
    /// Capture overruns, tracked separately from playback underruns.
    input_drops: std.atomic.Value(u32) = .init(0),
    /// Blocks with missing input frames or channels, including startup.
    input_gaps: std.atomic.Value(u32) = .init(0),
    calls: std.atomic.Value(u32) = .init(0),
    /// It has been unplugged or switched off, or somebody has changed what it does. The
    /// thread is at its end, and `stop` is still to be called.
    lost: std.atomic.Value(bool) = .init(false),
    /// The system lets this thread go ahead of the others.
    first: std.atomic.Value(bool) = .init(false),
    over: std.atomic.Value(bool) = .init(false),
};

pub const Error = error{ NoDriver, NoDevice, DeviceBusy, DeviceFailed, FormatNotSupported, OutOfMemory, NotAllowed };
/// A device that is open. It makes no sound before `start`.
pub const Stream = union(System) {
    wasapi: *Wasapi,
    alsa: *Alsa,
    jack: *Jack,

    pub fn open(alloc: std.mem.Allocator, system: System, wish: Wish) Error!Stream {
        if (system == .wasapi and wish.capture != null) return error.FormatNotSupported;
        return switch (system) {
            .wasapi => if (Wasapi.Api.system) |a| .{ .wasapi = try Wasapi.open(alloc, a, wish) } else error.NoDriver,
            .alsa => .{ .alsa = try Alsa.open(alloc, try Alsa.Api.load(), wish) },
            .jack => .{ .jack = try Jack.open(alloc, try Jack.Api.load(), wish) },
        };
    }
    pub fn got(s: Stream) Got {
        return switch (s) {
            inline else => |x| x.got,
        };
    }
    pub fn state(s: Stream) *State {
        return switch (s) {
            inline else => |x| &x.state,
        };
    }
    pub fn start(s: Stream, source: Source) Error!void {
        switch (s) {
            inline else => |x| try x.start(source),
        }
    }
    /// Returns once the source is not asked any more, and gives the device back.
    pub fn stop(s: Stream) void {
        switch (s) {
            inline else => |x| x.stop(),
        }
    }
};
/// The systems that this computer may have, the best one first.
pub const systems: []const System = switch (builtin.os.tag) {
    .windows => &.{.wasapi},
    .linux => &.{ .jack, .alsa },
    else => &.{},
};
/// All devices that can play. Whatever is not there is left out.
pub fn list(to: []Device) usize {
    var n: usize = 0;
    for (systems) |system| n += switch (system) {
        .wasapi => if (Wasapi.Api.system) |a| Wasapi.list(a, to[n..]) else 0,
        .alsa => if (Alsa.Api.load()) |a| Alsa.list(a, to[n..]) else |_| 0,
        .jack => if (Jack.Api.load()) |a| Jack.list(a, to[n..]) else |_| 0,
    };
    return n;
}
/// Capture-only devices need not appear in the playback list.
pub fn listInputs(to: []Device) usize {
    var n: usize = 0;
    for (systems) |system| n += switch (system) {
        .wasapi => 0,
        .alsa => if (Alsa.Api.load()) |a| Alsa.listInputs(a, to[n..]) else |_| 0,
        .jack => if (Jack.Api.load()) |a| Jack.listInputs(a, to[n..]) else |_| 0,
    };
    return n;
}

test "a name that is too long is cut between two letters" {
    const N = Name(5);
    try std.testing.expectEqualStrings("Grän", N.from("Gränze").text());
    try std.testing.expectEqualStrings("abcä", N.from("abcä").text());
    try std.testing.expectEqualStrings("abcd", N.from("abcdä").text());
    try std.testing.expectEqualStrings("", N.from("").text());
}
test {
    _ = @import("tests.zig");
    _ = pcm;
    _ = Wasapi;
    _ = Alsa;
    _ = Jack;
    _ = Options;
    _ = Record;
    _ = Seq;
    _ = Handheld;
    _ = Touch;
}
extern "c" fn dlopen([*:0]const u8, c_int) ?*anyopaque;
extern "c" fn dlsym(*anyopaque, [*:0]const u8) ?*anyopaque;
extern "c" fn pthread_self() *anyopaque;
extern "c" fn pthread_setschedparam(*anyopaque, c_int, *const [16]c_int) c_int;
/// A table of functions out of a library that may not be there. A field whose type can be
/// null is one that not every version has.
pub fn Library(comptime T: type, comptime prefix: []const u8) type {
    return struct {
        pub fn find(names: []const [*:0]const u8) error{NoDriver}!T {
            if (builtin.os.tag != .linux) return error.NoDriver;
            const lib = for (names) |name| {
                // At once, and for nobody else.
                if (dlopen(name, 2)) |x| break x;
            } else return error.NoDriver;
            var t: T = undefined;
            const about = @typeInfo(T).@"struct";
            inline for (about.field_names, about.field_types) |name, F| {
                const p = dlsym(lib, prefix ++ name);
                @field(t, name) = @ptrCast(@alignCast(if (@typeInfo(F) == .optional) p else p orelse return error.NoDriver));
            }
            return t;
        }
    };
}
/// Lets this thread go ahead of all that can wait. Linux only allows that to users who may:
/// on many systems those of the group `audio`.
pub fn hurry() bool {
    if (builtin.os.tag != .linux) return false;
    var about: [16]c_int = @splat(0);
    about[0] = 70;
    // Of those that are equally important, everyone gets a turn.
    return pthread_setschedparam(pthread_self(), 2, &about) == 0;
}
