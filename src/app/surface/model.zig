//! What a control surface is like: where its pads, buttons, knobs and faders are, what
//! each of them says, what it is there for, and how its lamps are lit. The built-in ones
//! and those that somebody has made are the same thing, and all of it can be written to
//! a file and read again.
const std = @import("std");
const midi = @import("midi");
const Label = @import("../../rack/label.zig");
const Phrase = midi.Phrase;
const Model = @This();

/// So many controls can one device have.
pub const most = 250;
pub const wide = 32;
pub const Kind = enum { note, control, bend, pressure };
/// The message that a control sends, and that lights it.
pub const Address = struct {
    kind: Kind = .note,
    channel: u4 = 0,
    number: u7 = 0,
    pub const all = 2 * 128 + 2;
    /// One number for everything on a channel.
    pub fn bit(a: Address) usize {
        return switch (a.kind) {
            .note => a.number,
            .control => 128 + @as(usize, a.number),
            .bend => 256,
            .pressure => 257,
        };
    }
    /// `N1:60` is a note on the first channel, `C` a control, `B2` the wheel, `P2` pressure.
    pub fn write(a: Address, buf: []u8) []const u8 {
        const letter: u8 = switch (a.kind) {
            .note => 'N',
            .control => 'C',
            .bend => 'B',
            .pressure => 'P',
        };
        const channel = @as(u32, a.channel) + 1;
        return (if (a.kind == .note or a.kind == .control) std.fmt.bufPrint(buf, "{c}{d}:{d}", .{ letter, channel, a.number }) else std.fmt.bufPrint(buf, "{c}{d}", .{ letter, channel })) catch "";
    }
    pub fn read(said: []const u8) ?Address {
        if (said.len < 2) return null;
        var a = Address{ .kind = switch (said[0]) {
            'N' => .note,
            'C' => .control,
            'B' => .bend,
            'P' => .pressure,
            else => return null,
        } };
        const colon = std.mem.findScalar(u8, said, ':');
        const channel = std.fmt.parseInt(u8, said[1 .. colon orelse said.len], 10) catch return null;
        if (channel < 1 or channel > 16) return null;
        a.channel = @intCast(channel - 1);
        if ((colon != null) != (a.kind == .note or a.kind == .control)) return null;
        if (colon) |i| a.number = std.fmt.parseInt(u7, said[i + 1 ..], 10) catch return null;
        return a;
    }
    /// The one so many steps further.
    pub fn plus(a: Address, by: Step, n: i32) ?Address {
        const number = @as(i32, a.number) + by.number * n;
        const channel = @as(i32, a.channel) + by.channel * n;
        if (number < 0 or number > 127 or channel < 0 or channel > 15) return null;
        return .{ .kind = a.kind, .number = @intCast(number), .channel = @intCast(channel) };
    }
};
pub const Step = struct {
    number: i32 = 0,
    channel: i32 = 0,
    fn between(a: Address, b: Address) Step {
        return .{ .number = @as(i32, b.number) - a.number, .channel = @as(i32, b.channel) - a.channel };
    }
    fn none(x: Step) bool {
        return x.number == 0 and x.channel == 0;
    }
};

