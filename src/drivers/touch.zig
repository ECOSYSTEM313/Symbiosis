//! A Linux appliance's panel. The owner supplies 0x00RRGGBB pixels, and gets one
//! pointer in visible pixel coordinates. Only call on the control thread.
//! UAPI definitions from include/uapi/linux/{fb,input,input-event-codes}.h.
//! See docs.kernel.org/fb/api.html and docs.kernel.org/input/multi-touch-protocol.html.
const std = @import("std");
const builtin = @import("builtin");
const linux = std.os.linux;
const Touch = @This();
const supported = builtin.os.tag == .linux and builtin.cpu.arch.endian() == .little;

pub const Event = struct {
    x: u32,
    y: u32,
    phase: enum { down, move, up, cancel },
};

width: u32,
height: u32,
alloc: std.mem.Allocator,
display: i32,
input: i32,
layout: Layout,
line: []u8,
pointer: Pointer,
batch: Batch = .{},

pub fn open(alloc: std.mem.Allocator, framebuffer: []const u8, evdev: []const u8) !Touch {
    if (!supported) return error.NoDriver;
    const fb = try device(framebuffer, true);
    errdefer _ = linux.close(fb);
    const layout = try Layout.query(fb);
    const input = try device(evdev, false);
    errdefer _ = linux.close(input);
    return .{
        .width = layout.width,
        .height = layout.height,
        .alloc = alloc,
        .display = fb,
        .input = input,
        .layout = layout,
        .pointer = try Pointer.query(input),
        .line = try alloc.alloc(u8, layout.width * layout.bytes),
    };
}

pub fn close(t: *Touch) void {
    if (!supported or t.display < 0) return;
    _ = linux.close(t.display);
    _ = linux.close(t.input);
    t.display = -1;
    t.input = -1;
    t.alloc.free(t.line);
}

fn device(path: []const u8, output: bool) !i32 {
    if (path.len == 0 or std.mem.findScalar(u8, path, 0) != null) return error.InvalidPath;
    var room: [4096]u8 = undefined;
    const z = std.fmt.bufPrintSentinel(&room, "{s}", .{path}, 0) catch return error.InvalidPath;
    const result = linux.openat(linux.AT.FDCWD, z, .{ .ACCMODE = if (output) .WRONLY else .RDONLY, .CLOEXEC = true, .NONBLOCK = true, .NOCTTY = true }, 0);
    return switch (linux.errno(result)) {
        .SUCCESS => @intCast(result),
        .ACCES, .PERM => error.NotAllowed,
        else => error.NoDevice,
    };
}

fn queryInfo(fd: i32, code: u32, data: anytype) bool {
    while (true) switch (linux.errno(linux.ioctl(fd, code, @intFromPtr(data)))) {
        .SUCCESS => return true,
        .INTR => continue,
        else => return false,
    };
}

