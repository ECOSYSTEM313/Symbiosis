//! The audio interface: which device plays, which one listens, how fast and in how short
//! pieces. A device that somebody unplugs is missed until it is back, and meanwhile the
//! Mac's own choice plays. Main thread only.
const std = @import("std");
const Audio = @import("audio.zig");
const Input = @import("input.zig");
const Midi = @import("midi.zig");
const Engine = @import("../rack/engine.zig");
const Hardware = @import("hardware.zig");
const Label = @import("../rack/label.zig");
const Project = @import("project.zig");
const Session = @import("session.zig");
const sig = @import("../rack/signal.zig");
const Plugin = @import("../rack/plugin.zig");
const Interface = @This();
const Aggregate = @import("aggregate.zig");
pub const Group = @import("input_group.zig");
pub const Device = Hardware.Device;
pub const Cv = @import("cv.zig");
pub const cvAction = Cv.action;
pub const Uid = Hardware.Uid;
pub const Side = enum { in, out };

/// What the user wants. A device without a name is the one that the Mac has chosen, and
/// a zero leaves the device as it is.
pub const Wish = struct {
    uid: [2]Uid = @splat(.{}),
    name: [2]Label = @splat(.{}),
    rate: u32 = 0,
    frames: u32 = 0,
    /// The pairs that play the master, and the metronome and the browser.
    main: u8 = 0,
    cue: u8 = Engine.no_cue,
    /// Every plug-in in a process of its own.
    apart: bool = false,
};
/// What the system is asked for. Tests take its place.
pub const System = struct {
    layouts: *const fn ([]Aggregate.Existing) usize = Aggregate.existing,
    merge: *const fn ([]const Device, bool) anyerror!Aggregate = Aggregate.createWithClock,
    ready: *const fn (*const Aggregate, []const Device) bool = Aggregate.ready,
    list: *const fn (*[Hardware.most]Device) usize = Hardware.list,
    usual: *const fn (Side) u32 = usual,
    rate: *const fn (u32, f64) bool = Hardware.setRate,
    frames: *const fn (u32, u32) bool = Hardware.setFrames,
    start: *const fn (*Audio, u32, u32) anyerror!void = Audio.start,
    stop: *const fn (*Audio) void = Audio.stop,
    alerts: *const fn () u32 = Hardware.systemOutput,
    verify: *const fn (*Audio, *const Device, bool) bool = Audio.verify,
};
pub const State = enum {
    /// There is nothing that plays.
    missing,
    /// It is about to have another rate.
    turning,
    open,
    broken,
};
/// Calls from one look at the system to the next, at 30 in a second.
const pause = 20;
/// Looks without a new callback before the device counts as broken, and looks to skip
/// after that.
const patience = 3;
const penance = 5;
/// Looks that a device has to take on another rate.
const slowness = 6;

audio: *Audio,
input: ?*Input = null,
system: System = .{},
wish: Wish = .{},
// Keep the last ordinary input for when a merge is explicitly released.
// Missing members must never silently substitute the default microphone.
group: ?Group = null,
aggregate: Aggregate = .{},
merged: ?Device = null,
member_ids: [Group.max]u32 = @splat(0),
cv: Cv = .{},
state: State = .missing,
devices: [Hardware.most]Device = undefined,
count: usize = 0,
/// The one that plays, as it was when it began.
now: ?Device = null,
rest: u32 = 0,
still: u32 = 0,
calls: u32 = 0,
/// The rate that a device was asked for last, and looks since then.
asked: struct { id: u32 = 0, rate: u32 = 0, looks: u32 = 0 } = .{},
/// Where the wish is kept, once it is known.
io: ?std.Io = null,
file: []const u8 = "",
/// This program, which a plug-in's own process runs once more. Empty where there are none.
exe: []const u8 = "",

