//! Instruments that others have made, in the two open formats for them: SFZ, a text beside
//! its sounds, and the multisample format of Bitwig and PreSonus, one file with everything
//! in it. Both become a map for the sampling keyboard, and a map can be written as either.
//! The maker of an instrument knows best, so nothing is tuned, trimmed or looped here.
//! Written from the public descriptions of the formats. Main thread only.
const std = @import("std");
const Map = @import("../rack/sample_map.zig");
const Sound = @import("sound.zig");
const Plain = @import("reader.zig");
const Archive = @import("dawproject/archive.zig");
const Xml = @import("dawproject/xml.zig");
const Own = Map.Own;
const Zone = Map.Zone;
const Text = []const u8;

pub const kinds = [_]Text{ "sfz", "multisample" };
pub fn isInstrument(path: Text) bool {
    const end = std.fs.path.extension(path);
    if (end.len < 2) return false;
    for (kinds) |k| if (std.ascii.eqlIgnoreCase(end[1..], k)) return true;
    return false;
}

/// A knob that the file asks for, by its name.
pub const Setting = struct { name: Text, value: i32 };
pub const Found = struct {
    map: *Map,
    settings: [16]Setting = undefined,
    count: usize = 0,
    /// What has no place here: sounds for the end of a key, other ways to play that a key
    /// would switch to, files that were not there, and strengths beyond what there is room for.
    releases: usize = 0,
    others: usize = 0,
    missing: usize = 0,
    strengths: usize = 0,
    cut: bool = false,

    fn set(f: *Found, name: Text, value: f64) void {
        if (f.count == f.settings.len or !std.math.isFinite(value)) return;
        f.settings[f.count] = .{ .name = name, .value = @intFromFloat(@round(std.math.clamp(value, -1e6, 1e6))) };
        f.count += 1;
    }
    /// One line for whoever has opened it.
    pub fn tell(f: *const Found, buf: []u8) Text {
        var w = std.Io.Writer.fixed(buf);
        w.print("{d} sounds on the keys.", .{f.map.zones.len}) catch {};
        if (f.releases > 0) w.print(" Left out: {d} for the end of a key.", .{f.releases}) catch {};
        if (f.others > 0) w.print(" {d} for other ways to play.", .{f.others}) catch {};
        if (f.strengths > 0) w.print(" {d} strengths, for it was too large.", .{f.strengths}) catch {};
        if (f.missing > 0) w.print(" {d} files are missing.", .{f.missing}) catch {};
        if (f.cut) w.print(" Sounds longer than 30 s were cut.", .{}) catch {};
        return w.buffered();
    }
};
/// Frames of one side that an instrument may have in memory, two bytes each.
const budget = 120_000_000;

pub fn read(io: std.Io, alloc: std.mem.Allocator, path: Text) !Found {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    if (std.ascii.eqlIgnoreCase(std.fs.path.extension(path), ".sfz")) return sfz(io, alloc, arena.allocator(), path);
    return multisample(io, alloc, arena.allocator(), path);
}

// SFZ ---------------------------------------------------------------------------------