// Keep the kernel's complete output structures, including the trailing words.
const Fixed = extern struct {
    id: [16]u8,
    mem_start: c_ulong,
    mem_len: u32,
    kind: u32,
    aux: u32,
    visual: u32,
    pan: [3]u16,
    stride: u32,
    io_start: c_ulong,
    io_len: u32,
    acceleration: u32,
    capabilities: u16,
    reserved: [2]u16,
};
const Field = extern struct {
    offset: u32 = 0,
    length: u32 = 0,
    reversed: u32 = 0,

    fn mask(f: Field, bits: u32) !u32 {
        if (f.length == 0 or f.length > 8 or f.offset > bits - f.length or f.reversed != 0) return error.UnsupportedPixelFormat;
        return f.pack(0xff);
    }
    fn pack(f: Field, byte: u8) u32 {
        const shift: u3 = @intCast(8 - f.length);
        return @as(u32, byte >> shift) << @intCast(f.offset);
    }
};
const Variable = extern struct {
    width: u32,
    height: u32,
    virtual_width: u32,
    virtual_height: u32,
    x: u32,
    y: u32,
    bits: u32,
    grayscale: u32,
    red: Field,
    green: Field,
    blue: Field,
    alpha: Field,
    nonstandard: u32,
    timing: [13]u32,
    rotate: u32,
    colorspace: u32,
    reserved: [4]u32,
};
const Layout = struct {
    width: u32,
    height: u32,
    stride: u32,
    start: u32,
    bytes: u32,
    red: Field,
    green: Field,
    blue: Field,
    opaque_mask: u32,

    fn query(fd: i32) !Layout {
        var fixed: Fixed = undefined;
        var v: Variable = undefined;
        if (!queryInfo(fd, 0x4602, &fixed) or !queryInfo(fd, 0x4600, &v)) return error.NoFramebuffer;
        return from(fixed, v);
    }
    fn from(f: Fixed, v: Variable) !Layout {
        // FB_TYPE_PACKED_PIXELS, FB_VISUAL_TRUECOLOR.
        if (f.kind != 0 or f.visual != 2 or v.grayscale != 0 or v.nonstandard != 0 or v.rotate != 0 or
            (v.bits != 16 and v.bits != 24 and v.bits != 32)) return error.UnsupportedPixelFormat;
        const r = try v.red.mask(v.bits);
        const g = try v.green.mask(v.bits);
        const b = try v.blue.mask(v.bits);
        const a = if (v.alpha.length > 0) try v.alpha.mask(v.bits) else 0;
        if (r & g != 0 or (r | g) & b != 0 or (r | g | b) & a != 0) return error.UnsupportedPixelFormat;
        const bytes = v.bits / 8;
        const right = @as(u64, v.x) + v.width;
        const bottom = @as(u64, v.y) + v.height;
        if (v.width == 0 or v.height == 0 or @as(u64, v.width) * v.height > 16 * 1024 * 1024 or
            right > v.virtual_width or bottom > v.virtual_height or right * bytes > f.stride or
            (bottom - 1) * f.stride + right * bytes > f.mem_len) return error.InvalidScreenBounds;
        return .{
            .width = v.width,
            .height = v.height,
            .stride = f.stride,
            .start = v.y * f.stride + v.x * bytes,
            .bytes = bytes,
            .red = v.red,
            .green = v.green,
            .blue = v.blue,
            .opaque_mask = a,
        };
    }
    fn pack(l: Layout, row: []const u32, dst: []u8) void {
        for (row, 0..) |p, i| {
            const pixel = l.red.pack(@truncate(p >> 16)) | l.green.pack(@truncate(p >> 8)) | l.blue.pack(@truncate(p)) | l.opaque_mask;
            var bytes: [4]u8 = undefined;
            std.mem.writeInt(u32, &bytes, pixel, .little);
            @memcpy(dst[i * l.bytes ..][0..l.bytes], bytes[0..l.bytes]);
        }
    }
};

/// Positioned writes fail cleanly if the display disappears. A mapped device
/// can instead fault on access after hot-unplug. Never overwrite row padding.
pub fn present(t: *Touch, pixels: []const u32) !void {
    if (!supported) return error.NoDriver;
    const l = t.layout;
    if (pixels.len != l.width * l.height) return error.WrongPixelCount;
    if (!std.meta.eql(l, try Layout.query(t.display))) return error.ScreenChanged;
    if (l.bytes == 4 and l.stride == t.line.len and l.opaque_mask == 0 and
        l.red.pack(255) == 0xff0000 and l.green.pack(255) == 0xff00 and l.blue.pack(255) == 0xff)
        return writeAt(t.display, std.mem.sliceAsBytes(pixels), l.start);
    for (0..l.height) |y| {
        l.pack(pixels[y * l.width ..][0..l.width], t.line);
        try writeAt(t.display, t.line, l.start + y * l.stride);
    }
}