/// What a control is there for. Columns are tracks in sight, rows are scenes in sight.
/// Numbers begin at zero here and at one in files and on the screen.
pub const Job = union(enum) {
    none,
    /// A pad of the grid by its column and row, from the top left. The page says what it
    /// does.
    pad: [2]u8,
    /// Belongs to a row of the grid: launches the scene, or chooses what the mixer page is
    /// about.
    scene: u8,
    stop: u8,
    select: u8,
    mute: u8,
    solo: u8,
    arm: u8,
    level: u8,
    pan: u8,
    /// Its column, and which return.
    send: [2]u8,
    master,
    tempo,
    /// A knob of the device that is open.
    knob: u8,
    /// A knob above a column: its pan, one of its sends, or a knob of the open device.
    /// `dials` says which of these four.
    dial: u8,
    dials: u8,
    next_knobs,
    last_knobs,
    next_device,
    last_device,
    /// These move what is in sight.
    left,
    right,
    up,
    down,
    /// These go through the clips, or turn a wheel for that.
    walk_across,
    walk_down,
    go_left,
    go_right,
    go_up,
    go_down,
    session,
    keys,
    steps,
    mixer,
    next_page,
    shift,
    /// Held together with a clip.
    delete,
    double,
    play,
    halt,
    record,
    /// A whole width at once.
    bank_left,
    bank_right,
    /// The mixer page, and what it is about: level, pan, two sends, stop, mute, solo or
    /// arm.
    board: u8,
    /// Somebody has a hand on the fader of a column. The one behind the last column is
    /// the master's.
    touch: u8,
    launch,
    stop_all,
    new_clip,
    undo,
    redo,
    tap,
    click,
    loop,
    /// From mark to mark on the timeline.
    before,
    after,
    write,
    back,
    automation,
    seed,
    next_lane,
    /// Left or right in the active pair, followed by the DJ operation.
    dj: [2]u8,
    dj_dial: [2]u8,
    /// Modifiers act on a pad or track while held.
    select_only,
    stop_held,
    mute_held,
    solo_held,
    accent,
    swing,
    launch_timing,
    drum_strip,
    page_up,
    page_down,
    repeat_held,
    scales,
    show_clip,
    double_loop,
    master_view,

    pub const Tag = std.meta.Tag(Job);
    /// How many numbers it has.
    pub fn numbers(tag: Tag) usize {
        return switch (tag) {
            .pad, .send, .dj, .dj_dial => 2,
            .scene, .stop, .select, .mute, .solo, .arm, .level, .pan, .knob, .dial, .dials, .board, .touch => 1,
            else => 0,
        };
    }
    pub fn make(tag: Tag, a: u8, b: u8) Job {
        return switch (tag) {
            inline else => |t| switch (@FieldType(Job, @tagName(t))) {
                [2]u8 => @unionInit(Job, @tagName(t), .{ a, b }),
                u8 => @unionInit(Job, @tagName(t), a),
                else => @unionInit(Job, @tagName(t), {}),
            },
        };
    }
    pub fn at(j: Job, n: usize) u8 {
        return switch (j) {
            inline .pad, .send, .dj, .dj_dial => |x| x[n],
            inline .scene, .stop, .select, .mute, .solo, .arm, .level, .pan, .knob, .dial, .dials, .board, .touch => |x| x,
            else => 0,
        };
    }
    /// Turning it makes sense.
    pub fn turns(tag: Tag) bool {
        return switch (tag) {
            .dj_dial, .level, .pan, .send, .master, .tempo, .knob, .dial, .walk_across, .walk_down, .swing, .drum_strip => true,
            else => false,
        };
    }
    /// `pad 1 3`, or only `play`.
    pub fn say(j: Job, buf: []u8) []const u8 {
        const tag = @as(Tag, j);
        return switch (numbers(tag)) {
            0 => std.fmt.bufPrint(buf, "{s}", .{@tagName(tag)}),
            1 => std.fmt.bufPrint(buf, "{s} {d}", .{ @tagName(tag), @as(u32, j.at(0)) + 1 }),
            else => std.fmt.bufPrint(buf, "{s} {d} {d}", .{ @tagName(tag), @as(u32, j.at(0)) + 1, @as(u32, j.at(1)) + 1 }),
        } catch "";
    }
    pub fn read(said: []const u8) ?Job {
        var it = std.mem.tokenizeScalar(u8, said, ' ');
        const tag = std.meta.stringToEnum(Tag, it.next() orelse return null) orelse return null;
        var n: [2]u8 = .{ 0, 0 };
        for (n[0..numbers(tag)]) |*x| {
            const v = std.fmt.parseInt(u8, it.next() orelse return null, 10) catch return null;
            if (v < 1 or v > wide) return null;
            x.* = v - 1;
        }
        return if (it.next() == null) make(tag, n[0], n[1]) else null;
    }
};
pub const Shape = enum { pad, button, knob, fader };
/// How a knob says where it is: by that, or for endless ones by how far it went. Those
/// say a step back as 127, as 65 or as 63.
pub const Way = enum { absolute, two, sign, offset };
/// How a lamp shows a color. Every kind but the last has colors with numbers.
pub const Paint = enum {
    none,
    /// On or off, whatever the color. What it is told then stands in `span`.
    onoff,
    /// Red and green with three steps each, as on the first Launchpads.
    red_green,
    /// Off, green, red and yellow, as on the first APCs.
    traffic,
    /// 128 colors, as on Launchpads, on APCs and on many others since then.
    colors,
    /// The colors that the device has itself.
    own,
    /// Each part of the color by a message.
    mixed,
    /// A ring of lamps around a knob, or a motor, that shows where the value is.
    value,
};
pub const Control = struct {
    at: Address,
    /// Where its lamp is, if that has another number.
    lamp: ?Address = null,
    job: Job = .none,
    shape: Shape = .pad,
    way: Way = .absolute,
    paint: Paint = .none,
    /// In quarters of a pad, from the top left.
    x: i16 = 0,
    y: i16 = 0,
    w: u8 = 4,
    h: u8 = 4,
    /// Those that were made together have the same number.
    run: u8 = 0,
    /// The first and the last value that a ring knows, or what a lamp is told that is off
    /// or on.
    span: [2]u7 = .{ 0, 127 },

    pub fn light(c: *const Control) Address {
        return c.lamp orelse c.at;
    }
};
pub const Shade = struct { value: u7, color: u24 };
/// The colors behind the 128 numbers of `colors`, as Akai prints them. Those of the
/// Launchpads look nearly the same.
pub const palette = [128]u24{
    0x000000, 0x1e1e1e, 0x7f7f7f, 0xffffff, 0xff4c4c, 0xff0000, 0x590000, 0x190000,
    0xffbd6c, 0xff5400, 0x591d00, 0x271b00, 0xffff4c, 0xffff00, 0x595900, 0x191900,
    0x88ff4c, 0x54ff00, 0x1d5900, 0x142b00, 0x4cff4c, 0x00ff00, 0x005900, 0x001900,
    0x4cff5e, 0x00ff19, 0x00590d, 0x001902, 0x4cff88, 0x00ff55, 0x00591d, 0x001f12,
    0x4cffb7, 0x00ff99, 0x005935, 0x001912, 0x4cc3ff, 0x00a9ff, 0x004152, 0x001019,
    0x4c88ff, 0x0055ff, 0x001d59, 0x000819, 0x4c4cff, 0x0000ff, 0x000059, 0x000019,
    0x874cff, 0x5400ff, 0x190064, 0x0f0030, 0xff4cff, 0xff00ff, 0x590059, 0x190019,
    0xff4c87, 0xff0054, 0x59001d, 0x220013, 0xff1500, 0x993500, 0x795100, 0x436400,
    0x033900, 0x005735, 0x00547f, 0x0000ff, 0x00454f, 0x2500cc, 0x7f7f7f, 0x202020,
    0xff0000, 0xbdff2d, 0xafed06, 0x64ff09, 0x108b00, 0x00ff87, 0x00a9ff, 0x002aff,
    0x3f00ff, 0x7a00ff, 0xb21a7d, 0x402100, 0xff4a00, 0x88e106, 0x72ff15, 0x00ff00,
    0x3bff26, 0x59ff71, 0x38ffcc, 0x5b8aff, 0x3151c6, 0x877fe9, 0xd31dff, 0xff005d,
    0xff7f00, 0xb9b000, 0x90ff00, 0x835d07, 0x392b00, 0x144c10, 0x0d5038, 0x15152a,
    0x16205a, 0x693c1c, 0xa8000a, 0xde513d, 0xd86a1c, 0xffe126, 0x9ee12f, 0x67b50f,
    0x1e1e30, 0xdcff6b, 0x80ffbd, 0x9a99ff, 0x8e66ff, 0x404040, 0x757575, 0xe0ffff,
    0xa00000, 0x350000, 0x1ad000, 0x074200, 0xb9b000, 0x3f3100, 0xb35f00, 0x4b1502,
};
/// Up to `room` letters.
pub fn Text(comptime room: usize) type {
    return struct {
        const Self = @This();
        bytes: [room]u8 = @splat(0),
        len: usize = 0,
        pub fn from(said: []const u8) Self {
            var t = Self{};
            t.len = @min(room, said.len);
            @memcpy(t.bytes[0..t.len], said[0..t.len]);
            return t;
        }
        pub fn text(t: *const Self) []const u8 {
            return t.bytes[0..t.len];
        }
    };
}
/// Lines of letters on a device.
pub const Lines = struct {
    /// With `{text}` in it. Without it there is no such line. If there is a `{num}` as
    /// well, every cell is written alone, or else the whole line.
    names: Text(200) = .{},
    values: Text(200) = .{},
    letters: u8 = 56,
    cells: u8 = 8,
};

