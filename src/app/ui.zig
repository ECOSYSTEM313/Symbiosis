//! The window: its state, where its parts are, and what mouse and keys do. The
//! parts themselves are drawn by the files in `ui/`. Nothing here knows of the
//! window system, so tests and the picture command use it directly.
const std = @import("std");
const clip_engine = @import("clip");
pub const SliceX4 = @import("ui/slicex4.zig");
pub const Spectral = @import("ui/spectral.zig");
pub const PolyVintage = @import("ui/poly_vintage.zig");
pub const IonP8 = @import("ui/ion_p8.zig");
pub const Wave16 = @import("ui/wave16.zig");
pub const SampleKeys = @import("ui/sample_keys.zig");
const Instruments = @import("instruments.zig");
pub const Parsec = @import("ui/parsec.zig");
pub const Theme = @import("ui/theme/root.zig");
const Screen = @import("screen.zig");
const Session = @import("session.zig");
const Timing = @import("../rack/meter.zig").Timing;
const Project = @import("project.zig");
const Luggage = @import("luggage.zig");
const Lost = @import("lost.zig");
const Midi = @import("midi.zig");
const Input = @import("input.zig");
const Interface = @import("interface.zig");
const Sound = @import("sound.zig");
const Recorder = @import("recorder.zig");
const Label = @import("../rack/label.zig");
const Track = @import("../rack/track.zig");
const Module = @import("../rack/module.zig");
const Patch = @import("../rack/patch.zig");
const Drum = @import("../rack/drum.zig");
const drums = @import("drums");
const Plugin = Module.Plugin;
const Options = @import("options.zig");
const Remote = @import("remote.zig");
const Versions = @import("versions.zig");
const Hands = @import("hands.zig");
const Groups = Session.Groups;
const style = @import("ui/style.zig");
pub const panel = @import("ui/panel.zig");
pub const Ports = @import("ui/ports.zig");
pub const Discovery = @import("ui/discovery.zig");
pub const Nearby = @import("ui/nearby.zig");
pub const Mix = @import("ui/mix.zig");
pub const Preferences = @import("ui/preferences.zig");
pub const Dresser = @import("ui/dresser.zig");
pub const Wires = @import("ui/wires.zig");
pub const Exports = @import("ui/bounce.zig");
pub const Streams = @import("ui/apart.zig");
pub const Versus = @import("ui/reference.zig");
const Linked = @import("linked.zig");
pub const Birds = @import("ui/starling.zig");
pub const Ice = @import("ui/freeze.zig");
pub const Past = @import("ui/versions.zig");
pub const Timeline = @import("ui/timeline.zig");
pub const Map = @import("ui/map.zig");
pub const Surfaces = @import("ui/surfaces.zig");
pub const Maker = @import("ui/maker.zig");
pub const Browser = @import("ui/browser.zig");
pub const grid = @import("ui/grid.zig");
pub const rack = @import("ui/rack.zig");
pub const Cables = @import("ui/cables.zig");
pub const Bundles = @import("ui/bundles.zig");
pub const clip = @import("ui/clip.zig");
pub const notes = @import("ui/notes.zig");
pub const FmPanel = @import("ui/fm1_panel.zig");
pub const Fm1 = @import("ui/fm1.zig");
pub const Players = @import("ui/players.zig");
pub const Chrono = @import("ui/chrono.zig");
pub const Row = @import("ui/row.zig");
pub const Favorites = @import("ui/favorites.zig");
pub const Canyon = @import("ui/canyon.zig");
pub const Tracker = @import("ui/tracker.zig");
pub const Score = @import("ui/score.zig");
pub const Chords = @import("ui/chords.zig");
pub const Tunings = @import("ui/tunings.zig");
pub const Verse = @import("ui/verse.zig");
pub const Stage = @import("ui/stage.zig");
pub const StageWindow = @import("ui/stage_window.zig");
pub const EmeraldWindow = @import("ui/emerald.zig");
pub const Touch = @import("ui/touch.zig");
pub const MixerWindow = @import("ui/mixer_window.zig");
pub const RackWindow = @import("ui/rack_window.zig");
pub const KnobKeys = @import("ui/knob_keys.zig");
pub const Show = @import("ui/show.zig");
const Trial = @import("ui/trial.zig");
const papers = @import("papers.zig");
pub const takes = @import("ui/takes.zig");
pub const Segments = @import("ui/segments.zig");
pub const Control = @import("ui/control.zig");
pub const Tools = @import("ui/tools.zig");
const pins = @import("ui/pins.zig");
const Slicer = @import("slicer.zig");
const stick = @import("ui/stick.zig");
const bars = @import("ui/bars.zig");
const treads = @import("ui/treads.zig");
const Packs = @import("ui/pack.zig");
const Packer = @import("pack.zig");
const gauge = @import("ui/gauge.zig");
pub const wheels = @import("ui/wheels.zig");
pub const Automation = @import("ui/automation.zig");
pub const editor = @import("ui/curve.zig");
pub const devices = @import("ui/devices.zig");
pub const Board = @import("ui/board.zig");
pub const Workspace = @import("ui/workspace.zig");
pub const DJ = @import("ui/dj.zig");
pub const Lab = @import("ui/lab.zig");
pub const Bay = @import("ui/bay.zig");
pub const Reins = @import("ui/reins.zig");
pub const Presets = @import("ui/presets.zig");
pub const WarpEdit = @import("ui/warp.zig");
pub const Finder = @import("ui/finder.zig");
pub const Recall = @import("ui/recall.zig");
pub const Retrace = @import("ui/retrace.zig");
pub const Zones = @import("ui/zones.zig");
pub const Stacks = @import("ui/stacks.zig");
const CourierPanel = @import("ui/courier.zig");
const PigeonPanel = @import("ui/pigeon.zig");
const Area = style.Area;
const Ui = @This();

pub const Focus = union(enum) { clip, track, device: u32, notes, lane, takes, bounce, versions, timeline, lab, tracker, score, chords, lyrics };
pub const View = enum { grid, timeline, rack, lab, dj, controls };
pub const Tab = enum { clip, chords, tuning, lyrics, devices, midi, audio, bounce, versions, mix, canyon, chrono };
pub const Jack = struct { id: u32, output: bool, index: u8 };
pub const Setting = struct { id: u32, index: usize };
const Slot = struct { strip: usize, id: u32 };
/// Tracks are numbers here, and the number after the last one is the master.
pub const Action = union(enum) {
    loop_loom: @import("ui/loop_loom.zig").Press,
    mapping: @import("ui/mappings.zig").Target,
    help_card: @import("help_cards.zig").Card,
    play,
    record,
    song_lanes,
    lane_range,
    a1: Automation.Gesture,
    lane_smooth,
    lane_reset,
    lane_cursor,
    warp_edit: WarpEdit.Press,
    finder: Finder.Press,
    recall: Recall.Press,
    retrace: Retrace.Press,
    tempo,
    tap,
    /// The clock of another device leads.
    follow,
    /// The metronome, and how many bars it counts before a recording.
    click,
    count,
    lane,
    keyboard,
    /// Shows the MIDI devices, or what was there before.
    midi,
    view: View,
    workspace: Workspace.Mode,
    touch_window: Touch.View,
    touch_key: Touch.Key,
    board: Board.Press,
    view_lock,
    clip_step: Workspace.Step,
    tab: Tab,
    canyon: Canyon.Press,
    drum_rack: @import("ui/drum_rack.zig").Press,
    chrono: Chrono.Press,
    players: Players.Press,
    row: Row.Press,
    note_tool: notes.Tool,
    favorites: Favorites.Press,
    pane: Workspace.Pane,
    generator_key: clip.GeneratorKey,
    show_browser,
    show_load,
    show_detail,
    /// The edge between the clip or the devices and what is above them.
    split,

    /// What a MIDI device is there for, and how late it is.
    use: struct { port: Ports.Port, what: Midi.What },
    offset: Ports.Port,
    takeover: Remote.Takeover,
    /// Which control surface a device is, and the workshop for them.
    maker: Maker.Press,
    discover: Discovery.Press,
    /// Devices without a cable, and other computers.
    nearby: Nearby.Press,
    /// Map mode, and what is in its list.
    map,
    link: Remote.Target,
    unlink: Remote.Target,
    bound: Bound,
    way: Remote.Target,

    /// Starts an export or ends it. Its choices, and what the files are called
    /// and where they go.
    bounce,
    option: struct { id: Options.Id, by: i32 },
    name_files,
    export_folder,
    reveal,

    /// Something about the versions of the song.
    version: Past.Press,
    /// Something on the timeline, or about it.
    timeline: Timeline.Press,

    search,
    forget,
    hear_files,
    fold: Browser.Fold,
    pick: Browser.Pick,
    add_folder,
    /// Asks where a sound is that is gone.
    find_sound: u64,

    title: u32,
    rack_open: u32,
    rack_fold: usize,
    rack_mode: rack.Mode,
    rack_zoom: i32,
    rack_window: RackWindow.Press,
    remove: u32,
    /// Switches an effect off and on.
    power: u32,
    voice_count: struct { id: u32, notes: u5 },
    edit: u32,
    /// Starts a plug-in that was left out.
    wake: u32,
    learn: Setting,
    /// Everything that a plug-in has, for its knobs and jacks.
    bay: Bay.Press,
    cables: Cables.Press,
    bundle: Bundles.Press,
    /// What the macros lead.
    rein: Reins.Press,
    slice_x4: SliceX4.Action,
    spectral: Spectral.Action,
    poly_edit: PolyVintage.Action,
    fly_key: @import("../rack/devices/king_fly/panel.zig").Key,
    poly_page: struct { id: u32, page: usize },
    ion_p8: IonP8.Action,
    wave16: Wave16.Action,
    sample_keys: SampleKeys.Action,
    parsec: Parsec.Action,
    look: Dresser.Press,
    matrix_route: struct { id: u32, route: u2 },
    /// Which of two amplifiers a panel shows the knobs of.
    head: struct { id: u32, head: u1 },
    capture_motion: u32,
    preset: Presets.Press,
    zone: Zones.Press,
    preferences: Preferences.Press,
    wire: Wires.Press,
    pigeon: PigeonPanel.Press,
    courier: CourierPanel.Press,
    fm1: Fm1.Action,
    mix: Mix.Press,
    /// The reference page of the mix.
    versus: Versus.Press,
    /// Asks for a sound file, and plays the sound.
    sample: u32,
    hear: u32,
    knob: Setting,
    putney_pin: struct { id: u32, row: u8, col: u8 },
    choice: struct { setting: Setting, by: i32 },
    /// Two settings at once, by the number of the first one.
    stick: stick.Point,
    /// A row of bars that a stroke of the mouse sets.
    bars: bars.Place,
    /// The steps of a drum sequencer, and the names of its rows.
    treads: treads.Place,
    pack: Packs.Action,
    /// The display of a loudness meter, which begins again.
    gauge: u32,
    pad: Setting,
    /// The synth on the pad that the panel shows.
    synth: struct { id: u32, by: i32 },
    /// Takes the instrument of a track away.
    unload: usize,
    rack,
    jack: Jack,

    /// Behind the last track.
    fresh,
    add_track: Session.Kind,
    remove_track: usize,
    header: usize,
    /// Shows the tracks of a group, or only the group.
    fold_track: usize,
    /// What the open track is in the song: the voice, the drums, the bass or the rest.
    role,
    /// The bare parts of a track in the mixer and in the device view.
    strip: usize,
    cell: Session.Spot,
    launch: Session.Spot,
    /// An audio track waits to record, or does not any more.
    arm: usize,
    /// What it records.
    source: struct { strip: usize, by: i32 },
    /// Which device plays a MIDI track, on which channel, and which lane.
    ear: struct { strip: usize, by: i32 },
    channel: struct { strip: usize, by: i32 },
    mpe: panel.MpeAction,
    /// A new track plays what this Starling hears.
    bird: u32,
    keys: i32,
    scene: usize,
    stop: usize,
    stop_all,
    slot: Slot,
    fader: u32,

    new_clip,
    open_sound,
    copy,
    delete,
    /// What comes after the open clip of the grid.
    then: enum { after, first, odds, second },
    /// When the open clip takes over, and when launched clips of the song do.
    at,
    quantize,
    /// Holds the piano roll to the key of the song.
    in_key,
    /// The notes of the other clips of the row, and one of them by track and number.
    others,
    ghost: [2]u16,
    voice: usize,
    style: i32,
    seed,
    part,
    take: usize,
    sequencer,
    snap,
    clear,
    longer: i32,
    times: Times,
    ruler,
    /// The segments of a loop, above its ruler.
    segment: Segments.Press,
    clip_end,
    /// Turns the piano roll on and off.
    roll,
    /// The tracker: its tab, its grid, and what its buttons turn.
    tracker_view,
    tracker,
    tracker_size,
    tracker_step,
    tracker_follow,
    /// The score: its tab, and whatever is in it.
    score_view,
    score: Score.Press,
    /// The key and the chords of the song.
    chords: Chords.Press,
    tuning: Tunings.Press,
    /// The words of the song, and the stage where they are large.
    verse: Verse.Press,
    stage: Stage.Press,
    set_list: Show.Action,
    /// A lane, by its button and in the picture of all four.
    lane_of: usize,
    notes_of: usize,
    next_step,
    freeze,
    /// The bare roll, and a note in it by its number.
    notes,
    note: usize,
    note_end: usize,
    velocity: usize,
    expression: usize,
    piano,
    /// What the strip below the notes shows, the bare strip, a corner of the
    /// curve in it, and the way to be rid of all of them.
    shows: i32,
    curve,
    corner: usize,
    wipe,
    /// The automation view, its tools, the middle of a line, and the value that
    /// the lane begins with.
    automate,
    tool: editor.Tool,
    flex: usize,
    start,
    /// Its list: something that moves or could, the way to be rid of its lane, a
    /// device, and the next track.
    ride: editor.Which,
    unride: editor.Which,
    unfold: Automation.Fold,
    rides_of: i32,
    /// What the clips of the open track do with the knobs, and what comes next for
    /// another one. All knobs that were turned go back to their clips.
    mode: Hands.Mode,
    next_mode: usize,
    regain,
    warp: i32,
    tempo_times: Times,
    turn_clip: clip.Switch,
    spectrogram,
    fill_clip,
    normalize_clip,
    next_tools,
    clip_knob: clip.Handle,
    clip_effects,
    wave,
    /// One of the pins of the chosen take, and what can be done with all of them.
    pin: usize,
    pins: pins.Deed,
    /// What can be done with the chosen take or the open section, and the parts of
    /// one lane.
    takes: Session.Takes.Deed,
    take_of: struct { index: u8, what: takes.Part },
    /// What is heard of the takes, and where a section of it begins. The whole of
    /// it is heard again, and not a single take.
    comp,
    seam: usize,
    hear_all,
    /// The open sound clip is taken apart, or not any more.
    apart: Streams.Press,
    /// The open sound clip becomes the drums of a new track. Without a way it asks for one.
    slice: ?Slicer.Way,
    /// Starling listens to the open sound clip.
    bird_job: Birds.Press,
    /// The open track is frozen, or not any more.
    ice: Ice.Press,
    /// Something in the lab, where Proteins are made.
    lab: Lab.Press,
    dj: DJ.Press,
    synq: Ports.SynqPress,
};
/// One end of the way that a control turns something.
const Bound = struct { to: Remote.Target, high: bool };
const Times = enum { half, double };
pub const Hit = struct { at: Area, action: Action };
/// What the mouse takes along.
pub const Carried = union(enum) { pick: Browser.Pick, module: u32, bundle: u32, cell: Session.Spot, block: u32, track: usize };
pub const Drag = union(enum) {
    bubble: Board.Grip,
    analog: @import("ui/analog_synth.zig").Grip,
    canyon: Canyon.Grip,
    none,
    /// The frame where the mouse went down in what was just played.
    retrace: usize,
    /// The setting as a share of the way, before it snaps to a value.
    knob: struct { what: union(enum) { mix: Mix.Slide, tempo: usize, setting: Setting, fader: u32, clip: clip.Handle, offset: Ports.Port, bound: Bound, start, click, inside: struct { id: u32, index: u32 }, rein: struct { of: Setting, part: Reins.Part } }, value: f32, x: i32, y: i32, way: f32 = 180, held: bool = false, vertical: bool = false, spring: bool = false },
    partials: Spectral.Grip,
    sx_lock: SliceX4.Grip,
    stick: stick.Grip,
    bars: bars.Grip,
    treads: treads.Grip,
    pack: Packs.Grip,
    sample_keys: SampleKeys.Grip,
    carry: struct { what: Carried, x: i32, y: i32, moved: bool = false, open_panel: bool = false },
    /// One end is plugged in. The other follows the mouse.
    cable: rack.Lead,
    cable_pin: Cables.Pin,
    cable_depth: Cables.Grip,
    rack: struct { x: i32, y: i32 },
    row_tempo: Row.Grip,
    split: i32,
    /// The picture keeps its scale until the mouse lets go.
    length: clip.Scale,
    /// Sideways this moves through the clip, up and down it zooms.
    time: struct { tick: f64, y: i32 },
    row_time: struct { tick: f64, y: i32 },
    row_notes: Row.View.Grip,
    slip: struct { from: i64, x: i32 },
    notes: notes.Grip,
    score: Score.Grip,
    chords: Chords.Grip,
    verse: Verse.Grip,
    curve: editor.Grip,
    takes: takes.Grip,
    pin: pins.Grip,
    timeline: Timeline.Grip,
    lab: Lab.Grip,
    dj: DJ.Grip,
    maker: Maker.Grip,
    skin: Dresser.Axis,
    piano,
    widget_preview,
};
/// Where something goes that is let go of.
pub const Target = union(enum) {
    chain: struct { strip: usize, before: ?u32 = null },
    cell: Session.Spot,
    /// On the timeline.
    lane: Timeline.Place,
    pad: Setting,
    sampler: u32,
    /// A layer of an instrument.
    layer: Zones.Which,
    rack: struct { row: u16, before: ?u32 = null, strip: ?usize = null },
    /// A new track.
    fresh,
    /// Between other tracks, and in their group or not.
    gap: Groups.Gap,
};
/// A target, the place that lights up for it, and whether it takes this. For a place in
/// a group that is the color of the group.
pub const Goal = struct { to: Target, at: Area, fits: bool = true, ink: ?u32 = null };
/// What the menus and the keys with a command key ask for.
pub const Command = enum { studio_view, clip_view, session_view, dj_view, controls_view, view_lock, undo, redo, cut, copy, paste, all, duplicate, delete, rename, new_clip, midi_track, audio_track, return_track, browser, mappings, detail, search, page, tab, keyboard, midi, map, follow, bounce, automation, regain, takes, flatten, versions, keep_version, pin, unpin, apart, apart_voice, network, rack, split, loop_it, write, add_scene, to_timeline, add_mark, add_tempo, click, group, ungroup, fold, lab, next_segment, last_segment, score, chords, tuning, lyrics, stage, set_list, words, open_notes, save_xml, save_midi, freeze, commit, find_sounds, preferences, wake, steps, finder, look, versus, auto_fade, link_clip, unlink_clip, larger_text, groovebox, join, normalize };
pub const Mods = struct { shift: bool = false, option: bool = false, text: []const u8 = "" };
/// What only the window system can give.
pub const Wish = union(enum) {
    wavetable: Wave16.Load,
    instrument: SampleKeys.Save,
    xd: @import("minilogue.zig").Action,
    /// The next of the sizes in which everything is drawn.
    larger_text,
    fm1: Fm1.Action,
    players,
    mix_report,
    reference_file,
    sample: u32,
    sound: Session.Spot,
    lay: Timeline.Place,
    folder,
    folders: Preferences.FolderRequest,
    /// Where exports go, and that somebody wants to see them there.
    exports,
    reveal,
    /// A file with notes, for new tracks.
    notes,
    /// The same for the chosen version, and that it should go to the Trash.
    versions,
    trash,
    /// Where the network is that takes sounds apart.
    network,
    /// That the song is played at the rate of the audio interface.
    pace,
    /// Where a sound that is gone is now, by its number, or where all of them are.
    lost: u64,
    /// That a plug-in starts which was left out when the song was opened, or all of them.
    wake: ?u32,
    /// A scale or a keyboard for the tuning of the song.
    tuning: Tunings.File,
    /// The folder with the own skins.
    skins,
    /// From another window: the main one should change the look.
    look: Dresser.Press,
    /// One of the menus' own, such as Save.
    menu: *const @import("menus.zig").Item,
};

screen: Screen = .{},
hits: [6000]Hit = undefined,
count: usize = 0,
/// Nothing outside of this answers to the mouse.
window: ?Area = null,
drag: Drag = .none,
/// Knobs turn slowly while Shift is held, and notes are marked one by one.
fine: bool = false,
/// With the Option key, clips and notes are copied instead of moved.
twin: bool = false,
view: View = .grid,
workspace: Workspace = .{},
touch: Touch = .{},
controls_page: Board = .{},
view_locked: bool = false,
/// Detached views use this to discard cached IDs when the session is replaced.
session_generation: u64 = 0,
/// The grid or the timeline, whichever the rack leads back to.
page: View = .grid,
tab: Tab = .clip,
canyon: Canyon = .{},
drum_rack: @import("ui/drum_rack.zig") = .{},
chrono: Chrono = .{},
players: Players = .{},
fm1_slot: u3 = 0,
fm_panel: FmPanel = .{},
/// Only probe the explicitly requested audio device while the console is open.
console_input: ?u32 = null,
show_wing: bool = false,
row: Row = .{},
favorites: Favorites = .{},
mix: Mix = .{},
/// The device view shows the master instead of the open track.
master: bool = false,
/// The menu is about all tracks from the open one up to another one. Both go by the
/// numbers of their modules, so that this is over once another track is open.
reach: struct { from: u32 = 0, to: u32 = 0 } = .{},
/// The colors of everything, and the knobs, faders and meters.
look: Theme.Look = .{},
dresser: Dresser = .{},
/// The pin that Delete and the arrows are about, until the mouse goes down elsewhere.
pinned: ?pins.Chosen = null,
/// The clip that is about to be sliced, while the ways to do it are in sight.
slicing: u32 = 0,
/// The audio clip whose own effects are offered above it.
effects: u32 = 0,
/// What Delete, Duplicate and Rename are about.
slice_x4: ?u32 = null,
slice_x4_live: bool = false,
spectral: ?u32 = null,
spectral_page: usize = 0,
poly_editor: ?u32 = null,
poly_bank: usize = 0,
poly_part: usize = 0,
poly_upper: u64 = 0,
poly_hover: @import("ui/poly_card.zig").Hover = .{},
poly_display: u64 = 0,
ion_p8: ?u32 = null,
ion_p8_live: bool = false,
wave16: ?u32 = null,
sampler: SampleKeys.State = .{},
wave16_live: bool = false,
wave16_dials: Wave16.Dials = .{},
focus: Focus = .clip,
/// A clip goes by its number, or by that of its block.
typing: union(enum) { none, board: Board.Edit, search, dj_search, dj_tags, track: usize, clip: u32, bounce, draft, version, mark: usize, tempo: usize, synq_tempo, code, field, surface, chord, verse, sung, bay, preset, pro_sound, synth_sound, patch_name, patch_note: u2, skin: Dresser.Field, courier: CourierPanel.Edit, set_entry: Show.Edit, bundle: u32, pair: u64 } = .none,
text: Label = .{},
/// The browser and the lower part can be put away.
side: bool = true,
low: bool = true,
/// How tall the lower part is, for the clip and for the devices.
tall: std.enums.EnumArray(Tab, i32) = .initDefault(least_detail, .{ .clip = clip_h, .chrono = 452, .chords = chords_h, .tuning = chords_h, .lyrics = lyrics_h }),
browser: Browser = .{},
bay: Bay = .{},
reins: Reins = .{},
presets: Presets = .{},
zones: Zones = .{},
wires: Wires = .{},
preferences: Preferences = .{},
versus: Versus = .{},
grid_x: i32 = 0,
/// The first scene in sight.
scene: i32 = 0,
/// The first effect that each track shows, and the master.
slot_tops: [Session.max_strips + 1]usize = @splat(0),
/// What the wheel has turned since the last whole row.
turned: i32 = 0,
boxes: [Patch.max_modules]rack.Box = undefined,
box_count: usize = 0,
cables: Cables = .{},
rack_window: RackWindow = .{},
knob_keys: KnobKeys = .{},
/// The rack shows its modules as faceplates and not as wide panels.
faceplates: bool = false,
rack_mode: rack.Mode = .panels,
rack_zoom: i32 = 100,
rack_factor: f64 = 100,
rack_remainder: [2]i32 = .{ 0, 0 },
/// Keep a drawn gesture in the panel coordinates where it began, even
/// after the pointer crosses into the inspector.
panel_zoom: Screen.Zoom = .{},
rack_flips: rack.Rows.Flips = .empty,
bundles: Bundles = .{},
/// A knob is called this, and not what its module calls it.
alias: ?[]const u8 = null,
scroll_x: i32 = 0,
scroll_y: i32 = 0,
shown: [3 * Session.longest]devices.Shown = undefined,
shown_count: usize = 0,
device_x: i32 = 0,
device_end: i32 = 0,
patch_x: i32 = 0,
sight: clip.Sight = .{},
spectra: @import("ui/spectrogram.zig") = .{},
segments: Segments = .{},
/// A game controller.
control: Control = .{},
roll: notes.State = .{},
tracker: Tracker.State = .{},
score: Score = .{},
chords: Chords = .{},
tunings: Tunings = .{},
verse: Verse = .{},
stage: Stage = .{},
set_list: Show = .{},
/// What was written just now, heard for a moment.
trial: Trial = .{},
curve: editor.State = .{},
stack: takes.State = .{},
auto: Automation = .{},
/// A copy of a clip or of a part of the timeline, for Paste. Without one, Paste is
/// about notes.
shelf: Shelf = .none,
/// The computer's keys play notes.
keys: struct { on: bool = false, octave: i32 = 4, velocity: u7 = 100, held: [note_keys.len]?u7 = @splat(null) } = .{},
/// The plugin whose own window should open, until the window system asks.
asked: ?u32 = null,
wants: ?Wish = null,
packs: Packs.State = .{},
/// Without it, files are out of reach.
io: ?std.Io = null,
midi: ?*Midi = null,
ports: Ports = .{},
discovery: Discovery = .{},
near: ?*@import("nearby.zig") = null,
nearby: Nearby = .{},
/// The audio interface, if there is something to play with.
interface: ?*Interface = null,
exports: Exports = .{},
streams: Streams = .{},
birds: Birds = .{},
ice: Ice = .{},
profile: @import("ui/load.zig") = .{},
versions: Versions = .{},
past: Past = .{},
timeline: Timeline = .{},
lab: Lab = .{},
dj: DJ = .{},
/// The pasteboard of the system. Without it, text stays inside of Symbiosis.
board: ?struct { put: *const fn ([]const u8) void, get: *const fn (std.mem.Allocator) ?[]u8 } = null,
map: Map = .{},
surfaces: Surfaces = .{},
maker: Maker = .{},
input: ?*Input = null,
work: Track.Lister = .{},
/// Device problems and what did not work.
groove: ?@import("recall.zig").Groove = null,
warp_edit: ?*@import("warp.zig") = null,
finder: Finder = .{},
recall: ?*@import("recall.zig") = null,
retrace: ?*@import("retrace.zig") = null,
status: []const u8 = "",
/// Room for what is said.
words: [160]u8 = undefined,
/// The share of time that audio takes.
load: f32 = 0,
beats: f64 = 0,
const least_detail = 240;
/// The clip with its four lanes, and with something that likes more room.
const clip_h = 276;
const roll_h = 396;
const chords_h = 390;
const lyrics_h = 380;
const top_h = 44;
/// While an earlier version is on the screen, this is between the top and the rest.
const banner_h = 30;
const foot_h = 20;
/// White and black keys from C upwards.
const note_keys = "awsedftgyhujkolp;";
const slowest = Session.slowest;
const fastest = Session.fastest;

