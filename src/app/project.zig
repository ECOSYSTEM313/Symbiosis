//! Projects as files. A file is JSON, with modules and settings under their
//! names, so that it survives new modules and new knobs. Files can come from
//! anywhere, so nothing in them is trusted.
const std = @import("std");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Tape = Module.Tape;
const Plugin = Module.Plugin;
const Sound = @import("sound.zig");
const Drum = @import("../rack/drum.zig");
const Own = @import("drums").Wolf16.Own;
pub const extension = "symbiosis";
/// Audio tracks and returns came with the second one.
const version = 2;
/// Enough for a sample of full length in every module.
const max_size = 320 * 1024 * 1024;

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
    const Entry = struct { id: u32, kind: []const u8, row: u8, track: u32 = 0, off: bool = false, settings: []const Setting, pads: []const Pad = &.{}, plugin: ?Unit = null, sample: ?Sample = null };
    /// What stands on the pad of a drum rack.
    const Pad = struct { pad: u32, kind: []const u8, settings: []const Setting, sample: ?Sample = null };
    /// A sound that was loaded into a sampler, squeezed and then in base 64.
    const Sample = struct { name: []const u8, rate: u32, samples: u32, data: []const u8 };
    /// A plug-in, the settings behind the knobs, and its state in base 64.
    const Unit = struct {
        format: Plugin.Format = .unit,
        id: []const u8 = "",
        sort: Plugin.Entry.Sort = .effect,
        path: []const u8 = "",
        name: []const u8,
        knobs: []const ?u32,
        state: []const u8,
        /// How the first files named Audio Units.
        type: ?u32 = null,
        subtype: ?u32 = null,
        maker: ?u32 = null,
        fn entry(u: *const Unit) !Plugin.Entry {
            var e = Plugin.Entry{ .id = undefined, .name = .from(u.name), .sort = u.sort, .path = u.path };
            if (u.type) |t| {
                e.id = .{ .unit = .{ .type = t, .subtype = u.subtype orelse 0, .maker = u.maker orelse 0 } };
                e.sort = if (t == Plugin.Unit.code("aumu")) .instrument else .effect;
            } else e.id = Plugin.Id.parse(u.format, u.id) orelse return error.NotAProject;
            return e;
        }
    };
    const Column = struct { module: u32, channel: u32, number: u32, send: u32 = 0, name: []const u8 = "", launched: ?u32 = null, clips: []const Clip };
    const Clip = struct {
        scene: u32,
        name: []const u8 = "",
        steps: u16,
        /// On a MIDI track.
        style: []const u8 = "techno",
        seed: u16 = 0,
        part: []const u8 = "main",
        takes: [Track.lanes]u2 = @splat(0),
        sequencer: bool = false,
        silent: u4 = 0,
        /// Start and length in ticks, lane, pitch, velocity.
        notes: []const [5]u32 = &.{},
        /// On an audio track.
        sound: ?Take = null,
    };
    /// A part of a sound file.
    const Take = struct { path: []const u8, from: u32, warp: []const u8, tempo: u32, gain: i32 = 0, transpose: i32 = 0, cents: i32 = 0, reverse: bool = false, loop: bool = true };
};