name: Label = .{},
/// Words that are in the names of its ports, in what comes from it and in what goes to
/// it. One with a `!` before it must not be there. Several ways are separated by `|`.
/// Put a whole alternative in double quotes for a phrase with word boundaries.
hears: Text(200) = .{},
tells: Text(200) = .{},
/// What it is told when it is switched on and off, as text for `Phrase`.
greeting: Text(800) = .{},
farewell: Text(400) = .{},
/// Lights one lamp in a color of `mixed`.
mix: Text(120) = .{},
/// What it wants to hear every second, or it thinks that nobody is there.
alive: Text(60) = .{},
/// Its pads do not say how hard they are hit.
flat: bool = false,
/// Nothing else that comes from this port plays a track.
whole: bool = false,
/// Some of its controls speak on other channels than its papers say.
loose: bool = false,
shades: [128]Shade = undefined,
shade_count: usize = 0,
lines: Lines = .{},
controls: [most]Control = undefined,
count: usize = 0,

pub fn all(m: *const Model) []const Control {
    return m.controls[0..m.count];
}
pub fn colorsOf(m: *const Model) []const Shade {
    return m.shades[0..m.shade_count];
}
/// Where a message leads.
pub fn find(m: *const Model, at: Address) ?usize {
    return for (m.all(), 0..) |*c, i| {
        if (std.meta.eql(c.at, at)) break i;
    } else null;
}
/// The same, also if the channel is another one than expected.
pub fn seek(m: *const Model, at: Address) ?usize {
    if (m.find(at)) |i| return i;
    if (!m.loose) return null;
    return for (m.all(), 0..) |*c, i| {
        if (c.at.kind == at.kind and c.at.number == at.number and at.kind != .bend) break i;
    } else null;
}
/// How many columns and rows the pads have.
pub fn grid(m: *const Model) [2]u8 {
    var n: [2]u8 = .{ 0, 0 };
    for (m.all()) |*c| if (c.job == .pad) {
        for (&n, c.job.pad) |*x, p| x.* = @max(x.*, p + 1);
    };
    return n;
}
pub fn has(m: *const Model, tag: Job.Tag) bool {
    return for (m.all()) |*c| {
        if (c.job == tag) break true;
    } else false;
}
/// How large its picture is, in quarters of a pad.
pub fn size(m: *const Model) [2]i32 {
    var n: [2]i32 = .{ 0, 0 };
    for (m.all()) |*c| n = .{ @max(n[0], @as(i32, c.x) + c.w), @max(n[1], @as(i32, c.y) + c.h) };
    return n;
}
/// False if it has this one already, or no room.
pub fn add(m: *Model, c: Control) bool {
    if (m.count == most or m.find(c.at) != null) return false;
    m.controls[m.count] = c;
    m.count += 1;
    return true;
}
pub fn remove(m: *Model, i: usize) void {
    std.mem.copyForwards(Control, m.controls[i .. m.count - 1], m.controls[i + 1 .. m.count]);
    m.count -= 1;
}
pub fn nextRun(m: *const Model) u8 {
    var n: u8 = 0;
    for (m.all()) |*c| n = @max(n, c.run);
    return n +| 1;
}

