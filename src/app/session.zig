//! The open project: tracks with a grid of clips and a timeline, and the one rack
//! that they all play through. Main thread only, apart from what `engine` and the
//! tracks share.
pub const Follow = @import("follow.zig");
const std = @import("std");
const Timing = @import("../rack/meter.zig").Timing;
const chrono = @import("clip");
const library = @import("grain");
const synth = @import("synth");
const theory = @import("theory");
const sig = @import("../rack/signal.zig");
const Engine = @import("../rack/engine.zig");
const Patch = @import("../rack/patch.zig");
const Module = @import("../rack/module.zig");
const Mts = @import("../rack/mts.zig");
const Track = @import("../rack/track.zig");
const Skin = @import("ui/theme/skin.zig");
const Label = @import("../rack/label.zig");
const Tape = Module.Tape;
const Drum = @import("../rack/drum.zig");
const Recorder = @import("recorder.zig");
const Scribe = @import("scribe.zig");
pub const Takes = @import("takes.zig");
pub const Pins = @import("pins.zig");
pub const Align = @import("align.zig");
pub const Ears = @import("ears.zig");
pub const Pigeons = @import("pigeons.zig");
pub const Remote = @import("remote.zig");
pub const Mix = @import("mix.zig");
pub const Hands = @import("hands.zig");
pub const Timeline = @import("timeline.zig");
pub const Groups = @import("groups.zig");
pub const Chronicle = @import("chronicle.zig");
pub const Trail = @import("trail.zig");
const Plugin = Module.Plugin;
const drums = @import("drums");
const voice = @import("voice.zig");
const Clip = Track.Clip;
const Curves = Track.Curves;
const Session = @This();
pub const Style = chrono.Flavor.Id;
/// Groups and returns are among them.
pub const max_strips = 256;
pub const scenes = 16;
pub const Scene = @import("scene.zig");
pub const CompModel = @import("comp_model.zig");
test {
    _ = CompModel;
}
pub const LaneRole = enum {
    auto,
    melody,
    bass,
    chords,
    drums,

    pub fn lane(role: LaneRole) ?u2 {
        return switch (role) {
            .auto => null,
            .melody => 0,
            .bass => 1,
            .chords => 2,
            .drums => 3,
        };
    }
    pub fn of(i: u2) LaneRole {
        return ([_]LaneRole{ .melody, .bass, .chords, .drums })[i];
    }
};
pub const rows = 2 * max_strips;
pub const slowest = 40;
pub const fastest = 240;

/// A MIDI clip and the choices it was written from. The parts of a song and the
/// takes of each lane belong together: they keep the key and the chords.
pub const Notes = struct { clip: Clip, style: Style, seed: u16, part: Part = .main, takes: [Track.lanes]u2 = @splat(0) };
pub const Part = chrono.Flavor.Part;
/// What lies on a place of the grid: notes on a MIDI track, a sound on an audio
/// track.
pub const Slot = struct {
    /// Given by hand. Otherwise the clip is called after what is in it.
    name: Label = .{},
    /// What comes after it in the grid.
    then: Follow.Then = .{},
    /// When a launch of it takes over, if not as the song says.
    at: Timing = .song,
    /// Clips of the grid with the same number stay the same. 0: on its own.
    link: u32 = 0,
    /// What it held when that was last seen to.
    synced: u64 = 0,
    body: union(enum) { notes: Notes, sound: Tape.Clip },
    pub fn id(x: *const Slot) u32 {
        return switch (x.body) {
            .notes => |*n| n.clip.id,
            .sound => |*c| c.id,
        };
    }
    pub fn steps(x: *const Slot) i32 {
        return switch (x.body) {
            .notes => |*n| n.clip.steps,
            .sound => |*c| c.steps,
        };
    }
    pub fn length(x: *const Slot) i64 {
        return @as(i64, x.steps()) * Track.ticks_per_step;
    }
    /// How it moves the wheels and the knobs of the rack.
    pub fn curves(x: *Slot) *Curves {
        return @constCast(x.lanes());
    }
    /// The same for whoever only looks.
    pub fn lanes(x: *const Slot) *const Curves {
        return switch (x.body) {
            .notes => |*n| &n.clip.curves,
            .sound => |*c| &c.curves,
        };
    }
    /// A sound that is still coming in. Nobody can change it yet.
    pub fn recording(x: *const Slot) bool {
        return x.body == .sound and x.body.sound.record;
    }
};
/// Modules stand on rows, side by side in this order. They go together with
/// the track whose module `owner` names. The master's have no owner.
pub const Place = struct { id: u32, row: u16, owner: u32, bundle: Bundle = .{} };
pub const Bundle = @import("bundle.zig");
pub const PadChain = @import("pad_chain.zig");
test {
    _ = PadChain;
}
/// A track plays notes or sounds. A return has no clips, and gets what the
/// others send to it. A group has none either, and its tracks go through it.
pub const Kind = enum {
    midi,
    audio,
    back,
    group,
    /// Whether it has clips.
    pub fn plays(kind: Kind) bool {
        return kind == .midi or kind == .audio;
    }
};
/// What there is in a track, if somebody says so. Watershed does.
pub const Stem = Tape.Sound.Stream;
/// One column of the grid.
pub const Strip = struct {
    /// What plays the clips. A return and a group only have their channel.
    module: *Module,
    channel: *Module,
    group: bool = false,
    /// The one that leads it, by its module, if it belongs to a group.
    leader: u32 = 0,
    /// It is frozen: the track with this module plays its sound instead, and shows in
    /// its place. Its devices cost nothing until it is back.
    under: u32 = 0,
    /// Those that it leads do not show.
    folded: bool = false,
    stem: ?Stem = null,
    role: LaneRole = .auto,
    roles: [scenes]?LaneRole = @splat(null),
    clips: [scenes]?*Slot = @splat(null),
    /// The scene whose clip plays, or will from the next bar on.
    launched: ?usize = null,
    mind: Follow.Mind = .{},
    /// What lies on the timeline. It plays while the grid has nothing for the
    /// track, unless somebody has stopped that.
    line: Timeline.Line = .empty,
    away: bool = false,
    /// Its color, and what its MIDI channels follow from.
    number: u8 = 0,
    /// A return: which send leads to it.
    send: u8 = 0,
    /// An audio track: a click on an empty place records there.
    armed: bool = false,
    /// A MIDI track: the lane that keys play, and the device that plays them.
    keys: u2 = 0,
    source: Ears.Source = .{},
    /// What its clips do with the knobs of the rack.
    mode: Hands.Mode = .read,
    /// Given by hand.
    name: Label = .{},
    /// The instrument, if it came as a patch. Some of its parts can be gone.
    made: ?Item = null,
    pub fn sort(x: *const Strip) Kind {
        return switch (x.module.kind) {
            .track => .midi,
            .tape => .audio,
            else => if (x.group) .group else .back,
        };
    }
    /// The clip that plays, by number, and the tick where it began.
    pub fn current(x: *const Strip) struct { u32, i64 } {
        return switch (x.module.state) {
            inline .track, .tape => |t| .{ t.current.load(.acquire), t.began.load(.acquire) },
            else => .{ 0, 0 },
        };
    }
};
pub const Sort = enum { synth, drums };
pub const Spot = struct { strip: usize, scene: usize };

engine: Engine,
/// Sampled by the control thread. Machine load never enters a project or undo.
headroom: @import("headroom.zig") = .{},
patch: Patch,
surface: @import("../performance/layout.zig") = .{},
places: std.ArrayList(Place) = .empty,
/// When a launched clip takes over. Never `song`.
quantize: Timing = .bar,
/// Set while something is launched that has to keep a certain timing.
forced: ?Timing = null,
strips: std.ArrayList(Strip) = .empty,
/// What the clip editor shows, unless a block of the timeline is open. The keys
/// play this track.
open: Spot = .{ .strip = 0, .scene = 0 },
last_clip: u32 = 0,
time: Timeline = .{},
/// The chords of the song. They go round in the grid and on the timeline.
chords: theory.Harmony = .{},
/// The pitches of the keys.
tuning: theory.Tuning = .{},
scene_settings: [scenes]Scene = @splat(.{}),
/// What is sung.
lyrics: @import("lyrics.zig") = .{},
/// Puts on the timeline what is played in the grid.
chronicle: Chronicle = .{},
/// Records straight onto it.
trail: Trail = .{},
capture: bool = false,
/// Plug-ins do not start with the song, because one of them may have brought it down.
/// They hold their places until somebody wakes them.
drowsy: bool = false,
/// The plug-ins are not asked for their state now.
hush: bool = false,
/// The names of the MIDI inputs, by their ports. Where none is plugged in, it is
/// empty. They belong to the computer and not to the project.
ports: [sig.devices]Label = @splat(.{}),
/// The names of the MIDI devices that can be played, in the same way.
goals: [sig.devices]Label = @splat(.{}),
/// What MIDI devices turn on the screen.
remote: Remote = .{},
/// What an export makes of this, and how.
bounce: @import("options.zig") = .{},
/// One is under way, for the lamps of the devices.
bouncing: bool = false,
/// An earlier version is here in the place of the song, for the same lamps.
looking: bool = false,
/// What a clip is being taken apart into, if one is.
parting: ?@import("apart.zig").Want = null,
/// The own skins that tracks and devices of this song wear, so that they look the same on
/// another computer.
skins: std.ArrayList(Skin) = .empty,
/// What can be taken back.
history: @import("history.zig") = .{},
recorder: Recorder = .{},
scribe: Scribe = .{},
mix: Mix = .{},
/// Who turns a knob right now.
hands: Hands = .{},
/// How many channels the audio input has, if there is one.
inputs: usize = 0,
/// Recorded notes move to the nearest sixteenth.
snap: bool = true,
/// The last beats that somebody tapped, in seconds.
taps: struct { at: [8]f64 = undefined, count: usize = 0 } = .{},
out: *Module = undefined,

const Chain = @import("chain.zig");
pub const Item = Chain.Item;
pub const longest = Chain.longest;
pub const goal = Chain.goal;
pub const chain = Chain.chain;
pub const head = Chain.head;
pub const devices = Chain.devices;
pub const instrument = Chain.instrument;
pub const load = Chain.load;
pub const divide = Chain.divide;
pub const layer = Chain.layer;
pub const unlayer = Chain.unlayer;
pub const zonesOf = Chain.zonesOf;
pub const heardBy = Chain.heardBy;
pub const loose = Chain.loose;
pub const unload = Chain.unload;
pub const takeOut = Chain.takeOut;
pub const chainOf = Chain.chainOf;
pub const moveEffect = Chain.moveEffect;
pub const Bits = Chain.Bits;
pub const bit = Chain.bit;
pub const leads = Chain.leads;
pub const path = Chain.path;
pub const within = Chain.within;
pub const drowned = Chain.drowned;
pub const stifled = Chain.stifled;
pub const pour = Chain.pour;

const Setting = struct { []const u8, i32 };
/// What a new drum rack holds, from the kick on key 36 up to key 51.
const kit = [Drum.bank]struct { kind: drums.Kind, level: i32 = 100, pan: i32 = 0, choke: i32 = 0, set: []const Setting = &.{} }{
    .{ .kind = .vampyre },
    .{ .kind = .stone_temple, .level = 60, .pan = 20, .set = &.{ .{ "STONE", 3 }, .{ "SIZE", 18 }, .{ "DECAY", 12 }, .{ "SPACE", 10 } } },
    .{ .kind = .mutant_snare },
    .{ .kind = .monster_clap },
    .{ .kind = .dark_wizard },
    .{ .kind = .butterfly_fm, .pan = -30, .set = &.{ .{ "VOICE", 2 }, .{ "TUNE", -5 } } },
    .{ .kind = .monster_hat, .level = 70, .pan = 10, .choke = 1 },
    .{ .kind = .butterfly_fm, .pan = -15, .set = &.{ .{ "VOICE", 2 }, .{ "TUNE", -2 } } },
    .{ .kind = .monster_hat, .level = 55, .pan = 10, .choke = 1, .set = &.{ .{ "CLOSED D", 60 }, .{ "TONE", 80 } } },
    .{ .kind = .water_temple, .pan = -5, .set = &.{.{ "VOICE", 4 }} },
    .{ .kind = .monster_hat, .level = 70, .pan = 10, .choke = 1 },
    .{ .kind = .neutron_death, .level = 80, .pan = 10 },
    .{ .kind = .butterfly_snare, .level = 80, .pan = 25, .set = &.{ .{ "PLAY", 1 }, .{ "VOICE", 5 } } },
    .{ .kind = .ton618, .level = 70 },
    .{ .kind = .butterfly_fx, .level = 70, .pan = 30, .set = &.{.{ "MODEL", 2 }} },
    .{ .kind = .monster_hat, .level = 45, .pan = -25, .set = &.{ .{ "MODEL", 5 }, .{ "PLAY", 2 }, .{ "OPEN DEC", 500 } } },
};

