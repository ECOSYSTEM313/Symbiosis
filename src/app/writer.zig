//! Writes finished sounds as files. WAV and AIFF are made here, byte by byte.
//! FLAC and M4A come from the encoders of the system. The tempo, marks and a
//! loop go in with them, as far as the format has a place for that. Works on any
//! thread.
const std = @import("std");
const Pair = @import("../rack/signal.zig").Pair;
const Writer = @This();

const Ref = *anyopaque;
const Description = extern struct { rate: f64, id: u32, flags: u32, packet_bytes: u32 = 0, packet_frames: u32, frame_bytes: u32 = 0, channels: u32 = 2, bits: u32 = 0, reserved: u32 = 0 };
const Buffer = extern struct { channels: u32 = 2, bytes: u32, data: [*]u8 };
const Buffers = extern struct { count: u32 = 1, one: Buffer };
extern fn CFURLCreateFromFileSystemRepresentation(alloc: ?Ref, path: [*]const u8, n: isize, folder: u8) ?Ref;
extern fn CFStringCreateWithBytes(alloc: ?Ref, bytes: [*]const u8, n: isize, encoding: u32, marked: u8) ?Ref;
extern fn CFDictionaryCreateMutable(alloc: ?Ref, most: isize, keys: *const anyopaque, values: *const anyopaque) ?Ref;
extern fn CFDictionarySetValue(d: Ref, key: Ref, value: Ref) void;
extern const kCFTypeDictionaryKeyCallBacks: anyopaque;
extern const kCFTypeDictionaryValueCallBacks: anyopaque;
extern fn CFRelease(r: Ref) void;
extern fn ExtAudioFileCreateWithURL(url: Ref, kind: u32, format: *const Description, layout: ?Ref, flags: u32, out: *?Ref) i32;
extern fn ExtAudioFileDispose(f: Ref) i32;
extern fn ExtAudioFileGetProperty(f: Ref, id: u32, size: *u32, data: *anyopaque) i32;
extern fn ExtAudioFileSetProperty(f: Ref, id: u32, size: u32, data: *const anyopaque) i32;
extern fn ExtAudioFileWrite(f: Ref, frames: u32, from: *const Buffers) i32;
extern fn AudioConverterSetProperty(c: Ref, id: u32, size: u32, data: *const anyopaque) i32;
extern fn AudioFileSetProperty(f: Ref, id: u32, size: u32, data: *const anyopaque) i32;
fn code(comptime s: *const [4]u8) u32 {
    return std.mem.readInt(u32, s, .big);
}

pub const Format = enum {
    wav,
    aiff,
    flac,
    alac,
    aac,
    pub fn extension(f: Format) []const u8 {
        return switch (f) {
            .wav => "wav",
            .aiff => "aiff",
            .flac => "flac",
            .alac, .aac => "m4a",
        };
    }
    /// By the name of a file.
    pub fn of(path: []const u8) ?Format {
        const end = std.fs.path.extension(path);
        for ([_][]const u8{ ".wav", ".aif", ".aiff", ".flac", ".m4a" }, [_]Format{ .wav, .aiff, .aiff, .flac, .aac }) |x, f| if (std.ascii.eqlIgnoreCase(end, x)) return f;
        return null;
    }
    /// The nearest to what somebody wants that it can do.
    pub fn bitsFor(f: Format, want: u8) u8 {
        return switch (f) {
            .wav, .aiff => want,
            .flac, .alac => @min(want, 24),
            // It has no samples of its own. The encoder gets floats.
            .aac => 32,
        };
    }
    pub fn rateFor(f: Format, want: u32) u32 {
        return if (f != .aac or want <= 48000) want else if (want % 11025 == 0) 44100 else 48000;
    }
};
pub const Mark = struct { at: u64, name: []const u8 };
/// What a file says about its sound. All places are counted in frames.
pub const Tags = struct {
    title: []const u8 = "",
    tempo: f64 = 120,
    /// Quarter notes from its beginning to its end.
    beats: f64 = 0,
    /// It goes round without a gap.
    loop: bool = false,
    marks: []const Mark = &.{},
};
pub const Spec = struct {
    format: Format = .wav,
    /// 16 or 24, or 32 for floats.
    bits: u8 = 24,
    /// Of what comes in. AAC may take it down.
    rate: u32,
    /// All that will come in.
    frames: u64,
    /// A little noise instead of the harsh errors of 16 bits.
    dither: bool = false,
    tags: ?Tags = null,
};
const part = 4096;
const program = "Symbiosis";

io: std.Io,
alloc: std.mem.Allocator,
path: []u8,
spec: Spec,
to: union(enum) { file: std.Io.File, encoder: Ref },
/// Bytes before the sound, and what comes after it.
front: u64 = 0,
behind: []u8 = &.{},
done: u64 = 0,
random: u32 = 0x9e3779b9,
room: [part * 8]u8 = undefined,

