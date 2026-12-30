//! A plug-in for the tests, in all three formats. What it does is simple and
//! exact: sound comes out times GAIN, what enters at the side is added ten
//! times, a key clicks where it begins and plays an octave higher. It notices
//! when its host breaks the rules.
const std = @import("std");
const sig = @import("../signal.zig");
const common = @import("common.zig");
const Plugin = @import("../plugin.zig");
const Host = @import("clap.zig");
const clap = @import("clip").clap;
const vst = @import("vst3_abi.zig");
const Atomic = std.atomic.Value;

/// An effect with a side input, an instrument, something that only takes and
/// gives notes, an effect with one channel everywhere, and one with many ways in and
/// out. What leaves that at another output than the first is what enters at the first
/// input, a tenth as loud, two tenths and so on, and what enters at the input after
/// the side.
pub const Kind = enum { effect, instrument, player, small, wide };
/// Their channels, and what the ones after the first and the side are called. A unit
/// has no more than two channels anywhere.
pub const wide_ins = [_]u8{ 2, 2, 2, 1 };
pub const wide_outs = [_]u8{ 2, 2, 1, 4 };
const in_names = [_][:0]const u8{ "", "", "Third", "Fourth" };
const out_names = [_][:0]const u8{ "", "Drums", "Bass", "Room" };
pub const Stage = enum { none, made, active, running, gone };
pub const Note = struct { at: u64, on: bool, pitch: u8, velocity: f32 = 0, channel: i16 = 0, id: i32 = -1 };
/// What a wheel said, from 0 to 1, or from -1 for the bend.
pub const Wheel = struct { at: u64, number: u8, value: f64, pitch: ?u8 = null };
pub const words = [_][]const u8{ "One", "Two", "Three", "Four" };
pub const size = common.Size{ .w = 300, .h = 200 };

pub const Body = struct {
    expression_id: i32 = -1,
    expression_value: f64 = 0,
    expression_channel: i16 = 0,
    kind: Kind = .effect,
    format: Plugin.Format = .unit,
    stage: Stage = .none,
    /// The first rule that the host broke.
    fault: ?[]const u8 = null,
    busy: Atomic(bool) = .init(false),
    gain: f32 = 1,
    mode: f32 = 0,
    /// Something that only the half with the window knows.
    look: u8 = 0,
    /// The side input is switched on.
    side: bool = false,
    /// The same for all of them, one bit each.
    on_in: u8 = 0,
    on_out: u8 = 0,
    /// How far a cable pushes GAIN, and how often it said so.
    sway: f32 = 0,
    sways: usize = 0,
    /// The loudest that has come in during the last block. It has a setting that shows it.
    meter: f32 = 0,
    /// Wheels that it moves by itself in the next block.
    own_wheels: []const Wheel = &.{},
    /// What a unit keeps until somebody asks for its other outputs.
    more: [3][2][sig.block]f32 = undefined,
    /// It was told that it plays for a file.
    patient: bool = false,
    rate: f64 = 0,
    frames: u64 = 0,
    blocks: usize = 0,
    starts: usize = 0,
    /// How often a setting arrived.
    moves: usize = 0,
    heard: [4096]Note = undefined,
    count: usize = 0,
    wheels: [1024]Wheel = undefined,
    turns: usize = 0,
    last: u64 = 0,
    /// Where GAIN goes by itself in the next block.
    own: ?f32 = null,
    /// What it plays by itself in the next block. Times count from its start.
    plays: []const Note = &.{},
    /// It does not start any more.
    refuses: bool = false,
    change_params: bool = false,
    changed_params: bool = false,
    /// It only listens, and plays nothing an octave higher.
    mute: bool = false,
    /// Something that is not a number comes out of it.
    sick: bool = false,
    playing: bool = false,
    beat: f64 = 0,
    tempo: f64 = 0,
    calls: usize = 0,
    rings: usize = 0,
    /// The window, and how large it was made last.
    window: ?*anyopaque = null,
    shown: bool = false,
    wide: common.Size = size,
    /// Objects that somebody still holds after it is gone.
    refs: i32 = 0,
    /// Frames by which everything comes out late, and how many that will be once
    /// it starts again.
    late: u32 = 0,
    next: u32 = 0,
    line: [2][4096]f32 = @splat(@splat(0)),
    asks: *const fn (*Body, Ask) void = undefined,

    pub const Ask = union(enum) {
        /// It wants to start again, or to be called on the main thread.
        restart,
        layout,
        call,
        /// Somebody turns GAIN in the window.
        turn: f32,
        /// All settings have changed behind the host's back.
        values,
        /// The window wants to be this large.
        size: common.Size,
        /// It would like to be this late from now on.
        late: u32,
    };
    pub fn ask(b: *Body, what: Ask) void {
        b.asks(b, what);
    }
    fn wrong(b: *Body, what: []const u8) void {
        if (b.fault == null) b.fault = what;
    }
    fn want(b: *Body, fine: bool, what: []const u8) void {
        if (!fine) b.wrong(what);
    }
    fn go(b: *Body, from: Stage, to: Stage, what: []const u8) void {
        b.want(!b.busy.swap(true, .acquire), "two calls at the same time");
        defer b.busy.store(false, .release);
        b.want(b.stage == from, what);
        b.stage = to;
        if (from != .made or to != .active) return;
        b.starts += 1;
        b.late = b.next;
        b.line = @splat(@splat(0));
    }
    /// Only something that is active knows how late it is.
    fn lag(b: *Body) u32 {
        b.want(b.stage == .active or b.stage == .running, "asked too early how late it is");
        return b.late;
    }
    fn begin(b: *Body, n: usize) void {
        b.want(!b.busy.swap(true, .acquire), "two calls at the same time");
        b.want(b.stage == .running, "a block before it was started");
        b.want(n > 0 and n <= sig.block, "a block of a strange length");
        b.last = b.frames;
    }
    fn song(b: *Body, playing: bool, beat: f64, tempo: f64) void {
        b.playing = playing;
        b.beat = beat;
        b.tempo = tempo;
    }
    fn turn(b: *Body, gain: bool, v: f64) void {
        b.want(v >= 0 and v <= @as(f64, if (gain) 2 else 3), "a setting beyond its end");
        (if (gain) &b.gain else &b.mode).* = @floatCast(v);
        b.moves += 1;
    }
    fn note(b: *Body, n: usize, offset: usize, on: bool, pitch: i32, velocity: f64, channel: i16, id: i32) void {
        const at = b.frames + offset;
        b.want(offset < n, "a note after the end of its block");
        b.want(at >= b.last, "notes out of order");
        b.want(pitch >= 0 and pitch < 128, "a strange pitch");
        b.want(!on or velocity > 0 and velocity <= 1, "a strange velocity");
        b.last = at;
        if (b.count == b.heard.len) return;
        b.heard[b.count] = .{ .at = at, .on = on, .pitch = @intCast(pitch), .velocity = @floatCast(velocity), .channel = channel, .id = id };
        b.count += 1;
    }
    fn wheel(b: *Body, n: usize, offset: usize, number: u8, value: f64, pitch: ?u8) void {
        const at = b.frames + offset;
        b.want(offset < n and at >= b.last, "a wheel out of order");
        b.want(value <= 1 and value >= @as(f64, if (number == 129) -1 else 0), "a wheel beyond its end");
        b.last = at;
        if (b.turns == b.wheels.len) return;
        b.wheels[b.turns] = .{ .at = at, .number = number, .value = value, .pitch = pitch };
        b.turns += 1;
    }
    fn raw(b: *Body, n: usize, offset: usize, m: [3]u8) void {
        const v = @as(f64, @floatFromInt(m[2])) / 127;
        b.want((m[0] | m[1] | m[2]) != 0 and m[1] < 128 and m[2] < 128, "strange MIDI");
        b.expression_channel = m[0] & 15;
        switch (m[0] & 0xf0) {
            0xa0 => b.wheel(n, offset, 128, v, m[1]),
            0xb0 => b.wheel(n, offset, m[1], v, null),
            0xd0 => b.wheel(n, offset, 128, @as(f64, @floatFromInt(m[1])) / 127, null),
            0xe0 => {
                const wide = @as(f64, @floatFromInt(@as(u16, m[2]) << 7 | m[1])) - 8192;
                b.wheel(n, offset, 129, if (wide < 0) wide / 8192 else wide / 8191, null);
            },
            else => b.wrong("strange MIDI"),
        }
    }
    const Sound = struct { in: []const [*]const f32 = &.{}, side: []const [*]const f32 = &.{}, out: []const [*]f32 = &.{}, other: []const [*]f32 = &.{}, more_in: []const []const [*]const f32 = &.{}, more_out: []const []const [*]f32 = &.{} };
    fn end(b: *Body, n: usize, s: Sound) void {
        for ([_][]const [*]const f32{ s.in, s.side }) |list| for (list) |x| for (x[0..n]) |v| b.want(std.math.isFinite(v), "a strange sound");
        for (s.out, 0..) |out, c| for (0..n) |i| {
            var y: f32 = 0;
            if (s.in.len > 0) y += s.in[c][i] * (b.gain + b.sway);
            if (b.side and s.side.len > 0) y += s.side[c][i] * 10;
            out[i] = y;
        };
        var k = b.count;
        while (k > 0 and b.heard[k - 1].at >= b.frames) : (k -= 1) if (b.heard[k - 1].on) for (s.out) |out| {
            out[@intCast(b.heard[k - 1].at - b.frames)] += @as(f32, @floatFromInt(b.heard[k - 1].pitch)) / 128;
        };
        for (s.out, b.line[0..s.out.len]) |out, *line| for (0..n) |i| {
            const at: usize = @intCast((b.frames + i) % line.len);
            line[at] = out[i];
            out[i] = line[(at + line.len - b.late % line.len) % line.len];
        };
        if (b.sick) for (s.out) |out| {
            out[0] = std.math.nan(f32);
            out[n - 1] = std.math.inf(f32);
        };
        // Nobody listens here, but there has to be room for it.
        for (s.other) |out| @memset(out[0..n], 9);
        b.meter = 0;
        for (s.in) |x| for (x[0..n]) |v| {
            b.meter = @min(1, @max(b.meter, @abs(v)));
        };
        for (s.more_out, 0..) |list, z| for (list, 0..) |out, c| for (0..n) |i| {
            var y = s.in[c % 2][i] * 0.1 * @as(f32, @floatFromInt(z + 1));
            if (z < s.more_in.len and s.more_in[z].len > 0) y += s.more_in[z][@min(c, s.more_in[z].len - 1)][i];
            // So that the third channel is no copy of the first.
            out[i] = if (c < 2) y else -y;
        };
        b.frames += n;
        b.blocks += 1;
        b.busy.store(false, .release);
    }
};
/// Bodies stay after their plug-ins are gone, so that a test can look at them.
var bodies: [64]Body = undefined;
var made: usize = 0;
/// How late the next ones are.
pub var preset_folder: ?clap.String = null;
pub var reject_preset = false;
/// The CLAP plug-ins do not give their state.
pub var reject_save = false;
/// How often a CLAP plug-in was asked for its state.
pub var asked: usize = 0;
pub var lateness: u32 = 0;
/// Every test begins with this, for it may be the first one of its process.
pub fn reset() !void {
    try install();
    made = 0;
    lateness = 0;
    preset_folder = null;
    reject_preset = false;
    reject_save = false;
    asked = 0;
    Clap.made = 0;
    Vst.made = 0;
    Unit.made = 0;
}
/// The body of the last plug-in, or of one before it.
pub fn body(back: usize) *Body {
    return &bodies[made - 1 - back];
}
pub fn all() []Body {
    return bodies[0..made];
}
fn take(format: Plugin.Format, kind: Kind) *Body {
    bodies[made] = .{ .kind = kind, .format = format, .next = lateness };
    made += 1;
    return &bodies[made - 1];
}
fn names(kind: Kind) [:0]const u8 {
    return switch (kind) {
        .effect => "Fake effect",
        .instrument => "Fake instrument",
        .player => "Fake player",
        .small => "Fake small",
        .wide => "Fake wide",
    };
}