/// Without any module. Something has to fill it before it is used.
pub fn blank(alloc: std.mem.Allocator, rate: f64) !*Session {
    const s = try alloc.create(Session);
    s.* = .{ .engine = .{ .alloc = alloc, .rate = rate }, .patch = .{ .alloc = alloc, .rate = @floatCast(rate) } };
    return s;
}
/// The project that greets you: one track, one clip and a patch.
pub fn create(alloc: std.mem.Allocator, rate: f64) !*Session {
    const s = try blank(alloc, rate);
    errdefer s.destroy();
    const track = try s.put(.track, 0, 0);
    const me = track.id;
    s.places.items[0].owner = me;
    const voices = try s.put(.voices, 0, me);
    const osc = try s.put(.analog, 0, me);
    const adsr = try s.put(.adsr, 0, me);
    const filter = try s.put(.filter, 1, me);
    const amp = try s.put(.amp, 1, me);
    const grain = try s.put(.grain, 1, me);
    const pads = try s.putKit(2, me);
    const mix = try s.put(.mix, 1, me);
    const delay = try s.put(.delay, 1, me);
    const channel = try s.put(.channel, 1, me);
    s.out = try s.put(.out, 1, 0);
    // The melody, and what is played by hand, go through a patch of single
    // parts. Grain plays the bass and the chords, and the drum rack the drums.
    const p = &s.patch;
    try p.connect(track, Track.first_lane, voices, 0);
    try s.wire(voices, osc, adsr, filter, amp);
    for (Track.first_lane + 1..Track.first_lane + Track.drum_lane) |i| try p.connect(track, @intCast(i), grain, 0);
    try p.connect(track, Track.first_lane + Track.drum_lane, pads, 0);
    try p.connect(amp, 0, mix, 0);
    try p.connect(grain, 0, mix, 1);
    try p.connect(pads, 0, mix, 2);
    // A tape echo made of cables: the mix feeds the delay, which feeds the mix.
    try p.connect(mix, 0, delay, 0);
    try p.connect(delay, 0, mix, 3);
    try p.connect(mix, 0, channel, 0);
    try p.connect(channel, 0, s.out, 0);
    // Leaves room for both voices at full swing.
    mix.set(0, 70);
    mix.set(1, 80);
    mix.set(2, 40);
    try s.strips.append(alloc, .{ .module = track, .channel = channel });
    try s.newClip(s.open);
    s.slot().?.style = .techno;
    s.slot().?.seed = 8222;
    s.slot().?.clip.sequencer = true;
    s.dress();
    s.setLength(s.slot().?.clip.settings.steps());
    s.strips.items[0].launched = 0;
    s.commit();
    s.arm();
    try s.engine.publish(p);
    return s;
}
/// A synth made of single parts.
pub fn wire(s: *Session, voices: *Module, osc: *Module, adsr: *Module, filter: *Module, amp: *Module) !void {
    const p = &s.patch;
    try p.connect(voices, 0, osc, 0);
    try p.connect(voices, 1, osc, 1);
    try p.connect(voices, 1, adsr, 0);
    try p.connect(osc, 0, filter, 0);
    try p.connect(adsr, 0, filter, 1);
    try p.connect(voices, 3, filter, 1);
    try p.connect(voices, 0, filter, 2);
    try p.connect(filter, 0, amp, 0);
    try p.connect(adsr, 0, amp, 1);
    try p.connect(voices, 2, amp, 2);
}
/// Playback must have stopped calling the engine.
pub fn destroy(s: *Session) void {
    const alloc = s.engine.alloc;
    @import("retrace.zig").end(s);
    s.engine.deinit();
    s.recorder.deinit(alloc);
    s.scribe.deinit(alloc);
    s.hands.deinit(alloc);
    s.mix.deinit(alloc);
    s.history.deinit(alloc);
    s.remote.deinit(alloc);
    s.patch.deinit();
    s.chronicle.deinit(alloc);
    s.lyrics.deinit(alloc);
    s.skins.deinit(alloc);
    s.trail.deinit(alloc);
    s.time.deinit(s);
    for (s.strips.items) |*x| {
        Timeline.free(alloc, &x.line);
        for (x.clips) |c| if (c) |y| s.discard(y);
    }
    s.strips.deinit(alloc);
    s.places.deinit(alloc);
    alloc.destroy(s);
}
pub fn skinBy(s: *const Session, name: []const u8) ?*const Skin {
    return for (s.skins.items) |*x| {
        if (std.mem.eql(u8, x.name.text(), name)) break x;
    } else null;
}
/// The song takes a skin along, in place of an older one of that name.
pub fn keepSkin(s: *Session, skin: *const Skin) !void {
    for (s.skins.items) |*x| if (std.mem.eql(u8, x.name.text(), skin.name.text())) {
        x.* = skin.*;
        return;
    };
    try s.skins.append(s.engine.alloc, skin.*);
}
pub fn discard(s: *Session, x: *Slot) void {
    if (x.body == .sound) x.body.sound.comp.release();
    s.engine.alloc.destroy(x);
}
/// Takes over everything from another project, which is gone afterwards.
/// Playback changes over by itself, and stops.
pub fn become(s: *Session, other: *Session) !void {
    try s.trade(other);
    s.engine.playing.store(false, .release);
    // Playback may still write what it records.
    s.recorder.leave();
    other.destroy();
}
/// Changes places with another project, which then waits in there with all that
/// it has. Playback goes on with the one that comes in.
pub fn trade(s: *Session, other: *Session) !void {
    if (s.engine.inlet) |i| i.cv_run.store(0, .release);
    _ = s.engine.cv_generation.fetchAdd(1, .release);
    try s.engine.publish(&other.patch);
    for (s.patch.modules.items) |m| if (m.state == .plugin) m.state.plugin.dismissEditor();
    s.engine.releaseSection();
    other.engine.tempo.store(s.engine.tempo.swap(other.engine.tempo.load(.monotonic), .monotonic), .monotonic);
    inline for (.{ "patch", "places", "strips", "mix", "surface", "scene_settings", "open", "last_clip", "time", "chords", "tuning", "lyrics", "chronicle", "trail", "capture", "drowsy", "snap", "out", "remote", "bounce", "history", "scribe", "hands" }) |f| std.mem.swap(@FieldType(Session, f), &@field(s, f), &@field(other, f));
    Timeline.tell(s);
    Timeline.publishLanes(s);
    s.arm();
}
/// Another version of the same song takes the place of this one, as `trade` does
/// it, and what is open stays open. `returns` if it was here before.
pub fn stand(s: *Session, other: *Session, returns: bool) !void {
    succeed(other.strips.items, s.strips.items, returns);
    for (0..other.strips.items.len) |i| other.lead(i);
    const me = s.strip().module.id;
    const i = for (other.strips.items, 0..) |*x, i| {
        if (x.module.id == me) break i;
    } else @min(s.open.strip, other.strips.items.len - 1);
    other.show(.{ .strip = Groups.shown(other, i), .scene = s.open.scene });
    if (s.time.front) Timeline.choose(other, other.open.strip);
    if (s.time.open) |id| if (Timeline.find(other, id) != null) try Timeline.show(other, id);
    other.time.start = s.time.start;
    other.time.click = s.time.click;
    try s.trade(other);
    // Somebody may still ask for a clip of the other one, and must not get a new
    // one with the same number.
    s.last_clip = @max(s.last_clip, other.last_clip);
}
/// Tracks that take the place of others, because the song goes to another version
/// of itself. Those with the same number are the same track at another time: they
/// play the same scene, and go on from where its clip began, or they go along with
/// the timeline as before. Tracks that come back and played something else before
/// play that, unless a scene was launched in the meantime. And those that the
/// others did not have join in with the scene that most of them play.
pub fn succeed(new: []Strip, old: []const Strip, returns: bool) void {
    var votes: [scenes]u8 = @splat(0);
    for (old) |*y| if (y.launched) |scene| {
        votes[scene] += 1;
    };
    const chief: ?usize = if (std.mem.max(u8, &votes) > 0) std.mem.findMax(u8, &votes) else null;
    for (new) |*x| {
        var scene = if (returns) x.launched else chief;
        var began: i64 = Track.never;
        for (old) |*y| if (x.module.id == y.module.id) {
            const clip, const tick = y.current();
            if (clip != 0) began = tick;
            const given = if (x.launched) |l| if (y.clips[l] != null) x.launched else null else null;
            if (!returns or !std.meta.eql(y.launched, given)) scene = y.launched;
            x.away = y.away;
        };
        if (x.under != 0) scene = null;
        x.launched = if (scene) |l| if (x.clips[l] != null) scene else null else null;
        switch (x.module.state) {
            inline .track, .tape => |t| t.former.store(began, .release),
            else => {},
        }
    }
}

