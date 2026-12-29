//! Ordered Core Audio sources. Channel numbers in a project refer to this
//! order, never the order in which macOS enumerated devices today.
const std = @import("std");
const Hardware = @import("hardware.zig");
const Aggregate = @import("aggregate.zig");
const Label = @import("../rack/label.zig");
const Inlet = @import("../rack/inlet.zig");
const Project = @import("project.zig");
const Device = Hardware.Device;
pub const max = Aggregate.max_members;
const Self = @This();

pub const Member = struct {
    uid: Hardware.Uid = .{},
    name: Label = .{},
    width: u16 = 0,
    reference: u16 = 1,
    delay: u16 = 0,
    // Local channels to make into tracks. The whole device always occupies
    // its full span of input numbers, including any unused digital channels.
    first: u16 = 1,
    tracks: u16 = 0,

    pub fn find(m: *const Member, devices: []const Device) ?*const Device {
        var match: ?*const Device = null;
        for (devices) |*d| if (d.uid.is(&m.uid)) {
            if (match != null) return null;
            match = d;
        };
        return match;
    }
    pub fn model(m: *const Member) Model {
        return recognize(m.name.text());
    }
};
name: Label = .{},
count: usize = 0,
members: [max]Member = @splat(.{}),
rate: u32 = 0,
external: bool = false,

pub fn width(g: *const Self) u16 {
    return g.offset(g.count);
}
pub fn offset(g: *const Self, at: usize) u16 {
    var n: u16 = 0;
    for (g.members[0..at]) |*m| n += m.width;
    return n;
}
pub fn tracks(g: *const Self) usize {
    var n: usize = 0;
    for (g.members[0..g.count]) |*m| n += m.tracks;
    return n;
}
pub fn index(g: *const Self, uid: *const Hardware.Uid) ?usize {
    for (g.members[0..g.count], 0..) |*m, i| if (m.uid.is(uid)) return i;
    return null;
}
pub fn clearDelays(g: *Self) void {
    for (g.members[0..g.count]) |*m| m.delay = 0;
}
pub fn append(g: *Self, d: *const Device) !void {
    if (g.count >= max) return error.TooManyDevices;
    if (!Aggregate.accepts(d) or d.rate < 8000 or d.rate > 384000 or @round(d.rate) != d.rate) return error.InvalidMember;
    if (g.index(&d.uid) != null) return error.DuplicateMember;
    if (d.ins > Inlet.channels - g.width()) return error.TooManyChannels;
    const rate: u32 = @intFromFloat(d.rate);
    if (g.count > 0 and g.rate != rate) return error.RateMismatch;
    g.rate = rate;
    var m = Member{ .uid = d.uid, .name = d.name, .width = @intCast(d.ins) };
    m.tracks = @min(m.model().initial, m.width);
    g.members[g.count] = m;
    g.count += 1;
    g.clearDelays();
}
pub fn remove(g: *Self, at: usize) void {
    if (at >= g.count) return;
    g.count -= 1;
    for (at..g.count) |i| g.members[i] = g.members[i + 1];
    g.members[g.count] = .{};
    if (g.count < 2) g.external = false;
    if (g.count == 0) g.rate = 0;
    g.clearDelays();
}
pub fn sameLayout(g: *const Self, other: *const Self) bool {
    if (g.count != other.count or g.external != other.external or g.rate != other.rate) return false;
    for (g.members[0..g.count], other.members[0..other.count]) |*a, *b|
        if (a.width != b.width or !a.uid.is(&b.uid)) return false;
    return true;
}
pub fn resolve(g: *const Self, devices: []const Device, dst: *[max]Device) ![]const Device {
    if (g.count == 0) return error.NoSources;
    for (g.members[0..g.count], 0..) |*m, i| {
        const d = m.find(devices) orelse return error.MissingMember;
        if (!Aggregate.accepts(d)) return error.InvalidMember;
        if (d.rate != @as(f64, @floatFromInt(g.rate))) return error.RateMismatch;
        if (d.ins != m.width) return error.ChannelCountChanged;
        dst[i] = d.*;
    }
    if (g.count > 1) _ = try Aggregate.validate(dst[0..g.count]);
    return dst[0..g.count];
}
pub fn configure(g: *const Self, inlet: *Inlet) !void {
    var widths: [max]u16 = undefined;
    var delays: [max]u16 = undefined;
    for (g.members[0..g.count], 0..) |*m, i| {
        widths[i] = m.width;
        delays[i] = m.delay;
    }
    try inlet.alignment.configure(widths[0..g.count], delays[0..g.count]);
}

