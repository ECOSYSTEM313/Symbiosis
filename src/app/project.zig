//! Projects as files. A file is JSON, with modules and settings under their
//! names, so that it survives new modules and new knobs. Files can come from
//! anywhere, so nothing in them is trusted.
const std = @import("std");
const Timing = @import("../rack/meter.zig").Timing;
const synth = @import("synth");
const midi = @import("midi");
const Skin = @import("ui/theme/skin.zig");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Patch = @import("../rack/patch.zig");
const Label = @import("../rack/label.zig");
const WaveUser = @import("../rack/wave16_user.zig");
const SliceSource = @import("../rack/slicex4_source.zig");
const Bundle = @import("bundle.zig");
const Layout = @import("../performance/layout.zig");
const Track = @import("../rack/track.zig");
const ChronoPattern = @import("chrono_pattern.zig");
const Curves = Track.Curves;
const Tape = Module.Tape;
const ClipFx = @import("../rack/clip_fx.zig");
const Pins = Tape.Pins;
const Plugin = Module.Plugin;
const Sound = @import("sound.zig");
const Remote = Session.Remote;
const Timeline = Session.Timeline;
const Tempo = @import("../rack/tempo.zig");
const Groups = Session.Groups;
const Options = @import("options.zig");
const Drum = @import("../rack/drum.zig");
const Wolf = @import("drums").Wolf16;
const Own = Wolf.Own;
pub const extension = "symbiosis";
/// Audio tracks and returns came with the second one, the jacks and curves of
/// the wheels with the third, the lanes of the knobs with the fourth, the takes of
/// a sound clip with the fifth, the timeline with the sixth, the groups with the
/// seventh, more than sixteen tracks with the eighth, and with the ninth a tempo that
/// changes or is no whole number. The tenth has chords, and what a score says about
/// notes, and the eleventh lyrics. A song without them, or with
/// nothing on the timeline, is written as before, for whoever has an older program.
pub const version = sends_version;
const sends_version = 32; // Channel sends and return tracks E–P.
const tuned_version = 31; // Tunings.
const sided_version = 30; // Samplers with sounds of two sides.
const patched_version = 29; // Patches for Pure Data.
const bent_version = 28; // Decks whose songs do not keep their tempo, and clips stretched as a whole mix.
const vintage_version = 27; // Old equalizers in the channel and in the EQ devices.
const poly_version = 26; // Explicit note counts on the three integrated synths.
const wide_version = 25; // 256 tracks, wide interface routes and layered external instruments.
const desk_version = 24; // Channel preamp, EQ and links to their controls.
const scene_version = 23; // Scene launch settings and Chrono patterns.
const wiring_version = 22; // Muted cables and parameter CV inputs.
const voltage_version = 21; // CV In, CV Out and retired voltage inputs on Audio out.
const staged = 20; // Performance sets and their MIDI controls.
const ramped = 19; // Tempo ramps between points on the timeline.
const frozen_version = 18; // Tracks that are frozen below their own sound.
const packed_version = 17; // Samplers with a sound for every key.
const decked = 16; // Modular DJ decks.
const expressive_version = 15; // MPE member zones and per-note expression.
const faded = 14; // Timeline fades and crossfades.
const automated = 13; // Independent song automation.
const mixed = 12; // Mix memories, extended channel settings and Touch/Latch.
const words_first = 11;
const scored_first = 10;
const paced = 9;
const crowded = 8;
const gathered = 7;
const lined = 6;
const plain = 5;
/// No file has more blocks than this.
pub const most_blocks = 4 * Timeline.most;
/// Enough for a sample of full length in every module.
const max_size = 320 * 1024 * 1024;
/// The end of the name of the folder where the earlier versions of a project are.
pub const versions = " Versions";
/// The folder with the collected sounds of a song, and in there the list that tells
/// which file each of them is a copy of. Earlier versions name the old places still.
pub const sounds = " Sounds";
const list_name = "Collected.json";
const List = struct { symbiosis: u32 = 1, places: []const Moved = &.{} };

pub const File = struct {
    symbiosis: u32,
    tempo: f64,
    snap: bool = true,
    /// What the keys play on the open track. Now each track has one of its own.
    keys: u32 = 0,
    open: [2]u32 = .{ 0, 0 },
    output: u32,
    modules: []const Entry,
    /// From, output, to, input.
    cables: []const [4]u32,
    cable_settings: []const CableSetting = &.{},
    tracks: []const Column,
    remote: []const Control = &.{},
    mixes: []const Memory = &.{},
    /// How it is exported, by the names of the choices, and what the files are
    /// called then.
    @"export": []const Setting = &.{},
    export_name: []const u8 = "",
    timeline: ?Road = null,
    harmony: ?Harmony = null,
    tuning: ?Pitches = null,
    /// The words of the song.
    lyrics: []const u8 = "",
    /// When launched clips take over, if not with the bar.
    launch: ?Timing = null,
    /// What the macros lead.
    macros: []const Rein = &.{},
    surface: ?Surface = null,
    scene_settings: []const Session.Scene = &.{},
    /// The own skins that something in the song wears.
    skins: []const Skin.Text = &.{},
    pub const Surface = struct {
        bubble: bool = false,
        bubble_bank: u2 = 0,
        x: u16 = 1000,
        y: u16 = 0,
        banks: []const Bank = &.{},
    };
    pub const Bank = struct { name: []const u8 = "", slots: []const Binding = &.{} };
    pub const Binding = struct {
        slot: u8,
        kind: Layout.Kind = .knob,
        name: []const u8 = "",
        module: u32 = 0,
        pad: ?u32 = null,
        device: []const u8 = "",
        setting: []const u8 = "",
        parameter: ?u32 = null,
    };
    pub const jsonStringify = writeWiring;

    /// What only a sampling keyboard has is not written for other samplers.
    fn isLater(name: []const u8) bool {
        for ([_][]const u8{ "from", "to", "gain", "pan", "fixed", "layer", "same" }) |x| if (std.mem.eql(u8, name, x)) return true;
        return false;
    }
    /// What has only one side is written as it always was.
    fn brief(comptime T: type) fn (T, *std.json.Stringify) std.json.Stringify.Error!void {
        return struct {
            fn write(x: T, w: *std.json.Stringify) std.json.Stringify.Error!void {
                try w.beginObject();
                inline for (comptime std.meta.fieldNames(T)) |name| {
                    const there = if (comptime std.mem.startsWith(u8, name, "right")) @field(x, name).len > 0 else if (comptime T == Zone and isLater(name)) !std.meta.eql(@field(x, name), @field(T{ .name = "", .rate = 0, .pcm = "" }, name)) else true;
                    if (there) {
                        try w.objectField(name);
                        try w.write(@field(x, name));
                    }
                }
                try w.endObject();
            }
        }.write;
    }
    pub fn validateCables(f: *const File) !void {
        try validateWiring(f.cables, f.cable_settings, f.symbiosis >= wiring_version);
    }
    pub fn cable(f: *const File, index: usize) Patch.Cable {
        return cableAt(f.cables[index], f.cable_settings, index);
    }
    /// What the keys sound like. The steps of the scale are in cents, and a key that the
    /// map leaves out has no note.
    pub const Pitches = struct {
        name: []const u8 = "",
        steps: []const f64 = &.{},
        middle: u7 = 60,
        key: u7 = 69,
        hz: f64 = 440,
        first: u7 = 0,
        last: u7 = 127,
        map: []const ?u16 = &.{},
        again: u16 = 0,
    };
    /// The chords of the song, how long they go on before the first one comes again,
    /// and the key, by its tonic and the name of its scale, if somebody has chosen it.
    pub const Harmony = struct {
        long: u32,
        tonic: ?u4 = null,
        scale: []const u8 = "",
        chords: []const Chord = &.{},
        voices: u8 = 4,
        spacing: theory.voices.Lay = .close,
        bass: bool = true,
    };
    pub const Chord = struct { at: u32, root: u4, kind: []const u8, bass: ?u4 = null };
    pub const Memory = struct { slot: u8, module: u32, setting: []const u8, value: i32 };
    pub const Setting = struct { name: []const u8, value: i32 };
    pub const Entry = struct {
        id: u32,
        kind: []const u8,
        row: u16,
        track: u32 = 0,
        off: bool = false,
        settings: []const Setting,
        pads: []const Pad = &.{},
        plugin: ?Unit = null,
        sample: ?Sample = null,
        /// Raw mono float WAVs while gathered. Encoded, or hashed for sketches, by dressed().
        wave16: ?[2]?Wave = null,
        protein: ?[]const u8 = null,
        device: []const u8 = "",
        courier: ?Controller = null,
        widget: ?Widget = null,
        layer: u2 = 0,
        skin: []const u8 = "",
        /// What a voltage recorder has on its tape, in base 64.
        recorded: []const u8 = "",
        /// The premade module that it is a part of. Without it, a song sounds the same.
        bundle: ?Bundle.Told = null,

        pub fn jsonStringify(x: Entry, w: *std.json.Stringify) std.json.Stringify.Error!void {
            try w.beginObject();
            inline for (comptime std.meta.fieldNames(Entry)) |name| {
                if ((!std.mem.eql(u8, name, "courier") or x.courier != null) and
                    (!std.mem.eql(u8, name, "widget") or x.widget != null) and
                    (!std.mem.eql(u8, name, "wave16") or x.wave16 != null) and
                    (!std.mem.eql(u8, name, "layer") or x.layer != 0) and
                    (!std.mem.eql(u8, name, "bundle") or x.bundle != null) and
                    (!std.mem.eql(u8, name, "skin") or x.skin.len > 0) and
                    (!std.mem.eql(u8, name, "recorded") or x.recorded.len > 0))
                {
                    try w.objectField(name);
                    try w.write(@field(x, name));
                }
            }
            try w.endObject();
        }
    };
    pub const Wave = struct {
        name: []const u8,
        norm: @import("../rack/wave16_table.zig").Norm,
        wav: []const u8,
    };
    /// Only the assignments travel with the song. The port and permission to send are local.
    pub const Controller = struct {
        channel: u4,
        slots: []const Assignment,
        title: []const u8 = "",
        accent: u32 = 0,

        pub fn jsonStringify(x: Controller, w: *std.json.Stringify) std.json.Stringify.Error!void {
            try w.beginObject();
            inline for (comptime std.meta.fieldNames(Controller)) |name| {
                if ((!std.mem.eql(u8, name, "title") or x.title.len != 0) and
                    (!std.mem.eql(u8, name, "accent") or x.accent != 0))
                {
                    try w.objectField(name);
                    try w.write(@field(x, name));
                }
            }
            try w.endObject();
        }
    };
    pub const Assignment = struct {
        mode: Module.Courier.Mode,
        number: u14,
        name: []const u8,
        pattern: []const u8,
        style: Module.Courier.Style = .knob,
        column: ?u3 = null,

        pub fn jsonStringify(x: Assignment, w: *std.json.Stringify) std.json.Stringify.Error!void {
            try w.beginObject();
            inline for (comptime std.meta.fieldNames(Assignment)) |name| {
                if ((!std.mem.eql(u8, name, "style") or x.style != .knob) and
                    (!std.mem.eql(u8, name, "column") or x.column != null))
                {
                    try w.objectField(name);
                    try w.write(@field(x, name));
                }
            }
            try w.endObject();
        }
    };
    /// Optional appearance and suggested input for an external instrument.
    pub const Widget = struct {
        name: []const u8 = "",
        color: u32 = 0,
        kit: bool = false,
        part: u8 = 0,
        pair: u8 = 0,
        pads: []const []const u8 = &.{},
    };
    /// What stands on the pad of a drum rack.
    pub const Pad = struct { pad: u32, kind: []const u8, settings: []const Setting, sample: ?Sample = null };
    /// A sound that was loaded into a sampler, squeezed and then in base 64.
    /// `data` is the sound in four bit blocks, and `pcm` the same in sixteen
    /// bits, which projects from before the sampler had models do not have.
    pub const Sample = struct {
        name: []const u8,
        rate: u32,
        samples: u32,
        data: []const u8,
        pcm: []const u8 = "",
        loop: ?[2]u32 = null,
        zones: []const Zone = &.{},
        /// The right side of a sampler's sound that has two, its blocks and its sixteen bits.
        right: []const u8 = "",
        right_pcm: []const u8 = "",
        pub const jsonStringify = brief(Sample);
        fn sided(x: *const Sample) bool {
            for (x.zones) |*z| if (z.right.len > 0) return true;
            return x.right.len > 0;
        }
    };
    /// One of many sounds of a sampler, in sixteen bits, and the keys and strengths that
    /// it is there for.
    pub const Zone = struct {
        name: []const u8,
        rate: u32,
        pcm: []const u8,
        loop: ?[2]u32 = null,
        low: u7 = 0,
        high: u7 = 127,
        soft: u7 = 1,
        loud: u7 = 127,
        root: f32 = 60,
        /// The other side of a sound that has two.
        right: []const u8 = "",
        /// For a sampling keyboard: the part that is heard, in frames, how loud it is and
        /// where it sounds, whether all keys play the same pitch, and with which others it
        /// sounds together.
        from: u32 = 0,
        to: u32 = 0,
        gain: f32 = 0,
        pan: f32 = 0,
        fixed: bool = false,
        layer: u2 = 0,
        /// The number of an earlier one that has the same sound.
        same: ?u32 = null,
        pub const jsonStringify = brief(Zone);
    };
    /// A plug-in, the settings behind the knobs, and its state in base 64.
    pub const Unit = struct {
        format: Plugin.Format = .unit,
        id: []const u8 = "",
        sort: Plugin.Entry.Sort = .effect,
        path: []const u8 = "",
        name: []const u8,
        knobs: []const ?u32,
        /// The settings that have a jack that tells them, and the names of the jacks
        /// that somebody has put on the panel.
        taps: []const ?u32 = &.{},
        ins: []const []const u8 = &.{},
        outs: []const []const u8 = &.{},
        state: []const u8,
        /// Its snapshots, in base 64. An empty one is none.
        shots: []const []const u8 = &.{},
        /// Optional for projects with parameter-only snapshots.
        shot_states: []const []const u8 = &.{},
        /// How the first files named Audio Units.
        type: ?u32 = null,
        subtype: ?u32 = null,
        maker: ?u32 = null,
        pub fn entry(u: *const Unit) !Plugin.Entry {
            var e = Plugin.Entry{ .id = undefined, .name = .from(u.name), .sort = u.sort, .path = u.path };
            if (u.type) |t| {
                e.id = .{ .unit = .{ .type = t, .subtype = u.subtype orelse 0, .maker = u.maker orelse 0 } };
                e.sort = if (t == Plugin.Unit.code("aumu")) .instrument else .effect;
            } else e.id = Plugin.Id.parse(u.format, u.id) orelse return error.NotAProject;
            return e;
        }
        /// Jacks of a later version are left out.
        fn face(u: *const Unit) Plugin.Face {
            var f = Plugin.Face.aimed(u.knobs);
            for (0..@min(f.taps.len, u.taps.len)) |k| f.taps[k] = u.taps[k];
            for ([_][]const []const u8{ u.ins, u.outs }, [_][]const Module.Port{ &Plugin.ins, &Plugin.outs }, 0..) |names, ports, output| for (names) |name| for (ports, 0..) |*port, i| {
                if (std.mem.eql(u8, port.name, name)) f.jacks.put(output == 1, i, true);
            };
            return f;
        }
    };
    /// `into` is the module of the track or the group that it belongs to.
    pub const Deck = struct {
        number: u3,
        settings: Tape.Deck.Settings,
        song: u64 = 0,
        path: []const u8 = "",
        pads: [8]?f64 = @splat(null),
        /// Where its beats are, if the song does not keep its tempo.
        pins: []const Pin = &.{},

        pub fn jsonStringify(x: Deck, w: *std.json.Stringify) std.json.Stringify.Error!void {
            try w.beginObject();
            inline for (comptime std.meta.fieldNames(Deck)) |field| {
                if (!std.mem.eql(u8, field, "pins") or x.pins.len > 0) {
                    try w.objectField(field);
                    try w.write(@field(x, field));
                }
            }
            try w.endObject();
        }
    };
    pub const Column = struct {
        deck: ?Deck = null,
        module: u32,
        channel: u32,
        number: u32,
        send: u32 = 0,
        name: []const u8 = "",
        made: ?[]const u8 = null,
        launched: ?u32 = null,
        keys: ?u32 = null,
        from: ?From = null,
        mode: []const u8 = "read",
        clips: []const Clip,
        line: ?Laid = null,
        away: bool = false,
        group: bool = false,
        into: u32 = 0,
        under: u32 = 0,
        folded: bool = false,
        stem: ?[]const u8 = null,
        chrono_roles: ?struct { song: Session.LaneRole = .auto, rows: [Session.scenes]?Session.LaneRole = @splat(null) } = null,

        pub fn jsonStringify(x: Column, w: *std.json.Stringify) std.json.Stringify.Error!void {
            try w.beginObject();
            inline for (comptime std.meta.fieldNames(Column)) |field| {
                if (!std.mem.eql(u8, field, "chrono_roles") or x.chrono_roles != null) {
                    try w.objectField(field);
                    try w.write(@field(x, field));
                }
            }
            try w.endObject();
        }
    };
    /// What a track has on the timeline. The clips have no scene there, and blocks
    /// that have one in common show the same until somebody changes one of them.
    pub const Laid = struct { clips: []const Clip, blocks: []const Block };
    /// Ticks: where it begins, how long it is, and how much of its clip is left out
    /// before that. `away` tells that the track is silent all the same.
    pub const Block = struct {
        clip: u32,
        at: i64,
        long: i64,
        from: i64 = 0,
        edges: ?Timeline.Edges = null,
        /// Keep the original representation for projects without block fades.
        pub fn jsonStringify(b: Block, w: *std.json.Stringify) std.json.Stringify.Error!void {
            try w.beginObject();
            inline for (.{ "clip", "at", "long", "from" }) |field| {
                try w.objectField(field);
                try w.write(@field(b, field));
            }
            if (b.edges) |edges| {
                try w.objectField("edges");
                try w.write(edges);
            }
            try w.endObject();
        }
    };
    /// Where the timeline begins, what is played round and round, and the names of
    /// some places. With `punch`, only what is played inside of the loop is written.
    /// And the metronome: whether it is on, the bars it counts, and its level.
    pub const Road = struct {
        start: i64 = 0,
        loop: [2]i64,
        looping: bool = false,
        punch: bool = false,
        marks: []const Mark = &.{},
        click: bool = false,
        count: u8 = 0,
        click_level: i8 = 0,
        automation: []const Lane = &.{},
        meters: []const Timeline.Meter.Point = &.{},
        tempos: []const Turn = &.{},
        set_list: ?Set = null,
        auto_fade: bool = false,

        // Ordinary songs keep the same bytes, including their version hashes.
        pub fn jsonStringify(t: Road, w: *std.json.Stringify) std.json.Stringify.Error!void {
            try w.beginObject();
            inline for (comptime std.meta.fieldNames(Road)) |name| {
                if ((!std.mem.eql(u8, name, "set_list") or t.set_list != null) and (!std.mem.eql(u8, name, "auto_fade") or t.auto_fade)) {
                    try w.objectField(name);
                    try w.write(@field(t, name));
                }
            }
            try w.endObject();
        }
    };
    pub const Set = struct { last: u32 = 0, sections: []const Section };
    pub const Section = struct {
        id: u32,
        at: i64,
        title: []const u8 = "",
        key: []const u8 = "",
        cue: []const u8 = "",
        count: u8 = 0,
        transition: Timeline.SetList.Transition = .through,
        backup: u32 = 0,
    };
    /// A ramp reaches this tempo at this tick, starting at the preceding point.
    pub const Turn = struct {
        at: i64,
        bpm: f64,
        ramp: bool = false,

        /// Keep step-only tempo maps byte-for-byte compatible with earlier songs.
        pub fn jsonStringify(t: Turn, w: *std.json.Stringify) std.json.Stringify.Error!void {
            try w.beginObject();
            try w.objectField("at");
            try w.write(t.at);
            try w.objectField("bpm");
            try w.write(t.bpm);
            if (t.ramp) {
                try w.objectField("ramp");
                try w.write(true);
            }
            try w.endObject();
        }
    };
    pub const Mark = struct { at: i64, name: []const u8 = "" };
    /// The MIDI device that plays a track, or all of them, on one channel or on all.
    pub const From = struct {
        device: ?[]const u8 = null,
        always: bool = true,
        channel: u32 = 0,
        zone: midi.Mpe.Zone = .{},
        pub fn jsonStringify(x: From, w: *std.json.Stringify) std.json.Stringify.Error!void {
            try w.beginObject();
            inline for (comptime std.meta.fieldNames(From)) |name| {
                if (!std.mem.eql(u8, name, "zone") or x.zone.mode != .off) {
                    try w.objectField(name);
                    try w.write(@field(x, name));
                }
            }
            try w.endObject();
        }
    };
    pub const Gesture = struct {
        note: u32,
        member: midi.Mpe.Member,
        release: u7,
        points: []const midi.Mpe.Point,
    };
    pub const Clip = struct {
        scene: u32 = 0,
        name: []const u8 = "",
        steps: u16,
        /// What comes after it in the grid.
        then: ?Session.Follow.Then = null,
        /// When a launch of it takes over.
        launch: ?Timing = null,
        /// Those with the same number stay the same.
        link: ?u32 = null,
        /// On a MIDI track.
        style: []const u8 = "techno",
        seed: u16 = 0,
        part: []const u8 = "main",
        takes: [Track.lanes]u2 = @splat(0),
        generator_keys: [2]?Session.Scene.Key = @splat(null),
        chrono: ?ChronoPattern = null,
        generator_route: ?Track.Clip.Route = null,
        favorites: ?Track.Favorites = null,
        /// A timeline leaf is independent of subsequent edits to its source row.
        arranged: ?struct { key: Session.Scene.Key, chords: ?Harmony = null } = null,
        sequencer: bool = false,
        silent: u4 = 0,
        /// Start and length in ticks, lane, pitch, velocity.
        notes: []const [5]u32 = &.{},
        /// What a tracker wrote on some of them: which note, chance, hits, sample start,
        /// backwards and column.
        cells: []const [6]u32 = &.{},
        /// Note number, loop condition and shared probability group.
        locks: []const [2]u32 = &.{},
        conditions: []const [3]u32 = &.{},
        /// What a score says about some of them: which note, how it is touched, and
        /// whether it is written as a sharp or a flat.
        touches: []const [3]u32 = &.{},
        /// What is sung on some of them.
        words: []const Sung = &.{},
        /// The meter that the score counts in, and whether its eighths swing.
        meter: u3 = 0,
        swing: bool = false,
        wheels: []const Wheel = &.{},
        knobs: []const Lane = &.{},
        /// On an audio track.
        sound: ?Audio = null,
        expression: []const Gesture = &.{},
        fn usesScene(x: *const Clip) bool {
            return x.chrono != null or x.generator_route != null or x.favorites != null or x.arranged != null or x.generator_keys[0] != null or x.generator_keys[1] != null;
        }
        pub fn jsonStringify(x: Clip, w: *std.json.Stringify) std.json.Stringify.Error!void {
            try w.beginObject();
            inline for (comptime std.meta.fieldNames(Clip)) |name| {
                const include = if (comptime std.mem.eql(u8, name, "generator_keys"))
                    x.generator_keys[0] != null or x.generator_keys[1] != null
                else if (comptime std.mem.eql(u8, name, "chrono"))
                    x.chrono != null
                else if (comptime std.mem.eql(u8, name, "generator_route"))
                    x.generator_route != null
                else if (comptime std.mem.eql(u8, name, "favorites"))
                    x.favorites != null
                else if (comptime std.mem.eql(u8, name, "then"))
                    x.then != null
                else if (comptime std.mem.eql(u8, name, "launch"))
                    x.launch != null
                else if (comptime std.mem.eql(u8, name, "link"))
                    x.link != null
                else if (comptime std.mem.eql(u8, name, "arranged"))
                    x.arranged != null
                else
                    !std.mem.eql(u8, name, "expression") or x.expression.len > 0;
                if (include) {
                    try w.objectField(name);
                    try w.write(@field(x, name));
                }
            }
            try w.endObject();
        }
    };
    /// How a wheel moves, by its number in MIDI. After those come the pressure and
    /// the pitch bend, and the pressure may be that of a single key. Its corners
    /// have a tick and a value, from 0 to 8192 or from -8192. A third number says
    /// how the line is bent that begins there.
    pub const Wheel = struct { lane: u2, number: u8, key: ?u7 = null, corners: Corners };
    /// Which note, its syllable, and what comes behind that.
    pub const Sung = struct { note: u32, text: []const u8, after: u2 = 0 };
    pub const Corners = []const []const i32;
    /// How a knob of the rack moves, by its name. What stands on a pad goes by its
    /// rack. The values go from 0 to 8192, one end of the knob to the other.
    pub const Lane = struct {
        module: u32,
        pad: ?u32 = null,
        setting: []const u8,
        corners: Corners,
        choice_max: ?i32 = null,
        pub const jsonStringify = writeTarget;
    };
    /// A control of a MIDI device, and what it turns. What stands on a pad goes by
    /// its rack, and `index` is a scene, a lane or the number of a take.
    pub const Control = struct {
        device: []const u8 = "",
        input: ?i32 = null,
        manual: bool = false,
        xl_template: ?u4 = null,
        kind: []const u8,
        channel: u32,
        number: u32 = 0,
        top: u32 = 0,
        to: []const u8,
        module: u32 = 0,
        pad: ?u32 = null,
        setting: []const u8 = "",
        index: u32 = 0,
        low: f32 = 0,
        high: f32 = 1,
        way: []const u8 = "absolute",
        choice_max: ?i32 = null,
        pub const jsonStringify = writeTarget;
    };
    /// The macro `knob` of the module `from` leads a setting, from one share of its
    /// way to another. What stands on a pad goes by its rack.
    pub const Rein = struct {
        from: u32,
        knob: u32,
        module: u32,
        pad: ?u32 = null,
        setting: []const u8,
        low: f32 = 0,
        high: f32 = 1,
        bend: f32 = 0,
        choice_max: ?i32 = null,
        pub const jsonStringify = writeTarget;
    };
    /// Only scaled values for expanded menus need the original scale. Leave
    /// unrelated targets byte-for-byte unchanged for version comparisons.
    fn writeTarget(x: anytype, w: *std.json.Stringify) std.json.Stringify.Error!void {
        try w.beginObject();
        const T = if (@typeInfo(@TypeOf(x)) == .pointer) @TypeOf(x.*) else @TypeOf(x);
        inline for (comptime std.meta.fieldNames(T)) |name| {
            if (comptime std.mem.eql(u8, name, "input") or std.mem.eql(u8, name, "xl_template")) {
                if (@field(x, name)) |value| {
                    try w.objectField(name);
                    try w.write(value);
                }
            } else if (comptime std.mem.eql(u8, name, "manual")) {
                if (x.manual) {
                    try w.objectField(name);
                    try w.write(true);
                }
            } else if (!std.mem.eql(u8, name, "choice_max") or x.choice_max != null) {
                try w.objectField(name);
                try w.write(@field(x, name));
            }
        }
        try w.endObject();
    }
    /// The takes of a clip, how all of them are played, and where each section begins
    /// that one of them has: a tick and the number of the take, or 0 for silence.
    /// Before there were takes, a clip was a part of a single file.
    pub const Audio = struct {
        warp: []const u8,
        gain: i32 = 0,
        transpose: i32 = 0,
        cents: i32 = 0,
        reverse: bool = false,
        inverted: bool = false,
        fade_in: i32 = 0,
        fade_out: i32 = 0,
        shape: Tape.Fade = .linear,
        chop: i32 = 0,
        stop: i32 = 0,
        filter: i32 = 0,
        loop: bool = true,
        fade: u32 = 10,
        /// The highest number that one ever had.
        last: u32 = 0,
        takes: []const Take = &.{},
        parts: []const [2]u32 = &.{},
        path: []const u8 = "",
        from: u32 = 0,
        tempo: u32 = 12000,
    };
    /// A sound file, and where the clip begins in it.
    pub const Take = struct { path: []const u8, from: u32 = 0, tempo: u32 = 12000, number: u32 = 1, muted: bool = false, liked: bool = false, part: ?Part = null, pins: []const Pin = &.{} };
    /// A frame of the sound, and the frame that would be there if it were even.
    pub const Pin = struct { frame: i64, at: f64 };
    /// The file that this one was taken out of, the frame of that where it begins,
    /// and what it is: the voice, the bass, the drums or the rest.
    pub const Part = struct {
        of: []const u8,
        at: u32 = 0,
        what: []const u8,
        fn from(y: *const Tape.Sound) ?Part {
            const o = y.origin orelse return null;
            return .{ .of = o.sound.path, .at = o.from, .what = @tagName(o.stream) };
        }
        fn same(a: ?Part, b: ?Part) bool {
            const p = a orelse return b == null;
            const q = b orelse return false;
            return p.at == q.at and std.mem.eql(u8, p.of, q.of) and std.mem.eql(u8, p.what, q.what);
        }
    };
};

