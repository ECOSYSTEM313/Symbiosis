//! A patch with everything that belongs to it, as a song keeps it: the patch itself, the
//! patches it is made of, and the sounds and texts that it reads. It is read here without
//! running it, too, to tell what it is.
const std = @import("std");
const Machine = @import("machine.zig");
const Alloc = std.mem.Allocator;
const Package = @This();

pub const File = struct { name: []const u8, data: []const u8 };
/// Songs and Undo carry all of it.
pub const most = 48 * 1024 * 1024;
const mark = "SPD1";

alloc: Alloc,
/// The patch is the first.
files: std.ArrayList(File) = .empty,

pub fn init(alloc: Alloc) Package {
    return .{ .alloc = alloc };
}
pub fn deinit(p: *Package) void {
    for (p.files.items) |f| {
        p.alloc.free(f.name);
        p.alloc.free(f.data);
    }
    p.files.deinit(p.alloc);
    p.* = .{ .alloc = p.alloc };
}
pub fn find(p: *const Package, name: []const u8) ?*const File {
    for (p.files.items) |*f| if (std.mem.eql(u8, f.name, name)) return f;
    return null;
}
/// All that belongs to this patch and no other: below its folder, and nowhere else.
pub fn fits(name: []const u8) bool {
    if (name.len == 0 or name.len > 500 or name[0] == '/' or std.mem.findScalar(u8, name, 0) != null or std.mem.findScalar(u8, name, '\\') != null) return false;
    var parts = std.mem.splitScalar(u8, name, '/');
    while (parts.next()) |x| if (x.len == 0 or std.mem.eql(u8, x, ".") or std.mem.eql(u8, x, "..")) return false;
    return true;
}
pub fn size(p: *const Package) usize {
    var n: usize = 0;
    for (p.files.items) |f| n += f.data.len;
    return n;
}
pub fn add(p: *Package, name: []const u8, data: []const u8) !void {
    if (!fits(name)) return error.PluginState;
    if (p.find(name) != null) return;
    if (p.size() + data.len > most) return error.TooLarge;
    const own = try p.alloc.dupe(u8, name);
    errdefer p.alloc.free(own);
    const bytes = try p.alloc.dupe(u8, data);
    errdefer p.alloc.free(bytes);
    try p.files.append(p.alloc, .{ .name = own, .data = bytes });
}
/// Another text in the place of a file, or a new file.
pub fn replace(p: *Package, name: []const u8, data: []const u8) !void {
    for (p.files.items) |*f| if (std.mem.eql(u8, f.name, name)) {
        if (p.size() - f.data.len + data.len > most) return error.TooLarge;
        const bytes = try p.alloc.dupe(u8, data);
        p.alloc.free(f.data);
        f.data = bytes;
        return;
    };
    try p.add(name, data);
}
/// Takes a file from a folder into it.
pub fn read(p: *Package, folder: []const u8, name: []const u8) !void {
    if (!fits(name)) return error.PluginState;
    if (p.find(name) != null) return;
    const io = std.Io.Threaded.global_single_threaded.io();
    var dir = try std.Io.Dir.cwd().openDir(io, folder, .{});
    defer dir.close(io);
    const data = try dir.readFileAlloc(io, name, p.alloc, .limited(most));
    defer p.alloc.free(data);
    try p.add(name, data);
}
pub fn write(p: *const Package, folder: []const u8) !void {
    for (p.files.items) |f| try Machine.writeFile(folder, f.name, f.data);
}
pub fn same(p: *const Package, q: *const Package) bool {
    if (p.files.items.len != q.files.items.len) return false;
    for (p.files.items) |f| {
        const g = q.find(f.name) orelse return false;
        if (!std.mem.eql(u8, f.data, g.data)) return false;
    }
    return std.mem.eql(u8, p.files.items[0].name, q.files.items[0].name);
}
/// Another number for every other patch, and never 0.
pub fn fingerprint(p: *const Package) u64 {
    var h = std.hash.Wyhash.init(0);
    for (p.files.items) |f| for ([_][]const u8{ f.name, f.data }) |x| {
        std.hash.autoHash(&h, x.len);
        h.update(x);
    };
    return h.final() | 1;
}
pub fn copy(p: *const Package) !Package {
    var q = init(p.alloc);
    errdefer q.deinit();
    for (p.files.items) |f| try q.add(f.name, f.data);
    return q;
}

