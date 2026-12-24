//! Projects as files. A file is JSON, with modules and settings under their
//! names, so that it survives new modules and new knobs. Files can come from
//! anywhere, so nothing in them is trusted.
const std = @import("std");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Drum = @import("../rack/drum.zig");
pub const extension = "symbiosis";
const version = 1;
const max_size = 64 * 1024 * 1024;

const File = struct {
    symbiosis: u32,
    tempo: u32,
    snap: bool = true,
    keys: u32 = 0,
    open: [2]u32 = .{ 0, 0 },
    output: u32,
    modules: []const Entry,
    /// From, output, to, input.
    cables: []const [4]u32,
    tracks: []const Column,
    const Setting = struct { name: []const u8, value: i32 };
    const Entry = struct { id: u32, kind: []const u8, row: u8, track: u32 = 0, off: bool = false, settings: []const Setting, pads: []const Pad = &.{}, plugin: ?Unit = null };
    /// What stands on the pad of a drum rack.
    const Pad = struct { pad: u32, kind: []const u8, settings: []const Setting };
    /// An Audio Unit, the parameters behind the knobs, and its state in base 64.
    const Unit = struct { type: u32, subtype: u32, maker: u32, name: []const u8, knobs: []const ?u32, state: []const u8 };
    const Column = struct { module: u32, channel: u32, number: u32, launched: ?u32 = null, clips: []const Clip };
    const Clip = struct {
        scene: u32,
        style: []const u8,
        seed: u16,
        sequencer: bool,
        silent: u4 = 0,
        steps: u16,
        /// Start and length in ticks, lane, pitch, velocity.
        notes: []const [5]u32 = &.{},
    };
};

fn settingsOf(a: std.mem.Allocator, m: *const Module) ![]File.Setting {
    const settings = try a.alloc(File.Setting, m.params.len);
    for (settings, Module.describe(m.kind).params, 0..) |*x, spec, i| x.* = .{ .name = spec.name, .value = m.get(i) };
    return settings;
}
fn unitOf(a: std.mem.Allocator, m: *const Module) !?File.Unit {
    if (m.kind != .plugin) return null;
    const p = m.state.plugin;
    const id = p.id orelse return null;
    const state = try p.save(a);
    const text = try a.alloc(u8, std.base64.standard.Encoder.calcSize(state.len));
    return .{ .type = id.type, .subtype = id.subtype, .maker = id.maker, .name = p.name.text(), .knobs = try a.dupe(?u32, &p.targets()), .state = std.base64.standard.Encoder.encode(text, state) };
}
/// The caller frees the text.
pub fn write(alloc: std.mem.Allocator, s: *const Session) ![]u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const modules = try a.alloc(File.Entry, s.places.items.len);
    for (modules, s.places.items) |*e, p| {
        const m = s.patch.find(p.id).?;
        var pads: std.ArrayList(File.Pad) = .empty;
        if (m.kind == .drums) for (0..Drum.pads) |i| if (s.patch.onPad(m.id, @intCast(i))) |x| {
            try pads.append(a, .{ .pad = @intCast(i), .kind = @tagName(x.kind), .settings = try settingsOf(a, x) });
        };
        e.* = .{ .id = p.id, .kind = @tagName(m.kind), .row = p.row, .track = p.owner, .off = m.off.load(.monotonic), .settings = try settingsOf(a, m), .pads = pads.items, .plugin = try unitOf(a, m) };
    }
    const cables = try a.alloc([4]u32, s.patch.cables.items.len);
    for (cables, s.patch.cables.items) |*x, c| x.* = .{ c.from, c.output, c.to, c.input };
    const tracks = try a.alloc(File.Column, s.strips.items.len);
    for (tracks, s.strips.items) |*x, strip| {
        var clips: std.ArrayList(File.Clip) = .empty;
        for (strip.clips, 0..) |entry, scene| {
            const slot = entry orelse continue;
            const c = &slot.clip;
            const notes = try a.alloc([5]u32, c.count);
            for (notes, c.notes()) |*y, n| y.* = .{ n.start, n.length, n.lane, n.pitch, n.velocity };
            try clips.append(a, .{ .scene = @intCast(scene), .style = @tagName(slot.style), .seed = slot.seed, .sequencer = c.sequencer, .silent = c.silent, .steps = c.steps, .notes = notes });
        }
        x.* = .{ .module = strip.module.id, .channel = strip.channel.id, .number = strip.module.state.track.number.load(.monotonic), .launched = if (strip.launched) |l| @intCast(l) else null, .clips = clips.items };
    }
    return std.json.Stringify.valueAlloc(alloc, File{
        .symbiosis = version,
        .tempo = s.engine.tempo.load(.monotonic),
        .snap = s.snap,
        .keys = s.keys,
        .open = .{ @intCast(s.open.strip), @intCast(s.open.scene) },
        .output = s.out.id,
        .modules = modules,
        .cables = cables,
        .tracks = tracks,
    }, .{});
}