const Opcode = struct { name: Text, value: Text };
/// What was said at each level. The inner ones win.
const Level = enum { global, master, group, region };
const Parser = struct {
    io: std.Io,
    a: std.mem.Allocator,
    folder: Text,
    /// Replaced wherever they stand from there on.
    words: std.ArrayList(Opcode) = .empty,
    levels: [4]std.ArrayList(Opcode) = @splat(.empty),
    header: enum { control, global, master, group, region, other } = .other,
    regions: std.ArrayList(Region) = .empty,
    place: Text = "",
    notes: i32 = 0,
    octaves: i32 = 0,
    /// Where each control stands that the file sets.
    controls: [128]i32 = @splat(0),
    size: usize = 0,
    comment: bool = false,

    /// The opcodes of a region, and where its sound would be if it names one.
    const Region = struct { all: []const Opcode, place: Text, shift: i32 };
    const most_regions = 8192;

    fn file(p: *Parser, name: Text, deep: usize) anyerror!void {
        if (deep > 12) return error.BadInstrument;
        const path = try p.pathOf(name);
        const text = std.Io.Dir.cwd().readFileAlloc(p.io, path, p.a, .limited(8 << 20)) catch |e| switch (e) {
            error.OutOfMemory => return e,
            else => return if (deep == 0) e else error.BadInstrument,
        };
        p.size += text.len;
        // A file that takes in itself over and over would never end.
        if (p.size > 32 << 20) return error.BadInstrument;
        // A zero ends a line too, whatever somebody has saved.
        var lines = std.mem.splitAny(u8, text, "\n\r\x00");
        while (lines.next()) |raw| {
            const clean = try p.bare(raw);
            if (std.mem.startsWith(u8, clean, "#define")) {
                var parts = std.mem.tokenizeAny(u8, clean["#define".len..], " \t");
                const word = parts.next() orelse continue;
                if (word[0] != '$' or word.len < 2) continue;
                try p.define(word, parts.next() orelse "");
            } else if (std.mem.startsWith(u8, clean, "#include")) {
                const from = std.mem.findScalar(u8, clean, '"') orelse continue;
                const to = std.mem.findScalarPos(u8, clean, from + 1, '"') orelse continue;
                try p.file(try p.filled(clean[from + 1 .. to]), deep + 1);
            } else if (clean.len > 0) try p.line(try p.filled(clean));
        }
    }
    fn pathOf(p: *Parser, name: Text) !Text {
        const real = try p.a.dupe(u8, name);
        std.mem.replaceScalar(u8, real, '\\', '/');
        return std.fs.path.join(p.a, &.{ p.folder, real });
    }
    /// Without what is only meant for people.
    fn bare(p: *Parser, raw: Text) !Text {
        var out: std.ArrayList(u8) = .empty;
        var i: usize = 0;
        while (i < raw.len) {
            const two = raw[i..@min(raw.len, i + 2)];
            if (p.comment) {
                if (std.mem.eql(u8, two, "*/")) {
                    p.comment = false;
                    i += 1;
                }
            } else if (std.mem.eql(u8, two, "/*")) {
                p.comment = true;
                i += 1;
            } else if (std.mem.eql(u8, two, "//")) break else try out.append(p.a, raw[i]);
            i += 1;
        }
        return std.mem.trim(u8, out.items, " \t\xef\xbb\xbf");
    }
    fn define(p: *Parser, word: Text, value: Text) !void {
        for (p.words.items) |*w| if (std.mem.eql(u8, w.name, word)) {
            w.value = value;
            return;
        };
        if (p.words.items.len == 4096) return error.BadInstrument;
        try p.words.append(p.a, .{ .name = word, .value = value });
    }
    /// With the words in it replaced, the longest first: $OFFSET is not $OFF and SET.
    fn filled(p: *Parser, text: Text) !Text {
        if (std.mem.findScalar(u8, text, '$') == null) return text;
        var out: std.ArrayList(u8) = .empty;
        var i: usize = 0;
        while (i < text.len) {
            if (text[i] == '$') {
                var best: ?*const Opcode = null;
                for (p.words.items) |*w| if (std.mem.startsWith(u8, text[i..], w.name) and (best == null or w.name.len > best.?.name.len)) {
                    best = w;
                };
                if (best) |w| {
                    try out.appendSlice(p.a, w.value);
                    i += w.name.len;
                    continue;
                }
            }
            try out.append(p.a, text[i]);
            i += 1;
        }
        return out.items;
    }
    fn isWord(ch: u8) bool {
        return std.ascii.isAlphanumeric(ch) or ch == '_' or ch == '#';
    }
    fn line(p: *Parser, text: Text) !void {
        var i: usize = 0;
        while (i < text.len) {
            if (text[i] == '<') if (std.mem.findScalarPos(u8, text, i, '>')) |end| {
                try p.turn(text[i + 1 .. end]);
                i = end + 1;
                continue;
            };
            const equal = std.mem.findScalarPos(u8, text, i, '=') orelse return;
            var from = equal;
            while (from > i and isWord(text[from - 1])) from -= 1;
            // The value goes up to the next name or header, for the names of files have spaces.
            var end = text.len;
            if (std.mem.findScalarPos(u8, text, equal + 1, '<')) |h| {
                if (std.mem.findScalarPos(u8, text, h, '>') != null) end = h;
            }
            if (std.mem.findScalarPos(u8, text[0..end], equal + 1, '=')) |next| {
                var n = next;
                while (n > equal + 1 and isWord(text[n - 1])) n -= 1;
                if (n > equal + 1 and n < next and std.ascii.isWhitespace(text[n - 1])) end = n;
            }
            if (from < equal) try p.say(text[from..equal], std.mem.trim(u8, text[equal + 1 .. end], " \t"));
            i = end;
        }
    }
    fn turn(p: *Parser, name: Text) !void {
        try p.finish();
        p.header = std.meta.stringToEnum(@TypeOf(p.header), name) orelse .other;
        const first: usize = switch (p.header) {
            .global => 0,
            .master => 1,
            .group => 2,
            .region => 3,
            .control, .other => return,
        };
        for (p.levels[first..]) |*l| l.clearRetainingCapacity();
    }
    fn say(p: *Parser, name: Text, value: Text) !void {
        switch (p.header) {
            .control => {
                if (eq(name, "default_path")) p.place = value;
                if (eq(name, "note_offset")) p.notes = std.math.clamp(int(value) orelse 0, -127, 127);
                if (eq(name, "octave_offset")) p.octaves = std.math.clamp(int(value) orelse 0, -10, 10);
                for ([_]Text{ "set_cc", "set_hdcc" }) |start| if (std.mem.cutPrefix(u8, name, start)) |rest| {
                    const cc = std.fmt.parseInt(u7, rest, 10) catch continue;
                    const v = number(value) orelse continue;
                    p.controls[cc] = @intFromFloat(std.math.clamp(if (eq(start, "set_cc")) v else v * 127, 0, 127));
                };
            },
            .other => {},
            inline else => |h| try p.levels[@backingInt(@field(Level, @tagName(h)))].append(p.a, .{ .name = name, .value = value }),
        }
    }
    /// The region that was being told is complete.
    fn finish(p: *Parser) !void {
        if (p.header != .region) return;
        p.header = .other;
        if (p.regions.items.len == most_regions) return error.BadInstrument;
        var all: std.ArrayList(Opcode) = .empty;
        // The last one counts.
        for (p.levels) |l| try all.appendSlice(p.a, l.items);
        try p.regions.append(p.a, .{ .all = all.items, .place = p.place, .shift = p.notes + 12 * p.octaves });
    }
};
fn eq(a: Text, b: Text) bool {
    return std.mem.eql(u8, a, b);
}
fn number(text: Text) ?f64 {
    const v = std.fmt.parseFloat(f64, text) catch return null;
    return if (std.math.isFinite(v) and @abs(v) < 1e12) v else null;
}
fn int(text: Text) ?i32 {
    const v = number(text) orelse return null;
    return @intFromFloat(std.math.clamp(@round(v), -1e9, 1e9));
}
/// A key by its number or its name, where C4 is 60.
fn keyOf(text: Text) ?i32 {
    if (int(text)) |n| return n;
    if (text.len < 2) return null;
    const base: i32 = switch (std.ascii.toLower(text[0])) {
        'c' => 0,
        'd' => 2,
        'e' => 4,
        'f' => 5,
        'g' => 7,
        'a' => 9,
        'b' => 11,
        else => return null,
    };
    const by: i32 = switch (text[1]) {
        '#' => 1,
        'b' => -1,
        else => 0,
    };
    const octave = std.fmt.parseInt(i32, text[if (by == 0) 1 else 2..], 10) catch return null;
    if (octave < -2 or octave > 10) return null;
    return base + by + 12 * (octave + 1);
}
const View = struct {
    all: []const Opcode,
    fn get(v: View, name: Text) ?Text {
        var i = v.all.len;
        while (i > 0) {
            i -= 1;
            if (eq(v.all[i].name, name)) return v.all[i].value;
        }
        return null;
    }
    fn num(v: View, name: Text) ?f64 {
        return number(v.get(name) orelse return null);
    }
    fn sum(v: View, names: []const Text) f32 {
        var all: f64 = 0;
        for (names) |n| all += v.num(n) orelse 0;
        return @floatCast(std.math.clamp(all, -200, 200));
    }
    fn frame(v: View, names: []const Text) ?u32 {
        for (names) |n| if (v.num(n)) |x| if (x >= 0) return @intFromFloat(@min(x, 4e9));
        return null;
    }
    /// Whether a controller has to stand elsewhere than it does for this one to sound.
    fn waits(v: View, controls: *const [128]i32) bool {
        for (v.all) |o| for ([_]Text{ "locc", "hicc", "on_locc", "on_hicc", "start_locc", "start_hicc" }, 0..) |start, k| if (std.mem.cutPrefix(u8, o.name, start)) |rest| {
            const cc = std.fmt.parseInt(u7, rest, 10) catch continue;
            // Something else than a key begins it.
            if (k >= 2) return true;
            const x = int(o.value) orelse continue;
            if (if (k == 0) controls[cc] < x else controls[cc] > x) return true;
        };
        return false;
    }
};

