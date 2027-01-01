//! Watershed takes a sound apart into the voice, the bass, the drums and the
//! rest. Heard together, they are the sound again.
//!
//! A network says what belongs to whom. It does not come with the program, so
//! somebody has to say in which folder it is. It hears two seconds at a time, at
//! 48 kHz. These pieces overlap and go over into each other, so that nobody hears
//! where one ends.
const std = @import("std");
const Bank = @import("bank.zig");
pub const Rate = @import("rate.zig");
const Net = @import("net.zig");
const Watershed = @This();
const Io = std.Io;

pub const Frame = @Vector(2, f32);
/// In the order in which the network has them.
pub const Stream = enum { voice, bass, drums, rest };
pub const count = Bank.streams;
pub const Set = std.EnumSet(Stream);
/// What somebody else may look at and do meanwhile.
pub const Watch = struct {
    /// Thousandths of the work.
    share: std.atomic.Value(u32) = .init(0),
    /// It is not wanted any more.
    enough: std.atomic.Value(bool) = .init(false),
};
/// Who hears the bands of a piece and answers with the masks.
pub const Judge = struct {
    ctx: *const anyopaque,
    hear: *const fn (ctx: *const anyopaque, features: []f32, masks: []f32) anyerror!void,
};

/// The files that make up the network. The first one has the filters.
pub const files = [_][]const u8{ "dsp.safetensors", model ++ "/model.mil", model ++ "/coremldata.bin", model ++ "/weights/weight.bin" };
const model = "mask.mlmodelc";

/// Frames between the beginnings of two pieces, and those that they share.
const step = 72000;
const over = Bank.length - step;
/// The network hears little in a quiet sound. So every piece becomes about as loud as
/// finished music first, but not more than so much louder.
const loud = 0.2;
const most = 10_000;
/// A stream whose loudest moment has so much less power than that of the sound is
/// not there, and what the network puts into it is only a shadow of the others.
const shadow = 1e-4;

alloc: std.mem.Allocator,
bank: *Bank,
judge: Judge,
net: ?*Net = null,
/// Every other network has another one.
digest: [32]u8 = @splat(0),

/// Reads the network from its folder.
pub fn open(io: Io, alloc: std.mem.Allocator, folder: []const u8) !Watershed {
    if (!suits()) return error.OldSystem;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const digest = try look(io, a, folder);
    const bank = try readBank(io, alloc, try std.fs.path.join(a, &.{ folder, files[0] }));
    errdefer bank.deinit();
    const net = try alloc.create(Net);
    errdefer alloc.destroy(net);
    net.* = try .open(try std.fs.path.joinZ(a, &.{ folder, model }));
    return .{ .alloc = alloc, .bank = bank, .net = net, .digest = digest, .judge = .{ .ctx = net, .hear = struct {
        fn f(ctx: *const anyopaque, features: []f32, masks: []f32) anyerror!void {
            return @as(*const Net, @ptrCast(@alignCast(ctx))).hear(features, masks);
        }
    }.f } };
}
/// With filters and a judge that somebody else has made.
pub fn init(alloc: std.mem.Allocator, filters: Bank.Filters, judge: Judge) !Watershed {
    return .{ .alloc = alloc, .bank = try Bank.init(alloc, filters), .judge = judge };
}
pub fn close(w: *Watershed) void {
    if (w.net) |n| {
        n.close();
        w.alloc.destroy(n);
    }
    w.bank.deinit();
}
/// The network is written for macOS 15 and later.
pub fn suits() bool {
    var text: [32]u8 = undefined;
    var n: usize = text.len;
    if (sysctlbyname("kern.osproductversion", &text, &n, null, 0) != 0) return false;
    const major = std.mem.sliceTo(text[0..n], '.');
    return (std.fmt.parseInt(u32, std.mem.trimEnd(u8, major, "\x00"), 10) catch 0) >= 15;
}
extern fn sysctlbyname(name: [*:0]const u8, old: ?*anyopaque, old_len: ?*usize, new: ?*const anyopaque, new_len: usize) c_int;