/// How much of a project is written: all of it, or a sketch that only tells
/// whether two of them are the same, and what differs. In place of samples and of
/// the states of plug-ins that has a digest, and it leaves out what is selected
/// and what plays.
const Extent = enum {
    whole,
    sketch,
    fn data(extent: Extent, a: std.mem.Allocator, bytes: []const u8) ![]const u8 {
        if (extent == .sketch) return digestOf(a, bytes);
        const text = try a.alloc(u8, std.base64.standard.Encoder.calcSize(bytes.len));
        return std.base64.standard.Encoder.encode(text, bytes);
    }
};
const mark = '#';
fn digestOf(a: std.mem.Allocator, bytes: []const u8) ![]const u8 {
    return std.fmt.allocPrint(a, "{c}{x}", .{ mark, std.hash.Wyhash.hash(0, bytes) });
}
/// The same for data as it is written in a file, whole or sketched.
pub fn digest(a: std.mem.Allocator, data: []const u8) ![]const u8 {
    if (data.len > 0 and data[0] == mark) return data;
    return digestOf(a, try decode(a, data));
}
fn settingsOf(a: std.mem.Allocator, s: *const Session, m: *const Module) ![]File.Setting {
    const settings = try a.alloc(File.Setting, m.params.len);
    for (settings, m.about.params, 0..) |*x, spec, i| x.* = .{ .name = spec.name, .value = s.hands.standing(m, i) };
    return settings;
}
fn unitOf(a: std.mem.Allocator, s: *const Session, m: *const Module) !?File.Unit {
    if (m.kind != .plugin) return null;
    const p = m.state.plugin;
    const e = if (p.entry) |*x| x else return null;
    const f = p.face();
    var shots: std.ArrayList([]const u8) = .empty;
    for (0..Plugin.corners) |k| if (p.has(k)) {
        while (shots.items.len < k) try shots.append(a, "");
        try shots.append(a, try p.shotOf(a, k));
    };
    var states: std.ArrayList([]const u8) = .empty;
    for (p.shot_states, 0..) |state, k| if (state.len > 0) {
        while (states.items.len < k) try states.append(a, "");
        try states.append(a, try a.dupe(u8, state));
    };
    return .{ .format = e.id, .id = try e.id.text(a), .sort = e.sort, .path = e.path, .name = e.name.text(), .knobs = try trimmed(a, &f.knobs, Plugin.plain), .taps = try trimmed(a, &f.taps, 0), .ins = try namesOf(a, &f.jacks, false), .outs = try namesOf(a, &f.jacks, true), .state = try p.saveForSong(a, !s.hush), .shots = shots.items, .shot_states = states.items };
}
/// Without the empty places at the end, but at least so many.
fn trimmed(a: std.mem.Allocator, all: []const ?u32, least: usize) ![]const ?u32 {
    var n = all.len;
    while (n > least and all[n - 1] == null) n -= 1;
    return a.dupe(?u32, all[0..n]);
}
/// Those that are not on every panel.
fn namesOf(a: std.mem.Allocator, jacks: *const Plugin.Jacks, output: bool) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (@as([]const Module.Port, if (output) &Plugin.outs else &Plugin.ins), 0..) |*port, i| if (jacks.has(output, i) and !Plugin.Jacks.always.has(output, i)) try out.append(a, port.name);
    return out.items;
}
fn sampleOf(a: std.mem.Allocator, m: *const Module) !?File.Sample {
    if (Session.convolver(m)) |c| {
        const x = c.latest orelse return null;
        return .{ .name = x.name(), .rate = x.rate, .samples = @intCast(x.frames), .data = x.pcm };
    }
    switch (m.state) {
        .slice_x4 => |unit| {
            // The slicer keeps both sides interleaved as float32, including
            // headroom and phase, without depending on the original file.
            const c = unit.source.load(.acquire) orelse return null;
            return .{ .name = c.name(), .rate = c.rate, .samples = @intCast(c.data.len), .data = try c.bytes(a) };
        },
        .sample_keys => |k| {
            const map = k.map.raw orelse return null;
            const zones = try a.alloc(File.Zone, map.zones.len);
            for (zones, map.zones, 0..) |*to, *z, i| {
                const same: ?u32 = for (map.zones[0..i], 0..) |*o, n| {
                    if (o.own == z.own) break @intCast(n);
                } else null;
                to.* = .{ .name = z.own.name(), .rate = @intFromFloat(z.own.sample.rate), .pcm = if (same == null) try pcmOf(a, z.own) else "", .right = if (z.own.right) |x| (if (same == null) try pcmOf(a, x) else "") else "", .loop = z.loop, .low = z.low, .high = z.high, .soft = z.soft, .loud = z.loud, .root = z.root, .from = z.from, .to = z.to, .gain = z.gain, .pan = z.pan, .fixed = z.fixed, .layer = z.layer, .same = same };
            }
            const own = map.zones[0].own;
            return .{ .name = own.name(), .rate = @intFromFloat(own.sample.rate), .samples = @intCast(own.sample.clean.len), .data = "", .zones = zones };
        },
        .wavetable => |b| {
            const t = b.mine.raw orelse return null;
            return .{ .name = t.name(), .rate = 48000, .samples = @intCast(t.bytes.len / 2), .data = t.bytes };
        },
        .granular, .grain => {
            const c = Session.clipOf(m) orelse return null;
            return .{ .name = c.name(), .rate = c.rate, .samples = @intCast(c.data.len), .data = c.bytes() };
        },
        else => {},
    }
    const w = Session.sampler(m) orelse return null;
    const own = w.latest orelse return null;
    if (w.pack.raw) |p| {
        const zones = try a.alloc(File.Zone, p.zones.len);
        for (zones, p.zones) |*to, *z| to.* = .{ .name = z.own.name(), .rate = @intFromFloat(z.own.sample.rate), .pcm = try pcmOf(a, z.own), .right = if (z.own.right) |x| try pcmOf(a, x) else "", .loop = z.own.loop, .low = z.low, .high = z.high, .soft = z.soft, .loud = z.loud, .root = z.root };
        return .{ .name = own.name(), .rate = @intFromFloat(own.sample.rate), .samples = @intCast(own.sample.data.len), .data = "", .zones = zones };
    }
    return .{ .loop = own.loop, .name = own.name(), .rate = @intFromFloat(own.sample.rate), .samples = @intCast(own.sample.data.len), .data = own.bytes, .pcm = own.pcm, .right = if (own.right) |r| r.bytes else "", .right_pcm = if (own.right) |r| r.pcm else "" };
}
/// Its sixteen bits, also where only the blocks were known.
fn pcmOf(a: std.mem.Allocator, own: *const Own) ![]const u8 {
    if (own.pcm.len > 0) return own.pcm;
    const out = try a.alloc(u8, 2 * own.sample.clean.len);
    for (own.sample.clean, 0..) |v, i| std.mem.writeInt(i16, out[2 * i ..][0..2], v, .little);
    return out;
}
fn loopIn(l: ?[2]u32, samples: usize) ?[2]u32 {
    const x = l orelse return null;
    return if (x[1] <= samples and x[0] < x[1]) x else null;
}
fn takePack(alloc: std.mem.Allocator, w: *Wolf, from: []const File.Zone) !void {
    if (from.len > Wolf.Pack.most or w.pack.raw != null) return error.NotAProject;
    var zones: [Wolf.Pack.most]Wolf.Zone = undefined;
    var n: usize = 0;
    defer for (zones[0..n]) |z| z.own.destroy();
    for (from) |*x| {
        const bytes = try decode(alloc, x.pcm);
        defer alloc.free(bytes);
        const own = Own.whole(alloc, x.name, x.rate, bytes) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
        errdefer own.destroy();
        if (x.right.len > 0) {
            const other = try decode(alloc, x.right);
            defer alloc.free(other);
            own.join(Own.whole(alloc, x.name, x.rate, other) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject) catch return error.NotAProject;
        }
        own.loop = loopIn(x.loop, own.sample.data.len);
        zones[n] = .{ .own = own, .low = x.low, .high = x.high, .soft = x.soft, .loud = x.loud, .root = std.math.clamp(x.root, 0, 127) };
        n += 1;
    }
    w.give(try .create(alloc, zones[0..n]));
}
/// What a sampling keyboard plays. Every sound is there once, however many zones have it.
fn takeMap(alloc: std.mem.Allocator, k: *Module.SampleKeys, from: []const File.Zone) !void {
    const Map = Module.SampleKeys.Map;
    if (from.len == 0 or from.len > Map.most or k.map.raw != null) return error.NotAProject;
    var zones: [Map.most]Map.Zone = undefined;
    var n: usize = 0;
    defer for (zones[0..n]) |z| z.own.destroy();
    for (from) |*x| {
        const own = if (x.same) |i| (if (i < n) zones[i].own.retain() else return error.NotAProject) else blk: {
            const left = try floatsOf(alloc, x.pcm);
            defer alloc.free(left);
            const right = if (x.right.len > 0) try floatsOf(alloc, x.right) else left;
            defer if (x.right.len > 0) alloc.free(right);
            if (right.len != left.len) return error.NotAProject;
            break :blk Own.light(alloc, x.name, x.rate, left, right) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
        };
        zones[n] = .{ .own = own, .low = x.low, .high = x.high, .soft = x.soft, .loud = x.loud, .root = x.root, .from = x.from, .to = x.to, .loop = x.loop, .gain = x.gain, .pan = x.pan, .fixed = x.fixed, .layer = x.layer };
        n += 1;
    }
    k.give(try .create(alloc, zones[0..n]));
}
fn floatsOf(alloc: std.mem.Allocator, pcm: []const u8) ![]f32 {
    const bytes = try decode(alloc, pcm);
    defer alloc.free(bytes);
    if (bytes.len % 2 != 0) return error.NotAProject;
    const out = try alloc.alloc(f32, bytes.len / 2);
    for (out, 0..) |*y, i| y.* = @as(f32, @floatFromInt(std.mem.readInt(i16, bytes[2 * i ..][0..2], .little))) / 32768;
    return out;
}
fn takeSample(alloc: std.mem.Allocator, m: *Module, sample: ?File.Sample) !void {
    const x = sample orelse return;
    if (m.state == .sample_keys) return takeMap(alloc, m.state.sample_keys, x.zones);
    if (m.state == .slice_x4) {
        const size = SliceSource.byteSize(x.rate, x.samples) catch return error.NotAProject;
        if (x.data.len != std.base64.standard.Encoder.calcSize(size) or
            x.zones.len != 0 or x.pcm.len != 0 or x.right.len != 0 or x.right_pcm.len != 0 or x.loop != null) return error.NotAProject;
        const raw = try decode(alloc, x.data);
        defer alloc.free(raw);
        const source = SliceSource.restore(m.alloc, x.name, x.rate, x.samples, raw) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
        m.state.slice_x4.source.store(source, .release);
        return;
    }
    if (Session.convolver(m)) |c| {
        const bytes = try decode(alloc, x.data);
        defer alloc.free(bytes);
        c.load(@import("fx").Fossil.Impulse.restore(alloc, x.name, x.rate, x.samples, bytes) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject);
        return;
    }
    if (Session.takesSound(m)) {
        const bytes = try decode(alloc, x.data);
        defer alloc.free(bytes);
        switch (m.state) {
            .wavetable => |b| {
                const t = synth.Table.restore(alloc, x.name, bytes) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
                if (b.mine.swap(t, .release)) |old| old.destroy();
            },
            .granular => |b| {
                const c = synth.Clip.restore(alloc, x.name, x.rate, x.samples, bytes) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
                if (b.mine.swap(c, .release)) |old| old.destroy();
            },
            .grain => |g| {
                const c = synth.Clip.restore(alloc, x.name, x.rate, x.samples, bytes) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
                errdefer c.destroy();
                try g.give(m, c);
            },
            else => unreachable,
        }
        return;
    }
    const w = Session.sampler(m) orelse return error.NotAProject;
    if (x.zones.len > 0) return takePack(alloc, w, x.zones);
    const bytes = try decode(alloc, x.data);
    defer alloc.free(bytes);
    const own = Own.restore(alloc, x.name, x.rate, x.samples, bytes) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
    errdefer own.destroy();
    own.loop = loopIn(x.loop, own.sample.data.len);
    if (x.pcm.len > 0) {
        const fine = try decode(alloc, x.pcm);
        defer alloc.free(fine);
        own.keep(fine) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
    }
    if (x.right.len > 0) {
        const other = try decode(alloc, x.right);
        defer alloc.free(other);
        const right = Own.restore(alloc, x.name, x.rate, x.samples, other) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
        own.join(right) catch return error.NotAProject;
        if (x.right_pcm.len > 0) {
            const fine = try decode(alloc, x.right_pcm);
            defer alloc.free(fine);
            right.keep(fine) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
        }
    }
    w.load(own);
}
/// The tape of a voltage recorder.
fn tapeOf(m: *const Module) ?[]f32 {
    return if (m.state == .bench) m.state.bench.tape() else null;
}
/// Nothing if nothing was recorded.
fn recordedOf(a: std.mem.Allocator, m: *const Module) ![]const u8 {
    const tape = tapeOf(m) orelse return "";
    for (tape) |x| {
        if (x != 0) break;
    } else return "";
    return Extent.data(.whole, a, std.mem.sliceAsBytes(tape));
}
fn decode(alloc: std.mem.Allocator, text: []const u8) ![]u8 {
    const decoder = std.base64.standard.Decoder;
    const out = try alloc.alloc(u8, decoder.calcSizeForSlice(text) catch return error.NotAProject);
    errdefer alloc.free(out);
    decoder.decode(out, text) catch return error.NotAProject;
    return out;
}
fn controllerOf(a: std.mem.Allocator, cfg: *const Module.Courier.Config) !File.Controller {
    if (cfg.accent > 0xffffff) return error.NotAProject;
    const slots = try a.alloc(File.Assignment, cfg.slots.len);
    for (slots, &cfg.slots) |*dest, *src| dest.* = .{
        .mode = src.mode,
        .number = src.number,
        .name = try a.dupe(u8, src.name.text()),
        .pattern = try a.dupe(u8, src.pattern.text()),
        .style = src.style,
        .column = src.column,
    };
    return .{ .channel = cfg.channel, .slots = slots, .title = try a.dupe(u8, cfg.title.text()), .accent = cfg.accent };
}
fn widgetOf(a: std.mem.Allocator, p: *const Module.Pigeon) !?File.Widget {
    const w = p.widget();
    if (w.empty()) return null;
    if (!w.valid()) return error.NotAProject;
    // Only keep the labels through the last named pad. Empty places matter.
    var n = w.pads.len;
    while (n > 0 and w.pads[n - 1].len == 0) n -= 1;
    const pads = try a.alloc([]const u8, n);
    for (pads, w.pads[0..n]) |*dest, *src| dest.* = try a.dupe(u8, src.text());
    return .{ .name = try a.dupe(u8, w.name.text()), .color = w.color, .kit = w.kit, .part = w.part, .pair = w.pair, .pads = pads };
}
/// A truncated name could point to a different device, or a shortened template send other bytes.
fn exactLabel(str: []const u8) !Label {
    const label = Label.from(str);
    if (!std.mem.eql(u8, label.text(), str)) return error.NotAProject;
    return label;
}
pub fn controllerConfig(e: *const File.Entry) !Module.Courier.Config {
    const saved = e.courier orelse return error.NotAProject;
    if (saved.accent > 0xffffff) return error.NotAProject;
    var cfg = Module.Courier.Config{
        .name = try exactLabel(e.device),
        .channel = saved.channel,
        .title = try exactLabel(saved.title),
        .accent = saved.accent,
    };
    if (saved.slots.len != cfg.slots.len) return error.NotAProject;
    for (&cfg.slots, saved.slots) |*dest, *src| dest.* = .{
        .mode = src.mode,
        .number = src.number,
        .name = try exactLabel(src.name),
        .pattern = try exactLabel(src.pattern),
        .style = src.style,
        .column = src.column,
    };
    return cfg;
}
pub fn widgetConfig(e: *const File.Entry) !Module.Pigeon.Widget {
    const saved = e.widget orelse return .{};
    if (Module.kindNamed(e.kind) != .pigeon) return error.NotAProject;
    var w = Module.Pigeon.Widget{
        .name = try exactLabel(saved.name),
        .color = saved.color,
        .kit = saved.kit,
        .part = saved.part,
        .pair = saved.pair,
    };
    if (!w.valid() or saved.pads.len > w.pads.len) return error.NotAProject;
    for (saved.pads, 0..) |pad, i| w.pads[i] = try exactLabel(pad);
    return w;
}
fn waveTables(m: *const Module) ?[2]?File.Wave {
    if (m.state != .wave16) return null;
    const user = &m.state.wave16.user;
    var pair: [2]?File.Wave = @splat(null);
    for (&pair, 0..) |*slot, i| {
        if (user.table(i) == null) continue;
        slot.* = .{ .name = user.name(i), .norm = user.norm(i), .wav = user.bytes(i) };
    }
    return if (pair[0] != null or pair[1] != null) pair else null;
}
fn takeWaveTables(m: *Module, pair: [2]?File.Wave) !void {
    if (m.state != .wave16 or (pair[0] == null and pair[1] == null)) return error.NotAProject;
    for (pair, 0..) |slot, lane| if (slot) |wave| {
        if (wave.name.len == 0 or wave.wav.len > std.base64.standard.Encoder.calcSize(WaveUser.max_bytes)) return error.NotAProject;
        _ = try exactLabel(wave.name);
        const bytes = try decode(m.alloc, wave.wav);
        defer m.alloc.free(bytes);
        if (bytes.len > WaveUser.max_bytes) return error.NotAProject;
        m.state.wave16.user.load(m.alloc, lane, wave.name, bytes, wave.norm) catch |err|
            return if (err == error.OutOfMemory) err else error.NotAProject;
    };
}
pub fn entryOf(a: std.mem.Allocator, s: *const Session, p: Session.Place) !File.Entry {
    const m = s.patch.find(p.id).?;
    var pads: std.ArrayList(File.Pad) = .empty;
    if (m.kind == .drums) for (0..Drum.pads) |i| if (s.patch.onPad(m.id, @intCast(i))) |x| {
        try pads.append(a, .{ .pad = @intCast(i), .kind = @tagName(x.kind), .settings = try settingsOf(a, s, x), .sample = try sampleOf(a, x) });
    };
    return .{
        .id = p.id,
        .kind = @tagName(m.kind),
        .row = p.row,
        .track = p.owner,
        .off = m.off.load(.monotonic),
        .settings = try settingsOf(a, s, m),
        .pads = pads.items,
        .plugin = try unitOf(a, s, m),
        .sample = try sampleOf(a, m),
        .wave16 = waveTables(m),
        .protein = if (m.state == .protein) try a.dupe(u8, m.state.protein.text.bytes) else null,
        .device = switch (m.state) {
            .pigeon => |pigeon| try a.dupe(u8, pigeon.name.text()),
            .courier => |c| try a.dupe(u8, c.config.name.text()),
            else => "",
        },
        .courier = if (m.state == .courier) try controllerOf(a, &m.state.courier.config) else null,
        .widget = if (m.state == .pigeon) try widgetOf(a, m.state.pigeon) else null,
        .layer = if (m.state == .pigeon) m.state.pigeon.layer else 0,
        .skin = try a.dupe(u8, m.skin.text()),
        .recorded = try recordedOf(a, m),
        .bundle = try Bundle.told(a, &p.bundle, m),
    };
}
/// Which numbers modules get: the next ones that are free, those of the project
/// that this is a copy of, or the ones in the file. What stands on a pad has none
/// there, and gets one above all others, of which this is the highest.
pub const Numbers = union(enum) { next, copy: *const Session, file: u32 };
/// The parts of a circuit scatter by its number, so a song only sounds the same
/// again if they keep them. And only then can one tell what has changed.
fn numbersOf(f: *const File, near: ?*const Session) Numbers {
    var top: u32 = if (near) |s| s.patch.last_id else 0;
    for (f.modules) |*e| {
        if (e.id == 0 or e.id >= 1 << 30) return .next;
        top = @max(top, e.id);
    }
    return .{ .file = top };
}
/// The module that an entry describes, on its row.
pub fn build(alloc: std.mem.Allocator, s: *Session, e: *const File.Entry, numbers: *Numbers) !*Module {
    const kind = Module.kindNamed(e.kind) orelse return error.NewerVersion;
    if (numbers.* != .next) s.patch.last_id = e.id - 1;
    const m = try s.put(kind, @min(e.row, Session.rows - 1), 0);
    if (e.plugin) |u| {
        if (kind != .plugin) return error.NotAProject;
        const state = try decode(alloc, u.state);
        defer alloc.free(state);
        if (s.drowsy) try m.state.plugin.rest(&try u.entry(), &u.face(), state) else try m.state.plugin.restore(m, &try u.entry(), &u.face(), state);
        for (u.shots[0..@min(u.shots.len, Plugin.corners)], 0..) |text, k| {
            const shot = try decode(alloc, text);
            defer alloc.free(shot);
            const extra = try decode(alloc, if (k < u.shot_states.len) u.shot_states[k] else "");
            defer alloc.free(extra);
            try m.state.plugin.takeShot(k, shot, extra);
        }
    }
    if (e.recorded.len > 0) {
        const tape = tapeOf(m) orelse return error.NotAProject;
        const bytes = try decode(alloc, e.recorded);
        defer alloc.free(bytes);
        if (bytes.len != std.mem.sliceAsBytes(tape).len) return error.NotAProject;
        @memcpy(std.mem.sliceAsBytes(tape), bytes);
        for (tape) |*x| if (!std.math.isFinite(x.*)) {
            x.* = 0;
        };
    }
    if (e.protein) |bytes| {
        if (m.state != .protein) return error.NotAProject;
        const text = try Module.Protein.Text.create(alloc, bytes);
        defer text.release();
        m.state.protein.restore(text) catch |x| return switch (x) {
            error.OutOfMemory => error.OutOfMemory,
            // It may come from a version that knows more blocks.
            error.Fault => error.NewerVersion,
            error.OtherSort => error.NotAProject,
        };
    }
    if (m.state == .pigeon) {
        m.state.pigeon.name = if (e.layer != 0) try exactLabel(e.device) else .from(e.device);
        m.state.pigeon.layer = e.layer;
        m.state.pigeon.setWidget(&try widgetConfig(e));
    } else if (e.layer != 0 or e.widget != null) return error.NotAProject;
    if (m.state == .courier) {
        m.state.courier.configure(try controllerConfig(e)) catch return error.NotAProject;
    } else if (e.courier != null) return error.NotAProject;
    if (e.wave16) |pair| try takeWaveTables(m, pair);
    try takeSample(alloc, m, e.sample);
    // All keys of a sampler had one pitch and one voice before it had these.
    if (kind == .wolf16) for ([_][]const u8{ "PITCH", "VOICES" }) |name| std.debug.assert(m.setNamed(name, 1));
    // It did not feel how hard a key is held.
    if (kind == .sh101) std.debug.assert(m.setNamed("PRESS", 0));
    if (kind == .wolf16) std.debug.assert(m.setNamed("TOUCH", 0));
    if (kind == .grain) std.debug.assert(m.setNamed("TOUCH", 0));
    // Files written with the original 16 pads did not have the GM switch.
    if (kind == .drums) m.set(Drum.legacy, 1);
    for (e.settings) |x| _ = m.setNamed(x.name, x.value);
    m.off.store(e.off and m.switches(), .monotonic);
    m.skin = .from(e.skin);
    if (e.bundle) |*b| s.places.items[s.places.items.len - 1].bundle = Bundle.heard(b, m);
    for (e.pads) |x| {
        const what = Module.kindNamed(x.kind) orelse return error.NewerVersion;
        if (kind != .drums or x.pad >= Drum.pads or Module.synthOf(what) == null or s.patch.onPad(m.id, @intCast(x.pad)) != null) return error.NotAProject;
        switch (numbers.*) {
            .next => {},
            .copy => |l| s.patch.last_id = l.patch.onPad(e.id, @intCast(x.pad)).?.id - 1,
            .file => |*top| {
                s.patch.last_id = top.*;
                top.* += 1;
            },
        }
        const voice = (try s.patch.setPad(m, @intCast(x.pad), what)).?;
        try takeSample(alloc, voice, x.sample);
        if (what == .wolf16) std.debug.assert(voice.setNamed("TOUCH", 0));
        for (x.settings) |y| _ = voice.setNamed(y.name, y.value);
    }
    return m;
}
/// One device with everything in it, for a file of its own.
const Preset = struct { symbiosis_preset: u32, device: File.Entry };
// Older readers clamp high channel numbers to an unrelated physical jack.
// Only require the new reader for a device which needs the wider routing.
fn wideRouting(m: *const Module) bool {
    return switch (m.kind) {
        .input => m.get(1) >= 16,
        .outward => m.get(0) >= 32,
        .cv_in => m.get(0) > 64,
        .pigeon => m.get(1) > 96 or m.get(6) != 0 or m.get(7) != 0,
        else => false,
    };
}
// An older reader would play a chord as one note, or let every held key
// through a patch that was explicitly limited. Default sounds stay portable.
fn needsPolyphony(m: *const Module) bool {
    switch (m.kind) {
        .sh101, .grain, .reef => {
            const i = Module.voiceIndex(m.kind).?;
            return m.get(i) != m.about.params[i].initial;
        },
        else => return false,
    }
}
/// Where the settings of the old equalizers begin in what already had an EQ.
fn vintageStart(kind: Module.Kind) ?usize {
    return switch (kind) {
        .channel => Module.Strip.vintage_start,
        .eq8 => 33,
        .eq3 => 8,
        else => null,
    };
}
// An older reader would leave out the model and play the clean EQ.
fn needsVintage(m: *const Module) bool {
    const first = vintageStart(m.kind) orelse return false;
    return m.get(first) != 0;
}
pub const preset_version = 5;
/// An older reader would play the left side alone.
fn sided(e: *const File.Entry) bool {
    if (e.sample) |*x| if (x.sided()) return true;
    for (e.pads) |*p| if (p.sample) |*x| if (x.sided()) return true;
    return false;
}
pub fn presetVersion(m: *const Module, e: ?*const File.Entry) u32 {
    return if (e != null and sided(e.?)) preset_version else if (needsVintage(m)) 4 else if (needsPolyphony(m)) 3 else if (wideRouting(m)) 2 else 1;
}
/// The caller frees the text.
pub fn writePreset(alloc: std.mem.Allocator, s: *const Session, id: u32) ![]u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const place = for (s.places.items) |p| {
        if (p.id == id) break p;
    } else return error.Gone;
    var e = try dressed(a, &try entryOf(a, s, place), .whole);
    e.id = 0;
    e.row = 0;
    e.track = 0;
    // The slot belongs to the track. An individual preset only supplies sound and routing.
    e.layer = 0;
    e.off = false;
    e.bundle = null;
    return std.json.Stringify.valueAlloc(alloc, Preset{ .symbiosis_preset = presetVersion(s.patch.find(id).?, &e), .device = e }, .{});
}
/// A device becomes what a file says, and tells which module it is then. A plug-in stays
/// the same one and only changes what is in it. Everything else is a new module in the
/// place of the old one, so that this can be undone.
pub fn takePreset(alloc: std.mem.Allocator, s: *Session, id: u32, text: []const u8) !u32 {
    const parsed = std.json.parseFromSlice(Preset, alloc, text, .{ .ignore_unknown_fields = true }) catch |e| return if (e == error.OutOfMemory) e else error.NoPreset;
    defer parsed.deinit();
    if (parsed.value.symbiosis_preset > preset_version) return error.NewerVersion;
    const e = &parsed.value.device;
    const old = s.patch.find(id) orelse return error.Gone;
    if (s.fixed(id) or old.parent != 0) return error.Gone;
    if (Module.kindNamed(e.kind) != old.kind) return error.OtherDevice;
    if (old.kind == .plugin) {
        const u = &(e.plugin orelse return error.NoPreset);
        const p = old.state.plugin;
        if (p.core == null) return if (p.asleep) error.PluginAsleep else error.PluginMissing;
        const whose = u.entry() catch return error.NoPreset;
        if (!whose.id.same(&p.entry.?.id)) return error.OtherPlugin;
        const state = decode(alloc, u.state) catch |x| return if (x == error.OutOfMemory) x else error.NoPreset;
        defer alloc.free(state);
        // The knobs come along, unless something moves one of them already. Then it would
        // move something else from now on.
        const settled = for (0..old.params.len) |i| {
            if (s.moved(old, i)) break true;
        } else false;
        // No jack goes, because it could have a cable.
        const jacks = p.shown_jacks;
        // Validate every attachment before changing the live device.
        var arena = std.heap.ArenaAllocator.init(alloc);
        defer arena.deinit();
        var shots: [Plugin.corners][]const u8 = undefined;
        var states: [Plugin.corners][]const u8 = undefined;
        for (&shots, &states, 0..) |*shot, *extra, k| {
            shot.* = try decode(arena.allocator(), if (k < u.shots.len) u.shots[k] else "");
            if (shot.len % 8 != 0) return error.NoPreset;
            extra.* = try decode(arena.allocator(), if (k < u.shot_states.len) u.shot_states[k] else "");
        }
        try p.take(old, &if (settled) p.face() else u.face(), state);
        p.shown_jacks.in.setUnion(jacks.in);
        p.shown_jacks.out.setUnion(jacks.out);
        for (shots, states, 0..) |shot, extra, k| try p.takeShot(k, shot, extra);
        if (!settled) for (e.settings) |x| {
            _ = old.setNamed(x.name, x.value);
        };
        return id;
    }
    const m = blk: {
        const last = s.patch.last_id;
        errdefer s.patch.last_id = last;
        const places = s.places.items.len;
        errdefer while (s.places.items.len > places) s.drop(s.places.items[s.places.items.len - 1].id);
        var numbers: Numbers = .next;
        break :blk build(alloc, s, e, &numbers) catch |x| return switch (x) {
            error.OutOfMemory, error.NewerVersion, error.TooManyModules => x,
            else => error.NoPreset,
        };
    };
    m.off.store(old.off.load(.monotonic), .monotonic);
    if (m.skin.len == 0) m.skin = old.skin;
    // It gets the place of the old one.
    _ = s.places.pop();
    try s.replace(old, m);
    return m.id;
}
/// Starts a plug-in that was left out when the song was opened, and tells which module
/// it is then. That one takes the place of the old one, so this can be undone.
pub fn wake(alloc: std.mem.Allocator, s: *Session, id: u32) !u32 {
    const old = s.patch.find(id) orelse return error.Gone;
    if (old.state != .plugin or !old.state.plugin.asleep) return id;
    const text = try writePreset(alloc, s, id);
    defer alloc.free(text);
    const parsed = try std.json.parseFromSlice(Preset, alloc, text, .{ .ignore_unknown_fields = true });
    defer parsed.deinit();
    const was = s.drowsy;
    s.drowsy = false;
    defer s.drowsy = was;
    const last = s.patch.last_id;
    errdefer s.patch.last_id = last;
    const places = s.places.items.len;
    errdefer while (s.places.items.len > places) s.drop(s.places.items[s.places.items.len - 1].id);
    var numbers: Numbers = .next;
    const m = try build(alloc, s, &parsed.value.device, &numbers);
    m.off.store(old.off.load(.monotonic), .monotonic);
    _ = s.places.pop();
    try s.replace(old, m);
    return m.id;
}
/// The first one that still waits for that.
pub fn sleeper(s: *const Session) ?*Module {
    return for (s.patch.modules.items) |m| {
        if (m.state == .plugin and m.state.plugin.asleep) break m;
    } else null;
}
/// Keep endpoints as four numbers. Only cables with edited controls need
/// another record, in the order in which their endpoints were written.
pub const CableSetting = struct {
    index: usize,
    muted: bool = false,
    depth: i16 = 100,

    fn apply(v: CableSetting, raw: [4]u32) Patch.Cable {
        return .{ .from = raw[0], .output = @intCast(raw[1]), .to = raw[2], .input = @intCast(raw[3]), .muted = v.muted, .depth = v.depth };
    }
};