const Draft = struct { zone: Zone, path: Text, alternates: bool, loops: ?bool, tagged: bool, sides: [2]?u32 };

fn sfz(io: std.Io, alloc: std.mem.Allocator, a: std.mem.Allocator, path: Text) !Found {
    var p = Parser{ .io = io, .a = a, .folder = std.fs.path.dirname(path) orelse "." };
    try p.file(std.fs.path.basename(path), 0);
    try p.finish();
    var f = Found{ .map = undefined };
    var drafts: std.ArrayList(Draft) = .empty;
    // The way to play that is there at the beginning.
    const switched: ?i32 = for (p.regions.items) |r| {
        if ((View{ .all = r.all }).get("sw_default")) |k| break keyOf(k);
    } else for (p.regions.items) |r| {
        if ((View{ .all = r.all }).get("sw_last")) |k| break keyOf(k);
    } else null;
    var first: ?View = null;
    for (p.regions.items) |r| {
        const v = View{ .all = r.all };
        const sample = v.get("sample") orelse continue;
        // A star begins what is made and not read.
        if (sample.len == 0 or sample[0] == '*') continue;
        if (v.num("end")) |e| if (e < 0) continue;
        const trigger = v.get("trigger") orelse "attack";
        if (!eq(trigger, "attack") and !eq(trigger, "first")) {
            f.releases += 1;
            continue;
        }
        if (v.get("sw_last")) |k| if (switched != null and keyOf(k) != switched) {
            f.others += 1;
            continue;
        };
        if (v.waits(&p.controls) or v.get("sw_down") != null or v.get("sw_previous") != null) {
            f.others += 1;
            continue;
        }
        const one = if (v.get("key")) |k| keyOf(k) else null;
        const low = (if (v.get("lokey")) |k| keyOf(k) else null) orelse one orelse 0;
        const high = (if (v.get("hikey")) |k| keyOf(k) else null) orelse one orelse 127;
        const center = v.get("pitch_keycenter");
        if (low + r.shift > 127 or high + r.shift < 0 or low < 0 or high < 0 or low > high) {
            f.others += 1;
            continue;
        }
        const soft = int(v.get("lovel") orelse "1") orelse 1;
        const loud = int(v.get("hivel") orelse "127") orelse 127;
        if (loud < 1 or soft > 127 or loud < soft) continue;
        const from = v.frame(&.{"offset"});
        const to = v.frame(&.{"end"});
        const mode = v.get("loop_mode") orelse v.get("loopmode");
        const start = v.frame(&.{ "loop_start", "loopstart" });
        const stop = v.frame(&.{ "loop_end", "loopend" });
        const root: f32 = @floatFromInt((if (center) |k| keyOf(k) else null) orelse one orelse 60);
        const amplitude = v.num("amplitude") orelse 100;
        try drafts.append(a, .{
            .path = try p.pathOf(try std.mem.concat(a, u8, &.{ r.place, sample })),
            .alternates = v.num("seq_length") orelse 1 > 1 or v.get("lorand") != null or v.get("hirand") != null,
            .loops = if (mode) |x| eq(x, "loop_continuous") or eq(x, "loop_sustain") else if (start != null and stop != null) true else null,
            .tagged = center != null and eq(center.?, "sample"),
            .sides = .{ start, if (stop) |x| x +| 1 else null },
            .zone = .{
                .own = undefined,
                .low = @intCast(std.math.clamp(low + r.shift, 0, 127)),
                .high = @intCast(std.math.clamp(high + r.shift, 0, 127)),
                .soft = @intCast(std.math.clamp(soft, 1, 127)),
                .loud = @intCast(std.math.clamp(loud, 1, 127)),
                .root = root + @as(f32, @floatFromInt(r.shift)) - v.sum(&.{"transpose"}) - v.sum(&.{"tune"}) / 100 - v.sum(&.{"pitch"}) / 100,
                .from = from orelse 0,
                .to = if (to) |x| x +| 1 else 0,
                .gain = v.sum(&.{ "volume", "gain", "group_volume", "master_volume", "global_volume" }) + (if (amplitude > 0) @as(f32, @floatCast(20 * @log10(amplitude / 100))) else -36),
                .pan = v.sum(&.{"pan"}) / 100,
                .fixed = if (v.num("pitch_keytrack")) |t| t == 0 else false,
            },
        });
        if (first == null) first = v;
    }
    if (drafts.items.len == 0) return error.EmptyInstrument;
    try load(io, alloc, a, &f, drafts.items);
    errdefer f.map.destroy();
    const v = first.?;
    for ([_]Text{ "ampeg_attack", "ampeg_decay", "ampeg_release" }, [_]Text{ "ATTACK", "DECAY", "RELEASE" }) |from, to| if (v.num(from)) |s| f.set(to, s * 1000);
    if (v.num("ampeg_sustain")) |x| f.set("SUSTAIN", x);
    if (v.num("amp_veltrack")) |x| f.set("TOUCH", x);
    if (v.num("bend_up")) |x| f.set("BEND", x / 100);
    if (v.num("cutoff")) |hz| {
        const sort = v.get("fil_type") orelse "lpf_2p";
        f.set("FILTER", if (std.mem.startsWith(u8, sort, "hpf")) 3 else if (std.mem.startsWith(u8, sort, "bpf")) 2 else if (eq(sort, "lpf_4p") or eq(sort, "lpf_6p")) 0 else 1);
        f.set("CUTOFF", hz);
        f.set("RESO", (v.num("resonance") orelse 0) * 3.6);
    }
    const mode = v.get("loop_mode") orelse "";
    if (eq(mode, "loop_sustain")) f.set("LOOP", 1);
    if (eq(mode, "one_shot")) f.set("KEY UP", 1);
    return f;
}