/// Files would have to be installed here.
pub const clap_path = "/Library/Audio/Plug-Ins/CLAP/Symbiosis fake.clap";
pub const vst3_path = "/Library/Audio/Plug-Ins/VST3/Symbiosis fake.vst3";
/// It would load from here too, but no file may ask for that.
pub const outside = "/tmp/Symbiosis outside.vst3";
/// Makes them known, once for each process.
fn install() !void {
    if (common.Bundle.find(clap_path) != null) return;
    try common.Bundle.keep(@ptrCast(&bodies), clap_path, &Clap.bundle);
    try common.Bundle.keep(@ptrCast(&bodies), vst3_path, &Vst.factory);
    try common.Bundle.keep(@ptrCast(&bodies), outside, &Vst.factory);
    Unit.prepare();
    for (&Unit.descriptions) |*d| {
        const name = CFStringCreateWithCString(null, "Nobody: Fake", 0x08000100) orelse return error.OutOfMemory;
        defer CFRelease(name);
        _ = AudioComponentRegister(d, name, 1, &Unit.create) orelse return error.Plugin;
    }
}
/// Which formats have this kind.
pub fn exists(format: Plugin.Format, kind: Kind) bool {
    return kind != .player or format != .vst3;
}
/// Those that it stands for. A patch for Pd needs no stand-in.
pub const formats = [_]Plugin.Format{ .unit, .clap, .vst3 };
pub fn entry(format: Plugin.Format, kind: Kind) Plugin.Entry {
    return .{
        .id = switch (format) {
            .unit => .{ .unit = Unit.idOf(kind) },
            .clap => .{ .clap = .from(std.mem.span(Clap.ids[@backingInt(kind)])) },
            .vst3 => .{ .vst3 = Vst.idOf(kind) },
            .pd => unreachable,
        },
        .sort = switch (kind) {
            .effect, .small, .wide => .effect,
            .instrument => .instrument,
            .player => .player,
        },
        .maker = .from("Nobody"),
        .name = .from(names(kind)),
        .path = switch (format) {
            .unit => "",
            .clap => clap_path,
            .vst3 => vst3_path,
            .pd => unreachable,
        },
    };
}

/// As a message of MIDI.
fn bytesOf(w: *const Wheel) [3]u8 {
    const v: u8 = @intFromFloat(@round(@abs(w.value) * 127));
    if (w.pitch) |p| return .{ 0xa0, p, v };
    if (w.number == 128) return .{ 0xd0, v, 0 };
    if (w.number != 129) return .{ 0xb0, w.number, v };
    const wide: u16 = @intFromFloat(@round(8192 + w.value * 8191));
    return .{ 0xe0, @intCast(wide & 127), @intCast(wide >> 7) };
}

