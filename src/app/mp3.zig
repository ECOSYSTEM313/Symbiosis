//! Reads MP3 without the help of a system, with the decoder of zig-mp3 by Jeffrey C.
//! Ollie (MIT). What is kept of the start and the end is what the decoder of the Mac keeps,
//! so that a song does not shift when it changes computers: see Docs/MP3.md.
const std = @import("std");
const codec = @import("mp3");
const lead = @import("../DJ/lead.zig");
const Mp3 = @This();

/// Frames that the filters of Layer III lag behind.
const filters = 529;

rest: []const u8,
decoder: codec.Decoder,
rate: f64,
wide: u32,
/// The last frame of the file, how much of it there is, and how much has been given.
buffer: codec.FrameBuffer,
have: usize,
used: usize,
/// How many channels it has, which may not be what the first one had.
sides: u32,
/// Frames to drop at the start, and to give still. With no tag to say how long the sound
/// is, it is as long as all its frames, and silence follows where the start was dropped.
skip: u64,
left: ?u64,
owed: u64,
/// The library has read a tag and passed over its frame.
passed: bool = false,

pub fn init(file: []const u8) error{NotASound}!Mp3 {
    const tag = file[0..@min(lead.id3(file), file.len)];
    const sound = file[tag.len..];
    var m = Mp3{ .rest = sound, .decoder = .init(), .rate = 0, .wide = 0, .buffer = undefined, .have = 0, .used = 0, .sides = 0, .skip = filters, .left = null, .owed = filters };
    const first = Tag.of(sound);
    // What iTunes has noted down counts before what the encoder wrote.
    const noted: ?Trim = if (lead.smpb(tag)) |delay| if (lead.smpbFrames(tag)) |frames| .{ .delay = delay, .frames = frames } else null else null;
    if (noted orelse if (first) |f| f.trim else null) |t| {
        m.skip = @as(u64, t.delay) + filters;
        m.left = t.frames;
        m.owed = 0;
    }
    if (!m.decode()) return error.NotASound;
    m.wide = m.sides;
    // The library did not know the tag and played its frame as sound.
    if (first != null and m.decoder.info() == null) m.used = m.have;
    return m;
}
pub fn deinit(_: *Mp3) void {}

/// The next few frames, or none at the end.
pub fn next(m: *Mp3, into: []f32) []const f32 {
    var n: usize = 0;
    while (n + m.wide <= into.len) {
        if (m.left == 0) break;
        const room: u64 = @min((into.len - n) / m.wide, m.left orelse std.math.maxInt(u64));
        if (m.used == m.have and !m.decode()) {
            // The decoder of the Mac goes on with silence where this one has ended.
            const quiet = @min(room, m.left orelse m.owed);
            if (quiet == 0) break;
            @memset(into[n..][0 .. quiet * m.wide], 0);
            n += quiet * m.wide;
            if (m.left) |*l| l.* -= quiet else m.owed -= quiet;
            continue;
        }
        const there = m.have - m.used;
        if (m.skip > 0) {
            const gone = @min(m.skip, there);
            m.used += @intCast(gone);
            m.skip -= gone;
            continue;
        }
        const take: usize = @intCast(@min(room, there));
        for (0..take) |i| for (0..m.wide) |c| {
            const x = m.buffer[(m.used + i) * m.sides + @min(c, m.sides - 1)];
            // Loud masters go past full scale. The decoder of the Mac cuts them there.
            into[n + i * m.wide + c] = if (std.math.isFinite(x)) std.math.clamp(x, -1, 1) else 0;
        };
        m.used += take;
        n += take * m.wide;
        if (m.left) |*l| l.* -= take;
    }
    return into[0..n];
}

/// Fills the buffer with the next frame, or says that there is none.
fn decode(m: *Mp3) bool {
    while (m.rest.len > 0) switch (m.theNext()) {
        .need_more => break,
        .skipped => |n| {
            if (n == 0) break;
            const gone = m.rest[0..@min(n, m.rest.len)];
            m.rest = m.rest[gone.len..];
            // A frame that borrows from one that is not there, as at the start of a file
            // cut out of a longer one. It takes its time in silence.
            if (m.decoder.info() != null and !m.passed) {
                m.passed = true;
            } else if (lost(gone)) |h| {
                if (m.rate == 0) m.rate = @floatFromInt(h.sampleRate());
                m.have = h.samplesPerFrame();
                m.used = 0;
                m.sides = h.channels();
                @memset(m.buffer[0 .. m.have * m.sides], 0);
                return true;
            }
        },
        .frame => |f| {
            m.rest = m.rest[@min(f.consumed, m.rest.len)..];
            if (f.samples == 0 or f.channels == 0) continue;
            if (m.rate == 0) m.rate = @floatFromInt(f.sample_rate);
            m.have = f.samples;
            m.used = 0;
            m.sides = f.channels;
            return true;
        },
    };
    m.have = 0;
    m.used = 0;
    return false;
}

fn theNext(m: *Mp3) codec.Step {
    return m.decoder.next(m.rest, &m.buffer, .{ .end_of_input = true });
}
/// The frame that ends where the skipped bytes end, if they held one.
fn lost(gone: []const u8) ?codec.Header {
    var i: usize = 0;
    while (i + 4 <= gone.len) : (i += 1) {
        const h = codec.Header.parse(gone[i..][0..4].*) orelse continue;
        if (h.frameSize() == gone.len - i) return h;
    }
    return null;
}

const Trim = struct { delay: u32, frames: u64 };
/// The first frame, if it holds the tag of an encoder and no sound.
const Tag = struct {
    /// What it says about silence at both ends. The Mac only believes it if its checksum
    /// is right.
    trim: ?Trim,

    fn of(sound: []const u8) ?Tag {
        var i: usize = 0;
        const first = while (i + 4 <= sound.len) : (i += 1) {
            if (lead.Frame.read(sound[i..])) |f| break f;
        } else return null;
        const frame = sound[i..];
        var at: usize = 4 + first.side;
        if (!lead.has(frame, at, "Xing") and !lead.has(frame, at, "Info")) return null;
        const unsaid = Tag{ .trim = null };
        if (frame.len < at + 12) return unsaid;
        const flags = std.mem.readInt(u32, frame[at + 4 ..][0..4], .big);
        // Without the number of frames nobody knows where the padding begins.
        if (flags & 1 == 0) return unsaid;
        const count = std.mem.readInt(u32, frame[at + 8 ..][0..4], .big);
        at += 8;
        for ([_]usize{ 4, 4, 100, 4 }, 0..) |size, bit| {
            if (flags & (@as(u32, 1) << @intCast(bit)) != 0) at += size;
        }
        if (frame.len < at + 36) return unsaid;
        if (std.mem.readInt(u16, frame[at + 34 ..][0..2], .big) != lead.crc(frame[0 .. at + 34])) return unsaid;
        const delay = @as(u32, frame[at + 21]) << 4 | frame[at + 22] >> 4;
        const padding = @as(u32, frame[at + 22] & 15) << 8 | frame[at + 23];
        const all = @as(u64, count) * first.samples;
        if (all <= delay + padding) return unsaid;
        return .{ .trim = .{ .delay = delay, .frames = all - delay - padding } };
    }
};