/// Those on the same keys and strengths sound together unless they are there to take turns.
/// There are four layers at most; what comes after them takes turns in the last one.
fn stack(drafts: []Draft) void {
    for (drafts, 0..) |*d, i| {
        if (d.alternates) continue;
        var layer: u2 = 0;
        again: while (true) {
            for (drafts, 0..) |*o, k| {
                // Those that take turns have the first layer, wherever they stand.
                if (o.zone.layer != layer or !o.alternates and k >= i) continue;
                const z = &o.zone;
                if (z.low <= d.zone.high and d.zone.low <= z.high and z.soft <= d.zone.loud and d.zone.soft <= z.loud) {
                    if (layer == Map.layers - 1) break;
                    layer += 1;
                    continue :again;
                }
            }
            break;
        }
        d.zone.layer = layer;
    }
}
/// Fewer strengths, if there are more sounds than there is room for. Those that stay take
/// over the strengths of their softer neighbors. Tells how many went.
fn thin(a: std.mem.Allocator, drafts: *[]Draft, share: f64) !usize {
    if (share <= 1) return 0;
    var steps: std.ArrayList([2]u7) = .empty;
    for (drafts.*) |*d| {
        const mine = [2]u7{ d.zone.soft, d.zone.loud };
        for (steps.items) |s| {
            if (std.meta.eql(s, mine)) break;
        } else try steps.append(a, mine);
    }
    std.mem.sort([2]u7, steps.items, {}, struct {
        fn less(_: void, x: [2]u7, y: [2]u7) bool {
            return x[0] < y[0];
        }
    }.less);
    const all = steps.items;
    if (all.len < 2) return 0;
    // Only where they lie one after the other for all keys.
    for (all[1..], all[0 .. all.len - 1]) |s, before| if (s[0] <= before[1]) return 0;
    const keep: usize = @max(1, @as(usize, @intFromFloat(@floor(@as(f64, @floatFromInt(all.len)) / share))));
    if (keep >= all.len) return 0;
    const stays = try a.alloc(?[2]u7, all.len);
    @memset(stays, null);
    var below: u7 = all[0][0];
    for (0..keep) |k| {
        const i = (k + 1) * all.len / keep - 1;
        stays[i] = .{ below, all[i][1] };
        below = @min(127, @as(u8, all[i][1]) + 1);
    }
    var n: usize = 0;
    for (drafts.*) |d| for (all, stays) |s, stay| if (std.meta.eql(s, [2]u7{ d.zone.soft, d.zone.loud })) {
        const new = stay orelse break;
        drafts.*[n] = d;
        drafts.*[n].zone.soft = new[0];
        drafts.*[n].zone.loud = new[1];
        n += 1;
        break;
    };
    drafts.* = drafts.*[0..n];
    return all.len - keep;
}
/// Reads the files, each of them once, and makes the map.
fn load(io: std.Io, alloc: std.mem.Allocator, a: std.mem.Allocator, f: *Found, wanted: []Draft) !void {
    var drafts = wanted;
    // About how much it would be, before anything is read.
    var seen: std.StringHashMapUnmanaged(?*Own) = .empty;
    var size: f64 = 0;
    for (drafts) |*d| {
        const entry = try seen.getOrPut(a, d.path);
        if (entry.found_existing) continue;
        entry.value_ptr.* = null;
        const stat = std.Io.Dir.cwd().statFile(io, d.path, .{}) catch continue;
        const squeezed = std.ascii.eqlIgnoreCase(std.fs.path.extension(d.path), ".flac");
        size += @as(f64, @floatFromInt(stat.size)) / @as(f64, if (squeezed) 1.6 else 2.5);
    }
    f.strengths = try thin(a, &drafts, @max(size / budget, @as(f64, @floatFromInt(drafts.len)) / Map.most));
    if (drafts.len > Map.most) return error.TooManySounds;
    stack(drafts);
    defer {
        var each = seen.valueIterator();
        while (each.next()) |x| if (x.*) |own| own.destroy();
    }
    var zones: std.ArrayList(Zone) = .empty;
    var total: usize = 0;
    for (drafts) |*d| {
        const entry = seen.getPtr(d.path).?;
        const own = entry.* orelse blk: {
            if (total > budget * 5 / 4) return error.InstrumentTooLarge;
            const x = Sound.light(io, alloc, d.path) catch |e| {
                if (e == error.OutOfMemory) return e;
                f.missing += 1;
                continue;
            };
            entry.* = x.own;
            f.cut = f.cut or x.cut;
            total += x.own.sample.clean.len * @as(usize, if (x.own.right == null) 1 else 2);
            break :blk x.own;
        };
        var z = d.zone;
        z.own = own;
        if (d.tagged) if (@import("pack.zig").Tag.read(io, d.path).root) |root| {
            z.root += root - 60;
        };
        z.loop = if (d.loops == false) null else if (d.sides[0] != null and d.sides[1] != null) .{ d.sides[0].?, d.sides[1].? } else if (d.loops == true and own.loop == null) .{ d.sides[0] orelse z.from, d.sides[1] orelse z.frames() } else own.loop;
        try zones.append(a, z);
    }
    if (zones.items.len == 0) return error.SoundsMissing;
    f.map = try .create(alloc, zones.items);
}