/// Whether a port with this name belongs to such a device.
pub fn fits(ways: []const u8, name: []const u8) bool {
    var it = std.mem.tokenizeScalar(u8, ways, '|');
    next: while (it.next()) |way| {
        // A bare device name can also be the prefix of several unrelated ports.
        if (way[0] == '=') {
            if (std.ascii.eqlIgnoreCase(name, way[1..])) return true;
            continue;
        }
        // "MIDI Mix" should not claim a MIDI Mixer or an unrelated Mixtrack MIDI port.
        if (way.len >= 2 and way[0] == '"' and way[way.len - 1] == '"') {
            const phrase = way[1 .. way.len - 1];
            var start: usize = 0;
            if (phrase.len != 0) while (std.ascii.findIgnoreCasePos(name, start, phrase)) |i| {
                const end = i + phrase.len;
                if ((i == 0 or !std.ascii.isAlphanumeric(name[i - 1])) and
                    (end == name.len or !std.ascii.isAlphanumeric(name[end]))) return true;
                start = i + 1;
            };
            continue;
        }
        var words = std.mem.tokenizeScalar(u8, way, ' ');
        var any = false;
        while (words.next()) |w| {
            const not = w[0] == '!';
            if (not and w.len == 1) continue;
            any = any or !not;
            if ((std.ascii.findIgnoreCase(name, if (not) w[1..] else w) != null) == not) continue :next;
        }
        if (any) return true;
    }
    return false;
}