fn keepSetting(a: std.mem.Allocator, list: *std.ArrayList(CableSetting), index: usize, c: Patch.Cable) !void {
    if (c.muted or c.depth != 100) try list.append(a, .{ .index = index, .muted = c.muted, .depth = c.depth });
}
fn needsWiring(cables: []const [4]u32, settings: []const CableSetting) bool {
    if (settings.len > 0) return true;
    for (cables) |c| if (c[3] >= Module.cv_base) return true;
    return false;
}
fn validateWiring(cables: []const [4]u32, settings: []const CableSetting, modern: bool) !void {
    // An out-of-range jack in an older file must not become a live control.
    if (!modern and needsWiring(cables, settings)) return error.NotAProject;
    for (cables) |c| if (c[1] > 255 or c[3] > 255) return error.NotAProject;
    for (settings, 0..) |v, i| {
        if (v.index >= cables.len or (i > 0 and settings[i - 1].index >= v.index)) return error.NotAProject;
        if (!v.apply(cables[v.index]).validDepth()) return error.NotAProject;
    }
}
/// Look up the controls before remapping module IDs or filtering tracks.
fn cableAt(raw: [4]u32, settings: []const CableSetting, index: usize) Patch.Cable {
    var lo: usize = 0;
    var hi = settings.len;
    while (lo < hi) {
        const mid = (lo + hi) / 2;
        const v = settings[mid];
        if (v.index == index) return v.apply(raw);
        if (v.index < index) lo = mid + 1 else hi = mid;
    }
    return (CableSetting{ .index = index }).apply(raw);
}
/// Keep hashes and compatibility for songs and chains with ordinary wiring.
fn writeWiring(x: anytype, w: *std.json.Stringify) std.json.Stringify.Error!void {
    const T = if (@typeInfo(@TypeOf(x)) == .pointer) @TypeOf(x.*) else @TypeOf(x);
    try w.beginObject();
    inline for (comptime std.meta.fieldNames(T)) |name| {
        const include = if (comptime std.mem.eql(u8, name, "cable_settings"))
            x.cable_settings.len > 0
        else if (comptime std.mem.eql(u8, name, "scene_settings"))
            x.scene_settings.len > 0
        else if (comptime std.mem.eql(u8, name, "surface"))
            x.surface != null
        else if (comptime std.mem.eql(u8, name, "tuning"))
            x.tuning != null
        else
            true;
        if (include) {
            try w.objectField(name);
            try w.write(@field(x, name));
        }
    }
    try w.endObject();
}