/// Where a knob stands, by the number of its name.
pub const Setting = struct { id: u32, value: f32 };
/// Whole, with the knobs. It belongs to the caller.
pub fn encode(p: *const Package, alloc: Alloc, settings: []const Setting) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    try out.ensureTotalCapacity(alloc, p.size() + 1024);
    try out.appendSlice(alloc, mark);
    try number(&out, alloc, p.files.items.len);
    for (p.files.items) |f| for ([_][]const u8{ f.name, f.data }) |x| {
        try number(&out, alloc, x.len);
        try out.appendSlice(alloc, x);
    };
    try number(&out, alloc, settings.len);
    for (settings) |s| {
        try number(&out, alloc, s.id);
        try number(&out, alloc, @as(u32, @bitCast(s.value)));
    }
    return out.toOwnedSlice(alloc);
}
fn number(out: *std.ArrayList(u8), alloc: Alloc, n: usize) !void {
    var b: [4]u8 = undefined;
    std.mem.writeInt(u32, &b, @intCast(n), .little);
    try out.appendSlice(alloc, &b);
}
pub const Decoded = struct {
    package: Package,
    settings: []Setting,
    pub fn deinit(d: *Decoded) void {
        d.package.alloc.free(d.settings);
        d.package.deinit();
    }
};
/// This comes from a file that anybody may have written.
pub fn decode(alloc: Alloc, bytes: []const u8) !Decoded {
    var r = Reader{ .left = bytes };
    if (!std.mem.eql(u8, try r.take(mark.len), mark)) return error.PluginState;
    var p = init(alloc);
    errdefer p.deinit();
    const count = try r.number();
    if (count == 0 or count > 10_000) return error.PluginState;
    for (0..count) |_| {
        const name = try r.take(try r.number());
        const data = try r.take(try r.number());
        if (p.find(name) != null) return error.PluginState;
        p.add(name, data) catch |e| return if (e == error.OutOfMemory) e else error.PluginState;
    }
    if (!std.ascii.endsWithIgnoreCase(p.files.items[0].name, ".pd")) return error.PluginState;
    const n = try r.number();
    if (n > Machine.most or r.left.len != 8 * n) return error.PluginState;
    const settings = try alloc.alloc(Setting, n);
    errdefer alloc.free(settings);
    for (settings) |*s| s.* = .{ .id = try r.number(), .value = @bitCast(try r.number()) };
    return .{ .package = p, .settings = settings };
}
const Reader = struct {
    left: []const u8,
    fn take(r: *Reader, n: usize) ![]const u8 {
        if (n > r.left.len) return error.PluginState;
        defer r.left = r.left[n..];
        return r.left[0..n];
    }
    fn number(r: *Reader) !u32 {
        return std.mem.readInt(u32, (try r.take(4))[0..4], .little);
    }
};