fn usual(side: Side) u32 {
    return Hardware.usual(if (side == .in) Hardware.inward else Hardware.outward);
}
/// The devices that can be chosen on one side.
pub fn of(x: *const Interface, side: Side, to: *[Hardware.most]*const Device) []*const Device {
    var n: usize = 0;
    for (x.devices[0..x.count]) |*d| if ((if (side == .in) d.ins else d.outs) > 0 and !Aggregate.privateUid(&d.uid)) {
        to[n] = d;
        n += 1;
    };
    return to[0..n];
}
fn find(x: *const Interface, side: Side, uid: *const Uid) ?*const Device {
    var room: [Hardware.most]*const Device = undefined;
    return for (x.of(side, &room)) |d| {
        if (d.uid.is(uid)) break d;
    } else null;
}
fn chosen(x: *const Interface, side: Side) *const Uid {
    return &x.wish.uid[@backingInt(side)];
}
/// The device that somebody has chosen is not there.
pub fn misses(x: *const Interface, side: Side) bool {
    if (side == .in and x.group != null) return x.merged == null;
    const uid = x.chosen(side);
    return uid.len > 0 and x.find(side, uid) == null;
}
/// The device that plays, or would.
pub fn player(x: *const Interface) ?*const Device {
    if (x.find(.out, x.chosen(.out))) |d| return d;
    const id = x.system.usual(.out);
    var room: [Hardware.most]*const Device = undefined;
    return for (x.of(.out, &room)) |d| {
        if (d.id == id) break d;
    } else null;
}
/// The device that listens, or would. Nobody opens another microphone than the one that
/// was chosen.
pub fn listener(x: *const Interface) ?*const Device {
    if (x.group != null) return if (x.merged) |*d| d else null;
    if (x.chosen(.in).len > 0) return x.find(.in, x.chosen(.in));
    const id = x.system.usual(.in);
    var room: [Hardware.most]*const Device = undefined;
    return for (x.of(.in, &room)) |d| {
        if (d.id == id) break d;
    } else null;
}
/// A group is only published after the HAL reports all members in the requested
/// order. Keep output, cue and the user's other audio settings unchanged.
pub fn installGroup(x: *Interface, requested: *const Group, prepared: *Aggregate) !void {
    const mic = x.input orelse return error.NoInput;
    var room: [Group.max]Device = undefined;
    const devices = try requested.resolve(x.devices[0..x.count], &room);
    if (devices.len < 2 or prepared.external != requested.external or !x.system.ready(prepared, devices)) return error.DeviceChanged;
    const g = requested.*;
    Cv.stopInput(x);
    mic.detach();
    mic.inlet.alignment.clear();
    try g.configure(&mic.inlet);
    x.aggregate.destroy();
    x.group = g;
    x.aggregate = prepared.*;
    prepared.* = .{};
    for (devices, 0..) |*d, i| x.member_ids[i] = d.id;
    x.merged = .{
        .id = x.aggregate.id,
        .uid = x.aggregate.uid,
        .name = if (g.name.len > 0) g.name else .from("Merged inputs"),
        .ins = g.width(),
        .rate = @floatFromInt(g.rate),
    };
    mic.wish = x.aggregate.id;
    mic.away = false;
    mic.merged = .{ .uid = x.aggregate.uid, .channels = g.width(), .rate = @floatFromInt(g.rate) };
    x.save();
}
/// Stop the input unit before destroying the private device. Keep the
/// requested group until the user explicitly chooses another input.
pub fn stopGroup(x: *Interface) void {
    if (x.group == null) return;
    if (x.input) |i| {
        i.detach();
        i.wish = 0;
        i.away = true;
        i.merged = null;
        i.inlet.alignment.clear();
    }
    x.merged = null;
    x.aggregate.destroy();
}
pub fn groupReady(x: *const Interface) bool {
    const g = if (x.group) |*v| v else return false;
    if (x.merged == null) return false;
    var room: [Group.max]Device = undefined;
    const members = g.resolve(x.devices[0..x.count], &room) catch return false;
    for (members, 0..) |*d, i| if (x.member_ids[i] != d.id) return false;
    return x.system.ready(&x.aggregate, members);
}
pub fn adjustGroup(x: *Interface, group: *const Group) !void {
    if (!x.groupReady() or !group.sameLayout(&x.group.?)) return error.DeviceChanged;
    try group.configure(&x.input.?.inlet);
    x.group = group.*;
    x.merged.?.name = if (group.name.len > 0) group.name else .from("Merged inputs");
    x.save();
}
/// How many pairs there are to go out by. The last one may lack a side.
pub fn pairs(x: *const Interface) usize {
    const outs = if (x.now) |d| d.outs else if (x.player()) |d| d.outs else 0;
    return (@min(outs, 2 * sig.pairs) + 1) / 2;
}

