//! Presets of one device: those that somebody has kept, those that a plug-in brings
//! along, and the files that other programs and the makers of plug-ins have put where
//! Audio Units and VST3 plug-ins look for them.
const std = @import("std");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Module = @import("../rack/module.zig");
const Label = @import("../rack/label.zig");
const Plugin = Module.Plugin;
const Shelf = @import("../plug/shelf.zig");
const Alloc = std.mem.Allocator;
const Presets = @This();

const chain_ending = ".symbiosis-chain";
pub const ending = ".symbiosis-preset";
/// No more than so many are listed, and no file is larger.
const most = 4000;
const longest = 320 * 1024 * 1024;
/// How deep a maker's folders go.
const deepest = 4;

pub const Sort = enum { own, brought, file };
pub const Preset = struct {
    sort: Sort,
    name: []const u8,
    /// The file, or which one of those that the plug-in brings along.
    path: []const u8 = "",
    index: usize = 0,
    /// Native factory sounds travel in the app, independently of the user folder.
    embedded: ?struct { kind: Module.Kind, data: []const u8, chain: bool = false } = null,

    /// The browser prepends folder names and a legacy marker. KEEP should
    /// start with the file title when copying that preset to the new folder.
    pub fn title(p: *const Preset) []const u8 {
        if (p.sort == .own) {
            if (std.mem.findLast(u8, p.name, " / ")) |at| return p.name[at + 3 ..];
        }
        return p.name;
    }
};

fn factory(comptime kind: Module.Kind, comptime folder: []const u8, comptime names: []const []const u8) [names.len]Preset {
    var bank: [names.len]Preset = undefined;
    inline for (names, 0..) |name, i| bank[i] = .{
        .sort = .brought,
        .name = name,
        .embedded = .{ .kind = kind, .data = @embedFile("../fx/" ++ folder ++ "/Presets/" ++ name ++ ending) },
    };
    return bank;
}
const drum_kits = blk: {
    const names = [_][]const u8{ "Studio 94", "Circuit 16", "Hybrid 16", "Array 16", "Pocket 16", "Valve 16", "Sample 8", "Foundry 16", "Empty 128" };
    var bank: [names.len]Preset = undefined;
    for (names, 0..) |name, i| bank[i] = .{
        .sort = .brought,
        .name = name,
        .embedded = .{ .kind = .drums, .data = @embedFile("../drums/Kits/" ++ name ++ ending) },
    };
    break :blk bank;
};
const tide_relay = factory(.tide_relay80, "80s/TideRelay80", &.{
    "Detroit Dynamic", "Motor City Dub", "Tokyo Clock",           "Submerged Circuit",
    "Chrome Repeater", "Warehouse Echo", "Electric Transmission", "Broken Clock",
});
const fang_x = factory(.fang_x, "Pedals/Modern/FangX", &.{ "Iron Thorn", "Rift Valley", "Cold Ember", "Quartz Teeth" });
const cinder_x = factory(.cinder_x, "Pedals/Modern/CinderX", &.{ "Copper Crown", "Soft Collapse", "Violet Arc", "Glass Kiln" });
const spiral_d2 = factory(.spiral_d2, "Pedals/Modern/SpiralD2", &.{ "Polar Stair", "Bronze Wheel", "Echo Lace", "Ribbon Return", "Radio Tide", "Twin Lanterns" });
const velvet_sky80 = factory(.velvet_sky80, "80s/VelvetSky80", &.{ "Detroit Silk", "Electric Velvet", "Motor City Strings", "Static Cathedral", "Sub Safe", "Dream Machine" });
const arc_flange80 = factory(.arc_flange80, "80s/ArcFlange80", &.{ "Detroit Drainpipe", "Chrome Machine", "Motor City Stereo", "Neon Chorus" });
const boost701 = factory(.boost701, "Pedals/70s", &.{ "Violet Spark", "Hazel Chime" });
const fuzz702 = factory(.fuzz702, "Pedals/70s", &.{ "Ruby Gate", "Clara Glass" });
const fuzz703 = factory(.fuzz703, "Pedals/70s", &.{ "Iris Bloom", "Indigo Wall" });
const drive701 = factory(.drive701, "Pedals/70s", &.{ "Jasper Edge", "Pearl Clip" });
const vibe701 = factory(.vibe701, "Pedals/70s", &.{ "Lantern Drift", "Ember Spin" });
const chorus701 = factory(.chorus701, "Pedals/70s", &.{ "Harbor Glass", "Split Current" });
const fuzz701 = factory(.fuzz701, "Pedals/70s", &.{ "Velvet Pair", "Starved Stack", "Twin Clippers" });
const wah701 = factory(.wah701, "Pedals/70s", &.{ "Amber Bloom", "Brass Sweep", "Downstroke" });
const glass_nave = factory(.glass_nave80, "80s/Space80", &.{
    "Detroit Cathedral", "Ghost Room",        "Dub Chamber",  "Submerged Hall",    "Electric Temple",
    "Industrial Steel",  "Minor Ninth Space", "Neon Chamber", "Frozen Atmosphere", "Blue Glass",
});
const nonlinear = factory(.cut_bloom80, "80s/CutBloom80", &.{
    "Detroit Nonlinear", "Motor City Snare", "Reverse Factory", "Chrome Clap", "Subway Impact", "Small Hours", "Spatial Impact",
});
const canal_loop = factory(.canal_loop80, "80s/CutBloom80", &.{
    "Digital Dub", "Split Echo", "Endless Memory", "Time Collapse", "Locked Transmission",
});