/// Gives a finished file or folder its name, but never that of something that is
/// there already.
pub fn settle(io: std.Io, from: []const u8, to: []const u8) !void {
    const dir = std.Io.Dir.cwd();
    dir.renamePreserve(from, dir, to, io) catch |e| {
        if (e != error.OperationUnsupported) return e;
        // The disk cannot do both at once. Many memory sticks are like that.
        if (dir.access(io, to, .{})) |_| return error.PathAlreadyExists else |_| try dir.rename(from, dir, to, io);
    };
}

/// Writes over what is there. The file is only good after `finish`.
pub fn create(io: std.Io, alloc: std.mem.Allocator, path: []const u8, spec: Spec) !*Writer {
    std.debug.assert(spec.bits == spec.format.bitsFor(spec.bits) and (spec.bits == 16 or spec.bits == 24 or spec.bits == 32));
    const w = try alloc.create(Writer);
    errdefer alloc.destroy(w);
    // The encoder of FLAC has no way to give it tags. They are put in later.
    const own = try std.fmt.allocPrint(alloc, "{s}{s}", .{ path, if (spec.format == .flac) ".part" else "" });
    errdefer alloc.free(own);
    w.* = .{ .io = io, .alloc = alloc, .path = own, .spec = spec, .to = undefined };
    switch (spec.format) {
        .wav, .aiff => {
            w.behind = if (spec.tags) |*t| (if (spec.format == .wav) try tagsOfWav(alloc, &spec, t) else try tagsOfAiff(alloc, &spec, t)) else try alloc.alloc(u8, 0);
            errdefer alloc.free(w.behind);
            var buf: [front_room]u8 = undefined;
            const bytes = if (spec.format == .wav) header(&buf, spec.rate, spec.bits, spec.frames, w.behind.len, false) else try headerOfAiff(&buf, &spec, w.behind.len);
            const file = try std.Io.Dir.cwd().createFile(io, own, .{});
            errdefer file.close(io);
            try file.writePositionalAll(io, bytes, 0);
            w.front = bytes.len;
            w.to = .{ .file = file };
        },
        .flac, .alac, .aac => w.to = .{ .encoder = try encoder(own, &spec) },
    }
    return w;
}
fn encoder(path: []const u8, spec: *const Spec) !Ref {
    const url = CFURLCreateFromFileSystemRepresentation(null, path.ptr, @intCast(path.len), 0) orelse return error.Encoder;
    defer CFRelease(url);
    const rate: f64 = @floatFromInt(spec.format.rateFor(spec.rate));
    const about: Description = switch (spec.format) {
        .aac => .{ .rate = rate, .id = code("aac "), .flags = 0, .packet_frames = 1024 },
        else => .{ .rate = rate, .id = if (spec.format == .flac) code("flac") else code("alac"), .flags = if (spec.bits == 16) 1 else 3, .packet_frames = 4096 },
    };
    var made: ?Ref = null;
    // 1 writes over what is there.
    if (ExtAudioFileCreateWithURL(url, if (spec.format == .flac) code("flac") else code("m4af"), &about, null, 1, &made) != 0) return error.Encoder;
    const f = made orelse return error.Encoder;
    errdefer _ = ExtAudioFileDispose(f);
    // Packed, and floats or whole numbers with a sign.
    const bytes = 2 * @as(u32, spec.bits) / 8;
    const ours = Description{ .rate = @floatFromInt(spec.rate), .id = code("lpcm"), .flags = 8 | @as(u32, if (spec.bits == 32) 1 else 4), .packet_bytes = bytes, .packet_frames = 1, .frame_bytes = bytes, .bits = spec.bits };
    if (ExtAudioFileSetProperty(f, code("cfmt"), @sizeOf(Description), &ours) != 0) return error.Encoder;
    if (spec.format == .aac) {
        var converter: ?Ref = null;
        var size: u32 = @sizeOf(?Ref);
        if (ExtAudioFileGetProperty(f, code("acnv"), &size, @ptrCast(&converter)) == 0) if (converter) |c| {
            _ = AudioConverterSetProperty(c, code("brat"), 4, &@as(u32, 256_000));
            _ = ExtAudioFileSetProperty(f, code("acfg"), @sizeOf(?Ref), @ptrCast(&@as(?Ref, null)));
        };
    }
    if (spec.format != .flac) if (spec.tags) |*t| tell(f, t);
    return f;
}
pub fn put(w: *Writer, frames: []const Pair) !void {
    var left = frames;
    while (left.len > 0) {
        const now = left[0..@min(part, left.len)];
        const bytes = w.convert(now);
        switch (w.to) {
            .file => |f| try f.writePositionalAll(w.io, bytes, w.front + w.done * w.spec.bits / 4),
            .encoder => |f| if (ExtAudioFileWrite(f, @intCast(now.len), &.{ .one = .{ .bytes = @intCast(bytes.len), .data = &w.room } }) != 0) return error.Encoder,
        }
        w.done += now.len;
        left = left[now.len..];
    }
}
/// Everything is there. Frees the writer, even if this fails.
pub fn finish(w: *Writer) !void {
    std.debug.assert(w.done == w.spec.frames);
    switch (w.to) {
        .file => |f| {
            defer w.free();
            defer f.close(w.io);
            try f.writePositionalAll(w.io, w.behind, w.front + w.done * w.spec.bits / 4);
        },
        .encoder => |f| {
            defer w.free();
            if (ExtAudioFileDispose(f) != 0) return error.Encoder;
            if (w.spec.format == .flac) try w.comment();
        },
    }
}
/// Nobody wants it any more. What is there so far goes as well.
pub fn abandon(w: *Writer) void {
    switch (w.to) {
        .file => |f| f.close(w.io),
        .encoder => |f| _ = ExtAudioFileDispose(f),
    }
    std.Io.Dir.cwd().deleteFile(w.io, w.path) catch {};
    w.free();
}
fn free(w: *Writer) void {
    w.alloc.free(w.path);
    w.alloc.free(w.behind);
    w.alloc.destroy(w);
}