/// A portable rack includes internal wiring and links. The two endpoint IDs
/// stand for the new track and its channel. The destination mixer stays local.
const ChainPreset = struct {
    symbiosis_chain: u32,
    midi: bool,
    source: u32,
    channel: u32,
    keys: u2 = 0,
    made: ?[]const u8 = null,
    settings: []const File.Setting = &.{},
    devices: []const File.Entry,
    cables: []const [4]u32,
    cable_settings: []const CableSetting = &.{},
    macros: []const File.Rein = &.{},
    pub const jsonStringify = writeWiring;
};
pub fn writeChain(alloc: std.mem.Allocator, s: *const Session, id: u32) ![]u8 {
    const owner = for (s.places.items) |p| {
        if (p.id == id) break p.owner;
    } else return error.Gone;
    const i = for (s.strips.items, 0..) |*strip, k| {
        if (strip.module.id == owner) break k;
    } else if (owner == 0) s.strips.items.len else return error.Gone;
    const strip = if (i < s.strips.items.len and s.strips.items[i].sort().plays()) &s.strips.items[i] else null;
    const source = if (strip) |x| x.module.id else 0;
    const channel = s.goal(i).id;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var members: std.AutoHashMapUnmanaged(u32, void) = .empty;
    try members.put(a, source, {});
    try members.put(a, channel, {});
    var devices: std.ArrayList(File.Entry) = .empty;
    const row = for (s.places.items) |p| {
        if (p.id == channel) break p.row;
    } else return error.Gone;
    for (s.places.items) |p| {
        if (p.owner != owner or s.fixed(p.id)) continue;
        var e = try dressed(a, &try entryOf(a, s, p), .whole);
        e.row -|= row;
        e.track = 0;
        try devices.append(a, e);
        try members.put(a, p.id, {});
    }
    if (devices.items.len == 0) return error.NoPreset;
    var cables: std.ArrayList([4]u32) = .empty;
    var settings: std.ArrayList(CableSetting) = .empty;
    // Return, group and master effects can also be used on an audio track.
    if (strip == null) try cables.append(a, .{ 0, 0, s.head(i).id, 0 });
    for (s.patch.cables.items) |c| {
        if (members.contains(c.from) and members.contains(c.to)) {
            try keepSetting(a, &settings, cables.items.len, c);
            try cables.append(a, .{ c.from, c.output, c.to, c.input });
        }
    }
    var links: std.ArrayList(File.Rein) = .empty;
    for (try reinsOf(a, s)) |r| if (members.contains(r.from) and members.contains(r.module))
        try links.append(a, r);
    var chain_version: u32 = if (needsWiring(cables.items, settings.items)) 2 else 1;
    for (devices.items) |*e| {
        const m = s.patch.find(e.id).?;
        const least: u32 = if (sided(e)) 6 else if (needsVintage(m)) 5 else if (needsPolyphony(m)) 4 else if (e.layer != 0 or e.row >= 96 or wideRouting(m)) 3 else 1;
        chain_version = @max(chain_version, least);
    }
    const chain = ChainPreset{
        .symbiosis_chain = chain_version,
        .midi = strip != null and strip.?.sort() == .midi,
        .source = source,
        .channel = channel,
        .keys = if (strip) |x| x.keys else 0,
        .made = if (strip != null and strip.?.made != null) strip.?.made.?.word() else null,
        .settings = if (strip) |x| try settingsOf(a, s, x.module) else &.{},
        .devices = devices.items,
        .cables = cables.items,
        .cable_settings = settings.items,
        .macros = links.items,
    };
    return std.json.Stringify.valueAlloc(alloc, chain, .{});
}
pub fn takeChain(alloc: std.mem.Allocator, s: *Session, text: []const u8, title: []const u8) !u32 {
    const parsed = std.json.parseFromSlice(ChainPreset, alloc, text, .{ .ignore_unknown_fields = true }) catch |err| return if (err == error.OutOfMemory) err else error.NoPreset;
    defer parsed.deinit();
    const f = parsed.value;
    if (f.symbiosis_chain < 1 or f.symbiosis_chain > 6) return error.NewerVersion;
    validateWiring(f.cables, f.cable_settings, f.symbiosis_chain >= 2) catch return error.NoPreset;
    if (f.devices.len == 0 or f.source == f.channel or f.channel == 0) return error.NoPreset;
    const start = s.places.items.len;
    const last = s.patch.last_id;
    errdefer {
        while (s.places.items.len > start) s.drop(s.places.items[s.places.items.len - 1].id);
        s.patch.last_id = last;
    }
    var added = try s.prepareTrack(if (f.midi) .midi else .audio);
    const track = added.strip.module;
    const channel = added.strip.channel;
    added.strip.name = .from(title);
    added.strip.keys = f.keys;
    if (f.made) |made| added.strip.made = Session.Item.from(made);
    for (f.settings) |v| _ = track.setNamed(v.name, v.value);
    if (!f.midi) s.patch.disconnect(.{ .from = track.id, .output = 0, .to = channel.id, .input = 0 });
    var ids: Copies = .empty;
    defer ids.deinit(alloc);
    try ids.put(alloc, f.source, track);
    try ids.put(alloc, f.channel, channel);
    var numbers: Numbers = .next;
    const row = s.places.items[start].row;
    const above = Bundle.top(s);
    for (f.devices) |entry| {
        var e = entry;
        if (e.id == 0 or ids.contains(e.id)) return error.NoPreset;
        const kind = Module.kindNamed(e.kind) orelse return error.NewerVersion;
        switch (kind) {
            .channel, .out, .track, .tape => return error.NoPreset,
            .plugin => if (e.plugin == null) return error.NoPreset,
            else => {},
        }
        e.row = @min(Session.rows - 1, row +| e.row);
        const m = try build(alloc, s, &e, &numbers);
        s.places.items[s.places.items.len - 1].owner = track.id;
        Bundle.renumber(&s.places.items[s.places.items.len - 1], above);
        @import("hardware_stack.zig").bind(s, m, track, channel) catch return error.NoPreset;
        try ids.put(alloc, e.id, m);
    }
    for (f.cables, 0..) |raw, i| {
        var c = cableAt(raw, f.cable_settings, i);
        c.from = (ids.get(c.from) orelse return error.NoPreset).id;
        c.to = (ids.get(c.to) orelse return error.NoPreset).id;
        try s.patch.connectCable(c);
    }
    const before = s.patch.reins.items.len;
    try takeReins(s, &ids, f.macros);
    if (s.patch.reins.items.len - before != f.macros.len) return error.NoPreset;
    _ = try s.finishTrack(added);
    s.attend();
    return ids.get(f.devices[0].id).?.id;
}
/// A module that somebody has made of others, for a file of its own. Cables and macros
/// that lead out of it stay behind.
const Premade = struct {
    symbiosis_premade: u32 = 1,
    devices: []const File.Entry,
    cables: []const [4]u32,
    cable_settings: []const CableSetting = &.{},
    macros: []const File.Rein = &.{},
    pub const jsonStringify = writeWiring;
};
pub const premade_version = 1;
/// The caller frees the text.
pub fn writePremade(alloc: std.mem.Allocator, s: *const Session, number: u32) ![]u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const row = (Bundle.first(s, number) orelse return error.Gone).row;
    var devices: std.ArrayList(File.Entry) = .empty;
    for (s.places.items) |p| if (p.bundle.number == number) {
        var e = try dressed(a, &try entryOf(a, s, p), .whole);
        e.row -|= row;
        e.track = 0;
        e.layer = 0;
        e.bundle.?.number = 1;
        e.bundle.?.folded = true;
        try devices.append(a, e);
    };
    var cables: std.ArrayList([4]u32) = .empty;
    var settings: std.ArrayList(CableSetting) = .empty;
    for (s.patch.cables.items) |c| if (Bundle.within(s, number, c.from) and Bundle.within(s, number, c.to)) {
        try keepSetting(a, &settings, cables.items.len, c);
        try cables.append(a, .{ c.from, c.output, c.to, c.input });
    };
    var links: std.ArrayList(File.Rein) = .empty;
    for (try reinsOf(a, s)) |r| if (Bundle.within(s, number, r.from) and Bundle.within(s, number, r.module)) try links.append(a, r);
    return std.json.Stringify.valueAlloc(alloc, Premade{ .devices = devices.items, .cables = cables.items, .cable_settings = settings.items, .macros = links.items }, .{});
}
/// Its modules stand at the end of a row, and it tells the first one. The caller publishes.
pub fn takePremade(alloc: std.mem.Allocator, s: *Session, text: []const u8, name: []const u8, row: u16, owner: u32) !*Module {
    const parsed = std.json.parseFromSlice(Premade, alloc, text, .{ .ignore_unknown_fields = true }) catch |e| return if (e == error.OutOfMemory) e else error.NoPreset;
    defer parsed.deinit();
    const f = parsed.value;
    if (f.symbiosis_premade < 1) return error.NoPreset;
    if (f.symbiosis_premade > premade_version) return error.NewerVersion;
    if (f.devices.len == 0 or f.devices.len > Bundle.most) return error.NoPreset;
    validateWiring(f.cables, f.cable_settings, true) catch return error.NoPreset;
    const start = s.places.items.len;
    const last = s.patch.last_id;
    errdefer {
        while (s.places.items.len > start) s.drop(s.places.items[s.places.items.len - 1].id);
        s.patch.last_id = last;
    }
    const number = Bundle.top(s) + 1;
    var ids: Copies = .empty;
    defer ids.deinit(alloc);
    var numbers: Numbers = .next;
    var made: ?*Module = null;
    for (f.devices) |entry| {
        var e = entry;
        const kind = Module.kindNamed(e.kind) orelse return error.NewerVersion;
        switch (kind) {
            .channel, .out, .track, .tape => return error.NoPreset,
            .plugin => if (e.plugin == null) return error.NoPreset,
            else => {},
        }
        if (e.id == 0 or e.layer != 0 or ids.contains(e.id)) return error.NoPreset;
        e.row = @min(Session.rows - 1, row +| e.row);
        const m = build(alloc, s, &e, &numbers) catch |x| return switch (x) {
            error.OutOfMemory, error.NewerVersion, error.TooManyModules => x,
            else => error.NoPreset,
        };
        const p = &s.places.items[s.places.items.len - 1];
        p.owner = owner;
        p.bundle.number = number;
        p.bundle.name = .from(name);
        p.bundle.folded = true;
        try ids.put(alloc, e.id, m);
        made = made orelse m;
    }
    for (f.cables, 0..) |raw, i| {
        var c = cableAt(raw, f.cable_settings, i);
        c.from = (ids.get(c.from) orelse return error.NoPreset).id;
        c.to = (ids.get(c.to) orelse return error.NoPreset).id;
        s.patch.connectCable(c) catch |x| return if (x == error.OutOfMemory) x else error.NoPreset;
    }
    try takeReins(s, &ids, f.macros);
    return made.?;
}
/// Another track like this one, with its devices and its clips. It belongs to the
/// same group, or else it goes behind all others. A group comes with its tracks.
pub fn copyTrack(alloc: std.mem.Allocator, s: *Session, i: usize) !void {
    if (s.strips.items[i].sort() == .back) return error.NoCopy;
    const last = if (s.strips.items[i].group) Groups.end(s, i) else i + 1;
    const had = s.strips.items.len;
    const first = Groups.tracks(s);
    if (had + last - i > Session.max_strips) return error.TooManyTracks;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    errdefer while (s.strips.items.len > had) s.removeStrip(first + s.strips.items.len - had - 1) catch break;
    // What has become of the modules.
    var ids: Copies = .empty;
    const above = Bundle.top(s);
    for (i..last) |t| try copyDevices(alloc, a, s, t, try s.addTrack(s.strips.items[t].sort()), above, &ids);
    try copyCables(a, s, i, last, first, &ids);
    try copyReins(a, s, &ids);
    for (i..last, first..) |t, k| {
        const from = s.strips.items[t];
        const to = &s.strips.items[k];
        to.name = from.name;
        to.made = from.made;
        to.keys = from.keys;
        to.source = from.source;
        to.mode = from.mode;
        to.stem = from.stem;
        to.role = from.role;
        to.roles = from.roles;
        to.leader = if (from.leader == 0) 0 else if (ids.get(from.leader)) |m| m.id else from.leader;
        to.folded = from.folded and from.group;
        try copyClips(alloc, a, s, t, k, &ids);
    }
    if (s.strips.items[i].leader != 0) {
        std.mem.rotate(Session.Strip, s.strips.items[i + 1 .. first + 1], first - i - 1);
        s.open.strip = i + 1;
        Groups.emerge(s);
    } else s.pick(first);
    s.attend();
    s.balance();
    try s.engine.publish(&s.patch);
}
pub const Copies = std.AutoHashMapUnmanaged(u32, *Module);
/// Everything that stands on the track `i` stands on the empty track `k` as well.
fn copyDevices(alloc: std.mem.Allocator, a: std.mem.Allocator, s: *Session, i: usize, k: usize, above: u32, ids: *Copies) !void {
    const from = s.strips.items[i];
    const to = s.strips.items[k];
    for ([_]*Module{ from.module, from.channel }, [_]*Module{ to.module, to.channel }) |x, y| {
        try ids.put(a, x.id, y);
        for (0..x.params.len) |n| y.set(n, x.get(n));
    }
    const rowOf = struct {
        fn f(x: *const Session, id: u32) u16 {
            for (x.places.items) |p| if (p.id == id) return p.row;
            unreachable;
        }
    }.f;
    const old = rowOf(s, from.module.id);
    const new = rowOf(s, to.module.id);
    // The list grows while we go through it.
    for (try a.dupe(Session.Place, s.places.items)) |p| {
        if (p.owner != from.module.id) continue;
        const row: u16 = @min(Session.rows - 1, new + (p.row -| old));
        const y = ids.get(p.id) orelse blk: {
            var numbers: Numbers = .next;
            const m = try build(alloc, s, &try dressed(a, &try entryOf(a, s, p), .whole), &numbers);
            s.places.items[s.places.items.len - 1].owner = to.module.id;
            Bundle.renumber(&s.places.items[s.places.items.len - 1], above);
            try @import("hardware_stack.zig").bind(s, m, to.module, to.channel);
            try ids.put(a, p.id, m);
            break :blk m;
        };
        s.moveModule(y.id, row, null);
    }
}
/// The tracks from `i` up to `last` have copies from `first` on. Their sound goes
/// where that of the tracks goes, or to the copy of that. They get no sound from
/// tracks without a copy, but everything else that comes from elsewhere goes to both.
fn copyCables(a: std.mem.Allocator, s: *Session, i: usize, last: usize, first: usize, ids: *const Copies) !void {
    const all = try a.dupe(Patch.Cable, s.patch.cables.items);
    for (s.strips.items[first..][0 .. last - i]) |*x| {
        if (x.sort() == .audio) s.patch.disconnect(.{ .from = x.module.id, .output = 0, .to = x.channel.id, .input = 0 });
        for (all) |c| if (c.from == x.channel.id and c.output == 0) s.patch.disconnect(c);
    }
    for (all) |c| {
        const from = ids.get(c.from);
        var copy = c;
        if (from) |x| copy.from = x.id;
        if (ids.get(c.to)) |to| {
            if (from == null and for (i..last) |t| {
                if (@import("chain.zig").feeds(s, c, t)) break true;
            } else false) continue;
            copy.to = to.id;
            try s.patch.connectCable(copy);
        } else if (from) |x| {
            const to = s.patch.find(c.to).?;
            if (x.kind != .channel) continue;
            if (c.output == 0 and to.kind != .tape) try s.patch.connectCable(copy);
            // Return sends were already connected when the track was created.
            if (c.output != 0 and c.muted) for (s.patch.cables.items) |*send| {
                if (send.same(copy)) send.muted = true;
            };
        }
    }
}
/// The macros of a copy lead what stands in the copy. A macro that led something here
/// from elsewhere leads both.
fn copyReins(a: std.mem.Allocator, s: *Session, ids: *const Copies) !void {
    for (try a.dupe(@import("../rack/patch.zig").Rein, s.patch.reins.items)) |r| {
        const m = s.patch.find(r.to).?;
        const home = ids.get(if (m.parent != 0) m.parent else m.id) orelse continue;
        var x = r;
        if (ids.get(r.from)) |from| x.from = from.id;
        x.to = if (m.parent != 0) (s.patch.onPad(home.id, m.pad) orelse continue).id else home.id;
        try s.patch.lead(x);
    }
}
/// The clips of the grid and of the timeline. They move the knobs of the copies.
fn copyClips(alloc: std.mem.Allocator, a: std.mem.Allocator, s: *Session, i: usize, k: usize, ids: *const Copies) !void {
    const from = s.strips.items[i];
    const to = &s.strips.items[k];
    const rename = struct {
        fn f(x: *const Session, map: *const Copies, c: *Session.Slot) void {
            var it = map.iterator();
            while (it.next()) |y| {
                c.curves().rename(y.key_ptr.*, y.value_ptr.*.id);
                if (y.value_ptr.*.kind == .drums) for (0..Drum.pads) |pad| if (x.patch.onPad(y.key_ptr.*, @intCast(pad))) |m| c.curves().rename(m.id, x.patch.onPad(y.value_ptr.*.id, @intCast(pad)).?.id);
            }
        }
    }.f;
    for (from.clips, 0..) |entry, scene| if (entry) |x| if (!x.recording()) {
        const c = try s.twin(x);
        to.clips[scene] = c;
        rename(s, ids, c);
    };
    // The blocks of the copy share what those of the original do.
    var leaves = try Timeline.leavesOf(a, from.line.items);
    const new_leaves = try a.alloc(*Timeline.Leaf, leaves.count());
    var n: usize = 0;
    defer for (new_leaves[0..n]) |l| l.release();
    for (new_leaves, leaves.keys()) |*l, x| {
        const c = try s.twin(&x.slot);
        defer s.discard(c);
        rename(s, ids, c);
        l.* = try .create(alloc, c);
        n += 1;
    }
    try to.line.ensureTotalCapacity(alloc, from.line.items.len);
    for (from.line.items) |b| {
        var y = b;
        y.id = Timeline.number(s);
        y.leaf = new_leaves[leaves.getIndex(b.leaf).?].hold();
        to.line.appendAssumeCapacity(y);
    }
    Timeline.settle(s, k);
}

/// Device settings store the actual menu index and keep their meaning when
/// divisions are appended. Lanes and links store a share of the menu range.
const Divisions = struct {
    before: f32,
    now: f32,

    fn original(m: *const Module, i: usize) ?i32 {
        const p = &m.about.params[i];
        if (p.labels == null or p.min != 0) return null;
        const name = p.name;
        const eq = std.mem.eql;
        const old: i32 = switch (m.kind) {
            .wolf16 => if (eq(u8, name, "MODEL")) 5 else if (eq(u8, name, "SOUND")) 8 else return null,
            .arpeggiator, .euclid => if (eq(u8, name, "RATE")) 14 else return null,
            .ratchet => if (eq(u8, name, "SPAN")) 14 else return null,
            .note_echo, .note_length => if (eq(u8, name, "SYNC")) 15 else return null,
            .orb_weaver, .cicada, .beehive, .centipede, .burst_gate, .melody_walker, .dandelion, .millipede => if (eq(u8, name, "SYNC")) 6 else return null,
            .crossroads => if (eq(u8, name, "STEP BY")) 6 else return null,
            .grain => if (eq(u8, name, "Trigger")) 4 else if (eq(u8, name, "Grid") or eq(u8, name, "RND clock") or eq(u8, name, "CV clock")) 3 else return null,
            else => if (Module.motionOf(m.kind) != null and (eq(u8, name, "SYNC") or eq(u8, name, "CLOCK"))) 6 else return null,
        };
        return if (old < p.max) old else null;
    }
    fn maximum(m: *const Module, i: usize) ?i32 {
        _ = original(m, i) orelse return null;
        return m.about.params[i].max;
    }
    fn change(m: *const Module, i: usize, saved: ?i32) ?Divisions {
        const first = original(m, i) orelse return null;
        const old = saved orelse first;
        const max = m.about.params[i].max;
        if (old < first or old >= max) return null;
        return .{ .before = @floatFromInt(old), .now = @floatFromInt(max) };
    }
    /// Keep fractional and reversed link ranges intact between choices.
    fn share(d: ?Divisions, v: f32) f32 {
        const part = std.math.clamp(v, 0, 1);
        return if (d) |x| part * x.before / x.now else part;
    }
    /// Stepped lanes must still select the same index at rounding boundaries.
    fn corner(d: Divisions, v: i16) i16 {
        const index = @round(Curves.shareOf(@floatFromInt(v)) * d.before);
        return Curves.valueOf(index / d.now);
    }
};