/// A grid of pads, from what somebody has pressed: the pad at the top left, the one to
/// its right, the one below it, and the one at the bottom right.
pub const Layout = struct {
    first: Address,
    across: Step,
    down: Step,
    columns: u8,
    rows: u8,
    pub fn at(l: *const Layout, column: usize, row: usize) ?Address {
        return (l.first.plus(l.across, @intCast(column)) orelse return null).plus(l.down, @intCast(row));
    }
};
pub const Trouble = error{ OtherKind, SamePad, NoGrid, NoRow };
pub fn gridFrom(pressed: *const [4]Address) Trouble!Layout {
    const first, const right, const below, const last = pressed.*;
    if (right.kind != first.kind or below.kind != first.kind or last.kind != first.kind) return error.OtherKind;
    var l = Layout{ .first = first, .across = .between(first, right), .down = .between(first, below), .columns = 0, .rows = 0 };
    if (l.across.none() or l.down.none() or std.meta.eql(l.across, l.down)) return error.SamePad;
    // The first answer whose rows do not run into each other.
    for (2..wide + 1) |rows| for (2..wide + 1) |columns| {
        const end = l.at(columns - 1, rows - 1) orelse continue;
        if (!std.meta.eql(end, last)) continue;
        l.columns = @intCast(columns);
        l.rows = @intCast(rows);
        if (apart(&l)) return l;
    };
    return error.NoGrid;
}
/// No two pads have the same address, and in the order of their addresses the pads of a
/// row are together, or those of a column.
fn apart(l: *const Layout) bool {
    const far = struct {
        fn f(x: Step) i32 {
            return @as(i32, @intCast(@abs(x.number))) + 1000 * @as(i32, @intCast(@abs(x.channel)));
        }
    }.f;
    const a = [2]i32{ far(l.across), l.columns };
    const b = [2]i32{ far(l.down), l.rows };
    const small, const large = if (a[0] < b[0]) .{ a, b } else .{ b, a };
    return small[0] * (small[1] - 1) < large[0];
}
/// A row of controls, from the first one and the last one.
pub const Row = struct { first: Address, step: Step, count: u8 };
pub fn rowFrom(first: Address, last: Address) Trouble!Row {
    if (first.kind != last.kind) return error.OtherKind;
    const way = Step.between(first, last);
    if (way.none()) return error.SamePad;
    if (way.channel != 0 and way.number != 0) return error.NoRow;
    const long = if (way.number != 0) way.number else way.channel;
    // On many a device a column has a number in every row of ten or sixteen.
    const by: i32 = for ([_]i32{ 16, 10, 8 }) |n| {
        if (way.number != 0 and @abs(long) > n and @rem(long, n) == 0 and @abs(long) <= n * 8) break n;
    } else 1;
    const count = @divExact(@as(i32, @intCast(@abs(long))), by) + 1;
    if (count > wide) return error.NoRow;
    const one = std.math.sign(long) * by;
    return .{ .first = first, .step = if (way.number != 0) .{ .number = one } else .{ .channel = one }, .count = @intCast(count) };
}
pub fn inRow(r: *const Row, i: usize) ?Address {
    return r.first.plus(r.step, @intCast(i));
}
/// Behind the last one and below, where the picture has room for so much.
pub fn place(m: *const Model) [2]i16 {
    const n = m.size();
    return .{ 0, @intCast(if (n[1] == 0) 0 else n[1] + 1) };
}

/// The shade that is closest to a color, as the eye sees it.
pub fn nearest(shades: []const Shade, color: u24) u7 {
    var best: u7 = 0;
    var least: i32 = std.math.maxInt(i32);
    const a = parts(color);
    for (shades) |x| {
        const b = parts(x.color);
        const mean = @divTrunc(a[0] + b[0], 2);
        const r = a[0] - b[0];
        const g = a[1] - b[1];
        const blue = a[2] - b[2];
        const far = ((512 + mean) * r * r >> 8) + 4 * g * g + ((767 - mean) * blue * blue >> 8);
        if (far >= least) continue;
        least = far;
        best = x.value;
    }
    return best;
}
pub fn parts(color: u24) [3]i32 {
    return .{ color >> 16, color >> 8 & 255, color & 255 };
}