arena: ?std.heap.ArenaAllocator = null,
/// The own ones come first, then those of the maker.
all: []const Preset = &.{},
/// The folder of all own ones. Without it there are none.
folder: []const u8 = "",
/// Where plug-ins have theirs, for this user and for everybody.
shared: [2][]const u8 = .{ "", "" },
/// The module that `all` is about, and what that is.
of: u32 = 0,
chain: bool = false,

pub fn deinit(x: *Presets) void {
    if (x.arena) |*a| a.deinit();
    x.* = .{ .folder = x.folder, .shared = x.shared, .chain = x.chain };
}
/// What the folder of a device is called.
fn folderOf(m: *const Module, buf: *[Label.room + 16]u8) []const u8 {
    return folderNamed(m, if (m.state == .plugin) m.title() else m.about.name, buf);
}
fn folderNamed(m: *const Module, title: []const u8, buf: *[Label.room + 16]u8) []const u8 {
    if (m.state != .plugin) return clean(title, buf);
    const e = m.state.plugin.entry orelse return clean(title, buf);
    var room: [Label.room]u8 = undefined;
    const name = clean(title, &room);
    // Two formats of the same plug-in do not understand each other.
    return std.fmt.bufPrint(buf, "{s} ({s})", .{ name, std.meta.activeTag(e.id).name() }) catch unreachable;
}
/// Native presets used the rack title. Self-hosted plug-ins used the title
/// in the host plus the format. Avoid guessing aliases for other vendors.
fn legacyTitle(m: *const Module) ?[]const u8 {
    if (m.state != .plugin) return Module.legacyName(m.kind);
    const e = m.state.plugin.entry orelse return null;
    const d = Shelf.byId(&e.id) orelse return null;
    return d.legacyName();
}
/// Without what a file cannot be called.
fn clean(name: []const u8, buf: []u8) []const u8 {
    var n: usize = 0;
    for (std.mem.trim(u8, name, " ")) |c| {
        if (n == buf.len) break;
        buf[n] = if (c == '/' or c == ':' or c < ' ' or c == '.' and n == 0) '-' else c;
        n += 1;
    }
    // No half letters.
    while (n > 0 and !std.unicode.utf8ValidateSlice(buf[0..n])) n -= 1;
    return buf[0..n];
}
fn hasBoard(kind: Module.Kind) bool {
    return switch (kind) {
        .board_split, .board_return, .tube_amp, .mic_cabinet, .arc_flange80, .wah701, .fuzz701, .fuzz702, .fuzz703, .vibe701, .chorus701, .drive701, .boost701, .fang_x, .cinder_x, .spiral_d2 => true,
        else => false,
    };
}
fn hasNeon(kind: Module.Kind) bool {
    return kind == .cinder_x or kind == .spiral_d2 or kind == .velvet_sky80;
}
/// Looks for all that there are.
pub fn read(x: *Presets, alloc: Alloc, io: ?std.Io, m: *const Module) !void {
    x.deinit();
    x.arena = .init(alloc);
    errdefer x.deinit();
    const a = x.arena.?.allocator();
    var list: std.ArrayList(Preset) = .empty;
    x.of = m.id;
    var buf: [Label.room + 16]u8 = undefined;
    const legacy = if (x.chain) null else legacyTitle(m);
    if (io) |i| if (x.folder.len > 0) {
        const folder = if (x.chain) "Chains" else folderOf(m, &buf);
        try scan(a, i, &list, .own, try std.fs.path.join(a, &.{ x.folder, folder }), "", if (x.chain) chain_ending else ending, 0);
        // Leave every existing file where it is. A new preset can use the
        // same title as an old one without overwriting it.
        if (legacy) |title| {
            var old: [Label.room + 16]u8 = undefined;
            const earlier = folderNamed(m, title, &old);
            if (!std.ascii.eqlIgnoreCase(earlier, folder))
                try scan(a, i, &list, .own, try std.fs.path.join(a, &.{ x.folder, earlier }), "Legacy / ", ending, 0);
        }
        if (!x.chain and m.kind == .drums) {
            try scan(a, i, &list, .own, try std.fs.path.join(a, &.{ x.folder, "Menagerie" }), "Legacy / ", ending, 0);
        }
        order(list.items);
    };
    if (x.chain and hasNeon(m.kind)) try list.append(a, .{
        .sort = .brought,
        .name = "Neon Current",
        .embedded = .{ .kind = m.kind, .chain = true, .data = @embedFile("../fx/Pedals/Modern/Neon Current.symbiosis-chain") },
    });
    if (x.chain and hasBoard(m.kind)) try list.append(a, .{
        .sort = .brought,
        .name = "Signal Garden",
        .embedded = .{ .kind = m.kind, .chain = true, .data = @embedFile("../fx/Pedals/Signal Garden.symbiosis-chain") },
    });
    if (!x.chain) switch (m.kind) {
        .drums => try list.appendSlice(a, &drum_kits),
        .glass_nave80 => try list.appendSlice(a, &glass_nave),
        .cut_bloom80 => try list.appendSlice(a, &nonlinear),
        .canal_loop80 => try list.appendSlice(a, &canal_loop),
        .tide_relay80 => try list.appendSlice(a, &tide_relay),
        .fang_x => try list.appendSlice(a, &fang_x),
        .cinder_x => try list.appendSlice(a, &cinder_x),
        .spiral_d2 => try list.appendSlice(a, &spiral_d2),
        .velvet_sky80 => try list.appendSlice(a, &velvet_sky80),
        .arc_flange80 => try list.appendSlice(a, &arc_flange80),
        .boost701 => try list.appendSlice(a, &boost701),
        .fuzz702 => try list.appendSlice(a, &fuzz702),
        .fuzz703 => try list.appendSlice(a, &fuzz703),
        .drive701 => try list.appendSlice(a, &drive701),
        .vibe701 => try list.appendSlice(a, &vibe701),
        .chorus701 => try list.appendSlice(a, &chorus701),
        .fuzz701 => try list.appendSlice(a, &fuzz701),
        .wah701 => try list.appendSlice(a, &wah701),
        else => {},
    };
    if (!x.chain and m.state == .plugin) {
        const p = m.state.plugin;
        const first = list.items.len;
        for (try p.programsWithIo(a, io), 0..) |l, i| {
            const name = std.mem.trim(u8, l.text(), " ");
            try list.append(a, .{ .sort = .brought, .name = if (name.len > 0) try a.dupe(u8, name) else try std.fmt.allocPrint(a, "Program {d}", .{i + 1}), .index = i });
            if (list.items.len - first == most) break;
        }
        const end: ?[]const u8 = switch (std.meta.activeTag((p.entry orelse return).id)) {
            .unit => ".aupreset",
            .vst3 => ".vstpreset",
            .clap, .pd => null,
        };
        if (io != null and end != null) for (x.shared) |root| if (root.len > 0) {
            const from = list.items.len;
            const title = p.entry.?.name.text();
            try makers(a, io.?, &list, root, title, end.?);
            if (legacy) |old| if (!alike(title, old)) {
                const path = try std.fs.path.join(a, &.{ root, Shelf.maker, old });
                try scan(a, io.?, &list, .file, path, "Legacy / ", end.?, 0);
            };
            order(list.items[from..]);
        };
    }
    x.all = list.items;
}
fn order(all: []Preset) void {
    std.mem.sort(Preset, all, {}, struct {
        fn before(_: void, p: Preset, q: Preset) bool {
            return std.ascii.lessThanIgnoreCase(p.name, q.name);
        }
    }.before);
}
/// Below a folder for each maker there is one for each plug-in. How exactly a maker is
/// called there is anybody's guess, so all of them are looked through.
fn makers(a: Alloc, io: std.Io, list: *std.ArrayList(Preset), root: []const u8, name: []const u8, end: []const u8) !void {
    var dir = std.Io.Dir.cwd().openDir(io, root, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var it = dir.iterate();
    while (it.next(io) catch null) |maker| {
        if (maker.kind != .directory or maker.name[0] == '.') continue;
        const path = try std.fs.path.join(a, &.{ root, maker.name });
        var inner = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch continue;
        defer inner.close(io);
        var k = inner.iterate();
        while (k.next(io) catch null) |e| if (e.kind == .directory and alike(e.name, name)) try scan(a, io, list, .file, try std.fs.path.join(a, &.{ path, e.name }), "", end, 0);
    }
}
/// Whether two names have the same letters and numbers.
fn alike(p: []const u8, q: []const u8) bool {
    var i: usize = 0;
    var k: usize = 0;
    var any = false;
    while (true) {
        while (i < p.len and !std.ascii.isAlphanumeric(p[i])) i += 1;
        while (k < q.len and !std.ascii.isAlphanumeric(q[k])) k += 1;
        if (i == p.len or k == q.len) return i == p.len and k == q.len and any;
        if (std.ascii.toLower(p[i]) != std.ascii.toLower(q[k])) return false;
        any = true;
        i += 1;
        k += 1;
    }
}
fn scan(a: Alloc, io: std.Io, list: *std.ArrayList(Preset), sort: Sort, path: []const u8, under: []const u8, end: []const u8, deep: usize) !void {
    var dir = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var it = dir.iterate();
    while (it.next(io) catch null) |e| {
        if (list.items.len >= most) return;
        if (e.name.len == 0 or e.name[0] == '.' or !std.unicode.utf8ValidateSlice(e.name)) continue;
        if (e.kind == .directory) {
            if (deep < deepest) try scan(a, io, list, sort, try std.fs.path.join(a, &.{ path, e.name }), try std.fmt.allocPrint(a, "{s}{s} / ", .{ under, e.name }), end, deep + 1);
            continue;
        }
        if (!std.ascii.endsWithIgnoreCase(e.name, end)) continue;
        try list.append(a, .{ .sort = sort, .name = try std.fmt.allocPrint(a, "{s}{s}", .{ under, e.name[0 .. e.name.len - end.len] }), .path = try std.fs.path.join(a, &.{ path, e.name }) });
    }
}
pub const Kept = enum { new, replaced, there };
/// Keeps a device as it is now. If there is a preset of that name, it only goes if
/// `over` says so.
pub fn save(x: *Presets, alloc: Alloc, io: std.Io, s: *const Session, m: *const Module, name: []const u8, over: bool) !Kept {
    if (x.folder.len == 0) return error.NoPlace;
    if (!x.chain and m.state == .plugin and m.state.plugin.core == null) return error.PluginMissing;
    var one: [Label.room + 16]u8 = undefined;
    var two: [Label.room]u8 = undefined;
    const title = clean(name, &two);
    if (title.len == 0) return error.NoName;
    const folder = try std.fs.path.join(alloc, &.{ x.folder, if (x.chain) "Chains" else folderOf(m, &one) });
    defer alloc.free(folder);
    const path = try std.mem.concat(alloc, u8, &.{ folder, "/", title, if (x.chain) chain_ending else ending });
    defer alloc.free(path);
    const dir = std.Io.Dir.cwd();
    try dir.createDirPath(io, folder);
    const there = if (dir.access(io, path, .{})) true else |_| false;
    if (there and !over) return .there;
    const text = if (x.chain) try Project.writeChain(alloc, s, m.id) else try Project.writePreset(alloc, s, m.id);
    if (text.len > longest) {
        alloc.free(text);
        return error.FileTooBig;
    }
    defer alloc.free(text);
    // A file is there as a whole or not at all.
    const half = try std.mem.concat(alloc, u8, &.{ path, ".part" });
    defer alloc.free(half);
    errdefer dir.deleteFile(io, half) catch {};
    try dir.writeFile(io, .{ .sub_path = half, .data = text });
    try dir.rename(half, dir, path, io);
    try x.read(alloc, io, m);
    return if (there) .replaced else .new;
}
/// A device becomes one of the presets, and tells which module it is now.
pub fn load(x: *Presets, alloc: Alloc, io: ?std.Io, s: *Session, id: u32, k: usize) !u32 {
    if (k >= x.all.len) return error.Gone;
    const p = &x.all[k];
    const m = s.patch.find(id) orelse return error.Gone;
    if (p.sort == .brought) {
        if (p.embedded) |sound| {
            if (x.chain != sound.chain or m.kind != sound.kind) return error.OtherDevice;
            if (x.of != id) return error.Gone;
            x.of = if (x.chain) try Project.takeChain(alloc, s, sound.data, p.name) else try Project.takePreset(alloc, s, id, sound.data);
            return x.of;
        }
        if (m.state != .plugin) return error.OtherDevice;
        try m.state.plugin.program(m, p.index);
        return id;
    }
    const text = std.Io.Dir.cwd().readFileAlloc(io orelse return error.Gone, p.path, alloc, .limited(longest)) catch |e| return if (e == error.OutOfMemory) e else error.Gone;
    defer alloc.free(text);
    if (p.sort == .own) {
        x.of = if (x.chain) try Project.takeChain(alloc, s, text, p.name) else try Project.takePreset(alloc, s, id, text);
        return x.of;
    }
    try m.state.plugin.open(m, text);
    return id;
}

test "the folder of a plug-in is found under any maker, however its name is written" {
    try std.testing.expect(alike("PPG Wave 2_V", "PPG Wave 2.V") and alike("ValhallaSupermassive", "Valhalla Supermassive"));
    try std.testing.expect(!alike("Attack", "Attack 2") and !alike("", "") and !alike("--", "."));
}

test "renamed instruments open mono legacy presets and keep eight-voice presets separately" {
    const io = std.testing.io;
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path: [std.fs.max_path_bytes]u8 = undefined;
    var browser = Presets{ .folder = path[0..try tmp.dir.realPath(io, &path)] };
    defer browser.deinit();
    const old = "SH-101/Bass" ++ ending;
    const preset =
        \\{"symbiosis_preset":1,"device":{"id":0,"kind":"sh101","row":0,"settings":[{"name":"TUNE","value":17}]}}
    ;
    try tmp.dir.createDirPath(io, "SH-101");
    try tmp.dir.writeFile(io, .{ .sub_path = old, .data = preset });
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try s.load(0, .{ .kind = .sh101 }, null);
    try std.testing.expect(m.setNamed("VOICES", 8));
    try std.testing.expectEqual(Kept.new, try browser.save(alloc, io, s, m, "Bass", false));
    try std.testing.expectEqual(2, browser.all.len);
    try std.testing.expectEqualStrings("Bass", browser.all[0].name);
    try std.testing.expectEqualStrings("Legacy / Bass", browser.all[1].name);
    try std.testing.expectEqualStrings("Bass", browser.all[1].title());
    const mono = s.patch.find(try browser.load(alloc, io, s, m.id, 1)).?;
    const tuning = for (mono.about.params, 0..) |p, i| {
        if (std.mem.eql(u8, p.name, "TUNE")) break i;
    } else return error.NoTune;
    const voices = mono.about.params.len - 1;
    try std.testing.expectEqualStrings("VOICES", mono.about.params[voices].name);
    try std.testing.expectEqual(17, mono.get(tuning));
    try std.testing.expectEqual(1, mono.get(voices));
    const poly = s.patch.find(try browser.load(alloc, io, s, mono.id, 0)).?;
    try std.testing.expectEqual(8, poly.get(voices));
    const intact = try tmp.dir.readFileAlloc(io, old, alloc, .limited(preset.len + 1));
    defer alloc.free(intact);
    try std.testing.expectEqualStrings(preset, intact);
}

test "renamed self-hosted plug-ins find the old preset folders by stable identity" {
    const io = std.testing.io;
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path: [std.fs.max_path_bytes]u8 = undefined;
    const folder = path[0..try tmp.dir.realPath(io, &path)];
    var browser = Presets{ .folder = folder, .shared = .{ folder, "" } };
    defer browser.deinit();
    try tmp.dir.createDirPath(io, "SH-101 (AU)");
    try tmp.dir.writeFile(io, .{ .sub_path = "SH-101 (AU)/Bass" ++ ending, .data = "" });
    try tmp.dir.createDirPath(io, "Symbiosis/SH-101");
    try tmp.dir.writeFile(io, .{ .sub_path = "Symbiosis/SH-101/Lead.aupreset", .data = "" });
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try s.put(.plugin, 0, 0);
    const code = Plugin.Unit.code;
    m.state.plugin.entry = .{
        .name = .from(Module.describe(.sh101).name),
        .id = .{ .unit = .{ .maker = code("Symb"), .type = code("aumu"), .subtype = code("Yl4j") } },
    };
    try browser.read(alloc, io, m);
    try std.testing.expectEqual(2, browser.all.len);
    try std.testing.expectEqualStrings("Legacy / Bass", browser.all[0].name);
    try std.testing.expectEqualStrings("Legacy / Lead", browser.all[1].name);
    m.state.plugin.entry.?.id.unit.maker = code("Test");
    try browser.read(alloc, io, m);
    try std.testing.expectEqual(0, browser.all.len);
}

test "Drum Station keeps a 48-control legacy kit alongside a new preset with the same name" {
    const io = std.testing.io;
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    var browser = Presets{ .folder = buf[0..try tmp.dir.realPath(io, &buf)] };
    defer browser.deinit();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = for (s.patch.modules.items) |module| {
        if (module.kind == .drums) break module;
    } else unreachable;
    m.set(0, 88);
    const written = try Project.writePreset(alloc, s, m.id);
    defer alloc.free(written);
    const Legacy = struct { symbiosis_preset: u32, device: Project.File.Entry };
    const parsed = try std.json.parseFromSlice(Legacy, alloc, written, .{});
    defer parsed.deinit();
    var kit = parsed.value;
    kit.device.settings = kit.device.settings[0..48];
    const text = try std.json.Stringify.valueAlloc(alloc, kit, .{});
    defer alloc.free(text);
    const old = "Menagerie/Live" ++ ending;
    try tmp.dir.createDirPath(io, "Menagerie");
    try tmp.dir.writeFile(io, .{ .sub_path = old, .data = text });
    m.set(0, 70);
    m.set(48, 1);
    try std.testing.expectEqual(Kept.new, try browser.save(alloc, io, s, m, "Live", false));
    try std.testing.expectEqual(2 + drum_kits.len, browser.all.len);
    try tmp.dir.access(io, "Drum Station/Live" ++ ending, .{});
    const k: usize = if (std.mem.eql(u8, browser.all[0].name, "Legacy / Live")) 0 else 1;
    try std.testing.expectEqualStrings("Legacy / Live", browser.all[k].name);
    const legacy = s.patch.find(try browser.load(alloc, io, s, m.id, k)).?;
    try std.testing.expectEqual(88, legacy.get(0));
    for (48..80) |i| try std.testing.expectEqual(0, legacy.get(i));
    const intact = try tmp.dir.readFileAlloc(io, old, alloc, .limited(text.len + 1));
    defer alloc.free(intact);
    try std.testing.expectEqualStrings(text, intact);
}

test "80s FX loads every factory sound offline on the intended rack device" {
    for ([_]Module.Kind{ .glass_nave80, .cut_bloom80, .canal_loop80, .tide_relay80, .fuzz701, .wah701, .arc_flange80, .boost701, .fuzz702, .fuzz703, .drive701, .vibe701, .chorus701, .fang_x, .cinder_x, .spiral_d2, .velvet_sky80 }, [_]usize{ 10, 7, 5, 8, 3, 3, 4, 2, 2, 2, 2, 2, 2, 4, 4, 6, 6 }) |kind, count| {
        try testFactory(kind, count);
    }
}
fn testFactory(kind: Module.Kind, count: usize) !void {
    const alloc = std.testing.allocator;
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var browser: Presets = .{};
    defer browser.deinit();
    var id = (try s.load(0, .{ .kind = kind }, null)).id;
    try browser.read(alloc, null, s.patch.find(id).?);
    try std.testing.expectEqual(count, browser.all.len);
    const other = try s.put(.horizon80, 0, 0);
    const second = try s.put(kind, 0, 0);
    try std.testing.expectError(error.OtherDevice, browser.load(alloc, null, s, other.id, 0));
    try std.testing.expectError(error.Gone, browser.load(alloc, null, s, second.id, 0));
    try std.testing.expectError(error.Gone, browser.load(alloc, null, s, id, browser.all.len));

    const Sound = struct { symbiosis_preset: u32, device: Project.File.Entry };
    for (browser.all, 0..) |p, i| {
        try std.testing.expectEqual(Sort.brought, p.sort);
        id = try browser.load(alloc, null, s, id, i);
        try std.testing.expectEqual(id, browser.of);
        const m = s.patch.find(id).?;
        try std.testing.expectEqual(kind, m.kind);
        // Even Frozen Atmosphere has to take in sound before HOLD can sustain it.
        if (m.settingIndex("HOLD")) |k| try std.testing.expectEqual(0, m.get(k));
        const parsed = try std.json.parseFromSlice(Sound, alloc, p.embedded.?.data, .{});
        defer parsed.deinit();
        const settings = parsed.value.device.settings;
        try std.testing.expectEqual(m.about.params.len, settings.len);
        for (settings, m.about.params, 0..) |knob, spec, j| {
            try std.testing.expectEqualStrings(spec.name, knob.name);
            try std.testing.expectEqual(knob.value, m.get(j));
        }
    }
    browser.chain = true;
    try browser.read(alloc, null, s.patch.find(id).?);
    try std.testing.expectEqual(@as(usize, @intFromBool(hasBoard(kind))) + @as(usize, @intFromBool(hasNeon(kind))), browser.all.len);
}

test "pedalboard factory chain travels offline with the amp and keeps both sends" {
    const T = std.testing;
    const s = try Session.create(T.allocator, 48000);
    defer s.destroy();
    const amp = try s.load(0, .{ .kind = .tube_amp }, null);
    var browser = Presets{ .chain = true };
    defer browser.deinit();
    try browser.read(T.allocator, null, amp);
    try T.expectEqual(1, browser.all.len);
    try T.expectEqualStrings("Signal Garden", browser.all[0].name);
    const before = s.strips.items.len;
    _ = try browser.load(T.allocator, null, s, amp.id, 0);
    try T.expectEqual(before + 1, s.strips.items.len);
    try T.expect(s.strips.items[before].sort() == .audio);
    var sends: usize = 0;
    var returns: usize = 0;
    for (s.patch.cables.items) |c| {
        if (s.patch.find(c.from).?.kind == .board_split) sends += 1;
        if (s.patch.find(c.to).?.kind == .board_return) returns += 1;
    }
    try T.expectEqual(2, sends);
    try T.expectEqual(2, returns);
    try T.expect(s.patch.find(amp.id) == amp);
}

test "pedalboard Neon Current adds the three stereo devices in order and leaves the original track intact" {
    const T = std.testing;
    const s = try Session.create(T.allocator, 48000);
    defer s.destroy();
    const members = [_]Module.Kind{ .cinder_x, .spiral_d2, .velvet_sky80 };
    for (members) |kind| {
        const m = try s.load(0, .{ .kind = kind }, null);
        var browser = Presets{ .chain = true };
        defer browser.deinit();
        try browser.read(T.allocator, null, m);
        try T.expectEqualStrings("Neon Current", browser.all[0].name);
        const i = s.strips.items.len;
        _ = try browser.load(T.allocator, null, s, m.id, 0);
        try T.expectEqual(i + 1, s.strips.items.len);
        try T.expect(s.strips.items[i].sort() == .audio);
        var room: [Session.longest]u32 = undefined;
        const chain = s.chain(i, &room);
        try T.expectEqual(members.len, chain.len);
        for (chain, members) |id, expected| try T.expectEqual(expected, s.patch.find(id).?.kind);
        try T.expectEqual(0, s.chainOf(m.id).?);
    }
}

test "Drum Station factory kits load offline with all synths, the analog variants or a clean board" {
    const Drum = @import("../rack/drum.zig");
    const drums = @import("drums");
    const t = std.testing;
    const s = try Session.create(t.allocator, 48000);
    defer s.destroy();
    var browser: Presets = .{};
    defer browser.deinit();
    var id = (try s.load(0, .{ .kind = .drums }, null)).id;
    try browser.read(t.allocator, null, s.patch.find(id).?);
    try t.expectEqual(drum_kits.len, browser.all.len);
    for (browser.all, [_]usize{ drums.titles.voices.len, 16, 16, 16, 16, 16, 8, 16, 0 }, 0..) |preset, count, i| {
        id = try browser.load(t.allocator, null, s, id, i);
        var present: std.EnumSet(drums.Kind) = .empty;
        for (0..Drum.pads) |j| {
            const child = s.patch.onPad(id, @intCast(j));
            try t.expectEqual(j < count, child != null);
            if (child) |m| present.insert(Module.synthOf(m.kind).?);
        }
        if (i == 0) for (drums.titles.voices) |voice| try t.expect(present.contains(voice.kind));
        if (i == 1) {
            const expected = [_][]const u8{
                "Analog Kick X2", "Rim",      "Analog Snare X2", "Clap",      "Maraca",    "Low tom", "Closed hat", "Mid tom",
                "Clave",          "High tom", "Open hat",        "Low conga", "Mid conga", "Crash",   "High conga", "Bell",
            };
            var short: [expected.len][]const u8 = undefined;
            for (expected, 0..) |label, j| {
                const sound = s.patch.onPad(id, @intCast(j)).?;
                var name: [48]u8 = undefined;
                try t.expectEqualStrings(label, Drum.padTitle(sound, &name));
                short[j] = Drum.padVariant(sound, true) orelse drums.short(Module.synthOf(sound.kind).?);
                try t.expect(short[j].len <= 8);
                for (short[0..j]) |other| try t.expect(!std.mem.eql(u8, other, short[j]));
            }
            const metal = s.patch.onPad(id, 10).?;
            metal.set(0, 2);
            try t.expectEqualStrings("Crash", Drum.padVariant(metal, true).?);
            metal.set(0, 1);
        }
        if (i == 2) {
            for ([_]u8{ 6, 8, 10 }) |pad| {
                const m = s.patch.onPad(id, pad).?;
                try t.expect(m.kind == .pulse_hat);
                try t.expectEqual(1, s.patch.find(id).?.nearest(Drum.control(Drum.choke, pad)));
            }
        }
        if (i == 6) try t.expect(present.count() == 1 and present.contains(.wolf16));
        if (count == 0) continue;
        var buf: [120]u8 = undefined;
        const path = try std.fmt.bufPrint(&buf, "Instruments/Drums/{s}.symbiosis", .{preset.name});
        const project = try Project.load(t.io, t.allocator, 44100, path);
        defer project.destroy();
        const kit = for (project.patch.modules.items) |m| {
            if (m.kind == .drums) break m;
        } else return error.MissingKit;
        try t.expectEqual(@as(usize, 0), project.slot().?.clip.notes().len);
        for (0..count) |pad| {
            const n: u8 = @intCast(pad);
            try t.expectEqual(s.patch.onPad(id, n).?.kind, project.patch.onPad(kit.id, n).?.kind);
        }
    }
}

test "Drum Station Hybrid Patch gives every drum a unique key and a wired mixer slot" {
    const t = std.testing;
    const project = try Project.load(t.io, t.allocator, 48000, "Instruments/Drums/Hybrid Patch.symbiosis");
    defer project.destroy();
    const patch = &project.patch;
    try t.expectEqual(38, patch.cables.items.len);
    for (0..16) |i| {
        const voice = patch.find(@intCast(10 + i)).?;
        const bus = patch.find(@intCast(30 + i / 4)).?;
        try t.expect(Module.synthOf(voice.kind) != null and voice.parent == 0);
        try t.expectEqual(@as(i32, @intCast(36 + i)), voice.nearest(voice.params.len - 1));
        try t.expect(bus.kind == .tributary);
        var notes = false;
        var hit = false;
        var mix = false;
        for (patch.cables.items) |c| {
            try t.expect(!c.muted);
            if (c.to == voice.id and c.input == 0 and c.output == 4 and c.from == 2) notes = true;
            if (c.from == voice.id and c.to == bus.id and c.input == i % 4) hit = true;
            if (c.from == bus.id and c.to == 3 and c.input == 0) mix = true;
        }
        try t.expect(notes and hit and mix);
    }
}

test "Kit Rack Hybrid 16 reaches the master once through each of four patched buses" {
    const t = std.testing;
    const Drum = @import("../rack/drum.zig");
    const sig = @import("../rack/signal.zig");
    for ([_]u8{ 0, 2, 5, 6 }, 1..) |pad, port| {
        const s = try Project.load(t.io, t.allocator, 48000, "Instruments/Drums/Hybrid 16.symbiosis");
        defer s.destroy();
        const plan = try s.patch.compile();
        defer plan.destroy();
        const kit = s.patch.find(4).?;
        try t.expectEqual(@as(i32, @intCast(port)), kit.nearest(Drum.bus(pad)));
        Drum.audition(kit, pad);
        var audio: [sig.block]sig.Pair = undefined;
        var master: f32 = 0;
        var heard: f32 = 0;
        for (0..20) |_| {
            plan.run(&.{ .rate = 48000, .tempo = 120, .position = 0, .increment = 0, .jump = false, .playing = false, .frames = audio.len }, &audio);
            for (audio) |pair| master = @max(master, @abs(pair[0]));
            for (kit.out, 0..) |*out, i| {
                for (out.audio.data[0]) |pair| {
                    if (i == port) heard = @max(heard, @abs(pair[0])) else try t.expect(pair[0] == 0 and pair[1] == 0);
                }
            }
        }
        try t.expect(heard > 0.00001 and master > 0.00001);
    }
}