fn convert(w: *Writer, frames: []const Pair) []const u8 {
    const order: std.builtin.Endian = if (w.spec.format == .aiff) .big else .little;
    const size = w.spec.bits / 8;
    for (frames, 0..) |x, i| inline for (0..2) |ch| {
        const to = w.room[(2 * i + ch) * size ..];
        const v: f32 = x[ch];
        switch (size) {
            2 => {
                // Where nothing sounds at all, it stays like that.
                const noise = if (w.spec.dither and v != 0) w.shake() else 0;
                std.mem.writeInt(i16, to[0..2], @intFromFloat(@round(std.math.clamp(v * 32767 + noise, -32767, 32767))), order);
            },
            3 => std.mem.writeInt(i24, to[0..3], @intFromFloat(@round(std.math.clamp(@as(f64, v), -1, 1) * 8388607)), order),
            // An encoder does not know what to do with more than full scale.
            else => std.mem.writeInt(u32, to[0..4], @bitCast(if (w.spec.format == .aac) std.math.clamp(v, -1, 1) else v), order),
        }
    };
    return w.room[0 .. frames.len * 2 * size];
}
/// The sum of two dice, from -1 to 1 steps.
fn shake(w: *Writer) f32 {
    w.random ^= w.random << 13;
    w.random ^= w.random >> 17;
    w.random ^= w.random << 5;
    return @as(f32, @floatFromInt((w.random & 0xffff) + (w.random >> 16))) / 65536 - 1;
}

const front_room = 94;
/// So much more than its sound a WAV file can hold before it needs wide numbers.
const narrow = std.math.maxInt(u32) - 1024;
/// The beginning of a WAV file, up to its sound. `more` bytes come after that. A
/// file that is still growing keeps some room `free`, so that what is there does
/// not have to move once it is longer than 4 GB.
pub fn header(buf: *[front_room]u8, rate: u32, bits: u8, frames: u64, more: u64, keeps: bool) []const u8 {
    var to = std.Io.Writer.fixed(buf);
    const float = bits == 32;
    const size = frames * bits / 4;
    const wide = size + more > narrow;
    const all = size + more + @as(u64, if (float) 50 else 36) + @as(u64, if (wide or keeps) 36 else 0);
    build(&to, rate, bits, frames, size, all, wide, keeps) catch unreachable;
    return to.buffered();
}
fn build(to: *std.Io.Writer, rate: u32, bits: u8, frames: u64, size: u64, all: u64, wide: bool, keeps: bool) !void {
    const float = bits == 32;
    const none = std.math.maxInt(u32);
    try to.writeAll(if (wide) "RF64" else "RIFF");
    try to.writeInt(u32, if (wide) none else @intCast(all), .little);
    try to.writeAll("WAVE");
    if (wide or keeps) {
        try to.writeAll(if (wide) "ds64" else "JUNK");
        try to.writeInt(u32, 28, .little);
        for ([_]u64{ all, size, frames }) |v| try to.writeInt(u64, if (wide) v else 0, .little);
        try to.writeInt(u32, 0, .little);
    }
    try to.writeAll("fmt ");
    try to.writeInt(u32, if (float) 18 else 16, .little);
    try to.writeInt(u16, if (float) 3 else 1, .little);
    try to.writeInt(u16, 2, .little);
    try to.writeInt(u32, rate, .little);
    try to.writeInt(u32, rate * bits / 4, .little);
    try to.writeInt(u16, bits / 4, .little);
    try to.writeInt(u16, bits, .little);
    if (float) {
        try to.writeInt(u16, 0, .little);
        try to.writeAll("fact");
        try to.writeInt(u32, 4, .little);
        try to.writeInt(u32, if (wide) none else @intCast(frames), .little);
    }
    try to.writeAll("data");
    try to.writeInt(u32, if (wide) none else @intCast(size), .little);
}
fn headerOfAiff(buf: *[front_room]u8, spec: *const Spec, more: u64) ![]const u8 {
    const float = spec.bits == 32;
    const size = spec.frames * spec.bits / 4;
    const about: u32 = if (float) 24 else 18;
    const all = 4 + @as(u64, if (float) 12 else 0) + 8 + about + 16 + size + more;
    if (all > std.math.maxInt(u32)) return error.TooLong;
    var to = std.Io.Writer.fixed(buf);
    to.writeAll("FORM") catch unreachable;
    to.writeInt(u32, @intCast(all), .big) catch unreachable;
    if (float) to.writeAll("AIFCFVER\x00\x00\x00\x04\xa2\x80\x51\x40") catch unreachable else to.writeAll("AIFF") catch unreachable;
    to.writeAll("COMM") catch unreachable;
    to.writeInt(u32, about, .big) catch unreachable;
    to.writeInt(u16, 2, .big) catch unreachable;
    to.writeInt(u32, @intCast(spec.frames), .big) catch unreachable;
    to.writeInt(u16, spec.bits, .big) catch unreachable;
    // Ten bytes, as the processors of its time had them.
    to.writeInt(u80, @bitCast(@as(f80, @floatFromInt(spec.rate))), .big) catch unreachable;
    if (float) to.writeAll("fl32\x00\x00") catch unreachable;
    to.writeAll("SSND") catch unreachable;
    to.writeInt(u32, @intCast(size + 8), .big) catch unreachable;
    to.writeInt(u64, 0, .big) catch unreachable;
    return to.buffered();
}