/// How a device is written down.
const File = struct {
    symbiosis_surface: u32 = 1,
    name: []const u8,
    hears: []const u8 = "",
    tells: []const u8 = "",
    greeting: []const u8 = "",
    farewell: []const u8 = "",
    mix: []const u8 = "",
    alive: []const u8 = "",
    flat: bool = false,
    whole: bool = false,
    loose: bool = false,
    shades: []const []const u8 = &.{},
    names: []const u8 = "",
    values: []const u8 = "",
    letters: u8 = 56,
    cells: u8 = 8,
    controls: []const Entry = &.{},
    const Entry = struct { at: []const u8, job: []const u8 = "none", shape: Shape = .pad, place: [4]i16 = .{ 0, 0, 4, 4 }, lamp: ?[]const u8 = null, paint: Paint = .none, way: Way = .absolute, run: u8 = 0, span: [2]u8 = .{ 0, 127 } };
};
/// The caller frees the text.
pub fn write(m: *const Model, alloc: std.mem.Allocator) ![]u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const entries = try a.alloc(File.Entry, m.count);
    var buf: [40]u8 = undefined;
    for (entries, m.all()) |*e, *c| e.* = .{
        .at = try a.dupe(u8, c.at.write(&buf)),
        .job = try a.dupe(u8, c.job.say(&buf)),
        .shape = c.shape,
        .place = .{ c.x, c.y, c.w, c.h },
        .lamp = if (c.lamp) |l| try a.dupe(u8, l.write(&buf)) else null,
        .paint = c.paint,
        .way = c.way,
        .run = c.run,
        .span = .{ c.span[0], c.span[1] },
    };
    const shades = try a.alloc([]const u8, m.shade_count);
    for (shades, m.colorsOf()) |*x, s| x.* = try std.fmt.allocPrint(a, "{d} {x:0>6}", .{ s.value, s.color });
    const f = File{ .name = m.name.text(), .hears = m.hears.text(), .tells = m.tells.text(), .greeting = m.greeting.text(), .farewell = m.farewell.text(), .mix = m.mix.text(), .alive = m.alive.text(), .flat = m.flat, .whole = m.whole, .loose = m.loose, .shades = shades, .names = m.lines.names.text(), .values = m.lines.values.text(), .letters = m.lines.letters, .cells = m.lines.cells, .controls = entries };
    // One line for each control, so that somebody can read it.
    var out: std.Io.Writer.Allocating = .init(alloc);
    errdefer out.deinit();
    const w = &out.writer;
    try w.writeAll("{");
    inline for (@typeInfo(File).@"struct".field_names, 0..) |field, i| {
        if (i > 0) try w.writeAll(",");
        try w.print("\n {f}: ", .{std.json.fmt(field, .{})});
        if (comptime std.mem.eql(u8, field, "controls")) {
            try w.writeAll("[");
            for (f.controls, 0..) |*e, k| {
                if (k > 0) try w.writeAll(",");
                try w.print("\n  {f}", .{std.json.fmt(e.*, .{ .emit_null_optional_fields = false })});
            }
            try w.writeAll("\n ]");
        } else try w.print("{f}", .{std.json.fmt(@field(f, field), .{})});
    }
    try w.writeAll("\n}\n");
    return out.toOwnedSlice();
}
/// Leaves out what this version does not know. The name is there at least.
pub fn read(m: *Model, alloc: std.mem.Allocator, said: []const u8) !void {
    const parsed = std.json.parseFromSlice(File, alloc, said, .{ .ignore_unknown_fields = true }) catch return error.NoSurface;
    defer parsed.deinit();
    const f = &parsed.value;
    if (f.symbiosis_surface == 0) return error.NoSurface;
    m.* = .{ .name = .from(f.name), .hears = .from(f.hears), .tells = .from(f.tells), .greeting = .from(f.greeting), .farewell = .from(f.farewell), .mix = .from(f.mix), .alive = .from(f.alive), .flat = f.flat, .whole = f.whole, .loose = f.loose };
    if (m.name.len == 0) return error.NoSurface;
    m.lines = .{ .names = .from(f.names), .values = .from(f.values), .letters = std.math.clamp(f.letters, 1, 128), .cells = std.math.clamp(f.cells, 1, 32) };
    for (f.shades) |x| {
        if (m.shade_count == m.shades.len) break;
        var it = std.mem.tokenizeScalar(u8, x, ' ');
        const value = std.fmt.parseInt(u7, it.next() orelse continue, 10) catch continue;
        const color = std.fmt.parseInt(u24, it.next() orelse continue, 16) catch continue;
        m.shades[m.shade_count] = .{ .value = value, .color = color };
        m.shade_count += 1;
    }
    for (f.controls) |*e| {
        _ = m.add(.{
            .at = Address.read(e.at) orelse continue,
            .job = Job.read(e.job) orelse .none,
            .shape = e.shape,
            .x = std.math.clamp(e.place[0], 0, 400),
            .y = std.math.clamp(e.place[1], 0, 400),
            .w = @intCast(std.math.clamp(e.place[2], 1, 64)),
            .h = @intCast(std.math.clamp(e.place[3], 1, 64)),
            .lamp = if (e.lamp) |l| Address.read(l) else null,
            .paint = e.paint,
            .way = e.way,
            .run = e.run,
            .span = .{ @min(127, e.span[0]), @min(127, e.span[1]) },
        });
    }
}