fn settingsOf(a: std.mem.Allocator, m: *const Module) ![]File.Setting {
    const settings = try a.alloc(File.Setting, m.params.len);
    for (settings, Module.describe(m.kind).params, 0..) |*x, spec, i| x.* = .{ .name = spec.name, .value = m.get(i) };
    return settings;
}
fn unitOf(a: std.mem.Allocator, m: *const Module) !?File.Unit {
    if (m.kind != .plugin) return null;
    const p = m.state.plugin;
    const e = if (p.entry) |*x| x else return null;
    const state = try p.save(a);
    const text = try a.alloc(u8, std.base64.standard.Encoder.calcSize(state.len));
    return .{ .format = e.id, .id = try e.id.text(a), .sort = e.sort, .path = e.path, .name = e.name.text(), .knobs = try a.dupe(?u32, &p.targets()), .state = std.base64.standard.Encoder.encode(text, state) };
}
fn sampleOf(a: std.mem.Allocator, m: *const Module) !?File.Sample {
    const own = (Session.sampler(m) orelse return null).latest orelse return null;
    const text = try a.alloc(u8, std.base64.standard.Encoder.calcSize(own.bytes.len));
    return .{ .name = own.name(), .rate = @intFromFloat(own.sample.rate), .samples = @intCast(own.sample.data.len), .data = std.base64.standard.Encoder.encode(text, own.bytes) };
}
fn takeSample(alloc: std.mem.Allocator, m: *Module, sample: ?File.Sample) !void {
    const x = sample orelse return;
    const w = Session.sampler(m) orelse return error.NotAProject;
    const bytes = try decode(alloc, x.data);
    defer alloc.free(bytes);
    w.load(Own.restore(alloc, x.name, x.rate, x.samples, bytes) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject);
}
fn decode(alloc: std.mem.Allocator, text: []const u8) ![]u8 {
    const decoder = std.base64.standard.Decoder;
    const out = try alloc.alloc(u8, decoder.calcSizeForSlice(text) catch return error.NotAProject);
    errdefer alloc.free(out);
    decoder.decode(out, text) catch return error.NotAProject;
    return out;
}
fn entryOf(a: std.mem.Allocator, s: *const Session, p: Session.Place) !File.Entry {
    const m = s.patch.find(p.id).?;
    var pads: std.ArrayList(File.Pad) = .empty;
    if (m.kind == .drums) for (0..Drum.pads) |i| if (s.patch.onPad(m.id, @intCast(i))) |x| {
        try pads.append(a, .{ .pad = @intCast(i), .kind = @tagName(x.kind), .settings = try settingsOf(a, x), .sample = try sampleOf(a, x) });
    };
    return .{ .id = p.id, .kind = @tagName(m.kind), .row = p.row, .track = p.owner, .off = m.off.load(.monotonic), .settings = try settingsOf(a, m), .pads = pads.items, .plugin = try unitOf(a, m), .sample = try sampleOf(a, m) };
}
/// The module that an entry describes, on its row.
fn build(alloc: std.mem.Allocator, s: *Session, e: *const File.Entry) !*Module {
    const kind = std.meta.stringToEnum(Module.Kind, e.kind) orelse return error.NewerVersion;
    const m = try s.put(kind, @min(e.row, Session.rows - 1), 0);
    if (e.plugin) |u| {
        if (kind != .plugin) return error.NotAProject;
        const state = try decode(alloc, u.state);
        defer alloc.free(state);
        try m.state.plugin.restore(m, &try u.entry(), u.knobs, state);
    }
    try takeSample(alloc, m, e.sample);
    for (e.settings) |x| _ = m.setNamed(x.name, x.value);
    m.off.store(e.off and m.switches(), .monotonic);
    for (e.pads) |x| {
        const what = std.meta.stringToEnum(Module.Kind, x.kind) orelse return error.NewerVersion;
        if (kind != .drums or x.pad >= Drum.pads or Module.synthOf(what) == null or s.patch.onPad(m.id, @intCast(x.pad)) != null) return error.NotAProject;
        const synth = (try s.patch.setPad(m, @intCast(x.pad), what)).?;
        try takeSample(alloc, synth, x.sample);
        for (x.settings) |y| _ = synth.setNamed(y.name, y.value);
    }
    return m;
}
/// Another track like this one, with its devices and its clips.
pub fn copyTrack(alloc: std.mem.Allocator, s: *Session, i: usize) !void {
    if (s.strips.items[i].sort() == .back) return error.NoCopy;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const k = try s.addTrack(s.strips.items[i].sort());
    errdefer s.removeStrip(k) catch {};
    const from = s.strips.items[i];
    const to = &s.strips.items[k];
    var ids: std.AutoHashMapUnmanaged(u32, *Module) = .empty;
    for ([_]*Module{ from.module, from.channel }, [_]*Module{ to.module, to.channel }) |x, y| {
        try ids.put(a, x.id, y);
        for (0..x.params.len) |n| y.set(n, x.get(n));
    }
    const rowOf = struct {
        fn f(x: *const Session, id: u32) u8 {
            for (x.places.items) |p| if (p.id == id) return p.row;
            unreachable;
        }
    }.f;
    const old = rowOf(s, from.module.id);
    const new = rowOf(s, to.module.id);
    // The list grows while we go through it.
    for (try a.dupe(Session.Place, s.places.items)) |p| {
        if (p.owner != from.module.id) continue;
        const row: u8 = @min(Session.rows - 1, new + (p.row -| old));
        const y = ids.get(p.id) orelse blk: {
            const m = try build(alloc, s, &try entryOf(a, s, p));
            s.places.items[s.places.items.len - 1].owner = to.module.id;
            try ids.put(a, p.id, m);
            break :blk m;
        };
        s.moveModule(y.id, row, null);
    }
    if (from.sort() == .audio) s.patch.disconnect(.{ .from = to.module.id, .output = 0, .to = to.channel.id, .input = 0 });
    for (try a.dupe(@import("../rack/patch.zig").Cable, s.patch.cables.items)) |c| {
        const y = ids.get(c.to) orelse continue;
        // What comes from elsewhere goes to both.
        try s.patch.connect(ids.get(c.from) orelse s.patch.find(c.from).?, c.output, y, c.input);
    }
    to.name = from.name;
    for (from.clips, 0..) |entry, scene| if (entry) |x| if (!x.recording()) {
        to.clips[scene] = try s.twin(x);
    };
    s.show(s.open);
    s.balance();
    try s.engine.publish(&s.patch);
}