/// Adds a module at the end of a row. The caller publishes.
pub fn put(s: *Session, kind: Module.Kind, row: u16, owner: u32) !*Module {
    try s.places.ensureUnusedCapacity(s.engine.alloc, 1);
    const m = try s.patch.add(kind);
    s.places.appendAssumeCapacity(.{ .id = m.id, .row = row, .owner = owner });
    if (kind == .grain) {
        // The clip decides the notes, so Grain must not add its own. Scatter
        // would snap to Grain's scale and its echo would double the patch's.
        const Id = library.controls.Id;
        for ([_]Id{ .scatter, .delay, .reverb, .size, .drums }, [_]i32{ 0, 0, 20, 45, 150 }) |id, v| m.set(@backingInt(id), v);
    }
    // It is as loud as a drum, and off the pads it plays chords.
    if (kind == .wolf16) std.debug.assert(m.setNamed("OUTPUT", 50));
    return m;
}
/// Bank A plays the original kit. Banks B and C are ready for new sounds.
pub fn putKit(s: *Session, row: u16, owner: u32) !*Module {
    const rack = try s.put(.drums, row, owner);
    errdefer s.drop(rack.id);
    for (kit, 0..) |k, i| {
        const m = (try s.patch.setPad(rack, @intCast(i), Module.drum(k.kind))).?;
        for (k.set) |x| std.debug.assert(m.setNamed(x[0], x[1]));
        rack.set(Drum.level + i, k.level);
        rack.set(Drum.side + i, k.pan);
        rack.set(Drum.choke + i, k.choke);
    }
    return rack;
}
/// Another synth on a pad, or none. It starts with its own settings.
pub fn setPad(s: *Session, rack: u32, pad: u8, kind: ?drums.Kind) !void {
    const m = s.patch.find(rack) orelse return;
    _ = try s.patch.setPad(m, pad, if (kind) |k| Module.drum(k) else null);
    s.surface.prune(s);
    try s.engine.publish(&s.patch);
}
/// The sampler that a module is, or null.
pub fn sampler(m: *const Module) ?*drums.Wolf16 {
    return switch (m.state) {
        .drum => |d| switch (d.synth) {
            .wolf16 => |w| w,
            else => null,
        },
        else => null,
    };
}
/// The convolution reverb that a module is, or null.
pub fn convolver(m: *const Module) ?*@import("fx").Fossil {
    return switch (m.state) {
        .fx => |x| switch (x.fx) {
            .fossil => |e| &e.state,
            else => null,
        },
        else => null,
    };
}
/// Whether a module is an oscillator that can play a sound of its own, or takes grains of it.
pub fn takesSound(m: *const Module) bool {
    return m.state == .wavetable or m.state == .granular or m.state == .grain;
}
/// Gives an oscillator a sound of its own, which belongs to it from here on.
/// The module is one that has none yet.
pub fn setTable(m: *Module, own: *synth.Table) void {
    m.state.wavetable.mine.store(own, .release);
    std.debug.assert(m.setNamed("TABLE", synth.Wavetable.own));
}
pub fn setClip(m: *Module, own: *synth.Clip) !void {
    if (m.state == .grain) return m.state.grain.give(m, own);
    m.state.granular.mine.store(own, .release);
    std.debug.assert(m.setNamed("SOURCE", 1));
}
/// The sound that somebody gave to one of those that take grains.
pub fn clipOf(m: *const Module) ?*const synth.Clip {
    return switch (m.state) {
        .granular => |b| b.mine.raw,
        .grain => |g| g.mine,
        else => null,
    };
}
/// Gives a sampler a sound of its own, which belongs to it from here on.
pub fn setSample(m: *Module, own: *drums.Wolf16.Own) void {
    const source = m.get(0);
    sampler(m).?.load(own);
    const mine = @backingInt(drums.Wolf16.Source.own);
    if (source == mine) return;
    // The knobs suit the built-in drums. This one plays as it is, to its end.
    m.set(0, mine);
    for ([_][]const u8{ "START", "END", "DROP", "SUSTAIN", "CUTOFF", "DRIVE" }, [_]i32{ 0, 100, 0, 100, 100, 0 }) |name, v| std.debug.assert(m.setNamed(name, v));
    // Off the pads, the end of a key ends it.
    if (m.parent == 0) std.debug.assert(m.setNamed("ONE SHOT", 0));
}
/// Many sounds, which belong to it if this works. It is one that has none yet.
pub fn setPack(m: *Module, pack: *drums.Wolf16.Pack) void {
    const first = pack.zones[0].own;
    setSample(m, first.retain());
    const w = sampler(m).?;
    w.pack.store(pack, .release);
    // Every key means a pitch of its own.
    if (m.parent == 0) std.debug.assert(m.setNamed("PITCH", 0) and m.setNamed("VOICES", drums.Wolf16.polyphony));
    loops(m, pack);
}
/// If the files know where they go round, they do.
fn loops(m: *Module, pack: *const drums.Wolf16.Pack) void {
    for (pack.zones) |z| if (z.own.loop == null) return;
    std.debug.assert(m.setNamed("LOOP", 1) and m.setNamed("L FROM", 0) and m.setNamed("L TO", 1000));
}
/// Another module of the same kind and with the same settings and cables takes
/// the place of one. The old one stays as it was, for whoever still has it.
pub fn renew(s: *Session, id: u32) !*Module {
    const old = s.patch.find(id) orelse return error.Gone;
    std.debug.assert(old.kind != .drums and old.kind != .plugin and !s.fixed(id));
    const m = try s.patch.add(old.kind);
    for (0..old.params.len) |i| m.set(i, old.get(i));
    m.off.store(old.off.load(.monotonic), .monotonic);
    try s.replace(old, m);
    return m;
}
/// A module takes the place of another one of its kind, with the cables, the lanes, the
/// macros and the controls of that. It has no place of its own yet.
pub fn replace(s: *Session, old: *Module, m: *Module) !void {
    const id = old.id;
    m.parent = old.parent;
    m.pad = old.pad;
    if (old.kind == .pigeon) {
        m.state.pigeon.layer = old.state.pigeon.layer;
        if (old.state.pigeon.channel) |c| m.state.pigeon.attach(c);
    }
    m.chosen = old.chosen;
    for (s.patch.cables.items) |*c| {
        if (c.from == id) {
            // Preset swaps keep insert return cables. Preserve BUS only on
            // those pads, so the selector still describes the wired return.
            if (old.kind == .drums and c.output >= Drum.outputs.len) {
                const index = Drum.bus(c.output - Drum.outputs.len);
                m.set(index, old.get(index));
            }
            c.from = m.id;
        }
        if (c.to == id) c.to = m.id;
    }
    for (s.patch.reins.items) |*r| {
        if (r.from == id) r.from = m.id;
        if (r.to == id) r.to = m.id;
    }
    for (s.places.items) |*p| if (p.id == id) {
        p.id = m.id;
    };
    s.mix.renew(old, m);
    s.remote.rename(id, m.id);
    s.rename(id, m.id);
    if (old.kind == .drums) for (0..Drum.pads) |pad| {
        const x = s.patch.onPad(id, @intCast(pad)) orelse continue;
        const y = s.patch.onPad(m.id, @intCast(pad)) orelse continue;
        if (x.kind != y.kind) continue;
        for (s.patch.reins.items) |*r| if (r.to == x.id) {
            r.to = y.id;
        };
        s.mix.renew(x, y);
        s.remote.rename(x.id, y.id);
        s.rename(x.id, y.id);
    };
    s.patch.remove(id);
    s.surface.prune(s);
    try s.engine.publish(&s.patch);
}
/// Whether a clip, macro, MIDI mapping or performance control uses a setting. If it was about something
/// else all of a sudden, nobody would know why.
pub fn moved(s: *const Session, m: *const Module, index: usize) bool {
    if (s.surface.contains(m.id, index)) return true;
    const k = Hands.Knob{ .id = m.id, .index = @intCast(index) };
    if (s.time.lanes.lookup(k) != null) return true;
    if (s.remote.find(.{ .setting = .{ .id = k.id, .index = k.index } }) != null or s.patch.leader(k.id, k.index) != null) return true;
    var clips = Walk{ .s = s };
    while (clips.next()) |c| if (!c.recording() and c.lanes().lookup(k) != null) return true;
    return false;
}
/// A module got another number, and the clips that move its knobs have to know.
fn rename(s: *Session, old: u32, new: u32) void {
    s.surface.rename(old, new);
    if (s.time.lanes.turnsIn(old)) {
        s.time.lanes.rename(old, new);
        Timeline.publishLanes(s);
    }
    const Names = struct { old: u32, new: u32 };
    Timeline.remake(s, Names{ .old = old, .new = new }, struct {
        fn concerns(x: Names, c: *const Slot, _: usize) bool {
            return c.lanes().turnsIn(x.old);
        }
    }.concerns, struct {
        fn f(x: Names, c: *Slot, _: usize) bool {
            c.curves().rename(x.old, x.new);
            return true;
        }
    }.f) catch {};
    for (s.strips.items, 0..) |*x, i| for (x.clips, 0..) |entry, scene| if (entry) |c| {
        if (c.recording()) continue;
        c.curves().rename(old, new);
        if (x.launched == scene and c.curves().turnsIn(new)) s.hand(i, c);
    };
}
/// Lets go of lanes whose knobs are gone.
pub fn prune(s: *Session) void {
    s.surface.prune(s);
    if (s.thinLanes(&s.time.lanes)) Timeline.publishLanes(s);
    for (s.strips.items, 0..) |*x, i| for (x.clips, 0..) |entry, scene| if (entry) |c| {
        if (!c.recording() and s.thin(c) and x.launched == scene) s.hand(i, c);
    };
    Timeline.remake(s, s, struct {
        fn concerns(x: *const Session, c: *const Slot, _: usize) bool {
            const all = c.lanes();
            var k = all.firstKnob();
            while (all.from(k)) |curve| : (k += curve.len) if (!x.turns(all.knobOf(curve[0].wheel))) return true;
            return false;
        }
    }.concerns, struct {
        fn f(x: *const Session, c: *Slot, _: usize) bool {
            return x.thin(c);
        }
    }.f) catch {};
}
/// Whether there is such a knob that a clip can move.
fn turns(s: *const Session, k: Curves.Knob) bool {
    return if (s.patch.find(k.id)) |m| m.moves(k.index) else false;
}
fn thin(s: *const Session, c: *Slot) bool {
    return s.thinLanes(c.curves());
}
fn thinLanes(s: *const Session, all: *Curves) bool {
    var k = all.firstKnob();
    var any = false;
    while (all.from(k)) |curve| {
        if (s.turns(all.knobOf(curve[0].wheel))) {
            k += curve.len;
            continue;
        }
        any = all.put(curve[0].wheel, &.{});
    }
    return any;
}
/// The new module belongs to the open track. An effect goes between its channel
/// and all that leads there, so that it is heard at once.
pub fn addModule(s: *Session, kind: Module.Kind, row: u16) !*Module {
    if (Module.inserts(kind)) return Chain.loadSingle(s, s.open.strip, .{ .kind = kind }, null);
    const owner = s.strip().module.id;
    const m = if (kind == .drums) try s.putKit(row, owner) else try s.put(kind, row, owner);
    errdefer s.drop(m.id);
    try s.engine.publish(&s.patch);
    return m;
}
/// Loads a plug-in into a new module of the open track, without cables.
pub fn addPlugin(s: *Session, e: *const Plugin.Entry, row: u16) !*Module {
    const m = try s.put(.plugin, row, s.strip().module.id);
    errdefer s.drop(m.id);
    try m.state.plugin.load(m, e);
    try s.engine.publish(&s.patch);
    return m;
}
pub fn drop(s: *Session, id: u32) void {
    s.mix.forget(id);
    if (s.mix.preview) if (s.patch.find(id)) |m| {
        for (m.rides) |*ride| ride.preview.store(Module.Ride.none, .release);
    };
    s.patch.remove(id);
    s.surface.prune(s);
    for (s.places.items, 0..) |p, i| if (p.id == id) {
        _ = s.places.orderedRemove(i);
        return;
    };
}
fn dropAll(s: *Session, owner: u32) void {
    var i = s.places.items.len;
    while (i > 0) {
        i -= 1;
        if (s.places.items[i].owner == owner) s.drop(s.places.items[i].id);
    }
}
/// Tracks go in the grid, and the output stays.
pub fn fixed(s: *const Session, id: u32) bool {
    if (id == s.out.id) return true;
    for (s.strips.items) |x| if (id == x.module.id or id == x.channel.id) return true;
    return false;
}
pub fn removeModule(s: *Session, id: u32) !void {
    if (s.fixed(id)) return;
    if (s.patch.find(id)) |m| {
        if (m.kind == .board_split or m.kind == .board_return) {
            for (s.patch.cables.items) |c| {
                if ((c.from == id and c.output == 1) or (c.to == id and c.input == 1)) return error.DisconnectBoardB;
            }
        }
    }
    s.takeOut(id);
    s.attend();
    try s.engine.publish(&s.patch);
}
/// Puts a module before another one, or at the end of a row.
pub fn moveModule(s: *Session, id: u32, row: u16, before: ?u32) void {
    if (before == id) return;
    const items = &s.places;
    const from = for (items.items, 0..) |p, i| {
        if (p.id == id) break i;
    } else return;
    var place = items.orderedRemove(from);
    place.row = row;
    var to = items.items.len;
    if (before) |b| for (items.items, 0..) |p, i| if (p.id == b) {
        to = i;
    };
    items.insertAssumeCapacity(to, place);
}
pub fn connect(s: *Session, cable: Patch.Cable) !void {
    if (s.patch.find(cable.from) == null or s.patch.find(cable.to) == null) return;
    if (try PadChain.busEdit(s, cable, .add)) return;
    try s.patch.connectCable(cable);
    errdefer s.patch.disconnect(cable);
    try s.engine.publish(&s.patch);
    s.balance();
    s.attend();
}
/// Publish only the edited graph. A route muted to break a feedback
/// loop must stay muted if re-enabling it would make the patch invalid.
pub fn setCable(s: *Session, cable: Patch.Cable, muted: bool, depth: i16) !void {
    for (s.patch.cables.items) |*c| if (c.same(cable)) {
        if (c.muted == muted and c.depth == depth) return;
        var next = c.*;
        next.muted = muted;
        next.depth = depth;
        if (!next.validDepth()) return error.NoSuchPort;
        if (try PadChain.busEdit(s, next, .change)) return;
        const before = c.*;
        errdefer c.* = before;
        c.* = next;
        if (muted == before.muted) {
            // Cover both the currently audible plan and a queued replacement.
            if (!muted) for (s.engine.plans.items) |plan| plan.setDepth(c.*);
            return;
        }
        try s.engine.publish(&s.patch);
        s.balance();
        s.attend();
        return;
    };
    return error.NoSuchPort;
}
pub fn disconnect(s: *Session, cable: Patch.Cable) !void {
    if (try PadChain.busEdit(s, cable, .cut)) return;
    s.patch.disconnect(cable);
    s.balance();
    s.attend();
    try s.engine.publish(&s.patch);
}
/// Takes away the track's recording source. The caller publishes.
pub fn unplug(s: *Session, id: u32) void {
    var i = s.patch.cables.items.len;
    while (i > 0) {
        i -= 1;
        const c = s.patch.cables.items[i];
        if (c.to == id and c.input == 0) _ = s.patch.cables.orderedRemove(i);
    }
}