const Clap = struct {
    plugin: clap.Plugin,
    host: *const clap.Host,
    body: *Body,
    threads: ?*const Host.Threads = null,
    time: i64 = 0,
    timer: u32 = 99,
    created: bool = false,

    var objects: [64]Clap = undefined;
    var made: usize = 0;
    const ids = [_][*:0]const u8{ "fake.effect", "fake.instrument", "fake.player", "fake.small", "fake.wide" };
    const catalog = @import("discovery.zig");
    const bundle = clap.Entry{ .init = undefined, .deinit = undefined, .get_factory = &factoryFor };
    fn factoryFor(name: clap.String) callconv(.c) ?*const anyopaque {
        if (std.mem.orderZ(u8, name, "clap.plugin-factory") == .eq) return &factory;
        if (std.mem.orderZ(u8, name, "clap.preset-discovery-factory/2") == .eq) return &banks;
        return null;
    }
    const factory = clap.Factory{ .count = &count, .descriptor = &descriptor, .create = &create };
    const descriptors = blk: {
        const features = [_][*]const ?clap.String{
            &[_:null]?clap.String{ "audio-effect", "stereo" },
            &[_:null]?clap.String{ "instrument", "note-effect" },
            &[_:null]?clap.String{ "note-effect", "stereo" },
            &[_:null]?clap.String{"audio-effect"},
            &[_:null]?clap.String{ "audio-effect", "mixing" },
        };
        var d: [ids.len]clap.Descriptor = undefined;
        for (&d, ids, features, std.enums.values(Kind)) |*x, id, f, kind| x.* = .{ .id = id, .name = names(kind), .vendor = "Nobody", .version = "1", .description = "", .features = f };
        const done = d;
        break :blk done;
    };
    fn count(_: *const clap.Factory) callconv(.c) u32 {
        return ids.len;
    }
    fn descriptor(_: *const clap.Factory, i: u32) callconv(.c) ?*const clap.Descriptor {
        return if (i < ids.len) &descriptors[i] else null;
    }
    fn create(_: *const clap.Factory, host: *const clap.Host, id: clap.String) callconv(.c) ?*const clap.Plugin {
        for (ids, &descriptors, std.enums.values(Kind)) |name, *d, kind| if (std.mem.orderZ(u8, name, id) == .eq) {
            const c = &objects[Clap.made];
            Clap.made += 1;
            c.* = .{ .host = host, .body = take(.clap, kind), .plugin = .{
                .desc = d,
                .data = c,
                .init = &init,
                .destroy = &destroy,
                .activate = &activate,
                .deactivate = &deactivate,
                .start_processing = &start,
                .stop_processing = &stop,
                .reset = &nothing,
                .process = &process,
                .get_extension = &extension,
                .on_main_thread = &called,
            } };
            c.body.asks = &ask;
            return &c.plugin;
        };
        return null;
    }
    fn of(p: *const clap.Plugin) *Clap {
        return @ptrCast(@alignCast(p.data));
    }
    fn ask(b: *Body, what: Body.Ask) void {
        for (objects[0..Clap.made]) |*c| if (c.body == b) switch (what) {
            .restart => c.host.request_restart(c.host),
            .layout => {
                b.change_params = true;
                c.host.request_restart(c.host);
            },
            .call => c.host.request_callback(c.host),
            .turn => |v| b.own = v,
            .late => |v| {
                b.next = v;
                c.host.request_restart(c.host);
            },
            .values => @as(*const clap.HostParams, @ptrCast(@alignCast(c.host.get_extension(c.host, "clap.params").?))).rescan(c.host, 1),
            .size => |x| b.want(@as(*const clap.HostGui, @ptrCast(@alignCast(c.host.get_extension(c.host, "clap.gui").?))).request_resize(c.host, @intFromFloat(x.w), @intFromFloat(x.h)), "no other size"),
        };
    }
    /// The host has to say which thread this is, and keep to it.
    fn onAudio(c: *Clap, yes: bool) void {
        const t = c.threads orelse return c.body.wrong("the host knows no threads");
        c.body.want(t.is_audio(c.host) == yes and t.is_main(c.host) != yes, "a call on the wrong thread");
    }
    fn init(p: *const clap.Plugin) callconv(.c) bool {
        const c = of(p);
        c.threads = @ptrCast(@alignCast(c.host.get_extension(c.host, "clap.thread-check")));
        c.onAudio(false);
        c.body.want(std.mem.orderZ(u8, c.host.name, "Symbiosis") == .eq, "a strange host");
        c.body.want(c.host.get_extension(c.host, "clap.nonsense") == null, "the host knows nonsense");
        const timers: *const Host.HostTimers = @ptrCast(@alignCast(c.host.get_extension(c.host, "clap.timer-support") orelse return false));
        c.body.want(timers.register(c.host, 5, &c.timer), "no timer");
        c.body.go(.none, .made, "started twice");
        return true;
    }
    fn destroy(p: *const clap.Plugin) callconv(.c) void {
        const c = of(p);
        c.onAudio(false);
        c.body.want(c.body.window == null, "gone while its window is open");
        c.body.go(.made, .gone, "gone while it was active");
    }
    fn activate(p: *const clap.Plugin, rate: f64, least: u32, most: u32) callconv(.c) bool {
        const c = of(p);
        c.onAudio(false);
        c.body.want(least >= 1 and most == sig.block, "strange block lengths");
        if (c.body.refuses) return false;
        c.body.rate = rate;
        // It may say so at this time, and at no other.
        const news: *const Host.HostLatency = @ptrCast(@alignCast(c.host.get_extension(c.host, "clap.latency") orelse return false));
        if (c.body.next != c.body.late) news.changed(c.host);
        c.body.go(.made, .active, "activated twice");
        return true;
    }
    fn deactivate(p: *const clap.Plugin) callconv(.c) void {
        of(p).onAudio(false);
        const c = of(p);
        c.body.go(.active, .made, "deactivated while it ran");
        if (c.body.change_params) {
            c.body.change_params = false;
            c.body.changed_params = true;
            const params: *const clap.HostParams = @ptrCast(@alignCast(c.host.get_extension(c.host, "clap.params").?));
            params.rescan(c.host, 8);
        }
    }
    fn start(p: *const clap.Plugin) callconv(.c) bool {
        of(p).onAudio(true);
        of(p).body.go(.active, .running, "ran before it was active");
        return true;
    }
    fn stop(p: *const clap.Plugin) callconv(.c) void {
        of(p).onAudio(true);
        of(p).body.go(.running, .active, "stopped before it ran");
    }
    fn nothing(_: *const clap.Plugin) callconv(.c) void {}
    fn called(p: *const clap.Plugin) callconv(.c) void {
        of(p).onAudio(false);
        of(p).body.calls += 1;
    }
    fn channels(list: []const Host.Audio, i: usize) []const [*]f32 {
        return @ptrCast(list[i].data[0..list[i].channels]);
    }
    fn process(p: *const clap.Plugin, x: *const clap.Process) callconv(.c) i32 {
        const c = of(p);
        const b = c.body;
        const n: usize = x.frames_count;
        b.begin(n);
        c.onAudio(true);
        b.want(x.steady_time == c.time, "time does not go on");
        c.time += @intCast(n);
        const t = x.transport.?;
        b.want(t.header.size == @sizeOf(clap.Transport) and t.header.kind == 9 and t.numerator == 4, "a strange transport");
        b.song(t.flags & clap.Transport.playing != 0, @as(f64, @floatFromInt(t.beats)) / clap.Transport.factor, t.tempo);
        b.want(t.bar_start <= t.beats and t.beats - t.bar_start < 4 * clap.Transport.factor, "a strange bar");
        var last: u32 = 0;
        for (0..x.in_events.size(x.in_events)) |i| {
            const h = x.in_events.get(x.in_events, @intCast(i)).?;
            b.want(h.time >= last and h.time < n and h.space == 0, "events out of order");
            last = h.time;
            switch (h.kind) {
                5 => {
                    const v: *const clap.ParamValue = @alignCast(@fieldParentPtr("header", h));
                    b.want(h.size == @sizeOf(clap.ParamValue) and v.id == 10 and v.cookie == gainCookie(b) or v.id == 11 and v.cookie == null, "a strange setting");
                    b.turn(v.id == 10, v.value);
                },
                6 => {
                    const v: *const clap.ParamValue = @alignCast(@fieldParentPtr("header", h));
                    b.want(b.kind == .wide and h.size == @sizeOf(clap.ParamValue) and v.id == 10 and v.cookie == gainCookie(b), "it cannot be pushed");
                    b.want(b.gain + v.value > -0.0001 and b.gain + v.value < 2.0001, "pushed beyond its end");
                    b.sway = @floatCast(v.value);
                    b.sways += 1;
                },
                0, 1 => {
                    const k: *const clap.Note = @alignCast(@fieldParentPtr("header", h));
                    b.want(b.kind != .small and k.port == 0, "a note for somebody who only knows MIDI");
                    b.note(n, h.time, h.kind == 0, k.key, k.velocity, k.channel, k.id);
                    if (!b.mute and k.id >= 0) {
                        var result = k.*;
                        result.key += 12;
                        _ = x.out_events.push(x.out_events, &result.header);
                    } else if (!b.mute) c.play(x, h.time, h.kind == 0, k.key + 12, k.velocity);
                },
                10 => {
                    const m: *const clap.Midi = @alignCast(@fieldParentPtr("header", h));
                    const on = m.data[0] & 0xf0 == 0x90;
                    b.want(b.kind != .player, "MIDI for somebody who does not know it");
                    if (!on and m.data[0] & 0xf0 != 0x80) {
                        b.raw(n, h.time, m.data);
                        continue;
                    }
                    b.want(b.kind == .small, "MIDI for somebody who knows more");
                    b.note(n, h.time, on, m.data[1], @as(f64, @floatFromInt(m.data[2])) / 127, m.data[0] & 15, -1);
                    if (!b.mute) _ = x.out_events.push(x.out_events, &(clap.Midi{ .header = .{ .size = @sizeOf(clap.Midi), .kind = 10, .time = h.time }, .data = .{ m.data[0], m.data[1] + 12, m.data[2] } }).header);
                },
                4 => {
                    const e: *const Host.Expression = @alignCast(@fieldParentPtr("header", h));
                    if (e.id >= 0) {
                        b.want(e.channel >= 0 and e.channel < 16 and e.port == 0 and e.what >= 2 and e.what <= 6, "invalid member expression");
                        b.expression_id = e.id;
                        b.expression_value = e.value;
                        b.expression_channel = e.channel;
                        continue;
                    }
                    b.want(b.kind == .player and h.size == 40 and e.id == -1 and e.port == 0 and e.channel == 0, "a strange expression");
                    const number: u8 = switch (e.what) {
                        2 => 129,
                        3 => 1,
                        6 => 128,
                        else => 0,
                    };
                    b.wheel(n, h.time, number, if (e.what == 2) e.value / 2 else e.value, if (e.key < 0) null else @intCast(e.key));
                },
                else => b.wrong("a strange event"),
            }
        }
        for (b.plays) |k| c.play(x, @intCast(k.at), k.on, k.pitch, k.velocity);
        for (b.own_wheels) |w| if (w.pitch) |pitch| {
            _ = x.out_events.push(x.out_events, &(Host.Expression{ .header = .{ .size = @sizeOf(Host.Expression), .kind = 4, .time = @intCast(w.at) }, .what = 6, .key = pitch, .value = w.value }).header);
        } else {
            _ = x.out_events.push(x.out_events, &(clap.Midi{ .header = .{ .size = @sizeOf(clap.Midi), .kind = 10, .time = @intCast(w.at) }, .data = bytesOf(&w) }).header);
        };
        b.own_wheels = &.{};
        b.plays = &.{};
        if (b.own) |v| {
            b.gain = v;
            _ = x.out_events.push(x.out_events, &(clap.ParamValue{ .id = 10, .value = v }).header);
            // These are for one key only, or for nobody.
            _ = x.out_events.push(x.out_events, &(clap.ParamValue{ .id = 10, .key = 60, .value = 0 }).header);
            _ = x.out_events.push(x.out_events, &(clap.ParamValue{ .id = 10, .note_id = 3, .value = 0 }).header);
            _ = x.out_events.push(x.out_events, &(clap.ParamValue{ .id = 99, .value = 0 }).header);
        }
        b.own = null;
        const in: []const Host.Audio = if (x.audio_inputs) |q| @as([*]const Host.Audio, @ptrCast(@alignCast(q)))[0..x.audio_inputs_count] else &.{};
        const out: []const Host.Audio = if (x.audio_outputs) |q| @as([*]const Host.Audio, @ptrCast(@alignCast(q)))[0..x.audio_outputs_count] else &.{};
        b.want(in.len == Clap.ports(b.kind, true) and out.len == Clap.ports(b.kind, false), "strange ports");
        // The main ports of the effect are not the first ones.
        const k: usize = if (b.kind == .effect) 1 else 0;
        b.side = b.kind == .effect or b.kind == .small;
        b.end(n, .{
            .in = if (in.len > 0) @ptrCast(channels(in, k)) else &.{},
            .side = if (in.len > 1) @ptrCast(channels(in, 1 - k)) else &.{},
            .out = if (out.len > 0) channels(out, k) else &.{},
            .other = if (b.kind == .effect) channels(out, 1 - k) else &.{},
            .more_in = if (b.kind == .wide) &.{ @ptrCast(channels(in, 2)), @ptrCast(channels(in, 3)) } else &.{},
            .more_out = if (b.kind == .wide) &.{ channels(out, 1), channels(out, 2), channels(out, 3) } else &.{},
        });
        if (b.kind == .wide) _ = x.out_events.push(x.out_events, &(clap.ParamValue{ .id = 13, .value = b.meter * 3 }).header);
        return 1;
    }
    fn play(c: *Clap, x: *const clap.Process, at: u32, on: bool, pitch: i16, velocity: f64) void {
        c.body.want(x.out_events.push(x.out_events, &(clap.Note{ .header = .{ .size = @sizeOf(clap.Note), .kind = if (on) 0 else 1, .time = at }, .key = pitch, .velocity = velocity }).header), "no room for a note");
    }
    fn ports(kind: Kind, input: bool) u32 {
        return switch (kind) {
            .effect => 2,
            .small => if (input) 2 else 1,
            .wide => 4,
            .instrument => if (input) 0 else 1,
            .player => 0,
        };
    }
    const for_params = clap.Params{ .count = &paramCount, .get_info = &paramInfo, .get_value = &paramValue, .value_to_text = &paramText, .text_to_value = undefined, .flush = undefined };
    const for_state = clap.State{ .save = &save, .load = &load };
    const for_ports = Host.Ports{ .count = &portCount, .get = &portInfo };
    const for_notes = clap.NotePorts{ .count = &noteCount, .get = &noteInfo };
    const for_timers = Host.Timers{ .ring = &ring };
    const for_latency = Host.Latency{ .get = &getLatency };
    const for_render = Host.Render{ .hurries = &hurries, .set = &wait };
    const for_gui = clap.Gui{ .is_api_supported = &guiKnows, .get_preferred_api = undefined, .create = &guiCreate, .destroy = &guiDestroy, .set_scale = undefined, .get_size = &guiSize, .can_resize = &guiStretches, .get_resize_hints = undefined, .adjust_size = &guiAdjust, .set_size = &guiSet, .set_parent = &guiParent, .set_transient = undefined, .suggest_title = undefined, .show = &guiShow, .hide = &guiHide };
    const banks = catalog.Factory{ .count = &bankCount, .descriptor = &bankDescriptor, .create = &bankCreate };
    const bank = catalog.Descriptor{ .id = "fake.presets", .name = "Test bank" };
    var provider: catalog.Provider = undefined;
    fn bankCount(_: *const catalog.Factory) callconv(.c) u32 {
        return 1;
    }
    fn bankDescriptor(_: *const catalog.Factory, _: u32) callconv(.c) ?*const catalog.Descriptor {
        return &bank;
    }
    fn bankCreate(_: *const catalog.Factory, index: *const catalog.Indexer, _: clap.String) callconv(.c) ?*const catalog.Provider {
        provider = .{ .desc = &bank, .data = @constCast(index), .init = &bankInit, .destroy = &bankDestroy, .metadata = &metadata, .extension = undefined };
        return &provider;
    }
    fn bankInit(p: *const catalog.Provider) callconv(.c) bool {
        const index: *const catalog.Indexer = @ptrCast(@alignCast(p.data.?));
        if (preset_folder) |path| {
            _ = index.filetype(index, &.{ .name = "Bank", .ext = "fakebank" });
            _ = index.location(index, &.{ .name = "On disk", .kind = 0, .path = path });
        }
        return index.location(index, &.{ .name = "Built in", .kind = 1 });
    }
    fn bankDestroy(_: *const catalog.Provider) callconv(.c) void {}
    fn metadata(_: *const catalog.Provider, kind: u32, path: ?clap.String, r: *const catalog.Receiver) callconv(.c) bool {
        if (kind == 0) {
            if (path == null or !r.begin(r, null, null)) return false;
            r.identify(r, &.{ .format = "clap", .id = ids[4] });
            return true;
        }
        if (!r.begin(r, "Wrong plugin", "wrong")) return false;
        r.identify(r, &.{ .format = "clap", .id = ids[0] });
        if (!r.begin(r, "Soft", "key-first")) return false;
        r.identify(r, &.{ .format = "clap", .id = ids[4] });
        if (!r.begin(r, "Loud", "key-second")) return false;
        r.identify(r, &.{ .format = "clap", .id = ids[4] });
        return true;
    }
    const for_presets = catalog.Loader{ .load = &loadPreset };
    fn loadPreset(p: *const clap.Plugin, kind: u32, path: ?clap.String, key: ?clap.String) callconv(.c) bool {
        const c = of(p);
        c.onAudio(false);
        c.body.gain = 0;
        if (reject_preset) return false;
        if (kind == 0 and path != null and key == null) {
            c.body.gain = 1.25;
            return true;
        }
        if (kind != 1 or path != null or key == null) return false;
        c.body.gain = if (std.mem.orderZ(u8, key.?, "key-first") == .eq) 0.5 else if (std.mem.orderZ(u8, key.?, "key-second") == .eq) 2 else return false;
        return true;
    }
    fn extension(p: *const clap.Plugin, name: clap.String) callconv(.c) ?*const anyopaque {
        const b = of(p).body;
        if (b.kind == .wide and std.mem.orderZ(u8, name, "clap.preset-load/2") == .eq) return &for_presets;
        const list = .{ .{ "clap.params", &for_params }, .{ "clap.state", &for_state }, .{ "clap.audio-ports", &for_ports }, .{ "clap.note-ports", &for_notes }, .{ "clap.timer-support", &for_timers }, .{ "clap.latency", &for_latency }, .{ "clap.render", &for_render }, .{ "clap.gui", &for_gui } };
        inline for (list) |e| if (std.mem.eql(u8, std.mem.span(name), e[0])) return if (b.kind == .player and comptime std.mem.eql(u8, e[0], "clap.audio-ports")) null else e[1];
        return null;
    }
    fn hurries(_: *const clap.Plugin) callconv(.c) bool {
        return false;
    }
    fn wait(p: *const clap.Plugin, mode: i32) callconv(.c) bool {
        const b = of(p).body;
        b.want(b.stage == .made and mode == 1, "a strange way to render");
        b.patient = mode == 1;
        return true;
    }
    fn getLatency(p: *const clap.Plugin) callconv(.c) u32 {
        of(p).onAudio(false);
        return of(p).body.lag();
    }
    fn portCount(p: *const clap.Plugin, input: bool) callconv(.c) u32 {
        return Clap.ports(of(p).body.kind, input);
    }
    fn portInfo(p: *const clap.Plugin, i: u32, input: bool, out: *Host.Port) callconv(.c) bool {
        const kind = of(p).body.kind;
        const main_one = i == @intFromBool(kind == .effect);
        if (i >= Clap.ports(kind, input)) return false;
        out.* = .{ .id = i, .flags = @intFromBool(main_one and kind == .effect), .channels = if (kind == .small or !input and !main_one) 1 else 2 };
        if (kind == .wide) {
            out.flags = @intFromBool(i == 0);
            out.channels = (if (input) &wide_ins else &wide_outs)[i];
            const name = (if (input) &in_names else &out_names)[i];
            @memcpy(out.name[0..name.len], name);
        }
        return true;
    }
    fn noteCount(p: *const clap.Plugin, input: bool) callconv(.c) u32 {
        return @intFromBool(of(p).body.kind != .effect and of(p).body.kind != .wide and (input or of(p).body.kind != .small));
    }
    fn noteInfo(p: *const clap.Plugin, _: u32, _: bool, out: *clap.PortInfo) callconv(.c) bool {
        const dialects: u32 = switch (of(p).body.kind) {
            .small => 2,
            .player => 1,
            else => 3,
        };
        out.* = .{ .id = 0, .supported = dialects, .preferred = dialects };
        return true;
    }
    fn gainCookie(b: *Body) *anyopaque {
        return if (b.changed_params) &b.changed_params else &b.gain;
    }
    fn paramCount(p: *const clap.Plugin) callconv(.c) u32 {
        return if (of(p).body.changed_params) 2 else 5;
    }
    fn paramInfo(p: *const clap.Plugin, slot: u32, out: *clap.ParamInfo) callconv(.c) bool {
        const b = of(p).body;
        const i = if (b.changed_params) 2 - slot else slot;
        const automatic = 1 << 5;
        const flags = [_]u32{ automatic | 1 << 2, automatic | @as(u32, if (b.kind == .wide) 1 << 10 else 0), 1 << 3 | automatic, automatic | 1, 0 };
        const ids_ = [_]u32{ 12, 10, 13, 11, 14 };
        out.* = .{ .id = ids_[i], .flags = flags[i], .cookie = if (i == 1) gainCookie(b) else null, .max = if (i == 1) 2 else 3, .default = 0 };
        const name = ([_][]const u8{ "Hidden", "Gain", "Meter", "Mode", "Fixed" })[i];
        @memcpy(out.name[0..name.len], name);
        return true;
    }
    fn paramValue(p: *const clap.Plugin, id: u32, out: *f64) callconv(.c) bool {
        const b = of(p).body;
        out.* = if (id == 10) b.gain else if (id == 11) b.mode else if (id == 13) b.meter * 3 else return false;
        return true;
    }
    fn paramText(_: *const clap.Plugin, id: u32, v: f64, out: [*]u8, room: u32) callconv(.c) bool {
        _ = tell(out[0..room], id == 11, v) orelse return false;
        return true;
    }
    fn save(p: *const clap.Plugin, to: *const clap.OutStream) callconv(.c) bool {
        asked += 1;
        const c = of(p);
        c.onAudio(false);
        if (reject_save) return false;
        const v = [_]f32{ c.body.gain, c.body.mode };
        for ([_][]const u8{ "FAKE", std.mem.asBytes(&v) }) |part| if (to.write(to, part.ptr, part.len) != part.len) return false;
        return true;
    }
    fn load(p: *const clap.Plugin, from: *const clap.InStream) callconv(.c) bool {
        const c = of(p);
        c.onAudio(false);
        var got: [12]u8 = undefined;
        var n: usize = 0;
        // Bit by bit, as the format allows.
        while (n < got.len) {
            const k = from.read(from, got[n..].ptr, @min(5, got.len - n));
            if (k <= 0) return false;
            n += @intCast(k);
        }
        if (!std.mem.eql(u8, got[0..4], "FAKE")) return false;
        c.body.gain = @bitCast(got[4..8].*);
        c.body.mode = @bitCast(got[8..12].*);
        return true;
    }
    fn ring(p: *const clap.Plugin, id: u32) callconv(.c) void {
        of(p).onAudio(false);
        of(p).body.want(id == of(p).timer, "a strange timer");
        of(p).body.rings += 1;
    }
    fn guiKnows(_: *const clap.Plugin, api: ?clap.String, floats: bool) callconv(.c) bool {
        return std.mem.orderZ(u8, api.?, "cocoa") == .eq and !floats;
    }
    fn guiCreate(p: *const clap.Plugin, _: ?clap.String, _: bool) callconv(.c) bool {
        of(p).body.want(!of(p).created, "two windows");
        of(p).created = true;
        return of(p).body.kind != .small;
    }
    fn guiDestroy(p: *const clap.Plugin) callconv(.c) void {
        of(p).body.want(of(p).created and !of(p).body.shown, "a window that was not hidden");
        of(p).created = false;
        of(p).body.window = null;
    }
    fn guiSize(p: *const clap.Plugin, w: *u32, h: *u32) callconv(.c) bool {
        w.* = @intFromFloat(of(p).body.wide.w);
        h.* = @intFromFloat(of(p).body.wide.h);
        return of(p).created;
    }
    fn guiStretches(p: *const clap.Plugin) callconv(.c) bool {
        return of(p).body.kind == .effect;
    }
    fn guiAdjust(_: *const clap.Plugin, w: *u32, h: *u32) callconv(.c) bool {
        for ([_]*u32{ w, h }) |x| x.* = x.* / 50 * 50;
        return true;
    }
    fn guiSet(p: *const clap.Plugin, w: u32, h: u32) callconv(.c) bool {
        of(p).body.want(w % 50 == 0 and h % 50 == 0, "a size that was not adjusted");
        if (w < 100 or h < 100) return false;
        of(p).body.wide = .{ .w = @floatFromInt(w), .h = @floatFromInt(h) };
        return true;
    }
    fn guiParent(p: *const clap.Plugin, w: *const clap.Window) callconv(.c) bool {
        of(p).body.want(of(p).created and std.mem.orderZ(u8, w.api, "cocoa") == .eq, "a strange window");
        of(p).body.window = w.handle;
        return true;
    }
    fn guiShow(p: *const clap.Plugin) callconv(.c) bool {
        of(p).body.want(of(p).body.window != null, "shown nowhere");
        of(p).body.shown = true;
        return true;
    }
    fn guiHide(p: *const clap.Plugin) callconv(.c) bool {
        of(p).body.shown = false;
        return true;
    }
};
/// A setting in words.
fn tell(out: []u8, mode: bool, v: f64) ?usize {
    const text = if (mode) std.fmt.bufPrintSentinel(out, "{s}", .{words[@intFromFloat(@round(v))]}, 0) catch return null else std.fmt.bufPrintSentinel(out, "{d:.2} x", .{v}, 0) catch return null;
    return text.len;
}