/// Whether all files of the network are in this folder.
pub fn holds(io: Io, folder: []const u8) bool {
    if (folder.len == 0) return false;
    var dir = Io.Dir.cwd().openDir(io, folder, .{}) catch return false;
    defer dir.close(io);
    for (files) |name| dir.access(io, name, .{}) catch return false;
    return true;
}
/// Where the network is, if somebody has chosen this folder: in there, or in the
/// only one inside of it that has a network. Or somebody has chosen a part of it.
pub fn find(io: Io, alloc: std.mem.Allocator, folder: []const u8) !?[]u8 {
    if (holds(io, folder)) return try alloc.dupe(u8, folder);
    if (std.fs.path.dirname(folder)) |around| if (holds(io, around)) return try alloc.dupe(u8, around);
    var dir = Io.Dir.cwd().openDir(io, folder, .{ .iterate = true }) catch return null;
    defer dir.close(io);
    var found: ?[]u8 = null;
    errdefer if (found) |x| alloc.free(x);
    var it = dir.iterate();
    while (it.next(io) catch null) |e| {
        const path = try std.fs.path.join(alloc, &.{ folder, e.name });
        if (!holds(io, path)) {
            alloc.free(path);
            continue;
        }
        if (found) |x| {
            alloc.free(x);
            alloc.free(path);
            return null;
        }
        found = path;
    }
    return found;
}
/// Which network is in this folder.
pub fn look(io: Io, alloc: std.mem.Allocator, folder: []const u8) ![32]u8 {
    const buf = try alloc.alloc(u8, 1 << 20);
    defer alloc.free(buf);
    var hash = std.crypto.hash.sha2.Sha256.init(.{});
    for (files) |name| {
        const path = try std.fs.path.join(alloc, &.{ folder, name });
        defer alloc.free(path);
        const f = Io.Dir.cwd().openFile(io, path, .{}) catch |e| return switch (e) {
            error.FileNotFound, error.NotDir => error.NoNetwork,
            else => e,
        };
        defer f.close(io);
        var at: u64 = 0;
        while (true) {
            const n = try f.readPositionalAll(io, buf, at);
            hash.update(buf[0..n]);
            at += n;
            if (n < buf.len) break;
        }
        hash.update(std.mem.asBytes(&at));
    }
    return hash.finalResult();
}
const Entry = struct { dtype: []const u8, shape: []const usize, data_offsets: [2]u64 };
/// The filters are arrays of numbers behind a description of them.
fn readBank(io: Io, alloc: std.mem.Allocator, path: []const u8) !*Bank {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const f = try Io.Dir.cwd().openFile(io, path, .{});
    defer f.close(io);
    var word: [8]u8 = undefined;
    if (try f.readPositionalAll(io, &word, 0) != 8) return error.OtherNetwork;
    const long = std.mem.readInt(u64, &word, .little);
    if (long > 1 << 20) return error.OtherNetwork;
    const text = try a.alloc(u8, @intCast(long));
    if (try f.readPositionalAll(io, text, 8) != long) return error.OtherNetwork;
    const head = std.json.parseFromSliceLeaky(struct { w: Entry, up: Entry, f_center: Entry }, a, text, .{ .ignore_unknown_fields = true }) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else error.OtherNetwork;
    const read = struct {
        fn go(i: Io, al: std.mem.Allocator, file: Io.File, from: u64, e: Entry, shape: []const usize) ![]f32 {
            var n: usize = 1;
            for (shape) |d| n *= d;
            if (!std.mem.eql(u8, e.dtype, "F32") or !std.mem.eql(usize, e.shape, shape) or e.data_offsets[0] > 1 << 40 or e.data_offsets[1] -| e.data_offsets[0] != 4 * n) return error.OtherNetwork;
            const x = try al.alloc(f32, n);
            if (try file.readPositionalAll(i, std.mem.sliceAsBytes(x), from + e.data_offsets[0]) != 4 * n) return error.OtherNetwork;
            for (x) |v| if (!std.math.isFinite(v)) return error.OtherNetwork;
            return x;
        }
    }.go;
    const start = 8 + long;
    return Bank.init(alloc, .{
        .in = try read(io, a, f, start, head.w, &.{ Bank.bands, Bank.Filters.long_in }),
        .out = try read(io, a, f, start, head.up, &.{Bank.Filters.long_out}),
        .middle = try read(io, a, f, start, head.f_center, &.{Bank.bands}),
    });
}