/// The caller frees the text.
pub fn write(alloc: std.mem.Allocator, s: *const Session) ![]u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const modules = try a.alloc(File.Entry, s.places.items.len);
    for (modules, s.places.items) |*e, p| e.* = try entryOf(a, s, p);
    const cables = try a.alloc([4]u32, s.patch.cables.items.len);
    for (cables, s.patch.cables.items) |*x, c| x.* = .{ c.from, c.output, c.to, c.input };
    const tracks = try a.alloc(File.Column, s.strips.items.len);
    for (tracks, s.strips.items) |*x, strip| {
        var clips: std.ArrayList(File.Clip) = .empty;
        for (strip.clips, 0..) |entry, scene| {
            const slot = entry orelse continue;
            if (slot.recording()) continue;
            var e = File.Clip{ .scene = @intCast(scene), .name = slot.name.text(), .steps = @intCast(slot.steps()) };
            switch (slot.body) {
                .notes => |*own| {
                    const c = &own.clip;
                    const notes = try a.alloc([5]u32, c.count);
                    for (notes, c.notes()) |*y, n| y.* = .{ n.start, n.length, n.lane, n.pitch, n.velocity };
                    e.style = @tagName(own.style);
                    e.seed = own.seed;
                    e.part = @tagName(own.part);
                    e.takes = own.takes;
                    e.sequencer = c.sequencer;
                    e.silent = c.silent;
                    e.notes = notes;
                },
                .sound => |*c| e.sound = .{ .path = if (c.sound) |y| y.path else "", .from = c.from, .warp = @tagName(c.warp), .tempo = c.tempo, .gain = c.gain, .transpose = c.transpose, .cents = c.cents, .reverse = c.reverse, .loop = c.loop },
            }
            try clips.append(a, e);
        }
        x.* = .{ .module = strip.module.id, .channel = strip.channel.id, .number = strip.number, .send = strip.send, .name = try a.dupe(u8, strip.name.text()), .launched = if (strip.launched) |l| (if (strip.clips[l].?.recording()) null else @intCast(l)) else null, .clips = clips.items };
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
    return parse(alloc, rate, text, "");
}
/// Sounds that have moved are looked for beside the project.
fn soundAt(alloc: std.mem.Allocator, path: []const u8, folder: []const u8) !*Tape.Sound {
    if (Sound.open(alloc, path)) |x| return x else |e| if (e == error.OutOfMemory) return e;
    const beside = try std.fs.path.join(alloc, &.{ folder, std.fs.path.basename(path) });
    defer alloc.free(beside);
    return Sound.open(alloc, beside) catch |e| if (e == error.OutOfMemory) e else Tape.Sound.missing(alloc, path);
}
fn parse(alloc: std.mem.Allocator, rate: f64, text: []const u8, folder: []const u8) !*Session {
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
    for (f.modules) |*e| {
        const m = try build(alloc, s, e);
        if (try ids.fetchPut(alloc, e.id, m) != null) return error.NotAProject;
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
    var sends: u32 = 0;
    // Clips can share a file.
    var sounds: std.StringHashMapUnmanaged(*Tape.Sound) = .empty;
    defer {
        var it = sounds.valueIterator();
        while (it.next()) |x| x.*.release();
        sounds.deinit(alloc);
    }
    for (f.tracks) |t| {
        const module = ids.get(t.module) orelse return error.NotAProject;
        const channel = ids.get(t.channel) orelse return error.NotAProject;
        if (channel.kind != .channel or s.fixed(module.id) or s.fixed(channel.id)) return error.NotAProject;
        const x = Session.Strip{ .module = module, .channel = channel, .number = std.math.cast(u8, t.number) orelse return error.NotAProject, .send = std.math.cast(u8, t.send) orelse return error.NotAProject, .name = .from(t.name) };
        if (module != channel and module.kind != .track and module.kind != .tape) return error.NotAProject;
        if (x.number >= Session.max_strips or numbers >> @intCast(x.number) & 1 != 0) return error.NotAProject;
        numbers |= @as(u32, 1) << @intCast(x.number);
        if (x.sort() == .back) {
            if (x.send >= Module.sends or sends >> @intCast(x.send) & 1 != 0 or s.strips.items.len == 0) return error.NotAProject;
            sends |= @as(u32, 1) << @intCast(x.send);
        } else if (sends != 0) return error.NotAProject;
        if (x.sort() == .midi) module.state.track.number.store(x.number, .monotonic);
        // The track and its channel go together, whatever the file says.
        for (s.places.items) |*p| if (p.id == module.id or p.id == channel.id) {
            p.owner = module.id;
        };
        try s.strips.append(alloc, x);
        const i = s.strips.items.len - 1;
        for (t.clips) |c| {
            const spot = Session.Spot{ .strip = i, .scene = c.scene };
            if (c.scene >= Session.scenes or s.at(spot) != null) return error.NotAProject;
            if (c.sound) |w| {
                if (x.sort() != .audio) return error.NotAProject;
                const sound = sounds.get(w.path) orelse blk: {
                    const y = try soundAt(alloc, w.path, folder);
                    errdefer y.release();
                    try sounds.put(alloc, w.path, y);
                    break :blk y;
                };
                sound.refs += 1;
                try s.addSound(spot, sound);
                const y = &s.at(spot).?.body.sound;
                y.from = if (sound.frames.len == 0) w.from else @min(w.from, sound.frames.len - 1);
                y.warp = std.meta.stringToEnum(Tape.Warp, w.warp) orelse return error.NewerVersion;
                y.tempo = std.math.clamp(w.tempo, 1000, 99900);
                y.gain = std.math.clamp(w.gain, -70, 24);
                y.transpose = std.math.clamp(w.transpose, -48, 48);
                y.cents = std.math.clamp(w.cents, -50, 50);
                y.reverse = w.reverse;
                y.loop = w.loop;
                y.steps = std.math.clamp(c.steps, 1, Tape.Clip.max_steps);
                s.at(spot).?.name = .from(c.name);
                continue;
            }
            if (x.sort() != .midi) return error.NotAProject;
            const style = std.meta.stringToEnum(Session.Style, c.style) orelse return error.NewerVersion;
            try s.newClip(spot);
            s.at(spot).?.name = .from(c.name);
            const slot = &s.at(spot).?.body.notes;
            slot.style = style;
            slot.seed = c.seed;
            slot.part = std.meta.stringToEnum(Session.Part, c.part) orelse return error.NewerVersion;
            slot.takes = c.takes;
            slot.clip.dress(.{ .id = style, .part = slot.part, .alts = slot.takes }, c.seed);
            slot.clip.sequencer = c.sequencer;
            slot.clip.silent = c.silent;
            slot.clip.steps = std.math.clamp(c.steps, 1, Track.Clip.max_steps);
            for (c.notes) |n| {
                if (n[2] >= Track.lanes or n[3] > 127 or n[4] > 127 or n[0] >= Track.Clip.max_steps * Track.ticks_per_step) return error.NotAProject;
                _ = slot.clip.add(.{ .start = n[0], .length = std.math.clamp(n[1], 1, Track.Clip.max_steps * Track.ticks_per_step), .lane = @intCast(n[2]), .pitch = @intCast(n[3]), .velocity = @intCast(@max(1, n[4])) });
            }
        }
        const launched = if (t.launched) |l| l < Session.scenes and s.at(.{ .strip = i, .scene = l }) != null else false;
        if (launched) s.launch(.{ .strip = i, .scene = t.launched.? }) else s.stop(i);
    }
    for (s.patch.modules.items) |m| if ((m.kind == .track or m.kind == .tape or m.kind == .channel) and !s.fixed(m.id)) return error.NotAProject;
    s.engine.playing.store(false, .release);
    s.show(.{ .strip = @min(f.open[0], s.strips.items.len - 1), .scene = @min(f.open[1], Session.scenes - 1) });
    s.balance();
    s.engine.publish(&s.patch) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
    return s;
}

pub fn load(io: std.Io, alloc: std.mem.Allocator, rate: f64, path: []const u8) !*Session {
    const text = try std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .limited(max_size));
    defer alloc.free(text);
    return parse(alloc, rate, text, std.fs.path.dirname(path) orelse "");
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
        error.NotASound => "This file has no sound that Symbiosis can read.",
        error.FileNotFound => "The file does not exist.",
        error.AccessDenied, error.PermissionDenied => "Symbiosis may not use this place.",
        error.NoSpaceLeft => "The disk is full.",
        error.OutOfMemory => "There is not enough memory.",
        else => "The file could not be read or written.",
    };
}