/// A new project from a text, ready to play.
pub fn read(alloc: std.mem.Allocator, rate: f64, text: []const u8) !*Session {
    const parsed = std.json.parseFromSlice(File, alloc, text, .{ .ignore_unknown_fields = true }) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
    defer parsed.deinit();
    const f = &parsed.value;
    if (f.symbiosis > version) return error.NewerVersion;
    const s = try Session.blank(alloc, rate);
    errdefer s.destroy();
    s.engine.tempo.store(std.math.clamp(f.tempo, Session.slowest, Session.fastest), .monotonic);
    s.snap = f.snap;
    s.keys = @min(f.keys, Track.lanes - 1);

    var ids: std.AutoHashMapUnmanaged(u32, *Module) = .empty;
    defer ids.deinit(alloc);
    for (f.modules) |e| {
        const kind = std.meta.stringToEnum(Module.Kind, e.kind) orelse return error.NewerVersion;
        const m = try s.put(kind, @min(e.row, Session.rows - 1), 0);
        if (try ids.fetchPut(alloc, e.id, m) != null) return error.NotAProject;
        if (e.plugin) |u| {
            if (kind != .plugin) return error.NotAProject;
            const decoder = std.base64.standard.Decoder;
            const state = try alloc.alloc(u8, decoder.calcSizeForSlice(u.state) catch return error.NotAProject);
            defer alloc.free(state);
            decoder.decode(state, u.state) catch return error.NotAProject;
            try m.state.plugin.restore(m, .{ .type = u.type, .subtype = u.subtype, .maker = u.maker }, u.name, u.knobs, state);
        }
        for (e.settings) |x| _ = m.setNamed(x.name, x.value);
        m.off.store(e.off and Module.inserts(kind), .monotonic);
        for (e.pads) |x| {
            const what = std.meta.stringToEnum(Module.Kind, x.kind) orelse return error.NewerVersion;
            if (kind != .drums or x.pad >= Drum.pads or Module.synthOf(what) == null or s.patch.onPad(m.id, @intCast(x.pad)) != null) return error.NotAProject;
            const synth = (try s.patch.setPad(m, @intCast(x.pad), what)).?;
            for (x.settings) |y| _ = synth.setNamed(y.name, y.value);
        }
    }
    // Modules get new numbers here. Owners can come after what they own.
    for (f.modules, s.places.items) |e, *p| p.owner = if (ids.get(e.track)) |m| m.id else 0;
    for (f.cables) |c| {
        const from = ids.get(c[0]) orelse return error.NotAProject;
        const to = ids.get(c[2]) orelse return error.NotAProject;
        s.patch.connect(from, std.math.cast(u8, c[1]) orelse return error.NotAProject, to, std.math.cast(u8, c[3]) orelse return error.NotAProject) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
    }
    s.out = ids.get(f.output) orelse return error.NotAProject;
    if (s.out.kind != .out) return error.NotAProject;

    if (f.tracks.len == 0 or f.tracks.len > Session.max_strips) return error.NotAProject;
    var numbers: u32 = 0;
    for (f.tracks) |t| {
        const module = ids.get(t.module) orelse return error.NotAProject;
        const channel = ids.get(t.channel) orelse return error.NotAProject;
        if (module.kind != .track or channel.kind != .channel or s.fixed(module.id) or s.fixed(channel.id)) return error.NotAProject;
        if (t.number >= Session.max_strips or numbers >> @intCast(t.number) & 1 != 0) return error.NotAProject;
        numbers |= @as(u32, 1) << @intCast(t.number);
        module.state.track.number.store(t.number, .monotonic);
        // The track and its channel go together, whatever the file says.
        for (s.places.items) |*p| if (p.id == module.id or p.id == channel.id) {
            p.owner = module.id;
        };
        try s.strips.append(alloc, .{ .module = module, .channel = channel });
        const i = s.strips.items.len - 1;
        for (t.clips) |c| {
            const spot = Session.Spot{ .strip = i, .scene = c.scene };
            if (c.scene >= Session.scenes or s.at(spot) != null) return error.NotAProject;
            const style = std.meta.stringToEnum(Session.Style, c.style) orelse return error.NewerVersion;
            try s.newClip(spot);
            const slot = s.at(spot).?;
            slot.style = style;
            slot.seed = c.seed;
            slot.clip.dress(style, c.seed);
            slot.clip.sequencer = c.sequencer;
            slot.clip.silent = c.silent;
            slot.clip.steps = std.math.clamp(c.steps, 1, Track.Clip.max_steps);
            for (c.notes) |n| {
                if (n[2] >= Track.lanes or n[3] > 127 or n[4] > 127 or n[0] >= Track.Clip.max_steps * Track.ticks_per_step) return error.NotAProject;
                _ = slot.clip.add(.{ .start = n[0], .length = std.math.clamp(n[1], 1, Track.Clip.max_steps * Track.ticks_per_step), .lane = @intCast(n[2]), .pitch = @intCast(n[3]), .velocity = @intCast(n[4]) });
            }
        }
        const launched = if (t.launched) |l| l < Session.scenes and s.at(.{ .strip = i, .scene = l }) != null else false;
        if (launched) s.launch(.{ .strip = i, .scene = t.launched.? }) else s.stop(i);
    }
    for (s.patch.modules.items) |m| if ((m.kind == .track or m.kind == .channel) and !s.fixed(m.id)) return error.NotAProject;
    s.engine.playing.store(false, .release);
    s.show(.{ .strip = @min(f.open[0], s.strips.items.len - 1), .scene = @min(f.open[1], Session.scenes - 1) });
    s.balance();
    s.engine.publish(&s.patch) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
    return s;
}