fn writeAt(fd: i32, bytes: []const u8, start: usize) !void {
    var done: usize = 0;
    while (done < bytes.len) {
        const n = linux.pwrite(fd, bytes[done..].ptr, bytes.len - done, @intCast(start + done));
        switch (linux.errno(n)) {
            .INTR => continue,
            .SUCCESS => if (n == 0) return error.DisplayWriteFailed,
            else => return error.DisplayWriteFailed,
        }
        done += n;
    }
}

const Raw = extern struct {
    time: [2]c_ulong = undefined,
    kind: u16,
    code: u16,
    value: i32,
};
const Axis = extern struct {
    value: i32 = 0,
    min: i32,
    max: i32,
    fuzz: i32 = 0,
    flat: i32 = 0,
    resolution: i32 = 0,

    fn query(fd: i32, code: u8) !Axis {
        var a: Axis = undefined;
        if (!queryInfo(fd, linux.IOCTL.IOR('E', 0x40 + code, Axis), &a)) return error.NoTouchscreen;
        return a;
    }
    fn pixel(a: Axis, value: i32, size: u32) u32 {
        const span: u64 = @intCast(@as(i64, a.max) - a.min);
        const x: u64 = @intCast(@as(i64, std.math.clamp(value, a.min, a.max)) - a.min);
        return @intCast((x * (size - 1) + span / 2) / span);
    }
};

comptime {
    if (supported) {
        std.debug.assert(@sizeOf(Variable) == 160);
        std.debug.assert(@sizeOf(Fixed) == if (@sizeOf(c_ulong) == 8) 80 else 68);
        std.debug.assert(@sizeOf(Raw) == 2 * @sizeOf(c_ulong) + 8);
        std.debug.assert(@sizeOf(Axis) == 24);
    }
}

const ev_syn = 0;
const ev_key = 1;
const ev_abs = 3;
const syn_report = 0;
const syn_dropped = 3;
const btn_touch = 0x14a;
const abs_x = 0;
const abs_y = 1;
const mt_slot = 0x2f;
const mt_x = 0x35;
const mt_y = 0x36;
const mt_id = 0x39;
const slots = 32;

const Contact = struct { x: i32 = 0, y: i32 = 0, id: i32 = -1 };