/// The rate for a rack that is about to begin.
pub fn begins(x: *Interface) ?f64 {
    x.count = x.system.list(&x.devices);
    const d = x.player() orelse return null;
    if (x.wish.rate > 0 and !x.misses(.out) and can(d, x.wish.rate)) return @floatFromInt(x.wish.rate);
    return if (d.rate >= 8000 and d.rate <= 384000) d.rate else null;
}
/// Many times a second. True if there is something new to show.
pub fn tick(x: *Interface) bool {
    x.rest -|= 1;
    const changed = Cv.tick(x);
    if (x.rest > 0) return changed;
    return x.look() or changed;
}
/// Right away, for something was chosen.
pub fn look(x: *Interface) bool {
    x.rest = pause;
    var before: [Hardware.most]u32 = undefined;
    const old = .{ x.count, x.state, if (x.now) |d| d.id else 0, if (x.now) |d| d.rate else 0 };
    for (x.devices[0..x.count], before[0..x.count]) |*d, *id| id.* = d.id;
    x.count = x.system.list(&x.devices);
    const lost_group = x.merged != null and !x.groupReady();
    if (lost_group) x.stopGroup();
    const verified = x.cv.confirmed;
    x.state = x.next();
    if (x.now) |*n| {
        // Some interfaces report active streams only after opening.
        if (x.find(.out, &n.uid)) |d| {
            if (x.cv.confirmed and (!Cv.allowed(x, d) or !x.system.verify(x.audio, d, false))) Cv.off(x);
            if (n.id == d.id and n.rate == d.rate and n.outs == d.outs) {
                n.permitted = d.permitted;
                n.transport = d.transport;
            }
        } else if (x.cv.confirmed) Cv.off(x);
    }
    if (Plugin.Live.setup != null) Plugin.Live.buffer(if (x.player()) |device| device.frames else 0);
    var input_changed = false;
    if (x.input) |i| {
        // Both ways lead through the same computer, but not always through one clock.
        const listen = if (x.listener()) |d| d.id else 0;
        const away = x.misses(.in);
        const play = if (x.now) |d| d.id else 0;
        input_changed = i.wish != listen or i.away != away or i.output != play;
        // The new route need not wait out a failed device's retry delay.
        if (input_changed) i.rest = 0;
        i.wish = listen;
        i.away = away;
        i.output = play;
        i.frames = if (x.wish.frames > 0) x.wish.frames else 128;
    }
    const new = .{ x.count, x.state, if (x.now) |d| d.id else 0, if (x.now) |d| d.rate else 0 };
    if (lost_group or Cv.tick(x) or input_changed or !std.meta.eql(old, new) or verified != x.cv.confirmed) return true;
    return for (x.devices[0..x.count], before[0..x.count]) |*d, id| {
        if (d.id != id) break true;
    } else false;
}
fn next(x: *Interface) State {
    const d = x.player() orelse {
        x.close();
        x.asked = .{};
        return .missing;
    };
    const calls = x.audio.calls.load(.monotonic);
    if (x.now) |*n| {
        x.still = if (calls == x.calls) x.still + 1 else 0;
        x.calls = calls;
        const other = d.id != n.id or !d.uid.is(&n.uid) or d.outs != n.outs or d.rate != n.rate;
        if (!other and x.still >= patience) {
            x.close();
            return x.fail();
        }
        if (other) x.close();
    }
    // A temporary fallback keeps its own rate and buffer size. Keep the
    // saved settings for the chosen device, even if it returns under a new ID.
    const fallback = x.misses(.out);
    if (fallback) x.asked = .{} else if (x.turns(d)) return .turning;
    if (x.now != null) return .open;
    if (!fallback and x.wish.frames > 0) _ = x.system.frames(d.id, std.math.clamp(x.wish.frames, d.least, @max(d.least, d.most)));
    x.system.start(x.audio, d.id, d.outs) catch return x.fail();
    x.now = d.*;
    // It may have other buffers now.
    x.count = x.system.list(&x.devices);
    x.still = 0;
    x.calls = x.audio.calls.load(.monotonic);
    x.pass();
    // What it says about its buffers may be another thing now.
    x.rest = 2;
    return .open;
}
/// Whether the device is on its way to the rate that somebody wants. One that never gets
/// there plays as it is.
fn turns(x: *Interface, d: *const Device) bool {
    const want = x.wish.rate;
    if (want == 0 or !can(d, want) or d.rate == @as(f64, @floatFromInt(want))) return false;
    if (x.asked.id == d.id and x.asked.rate == want) {
        x.asked.looks += 1;
        return x.asked.looks < slowness;
    }
    x.close();
    x.asked = .{ .id = d.id, .rate = want };
    x.rest = 5;
    return x.system.rate(d.id, @floatFromInt(want));
}
pub fn can(d: *const Device, rate: u32) bool {
    const i = std.mem.findScalar(u32, &Hardware.rates, rate) orelse return false;
    return d.can >> @intCast(i) & 1 != 0;
}
fn fail(x: *Interface) State {
    x.rest = penance * pause;
    return .broken;
}
/// The song takes on the rate of the device, so that nothing is converted. All of it is
/// built anew, and stops.
pub fn pace(x: *Interface, s: *Session) !void {
    const rate = (x.now orelse return error.AudioDevice).rate;
    const old = s.engine.rate;
    if (rate == old) return;
    if (s.recording()) return error.Recording;
    const fresh = try Project.again(s.engine.alloc, s, rate);
    x.close();
    x.turn(s, rate);
    s.become(fresh) catch |e| {
        fresh.destroy();
        x.turn(s, old);
        _ = x.look();
        return e;
    };
    _ = x.look();
}
fn turn(x: *Interface, s: *Session, rate: f64) void {
    x.audio.pace(rate);
    if (x.input) |i| i.pace(rate);
    s.engine.pace(rate);
}
pub fn close(x: *Interface) void {
    Cv.stopInput(x);
    Cv.off(x);
    if (x.now != null) {
        x.system.stop(x.audio);
        x.audio.resetOutputs();
    }
    x.now = null;
}
/// Tells the audio thread which pairs are for what.
fn pass(x: *Interface) void {
    x.audio.main.store(x.wish.main, .monotonic);
    if (x.audio.engine) |e| e.cue.store(x.wish.cue, .monotonic);
}