pub fn load(io: std.Io, alloc: std.mem.Allocator, rate: f64, path: []const u8) !*Session {
    const text = try std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .limited(max_size));
    defer alloc.free(text);
    return read(alloc, rate, text);
}
/// Writes beside the old file first, so that a full disk cannot damage it.
pub fn save(io: std.Io, alloc: std.mem.Allocator, path: []const u8, text: []const u8) !void {
    const beside = try std.fmt.allocPrint(alloc, "{s}.saving", .{path});
    defer alloc.free(beside);
    const dir = std.Io.Dir.cwd();
    errdefer dir.deleteFile(io, beside) catch {};
    {
        const file = try dir.createFile(io, beside, .{});
        defer file.close(io);
        try file.writeStreamingAll(io, text);
        try file.sync(io);
    }
    try dir.rename(beside, dir, path, io);
}
pub fn explain(e: anyerror) [:0]const u8 {
    return switch (e) {
        error.NotAProject => "This file is damaged or is not a Symbiosis project.",
        error.NewerVersion => "This project was made with a newer version of Symbiosis.",
        error.FileNotFound => "The file does not exist.",
        error.AccessDenied, error.PermissionDenied => "Symbiosis may not use this place.",
        error.NoSpaceLeft => "The disk is full.",
        error.OutOfMemory => "There is not enough memory.",
        else => "The file could not be read or written.",
    };
}