const Pointer = struct {
    x: Axis,
    y: Axis,
    multi: bool = false,
    contacts: [slots]Contact = @splat(.{}),
    slot: usize = 0,
    held: ?usize = null,
    token: i32 = -1,
    last: Event = .{ .x = 0, .y = 0, .phase = .cancel },
    wait_for_clear: bool = false,
    dropped: bool = false,

    /// The kernel omits unchanged coordinates, including on the next touch.
    /// Query them at startup and again after a dropped packet.
    fn query(fd: i32) !Pointer {
        var axes: u64 = 0;
        if (!queryInfo(fd, linux.IOCTL.IOR('E', 0x20 + ev_abs, u64), &axes)) return error.NoTouchscreen;
        const multi = axes & (1 << mt_slot) != 0;
        var p = Pointer{
            .multi = multi,
            .x = try Axis.query(fd, if (multi) mt_x else abs_x),
            .y = try Axis.query(fd, if (multi) mt_y else abs_y),
        };
        if (p.x.min >= p.x.max or p.y.min >= p.y.max) return error.NoTouchscreen;
        if (multi) {
            const selected = try Axis.query(fd, mt_slot);
            if (selected.min != 0 or selected.max < 0 or selected.max >= slots or selected.value < 0 or selected.value > selected.max) return error.UnsupportedTouchSlots;
            p.slot = @intCast(selected.value);
            inline for (.{ .{ mt_id, "id" }, .{ mt_x, "x" }, .{ mt_y, "y" } }) |pair| {
                var values: [slots + 1]i32 = @splat(-1);
                values[0] = pair[0];
                if (!queryInfo(fd, linux.IOCTL.IOR('E', 0x0a, @TypeOf(values)), &values)) return error.NoTouchscreen;
                for (&p.contacts, values[1..]) |*contact, v| @field(contact, pair[1]) = v;
            }
        } else {
            var keys: [96]u8 = @splat(0);
            if (!queryInfo(fd, linux.IOCTL.IOR('E', 0x20 + ev_key, @TypeOf(keys)), &keys) or !hasTouch(keys)) return error.NoTouchscreen;
            @memset(&keys, 0);
            if (!queryInfo(fd, linux.IOCTL.IOR('E', 0x18, @TypeOf(keys)), &keys)) return error.NoTouchscreen;
            p.contacts[0] = .{ .x = p.x.value, .y = p.y.value, .id = if (hasTouch(keys)) 0 else -1 };
        }
        p.wait_for_clear = p.first() != null;
        return p;
    }
    fn hasTouch(keys: [96]u8) bool {
        return keys[btn_touch / 8] & (1 << (btn_touch % 8)) != 0;
    }
    fn first(p: *const Pointer) ?usize {
        for (&p.contacts, 0..) |*c, i| if (c.id >= 0) return i;
        return null;
    }
    fn event(p: *Pointer, raw: Raw, width: u32, height: u32) ?Event {
        if (p.dropped) return null;
        switch (raw.kind) {
            ev_syn => switch (raw.code) {
                syn_report => return p.commit(width, height),
                syn_dropped => return p.cancel(),
                else => {},
            },
            ev_key => if (!p.multi and raw.code == btn_touch) {
                p.contacts[0].id = if (raw.value == 0) -1 else 0;
            },
            ev_abs => {
                const c = &p.contacts[p.slot];
                if (p.multi) switch (raw.code) {
                    mt_slot => {
                        if (raw.value < 0 or raw.value >= slots) return p.cancel();
                        p.slot = @intCast(raw.value);
                    },
                    mt_id => c.id = raw.value,
                    mt_x => c.x = raw.value,
                    mt_y => c.y = raw.value,
                    else => {},
                } else switch (raw.code) {
                    abs_x => c.x = raw.value,
                    abs_y => c.y = raw.value,
                    else => {},
                }
            },
            else => {},
        }
        return null;
    }
    fn cancel(p: *Pointer) ?Event {
        p.dropped = true;
        if (p.held == null) return null;
        p.held = null;
        p.last.phase = .cancel;
        return p.last;
    }
    fn commit(p: *Pointer, width: u32, height: u32) ?Event {
        if (p.held) |i| {
            if (p.contacts[i].id != p.token) {
                p.held = null;
                // Never transfer a drag or a button press to a second finger.
                p.wait_for_clear = p.first() != null;
                p.last.phase = .up;
                return p.last;
            }
        } else if (p.wait_for_clear) {
            p.wait_for_clear = p.first() != null;
            return null;
        }
        const i = p.held orelse p.first() orelse return null;
        const c = p.contacts[i];
        const x = p.x.pixel(c.x, width);
        const y = p.y.pixel(c.y, height);
        if (p.held != null and x == p.last.x and y == p.last.y) return null;
        p.last = .{ .x = x, .y = y, .phase = if (p.held != null) .move else .down };
        p.held = i;
        p.token = c.id;
        return p.last;
    }
};

/// Drain at most one batch per call. A noisy device must not starve MIDI or
/// transport on the same thread. An unplug returns an error to the owner.
const Batch = struct {
    events: [32]Raw = undefined,
    count: usize = 0,
    next: usize = 0,

    fn fetch(b: *Batch, fd: i32) !void {
        if (b.next < b.count) return;
        const buf = std.mem.asBytes(&b.events);
        const n = linux.read(fd, buf.ptr, buf.len);
        switch (linux.errno(n)) {
            .AGAIN, .INTR => return,
            .SUCCESS => if (n == 0 or n % @sizeOf(Raw) != 0) return error.InputDisconnected,
            else => return error.InputDisconnected,
        }
        b.count = n / @sizeOf(Raw);
        b.next = 0;
    }
    fn pop(b: *Batch) ?Raw {
        if (b.next == b.count) return null;
        defer b.next += 1;
        return b.events[b.next];
    }
};

