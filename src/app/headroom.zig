//! Track admission follows the cost of playing this song on the attached
//! device. The control thread samples cumulative work. No OS queries, memory
//! allocation or admission decisions belong in the audio callback.
const std = @import("std");
const builtin = @import("builtin");
const Headroom = @This();

pub const Work = struct {
    spent_ns: u64 = 0,
    budget_ns: u64 = 0,
};
const Ticks = [4]u32;
const Window = struct {
    at: u64,
    work: ?Work,
    ticks: ?Ticks,
    metal_seconds: ?f64,
};
const interval = 250 * std.time.ns_per_ms;

/// All readings are thousandths. RT is the fraction of the buffer deadline
/// spent rendering, CPU covers all logical processors, GPU covers only the
/// timed Metal command buffers submitted by this application.
rt: ?u16 = null,
cpu: ?u16 = null,
gpu: ?u16 = null,
full: bool = false,
ease_graphics: bool = false,
last: ?Window = null,
hot: u8 = 0,
cool: u8 = 0,
light: u8 = 0,

extern "c" fn host_statistics(port: u32, flavor: c_int, ticks: *Ticks, count: *u32) c_int;
extern "kernel32" fn GetSystemTimes(idle: *u64, kernel: *u64, user: *u64) callconv(.winapi) c_int;

fn linuxTicks(first_line: []const u8) ?Ticks {
    var words = std.mem.tokenizeScalar(u8, first_line, ' ');
    if (!std.mem.eql(u8, words.next() orelse return null, "cpu")) return null;
    // user, nice, kernel, idle, iowait, IRQ, soft IRQ, steal.
    // Guest accounting is already included in user and nice.
    var fields: [8]u32 = undefined;
    for (&fields) |*n| {
        const value = std.fmt.parseInt(u64, words.next() orelse return null, 10) catch return null;
        n.* = @truncate(value);
    }
    return .{ fields[0], fields[2] +% fields[5] +% fields[6] +% fields[7], fields[3] +% fields[4], fields[1] };
}

fn cpuTicks() ?Ticks {
    if (builtin.os.tag == .linux) {
        const linux = std.os.linux;
        const file = linux.open("/proc/stat", .{ .CLOEXEC = true }, 0);
        if (file > std.math.maxInt(linux.fd_t)) return null;
        const fd: linux.fd_t = @intCast(file);
        defer _ = linux.close(fd);
        var buf: [512]u8 = undefined;
        const len = linux.read(fd, &buf, buf.len);
        if (len > buf.len) return null;
        const newline = std.mem.findScalar(u8, buf[0..len], '\n') orelse return null;
        return linuxTicks(buf[0..newline]);
    }
    if (builtin.os.tag == .windows) {
        var user: u64 = undefined;
        var kernel: u64 = undefined;
        var idle: u64 = undefined;
        if (GetSystemTimes(&idle, &kernel, &user) == 0 or kernel < idle) return null;
        // The Windows kernel counter includes idle time, in 100 ns units.
        return .{ @truncate(user / 10000), @truncate((kernel - idle) / 10000), @truncate(idle / 10000), 0 };
    }
    if (builtin.os.tag != .macos) return null;
    const host = std.c.mach_host_self();
    defer _ = std.c.mach_port_deallocate(std.c.mach_task_self(), host);
    var ticks: Ticks = undefined;
    var count: u32 = ticks.len;
    const host_cpu_load_info = 3;
    if (host_statistics(host, host_cpu_load_info, &ticks, &count) != 0 or count != ticks.len) return null;
    return ticks;
}

fn cpuShare(before: ?Ticks, after: ?Ticks) ?u16 {
    const first = before orelse return null;
    const last = after orelse return null;
    // Host CPU load counters wrap independently. Mach reports idle at index 2.
    var all: u64 = 0;
    for (first, last) |a, b| all += b -% a;
    if (all == 0) return null;
    const idle = last[2] -% first[2];
    return @intCast((all - idle) * 1000 / all);
}

fn audioShare(before: ?Work, after: ?Work) ?u16 {
    const a = before orelse return null;
    const b = after orelse return null;
    if (b.budget_ns <= a.budget_ns or b.spent_ns < a.spent_ns) return null;
    const elapsed: f64 = @floatFromInt(b.spent_ns - a.spent_ns);
    const budget: f64 = @floatFromInt(b.budget_ns - a.budget_ns);
    return @intFromFloat(@min(9999, elapsed * 1000 / budget));
}

fn gpuShare(before: ?f64, after: ?f64, elapsed_ns: u64) ?u16 {
    const seconds = (after orelse return null) - (before orelse return null);
    if (!std.math.isFinite(seconds) or seconds < 0) return null;
    const ns: f64 = @floatFromInt(elapsed_ns);
    return @intFromFloat(@min(1000, seconds * 1e12 / ns));
}

/// Main thread, or the control loop of a hardware player. Work is null when
/// the device is offline. A false result means no display update is needed.
pub fn sample(h: *Headroom, now_ns: u64, work: ?Work, metal_seconds: ?f64) bool {
    if (h.last) |last| {
        if ((last.work == null) == (work == null) and now_ns -| last.at < interval) return false;
    }
    const old = .{ h.rt, h.cpu, h.gpu, h.full, h.ease_graphics };
    h.update(.{ .at = now_ns, .work = work, .ticks = cpuTicks(), .metal_seconds = metal_seconds });
    return !std.meta.eql(old, .{ h.rt, h.cpu, h.gpu, h.full, h.ease_graphics });
}