/// Corners as they are written, and the lanes of a clip by the names of their knobs.
fn cornersOf(a: std.mem.Allocator, curve: []const Curves.Point) !File.Corners {
    const all = try a.alloc([]const i32, curve.len);
    for (all, curve) |*y, p| y.* = try a.dupe(i32, ([3]i32{ @intCast(p.at), p.value, p.bend })[0..if (p.bend == 0) 2 else 3]);
    return all;
}
fn lanesOf(a: std.mem.Allocator, s: *const Session, c: *const Curves) ![]const File.Lane {
    var list: std.ArrayList(File.Lane) = .empty;
    var i = c.firstKnob();
    while (c.from(i)) |curve| : (i += curve.len) {
        const k = c.knobOf(curve[0].wheel);
        const m = s.patch.find(k.id) orelse continue;
        try list.append(a, .{ .module = if (m.parent != 0) m.parent else m.id, .pad = if (m.parent != 0) m.pad else null, .setting = m.about.params[k.index].name, .corners = try cornersOf(a, curve), .choice_max = Divisions.maximum(m, k.index) });
    }
    return list.items;
}
/// Tells which knob a name in a file means.
fn knobAt(s: *const Session, ids: *const std.AutoHashMapUnmanaged(u32, *Module), id: u32, pad: ?u32, name: []const u8) ?Curves.Knob {
    const home = ids.get(id) orelse return null;
    const m = if (pad) |p| s.patch.onPad(home.id, std.math.cast(u8, p) orelse return null) orelse return null else home;
    return .{ .id = m.id, .index = @intCast(m.settingIndex(name) orelse return null) };
}
/// Save the device and parameter names used by the rest of the project.
/// A pad's module number belongs only to the current session.
fn surfaceOf(a: std.mem.Allocator, s: *const Session) !?File.Surface {
    const surface = &s.surface;
    if (surface.same(&.{})) return null;
    const banks = try a.alloc(File.Bank, surface.banks.len);
    for (banks, &surface.banks) |*bank, *b| {
        var list: std.ArrayList(File.Binding) = .empty;
        for (&b.slots, 0..) |*slot, i| {
            var item = File.Binding{ .slot = @intCast(i), .kind = slot.kind, .name = slot.name.text() };
            // A control that cannot be played at the moment, such as a hidden knob of a
            // plug-in, keeps its aim in the file as it does while the song is open.
            const held = if (s.patch.find(slot.id)) |m| (if (slot.id != 0 and slot.index < m.about.params.len) m else null) else null;
            if (slot.resolve(s) orelse held) |m| {
                item.module = if (m.parent == 0) m.id else m.parent;
                if (m.parent != 0) item.pad = m.pad;
                item.device = @tagName(m.kind);
                item.setting = m.about.params[slot.index].name;
                item.parameter = slot.parameter;
            } else if (slot.name.len == 0 and slot.kind == .knob) continue;
            try list.append(a, item);
        }
        bank.* = .{ .name = b.name.text(), .slots = list.items };
    }
    return .{ .banks = banks, .bubble = surface.bubble, .bubble_bank = surface.bubble_bank, .x = surface.x, .y = surface.y };
}

fn takeSurface(s: *Session, ids: *const std.AutoHashMapUnmanaged(u32, *Module), f: *const File.Surface) !void {
    if (f.banks.len > s.surface.banks.len or f.x > 1000 or f.y > 1000) return error.NotAProject;
    s.surface = .{ .bubble = f.bubble, .bubble_bank = f.bubble_bank, .x = f.x, .y = f.y };
    for (f.banks, 0..) |*bank, i| {
        const b = &s.surface.banks[i];
        b.name = .from(bank.name);
        if (bank.slots.len > b.slots.len) return error.NotAProject;
        var used: [8]bool = @splat(false);
        for (bank.slots) |*item| {
            if (item.slot >= b.slots.len or used[item.slot]) return error.NotAProject;
            used[item.slot] = true;
            const slot = &b.slots[item.slot];
            slot.* = .{ .name = .from(item.name), .kind = item.kind };
            // Newer or unavailable settings leave their tile unassigned.
            if (item.module == 0) continue;
            const k = knobAt(s, ids, item.module, item.pad, item.setting) orelse continue;
            const m = s.patch.find(k.id) orelse continue;
            if (Module.kindNamed(item.device) != m.kind) continue;
            // Whether it can be played now is asked each time it is used.
            slot.index = std.math.cast(u16, k.index) orelse continue;
            slot.id = k.id;
            slot.parameter = item.parameter;
        }
    }
}

fn controlOf(a: std.mem.Allocator, s: *const Session, l: *const Remote.Link) !?File.Control {
    var x = File.Control{ .input = l.from.input, .manual = l.from.manual, .xl_template = l.from.xl_template, .device = try a.dupe(u8, l.from.device.text()), .kind = @tagName(l.from.kind), .channel = @as(u32, l.from.channel) + 1, .number = l.from.number, .top = if (l.from.kind.numbered() or l.from.xd()) l.from.top else 0, .to = @tagName(l.to), .low = l.low, .high = l.high, .way = @tagName(l.way) };
    const id = switch (l.to) {
        .setting => |t| t.id,
        .clip => |t| t.id,
        .power, .stop, .arm, .home, .mode => |t| t,
        else => 0,
    };
    if (id != 0) {
        const m = s.patch.find(id) orelse return null;
        x.module = if (m.parent != 0) m.parent else m.id;
        if (m.parent != 0) x.pad = m.pad;
        if (l.to == .setting) {
            x.setting = Module.describe(m.kind).params[l.to.setting.index].name;
            x.choice_max = Divisions.maximum(m, l.to.setting.index);
        }
    }
    switch (l.to) {
        .dj => |t| {
            x.index = t.number;
            x.setting = @tagName(t.op);
        },
        .clip => |t| x.index = t.scene,
        .section => |section| {
            if (s.time.set.index(section) == null) return null;
            x.index = section;
        },
        inline .scene, .lane, .use, .step => |i| x.index = i,
        inline .takes, .version, .time, .apart, .show, .sequence => |deed| x.setting = @tagName(deed),
        .handle => |h| x.setting = @tagName(h),
        .option => |i| x.setting = @tagName(@as(Options.Id, @fromBackingInt(@intCast(i)))),
        else => {},
    }
    return x;
}
fn reinsOf(a: std.mem.Allocator, s: *const Session) ![]const File.Rein {
    var list: std.ArrayList(File.Rein) = .empty;
    for (s.patch.reins.items) |*r| {
        const m = s.patch.find(r.to) orelse continue;
        try list.append(a, .{ .from = r.from, .knob = r.macro + 1, .module = if (m.parent != 0) m.parent else m.id, .pad = if (m.parent != 0) m.pad else null, .setting = m.about.params[r.index].name, .low = r.low, .high = r.high, .bend = r.bend, .choice_max = Divisions.maximum(m, r.index) });
    }
    return list.items;
}
/// What does not fit is left out, for a setting may be gone in this version.
pub fn takeReins(s: *Session, ids: *const std.AutoHashMapUnmanaged(u32, *Module), all: []const File.Rein) !void {
    for (all) |*x| {
        const from = ids.get(x.from) orelse continue;
        const to = knobAt(s, ids, x.module, x.pad, x.setting) orelse continue;
        const n = std.math.cast(u8, x.knob -% 1) orelse continue;
        const change = Divisions.change(s.patch.find(to.id).?, to.index, x.choice_max);
        s.patch.lead(.{ .from = from.id, .macro = n, .to = to.id, .index = to.index, .low = Divisions.share(change, x.low), .high = Divisions.share(change, x.high), .bend = std.math.clamp(x.bend, -1, 1) }) catch |e| if (e == error.OutOfMemory) return error.OutOfMemory;
    }
}
/// Null for what this version does not know, or what is not there.
fn linkOf(s: *const Session, ids: *const std.AutoHashMapUnmanaged(u32, *Module), x: *const File.Control) ?Remote.Link {
    var from = Remote.Source{ .input = x.input, .manual = x.manual, .xl_template = x.xl_template, .device = .from(x.device), .channel = std.math.cast(u4, x.channel -% 1) orelse return null, .kind = std.meta.stringToEnum(Remote.Kind, x.kind) orelse return null, .number = std.math.cast(u14, x.number) orelse return null };
    if (from.number > @as(u14, if (from.kind.numbered()) 16383 else if (from.kind == .fine) 31 else 127)) return null;
    if (from.kind.numbered() and x.top > 0) from.top = std.math.cast(u14, x.top) orelse return null;
    if (from.kind == .control and x.top == 1023 and Module.Courier.xdCCNumber(from.number)) from.top = 1023;
    const rack = ids.get(x.module);
    const m = if (x.pad) |p| s.patch.onPad((rack orelse return null).id, std.math.cast(u8, p) orelse return null) else rack;
    const id = if (m) |y| y.id else 0;
    const to: Remote.Target = switch (std.meta.stringToEnum(std.meta.Tag(Remote.Target), x.to) orelse return null) {
        .setting => blk: {
            const k = knobAt(s, ids, x.module, x.pad, x.setting) orelse return null;
            break :blk .{ .setting = .{ .id = k.id, .index = k.index } };
        },
        .dj => .{ .dj = .{ .number = if (x.index < 6) @intCast(x.index) else return null, .op = std.meta.stringToEnum(@import("decks.zig").Op, x.setting) orelse return null } },
        .clip => .{ .clip = .{ .id = id, .scene = std.math.cast(u8, x.index) orelse return null } },
        .section => .{ .section = x.index },
        .scene => .{ .scene = std.math.cast(u8, x.index) orelse return null },
        .step => .{ .step = std.math.cast(u4, x.index) orelse return null },
        .lane => .{ .lane = std.math.cast(u2, x.index) orelse return null },
        .use => .{ .use = std.math.cast(u16, x.index) orelse return null },
        inline .takes, .handle, .version, .time, .apart, .show, .sequence => |t| @unionInit(Remote.Target, @tagName(t), std.meta.stringToEnum(@FieldType(Remote.Target, @tagName(t)), x.setting) orelse return null),
        .option => .{ .option = @backingInt(std.meta.stringToEnum(Options.Id, x.setting) orelse return null) },
        inline .power, .stop, .arm, .home, .mode => |t| @unionInit(Remote.Target, @tagName(t), id),
        inline else => |t| @unionInit(Remote.Target, @tagName(t), {}),
    };
    if (Remote.sortOf(s, to) == null or s.remote.find(to) != null) return null;
    const change = if (to == .setting) Divisions.change(m.?, to.setting.index, x.choice_max) else null;
    return .{ .from = from, .to = to, .low = Divisions.share(change, x.low), .high = Divisions.share(change, x.high), .way = std.meta.stringToEnum(Remote.Way, x.way) orelse return null };
}

