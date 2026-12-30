//! One tuning for all: MTS-ESP, by which plug-ins of many makers and other programs share
//! theirs. If the song has a tuning, the plug-ins follow it. If it has none and another
//! program or a plug-in leads, the instruments of the song follow that one.
//!
//! The sources of the interface are the official ones. The library that all of them share
//! exists only as a program from its maker. It normally has to be installed, and here it
//! lies in the app instead: once our copy is loaded, macOS gives it to every plug-in that
//! asks for the installed one, because it carries that path as its name. A copy that is
//! installed comes first.
const std = @import("std");
const Tuning = @import("theory").Tuning;
const Table = Tuning.Table;
const Atomic = @import("wide").Value;
const testing = @import("builtin").is_test;

pub const Part = enum { none, client, both };
pub const part: Part = @field(Part, @tagName(@import("options").mts));
pub const available = part != .none;

const standard = "/Library/Application Support/MTS-ESP/libMTS.dylib";
const Client = opaque {};
extern fn MTS_RegisterClient() *Client;
extern fn MTS_DeregisterClient(*Client) void;
extern fn MTS_HasMaster(*Client) bool;
extern fn MTS_ShouldFilterNote(*Client, i8, i8) bool;
extern fn MTS_NoteToFrequency(*Client, i8, i8) f64;
extern fn MTS_GetScaleName(*Client) ?[*:0]const u8;
extern fn MTS_RegisterMaster() void;
extern fn MTS_DeregisterMaster() void;
extern fn MTS_CanRegisterMaster() bool;
extern fn MTS_HasIPC() bool;
extern fn MTS_Reinitialize() void;
extern fn MTS_GetNumClients() c_int;
extern fn MTS_SetNoteTunings(*const [128]f64) void;
extern fn MTS_SetScaleName([*:0]const u8) void;
extern fn MTS_SetPeriodRatio(f64) void;
extern fn MTS_SetRefKey(i8) void;
extern fn MTS_FilterNote(bool, i8, i8) void;
extern fn MTS_ClearNoteFilter() void;

extern "c" fn dlopen(path: [*:0]const u8, mode: c_int) ?*anyopaque;
extern "c" fn dlsym(library: ?*anyopaque, name: [*:0]const u8) ?*anyopaque;
extern "c" fn _NSGetExecutablePath(buf: [*]u8, size: *u32) c_int;
const now_and_private = 2 | 4;

comptime {
    if (part == .both or (available and testing)) {
        @export(&openFor, .{ .name = "symbiosis_mts_open" });
        @export(&findFor, .{ .name = "symbiosis_mts_find" });
    }
}
fn openFor(path: [*:0]const u8, mode: c_int) callconv(.c) ?*anyopaque {
    // They ask for the one of Linux as well.
    if (!std.mem.eql(u8, std.mem.span(path), standard)) return null;
    if (testing) return if (Fake.there) @ptrCast(&Fake.there) else null;
    provide();
    const x = dlopen(path, mode);
    found = x != null;
    return x;
}
fn findFor(library: ?*anyopaque, what: [*:0]const u8) callconv(.c) ?*anyopaque {
    if (testing) return Fake.find(std.mem.span(what));
    return dlsym(library, what);
}

/// Any thread: from now on every plug-in in this process finds the library.
pub fn provide() void {
    if (!available or testing) return;
    if (provided.swap(true, .acq_rel)) return;
    if (dlopen(standard, now_and_private) != null) return;
    var buf: [2048]u8 = undefined;
    var size: u32 = buf.len;
    if (_NSGetExecutablePath(&buf, &size) != 0) return;
    const exe = std.mem.sliceTo(&buf, 0);
    const home = std.fs.path.dirname(std.fs.path.dirname(exe) orelse return) orelse return;
    var path: [2100]u8 = undefined;
    _ = dlopen(std.fmt.bufPrintSentinel(&path, "{s}/Frameworks/libMTS.dylib", .{home}, 0) catch return, now_and_private);
}
var provided: Atomic(bool) = .init(false);
var found: bool = testing;

