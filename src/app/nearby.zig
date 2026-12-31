//! What is near this computer without a cable of its own: instruments and controllers
//! over Bluetooth, and controllers and other computers over Ethernet or Wi-Fi. One list
//! for both, and one way for their messages. Main thread, except where it says so.
const std = @import("std");
const control = @import("control");
const wire = control.wire;
const lan = control.lan;
const Seal = control.Seal;
const Network = control.Network;
const Bluetooth = @import("bluetooth.zig");
const Native = @import("../performance/native.zig");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Midi = @import("midi.zig");
const Engine = @import("../rack/engine.zig");
const Follower = @import("../rack/sync.zig");
const Label = @import("../rack/label.zig");
const Nearby = @This();

pub const Key = union(enum) {
    bluetooth: Bluetooth.Id,
    network: u64,
    pub fn is(a: *const Key, b: *const Key) bool {
        return std.meta.eql(a.*, b.*);
    }
};
pub const State = enum {
    /// It is there, and nobody uses it.
    found,
    /// It was used before, and comes back by itself.
    away,
    connecting,
    /// A controller of the network whose code we do not have, or have wrong.
    locked,
    connected,
    /// It speaks a newer language than this version understands.
    newer,
};
/// A line of the list.
pub const Row = struct {
    key: Key,
    name: Label = .{},
    midi: bool = false,
    control: bool = false,
    /// Another computer that gives its clock away, and whether we follow it.
    leads: bool = false,
    followed: bool = false,
    state: State = .found,
    /// The code that was typed is not the one that it shows.
    wrong: bool = false,
    strength: i32 = 0,
    ip: [4]u8 = @splat(0),
    /// It hangs on a USB cable.
    cable: bool = false,
    /// macOS did not take its MIDI over.
    apart: bool = false,
};
pub const most_rows = Bluetooth.most + Network.most_peers + most_saved;
const most_saved = 32;
const most_controllers = 8;
pub const most_leaders = 16;
const Saved = struct { key: Key, name: Label = .{}, code: ?Seal.Code = null, wrong: bool = false };
const Follows = struct { id: u64, code: Seal.Code };
const Controller = struct {
    key: Key,
    native: Native,
    /// It is gone, but the engine had no room yet for the end of its notes.
    leaves: bool = false,
};

alloc: std.mem.Allocator,
midi: ?*Midi = null,
io: ?std.Io = null,
file: []const u8 = "",
bluetooth: Bluetooth = .{},
network: ?*Network = null,
/// Looks for tablets on USB cables and by Bonjour. The window asks for it. Tests do not.
finds: ?control.Finder.Options = null,
finder: std.atomic.Value(?*control.Finder) = .init(null),
/// What other computers see.
name: []const u8 = "Symbiosis",
leads: bool = false,
/// What a computer has to type before it follows our clock. Made when first needed.
code: ?Seal.Code = null,
/// The codes of those that we have followed.
leaders: [most_leaders]Follows = undefined,
leader_count: usize = 0,
follows: ?u64 = null,
follows_name: Label = .{},
outside: Midi.Outside = undefined,
saved: [most_saved]Saved = undefined,
saved_count: usize = 0,
controllers: [most_controllers]?*Controller = @splat(null),
ticks: u32 = 0,
/// For how many rounds the radio has searched.
scanned: u32 = 0,
shown: u64 = 0,
/// Wakes the main thread, from any thread. It has to call `hear` then.
bell: std.atomic.Value(?*const fn () void) = .init(null),
/// Tests listen somewhere else.
options: Network.Options = .{},

/// Before the song and the MIDI devices go.
pub fn close(n: *Nearby, s: *Session) void {
    n.bell.store(null, .release);
    n.leaveNetwork();
    n.bluetooth.close();
    for (&n.controllers) |*c| if (c.*) |x| {
        x.native.meet(s);
        _ = x.native.end(Midi.now());
        n.alloc.destroy(x);
        c.* = null;
    };
}

// ---- What is remembered on this computer.