pub fn strip(s: *const Session) *Strip {
    return &s.strips.items[s.open.strip];
}
/// Which track a module belongs to.
pub fn stripOf(s: *const Session, id: u32) ?usize {
    const owner = for (s.places.items) |p| {
        if (p.id == id) break p.owner;
    } else return null;
    for (s.strips.items, 0..) |x, i| if (x.module.id == owner) return i;
    // The master's.
    return null;
}
/// The same for whatever has knobs, also on the pads of a drum rack.
pub fn homeOf(s: *const Session, m: *const Module) ?usize {
    return s.stripOf(if (m.parent != 0) m.parent else m.id);
}
/// A track with a synth or a drum rack of its own. Each synth starts with a
/// different oscillator.
pub fn addStrip(s: *Session, sort: Sort) !void {
    const i = try s.addTrack(.midi);
    errdefer s.removeStrip(i) catch {};
    const kinds = [_]Module.Kind{ .analog, .wavetable, .fm, .string, .space, .terrain, .granular };
    _ = try s.load(i, if (sort == .drums) .{ .kind = .drums } else .{ .voice = kinds[s.strips.items[i].number % kinds.len] }, null);
    if (sort == .drums) s.strips.items[i].channel.set(0, 40);
}
/// An empty track or group behind the others, but before the returns. Tells which
/// one.
pub fn addTrack(s: *Session, sort: Kind) !usize {
    const added = try s.prepareTrack(sort);
    errdefer s.dropAll(added.strip.module.id);
    return s.finishTrack(added);
}
/// A chain can populate a new track before publishing one complete graph.
pub const Prepared = struct { index: usize, strip: Strip };
pub fn prepareTrack(s: *Session, sort: Kind) !Prepared {
    if (s.headroom.full) return error.AudioBusy;
    return s.reserveTrack(sort);
}
/// Freezing replaces a live chain with a recording to reduce playback load.
/// The backing track still counts against the project limit.
pub fn freezeTrack(s: *Session) !usize {
    const added = try s.reserveTrack(.audio);
    errdefer s.dropAll(added.strip.module.id);
    return s.finishTrack(added);
}
fn reserveTrack(s: *Session, sort: Kind) !Prepared {
    if (s.strips.items.len >= max_strips) return error.TooManyTracks;
    try s.strips.ensureUnusedCapacity(s.engine.alloc, 1);
    var used: Chain.Bits = 0;
    var sends: u32 = 0;
    var tracks: usize = 0;
    for (s.strips.items) |*x| {
        used |= Chain.bit(x.number);
        if (x.sort() == .back) sends |= @as(u32, 1) << @intCast(x.send) else tracks += @intFromBool(x.under == 0);
    }
    const send = @ctz(~sends);
    if (sort == .back and send >= Module.sends) return error.TooManyReturns;
    // Two empty rows, if there are any left.
    var taken = std.StaticBitSet(rows).empty;
    for (s.places.items) |p| taken.set(p.row);
    const row: u16 = for (0..rows - 1) |r| {
        if (!taken.isSet(r) and !taken.isSet(r + 1)) break @intCast(r);
    } else rows - 2;
    const module = try s.put(switch (sort) {
        .midi => .track,
        .audio => .tape,
        .back, .group => .channel,
    }, row, 0);
    const me = module.id;
    s.places.items[s.places.items.len - 1].owner = me;
    errdefer s.dropAll(me);
    const channel = if (sort.plays()) try s.put(.channel, row, me) else module;
    if (sort == .audio) try s.patch.connect(module, 0, channel, 0);
    try s.patch.connect(channel, 0, s.head(s.strips.items.len), 0);
    for (s.strips.items, 0..) |*x, k| if (sort == .back) {
        if (x.sort() != .back) try s.patch.connect(x.channel, @intCast(1 + send), channel, 0);
    } else if (x.sort() == .back) try s.patch.connect(channel, 1 + x.send, s.head(k), 0);
    const x = Strip{ .module = module, .channel = channel, .group = sort == .group, .number = @intCast(@ctz(~used)), .send = if (sort == .back) @intCast(send) else 0 };
    if (sort == .midi) module.state.track.number.store(x.number, .monotonic);
    return .{ .index = if (sort == .back) s.strips.items.len else tracks, .strip = x };
}
pub fn finishTrack(s: *Session, added: Prepared) !usize {
    try s.engine.publish(&s.patch);
    const i = added.index;
    s.strips.insertAssumeCapacity(i, added.strip);
    s.pick(i);
    s.balance();
    return i;
}
/// Takes its clips and its modules along, and a group its tracks. The last track
/// stays. Tracks that went through this one are still heard.
pub fn removeStrip(s: *Session, i: usize) !void {
    const last = if (s.strips.items[i].group) Groups.end(s, i) else i + 1;
    var others: usize = 0;
    for (s.strips.items, 0..) |*x, k| others += @intFromBool((k < i or k >= last) and x.sort().plays() and x.under == 0);
    if (others == 0) return error.LastTrack;
    // One that is frozen takes along what is below it, wherever that stands.
    var gone: [max_strips]u32 = undefined;
    const n = last - i;
    for (gone[0..n], s.strips.items[i..last]) |*id, *x| id.* = x.module.id;
    var k = n;
    while (k > 0) {
        k -= 1;
        for (s.strips.items, 0..) |*x, at_| if (x.module.id == gone[k]) break try s.erase(at_);
    }
}
/// The same for a single one. Those that it leads stay.
pub fn erase(s: *Session, i: usize) !void {
    try Chain.release(s, i);
    Groups.disband(s, i);
    Timeline.seal(s);
    var x = s.strips.orderedRemove(i);
    // Its module is gone further down.
    const id = x.module.id;
    for (x.clips) |c| if (c) |y| s.discard(y);
    Timeline.free(s.engine.alloc, &x.line);
    s.dropAll(id);
    if (s.open.strip > i or s.open.strip == s.strips.items.len) s.open.strip -= 1;
    for (s.strips.items, 0..) |*y, k| if (y.under == id) return s.erase(k);
    s.open.strip = Groups.shown(s, s.open.strip);
    Timeline.freshen(s);
    s.attend();
    s.balance();
    try s.engine.publish(&s.patch);
}
/// Solo silences every track that has none. Returns stay, for what is sent to
/// them comes from the others. So do the tracks that one with solo goes through,
/// and those that go through it. Whoever leads others has its solo and its mute for
/// all of them, so that a mute group sends nothing to the returns either.
pub fn balance(s: *Session) void {
    var solo: Chain.Bits = 0;
    var mute: Chain.Bits = 0;
    var preview_mute: Chain.Bits = 0;
    for (s.strips.items, 0..) |*x, i| {
        const who = if (Groups.over(s, i)) |k| s.strips.items[k].channel else x.channel;
        if (x.channel.get(3) == 1 or who.get(3) == 1) solo |= Chain.bit(i);
        if (who != x.channel) {
            if (who.get(2) == 1) mute |= Chain.bit(i);
            const trial = who.rides[2].preview.load(.monotonic);
            if (if (trial == Module.Ride.none) who.get(2) == 1 else trial == 1) preview_mute |= Chain.bit(i);
        }
    }
    var heard = solo;
    if (solo != 0) for (0..s.strips.items.len) |i| {
        const way = s.path(i);
        if (solo & Chain.bit(i) != 0) heard |= way else if (way & solo != 0) heard |= Chain.bit(i);
    };
    if (solo != 0) for (s.strips.items, 0..) |*x, i| {
        if (x.channel.get(Module.Strip.safe) == 1) heard |= Chain.bit(i) | s.path(i);
    };
    if (solo == 0) heard = ~@as(Chain.Bits, 0);
    for (s.strips.items, 0..) |*x, i| {
        const cut = x.sort() != .back and (~heard | mute) & Chain.bit(i) != 0;
        x.channel.set(4, @intFromBool(cut));
        if (s.mix.preview) {
            const trial = x.sort() != .back and (~heard | preview_mute) & Chain.bit(i) != 0;
            x.channel.rides[4].preview.store(if (trial == cut) Module.Ride.none else @intFromBool(trial), .release);
        }
    }
}
/// The number that a track shows. Those that are frozen below another one have none.
pub fn nth(s: *const Session, i: usize) usize {
    var n: usize = 1;
    for (s.strips.items[0..i]) |*x| n += @intFromBool(x.under == 0);
    return n;
}
/// After tracks were frozen or came back, playback leaves out what is below others.
/// The caller publishes.
pub fn chill(s: *Session) void {
    for (s.strips.items) |*x| x.channel.cold = x.under != 0;
}
/// What it says at the head of a track.
pub fn title(s: *const Session, i: usize, buf: *[Label.room + 8]u8) []const u8 {
    const x = &s.strips.items[i];
    var own: [Label.room + 8]u8 = undefined;
    const name = s.called(i, &own);
    return (if (x.name.len > 0 or x.sort() == .back) std.fmt.bufPrint(buf, "{s}", .{name}) else std.fmt.bufPrint(buf, "{d} {s}", .{ s.nth(i), name })) catch "";
}
/// A cabinet's pitched audio source can still name a partial patch. Workshop
/// sources have their own cabling and need no generic oscillator starter.
pub fn namesInstrument(kind: Module.Kind) bool {
    if (Module.oscillates(kind)) return true;
    if (Module.workshopOf(kind) == null) return false;
    const d = Module.describe(kind);
    return d.in.len > 0 and d.out.len > 0 and d.out[0].type == .audio and
        std.mem.eql(u8, d.in[0].name, "Pitch");
}
/// The same without the number.
pub fn called(s: *const Session, i: usize, buf: *[Label.room + 8]u8) []const u8 {
    const x = &s.strips.items[i];
    if (x.name.len > 0) return std.fmt.bufPrint(buf, "{s}", .{x.name.text()}) catch "";
    switch (x.sort()) {
        .back => return std.fmt.bufPrint(buf, "{c} Return", .{'A' + x.send}) catch "",
        .group => return "Group",
        // It has the name of what it stands for.
        .audio => return if (Groups.below(s, i)) |k| s.called(k, buf) else "Audio",
        .midi => {},
    }
    var room: [longest]u32 = undefined;
    const all = s.instrument(i, &room);
    // A synthesizer keeps its name for as long as all of it is there.
    if (x.made) |made| if (made == .ready) {
        var kinds: [longest]Module.Kind = undefined;
        for (kinds[0..all.len], all) |*k, id| k.* = s.patch.find(id).?.kind;
        if (made.patch().?.within(kinds[0..all.len])) return voice.about(made.ready).name;
    };
    // Other patches are called after what makes their sound.
    const name = for (all) |id| {
        const m = s.patch.find(id).?;
        // The first layer stands for all of them.
        if (m.kind == .zones) break if (s.heardBy(id, 0)) |first| first.title() else m.title();
        if (all.len == 1 or namesInstrument(m.kind)) break m.title();
    } else "MIDI";
    return std.fmt.bufPrint(buf, "{s}", .{name}) catch "";
}