/// Takes the part of a sound apart that begins at a frame and is as long as what
/// the streams go to. What is around it is heard too, for it helps the network.
/// What nobody wants by itself stays in the rest. The answer says which streams
/// are there. The others are only shadows, and nobody should use them.
pub fn run(w: *const Watershed, whole: []const Frame, rate: f64, from: usize, to: *const [count][]Frame, wanted: Set, watch: *Watch) !Set {
    const long = to[0].len;
    for (to) |x| std.debug.assert(x.len == long);
    std.debug.assert(from + long <= whole.len);
    if (long == 0) return .empty;
    var arena = std.heap.ArenaAllocator.init(w.alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const there = try Rate.init(a, rate, Bank.rate);
    const back = try Rate.init(a, Bank.rate, rate);
    // The last frames need a little of what comes after them.
    const last: usize = @intFromFloat(@ceil(fl(long) * back.pace));
    var j = Job{ .w = w, .whole = whole, .from = from, .to = to, .there = there, .back = back, .pieces = (last + back.reach + over + step - 1) / step, .watch = watch };
    for (&j.features) |*x| x.* = try a.alloc(f32, Bank.inputs);
    for (&j.masks) |*x| x.* = try a.alloc(f32, count * Bank.inputs);
    for (&j.sides) |*x| x.* = try a.alloc(f32, Bank.length);
    const wide: usize = @intFromFloat(@ceil(Bank.length * there.pace));
    if (there.reach > 0) for (&j.near) |*x| {
        x.* = try a.alloc(f32, wide + 2 * there.reach + 2);
    };
    for (&j.parts) |*x| x.* = try a.alloc(f32, Bank.length);
    for (&j.lines) |*x| {
        x.* = try a.alloc(f32, 2 * back.reach + Bank.length);
        @memset(x.*, 0);
    }
    // Three pieces are under way at any time: the first one goes into bands, the
    // network hears the second, and the third one comes back from its bands.
    while (j.now < j.pieces + 2) : (j.now += 1) {
        if (watch.enough.load(.monotonic)) return error.Enough;
        Bank.each(3, &j, Job.work);
        for (j.trouble) |t| if (t) |e| return e;
        watch.share.store(@intCast(1000 * (j.now + 1) / (j.pieces + 2)), .monotonic);
    }
    std.debug.assert(j.written == long);
    return even(whole[from..][0..long], to, wanted, @intFromFloat(@max(1, rate / 2)));
}
const Job = struct {
    w: *const Watershed,
    whole: []const Frame,
    from: usize,
    to: *const [count][]Frame,
    there: Rate,
    back: Rate,
    pieces: usize,
    watch: *Watch,
    /// The round. A piece takes three of them.
    now: usize = 0,
    features: [3][]f32 = undefined,
    gains: [3]f32 = undefined,
    masks: [2][]f32 = undefined,
    /// A piece of both sides, and the same at the rate of the sound.
    sides: [2][]f32 = undefined,
    near: [2][]f32 = undefined,
    /// What came back from the bands, both sides of all streams, and what of it is
    /// still to be written: first some that is over, for the frames around a place
    /// count for it too, and last what goes over into the next piece.
    parts: [2 * count][]f32 = undefined,
    lines: [2 * count][]f32 = undefined,
    written: usize = 0,
    trouble: [3]?anyerror = @splat(null),

    fn work(j: *Job, what: usize) void {
        switch (what) {
            0 => if (j.now < j.pieces) j.cut(),
            1 => if (j.now >= 1 and j.now <= j.pieces) {
                j.w.judge.hear(j.w.judge.ctx, j.features[(j.now - 1) % 3], j.masks[(j.now - 1) % 2]) catch |e| {
                    j.trouble[1] = e;
                };
            },
            2 => if (j.now >= 2) {
                j.w.bank.join(j.features[(j.now - 2) % 3], j.masks[(j.now - 2) % 2], &j.parts);
                j.write(j.now - 2);
            },
            else => unreachable,
        }
    }
    /// Where a piece begins, in frames of the network after the first one that is
    /// written.
    fn start(k: usize) f64 {
        return fl(k * step) - over;
    }
    fn cut(j: *Job) void {
        const n: isize = @intCast(j.whole.len);
        const place = fl(j.from) + start(j.now) * j.there.pace;
        const first = @as(isize, @intFromFloat(@floor(place))) - @as(isize, @intCast(j.there.reach));
        // Without another rate they need no detour.
        const near = if (j.there.reach > 0) j.near else j.sides;
        for (near[0], near[1], 0..) |*l, *r, i| {
            const at = first + @as(isize, @intCast(i));
            const x: Frame = if (at < 0 or at >= n) @splat(0) else j.whole[@intCast(at)];
            l.* = x[0];
            r.* = x[1];
        }
        if (j.there.reach > 0) for (j.sides, j.near) |side, line| for (side, 0..) |*x, i| {
            x.* = j.there.at(line, place - @as(f64, @floatFromInt(first)) + fl(i) * j.there.pace);
        };
        var sum: f64 = 0;
        for (j.sides) |side| for (side) |x| {
            sum += @as(f64, x) * x;
        };
        const gain: f32 = if (sum > 0) @floatCast(@min(most, loud / @sqrt(sum / (2 * Bank.length)))) else 1;
        for (j.sides) |side| for (side) |*x| {
            x.* *= gain;
        };
        j.gains[j.now % 3] = gain;
        j.w.bank.split(.{ j.sides[0], j.sides[1] }, j.features[j.now % 3]);
    }
    fn write(j: *Job, k: usize) void {
        const early = j.back.reach;
        const end = if (k + 1 == j.pieces) j.to[0].len else blk: {
            // So far everything around a frame is there.
            const sure = start(k) + step - fl(early);
            break :blk std.math.clamp(@as(usize, @intFromFloat(@ceil(@max(0, sure) / j.back.pace))), j.written, j.to[0].len);
        };
        Bank.each(count, .{ j, k, end }, struct {
            fn f(c: struct { *Job, usize, usize }, s: usize) void {
                c[0].writeOne(s, c[1], c[2]);
            }
        }.f);
        j.written = end;
    }
    fn writeOne(j: *Job, s: usize, k: usize, end: usize) void {
        const early = 2 * j.back.reach;
        const gain = 1 / j.gains[k % 3];
        for (j.lines[2 * s ..][0..2], j.parts[2 * s ..][0..2]) |line, part| {
            for (line[early..], part, 0..) |*x, y, i| {
                const in: f32 = if (k == 0) 1 else @min(1, @as(f32, @floatFromInt(i + 1)) / (over + 1));
                const out: f32 = if (k + 1 == j.pieces) 1 else @min(1, @as(f32, @floatFromInt(Bank.length - i)) / (over + 1));
                x.* += y * gain * in * out;
            }
        }
        const l = j.lines[2 * s];
        const r = j.lines[2 * s + 1];
        const base = fl(early) - start(k);
        for (j.to[s][j.written..end], j.written..) |*x, i| {
            const place = base + fl(i) * j.back.pace;
            x.* = .{ j.back.at(l, place), j.back.at(r, place) };
        }
        for ([_][]f32{ l, r }) |line| {
            std.mem.copyForwards(f32, line[0 .. line.len - step], line[step..]);
            @memset(line[line.len - step ..], 0);
        }
    }
};

/// The network always leaves something over. The streams share it equally, so that
/// they add up to the sound. What is only a shadow gets nothing of it, or one would
/// hear the sound softly in there.
fn even(sound: []const Frame, to: *const [count][]Frame, wanted: Set, moment: usize) !Set {
    const all = loudest(sound, moment);
    var each: [count]f64 = undefined;
    for (&each, to) |*e, stream| {
        e.* = loudest(stream, moment);
        if (!std.math.isFinite(e.*)) return error.BrokenResult;
    }
    var there = Set.empty;
    var n: f32 = 0;
    for (std.enums.values(Stream), each) |s, e| if (e > all * shadow) {
        there.insert(s);
        n += 1;
    };
    if (n == 0) {
        if (all > 0) return error.BrokenResult;
        return there;
    }
    var out = there.intersectWith(wanted);
    out.remove(.rest);
    const alone = there.differenceWith(out).count() == 0;
    var whole: f64 = 0;
    var missing: f64 = 0;
    for (sound, 0..) |x, i| {
        var left = x;
        for (to, 0..) |stream, s| if (there.contains(@fromBackingInt(@intCast(s)))) {
            left -= stream[i];
        };
        whole += power(x);
        missing += power(left);
        const part = left / @as(Frame, @splat(n));
        var others: Frame = @splat(0);
        for (to, 0..) |stream, s| if (out.contains(@fromBackingInt(@intCast(s)))) {
            stream[i] += part;
            others += stream[i];
        };
        if (!alone) to[@backingInt(Stream.rest)][i] = x - others;
    }
    // Then it has understood nothing.
    if (missing > whole) return error.BrokenResult;
    if (!alone) out.insert(.rest);
    return out;
}
/// The power of the loudest moment.
fn loudest(sound: []const Frame, moment: usize) f64 {
    var top: f64 = 0;
    var at: usize = 0;
    while (at < sound.len) : (at += moment) {
        var sum: f64 = 0;
        for (sound[at..@min(sound.len, at + moment)]) |x| sum += power(x);
        if (!(sum <= top)) top = sum;
    }
    return top;
}
fn power(x: Frame) f64 {
    return @as(f64, x[0]) * x[0] + @as(f64, x[1]) * x[1];
}
fn fl(v: usize) f64 {
    return @floatFromInt(v);
}

test {
    _ = Bank;
    _ = Rate;
    _ = Net;
    _ = @import("tests.zig");
}