/// Tracks and devices are text, so that any song can take them.
const Shelf = union(enum) { none, clip: *Session.Copy, part: *Session.Timeline.Scrap, tracks: []u8, device: []u8 };
/// Before the session goes.
pub fn deinit(ui: *Ui, s: *Session) void {
    Timeline.cancel(ui, s);
    WarpEdit.close(ui, s);
    Recall.close(ui, s);
    Surfaces.deinit(ui, s.engine.alloc);
    ui.shelve(s, .none);
    ui.timeline.deinit(s.engine.alloc);
    ui.spectra.deinit(s.engine.alloc);
    DJ.save(ui);
    ui.dj.library.deinit();
    ui.lab.deinit(s.engine.alloc);
    ui.presets.list.deinit();
    ui.bundles.deinit();
    ui.score.deinit(s.engine.alloc);
    ui.row.view.deinit();
    ui.exports.deinit(s.engine.alloc);
    ui.players.deinit();
    ui.streams.deinit();
    ui.versus.deinit(s);
    ui.birds.deinit();
    ui.ice.deinit();
    ui.verse.deinit(s.engine.alloc);
    ui.stage.deinit();
    ui.past.deinit(ui.versions.alloc);
    ui.versions.deinit();
    ui.screen.deinit();
    ui.browser.deinit(s.engine.alloc);
    ui.preferences.deinit(s.engine.alloc);
    // The other windows only look at it.
    if (ui.look.wardrobe) |w| {
        Dresser.settle(ui);
        w.destroy();
        ui.look.wardrobe = null;
    }
}
pub fn shelve(ui: *Ui, s: *Session, x: Shelf) void {
    switch (ui.shelf) {
        .none => {},
        .clip => |old| s.forget(old),
        .part => |old| Session.Timeline.forget(s, old),
        .tracks, .device => |old| s.engine.alloc.free(old),
    }
    ui.shelf = x;
}
/// Another project is open.
pub fn reset(ui: *Ui, s: *Session) void {
    Discovery.stop(ui);
    ui.discovery = .{};
    ui.console_input = null;
    ui.session_generation +%= 1;
    ui.drum_rack = .{};
    ui.rack_window = .{};
    ui.knob_keys = .{};
    ui.asked = null;
    Preferences.reset(ui);
    if (ui.interface) |x| {
        Interface.Cv.stopInput(x);
        Interface.Cv.off(x);
    }
    WarpEdit.close(ui, s);
    Recall.close(ui, s);
    s.engine.room.talk.store(false, .release);
    ui.mix = .{};
    ui.favorites = .{};
    ui.row.view.deinit();
    ui.row = .{};
    ui.chrono = .{};
    ui.players.deinit();
    ui.drag = .none;
    _ = ui.hover(-1, -1);
    ui.typing = .none;
    Finder.close(ui);
    ui.focus = .clip;
    ui.master = false;
    ui.status = "";
    inline for (.{ "scroll_x", "scroll_y", "grid_x", "scene", "device_x" }) |f| @field(ui, f) = 0;
    ui.rack_flips = .empty;
    ui.rack_remainder = .{ 0, 0 };
    ui.slot_tops = @splat(0);
    // Another project can reuse the numbers of the last one's clips.
    ui.work.known = null;
    ui.sight = .{};
    ui.segments = .{};
    // Its hand holds nothing of the new song.
    ui.control = .{ .id = ui.control.id, .stale = true };
    ui.stack = .{};
    ui.auto.forget(s);
    ui.score.forget(s.engine.alloc);
    ui.chords.reset();
    ui.verse.reset(s.engine.alloc);
    Stage.close(ui);
    ui.set_list = .{};
    ui.map = .{};
    ui.bay = .{};
    ui.cables = .{};
    ui.reins = .{};
    ui.controls_page = .{};
    ui.zones = .{};
    ui.surfaces.reset();
    ui.exports.known = null;
    ui.past.deinit(ui.versions.alloc);
    ui.timeline.reset(s.engine.alloc);
    ui.lab.reset(s.engine.alloc);
    ui.dresser.target = .window;
    ui.dj.reset(s);
    if (ui.view == .timeline) Timeline.enter(ui, s);
    if (ui.view == .lab) Lab.enter(ui, s);
    switch (ui.shelf) {
        .none => {},
        .clip => |x| x.from.foreign = true,
        .part => |x| x.estrange(),
        .tracks, .device => {},
    }
}
/// Another version of the song is on the screen. What is open stays open.
pub fn renew(ui: *Ui, s: *const Session) void {
    ui.knob_keys = .{};
    ui.rack_window.pending = null;
    ui.session_generation +%= 1;
    ui.asked = null;
    ui.players.close();
    ui.dj.reset(s);
    ui.controls_page.learning = null;
    ui.work.known = null;
    ui.stack = .{};
    ui.auto.forget(s);
    ui.exports.known = null;
    if (ui.focus == .device and s.patch.find(ui.focus.device) == null) ui.focus = .track;
    if (ui.map.chosen) |to| if (Remote.sortOf(s, to) == null) {
        ui.map.chosen = null;
    };
}

pub const Areas = struct { side: Area, main: Area, detail: Area, foot: Area };
/// Device panels can also appear in Settings. Keep the underlying workspace
/// geometry intact for follow, MIDI controllers and background updates.
pub fn setupArea(ui: *const Ui) Area {
    return if (ui.preferences.current != null) Preferences.detail(ui) else ui.areas().detail;
}
pub fn areas(ui: *const Ui) Areas {
    const w = ui.screen.w;
    const h = ui.screen.h;
    const top: i32 = if (ui.versions.waiting != null) top_h + banner_h else top_h;
    const bar: i32 = if (ui.view == .rack) Cables.toolbar else 0;
    const limit = @max(least_detail, h - top - foot_h - 180 - bar);
    const minimum = if (ui.tab == .chrono or ui.tab == .chords) @min(330, limit) else least_detail;
    const low: i32 = if (ui.view == .controls or !ui.low) 0 else if (ui.expandedClip()) h - top - foot_h - Workspace.navigator_h else switch (ui.workspace.pane) {
        .minimum => minimum,
        .restore => std.math.clamp(ui.tall.get(ui.tab), minimum, limit),
        .maximum => limit,
    };
    const left: i32 = if (ui.side or ui.map.on or ui.bay.of != null or Cables.active(ui)) 232 else 0;
    const middle = h - top - foot_h - low;
    return .{
        .side = .{ .x = 0, .y = top, .w = left, .h = middle },
        .main = .{ .x = left, .y = top + bar, .w = w - left, .h = middle - bar },
        .detail = .{ .x = 0, .y = top + middle, .w = w, .h = low },
        .foot = .{ .x = 0, .y = h - foot_h, .w = w, .h = foot_h },
    };
}
/// Toggle between wide panels and 3U panels.
pub fn turnPanels(ui: *Ui, s: *const Session) void {
    rack.mode(ui, s, .panels, ui.rack_mode != .panels or !ui.faceplates);
}
/// Keeps drawing and the mouse inside an area until `whole`.
pub fn within(ui: *Ui, a: Area) void {
    ui.window = a;
    ui.screen.within(a.x, a.y, a.w, a.h);
}
pub fn whole(ui: *Ui) void {
    ui.window = null;
    ui.screen.whole();
}
pub fn hit(ui: *Ui, x: i32, y: i32, w: i32, h: i32, action: Action) void {
    if (ui.count == ui.hits.len) return;
    const at = Area{ .x = x, .y = y, .w = w, .h = h };
    ui.hits[ui.count] = .{ .at = if (ui.window) |a| at.cut(a) orelse return else at, .action = action };
    ui.count += 1;
}
pub fn button(ui: *Ui, x: i32, y: i32, w: i32, label: []const u8, color: u32, lit: bool, action: Action) void {
    ui.plate(x, y, w, 26, .body, label, color, lit, action);
}
pub fn small(ui: *Ui, x: i32, y: i32, w: i32, h: i32, label: []const u8, color: u32, lit: bool, action: Action) void {
    ui.plate(x, y, w, h, .small, label, color, lit, action);
}
pub fn plate(ui: *Ui, x: i32, y: i32, w: i32, h: i32, face: Screen.Face, label: []const u8, color: u32, lit: bool, action: Action) void {
    const g = &ui.screen;
    g.rect(x, y, w, h, if (lit) color else style.panel);
    g.frame(x, y, w, h, color);
    g.center(face, x + @divTrunc(w, 2), y + @divTrunc(h, 2), if (lit) style.back else color, style.fit(label, if (face == .small) style.small(w - 2) else style.body(w - 6)), 0);
    ui.hit(x, y, w, h, action);
}
/// Whether the mouse turns this knob.
pub fn turns(ui: *const Ui, what: Setting) bool {
    return ui.drag == .knob and ui.drag.knob.what == .setting and std.meta.eql(ui.drag.knob.what.setting, what);
}

pub fn over(ui: *const Ui, x: i32, y: i32) ?*const Hit {
    // What was drawn last lies on top.
    var i = ui.count;
    while (i > 0) {
        i -= 1;
        if (ui.hits[i].at.has(x, y)) return &ui.hits[i];
    }
    return null;
}
/// The control that is being turned, or else the one at this place, in words:
/// where it is, what it is called and how it stands.
pub fn described(ui: *const Ui, s: *const Session, at: ?[2]i32, buf: *[192]u8) []const u8 {
    const action: Action = if (ui.drag == .knob) switch (ui.drag.knob.what) {
        .setting => |x| .{ .knob = x },
        .clip => |h| .{ .clip_knob = h },
        .tempo => .tempo,
        else => return "",
    } else (ui.over((at orelse return "")[0], at.?[1]) orelse return "").action;
    const to = Map.targetOf(s, action) orelse return "";
    var room: [96]u8 = undefined;
    var name: [64]u8 = undefined;
    var shown: [16]u8 = undefined;
    const value = Map.valueOf(s, to, Remote.current(s, to), &shown);
    return std.fmt.bufPrint(buf, "{s}, {s}{s}{s}", .{ Map.placeOf(s, to, &room), Map.nameOf(s, to, &name), if (value.len > 0) ", " else "", value }) catch "";
}
pub fn splitHover(ui: *const Ui, x: i32, y: i32) bool {
    if (ui.view_locked) return false;
    if (ui.drag == .split) return true;
    if (ui.drag != .none) return false;
    return (ui.over(x, y) orelse return false).action == .split;
}
/// Hover uses exactly the same clipped, frontmost hit as mouse-down.
/// The native window uses the result to choose the resize cursor.
pub fn hover(ui: *Ui, x: i32, y: i32) bool {
    ui.poly_hover.move(ui, x, y);
    ui.roll.hovered = null;
    ui.roll.on_edge = false;
    if (x < 0 or y < 0) return false;
    if (ui.drag == .chords) return true;
    if (ui.drag == .none and ui.low and ui.tab == .chords) {
        const action = (ui.over(x, y) orelse return false).action;
        return action == .chords and (action.chords == .edge or action.chords == .tail);
    }
    if (ui.drag == .notes and ui.drag.notes.how == .stretch) {
        ui.roll.hovered = ui.drag.notes.grabbed;
        ui.roll.on_edge = true;
    } else if (ui.drag == .none and ui.roll.on and ui.low and ui.tab == .clip) {
        if (ui.over(x, y)) |h| switch (h.action) {
            .note, .note_end => |i| {
                ui.roll.hovered = i;
                ui.roll.on_edge = h.action == .note_end;
            },
            else => {},
        };
    }
    return ui.roll.on_edge;
}
/// Starts one of the plug-ins that were left out when the song was opened, or all of
/// them, one after the other.
pub fn wake(ui: *Ui, s: *Session, which: ?u32) void {
    var n: usize = 0;
    while (true) {
        const old = which orelse (Project.sleeper(s) orelse break).id;
        const id = Project.wake(s.engine.alloc, s, old) catch |e| {
            ui.say(e);
            break;
        };
        if (ui.focus == .device and ui.focus.device == old) ui.focus = .{ .device = id };
        n += 1;
        if (which != null) break;
    }
    // Those that come from now on are awake.
    if (Project.sleeper(s) == null) s.drowsy = false;
    ui.mark(s);
    if (n == 0) {
        if (which == null and Project.sleeper(s) == null) ui.status = "No plug-in of this song is asleep.";
        return;
    }
    ui.status = if (Project.sleeper(s) == null) "All plug-ins of this song are awake." else "It is awake. The others still sleep.";
}
pub const busy_message = "Track additions paused at 95% load. Freeze a track or increase the audio buffer.";
pub fn say(ui: *Ui, result: anyerror!void) void {
    result catch |e| {
        ui.status = switch (e) {
            error.NoTuning => "This is no scale or keyboard of Scala. Those files end in .scl and .kbm.",
            error.ScaleTooLong => "This scale is too long. 512 notes fit, and 128 keys.",
            error.NoPadProcessor, error.AmbiguousPadPorts => "Use a rack effect or a group with one audio input and one audio output.",
            error.PadAlreadyWired => "Choose an unpatched processor on this track.",
            error.UnpatchedKit => "Connect the Drum Station output to a channel first.",
            error.PadChainFull => "The pad chain is full.",
            error.PadChainRepatched => "This pad has custom wiring. Edit its cables in PATCH.",
            error.NoPadSample => "Drop a sample on the pad name, then choose SLICE.",
            error.NotEnoughPads => "Choose fewer slices or a lower pad. All pieces must fit through pad 128.",
            error.EmptyPad => "Choose a pad that has a sound.",
            error.SamePad => "Choose a different destination pad.",
            error.TrimTooShort => "The selected part of this sample is too short for that many slices.",
            error.OccupiedPads => "Some destinations already have sounds. Confirm replacement or cancel.",
            error.DeckPlaying => "Pause the live DJ decks before finding missing sounds. Your mix keeps playing.",
            error.DeckOnTimeline => "This deck already follows the timeline. Stop its Grid lane or pause the transport before appending.",
            error.DeckMoving => "Pause this deck before replacing its source.",
            error.NoRecord => "Select a song in the DJ library first.",
            error.NoEmptySlot => "This deck has no empty Grid slots.",
            error.IncompleteHistory => "Print 8 needs eight complete beats of audio history.",
            error.HistoryOverrun => "The requested audio has already passed. Try Print 8 again.",
            error.ShortRun => "Play eight uninterrupted beats on each running deck before using Keep 8.",
            error.EmptyDeck => "Load a song first. Keep 8 needs a running deck.",
            error.LibraryBusy => "The DJ library is still scanning the previous folder.",
            error.TooManyMeters => "The timeline can hold up to 128 meter changes.",
            error.InvalidMeter => "Place the meter change on a sixteenth-note boundary within the song.",
            error.JustSilence => "There was only silence. Play something, then open RECALL again.",
            error.NothingKept => "Nothing of this is kept.",
            error.NoBars => "For that it takes at least one whole bar while the song plays. FREE takes any part into a clip.",
            error.NoPlayedNotes => "Choose a lane with piano-roll notes first.",
            error.NoPerformance => "Play a few notes or move a controller on this track first.",
            error.PassageFull => "This take exceeds clip capacity. Choose fewer bars or use a new clip.",
            error.SelectClip => "Choose New Clip or select a MIDI clip first.",
            error.ChangedTrack => "The selected track or clip changed. Cancel and reopen the preview.",
            error.NoMotion => "Play a passage before capturing motion.",
            error.MotionBusy => "The transport moved during capture. Try again.",
            error.NoteLoop => "A notes cable cannot run in a circle.",
            error.AlreadyConnected => "These two are already connected.",
            error.TooManyModules => "The rack is full.",
            error.TooManyClips => "The track is full.",
            error.TooManyTracks => "All 256 track slots are in use, including groups and returns.",
            error.AudioBusy => busy_message,
            error.TooManyReturns => "All 16 returns (A–P) are in use.",
            error.TooManyCables => "No more notes cables fit into this jack.",
            error.WhichSound => "Several sounds are missing. Open the clip and press FIND IT there, or choose a folder.",
            error.PluginMissing => "This plug-in is not installed any more.",
            error.PluginAsleep => "This plug-in is asleep. Click WAKE in its head first.",
            error.NeedsKeys => "An instrument goes on a MIDI track, or on a Sample Keys E1.",
            error.BadInstrument => "This instrument cannot be read. It is broken, or no SFZ or multisample.",
            error.EmptyInstrument => "There is no sound in it that a key would play.",
            error.SoundsMissing => "None of its sounds were found. They have to lie where the file says.",
            error.InstrumentTooLarge => "This instrument is too large to be held in memory.",
            error.TooManySounds => "An instrument can have up to 512 sounds.",
            error.FolderThere => "There is a folder with such sounds already. Choose another name.",
            error.StillRecording => "Press STOP first. The sampler is still recording.",
            error.LastSound => "This is the only sound. LOAD puts another one in its place.",
            error.NoPitch => "No clear pitch was heard in it. Set ROOT by hand.",
            error.NoLoop => "This sound is too short for a loop.",
            error.NotASound => "This file has no sound that Symbiosis can read.",
            error.Plugin => "This plug-in did not start.",
            error.NeedsMidi => "This needs a MIDI track.",
            error.NeedsAudio => "This needs an audio track.",
            error.NeedsSound => "Drop a sound here, from the browser or the Finder.",
            error.NeedsDrum => "Only drum synths and sounds go on a pad.",
            error.NeedsMore => "Choose two modules or more. They become one.",
            error.TooManyInside => "No more modules fit behind one panel.",
            error.NotInside => "A track, its channel and what is in another module cannot be in this one.",
            error.CheckBoardWiring => "Check the board cables in Rack. Each send needs one path back to its own return.",
            error.DisconnectBoardB => "Disconnect the B cable in Rack before removing this board utility.",
            error.NeedsRack => "This is a part for the rack. Drop it there and connect it with cables.",
            error.NoClips => "Returns and the master have no clips.",
            error.NoGroupClips => "A group has no clips of its own. Put them on one of its tracks.",
            error.NoGroup => "Only tracks go into a group. Returns and the master stay where they are.",
            error.Nested => "There are no groups inside of groups.",
            error.GoesRound => "This group goes through that track already, so the track cannot go through the group.",
            error.NothingToWrite => "There are no notes here that could be written into a file.",
            error.EmptyFile => "There are no notes in this file.",
            error.UnreadableNotes => "This file cannot be read.",
            error.NoMidiFile => "This is no MIDI file, whatever its name says.",
            error.NoScore => "This file has no score that Symbiosis can read.",
            error.SqueezedScore => "This score is packed. Save it as MusicXML without compression, then it can come in.",
            error.TimewiseScore => "This score goes bar by bar through all parts. Save it as a partwise one.",
            error.TooManyParts => "This file has more parts than there is room for.",
            error.TooManyMoves => "Too many MIDI controller changes for one file.",
            error.TooManyNotes => "These are more notes than fit into one file.",
            error.TooManyInClip => "This file has more notes in one bar than a clip has room for.",
            error.TooLongForGrid => "This is too long for the scenes of the grid. Drop it on the timeline.",
            error.NotesNeedRoom => "There is a clip in the way. Drop the file on an empty place, or beside the tracks.",
            error.NoCopy => "This cannot be duplicated.",
            error.NoClipboard => "Only tracks, devices, clips and notes can be copied.",
            error.NoDeviceCopy => "This is a part of something larger. Copy its track instead.",
            error.TooManyCurves => "The song has no room for so many more moving knobs.",
            error.LastTrack => "The last track stays.",
            error.TooManyLinks => "The MIDI map is full.",
            error.NoSource => "Choose what this track records: FROM, in its device view.",
            error.NoInput => if (ui.input) |x| (if (x.text().len > 0) x.text() else "The audio input is starting. Try again in a moment.") else "Nothing comes in from outside.",
            error.Recording => "This is still being recorded.",
            error.PluginWorker => "A plug-in process stopped responding, so this was cancelled.",
            error.NothingToExport => "There is nothing to export. Launch some clips, or choose scenes.",
            error.Silent => "Nothing was heard, so there is no file.",
            error.NoFolder => "Choose a folder for the files first.",
            error.NoVersion => "There is no version yet. KEEP makes one of what is here now.",
            error.NoPlace => "There is no folder for versions.",
            error.OwnFile => "This is the project itself. Its name and its place belong to the Finder.",
            error.Performing => "A performance is being recorded, and this would end it. Stop it first.",
            error.NoOutput => "No audio device plays, so there is nothing to record.",
            error.SlowDisk => "The disk was too slow for a moment, so some of it is silent.",
            error.NoTakes => "Open a sound clip first. Takes belong to one.",
            error.NoSuchTake => "There is no take with this number.",
            error.LastTake => "The last take stays. The clip can be deleted in the grid.",
            error.TooManyTakes => "This clip has no room for more takes.",
            error.TooManySections => "This clip has no room for more sections.",
            error.TooShort => "There is no room for two sections here.",
            error.FirstSection => "The first section begins with the clip.",
            error.PinTooNear => "There is a pin right beside this place already.",
            error.TooManyPins => "This sound has no room for more pins.",
            error.NoSkin => "This file has no skin that Symbiosis can read.",
            error.TooManySkins => "There is no room for more skins. Delete one first.",
            error.NothingToPin => "Nothing begins to sound within this clip, so there is nothing to pin.",
            error.NoSoundToSlice => "Open a sound clip first. SLICE makes drums of sounds.",
            error.TooManySlices => "These are more pieces than there are pads. Take longer ones, or shorten the clip.",
            error.NoBeat => "No beat was found that can be relied on. A double click on the wave pins one by hand.",
            error.LastPin => "This is the last pin. Behind it the sound goes on as before it.",
            error.NothingToTidy => "Every take is heard somewhere or is a favorite, so all of them stay.",
            error.NothingHeard => "Nothing is heard of this clip, so there is nothing to make a sound of.",
            error.TooMuch => "This clip is too long for a single sound.",
            error.NoSoundClip => "Open a sound clip first. Only sounds can be taken apart.",
            error.NoSoundToHear => "Open a sound clip first. Starling hears the notes of sounds.",
            error.NoNotes => "Starling hears no notes in this clip.",
            error.CL1Checkpoint => "The bundled CL1 model failed verification. Rebuild with the pinned checkpoint.",
            error.CL1Rate => "CL1 needs a whole sample rate between 8 and 384 kHz.",
            error.CL1Audio => "CL1 could not read this sound. The clip is unchanged.",
            error.TooManyDetectedNotes => "There are more than 1,024 notes. Split the clip and try a shorter section.",
            error.StillListening => "Starling is still listening to another clip.",
            error.TooLongForNotes => "A clip with notes has room for 64 bars. Shorten this one first.",
            error.NotesGone => "These notes are not here any more.",
            error.NotesChanged => "Somebody has changed these notes, so they stay as they are.",
            error.NoFreeze => "Only a track with clips can be frozen.",
            error.Frozen => "This track is frozen already.",
            error.FreezeDeck => "A deck is sound already.",
            error.FreezeLeader => "Other tracks go through this one. Freeze those, one by one.",
            error.FreezeOutside => "This track plays an instrument outside of the computer. Record that on an audio track instead.",
            error.FreezeShared => "A cable takes the notes or the sound of this track to another one as well. Without that cable it can be frozen.",
            error.FreezeTooLong => "This track is too long to be frozen. There is room for twelve minutes, and for clips of 480 bars.",
            error.FreezeLanes => "The fader of this track moves too often to be frozen with it.",
            error.FreezeChanged => "This track has changed meanwhile, so it stays as it is. Freeze it once more.",
            error.NothingToFreeze => "There is nothing to hear on this track.",
            error.NotFrozen => "This track is not frozen.",
            error.StillFreezing => "Another track is still being frozen.",
            error.NeedsTracks => "There is no room for so many new tracks.",
            error.OldSystem => "WATERSHED needs macOS 15 or later.",
            error.NoNetwork => "The network that WATERSHED needs is not in its folder.",
            error.OtherNetwork => "WATERSHED does not understand the network in this folder.",
            error.NetworkFailed => "The network has failed, so the clip stays as it is.",
            error.BrokenResult => "The network did not understand this sound, so the clip stays as it is.",
            error.EarlierVersion => "This is an earlier version of the song. RESTORE makes it the song again, and tracks, devices and clips can be copied out of it.",
            error.ClipGone => "The clip that this was about is not here any more.",
            error.ClipChanged => "This clip plays something else by now. Try it once more.",
            error.NoTrackThere => "There are not enough tracks below this one.",
            error.EditTooShort => "Leave at least 120 ticks on each side of a cut, or snap to the block edge.",
            error.NoChange => "This selection would leave no material or make no change.",
            error.InvalidFade => "Choose an audio block with space for a fade.",
            error.NoHandle => "Crossfades need adjacent audio, unused outgoing material and no fade out at the cut.",
            error.GridPlaying => "Return the selected tracks to the timeline before auditioning.",
            error.BadControlNumber => "Use 0–119 for CC, 0–31 for a pair, 0–16383 for NRPN or a number that fits the template.",
            error.BadSysEx => "Use one F0 … F7 message with a manufacturer ID and {v} or {msb} {lsb}. The old setting stays.",
            error.BadRange => "Select at least 120 ticks on the timeline.",
            error.TimelineFull => "The timeline has no room for that.",
            error.EmptyScene => "This scene has no clips.",
            error.TooManyMarks => "There is no room for another mark.",
            error.TooManyTempos => "There is no room for another tempo.",
            error.Gone => "This clip is not there any more.",
            error.OnlyInGrid => "On the timeline, REC records takes: one each time around, while LOOP is on.",
            error.NothingToRecord => "Nothing here records. Choose a MIDI track or an audio track, or press ● on some audio tracks.",
            error.NoSuchBox => "This box is not there any more.",
            error.BadName => "A name has letters, digits and _, begins with a letter, and is not used yet.",
            error.NoRoom => "There is no room for more of that in one Protein.",
            error.NoWords => "There are no words yet.",
            error.NoTimes => "No notes have words yet, so nothing says when they come. TO CLIP lays them on a melody.",
            error.NoText => "This is no text that can be read.",
            error.TextTooLong => "This is more text than there is room for.",
            error.OtherSort => "This Protein is of another type.",
            error.Broken => "This Protein would get out of hand, so it was not loaded.",
            error.Fault => "The text of this Protein has a mistake.",
            error.PunchIsOver => "The song is behind the end of PUNCH already. Go before it, or switch LOOP on.",
            else => Project.explain(e),
        };
    };
}
/// The state after a gesture can be returned to.
pub fn mark(ui: *Ui, s: *Session) void {
    // Once the export is out of sight, the keys are about the grid again.
    if (ui.focus == .bounce and !ui.exporting() or ui.focus == .versions and !Past.inSight(ui)) ui.focus = .clip;
    if (ui.focus == .lane and !Automation.inSight(ui, s) or ui.focus == .takes and !takes.inSight(ui, s)) ui.focus = .clip;
    // The editor is about the page that is in sight.
    // A job started on Timeline can finish after a switch to DJ. Like
    // DJ.enter, keep the grid selection active and the Studio return page intact.
    if ((ui.view == .grid or ui.view == .dj or ui.view == .controls) and s.time.front) s.show(s.open);
    if (ui.view == .timeline and !s.time.front) Session.Timeline.choose(s, s.open.strip);
    if (ui.focus == .clip and s.time.front) ui.focus = .timeline;
    if (ui.focus == .timeline and !s.time.front) ui.focus = .clip;
    if (ui.focus == .lab and !Lab.inSight(ui, s)) ui.focus = .clip;
    if (ui.focus == .lyrics and !Verse.inSight(ui) or ui.focus == .chords and !(ui.low and ui.tab == .chords) or ui.focus == .score and !(ui.low and ui.tab == .clip and ui.score.on and s.slot() != null or ui.row.view.lens == .notes and ui.row.view.open(ui, s))) ui.focus = if (s.time.front) .timeline else .clip;
    if (ui.view == .lab) Lab.sync(ui, s);
    // What is open shows, whoever has opened it.
    if (Groups.awake(s, s.open.strip) != s.open.strip) s.pick(Groups.awake(s, s.open.strip));
    if (Groups.hidden(s, s.open.strip)) Groups.fold(s, Groups.over(s, s.open.strip).?, false);
    s.remote.prune(s);
    s.prune();
    // Cables decide which lanes are heard.
    s.arm();
    // Linked clips follow the one that was changed, in the same step of the history.
    if (ui.drag == .none) Linked.sync(s);
    // What is written or recorded in one go comes back in one go.
    if (!s.hands.writing() and !s.trail.on()) s.history.mark(s) catch |e| ui.say(e);
}
/// Opens a track, or the master.
pub fn select(ui: *Ui, s: *Session, which: usize) void {
    ui.master = which == s.strips.items.len;
    const i = if (ui.master) which else Groups.awake(s, which);
    ui.device_x = 0;
    ui.reach = .{};
    if (!ui.master) {
        if (Groups.hidden(s, i)) Groups.fold(s, Groups.over(s, i).?, false);
        s.pick(i);
    }
    if (ui.view == .grid and !ui.expandedClip()) grid.reveal(ui, s);
    if (ui.view == .timeline) Timeline.reveal(ui, s, i, ui.timeline.range.from, ui.timeline.range.from);
}
/// The tracks that the menu is about, one bit for each: the open one, or all of those
/// that somebody has chosen with Shift, or marked on the timeline.
pub fn picked(ui: *const Ui, s: *const Session) Session.Bits {
    if (ui.master) return 0;
    const n = Groups.tracks(s);
    var ends = [2]usize{ s.open.strip, s.open.strip };
    if (ui.focus == .track and ui.reach.from == s.strip().module.id) {
        for (s.strips.items[0..n], 0..) |*x, i| if (x.module.id == ui.reach.to) {
            ends[1] = i;
        };
    } else if (ui.focus == .timeline and ui.view == .timeline and ui.timeline.range.long() > 0) {
        ends = .{ @min(ui.timeline.range.first, n - 1), @min(ui.timeline.range.last, n - 1) };
    }
    var all: Session.Bits = 0;
    for (@min(ends[0], ends[1])..@max(ends[0], ends[1]) + 1) |i| if (!Groups.hidden(s, i)) {
        all |= Session.bit(i);
    };
    return all;
}
/// With Shift, a click on a name goes as far as that track. False if there is no way to
/// go.
fn extend(ui: *Ui, s: *Session, i: usize) bool {
    const n = Groups.tracks(s);
    if (ui.master or i >= n or s.open.strip >= n) return false;
    ui.reach = .{ .from = s.strip().module.id, .to = s.strips.items[i].module.id };
    ui.focus = .track;
    return true;
}
/// Shows the tracks of a group, or only the group. With Option all groups do the same.
pub fn foldTrack(ui: *Ui, s: *Session, i: usize) void {
    if (!Groups.holds(s, i)) return;
    const on = !Groups.folded(s, i);
    const was = s.open.strip;
    for (0..s.strips.items.len) |k| if (k == i or ui.twin) Groups.fold(s, k, on);
    Timeline.refold(ui, s);
    if (s.open.strip != was) ui.focus = .track;
    if (ui.view == .grid and !ui.expandedClip()) grid.reveal(ui, s);
}
/// The tracks that somebody has chosen go through a new group.
fn group(ui: *Ui, s: *Session) !void {
    ui.select(s, try Groups.gather(s, ui.picked(s)));
    ui.focus = .track;
    ui.status = "Its tracks go through this group now, with its level, its mute and solo, and its effects. G folds it.";
}
/// Takes tracks out of their group, or a group away. Its tracks stay.
fn ungroup(ui: *Ui, s: *Session) !void {
    if (ui.master) return error.NoGroup;
    const all = ui.picked(s);
    var many: usize = 0;
    var gone = false;
    var i = s.strips.items.len;
    // The last one first, so that they stay in order.
    while (i > 0) {
        i -= 1;
        if (all & Session.bit(i) == 0) continue;
        if (Groups.holds(s, i)) {
            try Groups.dissolve(s, i);
            gone = true;
        } else if (Groups.over(s, i)) |k| {
            // Without its group it is on its own anyway.
            if (all & Session.bit(k) != 0) continue;
            _ = try Groups.move(s, i, .{ .before = Groups.end(s, k) });
            many += 1;
        }
    }
    ui.focus = .track;
    ui.status = if (gone) "This is no group any more. Its tracks stay, and go where it went." else switch (many) {
        0 => "This track is in no group.",
        1 => "This track is in no group any more. It stands behind it now.",
        else => "These tracks are in no group any more. They stand behind it now.",
    };
}
/// What the open track is in the song. WATERSHED says it by itself.
fn nextRole(s: *Session) void {
    const x = s.strip();
    const all = Streams.roles;
    const now = if (x.stem) |role| std.mem.findScalar(Session.Stem, &all, role).? + 1 else 0;
    x.stem = if (now < all.len) all[now] else null;
}
/// Shows a module wherever it can be seen.
pub fn show(ui: *Ui, s: *Session, id: u32) void {
    ui.focus = .{ .device = id };
    if (ui.view == .rack) rack.reveal(ui, s, id);
    if (s.chainOf(id)) |i| if (i != devices.strip(ui, s)) ui.select(s, i);
    if (!ui.view_locked) ui.tab = .devices;
    devices.reveal(ui, s, id);
}
fn openPanel(ui: *Ui, s: *Session, id: u32) void {
    if (s.patch.find(id) == null) return;
    ui.select(s, s.chainOf(id) orelse s.stripOf(id) orelse s.strips.items.len);
    if (Session.Bundle.hidden(s, id)) |number| {
        Session.Bundle.fold(s, number, false);
        ui.bundles.facing = 0;
    }
    ui.focus = .{ .device = id };
    rack.mode(ui, s, .panels, true);
    ui.show(s, id);
}
fn carry(ui: *Ui, what: Carried, x: i32, y: i32) void {
    ui.drag = .{ .carry = .{ .what = what, .x = x, .y = y } };
}