/// The next device on a side. The first one of all is what the Mac has chosen.
pub fn choose(x: *Interface, side: Side, by: i32) void {
    var room: [Hardware.most]*const Device = undefined;
    const all = x.of(side, &room);
    const uid = x.chosen(side);
    const at: i32 = if (uid.len == 0) 0 else for (all, 1..) |d, i| {
        if (d.uid.is(uid)) break @intCast(i);
    } else 0;
    const to: usize = @intCast(@mod(at + by, @as(i32, @intCast(all.len + 1))));
    if (side == .in) {
        Cv.stopInput(x);
        x.stopGroup();
        x.group = null;
        if (x.input) |i| i.rest = 0;
    }
    const k = @backingInt(side);
    x.wish.uid[k] = if (to == 0) .{} else all[to - 1].uid;
    x.wish.name[k] = if (to == 0) .{} else all[to - 1].name;
    x.renew(side == .out);
}
/// The next rate that the device has. The first one is whatever it has now.
pub fn chooseRate(x: *Interface, by: i32) void {
    const d = x.player() orelse return;
    var all: [Hardware.rates.len + 1]u32 = undefined;
    var n: usize = 1;
    all[0] = 0;
    for (Hardware.rates) |r| if (can(d, r)) {
        all[n] = r;
        n += 1;
    };
    x.wish.rate = step(all[0..n], x.wish.rate, by);
    x.asked = .{};
    x.renew(false);
}
/// The next length of a buffer, in powers of two.
pub fn chooseFrames(x: *Interface, by: i32) void {
    const d = x.player() orelse return;
    var all: [12]u32 = undefined;
    var n: usize = 1;
    all[0] = 0;
    var f: u32 = 16;
    while (f <= 4096) : (f *= 2) if (f >= d.least and f <= d.most) {
        all[n] = f;
        n += 1;
    };
    x.wish.frames = step(all[0..n], x.wish.frames, by);
    // It takes it over when it begins.
    x.renew(true);
}
pub fn reserved(x: *const Interface, pair: usize) bool {
    if (pair >= @bitSizeOf(u64) / 2) return false; // CV reservations cover the first 64 physical outputs.
    return x.audio.cv.reserved.load(.acquire) >> @intCast(pair * 2) & 3 != 0;
}
/// The next pair for the master, or for what only the musician hears. That one may have
/// none of its own.
pub fn choosePair(x: *Interface, cue: bool, by: i32) void {
    if (x.cv.confirmed) Cv.off(x);
    const n: i32 = @intCast(@max(1, x.pairs()));
    const extra: i32 = @intFromBool(cue);
    var at: i32 = if (!cue) x.wish.main else if (x.wish.cue == Engine.no_cue) -1 else x.wish.cue;
    at = @mod(at + extra + by, n + extra) - extra;
    while (at >= 0 and x.reserved(@intCast(at))) {
        at = @mod(at + extra + std.math.sign(by), n + extra) - extra;
        if (by == 0) return;
    }
    if (cue) x.wish.cue = if (at < 0) Engine.no_cue else @intCast(at) else x.wish.main = @intCast(at);
    x.pass();
    x.save();
}
/// Whether plug-ins that are loaded from now on get a process of their own, in the song
/// and in the copy that is exported. Those that are here stay where they are.
pub fn part(x: *Interface, on: bool) void {
    const io = x.io orelse return;
    if (x.exe.len == 0) return;
    x.wish.apart = on;
    Plugin.Live.setup = if (on) .{ .io = io, .exe = x.exe } else null;
    Plugin.Worker.setup = if (on) .{ .io = io, .exe = x.exe } else null;
    _ = x.look();
}
pub fn choosePart(x: *Interface) void {
    x.part(Plugin.Live.setup == null);
    x.save();
}
fn step(all: []const u32, now: u32, by: i32) u32 {
    const at: i32 = @intCast(std.mem.findScalar(u32, all, now) orelse 0);
    return all[@intCast(@mod(at + by, @as(i32, @intCast(all.len))))];
}
fn renew(x: *Interface, again: bool) void {
    if (again) x.close();
    x.save();
    _ = x.look();
}
/// Milliseconds from the rack to the jacks on the back, as the device says it.
pub fn delay(x: *const Interface) f64 {
    const n = x.now orelse return 0;
    // The buffers may have changed since it began.
    const d = for (x.devices[0..x.count]) |*d| {
        if (d.id == n.id) break d;
    } else &n;
    return @as(f64, @floatFromInt(d.frames + d.late_out)) / d.rate * 1000;
}