pub const State = enum {
    /// Nobody has needed it yet.
    asleep,
    /// There is no library.
    missing,
    /// It is ready, and nobody leads.
    alone,
    /// Our song says how all are tuned.
    leading,
    /// Another one does, and our song goes by it.
    following,
    /// Another one does, but our song has a tuning of its own.
    apart,
};
var looks: u8 = 0;
/// Main thread only, like everything below that does not say otherwise.
pub var state: State = .asleep;
/// How many plug-ins and other programs listen to us.
pub var listeners: u32 = 0;
var client: ?*Client = null;
/// What the others have been told last.
var told: Tuning = .{};
/// Where it is written down that we lead. If we do not come to say goodbye, the library
/// waits for us for ever, and the next start clears that up.
pub const memo_name = "tuning-leader";
pub var memo: ?struct { io: std.Io, path: []const u8 } = null;

/// The tables of the one who leads. A copy of the song on another thread may read one
/// while the next ones come, so an old one is used again only much later.
var ring: [64]Table = @splat(.usual);
var turn: usize = 0;
var current: Atomic(?*const Table) = .init(null);
var title: [64]u8 = undefined;
var title_len: usize = 0;

/// Any thread: what a song without a tuning goes by, if another program leads.
pub fn followed() ?*const Table {
    return current.load(.acquire);
}
/// What the instruments of a song go by.
pub fn pitches(t: *const Tuning) Table {
    if (t.on() or t.mapped > 0) return t.table();
    return if (followed()) |x| x.* else .usual;
}
/// What the one who leads calls its tuning.
pub fn name() []const u8 {
    return title[0..title_len];
}

/// Several times a second. `wanted`: there are plug-ins, or somebody looks at this. Says
/// whether anything is different now. The song has to be told by the caller.
pub fn tend(wanted: bool, t: *const Tuning) bool {
    if (!available) return false;
    const tuned = part == .both and (t.on() or t.mapped > 0);
    if (state == .asleep) {
        if (!wanted and !tuned) return false;
        wake();
        if (!found) state = .missing;
    }
    if (state == .missing) return false;
    // Another Symbiosis may have broken down while it led, such as an export.
    if (part == .both and (state == .following or state == .apart)) {
        looks +%= 1;
        if (looks % 32 == 0 and orphaned() and MTS_HasIPC()) {
            write(false);
            MTS_Reinitialize();
        }
    }
    const before = .{ state, listeners };
    var changed = false;
    if (tuned) {
        rest();
        changed = lose();
        if (state != .leading) {
            if (MTS_CanRegisterMaster()) {
                MTS_RegisterMaster();
                state = .leading;
                write(true);
                say(t);
            } else state = .apart;
        } else if (!told.same(t)) say(t);
        listeners = if (state == .leading) @intCast(@max(0, MTS_GetNumClients())) else 0;
    } else {
        if (part == .both and state == .leading) leave();
        listeners = 0;
        const c = client orelse blk: {
            client = MTS_RegisterClient();
            break :blk client.?;
        };
        if (MTS_HasMaster(c)) {
            state = .following;
            changed = hear(c);
        } else {
            state = .alone;
            changed = lose();
        }
    }
    return changed or !std.meta.eql(before, .{ state, listeners });
}
/// Our own devices in another program. One of them has come. Not the audio thread.
pub fn join() void {
    if (part != .client) return;
    hold();
    defer busy.store(false, .release);
    guests += 1;
    if (guests > 1) return;
    wake();
    state = .alone;
}
/// One of them goes.
pub fn leaveAlone() void {
    if (part != .client) return;
    hold();
    defer busy.store(false, .release);
    guests -= 1;
    if (guests > 0) return;
    rest();
    _ = lose();
    state = .asleep;
}
/// The audio thread of one of them, several times a second. Another one may be at it.
pub fn listen() ?*const Table {
    if (part != .client) return null;
    if (busy.swap(true, .acquire)) return followed();
    defer busy.store(false, .release);
    if (client) |c| if (MTS_HasMaster(c)) {
        _ = hear(c);
    } else {
        _ = lose();
    };
    return followed();
}
fn hold() void {
    while (busy.swap(true, .acquire)) std.atomic.spinLoopHint();
}
var busy: Atomic(bool) = .init(false);
var guests: usize = 0;
/// Whoever has led is gone, and the library does not know it. The user has said so.
pub fn reset() void {
    if (part != .both or (state != .following and state != .apart) or !MTS_HasIPC()) return;
    MTS_Reinitialize();
}
/// Whether `reset` can do anything.
pub fn resettable() bool {
    return part == .both and (state == .following or state == .apart) and MTS_HasIPC();
}
/// Before the program ends.
pub fn quit() void {
    if (!available) return;
    if (part == .both and state == .leading) leave();
    rest();
    _ = lose();
    if (state != .missing) state = .asleep;
}