// Multisample ---------------------------------------------------------------------------

fn multisample(io: std.Io, alloc: std.mem.Allocator, a: std.mem.Allocator, path: Text) !Found {
    const entries = Archive.read(io, a, path) catch |e| return if (e == error.OutOfMemory) e else error.BadInstrument;
    const text = for (entries) |e| {
        if (eq(e.name, "multisample.xml")) break e.data;
    } else return error.BadInstrument;
    const root = try tree(a, text);
    if (!root.is("multisample")) return error.BadInstrument;
    var f = Found{ .map = undefined };
    var nodes: std.ArrayList(*const Xml.Node) = .empty;
    // The first version of the format had its samples inside of layers.
    for (root.children.items) |x| if (x.is("sample")) try nodes.append(a, x) else if (x.is("layer")) for (x.children.items) |y| if (y.is("sample")) try nodes.append(a, y);
    if (nodes.items.len == 0) return error.EmptyInstrument;
    const drafts = try a.alloc(Draft, nodes.items.len);
    var fade: f64 = 0;
    var blend: f64 = 0;
    var swings = false;
    for (nodes.items, drafts) |x, *d| {
        const none = Xml.Node{ .name = "" };
        const key = x.child("key") orelse &none;
        const force = x.child("velocity") orelse &none;
        const loop = x.child("loop") orelse &none;
        const mode = loop.get("mode");
        const loops = eq(mode, "loop") or eq(mode, "sustain") or eq(mode, "ping-pong");
        swings = swings or eq(mode, "ping-pong");
        if (loops) blend = @max(blend, try told(loop, "fade", 0));
        fade = @max(fade, try told(force, "low-fade", 0), try told(force, "high-fade", 0));
        d.* = .{
            .path = x.get("file"),
            .alternates = eq(x.get("zone-logic"), "round-robin") or x.attr("round-robin") != null,
            .loops = loops,
            .tagged = false,
            .sides = .{ try frameIn(loop, "start"), try frameIn(loop, "stop") },
            .zone = .{
                .own = undefined,
                .low = try keyIn(key, "low", 0),
                .high = try keyIn(key, "high", 127),
                .soft = @max(1, try keyIn(force, "low", 1)),
                .loud = @max(1, try keyIn(force, "high", 127)),
                .root = @floatCast(try told(key, "root", 60) - try told(key, "tune", 0)),
                .from = try frameIn(x, "sample-start") orelse 0,
                .to = try frameIn(x, "sample-stop") orelse 0,
                .gain = @floatCast(std.math.clamp(try told(x, "gain", 0), -36, 36)),
                .fixed = try told(key, "track", 1) == 0,
            },
        };
    }
    stack(drafts);
    var seen: std.StringHashMapUnmanaged(?*Own) = .empty;
    defer {
        var each = seen.valueIterator();
        while (each.next()) |x| if (x.*) |own| own.destroy();
    }
    var zones: std.ArrayList(Zone) = .empty;
    for (drafts) |*d| {
        if (zones.items.len == Map.most) return error.TooManySounds;
        const found = try seen.getOrPut(a, d.path);
        if (!found.found_existing) {
            found.value_ptr.* = null;
            for (entries) |e| if (std.ascii.eqlIgnoreCase(e.name, d.path)) {
                found.value_ptr.* = decode(alloc, a, e.data, std.fs.path.stem(d.path), &f.cut) catch |err| if (err == error.OutOfMemory) return err else null;
                break;
            };
        }
        var z = d.zone;
        z.own = found.value_ptr.* orelse {
            f.missing += 1;
            continue;
        };
        if (d.loops.?) z.loop = .{ d.sides[0] orelse z.from, d.sides[1] orelse z.frames() };
        try zones.append(a, z);
    }
    if (zones.items.len == 0) return error.SoundsMissing;
    f.map = try .create(alloc, zones.items);
    if (swings) f.set("LOOP", 3);
    if (blend > 0) f.set("LOOP FADE", blend * 100);
    if (fade > 0) f.set("LAYER FADE", fade);
    return f;
}
/// The elements of a small XML text with their attributes. What is written between them has
/// no meaning in this format. Our own plug-ins read it too, which have no library for it.
fn tree(a: std.mem.Allocator, text: Text) !*const Xml.Node {
    if (!std.unicode.utf8ValidateSlice(text)) return error.BadInstrument;
    var document = Xml.Node{ .name = "" };
    var open: [32]*Xml.Node = undefined;
    open[0] = &document;
    var depth: usize = 0;
    var i: usize = 0;
    while (std.mem.findScalarPos(u8, text, i, '<')) |at| {
        const rest = text[at..];
        if (std.mem.startsWith(u8, rest, "<!--")) {
            i = (std.mem.findPos(u8, text, at + 4, "-->") orelse return error.BadInstrument) + 3;
            continue;
        }
        if (std.mem.startsWith(u8, rest, "<?")) {
            i = (std.mem.findPos(u8, text, at, "?>") orelse return error.BadInstrument) + 2;
            continue;
        }
        if (std.mem.startsWith(u8, rest, "<![CDATA[")) {
            i = (std.mem.findPos(u8, text, at, "]]>") orelse return error.BadInstrument) + 3;
            continue;
        }
        // A document type could define words of its own.
        if (std.mem.startsWith(u8, rest, "<!")) return error.BadInstrument;
        i = at + 1;
        const ends = i < text.len and text[i] == '/';
        if (ends) i += 1;
        const name = wordAt(text, &i);
        if (name.len == 0) return error.BadInstrument;
        if (ends) {
            if (depth == 0 or !eq(open[depth].name, name)) return error.BadInstrument;
            depth -= 1;
            i = (std.mem.findScalarPos(u8, text, i, '>') orelse return error.BadInstrument) + 1;
            continue;
        }
        const n = try a.create(Xml.Node);
        n.* = .{ .name = name };
        try open[depth].children.append(a, n);
        while (true) {
            while (i < text.len and std.ascii.isWhitespace(text[i])) i += 1;
            if (i >= text.len) return error.BadInstrument;
            if (text[i] == '>') {
                i += 1;
                if (depth + 1 == open.len) return error.BadInstrument;
                depth += 1;
                open[depth] = n;
                break;
            }
            if (std.mem.startsWith(u8, text[i..], "/>")) {
                i += 2;
                break;
            }
            const key = wordAt(text, &i);
            while (i < text.len and (std.ascii.isWhitespace(text[i]) or text[i] == '=')) i += 1;
            if (key.len == 0 or i >= text.len or text[i] != '"' and text[i] != '\'') return error.BadInstrument;
            const stop = std.mem.findScalarPos(u8, text, i + 1, text[i]) orelse return error.BadInstrument;
            try n.attributes.append(a, .{ .name = key, .value = try spelled(a, text[i + 1 .. stop]) });
            i = stop + 1;
        }
    }
    if (depth != 0 or document.children.items.len != 1) return error.BadInstrument;
    return document.children.items[0];
}
fn wordAt(text: Text, i: *usize) Text {
    const from = i.*;
    while (i.* < text.len and !std.ascii.isWhitespace(text[i.*]) and std.mem.findScalar(u8, "=<>/\"'", text[i.*]) == null) i.* += 1;
    return text[from..i.*];
}
/// With the five letters that XML spells out, and those that it gives a number.
fn spelled(a: std.mem.Allocator, raw: Text) !Text {
    if (std.mem.findScalar(u8, raw, '&') == null) return raw;
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < raw.len) {
        if (raw[i] != '&') {
            try out.append(a, raw[i]);
            i += 1;
            continue;
        }
        const end = std.mem.findScalarPos(u8, raw, i, ';') orelse return error.BadInstrument;
        const word = raw[i + 1 .. end];
        for ([_]Text{ "amp", "lt", "gt", "quot", "apos" }, "&<>\"'") |w, ch| {
            if (!eq(w, word)) continue;
            try out.append(a, ch);
            break;
        } else {
            if (word.len < 2 or word[0] != '#') return error.BadInstrument;
            const hex = word[1] == 'x';
            const code = std.fmt.parseInt(u21, word[if (hex) 2 else 1..], if (hex) 16 else 10) catch return error.BadInstrument;
            var bytes: [4]u8 = undefined;
            const n = std.unicode.utf8Encode(code, &bytes) catch return error.BadInstrument;
            try out.appendSlice(a, bytes[0..n]);
        }
        i = end + 1;
    }
    return out.items;
}
fn told(x: *const Xml.Node, name: Text, fallback: f64) !f64 {
    return x.num(name, fallback) catch error.BadInstrument;
}
fn keyIn(x: *const Xml.Node, name: Text, fallback: f64) !u7 {
    return @intFromFloat(@round(std.math.clamp(try told(x, name, fallback), 0, 127)));
}
fn frameIn(x: *const Xml.Node, name: Text) !?u32 {
    if (x.attr(name) == null) return null;
    return @intFromFloat(@round(std.math.clamp(try told(x, name, 0), 0, 4e9)));
}
/// A sound that is in memory and has no path.
fn decode(alloc: std.mem.Allocator, a: std.mem.Allocator, bytes: Text, name: Text, cut: *bool) !*Own {
    const file = try Plain.from(alloc, try alloc.dupe(u8, bytes));
    defer file.close();
    if (!(file.rate >= Own.slowest and file.rate <= Own.fastest) or file.wide == 0) return error.NotASound;
    const rate: u32 = @intFromFloat(@round(file.rate));
    const most = @min(Own.longest, @as(usize, rate) * Own.seconds);
    var sides: [2]std.ArrayList(f32) = @splat(.empty);
    defer for (&sides) |*s| s.deinit(a);
    const used = sides[0..@min(2, file.wide)];
    var part: [8192]f32 = undefined;
    while (sides[0].items.len <= most) {
        const got = try file.next(part[0 .. part.len / file.wide * file.wide]);
        if (got.len == 0) break;
        var i: usize = 0;
        while (i + file.wide <= got.len) : (i += file.wide) for (used, 0..) |*s, k| try s.append(a, got[i + k]);
    }
    cut.* = cut.* or sides[0].items.len > most;
    return Own.light(alloc, name, rate, sides[0].items, sides[used.len - 1].items);
}