// Names assist with the initial track selection. They never stand in for
// device identity, loopback routing, driver support or channel availability.
pub const Model = struct { tag: []const u8, initial: u16 = 8, hint: []const u8 };
pub fn recognize(name: []const u8) Model {
    var buf: [Label.room]u8 = undefined;
    var n: usize = 0;
    for (name) |ch| if (std.ascii.isAlphanumeric(ch) and n < buf.len) {
        buf[n] = std.ascii.toLower(ch);
        n += 1;
    };
    const s = buf[0..n];
    // The same Scarlett name spans several USB layouts. A channel count or
    // a driver suffix such as "USB" cannot identify the generation.
    const legacy = "Analog 1-8   /   S/PDIF 9-10   /   ADAT from 11 at 44.1 or 48 kHz";
    if (std.mem.find(u8, s, "scarlett") != null or std.mem.startsWith(u8, s, "18i") or std.mem.startsWith(u8, s, "16i16")) {
        if (std.mem.find(u8, s, "16i16") != null) return .{ .tag = "16i16", .initial = 6, .hint = "Analog 1-6   /   Loopback 7-8   /   S/PDIF 9-10   /   ADAT from 11" };
        if (std.mem.find(u8, s, "18i16") != null) return .{ .tag = "18i16", .hint = "Analog 1-8   /   Loopback 9-10   /   S/PDIF 11-12   /   ADAT from 13" };
        if (std.mem.find(u8, s, "18i6") != null) return .{ .tag = "18i6", .hint = legacy };
        const twenty = std.mem.find(u8, s, "18i20") != null;
        if (twenty or std.mem.find(u8, s, "18i8") != null) {
            const analog = "Analog 1-8. Check generation and digital mode for loopback and ADAT.";
            const gen: usize = outer: for ([_][3][]const u8{
                .{ "2ndgen", "gen2", "generation2" },
                .{ "3rdgen", "gen3", "generation3" },
                .{ "4thgen", "gen4", "generation4" },
            }, 2..) |aliases, i| {
                for (aliases) |key| if (std.mem.find(u8, s, key) != null) break :outer i;
            } else 0;
            return .{ .tag = if (twenty) "18i20" else "18i8", .hint = switch (gen) {
                2 => legacy,
                3 => if (twenty) "Gen 3 at 48 kHz   /   Analog 1-8   /   Loopback 9-10   /   S/PDIF 11-12" else "Gen 3 at 48 kHz   /   Analog 1-8   /   S/PDIF 9-10   /   Loopback 11-12",
                4 => if (twenty) "Gen 4   /   Analog 1-8   /   Loopback 9-10   /   Dual ADAT starts at 11" else analog,
                else => analog,
            } };
        }
    }
    // M-series drivers may publish just "M2", "M4" or "M6". Match the
    // complete name so other hardware with a similar suffix stays generic.
    const m = if (std.mem.startsWith(u8, s, "motu")) s[4..] else s;
    if (m.len == 2 and m[0] == 'm' and (m[1] == '2' or m[1] == '4' or m[1] == '6'))
        return .{ .tag = "MOTU M Series", .initial = m[1] - '0', .hint = "Start with the analog inputs. Check the MOTU driver for extra loopback channels." };
    const totalmix = "TotalMix FX Loopback replaces the matching hardware input in the DAW.";
    const studio = "Analog 1-8   /   Set direct monitor mixes in Universal Control.";
    const main = "Use MULTI INPUT. Channels 23/24 carry the stereo main mix.";
    const hr = "Check the loopback mix in the TASCAM Settings Panel before monitoring.";
    const models = [_]struct { []const u8, Model }{
        .{ "scarlett", .{ .tag = "Scarlett", .initial = 2, .hint = "Check the input order and loopback pair for your Scarlett generation." } },
        .{ "wing", .{ .tag = "WING", .initial = 24, .hint = "Check the WING USB patch. Each USB output becomes one DAW input." } },
        .{ "model2400", .{ .tag = "Model 2400", .initial = 22, .hint = main } },
        .{ "model24", .{ .tag = "Model 24", .initial = 22, .hint = main } },
        .{ "model16", .{ .tag = "Model 16", .initial = 14, .hint = "Use MULTI INPUT. Channels 15/16 carry the stereo main mix." } },
        .{ "model12", .{ .tag = "Model 12", .initial = 10, .hint = "Use MULTI INPUT. Channels 11/12 carry the stereo main mix." } },
        .{ "us16x08", .{ .tag = "US-16x08", .initial = 16, .hint = "Mic 1-8   /   Line 9-16   /   Set 9 and 10 to LINE for synths or INST for guitars." } },
        .{ "us4x4hr", .{ .tag = "US-4x4HR", .initial = 4, .hint = hr } },
        .{ "us2x2hr", .{ .tag = "US-2x2HR", .initial = 2, .hint = hr } },
        .{ "tascam", .{ .tag = "TASCAM", .hint = "Check the USB mode and input assignments on this TASCAM model." } },
        .{ "umc1820", .{ .tag = "UMC1820", .hint = "ADAT mode at 48 kHz   /   Analog 1-8   /   S/PDIF 9-10   /   ADAT 11-18" } },
        .{ "umc404", .{ .tag = "UMC404", .initial = 4, .hint = "Analog 1-4. Check the direct monitor mix before enabling DAW monitoring." } },
        .{ "umc", .{ .tag = "UMC", .initial = 2, .hint = "Check the direct monitor control to avoid doubling the DAW mix." } },
        .{ "xr18", .{ .tag = "XR18", .initial = 16, .hint = "Check the USB sends in X AIR Edit. Make sure each input reaches the intended track." } },
        .{ "behringer", .{ .tag = "Behringer", .hint = "Check USB sends and monitor routing on the device." } },
        .{ "apollo", .{ .tag = "Apollo", .hint = "Check Console I/O Matrix. Virtual and monitor channels may contain playback." } },
        .{ "uad", .{ .tag = "UAD", .hint = "Verify the Core Audio input order in UAD Console." } },
        .{ "universalaudio", .{ .tag = "UA", .initial = 2, .hint = "Check the interface's input map and direct monitoring." } },
        .{ "fireface", .{ .tag = "Fireface", .hint = totalmix } },
        .{ "babyface", .{ .tag = "Babyface", .initial = 2, .hint = totalmix } },
        .{ "digiface", .{ .tag = "Digiface", .hint = "Check digital input sync and routing in the RME settings." } },
        .{ "madiface", .{ .tag = "MADIface", .hint = "Check the MADI channel count, clock source and input routing." } },
        .{ "rme", .{ .tag = "RME", .hint = "Check routing and clock sync in the RME settings." } },
        .{ "studio1824", .{ .tag = "Studio 1824", .hint = studio } },
        .{ "studio1810", .{ .tag = "Studio 1810", .hint = studio } },
        .{ "studio24c", .{ .tag = "Studio 24c", .initial = 2, .hint = "Use the MIX knob to balance the direct inputs and computer playback." } },
        .{ "studiolive", .{ .tag = "StudioLive", .hint = "Check the USB send patch on the console." } },
        .{ "presonus", .{ .tag = "PreSonus", .hint = "Check input routing and direct monitoring in Universal Control." } },
        .{ "ultralitemk5", .{ .tag = "UltraLite-mk5", .hint = "Check the source of Loopback 1-2 in CueMix 5 before recording." } },
        .{ "ultralite", .{ .tag = "UltraLite", .hint = "Check the MOTU input routing, optical mode and direct monitoring." } },
        .{ "motu", .{ .tag = "MOTU", .hint = "Check USB sends and loopback channels in the interface mixer." } },
    };
    for (models) |entry| if (std.mem.find(u8, s, entry[0]) != null) {
        if (std.mem.eql(u8, entry[0], "wing") and !std.mem.startsWith(u8, s, "wing") and std.mem.find(u8, s, "behringerwing") == null) continue;
        // "Quad", "Performer" and "Drum Computer" contain short brand
        // identifiers once spaces are removed. Check word starts instead.
        if (entry[0].len == 3) {
            var words = std.mem.tokenizeAny(u8, name, " /()-_.");
            while (words.next()) |word| {
                if (std.ascii.startsWithIgnoreCase(word, entry[0])) break;
            } else continue;
        }
        return entry[1];
    };
    return .{ .tag = "Audio", .initial = 2, .hint = "Use the channel order reported by the driver. Check for loopback inputs." };
}

