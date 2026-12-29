//! What a controller and Symbiosis say to each other, whatever lies between them. A
//! frame is one value over Bluetooth LE, and has its length in front of it over TCP. It
//! holds a counter and then messages, each with its kind and its length. Whoever does
//! not know a kind passes over it, and a message may grow at its end, so old and new
//! devices understand each other.
//! No allocation and no system calls: the same code runs in a controller.
const std = @import("std");

pub const service = "4AD2E086-AA07-437C-BBBF-E5861ABF1A50";
/// From the controller, as notifications.
pub const events = "159D36C7-37F5-4245-B223-59A4E4C67E41";
/// To the controller, written without a response.
pub const mirror = "D56149CC-B5DD-4612-AB21-B77FD8439518";
pub const version = 1;
/// What every connection can carry in one value, and the most that is put into one.
pub const least_frame = 20;
pub const most_frame = 244;
/// No scene and no step.
pub const none = 255;

/// The numbers of all kinds are fixed for good. New ones go behind them.
pub const Press = enum(u8) { play, stop, toggle, panic, previous, next, launch, sequence };
/// Which parts of the song a controller can show. It always hears about the song itself.
pub const Wants = packed struct(u8) {
    knobs: bool = true,
    mixer: bool = true,
    steps: bool = true,
    names: bool = true,
    meters: bool = true,
    _: u3 = 0,
};
/// From a controller. Everything that could hit the wrong target after a change on the
/// other side says what it means: the bank, the number of the channel, the place.
pub const Command = union(enum(u8)) {
    /// The first message. `least` is the oldest version that this controller can use.
    hello: struct { version: u8 = version, least: u8 = 1, wants: u8 = 0x1f } = 0x01,
    /// Something was lost. Everything has to be said again.
    again = 0x02,
    /// What the controller is called. It comes right after hello.
    name: []const u8 = 0x03,
    press: Press = 0x10,
    scene: u4 = 0x11,
    set: struct { bank: u2, slot: u3, value: u16 } = 0x12,
    /// An endless knob: 128 steps are the whole way.
    turn: struct { bank: u2, slot: u3, steps: i16 } = 0x13,
    level: struct { id: u32, value: u16 } = 0x14,
    nudge: struct { id: u32, steps: i8 } = 0x15,
    mute: u32 = 0x16,
    select: u32 = 0x17,
    bank: u2 = 0x18,
    mix_bank: i8 = 0x19,
    step: struct { place: u16, step: u4 } = 0x1a,
    step_page: i8 = 0x1b,
    lane: i8 = 0x1c,
    /// A short MIDI message, for connections that have no MIDI of their own. Unused
    /// bytes are zero.
    midi: struct { status: u8, a: u8 = 0, b: u8 = 0 } = 0x20,
};

pub const Song = struct { playing: bool = false, muted: bool = false, track: u16 = 0, channel: u32 = 0, master: u32 = 0 };
pub const Levels = struct { track: u16 = 0, main: u16 = 0 };
pub const Scenes = struct { filled: u16 = 0, playing: u8 = none };
pub const Banks = struct { knobs: u8 = 0, mix: u8 = 0, mixes: u8 = 0 };
pub const Kind = enum(u8) { empty, knob, fader, button };
pub const Slot = struct { kind: Kind = .empty, value: u16 = 0 };
pub const Strip = struct { id: u32 = 0, level: u16 = 0, muted: bool = false };
/// `place` changes with the clip, the page and the sound, so that a late step is not
/// written somewhere else.
pub const Steps = struct { place: u16 = 0, enabled: bool = false, page: u8 = 0, pages: u8 = 0, valid: u16 = 0, on: u16 = 0 };
pub const Meters = struct { peak: u8 = 0, input: u8 = 0 };
/// To a controller.
pub const Report = union(enum(u8)) {
    /// The answer to hello. `accepted` is false if the versions do not fit.
    welcome: struct { version: u8 = version, accepted: bool = true } = 0x81,
    /// What the computer is called that the controller plays now.
    host: []const u8 = 0x82,
    song: Song = 0x90,
    levels: Levels = 0x91,
    scenes: Scenes = 0x92,
    banks: Banks = 0x93,
    slot: struct { index: u3, slot: Slot } = 0x94,
    strip: struct { index: u3, strip: Strip } = 0x95,
    steps: Steps = 0x96,
    cursor: u8 = 0x97,
    meters: Meters = 0x98,
    /// A piece of a text. The last piece makes it valid.
    text: struct { what: u8, total: u8, offset: u8, bytes: []const u8 } = 0x9f,
};