fn update(h: *Headroom, w: Window) void {
    const previous = h.last;
    h.last = w;
    const a = previous orelse return;
    const dt = w.at -| a.at;
    // A stopped stream, long sleep or modal pause must not leave a stale veto.
    if (dt == 0 or dt > 2 * std.time.ns_per_s) {
        h.* = .{ .last = w };
        return;
    }
    h.rt = audioShare(a.work, w.work);
    h.cpu = cpuShare(a.ticks, w.ticks);
    h.gpu = gpuShare(a.metal_seconds, w.metal_seconds, dt);
    const pressure = @max(h.rt orelse 0, h.cpu orelse 0);
    // An isolated late buffer stays in the diagnostic peaks. Three high
    // windows pause additions, four quiet ones restore them. A missing stream
    // must leave offline editing available even on a busy computer.
    if (h.rt == null) {
        h.full = false;
        h.hot = 0;
        h.cool = 0;
    } else {
        h.hot = if (pressure >= 950) h.hot +| 1 else 0;
        h.cool = if (pressure < 850) h.cool +| 1 else 0;
        if (h.hot >= 3) h.full = true;
        if (h.cool >= 4) h.full = false;
    }
    // GPU work alone affects the display cadence, never track admission.
    // The low threshold accounts for the reduced cadence while throttled.
    const gpu = h.gpu orelse 0;
    if (pressure >= 800 or gpu >= 750) h.ease_graphics = true;
    h.light = if (pressure < 650 and gpu < 300) h.light +| 1 else 0;
    if (h.light >= 8) h.ease_graphics = false;
}

const T = std.testing;

fn feed(h: *Headroom, rt: u16, cpu: u16, gpu: u16) void {
    const last = h.last orelse Window{ .at = 0, .ticks = @splat(0), .work = .{}, .metal_seconds = 0 };
    var ticks = last.ticks.?;
    ticks[0] +%= cpu;
    ticks[2] +%= 1000 - cpu;
    h.update(.{
        .at = last.at + interval,
        .ticks = ticks,
        .work = .{ .spent_ns = last.work.?.spent_ns + rt * @as(u64, interval / 1000), .budget_ns = last.work.?.budget_ns + interval },
        .metal_seconds = last.metal_seconds.? + @as(f64, @floatFromInt(gpu)) / 4000,
    });
}

test "headroom distinguishes a late callback from sustained pressure, then recovers without chatter" {
    var h = Headroom{};
    feed(&h, 0, 0, 0);
    feed(&h, 1400, 500, 0);
    try T.expect(!h.full and h.rt.? == 1400);
    feed(&h, 900, 500, 0);
    for (0..2) |_| feed(&h, 950, 500, 0);
    try T.expect(!h.full);
    feed(&h, 950, 500, 0);
    try T.expect(h.full and h.ease_graphics);
    for (0..10) |_| feed(&h, 850, 500, 0);
    for (0..3) |_| feed(&h, 849, 500, 0);
    try T.expect(h.full);
    feed(&h, 849, 500, 0);
    try T.expect(!h.full);
    for (0..8) |_| feed(&h, 200, 400, 0);
    try T.expect(!h.ease_graphics);
}

test "headroom guards CPU pressure only with an active stream and recovers from stale counters" {
    var h = Headroom{};
    for (0..4) |_| feed(&h, 50, 970, 0);
    try T.expect(h.full and h.cpu.? == 970 and h.rt.? == 50);
    const last = h.last.?;
    h.update(.{ .at = last.at + interval, .ticks = last.ticks, .work = last.work, .metal_seconds = null });
    try T.expect(!h.full and h.rt == null and h.cpu == null and h.gpu == null);
    h = .{};
    for (0..4) |_| feed(&h, 1000, 50, 0);
    try T.expect(h.full);
    try T.expect(h.sample(h.last.?.at + 1, null, null));
    try T.expect(!h.full);
    h = .{};
    for (0..4) |_| feed(&h, 1000, 50, 0);
    try T.expect(h.sample(h.last.?.at + 3 * std.time.ns_per_s, h.last.?.work, null));
    try T.expect(!h.full and h.rt == null);
}

test "headroom respects CPU tick rollover and limits graphics independently" {
    try T.expectEqual([4]u32{ 45, 19, 90, 3 }, linuxTicks("cpu  45 3 10 88 2 5 3 1 5 2").?);
    try T.expect(linuxTicks("cpu0 45 3 10 88 2 5 3 1 5 2") == null);
    try T.expect(linuxTicks("cpu  45 3 10") == null);
    try T.expectEqual(750, cpuShare(.{ 0xffff_fffe, 2, 5, 0 }, .{ 1, 2, 6, 0 }).?);
    var h = Headroom{};
    for (0..5) |_| feed(&h, 250, 100, 1000);
    try T.expect(!h.full and h.ease_graphics and h.gpu.? == 1000);
    for (0..16) |_| feed(&h, 250, 100, 500);
    try T.expect(h.ease_graphics);
    for (0..8) |_| feed(&h, 250, 100, 100);
    try T.expect(!h.ease_graphics);
    try T.expect(!h.sample(h.last.?.at + interval - 1, h.last.?.work, null));
}