/// One piece of a file: its name, how long it is, and an even number of bytes.
fn chunk(to: *std.Io.Writer, name: *const [4]u8, body: []const u8, order: std.builtin.Endian) !void {
    try to.writeAll(name);
    try to.writeInt(u32, @intCast(body.len), order);
    try to.writeAll(body);
    if (body.len % 2 != 0) try to.writeByte(0);
}
fn tagsOfWav(alloc: std.mem.Allocator, spec: *const Spec, t: *const Tags) ![]u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var all = std.Io.Writer.Allocating.init(alloc);
    errdefer all.deinit();
    const to = &all.writer;
    {
        // How ACID and those after it know tempo and length. A loop goes along
        // with the tempo, and everything else plays once.
        var one = std.Io.Writer.Allocating.init(a);
        const w = &one.writer;
        try w.writeInt(u32, if (t.loop) 4 else 1 | 8, .little);
        try w.writeInt(u16, 60, .little);
        try w.writeInt(u16, 0x8000, .little);
        try w.writeInt(u32, 0, .little);
        try w.writeInt(u32, @intFromFloat(@round(t.beats)), .little);
        try w.writeInt(u16, 4, .little);
        try w.writeInt(u16, 4, .little);
        try w.writeInt(u32, @bitCast(@as(f32, @floatCast(t.tempo))), .little);
        try chunk(to, "acid", one.written(), .little);
    }
    if (t.loop) {
        var one = std.Io.Writer.Allocating.init(a);
        const w = &one.writer;
        // Whose it is, billionths of a second in a frame, middle C, and one loop
        // from the first to the last frame, forwards and without an end.
        const wide = spec.frames > std.math.maxInt(u32);
        for ([_]u32{ 0, 0, 1_000_000_000 / spec.rate, 60, 0, 0, 0, 1, 0, 0, 0, 0, if (wide) std.math.maxInt(u32) else @intCast(spec.frames - 1), 0, 0 }) |v| try w.writeInt(u32, v, .little);
        try chunk(to, "smpl", one.written(), .little);
    }
    if (t.marks.len > 0) {
        var places = std.Io.Writer.Allocating.init(a);
        var names = std.Io.Writer.Allocating.init(a);
        try names.writer.writeAll("adtl");
        try places.writer.writeInt(u32, @intCast(t.marks.len), .little);
        for (t.marks, 1..) |m, i| {
            const at = std.math.lossyCast(u32, m.at);
            for ([_]u32{ @intCast(i), at, std.mem.readInt(u32, "data", .little), 0, 0, at }) |v| try places.writer.writeInt(u32, v, .little);
            var one = std.Io.Writer.Allocating.init(a);
            try one.writer.writeInt(u32, @intCast(i), .little);
            try one.writer.print("{s}\x00", .{m.name});
            try chunk(&names.writer, "labl", one.written(), .little);
        }
        try chunk(to, "cue ", places.written(), .little);
        try chunk(to, "LIST", names.written(), .little);
    }
    var info = std.Io.Writer.Allocating.init(a);
    try info.writer.writeAll("INFO");
    if (t.title.len > 0) try chunk(&info.writer, "INAM", try std.fmt.allocPrint(a, "{s}\x00", .{t.title}), .little);
    try chunk(&info.writer, "ISFT", program ++ "\x00", .little);
    try chunk(to, "LIST", info.written(), .little);
    try chunk(to, "id3 ", try id3(a, t), .little);
    return all.toOwnedSlice();
}
fn tagsOfAiff(alloc: std.mem.Allocator, spec: *const Spec, t: *const Tags) ![]u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var all = std.Io.Writer.Allocating.init(alloc);
    errdefer all.deinit();
    const to = &all.writer;
    const count = t.marks.len + @as(usize, if (t.loop) 2 else 0);
    if (count > 0) {
        var one = std.Io.Writer.Allocating.init(a);
        const w = &one.writer;
        try w.writeInt(u16, @intCast(count), .big);
        for (0..count) |i| {
            const m = if (i < t.marks.len) t.marks[i] else if (i == t.marks.len) Mark{ .at = 0, .name = "Loop start" } else Mark{ .at = spec.frames, .name = "Loop end" };
            const name = m.name[0..@min(m.name.len, 254)];
            try w.writeInt(u16, @intCast(i + 1), .big);
            try w.writeInt(u32, std.math.lossyCast(u32, m.at), .big);
            try w.writeByte(@intCast(name.len));
            try w.writeAll(name);
            if (name.len % 2 == 0) try w.writeByte(0);
        }
        try chunk(to, "MARK", one.written(), .big);
    }
    if (t.loop) {
        const first: u16 = @intCast(t.marks.len + 1);
        var one = std.Io.Writer.Allocating.init(a);
        // Middle C on all keys, as loud as it is, and one loop between two marks.
        try one.writer.writeAll(&.{ 60, 0, 0, 127, 1, 127, 0, 0 });
        for ([_]u16{ 1, first, first + 1, 0, 0, 0 }) |v| try one.writer.writeInt(u16, v, .big);
        try chunk(to, "INST", one.written(), .big);
    }
    if (t.title.len > 0) try chunk(to, "NAME", t.title, .big);
    try chunk(to, "ID3 ", try id3(a, t), .big);
    return all.toOwnedSlice();
}
/// The tags of an MP3, which many programs look for in other files too.
fn id3(a: std.mem.Allocator, t: *const Tags) ![]const u8 {
    var body = std.Io.Writer.Allocating.init(a);
    for ([_]*const [4]u8{ "TIT2", "TBPM", "TSSE" }, [_][]const u8{ t.title, try tempoText(a, t.tempo), program }) |name, text| {
        if (text.len == 0) continue;
        var one = std.Io.Writer.Allocating.init(a);
        const plain = for (text) |c| {
            if (c >= 0x80) break false;
        } else true;
        if (plain) try one.writer.print("\x00{s}", .{text}) else {
            try one.writer.writeAll("\x01\xff\xfe");
            for (try std.unicode.utf8ToUtf16LeAlloc(a, text)) |c| try one.writer.writeInt(u16, std.mem.littleToNative(u16, c), .little);
        }
        try body.writer.writeAll(name);
        try body.writer.writeInt(u32, @intCast(one.written().len), .big);
        try body.writer.writeInt(u16, 0, .big);
        try body.writer.writeAll(one.written());
    }
    const n: u32 = @intCast(body.written().len);
    var out = std.Io.Writer.Allocating.init(a);
    try out.writer.writeAll("ID3\x03\x00\x00");
    // Seven bits in each byte.
    for ([_]u5{ 21, 14, 7, 0 }) |k| try out.writer.writeByte(@intCast(n >> k & 127));
    try out.writer.writeAll(body.written());
    return out.written();
}
fn tempoText(a: std.mem.Allocator, tempo: f64) ![]const u8 {
    return if (@abs(tempo - @round(tempo)) < 0.05) std.fmt.allocPrint(a, "{d:.0}", .{tempo}) else std.fmt.allocPrint(a, "{d:.2}", .{tempo});
}
/// Gives an M4A its title and its tempo.
fn tell(f: Ref, t: *const Tags) void {
    var file: ?Ref = null;
    var size: u32 = @sizeOf(?Ref);
    if (ExtAudioFileGetProperty(f, code("afil"), &size, @ptrCast(&file)) != 0) return;
    const words = CFDictionaryCreateMutable(null, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks) orelse return;
    defer CFRelease(words);
    var buf: [64]u8 = undefined;
    var room = std.heap.FixedBufferAllocator.init(&buf);
    for ([_][]const u8{ "title", "tempo", "encoding application" }, [_][]const u8{ t.title, tempoText(room.allocator(), t.tempo) catch "", program }) |name, text| {
        if (text.len == 0) continue;
        const utf8 = 0x08000100;
        const k = CFStringCreateWithBytes(null, name.ptr, @intCast(name.len), utf8, 0) orelse continue;
        defer CFRelease(k);
        const v = CFStringCreateWithBytes(null, text.ptr, @intCast(text.len), utf8, 0) orelse continue;
        defer CFRelease(v);
        CFDictionarySetValue(words, k, v);
    }
    _ = AudioFileSetProperty(file orelse return, code("info"), @sizeOf(Ref), @ptrCast(&words));
}
/// Copies the FLAC that the system has made, with our own comments in it.
fn comment(w: *Writer) !void {
    const io = w.io;
    const dir = std.Io.Dir.cwd();
    defer dir.deleteFile(io, w.path) catch {};
    var arena = std.heap.ArenaAllocator.init(w.alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const from = try dir.openFile(io, w.path, .{});
    defer from.close(io);
    var front = std.Io.Writer.Allocating.init(a);
    var at: u64 = 4;
    var word: [4]u8 = undefined;
    if (try from.readPositionalAll(io, &word, 0) != 4 or !std.mem.eql(u8, &word, "fLaC")) return error.Encoder;
    try front.writer.writeAll(&word);
    // Each block says what it is, whether it is the last one, and how long.
    while (true) {
        if (try from.readPositionalAll(io, &word, at) != 4) return error.Encoder;
        const n = std.mem.readInt(u24, word[1..4], .big);
        const kind = word[0] & 127;
        if (kind != 1 and kind != 4) {
            const body = try a.alloc(u8, n);
            if (try from.readPositionalAll(io, body, at + 4) != n) return error.Encoder;
            try front.writer.writeByte(kind);
            try front.writer.writeAll(word[1..4]);
            try front.writer.writeAll(body);
        }
        at += 4 + @as(u64, n);
        if (word[0] & 128 != 0) break;
    }
    const said = try comments(a, &w.spec);
    try front.writer.writeByte(128 | 4);
    try front.writer.writeInt(u24, @intCast(said.len), .big);
    try front.writer.writeAll(said);
    const to = try dir.createFile(io, w.path[0 .. w.path.len - ".part".len], .{});
    defer to.close(io);
    try to.writePositionalAll(io, front.written(), 0);
    var out: u64 = front.written().len;
    while (true) {
        const n = try from.readPositionalAll(io, &w.room, at);
        try to.writePositionalAll(io, w.room[0..n], out);
        at += n;
        out += n;
        if (n < w.room.len) return;
    }
}
fn comments(a: std.mem.Allocator, spec: *const Spec) ![]const u8 {
    var all: std.ArrayList([]const u8) = .empty;
    if (spec.tags) |*t| {
        if (t.title.len > 0) try all.append(a, try std.fmt.allocPrint(a, "TITLE={s}", .{t.title}));
        try all.append(a, try std.fmt.allocPrint(a, "BPM={s}", .{try tempoText(a, t.tempo)}));
        try all.append(a, "ENCODER=" ++ program);
        if (t.loop) {
            try all.append(a, "LOOPSTART=0");
            try all.append(a, try std.fmt.allocPrint(a, "LOOPLENGTH={d}", .{spec.frames}));
        }
        for (t.marks, 1..) |m, i| {
            const ms = m.at * 1000 / spec.rate;
            try all.append(a, try std.fmt.allocPrint(a, "CHAPTER{d:0>3}={d:0>2}:{d:0>2}:{d:0>2}.{d:0>3}", .{ i, ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000 }));
            try all.append(a, try std.fmt.allocPrint(a, "CHAPTER{d:0>3}NAME={s}", .{ i, m.name }));
        }
    }
    var out = std.Io.Writer.Allocating.init(a);
    try out.writer.writeInt(u32, program.len, .little);
    try out.writer.writeAll(program);
    try out.writer.writeInt(u32, @intCast(all.items.len), .little);
    for (all.items) |x| {
        try out.writer.writeInt(u32, @intCast(x.len), .little);
        try out.writer.writeAll(x);
    }
    return out.written();
}

const Sound = @import("sound.zig");
/// The bytes of a file in the folder of a test.
fn whole(alloc: std.mem.Allocator, path: []const u8) ![]u8 {
    return std.Io.Dir.cwd().readFileAlloc(std.testing.io, path, alloc, .limited(1 << 24));
}
/// The piece of a WAV or AIFF file with this name.
fn piece(file: []const u8, name: *const [4]u8, order: std.builtin.Endian) ?[]const u8 {
    var at: usize = 12;
    while (at + 8 <= file.len) {
        const n = std.mem.readInt(u32, file[at + 4 ..][0..4], order);
        if (std.mem.eql(u8, file[at..][0..4], name)) return file[at + 8 ..][0..n];
        at += 8 + n + n % 2;
    }
    return null;
}
fn wave(alloc: std.mem.Allocator, frames: usize, rate: u32) ![]Pair {
    const all = try alloc.alloc(Pair, frames);
    for (all, 0..) |*x, i| {
        const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(rate)) * 2 * std.math.pi;
        x.* = .{ 0.8 * @sin(t * 440), -0.3 * @sin(t * 1000) };
    }
    return all;
}
test "what is written comes back from every format, frame by frame" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const Case = struct { format: Format, bits: u8, rate: u32, off: f32 };
    const most = struct {
        fn f(bits: u5) f32 {
            return 0.51 / @as(f32, @floatFromInt(@as(u32, 1) << (bits - 1)));
        }
    }.f;
    for ([_]Case{
        .{ .format = .wav, .bits = 16, .rate = 44100, .off = most(16) + 0.00003 },
        .{ .format = .wav, .bits = 24, .rate = 48000, .off = 0.0000003 },
        .{ .format = .wav, .bits = 32, .rate = 96000, .off = 0 },
        .{ .format = .aiff, .bits = 16, .rate = 48000, .off = most(16) + 0.00003 },
        .{ .format = .aiff, .bits = 24, .rate = 88200, .off = 0.0000003 },
        .{ .format = .aiff, .bits = 32, .rate = 44100, .off = 0 },
        .{ .format = .flac, .bits = 16, .rate = 48000, .off = most(16) + 0.00003 },
        .{ .format = .flac, .bits = 24, .rate = 96000, .off = 0.0000003 },
        .{ .format = .alac, .bits = 16, .rate = 44100, .off = most(16) + 0.00003 },
        .{ .format = .alac, .bits = 24, .rate = 96000, .off = 0.0000003 },
        .{ .format = .aac, .bits = 32, .rate = 44100, .off = 0.03 },
        .{ .format = .aac, .bits = 32, .rate = 48000, .off = 0.03 },
    }, 0..) |c, k| for ([_]bool{ false, true }) |tagged| {
        const frames = try wave(alloc, 10_007, c.rate);
        defer alloc.free(frames);
        const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Käse {d} {}.{s}", .{ tmp.sub_path, k, tagged, c.format.extension() });
        defer alloc.free(path);
        const w = try create(std.testing.io, alloc, path, .{ .format = c.format, .bits = c.bits, .rate = c.rate, .frames = frames.len, .tags = if (tagged) .{ .title = "Käse", .tempo = 138, .beats = 4, .loop = true, .marks = &.{ .{ .at = 0, .name = "Scene 1" }, .{ .at = 5000, .name = "Scene 22" } } } else null });
        try w.put(frames[0..7]);
        try w.put(frames[7..]);
        try w.finish();
        const back = try Sound.open(alloc, path);
        defer back.release();
        try std.testing.expectEqual(frames.len, back.frames.len);
        try std.testing.expectEqual(@as(f32, @floatFromInt(c.rate)), back.rate);
        // An encoder with losses needs a moment to settle.
        const from: usize = if (c.format == .aac) 2048 else 0;
        for (frames[from .. frames.len - from], back.frames[from .. frames.len - from]) |x, y| if (@reduce(.Max, @abs(x - y)) > c.off) {
            std.debug.print("{t} {d} {any} {any}\n", .{ c.format, c.bits, x, y });
            return error.Different;
        };
    };
}
test "a file says how fast it is, where its scenes begin and that it goes round" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const frames = try wave(alloc, 5000, 48000);
    defer alloc.free(frames);
    for ([_]Format{ .wav, .aiff, .flac, .alac }) |f| {
        const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/a.{s}", .{ tmp.sub_path, f.extension() });
        defer alloc.free(path);
        const w = try create(std.testing.io, alloc, path, .{ .format = f, .rate = 48000, .frames = frames.len, .tags = .{ .title = "Käse", .tempo = 138, .beats = 4, .loop = true, .marks = &.{ .{ .at = 0, .name = "Scene 1" }, .{ .at = 2400, .name = "Scene 22" } } } });
        try w.put(frames);
        try w.finish();
        const file = try whole(alloc, path);
        defer alloc.free(file);
        switch (f) {
            .wav => {
                try std.testing.expectEqual(file.len - 8, std.mem.readInt(u32, file[4..8], .little));
                try std.testing.expectEqual(5000 * 6, piece(file, "data", .little).?.len);
                const acid = piece(file, "acid", .little).?;
                try std.testing.expectEqual(4, std.mem.readInt(u32, acid[0..4], .little));
                try std.testing.expectEqual(4, std.mem.readInt(u32, acid[12..16], .little));
                try std.testing.expectEqual(@as(u32, @bitCast(@as(f32, 138))), std.mem.readInt(u32, acid[20..24], .little));
                const smpl = piece(file, "smpl", .little).?;
                try std.testing.expectEqual(4999, std.mem.readInt(u32, smpl[48..52], .little));
                const cue = piece(file, "cue ", .little).?;
                try std.testing.expectEqual(4 + 2 * 24, cue.len);
                try std.testing.expectEqual(2400, std.mem.readInt(u32, cue[4 + 24 + 20 ..][0..4], .little));
                try std.testing.expect(std.mem.find(u8, piece(file, "LIST", .little).?, "labl\x0d\x00\x00\x00\x02\x00\x00\x00Scene 22\x00") != null);
                try std.testing.expect(std.mem.find(u8, piece(file, "id3 ", .little).?, "TBPM\x00\x00\x00\x04\x00\x00\x00138") != null);
                try std.testing.expect(std.mem.find(u8, piece(file, "id3 ", .little).?, "\x01\xff\xfeK\x00\xe4\x00s\x00e\x00") != null);
            },
            .aiff => {
                try std.testing.expectEqual(file.len - 8, std.mem.readInt(u32, file[4..8], .big));
                const marks = piece(file, "MARK", .big).?;
                try std.testing.expectEqual(4, std.mem.readInt(u16, marks[0..2], .big));
                try std.testing.expect(std.mem.find(u8, marks, "\x00\x02\x00\x00\x09\x60\x08Scene 22\x00") != null);
                try std.testing.expect(std.mem.find(u8, marks, "\x00\x04\x00\x00\x13\x88\x08Loop end\x00") != null);
                try std.testing.expectEqualSlices(u8, &.{ 0, 1, 0, 3, 0, 4 }, piece(file, "INST", .big).?[8..14]);
                try std.testing.expectEqualStrings("Käse", piece(file, "NAME", .big).?);
            },
            .flac => for ([_][]const u8{ "TITLE=Käse", "BPM=138", "LOOPLENGTH=5000", "CHAPTER002=00:00:00.050", "CHAPTER002NAME=Scene 22" }) |x| {
                const at = std.mem.find(u8, file[0..400], x) orelse return error.Missing;
                try std.testing.expectEqual(x.len, std.mem.readInt(u32, file[at - 4 ..][0..4], .little));
            },
            else => for ([_][]const u8{ "Käse", "tmpo", program }) |x| try std.testing.expect(std.mem.find(u8, file, x) != null),
        }
        // Only what was asked for is left behind.
        try std.testing.expectError(error.FileNotFound, tmp.dir.access(std.testing.io, "a.flac.part", .{}));
    }
}
test "too loud a sound is cut only where the format has no room for it, and noise hides the steps" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/a.wav", .{tmp.sub_path});
    defer alloc.free(path);
    for ([_]u8{ 16, 24, 32 }, [_]f32{ 1, 1, 1.5 }) |bits, top| {
        const w = try create(std.testing.io, alloc, path, .{ .bits = bits, .rate = 48000, .frames = 100, .dither = true });
        try w.put(&@as([100]Pair, @splat(.{ 1.5, -1.5 })));
        try w.finish();
        const back = try Sound.open(alloc, path);
        defer back.release();
        for (back.frames) |x| {
            try std.testing.expectApproxEqAbs(top, x[0], 0.0001);
            try std.testing.expectApproxEqAbs(-top, x[1], 0.0001);
        }
    }
    // A third of a step is lost without noise, and there on average with it.
    const step = 1.0 / 32767.0;
    const soft = try alloc.alloc(Pair, 40_000);
    defer alloc.free(soft);
    for (soft, 0..) |*x, i| x.* = if (i < 20_000) .{ step / 3.0, 0 } else .{ 0, 0 };
    for ([_]bool{ false, true }) |dither| {
        const w = try create(std.testing.io, alloc, path, .{ .bits = 16, .rate = 48000, .frames = soft.len, .dither = dither });
        try w.put(soft);
        try w.finish();
        const back = try Sound.open(alloc, path);
        defer back.release();
        var sum: f64 = 0;
        for (back.frames[0..20_000]) |x| sum += x[0];
        try std.testing.expectApproxEqAbs(@as(f64, if (dither) 1.0 / 3.0 else 0), sum / 20_000 / step, 0.02);
        // Silence stays silent.
        for (back.frames, 0..) |x, i| try std.testing.expect(x[1] == 0 and (i < 20_000 or x[0] == 0));
    }
}
test "files longer than 4 GB are read as well, and an AIFF of that length is refused" {
    const io = std.testing.io;
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/a.wav", .{tmp.sub_path});
    defer alloc.free(path);
    const long = 600_000_000;
    try std.testing.expectError(error.TooLong, create(io, alloc, path, .{ .format = .aiff, .bits = 32, .rate = 48000, .frames = long }));
    // It only takes up room where something was written.
    const some = try wave(alloc, 48000, 48000);
    defer alloc.free(some);
    for ([_]u64{ 48000, long }) |n| {
        const file = try std.Io.Dir.cwd().createFile(io, path, .{});
        {
            defer file.close(io);
            var buf: [front_room]u8 = undefined;
            const bytes = header(&buf, 48000, 32, n, 0, true);
            try std.testing.expectEqual(front_room, bytes.len);
            try file.writePositionalAll(io, bytes, 0);
            try file.writePositionalAll(io, std.mem.sliceAsBytes(some), front_room);
            try file.setLength(io, front_room + n * 8);
        }
        const back = try Sound.begin(alloc, path, 0.5);
        defer back.release();
        try std.testing.expectEqualSlices(Pair, some[0..20_000], back.frames[0..20_000]);
    }
}
test "a file that nobody wants any more goes" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    for (std.enums.values(Format)) |f| {
        const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/a.{s}", .{ tmp.sub_path, f.extension() });
        defer alloc.free(path);
        const w = try create(std.testing.io, alloc, path, .{ .format = f, .bits = f.bitsFor(24), .rate = 48000, .frames = 1000 });
        try w.put(&@as([100]Pair, @splat(.{ 0.5, 0.5 })));
        w.abandon();
    }
    var dir = try std.Io.Dir.cwd().openDir(std.testing.io, ".zig-cache/tmp", .{});
    defer dir.close(std.testing.io);
    for ([_][]const u8{ "a.wav", "a.aiff", "a.flac", "a.flac.part", "a.m4a" }) |name| try std.testing.expectError(error.FileNotFound, tmp.dir.access(std.testing.io, name, .{}));
    try std.testing.expectError(error.FileNotFound, create(std.testing.io, alloc, "/nowhere/at all.wav", .{ .rate = 48000, .frames = 1 }));
    try std.testing.expectError(error.Encoder, create(std.testing.io, alloc, "/nowhere/at all.flac", .{ .format = .flac, .rate = 48000, .frames = 1 }));
}