const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;
test "addresses and jobs read as they are written" {
    var buf: [40]u8 = undefined;
    for ([_]struct { Address, []const u8 }{ .{ .{ .number = 60 }, "N1:60" }, .{ .{ .kind = .control, .channel = 15, .number = 0 }, "C16:0" }, .{ .{ .kind = .bend, .channel = 8 }, "B9" }, .{ .{ .kind = .pressure }, "P1" } }) |x| {
        try same(x[1], x[0].write(&buf));
        try equal(x[0], Address.read(x[1]).?);
    }
    for ([_][]const u8{ "", "N", "N1", "N0:1", "N17:1", "N1:128", "B1:3", "X1:1", "N1:" }) |x| try equal(null, Address.read(x));
    for (std.enums.values(Job.Tag)) |tag| {
        const j = Job.make(tag, 3, 1);
        try equal(j, Job.read(j.say(&buf)).?);
    }
    try same("pad 4 2", (Job{ .pad = .{ 3, 1 } }).say(&buf));
    for ([_][]const u8{ "", "pad", "pad 1", "pad 0 1", "pad 1 33", "play 1", "dance" }) |x| try equal(null, Job.read(x));
}
test "four pads tell the whole grid" {
    const N = struct {
        fn n(number: u7) Address {
            return .{ .number = number };
        }
        fn c(channel: u4, number: u7) Address {
            return .{ .channel = channel, .number = number };
        }
    };
    const n = N.n;
    // As on the newer Launchpads, on the first ones, on an APC mini and with four rows of
    // sixteen. The third one could also be sixteen wide and seven high.
    for ([_]struct { [4]Address, [2]u8, i32 }{
        .{ .{ n(81), n(82), n(71), n(18) }, .{ 8, 8 }, -10 },
        .{ .{ n(0), n(1), n(16), n(119) }, .{ 8, 8 }, 16 },
        .{ .{ n(56), n(57), n(48), n(7) }, .{ 8, 8 }, -8 },
        .{ .{ n(0), n(1), n(8), n(63) }, .{ 8, 8 }, 8 },
        .{ .{ n(54), n(55), n(70), n(117) }, .{ 16, 4 }, 16 },
        .{ .{ n(48), n(49), n(44), n(39) }, .{ 4, 4 }, -4 },
    }) |x| {
        const l = try gridFrom(&x[0]);
        try equal(x[1], .{ l.columns, l.rows });
        try equal(x[2], l.down.number);
        try equal(x[0][3], l.at(l.columns - 1, l.rows - 1).?);
    }
    // The first APC40 has a channel for each column.
    const l = try gridFrom(&.{ N.c(0, 53), N.c(1, 53), N.c(0, 54), N.c(7, 57) });
    try equal([2]u8{ 8, 5 }, .{ l.columns, l.rows });
    try equal(N.c(3, 55), l.at(3, 2).?);
    try std.testing.expectError(error.SamePad, gridFrom(&.{ n(1), n(1), n(2), n(3) }));
    try std.testing.expectError(error.NoGrid, gridFrom(&.{ n(0), n(1), n(16), n(15) }));
    try std.testing.expectError(error.OtherKind, gridFrom(&.{ n(0), n(1), .{ .kind = .control, .number = 16 }, n(119) }));
}
test "two controls tell a whole row" {
    const cc = struct {
        fn f(channel: u4, number: u7) Address {
            return .{ .kind = .control, .channel = channel, .number = number };
        }
    }.f;
    const faders = try rowFrom(cc(0, 48), cc(0, 56));
    try equal(9, faders.count);
    try equal(cc(0, 50), inRow(&faders, 2).?);
    // From the top down, one for each row of ten.
    const side = try rowFrom(cc(0, 89), cc(0, 19));
    try equal(8, side.count);
    try equal(cc(0, 79), inRow(&side, 1).?);
    const motors = try rowFrom(.{ .kind = .bend }, .{ .kind = .bend, .channel = 7 });
    try equal(8, motors.count);
    try equal(Address{ .kind = .bend, .channel = 6 }, inRow(&motors, 6).?);
    try std.testing.expectError(error.NoRow, rowFrom(cc(0, 1), cc(0, 100)));
    try std.testing.expectError(error.NoRow, rowFrom(cc(0, 1), cc(1, 2)));
    try std.testing.expectError(error.SamePad, rowFrom(cc(0, 1), cc(0, 1)));
}
test "the names of ports tell devices apart" {
    const x = "LPX DAW|Launchpad X !MIDI";
    try std.testing.expect(fits(x, "Launchpad X LPX DAW Out"));
    try std.testing.expect(!fits(x, "Launchpad X LPX MIDI Out"));
    try std.testing.expect(fits(x, "launchpad x"));
    try std.testing.expect(!fits("", "Anything") and !fits("!MIDI", "Anything") and !fits(" ! ", "x"));
}
test "a device comes back from its file as it was" {
    const alloc = std.testing.allocator;
    const m = try alloc.create(Model);
    defer alloc.destroy(m);
    m.* = .{ .name = .from("My pads"), .hears = .from("Pads"), .tells = .from("Pads"), .greeting = .from("F0 01 F7"), .farewell = .from("F0 02 F7"), .mix = .from("F0 {num} {r} {g} {b} F7"), .alive = .from("A0 00 00"), .flat = true };
    m.shades[0] = .{ .value = 5, .color = 0xff0010 };
    m.shade_count = 1;
    try std.testing.expect(m.add(.{ .at = .{ .number = 36 }, .job = .{ .pad = .{ 0, 3 } }, .paint = .own, .run = 1, .x = 4, .y = 8 }));
    try std.testing.expect(m.add(.{ .at = .{ .kind = .bend, .channel = 8 }, .lamp = .{ .kind = .control, .number = 3 }, .job = .master, .shape = .fader, .paint = .value, .span = .{ 1, 11 }, .h = 12 }));
    // One message belongs to one control.
    try std.testing.expect(!m.add(.{ .at = .{ .number = 36 } }));
    const said = try m.write(alloc);
    defer alloc.free(said);
    const back = try alloc.create(Model);
    defer alloc.destroy(back);
    try back.read(alloc, said);
    const again = try back.write(alloc);
    defer alloc.free(again);
    try same(said, again);
    try equal([2]u8{ 1, 4 }, back.grid());
    try std.testing.expectEqualDeep(m.all(), back.all());
    try equal(m.shades[0], back.shades[0]);
    try std.testing.expect(back.flat and !back.whole and back.has(.master) and !back.has(.play));
    // Nonsense in a file does no harm.
    try back.read(alloc, "{\"name\":\"x\",\"shades\":[\"\",\"200 ffffff\",\"1 zz\"],\"controls\":[{\"at\":\"Q\"},{\"at\":\"N1:1\",\"job\":\"sing\",\"place\":[-5,9999,0,900],\"span\":[200,1]}]}");
    try equal(1, back.count);
    try equal(Control{ .at = .{ .number = 1 }, .y = 400, .w = 1, .h = 64, .span = .{ 127, 1 } }, back.controls[0]);
    for ([_][]const u8{ "", "[]", "{}", "{\"name\":\"\"}", "{\"symbiosis_surface\":0,\"name\":\"x\"}" }) |x| try std.testing.expectError(error.NoSurface, back.read(alloc, x));
}
test "the closest color is found, also on a device that has few" {
    const few = [_]Shade{ .{ .value = 0, .color = 0 }, .{ .value = 1, .color = 0x00ff00 }, .{ .value = 3, .color = 0xff0000 }, .{ .value = 5, .color = 0xffff00 } };
    try equal(1, nearest(&few, 0x20c020));
    try equal(3, nearest(&few, 0xff5d73));
    try equal(5, nearest(&few, 0xffd23f));
    try equal(0, nearest(&few, 0x101010));
}