pub fn at(s: *const Session, spot: Spot) ?*Slot {
    return s.strips.items[spot.strip].clips[spot.scene];
}
/// What is in the editor: a block of the timeline, or what is in the open place of
/// the grid. After a change, `commit` has to know.
pub fn opened(s: *const Session) ?*Slot {
    return if (s.time.front) Timeline.opened(s) else s.at(s.open);
}
/// The MIDI clip in the editor, if there is one.
pub fn slot(s: *const Session) ?*Notes {
    const x = s.opened() orelse return null;
    return if (x.body == .notes) &x.body.notes else null;
}
/// The audio clip in the editor, once it is there. While more takes of it are
/// recorded, it can be changed as always, but for its length.
pub fn sound(s: *const Session) ?*Tape.Clip {
    const x = s.opened() orelse return null;
    return if (x.body == .sound and !x.recording()) &x.body.sound else null;
}
/// Where the clip with this number is, if it is in the grid.
pub fn spotOf(s: *const Session, id: u32) ?Spot {
    for (s.strips.items, 0..) |*x, i| for (x.clips, 0..) |entry, scene| if (entry) |c| {
        if (c.id() == id) return .{ .strip = i, .scene = scene };
    };
    return null;
}
/// Goes through all clips of the song: those of the grid, and what is in the blocks
/// of the timeline. What several blocks share comes more than once.
pub const Walk = struct {
    s: *const Session,
    strip: usize = 0,
    k: usize = 0,
    pub fn next(w: *Walk) ?*const Slot {
        while (w.strip < w.s.strips.items.len) {
            const x = &w.s.strips.items[w.strip];
            const k = w.k;
            w.k += 1;
            if (k < scenes) {
                if (x.clips[k]) |c| return c;
            } else if (k - scenes < x.line.items.len) return &x.line.items[k - scenes].leaf.slot else {
                w.strip += 1;
                w.k = 0;
            }
        }
        return null;
    }
};
/// The clip with this number, in the grid or on the timeline. What is in a block has
/// a number of its own, which says nothing.
pub fn clipBy(s: *const Session, id: u32) ?*const Slot {
    if (s.spotOf(id)) |spot| return s.at(spot);
    return Timeline.inside(s, id);
}
/// The track that it is on.
pub fn trackBy(s: *const Session, id: u32) ?usize {
    if (s.spotOf(id)) |spot| return spot.strip;
    return if (Timeline.find(s, id)) |r| r.strip else null;
}
/// The same clip for whoever changes it. `changed` has to come after that.
pub fn benchBy(s: *Session, id: u32) ?*Slot {
    if (s.spotOf(id)) |spot| return s.at(spot);
    return Timeline.bench(s, id) catch null;
}
/// Playback hears what somebody has made of a clip, if it plays.
pub fn changed(s: *Session, id: u32) void {
    const spot = s.spotOf(id) orelse return Timeline.changed(s, id);
    if (s.strips.items[spot.strip].launched == spot.scene) s.hand(spot.strip, s.at(spot));
}
/// Gives a clip to playback, or none.
pub fn hand(s: *Session, i: usize, x: ?*const Slot) void {
    // Whatever is recorded begins and ends with a bar.
    const taping = if (x) |y| y.recording() or Recorder.runOf(s, y.id()) != null else false;
    const due: Timing = s.forced orelse if (taping) .bar else if (x) |y| if (y.at == .song) s.quantize else y.at else s.quantize;
    switch (s.strips.items[i].module.state) {
        .track => |t| {
            const c = if (x) |y| &y.body.notes.clip else &Track.nothing;
            t.turns.store(@backingInt(due), .monotonic);
            t.queued.store(c.id, .release);
            t.exchange.publish(c);
        },
        .tape => |t| {
            t.due.store(@backingInt(due), .monotonic);
            const y = x orelse return t.give(&.{});
            const run = Recorder.runOf(s, y.id()) orelse return t.give(&y.body.sound);
            if (run.module != s.strips.items[i].module) return t.give(&y.body.sound);
            // Only playback has to know that it is recorded round after round.
            var c = y.body.sound;
            c.steps = run.rounds;
            c.record = true;
            c.into = run.sound;
            t.give(&c);
        },
        else => {},
    }
}
/// The timeline has a track unless the grid has it, and as long as there is
/// anything for it.
pub fn follows(s: *const Session, i: usize) bool {
    const x = &s.strips.items[i];
    return x.launched == null and !x.away and s.lined(i);
}
fn lined(s: *const Session, i: usize) bool {
    return s.strips.items[i].under == 0 and (s.strips.items[i].line.items.len > 0 or s.chronicle.has(s, i) or s.trail.wants(s, i));
}
/// Whether playback knows that already.
pub fn led(s: *const Session, i: usize) bool {
    return switch (s.strips.items[i].module.state) {
        inline .track, .tape => |t| t.queued.load(.monotonic) == Track.along.id,
        else => false,
    };
}
/// Tells playback whose turn it is: a clip of the grid, the timeline or nobody.
pub fn lead(s: *Session, i: usize) void {
    const x = &s.strips.items[i];
    if (!s.follows(i)) return s.hand(i, if (x.launched) |scene| x.clips[scene] else null);
    if (s.led(i)) return;
    switch (x.module.state) {
        .track => |t| {
            t.queued.store(Track.along.id, .release);
            t.exchange.publish(&Track.along);
        },
        .tape => |t| t.give(&Tape.along),
        else => {},
    }
}
/// Playback hears an edit at once if the open clip is the one that plays.
pub fn commit(s: *Session) void {
    if (s.slot()) |n| s.strip().module.state.track.selectFavorites(n.clip.id, &n.clip.favorites);
    if (s.time.open) |id| return Timeline.changed(s, id);
    if (s.time.front) return;
    const c = s.at(s.open) orelse return;
    _ = s.applyRow(s.open, c);
    if (s.strip().launched == s.open.scene) s.hand(s.open.strip, c);
}
/// Opens a place in the grid.
pub fn show(s: *Session, spot: Spot) void {
    Timeline.close(s);
    s.open = spot;
    s.attend();
}
/// Goes to another track, in the grid or on the timeline.
pub fn pick(s: *Session, i: usize) void {
    if (s.time.front) Timeline.choose(s, i) else s.show(.{ .strip = i, .scene = s.open.scene });
}
/// The keys follow to the open track, and to a lane that it plays.
pub fn attend(s: *Session) void {
    Takes.hush(s);
    var off = s.unheard(s.open.strip);
    if (s.slot()) |c| {
        const silent = off | c.clip.silent;
        if (silent != 0xf) off = silent;
    }
    if (off == 0xf) return s.arm();
    const x = s.strip();
    if (off >> x.keys & 1 != 0) x.keys = @intCast(@ctz(~off));
    s.arm();
}
/// After every change of what the tracks hear, or of what they do with the knobs.
pub fn arm(s: *Session) void {
    Ears.arm(s);
    for (s.strips.items, 0..) |*x, i| {
        if (x.module.state == .track) {
            const selected = if (i == s.open.strip) s.slot() else null;
            if (selected) |n| x.module.state.track.selectFavorites(n.clip.id, &n.clip.favorites) else x.module.state.track.selectFavorites(0, &.{});
        }
        if (x.sort() == .audio) x.module.state.tape.armed.store(x.armed, .monotonic);
        switch (x.module.state) {
            inline .track, .tape => |t| t.rides.store(x.mode != .off, .monotonic),
            else => {},
        }
    }
}
/// What the clips of a track do with the knobs from now on.
pub fn setMode(s: *Session, i: usize, mode: Hands.Mode) void {
    s.strips.items[i].mode = mode;
    if (s.time.lanes.count != 0) Timeline.publishLanes(s);
    s.arm();
}
/// An empty bar, for the keys or the sequencer to fill.
pub fn newClip(s: *Session, spot: Spot) !void {
    if (s.at(spot) == null) try s.blankClip(spot);
    s.show(spot);
}
/// Retrospective capture always chooses an empty MIDI slot.
pub fn captureMotion(s: *Session, id: u32) !void {
    const m = s.patch.find(id) orelse return error.NoMotion;
    if (m.state != .motion) return error.NoMotion;
    var i = s.homeOf(m) orelse s.open.strip;
    if (s.strips.items[i].sort() != .midi) i = s.open.strip;
    if (s.strips.items[i].sort() != .midi) {
        i = for (s.strips.items, 0..) |strip_, j| {
            if (strip_.sort() == .midi) break j;
        } else return error.NeedsMidi;
    }
    for (0..scenes) |offset| {
        const spot = Spot{ .strip = i, .scene = (s.open.scene + offset) % scenes };
        if (s.at(spot) != null) continue;
        const slot_ = try s.blankSlot(i);
        errdefer s.discard(slot_);
        try m.state.motion.capture.write(&slot_.body.notes.clip);
        s.lay(spot, slot_);
        return;
    }
    return error.TooManyClips;
}
/// The same as newClip without going there. The place has to be empty.
pub fn blankClip(s: *Session, spot: Spot) !void {
    const c = try s.blankSlot(spot.strip);
    _ = s.applyRow(spot, c);
    s.strips.items[spot.strip].clips[spot.scene] = c;
}
/// One for a track that is in no place yet. Whoever wants it keeps it until
/// `discard`.
pub fn blankSlot(s: *Session, i: usize) !*Slot {
    switch (s.strips.items[i].sort()) {
        .midi => {},
        .audio => return error.NeedsSound,
        .back => return error.NoClips,
        .group => return error.NoGroupClips,
    }
    const c = try s.engine.alloc.create(Slot);
    s.last_clip += 1;
    const seed: u16 = @truncate(chrono.music.random(@truncate(s.last_clip), 91));
    const style: Style = if (s.slot()) |x| x.style else .techno;
    c.* = .{ .body = .{ .notes = .{ .clip = .styled(style, seed), .style = style, .seed = seed } } };
    const n = &c.body.notes.clip;
    const measure = s.time.meters.at(Timeline.place(s));
    n.meter = measure.meter;
    n.steps = @intCast(Timeline.Meter.choices[measure.meter].bar() / Track.ticks_per_step);
    n.sequencer = false;
    n.id = s.last_clip;
    n.silent = s.unheard(i);
    return c;
}
/// A clip for some takes, which it takes over. It is in no place yet, and whoever
/// wants it keeps it until `discard`.
pub fn soundSlot(s: *Session, from: Tape.Comp) !*Slot {
    errdefer from.release();
    const c = try s.engine.alloc.create(Slot);
    s.last_clip += 1;
    c.* = .{ .body = .{ .sound = .{ .id = s.last_clip, .comp = from } } };
    return c;
}
/// The same for a sound that is new here. It goes with the song if it is a loop.
pub fn wrap(s: *Session, from: *Tape.Sound) !*Slot {
    const c = try s.soundSlot(.one(.{ .sound = from, .tempo = @intFromFloat(@round(@min(from.tempo, 999) * 100)) }));
    const x = &c.body.sound;
    // A single hit goes its own way, and a loop goes with the song.
    const hit = from.time() < 1.2;
    x.warp = if (hit) .off else .beats;
    x.loop = !hit and from.time() < 60;
    const long = x.whole(x.comp.open(), s.engine.speed());
    x.steps = @intFromFloat(std.math.clamp(if (hit) @ceil(long / 4) * 4 else @round(long), 1, Tape.Clip.max_steps));
    return c;
}
/// The same for a sound that comes from a file. If its drums tell where the beats are,
/// it begins with the first bar and keeps to those of the song.
pub fn bring(s: *Session, from: *Tape.Sound) !*Slot {
    const c = try s.wrap(from);
    // Without that it is still a clip.
    _ = Align.greet(s, &c.body.sound) catch false;
    return c;
}
/// A clip for a sound, which it takes over. Whatever was there before goes.
pub fn addSound(s: *Session, spot: Spot, from: *Tape.Sound) !void {
    if (s.strips.items[spot.strip].sort() != .audio) {
        from.release();
        return error.NeedsAudio;
    }
    s.lay(spot, try s.wrap(from));
}
/// The lanes that a new clip leaves out. Drums need something that plays them,
/// and a track that leads nowhere else plays only them.
pub fn unheard(s: *const Session, i: usize) u4 {
    if (s.strips.items[i].sort() != .midi) return 0xf;
    const drums_lane = @as(u4, 1) << Track.drum_lane;
    var heard = Heard{};
    s.listeners(s.strips.items[i].module.id, 0, &heard);
    if (!heard.pads) return drums_lane;
    return if (heard.rest) 0 else ~drums_lane;
}
/// Something in the rack plays the drums of this track.
pub fn drummed(s: *const Session, i: usize) bool {
    return s.unheard(i) >> Track.drum_lane & 1 == 0;
}
/// Only a dedicated drum cable opts external hardware into pad layouts.
/// A normal ALL connection can also play melodic notes on the same port.
pub fn externalDrums(s: *const Session, i: usize) ?*const Module {
    if (i >= s.strips.items.len or s.strips.items[i].sort() != .midi) return null;
    // A control page passes all four lanes along. The dedicated output
    // belongs to the last MIDI processor, or the track on a plain kit.
    const id = Chain.source(s, i).id;
    for (s.patch.cables.items) |c| {
        if (c.muted or c.from != id or c.output != Track.first_lane + Track.drum_lane) continue;
        const to = s.patch.find(c.to) orelse continue;
        if (to.kind == .pigeon and s.drummed(i)) return to;
    }
    return null;
}

