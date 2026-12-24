//! The window: its state, where its parts are, and what mouse and keys do. The
//! parts themselves are drawn by the files in `ui/`. Nothing here knows of the
//! window system, so tests and the picture command use it directly.
const std = @import("std");
const chrono = @import("clip");
const Screen = @import("screen.zig");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Midi = @import("midi.zig");
const Input = @import("input.zig");
const Sound = @import("sound.zig");
const Recorder = @import("recorder.zig");
const Label = @import("../rack/label.zig");
const Track = @import("../rack/track.zig");
const Module = @import("../rack/module.zig");
const Patch = @import("../rack/patch.zig");
const Drum = @import("../rack/drum.zig");
const drums = @import("drums");
const Plugin = Module.Plugin;
const style = @import("ui/style.zig");
const panel = @import("ui/panel.zig");
pub const Browser = @import("ui/browser.zig");
pub const grid = @import("ui/grid.zig");
pub const rack = @import("ui/rack.zig");
pub const clip = @import("ui/clip.zig");
pub const notes = @import("ui/notes.zig");
pub const devices = @import("ui/devices.zig");
const Area = style.Area;
const Ui = @This();

pub const View = enum { grid, rack };
pub const Tab = enum { clip, devices };
pub const Jack = struct { id: u32, output: bool, index: u8 };
pub const Setting = struct { id: u32, index: usize };
const Slot = struct { strip: usize, id: u32 };
/// Tracks are numbers here, and the number after the last one is the master.
pub const Action = union(enum) {
    play,
    record,
    tempo,
    lane,
    midi_in,
    midi_out,
    keyboard,
    view: View,
    tab: Tab,
    show_browser,
    show_detail,
    /// The edge between the clip or the devices and what is above them.
    split,

    search,
    forget,
    hear_files,
    fold: Browser.Fold,
    pick: Browser.Pick,
    add_folder,

    title: u32,
    remove: u32,
    /// Switches an effect off and on.
    power: u32,
    edit: u32,
    learn: Setting,
    /// Asks for a sound file, and plays the sound.
    sample: u32,
    hear: u32,
    knob: Setting,
    choice: struct { setting: Setting, by: i32 },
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
    /// The bare parts of a track in the mixer and in the device view.
    strip: usize,
    cell: Session.Spot,
    launch: Session.Spot,
    /// An audio track waits to record, or does not any more.
    arm: usize,
    /// What it records.
    source: struct { strip: usize, by: i32 },
    scene: usize,
    stop: usize,
    stop_all,
    slot: Slot,
    fader: u32,

    new_clip,
    open_sound,
    copy,
    delete,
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
    clip_end,
    /// Turns the piano roll on and off.
    roll,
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
    piano,
    warp: i32,
    tempo_times: Times,
    turn_clip: clip.Switch,
    fill_clip,
    clip_knob: clip.Handle,
    wave,
};
const Times = enum { half, double };
const Hit = struct { at: Area, action: Action };
/// What the mouse takes along.
pub const Carried = union(enum) { pick: Browser.Pick, module: u32, cell: Session.Spot, track: usize };
pub const Drag = union(enum) {
    none,
    /// The setting as a share of the way, before it snaps to a value.
    knob: struct { what: union(enum) { tempo, setting: Setting, fader: u32, clip: clip.Handle }, value: f32, x: i32, y: i32, way: f32 = 180 },
    carry: struct { what: Carried, x: i32, y: i32, moved: bool = false },
    /// One end is plugged in. The other follows the mouse.
    cable: struct { end: Jack, x: i32, y: i32 },
    rack: struct { x: i32, y: i32 },
    split: i32,
    /// The picture keeps its scale until the mouse lets go.
    length: clip.Scale,
    /// Sideways this moves through the clip, up and down it zooms.
    time: struct { tick: f64, y: i32 },
    slip: struct { from: i64, x: i32 },
    notes: notes.Grip,
    piano,
};
/// Where something goes that is let go of.
pub const Target = union(enum) {
    chain: struct { strip: usize, before: ?u32 = null },
    cell: Session.Spot,
    pad: Setting,
    sampler: u32,
    rack: struct { row: u8, before: ?u32 = null },
    /// A new track.
    fresh,
    /// In front of or behind another track.
    track: usize,
};
/// A target, the place that lights up for it, and whether it takes this.
const Goal = struct { to: Target, at: Area, fits: bool = true };
/// What the menus and the keys with a command key ask for.
pub const Command = enum { undo, redo, cut, copy, paste, all, duplicate, delete, rename, new_clip, midi_track, audio_track, return_track, browser, detail, search, page, tab, keyboard };
pub const Mods = struct { shift: bool = false, text: []const u8 = "" };
/// What only the window system can give.
pub const Wish = union(enum) { sample: u32, sound: Session.Spot, folder };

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
tab: Tab = .clip,
/// The device view shows the master instead of the open track.
master: bool = false,
/// What Delete, Duplicate and Rename are about.
focus: union(enum) { clip, track, device: u32, notes } = .clip,
typing: union(enum) { none, search, track: usize, clip: Session.Spot } = .none,
text: Label = .{},
/// The browser and the lower part can be put away.
side: bool = true,
low: bool = true,
/// How tall the lower part is, for the clip and for the devices.
tall: std.enums.EnumArray(Tab, i32) = .initFill(least_detail),
browser: Browser = .{},
grid_x: i32 = 0,
/// The first scene in sight.
scene: i32 = 0,
/// The first effect that each track shows, and the master.
slot_tops: [Session.max_strips + 1]usize = @splat(0),
/// What the wheel has turned since the last whole row.
turned: i32 = 0,
boxes: [Patch.max_modules]rack.Box = undefined,
box_count: usize = 0,
scroll_x: i32 = 0,
scroll_y: i32 = 0,
shown: [3 * Session.longest]devices.Shown = undefined,
shown_count: usize = 0,
device_x: i32 = 0,
device_end: i32 = 0,
patch_x: i32 = 0,
sight: clip.Sight = .{},
roll: notes.State = .{},
/// A copy of a clip, for Paste. Without one, Paste is about notes.
shelf: ?*Session.Slot = null,
/// The computer's keys play notes.
keys: struct { on: bool = false, octave: i32 = 4, velocity: u7 = 100, held: [note_keys.len]?u7 = @splat(null) } = .{},
/// The plugin whose own window should open, until the window system asks.
asked: ?u32 = null,
wants: ?Wish = null,
/// Without it, files are out of reach.
io: ?std.Io = null,
midi: ?*Midi = null,
input: ?*Input = null,
work: Track.Lister = .{},
/// Device problems and what did not work.
status: []const u8 = "",
/// The share of time that audio takes.
load: f32 = 0,
beats: f64 = 0,
const least_detail = 240;
const top_h = 44;
const foot_h = 20;
/// White and black keys from C upwards.
const note_keys = "awsedftgyhujkolp;";
const slowest = Session.slowest;
const fastest = Session.fastest;