/// One object for both halves, or one for each of them.
const Vst = struct {
    component: vst.Object = .{ .vt = &component_table },
    processor: vst.Object = .{ .vt = &processor_table },
    controller: vst.Object = .{ .vt = &controller_table },
    point: vst.Object = .{ .vt = &point_table },
    view: vst.Object = .{ .vt = &view_table },
    map: vst.Object = .{ .vt = &map_table },
    role: enum { whole, sound, settings },
    refs: Atomic(i32) = .init(1),
    body: ?*Body = null,
    begun: bool = false,
    app: ?*vst.Object = null,
    handler: ?*vst.Object = null,
    peer: ?*vst.Object = null,
    frame: ?*vst.Object = null,
    time: i64 = 0,
    ready: bool = false,
    /// As the half with the window knows them, from 0 to 1.
    gain: f64 = 0.5,
    mode: f64 = 0,
    bend: f64 = 0.5,

    const Result = vst.Result;
    const Object = vst.Object;
    var objects: [64]Vst = undefined;
    var made: usize = 0;
    var factory = Object{ .vt = &factory_table };
    const classes = [_]struct { kind: ?Kind, name: []const u8, categories: []const u8 }{
        .{ .kind = null, .name = "Fake settings", .categories = "" },
        .{ .kind = .effect, .name = names(.effect), .categories = "Fx|Dynamics" },
        .{ .kind = .instrument, .name = names(.instrument), .categories = "Instrument|Synth" },
        .{ .kind = .small, .name = names(.small), .categories = "Fx" },
        .{ .kind = .wide, .name = names(.wide), .categories = "Fx|Mixing" },
    };
    fn cid(i: usize) vst.Id {
        var id: vst.Id = "A fake plug-in 0".*;
        id[15] += @intCast(i);
        return id;
    }
    fn idOf(kind: Kind) vst.Id {
        for (classes, 0..) |c, i| if (c.kind == kind) return cid(i);
        return @splat(0xff);
    }
    fn nothing(_: *Object) callconv(.c) u32 {
        return 1;
    }
    const factory_table = vst.table(.{ factoryQuery, nothing, nothing, factoryInfo, classCount, classInfo, create, classInfo2 });
    fn factoryQuery(o: *Object, id: *const vst.Id, out: *?*Object) callconv(.c) Result {
        out.* = if (vst.matches(id, vst.factory2) or vst.matches(id, vst.unknown)) o else null;
        return if (out.* == null) vst.unsupported else vst.ok;
    }
    fn factoryInfo(_: *Object, out: *vst.FactoryInfo) callconv(.c) Result {
        out.* = std.mem.zeroes(vst.FactoryInfo);
        @memcpy(out.vendor[0..6], "Nobody");
        return vst.ok;
    }
    fn classCount(_: *Object) callconv(.c) i32 {
        return classes.len;
    }
    fn classInfo(_: *Object, i: i32, out: *vst.ClassInfo) callconv(.c) Result {
        if (i < 0 or i >= classes.len) return vst.invalid;
        const c = &classes[@intCast(i)];
        out.* = .{ .cid = cid(@intCast(i)) };
        const category = if (c.kind == null) "Component Controller Class" else "Audio Module Class";
        @memcpy(out.category[0..category.len], category);
        @memcpy(out.name[0..c.name.len], c.name);
        return vst.ok;
    }
    fn classInfo2(o: *Object, i: i32, out: *vst.ClassInfo2) callconv(.c) Result {
        out.* = std.mem.zeroes(vst.ClassInfo2);
        if (classInfo(o, i, &out.basic) != vst.ok) return vst.invalid;
        const c = &classes[@intCast(i)];
        @memcpy(out.categories[0..c.categories.len], c.categories);
        return vst.ok;
    }
    fn create(_: *Object, id: *const vst.Id, iid: *const vst.Id, out: *?*Object) callconv(.c) Result {
        for (classes, 0..) |c, i| if (std.mem.eql(u8, id, &cid(i))) {
            const v = &objects[Vst.made];
            Vst.made += 1;
            v.* = .{ .role = if (c.kind == null) .settings else if (c.kind == .instrument) .sound else .whole };
            if (c.kind) |k| {
                v.body = take(.vst3, k);
                v.body.?.asks = &ask;
                v.body.?.refs = 1;
            }
            out.* = v.find(iid);
            return if (out.* == null) vst.unsupported else vst.ok;
        };
        return vst.invalid;
    }
    fn find(v: *Vst, id: *const vst.Id) ?*Object {
        const plays = v.role != .settings;
        const sets = v.role != .sound;
        if (plays and (vst.matches(id, vst.component) or vst.matches(id, vst.unknown))) return &v.component;
        if (plays and vst.matches(id, vst.processor)) return &v.processor;
        if (sets and (vst.matches(id, vst.controller) or vst.matches(id, vst.unknown))) return &v.controller;
        if (v.role != .whole and vst.matches(id, vst.connection)) return &v.point;
        if (sets and v.body != null and v.body.?.kind == .instrument and vst.matches(id, vst.mapping)) return &v.map;
        return null;
    }
    const map_table = blk: {
        const F = Face("map");
        break :blk vst.table(.{ F.query, F.keep, F.drop, assigned });
    };
    /// The bend has a setting that nobody sees, and the first wheel turns MODE.
    fn assigned(_: *Object, bus: i32, channel: i16, number: i16, out: *u32) callconv(.c) Result {
        if (bus != 0 or channel != 0) return vst.no;
        out.* = switch (number) {
            1 => 101,
            129 => 102,
            else => return vst.no,
        };
        return vst.ok;
    }
    /// The half with the settings of a body.
    fn half(b: *Body) *Vst {
        for (objects[0..Vst.made]) |*v| if (v.body == b and v.role != .sound) return v;
        unreachable;
    }
    fn ask(b: *Body, what: Body.Ask) void {
        const v = half(b);
        const h = v.handler.?;
        switch (what) {
            .layout => _ = h.call(6, fn (*Object, i32) callconv(.c) Result)(h, 1 << 1),
            .restart => _ = h.call(6, fn (*Object, i32) callconv(.c) Result)(h, 1 << 3),
            .call => {},
            .late => |x| {
                b.next = x;
                _ = h.call(6, fn (*Object, i32) callconv(.c) Result)(h, 1 << 3);
            },
            .turn => |x| {
                v.gain = x / 2;
                _ = h.call(3, fn (*Object, u32) callconv(.c) Result)(h, 100);
                b.want(h.call(4, fn (*Object, u32, f64) callconv(.c) Result)(h, 100, v.gain) == vst.ok, "the host does not hear the window");
                _ = h.call(5, fn (*Object, u32) callconv(.c) Result)(h, 100);
            },
            .values => {
                v.gain = b.gain / 2;
                v.mode = b.mode / 3;
                _ = h.call(6, fn (*Object, i32) callconv(.c) Result)(h, 1 << 2);
            },
            .size => |x| {
                var r = vst.Rect{ .right = @intFromFloat(x.w), .bottom = @intFromFloat(x.h) };
                const f = v.frame.?;
                b.want(f.call(3, fn (*Object, *Object, *vst.Rect) callconv(.c) Result)(f, &v.view, &r) == vst.ok, "no other size");
            },
        }
    }
    fn Face(comptime field: []const u8) type {
        return struct {
            fn of(o: *Object) *Vst {
                return @alignCast(@fieldParentPtr(field, o));
            }
            fn query(o: *Object, id: *const vst.Id, out: *?*Object) callconv(.c) Result {
                const v = of(o);
                out.* = v.find(id);
                if (out.* == null) return vst.unsupported;
                _ = keep(o);
                return vst.ok;
            }
            fn keep(o: *Object) callconv(.c) u32 {
                const v = of(o);
                if (v.role != .settings) v.body.?.refs += 1;
                return @intCast(v.refs.fetchAdd(1, .monotonic) + 1);
            }
            fn drop(o: *Object) callconv(.c) u32 {
                const v = of(o);
                if (v.role != .settings) v.body.?.refs -= 1;
                const left = v.refs.fetchSub(1, .monotonic) - 1;
                if (left < 0) (v.body orelse return 0).wrong("released once too often");
                if (left == 0) if (v.body) |b| b.want(!v.begun and v.peer == null and v.handler == null, "gone without an end");
                return @intCast(@max(0, left));
            }
            fn begin(o: *Object, app: ?*Object) callconv(.c) Result {
                const v = of(o);
                if (v.begun) (v.body orelse return vst.no).wrong("begun twice");
                v.begun = true;
                v.app = app;
                var name: vst.Wide = @splat(0);
                const a = app orelse return vst.no;
                _ = a.call(3, fn (*Object, *vst.Wide) callconv(.c) Result)(a, &name);
                if (v.role != .settings) {
                    v.body.?.want(name[0] == 'S' and name[8] == 's' and name[9] == 0, "a strange host");
                    v.body.?.go(.none, .made, "started twice");
                }
                return vst.ok;
            }
            fn finish(o: *Object) callconv(.c) Result {
                const v = of(o);
                if (v.body) |b| b.want(v.begun, "ended twice");
                v.begun = false;
                if (v.role != .settings) v.body.?.go(.made, .gone, "gone while it was active");
                return vst.ok;
            }
        };
    }
    const component_table = blk: {
        const F = Face("component");
        break :blk vst.table(.{ F.query, F.keep, F.drop, F.begin, F.finish, otherHalf, setMode, busCount, busInfo, routing, activateBus, activate, loadSound, saveSound });
    };
    fn otherHalf(o: *Object, out: *vst.Id) callconv(.c) Result {
        if (Face("component").of(o).role == .whole) return vst.no;
        out.* = cid(0);
        return vst.ok;
    }
    fn setMode(_: *Object, _: i32) callconv(.c) Result {
        return vst.no;
    }
    fn channels(kind: Kind, input: bool, i: usize) ?i32 {
        return switch (kind) {
            .effect => if (i == 0) 2 else if (i == 1) @as(i32, if (input) 2 else 1) else null,
            .small => if (i == 0 or i == 1 and input) 1 else null,
            .instrument => if (i == 0 and !input) 2 else null,
            .player => null,
            .wide => if (input) (if (i < wide_ins.len) wide_ins[i] else null) else if (i < wide_outs.len) wide_outs[i] else null,
        };
    }
    fn busCount(o: *Object, media: i32, direction: i32) callconv(.c) i32 {
        const kind = Face("component").of(o).body.?.kind;
        if (media == 1) return @intFromBool(kind == .instrument or kind == .small and direction == 0);
        var n: i32 = 0;
        while (channels(kind, direction == 0, @intCast(n)) != null) n += 1;
        return n;
    }
    fn busInfo(o: *Object, media: i32, direction: i32, i: i32, out: *vst.BusInfo) callconv(.c) Result {
        const kind = Face("component").of(o).body.?.kind;
        const n = if (media == 1) 16 else channels(kind, direction == 0, @intCast(i)) orelse return vst.invalid;
        out.* = .{ .media = media, .direction = direction, .channels = n, .kind = @intFromBool(i > 0), .flags = @intFromBool(i == 0) };
        if (kind == .wide and media == 0) for ((if (direction == 0) &in_names else &out_names)[@intCast(i)], 0..) |ch, k| {
            out.name[k] = ch;
        };
        return vst.ok;
    }
    fn routing(_: *Object, _: *anyopaque, _: *anyopaque) callconv(.c) Result {
        return vst.no;
    }
    fn activateBus(o: *Object, media: i32, direction: i32, i: i32, on: u8) callconv(.c) Result {
        const b = Face("component").of(o).body.?;
        b.want(b.stage == .made, "busses changed while it was active");
        b.want(media == 1 or channels(b.kind, direction == 0, @intCast(i)) != null, "a strange bus");
        if (media == 0 and direction == 0 and i == 1) b.side = on != 0;
        if (media == 0) {
            const list = if (direction == 0) &b.on_in else &b.on_out;
            const bit = @as(u8, 1) << @intCast(i);
            list.* = if (on != 0) list.* | bit else list.* & ~bit;
        }
        return vst.ok;
    }
    fn activate(o: *Object, on: u8) callconv(.c) Result {
        const v = Face("component").of(o);
        const b = v.body.?;
        b.want(v.ready, "active before it knew the rate");
        const news = on != 0 and b.next != b.late;
        if (on != 0) b.go(.made, .active, "activated twice") else b.go(.active, .made, "deactivated while it ran");
        // JUCE says so in the middle of the call.
        if (news) if (half(b).handler) |h| {
            _ = h.call(6, fn (*Object, i32) callconv(.c) Result)(h, 1 << 3);
        };
        return vst.ok;
    }
    fn write(to: *Object, bytes: []const u8) bool {
        var n: i32 = 0;
        return to.call(4, fn (*Object, [*]const u8, i32, ?*i32) callconv(.c) Result)(to, bytes.ptr, @intCast(bytes.len), &n) == vst.ok and n == bytes.len;
    }
    fn read(from: *Object, bytes: []u8) bool {
        var n: i32 = 0;
        return from.call(3, fn (*Object, [*]u8, i32, ?*i32) callconv(.c) Result)(from, bytes.ptr, @intCast(bytes.len), &n) == vst.ok and n == bytes.len;
    }
    fn seek(s: *Object, to: i64, how: i32) i64 {
        var at: i64 = -1;
        _ = s.call(5, fn (*Object, i64, i32, ?*i64) callconv(.c) Result)(s, to, how, &at);
        return at;
    }
    fn saveSound(o: *Object, to: *Object) callconv(.c) Result {
        const b = Face("component").of(o).body.?;
        const v = [_]f32{ b.gain, b.mode };
        // The beginning last, to see whether the stream can go back.
        b.want(seek(to, 0, 1) == 0, "a stream that does not begin at its start");
        if (!write(to, "????") or !write(to, std.mem.asBytes(&v))) return vst.no;
        b.want(seek(to, 0, 2) == 12 and seek(to, 0, 0) == 0, "a stream that cannot seek");
        return if (write(to, "SOND")) vst.ok else vst.no;
    }
    fn readSound(from: *Object) ?[2]f32 {
        var got: [12]u8 = undefined;
        if (!read(from, &got) or !std.mem.eql(u8, got[0..4], "SOND")) return null;
        return .{ @bitCast(got[4..8].*), @bitCast(got[8..12].*) };
    }
    fn loadSound(o: *Object, from: *Object) callconv(.c) Result {
        const v = readSound(from) orelse return vst.no;
        const b = Face("component").of(o).body.?;
        b.gain = v[0];
        b.mode = v[1];
        return vst.ok;
    }
    const processor_table = blk: {
        const F = Face("processor");
        break :blk vst.table(.{ F.query, F.keep, F.drop, arrange, arrangement, takes, latency, setup, run, process, tail });
    };
    fn speakers(kind: Kind, input: bool, i: usize) ?u64 {
        const n = channels(kind, input, i) orelse return null;
        return if (n == 1) 1 << 19 else if (n == 4) 0x33 else 3;
    }
    fn arrange(o: *Object, in: [*]const u64, ins: i32, out: [*]const u64, outs: i32) callconv(.c) Result {
        const b = Face("processor").of(o).body.?;
        b.want(b.stage == .made, "arranged while it was active");
        b.want((ins == 0 or in[0] == 3) and (outs == 0 or out[0] == 3), "nobody asked for stereo");
        for ([_][*]const u64{ in, out }, [_]i32{ ins, outs }, [_]bool{ true, false }) |list, n, input| {
            b.want(speakers(b.kind, input, @intCast(n)) == null, "a strange number of busses");
            for (0..@intCast(n)) |i| if (list[i] != speakers(b.kind, input, i)) return vst.no;
        }
        return vst.ok;
    }
    fn arrangement(o: *Object, direction: i32, i: i32, out: *u64) callconv(.c) Result {
        out.* = speakers(Face("processor").of(o).body.?.kind, direction == 0, @intCast(i)) orelse return vst.invalid;
        return vst.ok;
    }
    fn takes(_: *Object, precision: i32) callconv(.c) Result {
        return if (precision == 0) vst.ok else vst.no;
    }
    fn latency(o: *Object) callconv(.c) u32 {
        return Face("processor").of(o).body.?.lag();
    }
    fn tail(_: *Object) callconv(.c) u32 {
        return 0;
    }
    fn setup(o: *Object, s: *const vst.Setup) callconv(.c) Result {
        const v = Face("processor").of(o);
        const b = v.body.?;
        b.want(b.stage == .made and (s.mode == 0 or s.mode == 2) and s.precision == 0 and s.max_frames == sig.block, "a strange setup");
        b.patient = s.mode == 2;
        b.rate = s.rate;
        v.ready = true;
        return vst.ok;
    }
    fn run(o: *Object, on: u8) callconv(.c) Result {
        const b = Face("processor").of(o).body.?;
        if (on != 0) b.go(.active, .running, "ran before it was active") else b.go(.running, .active, "stopped before it ran");
        return vst.ok;
    }
    fn process(o: *Object, x: *vst.Process) callconv(.c) Result {
        const v = Face("processor").of(o);
        const b = v.body.?;
        const n: usize = @intCast(x.frames);
        b.begin(n);
        b.want(x.mode == @as(i32, if (b.patient) 2 else 0), "a block of another kind");
        const c = x.context.?;
        b.want(c.continuous == v.time, "time does not go on");
        v.time += @intCast(n);
        b.want(c.rate == b.rate and c.signature_n == 4 and c.signature_d == 4, "a strange song");
        b.want(c.bar <= c.beats and c.beats - c.bar < 4, "a strange bar");
        b.song(c.state & vst.Context.playing != 0, c.beats, c.tempo);
        const moves = x.changes.?;
        for (0..@intCast(moves.call(3, fn (*Object) callconv(.c) i32)(moves))) |i| {
            const q = moves.call(4, fn (*Object, i32) callconv(.c) ?*Object)(moves, @intCast(i)).?;
            const id = q.call(3, fn (*Object) callconv(.c) u32)(q);
            const count = q.call(4, fn (*Object) callconv(.c) i32)(q);
            b.want(count > 0, "an empty move");
            var at: i32 = -1;
            for (0..@intCast(count)) |j| {
                const last = at;
                var to: f64 = -1;
                _ = q.call(5, fn (*Object, i32, *i32, *f64) callconv(.c) Result)(q, @intCast(j), &at, &to);
                b.want(at > last and at < n, "a setting out of time");
                if (id == 102) {
                    b.want(b.kind == .instrument, "a strange setting");
                    b.wheel(n, @intCast(at), 129, to * 2 - 1, null);
                    continue;
                }
                b.want(id == 100 or id == 101, "a strange setting");
                b.turn(id == 100, to * @as(f64, if (id == 100) 2 else 3));
            }
        }
        // VST3 supplies the note event list separately from the parameter queues.
        b.last = b.frames;
        const keys = x.input_events.?;
        for (0..@intCast(keys.call(3, fn (*Object) callconv(.c) i32)(keys))) |i| {
            var e: vst.Event = undefined;
            _ = keys.call(4, fn (*Object, i32, *vst.Event) callconv(.c) Result)(keys, @intCast(i), &e);
            const on = e.kind == 0;
            if (e.kind == 4) {
                b.expression_id = e.data.expression.id;
                b.expression_value = e.data.expression.value;
                continue;
            }
            b.want((e.kind < 2 or e.kind == 3) and e.bus == 0, "a strange event");
            if (e.kind == 3) {
                b.want(e.data.pressure.id >= -1 and e.data.pressure.channel >= 0 and e.data.pressure.channel < 16, "a strange key");
                b.wheel(n, @intCast(e.offset), 128, e.data.pressure.value, @intCast(e.data.pressure.pitch));
                continue;
            }
            const pitch = if (on) e.data.on.pitch else e.data.off.pitch;
            b.note(n, @intCast(e.offset), on, pitch, if (on) e.data.on.velocity else e.data.off.velocity, if (on) e.data.on.channel else e.data.off.channel, if (on) e.data.on.id else e.data.off.id);
            if (!b.mute and b.kind == .instrument) v.play(x, e.offset, on, pitch + 12, if (on) e.data.on.velocity else 0);
        }
        for (b.plays) |k| v.play(x, @intCast(k.at), k.on, k.pitch, k.velocity);
        for (b.own_wheels) |w| {
            const m = bytesOf(&w);
            const e = vst.Event{ .offset = @intCast(w.at), .kind = if (w.pitch == null) vst.Event.control else 3, .data = if (w.pitch) |pitch| .{ .pressure = .{ .channel = 0, .pitch = pitch, .value = @floatCast(w.value), .id = -1 } } else .{ .control = switch (m[0]) {
                0xe0 => .{ .number = 129, .value = @intCast(m[1]), .value2 = @intCast(m[2]) },
                0xd0 => .{ .number = 128, .value = @intCast(m[1]) },
                else => .{ .number = m[1], .value = @intCast(m[2]) },
            } } };
            _ = x.events.?.call(5, fn (*Object, *const vst.Event) callconv(.c) Result)(x.events.?, &e);
        }
        b.own_wheels = &.{};
        b.plays = &.{};
        if (b.own) |to| {
            b.gain = to;
            var i: i32 = -1;
            const out = x.output_changes.?;
            const q = out.call(5, fn (*Object, *const u32, *i32) callconv(.c) ?*Object)(out, &100, &i).?;
            b.want(i == 0 and q.call(6, fn (*Object, i32, f64, *i32) callconv(.c) Result)(q, 0, to / 2, &i) == vst.ok, "no room for a move");
        }
        b.own = null;
        const in = x.inputs.?[0..@intCast(x.input_count)];
        const out = x.outputs.?[0..@intCast(x.output_count)];
        b.want(speakers(b.kind, true, in.len) == null and speakers(b.kind, false, out.len) == null, "strange busses");
        b.end(n, .{
            .in = if (in.len > 0) sounds(&in[0]) else &.{},
            .side = if (in.len > 1) sounds(&in[1]) else &.{},
            .out = if (out.len > 0) sounds(&out[0]) else &.{},
            .other = if (b.kind == .effect) sounds(&out[1]) else &.{},
            .more_in = if (b.kind == .wide) &.{ sounds(&in[2]), sounds(&in[3]) } else &.{},
            .more_out = if (b.kind == .wide) &.{ sounds(&out[1]), sounds(&out[2]), sounds(&out[3]) } else &.{},
        });
        if (b.kind == .wide) {
            var i: i32 = -1;
            const list = x.output_changes.?;
            const q = list.call(5, fn (*Object, *const u32, *i32) callconv(.c) ?*Object)(list, &103, &i).?;
            _ = q.call(6, fn (*Object, i32, f64, *i32) callconv(.c) Result)(q, 0, b.meter, &i);
        }
        return vst.ok;
    }
    fn sounds(a: *const vst.Audio) []const [*]f32 {
        return @ptrCast(a.buffers[0..@intCast(a.channels)]);
    }
    fn play(v: *Vst, x: *vst.Process, at: i32, on: bool, pitch: i16, velocity: f32) void {
        const e = vst.Event{ .offset = at, .kind = @intFromBool(!on), .data = if (on) .{ .on = .{ .pitch = pitch, .velocity = velocity } } else .{ .off = .{ .pitch = pitch } } };
        v.body.?.want(x.events.?.call(5, fn (*Object, *const vst.Event) callconv(.c) Result)(x.events.?, &e) == vst.ok, "no room for a note");
    }
    const controller_table = blk: {
        const F = Face("controller");
        break :blk vst.table(.{ F.query, F.keep, F.drop, F.begin, F.finish, hearSound, loadLook, saveLook, paramCount, paramInfo, paramText, paramFrom, paramPlain, paramPlain, paramValue, setParam, setHandler, createView });
    };
    fn hearSound(o: *Object, from: *Object) callconv(.c) Result {
        const v = Face("controller").of(o);
        const x = readSound(from) orelse return vst.no;
        v.gain = x[0] / 2;
        v.mode = x[1] / 3;
        return vst.ok;
    }
    fn loadLook(o: *Object, from: *Object) callconv(.c) Result {
        var got: [5]u8 = undefined;
        if (!read(from, &got) or !std.mem.eql(u8, got[0..4], "LOOK")) return vst.no;
        Face("controller").of(o).body.?.look = got[4];
        return vst.ok;
    }
    fn saveLook(o: *Object, to: *Object) callconv(.c) Result {
        return if (write(to, "LOOK") and write(to, &.{Face("controller").of(o).body.?.look})) vst.ok else vst.no;
    }
    fn paramCount(_: *Object) callconv(.c) i32 {
        return 5;
    }
    fn paramInfo(_: *Object, i: i32, out: *vst.Parameter) callconv(.c) Result {
        const k: usize = @intCast(i);
        // The modes are a list of presets, as far as the host can tell.
        const flags = [_]i32{ 1 | 1 << 4, 1, 1 | 1 << 1, 1 | 1 << 15, 0 };
        out.* = .{ .id = ([_]u32{ 102, 100, 103, 101, 104 })[k], .steps = if (k == 3) 3 else 0, .initial = 0, .flags = flags[k] };
        for (([_][]const u8{ "Hidden", "Gain", "Meter", "Mode", "Fixed" })[k], 0..) |ch, j| out.title[j] = ch;
        return vst.ok;
    }
    fn paramText(_: *Object, id: u32, v: f64, out: *vst.Wide) callconv(.c) Result {
        var buf: [32]u8 = undefined;
        const n = tell(&buf, id == 101, v * @as(f64, if (id == 101) 3 else 2)) orelse return vst.no;
        out.* = @splat(0);
        for (buf[0..n], out[0..n]) |ch, *w| w.* = ch;
        return vst.ok;
    }
    fn paramFrom(_: *Object, _: u32, _: *const vst.Wide, _: *f64) callconv(.c) Result {
        return vst.no;
    }
    fn paramPlain(_: *Object, _: u32, v: f64) callconv(.c) f64 {
        return v;
    }
    fn paramValue(o: *Object, id: u32) callconv(.c) f64 {
        const v = Face("controller").of(o);
        return if (id == 100) v.gain else if (id == 101) v.mode else 0;
    }
    fn setParam(o: *Object, id: u32, to: f64) callconv(.c) Result {
        const v = Face("controller").of(o);
        if (id == 100) v.gain = to else if (id == 101) v.mode = to else if (id == 102) v.bend = to else if (id != 103) v.body.?.wrong("a strange setting");
        return vst.ok;
    }
    fn setHandler(o: *Object, h: ?*Object) callconv(.c) Result {
        const v = Face("controller").of(o);
        v.handler = h;
        const x = h orelse return vst.ok;
        // What JUCE asks for first.
        const y = x.query(vst.handler2) orelse return vst.no;
        y.release();
        return vst.ok;
    }
    const point_table = blk: {
        const F = Face("point");
        break :blk vst.table(.{ F.query, F.keep, F.drop, connect, disconnect, notify });
    };
    /// The halves only find each other through a message, as those of JUCE do.
    fn connect(o: *Object, other: *Object) callconv(.c) Result {
        const v = Face("point").of(o);
        v.peer = other;
        if (v.role != .sound) return vst.ok;
        const b = v.body.?;
        const a = v.app.?;
        var made_: ?*Object = null;
        const id = comptime vst.id(vst.message);
        _ = a.call(4, fn (*Object, *const vst.Id, *const vst.Id, *?*Object) callconv(.c) Result)(a, &id, &id, &made_);
        const m = made_ orelse {
            b.wrong("no message");
            return vst.no;
        };
        defer m.release();
        m.call(4, fn (*Object, vst.String) callconv(.c) void)(m, "hello");
        const l = m.call(5, fn (*Object) callconv(.c) *Object)(m);
        _ = l.call(3, fn (*Object, vst.String, i64) callconv(.c) Result)(l, "body", @bitCast(@as(u64, @intFromPtr(b))));
        _ = l.call(5, fn (*Object, vst.String, f64) callconv(.c) Result)(l, "float", 0.25);
        _ = l.call(7, fn (*Object, vst.String, [*:0]const u16) callconv(.c) Result)(l, "string", std.unicode.utf8ToUtf16LeStringLiteral("text"));
        _ = l.call(9, fn (*Object, vst.String, [*]const u8, u32) callconv(.c) Result)(l, "binary", "old", 3);
        _ = l.call(9, fn (*Object, vst.String, [*]const u8, u32) callconv(.c) Result)(l, "binary", "bytes", 5);
        return other.call(5, fn (*Object, *Object) callconv(.c) Result)(other, m);
    }
    fn disconnect(o: *Object, _: *Object) callconv(.c) Result {
        Face("point").of(o).peer = null;
        return vst.ok;
    }
    fn notify(o: *Object, m: *Object) callconv(.c) Result {
        const v = Face("point").of(o);
        if (std.mem.orderZ(u8, m.call(3, fn (*Object) callconv(.c) vst.String)(m), "hello") != .eq) return vst.no;
        const l = m.call(5, fn (*Object) callconv(.c) *Object)(m);
        var at: i64 = 0;
        if (l.call(4, fn (*Object, vst.String, *i64) callconv(.c) Result)(l, "body", &at) != vst.ok) return vst.no;
        const b: *Body = @ptrFromInt(@as(u64, @bitCast(at)));
        v.body = b;
        var f: f64 = 0;
        _ = l.call(6, fn (*Object, vst.String, *f64) callconv(.c) Result)(l, "float", &f);
        var text: [8]u16 = @splat(9);
        _ = l.call(8, fn (*Object, vst.String, [*]u16, u32) callconv(.c) Result)(l, "string", &text, 16);
        var bytes: ?[*]const u8 = null;
        var n: u32 = 0;
        _ = l.call(10, fn (*Object, vst.String, *?[*]const u8, *u32) callconv(.c) Result)(l, "binary", &bytes, &n);
        b.want(f == 0.25 and text[0] == 't' and text[3] == 't' and text[4] == 0 and n == 5 and std.mem.eql(u8, bytes.?[0..5], "bytes"), "a message arrived changed");
        // Asked for as something else.
        b.want(l.call(4, fn (*Object, vst.String, *i64) callconv(.c) Result)(l, "float", &at) != vst.ok, "a float became a number");
        b.want(l.call(4, fn (*Object, vst.String, *i64) callconv(.c) Result)(l, "nothing", &at) != vst.ok, "something out of nothing");
        return vst.ok;
    }
    const view_table = vst.table(.{ viewQuery, viewKeep, viewDrop, viewKnows, attached, removed, viewKey, viewKey, viewKey, getSize, onSize, onFocus, setFrame, canResize, checkSize });
    fn createView(o: *Object, name: vst.String) callconv(.c) ?*Object {
        const v = Face("controller").of(o);
        if (std.mem.orderZ(u8, name, "editor") != .eq or v.body.?.kind == .small) return null;
        v.body.?.refs += 1;
        return &v.view;
    }
    fn viewQuery(_: *Object, _: *const vst.Id, out: *?*Object) callconv(.c) Result {
        out.* = null;
        return vst.unsupported;
    }
    fn viewKeep(o: *Object) callconv(.c) u32 {
        Face("view").of(o).body.?.refs += 1;
        return 2;
    }
    fn viewDrop(o: *Object) callconv(.c) u32 {
        const b = Face("view").of(o).body.?;
        b.refs -= 1;
        b.want(b.window == null and Face("view").of(o).frame == null, "a view that was not removed");
        return 0;
    }
    fn viewKnows(_: *Object, what: vst.String) callconv(.c) Result {
        return if (std.mem.orderZ(u8, what, "NSView") == .eq) vst.ok else vst.no;
    }
    fn attached(o: *Object, parent: *anyopaque, _: vst.String) callconv(.c) Result {
        const b = Face("view").of(o).body.?;
        b.want(b.window == null, "two windows");
        b.window = parent;
        b.shown = true;
        return vst.ok;
    }
    fn removed(o: *Object) callconv(.c) Result {
        const b = Face("view").of(o).body.?;
        b.want(b.window != null, "removed twice");
        b.window = null;
        b.shown = false;
        return vst.ok;
    }
    fn viewKey(_: *Object) callconv(.c) Result {
        return vst.no;
    }
    fn getSize(o: *Object, out: *vst.Rect) callconv(.c) Result {
        const w = Face("view").of(o).body.?.wide;
        out.* = .{ .right = @intFromFloat(w.w), .bottom = @intFromFloat(w.h) };
        return vst.ok;
    }
    fn onSize(o: *Object, r: *const vst.Rect) callconv(.c) Result {
        const b = Face("view").of(o).body.?;
        b.want(@mod(r.right, 50) == 0 and @mod(r.bottom, 50) == 0, "a size that was not adjusted");
        if (r.right < 100 or r.bottom < 100) return vst.no;
        b.wide = .{ .w = @floatFromInt(r.right - r.left), .h = @floatFromInt(r.bottom - r.top) };
        return vst.ok;
    }
    fn onFocus(_: *Object, _: u8) callconv(.c) Result {
        return vst.ok;
    }
    fn setFrame(o: *Object, f: ?*Object) callconv(.c) Result {
        Face("view").of(o).frame = f;
        return vst.ok;
    }
    fn canResize(o: *Object) callconv(.c) Result {
        return if (Face("view").of(o).body.?.kind == .effect) vst.ok else vst.no;
    }
    fn checkSize(_: *Object, r: *vst.Rect) callconv(.c) Result {
        r.right = @divFloor(r.right, 50) * 50;
        r.bottom = @divFloor(r.bottom, 50) * 50;
        return vst.ok;
    }
};