/// A plug-in that did not give its state when the song was last written.
pub fn silent(s: *const Session) ?*const Module {
    for (s.patch.modules.items) |m| if (m.kind == .plugin and m.state.plugin.silent) return m;
    return null;
}
/// The caller frees the text.
pub fn write(alloc: std.mem.Allocator, s: *const Session) ![]u8 {
    return compose(alloc, s, .whole, Timeline.place(s));
}
pub fn sketch(alloc: std.mem.Allocator, s: *const Session) ![]u8 {
    return compose(alloc, s, .sketch, Timeline.place(s));
}
/// The same number means the same song, whatever is selected and played.
pub fn essence(alloc: std.mem.Allocator, s: *const Session) !u64 {
    const text = try sketch(alloc, s);
    defer alloc.free(text);
    return std.hash.Wyhash.hash(0, text);
}
fn compose(alloc: std.mem.Allocator, s: *const Session, extent: Extent, here: i64) ![]u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    return textOf(alloc, arena.allocator(), &try gather(arena.allocator(), s, here, null), extent);
}
/// A project as it was at one moment, which any thread can write. The main thread
/// only has to copy it, and the slow part comes later.
pub const Draft = struct {
    arena: std.heap.ArenaAllocator,
    file: File,

    /// `alloc` is there for every thread.
    pub fn init(alloc: std.mem.Allocator, s: *const Session) !Draft {
        var scrap = std.heap.ArenaAllocator.init(s.engine.alloc);
        defer scrap.deinit();
        const now = try gather(scrap.allocator(), s, Timeline.place(s), null);
        var d = Draft{ .arena = .init(alloc), .file = undefined };
        errdefer d.arena.deinit();
        d.file = try copied(d.arena.allocator(), now);
        return d;
    }
    /// The same without a word to the plug-ins, while the song plays. They are as they
    /// were when somebody last asked.
    pub fn quiet(alloc: std.mem.Allocator, s: *Session) !Draft {
        s.hush = true;
        defer s.hush = false;
        return .init(alloc, s);
    }
    pub fn deinit(d: *Draft) void {
        d.arena.deinit();
    }
    /// What `write` gives, and what `essence` gives. The caller frees the text.
    pub fn text(d: *const Draft, alloc: std.mem.Allocator) ![]u8 {
        var arena = std.heap.ArenaAllocator.init(alloc);
        defer arena.deinit();
        return textOf(alloc, arena.allocator(), &d.file, .whole);
    }
    pub fn essence(d: *const Draft, alloc: std.mem.Allocator) !u64 {
        var arena = std.heap.ArenaAllocator.init(alloc);
        defer arena.deinit();
        return std.hash.Wyhash.hash(0, try textOf(arena.allocator(), arena.allocator(), &d.file, .sketch));
    }
};
/// A copy that has everything that something in it points to.
pub fn copied(a: std.mem.Allocator, x: anytype) !@TypeOf(x) {
    const T = @TypeOf(x);
    switch (@typeInfo(T)) {
        .pointer => |p| {
            comptime std.debug.assert(p.size == .slice);
            const all = try a.dupe(p.child, x);
            if (comptime refers(p.child)) for (all) |*y| {
                y.* = try copied(a, y.*);
            };
            return all;
        },
        .optional => return if (x) |y| try copied(a, y) else null,
        .array => |arr| {
            if (comptime !refers(arr.child)) return x;
            var out: T = undefined;
            for (&out, x) |*dest, item| dest.* = try copied(a, item);
            return out;
        },
        .@"struct" => |s| {
            var y = x;
            inline for (s.field_names) |f| @field(y, f) = try copied(a, @field(x, f));
            return y;
        },
        else => {
            comptime std.debug.assert(!refers(T));
            return x;
        },
    }
}
fn refers(comptime T: type) bool {
    return switch (@typeInfo(T)) {
        .pointer => true,
        .optional => |o| refers(o.child),
        .array => |r| refers(r.child),
        .@"struct" => |s| for (s.field_types) |F| {
            if (refers(F)) break true;
        } else false,
        else => false,
    };
}
fn dressSample(a: std.mem.Allocator, y: *File.Sample, extent: Extent) !void {
    y.data = try extent.data(a, y.data);
    if (y.pcm.len > 0) y.pcm = try extent.data(a, y.pcm);
    if (y.right.len > 0) y.right = try extent.data(a, y.right);
    if (y.right_pcm.len > 0) y.right_pcm = try extent.data(a, y.right_pcm);
    if (y.zones.len > 0) {
        const zones = try a.dupe(File.Zone, y.zones);
        for (zones) |*z| {
            z.pcm = try extent.data(a, z.pcm);
            if (z.right.len > 0) z.right = try extent.data(a, z.right);
        }
        y.zones = zones;
    }
}
/// The bytes in what was gathered become text.
pub fn dressed(a: std.mem.Allocator, e: *const File.Entry, extent: Extent) !File.Entry {
    var x = e.*;
    if (x.sample) |*y| try dressSample(a, y, extent);
    if (x.wave16) |*pair| for (pair) |*slot| {
        if (slot.*) |*wave| wave.wav = try extent.data(a, wave.wav);
    };
    if (x.plugin) |*y| {
        y.state = try extent.data(a, y.state);
        const shots = try a.dupe([]const u8, y.shots);
        for (shots) |*z| if (z.len > 0) {
            z.* = try extent.data(a, z.*);
        };
        y.shots = shots;
        const states = try a.dupe([]const u8, y.shot_states);
        for (states) |*z| if (z.len > 0) {
            z.* = try extent.data(a, z.*);
        };
        y.shot_states = states;
    }
    const pads = try a.dupe(File.Pad, x.pads);
    for (pads) |*p| if (p.sample) |*y| try dressSample(a, y, extent);
    x.pads = pads;
    return x;
}
pub fn textOf(alloc: std.mem.Allocator, a: std.mem.Allocator, raw: *const File, extent: Extent) ![]u8 {
    var f = raw.*;
    const modules = try a.alloc(File.Entry, raw.modules.len);
    for (modules, raw.modules) |*x, *e| x.* = try dressed(a, e, extent);
    f.modules = modules;
    if (extent == .sketch) {
        const tracks = try a.dupe(File.Column, raw.tracks);
        for (tracks) |*t| {
            t.launched = null;
            t.keys = null;
            t.away = false;
            t.folded = false;
        }
        f.tracks = tracks;
        if (f.timeline) |*t| {
            t.start = 0;
            t.click = false;
            t.count = 0;
            t.click_level = 0;
            // An undo can reserve numbers for a later edit without changing the set.
            if (t.set_list) |*set| set.last = 0;
        }
        f.keys = 0;
        f.open = .{ 0, 0 };
    }
    return std.json.Stringify.valueAlloc(alloc, f, .{});
}
/// Even a flat EQ can have a cable or a control waiting to move it. An
/// earlier reader would silently discard that connection on the next save.
const Newer = struct {
    desk: bool = false,
    vintage: bool = false,
    sends: bool = false,

    fn add(n: *Newer, s: *const Session, id: u32, index: usize) void {
        const m = s.patch.find(id) orelse return;
        if (index >= m.params.len) return;
        if (m.kind == .channel) {
            if (index >= Module.Strip.extra_start) {
                n.sends = true;
                return;
            }
            if (index >= Module.Strip.desk_start) n.desk = true;
        }
        if (vintageStart(m.kind)) |first| if (index >= first) {
            n.vintage = true;
        };
    }
    fn links(n: *Newer, s: *const Session) void {
        for (s.patch.cables.items) |c| {
            if (c.input >= Module.cv_base) n.add(s, c.to, c.input - Module.cv_base);
            if (c.output > 4) {
                const m = s.patch.find(c.from) orelse continue;
                if (m.kind == .channel) n.sends = true;
            }
        }
        for (s.patch.reins.items) |r| n.add(s, r.to, r.index);
        for (s.remote.links.items) |l| if (l.to == .setting) n.add(s, l.to.setting.id, l.to.setting.index);
        for (&s.surface.banks) |*bank| for (&bank.slots) |*slot| n.add(s, slot.id, slot.index);
        n.lanes(s, &s.time.lanes);
    }
    fn lanes(n: *Newer, s: *const Session, all: anytype) void {
        var i = all.firstKnob();
        while (all.from(i)) |curve| : (i += curve.len) {
            const k = all.knobOf(curve[0].wheel);
            n.add(s, k.id, k.index);
        }
    }
};
/// The project as it will be in the file, but with samples and the states of
/// plug-ins as they are. It belongs to the arena `a` and to the session. `here` is
/// how far a performance has come that is still going on.
/// `of` leaves out the modules of all other tracks, one bit for each, and of the master.
pub fn gather(a: std.mem.Allocator, s: *const Session, here: i64, of: ?Session.Bits) !File {
    var found: std.ArrayList(File.Entry) = .empty;
    for (s.places.items) |p| {
        if (of) |some| if (p.id != s.out.id) {
            const i = for (s.strips.items, 0..) |*x, i| {
                if (x.module.id == p.owner) break i;
            } else continue;
            if (some & Session.bit(i) == 0) continue;
        };
        try found.append(a, try entryOf(a, s, p));
    }
    const modules = found.items;
    const cables = try a.alloc([4]u32, s.patch.cables.items.len);
    var cable_settings: std.ArrayList(CableSetting) = .empty;
    // Earlier readers would turn an inactive legacy voltage cable back
    // into speaker audio. Require the new reader when saving such a song.
    var voltage = false;
    for (cables, s.patch.cables.items, 0..) |*x, c, i| {
        x.* = .{ c.from, c.output, c.to, c.input };
        try keepSetting(a, &cable_settings, i, c);
        if (c.input != 0 and !voltage) {
            if (s.patch.find(c.to)) |m| voltage = m.kind == .outward;
        }
    }
    var decks = false;
    var bends = false;
    const patches = for (s.patch.modules.items) |m| {
        if (m.state == .plugin) if (m.state.plugin.entry) |*e| if (e.id == .pd) break true;
    } else false;
    const tracks = try a.alloc(File.Column, s.strips.items.len);
    const rows = if (of == null and !std.meta.eql(s.scene_settings, @as(@TypeOf(s.scene_settings), @splat(.{})))) try a.dupe(Session.Scene, &s.scene_settings) else &.{};
    var uses_scene = rows.len > 0;
    var laid = s.time.marks.items.len > 0;
    var fades = false;
    var expressive = false;
    var pinned = false;
    var scored = false;
    var sung = false;
    var grouped = false;
    var frozen = false;
    for (tracks, s.strips.items, 0..) |*x, strip, i| {
        var clips: std.ArrayList(File.Clip) = .empty;
        for (strip.clips, 0..) |entry, scene| {
            const slot = entry orelse continue;
            if (slot.recording()) continue;
            var e = try clipOf(a, s, slot);
            e.scene = @intCast(scene);
            pinned = pinned or bent(&e);
            bends = bends or whole(&e);
            scored = scored or marked(&e);
            sung = sung or e.words.len > 0;
            expressive = expressive or e.expression.len > 0;
            uses_scene = uses_scene or e.usesScene();
            try clips.append(a, e);
        }
        x.* = .{ .module = strip.module.id, .channel = strip.channel.id, .number = strip.number, .send = strip.send, .name = try a.dupe(u8, strip.name.text()), .made = if (strip.made) |y| y.word() else null, .launched = if (strip.launched) |l| (if (strip.clips[l].?.recording()) null else @intCast(l)) else null, .mode = @tagName(strip.mode), .clips = clips.items, .line = try lineOf(a, s, i, here), .away = strip.away, .group = strip.group, .into = strip.leader, .under = strip.under, .folded = strip.folded, .stem = if (strip.stem) |y| @tagName(y) else null };
        if (strip.role != .auto or !std.meta.eql(strip.roles, @as(@TypeOf(strip.roles), @splat(null)))) {
            x.chrono_roles = .{ .song = strip.role, .rows = strip.roles };
            uses_scene = true;
        }
        laid = laid or x.line != null;
        if (x.line) |l| for (l.blocks) |*b| if (b.edges != null) {
            fades = true;
            break;
        };
        if (x.line) |l| for (l.clips) |*y| {
            pinned = pinned or bent(y);
            bends = bends or whole(y);
            scored = scored or marked(y);
            sung = sung or y.words.len > 0;
            expressive = expressive or y.expression.len > 0;
            uses_scene = uses_scene or y.usesScene();
        };
        if (strip.module.state == .tape) {
            const t = strip.module.state.tape;
            if (t.deck_number) |n| {
                decks = true;
                x.deck = .{ .number = n, .settings = t.deck.settings, .pads = t.pads, .song = t.song, .path = if (t.sourceOf()) |y| y.path else "" };
                // Monitoring is always disarmed on load.
                x.deck.?.settings.cue = false;
                const list = Pins.listOf(t.deck.pins);
                const pins = try a.alloc(File.Pin, list.len);
                for (pins, list) |*p, q| p.* = .{ .frame = q.frame, .at = q.at };
                x.deck.?.pins = pins;
                bends = bends or pins.len > 0;
            }
        }
        grouped = grouped or strip.group;
        frozen = frozen or strip.under != 0;
        if (strip.sort() != .midi) continue;
        x.keys = strip.keys;
        const from = &strip.source;
        expressive = expressive or from.zone.mode != .off;
        if (from.from != .open or from.channel != 0 or from.zone.mode != .off) x.from = .{ .zone = from.zone, .device = if (from.from == .one) try a.dupe(u8, from.device.text()) else null, .always = from.from != .open, .channel = from.channel };
    }
    var links: std.ArrayList(File.Control) = .empty;
    const set_list = try setOf(a, s);
    var performs = set_list != null;
    for (s.remote.links.items) |*l| if (try controlOf(a, s, l)) |x| {
        performs = performs or l.to == .show;
        try links.append(a, x);
    };
    const choices = try a.alloc(File.Setting, std.enums.values(Options.Id).len);
    for (choices, std.enums.values(Options.Id)) |*x, id| x.* = .{ .name = @tagName(id), .value = s.bounce.get(id) };
    const marks = try a.alloc(File.Mark, s.time.marks.items.len);
    for (marks, s.time.marks.items) |*x, *m| x.* = .{ .at = m.at, .name = try a.dupe(u8, m.name.text()) };
    const tempos = try a.alloc(File.Turn, s.time.tempos.items.len);
    var ramps = false;
    for (tempos, s.time.tempos.items, 1..) |*x, *t, n| {
        x.* = .{ .at = t.at, .bpm = Timeline.tempoOf(s, n), .ramp = t.ramp };
        ramps = ramps or t.ramp;
    }
    const tempo = Timeline.tempoOf(s, 0);
    var newer = Newer{};
    newer.links(s);
    var mixes: std.ArrayList(File.Memory) = .empty;
    for (s.mix.scenes, 0..) |scene, slot| for (scene.items) |v| {
        const m = s.patch.find(v.id) orelse continue;
        // A neutral memory still has to restore a channel after an edit.
        newer.add(s, v.id, v.index);
        try mixes.append(a, .{ .slot = @intCast(slot), .module = m.id, .setting = m.about.params[v.index].name, .value = v.value });
    };
    var extended = mixes.items.len > 0 or s.time.meters.items().len > 0;
    var walk = Session.Walk{ .s = s };
    while (walk.next()) |clip| {
        if (newer.sends) break;
        if (clip.body == .sound) {
            const c = &clip.body.sound;
            if (c.inverted or c.fade_in != 0 or c.fade_out != 0 or c.shape != .linear or c.effects().any()) extended = true;
        }
        const lanes = clip.lanes();
        var i = lanes.firstKnob();
        while (lanes.from(i)) |curve| : (i += curve.len) {
            const k = lanes.knobOf(curve[0].wheel);
            const m = s.patch.find(k.id) orelse continue;
            newer.add(s, k.id, k.index);
            if (m.kind == .channel and k.index >= Module.Strip.trim or m.kind == .out and k.index > 0) extended = true;
        }
    }
    for (s.strips.items) |x| {
        if (x.mode == .touch_latch) extended = true;
        if (x.sort() == .back and x.send >= 4) newer.sends = true;
    }
    // A previous reader could silently clamp an unavailable I/O pair to a
    // different physical socket. Keep old versions for unchanged songs.
    var polyphony = false;
    var wide = s.strips.items.len > 48 or modules.len > 1024;
    for (s.strips.items) |x| if (x.number >= 48) {
        wide = true;
        break;
    };
    for (modules) |*e| {
        const m = s.patch.find(e.id).?;
        polyphony = polyphony or needsPolyphony(m);
        wide = wide or e.row >= 96 or e.layer != 0 or wideRouting(m);
        voltage = voltage or m.kind == .cv_out or m.kind == .cv_in;
        newer.vintage = newer.vintage or needsVintage(m);
        if (m.kind != .channel and m.kind != .out) continue;
        const first: usize = if (m.kind == .channel) Module.Strip.trim else 1;
        // How many of the settings have to be told.
        var told: usize = Module.Strip.desk_start;
        for (e.settings[first..], m.about.params[first..], first..) |v, p, n| if (v.value != p.initial) {
            extended = true;
            if (n >= Module.Strip.extra_start) {
                told = m.params.len;
            } else if (n >= Module.Strip.vintage_start) {
                told = Module.Strip.extra_start;
            } else if (n >= Module.Strip.desk_start) {
                told = Module.Strip.vintage_start;
            }
        };
        // Keep unchanged channels byte-for-byte identical to older projects,
        // including their version hashes. New controls default on creation.
        if (m.kind != .channel) continue;
        e.settings = e.settings[0..told];
        newer.desk = newer.desk or told > Module.Strip.desk_start;
        newer.vintage = newer.vintage or told > Module.Strip.vintage_start;
        newer.sends = newer.sends or told > Module.Strip.extra_start;
    }
    var packs = false;
    var two = false;
    for (modules) |*e| {
        two = two or sided(e);
        if (e.sample) |x| packs = packs or x.zones.len > 0;
        for (e.pads) |p| if (p.sample) |x| {
            packs = packs or x.zones.len > 0;
        };
    }
    const tunes = !s.tuning.same(&.{});
    const has_harmony = s.chords.long != 0 or s.chords.key != null or !std.meta.eql(s.chords.voicing, theory.voices.Style{});
    return .{
        .mixes = mixes.items,
        .symbiosis = if (newer.sends) sends_version else if (tunes) tuned_version else if (two) sided_version else if (patches) patched_version else if (bends) bent_version else if (newer.vintage) vintage_version else if (polyphony) poly_version else if (wide) wide_version else if (newer.desk) desk_version else if (uses_scene) scene_version else if (needsWiring(cables, cable_settings.items)) wiring_version else if (voltage) voltage_version else if (performs) staged else if (ramps) ramped else if (frozen) frozen_version else if (packs) packed_version else if (decks) decked else if (expressive) expressive_version else if (fades) faded else if (s.time.lanes.count > 0) automated else if (extended) mixed else if (sung or s.lyrics.on()) words_first else if (scored or has_harmony) scored_first else if (pinned or tempos.len > 0 or tempo != @round(tempo)) paced else if (s.strips.items.len > 16) crowded else if (grouped) gathered else if (laid) lined else plain,
        .tempo = tempo,
        .snap = s.snap,
        .keys = s.strip().keys,
        .open = .{ @intCast(s.open.strip), @intCast(s.open.scene) },
        .output = s.out.id,
        .modules = modules,
        .cables = cables,
        .cable_settings = cable_settings.items,
        .tracks = tracks,
        .remote = links.items,
        .macros = try reinsOf(a, s),
        .surface = if (of == null) try surfaceOf(a, s) else null,
        .scene_settings = rows,
        .@"export" = choices,
        .export_name = s.bounce.name.text(),
        .timeline = .{ .start = s.time.start, .loop = .{ s.time.loop.from, s.time.loop.to }, .looping = s.time.loop.on, .punch = s.time.punch, .auto_fade = s.time.auto_fade, .marks = marks, .click = s.time.click.on, .count = s.time.click.bars, .click_level = s.time.click.level, .automation = try lanesOf(a, s, &s.time.lanes), .meters = try a.dupe(Timeline.Meter.Point, s.time.meters.items()), .tempos = tempos, .set_list = set_list },
        .harmony = if (has_harmony) try harmonyOf(a, &s.chords) else null,
        .tuning = if (tunes) try pitchesOf(a, &s.tuning) else null,
        .lyrics = try a.dupe(u8, s.lyrics.text.items),
        .launch = if (s.quantize != .bar) s.quantize else null,
        .skins = try skinsOf(a, s),
    };
}
fn skinsOf(a: std.mem.Allocator, s: *const Session) ![]const Skin.Text {
    var all: std.ArrayList(Skin.Text) = .empty;
    for (s.skins.items) |*x| for (s.patch.modules.items) |m| if (std.mem.eql(u8, m.skin.text(), x.name.text())) {
        try all.append(a, try x.told(a));
        break;
    };
    return all.items;
}
/// Keep a missing assignment visible. A reused module number in a later
/// version of the song must not silently provide a different backup.
fn backupOf(s: *const Session, id: u32) u32 {
    if (id == 0) return 0;
    for (s.strips.items) |*x| if (x.module.id == id) return id;
    return Timeline.SetList.missing_backup;
}
fn setOf(a: std.mem.Allocator, s: *const Session) !?File.Set {
    const set = &s.time.set;
    if (set.all().len == 0) return null;
    const sections = try a.alloc(File.Section, set.all().len);
    for (sections, set.all()) |*x, *c| x.* = .{
        .id = c.id,
        .at = c.at,
        .title = try a.dupe(u8, c.title.text()),
        .key = try a.dupe(u8, c.key.text()),
        .cue = try a.dupe(u8, c.cue.text()),
        .count = c.count,
        .transition = c.transition,
        .backup = backupOf(s, c.backup),
    };
    return .{ .last = set.last, .sections = sections };
}
const theory = @import("theory");
fn pitchesOf(a: std.mem.Allocator, t: *const theory.Tuning) !File.Pitches {
    const map = try a.alloc(?u16, t.mapped);
    for (map, t.map[0..map.len]) |*x, y| x.* = if (y == theory.Tuning.none) null else y;
    return .{ .name = try a.dupe(u8, t.name()), .steps = try a.dupe(f64, t.steps[0..t.count]), .middle = t.middle, .key = t.key, .hz = t.hz, .first = t.first, .last = t.last, .map = map, .again = t.again };
}
fn takePitches(f: *const File.Pitches) !theory.Tuning {
    var t = theory.Tuning{ .middle = f.middle, .key = f.key, .hz = f.hz, .first = f.first, .last = f.last, .again = f.again };
    if (f.steps.len > t.steps.len or f.map.len > t.map.len or f.name.len > t.title.len) return error.NotAProject;
    t.call(f.name);
    t.count = @intCast(f.steps.len);
    @memcpy(t.steps[0..f.steps.len], f.steps);
    t.mapped = @intCast(f.map.len);
    for (t.map[0..f.map.len], f.map) |*x, y| x.* = y orelse theory.Tuning.none;
    return if (t.good()) t else error.NotAProject;
}
fn harmonyOf(a: std.mem.Allocator, h: *const theory.Harmony) !File.Harmony {
    const all = try a.alloc(File.Chord, h.count);
    for (all, h.list()) |*x, y| x.* = .{ .at = y.at, .root = y.chord.root, .kind = @tagName(y.chord.kind), .bass = y.chord.bass };
    return .{ .long = h.long, .tonic = if (h.key) |k| k.tonic else null, .scale = if (h.key) |k| theory.key.scales[k.scale].name else "", .chords = all, .voices = h.voicing.count, .spacing = h.voicing.lay, .bass = h.voicing.bass };
}
fn takeHarmony(h: *theory.Harmony, f: *const File.Harmony) !void {
    if (f.long > theory.Harmony.longest or f.voices < 2 or f.voices > theory.voices.most) return error.NotAProject;
    h.voicing = .{ .count = f.voices, .lay = f.spacing, .bass = f.bass };
    for (f.chords) |*x| {
        if (x.root > 11 or (x.bass orelse 0) > 11 or x.at >= f.long) return error.NotAProject;
        const kind = std.meta.stringToEnum(theory.Chord.Kind, x.kind) orelse return error.NewerVersion;
        if (!h.put(x.at, .{ .root = x.root, .kind = kind, .bass = x.bass })) return error.NotAProject;
    }
    if (f.tonic) |tonic| {
        if (tonic > 11) return error.NotAProject;
        const scale = for (&theory.key.scales, 0..) |*x, i| {
            if (std.mem.eql(u8, x.name, f.scale)) break i;
        } else return error.NewerVersion;
        h.key = .{ .tonic = tonic, .scale = @intCast(scale) };
    }
    h.resize(f.long);
}
/// Whether a score has written something on it.
fn marked(c: *const File.Clip) bool {
    return c.touches.len > 0 or c.meter != 0 or c.swing;
}
/// It is stretched as a whole mix.
fn whole(e: *const File.Clip) bool {
    return if (e.sound) |*x| std.mem.eql(u8, x.warp, @tagName(Tape.Warp.mix)) else false;
}
fn bent(c: *const File.Clip) bool {
    return if (c.sound) |*w| for (w.takes) |*t| {
        if (t.pins.len > 0) break true;
    } else false else false;
}
/// A clip as it is written.
/// Another number whenever anything changes that linked clips share.
pub fn fingerprint(alloc: std.mem.Allocator, s: *const Session, slot: *const Session.Slot) !u64 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    var e = try clipOf(arena.allocator(), s, slot);
    e.then = null;
    e.launch = null;
    const text = try std.json.Stringify.valueAlloc(arena.allocator(), e, .{});
    // Zero means that nobody has looked yet.
    return std.hash.Wyhash.hash(1, text) | 1;
}
fn clipOf(a: std.mem.Allocator, s: *const Session, slot: *const Session.Slot) !File.Clip {
    var e = File.Clip{ .name = try a.dupe(u8, slot.name.text()), .then = if (slot.then.on()) slot.then else null, .launch = if (slot.at != .song) slot.at else null, .link = if (slot.link != 0) slot.link else null, .steps = @intCast(slot.steps()), .knobs = try lanesOf(a, s, slot.lanes()) };
    switch (slot.body) {
        .notes => |*own| {
            const c = &own.clip;
            const notes = try a.alloc([5]u32, c.count);
            var cells: std.ArrayList([6]u32) = .empty;
            var locks: std.ArrayList([2]u32) = .empty;
            var conditions: std.ArrayList([3]u32) = .empty;
            var touches: std.ArrayList([3]u32) = .empty;
            var sung: std.ArrayList(File.Sung) = .empty;
            var expression: std.ArrayList(File.Gesture) = .empty;
            for (notes, c.notes(), 0..) |*y, n, at| {
                y.* = .{ n.start, n.length, n.lane, n.pitch, n.velocity };
                const g = &n.expression;
                if (g.member.id != 0) try expression.append(a, .{ .note = @intCast(at), .member = g.member, .release = g.release, .points = try a.dupe(midi.Mpe.Point, g.points(&c.gestures)) });
                if (n.locks != 0) try locks.append(a, .{ @intCast(at), n.locks });
                if (n.condition != 0 or n.chance_group != 0) try conditions.append(a, .{ @intCast(at), n.condition, n.chance_group });
                if (n.chance < 100 or n.repeats > 1 or n.offset > 0 or n.backwards or n.voice > 0) try cells.append(a, .{ @intCast(at), n.chance, n.repeats, n.offset, @intFromBool(n.backwards), n.voice });
                if (n.touch != .plain or n.sign != .auto) try touches.append(a, .{ @intCast(at), @backingInt(n.touch), @backingInt(n.sign) });
                if (n.sung.on()) try sung.append(a, .{ .note = @intCast(at), .text = try a.dupe(u8, n.sung.text()), .after = @backingInt(n.sung.after) });
            }
            e.cells = cells.items;
            e.locks = locks.items;
            e.conditions = conditions.items;
            e.touches = touches.items;
            e.words = sung.items;
            e.expression = expression.items;
            e.meter = c.meter;
            e.swing = c.swing;
            e.style = @tagName(own.style);
            e.seed = own.seed;
            e.part = @tagName(own.part);
            e.takes = own.takes;
            e.generator_keys = c.pattern.keys;
            e.generator_route = c.generator_route;
            if (!std.meta.eql(c.favorites, Track.Favorites{})) e.favorites = c.favorites;
            e.chrono = try ChronoPattern.capture(a, c);
            e.sequencer = c.sequencer;
            e.silent = c.silent;
            e.notes = notes;
            var wheels: std.ArrayList(File.Wheel) = .empty;
            var i: usize = 0;
            while (c.curves.from(i)) |curve| : (i += curve.len) {
                const w = curve[0].wheel;
                if (w.knob) break;
                try wheels.append(a, .{ .lane = w.lane, .number = w.number(), .key = w.key(), .corners = try cornersOf(a, curve) });
            }
            e.wheels = wheels.items;
        },
        .sound => |*c| {
            const comp = &c.comp;
            const all = try a.alloc(File.Take, comp.count);
            for (all, comp.takes[0..comp.count]) |*y, *t| {
                const pins = try a.alloc(File.Pin, t.list().len);
                for (pins, t.list()) |*p, q| p.* = .{ .frame = q.frame, .at = q.at };
                y.* = .{ .path = if (t.sound) |z| z.path else "", .from = t.from, .tempo = t.tempo, .number = t.number, .muted = t.muted, .liked = t.liked, .part = if (t.sound) |z| .from(z) else null, .pins = pins };
            }
            const parts = try a.alloc([2]u32, comp.cuts);
            for (parts, comp.parts[0..comp.cuts]) |*y, p| y.* = .{ p.at, if (p.take < comp.count) comp.takes[p.take].number else 0 };
            e.sound = .{ .warp = @tagName(c.warp), .gain = c.gain, .inverted = c.inverted, .fade_in = c.fade_in, .fade_out = c.fade_out, .shape = c.shape, .chop = c.chop, .stop = c.stop, .filter = c.filter, .transpose = c.transpose, .cents = c.cents, .reverse = c.reverse, .loop = c.loop, .fade = comp.fade, .last = comp.last, .takes = all, .parts = parts };
        },
    }
    return e;
}
/// What a track has on the timeline, also what has only just been played onto it.
fn lineOf(a: std.mem.Allocator, s: *const Session, i: usize, here: i64) !?File.Laid {
    var line = try s.chronicle.kept(s, i, here);
    defer Timeline.free(s.engine.alloc, &line);
    if (line.items.len == 0) return null;
    const leaves = try Timeline.leavesOf(a, line.items);
    const clips = try a.alloc(File.Clip, leaves.count());
    for (clips, leaves.keys()) |*x, l| {
        x.* = try clipOf(a, s, &l.slot);
        if (l.slot.body != .notes) continue;
        const c = &l.slot.body.notes.clip;
        if (c.native_key != null) x.arranged = .{
            .key = .{ .tonic = c.settings.root, .scale = c.settings.scale },
            .chords = if (c.scene_chords.on()) try harmonyOf(a, &c.scene_chords) else null,
        };
    }
    const blocks = try a.alloc(File.Block, line.items.len);
    for (blocks, line.items) |*x, *b| x.* = .{ .clip = @intCast(leaves.getIndex(b.leaf).?), .at = b.at, .long = b.long, .from = b.from, .edges = if (b.edges.any()) b.edges else null };
    return .{ .clips = clips, .blocks = blocks };
}