// The JSON form owns no memory. Convert to fixed-size data while parsing.
pub const File = struct {
    name: []const u8,
    rate: u32,
    external: bool,
    devices: [max]?Entry,
    const Entry = struct {
        uid: []const u8,
        name: []const u8,
        width: u16,
        reference: u16,
        delay: u16,
        first: u16,
        tracks: u16,
    };
    pub fn restore(f: *const File) !Self {
        if (f.rate < 8000 or f.rate > 384000 or f.name.len > Label.room) return error.InvalidPreset;
        var g = Self{ .name = .from(f.name), .rate = f.rate, .external = f.external };
        for (f.devices, 0..) |slot, i| if (slot) |v| {
            const uid = Hardware.Uid.from(v.uid);
            if (g.count != i or uid.len == 0 or std.mem.findScalar(u8, v.uid, 0) != null or g.index(&uid) != null or
                v.width == 0 or v.width > Inlet.channels - g.width() or v.reference == 0 or v.reference > v.width or
                v.delay > Inlet.Alignment.max_delay or v.first == 0 or v.first > v.width or v.tracks > v.width - v.first + 1) return error.InvalidPreset;
            g.members[i] = .{ .uid = uid, .name = .from(v.name), .width = v.width, .reference = v.reference, .delay = v.delay, .first = v.first, .tracks = v.tracks };
            g.count += 1;
        };
        if (g.count == 0 or (g.count == 1 and (g.external or g.members[0].delay > 0))) return error.InvalidPreset;
        return g;
    }
};
pub fn file(g: *const Self) File {
    var out = File{ .name = g.name.text(), .rate = g.rate, .external = g.external, .devices = @splat(null) };
    for (g.members[0..g.count], 0..) |*m, i| out.devices[i] = .{
        .uid = m.uid.text(),
        .name = m.name.text(),
        .width = m.width,
        .reference = m.reference,
        .delay = m.delay,
        .first = m.first,
        .tracks = m.tracks,
    };
    return out;
}