pub fn read(t: *Touch) !?Event {
    if (!supported) return error.NoDriver;
    try t.batch.fetch(t.input);
    while (t.batch.pop()) |raw| {
        if (t.pointer.dropped and raw.kind == ev_syn and raw.code == syn_report) {
            t.pointer = try Pointer.query(t.input);
        } else if (t.pointer.event(raw, t.width, t.height)) |e| return e;
    }
    return null;
}

pub const Key = struct {
    kind: enum { button, relative, reset },
    code: u16,
    value: i32,
};

/// A separate evdev node for switches, a pedal or a bank of encoders. Keep
/// Linux codes raw. The owner's device mapping decides what they mean.
pub const Keys = struct {
    input: i32,
    batch: Batch = .{},
    dropped: bool = false,

    /// `alone`: the keys reach nobody but the player from here on. Without that a
    /// keypad on a box with a text console also types into its login prompt, and a
    /// key such as Enter or Ctrl+Alt+Del does there what it always does. It is a
    /// choice, because somebody who tries the player with the only keyboard of a
    /// computer would lose Ctrl+C with it. The system lets go when the file closes.
    pub fn open(path: []const u8, alone: bool) !Keys {
        if (!supported) return error.NoDriver;
        const fd = try device(path, false);
        errdefer _ = linux.close(fd);
        var types: u32 = 0;
        if (!queryInfo(fd, linux.IOCTL.IOR('E', 0x20, u32), &types) or types & ((1 << ev_key) | (1 << ev_rel)) == 0) return error.NoControls;
        if (alone) while (true) switch (linux.errno(linux.ioctl(fd, grab, 1))) {
            .SUCCESS => break,
            .INTR => continue,
            // Another program has the keys for itself.
            .BUSY => return error.DeviceBusy,
            else => return error.NoControls,
        };
        return .{ .input = fd };
    }
    /// EVIOCGRAB of linux/input.h. Its argument is the number itself, not a place.
    const grab = linux.IOCTL.IOW('E', 0x90, c_int);

    pub fn close(k: *Keys) void {
        if (!supported or k.input < 0) return;
        _ = linux.close(k.input);
        k.input = -1;
    }

    pub fn read(k: *Keys) !?Key {
        if (!supported) return error.NoDriver;
        try k.batch.fetch(k.input);
        return k.drain();
    }

    const ev_rel = 2;
    fn drain(k: *Keys) ?Key {
        while (k.batch.pop()) |raw| {
            if (k.dropped) {
                if (raw.kind == ev_syn and raw.code == syn_report) k.dropped = false;
                continue;
            }
            if (raw.kind == ev_syn and raw.code == syn_dropped) {
                k.dropped = true;
                return .{ .kind = .reset, .code = 0, .value = 0 };
            }
            if (raw.kind == ev_key or raw.kind == ev_rel)
                return .{ .kind = if (raw.kind == ev_key) .button else .relative, .code = raw.code, .value = raw.value };
        }
        return null;
    }
};