/// What a patch does, as far as its objects say it.
pub const About = struct {
    /// How many channels it plays and hears, up to the last one it names.
    outs: usize = 0,
    ins: usize = 0,
    /// It plays notes, or listens to them.
    plays: bool = false,
    hears: bool = false,
    /// The patch is made to be used in another one.
    part: bool = false,

    /// Null for one that nobody could hear.
    pub fn sort(a: *const About) ?@import("../../plugin.zig").Entry.Sort {
        if (a.outs > 0) return if (a.ins > 0) .effect else .instrument;
        return if (a.plays) .player else null;
    }
};
pub fn about(p: *const Package) About {
    var a = About{};
    for (p.files.items, 0..) |*f, i| if (std.ascii.endsWithIgnoreCase(f.name, ".pd")) study(f.data, &a, i == 0);
    // Those that come with Pd are not in a song.
    for (p.files.items) |*f| {
        var it = Objects{ .text = f.data };
        if (std.ascii.endsWithIgnoreCase(f.name, ".pd")) while (it.next()) |o| {
            var buf: [256]u8 = undefined;
            const name = std.fmt.bufPrint(&buf, "{s}.pd", .{o.name}) catch continue;
            if (p.find(name) == null) if (Machine.extraText(name)) |text| study(text, &a, false);
        };
    }
    return a;
}
fn study(text: []const u8, a: *About, first: bool) void {
    var it = Objects{ .text = text };
    while (it.next()) |o| {
        const Word = enum { @"dac~", @"adc~", inlet, @"inlet~", outlet, @"outlet~", noteout, ctlout, bendout, touchout, polytouchout, pgmout, midiout, notein, ctlin, bendin, touchin, polytouchin, pgmin, midiin };
        switch (std.meta.stringToEnum(Word, o.name) orelse continue) {
            .@"dac~" => a.outs = @max(a.outs, o.channels()),
            .@"adc~" => a.ins = @max(a.ins, o.channels()),
            .inlet, .@"inlet~", .outlet, .@"outlet~" => if (first and it.depth == 1) {
                a.part = true;
            },
            .noteout, .ctlout, .bendout, .touchout, .polytouchout, .pgmout, .midiout => a.plays = true,
            .notein, .ctlin, .bendin, .touchin, .polytouchin, .pgmin, .midiin => a.hears = true,
        }
    }
}
/// The objects in the text of a patch, one after the other.
pub const Objects = struct {
    text: []const u8,
    at: usize = 0,
    /// In how many windows, one inside the other. The patch itself is the first.
    depth: usize = 0,
    pub const Object = struct {
        name: []const u8,
        rest: []const u8,
        fn channels(o: *const Object) usize {
            var it = std.mem.tokenizeAny(u8, o.rest, " \n\r,");
            var most_: usize = 0;
            var any = false;
            while (it.next()) |word| {
                if (word[0] == '-') break;
                any = true;
                most_ = @max(most_, @min(64, std.fmt.parseInt(usize, word, 10) catch continue));
            }
            return if (any) most_ else 2;
        }
    };
    pub fn next(o: *Objects) ?Object {
        while (o.at < o.text.len) {
            // Up to a semicolon without a backslash.
            var end = o.at;
            while (end < o.text.len and (o.text[end] != ';' or end > 0 and o.text[end - 1] == '\\')) end += 1;
            const line = std.mem.trim(u8, o.text[o.at..end], " \r\n");
            o.at = end + 1;
            var it = std.mem.tokenizeAny(u8, line, " \r\n");
            const kind = it.next() orelse continue;
            const word = it.next() orelse continue;
            if (std.mem.eql(u8, kind, "#N") and std.mem.eql(u8, word, "canvas")) o.depth += 1;
            if (!std.mem.eql(u8, kind, "#X")) continue;
            if (std.mem.eql(u8, word, "restore")) o.depth -|= 1;
            if (!std.mem.eql(u8, word, "obj")) continue;
            _ = it.next() orelse continue;
            _ = it.next() orelse continue;
            const name = it.next() orelse continue;
            return .{ .name = std.mem.trimEnd(u8, name, ","), .rest = it.rest() };
        }
        return null;
    }
};
/// Reads a patch and those it is made of, without running anything.
pub fn gather(alloc: Alloc, folder: []const u8, name: []const u8) !Package {
    var p = init(alloc);
    errdefer p.deinit();
    try p.read(folder, name);
    var i: usize = 0;
    while (i < p.files.items.len and i < 256) : (i += 1) {
        var it = Objects{ .text = p.files.items[i].data };
        while (it.next()) |o| {
            var words = std.mem.tokenizeAny(u8, o.rest, " \r\n");
            // What `clone` makes copies of stands somewhere behind it.
            const all = std.mem.eql(u8, o.name, "clone");
            var word: ?[]const u8 = o.name;
            while (word) |w| : (word = if (all) words.next() else null) {
                var buf: [512]u8 = undefined;
                const file = std.fmt.bufPrint(&buf, "{s}.pd", .{w}) catch continue;
                p.read(folder, file) catch |e| if (e == error.OutOfMemory) return e;
            }
        }
    }
    return p;
}

test "a patch goes into a song and comes back, and a damaged one does not" {
    const testing = std.testing;
    const alloc = testing.allocator;
    var p = init(alloc);
    defer p.deinit();
    try p.add("Pond.pd", "#N canvas 0 0 400 300 12;\n#X obj 10 10 adc~;\n#X obj 10 40 frog 3;\n#X obj 9 9 dac~ 1 2 5;\n");
    try p.add("frog.pd", "#N canvas 0 0 400 300 12;\n#X obj 10 10 inlet~;\n#X obj 10 90 outlet~;\n#X obj 1 1 notein;\n");
    try p.add("sounds/water.wav", "RIFF\x00\x01");
    for ([_][]const u8{ "", "/etc/passwd", "../up.pd", "a/../../b", "a//b", "a/.", "x\x00y", "a\\b" }) |bad| try testing.expectError(error.PluginState, p.add(bad, ""));
    const bytes = try p.encode(alloc, &.{.{ .id = 7, .value = 0.25 }});
    defer alloc.free(bytes);
    var d = try decode(alloc, bytes);
    defer d.deinit();
    try testing.expect(p.same(&d.package));
    try testing.expectEqualDeep(&[_]Setting{.{ .id = 7, .value = 0.25 }}, d.settings);
    for (0..bytes.len) |n| if (decode(alloc, bytes[0..n])) |x| {
        var y = x;
        y.deinit();
        return error.TestUnexpectedResult;
    } else |_| {};
    var rng = std.Random.DefaultPrng.init(1);
    for (0..3000) |_| {
        const bad = try alloc.dupe(u8, bytes);
        defer alloc.free(bad);
        for (0..3) |_| bad[rng.random().uintLessThan(usize, bad.len)] = rng.random().int(u8);
        var y = decode(alloc, bad) catch continue;
        for (y.package.files.items) |f| try testing.expect(fits(f.name));
        y.deinit();
    }
    const a = p.about();
    try testing.expectEqualDeep(About{ .outs = 5, .ins = 2, .hears = true }, a);
    try testing.expectEqual(.effect, a.sort().?);
}