pub const Book = struct {
    pub const slots = 12;
    saved: [slots]?Self = @splat(null),
    const Data = struct { version: u8 = 1, presets: [slots]?File };
    fn location(buf: []u8, audio: []const u8) ![]const u8 {
        if (audio.len == 0) return error.NoSettings;
        return std.fmt.bufPrint(buf, "{s}.inputs", .{audio});
    }
    pub fn load(b: *Book, io: std.Io, alloc: std.mem.Allocator, audio: []const u8) !void {
        var path: [4096]u8 = undefined;
        const raw = std.Io.Dir.cwd().readFileAlloc(io, try location(&path, audio), alloc, .limited(1 << 19)) catch |e| switch (e) {
            error.FileNotFound => return,
            else => return e,
        };
        defer alloc.free(raw);
        const parsed = try std.json.parseFromSlice(Data, alloc, raw, .{});
        defer parsed.deinit();
        if (parsed.value.version != 1) return error.InvalidPreset;
        for (&parsed.value.presets, 0..) |*slot, i| b.saved[i] = if (slot.*) |*p| try p.restore() else null;
    }
    pub fn save(b: *const Book, io: std.Io, alloc: std.mem.Allocator, audio: []const u8) !void {
        var path: [4096]u8 = undefined;
        const dst = try location(&path, audio);
        var data = Data{ .presets = @splat(null) };
        for (&b.saved, 0..) |*entry, i| if (entry.*) |*g| {
            data.presets[i] = g.file();
        };
        const raw = try std.json.Stringify.valueAlloc(alloc, data, .{ .whitespace = .indent_1 });
        defer alloc.free(raw);
        if (std.fs.path.dirname(dst)) |folder| try std.Io.Dir.cwd().createDirPath(io, folder);
        try Project.save(io, alloc, dst, raw);
    }
};