const File = struct {
    output: Entry = .{},
    input: Entry = .{},
    rate: u32 = 0,
    frames: u32 = 0,
    master: u8 = 0,
    cue: ?u8 = null,
    plugins_apart: bool = false,
    cv: ?Cv.Profile = null,
    merged_inputs: ?Group.File = null,
    const Entry = struct { uid: []const u8 = "", name: []const u8 = "" };
};
/// Remembers what is chosen here from now on, and takes over what was last time.
pub fn remember(x: *Interface, io: std.Io, alloc: std.mem.Allocator, file: []const u8) void {
    x.io = io;
    x.file = file;
    const said = std.Io.Dir.cwd().readFileAlloc(io, file, alloc, .limited(1 << 16)) catch return;
    defer alloc.free(said);
    const parsed = std.json.parseFromSlice(File, alloc, said, .{ .ignore_unknown_fields = true }) catch return;
    defer parsed.deinit();
    const f = &parsed.value;
    if (f.cv) |profile| x.cv = Cv.restore(profile);
    // Never create an aggregate on startup or implicitly switch back to
    // a microphone. Show the last layout for deliberate reactivation.
    x.group = null;
    if (f.merged_inputs) |*group| {
        x.group = group.restore() catch Group{};
        if (x.group.?.count < 2) x.group = Group{};
    }
    x.wish = .{
        .uid = .{ .from(f.input.uid), .from(f.output.uid) },
        .name = .{ .from(f.input.name), .from(f.output.name) },
        .rate = if (std.mem.findScalar(u32, &Hardware.rates, f.rate) != null) f.rate else 0,
        .frames = if (f.frames >= 16 and f.frames <= 4096 and std.math.isPowerOfTwo(f.frames)) f.frames else 0,
        .main = if (f.master < sig.pairs) f.master else 0,
        .cue = if (f.cue) |c| (if (c < sig.pairs) c else Engine.no_cue) else Engine.no_cue,
        .apart = f.plugins_apart,
    };
}
pub fn save(x: *const Interface) void {
    const io = x.io orelse return;
    x.write(io) catch {};
}
fn write(x: *const Interface, io: std.Io) !void {
    var room: [32768]u8 = undefined;
    var fixed = std.heap.FixedBufferAllocator.init(&room);
    const w = &x.wish;
    const said = try std.json.Stringify.valueAlloc(fixed.allocator(), File{
        .input = .{ .uid = w.uid[0].text(), .name = w.name[0].text() },
        .output = .{ .uid = w.uid[1].text(), .name = w.name[1].text() },
        .rate = w.rate,
        .frames = w.frames,
        .master = w.main,
        .cue = if (w.cue == Engine.no_cue) null else w.cue,
        .plugins_apart = w.apart,
        .cv = x.cv.profile(),
        .merged_inputs = if (x.group) |*g| g.file() else null,
    }, .{ .whitespace = .indent_1 });
    if (std.fs.path.dirname(x.file)) |folder| try std.Io.Dir.cwd().createDirPath(io, folder);
    var more: [4096]u8 = undefined;
    var small = std.heap.FixedBufferAllocator.init(&more);
    try Project.save(io, small.allocator(), x.file, said);
}