/// A native rack owns pad aliases and sound editing even if its lane
/// also feeds a MIDI instrument. External pads use literal note numbers.
pub fn drumPads(s: *const Session) ?*const Module {
    if (s.strip().sort() != .midi or s.lane() != Track.drum_lane) return null;
    var room: [longest]u32 = undefined;
    for (s.instrument(s.open.strip, &room)) |id| {
        const m = s.patch.find(id) orelse continue;
        if (m.kind == .drums) return m;
    }
    return s.externalDrums(s.open.strip);
}

const widget_pads = @import("sh4d_kit.zig").all;
fn widgetKit(receiver: *const Module) bool {
    return receiver.kind == .pigeon and (receiver.state.pigeon.widget_kit or @import("sh4d.zig").main(receiver.state.pigeon.name.text()));
}
pub fn padCount(receiver: *const Module) u8 {
    if (widgetKit(receiver)) return widget_pads.len;
    return if (receiver.kind == .drums) Drum.pads else 48;
}

pub fn externalPadName(receiver: *const Module, pad: usize, buf: *[48]u8) []const u8 {
    const labels = &receiver.state.pigeon.widget_pads;
    if (pad < labels.len and labels[pad].len > 0) return labels[pad].text();
    if (widgetKit(receiver) and pad < widget_pads.len) return widget_pads[pad].name;
    return std.fmt.bufPrint(buf, "MIDI {d}", .{Drum.keyOf(@intCast(pad))}) catch "MIDI";
}
const Heard = struct { pads: bool = false, rest: bool = false, mono: bool = false, poly: bool = false, plugin: bool = false };
pub const Instrument = enum {
    mixed,
    drums,
    mono,
    poly,
    plugin,
    pub fn accepts(self: Instrument, part_index: u2) bool {
        return switch (self) {
            .mixed, .plugin => true,
            .drums => part_index == 3,
            .mono => part_index < 2,
            .poly => part_index < 3,
        };
    }
    pub fn resolve(self: Instrument, role: LaneRole) LaneRole {
        if (role.lane()) |l| if (self.accepts(l)) return role;
        return switch (self) {
            .mixed => .auto,
            .drums => .drums,
            .mono => .bass,
            .poly, .plugin => .melody,
        };
    }
};
/// Follow live note cables through MIDI processors. Mixed racks retain all lanes.
pub fn instrumentType(s: *const Session, i: usize) Instrument {
    if (i >= s.strips.items.len or s.strips.items[i].sort() != .midi) return .mixed;
    var h = Heard{};
    s.listeners(s.strips.items[i].module.id, 0, &h);
    if (h.pads) return if (h.rest) .mixed else .drums;
    if (h.plugin) return .plugin;
    if (h.poly) return .poly;
    if (h.mono) return .mono;
    return .mixed;
}
pub fn clipRole(s: *const Session, i: usize, scene: usize) LaneRole {
    return s.instrumentType(i).resolve(s.assignedRole(i, scene));
}
/// A stack mirrors the existing performance. Its ALL cable must not make a
/// drum kit melodic or hide an instrument's dedicated lane. A user-patched
/// single lane to hardware still counts like any other explicit connection.
fn stackDestination(to: *const Module) bool {
    return to.kind == .pigeon and to.state.pigeon.layer != 0;
}
fn listeners(s: *const Session, from: u32, depth: usize, out: *Heard) void {
    if (depth > longest) return;
    const source = s.patch.find(from).?;
    for (s.patch.cables.items) |c| if (!c.muted and c.from == from and source.speaks(c.output)) {
        const to = s.patch.find(c.to).?;
        if (c.output == source.mouth() and stackDestination(to)) continue;
        const kind = to.kind;
        if (to.kind == .zones and source.kind == .track and c.output == Track.first_lane + Track.drum_lane) {
            out.pads = true;
        } else if (to.player() or to.kind == .zones) {
            s.listeners(c.to, depth + 1, out);
        } else if (kind == .drums or Module.synthOf(kind) != null and kind != .wolf16 or source.kind != .zones and c.output == Track.first_lane + Track.drum_lane) {
            out.pads = true;
        } else {
            out.rest = true;
            if (kind == .grain) out.pads = true;
            switch (kind) {
                .plugin => out.plugin = true,
                .sh101 => out.mono = true,
                .voices => if (to.get(0) == 1) {
                    out.mono = true;
                } else {
                    out.poly = true;
                },
                .keys, .mallet, .helix_f8, .artemis, .octavia, .traveler, .leto, .ceres, .ion_p8, .wave16, .mega_parsec, .nimbus, .sample_keys, .cl1_morph, .reef, .wolf16, .fm1_pocket, .fm1_analog, .fm1_lofi, .fm1_noise, .fm1_phase, .fm1_trio, .fm1_wheel => out.poly = true,
                else => {},
            }
        }
    };
}
/// Copies the open clip to the next empty place of its track, or on the timeline
/// right behind itself.
pub fn copyClip(s: *Session) !void {
    if (s.time.open) |id| return Timeline.again(s, id);
    if (s.time.front) return;
    const from = s.at(s.open) orelse return;
    for (0..scenes) |k| {
        const scene = (s.open.scene + k) % scenes;
        if (s.strip().clips[scene] == null) return s.putClip(.{ .strip = s.open.strip, .scene = scene }, from);
    }
    return error.TooManyClips;
}
/// What a clip is called: as somebody named it, or after what is in it.
pub fn clipName(x: *const Slot, buf: *[32]u8) []const u8 {
    if (x.name.len > 0) return x.name.text();
    return switch (x.body) {
        .sound => |*c| if (c.comp.first()) |y| y.name.text() else "Nothing",
        .notes => |*n| if (!n.clip.sequencer) (if (played(&n.clip)) "Notes" else if (n.clip.curves.count > 0) "Automation" else "Empty") else if (n.part == .main) styleName(n.style, buf) else blk: {
            var name: [32]u8 = undefined;
            const part = chrono.Flavor.part_names[@backingInt(n.part)];
            const said = styleName(n.style, &name);
            break :blk std.fmt.bufPrint(buf, "{s} {c}{s}", .{ said, part[0], std.ascii.lowerString(name[said.len..], part[1..]) }) catch said;
        },
    };
}
/// "acid_house" as "Acid house".
pub fn styleName(which: Style, out: *[32]u8) []const u8 {
    const name = @tagName(which);
    for (name, 0..) |ch, i| out[i] = if (ch == '_') ' ' else if (i == 0) std.ascii.toUpper(ch) else ch;
    return out[0..name.len];
}
/// The same clip once more, for whoever keeps it until `discard`. It has a
/// number of its own, so that playback can tell them apart.
pub fn twin(s: *Session, from: *const Slot) !*Slot {
    if (from.recording()) return error.Recording;
    const c = try s.engine.alloc.create(Slot);
    c.* = from.*;
    s.last_clip += 1;
    switch (c.body) {
        .notes => |*n| n.clip.id = s.last_clip,
        .sound => |*x| {
            x.id = s.last_clip;
            x.comp.hold();
        },
    }
    return c;
}
/// Puts a copy of a clip on a place. What was there before goes.
pub fn putClip(s: *Session, spot: Spot, from: *const Slot) !void {
    try s.fits(spot.strip, from);
    const c = try s.twin(from);
    if (s.spotOf(from.id())) |x| s.adapt(c, x.strip, spot.strip);
    s.lay(spot, c);
}
pub fn fits(s: *const Session, strip_: usize, c: *const Slot) !void {
    const sort = s.strips.items[strip_].sort();
    if (sort != @as(Kind, if (c.body == .notes) .midi else .audio)) return needs(sort);
}
/// Why a clip of another sort cannot be on a track.
fn needs(sort: Kind) error{ NeedsMidi, NeedsAudio, NoClips, NoGroupClips } {
    return switch (sort) {
        .midi => error.NeedsMidi,
        .audio => error.NeedsAudio,
        .back => error.NoClips,
        .group => error.NoGroupClips,
    };
}
pub fn lay(s: *Session, spot: Spot, c: *Slot) void {
    const place = &s.strips.items[spot.strip].clips[spot.scene];
    if (place.*) |old| s.discard(old);
    place.* = c;
    _ = s.applyRow(spot, c);
    if (s.strips.items[spot.strip].launched == spot.scene) s.hand(spot.strip, c);
    s.show(spot);
}
/// What the lanes of a clip moved on its track. When somebody wants a copy of it,
/// the song can be an earlier version of itself, or another one, in which the
/// numbers of the modules mean something else.
pub const Roots = struct {
    /// The track, by its module.
    home: u32,
    /// For each place in the `knobs` of its curves.
    roles: [Curves.room]?Role,
    /// It is from another song.
    foreign: bool = false,
};
pub fn rootsOf(s: *const Session, c: *const Slot, i: usize) Roots {
    var x = Roots{ .home = s.strips.items[i].module.id, .roles = undefined };
    for (&x.roles, &c.lanes().knobs) |*role, k| role.* = s.roleOf(k.id, i);
    return x;
}
/// A copy of a clip that is in no place yet.
pub const Copy = struct { clip: *Slot, from: Roots };
/// For whoever keeps it until `forget`.
pub fn copy(s: *Session, spot: Spot) !*Copy {
    return s.copyOf(s.at(spot) orelse return error.Gone, spot.strip);
}
/// The same for a clip of a track that is not in the grid.
pub fn copyOf(s: *Session, from: *const Slot, i: usize) !*Copy {
    const x = try s.engine.alloc.create(Copy);
    errdefer s.engine.alloc.destroy(x);
    x.* = .{ .clip = try s.twin(from), .from = s.rootsOf(from, i) };
    return x;
}
pub fn forget(s: *Session, x: *Copy) void {
    s.discard(x.clip);
    s.engine.alloc.destroy(x);
}
/// Puts it on a place. What was there before goes.
pub fn paste(s: *Session, spot: Spot, from: *const Copy) !void {
    s.lay(spot, try s.aimed(from.clip, &from.from, spot.strip));
}
/// A copy of a clip for a track, on which its lanes move what they moved before. For
/// whoever keeps it until `discard`.
pub fn aimed(s: *Session, clip: *const Slot, from: *const Roots, i: usize) !*Slot {
    try s.fits(i, clip);
    const c = try s.twin(clip);
    const own = !from.foreign and s.strips.items[i].module.id == from.home;
    var goals: [Curves.room]?u32 = undefined;
    for (&goals, &from.roles, &c.curves().knobs) |*to, *role, k| {
        to.* = null;
        const r = &(role.* orelse continue);
        // The device itself, as long as it is one and the same.
        const it = if (from.foreign) null else if (s.patch.find(k.id)) |m| if (m.is(&r.nature)) m else null else null;
        if (it) |m| if (r.place == .elsewhere or own and s.homeOf(m) == i) {
            to.* = m.id;
            continue;
        };
        to.* = s.inRole(r, i);
    }
    aim(c, &goals);
    return c;
}
/// A clip that comes from another track moves the knobs of its new one. What has
/// no such knob there is left out. The returns, the master and other tracks go on
/// as before.
pub fn adapt(s: *const Session, c: *Slot, from: usize, to: usize) void {
    if (from == to) return;
    var goals: [Curves.room]?u32 = undefined;
    for (&goals, &c.curves().knobs) |*id, k| id.* = s.counterpart(k.id, from, to);
    aim(c, &goals);
}
/// Gives the lanes of a clip the modules that they move from now on. Those that
/// get none go, and of two for one knob the one that moved it before stays.
fn aim(c: *Slot, goals: *const [Curves.room]?u32) void {
    const all = c.curves();
    var taken: [Curves.room]Curves.Knob = undefined;
    var n: usize = 0;
    for ([_]bool{ true, false }) |stays| {
        var i = all.firstKnob();
        while (all.from(i)) |curve| {
            const w = curve[0].wheel;
            const k = &all.knobs[w.code];
            const to = Curves.Knob{ .id = goals[w.code] orelse 0, .index = k.index };
            if (std.meta.eql(to, k.*) != stays) {
                i += curve.len;
                continue;
            }
            if (to.id == 0 or !stays and for (taken[0..n]) |x| {
                if (std.meta.eql(x, to)) break true;
            } else false) {
                _ = all.put(w, &.{});
                continue;
            }
            k.* = to;
            taken[n] = to;
            n += 1;
            i += curve.len;
        }
    }
}
/// What a module is on its track, so that the one in its place can be found on
/// another one.
pub const Role = struct {
    /// Of the module itself, also if it is a synth on a pad.
    nature: Module.Nature,
    /// So many of the same sort stand before it. What stands elsewhere than on the
    /// track has no such place.
    place: union(enum) { channel, device: usize, elsewhere },
    /// The rack that the pad belongs to has the place then.
    pad: ?u8 = null,
};
pub fn roleOf(s: *const Session, id: u32, strip_: usize) ?Role {
    const m = s.patch.find(id) orelse return null;
    if (m.parent != 0) {
        const pads = s.roleOf(m.parent, strip_) orelse return null;
        return .{ .nature = .of(m), .place = pads.place, .pad = m.pad };
    }
    const nature = Module.Nature.of(m);
    if (s.stripOf(id) != strip_) return .{ .nature = nature, .place = .elsewhere };
    if (m == s.strips.items[strip_].channel) return .{ .nature = nature, .place = .channel };
    var n: usize = 0;
    for (s.places.items) |p| {
        if (p.id == id) break;
        n += @intFromBool(p.owner == s.strips.items[strip_].module.id and s.patch.find(p.id).?.is(&nature));
    }
    return .{ .nature = nature, .place = .{ .device = n } };
}
/// The module that has a role on a track.
pub fn inRole(s: *const Session, r: *const Role, strip_: usize) ?u32 {
    const x = &s.strips.items[strip_];
    const nature = if (r.pad == null) r.nature else Module.Nature{ .kind = .drums };
    const id = switch (r.place) {
        .elsewhere => return null,
        .channel => x.channel.id,
        .device => |before| blk: {
            var n = before;
            break :blk for (s.places.items) |p| {
                if (p.owner != x.module.id or !s.patch.find(p.id).?.is(&nature)) continue;
                if (n == 0) break p.id;
                n -= 1;
            } else return null;
        },
    };
    const pad = s.patch.onPad(id, r.pad orelse return id) orelse return null;
    return if (pad.is(&r.nature)) pad.id else null;
}
/// What stands on a track in the place of a module of another one: its channel,
/// the first device of a kind for the first one, and the same synth on a pad.
pub fn counterpart(s: *const Session, id: u32, from: usize, to: usize) ?u32 {
    const r = s.roleOf(id, from) orelse return null;
    return if (r.place == .elsewhere) id else s.inRole(&r, to);
}
pub fn removeClip(s: *Session) void {
    if (s.time.open) |id| Timeline.remove(s, id) else if (!s.time.front) s.remove(s.open);
}
pub fn remove(s: *Session, spot: Spot) void {
    const c = s.at(spot) orelse return;
    const x = &s.strips.items[spot.strip];
    if (x.launched == spot.scene) s.stop(spot.strip);
    x.clips[spot.scene] = null;
    s.discard(c);
}
/// To an empty place. On its own track it keeps playing, and what is recorded
/// into it goes on.
pub fn moveClip(s: *Session, from: Spot, to: Spot) !void {
    const c = s.at(from) orelse return;
    if (s.at(to) != null) return;
    if (c.recording()) return error.Recording;
    const sort = s.strips.items[to.strip].sort();
    if (s.strips.items[from.strip].sort() != sort) return needs(sort);
    const plays = s.strips.items[from.strip].launched == from.scene;
    if (from.strip != to.strip) {
        if (Recorder.runOf(s, c.id()) != null) Recorder.end(s, from);
        if (plays) s.stop(from.strip);
    }
    s.adapt(c, from.strip, to.strip);
    s.strips.items[from.strip].clips[from.scene] = null;
    s.strips.items[to.strip].clips[to.scene] = c;
    if (plays and from.strip == to.strip) s.strips.items[to.strip].launched = to.scene;
    if (s.applyRow(to, c) and s.strips.items[to.strip].launched == to.scene) s.hand(to.strip, c);
    s.show(to);
}
/// From the next bar on, or right away if the song stands still. One that plays
/// already only gets its knobs back, unless it plays once and is over.
pub fn launch(s: *Session, spot: Spot) void {
    const c = s.at(spot) orelse return s.stop(spot.strip);
    if (s.strips.items[spot.strip].launched == spot.scene and !s.waits(spot.strip)) {
        Hands.regain(s, c.curves());
        if (s.done(spot)) s.strips.items[spot.strip].module.state.tape.again.store(true, .release);
    }
    s.strips.items[spot.strip].launched = spot.scene;
    _ = s.applyRow(spot, c);
    s.hand(spot.strip, c);
    s.engine.perform(true);
}
/// A click at the left of a place. Its clip starts, and one that is recorded
/// ends with the bar. An armed track records into an empty place, any other
/// falls silent. Whoever leads others does it for all of them.
pub fn press(s: *Session, spot: Spot) !void {
    if (s.at(spot)) |c| {
        if (c.recording() or Recorder.runOf(s, c.id()) != null) return Recorder.end(s, spot);
    } else if (s.strips.items[spot.strip].armed) return Recorder.start(s, spot);
    Groups.launch(s, spot);
}
/// The timeline does not come back by itself.
pub fn stop(s: *Session, i: usize) void {
    s.strips.items[i].launched = null;
    s.strips.items[i].away = s.lined(i);
    s.hand(i, null);
}
pub fn stopAll(s: *Session) void {
    s.engine.cancelSceneTempo();
    for (0..s.strips.items.len) |i| s.stop(i);
}
/// A row override can explicitly choose Auto to keep an original four-lane clip.
pub fn assignedRole(s: *const Session, i: usize, scene: usize) LaneRole {
    const x = &s.strips.items[i];
    return x.roles[scene] orelse x.role;
}