fn wake() void {
    // This is when their sources look for the library.
    if (part == .both) {
        const free = MTS_CanRegisterMaster();
        if (!free and orphaned() and MTS_HasIPC()) MTS_Reinitialize();
        if (free) write(false);
    } else {
        client = MTS_RegisterClient();
        if (!testing) found = true;
    }
}
fn rest() void {
    if (client) |c| MTS_DeregisterClient(c);
    client = null;
}
fn leave() void {
    MTS_DeregisterMaster();
    write(false);
    state = .alone;
}
fn say(t: *const Tuning) void {
    const table = t.table();
    var hertz: [128]f64 = undefined;
    for (&hertz, 0..) |*f, k| f.* = table.hertz(@intCast(k));
    MTS_SetNoteTunings(&hertz);
    MTS_ClearNoteFilter();
    for (0..128) |k| if (!table.plays(@intCast(k))) MTS_FilterNote(true, @intCast(k), -1);
    var buf: [t.title.len + 1]u8 = undefined;
    MTS_SetScaleName(std.fmt.bufPrintSentinel(&buf, "{s}", .{t.name()}, 0) catch unreachable);
    MTS_SetPeriodRatio(if (t.count == 0) 2 else @exp2(t.steps[t.count - 1] / 1200));
    MTS_SetRefKey(@intCast(t.key));
    told = t.*;
}
fn hear(c: *Client) bool {
    var x = Table{};
    for (0..128) |k| {
        const f = MTS_NoteToFrequency(c, @intCast(k), -1);
        // Whoever leads may be broken.
        if (std.math.isFinite(f) and f > 0) {
            const off = 12 * @log2(f / 440) + 69 - @as(f64, @floatFromInt(k));
            x.off[k] = if (@abs(off) < 1e-6) 0 else @floatCast(std.math.clamp(off, -200, 200));
        }
        if (MTS_ShouldFilterNote(c, @intCast(k), -1)) x.silence(@intCast(k));
    }
    const text = std.mem.sliceTo(MTS_GetScaleName(c) orelse "", 0);
    var t = Tuning{};
    t.call(text[0..@min(text.len, 256)]);
    const renamed = !std.mem.eql(u8, t.name(), name());
    title_len = t.name().len;
    @memcpy(title[0..title_len], t.name());
    if (current.load(.monotonic)) |old| if (old.same(&x)) return renamed;
    turn = (turn + 1) % ring.len;
    ring[turn] = x;
    current.store(&ring[turn], .release);
    return true;
}
fn lose() bool {
    title_len = 0;
    return current.swap(null, .acq_rel) != null;
}