pub fn nextLaunchTiming(ui: *Ui, s: *Session) void {
    // Over all but `song`, which only a clip can say.
    const n = std.enums.values(Timing).len;
    s.quantize = @fromBackingInt(@intCast((@as(usize, @backingInt(s.quantize)) % (n - 1) + 1)));
    ui.status = "When a launched clip takes over. A clip can say otherwise in the clip view.";
}
pub fn down(ui: *Ui, s: *Session, x: i32, y: i32, clicks: usize) void {
    ui.status = "";
    ui.knob_keys = .{};
    Control.yield(ui, s);
    // A word that is offered goes into what is being written, and that goes on.
    if (ui.typing == .code) if (ui.over(x, y)) |h| {
        if (h.action == .lab and h.action.lab == .pond and h.action.lab.pond == .offer) return Lab.press(ui, s, h.action.lab, x, y, false);
    };
    // What was written may have moved everything.
    const wrote = ui.typing == .code or ui.typing == .field;
    ui.finish(s, true);
    if (wrote) ui.draw(s);
    const under = ui.over(x, y);
    // The buttons of the chosen pin are about it.
    if (under == null or !pins.about(under.?.action)) ui.pinned = null;
    const h = under orelse return;
    if (h.action != .canyon or h.action.canyon != .confirm) ui.canyon.pending = null;
    const twice = clicks > 1;
    // In map mode, what can be mapped is chosen and nothing else.
    if (ui.preferences.current == null and ui.map.on) if (Map.targetOf(s, h.action)) |to| return Map.choose(ui, to);
    // The same while a macro waits for what it should lead.
    if (ui.timeline.pending != null and (h.action != .timeline or h.action.timeline != .edit)) {
        Timeline.cancel(ui, s);
        if (h.action != .add_track) return;
    }
    if (ui.preferences.current == null and Board.take(ui, s, h.action)) return;
    if (ui.preferences.current == null and Reins.take(ui, s, h.action)) return;
    // Notes come and go with every second click.
    const even = clicks % 2 == 0;
    if (ui.view_locked) switch (h.action) {
        .pane, .split, .show_detail, .show_browser, .tab, .tracker_view, .score_view, .midi, .map => {
            _ = ui.navigationBlocked();
            return;
        },
        else => {},
    };
    switch (h.action) {
        .mapping => |target| if (!twice) @import("ui/mappings.zig").open(ui, s, target),
        .help_card => |card| ui.wants = .{ .menu = &@import("menus.zig").cards[@backingInt(card)] },
        .touch_window => |mode| if (!ui.navigationBlocked()) Touch.open(ui, mode),
        .touch_key => {}, // Used only by the companion windows.
        .play => ui.playOrStop(s),
        .record => ui.say(s.record()),
        .song_lanes => ui.songLanes(s),
        .lane_range => Automation.change(ui, s, .range),
        .a1 => |g| Automation.gesture(ui, s, g),
        .lane_smooth => Automation.change(ui, s, .smooth),
        .lane_reset => Automation.change(ui, s, .reset),
        .lane_cursor => {
            ui.focus = .lane;
            ui.auto.at = @intFromFloat(std.math.clamp(editor.snap(ui, s, clip.scale(ui, s).tickAt(x)), 0, Session.Timeline.longest - 1));
        },
        .warp_edit => |action| WarpEdit.press(ui, s, action, x),
        .finder => |action| Finder.press(ui, s, action),
        .recall => |action| Recall.press(ui, s, action),
        .retrace => |action| Retrace.press(ui, s, action, x),
        .tempo => if (s.engine.follow.load(.monotonic)) {
            ui.status = "The clock from outside decides about the tempo. EXT ends that.";
        } else {
            const n = Session.Timeline.tempoHere(s);
            if (twice and s.engine.synq.on()) {
                var buf: [16]u8 = undefined;
                ui.typing = .synq_tempo;
                ui.text = .from(tempoName(s.engine.speed(), &buf));
            } else if (twice) ui.typeTempo(s, n) else {
                // The display moves through a ramp. Start the drag at the
                // value of the point being edited so it doesn't jump.
                const bpm = if (s.engine.synq.on()) s.engine.speed() else Session.Timeline.tempoOf(s, n);
                ui.turn(.{ .tempo = n }, @floatCast(std.math.clamp((bpm - slowest) / (fastest - slowest), 0, 1)), x, y, 180);
            }
        },
        .tap => s.tap(@as(f64, @floatFromInt(Midi.now())) / Midi.second()),
        .follow => ui.follow(s),
        .synq => |what| Ports.synqPress(ui, s, what),
        .click => ui.turn(.click, loudness(s.time.click.level), x, y, 120),
        .count => ui.nextCount(s),
        .lane => {
            s.nextLane();
            notes.center(ui, s);
        },
        .keyboard => ui.perform(s, .keyboard),
        .midi => ui.perform(s, .midi),
        .view => |v| ui.visit(s, v),
        .workspace => |mode| Workspace.open(ui, s, mode),
        .board => |p| Board.press(ui, s, p, h.at, x, y, twice),
        .view_lock => if (!twice) Workspace.toggle(ui, s),
        .clip_step => |direction| Workspace.step(ui, s, direction),
        .row => |p| Row.press(ui, s, p, x, y, if (p == .lane) even else twice),
        .note_tool => |tool| notes.pressTool(ui, s, tool),
        .favorites => |p| Favorites.press(ui, s, p),
        .players => |p| Players.press(ui, s, p),
        .chrono => |p| Chrono.press(ui, s, p, twice),
        .pane => |p| ui.sizePane(s, p),
        .generator_key => |x_| clip.keyPress(ui, s, x_),
        .canyon => |p| Canyon.press(ui, s, p, y, twice),
        .drum_rack => |p| ui.drum_rack.press(ui, s, p),
        .tab => |t| {
            if (t == .chrono) return Row.open(ui, s, s.open.scene);
            if (t == .canyon) return Canyon.open(ui, s, null);
            ui.low = true;
            ui.tab = t;
            if (t == .clip and ui.listed()) ui.showClip(s);
            if (t == .chords) ui.focus = .chords;
            if (t == .lyrics) ui.focus = .lyrics;
            if (t == .bounce) ui.focus = .bounce;
            if (t == .versions) Past.open(ui);
        },
        .show_browser => ui.perform(s, .browser),
        .show_load => ui.status = if (s.engine.profile.toggle()) "Load is a share of the audio block. Select a track and open DEVICES for FREEZE." else "Device load meters off.",
        .show_detail => ui.perform(s, .detail),
        .split => if (twice) ui.sizePane(s, if (ui.workspace.pane == .maximum) .restore else .maximum) else {
            ui.drag = .{ .split = y };
        },

        .use => |k| if (ui.midi) |m| m.flip(k.port.side, k.port.index, k.what),
        .offset => |k| if (ui.midi) |m| {
            if (twice) return m.shift(k.side, k.index, 0);
            const now = m.slots.getPtr(k.side).items[k.index].offset;
            // One point is a millisecond.
            const way: f32 = Midi.offsets[1] - Midi.offsets[0];
            ui.turn(.{ .offset = k }, @as(f32, @floatFromInt(now - Midi.offsets[0])) / way, x, y, way);
        },
        .takeover => |how| if (ui.midi) |m| {
            m.takeover = how;
            m.save();
            ui.status = switch (how) {
                .jump => "What a control turns goes at once to where the control is.",
                .pickup => "A control does nothing until it gets to where its knob on the screen is.",
                .scale => "A control and its knob on the screen reach the end of their ways together.",
            };
        },
        .maker => |p| {
            Discovery.stop(ui);
            ui.discovery.open = false;
            Maker.press(ui, s, p, x, y, twice);
        },
        .discover => |p| Discovery.press(ui, s, p),
        .nearby => |p| Nearby.press(ui, s, p),
        .map => if (ui.set_list.on) Map.flip(ui) else ui.perform(s, .map),
        .link => |to| {
            Map.choose(ui, to);
            if (twice) Map.visit(ui, s, to);
        },
        .unlink => |to| s.remote.remove(to),
        .bound => |b| if (s.remote.find(b.to)) |l| {
            if (twice) {
                (if (b.high) &l.high else &l.low).* = if (b.high) 1 else 0;
            } else ui.turn(.{ .bound = b }, if (b.high) l.high else l.low, x, y, 180);
        },
        .way => |to| if (s.remote.find(to)) |l| Map.nextWay(s, l),

        .bounce => {
            ui.focus = .bounce;
            Exports.press(ui, s);
        },
        .option => |o| Exports.turn(ui, s, o.id, o.by),
        .name_files => {
            ui.focus = .bounce;
            ui.perform(s, .rename);
        },
        .export_folder => ui.wants = .exports,
        .reveal => ui.wants = .reveal,
        .version => |p| Past.press(ui, s, p, twice),
        .timeline => |p| Timeline.press(ui, s, p, x, y, twice),

        .search => ui.typing = .search,
        .forget => {
            ui.browser.search_len = 0;
            ui.browser.top = 0;
        },
        .hear_files => {
            ui.browser.hear = !ui.browser.hear;
            s.engine.preview.give(null);
        },
        .fold => |f| ui.say(Browser.turn(ui, s, f)),
        .pick => |p| {
            ui.browser.picked = p;
            if (twice) ui.say(ui.put(s, p)) else ui.carry(.{ .pick = p }, x, y);
        },
        .add_folder => ui.wants = .folder,
        .find_sound => |n| ui.wants = .{ .lost = n },

        .rack_mode => |to| rack.mode(ui, s, to, false),
        .rack_window => |what| RackWindow.press(ui, s, what),
        .rack_fold => |i| rack.Rows.flip(ui, s, i),
        .rack_open => |id| {
            // A click opens any panel. Dragging a chained device uses the
            // same insert routing and history as the detail pane.
            const m = s.patch.find(id) orelse return;
            if (m.switches() and s.chainOf(id) != null) {
                ui.carry(.{ .module = id }, x, y);
                ui.drag.carry.open_panel = true;
            } else ui.openPanel(s, id);
        },
        .rack_zoom => |by| {
            const a = ui.areas().main;
            rack.zoomAt(ui, s, a.x + @divTrunc(a.w, 2), a.y + @divTrunc(a.h, 2), if (by == 0) 100 else @floatFromInt(ui.rack_zoom + by));
        },
        .title => |id| {
            ui.focus = .{ .device = id };
            if (ui.view == .rack) if (s.stripOf(id)) |i| if (i != s.open.strip or ui.master) ui.select(s, i);
            ui.carry(.{ .module = id }, x, y);
        },
        .remove => |id| ui.say(s.removeModule(id)),
        .voice_count => |p| if (s.patch.find(p.id)) |m| {
            const index = Module.voiceIndex(m.kind) orelse return;
            const spec = m.about.params[index];
            if (p.notes < spec.min or p.notes > spec.max) return;
            const k = Hands.Knob{ .id = m.id, .index = index };
            // A modular patch may stack several cards per note. Keep as many
            // copies as fit while delivering the requested independent notes.
            var cards: i32 = p.notes;
            if (m.kind == .voices) {
                const unison = m.baseNearest(4);
                const copies = @min(unison, @divTrunc(spec.max, cards));
                if (copies < unison) {
                    Hands.pick(s, .{ .id = m.id, .index = 4 }, copies);
                    ui.status = "Unison reduced to fit the selected notes on eight voices.";
                }
                cards *= copies;
            }
            Hands.pick(s, k, cards);
            ui.owns(s, k);
            Automation.touch(ui, s, k);
            s.balance();
        },
        .power => |id| if (s.patch.find(id)) |m| m.off.store(!m.off.load(.monotonic), .monotonic),
        .edit => |id| ui.asked = id,
        .wake => |id| ui.wants = .{ .wake = id },
        .bay => |p| Bay.press(ui, s, p, x, y),
        .cables => |p| if (p == .inspect) {
            ui.drag = .{ .cable_pin = .{ .cable = p.inspect, .x = x, .y = y } };
        } else Cables.press(ui, s, p, x, y, twice),
        .bundle => |p| Bundles.press(ui, s, p, x, y, twice),
        .head => |r| if (s.patch.find(r.id)) |m| {
            if (Stacks.has(m.kind)) m.chosen = r.head;
        },
        .loop_loom => |a| @import("ui/loop_loom.zig").press(s, a),
        .slice_x4 => |a| SliceX4.press(ui, s, a, h.at, x, y, twice),
        .spectral => |a| Spectral.press(ui, s, a, h.at, x, y, twice),
        .poly_edit => |a| PolyVintage.press(ui, s, a),
        .fly_key => |k| @import("../rack/devices/king_fly/panel.zig").press(ui, s, k),
        .poly_page => |a| {
            if (s.patch.find(a.id)) |m| {
                if (m.state == .poly_keys and a.page < m.about.params.len / 12) m.state.poly_keys.page = a.page;
            }
        },
        .ion_p8 => |a| IonP8.press(ui, s, a, h.at, x, y, twice),
        .wave16 => |a| Wave16.press(ui, s, a, h.at, x, y, twice),
        .sample_keys => |a| SampleKeys.press(ui, s, a, h.at, x, y),
        .parsec => |a| Parsec.press(ui, s, a),
        .look => |p| Dresser.press(ui, s, p, x, y),
        .matrix_route => |r| if (s.patch.find(r.id)) |m| {
            if (m.kind == .mod_matrix) m.chosen = r.route;
        },
        .capture_motion => |id| {
            if (s.captureMotion(id)) {
                ui.status = "Captured into an empty MIDI clip. Bypass a generator to hear just the clip.";
            } else |err| ui.say(err);
        },
        .preset => |p| Presets.press(ui, s, p),
        .zone => |p| Zones.press(ui, s, p),
        .pigeon => |p| PigeonPanel.press(ui, s, p),
        .fm1 => |p| Fm1.press(ui, s, p),
        .courier => |p| CourierPanel.press(ui, s, p),
        .rein => |p| Reins.press(ui, s, p, x, y, twice),
        .preferences => |p| {
            Preferences.press(ui, s, p, twice);
            if (p == .synth and p.synth == .analog and p.synth.analog == .control)
                ui.preferences.synth.analog.begin(ui, p.synth.analog.control, x, y, twice);
        },
        .wire => |p| Wires.press(ui, s, p, twice),
        .mix => |p| Mix.press(ui, s, p, x, y, twice),
        .versus => |p| Versus.press(ui, s, p, x),
        .learn => |k| if (s.patch.find(k.id)) |m| {
            const p = m.state.plugin;
            p.learn(k.index - Plugin.first_knob);
            if (p.learning != null) ui.status = "Now move a control in the plug-in's own window.";
        },
        .sample => |id| ui.wants = .{ .sample = id },
        .hear => |id| if (s.patch.find(id)) |m| {
            const to = s.patch.find(m.parent) orelse m;
            Drum.audition(to, m.pad);
        },
        .knob => |k| if (s.patch.find(k.id)) |m| {
            if (k.index >= m.about.params.len) return;
            ui.knob_keys.select(k, m);
            if (m.kind == .courier) m.chosen = @intCast(k.index);
            ui.turn(.{ .setting = k }, m.shareAt(k.index, m.baseValue(k.index)), x, y, if (m.kind == .cv_in and k.index == 1) 1175 else 180);
            Automation.touch(ui, s, knobOf(k));
            if (twice) ui.dial(s, m.shareAt(k.index, @floatFromInt(m.begins(k.index))));
        },
        .putney_pin => |p| if (s.patch.find(p.id)) |m| {
            if (m.kind == .fons4) {
                const board = @import("../rack/devices/fons4/dsp.zig");
                const k = knobOf(.{ .id = p.id, .index = @intCast(board.slot(p.row, p.col)) });
                Hands.pick(s, k, board.toggle(m, p.row, p.col));
                ui.owns(s, k);
                s.balance();
            }
        },
        .choice => |c| if (s.patch.find(c.setting.id)) |m| {
            const n: i32 = @intCast(m.about.params[c.setting.index].labels.?.len);
            const k = knobOf(c.setting);
            const value = @mod(m.baseNearest(k.index) + c.by, n);
            if (m.kind == .drums and k.index >= Drum.bus(0)) {
                Session.PadChain.route(s, m.id, @intCast(k.index - Drum.bus(0)), @intCast(value)) catch |err| return ui.say(err);
            } else Hands.pick(s, k, value);
            ui.owns(s, k);
            Automation.touch(ui, s, k);
            s.balance();
        },
        .gauge => |id| gauge.again(s, id),
        .stick, .bars, .treads, .pack => {
            ui.panel_zoom = if (ui.view == .rack and ui.areas().main.has(x, y)) rack.lens(ui) else .{};
            const z = ui.panel_zoom;
            const px, const py = z.point(x, y);
            const left, const top = z.point(h.at.x, h.at.y);
            const area = Area{ .x = left, .y = top, .w = z.undo(h.at.w), .h = z.undo(h.at.h) };
            switch (h.action) {
                .stick => |p| stick.down(ui, s, p, area, px, py, twice),
                .bars => |p| bars.down(ui, s, p, px, py, twice),
                .treads => |p| treads.down(ui, s, p, px, py),
                .pack => |a| ui.say(Packs.down(ui, s, a, area, px, py)),
                else => unreachable,
            }
        },
        .pad => |p| if (s.patch.find(p.id)) |m| {
            Canyon.pressPad(ui, s, m, p.index);
        },
        .synth => |c| if (s.patch.find(c.id)) |m| {
            // One step below the first synth, the pad is empty.
            const now: i32 = if (s.patch.onPad(m.id, m.chosen)) |synth| @backingInt(Module.synthOf(synth.kind).?) else -1;
            const to = @mod(now + 1 + c.by, @as(i32, drums.count) + 1) - 1;
            ui.say(s.setPad(m.id, m.chosen, if (to < 0) null else @fromBackingInt(@intCast(to))));
        },
        .unload => |i| ui.say(s.unload(i)),
        .rack => ui.drag = .{ .rack = .{ .x = x, .y = y } },
        .jack => |j| rack.pull(ui, s, j, x, y),

        .fresh => {},
        .add_track => |kind| ui.addTrack(s, kind),
        .remove_track => |i| ui.say(ui.removeTracks(s, if (ui.picked(s) & Session.bit(i) != 0) ui.picked(s) else Session.bit(i))),
        .fold_track => |i| ui.foldTrack(s, i),
        .role => nextRole(s),
        .header => |i| {
            if (ui.fine and ui.extend(s, i)) return;
            ui.select(s, i);
            ui.focus = .track;
            if (!ui.view_locked) ui.tab = .devices;
            if (twice) ui.visit(s, .rack) else if (i < s.strips.items.len) ui.carry(.{ .track = i }, x, y);
        },
        .strip => |i| if (i != devices.strip(ui, s)) {
            ui.select(s, i);
            ui.focus = .track;
        },
        .cell => |spot| {
            const there = s.at(spot) != null;
            ui.master = false;
            ui.focus = .clip;
            s.show(spot);
            if (there) {
                if (!ui.view_locked) ui.tab = .clip;
                ui.carry(.{ .cell = spot }, x, y);
            } else if (twice) if (s.strips.items[spot.strip].group) ui.foldTrack(s, spot.strip) else ui.fill(s, spot);
        },
        .launch => |spot| ui.say(s.press(spot)),
        .arm => |i| ui.arm(s, i),
        .ear => |c| ui.say(Session.Ears.next(s, c.strip, c.by)),
        .bird => |id| ui.say(Session.Ears.follow(s, id)),
        .mpe => |a| panel.setMpe(ui, s, a),
        .channel => |c| Session.Ears.setChannel(s, c.strip, @as(i32, s.strips.items[c.strip].source.channel) + c.by),
        .keys => |by| s.pickLane(@intCast(@mod(@as(i32, @intCast(s.lane())) + by, Track.lanes))),
        .source => |c| {
            ui.say(Recorder.nextSource(s, c.strip, c.by));
            if (Recorder.source(s, c.strip) == .input) ui.status = "MONITOR lets you hear it. Auto does so while the track is armed. Without headphones it may howl.";
        },
        .scene => |i| ui.fire(s, i),
        .stop => |i| Groups.stop(s, i),
        .stop_all => s.stopAll(),
        .slot => |q| {
            if (q.strip != devices.strip(ui, s)) ui.select(s, q.strip);
            ui.show(s, q.id);
            if (twice) ui.visit(s, .rack) else ui.carry(.{ .module = q.id }, x, y);
        },
        .fader => |id| if (s.patch.find(id)) |m| {
            const absolute = ui.view == .controls;
            ui.turn(.{ .fader = id }, m.shareAt(0, m.baseValue(0)), x, y, @floatFromInt(if (absolute) h.at.h else grid.way(ui)));
            Automation.touch(ui, s, .{ .id = id });
            if (twice) ui.dial(s, m.shareAt(0, @floatFromInt(m.about.params[0].initial))) else if (absolute) ui.dial(s, @as(f32, @floatFromInt(h.at.y + h.at.h - y)) / @as(f32, @floatFromInt(h.at.h)));
        },

        .new_clip, .open_sound => ui.begin(s),
        .copy => ui.say(s.copyClip()),
        .delete => s.removeClip(),
        .quantize => ui.nextLaunchTiming(s),
        .others => notes.showOthers(ui, s),
        .in_key => {
            if (Chrono.rhythmOnly(s, s.open.strip)) return;
            ui.roll.keyed = !ui.roll.keyed;
            var tonic: [4]u8 = undefined;
            const k = Score.rowKey(s) orelse Score.keyOf(s);
            ui.status = if (!ui.roll.keyed) "Every key is free again." else style.print(&ui.roll.words, "Notes land in {s} {s} now. CHORDS sets the key of the song.", .{ k.name().text(&tonic), @import("theory").key.scales[k.scale].name });
        },
        .at => if (s.at(s.open)) |c| {
            c.at = @fromBackingInt(@intCast((@as(usize, @backingInt(c.at)) + 1) % std.enums.values(Timing).len));
        },
        .then => |part| if (s.at(s.open)) |c| {
            const Then = Session.Follow.Then;
            const t = &c.then;
            switch (part) {
                .after => t.after = stepOn(&Then.rounds, t.after),
                .odds => t.odds = stepOn(&Then.chances, t.odds),
                .first => t.first = @fromBackingInt(@intCast((@as(usize, @backingInt(t.first)) + 1) % std.enums.values(Then.Act).len)),
                .second => t.second = @fromBackingInt(@intCast((@as(usize, @backingInt(t.second)) + 1) % std.enums.values(Then.Act).len)),
            }
        },
        .voice => |i| if (Chrono.permitsLane(s, i)) s.toggleLane(i),
        .style => |by| s.nextStyle(by),
        .seed => s.newSeed(),
        .part => s.nextPart(),
        .take => |i| if (Chrono.permitsLane(s, i)) s.nextTake(i),
        .sequencer => s.toggleSequencer(),
        .snap => s.snap = !s.snap,
        .clear => s.clearPlayed(),
        .longer => |by| s.setLength(clip.steps(s) + by),
        .times => |t| s.setLength(if (t == .half) @divTrunc(clip.steps(s), 2) else clip.steps(s) * 2),
        .ruler => if (twice) {
            Segments.press(ui, s, .all);
            ui.sight.zoom = 1;
        } else {
            ui.drag = .{ .time = .{ .tick = clip.scale(ui, s).tickAt(x), .y = y } };
        },
        .segment => |what| Segments.press(ui, s, what),
        .clip_end => {
            // Asked before the mouse holds the end, for then it stays.
            const k = clip.scale(ui, s);
            ui.drag = .{ .length = k };
        },
        // From the automation it leads to the notes, or to the sound.
        .roll => if (!ui.auto.on) {
            if (s.slot() != null) ui.unroll(s, !ui.roll.on);
        } else {
            ui.automate(s, false);
            if (s.slot() != null) ui.unroll(s, true);
        },
        .lane_of => |i| {
            s.pickLane(i);
            notes.center(ui, s);
        },
        .notes_of => |i| {
            ui.focus = .clip;
            s.pickLane(i);
            if (twice) ui.unroll(s, true);
        },
        .next_step => notes.nextStep(ui),
        .tracker_view => {
            ui.low = true;
            ui.tab = .clip;
            ui.showTracker(s, true);
        },
        .score_view => {
            ui.low = true;
            ui.tab = .clip;
            ui.showScore(s);
        },
        .score => |what| Score.press(ui, s, what, x, y, twice),
        .chords => |what| Chords.press(ui, s, what, x, y, twice),
        .tuning => |what| Tunings.press(ui, s, what),
        .verse => |what| Verse.press(ui, s, what, x, y, twice),
        .stage => Stage.dismiss(ui),
        .set_list => |a| Show.press(ui, s, a),
        .tracker => Tracker.touch(ui, s, x, y, even),
        .tracker_size => Tracker.nextSize(ui),
        .tracker_step => ui.tracker.step = switch (ui.tracker.step) {
            0 => 1,
            1 => 2,
            2 => 4,
            else => 0,
        },
        .tracker_follow => ui.tracker.follow = !ui.tracker.follow,
        .freeze => {
            notes.freeze(ui, s);
            notes.center(ui, s);
        },
        .notes => notes.touch(ui, s, x, y, even),
        .note => |i| notes.grab(ui, s, i, .move, x, y, even),
        .ghost => |g| notes.visit(ui, s, g[0], g[1], x, y),
        .note_end => |i| notes.grab(ui, s, i, .stretch, x, y, even),
        .velocity => |i| notes.grab(ui, s, i, .velocity, x, y, false),
        .expression => |i| notes.drawGesture(ui, s, i, x, y, even),
        .piano => {
            ui.focus = .notes;
            ui.drag = .piano;
            notes.press(ui, s, y);
        },
        .shows => |by| wheels.next(ui, s, by),
        .curve => editor.touch(ui, s, x, y, even),
        .corner => |i| editor.grab(ui, s, i, x, y, even),
        .wipe => editor.wipe(ui, s),
        .automate => ui.automate(s, !ui.auto.on),
        .tool => |tool| ui.pickTool(tool),
        .flex => |i| editor.flex(ui, s, i, x, y, even),
        .start => {
            ui.focus = .lane;
            if (twice) return Automation.resetStart(ui, s);
            const share = Automation.start(ui, s);
            Automation.setStart(ui, s, share);
            ui.turn(.start, share, x, y, 180);
        },
        .ride => |what| {
            ui.focus = .lane;
            if (what == .wheel) s.pickLane(what.wheel.lane);
            Automation.choose(ui, s, what);
        },
        .unride => |what| {
            ui.focus = .lane;
            editor.remove(s, what);
        },
        .unfold => |f| {
            ui.focus = .lane;
            Automation.unfold(ui, f);
        },
        .rides_of => |by| {
            ui.focus = .lane;
            Automation.nextTrack(ui, s, by);
        },
        .mode => |mode| {
            ui.focus = .lane;
            Automation.setMode(ui, s, s.open.strip, mode);
        },
        .next_mode => |i| ui.nextMode(s, i),
        .regain => Hands.yield(s),
        .warp => |by| clip.nextWarp(s, by),
        .tempo_times => |t| if (s.sound()) |c| clip.set(s, .tempo, @intCast(if (t == .half) c.comp.open().tempo / 2 else c.comp.open().tempo * 2)),
        .turn_clip => |what| clip.flip(s, what),
        .spectrogram => ui.spectra.on = !ui.spectra.on,
        .fill_clip => clip.fill(s),
        .normalize_clip => clip.normalize(ui, s),
        .next_tools => notes.nextPage(ui),
        .clip_effects => if (s.sound()) |c| {
            ui.effects = if (ui.effects == c.id) 0 else c.id;
            if (ui.effects != 0) ui.status = "These belong to this clip. Drag one up or down to set it.";
        },
        .clip_knob => |k| if (s.sound()) |c| {
            const p = clip.handles.getPtrConst(k);
            if (twice) return clip.set(s, k, if (k == .tempo and c.comp.open().sound != null) @intFromFloat(@round(c.comp.open().sound.?.tempo * 100)) else p.initial);
            ui.turn(.{ .clip = k }, style.share(p, clip.valueOf(c, k)), x, y, 180);
        },
        .wave => if (even) pins.add(ui, s, x) else if (s.sound()) |c| {
            ui.drag = .{ .slip = .{ .from = c.comp.open().from, .x = x } };
        },
        .pin => |n| pins.touch(ui, s, n, x, even),
        .pins => |what| pins.press(ui, s, what),
        .slice => |way| ui.sliceClip(s, way),
        .takes => |deed| {
            if (deed == .record) return ui.recordTakes(s);
            ui.focus = .takes;
            ui.say(Session.Takes.do(s, deed));
        },
        .take_of => |t| takes.touch(ui, s, t.index, t.what, x, y, even),
        .comp => takes.pick(ui, s, x, even),
        .seam => |i| takes.grab(ui, s, i, x, y, even),
        .hear_all => {
            ui.focus = .takes;
            Session.Takes.listen(s, null);
            if (s.where() == null) ui.start(s);
        },
        .apart => |what| Streams.press(ui, s, what),
        .bird_job => |what| Birds.press(ui, s, what),
        .ice => |what| Ice.press(ui, s, what),
        .dj => |p| DJ.press(ui, s, p, h.at, x, y, twice),
        .lab => |what| Lab.press(ui, s, what, x, y, twice),
    }
}
/// More takes of the open sound clip, one each time around, until this is asked
/// for again. They are seen as they come in.
pub fn recordTakes(ui: *Ui, s: *Session) void {
    const ran = Recorder.running(s, s.open.strip) != null;
    s.recordTakes() catch |e| return ui.say(e);
    if (ran or ui.view_locked) return;
    ui.master = false;
    ui.low = true;
    ui.tab = .clip;
    if (ui.auto.on) ui.automate(s, false);
    if (s.sound() != null) ui.focus = .takes;
    ui.spread(s);
}
/// An audio track waits to record, or does not any more.
pub fn arm(ui: *Ui, s: *Session, i: usize) void {
    const x = &s.strips.items[i];
    x.armed = !x.armed;
    s.arm();
    if (!x.armed or Recorder.source(s, i) != .none) return;
    if (!ui.view_locked) {
        ui.select(s, i);
        ui.low = true;
        ui.tab = .devices;
    }
    ui.say(error.NoSource);
}
/// The whole row begins with the next bar.
pub fn fire(ui: *Ui, s: *Session, scene: usize) void {
    if (ui.view == .grid) s.show(.{ .strip = s.open.strip, .scene = scene });
    s.launchScene(scene);
}
/// Play and Stop. If the grid has every track, but somebody looks at the timeline
/// and lets the song begin, the timeline is meant.
pub fn playOrStop(ui: *Ui, s: *Session) void {
    if (ui.view == .timeline and Session.Timeline.returns(s)) s.backAll();
    s.toggle();
}
/// What is open plays: a clip of the grid from the next bar on, or the timeline from
/// there.
pub fn start(ui: *Ui, s: *Session) void {
    if (s.time.front) Timeline.play(ui, s) else ui.say(s.press(s.open));
}
pub fn toggleClick(ui: *Ui, s: *Session) void {
    Session.Timeline.toggleClick(s);
    ui.status = if (s.time.click.on) "The metronome is on. No recording and no export has it. Drag it up or down to make it louder or softer." else "";
}
pub fn nextCount(ui: *Ui, s: *Session) void {
    Session.Timeline.nextCount(s);
    ui.status = switch (s.time.click.bars) {
        0 => "REC lets the song begin at once.",
        1 => "REC counts one bar before the song begins. PLAY does not count.",
        else => "REC counts two bars before the song begins. PLAY does not count.",
    };
}
/// Where the level of the metronome is on its way.
fn loudness(level: i8) f32 {
    const ends = Session.Timeline.Click.levels;
    return @as(f32, @floatFromInt(level - ends[0])) / (ends[1] - ends[0]);
}
/// The song follows the clock of another device, or it goes its own way again.
pub fn follow(ui: *Ui, s: *Session) void {
    const on = !s.engine.follow.load(.monotonic);
    if (on and s.engine.synq.on()) s.engine.enableSynq(false) catch {
        ui.status = "Could not leave SynQ.";
        return;
    };
    if (on) s.engine.cancelSceneTempo();
    s.engine.follow.store(on, .release);
    ui.status = if (!on) "" else if (ui.midi == null) "There are no MIDI devices, so no clock will come." else if (Ports.leader(ui) == null) "The song waits for a MIDI clock. SYNC in the MIDI tab says whose clock counts." else "The song starts, stops and goes on with the device that leads.";
}
pub fn turn(ui: *Ui, what: @FieldType(@FieldType(Drag, "knob"), "what"), value: f32, x: i32, y: i32, way: f32) void {
    ui.drag = .{ .knob = .{ .what = what, .value = value, .x = x, .y = y, .way = way } };
}
pub fn knobOf(x: Setting) Hands.Knob {
    return .{ .id = x.id, .index = @intCast(x.index) };
}
/// The knob of a module that the mouse holds, if it does.
fn inHand(ui: *const Ui) ?Hands.Knob {
    if (ui.drag != .knob) return null;
    return switch (ui.drag.knob.what) {
        .setting => |x| knobOf(x),
        .fader => |id| .{ .id = id, .index = 0 },
        else => null,
    };
}
/// Brings the knob that the mouse holds to a share of its way.
pub fn dial(ui: *Ui, s: *Session, share: f32) void {
    const k = ui.inHand().?;
    Hands.hold(s, k, null);
    ui.drag.knob.held = true;
    ui.drag.knob.value = share;
    Hands.turn(s, k, share);
    // A surface can present channel mute as a continuous control.
    if (k.index == 2) if (s.patch.find(k.id)) |m| if (m.kind == .channel) s.balance();
    ui.owns(s, k);
    Automation.touch(ui, s, k);
}
/// Tells whose word counts now.
pub fn owns(ui: *Ui, s: *const Session, k: Hands.Knob) void {
    const m = s.patch.find(k.id) orelse return;
    if (m.wanted(k.index) and m.led(k.index) == null and !s.hands.writes(k)) ui.status = "This is yours now, until its clip starts again. RESUME gives it back to the clip.";
}
/// The mouse does not hold a knob any more.
fn unhand(ui: *Ui, s: *Session) void {
    s.engine.room.talk.store(false, .release);
    if (ui.inHand()) |k| if (ui.drag.knob.held) {
        if (ui.drag.knob.spring) ui.dial(s, 8192.0 / 16383.0);
        Hands.leave(s, k);
    };
    if (ui.drag == .stick) stick.leave(s, &ui.drag.stick);
    if (ui.drag == .partials) Spectral.leave(s, &ui.drag.partials);
    if (ui.drag == .bars) bars.leave(s, &ui.drag.bars);
}
/// Up and right both turn a knob clockwise.
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    switch (ui.drag) {
        .none => {},
        .partials => |*grip| Spectral.move(ui, s, grip, x, y),
        .sx_lock => |grip| SliceX4.move(ui, s, grip, x, y),
        .analog => |grip| ui.preferences.synth.analog.move(grip, x, y, ui.fine),
        .bubble => |grip| Board.move(ui, s, grip, x, y),
        .canyon => |*grip| Canyon.move(ui, s, grip, x, y),
        .retrace => |from| Retrace.move(ui, from, x),
        .knob => |*k| {
            if (k.spring) {
                const dx = @as(f32, @floatFromInt(x - k.x));
                return ui.dial(s, if (@abs(dx) <= 3) 8192.0 / 16383.0 else std.math.clamp(0.5 + dx / k.way, 0, 1));
            }
            const way = k.way * @as(f32, if (ui.fine) 10 else 1);
            const dx = if (k.what == .fader or k.vertical) 0 else x - k.x;
            const by = @as(f32, @floatFromInt(dx - (y - k.y))) / way;
            k.x = x;
            k.y = y;
            if (ui.inHand()) |w| if (s.patch.find(w.id)) |m| {
                if (by == 0) return;
                // A clip may have moved it since the mouse went down.
                if (!k.held) k.value = m.shareAt(w.index, m.baseValue(w.index));
                return ui.dial(s, std.math.clamp(k.value + by, 0, 1));
            };
            k.value = std.math.clamp(k.value + by, 0, 1);
            switch (k.what) {
                .tempo => |n| {
                    const bpm = slowest + k.value * (fastest - slowest);
                    if (by != 0) Session.Timeline.performTempo(s, n, if (ui.fine) @round(bpm * 10) / 10 else @round(bpm));
                },
                .setting, .fader => {},
                .mix => |what| Mix.move(ui, s, what, k.value),
                .inside => |w| if (s.patch.find(w.id)) |m| if (by != 0 and m.state == .plugin) m.state.plugin.ask(w.index, k.value),
                .rein => |r| if (by != 0) Reins.set(ui, s, r.of, r.part, k.value),
                .clip => |h| clip.set(s, h, style.valueAt(clip.handles.getPtrConst(h), k.value)),
                .offset => |w| if (ui.midi) |m| m.shift(w.side, w.index, @intFromFloat(@round(Midi.offsets[0] + k.value * (Midi.offsets[1] - Midi.offsets[0])))),
                .bound => |b| if (s.remote.find(b.to)) |l| {
                    (if (b.high) &l.high else &l.low).* = k.value;
                },
                .start => Automation.setStart(ui, s, k.value),
                .click => {
                    // A click that trembles is still one.
                    k.held = k.held or @abs(k.value - loudness(s.time.click.level)) * way > 3;
                    if (!k.held) return;
                    const ends = Session.Timeline.Click.levels;
                    Session.Timeline.setClick(s, @intFromFloat(@round(ends[0] + k.value * (ends[1] - ends[0]))));
                    ui.status = style.print(&ui.timeline.words, "The metronome is at {d} dB.{s}", .{ s.time.click.level, if (s.time.click.on) "" else " A click switches it on." });
                },
            }
        },
        .carry => |*c| {
            c.moved = c.moved or @abs(x - c.x) + @abs(y - c.y) > 4;
            if (c.moved) {
                c.x = x;
                c.y = y;
                ui.leaf(s, x, y);
            }
        },
        .cable_depth => |*c| c.move(ui, s, x, y),
        .cable_pin => |p| p.move(ui, s, x, y),
        .cable => |*c| {
            c.x = x;
            c.y = y;
        },
        .rack => |*d| {
            rack.pan(ui, s, d.x - x, d.y - y);
            d.x = x;
            d.y = y;
        },
        .row_tempo => |grip| Row.move(s, grip, y, ui.fine),
        .split => |*from| {
            // Consume the motion at either limit so reversing responds at once.
            if (from.* == y) return;
            const before = ui.areas().detail.h;
            if (ui.expandedClip() and y < from.*) return;
            ui.tall.set(ui.tab, before + from.* - y);
            if (ui.workspace.pane != .restore) ui.sizePane(s, .restore);
            ui.tall.set(ui.tab, ui.areas().detail.h);
            from.* = y;
        },
        .length => |k| s.setLength(@intFromFloat(@round(k.tickAt(x) / Track.ticks_per_step))),
        .time => |*d| {
            clip.zoom(ui, s, x, @exp(@as(f64, @floatFromInt(y - d.y)) / 60));
            // What was taken hold of stays under the mouse.
            clip.scroll(ui, s, (d.tick - clip.scale(ui, s).tickAt(x)) / Track.ticks_per_step);
            d.y = y;
        },
        .notes => notes.move(ui, s, x, y),
        .row_notes => Row.View.move(ui, s, x, y),
        .row_time => Row.View.turnTime(ui, x, y),
        .score => Score.move(ui, s, x, y),
        .chords => Chords.move(ui, s, x),
        .verse => Verse.move(ui, x, y),
        .curve => editor.move(ui, s, x, y),
        .takes => takes.move(ui, s, x, y),
        .timeline => {
            Timeline.move(ui, s, x, y);
            const g = ui.drag.timeline;
            // It can also go to the grid.
            const h = ui.over(x, y) orelse return;
            if (ui.view_locked or g.how != .move or !g.moved or g.id == 0 or y >= top_h) return;
            if (!(h.action == .view and h.action.view == .grid) and !(h.action == .workspace and h.action.workspace == .session)) return;
            ui.drag = .{ .carry = .{ .what = .{ .block = g.id }, .x = x, .y = y, .moved = true } };
            ui.leaf(s, x, y);
        },
        .dj => DJ.move(ui, s, x, y),
        .lab => Lab.move(ui, s, x, y),
        .maker => Maker.move(ui, s, x, y),
        .skin => Dresser.move(ui, s, x, y),
        .stick, .bars, .treads, .pack => {
            const px, const py = ui.panel_zoom.point(x, y);
            switch (ui.drag) {
                .stick => stick.move(ui, s, px, py),
                .bars => bars.move(ui, s, px, py),
                .treads => treads.move(ui, s, px, py),
                .pack => Packs.move(ui, px, py),
                else => unreachable,
            }
        },
        .piano => notes.press(ui, s, y),
        .widget_preview => {},
        .sample_keys => SampleKeys.move(ui, s, x, y),
        .pin => pins.move(ui, s, x),
        .slip => |d| clip.slip(s, d.from - @as(i64, @intFromFloat(@as(f64, @floatFromInt(x - d.x)) * clip.framesPer(ui, s) * @as(f64, if (s.sound() != null and s.sound().?.reverse) -1 else 1)))),
    }
}
/// Whatever the mouse carries over the name of a page turns to it.
pub fn leaf(ui: *Ui, s: *Session, x: i32, y: i32) void {
    if (ui.view_locked) return;
    const h = ui.over(x, y) orelse return;
    const was = ui.drag;
    if (h.action == .workspace and was == .carry) {
        const mode = h.action.workspace;
        if (mode == .dj and was.carry.what != .pick) return;
        if (mode != .session and mode != .dj) return;
        Workspace.open(ui, s, mode);
        ui.drag = was;
        return;
    }
    if (h.action != .view or (h.action.view == ui.view and ui.workspace.mode == .studio)) return;
    const to = h.action.view;
    // Clips have no place in the rack, and tracks stay in order.
    if (to == .lab or to == .rack and was.carry.what != .pick) return;
    ui.visit(s, to);
    ui.drag = was;
}
pub fn up(ui: *Ui, s: *Session, x: i32, y: i32) void {
    Favorites.lift(ui, s);
    // Focus loss supplies (-1, -1). Keep the last live depth in that case.
    if (ui.drag == .cable_depth and (x != -1 or y != -1)) ui.move(s, x, y);
    ui.unhand(s);
    const was = ui.drag;
    ui.drag = .none;
    switch (was) {
        .canyon => |g| if (g.moving != 0) Canyon.dropPads(ui, s, g, x, y),
        .cable => |c| rack.drop(ui, s, c, x, y),
        .cable_pin => |p| Cables.press(ui, s, .{ .inspect = p.cable }, x, y, false),
        .carry => |c| if (c.moved) {
            if (ui.view == .dj and ui.areas().main.has(x, y) and c.what == .pick and c.what.pick == .file and c.what.pick.file.track == null) {
                DJ.import(ui, s, x, y, &.{c.what.pick.file.path});
            } else if (ui.aim(s, c.what, x, y)) |goal| ui.say(ui.deliver(s, c.what, goal.to));
        } else if (c.open_panel and x >= 0 and y >= 0) {
            ui.openPanel(s, c.what.module);
        } else if (c.what == .pick and c.what.pick == .file and c.what.pick.file.track == null) ui.listen(s, c.what.pick.file.path),
        .notes => |g| notes.drop(ui, s, g),
        .row_notes => |g| Row.View.drop(ui, s, g),
        .score => |g| Score.drop(ui, s, g.how),
        .chords => |g| Chords.drop(ui, s, &g),
        .curve => |g| editor.drop(ui, s, &g),
        .takes => |g| takes.drop(s, &g),
        .timeline => |g| Timeline.drop(ui, s, &g),
        .pack => |g| ui.say(Packs.leave(ui, s, g)),
        .sample_keys => |g| SampleKeys.release(ui, s, g),
        .sx_lock => |g| SliceX4.release(ui, s, g),
        .dj => |g| DJ.drop(ui, s, g, x, y),
        .lab => |g| Lab.drop(ui, s, &g, x, y),
        .piano, .widget_preview => notes.letGo(ui, s),
        .skin => Dresser.settle(ui),
        .knob => |k| if (k.what == .click) {
            if (!k.held) ui.toggleClick(s);
        } else if (k.what == .offset) if (ui.midi) |m| m.save(),
        else => {},
    }
    ui.mark(s);
}
/// The mouse holds nothing any more, whatever it did.
pub fn empty(ui: *Ui, s: *Session) void {
    Timeline.cancel(ui, s);
    WarpEdit.close(ui, s);
    Recall.close(ui, s);
    Control.end(ui, s);
    notes.letGo(ui, s);
    ui.unhand(s);
    if (ui.drag == .dj) DJ.release(ui, s, ui.drag.dj);
    if (ui.drag == .sx_lock) SliceX4.release(ui, s, ui.drag.sx_lock);
    ui.drag = .none;
}
/// What the Edit menu means for one line of text that is being written. False if it
/// is something else, which is then about the song.
pub fn lineEdits(ui: *Ui, s: *Session, line: *Label, what: Command) bool {
    switch (what) {
        .copy, .cut => {
            if (ui.board) |b| b.put(line.text());
            if (what == .cut) line.* = .{};
        },
        .paste => if (ui.board) |b| {
            const text = b.get(s.engine.alloc) orelse return true;
            defer s.engine.alloc.free(text);
            // One line, and no more than fits.
            const first = std.mem.trim(u8, text[0 .. std.mem.findAny(u8, text, "\r\n") orelse text.len], " \t");
            line.append(Label.from(first).text());
        },
        .delete => line.* = .{},
        .undo, .redo, .all, .duplicate => {},
        else => return false,
    }
    return true;
}
/// Shows the tracker in place of the clip view, or leaves it.
pub fn showTracker(ui: *Ui, s: *Session, on: bool) void {
    if (on and ui.auto.on) ui.automate(s, false);
    Tracker.letGo(ui, s);
    ui.score.on = false;
    ui.tracker.on = on;
    ui.focus = if (on) .tracker else .clip;
    ui.spread(s);
}
/// The same for the score.
pub fn showScore(ui: *Ui, s: *Session) void {
    ui.showTracker(s, false);
    if (ui.auto.on) ui.automate(s, false);
    ui.score.on = true;
    ui.score.held = .{};
    ui.focus = .score;
    ui.spread(s);
}
/// Neither of the two, but the clip view.
fn showClip(ui: *Ui, s: *Session) void {
    ui.showTracker(s, false);
    if (clip.rolls(ui, s)) ui.focus = .notes;
}
/// Whether something else than time from left to right shows the notes.
pub fn listed(ui: *const Ui) bool {
    return ui.tracker.on or ui.score.on;
}
/// The piano roll, the tracker, the score, the automation and takes like some room.
fn spread(ui: *Ui, s: *const Session) void {
    const on = ui.roll.on or ui.listed() or ui.auto.on or takes.shows(ui, s);
    if (on and ui.tall.get(.clip) == clip_h) ui.tall.set(.clip, roll_h) else if (!on and ui.tall.get(.clip) == roll_h) ui.tall.set(.clip, clip_h);
}
/// Shift+A and the mapped song button share one explicit writing destination.
pub fn songLanes(ui: *Ui, s: *Session) void {
    if (ui.navigationBlocked()) return;
    if (s.time.write_song) {
        ui.automate(s, false);
        ui.status = "Song lanes keep playing. Automation writes go to clips.";
        return;
    }
    Hands.end(s);
    ui.low = true;
    ui.tab = .clip;
    ui.master = false;
    s.time.write_song = true;
    ui.auto.at = @intFromFloat(std.math.clamp(s.engine.place() orelse ui.timeline.from, 0, Session.Timeline.longest - 1));
    ui.automate(s, true);
    ui.status = "Song automation follows the transport across clips. Shift+A returns to clip editing.";
}
/// Shows what moves with the open clip, or what was there before.
pub fn automate(ui: *Ui, s: *Session, on: bool) void {
    if (!on) Automation.gesture(ui, s, .cancel);
    if (on) {
        Tracker.letGo(ui, s);
        ui.tracker.on = false;
        ui.score.on = false;
    }
    if (!on and s.time.write_song) {
        Hands.end(s);
        s.time.write_song = false;
        ui.auto.at = 0;
        ui.auto.span = null;
    }
    ui.auto.on = on;
    ui.focus = if (on) .lane else if (clip.rolls(ui, s)) .notes else .clip;
    ui.spread(s);
    if (on) Automation.enter(ui, s);
    if (ui.view == .grid and !ui.expandedClip()) grid.reveal(ui, s);
}
fn pickTool(ui: *Ui, tool: editor.Tool) void {
    ui.focus = .lane;
    ui.auto.tool = tool;
    ui.status = switch (tool) {
        .step => "STEP: draw in steps of the grid.",
        .line => "LINE: draw a straight line. Its middle can be bent, and a double click there makes it straight.",
        .curve => "CURVE: draw a line that begins slowly on its way up and ends slowly on its way down.",
        .free => "FREE: draw whatever you like.",
    };
}
fn nextMode(ui: *Ui, s: *Session, i: usize) void {
    const all = std.enums.values(Hands.Mode);
    Automation.setMode(ui, s, i, all[(@as(usize, @backingInt(s.strips.items[i].mode)) + 1) % all.len]);
}
/// Shows the piano roll, or all four lanes.
pub fn unroll(ui: *Ui, s: *Session, on: bool) void {
    ui.tracker.on = false;
    ui.score.on = false;
    ui.roll.on = on;
    ui.focus = if (on) .notes else .clip;
    ui.spread(s);
    notes.center(ui, s);
    if (ui.view == .grid and !ui.expandedClip()) grid.reveal(ui, s);
}