/// Representative lane for the overview. Auto never silences other lanes.
pub fn roleFor(s: *const Session, i: usize, scene: usize) LaneRole {
    const x = &s.strips.items[i];
    const assigned = s.assignedRole(i, scene);
    if (assigned != .auto or x.sort() != .midi) return assigned;
    if (x.clips[scene]) |c| {
        const active = ~c.body.notes.clip.silent;
        if (@popCount(active) == 1) return .of(@intCast(@ctz(active)));
    }
    const off = s.unheard(i);
    if (off == 0b0111) return .drums;
    return .of(if (off >> x.keys & 1 == 0) x.keys else 0);
}

pub fn setRole(s: *Session, i: usize, scene: ?usize, role: ?LaneRole) void {
    const x = &s.strips.items[i];
    if (x.sort() != .midi) return;
    if (scene) |n| {
        x.roles[n] = role;
        s.syncScene(n);
    } else {
        x.role = role orelse .auto;
        for (x.clips, 0..) |entry, n| {
            const c = entry orelse continue;
            if (s.applyRow(.{ .strip = i, .scene = n }, c) and x.launched == n) s.hand(i, c);
        }
    }
}

/// A rack can listen to ALL, a dedicated lane, or just one patched output.
pub fn outputLane(s: *const Session, i: usize, wanted: u2) u2 {
    const id = s.strips.items[i].module.id;
    var connected: u4 = 0;
    for (s.patch.cables.items) |cord| {
        if (cord.muted or cord.from != id) continue;
        if (cord.output == Track.all and stackDestination(s.patch.find(cord.to).?)) continue;
        if (cord.output == Track.all or cord.output == Track.first_lane + @as(usize, wanted)) return wanted;
        if (cord.output >= Track.first_lane and cord.output < Track.first_lane + Track.lanes)
            connected |= @as(u4, 1) << @intCast(cord.output - Track.first_lane);
    }
    if (wanted != Track.drum_lane) connected &= 0b0111;
    return if (connected != 0) @intCast(@ctz(connected)) else wanted;
}

fn applyRow(s: *const Session, spot: Spot, slot_: *Slot) bool {
    if (slot_.body != .notes) return false;
    const changed_ = s.scene_settings[spot.scene].apply(slot_, &s.chords);
    const c = &slot_.body.notes.clip;
    const was = c.generator_route;
    const role = if (c.sequencer) s.clipRole(spot.strip, spot.scene) else s.assignedRole(spot.strip, spot.scene);
    if (role.lane()) |l| {
        const output = s.outputLane(spot.strip, l);
        if (was) |before| if (before.lane == l and before.output == output) return changed_;
        c.generator_route = .{ .lane = l, .output = output, .previous = if (was) |before| before.previous else c.silent };
        if (was == null or was.?.lane != l) c.silent = ~(@as(u4, 1) << l);
    } else if (was) |before| {
        c.silent = before.previous;
        c.generator_route = null;
    } else return changed_;
    c.version +%= 1;
    return true;
}

pub fn setScene(s: *Session, scene: usize, settings: Scene) void {
    if (!settings.valid()) return;
    const before = s.scene_settings[scene];
    s.scene_settings[scene] = settings;
    if (!std.meta.eql(before.key, settings.key) or before.follow_chords != settings.follow_chords) s.syncScene(scene);
}

pub fn syncScene(s: *Session, scene: usize) void {
    for (s.strips.items, 0..) |*x, i| {
        const c = x.clips[scene] orelse continue;
        if (s.applyRow(.{ .strip = i, .scene = scene }, c) and x.launched == scene) s.hand(i, c);
    }
}

/// Reconcile edits to the chord track and clips brought in from other projects.
pub fn syncScenes(s: *Session) void {
    for (0..scenes) |scene| s.syncScene(scene);
    s.syncRoutes();
}
/// What is arranged follows a cable that takes another output of its track now, as
/// the clips of the grid do. Otherwise a part that plays for one output goes on
/// playing for the one that nobody listens to any more. Its key and chords stay as
/// they were arranged: those belong to the row, the output to the cables.
fn syncRoutes(s: *Session) void {
    Timeline.remake(s, @as(*const Session, s), struct {
        fn concerns(x: *const Session, c: *const Slot, i: usize) bool {
            if (c.body != .notes) return false;
            const route = c.body.notes.clip.generator_route orelse return false;
            return x.outputLane(i, route.lane) != route.output;
        }
    }.concerns, struct {
        fn f(x: *const Session, c: *Slot, i: usize) bool {
            const clip = &c.body.notes.clip;
            clip.generator_route.?.output = x.outputLane(i, clip.generator_route.?.lane);
            clip.version +%= 1;
            return true;
        }
    }.f) catch {};
}

/// A row with only settings is in use, even if it has no clips.
pub fn unusedScene(s: *const Session, scene: usize) ?usize {
    return for (1..scenes) |offset| {
        const n = (scene + offset) % scenes;
        if (!std.meta.eql(s.scene_settings[n], Scene{})) continue;
        for (s.strips.items) |*x| {
            if (x.clips[n] != null or x.roles[n] != null) break;
        } else break n;
    } else null;
}

/// Allocate the entire new row before publishing any of it.
pub fn duplicateScene(s: *Session, scene: usize) !usize {
    const dest = s.unusedScene(scene) orelse return error.TooManyClips;
    var copies: [max_strips]?*Slot = @splat(null);
    errdefer for (copies) |entry| if (entry) |c| s.discard(c);
    for (s.strips.items, 0..) |*x, i| {
        if (x.clips[scene]) |c| copies[i] = try s.twin(c);
    }
    for (s.strips.items, 0..) |*x, i| {
        x.clips[dest] = copies[i];
        x.roles[dest] = x.roles[scene];
    }
    s.setScene(dest, s.scene_settings[scene]);
    s.show(.{ .strip = s.open.strip, .scene = dest });
    return dest;
}