pub const Text = struct {
    pub const room = 48;
    bytes: [room]u8 = @splat(0),
    len: u8 = 0,
    /// As many whole letters as there is room for.
    pub fn from(s: []const u8) Text {
        var t = Text{};
        const x = cut(s, room);
        @memcpy(t.bytes[0..x.len], x);
        t.len = @intCast(x.len);
        return t;
    }
    pub fn cut(s: []const u8, most: usize) []const u8 {
        var n = @min(s.len, most);
        while (n > 0 and n < s.len and s[n] & 0xc0 == 0x80) n -= 1;
        return s[0..n];
    }
    pub fn text(t: *const Text) []const u8 {
        return t.bytes[0..@min(t.len, room)];
    }
};
/// Where the texts of a state are. Of the last three there are eight each.
pub const What = struct {
    pub const track = 0;
    pub const bank = 1;
    /// The sound that the steps play, or why there are none.
    pub const lane = 2;
    pub const slot = 3;
    pub const value = 11;
    pub const strip = 19;
    pub const count = 27;
};

/// What a controller shows. Both sides keep one. The DAW compares its own with what the
/// controller has and sends only the difference.
pub const State = struct {
    song: Song = .{},
    levels: Levels = .{},
    scenes: Scenes = .{},
    banks: Banks = .{},
    slots: [8]Slot = @splat(.{}),
    strips: [8]Strip = @splat(.{}),
    steps: Steps = .{},
    cursor: u8 = none,
    meters: Meters = .{},
    texts: [What.count]Text = @splat(.{}),

    /// The parts that travel on their own, without the texts.
    pub const cells = 23;
    pub const first_slot = 4;
    pub const first_strip = 12;
    pub const levels_cell = 1;
    pub fn cell(s: *const State, i: usize) Report {
        return switch (i) {
            0 => .{ .song = s.song },
            levels_cell => .{ .levels = s.levels },
            2 => .{ .scenes = s.scenes },
            3 => .{ .banks = s.banks },
            first_slot...first_strip - 1 => .{ .slot = .{ .index = @intCast(i - first_slot), .slot = s.slots[i - first_slot] } },
            first_strip...19 => .{ .strip = .{ .index = @intCast(i - first_strip), .strip = s.strips[i - first_strip] } },
            20 => .{ .steps = s.steps },
            21 => .{ .cursor = s.cursor },
            22 => .{ .meters = s.meters },
            else => unreachable,
        };
    }
    /// Takes over one part, and says which one it was.
    pub fn take(s: *State, r: *const Report) ?usize {
        switch (r.*) {
            .song => |x| s.song = x,
            .levels => |x| s.levels = x,
            .scenes => |x| s.scenes = x,
            .banks => |x| s.banks = x,
            .slot => |x| s.slots[x.index] = x.slot,
            .strip => |x| s.strips[x.index] = x.strip,
            .steps => |x| s.steps = x,
            .cursor => |x| s.cursor = x,
            .meters => |x| s.meters = x,
            .welcome, .host, .text => return null,
        }
        return switch (r.*) {
            .song => 0,
            .levels => levels_cell,
            .scenes => 2,
            .banks => 3,
            .slot => |x| first_slot + @as(usize, x.index),
            .strip => |x| first_strip + @as(usize, x.index),
            .steps => 20,
            .cursor => 21,
            .meters => 22,
            .welcome, .host, .text => unreachable,
        };
    }
};
pub fn wanted(w: Wants, i: usize) bool {
    return switch (i) {
        State.first_slot...State.first_strip - 1 => w.knobs,
        State.first_strip...19 => w.mixer,
        20, 21 => w.steps,
        22 => w.meters,
        else => true,
    };
}
pub fn wantedText(w: Wants, what: usize) bool {
    return w.names and switch (what) {
        What.track => true,
        What.lane => w.steps,
        What.strip...What.count - 1 => w.mixer,
        else => w.knobs,
    };
}