test "touch and panel device entry points are checked on the target" {
    std.testing.refAllDecls(Touch);
    std.testing.refAllDecls(Keys);
    const missing = if (supported) error.InvalidPath else error.NoDriver;
    try std.testing.expectError(missing, open(std.testing.allocator, "", ""));
    try std.testing.expectError(missing, Keys.open("", false));
    try std.testing.expectError(missing, Keys.open("", true));
    // As linux/input.h has it on these processors.
    const arch = @import("builtin").cpu.arch;
    if (arch == .x86_64 or arch == .aarch64 or arch == .arm or arch == .riscv64) try std.testing.expectEqual(0x40044590, Keys.grab);
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const fails = std.testing.expectError;
const horizontal = Axis{ .min = -20, .max = 80 };
const vertical = Axis{ .min = 100, .max = 500 };
fn feed(p: *Pointer, kind: u16, code: u16, value: i32) ?Event {
    return p.event(.{ .kind = kind, .code = code, .value = value }, 101, 201);
}
fn report(p: *Pointer) ?Event {
    return feed(p, ev_syn, syn_report, 0);
}

test "touch axis clamps outliers, maps both screen edges and handles the full signed range" {
    try equal(0, horizontal.pixel(-21, 320));
    try equal(319, horizontal.pixel(80, 320));
    try equal(319, horizontal.pixel(81, 320));
    try equal(0, horizontal.pixel(80, 1));
    const wide = Axis{ .min = std.math.minInt(i32), .max = std.math.maxInt(i32) };
    try equal(2048, wide.pixel(0, 4097));
    try equal(4096, wide.pixel(wide.max, 4097));
}

test "touch single contact commits only complete reports and preserves an unchanged axis" {
    var p = Pointer{ .x = horizontal, .y = vertical };
    try equal(null, feed(&p, ev_key, btn_touch, 1));
    try equal(null, feed(&p, ev_abs, abs_x, -20));
    try equal(null, feed(&p, ev_abs, abs_y, 300));
    try equal(Event{ .x = 0, .y = 100, .phase = .down }, report(&p).?);
    try equal(null, report(&p));
    try equal(null, feed(&p, ev_abs, abs_x, 90));
    try equal(Event{ .x = 100, .y = 100, .phase = .move }, report(&p).?);
    try equal(null, feed(&p, ev_key, btn_touch, 0));
    try equal(Event{ .x = 100, .y = 100, .phase = .up }, report(&p).?);
    try equal(null, feed(&p, ev_key, btn_touch, 1));
    try equal(.down, report(&p).?.phase);
    try equal(.cancel, feed(&p, ev_syn, syn_dropped, 0).?.phase);
    try equal(null, feed(&p, ev_key, btn_touch, 1));
    try equal(null, report(&p));
}

test "touch protocol B does not mix fingers, repeat presses or transfer an ongoing drag" {
    var p = Pointer{ .x = horizontal, .y = vertical, .multi = true };
    _ = feed(&p, ev_abs, mt_slot, 1);
    _ = feed(&p, ev_abs, mt_id, 47);
    _ = feed(&p, ev_abs, mt_x, 30);
    _ = feed(&p, ev_abs, mt_y, 400);
    try equal(Event{ .x = 50, .y = 150, .phase = .down }, report(&p).?);
    _ = feed(&p, ev_abs, mt_slot, 0);
    _ = feed(&p, ev_abs, mt_id, 48);
    _ = feed(&p, ev_abs, mt_x, 15);
    _ = feed(&p, ev_abs, mt_y, 300);
    // The compatibility events sent by a hybrid device are not another press.
    _ = feed(&p, ev_key, btn_touch, 1);
    _ = feed(&p, ev_abs, abs_x, 18);
    try equal(null, report(&p));
    _ = feed(&p, ev_abs, mt_slot, 1);
    _ = feed(&p, ev_abs, mt_y, 500);
    try equal(Event{ .x = 50, .y = 200, .phase = .move }, report(&p).?);
    _ = feed(&p, ev_abs, mt_id, -1);
    try equal(.up, report(&p).?.phase);
    _ = feed(&p, ev_abs, mt_slot, 0);
    _ = feed(&p, ev_abs, mt_x, 65);
    try equal(null, report(&p));
    _ = feed(&p, ev_abs, mt_id, -1);
    try equal(null, report(&p));
    _ = feed(&p, ev_abs, mt_id, 49);
    try equal(Event{ .x = 85, .y = 100, .phase = .down }, report(&p).?);
    try equal(.cancel, feed(&p, ev_abs, mt_slot, -1).?.phase);
    try expect(p.dropped);
}

test "panel keys pass presses, repeats, releases and signed encoder motion and reset after overflow" {
    var keys = Keys{ .input = -1 };
    const events = [_]Raw{
        .{ .kind = ev_key, .code = 32, .value = 1 },
        .{ .kind = ev_key, .code = 32, .value = 2 },
        .{ .kind = ev_key, .code = 32, .value = 0 },
        .{ .kind = ev_syn, .code = syn_dropped, .value = 0 },
        .{ .kind = ev_key, .code = 32, .value = 1 },
        .{ .kind = ev_syn, .code = syn_report, .value = 0 },
        .{ .kind = Keys.ev_rel, .code = 8, .value = -3 },
    };
    @memcpy(keys.batch.events[0..events.len], &events);
    keys.batch.count = events.len;
    for ([_]i32{ 1, 2, 0 }) |v| try equal(Key{ .kind = .button, .code = 32, .value = v }, keys.drain().?);
    try equal(.reset, keys.drain().?.kind);
    try equal(Key{ .kind = .relative, .code = 8, .value = -3 }, keys.drain().?);
    try equal(null, keys.drain());
}

test "touch framebuffer packs RGB565, 24-bit BGR fields and opaque 32-bit pixels with padding and offsets" {
    var f = std.mem.zeroes(Fixed);
    f.visual = 2;
    f.stride = 20;
    f.mem_len = 60;
    var v = std.mem.zeroes(Variable);
    v.width = 2;
    v.height = 2;
    v.virtual_width = 4;
    v.virtual_height = 3;
    v.x = 2;
    v.y = 1;
    v.bits = 16;
    v.red = .{ .offset = 11, .length = 5 };
    v.green = .{ .offset = 5, .length = 6 };
    v.blue = .{ .length = 5 };
    const small = try Layout.from(f, v);
    try equal(24, small.start);
    var mem: [60]u8 = @splat(0x19);
    for (0..v.height) |i| small.pack(&.{ 0xff0000, 0x00ffff }, mem[small.start + i * small.stride ..]);
    try std.testing.expectEqualSlices(u8, &.{ 0x19, 0x00, 0xf8, 0xff, 0x07, 0x19 }, mem[23..29]);
    try std.testing.expectEqualSlices(u8, &.{ 0x19, 0x00, 0xf8, 0xff, 0x07, 0x19 }, mem[43..49]);
    v.red = .{ .length = 8 };
    v.green = .{ .offset = 8, .length = 8 };
    v.blue = .{ .offset = 16, .length = 8 };
    v.bits = 24;
    const rgb = try Layout.from(f, v);
    rgb.pack(&.{ 0x772233, 0xff3412 }, mem[0..6]);
    try std.testing.expectEqualSlices(u8, &.{ 0x77, 0x22, 0x33, 0xff, 0x34, 0x12 }, mem[0..6]);
    v.bits = 32;
    v.alpha = .{ .length = 8, .offset = 24 };
    const alpha = try Layout.from(f, v);
    alpha.pack(&.{0x112233}, mem[0..4]);
    try std.testing.expectEqualSlices(u8, &.{ 0x11, 0x22, 0x33, 0xff }, mem[0..4]);
    f.mem_len = 55;
    try fails(error.InvalidScreenBounds, Layout.from(f, v));
    f.mem_len = 60;
    f.stride = 15;
    try fails(error.InvalidScreenBounds, Layout.from(f, v));
    f.stride = 20;
    v.x = 0xffff_ffff;
    try fails(error.InvalidScreenBounds, Layout.from(f, v));
    v.x = 0;
    v.green.offset = 4;
    try fails(error.UnsupportedPixelFormat, Layout.from(f, v));
    v.green.offset = 31;
    try fails(error.UnsupportedPixelFormat, Layout.from(f, v));
    v.green.length = 32;
    try fails(error.UnsupportedPixelFormat, Layout.from(f, v));
}