const File = struct {
    symbiosis: u32 = 1,
    network: bool = false,
    code: []const u8 = "",
    devices: []const Entry = &.{},
    leaders: []const Entry = &.{},
    const Entry = struct { name: []const u8 = "", bluetooth: []const u8 = "", network: []const u8 = "", code: []const u8 = "" };
};
/// Devices that were used before come back by themselves. Who has none is not asked
/// for permission.
pub fn remember(n: *Nearby, io: std.Io, file: []const u8) void {
    n.io = io;
    n.file = file;
    const said = std.Io.Dir.cwd().readFileAlloc(io, file, n.alloc, .limited(1 << 20)) catch return;
    defer n.alloc.free(said);
    const parsed = std.json.parseFromSlice(File, n.alloc, said, .{ .ignore_unknown_fields = true }) catch return;
    defer parsed.deinit();
    for (parsed.value.devices) |*e| {
        if (n.saved_count == most_saved) break;
        const key: Key = if (e.bluetooth.len == 36) .{ .bluetooth = e.bluetooth[0..36].* } else .{ .network = std.fmt.parseInt(u64, e.network, 16) catch continue };
        if (n.savedAt(&key) != null) continue;
        n.saved[n.saved_count] = .{ .key = key, .name = .from(e.name), .code = Seal.read(e.code) };
        n.saved_count += 1;
    }
    n.code = Seal.read(parsed.value.code);
    for (parsed.value.leaders) |*e| n.learn(std.fmt.parseInt(u64, e.network, 16) catch continue, Seal.read(e.code) orelse continue);
    if (parsed.value.network) n.setNetwork(true) catch {};
    for (n.saved[0..n.saved_count]) |*x| if (x.key == .bluetooth) {
        n.bluetooth.start();
        break;
    };
}
fn save(n: *Nearby) void {
    n.write() catch {};
}
fn write(n: *Nearby) !void {
    const io = n.io orelse return;
    var arena = std.heap.ArenaAllocator.init(n.alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const all = try a.alloc(File.Entry, n.saved_count);
    for (all, n.saved[0..n.saved_count]) |*e, *x| e.* = switch (x.key) {
        .bluetooth => |*id| .{ .name = x.name.text(), .bluetooth = id },
        .network => |id| .{ .name = x.name.text(), .network = try std.fmt.allocPrint(a, "{x}", .{id}), .code = if (x.code) |code| try a.dupe(u8, &Seal.show(code)) else "" },
    };
    const leaders = try a.alloc(File.Entry, n.leader_count);
    for (leaders, n.leaders[0..n.leader_count]) |*e, *x| e.* = .{ .network = try std.fmt.allocPrint(a, "{x}", .{x.id}), .code = try a.dupe(u8, &Seal.show(x.code)) };
    const own = if (n.code) |code| try a.dupe(u8, &Seal.show(code)) else "";
    const said = try std.json.Stringify.valueAlloc(a, File{ .network = n.network != null, .code = own, .devices = all, .leaders = leaders }, .{ .whitespace = .indent_1 });
    if (std.fs.path.dirname(n.file)) |folder| try std.Io.Dir.cwd().createDirPath(io, folder);
    try Project.save(io, a, n.file, said);
}
fn savedAt(n: *const Nearby, key: *const Key) ?usize {
    for (n.saved[0..n.saved_count], 0..) |*x, i| if (x.key.is(key)) return i;
    return null;
}

pub fn leaderCode(n: *const Nearby, id: u64) ?Seal.Code {
    for (n.leaders[0..n.leader_count]) |*x| if (x.id == id) return x.code;
    return null;
}
/// The newest is kept at the end, and the oldest makes room.
pub fn learn(n: *Nearby, id: u64, code: Seal.Code) void {
    var at = for (n.leaders[0..n.leader_count], 0..) |*x, i| {
        if (x.id == id) break i;
    } else n.leader_count;
    if (at == most_leaders) at = 0;
    if (at < n.leader_count) {
        std.mem.copyForwards(Follows, n.leaders[at .. n.leader_count - 1], n.leaders[at + 1 .. n.leader_count]);
        n.leader_count -= 1;
    }
    n.leaders[n.leader_count] = .{ .id = id, .code = code };
    n.leader_count += 1;
}
/// The one that this computer shows when it leads.
pub fn ownCode(n: *Nearby) Seal.Code {
    if (n.code) |code| return code;
    var random: [12]u8 = undefined;
    Network.random(&random);
    n.code = Seal.make(random);
    n.save();
    return n.code.?;
}

// ---- What somebody chooses.

pub fn setNetwork(n: *Nearby, on: bool) !void {
    if (on == (n.network != null)) return;
    if (on) {
        var how = n.options;
        how.name = n.name;
        how.hooks = .{ .context = n, .pulse = pulse, .recall = recall, .ring = ring, .seek = seek };
        n.network = try Network.open(n.alloc, how);
        // Without it, everybody is still found who can call out.
        if (n.finds) |x| n.finder.store(control.Finder.open(n.alloc, n.network.?, x) catch null, .release);
    } else n.leaveNetwork();
    n.save();
}
/// Takes the network away, and everything that hangs on it.
fn leaveNetwork(n: *Nearby) void {
    const x = n.network orelse return;
    n.lead(false) catch {};
    n.follow(null) catch {};
    n.network = null;
    if (n.finder.swap(null, .acq_rel)) |f| f.close(n.alloc);
    x.close(n.alloc);
    for (&n.controllers) |c| if (c) |k| if (k.key == .network) {
        k.leaves = true;
    };
}
const Missing = error{ NoMidi, NoNetwork, NeedsCode };
/// The clock of this song for everybody who wants it. Nobody leads and follows at once.
pub fn lead(n: *Nearby, on: bool) Missing!void {
    if (on == n.leads) return;
    const m = n.midi orelse return error.NoMidi;
    const x = n.network orelse return error.NoNetwork;
    if (on) try n.follow(null);
    n.leads = on;
    n.outside = .{ .context = x, .send = give };
    // What sends has to be ready before, and gone after.
    if (on) x.lead(n.ownCode());
    m.share(if (on) &n.outside else null);
    if (!on) x.lead(null);
}
pub fn follow(n: *Nearby, id: ?u64) Missing!void {
    if (id == n.follows) return;
    const m = n.midi orelse return error.NoMidi;
    const x = n.network orelse return error.NoNetwork;
    const who: ?Network.Leader = if (id) |it| .{ .id = it, .code = n.leaderCode(it) orelse return error.NeedsCode } else null;
    if (id != null) try n.lead(false);
    n.follows = id;
    x.follow(who);
    m.yieldTo(id != null);
}
/// The code that the leader shows, as somebody has typed it.
pub fn followWith(n: *Nearby, id: u64, typed: []const u8) !void {
    n.learn(id, Seal.read(typed) orelse return error.NotACode);
    n.save();
    // Also with another code for the one that is followed already.
    if (n.follows == id) n.follows = null;
    try n.follow(id);
}
pub fn connect(n: *Nearby, key: *const Key, name: *const Label) !void {
    if (n.savedAt(key) == null) {
        if (n.saved_count == most_saved) return error.TooManyDevices;
        n.saved[n.saved_count] = .{ .key = key.*, .name = name.* };
        n.saved_count += 1;
        n.save();
    }
    switch (key.*) {
        .bluetooth => |*id| {
            n.bluetooth.start();
            n.bluetooth.connect(id);
        },
        // Without its code there is no use in calling. If it is not there now, `tick`
        // asks again.
        .network => |id| {
            const net = n.network orelse return error.NoNetwork;
            const code = n.saved[n.savedAt(key).?].code orelse return;
            net.call(id, code) catch |e| if (e != error.NotThere) return e;
        },
    }
}
/// The code that the controller shows, as somebody has typed it.
pub fn pair(n: *Nearby, id: u64, typed: []const u8) !void {
    const code = Seal.read(typed) orelse return error.NotACode;
    const key = Key{ .network = id };
    const x = &n.saved[n.savedAt(&key) orelse return error.NotThere];
    x.code = code;
    x.wrong = false;
    n.save();
    const net = n.network orelse return error.NoNetwork;
    net.hangUp(id);
    net.call(id, code) catch |e| if (e != error.NotThere) return e;
}
/// It does not come back by itself either.
pub fn disconnect(n: *Nearby, key: *const Key) void {
    if (n.savedAt(key)) |i| {
        n.saved_count -= 1;
        std.mem.copyForwards(Saved, n.saved[i..n.saved_count], n.saved[i + 1 .. n.saved_count + 1]);
        n.save();
    }
    switch (key.*) {
        .bluetooth => |*id| n.bluetooth.disconnect(id),
        .network => |id| if (n.network) |x| x.hangUp(id),
    }
    if (n.controller(key)) |c| c.leaves = true;
}

/// Everything that is there, and what was used before.
pub fn rows(n: *Nearby, to: *[most_rows]Row) []const Row {
    var count: usize = 0;
    for (n.bluetooth.peers[0..n.bluetooth.count]) |*p| {
        const key = Key{ .bluetooth = p.id };
        to[count] = .{
            .key = key,
            .name = p.name,
            .midi = p.midi,
            .control = p.control,
            .strength = p.strength,
            .apart = p.apart,
            .state = switch (p.state) {
                .found => .found,
                .connecting => .connecting,
                .connected => if (n.refused(&key)) .newer else .connected,
            },
        };
        count += 1;
    }
    var peers: [Network.most_peers]Network.Peer = undefined;
    if (n.network) |x| for (x.list(&peers)) |*p| {
        const key = Key{ .network = p.id };
        to[count] = .{
            .key = key,
            .name = .from(p.text()),
            .control = p.control != 0,
            .midi = p.control != 0,
            .leads = p.leads,
            .followed = n.follows == p.id,
            .ip = p.data.ip,
            .cable = p.cable,
            .state = if (n.controller(&key) != null) (if (n.refused(&key)) .newer else .connected) else .found,
            .wrong = n.follows == p.id and x.status().leader == .wrong,
        };
        if (n.controller(&key) == null) if (n.savedAt(&key)) |i| {
            const it = &n.saved[i];
            to[count].wrong = it.wrong;
            to[count].state = if (p.control != 0 and (it.code == null or it.wrong)) .locked else .connecting;
        };
        count += 1;
    };
    for (n.saved[0..n.saved_count]) |*x| {
        for (to[0..count]) |*r| {
            if (r.key.is(&x.key)) {
                if (r.name.len == 0 or r.cable) r.name = x.name;
                break;
            }
        } else {
            to[count] = .{ .key = x.key, .name = x.name, .state = .away };
            count += 1;
        }
    }
    return to[0..count];
}
fn refused(n: *const Nearby, key: *const Key) bool {
    return (n.controller(key) orelse return false).native.host.phase == .refused;
}
fn controller(n: *const Nearby, key: *const Key) ?*Controller {
    for (&n.controllers) |c| if (c) |x| if (!x.leaves and x.key.is(key)) return x;
    return null;
}

// ---- Threads of the network and of the MIDI clock.

fn of(context: ?*anyopaque) *Nearby {
    return @ptrCast(@alignCast(context.?));
}
fn ring(context: ?*anyopaque) void {
    if (of(context).bell.load(.acquire)) |f| f();
}
fn seek(context: ?*anyopaque) void {
    if (of(context).finder.load(.acquire)) |f| f.wake();
}
fn recall(context: ?*anyopaque) void {
    const m = of(context).midi orelse return;
    m.engine.recall.store(true, .release);
}
fn pulse(context: ?*anyopaque, p: *const lan.Pulse) void {
    const m = of(context).midi orelse return;
    m.pulse(.{ .time = ticksOf(p.time), .place = p.place, .what = switch (p.status) {
        0xf2 => .place,
        0xf8 => .tick,
        0xfa => .start,
        0xfb => .go_on,
        0xfc => .halt,
        else => return,
    } });
}
fn give(context: *anyopaque, s: *const Engine.Sent) void {
    const x: *Network = @ptrCast(@alignCast(context));
    x.tell(.{
        .time = nanosOf(if (s.time == 0) Midi.now() else s.time),
        .status = s.message[0],
        .late = s.late,
        .place = if (s.message[0] == 0xf2) @as(u14, @intCast(s.message[2] & 127)) << 7 | (s.message[1] & 127) else 0,
    });
}
/// Between the units of the computer's clock and nanoseconds.
fn ticksOf(ns: u64) u64 {
    return @intFromFloat(@round(@as(f64, @floatFromInt(ns)) * Midi.second() / 1e9));
}
fn nanosOf(ticks: u64) u64 {
    return @intFromFloat(@round(@as(f64, @floatFromInt(ticks)) * 1e9 / Midi.second()));
}

// ---- The main thread's round.

/// Takes what controllers have sent. True if the song has heard something.
pub fn hear(n: *Nearby, s: *Session, locked: bool) bool {
    var any = false;
    while (n.bluetooth.take()) |x| {
        const key = Key{ .bluetooth = x.id };
        switch (x.what) {
            .opened => n.meet(s, &key),
            .closed => n.lose(&key),
            .frame => any = n.obey(s, &key, x.frame(), locked) or any,
        }
    }
    if (n.network) |net| while (net.take()) |x| {
        const key = Key{ .network = x.id };
        switch (x.what) {
            .opened => {
                if (n.savedAt(&key)) |i| n.saved[i].wrong = false;
                n.meet(s, &key);
            },
            .closed => n.lose(&key),
            .refused => {
                if (n.savedAt(&key)) |i| n.saved[i].wrong = true;
                n.lose(&key);
            },
            .frame => any = n.obey(s, &key, x.frame(), locked) or any,
        }
    };
    n.show(s);
    return any;
}
fn meet(n: *Nearby, s: *Session, key: *const Key) void {
    n.lose(key);
    // Somebody may have changed their mind while it was on its way.
    if (n.savedAt(key) == null) return n.disconnect(key);
    const place = for (&n.controllers) |*c| {
        if (c.* == null) break c;
    } else return n.disconnect(key);
    const c = n.alloc.create(Controller) catch return n.disconnect(key);
    c.* = .{ .key = key.*, .native = .init(s) };
    c.native.host.name = .from(n.name);
    place.* = c;
}
fn lose(n: *Nearby, key: *const Key) void {
    if (n.controller(key)) |c| c.leaves = true;
}
fn obey(n: *Nearby, s: *Session, key: *const Key, frame: []const u8, locked: bool) bool {
    const c = n.controller(key) orelse return false;
    c.native.meet(s);
    const any = c.native.receive(frame, Network.now(), Midi.now(), locked);
    // What hangs on a cable only says its name once somebody asks.
    const said = Label.from(c.native.host.device.text());
    if (said.len > 0) if (n.savedAt(key)) |i| if (!std.mem.eql(u8, said.text(), n.saved[i].name.text())) {
        n.saved[i].name = said;
        n.save();
    };
    return any;
}
/// Tells every controller what has changed, as far as its connection takes it.
fn show(n: *Nearby, s: *Session) void {
    const now = Network.now();
    for (&n.controllers) |*place| {
        const c = place.* orelse continue;
        c.native.meet(s);
        if (c.leaves) {
            if (!c.native.end(Midi.now())) continue;
            n.alloc.destroy(c);
            place.* = null;
            continue;
        }
        // Notes that found no room end now.
        c.native.live.dispatch(Midi.now());
        if (c.native.host.phase == .waiting) continue;
        var buf: [wire.most_frame]u8 = undefined;
        const first = n.room(&c.key);
        if (first == 0) continue;
        const state = c.native.state();
        // Enough for all of it, and still not for ever.
        for (0..128) |_| {
            const free = n.room(&c.key);
            if (free < wire.least_frame) break;
            const frame = c.native.host.next(&state, now, buf[0..free]) orelse break;
            switch (c.key) {
                .bluetooth => |*id| n.bluetooth.send(id, frame),
                .network => |id| _ = n.network.?.send(id, frame),
            }
        }
    }
}
fn room(n: *Nearby, key: *const Key) usize {
    return switch (key.*) {
        .bluetooth => |*id| n.bluetooth.room(id),
        .network => |id| if (n.network) |x| (if (x.ready(id)) wire.most_frame else 0) else 0,
    };
}
/// Thirty times in a second. True if the list on the screen looks different now.
pub fn tick(n: *Nearby) bool {
    n.ticks +%= 1;
    // Those that were used before are called again once in a while.
    if (n.ticks % 30 == 1) for (n.saved[0..n.saved_count]) |*x| switch (x.key) {
        .bluetooth => |*id| if (n.bluetooth.power == .on) n.bluetooth.remember(id, x.name.text()),
        // With a code that was turned down, only twice in a minute.
        .network => |id| if (n.network) |net| if (x.code) |code| {
            if (!x.wrong or n.ticks % 900 == 1) net.call(id, code) catch {};
        },
    };
    // A radio that searches takes power, and disturbs what plays over it.
    if (n.bluetooth.scanning) {
        n.scanned +|= 1;
        if (n.scanned > 30 * 60) n.bluetooth.scan(false);
    } else n.scanned = 0;
    if (n.ticks % 6 != 0) return false;
    const now = n.picture();
    defer n.shown = now;
    return now != n.shown;
}
/// Everything that the list shows, as one number.
fn picture(n: *Nearby) u64 {
    var h = std.hash.Wyhash.init(n.bluetooth.turns);
    var buf: [most_rows]Row = undefined;
    for (n.rows(&buf)) |*r| {
        h.update(r.name.text());
        h.update(&.{ @intFromBool(r.midi), @intFromBool(r.control), @intFromBool(r.leads), @intFromBool(r.followed), @backingInt(r.state) });
        h.update(&r.ip);
        // A little more or less says nothing.
        h.update(std.mem.asBytes(&@divTrunc(r.strength, 6)));
    }
    if (n.network) |x| {
        const st = x.status();
        h.update(std.mem.asBytes(&[_]u32{ @intCast(st.followers), @backingInt(st.leader), st.trip / 500 }));
    }
    h.update(&.{ @intFromBool(n.leads), @intFromBool(n.network != null), @backingInt(n.bluetooth.power), @intFromBool(n.bluetooth.scanning) });
    return h.final();
}
test {
    _ = @import("nearby_tests.zig");
}