/// Before the session goes.
pub fn deinit(ui: *Ui, s: *Session) void {
    ui.shelve(s, null);
    ui.screen.deinit();
    ui.browser.deinit(s.engine.alloc);
}
fn shelve(ui: *Ui, s: *Session, x: ?*Session.Slot) void {
    if (ui.shelf) |old| s.discard(old);
    ui.shelf = x;
}
/// Another project is open.
pub fn reset(ui: *Ui) void {
    ui.drag = .none;
    ui.typing = .none;
    ui.focus = .clip;
    ui.master = false;
    ui.status = "";
    inline for (.{ "scroll_x", "scroll_y", "grid_x", "scene", "device_x" }) |f| @field(ui, f) = 0;
    ui.slot_tops = @splat(0);
    // Another project can reuse the numbers of the last one's clips.
    ui.work.known = null;
    ui.sight = .{};
}

pub const Areas = struct { side: Area, main: Area, detail: Area, foot: Area };
pub fn areas(ui: *const Ui) Areas {
    const w = ui.screen.w;
    const h = ui.screen.h;
    const low: i32 = if (ui.low) std.math.clamp(ui.tall.get(ui.tab), least_detail, h - top_h - foot_h - 180) else 0;
    const left: i32 = if (ui.side) 232 else 0;
    const middle = h - top_h - foot_h - low;
    return .{
        .side = .{ .x = 0, .y = top_h, .w = left, .h = middle },
        .main = .{ .x = left, .y = top_h, .w = w - left, .h = middle },
        .detail = .{ .x = 0, .y = top_h + middle, .w = w, .h = low },
        .foot = .{ .x = 0, .y = h - foot_h, .w = w, .h = foot_h },
    };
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
fn plate(ui: *Ui, x: i32, y: i32, w: i32, h: i32, face: Screen.Face, label: []const u8, color: u32, lit: bool, action: Action) void {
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
pub fn say(ui: *Ui, result: anyerror!void) void {
    result catch |e| {
        ui.status = switch (e) {
            error.NoteLoop => "A notes cable cannot run in a circle.",
            error.AlreadyConnected => "These two are already connected.",
            error.TooManyModules => "The rack is full.",
            error.TooManyClips => "The track is full.",
            error.TooManyTracks => "There is no room for another track.",
            error.TooManyReturns => "Four returns are all there is room for.",
            error.TooManyCables => "No more notes cables fit into this jack.",
            error.PluginMissing => "This plug-in is not installed any more.",
            error.NotASound => "This file has no sound that Symbiosis can read.",
            error.Plugin => "This plug-in did not start.",
            error.NeedsMidi => "This needs a MIDI track.",
            error.NeedsAudio => "This needs an audio track.",
            error.NeedsSound => "Drop a sound here, from the browser or the Finder.",
            error.NeedsDrum => "Only drum synths and sounds go on a pad.",
            error.NeedsRack => "This is a part for the rack. Drop it there and connect it with cables.",
            error.NoClips => "Returns and the master have no clips.",
            error.NoCopy => "This cannot be duplicated.",
            error.NoClipboard => "Only clips and notes can be copied. Duplicate works for tracks and devices, too.",
            error.LastTrack => "The last track stays.",
            error.NoSource => "Choose what this track records: FROM, in its device view.",
            error.NoInput => if (ui.input) |x| (if (x.text().len > 0) x.text() else "The audio input is starting. Try again in a moment.") else "Nothing comes in from outside.",
            error.Recording => "This is still being recorded.",
            else => Project.explain(e),
        };
    };
}
/// The state after a gesture can be returned to.
fn mark(ui: *Ui, s: *Session) void {
    s.history.mark(s) catch |e| ui.say(e);
}
/// Opens a track, or the master.
pub fn select(ui: *Ui, s: *Session, i: usize) void {
    ui.master = i == s.strips.items.len;
    ui.device_x = 0;
    if (!ui.master) s.show(.{ .strip = i, .scene = s.open.scene });
    if (ui.view == .grid) grid.reveal(ui, s);
}
/// Shows a module wherever it can be seen.
fn show(ui: *Ui, s: *Session, id: u32) void {
    ui.focus = .{ .device = id };
    if (ui.view == .rack) rack.reveal(ui, s, id);
    if (s.chainOf(id)) |i| if (i != devices.strip(ui, s)) ui.select(s, i);
    ui.tab = .devices;
    devices.reveal(ui, s, id);
}
fn carry(ui: *Ui, what: Carried, x: i32, y: i32) void {
    ui.drag = .{ .carry = .{ .what = what, .x = x, .y = y } };
}

pub fn down(ui: *Ui, s: *Session, x: i32, y: i32, clicks: usize) void {
    ui.status = "";
    ui.finish(s, true);
    const h = ui.over(x, y) orelse return;
    const twice = clicks > 1;
    // Notes come and go with every second click.
    const even = clicks % 2 == 0;
    switch (h.action) {
        .play => s.toggle(),
        .record => ui.say(s.record()),
        .tempo => ui.turn(.tempo, (@as(f32, @floatFromInt(s.engine.tempo.load(.monotonic))) - slowest) / (fastest - slowest), x, y, 180),
        .lane => {
            s.nextLane();
            notes.center(ui, s);
        },
        .midi_in => if (ui.midi) |m| m.nextInput(),
        .midi_out => if (ui.midi) |m| m.nextOutput(),
        .keyboard => ui.perform(s, .keyboard),
        .view => |v| ui.visit(s, v),
        .tab => |t| ui.tab = t,
        .show_browser => ui.side = !ui.side,
        .show_detail => ui.low = !ui.low,
        .split => ui.drag = .{ .split = y },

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

        .title => |id| {
            ui.focus = .{ .device = id };
            if (ui.view == .rack) if (s.stripOf(id)) |i| if (i != s.open.strip or ui.master) ui.select(s, i);
            ui.carry(.{ .module = id }, x, y);
        },
        .remove => |id| ui.say(s.removeModule(id)),
        .power => |id| if (s.patch.find(id)) |m| m.off.store(!m.off.load(.monotonic), .monotonic),
        .edit => |id| ui.asked = id,
        .learn => |k| if (s.patch.find(k.id)) |m| {
            const p = m.state.plugin;
            p.learn(k.index - Plugin.first_knob);
            if (p.learning != null) ui.status = "Now move a control in the plug-in's own window.";
        },
        .sample => |id| ui.wants = .{ .sample = id },
        .hear => |id| if (s.patch.find(id)) |m| {
            const to = s.patch.find(m.parent) orelse m;
            _ = to.poked.fetchOr(@as(u32, 1) << @intCast(m.pad), .monotonic);
        },
        .knob => |k| if (s.patch.find(k.id)) |m| {
            const p = &Module.describe(m.kind).params[k.index];
            if (twice) return m.set(k.index, p.initial);
            ui.turn(.{ .setting = k }, style.share(p, m.get(k.index)), x, y, 180);
        },
        .choice => |c| if (s.patch.find(c.setting.id)) |m| {
            const n: i32 = @intCast(Module.describe(m.kind).params[c.setting.index].labels.?.len);
            m.set(c.setting.index, @mod(m.get(c.setting.index) + c.by, n));
            s.balance();
        },
        .pad => |p| if (s.patch.find(p.id)) |m| {
            m.chosen = @intCast(p.index);
            _ = m.poked.fetchOr(@as(u32, 1) << @intCast(p.index), .monotonic);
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
        .remove_track => |i| ui.say(ui.removeTrack(s, i)),
        .header => |i| {
            ui.select(s, i);
            ui.focus = .track;
            ui.tab = .devices;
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
                ui.tab = .clip;
                ui.carry(.{ .cell = spot }, x, y);
            } else if (twice) ui.fill(s, spot);
        },
        .launch => |spot| ui.say(s.press(spot)),
        .arm => |i| {
            const strip = &s.strips.items[i];
            strip.armed = !strip.armed;
            s.arm();
            if (!strip.armed or Recorder.source(s, i) != .none) return;
            ui.select(s, i);
            ui.low = true;
            ui.tab = .devices;
            ui.say(error.NoSource);
        },
        .source => |c| {
            ui.say(Recorder.nextSource(s, c.strip, c.by));
            if (Recorder.source(s, c.strip) == .input) ui.status = "MONITOR lets you hear it. Auto does so while the track is armed. Without headphones it may howl.";
        },
        .scene => |i| {
            s.show(.{ .strip = s.open.strip, .scene = i });
            s.launchScene(i);
        },
        .stop => |i| s.stop(i),
        .stop_all => for (0..s.strips.items.len) |i| s.stop(i),
        .slot => |q| {
            if (q.strip != devices.strip(ui, s)) ui.select(s, q.strip);
            ui.show(s, q.id);
            if (twice) ui.visit(s, .rack) else ui.carry(.{ .module = q.id }, x, y);
        },
        .fader => |id| if (s.patch.find(id)) |m| {
            const p = &Module.describe(m.kind).params[0];
            if (twice) return m.set(0, p.initial);
            ui.turn(.{ .fader = id }, grid.height(p, m.get(0)), x, y, @floatFromInt(grid.way(ui)));
        },

        .new_clip, .open_sound => ui.fill(s, s.open),
        .copy => ui.say(s.copyClip()),
        .delete => s.removeClip(),
        .voice => |i| s.toggleLane(i),
        .style => |by| s.nextStyle(by),
        .seed => s.newSeed(),
        .part => s.nextPart(),
        .take => |i| s.nextTake(i),
        .sequencer => s.toggleSequencer(),
        .snap => s.snap = !s.snap,
        .clear => s.clearPlayed(),
        .longer => |by| s.setLength(clip.steps(s) + by),
        .times => |t| s.setLength(if (t == .half) @divTrunc(clip.steps(s), 2) else clip.steps(s) * 2),
        .ruler => if (twice) {
            ui.sight.zoom = 1;
        } else {
            ui.drag = .{ .time = .{ .tick = clip.scale(ui, s).tickAt(x), .y = y } };
        },
        .clip_end => {
            // Asked before the mouse holds the end, for then it stays.
            const k = clip.scale(ui, s);
            ui.drag = .{ .length = k };
        },
        .roll => ui.unroll(s, !ui.roll.on),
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
        .freeze => {
            notes.freeze(ui, s);
            notes.center(ui, s);
        },
        .notes => notes.touch(ui, s, x, y, even),
        .note => |i| notes.grab(ui, s, i, .move, x, y, even),
        .note_end => |i| notes.grab(ui, s, i, .stretch, x, y, even),
        .velocity => |i| notes.grab(ui, s, i, .velocity, x, y, false),
        .piano => {
            ui.focus = .notes;
            ui.drag = .piano;
            notes.press(ui, s, y);
        },
        .warp => |by| clip.nextWarp(s, by),
        .tempo_times => |t| if (s.sound()) |c| clip.set(s, .tempo, @intCast(if (t == .half) c.tempo / 2 else c.tempo * 2)),
        .turn_clip => |what| clip.flip(s, what),
        .fill_clip => clip.fill(s),
        .clip_knob => |k| if (s.sound()) |c| {
            const p = clip.handles.getPtrConst(k);
            if (twice) return clip.set(s, k, if (k == .tempo and c.sound != null) @intFromFloat(@round(c.sound.?.tempo * 100)) else p.initial);
            ui.turn(.{ .clip = k }, style.share(p, clip.valueOf(c, k)), x, y, 180);
        },
        .wave => if (s.sound()) |c| {
            ui.drag = .{ .slip = .{ .from = c.from, .x = x } };
        },
    }
}
fn turn(ui: *Ui, what: @FieldType(@FieldType(Drag, "knob"), "what"), value: f32, x: i32, y: i32, way: f32) void {
    ui.drag = .{ .knob = .{ .what = what, .value = value, .x = x, .y = y, .way = way } };
}
/// Up and right both turn a knob clockwise.
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    switch (ui.drag) {
        .none => {},
        .knob => |*k| {
            const way = k.way * @as(f32, if (ui.fine) 10 else 1);
            const dx = if (k.what == .fader) 0 else x - k.x;
            k.value = std.math.clamp(k.value + @as(f32, @floatFromInt(dx - (y - k.y))) / way, 0, 1);
            k.x = x;
            k.y = y;
            switch (k.what) {
                .tempo => s.engine.tempo.store(@intFromFloat(@round(slowest + k.value * (fastest - slowest))), .monotonic),
                .setting => |w| if (s.patch.find(w.id)) |m| m.set(w.index, style.valueAt(&Module.describe(m.kind).params[w.index], k.value)),
                .fader => |id| if (s.patch.find(id)) |m| m.set(0, grid.levelAt(&Module.describe(m.kind).params[0], k.value)),
                .clip => |h| clip.set(s, h, style.valueAt(clip.handles.getPtrConst(h), k.value)),
            }
        },
        .carry => |*c| {
            c.moved = c.moved or @abs(x - c.x) + @abs(y - c.y) > 4;
            if (c.moved) {
                c.x = x;
                c.y = y;
            }
        },
        .cable => |*c| {
            c.x = x;
            c.y = y;
        },
        .rack => |*d| {
            rack.scroll(ui, s, d.x - x, d.y - y);
            d.x = x;
            d.y = y;
        },
        .split => |*from| {
            // The edge stays under the mouse, also when it cannot go on.
            const before = ui.areas().detail.h;
            ui.tall.set(ui.tab, before + from.* - y);
            ui.tall.set(ui.tab, ui.areas().detail.h);
            from.* -= ui.areas().detail.h - before;
        },
        .length => |k| s.setLength(@intFromFloat(@round(k.tickAt(x) / Track.ticks_per_step))),
        .time => |*d| {
            clip.zoom(ui, s, x, @exp(@as(f64, @floatFromInt(y - d.y)) / 60));
            // What was taken hold of stays under the mouse.
            clip.scroll(ui, s, (d.tick - clip.scale(ui, s).tickAt(x)) / Track.ticks_per_step);
            d.y = y;
        },
        .notes => notes.move(ui, s, x, y),
        .piano => notes.press(ui, s, y),
        .slip => |d| clip.slip(s, d.from - @as(i64, @intFromFloat(@as(f64, @floatFromInt(x - d.x)) * clip.framesPer(ui, s) * @as(f64, if (s.sound() != null and s.sound().?.reverse) -1 else 1)))),
    }
}
pub fn up(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const was = ui.drag;
    ui.drag = .none;
    switch (was) {
        .cable => |c| if (ui.over(x, y)) |h| if (h.action == .jack) {
            const j = h.action.jack;
            // Letting go where the cable began leaves it unplugged.
            if (!std.meta.eql(j, c.end)) if (rack.between(s, c.end, j)) |cable| ui.say(s.connect(cable)) else {
                ui.status = "These two do not fit together.";
            };
        },
        .carry => |c| if (c.moved) {
            if (ui.aim(s, c.what, x, y)) |goal| ui.say(ui.deliver(s, c.what, goal.to));
        } else if (c.what == .pick and c.what.pick == .file) ui.listen(s, c.what.pick.file.path),
        .notes => |g| notes.drop(ui, s, g.how),
        .piano => notes.letGo(ui, s),
        else => {},
    }
    ui.mark(s);
}
/// The mouse holds nothing any more, whatever it did.
fn empty(ui: *Ui, s: *Session) void {
    notes.letGo(ui, s);
    ui.drag = .none;
}
/// Shows the piano roll, which likes some room, or all four lanes.
pub fn unroll(ui: *Ui, s: *Session, on: bool) void {
    ui.roll.on = on;
    ui.focus = if (on) .notes else .clip;
    if (on and ui.tall.get(.clip) == least_detail) ui.tall.set(.clip, 360) else if (!on and ui.tall.get(.clip) == 360) ui.tall.set(.clip, least_detail);
    notes.center(ui, s);
    if (ui.view == .grid) grid.reveal(ui, s);
}

const Cargo = enum { file, synth, instrument, device, effect, part, clip, track };
fn cargoOf(s: *const Session, what: Carried) Cargo {
    const item: Session.Item = switch (what) {
        .cell => return .clip,
        .track => return .track,
        .pick => |p| switch (p) {
            .file => return .file,
            .item => |i| i,
        },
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
/// Where something would go if it were let go of here.
pub fn aim(ui: *Ui, s: *const Session, what: Carried, x: i32, y: i32) ?Goal {
    const cargo = cargoOf(s, what);
    const h = ui.over(x, y) orelse return null;
    const a = ui.areas();
    if (cargo == .file or cargo == .synth) if (h.action == .pad) return .{ .to = .{ .pad = h.action.pad }, .at = h.at };
    if (cargo == .file) if (moduleOf(h.action)) |id| if (s.patch.find(id)) |m| if (Session.sampler(m) != null) {
        return .{ .to = if (m.parent != 0) .{ .pad = .{ .id = m.parent, .index = m.pad } } else .{ .sampler = id }, .at = h.at };
    };
    const carries = cargo == .clip or cargo == .track;
    if (ui.low and a.detail.has(x, y)) {
        if (carries) return null;
        const i = devices.strip(ui, s);
        if (ui.tab == .clip) return if (cargo == .file and !ui.master and s.strip().sort() == .audio) .{ .to = .{ .cell = s.open }, .at = clip.roll(ui, s) } else ui.onto(s, cargo, i);
        const role: Session.Item.Role = switch (cargo) {
            .effect => .effect,
            .device => .device,
            else => return ui.onto(s, cargo, i),
        };
        const g = devices.gap(ui, s, role, x);
        return .{ .to = .{ .chain = .{ .strip = i, .before = g.before } }, .at = .{ .x = g.x, .y = a.detail.y + 28, .w = 3, .h = a.detail.h - 34 }, .fits = role == .effect or plays(s, i) };
    }
    if (!a.main.has(x, y)) return null;
    if (ui.view == .rack) {
        if (carries) return null;
        const g = rack.gap(ui, s, x, y);
        return .{ .to = .{ .rack = .{ .row = g.row, .before = g.before } }, .at = .{ .x = g.x - 1, .y = a.main.y + 4 - ui.scroll_y + @as(i32, g.row) * rack.step, .w = 3, .h = rack.row_h } };
    }
    switch (h.action) {
        .fresh, .add_track => if (!carries and what != .module) return .{ .to = .fresh, .at = grid.free(ui, s), .fits = cargo != .part },
        .cell, .launch => |spot| {
            const sort = s.strips.items[spot.strip].sort();
            if (cargo == .clip) return .{ .to = .{ .cell = spot }, .at = grid.cellAt(ui, s, spot), .fits = s.at(spot) == null and sort == s.strips.items[what.cell.strip].sort() };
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
    const i = for (0..s.strips.items.len + 1) |i| {
        if (grid.column(ui, s, i).has(x, y)) break i;
    } else return null;
    if (cargo == .track) {
        const to = if (i < s.strips.items.len) i else return null;
        return .{ .to = .{ .track = to }, .at = grid.column(ui, s, i), .fits = (s.strips.items[to].sort() == .back) == (s.strips.items[what.track].sort() == .back) };
    }
    if (cargo == .clip) return null;
    return ui.onto(s, cargo, i);
}
fn plays(s: *const Session, i: usize) bool {
    return i < s.strips.items.len and s.strips.items[i].sort() == .midi;
}
/// The end of a track, or the place of its instrument.
fn onto(ui: *Ui, s: *const Session, cargo: Cargo, i: usize) Goal {
    const fits = switch (cargo) {
        .effect => true,
        .file => i < s.strips.items.len and s.strips.items[i].sort() != .back,
        .part, .clip, .track => false,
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
        .sample, .hear, .title, .remove, .power => |id| id,
        .knob => |k| k.id,
        .choice => |c| c.setting.id,
        .jack => |j| j.id,
        else => null,
    };
}
fn deliver(ui: *Ui, s: *Session, what: Carried, to: Target) !void {
    switch (what) {
        .pick => |p| switch (p) {
            .file => |f| try ui.receive(s, &.{f.path}, to),
            .item => |item| try ui.give(s, item, to),
        },
        .cell => |from| if (to == .cell) {
            const c = s.at(from) orelse return;
            if (ui.twin) try s.putClip(to.cell, c) else try s.moveClip(from, to.cell);
        },
        .track => |from| if (to == .track) s.moveStrip(from, to.track),
        .module => |id| switch (to) {
            .rack => |r| s.moveModule(id, r.row, r.before),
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
/// Puts something from the browser where it was let go of.
fn give(ui: *Ui, s: *Session, item: Session.Item, to: Target) !void {
    switch (to) {
        .pad => |p| {
            const kind = if (item == .kind) Module.synthOf(item.kind) else null;
            try s.setPad(p.id, @intCast(p.index), kind orelse return error.NeedsDrum);
            s.patch.find(p.id).?.chosen = @intCast(p.index);
        },
        .rack => |r| {
            const m = try s.loose(devices.strip(ui, s), item, r.row);
            if (item != .voice) s.moveModule(m.id, r.row, r.before);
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
            const m = try s.load(c.strip, item, c.before);
            if (c.strip != devices.strip(ui, s)) ui.select(s, c.strip);
            // Drawing brings them back to the last ones.
            ui.slot_tops[c.strip] = Session.longest;
            ui.show(s, m.id);
        },
        .cell => |spot| try ui.give(s, item, .{ .chain = .{ .strip = spot.strip } }),
        .sampler, .track => {},
    }
}
/// A double click puts something on the open track.
fn put(ui: *Ui, s: *Session, p: Browser.Pick) !void {
    const i = devices.strip(ui, s);
    switch (p) {
        .file => |f| try ui.receive(s, &.{f.path}, if (i < s.strips.items.len and s.strips.items[i].sort() != .back) .{ .chain = .{ .strip = i } } else .fresh),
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
/// The shorter of the two rows in sight, for a new module.
fn spare(ui: *Ui, s: *const Session) u8 {
    var ends: [Session.rows]i32 = @splat(0);
    rack.place(ui, s);
    for (ui.boxes[0..ui.box_count]) |b| ends[b.row] = b.x + b.w;
    const top: usize = @intCast(std.math.clamp(@divTrunc(ui.scroll_y + rack.row_h / 2, rack.step), 0, Session.rows - 2));
    return @intCast(if (ends[top + 1] < ends[top]) top + 1 else top);
}

/// Sounds from the browser or from the Finder. A pad takes any of them, and the
/// pads after it the next. On an audio track they lie one below the other.
pub fn receive(ui: *Ui, s: *Session, paths: []const []const u8, to: Target) !void {
    const io = ui.io orelse return;
    switch (to) {
        .sampler => |id| try ui.loadSample(s, id, paths[0]),
        .pad => |p| for (paths, p.index..) |path, i| {
            if (i == Drum.pads) break;
            try ui.fillPad(s, p.id, @intCast(i), path);
        },
        .cell => |spot| {
            if (s.strips.items[spot.strip].sort() != .audio) return error.NeedsAudio;
            for (paths, spot.scene..) |path, scene| {
                if (scene == Session.scenes) return error.TooManyClips;
                try s.addSound(.{ .strip = spot.strip, .scene = scene }, try Sound.open(s.engine.alloc, path));
            }
            s.show(spot);
            ui.master = false;
            ui.focus = .clip;
            ui.tab = .clip;
        },
        .chain => |c| {
            if (c.strip >= s.strips.items.len) return error.NoClips;
            switch (s.strips.items[c.strip].sort()) {
                .back => return error.NoClips,
                .audio => {
                    const clips = &s.strips.items[c.strip].clips;
                    const from = if (c.strip == s.open.strip) s.open.scene else 0;
                    const scene = for (0..Session.scenes) |k| {
                        if (clips[(from + k) % Session.scenes] == null) break (from + k) % Session.scenes;
                    } else return error.TooManyClips;
                    try ui.receive(s, paths, .{ .cell = .{ .strip = c.strip, .scene = scene } });
                },
                .midi => {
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
        .track => {},
    }
}
fn settle(ui: *Ui, m: *Module, x: Sound.Loaded) void {
    Session.setSample(m, x.own);
    if (x.cut) ui.status = "This file is too long. Its beginning was loaded.";
}
/// Loads a sound file into a sampler. It becomes a new one, so that the old one
/// can come back.
pub fn loadSample(ui: *Ui, s: *Session, id: u32, path: []const u8) !void {
    const m = s.patch.find(id) orelse return;
    if (Session.sampler(m) == null) return;
    const x = try Sound.read(ui.io orelse return, s.engine.alloc, path);
    errdefer x.own.destroy();
    ui.settle(try s.renew(id), x);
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
/// Called again and again. True if there is something new to see.
pub fn tick(ui: *Ui, s: *Session) bool {
    // What was played waits while the mouse holds notes.
    var changed = ui.drag != .notes and s.collect();
    if (ui.input) |x| {
        const old = x.text();
        if (x.tick(s.listens())) {
            changed = true;
            // A hint stays if there is nothing to say.
            if (x.text().len > 0 or ui.status.ptr == old.ptr) ui.status = x.text();
        }
        s.inputs = x.channels();
    }
    if (ui.browser.plugins.tick()) changed = true;
    if (Recorder.follow(s)) {
        changed = true;
        ui.mark(s);
    }
    if (s.recorder.trouble != null) {
        s.recorder.trouble = null;
        ui.status = "The disk took no more of the recording. It is only here until the project is closed.";
    }
    return changed;
}
/// Files from the Finder.
pub fn drop(ui: *Ui, s: *Session, x: i32, y: i32, paths: []const []const u8) void {
    ui.status = "";
    // Only its kind counts.
    const some = Browser.Pick{ .file = &.{ .path = paths[0], .name = "" } };
    if (ui.aim(s, .{ .pick = some }, x, y)) |goal| ui.say(ui.receive(s, paths, goal.to)) else {
        ui.status = "Drop sounds on a track, on a pad or on a sampler.";
    }
    ui.mark(s);
}
/// Plays a file from the browser.
fn listen(ui: *Ui, s: *Session, path: []const u8) void {
    if (!ui.browser.hear) return;
    s.engine.preview.give(Sound.begin(s.engine.alloc, path, 30) catch |e| return ui.say(e));
}
/// An empty place gets what its track plays.
fn fill(ui: *Ui, s: *Session, spot: Session.Spot) void {
    switch (s.strips.items[spot.strip].sort()) {
        .audio => ui.wants = .{ .sound = spot },
        else => {
            s.newClip(spot) catch |e| return ui.say(e);
            ui.tab = .clip;
        },
    }
}
fn addTrack(ui: *Ui, s: *Session, kind: Session.Kind) void {
    const i = s.addTrack(kind) catch |e| return ui.say(e);
    ui.select(s, i);
    ui.focus = .track;
    ui.tab = .devices;
}
fn removeTrack(ui: *Ui, s: *Session, i: usize) !void {
    if (i >= s.strips.items.len) return;
    try s.removeStrip(i);
    ui.master = false;
    grid.scroll(ui, s, 0, 0);
}
/// Turns to the grid or to the rack, which opens at the open track.
fn visit(ui: *Ui, s: *Session, to: View) void {
    if (ui.view == to) return;
    ui.view = to;
    ui.empty(s);
    if (to == .rack) {
        rack.home(ui, s);
        if (ui.focus == .device) rack.reveal(ui, s, ui.focus.device);
    } else grid.reveal(ui, s);
}

pub fn wheel(ui: *Ui, s: *Session, x: i32, y: i32, dx: i32, dy: i32) void {
    const a = ui.areas();
    // Drawing brings back what went too far.
    if (a.side.has(x, y)) ui.browser.top += dy else if (a.main.has(x, y)) {
        if (ui.view == .rack) rack.scroll(ui, s, dx, dy) else grid.wheel(ui, s, x, y, dx, dy);
    } else if (a.detail.has(x, y)) {
        if (ui.tab == .clip) clip.wheel(ui, s, dx, dy) else devices.scroll(ui, s, if (@abs(dx) > @abs(dy)) dx else dy);
    }
    // What the mouse holds comes along.
    if (ui.drag == .notes) notes.move(ui, s, ui.drag.notes.to_x, ui.drag.notes.to_y);
}
/// Two fingers that move apart, or the wheel with the Command key.
pub fn zoom(ui: *Ui, s: *const Session, x: i32, y: i32, by: f64) void {
    if (ui.areas().detail.has(x, y) and ui.tab == .clip) clip.zoom(ui, s, x, by);
}

/// Ends typing. What was typed counts, unless somebody thought better of it.
fn finish(ui: *Ui, s: *Session, keep: bool) void {
    const was = ui.typing;
    ui.typing = .none;
    if (!keep) return;
    switch (was) {
        .none, .search => {},
        .track => |i| if (i < s.strips.items.len) {
            s.strips.items[i].name = ui.text;
        },
        .clip => |spot| if (spot.strip < s.strips.items.len) if (s.at(spot)) |c| {
            c.name = ui.text;
        },
    }
}
/// A key while something is typed. The others wait.
fn write(ui: *Ui, s: *Session, ch: u16, text: []const u8) void {
    switch (ch) {
        '\r', '\t', 3 => return ui.finish(s, true),
        0x1b => {
            if (ui.typing == .search) ui.browser.search_len = 0;
            return ui.finish(s, false);
        },
        else => {},
    }
    if (ui.typing == .search) {
        const b = &ui.browser;
        if (ch == 0x7f) b.search_len -|= 1 else for (text) |c| if (c >= ' ' and c < 0x7f and b.search_len < b.search.len) {
            b.search[b.search_len] = c;
            b.search_len += 1;
        };
        return ui.say(Browser.look(ui, s));
    }
    if (ch == 0x7f) {
        var n = ui.text.len;
        while (n > 0) {
            n -= 1;
            if (ui.text.bytes[n] & 0xc0 != 0x80) break;
        }
        ui.text = .from(ui.text.bytes[0..n]);
    } else if (ch < 0xf700) {
        var buf: [2 * Label.room]u8 = undefined;
        ui.text = .from(style.print(&buf, "{s}{s}", .{ ui.text.text(), text }));
    }
}
pub fn key(ui: *Ui, s: *Session, ch: u16, mods: Mods) bool {
    ui.status = "";
    defer ui.mark(s);
    if (ui.typing != .none) {
        ui.write(s, ch, mods.text);
        return true;
    }
    if (ui.keys.on and ui.play(s, ch)) return true;
    switch (ch) {
        '\t' => ui.perform(s, if (mods.shift) .tab else .page),
        // Backwards, as some systems write it.
        0x19 => ui.perform(s, .tab),
        '\r', 3 => ui.say(s.press(s.open)),
        ' ' => s.toggle(),
        'r', 'R' => ui.say(s.record()),
        'n', 'N' => s.newSeed(),
        'm', 'M' => ui.perform(s, .keyboard),
        '[' => s.nextStyle(-1),
        ']' => s.nextStyle(1),
        0x7f, 0xf728 => ui.perform(s, .delete),
        0x1b => {
            ui.empty(s);
            notes.none(s);
            if (ui.focus == .notes) ui.focus = .clip;
        },
        0xf700, 0xf701 => ui.arrow(s, 0, if (ch == 0xf700) -1 else 1, mods.shift),
        0xf702, 0xf703 => ui.arrow(s, if (ch == 0xf702) -1 else 1, 0, mods.shift),
        else => return false,
    }
    return true;
}
/// In the piano roll the arrows move notes, with Shift by octaves. In the grid
/// they go to another place.
fn arrow(ui: *Ui, s: *Session, right: i32, below: i32, far: bool) void {
    if (ui.focus != .notes or !clip.rolls(ui, s)) return ui.step(s, right, below);
    notes.nudge(ui, s, right, if (far) -12 * below else -below);
}
/// Lets a note key go.
pub fn release(ui: *Ui, s: *Session, ch: u16) void {
    const i = keyAt(ch) orelse return;
    const pitch = ui.keys.held[i] orelse return;
    ui.keys.held[i] = null;
    _ = s.engine.typed.push(.{ .time = Midi.now(), .on = false, .pitch = pitch, .velocity = 0 });
}
/// Lets them all go, when the window is not in front any more.
pub fn letGo(ui: *Ui, s: *Session) void {
    for (note_keys) |c| ui.release(s, c);
    notes.letGo(ui, s);
}
fn keyAt(ch: u16) ?usize {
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
            k.held[i] = pitch;
            _ = s.engine.typed.push(.{ .time = Midi.now(), .on = true, .pitch = pitch, .velocity = k.velocity });
        },
    }
    return true;
}
/// Goes to another place of the grid.
fn step(ui: *Ui, s: *Session, right: i32, below: i32) void {
    ui.master = false;
    ui.focus = .clip;
    const n: i32 = @intCast(s.strips.items.len);
    s.show(.{
        .strip = @intCast(std.math.clamp(@as(i32, @intCast(s.open.strip)) + right, 0, n - 1)),
        .scene = @intCast(std.math.clamp(@as(i32, @intCast(s.open.scene)) + below, 0, Session.scenes - 1)),
    });
    if (ui.view == .grid) grid.reveal(ui, s);
}
pub fn command(ui: *Ui, s: *Session, what: Command) void {
    ui.status = "";
    ui.finish(s, true);
    ui.perform(s, what);
    ui.mark(s);
}
fn perform(ui: *Ui, s: *Session, what: Command) void {
    const alloc = s.engine.alloc;
    switch (what) {
        .undo, .redo => {
            ui.empty(s);
            const done = (if (what == .undo) s.history.undo(s) else s.history.redo(s)) catch |e| return ui.say(e);
            if (!done) ui.status = if (what == .undo) "There is nothing to undo." else "There is nothing to redo.";
            if (ui.focus == .device and s.patch.find(ui.focus.device) == null) ui.focus = .track;
        },
        .cut, .copy => switch (ui.focus) {
            .notes => if (notes.copy(ui, s)) {
                ui.shelve(s, null);
                if (what == .cut) notes.erase(s);
            },
            .clip => if (s.at(s.open)) |c| {
                ui.shelve(s, s.twin(c) catch |e| return ui.say(e));
                if (what == .cut) s.removeClip();
            },
            .track, .device => ui.say(error.NoClipboard),
        },
        .paste => if (ui.shelf) |c| {
            ui.say(s.putClip(s.open, c));
            ui.master = false;
            ui.focus = .clip;
        } else if (clip.rolls(ui, s)) {
            ui.focus = .notes;
            notes.paste(ui, s);
        },
        .all => if (clip.rolls(ui, s)) {
            ui.focus = .notes;
            notes.all(s);
        },
        .duplicate => switch (ui.focus) {
            .notes => notes.duplicate(ui, s),
            .clip => ui.say(s.copyClip()),
            .track => if (ui.master) ui.say(error.NoCopy) else ui.say(Project.copyTrack(alloc, s, s.open.strip)),
            .device => |id| ui.say(ui.copyDevice(s, id)),
        },
        .delete => switch (ui.focus) {
            .notes => notes.erase(s),
            .clip => s.removeClip(),
            .track => if (!ui.master) ui.say(ui.removeTrack(s, s.open.strip)),
            .device => |id| {
                ui.say(s.removeModule(id));
                ui.focus = .track;
            },
        },
        .rename => if ((ui.focus == .clip or ui.focus == .notes) and s.at(s.open) != null) {
            ui.typing = .{ .clip = s.open };
            ui.text = s.at(s.open).?.name;
        } else if (!ui.master) {
            ui.typing = .{ .track = s.open.strip };
            ui.text = s.strip().name;
        },
        .new_clip => ui.fill(s, s.open),
        .midi_track => ui.addTrack(s, .midi),
        .audio_track => ui.addTrack(s, .audio),
        .return_track => ui.addTrack(s, .back),
        .browser => ui.side = !ui.side,
        .detail => ui.low = !ui.low,
        .search => {
            ui.side = true;
            ui.typing = .search;
        },
        .page => ui.visit(s, if (ui.view == .rack) .grid else .rack),
        .tab => {
            ui.low = true;
            ui.tab = if (ui.tab == .clip) .devices else .clip;
        },
        .keyboard => {
            ui.letGo(s);
            ui.keys.on = !ui.keys.on;
            ui.status = if (ui.keys.on) "A to ; are piano keys. Z and X change the octave, C and V how hard they are hit." else "";
        },
    }
}
/// The same effect or MIDI device once more, right behind it.
fn copyDevice(ui: *Ui, s: *Session, id: u32) !void {
    const m = s.patch.find(id) orelse return;
    const i = s.chainOf(id) orelse return error.NoCopy;
    var room: [Session.longest]u32 = undefined;
    const all = if (m.player()) s.devices(i, &room) else s.chain(i, &room);
    const k = std.mem.findScalar(u32, all, id).?;
    const item: Session.Item = if (m.kind == .plugin) .{ .plugin = &(m.state.plugin.entry orelse return error.NoCopy) } else .{ .kind = m.kind };
    const new = try s.load(i, item, if (k + 1 < all.len) all[k + 1] else null);
    if (m.kind == .plugin) {
        const state = try m.state.plugin.save(s.engine.alloc);
        defer s.engine.alloc.free(state);
        try new.state.plugin.take(new, &m.state.plugin.targets(), state);
    }
    for (0..m.params.len) |n| new.set(n, m.get(n));
    new.off.store(m.off.load(.monotonic), .monotonic);
    ui.show(s, new.id);
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    if (!g.ensure()) return;
    ui.count = 0;
    ui.window = null;
    ui.beats = (s.engine.where() orelse 0) / 960;
    g.rect(0, 0, g.w, g.h, style.back);
    if (ui.view == .rack) rack.draw(ui, s) else grid.draw(ui, s);
    if (ui.side) Browser.draw(ui);
    if (ui.low) ui.drawDetail(s);
    ui.drawTop(s);
    ui.drawFoot(s);
    ui.drawCarried(s);
}
fn drawTop(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    var buf: [96]u8 = undefined;
    const playing = s.engine.playing.load(.monotonic);
    ui.button(8, 9, 78, if (playing) "■ STOP" else "▶ PLAY", style.teal, playing, .play);
    ui.button(92, 9, 66, "● REC", style.red, s.recording(), .record);
    const at: u64 = @intFromFloat(ui.beats);
    g.text(.value, 172, 14, if (s.engine.where() != null) style.bright else style.dim, style.print(&buf, "{d}.{d}", .{ at / 4 + 1, at % 4 + 1 }));
    const tempo = s.engine.tempo.load(.monotonic);
    g.knob(246, 22, true, 0, (@as(f32, @floatFromInt(tempo)) - slowest) / (fastest - slowest), style.edge, style.bright);
    g.text(.body, 266, 15, style.bright, style.print(&buf, "{d} BPM", .{tempo}));
    ui.hit(228, 4, 92, 36, .tempo);
    // Sounds and returns take no notes.
    const lane: ?usize = if (s.strip().sort() == .midi) s.lane() else null;
    var upper: [16]u8 = undefined;
    ui.button(330, 9, 138, style.print(&buf, "KEYS → {s}", .{if (lane) |l| std.ascii.upperString(&upper, chrono.Pattern.names[l]) else "NO TRACK"}), if (lane) |l| style.lanes[l] else style.dim, false, .lane);
    ui.drawPiano(474, 9);
    ui.button(526, 9, 146, style.print(&buf, "IN · {s}", .{if (ui.midi) |m| m.inputName() else "NO MIDI"}), style.dim, false, .midi_in);
    ui.button(678, 9, 146, style.print(&buf, "OUT · {s}", .{if (ui.midi) |m| m.outputName() else "NO MIDI"}), style.dim, false, .midi_out);
    ui.button(g.w - 144, 9, 66, "GRID", style.bright, ui.view == .grid, .{ .view = .grid });
    ui.button(g.w - 74, 9, 66, "RACK", style.bright, ui.view == .rack, .{ .view = .rack });
    g.rect(0, top_h - 1, g.w, 1, style.edge);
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
    if (ui.tab == .clip) clip.draw(ui, s) else devices.draw(ui, s);
    g.rect(d.x, d.y, d.w, 25, style.panel);
    g.rect(d.x, d.y, d.w, 1, style.edge);
    for ([_][]const u8{ "CLIP", "DEVICES" }, [_]i32{ 16, 82 }, [_]i32{ 62, 82 }, std.enums.values(Tab)) |label, x, w, t| ui.small(d.x + x, d.y + 4, w, 18, label, style.bright, ui.tab == t, .{ .tab = t });
    var buf: [Label.room + 8]u8 = undefined;
    var more: [Label.room + 40]u8 = undefined;
    var name: [32]u8 = undefined;
    const track = if (ui.master and ui.tab == .devices) "Master" else s.title(s.open.strip, &buf);
    const says = if (ui.tab == .clip) (if (s.at(s.open)) |c| style.print(&more, "{s} · {d} · {s}", .{ track, s.open.scene + 1, grid.clipName(c, &name) }) else style.print(&more, "{s} · {d}", .{ track, s.open.scene + 1 })) else track;
    g.text(.body, d.x + 180, d.y + 6, if (ui.master and ui.tab == .devices) style.bright else grid.colorAt(s, s.open.strip), style.fit(says, style.body(d.w - 240)));
    style.arrow(g, d.x + d.w - 20, d.y + 13, true, style.dim);
    ui.hit(d.x + d.w - 34, d.y, 34, 25, .show_detail);
    ui.hit(d.x, d.y - 3, d.w, 7, .split);
}
fn drawFoot(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const f = ui.areas().foot;
    var buf: [96]u8 = undefined;
    g.rect(f.x, f.y, f.w, f.h, style.panel);
    g.rect(f.x, f.y, f.w, 1, style.edge);
    ui.toggle(f.x + 8, f.y + 3, "BROWSER", ui.side, .show_browser);
    ui.toggle(f.x + 70, f.y + 3, "DETAIL", ui.low, .show_detail);
    const load = style.print(&buf, "audio {d:.1} %", .{ui.load * 100});
    const right = f.x + f.w - 8 - Screen.measure(.small, load, 0);
    g.text(.small, right, f.y + 3, style.dim, load);
    var more: [160]u8 = undefined;
    const says = if (ui.status.len > 0) ui.status else if (ui.tab == .clip and s.slot() != null) blk: {
        const n = s.slot().?;
        const st = &n.clip.settings;
        break :blk style.print(&more, "{s} {s} · seed {d} · Space plays, Return launches, R records, N writes a new seed, Tab turns the page", .{ chrono.music.roots[st.root], chrono.music.catalog[st.scale].name, n.seed });
    } else "Drag instruments, effects and sounds from the left onto a track. A double click puts them on the open one.";
    g.text(.small, f.x + 128, f.y + 3, if (ui.status.len > 0) style.cv else style.dim, style.fit(says, style.small(right - f.x - 140)));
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
        const color: u32 = if (to.fits) style.bright else style.red;
        if (to.at.w <= 3 or to.at.h <= 3) g.rect(to.at.x, to.at.y, to.at.w, to.at.h, color) else {
            g.frame(to.at.x, to.at.y, to.at.w, to.at.h, color);
            g.frame(to.at.x + 1, to.at.y + 1, to.at.w - 2, to.at.h - 2, color);
        }
    }
    const name = switch (c.what) {
        .pick => |p| Browser.title(p, &small_buf),
        .module => |id| if (s.patch.find(id)) |m| m.title() else "",
        .track => |i| if (i < s.strips.items.len) s.title(i, &buf) else "",
        .cell => |spot| if (s.at(spot)) |x| grid.clipName(x, small_buf[0..32]) else "",
    };
    const color = switch (c.what) {
        .pick => |p| Browser.colorOf(p),
        .module => |id| if (s.patch.find(id)) |m| style.colorFor(m) else style.dim,
        .track => |i| grid.colorAt(s, @min(i, s.strips.items.len)),
        .cell => |spot| grid.colorAt(s, spot.strip),
    };
    const says = style.fit(name, 26);
    const w = Screen.measure(.body, says, 0) + 20;
    g.rect(c.x + 8, c.y + 6, w, 20, style.raised);
    g.frame(c.x + 8, c.y + 6, w, 20, color);
    g.text(.body, c.x + 18, c.y + 9, style.bright, says);
}

test {
    _ = @import("ui/tests.zig");
    _ = @import("ui/files.zig");
    _ = style;
    _ = grid;
}