/// A new project from a text, ready to play.
pub fn read(alloc: std.mem.Allocator, rate: f64, text: []const u8) !*Session {
    return parse(alloc, rate, text, .{});
}
/// The same without its plug-ins, which only hold their places.
pub fn readAsleep(alloc: std.mem.Allocator, rate: f64, text: []const u8) !*Session {
    return parse(alloc, rate, text, .{ .asleep = true });
}
/// The same song once more, with sounds that were gone in the places where they are now.
pub fn readMoved(alloc: std.mem.Allocator, s: *const Session, text: []const u8, moved: []const Moved) !*Session {
    return parse(alloc, s.engine.rate, text, .{ .near = s, .moved = moved });
}
/// The same project once more at another rate, for whoever plays it into a file
/// while this one goes on. It borrows the sounds of the audio tracks.
pub fn fork(alloc: std.mem.Allocator, s: *const Session, rate: f64) !*Session {
    // The song goes on in the meantime.
    const here = Timeline.place(s);
    const text = try compose(alloc, s, .whole, here);
    defer alloc.free(text);
    const copy = try parse(alloc, rate, text, .{ .like = s, .here = here });
    // The clock of a device may be what counts.
    if (s.engine.measured.load(.monotonic) != 0) steady(copy, s.engine.speed());
    return copy;
}
/// The same project once more at another rate, which takes its place. They share the
/// sounds.
pub fn again(alloc: std.mem.Allocator, s: *const Session, rate: f64) !*Session {
    const here = Timeline.place(s);
    const text = try compose(alloc, s, .whole, here);
    defer alloc.free(text);
    return parse(alloc, rate, text, .{ .like = s, .here = here, .stays = true });
}
/// The same tempo from the beginning to the end.
pub fn steady(s: *Session, bpm: f64) void {
    s.time.meters = .{};
    s.time.tempos.clearRetainingCapacity();
    Timeline.setTempo(s, 0, bpm);
    Timeline.tell(s);
}
/// Where a file was, and where it is.
pub const Moved = struct { from: []const u8, to: []const u8 };
pub const Source = struct {
    moved: []const Moved = &.{},
    /// Where the sounds are looked for that have moved.
    folders: []const []const u8 = &.{},
    /// Copies that were made of files. They count only if the file itself is gone.
    copies: []const Moved = &.{},
    /// The project that this is a copy of, and where that was when it was written.
    like: ?*const Session = null,
    here: i64 = 0,
    /// The copy outlives it, and somebody hears that one.
    stays: bool = false,
    /// The same song at another time. They share the sounds that both have, and
    /// what is new in either has a number that the other does not know.
    near: ?*const Session = null,
    /// The plug-ins only hold their places.
    asleep: bool = false,

    fn now(x: *const Source, path: []const u8) []const u8 {
        for (x.moved) |*m| if (std.mem.eql(u8, m.from, path)) return m.to;
        return path;
    }
};
/// The other version of the song has it already.
fn sharedAt(s: *const Session, path: []const u8, part: ?File.Part) ?*Tape.Sound {
    for (s.strips.items) |x| if (x.module.state == .tape and part == null) {
        if (x.module.state.tape.deck.sound) |y| if (std.mem.eql(u8, y.path, path)) return y;
    };
    var all = Session.Walk{ .s = s };
    while (all.next()) |c| if (c.body == .sound and !c.recording()) {
        const comp = &c.body.sound.comp;
        for (comp.takes[0..comp.count]) |*t| {
            var next = t.sound;
            while (next) |y| : (next = if (y.origin) |o| o.sound else null) {
                if (y.frames.len > 0 and std.mem.eql(u8, y.path, path) and File.Part.same(.from(y), part)) return y;
            }
        }
    };
    return null;
}
/// Sounds that have moved are looked for beside the project, by themselves or in
/// the folder that they were in.
fn soundAt(alloc: std.mem.Allocator, path: []const u8, source: *const Source) !*Tape.Sound {
    if (Sound.open(alloc, path)) |x| return x else |e| if (e == error.OutOfMemory) return e;
    for (source.copies) |*m| if (std.mem.eql(u8, m.from, path)) {
        if (Sound.open(alloc, m.to)) |x| return x else |e| if (e == error.OutOfMemory) return e;
    };
    const name = std.fs.path.basename(path);
    const inside = std.fs.path.basename(std.fs.path.dirname(path) orelse "");
    for (source.folders) |folder| for ([_][]const u8{ "", inside }) |within| {
        const beside = try std.fs.path.join(alloc, &.{ folder, within, name });
        defer alloc.free(beside);
        if (Sound.open(alloc, beside)) |x| return x else |e| if (e == error.OutOfMemory) return e;
    };
    return Tape.Sound.missing(alloc, path);
}
fn takeWheel(c: *Curves, w: *const File.Wheel) bool {
    if (w.number >= midi.numbers or w.key != null and w.number != midi.pressure) return false;
    return takeCorners(c, Curves.Wheel.of(w.lane, w.number, w.key), w.corners, Track.Clip.max_steps * Track.ticks_per_step, null);
}
fn takeCorners(c: *Curves, w: Curves.Wheel, corners: File.Corners, limit: i64, change: ?Divisions) bool {
    if (corners.len > Curves.most or c.of(w).len > 0) return false;
    var points: [Curves.most]Curves.Point = undefined;
    for (points[0..corners.len], corners, 0..) |*p, x, i| {
        if (x.len < 2 or x.len > 3 or x[0] < 0 or x[0] >= limit or i > 0 and x[0] <= corners[i - 1][0]) return false;
        p.* = .{ .at = @intCast(x[0]), .value = @intCast(std.math.clamp(x[1], w.least(), Curves.full)), .wheel = w, .bend = if (x.len < 3 or w.steps()) 0 else @intCast(std.math.clamp(x[2], -Curves.bent, Curves.bent)) };
        if (change) |d| p.value = d.corner(p.value);
    }
    return c.put(w, points[0..corners.len]);
}
/// What this version does not know, and what is not there any more, is left out.
pub fn takeLanes(s: *const Session, ids: *const std.AutoHashMapUnmanaged(u32, *Module), c: *Curves, lanes: []const File.Lane) bool {
    for (lanes) |*x| {
        const k = knobAt(s, ids, x.module, x.pad, x.setting) orelse continue;
        const m = s.patch.find(k.id).?;
        if (!m.movable(k.index) or x.corners.len == 0) continue;
        const w = c.place(k, m.about.params[k.index].labels != null) orelse return false;
        const limit: i64 = if (c == &s.time.lanes) Timeline.longest else Track.Clip.max_steps * Track.ticks_per_step;
        if (!takeCorners(c, w, x.corners, limit, Divisions.change(m, k.index, x.choice_max))) return false;
    }
    return true;
}
/// The sounds that were opened so far, each by its place or by the one that it is
/// a copy of. Many clips and takes can share one.
pub const Shelf = struct {
    alloc: std.mem.Allocator,
    source: Source,
    paths: std.StringHashMapUnmanaged(*Tape.Sound) = .empty,
    lent: std.AutoHashMapUnmanaged(*Tape.Sound, *Tape.Sound) = .empty,
    /// What was taken out of other sounds.
    parts: std.ArrayList(*Tape.Sound) = .empty,
    pub fn deinit(x: *Shelf) void {
        for (x.parts.items) |y| y.release();
        x.parts.deinit(x.alloc);
        var a = x.paths.valueIterator();
        while (a.next()) |y| y.*.release();
        x.paths.deinit(x.alloc);
        var b = x.lent.valueIterator();
        while (b.next()) |y| y.*.release();
        x.lent.deinit(x.alloc);
    }
    /// Whoever gets it lets go of it. `like` is where a copy of a project gets it.
    fn get(x: *Shelf, t: *const File.Take, like: ?*Tape.Sound) !*Tape.Sound {
        const s = if (x.source.like == null) (if (t.part) |p| try x.partAt(t.path, p) else try x.wholeAt(t.path)) else if (like) |z| x.lent.get(z) orelse blk: {
            const new = if (x.source.stays) z else try z.lend();
            if (x.source.stays) z.refs += 1;
            errdefer new.release();
            try x.lent.put(x.alloc, z, new);
            break :blk new;
        } else return Tape.Sound.missing(x.alloc, t.path);
        s.refs += 1;
        return s;
    }
    fn wholeAt(x: *Shelf, place: []const u8) !*Tape.Sound {
        const path = x.source.now(place);
        if (x.paths.get(path)) |y| return y;
        const new = x.shared(path, null) orelse try soundAt(x.alloc, path, &x.source);
        errdefer new.release();
        try x.paths.put(x.alloc, path, new);
        return new;
    }
    fn partAt(x: *Shelf, place: []const u8, old: File.Part) !*Tape.Sound {
        const path = x.source.now(place);
        var part = old;
        part.of = x.source.now(old.of);
        for (x.parts.items) |y| if (std.mem.eql(u8, y.path, path) and File.Part.same(.from(y), part)) return y;
        const new = blk: {
            // A stem may still play while its source was missing. If the file
            // has returned at the same path, keep the old stem intact for undo.
            if (x.shared(path, part)) |stem| {
                var origin = stem.origin.?;
                if (origin.sound.frames.len != 0) break :blk stem;
                errdefer stem.release();
                origin.sound = try x.wholeAt(part.of);
                if (origin.sound.frames.len == 0) break :blk stem;
                const copy = try stem.keep(stem.frames.len);
                errdefer copy.release();
                try copy.belong(origin);
                stem.release();
                break :blk copy;
            }
            const origin = Tape.Sound.Origin{ .sound = try x.wholeAt(part.of), .from = part.at, .stream = std.meta.stringToEnum(Tape.Sound.Stream, part.what) orelse return error.NewerVersion };
            const y = try soundAt(x.alloc, path, &x.source);
            errdefer y.release();
            try y.belong(origin);
            break :blk y;
        };
        errdefer new.release();
        try x.parts.append(x.alloc, new);
        return new;
    }
    fn shared(x: *const Shelf, path: []const u8, part: ?File.Part) ?*Tape.Sound {
        const y = sharedAt(x.source.near orelse return null, path, part) orelse return null;
        y.refs += 1;
        return y;
    }
};
fn pinsFrom(alloc: std.mem.Allocator, all: []const File.Pin) !?*Pins {
    if (all.len > Pins.most) return error.NotAProject;
    const room = try alloc.alloc(Pins.Pin, all.len);
    defer alloc.free(room);
    for (room, all) |*p, q| p.* = .{ .frame = q.frame, .at = if (@abs(q.at) < 1e12) Pins.clean(q.at) else return error.NotAProject };
    return if (Pins.fits(room)) .create(alloc, room) else error.NotAProject;
}
/// All takes of a clip, and what is heard of them. A file that is gone leaves its
/// place, and what does not fit together is left out.
fn takeSounds(shelf: *Shelf, w: *const File.Audio, like: ?*const Tape.Comp) !Tape.Comp {
    const alone = [1]File.Take{.{ .path = w.path, .from = w.from, .tempo = w.tempo }};
    const all = if (w.takes.len == 0) &alone else w.takes;
    if (all.len > Tape.Comp.most) return error.NotAProject;
    var x = Tape.Comp{};
    errdefer x.release();
    for (all, 0..) |*t, i| {
        const number = std.math.cast(u16, t.number) orelse return error.NotAProject;
        if (number <= x.last) return error.NotAProject;
        const y = try shelf.get(t, if (like) |l| l.takes[i].sound else null);
        x.last = number - 1;
        const at = x.add(.{ .sound = y, .from = t.from, .tempo = std.math.clamp(t.tempo, 1000, 99900), .muted = t.muted, .liked = t.liked }) catch unreachable;
        const take = &x.takes[at];
        if (t.pins.len > 0) take.pins = try pinsFrom(shelf.alloc, t.pins);
        if (y.frames.len > 0) take.from = @min(t.from, @as(u32, @intFromFloat(std.math.clamp(Pins.placeOf(take.list(), @floatFromInt(y.frames.len - 1)), 0, std.math.maxInt(u32)))));
    }
    x.last = @max(x.last, std.math.lossyCast(u16, w.last));
    x.fade = @intCast(std.math.clamp(w.fade, 1, Tape.Comp.longest));
    for (w.parts, 0..) |p, i| {
        const take = if (p[1] == 0) Tape.Comp.silence else x.find(p[1]) orelse Tape.Comp.silence;
        if (i == 0) x.parts[0].take = take else if (p[0] >= x.parts[x.cuts - 1].at +| Tape.Comp.least and p[0] < Tape.Clip.max_steps * Track.ticks_per_step and x.cuts < Tape.Comp.most_parts) {
            x.parts[x.cuts] = .{ .at = p[0], .take = take };
            x.cuts += 1;
        }
    }
    return x;
}
/// The clip that a file describes, for a track. It is in no place yet, and whoever
/// gets it keeps it until `discard`. `like` is the one that it is a copy of.
pub fn clipFrom(s: *Session, i: usize, c: *const File.Clip, ids: *const std.AutoHashMapUnmanaged(u32, *Module), shelf: *Shelf, like: ?*const Session.Slot) !*Session.Slot {
    const sort = s.strips.items[i].sort();
    if (c.sound) |*w| {
        if (sort != .audio or c.usesScene()) return error.NotAProject;
        const x = try s.soundSlot(try takeSounds(shelf, w, if (like) |l| &l.body.sound.comp else null));
        errdefer s.discard(x);
        const y = &x.body.sound;
        y.warp = std.meta.stringToEnum(Tape.Warp, w.warp) orelse return error.NewerVersion;
        y.gain = std.math.clamp(w.gain, -70, 24);
        y.transpose = std.math.clamp(w.transpose, -48, 48);
        y.cents = std.math.clamp(w.cents, -50, 50);
        y.reverse = w.reverse;
        y.inverted = w.inverted;
        y.fade_in = std.math.clamp(w.fade_in, 0, 1000);
        y.fade_out = std.math.clamp(w.fade_out, 0, 1000);
        y.shape = w.shape;
        y.chop = std.math.clamp(w.chop, 0, @as(i32, ClipFx.chops.len - 1));
        y.stop = std.math.clamp(w.stop, 0, @as(i32, ClipFx.stops.len - 1));
        y.filter = std.math.clamp(w.filter, -100, 100);
        y.loop = w.loop;
        y.steps = std.math.clamp(c.steps, 1, Tape.Clip.max_steps);
        if (!takeLanes(s, ids, &y.curves, c.knobs)) return error.NotAProject;
        x.name = .from(c.name);
        if (c.then) |t| x.then = t;
        if (c.launch) |t| x.at = t;
        x.link = c.link orelse 0;
        return x;
    }
    if (sort != .midi) return error.NotAProject;
    const style = std.meta.stringToEnum(Session.Style, c.style) orelse return error.NewerVersion;
    const x = try s.blankSlot(i);
    errdefer s.discard(x);
    x.name = .from(c.name);
    if (c.then) |t| x.then = t;
    if (c.launch) |t| x.at = t;
    x.link = c.link orelse 0;
    const slot = &x.body.notes;
    slot.style = style;
    slot.seed = c.seed;
    slot.part = std.meta.stringToEnum(Session.Part, c.part) orelse return error.NewerVersion;
    slot.takes = c.takes;
    slot.clip.dress(.{ .id = style, .part = slot.part, .alts = slot.takes }, c.seed);
    for (c.generator_keys) |k| if (k) |key| {
        if (!key.valid()) return error.NotAProject;
    };
    if (c.arranged) |arranged| {
        if (!arranged.key.valid()) return error.NotAProject;
        var harmony: theory.Harmony = .{};
        if (arranged.chords) |*h| try takeHarmony(&harmony, h);
        const row = Session.Scene{ .key = arranged.key, .follow_chords = harmony.on() };
        _ = row.apply(x, &harmony);
    }
    slot.clip.generator_route = c.generator_route;
    if (c.favorites) |*bank| {
        if (!bank.valid()) return error.NotAProject;
        slot.clip.favorites = bank.*;
    }
    slot.clip.pattern.keys = c.generator_keys;
    if (c.chrono) |f| try f.restore(&slot.clip);
    slot.clip.sequencer = c.sequencer;
    slot.clip.silent = c.silent;
    slot.clip.steps = std.math.clamp(c.steps, 1, Track.Clip.max_steps);
    slot.clip.meter = c.meter;
    slot.clip.swing = c.swing;
    for (c.notes) |n| {
        if (n[2] >= Track.lanes or n[3] > 127 or n[4] > 127 or n[0] >= Track.Clip.max_steps * Track.ticks_per_step) return error.NotAProject;
        _ = slot.clip.add(.{ .start = n[0], .length = std.math.clamp(n[1], 1, Track.Clip.max_steps * Track.ticks_per_step), .lane = @intCast(n[2]), .pitch = @intCast(n[3]), .velocity = @intCast(@max(1, n[4])) });
    }
    for (c.expression) |g| {
        if (g.note >= slot.clip.count or g.member.id == 0 or g.member.range == 0 or g.member.range > 96 or g.points.len > midi.Mpe.limit) return error.NotAProject;
        const to = &slot.clip.played[g.note].expression;
        if (to.member.id != 0) return error.NotAProject;
        var curve = midi.Mpe.Gesture{ .member = g.member, .release = g.release };
        for (g.points) |p| curve.put(p);
        if (curve.count != g.points.len or !slot.clip.gestures.put(slot.clip.played[0..slot.clip.count], to, &curve)) return error.NotAProject;
    }
    for (c.cells) |cell| {
        if (cell[0] >= slot.clip.count or cell[1] > 100 or cell[2] < 1 or cell[2] > 16 or cell[3] > 99 or cell[4] > 1 or cell[5] > 7) return error.NotAProject;
        const n = &slot.clip.played[cell[0]];
        n.chance = @intCast(cell[1]);
        n.repeats = @intCast(cell[2]);
        n.offset = @intCast(cell[3]);
        n.backwards = cell[4] == 1;
        n.voice = @intCast(cell[5]);
    }
    for (c.locks) |item| {
        if (item[0] >= slot.clip.count) return error.NotAProject;
        slot.clip.played[item[0]].locks = item[1];
    }
    for (c.conditions) |item| {
        if (item[0] >= slot.clip.count or item[1] >= Track.Clip.Played.conditions.len or item[2] > 7) return error.NotAProject;
        const n = &slot.clip.played[item[0]];
        n.condition = @intCast(item[1]);
        n.chance_group = @intCast(item[2]);
    }
    for (c.touches) |t| {
        if (t[0] >= slot.clip.count or t[1] >= std.enums.values(Track.Touch).len or t[2] > 3) return error.NotAProject;
        const n = &slot.clip.played[t[0]];
        n.touch = @fromBackingInt(@intCast(t[1]));
        n.sign = @fromBackingInt(@intCast(t[2]));
    }
    for (c.words) |*w| {
        if (w.note >= slot.clip.count or w.after > 2 or !std.unicode.utf8ValidateSlice(w.text)) return error.NotAProject;
        slot.clip.played[w.note].sung = .of(w.text, @fromBackingInt(w.after));
    }
    for (c.wheels) |w| if (!takeWheel(&slot.clip.curves, &w)) return error.NotAProject;
    if (!takeLanes(s, ids, &slot.clip.curves, c.knobs)) return error.NotAProject;
    return x;
}
/// What a track has on the timeline. `left` is how many blocks the song may still
/// have.
pub fn takeLine(s: *Session, i: usize, l: *const File.Laid, ids: *const std.AutoHashMapUnmanaged(u32, *Module), shelf: *Shelf, source: *const Source, left: *usize) !void {
    const alloc = s.engine.alloc;
    if (l.blocks.len > left.* or l.clips.len > l.blocks.len) return error.NotAProject;
    left.* -= l.blocks.len;
    var old = if (source.like) |o| try o.chronicle.kept(o, i, source.here) else Timeline.Line.empty;
    defer Timeline.free(alloc, &old);
    var models = try Timeline.leavesOf(alloc, old.items);
    defer models.deinit(alloc);
    const leaves = try alloc.alloc(*Timeline.Leaf, l.clips.len);
    defer alloc.free(leaves);
    var n: usize = 0;
    defer for (leaves[0..n]) |x| x.release();
    for (leaves, l.clips, 0..) |*x, *c, k| {
        const slot = try clipFrom(s, i, c, ids, shelf, if (source.like != null) &models.keys()[k].slot else null);
        defer s.discard(slot);
        x.* = try .create(alloc, slot);
        n += 1;
    }
    const line = &s.strips.items[i].line;
    try line.ensureTotalCapacity(alloc, l.blocks.len);
    var last: i64 = 0;
    for (l.blocks) |*b| {
        if (b.clip >= leaves.len or b.at < last or b.at > Timeline.longest or b.long < Timeline.shortest or b.long > Timeline.longest - b.at or b.from < 0 or b.from > 1 << 40) return error.NotAProject;
        last = b.at + b.long;
        // Notes have no fades. An earlier version could write those of the sound that
        // they were heard in, and such a song still has to open.
        var edges = b.edges orelse Timeline.Edges{};
        if (!edges.valid(b.long)) return error.NotAProject;
        if (leaves[b.clip].slot.body != .sound) edges = .{};
        line.appendAssumeCapacity(.{ .id = Timeline.number(s), .edges = edges, .at = b.at, .long = b.long, .from = b.from, .leaf = leaves[b.clip].hold() });
    }
    Timeline.settle(s, i);
}
fn parse(alloc: std.mem.Allocator, rate: f64, text: []const u8, source: Source) !*Session {
    const parsed = std.json.parseFromSlice(File, alloc, text, .{ .ignore_unknown_fields = true }) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
    defer parsed.deinit();
    return make(alloc, rate, &parsed.value, source);
}
/// What a file says of a track, apart from its clips and its number.
pub fn stripFrom(t: *const File.Column, module: *Module, channel: *Module, ids: *const Copies, keys: u32) !Session.Strip {
    const x = Session.Strip{
        .module = module,
        .channel = channel,
        .name = .from(t.name),
        .made = if (t.made) |y| .from(y) else null,
        .keys = @intCast(@min(t.keys orelse keys, Track.lanes - 1)),
        .source = if (t.from) |y| .{ .from = if (!y.always) .open else if (y.device == null) .all else .one, .device = .from(y.device orelse ""), .channel = @intCast(@min(y.channel, 16)), .zone = y.zone } else .{},
        .mode = std.meta.stringToEnum(Session.Hands.Mode, t.mode) orelse return error.NewerVersion,
        .group = t.group,
        .leader = if (ids.get(t.into)) |m| m.id else 0,
        .under = if (ids.get(t.under)) |m| m.id else 0,
        .folded = t.folded,
        .stem = if (t.stem) |y| std.meta.stringToEnum(Session.Stem, y) else null,
        .role = if (t.chrono_roles) |roles| roles.song else .auto,
        .roles = if (t.chrono_roles) |roles| roles.rows else @splat(null),
    };
    if (t.chrono_roles != null and module.kind != .track) return error.NotAProject;
    const zone = x.source.zone;
    if (zone.reserved != 0 or zone.members == 0 or zone.range == 0 or zone.range > 96 or (zone.mode != .off and module.kind != .track)) return error.NotAProject;
    return x;
}
fn stageText(value: []const u8) !Label {
    const result = Label.from(value);
    if (!std.mem.eql(u8, value, result.text())) return error.NotAProject;
    return result;
}
fn takeSet(s: *Session, ids: *const Copies, show: File.Set) !void {
    if (show.sections.len > Timeline.SetList.most) return error.NotAProject;
    const set = &s.time.set;
    set.last = show.last;
    for (show.sections) |*entry| {
        if (entry.id == 0 or set.index(entry.id) != null or entry.at < 0 or entry.at > Timeline.longest or entry.count > Timeline.Click.most) return error.NotAProject;
        const backup = if (entry.backup == 0 or entry.backup == Timeline.SetList.missing_backup)
            entry.backup
        else if (ids.get(entry.backup)) |m|
            backupOf(s, m.id)
        else
            Timeline.SetList.missing_backup;
        set.rows[set.len] = .{
            .id = entry.id,
            .at = entry.at,
            .title = try stageText(entry.title),
            .key = try stageText(entry.key),
            .cue = try stageText(entry.cue),
            .count = entry.count,
            .transition = entry.transition,
            .backup = backup,
        };
        set.len += 1;
        set.last = @max(set.last, entry.id);
    }
}
fn make(alloc: std.mem.Allocator, rate: f64, f: *const File, source: Source) !*Session {
    if (f.symbiosis > version) return error.NewerVersion;
    try f.validateCables();
    const s = try Session.blank(alloc, rate);
    errdefer s.destroy();
    Timeline.setTempo(s, 0, f.tempo);
    s.snap = f.snap;
    s.patch.offline = source.like != null and !source.stays;
    s.bounce.name = .from(f.export_name);
    // What cannot be read looks like the rest of the window.
    for (f.skins) |*x| if (Skin.heard(x)) |skin| try s.keepSkin(&skin) else |_| {};
    for (f.@"export") |x| if (std.meta.stringToEnum(Options.Id, x.name)) |id| {
        _ = s.bounce.set(id, x.value);
    };

    var ids: std.AutoHashMapUnmanaged(u32, *Module) = .empty;
    defer ids.deinit(alloc);
    var given: Numbers = if (source.like) |l| .{ .copy = l } else numbersOf(f, source.near);
    // Those that sleep in the other one do so here, and nobody else.
    const twin = source.like orelse source.near;
    const drowsy = source.asleep or twin != null and twin.?.drowsy;
    for (f.modules) |*e| {
        const other = if (twin) |t| t.patch.find(e.id) else null;
        s.drowsy = drowsy and !(other != null and other.?.state == .plugin and other.?.state.plugin.core != null);
        const m = try build(alloc, s, e, &given);
        if (try ids.fetchPut(alloc, e.id, m) != null) return error.NotAProject;
    }
    s.drowsy = drowsy;
    if (given == .file) s.patch.last_id = given.file;
    if (source.near) |n| s.last_clip = n.last_clip;
    if (source.like) |l| {
        s.patch.last_id = l.patch.last_id;
        // In the same order they do everything alike, to the last bit.
        std.mem.sort(*Module, s.patch.modules.items, &l.patch, struct {
            fn before(p: *const @TypeOf(l.patch), a: *Module, b: *Module) bool {
                return p.indexOf(a.id).? < p.indexOf(b.id).?;
            }
        }.before);
    }
    // Owners can come after what they own.
    for (f.modules, s.places.items) |e, *p| p.owner = if (ids.get(e.track)) |m| m.id else 0;
    for (0..f.cables.len) |i| {
        var c = f.cable(i);
        c.from = (ids.get(c.from) orelse return error.NotAProject).id;
        c.to = (ids.get(c.to) orelse return error.NotAProject).id;
        s.patch.connectCable(c) catch |e| switch (e) {
            error.OutOfMemory => return e,
            // Earlier versions could write a cable twice.
            error.AlreadyConnected => if (f.symbiosis >= wiring_version) return error.NotAProject,
            else => return error.NotAProject,
        };
    }
    try takeReins(s, &ids, f.macros);
    if (f.surface) |*surface| try takeSurface(s, &ids, surface);
    if (f.scene_settings.len > Session.scenes) return error.NotAProject;
    for (f.scene_settings, 0..) |row, i| {
        if (!row.valid()) return error.NotAProject;
        s.scene_settings[i] = row;
    }
    s.out = ids.get(f.output) orelse return error.NotAProject;
    if (s.out.kind != .out) return error.NotAProject;
    for (f.mixes) |v| {
        if (v.slot >= s.mix.scenes.len) return error.NotAProject;
        const m = ids.get(v.module) orelse return error.NotAProject;
        const i = m.settingIndex(v.setting) orelse continue;
        const p = m.about.params[i];
        if (Session.Mix.eligible(m, i)) try s.mix.scenes[v.slot].append(alloc, .{ .id = m.id, .index = @intCast(i), .value = std.math.clamp(v.value, p.min, p.max) });
    }
    for (s.mix.scenes) |scene| try Session.Mix.order(scene.items);

    if (f.tracks.len == 0 or f.tracks.len > Session.max_strips) return error.NotAProject;
    var numbers: Session.Bits = 0;
    var sends: u32 = 0;
    var left: usize = most_blocks;
    var shelf = Shelf{ .alloc = alloc, .source = source };
    defer shelf.deinit();
    var cross: ?f32 = null;
    for (f.tracks) |t| {
        const module = ids.get(t.module) orelse return error.NotAProject;
        const channel = ids.get(t.channel) orelse return error.NotAProject;
        if (channel.kind != .channel or s.fixed(module.id) or s.fixed(channel.id)) return error.NotAProject;
        var x = try stripFrom(&t, module, channel, &ids, f.keys);
        x.number = std.math.cast(u8, t.number) orelse return error.NotAProject;
        x.send = std.math.cast(u8, t.send) orelse return error.NotAProject;
        if (module != channel and module.kind != .track and module.kind != .tape) return error.NotAProject;
        if (t.group and module != channel) return error.NotAProject;
        if (t.deck) |y| {
            if (module.kind != .tape or y.number >= 6 or @import("decks.zig").get(s, y.number) != null) return error.NotAProject;
            const z = module.state.tape;
            const cfg = y.settings;
            if (!(cfg.bpm >= 20 and cfg.bpm <= 400 and cfg.anchor >= 0 and cfg.anchor <= Tape.Sound.seconds and cfg.level >= 0 and cfg.level <= 1 and cfg.speed >= 0.84 and cfg.speed <= 1.16 and cfg.cross >= 0 and cfg.cross <= 1)) return error.NotAProject;
            if (cross != null and cross.? != cfg.cross) return error.NotAProject;
            cross = cfg.cross;
            for (y.pads) |v| if (v) |p| if (!(p >= 0 and p <= Tape.Sound.seconds)) return error.NotAProject;
            z.deck_number = y.number;
            z.song = y.song;
            z.pads = y.pads;
            var setup = cfg;
            setup.cue = false;
            z.deck.set(setup);
            if (y.path.len > 0) {
                const like = if (source.like) |l| l.strips.items[s.strips.items.len].module.state.tape.sourceOf() else null;
                const sound = try shelf.get(&.{ .path = y.path }, like);
                if (sound.frames.len == 0) z.offline = sound else {
                    defer sound.release();
                    try z.deck.load(alloc, sound);
                }
            }
            if (y.pins.len > 0) {
                const pins = try pinsFrom(alloc, y.pins);
                defer if (pins) |p| p.release();
                try z.deck.pin(alloc, Pins.listOf(pins));
            }
        }
        if (x.number >= Session.max_strips or numbers >> @intCast(x.number) & 1 != 0) return error.NotAProject;
        numbers |= Session.bit(x.number);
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
        for (t.clips) |*c| {
            const spot = Session.Spot{ .strip = i, .scene = c.scene };
            if (c.scene >= Session.scenes or s.at(spot) != null) return error.NotAProject;
            if (c.arranged != null) return error.NotAProject;
            const slot = try clipFrom(s, i, c, &ids, &shelf, if (source.like) |l| l.at(spot).? else null);
            s.strips.items[i].clips[c.scene] = slot;
        }
        if (t.line) |*l| try takeLine(s, i, l, &ids, &shelf, &source, &left);
        s.quantize = if (f.launch) |when| if (when == .song) .bar else when else .bar;
        const launched = if (t.launched) |l| l < Session.scenes and s.at(.{ .strip = i, .scene = l }) != null else false;
        if (launched) s.launch(.{ .strip = i, .scene = t.launched.? }) else if (t.away) s.stop(i) else s.back(i);
        // It stays with the grid even where the timeline has nothing yet.
        if (t.away) s.strips.items[i].away = true;
    }
    if (f.symbiosis >= scene_version or f.scene_settings.len > 0) s.syncScenes();
    @import("linked.zig").settle(s);
    s.lyrics.set(alloc, f.lyrics) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
    if (f.tuning) |*t| s.tuning = try takePitches(t);
    if (f.harmony) |*h| {
        try takeHarmony(&s.chords, h);
        Timeline.tell(s);
    }
    if (f.timeline) |*t| {
        if (t.set_list) |set| try takeSet(s, &ids, set);
        s.time.start = std.math.clamp(t.start, 0, Timeline.longest - Timeline.bar);
        s.time.loop.on = t.looping;
        s.time.punch = t.punch;
        s.time.auto_fade = t.auto_fade;
        s.time.click = .{ .on = t.click, .bars = @min(t.count, Timeline.Click.most), .level = std.math.clamp(t.click_level, Timeline.Click.levels[0], Timeline.Click.levels[1]) };
        Timeline.repeat(s, t.loop[0], t.loop[1]);
        if (!takeLanes(s, &ids, &s.time.lanes, t.automation)) return error.NotAProject;
        Timeline.publishLanes(s);
        if (t.meters.len > Timeline.Meter.most) return error.NotAProject;
        for (t.meters) |p| s.time.meters.set(p.at, p.meter) catch return error.NotAProject;
        // Restore each incoming segment literally. Inserting a point by hand
        // splits a ramp, which would change an out-of-order file on load.
        const points = &s.time.tempos;
        try points.ensureTotalCapacity(alloc, @min(t.tempos.len, Tempo.most));
        for (t.tempos) |x| {
            if (points.items.len == Tempo.most) break;
            if (x.at <= 0 or x.at > Timeline.longest) continue;
            const point = Tempo.Step{ .at = x.at, .bpm = Timeline.tempered(x.bpm), .ramp = x.ramp };
            const n = if (points.items.len == 0 or points.items[points.items.len - 1].at < x.at) points.items.len else Timeline.tempoAt(s, x.at);
            if (n > 0 and points.items[n - 1].at == x.at) {
                points.items[n - 1] = point;
            } else points.insertAssumeCapacity(n, point);
        }
        Timeline.tell(s);
        for (t.marks) |*m| if (m.at >= 0 and m.at <= Timeline.longest and s.time.marks.items.len < Timeline.most_marks) {
            _ = try Timeline.mark(s, m.at, .from(m.name));
        };
    }
    for (s.patch.modules.items) |m| if ((m.kind == .track or m.kind == .tape or m.kind == .channel) and !s.fixed(m.id)) return error.NotAProject;
    try @import("hardware_stack.zig").restore(s);
    for (f.remote) |*x| if (s.remote.links.items.len < Remote.most) if (linkOf(s, &ids, x)) |l| try s.remote.links.append(alloc, l);
    s.engine.playing.store(false, .release);
    Groups.mend(s);
    s.chill();
    s.show(.{ .strip = Groups.shown(s, @min(f.open[0], s.strips.items.len - 1)), .scene = @min(f.open[1], Session.scenes - 1) });
    s.balance();
    s.engine.publish(&s.patch) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
    return s;
}