const Ref = *anyopaque;
extern fn CFArrayCreate(alloc: ?Ref, all: [*]const *const anyopaque, n: isize, calls: ?Ref) ?Ref;
extern fn CFRelease(r: Ref) void;
extern fn CFStringCreateWithCString(alloc: ?Ref, s: [*:0]const u8, encoding: u32) ?Ref;
const Description = extern struct { type: u32, subtype: u32, maker: u32, flags: u32 = 0, mask: u32 = 0 };
extern fn AudioComponentRegister(d: *const Description, name: Ref, version: u32, make: *const fn (*const Description) callconv(.c) ?*Unit) ?Ref;
/// An Audio Unit, which only exists in this process. It has no state, because
/// units from Apple show that already, and only the player gives notes.
const Unit = extern struct {
    open_: *const fn (*Unit, Ref) callconv(.c) i32 = &opened,
    close_: *const fn (*Unit) callconv(.c) i32 = &closed,
    lookup: *const fn (i16) callconv(.c) ?*const anyopaque = &method,
    reserved: ?Ref = null,
    body: *Body,
    feeds: [4]Feed = @splat(.{}),
    host: Calls = .{},
    speaker: Speaker = .{},

    const Buffer = extern struct { channels: u32 = 1, bytes: u32, data: ?[*]f32 };
    const Buffers = extern struct { count: u32, list: [2]Buffer };
    const Feed = extern struct { run: ?*const fn (?Ref, *u32, *const anyopaque, u32, u32, *Buffers) callconv(.c) i32 = null, context: ?Ref = null };
    const Speaker = extern struct { run: ?*const fn (?Ref, *const anyopaque, u32, *const Packets) callconv(.c) i32 = null, context: ?Ref = null };
    /// Two of them: a time, a length and the bytes, on places that four divides.
    const Packets = extern struct { count: u32, bytes: [128]u8 align(4) };
    const Info = extern struct { name: [52]u8 = @splat(0), unit_name: ?Ref = null, clump: u32 = 0, cf_name: ?Ref = null, unit: u32, min: f32 = 0, max: f32, initial: f32 = 0, flags: u32 };
    const Said = extern struct { id: u32, value: *const f32, text: ?Ref };
    const Calls = extern struct {
        context: ?Ref = null,
        beat: ?*const fn (?Ref, ?*f64, ?*f64) callconv(.c) i32 = null,
        bar: ?*const fn (?Ref, ?*u32, ?*f32, ?*u32, ?*f64) callconv(.c) i32 = null,
        transport: ?*const fn (?Ref, ?*u8, ?*u8, ?*f64, ?*u8, ?*f64, ?*f64) callconv(.c) i32 = null,
        transport2: ?*const anyopaque = null,
    };
    const Preset = extern struct { number: i32, name: ?Ref };
    /// A soft one and a loud one. Their names are never given back.
    var presets: [2]Preset = undefined;
    var objects: [64]Unit = undefined;
    var made: usize = 0;
    const maker = Plugin.Unit.code("Nobo");
    const kinds = [_]Kind{ .effect, .instrument, .small, .wide, .player };
    const descriptions = [_]Description{
        .{ .type = Plugin.Unit.code("aufx"), .subtype = Plugin.Unit.code("Fefx"), .maker = maker },
        .{ .type = Plugin.Unit.code("aumu"), .subtype = Plugin.Unit.code("Fins"), .maker = maker },
        .{ .type = Plugin.Unit.code("aumf"), .subtype = Plugin.Unit.code("Fsml"), .maker = maker },
        .{ .type = Plugin.Unit.code("aufx"), .subtype = Plugin.Unit.code("Fwid"), .maker = maker },
        .{ .type = Plugin.Unit.code("aumi"), .subtype = Plugin.Unit.code("Fply"), .maker = maker },
    };
    fn idOf(kind: Kind) Plugin.Unit.Id {
        for (kinds, descriptions) |k, d| if (k == kind) return .{ .type = d.type, .subtype = d.subtype, .maker = d.maker };
        return .{ .type = 0, .subtype = 0, .maker = 0 };
    }
    fn prepare() void {
        presets = .{ .{ .number = 1, .name = CFStringCreateWithCString(null, "Soft", 0x08000100) }, .{ .number = 5, .name = CFStringCreateWithCString(null, "Loud", 0x08000100) } };
    }
    fn create(d: *const Description) callconv(.c) ?*Unit {
        for (kinds, descriptions) |k, x| if (x.subtype == d.subtype) {
            const u = &objects[Unit.made];
            Unit.made += 1;
            u.* = .{ .body = take(.unit, k) };
            u.body.asks = &ask;
            return u;
        };
        return null;
    }
    fn ask(b: *Body, what: Body.Ask) void {
        switch (what) {
            .turn => |v| b.gain = v,
            // Nothing holds a unit back.
            .late => |v| {
                b.next = v;
                b.late = v;
            },
            else => {},
        }
    }
    fn method(which: i16) callconv(.c) ?*const anyopaque {
        return switch (which) {
            1 => &initialize,
            2 => &uninitialize,
            3 => &propertyInfo,
            4 => &getProperty,
            5 => &setProperty,
            6 => &getParameter,
            7 => &setParameter,
            9 => &again,
            14 => &render,
            0x101 => &midi,
            else => null,
        };
    }
    fn opened(u: *Unit, _: Ref) callconv(.c) i32 {
        u.body.go(.none, .made, "started twice");
        return 0;
    }
    fn closed(u: *Unit) callconv(.c) i32 {
        u.body.go(.made, .gone, "gone while it was active");
        return 0;
    }
    fn initialize(u: *Unit) callconv(.c) i32 {
        if (u.body.refuses) return -10875;
        u.body.go(.made, .active, "activated twice");
        u.body.stage = .running;
        return 0;
    }
    fn uninitialize(u: *Unit) callconv(.c) i32 {
        u.body.go(.running, .made, "deactivated twice");
        return 0;
    }
    fn again(_: *Unit, _: u32, _: u32) callconv(.c) i32 {
        return 0;
    }
    fn propertyInfo(_: *Unit, id: u32, _: u32, _: u32, long: ?*u32, writable: ?*u8) callconv(.c) i32 {
        if (id != 3) return -10879;
        if (long) |x| x.* = 4 * 4;
        if (writable) |x| x.* = 0;
        return 0;
    }
    fn getProperty(u: *Unit, id: u32, scope: u32, element: u32, out: *anyopaque, long: *u32) callconv(.c) i32 {
        switch (id) {
            3 => @as(*[4]u32, @ptrCast(@alignCast(out))).* = .{ 200, 201, 203, 202 },
            4 => {
                // To be read and written, or only one of the two.
                const both = 1 << 30 | 1 << 31;
                const info: *Info = @ptrCast(@alignCast(out));
                info.* = switch (element) {
                    201 => .{ .unit = 0, .max = 2, .flags = both },
                    202 => .{ .unit = 1, .max = 3, .flags = both | 1 << 21 },
                    200 => .{ .unit = 0, .max = 1, .flags = 1 << 30 },
                    else => .{ .unit = 0, .max = 1, .flags = both | 1 << 15 },
                };
                const name = if (element == 201) "Gain" else if (element == 202) "Mode" else "Meter";
                @memcpy(info.name[0..name.len], name);
            },
            11 => {
                const n: u32 = if (u.body.kind == .wide) 4 else if (scope == 1) (if (u.body.kind == .instrument) 0 else 2) else 1;
                @as(*u32, @ptrCast(@alignCast(out))).* = n;
            },
            12 => {
                // Some do not even know the question.
                if (scope != 0 or element != 0 or u.body.late == 0) return -10879;
                @as(*f64, @ptrCast(@alignCast(out))).* = @as(f64, @floatFromInt(u.body.late)) / u.body.rate;
            },
            24 => @as(*?Ref, @ptrCast(@alignCast(out))).* = CFArrayCreate(null, &.{ &presets[0], &presets[1] }, 2, null),
            30 => {
                if (u.body.kind != .wide or scope == 0) return -10879;
                @as(*?Ref, @ptrCast(@alignCast(out))).* = CFStringCreateWithCString(null, (if (scope == 1) &in_names else &out_names)[element], 0x08000100);
            },
            33 => {
                const said: *Said = @ptrCast(@alignCast(out));
                var buf: [32]u8 = undefined;
                const n = tell(&buf, true, said.value.*) orelse return -10879;
                said.text = CFStringCreateWithCString(null, buf[0..n :0], 0x08000100);
            },
            else => return -10879,
        }
        _ = long;
        return 0;
    }
    fn setProperty(u: *Unit, id: u32, scope: u32, element: u32, data: *const anyopaque, _: u32) callconv(.c) i32 {
        const b = u.body;
        switch (id) {
            8 => {
                b.want(b.stage == .made, "arranged while it was active");
                const n = @as([*]const u32, @ptrCast(@alignCast(data)))[7];
                b.rate = @as(*const f64, @ptrCast(@alignCast(data))).*;
                // One that only gives notes has no sound.
                if (b.kind == .player or n != @as(u32, if (b.kind == .small or b.kind == .wide and (scope == 1 and element == 3 or scope == 2 and element == 2)) 1 else 2)) return -10868;
            },
            14 => b.want(@as(*const u32, @ptrCast(@alignCast(data))).* >= sig.block, "strange block lengths"),
            23 => {
                b.want(b.stage == .made and scope == 1 and element < u.feeds.len, "a strange input");
                u.feeds[element] = @as(*const Feed, @ptrCast(@alignCast(data))).*;
                if (element == 1) b.side = u.feeds[1].run != null;
                b.on_in = 0;
                for (u.feeds, 0..) |f, i| b.on_in |= @as(u8, @intFromBool(f.run != null)) << @intCast(i);
            },
            48 => u.speaker = @as(*const Speaker, @ptrCast(@alignCast(data))).*,
            27 => u.host = @as(*const Calls, @ptrCast(@alignCast(data))).*,
            36 => {
                const p: *const Preset = @ptrCast(@alignCast(data));
                b.want(p.number == 1 or p.number == 5, "a strange preset");
                b.turn(true, if (p.number == 1) 0.5 else 2);
            },
            37 => {
                b.want(b.stage == .made and scope == 0, "a strange way to render");
                b.patient = @as(*const u32, @ptrCast(@alignCast(data))).* == 1;
            },
            else => return -10879,
        }
        return 0;
    }
    fn getParameter(u: *Unit, id: u32, _: u32, _: u32, out: *f32) callconv(.c) i32 {
        out.* = if (id == 201) u.body.gain else if (id == 202) u.body.mode else if (id == 203) u.body.meter else return -10878;
        return 0;
    }
    fn setParameter(u: *Unit, id: u32, _: u32, _: u32, v: f32, _: u32) callconv(.c) i32 {
        if (id != 201 and id != 202) return -10878;
        u.body.turn(id == 201, v);
        return 0;
    }
    fn midi(u: *Unit, status: u32, a: u32, v: u32, offset: u32) callconv(.c) i32 {
        const b = u.body;
        b.want(!b.busy.swap(true, .acquire), "two calls at the same time");
        defer b.busy.store(false, .release);
        b.want(b.stage == .running, "a note before it was started");
        b.want(b.kind != .effect, "strange MIDI");
        b.last = @max(b.last, b.frames);
        if (status & 0xf0 != 0x90 and status & 0xf0 != 0x80) {
            b.raw(sig.block, offset, .{ @intCast(status), @intCast(a), @intCast(v) });
            return 0;
        }
        b.note(sig.block, offset, status & 0xf0 == 0x90, @intCast(a), @as(f64, @floatFromInt(v)) / 127, @intCast(status & 15), -1);
        return 0;
    }
    fn speak(u: *Unit, stamp: *const anyopaque, at: u64, m: [3]u8) void {
        var list = Packets{ .count = 1, .bytes = undefined };
        std.mem.writeInt(u64, list.bytes[0..8], at, .native);
        std.mem.writeInt(u16, list.bytes[8..10], if (m[0] & 0xf0 == 0xd0) 2 else 3, .native);
        list.bytes[10..13].* = m;
        _ = u.speaker.run.?(u.speaker.context, stamp, 0, &list);
    }
    fn render(u: *Unit, _: *u32, stamp: *const anyopaque, bus: u32, frames: u32, out: *Buffers) callconv(.c) i32 {
        const b = u.body;
        const n: usize = frames;
        if (bus > 0) {
            // It made all of them along with the first one.
            b.want(b.kind == .wide and bus < 4 and out.count == @as(u32, if (bus == 2) 1 else 2), "a strange output");
            b.want(@as(*const f64, @ptrCast(@alignCast(stamp))).* == @as(f64, @floatFromInt(b.frames - n)), "another time than the first output");
            for (out.list[0..out.count], b.more[bus - 1][0..out.count]) |*to, *from| @memcpy(to.data.?[0..n], from[0..n]);
            b.on_out |= @as(u8, 1) << @intCast(bus);
            return 0;
        }
        b.on_out = 1;
        // Its notes came before the block, so they are in order already.
        const last = b.last;
        b.begin(n);
        b.want(last < b.frames + n, "a note after the end of its block");
        b.want(bus == 0 and @as(*const f64, @ptrCast(@alignCast(stamp))).* == @as(f64, @floatFromInt(b.frames)), "time does not go on");
        var beat: f64 = 0;
        var tempo: f64 = 0;
        var bar: f64 = 0;
        var playing: u8 = 0;
        _ = u.host.beat.?(u.host.context, &beat, &tempo);
        _ = u.host.bar.?(u.host.context, null, null, null, &bar);
        _ = u.host.transport.?(u.host.context, &playing, null, null, null, null, null);
        b.want(bar <= beat and beat - bar < 4, "a strange bar");
        b.song(playing != 0, beat, tempo);
        const mono = b.kind == .small;
        b.want(out.count == @as(u32, if (b.kind == .player) 0 else if (mono) 1 else 2), "strange buffers");
        var room: [4][2][sig.block]f32 = undefined;
        var got: [4][2][*]const f32 = undefined;
        for (&u.feeds, 0..) |*f, i| if (f.run) |ask_| {
            var flags: u32 = 0;
            var list = Buffers{ .count = if (i == 3) 1 else out.count, .list = .{ .{ .bytes = frames * 4, .data = &room[i][0] }, .{ .bytes = frames * 4, .data = &room[i][1] } } };
            b.want(ask_(f.context, &flags, stamp, @intCast(i), frames, &list) == 0, "no input");
            for (&got[i], list.list) |*x, y| x.* = y.data.?;
        };
        const chans: usize = out.count;
        var to: [2][*]f32 = undefined;
        for (to[0..chans], out.list[0..chans]) |*x, y| x.* = y.data.?;
        b.end(n, .{
            .in = if (u.feeds[0].run != null) got[0][0..chans] else &.{},
            .side = if (u.feeds[1].run != null) got[1][0..chans] else &.{},
            .out = to[0..chans],
            .more_in = &.{ if (u.feeds[2].run != null) &got[2] else &.{}, if (u.feeds[3].run != null) got[3][0..1] else &.{} },
            .more_out = if (b.kind == .wide) &.{ &.{ &b.more[0][0], &b.more[0][1] }, &.{&b.more[1][0]}, &.{ &b.more[2][0], &b.more[2][1] } } else &.{},
        });
        if (b.kind == .player and !b.mute) for (b.heard[0..b.count]) |x| {
            if (x.at + n < b.frames) continue;
            u.speak(stamp, x.at + n - b.frames, .{ if (x.on) 0x90 else 0x80, x.pitch + 12, @intFromFloat(@round(x.velocity * 127)) });
        };
        if (b.kind == .player) for (b.wheels[0..b.turns]) |*w| if (w.at + n >= b.frames) u.speak(stamp, w.at + n - b.frames, bytesOf(w));
        if (b.own_wheels.len > 0) {
            var list = Packets{ .count = @intCast(b.own_wheels.len), .bytes = undefined };
            var at: usize = 0;
            for (b.own_wheels) |w| {
                const m = bytesOf(&w);
                const long: u16 = if (m[0] & 0xf0 == 0xd0) 2 else 3;
                std.mem.writeInt(u64, list.bytes[at..][0..8], w.at, .native);
                std.mem.writeInt(u16, list.bytes[at + 8 ..][0..2], long, .native);
                list.bytes[at + 10 ..][0..3].* = m;
                at = std.mem.alignForward(usize, at + 10 + long, if (@import("builtin").cpu.arch == .aarch64) 4 else 1);
            }
            _ = u.speaker.run.?(u.speaker.context, stamp, 0, &list);
        }
        b.own_wheels = &.{};
        return 0;
    }
};