fn write(leads: bool) void {
    const m = memo orelse return;
    const dir = std.Io.Dir.cwd();
    if (!leads) return dir.deleteFile(m.io, m.path) catch {};
    var buf: [16]u8 = undefined;
    dir.writeFile(m.io, .{ .sub_path = m.path, .data = std.fmt.bufPrint(&buf, "{d}", .{std.c.getpid()}) catch return }) catch {};
}
/// Whether the one who led was us, and that program no longer runs.
fn orphaned() bool {
    const m = memo orelse return false;
    var buf: [16]u8 = undefined;
    const text = std.Io.Dir.cwd().readFile(m.io, m.path, &buf) catch return false;
    const pid = std.fmt.parseInt(std.c.pid_t, text, 10) catch return false;
    // Signal 0 only asks. A number that nobody has says so.
    return pid > 0 and std.c.kill(pid, @fromBackingInt(@as(@typeInfo(std.c.SIG).@"enum".tag_type, 0))) != 0;
}

/// The library as the tests see it. The real one would retune the plug-ins of a program
/// that happens to run on this computer.
pub const Fake = struct {
    pub var there = true;
    pub var master = false;
    pub var clients: c_int = 0;
    pub var hertz: [128]f64 = @splat(440);
    pub var filtered: [128]bool = @splat(false);
    pub var called: [64:0]u8 = @splat(0);
    pub var period: f64 = 2;
    pub var resets: usize = 0;

    pub fn begin() void {
        quit();
        there = true;
        master = false;
        resets = 0;
        blank();
    }
    fn blank() void {
        for (&hertz, 0..) |*f, k| f.* = 440 * @exp2((@as(f64, @floatFromInt(k)) - 69) / 12);
        filtered = @splat(false);
        called = @splat(0);
        @memcpy(called[0..6], "12-TET");
        period = 2;
    }
    fn find(which: []const u8) ?*anyopaque {
        inline for (.{
            .{ "RegisterClient", &come },
            .{ "DeregisterClient", &go },
            .{ "HasMaster", &hasMaster },
            .{ "HasIPC", &yes },
            .{ "GetVersionNumber", &version },
            .{ "ShouldFilterNote", &filters },
            .{ "GetTuningTable", &tableOf },
            .{ "GetScaleName", &nameOf },
            .{ "RegisterMaster", &lead },
            .{ "DeregisterMaster", &unlead },
            .{ "Reinitialize", &again },
            .{ "GetNumClients", &count },
            .{ "SetNoteTunings", &set },
            .{ "SetScaleName", &rename },
            .{ "SetPeriodRatio", &setPeriod },
            .{ "FilterNote", &filter },
            .{ "ClearNoteFilter", &unfilter },
        }) |x| if (std.mem.eql(u8, which, "MTS_" ++ x[0])) return @ptrCast(@constCast(x[1]));
        return null;
    }
    fn come() callconv(.c) void {
        clients += 1;
    }
    fn go() callconv(.c) void {
        clients -= 1;
    }
    fn hasMaster() callconv(.c) bool {
        return master;
    }
    fn yes() callconv(.c) bool {
        return true;
    }
    fn version() callconv(.c) c_int {
        return 0x10003;
    }
    fn filters(k: i8, _: i8) callconv(.c) bool {
        return filtered[@intCast(k)];
    }
    fn tableOf() callconv(.c) *const [128]f64 {
        return &hertz;
    }
    fn nameOf() callconv(.c) [*:0]const u8 {
        return &called;
    }
    fn lead(_: ?*anyopaque) callconv(.c) void {
        master = true;
    }
    fn unlead() callconv(.c) void {
        master = false;
        blank();
    }
    fn again() callconv(.c) void {
        resets += 1;
        clients = 0;
        unlead();
    }
    fn count() callconv(.c) c_int {
        return clients;
    }
    fn set(f: *const [128]f64) callconv(.c) void {
        hertz = f.*;
    }
    fn rename(text: [*:0]const u8) callconv(.c) void {
        called = @splat(0);
        const x = std.mem.span(text);
        @memcpy(called[0..@min(x.len, 64)], x[0..@min(x.len, 64)]);
    }
    fn setPeriod(x: f64) callconv(.c) void {
        period = x;
    }
    fn filter(on: bool, k: i8, _: i8) callconv(.c) void {
        filtered[@intCast(k)] = on;
    }
    fn unfilter() callconv(.c) void {
        filtered = @splat(false);
    }
};