/// Puts messages into one frame.
pub const Writer = struct {
    buf: []u8,
    len: usize = 1,

    pub fn init(buf: []u8, counter: u8) Writer {
        std.debug.assert(buf.len >= least_frame);
        const w = Writer{ .buf = buf[0..@min(buf.len, most_frame)] };
        w.buf[0] = counter;
        return w;
    }
    pub fn free(w: *const Writer) usize {
        return w.buf.len - w.len;
    }
    /// False if there is no more room, and then nothing was written.
    pub fn add(w: *Writer, message: anytype) bool {
        switch (message) {
            inline else => |x, tag| {
                const size = sizeOf(x);
                if (size > 255 or w.free() < 2 + size) return false;
                w.buf[w.len] = @backingInt(tag);
                w.buf[w.len + 1] = @intCast(size);
                w.len += 2;
                w.put(x);
            },
        }
        return true;
    }
    pub fn written(w: *const Writer) ?[]const u8 {
        return if (w.len > 1) w.buf[0..w.len] else null;
    }
    fn put(w: *Writer, x: anytype) void {
        const T = @TypeOf(x);
        switch (@typeInfo(T)) {
            .void => {},
            .bool => w.put(@as(u8, @intFromBool(x))),
            .int => {
                const n = @sizeOf(Whole(T));
                std.mem.writeInt(Whole(T), w.buf[w.len..][0..n], x, .little);
                w.len += n;
            },
            .@"enum" => w.put(@backingInt(x)),
            .@"struct" => |about| inline for (about.field_names) |name| w.put(@field(x, name)),
            .pointer => {
                @memcpy(w.buf[w.len..][0..x.len], x);
                w.len += x.len;
            },
            else => comptime unreachable,
        }
    }
};
fn Whole(comptime T: type) type {
    return std.math.ByteAlignedInt(T);
}
fn sizeOf(x: anytype) usize {
    const T = @TypeOf(x);
    return switch (@typeInfo(T)) {
        .void => 0,
        .bool => 1,
        .int => @sizeOf(Whole(T)),
        .@"enum" => |about| @sizeOf(about.tag_type),
        .@"struct" => |about| blk: {
            var n: usize = 0;
            inline for (about.field_names) |name| n += sizeOf(@field(x, name));
            break :blk n;
        },
        .pointer => x.len,
        else => comptime unreachable,
    };
}

/// The messages of a frame, as `Command` or `Report`. Nothing that comes from outside
/// is trusted: what is too short or out of range is passed over.
pub fn Reader(comptime Message: type) type {
    return struct {
        const Self = @This();
        rest: []const u8,
        /// Something in it made no sense.
        bad: bool = false,

        pub fn init(frame: []const u8) Self {
            return .{ .rest = if (frame.len > 0) frame[1..] else frame };
        }
        pub fn next(r: *Self) ?Message {
            while (r.rest.len > 0) {
                if (r.rest.len < 2 or r.rest.len - 2 < r.rest[1]) {
                    r.bad = true;
                    r.rest = &.{};
                    return null;
                }
                const kind = r.rest[0];
                const body = r.rest[2..][0..r.rest[1]];
                r.rest = r.rest[2 + body.len ..];
                const about = @typeInfo(Message).@"union";
                const tag = std.enums.fromInt(about.tag_type.?, kind) orelse continue;
                switch (tag) {
                    inline else => |t| {
                        var left = body;
                        const x = get(&left, @FieldType(Message, @tagName(t))) catch {
                            r.bad = true;
                            continue;
                        };
                        return @unionInit(Message, @tagName(t), x);
                    },
                }
            }
            return null;
        }
    };
}
fn get(left: *[]const u8, comptime T: type) error{Broken}!T {
    switch (@typeInfo(T)) {
        .void => return {},
        .bool => return try get(left, u8) != 0,
        .int => {
            const n = @sizeOf(Whole(T));
            if (left.len < n) return error.Broken;
            const v = std.mem.readInt(Whole(T), left.*[0..n], .little);
            left.* = left.*[n..];
            return std.math.cast(T, v) orelse error.Broken;
        },
        .@"enum" => |about| return std.enums.fromInt(T, try get(left, about.tag_type)) orelse error.Broken,
        .@"struct" => |about| {
            var x: T = undefined;
            inline for (about.field_names, about.field_types) |name, F| @field(x, name) = try get(left, F);
            return x;
        },
        .pointer => {
            defer left.* = &.{};
            return left.*;
        },
        else => comptime unreachable,
    }
}