test "input group recognizes interface generations, excludes mix pairs and avoids partial names" {
    const cases = [_]struct { []const u8, []const u8, u16, []const u8 }{
        .{ "Focusrite Scarlett 16i16 4th Gen", "16i16", 6, "Loopback 7-8" },
        .{ "Scarlett 18i16 USB", "18i16", 8, "Loopback 9-10" },
        .{ "18i6", "18i6", 8, "ADAT from 11" },
        .{ "Scarlett 18i8 (3rd Gen)", "18i8", 8, "Loopback 11-12" },
        .{ "Scarlett 18i20 Gen 2", "18i20", 8, "S/PDIF 9-10" },
        .{ "Scarlett 18i20 Generation 3", "18i20", 8, "Loopback 9-10" },
        .{ "SCARLETT 18I20 4TH GEN", "18i20", 8, "Dual ADAT" },
        .{ "Scarlett 18i20 USB", "18i20", 8, "Check generation" },
        .{ "TASCAM Model 2400", "Model 2400", 22, "23/24" },
        .{ "Model24", "Model 24", 22, "23/24" },
        .{ "Model-16", "Model 16", 14, "15/16" },
        .{ "Model 12", "Model 12", 10, "11/12" },
        .{ "US-16x08", "US-16x08", 16, "Line 9-16" },
        .{ "BEHRINGER WING RACK", "WING", 24, "USB" },
        .{ "U-PHORIA UMC1820", "UMC1820", 8, "ADAT 11-18" },
        .{ "Behringer UMC204HD", "UMC", 2, "direct monitor" },
        .{ "Apollo x8", "Apollo", 8, "I/O Matrix" },
        .{ "Babyface Pro FS", "Babyface", 2, "Loopback" },
        .{ "Studio 1824c", "Studio 1824", 8, "Universal Control" },
        .{ "PreSonus StudioLive 32", "StudioLive", 8, "USB send" },
        .{ "UltraLite-mk5", "UltraLite-mk5", 8, "CueMix 5" },
        .{ "MOTU M4", "MOTU M Series", 4, "loopback" },
        .{ "M6", "MOTU M Series", 6, "loopback" },
        .{ "Quad Performer Swing Drum Computer", "Audio", 2, "driver" },
    };
    for (cases) |row| {
        const model = recognize(row[0]);
        try std.testing.expectEqualStrings(row[1], model.tag);
        try std.testing.expectEqual(row[2], model.initial);
        try std.testing.expect(std.mem.find(u8, model.hint, row[3]) != null);
        try std.testing.expect(model.tag.len <= 14 and model.hint.len <= 90);
        for (model.hint) |ch| try std.testing.expect(std.ascii.isPrint(ch));
    }
}

test "merged inputs reject stale channels and invalid preset data before applying delays" {
    const t = std.testing;
    var a = Device{ .id = 1, .uid = .from("a"), .name = .from("Tascam Model 24"), .ins = 24, .rate = 48000 };
    var b = Device{ .id = 2, .uid = .from("b"), .name = .from("Scarlett 18i20"), .ins = 20, .rate = 48000 };
    var g = Self{ .name = .from("Two inputs") };
    try g.append(&a);
    try g.append(&b);
    g.members[0].delay = 18;
    var room: [max]Device = undefined;
    a.id = 99;
    const back = try g.resolve(&.{ b, a }, &room);
    try t.expectEqual(99, back[0].id);
    b.ins = 12;
    try t.expectError(error.ChannelCountChanged, g.resolve(&.{ a, b }, &room));
    b.rate = 44100;
    try t.expectError(error.RateMismatch, g.resolve(&.{ a, b }, &room));
    try t.expectError(error.MissingMember, g.resolve(&.{ a, a }, &room));
    var f = g.file();
    f.devices[0].?.delay = 2049;
    try t.expectError(error.InvalidPreset, f.restore());
    f = g.file();
    f.devices[1].?.tracks = 21;
    try t.expectError(error.InvalidPreset, f.restore());
    f = g.file();
    f.devices[1].?.uid = f.devices[0].?.uid;
    try t.expectError(error.InvalidPreset, f.restore());
    f = g.file();
    f.devices[0] = null;
    try t.expectError(error.InvalidPreset, f.restore());
    g.remove(1);
    try t.expectEqual(0, g.members[0].delay);
}