/// Stands in for the system in tests.
pub const Fake = struct {
    pub var there: [4]Device = undefined;
    pub var count: usize = 0;
    pub var out: u32 = 0;
    pub var in: u32 = 0;
    pub var starts: usize = 0;
    pub var stops: usize = 0;
    pub var works = true;
    /// Looks until a device has taken on a rate, or never.
    pub var lazy: usize = 1;
    var wanted: ?struct { u32, f64 } = null;
    pub var running: ?u32 = null;
    pub var alert: u32 = 1;
    pub var mapped = true;
    fn alerts() u32 {
        return alert;
    }
    fn verify(a: *Audio, d: *const Device, confirm: bool) bool {
        if (confirm) a.cv.fault.store(false, .release);
        for (there[0..count]) |*current| if (current.id == d.id) {
            return mapped and current.uid.is(&d.uid) and current.outs == d.outs and current.rate == d.rate and
                current.transport == d.transport and current.permitted == d.permitted;
        };
        return false;
    }
    pub const system = System{ .list = list, .usual = which, .rate = rate, .frames = frames, .start = start, .stop = stop, .alerts = alerts, .verify = verify };

    pub fn device(id: u32, name: []const u8, ins: u32, outs: u32) Device {
        return .{ .id = id, .uid = .from(name), .name = .from(name), .ins = ins, .outs = outs, .rate = 48000, .can = 0b1111, .frames = 512, .least = 32, .most = 2048, .late_out = 48 };
    }
    pub fn reset() void {
        there[0] = device(1, "Speakers", 0, 2);
        there[1] = device(2, "Microphone", 1, 0);
        there[2] = device(3, "Desk", 24, 22);
        count = 3;
        alert = 1;
        mapped = true;
        out = 1;
        in = 2;
        starts = 0;
        stops = 0;
        works = true;
        lazy = 1;
        wanted = null;
        running = null;
    }
    fn list(to: *[Hardware.most]Device) usize {
        if (wanted) |w| if (lazy > 0) {
            lazy -= 1;
            if (lazy == 0) {
                for (there[0..count]) |*d| if (d.id == w[0]) {
                    d.rate = w[1];
                };
                wanted = null;
            }
        };
        @memcpy(to[0..count], there[0..count]);
        return count;
    }
    fn which(side: Side) u32 {
        return if (side == .in) in else out;
    }
    fn rate(id: u32, to: f64) bool {
        std.debug.assert(running == null);
        wanted = .{ id, to };
        return true;
    }
    fn frames(id: u32, n: u32) bool {
        for (there[0..count]) |*d| if (d.id == id) {
            std.debug.assert(n >= d.least and n <= d.most);
            d.frames = n;
        };
        return true;
    }
    fn start(a: *Audio, id: u32, outs: u32) !void {
        std.debug.assert(running == null and outs > 0);
        starts += 1;
        if (!works) return error.AudioDevice;
        running = id;
        a.device = id;
        a.channels = @min(outs, 2 * sig.pairs);
        a.sides.count = (a.channels + 1) / 2;
    }
    fn stop(_: *Audio) void {
        std.debug.assert(running != null);
        running = null;
        stops += 1;
    }
};
/// Up to the next look and a little further, with or without callbacks.
fn wait(x: *Interface, looks: usize, sound: bool) void {
    for (0..looks * pause) |_| {
        if (sound and Fake.running != null) _ = x.audio.calls.fetchAdd(1, .monotonic);
        _ = x.tick();
    }
}
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
test "the chosen interface plays, and when it goes the Mac's own does until it is back" {
    const alloc = std.testing.allocator;
    Fake.reset();
    const audio = try Audio.create(alloc, 48000);
    defer audio.destroy(alloc);
    var x = Interface{ .audio = audio, .system = Fake.system };
    defer x.close();
    try expect(x.look() and x.state == .open);
    try equal(1, Fake.running);
    try equal(1, x.pairs());
    try expect(!x.look());
    // Next in the list are the two that have outputs. The microphone is none of them.
    x.choose(.out, 1);
    try equal(1, Fake.running);
    x.choose(.out, 1);
    try equal(3, Fake.running);
    try equal(11, x.pairs());
    try expect(!x.misses(.out));
    x.choosePair(false, 1);
    x.choosePair(true, -1);
    try equal(1, audio.main.load(.monotonic));
    try equal(10, x.wish.cue);
    x.choosePair(true, 1);
    try equal(Engine.no_cue, x.wish.cue);
    // Somebody pulls the plug.
    wait(&x, 4, true);
    const starts = Fake.starts;
    Fake.count = 2;
    wait(&x, 2, true);
    try equal(1, Fake.running);
    try expect(x.misses(.out) and x.state == .open);
    // It comes back with another number.
    Fake.there[2].id = 9;
    Fake.count = 3;
    wait(&x, 2, true);
    try equal(9, Fake.running);
    try expect(!x.misses(.out));
    try equal(starts + 2, Fake.starts);
    // The Mac's choice does not count here.
    Fake.out = 9;
    wait(&x, 2, true);
    try equal(starts + 2, Fake.starts);
    x.choose(.out, 1);
    try expect(x.wish.uid[1].len == 0);
    // Without a choice, it does.
    Fake.out = 1;
    wait(&x, 2, true);
    try equal(1, Fake.running);
    // Nothing is left at all.
    Fake.count = 0;
    wait(&x, 2, true);
    try expect(x.state == .missing and Fake.running == null and x.pairs() == 0);
}
test "a 12-in stereo interface reconnects by UID without imposing its settings on fallback playback" {
    const alloc = std.testing.allocator;
    Fake.reset();
    Input.Fake.reset();
    Fake.there[2] = Fake.device(3, "SH-4d", 12, 2);
    Fake.there[2].rate = 44100;
    const uid = Fake.there[2].uid;
    const audio = try Audio.create(alloc, 48000);
    defer audio.destroy(alloc);
    const mic = try Input.create(alloc, 48000);
    defer mic.destroy(alloc);
    mic.system = Input.Fake.system;
    var x = Interface{
        .audio = audio,
        .input = mic,
        .system = Fake.system,
        .wish = .{ .uid = .{ uid, uid }, .rate = 44100, .frames = 128 },
    };
    defer x.close();
    try equal(44100, x.begins().?);
    _ = x.look();
    try equal(3, Fake.running);
    try equal(1, x.pairs());
    try equal(128, Fake.there[2].frames);
    Input.Fake.there = .{ .device = 3, .count = 12, .rate = 44100, .same = false, .converters = 0 };
    try expect(mic.tick(true) and mic.running);
    try equal(12, mic.channels());

    // Unplug while the input is between polls. Keep the Mac's stereo
    // output at 48 kHz and 512 frames, and leave its microphone alone.
    Fake.count = 2;
    Input.Fake.there = null;
    try expect(x.look());
    try equal(1, Fake.running);
    try equal(null, Fake.wanted);
    try equal(512, Fake.there[0].frames);
    try equal(48000, x.begins().?);
    try expect(mic.away and mic.wish == 0 and mic.output == 1);
    try expect(mic.tick(true) and mic.state == .missing);
    try equal(0, mic.channels());

    // The same UID returns at a different rate and with another HAL ID.
    Fake.there[2].id = 9;
    Fake.there[2].rate = 48000;
    Fake.there[2].frames = 512;
    Fake.count = 3;
    try expect(x.look() and x.state == .turning);
    try equal(9, Fake.wanted.?[0]);
    try expect(x.look() and x.state == .open);
    try equal(9, Fake.running);
    try equal(44100, x.now.?.rate);
    try equal(128, Fake.there[2].frames);
    try expect(!mic.away and mic.wish == 9 and mic.output == 9);
    Input.Fake.there = .{ .device = 9, .count = 12, .rate = 44100, .same = false, .converters = 0 };
    try expect(mic.tick(true) and mic.running);
    try equal(12, mic.channels());
    try equal(2, Input.Fake.starts);
    try equal(1, Input.Fake.stops);

    // A stable route must still respect polling and retry intervals.
    const rest = mic.rest;
    try expect(rest > 0 and !x.look());
    try equal(rest, mic.rest);
    // Input can disappear independently of the output and device ID.
    Fake.there[2].ins = 0;
    try expect(x.look() and mic.away and mic.rest == 0);
    try equal(9, Fake.running);
}
test "a rate and a length of the buffer are asked for once, and a device that will not have them plays" {
    const alloc = std.testing.allocator;
    Fake.reset();
    const audio = try Audio.create(alloc, 48000);
    defer audio.destroy(alloc);
    var x = Interface{ .audio = audio, .system = Fake.system };
    defer x.close();
    _ = x.look();
    x.chooseRate(-1);
    try equal(96000, x.wish.rate);
    wait(&x, 3, true);
    try expect(x.state == .open and x.now.?.rate == 96000);
    const starts = Fake.starts;
    wait(&x, 20, true);
    try equal(starts, Fake.starts);
    x.chooseFrames(1);
    try equal(32, x.wish.frames);
    try equal(32, Fake.there[0].frames);
    try expect(x.delay() > 0.8 and x.delay() < 0.9);
    x.chooseFrames(-1);
    x.chooseFrames(-1);
    try equal(2048, x.wish.frames);
    // This one says yes and does nothing.
    Fake.lazy = 0;
    x.chooseRate(-1);
    try expect(x.wish.rate == 88200 and x.state == .turning);
    wait(&x, 12, true);
    try expect(x.state == .open and x.now.?.rate == 96000);
    const again = Fake.starts;
    wait(&x, 12, true);
    try equal(again, Fake.starts);
}
test "a device that does not play is left alone for a while and then tried again" {
    const alloc = std.testing.allocator;
    Fake.reset();
    const audio = try Audio.create(alloc, 48000);
    defer audio.destroy(alloc);
    var x = Interface{ .audio = audio, .system = Fake.system };
    defer x.close();
    Fake.works = false;
    try expect(x.look() and x.state == .broken and Fake.starts == 1);
    wait(&x, penance - 1, true);
    try equal(1, Fake.starts);
    Fake.works = true;
    wait(&x, 2, true);
    try expect(x.state == .open);
    // It has stopped to ask for sound.
    wait(&x, patience + 2, false);
    try expect(x.state == .broken and Fake.running == null);
    wait(&x, penance + 1, true);
    try expect(x.state == .open);
}
test "the choice of an interface is there again the next time" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/sub/audio.json", .{tmp.sub_path});
    defer alloc.free(file);
    Fake.reset();
    const audio = try Audio.create(alloc, 48000);
    defer audio.destroy(alloc);
    var x = Interface{ .audio = audio, .system = Fake.system };
    defer x.close();
    x.remember(io, alloc, file);
    Fake.there[2].outs = 256;
    _ = x.look();
    x.choose(.out, -1);
    x.choose(.in, -1);
    x.chooseFrames(2);
    x.choosePair(true, 3);
    var y = Interface{ .audio = audio, .system = Fake.system };
    y.remember(io, alloc, file);
    try std.testing.expectEqualStrings("Desk", y.wish.uid[0].text());
    try std.testing.expectEqualStrings("Desk", y.wish.name[1].text());
    try expect(y.wish.frames == 64 and y.wish.cue == 2 and y.wish.main == 0 and y.wish.rate == 0);
    // Pair 99 and the final pair are valid on a 256-output interface.
    try equal(128, x.pairs());
    x.choosePair(false, -1);
    x.choosePair(true, 97);
    y.remember(io, alloc, file);
    try equal(127, y.wish.main);
    try equal(99, y.wish.cue);
    try equal(127, audio.main.load(.monotonic));
    // Whatever somebody has written into the file, nothing breaks.
    for ([_][]const u8{ "", "{", "{\"frames\":77,\"rate\":3,\"master\":200,\"cue\":128}" }) |text| {
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = file, .data = text });
        var z = Interface{ .audio = audio, .system = Fake.system };
        z.remember(io, alloc, file);
        try expect(z.wish.frames == 0 and z.wish.rate == 0 and z.wish.main == 0 and z.wish.cue == Engine.no_cue);
    }
}