pub const Cargo = enum { guest, file, paper, synth, instrument, device, effect, part, clip, track };
fn cargoOf(s: *const Session, what: Carried) Cargo {
    const item: Session.Item = switch (what) {
        .cell, .block => return .clip,
        .track => return .track,
        .pick => |p| switch (p) {
            .file => |f| return if (f.track != null) .guest else if (papers.isPaper(f.path)) .paper else if (Instruments.isInstrument(f.path)) .instrument else .file,
            .item => |i| i,
            .protein => |x| Lab.itemOf(x.sort, false),
            .kept => return .part,
        },
        .bundle => return .part,
        .module => |id| blk: {
            const m = s.patch.find(id) orelse return .part;
            if (m.kind != .plugin) break :blk .{ .kind = m.kind };
            break :blk .{ .plugin = if (m.state.plugin.entry) |*e| e else return .part };
        },
    };
    return switch (item.role()) {
        .device => .device,
        .effect => .effect,
        .part => .part,
        .instrument => if (what == .pick and item == .kind and Module.synthOf(item.kind) != null) .synth else .instrument,
    };
}
/// Rack faces already register a clipped, zoomed pad hit behind their
/// knobs, keys and + FX button. Use the rendered address even at a non-unit
/// zoom. A second editor in the detail pane can have a different origin.
fn padDropTarget(ui: *const Ui, s: *const Session, action: Action, x: i32, y: i32) ?Setting {
    const view = &ui.drum_rack;
    if (ui.view == .rack and ui.rack_mode == .panels and view.kit != 0 and
        ui.areas().main.has(x, y) and !Cables.active(ui))
    {
        if (view.mode == .modules) {
            var i = ui.count;
            while (i > 0) {
                i -= 1;
                const pad_hit = ui.hits[i];
                if (pad_hit.action == .pad and pad_hit.action.pad.id == view.kit and pad_hit.at.has(x, y))
                    return pad_hit.action.pad;
            }
            if (view.editor.id == view.kit) {
                const local = rack.local(ui, x, y);
                if (view.editor.origin) |bounds| {
                    if (bounds.has(local[0], local[1]) and local[0] + view.editor.left - bounds.x >= view.editor.split)
                        return view.editor.address;
                }
            }
        }
        if (view.mode == .steps and action == .canyon and action.canyon == .cell)
            return .{ .id = view.kit, .index = action.canyon.cell.pad };
    }
    if (view.editor.under(ui, s, x, y)) |card| return card;
    if (action == .canyon and action.canyon == .cell)
        return .{ .id = (Canyon.kitOf(ui, s) orelse return null).id, .index = action.canyon.cell.pad };
    return Canyon.targetOf(s, action);
}