pub fn load(io: std.Io, alloc: std.mem.Allocator, rate: f64, path: []const u8) !*Session {
    return loadWith(io, alloc, rate, path, .{});
}
/// The same for another version of a song that is open.
pub fn loadNear(io: std.Io, alloc: std.mem.Allocator, rate: f64, path: []const u8, near: ?*const Session) !*Session {
    return loadWith(io, alloc, rate, path, .{ .near = near });
}
/// The same without its plug-ins, which only hold their places.
pub fn loadAsleep(io: std.Io, alloc: std.mem.Allocator, rate: f64, path: []const u8) !*Session {
    return loadWith(io, alloc, rate, path, .{ .asleep = true });
}
fn loadWith(io: std.Io, alloc: std.mem.Allocator, rate: f64, path: []const u8, how: struct { near: ?*const Session = null, asleep: bool = false }) !*Session {
    const text = try readText(io, alloc, path);
    defer alloc.free(text);
    var room: [2][]const u8 = undefined;
    const folders = around(path, &room);
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    // A version lies in a folder that is called after the song.
    const beside = folders.len > 1;
    const title = if (beside) std.mem.cutSuffix(u8, std.fs.path.basename(folders[0]), versions).? else std.fs.path.stem(path);
    const folder = try std.fmt.allocPrint(a, "{s}{s}", .{ title, sounds });
    const copies = try copiesIn(io, a, try std.fs.path.join(a, &.{ folders[folders.len - 1], folder }));
    return parse(alloc, rate, text, .{ .near = how.near, .asleep = how.asleep, .folders = folders, .copies = copies });
}
/// What was collected in a folder: where each file was, and where its copy is. Nothing
/// if there is no list, or none that can be read.
pub fn copiesIn(io: std.Io, a: std.mem.Allocator, folder: []const u8) ![]Moved {
    const text = readText(io, a, try std.fs.path.join(a, &.{ folder, list_name })) catch |e| return if (e == error.OutOfMemory) e else &.{};
    const list = std.json.parseFromSliceLeaky(List, a, text, .{ .ignore_unknown_fields = true }) catch |e| return if (e == error.OutOfMemory) e else &.{};
    const all = try a.alloc(Moved, list.places.len);
    // The folder may be somewhere else by now, so the list has names only.
    for (all, list.places) |*x, y| x.* = .{ .from = y.from, .to = try std.fs.path.join(a, &.{ folder, std.fs.path.basename(y.to) }) };
    return all;
}
pub fn noteCopies(io: std.Io, a: std.mem.Allocator, folder: []const u8, all: []const Moved) !void {
    const places = try a.alloc(Moved, all.len);
    for (places, all) |*x, y| x.* = .{ .from = y.from, .to = std.fs.path.basename(y.to) };
    try save(io, a, try std.fs.path.join(a, &.{ folder, list_name }), try std.json.Stringify.valueAlloc(a, List{ .places = places }, .{ .whitespace = .indent_1 }));
}
/// The folders where the sounds of a project may be. An earlier version has them where
/// the project has them.
pub fn around(path: []const u8, room: *[2][]const u8) []const []const u8 {
    const folder = std.fs.path.dirname(path) orelse "";
    room.* = .{ folder, std.fs.path.dirname(folder) orelse "" };
    return room[0..if (std.mem.endsWith(u8, folder, versions)) 2 else 1];
}
/// The caller frees it.
pub fn readText(io: std.Io, alloc: std.mem.Allocator, path: []const u8) ![]u8 {
    return std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .limited(max_size));
}
pub fn save(io: std.Io, alloc: std.mem.Allocator, path: []const u8, text: []const u8) !void {
    return replace(io, alloc, path, text, null);
}
/// Where the old file goes when a new one takes its place, and why it did not. No
/// file may be there yet.
pub const Old = struct { to: []const u8, trouble: ?anyerror = null };
/// Writes beside the old file first, so that a full disk cannot damage it.
pub fn replace(io: std.Io, alloc: std.mem.Allocator, path: []const u8, text: []const u8, old: ?*Old) !void {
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
    // The old file gets a second name, and keeps that when it loses the first. On
    // disks that know no second names it has to go for a moment.
    var away = false;
    if (old) |x| dir.hardLink(path, dir, x.to, io, .{ .follow_symlinks = false }) catch {
        if (dir.rename(path, dir, x.to, io)) |_| {
            away = true;
        } else |e| x.trouble = e;
    };
    errdefer if (away) dir.rename(old.?.to, dir, path, io) catch {};
    try dir.rename(beside, dir, path, io);
}
pub fn explain(e: anyerror) [:0]const u8 {
    return switch (e) {
        error.PluginState => "A plug-in could not give or take its state.",
        error.NotAProject => "This file is damaged or is not a Symbiosis project.",
        error.NewerVersion => "This project was made with a newer version of Symbiosis.",
        error.NotASound => "This file has no sound that Symbiosis can read.",
        error.FileNotFound => "The file does not exist.",
        error.AccessDenied, error.PermissionDenied => "Symbiosis may not use this place.",
        error.NoSpaceLeft => "The disk is full.",
        error.Encoder => "macOS could not write this format.",
        error.TooLong => "This format holds no more than 4 GB. WAV does.",
        error.NotDir => "There is a file where the folder should be.",
        error.OutOfMemory => "There is not enough memory.",
        else => "The file could not be read or written.",
    };
}

test {
    _ = @import("courier_tests.zig");
    _ = @import("project_tests.zig");
    _ = @import("push_session_tests.zig");
    _ = @import("cl1_effect_tests.zig");
    _ = @import("lifeline_tests.zig");
    _ = @import("parcel.zig");
    _ = @import("reference_tests.zig");
    _ = @import("profile.zig");
    _ = @import("advice.zig");
    _ = @import("../rack/room.zig");
    _ = @import("../rack/clip_fx.zig");
    _ = @import("speech.zig");
    _ = @import("steps_tests.zig");
    _ = @import("marker.zig");
}