/// The whole row. A track without a clip there falls silent.
pub fn launchScene(s: *Session, scene: usize) void {
    const tempo = s.scene_settings[scene].tempo;
    s.engine.sceneTempo(tempo);
    // A tempo comes with a bar, and the clips of its row with it.
    if (tempo != null) s.forced = .bar;
    defer s.forced = null;
    for (s.strips.items, 0..) |*x, i| if (x.under == 0) s.launch(.{ .strip = i, .scene = scene });
}
/// The timeline has the track again, at once.
pub fn back(s: *Session, i: usize) void {
    s.strips.items[i].launched = null;
    s.strips.items[i].away = false;
    s.lead(i);
}
pub fn backAll(s: *Session) void {
    s.engine.cancelSceneTempo();
    for (0..s.strips.items.len) |i| if (s.astray(i)) s.back(i);
}
/// The timeline has something for a track, but that plays something else.
pub fn astray(s: *const Session, i: usize) bool {
    return s.lined(i) and !s.follows(i);
}
/// Whether what a track should play still waits for its bar.
pub fn waits(s: *const Session, i: usize) bool {
    if (s.follows(i)) return false;
    const x = &s.strips.items[i];
    const id = if (x.launched) |scene| x.clips[scene].?.id() else 0;
    return x.current()[0] != id;
}
pub fn dress(s: *Session) void {
    const c = s.slot() orelse return;
    c.clip.dress(.{ .id = c.style, .part = c.part, .alts = c.takes }, c.seed);
    s.commit();
}
pub fn newSeed(s: *Session) void {
    const c = s.slot() orelse return;
    c.seed = @truncate(chrono.music.random(c.seed, 77));
    s.dress();
}
pub fn nextStyle(s: *Session, by: i32) void {
    const c = s.slot() orelse return;
    const n: i32 = @intCast(std.enums.values(Style).len);
    // The first entry means no style at all.
    const now: i32 = @backingInt(c.style);
    c.style = std.enums.values(Style)[@intCast(1 + @mod(now - 1 + by, n - 1))];
    s.dress();
}
pub fn nextPart(s: *Session) void {
    const c = s.slot() orelse return;
    c.part = @fromBackingInt(@intCast((@as(usize, @backingInt(c.part)) + 1) % std.enums.values(Part).len));
    s.dress();
}
/// Another way to play one lane.
pub fn nextTake(s: *Session, i: usize) void {
    const c = s.slot() orelse return;
    c.takes[i] +%= 1;
    s.dress();
}
/// In sixteenths. Notes past the end are kept for when the clip grows again.
pub fn setLength(s: *Session, steps: i32) void {
    const x = s.opened() orelse return;
    if (x.recording() or Recorder.runOf(s, x.id()) != null) return;
    switch (x.body) {
        inline else => |*b| {
            const c = if (@TypeOf(b.*) == Notes) &b.clip else b;
            const want: u16 = @intCast(std.math.clamp(steps, 1, @TypeOf(c.*).max_steps));
            if (want == c.steps) return;
            c.steps = want;
            c.version +%= 1;
        },
    }
    s.commit();
}
pub fn toggleSequencer(s: *Session) void {
    const c = &(s.slot() orelse return).clip;
    c.sequencer = !c.sequencer;
    c.version +%= 1;
    s.commit();
}
/// Leaves a lane out of the sequence, or takes it back in.
pub fn toggleLane(s: *Session, i: usize) void {
    const c = &(s.slot() orelse return).clip;
    c.silent ^= @as(u4, 1) << @intCast(i);
    c.version +%= 1;
    s.commit();
}
/// Takes away what was played by hand, the wheels as well. The knobs of the rack
/// go on.
pub fn clearPlayed(s: *Session) void {
    const c = &(s.slot() orelse return).clip;
    c.count = 0;
    c.curves.dropWheels();
    s.commit();
}
/// Whether there is anything of that.
pub fn played(c: *const Clip) bool {
    return c.count > 0 or c.curves.firstKnob() > 0;
}
pub fn lane(s: *const Session) usize {
    return s.strip().keys;
}
pub fn nextLane(s: *Session) void {
    s.pickLane((s.lane() + 1) % Track.lanes);
}
pub fn pickLane(s: *Session, i: usize) void {
    s.strip().keys = @intCast(i);
    s.arm();
}
/// Something in the rack listens to the audio input, so the device has to run.
pub fn listens(s: *const Session) bool {
    if (s.engine.room.talk.load(.monotonic)) return true;
    for (s.patch.cables.items) |c| if (!c.muted and s.patch.find(c.from).?.kind == .input) return true;
    return Pigeons.listens(s);
}
/// The open track records, or something else does along the timeline.
pub fn recording(s: *const Session) bool {
    return s.capture or s.trail.state == .on or Recorder.running(s, s.open.strip) != null;
}
/// Records into the open clip, which starts if it does not play yet. A sound
/// goes to the first empty place from the open one on, and ends with the bar. Whoever
/// looks at the timeline records there.
pub fn record(s: *Session) !void {
    if (s.trail.state == .on) return Trail.end(s);
    if (s.time.front) {
        if (!s.recording()) return Trail.begin(s);
        // What has begun in the grid ends from here as well.
        if (Recorder.running(s, s.open.strip)) |spot| Recorder.end(s, spot);
        s.capture = false;
        return s.arm();
    }
    if (s.strip().sort() == .audio) {
        if (Recorder.running(s, s.open.strip)) |spot| return Recorder.end(s, spot);
        const scene = for (0..scenes) |k| {
            if (s.strip().clips[(s.open.scene + k) % scenes] == null) break (s.open.scene + k) % scenes;
        } else return error.TooManyClips;
        return Recorder.start(s, .{ .strip = s.open.strip, .scene = scene });
    }
    if (!s.capture) {
        if (s.strip().sort() != .midi) return error.NeedsMidi;
        try s.newClip(s.open);
        Timeline.countIn(s);
        if (s.strip().launched != s.open.scene) s.launch(s.open);
        s.engine.perform(true);
    }
    s.capture = !s.capture;
    s.arm();
}
/// Records into the open sound clip, each time around another take, until this is
/// called again. An empty place gets its first one.
pub fn recordTakes(s: *Session) !void {
    if (s.strip().sort() != .audio) return error.NeedsAudio;
    if (Recorder.running(s, s.open.strip)) |spot| return Recorder.end(s, spot);
    if (s.time.front) return error.OnlyInGrid;
    if (s.at(s.open) == null) return Recorder.start(s, s.open);
    return Recorder.roll(s, s.open);
}
/// One beat at this second. From the second one on they make the tempo.
pub fn tap(s: *Session, at_second: f64) void {
    if (s.engine.follow.load(.monotonic)) return;
    const x = &s.taps;
    if (x.count > 0) {
        const last = at_second - x.at[x.count - 1];
        // A finger that shakes.
        if (last >= 0 and last < 0.12) return;
        const mean = if (x.count > 1) (x.at[x.count - 1] - x.at[0]) / @as(f64, @floatFromInt(x.count - 1)) else last;
        if (last < 0 or last > 2) x.count = 0 else if (@abs(last - mean) > mean / 3) {
            // This is another beat. It began with the tap before.
            x.at[0] = x.at[x.count - 1];
            x.count = 1;
        } else if (x.count == x.at.len) {
            std.mem.copyForwards(f64, x.at[0 .. x.at.len - 1], x.at[1..]);
            x.count -= 1;
        }
    }
    x.at[x.count] = at_second;
    x.count += 1;
    if (x.count < 2) return;
    const tempo = 60 * @as(f64, @floatFromInt(x.count - 1)) / (x.at[x.count - 1] - x.at[0]);
    Timeline.performTempo(s, Timeline.tempoHere(s), @round(tempo));
}
/// Files what was recorded since the last call. True if there was anything.
pub fn collect(s: *Session) bool {
    var any = false;
    // The one that leads has stopped the song.
    if (s.capture and !s.engine.playing.load(.monotonic)) {
        s.capture = false;
        s.arm();
        any = true;
    }
    any = s.tend() or any;
    Recorder.adjust(s);
    Chronicle.listen(s);
    Trail.listen(s);
    any = Scribe.collect(s) or any;
    any = Trail.follow(s) or any;
    return Chronicle.follow(s) or any;
}
/// Does what the clips say comes after them. True if another one was chosen.
pub const follow = Follow.tend;
/// Looks after the plug-ins. True if a knob has moved. This may happen while
/// another thread launches the clips.
pub fn tend(s: *Session) bool {
    var any = false;
    for (s.patch.modules.items) |m| switch (m.state) {
        .plugin => |p| {
            any = p.watch(m) or any;
            if (!p.dealt) continue;
            p.dealt = false;
            s.history.learn(m);
            any = true;
        },
        // Lists that playback is done with.
        .track => |t| t.score.relay.collect(),
        .tape => |t| {
            t.score.relay.collect();
            t.deck.collect();
        },
        .protein => |p| p.collect(),
        else => {},
    };
    _ = Pigeons.tend(s);
    // Something looks further ahead than before. Without memory, it stays as it
    // was until the next change.
    if (s.patch.lateness() != s.engine.lateness) s.engine.publish(&s.patch) catch {};
    return any;
}
/// Several times a second: shares the tuning with the plug-ins and other programs, or goes
/// by theirs. `looks`: somebody wants to see how that stands. Says whether it has changed.
pub fn attune(s: *Session, looks: bool) bool {
    if (!Mts.available) return false;
    const wanted = looks or for (s.patch.modules.items) |m| switch (m.state) {
        .plugin => |p| if (p.entry) |e| if (e.id != .pd) break true,
        else => {},
    } else false;
    if (!Mts.tend(wanted, &s.tuning)) return false;
    s.engine.tune(&Mts.pitches(&s.tuning));
    return true;
}
/// Ticks since a clip began, or null while it does not play.
pub fn progress(s: *const Session, spot: Spot) ?f64 {
    return s.passed((s.at(spot) orelse return null).id());
}
/// The same for the clip with this number. That of a block began where it would have
/// if nothing of it was left out.
pub fn passed(s: *const Session, id: u32) ?f64 {
    const now = s.engine.where() orelse return null;
    const i = s.trackBy(id) orelse return null;
    const plays, const began = s.strips.items[i].current();
    if (plays != id) return null;
    const c = s.clipBy(id).?;
    const at_tick = @max(0, now - @as(f64, @floatFromInt(began)));
    // After its end, a clip that plays once does nothing any more.
    if (c.body == .sound and !c.body.sound.loop and at_tick >= @as(f64, @floatFromInt(c.length())) and Recorder.runOf(s, id) == null) return null;
    return at_tick;
}
pub fn where(s: *const Session) ?f64 {
    return s.passed((s.opened() orelse return null).id());
}
/// It has played once, as it should, and does not go round.
pub fn done(s: *const Session, spot: Spot) bool {
    const c = s.at(spot) orelse return false;
    return c.body == .sound and !c.recording() and s.engine.where() != null and s.strips.items[spot.strip].current()[0] == c.id() and s.progress(spot) == null;
}
/// Play and Stop. Only a recording has bars counted first.
pub fn toggle(s: *Session) void {
    const on = !s.engine.playing.load(.monotonic);
    if (!on) s.capture = false;
    s.arm();
    s.engine.click.count.store(0, .monotonic);
    s.engine.perform(on);
}
/// Whether the picture changes by itself: the song plays or a tail still sounds.
/// Free oscillators always run, so only the ends of the chain count.
pub fn busy(s: *const Session) bool {
    if (s.engine.playing.load(.monotonic) or s.engine.where() != null) return true;
    const loud = struct {
        fn f(m: *const Module) bool {
            return @as(f32, @bitCast(m.level.load(.monotonic))) > 0.002;
        }
    }.f;
    for (s.strips.items) |x| if (loud(x.module) or loud(x.channel)) return true;
    // A muted tuner or live voltage can change while the transport rests.
    for (s.patch.modules.items) |m| switch (m.kind) {
        .tuner => if (m.state.tuner.dirty.swap(false, .acquire)) return true,
        .midi_scope => if (m.state.events.changed()) return true,
        .pulse_follow => if (m.state.pulse_follow.changed()) return true,
        .cv_in => if (m.state.cv_in.changed()) return true,
        else => {},
    };
    return loud(s.out);
}