/// Where something would go if it were let go of here.
pub fn aim(ui: *Ui, s: *const Session, what: Carried, x: i32, y: i32) ?Goal {
    if (ui.view == .controls or Board.covers(ui, s, x, y)) return null;
    const cargo = cargoOf(s, what);
    const h = ui.over(x, y) orelse return null;
    const a = ui.areas();
    if (cargo == .paper) return ui.aimNotes(s, h.*, x, y);
    // The track of another song comes behind all others.
    if (cargo == .guest) return if (a.main.has(x, y)) switch (ui.view) {
        .grid => .{ .to = .fresh, .at = grid.free(ui, s) },
        .timeline => .{ .to = .fresh, .at = Timeline.free(ui, s) },
        .rack, .lab, .dj, .controls => null,
    } else null;
    if (cargo == .file or cargo == .synth or cargo == .effect or cargo == .part or cargo == .instrument or cargo == .device) {
        const target = padDropTarget(ui, s, h.action, x, y);
        if (target) |pad| {
            // A melodic instrument dropped over a drum is never a request
            // to replace the entire kit. MIDI processors are track-only too.
            if (cargo == .instrument or cargo == .device) return null;
            if (cargo == .file or cargo == .synth) return .{ .to = .{ .pad = pad }, .at = h.at };
            // A drop over a pad must never silently insert on the whole track.
            const fits = switch (what) {
                .pick => |p| switch (p) {
                    .item => |item| Session.PadChain.supports(item),
                    .protein => |shape| Session.PadChain.supports(Lab.itemOf(shape.sort, false)),
                    .kept => true,
                    else => false,
                },
                .module => |id| Session.PadChain.available(s, pad.id, id),
                else => return null,
            };
            return .{ .to = .{ .pad = pad }, .at = h.at, .fits = fits and s.patch.onPad(pad.id, @intCast(pad.index)) != null };
        }
    }
    if (what == .pick and what.pick == .file and cargo == .instrument) if (moduleOf(h.action)) |id| if (s.patch.find(id)) |m| if (m.kind == .sample_keys) return .{ .to = .{ .sampler = id }, .at = h.at };
    if (cargo == .file) if (moduleOf(h.action)) |id| if (s.patch.find(id)) |m| if (Session.sampler(m) != null or Session.convolver(m) != null or Session.takesSound(m) or m.kind == .slice_x4 or m.kind == .sample_keys) {
        return .{ .to = if (m.parent != 0) .{ .pad = .{ .id = m.parent, .index = m.pad } } else .{ .sampler = id }, .at = h.at };
    };
    if (cargo == .file or cargo == .synth or cargo == .instrument) if (what == .pick) if (Zones.under(ui, x, y)) |z| return .{ .to = .{ .layer = z.of }, .at = z.at, .fits = Zones.stripOf(s, z.of.id) != null };
    const carries = cargo == .clip or cargo == .track;
    if (ui.low and a.detail.has(x, y)) {
        // A finished file may only have slipped a little.
        if (carries or ui.tab == .bounce or ui.tab == .versions) return null;
        const i = devices.strip(ui, s);
        if (ui.tab == .clip) return if (cargo == .file and !ui.master and s.strip().sort() == .audio) .{ .to = if (s.time.front) .{ .lane = .{ .strip = i, .tick = ui.timeline.range.from } } else .{ .cell = s.open }, .at = clip.roll(ui, s) } else ui.onto(s, cargo, i);
        const role: Session.Item.Role = switch (cargo) {
            .effect => .effect,
            .device => .device,
            else => return ui.onto(s, cargo, i),
        };
        if (ui.tab == .midi) return ui.onto(s, cargo, i);
        const g = devices.gap(ui, s, role, x);
        return .{ .to = .{ .chain = .{ .strip = i, .before = g.before } }, .at = .{ .x = g.x, .y = a.detail.y + 28, .w = 3, .h = a.detail.h - 34 }, .fits = role == .effect or plays(s, i) };
    }
    if (!a.main.has(x, y) or ui.view == .lab or ui.expandedClip()) return null;
    if (ui.view == .dj) return DJ.aim(ui, s, cargo, x, y);
    if (ui.view == .timeline) return Timeline.aim(ui, s, what, cargo, x, y);
    if (ui.view == .rack) {
        if (carries) return null;
        if (ui.rack_mode != .panels) {
            if (cargo == .part and what != .pick) return null;
            return rack.Rows.aim(ui, s, cargo, x, y);
        }
        const g = rack.gap(ui, s, x, y);
        return .{ .to = .{ .rack = .{ .row = g.row, .before = g.before } }, .at = rack.project(ui, .{ .x = g.x - 1, .y = a.main.y + 4 - ui.scroll_y + @as(i32, g.row) * rack.pitch(ui), .w = 3, .h = rack.height(ui) }) };
    }
    switch (h.action) {
        .fresh, .add_track => if (!carries and what != .module) return .{ .to = .fresh, .at = grid.free(ui, s), .fits = cargo != .part },
        .cell, .launch => |spot| {
            const sort = s.strips.items[spot.strip].sort();
            if (cargo == .clip) {
                const from = if (what == .cell) what.cell.strip else s.trackBy(what.block) orelse return null;
                return .{ .to = .{ .cell = spot }, .at = grid.cellAt(ui, s, spot), .fits = s.at(spot) == null and sort == s.strips.items[from].sort() };
            }
            if (cargo == .file and sort == .audio) return .{ .to = .{ .cell = spot }, .at = grid.cellAt(ui, s, spot) };
        },
        .slot => |q| if (cargo == .effect and !(what == .module and what.module == q.id)) {
            // On the lower half it takes the place behind.
            var room: [Session.longest]u32 = undefined;
            const all = s.chain(q.strip, &room);
            const k = std.mem.findScalar(u32, all, q.id) orelse return null;
            const under = y >= h.at.y + grid.slot / 2;
            return .{ .to = .{ .chain = .{ .strip = q.strip, .before = if (!under) q.id else if (k + 1 < all.len) all[k + 1] else null } }, .at = .{ .x = h.at.x, .y = h.at.y - 1 + (if (under) @as(i32, grid.slot) else 0), .w = h.at.w, .h = 3 } };
        },
        else => {},
    }
    if (cargo == .track) {
        const f = grid.free(ui, s);
        if (f.has(x, y)) return ui.between(s, what.track, .{ .before = Groups.tracks(s) }, .{ .x = f.x - 4, .y = f.y, .w = 3, .h = f.h }, f);
    }
    const i = for (0..s.strips.items.len + 1) |i| {
        if (grid.column(ui, s, i).has(x, y)) break i;
    } else return null;
    if (cargo == .track) {
        if (i == s.strips.items.len) return null;
        const c = grid.column(ui, s, i);
        const to = Groups.gap(s, what.track, i, @as(f32, @floatFromInt(x - c.x)) / @as(f32, @floatFromInt(c.w)));
        return ui.between(s, what.track, to, if (to.before > i) grid.lineBehind(ui, s, to.before - 1) else grid.lineBefore(ui, s, to.before), c);
    }
    if (cargo == .clip) return null;
    return ui.onto(s, cargo, i);
}
/// A file with notes goes to a MIDI track, or to new tracks.
fn aimNotes(ui: *Ui, s: *const Session, h: Hit, x: i32, y: i32) ?Goal {
    const a = ui.areas();
    const here = s.strip().sort() == .midi;
    if (ui.low and a.detail.has(x, y)) return if (ui.tab == .clip and here) .{ .to = if (s.time.front) .{ .lane = .{ .strip = s.open.strip, .tick = ui.timeline.range.from } } else .{ .cell = s.open }, .at = clip.roll(ui, s) } else null;
    if (!a.main.has(x, y)) return null;
    switch (ui.view) {
        .timeline => {
            const goal = Timeline.aim(ui, s, .{ .pick = .{ .file = &.{ .path = "", .name = "" } } }, .paper, x, y) orelse return null;
            return goal;
        },
        .grid => {
            if (h.action == .cell or h.action == .launch) {
                const spot = if (h.action == .cell) h.action.cell else h.action.launch;
                if (s.strips.items[spot.strip].sort() == .midi) return .{ .to = .{ .cell = spot }, .at = grid.cellAt(ui, s, spot), .fits = s.at(spot) == null };
            }
            for (s.strips.items, 0..) |*t, i| if (t.sort() == .midi and grid.column(ui, s, i).has(x, y)) return .{ .to = .{ .chain = .{ .strip = i } }, .at = grid.column(ui, s, i) };
            return .{ .to = .fresh, .at = grid.free(ui, s) };
        },
        .rack, .lab, .dj, .controls => return null,
    }
}
/// A place for a track, by the line that shows it and by the track below the mouse. A
/// folded group shows itself.
pub fn between(_: *Ui, s: *const Session, from: usize, to: Groups.Gap, at: Area, below: Area) Goal {
    const lead: ?usize = for (s.strips.items, 0..) |*x, i| {
        if (to.into != 0 and x.module.id == to.into) break i;
    } else null;
    return .{ .to = .{ .gap = to }, .at = if (lead != null and Groups.folded(s, lead.?)) below else at, .fits = Groups.fits(s, from, to), .ink = if (lead) |i| grid.colorAt(s, i) else null };
}
fn plays(s: *const Session, i: usize) bool {
    return i < s.strips.items.len and s.strips.items[i].sort() == .midi;
}
/// The end of a track, or the place of its instrument.
pub fn onto(ui: *Ui, s: *const Session, cargo: Cargo, i: usize) Goal {
    const fits = switch (cargo) {
        .effect => true,
        .paper => plays(s, i),
        .file => i < s.strips.items.len and s.strips.items[i].sort().plays(),
        .part, .clip, .track, .guest => false,
        else => plays(s, i),
    };
    const at = if (ui.view == .grid) grid.column(ui, s, i) else blk: {
        const d = ui.areas().detail;
        break :blk Area{ .x = d.x + 2, .y = d.y + 28, .w = d.w - 4, .h = d.h - 32 };
    };
    return .{ .to = .{ .chain = .{ .strip = i } }, .at = at, .fits = fits };
}
/// The module that a part of a panel belongs to.
fn moduleOf(action: Action) ?u32 {
    return switch (action) {
        .sample, .hear, .title, .rack_open, .remove, .power, .capture_motion, .gauge => |id| id,
        .knob => |k| k.id,
        .putney_pin => |p| p.id,
        .choice => |c| c.setting.id,
        .loop_loom => |a| a.id,
        .slice_x4 => |a| a.id,
        .voice_count => |p| p.id,
        .stick => |k| k.id,
        .bars => |k| k.id,
        .treads => |k| k.id,
        .pack => |k| k.id,
        .sample_keys => |k| k.id,
        .jack => |j| j.id,
        else => null,
    };
}
fn deliver(ui: *Ui, s: *Session, what: Carried, to: Target) !void {
    if (to == .rack) if (to.rack.strip) |i| {
        ui.select(s, i);
        if (!rack.Rows.expanded(ui, s, i)) rack.Rows.flip(ui, s, i);
    };
    switch (what) {
        .pick => |p| switch (p) {
            .file => |f| if (f.track) |n| try ui.bring(s, f.path, n) else try ui.receive(s, &.{f.path}, to),
            .item => |item| try ui.give(s, item, to),
            .protein => |x| {
                const last = Lab.newest(s);
                try ui.give(s, Lab.itemOf(x.sort, to == .rack), to);
                _ = Lab.dress(ui, s, x, last) catch |err| {
                    const id = Lab.newest(s);
                    if (to == .pad and id > last) {
                        try Session.PadChain.remove(s, to.pad.id, @intCast(to.pad.index), id);
                        s.drop(id);
                        try s.engine.publish(&s.patch);
                    }
                    return err;
                };
            },
            .kept => |k| switch (to) {
                .rack => |r| try Bundles.load(ui, s, k, r.row, r.before),
                .pad => |pad| {
                    try Bundles.loadPad(ui, s, k, pad);
                    ui.padAdded(s, pad);
                },
                else => return error.NeedsRack,
            },
        },
        .bundle => |n| if (to == .rack) Session.Bundle.move(s, n, to.rack.row, to.rack.before),
        .cell => |from| {
            const c = s.at(from) orelse return;
            if (to == .lane) return Timeline.add(ui, s, c, to.lane);
            if (to != .cell) return;
            if (ui.twin) try s.putClip(to.cell, c) else try s.moveClip(from, to.cell);
        },
        // The grid gets a copy of it.
        .block => |id| switch (to) {
            .cell => |spot| if (s.at(spot) == null) {
                const i = s.trackBy(id) orelse return;
                const x = try s.copyOf(Session.Timeline.inside(s, id).?, i);
                defer s.forget(x);
                try s.paste(spot, x);
            },
            .lane => |w| try Timeline.carry(ui, s, id, w),
            else => {},
        },
        .track => |from| if (to == .gap) try ui.place(s, from, to.gap),
        .module => |id| switch (to) {
            .rack => |r| s.moveModule(id, r.row, r.before),
            .pad => |p| {
                try Session.PadChain.attach(s, p.id, @intCast(p.index), id);
                ui.padAdded(s, p);
            },
            .chain => |c| {
                const m = s.patch.find(id) orelse return;
                if (!m.switches()) return;
                try s.moveEffect(id, c.strip, c.before);
                if (s.chainOf(id)) |i| if (i != devices.strip(ui, s)) ui.select(s, i);
                ui.focus = .{ .device = id };
            },
            else => {},
        },
    }
}
/// Puts a track between others. If that is in another group, it is heard through that
/// from now on.
fn place(ui: *Ui, s: *Session, from: usize, to: Groups.Gap) !void {
    const was = s.strips.items[from].leader;
    const i = try Groups.move(s, from, to);
    if (was == to.into) return;
    var names: [2][Label.room + 8]u8 = undefined;
    const it = style.fit(s.title(i, &names[0]), 28);
    ui.status = if (Groups.over(s, i)) |k| style.print(&ui.words, "{s} is in {s} now, and goes through it.", .{ it, style.fit(s.title(k, &names[1]), 28) }) else style.print(&ui.words, "{s} is in no group any more.", .{it});
}
fn padAdded(ui: *Ui, s: *Session, p: Setting) void {
    if (s.patch.find(p.id)) |kit| Canyon.select(ui, kit, p.index);
    ui.drum_rack.editor.page = Session.PadChain.max;
    ui.status = "Processor added to the pad. Open MODULES to inspect its chain.";
}
/// Puts something from the browser where it was let go of.
fn give(ui: *Ui, s: *Session, item: Session.Item, to: Target) !void {
    switch (to) {
        .pad => |p| {
            const kind = if (item == .kind) Module.synthOf(item.kind) else null;
            if (kind) |k| {
                try s.setPad(p.id, @intCast(p.index), k);
                Canyon.select(ui, s.patch.find(p.id).?, p.index);
            } else {
                _ = try Session.PadChain.load(s, p.id, @intCast(p.index), item);
                ui.padAdded(s, p);
            }
        },
        .rack => |r| {
            const m = try s.loose(devices.strip(ui, s), item, r.row);
            if (item == .premade) Session.Bundle.move(s, Session.Bundle.of(s, m.id).?.number, r.row, r.before) else if (item.patch() == null) s.moveModule(m.id, r.row, r.before);
            ui.show(s, m.id);
        },
        .fresh => {
            const role = item.role();
            if (role == .part) return error.NeedsRack;
            const i = try s.addTrack(if (role == .effect) .audio else .midi);
            errdefer s.removeStrip(i) catch {};
            try ui.give(s, item, .{ .chain = .{ .strip = i } });
        },
        .chain => |c| {
            if (item.role() == .part) return error.NeedsRack;
            if (item.role() == .instrument) if (ui.zones.waits) |w| {
                ui.zones.waits = null;
                if (Zones.stripOf(s, w.id) == c.strip) return ui.give(s, item, .{ .layer = w });
            };
            const m = try s.load(c.strip, item, c.before);
            if (c.strip != devices.strip(ui, s)) ui.select(s, c.strip);
            // Drawing brings them back to the last ones.
            ui.slot_tops[c.strip] = Session.longest;
            // The insert strip follows the A path. Show both rows when
            // building the board or editing a pedal on the B send.
            if (!ui.view_locked and (m.kind == .board_split or (m.effect() and s.chainOf(m.id) == null))) {
                ui.visit(s, .rack);
                rack.mode(ui, s, .panels, false);
            }
            ui.show(s, m.id);
        },
        .layer => |w| {
            const m = try s.layer(Zones.stripOf(s, w.id) orelse return error.Gone, w.zone, item);
            ui.zones.waits = null;
            // The next one may follow right away.
            ui.focus = .{ .device = m.id };
        },
        .cell => |spot| try ui.give(s, item, .{ .chain = .{ .strip = spot.strip } }),
        .sampler, .gap, .lane => {},
    }
}
/// A double click puts something on the open track.
pub fn put(ui: *Ui, s: *Session, p: Browser.Pick) !void {
    if (p == .file and p.file.drum_sample and ui.low and ui.tab == .canyon) return Canyon.sample(ui, s, p.file.path);
    const i = devices.strip(ui, s);
    switch (p) {
        .file => |f| if (f.track) |n| try ui.bring(s, f.path, n) else try ui.receive(s, &.{f.path}, if (i < s.strips.items.len and s.strips.items[i].sort().plays()) .{ .chain = .{ .strip = i } } else .fresh),
        .protein => |x| {
            const last = Lab.newest(s);
            try ui.settleShape(s, Lab.itemOf(x.sort, false), x.sort);
            _ = try Lab.dress(ui, s, x, last);
        },
        .kept => |k| {
            ui.visit(s, .rack);
            try Bundles.load(ui, s, k, ui.spare(s), null);
        },
        .item => |item| switch (item.role()) {
            .effect => try ui.give(s, item, .{ .chain = .{ .strip = i } }),
            .device, .instrument => try ui.give(s, item, if (plays(s, i)) .{ .chain = .{ .strip = i } } else .fresh),
            .part => {
                ui.visit(s, .rack);
                try ui.give(s, item, .{ .rack = .{ .row = ui.spare(s) } });
            },
        },
    }
}
/// A Protein goes where it belongs: on the open track, on a new one if that has an
/// instrument already, or into the rack.
pub fn settleShape(ui: *Ui, s: *Session, item: Session.Item, sort: @FieldType(Browser.Shape, "sort")) !void {
    const i = devices.strip(ui, s);
    var room: [Session.longest]u32 = undefined;
    switch (sort) {
        .osc => try ui.give(s, item, if (plays(s, i) and s.instrument(i, &room).len == 0) .{ .chain = .{ .strip = i } } else .fresh),
        .effect => try ui.give(s, item, .{ .chain = .{ .strip = i } }),
        .filter, .control => {
            ui.visit(s, .rack);
            try ui.give(s, item, .{ .rack = .{ .row = ui.spare(s) } });
        },
    }
}
/// The shorter of the two rows in sight, for a new module.
fn spare(ui: *Ui, s: *const Session) u16 {
    if (ui.rack_mode != .panels) rack.mode(ui, s, .panels, true);
    var ends: [Session.rows]i32 = @splat(0);
    rack.place(ui, s);
    for (ui.boxes[0..ui.box_count]) |b| ends[b.row] = b.x + b.w;
    const top: usize = @intCast(std.math.clamp(@divTrunc(ui.scroll_y + @divTrunc(rack.height(ui), 2), rack.pitch(ui)), 0, Session.rows - 2));
    return @intCast(if (ends[top + 1] < ends[top]) top + 1 else top);
}