// Writing ---------------------------------------------------------------------------------

/// Writes an instrument that others can open, in the format that the name ends with. An SFZ
/// gets a folder beside it, which must not be there yet, so that nothing is written over.
pub fn write(io: std.Io, alloc: std.mem.Allocator, map: *const Map, path: Text) !void {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const title = std.fs.path.stem(path);
    // Each sound once, by a name of its own.
    var owns: std.ArrayList(*const Own) = .empty;
    var names: std.ArrayList(Text) = .empty;
    const which = try a.alloc(usize, map.zones.len);
    for (map.zones, which) |*z, *w| w.* = for (owns.items, 0..) |o, i| {
        if (o == z.own) break i;
    } else blk: {
        try owns.append(a, z.own);
        try names.append(a, try fileName(a, z.own.name(), names.items));
        break :blk owns.items.len - 1;
    };
    if (std.ascii.eqlIgnoreCase(std.fs.path.extension(path), ".sfz")) {
        const folder = try std.fmt.allocPrint(a, "{s} samples", .{title});
        const dir = std.fs.path.dirname(path) orelse ".";
        const beside = try std.fs.path.join(a, &.{ dir, folder });
        std.Io.Dir.cwd().createDir(io, beside, .default_dir) catch |e| return if (e == error.PathAlreadyExists) error.FolderThere else e;
        for (owns.items, names.items) |own, name| try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = try std.fs.path.join(a, &.{ beside, name }), .data = try wav(a, own) });
        var text: std.ArrayList(u8) = .empty;
        try text.print(a, "// {s}\n// Written by Symbiosis\n\n<control>\ndefault_path={s}/\n\n<global>\nampeg_release=0.2\n", .{ title, folder });
        for (map.zones, which, 0..) |*z, w, i| {
            const key = @round(z.root);
            try text.print(a, "\n<region>\nsample={s}\nlokey={d} hikey={d} pitch_keycenter={d} tune={d}\nlovel={d} hivel={d}\n", .{ names.items[w], z.low, z.high, key, @round((key - z.root) * 100), z.soft, z.loud });
            if (z.from > 0) try text.print(a, "offset={d}\n", .{z.from});
            if (z.to < z.frames()) try text.print(a, "end={d}\n", .{z.to - 1});
            if (z.loop) |l| try text.print(a, "loop_mode=loop_continuous loop_start={d} loop_end={d}\n", .{ l[0], l[1] - 1 }) else try text.print(a, "loop_mode=no_loop\n", .{});
            if (z.gain != 0) try text.print(a, "volume={d:.2}\n", .{z.gain});
            if (z.pan != 0) try text.print(a, "pan={d:.0}\n", .{z.pan * 100});
            if (z.fixed) try text.print(a, "pitch_keytrack=0\n", .{});
            const t = turnOf(map, i);
            if (t[1] > 1) try text.print(a, "seq_length={d} seq_position={d}\n", .{ t[1], t[0] + 1 });
        }
        return std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = text.items });
    }
    var w = Xml.Writer{ .a = a };
    try w.raw("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<multisample name=\"");
    try w.escape(title);
    try w.raw("\">\n  <generator>Symbiosis</generator>\n  <category>Keys</category>\n  <creator></creator>\n  <description></description>\n  <keywords/>\n");
    for (map.zones, which, 0..) |*z, n, i| {
        const key = @round(z.root);
        try w.raw("  <sample file=\"");
        try w.escape(names.items[n]);
        try w.print("\" gain=\"{d:.2}\" reverse=\"false\" sample-start=\"{d}\" sample-stop=\"{d}\" zone-logic=\"{s}\">\n", .{ z.gain, z.from, z.to, if (turnOf(map, i)[1] > 1) "round-robin" else "always-play" });
        try w.print("    <key root=\"{d}\" tune=\"{d:.4}\" track=\"{d}\" low=\"{d}\" high=\"{d}\"/>\n    <velocity low=\"{d}\" high=\"{d}\"/>\n    <select/>\n", .{ key, key - z.root, @intFromBool(!z.fixed), z.low, z.high, z.soft, z.loud });
        const l = z.loop orelse [2]u32{ z.from, z.to };
        try w.print("    <loop mode=\"{s}\" start=\"{d}\" stop=\"{d}\" fade=\"0\"/>\n  </sample>\n", .{ if (z.loop == null) "off" else "loop", l[0], l[1] });
    }
    try w.raw("</multisample>\n");
    const entries = try a.alloc(Archive.Entry, 1 + owns.items.len);
    entries[0] = .{ .name = "multisample.xml", .data = w.bytes.items };
    for (entries[1..], owns.items, names.items) |*e, own, name| e.* = .{ .name = name, .data = try wav(a, own) };
    try Archive.write(io, alloc, path, entries);
}
/// Which one it is of those that take turns with it, and how many they are.
fn turnOf(map: *const Map, index: usize) [2]usize {
    const z = &map.zones[index];
    var n: usize = 0;
    var mine: usize = 0;
    for (map.zones, 0..) |*o, i| if (o.layer == z.layer and o.low == z.low and o.high == z.high and o.soft == z.soft and o.loud == z.loud) {
        if (i == index) mine = n;
        n += 1;
    };
    return .{ mine, n };
}
fn fileName(a: std.mem.Allocator, called: Text, taken: []const Text) !Text {
    const plain = try a.dupe(u8, called);
    for (plain) |*ch| switch (ch.*) {
        0...31, 127, '/', '\\', ':', '*', '?', '"', '<', '>', '|', '=', '$' => ch.* = '_',
        else => {},
    };
    const stem = std.mem.trim(u8, plain, " .");
    var n: usize = 1;
    while (true) : (n += 1) {
        const name = if (n == 1) try std.fmt.allocPrint(a, "{s}.wav", .{if (stem.len > 0) stem else "Sample"}) else try std.fmt.allocPrint(a, "{s} {d}.wav", .{ if (stem.len > 0) stem else "Sample", n });
        for (taken) |t| {
            if (std.ascii.eqlIgnoreCase(t, name)) break;
        } else return name;
    }
}
/// A whole file with sixteen bits.
pub fn wav(a: std.mem.Allocator, own: *const Own) ![]const u8 {
    const left = own.sample.clean;
    const wide: u16 = if (own.right == null) 1 else 2;
    const rate: u32 = @intFromFloat(own.sample.rate);
    const size: u32 = @intCast(left.len * 2 * wide);
    const out = try a.alloc(u8, 44 + size);
    @memset(out[0..44], 0);
    out[0..4].* = "RIFF".*;
    out[8..21].* = "WAVEfmt \x10\x00\x00\x00\x01".*;
    out[34] = 16;
    out[36..40].* = "data".*;
    std.mem.writeInt(u32, out[4..8], 36 + size, .little);
    std.mem.writeInt(u16, out[22..24], wide, .little);
    std.mem.writeInt(u32, out[24..28], rate, .little);
    std.mem.writeInt(u32, out[28..32], rate * 2 * wide, .little);
    std.mem.writeInt(u16, out[32..34], 2 * wide, .little);
    std.mem.writeInt(u32, out[40..44], size, .little);
    for (left, 0..) |v, i| {
        const at = 44 + i * 2 * wide;
        std.mem.writeInt(i16, out[at..][0..2], v, .little);
        if (own.right) |r| std.mem.writeInt(i16, out[at + 2 ..][0..2], r.sample.clean[i], .little);
    }
    return out;
}
test {
    _ = @import("instruments_tests.zig");
}