/// Sounds from the browser or from the Finder. A pad takes any of them, and the
/// pads after it the next. On an audio track they lie one below the other.
pub fn receive(ui: *Ui, s: *Session, paths: []const []const u8, to: Target) !void {
    const io = ui.io orelse return;
    if (papers.isPaper(paths[0])) return papers.open(ui, s, paths, to);
    if (Instruments.isInstrument(paths[0])) return SampleKeys.receive(ui, s, paths[0], to);
    // A folder stands for the sounds in it.
    if (std.fs.path.extension(paths[0]).len == 0 or !Sound.isSound(paths[0])) {
        var arena = std.heap.ArenaAllocator.init(s.engine.alloc);
        defer arena.deinit();
        const all = try soundsIn(io, arena.allocator(), paths[0]);
        if (all.len > 0) return ui.receive(s, all, to);
        if (try SampleKeys.within(io, arena.allocator(), paths[0])) |x| return SampleKeys.receive(ui, s, x, to);
    }
    switch (to) {
        .sampler => |id| if ((s.patch.find(id) orelse return).kind == .sample_keys) {
            _ = try SampleKeys.take(ui, s, id, paths, null);
        } else if (paths.len > 1 and Session.sampler(s.patch.find(id) orelse return) != null) {
            const pack = try Packer.make(io, s.engine.alloc, paths);
            errdefer pack.destroy();
            const m = try s.renew(id);
            Session.setPack(m, pack);
            ui.packs = .{ .id = m.id };
        } else try ui.loadSample(s, id, paths[0]),
        .layer => |w| {
            const i = Zones.stripOf(s, w.id) orelse return error.Gone;
            const x = try Sound.read(io, s.engine.alloc, paths[0]);
            errdefer x.own.destroy();
            ui.settle(try s.layer(i, w.zone, .{ .kind = .wolf16 }), x);
        },
        .pad => |p| for (paths, p.index..) |path, i| {
            if (i == Drum.pads) break;
            try ui.fillPad(s, p.id, @intCast(i), path);
        },
        .cell => |spot| {
            if (s.strips.items[spot.strip].sort() != .audio) return error.NeedsAudio;
            for (paths, spot.scene..) |path, scene| {
                if (scene == Session.scenes) return error.TooManyClips;
                const c = try s.bring(try Sound.open(s.engine.alloc, path));
                pins.greeting(ui, &c.body.sound);
                s.lay(.{ .strip = spot.strip, .scene = scene }, c);
            }
            s.show(spot);
            ui.master = false;
            ui.focus = .clip;
            ui.tab = .clip;
        },
        // One behind the other, for that is how the timeline goes.
        .lane => |w| {
            if (w.strip) |i| if (s.strips.items[i].sort() != .audio) return error.NeedsAudio;
            var all: [Session.scenes]*Session.Slot = undefined;
            var n: usize = 0;
            defer for (all[0..n]) |c| s.discard(c);
            for (paths[0..@min(paths.len, all.len)]) |path| {
                all[n] = try s.bring(try Sound.open(s.engine.alloc, path));
                pins.greeting(ui, &all[n].body.sound);
                n += 1;
            }
            try Timeline.receive(ui, s, all[0..n], w);
        },
        .chain => |c| {
            if (c.strip >= s.strips.items.len) return error.NoClips;
            switch (s.strips.items[c.strip].sort()) {
                .back => return error.NoClips,
                .group => return error.NoGroupClips,
                .audio => {
                    if (s.time.front) return ui.receive(s, paths, .{ .lane = .{ .strip = c.strip, .tick = ui.timeline.range.from } });
                    const clips = &s.strips.items[c.strip].clips;
                    const from = if (c.strip == s.open.strip) s.open.scene else 0;
                    const scene = for (0..Session.scenes) |k| {
                        if (clips[(from + k) % Session.scenes] == null) break (from + k) % Session.scenes;
                    } else return error.TooManyClips;
                    try ui.receive(s, paths, .{ .cell = .{ .strip = c.strip, .scene = scene } });
                },
                .midi => {
                    if (paths.len > 1) {
                        const pack = try Packer.make(io, s.engine.alloc, paths);
                        errdefer pack.destroy();
                        const m = try s.load(c.strip, .{ .kind = .wolf16 }, null);
                        Session.setPack(m, pack);
                        ui.packs = .{ .id = m.id };
                        if (c.strip != devices.strip(ui, s)) ui.select(s, c.strip);
                        return ui.show(s, m.id);
                    }
                    const x = try Sound.read(io, s.engine.alloc, paths[0]);
                    errdefer x.own.destroy();
                    const m = try s.load(c.strip, .{ .kind = .wolf16 }, null);
                    ui.settle(m, x);
                    if (c.strip != devices.strip(ui, s)) ui.select(s, c.strip);
                    ui.show(s, m.id);
                },
            }
        },
        .fresh => {
            if (s.time.front) return ui.receive(s, paths, .{ .lane = .{ .strip = null, .tick = ui.timeline.range.from } });
            const i = try s.addTrack(.audio);
            errdefer s.removeStrip(i) catch {};
            try ui.receive(s, paths, .{ .cell = .{ .strip = i, .scene = s.open.scene } });
        },
        .rack => |r| {
            const x = try Sound.read(io, s.engine.alloc, paths[0]);
            errdefer x.own.destroy();
            const m = try s.loose(devices.strip(ui, s), .{ .kind = .wolf16 }, r.row);
            s.moveModule(m.id, r.row, r.before);
            ui.settle(m, x);
            ui.show(s, m.id);
        },
        .gap => {},
    }
}
fn sliceClip(ui: *Ui, s: *Session, way: ?Slicer.Way) void {
    const c = s.sound() orelse return ui.say(error.NoSoundToSlice);
    const w = way orelse {
        ui.slicing = if (ui.slicing == c.id) 0 else c.id;
        if (ui.slicing != 0) ui.status = "Where does each piece begin? Each gets a pad of a drum rack on a new track.";
        return;
    };
    ui.slicing = 0;
    if (s.looking) return ui.say(error.EarlierVersion);
    const x = Slicer.cut(s, c.id, w) catch |e| return ui.say(e);
    ui.status = style.print(&ui.timeline.words, "{d} pieces on the track Slices, right behind this one. Mute this track to hear them alone.", .{x.count});
    ui.mark(s);
}
/// The sounds that lie in a folder, by their names.
fn soundsIn(io: std.Io, a: std.mem.Allocator, folder: []const u8) ![]const []const u8 {
    var dir = std.Io.Dir.cwd().openDir(io, folder, .{ .iterate = true }) catch return &.{};
    defer dir.close(io);
    var all: std.ArrayList([]const u8) = .empty;
    var each = dir.iterate();
    while (each.next(io) catch null) |x| {
        if (x.kind == .directory or x.name[0] == '.' or !Sound.isSound(x.name) or all.items.len == 1000) continue;
        try all.append(a, try std.fs.path.join(a, &.{ folder, x.name }));
    }
    std.mem.sort([]const u8, all.items, {}, struct {
        fn less(_: void, p: []const u8, q: []const u8) bool {
            return std.ascii.orderIgnoreCase(p, q) == .lt;
        }
    }.less);
    return all.items;
}
fn settle(ui: *Ui, m: *Module, x: Sound.Loaded) void {
    Session.setSample(m, x.own);
    // A file that knows where it goes round does so, but for a pad, which is only hit.
    if (x.own.loop != null and m.parent == 0) std.debug.assert(m.setNamed("LOOP", 1) and m.setNamed("L FROM", 0) and m.setNamed("L TO", 1000));
    if (x.cut) ui.status = "This file is too long. Its beginning was loaded.";
}
/// Loads a sound file into a sampler. It becomes a new one, so that the old one
/// can come back.
pub fn loadSample(ui: *Ui, s: *Session, id: u32, path: []const u8) !void {
    const m = s.patch.find(id) orelse return;
    if (m.kind == .slice_x4) return SliceX4.load(ui, s, id, path);
    if (Session.convolver(m) != null) return ui.loadSpace(s, id, path);
    if (Session.takesSound(m)) return ui.loadWave(s, id, path);
    if (Session.sampler(m) == null) return;
    const x = try Sound.read(ui.io orelse return, s.engine.alloc, path);
    errdefer x.own.destroy();
    ui.settle(try s.renew(id), x);
}
/// The same for the response of a convolution reverb.
fn loadSpace(ui: *Ui, s: *Session, id: u32, path: []const u8) !void {
    const Fossil = @import("fx").Fossil;
    // One frame more than fits tells whether there is more.
    const sound = try Sound.begin(s.engine.alloc, path, Fossil.seconds + 0.01);
    defer sound.release();
    const rate: u32 = @intFromFloat(@round(sound.rate));
    const x = try Fossil.Impulse.init(s.engine.alloc, std.fs.path.stem(path), rate, sound.frames);
    errdefer x.destroy();
    const next = try s.renew(id);
    Session.convolver(next).?.load(x);
    std.debug.assert(next.setNamed("SPACE", Fossil.own));
    if (sound.frames.len > @as(usize, rate) * 6) ui.status = "This file is too long. Its first six seconds were loaded.";
}
/// A sound for an oscillator: the Wavetable osc cuts it into cycles, and the
/// Granular osc takes grains of it.
fn loadWave(ui: *Ui, s: *Session, id: u32, path: []const u8) !void {
    const synth = @import("synth");
    const alloc = s.engine.alloc;
    const most = synth.Clip.seconds;
    const sound = try Sound.begin(alloc, path, most + 0.01);
    defer sound.release();
    const rate: u32 = @intFromFloat(@round(sound.rate));
    const mono = try alloc.alloc(f32, sound.frames.len);
    defer alloc.free(mono);
    for (mono, sound.frames) |*to, x| to.* = (x[0] + x[1]) * 0.5;
    const called = std.fs.path.stem(path);
    const wavetable = s.patch.find(id).?.kind == .wavetable;
    if (wavetable) {
        const own = try synth.Table.init(alloc, called, sound.rate, mono);
        errdefer own.destroy();
        Session.setTable(try s.renew(id), own);
    } else {
        const own = try synth.Clip.init(alloc, called, rate, mono);
        errdefer own.destroy();
        try Session.setClip(try s.renew(id), own);
    }
    if (@as(f64, @floatFromInt(sound.frames.len)) > @as(f64, @floatFromInt(rate)) * most) ui.status = "This file is too long. Its first twenty seconds were loaded.";
}
fn fillPad(ui: *Ui, s: *Session, id: u32, pad: u8, path: []const u8) !void {
    // Nothing on the pad changes if the file is no sound.
    const x = try Sound.read(ui.io orelse return, s.engine.alloc, path);
    errdefer x.own.destroy();
    const old = s.patch.onPad(id, pad);
    if (old != null and Session.sampler(old.?) != null) _ = try s.renew(old.?.id) else try s.setPad(id, pad, .wolf16);
    ui.settle(s.patch.onPad(id, pad).?, x);
    s.patch.find(id).?.chosen = pad;
}
/// The one after `now` in a short list, from the last one back to the first.
fn stepOn(list: []const u8, now: u8) u8 {
    for (list, 0..) |x, i| if (x == now) return list[(i + 1) % list.len];
    return list[0];
}
/// Called again and again. True if there is something new to see.
pub fn tick(ui: *Ui, s: *Session) bool {
    // What was played waits while the mouse holds notes or a curve.
    var changed = ui.drag != .notes and ui.drag != .canyon and ui.drag != .curve and !ui.control.holds() and s.collect();
    // Not held back by the mouse: what comes next is due at its bar.
    if (s.follow()) changed = true;
    if (ui.poly_hover.tick()) changed = true;
    if (Players.tick(ui)) changed = true;
    if (Ports.synqTick(ui, s)) changed = true;
    if (Tunings.tick(ui, s)) changed = true;
    if (s.scribe.belated) {
        s.scribe.belated = false;
        s.history.amend(s) catch |e| ui.say(e);
    }
    if (s.scribe.brimful) {
        s.scribe.brimful = false;
        ui.status = "This clip is full. It took no more of what was played.";
    }
    if (s.scribe.began) |w| {
        s.scribe.began = null;
        wheels.reveal(ui, s, w);
    }
    if (ui.write(s)) changed = true;
    if (Nearby.hear(ui, s)) changed = true;
    if (ui.near) |n| if (n.tick()) {
        changed = true;
    };
    if (ui.midi) |m| {
        if (m.stale.load(.acquire)) m.scan();
        m.chart(s.time.tempos.items);
        if (m.news) {
            m.names(&s.ports);
            m.outs(&s.goals);
            s.arm();
            changed = true;
        }
        if (Discovery.tick(ui, m)) changed = true;
        if (Map.hear(ui, s)) changed = true;
        if (m.claim(Session.Pigeons.tend(s))) changed = true;
        if (CourierPanel.tend(s, m)) changed = true;
        if (Ports.tick(ui, m)) changed = true;
        if (Maker.tick(ui, s, m)) changed = true;
        Map.tick(ui, s, m);
    }
    if (Mix.tick(ui, s)) changed = true;
    if (Reins.tick(ui, s)) changed = true;
    if (Retrace.tick(ui, s)) changed = true;
    if (Wires.tick(ui, s)) changed = true;
    if (ui.input) |x| {
        const old = x.text();
        if (ui.console_input != null and (x.away or x.wish == 0 or x.wish != ui.console_input)) ui.console_input = null;
        if (x.tick(s.listens() or ui.console_input != null or (ui.interface != null and ui.interface.?.cv.receiving))) {
            changed = true;
            // A hint stays if there is nothing to say.
            if (x.text().len > 0 or ui.status.ptr == old.ptr) ui.status = x.text();
        }
        s.inputs = x.channels();
    }
    if (ui.browser.plugins.tick()) changed = true;
    if (Browser.tick(ui, s)) changed = true;
    if (Preferences.tick(ui)) changed = true;
    if (Exports.tick(ui, s)) changed = true;
    if (Streams.tick(ui, s)) changed = true;
    if (Versus.tick(ui, s)) changed = true;
    if (Birds.tick(ui, s)) changed = true;
    if (Ice.tick(ui, s)) changed = true;
    if (Past.tick(ui, s)) changed = true;
    if (Timeline.pulse(ui, s)) changed = true;
    if (Lab.tick(ui, s)) changed = true;
    if (DJ.tick(ui, s)) changed = true;
    ui.trial.tick(s);
    if (Chords.tick(ui, s)) changed = true;
    if (Recorder.follow(s)) {
        changed = true;
        ui.mark(s);
        ui.versions.hurry();
    }
    if (ui.slice_x4) |id| {
        if (s.patch.find(id)) |m| {
            if (m.kind == .slice_x4) {
                const playing = s.engine.playing.load(.monotonic) or m.state.slice_x4.display.playing.load(.acquire) < 64;
                if (playing or ui.slice_x4_live) changed = true;
                ui.slice_x4_live = playing;
            } else ui.slice_x4 = null;
        } else ui.slice_x4 = null;
    }
    if (ui.poly_editor) |id| {
        if (s.patch.find(id)) |m| {
            if (m.state == .poly_keys) {
                const held = m.state.poly_keys.display.load(.monotonic);
                if (held != ui.poly_display) changed = true;
                ui.poly_display = held;
                const upper = m.state.poly_keys.upper.load(.monotonic);
                if (upper != ui.poly_upper) changed = true;
                ui.poly_upper = upper;
            } else if (!PolyVintage.supports(m.kind)) ui.poly_editor = null;
        } else ui.poly_editor = null;
    }
    if (ui.ion_p8) |id| {
        if (s.patch.find(id)) |m| {
            if (m.kind == .ion_p8) {
                const playing = m.state.ion_p8.display.count.load(.monotonic) != 0;
                if (playing or ui.ion_p8_live) changed = true;
                ui.ion_p8_live = playing;
            } else ui.ion_p8 = null;
        } else ui.ion_p8 = null;
    }
    if (SampleKeys.tick(ui, s)) changed = true;
    if (ui.wave16) |id| {
        if (s.patch.find(id)) |m| {
            if (m.kind == .wave16) {
                const playing = m.state.wave16.display.count.load(.monotonic) != 0;
                if (playing or ui.wave16_live) changed = true;
                ui.wave16_live = playing;
            } else ui.wave16 = null;
        } else ui.wave16 = null;
    }
    if (s.recorder.trouble != null) {
        s.recorder.trouble = null;
        ui.status = "The disk took no more of the recording. It is only here until the project is closed.";
    }
    return changed;
}
/// What is turned goes on into the clips. Controls of devices are let go of when
/// they rest, right before the history keeps what they did.
fn write(ui: *Ui, s: *Session) bool {
    const wrote = s.hands.writing();
    const rested = Hands.loosen(s, Midi.now() -| @as(u64, @intFromFloat(0.45 * Midi.second())));
    const more = Hands.follow(s);
    if (wrote and !s.hands.writing() and ui.drag == .none) ui.mark(s);
    return rested or more or wrote;
}
/// Files from the Finder.
pub fn drop(ui: *Ui, s: *Session, x: i32, y: i32, paths: []const []const u8) void {
    ui.status = "";
    if (Dresser.accepts(paths[0])) return Dresser.import(ui, s, paths[0]);
    if (ui.preferences.current) |page| {
        if (page.kind()) |k| Preferences.choose(ui, s, k, paths);
        return;
    }
    if (ui.slice_x4) |id| {
        SliceX4.load(ui, s, id, paths[0]) catch |e| SliceX4.failed(ui, e);
        return;
    }
    if (SampleKeys.current(ui, s)) |m| return SampleKeys.drop(ui, s, m, x, y, paths);
    if (ui.wave16) |id| {
        Wave16.load(ui, s, .{ .id = id, .lane = @intFromBool(x >= @divTrunc(ui.screen.w, 2)) }, paths[0]) catch |e| {
            ui.say(e);
            ui.status = "Use a WAV with complete 2048-sample cycles";
        };
        return;
    }
    if (ui.versus.open and ui.low and ui.tab == .mix and ui.areas().detail.has(x, y)) return Versus.take(ui, s, paths[0]);
    // What would take them lies hidden below, and nobody would see where they went.
    if (ui.set_list.on or ui.stage.on) {
        ui.status = "Leave the stage to edit the song.";
        return;
    }
    if (ui.view == .dj and ui.areas().main.has(x, y)) {
        DJ.import(ui, s, x, y, paths);
        return ui.mark(s);
    }
    if (std.mem.endsWith(u8, paths[0], @import("widget.zig").extension)) {
        ui.say(@import("ui/widget.zig").drop(ui, s, paths[0], x, y));
        return;
    }
    if (Module.Plugin.Format.of(paths[0]) == .pd) {
        ui.say(ui.dropPatch(s, x, y, paths[0]));
        return ui.mark(s);
    }
    // Only its kind counts.
    const some = Browser.Pick{ .file = &.{ .path = paths[0], .name = "" } };
    const notes_ = papers.isPaper(paths[0]);
    if (ui.aim(s, .{ .pick = some }, x, y)) |goal| ui.say(ui.receive(s, paths, goal.to)) else {
        ui.status = if (notes_) "Drop notes on a MIDI track, or beside the tracks for new ones." else "Drop sounds on a track, on a pad or on a sampler.";
    }
    ui.mark(s);
}
/// A patch for Pd is a device like any other.
fn dropPatch(ui: *Ui, s: *Session, x: i32, y: i32, path: []const u8) !void {
    const alloc = s.engine.alloc;
    const all = Module.Plugin.look(alloc, path) catch |e| {
        if (e == error.OutOfMemory) return e;
        ui.status = "This patch could not be read.";
        return;
    };
    defer alloc.free(all);
    if (all.len == 0) {
        ui.status = "This is a part of another patch, or it has neither sound nor notes.";
        return;
    }
    const what = Carried{ .pick = .{ .item = .{ .plugin = &all[0] } } };
    const goal = ui.aim(s, what, x, y) orelse {
        ui.status = "Drop a patch on a track, between devices or beside the tracks.";
        return;
    };
    try ui.deliver(s, what, goal.to);
}
/// Sounds that are gone are where somebody points now: a folder is searched for all of
/// them, and a file is the one with this number, or the only one.
pub fn findSounds(ui: *Ui, s: *Session, io: std.Io, spot: []const u8, folder: bool, which: u64) !void {
    var arena = std.heap.ArenaAllocator.init(s.engine.alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const gone = try Lost.missing(a, s);
    if (gone.len == 0) {
        ui.status = "No sound of this song is missing.";
        return;
    }
    const found: Lost.Found = if (folder) try Lost.search(io, a, spot, gone) else found: {
        const from = try Lost.which(gone, spot, which);
        break :found try Lost.beside(a, from, spot, gone);
    };
    var left = gone.len;
    if (found.moved.len > 0) {
        left = try Lost.point(s.engine.alloc, &ui.versions, s, found.moved);
        ui.renew(s);
    }
    const back = gone.len -| left;
    var buf: [60]u8 = undefined;
    const rest = if (left == 0) "" else style.print(&buf, " {d} {s} still missing.", .{ left, if (left == 1) "is" else "are" });
    ui.status = if (back == 0 and found.doubtful == 0)
        style.print(&ui.words, "{s} there.", .{if (gone.len == 1) "The missing sound is not" else "None of the missing sounds are"})
    else
        style.print(&ui.words, "{d} {s} back.{s}{s}", .{ back, if (back == 1) "sound is" else "sounds are", rest, if (found.doubtful > 0) " Some matches need a narrower folder or an explicit file in the clip." else "" });
}
/// Writes the open clip or the timeline into a file with notes.
pub fn saveNotes(ui: *Ui, s: *Session, form: papers.Form) void {
    if (ui.exports.folder.len == 0) ui.wants = .exports;
    ui.say(papers.save(ui, s, form));
}
/// Plays a file from the browser.
fn listen(ui: *Ui, s: *Session, path: []const u8) void {
    if (papers.isPaper(path)) {
        ui.status = "Notes. Drag them onto a MIDI track, or beside the tracks for new ones.";
        return;
    }
    if (Instruments.isInstrument(path)) {
        ui.status = "An instrument with many sounds. Drag it onto a MIDI track, or beside the tracks.";
        return;
    }
    if (!ui.browser.hear) return;
    s.engine.preview.give(Sound.begin(s.engine.alloc, path, 30) catch |e| return ui.say(e));
}
/// Something new where the mark is, or in the open place.
fn begin(ui: *Ui, s: *Session) void {
    if (s.time.front) Timeline.new(ui, s) else ui.fill(s, s.open);
}
/// An empty place gets what its track plays.
fn fill(ui: *Ui, s: *Session, spot: Session.Spot) void {
    switch (s.strips.items[spot.strip].sort()) {
        .audio => ui.wants = .{ .sound = spot },
        else => {
            s.newClip(spot) catch |e| return ui.say(e);
            if (ui.tab == .canyon and notes.kitOf(s) != null) s.pickLane(Track.drum_lane) else if (!ui.view_locked) {
                ui.tab = .clip;
            }
        },
    }
}
fn addTrack(ui: *Ui, s: *Session, kind: Session.Kind) void {
    const i = s.addTrack(kind) catch |e| return ui.say(e);
    ui.select(s, i);
    if (ui.workspace.mode == .clip and !ui.view_locked and (kind == .midi or kind == .audio)) {
        ui.tab = .clip;
        ui.focus = .clip;
        return;
    }
    ui.focus = .track;
    if (!ui.view_locked) ui.tab = .devices;
}
/// Takes tracks away, one bit for each, and with a group all that are in it.
fn removeTracks(ui: *Ui, s: *Session, which: Session.Bits) !void {
    const n = s.strips.items.len;
    var all = which & Session.bit(n) - 1;
    for (0..n) |i| if (all & Session.bit(i) != 0 and s.strips.items[i].group) {
        all |= Session.bit(Groups.end(s, i)) - Session.bit(i);
    };
    for (s.strips.items, 0..) |*x, i| {
        if (all & Session.bit(i) == 0 and x.sort().plays() and x.under == 0) break;
    } else return error.LastTrack;
    var i = n;
    while (i > 0) {
        i -= 1;
        if (all & Session.bit(i) != 0) try s.removeStrip(i);
    }
    ui.master = false;
    grid.scroll(ui, s, 0, 0);
}
/// Another one like each of the chosen tracks. A group brings its own along.
fn copyTracks(ui: *Ui, s: *Session) !void {
    const all = ui.picked(s);
    if (all == 0) return error.NoCopy;
    var ids: [Session.max_strips]u32 = undefined;
    var n: usize = 0;
    var more: usize = 0;
    for (s.strips.items, 0..) |*x, i| if (all & Session.bit(i) != 0) {
        if (Groups.over(s, i)) |k| if (s.strips.items[k].group and all & Session.bit(k) != 0) continue;
        ids[n] = x.module.id;
        n += 1;
        more += if (x.group) Groups.end(s, i) - i else 1;
    };
    if (s.strips.items.len + more > Session.max_strips) return error.TooManyTracks;
    var first: ?u32 = null;
    for (ids[0..n]) |id| {
        const i = for (s.strips.items, 0..) |*x, i| {
            if (x.module.id == id) break i;
        } else unreachable;
        try Project.copyTrack(s.engine.alloc, s, i);
        if (first == null and s.strip().leader == 0) first = s.strip().module.id;
    }
    // Those that are new are chosen now, if they stand side by side.
    if (first) |id| if (s.strip().leader == 0) {
        ui.reach = .{ .from = s.strip().module.id, .to = id };
    };
}
pub fn navigationBlocked(ui: *Ui) bool {
    if (ui.view_locked) ui.status = "View locked. Click LOCKED in the header to change views.";
    return ui.view_locked;
}
pub fn expandedClip(ui: *const Ui) bool {
    return ui.workspace.pane == .maximum and (ui.view == .grid or ui.view == .timeline) and ui.low and !ui.side and !ui.map.on and ui.bay.of == null;
}
pub fn sizePane(ui: *Ui, s: *Session, p: Workspace.Pane) void {
    const w = &ui.workspace;
    if (p == .maximum and (ui.view == .grid or ui.view == .timeline)) {
        w.restore_browser = w.restore_browser or ui.side;
        ui.side = false;
    } else if (w.restore_browser) {
        ui.side = true;
        w.restore_browser = false;
    }
    w.pane = p;
    if (ui.view == .grid and !ui.expandedClip()) grid.reveal(ui, s);
}
/// Individual pages always return to the normal Studio layout.
pub fn visit(ui: *Ui, s: *Session, to: View) void {
    Workspace.change(ui, s, if (to == .dj) .dj else if (to == .controls) .controls else .studio, to);
}

pub fn wheel(ui: *Ui, s: *Session, x: i32, y: i32, dx: i32, dy: i32) void {
    if (ui.preferences.current != null) return Preferences.wheel(ui, x, y, dx, dy);
    if (ui.set_list.on) return Show.wheel(ui, s, dy);
    if (ui.stage.on) return Stage.wheel(ui, s, dy);
    if (ui.finder.on) return Finder.wheel(ui, dy);
    if (Board.covers(ui, s, x, y)) return;
    if (ui.expandedClip() and ui.areas().main.has(x, y)) return;
    if (ui.drum_rack.editor.wheel(ui, s, x, y, dx, dy)) return;
    if (@abs(dy) > @abs(dx) and Canyon.wheelAt(ui, s, x, y, dy)) return;
    const a = ui.areas();
    // Drawing brings back what went too far.
    if (a.side.has(x, y) and Cables.active(ui)) return Cables.scroll(ui, dy);
    if (a.side.has(x, y)) (if (ui.map.on) &ui.map.under else if (ui.bay.of != null) &ui.bay.top else if (Lab.shelves(ui, s)) &ui.lab.top else &ui.browser.top).* += dy else if (a.main.has(x, y)) {
        switch (ui.view) {
            .controls => {},
            .rack => rack.pan(ui, s, dx, dy),
            .grid => grid.wheel(ui, s, x, y, dx, dy),
            .timeline => Timeline.wheel(ui, s, x, dx, dy),
            .dj => ui.dj.top = std.math.clamp(ui.dj.top + std.math.clamp(dy, -20, 20), 0, 100000),
            .lab => Lab.wheel(ui, s, x, y, dx, dy),
        }
    } else if (a.detail.has(x, y)) {
        if (Favorites.visible(ui, s)) {
            const top = clip.under(ui, s);
            const docked = Favorites.dockedHeight(ui, s, top);
            if (docked == 0 or y < top + docked) return;
        }
        switch (ui.tab) {
            .clip => if (ui.tracker.on) Tracker.wheel(ui, s, dx, dy) else if (ui.score.on and s.slot() != null) Score.wheel(ui, dx, dy) else if (!Automation.scrolls(ui, s, x, dy)) clip.wheel(ui, s, dx, dy),
            .chrono => if (ui.row.view.lens != .steps) ui.row.view.wheel(s, dx, dy) else if (ui.players.open) ui.players.wheel(dy) else Chrono.wheel(ui, s, dy),
            .canyon => Canyon.wheel(ui, s, dy),
            .chords => Chords.wheel(ui, s, y, dx, dy),
            .tuning => Tunings.wheel(ui, dx, dy),
            .lyrics => Verse.wheel(ui, x, dx, dy),
            .devices => devices.scroll(ui, s, if (@abs(dx) > @abs(dy)) dx else dy),
            .midi => if (ui.discovery.open) Discovery.scroll(ui, dy) else if (ui.maker.open) Maker.scroll(ui, x, dy) else if (ui.nearby.open) Nearby.scroll(ui, dy) else {
                ui.ports.under += dy;
            },
            .mix => {},
            .audio => Wires.wheel(ui, dx, dy),
            .bounce => ui.exports.under += dy,
            .versions => Past.scroll(ui, x, dy),
        }
    }
    // What the mouse holds comes along.
    switch (ui.drag) {
        .notes => |g| notes.move(ui, s, g.to_x, g.to_y),
        .row_notes => |g| Row.View.move(ui, s, g.to_x, g.to_y),
        .score => |g| Score.move(ui, s, g.to_x, g.to_y),
        .curve => |g| editor.move(ui, s, g.to_x, g.to_y),
        .takes => |g| takes.move(ui, s, g.to_x, g.to_y),
        .timeline => |g| if (g.how != .scroll and g.how != .tall) Timeline.move(ui, s, g.to_x, g.to_y),
        else => {},
    }
}
/// Two fingers that move apart, or the wheel with the Command key.
pub fn zoom(ui: *Ui, s: *const Session, x: i32, y: i32, by: f64) void {
    if (ui.preferences.current != null or ui.finder.on) return;
    const a = ui.areas();
    if (a.detail.has(x, y) and ui.tab == .clip and !ui.tracker.on) (if (ui.score.on and s.slot() != null) Score.zoomAt(ui, s, x, by) else clip.zoom(ui, s, x, by));
    if (a.detail.has(x, y) and ui.row.view.open(ui, s)) Row.View.zoom(ui, x, y, by);
    if (a.main.has(x, y) and ui.view == .rack) rack.zoomAt(ui, s, x, y, ui.rack_factor * by);
    if (a.main.has(x, y) and ui.view == .timeline) Timeline.pinch(ui, s, x, by);
}

/// The tempo is typed as a number.
pub fn typeTempo(ui: *Ui, s: *Session, n: usize) void {
    var buf: [16]u8 = undefined;
    ui.typing = .{ .tempo = n };
    ui.text = .from(tempoName(Session.Timeline.tempoOf(s, n), &buf));
}
/// Without zeros that say nothing.
pub fn tempoName(bpm: f64, buf: *[16]u8) []const u8 {
    return std.mem.trimEnd(u8, std.mem.trimEnd(u8, style.print(buf, "{d:.2}", .{bpm}), "0"), ".");
}
/// Ends typing. What was typed counts, unless somebody thought better of it.
pub fn finish(ui: *Ui, s: *Session, keep: bool) void {
    const was = ui.typing;
    ui.typing = .none;
    if (!keep) return;
    switch (was) {
        .none, .search, .bay => {},
        .board => |edit| Board.finish(ui, s, edit),
        .dj_search, .dj_tags => DJ.finish(ui, was == .dj_tags),
        .track => |i| if (i < s.strips.items.len) {
            s.strips.items[i].name = ui.text;
        },
        .clip => |id| if (s.benchBy(id)) |c| {
            c.name = ui.text;
            s.changed(id);
        },
        .mark => |i| if (i < s.time.marks.items.len) {
            s.time.marks.items[i].name = ui.text;
        },
        .tempo, .synq_tempo => {
            var buf = ui.text;
            std.mem.replaceScalar(u8, buf.bytes[0..buf.len], ',', '.');
            const bpm = std.fmt.parseFloat(f64, std.mem.trim(u8, buf.text(), " ")) catch std.math.nan(f64);
            if (bpm >= slowest and bpm <= fastest) {
                if (was == .synq_tempo) {
                    if (s.engine.synq.on()) Session.Timeline.performTempo(s, 0, bpm);
                } else Session.Timeline.setTempo(s, was.tempo, bpm);
            } else ui.status = style.print(&ui.timeline.words, "A tempo is a number from {d} to {d}, such as 120 or 98.5.", .{ slowest, fastest });
        },
        .bounce => s.bounce.name = ui.text,
        .preset => ui.presets.name = ui.text,
        .pro_sound => ui.preferences.pro.library.name = ui.text,
        .synth_sound => ui.preferences.synth.library.name = ui.text,
        .patch_name => ui.preferences.synth.analog.library.name = ui.text,
        .patch_note => |i| {
            const a = &ui.preferences.synth.analog;
            if (!std.mem.eql(u8, a.sheet().cables[i].text(), ui.text.text())) a.dirty[@backingInt(a.model)] = true;
            a.sheet().cables[i] = ui.text;
        },
        .skin => |f| Dresser.typed(ui, s, f),
        .courier => |e| CourierPanel.finish(ui, s, e),
        .draft => ui.past.draft = ui.text,
        .version => if (ui.versions.chosen()) |e| ui.say(ui.versions.rename(e, ui.text)),
        .chord => {
            const text_ = ui.text;
            Chords.typed(ui, s, text_.text());
        },
        .code => _ = Lab.flush(ui, s),
        // The song has all of it already.
        .verse => {},
        .sung => Verse.typed(ui, s, null),
        .field => Lab.finish(ui, s),
        .surface => Maker.finish(ui, s),
        .set_entry => |edit| Show.finish(ui, s, edit),
        .bundle => |n| Session.Bundle.rename(s, n, ui.text),
        .pair => |id| Nearby.typed(ui, s, id),
    }
}
/// A key while something is typed. The others wait.
fn letter(ui: *Ui, s: *Session, ch: u16, text: []const u8) void {
    if (ui.typing == .sung and Verse.syllable(ui, s, ch)) return;
    switch (ch) {
        '\r', '\t', 3 => {
            const keeps = ui.typing == .draft and ch != '\t';
            ui.finish(s, true);
            return if (keeps) Past.act(ui, s, .keep);
        },
        0x1b => {
            if (ui.typing == .search) ui.browser.search_len = 0;
            if (ui.typing == .bay) ui.bay.words = .{};
            return ui.finish(s, false);
        },
        else => {},
    }
    if (ui.typing == .search) {
        const b = &ui.browser;
        if (ch == 0x7f) {
            // A whole letter, also where it is more than one byte.
            b.search_len -|= 1;
            while (b.search_len > 0 and b.search[b.search_len] & 0xc0 == 0x80) b.search_len -= 1;
        } else if (ch < 0xf700 and text.len > 0 and text[0] >= ' ' and text[0] != 0x7f and b.search_len + text.len <= b.search.len and std.unicode.utf8ValidateSlice(text)) {
            @memcpy(b.search[b.search_len..][0..text.len], text);
            b.search_len += text.len;
        }
        return ui.say(Browser.look(ui, s));
    }
    if (ui.typing == .surface) return Maker.letter(ui, ch, text);
    if (ui.typing == .board and ui.typing.board.replace and (ch == 0x7f or (ch < 0xf700 and text.len > 0))) {
        ui.typing.board.replace = false;
        ui.text = .{};
    }
    if (ui.typing == .courier and ui.typing.courier.replace and (ch == 0x7f or (ch < 0xf700 and text.len > 0))) {
        ui.typing.courier.replace = false;
        ui.text = .{};
    }
    if (ui.typing == .set_entry and ui.typing.set_entry.replace and (ch == 0x7f or (ch < 0xf700 and text.len > 0))) {
        ui.typing.set_entry.replace = false;
        ui.text = .{};
    }
    const to = if (ui.typing == .bay) &ui.bay.words else &ui.text;
    if (ch == 0x7f) {
        to.shorten();
    } else if (ch < 0xf700) to.append(text);
}
pub fn key(ui: *Ui, s: *Session, ch: u16, mods: Mods) bool {
    ui.status = "";
    defer ui.mark(s);
    if (KnobKeys.key(ui, s, ch, mods)) return true;
    if (ui.slice_x4 != null and ui.preferences.current == null) {
        if (ch == 27) SliceX4.close(ui, s) else if (ch == ' ') ui.playOrStop(s) else return false;
        return true;
    }
    if (ui.spectral != null and ui.preferences.current == null) {
        if (ch == 27) Spectral.close(ui, s) else if (ch == ' ') ui.playOrStop(s) else return false;
        return true;
    }
    if (ui.poly_editor != null and ui.preferences.current == null) {
        if (ch == 27) {
            PolyVintage.close(ui, s);
            return true;
        }
        if (ch == ' ') {
            ui.playOrStop(s);
            return true;
        }
        return ui.keys.on and ui.play(s, ch);
    }
    if (ui.ion_p8 != null and ui.preferences.current == null) {
        if (ch == 27) {
            IonP8.close(ui, s);
            return true;
        }
        if (ch == ' ') {
            ui.playOrStop(s);
            return true;
        }
        return ui.keys.on and ui.play(s, ch);
    }
    if (ui.sampler.open != null and ui.preferences.current == null) {
        if (ch == 27) {
            SampleKeys.close(ui, s);
            return true;
        }
        if (ch == ' ') {
            ui.playOrStop(s);
            return true;
        }
        return ui.keys.on and ui.play(s, ch);
    }
    if (ui.wave16 != null and ui.preferences.current == null) {
        if (ch == 27) {
            Wave16.close(ui, s);
            return true;
        }
        if (ch == ' ') {
            ui.playOrStop(s);
            return true;
        }
        return ui.keys.on and ui.play(s, ch);
    }
    if (ch == 27 and ui.typing == .none and Discovery.visible(ui)) {
        Discovery.press(ui, s, .close);
        return true;
    }
    if (ch == 27 and ui.typing == .none and !ui.map.on and Nearby.visible(ui)) {
        Nearby.press(ui, s, .close);
        return true;
    }
    if (ui.preferences.current != null) {
        if (ui.typing != .none) ui.letter(s, ch, mods.text) else if (ch == 27) {
            Preferences.close(ui, s);
        } else if (Maker.inSight(ui)) {
            _ = Maker.key(ui, s, ch);
        } else if (ch == ' ') ui.playOrStop(s);
        return true;
    }
    if (ui.stage.on) {
        Stage.key(ui, s, ch);
        return true;
    }
    if (ui.finder.on) {
        Finder.key(ui, s, ch, mods.text);
        return true;
    }
    if (ui.timeline.pending != null) {
        Timeline.previewKey(ui, s, ch);
        return true;
    }
    if (ui.warp_edit != null) {
        WarpEdit.key(ui, s, ch);
        return true;
    }
    if (Recall.on(ui)) {
        Recall.key(ui, s, ch);
        return true;
    }
    if (ui.typing == .verse) {
        Verse.letter(ui, s, ch, mods);
        return true;
    }
    if (ui.typing == .code) {
        Lab.letter(ui, s, ch, mods);
        return true;
    }
    if (ui.typing != .none) {
        ui.letter(s, ch, mods.text);
        return true;
    }
    if (ui.set_list.on) {
        Show.key(ui, s, ch, mods);
        return true;
    }
    if (ui.controls_page.learning != null and ch == 27) {
        Board.cancel(ui);
        ui.visit(s, .controls);
        return true;
    }
    if (ui.view == .dj and DJ.key(ui, s, ch, mods)) return true;
    if (mods.shift and (ch == 'a' or ch == 'A') and ui.focus != .tracker and ui.focus != .score and ui.focus != .chords and !ui.keys.on) {
        ui.songLanes(s);
        return true;
    }
    if (mods.shift and (ch == 'q' or ch == 'Q') and s.sound() != null) {
        WarpEdit.press(ui, s, .open, 0);
        return true;
    }
    if (mods.shift and (ch == 'q' or ch == 'Q') and ui.tab == .clip and ui.low and ui.roll.on and s.slot() != null) {
        Recall.press(ui, s, .timing);
        return true;
    }
    // An open sound gets more takes with that.
    if (mods.shift and (ch == 'r' or ch == 'R') and (ui.master or s.strip().sort() != .audio or s.sound() == null)) {
        Recall.press(ui, s, .open);
        return true;
    }
    // In the tracker the letters write, also while the keys of the computer play.
    if (ui.focus == .tracker and Tracker.key(ui, s, ch, mods)) return true;
    if (ui.focus == .score and Score.key(ui, s, ch, mods)) return true;
    if (ui.focus == .chords and Chords.key(ui, s, ch, mods)) return true;
    if (ui.focus == .lyrics and Verse.key(ui, s, ch, mods)) return true;
    if (Favorites.key(ui, s, ch)) return true;
    if (ui.keys.on and ui.play(s, ch)) return true;
    if (ui.focus == .notes and ui.low and (ui.tab == .clip and clip.rolls(ui, s) or ui.row.view.open(ui, s)) and notes.toolKey(ui, s, ch, mods.shift)) return true;
    if (pins.chosen(ui, s)) switch (ch) {
        0x7f, 0xf728 => {
            ui.perform(s, .delete);
            return true;
        },
        0xf702, 0xf703 => {
            pins.nudge(ui, s, if (ch == 0xf702) -1 else 1, mods.shift);
            return true;
        },
        0x1b => {
            ui.zones.waits = null;
            ui.empty(s);
            ui.pinned = null;
            return true;
        },
        else => {},
    };
    if (Maker.inSight(ui) and !ui.map.on and Maker.key(ui, s, ch)) return true;
    if (ui.focus == .takes and takes.key(ui, s, ch, mods.shift)) return true;
    if (ui.focus == .versions and Past.inSight(ui) and Past.key(ui, s, ch, mods.shift)) return true;
    if (ui.focus == .lab and Lab.key(ui, s, ch, mods)) return true;
    if (ui.view == .timeline and (ui.focus == .timeline or ui.focus == .clip) and Timeline.key(ui, s, ch, mods)) return true;
    switch (ch) {
        // The segments of the loop, as the pages of a book.
        0xf72c, ',' => ui.perform(s, .last_segment),
        0xf72d, '.' => ui.perform(s, .next_segment),
        '\t' => ui.perform(s, if (mods.shift) .tab else .page),
        // Backwards, as some systems write it.
        0x19 => ui.perform(s, .tab),
        '\r', 3 => if (!ui.exporting()) ui.start(s) else if (ui.exports.job == null or ui.exports.job.?.live()) Exports.press(ui, s) else {
            ui.status = "Esc or CANCEL ends the export.";
        },
        ' ' => ui.playOrStop(s),
        'r', 'R' => if (mods.shift and s.strip().sort() == .audio) ui.recordTakes(s) else ui.say(s.record()),
        'n', 'N' => s.newSeed(),
        'm', 'M' => ui.perform(s, .keyboard),
        'c', 'C' => if (mods.shift) ui.nextCount(s) else ui.perform(s, .click),
        'a', 'A' => ui.perform(s, .automation),
        'g', 'G' => ui.perform(s, .fold),
        'w', 'W' => if (ui.focus == .notes and clip.rolls(ui, s)) Verse.sing(ui, s) else return false,
        '[', ']' => {
            const by: i32 = if (ch == '[') -1 else 1;
            if (ui.focus == .lane) Automation.next(ui, s, by) else s.nextStyle(by);
        },
        '{', '}' => if (ui.focus == .lane) Automation.leap(ui, s, if (ch == '{') -1 else 1) else return false,
        '5'...'7' => if (ui.focus == .lane and s.time.write_song) Automation.change(ui, s, switch (ch) {
            '5' => .range,
            '6' => .smooth,
            else => .reset,
        }) else return false,
        '1'...'4' => if (ui.focus == .lane) ui.pickTool(@fromBackingInt(@intCast(ch - '1'))) else return false,
        't', 'T' => if (ui.focus == .lane) ui.nextMode(s, s.open.strip) else if (s.sound() != null) takes.enter(ui, s) else return false,
        0x7f, 0xf728 => ui.perform(s, .delete),
        0x1b => {
            ui.zones.waits = null;
            ui.empty(s);
            if (ui.low and ui.tab == .chrono and ui.players.open) {
                ui.players.close();
                return true;
            }
            if (ui.map.on) {
                Map.flip(ui);
                return true;
            }
            if (ui.reins.waits != null) {
                Reins.wait(ui, s, null);
                return true;
            }
            if (Cables.active(ui)) {
                if (!ui.navigationBlocked()) ui.cables.open = false;
                return true;
            }
            if (ui.bay.of != null) {
                Bay.close(ui);
                return true;
            }
            // A performance does not come back, so only its button ends it.
            if (ui.exporting()) if (ui.exports.job) |j| if (!j.live()) {
                j.stop();
                return true;
            };
            if (ui.row.view.open(ui, s)) notes.clear(ui, s) else notes.none(s);
            if (ui.focus == .lane) return ui.closed(s);
            if (ui.focus == .takes) takes.leave(ui, s);
            if (ui.focus == .notes or ui.focus == .tracker or ui.focus == .score or ui.focus == .chords or ui.focus == .lyrics) ui.focus = .clip else if (ui.focus == .timeline) Timeline.none(ui, s);
        },
        0xf700, 0xf701 => if (ui.bay.of != null and ui.bay.page == .presets and !ui.map.on) Presets.step(ui, s, if (ch == 0xf700) -1 else 1) else ui.arrow(s, 0, if (ch == 0xf700) -1 else 1, mods.shift),
        0xf702, 0xf703 => ui.arrow(s, if (ch == 0xf702) -1 else 1, 0, mods.shift),
        else => return false,
    }
    return true;
}
fn closed(ui: *Ui, s: *Session) bool {
    ui.automate(s, false);
    return true;
}
/// In the piano roll the arrows move notes, with Shift by octaves, and in the
/// automation corners. In the grid they go to another place.
fn arrow(ui: *Ui, s: *Session, right: i32, below: i32, far: bool) void {
    if (ui.exporting()) return Exports.walk(ui, s, right, below);
    if (ui.focus == .lane and Automation.inSight(ui, s)) return Automation.nudge(ui, s, right, -below, far);
    if (ui.focus == .takes and takes.inSight(ui, s)) return takes.arrow(ui, s, right, below, far);
    if (ui.focus != .notes or !(clip.rolls(ui, s) or ui.row.view.open(ui, s))) return ui.step(s, right, below);
    notes.nudge(ui, s, right, if (far) -12 * below else -below);
}
/// The keys are about the export, because it was touched last.
fn exporting(ui: *const Ui) bool {
    return ui.focus == .bounce and ui.low and ui.tab == .bounce;
}
/// Lets a note key go.
pub fn release(ui: *Ui, s: *Session, ch: u16) void {
    if (Favorites.release(ui, s, ch)) return;
    const i = keyAt(ch) orelse return;
    Tracker.letGo(ui, s);
    const pitch = ui.keys.held[i] orelse return;
    ui.keys.held[i] = null;
    _ = s.engine.typed.push(.{ .time = Midi.now(), .on = false, .pitch = pitch, .velocity = 0 });
}
/// Lets them all go, when the window is not in front any more.
pub fn letGo(ui: *Ui, s: *Session) void {
    if (ui.drag == .sx_lock and ui.drag.sx_lock.momentary) {
        SliceX4.release(ui, s, ui.drag.sx_lock);
        ui.drag = .none;
    }
    if (ui.drag == .dj) {
        DJ.release(ui, s, ui.drag.dj);
        ui.drag = .none;
    }
    Favorites.end(ui, s);
    for (note_keys) |c| ui.release(s, c);
    Control.yield(ui, s);
    notes.letGo(ui, s);
    Tracker.letGo(ui, s);
    ui.trial.end(s);
}
/// Which of the computer's piano keys this is.
pub fn keyAt(ch: u16) ?usize {
    if (ch > 0x7f) return null;
    return std.mem.findScalar(u8, note_keys, std.ascii.toLower(@intCast(ch)));
}
/// The keys from A to ; are a piano, Z and X change the octave, C and V how
/// hard they are hit.
fn play(ui: *Ui, s: *Session, ch: u16) bool {
    const k = &ui.keys;
    switch (ch) {
        'z', 'Z' => k.octave = @max(0, k.octave - 1),
        'x', 'X' => k.octave = @min(8, k.octave + 1),
        'c', 'C' => k.velocity = @max(20, k.velocity -| 20),
        'v', 'V' => k.velocity = @intCast(@min(127, @as(u32, k.velocity) + 20)),
        else => {
            const i = keyAt(ch) orelse return false;
            if (k.held[i] != null) return true;
            const pitch: u7 = @intCast(@min(127, 12 * (k.octave + 1) + @as(i32, @intCast(i))));
            // ASDFGHJK own live pad triggers. A second piano key sending the
            // same pitch could otherwise release a pad that is still held.
            if (s.slot()) |n| if (n.clip.favorites.trigger(pitch, true) != null) return true;
            k.held[i] = pitch;
            _ = s.engine.typed.push(.{ .time = Midi.now(), .on = true, .pitch = pitch, .velocity = k.velocity });
        },
    }
    return true;
}
/// Goes to another place of the grid, or to another track or clip of the timeline.
pub fn step(ui: *Ui, s: *Session, right: i32, below: i32) void {
    defer if (ui.tab == .canyon and ui.low and notes.kitOf(s) != null) {
        s.pickLane(Track.drum_lane);
    };
    if (s.time.front) return Timeline.walkTo(ui, s, right, below);
    ui.master = false;
    ui.focus = .clip;
    s.show(.{
        .strip = Groups.beside(s, s.open.strip, right),
        .scene = @intCast(std.math.clamp(@as(i32, @intCast(s.open.scene)) + below, 0, Session.scenes - 1)),
    });
    if (ui.view == .grid and !ui.expandedClip()) grid.reveal(ui, s);
}
pub fn command(ui: *Ui, s: *Session, what: Command) void {
    ui.status = "";
    if (ui.slice_x4 != null and ui.preferences.current == null) switch (what) {
        .undo, .redo => {},
        else => SliceX4.close(ui, s),
    };
    if (ui.spectral != null and ui.preferences.current == null) switch (what) {
        .undo, .redo, .keyboard => {},
        else => Spectral.close(ui, s),
    };
    if (ui.poly_editor != null and ui.preferences.current == null) switch (what) {
        .undo, .redo, .keyboard => {},
        else => PolyVintage.close(ui, s),
    };
    if (ui.ion_p8 != null and ui.preferences.current == null) switch (what) {
        .undo, .redo, .keyboard => {},
        else => IonP8.close(ui, s),
    };
    if (ui.sampler.open != null and ui.preferences.current == null) switch (what) {
        .undo, .redo, .keyboard => {},
        else => SampleKeys.close(ui, s),
    };
    if (ui.wave16 != null and ui.preferences.current == null) switch (what) {
        .undo, .redo, .keyboard => {},
        else => Wave16.close(ui, s),
    };
    if (what == .preferences) return Preferences.show(ui, s, ui.preferences.last);
    if (ui.preferences.current != null) {
        if (ui.typing == .surface) _ = Maker.edits(ui, s, what);
        // A code is pasted there.
        if (ui.typing == .pair) _ = ui.lineEdits(s, &ui.text, what);
        // The skin of a track or a device is a step like any other.
        const dressing = ui.preferences.current == .look and ui.typing == .none and ui.drag == .none;
        if (what != .look and !(dressing and ui.dresser.target != .window and (what == .undo or what == .redo))) return;
    }
    if (what == .finder) return Finder.open(ui, s);
    if (ui.finder.on) switch (what) {
        // They would be about the words, not about the song behind them.
        .undo, .redo, .cut, .copy, .paste, .all, .delete, .duplicate => return,
        else => Finder.close(ui),
    };
    // Undo, Copy and Paste are about the text, as long as it has the keys.
    if (ui.typing == .code and Lab.edits(ui, s, what)) return;
    if (ui.typing == .surface and Maker.edits(ui, s, what)) return;
    if (ui.typing == .courier and CourierPanel.edits(ui, s, what)) return;
    if (ui.set_list.on and Show.command(ui, s, what)) return;
    const wrote = ui.typing == .verse;
    // A name or a number that is being written keeps the keys too, and the song is not meant.
    switch (ui.typing) {
        .none, .code, .surface, .courier, .verse, .sung => {},
        // The search of the browser is no label. It keeps its keys all the same.
        .search => switch (what) {
            .undo, .redo, .cut, .copy, .paste, .all, .delete, .duplicate => return,
            else => {},
        },
        .bay => if (ui.lineEdits(s, &ui.bay.words, what)) return,
        else => if (ui.lineEdits(s, &ui.text, what)) return,
    }
    if (ui.stage.on and Stage.command(ui, s, what)) return;
    if ((wrote or ui.typing == .none and ui.focus == .lyrics and Verse.inSight(ui) and !ui.map.on) and Verse.edits(ui, s, what)) return;
    ui.finish(s, true);
    ui.perform(s, what);
    // Whoever takes a word back writes on.
    if (wrote and (what == .undo or what == .redo) and Verse.inSight(ui)) ui.typing = .verse;
    ui.mark(s);
}
/// After the song has gone to another state.
fn resettle(ui: *Ui, s: *Session) void {
    // The chords may have become shorter than where the next one would go.
    ui.chords.at = @min(ui.chords.at, s.chords.long);
    if (ui.focus == .device and s.patch.find(ui.focus.device) == null) ui.focus = .track;
}
/// To one of the steps of the undo history at once.
pub fn leap(ui: *Ui, s: *Session, to: usize) void {
    if (ui.timeline.pending != null) Timeline.cancel(ui, s);
    ui.finish(s, true);
    ui.empty(s);
    const was = s.history.now;
    const count = s.history.states.items.len;
    const done = s.history.leap(s, to) catch |e| return ui.say(e);
    if (!done) {
        // A gesture that had not ended is a step of its own now.
        if (s.history.states.items.len != count) ui.status = "Something has changed in the meantime. Choose the step again.";
        return;
    }
    const n = @max(was, to) - @min(was, to);
    ui.status = style.print(&ui.past.words, "{d} step{s} {s}. The others stay until you change something.", .{ n, if (n == 1) "" else "s", if (to < was) "back" else "forward" });
    ui.resettle(s);
}
fn perform(ui: *Ui, s: *Session, what: Command) void {
    // Whatever the mouse holds may be what goes now, and must not be dropped afterwards.
    if (ui.drag != .none and (what == .delete or what == .cut)) ui.empty(s);
    if (ui.timeline.pending != null) {
        Timeline.cancel(ui, s);
        return;
    }
    if (ui.view_locked) switch (what) {
        .studio_view, .clip_view, .session_view, .dj_view, .controls_view, .page, .rack, .lab, .stage, .set_list, .tab, .detail, .browser, .mappings, .search, .map, .midi, .score, .chords, .tuning, .lyrics, .bounce, .versions, .automation, .steps => {
            _ = ui.navigationBlocked();
            return;
        },
        else => {},
    };
    if (ui.view == .controls) switch (what) {
        // The previously focused clip or mixer track is hidden on this page.
        .delete, .cut, .copy, .paste, .duplicate, .rename, .all => if (what != .delete or !ui.map.on) {
            ui.status = "Use NAME or CLEAR to change a control. Open Grid to edit clips and tracks.";
            return;
        },
        .detail, .tab, .browser, .midi, .search, .score, .chords, .tuning, .lyrics, .bounce, .versions, .automation, .steps => ui.visit(s, .grid),
        else => {},
    };
    // With the timeline in front, a clip is a part of it.
    if (s.time.front and !ui.map.on and (ui.focus == .timeline or ui.focus == .clip) and !(what == .delete and pins.chosen(ui, s)) and Timeline.command(ui, s, what)) return;
    if (ui.focus == .lab and !ui.map.on and Lab.command(ui, s, what)) return;
    switch (what) {
        .preferences => Preferences.show(ui, s, ui.preferences.last),
        .look => Dresser.press(ui, s, .{ .open = .window }, 0, 0),
        .undo, .redo => {
            ui.empty(s);
            const h = &s.history;
            const done = (if (what == .undo) h.undo(s) else h.redo(s)) catch |e| return ui.say(e);
            if (done) {
                const word = h.states.items[if (what == .undo) h.now + 1 else h.now].word;
                if (word.len > 0) ui.status = style.print(&ui.past.words, "{s}: {s}", .{ if (what == .undo) "Undone" else "Done again", word });
            }
            // Before the first change of an earlier version there is the song.
            if (!done and what == .undo and ui.versions.waiting != null) return Past.back(ui, s);
            if (!done) ui.status = if (what == .undo) "There is nothing to undo." else "There is nothing to redo.";
            ui.resettle(s);
        },
        .cut, .copy => switch (ui.focus) {
            .notes, .score => if (notes.copy(ui, s)) {
                ui.shelve(s, .none);
                ui.auto.shelf_count = 0;
                if (what == .cut) notes.erase(s);
            },
            .lane => if (Automation.copy(ui, s)) {
                ui.shelve(s, .none);
                if (what == .cut) {
                    if (s.time.write_song and ui.auto.span != null) Automation.change(ui, s, .reset) else editor.wipe(ui, s);
                }
            },
            .tracker => if (Tracker.copy(ui, s)) {
                if (what == .cut) Tracker.erase(ui, s);
            },
            .clip, .takes => if (s.opened()) |c| {
                if (what == .cut and ui.focus == .takes) {
                    ui.status = "Delete takes the chosen take away. To cut the whole clip, click it above first.";
                    return;
                }
                ui.shelve(s, .{ .clip = s.copyOf(c, s.open.strip) catch |e| return ui.say(e) });
                if (what == .cut) s.removeClip();
            },
            .track => ui.say(ui.packTracks(s, what == .cut)),
            .device => |id| ui.say(ui.packDevice(s, id, what == .cut)),
            .bounce, .versions, .timeline, .lab, .chords, .lyrics => ui.say(error.NoClipboard),
        },
        .paste => if (ui.shelf == .tracks) ui.say(ui.unpackTracks(s, ui.shelf.tracks, &.{}, null)) else if (ui.shelf == .device) ui.say(ui.unpackDevice(s, ui.shelf.device)) else if (ui.focus == .tracker and ui.tracker.shelf != null) Tracker.paste(ui, s) else if (ui.shelf != .none) {
            if (s.time.front) {
                ui.focus = .timeline;
                _ = Timeline.command(ui, s, .paste);
                return;
            }
            // Of a part of the timeline, the grid takes the first clip.
            ui.say(switch (ui.shelf) {
                .none, .tracks, .device => unreachable,
                .clip => |c| s.paste(s.open, c),
                .part => |x| ui.lift(s, x),
            });
            ui.master = false;
            ui.focus = .clip;
        } else if (ui.auto.shelf_count > 0) {
            if (!Automation.inSight(ui, s)) {
                ui.status = "This is a lane. AUTOMATE, above an open clip, shows where it can go.";
                return;
            }
            ui.focus = .lane;
            Automation.paste(ui, s);
        } else if (ui.focus == .score or clip.rolls(ui, s) or ui.row.view.open(ui, s)) {
            if (ui.focus != .score) ui.focus = .notes;
            notes.paste(ui, s);
        },
        .next_segment, .last_segment => if (ui.low and ui.tab == .clip) Segments.press(ui, s, .{ .by = if (what == .next_segment) 1 else -1 }) else {
            ui.status = "The segments are those of the clip below. CLIP shows it.";
        },
        .all => if (ui.focus == .score or clip.rolls(ui, s) or ui.row.view.open(ui, s)) {
            if (ui.focus != .score) ui.focus = .notes;
            notes.all(ui, s);
        },
        .duplicate => switch (ui.focus) {
            .notes, .score => notes.duplicate(ui, s),
            .clip, .takes => ui.say(s.copyClip()),
            .track => ui.say(ui.copyTracks(s)),
            .device => |id| ui.say(ui.copyDevice(s, id)),
            .chords => Chords.duplicate(ui, s),
            .bounce, .versions, .lane, .timeline, .lab, .tracker, .lyrics => ui.say(error.NoCopy),
        },
        .delete => if (ui.map.on) {
            // Nothing on the screen goes by accident.
            if (!Map.unlink(ui, s)) ui.status = "Choose something that has a control, and Delete takes it away.";
        } else if (pins.chosen(ui, s)) pins.remove(ui, s) else switch (ui.focus) {
            .notes => notes.eraseAll(ui, s),
            .score => Score.erase(ui, s),
            .chords => Chords.erase(ui, s),
            .tracker => Tracker.erase(ui, s),
            .lane => Automation.erase(ui, s),
            .clip => s.removeClip(),
            .takes => ui.say(Session.Takes.do(s, .remove)),
            .track => if (!ui.master) ui.say(ui.removeTracks(s, ui.picked(s))),
            .device => |id| {
                ui.say(if (Session.Bundle.hidden(s, id)) |n| Session.Bundle.remove(s, n) else s.removeModule(id));
                ui.focus = .track;
            },
            .bounce, .timeline, .lab, .lyrics => {},
            .versions => Past.press(ui, s, .trash, false),
        },
        .rename => if (ui.exporting()) {
            ui.typing = .bounce;
            ui.text = s.bounce.name;
        } else if (ui.focus == .versions) {
            Past.press(ui, s, .rename, false);
        } else if ((ui.focus == .clip or ui.focus == .notes or ui.focus == .score or ui.focus == .lane or ui.focus == .takes) and s.opened() != null) {
            ui.typing = .{ .clip = s.opened().?.id() };
            ui.text = s.opened().?.name;
        } else if (ui.view == .rack and ui.focus == .device and Session.Bundle.of(s, ui.focus.device) != null) {
            const b = Session.Bundle.of(s, ui.focus.device).?;
            // One types on its plate.
            Session.Bundle.fold(s, b.number, false);
            ui.typing = .{ .bundle = b.number };
            ui.text = b.name;
        } else if (!ui.master) {
            ui.typing = .{ .track = s.open.strip };
            ui.text = s.strip().name;
        },
        .new_clip => ui.begin(s),
        .midi_track => ui.addTrack(s, .midi),
        .audio_track => ui.addTrack(s, .audio),
        .return_track => ui.addTrack(s, .back),
        .group => ui.say(ui.group(s)),
        .ungroup => ui.say(ui.ungroup(s)),
        .fold => {
            const i = Groups.over(s, s.open.strip) orelse s.open.strip;
            if (ui.master or !Groups.holds(s, i)) ui.status = "This track is in no group. GROUP TRACKS, in the menu Create, makes one." else ui.foldTrack(s, i);
        },
        .mappings => {
            if (ui.map.on) Map.flip(ui);
            ui.visit(s, .grid);
            ui.cables.open = false;
            Bay.close(ui);
            if (ui.expandedClip()) ui.sizePane(s, .restore);
            ui.side = true;
            ui.workspace.restore_browser = false;
            ui.browser.top = 0;
            ui.browser.search_len = 0;
            if (!ui.browser.open.contains(.mappings)) ui.say(Browser.turn(ui, s, .{ .shelf = .mappings }));
        },
        .browser => if (Cables.active(ui)) {
            ui.cables.open = false;
            ui.side = true;
        } else if (ui.bay.of != null) Bay.close(ui) else {
            ui.workspace.restore_browser = false;
            ui.side = !ui.side;
        },
        .studio_view => Workspace.open(ui, s, .studio),
        .clip_view => Workspace.open(ui, s, .clip),
        .session_view => Workspace.open(ui, s, .session),
        .dj_view => Workspace.open(ui, s, .dj),
        .controls_view => Workspace.open(ui, s, .controls),
        .view_lock => Workspace.toggle(ui, s),
        .detail => if (ui.workspace.mode == .clip) {
            Workspace.open(ui, s, .studio);
        } else {
            if (ui.workspace.pane == .maximum) ui.sizePane(s, .restore);
            ui.low = !ui.low;
        },
        .search => {
            ui.cables.open = false;
            ui.side = true;
            Bay.close(ui);
            if (ui.map.on) Map.flip(ui);
            ui.typing = .search;
        },
        .page => ui.visit(s, if (ui.view == .rack or ui.view == .lab) ui.page else if (ui.view == .grid) .timeline else .grid),
        .rack => ui.visit(s, if (ui.view == .rack) ui.page else .rack),
        .lab => ui.visit(s, if (ui.view == .lab) ui.page else .lab),
        .split => if (ui.focus == .takes) ui.say(Session.Takes.do(s, .split)) else {
            ui.status = "Clips are cut on the timeline. Click into one there, below its title.";
        },
        .join => if (ui.focus == .takes) ui.say(Session.Takes.do(s, .join)) else {
            ui.status = "Cuts are joined on the timeline. Click into a clip there, below its title.";
        },
        .normalize => clip.normalize(ui, s),
        .loop_it => Timeline.loopIt(ui, s),
        .write => Timeline.write(ui, s),
        .add_scene => ui.say(Timeline.addScene(ui, s, s.open.scene)),
        .to_timeline => {
            for (0..s.strips.items.len) |i| {
                if (s.astray(i)) break;
            } else ui.status = "The timeline has all of its tracks already.";
            s.backAll();
        },
        .pin => pins.press(ui, s, .fit),
        .unpin => pins.press(ui, s, .clear),
        .add_mark => Timeline.press(ui, s, .add_mark, 0, 0, false),
        .add_tempo => Timeline.press(ui, s, .add_tempo, 0, 0, false),
        .tab => {
            ui.low = true;
            ui.tab = if (ui.tab == .clip) .devices else .clip;
        },
        .keyboard => {
            ui.letGo(s);
            ui.keys.on = !ui.keys.on;
            ui.status = if (ui.keys.on) "A to ; are piano keys. Z and X change the octave, C and V how hard they are hit." else "";
        },
        .midi => if (ui.low and ui.tab == .midi) {
            ui.tab = .clip;
        } else {
            ui.low = true;
            ui.tab = .midi;
        },
        .map => {
            ui.empty(s);
            if (ui.reins.waits != null) Reins.wait(ui, s, null);
            Map.flip(ui);
        },
        .follow => ui.follow(s),
        .click => ui.toggleClick(s),
        .automation => {
            const on = !Automation.inSight(ui, s);
            ui.low = true;
            ui.tab = .clip;
            ui.master = false;
            ui.automate(s, on);
            if (on and s.opened() == null and !s.time.write_song) ui.status = "Open a clip for clip lanes or press Shift+A for song automation.";
        },
        .regain => {
            if (!Hands.stubborn(s)) ui.status = "The clips move all of their knobs already.";
            Hands.yield(s);
        },
        .takes => ui.recordTakes(s),
        .flatten => ui.say(Session.Takes.do(s, .flatten)),
        .apart => Streams.press(ui, s, .all),
        .apart_voice => Streams.press(ui, s, .voice),
        .versus => Versus.press(ui, s, .flip, 0),
        .auto_fade => Timeline.edit(ui, s, .auto_fade),
        .link_clip => {
            Linked.duplicate(s, ui.io) catch |e| {
                ui.status = if (e == error.NoClipToLink) "Open a clip of the grid first." else "There is no room for another clip on this track.";
                return;
            };
            ui.status = "A linked copy stands below. What you change in one, the others follow.";
            ui.mark(s);
        },
        .unlink_clip => {
            Linked.unlink(s);
            ui.status = "This clip is on its own again.";
            ui.mark(s);
        },
        .freeze => Ice.press(ui, s, .freeze),
        .commit => Ice.press(ui, s, .commit),
        .network => ui.wants = .network,
        .larger_text => ui.wants = .larger_text,
        .find_sounds => ui.wants = .{ .lost = 0 },
        .wake => ui.wants = .{ .wake = null },
        .finder => Finder.open(ui, s),
        .steps => Past.unroll(ui),
        .score => {
            ui.low = true;
            ui.tab = .clip;
            ui.master = false;
            ui.showScore(s);
        },
        .chords => {
            ui.low = true;
            ui.tab = .chords;
            ui.focus = .chords;
        },
        .tuning => {
            ui.low = true;
            ui.tab = .tuning;
        },
        .lyrics => {
            ui.low = true;
            ui.tab = .lyrics;
            ui.focus = .lyrics;
            ui.typing = .verse;
        },
        .stage => ui.stage.open(ui, s),
        .set_list => Show.open(ui, s),
        .groovebox => {
            if (Canyon.kitOf(ui, s) == null) Canyon.press(ui, s, .new_kit, 0, false);
            Canyon.open(ui, s, null);
            if (ui.tab == .canyon and !ui.canyon.box.on) Canyon.press(ui, s, .{ .box = .view }, 0, false);
        },
        .words => if (ui.focus == .score or clip.rolls(ui, s)) Verse.sing(ui, s) else {
            ui.status = "Words are typed on the notes of a clip, in the score or in the piano roll.";
        },
        .open_notes => ui.wants = .notes,
        .save_xml => ui.saveNotes(s, .xml),
        .save_midi => ui.saveNotes(s, .midi),
        .bounce => {
            ui.low = true;
            ui.tab = .bounce;
            ui.focus = .bounce;
        },
        .versions => if (Past.inSight(ui)) {
            ui.tab = .clip;
        } else Past.open(ui),
        .keep_version => {
            Past.open(ui);
            Past.press(ui, s, .title, false);
        },
    }
}
/// The first clip of a part of the timeline goes to the open place of the grid.
fn lift(_: *Ui, s: *Session, x: *const Session.Timeline.Scrap) !void {
    var first = &x.items[0];
    for (x.items) |*y| if (y.track == first.track and y.at < first.at) {
        first = y;
    };
    const y = &x.sheets[first.sheet];
    const c = try s.aimed(&y.leaf.slot, &y.from, s.open.strip);
    defer s.discard(c);
    try s.putClip(s.open, c);
}
/// The same effect or MIDI device once more, right behind it.
/// Takes the chosen tracks along, also into another song.
fn packTracks(ui: *Ui, s: *Session, cut: bool) !void {
    const all = ui.picked(s);
    if (all == 0 or !ui.master and s.strip().sort() == .back) return error.NoCopy;
    ui.shelve(s, .{ .tracks = try Luggage.write(s.engine.alloc, s, all) });
    ui.auto.shelf_count = 0;
    var room: [Label.room + 8]u8 = undefined;
    const n = @popCount(all);
    ui.status = if (n == 1) style.print(&ui.words, "{s} is copied, with its devices and clips. Paste works in any song.", .{style.fit(s.called(@ctz(all), &room), 40)}) else style.print(&ui.words, "{d} tracks are copied, with their devices and clips. Paste works in any song.", .{n});
    if (cut) try ui.removeTracks(s, all);
}
fn packDevice(ui: *Ui, s: *Session, id: u32, cut: bool) !void {
    ui.shelve(s, .{ .device = try Luggage.writeDevice(s.engine.alloc, s, id) });
    ui.auto.shelf_count = 0;
    ui.status = style.print(&ui.words, "{s} is copied as it is. Paste puts it on the open track, in any song.", .{style.fit(s.patch.find(id).?.title(), 40)});
    if (cut) {
        try s.removeModule(id);
        ui.focus = .track;
    }
}
/// Puts tracks of another song, or of this one, behind all others.
fn unpackTracks(ui: *Ui, s: *Session, text: []const u8, dirs: []const []const u8, which: ?usize) !void {
    const x = try Luggage.take(s.engine.alloc, s, text, dirs, which);
    ui.select(s, x.first);
    ui.focus = .track;
    ui.reach = if (x.many > 1) .{ .from = s.strip().module.id, .to = s.strips.items[x.first + x.many - 1].module.id } else .{};
    var room: [Label.room + 8]u8 = undefined;
    const it = style.fit(s.called(x.first, &room), 32);
    ui.status = if (x.silent > 0) style.print(&ui.words, "{d} clip{s} of {s} cannot find {s} sound.", .{ x.silent, if (x.silent == 1) "" else "s", it, if (x.silent == 1) "its" else "their" }) else if (x.sends > 0) style.print(&ui.words, "{s} is here. {d} of its sends had a return that this song does not have.", .{ it, x.sends }) else if (x.many > 1) style.print(&ui.words, "{s} and {d} more are here, with their devices and clips.", .{ it, x.many - 1 }) else style.print(&ui.words, "{s} is here, with its devices and clips.", .{it});
}
/// The same out of a file, by the place of the track in there.
fn bring(ui: *Ui, s: *Session, path: []const u8, which: usize) !void {
    const alloc = s.engine.alloc;
    const text = try Project.readText(ui.io orelse return error.NoFolder, alloc, path);
    defer alloc.free(text);
    var room: [2][]const u8 = undefined;
    try ui.unpackTracks(s, text, Project.around(path, &room), which);
}
/// Behind the chosen device, or else where such a thing goes.
fn unpackDevice(ui: *Ui, s: *Session, text: []const u8) !void {
    const m = try Luggage.takeDevice(s.engine.alloc, s, text, devices.strip(ui, s), if (ui.focus == .device) ui.focus.device else null);
    ui.show(s, m.id);
}
fn copyDevice(ui: *Ui, s: *Session, id: u32) !void {
    const m = s.patch.find(id) orelse return;
    const i = s.chainOf(id) orelse return error.NoCopy;
    var room: [Session.longest]u32 = undefined;
    const all = if (m.player()) s.devices(i, &room) else s.chain(i, &room);
    const k = std.mem.findScalar(u32, all, id).?;
    const item: Session.Item = if (m.kind == .plugin) .{ .plugin = &(m.state.plugin.entry orelse return error.NoCopy) } else .{ .kind = m.kind };
    const new = try s.load(i, item, if (k + 1 < all.len) all[k + 1] else null);
    if (m.state == .protein) try new.state.protein.restore(m.state.protein.text);
    if (m.state == .slice_x4) if (m.state.slice_x4.source.load(.acquire)) |src| new.state.slice_x4.source.store(src.retain(), .release);
    if (m.state == .sample_keys) if (SampleKeys.mapOf(m)) |map| new.state.sample_keys.give(map.retain());
    if (m.state == .wave16) new.state.wave16.user.restore(m.state.wave16.user.snapshot());
    if (m.kind == .plugin) {
        const state = try m.state.plugin.save(s.engine.alloc);
        defer s.engine.alloc.free(state);
        try new.state.plugin.take(new, &m.state.plugin.face(), state);
        for (m.state.plugin.shot_states, 0..) |extra, corner| {
            const shot = try m.state.plugin.shotOf(s.engine.alloc, corner);
            defer s.engine.alloc.free(shot);
            try new.state.plugin.takeShot(corner, shot, extra);
        }
    }
    for (0..m.params.len) |n| new.set(n, m.get(n));
    new.skin = m.skin;
    new.off.store(m.off.load(.monotonic), .monotonic);
    ui.show(s, new.id);
}

pub fn draw(ui: *Ui, s: *const Session) void {
    ui.spectra.pending = false;
    ui.profile.refresh(s);
    const g = &ui.screen;
    if (!g.ensure()) return;
    ui.count = 0;
    ui.window = null;
    defer KnobKeys.draw(ui, s);
    ui.look.begin(g);
    if (ui.spectral) |id| if (ui.preferences.current == null) {
        if (s.patch.find(id)) |m| if (m.kind == .cl1_morph) return Spectral.draw(ui, s, m);
        ui.spectral = null;
    };
    if (ui.preferences.current != null) return Preferences.draw(ui, s);
    if (ui.slice_x4) |id| {
        if (s.patch.find(id)) |m| if (m.kind == .slice_x4) return SliceX4.draw(ui, s, m);
        ui.slice_x4 = null;
    }
    if (ui.poly_editor) |id| {
        if (s.patch.find(id)) |m| if (PolyVintage.supports(m.kind)) return PolyVintage.draw(ui, s, m);
        ui.poly_editor = null;
    }
    if (ui.ion_p8) |id| {
        if (s.patch.find(id)) |m| if (m.kind == .ion_p8) return IonP8.draw(ui, s, m);
        ui.ion_p8 = null;
    }
    if (SampleKeys.current(ui, s)) |m| return SampleKeys.draw(ui, s, m);
    if (ui.wave16) |id| {
        if (s.patch.find(id)) |m| if (m.kind == .wave16) return Wave16.draw(ui, s, m);
        ui.wave16 = null;
    }
    // A stage is dark, whatever somebody wears.
    if (ui.stage.on) {
        g.ink = null;
        return Stage.draw(ui, s);
    }
    if (ui.set_list.on) return Show.draw(ui, s);
    Bay.check(ui, s);
    if (!Cables.active(ui)) ui.cables.open = false;
    Bundles.look(ui, s);
    Bundles.settle(ui, s);
    // Whatever waits for the song blinks with the bars that are counted before it.
    ui.beats = (s.engine.where() orelse @as(f64, @floatFromInt(Session.Timeline.counted(s) orelse 0))) / 960;
    g.rect(0, 0, g.w, g.h, style.back);
    if (ui.expandedClip()) Workspace.navigator(ui, s) else switch (ui.view) {
        .grid => grid.draw(ui, s),
        .timeline => Timeline.draw(ui, s),
        .rack => rack.draw(ui, s),
        .lab => Lab.draw(ui, s),
        .dj => DJ.draw(ui, s),
        .controls => Board.draw(ui, s),
    }
    if (Cables.active(ui)) Cables.draw(ui, s) else if (ui.bay.of != null and !ui.map.on) Bay.draw(ui, s) else if (ui.side and !ui.map.on) if (Lab.shelves(ui, s)) Lab.drawShelf(ui, s) else Browser.draw(ui);
    if (ui.low and ui.view != .controls) ui.drawDetail(s);
    ui.drawTop(s);
    if (ui.versions.waiting != null) Past.banner(ui, .{ .x = 0, .y = top_h, .w = g.w, .h = banner_h });
    ui.drawFoot(s);
    if (ui.map.on) Map.draw(ui, s);
    const below = ui.count;
    ui.poly_hover.draw(ui, s);
    Board.overlay(ui, s);
    // Keep the grid's MIDI labels behind the opaque floating bank.
    if (ui.map.on) {
        if (ui.count > below) Map.drawFrom(ui, s, below);
        Map.list(ui, s);
    }
    ui.drawCarried(s);
    Recall.draw(ui, s);
    WarpEdit.draw(ui);
    Finder.draw(ui, s);
}
fn drawTop(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    var buf: [96]u8 = undefined;
    const playing = s.engine.playing.load(.monotonic);
    const linked = s.engine.synq.on();
    const queued = linked and playing and s.engine.synq.waiting.load(.acquire);
    ui.button(8, 9, 60, if (queued) "■ WAIT" else if (playing) "■ STOP" else "▶ PLAY", if (queued) style.cv else style.teal, playing, .play);
    ui.button(72, 9, 50, "● REC", style.red, s.recording(), .record);
    // While it waits for the song, only its frame is red.
    ui.button(126, 9, 48, if (s.chronicle.state == .waits) "READY" else "WRITE", style.red, s.chronicle.state == .writes or s.chronicle.state == .ends, .{ .timeline = .write });
    // Where the song is on the timeline. While bars are counted, how many are left.
    const counted = Session.Timeline.counted(s);
    const play_tick = counted orelse Session.Timeline.place(s);
    const measure = s.time.meters.at(play_tick);
    const left = if (counted != null) s.time.meters.at(s.time.start).number - measure.number else 0;
    const beat_in_bar = measure.beat(play_tick) + 1;
    const position = if (left > 0) style.print(&buf, "-{d}.{d}", .{ left, beat_in_bar }) else style.print(&buf, "{d}.{d}", .{ measure.number + 1, beat_in_bar });
    g.text(if (position.len > 5) .small else .value, 180, 14, if (counted != null) style.red else if (s.engine.where() != null) style.bright else style.dim, position);
    const follows = s.engine.follow.load(.monotonic);
    if (linked) {
        ui.small(236, 9, 32, 26, "SYNQ", style.teal, true, .{ .synq = .enable });
        g.rect(236, 36, @divTrunc(@as(i32, s.engine.synq.phase.load(.monotonic)) * 32, 1000), 2, style.teal);
    } else ui.button(236, 9, 32, "EXT", style.cv, follows, .follow);
    // Ticks come in, whether the song follows them or not.
    if (!linked and ui.ports.clock.left > 0) Ports.dot(g, 264, 14, true, if (follows) style.back else style.cv);
    const measured: f32 = @bitCast(s.engine.measured.load(.monotonic));
    const tempo: f32 = @floatCast(s.engine.speed());
    ui.look.drawKnob(g, 286, 22, true, 0, std.math.clamp((tempo - slowest) / (fastest - slowest), 0, 1), if (follows) style.dim else style.bright);
    var digits: [16]u8 = undefined;
    const here = Session.Timeline.tempoHere(s);
    // Two digits behind the point leave no room for more.
    if (!follows) g.text(.body, 304, 15, style.bright, if (ui.typing == .synq_tempo or (!linked and ui.typing == .tempo and ui.typing.tempo == here)) style.print(&buf, "{s}_", .{style.fit(ui.text.text(), 7)}) else blk: {
        const says = tempoName(tempo, &digits);
        break :blk style.print(&buf, "{s}{s}", .{ says, if (says.len < 5) " BPM" else "" });
    }) else if (measured > 0) g.text(.body, 304, 15, style.cv, style.print(&buf, "{d:.1}", .{tempo})) else g.text(.body, 304, 15, style.dim, "NO CLOCK");
    ui.hit(270, 4, 86, 36, .tempo);
    ui.button(358, 9, 32, "TAP", if (follows) style.edge else style.dim, false, .tap);
    ui.drawClick(s, 394, 9);
    // Sounds and returns take no notes.
    const lane: ?usize = if (s.strip().sort() == .midi) s.lane() else null;
    var upper: [16]u8 = undefined;
    const tight = g.w < Workspace.tight_width;
    const single = g.w >= Workspace.single_row_width;
    const part = if (lane) |l| std.ascii.upperString(&upper, clip_engine.Pattern.names[l]) else "NONE";
    ui.button(443, 9, if (tight) 48 else 90, if (tight) part else style.print(&buf, "KEYS → {s}", .{part}), if (lane) |l| style.lanes[l] else style.dim, false, .lane);
    ui.drawPiano(if (tight) 495 else 537, 9);
    const shown = ui.low and ui.tab == .midi;
    const midi_x: i32 = if (tight) 545 else 589;
    const midi_y: i32 = if (tight) 1 else 9;
    const midi_h: i32 = if (tight) 20 else 26;
    ui.plate(midi_x, midi_y, 56, midi_h, .body, "MIDI ", if (ui.midi == null) style.edge else style.dim, shown, .midi);
    for (std.enums.values(Midi.Side), [_]i32{ -4, 4 }) |side, dy| Ports.dot(g, midi_x + 48, midi_y + @divTrunc(midi_h, 2) + dy, Ports.lit(ui, side), if (shown) style.back else style.teal);
    if (tight) ui.small(midi_x, 22, 56, 20, "MAP", style.audio, ui.map.on, .map) else ui.button(649, 9, 36, "MAP", style.audio, ui.map.on, .map);
    // The transport keeps its own space so the navigation buttons never
    // move or disappear when overrides and timeline returns appear.
    const x: i32 = if (tight) 605 else 689;
    if (ui.map.on or Hands.stubborn(s)) {
        if (single) ui.button(691, 9, 62, "RESUME", style.cv, false, .regain) else ui.small(x, 1, 48, 20, "RESUME", style.cv, false, .regain);
    }
    const astray = for (0..s.strips.items.len) |i| {
        if (if (ui.view == .timeline) Timeline.away(s, i) else s.astray(i)) break true;
    } else false;
    if (ui.map.on or astray) {
        if (single) ui.button(755, 9, 54, "← BACK", style.cv, astray, .{ .timeline = .back_all }) else ui.small(x, 22, 48, 20, "← BACK", style.cv, astray, .{ .timeline = .back_all });
    }
    Workspace.header(ui);
    g.rect(0, top_h - 1, g.w, 1, style.edge);
}
/// A metronome, whose rod goes along with the song, and the bars that it counts.
fn drawClick(ui: *Ui, s: *const Session, x: i32, y: i32) void {
    const g = &ui.screen;
    const c = &s.time.click;
    const ink: u32 = if (c.on) style.back else style.dim;
    g.rect(x, y, 26, 26, if (c.on) style.teal else style.panel);
    g.frame(x, y, 26, 26, if (c.on) style.teal else style.dim);
    // In device pixels: the body, its foot, and the rod, which is at one side with every
    // beat.
    const left: f32 = @floatFromInt(x * 2);
    const top: f32 = @floatFromInt(y * 2);
    const now: ?f64 = if (Session.Timeline.counted(s)) |at| @floatFromInt(at) else s.engine.place();
    const lean: f32 = if (now) |at| @floatCast(@cos(at / 960 * std.math.pi)) else 0.6;
    const corners = [_][2]f32{ .{ 14, 42 }, .{ 21, 11 }, .{ 31, 11 }, .{ 38, 42 }, .{ 14, 42 } };
    for (corners[0..4], corners[1..]) |a, b| g.line(left + a[0], top + a[1], left + b[0], top + b[1], 2.5, ink);
    g.line(left + 17, top + 32, left + 35, top + 32, 2, ink);
    const tip = [2]f32{ left + 26 + 15 * lean, top + 33 - 25 * @sqrt(1 - 0.36 * lean * lean) };
    g.line(left + 26, top + 32, tip[0], tip[1], 2.5, if (now != null and !c.on) style.bright else ink);
    ui.hit(x, y, 26, 26, .click);
    ui.button(x + 27, y, 16, &.{'0' + c.bars}, if (c.bars > 0) style.red else style.dim, false, .count);
}
/// A few piano keys, lit while the computer's keys play notes.
fn drawPiano(ui: *Ui, x: i32, y: i32) void {
    const g = &ui.screen;
    const color: u32 = if (ui.keys.on) style.cv else style.dim;
    g.rect(x, y, 46, 26, style.panel);
    g.frame(x, y, 46, 26, color);
    for (0..5) |i| {
        const at = x + 5 + @as(i32, @intCast(i)) * 7;
        g.rect(at, y + 5, 6, 16, color);
    }
    for ([_]i32{ 4, 11, 25 }) |dx| g.rect(x + 5 + dx, y + 5, 4, 9, style.panel);
    ui.hit(x, y, 46, 26, .keyboard);
}
fn drawDetail(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const d = ui.areas().detail;
    switch (ui.tab) {
        .clip => {
            clip.draw(ui, s);
            if (Favorites.visible(ui, s)) Favorites.draw(ui, s);
        },
        .chrono => Row.draw(ui, s),
        .canyon => Canyon.draw(ui, s),
        .chords => Chords.draw(ui, s),
        .tuning => Tunings.draw(ui, s),
        .lyrics => Verse.draw(ui, s),
        .devices => devices.draw(ui, s),
        .midi => if (ui.maker.open) Maker.draw(ui) else Ports.draw(ui, s),
        .mix => Mix.draw(ui, s),
        .audio => Wires.draw(ui, s),
        .bounce => Exports.draw(ui, s),
        .versions => Past.draw(ui, s),
    }
    g.rect(d.x, d.y, d.w, 25, style.panel);
    g.rect(d.x, d.y, d.w, 1, style.edge);
    const Head = struct { []const u8, i32, bool, Action };
    const clips = ui.tab == .clip;
    var at = d.x + 16;
    for ([_]Head{
        .{ "CLIP", 50, clips and !ui.listed(), .{ .tab = .clip } },
        .{ "CHRONO", 60, ui.tab == .chrono, .{ .tab = .chrono } },
        .{ "DRUMS", 54, ui.tab == .canyon, .{ .tab = .canyon } },
        .{ "TRACKER", 66, clips and ui.tracker.on, .tracker_view },
        .{ "SCORE", 52, clips and ui.score.on, .score_view },
        .{ "CHORDS", 60, ui.tab == .chords, .{ .tab = .chords } },
        .{ "TUNING", 56, ui.tab == .tuning, .{ .tab = .tuning } },
        .{ "LYRICS", 54, ui.tab == .lyrics, .{ .tab = .lyrics } },
        .{ "DEVICES", 66, ui.tab == .devices, .{ .tab = .devices } },
        .{ "MIX", 42, ui.tab == .mix, .{ .tab = .mix } },
        .{ "MIDI", 44, ui.tab == .midi, .{ .tab = .midi } },
        .{ "AUDIO", 48, ui.tab == .audio, .{ .tab = .audio } },
        .{ "EXPORT", 58, ui.tab == .bounce, .{ .tab = .bounce } },
        .{ "VERSIONS", 68, ui.tab == .versions, .{ .tab = .versions } },
    }) |x| {
        const compact = ui.tab == .midi and ui.midi != null and d.w < 1240;
        const width = if (compact) @min(x[1], 34) else x[1] - 3;
        ui.small(at, d.y + 4, width, 18, if (compact) x[0][0..@min(x[0].len, 4)] else x[0], style.bright, x[2], x[3]);
        at += width + 3;
    }
    var buf: [Label.room + 8]u8 = undefined;
    var more: [Label.room + 40]u8 = undefined;
    var name: [32]u8 = undefined;
    const master = ui.master and ui.tab == .devices;
    const track = if (master) "Master" else s.title(s.open.strip, &buf);
    const says = switch (ui.tab) {
        .clip => if (s.time.front) Timeline.titleOf(s, track, &more) else if (s.at(s.open)) |c| style.print(&more, "{s} · {d} · {s}", .{ track, s.open.scene + 1, grid.clipName(c, &name) }) else style.print(&more, "{s} · {d}", .{ track, s.open.scene + 1 }),
        .devices, .canyon, .chrono => track,
        .chords, .tuning, .lyrics => "",
        .midi, .audio, .bounce, .versions, .mix => "",
    };
    g.text(.body, at + 8, d.y + 6, if (master) style.bright else grid.colorAt(s, s.open.strip), style.fit(says, style.body(d.x + d.w - 274 - at)));
    if (ui.tab == .midi) Ports.takeover(ui);
    if (ui.tab == .mix) ui.small(d.x + d.w - 266, d.y + 4, 96, 18, "OPEN MIXER", if (ui.view_locked) style.off else 0xf3bd79, false, .{ .mix = .window });
    if ((ui.tab == .clip or ui.tab == .devices) and !master and s.strip().sort() != .back) {
        const role = s.strip().stem;
        ui.small(d.x + d.w - 262, d.y + 4, 92, 18, if (role) |x| style.print(&buf, "ROLE {s}", .{std.ascii.upperString(&name, Streams.nameOf(x))}) else "NO ROLE", if (role != null) style.audio else style.off, false, .role);
    }
    style.arrow(g, d.x + d.w - 20, d.y + 13, true, style.dim);
    ui.hit(d.x + d.w - 34, d.y, 34, 25, .show_detail);
    const end = d.x + d.w;
    inline for (.{ Workspace.Pane.minimum, Workspace.Pane.restore, Workspace.Pane.maximum }, .{ "MIN", "SPLIT", "MAX" }, 0..) |p, label, i| {
        ui.small(end - 164 + @as(i32, i * 43), d.y + 4, 40, 18, label, style.teal, ui.workspace.pane == p, .{ .pane = p });
    }
    const mid = d.x + @divTrunc(d.w, 2);
    g.rect(mid - 42, d.y - 2, 84, 4, if (ui.drag == .split) style.teal else style.dim);
    ui.hit(d.x, d.y - 6, d.w, 10, .split);
}
/// Keep a single-click cut-off visible even in a locked performance view.
pub fn cvOff(ui: *Ui, x: i32, y: i32) bool {
    const hardware = ui.interface orelse return false;
    if (hardware.cv.armed == 0 and hardware.cv.probe == null and hardware.cv.tuning == null) return false;
    ui.small(x, y, 80, 18, "CV ALL OFF", style.red, true, .{ .wire = .{ .cv = .clear } });
    return true;
}
fn drawFoot(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const f = ui.areas().foot;
    var buf: [96]u8 = undefined;
    g.rect(f.x, f.y, f.w, f.h, style.panel);
    g.rect(f.x, f.y, f.w, 1, style.edge);
    ui.toggle(f.x + 8, f.y + 3, "BROWSER", ui.side and !Cables.active(ui), .show_browser);
    ui.toggle(f.x + 70, f.y + 3, "DETAIL", ui.low, .show_detail);
    const timing = ui.tab == .clip and ui.low and ui.roll.on and s.slot() != null and !ui.master;
    if (timing) ui.toggle(f.x + 180, f.y + 3, "TIMING", true, .{ .recall = .timing });
    const song_x = f.x + @as(i32, if (timing) 236 else 182);
    ui.toggle(song_x, f.y + 3, if (s.time.write_song) "SONG ON" else "SONG AUTO", s.time.write_song, .song_lanes);
    const launch_x = song_x + 78;
    var launch: [24]u8 = undefined;
    const launches = style.print(&launch, "LAUNCH {s}", .{s.quantize.words()});
    const message_x = launch_x + Screen.measure(.small, launches, 0) + 18;
    ui.toggle(f.x + 124, f.y + 3, "RECALL", ui.master or s.strip().sort().plays(), .{ .recall = .open });
    ui.toggle(launch_x, f.y + 3, launches, s.quantize != .bar, .quantize);
    const load = if (s.headroom.full)
        style.print(&buf, "{d}/{d}   HIGH LOAD · ADD PAUSED", .{ s.strips.items.len, Session.max_strips })
    else if (s.headroom.rt) |rt|
        style.print(&buf, "{d}/{d}   RT {d}%", .{ s.strips.items.len, Session.max_strips, (rt + 5) / 10 })
    else
        style.print(&buf, "{d}/{d}   audio {d:.1} %", .{ s.strips.items.len, Session.max_strips, ui.load * 100 });
    var right = f.x + f.w - 8 - Screen.measure(.small, load, 0);
    g.text(.small, right, f.y + 3, if (s.headroom.full) style.red else if (s.headroom.ease_graphics) style.cv else style.dim, load);
    right -= 84;
    ui.small(right, f.y + 1, 72, 18, "SETTINGS", if (ui.view_locked) style.off else style.audio, false, .{ .preferences = .open });
    right -= 54;
    ui.small(right, f.y + 1, 46, 18, "LOAD", style.teal, ui.profile.on, .show_load);
    if (ui.cvOff(right - 94, f.y)) right -= 94;
    var little: [32]u8 = undefined;
    if (Exports.brief(ui, &little)) |x| {
        const w = Screen.measure(.small, x, 0);
        right -= w + 18;
        g.text(.small, right, f.y + 3, if (ui.exports.job.?.live()) style.red else style.audio, x);
        ui.hit(right - 6, f.y, w + 12, f.h, .{ .tab = .bounce });
    }
    if (Ice.brief(ui, &little)) |x| {
        right -= 16 + Screen.measure(.small, x, 0);
        g.text(.small, right, f.y + 3, style.cv, x);
    }
    if (Streams.brief(ui, &little)) |x| {
        const w = Screen.measure(.small, x, 0);
        right -= w + 18;
        g.text(.small, right, f.y + 3, style.audio, x);
        ui.hit(right - 6, f.y, w + 12, f.h, .{ .apart = .show });
    }
    // Whoever forgets that they hear the record would mix the wrong thing.
    if (Versus.other(s)) {
        const x = "B: REFERENCE";
        const w = Screen.measure(.small, x, 0);
        right -= w + 18;
        g.text(.small, right, f.y + 3, style.cv, x);
        ui.hit(right - 6, f.y, w + 12, f.h, .{ .versus = .flip });
    }
    var more: [160]u8 = undefined;
    const says = if (ui.status.len > 0) ui.status else if (ui.controls_page.learning != null) Board.learning_hint else if (ui.view == .controls and !ui.map.on) Board.hint(ui) else if (s.trail.state == .on) Timeline.records(s, &more) else if (ui.map.on) "Map mode: click something blue, then move a control of your MIDI device. Delete takes the control away, Esc ends this." else if (ui.bay.of != null) Bay.hint(ui, s) else if (Discovery.visible(ui)) Discovery.hint else if (Nearby.visible(ui)) Nearby.hint else if (Maker.inSight(ui)) Maker.hint(ui) else if (ui.row.view.open(ui, s)) Row.View.hint(ui, s) else if (notes.gripHint(ui, s, &more)) |hint| hint else if (ui.tab == .midi and ui.low) "NOTES plays tracks, SYNC leads the song once EXT is on, MAP turns knobs. Drag the milliseconds until both sound together." else if (s.mix.preview) "Preview is active. MIX lets you keep, cancel or punch the open track into its clip." else if (Versus.hint(ui).len > 0) Versus.hint(ui) else if (ui.low and ui.tab == .mix) "Drag values to adjust them. Select a track above. PREVIEW auditions changes, STORE saves a scene, HEAR recalls it for comparison." else if (Wires.inSight(ui)) Wires.hint(ui) else if (ui.tab == .bounce and ui.low) (if (s.bounce.what() == .live) "Clips, knobs and keys go into the file as they are heard. Return starts and ends it, or a pedal: MAP." else "The song plays on while its copy goes into the files. Arrows choose and turn, Return starts, Esc cancels.") else if (Past.inSight(ui)) Past.hint(ui) else if (ui.control.active and ui.low and ui.tab == .clip) Control.hint(ui, s) else if (ui.focus == .tracker and ui.tracker.on and ui.low and ui.tab == .clip) Tracker.says(ui) else if (ui.focus == .score and ui.score.on and ui.low and ui.tab == .clip and s.slot() != null) Score.hint(ui, s) else if (ui.low and ui.tab == .canyon) Canyon.hint(ui) else if (ui.low and ui.tab == .chords) Chords.hint(ui, s) else if (Tunings.inSight(ui)) Tunings.hint(ui) else if (Verse.inSight(ui)) Verse.hint(ui) else if (ui.view_locked) "View locked. Use LOCKED or Option+Command+L to unlock." else if (ui.view == .dj) "Select a song and LOAD, or drop a file onto a deck. Drag to scratch, Shift-click to seek or clear a pad. Esc stops all decks." else if (ui.view == .lab) Lab.hint(ui, s) else if (ui.focus == .lane) "Draw it with the mouse. Double clicks set corners and take them away. 1 to 4 choose a tool, [ and ] a knob, and T the mode." else if (ui.focus == .takes) "Draw across a take to hear it there. Arrows choose a take and a section, U puts one into the other. S splits, J joins, L listens, X mutes, F keeps." else if (ui.view == .timeline and ui.focus != .notes) Timeline.hint(ui, s) else if (ui.tab == .clip and s.slot() != null) blk: {
        const n = s.slot().?;
        if (ui.focus == .notes and ui.low and clip.rolls(ui, s) and n.clip.sequencer)
            break :blk "TO NOTES makes the sequencer pattern editable. Drag a note's right edge to change its length.";
        const st = &n.clip.settings;
        break :blk style.print(&more, "{s} {s} · seed {d} · Space plays, Return launches, R records, N writes a new seed, Tab turns the page", .{ clip_engine.music.roots[st.root], clip_engine.music.catalog[st.scale].name, n.seed });
    } else "Drag instruments, effects and sounds from the left onto a track. A double click puts them on the open one.";
    g.text(.small, message_x, f.y + 3, if (ui.status.len > 0) style.cv else style.dim, style.fit(says, style.small(right - message_x - 12)));
}
fn toggle(ui: *Ui, x: i32, y: i32, label: []const u8, on: bool, action: Action) void {
    ui.screen.text(.small, x, y, if (on) style.bright else 0x5a6176, label);
    ui.hit(x - 4, y - 3, Screen.measure(.small, label, 0) + 8, foot_h, action);
}
/// What the mouse takes along, and where it would go.
fn drawCarried(ui: *Ui, s: *const Session) void {
    if (ui.drag != .carry or !ui.drag.carry.moved) return;
    const c = ui.drag.carry;
    const g = &ui.screen;
    var buf: [Label.room + 8]u8 = undefined;
    var small_buf: [64]u8 = undefined;
    const goal = ui.aim(s, c.what, c.x, c.y);
    if (goal) |to| {
        const color: u32 = if (to.fits) to.ink orelse style.bright else style.red;
        if (to.at.w <= 3 or to.at.h <= 3) g.rect(to.at.x, to.at.y, to.at.w, to.at.h, color) else {
            g.frame(to.at.x, to.at.y, to.at.w, to.at.h, color);
            g.frame(to.at.x + 1, to.at.y + 1, to.at.w - 2, to.at.h - 2, color);
        }
    }
    const name = switch (c.what) {
        .pick => |p| Browser.title(p, &small_buf),
        .module => |id| if (s.patch.find(id)) |m| m.title() else "",
        .bundle => |n| if (Session.Bundle.first(s, n)) |p| p.bundle.name.text() else "",
        .track => |i| if (i < s.strips.items.len) s.title(i, &buf) else "",
        .cell => |spot| if (s.at(spot)) |x| grid.clipName(x, small_buf[0..32]) else "",
        .block => |id| if (Session.Timeline.inside(s, id)) |x| grid.clipName(x, small_buf[0..32]) else "",
    };
    const color = switch (c.what) {
        .pick => |p| Browser.colorOf(p),
        .module => |id| if (s.patch.find(id)) |m| style.colorFor(m) else style.dim,
        .bundle => style.teal,
        .track => |i| grid.colorAt(s, @min(i, s.strips.items.len)),
        .cell => |spot| grid.colorAt(s, spot.strip),
        .block => |id| grid.colorAt(s, s.trackBy(id) orelse s.strips.items.len),
    };
    const says = style.fit(name, 26);
    const w = Screen.measure(.body, says, 0) + 20;
    g.rect(c.x + 8, c.y + 6, w, 20, style.raised);
    g.frame(c.x + 8, c.y + 6, w, 20, color);
    g.text(.body, c.x + 18, c.y + 9, style.bright, says);
}

test {
    _ = StageWindow;
    _ = EmeraldWindow;
    _ = MixerWindow;
    _ = RackWindow;
    _ = KnobKeys;
    _ = Touch;
    _ = @import("ui/tests.zig");
    _ = @import("ui/preferences_tests.zig");
    _ = @import("ui/reference_tests.zig");
    _ = @import("narrate_tests.zig");
    _ = @import("ui/dresser_tests.zig");
    _ = @import("ui/stacks.zig");
    _ = Packs;
    _ = @import("ui/tracker_tests.zig");
    _ = @import("ui/score_tests.zig");
    _ = @import("ui/chords_tests.zig");
    _ = @import("ui/tunings_tests.zig");
    _ = @import("ui/verse_tests.zig");
    _ = @import("sung.zig");
    _ = papers;
    _ = @import("ui/control_tests.zig");
    _ = @import("ui/courier_tests.zig");
    _ = @import("ui/synq_tests.zig");
    _ = @import("gamepad.zig");
    _ = Tools;
    _ = @import("ui/timeline_tests.zig");
    _ = @import("ui/pins_tests.zig");
    _ = @import("ui/map_tests.zig");
    _ = @import("ui/discovery_tests.zig");
    _ = @import("ui/nearby_tests.zig");
    _ = @import("ui/wheels_tests.zig");
    _ = @import("ui/automation_tests.zig");
    _ = @import("ui/files.zig");
    _ = @import("ui/bounce_tests.zig");
    _ = @import("ui/apart_tests.zig");
    _ = @import("ui/freeze_tests.zig");
    _ = @import("ui/luggage_tests.zig");
    _ = @import("ui/starling_tests.zig");
    _ = @import("slicer.zig");
    _ = @import("align.zig");
    _ = @import("ui/groups_tests.zig");
    _ = @import("ui/canyon_tests.zig");
    _ = @import("groovebox.zig");
    _ = @import("ui/versions_tests.zig");
    _ = @import("ui/finder_tests.zig");
    _ = @import("menus.zig");
    _ = @import("ui/stick_tests.zig");
    _ = @import("ui/bay_tests.zig");
    _ = @import("ui/cables_tests.zig");
    _ = @import("ui/reins_tests.zig");
    _ = @import("ui/presets_tests.zig");
    _ = @import("ui/zones_tests.zig");
    _ = @import("ui/wires_tests.zig");
    _ = @import("ui/bars_tests.zig");
    _ = @import("ui/treads_tests.zig");
    _ = @import("ui/gauge_tests.zig");
    _ = @import("ui/takes_tests.zig");
    _ = takes;
    _ = Lab;
    _ = Surfaces;
    _ = Maker;
    _ = @import("ui/script.zig");
    _ = @import("ui/shapes.zig");
    _ = @import("ui/bundles_tests.zig");
    _ = @import("ui/words_tests.zig");
    _ = @import("ui/lab_tests.zig");
    _ = @import("ui/pond_tests.zig");
    _ = @import("ui/pond_objects.zig");
    _ = @import("ui/dj_tests.zig");
    _ = @import("ui/workspace_tests.zig");
    _ = @import("ui/row_tests.zig");
    _ = @import("ui/favorites_tests.zig");
    _ = @import("ui/show_tests.zig");
    _ = @import("ui/show_backup_tests.zig");
    _ = @import("setlist.zig");
    _ = style;
    _ = grid;
}
